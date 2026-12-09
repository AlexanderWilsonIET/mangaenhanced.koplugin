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
-- The frame may sit inside a white page margin. Returns the box inside the
-- frame, in the image's pixel coordinates, or nil when there is no dark frame.
function Geometry.darkBorderBox(get, w, h, opts)
    opts = opts or {}
    local dark_level = opts.dark_level or 160  -- below this counts as dark
    local light_level = opts.light_level or 200 -- above this counts as white margin
    -- Share of a line that must match. Strict, so that a page number or any
    -- other mark in the margin or frame counts as content and stops the trim.
    local min_share = opts.min_share or 0.995
    local step = opts.step or 2                 -- sample every N pixels along a line
    local max_trim = opts.max_trim or 0.35      -- a frame thicker than this is a dark page
    local pad_pct = opts.pad_pct or 3           -- dark edge kept around the content, % of page
    local min_gain = opts.min_gain or 10        -- skip when the frame is under this % of the area
    if w <= 0 or h <= 0 then return nil end

    -- Share of samples along a row (or column) that are dark / light.
    local function shares(span0, span1, read)
        local len = span1 - span0 + 1
        if len <= 0 then return 0, 0 end
        local n = math.max(1, math.min(len, math.ceil(len / step)))
        local dark, light = 0, 0
        for i = 0, n - 1 do
            local v = read(span0 + math.floor((i + 0.5) * len / n))
            if v < dark_level then dark = dark + 1 elseif v > light_level then light = light + 1 end
        end
        return dark / n, light / n
    end
    local function rowShares(y, x0, x1) return shares(x0, x1, function(x) return get(x, y) end) end
    local function colShares(x, y0, y1) return shares(y0, y1, function(y) return get(x, y) end) end
    local function rowDark(y, x0, x1) local d = rowShares(y, x0, x1); return d >= min_share end
    local function rowLight(y, x0, x1) local _, l = rowShares(y, x0, x1); return l >= min_share end
    local function colDark(x, y0, y1) local d = colShares(x, y0, y1); return d >= min_share end
    local function colLight(x, y0, y1) local _, l = colShares(x, y0, y1); return l >= min_share end

    -- 1. Step over any white page margin.
    local top, bottom, left, right = 0, h - 1, 0, w - 1
    while top < bottom and rowLight(top, 0, w - 1) do top = top + 1 end
    while bottom > top and rowLight(bottom, 0, w - 1) do bottom = bottom - 1 end
    while left < right and colLight(left, top, bottom) do left = left + 1 end
    while right > left and colLight(right, top, bottom) do right = right - 1 end
    local ow, oh = right - left + 1, bottom - top + 1
    if ow < w * 0.3 or oh < h * 0.3 then return nil end -- mostly white page
    local o_top, o_bottom, o_left, o_right = top, bottom, left, right
    -- Rows that are almost all white (a page number in a white margin, say)
    -- are left out when testing the side columns for dark.
    local loose = 0.95
    local c_top, c_bottom = o_top, o_bottom
    while c_top < c_bottom and select(2, rowShares(c_top, o_left, o_right)) >= loose do c_top = c_top + 1 end
    while c_bottom > c_top and select(2, rowShares(c_bottom, o_left, o_right)) >= loose do c_bottom = c_bottom - 1 end

    -- 2. Step over the dark frame.
    local max_y, max_x = math.floor(oh * max_trim), math.floor(ow * max_trim)
    while top - o_top < max_y and rowDark(top, o_left, o_right) do top = top + 1 end
    while o_bottom - bottom < max_y and rowDark(bottom, o_left, o_right) do bottom = bottom - 1 end
    local ct, cb = math.max(top, c_top), math.min(bottom, c_bottom)
    while left - o_left < max_x and colDark(left, ct, cb) do left = left + 1 end
    while o_right - right < max_x and colDark(right, ct, cb) do right = right - 1 end

    -- A "frame" reaching the limit means a dark page, not a frame.
    if top - o_top >= max_y or o_bottom - bottom >= max_y
            or left - o_left >= max_x or o_right - right >= max_x then
        return nil
    end
    -- Only count it as a frame if at least two sides have a real dark band.
    local band_y, band_x = math.max(2, oh * 0.01), math.max(2, ow * 0.01)
    local sides = 0
    if top - o_top >= band_y then sides = sides + 1 end
    if o_bottom - bottom >= band_y then sides = sides + 1 end
    if left - o_left >= band_x then sides = sides + 1 end
    if o_right - right >= band_x then sides = sides + 1 end
    if sides < 2 then return nil end

    -- 3. Not worth cropping: leave the black where it is.
    local inner = (right - left + 1) * (bottom - top + 1)
    if (1 - inner / (ow * oh)) * 100 < min_gain then return nil end
    -- 4. Keep a dark edge around the content, like the normal crop's margin.
    local pad_x, pad_y = math.floor(w * pad_pct / 100), math.floor(h * pad_pct / 100)
    local box = {
        x0 = math.max(o_left, left - pad_x), y0 = math.max(o_top, top - pad_y),
        x1 = math.min(o_right, right + pad_x) + 1, y1 = math.min(o_bottom, bottom + pad_y) + 1,
    }
    return box
end

--- Grows a box to the given width/height ratio, keeping it centred where it
-- can and inside the page (native {w, h}). Used so a cropped framed page fills
-- the screen with its own dark frame instead of the reader's white background.
function Geometry.fitAspect(box, native, aspect)
    if not aspect or aspect <= 0 then return box end
    local r = Geometry.copy(box)
    local bw, bh = r.x1 - r.x0, r.y1 - r.y0
    if bw <= 0 or bh <= 0 then return box end
    local function grow(lo, hi, want, limit)
        want = math.min(want, limit)
        local extra = want - (hi - lo)
        if extra <= 0 then return lo, hi end
        lo, hi = lo - extra / 2, hi + extra / 2
        if lo < 0 then hi, lo = hi - lo, 0 end
        if hi > limit then lo, hi = math.max(0, lo - (hi - limit)), limit end
        return lo, hi
    end
    if bw / bh < aspect then
        r.x0, r.x1 = grow(r.x0, r.x1, bh * aspect, native.w)
    else
        r.y0, r.y1 = grow(r.y0, r.y1, bw / aspect, native.h)
    end
    return r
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
