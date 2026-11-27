-- Paleta visual, tipografía, gradientes, persistencia de posición y banner de alertas para Legión de las Sombras.
local ADDON, ns = ...

ns.GUI = ns.GUI or {}
local Theme = {}
ns.GUI.Theme = Theme

Theme.WHITE = "Interface\\Buttons\\WHITE8x8"
Theme.FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
Theme.DISPLAY_FONT = "Fonts\\MORPHEUS.TTF"

-- Paleta Obsidiana + Sombra Violeta + Oro Antiguo
Theme.C = {
    bg          = { 0.048, 0.044, 0.068, 0.97 },
    panel       = { 0.080, 0.073, 0.112, 0.98 },
    card        = { 0.105, 0.095, 0.145, 1.00 },
    row         = { 0.112, 0.102, 0.155, 0.95 },
    rowAlt      = { 0.092, 0.084, 0.128, 0.95 },
    rowHover    = { 0.185, 0.150, 0.275, 1.00 },
    rowSelected = { 0.240, 0.185, 0.105, 1.00 },

    border      = { 0.300, 0.235, 0.440, 0.90 },
    borderGold  = { 0.850, 0.640, 0.250, 0.95 },
    borderMuted = { 0.200, 0.180, 0.260, 0.85 },

    shadowViolet = { 0.616, 0.420, 1.000, 1.00 },
    gold         = { 0.850, 0.640, 0.250, 1.00 },
    parchment    = { 0.920, 0.885, 0.805, 1.00 },
    muted        = { 0.600, 0.565, 0.675, 1.00 },
    dim          = { 0.420, 0.395, 0.480, 1.00 },

    green        = { 0.357, 0.839, 0.471, 1.00 },
    red          = { 0.878, 0.322, 0.322, 1.00 },
    amber        = { 0.941, 0.627, 0.188, 1.00 },
    cyan         = { 0.337, 0.706, 0.914, 1.00 },

    btnDefault   = { 0.145, 0.132, 0.205, 1.00 },
    btnHover     = { 0.225, 0.195, 0.325, 1.00 },
    btnPrimary   = { 0.310, 0.200, 0.520, 1.00 },
    btnPrimaryHi = { 0.410, 0.275, 0.670, 1.00 },
    btnGold      = { 0.350, 0.255, 0.085, 1.00 },
    btnGoldHi    = { 0.480, 0.350, 0.115, 1.00 },
    btnDanger    = { 0.380, 0.110, 0.125, 1.00 },
    btnDangerHi  = { 0.540, 0.155, 0.175, 1.00 },
}

Theme.HEX = {
    GOLD      = "d9a441",
    VIOLET    = "9d6bff",
    PARCHMENT = "ebe2cd",
    MUTED     = "9990ac",
    GREEN     = "5bd678",
    RED       = "e05252",
    AMBER     = "f0a030",
    CYAN      = "56b4e9",
}

local scaledFrames = {}
local scaledSet = {}

function Theme.GetUIScale()
    local charCfg = ns.Database and ns.Database.GetCharConfig and ns.Database.GetCharConfig()
    local sc = (charCfg and tonumber(charCfg.uiScale)) or 1.0
    if sc < 0.80 then sc = 0.80 elseif sc > 1.25 then sc = 1.25 end
    return sc
end

local function refreshFrameBorders(f)
    if not (f and f._ldsBorders) then return end
    local eff = (f.GetEffectiveScale and f:GetEffectiveScale()) or (UIParent and UIParent:GetEffectiveScale()) or 1
    if not eff or eff <= 0 then eff = 1 end
    local req = f._ldsEdgeSize or 1
    if req <= 0 then
        for _, tex in pairs(f._ldsBorders) do tex:Hide() end
        return
    end
    -- Garantiza >= ~1.8 px físicos para que ningún borde de caja desaparezca al reescalar
    local t = math.max(req, 1.8 / eff)
    local b = f._ldsBorders
    b.top:SetHeight(t);    b.top:Show()
    b.bottom:SetHeight(t); b.bottom:Show()
    b.left:SetWidth(t);    b.left:Show()
    b.right:SetWidth(t);   b.right:Show()
end

function Theme.RegisterScaledFrame(f)
    if not f or not f.SetScale then return end
    if not scaledSet[f] then
        scaledSet[f] = true
        scaledFrames[#scaledFrames + 1] = f
    end
    local sc = Theme.GetUIScale()
    pcall(f.SetScale, f, sc)
    refreshFrameBorders(f)
end

function Theme.ApplyUIScale(scaleVal)
    local sc = tonumber(scaleVal) or 1.0
    if sc < 0.80 then sc = 0.80 elseif sc > 1.25 then sc = 1.25 end
    for i = 1, #scaledFrames do
        local f = scaledFrames[i]
        if f and f.SetScale then
            pcall(f.SetScale, f, sc)
            refreshFrameBorders(f)
        end
    end
end

function Theme.ApplyBackdrop(frame, bg, border, edgeSize)
    if not frame or not frame.SetBackdrop then return end
    local edge = (edgeSize == nil) and 1 or edgeSize
    frame:SetBackdrop({
        bgFile = Theme.WHITE,
    })
    local cBg = bg or Theme.C.panel
    local cBd = border or Theme.C.border
    frame._ldsEdgeSize = edge
    frame:SetBackdropColor(cBg[1], cBg[2], cBg[3], cBg[4] or 1)

    if edge > 0 and not frame._ldsBorders then
        local bTop = frame:CreateTexture(nil, "OVERLAY", nil, 7)
        bTop:SetPoint("TOPLEFT", 0, 0)
        bTop:SetPoint("TOPRIGHT", 0, 0)

        local bBot = frame:CreateTexture(nil, "OVERLAY", nil, 7)
        bBot:SetPoint("BOTTOMLEFT", 0, 0)
        bBot:SetPoint("BOTTOMRIGHT", 0, 0)

        local bLeft = frame:CreateTexture(nil, "OVERLAY", nil, 7)
        bLeft:SetPoint("TOPLEFT", 0, 0)
        bLeft:SetPoint("BOTTOMLEFT", 0, 0)

        local bRight = frame:CreateTexture(nil, "OVERLAY", nil, 7)
        bRight:SetPoint("TOPRIGHT", 0, 0)
        bRight:SetPoint("BOTTOMRIGHT", 0, 0)

        frame._ldsBorders = { top = bTop, bottom = bBot, left = bLeft, right = bRight }
        frame:HookScript("OnShow", refreshFrameBorders)
        frame:HookScript("OnSizeChanged", refreshFrameBorders)

        function frame:SetBackdropBorderColor(r, g, b, a)
            local alpha = (a == nil) and 1 or a
            if self._ldsBorders then
                if self._ldsEdgeSize <= 0 or alpha <= 0 then
                    for _, tex in pairs(self._ldsBorders) do tex:Hide() end
                else
                    for _, tex in pairs(self._ldsBorders) do
                        tex:SetColorTexture(r or 1, g or 1, b or 1, alpha)
                    end
                    refreshFrameBorders(self)
                end
            end
        end
    elseif not frame._ldsHasNoopBorderHook and edge <= 0 then
        frame._ldsHasNoopBorderHook = true
        function frame:SetBackdropBorderColor() end
    end

    frame:SetBackdropBorderColor(cBd[1], cBd[2], cBd[3], cBd[4] or 1)
    refreshFrameBorders(frame)
end

function Theme.ApplyGradient(tex, orientation, colA, colB)
    if not tex then return end
    tex:SetColorTexture(1, 1, 1, 1)
    if CreateColor and tex.SetGradient then
        local ok = pcall(tex.SetGradient, tex, orientation,
            CreateColor(colA[1], colA[2], colA[3], colA[4] or 1),
            CreateColor(colB[1], colB[2], colB[3], colB[4] or 1))
        if ok then return end
    end
    tex:SetColorTexture(colA[1], colA[2], colA[3], colA[4] or 1)
end

function Theme.RaiseWindow(frameOrChild)
    local cur = frameOrChild
    while cur do
        if cur._ldsWindow then
            if cur.Raise then pcall(cur.Raise, cur) end
            return
        end
        cur = cur.GetParent and cur:GetParent() or nil
    end
end

function Theme.MakeMovable(frame, posKey, onMoved)
    frame._ldsWindow = true
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    if frame.HookScript then
        frame:HookScript("OnMouseDown", function(self)
            if self.Raise then pcall(self.Raise, self) end
        end)
        frame:HookScript("OnShow", function(self)
            if self.Raise then pcall(self.Raise, self) end
        end)
    end
    frame:SetScript("OnDragStart", function(self)
        if self.Raise then pcall(self.Raise, self) end
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        local charCfg = ns.Database and ns.Database.GetCharConfig and ns.Database.GetCharConfig()
        if charCfg and posKey then
            charCfg.positions = charCfg.positions or {}
            charCfg.positions[posKey] = { point = point, relPoint = relPoint, x = x, y = y }
        end
        if onMoved then onMoved(self) end
    end)
end

function Theme.RestorePosition(frame, posKey, defaultPoint, defaultX, defaultY)
    local charCfg = ns.Database and ns.Database.GetCharConfig and ns.Database.GetCharConfig()
    local pos = charCfg and charCfg.positions and posKey and charCfg.positions[posKey]
    frame:ClearAllPoints()
    if pos and pos.point then
        frame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    else
        frame:SetPoint(defaultPoint or "CENTER", UIParent, defaultPoint or "CENTER", defaultX or 0, defaultY or 0)
    end
end

-- Banner flotante de alertas sincronizadas (reemplazo visual limpio cuando SendChatMessage está restringido)
local alertBanner = nil
local alertHideTimer = nil

local ARROW_WIDTHS = { 2, 6, 10, 14, 18, 22 }

local function resolveAlertVisual(message, meta)
    local kind = meta and meta.kind
    local itemRef = meta and meta.item
    local explicitIcon = meta and meta.icon

    if not kind and type(message) == "string" then
        local linkInMsg = message:match("(|Hitem:[^|]+|h)")
        if linkInMsg then
            kind = "ITEM"
            itemRef = itemRef or linkInMsg
        elseif message:find("%+%d+%s*DKP") then
            kind = "DKP_UP"
        elseif message:find("%-%d+%s*DKP") or message:lower():find("decay") then
            kind = "DKP_DOWN"
        end
    end

    if kind == "ITEM" then
        local Util = ns.Util
        local iconTex = explicitIcon
        local quality
        if Util and itemRef then
            local _, _, q, _, _, _, _, _, _, tex = Util.GetItemInfoSafe(itemRef)
            quality = q
            iconTex = iconTex or tex
            if not iconTex then
                local _, _, _, _, instIcon = Util.GetItemInfoInstantSafe(itemRef)
                iconTex = instIcon
            end
        end
        return "ITEM", iconTex or "Interface\\Icons\\INV_Misc_QuestionMark", quality
    elseif kind == "DKP_UP" or kind == "DKP_DOWN" then
        return kind
    end
    return "NONE"
end

local function setAlertArrow(badge, isUp)
    local col = isUp and { 0.25, 0.95, 0.45, 1.0 } or { 1.00, 0.28, 0.28, 1.0 }
    local bg = isUp and { 0.04, 0.14, 0.06, 0.95 } or { 0.16, 0.04, 0.05, 0.95 }
    local bd = isUp and Theme.C.green or { 0.90, 0.28, 0.28, 0.95 }
    badge:SetBackdropColor(bg[1], bg[2], bg[3], bg[4])
    badge:SetBackdropBorderColor(bd[1], bd[2], bd[3], bd[4] or 1)

    local dir = isUp and 1 or -1
    for i = 1, 6 do
        local bar = badge.headSlices[i]
        local yOff = dir * (10 - (i - 1) * 2)
        bar:ClearAllPoints()
        bar:SetPoint("CENTER", 0, yOff)
        bar:SetColorTexture(col[1], col[2], col[3], col[4])
    end
    badge.stem:ClearAllPoints()
    badge.stem:SetPoint("CENTER", 0, -6 * dir)
    badge.stem:SetColorTexture(col[1], col[2], col[3], col[4])
end

function Theme.ShowAlertBanner(message, sender, meta)
    if not CreateFrame or not UIParent then return end
    if not alertBanner then
        alertBanner = CreateFrame("Frame", "LegionDKPAlertBanner", UIParent, "BackdropTemplate")
        alertBanner:SetSize(520, 48)
        alertBanner:SetPoint("TOP", UIParent, "TOP", 0, -135)
        alertBanner:SetFrameStrata("FULLSCREEN_DIALOG")
        Theme.ApplyBackdrop(alertBanner, { 0.06, 0.04, 0.10, 0.94 }, Theme.C.border, 1)

        local bg = alertBanner:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        Theme.ApplyGradient(bg, "HORIZONTAL", { 0.18, 0.10, 0.30, 0.45 }, { 0.25, 0.17, 0.05, 0.35 })

        -- Icono del ítem subastado
        local itemSlot = CreateFrame("Frame", nil, alertBanner, "BackdropTemplate")
        itemSlot:SetSize(36, 36)
        itemSlot:SetPoint("LEFT", 10, 0)
        Theme.ApplyBackdrop(itemSlot, { 0.04, 0.035, 0.06, 1 }, Theme.C.border, 1)
        local itemTex = itemSlot:CreateTexture(nil, "ARTWORK")
        itemTex:SetPoint("TOPLEFT", 2, -2)
        itemTex:SetPoint("BOTTOMRIGHT", -2, 2)
        itemTex:SetTexCoord(0.06, 0.94, 0.06, 0.94)
        itemSlot.tex = itemTex
        itemSlot:Hide()
        alertBanner.itemSlot = itemSlot

        -- Insignia vectorial de flecha verde (+DKP) / roja (-DKP)
        local arrowBadge = CreateFrame("Frame", nil, alertBanner, "BackdropTemplate")
        arrowBadge:SetSize(36, 36)
        arrowBadge:SetPoint("LEFT", 10, 0)
        Theme.ApplyBackdrop(arrowBadge, { 0.04, 0.14, 0.06, 0.95 }, Theme.C.green, 1)
        arrowBadge.headSlices = {}
        for i = 1, 6 do
            local sl = arrowBadge:CreateTexture(nil, "ARTWORK")
            sl:SetSize(ARROW_WIDTHS[i], 2)
            arrowBadge.headSlices[i] = sl
        end
        local stem = arrowBadge:CreateTexture(nil, "ARTWORK")
        stem:SetSize(8, 10)
        arrowBadge.stem = stem
        arrowBadge:Hide()
        alertBanner.arrowBadge = arrowBadge

        local title = alertBanner:CreateFontString(nil, "OVERLAY")
        title:SetFont(Theme.FONT, 11, "OUTLINE")
        title:SetPoint("TOP", 0, -7)
        title:SetTextColor(0.85, 0.64, 0.25)
        alertBanner.title = title

        local body = alertBanner:CreateFontString(nil, "OVERLAY")
        body:SetFont(Theme.FONT, 13, "OUTLINE")
        body:SetPoint("BOTTOM", 0, 8)
        body:SetWidth(492)
        body:SetWordWrap(false)
        body:SetTextColor(0.98, 0.95, 0.88)
        alertBanner.body = body
        alertBanner:Hide()
    end

    local visKind, itemIcon, quality = resolveAlertVisual(message, meta)
    local hasBadge = (visKind ~= "NONE")
    if visKind == "ITEM" then
        alertBanner.arrowBadge:Hide()
        alertBanner.itemSlot.tex:SetTexture(itemIcon)
        local qr, qg, qb = Theme.C.border[1], Theme.C.border[2], Theme.C.border[3]
        local qFn = (C_Item and type(C_Item.GetItemQualityColor) == "function" and C_Item.GetItemQualityColor) or GetItemQualityColor
        if quality and type(qFn) == "function" then
            local okQ, r, g, b = pcall(qFn, quality)
            if okQ and r then qr, qg, qb = r, g, b end
        end
        alertBanner.itemSlot:SetBackdropBorderColor(qr, qg, qb, 0.95)
        alertBanner.itemSlot:Show()
    elseif visKind == "DKP_UP" or visKind == "DKP_DOWN" then
        alertBanner.itemSlot:Hide()
        setAlertArrow(alertBanner.arrowBadge, visKind == "DKP_UP")
        alertBanner.arrowBadge:Show()
    else
        alertBanner.itemSlot:Hide()
        alertBanner.arrowBadge:Hide()
    end

    local xOff = hasBadge and 18 or 0
    alertBanner.title:ClearAllPoints()
    alertBanner.title:SetPoint("TOP", xOff, -7)
    alertBanner.body:ClearAllPoints()
    alertBanner.body:SetPoint("BOTTOM", xOff, 8)
    alertBanner.body:SetWidth(hasBadge and 452 or 492)

    alertBanner.title:SetText((ns.L and ns.L.BANNER_TITLE or "LEGIÓN DE LAS SOMBRAS") .. (sender and (" • " .. sender) or ""))
    alertBanner.body:SetText(tostring(message or ""))
    alertBanner:SetAlpha(1)
    alertBanner:Show()

    if alertHideTimer and alertHideTimer.Cancel then
        alertHideTimer:Cancel()
    end
    if C_Timer and C_Timer.NewTimer then
        alertHideTimer = C_Timer.NewTimer(4.5, function()
            if alertBanner then alertBanner:Hide() end
        end)
    end
end
