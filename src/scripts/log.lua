--[[
  Central LootMap logging.

  Debug lines are gated by config.debugLogs (via Log.setEnabled).
  When disabled, Log.debug / Log.info are no-ops (no string.format work beyond
  the enabled check — format args are still evaluated by Lua callers; keep
  call sites cheap).

  The only always-on print for a shipped build is the load confirmation in main.lua.
]]

local Log = {}

--- When false, debug/info logging is a no-op.
local enabled = false

--- Enable or disable debug logging for this session.
--- Call once after ConfigStore.load() with config.debugLogs.
--- @param on boolean|nil truthy enables logging
--- @return nil
function Log.setEnabled(on)
    enabled = on and true or false
end

--- Whether debug logging is currently enabled.
--- @return boolean
function Log.isEnabled()
    return enabled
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
    local ok, msg = pcall(string.format, fmt, ...)
    if not ok then
        print(string.format("[LootMap] log format error: %s\n", tostring(msg)))
        return
    end
    print(string.format("[LootMap] %s\n", msg))
end

--- Alias for Log.debug (same gate). Prefer Log.debug for new call sites.
--- @param fmt string
--- @param ... any
--- @return nil
function Log.info(fmt, ...)
    Log.debug(fmt, ...)
end

return Log
