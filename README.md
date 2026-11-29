# NodoTotems

[![Release](https://img.shields.io/github/v/release/schweigerchristian/wow-forever-nodototems)](../../releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![WoW Forever](https://img.shields.io/badge/WoW%20Forever-16001-orange)

Shaman totem sets for **WoW Forever** (Interface 16001), styled like Blizzard's built-in damage meter.

- All three totem calls at once (Call of the Elements, Ancestors, Spirits), each with its four totem slots
- Right-click a call icon to make it the active call (gold border) – works in combat
- Key bindings: cast the selected call, Totemic Call (relocate totems), Totemic Recall
- Right-click a slot to choose its totem (opens below the cursor by default, or at the cursor, above/below or beside the window – your choice), left-click to drop just that totem – also in combat
- Replaces Blizzard's totem bar while active (optional)
- Settings in *Options → AddOns → NodoTotems*

## Install

**Release zip:** download `NodoTotems-x.y.z.zip` from the [latest release](../../releases/latest) and extract it into
`World of Warcraft\_forever_\Interface\AddOns\`.

**Git:** clone straight into the AddOns folder. The folder must be named `NodoTotems`:

```
cd "World of Warcraft\_forever_\Interface\AddOns"
git clone https://github.com/schweigerchristian/wow-forever-nodototems.git NodoTotems
```

**WowUp:** *Get Addons → Install from URL* with the repository URL.

## Key bindings

*Options → Keybindings → AddOns*:

| Binding | Suggested key |
| --- | --- |
| NodoTotems: Cast selected totem call | Shift+T |
| NodoTotems: Totemic Call (relocate totems) | Ctrl+T |
| NodoTotems: Totemic Recall | Alt+T |
| NodoTotems: Cast Call of the Elements / Ancestors / Spirits | – (casts that call directly) |
| NodoTotems: Select Call of the Elements / Ancestors / Spirits | – (only switches the active call) |

The key bound to a call is shown on its icon.

## Commands

| Command | Action |
| --- | --- |
| `/nto` | Show / hide the window |
| `/nto config` | Open the settings |
| `/nto debug` | Copyable diagnostics (for bug reports) |

## How it works

Everything that casts or changes totems uses Blizzard's secure templates
(`SecureActionButtonTemplate` with `spell`, `action` and `multispell`, `SecureHandlerClickTemplate`
for selecting the active call, and `SecureHandlerWrapScript` snippets that open and place the totem choice), so nothing gets blocked in combat. Blizzard's totem bar is hidden with the
game's own `alwaysBlocked` roleset tag, which doesn't taint Edit Mode; it comes back while Edit Mode is open.

## Bugs and feedback

Please open an [issue](../../issues).

## License

[MIT](LICENSE) © Nodormi
