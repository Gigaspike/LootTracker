local _, ns = ...

local UI = {}
ns.UI = UI

local alertFrame = nil
local minimapButton = nil
local hideTimer = nil
local settingsCategory = nil
local lastAlertPayload = nil

-- Color palette: Black, Purple, Gold, Neon Green
local COLOR_BG = { 0.03, 0.03, 0.05, 0.95 }
local COLOR_HEADER = { 0.16, 0.05, 0.28, 0.92 }
local COLOR_BORDER = { 0.58, 0.22, 0.92, 1.0 }
local COLOR_DIVIDER = { 0.45, 0.16, 0.72, 0.85 }

local HEX_GOLD = "|cffffd700"
local HEX_NEON = "|cff39ff14"
local HEX_PURPLE = "|cffb565ff"
local HEX_MUTED = "|cff9e95ad"

function UI.SetItemLinkButton(button, label, itemLink, displayText)
    if not button.itemLinkHandlersSet then
        button:SetScript("OnEnter", function(self)
            if self.itemLink and self.itemLink:find("|Hitem:", 1, true) then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink(self.itemLink)
                GameTooltip:Show()
            end
        end)
        button:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
        button:SetScript("OnClick", function(self)
            local insertLink = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
            if self.itemLink and self.itemLink:find("|Hitem:", 1, true)
                and IsModifiedClick and IsModifiedClick("CHATLINK") and insertLink then
                insertLink(self.itemLink)
            end
        end)
        button.itemLinkHandlersSet = true
    end
    button.itemLink = itemLink
    label:SetText(displayText or itemLink or "[Item]")
end

local function PrintChat(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(msg)
    else
        print(msg)
    end
end

function UI.PrintSystem(msg)
    PrintChat(HEX_PURPLE .. "[LootTracker]|r " .. msg)
end

function UI.PrintHardAlert(playerName, className, itemLink, reasonsText, totalCount)
    PrintChat(string.format(
        '|cffff3333[LootTracker] "%s", "%s" Needed on %s!!! (%s) [Flagged: %d]|r',
        playerName,
        className,
        itemLink or "[Unknown Item]",
        reasonsText,
        totalCount or 1
    ))
end

function UI.PrintSoftWarning(playerName, className, itemLink, warningsText)
    PrintChat(string.format(
        '|cffffff00[LootTracker - Warning] "%s", "%s" Needed on %s — %s|r',
        playerName,
        className,
        itemLink or "[Unknown Item]",
        warningsText
    ))
end

function UI.PrintRepeatOffender(playerName, className, totalCount, grievance, isAvoided)
    local tag = isAvoided and "Avoided Player" or "Repeat Offender"
    local detail = (grievance and grievance ~= "") and (" — Grievance: " .. grievance) or ""
    PrintChat(string.format(
        '|cffff5500[LootTracker - %s] ALERT: "%s" (%s) is in your group (Flagged %d time(s))%s|r',
        tag,
        playerName,
        className or "Unknown",
        totalCount or 0,
        detail
    ))
end

function UI.PrintPartyLeaveNotice(normName, shortName, classFile, className)
    local classColor = ns.GetClassColorHex(classFile)
    local safeNorm = (normName or "Unknown"):gsub(":", "")
    local safeShort = (shortName or normName or "Unknown"):gsub(":", "")
    local safeClassFile = (classFile or "WARRIOR"):gsub(":", "")
    local safeClassName = (className or "Unknown"):gsub(":", "")

    local addLink = string.format(
        "%s|Haddon:LootTracker:add:%s:%s:%s:%s|h[Add Offender]|h|r",
        HEX_GOLD, safeNorm, safeShort, safeClassFile, safeClassName
    )
    local avoidLink = string.format(
        "|cffff4444|Haddon:LootTracker:avoid:%s:%s:%s:%s|h[Avoid / Block]|h|r",
        safeNorm, safeShort, safeClassFile, safeClassName
    )

    PrintChat(string.format(
        "%s[LootTracker]|r %s%s|r (%s) left the party.  %s  %s",
        HEX_PURPLE,
        classColor,
        shortName or normName or "Unknown",
        className or "Unknown",
        addLink,
        avoidLink
    ))
end

function UI.InitHyperlinkHandler(db)
    local function HandleLink(link)
        if type(link) ~= "string" then
            return
        end
        local linkType, targetAddon, action, normName, shortName, classFile, className = strsplit(":", link)
        if linkType ~= "addon" or targetAddon ~= "LootTracker" or not normName then
            return
        end
        if action == "add" then
            UI.OpenNoteDialog(db, normName, {
                shortName = shortName,
                classFile = classFile,
                className = className,
                avoided = false,
            }, function(rec)
                rec.mismatchCount = math.max(1, rec.mismatchCount or 0)
                if (rec.unusableCount or 0) == 0 and (rec.duplicateCount or 0) == 0 and (rec.excessiveCount or 0) == 0 then
                    rec.unusableCount = 1
                end
                rec.lastSeen = time()
                rec.lastOffenseAt = time()
                rec.nonOffender = false
                rec.cleanRunCleanup = false
                UI.PrintSystem("Updated offender record for " .. (shortName or normName))
            end)
        elseif action == "avoid" then
            UI.OpenNoteDialog(db, normName, {
                shortName = shortName,
                classFile = classFile,
                className = className,
                avoided = true,
            }, function(rec)
                rec.avoided = true
                rec.nonOffender = false
                rec.cleanRunCleanup = false
                rec.lastSeen = time()
                UI.PrintSystem("Marked " .. (shortName or normName) .. " as Avoided for future runs.")
            end)
        end
    end

    if type(SetItemRef) == "function" then
        hooksecurefunc("SetItemRef", function(link)
            HandleLink(link)
        end)
    elseif EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("SetItemRef", function(_, link)
            HandleLink(link)
        end, "LootTrackerHyperlinks")
    end
end

local function ApplyPopupPosition(frame, db)
    local pos = (db and type(db.popupPosition) == "table") and db.popupPosition or ns.DEFAULTS.popupPosition
    frame:ClearAllPoints()
    frame:SetPoint(
        type(pos.point) == "string" and pos.point or "CENTER",
        UIParent,
        type(pos.relativePoint) == "string" and pos.relativePoint or "CENTER",
        tonumber(pos.x) or 220,
        tonumber(pos.y) or 40
    )
end

function UI.ResetPopupPosition(db)
    db.popupPosition = {
        point = ns.DEFAULTS.popupPosition.point,
        relativePoint = ns.DEFAULTS.popupPosition.relativePoint,
        x = ns.DEFAULTS.popupPosition.x,
        y = ns.DEFAULTS.popupPosition.y,
    }
    if alertFrame then
        ApplyPopupPosition(alertFrame, db)
    end
end

local function BuildOffendersLines(db, includeLastItem)
    local entries = {}
    for _, record in pairs((db and db.players) or {}) do
        if ns.MatchesOffenderFilter(record, nil, "ALL") then
            entries[#entries + 1] = record
        end
    end
    table.sort(entries, function(a, b)
        return (a.mismatchCount or 0) > (b.mismatchCount or 0)
    end)

    if #entries == 0 then
        return HEX_MUTED .. "No previous offenders recorded yet.|r"
    end

    local lines = {}
    local threshold = (db and db.ninjaFlagThreshold) or 2
    for _, rec in ipairs(entries) do
        local classColor = ns.GetClassColorHex(rec.classFile)
        local badge = ""
        if rec.avoided then
            badge = "|cffff4444[AVOIDED]|r "
        elseif (rec.mismatchCount or 0) >= threshold then
            badge = HEX_GOLD .. "[FLAGGED]|r "
        end
        local comment = ns.FormatOffenderComment(rec)
        local line = string.format(
            "%s%s%s|r (%s) — %s%s|r",
            badge,
            classColor,
            rec.shortName or rec.name or "Unknown",
            rec.className or "Unknown",
            HEX_NEON,
            comment
        )
        if includeLastItem and rec.history and rec.history[#rec.history] then
            local last = rec.history[#rec.history]
            line = line .. string.format("\n   %sLast:|r %s", HEX_MUTED, last.itemLink or "")
        end
        lines[#lines + 1] = line
    end

    return table.concat(lines, "\n")
end

function UI.StyleThemedFrame(f)
    f:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 16,
        edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(COLOR_BG[1], COLOR_BG[2], COLOR_BG[3], COLOR_BG[4])
    f:SetBackdropBorderColor(COLOR_BORDER[1], COLOR_BORDER[2], COLOR_BORDER[3], COLOR_BORDER[4])
end

function UI.RefreshOffendersList(db)
    if alertFrame and alertFrame.offendersText then
        local text = BuildOffendersLines(db, false)
        alertFrame.offendersText:SetText(text)
        local h = alertFrame.offendersText:GetStringHeight() or 80
        alertFrame.offendersContent:SetHeight(math.max(92, h + 10))
    end
    if UI.RefreshManagerIfOpen then
        UI.RefreshManagerIfOpen(db)
    end
end

function UI.InitPopup(db)
    if alertFrame then
        ApplyPopupPosition(alertFrame, db)
        return alertFrame
    end

    local f = CreateFrame("Frame", "LootTrackerAlertFrame", UIParent, "BackdropTemplate")
    f:SetSize(390, 305)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    UI.StyleThemedFrame(f)

    f:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relativePoint, x, y = self:GetPoint()
        db.popupPosition = {
            point = point or "CENTER",
            relativePoint = relativePoint or "CENTER",
            x = math.floor((x or 0) + 0.5),
            y = math.floor((y or 0) + 0.5),
        }
    end)

    -- Purple top header bar
    local headerBg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    headerBg:SetPoint("TOPLEFT", 4, -4)
    headerBg:SetPoint("TOPRIGHT", -4, -4)
    headerBg:SetHeight(28)
    headerBg:SetColorTexture(COLOR_HEADER[1], COLOR_HEADER[2], COLOR_HEADER[3], COLOR_HEADER[4])

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", -2, -2)
    closeBtn:SetScript("OnClick", function()
        f:Hide()
    end)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText(HEX_GOLD .. "LootTracker Alert|r")
    f.titleText = title

    local dragHint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dragHint:SetPoint("LEFT", title, "RIGHT", 8, 0)
    dragHint:SetText(HEX_MUTED .. "(Drag to move)|r")

    local headline = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    headline:SetPoint("TOPLEFT", 12, -38)
    headline:SetPoint("TOPRIGHT", -16, -38)
    headline:SetJustifyH("LEFT")
    headline:SetWordWrap(true)
    headline:SetText(HEX_NEON .. "Monitoring dungeon Need rolls. No active alert right now.|r")
    f.headlineText = headline

    local playerText = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    playerText:SetPoint("TOPLEFT", headline, "BOTTOMLEFT", 0, -6)
    playerText:SetPoint("TOPRIGHT", -12, -68)
    playerText:SetJustifyH("LEFT")
    playerText:SetText("")
    f.playerText = playerText

    local itemBtn = CreateFrame("Button", nil, f)
    itemBtn:SetPoint("TOPLEFT", playerText, "BOTTOMLEFT", 0, -6)
    itemBtn:SetSize(360, 26)
    itemBtn:EnableMouse(true)

    local icon = itemBtn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(22, 22)
    icon:SetPoint("LEFT", 0, 0)
    icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    f.itemIcon = icon

    local itemLabel = itemBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    itemLabel:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    itemLabel:SetPoint("RIGHT", itemBtn, "RIGHT", 0, 0)
    itemLabel:SetJustifyH("LEFT")
    itemLabel:SetText(HEX_MUTED .. "No recent flagged item|r")
    f.itemLabel = itemLabel

    f.itemBtn = itemBtn

    local reasonText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    reasonText:SetPoint("TOPLEFT", itemBtn, "BOTTOMLEFT", 0, -4)
    reasonText:SetPoint("TOPRIGHT", -12, -135)
    reasonText:SetHeight(26)
    reasonText:SetJustifyH("LEFT")
    reasonText:SetJustifyV("TOP")
    reasonText:SetWordWrap(true)
    reasonText:SetText("")
    f.reasonText = reasonText

    -- Purple divider between active alert and Previous Offenders list
    local divider = f:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("TOPLEFT", 10, -156)
    divider:SetPoint("TOPRIGHT", -10, -156)
    divider:SetHeight(1)
    divider:SetColorTexture(COLOR_DIVIDER[1], COLOR_DIVIDER[2], COLOR_DIVIDER[3], COLOR_DIVIDER[4])

    local offendersTitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    offendersTitle:SetPoint("TOPLEFT", 12, -163)
    offendersTitle:SetText(HEX_GOLD .. "Previous Offenders|r " .. HEX_PURPLE .. "(Saved)|r")

    local scrollFrame = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", 12, -180)
    scrollFrame:SetPoint("BOTTOMRIGHT", -30, 34)

    local content = CreateFrame("Frame", nil, scrollFrame)
    content:SetSize(338, 92)
    scrollFrame:SetScrollChild(content)

    local offendersText = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    offendersText:SetPoint("TOPLEFT", 2, -2)
    offendersText:SetWidth(334)
    offendersText:SetJustifyH("LEFT")
    offendersText:SetJustifyV("TOP")
    offendersText:SetWordWrap(true)
    offendersText:SetSpacing(3)
    f.offendersContent = content
    f.offendersText = offendersText

    -- Compact bottom action buttons
    local settingsBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    settingsBtn:SetSize(78, 20)
    settingsBtn:SetPoint("BOTTOMLEFT", 12, 8)
    settingsBtn:SetText("Settings")
    settingsBtn:SetScript("OnClick", function()
        UI.OpenSettings()
    end)

    local offendersBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    offendersBtn:SetSize(118, 20)
    offendersBtn:SetPoint("LEFT", settingsBtn, "RIGHT", 6, 0)
    offendersBtn:SetText("Offenders Manager")
    offendersBtn:SetScript("OnClick", function()
        UI.OpenOffendersManager(db)
    end)

    local cleanupBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    cleanupBtn:SetSize(94, 20)
    cleanupBtn:SetPoint("LEFT", offendersBtn, "RIGHT", 6, 0)
    cleanupBtn:SetText("Cleanup Old")
    cleanupBtn:SetScript("OnClick", function()
        local cleanupDays = tonumber(db.autoCleanupDays) or 90
        local removed = ns.RunAgeBasedCleanup(db, time())
        UI.RefreshOffendersList(db)
        UI.PrintSystem(string.format(
            "Age-based cleanup complete. Removed %d record(s) older than %d days.",
            removed,
            cleanupDays
        ))
    end)

    f:Hide()
    ApplyPopupPosition(f, db)
    alertFrame = f
    UI.RefreshOffendersList(db)
    return f
end

local function ApplyPayloadToPopup(f, payload)
    local classColor = ns.GetClassColorHex(payload.classFile)
    f.titleText:SetText(payload.title or (HEX_GOLD .. "LootTracker Alert|r"))
    f.headlineText:SetText(HEX_NEON .. (payload.headline or "Heads up: this player needed on loot not specifically usable for their class.") .. "|r")
    f.playerText:SetText(string.format(
        "%sPlayer:|r %s%s|r (%s)  %s[Flagged: %d]|r",
        HEX_GOLD,
        classColor,
        payload.shortName or payload.playerName or "Unknown",
        payload.className or "Unknown",
        HEX_GOLD,
        payload.totalCount or 0
    ))

    if payload.itemIcon then
        f.itemIcon:SetTexture(payload.itemIcon)
    else
        f.itemIcon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    end

    UI.SetItemLinkButton(
        f.itemBtn,
        f.itemLabel,
        payload.safeHyperlink,
        payload.itemLink or (HEX_MUTED .. "[No Item]|r")
    )
    f.reasonText:SetText(HEX_GOLD .. "Reason:|r " .. (payload.reasonText or ""))
end

function UI.ShowAlertPopup(db, payload)
    local f = UI.InitPopup(db)
    if payload then
        lastAlertPayload = payload
        ApplyPayloadToPopup(f, payload)
    end
    UI.RefreshOffendersList(db)

    if not db.showPopup then
        return
    end

    f:Show()

    if hideTimer then
        hideTimer:Cancel()
        hideTimer = nil
    end
    local autoHide = tonumber(db.popupAutoHideSeconds) or 0
    if autoHide > 0 and C_Timer and C_Timer.NewTimer then
        hideTimer = C_Timer.NewTimer(autoHide, function()
            if alertFrame and alertFrame:IsShown() then
                alertFrame:Hide()
            end
            hideTimer = nil
        end)
    end
end

function UI.TogglePopup(db)
    local f = UI.InitPopup(db)
    if f:IsShown() then
        f:Hide()
        return
    end
    if lastAlertPayload then
        ApplyPayloadToPopup(f, lastAlertPayload)
    end
    UI.RefreshOffendersList(db)
    f:Show()
end

local function PositionMinimapButton(btn, angleDeg)
    local rad = math.rad(angleDeg or 210)
    local radius = (Minimap and Minimap:GetWidth() and (Minimap:GetWidth() / 2 + 8)) or 80
    local x = math.cos(rad) * radius
    local y = math.sin(rad) * radius
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

function UI.UpdateMinimapVisibility(db)
    if not minimapButton then
        return
    end
    if db and db.showMinimapButton then
        minimapButton:Show()
    else
        minimapButton:Hide()
    end
end

function UI.InitMinimapButton(db)
    if not Minimap then
        return
    end
    if minimapButton then
        PositionMinimapButton(minimapButton, db.minimapAngle)
        UI.UpdateMinimapVisibility(db)
        return minimapButton
    end

    local btn = CreateFrame("Button", "LootTrackerMinimapButton", Minimap)
    btn:SetSize(30, 30)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(26, 26)
    icon:SetPoint("CENTER", 0, 0)
    icon:SetTexture("Interface\\AddOns\\LootTracker\\Textures\\MinimapIcon")

    btn:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            UI.OpenSettings()
        else
            UI.TogglePopup(db)
        end
    end)

    btn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = UIParent:GetEffectiveScale() or 1
            if mx and my and cx and cy then
                cx, cy = cx / scale, cy / scale
                local angle = (math.atan2 and math.deg(math.atan2(cy - my, cx - mx))) or (atan2 and atan2(cy - my, cx - mx)) or 210
                db.minimapAngle = angle
                PositionMinimapButton(self, angle)
            end
        end)
    end)

    btn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(HEX_GOLD .. "LootTracker|r " .. HEX_PURPLE .. "v" .. ns.ADDON_VERSION .. "|r")
        GameTooltip:AddLine(HEX_NEON .. "Left-Click:|r Toggle Alert Window", 1, 1, 1)
        GameTooltip:AddLine(HEX_NEON .. "Right-Click:|r Open Settings", 1, 1, 1)
        GameTooltip:AddLine(HEX_MUTED .. "Drag:|r Move Minimap Icon", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)

    btn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    minimapButton = btn
    PositionMinimapButton(btn, db.minimapAngle)
    UI.UpdateMinimapVisibility(db)
    return btn
end

function UI.InitSettings(db)
    if not Settings or not Settings.RegisterVerticalLayoutCategory then
        return
    end

    local category = Settings.RegisterVerticalLayoutCategory("LootTracker")
    settingsCategory = category

    local createCheckbox = Settings.CreateCheckbox or Settings.CreateCheckBox

    local function AddCheckbox(key, name, tooltip, defaultVal, onChange)
        local setting = Settings.RegisterAddOnSetting(
            category,
            "LootTracker_" .. key,
            key,
            db,
            "boolean",
            name,
            defaultVal
        )
        if onChange and setting and setting.SetValueChangedCallback then
            setting:SetValueChangedCallback(onChange)
        end
        if createCheckbox then
            createCheckbox(category, setting, tooltip)
        end
    end

    local function AddSlider(key, name, tooltip, minVal, maxVal, stepVal, defaultVal, formatter)
        local setting = Settings.RegisterAddOnSetting(
            category,
            "LootTracker_" .. key,
            key,
            db,
            "number",
            name,
            defaultVal
        )
        if Settings.CreateSlider and Settings.CreateSliderOptions then
            local options = Settings.CreateSliderOptions(minVal, maxVal, stepVal)
            if formatter and MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label then
                options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, formatter)
            end
            Settings.CreateSlider(category, setting, options, tooltip)
        end
    end

    AddCheckbox("enabled", "Enable LootTracker", "Enable or disable Need-roll monitoring in dungeons.", true)
    AddCheckbox("showPopup", "Show Alert Popup Window", "Show the movable popup window when an out-of-place Need roll is detected.", true)
    AddCheckbox("showChatAlerts", "Show Chat Alerts", "Print red and yellow Need-roll alerts to your local chat window.", true)
    AddCheckbox("showMinimapButton", "Show Minimap Button", "Show or hide the LootTracker minimap button.", true, function()
        UI.UpdateMinimapVisibility(db)
    end)
    AddCheckbox("onlyBoEForValue", "Value Alert for BoE Items Only", "Only check the gold value threshold on Bind-on-Equip items (uncheck to check vendor/AH value on all drops).", true)
    AddCheckbox("trackInRaids", "Also Track in Raids", "Monitor Need rolls inside raids in addition to 5-player dungeons.", false)
    AddCheckbox("autoCleanupEnabled", "Enable Daily Auto-Cleanup", "Off by default. When enabled, runs once per day to remove records older than your retention window, 3-week non-offenders, and clean-run players.", false)

    AddSlider(
        "autoCleanupDays",
        "Auto-Cleanup Retention (Days)",
        "Remove offender records older than this many days when Auto-Cleanup runs (90 days = 3 months).",
        30, 365, 5, 90,
        function(val) return tostring(val) .. " days" end
    )

    AddSlider(
        "storageAlertMB",
        "Storage Alert Threshold (MB)",
        "Warn and prompt to enable Auto-Cleanup when estimated database size exceeds this threshold (default 100 MB; lower recommended for fast load times).",
        1, 200, 1, 100,
        function(val) return tostring(val) .. " MB" end
    )

    AddSlider(
        "valueThresholdSilver",
        "Item Value Alert Threshold",
        "Alert in chat when a Needed item's vendor or Auctionator/TSM price meets or exceeds this value (0 = disabled, 100 = 1g).",
        0, 2000, 10, 100,
        function(val)
            if val <= 0 then
                return "Off"
            end
            return ns.FormatMoneyText(val * 100)
        end
    )

    AddSlider(
        "streakThreshold",
        "Consecutive Need Streak Threshold",
        "Warn when a player selects Need on this many items in a row during a dungeon.",
        2, 5, 1, 2,
        function(val) return tostring(val) .. " items" end
    )

    AddSlider(
        "ninjaFlagThreshold",
        "Repeat-Offender Flag Threshold",
        "Number of mismatched Need rolls before a player is flagged as a repeat offender for future dungeon warnings.",
        1, 10, 1, 2,
        function(val) return tostring(val) .. " flags" end
    )

    AddSlider(
        "popupAutoHideSeconds",
        "Auto-Hide Popup (Seconds)",
        "Automatically hide the popup window after N seconds (0 = stay open until closed).",
        0, 30, 1, 0,
        function(val)
            if val <= 0 then return "Stay Open" end
            return tostring(val) .. "s"
        end
    )

    Settings.RegisterAddOnCategory(category)
end

function UI.OpenSettings()
    if InCombatLockdown and InCombatLockdown() then
        UI.PrintSystem("Cannot open Blizzard Settings while in combat. Use /lt value <amount> or wait until combat ends.")
        return
    end
    if settingsCategory and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(settingsCategory:GetID())
    else
        UI.PrintSystem("Open Game Menu -> Options -> AddOns -> LootTracker to configure settings.")
    end
end
