--[[
  Attaches the game events the mod listens to.

  What each one means in the game (read from its Blueprints) is in
  docs/design.md section 6. UE4SS 3.0.1 can only hook a Blueprint function
  whose class is in memory, so attaching is tried at startup, after every level
  or zone load, and now and then from the player's tick until all are in place.
  The class paths are fixed and looked up by name, so a try costs next to
  nothing.

  Every callback runs on the game thread, only notes what happened and returns;
  MapService does the work over the next frames (see frame.lua).
]]

local Util = require("util")
local Log = require("log")
local Frame = require("frame")
local MapService = require("map_service")
local ActorSearch = require("actor_search")

local Hooks = {}

local MAP = "/Game/ITR/BPs/Items/Equipment/BP_HandheldMap.BP_HandheldMap_C"
local PAGE = "/Game/ITR/BPs/Items/Equipment/HandheldMap/BP_Map_CurrentLevel.BP_Map_CurrentLevel_C"
local GAME_MODE = "/Game/ITR/BPs/Game/BP_PRGameMode.BP_PRGameMode_C"
local PLAYER = "/Game/ITR/Player/BP_PRPlayerCharacter_IKv4.BP_PRPlayerCharacter_IKv4_C"

--- Runs after every zone load. LoadMap doesn't: zones stream into one world.
local ZONE_LOADED = "/Script/IntoTheRadius.PRGameMode:OnLevelLoaded"

--- Ticks between tries from the player's tick, about a second.
local TICKS_PER_TRY = 90

--- @type integer
local ticksToTry = TICKS_PER_TRY

--- True while a try is queued.
local queued = false

--- Queue a try to attach what's missing. Queued, because registering a hook
--- from inside another one isn't known to be safe.
--- @type fun()
local attachSoon

--- Hooks still to attach, by UFunction path. Empty once all are in place.
--- @type table<string, function>
local missing = {
    -- Grabbing the map opens it, letting go closes it.
    [MAP .. ":OnMapEvent"] = function(context)
        MapService.onMapEvent(Util.unwrapParam(context), "open")
    end,
    [MAP .. ":OnGripRelease"] = function()
        MapService.onClose()
    end,
    -- Any of the map's four tabs.
    [MAP .. ":SelectTab"] = function(context)
        MapService.onMapEvent(Util.unwrapParam(context), "SelectTab")
    end,
    -- The B button.
    [MAP .. ":ThumbUp"] = function(context)
        MapService.onPress(Util.unwrapParam(context))
    end,
    -- The game redraws the page and hides every marker on it.
    [PAGE .. ":UpdateMap"] = function()
        MapService.onRedraw()
    end,
    -- Not FireOnTideHappening: Fire* stash hooks have crashed on this UE4SS.
    [GAME_MODE .. ":OnTideFinished"] = function()
        MapService.onTide()
    end,
    [PLAYER .. ":ReceiveTick"] = function()
        Frame.tick()
        if attachSoon then
            ticksToTry = ticksToTry - 1
            if ticksToTry <= 0 then
                ticksToTry = TICKS_PER_TRY
                attachSoon()
            end
        end
    end,
}

--- Attach every missing hook whose function is in memory. Game thread only.
--- @return nil
local function attach()
    queued = false
    ActorSearch.attach()
    for path, callback in pairs(missing) do
        local ok, fn = pcall(StaticFindObject, path)
        if ok and Util.isValidUObject(fn) then
            local hooked, err = pcall(RegisterHook, path, callback)
            Log.debug("hook %s: %s", path, hooked and "ok" or tostring(err))
            missing[path] = nil -- also when it failed: trying again won't help
        end
    end
    if next(missing) == nil and attachSoon then
        attachSoon = nil
        Log.debug("all hooks attached")
    end
end

attachSoon = function()
    if not queued then
        queued = true
        ExecuteInGameThread(attach)
    end
end

--- Another level or zone was loaded: try again if something is missing.
--- @return nil
local function retry()
    if attachSoon then
        attachSoon()
    end
end

--- Give MapService the config and filter state, then attach the hooks.
--- @param config table merged config from ConfigStore.load
--- @param state { shown: boolean, category: string } from RuntimeStore.load
--- @return nil
function Hooks.bind(config, state)
    MapService.bind(config, state)

    --- A new world (main menu, base, loaded save): the old one is gone.
    --- @return nil
    local function onWorld()
        MapService.onLevelChange()
        retry()
    end
    pcall(RegisterLoadMapPostHook, onWorld)
    pcall(RegisterInitGameStatePostHook, onWorld)

    local ok = pcall(RegisterHook, ZONE_LOADED, function()
        MapService.onZoneLoaded()
        retry()
    end)
    Log.debug("hook %s: %s", ZONE_LOADED, ok and "ok" or "failed")
    retry()
end

return Hooks
