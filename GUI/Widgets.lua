-- Biblioteca interna de componentes UI reutilizables (sin taint ni dependencias externas).
local ADDON, ns = ...

local Theme = ns.GUI.Theme
local C = Theme.C
local Widgets = {}
ns.GUI.Widgets = Widgets

--- Crea un FontString configurado limpiamente.
function Widgets.Label(parent, text, size, colorTbl, justifyH, fontPath)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont(fontPath or Theme.FONT, size or 12, "")
    local col = colorTbl or C.parchment
    fs:SetTextColor(col[1], col[2], col[3], col[4] or 1)
    fs:SetJustifyH(justifyH or "LEFT")
    fs:SetJustifyV("MIDDLE")
    if text then fs:SetText(text) end
    return fs
end

--- Crea un panel contenedor con borde y fondo temático.
function Widgets.Panel(parent, bg, border, name)
    local f = CreateFrame("Frame", name, parent, "BackdropTemplate")
    Theme.ApplyBackdrop(f, bg or C.panel, border or C.border, 1)
    return f
end

--- Crea un botón estilizado con variantes: "default", "primary", "gold", "danger".
function Widgets.Button(parent, label, width, height, variant, onClick)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(width or 100, height or 24)
    b.variant = variant or "default"

    local function colorsFor(v, hover)
        if v == "primary" then
            return hover and C.btnPrimaryHi or C.btnPrimary
        elseif v == "gold" then
            return hover and C.btnGoldHi or C.btnGold
        elseif v == "danger" then
            return hover and C.btnDangerHi or C.btnDanger
        end
        return hover and C.btnHover or C.btnDefault
    end

    local bg = colorsFor(b.variant, false)
    Theme.ApplyBackdrop(b, bg, { 0, 0, 0, 0 }, 0)

    b.text = Widgets.Label(b, label or "", 12, (b.variant == "gold") and C.gold or C.parchment, "CENTER")
    b.text:SetPoint("LEFT", 4, 0)
    b.text:SetPoint("RIGHT", -4, 0)
    b.text:SetWordWrap(false)

    function b:SetVariant(v)
        self.variant = v
        local bgc = colorsFor(v, false)
        self:SetBackdropColor(bgc[1], bgc[2], bgc[3], bgc[4] or 1)
        local tc = (v == "gold") and C.gold or C.parchment
        self.text:SetTextColor(tc[1], tc[2], tc[3], 1)
    end

    function b:SetDisabledState(disabled)
        self._disabled = disabled and true or false
        if self._disabled then
            self:Disable()
            self:SetAlpha(0.45)
        else
            self:Enable()
            self:SetAlpha(1)
        end
    end

    b:SetScript("OnEnter", function(self)
        if self._disabled then return end
        local bgc = colorsFor(self.variant, true)
        self:SetBackdropColor(bgc[1], bgc[2], bgc[3], bgc[4] or 1)
    end)
    b:SetScript("OnLeave", function(self)
        local bgc = colorsFor(self.variant, false)
        self:SetBackdropColor(bgc[1], bgc[2], bgc[3], bgc[4] or 1)
    end)
    b:SetScript("OnMouseDown", function(self)
        if Theme.RaiseWindow then Theme.RaiseWindow(self) end
    end)
    if onClick then
        b:SetScript("OnClick", onClick)
    end
    return b
end

--- Crea una caja de texto limpia con placeholder y soporte Escape/Enter.
function Widgets.EditBox(parent, width, height, numericOnly, placeholder, onEnter)
    local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    box:SetSize(width or 140, height or 24)
    Theme.ApplyBackdrop(box, { 0.035, 0.032, 0.052, 1 }, C.borderMuted, 1)

    local eb = CreateFrame("EditBox", nil, box)
    eb:SetPoint("TOPLEFT", 6, -2)
    eb:SetPoint("BOTTOMRIGHT", -6, 2)
    eb:SetFont(Theme.FONT, 12, "")
    eb:SetTextColor(C.parchment[1], C.parchment[2], C.parchment[3], 1)
    eb:SetAutoFocus(false)
    if numericOnly then
        eb:SetNumeric(false) -- Permitimos signo '-' o decimales validados manualmente
    end

    local ph = Widgets.Label(eb, placeholder or "", 11, C.dim, "LEFT")
    ph:SetPoint("LEFT", 1, 0)
    ph:SetPoint("RIGHT", -2, 0)
    ph:SetWordWrap(false)
    ph:SetShown(placeholder ~= nil and placeholder ~= "")

    eb:SetScript("OnTextChanged", function(self)
        ph:SetShown(self:GetText() == "" and not self:HasFocus())
        if box.onTextChanged then box.onTextChanged(self:GetText(), self) end
    end)
    eb:SetScript("OnEditFocusGained", function(self)
        if Theme.RaiseWindow then Theme.RaiseWindow(self) end
        box:SetBackdropBorderColor(C.borderGold[1], C.borderGold[2], C.borderGold[3], 1)
        ph:Hide()
    end)
    eb:SetScript("OnEditFocusLost", function(self)
        box:SetBackdropBorderColor(C.borderMuted[1], C.borderMuted[2], C.borderMuted[3], 1)
        ph:SetShown(self:GetText() == "")
    end)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if onEnter then onEnter(self:GetText(), self) end
    end)

    box.editBox = eb
    box.placeholder = ph
    function box:GetText() return self.editBox:GetText() end
    function box:SetText(v) self.editBox:SetText(tostring(v or "")) end
    function box:GetNumber() return tonumber(self.editBox:GetText()) end
    function box:SetPlaceholder(text)
        self.placeholder:SetText(text or "")
        self.placeholder:SetShown(self.editBox:GetText() == "" and not self.editBox:HasFocus())
    end
    return box
end

--- Checkbox estilizada con marca dorada.
function Widgets.CheckBox(parent, label, initial, onChange)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(360, 22)

    local box = CreateFrame("Frame", nil, row, "BackdropTemplate")
    box:SetSize(16, 16)
    box:SetPoint("LEFT", 0, 0)
    Theme.ApplyBackdrop(box, { 0.04, 0.038, 0.06, 1 }, C.border, 1)

    local check = box:CreateTexture(nil, "OVERLAY")
    check:SetSize(6, 6)
    check:SetPoint("CENTER", box, "CENTER", 0, 0)
    check:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)

    local lbl = Widgets.Label(row, label or "", 12, C.parchment, "LEFT")
    lbl:SetPoint("LEFT", box, "RIGHT", 8, 0)
    row.label = lbl

    row.checked = initial and true or false
    check:SetShown(row.checked)

    function row:SetChecked(val)
        self.checked = val and true or false
        check:SetShown(self.checked)
        box:SetBackdropBorderColor(unpack(self.checked and C.borderGold or C.border))
    end
    function row:GetChecked() return self.checked end
    function row:SetLabel(text) self.label:SetText(text or "") end

    row:SetScript("OnMouseDown", function(self)
        if Theme.RaiseWindow then Theme.RaiseWindow(self) end
    end)
    row:SetScript("OnClick", function(self)
        self:SetChecked(not self.checked)
        if onChange then onChange(self.checked, self) end
    end)
    row:SetChecked(row.checked)
    return row
end

--- Selector desplegable limpio sin usar UIDropDownMenu (cero taint).
local activeDropdownMenu = nil

function Widgets.CloseDropdown()
    if activeDropdownMenu then
        activeDropdownMenu:Hide()
        activeDropdownMenu = nil
    end
end

function Widgets.Dropdown(parent, width, options, initialValue, onSelect)
    local dd = CreateFrame("Button", nil, parent, "BackdropTemplate")
    dd:SetSize(width or 160, 24)
    Theme.ApplyBackdrop(dd, { 0.05, 0.045, 0.075, 1 }, C.border, 1)

    dd.text = Widgets.Label(dd, "", 12, C.parchment, "LEFT")
    dd.text:SetPoint("LEFT", 8, 0)
    dd.text:SetPoint("RIGHT", -20, 0)
    dd.text:SetWordWrap(false)

    local arrow = Widgets.Label(dd, "v", 11, C.gold, "CENTER")
    arrow:SetPoint("RIGHT", -7, 0)

    dd.options = options or {}
    dd.value = initialValue

    local function labelFor(val)
        for _, opt in ipairs(dd.options) do
            if opt.value == val then return opt.label end
        end
        return tostring(val or "")
    end

    function dd:SetValue(val)
        self.value = val
        self.text:SetText(labelFor(val))
    end
    function dd:GetValue() return self.value end
    function dd:SetOptions(newOptions, keepOrNewVal)
        self.options = newOptions or {}
        if keepOrNewVal ~= nil then
            self.value = keepOrNewVal
        end
        self.text:SetText(labelFor(self.value))
    end

    dd:SetScript("OnMouseDown", function(self)
        if Theme.RaiseWindow then Theme.RaiseWindow(self) end
    end)
    dd:HookScript("OnHide", function(self)
        if activeDropdownMenu and activeDropdownMenu.owner == self then
            activeDropdownMenu:Hide()
            activeDropdownMenu = nil
        end
    end)

    dd:SetScript("OnClick", function(self)
        if activeDropdownMenu and activeDropdownMenu:IsShown() and activeDropdownMenu.owner == self then
            activeDropdownMenu:Hide()
            return
        end
        if activeDropdownMenu then activeDropdownMenu:Hide() end

        local maxVis = math.min(#self.options, 10)
        local menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
        menu:SetFrameStrata("TOOLTIP")
        menu:SetFrameLevel((self:GetFrameLevel() or 20) + 50)
        menu:SetToplevel(true)
        menu:EnableMouse(true)
        menu:SetWidth(self:GetWidth())
        menu:SetHeight(maxVis * 22 + 8)
        menu:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)
        Theme.ApplyBackdrop(menu, { 0.055, 0.050, 0.085, 0.99 }, C.border, 1)
        menu.owner = self

        local offset = 0
        local rowBtns = {}
        local function renderMenu()
            local maxOff = math.max(0, #self.options - maxVis)
            offset = math.max(0, math.min(maxOff, offset))
            for i = 1, maxVis do
                local opt = self.options[offset + i]
                local item = rowBtns[i]
                if not item then
                    item = CreateFrame("Button", nil, menu, "BackdropTemplate")
                    item:SetFrameLevel(menu:GetFrameLevel() + 2)
                    item:SetHeight(22)
                    item:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 22)
                    item:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * 22)
                    Theme.ApplyBackdrop(item, { 0, 0, 0, 0 }, { 0, 0, 0, 0 }, 0)
                    item.txt = Widgets.Label(item, "", 12, C.parchment, "LEFT")
                    item.txt:SetPoint("LEFT", 6, 0)
                    item.txt:SetPoint("RIGHT", -6, 0)
                    item.txt:SetWordWrap(false)
                    item:SetScript("OnEnter", function(s) s:SetBackdropColor(unpack(C.rowHover)) end)
                    item:SetScript("OnLeave", function(s)
                        local bg = (s.optVal == self.value) and C.rowSelected or { 0, 0, 0, 0 }
                        s:SetBackdropColor(unpack(bg))
                    end)
                    item:SetScript("OnClick", function(s)
                        self:SetValue(s.optVal)
                        menu:Hide()
                        if onSelect then onSelect(s.optVal, s.optObj) end
                    end)
                    rowBtns[i] = item
                end
                if opt then
                    item.optVal = opt.value
                    item.optObj = opt
                    local sel = (opt.value == self.value)
                    item:SetBackdropColor(unpack(sel and C.rowSelected or { 0, 0, 0, 0 }))
                    item.txt:SetText(opt.label)
                    item.txt:SetTextColor(unpack(sel and C.gold or C.parchment))
                    item:Show()
                else
                    item:Hide()
                end
            end
        end

        menu:EnableMouseWheel(true)
        menu:SetScript("OnMouseWheel", function(_, delta)
            offset = offset + (delta > 0 and -2 or 2)
            renderMenu()
        end)
        renderMenu()
        activeDropdownMenu = menu
    end)

    dd:SetValue(initialValue)
    return dd
end

--- Barra de progreso estilizada para temporizadores de subasta / ticks.
function Widgets.ProgressBar(parent, width, height)
    local bar = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    bar:SetSize(width or 280, height or 18)
    Theme.ApplyBackdrop(bar, { 0.03, 0.028, 0.045, 1 }, C.borderMuted, 1)

    local fill = bar:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMLEFT", 1, 1)
    fill:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.85)
    bar.fill = fill

    local txt = Widgets.Label(bar, "", 11, C.parchment, "CENTER")
    txt:SetPoint("CENTER", 0, 0)
    bar.text = txt

    function bar:SetProgress(ratio, colorTbl, label)
        local r = math.max(0, math.min(1, ratio or 0))
        local innerW = math.max(2, (self:GetWidth() or width or 280) - 2)
        self.fill:SetWidth(math.max(1, innerW * r))
        self.fill:SetShown(r > 0)
        if colorTbl then
            self.fill:SetColorTexture(colorTbl[1], colorTbl[2], colorTbl[3], colorTbl[4] or 0.9)
        end
        if label ~= nil then
            self.text:SetText(label)
        end
    end

    return bar
end

--- Lista virtualizada con pool fijo de filas (soporta cientos de filas a 60 FPS).
function Widgets.VirtualList(parent, rowHeight, createRowFn, renderRowFn)
    local box = Widgets.Panel(parent, C.card, C.borderMuted)
    box.rowHeight = rowHeight or 24
    box.rows = {}
    box.data = {}
    box.offset = 0

    local track = CreateFrame("Frame", nil, box, "BackdropTemplate")
    track:SetWidth(8)
    track:SetPoint("TOPRIGHT", -4, -4)
    track:SetPoint("BOTTOMRIGHT", -4, 4)
    Theme.ApplyBackdrop(track, { 0.04, 0.035, 0.06, 1 }, { 0, 0, 0, 0 }, 0)

    local thumb = track:CreateTexture(nil, "ARTWORK")
    thumb:SetWidth(6)
    thumb:SetPoint("TOP", 0, 0)
    thumb:SetColorTexture(C.border[1], C.border[2], C.border[3], 0.9)
    box.track = track
    box.thumb = thumb

    local function visibleCount()
        local h = box:GetHeight()
        if not h or h < box.rowHeight then return 1 end
        return math.max(1, math.floor((h - 8) / box.rowHeight))
    end

    function box:Refresh()
        local vis = visibleCount()
        local total = #self.data
        local maxOff = math.max(0, total - vis)
        if self.offset > maxOff then self.offset = maxOff end
        if self.offset < 0 then self.offset = 0 end

        for i = 1, vis do
            local r = self.rows[i]
            if not r then
                r = createRowFn(self, i)
                if r and r.HookScript then
                    r:HookScript("OnMouseDown", function(rowSelf)
                        if Theme.RaiseWindow then Theme.RaiseWindow(rowSelf) end
                    end)
                end
                r:SetHeight(self.rowHeight)
                r:SetPoint("TOPLEFT", self, "TOPLEFT", 4, -4 - (i - 1) * self.rowHeight)
                r:SetPoint("TOPRIGHT", self, "TOPRIGHT", -16, -4 - (i - 1) * self.rowHeight)
                self.rows[i] = r
            end
            local idx = self.offset + i
            local item = self.data[idx]
            if item then
                renderRowFn(r, item, idx)
                r:Show()
            else
                r:Hide()
            end
        end
        for i = vis + 1, #self.rows do
            self.rows[i]:Hide()
        end

        -- Actualizar barra de scroll
        if total > vis then
            track:Show()
            local trackH = math.max(20, track:GetHeight() or 100)
            local thumbH = math.max(18, math.floor(trackH * (vis / total)))
            local ratio = (maxOff > 0) and (self.offset / maxOff) or 0
            thumb:SetHeight(thumbH)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOP", track, "TOP", 0, -math.floor((trackH - thumbH) * ratio))
        else
            track:Hide()
        end
    end

    function box:SetData(items, resetScroll)
        self.data = items or {}
        if resetScroll then self.offset = 0 end
        self:Refresh()
    end

    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(self, delta)
        local step = (delta > 0) and -2 or 2
        self.offset = self.offset + step
        self:Refresh()
    end)
    box:SetScript("OnSizeChanged", function(self) self:Refresh() end)

    return box
end
