--[[
  LootMap player config (edit this file; thumb controls never overwrite it).

  Deployed next to the mod as:  <LuaMods>/LootMap/config.lua
  Colors are 8-bit RGB (0–255). The mod converts and compensates for MissionStart's baked tint.
]]

return {
    -- When no runtime.lua exists yet, start with pins shown (true) or hidden (false).
    pinsDefaultShown = true,

    -- UpdateMarker ScaleMultiplier for all loot pins.
    pinScale = 0.4,

    -- Optional override if MissionStart's texture isn't white. nil = auto-probe once in-game.
    -- Example measured baked tint: missionStartIntrinsicRgb = { R = 255, G = 255, B = 255 },
    missionStartIntrinsicRgb = nil,

    types = {
        chests = {
            enabled = true,
            color = { R = 255, G = 114, B = 33 }, -- traffic-cone orange
        },
        guns = {
            enabled = true,
            color = { R = 5, G = 33, B = 248 }, -- royal blue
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
