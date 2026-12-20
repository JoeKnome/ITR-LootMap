# LootMap

LootMap marks nearby loot on the handheld local map in Into the Radius. Open the local map in a Radius zone to see colored pins for chests, guns, large ammo crates, valuables, and artifacts in the currently loaded world.

Pins update as you loot. Opening a chest or picking up an item removes that pin.

While holding the map, press **Thumb Up** (safety/fire select) to cycle which pin types are shown. A short label on the paper shows the current filter, such as `LootMap: All` or `LootMap: Hidden`.

Thumb Up steps through **All → Chests → Guns → Valuables → Artifacts → Hidden**, then wraps. Types disabled in config, and types with no instances on the current map, are skipped for that press.

Default pin colors:

- Chests — orange
- Guns — blue
- Large ammo crates — turquoise (shown with Guns and All)
- Valuables — green
- Artifacts — purple

## Requirements

- Into the Radius, game version 2.7
- [UE4SS For ITR1](https://www.nexusmods.com/intotheradiusvr/mods/359) — UE4SS packaged for the ITR1 `Content/Paks` + `LuaMods` layout. Other UE4SS builds are unsupported.
- Optional: [Into the Radius VR - Vortex Extension](https://www.nexusmods.com/site/mods/348) if you install mods with Vortex

Install UE4SS first. After a correct UE4SS install you should have `UE4SS.dll` and `LuaMods` under `IntoTheRadius\Content\Paks`, plus the loader files in `Binaries\Win64`. Follow the UE4SS For ITR1 page for that step.

## Installation

### Vortex

1. Install and enable the Into the Radius VR Vortex extension, then install UE4SS For ITR1 through Vortex.
2. Import this zip into Vortex and install it.
3. Deploy mods. Vortex should place the `LootMap` folder in `LuaMods`.
4. Launch the game and load a save.

### Manual install

1. Extract this archive.
2. Copy the `LootMap` folder into:

   `Steam\steamapps\common\IntoTheRadius\IntoTheRadius\Content\Paks\LuaMods\`

3. Confirm the folder looks like this:

```text
IntoTheRadius\
  IntoTheRadius\
    Content\
      Paks\
        LuaMods\
          LootMap\
            enabled.txt
            config.lua
            Scripts\
              main.lua
              (other LootMap scripts)
```

4. If `LuaMods\mods.txt` exists, add the line `LootMap : 1` (Vortex usually does this for you). The `enabled.txt` file in the LootMap folder is required and is included in this download.
5. Launch the game and load a save.

This README sits next to the `LootMap` folder in the zip. Copy only the `LootMap` folder into `LuaMods`. Leave the README out of the game directory.

### Check that it loaded

- The UE4SS console should print `[LootMap] vX.Y.Z loaded successfully`.
- Travel to a Radius zone, open the handheld local map, and look for colored loot pins plus a `LootMap:` label on the paper.
- Press Thumb Up (safety/fire select) on the map to cycle filters.

### Uninstall

Delete the `LootMap` folder from `LuaMods`, and remove the `LootMap : 1` line from `mods.txt` if you added it.

## Configuration

Edit `config.lua` in the LootMap folder:

`IntoTheRadius\IntoTheRadius\Content\Paks\LuaMods\LootMap\config.lua`

This file is a Lua table of player defaults. Restart the game (or reload UE4SS mods) after saving changes.

| Key | Meaning | Default |
| --- | --- | --- |
| `pinsDefaultShown` | `true` or `false`. Used only on first run, before a runtime file exists. Later sessions remember the last state instead. | `true` (pins start shown) |
| `pinScale` | Size multiplier for loot pins. Raise or lower this if the rings look too small or too large on your headset. | `0.4` |
| `debugLogs` | Extra UE4SS console output for troubleshooting. Leave this off for normal play. The only always-on line is `[LootMap] vX.Y.Z loaded successfully`. | `false` |
| `filterLabel.x` / `filterLabel.y` | Position of the category label on the paper. On the paper, +X is up and +Y is right. | `-39` / `35` |
| `types.chests.enabled` / `types.guns.enabled` / `types.valuables.enabled` / `types.artifacts.enabled` | Include that type in pin drawing and in the filter cycle. | all `true` |
| `types.ammoCrates.enabled` | Include large ammo crates. Crates are not a separate filter; they appear with Guns and All when both guns and ammo crates are enabled. | `true` |
| `types.*.color` | Per-type pin color as 8-bit RGB, for example `{ R = 255, G = 114, B = 33 }`. | see example below |

Example:

```lua
return {
    pinsDefaultShown = true,
    pinScale = 0.4,
    debugLogs = false,
    filterLabel = {
        x = -39,
        y = 35,
    },
    types = {
        chests = {
            enabled = true,
            color = { R = 255, G = 114, B = 33 },
        },
        guns = {
            enabled = true,
            color = { R = 5, G = 33, B = 248 },
        },
        ammoCrates = {
            enabled = true,
            color = { R = 64, G = 224, B = 208 },
        },
        valuables = {
            enabled = true,
            color = { R = 3, G = 144, B = 48 },
        },
        artifacts = {
            enabled = true,
            color = { R = 146, G = 22, B = 223 },
        },
    },
}
```

The mod writes `runtime.lua` next to config to remember whether pins are shown and which category is selected. You do not need to edit that file. Delete it to reset visibility back to `pinsDefaultShown` and `All` on the next launch.
