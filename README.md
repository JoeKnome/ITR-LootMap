# ITR-LootMap

A UE4SS Lua mod for **Into the Radius 1** that places markers on the handheld local map for nearby loot: chests, guns, valuables, and artifacts.

In-game mod folder name: **`LootMap`**.

## Status

Design: [`docs/design.md`](docs/design.md). Exploration notes: [`docs/exploration/`](docs/exploration/).  
Dev environment: [`docs/dev-setup.md`](docs/dev-setup.md).

## Quick start (developers)

```powershell
# IntelliSense stubs (gitignored)
.\scripts\Setup-DevEnvironment.ps1

# Push package to the game
.\scripts\Deploy-LootMap.ps1

# Build a Vortex-ready Nexus zip in dist/
.\scripts\Package-LootMap.ps1
```

Install the **Lua** extension (sumneko). Keep `types/` (game dumps) and `ue4ss-shared/` local — they are not committed and are never part of the mod zip.

## Requirements

- Into the Radius 1 (2.7)
- UE4SS 3.0.1 (ITR `Content/Paks` + `LuaMods` layout)
