--[[--
Auto chapters: find where chapters start in a comic archive, from (in order)

1. ComicInfo.xml page bookmarks (<Page Image="12" Bookmark="Chapter 3"/>),
2. the archive's folders (one folder per chapter),
3. chapter numbers in the image file names (c001, ch.2, chapter 3...),
4. optionally, a scan of the pages: a page with only a small drawing
   (a chapter break) means the next page starts a chapter.

Chapters are returned as a list of { page = n, title = "..." }, sorted by page.
--]]

local natsort = require("mangaenhanced/natsort")

local Chapters = {
    IMAGE_EXTS = { jpg = true, jpeg = true, png = true, gif = true, bmp = true,
                   tif = true, tiff = true, webp = true, jxl = true, avif = true },
    BREAK_MAX_COVERAGE = 0.35, -- a page whose content covers less than this is a break
}

local function sortChapters(list)
    table.sort(list, function(a, b) return a.page < b.page end)
    return list
end

local function xmlUnescape(s)
    return (s:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&amp;", "&"))
end

--- 1. Bookmarks from ComicInfo.xml.
function Chapters.fromComicInfo(xml)
    if type(xml) ~= "string" then return nil end
    local list = {}
    for tag in xml:gmatch("<%s*Page%s[^>]*>") do
        local image = tag:match('Image%s*=%s*"(%d+)"')
        local bookmark = tag:match('Bookmark%s*=%s*"([^"]*)"')
        if image and bookmark and bookmark:match("%S") then
            table.insert(list, { page = tonumber(image) + 1, title = xmlUnescape(bookmark) })
        end
    end
    if #list == 0 then return nil end
    return sortChapters(list)
end

--- Image entries of an archive, in page order.
function Chapters.imagePaths(paths)
    local images = {}
    for _, p in ipairs(paths) do
        local ext = p:match("%.([^./]+)$")
        local name = p:match("([^/]+)$") or p
        if ext and Chapters.IMAGE_EXTS[ext:lower()] and not name:match("^%.") and not p:match("__MACOSX") then
            table.insert(images, p)
        end
    end
    return natsort.sort(images)
end

local function cleanTitle(s)
    s = s:gsub("[_]", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return s
end

--- Chapter number in a file name, or nil.
function Chapters.numberIn(name)
    local n = name:lower()
    local num = n:match("%f[%a]chapter[%s%._%-]*(%d+%.?%d*)")
        or n:match("%f[%a]ch[%s%._%-]*(%d+%.?%d*)")
        or n:match("%f[%a]c(%d+%.?%d*)")
    if not num then return nil end
    num = num:gsub("%.$", "")
    local int, frac = num:match("^0*(%d-)(%.%d+)$")
    if int then return (int == "" and "0" or int) .. frac end
    num = num:gsub("^0+", "")
    return num == "" and "0" or num
end

--- 2 and 3. Chapters from the archive's folders, or from file names.
function Chapters.fromPaths(images)
    -- Folders
    local list, last_dir = {}, nil
    local dirs = 0
    for i, p in ipairs(images) do
        local dir = p:match("^(.*)/[^/]+$") or ""
        if dir ~= last_dir then
            dirs = dirs + 1
            local title = cleanTitle(dir:match("([^/]+)$") or dir)
            table.insert(list, { page = i, title = title ~= "" and title or ("Part " .. dirs) })
            last_dir = dir
        end
    end
    if dirs >= 2 then return list end

    -- File names
    list = {}
    local last
    for i, p in ipairs(images) do
        local num = Chapters.numberIn(p:match("([^/]+)$") or p)
        if num and num ~= last then
            table.insert(list, { page = i, title = "Chapter " .. num })
            last = num
        end
    end
    if #list >= 2 then return list end
    return nil
end

--- 4. Chapters from page coverage: coverage[page] = share of the page with content.
function Chapters.fromBreaks(coverage, page_count)
    local list = { { page = 1, title = "Chapter 1" } }
    local p = 2
    while p < page_count do
        local c = coverage[p]
        if c and c < Chapters.BREAK_MAX_COVERAGE then
            -- consecutive break pages count as one break
            local q = p
            while q + 1 <= page_count and coverage[q + 1] and coverage[q + 1] < Chapters.BREAK_MAX_COVERAGE do q = q + 1 end
            if q + 1 <= page_count then
                table.insert(list, { page = q + 1, title = "Chapter " .. (#list + 1) })
            end
            p = q + 2
        else
            p = p + 1
        end
    end
    if #list < 2 then return nil end
    return list
end

--- Turns chapters into entries for KOReader's custom table of contents.
function Chapters.toToc(list)
    local toc = {}
    for _, c in ipairs(list) do
        table.insert(toc, { title = c.title, page = c.page, depth = 1 })
    end
    return toc
end

--- Reads the archive and runs methods 1 to 3. Returns chapters, source.
function Chapters.detect(path, page_count, comicinfo_xml)
    local list = Chapters.fromComicInfo(comicinfo_xml)
    if list then return list, "comicinfo" end
    local ok, Archiver = pcall(require, "ffi/archiver")
    if not ok then return nil end
    local arc = Archiver.Reader:new()
    if not arc:open(path) then return nil end
    local paths = {}
    for entry in arc:iterate() do
        if entry.mode == "file" then table.insert(paths, entry.path) end
    end
    arc:close()
    local images = Chapters.imagePaths(paths)
    if page_count and #images ~= page_count then return nil end -- can't map names to pages
    list = Chapters.fromPaths(images)
    if list then return list, "names" end
    return nil
end

return Chapters
