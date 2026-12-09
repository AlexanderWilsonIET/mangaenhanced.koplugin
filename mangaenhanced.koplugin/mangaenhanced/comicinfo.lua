-- Reads the Manga field of ComicInfo.xml inside a CBZ/CBR.
local ComicInfo = {}

ComicInfo.ARCHIVE_EXTS = { cbz = true, cbr = true, cb7 = true, zip = true }

--- Value of <Manga> in a ComicInfo.xml string, or nil.
function ComicInfo.parseManga(xml)
    if type(xml) ~= "string" then return nil end
    local value = xml:match("<%s*Manga%s*>%s*(.-)%s*<%s*/%s*Manga%s*>")
    if value == "" then return nil end
    return value
end

--- Value of <Series> in a ComicInfo.xml string, or nil.
function ComicInfo.parseSeries(xml)
    if type(xml) ~= "string" then return nil end
    local value = xml:match("<%s*Series%s*>%s*(.-)%s*<%s*/%s*Series%s*>")
    if value == "" then return nil end
    if value then
        value = value:gsub("&amp;", "&"):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'")
    end
    return value
end

--- "rtl" for right-to-left manga, "manga" for other manga, nil otherwise.
function ComicInfo.classify(manga_value)
    if not manga_value then return nil end
    local v = manga_value:lower()
    if v == "yesandrighttoleft" then return "rtl" end
    if v == "yes" then return "manga" end
    return nil
end

--- Extracts ComicInfo.xml from the archive at path. Returns its text or nil.
function ComicInfo.read(path)
    local ext = path:match("%.([^.]+)$")
    if not ext or not ComicInfo.ARCHIVE_EXTS[ext:lower()] then return nil end
    local ok, Archiver = pcall(require, "ffi/archiver")
    if not ok then return nil end
    local arc = Archiver.Reader:new()
    if not arc:open(path) then return nil end
    local xml
    for entry in arc:iterate() do
        local name = entry.path:lower()
        if entry.mode == "file" and (name == "comicinfo.xml" or name:match("/comicinfo%.xml$")) then
            xml = arc:extractToMemory(entry.path)
            break
        end
    end
    arc:close()
    return xml
end

return ComicInfo
