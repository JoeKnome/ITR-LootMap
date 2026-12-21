# Development setup

ITR + UE4SS Lua workspace for **LootMap**. Game dumps and UE4SS binaries stay **out of git** and out of the shipped mod package.

## Coding standards (AI + human)

- **Doc every function** — including `local` helpers: purpose, every `---@param`, every `---@return` (`.claude/rules/lua.md`).
- **Semver** — bump `src/scripts/version.lua` on every shippable edit; load log must print `vX.Y.Z`.
- **Git** — feature branches (not worktrees); squash to one commit before merging to `main`.

## Layout

| Path | Role | In git? | In mod package? |
| --- | --- | --- | --- |
| `src/scripts/` | Mod Lua source | yes | yes → `LootMap/Scripts/` |
| `src/enabled.txt` | ITR/Vortex Lua-mod marker | yes | yes |
| `dev/config.ini` | Dev config (`debugLogs = true`), copied by Deploy | yes | no |
| *(game)* `config.ini` | Player settings, written by the mod on first launch | no | no (never shipped) |
| *(game)* `runtime.lua` | B-button filter persistence | no | created in-game only |
| `types/` | UE4SS **Generate Lua Types** dumps | **no** | no |
| `ue4ss-shared/` | UE4SS `Types.lua` + `UEHelpers` for IntelliSense | **no** | no |
| `local.paths.psd1` | Machine game path | **no** | no |
| `scripts/Deploy-LootMap.ps1` | Sync package → game | yes | no |
| `scripts/Setup-DevEnvironment.ps1` | Refresh IntelliSense stubs | yes | no |
| `scripts/Package-LootMap.ps1` | Build the Nexus zip | yes | no |
| `scripts/Test-*.ps1` | Unit and shape tests (`Test-Config.ps1` covers config.ini) | yes | no |
| `.github/workflows/release.yml` | Release: zip to GitHub release + Nexus | yes | no |

Deployed name (what UE4SS / Vortex / the player see): **`LootMap`**.  
GitHub repo name `ITR-LootMap` is unrelated to the folder under `LuaMods`.

Repo uses `src/scripts` (common source convention). Deploy remaps to `Scripts` to match ITR Vortex / UE4SS on-disk layout.

## One-time setup

1. **Lua language server** — install the recommended VS Code/Cursor extension `sumneko.lua` (see `.vscode/extensions.json`).
2. **Game path** — copy `local.paths.psd1.example` → `local.paths.psd1` and set `LuaMods` if needed (default Steam path is already in the example).
3. **API stubs** — run:
   ```powershell
   .\scripts\Setup-DevEnvironment.ps1
   ```
   Pulls `Types.lua` / `UEHelpers` into `ue4ss-shared/` (gitignored). **Do not `require` these files from mod code** — they are for the language server only. Runtime `require("UEHelpers")` still comes from the game’s `LuaMods/shared`.
4. **Game type dumps** — if `types/` is empty: launch the game, UE4SS GUI → **Dumpers** → **Generate Lua Types**, then copy `LuaMods/shared/types/*.lua` into this repo’s `types/` (or junction that folder here). Already present dumps can stay.
5. Reload the Cursor/VS Code window so Sumneko picks up `.luarc.json`.

`.luarc.json` raises preload limits (ITR dumps are large) and registers `types` + `ue4ss-shared` as `workspace.library`. Annotate with `---@type` / `---@class` for strong completion on game types.

## Deploy / iterate

```powershell
.\scripts\Deploy-LootMap.ps1
```

Mirrors `src/scripts` → `<LuaMods>/LootMap/Scripts`, copies `enabled.txt` and `dev/config.ini` (as `config.ini`), and ensures `mods.txt` contains `LootMap : 1`.

`-FreshConfig` deletes the game's `config.ini` instead of copying the dev one, so the next launch runs the first-launch path: it writes the defaults, or migrates a 1.x `config.lua` if one is in the folder.

Then in-game: UE4SS **Restart All Mods**, or enable hot reload in `UE4SS-settings.ini` and use **Ctrl+R**.

`-WhatIf` previews without writing. Override path with `-LuaMods` or env `ITR_LUAMODS`.

## Packaging for Nexus / Vortex

```powershell
.\scripts\Package-LootMap.ps1
```

Writes `dist/LootMap-<version>.zip` (gitignored). Zip shape:

```text
README.md
LootMap/
  enabled.txt
  Scripts/
    main.lua
    …
```

Only contents of `src/` (with `scripts` renamed to `Scripts`), plus the player `packaging/README.md` at the zip root. No config file is shipped (the script fails if `config.ini` or `config.lua` gets in), so updates never overwrite player settings. Never include `types/`, `ue4ss-shared/`, `dev/`, or this repo’s docs tooling.

## Tests

```powershell
.\scripts\Test-Config.ps1
.\scripts\Test-AmmoCrateFilter.ps1
.\scripts\Test-FilterLabelFormat.ps1
.\scripts\Test-PinClearResilience.ps1
```

Need `lua` 5.4 on PATH (`winget install DEVCOM.Lua`); without it they skip the Lua parts.

## Releasing

Use the `release` skill (`.claude/skills/release/SKILL.md`). Publishing a GitHub release runs `.github/workflows/release.yml`, which attaches the zip and uploads it to Nexus as a new version of the main file.

## References

- [UE4SS — Custom Lua bindings / IntelliSense](https://docs.ue4ss.com/guides/using-custom-lua-bindings.html)
- [UE4SS — Creating a Lua mod](https://docs.ue4ss.com/guides/creating-a-lua-mod.html)
- [ITR-VORTEX-Template](https://github.com/ITR-MOD/ITR-VORTEX-Template) (package layout)
