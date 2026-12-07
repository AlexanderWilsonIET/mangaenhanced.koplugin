--[[--
Manga-aware e-ink refresh. After a new page is drawn, estimate how much of the
screen is dark. Request a full (flashing) refresh on dark pages, and when going
from a dark page to a light one, which is when ghosting is worst.
--]]

local Settings = require("mangaenhanced/settings")

local Refresh = {
    DEFAULT_DARK_PCT = 40,
    CHANGE = 0.25, -- a jump in darkness this big also triggers a flash
    GRID_X = 40,
    GRID_Y = 60,
}

function Refresh.enabled() return Settings.isTrue("refresh_enabled", false) end
function Refresh.darkPct() return Settings.read("refresh_dark_pct", Refresh.DEFAULT_DARK_PCT) end

--- Share of sampled pixels darker than mid-grey in rect (0..1).
-- get(x, y) returns a 0 (black) to 255 (white) value.
function Refresh.inkFraction(get, rect, grid_x, grid_y)
    grid_x, grid_y = grid_x or Refresh.GRID_X, grid_y or Refresh.GRID_Y
    if rect.w <= 0 or rect.h <= 0 then return 0 end
    local dark, total = 0, 0
    for i = 0, grid_x - 1 do
        local x = rect.x + math.floor((i + 0.5) * rect.w / grid_x)
        for j = 0, grid_y - 1 do
            local y = rect.y + math.floor((j + 0.5) * rect.h / grid_y)
            if get(x, y) < 128 then dark = dark + 1 end
            total = total + 1
        end
    end
    return dark / total
end

--- Whether to flash, given this page's and the previous page's darkness.
function Refresh.shouldFlash(ink, prev_ink, dark_pct)
    if ink >= dark_pct / 100 then return true end
    if prev_ink and prev_ink - ink >= Refresh.CHANGE then return true end
    return false
end

function Refresh.install()
    local ReaderView = require("apps/reader/modules/readerview")
    if ReaderView._mangaenhanced_orig_paintTo then return end
    local UIManager = require("ui/uimanager")
    local logger = require("logger")
    local orig = ReaderView.paintTo
    ReaderView._mangaenhanced_orig_paintTo = orig

    function ReaderView:paintTo(bb, x, y)
        local first_paint = self.state and self.state.drawn == false
        orig(self, bb, x, y)
        if not (first_paint and Refresh.enabled() and self.ui and self.ui.paging and not self.page_scroll) then
            return
        end
        local ok, err = pcall(function()
            local rect = { x = x, y = y, w = self.dimen.w, h = self.dimen.h }
            local ink = Refresh.inkFraction(function(px, py)
                return bb:getPixel(px, py):getColor8().a
            end, rect)
            if Refresh.shouldFlash(ink, self._mangaenhanced_prev_ink, Refresh.darkPct()) then
                UIManager:setDirty(nil, "full")
            end
            self._mangaenhanced_prev_ink = ink
        end)
        if not ok then logger.warn("MangaEnhanced: refresh check failed:", err) end
    end
end

return Refresh
