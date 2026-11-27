-- Motor transaccional de DKP: asignaciones, Decay Semanal, Rollback y aplicación remota idempotente.
local ADDON, ns = ...

local DKP = {}
ns.DKP = DKP

local Util = ns.Util
local Database = ns.Database
local pairs, ipairs, tonumber = pairs, ipairs, tonumber

local txSequence = 0

local function nextTxId()
    txSequence = txSequence + 1
    return string.format("tx_%d_%d_%s", time(), txSequence, (Util.GetMyName() or "sys"):gsub("%s+", ""):sub(1, 6))
end

--- Obtiene el saldo DKP actual de un jugador.
function DKP.GetBalance(playerName)
    local norm = Util.NormalizeName(playerName)
    if not norm then return 0 end
    local p = Database.GetPlayers()[norm]
    return (p and p.dkp) or 0
end

--- Aplica una tabla de deltas sobre los jugadores y actualiza contadores históricos.
local function applyDeltasToPlayers(deltas, kind, isRollback, meta)
    local players = Database.GetPlayers()
    local now = time()
    local metaClass = type(meta) == "table" and meta.class or nil
    local isManualAdd = type(meta) == "table" and meta.manualAdd == true
    for rawName, delta in pairs(deltas or {}) do
        local d = tonumber(delta) or 0
        local p = Database.EnsurePlayer(rawName, metaClass, nil, nil, isManualAdd)
        if p then
            p.dkp = (p.dkp or 0) + d
            if not isRollback then
                if d > 0 and kind ~= ns.TX_KINDS.DECAY then
                    p.lifetimeEarned = (p.lifetimeEarned or 0) + d
                elseif d < 0 and kind == ns.TX_KINDS.LOOT then
                    p.lifetimeSpent = (p.lifetimeSpent or 0) + math.abs(d)
                end
            else
                -- Al revertir, ajustamos earned/spent de forma simétrica
                if kind == ns.TX_KINDS.LOOT and d > 0 then
                    p.lifetimeSpent = math.max(0, (p.lifetimeSpent or 0) - d)
                elseif d < 0 and kind ~= ns.TX_KINDS.DECAY then
                    p.lifetimeEarned = math.max(0, (p.lifetimeEarned or 0) + d)
                end
            end
            p.lastSeen = now
        end
    end
end

local function commitAndBroadcastTx(kind, deltas, reason, itemLink, summaryAmount, meta, actor)
    local rev = Database.BumpRevision(actor)
    local tx = {
        id = nextTxId(),
        rev = rev,
        ts = time(),
        actor = actor,
        kind = kind,
        reason = reason or "",
        itemLink = itemLink,
        amount = tonumber(summaryAmount) or 0,
        deltas = Util.DeepCopy(deltas or {}),
        meta = meta and Util.DeepCopy(meta) or nil,
        reverted = false,
    }

    Database.PushLedger(tx)
    Database.Notify("LEDGER_UPDATED", tx)
    Database.Notify("DB_UPDATED")

    if ns.Comms and ns.Comms.BroadcastTransaction then
        ns.Comms.BroadcastTransaction(tx, rev)
    end
    return tx
end

--- Ejecuta y registra una transacción autorizada localmente y la difunde a la banda/hermandad.
function DKP.ExecuteTransaction(kind, deltas, reason, itemLink, summaryAmount, meta)
    local okAuth, errMsg = ns.Security.IsOfficer()
    if not okAuth and kind == ns.TX_KINDS.LOOT and ns.Security.CanAuction then
        okAuth, errMsg = ns.Security.CanAuction()
    end
    if not okAuth then
        return false, errMsg
    end

    if type(deltas) ~= "table" or next(deltas) == nil then
        return false, ns.L.ERR_NO_AFFECTED
    end

    local actor = Util.GetMyName() or ns.L.OFFICER_GENERIC
    applyDeltasToPlayers(deltas, kind, false, meta)

    local tx = commitAndBroadcastTx(kind, deltas, reason, itemLink, summaryAmount, meta, actor)
    return true, tx
end

--- Registra en historial un evento de loot sin movimiento de DKP (Desencantado / Basura / Sin Pujas).
function DKP.RecordLootOutcome(reason, itemLink, meta)
    local okAuth, errMsg = ns.Security.IsOfficer()
    if not okAuth and ns.Security.CanAuction then
        okAuth, errMsg = ns.Security.CanAuction()
    end
    if not okAuth then
        return false, errMsg
    end

    local actor = Util.GetMyName() or ns.L.OFFICER_GENERIC
    local tx = commitAndBroadcastTx(ns.TX_KINDS.LOOT, {}, reason, itemLink, 0, meta, actor)
    return true, tx
end

--- Ajuste manual de DKP (+/-) para un jugador (lo registra si aún no existía).
function DKP.AdjustPlayer(playerName, delta, reason, classFile)
    local norm = Util.NormalizeName(playerName)
    local d = Util.Round(tonumber(delta) or 0, "ROUND")
    if not norm then return false, ns.L.ERR_INVALID_PLAYER end
    if d == 0 then return false, ns.L.ERR_INVALID_AMOUNT end

    local isGuild = ns.Security.IsGuildMember and ns.Security.IsGuildMember(norm)
    Database.EnsurePlayer(norm, classFile, nil, nil, not isGuild)
    local deltas = { [norm] = d }
    return DKP.ExecuteTransaction(ns.TX_KINDS.ADJUST, deltas, (reason and reason ~= "" and reason) or ns.L.REASON_MANUAL_ADJUST, nil, d)
end

--- Fija el saldo exacto de un jugador calculando la diferencia automáticamente.
function DKP.SetPlayerBalance(playerName, targetBalance, reason, classFile)
    local norm = Util.NormalizeName(playerName)
    local target = tonumber(targetBalance)
    if not norm then return false, ns.L.ERR_INVALID_PLAYER end
    if not target then return false, ns.L.ERR_INVALID_AMOUNT end

    local isGuild = ns.Security.IsGuildMember and ns.Security.IsGuildMember(norm)
    local p = Database.EnsurePlayer(norm, classFile, nil, nil, not isGuild)
    local current = (p and p.dkp) or 0
    local diff = Util.Round(target, "ROUND") - current
    if diff == 0 then
        Database.Notify("DB_UPDATED")
        return true, nil
    end

    local deltas = { [norm] = diff }
    local label = (reason and reason ~= "" and reason) or string.format(ns.L.REASON_SET_BALANCE, Util.Round(target, "ROUND"))
    return DKP.ExecuteTransaction(ns.TX_KINDS.ADJUST, deltas, label, nil, diff)
end

--- Ajuste masivo uniforme sobre una lista de nombres.
function DKP.AwardList(kind, playerAmounts, reason)
    if type(playerAmounts) ~= "table" or next(playerAmounts) == nil then
        return false, ns.L.ERR_NO_ELIGIBLE
    end
    local count = 0
    local sampleAmount = 0
    for _, amt in pairs(playerAmounts) do
        count = count + 1
        if math.abs(amt) > math.abs(sampleAmount) then
            sampleAmount = amt
        end
    end
    return DKP.ExecuteTransaction(kind, playerAmounts, reason, nil, sampleAmount, { count = count })
end

--- Genera una vista previa exacta del Decay Semanal sin modificar datos.
function DKP.PreviewDecay(overridePct)
    local cfg = Database.GetConfig()
    local pct = Util.Clamp(overridePct or cfg.decayPercent or 10, 1, 90)
    local factor = pct / 100
    local floorVal = tonumber(cfg.decayFloor) or 0
    local decayNeg = cfg.decayNegative == true
    local roundMode = cfg.decayRoundMode or "FLOOR"

    local rows = {}
    local totalReduced = 0
    local affectedCount = 0

    for name, p in pairs(Database.GetPlayers()) do
        local before = tonumber(p.dkp) or 0
        local after = before
        if before > floorVal then
            local rawNew = before * (1 - factor)
            after = math.max(floorVal, Util.Round(rawNew, roundMode))
        elseif before < 0 and decayNeg then
            local rawNew = before * (1 - factor)
            after = math.min(0, Util.Round(rawNew, roundMode))
        end

        local diff = after - before
        if diff ~= 0 then
            affectedCount = affectedCount + 1
            if diff < 0 then
                totalReduced = totalReduced + math.abs(diff)
            end
            rows[#rows + 1] = {
                name = name,
                class = p.class or "UNKNOWN",
                before = before,
                after = after,
                diff = diff,
            }
        end
    end

    table.sort(rows, function(a, b) return a.before > b.before end)

    return {
        percent = pct,
        affectedCount = affectedCount,
        totalReduced = totalReduced,
        rows = rows,
    }
end

--- Comprueba si ya se aplicó un decay recientemente dentro del intervalo semanal.
function DKP.IsDecayInCooldown()
    local db = Database.Get()
    local cfg = Database.GetConfig()
    local last = db.lastDecayAt or 0
    if last <= 0 then return false, 0 end
    local minWait = (cfg.decayIntervalDays or 7) * 86400
    local elapsed = time() - last
    if elapsed < minWait then
        return true, math.ceil((minWait - elapsed) / 86400)
    end
    return false, 0
end

--- Aplica el Decay Semanal a toda la hermandad.
function DKP.ApplyDecay(forceOverride, overridePct)
    local okAuth, errMsg = ns.Security.IsGuildOfficer()
    if not okAuth then return false, errMsg end

    local inCooldown = DKP.IsDecayInCooldown()
    if inCooldown and not forceOverride then
        return false, "DECAY_COOLDOWN"
    end

    local preview = DKP.PreviewDecay(overridePct)
    if preview.affectedCount == 0 then
        return false, ns.L.ERR_NO_MODIFIABLE_DECAY
    end

    local deltas = {}
    for _, row in ipairs(preview.rows) do
        deltas[row.name] = row.diff
    end

    local db = Database.Get()
    local prevLastDecayAt = db.lastDecayAt or 0
    db.lastDecayAt = time()

    local reason = string.format(ns.L.REASON_DECAY_FMT,
        preview.percent, preview.affectedCount, preview.totalReduced)

    local ok, res = DKP.ExecuteTransaction(ns.TX_KINDS.DECAY, deltas, reason, nil, -preview.percent, {
        percent = preview.percent,
        affectedCount = preview.affectedCount,
        totalReduced = preview.totalReduced,
        prevLastDecayAt = prevLastDecayAt,
    })

    if not ok then
        db.lastDecayAt = prevLastDecayAt
        return false, res
    end

    return true, res, preview
end

--- Revierte limpiamente una transacción del historial (incluyendo Loot o Decay completo).
function DKP.RollbackTransaction(txId)
    local okAuth, errMsg = ns.Security.IsOfficer()
    if not okAuth then return false, errMsg end

    local tx = Database.FindTransaction(txId)
    if not tx then return false, ns.L.ERR_TX_NOT_FOUND end
    if tx.reverted then return false, ns.L.ERR_TX_ALREADY_REVERTED end
    if tx.kind == ns.TX_KINDS.ROLLBACK then return false, ns.L.ERR_TX_CANNOT_REVERT_ROLLBACK end
    if tx.kind == ns.TX_KINDS.REMOVE and not ns.Security.IsGuildOfficer() then
        return false, ns.L.ERR_TX_GUILD_OFFICER_UNDO_REMOVE
    end
    if tx.kind == ns.TX_KINDS.DECAY and not ns.Security.IsGuildOfficer() then
        return false, ns.L.ERR_TX_GUILD_OFFICER_DECAY
    end

    local invDeltas = {}
    for name, d in pairs(tx.deltas or {}) do
        invDeltas[name] = -(tonumber(d) or 0)
    end
    if next(invDeltas) == nil then
        return false, ns.L.ERR_TX_NO_DELTAS
    end

    local actor = Util.GetMyName() or ns.L.OFFICER_GENERIC
    local db = Database.Get()
    local rollbackMeta = { targetTxId = tx.id, targetKind = tx.kind }

    if tx.kind == ns.TX_KINDS.REMOVE and tx.meta and tx.meta.removedPlayer then
        local snap = Util.DeepCopy(tx.meta.removedPlayer)
        db.players[snap.name] = snap
        rollbackMeta.restoredPlayer = snap
    elseif tx.kind == ns.TX_KINDS.REMOVE and tx.meta and tx.meta.restoredPlayers then
        rollbackMeta.restoredPlayers = Util.DeepCopy(tx.meta.restoredPlayers)
        for pName, snap in pairs(tx.meta.restoredPlayers) do
            db.players[pName] = Util.DeepCopy(snap)
        end
    else
        applyDeltasToPlayers(invDeltas, tx.kind, true, nil)
    end

    tx.reverted = true
    tx.revertedBy = actor
    tx.revertedAt = time()

    -- Restaurar timestamp de Decay si estamos revirtiendo un Decay
    if tx.kind == ns.TX_KINDS.DECAY and tx.meta and tx.meta.prevLastDecayAt ~= nil then
        db.lastDecayAt = tx.meta.prevLastDecayAt
    end

    local rev = Database.BumpRevision(actor)
    local rollbackTx = {
        id = nextTxId(),
        rev = rev,
        ts = time(),
        actor = actor,
        kind = ns.TX_KINDS.ROLLBACK,
        reason = ns.L.REASON_ROLLBACK_PREFIX .. (tx.reason ~= "" and tx.reason or tx.kind),
        itemLink = tx.itemLink,
        amount = -(tx.amount or 0),
        deltas = invDeltas,
        meta = rollbackMeta,
        reverted = false,
    }

    Database.PushLedger(rollbackTx)
    Database.Notify("LEDGER_UPDATED", rollbackTx)
    Database.Notify("DB_UPDATED")

    if ns.Comms and ns.Comms.BroadcastTransaction then
        ns.Comms.BroadcastTransaction(rollbackTx, rev, tx.id)
    end

    return true, rollbackTx
end

--- Elimina un jugador del roster DKP (SOLO Oficiales del Guild) registrando copia de seguridad en historial.
function DKP.RemovePlayer(playerName, reason)
    local okAuth, errMsg = ns.Security.IsGuildOfficer()
    if not okAuth then return false, errMsg end

    local norm = Util.NormalizeName(playerName)
    if not norm then return false, ns.L.ERR_INVALID_PLAYER end

    local db = Database.Get()
    local existing = db.players[norm]
    if not existing then
        return false, ns.L.ERR_PLAYER_NOT_IN_ROSTER
    end

    local removedSnapshot = Util.DeepCopy(existing)
    local oldDKP = tonumber(existing.dkp) or 0
    local deltas = { [norm] = -oldDKP }

    db.players[norm] = nil
    if db.bench then db.bench[norm] = nil end

    local actor = Util.GetMyName() or ns.L.OFFICER_GENERIC
    local rev = Database.BumpRevision(actor)
    local tx = {
        id = nextTxId(),
        rev = rev,
        ts = time(),
        actor = actor,
        kind = ns.TX_KINDS.REMOVE,
        reason = (reason and reason ~= "" and reason) or string.format(ns.L.REASON_REMOVE_FMT, norm, oldDKP),
        amount = -oldDKP,
        deltas = deltas,
        meta = { removedPlayer = removedSnapshot },
        reverted = false,
    }

    Database.PushLedger(tx)
    Database.Notify("LEDGER_UPDATED", tx)
    Database.Notify("ATTENDANCE_UPDATED")
    Database.Notify("DB_UPDATED")

    if ns.Comms and ns.Comms.BroadcastTransaction then
        ns.Comms.BroadcastTransaction(tx, rev)
    end

    return true, tx
end

--- Reinicia íntegramente la BD de fábrica (SOLO Oficiales del Guild + confirmación exacta "DELETEDKP").
function DKP.FactoryReset(confirmationText)
    local okAuth, errMsg = ns.Security.IsGuildOfficer()
    if not okAuth then return false, errMsg end

    if confirmationText ~= "DELETEDKP" then
        return false, ns.L.ERR_DELETEDKP_EXACT
    end

    local actor = Util.GetMyName() or ns.L.OFFICER_GENERIC
    local newRev = Database.FactoryReset(actor)

    if ns.Comms and ns.Comms.BroadcastFactoryReset then
        ns.Comms.BroadcastFactoryReset(newRev)
    end

    return true, newRev
end

--- Aplica en un cliente receptor una transacción recibida de un oficial autorizado.
function DKP.ApplyRemoteTransaction(tx, remoteRevision, revertedTargetId)
    if type(tx) ~= "table" or not tx.id then return false, "INVALID" end

    -- Evitar duplicados si ya aplicamos esta transacción
    if Database.FindTransaction(tx.id) then
        return true, "ALREADY_APPLIED"
    end

    local db = Database.Get()
    local localRev = db.revision or 0
    local txRev = tonumber(remoteRevision or tx.rev) or 0

    -- Si nos faltan revisiones intermedias, solicitar sincronización completa
    if txRev > localRev + 1 then
        return false, "NEED_FULL_SYNC"
    end

    local isRollback = (tx.kind == ns.TX_KINDS.ROLLBACK)
    local origKind = (isRollback and tx.meta and tx.meta.targetKind) or tx.kind

    if tx.kind == ns.TX_KINDS.REMOVE then
        for name in pairs(tx.deltas or {}) do
            db.players[name] = nil
            if db.bench then db.bench[name] = nil end
        end
    elseif isRollback and origKind == ns.TX_KINDS.REMOVE then
        local multi = tx.meta and tx.meta.restoredPlayers
        if type(multi) == "table" then
            for pName, snap in pairs(multi) do
                if type(snap) == "table" and snap.name then
                    db.players[snap.name] = Util.DeepCopy(snap)
                elseif type(snap) == "table" and pName then
                    db.players[pName] = Util.DeepCopy(snap)
                end
            end
        else
            local snap = tx.meta and tx.meta.restoredPlayer
            if not snap and revertedTargetId then
                local origTx = Database.FindTransaction(revertedTargetId)
                snap = origTx and origTx.meta and origTx.meta.removedPlayer
            end
            if snap and snap.name then
                db.players[snap.name] = Util.DeepCopy(snap)
            end
        end
    else
        applyDeltasToPlayers(tx.deltas, origKind, isRollback, tx.meta)
    end

    if isRollback and revertedTargetId then
        local origTx = Database.FindTransaction(revertedTargetId)
        if origTx then
            origTx.reverted = true
            origTx.revertedBy = tx.actor
            origTx.revertedAt = tx.ts
        end
        if origKind == ns.TX_KINDS.DECAY and tx.meta and tx.meta.targetTxId then
            local origDecay = Database.FindTransaction(tx.meta.targetTxId)
            if origDecay and origDecay.meta and origDecay.meta.prevLastDecayAt ~= nil then
                db.lastDecayAt = origDecay.meta.prevLastDecayAt
            end
        end
    elseif tx.kind == ns.TX_KINDS.DECAY then
        db.lastDecayAt = tx.ts or time()
    end

    db.revision = math.max(localRev, txRev)
    db.lastSyncAt = time()
    db.lastModifiedBy = tx.actor or ""

    Database.PushLedger(tx)
    Database.Notify("LEDGER_UPDATED", tx)
    Database.Notify("DB_UPDATED")
    return true, "APPLIED"
end

--- Reinicia todos los DKP a 0 (acción crítica de oficial, registrada en historial).
function DKP.ResetAllToZero(reason)
    local okAuth, errMsg = ns.Security.IsGuildOfficer()
    if not okAuth then return false, errMsg end

    local deltas = {}
    for name, p in pairs(Database.GetPlayers()) do
        if (p.dkp or 0) ~= 0 then
            deltas[name] = -(p.dkp or 0)
        end
    end
    if next(deltas) == nil then
        return false, ns.L.ERR_ALL_ZERO
    end
    return DKP.ExecuteTransaction(ns.TX_KINDS.ADJUST, deltas, reason or ns.L.REASON_SEASON_RESET, nil, 0)
end

--- Añade manualmente un jugador a la lista DKP (SOLO Oficiales del Guild) con clase y DKP inicial opcional.
function DKP.AddPlayerManual(playerName, initialDKP, classFile, reason)
    local okAuth, errMsg = ns.Security.IsGuildOfficer()
    if not okAuth then return false, errMsg end

    local norm = Util.NormalizeName(playerName)
    if not norm then return false, ns.L.ERR_INVALID_PLAYER end

    local db = Database.Get()
    if db.players and db.players[norm] then
        return false, string.format(ns.L.ERR_PLAYER_ALREADY_IN_ROSTER, norm)
    end

    local amt = 0
    if initialDKP ~= nil and tostring(initialDKP):match("%S") then
        local parsed = tonumber(initialDKP)
        if not parsed then
            return false, ns.L.ERR_INVALID_AMOUNT
        end
        amt = Util.Round(parsed, "ROUND")
    end

    local gInfo = ns.Security.GetGuildMemberInfo and ns.Security.GetGuildMemberInfo(norm)
    local rStatus = ns.Security.GetRaidMemberStatus and ns.Security.GetRaidMemberStatus(norm)
    local cls = classFile
    if not cls or cls == "" or cls == "UNKNOWN" or not ns.CLASS_COLORS_FALLBACK[cls] then
        cls = (gInfo and gInfo.classFile) or (rStatus and rStatus.classFile) or "UNKNOWN"
    end

    local label = (reason and reason ~= "" and reason) or ns.L.REASON_MANUAL_PLAYER_ADD
    local isGuild = ns.Security.IsGuildMember and ns.Security.IsGuildMember(norm, rStatus and rStatus.unit)
    return DKP.ExecuteTransaction(ns.TX_KINDS.ADJUST, { [norm] = amt }, label, nil, amt, {
        manualAdd = true,
        class = cls,
        nonGuild = (not isGuild) or nil,
    })
end

--- Detecta jugadores en lista DKP que NO pertenecen a la hermandad, sin DKP, sin banquillo y sin alta manual/historial.
function DKP.GetNonGuildPurgeCandidates()
    local list = {}
    if not (IsInGuild and IsInGuild()) then
        return list, false
    end
    local inTarget, _, pending = ns.Security.IsInConfiguredGuild()
    if not inTarget or pending then
        return list, false
    end
    local gCache = ns.Security.GetGuildRosterCache and ns.Security.GetGuildRosterCache()
    if not gCache or next(gCache) == nil then
        return list, false
    end

    local referenced = {}
    for _, tx in ipairs(Database.GetLedger()) do
        if type(tx.deltas) == "table" then
            for pName in pairs(tx.deltas) do
                referenced[pName] = true
            end
        end
        if tx.meta and tx.meta.winner then
            local w = Util.NormalizeName(tx.meta.winner)
            if w then referenced[w] = true end
        end
    end

    local db = Database.Get()
    local myName = Util.GetMyName()
    local bench = Database.GetBench()
    for name, p in pairs(Database.GetPlayers()) do
        local isMe = myName and Util.SamePlayer(name, myName)
        local isGuild = ns.Security.IsGuildMember and ns.Security.IsGuildMember(name)
        local isZero = (tonumber(p.dkp) or 0) == 0 and (tonumber(p.lifetimeEarned) or 0) == 0 and (tonumber(p.lifetimeSpent) or 0) == 0
        if (not isMe) and (not isGuild) and (not p.manual) and isZero and (not bench[name]) and (not referenced[name]) then
            list[#list + 1] = { name = name, player = p }
        end
    end

    table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
    return list, true
end

--- Elimina en lote jugadores ajenos al guild sin movimientos/alta manual y sincroniza con la banda/hermandad.
function DKP.PurgeNonGuildPlayers()
    local okAuth, errMsg = ns.Security.IsGuildOfficer()
    if not okAuth then return false, errMsg end

    local candidates, ready = DKP.GetNonGuildPurgeCandidates()
    if not ready or #candidates == 0 then
        return false, ns.L.ERR_NO_NONGUILD_PURGE
    end

    local db = Database.Get()
    local deltas = {}
    local restoredPlayers = {}
    for _, item in ipairs(candidates) do
        deltas[item.name] = 0
        if #candidates <= 40 then
            restoredPlayers[item.name] = Util.DeepCopy(item.player)
        end
        db.players[item.name] = nil
        if db.bench then db.bench[item.name] = nil end
    end

    local actor = Util.GetMyName() or ns.L.OFFICER_GENERIC
    local rev = Database.BumpRevision(actor)
    local tx = {
        id = nextTxId(),
        rev = rev,
        ts = time(),
        actor = actor,
        kind = ns.TX_KINDS.REMOVE,
        reason = string.format(ns.L.REASON_PURGE_NONGUILD_FMT, #candidates),
        amount = 0,
        deltas = deltas,
        meta = {
            purgedNonGuild = #candidates,
            restoredPlayers = (next(restoredPlayers) ~= nil) and restoredPlayers or nil,
        },
        reverted = false,
    }

    Database.PushLedger(tx)
    Database.Notify("LEDGER_UPDATED", tx)
    Database.Notify("ATTENDANCE_UPDATED")
    Database.Notify("DB_UPDATED")

    if ns.Comms and ns.Comms.BroadcastTransaction then
        ns.Comms.BroadcastTransaction(tx, rev)
    end
    if ns.Comms and ns.Comms.BroadcastFullSync then
        ns.Comms.BroadcastFullSync(nil, nil, true)
    end

    return true, #candidates
end
