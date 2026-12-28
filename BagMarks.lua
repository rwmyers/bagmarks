-- BagMarks: mark bag items as Junk (sold automatically at vendors) or AH (visual reminder).
-- Marks are stored per item ID, account-wide, so every stack of that item shares the mark.
-- Settings live in BagMarksDB and can be changed in the options window (/bmk, see Options.lua).

local ADDON, ns = ...
local PREFIX = "|cff33ccffBagMarks|r: "

local JUNK, AH, DE, KEEP = "junk", "ah", "de", "keep"
ns.JUNK, ns.AH, ns.DE = JUNK, AH, DE

local STYLE = {
  [JUNK] = { label = "JUNK", r = 1.0, g = 0.25, b = 0.25, tip = "|cffff4040BagMarks: Junk (auto-sell)|r" },
  [AH]   = { label = "AH",   r = 1.0, g = 0.82, b = 0.0,  tip = "|cffffd100BagMarks: Auction House|r" },
  [DE]   = { label = "DE",   r = 0.3, g = 0.6,  b = 1.0,  tip = "|cff4d99ffBagMarks: Disenchant|r" },
  -- an AH-marked copy that is soulbound (e.g. equipped since marking): greyed out with a warning
  ahBound = { label = "AH!", r = 0.55, g = 0.55, b = 0.55,
              tip = "|cff999999BagMarks: Auction House - but this one is soulbound and can't be listed|r" },
}
ns.STYLE = STYLE

-- default settings; any missing key is filled in on load
local DEFAULTS = {
  enableJunk = true,    -- JUNK tag is in the click cycle, shown and sold
  enableAH = true,      -- AH tag is in the click cycle and shown
  enableDE = true,      -- DE (disenchant) tag is in the click cycle and shown
  autoGreys = true,     -- grey items with a sell price count as JUNK
  autoSell = true,      -- sell JUNK when a vendor opens
  showTint = true,      -- coloured overlay on the slot
  showLabel = true,     -- "JUNK" / "AH" text on the slot
  showTooltip = true,   -- line in the item tooltip
  showDEButton = true,  -- Disenchant button beside the backpack (enchanters only)
  showScrollButton = true, -- Comprehend Scroll button beside the backpack (mages only)
  unusableBound = "auto",  -- soulbound gear you can't use: "auto" (DE if enchanter, else JUNK), "de", "junk", "off"
  clickKey = "alt-right",
}

-- the click that cycles a bag item's tag; always with a modifier so the item is never used
local CLICK_KEYS = {
  { key = "alt-right",       label = "Alt + Right-click",         alt = true,              b = "RightButton" },
  { key = "ctrl-right",      label = "Ctrl + Right-click",        ctrl = true,             b = "RightButton" },
  { key = "ctrl-alt-right",  label = "Ctrl + Alt + Right-click",  ctrl = true, alt = true, b = "RightButton" },
  { key = "shift-alt-right", label = "Shift + Alt + Right-click", shift = true, alt = true, b = "RightButton" },
}
ns.CLICK_KEYS = CLICK_KEYS
local function ClickKey()
  for _, k in ipairs(CLICK_KEYS) do if k.key == ns.db.clickKey then return k end end
  return CLICK_KEYS[1]
end
ns.ClickKey = ClickKey

-- API shims (modern C_Container first, old globals as fallback)
local C = C_Container or {}
local GetItemID   = C.GetContainerItemID or GetContainerItemID
local GetNumSlots = C.GetContainerNumSlots or GetContainerNumSlots
local UseItem     = C.UseContainerItem or UseContainerItem
local function GetInfo(bag, slot)
  if C.GetContainerItemInfo then
    local t = C.GetContainerItemInfo(bag, slot)
    if t then return t.stackCount or 1, t.isLocked, t.quality, t.hyperlink end
    return
  end
  local _, count, locked, quality, _, _, link = GetContainerItemInfo(bag, slot)
  return count, locked, quality, link
end
local ItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

-- Is the item in this bag slot soulbound / account-bound (so it can't go on the AH)?
local function IsBoundSlot(bag, slot)
  if not (bag and slot) then return false end
  if C.GetContainerItemInfo then
    local t = C.GetContainerItemInfo(bag, slot)
    if t and t.isBound ~= nil then return t.isBound and true or false end
  elseif GetContainerItemInfo then
    local bound = select(11, GetContainerItemInfo(bag, slot))
    if bound ~= nil then return bound and true or false end
  end
  if C_Item and C_Item.IsBound and ItemLocation and ItemLocation.CreateFromBagAndSlot then
    local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
    if loc and loc:IsValid() then return C_Item.IsBound(loc) and true or false end
  end
  return false
end

local function BagOf(btn)
  return btn.GetBagID and btn:GetBagID() or (btn:GetParent() and btn:GetParent():GetID())
end

local db
local function Print(msg) DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg) end
ns.Print = Print

-- copper -> "1[gold] 23[silver] 45[copper]" with the coin icons; zero parts are left out
local COIN = "|TInterface\\MoneyFrame\\UI-%sIcon:0:0:2:0|t"
local GOLD, SILVER, COPPER = COIN:format("Gold"), COIN:format("Silver"), COIN:format("Copper")
local function Money(copper)
  copper = math.floor(copper or 0)
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  local c = copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. GOLD end
  if s > 0 then parts[#parts + 1] = s .. SILVER end
  if c > 0 or #parts == 0 then parts[#parts + 1] = c .. COPPER end
  return table.concat(parts, " ")
end

---------------------------------------------------------------------------
-- Marks
-- Stored marks: "junk", "ah", or "keep" (a grey you excluded from auto-junk). Greys with a sell price
-- count as junk automatically (while autoGreys is on) unless you marked them AH or keep.
---------------------------------------------------------------------------
local function TagEnabled(mark)
  if mark == JUNK then return db.enableJunk end
  if mark == AH then return db.enableAH end
  if mark == DE then return db.enableDE end
  return false
end

-- can this item be disenchanted? Uncommon (green) to epic weapons and armor, not shirts or tabards
local NO_DE_SLOTS = { INVTYPE_BODY = true, INVTYPE_TABARD = true }
local function CanDisenchant(itemID)
  local _, _, quality, _, _, _, _, _, equipLoc, _, _, classID = ItemInfo(itemID)
  if not quality then return true end -- item data not loaded yet: don't block
  return quality >= 2 and quality <= 4 and (classID == 2 or classID == 4) and not NO_DE_SLOTS[equipLoc]
end

local function IsAutoGrey(itemID)
  if not (db.autoGreys and itemID) then return false end
  local _, _, quality, _, _, _, _, _, _, _, price = ItemInfo(itemID)
  return quality == 0 and (price or 0) > 0
end

-- the mark that is in effect (respects disabled tags)
local function GetMark(itemID)
  if not itemID then return nil end
  local m = db.items[itemID]
  if m == KEEP then return nil end
  if not m and IsAutoGrey(itemID) then m = JUNK end
  if m and TagEnabled(m) then return m end
  return nil
end

-- Store the mark the player picked; for greys, "unmarked" is stored as KEEP and junk needs no entry
local function SetMark(itemID, mark)
  if not itemID then return end
  if IsAutoGrey(itemID) then
    if mark == JUNK then db.items[itemID] = nil
    elseif not mark then db.items[itemID] = KEEP
    else db.items[itemID] = mark end
  else
    db.items[itemID] = mark or nil
  end
end

---------------------------------------------------------------------------
-- Soulbound gear this character can't use
-- Not stored: worked out per bag slot, so it follows the character you're on (a mage's unusable plate
-- is never tagged on your warrior). A tag you set yourself, or KEEP, always wins.
-- db.unusableBound: "auto" = DE if enchanter, else JUNK; "de" = DE if enchanter, else nothing;
-- "junk" = always JUNK; "off".
---------------------------------------------------------------------------
local DISENCHANT_ID = 13262
local function IsEnchanter()
  if IsPlayerSpell and IsPlayerSpell(DISENCHANT_ID) then return true end
  if IsSpellKnown and IsSpellKnown(DISENCHANT_ID) then return true end
  return false
end

-- red tooltip text = something this character doesn't meet
local function Red(r, g, b) return r and r > 0.9 and g < 0.2 and b < 0.2 end

local scanTip
local function RedLines(itemID)
  local lines = {}
  if C_TooltipInfo and C_TooltipInfo.GetItemByID then
    local data = C_TooltipInfo.GetItemByID(itemID)
    if not (data and data.lines) then return nil end
    for _, l in ipairs(data.lines) do
      local lc, rc = l.leftColor, l.rightColor
      if l.leftText and lc and Red(lc.r, lc.g, lc.b) then lines[#lines + 1] = l.leftText end
      if l.rightText and rc and Red(rc.r, rc.g, rc.b) then lines[#lines + 1] = l.rightText end
    end
    return lines
  end
  scanTip = scanTip or CreateFrame("GameTooltip", "BagMarksScanTooltip", nil, "GameTooltipTemplate")
  scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
  scanTip:ClearLines()
  scanTip:SetItemByID(itemID)
  for i = 1, scanTip:NumLines() do
    for _, side in ipairs({ "Left", "Right" }) do
      local fs = _G["BagMarksScanTooltipText" .. side .. i]
      local t = fs and fs:IsShown() and fs:GetText()
      if t and Red(fs:GetTextColor()) then lines[#lines + 1] = t end
    end
  end
  scanTip:Hide()
  return lines
end

-- "Requires Level 40", "Requires Tailoring (150)", "Requires Stormwind - Honored": things you can
-- still meet later, so they don't count as "can't use"
local REQUIRES = (ITEM_MIN_LEVEL or "Requires Level %d"):match("^(%S+)") or "Requires"
local DURABILITY = (DURABILITY_TEMPLATE or "Durability %d / %d"):match("^(%S+)") or "Durability"

-- can't this character ever equip it? (wrong armor/weapon type, or class/race restricted)
-- cached per item for the session; cleared when spells/skills change (e.g. training a weapon skill)
local unusableCache = {}
local function CannotUse(itemID)
  local cached = unusableCache[itemID]
  if cached ~= nil then return cached end
  local _, _, quality, _, _, _, _, _, equipLoc, _, _, classID = ItemInfo(itemID)
  if not quality then return false end -- item data not loaded yet: check again later
  if not (classID == 2 or classID == 4) or not equipLoc or equipLoc == "" or equipLoc == "INVTYPE_NON_EQUIP_IGNORE" then
    unusableCache[itemID] = false
    return false
  end
  local lines = RedLines(itemID)
  if not lines then return false end
  local result = false
  for _, t in ipairs(lines) do
    if t:find(REQUIRES, 1, true) ~= 1 and t:find(DURABILITY, 1, true) ~= 1 then result = true; break end
  end
  unusableCache[itemID] = result
  return result
end

-- the automatic tag for this bag slot, or nil
local function AutoMark(bag, slot, id)
  local mode = db.unusableBound
  if not id or mode == "off" or db.items[id] ~= nil then return nil end
  local _, _, quality, _, _, _, _, _, _, _, price = ItemInfo(id)
  if not quality or quality == 0 then return nil end -- greys: handled by "Tag grey items as JUNK"
  if not CannotUse(id) or not IsBoundSlot(bag, slot) then return nil end
  if mode ~= "junk" and db.enableDE and IsEnchanter() and CanDisenchant(id) then return DE end
  if mode == "de" then return nil end
  if db.enableJunk and (price or 0) > 0 then return JUNK end
  return nil
end

-- the tag in effect for one bag slot: your own tag, else the automatic one
local function GetSlotMark(bag, slot, id)
  id = id or GetItemID(bag, slot)
  if not id then return nil end
  return GetMark(id) or AutoMark(bag, slot, id)
end

-- the next tag in the click cycle, only through enabled tags: none -> JUNK -> AH -> DE -> none
-- bound: the item is soulbound (no AH); noDE: the item can't be disenchanted
local CYCLE = { false, JUNK, AH, DE }
local function NextMark(current, bound, noDE)
  local allowed = {
    [false] = true,
    [JUNK] = db.enableJunk,
    [AH] = db.enableAH and not bound, -- soulbound items can't be listed
    [DE] = db.enableDE and not noDE,  -- only items that can be disenchanted
  }
  local start = 1
  for n, m in ipairs(CYCLE) do if m == (current or false) then start = n end end
  -- walk forward from the current tag to the next one allowed for this item
  for step = 1, #CYCLE do
    local m = CYCLE[(start - 1 + step) % #CYCLE + 1]
    if allowed[m] then return m end
  end
  return false
end

---------------------------------------------------------------------------
-- Bag button overlays
---------------------------------------------------------------------------
local RefreshBags -- forward

-- is this click (button + modifiers held now) the tagging shortcut?
function ns.ClickMatches(mouse)
  local k = ClickKey()
  return mouse == k.b
    and (IsAltKeyDown() and true or false) == (k.alt or false)
    and (IsControlKeyDown() and true or false) == (k.ctrl or false)
    and (IsShiftKeyDown() and true or false) == (k.shift or false)
end

-- move the item in this bag slot to its next tag
function ns.CycleTag(bag, slot)
  local id = GetItemID(bag, slot)
  if not id then return end
  if not (db.enableJunk or db.enableAH or db.enableDE) then
    Print("All tags are switched off - turn one on in the options (/bmk).")
    return
  end
  local name = ItemInfo(id) or ("item " .. id)
  local current = GetSlotMark(bag, slot, id)
  local bound = IsBoundSlot(bag, slot)
  local noDE = not CanDisenchant(id)
  local new = NextMark(current, bound, noDE)
  -- explain a skipped step: what would have come next without the soulbound / disenchant checks
  local unrestricted = NextMark(current, false, false)
  if unrestricted ~= new then
    if unrestricted == AH and bound then
      Print(name .. " is soulbound - it can't be sold on the AH, skipping the AH tag.")
    elseif unrestricted == DE and noDE then
      Print(name .. " can't be disenchanted, skipping the DE tag.")
    end
  end
  SetMark(id, new)
  -- untagging gear that would be tagged automatically: remember that, or it would come straight back
  if not new and AutoMark(bag, slot, id) then db.items[id] = KEEP end
  Print(name .. " -> " .. (new and STYLE[new].label or "unmarked"))
  RefreshBags()
end

local function OnItemClick(btn, mouse)
  if ns.ClickMatches(mouse) then ns.CycleTag(BagOf(btn), btn:GetID()) end
end

-- the STYLE entry to draw for a bag slot, or nil when it has no tag
function ns.SlotStyle(bag, slot)
  local mark = GetSlotMark(bag, slot)
  if mark == AH and IsBoundSlot(bag, slot) then return STYLE.ahBound end
  return mark and STYLE[mark]
end

local function Decorate(btn, bag)
  if not btn.bmHooked then
    btn.bmHooked = true
    btn:HookScript("OnClick", OnItemClick)
  end
  local mark = btn:IsShown() and GetSlotMark(bag, btn:GetID())
  if not mark or not (db.showTint or db.showLabel) then
    if btn.bmTint then btn.bmTint:Hide(); btn.bmLabel:Hide() end
    return
  end
  if not btn.bmTint then
    local t = btn:CreateTexture(nil, "OVERLAY", nil, 6)
    t:SetAllPoints(btn)
    btn.bmTint = t
    local fs = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    fs:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
    btn.bmLabel = fs
  end
  local s = STYLE[mark]
  if mark == AH and IsBoundSlot(bag, btn:GetID()) then s = STYLE.ahBound end
  btn.bmTint:SetColorTexture(s.r, s.g, s.b, 0.30)
  btn.bmLabel:SetText(s.label)
  btn.bmLabel:SetTextColor(s.r, s.g, s.b)
  btn.bmTint:SetShown(db.showTint)
  btn.bmLabel:SetShown(db.showLabel)
end

local function ButtonsOf(frame)
  if frame.EnumerateValidItems then
    local list = {}
    for _, b in frame:EnumerateValidItems() do list[#list + 1] = b end
    return list
  end
  if frame.Items then return frame.Items end
  local list, name = {}, frame:GetName()
  for i = 1, (frame.size or 36) do
    local b = name and _G[name .. "Item" .. i]
    if b then list[#list + 1] = b end
  end
  return list
end

local function MarkFrame(frame)
  if not (frame and frame:IsShown()) then return end
  for _, b in ipairs(ButtonsOf(frame)) do
    Decorate(b, b.GetBagID and b:GetBagID() or frame:GetID())
  end
end

local function BagFrames()
  local list = {}
  for i = 1, (NUM_CONTAINER_FRAMES or 13) do
    local f = _G["ContainerFrame" .. i]
    if f then list[#list + 1] = f end
  end
  if ContainerFrameCombinedBags then list[#list + 1] = ContainerFrameCombinedBags end
  return list
end

RefreshBags = function()
  for _, f in ipairs(BagFrames()) do MarkFrame(f) end
  if ns.RepaintEllesmere then ns.RepaintEllesmere() end
  if ns.OnBagsRefreshed then ns.OnBagsRefreshed() end
  if ns.RefreshOptions then ns.RefreshOptions() end
end
ns.RefreshBags = RefreshBags
ns.BagFrames = BagFrames

local pending
local function RefreshSoon()
  if pending then return end
  pending = true
  C_Timer.After(0.1, function() pending = false; RefreshBags() end)
end

---------------------------------------------------------------------------
-- Tooltip line
---------------------------------------------------------------------------
local function AddTooltipLine(tip, id)
  if not db.showTooltip then return end
  -- hovering a bag slot: use that exact copy (soulbound, automatic tag)
  local owner = tip:GetOwner()
  local bag, slot
  if owner and owner.GetID and owner.bmHooked then bag, slot = BagOf(owner), owner:GetID()
  elseif owner and ns.EllesmereSlot then bag, slot = ns.EllesmereSlot(owner) end
  local mark
  if bag and GetItemID(bag, slot) == id then mark = GetSlotMark(bag, slot, id) else mark = GetMark(id) end
  if not mark then return end
  local s = STYLE[mark]
  if mark == AH and bag and IsBoundSlot(bag, slot) then s = STYLE.ahBound end
  local text = s.tip
  if bag and db.items[id] == nil and mark ~= nil and not IsAutoGrey(id) then
    text = text .. " |cff999999(auto: soulbound, can't use)|r"
  end
  tip:AddLine(text); tip:Show()
end

local function HookTooltips()
  if TooltipDataProcessor and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
      if tip == GameTooltip and data and data.id then AddTooltipLine(tip, data.id) end
    end)
  else
    GameTooltip:HookScript("OnTooltipSetItem", function(tip)
      local _, link = tip:GetItem()
      local id = link and tonumber(link:match("item:(%d+)"))
      if id then AddTooltipLine(tip, id) end
    end)
  end
end

---------------------------------------------------------------------------
-- Auto-sell at vendors
---------------------------------------------------------------------------
local merchantOpen, selling = false, false
local MAX_BAG = NUM_BAG_SLOTS or 4

local function CollectJunk()
  local list = {}
  for bag = 0, MAX_BAG do
    for slot = 1, (GetNumSlots(bag) or 0) do
      local id = GetItemID(bag, slot)
      if id then
        local count, locked = GetInfo(bag, slot)
        if GetSlotMark(bag, slot, id) == JUNK and not locked
          and not (ns.EllesmereProtected and ns.EllesmereProtected(id)) then
          local price = select(11, ItemInfo(id)) or 0
          if price > 0 then
            list[#list + 1] = { bag = bag, slot = slot, id = id, value = price * (count or 1) }
          end
        end
      end
    end
  end
  return list
end

local function SellJunk(manual)
  if selling then return end
  if not merchantOpen then if manual then Print("Open a vendor first.") end return end
  local list = CollectJunk()
  if #list == 0 then if manual then Print("Nothing marked as junk to sell.") end return end
  selling = true
  local total, sold, i = 0, 0, 0
  local function step()
    if not merchantOpen then selling = false; return end
    -- small batches: the server drops sell requests that arrive too quickly
    for _ = 1, 6 do
      i = i + 1
      local e = list[i]
      if not e then
        selling = false
        if sold > 0 then Print(("Sold %d junk item(s) for %s."):format(sold, Money(total))) end
        return
      end
      -- another addon's junk seller may have sold this slot (or be selling it) since the list was made
      local _, locked = GetInfo(e.bag, e.slot)
      if GetItemID(e.bag, e.slot) == e.id and not locked then
        UseItem(e.bag, e.slot)
        total, sold = total + e.value, sold + 1
      end
    end
    C_Timer.After(0.25, step)
  end
  step()
end
ns.SellJunk = SellJunk

-- DE-tagged items in the bags, in bag order: first match (bag, slot, itemID) and how many slots in total
function ns.FindDisenchantItems()
  local first, total
  for bag = 0, MAX_BAG do
    for slot = 1, (GetNumSlots(bag) or 0) do
      local id = GetItemID(bag, slot)
      if id and GetSlotMark(bag, slot, id) == DE and CanDisenchant(id) then
        local _, locked = GetInfo(bag, slot)
        if not locked then
          total = (total or 0) + 1
          if not first then first = { bag = bag, slot = slot, id = id } end
        end
      end
    end
  end
  return first, total or 0
end

-- untranslated mage scrolls ("Scroll: ...") in the bags, read with Comprehend Scroll; same return shape
function ns.FindScrolls()
  local first, total
  for bag = 0, MAX_BAG do
    for slot = 1, (GetNumSlots(bag) or 0) do
      local id = GetItemID(bag, slot)
      if id then
        local count, locked, _, link = GetInfo(bag, slot)
        local name = (link and link:match("%[(.-)%]")) or ItemInfo(id)
        if name and name:find("^Scroll:") then
          if not locked then
            total = (total or 0) + (count or 1)
            if not first then first = { bag = bag, slot = slot, id = id } end
          end
        end
      end
    end
  end
  return first, total or 0
end

---------------------------------------------------------------------------
-- Clearing and listing
---------------------------------------------------------------------------
-- what: "junk", "ah", "keep" or "all"
function ns.ClearMarks(what)
  if what == "all" then
    wipe(db.items)
  else
    for id, m in pairs(db.items) do if m == what then db.items[id] = nil end end
  end
  RefreshBags()
  if ns.RelayoutEllesmere then ns.RelayoutEllesmere() end
end

-- take one item off its list (the "Tagged items" tab). An item that would be tagged automatically once
-- its own tag is gone (a grey, or gear this character can't use) moves to the kept list instead, so
-- removing it never gets it sold. Removing it from the kept list allows automatic tags again.
function ns.RemoveMark(id)
  local mark = db.items[id]
  if not mark then return end
  local name, _, quality = ItemInfo(id)
  if mark == KEEP then
    db.items[id] = nil
    Print((name or ("item " .. id)) .. " -> no longer kept, automatic tags apply again")
  else
    if not quality then -- can't tell yet whether it's a grey
      Print("Item data is still loading - try again in a moment.")
      return
    end
    SetMark(id, nil)
    if quality > 0 and db.unusableBound ~= "off" and CannotUse(id) then db.items[id] = KEEP end
    Print(name .. " -> " .. (db.items[id] == KEEP and "unmarked (moved to Kept so it isn't tagged automatically)" or "unmarked"))
  end
  RefreshBags()
  if ns.RelayoutEllesmere then ns.RelayoutEllesmere() end
end

-- the items on one list ("junk", "ah", "de" or "keep"), sorted by name; name is nil until the game has loaded it
function ns.ItemsWithMark(what)
  local list = {}
  for id, m in pairs(db.items) do
    if m == what then
      local name, _, quality, _, _, _, _, _, _, icon = ItemInfo(id)
      list[#list + 1] = { id = id, name = name, quality = quality, icon = icon }
    end
  end
  table.sort(list, function(a, b)
    local x, y = a.name or "", b.name or ""
    if x ~= y then return x < y end
    return a.id < b.id
  end)
  return list
end

function ns.CountMarks()
  local n = { [JUNK] = 0, [AH] = 0, [DE] = 0, [KEEP] = 0 }
  for _, m in pairs(db.items) do n[m] = (n[m] or 0) + 1 end
  return n
end

local function ListMarks()
  local n = 0
  for id, mark in pairs(db.items) do
    n = n + 1
    local _, link = ItemInfo(id)
    local label = STYLE[mark] and STYLE[mark].label or "KEEP (never tagged automatically)"
    Print(label .. "  " .. (link or ("item " .. id)))
  end
  if n == 0 then Print("No items marked.") end
  if db.autoGreys then Print("Grey items with a sell price also count as JUNK.") end
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local function Help()
  Print(ClickKey().label .. " a bag item to cycle its tag: none -> JUNK -> AH -> DE -> none.")
  Print("/bmk  - open the options window")
  Print("/bmk list  - show marked items")
  Print("/bmk sell  - sell junk now (vendor must be open)")
  Print("/bmk clear junk | ah | de | all")
end

SLASH_BAGMARKS1, SLASH_BAGMARKS2 = "/bagmarks", "/bmk"
SlashCmdList.BAGMARKS = function(msg)
  local cmd, arg = (msg or ""):lower():match("^(%S*)%s*(.-)$")
  if cmd == "" or cmd == "options" or cmd == "config" then
    if ns.ToggleOptions then ns.ToggleOptions() end
  elseif cmd == "list" then
    ListMarks()
  elseif cmd == "debug" then
    if ns.DebugDEButton then ns.DebugDEButton() else Print("Disenchant button file is not loaded (restart the game).") end
  elseif cmd == "sell" then
    SellJunk(true)
  elseif cmd == "clear" then
    if arg == JUNK or arg == AH or arg == DE or arg == "all" then
      ns.ClearMarks(arg)
      Print("Cleared " .. (arg == "all" and "all marks." or ("all " .. STYLE[arg].label .. " marks.")))
    else
      Print("Usage: /bmk clear junk | ah | de | all")
    end
  else
    Help()
  end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    BagMarksDB = BagMarksDB or {}
    db = BagMarksDB
    ns.db = db
    db.items = db.items or {}
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
    -- settings that no longer exist
    db.sellGreys, db.blockBoundAH, db.onlyDisenchantable = nil, nil, nil
  elseif event == "PLAYER_LOGIN" then
    if ContainerFrame_Update then hooksecurefunc("ContainerFrame_Update", MarkFrame) end
    for _, f in ipairs(BagFrames()) do
      if f.UpdateItems then hooksecurefunc(f, "UpdateItems", MarkFrame) end
      f:HookScript("OnShow", MarkFrame)
    end
    HookTooltips()
    self:RegisterEvent("BAG_UPDATE_DELAYED")
    self:RegisterEvent("MERCHANT_SHOW")
    self:RegisterEvent("MERCHANT_CLOSED")
    self:RegisterEvent("SPELLS_CHANGED")
    self:RegisterEvent("SKILL_LINES_CHANGED")
    self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
  elseif event == "SPELLS_CHANGED" or event == "SKILL_LINES_CHANGED" then
    -- e.g. trained a weapon skill or learned Enchanting: re-check what can't be used
    wipe(unusableCache)
    RefreshSoon()
  elseif event == "BAG_UPDATE_DELAYED" or event == "GET_ITEM_INFO_RECEIVED" then
    RefreshSoon()
  elseif event == "MERCHANT_SHOW" then
    merchantOpen = true
    if db.autoSell and db.enableJunk then C_Timer.After(0.2, function() SellJunk(false) end) end
  elseif event == "MERCHANT_CLOSED" then
    merchantOpen = false
  end
end)
