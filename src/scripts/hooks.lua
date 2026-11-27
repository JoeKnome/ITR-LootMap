--[[
  Attach map lifecycle + thumb visibility hooks.

  UE4SS 3.0.1: do not RegisterHook UFunctions that are not yet in memory
  (early BPA_BaseItem hooks hard-fail). Attach after LoadMap / when the
  handheld map class is available.
]]

local Util = require("util")
local Visibility = require("visibility")
local RuntimeStore = require("runtime_store")
local MapService = require("map_service")
local Loot = require("loot")

local Hooks = {}

local CANDIDATE_MAP_OWNERS = {
    "/Game/ITR/BPs/Items/Equipment/HandheldMap/BP_HandheldMap.BP_HandheldMap_C",
    "/Game/ITR/BPs/Items/Equipment/BP_HandheldMap.BP_HandheldMap_C",
}

-- ThumbUp/Left/Right live on BPA_BaseItem (types dump). No ThumbDown exists.
-- Exploration: D-pad up → ThumbUp (verified). Hook parent too, filter to handheld map.
local CANDIDATE_BASE_ITEM_OWNERS = {
    "/Game/ITR/BPs/Items/BPA_BaseItem.BPA_BaseItem_C",
    "/Game/ITR/BPs/Items/Base/BPA_BaseItem.BPA_BaseItem_C",
    "/Game/ITR/BPs/Items/Equipment/BPA_BaseItem.BPA_BaseItem_C",
}

local lifecycleReady = false
local loadHooksInstalled = false
local hooked = {}
local discoveredMapClassPath = nil

--- @type table|nil
local configRef = nil
--- @type table|nil
local stateRef = nil

-- Steam Frame: every D-pad press fires ThumbLeft+ThumbUp together (never a
-- distinct Right/Down). Coalesce into one "thumb" gesture → cycle filters.
local thumbGesturePending = false
local thumbFlushScheduled = false
local THUMB_COALESCE_MS = 50

local function persistState()
    if not stateRef then
        return
    end
    RuntimeStore.save(stateRef)
end

local function applyCycle(delta)
    if not configRef or not stateRef then
        return
    end
    Visibility.cycleFilter(configRef, stateRef, delta)
    local label = stateRef.shown and tostring(stateRef.category) or "hidden"
    print(string.format(
        "[LootMap] cycle → shown=%s filter=%s\n",
        tostring(stateRef.shown),
        label
    ))
    persistState()
    MapService.scheduleThumbResync(configRef, stateRef, "cycle")
end

local function noteThumb(dir, via)
    -- Quiet raw spam: one line per coalesced gesture is enough in applyCycle.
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

local function isHandheldMapContext(context)
    local obj = Util.unwrapParam(context)
    if not Util.isValidUObject(obj) then
        return false
    end
    local name = Util.shortClassName(obj)
    return string.find(name, "HandheldMap", 1, true) ~= nil
end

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
        print(string.format("[LootMap] hooked %s\n", fullPath))
    end
    return ok
end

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

local function registerThumbOnOwner(owner, requireMapContext)
    local function wrap(dir)
        return function(Context)
            if requireMapContext and not isHandheldMapContext(Context) then
                return
            end
            noteThumb(dir, owner)
        end
    end

    -- Types dump: ThumbUp / ThumbLeft / ThumbRight only (no ThumbDown).
    tryRegisterHook(owner .. ":ThumbUp", wrap("up"))
    tryRegisterHook(owner .. ":ThumbRight", wrap("right"))
    tryRegisterHook(owner .. ":ThumbLeft", wrap("left"))
end

local function registerThumbHooks(mapOwner)
    registerThumbOnOwner(mapOwner, false)
    for _, base in ipairs(CANDIDATE_BASE_ITEM_OWNERS) do
        registerThumbOnOwner(base, true)
    end

    -- Use/ThumbDown are not reliable on Steam Frame; hide is a step in the D-pad cycle.
end

function Hooks.registerLifecycle()
    if lifecycleReady then
        return true
    end

    local owners = {}
    local seen = {}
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
                -- Fully closed map only — do not treat as tab switch.
                MapService.clearPins()
            end
        end) then
            got = true
        end

        -- Local map tab selected.
        if tryRegisterHook(owner .. ":OnMapEvent", function()
            MapService.scheduleUiResync(configRef, stateRef, "OnMapEvent")
        end) then
            got = true
        end

        -- Tab button (any tab). Ignore Tab arg (GetName can nullptr). Re-sync;
        -- non-local tabs end up empty after clear+hub/filter or game HideMarkers
        -- then a follow-up OnMapEvent refreshes local when appropriate.
        if tryRegisterHook(owner .. ":SelectTab", function()
            MapService.scheduleUiResync(configRef, stateRef, "SelectTab")
        end) then
            got = true
        end

        if got then
            registerThumbHooks(owner)
            discoveredMapClassPath = owner
            lifecycleReady = true
            print(string.format("[LootMap] map hooks on %s\n", owner))
            return true
        end
    end
    return false
end

function Hooks.installLoadHooks()
    if loadHooksInstalled then
        return
    end
    loadHooksInstalled = true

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

--- @param config table
--- @param state table
function Hooks.bind(config, state)
    configRef = config
    stateRef = state
    Hooks.installLoadHooks()
    Hooks.registerLifecycle()
end

return Hooks
