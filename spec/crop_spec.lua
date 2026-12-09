-- Exercises the getAutoBBox replacement with KOReader's detector stubbed out.
local H = dofile("spec/helper.lua")
local ffi = require("ffi")

local detections = {} -- pageno -> raw box
local bitmaps = {}    -- pageno -> fake WILLUSBITMAP
local cache = {}
local Kopt = {
    getAutoBBox = function() return { x0 = 1, y0 = 2, x1 = 999, y1 = 1499 } end, -- KOReader's original
    getContextHash = function(_, doc, pageno, _, list) table.insert(list, doc.file); table.insert(list, pageno) end,
    createContext = function(_, _, pageno)
        return {
            zoom = 1,
            src = bitmaps[pageno] or { data = nil, width = 0, height = 0, bpp = 8, type = 0 },
            getAutoBBox = function() local b = detections[pageno]; return b.x0, b.y0, b.x1, b.y1 end,
            free = function() end,
        }
    end,
}
package.preload["document/koptinterface"] = function() return Kopt end
package.preload["document/document"] = function()
    return {
        getNativePageDimensions = function() return { w = 1000, h = 1500 } end,
        getPageBBox = function() return { x0 = 0, y0 = 0, x1 = 1000, y1 = 1500 } end,
    }
end
package.preload["document/doccache"] = function()
    return { check = function(_, h) return cache[h] end, insert = function(_, h, v) cache[h] = v end }
end
package.preload["cacheitem"] = function() return { new = function(_, t) return t end } end
package.preload["logger"] = function() return { dbg = function() end, warn = function() end } end

local Crop = require("mangaenhanced/crop")
Crop.install()
Crop.install()
H.check(Kopt._mangaenhanced_orig_getAutoBBox ~= Kopt.getAutoBBox, "installed once")

local doc = {
    file = "book.cbz", configurable = {}, render_mode = 0,
    _document = { openPage = function() return { getPagePix = function() end, close = function() end } end },
}
local function box(p)
    local b = Kopt:getAutoBBox(doc, p)
    return string.format("%d,%d,%d,%d", b.x0, b.y0, b.x1, b.y1)
end

-- Smart crop
detections[1] = { x0 = 0, y0 = 0, x1 = 950, y1 = 1450 }
detections[2] = { x0 = 700, y0 = 1200, x1 = 950, y1 = 1450 }
H.check(box(1) == "0,0,950,1450", "normal page is cropped")
H.check(box(2) == "0,0,1000,1500", "small drawing is not cropped")
H.settings.mangaenhanced_smartcrop_enabled = false
H.check(box(2) == "700,1200,950,1450", "smart crop off restores normal crop")
H.settings.mangaenhanced_smartcrop_enabled = nil

-- Steady crop: pages 10-13 share a typical box, page 14 is tighter
for p = 10, 13 do detections[p] = { x0 = 50, y0 = 60, x1 = 950, y1 = 1440 } end
detections[14] = { x0 = 55, y0 = 70, x1 = 945, y1 = 1430 }
for p = 10, 13 do box(p) end
H.check(box(14) == "50,60,950,1440", "tight page grows to the typical box")
detections[15] = { x0 = 20, y0 = 60, x1 = 950, y1 = 1440 }
H.check(box(15) == "20,60,950,1440", "steady crop never cuts content")
H.settings.mangaenhanced_steadycrop_enabled = false
H.check(box(14) == "55,70,945,1430", "steady crop off keeps the page's own box")

-- Dark border: the detector reports the whole page, the bitmap has a frame
-- 150px wide on the sides and 100px top and bottom (77% of the area, under
-- the Smart crop threshold, which must not undo it).
local W, Hh = 1000, 1500
local buf = ffi.new("unsigned char[?]", W * Hh)
for y = 0, Hh - 1 do
    for x = 0, W - 1 do
        local inside = x >= 150 and x < 850 and y >= 100 and y < 1400
        buf[y * W + x] = inside and 235 or 30
    end
end
bitmaps[40] = { data = buf, width = W, height = Hh, bpp = 8, type = 0 }
detections[40] = { x0 = 0, y0 = 0, x1 = 1000, y1 = 1500 }
H.check(box(40) == "120,55,880,1445", "dark frame is cropped off, keeping a dark edge")
-- Neighbours with a near full-page box must not grow the framed page back.
H.settings.mangaenhanced_steadycrop_enabled = nil
for p = 35, 39 do detections[p] = { x0 = 10, y0 = 10, x1 = 990, y1 = 1490 }; box(p) end
cache = {}
H.check(box(40) == "120,55,880,1445", "steady crop leaves framed pages alone")
-- On a screen, the spare space is filled with the frame, not white.
package.preload["device"] = function()
    return { screen = { getWidth = function() return 1200 end, getHeight = function() return 1600 end } }
end
cache = {}
H.check(box(40) == "0,55,1000,1445", "framed page widens to the screen shape using its own frame")
package.loaded["device"] = nil
package.preload["device"] = nil
cache = {}
H.settings.mangaenhanced_darkborder_enabled = false
H.check(box(40) == "0,0,1000,1500", "dark border off keeps the frame")
H.settings.mangaenhanced_darkborder_enabled = nil

-- Blank detection uses the raw box
detections[20] = { x0 = 0, y0 = 0, x1 = 0, y1 = 0 }
H.check(Crop.isBlank(doc, 20), "empty detection is blank")
H.check(not Crop.isBlank(doc, 2), "small drawing is not blank")

-- Falls back to KOReader if detection breaks
local saved = Crop.getRawBBox
Crop.getRawBBox = function() error("boom") end
H.check(box(30) == "1,2,999,1499", "falls back to KOReader's own crop")
Crop.getRawBBox = saved

print("crop: " .. H.passed .. " checks passed")
