--[[
  Finds every actor of a class, fast when the game allows it.

  Slow way: FindAllOf looks through every object in memory (20 to 32 ms).
  Fast way: GameplayStatics:GetAllActorsOfClass uses the engine's own table of
  objects per class. It hands the actors back in an array out parameter, which
  UE4SS never frees, and the tagged UE4SS 3.0.1 even overwrites memory when that
  array isn't empty (LuaUObject.cpp, call_ufunction_from_lua). The build in the
  ITR repack (c62ada0) doesn't, but players may have either. So a hook on that
  same function reads the array and empties it, before UE4SS gets to see it:
    before  keep the out parameter. Only here does UE4SS give its real address;
            in the "after" callback it's a stale copy.
    after   copy the actors to a Lua table, then empty the array.
  The first call asks for a class that has no actors, to prove that the hook
  runs. Until that worked, and whenever something is missing, FindAllOf is used.
]]

local Util = require("util")
local Log = require("log")

local ActorSearch = {}

local STATICS = "/Script/Engine.Default__GameplayStatics"
local FUNCTION = "/Script/Engine.GameplayStatics:GetAllActorsOfClass"

--- An editor-only actor class, so a running game has none of them.
local EMPTY_CLASS = "/Script/Engine.Note"

--- @type "unhooked"|"untested"|"ready"|"off"
local status = "unhooked"

--- The call in progress, or nil. The game calls the function too; those calls
--- must be left alone.
--- @type { class: integer, out: any, actors: any[]|nil, emptied: boolean }|nil
local call = nil

--- Passed as the out parameter. One table for all calls, because UE4SS 3.0.1
--- never lets go of it.
local outTable = {}

--- Full paths of the classes the mod searches for.
--- @type table<string, string>
local CLASS_PATHS = {
    BPA_Stash_C = "/Game/ITR/BPs/Items/Containers/BPA_Stash.BPA_Stash_C",
    BPA_BaseItem_C = "/Game/ITR/BPs/Items/BPA_BaseItem.BPA_BaseItem_C",
}

--- Objects looked up by path, kept until the level changes.
--- @type table<string, any>
local objects = {}

--- Calls by the game itself that ran through the hook (for the debug log).
local gameCalls = 0

--- An object by its path, or nil.
--- @param path string
--- @return any|nil
local function lookup(path)
    local object = objects[path]
    if not Util.isValidUObject(object) then
        object = StaticFindObject(path)
        object = Util.isValidUObject(object) and object or nil
        objects[path] = object
    end
    return object
end

--- Before the game's function: keep the out parameter of our own call.
--- @param _ any context
--- @param _ any world context object
--- @param class any the class asked for
--- @param out any the out parameter
--- @return nil
local function before(_, _, class, out)
    if call and class:get():GetAddress() == call.class then
        call.out = out
    else
        gameCalls = gameCalls + 1
    end
end

--- After the game's function: take the actors out of the array and empty it.
--- @return nil
local function after()
    local c = call
    if not c or not c.out then
        return
    end
    call = nil
    local array = c.out:get()
    pcall(function()
        local actors = {}
        for i = 1, #array do -- never past the end: reading there grows the array
            actors[i] = array[i]
        end
        c.actors = actors
    end)
    array:Empty()
    c.emptied = #array == 0
end

--- Hook the engine's function. Game thread only, once.
--- @return nil
function ActorSearch.attach()
    if status ~= "unhooked" then
        return
    end
    local ok, err = pcall(RegisterHook, FUNCTION, before, after)
    status = ok and "untested" or "off"
    Log.debug("fast search: %s", ok and "hooked" or tostring(err))
end

--- Ask the engine for the actors of a class.
--- @param world any an actor in the world to search
--- @param classPath string full path of the class
--- @return any[]|nil actors, or nil if it can't be done
local function ask(world, classPath)
    local statics, class = lookup(STATICS), lookup(classPath)
    if not statics or not class then
        return nil
    end
    local c = { class = class:GetAddress(), emptied = false }
    call = c
    status = "off" -- stays off if the call below never returns
    pcall(function()
        statics:GetAllActorsOfClass(world, class, outTable)
    end)
    call = nil
    if c.emptied then
        status = "ready"
    end
    return c.emptied and c.actors or nil
end

--- Every actor of a class or its children. Use at most one per frame.
--- @param world any an actor in the world to search
--- @param className string UE class short name, one of CLASS_PATHS
--- @return any[] actors
--- @return boolean slow true if it took a whole-game search
function ActorSearch.find(world, className)
    if status == "untested" then
        ask(world, EMPTY_CLASS)
        Log.debug("fast search: %s", status)
    end
    local actors = status == "ready" and ask(world, CLASS_PATHS[className]) or nil
    if actors then
        return actors, false
    end
    Log.debug("slow search for %s", className)
    return Util.findAll(className), true
end

--- How often the game itself ran the hooked function (for the debug log).
--- @return integer
function ActorSearch.gameCalls()
    return gameCalls
end

--- Let go of the looked-up objects (level change).
--- @return nil
function ActorSearch.forget()
    objects = {}
end

return ActorSearch
