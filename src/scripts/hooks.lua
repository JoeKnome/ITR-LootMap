--[[
  Attach map lifecycle + thumb visibility hooks.

  UE4SS 3.0.1: do not RegisterHook UFunctions that are not yet in memory
  (early BPA_BaseItem hooks hard-fail). Attach after LoadMap / when the
  handheld map class is available.

  Steam Frame: every D-pad press fires ThumbLeft+ThumbUp together — coalesce
  into one cycle gesture. Hide is a step in that cycle (no ThumbDown).
]]

local Util = require("util")
local Log = require("log")
local Visibility = require("visibility")
local RuntimeStore = require("runtime_store")
local MapService = require("map_service")
local Loot = require("loot")

local Hooks = {}

--- Candidate asset paths for BP_HandheldMap_C UFunctions.
local CANDIDATE_MAP_OWNERS = {
    "/Game/ITR/BPs/Items/Equipment/HandheldMap/BP_HandheldMap.BP_HandheldMap_C",
    "/Game/ITR/BPs/Items/Equipment/BP_HandheldMap.BP_HandheldMap_C",
}

--- Parent item class paths for Thumb* (filter Context to handheld map).
local CANDIDATE_BASE_ITEM_OWNERS = {
    "/Game/ITR/BPs/Items/BPA_BaseItem.BPA_BaseItem_C",
    "/Game/ITR/BPs/Items/Base/BPA_BaseItem.BPA_BaseItem_C",
    "/Game/ITR/BPs/Items/Equipment/BPA_BaseItem.BPA_BaseItem_C",
}

local lifecycleReady = false
local loadHooksInstalled = false

--- Paths already successfully RegisterHook'd this session.
--- @type table<string, boolean>
local hooked = {}

--- Live discovered handheld map class path, when known.
--- @type string|nil
local discoveredMapClassPath = nil

--- Bound config reference for hook callbacks.
--- @type table|nil
local configRef = nil

--- Bound runtime visibility state for hook callbacks.
--- @type table|nil
local stateRef = nil

--- True if a thumb UFunction fired in the current coalesce window.
local thumbGesturePending = false

--- True if a coalesce flush is already scheduled.
local thumbFlushScheduled = false

--- Coalesce window for multi-Thumb* spam from one D-pad press (ms).
local THUMB_COALESCE_MS = 50

--- Persist visibility state to runtime.lua.
--- @return nil
local function persistState()
    if not stateRef then
        return
    end
    RuntimeStore.save(stateRef)
end

--- Advance the filter cycle by delta and schedule a pin redraw.
--- Skips loot kinds that currently have zero world instances.
--- @param delta number +1 or -1
--- @return nil
local function applyCycle(delta)
    if not configRef or not stateRef then
        return
    end
    local present = Loot.presentKinds(configRef)
    Visibility.cycleFilter(configRef, stateRef, delta, present)
    local label = stateRef.shown and tostring(stateRef.category) or "hidden"
    Log.debug("cycle → shown=%s filter=%s", tostring(stateRef.shown), label)
    persistState()
    MapService.scheduleThumbResync(configRef, stateRef, "cycle")
end

--- Record a Thumb* fire and schedule a coalesced forward cycle.
--- @param dir string logical direction label ("up"|"left"|"right") for diagnostics
--- @param via string owner path that received the hook
--- @return nil
local function noteThumb(dir, via)
    thumbGesturePending = true
    if thumbFlushScheduled then
        return
    end
    thumbFlushScheduled = true
    ExecuteWithDelay(THUMB_COALESCE_MS, function()
        thumbFlushScheduled = false
        if not thumbGesturePending then
            return
        end
        thumbGesturePending = false
        applyCycle(1)
    end)
end

--- True if hook Context is a BP_HandheldMap instance.
--- @param context any RegisterHook Context param
--- @return boolean
local function isHandheldMapContext(context)
    local obj = Util.unwrapParam(context)
    if not Util.isValidUObject(obj) then
        return false
    end
    local name = Util.shortClassName(obj)
    return string.find(name, "HandheldMap", 1, true) ~= nil
end

--- True if StaticFindObject can see the UFunction (required before RegisterHook).
--- @param fullPath string e.g. "/Game/.../BP_HandheldMap_C:ThumbUp"
--- @return boolean
local function ufunctionExists(fullPath)
    if type(StaticFindObject) ~= "function" then
        return false
    end
    local ok, obj = pcall(StaticFindObject, fullPath)
    if ok and Util.isValidUObject(obj) then
        return true
    end
    ok, obj = pcall(StaticFindObject, "Function " .. fullPath)
    return ok and Util.isValidUObject(obj)
end

--- RegisterHook if the UFunction exists and we have not already hooked this path.
--- @param fullPath string ClassPath:FunctionName
--- @param callback function hook callback
--- @return boolean true if hooked (now or previously)
local function tryRegisterHook(fullPath, callback)
    if hooked[fullPath] then
        return true
    end
    if not ufunctionExists(fullPath) then
        return false
    end
    local ok = pcall(function()
        RegisterHook(fullPath, callback)
    end)
    if ok then
        hooked[fullPath] = true
        Log.debug("hooked %s", fullPath)
    end
    return ok
end

--- Extract "/Game/..." class asset path from a live UObject's class full name.
--- @param obj any UObject instance
--- @return string|nil asset path
local function classAssetPathFromObject(obj)
    if not Util.isValidUObject(obj) then
        return nil
    end
    local ok, full = pcall(function()
        local klass = obj:GetClass()
        if klass == nil then
            return nil
        end
        return klass:GetFullName()
    end)
    if not ok or type(full) ~= "string" then
        return nil
    end
    return string.match(full, "%s(/.+)$")
end

--- FindFirstOf BP_HandheldMap_C when present in the world.
--- @return any|nil
local function findFirstHandheldMap()
    local found = nil
    pcall(function()
        found = FindFirstOf("BP_HandheldMap_C")
    end)
    if Util.isValidUObject(found) then
        return found
    end
    return nil
end

--- Hook ThumbUp/Left/Right on one owner class.
--- @param owner string class asset path
--- @param requireMapContext boolean if true, ignore non-handheld Context (BaseItem)
--- @return nil
local function registerThumbOnOwner(owner, requireMapContext)
    --- Build a RegisterHook callback for one thumb direction.
    --- @param dir string "up"|"left"|"right"
    --- @return function
    local function wrap(dir)
        return function(Context)
            if requireMapContext and not isHandheldMapContext(Context) then
                return
            end
            noteThumb(dir, owner)
        end
    end

    tryRegisterHook(owner .. ":ThumbUp", wrap("up"))
    tryRegisterHook(owner .. ":ThumbRight", wrap("right"))
    tryRegisterHook(owner .. ":ThumbLeft", wrap("left"))
end

--- Hook thumb gestures on the map class and candidate BaseItem parents.
--- @param mapOwner string handheld map class path that accepted lifecycle hooks
--- @return nil
local function registerThumbHooks(mapOwner)
    registerThumbOnOwner(mapOwner, false)
    for _, base in ipairs(CANDIDATE_BASE_ITEM_OWNERS) do
        registerThumbOnOwner(base, true)
    end
end

--- Discover handheld map class and attach Inspect / OnMapEvent / SelectTab / Thumb*.
--- Safe to call repeatedly; no-ops once lifecycleReady.
--- @return boolean true if lifecycle hooks are attached
function Hooks.registerLifecycle()
    if lifecycleReady then
        return true
    end

    local owners = {}
    local seen = {}

    --- Append a unique owner path to the try list.
    --- @param path string|nil
    --- @return nil
    local function add(path)
        if path and not seen[path] then
            seen[path] = true
            table.insert(owners, path)
        end
    end

    if discoveredMapClassPath then
        add(discoveredMapClassPath)
    end
    local map = findFirstHandheldMap()
    if map then
        local path = classAssetPathFromObject(map)
        if path then
            discoveredMapClassPath = path
            add(path)
        end
    end
    for _, path in ipairs(CANDIDATE_MAP_OWNERS) do
        add(path)
    end

    for _, owner in ipairs(owners) do
        local got = false
        if tryRegisterHook(owner .. ":Inspect", function(_, On)
            if Util.unwrapParam(On) == true then
                MapService.scheduleUiResync(configRef, stateRef, "Inspect/open")
            else
                MapService.clearPins()
            end
        end) then
            got = true
        end

        if tryRegisterHook(owner .. ":OnMapEvent", function()
            MapService.scheduleUiResync(configRef, stateRef, "OnMapEvent")
        end) then
            got = true
        end

        -- Ignore Tab arg (GetName can nullptr).
        if tryRegisterHook(owner .. ":SelectTab", function()
            MapService.scheduleUiResync(configRef, stateRef, "SelectTab")
        end) then
            got = true
        end

        if got then
            registerThumbHooks(owner)
            discoveredMapClassPath = owner
            lifecycleReady = true
            Log.debug("map hooks on %s", owner)
            return true
        end
    end
    return false
end

--- Install LoadMap / InitGameState / BeginPlay hooks once for cold-load attach.
--- @return nil
function Hooks.installLoadHooks()
    if loadHooksInstalled then
        return
    end
    loadHooksInstalled = true

    --- After a load transition: reset stash session and retry lifecycle attach.
    --- @return nil
    local function afterLoad()
        Loot.resetSession()
        ExecuteWithDelay(500, function()
            Hooks.registerLifecycle()
        end)
    end

    if type(RegisterLoadMapPostHook) == "function" then
        pcall(function()
            RegisterLoadMapPostHook(function()
                afterLoad()
            end)
        end)
    end
    if type(RegisterInitGameStatePostHook) == "function" then
        pcall(function()
            RegisterInitGameStatePostHook(function()
                afterLoad()
            end)
        end)
    end
    if type(RegisterBeginPlayPostHook) == "function" then
        pcall(function()
            RegisterBeginPlayPostHook(function(Context)
                if lifecycleReady then
                    return
                end
                local actor = Util.unwrapParam(Context)
                if not Util.isValidUObject(actor) then
                    return
                end
                if string.find(Util.shortClassName(actor), "BP_HandheldMap", 1, true) then
                    Hooks.registerLifecycle()
                end
            end)
        end)
    end
end

--- Bind config/state refs and start load + lifecycle hook installation.
--- @param config table merged config from ConfigStore.load
--- @param state { shown: boolean, category: string } from RuntimeStore.load
--- @return nil
function Hooks.bind(config, state)
    configRef = config
    stateRef = state
    Hooks.installLoadHooks()
    Hooks.registerLifecycle()
end

return Hooks
