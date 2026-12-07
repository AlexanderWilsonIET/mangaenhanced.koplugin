-- Run from the repo root: luajit spec/smartcrop_spec.lua
-- Stubs the KOReader modules the plugin needs, then checks the crop logic.
local settings = {}
G_reader_settings = {
    readSetting = function(_, k, d) if settings[k] == nil then return d end return settings[k] end,
    nilOrTrue = function(_, k) return settings[k] == nil or settings[k] == true end,
    isTrue = function(_, k) return settings[k] == true end,
}
local Kopt = { getAutoBBox = function(_, doc, p) return doc.boxes[p] end }
package.preload["document/koptinterface"] = function() return Kopt end
package.preload["document/document"] = function()
    return { getNativePageDimensions = function() return { w = 1000, h = 1500 } end }
end
package.preload["logger"] = function() return { dbg = function() end } end
package.path = "mangaenhanced.koplugin/?.lua;" .. package.path

local SmartCrop = require("mangaenhanced/smartcrop")
SmartCrop.install()
SmartCrop.install() -- installing twice must not wrap twice
assert(Kopt._mangaenhanced_orig_getAutoBBox ~= Kopt.getAutoBBox)

local doc = { boxes = {
    { x0 = 0, y0 = 0, x1 = 950, y1 = 1450 },      -- 91.8% of the page
    { x0 = 700, y0 = 1200, x1 = 950, y1 = 1450 }, -- 4.2%: small drawing
    { x0 = 50, y0 = 50, x1 = 850, y1 = 1300 },    -- 66.7%
} }
local function box(p)
    local b = Kopt:getAutoBBox(doc, p)
    return string.format("%d,%d,%d,%d", b.x0, b.y0, b.x1, b.y1)
end

assert(box(1) == "0,0,950,1450", "large content is cropped")
assert(box(2) == "0,0,1000,1500", "small content is not cropped")
assert(box(3) == "0,0,1000,1500", "66% is under the 80% default")
settings.mangaenhanced_smartcrop_pct = 50
assert(box(3) == "50,50,850,1300", "threshold setting is used")
settings.mangaenhanced_smartcrop_enabled = false
assert(box(2) == "700,1200,950,1450", "turning it off restores normal crop")
assert(doc.boxes[2].x0 == 700, "cached bbox is never modified")
print("smartcrop: all tests passed")
