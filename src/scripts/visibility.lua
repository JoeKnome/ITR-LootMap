--[[
  Visibility state machine.

  ThumbUp advances a single forward cycle: all → each present kind → hidden → wrap.
  Active pin kinds expand "guns" to include enabled guns subtypes (e.g. ammoCrates)
  without adding extra ThumbUp cycle steps.
]]

local Visibility = {}

--- Sentinel key in the cycle sequence meaning "pins hidden".
local HIDE_SENTINEL = "__hidden__"

--- List config-enabled loot kind keys in canonical order.
--- @param config table merged config with types + typeOrder
--- @return string[] enabled kind keys
local function enabledTypes(config)
    local list = {}
    for _, key in ipairs(config.typeOrder) do
        local t = config.types[key]
        if t and t.enabled then
            table.insert(list, key)
        end
    end
    return list
end

--- Append guns subtypes (ammoCrates) when guns is present and subtype enabled.
--- Preserves order; does not duplicate keys.
--- @param config table merged config
--- @param keys string[] base active kinds
--- @return string[] keys possibly including ammoCrates
local function expandGunSubtypes(config, keys)
    local out = {}
    local seen = {}
    for _, key in ipairs(keys) do
        if not seen[key] then
            table.insert(out, key)
            seen[key] = true
        end
        if key == "guns" then
            local t = config.types and config.types.ammoCrates
            if t and t.enabled and not seen.ammoCrates then
                table.insert(out, "ammoCrates")
                seen.ammoCrates = true
            end
        end
    end
    return out
end

--- Kinds that should be drawn for the current visibility state.
--- Expands "guns" to include enabled guns subtypes (e.g. "ammoCrates").
--- @param config table merged config
--- @param state { shown: boolean, category: string }
--- @return string[] kind keys (empty when hidden)
function Visibility.activeTypes(config, state)
    if not state.shown then
        return {}
    end
    local enabled = enabledTypes(config)
    if state.category == "all" then
        return expandGunSubtypes(config, enabled)
    end
    for _, key in ipairs(enabled) do
        if key == state.category then
            return expandGunSubtypes(config, { key })
        end
    end
    return expandGunSubtypes(config, enabled)
end

--- Advance one step: all → each kind in the zone → hidden → all. Mutates state.
--- @param config table merged config
--- @param state { shown: boolean, category: string } mutated in place
--- @param presentKinds table<string, boolean>|nil kinds in the zone; others are skipped. nil keeps every enabled kind
--- @return { shown: boolean, category: string } same state table
function Visibility.cycleForward(config, state, presentKinds)
    local steps = { "all" }
    for _, key in ipairs(enabledTypes(config)) do
        table.insert(steps, key)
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
