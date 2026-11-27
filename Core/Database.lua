-- Gestión de SavedVariables, migraciones, validación de parámetros y bus interno de eventos.
local ADDON, ns = ...

local Database = {}
ns.Database = Database

local Util = ns.Util
local pairs, ipairs, type, tonumber = pairs, ipairs, type, tonumber
local listeners = {}

--- Suscribe un callback a eventos internos:
-- "DB_UPDATED", "CONFIG_UPDATED", "LEDGER_UPDATED", "AUCTION_UPDATED", "ATTENDANCE_UPDATED", "COMMS_UPDATED", "ALERT"
function Database.RegisterListener(event, fn)
    if type(event) ~= "string" or type(fn) ~= "function" then return end
    listeners[event] = listeners[event] or {}
    listeners[event][#listeners[event] + 1] = fn
end

function Database.Notify(event, ...)
    local list = listeners[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok and ns.DebugLog then
            ns.DebugLog("Listener error [" .. event .. "]: " .. tostring(err))
        end
    end
end

--- Rellena claves faltantes sin sobrescribir configuraciones existentes.
local function backfillDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if type(v) == "table" then
            if type(target[k]) ~= "table" then
                target[k] = Util.DeepCopy(v)
            else
                backfillDefaults(target[k], v)
            end
        elseif target[k] == nil then
            target[k] = v
        end
    end
end

--- Valida y corrige parámetros numéricos y enumeraciones de configuración.
function Database.SanitizeConfig(cfg)
    if type(cfg) ~= "table" then return Util.DeepCopy(ns.DEFAULT_CONFIG) end
    backfillDefaults(cfg, ns.DEFAULT_CONFIG)

    if type(cfg.guildName) ~= "string" or cfg.guildName:match("^%s*$") then
        cfg.guildName = ns.DEFAULT_CONFIG.guildName
    end

    for field, bounds in pairs(ns.CONFIG_BOUNDS) do
        local val = Util.Clamp(cfg[field], bounds.min, bounds.max)
        if bounds.int then val = math.floor(val + 0.5) end
        cfg[field] = val
    end

    if cfg.auctionMode ~= "OPEN" and cfg.auctionMode ~= "SEALED" then
        cfg.auctionMode = "SEALED"
    end
    if cfg.singleBidPerAuction == nil then
        cfg.singleBidPerAuction = true
    else
        cfg.singleBidPerAuction = cfg.singleBidPerAuction == true
    end
    local validHotkeys = {
        SHIFT_ALT_LEFT = true, CTRL_ALT_LEFT = true, CTRL_SHIFT_LEFT = true,
        ALT_LEFT = true, ALT_RIGHT = true, SHIFT_RIGHT = true, NONE = true,
    }
    if not validHotkeys[cfg.quickAuctionKey] then
        cfg.quickAuctionKey = "SHIFT_ALT_LEFT"
    end
    if cfg.decayRoundMode ~= "FLOOR" and cfg.decayRoundMode ~= "ROUND" and cfg.decayRoundMode ~= "CEIL" then
        cfg.decayRoundMode = "FLOOR"
    end
    if cfg.tieBreaker ~= "EARLIEST" and cfg.tieBreaker ~= "HIGHER_DKP" and cfg.tieBreaker ~= "ROLL" then
        cfg.tieBreaker = "ROLL"
    end
    if type(cfg.trustedPlayers) ~= "table" then
        cfg.trustedPlayers = {}
    end
    if type(cfg.delegatedML) ~= "string" then
        cfg.delegatedML = ""
    else
        cfg.delegatedML = Util.NormalizeName(cfg.delegatedML) or ""
    end
    if type(cfg.slotDefaults) ~= "table" then
        cfg.slotDefaults = Util.DeepCopy(ns.DEFAULT_CONFIG.slotDefaults)
    end
    return cfg
end

--- Inicializa LegionDKP_DB y LegionDKP_CharDB tras ADDON_LOADED.
function Database.Init()
    if type(LegionDKP_DB) ~= "table" then
        LegionDKP_DB = {}
    end
    local db = LegionDKP_DB

    local prevSchema = tonumber(db.schemaVersion) or 1
    db.schemaVersion = ns.SCHEMA_VERSION
    db.revision = tonumber(db.revision) or 0
    db.lastSyncAt = tonumber(db.lastSyncAt) or 0
    db.lastModifiedBy = type(db.lastModifiedBy) == "string" and db.lastModifiedBy or ""
    db.lastDecayAt = tonumber(db.lastDecayAt) or 0
    db.config = Database.SanitizeConfig(db.config)
    if prevSchema < 2 then
        db.config.auctionMode = ns.AUCTION_MODES.SEALED
        db.config.singleBidPerAuction = true
    end

    if type(db.players) ~= "table" then db.players = {} end
    if type(db.bench) ~= "table" then db.bench = {} end
    if type(db.ledger) ~= "table" then db.ledger = {} end
    if type(db.session) ~= "table" then db.session = {} end
    db.session.active = db.session.active == true
    db.session.startedAt = tonumber(db.session.startedAt) or 0
    db.session.instanceName = type(db.session.instanceName) == "string" and db.session.instanceName or ""
    db.session.bossKills = tonumber(db.session.bossKills) or 0
    db.session.hourlyAuto = db.session.hourlyAuto == true
    db.session.nextHourlyAt = tonumber(db.session.nextHourlyAt) or 0

    -- Normalizar entradas de jugadores por si hubiera claves heredadas
    local cleanPlayers = {}
    for rawName, p in pairs(db.players) do
        local norm = Util.NormalizeName(p and p.name or rawName)
        if norm and type(p) == "table" then
            p.name = norm
            p.class = (type(p.class) == "string" and ns.CLASS_COLORS_FALLBACK[p.class]) and p.class or "UNKNOWN"
            p.dkp = tonumber(p.dkp) or 0
            p.lifetimeEarned = tonumber(p.lifetimeEarned) or math.max(0, p.dkp)
            p.lifetimeSpent = tonumber(p.lifetimeSpent) or 0
            p.lastSeen = tonumber(p.lastSeen) or 0
            p.rankIndex = tonumber(p.rankIndex) or 9
            p.rankName = type(p.rankName) == "string" and p.rankName or ""
            p.notes = type(p.notes) == "string" and p.notes or ""
            cleanPlayers[norm] = p
        end
    end
    db.players = cleanPlayers

    if type(LegionDKP_CharDB) ~= "table" then
        LegionDKP_CharDB = {}
    end
    backfillDefaults(LegionDKP_CharDB, ns.DEFAULT_CHAR_CONFIG)
    if not LegionDKP_CharDB._aucMgrDefaultV2 then
        LegionDKP_CharDB.autoOpenAuctionMgr = false
        LegionDKP_CharDB._aucMgrDefaultV2 = true
    end

    if type(LegionDKP_Backups) ~= "table" then
        LegionDKP_Backups = {}
    end
    LegionDKP_Backups.version = 2
    if type(LegionDKP_Backups.entries) ~= "table" then
        LegionDKP_Backups.entries = {}
    end
end

function Database.Get()
    return LegionDKP_DB
end

function Database.GetConfig()
    return (LegionDKP_DB and LegionDKP_DB.config) or ns.DEFAULT_CONFIG
end

function Database.GetCharConfig()
    return LegionDKP_CharDB or ns.DEFAULT_CHAR_CONFIG
end

function Database.GetPlayers()
    return (LegionDKP_DB and LegionDKP_DB.players) or {}
end

function Database.GetLedger()
    return (LegionDKP_DB and LegionDKP_DB.ledger) or {}
end

function Database.GetBench()
    return (LegionDKP_DB and LegionDKP_DB.bench) or {}
end

--- Asegura que el jugador exista en la BD y actualiza clase/rango si están disponibles.
function Database.EnsurePlayer(playerName, classFile, rankName, rankIndex, isManual)
    local norm = Util.NormalizeName(playerName)
    if not norm then return nil end

    local db = Database.Get()
    local p = db.players[norm]
    if not p then
        local gInfo = ns.Security and ns.Security.GetGuildMemberInfo and ns.Security.GetGuildMemberInfo(norm)
        p = {
            name = norm,
            class = (classFile and classFile ~= "UNKNOWN" and classFile) or (gInfo and gInfo.classFile) or "UNKNOWN",
            dkp = 0,
            lifetimeEarned = 0,
            lifetimeSpent = 0,
            lastSeen = time(),
            rankName = rankName or (gInfo and gInfo.rankName) or "",
            rankIndex = rankIndex or (gInfo and gInfo.rankIndex) or 9,
            notes = "",
            manual = isManual and true or nil,
        }
        db.players[norm] = p
    else
        if classFile and classFile ~= "UNKNOWN" then p.class = classFile end
        if rankName and rankName ~= "" then p.rankName = rankName end
        if rankIndex then p.rankIndex = rankIndex end
        if isManual then p.manual = true end
    end
    return p
end

--- Guarda nota de oficial para un jugador en el roster DKP.
function Database.SetPlayerNote(playerName, noteText, remoteRevision)
    local norm = Util.NormalizeName(playerName)
    if not norm then return false, ns.L.ERR_INVALID_PLAYER end
    local db = Database.Get()
    local p = db.players and db.players[norm]
    if not p then return false, ns.L.ERR_PLAYER_NOT_IN_ROSTER end
    p.notes = tostring(noteText or ""):sub(1, 200)
    if remoteRevision then
        db.revision = math.max(db.revision or 0, tonumber(remoteRevision) or 0)
    else
        Database.BumpRevision(Util.GetMyName())
    end
    Database.Notify("DB_UPDATED")
    return true
end

--- Devuelve un listado ordenado de jugadores para mostrar en tablas.
function Database.GetSortedPlayers(filterFn, sortField, ascending)
    local list = {}
    for _, p in pairs(Database.GetPlayers()) do
        if not filterFn or filterFn(p) then
            list[#list + 1] = p
        end
    end

    sortField = sortField or "dkp"
    table.sort(list, function(a, b)
        local va, vb
        if sortField == "name" then
            va, vb = a.name:lower(), b.name:lower()
        elseif sortField == "class" then
            va, vb = Util.ClassDisplayName(a.class), Util.ClassDisplayName(b.class)
        elseif sortField == "rank" then
            va, vb = (a.rankIndex or 9), (b.rankIndex or 9)
        elseif sortField == "earned" then
            va, vb = (a.lifetimeEarned or 0), (b.lifetimeEarned or 0)
        elseif sortField == "spent" then
            va, vb = (a.lifetimeSpent or 0), (b.lifetimeSpent or 0)
        else
            va, vb = (a.dkp or 0), (b.dkp or 0)
        end

        if va == vb then
            return a.name:lower() < b.name:lower()
        end
        if ascending then
            return va < vb
        end
        return va > vb
    end)

    return list
end

--- Incrementa revisión al producirse una mutación autorizada local.
function Database.BumpRevision(actor)
    local db = Database.Get()
    db.revision = (db.revision or 0) + 1
    db.lastSyncAt = time()
    db.lastModifiedBy = actor or Util.GetMyName() or ns.L.SYSTEM_GENERIC
    return db.revision
end

--- Actualiza configuración de hermandad (local o recibida por red).
function Database.ApplyConfig(newCfg, actor, remoteRevision)
    local db = Database.Get()
    db.config = Database.SanitizeConfig(Util.DeepCopy(newCfg))
    if remoteRevision then
        db.revision = math.max(db.revision or 0, remoteRevision)
        db.lastSyncAt = time()
        db.lastModifiedBy = actor or ""
    else
        Database.BumpRevision(actor)
    end
    Database.Notify("CONFIG_UPDATED")
    Database.Notify("DB_UPDATED")
end

--- Inserta una transacción en el historial respetando el límite máximo.
function Database.PushLedger(tx)
    local db = Database.Get()
    table.insert(db.ledger, 1, tx)
    while #db.ledger > ns.MAX_LEDGER_ENTRIES do
        table.remove(db.ledger)
    end
end

function Database.FindTransaction(txId)
    for _, tx in ipairs(Database.GetLedger()) do
        if tx.id == txId then return tx end
    end
    return nil
end

--- Calcula un hash determinista corto de los saldos actuales y revisión para validar sincronización.
function Database.ComputeChecksum()
    local db = Database.Get()
    local keys = {}
    for name in pairs(db.players) do
        keys[#keys + 1] = name
    end
    table.sort(keys)
    local parts = { tostring(db.revision or 0), tostring(db.lastDecayAt or 0) }
    for i = 1, #keys do
        local p = db.players[keys[i]]
        parts[#parts + 1] = keys[i] .. ":" .. tostring(p.dkp or 0)
    end
    return Util.HashString(table.concat(parts, "|"))
end

--- Normaliza una tabla completa de jugadores importada o restaurada.
local function sanitizePlayersMap(rawPlayers)
    local clean = {}
    for rawName, p in pairs(rawPlayers or {}) do
        if type(p) == "table" then
            local norm = Util.NormalizeName(p.name or rawName)
            if norm then
                local dkpVal = tonumber(p.dkp) or 0
                clean[norm] = {
                    name = norm,
                    class = (type(p.class) == "string" and ns.CLASS_COLORS_FALLBACK[p.class:upper()]) and p.class:upper() or "UNKNOWN",
                    dkp = dkpVal,
                    lifetimeEarned = tonumber(p.lifetimeEarned) or math.max(0, dkpVal),
                    lifetimeSpent = tonumber(p.lifetimeSpent) or 0,
                    lastSeen = tonumber(p.lastSeen) or 0,
                    rankIndex = tonumber(p.rankIndex) or 9,
                    rankName = type(p.rankName) == "string" and p.rankName or "",
                    notes = type(p.notes) == "string" and p.notes or "",
                    manual = p.manual == true or nil,
                }
            end
        end
    end
    return clean
end

--- Construye un paquete compacto de estado completo para sincronizar por addon comms o backup.
function Database.BuildSnapshot(ledgerLimit)
    local db = Database.Get()
    local cap = ledgerLimit or ns.SYNC_LEDGER_CAP
    local recentLedger = {}
    for i = 1, math.min(#db.ledger, cap) do
        recentLedger[i] = Util.DeepCopy(db.ledger[i])
    end

    return {
        schemaVersion = ns.SCHEMA_VERSION,
        revision = db.revision,
        lastDecayAt = db.lastDecayAt,
        lastModifiedBy = db.lastModifiedBy,
        config = Util.DeepCopy(db.config),
        rosterCompact = ns.Codec.EncodeRosterCompact(db.players),
        bench = Util.DeepCopy(db.bench),
        ledger = recentLedger,
    }
end

--- Construye un respaldo íntegro y sin pérdidas del estado exacto actual de toda la base de datos.
function Database.BuildFullBackup()
    local db = Database.Get()
    local now = time()
    return {
        formatVersion = 2,
        schemaVersion = db.schemaVersion or ns.SCHEMA_VERSION,
        addonVersion = ns.VERSION,
        exportedAt = now,
        exportedDate = date("%Y-%m-%d %H:%M:%S", now),
        exportedBy = Util.GetMyName() or ns.L.SYSTEM_GENERIC,
        revision = tonumber(db.revision) or 0,
        lastSyncAt = tonumber(db.lastSyncAt) or 0,
        lastModifiedBy = type(db.lastModifiedBy) == "string" and db.lastModifiedBy or "",
        lastDecayAt = tonumber(db.lastDecayAt) or 0,
        guildAutoLoaded = db.guildAutoLoaded == true,
        checksum = Database.ComputeChecksum(),
        config = Util.DeepCopy(db.config),
        players = Util.DeepCopy(db.players),
        bench = Util.DeepCopy(db.bench),
        ledger = Util.DeepCopy(db.ledger),
        session = Util.DeepCopy(db.session),
    }
end

--- Acceso al historial persistente de backups diarios en SavedVariables (LegionDKP_Backups).
function Database.GetSavedBackups()
    if type(LegionDKP_Backups) ~= "table" or type(LegionDKP_Backups.entries) ~= "table" then
        return {}
    end
    return LegionDKP_Backups.entries
end

function Database.SaveBackupEntry(entry)
    if type(LegionDKP_Backups) ~= "table" then
        LegionDKP_Backups = { version = 2, entries = {} }
    elseif type(LegionDKP_Backups.entries) ~= "table" then
        LegionDKP_Backups.entries = {}
    end
    table.insert(LegionDKP_Backups.entries, 1, entry)
    local cap = ns.MAX_SAVED_BACKUPS or 20
    while #LegionDKP_Backups.entries > cap do
        table.remove(LegionDKP_Backups.entries)
    end
    return entry
end

function Database.DeleteBackupEntry(backupId)
    local list = Database.GetSavedBackups()
    for i = #list, 1, -1 do
        if list[i] and list[i].id == backupId then
            table.remove(list, i)
            return true
        end
    end
    return false
end

--- Aplica un snapshot recibido de un oficial autorizado o de restauración.
function Database.ApplySnapshot(snapshot, sender, forceOverwrite)
    if type(snapshot) ~= "table" then return false end
    local db = Database.Get()
    local remoteRev = tonumber(snapshot.revision) or 0
    if not forceOverwrite and remoteRev < (db.revision or 0) then
        return false
    end

    if type(snapshot.config) == "table" then
        db.config = Database.SanitizeConfig(Util.DeepCopy(snapshot.config))
    end
    if type(snapshot.players) == "table" and (forceOverwrite or not snapshot.rosterCompact) then
        db.players = sanitizePlayersMap(snapshot.players)
    elseif type(snapshot.rosterCompact) == "string" then
        db.players = ns.Codec.DecodeRosterCompact(snapshot.rosterCompact)
    end
    if type(snapshot.bench) == "table" then
        db.bench = Util.DeepCopy(snapshot.bench)
    end

    -- Fusionar o restaurar historial completo
    if snapshot.wipeLedger then
        db.ledger = {}
    elseif type(snapshot.ledger) == "table" then
        if forceOverwrite and snapshot.formatVersion == 2 then
            local restored = {}
            for _, tx in ipairs(snapshot.ledger) do
                if type(tx) == "table" and tx.id then
                    restored[#restored + 1] = Util.DeepCopy(tx)
                end
            end
            while #restored > ns.MAX_LEDGER_ENTRIES do
                table.remove(restored)
            end
            db.ledger = restored
        else
            local byId = {}
            local merged = {}
            for _, tx in ipairs(snapshot.ledger) do
                if tx and tx.id and not byId[tx.id] then
                    byId[tx.id] = true
                    merged[#merged + 1] = Util.DeepCopy(tx)
                end
            end
            if not forceOverwrite then
                for _, tx in ipairs(db.ledger) do
                    if tx and tx.id and not byId[tx.id] then
                        byId[tx.id] = true
                        merged[#merged + 1] = tx
                    end
                end
            end
            table.sort(merged, function(a, b)
                return (a.ts or 0) > (b.ts or 0)
            end)
            while #merged > ns.MAX_LEDGER_ENTRIES do
                table.remove(merged)
            end
            db.ledger = merged
        end
    end

    if forceOverwrite and type(snapshot.session) == "table" then
        db.session = {
            active = snapshot.session.active == true,
            startedAt = tonumber(snapshot.session.startedAt) or 0,
            instanceName = type(snapshot.session.instanceName) == "string" and snapshot.session.instanceName or "",
            bossKills = tonumber(snapshot.session.bossKills) or 0,
            hourlyAuto = snapshot.session.hourlyAuto == true,
            nextHourlyAt = tonumber(snapshot.session.nextHourlyAt) or 0,
        }
    end
    if forceOverwrite and snapshot.guildAutoLoaded ~= nil then
        db.guildAutoLoaded = snapshot.guildAutoLoaded == true
    end

    db.revision = remoteRev
    if snapshot.lastDecayAt ~= nil then
        db.lastDecayAt = tonumber(snapshot.lastDecayAt) or 0
    end
    db.lastSyncAt = (forceOverwrite and tonumber(snapshot.lastSyncAt)) or time()
    db.lastModifiedBy = sender or snapshot.lastModifiedBy or ""

    Database.Notify("CONFIG_UPDATED")
    Database.Notify("LEDGER_UPDATED")
    Database.Notify("ATTENDANCE_UPDATED")
    Database.Notify("DB_UPDATED")
    return true
end

--- Reinicia íntegramente la base de datos DKP a los valores de fábrica.
function Database.FactoryReset(actor, newRevision)
    local db = Database.Get()
    db.revision = tonumber(newRevision) or ((db.revision or 0) + 1)
    db.lastSyncAt = time()
    db.lastModifiedBy = actor or Util.GetMyName() or ns.L.OFFICER_GENERIC
    db.lastDecayAt = 0
    db.guildAutoLoaded = true
    db.config = Util.DeepCopy(ns.DEFAULT_CONFIG)
    db.players = {}
    db.bench = {}
    db.ledger = {}
    db.session = {
        active = false,
        startedAt = 0,
        instanceName = "",
        bossKills = 0,
        hourlyAuto = false,
        nextHourlyAt = 0,
    }

    Database.Notify("CONFIG_UPDATED")
    Database.Notify("LEDGER_UPDATED")
    Database.Notify("ATTENDANCE_UPDATED")
    Database.Notify("DB_UPDATED")
    return db.revision
end
