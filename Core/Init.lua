-- Punto de entrada principal, registro de eventos de WoW Forever, tooltips y comandos /lds.
local ADDON, ns = ...

LegionDKP = ns

local Util = ns.Util
local Database = ns.Database
local Security = ns.Security
local Comms = ns.Comms
local Attendance = ns.Attendance
local Auction = ns.Auction
local LootHook = ns.LootHook

local GUI = ns.GUI
local initialized = false
local pingScheduled = false

local function scheduleGroupPing(delay)
    if pingScheduled or not (C_Timer and C_Timer.After) then return end
    pingScheduled = true
    C_Timer.After(delay or 2, function()
        pingScheduled = false
        Comms.SendPing()
    end)
end

local function setupUnitTooltipHook()
    if not GameTooltip then return end
    local function addDKPLine(tooltip, unitToken)
        local charCfg = Database.GetCharConfig()
        if not (charCfg and charCfg.showTooltipsDKP) then return end
        local unit = unitToken
        if not unit and tooltip.GetUnit then
            local ok, _, u = pcall(tooltip.GetUnit, tooltip)
            if ok then unit = u end
        end
        if not unit or (UnitIsPlayer and not UnitIsPlayer(unit)) then return end
        local full = Util.GetUnitFullName(unit)
        if not full then return end
        local p = Database.GetPlayers()[full]
        if not p then return end
        tooltip:AddDoubleLine(ns.L.TOOLTIP_DKP, tostring(p.dkp or 0) .. " DKP", 0.62, 0.42, 1.0, 0.85, 0.64, 0.25)
    end

    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
            if tooltip ~= GameTooltip then return end
            addDKPLine(tooltip, "mouseover")
        end)
    elseif GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipSetUnit", function(tt) addDKPLine(tt) end)
    end
end

local function registerInternalBus()
    local function refreshTitan(tooltipOnly)
        if GUI.TitanPlugin and GUI.TitanPlugin.Update then
            GUI.TitanPlugin.Update(tooltipOnly)
        end
        if GUI.MinimapIcon and GUI.MinimapIcon._ldbObj and not tooltipOnly then
            local myName = Util.GetMyName()
            local dkp = (myName and ns.DKP and ns.DKP.GetBalance and ns.DKP.GetBalance(myName)) or 0
            GUI.MinimapIcon._ldbObj.text = tostring(dkp) .. " DKP"
        end
    end

    Database.RegisterListener("DB_UPDATED", function()
        if GUI.MainFrame then GUI.MainFrame.Refresh() end
        if GUI.MasterFrame then GUI.MasterFrame.Refresh() end
        refreshTitan(false)
    end)
    Database.RegisterListener("CONFIG_UPDATED", function()
        if GUI.MainFrame then GUI.MainFrame.Refresh() end
        if GUI.MasterFrame then
            if GUI.MasterFrame.SyncConfigDefaults then GUI.MasterFrame.SyncConfigDefaults() end
            GUI.MasterFrame.Refresh()
        end
        if LootHook and LootHook.Refresh then LootHook.Refresh() end
        refreshTitan(false)
    end)
    Database.RegisterListener("LEDGER_UPDATED", function()
        if GUI.MainFrame then GUI.MainFrame.Refresh() end
        refreshTitan(false)
    end)
    Database.RegisterListener("ATTENDANCE_UPDATED", function()
        if GUI.MainFrame then GUI.MainFrame.Refresh() end
        if GUI.MasterFrame then GUI.MasterFrame.Refresh() end
        if LootHook and LootHook.Refresh then LootHook.Refresh() end
        refreshTitan(false)
    end)
    Database.RegisterListener("COMMS_UPDATED", function()
        if GUI.MainFrame then GUI.MainFrame.RefreshRaid() end
        if GUI.MasterFrame and GUI.MasterFrame.RefreshMLDropdown then GUI.MasterFrame.RefreshMLDropdown() end
    end)
    Database.RegisterListener("AUCTION_STARTED", function(auc)
        if GUI.BidFrame then GUI.BidFrame.Refresh(true) end
        if GUI.MasterFrame and GUI.MasterFrame.OnAuctionStarted then
            GUI.MasterFrame.OnAuctionStarted(auc)
        elseif GUI.MasterFrame then
            GUI.MasterFrame.Refresh()
        end
        refreshTitan(false)
    end)
    Database.RegisterListener("AUCTION_UPDATED", function()
        if GUI.BidFrame then GUI.BidFrame.Refresh(false) end
        if GUI.MasterFrame then GUI.MasterFrame.Refresh() end
        if GUI.MainFrame then GUI.MainFrame.RefreshRaid() end
        refreshTitan(true)
    end)
    Database.RegisterListener("AUCTION_TICK", function()
        if GUI.BidFrame then GUI.BidFrame.UpdateTimerOnly() end
        if GUI.MasterFrame then GUI.MasterFrame.UpdateTimerOnly() end
        refreshTitan(true)
    end)
    Database.RegisterListener("AUCTION_ENDED", function()
        if GUI.BidFrame then GUI.BidFrame.Refresh(false) end
        if GUI.MasterFrame then GUI.MasterFrame.Refresh() end
        refreshTitan(false)
    end)
    Database.RegisterListener("ALERT", function(msg, sender, meta)
        GUI.Theme.ShowAlertBanner(msg, sender, meta)
    end)
    Database.RegisterListener("LOCALE_CHANGED", function()
        if ns.LootHook and ns.LootHook.Refresh then ns.LootHook.Refresh() end
    end)
    Database.RegisterListener("BACKUPS_UPDATED", function()
        if GUI.MainFrame then GUI.MainFrame.Refresh() end
    end)
end

local function registerSlashCommands()
    SLASH_LEGIONDKP1 = "/lds"
    SLASH_LEGIONDKP2 = "/legiondkp"
    SLASH_LEGIONDKP3 = "/ldkp"

    SlashCmdList["LEGIONDKP"] = function(msg)
        local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
        cmd = (cmd or ""):lower()

        if cmd == "" or cmd == "show" or cmd == "open" then
            GUI.MainFrame.Toggle()
        elseif cmd == "master" or cmd == "officer" or cmd == "oficial" or cmd == "rl" or cmd == "subasta" or cmd == "subastar" then
            GUI.MasterFrame.Toggle()
        elseif cmd == "config" or cmd == "options" or cmd == "opciones" or cmd == "settings" then
            GUI.SettingsFrame.Toggle()
        elseif cmd == "sync" then
            if Security.IsOfficer() then
                local ok, err = Comms.BroadcastFullSync(nil, nil, true)
                if ok then
                    Util.Print(ns.L.MSG_SYNC_SENT_SHORT)
                else
                    Util.Print("|cffff5555" .. tostring(err) .. "|r")
                end
            else
                Comms.RequestSync()
                Util.Print(ns.L.MSG_SYNC_REQUESTED)
            end
        elseif cmd == "decay" then
            if not Security.IsGuildOfficer() then
                Util.Print(ns.L.CMD_ONLY_OFFICER_DECAY)
                return
            end
            GUI.Dialogs.DecayPreview(function() GUI.MainFrame.Refresh() end)
        elseif cmd == "bid" or cmd == "pujar" then
            local amt = tonumber(arg)
            if not amt then
                Util.Print(ns.L.CMD_USAGE_BID)
                return
            end
            local ok, err = Auction.SubmitBid(amt)
            if not ok then
                Util.Print("|cffff5555" .. tostring(err) .. "|r")
            else
                Util.Print(string.format(ns.L.MSG_BID_SENT_SIMPLE, math.floor(amt)))
            end
        elseif cmd == "add" or cmd == "dar" or cmd == "set" then
            if not Security.IsOfficer() then
                Util.Print(ns.L.CMD_ONLY_OFFICER_DKP)
                return
            end
            -- Soporta nombres con apellido (Forever): /lds add Nombre Apellido 25 motivo opcional
            local who, amtStr, reason = (arg or ""):match("^(.-)%s+([%+%-]?%d+)%s*(.-)$")
            local amt = tonumber(amtStr)
            if not who or who == "" or not amt then
                Util.Print(string.format(ns.L.CMD_USAGE_ADD, cmd))
                return
            end
            local ok, res
            if cmd == "set" then
                ok, res = ns.DKP.SetPlayerBalance(who, amt, reason)
            else
                ok, res = ns.DKP.AdjustPlayer(who, amt, reason)
            end
            if ok then
                Util.Print(string.format(ns.L.MSG_DKP_UPDATED_CMD,
                    Util.NormalizeName(who) or who, ns.DKP.GetBalance(who)))
            else
                Util.Print("|cffff5555" .. tostring(res) .. "|r")
            end
        elseif cmd == "remove" or cmd == "delete" or cmd == "del" or cmd == "borrar" then
            local okGuildOff, gErr = Security.IsGuildOfficer()
            if not okGuildOff then
                Util.Print("|cffff5555" .. tostring(gErr) .. "|r")
                return
            end
            if not arg or arg == "" then
                Util.Print(ns.L.CMD_USAGE_REMOVE)
                return
            end
            local ok, res = ns.DKP.RemovePlayer(arg)
            if ok then
                Util.Print(string.format(ns.L.MSG_PLAYER_REMOVED, Util.NormalizeName(arg) or arg))
            else
                Util.Print("|cffff5555" .. tostring(res) .. "|r")
            end
        elseif cmd == "dkp" then
            local target = (arg ~= "" and Util.NormalizeName(arg)) or Util.GetMyName()
            Util.Print(string.format(ns.L.MSG_DKP_QUERY_CMD, target or "?", ns.DKP.GetBalance(target)))
        elseif cmd == "backup" or cmd == "respaldo" then
            local okGuildOff, gErr = Security.IsGuildOfficer()
            if not okGuildOff then
                Util.Print("|cffff5555" .. tostring(gErr or ns.L.ERR_BACKUP_OFFICER_ONLY) .. "|r")
                return
            end
            local ok, entry = ns.ExportImport.SaveDailyBackup(arg ~= "" and arg or nil)
            if ok and entry then
                Util.Print(string.format(ns.L.MSG_DAILY_BACKUP_SAVED, entry.revision or 0, entry.playerCount or 0,
                    entry.ledgerCount or 0))
            end
        elseif cmd == "status" or cmd == "info" then
            local gName = Security.GetCurrentGuildName() or ns.L.ERR_NO_GUILD_SHORT
            local isOff, reason = Security.IsOfficer()
            local isGuildOff = Security.IsGuildOfficer()
            local ok, _, rankName, rankIndex = pcall(GetGuildInfo, "player")
            local rankStr = ok and tostring(Util.Plain(rankIndex) or "?") or "?"
            Util.Print(string.format(ns.L.MSG_STATUS_CMD,
                Util.GetMyName() or "?", gName, tostring(ok and Util.Plain(rankName) or "?"), rankStr,
                isOff and ns.L.YES or ns.L.NO, isGuildOff and ns.L.YES or ns.L.NO, tostring(reason or "")))
        else
            Util.Print(ns.L.CMD_HELP_HDR)
            Util.Print(ns.L.CMD_HELP_SHOW)
            Util.Print(ns.L.CMD_HELP_MASTER)
            Util.Print(ns.L.CMD_HELP_ADD)
            Util.Print(ns.L.CMD_HELP_SET)
            Util.Print(ns.L.CMD_HELP_REMOVE)
            Util.Print(ns.L.CMD_HELP_CONFIG)
            Util.Print(ns.L.CMD_HELP_SYNC)
            Util.Print(ns.L.CMD_HELP_DECAY)
            Util.Print(ns.L.CMD_HELP_BID)
            Util.Print(ns.L.CMD_HELP_DKP)
            Util.Print(ns.L.CMD_HELP_BACKUP)
        end
    end
end

local evFrame = CreateFrame("Frame", "LegionDKPEventFrame")
local EVENTS = {
    "ADDON_LOADED",
    "PLAYER_LOGIN",
    "PLAYER_GUILD_UPDATE",
    "GUILD_ROSTER_UPDATE",
    "GROUP_ROSTER_UPDATE",
    "CHAT_MSG_ADDON",
    "CHAT_MSG_SYSTEM",
    "ENCOUNTER_END",
    "BOSS_KILL",
    "LOOT_OPENED",
    "LOOT_READY",
    "LOOT_SLOT_CLEARED",
}
for _, e in ipairs(EVENTS) do
    pcall(evFrame.RegisterEvent, evFrame, e)
end

evFrame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        local addonName = ...
        if addonName == ADDON and not initialized then
            initialized = true
            Database.Init()
            registerInternalBus()
            registerSlashCommands()
        end
    elseif event == "PLAYER_LOGIN" then
        ns._myName = Util.GetUnitFullName("player")
        Comms.Start()
        Attendance.Init()
        GUI.MinimapIcon.Init()
        LootHook.Init()
        if GUI.MasterFrame and GUI.MasterFrame.InitHooks then GUI.MasterFrame.InitHooks() end
        setupUnitTooltipHook()
        if GUI.Theme and GUI.Theme.ApplyUIScale then
            GUI.Theme.ApplyUIScale(Database.GetCharConfig().uiScale or 1.0)
        end
        Util.RequestGuildRoster()
        Attendance.ScanRaidRoster()
        if C_Timer and C_Timer.After then
            C_Timer.After(4, function()
                Util.RequestGuildRoster()
                Security.RefreshGuildRoster()
                Comms.SendPing()
            end)
            C_Timer.After(14, function()
                Security.RefreshGuildRoster()
                Comms.SendPing()
            end)
        end
        Util.Print(string.format(ns.L.MSG_LOADED,
            ns.VERSION, Database.GetConfig().guildName or ns.L.GUILD_DEFAULT))
    elseif event == "PLAYER_GUILD_UPDATE" then
        Util.RequestGuildRoster()
        Security.RefreshGuildRoster()
        Database.Notify("DB_UPDATED")
    elseif event == "GUILD_ROSTER_UPDATE" then
        Security.RefreshGuildRoster()
        Database.Notify("DB_UPDATED")
    elseif event == "GROUP_ROSTER_UPDATE" then
        if Attendance.OnGroupRosterUpdate then
            Attendance.OnGroupRosterUpdate()
        else
            Attendance.ScanRaidRoster()
            Database.Notify("ATTENDANCE_UPDATED")
        end
        scheduleGroupPing(2)
    elseif event == "CHAT_MSG_ADDON" then
        Comms.OnAddonMessage(...)
    elseif event == "CHAT_MSG_SYSTEM" then
        Auction.OnSystemMessage(...)
    elseif event == "ENCOUNTER_END" or event == "BOSS_KILL" then
        Attendance.OnEncounterEvent(event, ...)
    elseif event == "LOOT_OPENED" or event == "LOOT_READY" or event == "LOOT_SLOT_CLEARED" then
        LootHook.Refresh()
    end
end)
