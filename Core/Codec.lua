-- Serializador seguro para canales de addon (sin caracteres nulos ni saltos de línea).
-- Incluye codificador compacto de snapshots para sincronizar 100+ jugadores en pocos mensajes.
local ADDON, ns = ...

local Codec = {}
ns.Codec = Codec

local type, tostring, tonumber, pairs, ipairs = type, tostring, tonumber, pairs, ipairs
local concat = table.concat

-- Escapa caracteres problemáticos para Chat/AddonMessages y delimitadores del serializador
function Codec.Escape(str)
    str = tostring(str or "")
    return (str:gsub(".", function(ch)
        local b = ch:byte()
        if ch == "%" or ch == "|" or ch == "^" or ch == ";" or ch == "," or ch == "~"
            or ch == "=" or ch == ":" or ch == "{" or ch == "}" or b < 32 or b == 127 then
            return string.format("%%%02X", b)
        end
        return ch
    end))
end

function Codec.Unescape(str)
    if type(str) ~= "string" then return "" end
    return (str:gsub("%%(%x%x)", function(hex)
        return string.char(tonumber(hex, 16))
    end))
end

--- Serialización genérica de tipos Lua primitivos y tablas anidadas.
-- Usa formato prefijado: S:<esc> | N:<num> | B:1/0 | Z (nil) | T{k=v,...}
local function encodeValue(val, out)
    local t = type(val)
    if t == "nil" then
        out[#out + 1] = "Z"
    elseif t == "boolean" then
        out[#out + 1] = val and "B:1" or "B:0"
    elseif t == "number" then
        if val ~= val or val == math.huge or val == -math.huge then
            out[#out + 1] = "N:0"
        else
            out[#out + 1] = "N:" .. tostring(val)
        end
    elseif t == "string" then
        out[#out + 1] = "S:" .. Codec.Escape(val)
    elseif t == "table" then
        out[#out + 1] = "{"
        local first = true
        for k, v in pairs(val) do
            local kt = type(k)
            local vt = type(v)
            if (kt == "string" or kt == "number") and (vt == "string" or vt == "number" or vt == "boolean" or vt == "table") then
                if not first then out[#out + 1] = "," end
                first = false
                encodeValue(k, out)
                out[#out + 1] = "="
                encodeValue(v, out)
            end
        end
        out[#out + 1] = "}"
    else
        out[#out + 1] = "Z"
    end
end

function Codec.Serialize(val)
    local out = {}
    encodeValue(val, out)
    return concat(out)
end

local function parseValue(str, pos)
    local ch = str:sub(pos, pos)
    if ch == "{" then
        local tbl = {}
        pos = pos + 1
        if str:sub(pos, pos) == "}" then
            return tbl, pos + 1
        end
        while pos <= #str do
            local k, v
            k, pos = parseValue(str, pos)
            if str:sub(pos, pos) ~= "=" then
                return nil, #str + 1
            end
            pos = pos + 1
            v, pos = parseValue(str, pos)
            if k ~= nil then
                tbl[k] = v
            end
            local sep = str:sub(pos, pos)
            if sep == "," then
                pos = pos + 1
            elseif sep == "}" then
                return tbl, pos + 1
            else
                return nil, #str + 1
            end
        end
        return tbl, pos
    elseif ch == "Z" then
        return nil, pos + 1
    elseif ch == "B" and str:sub(pos + 1, pos + 1) == ":" then
        local flag = str:sub(pos + 2, pos + 2)
        return (flag == "1"), pos + 3
    elseif ch == "N" and str:sub(pos + 1, pos + 1) == ":" then
        local stop = str:find("[,}=]", pos + 2) or (#str + 1)
        local num = tonumber(str:sub(pos + 2, stop - 1))
        return num or 0, stop
    elseif ch == "S" and str:sub(pos + 1, pos + 1) == ":" then
        local stop = str:find("[,}=]", pos + 2) or (#str + 1)
        local text = Codec.Unescape(str:sub(pos + 2, stop - 1))
        return text, stop
    end
    return nil, #str + 1
end

function Codec.Deserialize(str)
    if type(str) ~= "string" or str == "" then return false, nil end
    local ok, val = pcall(function()
        local res = parseValue(str, 1)
        return res
    end)
    if not ok then return false, nil end
    return true, val
end

--- Codificador compacto de Roster para minimizar tráfico en raid.
-- Cada jugador: <escName>;<classCode>;<dkp>;<earned>;<spent>;<lastSeen>;<rankIdx>;<escNotes>
function Codec.EncodeRosterCompact(players)
    local rows = {}
    for name, p in pairs(players or {}) do
        local clsCode = ns.CLASS_TO_CODE[p.class or "UNKNOWN"] or "U"
        rows[#rows + 1] = concat({
            Codec.Escape(name),
            clsCode,
            tostring(p.dkp or 0),
            tostring(p.lifetimeEarned or 0),
            tostring(p.lifetimeSpent or 0),
            tostring(p.lastSeen or 0),
            tostring(p.rankIndex or 9),
            Codec.Escape(p.notes or ""),
        }, ";")
    end
    return concat(rows, ",")
end

function Codec.DecodeRosterCompact(encoded)
    local players = {}
    if type(encoded) ~= "string" or encoded == "" then return players end
    local records = ns.Util.Split(encoded, ",")
    for _, rec in ipairs(records) do
        if rec ~= "" then
            local f = ns.Util.Split(rec, ";")
            local name = ns.Util.NormalizeName(Codec.Unescape(f[1] or ""))
            if name then
                players[name] = {
                    name = name,
                    class = ns.CODE_TO_CLASS[f[2]] or "UNKNOWN",
                    dkp = tonumber(f[3]) or 0,
                    lifetimeEarned = tonumber(f[4]) or 0,
                    lifetimeSpent = tonumber(f[5]) or 0,
                    lastSeen = tonumber(f[6]) or 0,
                    rankIndex = tonumber(f[7]) or 9,
                    notes = f[8] and Codec.Unescape(f[8]) or "",
                }
            end
        end
    end
    return players
end
