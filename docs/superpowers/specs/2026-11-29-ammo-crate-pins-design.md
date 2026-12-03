# Ammo crate pins (guns subtype) — Design

Status: **approved**  
Scope: Into the Radius 1 (2.7), UE4SS Lua mod **LootMap** — map pins for large ammo crates as a visual subtype under the guns filter.  
Related: `docs/design.md`, `docs/exploration/loot-identification.md`.

---

## 1. Goal

Pin **large ammo crates** (hundreds of rounds) on the local zone map with a **turquoise** MissionStart ring, while sharing the **guns** ThumbUp filter and the same world/ownership/stash filtering as firearms.

Small ammo boxes (~20–30 rounds) are **out of scope** and must not be pinned.

---

## 2. Identification

### Type dump hierarchy

```text
BPA_BaseItem_C
  └ BPA_AmmoContainer_C
      └ BPA_AmmoBox_C            ← small boxes (exclude)
          └ BPA_AmmoBox_L_C     ← large crates (include)
              └ BP_AmmoBox_L_*  (~36 caliber variants)
```

Magazines (`BP_MagItem_C`) also descend from `BPA_AmmoContainer_C` but **not** from `BPA_AmmoBox_L_C`, so they are excluded by the scan class.

### Recipe

```text
FindAllOf("BPA_AmmoBox_L_C")
EXCLUDE if:
  not active world (bHidden / no collision)
  | itemIsOwned (grip / attach-parent / HolderID)  — same helpers as guns
  | overlaps UNOPENED stash (stash actor / StorageBody)
PIN remaining as kind ammoCrates
```

- Empty crates **are** pinned (no `GetAmmoCount` / `IsFull` gate).
- No separate bot-owner exclude unless runtime shows bot-owned crates (guns keep their bot check; crates reuse the shared owned/active/stash path only).

---

## 3. Filter / visibility model

| Concern | Behavior |
| --- | --- |
| ThumbUp cycle | Unchanged: All → Chests → Guns → Valuables → Artifacts → Hidden |
| Filter label | Unchanged: `LootMap: Guns` when category is guns (no “Ammo crates” label) |
| When `guns` is active (All or Guns) | Collect and draw both `guns` and `ammoCrates` (if each is config-enabled) |
| `typeOrder` | Still `chests`, `guns`, `valuables`, `artifacts` — **`ammoCrates` is not a cycle step** |
| Guns step presence | Keep the Guns cycle step if **either** loose guns **or** ammo crates are present (and guns type enabled) |
| Disable `types.guns` | Skip gun pins **and** treat crates as inactive for filter expansion (crates are a guns subtype) |
| Disable `types.ammoCrates` only | Skip crate pins; gun pins unchanged |

Runtime category values stay `all` / `chests` / `guns` / `valuables` / `artifacts` / hidden — no new runtime category key.

---

## 4. Appearance and config

| Property | Value |
| --- | --- |
| Marker | `EMapMarker.MissionStart` (same as other loot) |
| Scale | `config.pinScale` (default 0.4) |
| Default color (8-bit RGB) | Turquoise `64, 224, 208` |
| Target LinearColor | `(0.251, 0.878, 0.816, 1)` |

### Config shape

```lua
types = {
    -- existing chests / guns / valuables / artifacts …
    ammoCrates = {
        enabled = true,
        color = { R = 64, G = 224, B = 208 }, -- turquoise
    },
}
```

- Hard defaults + shipped `src/config.lua` both include `ammoCrates`.
- `ConfigStore` merges `ammoCrates` like other types for enabled/color, but does **not** put it in `TYPE_ORDER`.
- Pins resolve color via `config.types[pin.kind]` (existing path).

---

## 5. Architecture

### Collection (`loot.lua`)

- When `want.guns` **or** an explicit `want.ammoCrates` (if ever passed): scan `BPA_AmmoBox_L_C` with gun-equivalent filters.
- Preferred wiring: `Visibility.activeTypes` expands `guns` → `{ "guns", "ammoCrates" }` (respecting `ammoCrates.enabled` and `guns.enabled` rules in §3), then `Loot.collect` treats `want.ammoCrates` like any other kind.
- Pin descriptor: `{ kind = "ammoCrates", world = loc, tag = ItemTypeTag or class short name }`.

### Presence (`Loot.presentKinds` / cycle)

- When collecting for presence under enabled kinds, include ammo crates in the scan set whenever `guns` is enabled and `ammoCrates` is enabled.
- After collect, if any pin has `kind == "ammoCrates"`, set `present.guns = true` (in addition to any real gun pins). That keeps the ThumbUp Guns step without teaching `Visibility` a subtype map.

### Docs

- Update `docs/design.md`: overview count/kinds, colors table, identification sentence.
- Add section to `docs/exploration/loot-identification.md` for large ammo crates (dump lead + recipe).
- Bump `src/scripts/version.lua` on shippable implementation.

---

## 6. Non-goals

- Pinning small `BPA_AmmoBox` / loose `BPA_Ammo` rounds / magazines
- Separate ThumbUp step or filter label for ammo crates
- Empty-crate suppression
- Wall/global map or hub crate pins
- Runtime settings schema change for a new category key

---

## 7. Acceptance

1. Zone local map, All or Guns: turquoise pins on large crates; royal-blue on guns; small ammo boxes unmarked.
2. Crate in player hand / pouch / backpack / holster: no pin; floor / thrown crate: pin.
3. Crate inside closed stash: no pin; after open (stash open rules): pin if still world-active.
4. ThumbUp Guns step appears when only large crates exist (no guns); label still `LootMap: Guns`.
5. `ammoCrates.enabled = false`: no turquoise pins; guns unchanged. `guns.enabled = false`: no gun or crate pins from the guns filter path.
6. Hub local map: still no loot pins.
7. No new cycle labels; version load line bumps.

---

## 8. Approach choice (record)

**Sibling kind + guns filter group** — `ammoCrates` is a real pin/config kind with its own color, omitted from `typeOrder`, activated whenever the guns filter (or All) would show guns.

Rejected: nested-only config under `types.guns` (breaks flat color lookup); fifth cycle category (conflicts with shared guns filter).
