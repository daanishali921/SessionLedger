-- Loot collector: every item and coin looted (from Looti by D's feed), with what it came
-- from: a corpse (and whose), a pickpocket, a gathering node, fishing, skinning, or a
-- container such as a lockbox. Opening a container is an event of its own.
local ADDON, ns = ...
local C, Log = ns.Collect, ns.Log

-- What the open loot window is from: { src, who }
local source
local sourceUntil = 0
local lastCast = {}       -- the last spell sent: name, target, time
local lastUsed            -- the last bag item used: link, time

local GATHER = { -- spell name (English, then the client's own) -> source
    ["Herb Gathering"] = "herb", ["Mining"] = "ore", ["Skinning"] = "skin", ["Fishing"] = "fish",
    ["Opening"] = "object", ["Pick Lock"] = "object", ["Disarm Trap"] = "object",
}

local function Classify()
    if ns.Pickpocket and ns.Pickpocket.IsActive() then
        local who
        if UnitExists and UnitExists("target") then who = UnitName("target") end
        return "pickpocket", who
    end
    if IsFishingLoot and IsFishingLoot() then return "fish", nil end
    local guid = GetLootSourceInfo and GetNumLootItems and GetNumLootItems() > 0 and GetLootSourceInfo(1) or nil
    local kind = C.GUIDType(guid)
    local recent = lastCast.time and GetTime() - lastCast.time < 6
    if kind == "Item" then
        local name = lastUsed and GetTime() - lastUsed.time < 5 and lastUsed.name or nil
        return "container", name
    elseif kind == "GameObject" then
        local src = recent and GATHER[lastCast.spell or ""] or "object"
        return src, recent and lastCast.target or nil
    elseif kind == "Creature" or kind == "Vehicle" then
        local seen = C.Seen(guid)
        local name = seen and seen.name
        if not name and UnitExists and UnitExists("target") and UnitGUID("target") == guid then name = UnitName("target") end
        if recent and GATHER[lastCast.spell or ""] == "skin" then return "skin", name end
        return "corpse", name
    end
    return "loot", nil
end

local function Source()
    if source and (C.IsOpen("loot") or GetTime() <= sourceUntil) then return source[1], source[2] end
    return "loot", nil
end
C.LootSource = Source

local f = CreateFrame("Frame")
f:RegisterEvent("LOOT_OPENED")
f:RegisterEvent("LOOT_CLOSED")
f:RegisterEvent("UNIT_SPELLCAST_SENT")
f:SetScript("OnEvent", function(_, event, unit, target, castGUID, spellID)
    if event == "UNIT_SPELLCAST_SENT" then
        if unit ~= "player" then return end
        local name = spellID and (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID) or (GetSpellInfo and GetSpellInfo(spellID)))
        lastCast = { spell = name, target = target ~= "" and target or nil, time = GetTime() }
    elseif event == "LOOT_OPENED" then
        local src, who = Classify()
        source = { src, who }
        sourceUntil = GetTime() + 600
        if src == "container" then Log.Add("open", { item = who or "a container" }) end
    else
        sourceUntil = GetTime() + 1.5 -- coins can be reported just after it closes
    end
end)
C.lootFrame = f

-- the item used from the bags (a lockbox, a clam...) names the container
local function OnUse(bag, slot)
    local link
    if C_Container and C_Container.GetContainerItemLink then link = C_Container.GetContainerItemLink(bag, slot)
    elseif GetContainerItemLink then link = GetContainerItemLink(bag, slot) end
    if link then lastUsed = { name = tostring(link):match("%[(.-)%]"), time = GetTime() } end
end
if hooksecurefunc then
    if C_Container and C_Container.UseContainerItem then pcall(hooksecurefunc, C_Container, "UseContainerItem", OnUse) end
    if UseContainerItem then pcall(hooksecurefunc, "UseContainerItem", OnUse) end
end
C.OnUseContainerItem = OnUse

ns:On("ITEM_LOOTED", function(link, count)
    local src, who = Source()
    local fields = C.ItemFields(link, count, { src = src, who = who })
    Log.Add("loot", fields)
end)

ns:On("MONEY_LOOTED", function(copper, how)
    if how == "mail" then return end -- the mailbox collector logs mail, with what it was
    local src, who = Source()
    if how == "pickpocket" then src = "pickpocket" end
    C.lootMoneyAt, C.lootMoney = GetTime(), copper
    Log.Add("coin", { c = copper, src = src, who = who })
end)

---------------------------------------------------------------------------
-- How they read in the log
---------------------------------------------------------------------------
local FROM = { corpse = "from", pickpocket = "pickpocketed from", herb = "gathered", ore = "mined",
               skin = "skinned", fish = "fished", object = "from", container = "from" }

Log.Kind({ key = "loot", cat = "Loot",
    Text = function(e)
        local how = FROM[e.src] or ""
        local text
        if e.src == "herb" or e.src == "ore" or e.src == "skin" or e.src == "fish" then
            text = (how:gsub("^%l", string.upper)) .. " " .. C.Q(e.item, e.q) .. C.Count(e.n) .. (e.who and (" from " .. e.who) or "")
        else
            text = "Looted " .. C.Q(e.item, e.q) .. C.Count(e.n) .. (e.who and (" " .. how .. " " .. e.who) or "")
        end
        return text, ns.Money(C.EventWorth(e))
    end,
    Sum = function(e, s) s.loot = (s.loot or 0) + C.EventWorth(e) end,
})

Log.Kind({ key = "coin", cat = "Loot",
    Text = function(e)
        local how = e.src == "pickpocket" and "Pickpocketed coins" or "Looted coins"
        return how .. (e.who and (" from " .. e.who) or ""), ns.Money(e.c or 0)
    end,
    Sum = function(e, s) s.goldIn = (s.goldIn or 0) + (e.c or 0) end,
})

Log.Kind({ key = "open", cat = "Loot",
    Text = function(e) return "Opened " .. C.Q(e.item, nil), nil end,
})
