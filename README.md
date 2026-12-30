# LootMap

A UE4SS Lua mod for **Into the Radius 1** that puts colored pins on the handheld local map for nearby loot: chests, guns, large ammo crates, valuables and artifacts. Players cycle the filter with the B button (the game's `ThumbUp` input) while holding the map. No game assets are replaced.

In-game mod folder name: **`LootMap`**.

Download: [Nexus Mods](https://www.nexusmods.com/intotheradiusvr/mods/614) or [GitHub releases](https://github.com/JoeKnome/ITR-LootMap/releases). Player instructions: [`packaging/README.md`](packaging/README.md). Design: [`docs/design.md`](docs/design.md). Exploration notes: [`docs/exploration/`](docs/exploration/).

## Quick start (developers)

```powershell
.\scripts\Setup-DevEnvironment.ps1   # link shared type dumps and stubs (gitignored)
.\scripts\Test-Config.ps1            # all tests (needs lua on PATH)
.\scripts\Deploy.ps1                 # push to the game
.\scripts\Package.ps1                # build dist\LootMap-<ver>.zip
```

Full setup: [`docs/dev-setup.md`](docs/dev-setup.md). Agent instructions: [`CLAUDE.md`](CLAUDE.md). Keep `types/` (game dumps) and `ue4ss-shared/` local; they are not committed and are never part of the mod zip.

## Requirements

- Into the Radius 1 (2.7)
- [UE4SS For ITR1](https://www.nexusmods.com/intotheradiusvr/mods/359)

## License

[MIT](LICENSE)
