# Changelog

## 1.7.0 – 2026-12-18

- Always the highest totem rank: when you know a higher rank of a totem that sits in one of your calls (e.g. Grace of Air Totem Rank 1 after learning Rank 3), NodoTotems puts it into the call with your next cast of a totem call (button or key binding) and tells you in chat. Up to 4 slots per cast, the rest with the next one
- New option "Always Use Highest Totem Rank" (on by default)
- /nto debug shows each slot's spell, rank and highest known rank

## 1.6.0 – 2026-12-17

- Cooldowns on every icon (calls, totem slots, totem choice): the icon darkens and fills up again clockwise like a clock, as on Blizzard's action bars; countdown numbers follow the game setting "Show cooldown numbers"

## 1.5.1 – 2026-11-29

- The other calls are no longer dimmed; the active row is marked by the gold border and a wider gold bar at the start of the row

## 1.5.0 – 2026-11-29

- No more radio buttons: right-click a call icon to make it the active call; the active call has a gold border, the others are dimmed (also in combat)
- "Select call" key bindings work as before

## 1.4.3 – 2026-11-29

- Press feedback like Blizzard's action buttons: the pressed frame shows on click and on key bindings (direct call bindings, and the selected call's button for "cast selected call")

## 1.4.2 – 2026-11-29

- Totem buttons use the same mouseover and pressed frames as Blizzard's action bars

## 1.4.1 – 2026-11-29

- "Below the cursor" is now the default totem choice position (also for existing setups still on the old default "At the cursor")

## 1.4.0 – 2026-11-29

- New totem choice position "Below the cursor": starts at the mouse, just under the clicked slot, so it doesn't cover it

## 1.3.1 – 2026-11-29

- Fixed: addon failed to load in 1.3.0 – the totem choice combined SecureHandlerBaseTemplate with BackdropTemplate, whose OnLoad replaced the secure handler setup; the border is now drawn with textures

## 1.3.0 – 2026-11-29

- Totem choice works in combat: opening, filling, placing and closing run in secure snippets (SecureHandlerWrapScript); each slot carries its totem list as attributes, prepared out of combat
- Choice closes after picking, on a second right-click, or when the mouse leaves it

## 1.2.0 – 2026-11-29

- New setting "Totem Choice Position": at the cursor (default), above/below the window, or beside the window
- Totem choice stays on screen

## 1.1.4 – 2026-11-29

- Fixed: Lua error flood while the totem choice was open – the global `MouseIsOver` doesn't exist on 12.x clients; uses `frame:IsMouseOver()` now

## 1.1.3 – 2026-11-29

- Totem choice opens to the right of the window, level with the clicked row, in its own framed panel with a title – it no longer covers the other calls
- The slot being changed is marked while the choice is open

## 1.1.2 – 2026-11-28

- Fixed: choosing a totem for a slot did nothing – the choice buttons only listened to mouse-up, but with "cast on key down" (the default) the secure template acts on mouse-down

## 1.1.1 – 2026-11-28

- Author is now Nodormi (`.toc`, license); removed the website link from the `.toc`

## 1.1.0 – 2026-11-28

- Key bindings to cast each call directly and to select a call (also in combat); bound key shown on the call icon
- Fixed: window built at PLAYER_LOGIN before spell book and totem data were ready; now rebuilt on PLAYER_ENTERING_WORLD
- `/nto debug` opens a copyable diagnostics window
- Fixed: slots never appeared – secure buttons were anchored to a texture ("Cannot anchor protected frames to regions"); they are now placed relative to the row frame
- Relocate binding uses Forever's "Totemic Call" (spell 437009)
- Fixed: only one call row and no totem slots – `GetTotemInfo` returns secret values to addons on 12.x clients; slots are now detected via `GetMultiCastTotemSpells`, known calls via `C_SpellBook.IsSpellInSpellBook` (same as Blizzard's bar)

## 1.0.0 – 2026-11-28

- First version: three totem calls with four slots each, radio selection (works in combat)
- Key bindings for the selected call, Totemic Call (relocate) and Totemic Recall
- Totem choice per slot via secure `multispell` buttons
- Hides Blizzard's totem bar via the `alwaysBlocked` roleset (back in Edit Mode)
- Settings in Options → AddOns → NodoTotems
