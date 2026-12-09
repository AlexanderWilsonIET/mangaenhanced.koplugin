--[[--
Series settings: remember how you set up one volume and reuse it for the next
volume of the same series.

The series name comes from ComicInfo.xml <Series> when there is one, otherwise
from the file name with volume and chapter numbers removed.
--]]

local Series = {
    -- Document settings copied between volumes (kopt_* configurable names).
    CONFIG_KEYS = {
        "trim_page", "page_margin",
        "zoom_mode_genus", "zoom_mode_type", "zoom_range_number",
        "zoom_factor", "zoom_direction", "zoom_overlap_h", "zoom_overlap_v",
    },
    MAX_SERIES = 200,
}

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

--- Lower-case key that matches across volumes of one series.
function Series.normalise(name)
    if type(name) ~= "string" then return nil end
    local s = name:lower()
    s = s:gsub("%.[%w]+$", "")              -- extension
    s = s:gsub("%b[]", " "):gsub("%b()", " "):gsub("%b{}", " ") -- [group] (2004) {tags}
    s = s:gsub("[_%.]", " ")
    -- volume / chapter markers and everything after them
    s = s:gsub("%f[%w]vol%.?%s*%d.*$", " ")
    s = s:gsub("%f[%w]volume%s*%d.*$", " ")
    s = s:gsub("%f[%w]v%d.*$", " ")
    s = s:gsub("%f[%w]ch%.?%s*%d.*$", " ")
    s = s:gsub("%f[%w]chapter%s*%d.*$", " ")
    s = s:gsub("#%s*%d.*$", " ")
    s = s:gsub("%s%-?%s*%d+%s*$", " ")     -- trailing number: "naruto 012"
    s = s:gsub("[%-%s]+$", ""):gsub("%s+", " ")
    s = trim(s)
    if s == "" then return nil end
    return s
end

--- Series key for a book: ComicInfo series if given, else the file name.
function Series.key(comicinfo_series, filepath)
    if comicinfo_series and trim(comicinfo_series) ~= "" then
        return Series.normalise(comicinfo_series .. ".x")
    end
    if not filepath then return nil end
    return Series.normalise(filepath:match("([^/]+)$"))
end

--- Snapshot of the settings worth carrying over, from a configurable table.
function Series.capture(configurable, inverse_reading_order)
    local snap = { inverse_reading_order = inverse_reading_order and true or false }
    for _, k in ipairs(Series.CONFIG_KEYS) do snap[k] = configurable[k] end
    return snap
end

--- Store a snapshot, keeping the store from growing without limit.
function Series.store(all, key, snap, now)
    all = all or {}
    snap.updated = now or os.time()
    all[key] = snap
    local keys = {}
    for k in pairs(all) do table.insert(keys, k) end
    if #keys > Series.MAX_SERIES then
        table.sort(keys, function(a, b) return (all[a].updated or 0) < (all[b].updated or 0) end)
        for i = 1, #keys - Series.MAX_SERIES do all[keys[i]] = nil end
    end
    return all
end

return Series
