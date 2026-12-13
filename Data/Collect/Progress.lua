-- Progress collector: XP (with its source and rested bonus), level-ups, reputation,
-- skill-ups (weapons, professions, lockpicking), recipes and spells learned, and currencies
-- such as Honor and Rank Points.
local ADDON, ns = ...
local C, Log = ns.Collect, ns.Log

---------------------------------------------------------------------------
-- XP: the exact amount comes from the XP bar; the chat line says what it was for
---------------------------------------------------------------------------
local lastXP, lastMax, lastLevel
local hint -- { src, who, rest, time } from the latest chat or system line

local KILL = { C.GlobalPattern("COMBATLOG_XPGAIN_FIRSTPERSON", "%s dies, you gain %d experience."),
               C.GlobalPattern("COMBATLOG_XPGAIN_EXHAUSTION1", "%s dies, you gain %d experience. (%s exp %s bonus)") }
local EXPLORE = C.GlobalPattern("ERR_ZONE_EXPLORED_XP", "Discovered %s: %d experience gained")

local function OnXPChat(msg)
    if type(msg) ~= "string" then return end
    local who = msg:match("^(.-) dies, ")
    if not who then
        for _, p in ipairs(KILL) do
            local w = p and msg:match(p)
            if w then who = w break end
        end
    end
    local rest = tonumber(msg:match("%+(%d+) exp"))
    hint = { src = who and "kill" or "other", who = who, rest = rest, time = GetTime() }
end

local function OnXP()
    local xp, max, level = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
    if lastXP == nil or ns.IsSecret(xp) then lastXP, lastMax, lastLevel = xp, max, level return end
    local gain
    if level > lastLevel then gain = (lastMax - lastXP) + xp -- over a level boundary
    else gain = xp - lastXP end
    lastXP, lastMax, lastLevel = xp, max, level
    if gain <= 0 then return end
    local h = hint and GetTime() - hint.time < 2 and hint or nil
    local src, who, rest = h and h.src or "other", h and h.who, h and h.rest
    if C.questXPAt and GetTime() - C.questXPAt < 2 then src, who = "quest", C.questTitle end
    hint = nil
    Log.Add("xp", { d = gain, src = src, who = who, rest = rest,
        rested = GetXPExhaustion and GetXPExhaustion() or nil })
end
C.OnXP = OnXP

---------------------------------------------------------------------------
-- Skills and things learned
---------------------------------------------------------------------------
local SKILL = C.GlobalPattern("SKILL_RANK_UP", "Your skill in %s has increased to %d.")
local RECIPE = C.GlobalPattern("ERR_LEARN_RECIPE_S", "You have learned how to create a new item: %s.")
local SPELL = C.GlobalPattern("ERR_LEARN_SPELL_S", "You have learned a new spell: %s.")
local ABILITY = C.GlobalPattern("ERR_LEARN_ABILITY_S", "You have learned a new ability: %s.")

local function OnSkill(msg)
    local skill, rank = msg:match(SKILL or "^$")
    rank = tonumber(rank)
    if skill and rank then Log.Add("skill", { skill = skill, to = rank }) end
end

local function OnSystem(msg)
    if type(msg) ~= "string" then return end
    local recipe = RECIPE and msg:match(RECIPE)
    if recipe then Log.Add("learned", { what = "recipe", item = recipe }) return end
    local spell = (SPELL and msg:match(SPELL)) or (ABILITY and msg:match(ABILITY))
    if spell then Log.Add("learned", { what = "spell", item = spell }) return end
    local zone, amount = msg:match(EXPLORE or "^$")
    if zone then hint = { src = "explore", who = zone, time = GetTime() } end
end

---------------------------------------------------------------------------
-- Currencies (Honor, Rank Points, anything else the game counts)
---------------------------------------------------------------------------
local currencies = {}
local function CurrencyInfo(id)
    if not (C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo) then return end
    local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, id)
    if ok and type(info) == "table" then return info end
end

local function OnCurrency(id, quantity, change)
    if not id then return end
    local info = CurrencyInfo(id)
    if not info then return end
    local qty = quantity or info.quantity
    local prev = currencies[id]
    if not change then change = prev and qty and (qty - prev) or nil end
    currencies[id] = qty
    if change and change ~= 0 and not ns.IsSecret(change) then
        Log.Add("currency", { cur = info.name, d = change, total = qty })
    end
end
C.OnCurrency = OnCurrency

local f = CreateFrame("Frame")
for _, ev in ipairs({ "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "CHAT_MSG_COMBAT_XP_GAIN", "CHAT_MSG_SKILL",
                      "CHAT_MSG_SYSTEM", "UI_INFO_MESSAGE", "CURRENCY_DISPLAY_UPDATE", "PLAYER_ENTERING_WORLD" }) do
    pcall(f.RegisterEvent, f, ev)
end
f:SetScript("OnEvent", function(_, event, a, b, c)
    if event == "PLAYER_XP_UPDATE" then OnXP()
    elseif event == "PLAYER_LEVEL_UP" then
        OnXP()
        Log.Add("level", { lvl = a })
    elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then OnXPChat(a)
    elseif event == "CHAT_MSG_SKILL" then OnSkill(a)
    elseif event == "CHAT_MSG_SYSTEM" then OnSystem(a)
    elseif event == "UI_INFO_MESSAGE" then OnSystem(type(b) == "string" and b or a)
    elseif event == "CURRENCY_DISPLAY_UPDATE" then OnCurrency(a, b, c)
    elseif event == "PLAYER_ENTERING_WORLD" then
        lastXP, lastMax, lastLevel = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
    end
end)
C.progressFrame = f

-- reputation, from the reputation module
ns:On("REP_CHANGED", function(name, id, delta)
    local info = id and ns.Rep.Info(id)
    Log.Add("rep", { fac = name, d = delta, standing = info and info.reaction or nil })
end)

---------------------------------------------------------------------------
-- How they read in the log
---------------------------------------------------------------------------
local SRC = { kill = "", quest = "quest: ", explore = "discovered ", other = "" }

Log.Kind({ key = "xp", cat = "XP",
    Text = function(e)
        local what = e.src == "kill" and ("Killed " .. (e.who or "?")) or
                     e.src == "quest" and ("Quest: " .. (e.who or "?")) or
                     e.src == "explore" and ("Discovered " .. (e.who or "?")) or "Experience"
        return what, "+" .. ns.Big(e.d or 0) .. " XP" .. (e.rest and (" (+" .. ns.Big(e.rest) .. " rested)") or "")
    end,
    Sum = function(e, s) s.xp = (s.xp or 0) + (e.d or 0) end,
})

Log.Kind({ key = "level", cat = "XP",
    Text = function(e) return "|cffffd100Level " .. (e.lvl or "?") .. "!|r", nil end,
    Sum = function(e, s) s.lvlEnd = math.max(s.lvlEnd or 0, e.lvl or 0) end,
})

Log.Kind({ key = "rep", cat = "Reputation",
    Text = function(e) return "Reputation with " .. (e.fac or "?"), ns.SignedText(e.d or 0) end,
    Sum = function(e, s) s.rep = (s.rep or 0) + (e.d or 0) end,
})

Log.Kind({ key = "skill", cat = "Professions",
    Text = function(e) return "Skill up: " .. (e.skill or "?") .. " " .. ((e.to or 1) - 1) .. " → " .. (e.to or "?"), nil end,
})

Log.Kind({ key = "learned", cat = "Professions",
    Text = function(e) return (e.what == "recipe" and "Learned recipe: " or "Learned: ") .. (e.item or "?"), nil end,
})

Log.Kind({ key = "currency", cat = "PvP",
    Text = function(e) return (e.cur or "Currency") .. (e.total and ("  |cff999999(" .. ns.Big(e.total) .. ")|r") or ""), (e.d >= 0 and "+" or "") .. ns.Big(e.d or 0) end,
    Sum = function(e, s)
        local name = (e.cur or ""):lower()
        if name:find("honor") then s.honor = (s.honor or 0) + (e.d or 0)
        elseif name:find("rank") then s.rank = (s.rank or 0) + (e.d or 0) end
    end,
})
