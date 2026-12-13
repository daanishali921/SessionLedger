-- World collector: quests (accepted, turned in with rewards, abandoned), places (zones,
-- subzones, contested zones, dungeon entries, leaves and resets, flights and how long
-- they took), and your group (who joins and leaves, your loot rolls and what you won).
local ADDON, ns = ...
local C, Log = ns.Collect, ns.Log

---------------------------------------------------------------------------
-- Quests
---------------------------------------------------------------------------
local titles = {} -- [questID] = title, kept while it's in the quest log

local function TitleFor(id, index)
    if not id then return nil end
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local ok, t = pcall(C_QuestLog.GetTitleForQuestID, id)
        if ok and t then titles[id] = t return t end
    end
    if index and GetQuestLogTitle then
        local t = GetQuestLogTitle(index)
        if t then titles[id] = t return t end
    end
    return titles[id]
end

local function ScanQuestLog()
    if not GetNumQuestLogEntries then return end
    for i = 1, GetNumQuestLogEntries() do
        local title, _, _, isHeader, _, _, _, id = GetQuestLogTitle(i)
        if title and not isHeader and id then titles[id] = title end
    end
end

---------------------------------------------------------------------------
-- Group
---------------------------------------------------------------------------
local roster = {} -- [name] = "Warrior 36"

local function Members()
    local out = {}
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    local prefix = IsInRaid and IsInRaid() and "raid" or "party"
    local count = prefix == "raid" and n or math.max(0, n - 1)
    for i = 1, count do
        local unit = prefix .. i
        local name = UnitName(unit)
        if name and name ~= UnitName("player") then
            local class = UnitClass(unit)
            out[name] = (class or "?") .. " " .. (UnitLevel(unit) or "?")
            C.RememberUnit(unit)
        end
    end
    return out
end

local function OnRoster()
    local now = Members()
    for name, info in pairs(now) do
        if not roster[name] then Log.Add("group", { what = "join", who = name, note = info }) end
    end
    for name in pairs(roster) do
        if not now[name] then Log.Add("group", { what = "leave", who = name }) end
    end
    roster = now
end

function C.GroupText()
    local parts = {}
    for name, info in pairs(roster) do parts[#parts + 1] = name .. " (" .. info .. ")" end
    table.sort(parts)
    return #parts > 0 and table.concat(parts, ", ") or nil
end

-- loot rolls: your choice, your roll, what you won
local ROLL_TYPES = { [0] = "pass", [1] = "need", [2] = "greed", [3] = "disenchant" }
local function OnRollChoice(rollID, rollType)
    local link = GetLootRollItemLink and GetLootRollItemLink(rollID)
    if link then Log.Add("roll", { what = ROLL_TYPES[rollType] or "roll", item = tostring(link):match("%[(.-)%]") }) end
end
if hooksecurefunc and RollOnLoot then pcall(hooksecurefunc, "RollOnLoot", OnRollChoice) end
C.OnRollChoice = OnRollChoice

local YOU_WON = C.GlobalPattern("LOOT_ROLL_YOU_WON", "You won: %s")
local function OnLootChat(msg)
    if type(msg) ~= "string" then return end
    local won = YOU_WON and msg:match(YOU_WON)
    if won then Log.Add("roll", { what = "won", item = won:match("%[(.-)%]") or won }) return end
    -- "Greed Roll - 87 for [Item] by You"
    local kind, n, item, by = msg:match("^(%a+) Roll %- (%d+) for (.+) by (.+)$")
    if kind and (by == "You" or by == UnitName("player")) then
        Log.Add("roll", { what = "rolled", item = item:match("%[(.-)%]") or item, roll = tonumber(n), note = kind:lower() })
    end
end
C.OnLootChat = OnLootChat

---------------------------------------------------------------------------
-- Places and travel
---------------------------------------------------------------------------
local onTaxi

local lastZone, lastSub
local function OnZone(newArea)
    local z = GetRealZoneText and GetRealZoneText() or nil
    local sub = GetSubZoneText and GetSubZoneText() or nil
    if z == lastZone and sub == lastSub then return end -- the game sends several events per move
    local zoneChanged = z ~= lastZone
    lastZone, lastSub = z, sub
    if newArea or zoneChanged then Log.Add("zone", { pvpz = GetZonePVPInfo and GetZonePVPInfo() or nil })
    elseif sub and sub ~= "" then Log.Add("subzone", {}) end
end

local f = CreateFrame("Frame")
for _, ev in ipairs({ "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_LOG_UPDATE", "GROUP_ROSTER_UPDATE", "CHAT_MSG_LOOT",
                      "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_CONTROL_LOST",
                      "PLAYER_CONTROL_GAINED", "PLAYER_ENTERING_WORLD" }) do
    pcall(f.RegisterEvent, f, ev)
end
f:SetScript("OnEvent", function(_, event, a, b, c)
    if event == "QUEST_ACCEPTED" then
        local id = b or a -- (questLogIndex, questID) on older clients, (questID) on newer
        Log.Add("quest", { what = "accept", qid = id, quest = TitleFor(id, b and a or nil) })
    elseif event == "QUEST_TURNED_IN" then
        local title = TitleFor(a)
        C.questXPAt, C.questTitle = GetTime(), title
        C.questMoneyAt, C.questMoney = GetTime(), c
        Log.Add("quest", { what = "done", qid = a, quest = title, xp = b, c = c })
    elseif event == "QUEST_LOG_UPDATE" then ScanQuestLog()
    elseif event == "GROUP_ROSTER_UPDATE" then OnRoster()
    elseif event == "CHAT_MSG_LOOT" then OnLootChat(a)
    elseif event == "ZONE_CHANGED_NEW_AREA" then OnZone(true)
    elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then OnZone(false)
    elseif event == "PLAYER_CONTROL_LOST" then
        C_Timer.After(0.5, function()
            if UnitOnTaxi and UnitOnTaxi("player") and not onTaxi then
                onTaxi = { start = GetTime(), to = C.flightAt and GetTime() - C.flightAt < 5 and C.flightTo or nil }
            end
        end)
    elseif event == "PLAYER_CONTROL_GAINED" then
        if onTaxi then
            Log.Add("flight", { item = onTaxi.to, dur = math.floor(GetTime() - onTaxi.start + 0.5) })
            onTaxi = nil
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        lastZone, lastSub = GetRealZoneText and GetRealZoneText() or nil, GetSubZoneText and GetSubZoneText() or nil
        roster = Members()
        ScanQuestLog()
    end
end)
C.worldFrame = f

local function AbandonHook()
    local name = GetAbandonQuestName and GetAbandonQuestName()
    Log.Add("quest", { what = "abandon", quest = name })
end
if hooksecurefunc then
    if AbandonQuest then pcall(hooksecurefunc, "AbandonQuest", AbandonHook) end
    if C_QuestLog and C_QuestLog.AbandonQuest then pcall(hooksecurefunc, C_QuestLog, "AbandonQuest", AbandonHook) end
end

-- dungeons, from the run tracker
ns:On("INSTANCE_ENTERED", function(mapID, fresh)
    local used, limit = ns.Lockouts.Status()
    local name = GetInstanceInfo and GetInstanceInfo() or nil
    Log.Add("instance", { what = fresh and "enter" or "back", inst = name, used = used, limit = limit })
end)
ns:On("INSTANCE_LEFT", function() Log.Add("instance", { what = "leave", inst = ns.Runs.Current() and ns.Runs.Current().name }) end)
ns:On("INSTANCE_RESET", function() Log.Add("instance", { what = "reset" }) end)
ns:On("RUN_STARTED", function(run) Log.Add("run", { what = "start", inst = run.name, note = C.GroupText() }) end)
ns:On("RUN_FINISHED", function(run)
    local entry = ns.db.history[1]
    Log.Add("run", { what = "end", inst = run.name, c = entry and ns.Runs.Total(entry) or nil, dur = entry and entry.duration or nil })
end)

---------------------------------------------------------------------------
-- How they read in the log
---------------------------------------------------------------------------
Log.Kind({ key = "quest", cat = "Quests",
    Text = function(e)
        if e.what == "accept" then return "Quest accepted: " .. (e.quest or "?"), nil end
        if e.what == "abandon" then return "Quest abandoned: " .. (e.quest or "?"), nil end
        local reward = {}
        if e.xp and e.xp > 0 then reward[#reward + 1] = "+" .. ns.Big(e.xp) .. " XP" end
        if e.c and e.c > 0 then reward[#reward + 1] = ns.Money(e.c) end
        return "Quest turned in: " .. (e.quest or "?"), table.concat(reward, " · ")
    end,
    Sum = function(e, s)
        if e.what == "done" then
            s.quests = (s.quests or 0) + 1
            s.goldIn = (s.goldIn or 0) + (e.c or 0)
        end
    end,
})

local PVPZ = { contested = "contested", hostile = "hostile", friendly = "friendly", sanctuary = "sanctuary", combat = "combat zone" }
Log.Kind({ key = "zone", cat = "Places",
    Text = function(e) return "Zone: " .. (e.z or "?") .. (e.s and (" · " .. e.s) or "") .. (PVPZ[e.pvpz or ""] and ("  |cff999999(" .. PVPZ[e.pvpz] .. ")|r") or ""), nil end,
})
Log.Kind({ key = "subzone", cat = "Places", Text = function(e) return "Now in " .. (e.s or e.z or "?"), nil end })
Log.Kind({ key = "instance", cat = "Places",
    Text = function(e)
        if e.what == "enter" then return "Entered " .. (e.inst or "an instance") .. (e.used and (" · instance " .. e.used .. " of " .. (e.limit or "?") .. " this hour") or ""), nil end
        if e.what == "back" then return "Back in " .. (e.inst or "the instance"), nil end
        if e.what == "leave" then return "Left " .. (e.inst or "the instance"), nil end
        return "Instances reset", nil
    end,
})
Log.Kind({ key = "run", cat = "Places",
    Band = true, -- drawn as a band across the log
    Text = function(e)
        if e.what == "start" then return (e.inst or "Run") .. " · run started" .. (e.note and (" · group: " .. e.note) or ""), nil end
        return (e.inst or "Run") .. " · run ended" .. (e.dur and (" · " .. ns.Duration(e.dur)) or ""), e.c and ns.Money(e.c) or nil
    end,
})
Log.Kind({ key = "flight", cat = "Places", Text = function(e) return "Flew" .. (e.item and (" to " .. e.item) or "") .. (e.dur and (" · " .. ns.Duration(e.dur)) or ""), nil end })
Log.Kind({ key = "group", cat = "Group",
    Text = function(e)
        if e.what == "join" then return (e.who or "?") .. " joined the group" .. (e.note and (" (" .. e.note .. ")") or ""), nil end
        return (e.who or "?") .. " left the group", nil
    end,
})
Log.Kind({ key = "roll", cat = "Group",
    Text = function(e)
        if e.what == "won" then return "|cff40e040Won|r " .. C.Q(e.item), nil end
        if e.what == "rolled" then return "Rolled " .. (e.note or "") .. " " .. (e.roll or "?") .. " on " .. C.Q(e.item), nil end
        return "Chose " .. (e.what or "?") .. " on " .. C.Q(e.item), nil
    end,
})
