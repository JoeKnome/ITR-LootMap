--[[
  Filter label on the paper map ("LootMap: Guns").

  It's one of the game's own gate markers with its icon hidden, because those
  can show any text. The text stays black: the marker ignores color settings.
  A label that fails never affects the pins, which are drawn first.
]]

local Util = require("util")
local Log = require("log")

local FilterLabel = {}

--- EMapMarker.GatePosition: Setup(Text, IconAngle, IconColor).
local MARKER_GATE = 41

--- Icon color for Setup (required argument; the icon is hidden).
local ICON_COLOR = { R = 0, G = 0, B = 0, A = 1 }

--- Size of the label's drawing area in pixels.
local DRAW_SIZE = { X = 420, Y = 48 }

--- Scale on the paper, tuned in game. Negative Y, or the text is mirrored.
local SCALE = { X = 0.04, Y = -0.04, Z = 0.04 }

--- Flat on the paper, text upright.
local ROTATION = { Pitch = -90, Yaw = 0, Roll = 0 }

--- Height above the paper.
local HEIGHT = 0.5

--- The label's center sits at its position.
local PIVOT = { X = 0.5, Y = 0.5 }

--- @type table<string, string>
local CATEGORY_LABELS = {
    all = "All",
    chests = "Chests",
    guns = "Guns",
    valuables = "Valuables",
    artifacts = "Artifacts",
    collectibles = "Collectibles",
}

--- The label's UWidgetComponent, or nil.
--- @type any|nil
local component = nil

--- The marker's user widget, which shows the text.
--- @type any|nil
local widget = nil

--- Name of the map the label was made on, also when making it failed, so a map
--- that can't have one doesn't get a new marker on every refresh.
--- @type string|nil
local labelMap = nil

--- True while the label is being updated. Still true at the next update when
--- UE4SS cut the last one short on a dead object, so that one can be dropped.
local touching = false

--- Make the label on a map.
--- @param map any valid BP_Map_CurrentLevel_C
--- @return nil
local function make(map)
    local out = {}
    pcall(function()
        map:CreateMarker(MARKER_GATE, out)
    end)
    local made = out.WidgetComponent
    if not Util.isValidUObject(made) then
        Log.debug("filter label: no marker")
        return
    end
    local ok, userWidget = pcall(function()
        return made:GetUserWidgetObject()
    end)
    if not ok or not Util.isValidUObject(userWidget) then
        Log.debug("filter label: marker has no widget")
        return
    end
    component, widget = made, userWidget
    for _, field in ipairs({ "img", "Icon", "GateIcon", "Image" }) do
        pcall(function()
            local art = userWidget[field]
            if Util.isValidUObject(art) then
                art:SetVisibility(1) -- Collapsed
            end
        end)
    end
    pcall(function()
        made:SetWidgetSpace(0)
        made:SetTwoSided(true)
        made:SetDrawAtDesiredSize(false)
        made:SetDrawSize(DRAW_SIZE)
        made:SetPivot(PIVOT)
    end)
    Log.debug("filter label: made")
end

--- Label text for the current filter.
--- @param state { shown: boolean, category: string|nil }|nil
--- @return string e.g. "LootMap: Chests"
function FilterLabel.displayText(state)
    if not state or not state.shown then
        return "LootMap: Hidden"
    end
    return "LootMap: " .. (CATEGORY_LABELS[state.category or "all"] or CATEGORY_LABELS.all)
end

--- Show the label with the current filter, making it if needed.
--- @param config table merged config (filterLabel.x/y)
--- @param state { shown: boolean, category: string|nil }|nil
--- @param map any valid BP_Map_CurrentLevel_C
--- @param mapName string|nil its full name
--- @return nil
function FilterLabel.sync(config, state, map, mapName)
    if touching or labelMap ~= mapName then
        FilterLabel.forget() -- cut short last time, or its map is gone
    end
    touching = true
    if component and not (Util.isAlive(component) and Util.isAlive(widget)) then
        component, widget, labelMap = nil, nil, nil
    end
    if labelMap == nil then
        labelMap = mapName
        make(map)
    end
    if component then
        -- Placed every time: the marker is the game's own and it may move it.
        pcall(function()
            local at = { X = config.filterLabel.x, Y = config.filterLabel.y, Z = HEIGHT }
            component:K2_SetRelativeLocation(at, false, {}, false)
            component:K2_SetRelativeRotation(ROTATION, false, {}, false)
            component:SetRelativeScale3D(SCALE)
        end)
        pcall(function()
            widget:Setup(FText(FilterLabel.displayText(state)), 0, ICON_COLOR)
        end)
        pcall(function()
            component:SetHiddenInGame(false, true)
        end)
    end
    touching = false
end

--- Forget the label without touching it: its map is gone.
--- @return nil
function FilterLabel.forget()
    component, widget, labelMap, touching = nil, nil, nil, false
end

return FilterLabel
