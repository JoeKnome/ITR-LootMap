# Development setup

## Layout

| Path | Role | In git? | In mod zip? |
| --- | --- | --- | --- |
| `src/scripts/` | Mod Lua source | yes | yes, as `LootMap/Scripts/` |
| `dev/config.ini` | Dev config (`debugLogs` on), copied by `Deploy.ps1` | yes | no (the mod writes the player's `config.ini` on first launch) |
| `src/enabled.txt` | UE4SS / Vortex Lua-mod marker | yes | yes |
| `packaging/README.md` | Player README at zip root | yes | yes |
| `scripts/*.ps1` | Deploy, package, setup, tests | yes | no |
| `tests/*.lua` | Unit and smoke tests, run by `Test-Config.ps1` (or `lua` directly) | yes | no |
| `scripts/ModInfo.psd1` | Mod name and display name for the scripts | yes | no |
| `types/`, `ue4ss-shared/` | Junctions to `..\_shared\` dumps and stubs | no | no |
| `local.paths.psd1` | This machine's LuaMods path | no | no |
| `CLAUDE.md`, `.claude/` | Claude Code instructions, rules, skills, settings | yes | no |
| `docs/superpowers/` | Superpowers specs and plans | yes | no |

The game folder also gets a `runtime.lua`, written by the mod to remember the B-button filter.

## One-time setup

1. Install Git for Windows, GitHub CLI (`gh auth login`), and optionally Lua for the tests (`winget install DEVCOM.Lua`).
2. Clone next to the other mods (`C:\Projects\Mods\Into the Radius\LootMap`), then run `.\scripts\Setup-DevEnvironment.ps1`. It links the shared `..\_shared\types` and `..\_shared\ue4ss-shared` folders into the repo and creates `local.paths.psd1`.
3. If it warns that `types` or `ue4ss-shared` is a separate copy (LootMap checkouts from before 2026-12-30), rename that folder, run the script again, and delete the renamed copy once the link works.
4. Check `local.paths.psd1` points at `...\IntoTheRadius\Content\Paks\LuaMods`.
5. Editor IntelliSense: install the `sumneko.lua` extension and reload.

To refresh dumps after a game or UE4SS update: in game, UE4SS GUI > Dumpers > Generate Lua Types, then copy `LuaMods\shared\types\*.lua` into `..\_shared\types`.

## Iterate

```powershell
.\scripts\Test-Config.ps1
.\scripts\Deploy.ps1
```

`.\scripts\Deploy.ps1 -FreshConfig` deletes the game's `config.ini` instead of copying the dev one, so the next launch runs the first-launch path: it writes the defaults, or migrates a 1.x `config.lua` if one is in the folder. `-WhatIf` previews without writing.

Then in game: UE4SS **Restart All Mods**, or enable hot reload in `UE4SS-settings.ini` and press **Ctrl+R**. Logs go to `UE4SS.log` next to `UE4SS.dll` (in `Content\Paks` for the ITR repack).

## Release

See the `release` skill (`.claude/skills/release/SKILL.md`). In short: bump `version.lua`, update `CHANGELOG.md`, `.\scripts\Package.ps1`, tag, create a GitHub release. The `release` workflow then uploads the zip to Nexus as a new version of the main file. The Nexus page description is not uploaded: paste `docs/nexus-description.txt` into the page by hand when it changes.

## References

- [UE4SS — Custom Lua bindings / IntelliSense](https://docs.ue4ss.com/guides/using-custom-lua-bindings.html)
- [UE4SS — Creating a Lua mod](https://docs.ue4ss.com/guides/creating-a-lua-mod.html)
- [ITR-VORTEX-Template](https://github.com/ITR-MOD/ITR-VORTEX-Template) (package layout)
