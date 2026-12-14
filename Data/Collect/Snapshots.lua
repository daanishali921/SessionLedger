-- Snapshots: your character at the start and end of each session: level, XP, gold, what's
-- in your bags and bank (at auction value where it sells, else vendor), net worth, time
-- played, profession and skill levels, Honor and Rank Points. Also away time: AFK, or no
-- movement or action for 5 minutes, logged when you come back and left out of per-hour.
local ADDON, ns = ...
local C, Log = ns.Collect, ns.Log

local CONTAINER = C_Container or {}
local NumSlots = CONTAINER.GetContainerNumSlots or GetContainerNumSlots

local function Link(bag, slot)
    if CONTAINER.GetContainerItemInfo then
        local info = CONTAINER.GetContainerItemInfo(bag, slot)
        if info then return info.hyperlink, info.stackCount end
        return
    end
    if GetContainerItemInfo then
        local _, count, _, _, _, _, link = GetContainerItemInfo(bag, slot)
        return link, count
    end
end

-- What a set of bags is worth (each item at what you'd get for it).
local function BagsWorth(bags)
    local total = 0
    for _, bag in ipairs(bags) do
        for slot = 1, (NumSlots and NumSlots(bag) or 0) do
            local link, count = Link(bag, slot)
            if link then total = total + ns.Prices.Worth(link) * (count or 1) end
        end
    end
    return math.floor(total + 0.5)
end

local function CarriedBags()
    local out = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do out[#out + 1] = bag end
    return out
end

-- The bank can only be read while it's open; its worth is remembered until next time.
local function BankBags()
    local out = { BANK_CONTAINER or -1 }
    local first = (NUM_BAG_SLOTS or 4) + 1
    for bag = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do out[#out + 1] = bag end
    return out
end

function C.RefreshBank()
    ns.db.bankWorth = BagsWorth(BankBags())
    ns.db.bankSeen = ns.Clock()
end

-- Profession and skill levels: "Lockpicking 177, Fishing 120, ..."
local function Skills()
    if not (GetNumSkillLines and GetSkillLineInfo) then return nil end
    local parts = {}
    for i = 1, GetNumSkillLines() do
        local name, isHeader, _, rank, _, _, max = GetSkillLineInfo(i)
        if name and not isHeader and rank and max and max > 1 then parts[#parts + 1] = name .. " " .. rank end
    end
    return #parts > 0 and table.concat(parts, ", ") or nil
end

-- A currency's amount by name ("Honor", "Rank Points"), if the game has one.
local function CurrencyByName(pattern)
    if not (C_CurrencyInfo and C_CurrencyInfo.GetCurrencyListSize) then return nil end
    for i = 1, C_CurrencyInfo.GetCurrencyListSize() do
        local ok, info = pcall(C_CurrencyInfo.GetCurrencyListInfo, i)
        if ok and info and not info.isHeader and info.name and info.name:lower():find(pattern) then return info.quantity end
    end
end

-- Time played: asked for once at each login, openly (the game prints its usual "Total time
-- played" line in chat). Doing it quietly would mean changing Blizzard's chat code, which the
-- game treats as tampering ("blocked from an action").
local played, playedLevel = nil, nil
local function AskPlayed()
    if RequestTimePlayed then RequestTimePlayed() end
end

-- Gold and bags as last seen while playing. When you log out (not /reload) the game has
-- already emptied them: GetMoney() is 0 and the bags read as empty, so the "end" snapshot
-- takes these instead.
local lastGold, lastBags

local function Measure()
    lastGold, lastBags = GetMoney(), BagsWorth(CarriedBags())
    return lastGold, lastBags
end
C.MeasureWorth = Measure

local measurePending
local function MeasureSoon() -- gold and bags change in bursts: measure once they settle
    if measurePending then return end
    measurePending = true
    C_Timer.After(2, function() measurePending = nil Measure() end)
end
C.MeasureSoon = MeasureSoon

function C.Snapshot(what)
    local prevGold, prevBags = lastGold, lastBags
    local gold, bags = Measure()
    local stale
    if what == "end" and gold == 0 and bags == 0 and prevGold and (prevGold > 0 or prevBags > 0) then
        gold, bags, stale = prevGold, prevBags, 1
        lastGold, lastBags = prevGold, prevBags
    end
    local bank = ns.db.bankWorth or 0
    return Log.Add("snapshot", {
        what = what, lvl = UnitLevel("player"), xpnow = UnitXP("player"), gold = gold, bags = bags, bank = bank,
        net = gold + bags + bank, played = played, lvlplayed = playedLevel, seen = stale,
        honor = CurrencyByName("honor"), rank = CurrencyByName("rank point"), note = Skills(),
    })
end

---------------------------------------------------------------------------
-- Away time
---------------------------------------------------------------------------
local IDLE_AFTER = 300
local lastActive, lastX, lastY, away = nil, nil, nil, nil

local function Active() lastActive = GetTime() end

local function CheckIdle()
    if not lastActive then lastActive = GetTime() end
    local x, y = Log.Position()
    if x ~= lastX or y ~= lastY or (UnitAffectingCombat and UnitAffectingCombat("player")) then
        lastX, lastY = x, y
        Active()
    end
    local afk = UnitIsAFK and UnitIsAFK("player")
    if away and away.afk and not afk then Active() end -- AFK ends when you do something
    local idle = afk or (GetTime() - lastActive >= IDLE_AFTER)
    if idle and not away then
        away = { start = afk and GetTime() or lastActive, afk = afk }
    elseif not idle and away then
        local dur = math.floor(GetTime() - away.start + 0.5)
        local sess = Log.Current()
        if sess then sess.away = (sess.away or 0) + dur end
        Log.Add("away", { dur = dur, afk = away.afk and 1 or nil })
        away = nil
    end
end
C.CheckIdle = CheckIdle

---------------------------------------------------------------------------
-- When
---------------------------------------------------------------------------
local f = CreateFrame("Frame")
for _, ev in ipairs({ "TIME_PLAYED_MSG", "BANKFRAME_OPENED", "PLAYERBANKSLOTS_CHANGED", "BAG_UPDATE_DELAYED",
                      "PLAYER_STARTED_MOVING", "UNIT_SPELLCAST_SUCCEEDED", "LOOT_OPENED", "PLAYER_FLAGS_CHANGED",
                      "PLAYER_MONEY" }) do
    pcall(f.RegisterEvent, f, ev)
end
f:SetScript("OnEvent", function(_, event, a, b)
    if event == "BAG_UPDATE_DELAYED" or event == "PLAYER_MONEY" then MeasureSoon() end
    if event == "TIME_PLAYED_MSG" then played, playedLevel = a, b
    elseif event == "BANKFRAME_OPENED" or ((event == "PLAYERBANKSLOTS_CHANGED" or event == "BAG_UPDATE_DELAYED") and C.IsOpen("bank")) then
        C.RefreshBank()
    elseif event == "PLAYER_FLAGS_CHANGED" then CheckIdle()
    else Active() end
end)

ns:On("LOG_SESSION_STARTED", function()
    AskPlayed()
    C_Timer.After(4, function() C.Snapshot("start") end) -- item info and prices have loaded by then
end)
ns:On("LOG_LOGOUT", function() C.Snapshot("end") end)
ns:On("INIT", function()
    if C_Timer.NewTicker then C_Timer.NewTicker(5, CheckIdle) end
end)

---------------------------------------------------------------------------
-- How they read in the log
---------------------------------------------------------------------------
Log.Kind({ key = "snapshot", cat = "Snapshots", Band = true,
    Text = function(e)
        local head = e.what == "start" and "Session started" or "Session ended"
        local parts = { head, "Level " .. (e.lvl or "?"), ns.MoneyShort(e.gold or 0) .. " gold",
                        "net worth " .. ns.MoneyShort(e.net or 0) }
        return table.concat(parts, " · "), nil
    end,
    Sum = function(e, s)
        if e.what == "start" and not s.netStart then s.netStart, s.lvlStart = e.net, e.lvl end
        -- an "end" with no gold and empty bags was taken after the game emptied them at logout
        -- (before 1.3.1): not real, so it's skipped
        local empty = (e.gold or 0) == 0 and (e.bags or 0) == 0 and (e.bank or 0) == 0
        if e.what == "end" and not (empty and (s.netStart or 0) > 0) then s.netEnd = e.net end
        s.lvlEnd = math.max(s.lvlEnd or 0, e.lvl or 0)
    end,
})

Log.Kind({ key = "away", cat = "Other",
    Text = function(e) return "|cff888888" .. (e.afk == 1 and "AFK" or "Away") .. " for " .. ns.Duration(e.dur or 0) .. " (not counted in per hour)|r", nil end,
    Sum = function(e, s) s.away = (s.away or 0) + (e.dur or 0) end,
})
