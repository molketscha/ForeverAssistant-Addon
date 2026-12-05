local addonName = ...
local schemaVersion = 1
local window
local bagRows, bagPage
local rowsPerPage = 6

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

local function wholeNumber(value, minimum, maximum)
    return value and value >= minimum and value <= maximum and value % 1 == 0
end

local function readableTable(value)
    return readableValue("table", value) and issecrettable(value) == false
end

local function readFreeSlots(bag, capacity)
    local count = readableValue("number", C_Container.GetContainerNumFreeSlots(bag))
    local values = C_Container.GetContainerFreeSlots(bag)
    if not wholeNumber(count, 0, capacity) or not readableTable(values)
        or canaccesstable(values) ~= true or readableValue("number", #values) ~= count then
        return nil
    end

    local free = {}
    for index = 1, count do
        local slot = readableValue("number", values[index])
        if not wholeNumber(slot, 1, capacity) or free[slot] then
            return nil
        end
        free[slot] = true
    end
    return free
end

local function readItem(bag, slot)
    local item = C_Container.GetContainerItemInfo(bag, slot)
    if not readableTable(item) or canaccesstable(item) ~= true then
        return nil
    end

    local name = readableValue("string", item.itemName)
    local count = readableValue("number", item.stackCount)
    if name and name ~= "" and wholeNumber(count, 1, math.huge) then
        local plainName = name:gsub("|", "||"):gsub("%c", " ")
        return ("%d × %s"):format(count, plainName)
    end
end

local function readBagRows()
    local bags = Enum and Enum.BagIndex
    if not bags or bags.Backpack ~= 0 or bags.Bag_4 ~= 4 then
        return { "Tascheninhalt nicht verfügbar." }
    end

    local rows = {}
    for bag = bags.Backpack, bags.Bag_4 do
        local label = bag == bags.Backpack and "Rucksack" or ("Tasche %d"):format(bag)
        local ok, capacity = pcall(function()
            return readableValue("number", C_Container.GetContainerNumSlots(bag))
        end)

        if not ok or not wholeNumber(capacity, bag == bags.Backpack and 1 or 0, math.huge) then
            rows[#rows + 1] = label .. " · nicht verfügbar"
        elseif capacity > 0 then
            local checked, free = pcall(readFreeSlots, bag, capacity)
            if not checked or not free then
                rows[#rows + 1] = label .. " · nicht verfügbar"
            else
                for slot = 1, capacity do
                    if not free[slot] then
                        local read, item = pcall(readItem, bag, slot)
                        rows[#rows + 1] = ("%s, Platz %d · %s"):format(
                            label, slot, read and item or "nicht verfügbar")
                    end
                end
            end
        end
    end
    if #rows == 0 then
        rows[1] = "Rucksack und Taschen sind leer."
    end
    return rows
end

local function renderBagPage()
    local first = (bagPage - 1) * rowsPerPage + 1
    for offset = 0, rowsPerPage - 1 do
        window["BagRow" .. (offset + 1)]:SetText(bagRows[first + offset] or "")
    end
    window.BagPage:SetText(("%d / %d"):format(bagPage, math.ceil(#bagRows / rowsPerPage)))
end

local function updateOverview()
    local characterText = "Charakterdaten nicht verfügbar"
    local bagsText = "Taschenplätze nicht verfügbar"

    if type(issecretvalue) == "function" and type(UnitName) == "function"
        and type(UnitClass) == "function" and type(UnitLevel) == "function" then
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

    end
    local read, occupied, total = pcall(readBagUsage)
    if read and occupied then
        bagsText = ("Taschenplätze: %d / %d belegt"):format(occupied, total)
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
    if type(issecretvalue) == "function" and type(issecrettable) == "function"
        and type(canaccesstable) == "function" and type(C_Container) == "table" then
        bagRows = readBagRows()
    else
        bagRows = { "Tascheninhalt nicht verfügbar." }
    end
    bagPage = 1
    renderBagPage()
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
        bagRows, bagPage = nil, nil
        for index = 1, rowsPerPage do
            window["BagRow" .. index]:SetText("")
        end
        window.BagPage:SetText("")
        window:Hide()
    end
end

local function changeBagPage(offset)
    if not InCombatLockdown() and bagRows then
        local page = bagPage + offset
        if page >= 1 and page <= math.ceil(#bagRows / rowsPerPage) then
            bagPage = page
            renderBagPage()
        end
    end
end

function ForeverAssistantUI.PreviousBagPage()
    changeBagPage(-1)
end

function ForeverAssistantUI.NextBagPage()
    changeBagPage(1)
end
