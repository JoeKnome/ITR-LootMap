# LootMap

LootMap puts colored pins on your handheld local map in Into the Radius for the loot around you: chests, guns, large ammo crates, valuables and artifacts. Pins disappear as you loot, so the map shows what's left.

While holding the map, press **B** (the same button as safety/fire select on guns) to step through **All, Chests, Guns, Valuables, Artifacts, Hidden**. A label on the map shows the current filter, and it's remembered between sessions.

Loot pins, on by default:

- Chests: orange
- Guns: blue
- Large ammo crates: turquoise (shown with Guns)
- Valuables: green
- Artifacts: purple

Collectibles, optional and off by default (turn them on under Settings):

- Lore: yellow (notes and cassette tapes)
- Decorations: mustard (collectible paintings, Pecho toys and pure white objects)

## Settings

After the first launch with the mod installed, you'll find `LootMap\config.ini` in the `LuaMods` folder. Open it in Notepad, change a value, save, and restart the game.

- `pinScale = 0.4`: pin size. Raise it for bigger pins.
- `chests = true`: set to `false` to hide chest pins and skip Chests when you press B. The same goes for `guns`, `ammoCrates`, `valuables` and `artifacts`.
- `lore = false` and `decorations = false`: set to `true` to get pins for those collectibles. They show in All, and get their own Collectibles step after Artifacts when you press B.
- `chestsColor = 255, 70, 8`: pin color as red, green, blue, each from 0 to 255. Each type has its own color setting.

To go back to the defaults, delete `config.ini` and the mod makes a fresh one next launch.

## Requirements

- Into the Radius, game version 2.7
- [UE4SS For ITR1](https://www.nexusmods.com/intotheradiusvr/mods/359)
- Optional: [Into the Radius VR - Vortex Extension](https://www.nexusmods.com/site/mods/348) if you install mods with Vortex

## Installation

### Vortex

1. Install UE4SS For ITR1 through Vortex.
2. Install this archive with Vortex and deploy.
3. Launch the game and load a save.

### Manual

1. Copy the `LootMap` folder into `Steam\steamapps\common\IntoTheRadius\IntoTheRadius\Content\Paks\LuaMods\`
2. If `LuaMods\mods.txt` exists, add the line `LootMap : 1`.
3. Launch the game and load a save.

The UE4SS console should show `[LootMap] vX.Y.Z loaded successfully`.

## Uninstall

Delete the `LootMap` folder and its `mods.txt` line.

## My other mods

- [Longer Oil Spray](https://www.nexusmods.com/intotheradiusvr/mods/615)
- [Fine Detail View](https://www.nexusmods.com/intotheradiusvr/mods/616)
- [Smooth Grab Interactions](https://www.nexusmods.com/intotheradiusvr/mods/617)
