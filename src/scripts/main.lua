--[[
  LootMap — Into the Radius 1 (UE4SS Lua)

  Entry point only: load config/runtime, bind hooks. Behaviour lives in sibling modules.
  Design: docs/design.md
]]

local ConfigStore = require("config_store")
local RuntimeStore = require("runtime_store")
local Hooks = require("hooks")

local SCRIPT_VERSION = "v1.0.0"

local config = ConfigStore.load()
local state = RuntimeStore.load(config)

Hooks.bind(config, state)

print(string.format(
    "[LootMap] %s ready | shown=%s category=%s scale=%.2f\n",
    SCRIPT_VERSION,
    tostring(state.shown),
    tostring(state.category),
    tonumber(config.pinScale) or 0.4
))
