# LootMap Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship the v1 LootMap UE4SS Lua mod per `docs/design.md`: zone local-map loot pins with thumb visibility, config, and runtime persistence.

**Architecture:** Thin `main.lua` orchestrates modules under `src/scripts/`. Config (`src/config.lua`) and runtime (`runtime.lua` written beside the deployed mod) stay separate. Loot scan, pin placement, visibility FSM, and map hooks are isolated modules. No gallery/debug F-keys.

**Tech Stack:** Lua 5.4 via UE4SS 3.0.1, Into the Radius 1 (2.7), Sumneko annotations, PowerShell deploy.

## Global Constraints

- UE4SS **3.0.1** only — no TArray walks / TMap:ForEach / unsafe GetItemVisibility  
- Handheld **local** map only (`BP_Map_CurrentLevel_C`); no wall/global off-level pins  
- **No hub** loot pins  
- Markers: `MissionStart` + `UpdateMarker` + compensated tint; never direct RelLoc for placement  
- Deployed mod name: **`LootMap`**  
- VR-snappy: short delayed resync (~80ms), debounce thumb inputs  

## File map

| File | Responsibility |
| --- | --- |
| `src/config.lua` | Player-editable defaults (shipped beside mod) |
| `src/scripts/main.lua` | Boot: load stores, install hooks |
| `src/scripts/util.lua` | UObject/tag/vector helpers |
| `src/scripts/paths.lua` | Resolve `LuaMods/LootMap` for io |
| `src/scripts/config_store.lua` | Load/merge config |
| `src/scripts/runtime_store.lua` | Load/save visibility runtime |
| `src/scripts/colors.lua` | RGB→linear + MissionStart compensation |
| `src/scripts/visibility.lua` | Thumb FSM (all / single / hidden) |
| `src/scripts/loot.lua` | Collect chest/gun/valuable/artifact pins |
| `src/scripts/pins.lua` | Create/clear/place on current map |
| `src/scripts/map_service.lua` | Current map, hub detect, resync scheduling |
| `src/scripts/hooks.lua` | LoadMap/Inspect/OnMapEvent/Thumb* |

---

### Task 1: Config + path/runtime stores

- [ ] Add `src/config.lua` with design defaults  
- [ ] Implement `paths`, `config_store`, `runtime_store`  
- [ ] Deploy copies `config.lua`; runtime written only in game tree  

### Task 2: Colors, visibility, util

- [ ] Port safe helpers from JoeyTestMod into `util.lua`  
- [ ] `colors.lua` with divide-by-intrinsic compensation + one-shot probe  
- [ ] `visibility.lua` cycle order chests→guns→valuables→artifacts  

### Task 3: Loot + pins

- [ ] `loot.lua` recipes from exploration (opened chest skips chest pin; contents OK)  
- [ ] `pins.lua` MissionStart @ scale, compensated tint  

### Task 4: Map service + hooks + main

- [ ] Hub skip via MapLevelTag / world name containing Hub  
- [ ] Hooks + thumb controls persist runtime then resync  
- [ ] `main.lua` wires everything; deploy and smoke-test load  

### Task 5: Docs touch-up

- [ ] Mark design status implemented-in-progress; note config/runtime filenames in design §8  
