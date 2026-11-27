-- Utilidades generales seguras para WoW Forever (1.60.1 / Interface 16001).
local ADDON, ns = ...

local Util = {}
ns.Util = Util

local type, tostring, tonumber, pairs, ipairs = type, tostring, tonumber, pairs, ipairs
local pcall, select = pcall, select
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

--- Devuelve true si el valor es un "secret value" protegido por el cliente Forever.
function Util.IsSecret(v)
    if type(issecretvalue) ~= "function" then return false end
    local ok, res = pcall(issecretvalue, v)
    return ok and res == true
end

--- Limpia valores secretos devolviendo nil si no es legible por el addon.
function Util.Plain(v)
    if v == nil or Util.IsSecret(v) then return nil end
    return v
end

--- Separador de nombre y apellido en WoW Forever.
function Util.SurnameSeparator()
    if Constants and Constants.CharacterNameSeparatorConsts then
        local sep = Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
        if type(sep) == "string" and sep ~= "" then
            return sep
        end
    end
    return " "
end

--- Normaliza un nombre de personaje preservando "Nombre Apellido" de Forever y quitando -Reino.
function Util.NormalizeName(name, surname)
    name = Util.Plain(name)
    surname = Util.Plain(surname)
    if type(name) ~= "string" then return nil end

    -- Quitar códigos de color o corchetes si vinieran de enlaces de chat
    name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    name = name:gsub("^%[(.-)%]$", "%1")
    name = name:match("^%s*(.-)%s*$") or ""
    if name == "" then return nil end

    -- Quitar sufijo -Reino conservando espacios internos del apellido
    if Ambiguate then
        local ok, short = pcall(Ambiguate, name, "none")
        if ok and type(short) == "string" and not Util.IsSecret(short) and short ~= "" then
            name = short
        end
    end
    name = name:gsub("%-.*$", "")
    name = name:gsub("%s+", " "):match("^%s*(.-)%s*$") or ""

    -- En Forever UnitName(unit) en grupo puede devolver nombre, apellido por separado
    if type(surname) == "string" then
        surname = surname:gsub("%-.*$", ""):gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
        if surname ~= "" then
            local sep = Util.SurnameSeparator()
            local suffix = sep .. surname
            if name:sub(-#suffix):lower() ~= suffix:lower() and not name:find(sep, 1, true) then
                name = name .. suffix
            end
        end
    end

    return name ~= "" and name or nil
end

--- Compara dos nombres ignorando mayúsculas/minúsculas tras normalizar.
function Util.SamePlayer(a, b)
    local na = Util.NormalizeName(a)
    local nb = Util.NormalizeName(b)
    if not na or not nb then return false end
    return na:lower() == nb:lower()
end

--- Obtiene el nombre completo normalizado de una unidad (ej. "player", "raid1").
function Util.GetUnitFullName(unit)
    if type(UnitName) ~= "function" then return nil end
    local ok, first, second = pcall(UnitName, unit)
    if not ok then return nil end
    return Util.NormalizeName(first, second)
end

--- Devuelve el nombre del personaje del jugador actual.
function Util.GetMyName()
    if not ns._myName then
        ns._myName = Util.GetUnitFullName("player")
    end
    return ns._myName or Util.GetUnitFullName("player")
end

--- Devuelve la clase en inglés mayúsculas ("WARRIOR", etc.) de una unidad.
function Util.GetUnitClassFile(unit)
    if type(UnitClass) ~= "function" then return "UNKNOWN" end
    local ok, _, classFile = pcall(UnitClass, unit)
    classFile = ok and Util.Plain(classFile) or nil
    if type(classFile) == "string" and ns.CLASS_COLORS_FALLBACK[classFile] then
        return classFile
    end
    return "UNKNOWN"
end

--- Color de clase { r, g, b, hex }.
function Util.GetClassColor(classFile)
    local key = type(classFile) == "string" and classFile:upper() or "UNKNOWN"
    if RAID_CLASS_COLORS and RAID_CLASS_COLORS[key] then
        local c = RAID_CLASS_COLORS[key]
        local hex = c.colorStr and c.colorStr:sub(3) or string.format("%02x%02x%02x", floor(c.r * 255), floor(c.g * 255), floor(c.b * 255))
        return { r = c.r, g = c.g, b = c.b, hex = hex }
    end
    return ns.CLASS_COLORS_FALLBACK[key] or ns.CLASS_COLORS_FALLBACK.UNKNOWN
end

--- Colorea un texto con el color de la clase dada.
function Util.ColorByClass(name, classFile)
    local c = Util.GetClassColor(classFile)
    return "|cff" .. c.hex .. tostring(name or "?") .. "|r"
end

--- Nombre legible en español de una clase.
function Util.ClassDisplayName(classFile)
    local key = type(classFile) == "string" and ("CLASS_" .. classFile:upper()) or "CLASS_UNKNOWN"
    return (ns.L and ns.L[key]) or (ns.L and ns.L.CLASS_UNKNOWN) or "Unknown"
end

--- Wrapper seguro para C_Item.GetItemInfo (Forever no siempre expone GetItemInfo global).
function Util.GetItemInfoSafe(item)
    if not item then return nil end
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if type(fn) ~= "function" then return nil end
    local ok, name, link, quality, iLevel, reqLevel, itemType, subType, maxStack, equipLoc, texture, sellPrice, classID, subClassID = pcall(fn, item)
    if not ok then return nil end
    return Util.Plain(name), Util.Plain(link), Util.Plain(quality), Util.Plain(iLevel),
        Util.Plain(reqLevel), Util.Plain(itemType), Util.Plain(subType), Util.Plain(maxStack),
        Util.Plain(equipLoc), Util.Plain(texture), Util.Plain(sellPrice), Util.Plain(classID), Util.Plain(subClassID)
end

--- Wrapper seguro para C_Item.GetItemInfoInstant.
function Util.GetItemInfoInstantSafe(item)
    if not item then return nil end
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if type(fn) ~= "function" then return nil end
    local ok, itemID, itemType, itemSubType, equipLoc, icon, classID, subClassID = pcall(fn, item)
    if not ok then return nil end
    return Util.Plain(itemID), Util.Plain(itemType), Util.Plain(itemSubType),
        Util.Plain(equipLoc), Util.Plain(icon), Util.Plain(classID), Util.Plain(subClassID)
end

--- Solicita carga asíncrona del item en caché cliente.
function Util.RequestItemLoad(item)
    if not item then return end
    if C_Item and type(C_Item.RequestLoadItemDataByID) == "function" then
        local itemID = Util.ExtractItemID(item)
        if itemID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
    end
end

--- Extrae itemID numérico de un itemLink, itemString o número.
function Util.ExtractItemID(item)
    if type(item) == "number" then return item end
    if type(item) ~= "string" then return nil end
    local id = item:match("item:(%d+)")
    if id then return tonumber(id) end
    return tonumber(item)
end

--- Wrapper seguro para método de loot (C_PartyInfo.GetLootMethod o GetLootMethod).
function Util.GetLootMethodSafe()
    local fn = (C_PartyInfo and C_PartyInfo.GetLootMethod) or GetLootMethod
    if type(fn) ~= "function" then return nil end
    local ok, method, partyID, raidID = pcall(fn)
    if not ok then return nil end
    return Util.Plain(method), Util.Plain(partyID), Util.Plain(raidID)
end

--- Asigna el método de botín a Maestro Despojador en favor de un jugador del grupo/banda (requiere ser Líder).
function Util.SetMasterLooterSafe(targetName, targetUnit)
    if not (IsInGroup and IsInGroup()) then
        return false, ns.L.ERR_ML_NOT_IN_RAID
    end
    if not (UnitIsGroupLeader and UnitIsGroupLeader("player")) then
        return false, ns.L.ERR_NOT_GROUP_LEADER
    end

    if C_PartyInfo and type(C_PartyInfo.SetLootMethod) == "function" then
        local methodEnum = (Enum and Enum.LootMethod and Enum.LootMethod.Masterlooter) or 2
        local ok = pcall(C_PartyInfo.SetLootMethod, methodEnum, targetName)
        if ok then return true end
        if targetUnit then
            local okU = pcall(C_PartyInfo.SetLootMethod, methodEnum, targetUnit)
            if okU then return true end
        end
    end
    if type(SetLootMethod) == "function" then
        local ok = pcall(SetLootMethod, "master", targetName)
        if ok then return true end
        if targetUnit then
            local okU = pcall(SetLootMethod, "master", targetUnit)
            if okU then return true end
        end
    end
    return false, ns.L.ERR_SET_ML_FAILED
end

--- Wrapper seguro para solicitar roster de hermandad.
function Util.RequestGuildRoster()
    if not (IsInGuild and IsInGuild()) then return end
    if C_GuildInfo and type(C_GuildInfo.GuildRoster) == "function" then
        pcall(C_GuildInfo.GuildRoster)
    elseif type(GuildRoster) == "function" then
        pcall(GuildRoster)
    end
end

--- Comprueba si el servidor restringe envíos públicos por SendChatMessage.
function Util.IsChatOutputRestricted()
    if C_ChatInfo and type(C_ChatInfo.AreOutgoingAddonChatMessagesRestricted) == "function" then
        local ok, restricted = pcall(C_ChatInfo.AreOutgoingAddonChatMessagesRestricted)
        if ok and not Util.IsSecret(restricted) and restricted == true then
            return true
        end
    end
    return false
end

--- Envía mensaje público a Raid/RW solo si está permitido y habilitado; nunca provoca error.
function Util.SafeRaidChat(text, preferRW)
    if type(text) ~= "string" or text == "" then return false end
    if Util.IsChatOutputRestricted() then return false end
    local sendFn = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if type(sendFn) ~= "function" then return false end

    local channel = "RAID"
    if preferRW and (UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")) then
        channel = "RAID_WARNING"
    elseif not (IsInRaid and IsInRaid()) then
        if IsInGroup and IsInGroup() then
            channel = "PARTY"
        else
            return false
        end
    end

    local ok = pcall(sendFn, text, channel)
    return ok
end

--- Impresión formateada en la ventana de chat local.
function Util.Print(msg, r, g, b)
    if not DEFAULT_CHAT_FRAME then return end
    local prefix = (ns.L and ns.L.CHAT_PREFIX) or "|cff9d6bff[LegionDKP]|r "
    DEFAULT_CHAT_FRAME:AddMessage(prefix .. tostring(msg), r or 0.92, g or 0.89, b or 0.82)
end

--- Reproduce un sonido de forma segura si las preferencias locales lo permiten.
function Util.PlaySoundSafe(soundKitKey)
    local charCfg = ns.Database and ns.Database.GetCharConfig and ns.Database.GetCharConfig()
    if charCfg and charCfg.soundEnabled == false then return end
    if type(PlaySound) ~= "function" or not SOUNDKIT then return end
    local id = SOUNDKIT[soundKitKey]
    if id then pcall(PlaySound, id, "Master") end
end

--- Redondeo configurable: "FLOOR", "ROUND", "CEIL".
function Util.Round(value, mode)
    local n = tonumber(value) or 0
    if mode == "CEIL" then
        return ceil(n)
    elseif mode == "ROUND" then
        return floor(n + 0.5)
    end
    return floor(n)
end

--- Restringe un número dentro de [low, high].
function Util.Clamp(value, low, high)
    local n = tonumber(value)
    if not n or n ~= n then return low end
    return max(low, min(high, n))
end

--- Formatea segundos como MM:SS.
function Util.FormatCountdown(seconds)
    local s = max(0, ceil(tonumber(seconds) or 0))
    local m = floor(s / 60)
    local rem = s % 60
    if m > 0 then
        return string.format("%d:%02d", m, rem)
    end
    return string.format("%ds", rem)
end

--- Formatea timestamp Unix a fecha legible.
function Util.FormatDate(ts)
    ts = tonumber(ts)
    if not ts or ts <= 0 then return ns.L.NEVER end
    return date("%d/%m/%Y %H:%M", ts)
end

--- Formatea tiempo relativo humano localizado.
function Util.RelativeTime(ts)
    ts = tonumber(ts)
    if not ts or ts <= 0 then return ns.L.NEVER end
    local diff = max(0, time() - ts)
    if diff < 60 then return string.format(ns.L.AGO_SEC, diff) end
    if diff < 3600 then return string.format(ns.L.AGO_MIN, floor(diff / 60)) end
    if diff < 86400 then return string.format(ns.L.AGO_HOUR, floor(diff / 3600)) end
    return string.format(ns.L.AGO_DAY, floor(diff / 86400))
end

--- Copia profunda de tablas simples.
function Util.DeepCopy(src, seen)
    if type(src) ~= "table" then return src end
    seen = seen or {}
    if seen[src] then return seen[src] end
    local dst = {}
    seen[src] = dst
    for k, v in pairs(src) do
        dst[Util.DeepCopy(k, seen)] = Util.DeepCopy(v, seen)
    end
    return dst
end

--- Escapa una celda para CSV estándar.
function Util.EscapeCSV(val)
    local s = tostring(val or "")
    if s:find('[,"\n\r]') then
        s = '"' .. s:gsub('"', '""') .. '"'
    end
    return s
end

--- Hash determinista sin operadores bitwise (compatible Lua 5.1 estricto).
function Util.HashString(str)
    str = tostring(str or "")
    local h = 5381
    for i = 1, #str do
        h = (h * 33 + str:byte(i)) % 4294967296
    end
    return string.format("%08x", h)
end

--- Divide una cadena por un separador literal (sin regex).
function Util.Split(str, sep)
    local out = {}
    if type(str) ~= "string" then return out end
    local start = 1
    local len = #sep
    while true do
        local pos = str:find(sep, start, true)
        if not pos then
            out[#out + 1] = str:sub(start)
            break
        end
        out[#out + 1] = str:sub(start, pos - 1)
        start = pos + len
    end
    return out
end

--- Obtiene la especialización ("MS", "OS", "FREE") de una transacción de botín.
function Util.GetLedgerSpecType(tx)
    if not tx then return nil end
    if tx.meta and tx.meta.specType then
        return tx.meta.specType
    end
    if tx.kind == ns.TX_KINDS.LOOT and type(tx.reason) == "string" then
        if tx.reason:find("(OS)", 1, true) then
            return ns.SPEC_TYPES.OS
        elseif tx.reason:find("(MS)", 1, true) then
            return ns.SPEC_TYPES.MS
        elseif tx.reason:find("(0 DKP)", 1, true) then
            return ns.SPEC_TYPES.FREE
        end
    end
    return nil
end

--- Traduce el estado de resolución de un objeto sin ganador (Desencantado / Basura / Sin Pujas).
function Util.GetLedgerOutcomeText(outcome, reverted)
    local hex = (ns.GUI and ns.GUI.Theme and ns.GUI.Theme.HEX) or {}
    local label, colHex
    if outcome == "DISENCHANT" then
        label = ns.L.LEDGER_OUTCOME_DE
        colHex = hex.VIOLET or "9d6bff"
    elseif outcome == "TRASH" then
        label = ns.L.LEDGER_OUTCOME_TRASH
        colHex = hex.AMBER or "f0a030"
    elseif outcome == "UNSOLD" then
        label = ns.L.LEDGER_OUTCOME_UNSOLD
        colHex = "9990ac"
    else
        label = tostring(outcome or "")
        colHex = "9990ac"
    end
    if reverted then colHex = "777777" end
    return "|cff" .. colHex .. label .. "|r", label
end

--- Formatea la columna DKP / Spec / Destino de forma uniforme para el historial general y personal.
function Util.FormatLedgerAmount(tx, deltaOverride)
    if tx and tx.meta and tx.meta.outcome then
        local outStr = Util.GetLedgerOutcomeText(tx.meta.outcome, tx.reverted)
        return outStr
    end

    local hex = (ns.GUI and ns.GUI.Theme and ns.GUI.Theme.HEX) or {}
    local amt = tonumber((deltaOverride ~= nil) and deltaOverride or (tx and tx.amount)) or 0
    local reverted = tx and tx.reverted
    local amtTxt

    if tx and tx.kind == ns.TX_KINDS.DECAY then
        amtTxt = string.format("|cff%s-%d%%|r", reverted and "777777" or (hex.AMBER or "f0a030"), math.abs(amt))
    elseif amt > 0 then
        amtTxt = string.format("|cff%s+%d DKP|r", reverted and "777777" or (hex.GREEN or "5bd678"), amt)
    elseif amt < 0 then
        amtTxt = string.format("|cff%s%d DKP|r", reverted and "777777" or (hex.RED or "e05252"), amt)
    else
        amtTxt = string.format("|cff%s0 DKP|r", reverted and "777777" or "888888")
    end

    if tx and tx.kind == ns.TX_KINDS.LOOT then
        local spec = Util.GetLedgerSpecType(tx)
        if spec == ns.SPEC_TYPES.MS then
            amtTxt = amtTxt .. string.format(" |cff%s[%s]|r", reverted and "777777" or "ffdf38", ns.L.SPEC_TAG_MS)
        elseif spec == ns.SPEC_TYPES.OS then
            amtTxt = amtTxt .. string.format(" |cff%s[%s]|r", reverted and "777777" or (hex.CYAN or "56b4e9"), ns.L.SPEC_TAG_OS)
        elseif spec == ns.SPEC_TYPES.FREE then
            amtTxt = amtTxt .. string.format(" |cff%s[%s]|r", reverted and "777777" or (hex.GREEN or "5bd678"), ns.L.SPEC_TAG_FREE)
        end
    end

    return amtTxt
end
