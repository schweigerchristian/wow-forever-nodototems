-- NodoTotems: shows all three totem calls (Elements / Ancestors / Spirits) at once,
-- lets you pick the active one (right-click its icon) and cast it via key binding.
-- Built only from secure Blizzard mechanisms (SecureActionButton "spell", "action",
-- "multispell" and SecureHandlerClick), so it works in combat without taint.

local ADDON = ...
local db, opt

local DEFAULTS = { icon = 30, scale = 1.0, alpha = 0.8, hideBlizzard = true, flyoutPos = 4, maxRank = true }
-- flyoutPos: 1 = at the cursor, 2 = above/below the window, 3 = beside the window, 4 = below the cursor (default)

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

local pendingUpdate = false
local prepareFlyoutAttributesProxy -- set once the totem choice exists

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
  if not InCombatLockdown() and prepareFlyoutAttributesProxy then prepareFlyoutAttributesProxy() end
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

-- protected owner that holds the selection; the (hidden) select buttons write to it in combat
local selector = CreateFrame("Frame", "NodoTotemsSelector", UIParent, "SecureHandlerBaseTemplate")

---------------------------------------------------------------------------
-- Rows: call | 4 totem slots
---------------------------------------------------------------------------
local rows = {}
local flyout -- forward
local refreshIcons -- forward
local refreshCooldownsProxy -- forward
local upgradesList = {}
local function upgradesProxy() return upgradesList end
local function refreshIconsProxy() if refreshIcons then refreshIcons() end end

local function setTooltip(owner, fn)
  owner:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); fn(self); GameTooltip:Show()
  end)
  owner:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Press feedback like Blizzard's action buttons: the pressed frame shows while the button is
-- down - for mouse clicks and for key bindings (CLICK bindings never set the pushed state).
-- Only a texture is shown/hidden, so this also works in combat.
local PRESS_ATLAS = "UI-HUD-ActionBar-IconFrame-Down"
local function hasAtlas(name) return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil end

local function setPressed(btn, down)
  if not btn or not btn.press then return end
  btn.press:SetShown(down and true or false)
  if down then
    btn.pressToken = (btn.pressToken or 0) + 1
    local token = btn.pressToken
    -- safety: release that never arrives (mouse dragged away, binding interrupted)
    C_Timer.After(0.5, function() if btn.pressToken == token then btn.press:Hide() end end)
  end
end

local function iconTexture(btn)
  btn.icon = btn:CreateTexture(nil, "ARTWORK")
  btn.icon:SetAllPoints()
  -- same mouseover / pressed frames as Blizzard's action buttons (ActionButtonTemplate:
  -- 46x45 atlas on a 45x45 button, anchored top left), old textures as fallback
  if hasAtlas("UI-HUD-ActionBar-IconFrame-Mouseover") then
    btn:SetHighlightAtlas("UI-HUD-ActionBar-IconFrame-Mouseover")
  else
    btn:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  end
  local hl = btn:GetHighlightTexture()
  hl:ClearAllPoints(); hl:SetPoint("TOPLEFT"); hl:SetPoint("BOTTOMRIGHT", 1, 0)

  btn.press = btn:CreateTexture(nil, "OVERLAY", nil, -1)
  if hasAtlas(PRESS_ATLAS) then
    btn.press:SetAtlas(PRESS_ATLAS)
  else
    btn.press:SetTexture("Interface\\Buttons\\UI-Quickslot-Depress")
  end
  btn.press:SetPoint("TOPLEFT"); btn.press:SetPoint("BOTTOMRIGHT", 1, 0)
  btn.press:Hide()
  btn:HookScript("PreClick", function(self, _, down) setPressed(self, down) end)
  btn:HookScript("OnMouseUp", function(self) setPressed(self, false) end)
  btn:HookScript("OnHide", function(self) self.press:Hide() end)

  -- cooldown: the icon darkens and fills up again clockwise, like Blizzard's action buttons
  btn.cooldown = CreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
  btn.cooldown:SetAllPoints(btn.icon)
  btn.cooldown:SetDrawEdge(false)
end

-- Cooldown of an action slot or a spell onto a button's cooldown frame. On 12.x clients the
-- start/duration values can be secret for addons; the game passes them through Duration
-- objects, which the cooldown frame accepts. Older clients get the plain values.
-- No arithmetic or comparison on the values here, so secret values never cause an error.
local function setCooldown(btn, action, spellID)
  local cd = btn and btn.cooldown
  if not cd then return end
  if not (action or spellID) then cd:Clear(); return end
  if cd.SetCooldownFromDurationObject then
    local dur
    if action and C_ActionBar and C_ActionBar.GetActionCooldownDuration then
      dur = C_ActionBar.GetActionCooldownDuration(action)
    elseif spellID and C_Spell and C_Spell.GetSpellCooldownDuration then
      dur = C_Spell.GetSpellCooldownDuration(spellID)
    end
    if dur then
      if pcall(cd.SetCooldownFromDurationObject, cd, dur) then return end
    end
  end
  local start, duration, modRate
  if action then
    if C_ActionBar and C_ActionBar.GetActionCooldown then
      local info = C_ActionBar.GetActionCooldown(action)
      if info then start, duration, modRate = info.startTime, info.duration, info.modRate end
    elseif GetActionCooldown then
      start, duration, _, modRate = GetActionCooldown(action)
    end
  else
    if C_Spell and C_Spell.GetSpellCooldown then
      local info = C_Spell.GetSpellCooldown(spellID)
      if info then start, duration, modRate = info.startTime, info.duration, info.modRate end
    elseif GetSpellCooldown then
      start, duration, _, modRate = GetSpellCooldown(spellID)
    end
  end
  if start and duration then
    if not pcall(cd.SetCooldown, cd, start, duration, modRate) then cd:Clear() end
  else
    cd:Clear()
  end
end

for page = 1, #CALLS do
  local row = CreateFrame("Frame", nil, f)
  row.page = page
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints(); row.bg:SetColorTexture(1, 0.82, 0, 0.10)
  row.mark = row:CreateTexture(nil, "BORDER")
  row.mark:SetPoint("TOPLEFT"); row.mark:SetPoint("BOTTOMLEFT"); row.mark:SetWidth(3)
  row.mark:SetColorTexture(1, 0.82, 0, 1)

  -- radio: secure click handler, also works in combat
  local radio = CreateFrame("CheckButton", "NodoTotemsRadio" .. page, row, "SecureHandlerClickTemplate")
  -- not shown: the selection is made by right-clicking the call icon (which clicks this
  -- button securely) or by the "select call" key bindings
  radio:SetSize(1, 1)
  radio:SetPoint("LEFT")
  radio:Hide()
  radio:SetID(page)
  radio:SetAttribute("callspell", CALLS[page])
  radio:SetAttribute("callname", spellName(CALLS[page]) or "")
  radio:SetFrameRef("cast", castBtn)
  radio:SetFrameRef("owner", selector)
  radio:SetAttribute("_onclick", [=[
    local cast, owner = self:GetFrameRef("cast"), self:GetFrameRef("owner")
    cast:SetAttribute("spell", self:GetAttribute("callspell"))
    -- used while a rank upgrade is pending (cast button is then a macro, see applyUpgrades)
    cast:SetAttribute("macrotext", (owner:GetAttribute("upgrade") or "") .. "/cast " .. self:GetAttribute("callname"))
    owner:SetAttribute("selected", self:GetID())
  ]=])
  radio:HookScript("OnClick", function() C_Timer.After(0, refreshIconsProxy) end)
  radio:SetChecked(false)
  row.radio = radio

  -- call spell: left click casts this call directly, right click selects it
  local call = CreateFrame("Button", "NodoTotemsCall" .. page, row, "SecureActionButtonTemplate")
  call:RegisterForClicks("AnyDown", "AnyUp")
  call:SetAttribute("type1", "spell")
  call:SetAttribute("spell", CALLS[page])
  call:SetAttribute("type2", "click")
  call:SetAttribute("clickbutton2", radio)
  iconTexture(call)
  call.icon:SetTexture(spellIcon(CALLS[page]))
  -- key label above the cooldown swipe (the swipe is a child frame and covers the button's own textures)
  call.overlay = CreateFrame("Frame", nil, call)
  call.overlay:SetAllPoints()
  call.overlay:SetFrameLevel(call.cooldown:GetFrameLevel() + 1)
  call.hotkey = call.overlay:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
  call.hotkey:SetPoint("TOPRIGHT", -1, -2)
  call.hotkey:SetJustifyH("RIGHT")
  -- selected call: gold border like an active stance/aura, plus the gold bar at the row start
  call.sel = call:CreateTexture(nil, "OVERLAY")
  call.sel:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
  call.sel:SetBlendMode("ADD")
  call.sel:SetVertexColor(1, 0.82, 0.2)
  call.sel:SetPoint("CENTER")
  call.sel:Hide()
  setTooltip(call, function()
    GameTooltip:SetSpellByID(CALLS[page])
    GameTooltip:AddLine("Right-click: select for the cast binding", 0.6, 0.6, 0.6)
  end)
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
      for _, u in ipairs(upgradesProxy()) do
        if u.action == action then
          GameTooltip:AddLine("Higher rank known - applied with the next call", 1, 0.5, 0.1)
        end
      end
      GameTooltip:AddLine("Right-click: choose totem", 0.6, 0.6, 0.6)
    end)
    row.slots[i] = b
  end

  rows[page] = row
end

-- Shift+T (cast the selected call) presses the visible call button of the selected row
castBtn:HookScript("PreClick", function(self, _, down)
  local page = selector:GetAttribute("selected") or (NodoTotemsDB and NodoTotemsDB.selected) or 1
  local row = rows[page]
  if row then setPressed(row.call, down) end
end)

---------------------------------------------------------------------------
-- Totem choice: opened, filled, placed and closed by secure snippets, so it also
-- works in combat. Each slot carries its totem list and geometry as attributes,
-- prepared out of combat in updateLayout (see prepareFlyoutAttributes).
---------------------------------------------------------------------------
local ELEMENT_NAMES = { [1] = "Fire", [2] = "Earth", [3] = "Water", [4] = "Air" }
local FLY_PAD, FLY_TITLE, FLY_GAP, FLY_MAX = 6, 18, 3, 8

-- only the secure handler template: a second template with its own OnLoad (BackdropTemplate)
-- would replace the handler's OnLoad and leave the frame without SetFrameRef & co.
flyout = CreateFrame("Frame", "NodoTotemsFlyout", f, "SecureHandlerBaseTemplate")
flyout:SetFrameStrata("DIALOG")
flyout:SetClampedToScreen(true)
flyout:EnableMouse(true)
flyout:Hide()
flyout.bg = flyout:CreateTexture(nil, "BACKGROUND")
flyout.bg:SetAtlas("damagemeters-background")
flyout.bg:SetAllPoints()
-- 1 px gold border drawn with four textures
for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
                        { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
  local t = flyout:CreateTexture(nil, "BORDER")
  t:SetColorTexture(0.79, 0.64, 0.15, 1)
  t:SetPoint(side[1]); t:SetPoint(side[2])
  if side[3] then t:SetHeight(1) else t:SetWidth(1) end
end
flyout.title = flyout:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
flyout.title:SetPoint("TOPLEFT", FLY_PAD, -4)
flyout.buttons = {}
flyout:SetAttribute("pad", FLY_PAD)
flyout:SetAttribute("titleh", FLY_TITLE)
flyout:SetAttribute("gap", FLY_GAP)
flyout:SetAttribute("max", FLY_MAX)

for i = 1, FLY_MAX do
  local b = CreateFrame("Button", "NodoTotemsFlyoutButton" .. i, flyout, "SecureActionButtonTemplate")
  -- both: the secure template acts on key-down when the ActionButtonUseKeyDown CVar is set (default)
  b:RegisterForClicks("AnyDown", "AnyUp")
  b:SetAttribute("type", "multispell")
  iconTexture(b)
  b:Hide()
  setTooltip(b, function(self)
    local id = tonumber(self:GetAttribute("spell"))
    if id and id > 0 then GameTooltip:SetSpellByID(id) else GameTooltip:SetText(EMPTY_SLOT or "Empty") end
  end)
  -- close after the choice: on release, which comes after the action in both CVar modes
  SecureHandlerWrapScript(b, "OnClick", flyout,
    [=[ return nil, down and "down" or "up" ]=],
    [=[ if message == "up" then owner:Hide() end ]=])
  -- close when the mouse leaves the whole panel
  SecureHandlerWrapScript(b, "OnLeave", flyout, [=[ if not owner:IsUnderMouse(true) then owner:Hide() end ]=])
  flyout:SetFrameRef("b" .. i, b)
  flyout.buttons[i] = b
end
SecureHandlerWrapScript(flyout, "OnLeave", flyout, [=[ if not self:IsUnderMouse(true) then self:Hide() end ]=])

-- right-click on a slot (runs securely, also in combat)
local OPEN_SNIPPET = [=[
  if button ~= "RightButton" then return end
  if down then return false end
  local fly = owner
  local me = self:GetName()
  if fly:IsShown() and fly:GetAttribute("ownerslot") == me then fly:Hide(); return false end

  local n = self:GetAttribute("ntotems") or 0
  local action = self:GetAttribute("action")
  local size = self:GetAttribute("flysize") or 26
  local pad, titleh, gap, max = fly:GetAttribute("pad"), fly:GetAttribute("titleh"), fly:GetAttribute("gap"), fly:GetAttribute("max")
  local count = math.min(n + 1, max)
  for i = 1, max do
    local b = fly:GetFrameRef("b" .. i)
    if i <= count then
      b:SetAttribute("action", action)
      b:SetAttribute("spell", self:GetAttribute("totem" .. i))
      b:SetWidth(size); b:SetHeight(size)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", fly, "TOPLEFT", pad + (i - 1) * (size + gap), -(titleh + 2))
      b:Show()
    else
      b:Hide()
    end
  end
  local w = math.max(count * (size + gap) - gap + 2 * pad, 150)
  local h = size + titleh + 2 + pad
  fly:SetWidth(w); fly:SetHeight(h)

  fly:ClearAllPoints()
  local mode = fly:GetAttribute("mode") or 1
  local sw = self:GetWidth()
  if mode == 1 then
    -- at the cursor: first totem under the mouse (position inside the clicked slot)
    local mx, my = self:GetMousePosition()
    mx, my = mx or 0.5, my or 0.5
    local sh = self:GetHeight()
    fly:SetPoint("TOPLEFT", self, "BOTTOMLEFT", mx * sw - pad - size / 2, my * sh + titleh + 2 + size / 2)
  elseif mode == 4 then
    -- below the cursor: starts at the mouse horizontally, just under the clicked slot
    local mx = self:GetMousePosition()
    mx = mx or 0.5
    fly:SetPoint("TOPLEFT", self, "BOTTOMLEFT", mx * sw - pad - size / 2, -4)
  elseif mode == 2 then
    -- above or below the window, starting at the slot's column; never over a call row
    if fly:GetAttribute("below") then
      fly:SetPoint("TOPLEFT", self, "BOTTOMLEFT", -pad, -(self:GetAttribute("tobottom") or 0) - 4)
    else
      fly:SetPoint("BOTTOMLEFT", self, "TOPLEFT", -pad, (self:GetAttribute("totop") or 0) + 4)
    end
  else
    -- beside the window, level with the row
    fly:SetPoint("LEFT", self, "RIGHT", (self:GetAttribute("toedge") or 0) + 6, 0)
  end
  fly:SetAttribute("ownerslot", me)
  fly:Show()
  return false
]=]

for _, row in ipairs(rows) do
  for _, b in ipairs(row.slots) do
    b:RegisterForClicks("AnyDown", "AnyUp")
    SecureHandlerWrapScript(b, "OnClick", flyout, OPEN_SNIPPET)
  end
end

-- visuals follow the secure state (textures and text may change in combat)
local function flyoutVisuals()
  local name = flyout:GetAttribute("ownerslot")
  local owner = name and _G[name]
  for _, row in ipairs(rows) do
    for _, b in ipairs(row.slots) do b.sel:SetShown(flyout:IsShown() and b == owner) end
  end
  if not owner then return end
  flyout.title:SetText("Choose " .. (ELEMENT_NAMES[owner.slot] or "") .. " totem")
  for _, b in ipairs(flyout.buttons) do
    local id = tonumber(b:GetAttribute("spell"))
    if id == 0 then
      b.icon:SetTexture(TOTEMBAR_TEX); b.icon:SetTexCoord(unpack(EMPTY[owner.slot]))
    elseif id then
      b.icon:SetTexture(spellIcon(id)); b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
  end
end
flyout:HookScript("OnAttributeChanged", function(_, name) if name == "ownerslot" then flyoutVisuals() end end)
flyout:HookScript("OnShow", flyoutVisuals)
flyout:HookScript("OnShow", function() if refreshCooldownsProxy then refreshCooldownsProxy() end end)
flyout:HookScript("OnHide", flyoutVisuals)

-- out of combat only: close an untouched panel after a few seconds
flyout:HookScript("OnUpdate", function(self, dt)
  if self:IsMouseOver() then self.idle = 0; return end
  self.idle = (self.idle or 0) + dt
  if self.idle > 3 and not InCombatLockdown() then self.idle = 0; self:Hide() end
end)
flyout:HookScript("OnShow", function(self) self.idle = 0 end)

-- out of combat: totem lists and geometry onto each slot, mode/side onto the panel
local function prepareFlyoutAttributes()
  local size = math.max(20, opt.icon - 4)
  flyout:SetAttribute("mode", opt.flyoutPos or 4)
  local top = f:GetTop()
  local screenH = UIParent:GetHeight() * UIParent:GetEffectiveScale()
  flyout:SetAttribute("below", top and (top * f:GetEffectiveScale() > screenH / 2) or false)
  for _, row in ipairs(rows) do
    for _, b in ipairs(row.slots) do
      local list = { GetMultiCastTotemSpells(b.slot) }
      b:SetAttribute("ntotems", #list)
      b:SetAttribute("totem1", 0) -- first choice: empty slot
      for i = 1, FLY_MAX - 1 do b:SetAttribute("totem" .. (i + 1), list[i]) end
      b:SetAttribute("flysize", size)
      -- distances from the slot to the window edges (same scale as the slot)
      local l, r = b:GetLeft(), b:GetRight()
      local bt, bb = b:GetTop(), b:GetBottom()
      local fr, ft, fb = f:GetRight(), f:GetTop(), f:GetBottom()
      if r and fr then b:SetAttribute("toedge", fr - r) end
      if bt and ft then b:SetAttribute("totop", ft - bt) end
      if bb and fb then b:SetAttribute("tobottom", bb - fb) end
    end
  end
end
prepareFlyoutAttributesProxy = prepareFlyoutAttributes

---------------------------------------------------------------------------
-- Highest rank: a totem slot keeps the exact spell (rank) it was set to, so a newly
-- learned rank is not used until the slot is set again. Setting a slot
-- (SetMultiCastSpell) is protected; only a "multispell" secure button on a click may
-- do it. So, out of combat, outdated slots are prepared on hidden multispell buttons,
-- and the next cast of a call (its button or key binding) clicks them first via a
-- secure macro, then casts the call. Without a pending upgrade everything stays a
-- plain spell cast.
---------------------------------------------------------------------------
local MAX_UPGRADES = #CALLS * PER_PAGE
local UPGRADES_PER_CAST = 4
local upgradeBtns = {}
for i = 1, MAX_UPGRADES do
  local b = CreateFrame("Button", "NTUp" .. i, UIParent, "SecureActionButtonTemplate")
  b:RegisterForClicks("AnyDown", "AnyUp")
  b:SetAttribute("type", "multispell")
  b:Hide()
  upgradeBtns[i] = b
end
local upgrades = upgradesList -- pending: { page, slot, action, from, to }
local announced = {}      -- "action:to" already reported in chat

local function rankOf(id)
  local sub
  if C_Spell and C_Spell.GetSpellSubtext then sub = C_Spell.GetSpellSubtext(id)
  elseif GetSpellSubtext then sub = GetSpellSubtext(id) end
  if type(sub) ~= "string" then return 0 end
  return tonumber(sub:match("(%d+)")) or 0
end

local function isSecret(v) return issecretvalue and issecretvalue(v) or false end

-- spell id in an action slot, or nil (empty, not a spell, or not readable)
local function actionSpell(action)
  if not HasAction(action) then return nil end
  local kind, id
  if C_ActionBar and C_ActionBar.GetActionInfo then kind, id = C_ActionBar.GetActionInfo(action)
  elseif GetActionInfo then kind, id = GetActionInfo(action) end
  if isSecret(kind) or isSecret(id) then return nil end
  if kind == "spell" and type(id) == "number" then return id end
  return nil
end

-- highest known rank of the same totem: from the slot's totem list and the spell book
local function highestRank(id, slot)
  local name = spellName(id)
  if not name then return id end
  local best, bestRank = id, rankOf(id)
  local function consider(c)
    if c and c ~= best and spellName(c) == name and spellKnown(c) then
      local r = rankOf(c)
      if r > bestRank then best, bestRank = c, r end
    end
  end
  for _, c in ipairs({ GetMultiCastTotemSpells(slot) }) do consider(c) end
  forEachBookSpell(function(c, n) if n == name then consider(c) end end)
  return best
end

local function rankText(id)
  local r = rankOf(id)
  return r > 0 and ("Rank " .. r) or "?"
end

local function findUpgrades()
  wipe(upgrades)
  if not opt.maxRank then return end
  for page in ipairs(CALLS) do
    if spellKnown(CALLS[page]) then
      for _, slot in ipairs(SLOTS) do
        local action = actionFor(page, slot)
        local id = actionSpell(action)
        if id then
          local best = highestRank(id, slot)
          if best ~= id then
            upgrades[#upgrades + 1] = { page = page, slot = slot, action = action, from = id, to = best }
          end
        end
      end
    end
  end
end

-- out of combat: prepare the hidden buttons and switch the call buttons to the macro
local function applyUpgrades()
  if InCombatLockdown() then pendingUpdate = true; return end
  findUpgrades()
  local lines = {}
  for i, b in ipairs(upgradeBtns) do
    -- a macro holds at most 255 characters: up to 4 slots per cast, the rest with the next one
    local u = i <= UPGRADES_PER_CAST and upgrades[i]
    if u then
      b:SetAttribute("action", u.action)
      b:SetAttribute("spell", u.to)
      -- both a press and a release: the secure button acts on one of them, depending on
      -- the "cast on key down" setting; setting a slot twice does no harm
      lines[#lines + 1] = "/click NTUp" .. i .. " LeftButton 1"
      lines[#lines + 1] = "/click NTUp" .. i .. " LeftButton 0"
    else
      b:SetAttribute("action", nil); b:SetAttribute("spell", nil)
    end
  end
  local prefix = #lines > 0 and (table.concat(lines, "\n") .. "\n") or ""
  selector:SetAttribute("upgrade", prefix)
  local pending = #upgrades > 0
  for page, row in ipairs(rows) do
    local name = spellName(CALLS[page]) or ""
    row.radio:SetAttribute("callname", name)
    if pending then
      row.call:SetAttribute("type1", "macro")
      row.call:SetAttribute("macrotext1", prefix .. "/cast " .. name)
    else
      row.call:SetAttribute("type1", "spell")
      row.call:SetAttribute("macrotext1", nil)
    end
  end
  local sel = selector:GetAttribute("selected") or (db and db.selected) or 1
  castBtn:SetAttribute("macrotext", prefix .. "/cast " .. (spellName(CALLS[sel]) or ""))
  castBtn:SetAttribute("type", pending and "macro" or "spell")

  for _, u in ipairs(upgrades) do
    local key = u.action .. ":" .. u.to
    if not announced[key] then
      announced[key] = true
      msg(format("%s in %s: %s -> %s, applied with your next totem call.", spellName(u.to) or "?",
        spellName(CALLS[u.page]) or "?", rankText(u.from), rankText(u.to)))
    end
  end
end

---------------------------------------------------------------------------
-- Refresh: icons/selection (always), layout/attributes (out of combat)
---------------------------------------------------------------------------
local function selectedPage() return selector:GetAttribute("selected") or db.selected or 1 end

-- cooldowns of calls, totem slots and the open totem choice (textures only, fine in combat)
local function refreshCooldowns()
  for page, row in ipairs(rows) do
    setCooldown(row.call, nil, CALLS[page])
    for _, b in ipairs(row.slots) do
      local action = actionFor(page, b.slot)
      setCooldown(b, HasAction(action) and action or nil)
    end
  end
  if flyout:IsShown() then
    for _, b in ipairs(flyout.buttons) do
      local id = tonumber(b:GetAttribute("spell"))
      setCooldown(b, nil, (id and id > 0) and id or nil)
    end
  end
end
refreshCooldownsProxy = refreshCooldowns

function refreshIcons()
  local sel = selectedPage()
  for page, row in ipairs(rows) do
    local on = (page == sel)
    row.radio:SetChecked(on)
    row.call.sel:SetShown(on)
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
  refreshCooldownsProxy()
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
      local x = 8
      row.call:SetSize(size, size)
      row.call.sel:SetSize(size * 1.8, size * 1.8)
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
  prepareFlyoutAttributes()
  applyUpgrades()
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
  Settings.CreateCheckbox(category, add("maxRank", "Always Use Highest Totem Rank", Settings.VarType.Boolean),
    "When you know a higher rank of a totem in one of your calls, it is put into the call with your next cast of that call.")

  local function flyoutOptions()
    local c = Settings.CreateControlTextContainer()
    c:Add(4, "Below the cursor")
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
ev:RegisterEvent("SPELL_UPDATE_COOLDOWN")
ev:RegisterEvent("ACTIONBAR_UPDATE_COOLDOWN")

ev:SetScript("OnEvent", function(_, event, arg)
  if event == "ADDON_LOADED" and arg == ADDON then
    NodoTotemsDB = NodoTotemsDB or {}
    db = NodoTotemsDB
    db.opt = db.opt or {}
    for k, v in pairs(DEFAULTS) do if db.opt[k] == nil then db.opt[k] = v end end
    -- 1.4.1: "Below the cursor" became the default; move the old default over once
    if (db.optVersion or 0) < 2 then
      if db.opt.flyoutPos == 1 then db.opt.flyoutPos = 4 end
      db.optVersion = 2
    end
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
    -- a totem slot was set (e.g. by an upgrade): recheck once the burst of changes is over
    if not ev.upgradeTimer then
      ev.upgradeTimer = true
      C_Timer.After(0.2, function() ev.upgradeTimer = nil; applyUpgrades() end)
    end

  elseif event == "SPELL_UPDATE_COOLDOWN" or event == "ACTIONBAR_UPDATE_COOLDOWN" then
    refreshCooldowns()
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
    if GetActionInfo then try("  action " .. action .. " info", GetActionInfo, action) end
    local id = actionSpell(action)
    if id then out[#out + 1] = "  spell " .. id .. " " .. tostring(spellName(id)) .. " " .. rankText(id)
      .. " -> highest " .. tostring(highestRank(id, slot)) end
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
  out[#out + 1] = "pending rank upgrades: " .. #upgrades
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
