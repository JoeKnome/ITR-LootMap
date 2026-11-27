--[[
  Resolve on-disk paths for LootMap config / runtime.

  ITR runs UE4SS from Content/Paks (override). CWD is typically Win64, so we try
  several relative candidates. First writable/readable hit wins and is cached.
]]

local Paths = {}

local MOD_FOLDER = "LootMap"
local cachedRoot = nil

local function candidateRoots()
    local list = {
        "./LuaMods/" .. MOD_FOLDER,
        "../LuaMods/" .. MOD_FOLDER,
        "../../Content/Paks/LuaMods/" .. MOD_FOLDER,
        "./Content/Paks/LuaMods/" .. MOD_FOLDER,
    }

    -- Prefer absolute path from UE4SS directory walk when available.
    if type(IterateGameDirectories) == "function" then
        pcall(function()
            local tree = IterateGameDirectories()
            if tree == nil then
                return
            end
            local function walk(node, depth)
                if node == nil or depth > 8 then
                    return
                end
                if node.__absolute_path and node.__name == MOD_FOLDER then
                    table.insert(list, 1, node.__absolute_path)
                end
                for k, child in pairs(node) do
                    if type(k) == "string" and string.sub(k, 1, 2) ~= "__" and type(child) == "table" then
                        walk(child, depth + 1)
                    end
                end
            end
            walk(tree, 0)
        end)
    end

    return list
end

local function dirLooksLikeModRoot(path)
    local f = io.open(path .. "/enabled.txt", "r")
    if f then
        f:close()
        return true
    end
    f = io.open(path .. "/Scripts/main.lua", "r")
    if f then
        f:close()
        return true
    end
    f = io.open(path .. "/scripts/main.lua", "r")
    if f then
        f:close()
        return true
    end
    return false
end

--- @return string|nil
function Paths.modRoot()
    if cachedRoot and dirLooksLikeModRoot(cachedRoot) then
        return cachedRoot
    end
    for _, path in ipairs(candidateRoots()) do
        local normalized = path:gsub("\\", "/")
        if dirLooksLikeModRoot(normalized) then
            cachedRoot = normalized
            return cachedRoot
        end
    end
    -- Last resort: first candidate (deploy may create files on write).
    cachedRoot = candidateRoots()[1]
    return cachedRoot
end

--- @return string
function Paths.configFile()
    return Paths.modRoot() .. "/config.lua"
end

--- @return string
function Paths.runtimeFile()
    return Paths.modRoot() .. "/runtime.lua"
end

return Paths
