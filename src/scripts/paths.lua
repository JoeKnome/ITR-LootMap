--[[
  Resolve on-disk paths for LootMap config.ini / runtime.lua.

  ITR runs UE4SS from Content/Paks (override). CWD is typically Win64, so we try
  several relative candidates. First readable hit wins and is cached.
]]

local Paths = {}

--- Deployed mod folder name under LuaMods (must match package / mods.txt).
local MOD_FOLDER = "LootMap"

--- Cached absolute-or-relative root once discovered.
--- @type string|nil
local cachedRoot = nil

--- Build ordered candidate paths for the LootMap mod root.
--- Prefers IterateGameDirectories absolute hits when available.
--- @return string[] candidate directory paths (forward-slash friendly)
local function candidateRoots()
    local list = {
        "./LuaMods/" .. MOD_FOLDER,
        "../LuaMods/" .. MOD_FOLDER,
        "../../Content/Paks/LuaMods/" .. MOD_FOLDER,
        "./Content/Paks/LuaMods/" .. MOD_FOLDER,
    }

    if type(IterateGameDirectories) == "function" then
        pcall(function()
            local tree = IterateGameDirectories()
            if tree == nil then
                return
            end

            --- Depth-limited walk of IterateGameDirectories tree for MOD_FOLDER.
            --- @param node table directory node
            --- @param depth integer current depth
            --- @return nil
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

--- Return whether path looks like a deployed LootMap root (enabled.txt or main.lua).
--- @param path string directory to probe
--- @return boolean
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

--- Resolve and cache the LootMap mod root directory for config/runtime I/O.
--- @return string|nil mod root path (may be a best-effort candidate if not found yet)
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
    cachedRoot = candidateRoots()[1]
    return cachedRoot
end

--- Full path to the player's config.ini (created by the mod on first load).
--- @return string
function Paths.configFile()
    return Paths.modRoot() .. "/config.ini"
end

--- Full path to the config.lua that LootMap 1.x shipped (read once to migrate).
--- @return string
function Paths.legacyConfigFile()
    return Paths.modRoot() .. "/config.lua"
end

--- Full path to mod-owned runtime.lua (visibility persistence).
--- @return string
function Paths.runtimeFile()
    return Paths.modRoot() .. "/runtime.lua"
end

return Paths
