-- Constantes globales, enumeraciones y valores por defecto para LegionDKP.
local ADDON, ns = ...

ns.ADDON_NAME = ADDON
ns.VERSION = "1.0.0"
ns.COMM_PREFIX = "LDS_DKP"
ns.SCHEMA_VERSION = 2
ns.ADDON_LOGO = "Interface\\AddOns\\LegionDKP\\Media\\Logo.tga"

-- Límites de protocolo de mensajes de addon en WoW Forever (16001)
ns.COMM_MAX_BYTES = 255
ns.COMM_CHUNK_PAYLOAD = 205
ns.COMM_BURST_MAX = 7
ns.COMM_TICK_INTERVAL = 0.20
ns.COMM_THROTTLE_BACKOFF = 0.85
ns.COMM_CHUNK_TTL = 25

-- Límites de historial guardado en SavedVariables
ns.MAX_LEDGER_ENTRIES = 2000
ns.SYNC_LEDGER_CAP = 50
ns.MAX_SAVED_BACKUPS = 20
ns.BOSS_DEDUP_WINDOW = 45

-- Modos soportados
ns.AUCTION_MODES = {
    OPEN = "OPEN",
    SEALED = "SEALED",
}

ns.SPEC_TYPES = {
    MS = "MS",
    OS = "OS",
    FREE = "FREE",
}

ns.DECAY_ROUND_MODES = {
    FLOOR = "FLOOR",
    ROUND = "ROUND",
    CEIL = "CEIL",
}

ns.TIE_BREAKERS = {
    EARLIEST = "EARLIEST",
    HIGHER_DKP = "HIGHER_DKP",
    ROLL = "ROLL",
}

ns.TX_KINDS = {
    RAID_START = "RAID_START",
    ON_TIME = "ON_TIME",
    BOSS_KILL = "BOSS_KILL",
    WIPE = "WIPE",
    TIMED_TICK = "TIMED_TICK",
    RAID_END = "RAID_END",
    LOOT = "LOOT",
    ADJUST = "ADJUST",
    DECAY = "DECAY",
    BENCH = "BENCH",
    ROLLBACK = "ROLLBACK",
    IMPORT = "IMPORT",
    REMOVE = "REMOVE",
}

-- Mapeo compacto de clases (1 letra para serialización de red)
ns.CLASS_TO_CODE = {
    WARRIOR = "W",
    PALADIN = "P",
    HUNTER  = "H",
    ROGUE   = "R",
    PRIEST  = "I",
    SHAMAN  = "S",
    MAGE    = "M",
    WARLOCK = "K",
    DRUID   = "D",
}

ns.CODE_TO_CLASS = {}
for cls, code in pairs(ns.CLASS_TO_CODE) do
    ns.CODE_TO_CLASS[code] = cls
end

ns.CLASS_LIST = {
    "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID"
}

ns.CLASS_COLORS_FALLBACK = {
    WARRIOR = { r = 0.78, g = 0.61, b = 0.43, hex = "c79c6e" },
    PALADIN = { r = 0.96, g = 0.55, b = 0.73, hex = "f58cba" },
    HUNTER  = { r = 0.67, g = 0.83, b = 0.45, hex = "abd473" },
    ROGUE   = { r = 1.00, g = 0.96, b = 0.41, hex = "fff569" },
    PRIEST  = { r = 1.00, g = 1.00, b = 1.00, hex = "ffffff" },
    SHAMAN  = { r = 0.00, g = 0.44, b = 0.87, hex = "0070de" },
    MAGE    = { r = 0.25, g = 0.78, b = 0.92, hex = "40c7eb" },
    WARLOCK = { r = 0.53, g = 0.53, b = 0.93, hex = "8788ee" },
    DRUID   = { r = 1.00, g = 0.49, b = 0.04, hex = "ff7d0a" },
    UNKNOWN = { r = 0.65, g = 0.63, b = 0.72, hex = "a6a1b8" },
}

-- Parámetros completos sincronizados de hermandad
ns.DEFAULT_CONFIG = {
    -- Identidad y seguridad
    guildName = "Legión de las Sombras",
    enforceGuildCheck = true,
    maxOfficerRankIndex = 2, -- 0 = Guild Master, 1-2 = Oficiales
    allowRaidLeader = true,
    allowRaidAssist = false,
    allowMasterLooter = true,
    delegatedML = "",
    trustedPlayers = {},

    -- Asistencia y ganancia de DKP
    startRaidBonus = 10,
    onTimeBonus = 5,
    bossKillBonus = 10,
    wipeBonus = 0,
    wipeCooldownMin = 15,
    timedBonus = 5,
    timedIntervalMin = 60,
    endRaidBonus = 10,
    autoAwardBossKill = true,
    benchEnabled = true,
    benchPercent = 100,
    includeOfflineInGrace = true,
    offlineGraceMin = 10,
    requireSameInstance = false,

    -- Sistema Decay semanal
    decayPercent = 10,
    decayIntervalDays = 7,
    decayFloor = 0,
    decayNegative = false,
    decayRoundMode = "FLOOR",

    -- Subastas y reparto de loot
    auctionMode = "SEALED", -- "SEALED" (Privada 1 puja) o "OPEN"
    singleBidPerAuction = true,
    quickAuctionKey = "SHIFT_ALT_LEFT",
    minBidMain = 10,
    minBidOff = 5,
    bidIncrement = 5,
    auctionDuration = 30,
    antiSnipeEnabled = true,
    antiSnipeSeconds = 10,
    allowNegativeDKP = false,
    minAllowedDKP = 0,
    maxBidCap = 0, -- 0 = sin límite
    tieBreaker = "ROLL", -- "EARLIEST", "HIGHER_DKP", "ROLL"
    confirmHighBidPct = 50, -- Confirmar si puja >= X% del saldo actual (0 desactiva)
    lootQualityMin = 4, -- 3 = Raro, 4 = Épico
    autoGiveMasterLoot = true,
    announceInRaidChat = true,

    -- Precios mínimos sugeridos por slot de equipo
    slotDefaults = {
        INVTYPE_2HWEAPON = 20,
        INVTYPE_WEAPONMAINHAND = 20,
        INVTYPE_WEAPON = 15,
        INVTYPE_WEAPONOFFHAND = 15,
        INVTYPE_RANGED = 15,
        INVTYPE_RANGEDRIGHT = 15,
        INVTYPE_TRINKET = 20,
        INVTYPE_HEAD = 15,
        INVTYPE_CHEST = 15,
        INVTYPE_ROBE = 15,
        INVTYPE_LEGS = 15,
        INVTYPE_SHOULDER = 12,
        INVTYPE_SHIELD = 12,
        INVTYPE_HOLDABLE = 12,
        OTHER = 10,
    },
}

-- Parámetros personales por personaje (no se sincronizan)
ns.DEFAULT_CHAR_CONFIG = {
    language = "auto", -- "auto", "enUS", "esES"
    uiScale = 1.0,
    soundEnabled = true,
    autoOpenBidPopup = "ALWAYS", -- "ALWAYS", "EQUIPPABLE", "MINIMIZED"
    autoOpenAuctionMgr = false, -- Desactivada por defecto: Oficiales eligen si quieren auto-apertura al subastarse un ítem
    showChatEcho = true,
    showTooltipsDKP = true,
    compactMode = false,
    minimap = {
        hide = false,
        angle = 215,
    },
    positions = {},
}

-- Reglas de validación para editar config con seguridad
ns.CONFIG_BOUNDS = {
    maxOfficerRankIndex = { min = 0, max = 9, int = true },
    startRaidBonus      = { min = 0, max = 5000, int = true },
    onTimeBonus         = { min = 0, max = 5000, int = true },
    bossKillBonus       = { min = 0, max = 5000, int = true },
    wipeBonus           = { min = 0, max = 1000, int = true },
    wipeCooldownMin     = { min = 1, max = 180, int = true },
    timedBonus          = { min = 0, max = 2000, int = true },
    timedIntervalMin    = { min = 5, max = 240, int = true },
    endRaidBonus        = { min = 0, max = 5000, int = true },
    benchPercent        = { min = 0, max = 100, int = true },
    offlineGraceMin     = { min = 0, max = 120, int = true },
    decayPercent        = { min = 1, max = 90, int = true },
    decayIntervalDays   = { min = 1, max = 30, int = true },
    decayFloor          = { min = 0, max = 5000, int = true },
    minBidMain          = { min = 0, max = 10000, int = true },
    minBidOff           = { min = 0, max = 10000, int = true },
    bidIncrement        = { min = 1, max = 5000, int = true },
    auctionDuration     = { min = 10, max = 300, int = true },
    antiSnipeSeconds    = { min = 3, max = 60, int = true },
    minAllowedDKP       = { min = -5000, max = 0, int = true },
    maxBidCap           = { min = 0, max = 50000, int = true },
    confirmHighBidPct   = { min = 0, max = 100, int = true },
    lootQualityMin      = { min = 2, max = 5, int = true },
}
