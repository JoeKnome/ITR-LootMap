--[[
  Create / tint / place / clear loot markers on BP_Map_CurrentLevel_C.

  Placement MUST use UpdateMarker (level-relative). Direct RelativeLocation writes
  produce oversized / shelf-like pins — do not revive that approach.
]]

local Util = require("util")
local Colors = require("colors")

local Pins = {}

--- EMapMarker.MissionStart — solid ring (gallery pick).
local MARKER_MISSION_START = 10

--- Widget components created by this mod; cleared/hidden on resync.
--- @type any[]
local applied = {}

--- Find the first BP_Map_CurrentLevel_C instance (handheld local map).
--- @return any|nil map actor
local function getCurrentMap()
    local best = nil
    Util.foreachFound("BP_Map_CurrentLevel_C", function(map)
        if not best then
            best = map
        end
    end)
    return best
end

--- Convert world location to level-relative coords for UpdateMarker.
--- @param map any BP_Map_CurrentLevel_C
--- @param world { X: number, Y: number, Z: number } world location
--- @return { X: number, Y: number, Z: number } level-relative vector
local function toLevelRelative(map, world)
    local c = Util.vec3(map.levelCenterLocation)
    return {
        X = world.X - c.X,
        Y = world.Y - c.Y,
        Z = world.Z - c.Z,
    }
end

--- Apply LinearColor tint to the marker widget image (img or Icon).
--- @param widget any UWidgetComponent from CreateMarker
--- @param color { R: number, G: number, B: number, A: number }|nil linear tint
--- @return any|nil userWidget
--- @return any|nil img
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

--- Create a marker widget on the map via CreateMarker.
--- @param map any BP_Map_Level / CurrentLevel
--- @param markerType integer EMapMarker value
--- @return any|nil WidgetComponent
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

--- Force a marker widget visible in-game.
--- @param widget any UWidgetComponent
--- @return nil
local function forceShow(widget)
    pcall(function()
        widget:SetHiddenInGame(false, true)
    end)
end

--- Force a marker widget hidden in-game (does not destroy the component).
--- @param widget any UWidgetComponent
--- @return nil
local function forceHide(widget)
    pcall(function()
        widget:SetHiddenInGame(true, true)
    end)
end

--- Create, place (UpdateMarker), tint, and track one loot pin.
--- @param map any BP_Map_CurrentLevel_C
--- @param world { X: number, Y: number, Z: number } world location
--- @param rgb { R: number, G: number, B: number } authoring RGB 0–255
--- @param scale number UpdateMarker ScaleMultiplier
--- @return boolean true if placed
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
    tintWidget(widget, Colors.tintFromRgb255(rgb))
    table.insert(applied, widget)
    return true
end

--- Hide all tracked loot pins and clear the applied list.
--- @return nil
function Pins.clear()
    for _, widget in ipairs(applied) do
        if Util.isValidUObject(widget) then
            forceHide(widget)
        end
    end
    applied = {}
end

--- Clear existing loot pins and place pinList on the current local map.
--- @param config table merged config (pinScale, types[].color)
--- @param pinList table[] from Loot.collect
--- @return integer placed count
--- @return string|nil skipReason when zero pins due to missing map
function Pins.apply(config, pinList)
    Pins.clear()
    local map = getCurrentMap()
    if not Util.isValidUObject(map) then
        return 0, "no-current-map"
    end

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

--- Public accessor for the current local map actor.
--- @return any|nil BP_Map_CurrentLevel_C
function Pins.getCurrentMap()
    return getCurrentMap()
end

return Pins
