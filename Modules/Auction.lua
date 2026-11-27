-- Motor de Subastas en Vivo Sincronizadas (Modos Abierta / Ciega / Free Roll, Anti-Snipe y Master Loot).
local ADDON, ns = ...

local Auction = {}
ns.Auction = Auction

local Util = ns.Util
local Codec = ns.Codec
local Database = ns.Database
local Security = ns.Security

local pairs, ipairs, tonumber, tostring = pairs, ipairs, tonumber, tostring

-- Estado de subasta actual (compartido por ML y Raiders vía Comms)
local active = nil
local lastHistory = nil
local aucCounter = 0
local timerTicker = nil

-- Captura patrón localizado para tiradas /random ("Jugador tira 87 (1-100)")
local ROLL_PATTERN
do
    local fmt = RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
    local p = fmt:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    p = p:gsub("%%%%s", "(.+)")
    p = p:gsub("%%%%d", "(%%d+)")
    ROLL_PATTERN = "^" .. p .. "$"
end

function Auction.GetActive()
    return active
end

function Auction.GetLast()
    return lastHistory
end

--- Calcula el precio mínimo sugerido por slot usando la config de hermandad.
function Auction.GetSuggestedMinBid(itemLink, specType)
    local cfg = Database.GetConfig()
    if specType == ns.SPEC_TYPES.FREE then return 0 end
    if specType == ns.SPEC_TYPES.OS then return cfg.minBidOff or 5 end

    local _, _, _, equipLoc = Util.GetItemInfoInstantSafe(itemLink)
    if equipLoc and cfg.slotDefaults and cfg.slotDefaults[equipLoc] then
        return cfg.slotDefaults[equipLoc]
    end
    if cfg.slotDefaults and cfg.slotDefaults.OTHER then
        return cfg.slotDefaults.OTHER
    end
    return cfg.minBidMain or 10
end

--- Ordena las pujas aplicando desempate configurado.
function Auction.GetSortedBids(auc)
    auc = auc or active
    if not auc or not auc.bids then return {} end

    local cfg = Database.GetConfig()
    local list = {}
    for _, b in pairs(auc.bids) do
        list[#list + 1] = b
    end

    table.sort(list, function(a, b)
        -- En modo FREE (roll libre) ordenamos por roll obtenido primero
        if auc.specType == ns.SPEC_TYPES.FREE then
            local ra, rb = a.roll or 0, b.roll or 0
            if ra ~= rb then return ra > rb end
            return (a.ts or 0) < (b.ts or 0)
        end

        if a.amount ~= b.amount then
            return a.amount > b.amount
        end
        -- Desempate si ambos tienen roll registrado
        if (a.roll or 0) ~= (b.roll or 0) then
            return (a.roll or 0) > (b.roll or 0)
        end
        if cfg.tieBreaker == ns.TIE_BREAKERS.HIGHER_DKP then
            if (a.dkp or 0) ~= (b.dkp or 0) then
                return (a.dkp or 0) > (b.dkp or 0)
            end
        end
        return (a.seq or 0) < (b.seq or 0)
    end)
    return list
end

--- Devuelve la cantidad mínima legal para pujar ahora mismo.
function Auction.GetMinNextBid(auc)
    auc = auc or active
    if not auc then return 0 end
    if auc.specType == ns.SPEC_TYPES.FREE then return 0 end

    if auc.mode == ns.AUCTION_MODES.OPEN and (auc.topBid or 0) > 0 then
        return (auc.topBid or 0) + (auc.increment or 5)
    end
    return auc.minBid or 0
end

local function countBids(auc)
    local n = 0
    for _ in pairs(auc.bids or {}) do n = n + 1 end
    return n
end

local function ensureTimer()
    if timerTicker or not (C_Timer and C_Timer.NewTicker) then return end
    timerTicker = C_Timer.NewTicker(0.25, function()
        if not active then return end
        local now = time()
        if active.status == "OPEN" and now >= (active.endTime or 0) then
            active.status = "ENDED"
            Database.Notify("AUCTION_UPDATED", active)
            if Security.AmIDesignatedAuthority() or Util.SamePlayer(active.master, Util.GetMyName()) then
                Util.PlaySoundSafe("READY_CHECK")
            end
        else
            -- Refrescar barra de progreso en UI mientras corre el tiempo
            Database.Notify("AUCTION_TICK", active)
        end
    end)
end

--- Inicia una nueva subasta (Oficiales / Master Looter autorizado).
function Auction.StartAuction(itemInput, opts)
    local okAuth, errMsg = Security.CanAuction()
    if not okAuth then return false, errMsg end

    if active and active.status == "OPEN" then
        return false, ns.L.ERR_AUCTION_ACTIVE
    end

    opts = opts or {}
    local itemName, itemLink, quality, _, _, _, _, _, equipLoc, icon = Util.GetItemInfoSafe(itemInput)
    local itemID, _, _, instEquipLoc, instIcon = Util.GetItemInfoInstantSafe(itemInput)

    if not itemID then
        return false, ns.L.ERR_INVALID_ITEM
    end

    -- Fallback si la caché cliente aún no ha cargado el itemLink completo
    local linkToUse = itemLink
    if not linkToUse and type(itemInput) == "string" and itemInput:find("|Hitem:") then
        linkToUse = itemInput
    elseif not linkToUse then
        linkToUse = string.format("|cffa335ee|Hitem:%d::::::::60:::::::|h[%s]|h|r", itemID, itemName or string.format(ns.L.ITEM_HASH, itemID))
        Util.RequestItemLoad(itemID)
    end

    local cfg = Database.GetConfig()
    local specType = opts.specType or ns.SPEC_TYPES.MS
    local mode = opts.mode or cfg.auctionMode or ns.AUCTION_MODES.SEALED
    local singleBid = (opts.singleBid ~= nil) and (opts.singleBid == true) or (cfg.singleBidPerAuction ~= false)
    if specType == ns.SPEC_TYPES.FREE then
        mode = ns.AUCTION_MODES.OPEN
    end

    local minBid = tonumber(opts.minBid)
    if minBid == nil then
        minBid = Auction.GetSuggestedMinBid(linkToUse, specType)
    end
    minBid = math.max(0, math.floor(minBid))

    local increment = math.max(1, math.floor(tonumber(opts.increment) or cfg.bidIncrement or 5))
    local duration = Util.Clamp(opts.duration or cfg.auctionDuration or 30, 10, 300)

    aucCounter = aucCounter + 1
    local aucId = string.format("auc_%d_%d", time(), aucCounter)
    local now = time()

    active = {
        id = aucId,
        itemID = itemID,
        itemLink = linkToUse,
        itemName = itemName or linkToUse:match("%[(.-)%]") or ("Item #" .. itemID),
        icon = icon or instIcon or "Interface\\Icons\\INV_Misc_QuestionMark",
        equipLoc = equipLoc or instEquipLoc or "",
        quality = quality or 4,
        specType = specType,
        mode = mode,
        singleBid = singleBid,
        minBid = minBid,
        increment = increment,
        duration = duration,
        startTime = now,
        endTime = now + duration,
        master = Util.GetMyName() or ns.L.OFFICER_GENERIC,
        lootSlot = opts.lootSlot, -- slot de LootFrame opcional para GiveMasterLoot
        status = "OPEN",          -- "OPEN", "ENDED", "AWARDED", "CANCELLED"
        bids = {},
        passed = {},
        bidSeq = 0,
        topBid = 0,
        topBidder = nil,
        bidCount = 0,
        minimized = false,
        myBid = nil,
    }

    ensureTimer()

    local pkt = Codec.Serialize({
        id = active.id,
        itemID = active.itemID,
        itemLink = active.itemLink,
        itemName = active.itemName,
        equipLoc = active.equipLoc,
        specType = active.specType,
        mode = active.mode,
        singleBid = active.singleBid,
        minBid = active.minBid,
        increment = active.increment,
        duration = active.duration,
        endTime = active.endTime,
        master = active.master,
    })

    ns.Comms.SendGroupOrGuild("AUC_START", pkt, "HIGH")
    if cfg.announceInRaidChat then
        local modeTxt = specType == ns.SPEC_TYPES.FREE and ns.L.SPEC_FREE_SHORT or string.format(ns.L.DKP_MIN_TAG, minBid)
        Util.SafeRaidChat(string.format(ns.L.MSG_AUCTION_CHAT_START, linkToUse, modeTxt, duration), true)
    end

    Util.PlaySoundSafe("AUCTION_WINDOW_OPEN")
    Database.Notify("AUCTION_STARTED", active)
    Database.Notify("AUCTION_UPDATED", active)
    return true, active
end

--- Envía las pujas privadas exclusivamente por susurro a los Oficiales de Hermandad en raid.
local function broadcastOfficerBids()
    if not active or active.mode ~= ns.AUCTION_MODES.SEALED then return end
    local members = (ns.Attendance and ns.Attendance.ScanRaidRoster and ns.Attendance.ScanRaidRoster()) or {}
    local myName = Util.GetMyName()
    local recipients = {}
    for _, m in ipairs(members) do
        if m.online and m.name and (not myName or not Util.SamePlayer(m.name, myName)) and Security.IsGuildOfficer(m.name) then
            recipients[#recipients + 1] = m.name
        end
    end
    if #recipients == 0 then return end

    local compact = {}
    for name, b in pairs(active.bids or {}) do
        compact[name] = {
            name = b.name,
            class = b.class,
            dkp = b.dkp,
            amount = b.amount,
            note = b.note,
            ts = b.ts,
            seq = b.seq,
            roll = b.roll,
        }
    end
    local pkt = Codec.Serialize({ id = active.id, bids = compact })
    for _, rName in ipairs(recipients) do
        ns.Comms.Send("AUC_OFF_BIDS", pkt, "WHISPER", rName, "NORMAL")
    end
end

--- Broadcast de actualización de estado por parte del Master Looter.
local function broadcastUpdate()
    if not active then return end
    local sorted = Auction.GetSortedBids(active)
    local top = sorted[1]
    active.topBid = top and top.amount or 0
    active.topBidder = top and top.name or nil
    active.bidCount = #sorted

    local summaryBids = {}
    if active.mode == ns.AUCTION_MODES.OPEN or active.specType == ns.SPEC_TYPES.FREE then
        for i = 1, math.min(8, #sorted) do
            summaryBids[i] = {
                name = sorted[i].name,
                class = sorted[i].class,
                amount = sorted[i].amount,
                roll = sorted[i].roll,
                note = sorted[i].note,
            }
        end
    end

    local passedCount = 0
    for _ in pairs(active.passed or {}) do passedCount = passedCount + 1 end

    local pkt = Codec.Serialize({
        id = active.id,
        endTime = active.endTime,
        bidCount = active.bidCount,
        passedCount = passedCount,
        topBid = (active.mode == ns.AUCTION_MODES.OPEN) and active.topBid or 0,
        topBidder = (active.mode == ns.AUCTION_MODES.OPEN) and active.topBidder or nil,
        topList = summaryBids,
    })
    ns.Comms.SendGroupOrGuild("AUC_UPDATE", pkt, "HIGH")
end

--- Valida y registra una puja en el Master Looter.
local function processIncomingBid(auc, bidderName, amount, note, rawSender)
    if not auc or auc.status ~= "OPEN" then return end
    local cfg = Database.GetConfig()
    local norm = Util.NormalizeName(bidderName)
    if not norm then return end

    local singleLock = (auc.singleBid ~= false) or (auc.mode == ns.AUCTION_MODES.SEALED)
    if auc.specType ~= ns.SPEC_TYPES.FREE and singleLock and auc.bids[norm] then
        local prevAmt = auc.bids[norm].amount or 0
        ns.Comms.Send("AUC_REJECT", Codec.Serialize({
            id = auc.id,
            reason = string.format(ns.L.ERR_ALREADY_BID_ONCE, prevAmt),
            lockedAmount = prevAmt,
        }), "WHISPER", rawSender or norm, "HIGH")
        return
    end

    local p = Database.GetPlayers()[norm]
    local rStatus = Security.GetRaidMemberStatus and Security.GetRaidMemberStatus(norm)
    if not p then
        local isGuild = Security.IsGuildMember and Security.IsGuildMember(norm, rStatus and rStatus.unit)
        local allowExternal = (cfg.enforceGuildCheck == false) and not (IsInGuild and IsInGuild())
        if isGuild or allowExternal then
            p = Database.EnsurePlayer(norm, rStatus and rStatus.classFile)
        else
            ns.Comms.Send("AUC_REJECT", Codec.Serialize({
                id = auc.id,
                reason = ns.L.ERR_BID_NOT_IN_ROSTER,
            }), "WHISPER", rawSender or norm, "HIGH")
            return
        end
    end
    local balance = p and p.dkp or 0
    local amt = math.floor(tonumber(amount) or 0)

    if auc.specType == ns.SPEC_TYPES.FREE then
        amt = 0
    else
        local minReq = Auction.GetMinNextBid(auc)
        -- Si el mismo líder actual intenta subir su propia puja está bien si >= minReq
        if amt < minReq then
            ns.Comms.Send("AUC_REJECT", Codec.Serialize({ id = auc.id, reason = string.format(ns.L.ERR_BID_TOO_LOW, amt, minReq) }), "WHISPER", rawSender or norm, "HIGH")
            return
        end
        if cfg.maxBidCap and cfg.maxBidCap > 0 and amt > cfg.maxBidCap then
            ns.Comms.Send("AUC_REJECT", Codec.Serialize({ id = auc.id, reason = string.format(ns.L.ERR_BID_OVER_CAP, cfg.maxBidCap) }), "WHISPER", rawSender or norm, "HIGH")
            return
        end
        local minAllowed = cfg.allowNegativeDKP and (cfg.minAllowedDKP or 0) or 0
        if (balance - amt) < minAllowed then
            ns.Comms.Send("AUC_REJECT", Codec.Serialize({ id = auc.id, reason = string.format(ns.L.ERR_BID_INSUFFICIENT_DKP, balance, minAllowed) }), "WHISPER", rawSender or norm, "HIGH")
            return
        end
    end

    auc.bidSeq = (auc.bidSeq or 0) + 1
    auc.passed[norm] = nil
    local prevRoll = auc.bids[norm] and auc.bids[norm].roll or nil
    auc.bids[norm] = {
        name = norm,
        class = p and p.class or "UNKNOWN",
        dkp = balance,
        amount = amt,
        note = note or "",
        ts = time(),
        seq = auc.bidSeq,
        roll = prevRoll,
    }

    -- Regla Anti-Snipe: extender reloj si quedan menos de antiSnipeSeconds
    if cfg.antiSnipeEnabled then
        local rem = (auc.endTime or 0) - time()
        local ext = cfg.antiSnipeSeconds or 10
        if rem > 0 and rem < ext then
            auc.endTime = time() + ext
        end
    end

    broadcastUpdate()
    broadcastOfficerBids()
    Database.Notify("AUCTION_UPDATED", auc)
end

--- Acción del jugador local: enviar una puja al Master Looter.
function Auction.SubmitBid(amount, note)
    if not active or active.status ~= "OPEN" then
        return false, ns.L.ERR_NO_ACTIVE_AUCTION
    end

    local cfg = Database.GetConfig()
    local myName = Util.GetMyName()
    local myDKP = ns.DKP.GetBalance(myName)
    local amt = math.floor(tonumber(amount) or 0)

    local singleLock = (active.singleBid ~= false) or (active.mode == ns.AUCTION_MODES.SEALED)
    if active.specType ~= ns.SPEC_TYPES.FREE and singleLock and active.myBid ~= nil then
        return false, string.format(ns.L.ERR_ALREADY_BID_ONCE, tonumber(active.myBid) or 0)
    end

    if active.specType == ns.SPEC_TYPES.FREE then
        amt = 0
    else
        local minReq = Auction.GetMinNextBid(active)
        if amt < minReq then
            return false, string.format(ns.L.ERR_BID_TOO_LOW, amt, minReq)
        end
        if cfg.maxBidCap and cfg.maxBidCap > 0 and amt > cfg.maxBidCap then
            return false, string.format(ns.L.ERR_BID_OVER_CAP, cfg.maxBidCap)
        end
        local minAllowed = cfg.allowNegativeDKP and (cfg.minAllowedDKP or 0) or 0
        if (myDKP - amt) < minAllowed then
            return false, string.format(ns.L.ERR_BID_INSUFFICIENT_DKP, myDKP, minAllowed)
        end
    end

    active.myBid = amt

    if Util.SamePlayer(active.master, myName) then
        processIncomingBid(active, myName, amt, note, myName)
    else
        local pkt = Codec.Serialize({ id = active.id, amount = amt, note = note or "" })
        ns.Comms.Send("AUC_BID", pkt, "WHISPER", active.master, "HIGH")
    end

    Util.PlaySoundSafe("IG_MAINMENU_OPTION_CHECKBOX_ON")
    Database.Notify("AUCTION_UPDATED", active)
    return true
end

--- Acción del jugador local: pasar de la subasta.
function Auction.PassAuction()
    if not active then return end
    active.minimized = true
    local myName = Util.GetMyName()
    if Util.SamePlayer(active.master, myName) then
        active.passed[myName] = true
    else
        ns.Comms.Send("AUC_PASS", active.id, "WHISPER", active.master, "NORMAL")
    end
    Database.Notify("AUCTION_UPDATED", active)
end

--- Extiende o finaliza la fase de pujas manualmente desde el panel del Master Looter.
function Auction.ExtendTime(extraSeconds)
    if not active or (active.status ~= "OPEN" and active.status ~= "ENDED") then return false end
    if not Security.CanAuction() then return false end
    local now = time()
    local base = math.max(now, active.endTime or now)
    active.endTime = base + (tonumber(extraSeconds) or 15)
    active.status = "OPEN"
    broadcastUpdate()
    Database.Notify("AUCTION_UPDATED", active)
    return true
end

function Auction.CloseBiddingNow()
    if not active or active.status ~= "OPEN" then return false end
    if not Security.CanAuction() then return false end
    active.endTime = time()
    active.status = "ENDED"
    broadcastUpdate()
    Util.PlaySoundSafe("READY_CHECK")
    Database.Notify("AUCTION_UPDATED", active)
    return true
end

--- Intenta asignar automáticamente el botín con GiveMasterLoot si la ventana de loot sigue abierta.
local function tryGiveMasterLoot(auc, winnerName)
    local cfg = Database.GetConfig()
    if not cfg.autoGiveMasterLoot then return false end
    if not (LootFrame and LootFrame:IsShown()) then return false end
    if type(GiveMasterLoot) ~= "function" or type(GetMasterLootCandidate) ~= "function" then return false end

    local targetSlot = auc.lootSlot
    if not targetSlot or not GetLootSlotLink or GetLootSlotLink(targetSlot) ~= auc.itemLink then
        -- Buscar por si cambiaron índices de slot
        targetSlot = nil
        local total = (GetNumLootItems and GetNumLootItems()) or 0
        for s = 1, total do
            local link = GetLootSlotLink(s)
            if link and (link == auc.itemLink or Util.ExtractItemID(link) == auc.itemID) then
                targetSlot = s
                break
            end
        end
    end
    if not targetSlot then return false end

    for idx = 1, 40 do
        local ok, cand = pcall(GetMasterLootCandidate, targetSlot, idx)
        cand = ok and Util.NormalizeName(cand) or nil
        if cand and Util.SamePlayer(cand, winnerName) then
            local gaveOk = pcall(GiveMasterLoot, targetSlot, idx)
            return gaveOk
        end
    end
    return false
end

--- Adjudica el ítem al ganador elegido (o al primero de la lista ordenada), cobra DKP y cierra subasta.
function Auction.AwardAuction(winnerName, overridePrice)
    local okAuth, errMsg = Security.CanAuction()
    if not okAuth then return false, errMsg end
    if not active then return false, ns.L.ERR_NO_ACTIVE_AUCTION end

    local sorted = Auction.GetSortedBids(active)
    local chosen = nil
    if winnerName then
        chosen = active.bids[Util.NormalizeName(winnerName) or ""]
    else
        chosen = sorted[1]
    end
    if not chosen then
        return false, ns.L.ERR_NO_WINNER_OR_BIDS
    end

    local price = tonumber(overridePrice)
    if price == nil then price = chosen.amount or 0 end
    price = math.max(0, math.floor(price))

    if price > 0 then
        local okTx, resTx = ns.DKP.ExecuteTransaction(
            ns.TX_KINDS.LOOT,
            { [chosen.name] = -price },
            string.format(ns.L.REASON_LOOT_FMT, active.itemName or ns.L.ITEM_GENERIC, active.specType or "MS"),
            active.itemLink,
            -price,
            { auctionId = active.id, specType = active.specType, winner = chosen.name }
        )
        if not okTx then
            return false, resTx
        end
    else
        -- Registrar adjudicación 0 DKP (Free Roll) en el historial para auditoría
        ns.DKP.ExecuteTransaction(
            ns.TX_KINDS.LOOT,
            { [chosen.name] = 0 },
            string.format(ns.L.REASON_LOOT_FREE_FMT, active.itemName or ns.L.ITEM_GENERIC),
            active.itemLink,
            0,
            { auctionId = active.id, specType = active.specType, winner = chosen.name }
        )
    end

    active.status = "AWARDED"
    active.winner = chosen.name
    active.winningBid = price

    local gaveLoot = tryGiveMasterLoot(active, chosen.name)

    local endPkt = Codec.Serialize({
        id = active.id,
        status = "AWARDED",
        winner = chosen.name,
        winningBid = price,
        itemLink = active.itemLink,
    })
    ns.Comms.SendGroupOrGuild("AUC_END", endPkt, "HIGH")

    local msg = string.format(ns.L.MSG_AUCTION_AWARDED, chosen.name, active.itemLink or active.itemName, price)
    ns.Comms.BroadcastRaidAlert(msg, { kind = "ITEM", item = active.itemID, icon = active.icon })
    if Database.GetConfig().announceInRaidChat then
        Util.SafeRaidChat("[LegionDKP] " .. msg, true)
    end
    Util.Print("|cffffd100" .. msg .. "|r")
    if gaveLoot then
        Util.Print(string.format(ns.L.MSG_AUCTION_ML_DELIVERED, chosen.name))
    end

    lastHistory = active
    active = nil
    Util.PlaySoundSafe("LOOT_WINDOW_COIN_SOUND")
    Database.Notify("AUCTION_ENDED", lastHistory)
    Database.Notify("AUCTION_UPDATED", nil)
    return true, lastHistory
end

--- Cierra subasta como cancelada o sin pujas.
function Auction.CloseAuction(statusKind)
    local okAuth, errMsg = Security.CanAuction()
    if not okAuth then return false, errMsg end
    if not active then return false, ns.L.ERR_NO_ACTIVE_AUCTION end

    statusKind = statusKind or "CANCELLED"
    active.status = statusKind

    local endPkt = Codec.Serialize({
        id = active.id,
        status = statusKind,
        itemLink = active.itemLink,
    })
    ns.Comms.SendGroupOrGuild("AUC_END", endPkt, "HIGH")

    local msg
    if statusKind == "UNSOLD" then
        msg = string.format(ns.L.MSG_AUCTION_UNSOLD, active.itemLink or active.itemName)
    elseif statusKind == "DISENCHANT" then
        msg = string.format(ns.L.MSG_AUCTION_DISENCHANT, active.itemLink or active.itemName)
    elseif statusKind == "TRASH" then
        msg = string.format(ns.L.MSG_AUCTION_TRASH, active.itemLink or active.itemName)
    else
        msg = string.format(ns.L.MSG_AUCTION_CANCELLED, Util.GetMyName() or ns.L.OFFICER_GENERIC, active.itemLink or active.itemName)
    end

    ns.Comms.BroadcastRaidAlert(msg, { kind = "ITEM", item = active.itemID, icon = active.icon })
    if Database.GetConfig().announceInRaidChat then
        Util.SafeRaidChat("[LegionDKP] " .. msg, false)
    end
    Util.Print("|cff9990ac" .. msg .. "|r")

    if statusKind == "DISENCHANT" or statusKind == "TRASH" or statusKind == "UNSOLD" then
        local reasonFmt = (statusKind == "DISENCHANT" and ns.L.REASON_LOOT_DISENCHANT_FMT)
            or (statusKind == "TRASH" and ns.L.REASON_LOOT_TRASH_FMT)
            or ns.L.REASON_LOOT_UNSOLD_FMT
        if ns.DKP and ns.DKP.RecordLootOutcome then
            ns.DKP.RecordLootOutcome(
                string.format(reasonFmt, active.itemName or ns.L.ITEM_GENERIC),
                active.itemLink,
                {
                    auctionId = active.id,
                    outcome = statusKind,
                    specType = active.specType,
                }
            )
        end
    end

    lastHistory = active
    active = nil
    Database.Notify("AUCTION_ENDED", lastHistory)
    Database.Notify("AUCTION_UPDATED", nil)
    return true
end

--- Solicita tirada de dados automática a los empatados.
function Auction.CallTieBreakerRoll()
    if not active or not Security.CanAuction() then return false end
    local sorted = Auction.GetSortedBids(active)
    if #sorted < 2 then return false, ns.L.ERR_NOT_ENOUGH_BIDS_TIE end

    local topAmt = sorted[1].amount
    local tied = {}
    for _, b in ipairs(sorted) do
        if b.amount == topAmt then
            tied[#tied + 1] = b.name
        end
    end
    if #tied < 2 then return false, ns.L.ERR_NO_TIE_HIGHEST end

    local msg = string.format(ns.L.MSG_TIE_ROLL_CALL, topAmt, table.concat(tied, ", "))
    ns.Comms.BroadcastRaidAlert(msg, { kind = "ITEM", item = active.itemID, icon = active.icon })
    if Database.GetConfig().announceInRaidChat then
        Util.SafeRaidChat("[LegionDKP] " .. msg, true)
    end
    return true
end

--- Escucha tiradas /random 100 en CHAT_MSG_SYSTEM para resolver empates o Free Roll.
function Auction.OnSystemMessage(text)
    if not active then return end
    text = Util.Plain(text)
    if type(text) ~= "string" then return end

    local who, rollStr, minStr, maxStr = text:match(ROLL_PATTERN)
    if not who then return end
    local roll = tonumber(rollStr)
    local rMin, rMax = tonumber(minStr), tonumber(maxStr)
    if not roll or rMin ~= 1 or rMax ~= 100 then return end

    local norm = Util.NormalizeName(who)
    if not norm then return end

    if active.specType == ns.SPEC_TYPES.FREE and active.status == "OPEN" then
        local p = Database.GetPlayers()[norm]
        local rStatus = Security.GetRaidMemberStatus and Security.GetRaidMemberStatus(norm)
        local isMe = Util.SamePlayer(norm, Util.GetMyName())
        if not p and not rStatus and not isMe then
            return
        end
        if not p and Security.IsGuildMember and Security.IsGuildMember(norm, rStatus and rStatus.unit) then
            p = Database.EnsurePlayer(norm, rStatus and rStatus.classFile)
        end
        active.bidSeq = (active.bidSeq or 0) + 1
        active.bids[norm] = {
            name = norm,
            class = (p and p.class) or (rStatus and rStatus.classFile) or "UNKNOWN",
            dkp = p and p.dkp or 0,
            amount = 0,
            roll = roll,
            ts = time(),
            seq = active.bidSeq,
        }
        if Util.SamePlayer(active.master, Util.GetMyName()) then
            broadcastUpdate()
            broadcastOfficerBids()
        end
        Database.Notify("AUCTION_UPDATED", active)
    elseif active.bids[norm] then
        active.bids[norm].roll = roll
        if Util.SamePlayer(active.master, Util.GetMyName()) then
            broadcastUpdate()
            broadcastOfficerBids()
        end
        Database.Notify("AUCTION_UPDATED", active)
    end
end

--- Maneja mensajes de red AUC_* recibidos desde Comms.lua.
function Auction.OnCommMessage(op, body, senderNorm, rawSender)
    if op == "AUC_START" then
        if not Security.CanAuction(senderNorm) then return end
        local ok, data = Codec.Deserialize(body)
        if not ok or type(data) ~= "table" then return end

        if active and active.status == "OPEN" and active.id ~= data.id
            and not Util.SamePlayer(active.master, senderNorm) and time() < (active.endTime or 0) then
            Util.Print("|cffffa030" .. string.format(ns.L.MSG_AUCTION_CONFLICT, senderNorm, active.master or "?") .. "|r")
            return
        end

        local _, itemLink, quality, _, _, _, _, _, equipLoc, icon = Util.GetItemInfoSafe(data.itemLink or data.itemID)
        local _, _, _, instEquipLoc, instIcon = Util.GetItemInfoInstantSafe(data.itemLink or data.itemID)
        if not itemLink then Util.RequestItemLoad(data.itemID) end

        active = {
            id = data.id,
            itemID = data.itemID,
            itemLink = itemLink or data.itemLink,
            itemName = data.itemName or ns.L.ITEM_GENERIC,
            icon = icon or instIcon or "Interface\\Icons\\INV_Misc_QuestionMark",
            equipLoc = equipLoc or instEquipLoc or data.equipLoc or "",
            quality = quality or 4,
            specType = data.specType or ns.SPEC_TYPES.MS,
            mode = data.mode or ns.AUCTION_MODES.SEALED,
            singleBid = (data.singleBid ~= false),
            minBid = tonumber(data.minBid) or 10,
            increment = tonumber(data.increment) or 5,
            duration = tonumber(data.duration) or 30,
            startTime = time(),
            endTime = tonumber(data.endTime) or (time() + 30),
            master = senderNorm,
            masterRaw = rawSender,
            status = "OPEN",
            bids = {},
            passed = {},
            topBid = 0,
            topBidder = nil,
            topList = {},
            bidCount = 0,
            minimized = false,
            myBid = nil,
        }

        ensureTimer()
        Util.PlaySoundSafe("AUCTION_WINDOW_OPEN")
        Database.Notify("AUCTION_STARTED", active)
        Database.Notify("AUCTION_UPDATED", active)

    elseif op == "AUC_BID" then
        if not active or not Util.SamePlayer(active.master, Util.GetMyName()) then return end
        local ok, data = Codec.Deserialize(body)
        if ok and type(data) == "table" and data.id == active.id then
            processIncomingBid(active, senderNorm, data.amount, data.note, rawSender)
        end

    elseif op == "AUC_PASS" then
        if not active or not Util.SamePlayer(active.master, Util.GetMyName()) then return end
        if body == active.id then
            active.passed[senderNorm] = true
            broadcastUpdate()
            Database.Notify("AUCTION_UPDATED", active)
        end

    elseif op == "AUC_UPDATE" then
        if not Security.CanAuction(senderNorm) then return end
        local ok, data = Codec.Deserialize(body)
        if not ok or type(data) ~= "table" or not active or active.id ~= data.id then return end
        active.endTime = tonumber(data.endTime) or active.endTime
        active.bidCount = tonumber(data.bidCount) or active.bidCount
        active.passedCount = tonumber(data.passedCount) or active.passedCount or 0
        active.topBid = tonumber(data.topBid) or 0
        active.topBidder = data.topBidder
        active.topList = data.topList or {}
        if time() < active.endTime then
            active.status = "OPEN"
        elseif active.status == "OPEN" then
            active.status = "ENDED"
        end
        Database.Notify("AUCTION_UPDATED", active)

    elseif op == "AUC_OFF_BIDS" then
        if not Security.IsGuildOfficer() then return end
        if not Security.CanAuction(senderNorm) then return end
        local ok, data = Codec.Deserialize(body)
        if ok and type(data) == "table" and active and active.id == data.id and type(data.bids) == "table" then
            active.bids = data.bids
            Database.Notify("AUCTION_UPDATED", active)
        end

    elseif op == "AUC_REJECT" then
        local ok, data = Codec.Deserialize(body)
        if ok and type(data) == "table" and data.reason then
            Util.Print(string.format(ns.L.MSG_BID_REJECTED, tostring(data.reason)))
            if active and active.id == data.id then
                if data.lockedAmount ~= nil then
                    active.myBid = tonumber(data.lockedAmount)
                else
                    active.myBid = nil
                end
                Database.Notify("AUCTION_UPDATED", active)
            end
        end

    elseif op == "AUC_END" then
        if not Security.CanAuction(senderNorm) then return end
        local ok, data = Codec.Deserialize(body)
        if not ok or type(data) ~= "table" then return end
        if active and active.id == data.id then
            active.status = data.status or "ENDED"
            active.winner = data.winner
            active.winningBid = data.winningBid
            if data.status == "AWARDED" and data.winner and (data.itemLink or active.itemLink or active.itemName) then
                local charCfg = Database.GetCharConfig()
                if charCfg and charCfg.showChatEcho == false then
                    Util.Print("|cffffd100" .. string.format(ns.L.MSG_AUCTION_AWARDED,
                        data.winner, data.itemLink or active.itemLink or active.itemName, tonumber(data.winningBid) or 0) .. "|r")
                end
            end
            lastHistory = active
            active = nil
            Util.PlaySoundSafe("LOOT_WINDOW_COIN_SOUND")
            Database.Notify("AUCTION_ENDED", lastHistory)
            Database.Notify("AUCTION_UPDATED", nil)
        end
    end
end
