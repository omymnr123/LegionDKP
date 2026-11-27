-- Botón de Minimapa arrastrable + soporte LibDBIcon + AddonCompartment (Forever 16001).
local ADDON, ns = ...

local MinimapIcon = {}
ns.GUI.MinimapIcon = MinimapIcon

local Util = ns.Util
local Database = ns.Database
local ICON = ns.ADDON_LOGO
local ownBtn = nil

local function onClick(_, button)
    if button == "RightButton" then
        if ns.Security.IsGuildOfficer() or ns.Security.CanAuction() then
            if ns.GUI.MasterFrame then ns.GUI.MasterFrame.Toggle() end
        else
            if ns.GUI.SettingsFrame then ns.GUI.SettingsFrame.Toggle() end
        end
    else
        if ns.GUI.MainFrame then ns.GUI.MainFrame.Toggle() end
    end
end

local function fillTooltip(tt)
    local cfg = Database.GetConfig()
    local db = Database.Get()
    local myDKP = ns.DKP.GetBalance(Util.GetMyName())
    local isGuildOff = ns.Security.IsGuildOfficer()
    local canAuc = ns.Security.CanAuction()
    local roleTxt = isGuildOff and ("|cffd9a441" .. ns.L.ROLE_GUILD_OFFICER .. "|r")
        or (canAuc and ("|cff56b4e9" .. ns.L.ROLE_DELEGATED_ML .. "|r") or ns.L.ROLE_RAIDER)

    tt:AddLine("|cff9d6bffLegion|r|cffd9a441DKP|r |cff888888v" .. ns.VERSION .. "|r")
    tt:AddLine(cfg.guildName or ns.L.GUILD_DEFAULT, 0.92, 0.88, 0.80)
    tt:AddLine(" ")
    tt:AddDoubleLine(ns.L.MINIMAP_BALANCE, myDKP .. " DKP", 0.75, 0.72, 0.82, 0.36, 0.84, 0.47)
    tt:AddDoubleLine(ns.L.MINIMAP_DECAY, "-" .. (cfg.decayPercent or 10) .. "%", 0.75, 0.72, 0.82, 0.94, 0.63, 0.19)
    tt:AddDoubleLine(ns.L.MINIMAP_REV, "#" .. tostring(db.revision or 0), 0.75, 0.72, 0.82, 0.34, 0.71, 0.91)
    tt:AddDoubleLine(ns.L.MINIMAP_ROLE, roleTxt, 0.75, 0.72, 0.82, 1, 1, 1)
    tt:AddLine(" ")
    tt:AddLine(ns.L.MINIMAP_CLICK, 0.65, 0.62, 0.72)
    if isGuildOff or canAuc then
        tt:AddLine(ns.L.MINIMAP_RIGHT, 0.85, 0.64, 0.25)
    else
        tt:AddLine(ns.L.MINIMAP_RIGHT_PREFS, 0.65, 0.62, 0.72)
    end
    tt:AddLine(ns.L.MINIMAP_DRAG, 0.50, 0.47, 0.56)
end

-- Entrada global para el botón del compartimento de addons de Forever
function LegionDKP_OnAddonCompartmentClick(_, button)
    onClick(nil, button)
end

local function placeButton(btn, angle)
    if not Minimap then return end
    local rad = math.rad(angle or 215)
    local radius = ((Minimap:GetWidth() or 140) / 2) + 10
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * radius, math.sin(rad) * radius)
end

function MinimapIcon.UpdateVisibility()
    local charCfg = Database.GetCharConfig()
    local hidden = charCfg and charCfg.minimap and charCfg.minimap.hide == true
    local LS = LibStub
    local DBI = LS and LS("LibDBIcon-1.0", true)
    if DBI and MinimapIcon._usingLib then
        if hidden then DBI:Hide("LegionDKP") else DBI:Show("LegionDKP") end
    elseif ownBtn then
        ownBtn:SetShown(not hidden)
    end
end

function MinimapIcon.Init()
    local charCfg = Database.GetCharConfig()
    charCfg.minimap = charCfg.minimap or { hide = false, angle = 215 }

    local titanManaged = ns.GUI.TitanPlugin and ns.GUI.TitanPlugin.IsActive and ns.GUI.TitanPlugin.IsActive()
    local LS = LibStub
    local LDB = (not titanManaged) and LS and LS("LibDataBroker-1.1", true)
    local DBI = (not titanManaged) and LS and LS("LibDBIcon-1.0", true)
    if LDB then
        pcall(function()
            local obj = LDB:NewDataObject("LegionDKP", {
                type = "data source",
                label = "LegionDKP",
                text = "0 DKP",
                icon = ICON,
                OnClick = onClick,
                OnTooltipShow = fillTooltip,
            })
            MinimapIcon._ldbObj = obj
            if DBI then
                DBI:Register("LegionDKP", obj, charCfg.minimap)
                MinimapIcon._usingLib = true
            end
        end)
        if MinimapIcon._usingLib then
            MinimapIcon.UpdateVisibility()
            return
        end
    end

    if not Minimap or ownBtn then return end
    local b = CreateFrame("Button", "LegionDKPMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetTexture(ICON)
    icon:SetTexCoord(0.02, 0.98, 0.02, 0.98)
    icon:SetPoint("CENTER", bg, "CENTER", 0, 0)
    if icon.SetMask then
        pcall(icon.SetMask, icon, "Interface\\CharacterFrame\\TempPortraitAlphaMask")
    end

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        fillTooltip(GameTooltip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function(s)
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            charCfg.minimap.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
            placeButton(s, charCfg.minimap.angle)
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

    placeButton(b, charCfg.minimap.angle)
    ownBtn = b
    MinimapIcon.UpdateVisibility()
end
