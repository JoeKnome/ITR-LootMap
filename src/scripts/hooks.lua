--[[
  Attach map lifecycle + thumb filter hooks.

  UE4SS 3.0.1: do not RegisterHook UFunctions that are not yet in memory
  (early BPA_BaseItem hooks hard-fail). Attach after LoadMap / when the
  handheld map class is available.

  Every callback here runs on the game thread, only notes what happened and
  returns; MapService does the work over the next frames (see frame.lua).

  Filter input: a single ThumbUp hook (fires on Steam Frame and other devices).
  Hide is a step in the forward cycle — not a separate button.

  Tide: BP_PRGameMode OnTideFinished clears opened-stash session memory so
  post-tide chests are not stuck treated as opened (stable InstanceIds).
]]

local Util = require("util")
local Log = require("log")
local Frame = require("frame")
local MapService = require("map_service")

local Hooks = {}

--- Candidate asset paths for BP_HandheldMap_C UFunctions.
local CANDIDATE_MAP_OWNERS = {
    "/Game/ITR/BPs/Items/Equipment/HandheldMap/BP_HandheldMap.BP_HandheldMap_C",
    "/Game/ITR/BPs/Items/Equipment/BP_HandheldMap.BP_HandheldMap_C",
}

--- Parent item class paths for ThumbUp (filter Context to handheld map).
local CANDIDATE_BASE_ITEM_OWNERS = {
    "/Game/ITR/BPs/Items/BPA_BaseItem.BPA_BaseItem_C",
    "/Game/ITR/BPs/Items/Base/BPA_BaseItem.BPA_BaseItem_C",
    "/Game/ITR/BPs/Items/Equipment/BPA_BaseItem.BPA_BaseItem_C",
}

--- Candidate asset paths for BP_PRGameMode_C (OnTideFinished).
local CANDIDATE_GAME_MODE_OWNERS = {
    "/Game/ITR/BPs/Core/BP_PRGameMode.BP_PRGameMode_C",
    "/Game/ITR/BPs/GameMode/BP_PRGameMode.BP_PRGameMode_C",
    "/Game/ITR/BPs/BP_PRGameMode.BP_PRGameMode_C",
    "/Game/ITR/Game/BP_PRGameMode.BP_PRGameMode_C",
}

local lifecycleReady = false
local loadHooksInstalled = false
local tideHookReady = false
local tickHookReady = false

--- Player character class; its tick drives the refresh.
local PLAYER_CLASS = "BP_PRPlayerCharacter_IKv4_C"
local PLAYER_PATH = "/Game/ITR/Player/BP_PRPlayerCharacter_IKv4.BP_PRPlayerCharacter_IKv4_C"

--- Runs after every zone load. LoadMap doesn't: zones stream into one world.
local ZONE_LOADED = "/Script/IntoTheRadius.PRGameMode:OnLevelLoaded"

--- Tries left to hook the player's tick when the map is opened. Each failed one
--- costs a whole-game search.
local tickRetries = 3

--- Wait after a level load before looking for the classes to hook (ms).
local ATTACH_DELAY_MS = 500

--- Live discovered game mode class path, when known.
--- @type string|nil
local discoveredGameModeClassPath = nil

--- Paths already successfully RegisterHook'd this session.
--- @type table<string, boolean>
local hooked = {}

--- Live discovered handheld map class path, when known.
--- @type string|nil
local discoveredMapClassPath = nil

--- True if hook Context is a BP_HandheldMap instance.
--- @param obj any unwrapped Context
--- @return boolean
local function isHandheldMap(obj)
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

--- First object of a class in memory. Slow (looks through every object), so
--- only used while attaching.
--- @param className string UE class short name
--- @return any|nil
local function findFirst(className)
    local ok, obj = pcall(FindFirstOf, className)
    return ok and Util.isValidUObject(obj) and obj or nil
end

--- Discover BP_PRGameMode and attach OnTideFinished (safe to call repeatedly).
--- @return boolean true if the tide hook is attached
function Hooks.registerTideHook()
    if tideHookReady then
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

    if discoveredGameModeClassPath then
        add(discoveredGameModeClassPath)
    end
    local gameMode = findFirst("BP_PRGameMode_C")
    if gameMode then
        local path = classAssetPathFromObject(gameMode)
        if path then
            discoveredGameModeClassPath = path
            add(path)
        end
    end
    for _, path in ipairs(CANDIDATE_GAME_MODE_OWNERS) do
        add(path)
    end

    for _, owner in ipairs(owners) do
        -- Not FireOnTideHappening: Fire* stash hooks have crashed on this UE4SS.
        if tryRegisterHook(owner .. ":OnTideFinished", MapService.onTide) then
            discoveredGameModeClassPath = owner
            tideHookReady = true
            Log.debug("tide hook on %s", owner)
            return true
        end
    end
    return false
end

--- Hook ThumbUp on one owner class.
--- @param owner string class asset path
--- @param requireMapContext boolean if true, ignore non-handheld Context (BaseItem)
--- @return nil
local function registerThumbUpOnOwner(owner, requireMapContext)
    tryRegisterHook(owner .. ":ThumbUp", function(Context)
        local map = Util.unwrapParam(Context)
        if requireMapContext and not isHandheldMap(map) then
            return
        end
        MapService.onPress(map)
    end)
end

--- Hook ThumbUp on the map class and candidate BaseItem parents.
--- @param mapOwner string handheld map class path that accepted lifecycle hooks
--- @return nil
local function registerThumbHooks(mapOwner)
    registerThumbUpOnOwner(mapOwner, false)
    for _, base in ipairs(CANDIDATE_BASE_ITEM_OWNERS) do
        registerThumbUpOnOwner(base, true)
    end
end

--- Discover handheld map class and attach OnMapEvent / OnGripRelease / SelectTab / ThumbUp.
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
    local map = findFirst("BP_HandheldMap_C")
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
        -- Grabbing the map opens it (OnGrip calls OnMapEvent), letting go
        -- closes it. Inspect is never called on the map (design.md section 6).
        if tryRegisterHook(owner .. ":OnMapEvent", function(Context)
            Hooks.retryTickHook()
            MapService.onMapEvent(Util.unwrapParam(Context), "open")
        end) then
            got = true
        end

        if tryRegisterHook(owner .. ":OnGripRelease", MapService.onClose) then
            got = true
        end

        -- Ignore Tab arg (GetName can nullptr).
        if tryRegisterHook(owner .. ":SelectTab", function(Context)
            MapService.onMapEvent(Util.unwrapParam(Context), "SelectTab")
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

--- Hook the player's tick, which drives the refresh one step per frame.
--- @return boolean true if the tick hook is attached
function Hooks.registerTickHook()
    if tickHookReady then
        return true
    end
    if tryRegisterHook(PLAYER_PATH .. ":ReceiveTick", Frame.tick) then
        tickHookReady = true
        return true
    end
    -- With a live player its class is loaded, so the function has to exist.
    local path = classAssetPathFromObject(findFirst(PLAYER_CLASS))
    if not path then
        Log.debug("tick hook: no player yet")
        return false
    end
    local ok, err = pcall(function()
        RegisterHook(path .. ":ReceiveTick", Frame.tick)
    end)
    tickHookReady = ok
    Log.debug("tick hook on %s: %s", path, ok and "ok" or tostring(err))
    return ok
end

--- Try the tick hook again, now that there surely is a player. Queued, because
--- registering a hook from inside another one isn't known to be safe.
--- @return nil
function Hooks.retryTickHook()
    if tickHookReady or tickRetries <= 0 then
        return
    end
    tickRetries = tickRetries - 1
    ExecuteInGameThread(Hooks.registerTickHook)
end

--- True once every hook is attached.
--- @return boolean
local function allReady()
    return lifecycleReady and tideHookReady and tickHookReady
end

--- Attach whatever isn't attached yet. Game thread only.
--- @return nil
local function attachMissing()
    Hooks.registerLifecycle()
    Hooks.registerTideHook()
    Hooks.registerTickHook()
end

--- Install LoadMap / InitGameState / BeginPlay hooks once for cold-load attach.
--- @return nil
function Hooks.installLoadHooks()
    if loadHooksInstalled then
        return
    end
    loadHooksInstalled = true

    --- After a level load: forget the old level, then retry missing hooks.
    --- @return nil
    local function afterLoad()
        MapService.onLevelChange()
        if allReady() then
            return
        end
        ExecuteWithDelay(ATTACH_DELAY_MS, function()
            ExecuteInGameThread(attachMissing)
        end)
    end

    local zoneHooked = pcall(function()
        RegisterHook(ZONE_LOADED, MapService.onZoneLoaded)
    end)
    Log.debug("zone hook: %s", zoneHooked and "ok" or "failed")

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
                -- Runs for every actor that spawns: return at once when done.
                if allReady() then
                    return
                end
                local actor = Util.unwrapParam(Context)
                if not Util.isValidUObject(actor) then
                    return
                end
                local name = Util.shortClassName(actor)
                if not lifecycleReady and string.find(name, "BP_HandheldMap", 1, true) then
                    Hooks.registerLifecycle()
                end
                if not tideHookReady and string.find(name, "BP_PRGameMode", 1, true) then
                    Hooks.registerTideHook()
                end
                if not tickHookReady and string.find(name, "BP_PRPlayerCharacter", 1, true) then
                    Hooks.registerTickHook()
                end
            end)
        end)
    end
end

--- Give MapService the config and filter state, then install the hooks.
--- @param config table merged config from ConfigStore.load
--- @param state { shown: boolean, category: string } from RuntimeStore.load
--- @return nil
function Hooks.bind(config, state)
    MapService.bind(config, state)
    Hooks.installLoadHooks()
    ExecuteInGameThread(attachMissing)
end

return Hooks
