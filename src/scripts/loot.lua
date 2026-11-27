--[[
  World loot collection (current loaded level only).

  Recipes validated in docs/exploration/loot-identification.md.
  Returns pin descriptors: { kind, world, tag } — appearance applied later.
]]

local Util = require("util")

local Loot = {}

-- Session memory: stash InstanceId strings seen open (OpenedIDs TArray is unsafe on UE4SS 3.0.1).
local openedStashIds = {}

local function markStashOpened(id)
    if id ~= nil and id ~= "" then
        openedStashIds[id] = true
    end
end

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

local function holderIdLooksOwned(holderId)
    if type(holderId) ~= "string" or holderId == "" then
        return false
    end
    return string.find(holderId, "Item.Holder.", 1, true) == 1
        or holderId == "Item.Artifact"
end

local function tryAttachParentName(actor)
    -- GetName() hard-faults on some attach parents (nullptr UObject); GetFullName via shortClassName is pcall-safe.
    local ok, parent = pcall(function()
        return actor:GetAttachParentActor()
    end)
    if not ok or not Util.isValidUObject(parent) then
        return ""
    end
    return Util.shortClassName(parent)
end

local function controllerHoldsActor(controller, actor)
    if not Util.isValidUObject(controller) or not Util.isValidUObject(actor) then
        return false
    end
    local ok, held = pcall(function()
        return controller:GetIsObjectHeld(actor)
    end)
    return ok and held == true
end

local function isReallyHeldInHand(actor)
    if controllerHoldsActor(actor.GrippingController, actor) then
        return true
    end
    if controllerHoldsActor(actor.SecondaryController, actor) then
        return true
    end
    return false
end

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

local function valuableTagOk(tag)
    return type(tag) == "string" and string.find(tag, "Item.Special.Valuables", 1, true) == 1
end

--- @param activeKinds table|string[] list or set of kind keys to include
--- @return table[] pins
function Loot.collect(activeKinds)
    local want = {}
    if type(activeKinds) == "table" then
        for _, k in ipairs(activeKinds) do
            want[k] = true
        end
        -- Also allow set-style tables
        for k, v in pairs(activeKinds) do
            if type(k) == "string" and v == true then
                want[k] = true
            end
        end
    end

    local pins = {}
    local stashes = collectActiveStashes()

    if want.chests then
        for _, stash in ipairs(stashes) do
            -- Opened chests: pin cleared; contents may still pin as guns/valuables.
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

function Loot.resetSession()
    openedStashIds = {}
end

return Loot
