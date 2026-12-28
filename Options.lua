-- BagMarks options window: /bmk opens it. Every switch writes straight to BagMarksDB and redraws the bags.

local ADDON, ns = ...

local TAB_HEIGHT = 28 -- room for the tab buttons above each page
local WIDTH, HEIGHT = 340, 604 + TAB_HEIGHT
local frame
local refreshers = {} -- functions that re-read the settings into the controls

local function Refresh()
  for _, fn in ipairs(refreshers) do fn() end
end

local function Changed()
  Refresh()
  ns.RefreshBags()
end

---------------------------------------------------------------------------
-- Small control helpers
---------------------------------------------------------------------------
local function ShowTip(owner, title, text)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText(title, 1, 1, 1)
  if text then GameTooltip:AddLine(text, nil, nil, nil, true) end
  GameTooltip:Show()
end

local function Header(parent, text, y)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("TOPLEFT", 18, y)
  fs:SetText(text)
  local line = parent:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(1, 0.82, 0, 0.25)
  line:SetHeight(1)
  line:SetPoint("LEFT", fs, "RIGHT", 8, 0)
  line:SetPoint("RIGHT", parent, "RIGHT", -18, 0)
  return fs
end

-- key: BagMarksDB setting; enabledIf: optional function, the box greys out when it returns false
-- swatch: optional STYLE entry, shows a coloured square with the tag text
local function Check(parent, y, key, label, tip, enabledIf, swatch)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(26, 26)
  cb:SetPoint("TOPLEFT", 22, y)
  local x = 2
  if swatch then
    local sw = cb:CreateTexture(nil, "ARTWORK")
    sw:SetSize(36, 16)
    sw:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    sw:SetColorTexture(swatch.r, swatch.g, swatch.b, 0.35)
    local st = cb:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    st:SetPoint("CENTER", sw)
    st:SetText(swatch.label)
    st:SetTextColor(swatch.r, swatch.g, swatch.b)
    x = 44
  end
  local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  fs:SetPoint("LEFT", cb, "RIGHT", x, 0)
  fs:SetText(label)
  cb:SetHitRectInsets(0, -(x + fs:GetStringWidth() + 4), 0, 0) -- the label is clickable too

  cb:SetScript("OnClick", function(self)
    ns.db[key] = self:GetChecked() and true or false
    Changed()
  end)
  cb:SetScript("OnEnter", function(self) ShowTip(self, label, tip) end)
  cb:SetScript("OnLeave", GameTooltip_Hide)

  refreshers[#refreshers + 1] = function()
    cb:SetChecked(ns.db[key] and true or false)
    local on = not enabledIf or enabledIf()
    if on then cb:Enable(); fs:SetFontObject("GameFontHighlight")
    else cb:Disable(); fs:SetFontObject("GameFontDisable") end
  end
  return cb
end

local function Button(parent, text, width, onClick, tip)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  if tip then
    b:SetScript("OnEnter", function(self) ShowTip(self, text, tip) end)
    b:SetScript("OnLeave", GameTooltip_Hide)
  end
  return b
end

-- A small dropdown: a button showing the current choice; clicking it opens a list underneath.
-- choices: { {value=, text=, tip=}, ... }
local function Dropdown(parent, width, key, choices)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  local arrow = b:CreateTexture(nil, "OVERLAY")
  arrow:SetSize(16, 16)
  arrow:SetPoint("RIGHT", -4, -1)
  arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")

  local list = CreateFrame("Frame", nil, b, BackdropTemplateMixin and "BackdropTemplate" or nil)
  list:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -2)
  list:SetSize(width, #choices * 20 + 10)
  list:SetFrameStrata("FULLSCREEN_DIALOG")
  if list.SetBackdrop then
    list:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    list:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
  else
    local bg = list:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.05, 0.95)
  end
  list:Hide()

  for i, c in ipairs(choices) do
    local row = CreateFrame("Button", nil, list)
    row:SetSize(width - 10, 20)
    row:SetPoint("TOPLEFT", 5, -5 - (i - 1) * 20)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", 6, 0)
    fs:SetPoint("RIGHT", -6, 0)
    fs:SetJustifyH("LEFT")
    fs:SetText(c.text)
    row:SetScript("OnClick", function()
      ns.db[key] = c.value
      list:Hide()
      Changed()
    end)
    if c.tip then
      row:SetScript("OnEnter", function(self) ShowTip(self, c.text, c.tip) end)
      row:SetScript("OnLeave", GameTooltip_Hide)
    end
  end

  b:SetScript("OnClick", function() list:SetShown(not list:IsShown()) end)
  b:SetScript("OnHide", function() list:Hide() end)
  refreshers[#refreshers + 1] = function()
    local text = choices[1].text
    for _, c in ipairs(choices) do if c.value == ns.db[key] then text = c.text end end
    b:SetText(text)
  end
  return b
end

---------------------------------------------------------------------------
-- Confirmation for clearing tags
---------------------------------------------------------------------------
StaticPopupDialogs["BAGMARKS_CLEAR"] = {
  text = "BagMarks: remove %s?",
  button1 = YES or "Yes",
  button2 = NO or "No",
  OnAccept = function(_, what)
    ns.ClearMarks(what)
    Refresh()
  end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  preferredIndex = 3,
}

---------------------------------------------------------------------------
-- "Settings" tab (f: the tab's page frame)
---------------------------------------------------------------------------
local function BuildSettings(f)
  local JUNK, AH, DE, STYLE = ns.JUNK, ns.AH, ns.DE, ns.STYLE
  local function junkOn() return ns.db.enableJunk end
  local function anyTag() return ns.db.enableJunk or ns.db.enableAH or ns.db.enableDE end

  local y = -34
  Header(f, "Tags", y); y = y - 20
  Check(f, y, "enableJunk", "Junk tag",
    "Items tagged JUNK are sold when you open a vendor. Turning this off hides JUNK tags and stops selling; your tags are kept.",
    nil, STYLE[JUNK]); y = y - 26
  Check(f, y, "enableAH", "Auction House tag",
    "A reminder for items you want to list on the Auction House. Turning this off hides AH tags; your tags are kept.",
    nil, STYLE[AH]); y = y - 26
  Check(f, y, "enableDE", "Disenchant tag",
    "A reminder for items you want to disenchant. Turning this off hides DE tags; your tags are kept.",
    nil, STYLE[DE]); y = y - 32

  Header(f, "Automatic", y); y = y - 20
  Check(f, y, "autoGreys", "Tag grey items as JUNK",
    "Grey items with a sell price count as JUNK without tagging them. Cycle a grey to 'unmarked' to keep it.",
    junkOn); y = y - 26
  Check(f, y, "autoSell", "Auto-sell junk",
    "Sells everything tagged JUNK when you open a vendor. Off: use the 'Sell junk now' button below or /bmk sell while a vendor is open.",
    junkOn); y = y - 28

  local ubLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  ubLabel:SetPoint("TOPLEFT", 28, y)
  ubLabel:SetText("Soulbound gear you can't use:")
  y = y - 18
  local ub = Dropdown(f, 280, "unusableBound", {
    { value = "auto", text = "Disenchant if enchanter, otherwise Junk",
      tip = "Soulbound armor or weapons this character can't equip (wrong armor/weapon type or class) get DE on an enchanter and JUNK on everyone else. Level requirements don't count." },
    { value = "de", text = "Disenchant if enchanter, otherwise leave",
      tip = "DE on an enchanter; on other characters these items are left untagged." },
    { value = "junk", text = "Always Junk",
      tip = "Always tag them JUNK, even on an enchanter." },
    { value = "off", text = "Don't tag them",
      tip = "No automatic tag." },
  })
  ub:SetPoint("TOPLEFT", 28, y)
  y = y - 34

  Header(f, "Display", y); y = y - 20
  Check(f, y, "showTint", "Coloured tint on bag slots", "A see-through colour over tagged items.", anyTag); y = y - 26
  Check(f, y, "showLabel", "Tag text on bag slots", "JUNK / AH in the top-left corner of the slot.", anyTag); y = y - 26
  Check(f, y, "showTooltip", "Line in item tooltips", "Adds the tag to the item's tooltip.", anyTag); y = y - 26
  Check(f, y, "showDEButton", "Disenchant button on backpack",
    "A button beside your open backpack: each press disenchants the next DE-tagged item. Enchanters only; hidden in combat.",
    function() return ns.db.enableDE end); y = y - 26
  Check(f, y, "showScrollButton", "Comprehend Scroll button on backpack",
    "A button below the Disenchant button: each press casts Comprehend Scroll on the next 'Scroll:' item in your bags. Mages only; hidden in combat."); y = y - 32

  Header(f, "Tagging shortcut", y); y = y - 24
  local keyBtn = Button(f, "", 220, function()
    local keys, cur = ns.CLICK_KEYS, ns.db.clickKey
    local idx = 1
    for i, k in ipairs(keys) do if k.key == cur then idx = i end end
    ns.db.clickKey = keys[idx % #keys + 1].key
    Refresh()
  end, "Click to switch between shortcuts. Use the shortcut on a bag item to cycle its tag: none -> JUNK -> AH -> DE -> none.")
  keyBtn:SetPoint("TOPLEFT", 26, y)
  refreshers[#refreshers + 1] = function() keyBtn:SetText(ns.ClickKey().label) end
  y = y - 34

  Header(f, "Tagged items", y); y = y - 22
  local counts = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  counts:SetPoint("TOPLEFT", 26, y)
  refreshers[#refreshers + 1] = function()
    local n = ns.CountMarks()
    counts:SetText(("JUNK: %d    AH: %d    DE: %d    Kept: %d"):format(n[JUNK], n[AH], n[DE], n.keep))
  end
  y = y - 20

  local function confirm(label, what) StaticPopup_Show("BAGMARKS_CLEAR", label, nil, what) end
  local b1 = Button(f, "Clear JUNK", 70, function() confirm("all JUNK tags", JUNK) end)
  b1:SetPoint("TOPLEFT", 20, y)
  local b2 = Button(f, "Clear AH", 70, function() confirm("all AH tags", AH) end)
  b2:SetPoint("LEFT", b1, "RIGHT", 4, 0)
  local b3 = Button(f, "Clear DE", 70, function() confirm("all DE tags", DE) end)
  b3:SetPoint("LEFT", b2, "RIGHT", 4, 0)
  local b4 = Button(f, "Clear all", 70, function() confirm("ALL tags (including kept greys)", "all") end)
  b4:SetPoint("LEFT", b3, "RIGHT", 4, 0)

  local sell = Button(f, "Sell junk now", 140, function() ns.SellJunk(true) end,
    "Sells everything tagged JUNK. A vendor window must be open.")
  sell:SetPoint("BOTTOM", 0, 14)
end

---------------------------------------------------------------------------
-- "Tagged items" tab: one list per tag, each row with a remove button
---------------------------------------------------------------------------
local ROW_HEIGHT, LIST_WIDTH = 24, 280

local function BuildLists(f)
  local LISTS = {
    { mark = ns.JUNK, label = "JUNK",
      note = "Items you tagged as junk. Greys and unusable soulbound gear that are tagged automatically aren't listed." },
    { mark = ns.AH, label = "AH", note = "Items you tagged for the Auction House." },
    { mark = ns.DE, label = "DE", note = "Items you tagged for disenchanting. Unusable soulbound gear that is tagged automatically isn't listed." },
    { mark = "keep", label = "Kept",
      note = "Items that are never tagged automatically. If you remove a grey from here it counts as junk again and can be sold." },
  }
  local current = LISTS[1]

  local note = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  note:SetPoint("TOPLEFT", 20, -62)
  note:SetWidth(WIDTH - 40)
  note:SetJustifyH("LEFT")

  local scroll = CreateFrame("ScrollFrame", "BagMarksListScroll", f, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 18, -104)
  scroll:SetPoint("BOTTOMRIGHT", -36, 14)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(LIST_WIDTH, 1)
  scroll:SetScrollChild(content)

  local empty = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  empty:SetPoint("TOP", scroll, "TOP", 0, -20)
  empty:SetText("Nothing on this list.")

  local buttons = {}
  for i, l in ipairs(LISTS) do
    local b = Button(f, l.label, 72, function()
      current = l
      scroll:SetVerticalScroll(0)
      Refresh()
    end)
    b:SetPoint("TOPLEFT", 20 + (i - 1) * 75, -34)
    buttons[i] = b
  end

  local rows = {}
  local function Row(i)
    local row = rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, content)
    row:SetSize(LIST_WIDTH, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    row:EnableMouse(true)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(20, 20)
    row.icon:SetPoint("LEFT", 2, 0)
    row.remove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    row.remove:SetSize(22, 22)
    row.remove:SetPoint("RIGHT", -2, 0)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.text:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetHyperlink("item:" .. self.itemID)
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    -- replaces the template's own click, which would close the row
    row.remove:SetScript("OnClick", function()
      GameTooltip:Hide()
      ns.RemoveMark(row.itemID)
    end)
    row.remove:SetScript("OnEnter", function(self) ShowTip(self, "Remove from this list") end)
    row.remove:SetScript("OnLeave", GameTooltip_Hide)
    rows[i] = row
    return row
  end

  refreshers[#refreshers + 1] = function()
    if not f:IsShown() then return end
    local n = ns.CountMarks()
    for i, l in ipairs(LISTS) do
      buttons[i]:SetText(("%s (%d)"):format(l.label, n[l.mark]))
      buttons[i]:SetEnabled(l ~= current)
    end
    note:SetText(current.note)

    local items = ns.ItemsWithMark(current.mark)
    for i, item in ipairs(items) do
      local row = Row(i)
      row.itemID = item.id
      row.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
      row.text:SetText(item.name or ("item " .. item.id))
      local c = item.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality]
      if c then row.text:SetTextColor(c.r, c.g, c.b) else row.text:SetTextColor(1, 1, 1) end
      row:Show()
    end
    for i = #items + 1, #rows do rows[i]:Hide() end
    empty:SetShown(#items == 0)

    -- the list may have become shorter than the current scroll position
    local height = math.max(1, #items * ROW_HEIGHT)
    content:SetHeight(height)
    local max = math.max(0, height - scroll:GetHeight())
    if scroll:GetVerticalScroll() > max then scroll:SetVerticalScroll(max) end
  end
end

---------------------------------------------------------------------------
-- The window: title, tab buttons and one page per tab
---------------------------------------------------------------------------
local function Build()
  local ok, f = pcall(CreateFrame, "Frame", "BagMarksOptionsFrame", UIParent, "BasicFrameTemplateWithInset")
  if not ok or not f then
    f = CreateFrame("Frame", "BagMarksOptionsFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if f.SetBackdrop then
      f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 } })
    end
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
  end
  f:SetSize(WIDTH, HEIGHT)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:Hide()
  tinsert(UISpecialFrames, "BagMarksOptionsFrame") -- Escape closes it

  local title = f.TitleText or f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  if not f.TitleText then title:SetPoint("TOP", 0, -6) end
  title:SetText("BagMarks")

  local tabs = {}
  local function Select(index)
    for i, t in ipairs(tabs) do
      t.page:SetShown(i == index)
      t.button:SetEnabled(i ~= index)
    end
    Refresh()
  end
  for i, def in ipairs({ { "Settings", BuildSettings }, { "Tagged items", BuildLists } }) do
    local page = CreateFrame("Frame", nil, f)
    page:SetPoint("TOPLEFT", 0, -TAB_HEIGHT)
    page:SetPoint("BOTTOMRIGHT")
    def[2](page)
    local b = Button(f, def[1], 148, function() Select(i) end)
    b:SetPoint("TOPLEFT", 20 + (i - 1) * 152, -30)
    tabs[i] = { page = page, button = b }
  end
  Select(1)

  f:SetScript("OnShow", Refresh)
  return f
end

-- tags or item data changed: keep an open window up to date
function ns.RefreshOptions()
  if frame and frame:IsShown() then Refresh() end
end

function ns.ToggleOptions()
  frame = frame or Build()
  frame:SetShown(not frame:IsShown())
end

---------------------------------------------------------------------------
-- Entry in the game's Options > AddOns list, with a button that opens the window
---------------------------------------------------------------------------
local reg = CreateFrame("Frame")
reg:RegisterEvent("PLAYER_LOGIN")
reg:SetScript("OnEvent", function()
  if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
  local panel = CreateFrame("Frame")
  local t = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  t:SetPoint("TOPLEFT", 16, -16)
  t:SetText("BagMarks")
  local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  b:SetSize(180, 24)
  b:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -12)
  b:SetText("Open BagMarks options")
  b:SetScript("OnClick", function()
    if HideUIPanel and SettingsPanel then HideUIPanel(SettingsPanel) end
    frame = frame or Build()
    frame:Show()
  end)
  pcall(function()
    local cat = Settings.RegisterCanvasLayoutCategory(panel, "BagMarks")
    Settings.RegisterAddOnCategory(cat)
  end)
end)
