# Development setup

ITR + UE4SS Lua workspace for **LootMap**. Game dumps and UE4SS binaries stay **out of git** and out of the shipped mod package.

## Coding standards (AI + human)

- **Doc every function** — including `local` helpers: purpose, every `---@param`, every `---@return` (project Cursor rule: lua-doc-comments).
- **Semver** — bump `src/scripts/version.lua` on every shippable edit; load log must print `vX.Y.Z`.
- **Git** — feature branches (not worktrees); squash to one commit before merging to `main`.

## Layout

| Path | Role | In git? | In mod package? |
| --- | --- | --- | --- |
| `src/scripts/` | Mod Lua source | yes | yes → `LootMap/Scripts/` |
| `src/config.lua` | Player-editable defaults | yes | yes → `LootMap/config.lua` |
| `src/enabled.txt` | ITR/Vortex Lua-mod marker | yes | yes |
| *(game)* `runtime.lua` | Thumb visibility persistence | no | created in-game only |
| `types/` | UE4SS **Generate Lua Types** dumps | **no** | no |
| `ue4ss-shared/` | UE4SS `Types.lua` + `UEHelpers` for IntelliSense | **no** | no |
| `local.paths.psd1` | Machine game path | **no** | no |
| `scripts/Deploy-LootMap.ps1` | Sync package → game | yes | no |
| `scripts/Setup-DevEnvironment.ps1` | Refresh IntelliSense stubs | yes | no |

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

Mirrors `src/scripts` → `<LuaMods>/LootMap/Scripts`, copies `enabled.txt` (and any other files at `src/` root), and ensures `mods.txt` contains `LootMap : 1`.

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
  config.lua
  Scripts/
    main.lua
    …
```

Only contents of `src/` (with `scripts` renamed to `Scripts`), plus the player `packaging/README.md` at the zip root. Packaged `config.lua` sets `debugLogs = false`. Never include `types/`, `ue4ss-shared/`, or this repo’s docs tooling.

## References

- [UE4SS — Custom Lua bindings / IntelliSense](https://docs.ue4ss.com/guides/using-custom-lua-bindings.html)
- [UE4SS — Creating a Lua mod](https://docs.ue4ss.com/guides/creating-a-lua-mod.html)
- [ITR-VORTEX-Template](https://github.com/ITR-MOD/ITR-VORTEX-Template) (package layout)
