local _, ns = ...

local CLASS_COLORS = RAID_CLASS_COLORS or {}

function ns.IsAccessible(value)
    if canaccessvalue then
        return canaccessvalue(value)
    end
    if issecretvalue then
        return not issecretvalue(value)
    end
    return true
end

local function IsUnknownPlayerName(name)
    if type(name) ~= "string" then
        return true
    end
    if (type(UNKNOWNOBJECT) == "string" and name == UNKNOWNOBJECT)
        or (type(UNKNOWN) == "string" and name == UNKNOWN) then
        return true
    end
    local lowerName = name:lower()
    return lowerName == "unknown"
        or lowerName == "unknown entity"
        or lowerName == "unknown player"
end

function ns.NormalizePlayerName(name, surname)
    if not ns.IsAccessible(name) or type(name) ~= "string" or name == "" then
        return nil, nil
    end
    local linkedName = name:match("|Hplayer:[^|]+|h%[(.-)%]|h")
    if linkedName then
        name = linkedName
    else
        name = name:gsub("|Hplayer:([^:|]+).*|h%[.-%]|h", "%1")
    end
    name = name:match("^%s*(.-)%s*$")
    if name == "" or IsUnknownPlayerName(name) then
        return nil, nil
    end

    if surname ~= nil then
        if not ns.IsAccessible(surname) or type(surname) ~= "string" then
            return nil, nil
        end
        surname = surname:match("^%s*(.-)%s*$")
        if surname ~= "" then
            if IsUnknownPlayerName(surname) then
                return nil, nil
            end
            name = name .. " " .. surname
        end
    end

    -- Older SavedVariables and some chat links use Name-Realm; Forever names
    -- have no realm, so normalize that separator to the first/surname format.
    name = name:gsub("%s*%-%s*", " ")
    name = name:gsub("%s+", " ")
    name = name:match("^%s*(.-)%s*$")
    if name == "" or IsUnknownPlayerName(name) then
        return nil, nil
    end
    return name, name
end

local function MergeHistory(target, source, limit)
    if type(source) == "table" then
        for _, entry in ipairs(source) do
            if type(entry) == "table" then
                target[#target + 1] = entry
            end
        end
    end
    table.sort(target, function(a, b)
        return (a.timestamp or 0) < (b.timestamp or 0)
    end)
    while #target > limit do
        table.remove(target, 1)
    end
end

local function MergePlayerRecord(target, source)
    for _, field in ipairs({ "mismatchCount", "unusableCount", "duplicateCount", "excessiveCount" }) do
        target[field] = (target[field] or 0) + (source[field] or 0)
    end
    target.lastSeen = math.max(target.lastSeen or 0, source.lastSeen or 0)
    target.lastOffenseAt = math.max(target.lastOffenseAt or 0, source.lastOffenseAt or 0)
    target.avoided = target.avoided or source.avoided
    target.bypassAlerts = target.bypassAlerts or source.bypassAlerts
    target.cleanRunCleanup = target.cleanRunCleanup or source.cleanRunCleanup
    target.nonOffender = target.nonOffender and source.nonOffender or false
    if not target.note or target.note == "" then
        target.note = source.note
    end
    target.classFile = target.classFile or source.classFile
    target.className = target.className or source.className

    target.history = target.history or {}
    target.needHistory = target.needHistory or {}
    MergeHistory(target.history, source.history, 25)
    MergeHistory(target.needHistory, source.needHistory, 100)
end

local function GetLegacyRealmSuffix()
    if GetNormalizedRealmName then
        local realm = GetNormalizedRealmName()
        if realm and realm ~= "" then
            return realm
        end
    end
    if GetRealmName then
        local realm = GetRealmName()
        if realm and realm ~= "" then
            return realm:gsub("[%s%-]", "")
        end
    end
    return nil
end

function ns.MigratePlayerRecords(db)
    if type(db) ~= "table" or type(db.players) ~= "table" then
        return
    end

    local migrated = {}
    local legacyRealmSuffix = GetLegacyRealmSuffix()
    for oldKey, record in pairs(db.players) do
        if type(record) == "table" and type(oldKey) == "string" then
            local firstName, suffix = oldKey:match("^([^%-]+)%-(.+)$")
            local fullName = record.shortName or oldKey
            if firstName and suffix then
                fullName = record.shortName or firstName
                if suffix ~= "UnknownRealm" and suffix ~= legacyRealmSuffix then
                    fullName = fullName .. " " .. suffix
                end
            end

            local normName, displayName = ns.NormalizePlayerName(fullName)
            if normName then
                local existing = migrated[normName]
                if existing then
                    MergePlayerRecord(existing, record)
                else
                    migrated[normName] = record
                end
                local migratedRecord = migrated[normName]
                migratedRecord.name = normName
                migratedRecord.shortName = displayName
            end
        end
    end

    db.players = migrated
    db.schemaVersion = ns.DEFAULTS.schemaVersion
end

function ns.GetClassColorHex(classFile)
    local color = classFile and CLASS_COLORS[classFile]
    if color and color.colorStr then
        return "|c" .. color.colorStr
    end
    if color and color.r and color.g and color.b then
        return string.format("|cff%02x%02x%02x", color.r * 255, color.g * 255, color.b * 255)
    end
    return "|cffffffff"
end

function ns.FormatMoneyText(copper)
    copper = math.floor(tonumber(copper) or 0)
    if copper <= 0 then
        return "0c"
    end
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local rem = copper % 100
    local parts = {}
    if gold > 0 then
        parts[#parts + 1] = gold .. "g"
    end
    if silver > 0 then
        parts[#parts + 1] = silver .. "s"
    end
    if rem > 0 or #parts == 0 then
        parts[#parts + 1] = rem .. "c"
    end
    return table.concat(parts, " ")
end

-- Converts a Blizzard GlobalString (e.g. "|HlootHistory:%d|h[Loot]|h: %s has selected Need for: %s")
-- into a Lua pattern that captures only the string (%s) arguments in positional order.
function ns.BuildRollPattern(globalStr)
    if type(globalStr) ~= "string" or globalStr == "" then
        return nil, nil
    end

    local stringOrder = {}
    local tokens = {}
    local i = 1
    local len = #globalStr

    while i <= len do
        local sStart, sEnd, posStr, spec = globalStr:find("%%(%d*%$?)([sd])", i)
        if not sStart then
            local literal = globalStr:sub(i)
            tokens[#tokens + 1] = literal:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
            break
        end
        if sStart > i then
            local literal = globalStr:sub(i, sStart - 1)
            tokens[#tokens + 1] = literal:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
        end
        if spec == "d" then
            tokens[#tokens + 1] = "%d+"
        else
            local explicitPos = posStr:match("^(%d+)%$$")
            local argIndex = explicitPos and tonumber(explicitPos) or (#stringOrder + 1)
            stringOrder[#stringOrder + 1] = argIndex
            tokens[#tokens + 1] = "\0STR_CAP\0"
        end
        i = sEnd + 1
    end

    -- Use greedy (.+) for the final string capture (usually the item link) and non-greedy (.-) earlier.
    local captureCount = #stringOrder
    local seen = 0
    local patternParts = {}
    for _, part in ipairs(tokens) do
        if part == "\0STR_CAP\0" then
            seen = seen + 1
            if seen == captureCount then
                patternParts[#patternParts + 1] = "(.+)"
            else
                patternParts[#patternParts + 1] = "(.-)"
            end
        else
            patternParts[#patternParts + 1] = part
        end
    end

    -- Determine which capture corresponds to arg 1 (playerName) and arg 2 (itemLink).
    local nameCapIdx, linkCapIdx = 1, 2
    for capIdx, argIdx in ipairs(stringOrder) do
        if argIdx == 1 then
            nameCapIdx = capIdx
        elseif argIdx == 2 then
            linkCapIdx = capIdx
        end
    end

    return "^" .. table.concat(patternParts) .. "$", {
        nameCapIdx = nameCapIdx,
        linkCapIdx = linkCapIdx,
        expectedCaptures = captureCount,
    }
end

local rollMatchers = nil

local function InitRollMatchers()
    rollMatchers = {}
    local specs = {
        { action = "NEED", global = LOOT_ROLL_NEED, fallback = "^(.+)%s+has selected Need for:%s*(.+)$" },
        { action = "GREED", global = LOOT_ROLL_GREED, fallback = "^(.+)%s+has selected Greed for:%s*(.+)$" },
        { action = "PASS", global = LOOT_ROLL_PASSED, fallback = "^(.+)%s+passed on:%s*(.+)$" },
        { action = "DISENCHANT", global = LOOT_ROLL_DISENCHANT, fallback = "^(.+)%s+has selected Disenchant for:%s*(.+)$" },
    }
    for _, entry in ipairs(specs) do
        local pat, meta = ns.BuildRollPattern(entry.global)
        rollMatchers[#rollMatchers + 1] = {
            action = entry.action,
            pattern = pat,
            meta = meta,
            fallback = entry.fallback,
        }
    end
end

function ns.ParseLootRollMessage(text)
    if type(text) ~= "string" or text == "" then
        return nil
    end
    if not rollMatchers then
        InitRollMatchers()
    end

    local fallbackText = text:gsub("^%s*|c%x%x%x%x%x%x%x%x", "")
    fallbackText = fallbackText:gsub("^%s*|HlootHistory:[^|]+|h%[.-%]|h:%s*", "")
    fallbackText = fallbackText:gsub("|r%s*$", "")
    for _, matcher in ipairs(rollMatchers) do
        local playerName, itemLink
        if matcher.pattern and matcher.meta and matcher.meta.expectedCaptures >= 2 then
            local c1, c2, c3 = text:match(matcher.pattern)
            if c1 and c2 then
                local caps = { c1, c2, c3 }
                playerName = caps[matcher.meta.nameCapIdx]
                itemLink = caps[matcher.meta.linkCapIdx]
            end
        end
        if (not playerName or not itemLink) and matcher.fallback then
            playerName, itemLink = fallbackText:match(matcher.fallback)
        end
        if playerName and itemLink then
            return matcher.action, playerName, itemLink
        end
    end

    return nil
end

local lootReceivedMatchers = nil

local function InitLootReceivedMatchers()
    lootReceivedMatchers = {}
    local specs = {
        { global = LOOT_ROLL_WON, fallback = "^(.+)%s+won:%s*(.+)$" },
        { global = LOOT_ITEM, fallback = "^(.+)%s+receives loot:%s*(.+)%.$" },
        { global = LOOT_ITEM_PUSHED, fallback = "^(.+)%s+receives item:%s*(.+)%.$" },
        { global = LOOT_ITEM_SELF, fallback = "^You receive loot:%s*(.+)%.$", self = true },
        { global = LOOT_ITEM_PUSHED_SELF, fallback = "^You receive item:%s*(.+)%.$", self = true },
    }

    for _, entry in ipairs(specs) do
        local pattern, meta = ns.BuildRollPattern(entry.global)
        lootReceivedMatchers[#lootReceivedMatchers + 1] = {
            pattern = pattern,
            meta = meta,
            fallback = entry.fallback,
            self = entry.self,
        }
    end
end

function ns.ParseLootReceivedMessage(text)
    if type(text) ~= "string" or text == "" then
        return nil
    end
    if not lootReceivedMatchers then
        InitLootReceivedMatchers()
    end

    local fallbackText = text:gsub("^%s*|c%x%x%x%x%x%x%x%x", "")
    fallbackText = fallbackText:gsub("^%s*|HlootHistory:[^|]+|h%[.-%]|h:%s*", "")
    fallbackText = fallbackText:gsub("|r%s*$", "")
    for _, matcher in ipairs(lootReceivedMatchers) do
        local playerName, itemLink
        if matcher.pattern and matcher.meta then
            local captures = { text:match(matcher.pattern) }
            if matcher.meta.expectedCaptures == 1 then
                itemLink = captures[1]
            elseif matcher.meta.expectedCaptures >= 2 then
                playerName = captures[matcher.meta.nameCapIdx]
                itemLink = captures[matcher.meta.linkCapIdx]
            end
        end
        if (not itemLink or (not matcher.self and not playerName)) and matcher.fallback then
            if matcher.self then
                itemLink = fallbackText:match(matcher.fallback)
            else
                playerName, itemLink = fallbackText:match(matcher.fallback)
            end
        end
        if itemLink and (matcher.self or playerName) then
            return playerName, itemLink, matcher.self or false
        end
    end

    return nil
end

function ns.GetAuctionPrice(itemLink, itemID)
    local bestPrice = 0
    local bestSource = nil

    if Auctionator and Auctionator.API and Auctionator.API.v1 then
        local api = Auctionator.API.v1
        local price
        if itemLink and type(api.GetAuctionPriceByItemLink) == "function" then
            local ok, res = pcall(api.GetAuctionPriceByItemLink, "LootTracker", itemLink)
            if ok and type(res) == "number" and res > 0 then
                price = res
            end
        end
        if (not price or price <= 0) and itemID and type(api.GetAuctionPriceByItemID) == "function" then
            local ok, res = pcall(api.GetAuctionPriceByItemID, "LootTracker", itemID)
            if ok and type(res) == "number" and res > 0 then
                price = res
            end
        end
        if price and price > bestPrice then
            bestPrice = price
            bestSource = "Auctionator"
        end
    end

    if TSM_API and type(TSM_API.GetCustomPriceValue) == "function" then
        local itemString = itemID and ("i:" .. tostring(itemID)) or nil
        if itemLink and type(TSM_API.ToItemString) == "function" then
            local okConv, converted = pcall(TSM_API.ToItemString, itemLink)
            if okConv and type(converted) == "string" and converted ~= "" then
                itemString = converted
            end
        end
        if itemString then
            local ok, res = pcall(TSM_API.GetCustomPriceValue, "dbmarket", itemString)
            if ok and type(res) == "number" and res > bestPrice then
                bestPrice = res
                bestSource = "TSM"
            end
        end
    end

    return bestPrice, bestSource
end

function ns.ExtractPrimaryStats(itemLink)
    local result = { STR = 0, AGI = 0, INT = 0, STA = 0, SPI = 0 }
    if not itemLink or not (C_Item and C_Item.GetItemStats) and not GetItemStats then
        return result
    end
    local fn = (C_Item and C_Item.GetItemStats) or GetItemStats
    local raw = fn(itemLink)
    if type(raw) ~= "table" then
        return result
    end
    for shortKey, modKey in pairs(ns.STAT_KEYS) do
        local val = raw[modKey]
        if type(val) == "number" then
            result[shortKey] = val
        end
    end
    return result
end

-- Determines which primary stats make sense for a player based on spec/role or class defaults.
function ns.GetRelevantStatsForPlayer(classFile, inspectData)
    local roleHint = inspectData and inspectData.roleHint or nil
    local specName = inspectData and inspectData.specName or nil

    if classFile == "SHAMAN" then
        if specName and specName:lower():find("enhancement") then
            return { "STR", "AGI", "INT" }, "Enhancement"
        elseif roleHint == "HEALER" or roleHint == "CASTER" then
            return { "INT", "SPI" }, specName or roleHint
        end
        return { "STR", "AGI", "INT" }, specName or "Shaman"
    elseif classFile == "PALADIN" then
        if roleHint == "HEALER" then
            return { "INT", "SPI" }, specName or "Holy"
        end
        return { "STR", "AGI", "INT" }, specName or "Paladin"
    elseif classFile == "DRUID" then
        if roleHint == "HEALER" or roleHint == "CASTER" then
            return { "INT", "SPI" }, specName or roleHint
        end
        return { "STR", "AGI" }, specName or "Feral"
    elseif classFile == "WARRIOR" then
        return { "STR", "AGI" }, specName or "Warrior"
    elseif classFile == "HUNTER" then
        return { "AGI", "INT" }, specName or "Hunter"
    elseif classFile == "ROGUE" then
        return { "AGI", "STR" }, specName or "Rogue"
    end

    return { "INT", "SPI" }, specName or classFile
end

-- Compares rolled item primary stats against the player's currently equipped item(s) in matching slots.
function ns.ComparePrimaryStatsWithEquipped(classFile, itemInfo, inspectData)
    if not inspectData or not inspectData.equippedLinks then
        return false, {}, "Could not inspect player (out of range or throttled)."
    end

    local slots = ns.EQUIP_LOC_SLOTS[itemInfo.equipLoc]
    if not slots or #slots == 0 then
        return false, {}, nil
    end

    local rolledStats = ns.ExtractPrimaryStats(itemInfo.itemLink)
    local relevantKeys, specLabel = ns.GetRelevantStatsForPlayer(classFile, inspectData)

    -- Find the equipped link in the matching slot(s) (take lowest-stat slot for dual slots).
    local bestComparisons = nil
    local comparedLink = nil
    local anyEquipped = false

    for _, slotID in ipairs(slots) do
        local eqLink = inspectData.equippedLinks[slotID]
        if eqLink then
            anyEquipped = true
            local eqStats = ns.ExtractPrimaryStats(eqLink)
            local gains = {}
            for _, statKey in ipairs(relevantKeys) do
                local diff = (rolledStats[statKey] or 0) - (eqStats[statKey] or 0)
                if diff > 0 then
                    gains[#gains + 1] = string.format("+%d %s", diff, ns.STAT_LABELS[statKey])
                end
            end
            if not bestComparisons or #gains > #bestComparisons then
                bestComparisons = gains
                comparedLink = eqLink
            end
        end
    end

    if not anyEquipped then
        -- Empty slot! Any relevant primary stat > 0 counts as an upgrade.
        local gains = {}
        for _, statKey in ipairs(relevantKeys) do
            if (rolledStats[statKey] or 0) > 0 then
                gains[#gains + 1] = string.format("+%d %s (empty slot)", rolledStats[statKey], ns.STAT_LABELS[statKey])
            end
        end
        return (#gains > 0), gains, string.format("Spec: %s", specLabel)
    end

    local isUpgrade = bestComparisons and (#bestComparisons > 0) or false
    local contextNote = string.format("Spec: %s vs %s", specLabel, tostring(comparedLink))
    return isUpgrade, bestComparisons or {}, contextNote
end

function ns.IsItemAlreadyEquipped(itemInfo, inspectData)
    if not inspectData or not inspectData.equippedIDs or not itemInfo.itemID then
        return false, 0
    end

    local equippedCount = 0
    for _, eqID in pairs(inspectData.equippedIDs) do
        if eqID == itemInfo.itemID then
            equippedCount = equippedCount + 1
        end
    end

    if equippedCount == 0 then
        return false, 0
    end

    if ns.DUAL_EQUIP_LOCS[itemInfo.equipLoc] then
        if itemInfo.isUnique or equippedCount >= 2 then
            return true, equippedCount
        end
        return false, equippedCount
    end

    return true, equippedCount
end

function ns.EvaluateNeedRoll(playerInfo, itemInfo, inspectData, db, streakCount)
    local result = {
        hardMismatch = false,
        softWarning = false,
        reasons = {},
        warnings = {},
        alreadyEquipped = false,
        streakCount = streakCount or 0,
        streakTriggered = false,
        valueTriggered = false,
        vendorPrice = itemInfo.sellPrice or 0,
        ahPrice = 0,
        ahSource = nil,
    }

    local classFile = playerInfo.classFile
    local level = playerInfo.level or 60
    local rules = classFile and ns.CLASS_RULES[classFile] or nil

    -- 1. Check if already equipped.
    local alreadyEq = ns.IsItemAlreadyEquipped(itemInfo, inspectData)
    if alreadyEq then
        result.hardMismatch = true
        result.alreadyEquipped = true
        result.reasons[#result.reasons + 1] = "Already has this item equipped"
    end

    -- 2. Check class usability & armor-tier appropriateness.
    if rules and itemInfo.equipLoc and itemInfo.equipLoc ~= "" then
        local equipLoc = itemInfo.equipLoc
        local classID = itemInfo.classID
        local subID = itemInfo.subclassID

        if equipLoc == "INVTYPE_HOLDABLE" then
            if not rules.canUseHoldable then
                result.hardMismatch = true
                result.reasons[#result.reasons + 1] = string.format("%s does not use Off-Hand Frills", playerInfo.className or classFile)
            end
        elseif classID == ns.ITEM_CLASS.ARMOR then
            if subID == ns.ARMOR_SUB.SHIELD then
                if not rules.canUseShield then
                    result.hardMismatch = true
                    result.reasons[#result.reasons + 1] = string.format("%s cannot use Shields", playerInfo.className or classFile)
                end
            elseif subID == ns.ARMOR_SUB.LIBRAM or subID == ns.ARMOR_SUB.IDOL or subID == ns.ARMOR_SUB.TOTEM then
                if rules.relic ~= subID then
                    local relicName = ns.ARMOR_NAMES[subID] or "Relic"
                    result.hardMismatch = true
                    result.reasons[#result.reasons + 1] = string.format("%s cannot use %ss", playerInfo.className or classFile, relicName)
                end
            elseif not ns.UNIVERSAL_EQUIP_LOCS[equipLoc] and subID >= ns.ARMOR_SUB.CLOTH and subID <= ns.ARMOR_SUB.PLATE then
                local primaryArmor = rules.primaryArmor(level)
                local armorName = ns.ARMOR_NAMES[subID] or "Armor"
                local primaryName = ns.ARMOR_NAMES[primaryArmor] or "Primary"

                if subID > rules.maxArmor then
                    result.hardMismatch = true
                    result.reasons[#result.reasons + 1] = string.format("%s cannot wear %s", playerInfo.className or classFile, armorName)
                elseif subID > primaryArmor then
                    -- E.g., Warrior/Paladin < 40 needing Plate, or Hunter/Shaman < 40 needing Mail.
                    local minLvl = itemInfo.itemMinLevel or 0
                    if minLvl >= 40 and level >= 37 then
                        result.softWarning = true
                        result.warnings[#result.warnings + 1] = string.format("Level %d %s needed %s (usable at 40)", level, playerInfo.className or classFile, armorName)
                    else
                        result.hardMismatch = true
                        result.reasons[#result.reasons + 1] = string.format("Level %d %s cannot wear %s yet", level, playerInfo.className or classFile, armorName)
                    end
                elseif subID < primaryArmor then
                    -- Lower-tier armor than class/level primary (e.g., 40+ Warrior/Paladin on Cloth/Leather/Mail, 40+ Shaman/Hunter on Leather).
                    local roleHint = inspectData and inspectData.roleHint or nil
                    local softAllowed = rules.allowLowerTierSoftCheck(subID, level, roleHint)

                    if softAllowed then
                        local isUpgrade, gains, contextNote = ns.ComparePrimaryStatsWithEquipped(classFile, itemInfo, inspectData)
                        if isUpgrade then
                            result.softWarning = true
                            result.warnings[#result.warnings + 1] = string.format(
                                "Lower armor (%s instead of %s), but higher primary stats: %s (%s)",
                                armorName, primaryName, table.concat(gains, ", "), contextNote
                            )
                        elseif not inspectData then
                            result.hardMismatch = true
                            result.reasons[#result.reasons + 1] = string.format(
                                "Level %d %s normally wears %s, needed %s (%s)",
                                level, playerInfo.className or classFile, primaryName, armorName, contextNote or "inspect unavailable"
                            )
                        else
                            result.hardMismatch = true
                            result.reasons[#result.reasons + 1] = string.format(
                                "Level %d %s normally wears %s, needed %s with no primary stat upgrade (%s)",
                                level, playerInfo.className or classFile, primaryName, armorName, contextNote or ""
                            )
                        end
                    else
                        result.hardMismatch = true
                        result.reasons[#result.reasons + 1] = string.format(
                            "Level %d %s wears %s, not %s",
                            level, playerInfo.className or classFile, primaryName, armorName
                        )
                    end
                end
            end
        elseif classID == ns.ITEM_CLASS.WEAPON then
            if not rules.weapons[subID] then
                local weaponName = ns.WEAPON_NAMES[subID] or "this weapon type"
                result.hardMismatch = true
                result.reasons[#result.reasons + 1] = string.format("%s cannot use %s", playerInfo.className or classFile, weaponName)
            end
        end
    end

    -- 3. Check BoE / Vendor / AH value threshold.
    local thresholdCopper = (db.valueThresholdSilver or 100) * 100
    if thresholdCopper > 0 and (not db.onlyBoEForValue or itemInfo.isBoE) then
        local ahPrice, ahSource = ns.GetAuctionPrice(itemInfo.itemLink, itemInfo.itemID)
        result.ahPrice = ahPrice or 0
        result.ahSource = ahSource
        local maxVal = math.max(result.vendorPrice, result.ahPrice)

        if maxVal >= thresholdCopper then
            result.softWarning = true
            result.valueTriggered = true
            local valParts = {}
            if result.vendorPrice > 0 then
                valParts[#valParts + 1] = "Vendor: " .. ns.FormatMoneyText(result.vendorPrice)
            end
            if result.ahPrice > 0 and result.ahSource then
                valParts[#valParts + 1] = result.ahSource .. ": " .. ns.FormatMoneyText(result.ahPrice)
            end
            local tag = itemInfo.isBoE and "High-value BoE" or "High-value item"
            result.warnings[#result.warnings + 1] = string.format(
                "%s >= %s (%s)",
                tag,
                ns.FormatMoneyText(thresholdCopper),
                table.concat(valParts, ", ")
            )
        end
    end

    -- 4. Check consecutive Need streak.
    local streakLimit = db.streakThreshold or 2
    if streakLimit > 0 and result.streakCount >= streakLimit then
        result.softWarning = true
        result.streakTriggered = true
        result.warnings[#result.warnings + 1] = string.format(
            "Needed on %d items in a row",
            result.streakCount
        )
    end

    return result
end

function ns.FormatTimestamp(ts)
    if not ts or ts <= 0 then
        return "Unknown date"
    end
    if date then
        return date("%Y-%m-%d %H:%M", ts)
    end
    return tostring(ts)
end

function ns.FormatDateOnly(ts)
    if not ts or ts <= 0 then
        return ""
    end
    if date then
        return date("%Y-%m-%d", ts)
    end
    return ""
end

function ns.FormatOffenderComment(rec)
    if not rec then
        return ""
    end
    local total = rec.mismatchCount or 0
    local unusable = rec.unusableCount or 0
    local dup = rec.duplicateCount or 0
    local excessive = rec.excessiveCount or 0

    if unusable == 0 and dup == 0 and excessive == 0 and total > 0 then
        unusable = total
    end

    local parts = {}
    if unusable > 0 then
        parts[#parts + 1] = string.format(
            "needed on %d %s not usable by class",
            unusable,
            unusable == 1 and "item" or "items"
        )
    end
    if dup > 0 then
        parts[#parts + 1] = string.format("needed on %d already equipped", dup)
    end
    if excessive > 0 then
        parts[#parts + 1] = string.format(
            "%d excessive Need %s",
            excessive,
            excessive == 1 and "streak" or "streaks"
        )
    end

    if #parts == 0 then
        if rec.note and rec.note ~= "" then
            return rec.note
        end
        return string.format("flagged %d time(s)", total)
    end
    return table.concat(parts, ", ")
end

function ns.GetPlayerGrievanceSummary(rec)
    if not rec then
        return "Flagged offender"
    end
    if rec.note and rec.note ~= "" then
        return rec.note
    end
    if rec.history and rec.history[#rec.history] and rec.history[#rec.history].reason then
        return rec.history[#rec.history].reason
    end
    return ns.FormatOffenderComment(rec)
end

-- Matches player name, class, note, dungeon name, or formatted date (e.g. "2026-12" or "12-02").
function ns.MatchesOffenderFilter(rec, query, filterMode)
    if not rec then
        return false
    end
    local hasNeedHistory = rec.needHistory and #rec.needHistory > 0
    local hasRecord = ((rec.mismatchCount or 0) > 0) or rec.avoided or (rec.note and rec.note ~= "") or hasNeedHistory
    if not hasRecord then
        return false
    end

    if filterMode == "AVOIDED" and not rec.avoided then
        return false
    elseif filterMode == "BYPASS" and not rec.bypassAlerts then
        return false
    elseif filterMode == "PROBATION" and not rec.nonOffender then
        return false
    elseif filterMode == "FLAGGED" and ((rec.mismatchCount or 0) <= 0 or rec.nonOffender) then
        return false
    end

    if not query or query == "" then
        return true
    end
    local q = query:lower():match("^%s*(.-)%s*$")
    if q == "" then
        return true
    end

    local fields = {
        rec.name,
        rec.shortName,
        rec.className,
        rec.note,
        ns.FormatTimestamp(rec.lastSeen),
    }
    for _, f in ipairs(fields) do
        if type(f) == "string" and f:lower():find(q, 1, true) then
            return true
        end
    end

    if rec.history then
        for _, entry in ipairs(rec.history) do
            if entry.dungeon and entry.dungeon:lower():find(q, 1, true) then
                return true
            end
            if entry.reason and entry.reason:lower():find(q, 1, true) then
                return true
            end
            if entry.timestamp and ns.FormatTimestamp(entry.timestamp):lower():find(q, 1, true) then
                return true
            end
        end
    end
    if rec.needHistory then
        for _, entry in ipairs(rec.needHistory) do
            if entry.itemLink and entry.itemLink:lower():find(q, 1, true) then
                return true
            end
            if entry.dungeon and entry.dungeon:lower():find(q, 1, true) then
                return true
            end
            if entry.timestamp and ns.FormatTimestamp(entry.timestamp):lower():find(q, 1, true) then
                return true
            end
        end
    end

    return false
end

-- Estimates serialized SavedVariables size in bytes without touching filesystem APIs.
function ns.EstimateTableSizeBytes(val, depth)
    depth = depth or 0
    if depth > 12 then
        return 16
    end
    local t = type(val)
    if t == "string" then
        return #val + 4
    elseif t == "number" then
        return 12
    elseif t == "boolean" then
        return 6
    elseif t ~= "table" then
        return 4
    end

    local total = 16
    for k, v in pairs(val) do
        total = total + ns.EstimateTableSizeBytes(k, depth + 1) + ns.EstimateTableSizeBytes(v, depth + 1) + 4
    end
    return total
end

local function IsOlderThanRetention(rec, now, maxAgeSec)
    local lastOffenseAt = rec.lastOffenseAt or rec.lastSeen or 0
    return maxAgeSec > 0 and lastOffenseAt > 0 and (now - lastOffenseAt) >= maxAgeSec
end

-- Only removes records beyond the retention age, preserving probation and clean-run entries.
function ns.RunAgeBasedCleanup(db, now)
    if not db or type(db.players) ~= "table" then
        return 0
    end
    now = now or time()
    local maxAgeSec = (tonumber(db.autoCleanupDays) or 90) * 86400
    local removed = 0

    for normName, rec in pairs(db.players) do
        if IsOlderThanRetention(rec, now, maxAgeSec) then
            db.players[normName] = nil
            removed = removed + 1
        end
    end

    return removed
end

-- Runs cleanup at most once every 24h (unless force == true), removing:
-- 1) Players marked cleanRunCleanup == true ("would group again")
-- 2) Players flagged nonOffender == true with no offense in >= probationDays (21 days)
-- 3) Players whose last offense/seen timestamp is older than autoCleanupDays (default 90 days)
function ns.RunAutoCleanup(db, now, force)
    if not db or type(db.players) ~= "table" then
        return 0, false
    end
    now = now or time()
    if not force then
        if not db.autoCleanupEnabled then
            return 0, false
        end
        if (now - (db.lastAutoCleanupAt or 0)) < 86400 then
            return 0, false
        end
    end

    local maxAgeSec = (tonumber(db.autoCleanupDays) or 90) * 86400
    local probationSec = (tonumber(db.probationDays) or 21) * 86400
    local removed = 0

    for normName, rec in pairs(db.players) do
        local lastOffenseAt = rec.lastOffenseAt or rec.lastSeen or 0
        local shouldRemove = false

        if rec.cleanRunCleanup then
            shouldRemove = true
        elseif rec.nonOffender and lastOffenseAt > 0 and (now - lastOffenseAt) >= probationSec then
            shouldRemove = true
        elseif IsOlderThanRetention(rec, now, maxAgeSec) then
            shouldRemove = true
        end

        if shouldRemove then
            db.players[normName] = nil
            removed = removed + 1
        end
    end

    db.lastAutoCleanupAt = now
    return removed, true
end
