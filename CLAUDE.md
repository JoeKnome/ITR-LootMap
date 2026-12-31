# LootMap — project instructions

UE4SS Lua mod for **Into the Radius 1 (v2.7)** that puts colored pins on the handheld local map for nearby chests, guns, large ammo crates, valuables and artifacts. Players cycle the filter with the B button on the map. No game assets are replaced. Design and research: @docs/design.md (exploration notes in `docs/exploration/`).

## Naming

- The mod is **LootMap** everywhere: LuaMods folder, `mods.txt` key, zip name, log tag `[LootMap]`, Nexus title, release names.
- GitHub repo: `JoeKnome/ITR-LootMap`. Nexus: https://www.nexusmods.com/intotheradiusvr/mods/614
- In code and design docs the filter input is the game's `ThumbUp` function. In anything a player reads, call it the **B button**, and say it's the same button as safety/fire select on guns.

## Commands (PowerShell, from repo root)

- `.\scripts\Test-Config.ps1` — unit tests for the modules that don't touch UE4SS, plus a smoke test of the whole mod against a fake UE4SS (`tests/*.lua`; skips if `lua` isn't on PATH). Same tests anywhere: `lua tests/test_pure.lua src/scripts <tmpdir>` and `lua tests/test_map.lua src/scripts <tmpdir>`.
- `.\scripts\Deploy.ps1` — copy `src/` and `dev/config.ini` into the game's `LuaMods\LootMap`; `-FreshConfig` tests the first-launch path
- `.\scripts\Package.ps1` — build `dist\LootMap-<version>.zip`
- `.\scripts\Setup-DevEnvironment.ps1` — link shared type dumps and stubs, create `local.paths.psd1`

## Layout

- `src/scripts/*.lua` — shipped as `LootMap/Scripts/`. Entry point `main.lua`. Keep UE4SS-free logic in pure modules (like `ini.lua` and `config_store.lua`) so it can be tested outside the game. Hooks only call `map_service.lua`, which runs each refresh one small step per frame on the game thread through `frame.lua` (`docs/design.md` §6).
- Player config is `config.ini`, written by the mod on first launch (`config_store.lua`, default text from `ConfigStore.renderText`) and never shipped, so updates can't overwrite it. Player settings that an existing file lacks are appended at their defaults, so a new setting only needs an entry in `SECTIONS` or `FILE_TYPES`, `KNOWN_KEYS` and its parsing. When a default changes, add the old value to `CHANGED_DEFAULTS`, so files that still have it get the new one. A 1.x `config.lua` is migrated once and renamed to `config.lua.old`. `runtime.lua` (mod-written) remembers the current filter.
- `dev/config.ini` (debug logs and collectibles on) is what `Deploy.ps1` copies.
- `scripts/ModInfo.psd1` holds the mod name for the scripts, `scripts/Common.ps1` their shared helpers.
- `types/` — UE4SS Lua type dumps of the game (junction to `..\_shared\types`, gitignored). Search here before guessing any class, field or function. `IntoTheRadius.lua` holds the native classes.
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
- `ExecuteWithDelay` callbacks run on UE4SS's own thread, not the game thread, and can run many seconds late (Fine Detail View saw about 20 s). Don't touch UObjects in one; hop to the game thread first with `ExecuteWithDelay(ms, function() ExecuteInGameThread(...) end)`, or do the work inside the game's own hooks.
- From Fine Detail View: a failed UFunction call ends the whole Lua callback even inside `pcall`; UFunction calls must get every parameter, out params included; struct parameters can't be passed as userdata read from a property (pass a Lua table); never call `ExecuteInGameThread` inside an `ExecuteInGameThread` callback (crash).
- From Smooth Grab Interactions: a null UObject field (an empty object reference) comes back as a userdata. Any method call or property read on it dereferences null and hard-crashes the game; `pcall` doesn't help. Check `Util.isValidUObject` before touching any object you didn't just get from a hook's own context.
- From Smooth Grab Interactions: whole-game searches (`FindAllOf`, `FindFirstOf`) cost about 16 ms each on the game thread. Cache what you find and reuse it while it's valid.
- From Smooth Grab Interactions: don't call UFunctions that return big structs with maps or splines (`UPlayerHandsConfig:GetHandsPoseForObject` hard-crashed the game with no crash report). Blueprint logic can be read: extract with repak, then `UAssetGUI tojson <asset> <out> VER_UE4_27`.
- From Longer Oil Spray: a Blueprint calling a native function with an out bool can make a native hook's callback never run (`push_boolproperty ... nullptr`).

## Verifying changes

Claude can run the tests, deploy and read logs, but only the user can play the game (VR). Joey often works from a phone: batch every in-game check into one list for when they're back at the VR PC, and keep everything else moving. For any behavior change: run tests, deploy, then ask the user to do a specific in-game check and report back, or read `UE4SS.log` afterwards (path: `LuaMods\..\UE4SS.log`). The `in-game-check` skill has the steps. Don't call a game-facing change done until it has been checked in game.

## Workflow

- New features: use the Superpowers flow (brainstorm, then a spec in `docs/superpowers/specs/`, a plan in `docs/superpowers/plans/`, then execute). Small fixes can skip it.
- Branches: commit to a working branch, never open a GitHub pull request. Merge to `main` locally only after the in-game check passes and Joey approves in chat (`.claude/rules/git-workflow.md`).
- Releases: use the `release` skill.
