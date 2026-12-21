---
name: deploy
description: Deploy the current src/ to the game's LuaMods folder for testing. Use when the user says deploy, push to game, or wants to try a change in game.
---

# Deploy to the game

1. Run the tests first: `scripts\Test-Config.ps1`, `Test-AmmoCrateFilter.ps1`, `Test-FilterLabelFormat.ps1`, `Test-PinClearResilience.ps1`. Stop and report if any fail.
2. Deploy: `powershell -ExecutionPolicy Bypass -File scripts\Deploy-LootMap.ps1`. It copies `dev/config.ini` (debug logs on). Add `-FreshConfig` to delete the game's `config.ini` instead and test the first-launch path: defaults are written, or a 1.x `config.lua` in the folder is migrated (debug logs then follow that file).
   - If it says the LuaMods path is not set, help the user create `local.paths.psd1` from `local.paths.psd1.example`.
3. Tell the user how to load it. If the game is running: UE4SS **Restart All Mods**, or **Ctrl+R** with hot reload enabled. Otherwise: launch the game.
4. Tell them what to look for: the console line `[LootMap] v<version> loaded successfully`, and no `[LootMap] WARNING` lines unless the check is about warnings.
