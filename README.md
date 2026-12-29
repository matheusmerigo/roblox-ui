# Roblox UI Library

Minimal Luau UI library and Potassium workspace sync script.

## Tools & Stack

- Lua / Luau (Roblox)
- `stylua` (configured via `stylua.toml`)
- PowerShell (`Sync-Potassium.ps1`)

## Structure

| Path | Purpose |
| --- | --- |
| `library.lua` | Core UI library |
| `ui.lua` | UI implementation |
| `stylua.toml` | StyLua formatting configuration |
| `Sync-Potassium.ps1` | Sync script for Potassium workspace |

## Commands

```powershell
stylua .
.\Sync-Potassium.ps1
```
