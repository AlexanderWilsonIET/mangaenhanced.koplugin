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
local ComicInfo = require("mangaenhanced/comicinfo")
local Crop = require("mangaenhanced/crop")
local Refresh = require("mangaenhanced/refresh")
local Series = require("mangaenhanced/series")
local Settings = require("mangaenhanced/settings")

Crop.install()
Refresh.install()

local MAX_BLANK_SKIPS = 5

local MangaEnhanced = WidgetContainer:extend{
    name = "mangaenhanced",
    is_doc_only = true,
}

function MangaEnhanced:init()
    self.ui.menu:registerToMainMenu(self)
    local ok, Dispatcher = pcall(require, "dispatcher")
    if ok and Dispatcher then
        Dispatcher:registerAction("mangaenhanced_cycle_page_crop", {
            category = "none", event = "MangaEnhancedCyclePageCrop", paging = true,
            title = _("Manga Enhanced: cycle crop for this page"),
        })
    end
end

local function autoSetupEnabled() return Settings.isTrue("autosetup_enabled", true) end
local function autoSetupAll() return Settings.isTrue("autosetup_all_comics", false) end
local function skipBlankEnabled() return Settings.isTrue("skipblank_enabled", false) end
local function spreadsMode()
    local mode = Settings.read("spreads_mode")
    if mode then return mode end
    -- v0.2 had an on/off rotate setting
    return Settings.isTrue("spreads_rotate", false) and "rotate" or "off"
end
local function seriesEnabled() return Settings.isTrue("series_enabled", true) end

-- Zoom settings changed while a spread is split, restored afterwards.
local SPLIT_KEYS = { "zoom_mode_genus", "zoom_mode_type", "zoom_range_number", "zoom_factor",
    "zoom_direction", "zoom_overlap_h", "zoom_overlap_v", "writing_direction" }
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
    Crop.overrides[self.document] = self.ui.doc_settings:readSetting("mangaenhanced_page_overrides") or {}
    -- Let the reader finish its own setup first.
    UIManager:nextTick(function()
        if autoSetupEnabled() then self:runAutoSetup(false) end
        if seriesEnabled() and self.document.is_new then self:applySeriesSettings() end
    end)
end

---------------------------------------------------------------- series settings

function MangaEnhanced:getSeriesKey()
    if self.series_key ~= nil then return self.series_key or nil end
    local ok, xml = pcall(ComicInfo.read, self.document.file)
    local name = ok and ComicInfo.parseSeries(xml) or nil
    self.series_key = Series.key(name, self.document.file) or false
    return self.series_key or nil
end

--- The book's settings as they should be remembered (ignoring a temporary split).
function MangaEnhanced:savedConfig()
    local config = {}
    for k, v in pairs(self.document.configurable) do config[k] = v end
    if self.split_saved then
        for k, v in pairs(self.split_saved) do config[k] = v end
    end
    return config
end

function MangaEnhanced:rememberSeriesSettings()
    if not (seriesEnabled() and self:isPaged()) or self.forget_series then return end
    local key = self:getSeriesKey()
    if not key then return end
    local snap = Series.capture(self:savedConfig(), self.view.inverse_reading_order)
    local all = Settings.read("series_store", {})
    Settings.save("series_store", Series.store(all, key, snap))
end

function MangaEnhanced:applySeriesSettings()
    local key = self:getSeriesKey()
    local snap = key and Settings.read("series_store", {})[key]
    if not snap then return end
    local config = self.document.configurable
    if snap.inverse_reading_order ~= nil and snap.inverse_reading_order ~= self.view.inverse_reading_order then
        self.ui:handleEvent(Event:new("ToggleReadingOrder", snap.inverse_reading_order))
    end
    -- Only auto/none crop can be applied without opening the crop editor.
    if (snap.trim_page == 1 or snap.trim_page == 3) and snap.trim_page ~= config.trim_page then
        self.ui:handleEvent(Event:new("ConfigChange", "trim_page", snap.trim_page))
        self.ui:handleEvent(Event:new("PageCrop", snap.trim_page == 1 and "auto" or "none"))
    end
    for _, k in ipairs(Series.CONFIG_KEYS) do
        if k ~= "trim_page" and snap[k] ~= nil then config[k] = snap[k] end
    end
    self.ui:handleEvent(Event:new("DefineZoom"))
    self.ui:handleEvent(Event:new("ReZoom"))
    Notification:notify(_("Manga Enhanced: used your settings from the last volume"))
end

---------------------------------------------------------------- page events

function MangaEnhanced:onPageUpdate(new_page)
    if not self:isPaged() or type(new_page) ~= "number" then return end
    local last = self.last_page
    self.last_page = new_page
    if not last or last == new_page then return end
    local direction = new_page > last and 1 or -1

    if skipBlankEnabled() and not self.view.page_scroll then
        if self:maybeSkipBlank(new_page, direction) then return end
    end
    self.blank_skips = 0

    local mode = spreadsMode()
    if mode == "rotate" then
        self:updateSpreadRotation(new_page)
    elseif mode == "split" then
        self:updateSpreadSplit(new_page)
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

--- Split a spread into its two halves using KOReader's "columns" zoom, in
-- the book's reading direction; put the normal zoom back on the next page.
function MangaEnhanced:updateSpreadSplit(page)
    local spread = Crop.isSpread(self.document, page)
    local config = self.document.configurable
    if spread and not self.split_saved then
        self.split_saved = {}
        for _, k in ipairs(SPLIT_KEYS) do self.split_saved[k] = config[k] end
        config.zoom_mode_genus = 2 -- columns
        config.zoom_range_number = 2
        config.zoom_overlap_h = 10
        config.zoom_direction = self.view.inverse_reading_order and 0 or 7 -- right-to-left or left-to-right
        UIManager:nextTick(function() self.ui:handleEvent(Event:new("DefineZoom")) end)
    elseif not spread and self.split_saved then
        for k, v in pairs(self.split_saved) do config[k] = v end
        self.split_saved = nil
        UIManager:nextTick(function() self.ui:handleEvent(Event:new("DefineZoom")) end)
    end
end

function MangaEnhanced:onSaveSettings()
    local ds = self.ui.doc_settings
    if not ds then return end
    -- Don't remember a temporary spread rotation or split as the book's settings.
    if self.spread_rotated and self.orig_rotation then
        ds:saveSetting("kopt_rotation_mode", self.orig_rotation)
    end
    if self.split_saved then
        for k, v in pairs(self.split_saved) do ds:saveSetting("kopt_" .. k, v) end
    end
    if self.document and Crop.overrides[self.document] then
        local o = Crop.overrides[self.document]
        if next(o) then ds:saveSetting("mangaenhanced_page_overrides", o)
        else ds:delSetting("mangaenhanced_page_overrides") end
    end
    self:rememberSeriesSettings()
end

function MangaEnhanced:onCloseDocument()
    if self.spread_rotated and self.orig_rotation then
        Screen:setRotationMode(self.orig_rotation)
        self.spread_rotated = false
    end
    if self.document then Crop.forget(self.document) end
end

---------------------------------------------------------------- per-page crop

function MangaEnhanced:currentPage()
    return self.view and self.view.state and self.view.state.page
end

function MangaEnhanced:setPageOverride(value)
    local page = self:currentPage()
    if not page then return end
    Crop.overrides[self.document] = Crop.overrides[self.document] or {}
    Crop.overrides[self.document][tostring(page)] = value
    self:refresh()
end

local OVERRIDE_LABELS = {
    [false] = _("auto"), always = _("always crop"), never = _("never crop"),
}

function MangaEnhanced:onMangaEnhancedCyclePageCrop()
    if not self:isPaged() then return end
    local page = self:currentPage()
    local now = Crop.getOverride(self.document, page) or false
    local next_value = ({ [false] = "never", never = "always", always = false })[now]
    self:setPageOverride(next_value or nil)
    Notification:notify(T(_("Page %1 crop: %2"), page, OVERRIDE_LABELS[next_value]))
    return true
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
                text_func = function()
                    local o = self:isPaged() and Crop.getOverride(self.document, self:currentPage()) or false
                    return T(_("This page's crop: %1"), OVERRIDE_LABELS[o or false])
                end,
                help_text = _("Override the crop for the page you're on, for the odd page that Smart crop or Dark borders gets wrong. Saved with the book.\n\nYou can also assign 'Manga Enhanced: cycle crop for this page' to a gesture."),
                enabled_func = function() return self:isPaged() end,
                sub_item_table_func = function()
                    local function item(text, value)
                        return {
                            text = text,
                            radio = true,
                            checked_func = function()
                                return (Crop.getOverride(self.document, self:currentPage()) or false) == value
                            end,
                            callback = function() self:setPageOverride(value or nil) end,
                        }
                    end
                    return {
                        item(_("Auto (use the settings below)"), false),
                        item(_("Always crop this page"), "always"),
                        item(_("Never crop this page"), "never"),
                    }
                end,
                separator = true,
            },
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
                text = _("Series settings"),
                sub_item_table = {
                    toggleItem(_("Reuse settings for the next volume"), "series_enabled", true,
                        _("When you open a new volume, use the crop, zoom and page turn direction you last used in another volume of the same series. The series comes from ComicInfo.xml, or from the file name without its volume number.")),
                    {
                        text_func = function()
                            local key = self:isPaged() and self:getSeriesKey()
                            return key and T(_("This book's series: %1"), key) or _("This book's series: unknown")
                        end,
                        enabled_func = function() return false end,
                    },
                    {
                        text = _("Forget this series"),
                        enabled_func = function() return self:isPaged() and self:getSeriesKey() ~= nil end,
                        callback = function()
                            local all = Settings.read("series_store", {})
                            all[self:getSeriesKey()] = nil
                            Settings.save("series_store", all)
                            self.forget_series = true
                            Notification:notify(_("Manga Enhanced: series settings forgotten"))
                        end,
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
                text_func = function()
                    local labels = { off = _("off"), rotate = _("rotate"), split = _("split") }
                    return T(_("Double-page spreads: %1"), labels[spreadsMode()] or spreadsMode())
                end,
                help_text = _("A spread is a page wider than it is tall. This only does something if your files still contain spreads as single wide pages: KCC splits or rotates them by default."),
                sub_item_table = {
                    {
                        text = _("Show as normal"),
                        radio = true,
                        checked_func = function() return spreadsMode() == "off" end,
                        callback = function() Settings.save("spreads_mode", "off") end,
                    },
                    {
                        text = _("Split into two halves"),
                        help_text = _("Shows the spread as two screens, one half at a time, in the book's reading direction (right half first for right-to-left manga). The next normal page goes back to your usual zoom."),
                        radio = true,
                        checked_func = function() return spreadsMode() == "split" end,
                        callback = function() Settings.save("spreads_mode", "split") end,
                    },
                    {
                        text = _("Rotate the screen"),
                        help_text = _("Switches to landscape for the spread, then back to portrait on the next normal page.\n\nIf ComicReader is set to show two pages in landscape, turn that off, or spreads will be shown next to another page."),
                        radio = true,
                        checked_func = function() return spreadsMode() == "rotate" end,
                        callback = function() Settings.save("spreads_mode", "rotate") end,
                        separator = true,
                    },
                    toggleItem(_("Rotate clockwise"), "spreads_clockwise", true,
                        _("Untick to rotate anticlockwise instead.")),
                },
            },
            {
                text_func = function()
                    return Refresh.enabled() and _("E-ink refresh: dark pages") or _("E-ink refresh: off")
                end,
                sub_item_table = {
                    toggleItem(_("Full refresh on dark pages"), "refresh_enabled", false,
                        _("Flashes the screen on dark pages and when going from a dark page to a light one, to clear ghosting.\n\nThis adds to KOReader's own full refresh setting (Settings > Screen > E-ink settings > Full refresh rate). If that is set to every page, this does nothing. Set it to never or every 6 pages, so light pages turn without a flash and dark ones still get one.")),
                    spinItem(self, {
                        text = _("Dark page: %1% or more dark"), key = "refresh_dark_pct",
                        default = Refresh.DEFAULT_DARK_PCT, min = 10, max = 90, step = 5, hold_step = 10, unit = "%",
                        title = _("Dark page threshold"), enabled_func = Refresh.enabled,
                        info = _("A page counts as dark when at least this share of the screen is dark. Lower it to flash more often."),
                    }),
                },
            },
        },
    }
end

return MangaEnhanced
