--[[
  Visibility state machine.

  Steam Frame / ITR: every D-pad press fires the same ThumbLeft+ThumbUp pair.
  One thumb gesture cycles: all → each type → hidden → wrap.
  (Map Use is unreliable / unused on this controller; hide lives in the cycle.)
]]

local Visibility = {}

local HIDE_SENTINEL = "__hidden__"

--- @param config table
--- @return string[]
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

--- Sequence: all, each enabled type, then hidden.
--- @param config table
--- @return string[]
local function filterSequence(config)
    local seq = { "all" }
    for _, key in ipairs(enabledTypes(config)) do
        table.insert(seq, key)
    end
    table.insert(seq, HIDE_SENTINEL)
    return seq
end

local function indexOf(list, value)
    for i, v in ipairs(list) do
        if v == value then
            return i
        end
    end
    return nil
end

--- Current position in the cycle (hidden uses sentinel).
local function currentSeqKey(state)
    if not state.shown then
        return HIDE_SENTINEL
    end
    return state.category or "all"
end

--- @param config table
--- @param state table
--- @return string[] kinds to draw (empty if hidden)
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

--- Advance/rewind through all → types → hidden → wrap.
--- @param delta number +1 or -1
function Visibility.cycleFilter(config, state, delta)
    local seq = filterSequence(config)
    local idx = indexOf(seq, currentSeqKey(state)) or 1
    idx = idx + delta
    if idx < 1 then
        idx = #seq
    elseif idx > #seq then
        idx = 1
    end

    local nextKey = seq[idx]
    if nextKey == HIDE_SENTINEL then
        state.shown = false
        -- Keep state.category as the last visible filter for restore / logging.
    else
        state.shown = true
        state.category = nextKey
    end
    return state
end

function Visibility.cycle(config, state, delta)
    return Visibility.cycleFilter(config, state, delta)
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
