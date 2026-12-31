--[[
  Refreshes the local map: what is in the zone, which pins to draw, the label.

  A refresh is one job that runs a small step per frame on the game thread
  (see frame.lua). The hooks only note what happened and return.

    wait    let the game finish opening the map (it hides markers itself)
    search  find chests and items, unless a recent search is still kept (loot.lua)
    sort    keep the items that are loot
    check   see which of it is still lying around
    cycle   apply B presses, skipping kinds that aren't in the zone
    draw    move, make and hide pins
    label   update the filter label
    save    remember the filter
]]

local Util = require("util")
local Log = require("log")
local Frame = require("frame")
local Pins = require("pins")
local Loot = require("loot")
local ActorSearch = require("actor_search")
local Visibility = require("visibility")
local FilterLabel = require("filter_label")
local RuntimeStore = require("runtime_store")

local MapService = {}

--- Wait after the map opens or changes tab (ms).
local SETTLE_MS = 40

--- Events this soon after a search reuse it: opening the map fires several.
local EVENT_REUSE_MS = 2000

--- A B press this soon after a search reuses it. After that, actors the mod
--- still holds may have been freed by the game.
local PRESS_REUSE_MS = 15000

--- Ignore a second B event this soon after the first (ms): one press can fire
--- on both the map and its parent class.
local PRESS_DEBOUNCE_MS = 50

--- @type table|nil merged player config
local config = nil

--- @type { shown: boolean, category: string }|nil
local state = nil

--- The handheld map being used, from the hooks' own context. Nil when closed.
--- @type any|nil
local handheld = nil

--- The refresh in progress, or nil.
--- @type table|nil
local refresh = nil

--- Time of the last accepted B press.
local lastPressMs = -math.huge

--- True if string contains "Hub" (case-sensitive substring).
--- @param s any
--- @return boolean
local function nameHasHub(s)
    return type(s) == "string" and string.find(s, "Hub", 1, true) ~= nil
end

--- Whether the map shows the hub / base rather than a Radius zone.
--- @param map any valid BP_Map_CurrentLevel_C
--- @param mapName string|nil its full name
--- @return boolean
local function isHub(map, mapName)
    local tag = Util.tagToString(map.MapLevelTag)
    if string.find(tag, "Level.Zone.", 1, true) == 1 then
        return false
    end
    if nameHasHub(tag) or nameHasHub(mapName) then
        return true
    end
    local worldName = nil
    pcall(function()
        local world = map:GetWorld()
        worldName = Util.isValidUObject(world) and world:GetFullName() or nil
    end)
    return nameHasHub(worldName)
end

--- The local map page of the handheld map in use.
--- @return any|nil BP_Map_CurrentLevel_C
local function currentMap()
    if not Util.isAlive(handheld) then
        return nil
    end
    local ok, map = pcall(function()
        return handheld.mapCurrent
    end)
    return ok and Util.isAlive(map) and map or nil
end

--- Whether the map is open on the local map tab. The game runs that page's tick
--- only then.
--- @param map any valid BP_Map_CurrentLevel_C
--- @return boolean
local function onLocalTab(map)
    local ok, ticking = pcall(function()
        return map:IsActorTickEnabled()
    end)
    return not ok or ticking ~= false
end

--- Phases by name. Each does one frame's work and returns the next phase, its
--- own name to continue next frame, or nil when the refresh is done.
--- @type table<string, fun(r: table): string|nil>
local PHASES = {
    wait = function(r)
        if Util.nowMs() < r.at then
            return "wait"
        end
        r.map = currentMap()
        if not r.map then
            Log.debug("no local map [%s]", r.source)
            return nil
        end
        if r.source ~= "open" and r.presses == 0 and not onLocalTab(r.map) then
            Log.debug("another tab")
            return nil
        end
        pcall(function()
            r.mapName = r.map:GetFullName()
        end)
        r.hub = isHub(r.map, r.mapName)
        if r.hub then
            return "cycle"
        end
        if not state.shown and r.presses == 0 then
            return "draw"
        end
        return "search"
    end,

    search = function(r)
        return Loot.search(config, r.map) and "sort" or "search"
    end,

    sort = function(_)
        if Loot.sort() then
            Loot.beginCheck()
            return "check"
        end
        return "sort"
    end,

    check = function(_)
        return Loot.check(config) and "cycle" or "check"
    end,

    cycle = function(r)
        while r.presses > 0 do
            r.presses = r.presses - 1
            r.save = true
            -- The base isn't scanned, so there every kind stays in the cycle.
            Visibility.cycleForward(config, state, not r.hub and Loot.presentKinds() or nil)
        end
        return "draw"
    end,

    draw = function(r)
        if not r.drawing then
            local kinds = r.hub and {} or Visibility.activeTypes(config, state)
            r.list = Loot.pinsFor(kinds)
            Pins.begin(r.map, r.mapName, config, r.list)
            r.drawing = true
        end
        return Pins.step() and "label" or "draw"
    end,

    label = function(r)
        r.phase = "save" -- first, so a cut-short label doesn't run again
        FilterLabel.sync(config, state, r.map, r.mapName)
        return "save"
    end,

    save = function(r)
        if r.save then
            RuntimeStore.save(state)
        end
        return nil
    end,
}

--- One line per refresh: what it did and how long each kind of step took.
--- @param r table the finished refresh
--- @return nil
local function report(r)
    local slowest = {}
    for _, phase in ipairs({ "wait", "search", "sort", "check", "cycle", "draw", "label", "save" }) do
        if r.slowest[phase] then
            table.insert(slowest, string.format("%s %.0f", phase, r.slowest[phase] * 1000))
        end
    end
    local size, made, lost = Pins.stats()
    Log.debug(
        "TIMING refresh [%s] filter=%s pins=%d frames=%d; longest frame in ms: %s; tracked %d, pool %d, pins made so far %d, lost %d, game searches %d",
        r.source, state.shown and state.category or "hidden", r.list and #r.list or 0, r.frames,
        table.concat(slowest, ", "), Loot.trackedCount(), size, made, lost, ActorSearch.gameCalls()
    )
end

--- One frame of the refresh in progress.
--- @return boolean more
local function step()
    local r = refresh
    if not r then
        return false
    end
    local phase, began = r.phase, os.clock()
    r.frames = r.frames + 1
    r.phase = PHASES[phase](r)
    r.slowest[phase] = math.max(r.slowest[phase] or 0, os.clock() - began)
    if r.phase == nil then
        report(r)
        refresh = nil
        return false
    end
    return true
end

--- Start a refresh, or restart the one in progress. A search that is still
--- running or recent is kept, so a burst of events doesn't search again.
--- @param source string log label
--- @param delayMs number wait before the first step
--- @param presses integer B presses to add
--- @return nil
local function start(source, delayMs, presses)
    local before = refresh
    refresh = {
        source = source,
        phase = "wait",
        at = Util.nowMs() + delayMs,
        presses = presses + (before and before.presses or 0),
        save = before and before.save or false,
        frames = 0,
        slowest = {},
    }
    Frame.run(step)
end

--- Drop the last search if it's too old to reuse.
--- @param maxAge number milliseconds
--- @return nil
local function dropOldSearch(maxAge)
    local age = Loot.age()
    if age and age > maxAge then
        Loot.forget()
    end
end

--- Set the config and filter state. Call once at startup.
--- @param playerConfig table merged config
--- @param visibility { shown: boolean, category: string }
--- @return nil
function MapService.bind(playerConfig, visibility)
    config, state = playerConfig, visibility
    Visibility.dropDisabled(config, state)
end

--- The map was opened, changed tab or updated: refresh it.
--- @param map any handheld map actor from the hook
--- @param source string event name for the log
--- @return nil
function MapService.onMapEvent(map, source)
    handheld = map
    dropOldSearch(EVENT_REUSE_MS)
    start(source, SETTLE_MS, 0)
end

--- The B button was pressed on the map: next filter.
--- @param map any handheld map actor from the hook
--- @return nil
function MapService.onPress(map)
    local now = Util.nowMs()
    if now - lastPressMs < PRESS_DEBOUNCE_MS then
        return
    end
    lastPressMs = now
    handheld = map
    dropOldSearch(PRESS_REUSE_MS)
    start("B", 0, 1)
end

--- The map was closed: let go of the zone's actors. The game hides the pins and
--- the label together with the page.
--- @return nil
function MapService.onClose()
    local r = refresh
    if r and (r.save or r.presses > 0) then
        for _ = 1, r.presses do
            Visibility.cycleForward(config, state, nil)
        end
        RuntimeStore.save(state)
    end
    Frame.stop()
    refresh, handheld = nil, nil
    Loot.forget()
    Log.debug("map closed")
end

--- The game redrew the local page and hid every marker on it. It also does so
--- on mission events while the map is open; the pins only need drawing again.
--- @return nil
function MapService.onRedraw()
    if handheld ~= nil then
        dropOldSearch(PRESS_REUSE_MS)
        start("redraw", SETTLE_MS, 0)
    end
end

--- Another zone finished loading. The map and its pins stay, the loot doesn't.
--- @return nil
function MapService.onZoneLoaded()
    Loot.forget()
    if handheld ~= nil then
        start("zone", SETTLE_MS, 0)
    end
end

--- A tide passed: chests are refilled. Refreshes the map if it's open.
--- @return nil
function MapService.onTide()
    Loot.resetSession()
    if handheld ~= nil then
        start("tide", SETTLE_MS, 0)
    end
end

--- The level changed: every actor is gone, so forget them all untouched.
--- @return nil
function MapService.onLevelChange()
    Frame.stop()
    refresh, handheld = nil, nil
    Loot.resetSession()
    Pins.forget()
    FilterLabel.forget()
end

return MapService
