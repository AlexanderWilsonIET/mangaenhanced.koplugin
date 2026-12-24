--[[--
Manga-aware e-ink refresh. After a new page is drawn, estimate how much of the
screen is dark and how much is mid-grey (screentone, shading). Request a full
(flashing) refresh on dark or grey pages, and when going from one to a lighter
page, which is when ghosting is worst.
--]]

local Settings = require("mangaenhanced/settings")

local Refresh = {
    DEFAULT_DARK_PCT = 40,
    DEFAULT_GREY_PCT = 30,
    GREY_MIN = 48,  -- values from here...
    GREY_MAX = 208, -- ...to here count as grey
    CHANGE = 0.25, -- a jump in darkness this big also triggers a flash
    GRID_X = 40,
    GRID_Y = 60,
}

function Refresh.enabled() return Settings.isTrue("refresh_enabled", false) end
function Refresh.darkPct() return Settings.read("refresh_dark_pct", Refresh.DEFAULT_DARK_PCT) end
function Refresh.greyPct() return Settings.read("refresh_grey_pct", Refresh.DEFAULT_GREY_PCT) end

--- Shares of sampled pixels in rect (0..1) that are dark (below mid-grey) and
-- grey (between GREY_MIN and GREY_MAX). get(x, y) returns 0 (black) to 255 (white).
function Refresh.inkFractions(get, rect, grid_x, grid_y)
    grid_x, grid_y = grid_x or Refresh.GRID_X, grid_y or Refresh.GRID_Y
    if rect.w <= 0 or rect.h <= 0 then return 0, 0 end
    local dark, grey, total = 0, 0, 0
    for i = 0, grid_x - 1 do
        local x = rect.x + math.floor((i + 0.5) * rect.w / grid_x)
        for j = 0, grid_y - 1 do
            local y = rect.y + math.floor((j + 0.5) * rect.h / grid_y)
            local v = get(x, y)
            if v < 128 then dark = dark + 1 end
            if v >= Refresh.GREY_MIN and v <= Refresh.GREY_MAX then grey = grey + 1 end
            total = total + 1
        end
    end
    return dark / total, grey / total
end

--- Share of sampled pixels darker than mid-grey in rect (0..1).
function Refresh.inkFraction(get, rect, grid_x, grid_y)
    return (Refresh.inkFractions(get, rect, grid_x, grid_y))
end

--- Whether to flash, given this page's and the previous page's share of
-- something (dark or grey) and the threshold in percent.
function Refresh.shouldFlash(ink, prev_ink, pct)
    if ink >= pct / 100 then return true end
    if prev_ink and prev_ink - ink >= Refresh.CHANGE then return true end
    return false
end

--- Whether to flash for a page, given {dark=, grey=} for it and the previous page.
function Refresh.decide(cur, prev, dark_pct, grey_pct)
    prev = prev or {}
    if Refresh.shouldFlash(cur.dark, prev.dark, dark_pct) then return true, "dark" end
    if grey_pct and grey_pct > 0 and Refresh.shouldFlash(cur.grey, prev.grey, grey_pct) then
        return true, "grey"
    end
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
            local dark, grey = Refresh.inkFractions(function(px, py)
                return bb:getPixel(px, py):getColor8().a
            end, rect)
            local cur = { dark = dark, grey = grey }
            if Refresh.decide(cur, self._mangaenhanced_prev_ink, Refresh.darkPct(), Refresh.greyPct()) then
                UIManager:setDirty(nil, "full")
            end
            self._mangaenhanced_prev_ink = cur
        end)
        if not ok then logger.warn("MangaEnhanced: refresh check failed:", err) end
    end
end

return Refresh
