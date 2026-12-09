--[[--
Series journey: where this volume sits in its series, how long it took, and
what to open next. The series is the set of comic files in the same folder
whose names match once volume numbers are removed.
--]]

local natsort = require("mangaenhanced/natsort")
local Series = require("mangaenhanced/series")

local Journey = {
    COMIC_EXTS = { cbz = true, cbr = true, cb7 = true, cbt = true, zip = true, pdf = true, djvu = true },
    MAX_GAP = 300, -- seconds between page turns still counted as reading
}

--- The series' files in reading order, and this file's position in it.
-- names: file names in the folder. Returns list, index (nil if not found).
function Journey.seriesFiles(names, current)
    local key = Series.normalise(current)
    local list = {}
    for _, n in ipairs(names) do
        local ext = n:match("%.([^.]+)$")
        if ext and Journey.COMIC_EXTS[ext:lower()] and not n:match("^%.") then
            if key == nil or Series.normalise(n) == key then table.insert(list, n) end
        end
    end
    natsort.sort(list)
    for i, n in ipairs(list) do
        if n == current then return list, i end
    end
    return list, nil
end

--- The next file after index that isn't finished. is_done(name) -> bool.
function Journey.nextFile(list, index, is_done)
    if not index then return nil end
    for i = index + 1, #list do
        if not (is_done and is_done(list[i])) then return list[i] end
    end
    return nil
end

--- Adds the time since the last page turn, ignoring long breaks.
function Journey.addReadingTime(total, last_turn, now)
    if not last_turn then return total or 0 end
    local gap = now - last_turn
    if gap > 0 and gap <= Journey.MAX_GAP then
        return (total or 0) + gap
    end
    return total or 0
end

--- "41 min", "2 h 5 min"
function Journey.formatDuration(secs)
    local mins = math.floor((secs or 0) / 60 + 0.5)
    if mins < 60 then return string.format("%d min", mins) end
    local h, m = math.floor(mins / 60), mins % 60
    if m == 0 then return string.format("%d h", h) end
    return string.format("%d h %d min", h, m)
end

--- Lines of text for the end-of-volume screen.
function Journey.summary(opts)
    local lines = {}
    if opts.index and opts.total and opts.total > 1 then
        local left = opts.total - opts.index
        local line = string.format("Volume %d of %d in this folder", opts.index, opts.total)
        if left > 0 then
            line = line .. string.format(" · %d to go", left)
        else
            line = line .. " · series complete!"
        end
        table.insert(lines, line)
    end
    if opts.read_secs and opts.read_secs >= 60 then
        local line = "Read in " .. Journey.formatDuration(opts.read_secs)
        if opts.index and opts.total and opts.total > opts.index then
            line = line .. " · about " .. Journey.formatDuration(opts.read_secs * (opts.total - opts.index)) .. " left for the series"
        end
        table.insert(lines, line)
    end
    return lines
end

return Journey
