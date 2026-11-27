-- Integración nativa con Titan Panel (compatible con barras, tooltip seguro, menú contextual y actualización en vivo).
local ADDON, ns = ...

local GUI = ns.GUI
local TitanPlugin = {}
GUI.TitanPlugin = TitanPlugin

local TITAN_PLUGIN_ID = "LegionDKP"
local TITAN_BUTTON = "TitanPanel" .. TITAN_PLUGIN_ID .. "Button"
local TITAN_PANEL_UPDATE_ALL = _G.TITAN_PANEL_UPDATE_ALL or 3
local TITAN_PANEL_UPDATE_TOOLTIP = _G.TITAN_PANEL_UPDATE_TOOLTIP or 2

local isNativeActive = false

local function canUseNativeTitan()
    return type(_G.Titan_G) == "table"
        and type(_G.TitanPanelButton_OnLoad) == "function"
        and type(_G.Titan_Menu) == "table"
end

local function isColoredEnabled()
    if _G.Titan_G and _G.Titan_G.plugins and _G.Titan_G.plugins.GetVar then
        return _G.Titan_G.plugins.GetVar(TITAN_PLUGIN_ID, "ShowColoredText") and true or false
    end
    return true
end

local function getButtonText()
    local label = (ns.L and ns.L.TITAN_BTN_LABEL) or "DKP: "
    if not (ns.Database and ns.Database.Get and ns.Database.Get()) then
        return label, "0"
    end

    local myName = ns.Util and ns.Util.GetMyName and ns.Util.GetMyName()
    local myDKP = (myName and ns.DKP and ns.DKP.GetBalance and ns.DKP.GetBalance(myName)) or 0
    local dkpStr = tostring(myDKP)
    local colored = isColoredEnabled()

    local val
    if colored then
        if myDKP < 0 then
            val = (_G.TitanUtils_GetRedText and _G.TitanUtils_GetRedText(dkpStr)) or ("|cffff5555" .. dkpStr .. "|r")
        else
            val = (_G.TitanUtils_GetGreenText and _G.TitanUtils_GetGreenText(dkpStr)) or ("|cff5bd678" .. dkpStr .. "|r")
        end
    else
        val = (_G.TitanUtils_GetHighlightText and _G.TitanUtils_GetHighlightText(dkpStr)) or ("|cffffffff" .. dkpStr .. "|r")
    end

    local auc = ns.Auction and ns.Auction.GetActive and ns.Auction.GetActive()
    if auc and auc.status == "OPEN" then
        local tag = (ns.L and ns.L.TITAN_BTN_AUCTION_TAG) or "[Auction]"
        val = val .. (colored and (" |cffffd100" .. tag .. "|r") or (" " .. tag))
    end

    return label, val
end

local function fillTooltipTemplate(tt)
    if not tt then return end
    local cfg = (ns.Database and ns.Database.GetConfig and ns.Database.GetConfig()) or ns.DEFAULT_CONFIG
    local db = (ns.Database and ns.Database.Get and ns.Database.Get()) or {}
    local myName = ns.Util and ns.Util.GetMyName and ns.Util.GetMyName()
    local myDKP = (myName and ns.DKP and ns.DKP.GetBalance and ns.DKP.GetBalance(myName)) or 0

    local isGuildOff = ns.Security and ns.Security.IsGuildOfficer and ns.Security.IsGuildOfficer()
    local canAuc = ns.Security and ns.Security.CanAuction and ns.Security.CanAuction()
    local roleTxt = isGuildOff and ("|cffd9a441" .. ns.L.ROLE_GUILD_OFFICER .. "|r")
        or (canAuc and ("|cff56b4e9" .. ns.L.ROLE_DELEGATED_ML .. "|r") or ns.L.ROLE_RAIDER)

    tt:AddLine("|cff9d6bffLegion|r|cffd9a441DKP|r |cff888888v" .. (ns.VERSION or "1.0.0") .. "|r")
    tt:AddLine(cfg.guildName or ns.L.GUILD_DEFAULT, 0.92, 0.88, 0.80)
    tt:AddLine(" ")

    local rBal, gBal, bBal = 0.36, 0.84, 0.47
    if myDKP < 0 then
        rBal, gBal, bBal = 0.96, 0.35, 0.35
    end
    tt:AddDoubleLine(ns.L.MINIMAP_BALANCE, tostring(myDKP) .. " DKP", 0.75, 0.72, 0.82, rBal, gBal, bBal)
    tt:AddDoubleLine(ns.L.MINIMAP_DECAY, "-" .. tostring(cfg.decayPercent or 10) .. "%", 0.75, 0.72, 0.82, 0.94, 0.63, 0.19)
    tt:AddDoubleLine(ns.L.MINIMAP_REV, "#" .. tostring(db.revision or 0), 0.75, 0.72, 0.82, 0.34, 0.71, 0.91)
    tt:AddDoubleLine(ns.L.MINIMAP_ROLE, roleTxt, 0.75, 0.72, 0.82, 1, 1, 1)

    local s = ns.Attendance and ns.Attendance.GetSession and ns.Attendance.GetSession()
    if s and s.active then
        local sessionVal = string.format(ns.L.TITAN_TIP_RAID_VAL, tostring(s.instanceName or ns.L.RAID_GENERIC), tonumber(s.bossKills) or 0)
        tt:AddDoubleLine(ns.L.TITAN_TIP_RAID, sessionVal, 0.75, 0.72, 0.82, 0.36, 0.84, 0.47)
    end

    local auc = ns.Auction and ns.Auction.GetActive and ns.Auction.GetActive()
    if auc and auc.status == "OPEN" then
        local rem = math.max(0, (auc.endTime or 0) - time())
        local aucVal = tostring(auc.itemName or ns.L.ITEM_GENERIC) .. " (" .. ns.Util.FormatCountdown(rem) .. ")"
        tt:AddDoubleLine(ns.L.TITAN_TIP_AUCTION, aucVal, 0.75, 0.72, 0.82, 1.0, 0.82, 0.15)
    end

    tt:AddLine(" ")
    tt:AddLine(ns.L.TITAN_TIP_LEFT_CLICK, 0.36, 0.84, 0.47)
    if isGuildOff or canAuc then
        tt:AddLine(ns.L.TITAN_TIP_SHIFT_OFFICER, 0.85, 0.64, 0.25)
    else
        tt:AddLine(ns.L.TITAN_TIP_SHIFT_PREFS, 0.65, 0.62, 0.72)
    end
    tt:AddLine(ns.L.TITAN_TIP_RIGHT_CLICK, 0.65, 0.62, 0.72)
end

local function buildContextMenu(_, rootDescription)
    local tm = _G.Titan_Menu
    if not (tm and tm.AddCommand and rootDescription) then return end

    local id = TITAN_PLUGIN_ID
    local isGuildOff = ns.Security and ns.Security.IsGuildOfficer and ns.Security.IsGuildOfficer()
    local isOff = ns.Security and ns.Security.IsOfficer and ns.Security.IsOfficer()
    local canAuc = ns.Security and ns.Security.CanAuction and ns.Security.CanAuction()

    tm.AddCommand(rootDescription, id, ns.L.TITAN_MENU_OPEN, function()
        if GUI.MainFrame then GUI.MainFrame.Toggle() end
    end)

    if isGuildOff or canAuc then
        local mgrLabel = isGuildOff and ns.L.BTN_OFFICER_PANEL or ns.L.BTN_AUCTION_PANEL
        tm.AddCommand(rootDescription, id, mgrLabel, function()
            if GUI.MasterFrame then GUI.MasterFrame.Toggle() end
        end)
    end

    local auc = ns.Auction and ns.Auction.GetActive and ns.Auction.GetActive()
    if auc then
        tm.AddCommand(rootDescription, id, ns.L.BTN_VIEW_AUCTION, function()
            auc.dismissed = false
            auc.minimized = false
            if GUI.BidFrame then GUI.BidFrame.Refresh() end
        end)
    end

    tm.AddDivider(rootDescription)

    if isGuildOff then
        tm.AddCommand(rootDescription, id, ns.L.BTN_CFG_OFFICER, function()
            if GUI.SettingsFrame and GUI.SettingsFrame.OpenOfficerConfig then
                GUI.SettingsFrame.OpenOfficerConfig()
            end
        end)
    end

    tm.AddCommand(rootDescription, id, ns.L.TITAN_MENU_PREFS, function()
        if GUI.SettingsFrame then GUI.SettingsFrame.Toggle() end
    end)

    tm.AddDivider(rootDescription)

    local syncLbl = isOff and ns.L.BTN_SYNC_FULL or ns.L.TITAN_MENU_REQ_SYNC
    tm.AddCommand(rootDescription, id, syncLbl, function()
        if isOff then
            local ok, err = ns.Comms.BroadcastFullSync(nil, nil, true)
            if ok then
                ns.Util.Print(ns.L.MSG_SYNC_SENT_SHORT)
            else
                ns.Util.Print("|cffff5555" .. tostring(err) .. "|r")
            end
        else
            ns.Comms.RequestSync()
            ns.Util.Print(ns.L.MSG_SYNC_REQUESTED)
        end
    end)
end

local function handleClick(button)
    if button ~= "LeftButton" then return end
    if _G.TITAN_PANEL_MOVING and _G.TITAN_PANEL_MOVING ~= 0 then return end

    if IsShiftKeyDown and IsShiftKeyDown() then
        if ns.Security and (ns.Security.IsGuildOfficer() or ns.Security.CanAuction()) then
            if GUI.MasterFrame then GUI.MasterFrame.Toggle() end
        else
            if GUI.SettingsFrame then GUI.SettingsFrame.Toggle() end
        end
    else
        if GUI.MainFrame then GUI.MainFrame.Toggle() end
    end
end

local function onPluginLoad(btn)
    btn.registry = {
        id = TITAN_PLUGIN_ID,
        category = "Information",
        version = ns.VERSION or "1.0.0",
        menuText = TITAN_PLUGIN_ID,
        menuContextFunction = buildContextMenu,
        buttonTextFunction = getButtonText,
        tooltipTemplateFunction = fillTooltipTemplate,
        icon = ns.ADDON_LOGO,
        iconWidth = 16,
        notes = ns.L.TITAN_PLUGIN_NOTES,
        controlVariables = {
            ShowIcon = true,
            ShowLabelText = true,
            ShowColoredText = true,
            DisplayOnRightSide = true,
        },
        savedVariables = {
            ShowIcon = 1,
            ShowLabelText = 1,
            ShowColoredText = 1,
            DisplayOnRightSide = false,
        },
    }
    btn:RegisterEvent("PLAYER_ENTERING_WORLD")
    _G.TitanPanelButton_OnLoad(btn)
end

function TitanPlugin.IsActive()
    return isNativeActive
end

function TitanPlugin.Update(tooltipOnly)
    if not isNativeActive or not _G.TitanPanelPluginHandle_OnUpdate then return end
    local plugins = _G.Titan_G and _G.Titan_G.plugins
    if not (plugins and plugins.IsRegistered and plugins.IsRegistered(TITAN_PLUGIN_ID)) then
        return
    end
    local btn = _G[TITAN_BUTTON]
    if btn and btn:IsShown() then
        local mode = tooltipOnly and TITAN_PANEL_UPDATE_TOOLTIP or TITAN_PANEL_UPDATE_ALL
        pcall(_G.TitanPanelPluginHandle_OnUpdate, { TITAN_PLUGIN_ID, mode })
    end
end

function TitanPlugin.ApplyLocale()
    local btn = _G[TITAN_BUTTON]
    if btn and btn.registry then
        btn.registry.notes = ns.L.TITAN_PLUGIN_NOTES
    end
    TitanPlugin.Update(false)
end

if ns.Locale and ns.Locale.OnChanged then
    ns.Locale.OnChanged(TitanPlugin.ApplyLocale)
end

local function createTitanPluginFrame()
    if _G[TITAN_BUTTON] then
        isNativeActive = true
        return
    end
    if not canUseNativeTitan() then
        return
    end

    local container = CreateFrame("Frame", nil, UIParent)
    local ok, window = pcall(CreateFrame, "Button", TITAN_BUTTON, container, "TitanPanelComboTemplate")
    if not ok or not window then
        return
    end

    window:SetFrameStrata("FULLSCREEN")
    onPluginLoad(window)

    window:SetScript("OnShow", function(self)
        TitanPlugin.Update(false)
        if _G.TitanPanelButton_OnShow then
            _G.TitanPanelButton_OnShow(self)
        end
    end)
    window:SetScript("OnHide", function() end)
    window:SetScript("OnEvent", function(self, event)
        if event == "PLAYER_ENTERING_WORLD" then
            TitanPlugin.Update(false)
        end
    end)
    window:SetScript("OnClick", function(self, button)
        handleClick(button)
        if _G.TitanPanelButton_OnClick then
            _G.TitanPanelButton_OnClick(self, button)
        end
    end)

    isNativeActive = true
end

createTitanPluginFrame()
