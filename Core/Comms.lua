-- Protocolo de sincronización en tiempo real para Raid Completa Sincronizada (WoW Forever 16001).
-- Incluye fragmentación (chunking <= 255B), cola de prioridad (subastas primero) y control de throttling.
local ADDON, ns = ...

local Comms = {}
ns.Comms = Comms

local Util = ns.Util
local Codec = ns.Codec
local Database = ns.Database
local Security = ns.Security

local pcall, type, tostring, tonumber = pcall, type, tostring, tonumber
local pairs, ipairs, concat = pairs, ipairs, table.concat

local highQueue = {}
local normalQueue = {}
local incomingBuffers = {} -- [sender:msgId] = { total = n, received = k, parts = {}, createdAt = GetTime() }
local peerInfo = {}        -- [normName] = { version, revision, checksum, lastSeen, rawSender }

local msgSeq = 0
local pausedUntil = 0
local lastRaidFullSyncAt = 0
local lastReqSyncAt = 0
local newerVersionNotified = nil
local tickerActive = false

local function getGroupChannel()
    if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        return "INSTANCE_CHAT"
    elseif IsInRaid and IsInRaid() then
        return "RAID"
    elseif IsInGroup and IsInGroup() then
        return "PARTY"
    end
    return nil
end

function Comms.GetPeerInfo()
    return peerInfo
end

function Comms.GetQueueLength()
    return #highQueue + #normalQueue
end

local function isNewerSemver(theirs, ours)
    if type(theirs) ~= "string" or type(ours) ~= "string" then return false end
    local a1, a2, a3 = theirs:match("^(%d+)%.(%d+)%.(%d+)$")
    local b1, b2, b3 = ours:match("^(%d+)%.(%d+)%.(%d+)$")
    if not (a1 and b1) then return false end
    local t = { tonumber(a1), tonumber(a2), tonumber(a3) }
    local o = { tonumber(b1), tonumber(b2), tonumber(b3) }
    for i = 1, 3 do
        if t[i] ~= o[i] then return t[i] > o[i] end
    end
    return false
end

--- Encola un mensaje ya formateado dividiéndolo en fragmentos si supera el límite de bytes.
local function enqueueRaw(op, payloadStr, channel, target, priority)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    if not channel then return end
    if channel == "GUILD" and not (IsInGuild and IsInGuild()) then return end

    local full = op .. "|" .. (payloadStr or "")
    local q = (priority == "HIGH") and highQueue or normalQueue

    if #full <= ns.COMM_CHUNK_PAYLOAD then
        q[#q + 1] = {
            wire = "S|" .. full,
            channel = channel,
            target = target,
        }
    else
        msgSeq = msgSeq + 1
        local salt = math.floor(((GetTime and GetTime() or time()) * 10) % 65535)
        local msgId = string.format("%x_%d", salt, msgSeq)
        local chunkSize = ns.COMM_CHUNK_PAYLOAD
        local total = math.ceil(#full / chunkSize)
        for idx = 1, total do
            local slice = full:sub((idx - 1) * chunkSize + 1, idx * chunkSize)
            q[#q + 1] = {
                wire = concat({ "C", msgId, idx .. "/" .. total, slice }, "|"),
                channel = channel,
                target = target,
            }
        end
    end

    Database.Notify("COMMS_UPDATED")
end

--- Procesa la cola respetando la prioridad y el throttling del servidor Forever.
local function pumpQueues()
    local now = GetTime and GetTime() or 0
    -- Limpiar buffers de ensamblado caducados incluso sin tráfico saliente
    for key, buf in pairs(incomingBuffers) do
        if (now - (buf.createdAt or 0)) > ns.COMM_CHUNK_TTL then
            incomingBuffers[key] = nil
        end
    end

    if now < pausedUntil then return end
    if #highQueue == 0 and #normalQueue == 0 then return end

    local sentThisTick = 0
    while sentThisTick < ns.COMM_BURST_MAX do
        local item = (#highQueue > 0 and highQueue[1]) or (#normalQueue > 0 and normalQueue[1]) or nil
        if not item then break end

        local ok, res = pcall(C_ChatInfo.SendAddonMessage, ns.COMM_PREFIX, item.wire, item.channel, item.target)
        res = ok and Util.Plain(res) or nil

        if ok and res == 3 then
            -- Throttled por el cliente: conservar en cola y esperar backoff
            pausedUntil = now + ns.COMM_THROTTLE_BACKOFF
            break
        elseif ok and (res == 0 or res == nil) then
            if #highQueue > 0 and highQueue[1] == item then
                table.remove(highQueue, 1)
            else
                table.remove(normalQueue, 1)
            end
            sentThisTick = sentThisTick + 1
        else
            -- Canal inválido / no en grupo / rechazado: descartar para no atascar la cola
            if #highQueue > 0 and highQueue[1] == item then
                table.remove(highQueue, 1)
            else
                table.remove(normalQueue, 1)
            end
        end
    end

    if #highQueue == 0 and #normalQueue == 0 then
        Database.Notify("COMMS_UPDATED")
    end
end

function Comms.Start()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, ns.COMM_PREFIX)
    end
    if not tickerActive and C_Timer and C_Timer.NewTicker then
        tickerActive = true
        C_Timer.NewTicker(ns.COMM_TICK_INTERVAL, pumpQueues)
    end
end

--- Envía un mensaje a Raid/Party o Guild o Whisper con la prioridad adecuada.
function Comms.Send(op, payloadStr, channel, target, priority)
    enqueueRaw(op, payloadStr, channel, target, priority)
    pumpQueues()
end

function Comms.SendGroupOrGuild(op, payloadStr, priority)
    local grp = getGroupChannel()
    if grp then
        Comms.Send(op, payloadStr, grp, nil, priority)
    elseif IsInGuild and IsInGuild() then
        Comms.Send(op, payloadStr, "GUILD", nil, priority)
    end
end

--- Envía latido PING con versión, revisión y checksum.
function Comms.SendPing(channel, target)
    local db = Database.Get()
    local payload = concat({
        ns.VERSION,
        tostring(db.revision or 0),
        Database.ComputeChecksum(),
    }, "|")
    if channel then
        Comms.Send("PING", payload, channel, target, "NORMAL")
    else
        local grp = getGroupChannel()
        if grp then Comms.Send("PING", payload, grp, nil, "NORMAL") end
        if IsInGuild and IsInGuild() then Comms.Send("PING", payload, "GUILD", nil, "NORMAL") end
    end
end

--- Solicita sincronización completa a oficiales online.
function Comms.RequestSync(targetSender)
    local now = GetTime and GetTime() or 0
    if not targetSender and (now - lastReqSyncAt) < 4 then return end
    lastReqSyncAt = now
    local db = Database.Get()
    local payload = tostring(db.revision or 0)
    if targetSender then
        Comms.Send("REQ_SYNC", payload, "WHISPER", targetSender, "NORMAL")
    else
        Comms.SendGroupOrGuild("REQ_SYNC", payload, "NORMAL")
    end
end

--- Difunde el snapshot completo de la BD (solo Oficiales).
function Comms.BroadcastFullSync(targetChannel, targetPlayer, forceCooldownBypass)
    local okAuth, errMsg = Security.IsOfficer()
    if not okAuth then return false, errMsg end

    local now = GetTime and GetTime() or 0
    if not forceCooldownBypass and not targetPlayer and (now - lastRaidFullSyncAt) < 3 then
        return true
    end
    if not targetPlayer then
        lastRaidFullSyncAt = now
    end

    local snapshot = Database.BuildSnapshot(ns.SYNC_LEDGER_CAP)
    local encoded = Codec.Serialize(snapshot)
    local ch = targetChannel or getGroupChannel() or (IsInGuild and IsInGuild() and "GUILD")
    if not ch then return false, ns.L.ERR_NO_COMM_CHANNEL end

    Comms.Send("SYNC_FULL", encoded, ch, targetPlayer, "NORMAL")
    return true
end

--- Difunde una transacción individual en tiempo real tras aplicarse.
function Comms.BroadcastTransaction(tx, rev, revertedTargetId)
    local pkt = Codec.Serialize({
        tx = tx,
        rev = rev,
        revertedTargetId = revertedTargetId,
    })
    local grp = getGroupChannel()
    if grp then Comms.Send("TX_APPLY", pkt, grp, nil, "HIGH") end
    if IsInGuild and IsInGuild() then Comms.Send("TX_APPLY", pkt, "GUILD", nil, "NORMAL") end
end

--- Difunde actualización de configuración de hermandad.
function Comms.BroadcastConfig()
    local okAuth, errMsg = Security.IsGuildOfficer()
    if not okAuth then return false, errMsg end
    local db = Database.Get()
    local pkt = Codec.Serialize({
        rev = db.revision,
        config = db.config,
    })
    local grp = getGroupChannel()
    if grp then Comms.Send("CFG_SYNC", pkt, grp, nil, "HIGH") end
    if IsInGuild and IsInGuild() then Comms.Send("CFG_SYNC", pkt, "GUILD", nil, "NORMAL") end
    return true
end

--- Difunde lista de banquillo activa.
function Comms.BroadcastBench()
    local okAuth = Security.IsOfficer()
    if not okAuth then return end
    local db = Database.Get()
    local pkt = Codec.Serialize({
        rev = db.revision,
        bench = db.bench,
    })
    local grp = getGroupChannel()
    if grp then Comms.Send("BENCH_SYNC", pkt, grp, nil, "NORMAL") end
end

--- Difunde estado actual de la sesión de raid (solo lectura para raiders).
function Comms.BroadcastSessionState()
    if not Security.IsOfficer() then return end
    local db = Database.Get()
    local s = db.session or {}
    local pkt = Codec.Serialize({
        active = s.active == true,
        startedAt = tonumber(s.startedAt) or 0,
        instanceName = s.instanceName or "",
        bossKills = tonumber(s.bossKills) or 0,
        hourlyAuto = s.hourlyAuto == true,
        nextHourlyAt = tonumber(s.nextHourlyAt) or 0,
    })
    local grp = getGroupChannel()
    if grp then Comms.Send("SESSION_SYNC", pkt, grp, nil, "NORMAL") end
end

--- Difunde nota de oficial actualizada de un jugador.
function Comms.BroadcastPlayerNote(playerName, noteText)
    if not Security.IsOfficer() then return end
    local db = Database.Get()
    local pkt = Codec.Serialize({
        name = playerName,
        note = noteText or "",
        rev = db.revision or 0,
    })
    Comms.SendGroupOrGuild("NOTE_SYNC", pkt, "NORMAL")
end

--- Envía sincronización completa únicamente a miembros de banda con revisión inferior o sin ping.
function Comms.BroadcastSyncToDesynced()
    local okAuth, errMsg = Security.IsOfficer()
    if not okAuth then return false, errMsg end

    local snapshot = Database.BuildSnapshot(ns.SYNC_LEDGER_CAP)
    local encoded = Codec.Serialize(snapshot)
    local localRev = Database.Get().revision or 0
    local myName = Util.GetMyName()
    local members = ns.Attendance and ns.Attendance.ScanRaidRoster and ns.Attendance.ScanRaidRoster() or {}
    local sent = 0

    for _, m in ipairs(members) do
        if m.online and m.name and not Util.SamePlayer(m.name, myName) then
            local pr = peerInfo[m.name]
            if pr and (pr.revision or 0) < localRev then
                Comms.Send("SYNC_FULL", encoded, "WHISPER", pr.rawSender or m.name, "NORMAL")
                sent = sent + 1
            end
        end
    end
    return true, sent
end

--- Difunde orden de reinicio total de fábrica a toda la banda y hermandad.
function Comms.BroadcastFactoryReset(newRevision)
    local okAuth, errMsg = Security.IsGuildOfficer()
    if not okAuth then return false, errMsg end
    local payload = tostring(tonumber(newRevision) or (Database.Get().revision or 1))
    local grp = getGroupChannel()
    if grp then Comms.Send("FACTORY_RESET", payload, grp, nil, "HIGH") end
    if IsInGuild and IsInGuild() then Comms.Send("FACTORY_RESET", payload, "GUILD", nil, "HIGH") end
    Comms.BroadcastRaidAlert(string.format(ns.L.MSG_FACTORY_RESET_ALERT, Util.GetMyName() or ns.L.OFFICER_GENERIC), { kind = "DKP_DOWN" })
    return true
end

--- Envía una alerta visual sincronizada a toda la banda (ideal en Forever donde SendChatMessage puede estar restringido).
function Comms.BroadcastRaidAlert(text, meta)
    if type(text) ~= "string" or text == "" then return end
    local payload
    if type(meta) == "table" then
        payload = "A2|" .. Codec.Serialize({
            msg = text,
            kind = meta.kind,
            item = meta.item,
            icon = meta.icon,
        })
    else
        payload = Codec.Escape(text)
    end
    local grp = getGroupChannel()
    if grp then
        Comms.Send("MSG_ALERT", payload, grp, nil, "HIGH")
    end
    Database.Notify("ALERT", text, Util.GetMyName(), meta)
end

--- Procesa un mensaje completo ensamblado.
local function dispatchMessage(op, body, senderNorm, rawSender, channel)
    local myName = Util.GetMyName()
    local isSelf = Util.SamePlayer(senderNorm, myName)
    local db = Database.Get()
    local localRev = db.revision or 0

    if op == "PING" then
        local parts = Util.Split(body, "|")
        local ver = parts[1] or "?"
        local remRev = tonumber(parts[2]) or 0
        local remSum = parts[3] or ""

        peerInfo[senderNorm] = {
            version = ver,
            revision = remRev,
            checksum = remSum,
            lastSeen = GetTime and GetTime() or 0,
            rawSender = rawSender,
        }
        Database.Notify("COMMS_UPDATED")

        if not isSelf then
            if isNewerSemver(ver, ns.VERSION) and newerVersionNotified ~= ver then
                newerVersionNotified = ver
                Util.Print(string.format(ns.L.MSG_NEW_VERSION, ver, ns.VERSION))
            end

            if Security.IsAuthorizedSender(senderNorm) and remRev > localRev then
                Comms.RequestSync(rawSender)
            elseif Security.IsOfficer() and remRev < localRev then
                -- Si estamos en grupo y soy autoridad designada, o si fue por guild whisper
                if channel == "RAID" or channel == "PARTY" or channel == "INSTANCE_CHAT" then
                    if Security.AmIDesignatedAuthority() then
                        Comms.BroadcastFullSync(channel, nil, false)
                    end
                else
                    Comms.BroadcastFullSync("WHISPER", rawSender, true)
                end
            end
        end
        return
    end

    if isSelf then return end

    if op == "REQ_SYNC" then
        local remRev = tonumber(body) or 0
        if Security.IsOfficer() and (localRev > remRev or remRev == 0) then
            local grp = getGroupChannel()
            if grp and (channel == "RAID" or channel == "PARTY" or channel == "INSTANCE_CHAT") then
                if Security.AmIDesignatedAuthority() then
                    Comms.BroadcastFullSync(grp, nil, false)
                end
            else
                Comms.BroadcastFullSync("WHISPER", rawSender, true)
            end
        end
        return
    end

    if op == "SYNC_FULL" then
        if not Security.IsAuthorizedSender(senderNorm) then return end
        local ok, snapshot = Codec.Deserialize(body)
        if ok and type(snapshot) == "table" then
            local applied = Database.ApplySnapshot(snapshot, senderNorm, false)
            if applied then
                local charCfg = Database.GetCharConfig()
                if charCfg.showChatEcho then
                    Util.Print(string.format(ns.L.MSG_SYNC_RECEIVED, senderNorm, snapshot.revision or 0))
                end
            end
        end
        return
    end

    if op == "TX_APPLY" then
        local ok, pkt = Codec.Deserialize(body)
        if not ok or type(pkt) ~= "table" or not pkt.tx then return end
        local kind = pkt.tx.kind
        local okSender = Security.IsAuthorizedSender(senderNorm)
        if not okSender and kind == ns.TX_KINDS.LOOT and Security.CanAuction then
            okSender = Security.CanAuction(senderNorm)
        end
        if not okSender then return end

        local targetKind = pkt.tx.meta and pkt.tx.meta.targetKind
        if (kind == ns.TX_KINDS.REMOVE or targetKind == ns.TX_KINDS.REMOVE
            or kind == ns.TX_KINDS.DECAY or targetKind == ns.TX_KINDS.DECAY)
            and not Security.IsGuildOfficer(senderNorm) then
            return
        end
        local applied, reason = ns.DKP.ApplyRemoteTransaction(pkt.tx, pkt.rev, pkt.revertedTargetId)
        if not applied and reason == "NEED_FULL_SYNC" then
            Comms.RequestSync(rawSender)
        elseif applied and reason == "APPLIED" then
            local charCfg = Database.GetCharConfig()
            local isOutcomeOnly = pkt.tx.meta and pkt.tx.meta.outcome ~= nil
            if (not isOutcomeOnly) and charCfg.showChatEcho and pkt.tx.reason and pkt.tx.reason ~= "" then
                local sign = (pkt.tx.amount or 0) > 0 and "+" or ""
                Util.Print(string.format("[%s] %s (%s%s)", pkt.tx.actor or senderNorm, pkt.tx.reason, sign, tostring(pkt.tx.amount or "")))
            end
        end
        return
    end

    if op == "FACTORY_RESET" then
        if not Security.IsGuildOfficer(senderNorm) then return end
        local remRev = tonumber(body) or 0
        if remRev > (db.revision or 0) then
            Database.FactoryReset(senderNorm, remRev)
            Util.Print(string.format(ns.L.MSG_FACTORY_RESET_REMOTE, senderNorm, remRev))
        end
        return
    end

    if op == "CFG_SYNC" then
        if not Security.IsGuildOfficer(senderNorm) then return end
        local ok, pkt = Codec.Deserialize(body)
        if ok and type(pkt) == "table" and type(pkt.config) == "table" then
            if (tonumber(pkt.rev) or 0) >= localRev then
                Database.ApplyConfig(pkt.config, senderNorm, tonumber(pkt.rev))
                Util.Print(string.format(ns.L.MSG_CONFIG_UPDATED_REMOTE, senderNorm))
            end
        end
        return
    end

    if op == "BENCH_SYNC" then
        if not Security.IsAuthorizedSender(senderNorm) then return end
        local ok, pkt = Codec.Deserialize(body)
        if ok and type(pkt) == "table" and type(pkt.bench) == "table" then
            db.bench = pkt.bench
            db.revision = math.max(localRev, tonumber(pkt.rev) or localRev)
            Database.Notify("ATTENDANCE_UPDATED")
        end
        return
    end

    if op == "SESSION_SYNC" then
        if not Security.IsAuthorizedSender(senderNorm) then return end
        local ok, pkt = Codec.Deserialize(body)
        if ok and type(pkt) == "table" and type(db.session) == "table" then
            local wantActive = pkt.active == true
            if wantActive and not (IsInRaid and IsInRaid()) then
                return
            end
            db.session.active = wantActive
            db.session.startedAt = wantActive and (tonumber(pkt.startedAt) or db.session.startedAt or time()) or 0
            db.session.instanceName = type(pkt.instanceName) == "string" and pkt.instanceName or ""
            db.session.bossKills = tonumber(pkt.bossKills) or 0
            db.session.hourlyAuto = wantActive and (pkt.hourlyAuto == true) or false
            db.session.nextHourlyAt = wantActive and (tonumber(pkt.nextHourlyAt) or 0) or 0
            if wantActive and ns.Attendance and ns.Attendance.OnSessionSyncedActive then
                ns.Attendance.OnSessionSyncedActive()
            end
            Database.Notify("ATTENDANCE_UPDATED")
        end
        return
    end

    if op == "NOTE_SYNC" then
        if not Security.IsAuthorizedSender(senderNorm) then return end
        local ok, pkt = Codec.Deserialize(body)
        if ok and type(pkt) == "table" and pkt.name then
            Database.SetPlayerNote(pkt.name, pkt.note or "", tonumber(pkt.rev) or localRev)
        end
        return
    end

    if op == "MSG_ALERT" then
        if not Security.IsAuthorizedSender(senderNorm) and not (Security.CanAuction and Security.CanAuction(senderNorm)) then return end
        local msg, alertMeta
        if body:sub(1, 3) == "A2|" then
            local ok, pkt = Codec.Deserialize(body:sub(4))
            if ok and type(pkt) == "table" and type(pkt.msg) == "string" then
                msg = pkt.msg
                alertMeta = pkt
            end
        end
        if not msg then
            msg = Codec.Unescape(body)
        end
        Database.Notify("ALERT", msg, senderNorm, alertMeta)
        local charCfg = Database.GetCharConfig()
        if charCfg.showChatEcho then
            Util.Print("|cffffd100" .. msg .. "|r")
        end
        return
    end

    -- Mensajes de subasta en vivo delegados al módulo Auction
    if op:sub(1, 4) == "AUC_" and ns.Auction and ns.Auction.OnCommMessage then
        ns.Auction.OnCommMessage(op, body, senderNorm, rawSender, channel)
    end
end

--- Manejador del evento Blizzard CHAT_MSG_ADDON.
function Comms.OnAddonMessage(prefix, message, channel, sender)
    if prefix ~= ns.COMM_PREFIX then return end
    message = Util.Plain(message)
    sender = Util.Plain(sender)
    channel = Util.Plain(channel)
    if type(message) ~= "string" or type(sender) ~= "string" then return end

    local senderNorm = Util.NormalizeName(sender)
    if not senderNorm then return end

    local kind, rest = message:match("^([SC])|(.+)$")
    if not kind then return end

    local fullPayload
    if kind == "S" then
        fullPayload = rest
    elseif kind == "C" then
        local msgId, idxStr, totalStr, slice = rest:match("^([^|]+)|(%d+)/(%d+)|(.*)$")
        if not msgId then return end
        local idx = tonumber(idxStr)
        local total = tonumber(totalStr)
        if not idx or not total or idx < 1 or idx > total then return end

        local bufKey = senderNorm .. ":" .. msgId
        local buf = incomingBuffers[bufKey]
        if not buf then
            buf = { total = total, received = 0, parts = {}, createdAt = GetTime and GetTime() or 0 }
            incomingBuffers[bufKey] = buf
        end
        if not buf.parts[idx] then
            buf.parts[idx] = slice
            buf.received = buf.received + 1
        end
        if buf.received < buf.total then
            return
        end
        fullPayload = concat(buf.parts)
        incomingBuffers[bufKey] = nil
    end

    if not fullPayload then return end
    local op, body = fullPayload:match("^([^|]+)|(.*)$")
    if not op then op = fullPayload; body = "" end

    dispatchMessage(op, body or "", senderNorm, sender, channel)
end
