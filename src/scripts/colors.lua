--[[
  RGB authoring → Unreal LinearColor, with MissionStart intrinsic compensation.

  SetColorAndOpacity multiplies the widget texture. If the ring is baked non-white,
  we divide the target by the intrinsic so the on-paper result matches config RGB.
]]

local Colors = {}

local intrinsicLinear = nil -- { R, G, B } in 0–1, or nil until known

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
function Colors.rgb255ToLinear(rgb)
    return {
        R = clamp01((tonumber(rgb.R) or 0) / 255),
        G = clamp01((tonumber(rgb.G) or 0) / 255),
        B = clamp01((tonumber(rgb.B) or 0) / 255),
        A = 1,
    }
end

--- @param rgb { R: number, G: number, B: number }|nil
function Colors.setIntrinsicFromRgb255(rgb)
    if rgb == nil then
        return
    end
    intrinsicLinear = Colors.rgb255ToLinear(rgb)
    intrinsicLinear.A = nil
end

--- @param linear { R: number, G: number, B: number }
function Colors.setIntrinsicFromLinear(linear)
    if linear == nil then
        return
    end
    intrinsicLinear = {
        R = clamp01(tonumber(linear.R) or 1),
        G = clamp01(tonumber(linear.G) or 1),
        B = clamp01(tonumber(linear.B) or 1),
    }
end

function Colors.hasIntrinsic()
    return intrinsicLinear ~= nil
end

--- Target config RGB → tint to apply on MissionStart.
--- @param rgb { R: number, G: number, B: number }
--- @return { R: number, G: number, B: number, A: number }
function Colors.compensatedTint(rgb)
    local target = Colors.rgb255ToLinear(rgb)
    local i = intrinsicLinear
    if i == nil then
        return target
    end

    local function channel(t, b)
        -- Avoid blow-up on near-black baked channels.
        if b < 0.04 then
            return clamp01(t)
        end
        return clamp01(t / b)
    end

    return {
        R = channel(target.R, i.R),
        G = channel(target.G, i.G),
        B = channel(target.B, i.B),
        A = 1,
    }
end

--- Read default ColorAndOpacity from a freshly created MissionStart widget image.
--- @param img any UImage
--- @return boolean
function Colors.captureIntrinsicFromImage(img)
    if img == nil then
        return false
    end
    local ok, color = pcall(function()
        return img.ColorAndOpacity or img:GetColorAndOpacity()
    end)
    if not ok or color == nil then
        return false
    end
    local r = tonumber(color.R) or tonumber(color.SpecifiedColor and color.SpecifiedColor.R)
    local g = tonumber(color.G) or tonumber(color.SpecifiedColor and color.SpecifiedColor.G)
    local b = tonumber(color.B) or tonumber(color.SpecifiedColor and color.SpecifiedColor.B)
    -- Slate FLinearColor sometimes nested under SpecifiedColor
    if (r == nil or g == nil or b == nil) and color.SpecifiedColor then
        r = tonumber(color.SpecifiedColor.R)
        g = tonumber(color.SpecifiedColor.G)
        b = tonumber(color.SpecifiedColor.B)
    end
    if r == nil or g == nil or b == nil then
        return false
    end
    -- If already ~white, store as white (no compensation).
    Colors.setIntrinsicFromLinear({ R = r, G = g, B = b })
    print(string.format(
        "[LootMap] MissionStart intrinsic ~ (%.3f, %.3f, %.3f)\n",
        intrinsicLinear.R,
        intrinsicLinear.G,
        intrinsicLinear.B
    ))
    return true
end

return Colors
