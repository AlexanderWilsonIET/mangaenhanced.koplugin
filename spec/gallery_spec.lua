local H = dofile("spec/helper.lua")
local G = require("mangaenhanced/gallery")

local r = G.rectFrom(300, 400, 100, 150, 1000, 1500)
H.check(r.x == 100 and r.y == 150 and r.w == 200 and r.h == 250, "box from any two corners")
local c = G.rectFrom(-20, -20, 2000, 50, 1000, 1500)
H.check(c.x == 0 and c.w == 1000 and c.h == 50, "box clamped to the screen")
H.check(G.safeName('Naruto: v01 / "best"?') == "Naruto_ v01 _ _best__", "unsafe characters replaced")
H.check(G.safeName("  ") == "panel", "empty name")
H.check(G.fileName("Naruto v01", 7, os.time({ year = 2026, month = 12, day = 9, hour = 20, min = 5, sec = 1 })) == "Naruto v01 p007 20261209-200501.png", "file name")

local tree = {
    ["/g"] = { "naruto", "bleach", "x.txt" },
    ["/g/naruto"] = { "a.png", "b.PNG" },
    ["/g/bleach"] = { "c.png" },
}
local times = { ["/g/naruto/a.png"] = 3, ["/g/naruto/b.PNG"] = 1, ["/g/bleach/c.png"] = 2 }
local lfs = {
    dir = function(d)
        local i, list = 0, tree[d] or {}
        return function() i = i + 1; return list[i] end
    end,
    attributes = function(p)
        if tree[p] then return { mode = "directory" } end
        return { mode = "file", modification = times[p] or 0 }
    end,
}
local files = G.list("/g", lfs)
H.check(#files == 3 and files[1].name == "a.png" and files[2].name == "c.png" and files[3].name == "b.PNG", "panels newest first, other files ignored")

print("gallery: " .. H.passed .. " checks passed")
