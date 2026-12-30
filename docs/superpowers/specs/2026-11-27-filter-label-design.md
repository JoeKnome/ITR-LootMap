# Filter label on local map — Design

Status: **approved**  
Scope: Into the Radius 1 (2.7), UE4SS Lua mod **LootMap** — paper-surface filter category label on `BP_Map_CurrentLevel_C`.  
Related: `docs/design.md`, pin paper axes in `docs/exploration/pin-appearance.md`.

---

## 1. Goal

While the handheld **local** map is open, show a dark-gray text label on the **paper map surface** (same world/widget space as pins) reading:

`LootMap: <Category>`

so the player can see the active visibility filter without relying on pin presence alone.

---

## 2. Display rules

| Visibility state | Label text |
| --- | --- |
| Shown + `all` | `LootMap: All` |
| Shown + `chests` | `LootMap: Chests` |
| Shown + `guns` | `LootMap: Guns` |
| Shown + `valuables` | `LootMap: Valuables` |
| Shown + `artifacts` | `LootMap: Artifacts` |
| Hidden (`shown == false`) | `LootMap: Hidden` |

- Category names are **title case** (not raw config keys).
- Label appears on **hub and zone** local maps (hub still skips loot pins).
- Label is hidden/cleared when the local map is closed or no valid `BP_Map_CurrentLevel_C` exists.
- Text updates on every filter change and on map open / local-tab resync so it always matches runtime visibility state.

---

## 3. Approach

**Construct a bare UMG text tree on a map `UWidgetComponent`** (not a stock `CreateMarker` / mission widget).

Rationale: cleaner look than hijacking `SetText` markers; establishes a reusable path for future paper-map UI.

Rejected alternatives:

- Stock text-capable markers (`Primary` / `Hint` / `Gate`) — workable but icon/chrome noise.
- Screen/HUD `AddToViewport` overlay — not on the paper surface.

---

## 4. Architecture

New module: `src/scripts/filter_label.lua`.

### Responsibilities

1. Ensure one `UWidgetComponent` parented to the current-level map actor (create once via `StaticConstructObject`, reuse across resyncs while valid).
2. Build a minimal UMG subtree: outer user widget / canvas panel + `UTextBlock` (`StaticConstructObject` + `FText` for `SetText`).
3. Position the component in **paper-local** space using config `filterLabel.x` / `y` (same RelativeLocation sense as pins — **not** world loot coordinates).
4. Apply text color from config RGB (8-bit → Unreal color as used elsewhere in the mod).
5. Sync string from `{ shown, category }`; hide when map unavailable.

### Integration

- `MapService.resync` always calls `FilterLabel.sync(config, state)` (including hub path after pin skip).
- Pin clear / map-close paths call `FilterLabel.hide()` (or sync that detects missing map).
- Thumb cycle already schedules thumb resync → label updates with pins; no separate thumb hook required if resync always syncs the label.
- Soft failure: all construct/set calls in `pcall`; on failure `Log.debug` and leave pins unaffected; recreate component next sync if stale/invalid.

### Paper axes (from exploration)

| RelativeLocation | On sheet |
| --- | --- |
| **+X** | up |
| **+Y** | right |

Bottom-right defaults use **negative X** and **positive Y** (provisional until tuned in-game).

---

## 5. Config

Player-editable object in `config.lua` (merged via `config_store` hard defaults):

```lua
filterLabel = {
    x = -45,  -- paper-local; provisional bottom-right
    y = 40,
    color = { R = 64, G = 64, B = 64 }, -- dark gray
},
```

| Key | Meaning | Default |
| --- | --- | --- |
| `x` | Paper-local X (+X = up) | `-45` (provisional) |
| `y` | Paper-local Y (+Y = right) | `40` (provisional) |
| `color` | 8-bit RGB for text | `{ R = 64, G = 64, B = 64 }` |

If `filterLabel` is omitted or partial, hard defaults fill gaps. Thumb/runtime files never write this object.

---

## 6. Module / docs impact

| Area | Change |
| --- | --- |
| `src/config.lua` | Add `filterLabel` with defaults above |
| `src/scripts/config_store.lua` | Merge `filterLabel` in hard defaults + load |
| `src/scripts/filter_label.lua` | **New** — construct / position / text / hide |
| `src/scripts/map_service.lua` | Call sync/hide alongside pin resync |
| `src/scripts/version.lua` | Semver bump on ship |
| `docs/design.md` | Short section for filter label + config keys |
| EmmyLua | Full `---@param` / `---@return` on every function (project rule) |

Logging remains gated by `config.debugLogs` except the always-on load line.

---

## 7. Acceptance

1. Open local map in a zone → dark gray `LootMap: All` (or restored category) near bottom-right of the paper.
2. D-pad cycle → label text updates with each filter step.
3. Hidden step → `LootMap: Hidden`.
4. Hub local map → label visible; no loot pins.
5. Close map → label not visible.
6. Edit `filterLabel.x` / `y` / `color` in config → after deploy/reload, position/color change.
7. If UMG construction fails on this UE4SS build → pins still work; debug log explains the miss.

---

## 8. Open implementation notes (not blockers)

- Exact `StaticConstructObject` outer/class discovery for `UWidgetComponent` / `UTextBlock` / canvas may need a short in-game probe; keep retries soft.
- Provisional `x`/`y` defaults may need one tuning pass after first visible label.
- Draw size / font size: use engine defaults first; only add config knobs if unreadable in VR.
