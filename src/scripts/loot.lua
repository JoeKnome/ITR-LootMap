--[[
  Finds loot in the loaded level and decides what gets a pin.

  Recipes validated in docs/exploration/loot-identification.md. Four stages,
  each spread over frames (call again next frame until it returns true):
    1. Loot.search  two searches (stashes, items; actor_search.lua), one per frame.
    2. Loot.sort    keep only the items that are loot.
    3. Loot.check   look at each kept actor: still there, lying in the zone,
                    not carried, not inside an unopened chest.
    4. Loot.pinsFor the pins for a filter, straight from the last check.
  Changing the filter only needs stages 3 and 4.
]]

local Util = require("util")
local ActorSearch = require("actor_search")
local Visibility = require("visibility")

local Loot = {}

--- Time and item limits per frame while sorting and checking loot.
local FRAME_MS = 1
local SORT_PER_FRAME = 60
local CHECK_PER_FRAME = 20

--- Frames to wait after a slow search, so the frames two may drop aren't in a row.
local SEARCH_GAP = 8

--- Only ask the game about a stash holding an item within this distance (cm).
local STASH_REACH = 500

--- Item classes that decide the kind on their own. All extend BPA_BaseItem_C.
--- @type table<string, string>
local KIND_BY_CLASS = {
    BP_FirearmItem_C = "guns",
    BPA_AmmoBox_L_C = "ammoCrates",
    BPA_Artifact_C = "artifacts",
    BP_PaperNote_C = "lore",
    BP_Cassette_Conditional_C = "lore",
    BP_Cassette_Random_C = "lore",
    BP_Cassette_Story_C = "lore",
    BP_Pecho_Angry_C = "decorations",
    BP_Pecho_Loving_C = "decorations",
    BP_Pecho_Quiet_C = "decorations",
    BP_Teddy_C = "decorations", -- this and the next three: pure white objects
    BP_KatyaCamera_C = "decorations",
    BP_KatyaCup_C = "decorations",
    BP_KatyaFlashlight_C = "decorations",
}
for i = 1, 8 do
    KIND_BY_CLASS["BP_Painting_" .. i .. "_C"] = "decorations"
end

--- @class TrackedActor
--- @field actor any
--- @field class integer|nil class address when it was found
--- @field kind string loot kind, or "chests"

--- Everything found by the last search that can get a pin, or nil without one.
--- @type { stashes: TrackedActor[], items: TrackedActor[], at: number }|nil
local found = nil

--- The search in progress, or nil.
--- @type table|nil
local search = nil

--- The check in progress, or nil.
--- @type table|nil
local check = nil

--- Pins from the last finished check.
--- @type table[]
local pins = {}

--- Filter categories with at least one pin in the last finished check.
--- @type table<string, boolean>
local present = {}

--- Session memory: stash InstanceId strings seen open.
--- (OpenedIDs TArray is unsafe to walk on UE4SS 3.0.1.)
--- @type table<string, boolean>
local openedStashIds = {}

--- Record a stash InstanceId as opened for this play session.
--- @param id string|nil InstanceId string
--- @return nil
local function markStashOpened(id)
    if id ~= nil and id ~= "" then
        openedStashIds[id] = true
    end
end

--- Heuristic: attach-parent / actor name looks like player inventory gear.
--- @param name string class or attach name
--- @return boolean
local function nameLooksOwned(name)
    if type(name) ~= "string" or name == "" then
        return false
    end
    local lower = string.lower(name)
    return string.find(lower, "player", 1, true)
        or string.find(lower, "holster", 1, true)
        or string.find(lower, "holder", 1, true)
        or string.find(lower, "backpack", 1, true)
        or string.find(lower, "pouch", 1, true)
        or string.find(lower, "vest", 1, true)
        or string.find(lower, "slot", 1, true)
        or string.find(lower, "inventory", 1, true)
end

--- Heuristic: inventory HolderID tag indicates player possession.
--- @param holderId string gameplay tag string
--- @return boolean
local function holderIdLooksOwned(holderId)
    if type(holderId) ~= "string" or holderId == "" then
        return false
    end
    return string.find(holderId, "Item.Holder.", 1, true) == 1
        or holderId == "Item.Artifact"
end

--- Short name of the actor's attach parent, or "".
--- Avoids GetName() (nullptr hard-fault); uses GetFullName via shortClassName.
--- @param actor any AActor
--- @return string
local function tryAttachParentName(actor)
    local ok, parent = pcall(function()
        return actor:GetAttachParentActor()
    end)
    if not ok or not Util.isValidUObject(parent) then
        return ""
    end
    return Util.shortClassName(parent)
end

--- Whether a VR gripping controller reports holding the actor.
--- @param controller any UVRController / gripping controller or nil
--- @param actor any item actor
--- @return boolean
local function controllerHoldsActor(controller, actor)
    if not Util.isValidUObject(controller) or not Util.isValidUObject(actor) then
        return false
    end
    local ok, held = pcall(function()
        return controller:GetIsObjectHeld(actor)
    end)
    return ok and held == true
end

--- True if either gripping controller currently holds the actor.
--- @param actor any item actor
--- @return boolean
local function isReallyHeldInHand(actor)
    if controllerHoldsActor(actor.GrippingController, actor) then
        return true
    end
    if controllerHoldsActor(actor.SecondaryController, actor) then
        return true
    end
    return false
end

--- Read inventory HolderID tag string for an item actor.
--- @param actor any BPA_BaseItem-like actor
--- @return string HolderID tag or ""
local function readHolderId(actor)
    local holderId = ""
    pcall(function()
        local inv = actor:GetInventoryItem()
        if not Util.isValidUObject(inv) then
            inv = actor.inventoryItemRef
        end
        if Util.isValidUObject(inv) then
            holderId = Util.tagToString(inv.HolderID)
        end
    end)
    return holderId
end

--- True if the item is on the player (hand, holster, pouch, etc.).
--- @param actor any item actor
--- @return boolean
local function itemIsOwned(actor)
    if isReallyHeldInHand(actor) then
        return true
    end
    if nameLooksOwned(tryAttachParentName(actor)) then
        return true
    end
    if holderIdLooksOwned(readHolderId(actor)) then
        return true
    end
    return false
end

--- True if the actor is a visible, collision-enabled world instance (not dormant).
--- @param actor any AActor
--- @return boolean
local function itemIsActiveWorld(actor)
    if Util.readBool(actor, "bHidden") == true then
        return false
    end
    local collision = nil
    pcall(function()
        collision = actor:GetActorEnableCollision()
    end)
    if collision == false then
        return false
    end
    return true
end

--- True if ItemTypeTag is under Item.Special.Valuables.
--- @param tag string
--- @return boolean
local function valuableTagOk(tag)
    return type(tag) == "string" and string.find(tag, "Item.Special.Valuables", 1, true) == 1
end

--- What a class says about its items.
--- @param actor any valid item
--- @return { kind: string|nil, valuable: boolean }
local function describeClass(actor)
    local info = { kind = nil, valuable = false }
    pcall(function()
        local class = actor:GetClass()
        local name = class:GetFName():ToString()
        info.valuable = string.find(name, "Valuable", 1, true) ~= nil
            and string.find(name, "Artifact_Valuable", 1, true) == nil
        local mission = string.find(name, "Mission_Artifact", 1, true) ~= nil
        for _ = 1, 12 do
            local kind = KIND_BY_CLASS[name]
            if kind then
                info.kind = not (mission and kind == "artifacts") and kind or nil
                return
            end
            if name == "BPA_BaseItem_C" then
                return
            end
            class = class:GetSuperStruct()
            if not Util.isValidUObject(class) then
                return
            end
            name = class:GetFName():ToString()
        end
    end)
    return info
end

--- Keep an item if it's loot.
--- @param s table search in progress
--- @param actor any item found by the search
--- @return nil
local function sortItem(s, actor)
    if not Util.isAlive(actor) then
        return
    end
    local class = Util.classAddress(actor)
    if class == nil then
        return
    end
    local info = s.classes[class]
    if info == nil then
        info = describeClass(actor)
        s.classes[class] = info
    end
    if info.kind and Visibility.kindEnabled(s.config, info.kind) then
        table.insert(s.items, { actor = actor, class = class, kind = info.kind })
    end
    -- Pecho toys have a valuables tag, but they are decorations.
    if (info.kind and info.kind ~= "artifacts") or not Visibility.kindEnabled(s.config, "valuables") then
        return
    end
    if info.valuable or valuableTagOk(Util.tagToString(actor.ItemTypeTag)) then
        table.insert(s.items, { actor = actor, class = class, kind = "valuables" })
    end
end

--- Find every stash and item in the level, unless the last search is still
--- kept. Call once per frame until it returns true.
--- @param config table merged config
--- @param world any an actor in the zone, such as the map
--- @return boolean done
function Loot.search(config, world)
    if found or (search and search.raw) then
        return true
    end
    if not search then
        search = { config = config, stashes = {}, items = {}, classes = {}, next = 1, gap = 0 }
        local stashes, slow = ActorSearch.find(world, "BPA_Stash_C")
        search.gap = slow and SEARCH_GAP or 0
        for _, stash in ipairs(stashes) do
            table.insert(search.stashes, { actor = stash, class = nil, kind = "chests" })
        end
        return false
    end
    if search.gap > 0 then
        search.gap = search.gap - 1
        return false
    end
    search.raw = ActorSearch.find(world, "BPA_BaseItem_C")
    return true
end

--- Keep the loot out of what was found. Call once per frame until it returns
--- true.
--- @return boolean done
function Loot.sort()
    if found or not search then
        return true
    end
    local more = Util.budget(FRAME_MS, SORT_PER_FRAME)
    while search.next <= #search.raw and more() do
        local actor = search.raw[search.next]
        search.next = search.next + 1 -- first, so a cut-short frame moves on
        sortItem(search, actor)
    end
    if search.next <= #search.raw then
        return false
    end
    found = { stashes = search.stashes, items = search.items, at = Util.nowMs() }
    search = nil
    return true
end

--- Whether a kept actor is still the one that was found.
--- @param entry TrackedActor
--- @return boolean
local function stillThere(entry)
    if not Util.isAlive(entry.actor) then
        return false
    end
    local class = Util.classAddress(entry.actor)
    entry.class = entry.class or class
    return entry.class == class
end

--- Look at one stash: remember it once opened, pin it while unopened.
--- @param c table check in progress
--- @param stash any stash actor
--- @return nil
local function checkStash(c, stash)
    if not itemIsActiveWorld(stash) then
        return
    end
    local id = Util.fstringToLua(stash.InstanceId)
    local open = false
    pcall(function()
        local door = stash.StorageDoor
        open = Util.isValidUObject(door) and door:IsOpened() == true
    end)
    if open then
        markStashOpened(id)
    end
    if open or openedStashIds[id] then
        return
    end
    local body = nil
    pcall(function()
        body = stash.StorageBody
    end)
    local loc = Util.tryActorLocation(stash)
    table.insert(c.unopened, { actor = stash, body = body, loc = loc })
    if loc then
        table.insert(c.pins, { kind = "chests", world = loc })
    end
end

--- Whether an item is inside an unopened stash.
--- @param c table check in progress
--- @param actor any item
--- @param loc { X: number, Y: number, Z: number } its location
--- @return boolean
local function insideUnopenedStash(c, actor, loc)
    for _, stash in ipairs(c.unopened) do
        local near = true
        if stash.loc then
            local x, y, z = loc.X - stash.loc.X, loc.Y - stash.loc.Y, loc.Z - stash.loc.Z
            near = x * x + y * y + z * z <= STASH_REACH * STASH_REACH
        end
        if near then
            for _, part in ipairs({ stash.actor, stash.body }) do
                local ok, overlaps = pcall(function()
                    return Util.isValidUObject(part) and part:IsOverlappingActor(actor)
                end)
                if ok and overlaps == true then
                    return true
                end
            end
        end
    end
    return false
end

--- Look at one item and pin it if it's lying in the zone.
--- @param c table check in progress
--- @param entry TrackedActor
--- @return nil
local function checkItem(c, entry)
    local actor, kind = entry.actor, entry.kind
    if not itemIsActiveWorld(actor) or itemIsOwned(actor) then
        return
    end
    local loc = Util.tryActorLocation(actor)
    if not loc then
        return
    end
    if kind == "artifacts" then
        if loc.X == 0 and loc.Y == 0 and loc.Z == 0 then
            return
        end
    elseif insideUnopenedStash(c, actor, loc) then
        return
    end
    if kind == "guns" then
        local bot = nil
        pcall(function()
            bot = actor["Bot Owner"] or actor.BotOwner
        end)
        if Util.isValidUObject(bot) then
            return
        end
    end
    table.insert(c.pins, { kind = kind, world = loc })
end

--- Start over with checking what the search found.
--- @return nil
function Loot.beginCheck()
    check = { stash = 1, item = 1, pins = {}, unopened = {} }
end

--- Check part of a list. Actors that are gone are dropped from it.
--- @param list TrackedActor[]
--- @param cursor "stash"|"item" field of the check that counts through it
--- @param more fun(): boolean this frame's budget
--- @param look fun(entry: TrackedActor) called for each one that's still there
--- @return boolean done
local function checkList(list, cursor, more, look)
    while check[cursor] <= #list do
        if not more() then
            return false
        end
        local i = check[cursor]
        check[cursor] = i + 1 -- first, so a cut-short frame moves on
        if stillThere(list[i]) then
            look(list[i])
        else
            list[i] = list[#list]
            list[#list] = nil
            check[cursor] = i
        end
    end
    return true
end

--- Check what the search found. Call once per frame until it returns true.
--- @param config table merged config
--- @return boolean done
function Loot.check(config)
    if not found or not check then
        return true
    end
    local more = Util.budget(FRAME_MS, CHECK_PER_FRAME)
    local c = check
    if not checkList(found.stashes, "stash", more, function(entry) checkStash(c, entry.actor) end) then
        return false
    end
    if not checkList(found.items, "item", more, function(entry) checkItem(c, entry) end) then
        return false
    end
    pins, present = {}, {}
    for _, pin in ipairs(c.pins) do
        if Visibility.kindEnabled(config, pin.kind) then
            table.insert(pins, pin)
            present[Visibility.categoryOf(pin.kind)] = true
        end
    end
    check = nil
    return true
end

--- Pins from the last check for some kinds.
--- @param kinds string[] from Visibility.activeTypes
--- @return table[] pins as { kind: string, world: { X: number, Y: number, Z: number } }
function Loot.pinsFor(kinds)
    local want, list = {}, {}
    for _, kind in ipairs(kinds) do
        want[kind] = true
    end
    for _, pin in ipairs(pins) do
        if want[pin.kind] then
            table.insert(list, pin)
        end
    end
    return list
end

--- Filter categories with something in the zone as of the last check.
--- @return table<string, boolean>
function Loot.presentKinds()
    return present
end

--- Milliseconds since the last finished search, or nil without one.
--- @return number|nil
function Loot.age()
    return found and Util.nowMs() - found.at or nil
end

--- How many actors the mod holds on to right now (for the debug log).
--- @return integer
function Loot.trackedCount()
    return found and #found.stashes + #found.items or 0
end

--- Let go of every actor and pin, so the next refresh searches again.
--- @return nil
function Loot.forget()
    found, search, check = nil, nil, nil
    pins, present = {}, {}
end

--- Forget everything, opened chests included (level change, tide).
--- @return nil
function Loot.resetSession()
    Loot.forget()
    ActorSearch.forget()
    openedStashIds = {}
end

return Loot
