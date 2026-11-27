--[[
  LootMap — Into the Radius 1 (UE4SS Lua)

  Entry point only: load config/runtime, bind hooks. Behaviour lives in sibling modules.
  Design: docs/design.md
]]

local VERSION = require("version")
local Log = require("log")
local ConfigStore = require("config_store")
local RuntimeStore = require("runtime_store")
local Hooks = require("hooks")

--- Merged player config (defaults + config.lua).
local config = ConfigStore.load()

-- Gate all debug logging before any further Log.debug calls.
Log.setEnabled(config.debugLogs == true)
ConfigStore.logStatus(config)

--- Persisted visibility state (runtime.lua or seeded from config).
local state = RuntimeStore.load(config)

Hooks.bind(config, state)

-- Always-on load confirmation (only unconditional print in the shipped mod).
print(string.format("[LootMap] v%s loaded successfully\n", VERSION))
