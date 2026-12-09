local H = dofile("spec/helper.lua")
local Series = require("mangaenhanced/series")
local ComicInfo = require("mangaenhanced/comicinfo")

local n = Series.normalise
H.check(n("Naruto v01.cbz") == "naruto", "v01")
H.check(n("Naruto v72 (2015) (Digital) [Group].cbz") == "naruto", "tags after volume")
H.check(n("Naruto Vol. 12.cbz") == n("naruto vol 3.cbz"), "Vol. and vol")
H.check(n("Bleach - 045.cbz") == "bleach", "trailing number with dash")
H.check(n("[Group] Death_Note_Volume_3.cbr") == "death note", "underscores, group prefix, Volume")
H.check(n("One Piece ch. 1001.cbz") == "one piece", "chapter")
H.check(n("Akira.cbz") == "akira", "no number")
H.check(n("2001 Nights v1.cbz") == "2001 nights", "leading number kept")
H.check(Series.key("Naruto", "/books/whatever 01.cbz") == "naruto", "ComicInfo series wins")
H.check(Series.key(nil, "/mnt/ext1/Manga/Naruto/Naruto v02.cbz") == "naruto", "falls back to file name")
H.check(ComicInfo.parseSeries("<ComicInfo><Series>Tom &amp; Jerry</Series></ComicInfo>") == "Tom & Jerry", "series from ComicInfo")

local snap = Series.capture({ trim_page = 1, zoom_mode_genus = 3, zoom_mode_type = 2, font_size = 9 }, true)
H.check(snap.trim_page == 1 and snap.zoom_mode_genus == 3 and snap.inverse_reading_order == true, "capture")
H.check(snap.font_size == nil, "only crop/zoom settings are captured")

Series.MAX_SERIES = 3
local all = {}
for i = 1, 5 do all = Series.store(all, "s" .. i, { trim_page = 1 }, i) end
local count = 0; for _ in pairs(all) do count = count + 1 end
H.check(count == 3 and all.s5 and all.s3 and not all.s1, "oldest series are dropped")

print("series: " .. H.passed .. " checks passed")
