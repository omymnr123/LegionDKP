-- Ventana emergente de Puja para Raiders + Píldora minimizada (no cierra con ESC en combate).
local ADDON, ns = ...

local Theme = ns.GUI.Theme
local Widgets = ns.GUI.Widgets
local C = Theme.C
local Util = ns.Util
local Database = ns.Database

local BidFrame = {}
ns.GUI.BidFrame = BidFrame

local frame = nil
local pill = nil
local pendingHighConfirm = nil

local CLASS_ARMOR_AFFINITY = {
    WARRIOR = 4, PALADIN = 4,
    HUNTER  = 3, SHAMAN  = 3,
    ROGUE   = 2, DRUID   = 2,
    PRIEST  = 1, MAGE    = 1, WARLOCK = 1,
}

local function checkClassWarning(itemLink)
    local _, _, _, _, _, _, _, _, _, _, _, classID, subClassID = Util.GetItemInfoSafe(itemLink)
    if classID == 4 and subClassID and subClassID >= 1 and subClassID <= 4 then
        local myClass = Util.GetUnitClassFile("player")
        local wanted = CLASS_ARMOR_AFFINITY[myClass]
        if wanted and subClassID > wanted then
            return ns.L.WARN_ARMOR_CLASS
        end
    end
    return nil
end

local function createPill()
    if pill then return pill end
    pill = CreateFrame("Button", "LegionDKPBidPill", UIParent, "BackdropTemplate")
    pill:SetSize(210, 38)
    Theme.ApplyBackdrop(pill, C.bg, C.border, 1)
    Theme.MakeMovable(pill, "BidPill")
    Theme.RestorePosition(pill, "BidPill", "TOP", 0, -90)
    Theme.RegisterScaledFrame(pill)
    pill:SetFrameStrata("HIGH")

    local icon = pill:CreateTexture(nil, "ARTWORK")
    icon:SetSize(24, 24)
    icon:SetPoint("LEFT", 6, 1)
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    pill.icon = icon

    pill.title = Widgets.Label(pill, ns.L.PILL_TITLE, 11, C.gold, "LEFT")
    pill.title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 6, -1)
    pill.title:SetPoint("RIGHT", -6, 0)
    pill.title:SetWordWrap(false)

    pill.sub = Widgets.Label(pill, ns.L.PILL_CLICK, 10, C.parchment, "LEFT")
    pill.sub:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 6, 3)
    pill.sub:SetPoint("RIGHT", -6, 0)
    pill.sub:SetWordWrap(false)

    local barBg = pill:CreateTexture(nil, "BORDER")
    barBg:SetHeight(3)
    barBg:SetPoint("BOTTOMLEFT", 2, 2)
    barBg:SetPoint("BOTTOMRIGHT", -2, 2)
    barBg:SetColorTexture(0.04, 0.04, 0.06, 0.9)

    local barFill = pill:CreateTexture(nil, "ARTWORK")
    barFill:SetHeight(3)
    barFill:SetPoint("BOTTOMLEFT", 2, 2)
    barFill:SetWidth(206)
    barFill:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.95)
    pill.progressFill = barFill

    pill:SetScript("OnClick", function()
        local auc = ns.Auction.GetActive()
        if auc then
            auc.minimized = false
            BidFrame.Refresh()
        end
    end)
    pill:Hide()
    return pill
end

local function createFrame()
    if frame then return frame end
    frame = Widgets.Panel(UIParent, C.bg, C.border, "LegionDKPBidFrame")
    frame:SetSize(362, 250)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    Theme.MakeMovable(frame, "BidFrame")
    Theme.RestorePosition(frame, "BidFrame", "CENTER", 0, 80)
    Theme.RegisterScaledFrame(frame)

    local header = frame:CreateTexture(nil, "BACKGROUND")
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(24)
    Theme.ApplyGradient(header, "HORIZONTAL", { 0.22, 0.14, 0.36, 0.95 }, { 0.12, 0.09, 0.05, 0.95 })

    local closeBtn = Widgets.Button(frame, "X", 22, 18, "danger", function()
        local auc = ns.Auction.GetActive()
        if auc then
            auc.dismissed = true
            auc.minimized = false
        end
        BidFrame.Refresh(false)
    end)
    closeBtn:SetPoint("TOPRIGHT", -8, -4)
    closeBtn:SetBackdropColor(0.24, 0.05, 0.06, 0.98)
    closeBtn.text:ClearAllPoints()
    closeBtn.text:SetPoint("CENTER", 0, 0)
    closeBtn.text:SetTextColor(1.0, 0.28, 0.28, 1.0)
    closeBtn:SetScript("OnEnter", function(self)
        if self._disabled then return end
        self:SetBackdropColor(0.45, 0.09, 0.11, 1.0)
        self.text:SetTextColor(1.0, 0.45, 0.45, 1.0)
    end)
    closeBtn:SetScript("OnLeave", function(self)
        self:SetBackdropColor(0.24, 0.05, 0.06, 0.98)
        self.text:SetTextColor(1.0, 0.28, 0.28, 1.0)
    end)
    frame.closeBtn = closeBtn

    local minBtn = Widgets.Button(frame, "_", 22, 18, "default", function()
        local auc = ns.Auction.GetActive()
        if auc then
            auc.dismissed = false
            auc.minimized = true
        end
        BidFrame.Refresh(false)
    end)
    minBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
    minBtn.text:ClearAllPoints()
    minBtn.text:SetPoint("CENTER", 0, 2)

    -- Zona de objeto
    local itemCard = Widgets.Panel(frame, C.card, C.borderMuted)
    itemCard:SetPoint("TOPLEFT", 10, -29)
    itemCard:SetPoint("TOPRIGHT", -10, -29)
    itemCard:SetHeight(46)

    local iconBtn = CreateFrame("Button", nil, itemCard)
    iconBtn:SetSize(34, 34)
    iconBtn:SetPoint("LEFT", 6, 0)
    local iconTex = iconBtn:CreateTexture(nil, "ARTWORK")
    iconTex:SetAllPoints()
    iconTex:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    iconBtn.tex = iconTex
    iconBtn:SetScript("OnEnter", function(self)
        if self.itemLink and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, self.itemLink)
            GameTooltip:Show()
        end
    end)
    iconBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    iconBtn:SetScript("OnClick", function(self)
        if self.itemLink and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then
            HandleModifiedItemClick(self.itemLink)
        end
    end)
    frame.iconBtn = iconBtn

    frame.itemNameLbl = Widgets.Label(itemCard, "", 12, C.parchment, "LEFT")
    frame.itemNameLbl:SetPoint("TOPLEFT", iconBtn, "TOPRIGHT", 8, -1)
    frame.itemNameLbl:SetPoint("RIGHT", -8, 0)
    frame.itemNameLbl:SetWordWrap(false)

    local cardLvl = itemCard:GetFrameLevel() or 1
    local specTxtFrame = CreateFrame("Frame", nil, itemCard)
    specTxtFrame:SetAllPoints()
    specTxtFrame:SetFrameLevel(cardLvl + 2)

    frame.specLbl = Widgets.Label(specTxtFrame, "", 10, { 1.00, 0.88, 0.16, 1.0 }, "LEFT")
    frame.specLbl:SetFont(Theme.FONT, 10, "OUTLINE")
    frame.specLbl:SetShadowColor(0.95, 0.65, 0.0, 0.75)
    frame.specLbl:SetShadowOffset(0, 0)
    frame.specLbl:SetPoint("BOTTOMLEFT", iconBtn, "BOTTOMRIGHT", 8, 2)
    frame.specLbl:SetWordWrap(false)

    local specGlow = CreateFrame("Frame", nil, itemCard)
    specGlow:SetPoint("TOPLEFT", frame.specLbl, "TOPLEFT", -5, 2)
    specGlow:SetPoint("BOTTOMRIGHT", frame.specLbl, "BOTTOMRIGHT", 5, -2)
    specGlow:SetFrameLevel(cardLvl + 1)

    local sgOuter = specGlow:CreateTexture(nil, "BORDER")
    sgOuter:SetAllPoints()
    if sgOuter.SetBlendMode then sgOuter:SetBlendMode("ADD") end
    sgOuter:SetColorTexture(1.00, 0.72, 0.04, 0.30)

    local sgInner = specGlow:CreateTexture(nil, "ARTWORK")
    sgInner:SetPoint("TOPLEFT", 2, -2)
    sgInner:SetPoint("BOTTOMRIGHT", -2, 2)
    if sgInner.SetBlendMode then sgInner:SetBlendMode("ADD") end
    sgInner:SetColorTexture(1.00, 0.90, 0.18, 0.38)

    if specGlow.CreateAnimationGroup then
        local sgAnim = specGlow:CreateAnimationGroup()
        sgAnim:SetLooping("BOUNCE")
        local sgAlpha = sgAnim:CreateAnimation("Alpha")
        sgAlpha:SetFromAlpha(0.55)
        sgAlpha:SetToAlpha(1.0)
        sgAlpha:SetDuration(0.85)
        sgAlpha:SetSmoothing("IN_OUT")
        specGlow._pulseAnim = sgAnim
    end
    frame.specGlow = specGlow

    frame.metaLbl = Widgets.Label(specTxtFrame, "", 10, C.muted, "LEFT")
    frame.metaLbl:SetPoint("LEFT", frame.specLbl, "RIGHT", 7, 0)
    frame.metaLbl:SetPoint("RIGHT", itemCard, "RIGHT", -8, 0)
    frame.metaLbl:SetWordWrap(false)

    -- Barra de tiempo + aura Glow Rojo al cerrarse la subasta
    local baseLvl = frame:GetFrameLevel() or 1
    frame.timerBar = Widgets.ProgressBar(frame, 342, 20)
    frame.timerBar:SetFrameLevel(baseLvl + 4)
    frame.timerBar:SetPoint("TOPLEFT", 10, -81)
    frame.timerBar:SetPoint("TOPRIGHT", -10, -81)
    frame.timerBar.text:ClearAllPoints()
    frame.timerBar.text:SetPoint("LEFT", 6, 0)
    frame.timerBar.text:SetPoint("RIGHT", -6, 0)
    frame.timerBar.text:SetJustifyH("CENTER")
    frame.timerBar.text:SetWordWrap(false)

    local closedGlow = CreateFrame("Frame", nil, frame)
    closedGlow:SetPoint("TOPLEFT", frame.timerBar, "TOPLEFT", -5, 5)
    closedGlow:SetPoint("BOTTOMRIGHT", frame.timerBar, "BOTTOMRIGHT", 5, -5)
    closedGlow:SetFrameLevel(baseLvl + 2)

    local glowOuterFar = closedGlow:CreateTexture(nil, "BORDER")
    glowOuterFar:SetAllPoints()
    if glowOuterFar.SetBlendMode then glowOuterFar:SetBlendMode("ADD") end
    glowOuterFar:SetColorTexture(0.95, 0.08, 0.10, 0.24)

    local glowOuterNear = closedGlow:CreateTexture(nil, "ARTWORK")
    glowOuterNear:SetPoint("TOPLEFT", 3, -3)
    glowOuterNear:SetPoint("BOTTOMRIGHT", -3, 3)
    if glowOuterNear.SetBlendMode then glowOuterNear:SetBlendMode("ADD") end
    glowOuterNear:SetColorTexture(1.00, 0.14, 0.16, 0.52)

    local glowInner = frame.timerBar:CreateTexture(nil, "BORDER")
    glowInner:SetPoint("TOPLEFT", 1, -1)
    glowInner:SetPoint("BOTTOMRIGHT", -1, 1)
    if glowInner.SetBlendMode then glowInner:SetBlendMode("ADD") end
    glowInner:SetColorTexture(0.75, 0.08, 0.10, 0.48)
    glowInner:Hide()
    frame.timerClosedInner = glowInner

    if closedGlow.CreateAnimationGroup then
        local ag = closedGlow:CreateAnimationGroup()
        ag:SetLooping("BOUNCE")
        local alpha = ag:CreateAnimation("Alpha")
        alpha:SetFromAlpha(0.35)
        alpha:SetToAlpha(1.0)
        alpha:SetDuration(0.70)
        alpha:SetSmoothing("IN_OUT")
        closedGlow._pulseAnim = ag
    end
    closedGlow:Hide()
    frame.timerClosedGlow = closedGlow

    -- Estado de pujas y saldo
    local infoCard = Widgets.Panel(frame, C.panel, C.borderMuted)
    infoCard:SetPoint("TOPLEFT", 10, -107)
    infoCard:SetPoint("TOPRIGHT", -10, -107)
    infoCard:SetHeight(56)
    frame.infoCard = infoCard

    frame.topBidLbl = Widgets.Label(infoCard, "", 11, C.parchment, "LEFT")
    frame.topBidLbl:SetPoint("TOPLEFT", 8, -7)
    frame.topBidLbl:SetPoint("RIGHT", -8, 0)
    frame.topBidLbl:SetWordWrap(false)

    frame.myBalanceLbl = Widgets.Label(infoCard, "", 11, C.green, "LEFT")
    frame.myBalanceLbl:SetPoint("TOPLEFT", 8, -23)
    frame.myBalanceLbl:SetPoint("RIGHT", -8, 0)
    frame.myBalanceLbl:SetWordWrap(false)

    frame.warnLbl = Widgets.Label(infoCard, "", 10, C.amber, "LEFT")
    frame.warnLbl:SetPoint("TOPLEFT", 8, -39)
    frame.warnLbl:SetPoint("RIGHT", -8, 0)
    frame.warnLbl:SetWordWrap(false)

    -- Caja en vivo de Top Pujas / Participantes (solo visible en Puja Abierta o Roll Libre)
    local topCard = Widgets.Panel(frame, C.card, C.borderMuted)
    topCard:SetPoint("TOPLEFT", 10, -169)
    topCard:SetPoint("TOPRIGHT", -10, -169)
    topCard:SetHeight(66)
    frame.topCard = topCard

    frame.topCardHdr = Widgets.Label(topCard, ns.L.BID_TOP_HDR, 10, C.gold, "LEFT")
    frame.topCardHdr:SetPoint("TOPLEFT", 8, -5)
    frame.topCardHdr:SetPoint("RIGHT", -8, 0)
    frame.topCardHdr:SetWordWrap(false)

    frame.topEmptyLbl = Widgets.Label(topCard, ns.L.BID_TOP_NONE, 10, C.muted, "CENTER")
    frame.topEmptyLbl:SetPoint("LEFT", 8, -6)
    frame.topEmptyLbl:SetPoint("RIGHT", -8, -6)
    frame.topEmptyLbl:SetWordWrap(false)

    frame.topRows = {}
    for i = 1, 3 do
        local rowL = Widgets.Label(topCard, "", 10, C.parchment, "LEFT")
        rowL:SetPoint("TOPLEFT", 8, -19 - (i - 1) * 15)
        rowL:SetWidth(212)
        rowL:SetWordWrap(false)
        local rowR = Widgets.Label(topCard, "", 10, C.gold, "RIGHT")
        rowR:SetPoint("TOPRIGHT", -8, -19 - (i - 1) * 15)
        rowR:SetPoint("LEFT", rowL, "RIGHT", 6, 0)
        rowR:SetWordWrap(false)
        frame.topRows[i] = { left = rowL, right = rowR }
    end

    local function trySubmit(amt)
        local auc = ns.Auction.GetActive()
        if not auc then return end
        local cfg = Database.GetConfig()
        local myDKP = ns.DKP.GetBalance(Util.GetMyName())
        local pct = cfg.confirmHighBidPct or 0
        local now = GetTime and GetTime() or 0

        if auc.specType ~= ns.SPEC_TYPES.FREE and pct > 0 and myDKP > 0 and amt >= (myDKP * pct / 100) then
            if not (pendingHighConfirm and pendingHighConfirm.amount == amt and now < pendingHighConfirm.expiresAt) then
                pendingHighConfirm = { amount = amt, expiresAt = now + 4 }
                frame.statusMsg:SetText(string.format(ns.L.BID_HIGH_CONFIRM, amt))
                return
            end
        end
        pendingHighConfirm = nil
        local note = frame.noteBox and frame.noteBox:GetText() or ""
        local ok, err = ns.Auction.SubmitBid(amt, note)
        if not ok then
            frame.statusMsg:SetText("|cffff5555" .. tostring(err) .. "|r")
        else
            local singleSealed = (auc.specType ~= ns.SPEC_TYPES.FREE) and ((auc.mode == ns.AUCTION_MODES.SEALED) or (auc.singleBid ~= false))
            frame.statusMsg:SetText(string.format(singleSealed and ns.L.BID_SENT_SEALED_FMT or ns.L.BID_SENT_FMT, amt))
        end
    end

    frame.btnMin = Widgets.Button(frame, ns.L.BTN_MIN_SHORT, 84, 24, "primary", function()
        local auc = ns.Auction.GetActive()
        if auc then trySubmit(ns.Auction.GetMinNextBid(auc)) end
    end)
    frame.btnMin:SetPoint("TOPLEFT", 10, -241)

    frame.btnPlus5 = Widgets.Button(frame, "+5", 58, 24, "default", function()
        local auc = ns.Auction.GetActive()
        if auc then trySubmit(ns.Auction.GetMinNextBid(auc) + 5) end
    end)
    frame.btnPlus5:SetPoint("LEFT", frame.btnMin, "RIGHT", 5, 0)

    frame.btnPlus10 = Widgets.Button(frame, "+10", 58, 24, "default", function()
        local auc = ns.Auction.GetActive()
        if auc then trySubmit(ns.Auction.GetMinNextBid(auc) + 10) end
    end)
    frame.btnPlus10:SetPoint("LEFT", frame.btnPlus5, "RIGHT", 5, 0)

    frame.btnPlus25 = Widgets.Button(frame, "+25", 58, 24, "default", function()
        local auc = ns.Auction.GetActive()
        if auc then trySubmit(ns.Auction.GetMinNextBid(auc) + 25) end
    end)
    frame.btnPlus25:SetPoint("LEFT", frame.btnPlus10, "RIGHT", 5, 0)

    frame.btnAllIn = Widgets.Button(frame, ns.L.BTN_ALL_IN, 64, 24, "gold", function()
        local myDKP = ns.DKP.GetBalance(Util.GetMyName())
        trySubmit(myDKP)
    end)
    frame.btnAllIn:SetPoint("LEFT", frame.btnPlus25, "RIGHT", 5, 0)

    frame.customBox = Widgets.EditBox(frame, 166, 24, true, ns.L.PH_EXACT_DKP)
    frame.customBox:SetPoint("TOPLEFT", 10, -169)

    frame.noteBox = Widgets.EditBox(frame, 170, 24, false, ns.L.PH_BID_NOTE)
    frame.noteBox:SetPoint("LEFT", frame.customBox, "RIGHT", 6, 0)

    frame.btnCustom = Widgets.Button(frame, ns.L.BTN_BID_CUSTOM, 254, 24, "gold", function()
        local val = frame.customBox:GetNumber()
        if not val then
            frame.statusMsg:SetText(ns.L.ERR_INVALID_NUMBER)
            return
        end
        trySubmit(math.floor(val))
    end)
    frame.btnCustom:SetPoint("TOPLEFT", 10, -199)

    frame.btnPass = Widgets.Button(frame, ns.L.BTN_PASS, 82, 24, "danger", function()
        ns.Auction.PassAuction()
    end)
    frame.btnPass:SetPoint("TOPRIGHT", -10, -199)

    frame.btnFreeRoll = Widgets.Button(frame, ns.L.BTN_FREE_ROLL, 342, 24, "gold", function()
        if RandomRoll then pcall(RandomRoll, 1, 100) end
        ns.Auction.SubmitBid(0, frame.noteBox and frame.noteBox:GetText() or "")
    end)
    frame.btnFreeRoll:SetPoint("TOPLEFT", 10, -241)
    frame.btnFreeRoll:Hide()

    frame.statusMsg = Widgets.Label(frame, "", 10, C.muted, "LEFT")
    frame.statusMsg:SetPoint("TOPLEFT", 10, -226)
    frame.statusMsg:SetPoint("TOPRIGHT", -10, -226)
    frame.statusMsg:SetHeight(20)
    frame.statusMsg:SetJustifyV("MIDDLE")
    frame.statusMsg:SetWordWrap(true)

    frame:Hide()
    return frame
end

function BidFrame.ApplyLocale()
    if frame then
        frame.topCardHdr:SetText(ns.L.BID_TOP_HDR)
        frame.btnAllIn.text:SetText(ns.L.BTN_ALL_IN)
        frame.customBox:SetPlaceholder(ns.L.PH_EXACT_DKP)
        frame.noteBox:SetPlaceholder(ns.L.PH_BID_NOTE)
        frame.btnCustom.text:SetText(ns.L.BTN_BID_CUSTOM)
        frame.btnPass.text:SetText(ns.L.BTN_PASS)
        frame.btnFreeRoll.text:SetText(ns.L.BTN_FREE_ROLL)
    end
    if pill then
        pill.title:SetText(ns.L.PILL_TITLE)
    end
    BidFrame.Refresh(false)
end

if ns.Locale and ns.Locale.OnChanged then
    ns.Locale.OnChanged(BidFrame.ApplyLocale)
end

function BidFrame.UpdateTimerOnly()
    local auc = ns.Auction.GetActive()
    if not auc then return end
    local rem = math.max(0, (auc.endTime or 0) - time())
    local ratio = (auc.duration and auc.duration > 0) and (rem / auc.duration) or 0
    local col = C.gold
    if rem <= 5 then col = C.red elseif rem <= 10 then col = C.amber end

    if frame and frame:IsShown() then
        if auc.status == "OPEN" then
            frame.timerBar:SetBackdropColor(0.03, 0.028, 0.045, 1)
            frame.timerBar:SetBackdropBorderColor(C.borderMuted[1], C.borderMuted[2], C.borderMuted[3], C.borderMuted[4] or 1)
            frame.timerBar.text:SetTextColor(C.parchment[1], C.parchment[2], C.parchment[3], 1)
            frame.timerBar.text:SetShadowColor(0, 0, 0, 1)
            if frame.timerClosedGlow then
                if frame.timerClosedGlow._pulseAnim then frame.timerClosedGlow._pulseAnim:Stop() end
                frame.timerClosedGlow:Hide()
            end
            if frame.timerClosedInner then frame.timerClosedInner:Hide() end
            frame.timerBar:SetProgress(ratio, col, string.format(ns.L.TIMER_REM_FMT, Util.FormatCountdown(rem)))
        else
            frame.timerBar:SetBackdropColor(0.24, 0.03, 0.04, 0.98)
            frame.timerBar:SetBackdropBorderColor(1.0, 0.24, 0.24, 1.0)
            frame.timerBar.text:SetTextColor(1.0, 0.78, 0.78, 1.0)
            frame.timerBar.text:SetShadowColor(0.95, 0.05, 0.05, 1.0)
            frame.timerBar:SetProgress(0, C.red, ns.L.TIMER_CLOSED)
            if frame.timerClosedInner then frame.timerClosedInner:Show() end
            if frame.timerClosedGlow then
                frame.timerClosedGlow:Show()
                if frame.timerClosedGlow._pulseAnim and not frame.timerClosedGlow._pulseAnim:IsPlaying() then
                    frame.timerClosedGlow._pulseAnim:Play()
                end
            end
        end
    end
    if pill and pill:IsShown() then
        pill.sub:SetText(string.format(ns.L.PILL_SUB_FMT, Util.FormatCountdown(rem), ns.Auction.GetMinNextBid(auc)))
        if pill.progressFill then
            pill.progressFill:SetWidth(math.max(1, math.floor(206 * math.max(0, math.min(1, ratio)))))
            pill.progressFill:SetColorTexture(col[1], col[2], col[3], 0.95)
        end
    end
end

function BidFrame.Refresh(isNewStart)
    createFrame()
    createPill()

    local auc = ns.Auction.GetActive()
    if not auc then
        if frame.specGlow and frame.specGlow._pulseAnim then frame.specGlow._pulseAnim:Stop() end
        frame:Hide()
        pill:Hide()
        pendingHighConfirm = nil
        return
    end

    local charCfg = Database.GetCharConfig()
    local classWarn = checkClassWarning(auc.itemLink)
    if isNewStart then
        pendingHighConfirm = nil
        auc.dismissed = false
        frame.statusMsg:SetText("")
        frame.customBox:SetText("")
        frame.noteBox:SetText("")
        if charCfg.autoOpenBidPopup == "MINIMIZED" then
            auc.minimized = true
        elseif charCfg.autoOpenBidPopup == "EQUIPPABLE" and classWarn then
            auc.minimized = true
        else
            auc.minimized = false
        end
    end

    if auc.dismissed then
        if frame.specGlow and frame.specGlow._pulseAnim then frame.specGlow._pulseAnim:Stop() end
        frame:Hide()
        pill:Hide()
        return
    end

    if auc.minimized then
        if frame.specGlow and frame.specGlow._pulseAnim then frame.specGlow._pulseAnim:Stop() end
        frame:Hide()
        pill.icon:SetTexture(auc.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        pill.title:SetText(auc.itemName or ns.L.PILL_TITLE)
        pill:Show()
        BidFrame.UpdateTimerOnly()
        return
    end

    pill:Hide()
    frame.iconBtn.tex:SetTexture(auc.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    frame.iconBtn.itemLink = auc.itemLink
    frame.itemNameLbl:SetText(auc.itemLink or auc.itemName or ns.L.ITEM_GENERIC)

    local modeLabel = (auc.specType == ns.SPEC_TYPES.FREE) and ns.L.BID_MODE_FREE_TAG
        or ((auc.mode == ns.AUCTION_MODES.SEALED) and ns.L.MODE_SEALED or ns.L.MODE_OPEN)
    local specLabel = (auc.specType == ns.SPEC_TYPES.OS) and ns.L.SPEC_OS or ((auc.specType == ns.SPEC_TYPES.FREE) and ns.L.SPEC_FREE or ns.L.SPEC_MS)
    frame.specLbl:SetText(specLabel)
    frame.metaLbl:SetText(string.format(ns.L.BID_META_TAIL_FMT, modeLabel, auc.master or "?"))
    if frame.specGlow then
        frame.specGlow:Show()
        if frame.specGlow._pulseAnim and not frame.specGlow._pulseAnim:IsPlaying() then
            frame.specGlow._pulseAnim:Play()
        end
    end

    local myName = Util.GetMyName()
    local myDKP = ns.DKP.GetBalance(myName)
    local minNext = ns.Auction.GetMinNextBid(auc)
    local isFree = (auc.specType == ns.SPEC_TYPES.FREE)
    local singleSealed = (not isFree) and ((auc.mode == ns.AUCTION_MODES.SEALED) or (auc.singleBid ~= false))

    if isFree then
        frame.topBidLbl:SetText(string.format(ns.L.BID_INFO_FREE, auc.bidCount or 0))
    elseif auc.mode == ns.AUCTION_MODES.SEALED then
        frame.topBidLbl:SetText(string.format(ns.L.BID_INFO_SEALED, auc.minBid or 0, auc.bidCount or 0))
    elseif (auc.topBid or 0) > 0 then
        local winPrefix = (auc.topBidder and myName and Util.SamePlayer(auc.topBidder, myName)) and ns.L.BID_WINNING_TAG or ""
        frame.topBidLbl:SetText(winPrefix .. string.format(ns.L.BID_INFO_OPEN_TOP,
            Theme.HEX.GOLD, auc.topBid, auc.topBidder or "?", minNext))
    else
        frame.topBidLbl:SetText(string.format(ns.L.BID_INFO_OPEN_NONE, Theme.HEX.GOLD, minNext))
    end

    local myBidTxt = auc.myBid and string.format(ns.L.BID_MY_BID_FMT, Theme.HEX.CYAN, auc.myBid) or ""
    frame.myBalanceLbl:SetText(string.format(ns.L.BID_MY_BALANCE_FMT, Theme.HEX.GREEN, myDKP, myBidTxt))
    if classWarn then
        frame.warnLbl:SetText(classWarn)
        frame.warnLbl:SetTextColor(C.amber[1], C.amber[2], C.amber[3], 1)
    elseif (not isFree) and auc.mode == ns.AUCTION_MODES.SEALED then
        frame.warnLbl:SetText(ns.L.BID_PRIVATE_HINT)
        frame.warnLbl:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)
    else
        frame.warnLbl:SetText("")
    end

    -- Quitar completamente el box de Top Pujas cuando está configurada como Puja Ciega
    local showTopCard = isFree or (auc.mode ~= ns.AUCTION_MODES.SEALED)
    frame.topCard:SetShown(showTopCard)

    if showTopCard then
        local list = (Util.SamePlayer(auc.master, myName) and ns.Auction.GetSortedBids(auc)) or auc.topList or {}
        if #list == 0 then
            frame.topEmptyLbl:SetText(ns.L.BID_TOP_NONE)
            frame.topEmptyLbl:Show()
            for i = 1, 3 do frame.topRows[i].left:SetText(""); frame.topRows[i].right:SetText("") end
        else
            frame.topEmptyLbl:Hide()
            for i = 1, 3 do
                local b = list[i]
                if b then
                    local noteStr = (b.note and b.note ~= "") and (" |cff56b4e9[" .. b.note .. "]|r") or ""
                    frame.topRows[i].left:SetText("#" .. i .. " " .. Util.ColorByClass(b.name, b.class) .. noteStr)
                    if isFree then
                        frame.topRows[i].right:SetText(b.roll and string.format(ns.L.ROW_ROLL_FMT, b.roll) or "Roll...")
                    else
                        frame.topRows[i].right:SetText(tostring(b.amount or 0) .. " DKP" .. (b.roll and (" (" .. b.roll .. ")") or ""))
                    end
                else
                    frame.topRows[i].left:SetText("")
                    frame.topRows[i].right:SetText("")
                end
            end
        end
    end

    local isOpen = (auc.status == "OPEN")
    local alreadyLocked = singleSealed and (auc.myBid ~= nil)
    local canEditAndSend = isOpen and (not alreadyLocked)

    local row1Y = showTopCard and -241 or -169
    local row2Y = showTopCard and -271 or -199
    local statusY = row2Y - 27
    frame:SetSize(362, showTopCard and 322 or 250)

    frame.statusMsg:ClearAllPoints()
    frame.statusMsg:SetPoint("TOPLEFT", 10, statusY)
    frame.statusMsg:SetPoint("TOPRIGHT", -10, statusY)

    frame.btnFreeRoll:SetShown(isFree)
    frame.btnMin:SetShown((not isFree) and (not singleSealed))
    frame.btnPlus5:SetShown((not isFree) and (not singleSealed))
    frame.btnPlus10:SetShown((not isFree) and (not singleSealed))
    frame.btnPlus25:SetShown((not isFree) and (not singleSealed))
    frame.btnAllIn:SetShown((not isFree) and (not singleSealed))
    frame.customBox:SetShown(not isFree)
    frame.noteBox:SetShown(not isFree)
    frame.btnCustom:SetShown(not isFree)

    if isFree then
        frame.btnFreeRoll:ClearAllPoints()
        frame.btnFreeRoll:SetSize(342, 24)
        frame.btnFreeRoll:SetPoint("TOPLEFT", 10, row1Y)
        frame.btnFreeRoll:SetDisabledState(not isOpen)
        frame.btnPass:ClearAllPoints()
        frame.btnPass:SetSize(82, 24)
        frame.btnPass:SetPoint("TOPRIGHT", -10, row2Y)
        frame.btnPass:SetDisabledState(not isOpen)
    elseif singleSealed then
        frame.customBox:ClearAllPoints()
        frame.customBox:SetSize(166, 24)
        frame.customBox:SetPoint("TOPLEFT", 10, row1Y)
        frame.customBox:SetPlaceholder(ns.L.PH_EXACT_DKP)

        frame.noteBox:ClearAllPoints()
        frame.noteBox:SetSize(170, 24)
        frame.noteBox:SetPoint("LEFT", frame.customBox, "RIGHT", 6, 0)

        frame.btnCustom:ClearAllPoints()
        frame.btnCustom:SetSize(254, 24)
        frame.btnCustom:SetPoint("TOPLEFT", 10, row2Y)
        frame.btnCustom.text:SetText(ns.L.BTN_BID_SEALED_ONCE)

        frame.btnPass:ClearAllPoints()
        frame.btnPass:SetSize(82, 24)
        frame.btnPass:SetPoint("TOPRIGHT", -10, row2Y)

        frame.customBox.editBox:EnableMouse(canEditAndSend)
        if frame.customBox.editBox.EnableKeyboard then frame.customBox.editBox:EnableKeyboard(canEditAndSend) end
        frame.customBox:SetAlpha(canEditAndSend and 1 or 0.55)

        frame.noteBox.editBox:EnableMouse(canEditAndSend)
        if frame.noteBox.editBox.EnableKeyboard then frame.noteBox.editBox:EnableKeyboard(canEditAndSend) end
        frame.noteBox:SetAlpha(canEditAndSend and 1 or 0.55)

        if alreadyLocked then
            frame.customBox.editBox:ClearFocus()
            frame.noteBox.editBox:ClearFocus()
            frame.customBox:SetText(tostring(auc.myBid))
            if isOpen then
                frame.statusMsg:SetText(string.format(ns.L.BID_ALREADY_LOCKED_FMT, auc.myBid))
            end
        end

        frame.btnCustom:SetDisabledState(not canEditAndSend)
        frame.btnPass:SetDisabledState(not canEditAndSend)
    else
        frame.btnMin:ClearAllPoints()
        frame.btnMin:SetPoint("TOPLEFT", 10, row1Y)

        frame.customBox:ClearAllPoints()
        frame.customBox:SetSize(92, 24)
        frame.customBox:SetPoint("TOPLEFT", 10, row2Y)
        frame.customBox:SetPlaceholder(ns.L.PH_EXACT_DKP)
        frame.customBox.editBox:EnableMouse(isOpen)
        if frame.customBox.editBox.EnableKeyboard then frame.customBox.editBox:EnableKeyboard(isOpen) end
        frame.customBox:SetAlpha(1)

        frame.noteBox:ClearAllPoints()
        frame.noteBox:SetSize(82, 24)
        frame.noteBox:SetPoint("LEFT", frame.customBox, "RIGHT", 5, 0)
        frame.noteBox.editBox:EnableMouse(isOpen)
        if frame.noteBox.editBox.EnableKeyboard then frame.noteBox.editBox:EnableKeyboard(isOpen) end
        frame.noteBox:SetAlpha(1)

        frame.btnCustom:ClearAllPoints()
        frame.btnCustom:SetSize(88, 24)
        frame.btnCustom:SetPoint("LEFT", frame.noteBox, "RIGHT", 5, 0)
        frame.btnCustom.text:SetText(ns.L.BTN_BID_CUSTOM)

        frame.btnPass:ClearAllPoints()
        frame.btnPass:SetSize(65, 24)
        frame.btnPass:SetPoint("TOPRIGHT", -10, row2Y)

        frame.btnMin.text:SetText(string.format(ns.L.BTN_MIN_FMT, minNext))
        frame.btnMin:SetDisabledState(not isOpen)
        frame.btnPlus5:SetDisabledState(not isOpen)
        frame.btnPlus10:SetDisabledState(not isOpen)
        frame.btnPlus25:SetDisabledState(not isOpen)
        frame.btnAllIn:SetDisabledState(not isOpen or myDKP < minNext)
        frame.btnCustom:SetDisabledState(not isOpen)
        frame.btnPass:SetDisabledState(not isOpen)
    end

    frame:Show()
    BidFrame.UpdateTimerOnly()
end
