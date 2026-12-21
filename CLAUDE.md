# LootMap — project instructions

UE4SS Lua mod for **Into the Radius 1 (v2.7)** that puts colored pins on the handheld local map for nearby chests, guns, large ammo crates, valuables and artifacts. Players cycle the filter with the B button on the map. No game assets are replaced. Design and research: @docs/design.md (exploration notes in `docs/exploration/`).

## Naming

- The mod is **LootMap** everywhere: LuaMods folder, `mods.txt` key, zip name, log tag `[LootMap]`, Nexus title, release names.
- GitHub repo: `JoeKnome/ITR-LootMap`. Nexus: https://www.nexusmods.com/intotheradiusvr/mods/614
- In code and design docs the filter input is the game's `ThumbUp` function. In anything a player reads, call it the **B button**, and say it's the same button as safety/fire select on guns.

## Commands (PowerShell, from repo root)

- `.\scripts\Test-Config.ps1` — unit tests for `ini.lua` and `config_store.lua` (skips if `lua` isn't found)
- `.\scripts\Test-AmmoCrateFilter.ps1`, `Test-FilterLabelFormat.ps1`, `Test-PinClearResilience.ps1` — shape and logic tests
- `.\scripts\Deploy-LootMap.ps1` — copy `src/` and `dev/config.ini` into the game's `LuaMods\LootMap`; `-FreshConfig` tests the first-launch path
- `.\scripts\Package-LootMap.ps1` — build `dist\LootMap-<version>.zip`
- `.\scripts\Setup-DevEnvironment.ps1` — refresh the UE4SS IntelliSense stubs

## Layout

- `src/scripts/*.lua` — shipped as `LootMap/Scripts/`. Entry point `main.lua`. Keep UE4SS-free logic in pure modules (like `ini.lua` and `config_store.lua`) so it can be tested outside the game.
- Player config is `config.ini`, written by the mod on first launch (`config_store.lua`, default text from `ConfigStore.renderText`) and never shipped, so updates can't overwrite it. A 1.x `config.lua` is migrated once and renamed to `config.lua.old`. `runtime.lua` (mod-written) remembers the current filter.
- `dev/config.ini` (debug logs on) is what `Deploy-LootMap.ps1` copies.
- `types/` — UE4SS Lua type dumps of the game (gitignored). Search here before guessing any class, field or function. `IntoTheRadius.lua` holds the native classes.
- `ue4ss-shared/` — UE4SS API stubs for IntelliSense only.

## Hard rules

- Never `require` anything from `types/` or `ue4ss-shared/` in mod code; they are IntelliSense only.
- Never commit `types/`, `ue4ss-shared/`, `local.paths.psd1` or `dist/`.
- Bump `src/scripts/version.lua` (semver) on every shippable change, and add a `CHANGELOG.md` entry.
- The only always-on console lines in a normal session are the load message from `main.lua` and config warnings (`ConfigStore.logStatus`, for values the player must fix). Everything else goes through `Log.debug` (gated by `debugLogs`).
- Lua code style and documentation: see `.claude/rules/lua.md`. Git workflow: see `.claude/rules/git-workflow.md`.

## UE4SS 3.0.1 (ITR repack) gotchas

- `/Script/` (native) hooks support a pre and a post callback and can be registered at startup. Blueprint (`/Game/`) hooks only run after the function, and their UFunction must already be in memory, so register them after the class loads and find the asset path from a live object rather than guessing.
- Hook params are `RemoteUnrealParam`: read with `:get()`, write with `:set(v)`.
- Wrap every UObject access in `pcall`; a bad access can hard-error the whole mod.
- Strings: use `:ToString()` on `FString`/`FName`; `tostring()` gives `"FString: 0x..."`.
- Some hooks crash the game (`RecordStashOpen`, `FireOnStashOpened`). Add one hook at a time and test before stacking more.

## Verifying changes

Claude can run the tests, deploy and read logs, but only the user can play the game (VR). For any behavior change: run tests, deploy, then ask the user to do a specific in-game check and report back, or read `UE4SS.log` afterwards (path: `LuaMods\..\UE4SS.log`). The `in-game-check` skill has the steps. Don't call a game-facing change done until it has been checked in game.

## Workflow

- New features: use the Superpowers flow (brainstorm, then a spec in `docs/superpowers/specs/`, a plan in `docs/superpowers/plans/`, then execute). Small fixes can skip it.
- Releases: use the `release` skill.
