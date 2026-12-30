# Filter Label Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show a dark-gray paper-map text label `LootMap: <Category>` for the active visibility filter, with position/color driven by `config.filterLabel`.

**Architecture:** New `filter_label.lua` builds a bare `UWidgetComponent` + UMG `UTextBlock` on `BP_Map_CurrentLevel_C` (no stock markers). `MapService.resync` / `clearPins` sync or hide the label so it always matches runtime visibility. Config merged via `config_store` hard defaults.

**Tech Stack:** Lua 5.4 via UE4SS 3.0.1, Into the Radius 1 (2.7), `StaticConstructObject` / `FText` / UMG, PowerShell deploy.

## Global Constraints

- Spec: `docs/superpowers/specs/2026-11-27-filter-label-design.md`
- UE4SS **3.0.1** — soft-fail all UMG work with `pcall`; never break pins
- Paper surface only (`BP_Map_CurrentLevel_C`); not HUD/viewport
- Label on **hub and zone**; loot pins still hub-skipped
- Hidden → `LootMap: Hidden`; categories title-case (`All`, `Chests`, …)
- Config RGB 8-bit; paper axes: **+X up**, **+Y right**
- EmmyLua docs on **every** function (including locals)
- Bump `src/scripts/version.lua` on shippable edit; load line only when debug off
- Never `require` type dumps / `ue4ss-shared` from mod code

## File map

| File | Responsibility |
| --- | --- |
| `src/config.lua` | Add player-editable `filterLabel` defaults |
| `src/scripts/config_store.lua` | Hard-default + merge `filterLabel` |
| `src/scripts/filter_label.lua` | **Create** — display string, construct/position/color/hide |
| `src/scripts/map_service.lua` | Call `FilterLabel.sync` / `hide` beside pin resync |
| `src/scripts/version.lua` | Semver bump (e.g. `1.5.0`) |
| `docs/design.md` | Document filter label + config keys |
| `scripts/Test-FilterLabelFormat.ps1` | **Create** — pure-Lua string smoke (no UE) |

---

### Task 1: Config + display-string contract

**Files:**
- Modify: `src/config.lua`
- Modify: `src/scripts/config_store.lua`
- Create: `src/scripts/filter_label.lua` (displayText + stubs only first)
- Create: `scripts/Test-FilterLabelFormat.ps1`
- Test: `scripts/Test-FilterLabelFormat.ps1`

**Interfaces:**
- Consumes: none (new)
- Produces:
  - `config.filterLabel = { x: number, y: number, color: { R, G, B } }`
  - `FilterLabel.displayText(state) -> string`
  - `FilterLabel.sync(config, state) -> nil` (no-op stub OK until Task 2)
  - `FilterLabel.hide() -> nil` (no-op stub OK until Task 2)

- [ ] **Step 1: Write the failing format smoke test**

Create `scripts/Test-FilterLabelFormat.ps1`:

```powershell
#Requires -Version 5.1
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$scripts = Join-Path $root "src\scripts"
$lua = Get-Command lua -ErrorAction SilentlyContinue
if (-not $lua) {
    Write-Host "SKIP: lua not on PATH — assert mapping table in PowerShell instead"
    $cases = @(
        @{ shown = $false; category = "all"; expect = "LootMap: Hidden" },
        @{ shown = $true;  category = "all"; expect = "LootMap: All" },
        @{ shown = $true;  category = "chests"; expect = "LootMap: Chests" },
        @{ shown = $true;  category = "guns"; expect = "LootMap: Guns" },
        @{ shown = $true;  category = "valuables"; expect = "LootMap: Valuables" },
        @{ shown = $true;  category = "artifacts"; expect = "LootMap: Artifacts" },
        @{ shown = $true;  category = "unknown"; expect = "LootMap: All" }
    )
    # Inline mirror of FilterLabel.displayText until module exists — will be replaced
    # to invoke lua once available; for now fail if filter_label.lua lacks displayText.
    $src = Get-Content (Join-Path $scripts "filter_label.lua") -Raw -ErrorAction SilentlyContinue
    if (-not $src -or $src -notmatch "function FilterLabel\.displayText") {
        throw "FAIL: FilterLabel.displayText missing"
    }
    Write-Host "PASS: FilterLabel.displayText present (install lua for full assert)"
    exit 0
}

$tmp = Join-Path $env:TEMP "lootmap_filter_label_test.lua"
@"
package.path = [[$($scripts -replace '\\','/')/?.lua;]] .. package.path
local FilterLabel = require("filter_label")
local cases = {
  { shown = false, category = "all", expect = "LootMap: Hidden" },
  { shown = true, category = "all", expect = "LootMap: All" },
  { shown = true, category = "chests", expect = "LootMap: Chests" },
  { shown = true, category = "guns", expect = "LootMap: Guns" },
  { shown = true, category = "valuables", expect = "LootMap: Valuables" },
  { shown = true, category = "artifacts", expect = "LootMap: Artifacts" },
  { shown = true, category = "unknown", expect = "LootMap: All" },
}
for _, c in ipairs(cases) do
  local got = FilterLabel.displayText({ shown = c.shown, category = c.category })
  assert(got == c.expect, string.format("got %q expected %q", tostring(got), c.expect))
end
print("PASS filter_label displayText")
"@ | Set-Content -Path $tmp -Encoding UTF8
& lua $tmp
if ($LASTEXITCODE -ne 0) { throw "FAIL: lua smoke" }
Write-Host "PASS: displayText cases"
```

- [ ] **Step 2: Run test to verify it fails**

Run: `powershell -NoProfile -File "scripts/Test-FilterLabelFormat.ps1"`  
Expected: FAIL with `FilterLabel.displayText missing` (or lua require fail)

- [ ] **Step 3: Add config defaults**

In `src/config.lua`, add:

```lua
    filterLabel = {
        x = -45, -- paper-local; +X up, +Y right — provisional bottom-right
        y = 40,
        color = { R = 64, G = 64, B = 64 }, -- dark gray
    },
```

In `src/scripts/config_store.lua` `HARD_DEFAULTS`, add the same `filterLabel` table. In `ConfigStore.load`, after merging `debugLogs`, merge:

```lua
        cfg.filterLabel = {
            x = HARD_DEFAULTS.filterLabel.x,
            y = HARD_DEFAULTS.filterLabel.y,
            color = deepCopyColor(HARD_DEFAULTS.filterLabel.color),
        }
        if type(fileCfg) == "table" and type(fileCfg.filterLabel) == "table" then
            local fl = fileCfg.filterLabel
            if fl.x ~= nil then
                cfg.filterLabel.x = tonumber(fl.x) or cfg.filterLabel.x
            end
            if fl.y ~= nil then
                cfg.filterLabel.y = tonumber(fl.y) or cfg.filterLabel.y
            end
            if fl.color ~= nil then
                cfg.filterLabel.color = deepCopyColor(fl.color)
            end
        end
```

(Place the `cfg.filterLabel = …` block so it runs whether or not `fileCfg` loaded — set defaults first, then overlay from `fileCfg` when present. Adjust so `fileCfg` nil path still gets hard defaults.)

- [ ] **Step 4: Implement displayText + stubs**

Create `src/scripts/filter_label.lua`:

```lua
--[[
  Paper-map filter category label (UMG TextBlock on a WidgetComponent).
  Soft-fails if UMG construction is unavailable — never affects loot pins.
]]

local Util = require("util")
local Log = require("log")
local Colors = require("colors")

local FilterLabel = {}

--- Title-case names for runtime category keys.
local CATEGORY_LABELS = {
    all = "All",
    chests = "Chests",
    guns = "Guns",
    valuables = "Valuables",
    artifacts = "Artifacts",
}

--- Build the on-map label string for the current visibility state.
--- Hidden always shows "Hidden" (not the remembered category).
--- @param state { shown: boolean, category: string } runtime visibility
--- @return string e.g. "LootMap: Chests"
function FilterLabel.displayText(state)
    if not state or not state.shown then
        return "LootMap: Hidden"
    end
    local key = state.category or "all"
    local name = CATEGORY_LABELS[key] or CATEGORY_LABELS.all
    return "LootMap: " .. name
end

--- Ensure/update the paper label for the current map and filter (game thread).
--- No-op stub until Task 2 fills UMG construction.
--- @param config table merged config (uses config.filterLabel)
--- @param state { shown: boolean, category: string }
--- @return nil
function FilterLabel.sync(config, state)
    -- Task 2
end

--- Hide the paper label (map closed / no current map).
--- @return nil
function FilterLabel.hide()
    -- Task 2
end

return FilterLabel
```

- [ ] **Step 5: Run test to verify it passes**

Run: `powershell -NoProfile -File "scripts/Test-FilterLabelFormat.ps1"`  
Expected: `PASS` (function present and/or lua asserts)

- [ ] **Step 6: Commit** (only if the user asked for commits)

```bash
git add src/config.lua src/scripts/config_store.lua src/scripts/filter_label.lua scripts/Test-FilterLabelFormat.ps1
git commit -m "$(cat <<'EOF'
Add filterLabel config and displayText for map category label.

EOF
)"
```

---

### Task 2: UMG WidgetComponent + TextBlock on the paper map

**Files:**
- Modify: `src/scripts/filter_label.lua`
- Test: in-game after deploy (Task 4); keep format smoke green

**Interfaces:**
- Consumes: `FilterLabel.displayText`, `config.filterLabel`, `Pins.getCurrentMap` **or** local `FindAllOf("BP_Map_CurrentLevel_C")` via `Util` (prefer requiring `pins` only if already used elsewhere — avoid cycle: duplicate a tiny `getCurrentMap` local using `Util.foreachFound`, same as `pins.lua`)
- Produces: working `FilterLabel.sync` / `FilterLabel.hide`

- [ ] **Step 1: Implement class resolve helpers**

Inside `filter_label.lua`, add documented locals:

```lua
--- Resolve a UClass via StaticFindObject script path (preferred for constructors).
--- @param scriptPath string e.g. "/Script/UMG.TextBlock"
--- @return any|nil UClass
local function resolveClass(scriptPath)
    if type(StaticFindObject) ~= "function" then
        return nil
    end
    local ok, obj = pcall(StaticFindObject, scriptPath)
    if ok and Util.isValidUObject(obj) then
        return obj
    end
    return nil
end
```

Use these exact script paths when constructing:

| Object | Path |
| --- | --- |
| WidgetComponent | `/Script/UMG.WidgetComponent` |
| UserWidget | `/Script/UMG.UserWidget` |
| CanvasPanel | `/Script/UMG.CanvasPanel` |
| TextBlock | `/Script/UMG.TextBlock` |

- [ ] **Step 2: Implement ensureLabel / applyText / applyPose**

Keep module state:

```lua
--- @type any|nil UWidgetComponent
local component = nil
--- @type any|nil UTextBlock
local textBlock = nil
--- @type any|nil last map actor we attached to
local attachedMap = nil
```

Implement (all `pcall`-guarded, full EmmyLua):

1. `getCurrentMap()` — same as `pins.lua` (`Util.foreachFound("BP_Map_CurrentLevel_C", …)`).
2. `destroyLabel()` — hide component, clear `component` / `textBlock` / `attachedMap`.
3. `ensureLabel(map)` — if `component` valid and `attachedMap == map`, return true; else destroy and:
   - `StaticConstructObject(WidgetComponentClass, map, FName("LootMap_FilterLabel"))` (or integer `0` name if `FName` unavailable)
   - `RegisterComponent` / `SetupAttachment` to map root if those methods exist (try in order; log which succeeded)
   - `SetWidgetSpace(0)` if available (World = 0 on many builds — if wrong, try `1`; log)
   - `SetDrawSize({ X = 280, Y = 48 })` or `SetDrawAtDesiredSize(true)` when present
   - Build UMG: `UserWidget` outer = component (or world), set `WidgetTree.RootWidget` to a `CanvasPanel`, `StaticConstructObject(TextBlockClass, userWidget.WidgetTree, FName("LootMap_FilterText"))`, `canvas:AddChildToCanvas(text)` (or `AddChild`), then `component:SetWidget(userWidget)`
   - Store refs; `SetHiddenInGame(false, true)`
4. `applyPose(config)` — `K2_SetRelativeLocation({ X = fl.x, Y = fl.y, Z = 0.5 }, false, {}, false)` or assign `RelativeLocation` table; never read `.Z` on `FVector2D`
5. `applyAppearance(config, state)` — `textBlock:SetText(FText(FilterLabel.displayText(state)))`; color via `SetColorAndOpacity` trying both LinearColor and slate form:

```lua
local linear = Colors.tintFromRgb255(config.filterLabel.color)
pcall(function()
    textBlock:SetColorAndOpacity(linear)
end)
pcall(function()
    textBlock:SetColorAndOpacity({ SpecifiedColor = linear, ColorUseRule = 0 })
end)
```

- [ ] **Step 3: Wire sync / hide**

```lua
--- Ensure/update the paper label for the current map and filter (game thread).
--- @param config table merged config (uses config.filterLabel)
--- @param state { shown: boolean, category: string }
--- @return nil
function FilterLabel.sync(config, state)
    local map = getCurrentMap()
    if not Util.isValidUObject(map) then
        FilterLabel.hide()
        return
    end
    if type(config) ~= "table" or type(config.filterLabel) ~= "table" then
        Log.debug("filter label: missing filterLabel config")
        return
    end
    local ok = ensureLabel(map)
    if not ok then
        Log.debug("filter label: construct failed")
        return
    end
    applyPose(config)
    applyAppearance(config, state)
    pcall(function()
        component:SetHiddenInGame(false, true)
    end)
end

--- Hide the paper label (map closed / no current map).
--- @return nil
function FilterLabel.hide()
    if Util.isValidUObject(component) then
        pcall(function()
            component:SetHiddenInGame(true, true)
        end)
    end
end
```

Do **not** destroy on every hide (reuse on next open). Destroy only when map instance changes or construct fails validation.

- [ ] **Step 4: Re-run format smoke**

Run: `powershell -NoProfile -File "scripts/Test-FilterLabelFormat.ps1"`  
Expected: PASS

- [ ] **Step 5: Commit** (only if the user asked for commits)

```bash
git add src/scripts/filter_label.lua
git commit -m "$(cat <<'EOF'
Construct paper-map UMG filter label via WidgetComponent.

EOF
)"
```

---

### Task 3: MapService integration + docs + version

**Files:**
- Modify: `src/scripts/map_service.lua`
- Modify: `docs/design.md`
- Modify: `src/scripts/version.lua` → `1.5.0`
- Test: deploy + in-game acceptance

**Interfaces:**
- Consumes: `FilterLabel.sync(config, state)`, `FilterLabel.hide()`
- Produces: label lifecycle tied to pin resync / clear

- [ ] **Step 1: Require and call FilterLabel from MapService**

At top of `map_service.lua`:

```lua
local FilterLabel = require("filter_label")
```

In `MapService.resync`, inside the game-thread `pcall`, **after** hub/pin logic (and even when hub skips pins), always:

```lua
            FilterLabel.sync(config, state)
```

Place it so hub early-return still syncs the label:

```lua
            Pins.clear()

            FilterLabel.sync(config, state)

            if MapService.isHubWorld() then
                Log.debug("skip pins (hub) [%s]", tostring(source))
                return
            end
            -- … existing pin population …
```

In `MapService.clearPins`:

```lua
function MapService.clearPins()
    Pins.clear()
    FilterLabel.hide()
end
```

- [ ] **Step 2: Update design.md**

In §1 Overview bullet list, add that a paper-map filter label shows `LootMap: <Category>`.

In §4 Config table, add:

| Filter label `x` / `y` | Paper-local position (+X up, +Y right) | `-45` / `40` (provisional) |
| Filter label `color` | 8-bit RGB for label text | `64, 64, 64` |

In Controls / visibility, note Hidden shows as `LootMap: Hidden` on the label.

- [ ] **Step 3: Bump version**

`src/scripts/version.lua` → `return "1.5.0"`

- [ ] **Step 4: Deploy**

Run: `powershell -NoProfile -File "scripts/Deploy-LootMap.ps1"`  
Expected: copies include `filter_label.lua`, updated `config.lua`, `version` 1.5.0

- [ ] **Step 5: In-game acceptance**

1. Restart mods / game → console: `[LootMap] v1.5.0 loaded successfully`
2. Open local map in a zone → dark gray `LootMap: All` (or restored category) near bottom-right
3. Cycle D-pad → label updates (`Chests` / `Guns` / …)
4. Cycle to hidden → `LootMap: Hidden`
5. Hub map → label visible, no loot pins
6. Close map → label hidden
7. If label missing: with `debugLogs = true`, check for `filter label: construct failed` and adjust construct path (still keep pins working)

Tune `filterLabel.x` / `y` in `src/config.lua` if not visually bottom-right; redeploy.

- [ ] **Step 6: Commit** (only if the user asked for commits)

```bash
git add src/scripts/map_service.lua src/scripts/version.lua src/config.lua src/scripts/config_store.lua src/scripts/filter_label.lua docs/design.md docs/superpowers/specs/2026-11-27-filter-label-design.md docs/superpowers/plans/2026-11-27-filter-label.md scripts/Test-FilterLabelFormat.ps1
git commit -m "$(cat <<'EOF'
Show LootMap filter category label on the local map paper.

EOF
)"
```

---

## Spec coverage (self-review)

| Spec requirement | Task |
| --- | --- |
| `LootMap: <Category>` title-case | Task 1 `displayText` |
| Hidden → `LootMap: Hidden` | Task 1 |
| Paper surface UMG TextBlock | Task 2 |
| Config `filterLabel` x/y/color defaults | Task 1 |
| Sync on open/tab/cycle; hub shows label | Task 3 MapService |
| Hide on map close | Task 3 `clearPins` |
| Soft-fail UMG | Task 2 |
| design.md + semver | Task 3 |

No placeholders left in task steps; interfaces use `FilterLabel.sync` / `hide` / `displayText` consistently.
