# Ammo Crate Pins Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Pin large ammo crates (`BPA_AmmoBox_L_C`) in turquoise under the existing guns ThumbUp filter, with the same ownership/stash filtering as firearms.

**Architecture:** Add sibling config/pin kind `ammoCrates` (not in `typeOrder`). `Visibility.activeTypes` expands `guns` → also `ammoCrates` when both are enabled. `Loot.collect` scans `BPA_AmmoBox_L_C` when `want.ammoCrates`. `Loot.presentKinds` maps crate presence onto `present.guns` so the Guns cycle step stays when only crates exist. Pins tint via existing `config.types[pin.kind].color`.

**Tech Stack:** Lua 5.4 via UE4SS 3.0.1, Into the Radius 1 (2.7), PowerShell smoke tests (optional `lua` on PATH).

## Global Constraints

- Spec: `docs/superpowers/specs/2026-11-29-ammo-crate-pins-design.md`
- Scan class: **`BPA_AmmoBox_L_C` only** (not small `BPA_AmmoBox`, not mags)
- Empty crates **are** pinned; same active/owned/unopened-stash filters as guns; **no** bot-owner check for crates
- No new ThumbUp step or filter label; category keys unchanged
- Disabling `guns` suppresses crate filter expansion; disabling `ammoCrates` alone leaves gun pins
- EmmyLua docs on **every** function (including locals)
- Bump `src/scripts/version.lua` on shippable edit; load line only when debug off
- Never `require` type dumps / `ue4ss-shared` from mod code
- Prefer feature branch in main checkout (already: `feature/ammo-crate-pins`); no worktrees unless asked
- `docs/superpowers/**` may be gitignored — use `git add -f` for plan/spec paths under that tree

## File map

| File | Responsibility |
| --- | --- |
| `src/config.lua` | Player-editable `types.ammoCrates` enabled + turquoise color |
| `src/scripts/config_store.lua` | Hard-default + merge `ammoCrates` **outside** `TYPE_ORDER` |
| `src/scripts/visibility.lua` | Expand active `guns` with `ammoCrates` when enabled |
| `src/scripts/loot.lua` | Collect `BPA_AmmoBox_L_C`; map presence → `guns` |
| `src/scripts/version.lua` | Semver bump (e.g. `1.8.0`) |
| `docs/design.md` | Overview, colors, identification note |
| `docs/exploration/loot-identification.md` | Ammo-crate recipe section |
| `scripts/Test-AmmoCrateFilter.ps1` | **Create** — pure logic smoke for expand + present mapping |

---

### Task 1: Config defaults for `ammoCrates`

**Files:**
- Modify: `src/config.lua`
- Modify: `src/scripts/config_store.lua`
- Test: `scripts/Test-AmmoCrateFilter.ps1` (created here; cases for config shape fail until store ships; full cases land in Tasks 2–3)

**Interfaces:**
- Consumes: existing `ConfigStore.load()` merge pattern
- Produces:
  - `config.types.ammoCrates = { enabled: boolean, color: { R, G, B } }`
  - `TYPE_ORDER` unchanged: `{ "chests", "guns", "valuables", "artifacts" }`
  - New module-local list `EXTRA_TYPES = { "ammoCrates" }` used only for defaults/merge

- [ ] **Step 1: Write failing config-shape assertion**

Create `scripts/Test-AmmoCrateFilter.ps1`:

```powershell
#Requires -Version 5.1
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$scripts = Join-Path $root "src\scripts"
$configPath = Join-Path $root "src\config.lua"
$storePath = Join-Path $scripts "config_store.lua"

$cfgSrc = Get-Content $configPath -Raw
if ($cfgSrc -notmatch "ammoCrates") {
    throw "FAIL: src/config.lua missing ammoCrates"
}
$storeSrc = Get-Content $storePath -Raw
if ($storeSrc -notmatch "ammoCrates") {
    throw "FAIL: config_store.lua missing ammoCrates"
}
if ($storeSrc -notmatch 'EXTRA_TYPES\s*=\s*\{\s*"ammoCrates"\s*\}') {
    throw "FAIL: config_store.lua missing EXTRA_TYPES = { `"ammoCrates`" }"
}
if ($storeSrc -match 'TYPE_ORDER\s*=\s*\{[^}]*ammoCrates') {
    throw "FAIL: ammoCrates must not appear in TYPE_ORDER"
}

$lua = Get-Command lua -ErrorAction SilentlyContinue
if (-not $lua) {
    Write-Host "PASS: config shape checks (install lua for Visibility/Loot logic asserts)"
    exit 0
}

$tmp = Join-Path $env:TEMP "lootmap_ammo_crate_filter_test.lua"
@"
package.path = [[$($scripts -replace '\\','/')/?.lua;]] .. package.path

-- Stub Paths so ConfigStore.load does not need a real game path.
package.preload["paths"] = function()
  return {
    configFile = function() return [[$($configPath -replace '\\','/')]] end,
    runtimeFile = function() return "" end,
  }
end
package.preload["log"] = function()
  return { debug = function() end, info = function() end, setEnabled = function() end }
end

local ConfigStore = require("config_store")
local cfg = ConfigStore.load()
assert(cfg.types.ammoCrates, "missing types.ammoCrates")
assert(cfg.types.ammoCrates.enabled == true, "ammoCrates should default enabled")
assert(cfg.types.ammoCrates.color.R == 64, "turquoise R")
assert(cfg.types.ammoCrates.color.G == 224, "turquoise G")
assert(cfg.types.ammoCrates.color.B == 208, "turquoise B")
for _, k in ipairs(cfg.typeOrder) do
  assert(k ~= "ammoCrates", "ammoCrates must not be in typeOrder")
end
print("PASS config ammoCrates")
"@ | Set-Content -Path $tmp -Encoding UTF8
& lua $tmp
if ($LASTEXITCODE -ne 0) { throw "FAIL: lua config smoke" }
Write-Host "PASS: ammoCrates config"
```

- [ ] **Step 2: Run test to verify it fails**

Run: `powershell -NoProfile -File "scripts/Test-AmmoCrateFilter.ps1"`  
Expected: FAIL with `src/config.lua missing ammoCrates` (or store missing)

- [ ] **Step 3: Add `ammoCrates` to shipped config**

In `src/config.lua`, inside `types = { ... }`, after `guns`, add:

```lua
        ammoCrates = {
            enabled = true,
            color = { R = 64, G = 224, B = 208 }, -- turquoise (guns subtype)
        },
```

Keep `guns` royal blue unchanged.

- [ ] **Step 4: Merge `ammoCrates` in ConfigStore without TYPE_ORDER**

In `src/scripts/config_store.lua`:

1. Add to `HARD_DEFAULTS.types`:

```lua
        ammoCrates = { enabled = true, color = { R = 64, G = 224, B = 208 } },
```

2. Keep `TYPE_ORDER` as `{ "chests", "guns", "valuables", "artifacts" }`.

3. After `TYPE_ORDER`, add:

```lua
--- Pin kinds that have config enabled/color but are not ThumbUp cycle steps.
--- @type string[]
local EXTRA_TYPES = { "ammoCrates" }
```

4. In `ConfigStore.load`, after the `TYPE_ORDER` defaults loop, seed extras:

```lua
    for _, key in ipairs(EXTRA_TYPES) do
        local t = HARD_DEFAULTS.types[key]
        cfg.types[key] = {
            enabled = t.enabled,
            color = deepCopyColor(t.color),
        }
    end
```

5. In the file-merge block, after merging `TYPE_ORDER` keys, also merge extras:

```lua
            for _, key in ipairs(EXTRA_TYPES) do
                if fileCfg.types[key] then
                    mergeType(cfg.types[key], fileCfg.types[key])
                end
            end
```

Document `EXTRA_TYPES` with EmmyLua as above. Do not change `ConfigStore.typeOrder()`.

- [ ] **Step 5: Re-run config portion of the smoke test**

Run: `powershell -NoProfile -File "scripts/Test-AmmoCrateFilter.ps1"`  
Expected: `PASS: ammoCrates config` (or shape PASS if no lua). If the script later gains Visibility asserts that fail, temporarily comment those until Task 2 — prefer growing the same script only after each task lands.

- [ ] **Step 6: Commit**

```bash
git add src/config.lua src/scripts/config_store.lua scripts/Test-AmmoCrateFilter.ps1
git add -f docs/superpowers/plans/2026-11-29-ammo-crate-pins.md
git commit -m "Add ammoCrates config defaults outside the ThumbUp type order."
```

---

### Task 2: Expand `guns` in `Visibility.activeTypes`

**Files:**
- Modify: `src/scripts/visibility.lua`
- Modify: `scripts/Test-AmmoCrateFilter.ps1`
- Test: `scripts/Test-AmmoCrateFilter.ps1`

**Interfaces:**
- Consumes: `config.types.ammoCrates.enabled`, `config.types.guns.enabled` (via existing `enabledTypes`)
- Produces: `Visibility.activeTypes(config, state) -> string[]` may include `"ammoCrates"` immediately after `"guns"` when guns is in the active set and `ammoCrates.enabled`

- [ ] **Step 1: Extend smoke test with activeTypes cases**

Append to the lua section of `scripts/Test-AmmoCrateFilter.ps1` (after config asserts), or replace the lua body with config asserts + the following:

```lua
local Visibility = require("visibility")

local function cfgWith(ammoEnabled, gunsEnabled)
  local c = ConfigStore.load()
  c.types.ammoCrates.enabled = ammoEnabled
  c.types.guns.enabled = gunsEnabled
  return c
end

local function contains(list, key)
  for _, k in ipairs(list) do
    if k == key then return true end
  end
  return false
end

local c1 = cfgWith(true, true)
local all = Visibility.activeTypes(c1, { shown = true, category = "all" })
assert(contains(all, "guns"), "all should include guns")
assert(contains(all, "ammoCrates"), "all should expand guns → ammoCrates")

local gunsOnly = Visibility.activeTypes(c1, { shown = true, category = "guns" })
assert(#gunsOnly == 2 and gunsOnly[1] == "guns" and gunsOnly[2] == "ammoCrates",
  "guns filter should be {guns, ammoCrates}")

local c2 = cfgWith(false, true)
local gunsNoAmmo = Visibility.activeTypes(c2, { shown = true, category = "guns" })
assert(#gunsNoAmmo == 1 and gunsNoAmmo[1] == "guns", "disabled ammoCrates must not expand")

local c3 = cfgWith(true, false)
local allNoGuns = Visibility.activeTypes(c3, { shown = true, category = "all" })
assert(not contains(allNoGuns, "guns"), "disabled guns omitted")
assert(not contains(allNoGuns, "ammoCrates"), "ammoCrates must not expand without guns")

local hidden = Visibility.activeTypes(c1, { shown = false, category = "guns" })
assert(#hidden == 0, "hidden → empty")

print("PASS visibility ammoCrates expand")
```

- [ ] **Step 2: Run test to verify new asserts fail**

Run: `powershell -NoProfile -File "scripts/Test-AmmoCrateFilter.ps1"`  
Expected (with lua): FAIL asserting all/guns expand includes `ammoCrates`

- [ ] **Step 3: Implement expansion helper + wire `activeTypes`**

In `src/scripts/visibility.lua`, add above `Visibility.activeTypes`:

```lua
--- Append guns subtypes (ammoCrates) when guns is present and subtype enabled.
--- Preserves order; does not duplicate keys.
--- @param config table merged config
--- @param keys string[] base active kinds
--- @return string[] keys possibly including ammoCrates
local function expandGunSubtypes(config, keys)
    local out = {}
    local seen = {}
    for _, key in ipairs(keys) do
        if not seen[key] then
            table.insert(out, key)
            seen[key] = true
        end
        if key == "guns" then
            local t = config.types and config.types.ammoCrates
            if t and t.enabled and not seen.ammoCrates then
                table.insert(out, "ammoCrates")
                seen.ammoCrates = true
            end
        end
    end
    return out
end
```

Replace the body of `Visibility.activeTypes` so every successful return path goes through expansion:

```lua
function Visibility.activeTypes(config, state)
    if not state.shown then
        return {}
    end
    local enabled = enabledTypes(config)
    if state.category == "all" then
        return expandGunSubtypes(config, enabled)
    end
    for _, key in ipairs(enabled) do
        if key == state.category then
            return expandGunSubtypes(config, { key })
        end
    end
    return expandGunSubtypes(config, enabled)
end
```

Update the module header comment to note guns subtypes. Keep EmmyLua on `expandGunSubtypes` and `activeTypes`.

- [ ] **Step 4: Run test to verify it passes**

Run: `powershell -NoProfile -File "scripts/Test-AmmoCrateFilter.ps1"`  
Expected: PASS config + visibility lines

- [ ] **Step 5: Commit**

```bash
git add src/scripts/visibility.lua scripts/Test-AmmoCrateFilter.ps1
git commit -m "Expand guns filter to include enabled ammoCrates pins."
```

---

### Task 3: Collect large ammo crates + presentKinds → guns

**Files:**
- Modify: `src/scripts/loot.lua`
- Modify: `src/scripts/version.lua`
- Modify: `scripts/Test-AmmoCrateFilter.ps1` (static source asserts for scan class / present mapping)
- Test: `scripts/Test-AmmoCrateFilter.ps1` + in-game checklist below

**Interfaces:**
- Consumes: `want.ammoCrates` from `Loot.collect(activeKinds)`; shared `itemIsActiveWorld`, `itemIsOwned`, `overlapsUnopenedStash`, `collectActiveStashes`
- Produces:
  - Pins `{ kind = "ammoCrates", world = {X,Y,Z}, tag = string }`
  - `Loot.presentKinds`: if any crate pin found, `present.guns = true`

- [ ] **Step 1: Add source-level asserts to the smoke script**

After the PowerShell config_store checks (before lua), add:

```powershell
$lootSrc = Get-Content (Join-Path $scripts "loot.lua") -Raw
if ($lootSrc -notmatch 'BPA_AmmoBox_L_C') {
    throw "FAIL: loot.lua must FindAllOf BPA_AmmoBox_L_C"
}
if ($lootSrc -notmatch 'kind\s*=\s*"ammoCrates"') {
    throw "FAIL: loot.lua must emit kind ammoCrates"
}
if ($lootSrc -notmatch 'present\.guns\s*=\s*true') {
    throw "FAIL: presentKinds must map ammoCrates → present.guns"
}
# Guard: do not scan the small-box parent as the primary FindAllOf target
if ($lootSrc -match 'foreachFound\(\s*"BPA_AmmoBox_C"') {
    throw "FAIL: do not FindAllOf BPA_AmmoBox_C (small boxes)"
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `powershell -NoProfile -File "scripts/Test-AmmoCrateFilter.ps1"`  
Expected: FAIL missing `BPA_AmmoBox_L_C` (or kind / present.guns)

- [ ] **Step 3: Collect `ammoCrates` in `Loot.collect`**

In `src/scripts/loot.lua`, after the `want.guns` block and before `want.valuables`, insert:

```lua
    if want.ammoCrates then
        Util.foreachFound("BPA_AmmoBox_L_C", function(crate)
            if not itemIsActiveWorld(crate) or itemIsOwned(crate) then
                return
            end
            if overlapsUnopenedStash(crate, stashes) then
                return
            end
            local loc = Util.tryActorLocation(crate)
            if loc then
                local tag = Util.tagToString(crate.ItemTypeTag)
                if tag == "" then
                    tag = Util.shortClassName(crate)
                end
                table.insert(pins, {
                    kind = "ammoCrates",
                    world = loc,
                    tag = tag,
                })
            end
        end)
    end
```

Add a short file-header note that large ammo crates are a guns subtype scanned via `BPA_AmmoBox_L_C`. EmmyLua on any new locals if you extract a helper; inline is fine if documented at the `collect` function (already documented — update its description to mention `ammoCrates`).

Do **not** call `GetAmmoCount` / `IsFull`. Do **not** add bot-owner exclusion for crates.

- [ ] **Step 4: Include crates in `presentKinds` scan and map to guns**

Replace `Loot.presentKinds` so enabled extras are scanned and crates mark guns present:

```lua
function Loot.presentKinds(config)
    local kinds = {}
    if type(config) ~= "table" or type(config.typeOrder) ~= "table" then
        return kinds
    end
    for _, key in ipairs(config.typeOrder) do
        local t = config.types and config.types[key]
        if t and t.enabled then
            table.insert(kinds, key)
        end
    end
    local gunsCfg = config.types and config.types.guns
    local ammoCfg = config.types and config.types.ammoCrates
    if gunsCfg and gunsCfg.enabled and ammoCfg and ammoCfg.enabled then
        table.insert(kinds, "ammoCrates")
    end
    local present = {}
    if #kinds == 0 then
        return present
    end
    for _, pin in ipairs(Loot.collect(kinds)) do
        if pin.kind == "ammoCrates" then
            present.guns = true
        elseif pin.kind then
            present[pin.kind] = true
        end
    end
    return present
end
```

Update EmmyLua on `Loot.presentKinds` to mention the guns←ammoCrates mapping.

- [ ] **Step 5: Bump version**

Set `src/scripts/version.lua` to `"1.8.0"`.

- [ ] **Step 6: Re-run smoke test**

Run: `powershell -NoProfile -File "scripts/Test-AmmoCrateFilter.ps1"`  
Expected: all PASS lines

- [ ] **Step 7: Commit**

```bash
git add src/scripts/loot.lua src/scripts/version.lua scripts/Test-AmmoCrateFilter.ps1
git commit -m "Collect large ammo crate pins and count them under the guns filter."
```

---

### Task 4: Docs + in-game acceptance

**Files:**
- Modify: `docs/design.md`
- Modify: `docs/exploration/loot-identification.md`
- Test: deploy + manual zone checklist (no automated UE harness)

**Interfaces:**
- Consumes: shipped behavior from Tasks 1–3
- Produces: design/exploration docs aligned with spec

- [ ] **Step 1: Update `docs/design.md`**

1. Overview: mention **large ammo crates** as a guns subtype (turquoise), not a fifth cycle kind. Keep cycle list as four kinds + Hidden.
2. Colors table — add row:

| Type | Name | RGB (255) | Target LinearColor |
| --- | --- | --- | --- |
| Ammo crates (guns subtype) | Turquoise | `64, 224, 208` | `(0.251, 0.878, 0.816, 1)` |

3. Identification sentence: include large ammo crates via `BPA_AmmoBox_L_C` / exploration doc.
4. Config “per type” note: `ammoCrates` is configurable for enabled/color but is **not** a ThumbUp step; shown with guns / All.

- [ ] **Step 2: Add exploration section**

In `docs/exploration/loot-identification.md`, add a new section after guns (renumber valuables/artifacts section numbers if the doc uses numbers — prefer inserting as **§2b** or **§5** “Large ammo crates” without renumbering the whole history). Include:

- Hierarchy sketch (`BPA_AmmoBox` → `BPA_AmmoBox_L` → `BP_AmmoBox_L_*`)
- Recipe matching the spec (`FindAllOf("BPA_AmmoBox_L_C")` + gun filters)
- Note: small boxes / mags excluded by class
- Status: dump-derived; runtime verify in Buffer/zone

- [ ] **Step 3: Deploy and manual verify**

Run the project deploy script (from repo root):

```powershell
powershell -NoProfile -File "scripts/Deploy-LootMap.ps1"
```

In-game (zone, not hub), with debug logs on:

1. Open local map → All: royal-blue guns + turquoise large crates; no pins on small ammo boxes.
2. ThumbUp to Guns → same subset; label `LootMap: Guns`.
3. Pick up / bag a crate → pin clears on next refresh; drop on floor → pin returns.
4. Crate in closed chest → no pin; open chest → crate pin if still loose in world rules.
5. If a zone has crates but no guns, Guns step still appears in the cycle.
6. Hub map → no loot pins.
7. Console load line shows `[LootMap] v1.8.0 loaded successfully`.

- [ ] **Step 4: Commit docs**

```bash
git add docs/design.md docs/exploration/loot-identification.md
git commit -m "Document large ammo crate pins as a turquoise guns subtype."
```

---

## Plan self-review

| Spec requirement | Task |
| --- | --- |
| `BPA_AmmoBox_L_C` scan; exclude small boxes/mags | Task 3 |
| Gun-equivalent ownership/stash filters; empty OK; no bot check | Task 3 |
| Sibling kind + color turquoise; not in typeOrder | Task 1 |
| Expand guns / All → ammoCrates; guns disabled suppresses crates | Task 2 |
| present.guns when only crates | Task 3 |
| No new label/cycle/runtime category | Tasks 2–4 (unchanged filter_label / runtime_store) |
| design.md + loot-identification.md + version bump | Tasks 3–4 |
| Acceptance checklist | Task 4 Step 3 |

No TBD/placeholder steps. Interface names consistent: `ammoCrates`, `expandGunSubtypes`, `EXTRA_TYPES`, `BPA_AmmoBox_L_C`.
