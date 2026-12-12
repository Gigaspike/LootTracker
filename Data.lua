local _, ns = ...

ns.ADDON_VERSION = "1.2.3"

ns.DEFAULTS = {
    schemaVersion = 3,
    enabled = true,
    showPopup = true,
    showChatAlerts = true,
    showMinimapButton = true,
    minimapAngle = 210,
    onlyBoEForValue = true,
    valueThresholdSilver = 100, -- 100 silver = 1 gold
    streakThreshold = 2,
    ninjaFlagThreshold = 2,
    popupAutoHideSeconds = 0,
    trackInRaids = false,
    autoCleanupEnabled = false, -- Off by default
    autoCleanupDays = 90,       -- 3 months default
    probationDays = 21,         -- 3 weeks non-offender probation
    lastAutoCleanupAt = 0,
    storageAlertMB = 100,       -- Default 100 MB prompt threshold (adjustable)
    lastStorageAlertAt = 0,
    popupPosition = {
        point = "CENTER",
        relativePoint = "CENTER",
        x = 220,
        y = 40,
    },
    players = {},
}

local ItemClass = Enum and Enum.ItemClass or {}
local ArmorSub = Enum and Enum.ItemArmorSubclass or {}
local WeaponSub = Enum and Enum.ItemWeaponSubclass or {}
local ItemBind = Enum and Enum.ItemBind or {}

ns.ITEM_CLASS = {
    WEAPON = ItemClass.Weapon or 2,
    ARMOR = ItemClass.Armor or 4,
}

ns.ARMOR_SUB = {
    MISC = ArmorSub.Generic or ArmorSub.Miscellaneous or 0,
    CLOTH = ArmorSub.Cloth or 1,
    LEATHER = ArmorSub.Leather or 2,
    MAIL = ArmorSub.Mail or 3,
    PLATE = ArmorSub.Plate or 4,
    COSMETIC = ArmorSub.Cosmetic or 5,
    SHIELD = ArmorSub.Shield or 6,
    LIBRAM = ArmorSub.Libram or 7,
    IDOL = ArmorSub.Idol or 8,
    TOTEM = ArmorSub.Totem or 9,
}

ns.ARMOR_NAMES = {
    [ns.ARMOR_SUB.CLOTH] = "Cloth",
    [ns.ARMOR_SUB.LEATHER] = "Leather",
    [ns.ARMOR_SUB.MAIL] = "Mail",
    [ns.ARMOR_SUB.PLATE] = "Plate",
    [ns.ARMOR_SUB.SHIELD] = "Shield",
    [ns.ARMOR_SUB.LIBRAM] = "Libram",
    [ns.ARMOR_SUB.IDOL] = "Idol",
    [ns.ARMOR_SUB.TOTEM] = "Totem",
}

ns.WEAPON_SUB = {
    AXE1H = WeaponSub.Axe1H or 0,
    AXE2H = WeaponSub.Axe2H or 1,
    BOW = WeaponSub.Bows or 2,
    GUN = WeaponSub.Guns or 3,
    MACE1H = WeaponSub.Mace1H or 4,
    MACE2H = WeaponSub.Mace2H or 5,
    POLEARM = WeaponSub.Polearm or 6,
    SWORD1H = WeaponSub.Sword1H or 7,
    SWORD2H = WeaponSub.Sword2H or 8,
    STAFF = WeaponSub.Staff or 10,
    FIST = WeaponSub.Unarmed or WeaponSub.Fist or 13,
    DAGGER = WeaponSub.Dagger or 15,
    THROWN = WeaponSub.Thrown or 16,
    CROSSBOW = WeaponSub.Crossbow or 18,
    WAND = WeaponSub.Wand or 19,
    FISHINGPOLE = WeaponSub.Fishingpole or 20,
}

ns.WEAPON_NAMES = {
    [ns.WEAPON_SUB.AXE1H] = "One-Handed Axe",
    [ns.WEAPON_SUB.AXE2H] = "Two-Handed Axe",
    [ns.WEAPON_SUB.BOW] = "Bow",
    [ns.WEAPON_SUB.GUN] = "Gun",
    [ns.WEAPON_SUB.MACE1H] = "One-Handed Mace",
    [ns.WEAPON_SUB.MACE2H] = "Two-Handed Mace",
    [ns.WEAPON_SUB.POLEARM] = "Polearm",
    [ns.WEAPON_SUB.SWORD1H] = "One-Handed Sword",
    [ns.WEAPON_SUB.SWORD2H] = "Two-Handed Sword",
    [ns.WEAPON_SUB.STAFF] = "Staff",
    [ns.WEAPON_SUB.FIST] = "Fist Weapon",
    [ns.WEAPON_SUB.DAGGER] = "Dagger",
    [ns.WEAPON_SUB.THROWN] = "Thrown",
    [ns.WEAPON_SUB.CROSSBOW] = "Crossbow",
    [ns.WEAPON_SUB.WAND] = "Wand",
    [ns.WEAPON_SUB.FISHINGPOLE] = "Fishing Pole",
}

ns.BIND_ON_EQUIP = ItemBind.OnEquip or 2

-- Equipment slots universal to every class (exempt from armor-tier checks).
ns.UNIVERSAL_EQUIP_LOCS = {
    INVTYPE_CLOAK = true,
    INVTYPE_NECK = true,
    INVTYPE_FINGER = true,
    INVTYPE_TRINKET = true,
    INVTYPE_BODY = true,
    INVTYPE_TABARD = true,
}

-- Slots where a non-unique item can legitimately be equipped twice.
ns.DUAL_EQUIP_LOCS = {
    INVTYPE_FINGER = true,
    INVTYPE_TRINKET = true,
    INVTYPE_WEAPON = true,
}

-- Maps itemEquipLoc to inventory slot IDs for equipped-duplicate and stat checks.
ns.EQUIP_LOC_SLOTS = {
    INVTYPE_HEAD = { 1 },
    INVTYPE_NECK = { 2 },
    INVTYPE_SHOULDER = { 3 },
    INVTYPE_BODY = { 4 },
    INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 },
    INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 },
    INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_SHIELD = { 17 },
    INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 },
    INVTYPE_RANGEDRIGHT = { 18 },
    INVTYPE_THROWN = { 18 },
    INVTYPE_RELIC = { 18 },
    INVTYPE_TABARD = { 19 },
}

local W = ns.WEAPON_SUB
local A = ns.ARMOR_SUB

-- Standard WoW: Forever class proficiencies (includes Druid Polearms).
ns.CLASS_RULES = {
    WARRIOR = {
        primaryArmor = function(level)
            return (level >= 40) and A.PLATE or A.MAIL
        end,
        maxArmor = A.PLATE,
        canWearPlateAt40 = true,
        canUseShield = true,
        canUseHoldable = false,
        allowLowerTierSoftCheck = function(armorSub, level)
            -- At 40+, Mail can be a soft-check; Leather/Cloth are out of place.
            if level >= 40 then
                return armorSub == A.MAIL
            end
            -- Below 40, Mail is primary; Leather can be a soft-check.
            return armorSub == A.LEATHER
        end,
        weapons = {
            [W.AXE1H] = true, [W.AXE2H] = true, [W.BOW] = true, [W.GUN] = true,
            [W.MACE1H] = true, [W.MACE2H] = true, [W.POLEARM] = true, [W.SWORD1H] = true,
            [W.SWORD2H] = true, [W.STAFF] = true, [W.FIST] = true, [W.DAGGER] = true,
            [W.THROWN] = true, [W.CROSSBOW] = true, [W.FISHINGPOLE] = true,
        },
        defaultStats = { "STR", "AGI" },
    },
    PALADIN = {
        primaryArmor = function(level)
            return (level >= 40) and A.PLATE or A.MAIL
        end,
        maxArmor = A.PLATE,
        canWearPlateAt40 = true,
        canUseShield = true,
        canUseHoldable = true,
        allowLowerTierSoftCheck = function(armorSub, level, roleHint)
            if roleHint == "HEALER" then
                return armorSub == A.MAIL or armorSub == A.LEATHER or armorSub == A.CLOTH
            end
            if level >= 40 then
                return armorSub == A.MAIL
            end
            return armorSub == A.LEATHER
        end,
        weapons = {
            [W.AXE1H] = true, [W.AXE2H] = true, [W.MACE1H] = true, [W.MACE2H] = true,
            [W.POLEARM] = true, [W.SWORD1H] = true, [W.SWORD2H] = true, [W.FISHINGPOLE] = true,
        },
        relic = A.LIBRAM,
        defaultStats = { "STR", "INT", "SPI" },
    },
    HUNTER = {
        primaryArmor = function(level)
            return (level >= 40) and A.MAIL or A.LEATHER
        end,
        maxArmor = A.MAIL,
        canWearMailAt40 = true,
        canUseShield = false,
        canUseHoldable = false,
        allowLowerTierSoftCheck = function(armorSub, level)
            if level >= 40 then
                return armorSub == A.LEATHER
            end
            return false
        end,
        weapons = {
            [W.AXE1H] = true, [W.AXE2H] = true, [W.BOW] = true, [W.GUN] = true,
            [W.POLEARM] = true, [W.SWORD1H] = true, [W.SWORD2H] = true, [W.STAFF] = true,
            [W.FIST] = true, [W.DAGGER] = true, [W.THROWN] = true, [W.CROSSBOW] = true,
            [W.FISHINGPOLE] = true,
        },
        defaultStats = { "AGI", "INT" },
    },
    SHAMAN = {
        primaryArmor = function(level)
            return (level >= 40) and A.MAIL or A.LEATHER
        end,
        maxArmor = A.MAIL,
        canWearMailAt40 = true,
        canUseShield = true,
        canUseHoldable = true,
        allowLowerTierSoftCheck = function(armorSub, level, roleHint)
            if level >= 40 then
                if armorSub == A.LEATHER then
                    return true
                end
                if armorSub == A.CLOTH and (roleHint == "HEALER" or roleHint == "CASTER") then
                    return true
                end
                return false
            end
            if armorSub == A.CLOTH and (roleHint == "HEALER" or roleHint == "CASTER") then
                return true
            end
            return false
        end,
        weapons = {
            [W.AXE1H] = true, [W.AXE2H] = true, [W.MACE1H] = true, [W.MACE2H] = true,
            [W.STAFF] = true, [W.FIST] = true, [W.DAGGER] = true, [W.FISHINGPOLE] = true,
        },
        relic = A.TOTEM,
        defaultStats = { "STR", "AGI", "INT", "SPI" },
    },
    ROGUE = {
        primaryArmor = function()
            return A.LEATHER
        end,
        maxArmor = A.LEATHER,
        canUseShield = false,
        canUseHoldable = false,
        allowLowerTierSoftCheck = function()
            return false
        end,
        weapons = {
            [W.BOW] = true, [W.GUN] = true, [W.MACE1H] = true, [W.SWORD1H] = true,
            [W.FIST] = true, [W.DAGGER] = true, [W.THROWN] = true, [W.CROSSBOW] = true,
            [W.FISHINGPOLE] = true,
        },
        defaultStats = { "AGI", "STR" },
    },
    DRUID = {
        primaryArmor = function()
            return A.LEATHER
        end,
        maxArmor = A.LEATHER,
        canUseShield = false,
        canUseHoldable = true,
        allowLowerTierSoftCheck = function(armorSub, _, roleHint)
            return armorSub == A.CLOTH and (roleHint == "HEALER" or roleHint == "CASTER")
        end,
        weapons = {
            [W.MACE1H] = true, [W.MACE2H] = true, [W.POLEARM] = true, [W.STAFF] = true,
            [W.FIST] = true, [W.DAGGER] = true, [W.FISHINGPOLE] = true,
        },
        relic = A.IDOL,
        defaultStats = { "AGI", "STR", "INT", "SPI" },
    },
    PRIEST = {
        primaryArmor = function()
            return A.CLOTH
        end,
        maxArmor = A.CLOTH,
        canUseShield = false,
        canUseHoldable = true,
        allowLowerTierSoftCheck = function()
            return false
        end,
        weapons = {
            [W.MACE1H] = true, [W.STAFF] = true, [W.DAGGER] = true, [W.WAND] = true,
            [W.FISHINGPOLE] = true,
        },
        defaultStats = { "INT", "SPI" },
    },
    MAGE = {
        primaryArmor = function()
            return A.CLOTH
        end,
        maxArmor = A.CLOTH,
        canUseShield = false,
        canUseHoldable = true,
        allowLowerTierSoftCheck = function()
            return false
        end,
        weapons = {
            [W.SWORD1H] = true, [W.STAFF] = true, [W.DAGGER] = true, [W.WAND] = true,
            [W.FISHINGPOLE] = true,
        },
        defaultStats = { "INT", "SPI" },
    },
    WARLOCK = {
        primaryArmor = function()
            return A.CLOTH
        end,
        maxArmor = A.CLOTH,
        canUseShield = false,
        canUseHoldable = true,
        allowLowerTierSoftCheck = function()
            return false
        end,
        weapons = {
            [W.SWORD1H] = true, [W.STAFF] = true, [W.DAGGER] = true, [W.WAND] = true,
            [W.FISHINGPOLE] = true,
        },
        defaultStats = { "INT", "SPI" },
    },
}

ns.STAT_KEYS = {
    STR = "ITEM_MOD_STRENGTH_SHORT",
    AGI = "ITEM_MOD_AGILITY_SHORT",
    INT = "ITEM_MOD_INTELLECT_SHORT",
    STA = "ITEM_MOD_STAMINA_SHORT",
    SPI = "ITEM_MOD_SPIRIT_SHORT",
}

ns.STAT_LABELS = {
    STR = "Strength",
    AGI = "Agility",
    INT = "Intellect",
    STA = "Stamina",
    SPI = "Spirit",
}
