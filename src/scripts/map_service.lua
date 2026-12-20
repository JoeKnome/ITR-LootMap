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

--- Delay before placing pins after map UI or thumb filter change (ms).
local RESYNC_DELAY_MS = 40

--- True while a resync is running on the game thread.
local busy = false

--- Bumped when a resync starts and again when it finishes.
--- The abort watchdog no-ops when the generation moved on.
local resyncGeneration = 0

--- True while the one-shot post-abort recovery resync is being entered.
local recoverArmed = false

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
--- Arms a deferred watchdog before any pin work. A UE4SS nullptr member call
--- (SetHiddenInGame on a dead marker) aborts this callback despite pcall, which
--- would otherwise leave busy true and skip every later resync until reload.
--- If that happens, the watchdog clears the latch and retries the resync once.
--- @param config table merged config
--- @param state { shown: boolean, category: string } visibility state
--- @param source string log label (e.g. "ui:SelectTab", "thumb:cycle")
--- @return nil
function MapService.resync(config, state, source)
    if busy then
        return
    end
    busy = true
    local mayRecover = not recoverArmed
    ExecuteInGameThread(function()
        resyncGeneration = resyncGeneration + 1
        local myGeneration = resyncGeneration

        --- Clear busy and retry once when this callback did not finish.
        --- @return nil
        local function watchdog()
            if resyncGeneration ~= myGeneration then
                return
            end
            resyncGeneration = myGeneration + 1
            busy = false
            Log.debug("resync aborted [%s]", tostring(source))
            if mayRecover then
                recoverArmed = true
                MapService.resync(config, state, tostring(source) .. ":recover")
                recoverArmed = false
            end
        end

        if type(ExecuteWithDelay) == "function" then
            ExecuteWithDelay(0, watchdog)
        end

        local ok, err = pcall(function()
            -- Pins first. UE4SS hard Errors inside FilterLabel (even in pcall) can
            -- abort the rest of this game-thread callback — never run the label before pins.
            if MapService.isHubWorld() then
                Pins.clear()
                Log.debug("skip pins (hub) [%s]", tostring(source))
            else
                local active = Visibility.activeTypes(config, state)
                if #active == 0 then
                    Pins.clear()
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
        -- Invalidate the watchdog. A hard abort skips this and the delayed
        -- check treats the unchanged generation as "callback did not finish".
        resyncGeneration = resyncGeneration + 1
        busy = false
    end)
end

--- Schedule a delayed resync; newer schedules invalidate older tokens.
--- @param config table
--- @param state { shown: boolean, category: string }
--- @param source string log label prefix already applied by callers
--- @return nil
local function schedule(config, state, source)
    pendingToken = pendingToken + 1
    local token = pendingToken
    pcall(function()
        ExecuteWithDelay(RESYNC_DELAY_MS, function()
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
    schedule(config, state, "ui:" .. source)
end

--- Delayed resync after thumb filter change (no UI debounce).
--- @param config table
--- @param state { shown: boolean, category: string }
--- @param source string event name (e.g. "cycle")
--- @return nil
function MapService.scheduleThumbResync(config, state, source)
    schedule(config, state, "thumb:" .. source)
end

--- Hide all mod loot pins without a full loot scan.
--- @return nil
function MapService.clearPins()
    Pins.clear()
    FilterLabel.hide()
end

return MapService
