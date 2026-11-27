--[[
  RGB (0–255) → Unreal LinearColor for marker image tint.

  MissionStart looks correct with a straight multiply on this game build;
  no intrinsic baked-tint compensation.
]]

local Colors = {}

--- Clamp a number into [0, 1].
--- @param x number input
--- @return number clamped value
local function clamp01(x)
    if x < 0 then
        return 0
    end
    if x > 1 then
        return 1
    end
    return x
end

--- Convert authoring RGB (0–255) to an Unreal LinearColor table for SetColorAndOpacity.
--- @param rgb { R: number, G: number, B: number } 8-bit channels from config
--- @return { R: number, G: number, B: number, A: number } linear color with A=1
function Colors.tintFromRgb255(rgb)
    return {
        R = clamp01((tonumber(rgb.R) or 0) / 255),
        G = clamp01((tonumber(rgb.G) or 0) / 255),
        B = clamp01((tonumber(rgb.B) or 0) / 255),
        A = 1,
    }
end

return Colors
