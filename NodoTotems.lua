-- NodoTotems: shows all three totem calls (Elements / Ancestors / Spirits) at once,
-- lets you pick the active one with a radio button and cast it via key binding.
-- Built only from secure Blizzard mechanisms (SecureActionButton "spell", "action",
-- "multispell" and SecureHandlerClick), so it works in combat without taint.

local ADDON = ...
local db, opt

local DEFAULTS = { icon = 30, scale = 1.0, alpha = 0.8, hideBlizzard = true, flyoutPos = 1 }
-- flyoutPos: 1 = at the cursor, 2 = above/below the window, 3 = beside the window

local CALLS     = TOTEM_MULTI_CAST_SUMMON_SPELLS or { 66842, 66843, 66844 }
local RECALL    = (TOTEM_MULTI_CAST_RECALL_SPELLS or { 36936 })[1]
local SLOTS     = SHAMAN_TOTEM_PRIORITIES or { 2, 1, 3, 4 } -- earth, fire, water, air
local PER_PAGE  = 4
local BAR_SIZE  = NUM_ACTIONBAR_BUTTONS or 12
-- relocates your totems; in WoW Forever it is called "Totemic Call" (spell 437009)
local PROJECTION_IDS = { 437009 }
local PROJECTION_NAMES = { "Totemic Call", "Totemic Projection", "Totemprojektion" }

local HEADER = 32
local TOTEMBAR_TEX = "Interface\\Buttons\\UI-TotemBar"
-- empty-slot icons from Blizzard's totem bar (MultiCastActionBarFrame.lua)
local EMPTY = {
  [2] = { 66 / 128, 96 / 128, 3 / 256,   33 / 256 },  -- earth
  [1] = { 67 / 128, 97 / 128, 100 / 256, 130 / 256 }, -- fire
  [3] = { 39 / 128, 69 / 128, 209 / 256, 239 / 256 }, -- water
  [4] = { 66 / 128, 96 / 128, 36 / 256,  66 / 256 },  -- air
}

local pendingUpdate = false -- layout/attribute work deferred until combat ends

local function msg(text) print("|cff33ff99NodoTotems:|r " .. text) end

-- same check as Blizzard's totem bar (MultiCastSummonSpellButton_Update)
local function spellKnown(id)
  if not id then return false end
  if C_SpellBook and C_SpellBook.IsSpellInSpellBook and Enum and Enum.SpellBookSpellBank then
    return C_SpellBook.IsSpellInSpellBook(id, Enum.SpellBookSpellBank.Player, false) and true or false
  end
  return IsPlayerSpell and IsPlayerSpell(id) or false
end

local function spellName(id)
  if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
  return GetSpellInfo and (GetSpellInfo(id))
end

local function spellIcon(id)
  if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
  return GetSpellTexture and GetSpellTexture(id)
end

-- absolute action slot of a totem in a call page (same formula as SecureActionButtonMixin)
local function actionFor(page, slot)
  local bar = (C_ActionBar and C_ActionBar.GetMultiCastBarIndex and C_ActionBar.GetMultiCastBarIndex())
    or (GetMultiCastBarIndex and GetMultiCastBarIndex()) or 12
  return (bar - 1) * BAR_SIZE + (page - 1) * PER_PAGE + slot
end

-- a slot is shown when you know at least one totem of that element.
-- (GetTotemInfo is not used: on 12.x clients its values can be secret for addons.)
local function slotAvailable(slot)
  return GetMultiCastTotemSpells(slot) ~= nil
end

-- iterate the player's spell book: fn(spellID, name) for every spell
local function forEachBookSpell(fn)
  if not (C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines) then return end
  local bank = Enum.SpellBookSpellBank.Player
  for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
    local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
    if info then
      for slot = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
        local item = C_SpellBook.GetSpellBookItemInfo(slot, bank)
        if item and item.spellID and item.name then
          if fn(item.spellID, item.name) then return end
        end
      end
    end
  end
end

local function projectionSpell()
  for _, id in ipairs(PROJECTION_IDS) do if spellKnown(id) then return id end end
  local found
  forEachBookSpell(function(id, name)
    for _, want in ipairs(PROJECTION_NAMES) do
      if name == want then found = id; return true end
    end
  end)
  return found
end

---------------------------------------------------------------------------
-- Main window (same parts as Blizzard's damage meter, like NodoTracker)
---------------------------------------------------------------------------
local f = CreateFrame("Frame", "NodoTotemsFrame", UIParent)
f:SetSize(200, 120)
f:SetPoint("CENTER", 0, -150)
f:SetMovable(true); f:EnableMouse(true); f:SetClampedToScreen(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
f:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  local p, _, rp, x, y = self:GetPoint()
  db.pos = { p, rp, x, y }
end)

local background = f:CreateTexture(nil, "BACKGROUND", nil, 0)
background:SetAtlas("damagemeters-background")
background:SetAllPoints()

local header = f:CreateTexture(nil, "BACKGROUND", nil, 1)
header:SetAtlas("ui-damagemeters-header-bar")
header:SetHeight(HEADER)
header:SetPoint("TOPLEFT"); header:SetPoint("TOPRIGHT")

local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalMed1")
title:SetJustifyH("LEFT"); title:SetWordWrap(false)
title:SetPoint("TOPLEFT", header, "TOPLEFT", 8, -9)

local close = CreateFrame("Button", nil, f)
close:SetSize(18, 19)
close:SetPoint("TOPRIGHT", header, "TOPRIGHT", -3, -5)
close:SetNormalAtlas("ui-questtrackerbutton-collapse-all")
close:SetPushedAtlas("ui-questtrackerbutton-collapse-all-pressed")
close:SetHighlightAtlas("ui-questtrackerbutton-red-highlight", "ADD")

local gear = CreateFrame("DropdownButton", nil, f)
gear:SetSize(27, 27)
gear:SetPoint("RIGHT", close, "LEFT", -2, -2)
gear.Icon = gear:CreateTexture(nil, "ARTWORK")
gear.Icon:SetAllPoints()
local function gearState()
  local a = "common-dropdown-a-button-settings"
  if gear:IsMouseOver() and gear.down then a = a .. "-pressedhover"
  elseif gear:IsMouseOver() then a = a .. "-hover"
  elseif gear.down then a = a .. "-pressed"
  elseif gear:IsMenuOpen() then a = a .. "-open" end
  gear.Icon:SetAtlas(a .. "-shadowless", true)
end
gear:HookScript("OnEnter", gearState)
gear:HookScript("OnLeave", gearState)
gear:HookScript("OnMouseDown", function() gear.down = true; gearState() end)
gear:HookScript("OnMouseUp", function() gear.down = false; C_Timer.After(0, gearState) end)
gearState()

title:SetPoint("RIGHT", gear, "LEFT", -4, 3)

---------------------------------------------------------------------------
-- Secure buttons for key bindings (CLICK bindings in Bindings.xml)
---------------------------------------------------------------------------
local function secureSpellButton(name)
  local b = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
  b:RegisterForClicks("AnyDown", "AnyUp")
  b:SetAttribute("type", "spell")
  b:Hide()
  return b
end
local castBtn       = secureSpellButton("NodoTotemsCastButton")
local projectionBtn = secureSpellButton("NodoTotemsProjectionButton")
local recallBtn     = secureSpellButton("NodoTotemsRecallButton")
recallBtn:SetAttribute("spell", RECALL)

-- protected owner that holds the selection; radios write to it in combat
local selector = CreateFrame("Frame", "NodoTotemsSelector", UIParent, "SecureHandlerBaseTemplate")

---------------------------------------------------------------------------
-- Rows: radio | call | 4 totem slots
---------------------------------------------------------------------------
local rows = {}
local flyout -- forward
local refreshIcons -- forward
local function refreshIconsProxy() if refreshIcons then refreshIcons() end end

local function setTooltip(owner, fn)
  owner:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); fn(self); GameTooltip:Show()
  end)
  owner:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local function iconTexture(btn)
  btn.icon = btn:CreateTexture(nil, "ARTWORK")
  btn.icon:SetAllPoints()
  btn:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  btn:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")
end

for page = 1, #CALLS do
  local row = CreateFrame("Frame", nil, f)
  row.page = page
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints(); row.bg:SetColorTexture(1, 0.82, 0, 0.10)
  row.mark = row:CreateTexture(nil, "BORDER")
  row.mark:SetPoint("TOPLEFT"); row.mark:SetPoint("BOTTOMLEFT"); row.mark:SetWidth(2)
  row.mark:SetColorTexture(1, 0.82, 0, 1)

  -- radio: secure click handler, also works in combat
  local radio = CreateFrame("CheckButton", "NodoTotemsRadio" .. page, row, "SecureHandlerClickTemplate")
  radio:SetSize(16, 16)
  radio:SetPoint("LEFT", 6, 0)
  radio:SetNormalAtlas("common-radiobutton-circle")
  radio:SetHighlightAtlas("common-radiobutton-circle", "ADD")
  radio:GetHighlightTexture():SetAlpha(0.2)
  radio:SetCheckedTexture(radio:CreateTexture())
  radio:GetCheckedTexture():SetAtlas("common-radiobutton-dot")
  radio:SetID(page)
  radio:SetAttribute("callspell", CALLS[page])
  radio:SetFrameRef("cast", castBtn)
  radio:SetFrameRef("owner", selector)
  radio:SetAttribute("_onclick", [=[
    self:GetFrameRef("cast"):SetAttribute("spell", self:GetAttribute("callspell"))
    self:GetFrameRef("owner"):SetAttribute("selected", self:GetID())
  ]=])
  radio:HookScript("OnClick", function() C_Timer.After(0, refreshIconsProxy) end)
  row.radio = radio

  -- call spell: click casts this call directly
  local call = CreateFrame("Button", "NodoTotemsCall" .. page, row, "SecureActionButtonTemplate")
  call:RegisterForClicks("AnyDown", "AnyUp")
  call:SetAttribute("type", "spell")
  call:SetAttribute("spell", CALLS[page])
  iconTexture(call)
  call.icon:SetTexture(spellIcon(CALLS[page]))
  call.hotkey = call:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
  call.hotkey:SetPoint("TOPRIGHT", -1, -2)
  call.hotkey:SetJustifyH("RIGHT")
  setTooltip(call, function() GameTooltip:SetSpellByID(CALLS[page]) end)
  row.call = call

  row.sep = row:CreateTexture(nil, "ARTWORK")
  row.sep:SetColorTexture(0.23, 0.20, 0.13, 1)
  row.sep:SetWidth(1)

  -- totem slots: left click casts this totem, right click opens the totem choice
  row.slots = {}
  for i, slot in ipairs(SLOTS) do
    local b = CreateFrame("Button", "NodoTotemsSlot" .. page .. "_" .. i, row, "SecureActionButtonTemplate")
    b:RegisterForClicks("AnyDown", "AnyUp")
    b:SetAttribute("type1", "action")
    b:SetAttribute("action", actionFor(page, slot))
    b.page, b.slot = page, slot
    iconTexture(b)
    b.sel = b:CreateTexture(nil, "OVERLAY")
    b.sel:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    b.sel:SetBlendMode("ADD")
    b.sel:SetVertexColor(1, 0.82, 0.2)
    b.sel:SetPoint("CENTER")
    b.sel:Hide()
    setTooltip(b, function(self)
      local action = actionFor(self.page, self.slot)
      if HasAction(action) then GameTooltip:SetAction(action) else GameTooltip:SetText(EMPTY_SLOT or "Empty") end
      GameTooltip:AddLine("Right-click: choose totem", 0.6, 0.6, 0.6)
    end)
    b:HookScript("OnClick", function(self, button, down)
      if button == "RightButton" and not down then flyout.Toggle(self) end
    end)
    row.slots[i] = b
  end

  rows[page] = row
end

---------------------------------------------------------------------------
-- Totem choice (secure "multispell" buttons, shown out of combat only)
---------------------------------------------------------------------------
-- opens to the right of the window, level with the clicked row, so it never covers a call
local ELEMENT_NAMES = { [1] = "Fire", [2] = "Earth", [3] = "Water", [4] = "Air" }
local FLY_PAD, FLY_TITLE = 6, 18
flyout = CreateFrame("Frame", "NodoTotemsFlyout", f, BackdropTemplateMixin and "BackdropTemplate" or nil)
flyout:SetFrameStrata("DIALOG")
flyout:SetClampedToScreen(true)
flyout:EnableMouse(true)
flyout:Hide()
flyout.bg = flyout:CreateTexture(nil, "BACKGROUND")
flyout.bg:SetAtlas("damagemeters-background")
flyout.bg:SetAllPoints()
if flyout.SetBackdrop then
  flyout:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  flyout:SetBackdropBorderColor(0.79, 0.64, 0.15, 1)
end
flyout.title = flyout:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
flyout.title:SetPoint("TOPLEFT", FLY_PAD, -4)
flyout.buttons = {}

local function flyoutButton(i)
  local b = flyout.buttons[i]
  if b then return b end
  b = CreateFrame("Button", "NodoTotemsFlyoutButton" .. i, flyout, "SecureActionButtonTemplate")
  -- both: the secure template acts on key-down when the ActionButtonUseKeyDown CVar is set (default)
  b:RegisterForClicks("AnyDown", "AnyUp")
  b:SetAttribute("type", "multispell")
  iconTexture(b)
  b:HookScript("PostClick", function(_, _, down)
    if down then return end -- hide once, after the release
    C_Timer.After(0, function() if not InCombatLockdown() then flyout:Hide() end end)
  end)
  setTooltip(b, function(self)
    if self.spellId and self.spellId > 0 then GameTooltip:SetSpellByID(self.spellId)
    else GameTooltip:SetText(EMPTY_SLOT or "Empty") end
  end)
  flyout.buttons[i] = b
  return b
end

function flyout.Toggle(slotBtn)
  if InCombatLockdown() then return end
  if flyout:IsShown() and flyout.owner == slotBtn then flyout:Hide(); return end
  local spells = { 0, GetMultiCastTotemSpells(slotBtn.slot) }
  local size = math.max(20, opt.icon - 4)
  local action = actionFor(slotBtn.page, slotBtn.slot)
  for i, id in ipairs(spells) do
    local b = flyoutButton(i)
    b:SetSize(size, size)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", flyout, "TOPLEFT", FLY_PAD + (i - 1) * (size + 3), -FLY_TITLE - 2)
    b:SetAttribute("action", action)
    b:SetAttribute("spell", id)
    b.spellId = id
    if id == 0 then
      b.icon:SetTexture(TOTEMBAR_TEX)
      b.icon:SetTexCoord(unpack(EMPTY[slotBtn.slot]))
    else
      b.icon:SetTexture(spellIcon(id))
      b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    b:Show()
  end
  for i = #spells + 1, #flyout.buttons do flyout.buttons[i]:Hide() end
  flyout.title:SetText("Choose " .. (ELEMENT_NAMES[slotBtn.slot] or "") .. " totem")
  flyout:SetSize(math.max(#spells * (size + 3) - 3 + 2 * FLY_PAD, (flyout.title:GetStringWidth() or 0) + 2 * FLY_PAD),
    size + FLY_TITLE + 2 + FLY_PAD)
  flyout:ClearAllPoints()
  local mode = opt.flyoutPos or 1
  if mode == 1 then
    -- at the cursor, with the first totem right under it
    -- (GetCursorPosition is in screen pixels; convert to this frame's scale)
    local cx, cy = GetCursorPosition()
    local sc = flyout:GetEffectiveScale()
    flyout:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT",
      cx / sc - FLY_PAD - size / 2, cy / sc + FLY_TITLE + 2 + size / 2)
  elseif mode == 2 then
    -- above or below the window, in the clicked slot's column; never over a call row
    local below = (f:GetTop() or 0) * f:GetEffectiveScale() > (UIParent:GetHeight() * UIParent:GetEffectiveScale()) / 2
    -- start the panel at the slot's column
    local dx = (slotBtn:GetLeft() or 0) - (f:GetLeft() or 0) - FLY_PAD
    flyout:ClearAllPoints()
    flyout:SetPoint(below and "TOPLEFT" or "BOTTOMLEFT", f, below and "BOTTOMLEFT" or "TOPLEFT", dx, below and -4 or 4)
  else
    flyout:SetPoint("LEFT", slotBtn:GetParent(), "RIGHT", 6, 0)
  end
  if flyout.owner and flyout.owner.sel then flyout.owner.sel:Hide() end
  flyout.owner = slotBtn
  slotBtn.sel:Show()
  flyout:Show()
end
flyout:SetScript("OnHide", function(self)
  if self.owner and self.owner.sel then self.owner.sel:Hide() end
end)
flyout:SetScript("OnUpdate", function(self, dt)
  if self:IsMouseOver() or (self.owner and self.owner:IsMouseOver()) then self.idle = 0
  else
    self.idle = (self.idle or 0) + dt
    if self.idle > 2 and not InCombatLockdown() then self:Hide() end
  end
end)

---------------------------------------------------------------------------
-- Refresh: icons/selection (always), layout/attributes (out of combat)
---------------------------------------------------------------------------
local function selectedPage() return selector:GetAttribute("selected") or db.selected or 1 end

function refreshIcons()
  local sel = selectedPage()
  for page, row in ipairs(rows) do
    local on = (page == sel)
    row.radio:SetChecked(on)
    row.bg:SetShown(on); row.mark:SetShown(on)
    for _, b in ipairs(row.slots) do
      local tex = GetActionTexture(actionFor(page, b.slot))
      if tex then
        b.icon:SetTexture(tex); b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      else
        b.icon:SetTexture(TOTEMBAR_TEX); b.icon:SetTexCoord(unpack(EMPTY[b.slot]))
      end
    end
  end
  title:SetText(spellName(CALLS[sel]) or "NodoTotems")
end

local lastError
local function doLayout()

  -- known calls only; keep a valid selection
  local known = {}
  for page in ipairs(rows) do known[page] = spellKnown(CALLS[page]) end
  local sel = db.selected or 1
  if not known[sel] then
    sel = nil
    for page in ipairs(rows) do if known[page] then sel = page; break end end
  end
  db.selected = sel or 1
  castBtn:SetAttribute("spell", CALLS[db.selected])
  selector:SetAttribute("selected", db.selected)
  projectionBtn:SetAttribute("spell", projectionSpell())

  local size, gap = opt.icon, 3
  local rowH = size + 6
  local y, width = -HEADER + 2, 0
  for page, row in ipairs(rows) do
    if known[page] then
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", f, "TOPLEFT", 2, y)
      row:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, y)
      row:SetHeight(rowH)
      -- protected buttons may only be anchored to frames, never to regions (textures):
      -- every button is placed relative to the row frame, the separator follows the call button
      local x = 6 + 16 + 6
      row.call:SetSize(size, size)
      row.call:ClearAllPoints()
      row.call:SetPoint("LEFT", row, "LEFT", x, 0)
      x = x + size + 5
      row.sep:ClearAllPoints()
      row.sep:SetPoint("LEFT", row, "LEFT", x, 0)
      row.sep:SetHeight(size - 4)
      x = x + 1 + 5
      local count = 0
      for i, b in ipairs(row.slots) do
        b:SetAttribute("action", actionFor(page, b.slot))
        if slotAvailable(b.slot) then
          b:SetSize(size, size)
          b.sel:SetSize(size * 1.8, size * 1.8)
          b:ClearAllPoints()
          b:SetPoint("LEFT", row, "LEFT", x, 0)
          x = x + size + gap
          b:Show()
          count = count + 1
        else
          b:Hide()
        end
      end
      width = math.max(width, x - gap + 8)
      row:Show()
      y = y - rowH
    else
      row:Hide()
    end
  end
  f:SetSize(math.max(width, 190), -y + 6)
  refreshIcons()
end

local function updateLayout()
  if InCombatLockdown() then pendingUpdate = true; return end
  pendingUpdate = false
  local ok, err = xpcall(doLayout, function(e) return tostring(e) .. "\n" .. (debugstack and debugstack(2, 6, 0) or "") end)
  if not ok then
    if lastError ~= err then msg("|cffff5555layout error:|r " .. tostring(err):match("^[^\n]*") .. "  (/nto debug for details)") end
    lastError = err
  else
    lastError = nil
  end
end

local function applyStyle()
  if InCombatLockdown() then pendingUpdate = true; return end
  background:SetAlpha(opt.alpha)
  f:SetScale(opt.scale)
  updateLayout()
end

selector:HookScript("OnAttributeChanged", function(_, name, value)
  if name == "selected" and value then db.selected = value; refreshIcons() end
end)

---------------------------------------------------------------------------
-- Blizzard totem bar
---------------------------------------------------------------------------
-- Hidden with the game's own "always hidden" roleset tag: runs none of Blizzard's code and
-- writes nothing of Blizzard's, so it can't taint Edit Mode or the action bars. Removing the
-- tag brings the bar back. Not allowed in combat, so a change then waits for the fight to end.
local BLOCK_TAG = "alwaysBlocked"
local blizzTagged = false
local inEditMode = false

local function applyBlizzardBar()
  local bar = MultiCastActionBarFrame
  if not bar or not opt then return end
  if InCombatLockdown() then pendingUpdate = true; return end
  local hide = opt.hideBlizzard and not inEditMode
  if bar.AddRoleset then
    if hide and not blizzTagged then
      if pcall(bar.AddRoleset, bar, BLOCK_TAG) then blizzTagged = true end
    elseif not hide and blizzTagged then
      if pcall(bar.RemoveRoleset, bar, BLOCK_TAG) then blizzTagged = false end
    end
  end
end

if EditModeManagerFrame then
  EditModeManagerFrame:HookScript("OnShow", function() inEditMode = true; applyBlizzardBar() end)
  EditModeManagerFrame:HookScript("OnHide", function() inEditMode = false; applyBlizzardBar() end)
end

---------------------------------------------------------------------------
-- Settings (Options -> AddOns -> NodoTotems) and gear menu
---------------------------------------------------------------------------
local category

local function registerSettings()
  if category or not (Settings and Settings.RegisterVerticalLayoutCategory) then return end
  category = Settings.RegisterVerticalLayoutCategory("NodoTotems")

  local function add(key, name, varType)
    local s = Settings.RegisterAddOnSetting(category, "NodoTotems_" .. key, key, opt, varType, name, DEFAULTS[key])
    s:SetValueChangedCallback(function() applyStyle(); applyBlizzardBar() end)
    return s
  end

  Settings.CreateCheckbox(category, add("hideBlizzard", "Hide Blizzard Totem Bar", Settings.VarType.Boolean),
    "Hides Blizzard's own totem bar while NodoTotems is active.")

  local function flyoutOptions()
    local c = Settings.CreateControlTextContainer()
    c:Add(1, "At the cursor")
    c:Add(2, "Above / below the window")
    c:Add(3, "Beside the window")
    return c:GetData()
  end
  Settings.CreateDropdown(category, add("flyoutPos", "Totem Choice Position", Settings.VarType.Number), flyoutOptions,
    "Where the totem choice opens when you right-click a slot.")

  local function slider(key, name, minV, maxV, step, fmt, tooltip)
    local o = Settings.CreateSliderOptions(minV, maxV, step)
    o:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, fmt)
    Settings.CreateSlider(category, add(key, name, Settings.VarType.Number), o, tooltip)
  end
  local plain = function(v) return tostring(math.floor(v + 0.5)) end
  local pct = function(v) return math.floor(v * 100 + 0.5) .. "%" end
  slider("icon",  "Icon Size",  20,  48,  1,    plain, "Size of the totem icons.")
  slider("scale", "Scale",      0.5, 2.0, 0.05, pct,   "Scales the whole window.")
  slider("alpha", "Background", 0,   1,   0.05, pct,   "Opacity of the window background.")

  Settings.RegisterAddOnCategory(category)
end

local function openSettings()
  if InCombatLockdown() then msg("Settings can't be opened in combat."); return end
  if category then Settings.OpenToCategory(category:GetID()) end
end

local function setShown(show)
  if InCombatLockdown() then msg("Can't show or hide the window in combat."); return end
  f:SetShown(show); db.hidden = not show
end

gear:SetupMenu(function(_, root)
  root:CreateButton("Settings", openSettings)
  root:CreateDivider()
  root:CreateButton("Hide Window", function() setShown(false) end)
end)
close:SetScript("OnClick", function() setShown(false) end)
close:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText("Hide (/nto to show)"); GameTooltip:Show()
end)
close:SetScript("OnLeave", function() GameTooltip:Hide() end)

---------------------------------------------------------------------------
-- Key binding labels (Options -> Keybindings -> AddOns -> NodoTotems)
---------------------------------------------------------------------------
-- no header: Forever's keybinding list draws an addon header as an empty gap,
-- so every name starts with "NodoTotems:"
_G["BINDING_NAME_CLICK NodoTotemsCastButton:LeftButton"] = "NodoTotems: Cast selected totem call"
_G["BINDING_NAME_CLICK NodoTotemsProjectionButton:LeftButton"] = "NodoTotems: Totemic Call (relocate totems)"
_G["BINDING_NAME_CLICK NodoTotemsRecallButton:LeftButton"] = "NodoTotems: Totemic Recall"
local CALL_LABELS = { "Call of the Elements", "Call of the Ancestors", "Call of the Spirits" }
for page, label in ipairs(CALL_LABELS) do
  _G["BINDING_NAME_CLICK NodoTotemsCall" .. page .. ":LeftButton"] = "NodoTotems: Cast " .. label
  _G["BINDING_NAME_CLICK NodoTotemsRadio" .. page .. ":LeftButton"] = "NodoTotems: Select " .. label
end

-- show the key bound to each call on its icon (like Blizzard's action bars)
local function updateHotkeys()
  for page, row in ipairs(rows) do
    local key = GetBindingKey("CLICK NodoTotemsCall" .. page .. ":LeftButton")
    local text = key and GetBindingText and GetBindingText(key, true) or key or ""
    row.call.hotkey:SetText(text)
  end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("SPELLS_CHANGED")
ev:RegisterEvent("UPDATE_MULTI_CAST_ACTIONBAR")
ev:RegisterEvent("ACTIONBAR_SLOT_CHANGED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("UPDATE_BINDINGS")

ev:SetScript("OnEvent", function(_, event, arg)
  if event == "ADDON_LOADED" and arg == ADDON then
    NodoTotemsDB = NodoTotemsDB or {}
    db = NodoTotemsDB
    db.opt = db.opt or {}
    for k, v in pairs(DEFAULTS) do if db.opt[k] == nil then db.opt[k] = v end end
    opt = db.opt
    if db.pos then f:ClearAllPoints(); f:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4]) end
    registerSettings()

  elseif not db then
    return

  elseif event == "PLAYER_LOGIN" then
    local _, class = UnitClass("player")
    if class ~= "SHAMAN" then f:Hide(); ev:UnregisterAllEvents(); return end
    applyStyle()
    applyBlizzardBar()
    if db.hidden then f:Hide() end

  elseif event == "PLAYER_REGEN_ENABLED" then
    if pendingUpdate then applyStyle(); applyBlizzardBar() end

  elseif event == "PLAYER_ENTERING_WORLD" then
    -- spell book and totem data are complete only from here on (not yet at PLAYER_LOGIN)
    applyStyle()
    applyBlizzardBar()
    updateHotkeys()
    C_Timer.After(1, function() applyStyle() end)

  elseif event == "SPELLS_CHANGED" or event == "UPDATE_MULTI_CAST_ACTIONBAR" then
    updateLayout()

  elseif event == "UPDATE_BINDINGS" then
    updateHotkeys()

  elseif event == "ACTIONBAR_SLOT_CHANGED" then
    refreshIcons()
  end
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- Diagnostics: what the client reports for calls, slots and actions
---------------------------------------------------------------------------
local function describe(...)
  local n = select("#", ...)
  local parts = {}
  for i = 1, n do
    local v = select(i, ...)
    if issecretvalue and issecretvalue(v) then parts[#parts + 1] = "<secret>"
    else parts[#parts + 1] = tostring(v) end
  end
  return n .. " value(s): " .. table.concat(parts, ", ")
end

local copyWin
local function showCopyWindow(text)
  if not copyWin then
    copyWin = CreateFrame("Frame", "NodoTotemsCopyWindow", UIParent)
    copyWin:SetSize(520, 360)
    copyWin:SetPoint("CENTER")
    copyWin:SetFrameStrata("DIALOG")
    copyWin:SetMovable(true); copyWin:EnableMouse(true); copyWin:SetClampedToScreen(true)
    copyWin:RegisterForDrag("LeftButton")
    copyWin:SetScript("OnDragStart", copyWin.StartMoving)
    copyWin:SetScript("OnDragStop", copyWin.StopMovingOrSizing)
    local bg = copyWin:CreateTexture(nil, "BACKGROUND", nil, 0)
    bg:SetAtlas("damagemeters-background"); bg:SetAllPoints(); bg:SetAlpha(0.95)
    local hd = copyWin:CreateTexture(nil, "BACKGROUND", nil, 1)
    hd:SetAtlas("ui-damagemeters-header-bar"); hd:SetHeight(HEADER)
    hd:SetPoint("TOPLEFT"); hd:SetPoint("TOPRIGHT")
    local t = copyWin:CreateFontString(nil, "OVERLAY", "GameFontNormalMed1")
    t:SetPoint("TOPLEFT", 8, -9); t:SetText("NodoTotems Debug  |cffa89878(Ctrl+A, Ctrl+C)|r")
    local x = CreateFrame("Button", nil, copyWin)
    x:SetSize(18, 19); x:SetPoint("TOPRIGHT", -3, -5)
    x:SetNormalAtlas("ui-questtrackerbutton-collapse-all")
    x:SetPushedAtlas("ui-questtrackerbutton-collapse-all-pressed")
    x:SetHighlightAtlas("ui-questtrackerbutton-red-highlight", "ADD")
    x:SetScript("OnClick", function() copyWin:Hide() end)
    local sf = CreateFrame("ScrollFrame", nil, copyWin, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 10, -HEADER - 4)
    sf:SetPoint("BOTTOMRIGHT", -30, 10)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true); eb:SetAutoFocus(false)
    eb:SetFontObject(ChatFontNormal)
    eb:SetWidth(470)
    eb:SetScript("OnEscapePressed", function() copyWin:Hide() end)
    sf:SetScrollChild(eb)
    copyWin.edit = eb
  end
  copyWin.edit:SetText(text)
  copyWin:Show()
  copyWin.edit:SetFocus()
  copyWin.edit:HighlightText()
end

local function debugDump()
  local out = { "NodoTotems " .. (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?")
    .. "  |  " .. date("%Y-%m-%d %H:%M:%S") .. "  |  in combat: " .. tostring(InCombatLockdown()) }
  local function try(label, fn, ...)
    local res = { pcall(fn, ...) }
    if res[1] then out[#out + 1] = label .. " -> " .. describe(select(2, unpack(res)))
    else out[#out + 1] = label .. " -> ERROR " .. tostring(res[2]) end
  end
  local bar = C_ActionBar and C_ActionBar.GetMultiCastBarIndex
  if bar then try("GetMultiCastBarIndex", bar) end
  for page, id in ipairs(CALLS) do
    try("call " .. page .. " (" .. id .. ") known", spellKnown, id)
    if IsPlayerSpell then try("  IsPlayerSpell", IsPlayerSpell, id) end
  end
  for _, slot in ipairs(SLOTS) do
    try("GetMultiCastTotemSpells(" .. slot .. ")", GetMultiCastTotemSpells, slot)
    local action = actionFor(1, slot)
    try("  action " .. action .. " texture", GetActionTexture, action)
  end
  try("Blizzard bar numActiveSlots", function() return MultiCastActionBarFrame and MultiCastActionBarFrame.numActiveSlots end)
  for page, row in ipairs(rows) do
    local shown = 0
    for _, b in ipairs(row.slots) do if b:IsShown() then shown = shown + 1 end end
    out[#out + 1] = "NodoTotems row " .. page .. ": shown=" .. tostring(row:IsShown()) .. ", slots shown=" .. shown
  end
  forEachBookSpell(function(id, name)
    if name:lower():find("totem") or name:lower():find("projec") then out[#out + 1] = "  book: " .. id .. " " .. name end
  end)
  out[#out + 1] = "last layout error: " .. tostring(lastError)
  out[#out + 1] = "selected=" .. tostring(selectedPage()) .. ", cast spell=" .. tostring(castBtn:GetAttribute("spell"))
    .. ", projection=" .. tostring(projectionBtn:GetAttribute("spell"))
  showCopyWindow(table.concat(out, "\n"))
end

SLASH_NODOTOTEMS1 = "/nto"
SLASH_NODOTOTEMS2 = "/nodototems"
SlashCmdList.NODOTOTEMS = function(m)
  m = (m or ""):lower():match("^%s*(.-)%s*$")
  if m == "config" or m == "options" then
    openSettings()
  elseif m == "debug" then
    debugDump()
  elseif m == "" or m == "toggle" then
    setShown(not f:IsShown())
  else
    msg("/nto (show/hide), /nto config, /nto debug")
  end
end
