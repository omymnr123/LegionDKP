-- Módulo de Exportación Completa (CSV Roster/Historial, TSV, JSON V2 íntegro, Backup V2) e Importación Total.
local ADDON, ns = ...

local ExportImport = {}
ns.ExportImport = ExportImport

local Util = ns.Util
local Codec = ns.Codec
local Database = ns.Database
local Security = ns.Security

local concat = table.concat
local pairs, ipairs, type, tonumber, tostring = pairs, ipairs, type, tonumber, tostring

--- Envuelve cadenas largas en líneas fijas para que el EditBox multilínea de WoW no sufra lag visual.
local function wrapLines(str, width)
    local out = {}
    local step = width or 180
    for i = 1, #str, step do
        out[#out + 1] = str:sub(i, i + step - 1)
    end
    return concat(out, "\n")
end

--- Exporta la tabla completa actual de jugadores a CSV.
function ExportImport.ExportCSV()
    local players = Database.GetSortedPlayers(nil, "dkp", false)
    local lines = { ns.L.CSV_HEADER }
    for _, p in ipairs(players) do
        lines[#lines + 1] = concat({
            Util.EscapeCSV(p.name),
            Util.EscapeCSV(Util.ClassDisplayName(p.class)),
            Util.EscapeCSV(p.rankName or ""),
            tostring(p.dkp or 0),
            tostring(p.lifetimeEarned or 0),
            tostring(p.lifetimeSpent or 0),
            Util.EscapeCSV(Util.FormatDate(p.lastSeen)),
            Util.EscapeCSV(p.notes or ""),
        }, ",")
    end
    return concat(lines, "\n")
end

--- Exporta TODO el historial completo de movimientos DKP (con jugadores afectados y detalles) a CSV.
function ExportImport.ExportHistoryCSV()
    local lines = { ns.L.CSV_HISTORY_HEADER }
    for _, tx in ipairs(Database.GetLedger()) do
        local dList = {}
        local names = {}
        for pName in pairs(tx.deltas or {}) do
            names[#names + 1] = pName
        end
        table.sort(names)
        for _, pName in ipairs(names) do
            local val = tonumber(tx.deltas[pName]) or 0
            dList[#dList + 1] = pName .. ":" .. (val >= 0 and ("+" .. val) or tostring(val))
        end

        lines[#lines + 1] = concat({
            Util.EscapeCSV(Util.FormatDate(tx.ts)),
            tostring(tx.rev or 0),
            Util.EscapeCSV(tx.id or ""),
            Util.EscapeCSV(tx.kind or ""),
            Util.EscapeCSV(tx.reason or ""),
            Util.EscapeCSV(tx.itemLink or ""),
            tostring(tx.amount or 0),
            Util.EscapeCSV(tx.actor or ""),
            tx.reverted and "SI" or "NO",
            Util.EscapeCSV(concat(dList, "; ")),
        }, ",")
    end
    return concat(lines, "\n")
end

--- Exporta a TSV (separado por tabuladores, ideal para pegar directo en Excel / Google Sheets).
function ExportImport.ExportTSV()
    local players = Database.GetSortedPlayers(nil, "dkp", false)
    local lines = { ns.L.TSV_HEADER }
    for _, p in ipairs(players) do
        lines[#lines + 1] = concat({
            p.name,
            Util.ClassDisplayName(p.class),
            p.rankName or "",
            tostring(p.dkp or 0),
            tostring(p.lifetimeEarned or 0),
            tostring(p.lifetimeSpent or 0),
            Util.FormatDate(p.lastSeen),
            (p.notes or ""):gsub("[\r\n\t]", " "),
        }, "\t")
    end
    return concat(lines, "\n")
end

-- =============================================================================
-- SERIALIZADOR Y PARSER JSON COMPLETO (SIN PÉRDIDA DE CAMPOS NI LÍMITE DE 50)
-- =============================================================================
local function escapeJSON(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\")
        :gsub('"', '\\"')
        :gsub("\n", "\\n")
        :gsub("\r", "\\r")
        :gsub("\t", "\\t")
    s = s:gsub("[%z\1-\31]", function(ch)
        return string.format("\\u%04x", ch:byte())
    end)
    return '"' .. s .. '"'
end

local function isArrayTable(t)
    local maxIdx = 0
    local count = 0
    for k in pairs(t) do
        if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then
            return false, 0
        end
        if k > maxIdx then maxIdx = k end
        count = count + 1
    end
    if count == 0 then return false, 0 end
    if maxIdx ~= count then return false, 0 end
    return true, count
end

local function encodeJSONValue(val, level, forceArray)
    local t = type(val)
    if t == "nil" then
        return "null"
    elseif t == "boolean" then
        return val and "true" or "false"
    elseif t == "number" then
        if val ~= val or val == math.huge or val == -math.huge then
            return "0"
        end
        return tostring(val)
    elseif t == "string" then
        return escapeJSON(val)
    elseif t == "table" then
        local pad = string.rep("  ", level)
        local padIn = string.rep("  ", level + 1)
        local isArr, arrLen = isArrayTable(val)
        if forceArray or isArr then
            local len = forceArray and #val or arrLen
            if len == 0 then return "[]" end
            local parts = {}
            for i = 1, len do
                parts[#parts + 1] = padIn .. encodeJSONValue(val[i], level + 1, false)
            end
            return "[\n" .. concat(parts, ",\n") .. "\n" .. pad .. "]"
        else
            local keys = {}
            for k, v in pairs(val) do
                if (type(k) == "string" or type(k) == "number")
                    and (type(v) == "string" or type(v) == "number" or type(v) == "boolean" or type(v) == "table") then
                    keys[#keys + 1] = k
                end
            end
            if #keys == 0 then return "{}" end
            table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
            local parts = {}
            for _, k in ipairs(keys) do
                parts[#parts + 1] = padIn .. escapeJSON(tostring(k)) .. ": " .. encodeJSONValue(val[k], level + 1, false)
            end
            return "{\n" .. concat(parts, ",\n") .. "\n" .. pad .. "}"
        end
    end
    return "null"
end

--- Exporta el estado EXACTO y completo (100% de jugadores, historial íntegro, config, banquillo y sesión) a JSON.
function ExportImport.ExportJSON()
    local snap = Database.BuildFullBackup()
    local playersArr = Database.GetSortedPlayers(nil, "dkp", false)
    local pExport = {}
    for _, p in ipairs(playersArr) do
        pExport[#pExport + 1] = {
            name = p.name,
            class = p.class or "UNKNOWN",
            rankName = p.rankName or "",
            rankIndex = p.rankIndex or 9,
            dkp = p.dkp or 0,
            lifetimeEarned = p.lifetimeEarned or 0,
            lifetimeSpent = p.lifetimeSpent or 0,
            lastSeen = p.lastSeen or 0,
            notes = p.notes or "",
        }
    end

    local lExport = {}
    for _, tx in ipairs(snap.ledger or {}) do
        lExport[#lExport + 1] = Util.DeepCopy(tx)
    end

    local cfg = snap.config or Database.GetConfig()
    return concat({
        "{",
        '  "format": ' .. escapeJSON("LEGIONDKP_FULL_JSON_V2") .. ",",
        '  "formatVersion": 2,',
        '  "schemaVersion": ' .. tostring(snap.schemaVersion or ns.SCHEMA_VERSION) .. ",",
        '  "addonVersion": ' .. escapeJSON(ns.VERSION) .. ",",
        '  "guild": ' .. escapeJSON(cfg.guildName) .. ",",
        '  "revision": ' .. tostring(snap.revision or 0) .. ",",
        '  "exportedAt": ' .. tostring(snap.exportedAt or time()) .. ",",
        '  "exportedDate": ' .. escapeJSON(snap.exportedDate or "") .. ",",
        '  "exportedBy": ' .. escapeJSON(snap.exportedBy or "") .. ",",
        '  "lastSyncAt": ' .. tostring(snap.lastSyncAt or 0) .. ",",
        '  "lastModifiedBy": ' .. escapeJSON(snap.lastModifiedBy or "") .. ",",
        '  "lastDecayAt": ' .. tostring(snap.lastDecayAt or 0) .. ",",
        '  "guildAutoLoaded": ' .. (snap.guildAutoLoaded and "true" or "false") .. ",",
        '  "checksum": ' .. escapeJSON(snap.checksum or "") .. ",",
        '  "config": ' .. encodeJSONValue(cfg, 1, false) .. ",",
        '  "session": ' .. encodeJSONValue(snap.session or {}, 1, false) .. ",",
        '  "bench": ' .. encodeJSONValue(snap.bench or {}, 1, false) .. ",",
        '  "players": ' .. encodeJSONValue(pExport, 1, true) .. ",",
        '  "ledger": ' .. encodeJSONValue(lExport, 1, true),
        "}",
    }, "\n")
end

--- Decodifica cadenas JSON (para importar copias JSON completas de respaldo).
local function codepointToUTF8(cp)
    if cp < 0x80 then
        return string.char(cp)
    elseif cp < 0x800 then
        local b1 = 0xC0 + math.floor(cp / 64)
        local b2 = 0x80 + (cp % 64)
        return string.char(b1, b2)
    else
        local b1 = 0xE0 + math.floor(cp / 4096)
        local b2 = 0x80 + (math.floor(cp / 64) % 64)
        local b3 = 0x80 + (cp % 64)
        return string.char(b1, b2, b3)
    end
end

local function decodeJSON(str)
    if type(str) ~= "string" then return false, nil end
    local pos, len = 1, #str

    local function skipWS()
        local _, nextPos = str:find("^[ \t\r\n]+", pos)
        if nextPos then pos = nextPos + 1 end
    end

    local parseVal

    local function parseString()
        pos = pos + 1 -- saltar '"'
        local out = {}
        while pos <= len do
            local b = str:byte(pos)
            if b == 34 then -- '"'
                pos = pos + 1
                return concat(out)
            elseif b == 92 then -- '\'
                local esc = str:sub(pos + 1, pos + 1)
                if esc == '"' or esc == "\\" or esc == "/" then
                    out[#out + 1] = esc; pos = pos + 2
                elseif esc == "b" then
                    out[#out + 1] = "\b"; pos = pos + 2
                elseif esc == "f" then
                    out[#out + 1] = "\f"; pos = pos + 2
                elseif esc == "n" then
                    out[#out + 1] = "\n"; pos = pos + 2
                elseif esc == "r" then
                    out[#out + 1] = "\r"; pos = pos + 2
                elseif esc == "t" then
                    out[#out + 1] = "\t"; pos = pos + 2
                elseif esc == "u" then
                    local hex = str:sub(pos + 2, pos + 5)
                    local cp = tonumber(hex, 16)
                    if not cp then error("bad unicode escape") end
                    out[#out + 1] = codepointToUTF8(cp)
                    pos = pos + 6
                else
                    out[#out + 1] = esc; pos = pos + 2
                end
            else
                local nxt = str:find('[\\"]', pos)
                if not nxt then error("unterminated string") end
                if nxt > pos then
                    out[#out + 1] = str:sub(pos, nxt - 1)
                    pos = nxt
                end
            end
        end
        error("unterminated string")
    end

    local function parseArray()
        pos = pos + 1 -- '['
        local arr = {}
        skipWS()
        if str:sub(pos, pos) == "]" then
            pos = pos + 1
            return arr
        end
        while pos <= len do
            arr[#arr + 1] = parseVal()
            skipWS()
            local sep = str:sub(pos, pos)
            if sep == "," then
                pos = pos + 1
            elseif sep == "]" then
                pos = pos + 1
                return arr
            else
                error("expected ',' or ']'")
            end
        end
        error("unterminated array")
    end

    local function parseObject()
        pos = pos + 1 -- '{'
        local obj = {}
        skipWS()
        if str:sub(pos, pos) == "}" then
            pos = pos + 1
            return obj
        end
        while pos <= len do
            skipWS()
            if str:sub(pos, pos) ~= '"' then error("expected key string") end
            local key = parseString()
            skipWS()
            if str:sub(pos, pos) ~= ":" then error("expected ':'") end
            pos = pos + 1
            local val = parseVal()
            obj[key] = val
            skipWS()
            local sep = str:sub(pos, pos)
            if sep == "," then
                pos = pos + 1
            elseif sep == "}" then
                pos = pos + 1
                return obj
            else
                error("expected ',' or '}'")
            end
        end
        error("unterminated object")
    end

    parseVal = function()
        skipWS()
        local ch = str:sub(pos, pos)
        if ch == '"' then
            return parseString()
        elseif ch == "{" then
            return parseObject()
        elseif ch == "[" then
            return parseArray()
        elseif str:sub(pos, pos + 3) == "true" then
            pos = pos + 4
            return true
        elseif str:sub(pos, pos + 4) == "false" then
            pos = pos + 5
            return false
        elseif str:sub(pos, pos + 3) == "null" then
            pos = pos + 4
            return nil
        else
            local numStr = str:match("^-?%d+%.?%d*[eE]?[%+%-]?%d*", pos)
            local numVal = numStr and tonumber(numStr)
            if numVal == nil then error("unexpected token") end
            pos = pos + #numStr
            return numVal
        end
    end

    local ok, res = pcall(function()
        local val = parseVal()
        skipWS()
        return val
    end)
    if not ok or type(res) ~= "table" then
        return false, nil
    end
    return true, res
end

--- Exporta un respaldo serializado íntegro V2 con el estado EXACTO de toda la BD.
function ExportImport.ExportBackup()
    local snap = Database.BuildFullBackup()
    return "LDS_BACKUP_V2:\n" .. wrapLines(Codec.Serialize(snap), 180)
end

local function normalizeImportedJSON(rawObj)
    if type(rawObj) ~= "table" or type(rawObj.players) ~= "table" then
        return nil
    end
    local playersMap = {}
    local isArr, len = isArrayTable(rawObj.players)
    if isArr or #rawObj.players > 0 then
        for i = 1, (#rawObj.players > 0 and #rawObj.players or len) do
            local p = rawObj.players[i]
            if type(p) == "table" and p.name then
                local norm = Util.NormalizeName(p.name)
                if norm then
                    playersMap[norm] = {
                        name = norm,
                        class = p.class or "UNKNOWN",
                        rankName = p.rankName or p.rank or "",
                        rankIndex = tonumber(p.rankIndex) or 9,
                        dkp = tonumber(p.dkp) or 0,
                        lifetimeEarned = tonumber(p.lifetimeEarned or p.earned) or 0,
                        lifetimeSpent = tonumber(p.lifetimeSpent or p.spent) or 0,
                        lastSeen = tonumber(p.lastSeen) or 0,
                        notes = type(p.notes) == "string" and p.notes or "",
                    }
                end
            end
        end
    else
        for k, p in pairs(rawObj.players) do
            if type(p) == "table" then
                local norm = Util.NormalizeName(p.name or k)
                if norm then
                    playersMap[norm] = Util.DeepCopy(p)
                    playersMap[norm].name = norm
                end
            end
        end
    end

    local srcLedger = type(rawObj.ledger) == "table" and rawObj.ledger or rawObj.recentLedger
    local cleanLedger = {}
    if type(srcLedger) == "table" then
        for _, tx in ipairs(srcLedger) do
            if type(tx) == "table" and tx.id then
                cleanLedger[#cleanLedger + 1] = Util.DeepCopy(tx)
            end
        end
    end

    return {
        formatVersion = 2,
        schemaVersion = tonumber(rawObj.schemaVersion) or ns.SCHEMA_VERSION,
        revision = tonumber(rawObj.revision) or 0,
        lastSyncAt = tonumber(rawObj.lastSyncAt) or 0,
        lastModifiedBy = type(rawObj.lastModifiedBy) == "string" and rawObj.lastModifiedBy or "",
        lastDecayAt = tonumber(rawObj.lastDecayAt) or 0,
        guildAutoLoaded = rawObj.guildAutoLoaded == true,
        config = type(rawObj.config) == "table" and Util.DeepCopy(rawObj.config) or nil,
        session = type(rawObj.session) == "table" and Util.DeepCopy(rawObj.session) or nil,
        bench = type(rawObj.bench) == "table" and Util.DeepCopy(rawObj.bench) or {},
        players = playersMap,
        ledger = cleanLedger,
    }
end

--- Previsualiza importación de LDS_BACKUP_V2, LDS_BACKUP_V1, JSON completo o CSV ("Nombre,DKP[,Clase]").
function ExportImport.PreviewImport(rawText)
    if type(rawText) ~= "string" then return false, ns.L.IMP_EMPTY_TEXT end
    local cleanRaw = rawText:gsub("^\239\187\191", "")
    local trimmed = cleanRaw:match("^%s*(.-)%s*$") or ""
    if trimmed == "" then return false, ns.L.IMP_NO_DATA end

    if trimmed:sub(1, 14) == "LDS_BACKUP_V2:" then
        local payload = trimmed:sub(15):gsub("[\r\n]", "")
        local ok, snap = Codec.Deserialize(payload)
        if not ok or type(snap) ~= "table" or (not snap.players and not snap.rosterCompact) then
            return false, ns.L.IMP_BAD_BACKUP
        end
        local playersTbl = snap.players or Codec.DecodeRosterCompact(snap.rosterCompact)
        local count = 0
        for _ in pairs(playersTbl or {}) do count = count + 1 end
        local ledgerCount = type(snap.ledger) == "table" and #snap.ledger or 0
        return true, {
            mode = "BACKUP",
            snapshot = snap,
            count = count,
            ledgerCount = ledgerCount,
            revision = snap.revision or 0,
            summary = string.format(ns.L.IMP_VALID_FULL_BACKUP, count, ledgerCount, snap.revision or 0),
        }
    end

    if trimmed:sub(1, 14) == "LDS_BACKUP_V1:" then
        local payload = trimmed:sub(15):gsub("[\r\n]", "")
        local ok, snap = Codec.Deserialize(payload)
        if not ok or type(snap) ~= "table" or (not snap.rosterCompact and not snap.players) then
            return false, ns.L.IMP_BAD_BACKUP
        end
        local playersTbl = snap.rosterCompact and Codec.DecodeRosterCompact(snap.rosterCompact) or snap.players
        local count = 0
        for _ in pairs(playersTbl or {}) do count = count + 1 end
        local ledgerCount = type(snap.ledger) == "table" and #snap.ledger or 0
        return true, {
            mode = "BACKUP",
            snapshot = snap,
            count = count,
            ledgerCount = ledgerCount,
            revision = snap.revision or 0,
            summary = string.format(ns.L.IMP_VALID_FULL_BACKUP, count, ledgerCount, snap.revision or 0),
        }
    end

    if trimmed:sub(1, 1) == "{" then
        local ok, obj = decodeJSON(trimmed)
        local snap = ok and normalizeImportedJSON(obj) or nil
        if not snap then
            return false, ns.L.IMP_BAD_JSON
        end
        local count = 0
        for _ in pairs(snap.players or {}) do count = count + 1 end
        local ledgerCount = #(snap.ledger or {})
        return true, {
            mode = "BACKUP",
            snapshot = snap,
            count = count,
            ledgerCount = ledgerCount,
            revision = snap.revision or 0,
            summary = string.format(ns.L.IMP_VALID_FULL_BACKUP, count, ledgerCount, snap.revision or 0),
        }
    end

    -- Importación CSV / líneas: Nombre,DKP[,Clase] o Nombre;DKP o Nombre\tDKP
    local entries = {}
    local updates, creates = 0, 0
    local existing = Database.GetPlayers()

    for line in trimmed:gmatch("[^\r\n]+") do
        local clean = line:match("^%s*(.-)%s*$")
        local low = clean:lower()
        if clean ~= "" and not (low:match("^nombre[,;\t]") or low:match("^name[,;\t]")) then
            local cols = clean:find("\t") and Util.Split(clean, "\t")
                or (clean:find(";") and Util.Split(clean, ";") or Util.Split(clean, ","))
            local rawName = (cols[1] or ""):gsub('^"(.-)"$', "%1")
            local norm = Util.NormalizeName(rawName)
            local dkpVal = tonumber((cols[2] or ""):gsub('^"(.-)"$', "%1"):match("^%s*(.-)%s*$"))
            local rawCls = (cols[3] or ""):gsub('^"(.-)"$', "%1"):match("^%s*(.-)%s*$"):upper()
            local cls = ns.CLASS_COLORS_FALLBACK[rawCls] and rawCls or nil

            if norm and dkpVal then
                local cur = existing[norm]
                if cur then updates = updates + 1 else creates = creates + 1 end
                entries[#entries + 1] = {
                    name = norm,
                    dkp = Util.Round(dkpVal, "ROUND"),
                    before = cur and (cur.dkp or 0) or 0,
                    class = cls,
                }
            end
        end
    end

    if #entries == 0 then
        return false, ns.L.IMP_NO_LINES
    end

    return true, {
        mode = "CSV",
        entries = entries,
        count = #entries,
        updates = updates,
        creates = creates,
        summary = string.format(ns.L.IMP_CSV_PREVIEW, #entries, creates, updates),
    }
end

--- Ejecuta la importación validada (con registro en historial y sincronización).
function ExportImport.ExecuteImport(preview)
    if type(preview) ~= "table" then return false, ns.L.IMP_BAD_PREVIEW end
    local okAuth, errMsg
    if preview.mode == "BACKUP" then
        okAuth, errMsg = Security.IsGuildOfficer()
    else
        okAuth, errMsg = Security.IsOfficer()
    end
    if not okAuth then return false, errMsg end

    if preview.mode == "BACKUP" then
        local ok = Database.ApplySnapshot(preview.snapshot, Util.GetMyName(), true)
        if not ok then return false, ns.L.IMP_RESTORE_ERR end
        Database.BumpRevision(Util.GetMyName())
        ns.Comms.BroadcastFullSync(nil, nil, true)
        return true, ns.L.IMP_RESTORE_OK
    elseif preview.mode == "CSV" then
        local deltas = {}
        for _, item in ipairs(preview.entries) do
            Database.EnsurePlayer(item.name, item.class)
            local diff = item.dkp - item.before
            if diff ~= 0 then
                deltas[item.name] = diff
            end
        end
        if next(deltas) == nil then
            return true, ns.L.IMP_NO_CHANGES
        end
        return ns.DKP.ExecuteTransaction(ns.TX_KINDS.IMPORT, deltas,
            string.format(ns.L.REASON_IMPORT_CSV, preview.count), nil, 0)
    end
    return false, ns.L.IMP_UNKNOWN_MODE
end

--- Guarda un backup diario exacto completo en LegionDKP_Backups (SavedVariables, listo para ExtraerBackups.bat).
function ExportImport.SaveDailyBackup(note)
    local okAuth, errMsg = Security.IsGuildOfficer()
    if not okAuth then
        return false, errMsg or ns.L.ERR_BACKUP_OFFICER_ONLY
    end
    local snap = Database.BuildFullBackup()
    local playerCount = 0
    for _ in pairs(snap.players or {}) do playerCount = playerCount + 1 end
    local ledgerCount = #(snap.ledger or {})
    local now = snap.exportedAt or time()
    local cfg = snap.config or Database.GetConfig()

    local entry = {
        id = string.format("bkp_%d_%d", now, snap.revision or 0),
        createdAt = now,
        dateStr = date("%d/%m/%Y %H:%M:%S", now),
        dateFile = date("%Y-%m-%d_%H-%M-%S", now),
        createdBy = snap.exportedBy or Util.GetMyName() or ns.L.SYSTEM_GENERIC,
        guild = cfg.guildName or ns.L.GUILD_DEFAULT,
        revision = snap.revision or 0,
        playerCount = playerCount,
        ledgerCount = ledgerCount,
        checksum = snap.checksum or "",
        note = type(note) == "string" and note or "",
        json = ExportImport.ExportJSON(),
        backupText = "LDS_BACKUP_V2:" .. Codec.Serialize(snap),
        snapshot = snap,
    }

    Database.SaveBackupEntry(entry)
    Database.Notify("BACKUPS_UPDATED", entry)
    return true, entry
end

--- Devuelve datos preparados desde Interface\AddOns\LegionDKP\Backups\ImportarBackup.lua (si existe tras /reload).
function ExportImport.GetFileImport()
    local f = _G and _G.LegionDKP_FileImport
    if type(f) == "table" and type(f.content) == "string" and f.content:match("%S") then
        return f
    end
    return nil
end

function ExportImport.ClearFileImport()
    if _G then
        _G.LegionDKP_FileImport = nil
    end
end
