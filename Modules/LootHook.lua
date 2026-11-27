-- Panel acoplado junto a LootFrame para iniciar subastas con 1 clic al saquear un jefe.
local ADDON, ns = ...

local LootHook = {}
ns.LootHook = LootHook

local Util = ns.Util
local Database = ns.Database
local Security = ns.Security

local panel = nil
local rows = {}

local function applyLootBackdrop(frame, bg, border, edgeSize)
    local edge = (edgeSize == nil) and 1 or edgeSize
    if ns.GUI and ns.GUI.Theme and ns.GUI.Theme.ApplyBackdrop then
        ns.GUI.Theme.ApplyBackdrop(frame, bg, border, edge)
    else
        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = edge > 0 and "Interface\\Buttons\\WHITE8x8" or nil,
            edgeSize = edge > 0 and edge or nil,
        })
        frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
        if edge > 0 and border and frame.SetBackdropBorderColor then
            frame:SetBackdropBorderColor(border[1], border[2], border[3], border[4] or 1)
        end
    end
end

local function ensurePanel()
    if panel or not CreateFrame or not LootFrame then return end

    panel = CreateFrame("Frame", "LegionDKPLootStrip", LootFrame, "BackdropTemplate")
    panel:SetWidth(220)
    panel:SetPoint("TOPLEFT", LootFrame, "TOPRIGHT", 6, -4)
    applyLootBackdrop(panel, { 0.055, 0.048, 0.075, 0.96 }, { 0.30, 0.235, 0.44, 0.90 })
    panel:SetFrameStrata("HIGH")

    local logo = panel:CreateTexture(nil, "ARTWORK")
    logo:SetSize(18, 18)
    logo:SetPoint("TOPLEFT", 8, -5)
    logo:SetTexture(ns.ADDON_LOGO)

    panel.itemsRef = {}

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("LEFT", logo, "RIGHT", 5, 0)
    title:SetPoint("RIGHT", panel, "RIGHT", -68, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText(ns.L.LOOT_STRIP_TITLE)
    panel.title = title

    local qBtn = CreateFrame("Button", nil, panel, "BackdropTemplate")
    qBtn:SetSize(60, 18)
    qBtn:SetPoint("TOPRIGHT", -6, -5)
    applyLootBackdrop(qBtn, { 0.22, 0.16, 0.36, 1 }, { 0, 0, 0, 0 }, 0)
    local qTxt = qBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    qTxt:SetPoint("CENTER")
    qTxt:SetText(ns.L.BTN_QUEUE_ALL)
    qTxt:SetTextColor(0.95, 0.85, 0.55)
    qBtn.txt = qTxt
    qBtn:SetScript("OnClick", function()
        if ns.Security.CanAuction() and ns.GUI and ns.GUI.MasterFrame and ns.GUI.MasterFrame.QueueLootItems then
            ns.GUI.MasterFrame.QueueLootItems(panel.itemsRef)
        end
    end)
    panel.queueBtn = qBtn

    panel:Hide()
end

local function getRow(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    r:SetHeight(34)
    r:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -28 - (i - 1) * 38)
    r:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -28 - (i - 1) * 38)
    applyLootBackdrop(r, { 0.10, 0.09, 0.14, 1 }, { 0.28, 0.22, 0.42, 1 })

    local iconBtn = CreateFrame("Button", nil, r)
    iconBtn:SetSize(26, 26)
    iconBtn:SetPoint("LEFT", 4, 0)
    iconBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local tex = iconBtn:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints()
    tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    iconBtn.tex = tex
    iconBtn:SetScript("OnEnter", function(self)
        if self.itemLink and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, self.itemLink)
            GameTooltip:Show()
        end
    end)
    iconBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    iconBtn:SetScript("OnClick", function(self)
        if self.itemLink and IsModifiedClick and IsModifiedClick() then
            if HandleModifiedItemClick then
                pcall(HandleModifiedItemClick, self.itemLink)
            elseif ChatFrameUtil and ChatFrameUtil.InsertLink then
                pcall(ChatFrameUtil.InsertLink, self.itemLink)
            elseif ChatEdit_InsertLink then
                pcall(ChatEdit_InsertLink, self.itemLink)
            end
        end
    end)
    r.iconBtn = iconBtn

    local nameTxt = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nameTxt:SetPoint("LEFT", iconBtn, "RIGHT", 6, 0)
    nameTxt:SetPoint("RIGHT", r, "RIGHT", -62, 0)
    nameTxt:SetJustifyH("LEFT")
    nameTxt:SetWordWrap(false)
    r.nameTxt = nameTxt

    local btn = CreateFrame("Button", nil, r, "BackdropTemplate")
    btn:SetSize(56, 22)
    btn:SetPoint("RIGHT", -4, 0)
    applyLootBackdrop(btn, { 0.22, 0.16, 0.36, 1 }, { 0, 0, 0, 0 }, 0)
    local btnTxt = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    btnTxt:SetPoint("CENTER")
    btnTxt:SetText(ns.L.BTN_AUCTION_SHORT)
    btnTxt:SetTextColor(0.95, 0.85, 0.55)
    r.btnTxt = btnTxt
    btn:SetScript("OnEnter", function(s) s:SetBackdropColor(0.32, 0.22, 0.52, 1) end)
    btn:SetScript("OnLeave", function(s) s:SetBackdropColor(0.22, 0.16, 0.36, 1) end)
    btn:SetScript("OnClick", function(self)
        if not self.itemLink then return end
        if ns.Security.CanAuction() and ns.GUI and ns.GUI.MasterFrame and ns.GUI.MasterFrame.LoadLootItem then
            ns.GUI.MasterFrame.LoadLootItem(self.itemLink, self.slotIndex)
        else
            ns.Auction.StartAuction(self.itemLink, { lootSlot = self.slotIndex })
        end
    end)
    r.btn = btn

    rows[i] = r
    return r
end

function LootHook.Refresh()
    ensurePanel()
    if not panel then return end
    if panel.title then panel.title:SetText(ns.L.LOOT_STRIP_TITLE) end
    if panel.queueBtn then
        panel.queueBtn.txt:SetText(ns.L.BTN_QUEUE_ALL)
        panel.queueBtn:SetShown(Security.CanAuction())
    end

    local s = ns.Attendance and ns.Attendance.GetSession and ns.Attendance.GetSession()
    local raidActive = (s and s.active == true) and (IsInRaid and IsInRaid()) and true or false
    if not (LootFrame and LootFrame:IsShown()) or not raidActive or not Security.CanAuction() then
        panel:Hide()
        return
    end

    local cfg = Database.GetConfig()
    local minQual = cfg.lootQualityMin or 4
    local total = (GetNumLootItems and GetNumLootItems()) or 0
    local items = {}

    for slot = 1, total do
        local ok, tex, name, _, _, quality = pcall(GetLootSlotInfo, slot)
        local link = GetLootSlotLink and Util.Plain(GetLootSlotLink(slot)) or nil
        quality = ok and tonumber(Util.Plain(quality)) or 0
        if link and quality >= minQual then
            items[#items + 1] = {
                slot = slot,
                texture = Util.Plain(tex) or "Interface\\Icons\\INV_Misc_QuestionMark",
                name = Util.Plain(name) or link,
                link = link,
                quality = quality,
            }
        end
    end

    panel.itemsRef = items
    for _, r in ipairs(rows) do r:Hide() end
    if #items == 0 then
        panel:Hide()
        return
    end

    for i, it in ipairs(items) do
        local r = getRow(i)
        r.iconBtn.tex:SetTexture(it.texture)
        r.iconBtn.itemLink = it.link
        r.nameTxt:SetText(it.link)
        r.btn.itemLink = it.link
        r.btn.slotIndex = it.slot
        if r.btnTxt then r.btnTxt:SetText(ns.L.BTN_AUCTION_SHORT) end
        r:Show()
    end

    panel:SetHeight(34 + #items * 38)
    panel:Show()
end

function LootHook.Init()
    if LootFrame and LootFrame.HookScript then
        LootFrame:HookScript("OnHide", function()
            if panel then panel:Hide() end
        end)
    end
end
