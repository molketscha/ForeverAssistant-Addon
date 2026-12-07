local addonName, addon = ...
local inventory = addon.inventory
local schemaVersion = 1
local window
local bagRows, bagPage
local selectedCharacter, selectedRegion
local view, search = "live", ""
local rowsPerPage = 6
local captureErrors = {
    I01 = "Spielregion nicht verfügbar",
    I02 = "Charakterschlüssel nicht verfügbar",
    I03 = "Charaktername nicht verfügbar",
    B01 = "Taschenschnittstelle oder Schutzprüfung fehlt",
    B02 = "Taschenkapazität nicht verfügbar",
    B03 = "Freiplatzanzahl nicht verfügbar",
    B04 = "Leerplatzliste fehlt oder ist widersprüchlich",
    B05 = "Gegenstandsangaben nicht verfügbar",
    B06 = "Gegenstands-Basis-ID nicht verfügbar",
    T01 = "Serverzeit nicht verfügbar",
    T02 = "Kalenderzeit nicht verfügbar",
    S01 = "Bestandsspeicher nicht lesbar oder unbekanntes Schema",
    S02 = "Neuer Taschenstand ungültig",
    S03 = "Zeitpunkt liegt vor dem gespeicherten Stand",
    X01 = "Interner Erfassungsfehler"
}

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

local function captureValue(expectedType, read, ...)
    local checked, value = pcall(read, ...)
    if checked then return readableValue(expectedType, value) end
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
    local count = captureValue("number", C_Container.GetContainerNumFreeSlots, bag)
    if not wholeNumber(count, 0, capacity) then return nil, "B03" end
    local values = C_Container.GetContainerFreeSlots(bag)
    if not readableTable(values)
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

local function readItem(bag, slot, includeID)
    local item = C_Container.GetContainerItemInfo(bag, slot)
    if not readableTable(item) or canaccesstable(item) ~= true then
        return nil
    end

    local name = readableValue("string", item.itemName)
    local count = readableValue("number", item.stackCount)
    if name and name ~= "" and wholeNumber(count, 1, math.huge) then
        if includeID then
            local id = readableValue("number", item.itemID)
            if not inventory.isInteger(id, 1) then return nil, nil, nil, "B06" end
            return name, count, id
        end
        return name, count
    end
end

local function scanBags(visit, includeID)
    local bags = Enum and Enum.BagIndex
    if not bags or bags.Backpack ~= 0 or bags.Bag_4 ~= 4
        or type(issecretvalue) ~= "function" or type(issecrettable) ~= "function"
        or type(canaccesstable) ~= "function" or type(C_Container) ~= "table" then
        visit(nil, nil, nil, nil, nil, "B01")
        return
    end

    for bag = bags.Backpack, bags.Bag_4 do
        local label = bag == bags.Backpack and "Rucksack" or ("Tasche %d"):format(bag)
        local ok, capacity = pcall(function()
            return readableValue("number", C_Container.GetContainerNumSlots(bag))
        end)

        if not ok or not wholeNumber(capacity, bag == bags.Backpack and 1 or 0, math.huge) then
            visit(label, nil, nil, nil, nil, "B02")
        elseif capacity > 0 then
            local checked, free, failure = pcall(readFreeSlots, bag, capacity)
            if not checked or not free then
                visit(label, nil, nil, nil, nil, failure or "B04")
            else
                for slot = 1, capacity do
                    if not free[slot] then
                        local read, name, count, id, reason = pcall(readItem, bag, slot, includeID)
                        if read and name then
                            visit(label, slot, name, count, id)
                        else
                            visit(label, slot, nil, nil, nil, reason or "B05")
                        end
                    end
                end
            end
        end
    end
end

local function readBagRows()
    local rows = {}
    scanBags(function(label, slot, name, count)
        if not label then
            rows[#rows + 1] = "Tascheninhalt nicht verfügbar."
        elseif not slot then
            rows[#rows + 1] = label .. " · nicht verfügbar"
        else
            local detail = name and ("%.0f × %s"):format(count, inventory.plainText(name)) or "nicht verfügbar"
            rows[#rows + 1] = ("%s, Platz %d · %s"):format(label, slot, detail)
        end
    end)
    if #rows == 0 then
        rows[1] = "Rucksack und Taschen sind leer."
    end
    return rows
end

local function readRegion()
    local region = readableValue("number", GetCurrentRegion())
    return inventory.isInteger(region, 1) and region or nil
end

local function readCalendarStamp(epoch)
    local calendar = date("*t", epoch)
    if not readableTable(calendar) or canaccesstable(calendar) ~= true then return nil end

    local year = readableValue("number", calendar.year)
    local month = readableValue("number", calendar.month)
    local day = readableValue("number", calendar.day)
    local hour = readableValue("number", calendar.hour)
    local minute = readableValue("number", calendar.min)
    if not inventory.isPlausibleTime(epoch, year, month, day, hour, minute) then return nil end
    return inventory.calendarStamp(year, month, day, hour, minute)
end

local function captureInventory()
    local checked, region = pcall(readRegion)
    if not checked or not region then return nil, "I01" end
    local guid = captureValue("string", UnitGUID, "player")
    if not inventory.isPlayerGUID(guid) then return nil, "I02" end
    local name = captureValue("string", UnitName, "player")
    if not name or name == "" then return nil, "I03" end
    local realm = inventory.realmLabel(captureValue("string", GetRealmName))

    local items, failure = {}
    scanBags(function(_, _, itemName, count, id, reason)
        if not itemName or not inventory.isInteger(count, 1) then
            failure = failure or reason or "B05"
            return
        end
        local previous = items[id]
        local total = (previous and previous.count or 0) + count
        if not inventory.isInteger(total, 1) then
            failure = failure or "S02"
            return
        end
        local label = previous and previous.name < itemName and previous.name or itemName
        items[id] = { name = label, count = total }
    end, true)
    if failure then return nil, failure end

    local epoch = captureValue("number", time)
    if not inventory.isEpochInRange(epoch) then return nil, "T01" end
    local converted, stamp = pcall(readCalendarStamp, epoch)
    if not converted or not stamp then return nil, "T02" end
    local saved, reason = inventory.save(region, guid, {
        name = name, realm = realm, epoch = epoch, stamp = stamp, items = items
    })
    if not saved then return nil, reason end
    return region, guid
end

local function renderBagPage()
    local first = (bagPage - 1) * rowsPerPage + 1
    for offset = 0, rowsPerPage - 1 do
        window["BagRow" .. (offset + 1)]:SetText(bagRows[first + offset] or "")
    end
    window.BagPage:SetText(("%d / %d"):format(bagPage, math.ceil(#bagRows / rowsPerPage)))
end

local function showRows(title, rows)
    bagRows, bagPage = rows, 1
    window.InventoryTitle:SetText(title)
    renderBagPage()
end

local function renderSaved(mode, advance)
    if not selectedRegion then
        local checked, region = pcall(readRegion)
        selectedRegion = checked and region or nil
    end
    view = mode
    local characters = inventory.characters(selectedRegion)
    if not characters then
        showRows("Gespeicherte Taschenbestände", { "Bestandsspeicher oder Spielregion nicht verfügbar." })
        return
    end
    if #characters == 0 then
        showRows("Gespeicherte Taschenbestände", { "Für diese Spielregion wurde noch kein Stand erfasst." })
        return
    end

    local items, title
    if mode == "total" then
        local oldest, newest
        local unknownTimeCount
        items, oldest, newest, unknownTimeCount = inventory.totals(characters)
        title = ("Gespeicherte Summe · %d Charaktere"):format(#characters)
        if items then
            local dates = oldest and (oldest.stamp == newest.stamp and newest.stamp
                or oldest.stamp .. " bis " .. newest.stamp) or nil
            title = title .. "\nErfasst: " .. (dates or "Zeit unbekannt")
            if unknownTimeCount > 0 then
                title = title .. (dates and (" · %d ohne Zeit"):format(unknownTimeCount)
                    or (" (%d Stände)"):format(unknownTimeCount))
            end
        end
    else
        local index = 1
        for i, character in ipairs(characters) do
            if character.guid == selectedCharacter then
                index = advance and i % #characters + 1 or i
                break
            end
        end
        local character = characters[index]
        selectedCharacter = character.guid
        local snapshot = character.snapshot
        items = snapshot.items
        local stamp = inventory.hasValidTime(snapshot) and snapshot.stamp or "Zeit unbekannt"
        title = ("%d/%d · %s (%s)\nErfasst: %s"):format(index, #characters,
            inventory.plainText(snapshot.name), inventory.plainText(snapshot.realm), stamp)
    end
    if search ~= "" then
        title = title .. " · Suche aktiv"
    end
    showRows(title, items and inventory.rows(items, search) or { "Gesamtsumme nicht verfügbar." })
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
    view, search = "live", ""
    selectedCharacter, selectedRegion = nil, nil
    window.InventoryStatus:SetText("")
    showRows("Aktueller Tascheninhalt", readBagRows())
    window:Show()
end

local function openSavedWindow()
    if bagRows then return end
    local settings = getSettings()
    showHelp(not settings or settings.showHelp ~= false)
    window.Character:SetText("Aktuelle Charakterübersicht über „Live“")
    window.BagUsage:SetText("")
    window.InventoryStatus:SetText("")
    window:Show()
end

local function readableField(parent, field, expectedType)
    if readableTable(parent) and canaccesstable(parent) == true then
        return readableValue(expectedType, parent[field])
    end
end

local function readAuctionatorPrice(id)
    local isLoaded = readableField(C_AddOns, "IsAddOnLoaded", "function")
    local metadata = readableField(C_AddOns, "GetAddOnMetadata", "function")
    if not isLoaded or not metadata then return end

    local _, loaded = isLoaded("Auctionator")
    if readableValue("boolean", loaded) ~= true
        or readableValue("string", metadata("Auctionator", "Version")) ~= "358" then
        return
    end

    local api = readableField(Auctionator, "API", "table")
    local version = readableField(api, "v1", "table")
    local getPrice = readableField(version, "GetAuctionPriceByItemID", "function")
    if not getPrice then return end

    local price = readableValue("number", getPrice("ForeverAssistant", id))
    if inventory.isInteger(price, 1) then return price end
end

local function lookupSavedPrice(query)
    local id = tonumber(query:match("^#(%d+)%s*$") or "")
    if not inventory.isInteger(id, 1) then
        return "Preisabfrage: /foreverassistant preis #Basis-ID"
    end

    local region = readRegion()
    local characters = region and inventory.characters(region)
    if not characters then return "Gespeicherte Taschenbestände nicht verfügbar." end
    for _, character in ipairs(characters) do
        if character.snapshot.items[id] then
            local ok, price = pcall(readAuctionatorPrice, id)
            if ok and price then
                return ("Auctionator · gespeicherter Stückpreis für #%.0f: %.0f Kupfer · Alter unbekannt"):format(id, price)
            end
            return "Gespeicherter Auctionator-Stückpreis nicht verfügbar."
        end
    end
    return "Diese Basis-ID ist in den gespeicherten Taschen der aktuellen Region nicht vorhanden."
end

local function handleSlash(...)
    if InCombatLockdown() then return end
    if select("#", ...) == 0 then
        openWindow()
        return
    end
    local text = readableValue("string", ...)
    if not text then return end
    if text == "" then
        openWindow()
    elseif #text <= 192 then
        local command, query = text:match("^(%S+)%s*(.*)$")
        if command == "suche" then
            openSavedWindow()
            search = inventory.query(query)
            renderSaved(view == "character" and view or "total")
        elseif command == "preis" then
            if not bagRows then
                openSavedWindow()
                renderSaved("total")
            end
            local ok, status = pcall(lookupSavedPrice, query)
            window.InventoryStatus:SetText(ok and status or "Gespeicherter Auctionator-Stückpreis nicht verfügbar.")
        end
    end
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
    SlashCmdList.FOREVERASSISTANT = handleSlash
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
        selectedCharacter, selectedRegion = nil, nil
        search, view = "", "live"
        for index = 1, rowsPerPage do
            window["BagRow" .. index]:SetText("")
        end
        window.BagPage:SetText("")
        window.InventoryTitle:SetText("")
        window.InventoryStatus:SetText("")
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

function ForeverAssistantUI.ShowLiveInventory()
    openWindow()
end

function ForeverAssistantUI.SaveInventory()
    if InCombatLockdown() or not bagRows then return end
    local checked, region, guid = pcall(captureInventory)
    if checked and region then
        selectedRegion, selectedCharacter = region, guid
        search = ""
        renderSaved("character")
        window.InventoryStatus:SetText("Vollständiger Taschenstand übernommen.")
    else
        local code = checked and captureErrors[guid] and guid or "X01"
        window.InventoryStatus:SetText(("%s · %s. Letzter Stand bleibt erhalten."):format(code, captureErrors[code]))
    end
end

function ForeverAssistantUI.ShowInventoryTotals()
    if not InCombatLockdown() and bagRows then renderSaved("total") end
end

function ForeverAssistantUI.NextInventoryCharacter()
    if not InCombatLockdown() and bagRows then renderSaved("character", view == "character") end
end
