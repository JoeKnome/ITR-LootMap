--[[
  Paper-map filter category label.

  Strategy: CreateMarker GatePosition + Setup(Text, …) for visible text (Hint SetText
  fallback). Stock Gate/Hint text stays black — color APIs are visual no-ops on this
  widget; we do not attempt to tint or fade it.

  Soft-fails — never affects loot pins. Label sync runs AFTER pins in MapService.
]]

local Util = require("util")
local Log = require("log")

local FilterLabel = {}

--- EMapMarker.GatePosition — Setup(Text, IconAngle, IconColor); text color is ignored.
local MARKER_GATE = 41

--- Dummy IconColor for Gate Setup (required arg; does not change glyph color).
local SETUP_ICON_COLOR = { R = 0, G = 0, B = 0, A = 1 }

--- EMapMarker.MissionHint — SetText fallback (proven visible earlier).
local MARKER_HINT = 13

--- Which CreateMarker type we successfully bound this session.
--- @type integer|nil
local activeMarkerType = nil

--- Label widget-component draw size in Slate pixels.
local DRAW_SIZE = { X = 420, Y = 48 }

--- Uniform relative scale (paper units). Locked after in-game tuning.
local LABEL_SCALE = 0.04

--- Negative Y flips text horizontally on the paper (+Y = right).
local LABEL_SCALE_X = LABEL_SCALE
local LABEL_SCALE_Y = -LABEL_SCALE
local LABEL_SCALE_Z = LABEL_SCALE

--- Relative Z lift above the paper plane.
local LABEL_Z = 0.5

--- Paper-plane rotation (local +Z → paper +X / up).
local LABEL_ROTATION = { Pitch = -90, Yaw = 0, Roll = 0 }

--- WidgetComponent pivot (stock text remains center-justified inside the draw box).
local LABEL_PIVOT = { X = 0.5, Y = 0.5 }

--- Milliseconds to wait after a failed construct before retrying on the same map.
local FAILURE_COOLDOWN_MS = 10000

--- Title-case names for runtime category keys.
local CATEGORY_LABELS = {
    all = "All",
    chests = "Chests",
    guns = "Guns",
    valuables = "Valuables",
    artifacts = "Artifacts",
}

--- @type any|nil UWidgetComponent from CreateMarker
local component = nil

--- @type any|nil marker UserWidget (GatePosition / Hint)
local labelWidget = nil

--- @type string|nil identity key (GetFullName) of the map we built on
local attachedMapKey = nil

--- @type string|nil map key of the last failed construct (for cooldown)
local failedMapKey = nil

--- @type number os.clock-based ms of the last failed construct
local failedAtMs = 0

--- Build an FName when supported, otherwise use the constructor's unnamed value.
--- @param value string requested object name
--- @return any FName or integer zero fallback
local function makeName(value)
    if type(FName) ~= "function" then
        return 0
    end
    local ok, name = pcall(FName, value)
    if ok then
        return name
    end
    return 0
end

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

--- Stable identity string for a map actor (userdata wrappers are not reliably ==).
--- @param map any BP_Map_CurrentLevel_C
--- @return string|nil GetFullName, or nil when unavailable
local function mapKey(map)
    local ok, full = pcall(function()
        return map:GetFullName()
    end)
    if ok and type(full) == "string" and full ~= "" then
        return full
    end
    return nil
end

--- Hide, destroy, and release references to the current label objects.
--- @return nil
local function destroyLabel()
    if Util.isValidUObject(component) then
        local target = component
        pcall(function()
            target:SetHiddenInGame(true, true)
        end)
        pcall(function()
            target:K2_DestroyComponent(target)
        end)
    end
    component = nil
    labelWidget = nil
    attachedMapKey = nil
    activeMarkerType = nil
end

--- Record a construct failure so resyncs do not retry (and spam logs) until cooldown expires.
--- @param key string|nil map identity key
--- @param reason string short failure description for the debug log
--- @return nil
local function markFailed(key, reason)
    failedMapKey = key
    failedAtMs = Util.nowMs()
    Log.debug("filter label: construct failed (%s); cooldown %dms", reason, FAILURE_COOLDOWN_MS)
    destroyLabel()
end

--- Obtain a registered, map-attached WidgetComponent via CreateMarker.
--- @param map any BP_Map_CurrentLevel_C
--- @param markerType integer EMapMarker value
--- @return any|nil UWidgetComponent
local function createMapComponent(map, markerType)
    local out = {}
    local ok, err = pcall(function()
        map:CreateMarker(markerType, out)
    end)
    if not ok then
        Log.debug("filter label: CreateMarker(%d) threw: %s", markerType, tostring(err))
        return nil
    end
    if not Util.isValidUObject(out.WidgetComponent) then
        Log.debug("filter label: CreateMarker(%d) returned no WidgetComponent", markerType)
        return nil
    end
    Log.debug("filter label: CreateMarker(%d) succeeded", markerType)
    return out.WidgetComponent
end

--- Collapse stock marker chrome (icon / img) so text dominates.
--- @param userWidget any UUserWidget
--- @return nil
local function collapseStockArt(userWidget)
    for _, field in ipairs({ "img", "Icon", "GateIcon", "Image" }) do
        pcall(function()
            local art = userWidget[field]
            if Util.isValidUObject(art) then
                art:SetVisibility(1) -- Collapsed
            end
        end)
    end
end

--- Resolve the marker UserWidget from a CreateMarker component.
--- @param comp any UWidgetComponent
--- @return any|nil UUserWidget
local function resolveUserWidget(comp)
    local userWidget = nil
    pcall(function()
        userWidget = comp:GetUserWidgetObject()
    end)
    if not Util.isValidUObject(userWidget) then
        return nil
    end
    Log.debug("filter label: resolved user widget %s", Util.shortClassName(userWidget))
    collapseStockArt(userWidget)
    return userWidget
end

--- Ensure the component is attached to the map root (CreateMarker usually already did this).
--- @param comp any UWidgetComponent
--- @param map any BP_Map_CurrentLevel_C
--- @return nil
local function ensureAttached(comp, map)
    local parent = nil
    pcall(function()
        parent = comp:GetAttachParent()
    end)
    if Util.isValidUObject(parent) then
        Log.debug("filter label: component already attached (CreateMarker-owned)")
        return
    end
    local root = nil
    pcall(function()
        root = map.RootComponent
        if not Util.isValidUObject(root) then
            root = map:GetRootComponent()
        end
    end)
    if not Util.isValidUObject(root) then
        return
    end
    pcall(function()
        comp:K2_AttachToComponent(root, makeName("None"), 0, 0, 0, false)
    end)
end

--- Build the label on map using GatePosition first, then MissionHint.
--- @param map any BP_Map_CurrentLevel_C
--- @param key string|nil identity key from mapKey(map)
--- @return boolean true when component and label widget are ready
local function ensureLabel(map, key)
    if Util.isValidUObject(component)
        and Util.isValidUObject(labelWidget)
        and key ~= nil
        and attachedMapKey == key then
        return true
    end

    destroyLabel()

    if key ~= nil and failedMapKey == key and (Util.nowMs() - failedAtMs) < FAILURE_COOLDOWN_MS then
        return false
    end

    local tried = { MARKER_GATE, MARKER_HINT }
    local newComponent = nil
    local markerType = nil
    for _, mt in ipairs(tried) do
        newComponent = createMapComponent(map, mt)
        if newComponent then
            markerType = mt
            break
        end
    end
    if not newComponent or not markerType then
        markFailed(key, "CreateMarker")
        return false
    end

    local uw = resolveUserWidget(newComponent)
    if not uw then
        markFailed(key, "user widget")
        pcall(function()
            newComponent:K2_DestroyComponent(newComponent)
        end)
        return false
    end

    component = newComponent
    labelWidget = uw
    attachedMapKey = key
    activeMarkerType = markerType
    failedMapKey = nil

    ensureAttached(newComponent, map)

    pcall(function()
        newComponent:SetWidgetSpace(0)
    end)
    pcall(function()
        newComponent:SetTwoSided(true)
    end)
    pcall(function()
        newComponent:SetDrawAtDesiredSize(false)
    end)
    pcall(function()
        newComponent:SetDrawSize(DRAW_SIZE)
    end)
    Log.debug("filter label: bound marker type=%d draw=%dx%d", markerType, DRAW_SIZE.X, DRAW_SIZE.Y)
    return true
end

--- Apply paper-local pose at config x/y.
--- @param config table merged config containing filterLabel.x/y
--- @return nil
local function applyPose(config)
    if not Util.isValidUObject(component) then
        return
    end
    local fl = config.filterLabel
    local location = {
        X = tonumber(fl.x) or 0,
        Y = tonumber(fl.y) or 0,
        Z = LABEL_Z,
    }
    local moved = pcall(function()
        component:K2_SetRelativeLocation(location, false, {}, false)
    end)
    local rotated = pcall(function()
        component:K2_SetRelativeRotation(LABEL_ROTATION, false, {}, false)
    end)
    local scaled = pcall(function()
        component:SetRelativeScale3D({
            X = LABEL_SCALE_X,
            Y = LABEL_SCALE_Y,
            Z = LABEL_SCALE_Z,
        })
    end)
    local pivoted = pcall(function()
        component:SetPivot(LABEL_PIVOT)
    end)
    Log.debug(
        "filter label: pose loc=(%.2f,%.2f,%.2f)%s rot=(P%.1f Y%.1f R%.1f)%s scale=(%.3f,%.3f,%.3f)%s pivot%s",
        location.X, location.Y, location.Z, moved and "" or " [FAILED]",
        LABEL_ROTATION.Pitch, LABEL_ROTATION.Yaw, LABEL_ROTATION.Roll, rotated and "" or " [FAILED]",
        LABEL_SCALE_X, LABEL_SCALE_Y, LABEL_SCALE_Z, scaled and "" or " [FAILED]",
        pivoted and "" or " [FAILED]"
    )
end

--- Build the on-map label string for the current visibility state.
--- Hidden always shows "Hidden" (not the remembered category).
--- @param state { shown: boolean, category: string|nil }|nil runtime visibility
--- @return string e.g. "LootMap: Chests"
function FilterLabel.displayText(state)
    if not state or not state.shown then
        return "LootMap: Hidden"
    end
    local key = state.category or "all"
    local name = CATEGORY_LABELS[key] or CATEGORY_LABELS.all
    return "LootMap: " .. name
end

--- Apply text. GatePosition: Setup only (no SetText). Hint: SetText only.
--- Glyph color is stock black; stock center justification is left as-is.
--- @param _config table merged config (unused; pose uses filterLabel.x/y separately)
--- @param state { shown: boolean, category: string|nil }|nil runtime visibility
--- @return string the display string applied
local function applyAppearance(_config, state)
    local text = FilterLabel.displayText(state)
    if not Util.isValidUObject(labelWidget) then
        return text
    end

    if activeMarkerType == MARKER_GATE then
        -- Setup sets the label string. Never call SetText / SetCompleted on Gate.
        local okSetup = pcall(function()
            labelWidget:Setup(FText(text), 0, SETUP_ICON_COLOR)
        end)
        if not okSetup then
            okSetup = pcall(function()
                labelWidget:Setup(FText(text), 0, {
                    SpecifiedColor = SETUP_ICON_COLOR,
                    ColorUseRule = 0,
                })
            end)
        end
        Log.debug("filter label: Gate Setup(%q) %s", text, okSetup and "succeeded" or "failed")
    else
        local textSet = pcall(function()
            labelWidget:SetText(FText(text))
        end)
        Log.debug("filter label: Hint SetText(%q) %s", text, textSet and "succeeded" or "failed")
    end

    return text
end

--- Ensure/update the paper label for the current map and filter (game thread).
--- Pose runs before appearance so a later soft Error cannot leave the label unposed.
--- @param config table merged config (uses config.filterLabel)
--- @param state { shown: boolean, category: string|nil }|nil runtime visibility
--- @return nil
function FilterLabel.sync(config, state)
    local map = getCurrentMap()
    if not Util.isValidUObject(map) then
        FilterLabel.hide()
        return
    end
    if type(config) ~= "table" or type(config.filterLabel) ~= "table" then
        Log.debug("filter label: missing filterLabel config")
        return
    end
    if not ensureLabel(map, mapKey(map)) then
        return
    end
    applyPose(config)
    applyAppearance(config, state)
    pcall(function()
        component:SetHiddenInGame(false, true)
    end)
end

--- Hide the paper label (map closed / no current map).
--- @return nil
function FilterLabel.hide()
    if Util.isValidUObject(component) then
        pcall(function()
            component:SetHiddenInGame(true, true)
        end)
    end
end

return FilterLabel
