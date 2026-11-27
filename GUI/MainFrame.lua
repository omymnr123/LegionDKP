-- Ventana Principal de LegionDKP (/lds): Clasificación, Raid en Vivo, Auditoría y Exportar/Importar.
local ADDON, ns = ...

local Theme = ns.GUI.Theme
local Widgets = ns.GUI.Widgets
local C = Theme.C
local Util = ns.Util
local Database = ns.Database

local MainFrame = {}
ns.GUI.MainFrame = MainFrame

local frame = nil
local activeTab = "ROSTER"
local tabButtons = {}
local tabPanels = {}

-- Estado de filtros y ordenamiento
local filterSearch = ""
local filterClass = "ALL"
local filterRaidOnly = false
local sortField = "dkp"
local sortAsc = false
local ledgerKindFilter = "ALL"
local ledgerSearch = ""
local pendingImportPreview = nil

local function switchTab(key)
    if key == "EXPORT" and not ns.Security.IsGuildOfficer() then
        return
    end
    activeTab = key
    for k, btn in pairs(tabButtons) do
        btn:SetVariant(k == key and "gold" or "default")
    end
    for k, pnl in pairs(tabPanels) do
        pnl:SetShown(k == key)
    end
    MainFrame.Refresh()
end

-- =============================================================================
-- TAB 1: CLASIFICACIÓN (ROSTER DKP)
-- =============================================================================
local function getClassOptions()
    local classOptions = { { value = "ALL", label = ns.L.OPT_ALL_CLASSES } }
    for _, cls in ipairs(ns.CLASS_LIST) do
        classOptions[#classOptions + 1] = { value = cls, label = Util.ClassDisplayName(cls) }
    end
    return classOptions
end

local function buildRosterTab(panel)
    local searchBox = Widgets.EditBox(panel, 136, 24, false, ns.L.PH_SEARCH_PLAYER)
    searchBox:SetPoint("TOPLEFT", 12, -12)
    searchBox.onTextChanged = function(txt)
        filterSearch = (txt or ""):lower()
        MainFrame.RefreshRoster()
    end
    panel.searchBox = searchBox

    local classDrop = Widgets.Dropdown(panel, 114, getClassOptions(), "ALL", function(val)
        filterClass = val
        MainFrame.RefreshRoster()
    end)
    classDrop:SetPoint("LEFT", searchBox, "RIGHT", 6, 0)
    panel.classDrop = classDrop

    local raidChk = Widgets.CheckBox(panel, ns.L.CHK_IN_RAID, false, function(checked)
        filterRaidOnly = checked
        MainFrame.RefreshRoster()
    end)
    raidChk:SetWidth(76)
    raidChk:SetPoint("LEFT", classDrop, "RIGHT", 6, 0)
    panel.raidChk = raidChk

    local syncPullBtn = Widgets.Button(panel, ns.L.BTN_SYNC, 54, 24, "default", function()
        ns.Comms.RequestSync()
        Util.Print(ns.L.MSG_SYNC_REQUESTED)
    end)
    syncPullBtn:SetPoint("TOPRIGHT", -12, -12)
    panel.syncPullBtn = syncPullBtn

    panel.loadGuildBtn = Widgets.Button(panel, ns.L.BTN_LOAD_GUILD, 118, 24, "primary", function()
        local ok, addedOrErr, total = ns.Security.ImportGuildRosterToDB()
        if not ok then
            Util.Print("|cffff5555" .. tostring(addedOrErr) .. "|r")
        else
            Util.Print(string.format(ns.L.MSG_GUILD_LOADED, addedOrErr or 0, total or 0))
            MainFrame.Refresh()
        end
    end)
    panel.loadGuildBtn:SetPoint("RIGHT", syncPullBtn, "LEFT", -6, 0)

    panel.addDKPBtn = Widgets.Button(panel, ns.L.BTN_ADD_DKP, 86, 24, "primary", function()
        ns.GUI.Dialogs.AdjustDKP(nil, function() MainFrame.Refresh() end)
    end)
    panel.addDKPBtn:SetPoint("RIGHT", panel.loadGuildBtn, "LEFT", -6, 0)

    panel.addPlayerBtn = Widgets.Button(panel, ns.L.BTN_ADD_PLAYER, 118, 24, "gold", function()
        ns.GUI.Dialogs.AddPlayer(function() MainFrame.Refresh() end)
    end)
    panel.addPlayerBtn:SetPoint("RIGHT", panel.addDKPBtn, "LEFT", -6, 0)

    -- Cabeceras ordenables
    local hdr = Widgets.Panel(panel, C.rowAlt, C.borderMuted)
    hdr:SetPoint("TOPLEFT", 12, -44)
    hdr:SetPoint("TOPRIGHT", -12, -44)
    hdr:SetHeight(24)

    local cols = {
        { key = "name",   labelKey = "COL_PLAYER", x = 16,  w = 238, align = "LEFT" },
        { key = "class",  labelKey = "COL_CLASS",  x = 264, w = 104, align = "LEFT" },
        { key = "rank",   labelKey = "COL_RANK",   x = 378, w = 126, align = "LEFT" },
        { key = "dkp",    labelKey = "COL_DKP",    x = 514, w = 70,  align = "RIGHT" },
        { key = "earned", labelKey = "COL_EARNED", x = 594, w = 74,  align = "RIGHT" },
        { key = "spent",  labelKey = "COL_SPENT",  x = 678, w = 68,  align = "RIGHT" },
    }
    panel.colLabels = {}
    panel.colButtons = {}
    for _, col in ipairs(cols) do
        local b = CreateFrame("Button", nil, hdr)
        b:SetSize(col.w, 22)
        b:SetPoint("LEFT", col.x, 0)
        local lbl = Widgets.Label(b, ns.L[col.labelKey], 11, C.gold, col.align)
        lbl:SetAllPoints()
        lbl:SetWordWrap(false)
        panel.colLabels[col.labelKey] = lbl
        panel.colButtons[col.key] = { btn = b, lbl = lbl, labelKey = col.labelKey }
        b:SetScript("OnClick", function()
            if sortField == col.key then sortAsc = not sortAsc else sortField = col.key; sortAsc = (col.key == "name") end
            MainFrame.RefreshRoster()
        end)
    end

    panel.list = Widgets.VirtualList(panel, 26,
        function(parent)
            local r = CreateFrame("Button", nil, parent, "BackdropTemplate")
            Theme.ApplyBackdrop(r, C.row, { 0, 0, 0, 0 }, 0)
            r.name = Widgets.Label(r, "", 12, C.parchment, "LEFT")
            r.name:SetPoint("LEFT", 12, 0)
            r.name:SetWidth(238)
            r.name:SetWordWrap(false)

            r.cls = Widgets.Label(r, "", 11, C.muted, "LEFT")
            r.cls:SetPoint("LEFT", 260, 0)
            r.cls:SetWidth(104)
            r.cls:SetWordWrap(false)

            r.rank = Widgets.Label(r, "", 11, C.muted, "LEFT")
            r.rank:SetPoint("LEFT", 374, 0)
            r.rank:SetWidth(126)
            r.rank:SetWordWrap(false)

            r.dkp = Widgets.Label(r, "", 12, C.green, "RIGHT")
            r.dkp:SetPoint("LEFT", 510, 0)
            r.dkp:SetWidth(70)
            r.dkp:SetWordWrap(false)

            r.earned = Widgets.Label(r, "", 11, C.muted, "RIGHT")
            r.earned:SetPoint("LEFT", 590, 0)
            r.earned:SetWidth(74)
            r.earned:SetWordWrap(false)

            r.spent = Widgets.Label(r, "", 11, C.amber, "RIGHT")
            r.spent:SetPoint("LEFT", 674, 0)
            r.spent:SetWidth(68)
            r.spent:SetWordWrap(false)

            r:SetScript("OnClick", function(self)
                if self.playerData and ns.GUI.Dialogs and ns.GUI.Dialogs.PlayerProfile then
                    ns.GUI.Dialogs.PlayerProfile(self.playerData.name, function() MainFrame.Refresh() end)
                end
            end)
            r:SetScript("OnEnter", function(self)
                self:SetBackdropColor(unpack(C.rowHover))
                local p = self.playerData
                if not p or not GameTooltip then return end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(Util.ColorByClass(p.name, p.class))
                GameTooltip:AddDoubleLine(ns.L.TIP_RANK, p.rankName ~= "" and p.rankName or "-", 0.7, 0.68, 0.78, 1, 1, 1)
                GameTooltip:AddDoubleLine(ns.L.TIP_BALANCE, tostring(p.dkp or 0) .. " DKP", 0.7, 0.68, 0.78, 0.36, 0.84, 0.47)
                GameTooltip:AddDoubleLine(ns.L.TIP_EARNED_SPENT, "+" .. (p.lifetimeEarned or 0) .. " / -" .. (p.lifetimeSpent or 0), 0.7, 0.68, 0.78, 0.94, 0.63, 0.19)
                if self.inRaidFlag then
                    GameTooltip:AddLine(ns.L.TIP_STATUS_RAID, 0.36, 0.84, 0.47)
                end
                if self.inBenchFlag then
                    GameTooltip:AddLine(ns.L.TIP_STATUS_BENCH, 0.34, 0.71, 0.91)
                end
                if p.notes and p.notes ~= "" then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine(ns.L.TIP_NOTE .. " " .. p.notes, 0.92, 0.88, 0.80, true)
                end
                local shownLoot = 0
                for _, tx in ipairs(Database.GetLedger()) do
                    if tx.kind == ns.TX_KINDS.LOOT and not tx.reverted and tx.deltas and tx.deltas[p.name] ~= nil then
                        if shownLoot == 0 then
                            GameTooltip:AddLine(" ")
                            GameTooltip:AddLine(ns.L.TIP_RECENT_LOOT, 0.85, 0.64, 0.25)
                        end
                        GameTooltip:AddDoubleLine(tx.itemLink or tx.reason or "?", tostring(tx.deltas[p.name]) .. " DKP", 0.9, 0.9, 0.9, 0.94, 0.63, 0.19)
                        shownLoot = shownLoot + 1
                        if shownLoot >= 3 then break end
                    end
                end
                if ns.GUI.Dialogs and ns.GUI.Dialogs.PlayerProfile then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine(ns.L.TIP_CLICK_PROFILE, 0.55, 0.52, 0.65)
                end
                GameTooltip:Show()
            end)
            r:SetScript("OnLeave", function(self)
                self:SetBackdropColor(unpack(self.baseRowColor or C.row))
                if GameTooltip then GameTooltip:Hide() end
            end)

            return r
        end,
        function(r, p, idx)
            local baseCol = (idx % 2 == 0) and C.rowAlt or C.row
            r.baseRowColor = baseCol
            r:SetBackdropColor(unpack(baseCol))
            r.playerData = p
            local inRaidFlag = panel._raidSet and panel._raidSet[p.name] == true
            local inBenchFlag = panel._benchSet and panel._benchSet[p.name] ~= nil
            r.inRaidFlag = inRaidFlag
            r.inBenchFlag = inBenchFlag

            local badges = (inRaidFlag and " |cff5bd678[R]|r" or "") .. (inBenchFlag and " |cff56b4e9[B]|r" or "")
            local c = Util.GetClassColor(p.class)
            r.name:SetText(Util.ColorByClass(p.name, p.class) .. badges)
            r.cls:SetText("|cff" .. c.hex .. Util.ClassDisplayName(p.class) .. "|r")
            r.rank:SetText(p.rankName ~= "" and p.rankName or "-")
            r.dkp:SetText(tostring(p.dkp or 0))
            r.dkp:SetTextColor(unpack((p.dkp or 0) >= 0 and C.green or C.red))
            r.earned:SetText("+" .. tostring(p.lifetimeEarned or 0))
            r.spent:SetText("-" .. tostring(p.lifetimeSpent or 0))
        end
    )
    panel.list:SetPoint("TOPLEFT", 12, -72)
    panel.list:SetPoint("BOTTOMRIGHT", -12, 28)

    panel.purgeNonGuildBtn = Widgets.Button(panel, "", 166, 20, "danger", function()
        local candidates, ready = ns.DKP.GetNonGuildPurgeCandidates and ns.DKP.GetNonGuildPurgeCandidates()
        if not ready or not candidates or #candidates == 0 then
            Util.Print(ns.L.ERR_NO_NONGUILD_PURGE)
            MainFrame.RefreshRoster()
            return
        end
        local previewNames = {}
        for i = 1, math.min(#candidates, 10) do
            previewNames[#previewNames + 1] = candidates[i].name
        end
        local listStr = table.concat(previewNames, ", ")
        if #candidates > 10 then
            listStr = listStr .. string.format(ns.L.TIP_MORE_PLAYERS, #candidates - 10)
        end
        ns.GUI.Dialogs.Confirm(
            ns.L.CONFIRM_PURGE_TITLE,
            string.format(ns.L.CONFIRM_PURGE_MSG, #candidates, listStr),
            ns.L.BTN_PURGE_CONFIRM,
            true,
            function()
                local ok, cntOrErr = ns.DKP.PurgeNonGuildPlayers()
                if ok then
                    Util.Print(string.format(ns.L.MSG_PURGE_DONE_FMT, cntOrErr or 0))
                    MainFrame.Refresh()
                else
                    Util.Print("|cffff5555" .. tostring(cntOrErr) .. "|r")
                end
            end
        )
    end)
    panel.purgeNonGuildBtn:SetPoint("BOTTOMRIGHT", -12, 4)
    panel.purgeNonGuildBtn:Hide()

    panel.countLbl = Widgets.Label(panel, "", 11, C.muted, "LEFT")
    panel.countLbl:SetPoint("BOTTOMLEFT", 14, 9)
    panel.countLbl:SetPoint("RIGHT", panel.purgeNonGuildBtn, "LEFT", -8, 0)
    panel.countLbl:SetWordWrap(false)

    panel.emptyHint = Widgets.Label(panel.list,
        ns.L.EMPTY_ROSTER_HINT,
        12, C.muted, "CENTER")
    panel.emptyHint:SetPoint("CENTER", 0, 0)
    panel.emptyHint:Hide()
end

-- =============================================================================
-- TAB 2: RAID EN VIVO + ESTADO DE SINCRONIZACIÓN + SISTEMA DKP
-- =============================================================================
local function addInfoCardRow(card, y, labelKey, valColor)
    local lbl = Widgets.Label(card, ns.L[labelKey], 11, C.muted, "LEFT")
    lbl:SetPoint("TOPLEFT", 10, y)
    lbl:SetWordWrap(false)

    local val = Widgets.Label(card, "", 11, valColor or C.parchment, "RIGHT")
    val:SetPoint("TOPRIGHT", -10, y)
    val:SetPoint("LEFT", lbl, "RIGHT", 6, 0)
    val:SetWordWrap(false)
    return lbl, val
end

local function addDualCardRow(card, y, leftKey, rightKey)
    local lLbl = Widgets.Label(card, ns.L[leftKey], 11, C.muted, "LEFT")
    lLbl:SetPoint("TOPLEFT", 10, y)
    lLbl:SetWordWrap(false)

    local lVal = Widgets.Label(card, "", 11, C.green, "RIGHT")
    lVal:SetPoint("TOPRIGHT", card, "TOP", -8, y)
    lVal:SetPoint("LEFT", lLbl, "RIGHT", 4, 0)
    lVal:SetWordWrap(false)

    local rLbl = Widgets.Label(card, ns.L[rightKey], 11, C.muted, "LEFT")
    rLbl:SetPoint("TOPLEFT", card, "TOP", 8, y)
    rLbl:SetWordWrap(false)

    local rVal = Widgets.Label(card, "", 11, C.green, "RIGHT")
    rVal:SetPoint("TOPRIGHT", -10, y)
    rVal:SetPoint("LEFT", rLbl, "RIGHT", 4, 0)
    rVal:SetWordWrap(false)
    return lLbl, lVal, rLbl, rVal
end

local function buildRaidTab(panel)
    local left = Widgets.Panel(panel, C.panel, C.borderMuted)
    left:SetPoint("TOPLEFT", 12, -12)
    left:SetPoint("BOTTOMLEFT", 12, 12)
    left:SetWidth(460)

    local lblRaid = Widgets.Label(left, ns.L.HDR_RAID_MEMBERS, 12, C.gold)
    lblRaid:SetPoint("TOPLEFT", 12, -10)
    panel.lblRaid = lblRaid

    panel.btnSyncDesync = Widgets.Button(left, ns.L.BTN_SYNC_DESYNC, 112, 20, "primary", function()
        local ok, countOrErr = ns.Comms.BroadcastSyncToDesynced()
        if not ok then
            Util.Print("|cffff5555" .. tostring(countOrErr) .. "|r")
        elseif (countOrErr or 0) > 0 then
            Util.Print(string.format(ns.L.MSG_SYNC_DESYNC_DONE, countOrErr))
        else
            Util.Print(ns.L.MSG_SYNC_NONE_DESYNC)
        end
    end)
    panel.btnSyncDesync:SetPoint("TOPRIGHT", -10, -7)

    panel.raidStatsLbl = Widgets.Label(left, "", 10, C.muted, "LEFT")
    panel.raidStatsLbl:SetPoint("TOPLEFT", 12, -29)
    panel.raidStatsLbl:SetPoint("RIGHT", -12, 0)
    panel.raidStatsLbl:SetWordWrap(false)

    panel.raidSessionLbl = Widgets.Label(left, ns.L.RAID_SESSION_NONE, 10, C.parchment, "LEFT")
    panel.raidSessionLbl:SetPoint("TOPLEFT", 12, -43)
    panel.raidSessionLbl:SetPoint("RIGHT", -12, 0)
    panel.raidSessionLbl:SetWordWrap(false)

    panel.raidList = Widgets.VirtualList(left, 24,
        function(parent)
            local r = CreateFrame("Frame", nil, parent, "BackdropTemplate")
            Theme.ApplyBackdrop(r, C.row, { 0, 0, 0, 0 }, 0)
            r.name = Widgets.Label(r, "", 12, C.parchment, "LEFT")
            r.name:SetPoint("LEFT", 8, 0)
            r.dkp = Widgets.Label(r, "", 12, C.green, "RIGHT")
            r.dkp:SetPoint("RIGHT", -170, 0)
            r.name:SetPoint("RIGHT", r.dkp, "LEFT", -8, 0)
            r.name:SetWordWrap(false)
            r.sync = Widgets.Label(r, "", 11, C.cyan, "RIGHT")
            r.sync:SetPoint("RIGHT", -8, 0)
            r.sync:SetWidth(155)
            r.sync:SetWordWrap(false)
            return r
        end,
        function(r, m, idx)
            r:SetBackdropColor(unpack((idx % 2 == 0) and C.rowAlt or C.row))
            local tag = not m.online and " |cffff5555(DC)|r" or (m.isML and " |cffd9a441[ML]|r" or "")
            r.name:SetText(Util.ColorByClass(m.name, m.class) .. tag)
            r.dkp:SetText(tostring(m.dkp or 0) .. " DKP")
            r.sync:SetText(m.syncLabel)
        end
    )
    panel.raidList:SetPoint("TOPLEFT", 10, -60)
    panel.raidList:SetPoint("BOTTOMRIGHT", -10, 10)

    local right = Widgets.Panel(panel, C.panel, C.borderMuted)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", 10, 0)
    right:SetPoint("BOTTOMRIGHT", -12, 12)

    local systemTitle = Widgets.Label(right, ns.L.HDR_DKP_SYSTEM, 11, C.gold)
    systemTitle:SetPoint("TOPLEFT", 12, -10)
    systemTitle:SetPoint("RIGHT", -12, 0)
    systemTitle:SetWordWrap(false)
    panel.systemTitle = systemTitle

    -- Tarjeta 1: Decay Semanal
    local decayCard = Widgets.Panel(right, C.card, C.borderMuted)
    decayCard:SetPoint("TOPLEFT", 10, -28)
    decayCard:SetPoint("TOPRIGHT", -10, -28)
    decayCard:SetHeight(66)

    panel.decayCardHdr = Widgets.Label(decayCard, ns.L.CARD_DECAY_HDR, 11, C.gold)
    panel.decayCardHdr:SetPoint("TOPLEFT", 10, -7)
    panel.decayRateLbl, panel.decayRateVal = addInfoCardRow(decayCard, -26, "SYS_DECAY_RATE_LBL", C.parchment)
    panel.decayLastLbl, panel.decayLastVal = addInfoCardRow(decayCard, -45, "SYS_DECAY_LAST_LBL", C.parchment)

    -- Tarjeta 2: Bonos y Asistencia
    local bonusCard = Widgets.Panel(right, C.card, C.borderMuted)
    bonusCard:SetPoint("TOPLEFT", 10, -100)
    bonusCard:SetPoint("TOPRIGHT", -10, -100)
    bonusCard:SetHeight(106)

    panel.bonusCardHdr = Widgets.Label(bonusCard, ns.L.CARD_BONUS_HDR, 11, C.gold)
    panel.bonusCardHdr:SetPoint("TOPLEFT", 10, -7)
    panel.bStartLbl, panel.bStartVal, panel.bOntimeLbl, panel.bOntimeVal = addDualCardRow(bonusCard, -26, "SYS_BONUS_START", "SYS_BONUS_ONTIME")
    panel.bBossLbl,  panel.bBossVal,  panel.bHourlyLbl, panel.bHourlyVal = addDualCardRow(bonusCard, -46, "SYS_BONUS_BOSS",  "SYS_BONUS_HOURLY")
    panel.bEndLbl,   panel.bEndVal,   panel.bBenchLbl,  panel.bBenchVal  = addDualCardRow(bonusCard, -66, "SYS_BONUS_END",   "SYS_BONUS_BENCH")
    panel.bGraceLbl, panel.bGraceVal = addInfoCardRow(bonusCard, -85, "SYS_BONUS_GRACE", C.parchment)
    panel.bBenchVal:SetTextColor(C.cyan[1], C.cyan[2], C.cyan[3], 1)

    -- Tarjeta 3: Subastas
    local aucCard = Widgets.Panel(right, C.card, C.borderMuted)
    aucCard:SetPoint("TOPLEFT", 10, -212)
    aucCard:SetPoint("TOPRIGHT", -10, -212)
    aucCard:SetHeight(86)

    panel.aucCardHdr = Widgets.Label(aucCard, ns.L.CARD_AUC_HDR, 11, C.gold)
    panel.aucCardHdr:SetPoint("TOPLEFT", 10, -7)
    panel.aucModeLbl, panel.aucModeVal = addInfoCardRow(aucCard, -26, "SYS_AUC_MODE_LBL", C.cyan)
    panel.aucMinLbl,  panel.aucMinVal  = addInfoCardRow(aucCard, -45, "SYS_AUC_MIN_LBL",  C.parchment)
    panel.aucIncLbl,  panel.aucIncVal  = addInfoCardRow(aucCard, -64, "SYS_AUC_INC_LBL",  C.parchment)

    -- Tarjeta 4: En Banquillo (Reserva)
    local benchCard = Widgets.Panel(right, C.card, C.borderMuted)
    benchCard:SetPoint("TOPLEFT", 10, -304)
    benchCard:SetPoint("BOTTOMRIGHT", -10, 44)

    panel.benchHdr = Widgets.Label(benchCard, ns.L.HDR_BENCH_READONLY, 11, C.gold)
    panel.benchHdr:SetPoint("TOPLEFT", 10, -7)

    panel.benchReadOnly = Widgets.Label(benchCard, ns.L.NO_BENCH_PLAYERS, 11, C.muted, "LEFT")
    panel.benchReadOnly:SetPoint("TOPLEFT", 10, -25)
    panel.benchReadOnly:SetPoint("BOTTOMRIGHT", -10, 8)
    panel.benchReadOnly:SetWordWrap(true)
    panel.benchReadOnly:SetJustifyV("TOP")

    panel.openBidBtn = Widgets.Button(right, ns.L.BTN_VIEW_AUCTION, 230, 28, "gold", function()
        local auc = ns.Auction.GetActive()
        if auc then
            auc.dismissed = false
            auc.minimized = false
            ns.GUI.BidFrame.Refresh()
        end
    end)
    panel.openBidBtn:SetPoint("BOTTOMLEFT", 10, 10)
    panel.openBidBtn:SetPoint("BOTTOMRIGHT", -10, 10)
end

-- =============================================================================
-- TAB 3: HISTORIAL / AUDITORÍA CON TOOLTIPS Y ROLLBACK
-- =============================================================================
local function getLedgerKindOptions()
    return {
        { value = "ALL",                  label = ns.L.LEDGER_ALL },
        { value = ns.TX_KINDS.LOOT,       label = ns.L.LEDGER_LOOT },
        { value = ns.TX_KINDS.BOSS_KILL,  label = ns.L.LEDGER_BOSS },
        { value = ns.TX_KINDS.DECAY,      label = ns.L.LEDGER_DECAY },
        { value = ns.TX_KINDS.ADJUST,     label = ns.L.LEDGER_ADJUST },
        { value = ns.TX_KINDS.BENCH,      label = ns.L.LEDGER_BENCH },
        { value = ns.TX_KINDS.IMPORT,     label = ns.L.LEDGER_IMPORT },
        { value = ns.TX_KINDS.REMOVE,     label = ns.L.LEDGER_REMOVE },
        { value = ns.TX_KINDS.ROLLBACK,   label = ns.L.LEDGER_ROLLBACK },
    }
end

local function buildLedgerTab(panel)
    local kindDrop = Widgets.Dropdown(panel, 165, getLedgerKindOptions(), "ALL", function(val)
        ledgerKindFilter = val
        MainFrame.RefreshLedger()
    end)
    kindDrop:SetPoint("TOPLEFT", 12, -12)
    panel.kindDrop = kindDrop

    local searchBox = Widgets.EditBox(panel, 220, 24, false, ns.L.PH_FILTER_LEDGER)
    searchBox:SetPoint("LEFT", kindDrop, "RIGHT", 10, 0)
    searchBox.onTextChanged = function(txt)
        ledgerSearch = (txt or ""):lower()
        MainFrame.RefreshLedger()
    end
    panel.ledgerSearchBox = searchBox

    panel.ledgerList = Widgets.VirtualList(panel, 28,
        function(parent)
            local r = CreateFrame("Frame", nil, parent, "BackdropTemplate")
            Theme.ApplyBackdrop(r, C.row, { 0, 0, 0, 0 }, 0)
            r.date = Widgets.Label(r, "", 10, C.muted, "LEFT")
            r.date:SetPoint("LEFT", 8, 0)
            r.date:SetWidth(82)

            r.kind = Widgets.Label(r, "", 11, C.gold, "LEFT")
            r.kind:SetPoint("LEFT", 94, 0)
            r.kind:SetWidth(100)
            r.kind:SetWordWrap(false)

            r.reason = Widgets.Label(r, "", 11, C.parchment, "LEFT")
            r.reason:SetPoint("LEFT", 198, 0)
            r.reason:SetPoint("RIGHT", -310, 0)
            r.reason:SetWordWrap(false)

            r.amount = Widgets.Label(r, "", 11, C.parchment, "RIGHT")
            r.amount:SetPoint("RIGHT", -186, 0)
            r.amount:SetWidth(118)
            r.amount:SetWordWrap(false)

            r.actor = Widgets.Label(r, "", 11, C.muted, "RIGHT")
            r.actor:SetPoint("RIGHT", -88, 0)
            r.actor:SetWidth(92)
            r.actor:SetWordWrap(false)

            r.undoBtn = Widgets.Button(r, ns.L.BTN_UNDO, 76, 20, "danger", function(self)
                if not self.txId then return end
                ns.GUI.Dialogs.Confirm(ns.L.CONFIRM_UNDO_TITLE,
                    ns.L.CONFIRM_UNDO_MSG,
                    ns.L.BTN_REVERT, true, function()
                        local ok, err = ns.DKP.RollbackTransaction(self.txId)
                        if not ok then Util.Print("|cffff5555" .. tostring(err) .. "|r") end
                        MainFrame.Refresh()
                    end)
            end)
            r.undoBtn:SetPoint("RIGHT", -8, 0)

            r:EnableMouse(true)
            r:SetScript("OnEnter", function(self)
                if not self.txData or not GameTooltip then return end
                GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
                if self.txData.itemLink then
                    pcall(GameTooltip.SetHyperlink, GameTooltip, self.txData.itemLink)
                    GameTooltip:AddLine(" ")
                else
                    GameTooltip:AddLine(self.txData.reason or ns.L.TX_MOVEMENT, 0.85, 0.64, 0.25)
                end
                if self.txData.kind == ns.TX_KINDS.LOOT then
                    local spec = Util.GetLedgerSpecType and Util.GetLedgerSpecType(self.txData)
                    if spec then
                        local specName = (spec == ns.SPEC_TYPES.OS and ns.L.SPEC_OS)
                            or (spec == ns.SPEC_TYPES.FREE and ns.L.SPEC_FREE)
                            or ns.L.SPEC_MS
                        GameTooltip:AddDoubleLine(ns.L.TIP_LOOT_SPEC, specName, 0.75, 0.72, 0.82, 1.0, 0.88, 0.16)
                    end
                    if self.txData.meta and self.txData.meta.outcome then
                        local _, rawOut = Util.GetLedgerOutcomeText(self.txData.meta.outcome, self.txData.reverted)
                        GameTooltip:AddDoubleLine(ns.L.TIP_LOOT_OUTCOME, rawOut, 0.75, 0.72, 0.82, 0.62, 0.42, 1.0)
                    end
                end
                local count = 0
                for pName, d in pairs(self.txData.deltas or {}) do
                    count = count + 1
                    if count <= 12 then
                        local sign = d > 0 and "+" or ""
                        GameTooltip:AddDoubleLine(pName, sign .. d .. " DKP", 0.9, 0.9, 0.9, d >= 0 and 0.36 or 0.88, d >= 0 and 0.84 or 0.32, d >= 0 and 0.47 or 0.32)
                    end
                end
                if count > 12 then
                    GameTooltip:AddLine(string.format(ns.L.TIP_MORE_PLAYERS, count - 12), 0.6, 0.6, 0.6)
                end
                GameTooltip:Show()
            end)
            r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
            return r
        end,
        function(r, tx, idx)
            r:SetBackdropColor(unpack((idx % 2 == 0) and C.rowAlt or C.row))
            r.txData = tx
            r.date:SetText(date("%d/%m %H:%M", tx.ts or 0))
            local kindName = ns.L["TX_" .. (tx.kind or "ADJUST")] or tx.kind or ns.L.TX_MOVEMENT
            r.kind:SetText(tx.reverted and ("|cff888888" .. ns.L.REV_PREFIX .. kindName .. "|r") or kindName)

            local desc = tx.itemLink or tx.reason or ""
            if tx.kind == ns.TX_KINDS.LOOT and tx.itemLink and not (tx.meta and tx.meta.outcome) then
                local winner = tx.meta and tx.meta.winner
                if not winner and tx.deltas then
                    winner = next(tx.deltas)
                end
                if winner and winner ~= "" then
                    desc = tx.itemLink .. " |cff9990ac(" .. winner .. ")|r"
                end
            end
            if tx.reverted then desc = "|cff777777" .. desc .. "|r" end
            r.reason:SetText(desc)

            r.amount:SetTextColor(1, 1, 1, 1)
            r.amount:SetText(Util.FormatLedgerAmount(tx))
            r.actor:SetText(tx.actor or "?")

            r.undoBtn.text:SetText(ns.L.BTN_UNDO)
            local hasDeltas = (tx.deltas and next(tx.deltas) ~= nil) and true or false
            local canUndo = ns.Security.IsOfficer() and (not tx.reverted) and (tx.kind ~= ns.TX_KINDS.ROLLBACK) and (hasDeltas or tx.kind == ns.TX_KINDS.REMOVE)
            r.undoBtn:SetShown(canUndo)
            r.undoBtn.txId = tx.id
        end
    )
    panel.ledgerList:SetPoint("TOPLEFT", 12, -44)
    panel.ledgerList:SetPoint("BOTTOMRIGHT", -12, 12)
end

-- =============================================================================
-- TAB 4: EXPORTAR / IMPORTAR Y RESPALDOS
-- =============================================================================
local function buildExportTab(panel)
    local expTitle = Widgets.Label(panel, ns.L.HDR_EXPORT, 12, C.gold)
    expTitle:SetPoint("TOPLEFT", 16, -14)
    expTitle:SetPoint("RIGHT", -16, 0)
    expTitle:SetWordWrap(false)
    panel.expTitle = expTitle

    local btnCSV = Widgets.Button(panel, ns.L.BTN_EXPORT_CSV, 118, 26, "primary", function()
        ns.GUI.Dialogs.TextModal(ns.L.BTN_EXPORT_CSV, ns.L.MODAL_CSV_SUB, ns.ExportImport.ExportCSV())
    end)
    btnCSV:SetPoint("TOPLEFT", 16, -38)
    panel.btnCSV = btnCSV

    local btnCSVHist = Widgets.Button(panel, ns.L.BTN_EXPORT_CSV_HIST, 126, 26, "primary", function()
        ns.GUI.Dialogs.TextModal(ns.L.MODAL_CSV_HIST_TITLE, ns.L.MODAL_CSV_HIST_SUB, ns.ExportImport.ExportHistoryCSV())
    end)
    btnCSVHist:SetPoint("LEFT", btnCSV, "RIGHT", 6, 0)
    panel.btnCSVHist = btnCSVHist

    local btnTSV = Widgets.Button(panel, ns.L.BTN_EXPORT_TSV, 124, 26, "primary", function()
        ns.GUI.Dialogs.TextModal(ns.L.MODAL_TSV_TITLE, ns.L.MODAL_TSV_SUB, ns.ExportImport.ExportTSV())
    end)
    btnTSV:SetPoint("LEFT", btnCSVHist, "RIGHT", 6, 0)
    panel.btnTSV = btnTSV

    local btnJSON = Widgets.Button(panel, ns.L.BTN_EXPORT_JSON, 134, 26, "primary", function()
        ns.GUI.Dialogs.TextModal(ns.L.MODAL_JSON_TITLE, ns.L.MODAL_JSON_SUB, ns.ExportImport.ExportJSON())
    end)
    btnJSON:SetPoint("LEFT", btnTSV, "RIGHT", 6, 0)
    panel.btnJSON = btnJSON

    local btnBackup = Widgets.Button(panel, ns.L.BTN_EXPORT_BACKUP, 134, 26, "gold", function()
        ns.GUI.Dialogs.TextModal(ns.L.MODAL_BACKUP_TITLE, ns.L.MODAL_BACKUP_SUB, ns.ExportImport.ExportBackup())
    end)
    btnBackup:SetPoint("LEFT", btnJSON, "RIGHT", 6, 0)
    panel.btnBackup = btnBackup

    local function loadContentForPreview(rawText, label)
        panel.importEdit:SetText(rawText or "")
        local ok, res = ns.ExportImport.PreviewImport(rawText)
        if not ok then
            pendingImportPreview = nil
            panel.importStatus:SetText("|cffff5555" .. tostring(res) .. "|r")
            panel.btnApplyImp:SetDisabledState(true)
        else
            pendingImportPreview = res
            if ns.Security.IsOfficer() then
                panel.importStatus:SetText("|cff5bd678" .. string.format(ns.L.MSG_BACKUP_LOADED_PREVIEW, tostring(label or res.summary)) .. "|r")
                panel.btnApplyImp:SetDisabledState(false)
            else
                panel.importStatus:SetText("|cffffa030" .. ns.L.IMPORT_OFFICER_ONLY .. "|r")
                panel.btnApplyImp:SetDisabledState(true)
            end
        end
    end

    local btnSaveDaily = Widgets.Button(panel, ns.L.BTN_SAVE_DAILY_BACKUP, 195, 26, "gold", function()
        local ok, entry = ns.ExportImport.SaveDailyBackup()
        if ok and entry then
            Util.Print(string.format(ns.L.MSG_DAILY_BACKUP_SAVED, entry.revision or 0, entry.playerCount or 0, entry.ledgerCount or 0))
            MainFrame.Refresh()
        else
            Util.Print("|cffff5555" .. tostring(entry or ns.L.ERR_BACKUP_OFFICER_ONLY) .. "|r")
        end
    end)
    btnSaveDaily:SetPoint("TOPLEFT", 16, -70)
    panel.btnSaveDaily = btnSaveDaily

    local btnOpenBackups = Widgets.Button(panel, ns.L.BTN_OPEN_BACKUPS, 205, 26, "primary", function()
        ns.GUI.Dialogs.BackupManager(loadContentForPreview)
    end)
    btnOpenBackups:SetPoint("LEFT", btnSaveDaily, "RIGHT", 8, 0)
    panel.btnOpenBackups = btnOpenBackups

    panel.backupSummaryLbl = Widgets.Label(panel, "", 10, C.muted, "LEFT")
    panel.backupSummaryLbl:SetPoint("LEFT", btnOpenBackups, "RIGHT", 10, 0)
    panel.backupSummaryLbl:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
    panel.backupSummaryLbl:SetWordWrap(false)

    -- Sección de importación para Oficiales
    local impTitle = Widgets.Label(panel, ns.L.HDR_IMPORT, 11, C.gold)
    impTitle:SetPoint("TOPLEFT", 16, -108)
    impTitle:SetPoint("RIGHT", -16, 0)
    impTitle:SetWordWrap(false)
    panel.impTitle = impTitle

    local box = Widgets.Panel(panel, { 0.03, 0.028, 0.045, 1 }, C.borderMuted)
    box:SetPoint("TOPLEFT", 16, -128)
    box:SetPoint("BOTTOMRIGHT", -16, 56)

    local sf = CreateFrame("ScrollFrame", "LegionDKPImportScroll", box, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 8, -8)
    sf:SetPoint("BOTTOMRIGHT", -26, 8)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetFont(Theme.FONT, 11, "")
    eb:SetWidth(710)
    eb:SetAutoFocus(false)
    eb:SetTextColor(C.parchment[1], C.parchment[2], C.parchment[3], 1)
    eb:SetScript("OnTextChanged", function()
        if sf.UpdateScrollChildRect then sf:UpdateScrollChildRect() end
    end)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    sf:SetScrollChild(eb)
    panel.importEdit = eb

    panel.btnPreviewImp = Widgets.Button(panel, ns.L.BTN_PREVIEW, 120, 28, "primary", function()
        local ok, res = ns.ExportImport.PreviewImport(eb:GetText())
        if not ok then
            pendingImportPreview = nil
            panel.importStatus:SetText("|cffff5555" .. tostring(res) .. "|r")
            panel.btnApplyImp:SetDisabledState(true)
        else
            pendingImportPreview = res
            panel.importStatus:SetText("|cff5bd678" .. res.summary .. "|r")
            panel.btnApplyImp:SetDisabledState(false)
        end
    end)
    panel.btnPreviewImp:SetPoint("BOTTOMRIGHT", -160, 14)

    panel.importStatus = Widgets.Label(panel, ns.L.IMPORT_HINT, 11, C.muted, "LEFT")
    panel.importStatus:SetPoint("BOTTOMLEFT", 16, 22)
    panel.importStatus:SetPoint("RIGHT", panel.btnPreviewImp, "LEFT", -10, 0)
    panel.importStatus:SetWordWrap(false)

    panel.btnApplyImp = Widgets.Button(panel, ns.L.BTN_APPLY_IMPORT, 136, 28, "gold", function()
        if not pendingImportPreview then return end
        local ok, res = ns.ExportImport.ExecuteImport(pendingImportPreview)
        if ok then
            panel.importStatus:SetText(ns.L.IMPORT_DONE)
            pendingImportPreview = nil
            eb:SetText("")
            panel.btnApplyImp:SetDisabledState(true)
            MainFrame.Refresh()
        else
            panel.importStatus:SetText("|cffff5555" .. tostring(res) .. "|r")
        end
    end)
    panel.btnApplyImp:SetPoint("BOTTOMRIGHT", -16, 14)
    panel.btnApplyImp:SetDisabledState(true)
end

-- =============================================================================
-- CONSTRUCCIÓN Y REFRESCO DE LA VENTANA PRINCIPAL
-- =============================================================================
local function buildFrame()
    if frame then return frame end

    frame = Widgets.Panel(UIParent, C.bg, C.border, "LegionDKPMainFrame")
    frame:SetSize(820, 560)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    Theme.MakeMovable(frame, "MainFrame")
    Theme.RestorePosition(frame, "MainFrame", "CENTER", -40, 0)
    tinsert(UISpecialFrames, "LegionDKPMainFrame")

    -- Banner superior con gradiente morado/oro
    local banner = frame:CreateTexture(nil, "BACKGROUND")
    banner:SetPoint("TOPLEFT", 1, -1)
    banner:SetPoint("TOPRIGHT", -1, -1)
    banner:SetHeight(56)
    Theme.ApplyGradient(banner, "HORIZONTAL", { 0.19, 0.12, 0.30, 0.95 }, { 0.08, 0.07, 0.11, 0.95 })

    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(44, 44)
    icon:SetPoint("TOPLEFT", 12, -6)
    icon:SetTexture(ns.ADDON_LOGO)

    local closeBtn = Widgets.Button(frame, "X", 24, 24, "default", function() frame:Hide() end)
    closeBtn:SetPoint("TOPRIGHT", -10, -7)

    local cfgBtn = Widgets.Button(frame, ns.L.BTN_OPTIONS, 86, 24, "default", function()
        if ns.GUI.SettingsFrame then ns.GUI.SettingsFrame.Toggle() end
    end)
    cfgBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    frame.cfgBtn = cfgBtn

    frame.masterBtn = Widgets.Button(frame, ns.L.BTN_OFFICER_PANEL, 108, 24, "gold", function()
        if ns.GUI.MasterFrame then ns.GUI.MasterFrame.Toggle() end
    end)
    frame.masterBtn:SetPoint("RIGHT", cfgBtn, "LEFT", -6, 0)

    frame.titleLbl = Widgets.Label(frame, ns.L.GUILD_DEFAULT .. " — LegionDKP", 15, C.gold, "LEFT", Theme.DISPLAY_FONT)
    frame.titleLbl:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -3)
    frame.titleLbl:SetPoint("RIGHT", frame.masterBtn, "LEFT", -8, 0)
    frame.titleLbl:SetWordWrap(false)

    frame.subLbl = Widgets.Label(frame, "", 11, C.parchment, "LEFT")
    frame.subLbl:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -25)
    frame.subLbl:SetPoint("RIGHT", frame, "RIGHT", -14, 0)
    frame.subLbl:SetWordWrap(false)

    -- Barra de pestañas
    local tabs = {
        { key = "ROSTER", label = ns.L.TAB_ROSTER, w = 135 },
        { key = "RAID",   label = ns.L.TAB_RAID,   w = 135 },
        { key = "LEDGER", label = ns.L.TAB_LEDGER, w = 135 },
        { key = "EXPORT", label = ns.L.TAB_EXPORT, w = 155 },
    }
    local x = 12
    for _, t in ipairs(tabs) do
        local b = Widgets.Button(frame, t.label, t.w, 26, "default", function() switchTab(t.key) end)
        b:SetPoint("TOPLEFT", x, -64)
        tabButtons[t.key] = b
        x = x + t.w + 6

        local p = Widgets.Panel(frame, C.panel, C.borderMuted)
        p:SetPoint("TOPLEFT", 12, -96)
        p:SetPoint("BOTTOMRIGHT", -12, 12)
        tabPanels[t.key] = p
    end

    buildRosterTab(tabPanels.ROSTER)
    buildRaidTab(tabPanels.RAID)
    buildLedgerTab(tabPanels.LEDGER)
    buildExportTab(tabPanels.EXPORT)

    switchTab("ROSTER")
    local raidTimerAcc = 0
    frame:SetScript("OnUpdate", function(_, dt)
        if activeTab ~= "RAID" then return end
        raidTimerAcc = raidTimerAcc + (dt or 0)
        if raidTimerAcc < 1.0 then return end
        raidTimerAcc = 0
        if MainFrame.UpdateRaidSessionLabel then MainFrame.UpdateRaidSessionLabel() end
    end)
    Theme.RegisterScaledFrame(frame)
    frame:Hide()
    return frame
end

function MainFrame.RefreshRoster()
    if not (frame and frame:IsShown() and activeTab == "ROSTER") then return end

    local pnl = tabPanels.ROSTER
    local raidSet = {}
    for _, m in ipairs(ns.Attendance.ScanRaidRoster()) do
        raidSet[m.name] = true
    end
    pnl._raidSet = raidSet
    pnl._benchSet = Database.GetBench()

    local totalCount = 0
    for _ in pairs(Database.GetPlayers()) do totalCount = totalCount + 1 end

    local items = Database.GetSortedPlayers(function(p)
        if filterClass ~= "ALL" and p.class ~= filterClass then return false end
        if filterRaidOnly and not raidSet[p.name] then return false end
        if filterSearch ~= "" and not p.name:lower():find(filterSearch, 1, true) then return false end
        return true
    end, sortField, sortAsc)

    for key, info in pairs(pnl.colButtons or {}) do
        local baseTxt = ns.L[info.labelKey]
        if key == sortField then
            info.lbl:SetText(baseTxt .. (sortAsc and " ^" or " v"))
            info.lbl:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
        else
            info.lbl:SetText(baseTxt)
            info.lbl:SetTextColor(0.72, 0.56, 0.24, 1)
        end
    end

    local isOff = ns.Security.IsOfficer()
    local isGuildOff = ns.Security.IsGuildOfficer()
    if pnl.addPlayerBtn then pnl.addPlayerBtn:SetShown(isGuildOff) end
    pnl.addDKPBtn:SetShown(isOff)
    pnl.loadGuildBtn:SetShown(isOff)
    if pnl.purgeNonGuildBtn then
        local candidates, ready = isGuildOff and ns.DKP.GetNonGuildPurgeCandidates and ns.DKP.GetNonGuildPurgeCandidates()
        if isGuildOff and ready and candidates and #candidates > 0 then
            pnl.purgeNonGuildBtn.text:SetText(string.format(ns.L.BTN_PURGE_NONGUILD_FMT, #candidates))
            pnl.purgeNonGuildBtn:Show()
        else
            pnl.purgeNonGuildBtn:Hide()
        end
    end
    pnl.list:SetData(items)
    if pnl.countLbl then
        pnl.countLbl:SetText(string.format(ns.L.ROSTER_COUNT_FMT, #items, totalCount))
    end
    if pnl.emptyHint then
        pnl.emptyHint:SetShown(#items == 0)
    end
end

function MainFrame.UpdateRaidSessionLabel()
    if not (frame and frame:IsShown() and activeTab == "RAID") then return end
    local pnl = tabPanels.RAID
    if not (pnl and pnl.raidSessionLbl) then return end
    local s = ns.Attendance.GetSession()
    if s and s.active then
        local tickTxt = ""
        if s.hourlyAuto and (s.nextHourlyAt or 0) > 0 then
            tickTxt = string.format(ns.L.RAID_TICK_FMT, Util.FormatCountdown(math.max(0, s.nextHourlyAt - time())))
        end
        pnl.raidSessionLbl:SetText(string.format(ns.L.RAID_SESSION_FMT, s.instanceName or ns.L.RAID_GENERIC, s.bossKills or 0, tickTxt))
    else
        pnl.raidSessionLbl:SetText("|cff" .. Theme.HEX.MUTED .. ns.L.RAID_SESSION_NONE .. "|r")
    end
end

function MainFrame.RefreshRaid()
    if not (frame and frame:IsShown() and activeTab == "RAID") then return end

    local pnl = tabPanels.RAID
    local members = ns.Attendance.ScanRaidRoster()
    local peers = ns.Comms.GetPeerInfo()
    local localRev = Database.Get().revision or 0
    local myName = Util.GetMyName()

    local onlineCount, okCount, desyncCount, noPingCount = 0, 0, 0, 0
    local rows = {}
    for _, m in ipairs(members) do
        if m.online then onlineCount = onlineCount + 1 end
        local syncLabel
        if Util.SamePlayer(m.name, myName) then
            syncLabel = string.format(ns.L.SYNC_YOU_FMT, Theme.HEX.GREEN, ns.VERSION, localRev)
            okCount = okCount + 1
        elseif peers[m.name] then
            local pr = peers[m.name]
            local synced = (pr.revision == localRev)
            if synced then okCount = okCount + 1 else desyncCount = desyncCount + 1 end
            syncLabel = string.format(ns.L.SYNC_PEER_FMT,
                synced and Theme.HEX.GREEN or Theme.HEX.AMBER, pr.version or "?", pr.revision or 0, synced and ns.L.SYNC_OK or ns.L.SYNC_DESYNC)
        else
            syncLabel = "|cff" .. Theme.HEX.MUTED .. ns.L.SYNC_NO_PING .. "|r"
            noPingCount = noPingCount + 1
        end
        rows[#rows + 1] = {
            name = m.name,
            class = m.class,
            online = m.online,
            isML = m.isML,
            dkp = ns.DKP.GetBalance(m.name),
            syncLabel = syncLabel,
        }
    end
    table.sort(rows, function(a, b) return a.dkp > b.dkp end)
    pnl.raidList:SetData(rows)

    if pnl.raidStatsLbl then
        pnl.raidStatsLbl:SetText(string.format(ns.L.RAID_STATS_FMT, onlineCount, #members, okCount, desyncCount, noPingCount))
    end
    if pnl.btnSyncDesync then
        pnl.btnSyncDesync:SetShown(ns.Security.IsOfficer())
        pnl.btnSyncDesync:SetDisabledState(desyncCount == 0)
    end
    MainFrame.UpdateRaidSessionLabel()

    local cfg = Database.GetConfig()
    local db = Database.Get()
    pnl.decayRateVal:SetText(string.format(ns.L.SYS_DECAY_RATE_VAL, Theme.HEX.AMBER, cfg.decayPercent or 10, cfg.decayIntervalDays or 7, cfg.decayFloor or 0))
    pnl.decayLastVal:SetText(Util.RelativeTime(db.lastDecayAt))

    pnl.bStartVal:SetText("+" .. (cfg.startRaidBonus or 0))
    pnl.bOntimeVal:SetText("+" .. (cfg.onTimeBonus or 0))
    pnl.bBossVal:SetText("+" .. (cfg.bossKillBonus or 0))
    pnl.bHourlyVal:SetText("+" .. (cfg.timedBonus or 0))
    pnl.bEndVal:SetText("+" .. (cfg.endRaidBonus or 0))
    pnl.bBenchVal:SetText((cfg.benchPercent or 100) .. "%")
    pnl.bGraceVal:SetText(string.format(ns.L.SYS_MIN_FMT, cfg.offlineGraceMin or 10))

    pnl.aucModeVal:SetText(cfg.auctionMode == "SEALED" and ns.L.MODE_SEALED or ns.L.MODE_OPEN)
    pnl.aucMinVal:SetText(string.format(ns.L.SYS_AUC_MIN_VAL, cfg.minBidMain or 10, cfg.minBidOff or 5))
    local snipeText = cfg.antiSnipeEnabled and ((cfg.antiSnipeSeconds or 10) .. "s") or ns.L.SYS_OFF
    pnl.aucIncVal:SetText(string.format(ns.L.SYS_AUC_INC_VAL, cfg.bidIncrement or 5, snipeText))

    local benchNames = {}
    for bName in pairs(Database.GetBench()) do
        benchNames[#benchNames + 1] = bName
    end
    table.sort(benchNames)
    pnl.benchReadOnly:SetText(#benchNames > 0 and table.concat(benchNames, ", ") or ns.L.NO_BENCH_PLAYERS)

    local auc = ns.Auction.GetActive()
    pnl.openBidBtn:SetShown(auc ~= nil)
end

function MainFrame.RefreshLedger()
    if not (frame and frame:IsShown() and activeTab == "LEDGER") then return end
    local out = {}
    for _, tx in ipairs(Database.GetLedger()) do
        local okKind = (ledgerKindFilter == "ALL") or (tx.kind == ledgerKindFilter)
        local okTxt = true
        if ledgerSearch ~= "" then
            local metaStr = ""
            if tx.meta then
                metaStr = " " .. tostring(tx.meta.winner or "") .. " " .. tostring(tx.meta.outcome or "") .. " " .. tostring(tx.meta.specType or "")
            end
            local haystack = ((tx.reason or "") .. " " .. (tx.actor or "") .. " " .. (tx.itemLink or "") .. metaStr):lower()
            okTxt = haystack:find(ledgerSearch, 1, true) ~= nil
            if not okTxt and tx.deltas then
                for pName in pairs(tx.deltas) do
                    if pName:lower():find(ledgerSearch, 1, true) then okTxt = true; break end
                end
            end
        end
        if okKind and okTxt then
            out[#out + 1] = tx
        end
    end
    tabPanels.LEDGER.ledgerList:SetData(out)
end

function MainFrame.Refresh()
    buildFrame()
    if not frame:IsShown() then return end

    local db = Database.Get()
    local cfg = Database.GetConfig()
    local myName = Util.GetMyName() or ns.L.COL_PLAYER
    local myDKP = ns.DKP.GetBalance(myName)
    local isOff, permMsg = ns.Security.IsOfficer()
    local isGuildOff, guildPermMsg = ns.Security.IsGuildOfficer()
    local canAuc, aucPermMsg = ns.Security.CanAuction()

    if tabButtons.EXPORT then
        tabButtons.EXPORT:SetShown(isGuildOff)
    end
    if not isGuildOff and activeTab == "EXPORT" then
        switchTab("ROSTER")
        return
    end

    frame.titleLbl:SetText((cfg.guildName or ns.L.GUILD_DEFAULT) .. " — LegionDKP")
    local roleTag
    if isGuildOff then
        roleTag = "|cff" .. Theme.HEX.GOLD .. string.format(ns.L.ROLE_OFFICER_TAG, tostring(guildPermMsg or ns.L.ROLE_AUTHORIZED)) .. "|r"
    elseif canAuc then
        roleTag = "|cff" .. Theme.HEX.CYAN .. tostring(aucPermMsg or permMsg or ns.L.ROLE_MASTER_LOOTER) .. "|r"
    elseif isOff then
        roleTag = "|cff" .. Theme.HEX.CYAN .. tostring(permMsg or ns.L.RAID_GENERIC) .. "|r"
    else
        roleTag = "|cff" .. Theme.HEX.AMBER .. string.format(ns.L.ROLE_READ_ONLY, tostring(permMsg or ns.L.ROLE_NO_OFFICER_RANK)) .. "|r"
    end
    frame.subLbl:SetText(string.format(
        ns.L.MAIN_HEADER_SUB,
        Theme.HEX.GREEN, myDKP, Theme.HEX.CYAN, db.revision or 0,
        Theme.HEX.AMBER, cfg.decayPercent or 10, roleTag
    ))
    if isGuildOff then
        frame.masterBtn.text:SetText(ns.L.BTN_OFFICER_PANEL)
        frame.masterBtn:Show()
    elseif canAuc then
        frame.masterBtn.text:SetText(ns.L.BTN_AUCTION_PANEL)
        frame.masterBtn:Show()
    else
        frame.masterBtn:Hide()
    end

    if activeTab == "ROSTER" then
        MainFrame.RefreshRoster()
    elseif activeTab == "RAID" then
        MainFrame.RefreshRaid()
    elseif activeTab == "LEDGER" then
        MainFrame.RefreshLedger()
    elseif activeTab == "EXPORT" then
        local expPnl = tabPanels.EXPORT
        expPnl.btnPreviewImp:SetDisabledState(not isGuildOff)
        if not isGuildOff then
            expPnl.importStatus:SetText(ns.L.IMPORT_OFFICER_ONLY)
        end
        if expPnl.backupSummaryLbl then
            local bCount = #(Database.GetSavedBackups())
            local fileImp = ns.ExportImport.GetFileImport()
            if fileImp then
                expPnl.backupSummaryLbl:SetText(string.format(ns.L.BACKUP_SUMMARY_FILE_FMT, tostring(fileImp.fileName or "ImportarBackup.lua"), bCount))
            elseif bCount > 0 then
                expPnl.backupSummaryLbl:SetText(string.format(ns.L.BACKUP_SUMMARY_FMT, bCount))
            else
                expPnl.backupSummaryLbl:SetText(ns.L.BACKUP_SUMMARY_NONE)
            end
        end
    end
end

function MainFrame.ApplyLocale()
    if not frame then return end
    frame.cfgBtn.text:SetText(ns.L.BTN_OPTIONS)
    frame.masterBtn.text:SetText(ns.L.BTN_OFFICER_PANEL)

    local tabKeys = { ROSTER = "TAB_ROSTER", RAID = "TAB_RAID", LEDGER = "TAB_LEDGER", EXPORT = "TAB_EXPORT" }
    for k, btn in pairs(tabButtons) do
        if tabKeys[k] then btn.text:SetText(ns.L[tabKeys[k]]) end
    end

    local rosterPnl = tabPanels.ROSTER
    if rosterPnl then
        rosterPnl.searchBox:SetPlaceholder(ns.L.PH_SEARCH_PLAYER)
        rosterPnl.classDrop:SetOptions(getClassOptions(), rosterPnl.classDrop:GetValue())
        rosterPnl.raidChk:SetLabel(ns.L.CHK_IN_RAID)
        rosterPnl.syncPullBtn.text:SetText(ns.L.BTN_SYNC)
        rosterPnl.loadGuildBtn.text:SetText(ns.L.BTN_LOAD_GUILD)
        if rosterPnl.addPlayerBtn then rosterPnl.addPlayerBtn.text:SetText(ns.L.BTN_ADD_PLAYER) end
        rosterPnl.addDKPBtn.text:SetText(ns.L.BTN_ADD_DKP)
        for key, lbl in pairs(rosterPnl.colLabels or {}) do
            lbl:SetText(ns.L[key])
        end
        rosterPnl.emptyHint:SetText(ns.L.EMPTY_ROSTER_HINT)
    end

    local raidPnl = tabPanels.RAID
    if raidPnl then
        raidPnl.lblRaid:SetText(ns.L.HDR_RAID_MEMBERS)
        if raidPnl.btnSyncDesync then raidPnl.btnSyncDesync.text:SetText(ns.L.BTN_SYNC_DESYNC) end
        raidPnl.systemTitle:SetText(ns.L.HDR_DKP_SYSTEM)
        raidPnl.decayCardHdr:SetText(ns.L.CARD_DECAY_HDR)
        raidPnl.decayRateLbl:SetText(ns.L.SYS_DECAY_RATE_LBL)
        raidPnl.decayLastLbl:SetText(ns.L.SYS_DECAY_LAST_LBL)
        raidPnl.bonusCardHdr:SetText(ns.L.CARD_BONUS_HDR)
        raidPnl.bStartLbl:SetText(ns.L.SYS_BONUS_START)
        raidPnl.bOntimeLbl:SetText(ns.L.SYS_BONUS_ONTIME)
        raidPnl.bBossLbl:SetText(ns.L.SYS_BONUS_BOSS)
        raidPnl.bHourlyLbl:SetText(ns.L.SYS_BONUS_HOURLY)
        raidPnl.bEndLbl:SetText(ns.L.SYS_BONUS_END)
        raidPnl.bBenchLbl:SetText(ns.L.SYS_BONUS_BENCH)
        raidPnl.bGraceLbl:SetText(ns.L.SYS_BONUS_GRACE)
        raidPnl.aucCardHdr:SetText(ns.L.CARD_AUC_HDR)
        raidPnl.aucModeLbl:SetText(ns.L.SYS_AUC_MODE_LBL)
        raidPnl.aucMinLbl:SetText(ns.L.SYS_AUC_MIN_LBL)
        raidPnl.aucIncLbl:SetText(ns.L.SYS_AUC_INC_LBL)
        raidPnl.benchHdr:SetText(ns.L.HDR_BENCH_READONLY)
        raidPnl.openBidBtn.text:SetText(ns.L.BTN_VIEW_AUCTION)
    end

    local ledgerPnl = tabPanels.LEDGER
    if ledgerPnl then
        ledgerPnl.kindDrop:SetOptions(getLedgerKindOptions(), ledgerPnl.kindDrop:GetValue())
        ledgerPnl.ledgerSearchBox:SetPlaceholder(ns.L.PH_FILTER_LEDGER)
    end

    local expPnl = tabPanels.EXPORT
    if expPnl then
        expPnl.expTitle:SetText(ns.L.HDR_EXPORT)
        expPnl.btnCSV.text:SetText(ns.L.BTN_EXPORT_CSV)
        if expPnl.btnCSVHist then expPnl.btnCSVHist.text:SetText(ns.L.BTN_EXPORT_CSV_HIST) end
        expPnl.btnTSV.text:SetText(ns.L.BTN_EXPORT_TSV)
        expPnl.btnJSON.text:SetText(ns.L.BTN_EXPORT_JSON)
        expPnl.btnBackup.text:SetText(ns.L.BTN_EXPORT_BACKUP)
        if expPnl.btnSaveDaily then expPnl.btnSaveDaily.text:SetText(ns.L.BTN_SAVE_DAILY_BACKUP) end
        if expPnl.btnOpenBackups then expPnl.btnOpenBackups.text:SetText(ns.L.BTN_OPEN_BACKUPS) end
        expPnl.impTitle:SetText(ns.L.HDR_IMPORT)
        expPnl.btnPreviewImp.text:SetText(ns.L.BTN_PREVIEW)
        expPnl.btnApplyImp.text:SetText(ns.L.BTN_APPLY_IMPORT)
        if not pendingImportPreview then
            expPnl.importStatus:SetText(ns.L.IMPORT_HINT)
        end
    end

    MainFrame.Refresh()
end

if ns.Locale and ns.Locale.OnChanged then
    ns.Locale.OnChanged(MainFrame.ApplyLocale)
end

function MainFrame.Toggle()
    buildFrame()
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
        MainFrame.Refresh()
    end
end

function MainFrame.Show()
    buildFrame()
    frame:Show()
    MainFrame.Refresh()
end
