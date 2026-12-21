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

--- Merged player config (defaults + config.ini, created on first load).
local config = ConfigStore.load()

-- Gate all debug logging before any further Log.debug calls.
Log.setEnabled(config.debugLogs == true)
ConfigStore.logStatus(config)

--- Persisted visibility state (runtime.lua; pins shown on All on first run).
local state = RuntimeStore.load()

Hooks.bind(config, state)

-- Always-on load confirmation (with config warnings, the only unconditional output).
Log.always("v%s loaded successfully", VERSION)
