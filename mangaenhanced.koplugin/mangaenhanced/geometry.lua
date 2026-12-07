-- Pure box maths, kept free of KOReader dependencies so it can be unit tested.
-- Boxes are tables { x0, y0, x1, y1 } in page coordinates.
local Geometry = {}

function Geometry.area(b)
    return math.max(0, b.x1 - b.x0) * math.max(0, b.y1 - b.y0)
end

function Geometry.copy(b)
    return { x0 = b.x0, y0 = b.y0, x1 = b.x1, y1 = b.y1 }
end

function Geometry.fullPage(native)
    return { x0 = 0, y0 = 0, x1 = native.w, y1 = native.h }
end

--- Share of the page area that a box covers (0..1).
function Geometry.coverage(b, native)
    if not b or not native or native.w <= 0 or native.h <= 0 then return nil end
    return Geometry.area(b) / (native.w * native.h)
end

--- Smart crop: the full page when the box covers less than pct% of it.
-- Returns the box to use and the coverage ratio.
function Geometry.smartCrop(b, native, pct)
    local ratio = Geometry.coverage(b, native)
    if not ratio or not pct or pct <= 0 then return b, ratio end
    if ratio < pct / 100 then
        return Geometry.fullPage(native), ratio
    end
    return b, ratio
end

--- Box as fractions of the page, so pages of different sizes can be compared.
function Geometry.normalise(b, native)
    return { x0 = b.x0 / native.w, y0 = b.y0 / native.h, x1 = b.x1 / native.w, y1 = b.y1 / native.h }
end

function Geometry.denormalise(n, native)
    return { x0 = n.x0 * native.w, y0 = n.y0 * native.h, x1 = n.x1 * native.w, y1 = n.y1 * native.h }
end

local function median(list)
    table.sort(list)
    local n = #list
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return (list[n / 2] + list[n / 2 + 1]) / 2
end

--- Per-edge median of a list of (normalised) boxes.
function Geometry.medianBox(boxes)
    if #boxes == 0 then return nil end
    local xs0, ys0, xs1, ys1 = {}, {}, {}, {}
    for i, b in ipairs(boxes) do
        xs0[i], ys0[i], xs1[i], ys1[i] = b.x0, b.y0, b.x1, b.y1
    end
    return { x0 = median(xs0), y0 = median(ys0), x1 = median(xs1), y1 = median(ys1) }
end

--- Smallest box containing both. Never smaller than either, so no art is cut.
function Geometry.union(a, b)
    return {
        x0 = math.min(a.x0, b.x0), y0 = math.min(a.y0, b.y0),
        x1 = math.max(a.x1, b.x1), y1 = math.max(a.y1, b.y1),
    }
end

function Geometry.clamp(b, native)
    return {
        x0 = math.max(0, b.x0), y0 = math.max(0, b.y0),
        x1 = math.min(native.w, b.x1), y1 = math.min(native.h, b.y1),
    }
end

--- A page is a double-page spread when it is clearly wider than it is tall.
function Geometry.isSpread(native, min_ratio)
    if not native or native.h <= 0 then return false end
    return native.w / native.h >= (min_ratio or 1.1)
end

--- A page is blank when the detected content is empty or tiny.
function Geometry.isBlank(raw, native, max_pct)
    if not raw or not native then return false end
    if raw.x1 - raw.x0 <= 0 or raw.y1 - raw.y0 <= 0 then return true end
    local ratio = Geometry.coverage(raw, native)
    return ratio ~= nil and ratio < (max_pct or 0.5) / 100
end

--- Dark border detection, for pages framed in black or grey (for example
-- flashbacks). get(x, y) returns 0 (black) to 255 (white) for a w × h image.
-- Returns the box inside the border, in the image's pixel coordinates, or nil
-- when the page has no dark border.
function Geometry.darkBorderBox(get, w, h, opts)
    opts = opts or {}
    local dark_level = opts.dark_level or 140 -- below this counts as dark
    local min_share = opts.min_share or 0.95  -- share of a line that must be dark
    local samples = opts.samples or 100
    local max_trim = opts.max_trim or 0.35    -- never trim more than this per side
    if w <= 0 or h <= 0 then return nil end

    local function rowIsBorder(y)
        local dark = 0
        for i = 0, samples - 1 do
            if get(math.floor((i + 0.5) * w / samples), y) < dark_level then dark = dark + 1 end
        end
        return dark >= samples * min_share
    end
    local function colIsBorder(x, y0, y1)
        local n = math.min(samples, y1 - y0 + 1)
        if n <= 0 then return false end
        local dark = 0
        for i = 0, n - 1 do
            if get(x, y0 + math.floor((i + 0.5) * (y1 - y0 + 1) / n)) < dark_level then dark = dark + 1 end
        end
        return dark >= n * min_share
    end

    local top, bottom, left, right = 0, h - 1, 0, w - 1
    local max_y, max_x = math.floor(h * max_trim), math.floor(w * max_trim)
    while top < max_y and rowIsBorder(top) do top = top + 1 end
    while (h - 1 - bottom) < max_y and rowIsBorder(bottom) do bottom = bottom - 1 end
    while left < max_x and colIsBorder(left, top, bottom) do left = left + 1 end
    while (w - 1 - right) < max_x and colIsBorder(right, top, bottom) do right = right - 1 end

    -- A "border" reaching the trim limit means a dark page, not a frame.
    if top >= max_y or (h - 1 - bottom) >= max_y or left >= max_x or (w - 1 - right) >= max_x then
        return nil
    end
    -- Only count it as a dark border if at least two sides have a real band.
    local min_band_y, min_band_x = math.max(2, h * 0.01), math.max(2, w * 0.01)
    local sides = 0
    if top >= min_band_y then sides = sides + 1 end
    if (h - 1 - bottom) >= min_band_y then sides = sides + 1 end
    if left >= min_band_x then sides = sides + 1 end
    if (w - 1 - right) >= min_band_x then sides = sides + 1 end
    if sides < 2 then return nil end
    return { x0 = left, y0 = top, x1 = right + 1, y1 = bottom + 1 }
end

--- Overlap of two boxes, or nil if they don't overlap.
function Geometry.intersect(a, b)
    local r = {
        x0 = math.max(a.x0, b.x0), y0 = math.max(a.y0, b.y0),
        x1 = math.min(a.x1, b.x1), y1 = math.min(a.y1, b.y1),
    }
    if r.x1 <= r.x0 or r.y1 <= r.y0 then return nil end
    return r
end

return Geometry
