# Map pin appearance (size / shape / color)

**Scope:** handheld **local** map only (`BP_Map_CurrentLevel_C`).

Probe: JoeyTestMod **v10.5-missionstart-pins** — gallery done; loot uses locked shape recipe.

---

## Locked recipe (gallery outcome)

| Property | Choice |
| --- | --- |
| **Shape** | `EMapMarker.MissionStart` (10) — solid ring; far more readable than dashed `Custom_1` |
| **Size** | `UpdateMarker` ScaleMultiplier — **~0.4** default for now (smaller still OK; not final) |
| **Color** | Per-loot tint via `img:SetColorAndOpacity` |
| **Dropped** | `SetBrushSize` / `SetRenderScale` — inconclusive / unreliable |

Caveat: MissionStart is a mission widget. Watch for clash with real mission markers; fall back to `Custom_1` if needed.

---

## Paper axes (handheld, after UpdateMarker)

| RelativeLocation | On sheet |
| --- | --- |
| **+X** | up |
| **+Y** | right |

Horizontal row = fixed paper.X, increasing paper.Y left→right (Start … GateHub).

---

## Loot colors (unchanged)

| Loot | Color |
| --- | --- |
| Chest | warm orange |
| Gun | cyan |
| Valuable | gold |
| Artifact | green |

---

## Gallery history (closed)

- v10.2 direct RelLoc → shelves — never use  
- v10.3 columns (axes swapped in legend)  
- v10.4 true rows; MissionStart + ~0.6 Custom_1  
- v10.5 apply MissionStart @ 0.4 to loot pins  

F9 gallery still available for spot checks; Ctrl+F9 clears.
