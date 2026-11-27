# Debug input while in VR (Steam Frame)

**Problem:** Probe commands currently use UE4SS `RegisterKeyBind` (keyboard F-keys). In Steam Frame VR, eyes covered / map in hand, keyboard is awkward.

**Goal:** One reliable, eyes-free way to fire JoeyTestMod debug actions (scan loot, place pins, clear, etc.) without leaving VR.

Related progress docs: `map-markers.md`, `loot-identification.md`.

---

## Constraint (hard)

UE4SS `RegisterKeyBind` only binds **Microsoft virtual-key codes** (`Key.F9`, `Key.A`, …). There are **no VR controller / gamepad entries** in the `Key` table.

Docs: https://docs.ue4ss.com/lua-api/global-functions/registerkeybind.html  
Key list: https://docs.ue4ss.com/lua-api/table-definitions/key.html  

So “press controller X → Lua” must be one of:

1. **OS/Steam remaps controller → keyboard key** (still uses `RegisterKeyBind`), or  
2. **Hook an in-game VR action** (`RegisterHook` on a UFunction the controllers already call), or  
3. **Console command** (`RegisterConsoleCommandHandler`) — still needs a way to type/`exec` unless bound externally.

---

## Options (ranked for this project)

### A. Steam Input: map a controller button → `F9` (recommended first try)

**How:** In SteamVR / Steam Input for Into the Radius (or global), bind an unused controller button (e.g. left A, right B, or a chord you don’t use) to **Keyboard F9**.

**Pros**

- Zero Lua change; existing JoeyTestMod F9 keeps working.
- Works while holding the map.
- Fast to validate on Steam Frame.

**Cons**

- Per-machine Steam config; document the binding for yourself.
- Must pick a button that doesn’t fight ITR’s default SteamVR bindings (grip/trigger/thumbstick).

**Test:** Bind left-controller **A** (or least-used face button) → Keyboard `F9`. In-game, hold map, press that button → UE4SS console should show `[JoeyTestMod] === F9 ...`.

Also remappable: `Ctrl+F9` is harder via Steam; for clear-pins either use a second key (`F8`) or a double-tap / mode cycle in Lua later.

---

### B. Hook handheld-map VR gestures (best in-mod long-term)

`BP_HandheldMap_C` already exposes controller-driven item APIs (types dump):

| Function | Likely controller meaning |
| --- | --- |
| `ThumbUp()` | Thumbstick click / “up” |
| `ThumbLeft()` / `ThumbRight()` | Stick left/right |
| `Use()` | Use / primary interact on item |
| `GameplayTrigger()` | Gameplay trigger |
| `PrimaryTrigger(AxisValue)` / `SecondaryTrigger(AxisValue)` | Index / secondary triggers |
| `OnGrip` / `OnGripRelease` | Grab map |

**Approach:** `RegisterHook` on e.g.  
`/Game/.../BP_HandheldMap.BP_HandheldMap_C:ThumbUp`  
→ call the same debug action as F9, with debounce (gestures can repeat).

**Pros:** Native VR; no Steam remapping; only fires when interacting with the map (natural for “refresh loot pins while looking at map”).

**Cons:** Need to discover which gesture is unused / safe (don’t steal page-turn / light / tab). Requires a short probe that **logs** which map functions fire when you press each Steam Frame button while holding the map.

**Probe plan (`v5.0-input-probe`):**

1. Hook `ThumbUp`, `ThumbLeft`, `ThumbRight`, `Use`, `GameplayTrigger`, `PrimaryTrigger`, `SecondaryTrigger` on `BP_HandheldMap_C`.
2. Print `[JoeyTestMod] map input: <name>` (rate-limit Primary/Secondary axis).
3. User holds map, presses each controller control once; note which log lines appear.
4. Pick the least conflicting gesture → bind loot scan to it; keep F9 as desktop fallback.

---

### C. Hook player-wide controller events

`BP_PRPlayerController_C`: `TriggerLeft` / `TriggerRight`.  
Character has many `Trigger_*` overlap volumes (map holster, etc.) — less ideal for “debug button”.

Prefer **B** (map-scoped) over global triggers to avoid combat/grip conflicts.

---

### D. Console command + SteamVR keyboard / desktop

`RegisterConsoleCommandHandler("lootscan", ...)` then run via UE4SS console or an `exec` bind.

Worse for eyes-covered VR unless SteamVR desktop view is open. Keep as optional, not primary.

---

### E. Mouse buttons via `Key.LEFT_MOUSE_BUTTON` / `XBUTTON_*`

Only useful if Steam Input can emit mouse buttons from the Frame controllers. Possible but less standard than keyboard F9 remap.

---

## Recommendation (updated)

1. **Option A failed:** Steam Input controller→keyboard produced **no in-game response** on Steam Frame. Do not rely on it.
2. **Chosen intent:** **L3** (left stick click) **while the map is in hand** → same action as F9.
3. **Implementation:** Hook `BP_HandheldMap_C:ThumbUp` (VRE stick-click on the **gripping** hand). Debounce; keep F9/Ctrl+F9 as desktop fallbacks.
4. **Caveat:** `ThumbUp` only fires for the controller that is **holding the map**. True left-controller L3 therefore requires the map in the **left** hand (unless we later find a player-wide L3 hook).

Avoid **F10** (UE4SS console). Prefer **F7/F8/F9** family for keyboard fallbacks.

Probe path (ITR1):  
`g:\SteamLibrary\steamapps\common\IntoTheRadius\IntoTheRadius\Content\Paks\LuaMods\JoeyTestMod\Scripts\main.lua`

---

## Proposed command surface

| Action | Keyboard fallback | VR |
| --- | --- | --- |
| Run current loot/debug scan | `F9` | Map grip hand stick-click (`ThumbUp`) — user prefers L3 |
| Clear debug pins | `Ctrl+F9` | TBD (second gesture / F8) |
| Inspect / dump only | `Ctrl+F7` (legacy) | Optional |

---

## Status

| Item | State |
| --- | --- |
| Keyboard-only limitation documented | Done |
| Steam Input → F9 | **Failed** (no response) |
| Map `ThumbUp` hook | **Working (v5.2)** |
| Chosen VR binding | **D-pad up** on map-holding (left) hand → `ThumbUp` → scan |
| L3 (stick click) | Does **not** fire `ThumbUp` on Steam Frame / ITR |
| Fallback | F9 / Ctrl+F9 still work on keyboard |

### v5.0 failure

```
Tried to register a hook ... no UFunction with the specified name was found.
Function Name: /Game/ITR/BPs/Items/Equipment/HandheldMap/BP_HandheldMap.BP_HandheldMap_C:ThumbUp
```

`RegisterHook` requires the UFunction already in memory. Hardcoded child path was wrong and/or `ThumbUp` lives on parent `BPA_BaseItem` until discovered.

### v5.1 failure

At mod load, discovery called `:get()` on userdata; UE4SS logs `UObject instance is nullptr` even inside `pcall`.

### v5.2 approach

1. **Defer** all FindAllOf / RegisterHook until after load (delay retries + F9).
2. Never `:get()` on FindAllOf actors — only unwrap true hook params (`get`+`set`).
3. `StaticFindObject` before `RegisterHook`; try map class then `BPA_BaseItem:ThumbUp` with HandheldMap filter.

**Verified (user, Steam Frame):** With map in **left** hand, **D-pad up** fires the hooked `ThumbUp` scan. L3 does not. Acceptable for exploration; no further input work needed.

### LootMap follow-up (2026-11-27)

Raw hooks while pressing D-pad up/right/down/left (either hand): **every** press logged `ThumbLeft` then `ThumbUp` on `BP_HandheldMap_C`. `ThumbRight` never appeared; `ThumbDown` does not exist on BaseItem/HandheldMap. Distinct D-pad directions are **not** available to Lua on this stack — LootMap uses one coalesced thumb gesture to cycle filters.

---

## Context continuity

Game is **IntoTheRadius** (1), not ITR2. Chests solved in `loot-identification.md`. Markers in `map-markers.md`. VR debug input **done** (D-pad up). Next: **loose guns**.
