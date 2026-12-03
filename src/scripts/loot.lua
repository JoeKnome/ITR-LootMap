--[[
  World loot collection (current loaded level only).

  Recipes validated in docs/exploration/loot-identification.md.
  Large ammo crates ("ammoCrates", a guns subtype) are scanned via BPA_AmmoBox_L_C;
  empty crates still emit pins, without ammo-count or bot-owner checks.
  Returns pin descriptors: { kind, world, tag } — appearance applied later by pins.lua.
]]

local Util = require("util")

local Loot = {}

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

--- Scan active stashes and update the session opened-id set from door state.
--- @return table[] list of { actor, body, loc, opened, kind }
local function collectActiveStashes()
    local list = {}
    Util.foreachFound("BPA_Stash_C", function(stash)
        if not itemIsActiveWorld(stash) then
            return
        end
        local idStr = Util.fstringToLua(stash.InstanceId)
        local doorOpened = nil
        pcall(function()
            local door = stash.StorageDoor
            if Util.isValidUObject(door) then
                doorOpened = door:IsOpened()
            end
        end)
        if doorOpened == true then
            markStashOpened(idStr)
        end
        local opened = openedStashIds[idStr] ~= nil or doorOpened == true
        local body = nil
        pcall(function()
            body = stash.StorageBody
        end)
        table.insert(list, {
            actor = stash,
            body = body,
            loc = Util.tryActorLocation(stash),
            opened = opened,
            kind = Util.tagToString(stash.StashTypeTag),
        })
    end)
    return list
end

--- True if actor overlaps an unopened stash (or its StorageBody).
--- Used to suppress content pins until the chest is opened.
--- @param actor any item actor
--- @param stashes table[] from collectActiveStashes
--- @return boolean
local function overlapsUnopenedStash(actor, stashes)
    for _, stash in ipairs(stashes) do
        if not stash.opened then
            local ok, overlaps = pcall(function()
                return stash.actor:IsOverlappingActor(actor)
            end)
            if ok and overlaps == true then
                return true
            end
            if Util.isValidUObject(stash.body) then
                ok, overlaps = pcall(function()
                    return stash.body:IsOverlappingActor(actor)
                end)
                if ok and overlaps == true then
                    return true
                end
            end
        end
    end
    return false
end

--- True if ItemTypeTag is under Item.Special.Valuables.
--- @param tag string
--- @return boolean
local function valuableTagOk(tag)
    return type(tag) == "string" and string.find(tag, "Item.Special.Valuables", 1, true) == 1
end

--- Collect pin descriptors for the requested loot kinds in the loaded world.
--- Supports cycle kinds (chests, guns, valuables, artifacts) and extra subtypes
--- such as ammoCrates (scanned via BPA_AmmoBox_L_C regardless of ammo count).
--- @param activeKinds string[] kind keys to include (e.g. from Visibility.activeTypes)
--- @return table[] pins as { kind: string, world: { X: number, Y: number, Z: number }, tag: string }
function Loot.collect(activeKinds)
    local want = {}
    if type(activeKinds) == "table" then
        for _, k in ipairs(activeKinds) do
            want[k] = true
        end
    end

    local pins = {}
    local stashes = collectActiveStashes()

    if want.chests then
        for _, stash in ipairs(stashes) do
            if not stash.opened and stash.loc then
                table.insert(pins, {
                    kind = "chests",
                    world = stash.loc,
                    tag = stash.kind ~= "" and stash.kind or "stash",
                })
            end
        end
    end

    if want.guns then
        Util.foreachFound("BP_FirearmItem_C", function(gun)
            if not itemIsActiveWorld(gun) or itemIsOwned(gun) then
                return
            end
            if overlapsUnopenedStash(gun, stashes) then
                return
            end
            local bot = nil
            pcall(function()
                bot = gun["Bot Owner"] or gun.BotOwner
            end)
            if Util.isValidUObject(bot) then
                return
            end
            local loc = Util.tryActorLocation(gun)
            if loc then
                table.insert(pins, {
                    kind = "guns",
                    world = loc,
                    tag = "gun",
                })
            end
        end)
    end

    if want.ammoCrates then
        Util.foreachFound("BPA_AmmoBox_L_C", function(crate)
            if not itemIsActiveWorld(crate) or itemIsOwned(crate) then
                return
            end
            if overlapsUnopenedStash(crate, stashes) then
                return
            end
            local loc = Util.tryActorLocation(crate)
            if loc then
                local tag = Util.tagToString(crate.ItemTypeTag)
                if tag == "" then
                    tag = Util.shortClassName(crate)
                end
                table.insert(pins, {
                    kind = "ammoCrates",
                    world = loc,
                    tag = tag,
                })
            end
        end)
    end

    if want.valuables then
        Util.foreachFound("BPA_BaseItem_C", function(actor)
            local tag = Util.tagToString(actor.ItemTypeTag)
            local cn = Util.shortClassName(actor)
            local isValuable = valuableTagOk(tag)
                or (string.find(cn, "Valuable", 1, true) and not string.find(cn, "Artifact_Valuable", 1, true))
            if not isValuable then
                return
            end
            if not itemIsActiveWorld(actor) or itemIsOwned(actor) then
                return
            end
            if overlapsUnopenedStash(actor, stashes) then
                return
            end
            local loc = Util.tryActorLocation(actor)
            if loc then
                table.insert(pins, {
                    kind = "valuables",
                    world = loc,
                    tag = tag,
                })
            end
        end)
    end

    if want.artifacts then
        Util.foreachFound("BPA_Artifact_C", function(art)
            local cn = Util.shortClassName(art)
            if string.find(cn, "Mission_Artifact", 1, true) then
                return
            end
            if not itemIsActiveWorld(art) or itemIsOwned(art) then
                return
            end
            local loc = Util.tryActorLocation(art)
            if not loc or (loc.X == 0 and loc.Y == 0 and loc.Z == 0) then
                return
            end
            table.insert(pins, {
                kind = "artifacts",
                world = loc,
                tag = Util.tagToString(art.ItemTypeTag),
            })
        end)
    end

    return pins
end

--- Clear session opened-stash memory (call on level / save load / tide finished).
--- @return nil
function Loot.resetSession()
    openedStashIds = {}
end

--- Which config-enabled loot kinds currently have at least one world instance.
--- Runs one collect over all enabled kinds (same cost as a full "all" resync scan).
--- When both guns and ammoCrates are enabled, scans ammoCrates too and maps any
--- ammoCrates pin onto present.guns so the ThumbUp Guns filter stays available
--- even when a zone has crates but zero firearms.
--- @param config table merged config with types + typeOrder
--- @return table<string, boolean> set of cycle kind keys that are present
function Loot.presentKinds(config)
    local kinds = {}
    if type(config) ~= "table" or type(config.typeOrder) ~= "table" then
        return kinds
    end
    for _, key in ipairs(config.typeOrder) do
        local t = config.types and config.types[key]
        if t and t.enabled then
            table.insert(kinds, key)
        end
    end
    local gunsCfg = config.types and config.types.guns
    local ammoCfg = config.types and config.types.ammoCrates
    if gunsCfg and gunsCfg.enabled and ammoCfg and ammoCfg.enabled then
        table.insert(kinds, "ammoCrates")
    end
    local present = {}
    if #kinds == 0 then
        return present
    end
    for _, pin in ipairs(Loot.collect(kinds)) do
        if pin.kind == "ammoCrates" then
            present.guns = true
        elseif pin.kind then
            present[pin.kind] = true
        end
    end
    return present
end

return Loot
