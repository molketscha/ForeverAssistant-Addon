local _, addon = ...
local inventory = {}
addon.inventory = inventory

local schemaVersion = 1
local maxInteger = 9007199254740991
local earliestPlausibleEpoch = 1793491200
local latestPlausibleEpoch = 4102444800
local maxCalendarDelta = 86400

function inventory.isInteger(value, minimum, maximum)
    return type(value) == "number" and value >= minimum and value <= (maximum or maxInteger)
        and value % 1 == 0
end

function inventory.isPlayerGUID(value)
    return type(value) == "string" and #value <= 80 and value:match("^Player%-%d+%-%x+$") ~= nil
end

local function validText(value)
    return type(value) == "string" and value ~= "" and #value <= 512
end

function inventory.realmLabel(readableRealm)
    if validText(readableRealm) then return readableRealm end
    return "Realm unbekannt"
end

function inventory.plainText(value)
    return (value:gsub("|", "||"):gsub("%c", " "))
end

local daysPerMonth = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

function inventory.calendarStamp(year, month, day, hour, minute)
    if not inventory.isInteger(year, 1, 9999) or not inventory.isInteger(month, 1, 12)
        or not inventory.isInteger(hour, 0, 23) or not inventory.isInteger(minute, 0, 59) then
        return nil
    end
    local days = daysPerMonth[month]
    if month == 2 and year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0) then
        days = 29
    end
    if inventory.isInteger(day, 1, days) then
        return ("%02d.%02d.%04d %02d:%02d"):format(day, month, year, hour, minute)
    end
end

local function stampParts(stamp)
    if type(stamp) ~= "string" then return false end
    local day, month, year, hour, minute = stamp:match("^(%d%d)%.(%d%d)%.(%d%d%d%d) (%d%d):(%d%d)$")
    if not day then return nil end
    return tonumber(year), tonumber(month), tonumber(day), tonumber(hour), tonumber(minute)
end

local function calendarSeconds(year, month, day, hour, minute)
    local stamp = inventory.calendarStamp(year, month, day, hour, minute)
    if not stamp then return nil end
    local daysBeforeYear = year - 1
    local days = daysBeforeYear * 365 + math.floor(daysBeforeYear / 4)
        - math.floor(daysBeforeYear / 100) + math.floor(daysBeforeYear / 400)
    for index = 1, month - 1 do
        days = days + daysPerMonth[index]
        if index == 2 and year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0) then
            days = days + 1
        end
    end
    days = days + day - 1
    return ((days * 24 + hour) * 60 + minute) * 60 - 62135596800
end

function inventory.isEpochInRange(epoch)
    return inventory.isInteger(epoch, earliestPlausibleEpoch, latestPlausibleEpoch - 1)
end

function inventory.isPlausibleTime(epoch, year, month, day, hour, minute)
    if not inventory.isEpochInRange(epoch) then return false end
    local calendar = calendarSeconds(year, month, day, hour, minute)
    return calendar ~= nil and math.abs(calendar - epoch) <= maxCalendarDelta
end

local function snapshotTime(snapshot)
    local year, month, day, hour, minute = stampParts(snapshot.stamp)
    if not year or not inventory.isPlausibleTime(snapshot.epoch, year, month, day, hour, minute) then
        return nil
    end
    return snapshot.epoch
end

function inventory.hasValidTime(snapshot)
    return type(snapshot) == "table" and snapshotTime(snapshot) ~= nil
end

local function validSnapshotContents(snapshot)
    if type(snapshot) ~= "table" or not validText(snapshot.name) or not validText(snapshot.realm)
        or type(snapshot.items) ~= "table" then
        return false
    end
    for id, item in pairs(snapshot.items) do
        if not inventory.isInteger(id, 1) or type(item) ~= "table" or not validText(item.name)
            or not inventory.isInteger(item.count, 1) then
            return false
        end
    end
    return true
end

local function readStore()
    local store = ForeverAssistantInventory
    if store == nil then
        return { version = schemaVersion, regions = {} }
    end
    if type(store) ~= "table" or store.version ~= schemaVersion or type(store.regions) ~= "table" then
        return nil
    end
    for region, characters in pairs(store.regions) do
        if not inventory.isInteger(region, 1) or type(characters) ~= "table" then
            return nil
        end
        for guid, snapshot in pairs(characters) do
            if not inventory.isPlayerGUID(guid) or not validSnapshotContents(snapshot) then
                return nil
            end
        end
    end
    return store
end

function inventory.save(region, guid, snapshot)
    local store = readStore()
    if not store then
        return false, "S01"
    end
    if not inventory.isInteger(region, 1) or not inventory.isPlayerGUID(guid)
        or not validSnapshotContents(snapshot) or not inventory.hasValidTime(snapshot) then
        return false, "S02"
    end

    local characters = store.regions[region]
    if characters then
        local previous = characters[guid]
        local previousEpoch = previous and snapshotTime(previous)
        if previousEpoch and previousEpoch > snapshot.epoch then
            return false, "S03"
        end
        characters[guid] = snapshot
    else
        store.regions[region] = { [guid] = snapshot }
    end
    ForeverAssistantInventory = store
    return true
end

function inventory.characters(region)
    local store = readStore()
    if not store or not inventory.isInteger(region, 1) then
        return nil
    end

    local characters = {}
    for guid, snapshot in pairs(store.regions[region] or {}) do
        characters[#characters + 1] = { guid = guid, snapshot = snapshot }
    end
    table.sort(characters, function(left, right)
        local a, b = left.snapshot, right.snapshot
        if a.name ~= b.name then return a.name < b.name end
        if a.realm ~= b.realm then return a.realm < b.realm end
        return left.guid < right.guid
    end)
    return characters
end

function inventory.totals(characters)
    local items, oldest, newest, unknownTimeCount = {}, nil, nil, 0
    for _, character in ipairs(characters) do
        local snapshot = character.snapshot
        local epoch = snapshotTime(snapshot)
        if epoch then
            if not oldest or epoch < oldest.epoch then oldest = snapshot end
            if not newest or epoch > newest.epoch then newest = snapshot end
        else
            unknownTimeCount = unknownTimeCount + 1
        end
        for id, item in pairs(snapshot.items) do
            local total = items[id]
            local count = (total and total.count or 0) + item.count
            if not inventory.isInteger(count, 1) then
                return nil
            end
            if not total or (epoch and (not total.epoch or epoch > total.epoch)) then
                items[id] = { name = item.name, count = count, epoch = epoch }
            else
                total.count = count
            end
        end
    end
    return items, oldest, newest, unknownTimeCount
end

local function lower(value)
    return (value:lower():gsub("Ä", "ä"):gsub("Ö", "ö"):gsub("Ü", "ü"):gsub("ẞ", "ß"))
end

function inventory.rows(items, query)
    local matches = {}
    local idQuery = query:match("^#(%d+)$")
    for id, item in pairs(items) do
        if (idQuery and tonumber(idQuery) == id)
            or (not idQuery and lower(item.name):find(query, 1, true)) then
            matches[#matches + 1] = { id = id, item = item }
        end
    end
    table.sort(matches, function(left, right)
        if left.item.name ~= right.item.name then return left.item.name < right.item.name end
        return left.id < right.id
    end)
    local rows = {}
    for _, match in ipairs(matches) do
        rows[#rows + 1] = ("%.0f × %s (#%.0f)"):format(match.item.count,
            inventory.plainText(match.item.name), match.id)
    end
    if #rows == 0 then
        rows[1] = query == "" and "Gespeicherte Taschen sind leer." or "Keine passenden Gegenstände."
    end
    return rows
end

function inventory.query(value)
    return lower(value:match("^%s*(.-)%s*$"))
end
