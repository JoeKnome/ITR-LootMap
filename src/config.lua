--[[
  LootMap player config (edit this file; thumb controls never overwrite it).

  Deployed next to the mod as:  <LuaMods>/LootMap/config.lua
  Colors are 8-bit RGB (0–255), applied directly as Unreal linear tint.
]]

return {
    -- When no runtime.lua exists yet, start with pins shown (true) or hidden (false).
    pinsDefaultShown = true,

    -- UpdateMarker ScaleMultiplier for all loot pins.
    pinScale = 0.4,

    -- Verbose UE4SS console logging. false for end users; true in this repo for development.
    -- Hard default when the key is omitted is false.
    debugLogs = true,

    -- Paper-map filter category label position (stock marker text is black).
    filterLabel = {
        x = -39, -- paper-local; +X up, +Y right — above coord row, bottom-right
        y = 35,
    },

    types = {
        chests = {
            enabled = true,
            color = { R = 255, G = 114, B = 33 }, -- traffic-cone orange
        },
        guns = {
            enabled = true,
            color = { R = 5, G = 33, B = 248 }, -- royal blue
        },
        ammoCrates = {
            enabled = true,
            color = { R = 64, G = 224, B = 208 }, -- turquoise (guns subtype)
        },
        valuables = {
            enabled = true,
            color = { R = 3, G = 144, B = 48 }, -- emerald green
        },
        artifacts = {
            enabled = true,
            color = { R = 146, G = 22, B = 223 }, -- grape purple
        },
    },
}
