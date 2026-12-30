# Map sync / update hooks

Goal: re-apply loot pins when the **handheld local map** opens or returns to the local tab.

**Product scope (locked):** local `BP_Map_CurrentLevel_C` only. Wall + handheld global **out of scope** (no off-level scan on UE4SS 3.0.1 — see Multi-region section).

Probe: `JoeyTestMod` **v10.0-local-pins** — open/`OnMapEvent` loot; F9 appearance gallery → [`pin-appearance.md`](pin-appearance.md).  
Related: [`map-markers.md`](map-markers.md), [`loot-identification.md`](loot-identification.md), [`debug-input.md`](debug-input.md).

---

## Observed behavior (manual)

| Action | Effect on Custom_1 pins |
| --- | --- |
| Close handheld map | Pins clear |
| Switch local ↔ global tab | Pins clear |
| Manual F9 / ThumbUp scan | Pins place on **local** and **global** (current region tile accurate) |
| Wall map at hub | Not yet auto-testable — ThumbUp only fires on handheld |

So create/place contract is fine; **lifecycle** is missing. Need hooks that fire on open / tab change, then re-run the pin scan (after the game’s own `HideMarkers` / rebuild).

---

## Types dump leads (`BP_HandheldMap_C`)

> Guesses from the type dump. The real behavior, read from the Blueprint bytecode on 2026-12-30, is in `docs/design.md` §6: `Inspect` is never called on the map, `OnMapEvent` runs on open, `OnGripRelease` on close.

| Function | Likely meaning |
| --- | --- |
| `Inspect(On)` | Open/close / inspect pose for the map item |
| `SelectTab(Tab)` | Tab button routing (`UVRButtonComponent`) |
| `OnMapEvent` | Local map tab selected |
| `OnMapGlobalEvent` | Global map tab selected |
| `OnMissionEvent` / `OnJournalEvent` | Other tabs (probably no map pins needed) |
| `Show/Hide(Show)` | Folder contents visibility |
| `Use` / `OnGrip` | Grip/use — may be too noisy for auto-scan |

Child maps:

| Field / class | Role |
| --- | --- |
| `mapCurrent` (`BP_Map_CurrentLevel_C`) | Local region map |
| `mapGlobal` (`BP_Map_Global_C`) | Global overview; region children are `BP_Map_Level_C` |
| `BP_Map_Level_C:HideMarkers` | Likely clears pins on tab/close |
| `BP_Map_Level_C:UpdateMap` / `SetupMarkers` | Map refresh after tab |

---

## Attachment strategy (v9.1)

**No polling / no startup `RegisterHook`.** UE4SS requires the UFunction already in memory; early `BPA_BaseItem:ThumbUp` hard-fails (`Func: 0x0`).

| UE4SS / game event | Purpose |
| --- | --- |
| `RegisterLoadMapPostHook` | After level load → settle 750ms → attach handheld hooks + pin scan (wall + handheld maps) |
| `RegisterInitGameStatePostHook` | GameState init (also covers some transitions) |
| `RegisterBeginPlayPostHook` | If `BP_HandheldMap` begins play later → attach lifecycle hooks |
| `BP_Map_Level:OnGameStarted` / `OnLevelStartedEvent` | Native map refresh → delayed re-pin (wall map) |
| `BP_HandheldMap:OnAnyLevelStarted` / `OnLevelStarted` | Level change while map item exists |
| `Inspect` / `SelectTab` / `OnMapEvent` / `OnMapGlobalEvent` | Open / tab → delayed re-pin |

Open/tab still use **350ms delayed** scan so `HideMarkers` finishes first.

### Success criteria

- Cold menu→game: log `world-ready via LoadMapPost` (or InitGameState) then `map lifecycle hooks ready`
- Open handheld / tab switch → pins without ThumbUp or mod reload
- Enter hub: wall map gets pins from world-ready / OnGameStarted scan

---

## Probe history

| Version | Focus | Outcome |
| --- | --- | --- |
| v9.0-map-hooks | Hook Inspect/SelectTab/OnMap*/ShowHide + delayed auto-scan | Open OK; tab crash on `Tab:GetName` nullptr |
| v9.0.1-map-hooks | SelectTab: ignore Tab arg; resync only | Tab OK after **in-game mod reload**; cold menu→game = no open pins |
| v9.0.2-map-hooks | Lifecycle-only ready; NotifyOnNewObject + endless retry | Startup `RegisterHook` on BaseItem → `Func: 0x0` |
| v9.1-map-hooks | LoadMap/InitGameState/BeginPlay + native OnGameStarted; no poll | **Verified** — handheld cold-load OK |
| v9.2-multiregion | Dump map tiles + GameData/SpawnSave ToString + live counts | Hub: tiles OK, live Buffer=0, SPAWN_SAVE empty |
| v9.3-region-cache | Persist zone pins to `region_pins.txt`; reapply off-level | **Awaiting hub wall verify** |

### Cold-load failure (v9.0.1 / v9.0.2)

- v9.0.1: retries stopped on level-only hooks before handheld existed.
- v9.0.2: polling + early `RegisterHook` on `BPA_BaseItem:ThumbUp` (`Func: 0x0`).

---

### Cold-load (v9.1) — handheld OK

Lifecycle hooks attach after `LoadMapPost` / `InitGameState`. Wall map still hard to verify while only **current-region** live actors are scanned (hub does not show Buffer loot actors).

---

## Multi-region / full global map (v9.2)

### Problem

`FindAllOf` only sees **loaded** world actors. At base, Buffer/Pechorsk/etc. are typically unloaded → no live chests/guns/valuables/artifacts to pin on those global tiles. Map **widgets** for every region still exist (`BP_Map_Global` children / `BP_Map_Level` with `MapLevelTag` + `levelCenterLocation`) — placement API is fine; **data** is the gap.

### Types dump leads (off-level data)

| Source | What it may hold |
| --- | --- |
| `UPRGameData.SpawnSaveData` (`USpawnerGameData`) | Persisted spawn state across levels |
| `USpawnerGameData.anomalySpawners` → `FAnomalyFieldData.ArtifactData` | `FSpawnGameData` (InstanceId, TypeID, **Transform**) per cluster spawner id |
| `SaveSpawnedItemData` / item maps | Loose world items with transforms (guns/valuables?) keyed by SpawnerId |
| `UMapPointsConfig.levelCenters` | `LevelTag → FTransform` for coordinate space |
| `WorldToLevelLocation` / `LevelToWorldLocation` | Convert between world and per-level relative |
| `UPRGameData.CurrentLevelTag` / `VisitedLevels` / `MapsData` | Level context (prefer live `BP_Map_CurrentLevel.MapLevelTag`; CurrentLevelTag often `None`) |
| `FStashData` / stash actors | Chests likely **not** fully reconstructible from save alone without level loaded — TBD |

**Constraint:** UE4SS `TMap`/`TArray` walks hard-fault (OpenedIDs / ArtifactActors). Prefer `SpawnSaveData:ToString()` and field reads; avoid iterating maps until a safe pattern is proven.

### Map surface (already verified)

Global/wall tiles are separate `BP_Map_Level_C` actors per `MapLevelTag`. Pin with that tile’s `levelCenterLocation` (parity v3.2). Listing tiles in memory ≠ having loot coords for unloaded levels.

### Probe (v9.2)

On each scan, dump:

1. Every `BP_Map_CurrentLevel` / `BP_Map_Level` / `BP_Map_Global` (tag, center, full name)
2. `PRGameData` Current/Previous/Next level tags
3. `SpawnSaveData:ToString()` preview (no TMap iterate)
4. Live actor counts (stash/gun/artifact/valuable) — expect ~0 for unloaded zones at hub

### Probe results (Buffer vs Hub, v9.2)

| | In Buffer | At Hub |
| --- | --- | --- |
| MAP_TILE Buffer/Castle/… | Present (`L_Common`) | Present **×2** (`L_Hub` wall + `L_Common` handheld) |
| LIVE stash/gun/artifact/valuable | 21 / 9 / 7 / 7 | 1 / 22 / 9 / 0 — **no Buffer world loot** |
| `SPAWN_SAVE:ToString()` | len=0 | len=0 |
| `PRGameData` Current/Prev/Next | None | None |

**Verdict:** Placement surfaces for the full global map are available at hub. **Live `FindAllOf` cannot supply other regions** once unloaded. `SpawnSaveData:ToString()` is a dead end (empty). Off-level pins need either a safe TMap reader (unproven) or a **session/file cache** written while visiting each zone.

Hub also shows shop-case `BP_Artifact_Regen` as WORLD (~3.6 m) — do not treat Hub live artifacts as zone loot.

### Approach (v9.3) — region pin cache (visit-required)

```text
While in Level.Zone.*:
  scan live loot → write/replace that zone’s rows in region_pins.txt
At Hub / any time:
  load cache → CreateMarker on matching MapLevelTag tiles
```

Hub log showed `cachedOther=6` / `6 map apps` after a Buffer visit — **data reached re-apply**, but wall still looked empty (likely L_Hub `CreateMarker`/on-paper/visibility, not empty cache). Still **does not** satisfy “pins for zones the player never entered this tide.”

### Diligent options check (product decision)

Runtime: **UE4SS v3.0.1 Beta #0** (ITR 4.27 Shipping). Official `TMap:ForEach` landed in **UE4SS 4.0** — **not** available on this install. That matches our hard faults on `pairs`/`Num`/`[]` for TMaps/TArrays.

| Approach | Viable for “scan without visiting”? | Notes |
| --- | --- | --- |
| `FindAllOf` live actors | **No** | Only GUObjectArray instances; unloaded zone actors EndPlay and disappear (confirmed Buffer→Hub) |
| `SpawnSaveData:ToString()` | **No** | Empty both zones |
| TMap `pairs` / `Num` / `[]` | **No** on 3.0.1 | Hard-fault (OpenedIDs, ArtifactActors, etc.) |
| `TMap:ForEach` on `anomalySpawners` / item maps | **Not on current UE4SS** | Would need UE4SS **4.x** upgrade; even then only if save stores full transforms for all loot types; upgrade may break MCM/Jumpmod/ITR |
| `PRGameData:PrintData` | Unknown / unlikely | Possible log dump; not structured pin coords; low odds |
| `ULevelManager:LoadLevel` force-stream | Technically possible, **reject** | Loads whole zone into memory; gameplay/perf risk; not “scan” |
| Static `MapPointsConfig` / cluster `ArtifactPoints` | **Incomplete** | Possible **slots**, not “spawned this tide” / looted state |
| Disk `.sav` parse | Out of scope / fragile | Versioned binary; worse than SpawnerGameData |
| Visit cache / `region_pins.txt` | Only after visit | Fails the “never went there” requirement |

**Conclusion for mod scope:** With **UE4SS 3.0.1** on ITR 2.7, there is **no practical way** to read other zones’ current loot without the player (or the game) loading that level. Wall map + handheld **global** overview are not worth supporting for automatic loot pins. Keep pins on **handheld current-region** map only.

The only remaining “maybe” is upgrading UE4SS to 4.x and probing `SpawnSaveData.anomalySpawners:ForEach` — treat as a separate, high-risk experiment, not the default plan.

---

## Next step

**Done — scope locked.** Optimize local open/`OnMapEvent` (v10.0). Pin shape/size → [`pin-appearance.md`](pin-appearance.md).
