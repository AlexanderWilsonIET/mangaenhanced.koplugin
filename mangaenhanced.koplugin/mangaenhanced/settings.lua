-- Shared settings helpers. All settings are global and prefixed "mangaenhanced_".
local Settings = {}

local PREFIX = "mangaenhanced_"

function Settings.read(key, default)
    return G_reader_settings:readSetting(PREFIX .. key, default)
end

function Settings.save(key, value)
    G_reader_settings:saveSetting(PREFIX .. key, value)
end

function Settings.isTrue(key, default_true)
    if default_true then
        return G_reader_settings:nilOrTrue(PREFIX .. key)
    end
    return G_reader_settings:isTrue(PREFIX .. key)
end

function Settings.flip(key, default_true)
    if default_true then
        G_reader_settings:flipNilOrTrue(PREFIX .. key)
    else
        G_reader_settings:flipTrue(PREFIX .. key)
    end
end

return Settings
