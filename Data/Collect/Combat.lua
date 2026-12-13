-- Combat collector: kills, your deaths and what you were fighting, dungeon bosses (kills,
-- wipes, fight length), and PvP: players killed while you fought them, honorable kills,
-- battlegrounds (result and your scoreboard line), PvP flagging.
-- WoW: Forever keeps the combat log off-limits to addons (even asking for it is blocked),
-- so kills come from the "<mob> dies, you gain N experience" line and from your target
-- dying while you fight it, and a death notes the enemy you had targeted.
local ADDON, ns = ...
local C, Log = ns.Collect, ns.Log

-- A kill can be seen twice: the target dying, and the XP line. Each one leaves a one-time
-- token by name that the other uses up, so mobs of the same name are still each counted.
local fromTarget, fromXP = {}, {} -- [name] = { times }
local lastFight       -- the hostile unit you last had targeted in combat: { name, level, player, class, race, guid, time }

local function Take(list, name)
    local times = list[name]
    if not times then return false end
    for i, t in ipairs(times) do
        if GetTime() - t < 5 then table.remove(times, i) return true end
    end
    list[name] = nil
    return false
end
local function Leave(list, name)
    list[name] = list[name] or {}
    table.insert(list[name], GetTime())
end

local function Safe(v) if v ~= nil and not ns.IsSecret(v) then return v end end

-- What you're fighting: your target, if it's hostile.
local function ReadTarget()
    if not (UnitExists and UnitExists("target")) then return end
    if UnitCanAttack and not UnitCanAttack("player", "target") then return end
    local isPlayer = UnitIsPlayer and UnitIsPlayer("target") or false
    local _, class = UnitClass("target")
    local race = UnitRace and select(2, UnitRace("target")) or nil
    return { name = Safe(UnitName("target")), level = Safe(UnitLevel("target")), player = isPlayer,
             class = isPlayer and Safe(class) or nil, race = isPlayer and Safe(race) or nil,
             guid = Safe(UnitGUID("target")), time = GetTime() }
end

local function InCombat() return UnitAffectingCombat and UnitAffectingCombat("player") end

-- "Razorfen Thornweaver dies, you gain 412 experience."
local function OnKillChat(msg)
    if type(msg) ~= "string" or ns.IsSecret(msg) then return end
    local who = msg:match("^(.-) dies, ")
    if not who then return end
    if Take(fromTarget, who) then return end -- already counted when your target died
    local t = lastFight and lastFight.name == who and GetTime() - lastFight.time < 10 and lastFight or nil
    Leave(fromXP, who)
    Log.Add("kill", { who = who, lvl = t and t.level })
end
C.OnKillChat = OnKillChat

-- Your target died: a kill if you were fighting it (mobs that give no XP, and players).
local function OnTargetHealth()
    if not (UnitExists and UnitExists("target") and UnitIsDead and UnitIsDead("target")) then return end
    local t = lastFight
    local guid = Safe(UnitGUID("target"))
    if not t or t.dead or (guid and t.guid ~= guid) or GetTime() - t.time > 15 then return end
    t.dead = true -- once per target
    if t.player then
        Log.Add("pvpkill", { who = t.name, lvl = t.level, cls = t.class, race = t.race })
    else
        if Take(fromXP, t.name) then return end -- the XP line came first and counted it
        Leave(fromTarget, t.name)                -- the XP line (if any) will be skipped
        Log.Add("kill", { who = t.name, lvl = t.level })
    end
end
C.OnTargetHealth = OnTargetHealth

local function OnPlayerDead()
    local t = lastFight and GetTime() - lastFight.time < 15 and lastFight or nil
    local fields = { who = t and t.name }
    if t and t.player then fields.pvp, fields.cls, fields.race = 1, t.class, t.race end
    local _, avg = ns.Gear and ns.Gear.Durability()
    fields.dura = avg and math.floor(avg + 0.5) or nil
    Log.Add("death", fields)
end
C.OnPlayerDead = OnPlayerDead

function C.NoteTarget()
    if InCombat() then
        local t = ReadTarget()
        if t and t.name and not (UnitIsDead and UnitIsDead("target")) then
            if lastFight and lastFight.guid and lastFight.guid == t.guid then lastFight.time = t.time
            else lastFight = t end
        end
    end
end

---------------------------------------------------------------------------
-- Bosses
---------------------------------------------------------------------------
local encounter -- { id, name, start }
local wipes = {} -- [encounterID] = wipes this session

local function OnEncounter(event, id, name, difficulty, size, success)
    if event == "ENCOUNTER_START" then
        encounter = { id = id, name = name, start = GetTime() }
    elseif event == "ENCOUNTER_END" then
        local dur = encounter and encounter.id == id and math.floor(GetTime() - encounter.start + 0.5) or nil
        encounter = nil
        if success == 1 then
            Log.Add("boss", { who = name, win = 1, dur = dur, wipes = wipes[id] })
            wipes[id] = nil
        else
            wipes[id] = (wipes[id] or 0) + 1
            Log.Add("boss", { who = name, win = 0, dur = dur, wipes = wipes[id] })
        end
    end
end
C.OnEncounter = OnEncounter

---------------------------------------------------------------------------
-- Honor and battlegrounds
---------------------------------------------------------------------------
local function OnHonor(msg)
    if type(msg) ~= "string" then return end
    local who = msg:match("^(.-) dies")
    local amount
    for n in msg:gmatch("(%d+)") do amount = tonumber(n) end
    if who then Log.Add("hk", { who = who, honor = amount })
    elseif amount then Log.Add("hk", { honor = amount, what = "award" }) end
end
C.OnHonor = OnHonor

local battle -- { name, start }
local function MyScore()
    if not (GetNumBattlefieldScores and GetBattlefieldScore) then return {} end
    local me = UnitName("player")
    for i = 1, GetNumBattlefieldScores() do
        local name, kb, hk, deaths, honor = GetBattlefieldScore(i)
        if name and (name == me or name:match("^([^-]+)") == me) then
            return { kb = kb, hks = hk, deaths = deaths, honor = honor }
        end
    end
    return {}
end

local function OnBattlefield(event)
    if not GetBattlefieldStatus then return end
    if event == "UPDATE_BATTLEFIELD_SCORE" then
        local winner = GetBattlefieldWinner and GetBattlefieldWinner()
        if battle and winner and not battle.ended then
            battle.ended = true
            local mine = UnitFactionGroup("player") == "Horde" and 0 or 1
            local fields = MyScore()
            fields.bg, fields.win, fields.dur = battle.name, winner == mine and 1 or 0, math.floor(GetTime() - battle.start + 0.5)
            Log.Add("bg", fields)
        end
        return
    end
    local active
    for i = 1, (GetMaxBattlefieldID and GetMaxBattlefieldID() or 3) do
        local status, mapName = GetBattlefieldStatus(i)
        if status == "active" then active = mapName end
    end
    if active and not battle then
        battle = { name = active, start = GetTime() }
        Log.Add("bgjoin", { bg = active })
    elseif not active and battle then
        if not battle.ended then Log.Add("bgleave", { bg = battle.name, dur = math.floor(GetTime() - battle.start + 0.5) }) end
        battle = nil
    end
end

local flagged
local function OnFlags()
    local on = UnitIsPVP and UnitIsPVP("player") and true or false
    if flagged ~= nil and on ~= flagged then Log.Add("pvpflag", { on = on and 1 or 0 }) end
    flagged = on
end

local f = CreateFrame("Frame")
-- Only events any addon may use (no combat log: see the top of this file).
for _, ev in ipairs({ "CHAT_MSG_COMBAT_XP_GAIN", "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_DEAD",
                      "ENCOUNTER_START", "ENCOUNTER_END", "CHAT_MSG_COMBAT_HONOR_GAIN",
                      "UPDATE_BATTLEFIELD_STATUS", "UPDATE_BATTLEFIELD_SCORE", "PLAYER_FLAGS_CHANGED", "UNIT_FACTION",
                      "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED" }) do
    f:RegisterEvent(ev)
end
f:RegisterUnitEvent("UNIT_HEALTH", "target")
f:RegisterUnitEvent("UNIT_FLAGS", "target")
f:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_COMBAT_XP_GAIN" then OnKillChat((...))
    elseif event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_REGEN_DISABLED" then C.NoteTarget()
    elseif event == "UNIT_HEALTH" or event == "UNIT_FLAGS" then
        C.NoteTarget()
        OnTargetHealth()
    elseif event == "PLAYER_DEAD" then OnPlayerDead()
    elseif event == "ENCOUNTER_START" or event == "ENCOUNTER_END" then OnEncounter(event, ...)
    elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then OnHonor((...))
    elseif event == "UPDATE_BATTLEFIELD_STATUS" or event == "UPDATE_BATTLEFIELD_SCORE" then OnBattlefield(event)
    elseif event == "PLAYER_FLAGS_CHANGED" or event == "UNIT_FACTION" then
        local unit = ...
        if event == "PLAYER_FLAGS_CHANGED" or unit == "player" then OnFlags() end
    elseif event == "PLAYER_ENTERING_WORLD" then
        flagged = UnitIsPVP and UnitIsPVP("player") and true or false
        OnBattlefield(event)
    elseif event == "PLAYER_REGEN_ENABLED" then
        fromTarget, fromXP = {}, {}
    end
end)
C.combatFrame = f

---------------------------------------------------------------------------
-- How they read in the log
---------------------------------------------------------------------------
local function PlayerText(e)
    local parts = {}
    if e.cls then parts[#parts + 1] = e.cls:sub(1, 1) .. e.cls:sub(2):lower() end
    if e.lvl then parts[#parts + 1] = tostring(e.lvl) end
    if e.race then parts[#parts + 1] = e.race end
    return (e.who or "?") .. (#parts > 0 and (" (" .. table.concat(parts, ", ") .. ")") or "")
end

Log.Kind({ key = "kill", cat = "Kills",
    Text = function(e) return "Killed " .. (e.who or "?") .. (e.lvl and (" (" .. e.lvl .. ")") or ""), nil end,
    Sum = function(e, s) s.kills = (s.kills or 0) + 1 end,
})

Log.Kind({ key = "death", cat = "Deaths",
    Category = function(e) return e.pvp == 1 and "PvP" or "Deaths" end,
    Text = function(e)
        local by = e.who and (e.pvp == 1 and PlayerText(e) or e.who)
        return "|cffff5050" .. (by and ("Died fighting " .. by) or "Died") .. "|r",
            e.dura and ("|cffff5050durability " .. e.dura .. "%|r") or nil
    end,
    Sum = function(e, s) s.deaths = (s.deaths or 0) + 1 end,
})

Log.Kind({ key = "boss", cat = "Kills",
    Text = function(e)
        if e.win == 1 then
            return "Boss down: " .. (e.who or "?") .. ((e.wipes or 0) > 0 and (" · " .. e.wipes .. (e.wipes == 1 and " wipe" or " wipes")) or "") .. (e.dur and (" · " .. ns.Duration(e.dur)) or ""), nil
        end
        return "|cffff5050Wipe on " .. (e.who or "?") .. "|r" .. (e.dur and (" · " .. ns.Duration(e.dur)) or ""), nil
    end,
})

Log.Kind({ key = "pvpkill", cat = "PvP",
    Text = function(e) return "Killed in PvP: " .. PlayerText(e), nil end,
    Sum = function(e, s) s.pvpKills = (s.pvpKills or 0) + 1 end,
})

Log.Kind({ key = "hk", cat = "PvP",
    Text = function(e)
        if e.who then return "Honorable kill: " .. e.who, e.honor and ("+" .. e.honor .. " Honor") or nil end
        return "Honor awarded", e.honor and ("+" .. e.honor .. " Honor") or nil
    end,
})

Log.Kind({ key = "bgjoin", cat = "PvP", Text = function(e) return "Entered " .. (e.bg or "a battleground"), nil end })
Log.Kind({ key = "bgleave", cat = "PvP", Text = function(e) return "Left " .. (e.bg or "the battleground") .. (e.dur and (" · " .. ns.Duration(e.dur)) or ""), nil end })
Log.Kind({ key = "bg", cat = "PvP",
    Text = function(e)
        local res = e.win == 1 and "|cff40e040Victory|r" or "|cffff5050Defeat|r"
        local line = {}
        if e.kb then line[#line + 1] = e.kb .. " killing blows" end
        if e.hks then line[#line + 1] = e.hks .. " honorable kills" end
        if e.deaths then line[#line + 1] = e.deaths .. " deaths" end
        return res .. ": " .. (e.bg or "?") .. (e.dur and (" · " .. ns.Duration(e.dur)) or "") .. (#line > 0 and (" · " .. table.concat(line, ", ")) or ""),
            e.honor and ("+" .. e.honor .. " Honor") or nil
    end,
})
Log.Kind({ key = "pvpflag", cat = "PvP", Text = function(e) return e.on == 1 and "Flagged for PvP" or "No longer flagged for PvP", nil end })
