-- Loads main.lua with KOReader stubbed out, builds the whole menu, and drives
-- the page events, to catch mistakes outside the pure logic.
local H = dofile("spec/helper.lua")

local events, notes, ticks = {}, {}, {}
local function stub(name, value) package.preload[name] = function() return value end end
stub("gettext", function(s) return s end)
stub("ffi/util", { template = function(s, ...)
    local args = { ... }
    return (s:gsub("%%(%d)", function(i) return tostring(args[tonumber(i)]) end))
end })
stub("logger", { dbg = function() end, warn = function() end, info = function() end })
stub("ui/event", { new = function(_, name, ...) return { name = name, args = { ... } } end })
stub("ui/uimanager", { nextTick = function(_, f) table.insert(ticks, f) end, setDirty = function() end, show = function() end })
stub("ui/widget/container/widgetcontainer", { extend = function(_, t) return t end })
stub("ui/widget/notification", { notify = function(_, t) table.insert(notes, t) end })
stub("dispatcher", { registerAction = function() return true end })
local rotation = 0
stub("device", { screen = { getRotationMode = function() return rotation end, setRotationMode = function(_, m) rotation = m end } })
stub("apps/reader/modules/readerview", { paintTo = function() end })
stub("document/koptinterface", { getAutoBBox = function() return { x0 = 0, y0 = 0, x1 = 1, y1 = 1 } end })
local sizes = {}
stub("document/document", {
    getNativePageDimensions = function(_, p) return sizes[p] or { w = 1000, h = 1500 } end,
    getPageBBox = function() return { x0 = 0, y0 = 0, x1 = 1000, y1 = 1500 } end,
})
stub("document/doccache", { check = function() end, insert = function() end })
stub("cacheitem", { new = function(_, t) return t end })

local Plugin = dofile("mangaenhanced.koplugin/main.lua")

-- A fake reader
local ds_store = {}
local ds = {
    readSetting = function(_, k) return ds_store[k] end,
    saveSetting = function(_, k, v) ds_store[k] = v end,
    delSetting = function(_, k) ds_store[k] = nil end,
    isTrue = function(_, k) return ds_store[k] == true end,
}
local doc = { file = "/books/Naruto v02.cbz", is_new = true, info = { has_pages = true },
    configurable = { trim_page = 3, zoom_mode_genus = 4, zoom_mode_type = 2, zoom_range_number = 1, zoom_direction = 7 },
    getPageCount = function() return 100 end }
local view = { state = { page = 5 }, inverse_reading_order = false, page_scroll = false }
local ui = { paging = {}, document = doc, doc_settings = ds, view = view,
    menu = { registerToMainMenu = function() end },
    handleEvent = function(_, ev) table.insert(events, ev.name) end }
local p = setmetatable({ ui = ui, document = doc, view = view }, { __index = Plugin })
p:init()

-- Every menu entry's functions run without errors
local items = {}
p:addToMainMenu(items)
local count = 0
local function walk(list)
    for _, it in ipairs(list) do
        count = count + 1
        if it.text_func then H.check(type(it.text_func()) == "string", "text_func returns text") end
        if it.checked_func then it.checked_func() end
        if it.enabled_func then it.enabled_func() end
        if it.sub_item_table then walk(it.sub_item_table) end
        if it.sub_item_table_func then walk(it.sub_item_table_func()) end
    end
end
walk(items.mangaenhanced.sub_item_table)
H.check(count > 20, "menu has all entries")

-- Series: remember on save, reuse for a new volume
p:onReaderReady()
for _, f in ipairs(ticks) do f() end; ticks = {}
doc.configurable.trim_page = 1; doc.configurable.zoom_mode_genus = 3
view.inverse_reading_order = true
p:onSaveSettings()
local store = H.settings.mangaenhanced_series_store
H.check(store and store.naruto and store.naruto.trim_page == 1, "series settings saved under 'naruto'")

local doc2 = { file = "/books/Naruto v03.cbz", is_new = true, info = { has_pages = true },
    configurable = { trim_page = 3, zoom_mode_genus = 4 }, getPageCount = function() return 100 end }
local view2 = { state = { page = 1 }, inverse_reading_order = false }
local ui2 = setmetatable({ document = doc2, view = view2 }, { __index = ui })
local p2 = setmetatable({ ui = ui2, document = doc2, view = view2 }, { __index = Plugin })
events = {}
p2:onReaderReady()
for _, f in ipairs(ticks) do f() end; ticks = {}
H.check(doc2.configurable.zoom_mode_genus == 3, "zoom copied to the next volume")
local saw = {}
for _, e in ipairs(events) do saw[e] = true end
H.check(saw.ToggleReadingOrder and saw.PageCrop and saw.DefineZoom, "reading order, crop and zoom applied")

-- Page override cycle
p:onMangaEnhancedCyclePageCrop()
local Crop = require("mangaenhanced/crop")
H.check(Crop.getOverride(doc, 5) == "never", "first cycle: never crop")
p:onMangaEnhancedCyclePageCrop()
H.check(Crop.getOverride(doc, 5) == "always", "second cycle: always crop")
p:onMangaEnhancedCyclePageCrop()
H.check(Crop.getOverride(doc, 5) == nil, "third cycle: back to auto")
p:setPageOverride("never")
p:onSaveSettings()
H.check(ds_store.mangaenhanced_page_overrides and ds_store.mangaenhanced_page_overrides["5"] == "never", "override saved with the book")

-- Spread split: wide page switches to 2 columns, next normal page restores
H.settings.mangaenhanced_spreads_mode = "split"
sizes[11] = { w = 2000, h = 1500 }
view.inverse_reading_order = true
p:onPageUpdate(10); p:onPageUpdate(11)
for _, f in ipairs(ticks) do f() end; ticks = {}
H.check(doc.configurable.zoom_mode_genus == 2 and doc.configurable.zoom_range_number == 2, "spread uses two columns")
H.check(doc.configurable.zoom_direction == 0, "right-to-left order for manga")
p:onSaveSettings()
H.check(ds_store.kopt_zoom_mode_genus == 3, "split zoom isn't saved as the book's zoom")
p:onPageUpdate(12)
for _, f in ipairs(ticks) do f() end; ticks = {}
H.check(doc.configurable.zoom_mode_genus == 3 and doc.configurable.zoom_range_number == 1, "normal page restores the zoom")

-- Spread rotate
H.settings.mangaenhanced_spreads_mode = "rotate"
p:onPageUpdate(11)
events = {}
for _, f in ipairs(ticks) do f() end; ticks = {}
H.check(events[1] == "SetRotationMode", "spread rotates the screen")

print("plugin smoke: " .. H.passed .. " checks passed")
