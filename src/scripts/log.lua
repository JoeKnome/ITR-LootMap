--[[
  Central LootMap logging.

  Debug lines are gated by config.debugLogs (via Log.setEnabled).
  When disabled, Log.debug is a no-op (no string.format work beyond
  the enabled check — format args are still evaluated by Lua callers; keep
  call sites cheap).

  The only always-on prints for a shipped build are the load confirmation in
  main.lua and config warnings (values the player must fix).
]]

local Log = {}

--- Console prefix for every line this mod prints.
--- @type string
Log.PREFIX = "[LootMap] "

--- When false, debug/info logging is a no-op.
local enabled = false

--- Enable or disable debug logging for this session.
--- Call once after ConfigStore.load() with config.debugLogs.
--- @param on boolean|nil truthy enables logging
--- @return nil
function Log.setEnabled(on)
    enabled = on and true or false
end

--- Print a line unconditionally with the mod prefix and a trailing newline.
--- Reserved for the load confirmation and config warnings the player must see.
--- @param fmt string string.format pattern (without trailing newline)
--- @param ... any format arguments
--- @return nil
function Log.always(fmt, ...)
    local ok, msg = pcall(string.format, fmt, ...)
    if not ok then
        msg = "log format error: " .. tostring(msg)
    end
    print(Log.PREFIX .. msg .. "\n")
end

--- Print a debug line when logging is enabled. Prefixes "[LootMap] " and a newline.
--- No-op when disabled (does not call print or format).
--- @param fmt string string.format pattern (without trailing newline)
--- @param ... any format arguments
--- @return nil
function Log.debug(fmt, ...)
    if not enabled then
        return
    end
    Log.always(fmt, ...)
end

return Log
