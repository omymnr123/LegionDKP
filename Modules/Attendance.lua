-- Control de asistencia de raid, desconexiones (grace period), banquillo y detección automática de jefes.
local ADDON, ns = ...

local Attendance = {}
ns.Attendance = Attendance

local Util = ns.Util
local Database = ns.Database
local Security = ns.Security

local pairs, ipairs, tonumber = pairs, ipairs, tonumber

local MAX_SESSION_AGE_SEC = 12 * 3600
local MIN_GUILD_MEMBERS_IN_RAID = 2
local wasInRaidRuntime = false

local fallbackSession = {
    active = false,
    startedAt = 0,
    instanceName = "",
    bossKills = 0,
    hourlyAuto = false,
    nextHourlyAt = 0,
}

-- Seguimiento de desconexiones recientes en banda: [normName] = timestamp
local offlineSince = {}
-- Deduplicación de eventos ENCOUNTER_END y BOSS_KILL: [key] = timestamp
local recentEncounters = {}
local lastWipeAwardAt = 0
local hourlyTicker = nil

local function getSession()
    local db = Database.Get and Database.Get()
    if type(db) == "table" and type(db.session) == "table" then
        return db.session
    end
    return fallbackSession
end

function Attendance.GetSession()
    return getSession()
end

function Attendance.IsRaidSessionActive()
    local s = getSession()
    return (s and s.active == true) and (IsInRaid and IsInRaid() and true or false)
end

--- Escanea la banda actual y actualiza tiempos de desconexión sin registrar jugadores ajenos a la hermandad.
function Attendance.ScanRaidRoster()
    local num = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    local present = {}
    local members = {}
    local now = time()
    local players = Database.GetPlayers()

    if num > 0 then
        local inRaid = IsInRaid and IsInRaid()
        for i = 1, num do
            if inRaid then
                local ok, rName, rank, subgroup, _, _, classFile, zone, online, isDead, _, isML = pcall(GetRaidRosterInfo, i)
                if ok then
                    local unit = "raid" .. i
                    local full = Util.GetUnitFullName(unit) or Util.NormalizeName(rName)
                    if full then
                        local isOnline = Util.Plain(online) and true or false
                        local cls = Util.Plain(classFile) or Util.GetUnitClassFile(unit)
                        local z = Util.Plain(zone) or ""
                        present[full] = true

                        if isOnline then
                            offlineSince[full] = nil
                        elseif not offlineSince[full] then
                            offlineSince[full] = now
                        end

                        local existing = players[full]
                        if existing then
                            if cls and cls ~= "UNKNOWN" and (not existing.class or existing.class == "UNKNOWN") then
                                existing.class = cls
                            end
                            if isOnline then
                                existing.lastSeen = now
                            end
                        end
                        members[#members + 1] = {
                            name = full,
                            unit = unit,
                            class = cls,
                            subgroup = tonumber(Util.Plain(subgroup)) or 1,
                            raidRank = tonumber(Util.Plain(rank)) or 0,
                            zone = z,
                            online = isOnline,
                            isML = Util.Plain(isML) and true or false,
                            offlineSec = isOnline and 0 or (now - (offlineSince[full] or now)),
                        }
                    end
                end
            else
                local unit = (i == 1) and "player" or ("party" .. (i - 1))
                local full = Util.GetUnitFullName(unit)
                if full then
                    local isOnline = (not UnitIsConnected) or (UnitIsConnected(unit) and true or false)
                    local cls = Util.GetUnitClassFile(unit)
                    present[full] = true
                    if isOnline then
                        offlineSince[full] = nil
                    elseif not offlineSince[full] then
                        offlineSince[full] = now
                    end
                    local existing = players[full]
                    if existing then
                        if cls and cls ~= "UNKNOWN" and (not existing.class or existing.class == "UNKNOWN") then
                            existing.class = cls
                        end
                        if isOnline then
                            existing.lastSeen = now
                        end
                    end
                    members[#members + 1] = {
                        name = full,
                        unit = unit,
                        class = cls,
                        subgroup = 1,
                        raidRank = (UnitIsGroupLeader and UnitIsGroupLeader(unit)) and 2 or 0,
                        zone = GetRealZoneText and Util.Plain(GetRealZoneText()) or "",
                        online = isOnline,
                        isML = false,
                        offlineSec = isOnline and 0 or (now - (offlineSince[full] or now)),
                    }
                end
            end
        end
    end

    -- Limpiar rastreo de jugadores que ya salieron de la banda
    for name in pairs(offlineSince) do
        if not present[name] then
            offlineSince[name] = nil
        end
    end

    return members
end

--- Calcula destinatarios elegibles y cantidades exactas para un premio de banda + banquillo.
function Attendance.GetEligibleRecipients(baseAmount, includeBench)
    local cfg = Database.GetConfig()
    local amt = tonumber(baseAmount) or 0
    if amt == 0 then return {}, 0, 0 end

    if IsInGuild and IsInGuild() and Security.GetGuildRosterCache then
        local gCache = Security.GetGuildRosterCache()
        if not gCache or next(gCache) == nil then
            if Util.RequestGuildRoster then Util.RequestGuildRoster() end
            if Security.RefreshGuildRoster then Security.RefreshGuildRoster() end
        end
    end

    local members = Attendance.ScanRaidRoster()
    local playersDB = Database.GetPlayers()
    local filterNonGuild = (cfg.enforceGuildCheck ~= false) or (IsInGuild and IsInGuild() and true or false)
    local myZone = GetRealZoneText and Util.Plain(GetRealZoneText()) or ""
    local graceSec = (cfg.offlineGraceMin or 10) * 60
    local targets = {}
    local raidCount = 0
    local benchCount = 0

    for _, m in ipairs(members) do
        local eligible = true
        if not m.online then
            eligible = (cfg.includeOfflineInGrace == true) and (m.offlineSec <= graceSec)
        end
        if eligible and cfg.requireSameInstance and myZone ~= "" and m.zone ~= "" and m.zone ~= myZone then
            eligible = false
        end
        if eligible and filterNonGuild then
            local inDB = (playersDB[m.name] ~= nil)
            local inGuild = Security.IsGuildMember and Security.IsGuildMember(m.name, m.unit)
            if not inDB and not inGuild then
                eligible = false
            end
        end
        if eligible then
            targets[m.name] = amt
            raidCount = raidCount + 1
        end
    end

    if includeBench and cfg.benchEnabled and (cfg.benchPercent or 0) > 0 then
        local benchAmt = Util.Round(amt * (cfg.benchPercent / 100), "ROUND")
        if benchAmt ~= 0 then
            for benchName in pairs(Database.GetBench()) do
                local norm = Util.NormalizeName(benchName)
                if norm and not targets[norm] then
                    targets[norm] = benchAmt
                    benchCount = benchCount + 1
                end
            end
        end
    end

    return targets, raidCount, benchCount
end

--- Comprueba que el personaje está en banda de raid válida (y con miembros de hermandad si aplica).
function Attendance.ValidateRaidContext(allowPending)
    if not (IsInRaid and IsInRaid()) then
        return false, ns.L.ERR_NOT_IN_RAID
    end

    local cfg = Database.GetConfig()
    if cfg.enforceGuildCheck == false then
        return true, nil, { pending = false, guildCount = 0 }
    end

    local inTargetGuild, gErr, pending = Security.IsInConfiguredGuild()
    if not inTargetGuild then
        return false, gErr
    end
    if pending then
        if allowPending then
            return true, nil, { pending = true, guildCount = 0 }
        end
        return false, ns.L.ERR_GUILD_LOADING
    end

    if IsInGuild and IsInGuild() and Security.GetGuildRosterCache then
        local gCache = Security.GetGuildRosterCache()
        if not gCache or next(gCache) == nil then
            if Util.RequestGuildRoster then Util.RequestGuildRoster() end
            if Security.RefreshGuildRoster then Security.RefreshGuildRoster() end
        end
    end

    local members = Attendance.ScanRaidRoster()
    local guildCount = 0
    for _, m in ipairs(members) do
        if Security.IsGuildMember and Security.IsGuildMember(m.name, m.unit) then
            guildCount = guildCount + 1
        end
    end

    if guildCount < MIN_GUILD_MEMBERS_IN_RAID then
        return false, string.format(ns.L.ERR_RAID_NEED_GUILD_MEMBERS, MIN_GUILD_MEMBERS_IN_RAID), { pending = false, guildCount = guildCount }
    end

    return true, nil, { pending = false, guildCount = guildCount, totalCount = #members }
end

--- Cierra localmente una sesión activa olvidada o tras abandonar la banda (sin dar bono de fin).
function Attendance.CloseSessionAuto(reasonMsg)
    local s = getSession()
    if not s or not s.active then return false end
    s.active = false
    s.hourlyAuto = false
    s.nextHourlyAt = 0
    wasInRaidRuntime = false
    if reasonMsg and reasonMsg ~= "" then
        Util.Print("|cffffa030" .. reasonMsg .. "|r")
    end
    Database.Notify("ATTENDANCE_UPDATED")
    return true
end

--- Aplica puntos de asistencia de banda con anuncio sincronizado.
function Attendance.AwardRaidBonus(kind, amount, reason, includeBench)
    local okAuth, errMsg = Security.IsOfficer()
    if not okAuth then return false, errMsg end

    local s = getSession()
    if not (s and s.active) then
        return false, ns.L.ERR_NO_ACTIVE_RAID
    end

    local okCtx, ctxErr = Attendance.ValidateRaidContext(false)
    if not okCtx then
        return false, ctxErr
    end

    local amt = tonumber(amount) or 0
    if amt == 0 then return false, ns.L.ERR_INVALID_AMOUNT end

    local targets, raidCount, benchCount = Attendance.GetEligibleRecipients(amt, includeBench ~= false)
    if next(targets) == nil then
        return false, ns.L.ERR_NO_ELIGIBLE
    end

    local fullReason = reason or (ns.L["TX_" .. kind] or ns.L.REASON_RAID_BONUS)
    if benchCount > 0 then
        fullReason = string.format(ns.L.REASON_RAID_BOTH_COUNTS, fullReason, raidCount, benchCount)
    else
        fullReason = string.format(ns.L.REASON_RAID_COUNT, fullReason, raidCount)
    end

    local ok, res = ns.DKP.ExecuteTransaction(kind, targets, fullReason, nil, amt, {
        raidCount = raidCount,
        benchCount = benchCount,
    })

    if ok then
        local alertMsg = string.format(amt >= 0 and ns.L.REASON_AWARD_ALERT or ns.L.REASON_PENALTY_ALERT, amt, fullReason)
        ns.Comms.BroadcastRaidAlert(alertMsg, { kind = amt >= 0 and "DKP_UP" or "DKP_DOWN" })
        local cfg = Database.GetConfig()
        if cfg.announceInRaidChat then
            Util.SafeRaidChat("[LegionDKP] " .. alertMsg, false)
        end
    end
    return ok, res
end

local function ensureHourlyTicker()
    if hourlyTicker or not (C_Timer and C_Timer.NewTicker) then return end
    hourlyTicker = C_Timer.NewTicker(1, function()
        local s = getSession()
        if not s.active or not s.hourlyAuto then return end
        local now = time()
        if now >= (s.nextHourlyAt or 0) then
            local c = Database.GetConfig()
            s.nextHourlyAt = now + (c.timedIntervalMin or 60) * 60
            local okCtx = Attendance.ValidateRaidContext(true)
            if (c.timedBonus or 0) > 0 and Security.AmIDesignatedAuthority() then
                if okCtx then
                    Attendance.AwardRaidBonus(ns.TX_KINDS.TIMED_TICK, c.timedBonus,
                        string.format(ns.L.REASON_TIMED_TICK, c.timedIntervalMin or 60), true)
                else
                    Util.Print("|cffffa030" .. ns.L.MSG_TICK_NEED_GROUP .. "|r")
                end
            end
            Database.Notify("ATTENDANCE_UPDATED")
        end
    end)
end

function Attendance.OnSessionSyncedActive()
    if IsInRaid and IsInRaid() then
        wasInRaidRuntime = true
    end
    local s = getSession()
    if s and s.active and s.hourlyAuto then
        ensureHourlyTicker()
    end
end

function Attendance.OnGroupRosterUpdate()
    Attendance.ScanRaidRoster()
    local inRaid = (IsInRaid and IsInRaid()) and true or false
    local s = getSession()
    if inRaid then
        wasInRaidRuntime = true
        if s and s.active then
            local okCtx, _, stats = Attendance.ValidateRaidContext(true)
            if not okCtx and not (stats and stats.pending) then
                Attendance.CloseSessionAuto(ns.L.MSG_SESSION_LEFT_CLOSED)
                return
            end
        end
    elseif s and s.active and wasInRaidRuntime then
        Attendance.CloseSessionAuto(ns.L.MSG_SESSION_LEFT_CLOSED)
        return
    end
    Database.Notify("ATTENDANCE_UPDATED")
end

--- Restaura una sesión persistida en SavedVariables tras /reload o reconexión dentro de la misma banda.
function Attendance.Init()
    local s = getSession()
    if not s.active then return end

    local age = time() - (tonumber(s.startedAt) or 0)
    if age < 0 or age > MAX_SESSION_AGE_SEC then
        Attendance.CloseSessionAuto(ns.L.MSG_SESSION_EXPIRED_CLOSED)
        return
    end

    if IsInRaid and IsInRaid() then
        wasInRaidRuntime = true
    end

    if s.hourlyAuto then
        local cfg = Database.GetConfig()
        local now = time()
        if (s.nextHourlyAt or 0) <= (now - 120) then
            s.nextHourlyAt = now + (cfg.timedIntervalMin or 60) * 60
        end
        ensureHourlyTicker()
    end

    if C_Timer and C_Timer.After then
        C_Timer.After(6, function()
            local cur = getSession()
            if not (cur and cur.active) then return end
            if not (IsInRaid and IsInRaid()) then
                Attendance.CloseSessionAuto(ns.L.MSG_SESSION_LEFT_CLOSED)
                return
            end
            local okCtx, _, stats = Attendance.ValidateRaidContext(true)
            if not okCtx and not (stats and stats.pending) then
                Attendance.CloseSessionAuto(ns.L.MSG_SESSION_LEFT_CLOSED)
                return
            end
            wasInRaidRuntime = true
            if Security.IsOfficer() then
                Util.Print(string.format(ns.L.MSG_SESSION_RESUMED, cur.instanceName or ns.L.RAID_GENERIC, cur.bossKills or 0))
            end
            Database.Notify("ATTENDANCE_UPDATED")
        end)
    end
    Database.Notify("ATTENDANCE_UPDATED")
end

--- Inicia sesión de raid (opcionalmente entrega bono inicial).
function Attendance.StartSession(awardStartBonus, awardOnTimeBonus)
    local okAuth, errMsg = Security.IsOfficer()
    if not okAuth then return false, errMsg end

    local okCtx, ctxErr = Attendance.ValidateRaidContext(false)
    if not okCtx then return false, ctxErr end

    local s = getSession()
    s.active = true
    s.startedAt = time()
    s.bossKills = 0
    s.instanceName = (GetInstanceInfo and Util.Plain(select(1, GetInstanceInfo()))) or (GetRealZoneText and Util.Plain(GetRealZoneText())) or ns.L.BAND_GENERIC
    wasInRaidRuntime = true

    local cfg = Database.GetConfig()
    if cfg.timedBonus > 0 then
        Attendance.SetHourlyAuto(true)
    end

    if awardStartBonus and (cfg.startRaidBonus or 0) > 0 then
        Attendance.AwardRaidBonus(ns.TX_KINDS.RAID_START, cfg.startRaidBonus, ns.L.REASON_RAID_START .. s.instanceName, true)
    end
    if awardOnTimeBonus and (cfg.onTimeBonus or 0) > 0 then
        Attendance.AwardRaidBonus(ns.TX_KINDS.ON_TIME, cfg.onTimeBonus, ns.L.REASON_ON_TIME, true)
    end

    if ns.Comms and ns.Comms.BroadcastSessionState then
        ns.Comms.BroadcastSessionState()
    end
    Database.Notify("ATTENDANCE_UPDATED")
    return true
end

function Attendance.EndSession(awardEndBonus)
    local okAuth, errMsg = Security.IsOfficer()
    if not okAuth then return false, errMsg end

    local s = getSession()
    if not s.active then
        return false, ns.L.ERR_NO_ACTIVE_RAID
    end

    local cfg = Database.GetConfig()
    if awardEndBonus and (cfg.endRaidBonus or 0) > 0 and Attendance.ValidateRaidContext(false) then
        Attendance.AwardRaidBonus(ns.TX_KINDS.RAID_END, cfg.endRaidBonus, ns.L.REASON_RAID_END .. (s.instanceName or ns.L.BAND_GENERIC), true)
    end

    s.active = false
    s.hourlyAuto = false
    s.nextHourlyAt = 0
    wasInRaidRuntime = false
    if ns.Comms and ns.Comms.BroadcastSessionState then
        ns.Comms.BroadcastSessionState()
    end
    Database.Notify("ATTENDANCE_UPDATED")
    return true
end

--- Activa o desactiva el tick automático por horas.
function Attendance.SetHourlyAuto(enabled)
    local okAuth, errMsg = Security.IsOfficer()
    if not okAuth then return false, errMsg end

    local cfg = Database.GetConfig()
    local s = getSession()
    if enabled and not s.active then
        return false, ns.L.ERR_NO_ACTIVE_RAID
    end
    s.hourlyAuto = enabled and true or false
    if s.hourlyAuto then
        s.nextHourlyAt = time() + (cfg.timedIntervalMin or 60) * 60
        ensureHourlyTicker()
    else
        s.nextHourlyAt = 0
    end
    if ns.Comms and ns.Comms.BroadcastSessionState then
        ns.Comms.BroadcastSessionState()
    end
    Database.Notify("ATTENDANCE_UPDATED")
    return true
end

--- Registra un kill de jefe manual desde el Panel de Oficiales durante una raid activa.
function Attendance.AwardManualBossKill()
    local okAuth, errMsg = Security.IsOfficer()
    if not okAuth then return false, errMsg end

    local s = getSession()
    if not (s and s.active) then
        return false, ns.L.ERR_NO_ACTIVE_RAID
    end

    local okCtx, ctxErr = Attendance.ValidateRaidContext(false)
    if not okCtx then return false, ctxErr end

    local cfg = Database.GetConfig()
    local ok, res = Attendance.AwardRaidBonus(ns.TX_KINDS.BOSS_KILL, cfg.bossKillBonus, ns.L.REASON_BOSS_KILL_MANUAL, true)
    if not ok then
        return false, res
    end

    s.bossKills = (s.bossKills or 0) + 1
    if ns.Comms and ns.Comms.BroadcastSessionState then
        ns.Comms.BroadcastSessionState()
    end
    Database.Notify("ATTENDANCE_UPDATED")
    return true, res
end

--- Gestión del Banquillo (Standby / Bench).
function Attendance.AddBench(playerName)
    local okAuth, errMsg = Security.IsOfficer()
    if not okAuth then return false, errMsg end

    local norm = Util.NormalizeName(playerName)
    if not norm then return false, ns.L.ERR_INVALID_PLAYER end

    local gInfo = Security.GetGuildMemberInfo and Security.GetGuildMemberInfo(norm)
    local rStatus = Security.GetRaidMemberStatus and Security.GetRaidMemberStatus(norm)
    local cls = (gInfo and gInfo.classFile) or (rStatus and rStatus.classFile)
    local isGuild = Security.IsGuildMember and Security.IsGuildMember(norm, rStatus and rStatus.unit)
    Database.EnsurePlayer(norm, cls, nil, nil, not isGuild)
    local db = Database.Get()
    db.bench[norm] = { addedAt = time(), addedBy = Util.GetMyName() or ns.L.OFFICER_GENERIC }
    Database.BumpRevision()
    ns.Comms.BroadcastBench()
    Database.Notify("ATTENDANCE_UPDATED")
    return true
end

function Attendance.RemoveBench(playerName)
    local okAuth, errMsg = Security.IsOfficer()
    if not okAuth then return false, errMsg end

    local norm = Util.NormalizeName(playerName)
    if not norm then return false end
    local db = Database.Get()
    db.bench[norm] = nil
    Database.BumpRevision()
    ns.Comms.BroadcastBench()
    Database.Notify("ATTENDANCE_UPDATED")
    return true
end

function Attendance.ClearBench()
    local okAuth, errMsg = Security.IsOfficer()
    if not okAuth then return false, errMsg end
    local db = Database.Get()
    db.bench = {}
    Database.BumpRevision()
    ns.Comms.BroadcastBench()
    Database.Notify("ATTENDANCE_UPDATED")
    return true
end

--- Maneja eventos ENCOUNTER_END y BOSS_KILL con deduplicación, sesión obligatoria y autoridad única.
function Attendance.OnEncounterEvent(event, encounterID, encounterName, difficultyID, groupSize, success)
    local s = getSession()
    if not (s and s.active) then return end
    if not (IsInRaid and IsInRaid()) then return end

    local cfg = Database.GetConfig()
    if not cfg.autoAwardBossKill then return end
    if not Attendance.ValidateRaidContext(false) then return end

    local id = tonumber(Util.Plain(encounterID))
    local name = Util.Plain(encounterName) or (id and string.format(ns.L.BOSS_HASH, id)) or ns.L.RAID_BOSS_GENERIC
    local isKill = (event == "BOSS_KILL") or (Util.Plain(success) == 1 or Util.Plain(success) == true)

    -- Deduplicación por ID o nombre en ventana de 45s (ENCOUNTER_END + BOSS_KILL pueden disparar juntos)
    local now = time()
    local key = tostring(id or name:lower())
    if recentEncounters[key] and (now - recentEncounters[key]) < ns.BOSS_DEDUP_WINDOW then
        return
    end

    if isKill then
        recentEncounters[key] = now
        s.bossKills = (s.bossKills or 0) + 1
        Database.Notify("ATTENDANCE_UPDATED")

        local isAuth = Security.AmIDesignatedAuthority()
        if (cfg.bossKillBonus or 0) > 0 and isAuth then
            Attendance.AwardRaidBonus(ns.TX_KINDS.BOSS_KILL, cfg.bossKillBonus, ns.L.REASON_BOSS_KILL .. name, true)
        end
        if isAuth and ns.Comms and ns.Comms.BroadcastSessionState then
            ns.Comms.BroadcastSessionState()
        end
    else
        -- Wipe en progreso
        if (cfg.wipeBonus or 0) > 0 and Security.AmIDesignatedAuthority() then
            local cooldown = (cfg.wipeCooldownMin or 15) * 60
            if (now - lastWipeAwardAt) >= cooldown then
                lastWipeAwardAt = now
                Attendance.AwardRaidBonus(ns.TX_KINDS.WIPE, cfg.wipeBonus, ns.L.REASON_WIPE_PROGRESS .. name, true)
            end
        end
    end
end
