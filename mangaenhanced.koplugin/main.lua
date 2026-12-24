--[[--
Manga Enhanced: improvements for reading manga and comics in KOReader.
https://github.com/AlexanderWilsonIET/mangaenhanced.koplugin
--]]

local Device = require("device")
local bit = require("bit")
local Event = require("ui/event")
local Notification = require("ui/widget/notification")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local _ = require("gettext")
local T = require("ffi/util").template
local Screen = Device.screen

-- Feature modules must be required here, while KOReader has this plugin's
-- folder on package.path.
local Chapters = require("mangaenhanced/chapters")
local ComicInfo = require("mangaenhanced/comicinfo")
local Crop = require("mangaenhanced/crop")
local Gallery = require("mangaenhanced/gallery")
local Geometry = require("mangaenhanced/geometry")
local Journey = require("mangaenhanced/journey")
local Refresh = require("mangaenhanced/refresh")
local Settings = require("mangaenhanced/settings")

Crop.install()
Refresh.install()

-- End of book: let Manga Enhanced show its own screen for comics.
do
    local ReaderStatus = require("apps/reader/modules/readerstatus")
    if not ReaderStatus._mangaenhanced_orig_onEndOfBook then
        local orig = ReaderStatus.onEndOfBook
        ReaderStatus._mangaenhanced_orig_onEndOfBook = orig
        function ReaderStatus:onEndOfBook(...)
            local me = self.ui and self.ui.mangaenhanced
            if me and me.handleEndOfBook then
                local ok, handled = pcall(me.handleEndOfBook, me)
                if ok and handled then return true end
                if not ok then logger.warn("MangaEnhanced: end of book screen failed:", handled) end
            end
            return orig(self, ...)
        end
    end
end

local MAX_BLANK_SKIPS = 5

local MangaEnhanced = WidgetContainer:extend{
    name = "mangaenhanced",
    is_doc_only = true,
}

function MangaEnhanced:init()
    self.ui.menu:registerToMainMenu(self)
    local ok, Dispatcher = pcall(require, "dispatcher")
    if ok and Dispatcher then
        Dispatcher:registerAction("mangaenhanced_save_panel", {
            category = "none", event = "MangaEnhancedSavePanel", paging = true,
            title = _("Manga Enhanced: save a panel"),
        })
        Dispatcher:registerAction("mangaenhanced_gallery", {
            category = "none", event = "MangaEnhancedShowGallery", paging = true,
            title = _("Manga Enhanced: panel gallery"),
        })
        Dispatcher:registerAction("mangaenhanced_recap", {
            category = "none", event = "MangaEnhancedShowRecap", paging = true,
            title = _("Manga Enhanced: recap"),
        })
    end
end

local function autoSetupEnabled() return Settings.isTrue("autosetup_enabled", true) end
local function autoSetupAll() return Settings.isTrue("autosetup_all_comics", false) end
local function journeyEnabled() return Settings.isTrue("journey_enabled", true) end
local function chaptersEnabled() return Settings.isTrue("chapters_enabled", true) end
local function recapDays() return Settings.read("recap_days", 3) end
local function skipBlankEnabled() return Settings.isTrue("skipblank_enabled", false) end
local function rotateSpreadsEnabled() return Settings.isTrue("spreads_rotate", false) end
local function rotateClockwise() return Settings.isTrue("spreads_clockwise", true) end

function MangaEnhanced:isPaged()
    local doc = self.ui and self.ui.document
    return self.ui.paging ~= nil and doc ~= nil and doc.info ~= nil and doc.info.has_pages
end

-- Redraw the current page so a settings change shows straight away.
function MangaEnhanced:refresh()
    if self:isPaged() then
        self.ui:handleEvent(Event:new("ReZoom"))
        UIManager:setDirty(self.ui.dialog or "all", "partial")
    end
end

---------------------------------------------------------------- auto setup

--- Set up the open book for manga. kind is "rtl" or "manga".
function MangaEnhanced:applyMangaSetup(kind)
    local changed = {}
    if kind == "rtl" and not self.view.inverse_reading_order then
        self.ui:handleEvent(Event:new("ToggleReadingOrder", true))
        table.insert(changed, _("right-to-left page turns"))
    end
    if self.document.configurable.trim_page ~= 1 then
        self.ui:handleEvent(Event:new("ConfigChange", "trim_page", 1))
        self.ui:handleEvent(Event:new("PageCrop", "auto"))
        table.insert(changed, _("auto crop"))
    end
    if #changed > 0 then
        Notification:notify(T(_("Manga Enhanced: turned on %1"), table.concat(changed, ", ")))
    end
end

function MangaEnhanced:runAutoSetup(force)
    if not self:isPaged() then return end
    local ds = self.ui.doc_settings
    if not force and ds:isTrue("mangaenhanced_autosetup_checked") then return end
    ds:saveSetting("mangaenhanced_autosetup_checked", true)
    local ok, xml = pcall(ComicInfo.read, self.document.file)
    local kind = ok and ComicInfo.classify(ComicInfo.parseManga(xml)) or nil
    if not ok then logger.warn("MangaEnhanced: could not read ComicInfo.xml:", xml) end
    if not kind and autoSetupAll() and ComicInfo.ARCHIVE_EXTS[(self.document.file:match("%.([^.]+)$") or ""):lower()] then
        kind = "rtl"
    end
    if kind then
        self:applyMangaSetup(kind)
    elseif force then
        Notification:notify(_("Manga Enhanced: no manga information in this file"))
    end
end

function MangaEnhanced:onReaderReady()
    if not self:isPaged() then return end
    local ds = self.ui.doc_settings
    self.read_secs = ds:readSetting("mangaenhanced_read_secs") or 0
    local last_read = ds:readSetting("mangaenhanced_last_read")
    -- Let the reader finish its own setup first.
    UIManager:nextTick(function()
        if autoSetupEnabled() then self:runAutoSetup(false) end
        if chaptersEnabled() then self:findChapters(false) end
        local days = recapDays()
        if days > 0 and last_read and os.time() - last_read >= days * 86400 then
            self:showRecap(true)
        end
    end)
end

---------------------------------------------------------------- series journey

function MangaEnhanced:seriesInfo()
    local lfs = require("libs/libkoreader-lfs")
    local file = self.document.file
    local dir, name = file:match("^(.*)/([^/]+)$")
    if not dir then return nil end
    local names = {}
    for n in lfs.dir(dir) do
        if n ~= "." and n ~= ".." and lfs.attributes(dir .. "/" .. n, "mode") == "file" then
            table.insert(names, n)
        end
    end
    local list, index = Journey.seriesFiles(names, name)
    local ok, BookList = pcall(require, "ui/widget/booklist")
    local next_name = Journey.nextFile(list, index, function(n)
        return ok and BookList.getBookStatus and BookList.getBookStatus(dir .. "/" .. n) == "complete"
    end)
    return { dir = dir, name = name, list = list, index = index, next_name = next_name }
end

local function stripExt(n) return (n:gsub("%.[^.]+$", "")) end

function MangaEnhanced:markFinished()
    if self.ui.status and self.ui.status.markBook then
        self.ui.status:markBook(true)
    end
end

function MangaEnhanced:openFile(path)
    UIManager:nextTick(function()
        local filemanagerutil = require("apps/filemanager/filemanagerutil")
        filemanagerutil.openFile(self.ui, path)
    end)
end

--- Our end-of-volume screen. Returns true when shown.
function MangaEnhanced:handleEndOfBook()
    if not (journeyEnabled() and self:isPaged()) then return false end
    local top = UIManager:getTopmostVisibleWidget() or {}
    if top.name == "mangaenhanced_end" then return true end
    local info = self:seriesInfo()
    if not info then return false end
    local lines = Journey.summary({
        index = info.index, total = #info.list, read_secs = self.read_secs,
    })
    local title = T(_("%1 finished!"), stripExt(info.name))
    if #lines > 0 then title = title .. "\n\n" .. table.concat(lines, "\n") end

    local ButtonDialog = require("ui/widget/buttondialog")
    local dialog
    local buttons = {}
    if info.next_name then
        table.insert(buttons, {{
            text = T(_("Mark as read and open %1"), stripExt(info.next_name)),
            callback = function()
                UIManager:close(dialog)
                self:markFinished()
                self:openFile(info.dir .. "/" .. info.next_name)
            end,
        }})
    end
    table.insert(buttons, {
        {
            text = _("Mark as read"),
            callback = function()
                UIManager:close(dialog)
                self:markFinished()
                Notification:notify(_("Marked as read"))
            end,
        },
        {
            text = _("Mark as read and go to files"),
            callback = function()
                UIManager:close(dialog)
                self:markFinished()
                UIManager:nextTick(function()
                    self.ui:onClose()
                    self.ui:showFileManager(self.document.file)
                end)
            end,
        },
    })
    table.insert(buttons, {{
        text = _("Keep reading"),
        callback = function() UIManager:close(dialog) end,
    }})
    dialog = ButtonDialog:new{
        name = "mangaenhanced_end",
        title = title,
        title_align = "center",
        buttons = buttons,
    }
    UIManager:show(dialog)
    return true
end

---------------------------------------------------------------- auto chapters

function MangaEnhanced:hasOwnToc()
    local hm = self.ui.handmade
    if hm and hm.toc and #hm.toc > 0 then return true end
    local ok, toc = pcall(function() return self.document:getToc() end)
    return ok and type(toc) == "table" and #toc > 0
end

function MangaEnhanced:applyChapters(list, source)
    local hm = self.ui.handmade
    if not hm or not list or #list < 2 then return false end
    hm.toc = Chapters.toToc(list)
    hm.toc_enabled = true
    hm:setupToc()
    self.ui.doc_settings:saveSetting("mangaenhanced_chapters", source)
    return true
end

function MangaEnhanced:findChapters(force)
    local ds = self.ui.doc_settings
    if not force and ds:readSetting("mangaenhanced_chapters") then return end
    if not force and self:hasOwnToc() then return end
    local ok, xml = pcall(ComicInfo.read, self.document.file)
    local ok2, list, source = pcall(Chapters.detect, self.document.file, self.document:getPageCount(), ok and xml or nil)
    if ok2 and list and self:applyChapters(list, source) then
        Notification:notify(T(_("Manga Enhanced: found %1 chapters"), #list))
    else
        ds:saveSetting("mangaenhanced_chapters", "none")
        if force then
            Notification:notify(_("No chapters in the file. Try 'Scan pages for chapter breaks'."))
        end
    end
end

function MangaEnhanced:removeChapters()
    local hm = self.ui.handmade
    if not hm then return end
    hm.toc = {}
    hm.toc_enabled = false
    hm:setupToc()
    self.ui.doc_settings:saveSetting("mangaenhanced_chapters", "removed")
end

--- Looks at every page and treats near-empty pages as chapter breaks.
function MangaEnhanced:scanChapterBreaks()
    local InfoMessage = require("ui/widget/infomessage")
    local count = self.document:getPageCount()
    local coverage, page = {}, 1
    local state = { cancelled = false, done = false }
    local msg = InfoMessage:new{
        text = T(_("Scanning %1 pages for chapter breaks…\nTap to stop."), count),
        dismiss_callback = function() if not state.done then state.cancelled = true end end,
    }
    UIManager:show(msg)
    local function step()
        if state.cancelled then return end
        local stop = math.min(count, page + 4)
        for p = page, stop do
            local raw = Crop.tryRawBBox(self.document, p)
            local native = self.document:getNativePageDimensions(p)
            coverage[p] = raw and Geometry.coverage(raw, native) or 1
            if raw and (raw.x1 - raw.x0 <= 0 or raw.y1 - raw.y0 <= 0) then coverage[p] = 0 end
        end
        page = stop + 1
        if page <= count then
            UIManager:scheduleIn(0.01, step)
            return
        end
        state.done = true
        UIManager:close(msg)
        local list = Chapters.fromBreaks(coverage, count)
        if list and self:applyChapters(list, "scan") then
            Notification:notify(T(_("Manga Enhanced: found %1 chapters"), #list))
        else
            Notification:notify(_("No chapter breaks found"))
        end
    end
    UIManager:scheduleIn(0.2, step)
end

---------------------------------------------------------------- panel gallery

function MangaEnhanced:galleryRoot()
    return require("datastorage"):getDataDir() .. "/mangaenhanced/gallery"
end

function MangaEnhanced:onMangaEnhancedSavePanel()
    if not self:isPaged() then return end
    local util = require("util")
    local Picker = Gallery.makePicker()
    Notification:notify(_("Drag a box over the panel to save. Tap to cancel."))
    UIManager:show(Picker:new{
        on_pick = function(rect)
            local Series = require("mangaenhanced/series")
            local name = self.document.file:match("([^/]+)$") or "book"
            local folder = self:galleryRoot() .. "/" .. Gallery.safeName(Series.normalise(name) or "other")
            util.makePath(folder)
            local path = folder .. "/" .. Gallery.fileName(stripExt(name), self.view.state.page)
            local ok, err = Gallery.saveScreenRect(rect, path)
            if ok then
                Notification:notify(_("Panel saved to your gallery"))
            else
                logger.warn("MangaEnhanced: could not save panel:", err)
                Notification:notify(_("Could not save the panel"))
            end
        end,
    })
    return true
end

function MangaEnhanced:onMangaEnhancedShowGallery()
    if not Gallery.show(self:galleryRoot()) then
        Notification:notify(_("No saved panels yet"))
    end
    return true
end

---------------------------------------------------------------- recap

function MangaEnhanced:showRecap(auto)
    if not self:isPaged() or not self.ui.thumbnail then return end
    local page = self.view.state.page or 1
    if auto and page <= 2 then return end
    local PageBrowserWidget = require("ui/widget/pagebrowserwidget")
    UIManager:show(PageBrowserWidget:new{
        ui = self.ui,
        focus_page = math.max(1, page - 2),
        title = auto and _("Welcome back! Here's where you left off") or _("Recap"),
    })
end

function MangaEnhanced:onMangaEnhancedShowRecap()
    self:showRecap(false)
    return true
end

---------------------------------------------------------------- page events

function MangaEnhanced:onPageUpdate(new_page)
    if not self:isPaged() or type(new_page) ~= "number" then return end
    local last = self.last_page
    self.last_page = new_page
    local now = os.time()
    self.read_secs = Journey.addReadingTime(self.read_secs, self.last_turn, now)
    self.last_turn = now
    if not last or last == new_page then return end
    local direction = new_page > last and 1 or -1

    if skipBlankEnabled() and not self.view.page_scroll then
        if self:maybeSkipBlank(new_page, direction) then return end
    end
    self.blank_skips = 0

    if rotateSpreadsEnabled() then
        self:updateSpreadRotation(new_page)
    end
end

function MangaEnhanced:maybeSkipBlank(page, direction)
    local total = self.document:getPageCount()
    if page <= 1 or page >= total then return false end
    if (self.blank_skips or 0) >= MAX_BLANK_SKIPS then return false end
    if not Crop.isBlank(self.document, page) then return false end
    self.blank_skips = (self.blank_skips or 0) + 1
    logger.dbg("MangaEnhanced: skipping blank page", page)
    UIManager:nextTick(function()
        self.ui:handleEvent(Event:new("GotoViewRel", direction))
    end)
    return true
end

function MangaEnhanced:updateSpreadRotation(page)
    local spread = Crop.isSpread(self.document, page)
    if spread and not self.spread_rotated then
        local mode = Screen:getRotationMode()
        if bit.band(mode, 1) == 1 then return end -- already landscape
        self.orig_rotation = mode
        self.spread_rotated = true
        local target = rotateClockwise() and (mode + 1) % 4 or (mode + 3) % 4
        UIManager:nextTick(function()
            self.ui:handleEvent(Event:new("SetRotationMode", target))
        end)
    elseif not spread and self.spread_rotated then
        self.spread_rotated = false
        local orig = self.orig_rotation
        UIManager:nextTick(function()
            self.ui:handleEvent(Event:new("SetRotationMode", orig))
        end)
    end
end

function MangaEnhanced:onSaveSettings()
    local ds = self.ui.doc_settings
    if not ds then return end
    -- Don't remember a temporary spread rotation as the book's orientation.
    if self.spread_rotated and self.orig_rotation then
        ds:saveSetting("kopt_rotation_mode", self.orig_rotation)
    end
    if self:isPaged() then
        ds:saveSetting("mangaenhanced_read_secs", self.read_secs or 0)
        ds:saveSetting("mangaenhanced_last_read", os.time())
    end
end

function MangaEnhanced:onCloseDocument()
    if self.spread_rotated and self.orig_rotation then
        Screen:setRotationMode(self.orig_rotation)
        self.spread_rotated = false
    end
    if self.document then Crop.forget(self.document) end
end

---------------------------------------------------------------- menu

local function toggleItem(text, key, default_true, help_text, on_change)
    return {
        text = text,
        help_text = help_text,
        checked_func = function() return Settings.isTrue(key, default_true) end,
        callback = function()
            Settings.flip(key, default_true)
            if on_change then on_change() end
        end,
    }
end

local function spinItem(plugin, opts)
    return {
        text_func = function() return T(opts.text, Settings.read(opts.key, opts.default)) end,
        enabled_func = opts.enabled_func,
        separator = opts.separator,
        keep_menu_open = true,
        callback = function(touchmenu_instance)
            local SpinWidget = require("ui/widget/spinwidget")
            UIManager:show(SpinWidget:new{
                title_text = opts.title,
                info_text = opts.info,
                value = Settings.read(opts.key, opts.default),
                value_min = opts.min,
                value_max = opts.max,
                value_step = opts.step,
                value_hold_step = opts.hold_step,
                precision = opts.precision,
                unit = opts.unit,
                default_value = opts.default,
                ok_text = _("Set"),
                callback = function(spin)
                    Settings.save(opts.key, spin.value)
                    if touchmenu_instance then touchmenu_instance:updateItems() end
                    if opts.refresh then plugin:refresh() end
                end,
            })
        end,
    }
end

function MangaEnhanced:addToMainMenu(menu_items)
    local refresh = function() self:refresh() end
    menu_items.mangaenhanced = {
        text = _("Manga Enhanced"),
        sorting_hint = "typeset",
        sub_item_table = {
            {
                text = _("Save a panel…"),
                help_text = _("Drag a box over a panel you love to save it to your panel gallery. Tip: assign 'Manga Enhanced: save a panel' to a gesture."),
                enabled_func = function() return self:isPaged() end,
                callback = function() self:onMangaEnhancedSavePanel() end,
            },
            {
                text = _("Panel gallery"),
                callback = function() self:onMangaEnhancedShowGallery() end,
            },
            {
                text = _("Recap"),
                help_text = _("Shows the last pages you read as thumbnails, so you can remember where the story was."),
                enabled_func = function() return self:isPaged() end,
                callback = function() self:showRecap(false) end,
                separator = true,
            },
            {
                text = _("Chapters"),
                sub_item_table = {
                    toggleItem(_("Find chapters automatically"), "chapters_enabled", true,
                        _("When you open a comic without a table of contents, look for chapters in ComicInfo.xml, the archive's folders and the image file names. The chapters fill in the table of contents, and KOReader's status bar can then show pages left in the chapter.")),
                    {
                        text = _("Find chapters in this file now"),
                        enabled_func = function() return self:isPaged() end,
                        callback = function() self:findChapters(true) end,
                    },
                    {
                        text = _("Scan pages for chapter breaks"),
                        help_text = _("Looks at every page and starts a new chapter after each near-empty page (like the small drawings between chapters). Takes a while on long books."),
                        enabled_func = function() return self:isPaged() end,
                        callback = function() self:scanChapterBreaks() end,
                    },
                    {
                        text = _("Remove found chapters"),
                        enabled_func = function()
                            local v = self:isPaged() and self.ui.doc_settings:readSetting("mangaenhanced_chapters")
                            return v == "comicinfo" or v == "names" or v == "scan"
                        end,
                        callback = function() self:removeChapters() end,
                    },
                },
            },
            {
                text = _("End of volume"),
                sub_item_table = {
                    toggleItem(_("Show the series screen"), "journey_enabled", true,
                        _("At the end of a comic, show how far you are through the series, how long the volume took, and buttons to mark it as read and open the next volume. Replaces KOReader's end of document action for comics.")),
                },
            },
            spinItem(self, {
                text = _("Recap after %1 days away"), key = "recap_days",
                default = 3, min = 0, max = 30, step = 1, hold_step = 7,
                title = _("Recap on return"),
                info = _("When you open a comic you haven't read for this many days, show the last pages you read. 0 turns it off."),
                separator = true,
            }),
            {
                text_func = function()
                    return Crop.smartEnabled() and T(_("Smart crop: %1%"), Crop.smartPct()) or _("Smart crop: off")
                end,
                sub_item_table = {
                    toggleItem(_("Skip cropping small content"), "smartcrop_enabled", true,
                        _("When Page crop is 'auto' and the detected content covers less than the threshold of the page area, show the whole page instead of zooming into the small content."),
                        refresh),
                    spinItem(self, {
                        text = _("Threshold: %1% of page area"), key = "smartcrop_pct",
                        default = Crop.DEFAULT_SMART_PCT, min = 5, max = 100, step = 5, hold_step = 10, unit = "%",
                        title = _("Smart crop threshold"), refresh = true, enabled_func = Crop.smartEnabled,
                        info = _("If the auto crop area is smaller than this percentage of the full page area, the page is not cropped.\n\nArea is width × height, so 90% × 90% is 81%."),
                    }),
                },
            },
            {
                text_func = function()
                    return Crop.steadyEnabled() and _("Steady crop: on") or _("Steady crop: off")
                end,
                sub_item_table = {
                    toggleItem(_("Keep crop size steady"), "steadycrop_enabled", true,
                        _("Grows each page's crop to match nearby pages, so the art doesn't change size from page to page. It never crops more than auto crop would, so no art is cut off."),
                        refresh),
                    spinItem(self, {
                        text = _("Compare with %1 pages either side"), key = "steadycrop_window",
                        default = Crop.DEFAULT_STEADY_WINDOW, min = 2, max = 30, step = 1, hold_step = 5,
                        title = _("Steady crop range"), refresh = true, enabled_func = Crop.steadyEnabled,
                        info = _("How many pages before and after the current one are used to work out the typical crop. Only pages you have already seen or that KOReader has pre-loaded count."),
                    }),
                },
            },
            {
                text_func = function()
                    return Crop.darkBorderEnabled() and _("Dark borders: crop") or _("Dark borders: off")
                end,
                sub_item_table = {
                    toggleItem(_("Crop black and grey page borders"), "darkborder_enabled", true,
                        _("Some pages, such as flashbacks, are framed in black or grey instead of white. Auto crop normally treats that frame as content. With this on, the frame is cropped like a white margin."),
                        refresh),
                },
            },
            {
                text = _("Auto manga setup"),
                sub_item_table = {
                    toggleItem(_("Set up manga automatically"), "autosetup_enabled", true,
                        _("The first time you open a CBZ or CBR whose ComicInfo.xml marks it as manga, turn on auto crop, plus right-to-left page turns when it says right-to-left. KCC and Calibre can write this information.")),
                    toggleItem(_("Treat all comics as right-to-left manga"), "autosetup_all_comics", false,
                        _("Also apply the manga setup to comic archives that have no manga information.")),
                    {
                        text = _("Apply to this book now"),
                        enabled_func = function() return self:isPaged() end,
                        callback = function() self:runAutoSetup(true) end,
                    },
                },
            },
            {
                text = _("Blank pages"),
                sub_item_table = {
                    toggleItem(_("Skip blank pages"), "skipblank_enabled", false,
                        _("Turns past pages with no visible content, in the direction you are reading.")),
                    spinItem(self, {
                        text = _("Blank if content under %1% of page"), key = "skipblank_pct",
                        default = Crop.BLANK_PCT, min = 0.5, max = 10, step = 0.5, hold_step = 1,
                        precision = "%.1f", unit = "%",
                        title = _("Blank page threshold"),
                        enabled_func = function() return Settings.isTrue("skipblank_enabled", false) end,
                        info = _("A page counts as blank when its content covers less than this share of the page area. 1% is about a 10% × 10% drawing. Raise it to also skip pages with a tiny mark or page number."),
                    }),
                },
            },
            {
                text = _("Double-page spreads"),
                sub_item_table = {
                    toggleItem(_("Rotate the screen for spreads"), "spreads_rotate", false,
                        _("When a page is wider than it is tall, switch to landscape for it, then back to portrait on the next normal page.\n\nThis only works if the file still has double-page spreads as single wide pages. KCC splits or rotates spreads by default, in which case there is nothing to rotate.\n\nIf ComicReader is set to show two pages in landscape, turn that off, or spreads will be shown next to another page.")),
                    toggleItem(_("Rotate clockwise"), "spreads_clockwise", true,
                        _("Untick to rotate anticlockwise instead.")),
                },
            },
            {
                text_func = function()
                    return Refresh.enabled() and _("E-ink refresh: dark and grey pages") or _("E-ink refresh: off")
                end,
                sub_item_table = {
                    toggleItem(_("Full refresh on dark and grey pages"), "refresh_enabled", false,
                        _("Flashes the screen on dark or grey pages, and when going from one to a lighter page, to clear ghosting.\n\nThis adds to KOReader's own full refresh setting (Settings > Screen > E-ink settings > Full refresh rate). If that is set to every page, this does nothing. Set it to never or every 6 pages, so light pages turn without a flash and dark ones still get one.")),
                    spinItem(self, {
                        text = _("Dark page: %1% or more dark"), key = "refresh_dark_pct",
                        default = Refresh.DEFAULT_DARK_PCT, min = 10, max = 90, step = 5, hold_step = 10, unit = "%",
                        title = _("Dark page threshold"), enabled_func = Refresh.enabled,
                        info = _("A page counts as dark when at least this share of the screen is dark. Lower it to flash more often."),
                    }),
                    spinItem(self, {
                        text = _("Grey page: %1% or more grey"), key = "refresh_grey_pct",
                        default = Refresh.DEFAULT_GREY_PCT, min = 0, max = 90, step = 5, hold_step = 10, unit = "%",
                        title = _("Grey page threshold"), enabled_func = Refresh.enabled,
                        info = _("A page counts as grey when at least this share of the screen is mid-grey, such as screentone shading. Grey leaves the most obvious ghosting without a full refresh. Lower it to flash more often, or set it to 0 to ignore grey."),
                    }),
                },
            },
        },
    }
end

return MangaEnhanced
