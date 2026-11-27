-- Ventana de Preferencias Personales (con selector de idioma) y Reglas de Hermandad (Oficiales del Guild).
local ADDON, ns = ...

local Theme = ns.GUI.Theme
local Widgets = ns.GUI.Widgets
local C = Theme.C
local Util = ns.Util
local Database = ns.Database

local SettingsFrame = {}
ns.GUI.SettingsFrame = SettingsFrame

local personalFrame = nil
local officerFrame = nil
local activeOfficerTab = "DECAY"
local officerTabButtons = {}
local officerTabPanels = {}
local controls = {}
local labelsMap = {}

local function addField(parent, y, labelKey, widget)
    local lbl = Widgets.Label(parent, ns.L[labelKey], 12, C.parchment, "LEFT")
    lbl:SetPoint("TOPLEFT", 16, y)
    widget:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -16, y + 4)
    lbl:SetPoint("RIGHT", widget, "LEFT", -8, 0)
    lbl:SetWordWrap(false)
    labelsMap[#labelsMap + 1] = { fs = lbl, key = labelKey }
    return y - 27
end

local function langOptions()
    return {
        { value = "auto", label = ns.L.OPT_LANG_AUTO },
        { value = "enUS", label = "English" },
        { value = "esES", label = "Español" },
    }
end

local function scaleOptions()
    return {
        { value = 85,  label = "85%" },
        { value = 95,  label = "95%" },
        { value = 100, label = "100%" },
        { value = 110, label = "110%" },
        { value = 120, label = "120%" },
    }
end

local function popupOptions()
    return {
        { value = "ALWAYS",     label = ns.L.OPT_POPUP_ALWAYS },
        { value = "EQUIPPABLE", label = ns.L.OPT_POPUP_EQUIP },
        { value = "MINIMIZED",  label = ns.L.OPT_POPUP_MIN },
    }
end

local function roundOptions()
    return {
        { value = "FLOOR", label = ns.L.OPT_ROUND_FLOOR },
        { value = "ROUND", label = ns.L.OPT_ROUND_STD },
        { value = "CEIL",  label = ns.L.OPT_ROUND_CEIL },
    }
end

local function aucModeOptions()
    return {
        { value = "OPEN",   label = ns.L.MODE_OPEN },
        { value = "SEALED", label = ns.L.MODE_SEALED },
    }
end

local function quickAuctionKeyOptions()
    return {
        { value = "SHIFT_ALT_LEFT",  label = ns.L.KEY_SHIFT_ALT_LEFT },
        { value = "CTRL_ALT_LEFT",   label = ns.L.KEY_CTRL_ALT_LEFT },
        { value = "CTRL_SHIFT_LEFT", label = ns.L.KEY_CTRL_SHIFT_LEFT },
        { value = "ALT_LEFT",        label = ns.L.KEY_ALT_LEFT },
        { value = "ALT_RIGHT",       label = ns.L.KEY_ALT_RIGHT },
        { value = "SHIFT_RIGHT",     label = ns.L.KEY_SHIFT_RIGHT },
        { value = "NONE",            label = ns.L.KEY_NONE },
    }
end

local function tieOptions()
    return {
        { value = "ROLL",       label = ns.L.OPT_TIE_ROLL },
        { value = "HIGHER_DKP", label = ns.L.OPT_TIE_DKP },
        { value = "EARLIEST",   label = ns.L.OPT_TIE_EARLY },
    }
end

local function lootQualOptions()
    return {
        { value = 3, label = ns.L.OPT_QUAL_RARE },
        { value = 4, label = ns.L.OPT_QUAL_EPIC },
    }
end

local function addSlotField(parent, y, isRight, labelKey, ctrlKey)
    local lbl = Widgets.Label(parent, ns.L[labelKey], 11, C.parchment, "LEFT")
    local box = Widgets.EditBox(parent, 64, 22, true, "10")
    if not isRight then
        lbl:SetPoint("TOPLEFT", 16, y)
        box:SetPoint("TOPRIGHT", parent, "TOP", -14, y + 4)
    else
        lbl:SetPoint("TOPLEFT", parent, "TOP", 14, y)
        box:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -16, y + 4)
    end
    lbl:SetPoint("RIGHT", box, "LEFT", -6, 0)
    lbl:SetWordWrap(false)
    labelsMap[#labelsMap + 1] = { fs = lbl, key = labelKey }
    controls[ctrlKey] = box
end

local function buildAdvancedTab(panel)
    local y = -14
    controls.wipeCooldownMin = Widgets.EditBox(panel, 90, 22, true, "15")
    y = addField(panel, y, "CFG_WIPE_CD", controls.wipeCooldownMin)

    controls.lootQualityMin = Widgets.Dropdown(panel, 160, lootQualOptions(), 4)
    y = addField(panel, y, "CFG_LOOT_MIN_QUAL", controls.lootQualityMin)

    controls.minAllowedDKP = Widgets.EditBox(panel, 90, 22, true, "0")
    y = addField(panel, y, "CFG_MIN_ALLOWED_DKP", controls.minAllowedDKP)

    controls.maxBidCap = Widgets.EditBox(panel, 90, 22, true, "0")
    y = addField(panel, y, "CFG_MAX_BID_CAP", controls.maxBidCap)

    controls.allowMasterLooter = Widgets.CheckBox(panel, ns.L.CFG_ALLOW_ML, true)
    controls.allowMasterLooter:SetWidth(260)
    controls.allowMasterLooter:SetPoint("TOPLEFT", 16, y)
    controls.allowRaidAssist = Widgets.CheckBox(panel, ns.L.CFG_ALLOW_ASSIST, false)
    controls.allowRaidAssist:SetWidth(260)
    controls.allowRaidAssist:SetPoint("TOPLEFT", panel, "TOP", 14, y)
    y = y - 24

    controls.includeOfflineInGrace = Widgets.CheckBox(panel, ns.L.CFG_INCLUDE_DC, true)
    controls.includeOfflineInGrace:SetWidth(480)
    controls.includeOfflineInGrace:SetPoint("TOPLEFT", 16, y)
    y = y - 24

    controls.requireSameInstance = Widgets.CheckBox(panel, ns.L.CFG_SAME_ZONE, false)
    controls.requireSameInstance:SetWidth(480)
    controls.requireSameInstance:SetPoint("TOPLEFT", 16, y)
    y = y - 24

    controls.decayNegative = Widgets.CheckBox(panel, ns.L.CFG_DECAY_NEG, false)
    controls.decayNegative:SetWidth(350)
    controls.decayNegative:SetPoint("TOPLEFT", 16, y)
    y = y - 24

    controls.autoOpenAuctionMgr = Widgets.CheckBox(panel, ns.L.CFG_AUTO_OPEN_AUC_MGR, false)
    controls.autoOpenAuctionMgr:SetWidth(540)
    controls.autoOpenAuctionMgr:SetPoint("TOPLEFT", 16, y)
    y = y - 26

    local tLbl = Widgets.Label(panel, ns.L.CFG_TRUSTED_LIST, 11, C.parchment, "LEFT")
    tLbl:SetPoint("TOPLEFT", 16, y)
    labelsMap[#labelsMap + 1] = { fs = tLbl, key = "CFG_TRUSTED_LIST" }
    y = y - 18

    controls.trustedPlayers = Widgets.EditBox(panel, 540, 22, false, ns.L.PH_TRUSTED_LIST)
    controls.trustedPlayers:SetPoint("TOPLEFT", 16, y)
    controls.trustedPlayers:SetPoint("TOPRIGHT", -16, y)
    y = y - 32

    local sHdr = Widgets.Label(panel, ns.L.HDR_SLOT_PRICES, 11, C.gold, "LEFT")
    sHdr:SetPoint("TOPLEFT", 16, y)
    labelsMap[#labelsMap + 1] = { fs = sHdr, key = "HDR_SLOT_PRICES" }
    y = y - 22

    addSlotField(panel, y, false, "SLOT_2H",      "slot_2H");      addSlotField(panel, y, true, "SLOT_MH",     "slot_MH");     y = y - 27
    addSlotField(panel, y, false, "SLOT_1H",      "slot_1H");      addSlotField(panel, y, true, "SLOT_RANGED", "slot_RANGED"); y = y - 27
    addSlotField(panel, y, false, "SLOT_TRINKET", "slot_TRINKET"); addSlotField(panel, y, true, "SLOT_HEAD",   "slot_HEAD");   y = y - 27
    addSlotField(panel, y, false, "SLOT_CHEST",   "slot_CHEST");   addSlotField(panel, y, true, "SLOT_LEGS",   "slot_LEGS");   y = y - 27
    addSlotField(panel, y, false, "SLOT_SHOULDER","slot_SHOULDER");addSlotField(panel, y, true, "SLOT_OTHER",  "slot_OTHER")
end

local function buildPersonalTab(panel)
    local y = -16
    controls.language = Widgets.Dropdown(panel, 210, langOptions(), ns.Locale.GetPreference(), function(val)
        ns.Locale.SetLanguage(val)
    end)
    y = addField(panel, y, "OPT_LANGUAGE", controls.language)

    controls.uiScale = Widgets.Dropdown(panel, 210, scaleOptions(), 100, function(val)
        local sc = (tonumber(val) or 100) / 100
        Database.GetCharConfig().uiScale = sc
        Theme.ApplyUIScale(sc)
    end)
    y = addField(panel, y, "OPT_UI_SCALE", controls.uiScale)
    y = y - 4

    controls.soundEnabled = Widgets.CheckBox(panel, ns.L.OPT_SOUND, true)
    controls.soundEnabled:SetPoint("TOPLEFT", 16, y); y = y - 28

    controls.showChatEcho = Widgets.CheckBox(panel, ns.L.OPT_CHAT_ECHO, true)
    controls.showChatEcho:SetPoint("TOPLEFT", 16, y); y = y - 28

    controls.showTooltipsDKP = Widgets.CheckBox(panel, ns.L.OPT_TOOLTIP_DKP, true)
    controls.showTooltipsDKP:SetPoint("TOPLEFT", 16, y); y = y - 28

    controls.hideMinimap = Widgets.CheckBox(panel, ns.L.OPT_HIDE_MINIMAP, false)
    controls.hideMinimap:SetPoint("TOPLEFT", 16, y); y = y - 34

    controls.autoOpenBidPopup = Widgets.Dropdown(panel, 210, popupOptions(), "ALWAYS")
    y = addField(panel, y, "OPT_POPUP_MODE", controls.autoOpenBidPopup)

    controls.resetPosBtn = Widgets.Button(panel, ns.L.BTN_RESET_POS, 240, 26, "default", function()
        local charCfg = Database.GetCharConfig()
        charCfg.positions = {}
        Util.Print(ns.L.MSG_POS_RESET)
    end)
    controls.resetPosBtn:SetPoint("TOPLEFT", 16, y - 6)
end

local function buildDecayAttendanceTab(panel)
    local y = -14
    controls.startRaidBonus = Widgets.EditBox(panel, 90, 22, true, "10")
    y = addField(panel, y, "CFG_START_BONUS", controls.startRaidBonus)

    controls.onTimeBonus = Widgets.EditBox(panel, 90, 22, true, "5")
    y = addField(panel, y, "CFG_ONTIME_BONUS", controls.onTimeBonus)

    controls.bossKillBonus = Widgets.EditBox(panel, 90, 22, true, "10")
    y = addField(panel, y, "CFG_BOSS_BONUS", controls.bossKillBonus)

    controls.wipeBonus = Widgets.EditBox(panel, 90, 22, true, "0")
    y = addField(panel, y, "CFG_WIPE_BONUS", controls.wipeBonus)

    controls.timedBonus = Widgets.EditBox(panel, 90, 22, true, "5")
    y = addField(panel, y, "CFG_TIMED_BONUS", controls.timedBonus)

    controls.timedIntervalMin = Widgets.EditBox(panel, 90, 22, true, "60")
    y = addField(panel, y, "CFG_TIMED_INT", controls.timedIntervalMin)

    controls.endRaidBonus = Widgets.EditBox(panel, 90, 22, true, "10")
    y = addField(panel, y, "CFG_END_BONUS", controls.endRaidBonus)

    controls.benchPercent = Widgets.EditBox(panel, 90, 22, true, "100")
    y = addField(panel, y, "CFG_BENCH_PCT", controls.benchPercent)

    controls.offlineGraceMin = Widgets.EditBox(panel, 90, 22, true, "10")
    y = addField(panel, y, "CFG_OFFLINE_GRACE", controls.offlineGraceMin)

    controls.autoAwardBossKill = Widgets.CheckBox(panel, ns.L.CFG_AUTO_BOSS, true)
    controls.autoAwardBossKill:SetPoint("TOPLEFT", 16, y); y = y - 26

    local sep = Widgets.Label(panel, ns.L.HDR_DECAY_PARAMS, 11, C.gold)
    sep:SetPoint("TOPLEFT", 16, y - 4); y = y - 24
    labelsMap[#labelsMap + 1] = { fs = sep, key = "HDR_DECAY_PARAMS" }

    controls.decayPercent = Widgets.EditBox(panel, 90, 22, true, "10")
    y = addField(panel, y, "CFG_DECAY_PCT", controls.decayPercent)

    controls.decayIntervalDays = Widgets.EditBox(panel, 90, 22, true, "7")
    y = addField(panel, y, "CFG_DECAY_DAYS", controls.decayIntervalDays)

    controls.decayFloor = Widgets.EditBox(panel, 90, 22, true, "0")
    y = addField(panel, y, "CFG_DECAY_FLOOR", controls.decayFloor)

    controls.decayRoundMode = Widgets.Dropdown(panel, 160, roundOptions(), "FLOOR")
    y = addField(panel, y, "CFG_DECAY_ROUND", controls.decayRoundMode)
end

local function buildAuctionSecurityTab(panel)
    local y = -14
    controls.auctionMode = Widgets.Dropdown(panel, 160, aucModeOptions(), "SEALED")
    y = addField(panel, y, "CFG_AUC_MODE", controls.auctionMode)

    controls.minBidMain = Widgets.EditBox(panel, 90, 22, true, "10")
    y = addField(panel, y, "CFG_MIN_MS", controls.minBidMain)

    controls.minBidOff = Widgets.EditBox(panel, 90, 22, true, "5")
    y = addField(panel, y, "CFG_MIN_OS", controls.minBidOff)

    controls.bidIncrement = Widgets.EditBox(panel, 90, 22, true, "5")
    y = addField(panel, y, "CFG_BID_INC", controls.bidIncrement)

    controls.auctionDuration = Widgets.EditBox(panel, 90, 22, true, "30")
    y = addField(panel, y, "CFG_AUC_DUR", controls.auctionDuration)

    controls.antiSnipeSeconds = Widgets.EditBox(panel, 90, 22, true, "10")
    y = addField(panel, y, "CFG_ANTISNIPE", controls.antiSnipeSeconds)

    controls.tieBreaker = Widgets.Dropdown(panel, 160, tieOptions(), "ROLL")
    y = addField(panel, y, "CFG_TIE", controls.tieBreaker)

    controls.confirmHighBidPct = Widgets.EditBox(panel, 90, 22, true, "50")
    y = addField(panel, y, "CFG_CONFIRM_PCT", controls.confirmHighBidPct)

    controls.quickAuctionKey = Widgets.Dropdown(panel, 185, quickAuctionKeyOptions(), "SHIFT_ALT_LEFT")
    y = addField(panel, y, "CFG_QUICK_AUCTION_KEY", controls.quickAuctionKey)

    controls.singleBidPerAuction = Widgets.CheckBox(panel, ns.L.CFG_SINGLE_BID, true)
    controls.singleBidPerAuction:SetWidth(480)
    controls.singleBidPerAuction:SetPoint("TOPLEFT", 16, y); y = y - 24

    controls.allowNegativeDKP = Widgets.CheckBox(panel, ns.L.CFG_ALLOW_NEG, false)
    controls.allowNegativeDKP:SetPoint("TOPLEFT", 16, y); y = y - 24

    controls.autoGiveMasterLoot = Widgets.CheckBox(panel, ns.L.CFG_AUTO_ML, true)
    controls.autoGiveMasterLoot:SetPoint("TOPLEFT", 16, y); y = y - 24

    controls.announceInRaidChat = Widgets.CheckBox(panel, ns.L.CFG_RAID_CHAT, true)
    controls.announceInRaidChat:SetPoint("TOPLEFT", 16, y); y = y - 28

    local secTitle = Widgets.Label(panel, ns.L.HDR_GUILD_PERMS, 11, C.gold)
    secTitle:SetPoint("TOPLEFT", 16, y); y = y - 22
    labelsMap[#labelsMap + 1] = { fs = secTitle, key = "HDR_GUILD_PERMS" }

    controls.guildName = Widgets.EditBox(panel, 180, 22, false, ns.L.GUILD_DEFAULT)
    y = addField(panel, y, "CFG_GUILD_NAME", controls.guildName)

    controls.maxOfficerRankIndex = Widgets.EditBox(panel, 90, 22, true, "2")
    y = addField(panel, y, "CFG_MAX_RANK", controls.maxOfficerRankIndex)

    controls.allowRaidLeader = Widgets.CheckBox(panel, ns.L.CFG_ALLOW_RL, true)
    controls.allowRaidLeader:SetWidth(480)
    controls.allowRaidLeader:SetPoint("TOPLEFT", 16, y)
    y = y - 24
    controls.enforceGuildCheck = Widgets.CheckBox(panel, ns.L.CFG_ENFORCE_GUILD, true)
    controls.enforceGuildCheck:SetWidth(480)
    controls.enforceGuildCheck:SetPoint("TOPLEFT", 16, y)
end

local function switchOfficerTab(key)
    activeOfficerTab = key
    for k, btn in pairs(officerTabButtons) do
        btn:SetVariant(k == key and "gold" or "default")
    end
    for k, pnl in pairs(officerTabPanels) do
        pnl:SetShown(k == key)
    end
end

local function buildPersonalFrame()
    if personalFrame then return personalFrame end
    personalFrame = Widgets.Panel(UIParent, C.bg, C.border, "LegionDKPSettingsFrame")
    personalFrame:SetSize(520, 355)
    personalFrame:SetFrameStrata("HIGH")
    personalFrame:SetToplevel(true)
    Theme.MakeMovable(personalFrame, "SettingsFrame")
    Theme.RestorePosition(personalFrame, "SettingsFrame", "CENTER", 0, 0)
    Theme.RegisterScaledFrame(personalFrame)
    tinsert(UISpecialFrames, "LegionDKPSettingsFrame")

    local pLogo = personalFrame:CreateTexture(nil, "ARTWORK")
    pLogo:SetSize(28, 28)
    pLogo:SetPoint("TOPLEFT", 12, -7)
    pLogo:SetTexture(ns.ADDON_LOGO)

    personalFrame.title = Widgets.Label(personalFrame, ns.L.PREFS_TITLE, 14, C.gold, "LEFT", Theme.DISPLAY_FONT)
    personalFrame.title:SetPoint("LEFT", pLogo, "RIGHT", 8, 0)

    local closeBtn = Widgets.Button(personalFrame, "X", 24, 24, "default", function() personalFrame:Hide() end)
    closeBtn:SetPoint("TOPRIGHT", -8, -8)
    personalFrame.title:SetPoint("RIGHT", closeBtn, "LEFT", -8, 0)
    personalFrame.title:SetWordWrap(false)

    local body = Widgets.Panel(personalFrame, C.panel, C.borderMuted)
    body:SetPoint("TOPLEFT", 12, -42)
    body:SetPoint("BOTTOMRIGHT", -12, 48)
    buildPersonalTab(body)

    personalFrame.saveBtn = Widgets.Button(personalFrame, ns.L.SAVE_PREFS, 165, 28, "gold", function()
        local charCfg = Database.GetCharConfig()
        charCfg.language = controls.language:GetValue()
        charCfg.uiScale = (tonumber(controls.uiScale:GetValue()) or 100) / 100
        charCfg.soundEnabled = controls.soundEnabled:GetChecked()
        charCfg.showChatEcho = controls.showChatEcho:GetChecked()
        charCfg.showTooltipsDKP = controls.showTooltipsDKP:GetChecked()
        charCfg.minimap.hide = controls.hideMinimap:GetChecked()
        charCfg.autoOpenBidPopup = controls.autoOpenBidPopup:GetValue()
        if ns.GUI.MinimapIcon then ns.GUI.MinimapIcon.UpdateVisibility() end
        Theme.ApplyUIScale(charCfg.uiScale)
        ns.Locale.SetLanguage(charCfg.language)
        Util.Print(ns.L.MSG_PREFS_SAVED)
        personalFrame:Hide()
    end)
    personalFrame.saveBtn:SetPoint("BOTTOMRIGHT", -12, 12)

    personalFrame.cancelBtn = Widgets.Button(personalFrame, ns.L.CLOSE, 90, 28, "default", function() personalFrame:Hide() end)
    personalFrame.cancelBtn:SetPoint("RIGHT", personalFrame.saveBtn, "LEFT", -8, 0)

    personalFrame.note = Widgets.Label(personalFrame, ns.L.PREFS_FOOTER, 11, C.muted)
    personalFrame.note:SetPoint("BOTTOMLEFT", 14, 18)

    personalFrame:Hide()
    return personalFrame
end

local function buildOfficerConfigFrame()
    if officerFrame then return officerFrame end
    officerFrame = Widgets.Panel(UIParent, C.bg, C.border, "LegionDKPOfficerConfigFrame")
    officerFrame:SetSize(600, 648)
    officerFrame:SetFrameStrata("HIGH")
    officerFrame:SetToplevel(true)
    Theme.MakeMovable(officerFrame, "OfficerConfigFrame")
    Theme.RestorePosition(officerFrame, "OfficerConfigFrame", "CENTER", 60, -20)
    Theme.RegisterScaledFrame(officerFrame)
    tinsert(UISpecialFrames, "LegionDKPOfficerConfigFrame")

    local oLogo = officerFrame:CreateTexture(nil, "ARTWORK")
    oLogo:SetSize(28, 28)
    oLogo:SetPoint("TOPLEFT", 12, -7)
    oLogo:SetTexture(ns.ADDON_LOGO)

    officerFrame.title = Widgets.Label(officerFrame, ns.L.OFFICER_CFG_TITLE, 13, C.gold, "LEFT", Theme.DISPLAY_FONT)
    officerFrame.title:SetPoint("LEFT", oLogo, "RIGHT", 8, 0)

    local closeBtn = Widgets.Button(officerFrame, "X", 24, 24, "default", function() officerFrame:Hide() end)
    closeBtn:SetPoint("TOPRIGHT", -8, -8)
    officerFrame.title:SetPoint("RIGHT", closeBtn, "LEFT", -8, 0)
    officerFrame.title:SetWordWrap(false)

    local tabs = {
        { key = "DECAY",    labelKey = "BTN_CFG_DECAY",    w = 180 },
        { key = "AUCTION",  labelKey = "BTN_CFG_AUCTION",  w = 186 },
        { key = "ADVANCED", labelKey = "TAB_CFG_ADVANCED", w = 190 },
    }
    local x = 12
    for _, t in ipairs(tabs) do
        local b = Widgets.Button(officerFrame, ns.L[t.labelKey], t.w, 26, "default", function() switchOfficerTab(t.key) end)
        b:SetPoint("TOPLEFT", x, -40)
        b.labelKey = t.labelKey
        officerTabButtons[t.key] = b
        x = x + t.w + 8

        local p = Widgets.Panel(officerFrame, C.panel, C.borderMuted)
        p:SetPoint("TOPLEFT", 12, -72)
        p:SetPoint("BOTTOMRIGHT", -12, 48)
        officerTabPanels[t.key] = p
    end

    buildDecayAttendanceTab(officerTabPanels.DECAY)
    buildAuctionSecurityTab(officerTabPanels.AUCTION)
    buildAdvancedTab(officerTabPanels.ADVANCED)

    officerFrame.saveBtn = Widgets.Button(officerFrame, ns.L.SAVE_CHANGES, 170, 28, "gold", function()
        local okGuildOff, gErr = ns.Security.IsGuildOfficer()
        if not okGuildOff then
            Util.Print("|cffff5555" .. tostring(gErr) .. "|r")
            return
        end

        local newCfg = Util.DeepCopy(Database.GetConfig())
        newCfg.startRaidBonus = controls.startRaidBonus:GetNumber() or newCfg.startRaidBonus
        newCfg.onTimeBonus = controls.onTimeBonus:GetNumber() or newCfg.onTimeBonus
        newCfg.bossKillBonus = controls.bossKillBonus:GetNumber() or newCfg.bossKillBonus
        newCfg.wipeBonus = controls.wipeBonus:GetNumber() or newCfg.wipeBonus
        newCfg.timedBonus = controls.timedBonus:GetNumber() or newCfg.timedBonus
        newCfg.timedIntervalMin = controls.timedIntervalMin:GetNumber() or newCfg.timedIntervalMin
        newCfg.endRaidBonus = controls.endRaidBonus:GetNumber() or newCfg.endRaidBonus
        newCfg.benchPercent = controls.benchPercent:GetNumber() or newCfg.benchPercent
        newCfg.offlineGraceMin = controls.offlineGraceMin:GetNumber() or newCfg.offlineGraceMin
        newCfg.autoAwardBossKill = controls.autoAwardBossKill:GetChecked()
        newCfg.decayPercent = controls.decayPercent:GetNumber() or newCfg.decayPercent
        newCfg.decayIntervalDays = controls.decayIntervalDays:GetNumber() or newCfg.decayIntervalDays
        newCfg.decayFloor = controls.decayFloor:GetNumber() or newCfg.decayFloor
        newCfg.decayRoundMode = controls.decayRoundMode:GetValue()

        newCfg.auctionMode = controls.auctionMode:GetValue()
        newCfg.minBidMain = controls.minBidMain:GetNumber() or newCfg.minBidMain
        newCfg.minBidOff = controls.minBidOff:GetNumber() or newCfg.minBidOff
        newCfg.bidIncrement = controls.bidIncrement:GetNumber() or newCfg.bidIncrement
        newCfg.auctionDuration = controls.auctionDuration:GetNumber() or newCfg.auctionDuration
        newCfg.antiSnipeSeconds = controls.antiSnipeSeconds:GetNumber() or newCfg.antiSnipeSeconds
        newCfg.tieBreaker = controls.tieBreaker:GetValue()
        newCfg.confirmHighBidPct = controls.confirmHighBidPct:GetNumber() or newCfg.confirmHighBidPct
        newCfg.quickAuctionKey = controls.quickAuctionKey:GetValue() or "SHIFT_ALT_LEFT"
        newCfg.singleBidPerAuction = controls.singleBidPerAuction:GetChecked()
        newCfg.allowNegativeDKP = controls.allowNegativeDKP:GetChecked()
        newCfg.autoGiveMasterLoot = controls.autoGiveMasterLoot:GetChecked()
        newCfg.announceInRaidChat = controls.announceInRaidChat:GetChecked()
        newCfg.guildName = controls.guildName:GetText()
        newCfg.maxOfficerRankIndex = controls.maxOfficerRankIndex:GetNumber() or newCfg.maxOfficerRankIndex
        newCfg.allowRaidLeader = controls.allowRaidLeader:GetChecked()
        newCfg.enforceGuildCheck = controls.enforceGuildCheck:GetChecked()

        newCfg.wipeCooldownMin = controls.wipeCooldownMin:GetNumber() or newCfg.wipeCooldownMin
        newCfg.lootQualityMin = controls.lootQualityMin:GetValue() or newCfg.lootQualityMin
        newCfg.minAllowedDKP = controls.minAllowedDKP:GetNumber() or newCfg.minAllowedDKP
        newCfg.maxBidCap = controls.maxBidCap:GetNumber() or newCfg.maxBidCap
        newCfg.allowMasterLooter = controls.allowMasterLooter:GetChecked()
        newCfg.allowRaidAssist = controls.allowRaidAssist:GetChecked()
        newCfg.includeOfflineInGrace = controls.includeOfflineInGrace:GetChecked()
        newCfg.requireSameInstance = controls.requireSameInstance:GetChecked()
        newCfg.decayNegative = controls.decayNegative:GetChecked()
        Database.GetCharConfig().autoOpenAuctionMgr = controls.autoOpenAuctionMgr:GetChecked()

        local trustedTbl = {}
        for part in string.gmatch(controls.trustedPlayers:GetText() or "", "[^,;]+") do
            local norm = Util.NormalizeName(part)
            if norm then trustedTbl[norm] = true end
        end
        newCfg.trustedPlayers = trustedTbl

        newCfg.slotDefaults = Util.DeepCopy(newCfg.slotDefaults or ns.DEFAULT_CONFIG.slotDefaults)
        local sd = newCfg.slotDefaults
        sd.INVTYPE_2HWEAPON = controls.slot_2H:GetNumber() or sd.INVTYPE_2HWEAPON
        sd.INVTYPE_WEAPONMAINHAND = controls.slot_MH:GetNumber() or sd.INVTYPE_WEAPONMAINHAND
        local oneH = controls.slot_1H:GetNumber()
        if oneH then sd.INVTYPE_WEAPON = oneH; sd.INVTYPE_WEAPONOFFHAND = oneH end
        local ranged = controls.slot_RANGED:GetNumber()
        if ranged then sd.INVTYPE_RANGED = ranged; sd.INVTYPE_RANGEDRIGHT = ranged end
        sd.INVTYPE_TRINKET = controls.slot_TRINKET:GetNumber() or sd.INVTYPE_TRINKET
        sd.INVTYPE_HEAD = controls.slot_HEAD:GetNumber() or sd.INVTYPE_HEAD
        local chest = controls.slot_CHEST:GetNumber()
        if chest then sd.INVTYPE_CHEST = chest; sd.INVTYPE_ROBE = chest end
        sd.INVTYPE_LEGS = controls.slot_LEGS:GetNumber() or sd.INVTYPE_LEGS
        local sh = controls.slot_SHOULDER:GetNumber()
        if sh then sd.INVTYPE_SHOULDER = sh; sd.INVTYPE_SHIELD = sh; sd.INVTYPE_HOLDABLE = sh end
        sd.OTHER = controls.slot_OTHER:GetNumber() or sd.OTHER

        Database.ApplyConfig(newCfg, Util.GetMyName())
        ns.Comms.BroadcastConfig()
        Util.Print(string.format(ns.L.MSG_CONFIG_SAVED, Database.Get().revision or 0))
        officerFrame:Hide()
    end)
    officerFrame.saveBtn:SetPoint("BOTTOMRIGHT", -12, 12)

    officerFrame.cancelBtn = Widgets.Button(officerFrame, ns.L.CLOSE, 90, 28, "default", function() officerFrame:Hide() end)
    officerFrame.cancelBtn:SetPoint("RIGHT", officerFrame.saveBtn, "LEFT", -8, 0)

    officerFrame.note = Widgets.Label(officerFrame, ns.L.OFFICER_CFG_FOOTER, 11, C.gold)
    officerFrame.note:SetPoint("BOTTOMLEFT", 14, 18)
    officerFrame.note:SetPoint("RIGHT", officerFrame.cancelBtn, "LEFT", -8, 0)
    officerFrame.note:SetWordWrap(false)

    switchOfficerTab("DECAY")
    officerFrame:Hide()
    return officerFrame
end

function SettingsFrame.ApplyLocale()
    for _, item in ipairs(labelsMap) do
        item.fs:SetText(ns.L[item.key])
    end
    if personalFrame then
        personalFrame.title:SetText(ns.L.PREFS_TITLE)
        personalFrame.saveBtn.text:SetText(ns.L.SAVE_PREFS)
        personalFrame.cancelBtn.text:SetText(ns.L.CLOSE)
        personalFrame.note:SetText(ns.L.PREFS_FOOTER)
        controls.language:SetOptions(langOptions(), ns.Locale.GetPreference())
        controls.soundEnabled:SetLabel(ns.L.OPT_SOUND)
        controls.showChatEcho:SetLabel(ns.L.OPT_CHAT_ECHO)
        controls.showTooltipsDKP:SetLabel(ns.L.OPT_TOOLTIP_DKP)
        controls.hideMinimap:SetLabel(ns.L.OPT_HIDE_MINIMAP)
        controls.autoOpenBidPopup:SetOptions(popupOptions())
        controls.resetPosBtn.text:SetText(ns.L.BTN_RESET_POS)
    end
    if officerFrame then
        officerFrame.title:SetText(ns.L.OFFICER_CFG_TITLE)
        officerFrame.saveBtn.text:SetText(ns.L.SAVE_CHANGES)
        officerFrame.cancelBtn.text:SetText(ns.L.CLOSE)
        officerFrame.note:SetText(ns.L.OFFICER_CFG_FOOTER)
        for _, btn in pairs(officerTabButtons) do
            btn.text:SetText(ns.L[btn.labelKey])
        end
        controls.autoAwardBossKill:SetLabel(ns.L.CFG_AUTO_BOSS)
        controls.decayRoundMode:SetOptions(roundOptions())
        controls.auctionMode:SetOptions(aucModeOptions())
        controls.tieBreaker:SetOptions(tieOptions())
        controls.quickAuctionKey:SetOptions(quickAuctionKeyOptions())
        controls.singleBidPerAuction:SetLabel(ns.L.CFG_SINGLE_BID)
        controls.allowNegativeDKP:SetLabel(ns.L.CFG_ALLOW_NEG)
        controls.autoGiveMasterLoot:SetLabel(ns.L.CFG_AUTO_ML)
        controls.announceInRaidChat:SetLabel(ns.L.CFG_RAID_CHAT)
        controls.allowRaidLeader:SetLabel(ns.L.CFG_ALLOW_RL)
        controls.enforceGuildCheck:SetLabel(ns.L.CFG_ENFORCE_GUILD)
        controls.lootQualityMin:SetOptions(lootQualOptions())
        controls.allowMasterLooter:SetLabel(ns.L.CFG_ALLOW_ML)
        controls.allowRaidAssist:SetLabel(ns.L.CFG_ALLOW_ASSIST)
        controls.includeOfflineInGrace:SetLabel(ns.L.CFG_INCLUDE_DC)
        controls.requireSameInstance:SetLabel(ns.L.CFG_SAME_ZONE)
        controls.decayNegative:SetLabel(ns.L.CFG_DECAY_NEG)
        controls.autoOpenAuctionMgr:SetLabel(ns.L.CFG_AUTO_OPEN_AUC_MGR)
        controls.trustedPlayers:SetPlaceholder(ns.L.PH_TRUSTED_LIST)
    end
end

if ns.Locale and ns.Locale.OnChanged then
    ns.Locale.OnChanged(SettingsFrame.ApplyLocale)
end

function SettingsFrame.RefreshPersonal()
    buildPersonalFrame()
    local charCfg = Database.GetCharConfig()
    controls.language:SetOptions(langOptions(), charCfg.language or "auto")
    controls.uiScale:SetOptions(scaleOptions(), math.floor(((tonumber(charCfg.uiScale) or 1.0) * 100) + 0.5))
    controls.soundEnabled:SetChecked(charCfg.soundEnabled ~= false)
    controls.showChatEcho:SetChecked(charCfg.showChatEcho ~= false)
    controls.showTooltipsDKP:SetChecked(charCfg.showTooltipsDKP ~= false)
    controls.hideMinimap:SetChecked(charCfg.minimap and charCfg.minimap.hide == true)
    controls.autoOpenBidPopup:SetOptions(popupOptions(), charCfg.autoOpenBidPopup or "ALWAYS")
end

function SettingsFrame.RefreshOfficerConfig()
    buildOfficerConfigFrame()
    local cfg = Database.GetConfig()
    controls.startRaidBonus:SetText(cfg.startRaidBonus)
    controls.onTimeBonus:SetText(cfg.onTimeBonus)
    controls.bossKillBonus:SetText(cfg.bossKillBonus)
    controls.wipeBonus:SetText(cfg.wipeBonus)
    controls.timedBonus:SetText(cfg.timedBonus)
    controls.timedIntervalMin:SetText(cfg.timedIntervalMin)
    controls.endRaidBonus:SetText(cfg.endRaidBonus)
    controls.benchPercent:SetText(cfg.benchPercent)
    controls.offlineGraceMin:SetText(cfg.offlineGraceMin)
    controls.autoAwardBossKill:SetChecked(cfg.autoAwardBossKill)
    controls.decayPercent:SetText(cfg.decayPercent)
    controls.decayIntervalDays:SetText(cfg.decayIntervalDays)
    controls.decayFloor:SetText(cfg.decayFloor)
    controls.decayRoundMode:SetOptions(roundOptions(), cfg.decayRoundMode)

    controls.auctionMode:SetOptions(aucModeOptions(), cfg.auctionMode)
    controls.minBidMain:SetText(cfg.minBidMain)
    controls.minBidOff:SetText(cfg.minBidOff)
    controls.bidIncrement:SetText(cfg.bidIncrement)
    controls.auctionDuration:SetText(cfg.auctionDuration)
    controls.antiSnipeSeconds:SetText(cfg.antiSnipeSeconds)
    controls.tieBreaker:SetOptions(tieOptions(), cfg.tieBreaker)
    controls.confirmHighBidPct:SetText(cfg.confirmHighBidPct)
    controls.quickAuctionKey:SetOptions(quickAuctionKeyOptions(), cfg.quickAuctionKey or "SHIFT_ALT_LEFT")
    controls.singleBidPerAuction:SetChecked(cfg.singleBidPerAuction ~= false)
    controls.allowNegativeDKP:SetChecked(cfg.allowNegativeDKP)
    controls.autoGiveMasterLoot:SetChecked(cfg.autoGiveMasterLoot)
    controls.announceInRaidChat:SetChecked(cfg.announceInRaidChat)
    controls.guildName:SetText(cfg.guildName)
    controls.maxOfficerRankIndex:SetText(cfg.maxOfficerRankIndex)
    controls.allowRaidLeader:SetChecked(cfg.allowRaidLeader)
    controls.enforceGuildCheck:SetChecked(cfg.enforceGuildCheck)

    controls.wipeCooldownMin:SetText(cfg.wipeCooldownMin)
    controls.lootQualityMin:SetOptions(lootQualOptions(), cfg.lootQualityMin or 4)
    controls.minAllowedDKP:SetText(cfg.minAllowedDKP)
    controls.maxBidCap:SetText(cfg.maxBidCap)
    controls.allowMasterLooter:SetChecked(cfg.allowMasterLooter)
    controls.allowRaidAssist:SetChecked(cfg.allowRaidAssist)
    controls.includeOfflineInGrace:SetChecked(cfg.includeOfflineInGrace)
    controls.requireSameInstance:SetChecked(cfg.requireSameInstance)
    controls.decayNegative:SetChecked(cfg.decayNegative)
    controls.autoOpenAuctionMgr:SetChecked(Database.GetCharConfig().autoOpenAuctionMgr == true)

    local tNames = {}
    for tName, enabled in pairs(cfg.trustedPlayers or {}) do
        if enabled then tNames[#tNames + 1] = tName end
    end
    table.sort(tNames)
    controls.trustedPlayers:SetText(table.concat(tNames, ", "))

    local sd = cfg.slotDefaults or ns.DEFAULT_CONFIG.slotDefaults
    controls.slot_2H:SetText(sd.INVTYPE_2HWEAPON or 20)
    controls.slot_MH:SetText(sd.INVTYPE_WEAPONMAINHAND or 20)
    controls.slot_1H:SetText(sd.INVTYPE_WEAPON or 15)
    controls.slot_RANGED:SetText(sd.INVTYPE_RANGED or 15)
    controls.slot_TRINKET:SetText(sd.INVTYPE_TRINKET or 20)
    controls.slot_HEAD:SetText(sd.INVTYPE_HEAD or 15)
    controls.slot_CHEST:SetText(sd.INVTYPE_CHEST or 15)
    controls.slot_LEGS:SetText(sd.INVTYPE_LEGS or 15)
    controls.slot_SHOULDER:SetText(sd.INVTYPE_SHOULDER or 12)
    controls.slot_OTHER:SetText(sd.OTHER or 10)
end

function SettingsFrame.OpenOfficerConfig(sectionKey)
    local okGuildOff, errMsg = ns.Security.IsGuildOfficer()
    if not okGuildOff then
        Util.Print("|cffff5555" .. tostring(errMsg) .. "|r")
        return
    end
    buildOfficerConfigFrame()
    if sectionKey then
        local target = (sectionKey == "AUCTION" or sectionKey == "ADVANCED") and sectionKey or "DECAY"
        if officerFrame:IsShown() and activeOfficerTab == target then
            officerFrame:Hide()
            return
        end
        SettingsFrame.RefreshOfficerConfig()
        switchOfficerTab(target)
        officerFrame:Show()
        if officerFrame.Raise then officerFrame:Raise() end
    else
        if officerFrame:IsShown() then
            officerFrame:Hide()
            return
        end
        SettingsFrame.RefreshOfficerConfig()
        switchOfficerTab(activeOfficerTab or "DECAY")
        officerFrame:Show()
        if officerFrame.Raise then officerFrame:Raise() end
    end
end

function SettingsFrame.Toggle()
    buildPersonalFrame()
    if personalFrame:IsShown() then
        personalFrame:Hide()
    else
        SettingsFrame.RefreshPersonal()
        personalFrame:Show()
    end
end
