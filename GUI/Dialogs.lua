-- Diálogos modales limpios: Confirmación de Decay con vista previa, Ajuste DKP, Reinicio y Export/Import.
local ADDON, ns = ...

local Theme = ns.GUI.Theme
local Widgets = ns.GUI.Widgets
local C = Theme.C

local Dialogs = {}
ns.GUI.Dialogs = Dialogs

local modalBackdrop = nil
local currentDialog = nil

local function closeModal()
    if Widgets.CloseDropdown then Widgets.CloseDropdown() end
    if currentDialog then
        currentDialog:Hide()
        currentDialog:SetParent(nil)
        currentDialog = nil
    end
    if modalBackdrop then modalBackdrop:Hide() end
end

local function createBaseModal(titleText, width, height)
    closeModal()
    if not modalBackdrop then
        modalBackdrop = CreateFrame("Frame", "LegionDKPModalBackdrop", UIParent)
        modalBackdrop:SetAllPoints(UIParent)
        modalBackdrop:SetFrameStrata("DIALOG")
        modalBackdrop:EnableMouse(true)
        local bg = modalBackdrop:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.55)
    end
    modalBackdrop:Show()

    local f = Widgets.Panel(modalBackdrop, C.bg, C.border)
    f:SetSize(width or 420, height or 220)
    f:SetPoint("CENTER")
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:EnableMouse(true)
    if Theme.GetUIScale then
        pcall(f.SetScale, f, Theme.GetUIScale())
    end

    local header = f:CreateTexture(nil, "BACKGROUND")
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(32)
    Theme.ApplyGradient(header, "HORIZONTAL", { 0.16, 0.11, 0.25, 0.9 }, { 0.08, 0.07, 0.11, 0.9 })

    local logo = f:CreateTexture(nil, "ARTWORK")
    logo:SetSize(24, 24)
    logo:SetPoint("TOPLEFT", 10, -4)
    logo:SetTexture(ns.ADDON_LOGO)

    local title = Widgets.Label(f, titleText, 13, C.gold, "LEFT")
    title:SetPoint("LEFT", logo, "RIGHT", 6, 0)

    local closeBtn = Widgets.Button(f, "X", 22, 22, "default", closeModal)
    closeBtn:SetPoint("TOPRIGHT", -6, -5)
    title:SetPoint("RIGHT", closeBtn, "LEFT", -8, 0)
    title:SetWordWrap(false)

    currentDialog = f
    return f
end

--- Diálogo de confirmación genérico.
function Dialogs.Confirm(title, message, confirmLabel, isDanger, onConfirm)
    local f = createBaseModal(title, 440, 190)

    local msg = Widgets.Label(f, message, 12, C.parchment, "LEFT")
    msg:SetPoint("TOPLEFT", 16, -46)
    msg:SetPoint("TOPRIGHT", -16, -46)
    msg:SetWordWrap(true)
    msg:SetJustifyV("TOP")

    local cancelBtn = Widgets.Button(f, ns.L.CANCEL, 100, 26, "default", closeModal)
    cancelBtn:SetPoint("BOTTOMRIGHT", -14, 14)

    local okBtn = Widgets.Button(f, confirmLabel or ns.L.CONFIRM, 130, 26, isDanger and "danger" or "gold", function()
        closeModal()
        if onConfirm then onConfirm() end
    end)
    okBtn:SetPoint("RIGHT", cancelBtn, "LEFT", -8, 0)
end

--- Diálogo completo para Añadir/Dar/Quitar o Fijar DKP de un jugador (nuevo o existente).
function Dialogs.AdjustDKP(playerName, onDone)
    local initialName = playerName and (ns.Util.NormalizeName(playerName) or playerName) or ""
    local modalTitle = initialName ~= "" and string.format(ns.L.DLG_ADJUST_TITLE, initialName) or ns.L.DLG_ADD_TITLE
    local f = createBaseModal(modalTitle, 450, 320)

    local lblPlayer = Widgets.Label(f, ns.L.LBL_PLAYER_FULL, 12, C.muted, "LEFT")
    lblPlayer:SetPoint("TOPLEFT", 16, -42)

    local nameBox = Widgets.EditBox(f, 366, 24, false, ns.L.PH_PLAYER_EX)
    nameBox:SetPoint("TOPLEFT", 16, -60)
    if initialName ~= "" then nameBox:SetText(initialName) end

    local meBtn = Widgets.Button(f, ns.L.BTN_ME, 46, 24, "default", function()
        local me = ns.Util.GetMyName()
        if me then nameBox:SetText(me) end
    end)
    meBtn:SetPoint("LEFT", nameBox, "RIGHT", 6, 0)

    -- Selector rápido de miembros de hermandad si hay roster cargado
    local guildOpts = {}
    local gCache = ns.Security.GetGuildRosterCache and ns.Security.GetGuildRosterCache() or {}
    for gName in pairs(gCache) do
        guildOpts[#guildOpts + 1] = { value = gName, label = gName }
    end
    table.sort(guildOpts, function(a, b) return a.label < b.label end)
    if #guildOpts > 0 then
        table.insert(guildOpts, 1, { value = "", label = ns.L.OPT_PICK_GUILD })
        local gDrop = Widgets.Dropdown(f, 240, guildOpts, "", function(val)
            if val and val ~= "" then nameBox:SetText(val) end
        end)
        gDrop:SetPoint("TOPLEFT", 16, -90)
    end

    local mode = "DELTA"
    local modeDeltaBtn, modeSetBtn
    local previewLbl = Widgets.Label(f, "", 12, C.parchment, "LEFT")

    local amtBox = Widgets.EditBox(f, 110, 24, true, ns.L.PH_DELTA_EX)
    local function refreshPreview()
        local who = ns.Util.NormalizeName(nameBox:GetText())
        local cur = who and ns.DKP.GetBalance(who) or 0
        local val = tonumber(amtBox:GetText())
        if not who then
            previewLbl:SetText(ns.L.PREVIEW_ENTER_PLAYER)
            return
        end
        if val then
            local newVal = (mode == "SET") and ns.Util.Round(val, "ROUND") or (cur + ns.Util.Round(val, "ROUND"))
            local diff = newVal - cur
            local sign = diff > 0 and "+" or ""
            previewLbl:SetText(string.format(ns.L.PREVIEW_CHANGE_FMT,
                Theme.HEX.GOLD, cur, newVal >= 0 and Theme.HEX.GREEN or Theme.HEX.RED, newVal, sign, diff))
        else
            previewLbl:SetText(string.format(ns.L.PREVIEW_CUR_FMT, who, Theme.HEX.GOLD, cur))
        end
    end

    modeDeltaBtn = Widgets.Button(f, ns.L.BTN_MODE_DELTA, 150, 22, "gold", function()
        mode = "DELTA"
        modeDeltaBtn:SetVariant("gold")
        modeSetBtn:SetVariant("default")
        refreshPreview()
    end)
    modeDeltaBtn:SetPoint("TOPLEFT", 16, (#guildOpts > 0) and -122 or -94)

    modeSetBtn = Widgets.Button(f, ns.L.BTN_MODE_SET, 155, 22, "default", function()
        mode = "SET"
        modeDeltaBtn:SetVariant("default")
        modeSetBtn:SetVariant("gold")
        refreshPreview()
    end)
    modeSetBtn:SetPoint("LEFT", modeDeltaBtn, "RIGHT", 8, 0)

    local yAmt = (#guildOpts > 0) and -154 or -126
    amtBox:SetPoint("TOPLEFT", 16, yAmt)
    amtBox.onTextChanged = refreshPreview
    nameBox.onTextChanged = refreshPreview

    local qBtns = {
        { lbl = "-10", val = "-10", var = "danger",  w = 42 },
        { lbl = "+5",  val = "5",   var = "primary", w = 40 },
        { lbl = "+10", val = "10",  var = "primary", w = 44 },
        { lbl = "+25", val = "25",  var = "primary", w = 44 },
        { lbl = "+50", val = "50",  var = "primary", w = 44 },
    }
    local prevBtn = amtBox
    for _, qb in ipairs(qBtns) do
        local b = Widgets.Button(f, qb.lbl, qb.w, 24, qb.var, function()
            amtBox:SetText(qb.val)
            refreshPreview()
        end)
        b:SetPoint("LEFT", prevBtn, "RIGHT", 5, 0)
        prevBtn = b
    end

    previewLbl:SetPoint("TOPLEFT", 16, yAmt - 30)
    previewLbl:SetPoint("RIGHT", -16, 0)
    previewLbl:SetWordWrap(false)

    local lblReason = Widgets.Label(f, ns.L.LBL_REASON_AUDIT, 12, C.muted, "LEFT")
    lblReason:SetPoint("TOPLEFT", 16, yAmt - 54)

    local reasonBox = Widgets.EditBox(f, 418, 24, false, ns.L.PH_REASON_EX)
    reasonBox:SetPoint("TOPLEFT", 16, yAmt - 74)

    local cancelBtn = Widgets.Button(f, ns.L.CANCEL, 96, 26, "default", closeModal)
    cancelBtn:SetPoint("BOTTOMRIGHT", -16, 14)

    local errLbl = Widgets.Label(f, "", 11, C.red, "LEFT")
    errLbl:SetPoint("BOTTOMLEFT", 16, 48)
    errLbl:SetPoint("RIGHT", -16, 0)
    errLbl:SetWordWrap(false)

    local applyBtn = Widgets.Button(f, ns.L.BTN_APPLY_DKP, 130, 26, "gold", function()
        local who = nameBox:GetText()
        local amt = amtBox:GetNumber()
        local reason = reasonBox:GetText()
        local normWho = ns.Util.NormalizeName(who)
        local gEntry = normWho and gCache[normWho]
        local targetClass = gEntry and gEntry.classFile or nil

        local ok, res
        if mode == "SET" then
            ok, res = ns.DKP.SetPlayerBalance(who, amt, reason, targetClass)
        else
            ok, res = ns.DKP.AdjustPlayer(who, amt, reason, targetClass)
        end
        if not ok then
            errLbl:SetText(tostring(res))
            return
        end
        closeModal()
        if onDone then onDone() end
    end)
    applyBtn:SetPoint("RIGHT", cancelBtn, "LEFT", -8, 0)

    refreshPreview()
end

--- Diálogo especializado para Oficiales del Guild: Añadir jugador manual (con o sin guild) a la lista DKP.
function Dialogs.AddPlayer(onDone)
    local okAuth, errMsg = ns.Security.IsGuildOfficer()
    if not okAuth then
        ns.Util.Print("|cffff5555" .. tostring(errMsg) .. "|r")
        return
    end

    local f = createBaseModal(ns.L.DLG_ADD_PLAYER_TITLE, 450, 318)

    local lblPlayer = Widgets.Label(f, ns.L.LBL_PLAYER_FULL, 12, C.muted, "LEFT")
    lblPlayer:SetPoint("TOPLEFT", 16, -42)

    local nameBox = Widgets.EditBox(f, 366, 24, false, ns.L.PH_PLAYER_EX)
    nameBox:SetPoint("TOPLEFT", 16, -60)

    local meBtn = Widgets.Button(f, ns.L.BTN_ME, 46, 24, "default", function()
        local me = ns.Util.GetMyName()
        if me then nameBox:SetText(me) end
    end)
    meBtn:SetPoint("LEFT", nameBox, "RIGHT", 6, 0)

    local playersDB = ns.Database.GetPlayers()
    local gCache = ns.Security.GetGuildRosterCache and ns.Security.GetGuildRosterCache() or {}
    local guildOpts = {}
    for gName, info in pairs(gCache) do
        if not playersDB[gName] then
            guildOpts[#guildOpts + 1] = {
                value = gName,
                label = ns.Util.ColorByClass(gName, info.classFile),
            }
        end
    end
    table.sort(guildOpts, function(a, b) return a.value:lower() < b.value:lower() end)
    if #guildOpts > 0 then
        table.insert(guildOpts, 1, { value = "", label = ns.L.OPT_PICK_GUILD })
    else
        guildOpts[1] = { value = "", label = ns.L.OPT_ALL_GUILD_IN_LIST }
    end

    local raidMembers = (ns.Attendance and ns.Attendance.ScanRaidRoster and ns.Attendance.ScanRaidRoster()) or {}
    local groupMap = {}
    local groupOpts = {}
    for _, m in ipairs(raidMembers) do
        if m.name and not playersDB[m.name] then
            groupMap[m.name] = m.class or "UNKNOWN"
            groupOpts[#groupOpts + 1] = {
                value = m.name,
                label = ns.Util.ColorByClass(m.name, m.class),
            }
        end
    end
    table.sort(groupOpts, function(a, b) return a.value:lower() < b.value:lower() end)
    if #groupOpts > 0 then
        table.insert(groupOpts, 1, { value = "", label = ns.L.OPT_PICK_GROUP })
    else
        groupOpts[1] = { value = "", label = ns.L.OPT_NO_GROUP_CANDIDATES }
    end

    local classOpts = {}
    for _, cls in ipairs(ns.CLASS_LIST) do
        classOpts[#classOpts + 1] = {
            value = cls,
            label = ns.Util.ColorByClass(ns.Util.ClassDisplayName(cls), cls),
        }
    end
    classOpts[#classOpts + 1] = { value = "UNKNOWN", label = ns.L.CLASS_UNKNOWN }

    local lblClass = Widgets.Label(f, ns.L.LBL_PLAYER_CLASS, 12, C.muted, "LEFT")
    lblClass:SetPoint("TOPLEFT", 16, -124)

    local lblDKP = Widgets.Label(f, ns.L.LBL_INITIAL_DKP, 12, C.muted, "LEFT")
    lblDKP:SetPoint("TOPLEFT", 230, -124)

    local dkpBox = Widgets.EditBox(f, 204, 24, true, "0")
    dkpBox:SetPoint("TOPLEFT", 230, -142)
    dkpBox:SetText("0")

    local statusLbl = Widgets.Label(f, "", 11, C.parchment, "LEFT")
    statusLbl:SetPoint("TOPLEFT", 16, -226)
    statusLbl:SetPoint("RIGHT", -16, 0)
    statusLbl:SetWordWrap(false)

    local addBtn, classDrop
    local function refreshAddPreview(autoClass)
        local raw = nameBox:GetText()
        local norm = ns.Util.NormalizeName(raw)
        if not norm then
            statusLbl:SetText(ns.L.PREVIEW_ENTER_PLAYER)
            if addBtn then addBtn:SetDisabledState(true) end
            return
        end

        if autoClass and classDrop then
            local foundCls = (gCache[norm] and gCache[norm].classFile) or groupMap[norm]
            if foundCls and foundCls ~= "UNKNOWN" then
                classDrop:SetValue(foundCls)
            end
        end

        local existing = playersDB[norm]
        if existing then
            statusLbl:SetText(string.format(ns.L.PREVIEW_ALREADY_IN_ROSTER, existing.dkp or 0))
            if addBtn then addBtn:SetDisabledState(true) end
            return
        end

        local amt = 0
        local amtTxt = dkpBox:GetText() or ""
        if amtTxt:match("%S") then
            local parsed = tonumber(amtTxt)
            if not parsed then
                statusLbl:SetText(ns.L.ERR_INVALID_NUMBER)
                if addBtn then addBtn:SetDisabledState(true) end
                return
            end
            amt = ns.Util.Round(parsed, "ROUND")
        end

        local clsVal = (classDrop and classDrop:GetValue()) or "UNKNOWN"
        local c = ns.Util.GetClassColor(clsVal)
        statusLbl:SetText(string.format(
            ns.L.PREVIEW_NEW_PLAYER_FMT,
            c.hex, norm, ns.Util.ClassDisplayName(clsVal),
            amt >= 0 and Theme.HEX.GREEN or Theme.HEX.RED, amt
        ))
        if addBtn then addBtn:SetDisabledState(false) end
    end

    local gDrop = Widgets.Dropdown(f, 204, guildOpts, "", function(val)
        if val and val ~= "" then
            nameBox:SetText(val)
        end
    end)
    gDrop:SetPoint("TOPLEFT", 16, -92)

    local rDrop = Widgets.Dropdown(f, 204, groupOpts, "", function(val)
        if val and val ~= "" then
            nameBox:SetText(val)
        end
    end)
    rDrop:SetPoint("TOPLEFT", 230, -92)

    classDrop = Widgets.Dropdown(f, 204, classOpts, "UNKNOWN", function()
        refreshAddPreview(false)
    end)
    classDrop:SetPoint("TOPLEFT", 16, -142)

    nameBox.onTextChanged = function() refreshAddPreview(true) end
    dkpBox.onTextChanged = function() refreshAddPreview(false) end

    local lblReason = Widgets.Label(f, ns.L.LBL_REASON_AUDIT, 12, C.muted, "LEFT")
    lblReason:SetPoint("TOPLEFT", 16, -174)

    local reasonBox = Widgets.EditBox(f, 418, 24, false, ns.L.PH_ADD_PLAYER_REASON)
    reasonBox:SetPoint("TOPLEFT", 16, -192)

    local cancelBtn = Widgets.Button(f, ns.L.CANCEL, 96, 26, "default", closeModal)
    cancelBtn:SetPoint("BOTTOMRIGHT", -16, 14)

    addBtn = Widgets.Button(f, ns.L.BTN_CONFIRM_ADD_PLAYER, 168, 26, "gold", function()
        local who = nameBox:GetText()
        local initTxt = dkpBox:GetText()
        local cls = classDrop:GetValue() or "UNKNOWN"
        local reason = reasonBox:GetText()
        local ok, res = ns.DKP.AddPlayerManual(who, initTxt, cls, reason)
        if not ok then
            statusLbl:SetText("|cffff5555" .. tostring(res) .. "|r")
            return
        end
        local norm = ns.Util.NormalizeName(who) or who
        local amt = (res and res.amount) or 0
        ns.Util.Print(string.format(ns.L.MSG_PLAYER_ADDED_FMT, norm, amt))
        closeModal()
        if onDone then onDone() end
    end)
    addBtn:SetPoint("RIGHT", cancelBtn, "LEFT", -8, 0)

    refreshAddPreview(true)
end

--- Diálogo especializado de Vista Previa y Confirmación de Decay Semanal.
function Dialogs.DecayPreview(onDone)
    local preview = ns.DKP.PreviewDecay()
    local inCooldown, daysLeft = ns.DKP.IsDecayInCooldown()
    local cfg = ns.Database.GetConfig()

    local f = createBaseModal(string.format(ns.L.DLG_DECAY_TITLE, preview.percent), 500, 400)

    local summary = Widgets.Label(f, string.format(
        ns.L.DLG_DECAY_RULE,
        Theme.HEX.AMBER, preview.percent, cfg.decayFloor or 0, cfg.decayRoundMode or "FLOOR"
    ), 12, C.parchment, "LEFT")
    summary:SetPoint("TOPLEFT", 16, -42)
    summary:SetPoint("RIGHT", -16, 0)
    summary:SetWordWrap(false)

    local impact = Widgets.Label(f, string.format(
        ns.L.DLG_DECAY_IMPACT,
        Theme.HEX.CYAN, preview.affectedCount, Theme.HEX.RED, preview.totalReduced
    ), 12, C.parchment, "LEFT")
    impact:SetPoint("TOPLEFT", 16, -62)
    impact:SetPoint("RIGHT", -16, 0)
    impact:SetWordWrap(false)

    if inCooldown then
        local warn = Widgets.Label(f, string.format(
            ns.L.DLG_DECAY_WARN,
            ns.Util.RelativeTime(ns.Database.Get().lastDecayAt), daysLeft
        ), 11, C.amber, "LEFT")
        warn:SetPoint("TOPLEFT", 16, -82)
        warn:SetPoint("RIGHT", -16, 0)
        warn:SetWordWrap(false)
    end

    local list = Widgets.VirtualList(f, 22,
        function(parent)
            local r = CreateFrame("Frame", nil, parent, "BackdropTemplate")
            Theme.ApplyBackdrop(r, C.row, { 0, 0, 0, 0 }, 0)
            r.name = Widgets.Label(r, "", 11, C.parchment, "LEFT")
            r.name:SetPoint("LEFT", 8, 0)
            r.before = Widgets.Label(r, "", 11, C.muted, "RIGHT")
            r.before:SetPoint("RIGHT", -130, 0)
            r.diff = Widgets.Label(r, "", 11, C.red, "RIGHT")
            r.diff:SetPoint("RIGHT", -68, 0)
            r.after = Widgets.Label(r, "", 11, C.green, "RIGHT")
            r.after:SetPoint("RIGHT", -8, 0)
            return r
        end,
        function(r, item, idx)
            r:SetBackdropColor(unpack((idx % 2 == 0) and C.rowAlt or C.row))
            r.name:SetText(ns.Util.ColorByClass(item.name, item.class))
            r.before:SetText(item.before .. " DKP")
            r.diff:SetText(tostring(item.diff))
            r.after:SetText("-> " .. item.after)
        end
    )
    list:SetPoint("TOPLEFT", 16, inCooldown and -104 or -86)
    list:SetPoint("BOTTOMRIGHT", -16, 52)
    list:SetData(preview.rows, true)

    local cancelBtn = Widgets.Button(f, ns.L.CANCEL, 100, 26, "default", closeModal)
    cancelBtn:SetPoint("BOTTOMRIGHT", -16, 14)

    local applyBtn = Widgets.Button(f, inCooldown and ns.L.BTN_FORCE_DECAY or ns.L.BTN_APPLY_DECAY, 175, 26, "danger", function()
        local ok, res, appliedPrev = ns.DKP.ApplyDecay(true)
        if ok then
            local msg = string.format(ns.L.MSG_DECAY_APPLIED,
                appliedPrev.percent, ns.Util.GetMyName() or ns.L.OFFICER_GENERIC, appliedPrev.affectedCount, appliedPrev.totalReduced)
            ns.Comms.BroadcastRaidAlert(msg, { kind = "DKP_DOWN" })
            if cfg.announceInRaidChat then ns.Util.SafeRaidChat("[LegionDKP] " .. msg, true) end
            ns.Util.Print(msg)
            closeModal()
            if onDone then onDone() end
        else
            ns.Util.Print("|cffff5555" .. tostring(res) .. "|r")
        end
    end)
    applyBtn:SetPoint("RIGHT", cancelBtn, "LEFT", -8, 0)
    if preview.affectedCount == 0 then
        applyBtn:SetDisabledState(true)
    end
end

--- Ventana de texto multilínea para copiar exportaciones CSV/TSV/JSON/Backup.
function Dialogs.TextModal(title, subtitle, textContent)
    local f = createBaseModal(title, 560, 420)

    local sub = Widgets.Label(f, subtitle or ns.L.MODAL_DEFAULT_SUB, 11, C.muted, "LEFT")
    sub:SetPoint("TOPLEFT", 16, -42)
    sub:SetPoint("RIGHT", -16, 0)
    sub:SetWordWrap(false)

    local box = Widgets.Panel(f, { 0.03, 0.028, 0.045, 1 }, C.borderMuted)
    box:SetPoint("TOPLEFT", 16, -64)
    box:SetPoint("BOTTOMRIGHT", -16, 50)

    local sf = CreateFrame("ScrollFrame", "LegionDKPExportScroll", box, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 8, -8)
    sf:SetPoint("BOTTOMRIGHT", -26, 8)

    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetFont(Theme.FONT, 11, "")
    eb:SetWidth(490)
    eb:SetAutoFocus(true)
    eb:SetTextColor(C.parchment[1], C.parchment[2], C.parchment[3], 1)
    eb:SetText(textContent or "")
    eb:HighlightText()
    eb:SetScript("OnTextChanged", function()
        if sf.UpdateScrollChildRect then sf:UpdateScrollChildRect() end
    end)
    eb:SetScript("OnEscapePressed", closeModal)
    sf:SetScrollChild(eb)
    if sf.UpdateScrollChildRect then sf:UpdateScrollChildRect() end

    local selBtn = Widgets.Button(f, ns.L.SELECT_ALL, 120, 26, "primary", function()
        eb:SetFocus()
        eb:HighlightText()
    end)
    selBtn:SetPoint("BOTTOMLEFT", 16, 14)

    local closeBtn = Widgets.Button(f, ns.L.CLOSE, 90, 26, "default", closeModal)
    closeBtn:SetPoint("BOTTOMRIGHT", -16, 14)
end

--- Diálogo crítico de Reinicio de Fábrica que exige escribir exactamente "DELETEDKP".
function Dialogs.FactoryReset(onDone)
    local f = createBaseModal(ns.L.DLG_RESET_TITLE, 470, 265)

    local msg = Widgets.Label(f, ns.L.DLG_RESET_MSG, 12, C.parchment, "LEFT")
    msg:SetPoint("TOPLEFT", 16, -44)
    msg:SetPoint("TOPRIGHT", -16, -44)
    msg:SetWordWrap(true)
    msg:SetJustifyV("TOP")

    local inputBox = Widgets.EditBox(f, 438, 26, false, ns.L.PH_TYPE_DELETEDKP)
    inputBox:SetPoint("TOPLEFT", 16, -150)
    inputBox:SetPoint("TOPRIGHT", -16, -150)

    local errLbl = Widgets.Label(f, "", 11, C.red, "LEFT")
    errLbl:SetPoint("TOPLEFT", 16, -184)
    errLbl:SetPoint("RIGHT", -16, 0)
    errLbl:SetWordWrap(false)

    local cancelBtn = Widgets.Button(f, ns.L.CANCEL, 100, 26, "default", closeModal)
    cancelBtn:SetPoint("BOTTOMRIGHT", -16, 14)

    local confirmBtn = Widgets.Button(f, ns.L.BTN_ACCEPT_RESET, 155, 26, "danger", function()
        local typed = inputBox:GetText()
        if typed ~= "DELETEDKP" then
            errLbl:SetText(ns.L.ERR_WRONG_DELETEDKP)
            return
        end
        local ok, res = ns.DKP.FactoryReset(typed)
        if not ok then
            errLbl:SetText(tostring(res))
            return
        end
        ns.Util.Print(ns.L.MSG_FACTORY_RESET_DONE)
        closeModal()
        if onDone then onDone() end
    end)
    confirmBtn:SetPoint("RIGHT", cancelBtn, "LEFT", -8, 0)
end

--- Ficha de Perfil de Jugador: métricas, nota privada de oficial e historial personal.
function Dialogs.PlayerProfile(playerName, onDone)
    local norm = ns.Util.NormalizeName(playerName)
    if not norm then return end
    local p = ns.Database.GetPlayers()[norm]
    if not p then return end

    local f = createBaseModal(string.format(ns.L.DLG_PROFILE_TITLE, ns.Util.ColorByClass(p.name, p.class)), 540, 460)

    local meta = Widgets.Label(f, string.format(
        ns.L.PROFILE_META_FMT,
        (p.dkp or 0) >= 0 and Theme.HEX.GREEN or Theme.HEX.RED, p.dkp or 0,
        p.lifetimeEarned or 0, p.lifetimeSpent or 0,
        (p.rankName ~= "" and p.rankName or "-"),
        ns.Util.RelativeTime(p.lastSeen)
    ), 12, C.parchment, "LEFT")
    meta:SetPoint("TOPLEFT", 16, -42)
    meta:SetPoint("RIGHT", -16, 0)
    meta:SetWordWrap(true)

    local noteHdr = Widgets.Label(f, ns.L.LBL_OFFICER_NOTE, 11, C.gold, "LEFT")
    noteHdr:SetPoint("TOPLEFT", 16, -80)

    local isOff = ns.Security.IsOfficer()
    if isOff then
        local saveNoteBtn = Widgets.Button(f, ns.L.BTN_SAVE_NOTE, 112, 24, "primary")
        saveNoteBtn:SetPoint("TOPRIGHT", -16, -98)

        local noteBox = Widgets.EditBox(f, 380, 24, false, ns.L.PH_OFFICER_NOTE)
        noteBox:SetPoint("TOPLEFT", 16, -98)
        noteBox:SetPoint("RIGHT", saveNoteBtn, "LEFT", -8, 0)
        noteBox:SetText(p.notes or "")

        saveNoteBtn:SetScript("OnClick", function()
            local txt = noteBox:GetText() or ""
            local ok = ns.Database.SetPlayerNote(norm, txt)
            if ok then
                if ns.Comms and ns.Comms.BroadcastPlayerNote then
                    ns.Comms.BroadcastPlayerNote(norm, txt)
                end
                ns.Util.Print(string.format(ns.L.MSG_NOTE_SAVED, norm))
                if onDone then onDone() end
            end
        end)
    else
        local noteVal = Widgets.Label(f, (p.notes and p.notes ~= "") and p.notes or "-", 11, C.muted, "LEFT")
        noteVal:SetPoint("TOPLEFT", 16, -98)
        noteVal:SetPoint("RIGHT", -16, 0)
        noteVal:SetWordWrap(false)
    end

    local histHdr = Widgets.Label(f, ns.L.LBL_PLAYER_HISTORY, 11, C.gold, "LEFT")
    histHdr:SetPoint("TOPLEFT", 16, -132)

    local personalRows = {}
    for _, tx in ipairs(ns.Database.GetLedger()) do
        if (tx.deltas and tx.deltas[norm] ~= nil)
            or (tx.kind == ns.TX_KINDS.LOOT and tx.meta and tx.meta.winner and ns.Util.SamePlayer(tx.meta.winner, norm)) then
            personalRows[#personalRows + 1] = {
                tx = tx,
                delta = tonumber(tx.deltas and tx.deltas[norm]) or 0,
            }
        end
    end

    local histList = Widgets.VirtualList(f, 24,
        function(parent)
            local r = CreateFrame("Frame", nil, parent, "BackdropTemplate")
            Theme.ApplyBackdrop(r, C.row, { 0, 0, 0, 0 }, 0)
            r.date = Widgets.Label(r, "", 10, C.muted, "LEFT")
            r.date:SetPoint("LEFT", 6, 0)
            r.date:SetWidth(80)

            r.reason = Widgets.Label(r, "", 11, C.parchment, "LEFT")
            r.reason:SetPoint("LEFT", 90, 0)
            r.reason:SetPoint("RIGHT", -128, 0)
            r.reason:SetWordWrap(false)

            r.delta = Widgets.Label(r, "", 11, C.parchment, "RIGHT")
            r.delta:SetPoint("RIGHT", -8, 0)
            r.delta:SetWidth(114)
            r.delta:SetWordWrap(false)

            r:EnableMouse(true)
            r:SetScript("OnEnter", function(self)
                if self.txData and self.txData.itemLink and GameTooltip then
                    GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
                    pcall(GameTooltip.SetHyperlink, GameTooltip, self.txData.itemLink)
                    if self.txData.kind == ns.TX_KINDS.LOOT then
                        local spec = ns.Util.GetLedgerSpecType and ns.Util.GetLedgerSpecType(self.txData)
                        if spec then
                            local specName = (spec == ns.SPEC_TYPES.OS and ns.L.SPEC_OS)
                                or (spec == ns.SPEC_TYPES.FREE and ns.L.SPEC_FREE)
                                or ns.L.SPEC_MS
                            GameTooltip:AddLine(" ")
                            GameTooltip:AddDoubleLine(ns.L.TIP_LOOT_SPEC, specName, 0.75, 0.72, 0.82, 1.0, 0.88, 0.16)
                        end
                        if self.txData.meta and self.txData.meta.outcome then
                            local _, rawOut = ns.Util.GetLedgerOutcomeText(self.txData.meta.outcome, self.txData.reverted)
                            GameTooltip:AddDoubleLine(ns.L.TIP_LOOT_OUTCOME, rawOut, 0.75, 0.72, 0.82, 0.62, 0.42, 1.0)
                        end
                    end
                    GameTooltip:Show()
                end
            end)
            r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
            return r
        end,
        function(r, row, idx)
            r:SetBackdropColor(unpack((idx % 2 == 0) and C.rowAlt or C.row))
            local tx = row.tx
            r.txData = tx
            r.date:SetText(date("%d/%m %H:%M", tx.ts or 0))
            local desc = tx.itemLink or tx.reason or (ns.L["TX_" .. (tx.kind or "ADJUST")] or ns.L.TX_MOVEMENT)
            if tx.reverted then desc = "|cff777777" .. ns.L.REV_PREFIX .. desc .. "|r" end
            r.reason:SetText(desc)
            r.delta:SetTextColor(1, 1, 1, 1)
            r.delta:SetText(ns.Util.FormatLedgerAmount(tx, row.delta))
        end
    )
    histList:SetPoint("TOPLEFT", 16, -150)
    histList:SetPoint("BOTTOMRIGHT", -16, 48)
    histList:SetData(personalRows, true)

    if #personalRows == 0 then
        local empty = Widgets.Label(histList, ns.L.PROFILE_NO_HISTORY, 11, C.muted, "CENTER")
        empty:SetPoint("CENTER")
    end

    if isOff then
        local adjBtn = Widgets.Button(f, ns.L.BTN_ADJUST, 100, 26, "gold", function()
            Dialogs.AdjustDKP(norm, onDone)
        end)
        adjBtn:SetPoint("BOTTOMLEFT", 16, 12)

        local benchBtn = Widgets.Button(f, ns.L.BTN_BENCH, 80, 26, "primary", function()
            ns.Attendance.AddBench(norm)
            if onDone then onDone() end
        end)
        benchBtn:SetPoint("LEFT", adjBtn, "RIGHT", 8, 0)

        if ns.Security.IsGuildOfficer() then
            local delBtn = Widgets.Button(f, ns.L.BTN_DELETE, 88, 26, "danger", function()
                Dialogs.Confirm(
                    ns.L.CONFIRM_REMOVE_TITLE,
                    string.format(ns.L.CONFIRM_REMOVE_MSG, norm, p.dkp or 0),
                    ns.L.BTN_DELETE,
                    true,
                    function()
                        local okR, errR = ns.DKP.RemovePlayer(norm)
                        if okR then
                            ns.Util.Print(string.format(ns.L.MSG_PLAYER_REMOVED, norm))
                            if onDone then onDone() end
                        else
                            ns.Util.Print("|cffff5555" .. tostring(errR) .. "|r")
                        end
                    end
                )
            end)
            delBtn:SetPoint("LEFT", benchBtn, "RIGHT", 8, 0)
        end
    end

    local closeBtn = Widgets.Button(f, ns.L.CLOSE, 96, 26, "default", closeModal)
    closeBtn:SetPoint("BOTTOMRIGHT", -16, 12)
end

--- Gestor visual de backups diarios guardados y puente de archivos de carpeta (ImportarBackup.lua).
function Dialogs.BackupManager(onLoadIntoImport)
    local f = createBaseModal(ns.L.DLG_BACKUPS_TITLE, 660, 485)

    local infoLbl = Widgets.Label(f, ns.L.DLG_BACKUPS_INFO, 11, C.muted, "LEFT")
    infoLbl:SetPoint("TOPLEFT", 16, -40)
    infoLbl:SetPoint("TOPRIGHT", -16, -40)
    infoLbl:SetWordWrap(true)
    infoLbl:SetJustifyV("TOP")

    local fileCard = Widgets.Panel(f, C.card, C.borderMuted)
    fileCard:SetPoint("TOPLEFT", 16, -86)
    fileCard:SetPoint("TOPRIGHT", -16, -86)
    fileCard:SetHeight(52)

    local fileHdr = Widgets.Label(fileCard, ns.L.LBL_FILE_BRIDGE_HDR, 11, C.gold, "LEFT")
    fileHdr:SetPoint("TOPLEFT", 10, -7)
    fileHdr:SetPoint("RIGHT", -130, 0)
    fileHdr:SetWordWrap(false)

    local fileImp = ns.ExportImport.GetFileImport()
    local loadFileBtn = Widgets.Button(fileCard, ns.L.BTN_LOAD_FILE_IMP, 118, 24, "gold", function()
        local imp = ns.ExportImport.GetFileImport()
        if imp and imp.content then
            closeModal()
            if onLoadIntoImport then
                onLoadIntoImport(imp.content, imp.fileName or "ImportarBackup.lua")
            end
        end
    end)
    loadFileBtn:SetPoint("RIGHT", -10, 0)
    loadFileBtn:SetShown(fileImp ~= nil)

    local fileMsgText = fileImp
        and string.format(ns.L.IMP_FILE_READY_FMT, tostring(fileImp.fileName or "ImportarBackup.lua"), tostring(fileImp.importedAt or ""))
        or ns.L.IMP_FILE_NONE_HINT
    local fileMsg = Widgets.Label(fileCard, fileMsgText, 11, fileImp and C.parchment or C.muted, "LEFT")
    fileMsg:SetPoint("TOPLEFT", 10, -25)
    fileMsg:SetPoint("RIGHT", fileImp and loadFileBtn or fileCard, fileImp and "LEFT" or "RIGHT", -10, 0)
    fileMsg:SetWordWrap(false)

    local listHdr = Widgets.Label(f, ns.L.LBL_SAVED_BACKUPS_HDR, 11, C.gold, "LEFT")
    listHdr:SetPoint("TOPLEFT", 16, -148)
    listHdr:SetPoint("RIGHT", -16, 0)

    local emptyLbl = Widgets.Label(f, ns.L.NO_SAVED_BACKUPS, 11, C.muted, "CENTER")
    emptyLbl:SetPoint("CENTER", 0, -40)

    local bkpList
    local function refreshList()
        local list = ns.Database.GetSavedBackups()
        bkpList:SetData(list, true)
        emptyLbl:SetShown(#list == 0)
    end

    bkpList = Widgets.VirtualList(f, 28,
        function(parent)
            local r = CreateFrame("Frame", nil, parent, "BackdropTemplate")
            Theme.ApplyBackdrop(r, C.row, { 0, 0, 0, 0 }, 0)

            r.dateLbl = Widgets.Label(r, "", 11, C.parchment, "LEFT")
            r.dateLbl:SetPoint("LEFT", 8, 0)
            r.dateLbl:SetWidth(128)
            r.dateLbl:SetWordWrap(false)

            r.revLbl = Widgets.Label(r, "", 11, C.cyan, "LEFT")
            r.revLbl:SetPoint("LEFT", 140, 0)
            r.revLbl:SetWidth(58)

            r.cntLbl = Widgets.Label(r, "", 11, C.muted, "LEFT")
            r.cntLbl:SetPoint("LEFT", 202, 0)
            r.cntLbl:SetWidth(122)
            r.cntLbl:SetWordWrap(false)

            r.delBtn = Widgets.Button(r, "X", 24, 22, "danger", function(self)
                if self.backupId then
                    ns.Database.DeleteBackupEntry(self.backupId)
                    ns.Database.Notify("BACKUPS_UPDATED")
                    refreshList()
                end
            end)
            r.delBtn:SetPoint("RIGHT", -6, 0)

            r.jsonBtn = Widgets.Button(r, ns.L.BTN_VIEW_JSON, 54, 22, "primary", function(self)
                if self.jsonText and self.jsonText ~= "" then
                    Dialogs.TextModal(ns.L.MODAL_JSON_TITLE, ns.L.MODAL_JSON_SUB, self.jsonText)
                end
            end)
            r.jsonBtn:SetPoint("RIGHT", r.delBtn, "LEFT", -4, 0)

            r.restoreBtn = Widgets.Button(r, ns.L.BTN_LOAD_RESTORE, 78, 22, "gold", function(self)
                if self.backupPayload then
                    local label = self.dateStr or ("Rev #" .. tostring(self.rev or 0))
                    closeModal()
                    if onLoadIntoImport then
                        onLoadIntoImport(self.backupPayload, label)
                    end
                end
            end)
            r.restoreBtn:SetPoint("RIGHT", r.jsonBtn, "LEFT", -4, 0)

            r.actorLbl = Widgets.Label(r, "", 11, C.muted, "LEFT")
            r.actorLbl:SetPoint("LEFT", 328, 0)
            r.actorLbl:SetPoint("RIGHT", r.restoreBtn, "LEFT", -8, 0)
            r.actorLbl:SetWordWrap(false)

            return r
        end,
        function(r, item, idx)
            r:SetBackdropColor(unpack((idx % 2 == 0) and C.rowAlt or C.row))
            r.dateLbl:SetText(item.dateStr or "?")
            r.revLbl:SetText("Rev #" .. tostring(item.revision or 0))
            r.cntLbl:SetText(string.format(ns.L.BKP_ROW_COUNTS_FMT, item.playerCount or 0, item.ledgerCount or 0))
            r.actorLbl:SetText(item.createdBy or "?")
            r.delBtn.backupId = item.id
            r.jsonBtn.jsonText = item.json
            r.restoreBtn.backupPayload = item.backupText or item.json
            r.restoreBtn.dateStr = item.dateStr
            r.restoreBtn.rev = item.revision
        end
    )
    bkpList:SetPoint("TOPLEFT", 16, -166)
    bkpList:SetPoint("BOTTOMRIGHT", -16, 48)
    refreshList()

    local saveNowBtn = Widgets.Button(f, ns.L.BTN_SAVE_BACKUP_NOW, 230, 26, "gold", function()
        local ok, entry = ns.ExportImport.SaveDailyBackup()
        if ok and entry then
            ns.Util.Print(string.format(ns.L.MSG_DAILY_BACKUP_SAVED, entry.revision or 0, entry.playerCount or 0, entry.ledgerCount or 0))
            refreshList()
        else
            ns.Util.Print("|cffff5555" .. tostring(entry or ns.L.ERR_BACKUP_OFFICER_ONLY) .. "|r")
        end
    end)
    saveNowBtn:SetPoint("BOTTOMLEFT", 16, 12)

    local closeBtn = Widgets.Button(f, ns.L.CLOSE, 96, 26, "default", closeModal)
    closeBtn:SetPoint("BOTTOMRIGHT", -16, 12)
end

--- Selector modal de Especialización (MS / OS / Roll Libre) antes de lanzar subasta rápida.
function Dialogs.PickAuctionSpec(itemInput, onSelect)
    local itemName, itemLink, _, _, _, _, _, _, _, icon = ns.Util.GetItemInfoSafe(itemInput)
    local itemID, _, _, _, instIcon = ns.Util.GetItemInfoInstantSafe(itemInput)
    local displayLink = itemLink or (type(itemInput) == "string" and itemInput) or (itemID and ("item:" .. itemID)) or ns.L.ITEM_GENERIC
    local cfg = ns.Database.GetConfig()
    local msMin = (ns.Auction and ns.Auction.GetSuggestedMinBid) and ns.Auction.GetSuggestedMinBid(displayLink, ns.SPEC_TYPES.MS) or (cfg.minBidMain or 10)
    local osMin = (ns.Auction and ns.Auction.GetSuggestedMinBid) and ns.Auction.GetSuggestedMinBid(displayLink, ns.SPEC_TYPES.OS) or (cfg.minBidOff or 5)
    local dur = cfg.auctionDuration or 30
    local modeLabel = (cfg.auctionMode == ns.AUCTION_MODES.OPEN) and ns.L.MODE_OPEN or ns.L.MODE_SEALED

    local f = createBaseModal(ns.L.DLG_PICK_SPEC_TITLE, 392, 248)

    local preview = Widgets.Panel(f, C.card, C.borderMuted)
    preview:SetPoint("TOPLEFT", 14, -40)
    preview:SetPoint("TOPRIGHT", -14, -40)
    preview:SetHeight(46)

    local iconBtn = CreateFrame("Button", nil, preview)
    iconBtn:SetSize(34, 34)
    iconBtn:SetPoint("LEFT", 6, 0)
    local iconTex = iconBtn:CreateTexture(nil, "ARTWORK")
    iconTex:SetAllPoints()
    iconTex:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    iconTex:SetTexture(icon or instIcon or "Interface\\Icons\\INV_Misc_QuestionMark")
    iconBtn:SetScript("OnEnter", function(self)
        if GameTooltip and (itemLink or itemID) then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, itemLink or ("item:" .. itemID))
            GameTooltip:Show()
        end
    end)
    iconBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

    local nameLbl = Widgets.Label(preview, itemLink or itemName or displayLink, 12, C.parchment, "LEFT")
    nameLbl:SetPoint("TOPLEFT", iconBtn, "TOPRIGHT", 8, -2)
    nameLbl:SetPoint("RIGHT", -8, 0)
    nameLbl:SetWordWrap(false)

    local metaLbl = Widgets.Label(preview, string.format(ns.L.LBL_PICK_SPEC_META_FMT, modeLabel, dur), 10, C.muted, "LEFT")
    metaLbl:SetPoint("BOTTOMLEFT", iconBtn, "BOTTOMRIGHT", 8, 2)
    metaLbl:SetPoint("RIGHT", -8, 0)
    metaLbl:SetWordWrap(false)

    local hintLbl = Widgets.Label(f, ns.L.LBL_PICK_SPEC_HINT, 11, C.parchment, "LEFT")
    hintLbl:SetPoint("TOPLEFT", 14, -96)
    hintLbl:SetPoint("TOPRIGHT", -14, -96)
    hintLbl:SetWordWrap(false)

    local function choose(specVal)
        closeModal()
        if onSelect then onSelect(specVal) end
    end

    local btnMS = Widgets.Button(f, string.format(ns.L.BTN_PICK_SPEC_FMT, ns.L.SPEC_MS, msMin), 364, 28, "gold", function()
        choose(ns.SPEC_TYPES.MS)
    end)
    btnMS:SetPoint("TOPLEFT", 14, -116)
    btnMS:SetPoint("TOPRIGHT", -14, -116)

    local btnOS = Widgets.Button(f, string.format(ns.L.BTN_PICK_SPEC_FMT, ns.L.SPEC_OS, osMin), 364, 28, "primary", function()
        choose(ns.SPEC_TYPES.OS)
    end)
    btnOS:SetPoint("TOPLEFT", 14, -150)
    btnOS:SetPoint("TOPRIGHT", -14, -150)

    local btnFree = Widgets.Button(f, ns.L.SPEC_FREE, 364, 28, "default", function()
        choose(ns.SPEC_TYPES.FREE)
    end)
    btnFree:SetPoint("TOPLEFT", 14, -184)
    btnFree:SetPoint("TOPRIGHT", -14, -184)

    local cancelBtn = Widgets.Button(f, ns.L.CANCEL, 96, 24, "default", closeModal)
    cancelBtn:SetPoint("BOTTOMRIGHT", -14, 10)
end
