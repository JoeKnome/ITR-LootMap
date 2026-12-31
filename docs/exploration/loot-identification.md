# Loot identification exploration

Goal: deterministically find in-world instances (and positions) for four loot categories, then feed the map-marker pipeline documented in `map-markers.md`.

Probe mod: `g:\SteamLibrary\steamapps\common\IntoTheRadius\IntoTheRadius\Content\Paks\LuaMods\JoeyTestMod\Scripts\main.lua`  
Game: **Into the Radius 1** version **2.7** (not ITR2). Types dump: `Loot Map/types/`.

**VR debug input:** solved — left-hand map **D-pad up** (`ThumbUp`). See [`debug-input.md`](debug-input.md).

---

## Categories

| # | Category | Player-facing meaning | Identification status |
| --- | --- | --- | --- |
| 1 | **Valuable chests** | Locked/valuable stashes with an **indicator lamp** — not drawers/cabinets | **Solved** (v4.3) |
| 2 | **Loose guns** | Firearms in the world, not in chests, not on player body/inventory/hands | **Solved** (v6.9.3) |
| 2b | **Large ammo crates** | Multi-hundred-round crates (guns subtype; excludes small boxes & mags) | **Dump-derived** (`BPA_AmmoBox_L_C`; runtime verify in Buffer/zone) |
| 3 | **Valuables** | Sell-only junk (cameras, documents, etc.) | **Solved** (v7.1) — `Item.Special.Valuables.*` + HolderID |
| 4 | **Artifacts** | Anomaly loot; often invisible until detector reveal | **Solved** (v8.0.2) — actors exist pre-reveal; `Item.Artifact.*` |

---

## 1. Valuable chests (solved)

### Types dump leads

| Symbol | Notes |
| --- | --- |
| `ABPA_Stash_C` | Extends `BP_LootSpawnPoint` / `APRLootSpawner`. Fields: **`SM_IndicatorLamp`**, `StorageDoor`, `StashTypeTag`, `Setup(StashSpawnInfo)` |
| `ABP_Stash_Small_C` | Concrete stash BP (`: ABPA_Stash_C`) |
| `ABP_Stash_Hidden_C` | Extends small stash (mission/hidden variant?) |
| `IIStashActor` | `Setup(StashSpawnInfo)` interface |
| `FStashSpawnInfo` / `FStashData` | Spawn/config data |
| Cheat | `SwitchCheatShowStashes` / `GetCheatShowStashes` — game already treats stashes as a distinct set |

Hierarchy sketch:

```text
APRLootSpawner
  └ BP_LootSpawnPoint_C
      └ BPA_Stash_C          ← indicator lamp lives here
          └ BP_Stash_Small_C
              └ BP_Stash_Hidden_C
```

Drawers/cabinets are **not** under `BPA_Stash` in the dump (no Drawer/Cabinet stash subclasses found). Ordinary openables likely use other item/holder paths — runtime scan must confirm we do **not** pick them up via `FindAllOf("BPA_Stash_C")`.

### Verified scan (Buffer zone, v4.1)

`FindAllOf("BPA_Stash_C")` → **21** actors, all with `SM_IndicatorLamp`. Types observed:

| Class | `StashTypeTag` | Likely in-game | Count (Buffer sample) |
| --- | --- | --- | --- |
| `BP_Stash_Starter_C` | `Item.Stash.Starter` | Red starter chest | 1 (1.1 m from player at spawn shed) |
| `BP_Stash_Small_C` | `Item.Stash.Small` | Orange chest | many |
| `BP_Stash_Large_C` | `Item.Stash.Large` | Silver chest | several |
| `BP_Stash_Hidden_C` | `Item.Stash.Hidden` | Hidden/mission? | 1 far (other level / common) |

Emptying the starter chest **did not** remove it from the scan (still listed) — pin clear-on-loot is a later lifecycle concern.

### Identification recipe (chests) — verified

```text
FindAllOf("BPA_Stash_C")
filter ACTIVE:
  actor.bHidden == false
  GetActorEnableCollision() == true
  (body/lamp mesh flags alone are insufficient — dormant slots still show vis=true)
→ world = K2_GetActorLocation()
→ kind  = StashTypeTag  (Item.Stash.Starter|Small|Large|Hidden)
```

Dormant spawn slots: `bHidden=true` + `collision=false` (Buffer sample: 10 dormant / 11 active).  
`SpawnChance` was `1.0` on both — not a discriminator.  
Opening/emptying a chest does **not** flip ACTIVE → still visible actor; pin clear-on-loot is a later lifecycle rule (e.g. open state / empty contents / tide).

Map pin colors used in probe: Starter red, Small orange, Large silver, Hidden purple.

### Open vs closed (v6.9.3)

**UE4SS dead ends (do not revive):**
- `IsStashOpened(FGameplayTag, …)` — cannot Set tag struct
- `OpenedIDs` TArray — `Num`/`Get`/`[]` hard-error
- **`RecordStashOpen` hook** — crash (`success` nullptr)
- **`FireOnStashOpened` hook** — also crashes on chest open (v6.9.2)
- Lamp `K2_GetVectorParameterValue` — nullptr hard-error
- `tostring(InstanceId)` → `"FString: 0x…"` — must use `:ToString()`

| Signal | API | Role |
| --- | --- | --- |
| Door | `StorageDoor:IsOpened()` / `IsClosed()` | **Only** safe open detector |
| Session set | `openedStashIds[InstanceId:ToString()]` | Seeded when scan sees `IsOpened`; persists after lid closes |

**Pin policy:** `doorOpened` or session set → opened (content pins OK). Else → unopened (suppress contents).

### Chest follow-ups (mod design)

- Include `Item.Stash.Hidden`?
- Clear chest pin when `IsStashOpened`
- Tide / reset clears `OpenedStashes`? → mod clears `openedStashIds` on `BP_PRGameMode:OnTideFinished` (v1.7.1)

---

## 2. Loose guns (solved)

### Leads

- Common parent: **`BP_FirearmItem_C`** (`ABPA_BaseItem_C`) — covers mag firearms, pump, revolvers, etc.
- Fields: `Ownedby` (pawn), `GrippingController`, `Bot Owner`, `WeaponProxy`, `ItemTypeTag`, `OnAddedToHolster`.
- Player inventory is **physical**: holsters / holders / hands (grip).
- Proxies (`BP_Proxy_Item_Weapon_*`) may exist separately — probe first with firearm base.

### Probe results (Buffer, v6.0)

| Gun | Dist | Signals | Verdict |
| --- | --- | --- | --- |
| Gsh18 / SKS | ~1.5m | grip + Ownedby=player + **attach=player** | held — exclude |
| IZ27_full | ~1.8m | grip=false Ownedby=nil **attach=player** | holster — exclude via attach |
| **PM (thrown)** | 10.3m | grip=true Ownedby=player **attach=nil** | floor — was wrongly excluded |
| PM (mimic) | 267m | BotOwner=Char_Mimic_PM + no-collision | bot — exclude |

**Lesson:** `GrippingController` and `Ownedby` are **stale after throw**. Reliable “on person” signal is **`GetAttachParentActor`** (player/holster). Floor guns: `attach=nil`.

### Probe results (Buffer, v6.1)

In-hand **PM**: `attach=nil` (VRE grip, not socketed) → false **LOOSE**. Holstered guns still correctly `attach=player`.

### Probe results (Buffer, v6.2.1)

Player hand / holster / throw cases OK. **DoubleBarrel inside chest** still LOOSE (`attach=nil`, not held) — chest loot uses **holder volumes**, not attach parent.

### Wrong turns (do not revive)

- **`BPA_Holder`**: backpack / holster / pouch volumes — **not** chests. `GetHeldObjects` was empty for chest loot.
- **2m stash proximity**: false-excludes floor guns near chests (SawOff @55cm, tossed DoubleBarrel @120cm).

Chests are still **`BPA_Stash_C`** (same as category 1), with `StorageBody` / `StorageDoor` — no holder interaction volume.

### Identification recipe (guns) — verified v6.9.3

```text
FindAllOf("BP_FirearmItem_C")
ACTIVE stashes = BPA_Stash_C (not hidden + collision)
  id = InstanceId:ToString()   -- NOT tostring() (that yields "FString: 0x…")
  if StorageDoor:IsOpened() then openedStashIds[id] = true
  stash.opened = openedStashIds[id] or door IsOpened

EXCLUDE gun if:
  bHidden | no collision | Bot Owner set
  | GetAttachParentActor looks player/holster/holder/...
  | GrippingController/Secondary:GetIsObjectHeld(gun)
  | overlaps UNOPENED stash (IsOverlappingActor / StorageBody)
LOOSE otherwise (incl. overlap of OPENED stash → pin contents)
pin LOOSE as cyan Custom_1
```

**Verified (Buffer):** closed starter → no PM pin; open starter → PM LOOSE+cyan; hand/holster EXCLUDED; floor/thrown OK; mimic EXCLUDED.

### Gun follow-ups (mod design, not blockers)

- Persist `openedStashIds` across sessions (OpenedIDs unreadable in this UE4SS)
- Clear **chest** pin when `opened` (separate from gun filter)
- Proxies / natural world spawns beyond Buffer sample

---

## 2b. Large ammo crates (dump-derived; runtime verify in Buffer/zone)

Status: **dump-derived** (`types/BPA_AmmoBox.lua`, `types/BPA_AmmoBox_L.lua`, `types/BP_AmmoBox_L_*.lua`); runtime verify in Buffer/zone.
Wired as `ammoCrates` (turquoise guns subtype — shown under `All` and `Guns`, not a separate ThumbUp step).

### Types dump hierarchy

```text
BPA_BaseItem_C
  └ BPA_AmmoContainer_C
      └ BPA_AmmoBox_C            ← small ~20–30 round boxes (excluded)
          └ BPA_AmmoBox_L_C     ← large multi-hundred-round crates (included)
              └ BP_AmmoBox_L_*  (~36 caliber variants)
```

**Class exclusions:**
- Small ammo boxes (`BPA_AmmoBox_C` / `BP_AmmoBox_*` non-`_L_`) sit above `BPA_AmmoBox_L_C`, so scanning `BPA_AmmoBox_L_C` excludes them automatically.
- Magazines (`BP_MagItem_C`) also descend from `BPA_AmmoContainer_C` on a sibling branch (not under `BPA_AmmoBox_L_C`), so they are excluded by class as well.

### Identification recipe (large ammo crates)

```text
FindAllOf("BPA_AmmoBox_L_C")
EXCLUDE if:
  not active world (bHidden | GetActorEnableCollision() == false)
  | itemIsOwned (grip / attach-parent / HolderID)  — same helpers as guns
  | overlaps UNOPENED stash (stash actor / StorageBody)
PIN remaining as kind ammoCrates (turquoise; grouped with Guns / All)
```

- Empty crates **are** pinned (no `GetAmmoCount` / `IsFull` gate).
- No separate `Bot Owner` check (guns keep their mimic check; crates reuse the shared active-world, ownership, and unopened-stash filters unless runtime reveals bot-carried crates).

---

## 3. Valuable sell-only loot (solved)

### Identification

No shared parent class. Runtime `ItemTypeTag` prefix:

```text
Item.Special.Valuables.Item_1  → BP_WeatherMonitor_Valuable_C
Item.Special.Valuables.Item_2  → BP_Valuable_Camera_C
```

Class-name fallback (same set): `*Valuable*` on `BPA_BaseItem_C`, **excluding** `Artifact_Valuable_*` (artifacts).

| Class | Notes |
| --- | --- |
| `BP_Valuable_Camera_C` | Research camera (not player-usable `BP_Camera`) |
| `BP_Documents_Valuable_C` | Secret documents |
| `BP_WeatherMonitor_Valuable_C` | Distinct from usable `BP_WeatherMonitor_C` |
| `BP_Dictophone_Valuable_C` | |
| `BP_SampleContainer_Valuable_C` | |
| `BP_MilitaryContainer_Valuable_C` | |

### Probe results (Buffer)

| Item | Dist | Signals | Verdict |
| --- | --- | --- | --- |
| WeatherMonitor | ~2m | HolderID Hand (v7.0) | false LOOSE → fixed v7.1 |
| WeatherMonitor | ~2m | attach BackPack / SmallPouch | EXCLUDED OK |
| WeatherMonitor | held either hand (v7.1) | `holder=Item.Holder.Hand.*` | **EXCLUDED verified** |
| Valuable_Camera | ~194m | LOOSE behind furniture | **Spawned** — pin OK; hard to see visually |

### Identification recipe (valuables) — verified v7.1

```text
Find actors with ItemTypeTag under Item.Special.Valuables.*
  (or class *Valuable* excluding Artifact_Valuable)
EXCLUDE if:
  bHidden | no-collision
  | attach looks owned
  | GetIsObjectHeld (when it works)
  | HolderID looks player-owned:
      Item.Holder.Hand.* | Backpack.* | Holster.* | Pouch.* | Slot.* | Vest.*
      | Item.Artifact   (small/artifact pouch occupancy)
  | overlaps UNOPENED stash
pin LOOSE as gold Custom_1
```

Chest containment / open-door rules identical to guns. HolderID is required for VRE in-hand (attach=nil; `GetIsObjectHeld` unreliable on valuables).

### Valuable follow-ups (mod design, not blockers)

- Prefer tag prefix over class-name list in final mod
- Confirm other `Item.Special.Valuables.Item_*` IDs in later zones

---




## 4. Artifacts in anomalies (solved)

### Identification

```text
FindAllOf("BPA_Artifact_C")
ItemTypeTag under Item.Artifact.*   (e.g. Regen, Steps, Blank)
EXCLUDE if attach/HolderID looks player-owned (same as valuables)
PIN remaining world artifacts (whether detector-revealed or not)
```

**Actors exist before detector reveal.** Buffer hazard field: 7 actors present on first scan with no detector use. Count did not change after revealing Steps. Pickup → OWNED (`HolderID=Item.Holder.Hand.Right`); pin cleared.

### Probe results (Buffer, v8.0.2)

| Scan | Steps @ 114656 | Status | Notes |
| --- | --- | --- | --- |
| 1 pre-detector | coll=true, revealHid=? | labeled REVEALED (heuristic wrong) | Actor already live; visually unrevealed in-game |
| 2 post-reveal | coll=true, **revealHid=false** | same actor | Only `RevealGeo` became readable/false |
| 3 picked up | HolderID Hand.Right | OWNED | Pin gone; regen in bag still OWNED |

Other pins matched known anomaly areas; not all visited. Regen in backpack correctly filtered.

### Visibility signals (UE4SS-safe)

| Signal | Pre-reveal | Post-reveal | Usable? |
| --- | --- | --- | --- |
| Actor still in `FindAllOf` | yes | yes | **Primary** — spawn = present this tide |
| `bHidden` / `ForceVisible` | false / false | false / false | No discriminator |
| `GetActorEnableCollision` | true (world) | true | No discriminator for reveal |
| `PointLight` hidden / I=0 | true / 0 | true / 0 | No |
| `RevealGeo.bHiddenInGame` | **?** (nil/unreadable) | **false** | Weak post-reveal hint only |
| `IsVisible` / `GetItemVisibility` | — | — | **Hard-fault** — do not call |
| Detector `ArtifactActors` TArray | — | — | **Hard-fault** — do not read |

**Loot-map implication:** pin every non-owned `BPA_Artifact_C`. That marks unrevealed artifacts (desired). Distinguishing “detected yet” is optional and not required for pins.

Empty tide slots: if no artifact spawned, there is **no** actor (unlike stash dormant slots with `bHidden`). Cluster spawner/`ArtifactPoints` FindAllOf returned 0 in Buffer — class names wrong or not loaded; **not needed** once actors are the source of truth.

### UE4SS dead ends (artifacts)

- `GetItemVisibility` / `IsVisible` — nullptr hard-fault
- `ArtifactActors` TArray — index hard-fault (same class as OpenedIDs)
- `FindAllOf("PRClusterSpawner")` / patterns / points — 0 hits in Buffer near live artifacts

### Identification recipe (artifacts) — verified v8.0.2

```text
FindAllOf("BPA_Artifact_C")
EXCLUDE if:
  attach looks owned
  | HolderID Hand/Backpack/Holster/Pouch/… / Item.Artifact
PIN remaining (Custom_1) — includes pre-reveal
tag = Item.Artifact.*
```

Mission: `BP_Mission_Artifact_*` — none seen in Buffer sample; exclude by class name if they appear.

### Artifact follow-ups (mod design, not blockers)

- Optional: treat `RevealGeo` readable as “player has revealed” for UI only
- Cluster empty-slot enumeration (if ever needed for “possible but empty” pins)
- Confirm `Item.Artifact.*` covers Artifact_Valuable / Core / Shard variants

---



## 5. Collectibles (from the game files, 2026-12-31)

Read from the class dumps and from `pakchunk0` (class defaults and the actors placed in each `L_Zone_*_Items` level). All extend `BPA_BaseItem_C` directly, so the existing item search already returns them, and the class name alone decides the kind.

| Kind | Classes | `ItemTypeTag` | Placed in the zones |
| --- | --- | --- | --- |
| Lore: notes | `BP_PaperNote_C` | `Item.Special.PaperNote` | 96 (16 Buffer, 9 Castle, 14 Construct, 31 Factory, 26 Kolhoz) |
| Lore: tapes | `BP_Cassette_Conditional_C`, `_Random_C`, `_Story_C` | `Item.Special.Cassette.*` | 6 Conditional; no Random or Story is placed |
| Decorations: paintings | `BP_Painting_1_C` to `_8_C` | `Item.Special.Painting.Art1` to `Art8` | 7 (number 1 is at the base) |
| Decorations: Pecho toys | `BP_Pecho_Angry_C`, `_Loving_C`, `_Quiet_C` | `Item.Special.Valuables.Pecho.*` | 1 each: Castle, Kolhoz, Factory |
| Decorations: pure white objects | `BP_Teddy_C`, `BP_KatyaCamera_C`, `BP_KatyaFlashlight_C`, `BP_KatyaCup_C` | `Item.Special.KatyaItems.*` | 1 each: Construct, Castle, Factory, Kolhoz |

- Wall paintings that are only props are not items, so they can't match.
- Pecho toys carry a valuables tag, so up to 2.0.3 they got a green valuables pin.
- `BP_WhiteBox_C` is a metal case and isn't placed in any zone; it isn't one of the white objects.
- Picking up a note sets a story trigger (`OnGrip` in `BP_PaperNote`), which adds it to the journal. Whether the note itself stays in the zone afterwards has to be seen in game.

---

## Cross-cutting filters

| Filter | Purpose |
| --- | --- |
| Level / distance | Only mark loot for current `MapLevelTag` / reasonable range |
| Attachment | Exclude player hands, holsters, backpack, pouches |
| Container | Exclude items still inside unopened stash inventory |
| Validity | Skip pending-kill / pooled actors |

Map placement uses the verified contract in `map-markers.md` (create `Custom_1`, level-relative `UpdateMarker`, optional tint per category).

---

## Probe history

| Version | Focus | Outcome |
| --- | --- | --- |
| v4.0-loot-scan | Dump `BPA_Stash_C` | null `GetClass` crash |
| v4.1-loot-scan | Dump stashes | 21 Buffer stashes; Starter/Small/Large/Hidden tags |
| v4.2-stash-map | Color pins by `StashTypeTag` | Empty spawn still marked (false positive) |
| v4.3-stash-active | Filter `bHidden` + collision | **Verified** — real chests pinned; empty slots dormant |
| v5.x-map-thumbup | VR debug input | **D-pad up** = ThumbUp (L3 no); see `debug-input.md` |
| v6.0-guns | Dump/filter `BP_FirearmItem_C` | Ownedby/grip stale after throw — false EXCLUDE |
| v6.1-guns-attach | Exclude via attach parent only | Floor OK; **in-hand PM false LOOSE** (attach=nil) |
| v6.2 / 6.2.1 | + `GetIsObjectHeld` for live VRE grip | Hand/floor OK; chest DoubleBarrel false LOOSE |
| v6.3-guns-holder | Holder APIs for “chest” | Wrong model — holders ≠ chests |
| v6.4-guns-stash | 2m stash proximity | Too blunt — floor near chest false EXCLUDE |
| v6.5-guns-overlap | Overlap ACTIVE `BPA_Stash` / `StorageBody` | Works for in-chest vs floor |
| v6.6-stash-open | Lamp visibility / door | Failed — lamp stays visible (dims/red); always looked “closed” |
| v6.7-stash-opened-api | `IsStashOpened(FGameplayTag, …)` | **Hard-error** — UE4SS cannot Set tag struct |
| v6.8 / 6.8.1 | Read `OpenedIDs` TArray | Hard-error on `Num`/`[]` — abandoned |
| v6.9 / 6.9.1 | RecordStashOpen hook | **Game crash** |
| v6.9.2 | FireOnStashOpened still hooked | **Still crashes** on open |
| v6.9.3-door-only | Door + `InstanceId:ToString()`; no open hooks | **Verified** — closed hide / open reveal PM |
| v7.0-valuables | Slim script; scan `*Valuable*` BPs (skip Artifact_) | Tag=`Item.Special.Valuables.*`; hand false LOOSE; camera @194m |
| v7.1-valuables-holder | Exclude via `HolderID` Hand/Backpack/…; log world+bearing | **Verified** — both hands EXCLUDE; camera found behind furniture |
| v8.0-artifacts | Dump BPA_Artifact visibility + cluster spawners/points | Buffer: 0 clusters; crashed on detector `ArtifactActors` TArray |
| v8.0.1-artifacts | Skip `ArtifactActors` TArray (UE4SS unsafe like OpenedIDs) | Buffer hazard: 7 `BPA_Artifact_C`; crash on `GetItemVisibility` |
| v8.0.2-artifacts | Field-only visibility (no IsVisible/GetItemVisibility) | **Verified** — pre-reveal actors live; OWNED filters OK; reveal≠collision |

---

## Next step

All four loot categories have identification recipes. Optional: refine artifact reveal-state signal, or start final mod wiring / chest pin-clear-on-open.
