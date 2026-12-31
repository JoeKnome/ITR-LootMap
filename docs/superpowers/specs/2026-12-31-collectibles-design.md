# Collectibles pins (v2.1.0)

Asked for by Joey, 2026-12-31.

**Goal:** optional pins for things collected for lore or fun. Off by default, so they never clutter the usable loot.

- One new filter category, **Collectibles**, after Artifacts, with two kinds:
  - `lore`: notes and cassette tapes. Yellow, `255, 220, 20`.
  - `decorations`: collectible paintings, Pecho toys, pure white objects. Dijon mustard, `150, 95, 8`.
- Config: `lore`, `decorations` (both `false`), `loreColor`, `decorationsColor`. The step exists while at least one is on. All includes the ones that are on.
- A player setting missing from an existing `config.ini` is appended at its default, as in Smooth Grab Interactions 1.1.0.

**Identification:** by exact class name (`docs/exploration/loot-identification.md` §5). Same rules as other loot: not carried, not in an unopened chest, not at the base.

**Cost:** no extra search. While off, a collectible is dropped by the class lookup that every item already goes through.

**Colors:** the tint is linear, so the game shows it lighter than its RGB value (orange looks peach, purple looks orchid). Both kinds are in the yellow family, because pins of one category share a color family, like guns and ammo crates (Joey, after the first in-game check; decorations were hot pink there). In the same step the lore yellow lost a little saturation, and the chest orange became stronger and slightly redder to keep them apart. An existing `config.ini` with the old default chest color moves to the new one once (design.md §5).

**Approaches considered:** matching `ItemTypeTag` prefixes works too, but needs a tag read per item on every search; class names are looked up once per class. A separate B step for each kind would make the cycle longer for two rarely used filters.

**Behavior change:** Pecho toys have a valuables tag and used to get a green pin. They are now decorations only.

## Plan

1. `visibility.lua`: categories made of several kinds. `loot.lua`: classes. `config_store.lua`: settings, colors, adding missing settings.
2. Tests: `test_pure.lua` (config, cycle, label, saved filter), `test_map.lua collectibles`.
3. Docs and player text, then the in-game check.
