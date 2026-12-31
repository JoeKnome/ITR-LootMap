--[[
  Smoke test of the whole mod (hooks, frame steps, loot search, pin pool, filter
  label) against a fake UE4SS and a small fake zone: no game.

  Time only moves in frames: each one runs the queued game-thread callbacks and
  then the player's tick, every callback in its own coroutine. A callback that
  never resumes stands for UE4SS 3.0.1 ending one half way, which it does when
  a member call hits a dead object and pcall can't stop.

  Usage: lua tests/test_map.lua <src/scripts dir> <scratch dir> [notick|slow|collectibles]
  With "collectibles" lore and decorations are switched on, and only what they
  change is tested; otherwise they are off, as by default.
  With "notick" the player's tick can't be hooked, so the timer drives the mod.
  With "slow" the engine's own actor search can't be hooked, so FindAllOf is used.
]]

local scripts, scratch, mode = arg[1], arg[2], arg[3]
assert(scripts and scratch, "usage: lua test_map.lua <scripts dir> <scratch dir> [notick|slow|collectibles]")
local tickHookable = mode ~= "notick"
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
if mode == "collectibles" then
  local fh = assert(io.open(scratch .. "/map-config.ini", "wb"))
  fh:write("lore = true\ndecorations = true\n")
  fh:close()
end

--- True while a timer callback runs: on 3.0.1 that is another thread, where
--- the mod must not touch the game.
local onTimerThread = false

-- Fake UObjects are tables; Util.isValidUObject accepts them for this test only.
local Util = require("util")
--- Test stand-in for Util.isValidUObject: any table not freed by the game.
--- Objects of an old level may not even be asked, since their memory is reused.
--- @param obj any
--- @return boolean
Util.isValidUObject = function(obj)
  assert(not onTimerThread, "game object touched on the timer thread")
  assert(type(obj) ~= "table" or not obj.__oldLevel, "object of an old level touched")
  return type(obj) == "table" and obj.__freed ~= true
end
Util.unwrapParam = function(value) return value end
local clockMs = 0
--- Test clock, moved by frame().
--- @return number
Util.nowMs = function() return clockMs end

-- Fake UE4SS globals -------------------------------------------------------

--- Actors in the fake world by class name.
--- @type table<string, table[]>
local world = {}
--- Whole-game searches so far, and in the current frame.
local searches, searchesInFrame = 0, 0
--- Registered hook callbacks by UFunction path.
--- @type table<string, function>
local hooks = {}
--- Blueprint classes in memory, by path.
--- @type table<string, boolean>
local inMemory = {}
--- How often a timer was used.
local timers = 0
--- Callbacks waiting in ExecuteWithDelay, with their due time.
--- @type { at: number, fn: function }[]
local delayed = {}
--- Callbacks waiting in ExecuteInGameThread.
--- @type function[]
local gameThread = {}
--- Post-hook for level loads.
local afterLoadMap

--- Whole-game searches with the slow FindAllOf.
local slowSearches = 0
--- Before and after callbacks on the engine's actor search.
--- @type { pre: function, post: function }|nil
local engineHook = nil
--- Fake classes by name.
--- @type table<string, table>
local classes = {}

--- Count a search.
--- @return nil
local function countSearch()
  assert(not onTimerThread, "search on the timer thread")
  searches, searchesInFrame = searches + 1, searchesInFrame + 1
  assert(searchesInFrame == 1, "at most one search per frame")
end
function FindAllOf(name)
  countSearch()
  slowSearches = slowSearches + 1
  return world[name]
end

--- The engine's actor search. Like UE4SS 3.0.1, it breaks the game if the array
--- in the out parameter still holds something when the call returns.
local statics = {}
--- @param context table actor in the world to search
--- @param class table fake class
--- @param out table table for the out parameter
--- @return nil
function statics:GetAllActorsOfClass(context, class, out)
  assert(type(context) == "table" and type(out) == "table", "every parameter is passed")
  local list = {}
  if class.name ~= "Note" then
    countSearch()
    for _, a in ipairs(world[class.name] or {}) do
      if not a.__pendingKill and not a.__freed then list[#list + 1] = a end
    end
  end
  local array = setmetatable({}, {
    __len = function() return #list end,
    __index = function(_, i)
      if i == "Empty" then return function() list = {} end end
      assert(math.type(i) == "integer" and i >= 1 and i <= #list, "array read out of bounds")
      return list[i]
    end,
  })
  if engineHook then
    engineHook.pre(self, context, { get = function() return class end }, { get = function() return array end })
    engineHook.post(self, context, class, { get = function() error("stale copy of the out parameter") end })
  end
  assert(#list == 0, "memory overwritten: the array wasn't emptied")
end
function FindFirstOf() error("hooks are looked up by path, not by a whole-game search") end
function StaticFindObject(path)
  assert(not onTimerThread, "lookup on the timer thread")
  if path == "/Script/Engine.Default__GameplayStatics" then return statics end
  if path == "/Script/Engine.Note" then return { name = "Note", GetAddress = function() return "Note" end } end
  if path == "/Game/ITR/BPs/Items/Containers/BPA_Stash.BPA_Stash_C" then return classes.BPA_Stash_C end
  if path == "/Game/ITR/BPs/Items/BPA_BaseItem.BPA_BaseItem_C" then return classes.BPA_BaseItem_C end
  for loaded in pairs(inMemory) do
    if path:sub(1, #loaded + 1) == loaded .. ":" then return {} end
  end
  return nil
end
function RegisterHook(path, fn, post)
  if path == "/Script/Engine.GameplayStatics:GetAllActorsOfClass" then
    assert(not engineHook, "hooked twice: " .. path)
    assert(mode ~= "slow", "no such function")
    engineHook = { pre = fn, post = post }
    -- The game's own calls run the hook too.
    fn({}, {}, {}, { get = function() error("someone else's array") end })
    post({}, {}, {}, { get = function() error("someone else's array") end })
    return
  end
  assert(tickHookable or not path:find(":ReceiveTick"), "no such function")
  assert(not hooks[path], "hooked twice: " .. path)
  hooks[path] = fn
end
function RegisterLoadMapPostHook(fn) afterLoadMap = fn end
function RegisterBeginPlayPostHook() error("that runs for every actor the game spawns") end
function ExecuteWithDelay(ms, fn)
  timers = timers + 1
  delayed[#delayed + 1] = { at = clockMs + ms, fn = fn }
end
function ExecuteInGameThread(fn) gameThread[#gameThread + 1] = fn end
function FText(s) return s end
function StaticConstructObject() error("the label must come from CreateMarker") end

--- Callbacks that UE4SS ended half way.
local cutShort = 0

--- Run a callback the way UE4SS does; it may never come back.
--- @param fn function
--- @return nil
local function call(fn, ...)
  local co = coroutine.create(fn)
  local ok, err = coroutine.resume(co, ...)
  assert(ok, err)
  if coroutine.status(co) == "suspended" then cutShort = cutShort + 1 end
end

local PLAYER = "/Game/ITR/Player/BP_PRPlayerCharacter_IKv4.BP_PRPlayerCharacter_IKv4_C"
local MAP = "/Game/ITR/BPs/Items/Equipment/BP_HandheldMap.BP_HandheldMap_C"
local PAGE = "/Game/ITR/BPs/Items/Equipment/HandheldMap/BP_Map_CurrentLevel.BP_Map_CurrentLevel_C"
local GAME_MODE = "/Game/ITR/BPs/Game/BP_PRGameMode.BP_PRGameMode_C"
local TICK = PLAYER .. ":ReceiveTick"

--- One game frame.
--- @return nil
local function frame()
  clockMs = clockMs + 14
  searchesInFrame = 0
  local due = delayed
  delayed = {}
  for _, d in ipairs(due) do
    if d.at <= clockMs then
      onTimerThread = true
      d.fn()
      onTimerThread = false
    else
      delayed[#delayed + 1] = d
    end
  end
  local queued = gameThread
  gameThread = {}
  for _, fn in ipairs(queued) do call(fn) end
  if hooks[TICK] then call(hooks[TICK], {}, 0.014) end
end

--- Let the mod finish what it's doing.
--- @param frames integer|nil default 60 (0.84 s)
--- @return nil
local function settle(frames)
  for _ = 1, frames or 60 do frame() end
end

-- Fake zone ----------------------------------------------------------------

--- What the mod did, in order: "pin" or "label".
--- @type string[]
local events = {}
--- Pins on the map right now, by widget.
--- @type table<table, { X: number }>
local shown = {}
--- Every marker widget on the current level's maps (pins and labels).
--- @type table[]
local widgets = {}
--- How many pin widgets were made.
local widgetsMade = 0
--- Whether the game shows the local map page.
local pageOpen = false
--- Text on the label.
--- @type string|nil
local labelText = nil
--- When set, label updates raise an error, or cut the callback short.
--- @type "error"|"cut"|nil
local labelFailure = nil
--- A pin widget that looks fine but cuts the callback short on every use, or nil.
--- @type table|nil
local deadly = nil

local MISSION_START = 10
local zoneTag = { TagName = "Level.Zone.Test" }

--- Fail like a member call on a dead object if w is the deadly widget.
--- @param w table widget
--- @return nil
local function touch(w)
  assert(not onTimerThread, "widget touched on the timer thread")
  assert(not w.__freed, "freed widget used")
  if w == deadly then
    shown[w] = nil
    coroutine.yield("dead")
  end
end

--- A fake local map page.
--- @param name string unique name
--- @return table
local function newMap(name)
  local map = { MapLevelTag = zoneTag, levelCenterLocation = { X = 100, Y = 0, Z = 0 } }
  function map:IsActorTickEnabled() return pageOpen end
  function map:GetFullName() return "BP_Map_CurrentLevel_C /Temp/Map." .. name end
  function map:CreateMarker(kind, out)
    local w = { kind = kind, tints = 0 }
    if kind == MISSION_START then
      widgetsMade = widgetsMade + 1
    end
    widgets[#widgets + 1] = w
    w.user = {
      GetFullName = function() return "WBP_Marker_C x" end,
      img = {
        SetColorAndOpacity = function(_, c) w.tint, w.tints = c, w.tints + 1 end,
        SetVisibility = function() end,
      },
      Setup = function(_, text)
        if labelFailure == "error" then error("label broke") end
        if labelFailure == "cut" then coroutine.yield("dead") end
        events[#events + 1] = "label"
        labelText = text
      end,
    }
    function w:GetUserWidgetObject() return self.user end
    function w:SetHiddenInGame(hidden)
      touch(self)
      if hidden and kind == MISSION_START then shown[self] = nil
      elseif hidden then labelText = nil end
    end
    function w:GetAttachParent() return map end
    for _, fn in ipairs({ "SetWidgetSpace", "SetTwoSided", "SetDrawAtDesiredSize", "SetDrawSize",
      "K2_SetRelativeLocation", "K2_SetRelativeRotation", "SetRelativeScale3D", "SetPivot", "K2_DestroyComponent" }) do
      w[fn] = function() end
    end
    out.WidgetComponent = w
  end
  function map:UpdateMarker(w, kind, loc)
    assert(kind == MISSION_START, "loot pins use the MissionStart ring")
    assert(w.map == nil or w.map == map, "pin moved on a map it doesn't belong to")
    touch(w)
    w.map = map
    events[#events + 1] = "pin"
    shown[w] = { X = loc.X }
  end
  return map
end

--- A fake class, made on first use.
--- @param name string
--- @param parent string|nil name of its parent class
--- @return table
local function class(name, parent)
  if not classes[name] then
    local c = { name = name }
    classes[name] = c
    c.GetFName = function() return { ToString = function() return name end } end
    c.GetAddress = function() return tostring(c) end
    c.GetSuperStruct = function() return parent and classes[parent] or nil end
    c.GetFullName = function() return "BlueprintGeneratedClass /Game/Test/BP." .. name end
  end
  return classes[name]
end
class("BPA_BaseItem_C")
class("BP_FirearmItem_C", "BPA_BaseItem_C")
class("BP_Pistol_C", "BP_FirearmItem_C")
class("BPA_AmmoBox_C", "BPA_BaseItem_C")
class("BPA_AmmoBox_L_C", "BPA_AmmoBox_C")
class("BPA_Artifact_C", "BPA_BaseItem_C")
class("BP_Mission_Artifact_1_C", "BPA_Artifact_C")
class("BP_Camera_C", "BPA_BaseItem_C")
class("BP_PaperNote_C", "BPA_BaseItem_C")
class("BP_Cassette_Story_C", "BPA_BaseItem_C")
class("BP_Painting_8_C", "BPA_BaseItem_C")
class("BP_Pecho_Angry_C", "BPA_BaseItem_C")
class("BP_Teddy_C", "BPA_BaseItem_C")
class("BPA_Stash_C")

--- A fake item lying in the zone.
--- @param x number world X
--- @param className string
--- @param extra table|nil fields to override
--- @return table actor
local function item(x, className, extra)
  local a = { bHidden = false, ItemTypeTag = { TagName = "Item.Any" }, x = x }
  function a:GetClass() return classes[className] end
  function a:GetActorEnableCollision()
    if self.__pendingKill then coroutine.yield("dead") end
    return true
  end
  function a:GetAttachParentActor() return nil end
  function a:GetInventoryItem() return nil end
  function a:K2_GetActorLocation()
    return { X = self.x, Y = 1, Z = 1 }
  end
  function a:HasAnyInternalFlags(flags)
    assert(flags == 0x20000000, "PendingKill flag")
    return self.__pendingKill == true
  end
  function a:GetFullName() return className .. " /Temp/Zone." .. className end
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
  local s = item(x, "BPA_Stash_C", { InstanceId = id, open = false })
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
  for _, p in pairs(pageOpen and shown or {}) do xs[#xs + 1] = p.X + 100 end
  table.sort(xs)
  for i, x in ipairs(xs) do xs[i] = ("%d"):format(x) end
  return table.concat(xs, ",")
end

--- Assert which pins are on the map.
--- @param want string
--- @param why string
--- @return nil
local function expectPins(want, why)
  assert(pinned() == want, ("%s: want %s, got %s"):format(why, want, pinned()))
end

local holster = { GetFullName = function() return "BP_PlayerHolster_C /Temp/Zone.BP_PlayerHolster_C" end }
local hand = { GetIsObjectHeld = function() return true end }
local gunInStash = item(11, "BP_Pistol_C")
local tapeInStash = item(12, "BP_Cassette_Story_C")
local chest = stash(10, "stash-1", { gunInStash, tapeInStash })
local floorGun = item(20, "BP_Pistol_C")
local crate = item(30, "BPA_AmmoBox_L_C", { ["Bot Owner"] = {} })
local valuable = { TagName = "Item.Special.Valuables.Camera" }
world = {
  BPA_Stash_C = { chest },
  BPA_BaseItem_C = {
    gunInStash, floorGun, crate,
    item(21, "BP_Pistol_C", { GrippingController = hand }),
    item(22, "BP_Pistol_C", { GetAttachParentActor = function() return holster end }),
    item(23, "BP_Pistol_C", { bHidden = true }),
    item(24, "BP_Pistol_C", { ["Bot Owner"] = {} }),
    item(31, "BPA_AmmoBox_C"),
    item(40, "BP_Camera_C", { ItemTypeTag = valuable }),
    item(41, "BP_Camera_C"),
    item(42, "BP_Camera_C", { ItemTypeTag = valuable, __pendingKill = true }),
    item(50, "BPA_Artifact_C"),
    item(51, "BP_Mission_Artifact_1_C"),
    item(0, "BPA_Artifact_C", { K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end }),
    item(70, "BP_PaperNote_C"), item(71, "BP_Cassette_Story_C"), tapeInStash,
    item(72, "BP_PaperNote_C", { GrippingController = hand }),
    item(80, "BP_Painting_8_C"), item(81, "BP_Teddy_C"),
    item(82, "BP_Pecho_Angry_C", { ItemTypeTag = { TagName = "Item.Special.Valuables.Pecho.Angry" } }),
  },
}
local ALL = "10,20,30,40,50"
local handheld = {}
handheld.mapCurrent = newMap("Map_1")

-- Load the mod ---------------------------------------------------------------

local realPrint, printed = print, {}
print = function(s) printed[#printed + 1] = s end
inMemory[PLAYER] = true
require("main")
settle()
print = realPrint
assert(#printed == 1 and printed[1]:find("%[LootMap%] v%d+%.%d+%.%d+ loaded successfully"), "one load line")
do
  local fh = assert(io.open(scratch .. "/map-runtime.lua"), "the defaults revision is saved at startup")
  local saved = fh:read("a")
  fh:close()
  assert(saved:find("defaults = 1", 1, true), "got " .. saved)
end
assert((hooks[TICK] ~= nil) == tickHookable, "the player's tick is hooked as soon as its class is there")
assert(hooks[MAP .. ":OnMapEvent"] == nil, "the map isn't in memory in the menu")
inMemory[GAME_MODE] = true
afterLoadMap()
settle(1)
assert(hooks[GAME_MODE .. ":OnTideFinished"], "tide hook after a level load")
inMemory[MAP], inMemory[PAGE] = true, true
if not tickHookable then afterLoadMap() end
settle(100)
assert(hooks[PAGE .. ":UpdateMap"], "redraw hook")
for _, fn in ipairs({ "OnMapEvent", "OnGripRelease", "SelectTab", "ThumbUp" }) do
  assert(hooks[MAP .. ":" .. fn], fn .. " hooked on the live map class")
end
local TIDE = GAME_MODE .. ":OnTideFinished"
local ZONE = "/Script/IntoTheRadius.PRGameMode:OnLevelLoaded"
assert(hooks[ZONE], "zone hook")
settle(1)
assert(searches == 0, "nothing is searched before the map is used")

--- Grab the map, which opens it; the mod finishes over the next frames. The
--- game shows the page, hides every marker on it and fires its events.
--- @return nil
local function openOnly()
  pageOpen, shown, labelText = true, {}, nil
  call(hooks[MAP .. ":SelectTab"], handheld)
  call(hooks[PAGE .. ":UpdateMap"], handheld.mapCurrent)
  call(hooks[MAP .. ":OnMapEvent"], handheld)
end
--- Open the map and let the mod finish.
--- @return nil
local function open() openOnly(); settle() end
--- Let go of the map, which hides the whole page.
--- @return nil
local function close()
  pageOpen, labelText = false, nil
  call(hooks[MAP .. ":OnGripRelease"], handheld)
  settle()
end
--- Press B on the map and let the mod finish.
--- @return nil
local function pressB() call(hooks[MAP .. ":ThumbUp"], handheld); settle(20) end

-- Collectibles switched on ------------------------------------------------------

if mode == "collectibles" then
  open()
  expectPins(ALL .. ",70,71,80,81,82", "All includes collectibles")
  for w, p in pairs(shown) do
    local x = p.X + 100
    if x == 71 then assert(w.tint.R == 1 and math.abs(w.tint.G - 220 / 255) < 0.01, "lore is yellow") end
    if x == 82 then assert(math.abs(w.tint.R - 150 / 255) < 0.01 and math.abs(w.tint.G - 95 / 255) < 0.01, "decorations are mustard") end
  end
  for _ = 1, 3 do pressB() end
  expectPins("40", "Pecho toys aren't valuables")
  pressB(); pressB()
  assert(labelText == "LootMap: Collectibles", "a step after Artifacts, got " .. labelText)
  expectPins("70,71,80,81,82", "notes, tapes, painting, white object and toy; not held or in a closed chest")
  pressB()
  assert(labelText == "LootMap: Hidden", "then Hidden")
  assert(searches == 2, "no extra searches")
  os.remove(scratch .. "/map-config.ini")
  os.remove(scratch .. "/map-runtime.lua")
  print("PASS: test_map (collectibles)")
  return
end

-- What gets a pin ------------------------------------------------------------

openOnly()
assert(searches == 0 and #events == 0, "the hook itself does no work")
call(hooks[MAP .. ":SelectTab"], handheld)
settle(5)
call(hooks[MAP .. ":OnMapEvent"], handheld)
settle(40)
call(hooks[MAP .. ":OnMapEvent"], handheld)
settle()
expectPins(ALL, "All: chest, floor gun, empty crate, valuable, artifact")
assert(searches == 2, "one open, with its burst of events, is two searches; got " .. searches)
assert(labelText == "LootMap: All", "label shows the filter")
assert(events[#events] == "label" and events[1] == "pin", "pins go first, the label can't block them")
for w, p in pairs(shown) do
  if p.X + 100 == 30 then assert(math.abs(w.tint.G - 224 / 255) < 0.01, "crate pin is turquoise") end
end

chest.open = true
settle(200)
open()
expectPins("11,20,30,40,50", "opened chest loses its pin and shows its gun")
chest.open = false
settle(200)
open()
expectPins("11,20,30,40,50", "closing the lid doesn't bring the chest back")
call(hooks[TIDE])
settle()
expectPins(ALL, "a tide refills chests")

-- B button -------------------------------------------------------------------

local before = searches
local wantPins = { "10", "20,30", "40", "50", "", ALL }
for i, name in ipairs({ "Chests", "Guns", "Valuables", "Artifacts", "Hidden", "All" }) do
  pressB()
  assert(labelText == "LootMap: " .. name, "press " .. i .. " shows " .. name .. ", got " .. tostring(labelText))
  expectPins(wantPins[i], name)
end
assert(searches == before, "B presses reuse the search")

call(hooks[MAP .. ":ThumbUp"], handheld)
call(hooks[MAP .. ":ThumbUp"], handheld)
settle()
assert(labelText == "LootMap: Chests", "two events from one press count once")
call(hooks[MAP .. ":ThumbUp"], handheld)
settle(5)
call(hooks[MAP .. ":ThumbUp"], handheld)
settle()
assert(labelText == "LootMap: Valuables", "quick presses all count, got " .. labelText)
for _ = 1, 3 do pressB() end
expectPins(ALL, "back on All")

floorGun.__pendingKill, gunInStash.__freed = true, true
pressB(); pressB()
assert(labelText == "LootMap: Guns" and pinned() == "30", "guns gone from the zone lose their pins; crates keep the step")
crate.__pendingKill = true
pressB()
assert(labelText == "LootMap: Valuables", "a filter whose kind is gone goes on to the next, got " .. labelText)
for _ = 1, 4 do pressB() end
assert(labelText == "LootMap: Chests", "around once, got " .. labelText)
pressB()
assert(labelText == "LootMap: Valuables", "an empty kind is skipped, got " .. labelText)
assert(cutShort == 0, "no function is called on a destroyed actor")
floorGun.__pendingKill, gunInStash.__freed, crate.__pendingKill = nil, nil, nil
for _ = 1, 3 do pressB() end
before = searches
settle(1200)
pressB(); for _ = 1, 5 do pressB() end
assert(searches == before + 2, "a press long after the last search looks again, once")
expectPins(ALL, "back on All with everything found again")

-- Reuse and release ------------------------------------------------------------

close()
assert(pinned() == "" and labelText == nil, "closing the map clears pins and label")
local held = setmetatable({}, { __mode = "k" })
local passing = item(60, "BP_Pistol_C")
held[passing] = true
table.insert(world.BPA_BaseItem_C, passing)
open()
expectPins(ALL .. ",60", "new gun")
close()
table.remove(world.BPA_BaseItem_C)
passing = nil
collectgarbage(); collectgarbage()
assert(next(held) == nil, "a closed map holds on to no actors")

local made = widgetsMade
for _ = 1, 30 do open(); pressB(); pressB(); close() end
for _ = 1, 2 do open() for _ = 1, 3 do pressB() end end
assert(widgetsMade == made, ("pins are reused: %d made in 32 opens"):format(widgetsMade - made))
while labelText ~= "LootMap: All" do pressB() end
expectPins(ALL, "still right after many opens")

-- Many pins: spread over frames.
local crowd = {}
for i = 1, 400 do crowd[i] = item(1000 + i, "BP_Pistol_C") end
local few = world.BPA_BaseItem_C
world.BPA_BaseItem_C = crowd
close()
openOnly()
local madeBefore, most, last = widgetsMade, 0, widgetsMade
for _ = 1, 300 do
  frame()
  most, last = math.max(most, widgetsMade - last), widgetsMade
end
assert(widgetsMade > madeBefore and most <= 4, "few new pins per frame, got " .. most)
local count = 0
for _ in pairs(shown) do count = count + 1 end
assert(count == 401, "every gun and the chest has a pin, got " .. count)
world.BPA_BaseItem_C = few
close()

-- Closing mid-refresh.
openOnly()
settle(7)
close()
assert(pinned() == "" and labelText == nil, "closing during a refresh leaves nothing on the map")

-- A mission event makes the game redraw the page.
open()
before = searches
shown, labelText = {}, nil
settle(200)
call(hooks[PAGE .. ":UpdateMap"], handheld.mapCurrent)
settle()
expectPins(ALL, "pins come back after the game redraws the page")
assert(labelText == "LootMap: All" and searches == before, "with the label, and without a new search")
close()
call(hooks[PAGE .. ":UpdateMap"], handheld.mapCurrent)
settle()
assert(searches == before, "a redraw while closed does nothing")

-- Tabs and zones.
open()
before = searches
pageOpen, labelText = false, nil
settle(200)
call(hooks[MAP .. ":SelectTab"], handheld)
settle()
assert(searches == before, "another tab of the map needs no search")
pageOpen, shown = true, {}
call(hooks[MAP .. ":SelectTab"], handheld)
settle()
expectPins(ALL, "back on the local tab")
before = searches
call(hooks[ZONE])
for _, gone in ipairs(few) do gone.__oldLevel = true end
world.BPA_BaseItem_C = { item(70, "BP_Pistol_C") }
pressB()
settle()
assert(searches == before + 2 and labelText == "LootMap: Chests", "a new zone is searched afresh, old actors untouched")
for _ = 1, 3 do pressB() end
expectPins("10,70", "pins of the new zone")
for _, back in ipairs(few) do back.__oldLevel = nil end
world.BPA_BaseItem_C = few
close()
before = searches
call(hooks[ZONE])
settle()
assert(searches == before, "a zone load with the map closed does nothing")

-- Hub, level change --------------------------------------------------------------

before = searches
handheld.mapCurrent.MapLevelTag = { TagName = "Level.Hub" }
open()
assert(pinned() == "" and labelText == "LootMap: All", "hub: label, no pins")
assert(searches == before, "the hub is never searched")
handheld.mapCurrent.MapLevelTag = zoneTag
close()

openOnly()
settle(8)
--- The game replaces the map page; the old one and its markers are gone.
--- @param name string name of the new one
--- @return nil
local function replaceMap(name)
  for _, w in ipairs(widgets) do w.__oldLevel, w.user.__oldLevel = true, true end
  widgets, shown, labelText = {}, {}, nil
  handheld.mapCurrent = newMap(name)
end
replaceMap("Map_1") -- a new level can reuse the name
before = searches
call(afterLoadMap)
settle()
assert(searches == before and pinned() == "", "a level change stops the refresh")
open()
expectPins(ALL, "new level, new pins")
assert(labelText == "LootMap: All", "and a new label")
replaceMap("Map_2")
settle(200)
open()
expectPins(ALL, "a new map without a level change gets new pins")
assert(labelText == "LootMap: All", "and a new label")

-- Failures -------------------------------------------------------------------

labelFailure = "error"
settle(200)
open()
expectPins(ALL, "a broken label doesn't stop the pins")
labelFailure = "cut"
settle(200)
open()
expectPins(ALL, "nor does a label that cuts the callback short")
assert(cutShort == 1, "which isn't tried again until the next refresh, got " .. cutShort)
labelFailure = nil
settle(200)
open()
assert(labelText == "LootMap: All", "and the label comes back")

-- The game removed one pin, and another one dies while it's being used.
local victims = {}
for w in pairs(shown) do victims[#victims + 1] = w end
victims[1].__freed, shown[victims[1]] = true, nil
deadly = victims[2]
local cuts = cutShort
settle(200)
open()
assert(cutShort == cuts + 1, "one callback was cut short")
count = 0
for _ in pairs(shown) do count = count + 1 end
assert(count == 4 and events[#events] == "label", "the rest of the refresh still ran, pins: " .. pinned())
settle(200)
open()
expectPins(ALL, "lost pins are replaced")
assert(cutShort == cuts + 1, "and the bad one is never used again")

-- A hook that fires while the mod is working on the map.
local realUpdate, nested = handheld.mapCurrent.UpdateMarker, false
handheld.mapCurrent.UpdateMarker = function(...)
  if not nested then
    nested = true
    hooks[MAP .. ":ThumbUp"](handheld)
  end
  return realUpdate(...)
end
settle(200)
open()
assert(nested and labelText == "LootMap: Chests" and pinned() == "10", "a press during a refresh isn't lost")

assert(slowSearches == (mode == "slow" and searches or 0), "FindAllOf is only the fallback; got " .. slowSearches .. " of " .. searches)
assert(not tickHookable or timers == 0, "with the player's tick hooked, the timer thread is never used")

os.remove(scratch .. "/map-config.ini")
os.remove(scratch .. "/map-runtime.lua")
print("PASS: test_map" .. (mode and " (" .. mode .. ")" or ""))
