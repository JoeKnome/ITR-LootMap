--[[
  Thumb visibility state machine.

  Modes:
    hidden + remembered category (all | single type)
    shown + all enabled types
    shown + single type
]]

local Visibility = {}

--- @param config table
--- @param state { shown: boolean, category: string }
--- @return string[] enabled type keys in cycle order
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

--- @param config table
--- @param state table
--- @return table set of type keys that should be drawn (empty if hidden)
function Visibility.activeTypes(config, state)
    if not state.shown then
        return {}
    end
    local enabled = enabledTypes(config)
    if state.category == "all" then
        return enabled
    end
    for _, key in ipairs(enabled) do
        if key == state.category then
            return { key }
        end
    end
    -- Config disabled the remembered single type — fall back to all enabled.
    return enabled
end

local function indexOf(list, value)
    for i, v in ipairs(list) do
        if v == value then
            return i
        end
    end
    return nil
end

--- Cycle single type forward/backward. Always ends shown.
--- @param delta number +1 or -1
function Visibility.cycle(config, state, delta)
    local enabled = enabledTypes(config)
    if #enabled == 0 then
        state.shown = true
        state.category = "all"
        return state
    end

    local idx
    if state.category == "all" or not state.shown then
        idx = delta > 0 and 1 or #enabled
    else
        idx = indexOf(enabled, state.category) or 1
        idx = idx + delta
        if idx < 1 then
            idx = #enabled
        elseif idx > #enabled then
            idx = 1
        end
    end

    state.shown = true
    state.category = enabled[idx]
    return state
end

function Visibility.showAll(state)
    state.shown = true
    state.category = "all"
    return state
end

function Visibility.toggleHidden(state)
    state.shown = not state.shown
    return state
end

return Visibility
