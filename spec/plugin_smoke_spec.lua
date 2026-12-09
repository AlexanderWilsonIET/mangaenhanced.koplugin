-- Loads main.lua with KOReader stubbed out, builds the whole menu, and drives
-- the new features, to catch mistakes outside the pure logic.
local H = dofile("spec/helper.lua")

local events, notes, ticks, shown = {}, {}, {}, {}
local function stub(name, value) package.preload[name] = function() return value end end
stub("gettext", function(s) return s end)
stub("ffi/util", { template = function(s, ...)
    local args = { ... }
    return (s:gsub("%%(%d)", function(i) return tostring(args[tonumber(i)]) end))
end })
stub("logger", { dbg = function() end, warn = function(...) print("warn", ...) end, info = function() end })
stub("ui/event", { new = function(_, name, ...) return { name = name, args = { ... } } end })
stub("ui/uimanager", {
    nextTick = function(_, f) table.insert(ticks, f) end,
    scheduleIn = function(_, _, f) table.insert(ticks, f) end,
    setDirty = function() end, forceRePaint = function() end,
    show = function(_, w) table.insert(shown, w) end, close = function() end,
    getTopmostVisibleWidget = function() return nil end,
})
local function new(c, x) x = x or {}; setmetatable(x, { __index = c }); if x.init then x:init() end; return x end
local function class(t)
    t = t or {}
    t.new = new
    t.extend = function(self, o) o = o or {}; setmetatable(o, { __index = self }); return o end
    return t
end
stub("ui/widget/container/widgetcontainer", class())
stub("ui/widget/notification", { notify = function(_, t) table.insert(notes, t) end })
stub("ui/widget/buttondialog", class())
stub("ui/widget/infomessage", class())
stub("ui/widget/pagebrowserwidget", class())
stub("ui/widget/booklist", { getBookStatus = function(p) return p:match("v03") and "complete" or "reading" end })
stub("dispatcher", { registerAction = function() return true end })
stub("device", { screen = { getRotationMode = function() return 0 end, setRotationMode = function() end } })
stub("apps/reader/modules/readerview", { paintTo = function() end })
local status_orig_called = false
local ReaderStatus = { onEndOfBook = function() status_orig_called = true end }
stub("apps/reader/modules/readerstatus", ReaderStatus)
stub("document/koptinterface", { getAutoBBox = function() return { x0 = 0, y0 = 0, x1 = 1, y1 = 1 } end,
    getContextHash = function(_, _, p, _, l) table.insert(l, p) end,
    createContext = function(_, _, p) return { zoom = 1, src = {}, free = function() end,
        getAutoBBox = function() if p == 3 or p == 7 then return 400, 600, 500, 700 end return 10, 10, 990, 1490 end } end })
stub("document/document", {
    getNativePageDimensions = function() return { w = 1000, h = 1500 } end,
    getPageBBox = function() return { x0 = 0, y0 = 0, x1 = 1000, y1 = 1500 } end,
})
stub("document/doccache", { check = function() end, insert = function() end })
stub("cacheitem", { new = function(_, t) return t end })
local dir_files = { "Naruto v01.cbz", "Naruto v02.cbz", "Naruto v03.cbz", "Naruto v04.cbz", "Bleach v01.cbz" }
stub("libs/libkoreader-lfs", {
    dir = function() local i = 0; return function() i = i + 1; return dir_files[i] end end,
    attributes = function() return "file" end,
})
local opened
stub("apps/filemanager/filemanagerutil", { openFile = function(_, p) opened = p end })
stub("datastorage", { getDataDir = function() return "/tmp/koreader" end })
stub("util", { makePath = function() end })

local Plugin = dofile("mangaenhanced.koplugin/main.lua")
H.check(ReaderStatus._mangaenhanced_orig_onEndOfBook ~= nil, "end of book is hooked")

local ds_store = { mangaenhanced_last_read = os.time() - 5 * 86400 }
local ds = {
    readSetting = function(_, k) return ds_store[k] end,
    saveSetting = function(_, k, v) ds_store[k] = v end,
    delSetting = function(_, k) ds_store[k] = nil end,
    isTrue = function(_, k) return ds_store[k] == true end,
}
local doc = { file = "/books/Naruto v02.cbz", info = { has_pages = true },
    configurable = { trim_page = 1 }, render_mode = 0,
    getPageCount = function() return 10 end, getToc = function() return {} end,
    getNativePageDimensions = function() return { w = 1000, h = 1500 } end,
    _document = { openPage = function() return { getPagePix = function() end, close = function() end } end } }
local view = { state = { page = 6 }, inverse_reading_order = true, page_scroll = false }
local marked = false
local hm = { toc = {}, setupToc = function(self) self.setup = true end }
local ui = { paging = {}, document = doc, doc_settings = ds, view = view, handmade = hm, thumbnail = {},
    status = { markBook = function() marked = true end },
    menu = { registerToMainMenu = function() end },
    handleEvent = function(_, ev) table.insert(events, ev.name) end }
local p = setmetatable({ ui = ui, document = doc, view = view }, { __index = Plugin })
ui.mangaenhanced = p
p:init()

-- Menu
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
    end
end
walk(items.mangaenhanced.sub_item_table)
H.check(count > 25, "menu has all entries")

-- Opening the book: recap after 5 days away; no chapters in this fake archive
p:onReaderReady()
for _, f in ipairs(ticks) do f() end; ticks = {}
H.check(shown[#shown] and shown[#shown].focus_page == 4, "recap shows the pages before where you were")

-- Reading time
p.last_turn = os.time() - 30
p:onPageUpdate(7)
H.check(p.read_secs >= 30, "reading time counted")

-- Scan for chapter breaks: pages 3 and 7 are near-empty
p:scanChapterBreaks()
while #ticks > 0 do local t = ticks; ticks = {}; for _, f in ipairs(t) do f() end end
H.check(hm.toc_enabled and #hm.toc == 3 and hm.toc[2].page == 4 and hm.toc[3].page == 8, "chapters from breaks fill the table of contents")
H.check(ds_store.mangaenhanced_chapters == "scan", "chapter source saved")
p:removeChapters()
H.check(not hm.toc_enabled and #hm.toc == 0, "chapters removed")

-- End of book
p.read_secs = 45 * 60
H.check(ReaderStatus.onEndOfBook({ ui = ui }) == true and not status_orig_called, "our end screen replaces KOReader's")
local dlg = shown[#shown]
H.check(dlg.title:match("Naruto v02 finished") and dlg.title:match("Volume 2 of 4") and dlg.title:match("Read in 45 min"), "end screen text")
H.check(dlg.buttons[1][1].text:match("Naruto v04"), "next unread volume offered (v03 is finished)")
dlg.buttons[1][1].callback()
for _, f in ipairs(ticks) do f() end; ticks = {}
H.check(marked and opened == "/books/Naruto v04.cbz", "marks as read and opens the next volume")
H.settings.mangaenhanced_journey_enabled = false
ReaderStatus.onEndOfBook({ ui = ui })
H.check(status_orig_called, "turned off: KOReader's own end screen")

-- Save
p:onSaveSettings()
H.check(ds_store.mangaenhanced_read_secs == 45 * 60 and ds_store.mangaenhanced_last_read, "time and last read saved")

print("plugin smoke: " .. H.passed .. " checks passed")
