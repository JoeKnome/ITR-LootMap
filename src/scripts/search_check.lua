--[[
  TEST BUILD ONLY, remove before release. Checks the fast actor search in game.

  - Crash guard: search-check.txt in the mod folder says "trying" while a fast
    search runs. If the game crashed in one, the next launch uses the slow way.
  - The first few refreshes also search the slow way and log any difference.
  - Then one frame repeats the fast search 20 times to measure it.
]]

local Util = require("util")
local Log = require("log")
local Paths = require("paths")

local SearchCheck = {}

--- Refreshes to compare, and frames between slow searches.
local COMPARE = 5
local GAP = 8

--- Fast searches that get the crash guard; after that it only costs time.
local guarded = 0
local GUARD = 30

local compared = 0
local repeated = false

--- Actors from the fast searches of this refresh, by class name.
--- @type table<string, any[]>
local fast = {}

--- @return string path of the guard file
local function file()
    return Paths.modRoot() .. "/search-check.txt"
end

--- Overwrite the guard file.
--- @param text string
--- @return nil
local function write(text)
    local f = io.open(file(), "w")
    if f then
        f:write(text)
        f:close()
    end
end

--- Whether the game crashed in a fast search last time.
--- @return boolean
function SearchCheck.crashed()
    local f = io.open(file(), "r")
    local text = f and f:read("a") or ""
    if f then
        f:close()
    end
    if text:find("^trying") then
        Log.debug("CHECK the game stopped in a fast search last time (%s); using the slow one", text)
        return true
    end
    return false
end

--- Run a fast search with the crash guard.
--- @param what string class searched
--- @param fn function
--- @return nil
function SearchCheck.guard(what, fn)
    guarded = guarded + 1
    if guarded > GUARD then
        fn()
        return
    end
    write("trying " .. what)
    fn()
    write("ok " .. what)
end

--- Keep the result of a fast search for comparing.
--- @param className string
--- @param actors any[]
--- @return nil
function SearchCheck.keep(className, actors)
    if compared < COMPARE then
        fast[className] = actors
    end
end

--- Addresses of the living actors in a list.
--- @param actors any[]
--- @return table<integer, any> actor by address
--- @return integer count
local function byAddress(actors)
    local map, n = {}, 0
    for _, a in ipairs(actors) do
        if Util.isAlive(a) then
            map[a:GetAddress()] = a
            n = n + 1
        end
    end
    return map, n
end

--- Log what one list has and another doesn't.
--- @param what string
--- @param a table<integer, any>
--- @param b table<integer, any>
--- @return nil
local function logMissing(what, a, b)
    local n = 0
    for address, actor in pairs(a) do
        if not b[address] then
            n = n + 1
            if n <= 5 then
                Log.debug("CHECK   %s: %s", what, actor:GetFullName())
            end
        end
    end
    if n > 0 then
        Log.debug("CHECK   %s: %d in all", what, n)
    end
end

--- @type { classes: string[], next: integer, gap: integer }|nil
local job = nil

--- Compare the fast results with slow searches. Call once per frame until it
--- returns true.
--- @param find fun(world: any, className: string): any[], boolean the fast search
--- @param world any an actor in the zone
--- @return boolean done
function SearchCheck.step(find, world)
    if not job then
        local classes = {}
        for name in pairs(fast) do
            table.insert(classes, name)
        end
        if #classes < 2 then
            fast = {}
            if compared >= COMPARE and not repeated then
                repeated = true
                local began, n = os.clock(), 0
                for _ = 1, 20 do
                    n = #(find(world, "BPA_BaseItem_C"))
                end
                Log.debug("CHECK 20 fast item searches: %.0f ms in all, %d actors each", (os.clock() - began) * 1000, n)
            end
            return true
        end
        job = { classes = classes, next = 1, gap = GAP }
    end
    if job.gap > 0 then
        job.gap = job.gap - 1
        return false
    end
    local name = job.classes[job.next]
    if not name then
        job, fast = nil, {}
        compared = compared + 1
        return true
    end
    job.next, job.gap = job.next + 1, GAP
    local mine, nMine = byAddress(fast[name])
    local began = os.clock()
    local list = Util.findAll(name)
    local ms = (os.clock() - began) * 1000
    local slow, nSlow = byAddress(list)
    Log.debug("CHECK %s: fast %d, slow %d (%.0f ms)", name, nMine, nSlow, ms)
    logMissing("only slow", slow, mine)
    logMissing("only fast", mine, slow)
    return false
end

--- Drop a comparison that didn't finish (map closed, zone change).
--- @return nil
function SearchCheck.reset()
    job, fast = nil, {}
end

return SearchCheck
