--[[--
Panel gallery: drag a box over a panel to save it as an image, and flip
through saved panels later. Panels are saved as PNG files in
koreader/mangaenhanced/gallery/<series>/.
--]]

local Gallery = {
    MIN_SIZE = 40, -- smallest panel, in pixels
}

--- Rectangle from two corners, clamped to the screen.
function Gallery.rectFrom(x0, y0, x1, y1, sw, sh)
    local x, y = math.max(0, math.min(x0, x1)), math.max(0, math.min(y0, y1))
    local xe, ye = math.min(sw, math.max(x0, x1)), math.min(sh, math.max(y0, y1))
    return { x = x, y = y, w = xe - x, h = ye - y }
end

--- Safe folder or file name part.
function Gallery.safeName(s)
    s = (s or "panel"):gsub("[%c<>:\"/\\|%?%*]", "_"):gsub("%s+", " "):gsub("^%s+", ""):gsub("[%s%.]+$", "")
    if s == "" then s = "panel" end
    return s:sub(1, 80)
end

--- File name for a new panel.
function Gallery.fileName(book, page, now)
    return string.format("%s p%03d %s.png", Gallery.safeName(book), page or 0, os.date("%Y%m%d-%H%M%S", now or os.time()))
end

--- Panel files under root (one level of series folders), newest first.
function Gallery.list(root, lfs)
    local files = {}
    local function scan(dir)
        local ok, iter, state = pcall(lfs.dir, dir)
        if not ok then return end
        for name in iter, state do
            if name ~= "." and name ~= ".." then
                local path = dir .. "/" .. name
                local attr = lfs.attributes(path)
                if attr and attr.mode == "directory" then
                    scan(path)
                elseif attr and name:lower():match("%.png$") then
                    table.insert(files, { path = path, name = name, time = attr.modification or 0 })
                end
            end
        end
    end
    scan(root)
    table.sort(files, function(a, b)
        if a.time ~= b.time then return a.time > b.time end
        return a.path > b.path
    end)
    return files
end

---------------------------------------------------------------- KOReader UI

--- Full-screen overlay: drag to draw a box, then save it.
function Gallery.makePicker()
    local Blitbuffer = require("ffi/blitbuffer")
    local Device = require("device")
    local Geom = require("ui/geometry")
    local GestureRange = require("ui/gesturerange")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local UIManager = require("ui/uimanager")
    local Screen = Device.screen

    local Picker = InputContainer:extend{
        on_pick = nil, -- function(rect)
        on_cancel = nil,
        rect = nil,
    }

    function Picker:init()
        self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
        local range = self.dimen
        self.ges_events = {
            Pan = { GestureRange:new{ ges = "pan", range = range } },
            PanRelease = { GestureRange:new{ ges = "pan_release", range = range } },
            Swipe = { GestureRange:new{ ges = "swipe", range = range } },
            Tap = { GestureRange:new{ ges = "tap", range = range } },
        }
    end

    function Picker:setRect(start, pos)
        self.rect = Gallery.rectFrom(start.x, start.y, pos.x, pos.y, self.dimen.w, self.dimen.h)
        UIManager:setDirty("all", "fast")
    end

    function Picker:onPan(_, ges)
        if ges.start_pos then self:setRect(ges.start_pos, ges.pos) end
        return true
    end

    function Picker:finish()
        local r = self.rect
        UIManager:close(self)
        if r and r.w >= Gallery.MIN_SIZE and r.h >= Gallery.MIN_SIZE then
            -- Let the page repaint without our box before reading the screen.
            UIManager:setDirty("all", "ui")
            UIManager:nextTick(function()
                UIManager:forceRePaint()
                if self.on_pick then self.on_pick(r) end
            end)
        elseif self.on_cancel then
            self.on_cancel()
        end
    end

    function Picker:onPanRelease()
        self:finish()
        return true
    end

    function Picker:onSwipe(_, ges)
        -- A quick drag arrives as a swipe: use its start and end points.
        if ges.relative then
            local start = ges.pos
            self:setRect(start, { x = start.x + ges.relative.x, y = start.y + ges.relative.y })
        end
        self:finish()
        return true
    end

    function Picker:onTap()
        self.rect = nil
        self:finish()
        return true
    end

    function Picker:paintTo(bb, x, y)
        local r = self.rect
        if r and r.w > 2 and r.h > 2 then
            bb:paintBorder(r.x, r.y, r.w, r.h, 3, Blitbuffer.COLOR_BLACK)
            bb:paintBorder(r.x + 3, r.y + 3, r.w - 6, r.h - 6, 2, Blitbuffer.COLOR_WHITE)
        end
    end

    return Picker
end

--- Copies rect from the screen into a PNG at path.
function Gallery.saveScreenRect(rect, path)
    local Blitbuffer = require("ffi/blitbuffer")
    local Screen = require("device").screen
    local src = Screen.bb
    local out = Blitbuffer.new(rect.w, rect.h, src:getType())
    out:blitFrom(src, 0, 0, rect.x, rect.y, rect.w, rect.h)
    local ok, err = pcall(function() out:writePNG(path) end)
    out:free()
    return ok, err
end

--- Shows saved panels in KOReader's image viewer, newest first.
function Gallery.show(root)
    local lfs = require("libs/libkoreader-lfs")
    local files = Gallery.list(root, lfs)
    if #files == 0 then return false end
    local ImageViewer = require("ui/widget/imageviewer")
    local RenderImage = require("ui/renderimage")
    local UIManager = require("ui/uimanager")
    local images = { image_disposable = true }
    for i, f in ipairs(files) do
        images[i] = function() return RenderImage:renderImageFile(f.path, false) end
    end
    UIManager:show(ImageViewer:new{
        image = images,
        images_list_nb = #files,
        fullscreen = true,
        with_title_bar = true,
        title_text = string.format("Panel gallery (%d)", #files),
        caption = files[1].name,
    })
    return true
end

return Gallery
