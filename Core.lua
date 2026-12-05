local addonName = ...
local schemaVersion = 1
local window

local function getSettings()
    local settings = ForeverAssistantSettings
    if type(settings) == "table" and settings.schemaVersion == schemaVersion
        and (settings.showHelp == nil or type(settings.showHelp) == "boolean") then
        return settings
    end
end

local function showHelp(visible)
    if visible then
        window.Help:Show()
    else
        window.Help:Hide()
    end
end

local function openWindow()
    if InCombatLockdown() then
        return
    end

    local settings = getSettings()
    showHelp(not settings or settings.showHelp ~= false)
    window:Show()
end

local function setHelpVisible(visible)
    if InCombatLockdown() then
        return
    end

    if ForeverAssistantSettings == nil then
        ForeverAssistantSettings = { schemaVersion = schemaVersion }
    end

    local settings = getSettings()
    if settings then
        settings.showHelp = visible
        showHelp(visible)
    end
end

ForeverAssistantUI = {}

function ForeverAssistantUI.OnLoad(frame)
    window = frame
    frame:RegisterEvent("ADDON_LOADED")
end

function ForeverAssistantUI.OnEvent(frame, event, loadedAddon)
    if event ~= "ADDON_LOADED" or loadedAddon ~= addonName then
        return
    end

    frame:UnregisterEvent("ADDON_LOADED")
    SLASH_FOREVERASSISTANT1 = "/foreverassistant"
    SlashCmdList.FOREVERASSISTANT = openWindow
end

function ForeverAssistantUI.ShowHelp()
    setHelpVisible(true)
end

function ForeverAssistantUI.HideHelp()
    setHelpVisible(false)
end

function ForeverAssistantUI.Close()
    if not InCombatLockdown() then
        window:Hide()
    end
end
