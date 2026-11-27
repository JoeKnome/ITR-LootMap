--[[
  Hub detection + deferred local-map resync (VR-friendly).
]]

local UEHelpers = require("UEHelpers")
local Util = require("util")
local Pins = require("pins")
local Loot = require("loot")
local Visibility = require("visibility")

local MapService = {}

local MAP_RESYNC_DELAY_MS = 80
local VR_DEBOUNCE_MS = 200

local busy = false
local lastTriggerMs = 0
local pendingToken = 0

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

--- Debounced delayed resync after map open / tab / loot events.
--- @param config table
--- @param state table
--- @param source string
function MapService.scheduleResync(config, state, source)
    local t = Util.nowMs()
    if (t - lastTriggerMs) < VR_DEBOUNCE_MS then
        return
    end
    lastTriggerMs = t
    pendingToken = pendingToken + 1
    local token = pendingToken
    pcall(function()
        ExecuteWithDelay(MAP_RESYNC_DELAY_MS, function()
            if token ~= pendingToken then
                return
            end
            MapService.resync(config, state, "auto:" .. source)
        end)
    end)
end

function MapService.clearPins()
    Pins.clear()
end

return MapService
