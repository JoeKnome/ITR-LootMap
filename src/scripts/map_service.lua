--[[
  Hub detection + deferred local-map resync (VR-friendly).
]]

local UEHelpers = require("UEHelpers")
local Util = require("util")
local Pins = require("pins")
local Loot = require("loot")
local Visibility = require("visibility")

local MapService = {}

-- Tab/open must land after HideMarkers, but stay snappy in VR.
local MAP_UI_RESYNC_DELAY_MS = 40
local THUMB_RESYNC_DELAY_MS = 40

local busy = false
local pendingToken = 0
local lastUiScheduleMs = 0
local UI_SCHEDULE_DEBOUNCE_MS = 100

local function nameHasHub(s)
    return type(s) == "string" and string.find(s, "Hub", 1, true) ~= nil
end

--- True when the player is at the hub / base (not a Radius zone).
--- Prefers Level.Zone.* map tags as "in zone"; otherwise looks for Hub in world/map names.
--- @return boolean
function MapService.isHubWorld()
    local map = Pins.getCurrentMap()
    if Util.isValidUObject(map) then
        local tag = Util.tagToString(map.MapLevelTag)
        -- Field maps use Level.Zone.<Name> (Buffer, Castle, …).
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
        -- Streaming: persistent name may be the project; outer levels often include L_Hub.
        if nameHasHub(worldName) then
            return true
        end
    end

    return false
end

--- @param config table
--- @param state table
--- @param source string
function MapService.resync(config, state, source)
    if busy then
        return
    end
    busy = true
    ExecuteInGameThread(function()
        local ok, err = pcall(function()
            Pins.clear()

            if MapService.isHubWorld() then
                print(string.format("[LootMap] skip pins (hub) [%s]\n", tostring(source)))
                return
            end

            local active = Visibility.activeTypes(config, state)
            if #active == 0 then
                print(string.format("[LootMap] pins hidden [%s]\n", tostring(source)))
                return
            end

            local pinList = Loot.collect(active)
            local placed = Pins.apply(config, pinList)
            print(string.format(
                "[LootMap] placed %d pins (%s) [%s]\n",
                placed,
                table.concat(active, ","),
                tostring(source)
            ))
        end)
        if not ok then
            print(string.format("[LootMap] resync error: %s\n", tostring(err)))
        end
        busy = false
    end)
end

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

--- After map open / local tab — wait for HideMarkers to finish.
--- @param config table
--- @param state table
--- @param source string
function MapService.scheduleUiResync(config, state, source)
    local t = Util.nowMs()
    if (t - lastUiScheduleMs) < UI_SCHEDULE_DEBOUNCE_MS then
        return
    end
    lastUiScheduleMs = t
    schedule(config, state, "ui:" .. source, MAP_UI_RESYNC_DELAY_MS)
end

--- After thumb visibility change — snappy redraw of current filter.
--- @param config table
--- @param state table
--- @param source string
function MapService.scheduleThumbResync(config, state, source)
    schedule(config, state, "thumb:" .. source, THUMB_RESYNC_DELAY_MS)
end

--- @deprecated use scheduleUiResync
function MapService.scheduleResync(config, state, source)
    MapService.scheduleUiResync(config, state, source)
end

function MapService.clearPins()
    Pins.clear()
end

return MapService
