-- ===========================================================================
-- WarmemeLoot - nucleo
-- Gestor de botin de jefe para maestro despojador en bandas random:
-- captura los drops, los deja pendientes y permite repartirlos al final
-- con tiradas MS / OS / libre y control de entrega.
-- Cliente 3.3.5a (Interface 30300), locale esES. Sin dependencias.
-- ===========================================================================
WarmemeLoot = WarmemeLoot or {}
local WL = WarmemeLoot

WL.VERSION = "0.4.0"
WL.DATA_VERSION = 1
WL.PREFIJO = "|cff3fc18eWarmemeLoot|r "
WL.MAX_HISTORY = 500
WL.TRADE_WINDOW = 7200   -- 2 horas de ventana de intercambio en WotLK
WL.MAX_LIST = 120        -- filas maximas que se dibujan en cada lista

-- Sincronizacion con el maestro despojador (modo observador)
WL.SYNC_TOP = string.char(5)  -- separador de campos de nivel superior
WL.SYNC_FS = string.char(1)   -- separador de campos de registro / cabecera
WL.SYNC_RS = string.char(2)   -- separador de registros
WL.SYNC_GS = string.char(3)   -- separador de listas
WL.SYNC_KV = string.char(4)   -- separador clave/valor
WL.SYNC_CHUNK = 200           -- bytes utiles por mensaje aditivo (cabecera + trozo <= 255)
WL.SYNC_MAX_CHUNKS = 250
WL.SYNC_HISTORY = 40          -- ultimas entregas que se sincronizan

local floor = math.floor
local tinsert = table.insert
local tremove = table.remove

function WL.Print(msg)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage(WL.PREFIJO .. tostring(msg), 1, 1, 1)
    end
end

-- ---------------------------------------------------------------------------
-- Base de datos (SavedVariables)
-- ---------------------------------------------------------------------------
local function clamp(n, min, max)
    n = tonumber(n) or min
    if n < min then return min end
    if n > max then return max end
    return n
end
WL.Clamp = clamp

local function backfill(db)
    db.dataVersion = WL.DATA_VERSION
    if type(db.pending) ~= "table" then db.pending = {} end
    if type(db.history) ~= "table" then db.history = {} end
    if type(db.minQuality) ~= "number" then db.minQuality = 3 end
    db.minQuality = clamp(db.minQuality, 0, 5)
    if type(db.rollSeconds) ~= "number" then db.rollSeconds = 30 end
    db.rollSeconds = clamp(db.rollSeconds, 10, 120)
    if db.capture == nil then db.capture = true end
    if db.sound == nil then db.sound = true end
    if db.showMinimap == nil then db.showMinimap = true end
    if type(db.ms) ~= "table" then db.ms = {} end
    if db.requireMS == nil then db.requireMS = false end
    if type(db.minimapAngle) ~= "number" then db.minimapAngle = 220 end
    if type(db.winPos) ~= "table" then db.winPos = nil end

    -- Reparar entradas pendientes y cancelar tiradas que quedaron a medias.
    for i = #db.pending, 1, -1 do
        local e = db.pending[i]
        if type(e) ~= "table" or not e.id then
            tremove(db.pending, i)
        else
            if type(e.rolls) ~= "table" then e.rolls = {} end
            if e.state == "rolling" then
                e.state = "open"
                e.mode = nil
                e.rolls = {}
                e.rollDeadline = nil
                e.rollStarted = nil
                e.rollTie = false
                e.allowed = nil
            end
            if e.state ~= "open" and e.state ~= "won" then e.state = "open" end
            if not e.tradeEnd and e.t then e.tradeEnd = e.t + WL.TRADE_WINDOW end
            if type(e.boss) ~= "string" or e.boss == "" then e.boss = "Desconocido" end
            if type(e.zone) ~= "string" then e.zone = "" end
        end
    end
end

function WL.InitDB()
    WarmemeLootDB = WarmemeLootDB or {}
    local db = WarmemeLootDB
    backfill(db)
    WL.db = db
    return db
end

-- ---------------------------------------------------------------------------
-- Utilidades de objetos, clases y grupo
-- ---------------------------------------------------------------------------
function WL.ItemID(linkOrId)
    if type(linkOrId) == "number" then return linkOrId end
    if type(linkOrId) ~= "string" then return nil end
    return tonumber(linkOrId:match("item:(%d+)")) or tonumber(linkOrId:match("^%s*(%d+)%s*$"))
end

function WL.ColorHex(r, g, b)
    return string.format("%02x%02x%02x",
        floor((tonumber(r) or 1) * 255 + 0.5),
        floor((tonumber(g) or 1) * 255 + 0.5),
        floor((tonumber(b) or 1) * 255 + 0.5))
end

function WL.Colorize(text, r, g, b)
    return "|cff" .. WL.ColorHex(r, g, b) .. tostring(text) .. "|r"
end

function WL.QualityColor(quality)
    local ok, r, g, b = pcall(GetItemQualityColor, tonumber(quality) or 1)
    if ok and type(r) == "number" then return r, g, b end
    return 1, 1, 1
end

function WL.QualityText(quality)
    local nombres = { [0] = "Grey", [1] = "White", [2] = "Green", [3] = "Blue", [4] = "Epic", [5] = "Legendary" }
    return nombres[tonumber(quality) or 1] or "?"
end

function WL.ClassColor(classToken)
    local c = classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

function WL.Me()
    return UnitName("player") or ""
end

function WL.InRaid()
    return GetNumRaidMembers() > 0
end

function WL.InGroup()
    return GetNumRaidMembers() > 0 or GetNumPartyMembers() > 0
end

function WL.GroupChan()
    if GetNumRaidMembers() > 0 then return "RAID" end
    if GetNumPartyMembers() > 0 then return "PARTY" end
    return "SAY"
end

function WL.WarnChan()
    if GetNumRaidMembers() > 0 and (IsRaidLeader() or IsRaidOfficer()) then
        return "RAID_WARNING"
    end
    return WL.GroupChan()
end

function WL.LootMasterName()
    local method, pidx, ridx = GetLootMethod()
    if method ~= "master" then return nil end
    if ridx and ridx > 0 then
        local name = GetRaidRosterInfo(ridx)
        return name
    end
    if pidx == 0 then return WL.Me() end
    if pidx then return UnitName("party" .. pidx) end
end

-- True si podemos capturar botin: sin grupo siempre; en grupo solo si somos
-- el maestro despojador. No consulta GetLootMethod si no estamos en grupo.
function WL.EsMaestroDespojador()
    if not WL.InGroup() then return true end
    local ml = WL.LootMasterName()
    if not ml then return false end
    return WL.PlayerKey(ml) == WL.PlayerKey(WL.Me())
end

-- True si estamos en grupo pero no somos el maestro despojador: el panel
-- muestra los datos sincronizados por el ML en modo solo lectura.
function WL.IsViewer()
    if not WL.InGroup() then return false end
    return not WL.EsMaestroDespojador()
end

function WL.GetVisiblePending()
    if WL.IsViewer() then
        return (WL.remote and WL.remote.pending) or {}
    end
    return (WL.db and WL.db.pending) or {}
end

function WL.GetVisibleHistory()
    if WL.IsViewer() then
        return (WL.remote and WL.remote.history) or {}
    end
    return (WL.db and WL.db.history) or {}
end

function WL.GetRoster()
    local list = {}
    local n = GetNumRaidMembers()
    if n > 0 then
        for i = 1, n do
            local name, rank, subgroup, _, _, fileName = GetRaidRosterInfo(i)
            if name then
                list[#list + 1] = { name = name, rank = rank, group = subgroup, class = fileName }
            end
        end
    else
        local _, pclass = UnitClass("player")
        list[1] = { name = WL.Me(), rank = 0, group = 0, class = pclass }
        for i = 1, GetNumPartyMembers() do
            local unit = "party" .. i
            local name = UnitName(unit)
            local _, classToken = UnitClass(unit)
            if name then
                list[#list + 1] = { name = name, rank = 0, group = 0, class = classToken }
            end
        end
    end
    table.sort(list, function(a, b) return (a.name or "") < (b.name or "") end)
    return list
end

function WL.CleanName(name)
    if type(name) ~= "string" then return "" end
    return (name:match("^([^%-]+)") or name)
end

function WL.PlayerKey(name)
    return string.lower(WL.CleanName(name))
end

function WL.PlayerClass(name)
    if not name then return nil end
    local key = WL.PlayerKey(name)
    local n = GetNumRaidMembers()
    if n > 0 then
        for i = 1, n do
            local nm, _, _, _, _, fileName = GetRaidRosterInfo(i)
            if nm and WL.PlayerKey(nm) == key then return fileName end
        end
    else
        if WL.PlayerKey(UnitName("player") or "") == key then
            local _, c = UnitClass("player")
            return c
        end
        for i = 1, GetNumPartyMembers() do
            local unit = "party" .. i
            if WL.PlayerKey(UnitName(unit) or "") == key then
                local _, c = UnitClass(unit)
                return c
            end
        end
    end
    return nil
end

function WL.PlayerColored(name)
    local classToken = WL.PlayerClass(name)
    local r, g, b = WL.ClassColor(classToken)
    return WL.Colorize(WL.CleanName(name), r, g, b)
end

-- ---------------------------------------------------------------------------
-- Especializaciones principales (MS)
-- ---------------------------------------------------------------------------
local ACENTOS = {
    ["\195\161"] = "a", ["\195\160"] = "a", ["\195\164"] = "a", ["\195\162"] = "a", ["\195\129"] = "a", ["\195\128"] = "a", ["\195\132"] = "a", ["\195\130"] = "a",
    ["\195\169"] = "e", ["\195\168"] = "e", ["\195\171"] = "e", ["\195\170"] = "e", ["\195\137"] = "e", ["\195\136"] = "e", ["\195\139"] = "e", ["\195\138"] = "e",
    ["\195\173"] = "i", ["\195\172"] = "i", ["\195\175"] = "i", ["\195\174"] = "i", ["\195\141"] = "i", ["\195\140"] = "i", ["\195\143"] = "i", ["\195\142"] = "i",
    ["\195\179"] = "o", ["\195\178"] = "o", ["\195\182"] = "o", ["\195\180"] = "o", ["\195\147"] = "o", ["\195\146"] = "o", ["\195\150"] = "o", ["\195\148"] = "o",
    ["\195\186"] = "u", ["\195\185"] = "u", ["\195\188"] = "u", ["\195\187"] = "u", ["\195\154"] = "u", ["\195\153"] = "u", ["\195\156"] = "u", ["\195\155"] = "u",
    ["\195\177"] = "n", ["\195\145"] = "n", ["\195\167"] = "c", ["\195\135"] = "c", ["\195\189"] = "y", ["\195\157"] = "y",
}

function WL.Norm(s)
    if type(s) ~= "string" then return "" end
    s = string.lower(s)
    for k, v in pairs(ACENTOS) do s = string.gsub(s, k, v) end
    s = string.gsub(s, "[^%w]+", " ")
    return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

WL.SPECS = {
    WARRIOR = {
        { id = "WARRIOR_ARMS", nombre = "Arms", rol = "DPS", alias = { "arms", "arma", "armas" } },
        { id = "WARRIOR_FURY", nombre = "Fury", rol = "DPS", alias = { "fury", "furia" } },
        { id = "WARRIOR_PROT", nombre = "Protection", rol = "Tank", alias = { "protection", "prot", "tank", "tanque", "proteccion" } },
    },
    PALADIN = {
        { id = "PALADIN_HOLY", nombre = "Holy", rol = "Healer", alias = { "holy", "heal", "healer", "heals", "hpala", "hpal", "sagrado" } },
        { id = "PALADIN_PROT", nombre = "Protection", rol = "Tank", alias = { "protection", "prot", "tank", "tanque", "proteccion", "ppala" } },
        { id = "PALADIN_RET", nombre = "Retribution", rol = "DPS", alias = { "retribution", "ret", "retri", "rpala", "reprension" } },
    },
    HUNTER = {
        { id = "HUNTER_BM", nombre = "Beast Mastery", rol = "DPS", alias = { "beast mastery", "beast", "bm", "bestias" } },
        { id = "HUNTER_MM", nombre = "Marksmanship", rol = "DPS", alias = { "marksmanship", "marks", "mm", "punteria" } },
        { id = "HUNTER_SURV", nombre = "Survival", rol = "DPS", alias = { "survival", "surv", "supervivencia" } },
    },
    ROGUE = {
        { id = "ROGUE_ASSASSINATION", nombre = "Assassination", rol = "DPS", alias = { "assassination", "assa", "mutilate", "mutilacion", "asesinato" } },
        { id = "ROGUE_COMBAT", nombre = "Combat", rol = "DPS", alias = { "combat", "combate" } },
        { id = "ROGUE_SUBTLETY", nombre = "Subtlety", rol = "DPS", alias = { "subtlety", "sub", "sutileza" } },
    },
    PRIEST = {
        { id = "PRIEST_DISC", nombre = "Discipline", rol = "Healer", alias = { "discipline", "disc", "disciplina" } },
        { id = "PRIEST_HOLY", nombre = "Holy", rol = "Healer", alias = { "holy", "sagrado" } },
        { id = "PRIEST_SHADOW", nombre = "Shadow", rol = "DPS", alias = { "shadow", "spriest", "sombra" } },
    },
    DEATHKNIGHT = {
        { id = "DEATHKNIGHT_BLOOD", nombre = "Blood", rol = "Tank", alias = { "blood", "tank", "tanque", "bdk", "sangre" } },
        { id = "DEATHKNIGHT_FROST", nombre = "Frost", rol = "DPS", alias = { "frost", "fdk", "escarcha" } },
        { id = "DEATHKNIGHT_UNHOLY", nombre = "Unholy", rol = "DPS", alias = { "unholy", "uh", "profano" } },
    },
    SHAMAN = {
        { id = "SHAMAN_ELEMENTAL", nombre = "Elemental", rol = "DPS", alias = { "elemental", "ele", "elem" } },
        { id = "SHAMAN_ENHANCEMENT", nombre = "Enhancement", rol = "DPS", alias = { "enhancement", "enh", "melee", "mejora" } },
        { id = "SHAMAN_RESTORATION", nombre = "Restoration", rol = "Healer", alias = { "restoration", "resto", "heal", "healer", "heals", "rsham", "restauracion" } },
    },
    MAGE = {
        { id = "MAGE_ARCANE", nombre = "Arcane", rol = "DPS", alias = { "arcane", "arc", "arcano" } },
        { id = "MAGE_FIRE", nombre = "Fire", rol = "DPS", alias = { "fire", "fuego" } },
        { id = "MAGE_FROST", nombre = "Frost", rol = "DPS", alias = { "frost", "escarcha" } },
    },
    WARLOCK = {
        { id = "WARLOCK_AFFLICTION", nombre = "Affliction", rol = "DPS", alias = { "affliction", "affli", "aff", "afliccion" } },
        { id = "WARLOCK_DEMONOLOGY", nombre = "Demonology", rol = "DPS", alias = { "demonology", "demo", "demonologia" } },
        { id = "WARLOCK_DESTRUCTION", nombre = "Destruction", rol = "DPS", alias = { "destruction", "destro", "destruccion" } },
    },
    DRUID = {
        { id = "DRUID_BALANCE", nombre = "Balance", rol = "DPS", alias = { "balance", "boomkin", "boom", "boomie", "equilibrio" } },
        { id = "DRUID_FERAL_TANK", nombre = "Feral (Tank)", rol = "Tank", alias = { "feral tank", "feral tanque", "bear", "oso", "tank", "tanque" } },
        { id = "DRUID_FERAL_DPS", nombre = "Feral (DPS)", rol = "DPS", alias = { "feral dps", "feral", "cat", "gato", "kitty" } },
        { id = "DRUID_RESTORATION", nombre = "Restoration", rol = "Healer", alias = { "restoration", "resto", "heal", "healer", "heals", "rdruid", "restauracion" } },
    },
}

function WL.GetSpecs(classToken)
    return WL.SPECS[classToken] or {}
end

function WL.FindSpecById(id)
    if type(id) ~= "string" then return nil end
    for classToken, list in pairs(WL.SPECS) do
        for _, spec in ipairs(list) do
            if spec.id == id then return spec, classToken end
        end
    end
    return nil
end

function WL.ResolveSpecForClass(classToken, text)
    local list = WL.SPECS[classToken]
    if not list then return nil end
    local n = WL.Norm(text)
    if n == "" then return nil end
    for _, spec in ipairs(list) do
        if WL.Norm(spec.nombre) == n then return spec end
    end
    for _, spec in ipairs(list) do
        if spec.alias then
            for _, a in ipairs(spec.alias) do
                if WL.Norm(a) == n then return spec end
            end
        end
    end
    for _, spec in ipairs(list) do
        if string.find(WL.Norm(spec.nombre), n, 1, true) then return spec end
    end
    return nil
end

function WL.GetPlayerMS(name)
    local key = WL.PlayerKey(name)
    if WL.remote and WL.remote.ms then
        local ms = WL.remote.ms[key]
        if ms then return ms end
        if key ~= WL.PlayerKey(WL.Me()) then return nil end
        -- Para tu propia MS, usa la guardada localmente hasta el proximo snapshot
    end
    local db = WL.db
    if not db or not db.ms then return nil end
    return db.ms[key]
end

function WL.SetPlayerMS(name, classToken, spec, silent)
    if type(name) ~= "string" or name == "" or not spec then return end
    local key = WL.PlayerKey(name)
    if key == "" then return end
    classToken = classToken or WL.PlayerClass(name)
    local data = {
        specId = spec.id,
        nombre = spec.nombre,
        rol = spec.rol,
        clase = classToken,
        t = time(),
        display = WL.CleanName(name),
    }
    WL.db.ms[key] = data
    if WL.remote and WL.remote.ms and WL.IsViewer() then
        WL.remote.ms[key] = data
    end
    if WL.MarkSyncDirty then WL.MarkSyncDirty() end
    if not silent then
        WL.Print("MS for " .. WL.CleanName(name) .. ": " .. spec.nombre .. " (" .. spec.rol .. ")")
    end
    WL.RefreshUI()
end

function WL.ClearPlayerMS(name)
    if type(name) ~= "string" then return end
    local key = WL.PlayerKey(name)
    WL.db.ms[key] = nil
    if WL.remote and WL.remote.ms and WL.IsViewer() then
        WL.remote.ms[key] = nil
    end
    if WL.MarkSyncDirty then WL.MarkSyncDirty() end
    WL.Print("MS cleared: " .. WL.CleanName(name))
    WL.RefreshUI()
end

function WL.MSTag(name)
    local ms = WL.GetPlayerMS(name)
    if ms then
        return "|cff9fb3c8[" .. ms.nombre .. " · " .. ms.rol .. "]|r"
    end
    return "|cffff6b6b[no MS]|r"
end

function WL.IsLeaderOrOfficer(name)
    local key = WL.PlayerKey(name)
    if key == WL.PlayerKey(WL.Me()) then return true end
    local n = GetNumRaidMembers()
    if n > 0 then
        for i = 1, n do
            local nm, rank = GetRaidRosterInfo(i)
            if nm and WL.PlayerKey(nm) == key then
                return (tonumber(rank) or 0) >= 1
            end
        end
        return false
    end
    if UnitIsPartyLeader then
        if UnitIsPartyLeader("player") and key == WL.PlayerKey(UnitName("player") or "") then return true end
        for i = 1, GetNumPartyMembers() do
            local unit = "party" .. i
            if WL.PlayerKey(UnitName(unit) or "") == key then
                local ok, leader = pcall(UnitIsPartyLeader, unit)
                return ok and leader and true or false
            end
        end
    end
    return false
end

function WL.SendAddon(msg)
    if not WL.InGroup() then return end
    local chan = WL.InRaid() and "RAID" or "PARTY"
    local ok = pcall(SendAddonMessage, "WarmemeLoot", msg, chan)
    if not ok then
        WL.Print("Could not send addon message")
    end
end

function WL.SetMyMS(spec)
    if not spec then return end
    local _, classToken = UnitClass("player")
    WL.SetPlayerMS(WL.Me(), classToken, spec, true)
    WL.SendAddon("MSR|" .. spec.id)
    WL.Print("Your MS: " .. spec.nombre .. " (" .. spec.rol .. ")")
end

function WL.AskMS()
    if WL.IsViewer() then
        WL.Print("Only the master looter can ask the group for MS")
        return
    end
    if not WL.InGroup() then
        WL.Print("You must be in a party or raid to ask for MS")
        return
    end
    local msg = string.format("State your MS: whisper \"ms <spec>\" to %s or type it in raid/party chat (e.g. ms fury, ms holy).", WL.Me())
    SendChatMessage(msg, WL.WarnChan())
    WL.SendAddon("MSQ")
    WL.Print("Asking the group for MS...")
end

local function parseMSChat(text, author)
    if type(text) ~= "string" or type(author) ~= "string" then return end
    author = WL.CleanName(author)
    if WL.PlayerKey(author) == WL.PlayerKey(WL.Me()) then return end
    local t = WL.Norm(text)
    local specText = t:match("^ms[%s:%-]+(.+)$")
        or t:match("^mi ms[%s:%-]+(.+)$")
        or t:match("^main%s*spec[%s:%-]+(.+)$")
        or t:match("^mi especializacion[%s:%-]+(.+)$")
    if not specText or specText == "" then return end
    local classToken = WL.PlayerClass(author)
    if not classToken then return end   -- solo miembros del grupo/banda
    local spec = WL.ResolveSpecForClass(classToken, specText)
    if not spec then
        WL.Print("Could not understand MS from " .. author .. ": " .. specText .. ". Examples: fury, holy, prot, resto.")
        return
    end
    WL.SetPlayerMS(author, classToken, spec)
    return spec
end

local function onChatAddon(prefix, msg, channel, sender)
    if prefix ~= "WarmemeLoot" or type(msg) ~= "string" then return end
    sender = WL.CleanName(sender or "")
    if msg == "MSQ" then
        if sender ~= "" and WL.PlayerKey(sender) ~= WL.PlayerKey(WL.Me()) then
            local ml = WL.LootMasterName()
            local esML = ml and WL.PlayerKey(ml) == WL.PlayerKey(sender)
            if esML or WL.IsLeaderOrOfficer(sender) then
                if WL.ShowSpecPopup then WL.ShowSpecPopup() end
            end
        end
    elseif string.sub(msg, 1, 4) == "MSR|" then
        local specId = string.match(msg, "^MSR|([%w_]+)$")
        local spec, classToken = WL.FindSpecById(specId)
        if spec and sender ~= "" then
            WL.SetPlayerMS(sender, classToken, spec)
        end
    elseif msg == "REQ" or string.sub(msg, 1, 2) == "D1" or string.sub(msg, 1, 2) == "H1" then
        if WL.HandleSyncAddon then WL.HandleSyncAddon(msg, sender) end
    end
end

-- ---------------------------------------------------------------------------
-- Sincronizacion maestr@ despojador -> observadores
-- ---------------------------------------------------------------------------
WL.remote = nil       -- datos recibidos del ML (solo observadores)
WL.syncIn = nil       -- trozos recibidos del snapshot en curso
WL.syncQueue = nil    -- cola de envio de trozos (solo ML)
WL.syncEpoch = nil
WL.syncRev = 0
WL.syncDirty = false
WL.syncNextAt = 0
WL.syncNextReq = nil
WL.syncLastReq = 0
WL.syncNextHeartbeat = 0
WL.syncLastReply = 0

local function syncSplit(s, sep)
    local out, start = {}, 1
    if type(s) ~= "string" then return out end
    while true do
        local i = string.find(s, sep, start, true)
        if not i then
            out[#out + 1] = string.sub(s, start)
            break
        end
        out[#out + 1] = string.sub(s, start, i - 1)
        start = i + #sep
    end
    return out
end

local function numStr(n)
    if type(n) == "number" then return tostring(n) end
    return ""
end

local function encodeRolls(rolls)
    if type(rolls) ~= "table" then return "" end
    local names = {}
    for name in pairs(rolls) do names[#names + 1] = name end
    table.sort(names)
    local out = {}
    for _, name in ipairs(names) do
        out[#out + 1] = tostring(name) .. WL.SYNC_KV .. tostring(rolls[name])
    end
    return table.concat(out, WL.SYNC_GS)
end

local function decodeRolls(str)
    local out = {}
    if type(str) ~= "string" or str == "" then return out end
    for _, pair in ipairs(syncSplit(str, WL.SYNC_GS)) do
        local name, val = string.match(pair, "^(.-)" .. WL.SYNC_KV .. "(%d+)$")
        if name and name ~= "" and val then out[name] = tonumber(val) end
    end
    return out
end

local function encodePending(e)
    local f = {
        tostring(e.id or ""),
        tostring(e.link or ""),
        tostring(e.name or ""),
        tostring(e.quality or 1),
        tostring(e.boss or ""),
        tostring(e.zone or ""),
        numStr(e.t),
        numStr(e.tradeEnd),
        tostring(e.state or "open"),
        tostring(e.mode or ""),
        tostring(e.winner or ""),
        numStr(e.winRoll),
        numStr(e.rollDeadline),
        numStr(e.rollStarted),
        e.rollTie and "1" or "",
        encodeRolls(e.rolls),
    }
    return table.concat(f, WL.SYNC_FS)
end

local function decodePending(rec)
    local f = syncSplit(rec, WL.SYNC_FS)
    if #f < 16 then return nil end
    local id = tonumber(f[1])
    if not id then return nil end
    local link = f[2] or ""
    local name = f[3]
    if not name or name == "" then name = string.match(link, "|h%[(.-)%]|h") or "?" end
    local quality = tonumber(f[4]) or 1
    local icon = "Interface\\Icons\\INV_Misc_QuestionMark"
    if link ~= "" and GetItemInfo then
        local ok, infoName, _, infoQuality, _, _, _, _, _, _, infoIcon = pcall(GetItemInfo, link)
        if ok and infoName then
            name = infoName
            quality = tonumber(infoQuality) or quality
            if infoIcon then icon = infoIcon end
        end
    end
    local e = {
        id = id,
        link = link,
        name = name,
        quality = quality,
        icon = icon,
        boss = (f[5] ~= "" and f[5]) or "Desconocido",
        zone = f[6] or "",
        t = tonumber(f[7]),
        tradeEnd = tonumber(f[8]),
        state = (f[9] ~= "" and f[9]) or "open",
        mode = (f[10] ~= "" and f[10]) or nil,
        winner = (f[11] ~= "" and f[11]) or nil,
        winRoll = tonumber(f[12]),
        rollDeadline = tonumber(f[13]),
        rollStarted = tonumber(f[14]),
        rollTie = (f[15] == "1"),
        rolls = decodeRolls(f[16]),
    }
    return e
end

local function encodeHistory(h)
    local f = {
        tostring(h.id or ""),
        tostring(h.link or ""),
        tostring(h.name or ""),
        tostring(h.quality or 1),
        tostring(h.player or ""),
        tostring(h.boss or ""),
        tostring(h.zone or ""),
        numStr(h.t),
        numStr(h.deliveredAt),
        tostring(h.mode or ""),
        numStr(h.roll),
        tostring(h.ms or ""),
    }
    return table.concat(f, WL.SYNC_FS)
end

local function decodeHistory(rec)
    local f = syncSplit(rec, WL.SYNC_FS)
    if #f < 12 then return nil end
    local id = tonumber(f[1])
    if not id then return nil end
    local link = f[2] or ""
    local name = f[3]
    if not name or name == "" then name = string.match(link, "|h%[(.-)%]|h") or "?" end
    local quality = tonumber(f[4]) or 1
    local icon = "Interface\\Icons\\INV_Misc_QuestionMark"
    if link ~= "" and GetItemInfo then
        local ok, infoName, _, infoQuality, _, _, _, _, _, _, infoIcon = pcall(GetItemInfo, link)
        if ok and infoName then
            name = infoName
            quality = tonumber(infoQuality) or quality
            if infoIcon then icon = infoIcon end
        end
    end
    return {
        id = id,
        link = link,
        name = name,
        quality = quality,
        icon = icon,
        player = f[5] or "",
        boss = (f[6] ~= "" and f[6]) or "Desconocido",
        zone = f[7] or "",
        t = tonumber(f[8]),
        deliveredAt = tonumber(f[9]),
        mode = (f[10] ~= "" and f[10]) or nil,
        roll = tonumber(f[11]),
        ms = (f[12] ~= "" and f[12]) or nil,
    }
end

-- Serializa el estado completo que comparte el maestro despojador.
function WL.EncodeSnapshot(db)
    db = db or WL.db or {}
    local pending = db.pending or {}
    local history = db.history or {}
    local pendingRecs = {}
    local np = math.min(#pending, WL.MAX_LIST or 120)
    for i = 1, np do
        pendingRecs[#pendingRecs + 1] = encodePending(pending[i])
    end
    local historyRecs = {}
    local nh = math.min(#history, WL.SYNC_HISTORY or 40)
    for i = 1, nh do
        historyRecs[#historyRecs + 1] = encodeHistory(history[i])
    end
    local msRecs = {}
    if type(db.ms) == "table" then
        local keys = {}
        for key, info in pairs(db.ms) do
            if type(info) == "table" and type(info.specId) == "string" then
                keys[#keys + 1] = key
            end
        end
        table.sort(keys)
        for _, key in ipairs(keys) do
            msRecs[#msRecs + 1] = tostring(key) .. WL.SYNC_KV .. tostring(db.ms[key].specId)
        end
    end
    return table.concat({
        "V1",
        tostring(#pendingRecs), table.concat(pendingRecs, WL.SYNC_RS),
        tostring(#historyRecs), table.concat(historyRecs, WL.SYNC_RS),
        tostring(#msRecs), table.concat(msRecs, WL.SYNC_GS),
        tostring(db.rollSeconds or 30),
    }, WL.SYNC_TOP)
end

function WL.DecodeSnapshot(payload)
    if type(payload) ~= "string" then return nil end
    local f = syncSplit(payload, WL.SYNC_TOP)
    if f[1] ~= "V1" then return nil end
    local pc = tonumber(f[2]) or 0
    local hc = tonumber(f[4]) or 0
    local mc = tonumber(f[6]) or 0
    local pending = {}
    if pc > 0 and f[3] and f[3] ~= "" then
        for _, rec in ipairs(syncSplit(f[3], WL.SYNC_RS)) do
            local e = decodePending(rec)
            if e then pending[#pending + 1] = e end
        end
    end
    local history = {}
    if hc > 0 and f[5] and f[5] ~= "" then
        for _, rec in ipairs(syncSplit(f[5], WL.SYNC_RS)) do
            local h = decodeHistory(rec)
            if h then history[#history + 1] = h end
        end
    end
    local ms = {}
    if mc > 0 and f[7] and f[7] ~= "" then
        for _, pair in ipairs(syncSplit(f[7], WL.SYNC_GS)) do
            local key, specId = string.match(pair, "^(.-)" .. WL.SYNC_KV .. "([%w_]+)$")
            if key and key ~= "" and specId then
                local spec, classToken = WL.FindSpecById(specId)
                if spec then
                    ms[key] = {
                        specId = specId,
                        nombre = spec.nombre,
                        rol = spec.rol,
                        clase = classToken,
                        t = 0,
                        display = key,
                    }
                end
            end
        end
    end
    return {
        pending = pending,
        history = history,
        ms = ms,
        rollSeconds = tonumber(f[8]) or 30,
    }
end

local function ensureSyncEpoch()
    if not WL.syncEpoch then
        WL.syncEpoch = tostring(floor(time())) .. "-" .. tostring(math.random(1000, 9999))
    end
end

local function sendAddonRaw(msg)
    if not WL.InGroup() then return false end
    local chan = WL.InRaid() and "RAID" or "PARTY"
    local ok = pcall(SendAddonMessage, "WarmemeLoot", msg, chan)
    return ok and true or false
end

-- Marca el estado local como cambiado: el ML enviara un snapshot nuevo.
function WL.MarkSyncDirty()
    if not WL.db then return end
    if not WL.InGroup() or not WL.EsMaestroDespojador() then return end
    ensureSyncEpoch()
    WL.syncRev = (WL.syncRev or 0) + 1
    WL.syncDirty = true
    WL.syncNextAt = GetTime() + 0.4
end

local function buildSyncChunks(epoch, rev, payload)
    local total = math.max(1, math.ceil(#payload / WL.SYNC_CHUNK))
    if total > WL.SYNC_MAX_CHUNKS then total = WL.SYNC_MAX_CHUNKS end
    local msgs = {}
    for i = 1, total do
        local part = string.sub(payload, (i - 1) * WL.SYNC_CHUNK + 1, i * WL.SYNC_CHUNK)
        msgs[i] = "D1" .. WL.SYNC_FS .. tostring(epoch) .. WL.SYNC_FS .. tostring(rev)
            .. WL.SYNC_FS .. tostring(i) .. WL.SYNC_FS .. tostring(total) .. WL.SYNC_FS .. part
    end
    return msgs
end

-- Construye y encola un snapshot completo (solo ML en grupo).
function WL.SendSnapshotNow()
    if not (WL.db and WL.InGroup() and WL.EsMaestroDespojador()) then return end
    ensureSyncEpoch()
    if (WL.syncRev or 0) < 1 then WL.syncRev = 1 end
    local payload = WL.EncodeSnapshot(WL.db)
    local msgs = buildSyncChunks(WL.syncEpoch, WL.syncRev, payload)
    WL.syncQueue = { msgs = msgs, index = 1, nextAt = GetTime(), fails = 0 }
    WL.syncDirty = false
end

-- Pide al ML que reenvie el snapshot (solo observadores).
function WL.RequestRemoteSync(delay)
    if not WL.IsViewer() then return end
    local now = GetTime()
    local at = now + (delay or 0)
    if not WL.syncNextReq or at < WL.syncNextReq then WL.syncNextReq = at end
end

function WL.ResetRemoteData()
    WL.remote = nil
    WL.syncIn = nil
    WL.syncNextReq = nil
    WL.syncLastReq = 0
end

function WL.OnGroupChanged()
    if not WL.db then return end
    local viewer = WL.IsViewer()
    if viewer then
        local ml = WL.LootMasterName()
        if not ml then
            WL.remote = nil
            WL.syncIn = nil
            WL.syncNextReq = nil
        else
            if WL.remote and WL.remote.ml and WL.PlayerKey(WL.remote.ml) ~= WL.PlayerKey(ml) then
                WL.remote = nil
            end
            WL.syncIn = nil
            WL.syncNextReq = GetTime() + 0.4
        end
    else
        WL.remote = nil
        WL.syncIn = nil
        WL.syncNextReq = nil
        if WL.InGroup() and WL.EsMaestroDespojador() then
            WL.MarkSyncDirty()
            WL.syncNextHeartbeat = 0
        end
    end
    WL.RefreshUI()
end

local function isMLSender(sender)
    if not WL.InGroup() then return false end
    if WL.EsMaestroDespojador() then return false end
    local ml = WL.LootMasterName()
    if not ml or ml == "" then return false end
    return WL.PlayerKey(ml) == WL.PlayerKey(sender)
end

local function handleHeartbeat(f, sender)
    local epoch = f[2]
    local rev = tonumber(f[3])
    if not epoch or not rev then return end
    if WL.remote and WL.remote.epoch == epoch and (WL.remote.rev or 0) >= rev then return end
    WL.RequestRemoteSync(0)
end

local function handleDataChunk(msg, sender)
    local fs = WL.SYNC_FS
    if string.sub(msg, 1, 2) ~= "D1" or string.sub(msg, 3, 3) ~= fs then return end
    local pos = 4
    local function nextField()
        local i = string.find(msg, fs, pos, true)
        if not i then return nil end
        local v = string.sub(msg, pos, i - 1)
        pos = i + 1
        return v
    end
    local epoch = nextField()
    local rev = tonumber(nextField() or "")
    local idx = tonumber(nextField() or "")
    local total = tonumber(nextField() or "")
    local chunk = string.sub(msg, pos)
    if not epoch or not rev or not idx or not total then return end
    if idx < 1 or total < 1 or total > WL.SYNC_MAX_CHUNKS or idx > total then return end
    local session = epoch .. ":" .. tostring(rev)
    local now = GetTime()
    if idx == 1 then
        WL.syncIn = {
            session = session, epoch = epoch, rev = rev,
            total = total, count = 1, nextIndex = 2,
            parts = { [1] = chunk }, started = now,
        }
    else
        local s = WL.syncIn
        if not s or s.session ~= session then
            WL.syncNextReq = now
            return
        end
        if s.nextIndex ~= idx then
            WL.syncIn = nil
            WL.syncNextReq = now
            return
        end
        s.parts[idx] = chunk
        s.count = s.count + 1
        s.nextIndex = idx + 1
    end
    local s = WL.syncIn
    if s and s.session == session and s.count >= s.total then
        local pieces = {}
        for i = 1, s.total do pieces[i] = s.parts[i] or "" end
        local payload = table.concat(pieces)
        WL.syncIn = nil
        if not isMLSender(sender) then return end
        local data = WL.DecodeSnapshot(payload)
        if not data then return end
        local old = WL.remote
        if old and old.ml and WL.PlayerKey(old.ml) == WL.PlayerKey(sender)
            and old.epoch == epoch and (old.rev or 0) > rev then
            return
        end
        WL.remote = {
            ml = WL.CleanName(sender),
            epoch = epoch,
            rev = rev,
            pending = data.pending,
            history = data.history,
            ms = data.ms,
            rollSeconds = data.rollSeconds,
            updatedAt = time(),
        }
        WL.syncNextReq = nil
        WL.RefreshUI()
    end
end

function WL.HandleSyncAddon(msg, sender)
    if type(msg) ~= "string" then return end
    if msg == "REQ" then
        if WL.InGroup() and WL.EsMaestroDespojador() then
            local now = GetTime()
            if now - (WL.syncLastReply or 0) >= 0.6 then
                WL.syncLastReply = now
                WL.SendSnapshotNow()
                WL.syncNextHeartbeat = now + 8
            end
        end
        return
    end
    local tag = string.sub(msg, 1, 2)
    if tag ~= "D1" and tag ~= "H1" then return end
    if not isMLSender(sender) then return end
    if tag == "H1" then
        local f = syncSplit(msg, WL.SYNC_FS)
        if f[1] == "H1" then handleHeartbeat(f, sender) end
    else
        handleDataChunk(msg, sender)
    end
end

function WL.UpdateSync()
    local now = GetTime()
    if WL.IsViewer() then
        local ml = WL.LootMasterName()
        if not ml then
            if WL.remote then WL.remote = nil end
            WL.syncIn = nil
            WL.syncNextReq = nil
            return
        end
        if WL.remote and WL.remote.ml and WL.PlayerKey(WL.remote.ml) ~= WL.PlayerKey(ml) then
            WL.remote = nil
            WL.syncIn = nil
        end
        if WL.syncIn and (now - (WL.syncIn.started or 0)) > 6 then
            WL.syncIn = nil
            WL.syncNextReq = now
        end
        if not WL.syncNextReq then
            if not WL.remote then WL.syncNextReq = now + 0.5 end
        elseif now >= WL.syncNextReq then
            if now - (WL.syncLastReq or 0) >= 1.6 then
                WL.syncLastReq = now
                sendAddonRaw("REQ")
                if not WL.remote then
                    WL.syncNextReq = now + 3
                elseif WL.syncIn then
                    WL.syncNextReq = now + 2
                else
                    WL.syncNextReq = nil
                end
            else
                WL.syncNextReq = (WL.syncLastReq or 0) + 1.7
            end
        end
        return
    end
    if WL.remote then WL.remote = nil end
    if WL.syncIn then WL.syncIn = nil end
    WL.syncNextReq = nil
    if not WL.InGroup() or not WL.EsMaestroDespojador() then
        WL.syncQueue = nil
        WL.syncDirty = false
        return
    end
    ensureSyncEpoch()
    local q = WL.syncQueue
    if q and now >= q.nextAt then
        local msg = q.msgs[q.index]
        if not msg then
            WL.syncQueue = nil
            WL.syncNextHeartbeat = now + 8
        elseif sendAddonRaw(msg) then
            q.index = q.index + 1
            q.nextAt = now + 0.15
            if q.index > #q.msgs then
                WL.syncQueue = nil
                WL.syncNextHeartbeat = now + 8
            end
        else
            q.fails = (q.fails or 0) + 1
            if q.fails >= 3 then WL.syncQueue = nil else q.nextAt = now + 0.5 end
        end
    end
    if WL.syncDirty and now >= (WL.syncNextAt or 0) and not WL.syncQueue then
        WL.SendSnapshotNow()
    end
    if not WL.syncQueue and now >= (WL.syncNextHeartbeat or 0) then
        sendAddonRaw("H1" .. WL.SYNC_FS .. tostring(WL.syncEpoch) .. WL.SYNC_FS .. tostring(WL.syncRev or 1))
        WL.syncNextHeartbeat = now + 8
    end
end

-- ---------------------------------------------------------------------------
-- Patrones de mensajes localizados
-- ---------------------------------------------------------------------------
local function escapePattern(s)
    return (s:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1"))
end

local function buildPattern(globalString)
    if type(globalString) ~= "string" or globalString == "" then return nil end
    local s = globalString:gsub("[%.%s]+$", "")
    s = escapePattern(s)
    s = s:gsub("%%s", "(.+)")
    s = s:gsub("%%d", "([0-9]+)")
    return "^" .. s .. "%.?$"
end

local patRoll
local patLoot

local function getRollPattern()
    if patRoll == nil then
        patRoll = buildPattern(RANDOM_ROLL_RESULT) or false
    end
    return patRoll or nil
end

local function getLootPattern()
    if patLoot == nil then
        patLoot = buildPattern(LOOT_ITEM) or false
    end
    return patLoot or nil
end

-- ---------------------------------------------------------------------------
-- Gestion de objetos pendientes
-- ---------------------------------------------------------------------------
function WL.FindPending(id)
    local db = WL.db
    if not db or not id then return nil end
    for i = 1, #db.pending do
        if db.pending[i].id == id then return db.pending[i], i end
    end
    return nil
end

function WL.FindPendingEntry(entry)
    local db = WL.db
    if not db or not entry then return nil end
    for i = 1, #db.pending do
        if db.pending[i] == entry then return i end
    end
    return nil
end

function WL.ResolveItem(itemRef)
    if type(itemRef) ~= "string" and type(itemRef) ~= "number" then return nil end
    local ref = itemRef
    if type(ref) == "string" then
        local link = ref:match("|c%x+|Hitem:[^|]+|h%[[^%]]-%]|h|r")
        if link then ref = link end
    end
    local id = WL.ItemID(ref)
    local name, link, quality, _, _, _, _, _, _, icon = GetItemInfo(ref)
    if not name and id then
        name, link, quality, _, _, _, _, _, _, icon = GetItemInfo(id)
    end
    if not name and type(ref) == "string" then
        name, link, quality, _, _, _, _, _, _, icon = GetItemInfo(ref)
    end
    if not name then return nil end
    id = WL.ItemID(link) or id or WL.ItemID(ref)
    if not id then return nil end
    if not link then link = "item:" .. id end
    return {
        id = id,
        link = link,
        name = name,
        quality = tonumber(quality) or 1,
        icon = icon or "Interface\\Icons\\INV_Misc_QuestionMark",
    }
end

function WL.AddItem(itemRef, silent)
    if WL.IsViewer() then
        WL.Print("Only the master looter can add items")
        return nil
    end
    local info = WL.ResolveItem(itemRef)
    if not info then
        WL.Print("Item not found: " .. tostring(itemRef))
        return nil
    end
    local now = time()
    local entry = {
        id = info.id,
        link = info.link,
        name = info.name,
        quality = info.quality,
        icon = info.icon,
        boss = "Manual",
        zone = GetRealZoneText() or "",
        t = now,
        tradeEnd = now + WL.TRADE_WINDOW,
        state = "open",
        rolls = {},
    }
    tinsert(WL.db.pending, 1, entry)
    if not silent then
        WL.Print("Added: " .. WL.Colorize(entry.name, WL.QualityColor(entry.quality)) .. " (pending)")
    end
    if WL.MarkSyncDirty then WL.MarkSyncDirty() end
    WL.RefreshUI()
    return entry
end

-- ---------------------------------------------------------------------------
-- Captura de botin (solo maestro despojador)
-- ---------------------------------------------------------------------------
local seenCount = {}

local function onLootOpened()
    local db = WL.db
    if not db or not db.capture then return end
    if not WL.EsMaestroDespojador() then return end
    local n = GetNumLootItems()
    if not n or n == 0 then return end

    local boss = UnitName("target") or UnitName("mouseover")
    local guid = UnitGUID("target") or UnitGUID("mouseover")
    if not guid then
        guid = (GetRealZoneText() or "?") .. ":" .. (boss or "?") .. ":" .. floor(GetTime() / 300)
    end
    if not boss or boss == "" then boss = "Desconocido" end
    local zone = GetRealZoneText() or ""

    local run = {}
    local added = false
    for slot = 1, n do
        if LootSlotIsItem(slot) then
            local link = GetLootSlotLink(slot)
            if link then
                local id = WL.ItemID(link)
                local name, _, quality, _, _, _, _, _, _, icon = GetItemInfo(link)
                if not name then
                    name = link:match("|h%[(.-)%]|h") or "Objeto"
                    quality = 4
                    icon = "Interface\\Icons\\INV_Misc_QuestionMark"
                end
                quality = tonumber(quality) or 1
                if id and quality >= db.minQuality then
                    local key = guid .. ":" .. id
                    run[key] = (run[key] or 0) + 1
                    if run[key] > (seenCount[key] or 0) then
                        local now = time()
                        local entry = {
                            id = id,
                            link = link,
                            name = name,
                            quality = quality,
                            icon = icon or "Interface\\Icons\\INV_Misc_QuestionMark",
                            boss = boss,
                            zone = zone,
                            t = now,
                            tradeEnd = now + WL.TRADE_WINDOW,
                            state = "open",
                            rolls = {},
                        }
                        tinsert(db.pending, 1, entry)
                        added = true
                        WL.Print("Captured: " .. WL.Colorize(entry.name, WL.QualityColor(quality)) .. " (" .. boss .. ")")
                    end
                end
            end
        end
    end
    for k, c in pairs(run) do
        if c > (seenCount[k] or 0) then seenCount[k] = c end
    end
    if added then
        if WL.MarkSyncDirty then WL.MarkSyncDirty() end
        WL.RefreshUI()
    end
end

-- ---------------------------------------------------------------------------
-- Tiradas MS / OS / libre
-- ---------------------------------------------------------------------------
WL.activeRoll = nil

function WL.SortedRolls(entry)
    local list = {}
    if entry and type(entry.rolls) == "table" then
        for name, value in pairs(entry.rolls) do
            list[#list + 1] = { name = name, value = value }
        end
    end
    table.sort(list, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.name < b.name
    end)
    return list
end

local function modeLabel(mode)
    if mode == "MS" then return "MS (Main Spec)" end
    if mode == "OS" then return "OS (Off Spec)" end
    if mode == "LIBRE" then return "free" end
    return "?"
end
WL.ModeLabel = modeLabel

local function playWarningSound()
    if WL.db and WL.db.sound then
        pcall(PlaySound, "RaidWarning")
    end
end

function WL.StartRoll(entry, mode)
    if not entry or WL.IsViewer() then return end
    if entry.state == "rolling" then
        WL.Print("A roll is already running for that item")
        return
    end
    if not WL.InGroup() then
        WL.Print("You must be in a party or raid to start rolls")
        return
    end
    if WL.activeRoll and WL.activeRoll ~= entry and WL.activeRoll.state == "rolling" then
        WL.Print("Another roll is in progress; cancel or resolve it first")
        return
    end
    local segundos = WL.db.rollSeconds or 30
    entry.state = "rolling"
    entry.mode = mode
    entry.rolls = {}
    entry.allowed = nil
    entry.winner = nil
    entry.winRoll = nil
    entry.rollTie = false
    entry.rollStarted = time()
    entry.rollDeadline = time() + segundos
    WL.activeRoll = entry

    local msg = string.format("%s - %s roll - /roll (%d s)", entry.link, modeLabel(mode), segundos)
    SendChatMessage(msg, WL.WarnChan())
    playWarningSound()
    WL.Print("Roll started: " .. WL.Colorize(entry.name, WL.QualityColor(entry.quality)) .. " (" .. modeLabel(mode) .. ")")
    if WL.MarkSyncDirty then WL.MarkSyncDirty() end
    WL.RefreshUI()
end

function WL.CancelRoll(entry, silent)
    if not entry or entry.state ~= "rolling" or WL.IsViewer() then return end
    entry.state = "open"
    entry.mode = nil
    entry.rolls = {}
    entry.rollDeadline = nil
    entry.rollStarted = nil
    entry.rollTie = false
    entry.allowed = nil
    entry.winner = nil
    entry.winRoll = nil
    if WL.activeRoll == entry then WL.activeRoll = nil end
    if not silent then WL.Print("Roll cancelled: " .. entry.link) end
    if WL.MarkSyncDirty then WL.MarkSyncDirty() end
    WL.RefreshUI()
end

function WL.ResolveRoll(entry)
    if not entry or entry.state ~= "rolling" or WL.IsViewer() then return end
    local list = WL.SortedRolls(entry)
    if #list == 0 then
        WL.CancelRoll(entry, true)
        WL.Print("Roll cancelled, no participants: " .. entry.link)
        return
    end
    local best = list[1].value
    local top = {}
    for _, r in ipairs(list) do
        if r.value == best then top[#top + 1] = r.name end
    end

    if #top > 1 then
        -- Empate: nueva ronda solo para los empatados.
        entry.allowed = {}
        for _, name in ipairs(top) do entry.allowed[name] = true end
        entry.rolls = {}
        entry.rollTie = true
        entry.rollStarted = time()
        local segundos = math.min(15, WL.db.rollSeconds or 30)
        entry.rollDeadline = time() + segundos
        local nombres = top
        if #nombres > 5 then
            local recorte = {}
            for i = 1, 5 do recorte[i] = nombres[i] end
            nombres = recorte
        end
        local textoNombres = table.concat(nombres, ", ")
        if #top > 5 then textoNombres = textoNombres .. ", ..." end
        local msg = string.format("%s - Tie (%d): %s - roll again (%d s)",
            entry.link, best, textoNombres, segundos)
        SendChatMessage(msg, WL.WarnChan())
        playWarningSound()
        WL.Print("Tie for " .. entry.name .. ": " .. table.concat(top, ", "))
        if WL.MarkSyncDirty then WL.MarkSyncDirty() end
        WL.RefreshUI()
        return
    end

    local winner = top[1]
    entry.winner = winner
    entry.winRoll = best
    entry.state = "won"
    entry.rollDeadline = nil
    entry.allowed = nil
    entry.rollTie = false
    if WL.activeRoll == entry then WL.activeRoll = nil end
    local modo = entry.mode == "OS" and "OS" or (entry.mode == "LIBRE" and "free" or "MS")
    local msg = string.format("%s -> %s (%s, roll %d)", entry.link, winner, modo, best)
    SendChatMessage(msg, WL.WarnChan())
    playWarningSound()
    WL.Print(string.format("Winner: %s with %d (%s) - %s", winner, best, modo, entry.link))
    if WL.MarkSyncDirty then WL.MarkSyncDirty() end
    WL.RefreshUI()
end

local function onSystem(text)
    local entry = WL.activeRoll
    if not entry or entry.state ~= "rolling" or not text then return end
    local pat = getRollPattern()
    if not pat then return end
    local who, roll, minRoll, maxRoll = text:match(pat)
    if not who or not roll then return end
    roll = tonumber(roll)
    minRoll = tonumber(minRoll)
    maxRoll = tonumber(maxRoll)
    if not roll then return end
    if entry.rollDeadline and time() > entry.rollDeadline + 1 then return end
    -- Solo tiradas normales de 1 a 100: rechaza /roll 100 100, /roll 1 1000, etc.
    if not (minRoll == 1 and maxRoll == 100 and roll >= 1 and roll <= 100) then
        WL.Print(string.format("Invalid roll ignored: %s (%s-%s). Use /roll (1-100).",
            who, tostring(minRoll or "?"), tostring(maxRoll or "?")))
        SendChatMessage(string.format("Invalid roll ignored: %s (%s-%s). Use /roll (1-100).",
            who, tostring(minRoll or "?"), tostring(maxRoll or "?")), WL.GroupChan())
        return
    end
    if entry.allowed and not entry.allowed[who] then return end
    if entry.mode == "MS" and WL.db.requireMS and not WL.GetPlayerMS(who) then
        WL.Print("MS roll ignored (no MS declared): " .. who)
        return
    end
    if entry.rolls[who] then return end   -- solo la primera tirada de cada ronda
    entry.rolls[who] = roll
    WL.Print(string.format("%s roll: %s = %d", entry.mode == "OS" and "OS" or (entry.mode == "LIBRE" and "free" or "MS"), who, roll))
    if WL.MarkSyncDirty then WL.MarkSyncDirty() end
    WL.RefreshUI()
end

-- ---------------------------------------------------------------------------
-- Asignacion y entrega
-- ---------------------------------------------------------------------------
function WL.SetWinner(entry, name, silent)
    if not entry or not name or name == "" or WL.IsViewer() then return end
    if entry.state == "rolling" then WL.CancelRoll(entry, true) end
    entry.winner = name
    entry.winRoll = nil
    entry.state = "won"
    if not silent then
        SendChatMessage(entry.link .. " -> " .. name, WL.WarnChan())
        playWarningSound()
        WL.Print("Assigned: " .. entry.link .. " -> " .. name)
    end
    if WL.MarkSyncDirty then WL.MarkSyncDirty() end
    WL.RefreshUI()
end

function WL.Deliver(entry, name, silent)
    if not entry or WL.IsViewer() then return end
    name = name or entry.winner
    if not name or name == "" then
        WL.Print("Pick a winner before marking the item as delivered")
        return
    end
    entry.winner = name
    if WL.activeRoll == entry then
        WL.activeRoll = nil
    end
    local now = time()
    local ms = WL.GetPlayerMS(name)
    local record = {
        id = entry.id,
        link = entry.link,
        name = entry.name,
        quality = entry.quality,
        icon = entry.icon,
        player = name,
        boss = entry.boss,
        zone = entry.zone,
        t = entry.t,
        deliveredAt = now,
        mode = entry.mode,
        roll = entry.winRoll,
        ms = ms and (ms.nombre .. " (" .. ms.rol .. ")") or nil,
    }
    tinsert(WL.db.history, 1, record)
    while #WL.db.history > WL.MAX_HISTORY do
        tremove(WL.db.history)
    end
    local index = WL.FindPendingEntry(entry)
    if index then tremove(WL.db.pending, index) end
    if WL.UI and WL.UI.OnEntryDelivered then WL.UI.OnEntryDelivered(entry) end
    if not silent then
        WL.Print("Delivered: " .. entry.link .. " -> " .. name)
    end
    if WL.MarkSyncDirty then WL.MarkSyncDirty() end
    WL.RefreshUI()
end

function WL.Reopen(entry)
    if not entry or WL.IsViewer() then return end
    if entry.state == "rolling" then WL.CancelRoll(entry, true) end
    entry.state = "open"
    entry.winner = nil
    entry.winRoll = nil
    entry.mode = nil
    entry.rolls = {}
    entry.rollDeadline = nil
    entry.rollStarted = nil
    entry.rollTie = false
    entry.allowed = nil
    WL.Print("Reopened: " .. entry.link)
    if WL.MarkSyncDirty then WL.MarkSyncDirty() end
    WL.RefreshUI()
end

function WL.ClearHistory()
    if WL.IsViewer() then
        WL.Print("Only the master looter can clear history")
        return
    end
    WL.db.history = {}
    WL.Print("History cleared")
    if WL.MarkSyncDirty then WL.MarkSyncDirty() end
    WL.RefreshUI()
end

-- ---------------------------------------------------------------------------
-- Deteccion de intercambios y asignaciones directas
-- ---------------------------------------------------------------------------
local trade = {}

local function onTradeShow()
    if WL.IsViewer() then return end
    local recipiente = _G["TradeFrameRecipientNameText"]
    trade.target = UnitName("NPC") or (recipiente and recipiente.GetText and recipiente:GetText()) or UnitName("target")
    trade.items = nil
end

local function onTradeAccept(a1, a2)
    if WL.IsViewer() then return end
    if a1 == 1 and a2 == 1 then
        trade.items = {}
        for i = 1, 6 do
            local link = GetTradePlayerItemLink(i)
            if link then tinsert(trade.items, link) end
        end
    end
end

local function onTradeComplete()
    if WL.IsViewer() then return end
    if not trade.items or not trade.target then
        trade.items = nil
        return
    end
    for _, link in ipairs(trade.items) do
        local id = WL.ItemID(link)
        local entry = id and WL.FindPending(id)
        if entry then
            WL.Deliver(entry, trade.target)
        end
    end
    trade.items = nil
end

local function onChatLoot(text)
    if not text or WL.IsViewer() then return end
    local pat = getLootPattern()
    if not pat then return end
    local who, link = text:match(pat)
    if not who or not link then return end
    if who == WL.Me() then return end   -- guardar en bolsa propia no es entregar
    local id = WL.ItemID(link)
    if not id then return end
    local entry = WL.FindPending(id)
    if entry then WL.Deliver(entry, who) end
end

-- ---------------------------------------------------------------------------
-- Formato de tiempo restante de intercambio
-- ---------------------------------------------------------------------------
function WL.FormatRemaining(entry)
    if not entry or not entry.tradeEnd then return "" end
    local rem = entry.tradeEnd - time()
    if rem <= 0 then return "Trade window: expired" end
    local h = floor(rem / 3600)
    local m = floor((rem % 3600) / 60)
    if h > 0 then
        return string.format("Trade window: %dh %02dm", h, m)
    end
    return string.format("Trade window: %dm", m)
end

-- ---------------------------------------------------------------------------
-- Eventos y bucle de tiradas
-- ---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")

ev:SetScript("OnEvent", function(self, event, ...)
    local a1, a2, a3, a4 = ...
    if event == "ADDON_LOADED" then
        if a1 == "WarmemeLoot" then
            WL.InitDB()
            WL.syncEpoch = tostring(floor(time())) .. "-" .. tostring(math.random(1000, 9999))
            WL.syncRev = 0
            WL.syncDirty = false
            WL.syncQueue = nil
            WL.syncIn = nil
            WL.remote = nil
            WL.syncNextReq = nil
            WL.syncLastReq = 0
            WL.syncNextHeartbeat = 0
            WL.syncLastReply = 0
            self:RegisterEvent("LOOT_OPENED")
            self:RegisterEvent("CHAT_MSG_SYSTEM")
            self:RegisterEvent("CHAT_MSG_LOOT")
            self:RegisterEvent("TRADE_SHOW")
            self:RegisterEvent("TRADE_ACCEPT_UPDATE")
            self:RegisterEvent("UI_INFO_MESSAGE")
            self:RegisterEvent("CHAT_MSG_ADDON")
            self:RegisterEvent("CHAT_MSG_WHISPER")
            self:RegisterEvent("CHAT_MSG_RAID")
            self:RegisterEvent("CHAT_MSG_RAID_LEADER")
            self:RegisterEvent("CHAT_MSG_PARTY")
            self:RegisterEvent("CHAT_MSG_PARTY_LEADER")
            self:RegisterEvent("GROUP_ROSTER_UPDATE")
            self:RegisterEvent("PARTY_MEMBERS_CHANGED")
            self:RegisterEvent("PLAYER_ENTERING_WORLD")
            self:RegisterEvent("PARTY_LOOT_METHOD_CHANGED")
            pcall(RegisterAddonMessagePrefix, "WarmemeLoot")
            if WL.CreateMinimapButton then WL.CreateMinimapButton() end
            WL.Print("loaded. Use /wl to open the panel.")
        end
    elseif event == "LOOT_OPENED" then
        onLootOpened()
    elseif event == "CHAT_MSG_SYSTEM" then
        onSystem(a1)
    elseif event == "CHAT_MSG_LOOT" then
        onChatLoot(a1)
    elseif event == "TRADE_SHOW" then
        onTradeShow()
    elseif event == "TRADE_ACCEPT_UPDATE" then
        onTradeAccept(a1, a2)
    elseif event == "UI_INFO_MESSAGE" then
        if a1 == ERR_TRADE_COMPLETE then onTradeComplete() end
    elseif event == "CHAT_MSG_ADDON" then
        onChatAddon(a1, a2, a3, a4)
    elseif event == "CHAT_MSG_WHISPER" or event == "CHAT_MSG_RAID" or event == "CHAT_MSG_RAID_LEADER"
        or event == "CHAT_MSG_PARTY" or event == "CHAT_MSG_PARTY_LEADER" then
        local spec = parseMSChat(a1, a2)
        if spec and event == "CHAT_MSG_WHISPER" then
            SendChatMessage("MS saved: " .. spec.nombre .. " (" .. spec.rol .. "). Thanks.", "WHISPER", nil, WL.CleanName(a2))
        end
    elseif event == "GROUP_ROSTER_UPDATE" or event == "PARTY_MEMBERS_CHANGED"
        or event == "PLAYER_ENTERING_WORLD" or event == "PARTY_LOOT_METHOD_CHANGED" then
        if WL.OnGroupChanged then WL.OnGroupChanged() end
    end
end)

local tickAcc = 0
local syncAcc = 0
ev:SetScript("OnUpdate", function(self, elapsed)
    local db = WL.db
    if not db then return end
    local entry = WL.activeRoll
    if entry and entry.state == "rolling" and entry.rollDeadline and time() >= entry.rollDeadline then
        WL.ResolveRoll(entry)
    end
    syncAcc = syncAcc + (elapsed or 0)
    if syncAcc >= 0.05 then
        syncAcc = 0
        if WL.UpdateSync then WL.UpdateSync() end
    end
    tickAcc = tickAcc + (elapsed or 0)
    if tickAcc >= 0.25 then
        tickAcc = 0
        if WL.UI and WL.UI.OnTick then WL.UI.OnTick() end
    end
end)

-- ---------------------------------------------------------------------------
-- Comandos
-- ---------------------------------------------------------------------------
local function printHelp()
    local lineas = {
        "WarmemeLoot commands:",
        "  /wl - open or close the panel",
        "  /wl add [item] - add an item (link, ID or name)",
        "  /wl list - show pending items",
        "  /wl quality 0-5 - minimum quality to capture (default 3 = blue)",
        "  /wl capture on|off - automatically capture boss loot",
        "  /wl time 10-120 - seconds per roll (default 30)",
        "  /wl sound on|off - roll notification sound",
        "  /wl minimap - show or hide the minimap button",
        "  /wl ms - ask the group for MS (master looter)",
        "  /wl ms <spec> - save your own MS (e.g. /wl ms fury)",
        "  /wl myms - open your MS selector",
        "  /wl requirems on|off - ignore MS rolls with no MS declared",
        "  /wl history clear - clear delivery history",
        "  Viewers: if you are not the master looter, the panel is read-only and",
        "  shows the drops, rolls, winners and deliveries shared by the ML (addon required).",
        "  /wl help - this help",
    }
    for _, l in ipairs(lineas) do WL.Print(l) end
end

local function toBool(v)
    v = string.lower(v or "")
    if v == "on" or v == "si" or v == "1" or v == "true" then return true end
    if v == "off" or v == "no" or v == "0" or v == "false" then return false end
    return nil
end

SLASH_WARMEMELOOT1 = "/wl"
SLASH_WARMEMELOOT2 = "/wml"
SlashCmdList["WARMEMELOOT"] = function(msg)
    local cmd, rest = string.match(msg or "", "^%s*(%S*)%s*(.-)%s*$")
    cmd = string.lower(cmd or "")
    rest = rest or ""
    if cmd == "" then
        if WL.Toggle then WL.Toggle() end
    elseif cmd == "add" or cmd == "anadir" or cmd == "añadir" then
        if rest == "" then
            WL.Print("Usage: /wl add [item] (link, ID or name)")
        else
            WL.AddItem(rest)
        end
    elseif cmd == "list" or cmd == "listar" then
        local pending = WL.GetVisiblePending()
        if #pending == 0 then
            WL.Print("No pending items")
        else
            for i, e in ipairs(pending) do
                local estado = e.state == "won" and ("winner: " .. tostring(e.winner)) or (e.state == "rolling" and "rolling" or "pending")
                WL.Print(string.format("%d) %s · %s · %s", i, e.name, e.boss or "?", estado))
            end
        end
    elseif cmd == "quality" or cmd == "calidad" then
        local n = tonumber(rest)
        if n then
            WL.db.minQuality = clamp(floor(n), 0, 5)
            WL.Print("Minimum quality: " .. WL.db.minQuality .. " (" .. WL.QualityText(WL.db.minQuality) .. ")")
        else
            WL.Print("Current quality: " .. WL.db.minQuality .. " (" .. WL.QualityText(WL.db.minQuality) .. "). Usage: /wl quality 0-5")
        end
    elseif cmd == "capture" or cmd == "captura" then
        local v = toBool(rest)
        if v == nil then
            WL.Print("Capture: " .. (WL.db.capture and "enabled" or "disabled") .. ". Usage: /wl capture on|off")
        else
            WL.db.capture = v
            WL.Print("Capture: " .. (v and "enabled" or "disabled"))
        end
    elseif cmd == "time" or cmd == "tiempo" then
        local n = tonumber(rest)
        if n then
            WL.db.rollSeconds = clamp(floor(n), 10, 120)
            WL.Print("Roll duration: " .. WL.db.rollSeconds .. " s")
        else
            WL.Print("Current duration: " .. WL.db.rollSeconds .. " s. Usage: /wl time 10-120")
        end
    elseif cmd == "sound" or cmd == "sonido" then
        local v = toBool(rest)
        if v == nil then
            WL.Print("Sound: " .. (WL.db.sound and "enabled" or "disabled") .. ". Usage: /wl sound on|off")
        else
            WL.db.sound = v
            WL.Print("Sound: " .. (v and "enabled" or "disabled"))
        end
    elseif cmd == "minimap" or cmd == "minimapa" then
        WL.db.showMinimap = not WL.db.showMinimap
        if WL.UpdateMinimapButton then WL.UpdateMinimapButton() end
        WL.Print("Minimap button: " .. (WL.db.showMinimap and "visible" or "hidden"))
    elseif cmd == "ms" then
        if rest == "" then
            WL.AskMS()
        else
            local _, classToken = UnitClass("player")
            local spec = WL.ResolveSpecForClass(classToken, rest)
            if spec then
                WL.SetMyMS(spec)
            else
                WL.Print("I do not recognise that spec for your class. Use /wl myms to pick it.")
            end
        end
    elseif cmd == "myms" or cmd == "mims" or cmd == "miespec" or cmd == "mi" then
        if WL.ShowSpecPopup then WL.ShowSpecPopup(true) end
    elseif cmd == "requirems" or cmd == "msobligar" then
        local v = toBool(rest)
        if v == nil then
            WL.Print("Require MS: " .. (WL.db.requireMS and "enabled" or "disabled") .. ". Usage: /wl requirems on|off")
        else
            WL.db.requireMS = v
            WL.Print("Require MS for MS rolls: " .. (v and "enabled" or "disabled"))
            WL.RefreshUI()
        end
    elseif cmd == "history" or cmd == "historial" then
        if string.lower(rest) == "clear" or string.lower(rest) == "limpiar" then
            WL.ClearHistory()
        else
            WL.Print("Deliveries in history: " .. #WL.GetVisibleHistory() .. ". Usage: /wl history clear")
        end
    elseif cmd == "help" or cmd == "ayuda" or cmd == "?" then
        printHelp()
    else
        printHelp()
    end
end
