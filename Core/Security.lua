-- Seguridad, verificación de rango en "Legión de las Sombras" y autoridad de banda.
local ADDON, ns = ...

local Security = {}
ns.Security = Security

local Util = ns.Util
local pcall, pairs, ipairs, tonumber = pcall, pairs, ipairs, tonumber

-- Caché del roster de hermandad: [normalizedName] = { name, rankName, rankIndex, level, classFile, online, zone, note, officerNote }
local guildRosterCache = {}
local guildNameCache = nil
local lastRosterScanAt = 0

--- Devuelve el nombre actual de la hermandad del jugador (puede ser nil justo al loguear).
function Security.GetCurrentGuildName()
    if not (IsInGuild and IsInGuild()) then
        guildNameCache = nil
        return nil
    end
    if type(GetGuildInfo) == "function" then
        local ok, gName = pcall(GetGuildInfo, "player")
        gName = ok and Util.Plain(gName) or nil
        if type(gName) == "string" and gName ~= "" then
            guildNameCache = gName
        end
    end
    return guildNameCache
end

--- Comprueba si el jugador pertenece a la hermandad configurada (por defecto "Legión de las Sombras").
function Security.IsInConfiguredGuild()
    local cfg = ns.Database and ns.Database.GetConfig and ns.Database.GetConfig() or ns.DEFAULT_CONFIG
    local targetGuild = (cfg and cfg.guildName) or "Legión de las Sombras"
    if not (IsInGuild and IsInGuild()) then
        return false, ns.L.ERR_NO_GUILD
    end
    local current = Security.GetCurrentGuildName()
    if not current then
        -- La info de hermandad aún se está cargando tras el login
        return true, nil, true
    end
    if current:lower() == targetGuild:lower() then
        return true, nil, false
    end
    return false, string.format(ns.L.ERR_NOT_IN_GUILD, targetGuild), false
end

--- Escanea y cachea el roster completo de la hermandad.
function Security.RefreshGuildRoster()
    if not (IsInGuild and IsInGuild()) then
        guildRosterCache = {}
        guildNameCache = nil
        return 0
    end

    Security.GetCurrentGuildName()
    local okN, total = pcall(GetNumGuildMembers)
    total = (okN and tonumber(Util.Plain(total))) or 0
    if total <= 0 then return 0 end

    local newCache = {}
    local count = 0
    for i = 1, total do
        local ok, rawName, rankName, rankIndex, level, _, zone, note, officerNote, isOnline, _, classFile = pcall(GetGuildRosterInfo, i)
        if ok then
            local name = Util.NormalizeName(rawName)
            if name then
                rankIndex = tonumber(Util.Plain(rankIndex)) or 9
                rankName = Util.Plain(rankName) or ""
                classFile = Util.Plain(classFile) or "UNKNOWN"
                level = tonumber(Util.Plain(level)) or 0
                isOnline = Util.Plain(isOnline) and true or false
                zone = Util.Plain(zone) or ""
                note = Util.Plain(note) or ""
                officerNote = Util.Plain(officerNote) or ""

                newCache[name] = {
                    name = name,
                    rankName = rankName,
                    rankIndex = rankIndex,
                    level = level,
                    classFile = classFile,
                    online = isOnline,
                    zone = zone,
                    note = note,
                    officerNote = officerNote,
                }
                count = count + 1
            end
        end
    end

    if count > 0 then
        guildRosterCache = newCache
        lastRosterScanAt = time()

        -- Actualizar metadatos de clase/rango para miembros ya registrados en la BD sin tocar su DKP
        local db = ns.Database and ns.Database.Get and ns.Database.Get()
        if db and db.players then
            local isEmpty = (next(db.players) == nil)
            local inTargetGuild, _, pending = Security.IsInConfiguredGuild()
            local autoFill = (not db.guildAutoLoaded) and isEmpty and inTargetGuild and not pending and Security.IsOfficer()

            for name, info in pairs(guildRosterCache) do
                local p = db.players[name]
                if p then
                    if info.classFile ~= "UNKNOWN" then p.class = info.classFile end
                    p.rankName = info.rankName
                    p.rankIndex = info.rankIndex
                    if info.online then p.lastSeen = time() end
                elseif autoFill then
                    ns.Database.EnsurePlayer(name, info.classFile, info.rankName, info.rankIndex)
                end
            end
            if autoFill then
                db.guildAutoLoaded = true
            end
        end
    end

    return count
end

--- Carga todos los miembros actuales de la hermandad en la tabla de DKP (sin sobrescribir saldos existentes).
function Security.ImportGuildRosterToDB()
    local okAuth, errMsg = Security.IsOfficer()
    if not okAuth then return false, errMsg end

    local cfg = ns.Database.GetConfig()
    if cfg.enforceGuildCheck then
        local inGuild, gErr = Security.IsInConfiguredGuild()
        if not inGuild then return false, gErr end
    end

    Util.RequestGuildRoster()
    local total = Security.RefreshGuildRoster()
    if total == 0 then
        return false, ns.L.ERR_GUILD_EMPTY_ROSTER
    end

    local db = ns.Database.Get()
    db.guildAutoLoaded = true
    local added = 0
    for name, info in pairs(guildRosterCache) do
        if not db.players[name] then
            added = added + 1
        end
        ns.Database.EnsurePlayer(name, info.classFile, info.rankName, info.rankIndex)
    end

    if added > 0 then
        ns.Database.BumpRevision(Util.GetMyName())
        ns.Database.Notify("DB_UPDATED")
        if ns.Comms and ns.Comms.BroadcastFullSync then
            ns.Comms.BroadcastFullSync(nil, nil, true)
        end
    else
        ns.Database.Notify("DB_UPDATED")
    end

    return true, added, total
end

function Security.GetGuildMemberInfo(playerName)
    local norm = Util.NormalizeName(playerName)
    if not norm then return nil end
    if guildRosterCache[norm] then return guildRosterCache[norm] end
    for k, v in pairs(guildRosterCache) do
        if k:lower() == norm:lower() then return v end
    end
    return nil
end

--- Comprueba de forma segura si un jugador pertenece a la hermandad configurada.
function Security.IsGuildMember(playerName, unitToken)
    local norm = Util.NormalizeName(playerName)
    if not norm then return false end

    local cfg = ns.Database and ns.Database.GetConfig and ns.Database.GetConfig() or ns.DEFAULT_CONFIG
    local targetGuild = (cfg and cfg.guildName) or "Legión de las Sombras"
    local inTarget, _, pending = Security.IsInConfiguredGuild()

    if inTarget and not pending and Security.GetGuildMemberInfo(norm) then
        return true
    end

    if unitToken then
        if inTarget and not pending and type(UnitIsInMyGuild) == "function" then
            local okSame, same = pcall(UnitIsInMyGuild, unitToken)
            if okSame and Util.Plain(same) == true then
                return true
            end
        end
        if type(GetGuildInfo) == "function" then
            local okG, gName = pcall(GetGuildInfo, unitToken)
            gName = okG and Util.Plain(gName) or nil
            if type(gName) == "string" and gName ~= "" and gName:lower() == targetGuild:lower() then
                return true
            end
        end
    end

    if inTarget and not pending and Util.SamePlayer(norm, Util.GetMyName()) then
        return true
    end

    return false
end

function Security.GetGuildRosterCache()
    return guildRosterCache, lastRosterScanAt
end

--- Obtiene información de banda de un jugador si está en el grupo actual.
function Security.GetRaidMemberStatus(playerName)
    local norm = Util.NormalizeName(playerName)
    if not norm then return nil end
    local num = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    if num <= 0 then return nil end

    local inRaid = IsInRaid and IsInRaid()
    for i = 1, num do
        if inRaid then
            local ok, rName, rank, subgroup, level, _, classFile, zone, online, isDead, role, isML = pcall(GetRaidRosterInfo, i)
            if ok then
                local unit = "raid" .. i
                local full = Util.GetUnitFullName(unit) or Util.NormalizeName(rName)
                if full and full:lower() == norm:lower() then
                    return {
                        name = full,
                        raidIndex = i,
                        unit = unit,
                        raidRank = tonumber(Util.Plain(rank)) or 0, -- 2 = RL, 1 = Assist, 0 = Member
                        subgroup = tonumber(Util.Plain(subgroup)) or 1,
                        classFile = Util.Plain(classFile) or Util.GetUnitClassFile(unit),
                        zone = Util.Plain(zone) or "",
                        online = Util.Plain(online) and true or false,
                        isML = Util.Plain(isML) and true or false,
                    }
                end
            end
        else
            local unit = (i == 1) and "player" or ("party" .. (i - 1))
            local full = Util.GetUnitFullName(unit)
            if full and full:lower() == norm:lower() then
                local isLeader = UnitIsGroupLeader and UnitIsGroupLeader(unit) and true or false
                local _, partyML = Util.GetLootMethodSafe()
                local isML = (partyML == 0 and unit == "player") or (partyML and unit == ("party" .. partyML))
                return {
                    name = full,
                    raidIndex = i,
                    unit = unit,
                    raidRank = isLeader and 2 or 0,
                    subgroup = 1,
                    classFile = Util.GetUnitClassFile(unit),
                    zone = "",
                    online = UnitIsConnected and (UnitIsConnected(unit) and true or false) or true,
                    isML = isML and true or false,
                }
            end
        end
    end
    return nil
end

--- Verificación ESTRICTA de Oficial de la Hermandad (no incluye RL/ML/Asistente delegados).
--- Obligatoria para eliminar jugadores del roster o ejecutar el Reinicio de Fábrica.
function Security.IsGuildOfficer(playerName)
    local norm = Util.NormalizeName(playerName) or Util.GetMyName()
    if not norm then return false, ns.L.UNKNOWN_CHAR end

    local cfg = ns.Database and ns.Database.GetConfig and ns.Database.GetConfig() or ns.DEFAULT_CONFIG
    local maxRank = cfg.maxOfficerRankIndex or 2
    local isSelf = Util.SamePlayer(norm, Util.GetMyName())

    if cfg.enforceGuildCheck then
        if isSelf then
            local inGuild, errMsg, pending = Security.IsInConfiguredGuild()
            if not inGuild then
                return false, errMsg
            end
            if pending then
                return false, ns.L.ERR_GUILD_LOADING
            end
        elseif not Security.GetGuildMemberInfo(norm) then
            return false, string.format(ns.L.ERR_NOT_IN_GUILD, cfg.guildName or ns.L.GUILD_DEFAULT)
        end
    elseif isSelf and not (IsInGuild and IsInGuild()) then
        return false, ns.L.ERR_GUILD_OFFICER_NEED_GUILD
    end

    local gInfo = Security.GetGuildMemberInfo(norm)
    if gInfo then
        if gInfo.rankIndex <= maxRank then
            return true, gInfo.rankName ~= "" and gInfo.rankName or string.format(ns.L.ROLE_OFFICER_RANK_FMT, gInfo.rankIndex)
        end
        return false, string.format(ns.L.ERR_GUILD_OFFICER_RANK, gInfo.rankIndex, maxRank)
    end

    if isSelf and IsInGuild and IsInGuild() and type(GetGuildInfo) == "function" then
        local ok, _, rankName, rankIndex = pcall(GetGuildInfo, "player")
        local idx = ok and tonumber(Util.Plain(rankIndex)) or nil
        if idx then
            if idx <= maxRank then
                return true, Util.Plain(rankName) or string.format(ns.L.ROLE_OFFICER_RANK_FMT, idx)
            end
            return false, string.format(ns.L.ERR_GUILD_OFFICER_RANK, idx, maxRank)
        end
    end

    return false, ns.L.ERR_GUILD_OFFICER_ONLY
end

--- Determina si un jugador tiene permisos de Oficial / Master DKP para modificar puntos o subastar.
function Security.IsOfficer(playerName)
    local norm = Util.NormalizeName(playerName) or Util.GetMyName()
    if not norm then return false, ns.L.UNKNOWN_CHAR end

    local cfg = ns.Database and ns.Database.GetConfig and ns.Database.GetConfig() or ns.DEFAULT_CONFIG
    local isSelf = Util.SamePlayer(norm, Util.GetMyName())

    if cfg.enforceGuildCheck then
        if isSelf then
            local inGuild, errMsg = Security.IsInConfiguredGuild()
            if not inGuild then
                return false, errMsg
            end
        else
            if next(guildRosterCache) ~= nil and not Security.GetGuildMemberInfo(norm) then
                return false, string.format(ns.L.ERR_NOT_IN_GUILD, cfg.guildName)
            end
        end
    end

    -- 1. Lista blanca explícita de jugadores de confianza
    if cfg.trustedPlayers then
        for trusted, enabled in pairs(cfg.trustedPlayers) do
            if enabled and Util.SamePlayer(trusted, norm) then
                return true, ns.L.ROLE_TRUSTED
            end
        end
    end

    -- 2. Rango en la hermandad Legión de las Sombras
    local gInfo = Security.GetGuildMemberInfo(norm)
    if gInfo and gInfo.rankIndex <= (cfg.maxOfficerRankIndex or 2) then
        return true, gInfo.rankName ~= "" and gInfo.rankName or string.format(ns.L.ROLE_RANK_FMT, gInfo.rankIndex)
    end

    -- Fallback directo cuando es el jugador local y el roster de guild aún no respondió
    if isSelf and IsInGuild and IsInGuild() and type(GetGuildInfo) == "function" then
        local ok, _, rankName, rankIndex = pcall(GetGuildInfo, "player")
        local myRankIdx = ok and tonumber(Util.Plain(rankIndex)) or nil
        if myRankIdx and myRankIdx <= (cfg.maxOfficerRankIndex or 2) then
            return true, Util.Plain(rankName) or string.format(ns.L.ROLE_RANK_FMT, myRankIdx)
        end
    end

    -- 3. Permisos delegados en Raid (solo si pertenece a la hermandad cuando enforceGuildCheck está activo)
    local inGuildOk = (not cfg.enforceGuildCheck) or (gInfo ~= nil) or (isSelf and Security.IsInConfiguredGuild())
    if inGuildOk then
        local rStatus = Security.GetRaidMemberStatus(norm)
        if rStatus then
            if cfg.allowMasterLooter and rStatus.isML then
                return true, ns.L.ROLE_MASTER_LOOTER
            end
            if cfg.allowRaidLeader and rStatus.raidRank == 2 then
                return true, ns.L.ROLE_RAID_LEADER
            end
            if cfg.allowRaidAssist and rStatus.raidRank >= 1 then
                return true, ns.L.ROLE_RAID_ASSIST
            end
        end
    end

    return false, string.format(ns.L.ERR_NO_PERMISSION, cfg.guildName or ns.L.GUILD_DEFAULT)
end

--- Determina si el jugador puede lanzar, gestionar y adjudicar subastas de botín en la raid actual.
--- Incluye Oficiales y además al Master Looter / Subastador delegado por un Oficial en la banda.
function Security.CanAuction(playerName)
    local norm = Util.NormalizeName(playerName) or Util.GetMyName()
    if not norm then return false, ns.L.UNKNOWN_CHAR end

    local isOff, offReason = Security.IsOfficer(norm)
    if isOff then
        return true, offReason
    end

    local cfg = ns.Database and ns.Database.GetConfig and ns.Database.GetConfig() or ns.DEFAULT_CONFIG
    local rStatus = Security.GetRaidMemberStatus(norm)

    if cfg.delegatedML and cfg.delegatedML ~= "" and Util.SamePlayer(norm, cfg.delegatedML) and rStatus then
        return true, ns.L.ROLE_DELEGATED_ML
    end

    if cfg.allowMasterLooter and rStatus and rStatus.isML then
        return true, ns.L.ROLE_MASTER_LOOTER
    end

    return false, offReason
end

--- Comprueba si un mensaje autorizado recibido por red es legítimo.
function Security.IsAuthorizedSender(senderName)
    local ok = Security.IsOfficer(senderName)
    return ok
end

--- Elige de forma determinista un único Oficial online en raid para automatismos (Boss Kills / Tick horario)
--- evitando que varios oficiales otorguen DKP duplicados por el mismo jefe.
function Security.GetDesignatedRaidAuthority()
    local num = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    if num <= 0 or not (IsInRaid and IsInRaid() or IsInGroup and IsInGroup()) then
        return nil
    end

    local candidates = {}
    local inRaid = IsInRaid and IsInRaid()
    for i = 1, num do
        local unit = inRaid and ("raid" .. i) or ((i == 1) and "player" or ("party" .. (i - 1)))
        local name = Util.GetUnitFullName(unit)
        local online = (not UnitIsConnected) or (UnitIsConnected(unit) and true or false)
        if name and online and Security.IsOfficer(name) then
            local rStatus = Security.GetRaidMemberStatus(name)
            local gInfo = Security.GetGuildMemberInfo(name)
            -- Prioridad: ML (0) > RL (1) > resto (2); luego menor rankIndex de guild; luego orden alfabético
            local prio = 2
            if rStatus and rStatus.isML then
                prio = 0
            elseif rStatus and rStatus.raidRank == 2 then
                prio = 1
            end
            candidates[#candidates + 1] = {
                name = name,
                prio = prio,
                guildRank = gInfo and gInfo.rankIndex or 9,
                sortKey = name:lower(),
            }
        end
    end

    if #candidates == 0 then return nil end
    table.sort(candidates, function(a, b)
        if a.prio ~= b.prio then return a.prio < b.prio end
        if a.guildRank ~= b.guildRank then return a.guildRank < b.guildRank end
        return a.sortKey < b.sortKey
    end)

    return candidates[1].name
end

function Security.AmIDesignatedAuthority()
    local me = Util.GetMyName()
    local auth = Security.GetDesignatedRaidAuthority()
    return me ~= nil and auth ~= nil and Util.SamePlayer(me, auth)
end
