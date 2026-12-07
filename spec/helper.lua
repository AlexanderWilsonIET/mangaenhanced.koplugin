-- Minimal stubs for the KOReader modules the plugin's logic needs.
local M = { settings = {}, passed = 0 }
local settings = M.settings
G_reader_settings = {
    readSetting = function(_, k, d) if settings[k] == nil then return d end return settings[k] end,
    saveSetting = function(_, k, v) settings[k] = v end,
    nilOrTrue = function(_, k) return settings[k] == nil or settings[k] == true end,
    isTrue = function(_, k) return settings[k] == true end,
    flipNilOrTrue = function(_, k) settings[k] = not (settings[k] == nil or settings[k] == true) end,
    flipTrue = function(_, k) settings[k] = not (settings[k] == true) end,
}
package.path = "mangaenhanced.koplugin/?.lua;" .. package.path

function M.check(cond, msg)
    if not cond then error("FAILED: " .. msg, 2) end
    M.passed = M.passed + 1
end

function M.near(a, b) return math.abs(a - b) < 1e-6 end

return M
