--[[--
Smart crop: a size threshold for KOReader's auto page crop.

With "Page crop: auto", KOReader finds each page's content box and zooms it to
fill the screen. On near-blank pages (a small drawing between chapters) the box
is tiny, so the page is enlarged many times over, which is slow and rarely
wanted. If the box covers less than the threshold share of the page area, the
full page is used instead.

KoptInterface is a shared singleton used by PDF, CBZ/CBR and DjVu documents, so
the patch is applied once at load time.
--]]

local Document = require("document/document")
local KoptInterface = require("document/koptinterface")
local logger = require("logger")
local Settings = require("mangaenhanced/settings")

local SmartCrop = {
    DEFAULT_PCT = 80,
}

function SmartCrop.isEnabled()
    return Settings.isTrue("smartcrop_enabled", true)
end

function SmartCrop.getPct()
    return Settings.read("smartcrop_pct", SmartCrop.DEFAULT_PCT)
end

--- Returns the bbox to use, given the auto-detected one.
-- Pure function, so it can be unit tested.
function SmartCrop.filter(bbox, native, pct)
    if not bbox or not native or native.w <= 0 or native.h <= 0 then
        return bbox, nil
    end
    if not pct or pct <= 0 then
        return bbox, nil
    end
    local crop_area = math.max(0, bbox.x1 - bbox.x0) * math.max(0, bbox.y1 - bbox.y0)
    local ratio = crop_area / (native.w * native.h)
    if ratio < pct / 100 then
        return { x0 = 0, y0 = 0, x1 = native.w, y1 = native.h }, ratio
    end
    return bbox, ratio
end

function SmartCrop.install()
    if KoptInterface._mangaenhanced_orig_getAutoBBox then
        return
    end
    local orig = KoptInterface.getAutoBBox
    KoptInterface._mangaenhanced_orig_getAutoBBox = orig

    function KoptInterface:getAutoBBox(doc, pageno)
        -- The original result is cached per page in DocCache. Never modify it.
        local bbox = orig(self, doc, pageno)
        if not SmartCrop.isEnabled() then
            return bbox
        end
        local native = Document.getNativePageDimensions(doc, pageno)
        local result, ratio = SmartCrop.filter(bbox, native, SmartCrop.getPct())
        if result ~= bbox then
            logger.dbg("MangaEnhanced: page", pageno, "crop covers",
                       string.format("%.1f%%", ratio * 100), "of page, not cropping")
        end
        return result
    end
end

return SmartCrop
