local addonName, ns = ...

local db
local sessionStreaks = {}
local seenOffendersInSession = {}
local pendingItemQueries = {}
local lastGroupRoster = {}
local wasInGroup = false
local groupRefreshPending = false
local groupRefreshRetries = 0
local wasInTrackedInstance = false
local warmTicker = nil
local frame = CreateFrame("Frame")
local NEED_HISTORY_LIMIT = 100

local currentRun = {
    active = false,
    dungeon = "Dungeon",
    hadBossKill = false,
    reviewShown = false,
    participants = {},
    rolls = {},
    receivedItems = {},
}
local lastFinishedRun = nil

local function MergeDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if type(v) == "table" then
            if type(target[k]) ~= "table" then
                target[k] = {}
            end
            MergeDefaults(target[k], v)
        elseif target[k] == nil then
            target[k] = v
        end
    end
end

local function IsTrackedInstance()
    if not IsInInstance then
        return false
    end
    local inInstance, instanceType = IsInInstance()
    if not inInstance then
        return false
    end
    if instanceType == "party" then
        return true
    end
    if db and db.trackInRaids and instanceType == "raid" then
        return true
    end
    return false
end

local function GetCurrentDungeonName()
    if GetInstanceInfo then
        local name = GetInstanceInfo()
        if name and name ~= "" then
            return name
        end
    end
    return "Dungeon"
end

local function GetGroupUnits()
    local units = {}
    if IsInRaid and IsInRaid() then
        local n = GetNumGroupMembers and GetNumGroupMembers() or 0
        for i = 1, n do
            units[#units + 1] = "raid" .. i
        end
    elseif IsInGroup and IsInGroup() then
        local memberCount = GetNumGroupMembers and GetNumGroupMembers() or nil
        if memberCount and memberCount > 0 then
            for i = 1, math.min(memberCount - 1, 4) do
                units[#units + 1] = "party" .. i
            end
        else
            for i = 1, 4 do
                local u = "party" .. i
                if UnitExists(u) then
                    units[#units + 1] = u
                end
            end
        end
    end
    return units
end

local function FindGroupUnit(rawPlayerName, eventGUID)
    local targetNorm, targetShort = ns.NormalizePlayerName(rawPlayerName)
    if not targetNorm then
        return nil
    end
    local units = GetGroupUnits()

    for _, unit in ipairs(units) do
        if UnitExists(unit) then
            if eventGUID and ns.IsAccessible(eventGUID) then
                local uGUID = UnitGUID(unit)
                if ns.IsAccessible(uGUID) and uGUID == eventGUID then
                    return unit
                end
            end
            local uName, uSurname = UnitName(unit)
            if uName then
                local uNorm, uShort = ns.NormalizePlayerName(uName, uSurname)
                local targetFirst = targetShort and targetShort:match("^([^%s]+)")
                local unitFirst = uShort and uShort:match("^([^%s]+)")
                if uNorm == targetNorm or (targetFirst and targetFirst == unitFirst and not rawPlayerName:find("%s")) then
                    return unit
                end
            end
        end
    end

    return nil
end

local function GetOrCreatePlayerRecord(normName, shortName, classFile, className)
    local rec = db.players[normName]
    if not rec then
        rec = {
            name = normName,
            shortName = shortName or normName,
            classFile = classFile,
            className = className,
            mismatchCount = 0,
            unusableCount = 0,
            duplicateCount = 0,
            excessiveCount = 0,
            lastSeen = time(),
            lastOffenseAt = 0,
            avoided = false,
            bypassAlerts = false,
            nonOffender = false,
            cleanRunCleanup = false,
            note = "",
            history = {},
            needHistory = {},
        }
        db.players[normName] = rec
    else
        rec.shortName = shortName or rec.shortName
        rec.classFile = classFile or rec.classFile
        rec.className = className or rec.className
        rec.lastSeen = time()
    end
    return rec
end

-- Compare stable item IDs because links can differ for otherwise identical loot.
local function HasReceivedItemThisRun(normName, itemLink)
    if not currentRun.active or not normName or type(itemLink) ~= "string" then
        return false
    end
    local itemID = itemLink:match("item:(%d+)")
    return itemID ~= nil
        and currentRun.receivedItems
        and currentRun.receivedItems[normName]
        and currentRun.receivedItems[normName][itemID] == true
end

local function RecordReceivedItem(rawPlayerName, itemLink, isSelf)
    if not currentRun.active or type(itemLink) ~= "string" then
        return
    end
    local itemID = itemLink:match("item:(%d+)")
    if not itemID then
        return
    end

    if isSelf then
        local playerName, playerSurname = UnitName("player")
        rawPlayerName = playerName
        local normName = ns.NormalizePlayerName(rawPlayerName, playerSurname)
        if normName then
            currentRun.receivedItems = currentRun.receivedItems or {}
            currentRun.receivedItems[normName] = currentRun.receivedItems[normName] or {}
            currentRun.receivedItems[normName][itemID] = true
        end
        return
    end

    local normName = ns.NormalizePlayerName(rawPlayerName)
    if normName then
        currentRun.receivedItems = currentRun.receivedItems or {}
        currentRun.receivedItems[normName] = currentRun.receivedItems[normName] or {}
        currentRun.receivedItems[normName][itemID] = true
    end
end

local function GetCachedItemLink(itemLink)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if getInfo and type(itemLink) == "string" then
        local itemName, fullLink = getInfo(itemLink)
        if itemName and type(fullLink) == "string" then
            return fullLink
        end
    end
    return itemLink
end

local function RecordNeedRoll(normName, shortName, classFile, className, itemLink)
    itemLink = GetCachedItemLink(itemLink)
    if HasReceivedItemThisRun(normName, itemLink) and db.showChatAlerts then
        ns.UI.PrintSoftWarning(
            shortName or normName,
            className or "Unknown",
            itemLink,
            "This player already received this item earlier in this run"
        )
    end

    local rec = GetOrCreatePlayerRecord(normName, shortName, classFile, className)
    rec.needHistory = rec.needHistory or {}
    local historyEntry = {
        itemLink = itemLink,
        dungeon = GetCurrentDungeonName(),
        timestamp = time(),
    }
    rec.needHistory[#rec.needHistory + 1] = historyEntry
    while #rec.needHistory > NEED_HISTORY_LIMIT do
        table.remove(rec.needHistory, 1)
    end
    local runRoll
    if currentRun.active then
        currentRun.rolls = currentRun.rolls or {}
        runRoll = {
            normName = normName,
            playerName = shortName or normName,
            classFile = classFile,
            itemLink = itemLink,
            dungeon = currentRun.dungeon,
            timestamp = time(),
        }
        currentRun.rolls[#currentRun.rolls + 1] = runRoll
        ns.UI.SetCurrentRunRolls(currentRun)
    end
    ns.UI.RefreshManagerIfOpen(db)
    return historyEntry, runRoll
end

local function RecordOwnNeedRoll(itemLink)
    local playerName, playerSurname = UnitName("player")
    local normName, shortName = ns.NormalizePlayerName(playerName, playerSurname)
    if not normName then
        return
    end
    local className, classFile = UnitClass("player")
    RecordNeedRoll(normName, shortName, classFile, className or classFile or "Unknown", itemLink)
end

local function RecordOffense(normName, shortName, classFile, className, itemLink, reasonText, kind)
    local now = time()
    local dungeon = GetCurrentDungeonName()
    local rec = GetOrCreatePlayerRecord(normName, shortName, classFile, className)
    rec.mismatchCount = (rec.mismatchCount or 0) + 1
    if kind == "duplicate" then
        rec.duplicateCount = (rec.duplicateCount or 0) + 1
    elseif kind == "excessive" then
        rec.excessiveCount = (rec.excessiveCount or 0) + 1
    else
        rec.unusableCount = (rec.unusableCount or 0) + 1
    end

    rec.lastSeen = now
    rec.lastOffenseAt = now
    -- New offense clears prior clean-run or 3-week probation flags.
    rec.nonOffender = false
    rec.cleanRunCleanup = false

    rec.history = rec.history or {}
    rec.history[#rec.history + 1] = {
        itemLink = itemLink,
        reason = reasonText,
        dungeon = dungeon,
        kind = kind or "unusable",
        timestamp = now,
    }
    while #rec.history > 25 do
        table.remove(rec.history, 1)
    end

    if currentRun.active then
        local p = currentRun.participants[normName]
        if not p then
            p = {
                normName = normName,
                shortName = shortName or normName,
                classFile = classFile,
                className = className,
                offensesThisRun = 0,
            }
            currentRun.participants[normName] = p
        end
        p.offensesThisRun = (p.offensesThisRun or 0) + 1
    end

    return rec.mismatchCount
end

local function BuildItemInfo(itemLink)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local getInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not getInfo or not getInstant then
        return nil, false
    end

    local itemID, _, _, equipLoc, icon, classID, subclassID = getInstant(itemLink)
    if not itemID then
        return nil, false
    end

    local name, fullLink, rarity, itemLevel, itemMinLevel, itemType, itemSubType,
          _, infoEquipLoc, infoTexture, sellPrice, infoClassID, infoSubID, bindType = getInfo(itemLink)
    if not name then
        return { itemID = itemID }, true
    end

    local isUnique = false
    if C_Item and C_Item.GetItemUniquenessByID then
        local u = C_Item.GetItemUniquenessByID(itemID)
        isUnique = u and true or false
    end

    return {
        itemID = itemID,
        name = name,
        itemLink = fullLink or itemLink,
        rarity = rarity,
        itemLevel = itemLevel,
        itemMinLevel = itemMinLevel or 0,
        itemType = itemType,
        itemSubType = itemSubType,
        equipLoc = infoEquipLoc or equipLoc,
        icon = infoTexture or icon,
        sellPrice = sellPrice or 0,
        classID = infoClassID or classID,
        subclassID = infoSubID or subclassID,
        bindType = bindType,
        isBoE = (bindType == ns.BIND_ON_EQUIP),
        isUnique = isUnique,
    }, false
end

local function UpdateNeedRollItemLink(playerInfo, itemLink)
    if type(itemLink) ~= "string" then
        return
    end
    if playerInfo.needHistoryEntry then
        playerInfo.needHistoryEntry.itemLink = itemLink
    end
    if playerInfo.runRoll then
        playerInfo.runRoll.itemLink = itemLink
        ns.UI.SetCurrentRunRolls(currentRun)
        ns.UI.RefreshManagerIfOpen(db)
    end
end

local function ProcessEvaluatedNeed(playerInfo, itemInfo, inspectData, streakCount)
    UpdateNeedRollItemLink(playerInfo, itemInfo.itemLink)
    local eval = ns.EvaluateNeedRoll(playerInfo, itemInfo, inspectData, db, streakCount)
    local rec = db.players[playerInfo.normName]
    local isBypassed = rec and rec.bypassAlerts

    if eval.hardMismatch then
        local reasonsText = table.concat(eval.reasons, "; ")
        local kind = eval.alreadyEquipped and "duplicate" or "unusable"
        local totalCount = RecordOffense(
            playerInfo.normName,
            playerInfo.shortName,
            playerInfo.classFile,
            playerInfo.className,
            itemInfo.itemLink,
            reasonsText,
            kind
        )

        if not isBypassed then
            if db.showChatAlerts then
                ns.UI.PrintHardAlert(
                    playerInfo.shortName,
                    playerInfo.className,
                    itemInfo.itemLink,
                    reasonsText,
                    totalCount
                )
            end

            local headline = eval.alreadyEquipped
                and "Heads up: this player needed on an item they already have equipped."
                or "Heads up: this player needed on loot not specifically usable for their class."

            ns.UI.ShowAlertPopup(db, {
                title = eval.alreadyEquipped and "|cffff4444Duplicate Need Alert|r" or "|cffffd700LootTracker Alert|r",
                headline = headline,
                playerName = playerInfo.normName,
                shortName = playerInfo.shortName,
                classFile = playerInfo.classFile,
                className = playerInfo.className,
                itemLink = itemInfo.itemLink,
                safeHyperlink = itemInfo.itemLink,
                itemIcon = itemInfo.icon,
                reasonText = reasonsText,
                totalCount = totalCount,
            })
        else
            ns.UI.RefreshOffendersList(db)
        end
    elseif eval.streakTriggered then
        RecordOffense(
            playerInfo.normName,
            playerInfo.shortName,
            playerInfo.classFile,
            playerInfo.className,
            itemInfo.itemLink,
            string.format("Needed on %d items in a row", eval.streakCount),
            "excessive"
        )
        ns.UI.RefreshOffendersList(db)
    end

    if eval.softWarning and #eval.warnings > 0 and db.showChatAlerts and not isBypassed then
        ns.UI.PrintSoftWarning(
            playerInfo.shortName,
            playerInfo.className,
            itemInfo.itemLink,
            table.concat(eval.warnings, " | ")
        )
    end
end

local function HandleNeedRoll(unit, rawPlayerName, itemLink)
    local uName, uSurname = UnitName(unit)
    local normName, shortName = ns.NormalizePlayerName(uName, uSurname)
    if not normName then
        normName, shortName = ns.NormalizePlayerName(rawPlayerName)
    end
    if not normName then
        return
    end
    local className, classFile = UnitClass(unit)
    local level = UnitLevel(unit) or 60

    local needHistoryEntry, runRoll = RecordNeedRoll(
        normName,
        shortName,
        classFile,
        className or classFile or "Unknown",
        itemLink
    )
    sessionStreaks[normName] = (sessionStreaks[normName] or 0) + 1
    local streakCount = sessionStreaks[normName]

    local playerInfo = {
        unit = unit,
        guid = UnitGUID(unit),
        normName = normName,
        shortName = shortName,
        classFile = classFile,
        className = className or classFile or "Unknown",
        level = level,
        needHistoryEntry = needHistoryEntry,
        runRoll = runRoll,
    }

    local itemInfo, needsCache = BuildItemInfo(itemLink)
    if needsCache and itemInfo and itemInfo.itemID then
        local id = itemInfo.itemID
        pendingItemQueries[id] = pendingItemQueries[id] or {}
        pendingItemQueries[id][#pendingItemQueries[id] + 1] = {
            playerInfo = playerInfo,
            itemLink = itemLink,
            streakCount = streakCount,
        }
        return
    end
    if not itemInfo then
        return
    end

    ns.Inspect.Request(unit, function(inspectData)
        ProcessEvaluatedNeed(playerInfo, itemInfo, inspectData, streakCount)
    end)
end

local function MaybeShowEndOfRunReview(forceShow)
    if not db or not db.enabled then
        return
    end
    if currentRun.reviewShown and not forceShow then
        return
    end

    local reviewList = {}
    for _, p in pairs(currentRun.participants) do
        local rec = db.players[p.normName]
        local hasPrior = rec and (((rec.mismatchCount or 0) > 0) or rec.avoided)
        if (p.offensesThisRun or 0) > 0 or hasPrior then
            reviewList[#reviewList + 1] = {
                normName = p.normName,
                shortName = p.shortName,
                classFile = p.classFile,
                className = p.className,
                offensesThisRun = p.offensesThisRun or 0,
            }
        end
    end

    if #reviewList > 0 then
        table.sort(reviewList, function(a, b)
            return (a.offensesThisRun or 0) > (b.offensesThisRun or 0)
        end)
        currentRun.reviewShown = true
        lastFinishedRun = {
            dungeon = currentRun.dungeon,
            participants = reviewList,
        }
        ns.UI.OpenEndOfRunWindow(db, lastFinishedRun)
    end
end

local function SnapshotGroupAndCheckLeaves()
    local inGroupNow = IsInGroup and IsInGroup() or false
    local currentRoster = {}
    local rosterIsComplete = true

    if inGroupNow then
        for _, unit in ipairs(GetGroupUnits()) do
            if not UnitExists(unit) then
                rosterIsComplete = false
            elseif not UnitIsUnit(unit, "player") then
                local uName, uSurname = UnitName(unit)
                local normName, shortName = ns.NormalizePlayerName(uName, uSurname)
                if normName then
                    local className, classFile = UnitClass(unit)
                    currentRoster[normName] = {
                        normName = normName,
                        shortName = shortName,
                        classFile = classFile,
                        className = className or classFile or "Unknown",
                    }
                    if currentRun.active and not currentRun.participants[normName] then
                        currentRun.participants[normName] = {
                            normName = normName,
                            shortName = shortName,
                            classFile = classFile,
                            className = className or classFile or "Unknown",
                            offensesThisRun = 0,
                        }
                    end
                else
                    rosterIsComplete = false
                end
            end
        end
    end

    if not rosterIsComplete then
        -- Keep the last complete snapshot so temporarily missing unit data cannot look like leavers.
        return false
    end

    if wasInGroup then
        local leavers = {}
        for normName, info in pairs(lastGroupRoster) do
            if not currentRoster[normName] then
                leavers[#leavers + 1] = info
            end
        end

        if #leavers > 0 then
            -- Avoid chat flood on large raid disbands; show clickable links for 5-man / small party departures.
            if #leavers <= 5 then
                for _, info in ipairs(leavers) do
                    ns.UI.PrintPartyLeaveNotice(info.normName, info.shortName, info.classFile, info.className)
                end
            end
            if currentRun.active and currentRun.hadBossKill then
                MaybeShowEndOfRunReview(false)
            end
        end
    end

    lastGroupRoster = currentRoster
    wasInGroup = inGroupNow
    return true
end

local function CheckGroupForRepeatOffenders()
    if not db or not db.enabled then
        return
    end
    if not IsInGroup or not IsInGroup() then
        seenOffendersInSession = {}
        return
    end

    local threshold = db.ninjaFlagThreshold or 2
    for _, unit in ipairs(GetGroupUnits()) do
        if UnitExists(unit) and not UnitIsUnit(unit, "player") then
            local uName, uSurname = UnitName(unit)
            local normName, shortName = ns.NormalizePlayerName(uName, uSurname)
            local rec = normName and db.players[normName]

            if rec and not rec.bypassAlerts and not seenOffendersInSession[normName] then
                local isAvoided = rec.avoided and true or false
                local isFlagged = ((rec.mismatchCount or 0) >= threshold) and (not rec.nonOffender)

                if isAvoided or isFlagged then
                    seenOffendersInSession[normName] = true
                    local grievance = ns.GetPlayerGrievanceSummary(rec)

                    if db.showChatAlerts then
                        ns.UI.PrintRepeatOffender(shortName or normName, rec.className, rec.mismatchCount, grievance, isAvoided)
                    end
                    if db.showPopup then
                        local lastRec = (rec.history and rec.history[#rec.history])
                        local lastLink = lastRec and lastRec.itemLink or nil
                        ns.UI.ShowAlertPopup(db, {
                            title = isAvoided and "|cffff4444Avoided Player in Group|r" or "|cffff6600Repeat Offender in Group|r",
                            headline = isAvoided
                                and "Heads up: an avoided player has joined your party/raid."
                                or "Heads up: a player in your group has flagged offenses from past runs.",
                            playerName = normName,
                            shortName = shortName or normName,
                            classFile = rec.classFile,
                            className = rec.className,
                            itemLink = lastLink or "Prior Offense Record",
                            safeHyperlink = lastLink,
                            reasonText = string.format("%s (Flagged %d time(s))", grievance, rec.mismatchCount or 0),
                            totalCount = rec.mismatchCount or 0,
                        })
                    end
                end
            end
        end
    end
end

local function ScheduleGroupRefresh()
    if groupRefreshPending or not C_Timer or not C_Timer.After or groupRefreshRetries >= 6 then
        return
    end
    groupRefreshPending = true
    groupRefreshRetries = groupRefreshRetries + 1
    C_Timer.After(0.5, function()
        groupRefreshPending = false
        if not db then
            groupRefreshRetries = 0
            return
        end
        local rosterIsComplete = SnapshotGroupAndCheckLeaves()
        CheckGroupForRepeatOffenders()
        if rosterIsComplete then
            groupRefreshRetries = 0
        else
            ScheduleGroupRefresh()
        end
    end)
end

local function UpdateRunAndTickerState()
    local trackedNow = IsTrackedInstance()

    if trackedNow and db and db.enabled then
        if not wasInTrackedInstance then
            currentRun = {
                active = true,
                dungeon = GetCurrentDungeonName(),
                hadBossKill = false,
                reviewShown = false,
                participants = {},
                rolls = {},
                receivedItems = {},
            }
            ns.UI.SetCurrentRunRolls(currentRun)
        else
            currentRun.active = true
            local dungeon = GetCurrentDungeonName()
            if currentRun.dungeon ~= dungeon then
                currentRun.dungeon = dungeon
                currentRun.rolls = {}
                currentRun.receivedItems = {}
            end
            ns.UI.SetCurrentRunRolls(currentRun)
        end

        if not warmTicker and C_Timer and C_Timer.NewTicker then
            warmTicker = C_Timer.NewTicker(4.0, function()
                if IsTrackedInstance() then
                    ns.Inspect.WarmGroupCache(GetGroupUnits())
                end
            end)
        end
    else
        if wasInTrackedInstance and currentRun.active then
            local hadOffenseThisRun = false
            for _, p in pairs(currentRun.participants) do
                if (p.offensesThisRun or 0) > 0 then
                    hadOffenseThisRun = true
                    break
                end
            end
            -- Show End-of-Run Review on dungeon exit if a boss was killed or offenses occurred this run.
            if currentRun.hadBossKill or hadOffenseThisRun then
                MaybeShowEndOfRunReview(false)
            end
            currentRun.active = false
            ns.UI.SetCurrentRunRolls(currentRun)
        end
        if warmTicker then
            warmTicker:Cancel()
            warmTicker = nil
        end
        sessionStreaks = {}
        ns.Inspect.ClearSessionCache()
    end

    wasInTrackedInstance = trackedNow
end

local function RunStartupMaintenance()
    if not db then
        return
    end
    local removed, didRun = ns.RunAutoCleanup(db, time(), false)
    if didRun and removed > 0 then
        ns.UI.RefreshOffendersList(db)
        ns.UI.PrintSystem(string.format("Daily Auto-Cleanup removed %d expired record(s).", removed))
    end

    local estBytes = ns.EstimateTableSizeBytes(db)
    local thresholdBytes = (tonumber(db.storageAlertMB) or 100) * 1024 * 1024
    if thresholdBytes > 0 and estBytes >= thresholdBytes and (time() - (db.lastStorageAlertAt or 0)) >= 86400 then
        db.lastStorageAlertAt = time()
        ns.UI.OpenStorageAlertDialog(db, estBytes / (1024 * 1024))
    end
end

local function ParseGoldSilverArg(arg)
    arg = (arg or ""):lower():gsub("%s+", "")
    if arg == "" then
        return nil
    end
    local g = tonumber(arg:match("^([%d%.]+)g$"))
    if g then
        return math.floor(g * 100 + 0.5)
    end
    local s = tonumber(arg:match("^([%d%.]+)s$"))
    if s then
        return math.floor(s + 0.5)
    end
    local n = tonumber(arg)
    if n then
        return math.floor(n * 100 + 0.5)
    end
    return nil
end

local function HandleSlashCommand(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()

    if cmd == "" or cmd == "help" then
        ns.UI.PrintSystem("Commands:")
        ns.UI.PrintSystem("  /lt config — Open settings panel")
        ns.UI.PrintSystem("  /lt show — Open/toggle the alert & offenders popup")
        ns.UI.PrintSystem("  /lt offenders — Open the offenders list")
        ns.UI.PrintSystem("  /lt history — Open current/last dungeon Need rolls")
        ns.UI.PrintSystem("  /lt review — Open End-of-Run Offender Review window")
        ns.UI.PrintSystem("  /lt cleanup — Run Auto-Cleanup now")
        ns.UI.PrintSystem("  /lt popup — Toggle automatic alert popups")
        ns.UI.PrintSystem("  /lt chat — Toggle local chat alerts")
        ns.UI.PrintSystem("  /lt minimap — Toggle minimap icon")
        ns.UI.PrintSystem("  /lt value <amount> — Set BoE value threshold (e.g. /lt value 3g or 50s)")
        ns.UI.PrintSystem("  /lt clear <all|Name> — Clear saved records")
        ns.UI.PrintSystem("  /lt resetpos — Reset popup position")
        ns.UI.PrintSystem("  /lt test — Show a sample mismatch alert")
    elseif cmd == "config" or cmd == "options" then
        ns.UI.OpenSettings()
    elseif cmd == "show" then
        ns.UI.TogglePopup(db)
    elseif cmd == "history" then
        ns.UI.OpenOffendersManager(db, nil, "rolls")
    elseif cmd == "offenders" then
        ns.UI.OpenOffendersManager(db, nil, "offenders")
    elseif cmd == "review" then
        if lastFinishedRun then
            ns.UI.OpenEndOfRunWindow(db, lastFinishedRun)
        else
            MaybeShowEndOfRunReview(true)
            if not lastFinishedRun then
                ns.UI.PrintSystem("No current or recent dungeon run with flagged participants to review.")
            end
        end
    elseif cmd == "cleanup" then
        local removed = ns.RunAutoCleanup(db, time(), true)
        ns.UI.RefreshOffendersList(db)
        ns.UI.PrintSystem(string.format("Manual Auto-Cleanup complete. Removed %d record(s).", removed))
    elseif cmd == "minimap" then
        db.showMinimapButton = not db.showMinimapButton
        ns.UI.UpdateMinimapVisibility(db)
        ns.UI.PrintSystem("Minimap icon " .. (db.showMinimapButton and "|cff39ff14ENABLED|r" or "|cffff4444DISABLED|r"))
    elseif cmd == "popup" then
        db.showPopup = not db.showPopup
        ns.UI.PrintSystem("Popup alerts " .. (db.showPopup and "|cff39ff14ENABLED|r" or "|cffff4444DISABLED|r"))
    elseif cmd == "chat" then
        db.showChatAlerts = not db.showChatAlerts
        ns.UI.PrintSystem("Chat alerts " .. (db.showChatAlerts and "|cff39ff14ENABLED|r" or "|cffff4444DISABLED|r"))
    elseif cmd == "resetpos" then
        ns.UI.ResetPopupPosition(db)
        ns.UI.PrintSystem("Popup position reset to default (slightly right of center).")
    elseif cmd == "value" then
        local silver = ParseGoldSilverArg(rest)
        if not silver or silver < 0 then
            ns.UI.PrintSystem("Current threshold: " .. ns.FormatMoneyText((db.valueThresholdSilver or 100) * 100) .. ". Usage: /lt value 3g or /lt value 50s")
        else
            db.valueThresholdSilver = math.min(100000, silver)
            ns.UI.PrintSystem("Item value threshold set to " .. ns.FormatMoneyText(db.valueThresholdSilver * 100))
        end
    elseif cmd == "clear" then
        if rest == "" then
            ns.UI.PrintSystem("Usage: /lt clear <Name> or /lt clear all")
        elseif rest:lower() == "all" then
            db.players = {}
            seenOffendersInSession = {}
            ns.UI.RefreshOffendersList(db)
            ns.UI.PrintSystem("Cleared all saved player records.")
        else
            local norm = ns.NormalizePlayerName(rest)
            if norm and db.players[norm] then
                db.players[norm] = nil
                seenOffendersInSession[norm] = nil
                ns.UI.RefreshOffendersList(db)
                ns.UI.PrintSystem("Cleared record for " .. norm)
            else
                ns.UI.PrintSystem("No saved record found for " .. rest)
            end
        end
    elseif cmd == "test" then
        local sampleDisplay = "|cff39ff14[Sample Mail Chest]|r"
        if db.showChatAlerts then
            ns.UI.PrintHardAlert("Testwarlock", "Warlock", sampleDisplay, "Warlock cannot wear Mail", 1)
            ns.UI.PrintSoftWarning("Testshaman", "Shaman", sampleDisplay, "Lower armor (Leather instead of Mail), but higher primary stats: +4 Strength, +3 Intellect")
        end
        ns.UI.ShowAlertPopup(db, {
            title = "|cffffd700LootTracker Alert (Test)|r",
            headline = "Heads up: this player needed on loot not specifically usable for their class.",
            playerName = "Testwarlock",
            shortName = "Testwarlock",
            classFile = "WARLOCK",
            className = "Warlock",
            itemLink = sampleDisplay,
            safeHyperlink = nil,
            reasonText = "Warlock cannot wear Mail (Test Preview)",
            totalCount = 1,
        })
    else
        ns.UI.PrintSystem("Unknown command. Type /lt help for options.")
    end
end

frame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        local loadedName = ...
        if loadedName ~= addonName then
            return
        end
        if type(LootTrackerDB) ~= "table" then
            LootTrackerDB = {}
        end
        MergeDefaults(LootTrackerDB, ns.DEFAULTS)
        ns.MigratePlayerRecords(LootTrackerDB)
        db = LootTrackerDB
        ns.UI.InitPopup(db)
        ns.UI.InitSettings(db)
        ns.UI.InitMinimapButton(db)
        ns.UI.InitHyperlinkHandler(db)

        SLASH_LOOTTRACKER1 = "/lt"
        SLASH_LOOTTRACKER2 = "/loottracker"
        SlashCmdList["LOOTTRACKER"] = HandleSlashCommand

        if C_Timer and C_Timer.After then
            C_Timer.After(3.0, RunStartupMaintenance)
        else
            RunStartupMaintenance()
        end

        frame:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_ENTERING_WORLD" or event == "GROUP_ROSTER_UPDATE" then
        UpdateRunAndTickerState()
        if not groupRefreshPending then
            groupRefreshRetries = 0
        end
        local rosterIsComplete = SnapshotGroupAndCheckLeaves()
        CheckGroupForRepeatOffenders()
        if rosterIsComplete then
            groupRefreshRetries = 0
        else
            ScheduleGroupRefresh()
        end
    elseif event == "ENCOUNTER_END" then
        local _, _, _, _, success = ...
        if success == 1 and currentRun.active then
            currentRun.hadBossKill = true
        end
    elseif event == "BOSS_KILL" or event == "LFG_COMPLETION_REWARD" then
        if currentRun.active then
            currentRun.hadBossKill = true
        end
    elseif event == "INSPECT_READY" then
        local guid = ...
        ns.Inspect.OnInspectReady(guid)
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        local itemID, success = ...
        local list = pendingItemQueries[itemID]
        if list then
            pendingItemQueries[itemID] = nil
            if success then
                for _, req in ipairs(list) do
                    local itemInfo, stillNeeds = BuildItemInfo(req.itemLink)
                    if itemInfo and not stillNeeds then
                        local unit = FindGroupUnit(req.playerInfo.normName, req.playerInfo.guid) or req.playerInfo.unit
                        if unit and UnitExists(unit) then
                            ns.Inspect.Request(unit, function(inspectData)
                                ProcessEvaluatedNeed(req.playerInfo, itemInfo, inspectData, req.streakCount)
                            end)
                        else
                            ProcessEvaluatedNeed(req.playerInfo, itemInfo, nil, req.streakCount)
                        end
                    end
                end
            end
        end
    elseif event == "CHAT_MSG_LOOT" then
        if not db or not db.enabled or not IsTrackedInstance() then
            return
        end
        local text, _, _, _, _, _, _, _, _, _, _, eventGUID = ...
        if not ns.IsAccessible(text) then
            return
        end

        local receivedPlayerName, receivedItemLink, isSelf = ns.ParseLootReceivedMessage(text)
        if receivedItemLink then
            RecordReceivedItem(receivedPlayerName, receivedItemLink, isSelf)
        end

        local action, rawPlayerName, itemLink = ns.ParseLootRollMessage(text)
        if not action or not rawPlayerName then
            return
        end

        local unit = FindGroupUnit(rawPlayerName, eventGUID)
        if not unit then
            local rollNorm, rollShort = ns.NormalizePlayerName(rawPlayerName)
            local playerName, playerSurname = UnitName("player")
            local playerNorm = ns.NormalizePlayerName(playerName, playerSurname)
            if action == "NEED" and rollNorm then
                if playerNorm == rollNorm then
                    RecordOwnNeedRoll(itemLink)
                elseif (IsInGroup and IsInGroup()) or (IsInRaid and IsInRaid()) then
                    RecordNeedRoll(rollNorm, rollShort, nil, "Unknown", itemLink)
                end
            end
            return
        end
        if UnitIsUnit(unit, "player") then
            if action == "NEED" then
                RecordOwnNeedRoll(itemLink)
            end
            return
        end

        if action == "NEED" then
            HandleNeedRoll(unit, rawPlayerName, itemLink)
        elseif action == "GREED" or action == "PASS" or action == "DISENCHANT" then
            local uName, uSurname = UnitName(unit)
            local normName = ns.NormalizePlayerName(uName, uSurname)
            if not normName then
                normName = ns.NormalizePlayerName(rawPlayerName)
            end
            if normName then
                sessionStreaks[normName] = 0
            end
        end
    end
end)

local function TryRegisterOptionalEvent(f, evt)
    if C_EventUtils and C_EventUtils.IsEventValid then
        if C_EventUtils.IsEventValid(evt) then
            f:RegisterEvent(evt)
        end
    else
        pcall(f.RegisterEvent, f, evt)
    end
end

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("GROUP_ROSTER_UPDATE")
frame:RegisterEvent("CHAT_MSG_LOOT")
frame:RegisterEvent("INSPECT_READY")
frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
TryRegisterOptionalEvent(frame, "ENCOUNTER_END")
TryRegisterOptionalEvent(frame, "BOSS_KILL")
TryRegisterOptionalEvent(frame, "LFG_COMPLETION_REWARD")
