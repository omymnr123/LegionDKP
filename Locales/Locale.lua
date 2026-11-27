-- Gestor dinámico de idioma (Auto / Español / English) con actualización instantánea en UI.
local ADDON, ns = ...

ns.Locales = ns.Locales or { esES = {}, enUS = {} }
local Locale = {}
ns.Locale = Locale

local refreshCallbacks = {}

--- Devuelve el código de idioma efectivo ("esES" o "enUS").
function Locale.GetEffectiveCode()
    local charDB = LegionDKP_CharDB
    local pref = (type(charDB) == "table" and charDB.language) or "auto"
    if pref == "esES" or pref == "enUS" then
        return pref
    end
    local client = (type(GetLocale) == "function" and GetLocale()) or "enUS"
    if client == "esES" or client == "esMX" then
        return "esES"
    end
    return "enUS"
end

--- Devuelve la preferencia guardada ("auto", "esES", "enUS").
function Locale.GetPreference()
    local charDB = LegionDKP_CharDB
    return (type(charDB) == "table" and charDB.language) or "auto"
end

--- Tabla proxy ns.L que siempre resuelve al idioma activo al vuelo.
ns.L = setmetatable({}, {
    __index = function(_, key)
        local code = Locale.GetEffectiveCode()
        local tbl = ns.Locales[code] or ns.Locales.enUS
        local val = tbl and tbl[key]
        if val ~= nil then return val end
        val = ns.Locales.enUS and ns.Locales.enUS[key]
        if val ~= nil then return val end
        val = ns.Locales.esES and ns.Locales.esES[key]
        if val ~= nil then return val end
        return tostring(key)
    end,
})

function ns.F(key, ...)
    return string.format(ns.L[key], ...)
end

--- Registra un callback que actualiza textos estáticos de UI al cambiar el idioma.
function Locale.OnChanged(fn)
    if type(fn) == "function" then
        refreshCallbacks[#refreshCallbacks + 1] = fn
    end
end

--- Cambia el idioma en vivo y refresca todas las interfaces abiertas sin /reload.
function Locale.SetLanguage(langCode)
    if langCode ~= "auto" and langCode ~= "esES" and langCode ~= "enUS" then
        langCode = "auto"
    end
    if type(LegionDKP_CharDB) ~= "table" then LegionDKP_CharDB = {} end
    LegionDKP_CharDB.language = langCode

    for i = 1, #refreshCallbacks do
        pcall(refreshCallbacks[i], Locale.GetEffectiveCode())
    end
    if ns.Database and ns.Database.Notify then
        ns.Database.Notify("LOCALE_CHANGED", Locale.GetEffectiveCode())
        ns.Database.Notify("DB_UPDATED")
    end
end
