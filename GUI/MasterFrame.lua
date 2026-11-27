-- Centro de Mando para Oficiales y Master Looter (Asistencia, Decay Semanal, Banquillo y Subastas).
local ADDON, ns = ...

local Theme = ns.GUI.Theme
local Widgets = ns.GUI.Widgets
local C = Theme.C
local Util = ns.Util
local Database = ns.Database

local MasterFrame = {}
ns.GUI.MasterFrame = MasterFrame

local frame = nil
local loadedItemLink = nil
local loadedLootSlot = nil
local selectedWinner = nil
local lootQueue = {}
local linkHooksRegistered = false
local suppressBoxChange = false
local lastCapturedLink = nil
local lastCapturedStamp = 0
local lastQuickKeyStamp = 0
local lastQuickKeyLink = nil
local auctionOnlyView = false
local pendingQuickAuctionOnly = false

local function isChatEditActive()
    if ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow() then
        return true
    end
    if ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow() then
        return true
    end
    return false
end

local function extractPlainItemLink(link, itemLocation)
    local plain = Util.Plain(link)
    if (type(plain) ~= "string" or plain == "") and itemLocation and C_Item and C_Item.GetItemLink then
        local ok, locLink = pcall(C_Item.GetItemLink, itemLocation)
        if ok then plain = Util.Plain(locLink) end
    end
    if type(plain) ~= "string" then return nil end
    if plain:find("|Hitem:", 1, true) or plain:find("item:%d+") then
        return plain
    end
    return nil
end

local function findOpenLootSlot(itemID, rawLink)
    if not (LootFrame and LootFrame:IsShown() and GetNumLootItems and GetLootSlotLink) then
        return nil
    end
    local total = GetNumLootItems() or 0
    for s = 1, total do
        local sLink = Util.Plain(GetLootSlotLink(s))
        if sLink then
            if rawLink and sLink == rawLink then
                return s
            end
            if itemID then
                local sID = Util.GetItemInfoInstantSafe(sLink)
                if sID and sID == itemID then
                    return s
                end
            end
        end
    end
    return nil
end

local function isQuickAuctionComboActive(buttonOverride)
    local cfg = Database and Database.GetConfig and Database.GetConfig()
    local combo = (cfg and cfg.quickAuctionKey) or "SHIFT_ALT_LEFT"
    if combo == "" or combo == "NONE" then return false end

    local shift = IsShiftKeyDown and IsShiftKeyDown() and true or false
    local alt = IsAltKeyDown and IsAltKeyDown() and true or false
    local ctrl = IsControlKeyDown and IsControlKeyDown() and true or false
    local btn = buttonOverride or (GetMouseButtonClicked and GetMouseButtonClicked()) or "LeftButton"

    if combo == "SHIFT_ALT_LEFT" then
        return shift and alt and (not ctrl) and btn == "LeftButton"
    elseif combo == "CTRL_ALT_LEFT" then
        return ctrl and alt and (not shift) and btn == "LeftButton"
    elseif combo == "CTRL_SHIFT_LEFT" then
        return ctrl and shift and (not alt) and btn == "LeftButton"
    elseif combo == "ALT_LEFT" then
        return alt and (not shift) and (not ctrl) and btn == "LeftButton"
    elseif combo == "ALT_RIGHT" then
        return alt and (not shift) and (not ctrl) and btn == "RightButton"
    elseif combo == "SHIFT_RIGHT" then
        return shift and (not alt) and (not ctrl) and btn == "RightButton"
    end
    return false
end

local function tryQuickAuction(link, itemLocation, buttonOverride)
    if isChatEditActive() then return false end
    if not isQuickAuctionComboActive(buttonOverride) then return false end
    local s = ns.Attendance and ns.Attendance.GetSession and ns.Attendance.GetSession()
    if not (s and s.active and IsInRaid and IsInRaid()) then return false end
    if not (ns.Security and (ns.Security.IsGuildOfficer() or ns.Security.CanAuction())) then return false end

    local plainLink = extractPlainItemLink(link, itemLocation)
    if not plainLink then return false end

    local now = (GetTime and GetTime()) or 0
    if plainLink == lastQuickKeyLink and (now - lastQuickKeyStamp) < 0.12 then
        return true
    end
    lastQuickKeyLink = plainLink
    lastQuickKeyStamp = now

    local wasSplitShown = StackSplitFrame and StackSplitFrame.IsShown and StackSplitFrame:IsShown()
    local itemID = Util.GetItemInfoInstantSafe(plainLink)
    local lootSlot = findOpenLootSlot(itemID, plainLink)
    MasterFrame.QuickStartAuction(plainLink, lootSlot)

    if not wasSplitShown and C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            if StackSplitFrame and StackSplitFrame.IsShown and StackSplitFrame:IsShown() then
                StackSplitFrame:Hide()
            end
        end)
    end
    return true
end

local function tryCaptureItemLink(link, itemLocation, fromModifiedClick)
    if isQuickAuctionComboActive() then return end
    if not (frame and frame:IsShown() and frame.itemLinkBox and frame.itemLinkBox.editBox) then return end
    local eb = frame.itemLinkBox.editBox
    if not (eb.HasFocus and eb:HasFocus()) then return end
    if isChatEditActive() then return end

    if fromModifiedClick then
        local isShiftLink = (IsModifiedClick and IsModifiedClick("CHATLINK")) or (IsShiftKeyDown and IsShiftKeyDown())
        if not isShiftLink then return end
    end

    local plainLink = extractPlainItemLink(link, itemLocation)
    if not plainLink then return end

    local now = (GetTime and GetTime()) or 0
    if plainLink == lastCapturedLink and (now - lastCapturedStamp) < 0.05 then
        return
    end
    lastCapturedLink = plainLink
    lastCapturedStamp = now

    local wasSplitShown = StackSplitFrame and StackSplitFrame.IsShown and StackSplitFrame:IsShown()
    local itemID = Util.GetItemInfoInstantSafe(plainLink)
    local lootSlot = findOpenLootSlot(itemID, plainLink)
    MasterFrame.LoadLootItem(plainLink, lootSlot)
    if eb.SetCursorPosition then
        eb:SetCursorPosition(#(eb:GetText() or ""))
    end
    if not wasSplitShown and C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            if StackSplitFrame and StackSplitFrame.IsShown and StackSplitFrame:IsShown() then
                StackSplitFrame:Hide()
            end
        end)
    end
end

local function registerItemLinkHooks()
    if linkHooksRegistered or not hooksecurefunc then return end
    linkHooksRegistered = true

    if ChatFrameUtil and type(ChatFrameUtil.InsertLink) == "function" then
        hooksecurefunc(ChatFrameUtil, "InsertLink", function(link)
            tryCaptureItemLink(link, nil, false)
        end)
    end
    if type(ChatEdit_InsertLink) == "function" then
        hooksecurefunc("ChatEdit_InsertLink", function(link)
            tryCaptureItemLink(link, nil, false)
        end)
    end
    if type(HandleModifiedItemClick) == "function" then
        hooksecurefunc("HandleModifiedItemClick", function(link, itemLocation)
            if tryQuickAuction(link, itemLocation, nil) then return end
            tryCaptureItemLink(link, itemLocation, true)
        end)
    end
    if type(SetItemRef) == "function" then
        hooksecurefunc("SetItemRef", function(link, text, button)
            tryQuickAuction(text or link, nil, button)
        end)
    end
end

function MasterFrame.InitHooks()
    registerItemLinkHooks()
end

local function getSpecOptions()
    return {
        { value = ns.SPEC_TYPES.MS,   label = ns.L.SPEC_MS },
        { value = ns.SPEC_TYPES.OS,   label = ns.L.SPEC_OS },
        { value = ns.SPEC_TYPES.FREE, label = ns.L.SPEC_FREE_BTN },
    }
end

local function getModeOptions()
    return {
        { value = ns.AUCTION_MODES.OPEN,   label = ns.L.MODE_OPEN },
        { value = ns.AUCTION_MODES.SEALED, label = ns.L.MODE_SEALED },
    }
end

local function buildMLCandidateOptions(currentPick)
    local members = (ns.Attendance and ns.Attendance.ScanRaidRoster and ns.Attendance.ScanRaidRoster()) or {}
    local peers = (ns.Comms and ns.Comms.GetPeerInfo and ns.Comms.GetPeerInfo()) or {}
    local myName = Util.GetMyName()

    local enriched = {}
    for _, m in ipairs(members) do
        if m.name then
            local hasAddon = (myName and Util.SamePlayer(m.name, myName)) or (peers[m.name] ~= nil)
            enriched[#enriched + 1] = {
                name = m.name,
                class = m.class,
                online = m.online and true or false,
                isML = m.isML and true or false,
                hasAddon = hasAddon,
            }
        end
    end

    if #enriched == 0 then
        return { { value = "", label = ns.L.OPT_NO_RAID_CANDIDATES } }, "", nil
    end

    table.sort(enriched, function(a, b)
        if a.hasAddon ~= b.hasAddon then return a.hasAddon end
        if a.online ~= b.online then return a.online end
        return a.name:lower() < b.name:lower()
    end)

    local opts = {}
    local cfgML = (Database.GetConfig() and Database.GetConfig().delegatedML) or ""
    local defaultVal = enriched[1].name
    local activeWoWML = nil
    local keepCurrent = nil
    for _, c in ipairs(enriched) do
        local tag = c.hasAddon
            and ("|cff5bd678" .. ns.L.ADDON_TAG_YES .. "|r ")
            or ("|cff9990ac" .. ns.L.ADDON_TAG_NO .. "|r ")
        opts[#opts + 1] = {
            value = c.name,
            label = tag .. Util.ColorByClass(c.name, c.class),
        }
        if c.isML then activeWoWML = c.name end
        if currentPick and currentPick ~= "" and Util.SamePlayer(c.name, currentPick) then
            keepCurrent = c.name
        end
        if cfgML ~= "" and Util.SamePlayer(c.name, cfgML) then
            defaultVal = c.name
        elseif cfgML == "" and c.isML then
            defaultVal = c.name
        end
    end
    return opts, keepCurrent or defaultVal, activeWoWML
end

local function applyRoleLayout()
    if not frame then return end
    local isGuildOff = ns.Security.IsGuildOfficer()
    local isFullOfficer = isGuildOff and (not auctionOnlyView)
    if isFullOfficer then
        frame:SetSize(850, 680)
        frame.titleLbl:SetText(ns.L.MASTER_TITLE)
        frame.leftCol:Show()
        frame.btnCfgOfficer:Show()
        frame.syncBtn:Show()
        frame.titleLbl:ClearAllPoints()
        frame.titleLbl:SetPoint("LEFT", frame.logo, "RIGHT", 8, 0)
        frame.titleLbl:SetPoint("RIGHT", frame.btnCfgOfficer, "LEFT", -10, 0)
        frame.rightCol:ClearAllPoints()
        frame.rightCol:SetPoint("TOPLEFT", frame.leftCol, "TOPRIGHT", 10, 0)
        frame.rightCol:SetPoint("BOTTOMRIGHT", -12, 12)
    else
        frame:SetSize(472, 612)
        frame.titleLbl:SetText(auctionOnlyView and ns.L.QUICK_AUCTION_MGR_TITLE or ns.L.AUCTION_ML_TITLE)
        frame.leftCol:Hide()
        frame.btnCfgOfficer:Hide()
        frame.syncBtn:Hide()
        frame.titleLbl:ClearAllPoints()
        frame.titleLbl:SetPoint("LEFT", frame.logo, "RIGHT", 8, 0)
        frame.titleLbl:SetPoint("RIGHT", frame.closeBtn, "LEFT", -10, 0)
        frame.rightCol:ClearAllPoints()
        frame.rightCol:SetPoint("TOPLEFT", 12, -52)
        frame.rightCol:SetPoint("BOTTOMRIGHT", -12, 12)
    end
end

local function buildFrame()
    if frame then return frame end

    frame = Widgets.Panel(UIParent, C.bg, C.border, "LegionDKPMasterFrame")
    frame:SetSize(850, 680)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    Theme.MakeMovable(frame, "MasterFrame")
    Theme.RestorePosition(frame, "MasterFrame", "CENTER", 40, 20)
    tinsert(UISpecialFrames, "LegionDKPMasterFrame")

    -- Cabecera
    local header = frame:CreateTexture(nil, "BACKGROUND")
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(42)
    Theme.ApplyGradient(header, "HORIZONTAL", { 0.22, 0.14, 0.34, 0.95 }, { 0.14, 0.10, 0.05, 0.95 })

    local logo = frame:CreateTexture(nil, "ARTWORK")
    logo:SetSize(34, 34)
    logo:SetPoint("TOPLEFT", 10, -4)
    logo:SetTexture(ns.ADDON_LOGO)
    frame.logo = logo

    local title = Widgets.Label(frame, ns.L.MASTER_TITLE, 14, C.gold, "LEFT", Theme.DISPLAY_FONT)
    title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
    frame.titleLbl = title

    local closeBtn = Widgets.Button(frame, "X", 24, 24, "default", function() frame:Hide() end)
    closeBtn:SetPoint("TOPRIGHT", -8, -9)
    frame.closeBtn = closeBtn

    local syncBtn = Widgets.Button(frame, ns.L.BTN_SYNC_FULL, 96, 24, "primary", function()
        local ok, err = ns.Comms.BroadcastFullSync(nil, nil, true)
        if ok then
            Util.Print(string.format(ns.L.MSG_SYNC_SENT, Database.Get().revision or 0, (function() local c=0 for _ in pairs(Database.GetPlayers()) do c=c+1 end return c end)()))
        else
            Util.Print("|cffff5555" .. tostring(err) .. "|r")
        end
    end)
    syncBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    frame.syncBtn = syncBtn

    local btnCfgOfficer = Widgets.Button(frame, ns.L.BTN_CFG_OFFICER, 188, 24, "gold", function()
        if ns.GUI.SettingsFrame and ns.GUI.SettingsFrame.OpenOfficerConfig then
            ns.GUI.SettingsFrame.OpenOfficerConfig()
        end
    end)
    btnCfgOfficer:SetPoint("RIGHT", syncBtn, "LEFT", -6, 0)
    frame.btnCfgOfficer = btnCfgOfficer

    title:SetPoint("RIGHT", btnCfgOfficer, "LEFT", -10, 0)
    title:SetWordWrap(false)

    -- =========================================================================
    -- COLUMNA IZQUIERDA: Sesión de Raid, Asistencia, Banquillo, Decay y Reset
    -- =========================================================================
    local leftCol = Widgets.Panel(frame, C.panel, C.borderMuted)
    leftCol:SetPoint("TOPLEFT", 12, -52)
    leftCol:SetPoint("BOTTOMLEFT", 12, 12)
    leftCol:SetWidth(368)
    frame.leftCol = leftCol

    local raidTitle = Widgets.Label(leftCol, ns.L.HDR_RAID_CONTROL, 12, C.gold, "LEFT")
    raidTitle:SetPoint("TOPLEFT", 12, -10)
    raidTitle:SetPoint("RIGHT", -12, 0)
    frame.raidTitle = raidTitle

    frame.sessionStatus = Widgets.Label(leftCol, ns.L.SESSION_INACTIVE, 11, C.muted, "LEFT")
    frame.sessionStatus:SetPoint("TOPLEFT", 12, -28)
    frame.sessionStatus:SetPoint("RIGHT", -12, 0)
    frame.sessionStatus:SetWordWrap(false)

    frame.btnStartSession = Widgets.Button(leftCol, ns.L.BTN_START_RAID, 166, 26, "gold", function()
        local ok, err = ns.Attendance.StartSession(true, false)
        if not ok then Util.Print("|cffff5555" .. tostring(err) .. "|r") end
        MasterFrame.Refresh()
    end)
    frame.btnStartSession:SetPoint("TOPLEFT", 12, -48)

    frame.btnEndSession = Widgets.Button(leftCol, ns.L.BTN_END_RAID, 166, 26, "danger", function()
        local ok, err = ns.Attendance.EndSession(true)
        if not ok then Util.Print("|cffff5555" .. tostring(err) .. "|r") end
        MasterFrame.Refresh()
    end)
    frame.btnEndSession:SetPoint("LEFT", frame.btnStartSession, "RIGHT", 12, 0)

    -- Premios rápidos de raid (requieren haber pulsado Iniciar Raid)
    frame.btnOnTime = Widgets.Button(leftCol, ns.L.BTN_ONTIME, 109, 24, "primary", function()
        local cfg = Database.GetConfig()
        local ok, err = ns.Attendance.AwardRaidBonus(ns.TX_KINDS.ON_TIME, cfg.onTimeBonus, ns.L.REASON_ON_TIME, true)
        if not ok and err then Util.Print("|cffff5555" .. tostring(err) .. "|r") end
        MasterFrame.Refresh()
    end)
    frame.btnOnTime:SetPoint("TOPLEFT", 12, -82)

    frame.btnBoss = Widgets.Button(leftCol, ns.L.BTN_BOSS_KILL, 109, 24, "primary", function()
        local ok, err = ns.Attendance.AwardManualBossKill()
        if not ok and err then Util.Print("|cffff5555" .. tostring(err) .. "|r") end
        MasterFrame.Refresh()
    end)
    frame.btnBoss:SetPoint("LEFT", frame.btnOnTime, "RIGHT", 8, 0)

    frame.btnHourly = Widgets.Button(leftCol, ns.L.BTN_TICK_OFF, 109, 24, "default", function()
        local s = ns.Attendance.GetSession()
        local wantOn = not s.hourlyAuto
        local ok, err = ns.Attendance.SetHourlyAuto(wantOn)
        if not ok and err then Util.Print("|cffff5555" .. tostring(err) .. "|r") end
        MasterFrame.Refresh()
    end)
    frame.btnHourly:SetPoint("LEFT", frame.btnBoss, "RIGHT", 8, 0)

    -- Bono / Ajuste manual a toda la banda o jugador individual
    local customRaidLbl = Widgets.Label(leftCol, ns.L.LBL_QUICK_AWARD, 11, C.muted, "LEFT")
    customRaidLbl:SetPoint("TOPLEFT", 12, -114)
    customRaidLbl:SetPoint("RIGHT", -12, 0)
    customRaidLbl:SetWordWrap(false)
    frame.customRaidLbl = customRaidLbl

    local raidAmtBox = Widgets.EditBox(leftCol, 50, 22, true, "+10")
    raidAmtBox:SetPoint("TOPLEFT", 12, -132)
    local raidReasonBox = Widgets.EditBox(leftCol, 128, 22, false, ns.L.PH_REASON_SHORT)
    raidReasonBox:SetPoint("LEFT", raidAmtBox, "RIGHT", 4, 0)
    frame.raidReasonBox = raidReasonBox
    local raidGiveBtn = Widgets.Button(leftCol, ns.L.BTN_TO_RAID, 70, 22, "gold", function()
        local amt = raidAmtBox:GetNumber()
        local reason = raidReasonBox:GetText()
        local ok, err = ns.Attendance.AwardRaidBonus(ns.TX_KINDS.ADJUST, amt, (reason ~= "" and reason) or ns.L.REASON_RAID_BONUS, true)
        if not ok then Util.Print("|cffff5555" .. tostring(err) .. "|r") end
    end)
    raidGiveBtn:SetPoint("LEFT", raidReasonBox, "RIGHT", 4, 0)
    frame.raidGiveBtn = raidGiveBtn

    local indivGiveBtn = Widgets.Button(leftCol, ns.L.BTN_TO_PLAYER, 76, 22, "primary", function()
        ns.GUI.Dialogs.AdjustDKP(nil, function() MasterFrame.Refresh() end)
    end)
    indivGiveBtn:SetPoint("LEFT", raidGiveBtn, "RIGHT", 4, 0)
    frame.indivGiveBtn = indivGiveBtn

    -- Sección Banquillo (Bench / Reserva)
    local benchTitle = Widgets.Label(leftCol, ns.L.HDR_BENCH, 12, C.gold, "LEFT")
    benchTitle:SetPoint("TOPLEFT", 12, -168)
    frame.benchTitle = benchTitle

    local benchInput = Widgets.EditBox(leftCol, 136, 24, false, ns.L.PH_FULL_NAME)
    benchInput:SetPoint("TOPLEFT", 12, -188)
    frame.benchInput = benchInput

    local benchTargetBtn = Widgets.Button(leftCol, ns.L.BTN_ADD_TARGET, 46, 24, "default", function()
        if UnitExists and UnitExists("target") and UnitIsPlayer and UnitIsPlayer("target") then
            local tName = Util.GetUnitFullName("target")
            if tName then
                local ok, err = ns.Attendance.AddBench(tName)
                if not ok then Util.Print("|cffff5555" .. tostring(err) .. "|r") end
            end
        end
    end)
    benchTargetBtn:SetPoint("LEFT", benchInput, "RIGHT", 4, 0)
    frame.benchTargetBtn = benchTargetBtn

    local benchAddBtn = Widgets.Button(leftCol, ns.L.BTN_ADD_SHORT, 70, 24, "primary", function()
        local ok, err = ns.Attendance.AddBench(benchInput:GetText())
        if ok then benchInput:SetText("") else Util.Print("|cffff5555" .. tostring(err) .. "|r") end
    end)
    benchAddBtn:SetPoint("LEFT", benchTargetBtn, "RIGHT", 4, 0)
    frame.benchAddBtn = benchAddBtn
    local benchClearBtn = Widgets.Button(leftCol, ns.L.BTN_CLEAR, 70, 24, "default", function()
        ns.Attendance.ClearBench()
    end)
    benchClearBtn:SetPoint("LEFT", benchAddBtn, "RIGHT", 4, 0)
    frame.benchClearBtn = benchClearBtn

    frame.benchList = Widgets.VirtualList(leftCol, 22,
        function(parent)
            local r = CreateFrame("Frame", nil, parent, "BackdropTemplate")
            Theme.ApplyBackdrop(r, C.row, { 0, 0, 0, 0 }, 0)
            r.name = Widgets.Label(r, "", 11, C.parchment, "LEFT")
            r.name:SetPoint("LEFT", 8, 0)
            r.del = Widgets.Button(r, ns.L.BTN_REMOVE_SHORT, 54, 18, "danger", function(self)
                if self.playerName then ns.Attendance.RemoveBench(self.playerName) end
            end)
            r.del:SetPoint("RIGHT", -4, 0)
            r.name:SetPoint("RIGHT", r.del, "LEFT", -6, 0)
            r.name:SetWordWrap(false)
            return r
        end,
        function(r, item, idx)
            r:SetBackdropColor(unpack((idx % 2 == 0) and C.rowAlt or C.row))
            r.name:SetText(Util.ColorByClass(item.name, item.class) .. " (" .. (item.dkp or 0) .. ")")
            r.del.text:SetText(ns.L.BTN_REMOVE_SHORT)
            r.del.playerName = item.name
        end
    )
    frame.benchList:SetPoint("TOPLEFT", 12, -218)
    frame.benchList:SetPoint("TOPRIGHT", -12, -218)
    frame.benchList:SetHeight(132)

    -- Tarjeta de Asignación de Master Looter / Subastador (para miembros con addon sin rango Oficial)
    local mlCard = Widgets.Panel(leftCol, C.card, C.border)
    mlCard:SetPoint("TOPLEFT", 12, -358)
    mlCard:SetPoint("TOPRIGHT", -12, -358)
    mlCard:SetHeight(78)

    local mlTitle = Widgets.Label(mlCard, ns.L.HDR_ML_DELEGATE, 11, C.gold, "LEFT")
    mlTitle:SetPoint("TOPLEFT", 10, -7)
    frame.mlTitle = mlTitle

    frame.mlStatusLbl = Widgets.Label(mlCard, "", 10, C.muted, "RIGHT")
    frame.mlStatusLbl:SetPoint("TOPRIGHT", -10, -7)
    frame.mlStatusLbl:SetPoint("LEFT", mlTitle, "RIGHT", 6, 0)
    frame.mlStatusLbl:SetWordWrap(false)

    frame.mlDrop = Widgets.Dropdown(mlCard, 188, { { value = "", label = ns.L.OPT_NO_RAID_CANDIDATES } }, "")
    frame.mlDrop:SetPoint("TOPLEFT", 10, -25)

    frame.mlAssignBtn = Widgets.Button(mlCard, ns.L.BTN_ASSIGN_ML, 78, 24, "gold", function()
        local okGuildOff, gErr = ns.Security.IsGuildOfficer()
        if not okGuildOff then
            Util.Print("|cffff5555" .. tostring(gErr) .. "|r")
            return
        end
        local target = frame.mlDrop and frame.mlDrop:GetValue()
        if not target or target == "" then
            Util.Print("|cffff5555" .. ns.L.ERR_PICK_RAID_PLAYER .. "|r")
            return
        end

        local newCfg = Util.DeepCopy(Database.GetConfig())
        newCfg.delegatedML = target
        Database.ApplyConfig(newCfg, Util.GetMyName())
        ns.Comms.BroadcastConfig()

        local rStatus = ns.Security.GetRaidMemberStatus(target)
        local mlOk, mlErr = Util.SetMasterLooterSafe(target, rStatus and rStatus.unit)
        if mlOk then
            Util.Print("|cff5bd678" .. string.format(ns.L.MSG_ML_DELEGATED_FULL, target) .. "|r")
        else
            Util.Print("|cffd9a441" .. string.format(ns.L.MSG_ML_DELEGATED_ADDON_ONLY, target, tostring(mlErr or "")) .. "|r")
        end

        local peers = (ns.Comms and ns.Comms.GetPeerInfo and ns.Comms.GetPeerInfo()) or {}
        local hasAddon = Util.SamePlayer(target, Util.GetMyName()) or (peers[target] ~= nil)
        if not hasAddon then
            Util.Print(string.format(ns.L.MSG_ML_DELEGATED_NO_ADDON_WARN, target))
        end
        ns.Comms.BroadcastRaidAlert(string.format(ns.L.ALERT_ML_DELEGATED, target))
        MasterFrame.Refresh()
    end)
    frame.mlAssignBtn:SetPoint("LEFT", frame.mlDrop, "RIGHT", 4, 0)

    frame.mlClearBtn = Widgets.Button(mlCard, ns.L.BTN_CLEAR_ML, 54, 24, "default", function()
        local okGuildOff, gErr = ns.Security.IsGuildOfficer()
        if not okGuildOff then
            Util.Print("|cffff5555" .. tostring(gErr) .. "|r")
            return
        end
        local newCfg = Util.DeepCopy(Database.GetConfig())
        newCfg.delegatedML = ""
        Database.ApplyConfig(newCfg, Util.GetMyName())
        ns.Comms.BroadcastConfig()
        Util.Print(ns.L.MSG_ML_CLEARED)
        MasterFrame.Refresh()
    end)
    frame.mlClearBtn:SetPoint("LEFT", frame.mlAssignBtn, "RIGHT", 4, 0)

    frame.mlHintLbl = Widgets.Label(mlCard, ns.L.LBL_ML_HINT, 10, C.muted, "LEFT")
    frame.mlHintLbl:SetPoint("BOTTOMLEFT", 10, 6)
    frame.mlHintLbl:SetPoint("RIGHT", -10, 0)
    frame.mlHintLbl:SetWordWrap(false)

    -- Tarjeta de Decay Semanal
    local decayCard = Widgets.Panel(leftCol, C.card, C.border)
    decayCard:SetPoint("TOPLEFT", 12, -444)
    decayCard:SetPoint("TOPRIGHT", -12, -444)
    decayCard:SetHeight(106)

    local decayTitle = Widgets.Label(decayCard, ns.L.HDR_DECAY_CARD, 12, C.gold, "LEFT")
    decayTitle:SetPoint("TOPLEFT", 10, -7)
    frame.decayTitle = decayTitle

    frame.decayInfoLbl = Widgets.Label(decayCard, "", 11, C.parchment, "LEFT")
    frame.decayInfoLbl:SetPoint("TOPLEFT", 10, -23)
    frame.decayInfoLbl:SetPoint("TOPRIGHT", -10, -23)
    frame.decayInfoLbl:SetWordWrap(true)

    local decayBtn = Widgets.Button(decayCard, ns.L.BTN_PREVIEW_DECAY, 320, 26, "danger", function()
        ns.GUI.Dialogs.DecayPreview(function() MasterFrame.Refresh() end)
    end)
    frame.decayBtn = decayBtn
    decayBtn:SetPoint("BOTTOMLEFT", 10, 8)
    decayBtn:SetPoint("BOTTOMRIGHT", -10, 8)

    -- Tarjeta de Reinicio de Fábrica (Solo Oficiales del Guild)
    local resetCard = Widgets.Panel(leftCol, { 0.14, 0.05, 0.06, 0.95 }, { 0.70, 0.22, 0.22, 0.9 })
    resetCard:SetPoint("BOTTOMLEFT", 12, 10)
    resetCard:SetPoint("BOTTOMRIGHT", -12, 10)
    resetCard:SetHeight(44)
    frame.resetCard = resetCard

    frame.factoryResetBtn = Widgets.Button(resetCard, ns.L.BTN_FACTORY_RESET, 320, 26, "danger", function()
        local okGuildOff, gErr = ns.Security.IsGuildOfficer()
        if not okGuildOff then
            Util.Print("|cffff5555" .. tostring(gErr) .. "|r")
            return
        end
        ns.GUI.Dialogs.FactoryReset(function()
            MasterFrame.Refresh()
            if ns.GUI.MainFrame then ns.GUI.MainFrame.Refresh() end
        end)
    end)
    frame.factoryResetBtn:SetPoint("TOPLEFT", 10, -9)
    frame.factoryResetBtn:SetPoint("BOTTOMRIGHT", -10, 9)

    -- =========================================================================
    -- COLUMNA DERECHA: Gestor de Subasta en Vivo
    -- =========================================================================
    local rightCol = Widgets.Panel(frame, C.panel, C.borderMuted)
    rightCol:SetPoint("TOPLEFT", leftCol, "TOPRIGHT", 10, 0)
    rightCol:SetPoint("BOTTOMRIGHT", -12, 12)
    frame.rightCol = rightCol

    local aucTitle = Widgets.Label(rightCol, ns.L.HDR_AUCTION_MGR, 12, C.gold, "LEFT")
    aucTitle:SetPoint("TOPLEFT", 12, -10)
    frame.aucTitle = aucTitle

    -- Zona para arrastrar objeto o pegar enlace
    local itemSlot = CreateFrame("Button", nil, rightCol, "BackdropTemplate")
    itemSlot:SetSize(44, 44)
    itemSlot:SetPoint("TOPLEFT", 12, -34)
    Theme.ApplyBackdrop(itemSlot, { 0.04, 0.035, 0.06, 1 }, C.borderGold, 1)
    local itemTex = itemSlot:CreateTexture(nil, "ARTWORK")
    itemTex:SetPoint("TOPLEFT", 3, -3)
    itemTex:SetPoint("BOTTOMRIGHT", -3, 3)
    itemTex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    itemTex:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    frame.itemTex = itemTex

    local function loadCursorItem()
        if GetCursorInfo then
            local kind, itemId, itemLink = GetCursorInfo()
            if kind == "item" and (itemLink or itemId) then
                MasterFrame.LoadLootItem(itemLink or itemId, nil)
                if ClearCursor then ClearCursor() end
            end
        end
    end
    itemSlot:SetScript("OnReceiveDrag", loadCursorItem)
    itemSlot:SetScript("OnClick", loadCursorItem)
    itemSlot:SetScript("OnEnter", function(self)
        local tipLink = loadedItemLink or (ns.Auction.GetActive() and ns.Auction.GetActive().itemLink)
        if tipLink and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, tipLink)
            GameTooltip:Show()
        end
    end)
    itemSlot:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

    frame.loadedItemLbl = Widgets.Label(rightCol, ns.L.LBL_DRAG_ITEM, 12, C.parchment, "LEFT")
    frame.loadedItemLbl:SetPoint("TOPLEFT", itemSlot, "TOPRIGHT", 10, -2)
    frame.loadedItemLbl:SetPoint("RIGHT", -12, 0)
    frame.loadedItemLbl:SetWordWrap(false)

    frame.itemLinkBox = Widgets.EditBox(rightCol, 100, 22, false, ns.L.PH_ITEM_LINK)
    frame.itemLinkBox:SetPoint("BOTTOMLEFT", itemSlot, "BOTTOMRIGHT", 10, 0)
    frame.itemLinkBox:SetPoint("RIGHT", rightCol, "RIGHT", -12, 0)
    frame.itemLinkBox.onTextChanged = function(txt)
        if suppressBoxChange then return end
        if txt:find("|Hitem:") or tonumber(txt) then
            MasterFrame.LoadLootItem(txt, nil, true)
        end
    end
    registerItemLinkHooks()

    -- Parámetros de la subasta a lanzar
    local specDrop = Widgets.Dropdown(rightCol, 126, getSpecOptions(), ns.SPEC_TYPES.MS, function(val)
        if loadedItemLink then
            frame.minBidBox:SetText(ns.Auction.GetSuggestedMinBid(loadedItemLink, val))
        end
    end)
    specDrop:SetPoint("TOPLEFT", 12, -90)
    frame.specDrop = specDrop

    local modeDrop = Widgets.Dropdown(rightCol, 118, getModeOptions(), Database.GetConfig().auctionMode or ns.AUCTION_MODES.SEALED)
    modeDrop:SetPoint("LEFT", specDrop, "RIGHT", 6, 0)
    frame.modeDrop = modeDrop

    local minLbl = Widgets.Label(rightCol, ns.L.LBL_MIN_COLON, 11, C.muted)
    minLbl:SetPoint("LEFT", modeDrop, "RIGHT", 8, 0)
    frame.minLbl = minLbl
    frame.minBidBox = Widgets.EditBox(rightCol, 48, 24, true, "10")
    frame.minBidBox:SetPoint("LEFT", minLbl, "RIGHT", 4, 0)

    local durLbl = Widgets.Label(rightCol, ns.L.LBL_SEC_COLON, 11, C.muted)
    durLbl:SetPoint("LEFT", frame.minBidBox, "RIGHT", 8, 0)
    frame.durLbl = durLbl
    frame.durBox = Widgets.EditBox(rightCol, 44, 24, true, "30")
    frame.durBox:SetPoint("LEFT", durLbl, "RIGHT", 4, 0)

    frame.btnStartAuc = Widgets.Button(rightCol, ns.L.BTN_START_AUCTION, 418, 28, "gold", function()
        local target = loadedItemLink or frame.itemLinkBox:GetText()
        local ok, err = ns.Auction.StartAuction(target, {
            specType = frame.specDrop:GetValue(),
            mode = frame.modeDrop:GetValue(),
            minBid = frame.minBidBox:GetNumber(),
            duration = frame.durBox:GetNumber(),
            lootSlot = loadedLootSlot,
        })
        if not ok then
            Util.Print("|cffff5555" .. tostring(err) .. "|r")
        else
            selectedWinner = nil
            MasterFrame.Refresh()
        end
    end)
    frame.btnStartAuc:SetPoint("TOPLEFT", 12, -122)
    frame.btnStartAuc:SetPoint("TOPRIGHT", -12, -122)

    -- Barra de estado de subasta en curso
    frame.aucProgress = Widgets.ProgressBar(rightCol, 418, 20)
    frame.aucProgress:SetPoint("TOPLEFT", 12, -158)
    frame.aucProgress:SetPoint("TOPRIGHT", -12, -158)

    -- Barra de Cola de Botín del Boss
    local queueBar = Widgets.Panel(rightCol, C.card, C.borderMuted)
    queueBar:SetPoint("TOPLEFT", 12, -184)
    queueBar:SetPoint("TOPRIGHT", -12, -184)
    queueBar:SetHeight(34)

    frame.queueLbl = Widgets.Label(queueBar, ns.L.LOOT_QUEUE_EMPTY, 10, C.muted, "LEFT")
    frame.queueLbl:SetPoint("LEFT", 8, 0)
    frame.queueLbl:SetPoint("RIGHT", -8, 0)
    frame.queueLbl:SetWordWrap(false)

    frame.queueClearBtn = Widgets.Button(queueBar, ns.L.BTN_CLEAR, 56, 22, "default", function()
        lootQueue = {}
        MasterFrame.Refresh()
    end)
    frame.queueClearBtn:SetPoint("RIGHT", -6, 0)

    frame.queueSlots = {}
    for i = 1, 7 do
        local qb = CreateFrame("Button", nil, queueBar, "BackdropTemplate")
        qb:SetSize(24, 24)
        qb:SetPoint("LEFT", 126 + (i - 1) * 28, 0)
        Theme.ApplyBackdrop(qb, { 0.04, 0.035, 0.06, 1 }, C.borderGold, 1)
        local qt = qb:CreateTexture(nil, "ARTWORK")
        qt:SetPoint("TOPLEFT", 2, -2)
        qt:SetPoint("BOTTOMRIGHT", -2, 2)
        qt:SetTexCoord(0.06, 0.94, 0.06, 0.94)
        qb.tex = qt
        qb:SetScript("OnClick", function(self)
            if self.queueIdx and lootQueue[self.queueIdx] then
                local picked = table.remove(lootQueue, self.queueIdx)
                MasterFrame.LoadLootItem(picked.link, picked.slot)
            end
        end)
        qb:SetScript("OnEnter", function(self)
            if self.itemLink and GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                pcall(GameTooltip.SetHyperlink, GameTooltip, self.itemLink)
                GameTooltip:Show()
            end
        end)
        qb:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        qb:Hide()
        frame.queueSlots[i] = qb
    end

    local bidHeader = Widgets.Label(rightCol, ns.L.LBL_LIVE_BIDS, 11, C.muted)
    bidHeader:SetPoint("TOPLEFT", 12, -224)
    bidHeader:SetPoint("RIGHT", -12, 0)
    bidHeader:SetWordWrap(false)
    frame.bidHeader = bidHeader

    frame.bidsList = Widgets.VirtualList(rightCol, 24,
        function(parent)
            local r = CreateFrame("Button", nil, parent, "BackdropTemplate")
            Theme.ApplyBackdrop(r, C.row, { 0, 0, 0, 0 }, 0)
            r.name = Widgets.Label(r, "", 12, C.parchment, "LEFT")
            r.name:SetPoint("LEFT", 8, 0)
            r.dkp = Widgets.Label(r, "", 11, C.muted, "RIGHT")
            r.dkp:SetPoint("RIGHT", -130, 0)
            r.name:SetPoint("RIGHT", r.dkp, "LEFT", -8, 0)
            r.name:SetWordWrap(false)
            r.roll = Widgets.Label(r, "", 11, C.cyan, "RIGHT")
            r.roll:SetPoint("RIGHT", -76, 0)
            r.bid = Widgets.Label(r, "", 12, C.gold, "RIGHT")
            r.bid:SetPoint("RIGHT", -8, 0)
            r:SetScript("OnClick", function(self)
                if self.bidderName then
                    selectedWinner = self.bidderName
                    if frame.overridePriceBox then frame.overridePriceBox:SetText("") end
                    MasterFrame.Refresh()
                end
            end)
            return r
        end,
        function(r, item, idx)
            local isSel = (selectedWinner and Util.SamePlayer(selectedWinner, item.name)) or (not selectedWinner and idx == 1)
            r:SetBackdropColor(unpack(isSel and C.rowSelected or ((idx % 2 == 0) and C.rowAlt or C.row)))
            r.bidderName = item.name
            local noteTag = (item.note and item.note ~= "") and (" |cff56b4e9[" .. item.note .. "]|r") or ""
            r.name:SetText((idx == 1 and "|cffd9a441#1|r " or ("#" .. idx .. " ")) .. Util.ColorByClass(item.name, item.class) .. noteTag)
            r.dkp:SetText(string.format(ns.L.ROW_BALANCE_FMT, item.dkp or 0))
            r.roll:SetText(item.roll and string.format(ns.L.ROW_ROLL_FMT, item.roll) or "")
            r.bid:SetText(item.amount .. " DKP")
        end
    )
    frame.bidsList:SetPoint("TOPLEFT", 12, -242)
    frame.bidsList:SetPoint("BOTTOMRIGHT", -12, 102)

    -- Fila 1 de resolución: controles de tiempo, cierre, empate y cancelación (424 px exactos)
    frame.btnExtend = Widgets.Button(rightCol, ns.L.BTN_EXTEND_15, 90, 24, "default", function() ns.Auction.ExtendTime(15) end)
    frame.btnExtend:SetPoint("BOTTOMLEFT", 12, 72)

    frame.btnCloseEarly = Widgets.Button(rightCol, ns.L.BTN_END_NOW, 108, 24, "primary", function()
        ns.Auction.CloseBiddingNow()
        MasterFrame.Refresh()
    end)
    frame.btnCloseEarly:SetPoint("LEFT", frame.btnExtend, "RIGHT", 6, 0)

    frame.btnTie = Widgets.Button(rightCol, ns.L.BTN_CALL_ROLL, 112, 24, "primary", function()
        local ok, err = ns.Auction.CallTieBreakerRoll()
        if not ok and err then Util.Print("|cffff5555" .. tostring(err) .. "|r") end
    end)
    frame.btnTie:SetPoint("LEFT", frame.btnCloseEarly, "RIGHT", 6, 0)

    local function afterResolutionResetSlot()
        selectedWinner = nil
        loadedItemLink = nil
        loadedLootSlot = nil
        frame.itemLinkBox:SetText("")
        frame.overridePriceBox:SetText("")
        frame.itemTex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        frame.loadedItemLbl:SetText(ns.L.LBL_DRAG_ITEM)
        if #lootQueue > 0 then
            local nxt = table.remove(lootQueue, 1)
            MasterFrame.LoadLootItem(nxt.link, nxt.slot)
        else
            MasterFrame.Refresh()
        end
    end

    frame.btnCancelAuc = Widgets.Button(rightCol, ns.L.CANCEL, 96, 24, "danger", function()
        if ns.Auction.CloseAuction("CANCELLED") then
            afterResolutionResetSlot()
        end
    end)
    frame.btnCancelAuc:SetPoint("LEFT", frame.btnTie, "RIGHT", 6, 0)

    -- Fila 2 de resolución sin ganador: Sin Pujas / Desencantar / Basura (424 px exactos)
    frame.btnUnsold = Widgets.Button(rightCol, ns.L.BTN_UNSOLD, 136, 24, "default", function()
        if ns.Auction.CloseAuction("UNSOLD") then
            afterResolutionResetSlot()
        end
    end)
    frame.btnUnsold:SetPoint("BOTTOMLEFT", 12, 42)

    frame.btnDisenchant = Widgets.Button(rightCol, ns.L.BTN_DISENCHANT, 140, 24, "primary", function()
        if ns.Auction.CloseAuction("DISENCHANT") then
            afterResolutionResetSlot()
        end
    end)
    frame.btnDisenchant:SetPoint("LEFT", frame.btnUnsold, "RIGHT", 6, 0)

    frame.btnTrash = Widgets.Button(rightCol, ns.L.BTN_TRASH, 136, 24, "default", function()
        if ns.Auction.CloseAuction("TRASH") then
            afterResolutionResetSlot()
        end
    end)
    frame.btnTrash:SetPoint("LEFT", frame.btnDisenchant, "RIGHT", 6, 0)

    -- Fila 3: Precio manual y adjudicación al ganador
    frame.overrideLbl = Widgets.Label(rightCol, ns.L.LBL_PRICE_COLON, 11, C.muted, "LEFT")
    frame.overrideLbl:SetPoint("BOTTOMLEFT", 12, 17)

    frame.overridePriceBox = Widgets.EditBox(rightCol, 56, 24, true, ns.L.PH_AUTO)
    frame.overridePriceBox:SetPoint("BOTTOMLEFT", frame.overrideLbl, "BOTTOMRIGHT", 6, -5)

    frame.btnAward = Widgets.Button(rightCol, ns.L.BTN_AWARD_ITEM, 300, 26, "gold", function()
        local ovPrice = frame.overridePriceBox:GetNumber()
        local ok, err = ns.Auction.AwardAuction(selectedWinner, ovPrice)
        if not ok then
            Util.Print("|cffff5555" .. tostring(err) .. "|r")
        else
            afterResolutionResetSlot()
        end
    end)
    frame.btnAward:SetPoint("BOTTOMLEFT", frame.overridePriceBox, "BOTTOMRIGHT", 8, -1)
    frame.btnAward:SetPoint("BOTTOMRIGHT", rightCol, "BOTTOMRIGHT", -12, 10)

    local timerElapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        timerElapsed = timerElapsed + (dt or 0)
        if timerElapsed < 0.25 then return end
        timerElapsed = 0
        MasterFrame.UpdateTimerOnly()
    end)
    frame:SetScript("OnHide", function()
        auctionOnlyView = false
    end)

    Theme.RegisterScaledFrame(frame)
    frame:Hide()
    return frame
end

function MasterFrame.LoadLootItem(itemInput, slotIndex, skipBoxWrite)
    if not (ns.Security.IsGuildOfficer() or ns.Security.CanAuction()) then return end
    buildFrame()
    applyRoleLayout()
    local name, link, _, _, _, _, _, _, _, icon = Util.GetItemInfoSafe(itemInput)
    local itemID, _, _, _, instIcon = Util.GetItemInfoInstantSafe(itemInput)
    if not itemID then return end
    if not icon and Util.RequestItemLoad then
        Util.RequestItemLoad(itemID)
    end

    loadedItemLink = link or (type(itemInput) == "string" and itemInput) or ("item:" .. itemID)
    loadedLootSlot = slotIndex
    frame.itemTex:SetTexture(icon or instIcon or "Interface\\Icons\\INV_Misc_QuestionMark")
    frame.loadedItemLbl:SetText(loadedItemLink or name or string.format(ns.L.ITEM_HASH, tonumber(itemID) or 0))
    if not skipBoxWrite then
        suppressBoxChange = true
        frame.itemLinkBox:SetText(loadedItemLink)
        suppressBoxChange = false
    end
    local cfg = Database.GetConfig()
    frame.minBidBox:SetText(ns.Auction.GetSuggestedMinBid(loadedItemLink, frame.specDrop:GetValue()))
    frame.durBox:SetText(cfg.auctionDuration or 30)
    frame:Show()
    MasterFrame.Refresh()
end

function MasterFrame.QueueLootItems(items)
    if not ns.Security.IsGuildOfficer() then return end
    buildFrame()
    local added = 0
    for _, it in ipairs(items or {}) do
        local link = it.link or it.itemLink
        if link then
            local dup = (loadedItemLink == link and loadedLootSlot == it.slot)
            if not dup then
                for _, q in ipairs(lootQueue) do
                    if q.link == link and q.slot == it.slot then dup = true; break end
                end
            end
            if not dup then
                lootQueue[#lootQueue + 1] = {
                    link = link,
                    slot = it.slot,
                    icon = it.texture or it.icon or "Interface\\Icons\\INV_Misc_QuestionMark",
                }
                added = added + 1
            end
        end
    end
    if not loadedItemLink and not ns.Auction.GetActive() and #lootQueue > 0 then
        local first = table.remove(lootQueue, 1)
        MasterFrame.LoadLootItem(first.link, first.slot)
    else
        frame:Show()
        MasterFrame.Refresh()
    end
    if added > 0 then
        Util.Print(string.format(ns.L.MSG_QUEUED_ITEMS, added))
    end
end

function MasterFrame.UpdateTimerOnly()
    if not (frame and frame:IsShown()) then return end
    local auc = ns.Auction.GetActive()
    if auc then
        local rem = math.max(0, (auc.endTime or 0) - time())
        local ratio = (auc.duration and auc.duration > 0) and (rem / auc.duration) or 0
        local txt = (auc.status == "OPEN")
            and string.format(ns.L.AUC_PROGRESS_OPEN, auc.itemName or "?", Util.FormatCountdown(rem), auc.bidCount or 0)
            or string.format(ns.L.AUC_PROGRESS_ENDED, auc.itemName or "?", auc.bidCount or 0)
        frame.aucProgress:SetProgress(ratio, (rem <= 5 and C.red or C.gold), txt)
    else
        frame.aucProgress:SetProgress(0, C.borderMuted, ns.L.NO_ACTIVE_AUCTION)
    end

    local s = ns.Attendance.GetSession()
    local hText
    if s.active and s.hourlyAuto and (s.nextHourlyAt or 0) > 0 then
        local remH = math.max(0, s.nextHourlyAt - time())
        hText = string.format(ns.L.BTN_TICK_CD, Util.FormatCountdown(remH))
    else
        hText = (s.active and s.hourlyAuto) and ns.L.BTN_TICK_ON or ns.L.BTN_TICK_OFF
    end
    if frame.btnHourly.text:GetText() ~= hText then
        frame.btnHourly.text:SetText(hText)
    end
end

function MasterFrame.RefreshMLDropdown()
    if not (frame and frame:IsShown() and frame.mlDrop and ns.Security.IsGuildOfficer()) then return end
    local cfg = Database.GetConfig()
    local curPick = frame.mlDrop:GetValue()
    local opts, defVal, activeWoWML = buildMLCandidateOptions(curPick)
    frame.mlDrop:SetOptions(opts, defVal)
    local curTxt = (cfg.delegatedML and cfg.delegatedML ~= "") and cfg.delegatedML or (activeWoWML or ns.L.ML_NONE)
    frame.mlStatusLbl:SetText(string.format(ns.L.LBL_ML_CURRENT, curTxt))
    frame.mlClearBtn:SetDisabledState(not (cfg.delegatedML and cfg.delegatedML ~= ""))
end

function MasterFrame.SyncConfigDefaults()
    if frame and frame.modeDrop and not ns.Auction.GetActive() then
        frame.modeDrop:SetValue(Database.GetConfig().auctionMode or ns.AUCTION_MODES.SEALED)
    end
end

local function launchQuickAuctionWithSpec(itemInput, slotIndex, specType)
    if not (ns.Security.IsGuildOfficer() or ns.Security.CanAuction()) then return false end

    local activeAuc = ns.Auction.GetActive()
    if activeAuc and activeAuc.status == "OPEN" then
        Util.Print("|cffff5555" .. ns.L.ERR_AUCTION_ACTIVE .. "|r")
        return false
    end

    local cfg = Database.GetConfig()
    local minBid = ns.Auction.GetSuggestedMinBid(itemInput, specType)
    local duration = cfg.auctionDuration or 30
    local mode = cfg.auctionMode or ns.AUCTION_MODES.SEALED

    buildFrame()
    suppressBoxChange = true
    frame.itemLinkBox:SetText(itemInput)
    suppressBoxChange = false

    local name, link, _, _, _, _, _, _, _, icon = Util.GetItemInfoSafe(itemInput)
    local itemID, _, _, _, instIcon = Util.GetItemInfoInstantSafe(itemInput)
    if not icon and Util.RequestItemLoad and itemID then
        Util.RequestItemLoad(itemID)
    end
    loadedItemLink = link or (type(itemInput) == "string" and itemInput) or (itemID and ("item:" .. itemID))
    loadedLootSlot = slotIndex
    frame.itemTex:SetTexture(icon or instIcon or "Interface\\Icons\\INV_Misc_QuestionMark")
    frame.loadedItemLbl:SetText(loadedItemLink or name or string.format(ns.L.ITEM_HASH, tonumber(itemID) or 0))
    frame.specDrop:SetValue(specType)
    frame.modeDrop:SetValue(mode)
    frame.minBidBox:SetText(minBid)
    frame.durBox:SetText(duration)

    selectedWinner = nil
    pendingQuickAuctionOnly = true
    local ok, err = ns.Auction.StartAuction(loadedItemLink, {
        specType = specType,
        mode = mode,
        minBid = minBid,
        duration = duration,
        lootSlot = loadedLootSlot,
    })
    pendingQuickAuctionOnly = false
    if not ok then
        Util.Print("|cffff5555" .. tostring(err) .. "|r")
        MasterFrame.Refresh()
        return false
    end
    return true
end

function MasterFrame.OnAuctionStarted(auc)
    if not (ns.Security.IsGuildOfficer() or ns.Security.CanAuction()) then
        return
    end
    local charCfg = Database.GetCharConfig()
    local optAutoOpen = (charCfg and charCfg.autoOpenAuctionMgr == true) and true or false
    local shouldPop = pendingQuickAuctionOnly or optAutoOpen

    if shouldPop then
        buildFrame()
        if (not frame:IsShown()) or pendingQuickAuctionOnly then
            auctionOnlyView = true
        end
        applyRoleLayout()
        frame:Show()
        if frame.Raise then frame:Raise() end
        MasterFrame.Refresh()
    else
        MasterFrame.Refresh()
    end
end

function MasterFrame.QuickStartAuction(itemInput, slotIndex)
    if not (ns.Security.IsGuildOfficer() or ns.Security.CanAuction()) then return false end

    local activeAuc = ns.Auction.GetActive()
    if activeAuc and activeAuc.status == "OPEN" then
        auctionOnlyView = true
        buildFrame()
        applyRoleLayout()
        frame:Show()
        if frame.Raise then frame:Raise() end
        MasterFrame.Refresh()
        Util.Print("|cffff5555" .. ns.L.ERR_AUCTION_ACTIVE .. "|r")
        return false
    end

    local _, link = Util.GetItemInfoSafe(itemInput)
    local itemID = Util.GetItemInfoInstantSafe(itemInput)
    if not itemID then
        Util.Print("|cffff5555" .. ns.L.ERR_INVALID_ITEM .. "|r")
        return false
    end
    local resolvedLink = link or (type(itemInput) == "string" and itemInput) or ("item:" .. itemID)

    if ns.GUI and ns.GUI.Dialogs and ns.GUI.Dialogs.PickAuctionSpec then
        ns.GUI.Dialogs.PickAuctionSpec(resolvedLink, function(pickedSpec)
            launchQuickAuctionWithSpec(resolvedLink, slotIndex, pickedSpec)
        end)
        return true
    end

    return launchQuickAuctionWithSpec(resolvedLink, slotIndex, ns.SPEC_TYPES.MS)
end

function MasterFrame.Refresh()
    buildFrame()
    if not frame:IsShown() then return end

    local isGuildOff = ns.Security.IsGuildOfficer()
    local canAuc = ns.Security.CanAuction()
    if not isGuildOff and not canAuc then
        frame:Hide()
        return
    end
    applyRoleLayout()

    local cfg = Database.GetConfig()
    local db = Database.Get()
    local s = ns.Attendance.GetSession()
    local raidActive = s.active == true

    if raidActive then
        frame.sessionStatus:SetText(string.format(ns.L.SESSION_ACTIVE_FMT,
            Theme.HEX.GREEN, s.instanceName or ns.L.RAID_GENERIC, s.bossKills or 0))
    else
        frame.sessionStatus:SetText("|cff" .. Theme.HEX.MUTED .. ns.L.SESSION_INACTIVE .. "|r")
    end
    frame.btnHourly.text:SetText((raidActive and s.hourlyAuto) and ns.L.BTN_TICK_ON or ns.L.BTN_TICK_OFF)
    frame.btnStartSession:SetDisabledState(raidActive)
    frame.btnEndSession:SetDisabledState(not raidActive)
    frame.btnOnTime:SetDisabledState(not raidActive)
    frame.btnBoss:SetDisabledState(not raidActive)
    frame.btnHourly:SetDisabledState(not raidActive)
    frame.raidGiveBtn:SetDisabledState(not raidActive)

    if frame.minBidBox:GetText() == "" then frame.minBidBox:SetText(cfg.minBidMain or 10) end
    if frame.durBox:GetText() == "" then frame.durBox:SetText(cfg.auctionDuration or 30) end

    -- Banquillo
    local benchItems = {}
    local players = Database.GetPlayers()
    for name in pairs(Database.GetBench()) do
        local p = players[name]
        benchItems[#benchItems + 1] = {
            name = name,
            class = p and p.class or "UNKNOWN",
            dkp = p and p.dkp or 0,
        }
    end
    table.sort(benchItems, function(a, b) return a.name < b.name end)
    frame.benchList:SetData(benchItems)

    -- Delegación de Master Looter
    MasterFrame.RefreshMLDropdown()

    -- Info Decay
    local inCool, daysLeft = ns.DKP.IsDecayInCooldown()
    local lastDecayStr = (db.lastDecayAt and db.lastDecayAt > 0) and (Util.FormatDate(db.lastDecayAt) .. " (" .. Util.RelativeTime(db.lastDecayAt) .. ")") or ns.L.NEVER_APPLIED
    frame.decayInfoLbl:SetText(string.format(
        ns.L.DECAY_INFO_FMT,
        Theme.HEX.AMBER, cfg.decayPercent or 10, cfg.decayIntervalDays or 7, cfg.decayFloor or 0,
        lastDecayStr, inCool and string.format(ns.L.DECAY_COOL_FMT, daysLeft) or ns.L.DECAY_READY
    ))

    -- Cola de botín visual
    if #lootQueue > 0 then
        frame.queueLbl:ClearAllPoints()
        frame.queueLbl:SetPoint("LEFT", 8, 0)
        frame.queueLbl:SetWidth(114)
        frame.queueLbl:SetText(string.format(ns.L.LBL_LOOT_QUEUE, #lootQueue))
        frame.queueLbl:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
        frame.queueClearBtn:Show()
    else
        frame.queueLbl:ClearAllPoints()
        frame.queueLbl:SetPoint("LEFT", 8, 0)
        frame.queueLbl:SetPoint("RIGHT", -8, 0)
        frame.queueLbl:SetText(ns.L.LOOT_QUEUE_EMPTY)
        frame.queueLbl:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)
        frame.queueClearBtn:Hide()
    end
    for i = 1, 7 do
        local qb = frame.queueSlots[i]
        local qItem = lootQueue[i]
        if qItem then
            qb.queueIdx = i
            qb.itemLink = qItem.link
            qb.tex:SetTexture(qItem.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            qb:Show()
        else
            qb.queueIdx = nil
            qb.itemLink = nil
            qb:Hide()
        end
    end

    -- Subasta en curso
    local auc = ns.Auction.GetActive()
    if not loadedItemLink then
        if auc then
            frame.itemTex:SetTexture(auc.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            frame.loadedItemLbl:SetText(auc.itemLink or auc.itemName or ns.L.LBL_DRAG_ITEM)
        else
            frame.itemTex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
            frame.loadedItemLbl:SetText(ns.L.LBL_DRAG_ITEM)
        end
    end
    local passCount = 0
    if auc and auc.passed then
        for _ in pairs(auc.passed) do passCount = passCount + 1 end
    end
    if auc and passCount > 0 then
        frame.bidHeader:SetText(string.format(ns.L.LBL_LIVE_BIDS_PASS, passCount))
    else
        frame.bidHeader:SetText(ns.L.LBL_LIVE_BIDS)
    end

    frame.btnStartAuc:SetDisabledState(auc ~= nil and auc.status == "OPEN")
    frame.btnExtend:SetDisabledState(auc == nil)
    frame.btnCloseEarly:SetDisabledState(auc == nil or auc.status ~= "OPEN")
    frame.btnTie:SetDisabledState(auc == nil)
    frame.btnUnsold:SetDisabledState(auc == nil)
    frame.btnDisenchant:SetDisabledState(auc == nil)
    frame.btnTrash:SetDisabledState(auc == nil)
    frame.btnCancelAuc:SetDisabledState(auc == nil)

    local bids = auc and ns.Auction.GetSortedBids(auc) or {}
    frame.bidsList:SetData(bids)
    frame.btnAward:SetDisabledState(auc == nil or #bids == 0)

    if frame.resetCard then
        local isGuildOff = ns.Security.IsGuildOfficer()
        frame.resetCard:SetShown(isGuildOff)
    end

    MasterFrame.UpdateTimerOnly()
end

function MasterFrame.ApplyLocale()
    if not frame then return end
    applyRoleLayout()
    frame.syncBtn.text:SetText(ns.L.BTN_SYNC_FULL)
    frame.btnCfgOfficer.text:SetText(ns.L.BTN_CFG_OFFICER)
    frame.raidTitle:SetText(ns.L.HDR_RAID_CONTROL)
    frame.btnStartSession.text:SetText(ns.L.BTN_START_RAID)
    frame.btnEndSession.text:SetText(ns.L.BTN_END_RAID)
    frame.btnOnTime.text:SetText(ns.L.BTN_ONTIME)
    frame.btnBoss.text:SetText(ns.L.BTN_BOSS_KILL)
    frame.customRaidLbl:SetText(ns.L.LBL_QUICK_AWARD)
    frame.raidReasonBox:SetPlaceholder(ns.L.PH_REASON_SHORT)
    frame.raidGiveBtn.text:SetText(ns.L.BTN_TO_RAID)
    frame.indivGiveBtn.text:SetText(ns.L.BTN_TO_PLAYER)
    frame.benchTitle:SetText(ns.L.HDR_BENCH)
    frame.benchInput:SetPlaceholder(ns.L.PH_FULL_NAME)
    frame.benchTargetBtn.text:SetText(ns.L.BTN_ADD_TARGET)
    frame.benchAddBtn.text:SetText(ns.L.BTN_ADD_SHORT)
    frame.benchClearBtn.text:SetText(ns.L.BTN_CLEAR)
    if frame.mlTitle then frame.mlTitle:SetText(ns.L.HDR_ML_DELEGATE) end
    if frame.mlAssignBtn then frame.mlAssignBtn.text:SetText(ns.L.BTN_ASSIGN_ML) end
    if frame.mlClearBtn then frame.mlClearBtn.text:SetText(ns.L.BTN_CLEAR_ML) end
    if frame.mlHintLbl then frame.mlHintLbl:SetText(ns.L.LBL_ML_HINT) end
    frame.decayTitle:SetText(ns.L.HDR_DECAY_CARD)
    frame.decayBtn.text:SetText(ns.L.BTN_PREVIEW_DECAY)
    frame.factoryResetBtn.text:SetText(ns.L.BTN_FACTORY_RESET)
    frame.aucTitle:SetText(ns.L.HDR_AUCTION_MGR)
    if not loadedItemLink then
        frame.loadedItemLbl:SetText(ns.L.LBL_DRAG_ITEM)
    end
    frame.itemLinkBox:SetPlaceholder(ns.L.PH_ITEM_LINK)
    frame.specDrop:SetOptions(getSpecOptions(), frame.specDrop:GetValue())
    frame.modeDrop:SetOptions(getModeOptions(), frame.modeDrop:GetValue())
    frame.minLbl:SetText(ns.L.LBL_MIN_COLON)
    frame.durLbl:SetText(ns.L.LBL_SEC_COLON)
    frame.btnStartAuc.text:SetText(ns.L.BTN_START_AUCTION)
    frame.queueClearBtn.text:SetText(ns.L.BTN_CLEAR)
    frame.bidHeader:SetText(ns.L.LBL_LIVE_BIDS)
    frame.btnExtend.text:SetText(ns.L.BTN_EXTEND_15)
    frame.btnCloseEarly.text:SetText(ns.L.BTN_END_NOW)
    frame.btnTie.text:SetText(ns.L.BTN_CALL_ROLL)
    frame.btnUnsold.text:SetText(ns.L.BTN_UNSOLD)
    frame.btnDisenchant.text:SetText(ns.L.BTN_DISENCHANT)
    frame.btnTrash.text:SetText(ns.L.BTN_TRASH)
    frame.btnCancelAuc.text:SetText(ns.L.CANCEL)
    frame.overrideLbl:SetText(ns.L.LBL_PRICE_COLON)
    frame.overridePriceBox:SetPlaceholder(ns.L.PH_AUTO)
    frame.btnAward.text:SetText(ns.L.BTN_AWARD_ITEM)
    MasterFrame.Refresh()
end

if ns.Locale and ns.Locale.OnChanged then
    ns.Locale.OnChanged(MasterFrame.ApplyLocale)
end

function MasterFrame.Toggle()
    buildFrame()
    if frame:IsShown() then
        if auctionOnlyView and ns.Security.IsGuildOfficer() then
            auctionOnlyView = false
            applyRoleLayout()
            MasterFrame.Refresh()
            return
        end
        frame:Hide()
    else
        if not (ns.Security.IsGuildOfficer() or ns.Security.CanAuction()) then
            local _, err = ns.Security.IsGuildOfficer()
            Util.Print("|cffff5555" .. tostring(err) .. "|r")
            return
        end
        auctionOnlyView = false
        applyRoleLayout()
        frame:Show()
        MasterFrame.Refresh()
    end
end

function MasterFrame.Show()
    buildFrame()
    if not (ns.Security.IsGuildOfficer() or ns.Security.CanAuction()) then return end
    auctionOnlyView = false
    applyRoleLayout()
    frame:Show()
    MasterFrame.Refresh()
end

function MasterFrame.QueueLootItems(items)
    if not (ns.Security.IsGuildOfficer() or ns.Security.CanAuction()) then return end
    buildFrame()
    applyRoleLayout()
    local added = 0
    for _, it in ipairs(items or {}) do
        local link = it.link or it.itemLink
        if link then
            local dup = (loadedItemLink == link and loadedLootSlot == it.slot)
            if not dup then
                for _, q in ipairs(lootQueue) do
                    if q.link == link and q.slot == it.slot then dup = true; break end
                end
            end
            if not dup then
                lootQueue[#lootQueue + 1] = {
                    link = link,
                    slot = it.slot,
                    icon = it.texture or it.icon or "Interface\\Icons\\INV_Misc_QuestionMark",
                }
                added = added + 1
            end
        end
    end
    if not loadedItemLink and not ns.Auction.GetActive() and #lootQueue > 0 then
        local first = table.remove(lootQueue, 1)
        MasterFrame.LoadLootItem(first.link, first.slot)
    else
        frame:Show()
        MasterFrame.Refresh()
    end
    if added > 0 then
        Util.Print(string.format(ns.L.MSG_QUEUED_ITEMS, added))
    end
end
