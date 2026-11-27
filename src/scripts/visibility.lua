--[[
  Visibility state machine.

  Steam Frame / ITR: every D-pad press fires the same ThumbLeft+ThumbUp pair.
  One thumb gesture cycles: all → each type → hidden → wrap.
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

--- Build the cycle sequence: all → present kinds only → hidden.
--- Kinds with zero world instances are omitted when presentKinds is provided.
--- @param config table merged config
--- @param presentKinds table<string, boolean>|nil set of kinds with count > 0; nil = include all enabled
--- @return string[] sequence keys
local function filterSequence(config, presentKinds)
    local seq = { "all" }
    for _, key in ipairs(enabledTypes(config)) do
        if presentKinds == nil or presentKinds[key] then
            table.insert(seq, key)
        end
    end
    table.insert(seq, HIDE_SENTINEL)
    return seq
end

--- Find 1-based index of value in list, or nil.
--- @param list any[]
--- @param value any
--- @return integer|nil
local function indexOf(list, value)
    for i, v in ipairs(list) do
        if v == value then
            return i
        end
    end
    return nil
end

--- Map current visibility state to a sequence key (hide → sentinel).
--- @param state { shown: boolean, category: string }
--- @return string sequence key
local function currentSeqKey(state)
    if not state.shown then
        return HIDE_SENTINEL
    end
    return state.category or "all"
end

--- Kinds that should be drawn for the current visibility state.
--- @param config table merged config
--- @param state { shown: boolean, category: string }
--- @return string[] kind keys (empty when hidden)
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
    return enabled
end

--- Advance or rewind through all → non-empty types → hidden → wrap. Mutates state.
--- @param config table merged config
--- @param state { shown: boolean, category: string } mutated in place
--- @param delta number +1 forward, -1 backward
--- @param presentKinds table<string, boolean>|nil kinds with ≥1 instance; nil keeps all enabled kinds
--- @return { shown: boolean, category: string } same state table
function Visibility.cycleFilter(config, state, delta, presentKinds)
    local seq = filterSequence(config, presentKinds)
    local key = currentSeqKey(state)
    local idx = indexOf(seq, key)
    if not idx then
        -- Current single-type filter is empty (or unknown): step from "all".
        idx = 1
    end
    idx = idx + delta
    if idx < 1 then
        idx = #seq
    elseif idx > #seq then
        idx = 1
    end

    local nextKey = seq[idx]
    if nextKey == HIDE_SENTINEL then
        state.shown = false
        -- Keep state.category as the last visible filter for logging / restore.
    else
        state.shown = true
        state.category = nextKey
    end
    return state
end

--- Alias for cycleFilter (historical name).
--- @param config table
--- @param state { shown: boolean, category: string }
--- @param delta number
--- @param presentKinds table<string, boolean>|nil
--- @return { shown: boolean, category: string }
function Visibility.cycle(config, state, delta, presentKinds)
    return Visibility.cycleFilter(config, state, delta, presentKinds)
end

--- Force shown + category "all".
--- @param state { shown: boolean, category: string } mutated
--- @return { shown: boolean, category: string }
function Visibility.showAll(state)
    state.shown = true
    state.category = "all"
    return state
end

--- Toggle shown flag; category unchanged.
--- @param state { shown: boolean, category: string } mutated
--- @return { shown: boolean, category: string }
function Visibility.toggleHidden(state)
    state.shown = not state.shown
    return state
end

return Visibility
