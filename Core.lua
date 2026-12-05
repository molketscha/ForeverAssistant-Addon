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

local function readableValue(expectedType, ...)
    if select("#", ...) == 0 then
        return nil
    end

    local value = ...
    local checked, secret = pcall(issecretvalue, value)
    if checked and secret == false and type(value) == expectedType then
        return value
    end
end

local function readBagUsage()
    local total, occupied = 0, 0
    for bag = Enum.BagIndex.Backpack, Enum.BagIndex.Bag_4 do
        local slots = readableValue("number", C_Container.GetContainerNumSlots(bag))
        if not slots or slots < 0 or slots % 1 ~= 0 then
            return nil
        end
        if bag == Enum.BagIndex.Backpack and slots == 0 then
            return nil
        end
        if slots > 0 then
            local free = readableValue("number", C_Container.GetContainerNumFreeSlots(bag))
            if not free or free < 0 or free > slots or free % 1 ~= 0 then
                return nil
            end
            total = total + slots
            occupied = occupied + slots - free
        end
    end
    return occupied, total
end

local function updateOverview()
    local characterText = "Charakterdaten nicht verfügbar"
    local bagsText = "Taschenplätze nicht verfügbar"

    if type(issecretvalue) == "function" then
        local name = readableValue("string", UnitName("player"))
        local class = readableValue("string", UnitClass("player"))
        local level = readableValue("number", UnitLevel("player"))
        local levelText = "Stufe nicht verfügbar"
        if level and level >= 1 and level % 1 == 0 then
            levelText = ("Stufe %d"):format(level)
        end
        characterText = ("%s\n%s · %s"):format(
            name and name ~= "" and name or "Name nicht verfügbar",
            class and class ~= "" and class or "Klasse nicht verfügbar",
            levelText)

        local occupied, total = readBagUsage()
        if occupied then
            bagsText = ("Taschenplätze: %d / %d belegt"):format(occupied, total)
        end
    end

    window.Character:SetText(characterText)
    window.BagUsage:SetText(bagsText)
end

local function openWindow()
    if InCombatLockdown() then
        return
    end

    local settings = getSettings()
    showHelp(not settings or settings.showHelp ~= false)
    updateOverview()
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
