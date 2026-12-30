--[[
  Runs the mod's work in small steps, one per frame, on the game thread.

  The player's tick is the clock. UE4SS timers (ExecuteWithDelay) are only a
  fallback: on 3.0.1 they run on a second thread that shares this Lua state
  with the game thread and takes no lock, so real work there can corrupt
  memory. When nothing is running, the tick callback returns at once.
]]

local Log = require("log")

local Frame = {}

--- Fallback step interval when the player's tick isn't hooked (ms).
local FALLBACK_MS = 15

--- Give up on a job after this many steps that never came back.
local MAX_ABORTS = 20

--- The running job, or nil. Returns true while it needs another frame.
--- @type (fun(): boolean)|nil
local job = nil

--- True once the player's tick has called Frame.tick.
local ticking = false

--- True while the fallback timer is waiting to run a step.
local timerWaiting = false

--- True during a step. Still true at the next one when UE4SS ended the step
--- half way: a member call on a dead object does that, and pcall can't stop it.
local inStep = false

--- Steps of the current job that never came back.
local aborts = 0

--- Run one step of the current job, if there is one.
--- @return nil
local function step()
    if job == nil then
        return
    end
    if inStep then
        aborts = aborts + 1
        Log.debug("a step was cut short by UE4SS (%d)", aborts)
        if aborts >= MAX_ABORTS then
            job, inStep = nil, false
            return
        end
    end
    inStep = true
    local current = job
    local ok, more = pcall(current)
    inStep = false
    if not ok then
        Log.debug("step error: %s", tostring(more))
        aborts = aborts + 1
        more = aborts < MAX_ABORTS
    end
    if not more and job == current then
        job = nil
    end
end

--- Queue the next fallback step on the game thread.
--- @return nil
local function pump()
    if ticking or timerWaiting or job == nil then
        return
    end
    timerWaiting = true
    ExecuteWithDelay(FALLBACK_MS, function()
        ExecuteInGameThread(function()
            timerWaiting = false
            pump() -- first, so a cut-short step doesn't stop the job
            step()
        end)
    end)
end

--- Player tick callback: run one step. Must stay cheap when idle.
--- @return nil
function Frame.tick()
    ticking = true
    if job ~= nil then
        step()
    end
end

--- Start a job, replacing any other. Its first step runs on a later frame.
--- @param fn fun(): boolean returns true while it needs another frame
--- @return nil
function Frame.run(fn)
    job = fn
    aborts, inStep = 0, false
    pump()
end

--- Drop the running job.
--- @return nil
function Frame.stop()
    job = nil
end

return Frame
