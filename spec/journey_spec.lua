local H = dofile("spec/helper.lua")
local J = require("mangaenhanced/journey")

local names = { "Naruto v10.cbz", "Naruto v2.cbz", "Naruto v1.cbz", "Bleach v01.cbz", "notes.txt", ".hidden.cbz", "Naruto v3.cbz" }
local list, i = J.seriesFiles(names, "Naruto v2.cbz")
H.check(#list == 4 and list[1] == "Naruto v1.cbz" and list[4] == "Naruto v10.cbz", "series files in volume order")
H.check(i == 2, "position in series")
H.check(J.nextFile(list, i) == "Naruto v3.cbz", "next volume")
H.check(J.nextFile(list, i, function(n) return n == "Naruto v3.cbz" end) == "Naruto v10.cbz", "skips finished volumes")
H.check(J.nextFile(list, 4) == nil, "last volume has no next")

H.check(J.addReadingTime(100, 1000, 1030) == 130, "page turn time counted")
H.check(J.addReadingTime(100, 1000, 5000) == 100, "long break ignored")
H.check(J.formatDuration(41 * 60) == "41 min" and J.formatDuration(125 * 60) == "2 h 5 min" and J.formatDuration(7200) == "2 h", "durations")

local lines = J.summary({ index = 12, total = 72, read_secs = 40 * 60 })
H.check(lines[1] == "Volume 12 of 72 in this folder · 60 to go", "progress line")
H.check(lines[2] == "Read in 40 min · about 40 h left for the series", "pace line")
H.check(J.summary({ index = 3, total = 3 })[1]:match("series complete"), "last volume")
H.check(#J.summary({ index = 1, total = 1 }) == 0, "single book has no series lines")

print("journey: " .. H.passed .. " checks passed")
