--[[--
Manga Enhanced: improvements for reading manga and comics in KOReader.
https://github.com/AlexanderWilsonIET/mangaenhanced.koplugin
--]]

local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")
local T = require("ffi/util").template

-- Feature modules must be required here, while KOReader has this plugin's
-- folder on package.path.
local SmartCrop = require("mangaenhanced/smartcrop")
local Settings = require("mangaenhanced/settings")

SmartCrop.install()

local MangaEnhanced = WidgetContainer:extend{
    name = "mangaenhanced",
    is_doc_only = true,
}

function MangaEnhanced:init()
    self.ui.menu:registerToMainMenu(self)
end

-- Redraw the current page so a settings change shows straight away.
function MangaEnhanced:refresh()
    local doc = self.ui and self.ui.document
    if doc and doc.info and doc.info.has_pages then
        self.ui:handleEvent(Event:new("ReZoom"))
        UIManager:setDirty(self.ui.dialog or "all", "partial")
    end
end

function MangaEnhanced:getSmartCropMenu()
    return {
        text_func = function()
            if SmartCrop.isEnabled() then
                return T(_("Smart crop: %1%"), SmartCrop.getPct())
            end
            return _("Smart crop: off")
        end,
        sub_item_table = {
            {
                text = _("Skip cropping small content"),
                help_text = _("When Page crop is 'auto' and the detected content covers less than the threshold of the page area, show the whole page instead of zooming into the small content."),
                checked_func = SmartCrop.isEnabled,
                callback = function()
                    Settings.flip("smartcrop_enabled", true)
                    self:refresh()
                end,
            },
            {
                text_func = function()
                    return T(_("Threshold: %1% of page area"), SmartCrop.getPct())
                end,
                enabled_func = SmartCrop.isEnabled,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local SpinWidget = require("ui/widget/spinwidget")
                    UIManager:show(SpinWidget:new{
                        title_text = _("Smart crop threshold"),
                        info_text = _([[If the auto crop area is smaller than this percentage of the full page area, the page is not cropped.

Area is width × height, so 90% × 90% is 81%. Lower it if normal pages with wide margins stop being cropped.]]),
                        value = SmartCrop.getPct(),
                        value_min = 5,
                        value_max = 100,
                        value_step = 5,
                        value_hold_step = 10,
                        unit = "%",
                        default_value = SmartCrop.DEFAULT_PCT,
                        ok_text = _("Set"),
                        callback = function(spin)
                            Settings.save("smartcrop_pct", spin.value)
                            if touchmenu_instance then touchmenu_instance:updateItems() end
                            self:refresh()
                        end,
                    })
                end,
            },
        },
    }
end

function MangaEnhanced:addToMainMenu(menu_items)
    menu_items.mangaenhanced = {
        text = _("Manga Enhanced"),
        sorting_hint = "typeset",
        sub_item_table = {
            self:getSmartCropMenu(),
        },
    }
end

return MangaEnhanced
