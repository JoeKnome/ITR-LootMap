--[[
  Loot pins on the local map (BP_Map_CurrentLevel_C).

  Pins are pooled: each refresh moves and recolors the ones that exist, makes
  more only when there aren't enough, and hides the rest. The pool belongs to
  one map actor, which owns the widgets.

  Placement MUST use UpdateMarker (level-relative). Direct RelativeLocation writes
  produce oversized / shelf-like pins — do not revive that approach.
]]

local Util = require("util")
local Colors = require("colors")

local Pins = {}

--- EMapMarker.MissionStart — solid ring (gallery pick).
local MARKER_MISSION_START = 10

--- Limits per frame. Making a pin costs far more than moving one.
local FRAME_MS = 1
local MOVES_PER_FRAME = 25
local MAKES_PER_FRAME = 4

--- @class PinSlot
--- @field widget any|nil UWidgetComponent, nil when it has to be made
--- @field shown boolean
--- @field kind string|nil loot kind it's colored for

--- @type PinSlot[]
local pool = {}

--- Name of the map the pool belongs to.
--- @type string|nil
local poolMap = nil

--- The drawing in progress, or nil.
--- @type table|nil
local draw = nil

--- Slot being worked on. Still set at the next step when UE4SS cut the last
--- one short on a dead widget, so that widget can be dropped untouched.
--- @type PinSlot|nil
local busySlot = nil

--- Pins made since the last level change (for the debug log).
local made = 0

--- Pins that turned out to be gone (for the debug log).
local lost = 0

--- Convert world location to level-relative coords for UpdateMarker.
--- @param center { X: number, Y: number, Z: number } the map's level center
--- @param world { X: number, Y: number, Z: number } world location
--- @return { X: number, Y: number, Z: number } level-relative vector
local function toLevelRelative(center, world)
    return { X = world.X - center.X, Y = world.Y - center.Y, Z = world.Z - center.Z }
end

--- Apply a color to the marker's image (img or Icon).
--- @param widget any UWidgetComponent from CreateMarker
--- @param color { R: number, G: number, B: number, A: number } linear tint
--- @return nil
local function tintWidget(widget, color)
    pcall(function()
        local userWidget = widget:GetUserWidgetObject()
        if not Util.isValidUObject(userWidget) then
            return
        end
        local img = userWidget.img
        if not Util.isValidUObject(img) then
            img = userWidget.Icon
        end
        if Util.isValidUObject(img) then
            img:SetColorAndOpacity(color)
        end
    end)
end

--- Make a marker widget on the map.
--- @param map any BP_Map_CurrentLevel_C
--- @return any|nil UWidgetComponent
local function makeWidget(map)
    local out = {}
    local ok = pcall(function()
        map:CreateMarker(MARKER_MISSION_START, out)
    end)
    if ok and Util.isValidUObject(out.WidgetComponent) then
        made = made + 1
        return out.WidgetComponent
    end
    return nil
end

--- Drop the widget a cut-short step was working on.
--- @return nil
local function dropBusy()
    if busySlot then
        busySlot.widget, busySlot.shown, busySlot.kind = nil, false, nil
        busySlot = nil
        lost = lost + 1
    end
end

--- Whether a slot's widget can be used. A widget that's gone is dropped.
--- @param slot PinSlot
--- @return boolean
local function usable(slot)
    if slot.widget == nil then
        return false
    end
    if Util.isAlive(slot.widget) then
        return true
    end
    slot.widget, slot.shown, slot.kind = nil, false, nil
    lost = lost + 1
    return false
end

--- Hide a slot's pin.
--- @param slot PinSlot
--- @return nil
local function hide(slot)
    if not slot.shown or not usable(slot) then
        return
    end
    slot.shown = false
    busySlot = slot
    pcall(function()
        slot.widget:SetHiddenInGame(true, true)
    end)
    busySlot = nil
end

--- Put a slot's pin on the map, making its widget if needed.
--- @param slot PinSlot
--- @param pin table from Loot.pinsFor
--- @return nil
local function show(slot, pin)
    if not usable(slot) then
        slot.widget = makeWidget(draw.map)
        if not slot.widget then
            return
        end
    end
    busySlot = slot
    -- Always show and place it, because the game hides markers when the map opens.
    slot.shown = true
    pcall(function()
        slot.widget:SetHiddenInGame(false, true)
    end)
    pcall(function()
        draw.map:UpdateMarker(slot.widget, MARKER_MISSION_START, toLevelRelative(draw.center, pin.world), draw.scale)
    end)
    if slot.kind ~= pin.kind then
        tintWidget(slot.widget, Colors.tintFromRgb255(draw.types[pin.kind].color))
        slot.kind = pin.kind
    end
    busySlot = nil
end

--- Start drawing a list of pins, replacing what's on the map.
--- @param map any valid BP_Map_CurrentLevel_C
--- @param mapName string|nil its full name
--- @param config table merged config (pinScale, types[].color)
--- @param list table[] from Loot.pinsFor
--- @return nil
function Pins.begin(map, mapName, config, list)
    if mapName ~= poolMap then
        Pins.forget()
        poolMap = mapName
    end
    draw = {
        map = map,
        center = Util.vec3(map.levelCenterLocation),
        types = config.types,
        scale = tonumber(config.pinScale) or 0.4,
        list = list,
        next = 1,
    }
end

--- Do one frame's share of the drawing. Call until it returns true.
--- @return boolean done
function Pins.step()
    dropBusy()
    if not draw then
        return true
    end
    local moreMoves = Util.budget(FRAME_MS, MOVES_PER_FRAME)
    local makes = 0
    local last = math.max(#draw.list, #pool)
    while draw.next <= last do
        local i = draw.next
        local pin, slot = draw.list[i], pool[i]
        if pin and not (slot and slot.widget) then
            if makes >= MAKES_PER_FRAME then
                return false
            end
            makes = makes + 1
        end
        if not moreMoves() then
            return false
        end
        draw.next = i + 1 -- first, so a cut-short frame moves on
        if pin then
            if not slot then
                slot = { widget = nil, shown = false, kind = nil }
                pool[i] = slot
            end
            show(slot, pin)
        else
            hide(slot)
        end
    end
    draw = nil
    return true
end

--- Forget every pin without touching it: its map is gone.
--- @return nil
function Pins.forget()
    pool, poolMap, draw, busySlot = {}, nil, nil, nil
    made, lost = 0, 0
end

--- Pool numbers for the debug log.
--- @return integer size pins in the pool
--- @return integer made pins made since the last level change
--- @return integer lost pins that turned out to be gone
function Pins.stats()
    return #pool, made, lost
end

return Pins
