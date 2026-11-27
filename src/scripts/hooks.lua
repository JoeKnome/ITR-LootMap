--[[
  Attach map lifecycle + thumb visibility hooks.

  UE4SS 3.0.1: do not RegisterHook UFunctions that are not yet in memory
  (early BPA_BaseItem hooks hard-fail). Attach after LoadMap / when the
  handheld map class is available.
]]

local Util = require("util")
local Visibility = require("visibility")
local RuntimeStore = require("runtime_store")
local MapService = require("map_service")
local Loot = require("loot")

local Hooks = {}

local CANDIDATE_MAP_OWNERS = {
    "/Game/ITR/BPs/Items/Equipment/HandheldMap/BP_HandheldMap.BP_HandheldMap_C",
    "/Game/ITR/BPs/Items/Equipment/BP_HandheldMap.BP_HandheldMap_C",
}

local lifecycleReady = false
local loadHooksInstalled = false
local hooked = {}
local discoveredMapClassPath = nil

--- @type table|nil
local configRef = nil
--- @type table|nil
local stateRef = nil

local function persistAndResync(source)
    if not configRef or not stateRef then
        return
    end
    RuntimeStore.save(stateRef)
    MapService.scheduleResync(configRef, stateRef, source)
end

local function ufunctionExists(fullPath)
    if type(StaticFindObject) ~= "function" then
        return false
    end
    local ok, obj = pcall(StaticFindObject, fullPath)
    if ok and Util.isValidUObject(obj) then
        return true
    end
    ok, obj = pcall(StaticFindObject, "Function " .. fullPath)
    return ok and Util.isValidUObject(obj)
end

local function tryRegisterHook(fullPath, callback)
    if hooked[fullPath] then
        return true
    end
    if not ufunctionExists(fullPath) then
        return false
    end
    local ok = pcall(function()
        RegisterHook(fullPath, callback)
    end)
    if ok then
        hooked[fullPath] = true
    end
    return ok
end

local function classAssetPathFromObject(obj)
    if not Util.isValidUObject(obj) then
        return nil
    end
    local ok, full = pcall(function()
        local klass = obj:GetClass()
        if klass == nil then
            return nil
        end
        return klass:GetFullName()
    end)
    if not ok or type(full) ~= "string" then
        return nil
    end
    return string.match(full, "%s(/.+)$")
end

local function findFirstHandheldMap()
    local found = nil
    pcall(function()
        found = FindFirstOf("BP_HandheldMap_C")
    end)
    if Util.isValidUObject(found) then
        return found
    end
    return nil
end

local function registerThumbHooks(owner)
    tryRegisterHook(owner .. ":ThumbUp", function()
        if not stateRef then
            return
        end
        Visibility.showAll(stateRef)
        persistAndResync("ThumbUp")
    end)

    tryRegisterHook(owner .. ":ThumbDown", function()
        if not stateRef then
            return
        end
        Visibility.toggleHidden(stateRef)
        persistAndResync("ThumbDown")
    end)

    tryRegisterHook(owner .. ":ThumbRight", function()
        if not configRef or not stateRef then
            return
        end
        Visibility.cycle(configRef, stateRef, 1)
        persistAndResync("ThumbRight")
    end)

    tryRegisterHook(owner .. ":ThumbLeft", function()
        if not configRef or not stateRef then
            return
        end
        Visibility.cycle(configRef, stateRef, -1)
        persistAndResync("ThumbLeft")
    end)
end

function Hooks.registerLifecycle()
    if lifecycleReady then
        return true
    end

    local owners = {}
    local seen = {}
    local function add(path)
        if path and not seen[path] then
            seen[path] = true
            table.insert(owners, path)
        end
    end

    if discoveredMapClassPath then
        add(discoveredMapClassPath)
    end
    local map = findFirstHandheldMap()
    if map then
        local path = classAssetPathFromObject(map)
        if path then
            discoveredMapClassPath = path
            add(path)
        end
    end
    for _, path in ipairs(CANDIDATE_MAP_OWNERS) do
        add(path)
    end

    for _, owner in ipairs(owners) do
        local got = false
        if tryRegisterHook(owner .. ":Inspect", function(_, On)
            if Util.unwrapParam(On) == true then
                MapService.scheduleResync(configRef, stateRef, "Inspect/open")
            else
                -- Map closed — drop our pins; stock markers left alone.
                MapService.clearPins()
            end
        end) then
            got = true
        end

        if tryRegisterHook(owner .. ":OnMapEvent", function()
            MapService.scheduleResync(configRef, stateRef, "OnMapEvent")
        end) then
            got = true
        end

        if got then
            registerThumbHooks(owner)
            discoveredMapClassPath = owner
            lifecycleReady = true
            print(string.format("[LootMap] map hooks on %s\n", owner))
            return true
        end
    end
    return false
end

function Hooks.installLoadHooks()
    if loadHooksInstalled then
        return
    end
    loadHooksInstalled = true

    local function afterLoad()
        Loot.resetSession()
        ExecuteWithDelay(500, function()
            Hooks.registerLifecycle()
        end)
    end

    if type(RegisterLoadMapPostHook) == "function" then
        pcall(function()
            RegisterLoadMapPostHook(function()
                afterLoad()
            end)
        end)
    end
    if type(RegisterInitGameStatePostHook) == "function" then
        pcall(function()
            RegisterInitGameStatePostHook(function()
                afterLoad()
            end)
        end)
    end
    if type(RegisterBeginPlayPostHook) == "function" then
        pcall(function()
            RegisterBeginPlayPostHook(function(Context)
                if lifecycleReady then
                    return
                end
                local actor = Util.unwrapParam(Context)
                if not Util.isValidUObject(actor) then
                    return
                end
                if string.find(Util.shortClassName(actor), "BP_HandheldMap", 1, true) then
                    Hooks.registerLifecycle()
                end
            end)
        end)
    end
end

--- @param config table
--- @param state table
function Hooks.bind(config, state)
    configRef = config
    stateRef = state
    Hooks.installLoadHooks()
    Hooks.registerLifecycle()
end

return Hooks
