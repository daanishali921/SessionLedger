-- SessionLedger core: settings, saved data, a tiny event bus and shared helpers.
-- (SessionLedger was called DungeonLedger until 1.2; its saved data is carried over.)
-- Modules only talk through ns:On(event, fn) / ns:Fire(event, ...).
local ADDON, ns = ...
_G.SessionLedger = ns -- handy for /dump

ns.version = "1.3.0"

---------------------------------------------------------------------------
-- Settings (per character) and account data
---------------------------------------------------------------------------
ns.DEFAULTS = {
    dbVersion = 3,
    outdoorView = true,     -- outside dungeons, show the outdoor view (off: nothing outside)
    dungeonBoth = false,    -- in a dungeon, show the outdoor sections under the dungeon ones
    pinned    = false,      -- keep the panel open instead of sliding back
    scale     = 1,
    point     = { "RIGHT", "RIGHT", 0, 60 },
    layoutPoints = {},      -- [Edit Mode layout name] = point
    perLayout = true,
    editMode  = true,       -- show a movable box in Edit Mode
    snap      = true,
    priceSource = "DBMarket", -- TSM price source for auction value
    useTSM    = true,
    auctionRarity = { [0] = false }, -- [quality] = false: count those at vendor value in the auction total (greys by default)
    blacklist = {},         -- [itemID] = name: always vendor value in the auction total
    notableQuality = 2,     -- notable drops: this rarity or better (2 = green)
    notableValue = 10000,   -- ...or worth at least this much at the auction house (copper)
    lockoutLimit = 5,       -- WoW Forever: 5 dungeon entries per hour since the Nov 20, 2026 hotfix
    lockoutScope = "account", -- "account" counts every character; "character" counts this one
    historySize = 50,       -- dungeon runs and outdoor sessions kept for the history window
    sections  = {},         -- [section key] = false to hide it
    rows      = {},         -- ["section.row"] = false to hide one line
    maxHeight = 420,        -- the drawer never grows taller than this; longer pages scroll inside it
    showTitle = true,       -- the "SessionLedger" title and lock at the top
    showTab   = true,       -- the small tab on the screen edge (the edge still works without it)
    hoverOpen = true,       -- slide out when the mouse touches the edge (off: only the tab, a key or /sledger toggle)
    edge      = "auto",     -- "auto" (nearest), "LEFT", "RIGHT", "TOP" or "BOTTOM"
    tabPosition = "start",  -- where along the edge the tab sits: "start", "middle" or "end"
    showHeaders = true,     -- section headings
    historyShown = 5,       -- finished runs listed on the panel
    notableShown = 3,       -- drops listed under a total (This run, Outdoors, Since login)
    repShown  = 6,          -- factions listed on the Reputation page
    -- which items count at auction value: "30d" / "ever" (items you've sold there), "minbuyout"
    -- (TSM's lowest buyout beats vendor by more than auctionMargin), or "off" (all of them)
    auctionOnlySold = "30d",
    auctionMargin = 500,    -- "minbuyout": within this much of vendor (copper) still counts at vendor
    auctionCheckSource = "DBMinBuyout", -- "minbuyout": the TSM price compared with vendor
    logging   = true,       -- the session log
    logKeep   = 30,         -- sessions kept in game (older ones: archive them on the computer)
    logMax    = 5000,       -- events per session
    -- pages: the panel shows one page at a time; the mouse wheel or the arrows turn them
    pageOrder = {           -- per view; pages not in a list are added at the end
        dungeon = { "run", "rep", "login", "ahsales", "character", "outdoor", "history" },
        outdoor = { "outdoor", "rep", "login", "ahsales", "character", "history" },
    },
    pageHidden = { ["dungeon.history"] = true }, -- ["view.page"] = true to leave a page out
    page      = {},         -- [view] = the page last shown
    loopPages = true,       -- turning past the last page goes back to the first
    openLast  = true,       -- open on the page you left (off: always the first page)
    tooltipItems = 8,       -- items listed when you hover a total
    -- data kept for this character
    run       = nil,        -- the run in progress, kept through /reload
    login     = nil,        -- totals since logging on, kept through /reload
    history   = {},         -- finished runs, newest first
    outdoor   = nil,        -- loot outside dungeons this login, and the time spent outside
    outdoorHistory = {},    -- earlier logins' outdoor sessions, newest first
    lastInstance = nil,     -- { mapID, leftAt } for the lockout counter
}

ns.ACCOUNT_DEFAULTS = {
    dbVersion = 1,
    entries   = {},         -- lockout entries: { at = time(), who = "Name-Realm" }
    resets    = {},         -- [Name-Realm] = time() of this character's last instance reset
}

-- Lists in the defaults are taken whole or not at all, never merged entry by entry
-- (a saved page order is one choice; Panel adds any page it's missing at the end).
local LIST_SETTINGS = { pageOrder = true }

local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end
ns.Copy = Copy

local function CopyDefaults(src, dst, top)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then
                dst[k] = Copy(v)
            elseif top and LIST_SETTINGS[k] then
                for view, list in pairs(v) do
                    if type(dst[k][view]) ~= "table" then dst[k][view] = Copy(list) end
                end
            else
                CopyDefaults(v, dst[k])
            end
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

-- DungeonLedger's saved data, if its saved-variable files were carried over: taken once,
-- then dropped so it isn't written again.
local function CarryOver()
    if type(SessionLedgerDB) ~= "table" and type(DungeonLedgerDB) == "table" then
        SessionLedgerDB = DungeonLedgerDB
    end
    if type(SessionLedgerAccountDB) ~= "table" and type(DungeonLedgerAccountDB) == "table" then
        SessionLedgerAccountDB = DungeonLedgerAccountDB
    end
    DungeonLedgerDB, DungeonLedgerAccountDB = nil, nil
end

function ns:InitDB()
    CarryOver()
    if type(SessionLedgerDB) ~= "table" then SessionLedgerDB = {} end
    if type(SessionLedgerAccountDB) ~= "table" then SessionLedgerAccountDB = {} end
    local old = SessionLedgerDB.dbVersion or 1
    CopyDefaults(ns.DEFAULTS, SessionLedgerDB, true)
    CopyDefaults(ns.ACCOUNT_DEFAULTS, SessionLedgerAccountDB)
    -- 1.0 -> 1.1: the history window keeps more; "show" became the two view settings
    if old < 2 then
        if SessionLedgerDB.historySize == 10 then SessionLedgerDB.historySize = 50 end
        SessionLedgerDB.show = nil
        SessionLedgerDB.dbVersion = 2
    end
    -- 1.1 -> 1.2: pages; drops now sit under each total, so fewer are listed
    if old < 3 then
        if SessionLedgerDB.notableShown == 6 then SessionLedgerDB.notableShown = 3 end
        SessionLedgerDB.dbVersion = 3
    end
    ns.db = SessionLedgerDB
    ns.account = SessionLedgerAccountDB
end

-- Settings only; the run, login totals and history are kept.
function ns:ResetSettings()
    local keep = { run = ns.db.run, login = ns.db.login, history = ns.db.history, lastInstance = ns.db.lastInstance,
        outdoor = ns.db.outdoor, outdoorHistory = ns.db.outdoorHistory, blacklist = ns.db.blacklist }
    wipe(SessionLedgerDB)
    for k, v in pairs(keep) do SessionLedgerDB[k] = v end
    CopyDefaults(ns.DEFAULTS, SessionLedgerDB, true)
    ns:Fire("SETTINGS_CHANGED", "all")
end

function ns:Set(key, value)
    ns.db[key] = value
    ns:Fire("SETTINGS_CHANGED", key)
end

function ns:SectionShown(key)
    return ns.db.sections[key] ~= false
end

function ns:RowShown(section, row)
    return ns.db.rows[section .. "." .. row] ~= false
end

function ns:SetRowShown(section, row, shown)
    -- nil means shown (the default), so nothing is saved for lines left on.
    -- (Not "shown and nil or false": in Lua that always gives false.)
    if shown then ns.db.rows[section .. "." .. row] = nil else ns.db.rows[section .. "." .. row] = false end
    ns:Fire("SETTINGS_CHANGED", "rows")
end

-- Current Edit Mode layout name, if the client has Edit Mode.
function ns:LayoutKey()
    local mgr = EditModeManagerFrame
    if mgr and mgr.GetActiveLayoutInfo then
        local ok, info = pcall(mgr.GetActiveLayoutInfo, mgr)
        if ok and type(info) == "table" and info.layoutName then return info.layoutName end
    end
end

function ns:GetPoint()
    local key = ns.db.perLayout and ns:LayoutKey()
    return key and ns.db.layoutPoints[key] or ns.db.point
end

function ns:SavePoint(point)
    local key = ns.db.perLayout and ns:LayoutKey()
    if key then ns.db.layoutPoints[key] = point else ns.db.point = point end
    ns:Fire("SETTINGS_CHANGED", "point")
end

---------------------------------------------------------------------------
-- Event bus
---------------------------------------------------------------------------
local handlers = {}

function ns:On(event, fn)
    handlers[event] = handlers[event] or {}
    table.insert(handlers[event], fn)
end

function ns:Fire(event, ...)
    for _, fn in ipairs(handlers[event] or {}) do
        local ok, err = pcall(fn, ...)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
ns.Media = {
    tooltipBorder = "Interface\\Tooltips\\UI-Tooltip-Border",
    dialogBgDark  = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    tooltipBg     = "Interface\\Tooltips\\UI-Tooltip-Background",
    statusBar     = "Interface\\TargetingFrame\\UI-StatusBar",
}

-- Copper as coins, e.g. "12g 34s 5c" with Blizzard's coin icons.
-- The client refuses negative amounts, so a loss is shown as a red minus and the coins.
function ns.Money(copper)
    copper = math.floor((copper or 0) + 0.5)
    if copper < 0 then return "|cffff5050-|r" .. ns.Money(-copper) end
    if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then
        return C_CurrencyInfo.GetCoinTextureString(copper)
    elseif GetCoinTextureString then
        return GetCoinTextureString(copper)
    end
    return tostring(copper) .. "c"
end

-- Short money for tight spots: "12g 34s", "34s 5c", "5c".
function ns.MoneyShort(copper)
    copper = math.floor((copper or 0) + 0.5)
    local g, s = math.floor(copper / 10000), math.floor(copper % 10000 / 100)
    if g > 0 then return ns.Money(g * 10000 + s * 100) end
    return ns.Money(copper)
end

-- Seconds as "1h 04m", "12m 05s" or "45s".
function ns.Duration(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    local h, m, s = math.floor(seconds / 3600), math.floor(seconds % 3600 / 60), seconds % 60
    if h > 0 then return string.format("%dh %02dm", h, m) end
    if m > 0 then return string.format("%dm %02ds", m, s) end
    return string.format("%ds", s)
end

-- Copper per hour over a number of seconds (nil while too short to mean anything).
function ns.PerHour(copper, seconds)
    if not seconds or seconds < 60 then return nil end
    return copper * 3600 / seconds
end

-- Values the client keeps hidden from addons (newer clients); treated as unknown.
function ns.IsSecret(v)
    return issecretvalue and issecretvalue(v) or false
end

-- 12345 -> "12,345"
function ns.Big(n)
    n = math.floor((n or 0) + 0.5)
    if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
    local s, neg = tostring(math.abs(n)), n < 0
    repeat local k s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2") until k == 0
    return (neg and "-" or "") .. s
end

-- A reputation change as "+350" or "-72", in green or red.
function ns.SignedText(n)
    if n >= 0 then return "|cff40e040+" .. ns.Big(n) .. "|r" end
    return "|cffff5050-" .. ns.Big(-n) .. "|r"
end

function ns.Now() return GetTime() end
function ns.Clock() return time() end

function ns:PlayerKey()
    local name, realm = UnitName("player"), GetRealmName and GetRealmName() or ""
    return (name or "?") .. "-" .. (realm or "")
end

function ns:Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100SessionLedger|r: " .. tostring(msg))
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------
local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_ENTERING_WORLD")
boot:SetScript("OnEvent", function(self, event, arg1, arg2)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        ns:InitDB()
        ns:Fire("INIT")
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- arg1 = isInitialLogin, arg2 = isReloadingUi
        ns:Fire("ENTERING_WORLD", arg1, arg2)
    end
end)
