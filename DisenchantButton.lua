-- Action buttons beside the backpack, each casting a spell on the next matching bag item per press:
--   DE:     Disenchant on the next DE-tagged item (enchanters)
--   Scroll: Comprehend Scroll on the next "Scroll: ..." item (mages)
-- The game only allows a spell cast from a real click on a secure button, so each is a
-- SecureActionButton of type "spell" with "target-bag"/"target-slot": the game casts the spell and,
-- only if the spell is waiting for an item target, applies it to that bag slot (it never uses or equips
-- the item if the cast fails). The target is set in PreClick (out of combat only), so each press picks
-- whatever matching item is first in the bags.
-- In combat the buttons are hidden: secure frames can't be changed then.

local ADDON, ns = ...

local DEFS = {
  {
    key = "de", frameName = "BagMarksDisenchantButton",
    spellID = 13262,
    fallbackIcon = "Interface\\Icons\\INV_Enchant_Disenchant",
    label = "DE", color = { 0.3, 0.6, 1.0 },
    title = "Disenchant next DE item",
    noun = "DE item(s)", emptyMsg = "No DE-tagged items left in your bags.",
    find = function() return ns.FindDisenchantItems() end,
    wanted = function(db) return db.enableDE and db.showDEButton end,
  },
  {
    key = "scroll", frameName = "BagMarksScrollButton",
    spellName = "Comprehend Scroll",
    fallbackIcon = "Interface\\Icons\\INV_Scroll_03",
    label = "SC", color = { 0.75, 0.5, 1.0 },
    title = "Comprehend next scroll",
    noun = "scroll(s)", emptyMsg = "No untranslated scrolls left in your bags.",
    find = function() return ns.FindScrolls() end,
    wanted = function(db) return db.showScrollButton end,
  },
}

---------------------------------------------------------------------------
-- Spell lookup: by ID (Disenchant) or by name (Comprehend Scroll, ID unknown)
---------------------------------------------------------------------------
local function Info(def)
  local q = def.spellID or def.spellName
  if C_Spell and C_Spell.GetSpellInfo then
    local info = C_Spell.GetSpellInfo(q)
    if info then return info.name, info.iconID, info.spellID end
  end
  if GetSpellInfo then
    local name, _, icon, _, _, _, id = GetSpellInfo(q)
    return name, icon, id
  end
end

local function Knows(def)
  local _, _, id = Info(def)
  id = id or def.spellID
  if not id then return false end
  if IsPlayerSpell and IsPlayerSpell(id) then return true end
  if IsSpellKnown and IsSpellKnown(id) then return true end
  return false
end

-- the backpack frame that is open right now (EllesmereUI's window, separate bags or the combined bag)
-- IsVisible, not IsShown: EllesmereUI parks Blizzard's bags in a hidden frame, where they can stay "shown"
local function OpenBackpack()
  if EUI_Bags and EUI_Bags:IsVisible() then return EUI_Bags end
  if ContainerFrameCombinedBags and ContainerFrameCombinedBags:IsVisible() then return ContainerFrameCombinedBags end
  for _, f in ipairs(ns.BagFrames()) do
    if f ~= ContainerFrameCombinedBags and f:IsVisible() and f:GetID() == 0 then return f end
  end
end

---------------------------------------------------------------------------
-- Building one button
---------------------------------------------------------------------------
local function UpdateCount(def)
  local btn = def.btn
  if not btn then return end
  local _, total = def.find()
  btn.count:SetText(total > 0 and total or "")
  btn.icon:SetDesaturated(total == 0)
end

local function Build(def)
  local btn = CreateFrame("Button", def.frameName, UIParent, "SecureActionButtonTemplate")
  def.btn = btn
  btn:SetSize(32, 32)
  btn:SetFrameStrata("HIGH")
  btn:RegisterForClicks("AnyUp", "AnyDown")
  btn:Hide()
  local r, g, b = unpack(def.color)

  -- a coloured border and dark backing so the button is visible even if the icon fails to load
  local bg = btn:CreateTexture(nil, "BACKGROUND")
  bg:SetPoint("TOPLEFT", -2, 2)
  bg:SetPoint("BOTTOMRIGHT", 2, -2)
  bg:SetColorTexture(r, g, b, 0.9)
  local inner = btn:CreateTexture(nil, "BORDER")
  inner:SetAllPoints()
  inner:SetColorTexture(0, 0, 0, 1)

  local icon = btn:CreateTexture(nil, "ARTWORK")
  icon:SetAllPoints()
  local _, spellIcon = Info(def)
  icon:SetTexture(spellIcon or def.fallbackIcon)
  icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  btn.icon = icon

  btn:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  btn:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")

  local label = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
  label:SetPoint("TOPLEFT", 2, -2)
  label:SetText(def.label)
  label:SetTextColor(r, g, b)

  local count = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  count:SetPoint("BOTTOMRIGHT", -2, 2)
  btn.count = count

  -- pick the next item right before the click runs
  btn:SetScript("PreClick", function(self)
    if InCombatLockdown() then return end
    local item = def.find()
    local name = Info(def)
    if item and name then
      self:SetAttribute("type", "spell")
      self:SetAttribute("spell", name)
      self:SetAttribute("target-bag", item.bag)
      self:SetAttribute("target-slot", item.slot)
    else
      self:SetAttribute("type", nil) -- nothing to do: the click does nothing
      -- PreClick runs on both mouse down and up: say it once per press
      if not item and GetTime() - (self.lastEmpty or 0) > 1 then
        self.lastEmpty = GetTime()
        ns.Print(def.emptyMsg)
      end
    end
  end)

  btn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(def.title, r, g, b)
    local item, total = def.find()
    if item then
      local link = C_Container and C_Container.GetContainerItemLink and C_Container.GetContainerItemLink(item.bag, item.slot)
      GameTooltip:AddLine("Next: " .. (link or ("item " .. item.id)), 1, 1, 1)
      GameTooltip:AddLine(total .. " " .. def.noun .. " in your bags.", 0.8, 0.8, 0.8)
    else
      GameTooltip:AddLine("None in your bags.", 0.8, 0.8, 0.8)
    end
    GameTooltip:AddLine("Click again after each cast finishes.", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", GameTooltip_Hide)
end

---------------------------------------------------------------------------
-- Showing and stacking the buttons down the left edge of the backpack
---------------------------------------------------------------------------
local function Wanted(def)
  local db = ns.db
  return db and def.wanted(db) and Knows(def)
end

local function RawUpdate()
  if InCombatLockdown() then return end
  local bp = OpenBackpack()
  local y = -28
  for _, def in ipairs(DEFS) do
    local btn = def.btn
    if btn then
      if bp and Wanted(def) then
        if def.anchoredTo ~= bp or def.y ~= y or not btn:IsShown() then
          btn:ClearAllPoints()
          btn:SetPoint("TOPRIGHT", bp, "TOPLEFT", -2, y)
          def.anchoredTo, def.y = bp, y
          btn:Show()
        end
        UpdateCount(def)
        y = y - 38
      elseif btn:IsShown() or def.anchoredTo then
        btn:ClearAllPoints()
        btn:Hide()
        def.anchoredTo, def.y = nil, nil
      end
    end
  end
end
-- Guarded: an error must never stop the repeating check (WoW hides Lua errors by default, and an
-- error inside a ticker can end it). The first error is printed once so it can be reported.
local lastError
local function Update()
  local ok, err = pcall(RawUpdate)
  if not ok and err ~= lastError then
    lastError = err
    ns.Print("|cffff6060button update error:|r " .. tostring(err))
  end
end
ns.UpdateDEButton = Update

local function UpdateCounts()
  for _, def in ipairs(DEFS) do UpdateCount(def) end
end

-- /bmk debug: why the buttons are or aren't showing
function ns.DebugDEButton()
  local P = ns.Print
  local db = ns.db
  P("Bag buttons debug: in combat: " .. tostring(InCombatLockdown()) .. ", last update error: " .. tostring(lastError))
  local bp = OpenBackpack()
  P("  open backpack frame: " .. (bp and (bp:GetName() or "?") or "none found"))
  for _, def in ipairs(DEFS) do
    local btn = def.btn
    local name, _, id = Info(def)
    local _, total = def.find()
    P(("  [%s] spell: %s (id %s), known: %s, setting on: %s, items: %d"):format(
      def.label, tostring(name), tostring(id), tostring(Knows(def)), tostring(def.wanted(db) and true or false), total))
    if btn then
      local l, t = btn:GetLeft(), btn:GetTop()
      P(("       shown: %s, visible: %s, position: %s, %s"):format(
        tostring(btn:IsShown()), tostring(btn:IsVisible()), tostring(l and math.floor(l)), tostring(t and math.floor(t))))
    end
  end
end

ns.OnBagsRefreshed = function()
  Update()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event)
  if event == "PLAYER_LOGIN" then
    for _, def in ipairs(DEFS) do Build(def) end
    for _, f in ipairs(ns.BagFrames()) do
      f:HookScript("OnShow", Update)
      f:HookScript("OnHide", Update)
    end
    if EUI_Bags then
      EUI_Bags:HookScript("OnShow", Update)
      EUI_Bags:HookScript("OnHide", Update)
    end
    self:RegisterEvent("PLAYER_REGEN_DISABLED")
    self:RegisterEvent("PLAYER_REGEN_ENABLED")
    self:RegisterEvent("SPELLS_CHANGED")
    self:RegisterEvent("BAG_UPDATE_DELAYED")
    Update()
    -- safety net: check a few times a second in case a bag opens without the hooks above firing
    C_Timer.NewTicker(0.3, Update)
  elseif event == "PLAYER_REGEN_DISABLED" then
    -- fires just before combat lockdown starts: last chance to hide/detach the secure buttons
    for _, def in ipairs(DEFS) do
      if def.btn then def.btn:ClearAllPoints(); def.btn:Hide() end
      def.anchoredTo, def.y = nil, nil
    end
  elseif event == "BAG_UPDATE_DELAYED" then
    UpdateCounts()
  else -- leaving combat or spells changed (e.g. learned a spell)
    Update()
  end
end)
