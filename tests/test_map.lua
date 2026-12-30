--[[
  Smoke test of the whole mod (hooks, loot scan, pins, filter label) against a
  fake UE4SS and a small fake zone: no game.

  The fake world answers FindAllOf from a table. Delayed and game-thread
  callbacks go into queues that the test runs itself, so it can also end one
  half way, as UE4SS 3.0.1 does when a member call hits a dead object.

  Usage: lua tests/test_map.lua <src/scripts dir> <scratch dir>
]]

local scripts, scratch = arg[1], arg[2]
assert(scripts and scratch, "usage: lua test_map.lua <scripts dir> <scratch dir>")
package.path = scripts .. "/?.lua;" .. package.path
package.preload["paths"] = function()
  return {
    configFile = function() return scratch .. "/map-config.ini" end,
    legacyConfigFile = function() return scratch .. "/map-config.lua" end,
    runtimeFile = function() return scratch .. "/map-runtime.lua" end,
  }
end
os.remove(scratch .. "/map-config.ini")
os.remove(scratch .. "/map-runtime.lua")

-- Fake UObjects are tables; Util.isValidUObject accepts them for this test only.
local Util = require("util")
--- Test stand-in for Util.isValidUObject: any table not marked dead.
--- @param obj any
--- @return boolean
Util.isValidUObject = function(obj)
  return type(obj) == "table" and obj.__dead ~= true
end
local clockMs = 0
--- Test clock; every call is far enough apart to pass the debounce.
--- @return number
Util.nowMs = function()
  clockMs = clockMs + 1000
  return clockMs
end

-- Fake UE4SS globals -------------------------------------------------------

--- Actors in the fake world by class name.
--- @type table<string, table[]>
local world = {}
--- Class names FindAllOf was asked for.
--- @type table<string, boolean>
local searched = {}
--- Registered hook callbacks by UFunction path.
--- @type table<string, function>
local hooks = {}
--- Callbacks waiting in ExecuteWithDelay.
--- @type function[]
local delayed = {}
--- Callbacks waiting in ExecuteInGameThread.
--- @type function[]
local gameThread = {}

function FindAllOf(name)
  searched[name] = true
  return world[name]
end
function FindFirstOf(name)
  return world[name] and world[name][1] or nil
end
function StaticFindObject(path)
  local known = path:find("^/Game/Test/BP_HandheldMap") or path:find("^/Game/Test/BP_PRGameMode")
  return known and {} or nil
end
function RegisterHook(path, fn) hooks[path] = fn end
function ExecuteWithDelay(_, fn) delayed[#delayed + 1] = fn end
function ExecuteInGameThread(fn) gameThread[#gameThread + 1] = fn end
function FText(s) return s end
function StaticConstructObject() error("the label must come from CreateMarker") end
package.preload["UEHelpers"] = function()
  return { GetWorld = function() return { GetName = function() return "Zone_Test" end } end }
end

--- Run queued callbacks until nothing is left.
--- @return nil
local function settle()
  for _ = 1, 100 do
    if #delayed == 0 and #gameThread == 0 then return end
    local d, g = delayed, gameThread
    delayed, gameThread = {}, {}
    for _, fn in ipairs(g) do fn() end
    for _, fn in ipairs(d) do fn() end
  end
  error("callbacks keep rescheduling themselves")
end

-- Fake zone ----------------------------------------------------------------

--- What the mod did, in order: "pin", "label", "hide" and so on.
--- @type string[]
local events = {}
--- Pins on the map right now, by widget.
--- @type table<table, { X: number, tint: table }>
local shown = {}
--- Text on the label.
--- @type string|nil
local labelText = nil
--- When set, the next label Setup raises an error.
local labelBreaks = false
--- Number of hides before SetHiddenInGame kills the callback, or nil.
--- @type integer|nil
local dieAfterHides = nil

local GATE, MISSION_START = 41, 10
local zoneTag = { TagName = "Level.Zone.Test" }
local map = { MapLevelTag = zoneTag, levelCenterLocation = { X = 100, Y = 0, Z = 0 } }
function map:GetFullName() return "BP_Map_CurrentLevel_C /Temp/Map.Map" end
function map:CreateMarker(kind, out)
  local w = { kind = kind }
  function w:GetUserWidgetObject()
    return {
      GetFullName = function() return "WBP_Marker_C x" end,
      img = { SetColorAndOpacity = function(_, c) w.tint = c end, SetVisibility = function() end },
      Setup = function(_, text)
        if labelBreaks then error("label broke") end
        events[#events + 1] = "label"
        labelText = text
      end,
    }
  end
  function w:SetHiddenInGame(hidden)
    if hidden and w.kind == MISSION_START then
      if dieAfterHides then
        if dieAfterHides == 0 then
          dieAfterHides = nil
          shown[w] = nil -- a dead widget is no longer on the map
          coroutine.yield("dead") -- the callback never gets control back
        end
        dieAfterHides = dieAfterHides - 1
      end
      shown[w] = nil
    elseif hidden then
      labelText = nil
    end
  end
  function w:GetAttachParent() return map end
  for _, name in ipairs({ "SetWidgetSpace", "SetTwoSided", "SetDrawAtDesiredSize", "SetDrawSize",
    "K2_SetRelativeLocation", "K2_SetRelativeRotation", "SetRelativeScale3D", "SetPivot", "K2_DestroyComponent" }) do
    w[name] = function() end
  end
  for _, name in ipairs({ "RegisterComponent", "SetupAttachment" }) do
    w[name] = function() error(name .. " is not reflected on 3.0.1") end
  end
  out.WidgetComponent = w
end
function map:UpdateMarker(w, kind, loc)
  assert(kind == MISSION_START, "loot pins use the MissionStart ring")
  events[#events + 1] = "pin"
  shown[w] = { X = loc.X, widget = w }
end

--- A fake item lying in the zone.
--- @param x number world X
--- @param tag string ItemTypeTag
--- @param extra table|nil fields to override
--- @return table actor
local function item(x, tag, extra)
  local a = { bHidden = false, ItemTypeTag = { TagName = tag }, x = x }
  function a:GetActorEnableCollision() return true end
  function a:GetAttachParentActor() return nil end
  function a:GetInventoryItem() return nil end
  function a:K2_GetActorLocation() return { X = self.x, Y = 1, Z = 1 } end
  function a:GetFullName() return "Item /Temp/Zone." .. tag:gsub("%.", "_") .. "_C" end
  function a:GetAmmoCount() error("empty crates still get a pin, so don't ask") end
  a.IsFull = a.GetAmmoCount
  for k, v in pairs(extra or {}) do a[k] = v end
  return a
end

--- A fake stash holding some items.
--- @param x number world X
--- @param id string InstanceId
--- @param contents table[] items inside
--- @return table actor
local function stash(x, id, contents)
  local s = item(x, "Stash", { InstanceId = id, open = false })
  s.StorageDoor = { IsOpened = function() return s.open end }
  function s:IsOverlappingActor(other)
    for _, c in ipairs(contents) do if c == other then return true end end
    return false
  end
  return s
end

--- Sorted world X of every pin on the map.
--- @return string e.g. "10,20"
local function pinned()
  local xs = {}
  for _, p in pairs(shown) do xs[#xs + 1] = p.X + 100 end
  table.sort(xs)
  for i, x in ipairs(xs) do xs[i] = ("%d"):format(x) end
  return table.concat(xs, ",")
end

local holster = { GetFullName = function() return "BP_PlayerHolster_C /Temp/Zone.BP_PlayerHolster_C" end }
local hand = { GetIsObjectHeld = function() return true end }
local gunInStash = item(11, "Item.Gun")
local chest = stash(10, "stash-1", { gunInStash })
world = {
  BP_Map_CurrentLevel_C = { map },
  BP_HandheldMap_C = { { GetClass = function()
    return { GetFullName = function() return "BlueprintGeneratedClass /Game/Test/BP_HandheldMap.BP_HandheldMap_C" end }
  end } },
  BP_PRGameMode_C = { { GetClass = function()
    return { GetFullName = function() return "BlueprintGeneratedClass /Game/Test/BP_PRGameMode.BP_PRGameMode_C" end }
  end } },
  BPA_Stash_C = { chest },
  BP_FirearmItem_C = {
    gunInStash,
    item(20, "Item.Gun"),
    item(21, "Item.Gun", { GrippingController = hand }),
    item(22, "Item.Gun", { GetAttachParentActor = function() return holster end }),
    item(23, "Item.Gun", { bHidden = true }),
    item(24, "Item.Gun", { ["Bot Owner"] = {} }),
  },
  BPA_AmmoBox_L_C = { item(30, "Item.AmmoBox", { ["Bot Owner"] = {} }) },
  BPA_BaseItem_C = { item(40, "Item.Special.Valuables.Camera"), item(41, "Item.Food") },
  BPA_Artifact_C = { item(50, "Item.Artifact.A"), item(0, "Item.Artifact.B", { x = 0,
    K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end }) },
}

-- Load the mod ---------------------------------------------------------------

local realPrint, printed = print, {}
print = function(s) printed[#printed + 1] = s end
require("main")
print = realPrint
assert(#printed == 1 and printed[1]:find("%[LootMap%] v%d+%.%d+%.%d+ loaded successfully"), "one load line")
settle()
local MAP = "/Game/Test/BP_HandheldMap.BP_HandheldMap_C"
for _, fn in ipairs({ "Inspect", "OnMapEvent", "SelectTab", "ThumbUp" }) do
  assert(hooks[MAP .. ":" .. fn], fn .. " hooked on the live map class")
end
assert(hooks["/Game/Test/BP_PRGameMode.BP_PRGameMode_C:OnTideFinished"], "tide hook")

--- Open the map and let the mod finish.
--- @return nil
local function open() hooks[MAP .. ":Inspect"]({}, true); settle() end
--- Press B on the map and let the mod finish.
--- @return nil
local function pressB() hooks[MAP .. ":ThumbUp"]({}); settle() end

-- What gets a pin ------------------------------------------------------------

open()
assert(pinned() == "10,20,30,40,50", "All: chest, floor gun, empty crate, valuable, artifact; got " .. pinned())
assert(labelText == "LootMap: All", "label shows the filter")
assert(events[#events] == "label" and events[1] == "pin", "pins go first, the label can't block them")
assert(not searched.BPA_AmmoBox_C, "small ammo boxes are never searched for")
for w, p in pairs(shown) do
  if p.X + 100 == 30 then assert(math.abs(w.tint.G - 224 / 255) < 0.01, "crate pin is turquoise") end
end

chest.open = true
open()
assert(pinned() == "11,20,30,40,50", "opened chest loses its pin and shows its gun; got " .. pinned())
chest.open = false
open()
assert(pinned() == "11,20,30,40,50", "closing the lid doesn't bring the chest back")
hooks["/Game/Test/BP_PRGameMode.BP_PRGameMode_C:OnTideFinished"]()
settle()
assert(pinned() == "10,20,30,40,50", "a tide refills chests; got " .. pinned())

-- B button -------------------------------------------------------------------

local wantPins = { "10", "20,30", "40", "50", "", "10,20,30,40,50" }
for i, name in ipairs({ "Chests", "Guns", "Valuables", "Artifacts", "Hidden", "All" }) do
  pressB()
  assert(labelText == "LootMap: " .. name, "press " .. i .. " shows " .. name .. ", got " .. tostring(labelText))
  assert(pinned() == wantPins[i], name .. " pins: got " .. pinned())
end
local guns = world.BP_FirearmItem_C
world.BP_FirearmItem_C = nil
pressB(); pressB()
assert(labelText == "LootMap: Guns" and pinned() == "30", "crates alone keep the Guns step")
world.BP_FirearmItem_C = guns
for _ = 1, 4 do pressB() end
assert(labelText == "LootMap: All", "back on All")

-- Closing, hub ---------------------------------------------------------------

hooks[MAP .. ":Inspect"]({}, false)
settle()
assert(pinned() == "" and labelText == nil, "closing the map clears pins and label")
map.MapLevelTag = { TagName = "Level.Hub" }
open()
assert(pinned() == "" and labelText == "LootMap: All", "hub: label, no pins")
map.MapLevelTag = zoneTag

-- Failures -------------------------------------------------------------------

labelBreaks = true
open()
assert(pinned() == "10,20,30,40,50", "a broken label doesn't stop the pins")
labelBreaks = false

-- UE4SS ends a callback on a dead object and pcall can't catch it. A coroutine
-- that never resumes behaves the same: the rest of the callback doesn't run.
hooks[MAP .. ":OnMapEvent"]({})
for _, fn in ipairs(delayed) do delayed = {}; fn() end
dieAfterHides = 2
local pending = gameThread
gameThread = {}
for _, fn in ipairs(pending) do
  local co = coroutine.create(fn)
  assert(coroutine.resume(co))
  assert(coroutine.status(co) == "suspended", "the callback died while hiding pins")
end
settle()
assert(pinned() == "10,20,30,40,50", "the next refresh recovers with no pins left behind; got " .. pinned())
open()
assert(pinned() == "10,20,30,40,50", "and later refreshes still run")

os.remove(scratch .. "/map-config.ini")
os.remove(scratch .. "/map-runtime.lua")
print("PASS: test_map")
