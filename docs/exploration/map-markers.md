# Into the Radius — Map marker exploration notes

Exploration target: ITR **2.7** (original), UE4SS Lua mods.  
Probe mod: `g:\SteamLibrary\steamapps\common\IntoTheRadius\IntoTheRadius\Content\Paks\LuaMods\JoeyTestMod\Scripts\main.lua`  
Game: **Into the Radius 1** (UE4 / 2.7) — not IntoTheRadius2.  
Types dump: `Loot Map/types/` (hints only; not importable at runtime).

Last verified: **v3.0-create-probe** — create multiple independent `Custom_1` pins, place with level-relative `UpdateMarker`, and tint each pin’s `img` via `SetColorAndOpacity` (per-instance; Ctrl+F9 cycled only the latest).

Last verified: **v3.2/v3.3-parity-probe** — same pin on handheld current, handheld global region tile, and hub wall map (`Level.Zone.Buffer` → `Map_Buffer` on `L_Common` + `L_Hub`).

---

## Goal (mod)

Show colored dots on the **handheld** and **wall** maps for chests, guns, and valuables found in the world. No custom player-placed markers. Pins appear from a world scan and clear when looted or when the map resets. Dynamic quest/death markers already exist in-game as precedent.

---

## Key classes

| Class | Role |
| --- | --- |
| `BP_Map_Level_C` | Base map actor: create/update markers, remap, picture, level tag |
| `BP_Map_CurrentLevel_C` | Handheld “current level” map (subclass of `BP_Map_Level_C`) |
| `BP_Map_Global_C` | Hub wall overview; child `BP_Map_Level_C` per region (Kolhoz, Factory, …) |
| `BP_HandheldMap_C` | Physical handheld item; owns `mapCurrent` / `mapGlobal` child actors |
| `UWidgetComponent` | Each map pin is a widget component parented to the map actor |
| `WBP_PointMarker_*_C` | UMG widgets drawn by those components |

Useful `BP_Map_Level_C` API (from types dump):

- `CreateMarker(Marker: EMapMarker, WidgetComponent)` — `WidgetComponent` is a **UE4SS out-param**
- `UpdateMarker(markerWidget, MarkerType, Location, ScaleMultiplier)`
- `Remap Location(relativeRealLocation, relativeMapLocation)` — not yet successfully called from Lua
- Fields: `levelCenterLocation`, `MapScale`, `MarkerDeath`, `MarkerPlayerPosition`, `MarkerCamp`, `MarkersObjectives`, `MarkersGates`, …

`EMapMarker` (from `IntoTheRadius_enums.lua`):

| Name | Value |
| --- | --- |
| None | 0 |
| MissionStart | 10 |
| MissionPrimary | 11 |
| MissionSecondary | 12 |
| MissionHint | 13 |
| LastDeath | 20 |
| LastCamp | 21 |
| Custom_1 | 30 |
| PlayerPosition | 40 |
| GatePosition | 41 |
| GateShortcut | 42 |
| GateHub | 43 |

---

## Working create + place + tint contract (verified)

```lua
local out = {}
map:CreateMarker(30 --[[Custom_1]], out)
local widget = out.WidgetComponent

local relative = {
    X = world.X - map.levelCenterLocation.X,
    Y = world.Y - map.levelCenterLocation.Y,
    Z = world.Z - map.levelCenterLocation.Z,
}
map:UpdateMarker(widget, 30, relative, 1.0)

local userWidget = widget:GetUserWidgetObject() -- WBP_PointMarker_Custom_1_C
userWidget.img:SetColorAndOpacity({ R = 1, G = 0, B = 1, A = 1 })
```

### Details

1. Operate on a live `BP_Map_CurrentLevel_C` (equip/open handheld map so it exists under `L_Common`).
2. `CreateMarker(EMapMarker, {})` — second arg **must** be an empty Lua table (UE4SS out-param). Read `out.WidgetComponent`.
3. Each successful `CreateMarker(Custom_1)` adds a new `WidgetComponent` (e.g. `NODE_AddWidgetComponent-31`, then `-31_0`) and a `WBP_PointMarker_Custom_1_C` with an `img` `UImage`.
4. Pass **level-relative** location into `UpdateMarker`: `world - map.levelCenterLocation`, **not** absolute world XYZ.
5. Appearance: `Custom_1` is a **dashed ring** roughly player-marker sized (fine as a loot “dot” stand-in).
6. Tint is **per widget instance** via `img:SetColorAndOpacity(FLinearColor table)` — changing the latest pin does not affect earlier ones.
7. Earlier verification also parked `MarkerDeath` on `MarkerPlayerPosition` with deltas ~0.00–0.01 map units.

### Evidence

Player world ≈ `(150681, 133145, 287)`, `levelCenter` ≈ `(126380, 127648, -200)`  
→ level-relative ≈ `(24302, 5497, 487)`  
→ map `RelativeLocation` ≈ `(-36.84, -8.33)` matching the live player pin.

Game-driven `UpdateMarker` hooks (setup/gates/death) also pass **level-relative** locations (e.g. death `(-20106, -14313, 1724)`), which remaps to the visible death pin around `(30.5, 21.7)`.

### What does *not* work

| Attempt | Result |
| --- | --- |
| `UpdateMarker(..., absoluteWorld, ...)` | “Succeeds” but places pin far off-paper (~`-228, -202`) |
| Assuming `CreateMarker` takes an existing widget as 2nd arg | UE4SS: out-param must be a Lua `{}` table |
| `CreateMarker(type)` with one arg | UE4SS: expected 2 parameters |
| `CreateMarker(type, {})` on a wall child map early on | Call ok, out `WidgetComponent` null / unusable (retry on wall maps still needed) |
| `CreateMarker` on `BP_Map_CurrentLevel_C` with `{}` | **Works** — `out.WidgetComponent` is valid |
| Calling `:get()` on null out-param wrappers | UE4SS Error even inside `pcall` |
| Reading `.Z` on `MapSizeMin` / `MapSizeMax` (`FVector2D`) | UE4SS hard Error even inside `pcall`; can abort the rest of a probe |

---

## Visibility / lifetime behavior

- `MarkerDeath` can be `bHiddenInGame=true` until the game has a death to show; use `SetHiddenInGame(false, true)` (**two** args: hidden, propagate).
- `MarkerPlayerPosition` is refreshed every tick by map logic — nudges flicker then snap back.
- Moving `MarkerDeath` sticks until map reopen / setup restores it from save data.
- Wall/global child maps (`Map_Kolhoz1`, etc.) often lack the same initialized named widgets as the current-level handheld map; prefer `BP_Map_CurrentLevel_C` for probes.

---

## UE4SS pitfalls learned

1. **Hook params** are `RemoteUnrealParam` — unwrap with `:get()`, but never `:get()` a null UObject out-param (logs Error).
2. **Out-params**: pass `{}`; read `out.ParamName` afterward. `CreateMarker`’s second arg is out `WidgetComponent`.
3. **`pcall` does not silence** many UE4SS C++ `Error:` prints; still use it to keep Lua flowing.
4. **`FVector2D`**: never touch `.Z`.
5. Prefer known `FVector` sources (`K2_GetActorLocation`, `RelativeLocation`, `levelCenterLocation`).
6. Hot reload: restart the game (or fully reload Lua) after script edits; look for the version banner in the console.

---

## Marker widgets & customization leads

Widget assets (each typically has an `img` `UImage` where present):

| Widget | Notes |
| --- | --- |
| `WBP_PointMarker_Custom_1` | Tied to `EMapMarker.Custom_1` (30); has `img` |
| `WBP_PointMarker_Death` / `Camp` / `Position` / gates | Icon-style; `img` |
| `WBP_PointMarker_Primary` / `Secondary` / `Hint` | Extend mission marker; `SetText`, `SetCompleted` (completion recolors — precedent) |
| `WBP_PointMarker_GatePosition` | **`Setup(Text, IconAngle, IconColor)`** — explicit color API |

UMG tinting APIs available in types:

- `UImage:SetColorAndOpacity(FLinearColor)`
- `UImage:SetBrushTintColor(TintColor)`
- `UUserWidget:SetColorAndOpacity(...)`
- `UWidgetComponent:GetUserWidgetObject()` / `SetWidget(Widget)`

**Customization paths:**

1. **Verified:** `CreateMarker(Custom_1)` → `GetUserWidgetObject()` → `img:SetColorAndOpacity` for chest/gun/valuable colors (same dashed-ring shape).
2. Still open: different `EMapMarker` types for distinct shapes; mission `SetCompleted`; gate `Setup(..., IconColor)`; custom brush/texture swap on `img`.
3. Manual `UWidgetComponent` spawn is likely unnecessary now that `CreateMarker` works on the current-level map.

---

## Open questions

1. Wall maps: does `CreateMarker` + level-relative `UpdateMarker` work on each `BP_Map_Level_C` under `BP_Map_Global_C` / hub wall?
2. Shape variety: are other `EMapMarker` types worth using, or is tinted `Custom_1` enough for v1?
3. Loot discovery: which actor/item classes to `FindAllOf` / listen for, and how to detect looted/removed.
4. Clear policy on tide / map reset / level change / map reopen (do created widgets persist?).
5. Scale: `UpdateMarker` scale multiplier / `markersScale` for smaller dots.

---

## Probe history (JoeyTestMod)

| Version | Outcome |
| --- | --- |
| early | Widget dump spam; hook null `:get()` errors |
| v2.2–2.4 | Confirmed 2-arg `CreateMarker`; empty out on some maps; TArray bounds issues |
| v2.5 | `UpdateMarker` “ok” with absolute world — no visible move (off-paper + wrong space) |
| v2.6–2.7 | Proved transforms write; `bHiddenInGame`; player pin tick-reset |
| v2.8 | Hook showed game passes level-relative `Location`; Vector2D `.Z` abort |
| v2.9 | Same Vector2D abort before update |
| **v2.10** | **Success:** level-relative `UpdateMarker` on `MarkerDeath` matches player pin |
| **v3.0** | **Success:** `CreateMarker(Custom_1, {})` → place + `img:SetColorAndOpacity`; multiple independent pins |

---

## Minimal Lua pattern (verified)

```lua
local maps = FindAllOf("BP_Map_CurrentLevel_C")
for _, map in pairs(maps) do
    local world = pawn:K2_GetActorLocation()
    local c = map.levelCenterLocation
    local relative = {
        X = world.X - c.X,
        Y = world.Y - c.Y,
        Z = world.Z - c.Z,
    }

    local out = {}
    map:CreateMarker(30, out) -- Custom_1
    local widget = out.WidgetComponent
    map:UpdateMarker(widget, 30, relative, 1.0)

    local img = widget:GetUserWidgetObject().img
    img:SetColorAndOpacity({ R = 1, G = 0, B = 1, A = 1 })
end
```

## Multi-map parity (verified v3.2 / keybinds v3.3)

### Surfaces

| Surface | Actors | Status |
| --- | --- | --- |
| Handheld **region** map | `BP_Map_CurrentLevel_C` | Verified |
| Handheld **global** tab | `BP_Map_Level_C` region children on `L_Common` (e.g. `Map_Buffer`) | Verified |
| **Wall** map at base | Same region children also under `L_Hub` | Verified |

Each map actor has its own `levelCenterLocation` and `MapLevelTag`. Use **that actor’s** center for `UpdateMarker`. Match pins to maps by `MapLevelTag` (`kind=current` always accepted).

### Controls (v3.3)

| Key | Action |
| --- | --- |
| **F9** | Add magenta pin at player, save `pins.txt`, apply to compatible maps |
| **F7** | Reapply all stored pins to maps present now |
| **Ctrl+F7** | List pins + map instances |

Avoid **F10** — UE4SS uses it for the developer console.

Persistence: `LuaMods/JoeyTestMod/pins.txt`.

### Parity findings

1. Region children exist on `L_Common` in the field; at base, additional copies appear under `L_Hub` (wall). Reapply after travel.
2. **`PRGameData.CurrentLevelTag` often reads as `None`** — prefer `BP_Map_CurrentLevel_C.MapLevelTag`.
3. **Actor names ≠ tags** (e.g. `Map_Kolhoz1` → `Level.Zone.Castle`). Trust `MapLevelTag` only.
4. Same world pin + matching tag → same map-local `rel` on current / `L_Common` Buffer / `L_Hub` Buffer (e.g. `-32.36, -1.48`).
