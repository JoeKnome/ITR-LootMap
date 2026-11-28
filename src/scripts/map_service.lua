--[[
  Hub detection + deferred local-map resync (VR-friendly).
]]

local UEHelpers = require("UEHelpers")
local Util = require("util")
local Log = require("log")
local Pins = require("pins")
local Loot = require("loot")
local Visibility = require("visibility")
local FilterLabel = require("filter_label")

local MapService = {}

--- Delay after map open / tab before placing pins (after game HideMarkers).
local MAP_UI_RESYNC_DELAY_MS = 40

--- Delay after thumb filter change before redraw.
local THUMB_RESYNC_DELAY_MS = 40

--- True while a resync is running on the game thread.
local busy = false

--- Monotonic token so only the latest scheduled resync runs.
local pendingToken = 0

--- Last UI schedule time (ms) for debounce.
local lastUiScheduleMs = 0

--- Minimum gap between UI-triggered scheduleUiResync calls.
local UI_SCHEDULE_DEBOUNCE_MS = 100

--- True if string contains "Hub" (case-sensitive substring).
--- @param s any
--- @return boolean
local function nameHasHub(s)
    return type(s) == "string" and string.find(s, "Hub", 1, true) ~= nil
end

--- True when the player is at the hub / base (not a Radius zone).
--- Prefers Level.Zone.* map tags as "in zone"; otherwise looks for Hub in names.
--- @return boolean
function MapService.isHubWorld()
    local map = Pins.getCurrentMap()
    if Util.isValidUObject(map) then
        local tag = Util.tagToString(map.MapLevelTag)
        if string.find(tag, "Level.Zone.", 1, true) == 1 then
            return false
        end
        if nameHasHub(tag) then
            return true
        end
        local mapName = ""
        pcall(function()
            mapName = map:GetFullName() or ""
        end)
        if nameHasHub(mapName) then
            return true
        end
    end

    local ok, world = pcall(function()
        return UEHelpers.GetWorld()
    end)
    if ok and Util.isValidUObject(world) then
        local worldName = ""
        pcall(function()
            worldName = world:GetName() or ""
        end)
        if worldName == "" then
            pcall(function()
                worldName = world:GetFullName() or ""
            end)
        end
        if nameHasHub(worldName) then
            return true
        end
    end

    return false
end

--- Clear and rebuild loot pins for the current visibility filter (game thread).
--- Skips hub worlds and respects hidden state. No-ops if already busy.
--- @param config table merged config
--- @param state { shown: boolean, category: string } visibility state
--- @param source string log label (e.g. "ui:SelectTab", "thumb:cycle")
--- @return nil
function MapService.resync(config, state, source)
    if busy then
        return
    end
    busy = true
    ExecuteInGameThread(function()
        local ok, err = pcall(function()
            Pins.clear()

            -- Pins first. UE4SS hard Errors inside FilterLabel (even in pcall) can
            -- abort the rest of this game-thread callback — never run the label before pins.
            if MapService.isHubWorld() then
                Log.debug("skip pins (hub) [%s]", tostring(source))
            else
                local active = Visibility.activeTypes(config, state)
                if #active == 0 then
                    Log.debug("pins hidden [%s]", tostring(source))
                else
                    local pinList = Loot.collect(active)
                    local placed = Pins.apply(config, pinList)
                    Log.debug(
                        "placed %d pins (%s) [%s]",
                        placed,
                        table.concat(active, ","),
                        tostring(source)
                    )
                end
            end

            local labelOk, labelErr = pcall(FilterLabel.sync, config, state)
            if not labelOk then
                Log.debug("filter label sync error: %s", tostring(labelErr))
            end
        end)
        if not ok then
            Log.debug("resync error: %s", tostring(err))
        end
        busy = false
    end)
end

--- Schedule a delayed resync; newer schedules invalidate older tokens.
--- @param config table
--- @param state { shown: boolean, category: string }
--- @param source string log label prefix already applied by callers
--- @param delayMs integer delay before resync
--- @return nil
local function schedule(config, state, source, delayMs)
    pendingToken = pendingToken + 1
    local token = pendingToken
    pcall(function()
        ExecuteWithDelay(delayMs, function()
            if token ~= pendingToken then
                return
            end
            MapService.resync(config, state, source)
        end)
    end)
end

--- Debounced delayed resync after map open / local tab (waits for HideMarkers).
--- @param config table
--- @param state { shown: boolean, category: string }
--- @param source string event name (Inspect/open, OnMapEvent, SelectTab)
--- @return nil
function MapService.scheduleUiResync(config, state, source)
    local t = Util.nowMs()
    if (t - lastUiScheduleMs) < UI_SCHEDULE_DEBOUNCE_MS then
        return
    end
    lastUiScheduleMs = t
    schedule(config, state, "ui:" .. source, MAP_UI_RESYNC_DELAY_MS)
end

--- Delayed resync after thumb filter change (snappy redraw).
--- @param config table
--- @param state { shown: boolean, category: string }
--- @param source string event name (e.g. "cycle")
--- @return nil
function MapService.scheduleThumbResync(config, state, source)
    schedule(config, state, "thumb:" .. source, THUMB_RESYNC_DELAY_MS)
end

--- Alias for scheduleUiResync (older call sites).
--- @param config table
--- @param state { shown: boolean, category: string }
--- @param source string
--- @return nil
function MapService.scheduleResync(config, state, source)
    MapService.scheduleUiResync(config, state, source)
end

--- Hide all mod loot pins without a full loot scan.
--- @return nil
function MapService.clearPins()
    Pins.clear()
    FilterLabel.hide()
end

return MapService
