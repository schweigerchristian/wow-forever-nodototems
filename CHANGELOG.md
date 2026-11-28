# Changelog

## Unreleased

- Fixed: window built at PLAYER_LOGIN before spell book and totem data were ready; now rebuilt on PLAYER_ENTERING_WORLD
- `/nto debug` opens a copyable diagnostics window
- Fixed: only one call row and no totem slots – `GetTotemInfo` returns secret values to addons on 12.x clients; slots are now detected via `GetMultiCastTotemSpells`, known calls via `C_SpellBook.IsSpellInSpellBook` (same as Blizzard's bar)

## 1.0.0 – 2026-11-28

- First version: three totem calls with four slots each, radio selection (works in combat)
- Key bindings for the selected call, Totemic Projection and Totemic Recall
- Totem choice per slot via secure `multispell` buttons
- Hides Blizzard's totem bar via the `alwaysBlocked` roleset (back in Edit Mode)
- Settings in Options → AddOns → NodoTotems
