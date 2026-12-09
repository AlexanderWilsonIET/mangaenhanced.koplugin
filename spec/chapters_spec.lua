local H = dofile("spec/helper.lua")
local C = require("mangaenhanced/chapters")
local natsort = require("mangaenhanced/natsort")

-- Natural order
local s = natsort.sort({ "p10.jpg", "p2.jpg", "P1.jpg", "p02b.jpg" })
H.check(s[1] == "P1.jpg" and s[2] == "p2.jpg" and s[3] == "p02b.jpg" and s[4] == "p10.jpg", "natural sort")

-- ComicInfo bookmarks
local xml = [[<ComicInfo><Pages><Page Image="0" Type="FrontCover"/><Page Image="4" Bookmark="Chapter 1: Uzumaki Naruto"/>
<Page Image="50" Bookmark="Chapter 2 &amp; more"/><Page Image="20" Bookmark=""/></Pages></ComicInfo>]]
local ci = C.fromComicInfo(xml)
H.check(#ci == 2 and ci[1].page == 5 and ci[2].page == 51 and ci[2].title == "Chapter 2 & more", "bookmarks")
H.check(C.fromComicInfo("<ComicInfo/>") == nil, "no bookmarks")

-- Folders
local imgs = C.imagePaths({ "Naruto v01/Ch 2/001.jpg", "Naruto v01/Ch 1/002.jpg", "Naruto v01/Ch 1/001.jpg",
    "ComicInfo.xml", "Naruto v01/Ch 2/._001.jpg", "__MACOSX/x.jpg", "Naruto v01/Ch 10/001.png" })
H.check(#imgs == 4 and imgs[1] == "Naruto v01/Ch 1/001.jpg" and imgs[4] == "Naruto v01/Ch 10/001.png", "images in page order")
local f = C.fromPaths(imgs)
H.check(f and #f == 3 and f[2].page == 3 and f[2].title == "Ch 2" and f[3].title == "Ch 10", "one chapter per folder")

-- File names
H.check(C.numberIn("Naruto_v01_c003_p012.jpg") == "3", "c003")
H.check(C.numberIn("Bleach - Ch.045 - 03.png") == "45", "Ch.045")
H.check(C.numberIn("chapter_7.5_02.jpg") == "7.5", "chapter 7.5")
H.check(C.numberIn("page_012.jpg") == nil, "no chapter number")
H.check(C.numberIn("cover.jpg") == nil, "cover is not chapter")
local names = C.fromPaths(C.imagePaths({ "x_c001_p01.jpg", "x_c001_p02.jpg", "x_c002_p01.jpg", "x_c002_p02.jpg", "x_c003_p01.jpg" }))
H.check(names and #names == 3 and names[2].page == 3 and names[3].title == "Chapter 3", "chapters from file names")
H.check(C.fromPaths(C.imagePaths({ "001.jpg", "002.jpg" })) == nil, "nothing to find")

-- Page scan
local cov = { [1] = 0.9, [2] = 0.9, [3] = 0.05, [4] = 0.9, [5] = 0.9, [6] = 0.1, [7] = 0.02, [8] = 0.8, [9] = 0.9, [10] = 0.04 }
local b = C.fromBreaks(cov, 10)
H.check(b and #b == 3 and b[2].page == 4 and b[3].page == 8, "breaks start new chapters, double breaks count once, last page ignored")
H.check(C.fromBreaks({ [1] = 0.9, [2] = 0.9 }, 2) == nil, "no breaks")

local toc = C.toToc(ci)
H.check(toc[1].depth == 1 and toc[1].page == 5, "toc entries")

print("chapters: " .. H.passed .. " checks passed")
