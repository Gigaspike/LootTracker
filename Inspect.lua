local _, ns = ...

local Inspect = {}
ns.Inspect = Inspect

local CACHE_TTL_SECONDS = 45
local INSPECT_TIMEOUT_SECONDS = 1.25
local THROTTLE_SECONDS = 1.6

local cacheByGUID = {}
local pendingInspect = nil
local lastRequestTime = 0
local waitingCallbacks = {}

local function InferRoleFromSpecAndGear(unit, classFile, equippedLinks)
    local specID = GetInspectSpecialization and GetInspectSpecialization(unit) or 0
    local specName, roleHint

    if specID and specID > 0 then
        local infoFn = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo) or GetSpecializationInfoByID
        if infoFn then
            local _, name, _, _, role = infoFn(specID)
            specName = name
            if role == "HEALER" then
                roleHint = "HEALER"
            elseif role == "TANK" then
                roleHint = "TANK"
            elseif role == "DAMAGER" then
                -- Distinguish caster vs melee/physical if possible via class/spec name.
                if classFile == "MAGE" or classFile == "WARLOCK" or classFile == "PRIEST" then
                    roleHint = "CASTER"
                elseif specName and (specName:lower():find("elemental") or specName:lower():find("balance")) then
                    roleHint = "CASTER"
                else
                    roleHint = "MELEE"
                end
            end
        end
    end

    -- Fallback for Classic-style trees when GetInspectSpecialization returns 0.
    if not roleHint and equippedLinks then
        local totalIntSpi = 0
        local totalStrAgi = 0
        for _, link in pairs(equippedLinks) do
            local stats = ns.ExtractPrimaryStats(link)
            totalIntSpi = totalIntSpi + (stats.INT or 0) + (stats.SPI or 0)
            totalStrAgi = totalStrAgi + (stats.STR or 0) + (stats.AGI or 0)
        end
        if totalIntSpi > totalStrAgi * 1.4 and totalIntSpi > 0 then
            roleHint = "CASTER"
        elseif totalStrAgi > 0 then
            roleHint = "MELEE"
        end
    end

    return specID, specName, roleHint
end

local function CaptureUnitInspectData(unit, guid)
    local _, classFile = UnitClass(unit)
    local equippedIDs = {}
    local equippedLinks = {}

    for slot = 1, 18 do
        local itemID = GetInventoryItemID and GetInventoryItemID(unit, slot) or nil
        local itemLink = GetInventoryItemLink and GetInventoryItemLink(unit, slot) or nil
        if itemID then
            equippedIDs[slot] = itemID
        end
        if itemLink then
            equippedLinks[slot] = itemLink
        end
    end

    local specID, specName, roleHint = InferRoleFromSpecAndGear(unit, classFile, equippedLinks)

    local data = {
        guid = guid,
        timestamp = GetTime(),
        specID = specID,
        specName = specName,
        roleHint = roleHint,
        equippedIDs = equippedIDs,
        equippedLinks = equippedLinks,
    }
    cacheByGUID[guid] = data
    return data
end

local function FlushCallbacksForGUID(guid, data)
    local list = waitingCallbacks[guid]
    if not list then
        return
    end
    waitingCallbacks[guid] = nil
    for _, cb in ipairs(list) do
        cb(data)
    end
end

function Inspect.GetCached(guid)
    if not guid then
        return nil, false
    end
    local entry = cacheByGUID[guid]
    if not entry then
        return nil, false
    end
    local isFresh = (GetTime() - entry.timestamp) <= CACHE_TTL_SECONDS
    return entry, isFresh
end

function Inspect.CanQueryUnit(unit)
    if not unit or not UnitExists(unit) or not UnitIsConnected(unit) then
        return false
    end
    if InspectFrame and InspectFrame:IsShown() then
        return false
    end
    if CanInspect and not CanInspect(unit) then
        return false
    end
    if CheckInteractDistance and not CheckInteractDistance(unit, 1) then
        return false
    end
    return true
end

function Inspect.Request(unit, callback)
    if not unit or not UnitExists(unit) then
        if callback then callback(nil) end
        return
    end

    local guid = UnitGUID(unit)
    if not ns.IsAccessible(guid) or not guid then
        if callback then callback(nil) end
        return
    end

    local cached, isFresh = Inspect.GetCached(guid)
    if cached and isFresh then
        if callback then callback(cached) end
        return
    end

    if not Inspect.CanQueryUnit(unit) or not NotifyInspect then
        -- Return stale cache if we have one from earlier in the dungeon, else nil.
        if callback then callback(cached) end
        return
    end

    local now = GetTime()
    if pendingInspect or (now - lastRequestTime) < THROTTLE_SECONDS then
        if callback then callback(cached) end
        return
    end

    if callback then
        waitingCallbacks[guid] = waitingCallbacks[guid] or {}
        table.insert(waitingCallbacks[guid], callback)
    end

    pendingInspect = {
        unit = unit,
        guid = guid,
        startedAt = now,
    }
    lastRequestTime = now
    NotifyInspect(unit)

    if C_Timer and C_Timer.After then
        C_Timer.After(INSPECT_TIMEOUT_SECONDS, function()
            if pendingInspect and pendingInspect.guid == guid then
                pendingInspect = nil
                local fallback = cacheByGUID[guid]
                FlushCallbacksForGUID(guid, fallback)
            end
        end)
    end
end

function Inspect.OnInspectReady(inspecteeGUID)
    if not pendingInspect then
        return
    end
    if not ns.IsAccessible(inspecteeGUID) then
        return
    end
    if inspecteeGUID ~= pendingInspect.guid then
        return
    end

    local unit = pendingInspect.unit
    local guid = pendingInspect.guid
    pendingInspect = nil

    if not unit or not UnitExists(unit) or UnitGUID(unit) ~= guid then
        FlushCallbacksForGUID(guid, cacheByGUID[guid])
        return
    end

    local data = CaptureUnitInspectData(unit, guid)
    if ClearInspectPlayer and (not InspectFrame or not InspectFrame:IsShown()) then
        ClearInspectPlayer()
    end
    FlushCallbacksForGUID(guid, data)
end

-- Opportunistically refreshes one nearby party member's inspect cache so gear/spec are ready before drops.
function Inspect.WarmGroupCache(groupUnits)
    if pendingInspect or (GetTime() - lastRequestTime) < 4.0 then
        return
    end
    for _, unit in ipairs(groupUnits) do
        if UnitExists(unit) and not UnitIsUnit(unit, "player") then
            local guid = UnitGUID(unit)
            if ns.IsAccessible(guid) and guid then
                local _, isFresh = Inspect.GetCached(guid)
                if not isFresh and Inspect.CanQueryUnit(unit) then
                    Inspect.Request(unit, nil)
                    return
                end
            end
        end
    end
end

function Inspect.ClearSessionCache()
    cacheByGUID = {}
    pendingInspect = nil
    waitingCallbacks = {}
end
