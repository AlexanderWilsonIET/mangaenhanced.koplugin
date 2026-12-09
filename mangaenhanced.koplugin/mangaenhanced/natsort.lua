-- Case-insensitive natural sort ("page 2" before "page 10"), as used for the
-- page order of comic archives.
local function key(s)
    return (s:lower():gsub("%d+", function(d)
        d = d:gsub("^0+", "")
        if d == "" then d = "0" end
        return string.format("%09d", #d) .. d
    end))
end

local function less(a, b)
    local ka, kb = key(a), key(b)
    if ka == kb then return a < b end
    return ka < kb
end

return { key = key, less = less, sort = function(list) table.sort(list, less); return list end }
