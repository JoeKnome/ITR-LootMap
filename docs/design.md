# Loot Map — Design

Status: **shipped**  
Scope: Into the Radius 1 (2.7), UE4SS Lua mod, **handheld local map only** (`BP_Map_CurrentLevel_C`).  
Exploration notes (historical): `docs/exploration/`.

---

## 1. Overview

While the player has the **local** level map open **in a Radius zone** (not the hub), the mod shows map pins for nearby loot of four kinds: **chests**, **guns**, **valuables**, and **artifacts**—with **large ammo crates** included as a **guns** subtype (turquoise ring, not a fifth ThumbUp cycle kind). Optional **collectibles** (lore and decorations, off by default) are a fifth filter step. Pins update from the currently loaded world only (no off-level / wall-map scanning).

- Opening a chest or picking up a loot item **clears** that item’s pin on the next refresh.
- **ThumbUp** (the **B** button on most controllers, the same button as safety/fire select on guns) on the handheld map cycles which pin types are visible (one forward cycle across the enabled categories + Hidden).
- A paper-map filter label shows `LootMap: <Category>` (or `LootMap: Hidden`).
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
| Chests | Orange (v2.1.0; was `255, 114, 33`) | `255, 70, 8` | `(1.000, 0.275, 0.031, 1)` |
| Guns | Royal blue | `5, 33, 248` | `(0.020, 0.129, 0.973, 1)` |
| Ammo crates (guns subtype) | Turquoise | `64, 224, 208` | `(0.251, 0.878, 0.816, 1)` |
| Valuables | Emerald green | `3, 144, 48` | `(0.012, 0.565, 0.188, 1)` |
| Artifacts | Grape purple | `146, 22, 223` | `(0.573, 0.086, 0.875, 1)` |
| Lore (collectibles) | Yellow | `255, 220, 20` | `(1.000, 0.863, 0.078, 1)` |
| Decorations (collectibles) | Dijon mustard | `150, 95, 8` | `(0.588, 0.373, 0.031, 1)` |

Colors are applied per pin via the marker widget image tint. Config may override each type’s color. Tint is a direct RGB→linear multiply (no baked-tint compensation).

### Lifecycle of a pin

| Event | Behavior |
| --- | --- |
| Local map open / switch to local tab (zone) | Populate pins for enabled, visible types from the current world |
| Local map open on hub | No loot pins; skip population |
| Chest opened | Remove that chest’s pin |
| Loot picked up / no longer world-active | Remove that item’s pin |
| Tide finished (`OnTideFinished`) | Clear opened-stash session memory and rebuild pins |
| Map closed | Clear applied loot pins (stock map markers untouched aside from normal game behavior) |
| ThumbUp cycle | Rebuild pins for the next filter step (see Controls) |

Identification of chests, guns, large ammo crates, valuables, and artifacts follows the recipes in `docs/exploration/loot-identification.md`: stashes/chests, world firearms (excluding stash-contained / bot-owned), large ammo crates via `BPA_AmmoBox_L_C` (same active-world, ownership, and unopened-stash exclusions as guns), valuables tags, and pre-reveal artifact actors as applicable.

---

## 3. Filter label

A short category label sits on the paper map surface (same space as pins):

| Property | Value |
| --- | --- |
| Marker | `EMapMarker.GatePosition` via `CreateMarker` (`Setup` for text) |
| Text | `LootMap: All` / `Chests` / `Guns` / `Valuables` / `Artifacts` / `Collectibles` / `Hidden` |
| Color | Stock black (Gate/Hint text color APIs are visual no-ops) |
| Alignment | Stock center justification |
| Scale | `0.04` (fixed in code) |
| Position | `config.filterLabel.x` / `y` (paper-local; +X up, +Y right) |

The label syncs after pins on every resync and hides when the map closes. Soft-fail: label errors must never block pin placement.

---

## 4. Controls

Visibility changes persist in the **runtime settings** file (§5), not in config.

**Input:** a single `ThumbUp` hook on the handheld map. Other thumb directions are not registered. A short debounce collapses duplicate `ThumbUp` fires from one press.

| Input | Behavior |
| --- | --- |
| **ThumbUp** (map) | Cycle **forward**: `all` → each **non-empty** loot kind → **hidden** → (wrap). |

Hide is a step in that cycle (category remembered while hidden).

### Visibility model

- **Hidden** — no loot pins drawn; remembered category preserved; label shows `LootMap: Hidden`.
- **Shown + all** — every config-enabled type.
- **Shown + single** — exactly one type in the cycle order.

**Cycle order** (forward): All → Chests → Guns → Valuables → Artifacts → Collectibles → Hidden → (wrap).  
Disabled types in config are skipped. Kinds with **zero** instances on the current map are skipped for that gesture (checked again at each press; enabled large ammo crates count toward keeping the `Guns` step present).

### Map open / tab

Opening the local map, or switching a tab so the local level map is active, **automatically populates** pins using the current runtime visibility mode and config (enablement, colors, scale)—**except on the hub**, where population is skipped. Population must respect “pins hidden” (draw nothing until ThumbUp reveals them).

---

## 5. Config and runtime settings

Two separate files:

### Config (player-editable, `config.ini`, v2.0.0)

Static preferences in a flat `key = value` file the player edits in Notepad. The zip ships **no** config file: on first launch the mod writes `config.ini` with commented defaults (`ConfigStore.DEFAULT_TEXT`), so Vortex or manual updates never overwrite the player's settings. Read by `ini.lua` (BOM, CRLF, `;`/`#` comments, inline comments after whitespace, quotes, case-insensitive keys); a bad line is skipped and reported without affecting other lines.

| Key | Meaning | Default |
| --- | --- | --- |
| `pinScale` | `UpdateMarker` ScaleMultiplier for loot pins (must be above 0) | **0.4** |
| `chests`, `guns`, `ammoCrates`, `valuables`, `artifacts` | Include type in population and cycle (`true`/`false`, also yes/no/on/off/1/0) | **all true** |
| `lore`, `decorations` | Collectibles: include in population; either one adds the Collectibles step (v2.1.0) | **false** (both **true** in `dev/config.ini`) |
| `<type>Color` | RGB as three whole numbers 0-255 (`255, 70, 8`; commas, spaces or parentheses) | Colors in §2 |
| `debugLogs` | Verbose UE4SS console logging (not in the generated file) | **false**; **true** in `dev/config.ini` |
| `filterLabelX` / `filterLabelY` | Paper-local label position, +X up, +Y right (not in the generated file) | `-39` / `35` |

A missing key or empty value uses the default silently. An unusable value, an unknown key (likely a typo, including the removed 1.x `pinsDefaultShown`) or an unreadable line uses the default and prints an always-on `[LootMap] WARNING: config.ini line N: ...` naming the key and value.

`ammoCrates` is configurable for enabled and color alongside the four main kinds, but is **not** a ThumbUp cycle step: crate pins are drawn with **Guns** and **All** (when `guns` and `ammoCrates` are both true), and the filter label remains `LootMap: Guns`.

**Missing settings (v2.1.0):** a player setting that an existing `config.ini` lacks is appended with its comment at its default, like in the other mods. Nothing the player wrote is changed; a setting on an unreadable line doesn't count as missing, and a UTF-16 or read-only file is left as it is.

**Changed defaults (v2.1.0):** a value that still equals the default of an earlier release counts as not customized and is replaced by the new default (Joey). Only the value on that line changes. Old defaults are listed in `CHANGED_DEFAULTS` (`config_store.lua`), each with a revision number; `runtime.lua` keeps the revision a file is up to, so each change is applied once and a player can still set an old default on purpose afterwards. So far only `chestsColor` (`255, 114, 33` until 2.0.3); no other default changed since 1.x.

**Migration from 1.x:** LootMap 1.x shipped `config.lua` (a Lua table). When `config.ini` is missing and a `config.lua` exists, the mod runs it in an empty environment (no access to `os`, `io` or game functions), carries `pinScale`, `types.*.enabled`/`color`, and non-default `debugLogs`/`filterLabel` into the new `config.ini`, then renames the old file to `config.lua.old`. An unreadable `config.lua` gives defaults plus a warning. `pinsDefaultShown` is dropped.

Only the load line (`[LootMap] vX.Y.Z loaded successfully`) and config warnings print when debug logs are off.

**In-game checks, 2026-12-20, v2.0.0 (passed):**

- Migration: a 1.x `config.lua` with `pinScale = 0.8`, white chests and `debugLogs = true` became `config.ini` with those values (`config migrated` in the log), the old file became `config.lua.old`, and pins were larger with white chests (user check). The B-button cycle and filter label worked as before.
- Warnings: `gunsColor = red` and a misspelled `artifactColor` each printed an always-on `[LootMap] WARNING: config.ini line N: ...`, and both pin types kept their default colors (user check).

**In-game check, 2026-12-31, v2.1.0 (passed):** Joey's 2.0.0 `config.ini` got the new chest color and the four missing collectibles settings on the first launch, and nothing else in it changed (compared with a copy); `runtime.lua` got `defaults = 1`. No warnings.

### Runtime settings (mod-owned)

Persisted visibility state written by the mod when the player uses ThumbUp. Kept **separate** from config so hand-edited defaults are not clobbered.

| Key | Meaning |
| --- | --- |
| Pins hidden vs shown | Current visibility |
| Current category | `all` or which single type |
| `defaults` | Revision of the defaults that `config.ini` is up to (v2.1.0) |

On first run (no runtime file), pins start **shown** on category `all`. Later sessions load runtime settings.

| File | Path |
| --- | --- |
| Config | `<LuaMods>/LootMap/config.ini` (mod-written on first launch; not shipped, not in git) |
| Runtime | `<LuaMods>/LootMap/runtime.lua` (mod-written; not in git) |

---

## 6. Functional requirements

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

**Refresh model (v2.0.1).** A hook only notes what happened. The refresh then runs as one job in small steps, one per frame, on the game thread (`frame.lua`, driven by the player's `ReceiveTick`; order of steps in `map_service.lua`).

- **Threading:** no game object is touched in an `ExecuteWithDelay` callback. On UE4SS 3.0.1 those run on a second thread that shares the Lua state with the game thread without a lock (read in the 3.0.1 source). 2.0.0 ran a loot scan there on every B press. If the player tick can't be hooked, a timer that hops to the game thread drives the steps instead; otherwise no timer is used at all (since 2.0.2).
- **Searches:** a refresh does two searches (stashes and `BPA_BaseItem_C`, the parent of every loot item) with the engine's own actor search since 2.0.3 (below); if that can't be used, with `FindAllOf`, 8 frames apart. 2.0.0 did 8 per map open and 13 per B press. A burst of map events shares one search (2 s), and B presses reuse it for 15 s; found actors are still checked on every refresh.
- **Frame budget:** about 1 ms per step besides the searches, at most 60 items sorted, 20 checked, 25 pins moved or 4 pins made per frame. A `FindAllOf` can't be split and costs 20 to 32 ms (runs 1 to 3).
- **Pins are pooled** per map actor: moved and recolored, made only when there aren't enough. 2.0.0 made new pins on every refresh and only hid the old ones.
- **Stale data:** found actors are released when the map closes, and everything is forgotten untouched on a level change. Objects are checked for `PendingKill` before use, since `IsValid` still says yes for a destroyed object until it is garbage collected.
- **Cut-short callbacks:** UE4SS ends a callback when a call hits a dead object, and `pcall` can't stop it. Every loop moves on before it touches an object, so the next frame continues after the bad one, and the pin that caused it is dropped.

With `debugLogs` on, every refresh logs one `TIMING refresh` line with its longest frame per step, tracked actors and pool size.

**What the game does** (Blueprint bytecode of `BP_HandheldMap` and `BP_Map_Level`, 2026-12-30; output in `_scratch\lootmap-bp` on Joey's PC):

- Held means open. `OnGrip` opens the map and calls `OnMapEvent`, its only caller; `OnGripRelease` closes it. `Inspect` is empty on the map and nothing calls it.
- `OnMapEvent` calls `SelectTab`, then `mapCurrent:UpdateMap()`, whose `HideMarkers` hides every widget on the page, ours too. Nothing is destroyed. Closing hides the whole page, so the mod hides nothing itself.
- The tab buttons only fire `SelectTab`, for all four tabs. `mapCurrent:IsActorTickEnabled()` is true only while the local tab is open.
- Zones stream into one world: `LoadMap` hooks run for the menu and the hub, not between zones, and the map keeps its pins from zone to zone. `PRGameMode:OnLevelLoaded` (native) runs on every zone load.
- By its code, `UpdateMap` also runs on some mission events and custom map marks while the page is open, which would hide our pins too (not seen in game, run 3). Since 2.0.2 the mod hooks `BP_Map_CurrentLevel_C:UpdateMap` and draws them again.

**Run 1 (first 2.0.1 build, 2026-12-30):** Joey saw no hitches or bugs over several zones. Log: 23 refreshes, no errors, no crash, 55 pins made at most, 0 lost. Longest frame per step 2 ms, except a search: 20 ms, up to 32 ms. But the player tick was never hooked (the timer drove everything) and open and close were never seen (`Inspect`). B wasn't tested. The next build hooks `OnMapEvent`, `OnGripRelease` and `OnLevelLoaded`, and tries the tick again when the map is opened.

**Run 2 (second build, 2026-12-30):** Joey saw no hitches and correct pins and filters over several zones, the base and two save loads. Log: tick hooked at startup, 11 opens and 11 closes seen, 60 B presses all in the right order (1 needed a new search), no errors, 0 pins lost. Longest frame per step 2 ms, except the searches on open: 20 to 27 ms. Joey then tested every tab and back to the local map: works. A crash report from when the game closed is an old one that this game has with UE4SS, from before any of these mods (Joey).

**Attaching hooks (2.0.2, `hooks.lua`).** Fixed class paths, checked with `StaticFindObject`, so no whole-game search. Tried at startup, after each `LoadMap`, `InitGameState` and `OnLevelLoaded`, and about once a second from the player's tick until all are in place. 2.0.1 also hooked every actor's `BeginPlay` and `BPA_BaseItem_C:ThumbUp`; the map isn't a `BPA_BaseItem_C`, so that one only ever ran for other items.

**Run 3 (2.0.2, 2026-12-30, 25 minutes):** everything on the check list passed, including B going from an emptied Guns filter to Valuables. Log: all hooks attached 5 s after load, 43 refreshes, no errors, 0 pins lost, no step rising over time. Searches: median 21 ms, twice 32 ms; everything else 2 ms or less. Finishing a mission objective with the map open did not redraw the page (Joey: the game's own mission pin also updated only on reopening), so the redraw hook has only been seen working on a tab return.

**Fast search (2.0.3, `actor_search.lua`).** `GameplayStatics:GetAllActorsOfClass` uses the engine's table of objects per class. Its array out parameter needs a detour:

- UE4SS never frees the array, and the tagged 3.0.1 overwrites memory when it isn't empty (fixed later, UE4SS #477). The ITR repack is "3.0.1 Beta #0", commit `c62ada0` (February 2025), where a plain call would only leak. Read that commit's source, not the tag's, but keep both safe.
- The mod hooks the same function. The pre callback gets the parameter's real address (the post callback only a stale copy); the post callback copies the actors out of the array and calls `Empty`, which frees it. Calls by the game itself pass through untouched.
- The first call asks for a class without actors (`ANote`) to prove that the hook runs. Until then, and if anything is missing, `FindAllOf` is used.
- Reading an array property or parameter is safe with `#array` and `array[i]` up to that length. Reading past the end or using a name that isn't a member (`Num`, `Get`) is what failed in the old probes.

**Run 4 (2.0.3 test build, 2026-12-30, two zones and the base):** same number of actors as `FindAllOf` in 5 of 5 comparisons (256 items, 20 chests), and none in one list only. 60 fast searches of up to 707 items, 0 to 1 ms each, once 3 ms. Longest frame of the search phase on open 4 ms (was 20 to 32), including a log line per search. No errors, 0 pins lost. The launch before it crashed on the render thread while loading a save; see run 5.

**Run 5 (2.0.3, 2026-12-30):** Joey went through the whole check list (first open, filters, second zone, several save loads): works. One save of Joey's crashes on loading, always with the same stack on the render thread, also with every Lua mod switched off, and it holds nothing from LootMap. Not this mod; not investigated further (Joey).

**Run 6 (first 2.1.0 build with collectibles, 2026-12-31, 8 minutes):** pins on the right items, cleared after taking one, label fits, no hitches (Joey). A note that was read and dropped keeps its pin, like any dropped item, which is what Joey wants. Log: 16 refreshes, 20 collectibles pins, up to 69 tracked actors, no warnings or errors, 0 pins lost. Longest frame 4 ms (a search), everything else 3 ms or less. The two color settings missing from `config.ini` were added at the end, the rest unchanged. Only the colors were changed afterwards.

### Platform constraints

- Target **UE4SS 3.0.1** (Into the Radius 1 shipping stack). APIs unavailable or unsafe on that build (e.g. certain TArray walks, TMap:ForEach) must not be used.  
- **Local map only** — wall / global tiles do not get off-level loot pins.  
- **No hub loot pins** — skip population on the hub local map.  
- Marker create/update path: `CreateMarker` + `UpdateMarker` + direct image tint for appearance.  
- Hub detect: not hub if `MapLevelTag` is `Level.Zone.*`; else Hub in map/world name.

---

## 7. Non-goals

- Drawing loot on wall or global maps for unloaded regions  
- Marking loot on the hub / base map  
- Custom marker meshes / textures beyond MissionStart + tint + scale  
- Replacing the stock mission marker UX for actual missions  
- Distinct per-direction D-pad filters (not available reliably to Lua)  
- Gallery / debug keybinds from the test mod in the shipping mod  

---

## 8. Acceptance sketch

1. Open local map in a zone → pins appear for enabled types per current visibility mode, at MissionStart / scale / colors (or config overrides); filter label visible.  
2. Open local map at hub → **no** loot pins (label may still show).  
3. ThumbUp cycles All → each non-empty kind → Hidden → wrap; state survives restart via runtime settings (config untouched).  
4. Open chest / pick up loot → that pin disappears on the next refresh.  
5. Reload save or restart mod mid-session → hooks reattach; zone map open still works.  
6. No sustained VR hitch on open or routine resync under normal loot density.
