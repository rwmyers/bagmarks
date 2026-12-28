-- EllesmereUI Bags support. Ellesmere hides Blizzard's bag frames and draws its own item buttons, so the
-- hooks in BagMarks.lua never see them. Tags are drawn through its public painter API
-- (EUI_Bags.RegisterItemOverlayIcon), which runs for every slot it paints, grid and list view alike.
-- Its buttons are secure: nothing is stored on them (state lives in the weak tables below), textures go
-- on btn._textOverlay, and a click is handled one frame later. Does nothing without EllesmereUIBags.

local ADDON, ns = ...

local LAST_BAG = 5 -- backpack, bags 1-4 and the reagent bag; not the bank (6+) or the keyring (-1)

local slots  = setmetatable({}, { __mode = "k" }) -- button -> { bag, slot } while it shows an item
local marks  = setmetatable({}, { __mode = "k" }) -- button -> { tint, label }
local hooked = setmetatable({}, { __mode = "k" }) -- button -> true once its click is hooked

local function OnClick(btn, mouse)
  local s = slots[btn]
  if not s or not ns.ClickMatches(mouse) then return end
  local bag, slot = s.bag, s.slot
  C_Timer.After(0, function()
    ns.CycleTag(bag, slot)
    EUI_Bags:RefreshInventory() -- a grey can move in or out of Ellesmere's Junk section
  end)
end

local function Draw(btn)
  local s, m = slots[btn], marks[btn]
  local style = s and ns.SlotStyle(s.bag, s.slot)
  if not style then
    if m then m.tint:Hide(); m.label:Hide() end
    return
  end
  if not m then
    local host = btn._textOverlay
    if not host then return end
    m = {}
    -- ARTWORK: above the icon, below Ellesmere's own texts (count, item level, bind type)
    m.tint = host:CreateTexture(nil, "ARTWORK")
    m.tint:SetAllPoints(host)
    -- centred: Ellesmere uses the corners
    m.label = host:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    m.label:SetPoint("CENTER", host, "CENTER", 0, 0)
    marks[btn] = m
  end
  local db = ns.db
  m.tint:SetColorTexture(style.r, style.g, style.b, 0.30)
  m.label:SetText(style.label)
  m.label:SetTextColor(style.r, style.g, style.b)
  m.tint:SetShown(db.showTint)
  -- a list row's icon is too small for the text: the tint is enough there
  m.label:SetShown(db.showLabel and not (btn._lvIcon and db.showTint))
end

-- data = { bag, slot, info, itemLink }; no info means an empty or placeholder slot
local function Paint(btn, data)
  local bag = data.bag
  if data.info and bag and bag >= 0 and bag <= LAST_BAG then
    local s = slots[btn] or {}
    s.bag, s.slot = bag, data.slot
    slots[btn] = s
    if not hooked[btn] then
      hooked[btn] = true
      btn:HookScript("OnClick", OnClick)
    end
  else
    slots[btn] = nil
  end
  Draw(btn)
end

-- the bag slot an Ellesmere button shows (for the tooltip line), or nil
function ns.EllesmereSlot(btn)
  local s = slots[btn]
  if s then return s.bag, s.slot end
end

-- redraw the tags only; Ellesmere repaints its own buttons when the bags change
function ns.RepaintEllesmere()
  for btn in pairs(slots) do
    if btn:IsVisible() then Draw(btn) end
  end
end

-- full refresh after tags were removed in the options window: a grey can move in or out of its Junk section
function ns.RelayoutEllesmere()
  if EUI_Bags and EUI_Bags.RefreshInventory and EUI_Bags:IsVisible() then EUI_Bags:RefreshInventory() end
end

-- items on Ellesmere's Protected Items list are never sold
function ns.EllesmereProtected(id)
  return EUI_Bags and EUI_Bags.IsItemProtected and EUI_Bags.IsItemProtected(id) or false
end

---------------------------------------------------------------------------
-- Ellesmere's own Auto Sell Junk sells greys too. Greys you tagged AH or DE, or set to "unmarked",
-- count as being on its Junk blacklist, so it leaves them alone. (An item you marked as junk in
-- Ellesmere itself is still sold by Ellesmere.)
---------------------------------------------------------------------------
local function KeptHere(id)
  local m = id and ns.db.items[id]
  return m ~= nil and m ~= ns.JUNK
end

local function KeepGreys()
  local cm = EUI_CategoryManager
  if cm and cm.IsJunkBlocked then
    local orig = cm.IsJunkBlocked
    cm.IsJunkBlocked = function(self, id) return KeptHere(id) or orig(self, id) end
  end
  -- with its Junk Marker off, Ellesmere uses the game's "sell all junk" unless this says a grey must stay
  if EUI_Bags.HasProtectedJunk then
    local orig = EUI_Bags.HasProtectedJunk
    EUI_Bags.HasProtectedJunk = function(self)
      if orig(self) then return true end
      for bag = 0, LAST_BAG do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
          local info = C_Container.GetContainerItemInfo(bag, slot)
          -- quality not loaded yet: assume it may be grey
          if info and KeptHere(info.itemID) and (info.quality == nil or info.quality == 0) then return true end
        end
      end
      return false
    end
  end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
  if not (EUI_Bags and EUI_Bags.RegisterItemOverlayIcon) then return end
  KeepGreys()
  EUI_Bags.RegisterItemOverlayIcon("BagMarks", Paint)
  if EUI_Bags:IsVisible() then EUI_Bags:RefreshInventory() end
end)
