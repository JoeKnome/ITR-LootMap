--[[
  RGB (0–255) → Unreal LinearColor for marker image tint.
]]

local Colors = {}

local function clamp01(x)
    if x < 0 then
        return 0
    end
    if x > 1 then
        return 1
    end
    return x
end

--- @param rgb { R: number, G: number, B: number }
--- @return { R: number, G: number, B: number, A: number }
function Colors.tintFromRgb255(rgb)
    return {
        R = clamp01((tonumber(rgb.R) or 0) / 255),
        G = clamp01((tonumber(rgb.G) or 0) / 255),
        B = clamp01((tonumber(rgb.B) or 0) / 255),
        A = 1,
    }
end

return Colors
