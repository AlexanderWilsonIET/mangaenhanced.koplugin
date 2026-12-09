--[[--
Crop engine. Replaces KoptInterface:getAutoBBox (used by "Page crop: auto" for
PDF, CBZ/CBR and DjVu) with a version that:

- keeps KOReader's own detection and its fallback for near-empty pages,
- applies Smart crop (no crop when the content is a small part of the page),
- applies Steady crop (a page's box is grown to match its neighbours, so the
  art doesn't change size from page to page),
- exposes the raw detected box, so blank pages can be recognised.

If anything here fails, KOReader's original function is used instead.
--]]

local CacheItem = require("cacheitem")
local DocCache = require("document/doccache")
local Document = require("document/document")
local KoptInterface = require("document/koptinterface")
local logger = require("logger")
local Geometry = require("mangaenhanced/geometry")
local Settings = require("mangaenhanced/settings")

local Crop = {
    DEFAULT_SMART_PCT = 80,
    DEFAULT_STEADY_WINDOW = 10,
    BLANK_PCT = 1,
    -- normalised boxes of cropped pages, per open document: history[doc][pageno]
    history = setmetatable({}, { __mode = "k" }),
}

--- Width/height ratio of the screen, or nil when unknown.
function Crop.screenAspect()
    local ok, Device = pcall(require, "device")
    if not ok or not Device or not Device.screen then return nil end
    local w, h = Device.screen:getWidth(), Device.screen:getHeight()
    if w and h and h > 0 then return w / h end
end

function Crop.smartEnabled() return Settings.isTrue("smartcrop_enabled", true) end
function Crop.smartPct() return Settings.read("smartcrop_pct", Crop.DEFAULT_SMART_PCT) end
function Crop.steadyEnabled() return Settings.isTrue("steadycrop_enabled", true) end
function Crop.steadyWindow() return Settings.read("steadycrop_window", Crop.DEFAULT_STEADY_WINDOW) end
function Crop.darkBorderEnabled() return Settings.isTrue("darkborder_enabled", true) end
function Crop.blankPct() return Settings.read("skipblank_pct", Crop.BLANK_PCT) end

--- Pixel reader for the page bitmap k2pdfopt rendered (WILLUSBITMAP).
local function bitmapReader(bmp)
    local data, w, h, bpp = bmp.data, bmp.width, bmp.height, bmp.bpp
    if data == nil or w <= 0 or h <= 0 then return nil end
    local bytes = bpp == 24 and 3 or (bpp == 32 and 4 or 1)
    local stride = w * bytes
    local bottom_up = bmp.type == 1 -- WILLUSBITMAP_TYPE_WIN32 rows are stored bottom-up
    return function(x, y)
        local row = bottom_up and (h - 1 - y) or y
        local i = row * stride + x * bytes
        if bytes == 1 then return data[i] end
        return (data[i] + data[i + 1] + data[i + 2]) / 3
    end, w, h
end

--- Box inside a dark page border, in page coordinates, or nil.
function Crop.darkBorderFromContext(kc)
    local get, w, h = bitmapReader(kc.src)
    if not get then return nil end
    local box = Geometry.darkBorderBox(get, w, h)
    if not box then return nil end
    local z = kc.zoom
    return { x0 = box.x0 / z, y0 = box.y0 / z, x1 = box.x1 / z, y1 = box.y1 / z }
end

local function nativeSize(doc, pageno)
    return Document.getNativePageDimensions(doc, pageno)
end

--- Raw box from KOReader's detector (k2pdfopt), cached like the original.
function Crop.getRawBBox(kopt, doc, pageno)
    local native = nativeSize(doc, pageno)
    local full = Geometry.fullPage(native)
    local dark_border = Crop.darkBorderEnabled()
    local hash_list = { "mangaenhanced_rawbbox2", dark_border and "darkborder" or "plain" }
    kopt:getContextHash(doc, pageno, full, hash_list)
    local hash = table.concat(hash_list, "|")
    local cached = DocCache:check(hash)
    if cached then
        return cached.me_rawbbox
    end
    local page = doc._document:openPage(pageno)
    local kc = kopt:createContext(doc, pageno, full)
    page:getPagePix(kc, doc.render_mode, doc.configurable.background_cleanup)
    -- Scan for a dark frame before k2pdfopt works on the bitmap.
    local ok, inner = true, nil
    if dark_border then
        ok, inner = pcall(Crop.darkBorderFromContext, kc)
    end
    local x0, y0, x1, y1 = kc:getAutoBBox()
    local raw = { x0 = x0, y0 = y0, x1 = x1, y1 = y1 }
    if dark_border then
        if ok and inner then
            -- The detector sees a dark frame as content; keep only what's inside it.
            raw = Geometry.intersect(raw, inner) or inner
            raw.dark_border = true
            logger.dbg("MangaEnhanced: page", pageno, "has a dark border")
        elseif not ok then
            logger.warn("MangaEnhanced: dark border check failed:", inner)
        end
    end
    page:close()
    kc:free()
    DocCache:insert(hash, CacheItem:new{ me_rawbbox = raw, size = 160 })
    return raw
end

--- Safe wrapper: nil when detection is not possible.
function Crop.tryRawBBox(doc, pageno)
    local ok, raw = pcall(Crop.getRawBBox, KoptInterface, doc, pageno)
    if ok then return raw end
    logger.warn("MangaEnhanced: page content detection failed:", raw)
end

function Crop.isBlank(doc, pageno)
    local raw = Crop.tryRawBBox(doc, pageno)
    return Geometry.isBlank(raw, nativeSize(doc, pageno), Crop.blankPct())
end

function Crop.isSpread(doc, pageno)
    return Geometry.isSpread(nativeSize(doc, pageno))
end

function Crop.forget(doc)
    Crop.history[doc] = nil
end

--- Steady crop: grow the box to cover the median box of nearby cropped pages.
function Crop.steady(doc, pageno, bbox, native)
    local hist = Crop.history[doc]
    if not hist then return bbox end
    local window = Crop.steadyWindow()
    local near = {}
    for p = pageno - window, pageno + window do
        if hist[p] then table.insert(near, hist[p]) end
    end
    if #near < 3 then return bbox end
    local med = Geometry.denormalise(Geometry.medianBox(near), native)
    return Geometry.clamp(Geometry.union(bbox, med), native)
end

--- Applies Smart crop and Steady crop to KOReader's box.
function Crop.adjust(doc, pageno, bbox, native)
    -- A framed page is full of panels even when the frame is wide, so Smart crop
    -- doesn't apply to it.
    if Crop.smartEnabled() and not bbox.dark_border then
        local result, ratio = Geometry.smartCrop(bbox, native, Crop.smartPct())
        if result ~= bbox then
            logger.dbg("MangaEnhanced: page", pageno, "content covers",
                       string.format("%.1f%%", (ratio or 0) * 100), "of page, not cropping")
            return result
        end
    end
    if bbox.dark_border then
        -- Framed pages stay out of the history (neighbours must not grow the box
        -- back over the frame), and the screen's spare space is filled with the
        -- page's own frame rather than the reader's white background.
        local fitted = Geometry.fitAspect(bbox, native, Crop.screenAspect())
        fitted.dark_border = true
        return fitted
    end
    if Geometry.isSpread(native) then
        -- Spreads have a different shape: keep them out of the history.
        return bbox
    end
    Crop.history[doc] = Crop.history[doc] or {}
    Crop.history[doc][pageno] = Geometry.normalise(bbox, native)
    if Crop.steadyEnabled() then
        return Crop.steady(doc, pageno, bbox, native)
    end
    return bbox
end

function Crop.install()
    if KoptInterface._mangaenhanced_orig_getAutoBBox then return end
    local orig = KoptInterface.getAutoBBox
    KoptInterface._mangaenhanced_orig_getAutoBBox = orig

    function KoptInterface:getAutoBBox(doc, pageno)
        local native = nativeSize(doc, pageno)
        local ok, raw = pcall(Crop.getRawBBox, self, doc, pageno)
        local bbox
        if ok and raw then
            -- KOReader's own rule: ignore detections under 10% in both directions.
            if (raw.x1 - raw.x0) / native.w > 0.1 or (raw.y1 - raw.y0) / native.h > 0.1 then
                bbox = Geometry.copy(raw)
                bbox.dark_border = raw.dark_border
            else
                bbox = Geometry.copy(Document.getPageBBox(doc, pageno))
            end
        else
            logger.warn("MangaEnhanced: falling back to KOReader auto crop:", raw)
            bbox = Geometry.copy(orig(self, doc, pageno))
        end
        local ok2, adjusted = pcall(Crop.adjust, doc, pageno, bbox, native)
        if ok2 and adjusted then return adjusted end
        logger.warn("MangaEnhanced: crop adjustment failed:", adjusted)
        return bbox
    end
end

return Crop
