local H = dofile("spec/helper.lua")
local ComicInfo = require("mangaenhanced/comicinfo")
local Refresh = require("mangaenhanced/refresh")

-- ComicInfo
local xml = [[<?xml version="1.0"?><ComicInfo><Series>X</Series><Manga>YesAndRightToLeft</Manga></ComicInfo>]]
H.check(ComicInfo.classify(ComicInfo.parseManga(xml)) == "rtl", "right-to-left manga")
H.check(ComicInfo.classify(ComicInfo.parseManga("<Manga> Yes </Manga>")) == "manga", "manga, whitespace")
H.check(ComicInfo.classify(ComicInfo.parseManga("<Manga>No</Manga>")) == nil, "not manga")
H.check(ComicInfo.classify(ComicInfo.parseManga("<ComicInfo/>")) == nil, "no field")
H.check(ComicInfo.parseManga(nil) == nil, "no file")
H.check(ComicInfo.read("book.epub") == nil, "only comic archives are read")

-- Refresh
local rect = { x = 0, y = 0, w = 100, h = 100 }
H.check(Refresh.inkFraction(function() return 255 end, rect, 10, 10) == 0, "white page")
H.check(Refresh.inkFraction(function() return 0 end, rect, 10, 10) == 1, "black page")
H.check(H.near(Refresh.inkFraction(function(x) return x < 50 and 0 or 255 end, rect, 10, 10), 0.5), "half dark")
H.check(Refresh.shouldFlash(0.5, 0.1, 40), "dark page flashes")
H.check(not Refresh.shouldFlash(0.1, 0.15, 40), "light page after light page doesn't")
H.check(Refresh.shouldFlash(0.1, 0.6, 40), "dark to light flashes")
local d, g = Refresh.inkFractions(function(x) return x < 50 and 128 or 255 end, rect, 10, 10)
H.check(d == 0 and H.near(g, 0.5), "half grey page is grey, not dark")
local d2, g2 = Refresh.inkFractions(function() return 0 end, rect, 10, 10)
H.check(d2 == 1 and g2 == 0, "black is not grey")
H.check(Refresh.decide({ dark = 0.1, grey = 0.4 }, nil, 40, 30), "grey page flashes")
H.check(not Refresh.decide({ dark = 0.1, grey = 0.1 }, { dark = 0.1, grey = 0.15 }, 40, 30), "light page after light page doesn't")
H.check(Refresh.decide({ dark = 0.1, grey = 0.05 }, { dark = 0.1, grey = 0.5 }, 40, 30), "grey to light flashes")
H.check(not Refresh.decide({ dark = 0.1, grey = 0.9 }, nil, 40, 0), "grey threshold 0 ignores grey")

print("comicinfo + refresh: " .. H.passed .. " checks passed")
