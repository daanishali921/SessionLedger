-- Log: the session log. Every login is a session; collectors (Data\Collect\*.lua) add an
-- event for everything that happens, whether or not anything on screen shows it yet.
--
-- An event is a row: its kind, the time into the session (tenths of a second), the zone,
-- subzone and map position, and the kind's own fields. Text (names, zones, items) is kept
-- once per session in a lookup list and rows refer to it by number.
--
-- The session you're in stays as plain rows, so a crash or /reload loses nothing. Finished
-- sessions are packed at the next login: one column per field, numbers that move steadily
-- (time, position) stored as the change from the one before, then Deflate (LibDeflate) and
-- a print-safe text encoding. Nothing is lost; Log.Unpack gives the rows back.
--
-- Saved per character in SessionLedgerDB.log:
--   { version = 1, sessions = { newest last: { id, char, realm, class, start, stop, gt0,
--     away, n, summary..., dict = {...}, rows = {...} } or { ..., packed = "..." } } }
local ADDON, ns = ...

local Log = {}
ns.Log = Log

local FORMAT = "SLLOG1"
local SEP_DICT, SEP_FIELD = "\31", ","
Log.MAX_ROWS = 5000

-- Built-in fields every row has. "g" = whole number stored as the change from the row
-- before (steady values), "d" = text by lookup number, "i" = whole number.
local BASE = { { "t", "g" }, { "k", "d" }, { "z", "d" }, { "s", "d" }, { "x", "g" }, { "y", "g" } }
local BASE_KEYS = { t = true, k = true, z = true, s = true, x = true, y = true }

-- Kinds: { key, cat, Text = function(e) return text, valueText end, Detail = function(e, tt) }
-- e is an unpacked event: its fields by name, text already looked up, plus e.time (epoch).
local kinds, kindList = {}, {}
Log.CATEGORIES = { "Loot", "Money", "Spending", "Reputation", "XP", "Professions", "Kills", "Deaths",
                   "PvP", "Quests", "Places", "Group", "Snapshots", "Other" }

function Log.Kind(def)
    kinds[def.key] = def
    kindList[#kindList + 1] = def
end

function Log.KindDef(key) return kinds[key] end
function Log.CategoryOf(key) local d = kinds[key] return d and d.cat or "Other" end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
local function Store()
    local db = ns.db
    if type(db.log) ~= "table" then db.log = { version = 1, sessions = {} } end
    db.log.sessions = db.log.sessions or {}
    return db.log
end

function Log.Sessions() return Store().sessions end

function Log.Current()
    local s = Store().sessions
    local cur = s[#s]
    if cur and cur.rows and not cur.stop then return cur end
end

local function Intern(sess, text)
    if text == nil then return nil end
    text = tostring(text):gsub("[%c]", " ")
    sess.lookup = sess.lookup or {}
    local i = sess.lookup[text]
    if i then return i end
    sess.dict[#sess.dict + 1] = text
    i = #sess.dict
    sess.lookup[text] = i
    return i
end

-- The lookup index isn't saved (it's rebuilt), only the list.
local function Relink(sess)
    sess.lookup = {}
    for i, text in ipairs(sess.dict or {}) do sess.lookup[text] = i end
end

---------------------------------------------------------------------------
-- Where you are
---------------------------------------------------------------------------
local function Position()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return end
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    if not ok or not mapID then return end
    local ok2, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
    if not ok2 or not pos then return end
    local x, y = pos.x, pos.y
    if pos.GetXY then x, y = pos:GetXY() end
    if not x or ns.IsSecret(x) or (x == 0 and y == 0) then return end
    -- tenths of a percent of the map: about a metre in most zones
    return math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5)
end
Log.Position = Position

local function Zone()
    local z = GetRealZoneText and GetRealZoneText() or (GetZoneText and GetZoneText()) or nil
    local s = GetSubZoneText and GetSubZoneText() or nil
    if s == "" then s = nil end
    return z ~= "" and z or nil, s
end

---------------------------------------------------------------------------
-- Writing
---------------------------------------------------------------------------
local function Offset(sess)
    return math.max(0, math.floor((GetTime() - (sess.gt0 or GetTime())) * 10 + 0.5))
end

-- Adds an event to the session you're in. fields: name = number or text.
-- Returns the row (or nil when logging is off or there's no session yet).
function Log.Add(kind, fields)
    if ns.db and ns.db.logging == false then return end
    local sess = Log.Current()
    if not sess then return end
    if sess.n >= (ns.db.logMax or Log.MAX_ROWS) then
        sess.dropped = (sess.dropped or 0) + 1
        return
    end
    if not sess.lookup then Relink(sess) end
    local row = { t = Offset(sess), k = Intern(sess, kind) }
    local z, s = Zone()
    row.z, row.s = Intern(sess, z), Intern(sess, s)
    row.x, row.y = Position()
    for name, v in pairs(fields or {}) do
        if not BASE_KEYS[name] then
            if type(v) == "number" then row[name] = math.floor(v + 0.5)
            elseif type(v) == "boolean" then row[name] = v and 1 or 0
            elseif v ~= nil then row[name] = { Intern(sess, v) } end -- text: { lookup number }
        end
    end
    sess.n = sess.n + 1
    sess.rows[sess.n] = row
    sess.lastSeen = ns.Clock()
    ns:Fire("LOG_ADDED", kind, row)
    return row
end

---------------------------------------------------------------------------
-- Sessions
---------------------------------------------------------------------------
local function PlayerInfo()
    local name, realm = UnitName("player"), GetRealmName and GetRealmName() or ""
    local _, class = UnitClass("player")
    return name, realm, class, UnitLevel and UnitLevel("player") or 0
end

-- Closes the session you're in (at a new login, its end is the last time it was seen).
function Log.Finish(sess)
    sess = sess or Log.Current()
    if not sess or sess.stop then return end
    sess.stop = sess.lastSeen or sess.start
    ns:Fire("LOG_SESSION_FINISHED", sess)
end

function Log.Start()
    local name, realm, class, level = PlayerInfo()
    local sess = {
        id = ns.Clock(), start = ns.Clock(), gt0 = GetTime(), lastSeen = ns.Clock(),
        char = name, realm = realm, class = class, level = level,
        n = 0, dict = {}, rows = {}, away = 0,
    }
    local list = Store().sessions
    local prev = list[#list]
    if prev and prev.id and prev.id >= sess.id then sess.id = prev.id + 1 end -- always unique
    list[#list + 1] = sess
    Log.Trim()
    ns:Fire("LOG_SESSION_STARTED", sess)
    return sess
end

-- Keeps the newest sessions (Options: sessions kept). Older ones go to the archive on the
-- computer first, when you ask for it; in game they're simply let go.
function Log.Trim()
    local list = Store().sessions
    local keep = ns.db.logKeep or 30
    while #list > keep do table.remove(list, 1) end
end

---------------------------------------------------------------------------
-- Packing: columns, gaps, lookup list, Deflate, print-safe text
---------------------------------------------------------------------------
local function Deflate()
    if LibStub then
        local ok, lib = pcall(LibStub, "LibDeflate", true)
        if ok and lib then return lib end
    end
    return ns.LibDeflate
end

-- Field names and types used in a session's rows (base fields first, then by name).
local function Fields(rows)
    local fields, seen = {}, {}
    for _, f in ipairs(BASE) do fields[#fields + 1] = f seen[f[1]] = true end
    local extra = {}
    for _, row in ipairs(rows) do
        for name, v in pairs(row) do
            if not seen[name] then
                seen[name] = true
                extra[#extra + 1] = { name, type(v) == "table" and "d" or "i" }
            end
        end
    end
    table.sort(extra, function(a, b) return a[1] < b[1] end)
    for _, f in ipairs(extra) do fields[#fields + 1] = f end
    return fields
end

-- The text form before compression (also what the tests read).
function Log.Serialize(sess)
    local rows = sess.rows
    local fields = Fields(rows)
    local out = { FORMAT, table.concat(sess.dict, SEP_DICT) }
    local spec = {}
    for i, f in ipairs(fields) do spec[i] = f[1] .. ":" .. f[2] end
    out[#out + 1] = table.concat(spec, SEP_FIELD)
    out[#out + 1] = tostring(#rows)
    for _, f in ipairs(fields) do
        local name, kind = f[1], f[2]
        local col, last = {}, 0
        for i, row in ipairs(rows) do
            local v = row[name]
            if v == nil then col[i] = ""
            elseif kind == "d" then col[i] = tostring(type(v) == "table" and v[1] or v)
            elseif kind == "g" then col[i] = tostring(v - last) last = v
            else col[i] = tostring(v) end
        end
        -- trailing empties are left off; the row count says how many there are
        local n = #rows
        while n > 0 and col[n] == "" do col[n] = nil n = n - 1 end
        out[#out + 1] = table.concat(col, SEP_FIELD, 1, n)
    end
    return table.concat(out, "\n")
end

function Log.Deserialize(text)
    local lines = {}
    for line in (text .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
    if lines[1] ~= FORMAT then return nil, "unknown format" end
    local dict = {}
    if lines[2] ~= "" then
        for s in (lines[2] .. SEP_DICT):gmatch("(.-)" .. SEP_DICT) do dict[#dict + 1] = s end
    end
    local fields = {}
    for spec in lines[3]:gmatch("[^,]+") do
        local name, kind = spec:match("^(.-):(.)$")
        fields[#fields + 1] = { name, kind }
    end
    local count = tonumber(lines[4]) or 0
    local rows = {}
    for i = 1, count do rows[i] = {} end
    for fi, f in ipairs(fields) do
        local name, kind = f[1], f[2]
        local line, i, last = lines[4 + fi] or "", 0, 0
        for v in (line .. SEP_FIELD):gmatch("(.-)" .. SEP_FIELD) do
            i = i + 1
            if i > count then break end
            if v ~= "" then
                local n = tonumber(v)
                if kind == "g" then last = last + n rows[i][name] = last
                elseif kind == "d" then rows[i][name] = (name == "k" or name == "z" or name == "s") and n or { n }
                else rows[i][name] = n end
            end
        end
    end
    return rows, dict
end

-- Packs a finished session. Returns true if it's now packed.
function Log.Pack(sess)
    if not sess or sess.packed or not sess.rows or not sess.stop then return false end
    local text = Log.Serialize(sess)
    local lib = Deflate()
    if lib then
        local compressed = lib:CompressDeflate(text, { level = 5 })
        sess.packed = "Z" .. lib:EncodeForPrint(compressed)
    else
        sess.packed = "T" .. text -- no library: still the compact text form
    end
    sess.rows, sess.dict, sess.lookup = nil, nil, nil
    return true
end

-- The rows and lookup list of any session, packed or not.
function Log.Unpack(sess)
    if sess.rows then return sess.rows, sess.dict end
    if not sess.packed then return {}, {} end
    local tag, body = sess.packed:sub(1, 1), sess.packed:sub(2)
    local text = body
    if tag == "Z" then
        local lib = Deflate()
        if not lib then return {}, {} end
        local raw = lib:DecodeForPrint(body)
        text = raw and lib:DecompressDeflate(raw)
        if not text then return {}, {} end
    end
    local rows, dict = Log.Deserialize(text)
    return rows or {}, dict or {}
end

-- An event with its text looked up, ready to show or export.
function Log.Expand(sess, row, dict)
    local e = { time = (sess.start or 0) + math.floor((row.t or 0) / 10), t = row.t }
    for name, v in pairs(row) do
        if name == "k" or name == "z" or name == "s" then e[name] = dict[v]
        elseif type(v) == "table" then e[name] = dict[v[1]]
        elseif name ~= "t" then e[name] = v end
    end
    e.kind = e.k
    local def = kinds[e.k]
    e.cat = def and def.Category and def.Category(e) or Log.CategoryOf(e.k)
    if e.kind == "money" and (e.c or 0) < 0 then e.cat = "Spending" end
    return e
end

-- Every event of a session, expanded, oldest first.
function Log.Events(sess)
    local rows, dict = Log.Unpack(sess)
    local out = {}
    for i, row in ipairs(rows) do out[i] = Log.Expand(sess, row, dict) end
    return out
end

-- The line shown in the log window: text and the value on the right.
function Log.Describe(e)
    local def = kinds[e.kind]
    if def and def.Text then
        local ok, text, value = pcall(def.Text, e)
        if ok and text then return text, value end
    end
    -- a kind nothing describes yet: show its fields
    local parts = {}
    for name, v in pairs(e) do
        if not ({ time = 1, t = 1, k = 1, kind = 1, cat = 1, z = 1, s = 1, x = 1, y = 1 })[name] then
            parts[#parts + 1] = name .. "=" .. tostring(v)
        end
    end
    table.sort(parts)
    return (e.kind or "?") .. "  |cff999999" .. table.concat(parts, " ") .. "|r", nil
end

---------------------------------------------------------------------------
-- Session totals (shown on the left of the log window, and saved when packed)
---------------------------------------------------------------------------
function Log.Summarize(sess, events)
    events = events or Log.Events(sess)
    -- goldIn / goldOut: every coin in and out; loot: items looted (at what they're worth);
    -- supplies: consumables used; netStart / netEnd: the snapshots' net worth
    local s = { goldIn = 0, goldOut = 0, loot = 0, supplies = 0, xp = 0, rep = 0, honor = 0, rank = 0,
                kills = 0, pvpKills = 0, deaths = 0, quests = 0, away = 0 }
    for _, e in ipairs(events) do
        local def = kinds[e.kind]
        if def and def.Sum then def.Sum(e, s) end
    end
    return s
end

-- What the session list shows: saved at packing, worked out live for the session you're in.
local SUMMARY_VERSION = 2 -- 2: net worth no longer taken from an empty logout snapshot
function Log.Totals(sess)
    if sess.summary and sess.summary.v == SUMMARY_VERSION then return sess.summary end
    if sess.summary then -- saved by an older version: worked out again once, and kept
        local ok, s = pcall(Log.Summarize, sess)
        if ok and s then s.v = SUMMARY_VERSION sess.summary = s return s end
        return sess.summary
    end
    return Log.Summarize(sess)
end

ns:On("LOG_SESSION_FINISHED", function(sess)
    sess.summary = Log.Summarize(sess)
    sess.summary.v = SUMMARY_VERSION
end)

---------------------------------------------------------------------------
-- Session boundaries
---------------------------------------------------------------------------
local function PackFinished()
    for _, sess in ipairs(Store().sessions) do
        if sess.stop and not sess.packed then Log.Pack(sess) end
    end
end
Log.PackFinished = PackFinished

ns:On("ENTERING_WORLD", function(isInitialLogin)
    local cur = Log.Current()
    if isInitialLogin or not cur or (cur.gt0 and GetTime() < cur.gt0) then
        if cur then Log.Finish(cur) end
        Log.Start()
        -- pack last time's session a moment after loading, not during the loading screen
        C_Timer.After(5, PackFinished)
    end
end)

-- seen-at time every 30 s, so a session that ends in a crash still gets a sensible end
ns:On("INIT", function()
    if C_Timer.NewTicker then
        C_Timer.NewTicker(30, function()
            local cur = Log.Current()
            if cur then cur.lastSeen = ns.Clock() end
        end)
    end
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_LOGOUT")
    f:SetScript("OnEvent", function()
        local cur = Log.Current()
        if cur then
            ns:Fire("LOG_LOGOUT", cur)
            cur.lastSeen = ns.Clock()
        end
    end)
end)
