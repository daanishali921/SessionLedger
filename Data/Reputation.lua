-- Reputation: notices every reputation change and fires REP_CHANGED (name, factionID, delta).
-- Reads factions the way Forever's own Reputation window does (C_Reputation), like
-- ProgressionToast: a scan remembers each faction's standing, and the next scan's difference
-- is the change. A chat line ("Reputation with X increased by N.") catches factions the scan
-- can't see (a header without its own bar, or one under a header that was never opened).
-- Also the standing helpers the panel's reputation bars use.
local ADDON, ns = ...

local Rep = {}
ns.Rep = Rep

local MAX_REACTION = 8 -- Exalted
local STANDINGS = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

local known = {}     -- [factionID] = { standing, reaction, name }
local byName = {}    -- [name] = factionID
local lastSeen = {}  -- [name] = GetTime() of the last change counted, so chat doesn't count it twice
local primed = false

---------------------------------------------------------------------------
-- Standing helpers (shared with ProgressionToast's reputation style)
---------------------------------------------------------------------------
-- Standing name as the game shows it ("Friendly"), gendered where the language needs it.
function Rep.Standing(reaction)
    if not reaction then return "" end
    if GetText then
        local gender = UnitSex and UnitSex("player") or nil
        local ok, s = pcall(GetText, "FACTION_STANDING_LABEL" .. reaction, gender)
        if ok and type(s) == "string" and s ~= "" then return s end
    end
    return _G["FACTION_STANDING_LABEL" .. reaction] or STANDINGS[reaction] or ""
end

-- Blizzard's standing colours, with their classic values when the client has none.
local FALLBACK = {
    { 0.8, 0.3, 0.22 }, { 0.8, 0.3, 0.22 }, { 0.75, 0.27, 0 }, { 0.9, 0.7, 0 },
    { 0, 0.6, 0.1 }, { 0, 0.6, 0.1 }, { 0, 0.6, 0.1 }, { 0, 0.6, 0.1 },
}
function Rep.Color(reaction)
    local c = type(FACTION_BAR_COLORS) == "table" and FACTION_BAR_COLORS[reaction]
    if type(c) == "table" and c.r then return c.r, c.g, c.b end
    c = FALLBACK[reaction] or FALLBACK[4]
    return c[1], c[2], c[3]
end

local function ByIndex(i)
    local ok, fd = pcall(C_Reputation.GetFactionDataByIndex, i)
    return ok and fd or nil
end

local function ByID(id)
    if not (id and C_Reputation and C_Reputation.GetFactionDataByID) then return end
    local ok, fd = pcall(C_Reputation.GetFactionDataByID, id)
    return ok and fd or nil
end

local function Usable(fd)
    if type(fd) ~= "table" or not fd.factionID or fd.factionID == 0 then return false end
    if fd.isHeader and not fd.isHeaderWithRep then return false end
    for _, k in ipairs({ "factionID", "name", "reaction", "currentStanding", "currentReactionThreshold", "nextReactionThreshold" }) do
        if fd[k] == nil or ns.IsSecret(fd[k]) then return false end
    end
    return true
end

-- A faction's bar right now, the way the Reputation window normalises it:
-- { name, reaction, rank, max, capped } (rank and max within the current standing).
function Rep.Info(id)
    local fd = ByID(id)
    if not Usable(fd) then return end
    if fd.reaction >= MAX_REACTION then
        return { name = fd.name, reaction = fd.reaction, rank = 1, max = 1, capped = true }
    end
    return { name = fd.name, reaction = fd.reaction,
             rank = fd.currentStanding - fd.currentReactionThreshold,
             max = fd.nextReactionThreshold - fd.currentReactionThreshold, capped = false }
end

function Rep.IDFor(name) return byName[name] end

-- The faction shown on the experience bar.
function Rep.IsWatched(id)
    if not (id and C_Reputation and C_Reputation.GetWatchedFactionData) then return false end
    local ok, fd = pcall(C_Reputation.GetWatchedFactionData)
    return ok and type(fd) == "table" and fd.factionID == id or false
end

function Rep.Watch(id)
    if not (id and C_Reputation) then return end
    if C_Reputation.SetWatchedFactionByID then
        pcall(C_Reputation.SetWatchedFactionByID, id)
    elseif C_Reputation.SetWatchedFactionByIndex and C_Reputation.GetNumFactions then
        for i = 1, C_Reputation.GetNumFactions() or 0 do
            local fd = ByIndex(i)
            if fd and fd.factionID == id then pcall(C_Reputation.SetWatchedFactionByIndex, i) return end
        end
    end
end

---------------------------------------------------------------------------
-- Noticing changes
---------------------------------------------------------------------------
local function Count(name, id, delta)
    if delta == 0 then return end
    lastSeen[name] = GetTime()
    ns:Fire("REP_CHANGED", name, id, delta)
end

local function Consider(fd)
    if not Usable(fd) then return end
    local id, old = fd.factionID, known[fd.factionID]
    known[id] = { standing = fd.currentStanding, reaction = fd.reaction, name = fd.name }
    byName[fd.name] = id
    if primed and old and fd.currentStanding ~= old.standing then
        Count(fd.name, id, fd.currentStanding - old.standing)
    end
end

local function Scan()
    if not (C_Reputation and C_Reputation.GetNumFactions) then return end
    local n = C_Reputation.GetNumFactions()
    if not n or ns.IsSecret(n) then return end
    local seen = {}
    for i = 1, n do
        local fd = ByIndex(i)
        if fd and fd.factionID then
            seen[fd.factionID] = true
            Consider(fd)
        end
    end
    -- factions under collapsed headers: look them up directly
    for id in pairs(known) do
        if not seen[id] then Consider(ByID(id)) end
    end
    primed = true
end
Rep.Scan = Scan

local queued = false
local function QueueScan()
    if queued then return end
    queued = true
    C_Timer.After(0.1, function() queued = false Scan() end)
end

-- "Reputation with %s increased by %d." -> a Lua pattern
local patterns
local function Pattern(fmt)
    if type(fmt) ~= "string" then return end
    local s = fmt:gsub("%%%d?%$?s", "\1"):gsub("%%%d?%$?d", "\2")
    s = s:gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0")
    return "^" .. s:gsub("\1", "(.+)"):gsub("\2", "(%%d+)") .. "$"
end

local function OnChat(msg)
    if not msg or ns.IsSecret(msg) then return end
    if not patterns then
        patterns = {}
        for _, g in ipairs({ { "FACTION_STANDING_INCREASED", 1, "Reputation with %s increased by %d." },
                             { "FACTION_STANDING_DECREASED", -1, "Reputation with %s decreased by %d." } }) do
            local p = Pattern(_G[g[1]] or g[3])
            if p then table.insert(patterns, { p, g[2] }) end
        end
    end
    for _, p in ipairs(patterns) do
        local name, amount = msg:match(p[1])
        amount = tonumber(amount)
        if name and amount then
            Scan() -- usually counts it from the faction data
            if lastSeen[name] and GetTime() - lastSeen[name] < 1 then return end
            local id = byName[name]
            if id then
                -- a faction we can read: its data is the count (a later scan catches it
                -- if the data hasn't caught up yet), so the chat line never counts twice
                Consider(ByID(id))
                return
            end
            -- not in the faction data (a header without a bar): count it from the chat line
            Count(name, nil, amount * p[2])
            return
        end
    end
end
Rep.OnChat = OnChat

ns:On("INIT", function()
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:RegisterEvent("UPDATE_FACTION")
    f:RegisterEvent("CHAT_MSG_COMBAT_FACTION_CHANGE")
    f:SetScript("OnEvent", function(_, event, arg1)
        if event == "PLAYER_ENTERING_WORLD" then Scan()
        elseif event == "CHAT_MSG_COMBAT_FACTION_CHANGE" then OnChat(arg1)
        else QueueScan() end
    end)
end)
