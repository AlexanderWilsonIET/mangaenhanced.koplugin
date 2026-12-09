local H = dofile("spec/helper.lua")
local G = require("mangaenhanced/geometry")
local native = { w = 1000, h = 1500 }

-- Smart crop
local big = { x0 = 0, y0 = 0, x1 = 950, y1 = 1450 }
local small = { x0 = 700, y0 = 1200, x1 = 950, y1 = 1450 }
H.check(G.smartCrop(big, native, 80) == big, "large content is cropped")
local r = G.smartCrop(small, native, 80)
H.check(r.x0 == 0 and r.x1 == 1000 and r.y1 == 1500, "small content shows the full page")
local mid = { x0 = 50, y0 = 50, x1 = 850, y1 = 1300 }
H.check(G.smartCrop(mid, native, 80) ~= mid, "66% is under 80%")
H.check(G.smartCrop(mid, native, 50) == mid, "66% is over 50%")
H.check(G.smartCrop(mid, native, 0) == mid, "0 turns it off")

-- Steady crop maths
local med = G.medianBox({
    { x0 = 0.1, y0 = 0.1, x1 = 0.9, y1 = 0.9 },
    { x0 = 0.2, y0 = 0.05, x1 = 0.8, y1 = 0.95 },
    { x0 = 0.05, y0 = 0.2, x1 = 0.95, y1 = 0.7 },
})
H.check(H.near(med.x0, 0.1) and H.near(med.y0, 0.1) and H.near(med.x1, 0.9) and H.near(med.y1, 0.9), "median per edge")
local u = G.union({ x0 = 100, y0 = 200, x1 = 500, y1 = 600 }, { x0 = 50, y0 = 300, x1 = 400, y1 = 700 })
H.check(u.x0 == 50 and u.y0 == 200 and u.x1 == 500 and u.y1 == 700, "union covers both")
local c = G.clamp({ x0 = -5, y0 = -5, x1 = 2000, y1 = 2000 }, native)
H.check(c.x0 == 0 and c.y0 == 0 and c.x1 == 1000 and c.y1 == 1500, "clamp to page")
local n = G.normalise({ x0 = 100, y0 = 150, x1 = 900, y1 = 1350 }, native)
local d = G.denormalise(n, { w = 2000, h = 3000 })
H.check(H.near(d.x0, 200) and H.near(d.y1, 2700), "normalise round trip on a bigger page")
H.check(G.intersect({ x0 = 0, y0 = 0, x1 = 10, y1 = 10 }, { x0 = 20, y0 = 20, x1 = 30, y1 = 30 }) == nil, "no overlap")

-- Spreads and blank pages
H.check(G.isSpread({ w = 2000, h = 1500 }), "wide page is a spread")
H.check(not G.isSpread(native), "tall page is not a spread")
H.check(G.isBlank({ x0 = 10, y0 = 10, x1 = 10, y1 = 20 }, native), "zero-width detection is blank")
H.check(G.isBlank({ x0 = 0, y0 = 0, x1 = 20, y1 = 20 }, native), "speck is blank")
H.check(not G.isBlank(small, native), "small drawing is not blank")
H.check(not G.isBlank(nil, native), "unknown is not blank")

-- Dark borders. Synthetic 200x300 page: dark frame, light panels inside
-- x 20..179, y 30..269, with a dark gutter row and a page number in the frame.
-- pad_pct = 0 and min_gain = 0 check the raw detection.
local exact = { pad_pct = 0, min_gain = 0 }
local function page(x, y)
    if y >= 280 and y < 290 and x >= 170 and x < 178 then return 255 end -- page number
    if x < 20 or x >= 180 or y < 30 or y >= 270 then return 40 end      -- frame
    if y >= 140 and y < 150 then return 40 end                           -- gutter between panels
    return 240
end
local b = G.darkBorderBox(page, 200, 300, exact)
H.check(b and b.x0 == 20 and b.y0 == 30 and b.x1 == 180 and b.y1 == 290, "frame is found, gutter ignored, page number kept")
-- Default: a 3% dark edge is kept around the content, inside the page.
local bp = G.darkBorderBox(page, 200, 300)
H.check(bp and bp.x0 == 14 and bp.y0 == 21 and bp.x1 == 186 and bp.y1 == 299, "dark edge is kept around the content")
-- A page number in the white margin under the frame stays too.
local function margin_number(x, y)
    if y >= 285 and y < 293 and x >= 95 and x < 105 then return 0 end
    if y >= 280 then return 255 end
    return page(x, y)
end
local bmn = G.darkBorderBox(margin_number, 200, 300, exact)
H.check(bmn and bmn.y1 == 293, "page number in the white margin is kept")
-- Thin borders: little to gain, so the black stays.
local function thin(x, y)
    if x < 4 or x >= 196 or y < 6 or y >= 294 then return 30 end
    return 235
end
H.check(G.darkBorderBox(thin, 200, 300) == nil, "thin border is left alone")
H.check(G.darkBorderBox(thin, 200, 300, exact) ~= nil, "thin border is still detected without the minimum gain")
-- A notch: the top-right panel reaches higher than the top-left one.
local function notch(x, y)
    if x >= 100 and x < 180 and y >= 10 and y < 30 then return 240 end
    return page(x, y)
end
local bn = G.darkBorderBox(notch, 200, 300, exact)
H.check(bn and bn.y0 == 10, "taller panel is kept")
H.check(G.darkBorderBox(function() return 240 end, 200, 300) == nil, "white page has no dark border")
-- Frame inside a white page margin (KCC pages often keep a thin white edge).
local function margin(x, y)
    if x < 8 or x >= 192 or y < 10 or y >= 290 then return 255 end
    if x < 28 or x >= 172 or y < 40 or y >= 260 then return 90 end -- grey frame
    return 245
end
local bm = G.darkBorderBox(margin, 200, 300, exact)
H.check(bm and bm.x0 == 28 and bm.y0 == 40 and bm.x1 == 172 and bm.y1 == 260, "frame inside a white margin is found")
H.check(G.darkBorderBox(function(x, y) return (x > 90 and x < 110 and y > 140 and y < 160) and 0 or 255 end, 200, 300) == nil,
    "small drawing on a white page is not a frame")
H.check(G.darkBorderBox(function() return 20 end, 200, 300) == nil, "all-dark page is not treated as a frame")
local function art(x, y) -- dark art bleeding off one edge only
    if x < 30 then return 20 end
    return 230
end
H.check(G.darkBorderBox(art, 200, 300) == nil, "dark on one side only is art, not a frame")

-- Fit to the screen shape
local fa = G.fitAspect({ x0 = 300, y0 = 100, x1 = 500, y1 = 500 }, { w = 1000, h = 600 }, 1)
H.check(fa.x0 == 200 and fa.x1 == 600 and fa.y0 == 100 and fa.y1 == 500, "box widens around its centre")
local fe = G.fitAspect({ x0 = 0, y0 = 100, x1 = 200, y1 = 500 }, { w = 1000, h = 600 }, 1)
H.check(fe.x0 == 0 and fe.x1 == 400, "box widens inwards at the page edge")
local ft = G.fitAspect({ x0 = 0, y0 = 250, x1 = 800, y1 = 350 }, { w = 800, h = 600 }, 2)
H.check(ft.y0 == 100 and ft.y1 == 500, "box grows taller when wider than the screen shape")
local fc = G.fitAspect({ x0 = 100, y0 = 0, x1 = 300, y1 = 600 }, { w = 400, h = 600 }, 1)
H.check(fc.x0 == 0 and fc.x1 == 400, "growth stops at the page size")

print("geometry: " .. H.passed .. " checks passed")
