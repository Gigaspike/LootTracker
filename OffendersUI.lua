local _, ns = ...

local UI = ns.UI

local managerFrame = nil
local logsFrame = nil
local addPlayerFrame = nil
local noteDialogFrame = nil
local endOfRunFrame = nil
local storageAlertFrame = nil

local selectedPlayers = {}
local currentFilterMode = "ALL"
local currentSearchText = ""
local rowPool = {}
local eorRowPool = {}
local logRowPool = {}
local currentRunData = { active = false, dungeon = "Dungeon", rolls = {} }
local currentRollRowPool = {}

local HEX_GOLD = "|cffffd700"
local HEX_NEON = "|cff39ff14"
local HEX_PURPLE = "|cffb565ff"
local HEX_RED = "|cffff4444"
local HEX_ORANGE = "|cffff8800"
local HEX_MUTED = "|cff9e95ad"

local CLASSES_LIST = {
    { file = "WARRIOR", name = "Warrior" },
    { file = "PALADIN", name = "Paladin" },
    { file = "HUNTER", name = "Hunter" },
    { file = "SHAMAN", name = "Shaman" },
    { file = "ROGUE", name = "Rogue" },
    { file = "DRUID", name = "Druid" },
    { file = "PRIEST", name = "Priest" },
    { file = "MAGE", name = "Mage" },
    { file = "WARLOCK", name = "Warlock" },
}

local function CreateThemedDialog(name, width, height, titleText)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f:SetSize(width, height)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    UI.StyleThemedFrame(f)
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)

    local headerBg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    headerBg:SetPoint("TOPLEFT", 4, -4)
    headerBg:SetPoint("TOPRIGHT", -4, -4)
    headerBg:SetHeight(28)
    headerBg:SetColorTexture(0.16, 0.05, 0.28, 0.94)

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", -2, -2)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -9)
    title:SetText(HEX_GOLD .. titleText .. "|r")
    f.titleText = title

    return f
end

local function CreateSmallButton(parent, width, height, label, onClick)
    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetSize(width, height)
    btn:SetText(label)
    btn:SetScript("OnClick", onClick)
    return btn
end

local function FormatBytesHuman(bytes)
    if bytes >= (1024 * 1024) then
        return string.format("%.2f MB", bytes / (1024 * 1024))
    elseif bytes >= 1024 then
        return string.format("%.1f KB", bytes / 1024)
    end
    return string.format("%d B", bytes)
end

local function EnsurePlayerRecord(db, normName, shortName, classFile, className)
    local rec = db.players[normName]
    if not rec then
        rec = {
            name = normName,
            shortName = shortName or normName,
            classFile = classFile or "WARRIOR",
            className = className or "Unknown",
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
    end
    return rec
end

function UI.OpenNoteDialog(db, normName, defaults, onDone)
    if not noteDialogFrame then
        local f = CreateThemedDialog("LootTrackerNoteDialog", 380, 175, "Edit Player Note / Grievance")
        f:SetFrameStrata("FULLSCREEN_DIALOG")

        local sub = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        sub:SetPoint("TOPLEFT", 14, -40)
        sub:SetPoint("TOPRIGHT", -14, -40)
        sub:SetJustifyH("LEFT")
        f.subText = sub

        local editBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        editBox:SetSize(344, 24)
        editBox:SetPoint("TOPLEFT", 18, -72)
        editBox:SetAutoFocus(true)
        editBox:SetMaxLetters(200)
        f.editBox = editBox

        local avoidCheck = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        avoidCheck:SetPoint("TOPLEFT", 14, -102)
        avoidCheck:SetSize(24, 24)
        local avoidLabel = avoidCheck:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        avoidLabel:SetPoint("LEFT", avoidCheck, "RIGHT", 4, 0)
        avoidLabel:SetText("Mark as Avoided Player (alert when joining party/raid)")
        f.avoidCheck = avoidCheck

        local saveBtn = CreateSmallButton(f, 95, 22, "Save", function()
            local ctx = f.context
            if not ctx then
                f:Hide()
                return
            end
            local rec = EnsurePlayerRecord(ctx.db, ctx.normName, ctx.shortName, ctx.classFile, ctx.className)
            rec.note = f.editBox:GetText() or ""
            rec.avoided = f.avoidCheck:GetChecked() and true or false
            if rec.avoided and (rec.mismatchCount or 0) == 0 then
                rec.lastSeen = time()
            end
            f:Hide()
            UI.RefreshOffendersList(ctx.db)
            if ctx.onDone then
                ctx.onDone(rec)
            end
        end)
        saveBtn:SetPoint("BOTTOMRIGHT", -14, 12)

        local cancelBtn = CreateSmallButton(f, 80, 22, "Cancel", function()
            f:Hide()
        end)
        cancelBtn:SetPoint("RIGHT", saveBtn, "LEFT", -8, 0)

        editBox:SetScript("OnEnterPressed", function()
            saveBtn:Click()
        end)
        editBox:SetScript("OnEscapePressed", function()
            f:Hide()
        end)

        noteDialogFrame = f
    end

    local existing = db.players[normName]
    local shortName = (defaults and defaults.shortName) or (existing and existing.shortName) or normName
    local classFile = (defaults and defaults.classFile) or (existing and existing.classFile) or "WARRIOR"
    local className = (defaults and defaults.className) or (existing and existing.className) or "Unknown"

    noteDialogFrame.context = {
        db = db,
        normName = normName,
        shortName = shortName,
        classFile = classFile,
        className = className,
        onDone = onDone,
    }
    noteDialogFrame.subText:SetText(string.format(
        "Player: %s%s|r (%s)",
        ns.GetClassColorHex(classFile),
        shortName,
        className
    ))
    noteDialogFrame.editBox:SetText((defaults and defaults.note) or (existing and existing.note) or "")
    noteDialogFrame.avoidCheck:SetChecked((defaults and defaults.avoided ~= nil) and defaults.avoided or (existing and existing.avoided) or false)
    noteDialogFrame:Show()
    noteDialogFrame.editBox:SetFocus()
end

local function OpenAddPlayerModal(db)
    if not addPlayerFrame then
        local f = CreateThemedDialog("LootTrackerAddPlayerFrame", 390, 280, "Add Player to Offenders List")
        f:SetFrameStrata("FULLSCREEN_DIALOG")

        local nameLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameLabel:SetPoint("TOPLEFT", 16, -40)
        nameLabel:SetText(HEX_GOLD .. "Character Name:|r")

        local nameBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        nameBox:SetSize(350, 22)
        nameBox:SetPoint("TOPLEFT", 20, -56)
        nameBox:SetAutoFocus(true)
        f.nameBox = nameBox

        local classLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        classLabel:SetPoint("TOPLEFT", 16, -84)
        classLabel:SetText(HEX_GOLD .. "Class:|r")

        f.selectedClass = CLASSES_LIST[1]
        local classDropdown = CreateFrame(
            "Frame",
            "LootTrackerAddPlayerClassDropdown",
            f,
            "UIDropDownMenuTemplate"
        )
        classDropdown:SetPoint("LEFT", classLabel, "RIGHT", 6, 0)
        UIDropDownMenu_SetWidth(classDropdown, 120)
        UIDropDownMenu_Initialize(classDropdown, function(_, level)
            for _, class in ipairs(CLASSES_LIST) do
                local selectedClass = class
                local info = UIDropDownMenu_CreateInfo()
                info.text = selectedClass.name
                info.value = selectedClass.file
                info.checked = f.selectedClass == selectedClass
                info.func = function()
                    f.selectedClass = selectedClass
                    UIDropDownMenu_SetSelectedValue(classDropdown, selectedClass.file)
                    UIDropDownMenu_SetText(classDropdown, selectedClass.name)
                end
                UIDropDownMenu_AddButton(info, level)
            end
        end)
        UIDropDownMenu_SetSelectedValue(classDropdown, f.selectedClass.file)
        UIDropDownMenu_SetText(classDropdown, f.selectedClass.name)
        f.classDropdown = classDropdown

        local noteLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        noteLabel:SetPoint("TOPLEFT", 16, -116)
        noteLabel:SetText(HEX_GOLD .. "Grievance / Note:|r")

        local noteBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        noteBox:SetSize(350, 22)
        noteBox:SetPoint("TOPLEFT", 20, -132)
        noteBox:SetAutoFocus(false)
        noteBox:SetMaxLetters(200)
        f.noteBox = noteBox

        local dungeonLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        dungeonLabel:SetPoint("TOPLEFT", 16, -164)
        dungeonLabel:SetText(HEX_GOLD .. "Dungeon / Context (optional):|r")

        local dungeonBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        dungeonBox:SetSize(350, 22)
        dungeonBox:SetPoint("TOPLEFT", 20, -180)
        dungeonBox:SetAutoFocus(false)
        f.dungeonBox = dungeonBox

        local avoidCheck = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        avoidCheck:SetPoint("TOPLEFT", 14, -210)
        avoidCheck:SetSize(24, 24)
        local avoidText = avoidCheck:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        avoidText:SetPoint("LEFT", avoidCheck, "RIGHT", 4, 0)
        avoidText:SetText("Mark as Avoided (alert when joining future runs)")
        f.avoidCheck = avoidCheck

        local saveBtn = CreateSmallButton(f, 105, 22, "Add Player", function()
            local rawName = f.nameBox:GetText()
            local normName, shortName = ns.NormalizePlayerName(rawName)
            if not normName then
                UI.PrintSystem("Enter a valid player name.")
                return
            end
            local cls = f.selectedClass or CLASSES_LIST[1]
            local note = f.noteBox:GetText() or ""
            local dungeon = f.dungeonBox:GetText()
            if not dungeon or dungeon == "" then
                dungeon = "Manual Entry"
            end
            local rec = EnsurePlayerRecord(f.db, normName, shortName, cls.file, cls.name)
            rec.classFile = cls.file
            rec.className = cls.name
            rec.mismatchCount = (rec.mismatchCount or 0) + 1
            rec.unusableCount = (rec.unusableCount or 0) + 1
            rec.lastSeen = time()
            rec.lastOffenseAt = time()
            rec.nonOffender = false
            rec.cleanRunCleanup = false
            if note ~= "" then
                rec.note = note
            end
            if f.avoidCheck:GetChecked() then
                rec.avoided = true
            end
            rec.history = rec.history or {}
            rec.history[#rec.history + 1] = {
                itemLink = "[Manual Flag]",
                reason = note ~= "" and note or "Manually added by player",
                dungeon = dungeon,
                kind = "manual",
                timestamp = time(),
            }
            f:Hide()
            UI.RefreshOffendersList(f.db)
            UI.OpenOffendersManager(f.db)
        end)
        saveBtn:SetPoint("BOTTOMRIGHT", -14, 12)

        local cancelBtn = CreateSmallButton(f, 80, 22, "Cancel", function() f:Hide() end)
        cancelBtn:SetPoint("RIGHT", saveBtn, "LEFT", -8, 0)

        addPlayerFrame = f
    end

    addPlayerFrame.db = db
    addPlayerFrame.nameBox:SetText("")
    addPlayerFrame.noteBox:SetText("")
    addPlayerFrame.dungeonBox:SetText("")
    addPlayerFrame.avoidCheck:SetChecked(true)
    addPlayerFrame:Show()
    addPlayerFrame.nameBox:SetFocus()
end

local function OpenPlayerLogsModal(db, normName)
    local rec = db.players[normName]
    if not rec then
        return
    end
    if not logsFrame then
        local f = CreateThemedDialog("LootTrackerLogsFrame", 560, 380, "Roll & Offense History")
        f:SetFrameStrata("FULLSCREEN_DIALOG")

        local info = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        info:SetPoint("TOPLEFT", 14, -38)
        info:SetPoint("TOPRIGHT", -14, -38)
        info:SetJustifyH("LEFT")
        f.infoText = info

        local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 14, -64)
        scroll:SetPoint("BOTTOMRIGHT", -32, 38)

        local content = CreateFrame("Frame", nil, scroll)
        content:SetSize(505, 270)
        scroll:SetScrollChild(content)
        f.content = content

        local delPlayerBtn = CreateSmallButton(f, 130, 22, "Delete Entire Player", function()
            if f.normName and f.db then
                f.db.players[f.normName] = nil
                selectedPlayers[f.normName] = nil
                f:Hide()
                UI.RefreshOffendersList(f.db)
                UI.OpenOffendersManager(f.db)
            end
        end)
        delPlayerBtn:SetPoint("BOTTOMLEFT", 14, 10)

        logsFrame = f
    end

    logsFrame.db = db
    logsFrame.normName = normName
    logsFrame.titleText:SetText(HEX_GOLD .. "Roll & Offense History — " .. (rec.shortName or normName) .. "|r")

    local history = {}
    for i, entry in ipairs(rec.history or {}) do
        history[#history + 1] = { entry = entry, source = "offense", index = i }
    end
    for i, entry in ipairs(rec.needHistory or {}) do
        history[#history + 1] = { entry = entry, source = "need", index = i }
    end
    table.sort(history, function(a, b)
        return (a.entry.timestamp or 0) > (b.entry.timestamp or 0)
    end)

    logsFrame.infoText:SetText(string.format(
        "%s%s|r (%s) | Total Flags: %s%d|r | Need rolls: %s%d|r | Note: %s%s|r",
        ns.GetClassColorHex(rec.classFile),
        rec.name or normName,
        rec.className or "Unknown",
        HEX_GOLD,
        rec.mismatchCount or 0,
        HEX_NEON,
        #(rec.needHistory or {}),
        HEX_NEON,
        (rec.note and rec.note ~= "") and rec.note or "None"
    ))

    for _, row in ipairs(logRowPool) do
        row:Hide()
    end

    local yOffset = 0
    for displayIndex = 1, #history do
        local historyRecord = history[displayIndex]
        local entry = historyRecord.entry
        local row = logRowPool[displayIndex]
        if not row then
            row = CreateFrame("Frame", nil, logsFrame.content, "BackdropTemplate")
            row:SetSize(500, 60)
            row:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true,
                tileSize = 8,
                edgeSize = 8,
                insets = { left = 2, right = 2, top = 2, bottom = 2 },
            })
            row:SetBackdropColor(0.08, 0.04, 0.12, 0.90)
            row:SetBackdropBorderColor(0.42, 0.16, 0.68, 0.8)

            row.topLine = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.topLine:SetPoint("TOPLEFT", 8, -6)
            row.topLine:SetPoint("TOPRIGHT", -64, -6)
            row.topLine:SetJustifyH("LEFT")

            row.itemButton = CreateFrame("Button", nil, row)
            row.itemButton:SetPoint("TOPLEFT", 8, -20)
            row.itemButton:SetPoint("TOPRIGHT", -64, -20)
            row.itemButton:SetHeight(16)
            row.itemText = row.itemButton:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.itemText:SetAllPoints()
            row.itemText:SetJustifyH("LEFT")

            row.botLine = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.botLine:SetPoint("TOPLEFT", 8, -38)
            row.botLine:SetPoint("TOPRIGHT", -64, -38)
            row.botLine:SetJustifyH("LEFT")

            row.delBtn = CreateSmallButton(row, 52, 20, "Delete", nil)
            row.delBtn:SetPoint("RIGHT", -6, 0)
            logRowPool[displayIndex] = row
        end

        row:ClearAllPoints()
        row:SetSize(500, 60)
        row:SetPoint("TOPLEFT", 0, -yOffset)
        row.topLine:SetText(string.format(
            "%s[%s]|r %s%s|r",
            HEX_GOLD, ns.FormatTimestamp(entry.timestamp),
            HEX_PURPLE, entry.dungeon or "Unknown Dungeon"
        ))
        UI.SetItemLinkButton(row.itemButton, row.itemText, entry.itemLink)
        local description = historyRecord.source == "need" and "Selected Need" or (entry.reason or "Flagged roll")
        local color = historyRecord.source == "need" and HEX_NEON or HEX_GOLD
        row.botLine:SetText(color .. description .. "|r")

        local historySource = historyRecord.source
        row.delBtn:SetScript("OnClick", function()
            local sourceHistory = historySource == "need" and rec.needHistory or rec.history
            local removed = false
            for historyIndex, savedEntry in ipairs(sourceHistory or {}) do
                if savedEntry == entry then
                    table.remove(sourceHistory, historyIndex)
                    removed = true
                    break
                end
            end
            if removed and historySource == "offense" then
                rec.mismatchCount = math.max(0, (rec.mismatchCount or 1) - 1)
                if entry.kind == "duplicate" then
                    rec.duplicateCount = math.max(0, (rec.duplicateCount or 1) - 1)
                elseif entry.kind == "excessive" then
                    rec.excessiveCount = math.max(0, (rec.excessiveCount or 1) - 1)
                elseif entry.kind == "unusable" or entry.kind == "manual" then
                    rec.unusableCount = math.max(0, (rec.unusableCount or 1) - 1)
                end
            end
            OpenPlayerLogsModal(db, normName)
            UI.RefreshOffendersList(db)
            UI.RefreshManagerIfOpen(db)
        end)

        row:Show()
        yOffset = yOffset + 64
    end

    if #history == 0 then
        logsFrame.infoText:SetText(string.format(
            "%s%s|r (%s) — %sNo history entries remaining.|r",
            ns.GetClassColorHex(rec.classFile),
            rec.name or normName,
            rec.className or "Unknown",
            HEX_MUTED
        ))
    end

    logsFrame.content:SetHeight(math.max(260, yOffset + 10))
    logsFrame:Show()
end

local function PopulateManagerList(db)
    if not managerFrame or not managerFrame:IsShown() or managerFrame.activeTab == "rolls" then
        return
    end

    local matches = {}
    for normName, rec in pairs(db.players or {}) do
        if ns.MatchesOffenderFilter(rec, currentSearchText, currentFilterMode) then
            matches[#matches + 1] = { key = normName, rec = rec }
        end
    end

    table.sort(matches, function(a, b)
        local aAvoid = a.rec.avoided and 1 or 0
        local bAvoid = b.rec.avoided and 1 or 0
        if aAvoid ~= bAvoid then
            return aAvoid > bAvoid
        end
        return (a.rec.lastSeen or 0) > (b.rec.lastSeen or 0)
    end)

    for _, row in ipairs(rowPool) do
        row:Hide()
    end

    local estBytes = ns.EstimateTableSizeBytes(db)
    managerFrame.storageText:SetText(string.format(
        "%sEst. DB:|r %s / %d MB",
        HEX_MUTED,
        FormatBytesHuman(estBytes),
        tonumber(db.storageAlertMB) or 100
    ))

    local yOffset = 0
    for i, item in ipairs(matches) do
        local rec = item.rec
        local normName = item.key
        local row = rowPool[i]
        if not row then
            row = CreateFrame("Frame", nil, managerFrame.content, "BackdropTemplate")
            row:SetSize(690, 62)
            row:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true,
                tileSize = 8,
                edgeSize = 8,
                insets = { left = 2, right = 2, top = 2, bottom = 2 },
            })
            row:SetBackdropColor(0.07, 0.04, 0.11, 0.92)
            row:SetBackdropBorderColor(0.45, 0.18, 0.72, 0.85)

            row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
            row.check:SetSize(22, 22)
            row.check:SetPoint("TOPLEFT", 6, -6)

            row.headerLine = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            row.headerLine:SetPoint("TOPLEFT", 32, -7)
            row.headerLine:SetPoint("TOPRIGHT", -310, -7)
            row.headerLine:SetJustifyH("LEFT")

            row.detailLine = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.detailLine:SetPoint("TOPLEFT", 32, -25)
            row.detailLine:SetPoint("TOPRIGHT", -12, -25)
            row.detailLine:SetJustifyH("LEFT")

            row.metaLine = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.metaLine:SetPoint("TOPLEFT", 32, -41)
            row.metaLine:SetPoint("TOPRIGHT", -12, -41)
            row.metaLine:SetJustifyH("LEFT")

            row.delBtn = CreateSmallButton(row, 44, 20, "Del", nil)
            row.delBtn:SetPoint("TOPRIGHT", -6, -5)

            row.probBtn = CreateSmallButton(row, 54, 20, "3w Ok", nil)
            row.probBtn:SetPoint("RIGHT", row.delBtn, "LEFT", -4, 0)

            row.bypassBtn = CreateSmallButton(row, 54, 20, "Bypass", nil)
            row.bypassBtn:SetPoint("RIGHT", row.probBtn, "LEFT", -4, 0)

            row.avoidBtn = CreateSmallButton(row, 48, 20, "Avoid", nil)
            row.avoidBtn:SetPoint("RIGHT", row.bypassBtn, "LEFT", -4, 0)

            row.noteBtn = CreateSmallButton(row, 44, 20, "Note", nil)
            row.noteBtn:SetPoint("RIGHT", row.avoidBtn, "LEFT", -4, 0)

            row.logsBtn = CreateSmallButton(row, 46, 20, "Rolls", nil)
            row.logsBtn:SetPoint("RIGHT", row.noteBtn, "LEFT", -4, 0)

            rowPool[i] = row
        end

        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -yOffset)

        local badges = {}
        if rec.avoided then
            badges[#badges + 1] = HEX_RED .. "[AVOIDED]|r"
        end
        if rec.bypassAlerts then
            badges[#badges + 1] = HEX_PURPLE .. "[BYPASS]|r"
        end
        if rec.nonOffender then
            badges[#badges + 1] = HEX_NEON .. "[NON-OFFENDER 3w]|r"
        end
        if rec.cleanRunCleanup then
            badges[#badges + 1] = HEX_GOLD .. "[CLEANUP QUEUED]|r"
        end

        row.headerLine:SetText(string.format(
            "%s%s|r (%s) %s",
            ns.GetClassColorHex(rec.classFile),
            rec.name or normName,
            rec.className or "Unknown",
            table.concat(badges, " ")
        ))

        local comment = ns.FormatOffenderComment(rec)
        local needRollCount = #(rec.needHistory or {})
        local lastLog = rec.history and rec.history[#rec.history]
        local lastNeedRoll = rec.needHistory and rec.needHistory[#rec.needHistory]
        local lastEntry = lastLog
        if lastNeedRoll and (not lastEntry or (lastNeedRoll.timestamp or 0) > (lastEntry.timestamp or 0)) then
            lastEntry = lastNeedRoll
        end
        local dungeon = lastEntry and lastEntry.dungeon or "Unknown"
        local when = ns.FormatTimestamp(rec.lastSeen)
        local summary = (rec.mismatchCount or 0) == 0 and needRollCount > 0
            and string.format("%d Need roll(s)", needRollCount) or comment
        row.detailLine:SetText(string.format(
            "%s%d flags|r — %s%s|r",
            HEX_GOLD, rec.mismatchCount or 0,
            HEX_NEON, summary
        ))
        row.metaLine:SetText(string.format(
            "%sLast:|r %s (%s)   %sNote:|r %s",
            HEX_MUTED, when, dungeon,
            HEX_GOLD, (rec.note and rec.note ~= "") and rec.note or (HEX_MUTED .. "None|r")
        ))

        row.check:SetChecked(selectedPlayers[normName] and true or false)
        row.check:SetScript("OnClick", function(self)
            selectedPlayers[normName] = self:GetChecked() and true or nil
        end)

        row.logsBtn:SetScript("OnClick", function()
            OpenPlayerLogsModal(db, normName)
        end)
        row.noteBtn:SetScript("OnClick", function()
            UI.OpenNoteDialog(db, normName, nil, function()
                PopulateManagerList(db)
            end)
        end)
        row.avoidBtn:SetText(rec.avoided and "Unavoid" or "Avoid")
        row.avoidBtn:SetScript("OnClick", function()
            rec.avoided = not rec.avoided
            PopulateManagerList(db)
            UI.RefreshOffendersList(db)
        end)
        row.bypassBtn:SetText(rec.bypassAlerts and "Unbypass" or "Bypass")
        row.bypassBtn:SetScript("OnClick", function()
            rec.bypassAlerts = not rec.bypassAlerts
            PopulateManagerList(db)
            UI.RefreshOffendersList(db)
        end)
        row.probBtn:SetText(rec.nonOffender and "Unflag 3w" or "3w Ok")
        row.probBtn:SetScript("OnClick", function()
            rec.nonOffender = not rec.nonOffender
            PopulateManagerList(db)
            UI.RefreshOffendersList(db)
        end)
        row.delBtn:SetScript("OnClick", function()
            db.players[normName] = nil
            selectedPlayers[normName] = nil
            PopulateManagerList(db)
            UI.RefreshOffendersList(db)
        end)

        row:Show()
        yOffset = yOffset + 66
    end

    managerFrame.emptyText:SetShown(#matches == 0)
    managerFrame.content:SetHeight(math.max(300, yOffset + 10))
end

local function PopulateCurrentDungeonRolls()
    if not managerFrame or not managerFrame.rollsPanel then
        return
    end

    local rolls = currentRunData.rolls or {}
    local runLabel = currentRunData.active and "Current Run" or (#rolls > 0 and "Last Run" or "Current Run")
    managerFrame.rollsInfo:SetText(string.format(
        "%s%s:|r %s — %d Need roll(s)",
        HEX_GOLD,
        runLabel,
        currentRunData.dungeon or "Dungeon",
        #rolls
    ))

    for _, row in ipairs(currentRollRowPool) do
        row:Hide()
    end

    local yOffset = 0
    local rowIndex = 0
    for i = #rolls, 1, -1 do
        local roll = rolls[i]
        rowIndex = rowIndex + 1
        local row = currentRollRowPool[rowIndex]
        if not row then
            row = CreateFrame("Frame", nil, managerFrame.rollsContent, "BackdropTemplate")
            row:SetSize(660, 44)
            row:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true,
                tileSize = 8,
                edgeSize = 8,
                insets = { left = 2, right = 2, top = 2, bottom = 2 },
            })
            row:SetBackdropColor(0.08, 0.04, 0.12, 0.90)
            row:SetBackdropBorderColor(0.42, 0.16, 0.68, 0.8)

            row.playerText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.playerText:SetPoint("TOPLEFT", 8, -6)
            row.playerText:SetPoint("TOPRIGHT", -8, -6)
            row.playerText:SetJustifyH("LEFT")

            row.itemButton = CreateFrame("Button", nil, row)
            row.itemButton:SetPoint("TOPLEFT", 8, -23)
            row.itemButton:SetPoint("TOPRIGHT", -8, -23)
            row.itemButton:SetHeight(16)
            row.itemText = row.itemButton:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.itemText:SetAllPoints()
            row.itemText:SetJustifyH("LEFT")
            currentRollRowPool[rowIndex] = row
        end

        row:ClearAllPoints()
        row:SetSize(660, 44)
        row:SetPoint("TOPLEFT", 0, -yOffset)
        row.playerText:SetText(string.format(
            "%s[%s]|r %s%s|r",
            HEX_MUTED,
            ns.FormatTimestamp(roll.timestamp),
            ns.GetClassColorHex(roll.classFile),
            roll.playerName or roll.normName or "Unknown"
        ))
        UI.SetItemLinkButton(row.itemButton, row.itemText, roll.itemLink)
        row:Show()
        yOffset = yOffset + 48
    end

    if rowIndex == 0 then
        local emptyMessage = currentRunData.active
            and "No Need rolls recorded in this dungeon yet."
            or "No current or recent dungeon rolls."
        managerFrame.rollsEmptyText:SetText(HEX_MUTED .. emptyMessage .. "|r")
        managerFrame.rollsEmptyText:Show()
    else
        managerFrame.rollsEmptyText:Hide()
    end

    managerFrame.rollsContent:SetHeight(math.max(260, yOffset + 10))
    managerFrame.rollsScroll:SetVerticalScroll(0)
end

function UI.SetCurrentRunRolls(runData)
    currentRunData = runData or { active = false, dungeon = "Dungeon", rolls = {} }
    if managerFrame and managerFrame:IsShown() and managerFrame.activeTab == "rolls" then
        PopulateCurrentDungeonRolls()
    end
end

local function SetManagerTab(tab)
    if not managerFrame then
        return
    end

    managerFrame.activeTab = tab
    local showOffenders = tab == "offenders"
    for _, widget in ipairs(managerFrame.offenderWidgets) do
        widget:SetShown(showOffenders)
    end
    managerFrame.rollsPanel:SetShown(not showOffenders)
    managerFrame.offendersTab:SetEnabled(not showOffenders)
    managerFrame.rollsTab:SetEnabled(showOffenders)

    if showOffenders then
        PopulateManagerList(managerFrame.db)
    else
        PopulateCurrentDungeonRolls()
    end
end

function UI.RefreshManagerIfOpen(db)
    if managerFrame and managerFrame:IsShown() then
        PopulateManagerList(db)
    end
end

function UI.OpenOffendersManager(db, initialFilter, initialTab)
    if initialFilter then
        currentFilterMode = initialFilter
    end

    if not managerFrame then
        local f = CreateThemedDialog("LootTrackerManagerFrame", 740, 480, "LootTracker — Need Rolls & Offenders")
        local offenderWidgets = {}

        f.offendersTab = CreateSmallButton(f, 112, 22, "Offenders", function()
            SetManagerTab("offenders")
        end)
        f.offendersTab:SetPoint("TOPLEFT", 14, -38)

        f.rollsTab = CreateSmallButton(f, 170, 22, "Current Dungeon Rolls", function()
            SetManagerTab("rolls")
        end)
        f.rollsTab:SetPoint("LEFT", f.offendersTab, "RIGHT", 6, 0)

        f.rollsPanel = CreateFrame("Frame", nil, f)
        f.rollsPanel:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -62)
        f.rollsPanel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 34)

        f.rollsInfo = f.rollsPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.rollsInfo:SetPoint("TOPLEFT", 14, -8)
        f.rollsInfo:SetPoint("TOPRIGHT", -14, -8)
        f.rollsInfo:SetJustifyH("LEFT")

        f.rollsScroll = CreateFrame("ScrollFrame", nil, f.rollsPanel, "UIPanelScrollFrameTemplate")
        f.rollsScroll:SetPoint("TOPLEFT", 14, -32)
        f.rollsScroll:SetPoint("BOTTOMRIGHT", -32, 6)

        f.rollsContent = CreateFrame("Frame", nil, f.rollsScroll)
        f.rollsContent:SetSize(660, 300)
        f.rollsScroll:SetScrollChild(f.rollsContent)

        f.rollsEmptyText = f.rollsPanel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        f.rollsEmptyText:SetPoint("CENTER", f.rollsScroll, "CENTER", 0, 0)
        f.rollsPanel:Hide()

        local searchLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        searchLabel:SetPoint("TOPLEFT", 14, -68)
        searchLabel:SetText(HEX_GOLD .. "Search (Name / Item / Date / Dungeon):|r")
        offenderWidgets[#offenderWidgets + 1] = searchLabel

        local searchBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        searchBox:SetSize(250, 22)
        searchBox:SetPoint("LEFT", searchLabel, "RIGHT", 8, 0)
        searchBox:SetAutoFocus(false)
        searchBox:SetScript("OnTextChanged", function(self)
            currentSearchText = self:GetText() or ""
            PopulateManagerList(f.db)
        end)
        f.searchBox = searchBox
        offenderWidgets[#offenderWidgets + 1] = searchBox

        local storageText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        storageText:SetPoint("TOPRIGHT", -14, -70)
        f.storageText = storageText
        offenderWidgets[#offenderWidgets + 1] = storageText

        -- Filter buttons
        local filters = {
            { id = "ALL", label = "All" },
            { id = "AVOIDED", label = "Avoided" },
            { id = "FLAGGED", label = "Flagged" },
            { id = "BYPASS", label = "Bypassed" },
            { id = "PROBATION", label = "3w Probation" },
        }
        local prevBtn = nil
        for _, flt in ipairs(filters) do
            local btn = CreateSmallButton(f, 84, 20, flt.label, function()
                currentFilterMode = flt.id
                PopulateManagerList(f.db)
            end)
            if not prevBtn then
                btn:SetPoint("TOPLEFT", 14, -96)
            else
                btn:SetPoint("LEFT", prevBtn, "RIGHT", 6, 0)
            end
            prevBtn = btn
            offenderWidgets[#offenderWidgets + 1] = btn
        end

        local addBtn = CreateSmallButton(f, 98, 20, "+ Add Player", function()
            OpenAddPlayerModal(f.db)
        end)
        addBtn:SetPoint("TOPRIGHT", -14, -96)
        offenderWidgets[#offenderWidgets + 1] = addBtn

        local cleanupBtn = CreateSmallButton(f, 128, 20, "Run Auto-Cleanup", function()
            local removed = ns.RunAutoCleanup(f.db, time(), true)
            PopulateManagerList(f.db)
            UI.RefreshOffendersList(f.db)
            UI.PrintSystem(string.format("Auto-Cleanup complete. Removed %d record(s).", removed))
        end)
        cleanupBtn:SetPoint("RIGHT", addBtn, "LEFT", -6, 0)
        offenderWidgets[#offenderWidgets + 1] = cleanupBtn

        local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 14, -124)
        scroll:SetPoint("BOTTOMRIGHT", -32, 42)
        offenderWidgets[#offenderWidgets + 1] = scroll

        local content = CreateFrame("Frame", nil, scroll)
        content:SetSize(690, 300)
        scroll:SetScrollChild(content)
        f.content = content

        local emptyText = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        emptyText:SetPoint("CENTER", scroll, "CENTER", 0, 0)
        emptyText:SetText(HEX_MUTED .. "No matching players found.|r")
        f.emptyText = emptyText
        offenderWidgets[#offenderWidgets + 1] = emptyText

        -- Bulk action footer
        local selAllBtn = CreateSmallButton(f, 80, 22, "Select All", function()
            for normName, rec in pairs(f.db.players or {}) do
                if ns.MatchesOffenderFilter(rec, currentSearchText, currentFilterMode) then
                    selectedPlayers[normName] = true
                end
            end
            PopulateManagerList(f.db)
        end)
        selAllBtn:SetPoint("BOTTOMLEFT", 14, 12)
        offenderWidgets[#offenderWidgets + 1] = selAllBtn

        local selNoneBtn = CreateSmallButton(f, 80, 22, "Select None", function()
            selectedPlayers = {}
            PopulateManagerList(f.db)
        end)
        selNoneBtn:SetPoint("LEFT", selAllBtn, "RIGHT", 6, 0)
        offenderWidgets[#offenderWidgets + 1] = selNoneBtn

        local bulkAvoidBtn = CreateSmallButton(f, 92, 22, "Bulk Avoid", function()
            for normName in pairs(selectedPlayers) do
                if f.db.players[normName] then
                    f.db.players[normName].avoided = true
                end
            end
            PopulateManagerList(f.db)
            UI.RefreshOffendersList(f.db)
        end)
        bulkAvoidBtn:SetPoint("LEFT", selNoneBtn, "RIGHT", 12, 0)
        offenderWidgets[#offenderWidgets + 1] = bulkAvoidBtn

        local bulkBypassBtn = CreateSmallButton(f, 92, 22, "Bulk Bypass", function()
            for normName in pairs(selectedPlayers) do
                if f.db.players[normName] then
                    f.db.players[normName].bypassAlerts = true
                end
            end
            PopulateManagerList(f.db)
            UI.RefreshOffendersList(f.db)
        end)
        bulkBypassBtn:SetPoint("LEFT", bulkAvoidBtn, "RIGHT", 6, 0)
        offenderWidgets[#offenderWidgets + 1] = bulkBypassBtn

        local bulkDelBtn = CreateSmallButton(f, 112, 22, "Bulk Delete", function()
            local count = 0
            for normName in pairs(selectedPlayers) do
                if f.db.players[normName] then
                    f.db.players[normName] = nil
                    count = count + 1
                end
            end
            selectedPlayers = {}
            PopulateManagerList(f.db)
            UI.RefreshOffendersList(f.db)
            UI.PrintSystem(string.format("Deleted %d player record(s).", count))
        end)
        bulkDelBtn:SetPoint("BOTTOMRIGHT", -14, 12)
        offenderWidgets[#offenderWidgets + 1] = bulkDelBtn

        f.offenderWidgets = offenderWidgets
        managerFrame = f
    end

    managerFrame.db = db
    managerFrame:Show()
    SetManagerTab(initialTab or "offenders")
end

-- Kept as alias for backwards compatibility with /lt history
function UI.OpenHistoryWindow(db)
    UI.OpenOffendersManager(db, nil, "rolls")
end

function UI.OpenEndOfRunWindow(db, runData)
    if not runData or not runData.participants or #runData.participants == 0 then
        return
    end

    if not endOfRunFrame then
        local f = CreateThemedDialog("LootTrackerEndOfRunFrame", 640, 380, "End-of-Run Offender Review")

        local subtitle = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        subtitle:SetPoint("TOPLEFT", 14, -38)
        subtitle:SetPoint("TOPRIGHT", -14, -38)
        subtitle:SetJustifyH("LEFT")
        f.subtitleText = subtitle

        local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 14, -64)
        scroll:SetPoint("BOTTOMRIGHT", -32, 40)

        local content = CreateFrame("Frame", nil, scroll)
        content:SetSize(590, 260)
        scroll:SetScrollChild(content)
        f.content = content

        local doneBtn = CreateSmallButton(f, 100, 22, "Done", function()
            f:Hide()
        end)
        doneBtn:SetPoint("BOTTOMRIGHT", -14, 10)

        local openMgrBtn = CreateSmallButton(f, 150, 22, "Open Offenders List", function()
            UI.OpenOffendersManager(f.db)
        end)
        openMgrBtn:SetPoint("BOTTOMLEFT", 14, 10)

        endOfRunFrame = f
    end

    endOfRunFrame.db = db
    endOfRunFrame.subtitleText:SetText(string.format(
        "%sDungeon:|r %s — Review players with current or past offenses. Decide whether to keep, avoid, add a note, mark as non-offender (3-week cleanup), or mark for next auto-cleanup if you would group again.",
        HEX_GOLD,
        runData.dungeon or "Dungeon Run"
    ))

    for _, r in ipairs(eorRowPool) do
        r:Hide()
    end

    local yOffset = 0
    for i, p in ipairs(runData.participants) do
        local rec = db.players[p.normName]
        local row = eorRowPool[i]
        if not row then
            row = CreateFrame("Frame", nil, endOfRunFrame.content, "BackdropTemplate")
            row:SetSize(585, 68)
            row:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true,
                tileSize = 8,
                edgeSize = 8,
                insets = { left = 2, right = 2, top = 2, bottom = 2 },
            })
            row:SetBackdropColor(0.07, 0.04, 0.11, 0.92)
            row:SetBackdropBorderColor(0.45, 0.18, 0.72, 0.85)

            row.nameLine = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            row.nameLine:SetPoint("TOPLEFT", 8, -6)
            row.nameLine:SetPoint("TOPRIGHT", -8, -6)
            row.nameLine:SetJustifyH("LEFT")

            row.infoLine = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.infoLine:SetPoint("TOPLEFT", 8, -23)
            row.infoLine:SetPoint("TOPRIGHT", -8, -23)
            row.infoLine:SetJustifyH("LEFT")

            row.keepBtn = CreateSmallButton(row, 82, 20, "Keep Flagged", nil)
            row.keepBtn:SetPoint("BOTTOMLEFT", 8, 6)

            row.noteBtn = CreateSmallButton(row, 68, 20, "Add Note", nil)
            row.noteBtn:SetPoint("LEFT", row.keepBtn, "RIGHT", 4, 0)

            row.avoidBtn = CreateSmallButton(row, 80, 20, "Avoid Player", nil)
            row.avoidBtn:SetPoint("LEFT", row.noteBtn, "RIGHT", 4, 0)

            row.nonOffBtn = CreateSmallButton(row, 114, 20, "Non-Offender (3w)", nil)
            row.nonOffBtn:SetPoint("LEFT", row.avoidBtn, "RIGHT", 4, 0)

            row.groupAgainBtn = CreateSmallButton(row, 118, 20, "Group Again (Clean)", nil)
            row.groupAgainBtn:SetPoint("LEFT", row.nonOffBtn, "RIGHT", 4, 0)

            row.bypassBtn = CreateSmallButton(row, 70, 20, "Bypass", nil)
            row.bypassBtn:SetPoint("LEFT", row.groupAgainBtn, "RIGHT", 4, 0)

            eorRowPool[i] = row
        end

        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -yOffset)

        local statusTag = ""
        if p.offensesThisRun > 0 then
            statusTag = HEX_RED .. string.format("[+%d this run]|r ", p.offensesThisRun)
        else
            statusTag = HEX_NEON .. "[Clean this run — prior record]|r "
        end
        row.nameLine:SetText(string.format(
            "%s%s|r (%s)  %s%s",
            ns.GetClassColorHex(p.classFile),
            p.shortName or p.normName,
            p.className or "Unknown",
            statusTag,
            (rec and rec.cleanRunCleanup) and (HEX_GOLD .. "[Marked for Cleanup]|r") or ""
        ))
        row.infoLine:SetText(string.format(
            "%sTotal Flags:|r %d — %s",
            HEX_GOLD,
            rec and (rec.mismatchCount or 0) or 0,
            rec and ns.GetPlayerGrievanceSummary(rec) or "Prior offenses"
        ))

        row.keepBtn:SetScript("OnClick", function()
            local r = EnsurePlayerRecord(db, p.normName, p.shortName, p.classFile, p.className)
            r.nonOffender = false
            r.cleanRunCleanup = false
            UI.OpenEndOfRunWindow(db, runData)
            UI.RefreshOffendersList(db)
        end)
        row.noteBtn:SetScript("OnClick", function()
            UI.OpenNoteDialog(db, p.normName, p, function()
                UI.OpenEndOfRunWindow(db, runData)
            end)
        end)
        row.avoidBtn:SetScript("OnClick", function()
            local r = EnsurePlayerRecord(db, p.normName, p.shortName, p.classFile, p.className)
            r.avoided = true
            r.nonOffender = false
            r.cleanRunCleanup = false
            UI.OpenEndOfRunWindow(db, runData)
            UI.RefreshOffendersList(db)
        end)
        row.nonOffBtn:SetScript("OnClick", function()
            local r = EnsurePlayerRecord(db, p.normName, p.shortName, p.classFile, p.className)
            r.nonOffender = true
            r.avoided = false
            r.cleanRunCleanup = false
            if not r.lastOffenseAt or r.lastOffenseAt == 0 then
                r.lastOffenseAt = r.lastSeen or time()
            end
            UI.OpenEndOfRunWindow(db, runData)
            UI.RefreshOffendersList(db)
        end)
        row.groupAgainBtn:SetScript("OnClick", function()
            local r = EnsurePlayerRecord(db, p.normName, p.shortName, p.classFile, p.className)
            r.cleanRunCleanup = true
            r.avoided = false
            UI.OpenEndOfRunWindow(db, runData)
            UI.RefreshOffendersList(db)
        end)
        row.bypassBtn:SetScript("OnClick", function()
            local r = EnsurePlayerRecord(db, p.normName, p.shortName, p.classFile, p.className)
            r.bypassAlerts = not r.bypassAlerts
            UI.OpenEndOfRunWindow(db, runData)
            UI.RefreshOffendersList(db)
        end)

        row:Show()
        yOffset = yOffset + 72
    end

    endOfRunFrame.content:SetHeight(math.max(250, yOffset + 10))
    endOfRunFrame:Show()
end

function UI.OpenStorageAlertDialog(db, estMB)
    if not storageAlertFrame then
        local f = CreateThemedDialog("LootTrackerStorageAlert", 430, 175, "Storage Size Warning")
        f:SetFrameStrata("FULLSCREEN_DIALOG")

        local body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        body:SetPoint("TOPLEFT", 14, -40)
        body:SetPoint("TOPRIGHT", -14, -40)
        body:SetJustifyH("LEFT")
        body:SetWordWrap(true)
        f.bodyText = body

        local enableBtn = CreateSmallButton(f, 155, 22, "Enable Auto-Cleanup", function()
            f.db.autoCleanupEnabled = true
            local removed = ns.RunAutoCleanup(f.db, time(), true)
            f:Hide()
            UI.RefreshOffendersList(f.db)
            UI.PrintSystem(string.format("Auto-Cleanup enabled (%d-day limit). Removed %d record(s).", f.db.autoCleanupDays or 90, removed))
        end)
        enableBtn:SetPoint("BOTTOMLEFT", 14, 12)

        local cfgBtn = CreateSmallButton(f, 115, 22, "Open Settings", function()
            f:Hide()
            UI.OpenSettings()
        end)
        cfgBtn:SetPoint("LEFT", enableBtn, "RIGHT", 8, 0)

        local dismissBtn = CreateSmallButton(f, 85, 22, "Dismiss", function()
            f:Hide()
        end)
        dismissBtn:SetPoint("BOTTOMRIGHT", -14, 12)

        storageAlertFrame = f
    end

    storageAlertFrame.db = db
    storageAlertFrame.bodyText:SetText(string.format(
        "LootTracker estimates ~%.1f MB of stored offender data (threshold: %d MB).\nWould you like to enable daily Auto-Cleanup to limit stored offenders to %d days (customizable in Settings)?",
        estMB,
        tonumber(db.storageAlertMB) or 100,
        tonumber(db.autoCleanupDays) or 90
    ))
    storageAlertFrame:Show()
end
