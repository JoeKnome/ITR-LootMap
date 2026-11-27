--[[
  Create / tint / place / clear loot markers on BP_Map_CurrentLevel_C.

  Placement MUST use UpdateMarker (level-relative). Direct RelativeLocation writes
  produce oversized / shelf-like pins — do not revive that approach.
]]

local Util = require("util")
local Colors = require("colors")

local Pins = {}

local MARKER_MISSION_START = 10 -- EMapMarker.MissionStart

--- @type any[]
local applied = {}

local function getCurrentMap()
    local best = nil
    Util.foreachFound("BP_Map_CurrentLevel_C", function(map)
        if not best then
            best = map
        end
    end)
    return best
end

local function toLevelRelative(map, world)
    local c = Util.vec3(map.levelCenterLocation)
    return {
        X = world.X - c.X,
        Y = world.Y - c.Y,
        Z = world.Z - c.Z,
    }
end

local function tintWidget(widget, color)
    local ok, userWidget = pcall(function()
        return widget:GetUserWidgetObject()
    end)
    if not (ok and Util.isValidUObject(userWidget)) then
        return nil, nil
    end
    local img = userWidget.img
    if not Util.isValidUObject(img) then
        img = userWidget.Icon
    end
    if Util.isValidUObject(img) and color then
        pcall(function()
            img:SetColorAndOpacity(color)
        end)
    end
    return userWidget, img
end

local function createMarkerOnMap(map, markerType)
    local out = {}
    local ok = pcall(function()
        map:CreateMarker(markerType, out)
    end)
    if ok and Util.isValidUObject(out.WidgetComponent) then
        return out.WidgetComponent
    end
    return nil
end

local function forceShow(widget)
    pcall(function()
        widget:SetHiddenInGame(false, true)
    end)
end

local function forceHide(widget)
    pcall(function()
        widget:SetHiddenInGame(true, true)
    end)
end

--- Probe MissionStart baked tint once (or use config override).
--- @param map any
--- @param config table
function Pins.ensureColorIntrinsic(map, config)
    if Colors.hasIntrinsic() then
        return
    end
    if config.missionStartIntrinsicRgb then
        Colors.setIntrinsicFromRgb255(config.missionStartIntrinsicRgb)
        return
    end
    if not Util.isValidUObject(map) then
        return
    end
    local widget = createMarkerOnMap(map, MARKER_MISSION_START)
    if not widget then
        return
    end
    forceShow(widget)
    local _, img = tintWidget(widget, nil)
    if img then
        Colors.captureIntrinsicFromImage(img)
    end
    forceHide(widget)
end

--- @param map any
--- @param world { X: number, Y: number, Z: number }
--- @param rgb { R: number, G: number, B: number }
--- @param scale number
--- @return boolean
local function placeOne(map, world, rgb, scale)
    local relative = toLevelRelative(map, world)
    local widget = createMarkerOnMap(map, MARKER_MISSION_START)
    if not widget then
        return false
    end
    forceShow(widget)
    local ok = pcall(function()
        map:UpdateMarker(widget, MARKER_MISSION_START, relative, scale)
    end)
    if not ok then
        forceHide(widget)
        return false
    end
    local tint = Colors.compensatedTint(rgb)
    tintWidget(widget, tint)
    table.insert(applied, widget)
    return true
end

function Pins.clear()
    for _, widget in ipairs(applied) do
        if Util.isValidUObject(widget) then
            forceHide(widget)
        end
    end
    applied = {}
end

--- @param config table
--- @param pinList table[] from Loot.collect
--- @return integer placed count, string|nil skipReason
function Pins.apply(config, pinList)
    Pins.clear()
    local map = getCurrentMap()
    if not Util.isValidUObject(map) then
        return 0, "no-current-map"
    end

    Pins.ensureColorIntrinsic(map, config)

    local scale = tonumber(config.pinScale) or 0.4
    local placed = 0
    for _, pin in ipairs(pinList) do
        local typeCfg = config.types[pin.kind]
        if typeCfg and pin.world then
            if placeOne(map, pin.world, typeCfg.color, scale) then
                placed = placed + 1
            end
        end
    end
    return placed, nil
end

function Pins.getCurrentMap()
    return getCurrentMap()
end

return Pins
