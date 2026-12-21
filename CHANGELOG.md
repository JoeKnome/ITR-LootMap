# Changelog

All notable changes to LootMap. Versions follow semver and match `src/scripts/version.lua`. Each version's list is also its Nexus Mods changelog, so write entries for players.

## [Unreleased]

## [2.0.0] - 2026-12-20

- Settings now live in LootMap\config.ini, made on first launch. Updating the mod no longer resets your settings.
- Your settings from config.lua carry over to config.ini automatically the first time you launch.
- Pins always start shown on a fresh install. The pinsDefaultShown setting is gone.
- If a setting has a typo or a value LootMap can't use, it uses the default and prints a warning in the UE4SS console.
