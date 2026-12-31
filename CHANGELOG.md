# Changelog

All notable changes to LootMap. Versions follow semver and match `src/scripts/version.lua`. Each version's list is also its Nexus Mods changelog, so write entries for players.

## [Unreleased]

- New optional Collectibles pins, off by default. Turn them on in config.ini with lore = true (notes and cassette tapes) and decorations = true (collectible paintings, Pecho toys and pure white objects).
- Collectibles get their own step when you press B on the map, and their own pin colors: yellow for lore, mustard for decorations.
- Chest pins are a stronger orange by default.
- Pecho toys now count as decorations instead of valuables.
- If your config.ini is missing a setting, it's added automatically. Your own values stay as they are.
- When an update changes a default, settings you never changed move to the new default automatically.

## [2.0.3] - 2026-12-30

- Opening the map is smoother: finding loot now takes a fraction of the time.

## [2.0.2] - 2026-12-30

- Fixed B jumping back to Chests after you take the last item of the type you're filtering by. It now goes on to the next type.
- The mod does less work in the background while you play.

## [2.0.1] - 2026-12-30

- Fixed lag spikes when opening the map and when changing the filter.
- Fixed a likely cause of freezes and crashes while using the map.
- Fixed memory use growing the longer you play.

## [2.0.0] - 2026-12-20

- Settings now live in LootMap\config.ini, made on first launch. Updating the mod no longer resets your settings.
- Your settings from config.lua carry over to config.ini automatically the first time you launch.
- Pins always start shown on a fresh install. The pinsDefaultShown setting is gone.
- If a setting has a typo or a value LootMap can't use, it uses the default and prints a warning in the UE4SS console.
