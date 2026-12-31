--[[
  Visibility state machine.

  ThumbUp advances a single forward cycle: all → each present kind → hidden → wrap.
  Most categories show one pin kind; Guns includes large ammo crates, and
  Collectibles is lore and decorations.
]]

local Visibility = {}

--- Sentinel key in the cycle sequence meaning "pins hidden".
local HIDE_SENTINEL = "__hidden__"

--- Pin kinds each filter category shows. Others show the kind of the same name.
--- @type table<string, string[]>
local KINDS_IN = {
    guns = { "guns", "ammoCrates" },
    collectibles = { "lore", "decorations" },
}

--- The category of each kind that isn't its own.
--- @type table<string, string>
local CATEGORY_OF = {}
for category, kinds in pairs(KINDS_IN) do
    for _, kind in ipairs(kinds) do
        CATEGORY_OF[kind] = category
    end
end

--- Whether a pin kind is switched on in the config. Large ammo crates go with
--- the guns.
--- @param config table merged config
--- @param kind string
--- @return boolean
function Visibility.kindEnabled(config, kind)
    if kind == "ammoCrates" and not config.types.guns.enabled then
        return false
    end
    local t = config.types[kind]
    return t ~= nil and t.enabled == true
end

--- The filter category that shows a pin kind.
--- @param kind string
--- @return string
function Visibility.categoryOf(kind)
    return CATEGORY_OF[kind] or kind
end

--- The switched-on pin kinds of a category; none means it isn't a filter step.
--- @param config table merged config
--- @param category string
--- @return string[]
local function enabledKinds(config, category)
    local list = {}
    for _, kind in ipairs(KINDS_IN[category] or { category }) do
        if Visibility.kindEnabled(config, kind) then
            table.insert(list, kind)
        end
    end
    return list
end

--- Go back to All if the remembered filter is switched off in the config.
--- @param config table merged config
--- @param state { shown: boolean, category: string } mutated in place
--- @return nil
function Visibility.dropDisabled(config, state)
    if state.category ~= "all" and #enabledKinds(config, state.category) == 0 then
        state.category = "all"
    end
end

--- Kinds that should be drawn for the current visibility state.
--- @param config table merged config
--- @param state { shown: boolean, category: string }
--- @return string[] kind keys (empty when hidden)
function Visibility.activeTypes(config, state)
    if not state.shown then
        return {}
    end
    if state.category ~= "all" then
        local kinds = enabledKinds(config, state.category)
        if #kinds > 0 then
            return kinds
        end
    end
    local all = {}
    for _, category in ipairs(config.typeOrder) do
        for _, kind in ipairs(enabledKinds(config, category)) do
            table.insert(all, kind)
        end
    end
    return all
end

--- Advance one step: all → each kind in the zone → hidden → all. Mutates state.
--- @param config table merged config
--- @param state { shown: boolean, category: string } mutated in place
--- @param presentKinds table<string, boolean>|nil categories in the zone; others are skipped. nil keeps every enabled one
--- @return { shown: boolean, category: string } same state table
function Visibility.cycleForward(config, state, presentKinds)
    local steps = { "all" }
    for _, category in ipairs(config.typeOrder) do
        if #enabledKinds(config, category) > 0 then
            table.insert(steps, category)
        end
    end
    table.insert(steps, HIDE_SENTINEL)

    local current = state.shown and state.category or HIDE_SENTINEL
    local at = 1 -- a kind that's switched off in the config starts over
    for i, key in ipairs(steps) do
        if key == current then
            at = i
        end
    end
    local key
    repeat
        at = at % #steps + 1
        key = steps[at]
    until key == "all" or key == HIDE_SENTINEL or presentKinds == nil or presentKinds[key]

    state.shown = key ~= HIDE_SENTINEL
    if state.shown then
        state.category = key -- otherwise the last filter stays remembered
    end
    return state
end

return Visibility
