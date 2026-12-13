-- Items collector: what leaves your bags, and why, from the window open at the time:
-- consumables used (potions, food, bandages, poisons), items sold to a vendor or posted on
-- the auction house, sent by mail, and reagents used in a craft. Crafts themselves come
-- from the "You create:" line, with what their reagents were worth.
local ADDON, ns = ...
local C, Log = ns.Collect, ns.Log

local counts      -- [itemID] = count in the bags
local links = {}  -- [itemID] = a link, for its name and price
local recentCast = 0
local reagents = {} -- reagent rows waiting for the craft they went into: { worth, time }

local CONTAINER = C_Container or {}
local NumSlots = CONTAINER.GetContainerNumSlots or GetContainerNumSlots
local function SlotItem(bag, slot)
    if CONTAINER.GetContainerItemInfo then
        local info = CONTAINER.GetContainerItemInfo(bag, slot)
        if info then return info.itemID, info.stackCount, info.hyperlink end
        return
    end
    if GetContainerItemInfo then
        local _, count, _, _, _, _, link, _, _, id = GetContainerItemInfo(bag, slot)
        return id or (link and ns.Prices.ItemID(link)), count, link
    end
end

local function Scan()
    local now = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, (NumSlots and NumSlots(bag) or 0) do
            local id, count, link = SlotItem(bag, slot)
            if id then
                now[id] = (now[id] or 0) + (count or 1)
                if link then links[id] = link end
            end
        end
    end
    return now
end
C.ScanBags = Scan

local CONSUMABLE = 0 -- item class: consumables (potions, food, bandages, poisons, scrolls)

-- Why an item left the bags.
local function Why(id)
    local ctx = C.Context()
    if C.IsOpen("trade") then return nil end           -- the trade line lists it
    if C.IsOpen("bank") then return nil end            -- moved, not gone
    if ctx == "merchant" then return "sold" end
    if ctx == "auction" then return "posted" end
    if ctx == "mail" then return "mailed" end
    if C.IsOpen("craft") or GetTime() - recentCast < 4 then return "reagent" end
    local classID = select(12, C.ItemInfo(links[id] or id))
    if classID == CONSUMABLE then return "used" end
    return nil -- handed in for a quest, destroyed, opened: other lines cover those
end

local soldHere = {} -- [itemID] = how many sold to vendors this login, so a buyback can be told from a purchase

local function OnBags()
    local now = Scan()
    if not counts then counts = now return end
    for id, before in pairs(counts) do
        local after = now[id] or 0
        if after < before then
            local why = Why(id)
            if why then
                local fields = C.ItemFields(links[id] or id, before - after, { what = why })
                Log.Add("item", fields)
                if why == "reagent" then reagents[#reagents + 1] = { worth = C.EventWorth(fields), time = GetTime() } end
                if why == "sold" then
                    soldHere[id] = (soldHere[id] or 0) + (before - after)
                    ns:Fire("VENDOR_SOLD", id, before - after)
                end
            end
        end
    end
    -- back in the bags at a merchant after being sold there: bought back
    if C.Context() == "merchant" then
        for id, after in pairs(now) do
            local gained = after - (counts[id] or 0)
            if gained > 0 and (soldHere[id] or 0) > 0 then
                local n = math.min(gained, soldHere[id])
                soldHere[id] = soldHere[id] - n
                ns:Fire("VENDOR_BOUGHTBACK", id, n)
            end
        end
    end
    counts = now
end
C.OnBags = OnBags

-- The "You create:" line: the craft, and what its reagents were worth.
local CREATE = C.GlobalPattern("LOOT_ITEM_CREATED_SELF", "You create: %s.")
local CREATE_N = C.GlobalPattern("LOOT_ITEM_CREATED_SELF_MULTIPLE", "You create: %sx%d.")

local function OnCreate(msg)
    if type(msg) ~= "string" then return end
    local link, n = msg:match(CREATE_N or "^$")
    if not link then link = msg:match(CREATE or "^$") end
    if not link then return end
    OnBags() -- count the reagents first
    local cost = 0
    for _, r in ipairs(reagents) do if GetTime() - r.time < 6 then cost = cost + r.worth end end
    reagents = {}
    Log.Add("craft", C.ItemFields(link, tonumber(n) or 1, { rc = cost }))
end
C.OnCreate = OnCreate

local pending
local f = CreateFrame("Frame")
for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD", "CHAT_MSG_LOOT", "UNIT_SPELLCAST_SUCCEEDED" }) do
    pcall(f.RegisterEvent, f, ev)
end
f:SetScript("OnEvent", function(_, event, a)
    if event == "BAG_UPDATE_DELAYED" then OnBags()
    elseif event == "PLAYER_ENTERING_WORLD" then counts = Scan()
    elseif event == "CHAT_MSG_LOOT" then OnCreate(a)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" and a == "player" and C.IsOpen("craft") then recentCast = GetTime() end
end)
C.itemsFrame = f

---------------------------------------------------------------------------
-- How they read in the log
---------------------------------------------------------------------------
local WHAT = { used = "Used", sold = "Sold", posted = "Posted on the auction house", mailed = "Mailed", reagent = "Reagent" }

Log.Kind({ key = "item", cat = "Spending",
    Category = function(e)
        if e.what == "used" then return "Spending" end
        if e.what == "reagent" then return "Professions" end
        return "Money"
    end,
    Text = function(e)
        local value = C.EventWorth(e)
        return (WHAT[e.what] or "Gone") .. " " .. C.Q(e.item, e.q) .. C.Count(e.n),
            e.what == "used" and ns.Money(-value) or ns.Money(value)
    end,
    Sum = function(e, s) if e.what == "used" then s.supplies = (s.supplies or 0) + C.EventWorth(e) end end,
})

Log.Kind({ key = "craft", cat = "Professions",
    Text = function(e)
        local worth = C.EventWorth(e)
        local cost = e.rc and e.rc > 0 and ("  |cff999999(reagents " .. ns.MoneyShort(e.rc) .. ")|r") or ""
        return "Crafted " .. C.Q(e.item, e.q) .. C.Count(e.n) .. cost, ns.Money(worth)
    end,
})
