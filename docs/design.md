# Loot Map — Design

Status: **draft — awaiting approval**  
Scope: Into the Radius 1 (2.7), UE4SS Lua mod, **handheld local map only** (`BP_Map_CurrentLevel_C`).  
Exploration: concluded in test mod; findings live under `docs/exploration/`. This document is the product design for the real mod. **No implementation until this design is settled.**

---

## 1. Overview

While the player has the **local** level map open **in a Radius zone** (not the hub), the mod shows map pins for nearby loot of four kinds: **chests**, **guns**, **valuables**, and **artifacts**. Pins update from the currently loaded world only (no off-level / wall-map scanning).

- Opening a chest or picking up a loot item **clears** that item’s pin.
- Face-button thumb inputs (up / down / left / right) control **which pin types are visible**.
- A **config file** exposes defaults and per-type enablement/colors for player adjustment.
- **Runtime visibility** (shown/hidden, current category) persists across sessions in a **separate** save from config.

Out of scope: custom player markers, wall/global multi-region loot, hub-base loot pins, replacing or editing stock mission/gate/player markers beyond temporary coexistence.

---

## 2. Pins

### Shape and size

| Property | Value |
| --- | --- |
| Marker type | `EMapMarker.MissionStart` (solid ring) |
| Scale | `0.4` via `UpdateMarker` ScaleMultiplier (config-overridable) |

Placement uses level-relative coordinates through `UpdateMarker` so pins stay flat on the paper. Direct `RelativeLocation` writes are forbidden (causes oversized / shelf-like pins).

### Hub exclusion

Pins are **disabled on the hub map**. The player’s base inventory and shop clutter must not be marked; hub local map open draws **no** loot pins and does not run loot population. Zone maps behave as elsewhere in this design.

### Colors

Authoring values are 8-bit RGB. Unreal tints use normalized `0–1` channels (`R/255`, `G/255`, `B/255`, `A = 1`) as the **target** appearance.

| Type | Name | RGB (255) | Target LinearColor |
| --- | --- | --- | --- |
| Chests | Traffic-cone orange | `255, 114, 33` | `(1.000, 0.447, 0.129, 1)` |
| Guns | Royal blue | `5, 33, 248` | `(0.020, 0.129, 0.973, 1)` |
| Valuables | Emerald green | `3, 144, 48` | `(0.012, 0.565, 0.188, 1)` |
| Artifacts | Grape purple | `146, 22, 223` | `(0.573, 0.086, 0.875, 1)` |

Colors are applied per pin via the marker widget image tint. Config may override each type’s color.

**Intrinsic color compensation:** The MissionStart ring asset may already be tinted (not pure white). The mod must measure or otherwise account for that baked color and adjust the applied tint so the **on-paper result** matches the configured RGB as closely as possible—not a naive multiply that leaves a hue shift. Exact compensation method is an implementation detail; visual match to the table above is the requirement.

### Lifecycle of a pin

| Event | Behavior |
| --- | --- |
| Local map open / switch to local tab (zone) | Populate pins for enabled, visible types from the current world |
| Local map open on hub | No loot pins; skip population |
| Chest opened | Remove that chest’s pin |
| Loot picked up / no longer world-active | Remove that item’s pin |
| Map closed | Clear applied loot pins (stock map markers untouched aside from normal game behavior) |
| Toggle / cycle visibility | Rebuild or show/hide according to current filter (see Controls) |

Identification of chests, guns, valuables, and artifacts follows the recipes validated in exploration (`docs/exploration/loot-identification.md`): stashes/chests, world firearms (excluding stash-contained / bot-owned), valuables tags, pre-reveal artifact actors as applicable.

---

## 3. Controls

Inputs are the VR face-button **thumb** directions (same bindings used in the test mod). Visibility changes from these controls persist in the **runtime settings** file (§4), not in config.

| Input | Behavior |
| --- | --- |
| **Thumb right** | Cycle the single visible pin type **forward**. If pins were hidden, show pins and apply the new type. |
| **Thumb left** | Cycle the single visible pin type **backward**. If pins were hidden, show pins and apply the new type. |
| **Thumb up** | Show **all** enabled pin types. If pins were hidden, show them (all). |
| **Thumb down** | Toggle **hide / show** pins. Hide preserves the current category (single type or “all”). Show restores that same category. |

### Visibility model

- **Hidden** — no loot pins drawn; remembered mode is either `all` or a single type.
- **Shown + all** — every config-enabled type.
- **Shown + single** — exactly one type in the cycle order.

**Cycle order** (forward): Chests → Guns → Valuables → Artifacts → (wrap).  
Disabled types in config are skipped in the cycle and never drawn.

### Map open / tab

Opening the local map, or switching a tab so the local level map is active, **automatically populates** pins using the current runtime visibility mode and config (enablement, colors, scale)—**except on the hub**, where population is skipped. Population must respect “pins hidden” (draw nothing until up/left/right reveals them).

---

## 4. Config and runtime settings

Two separate files:

### Config (player-editable defaults)

Static preferences. Edited by the player (or shipped defaults). Not overwritten by thumb controls.

| Key | Meaning | Default |
| --- | --- | --- |
| Pins default shown | Initial shown/hidden when **no** runtime settings exist yet | **Shown** |
| Pin scale | `UpdateMarker` ScaleMultiplier for loot pins | **0.4** |
| Per type: enabled | Include type in population and cycle | **All enabled** |
| Per type: color | RGB override (targets after MissionStart compensation) | Colors in §2 |

### Runtime settings (mod-owned)

Persisted visibility state written by the mod when the player uses thumb controls. Kept **separate** from config so hand-edited defaults are not clobbered.

| Key | Meaning |
| --- | --- |
| Pins hidden vs shown | Current visibility |
| Current category | `all` or which single type |

On first run (no runtime file), seed shown/hidden from config’s “pins default shown” and category `all`. Later sessions load runtime settings and ignore that config default for visibility.

Exact filenames/paths are chosen at implementation.

---

## 5. Functional requirements

### Session and load resilience

On any path into gameplay, the mod must attach the needed map / lifecycle hooks and refresh internal state:

- Cold start: game launch → main menu → load save  
- In-game: load a different save  
- Mid-play: UE4SS **hot-reload / restart** of the mod while already in a level  

After attach, if the local map is already open (or becomes open), pins follow current settings without requiring a full game restart. Hub maps still draw no loot pins.

### Performance (VR-sensitive)

Pin population and refresh must be as **snappy and light** as possible:

- Avoid visible hitch when opening the map or switching to the local tab  
- Avoid lag spikes during resync (loot pickup / chest open / OnMapEvent-style updates)  
- Prefer short deferred work over long synchronous scans on the game thread when needed  
- Do not irritate or nauseate the player with frame hitches during VR motion  

Exploration established a short delayed resync after map open / map events as the baseline pattern; the real mod should keep or improve that latency without sacrificing correctness.

### Platform constraints (from exploration)

- Target **UE4SS 3.0.1** (Into the Radius 1 shipping stack). APIs unavailable or unsafe on that build (e.g. certain TArray walks, TMap:ForEach) must not be used.  
- **Local map only** — wall / global tiles do not get off-level loot pins.  
- **No hub loot pins** — skip population on the hub local map.  
- Marker create/update path: `CreateMarker` + `UpdateMarker` + compensated image tint for appearance.

---

## 6. Non-goals

- Drawing loot on wall or global maps for unloaded regions  
- Marking loot on the hub / base map  
- Custom marker meshes / textures beyond MissionStart + compensated tint + scale  
- Replacing the stock mission marker UX for actual missions  
- Gallery / debug keybinds from the test mod in the shipping mod  

---

## 7. Acceptance sketch

1. Open local map in a zone → pins appear for enabled types per current visibility mode, at MissionStart / scale / **visually matched** colors (or config overrides).  
2. Open local map at hub → **no** loot pins.  
3. Thumb left/right cycles a single type; up shows all; down hides/shows without losing category; state survives restart via runtime settings (config untouched).  
4. Open chest / pick up loot → that pin disappears on the next refresh.  
5. Reload save or restart mod mid-session → hooks reattach; zone map open still works.  
6. No sustained VR hitch on open or routine resync under normal loot density.

---

## 8. Open points (resolve before or during implementation plan)

- Exact config and runtime-settings file names/paths.  
- How to detect “current map is hub” reliably (level tag / map class / world name—confirm from exploration dumps).  
- MissionStart intrinsic color sample (measure baked tint once; bake compensation constants into the mod).  
- Confirm MissionStart does not conflict unacceptably with real mission start markers in normal play; document fallback (`Custom_1`) only if needed.

---

*Exploration complete. Approve or amend this design before implementation planning.*
