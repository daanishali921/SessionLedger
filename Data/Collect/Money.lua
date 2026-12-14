-- Money collector: every change of gold that isn't loot, and what it was for, by the window
-- that was open: vendor sales, purchases and repairs, the mailbox (auction sales, refunds,
-- mail from others, postage), the auction house (deposits and purchases), class trainers,
-- flight paths, and trades with players.
local ADDON, ns = ...
local C, Log = ns.Collect, ns.Log

local lastMoney
local pending = {} -- what a hook said the next gold change is for: { what, who, item, n, time }

local function Expect(what, fields)
    fields = fields or {}
    fields.what, fields.time = what, GetTime()
    pending[#pending + 1] = fields
end
C.ExpectMoney = Expect

local function TakeExpected(sign)
    -- drop the stale ones first (over 3 seconds old), then take the first that fits
    local now = GetTime()
    for i = #pending, 1, -1 do
        if now - pending[i].time > 3 then table.remove(pending, i) end
    end
    for i, p in ipairs(pending) do
        if (p.sign or sign) == sign then table.remove(pending, i) return p end
    end
end

-- What a change of gold was, from the window open at the time.
local function Classify(delta)
    local ctx = C.Context()
    local sign = delta > 0 and 1 or -1
    local p = TakeExpected(sign)
    if p then return p.what, p end
    if ctx == "merchant" then return delta > 0 and "sell" or "buy", { who = C.NPC("merchant") } end
    if ctx == "mail" then return delta > 0 and "mail" or "postage", {} end
    if ctx == "auction" then return delta > 0 and "auction" or "auctionbuy", {} end
    if ctx == "trainer" then return "trainer", { who = C.NPC("trainer") } end
    if ctx == "taxi" then return "flight", {} end
    if ctx == "quest" then return "quest", { who = C.NPC("quest") } end
    return "other", {}
end

local function OnMoney()
    local now = GetMoney()
    if lastMoney == nil then lastMoney = now return end
    local delta = now - lastMoney
    lastMoney = now
    if delta == 0 then return end
    -- loot coins are logged by the loot collector; quest gold by the quest collector;
    -- trades by the trade collector below
    if C.lootMoneyAt and GetTime() - C.lootMoneyAt < 2 and C.lootMoney == delta then C.lootMoneyAt = nil return end
    if C.IsOpen("loot") and delta > 0 then return end
    if C.questMoneyAt and GetTime() - C.questMoneyAt < 2 and C.questMoney == delta then C.questMoneyAt = nil return end
    if C.IsOpen("trade") then return end
    local what, extra = Classify(delta)
    if what == "quest" then return end
    Log.Add("money", { what = what, c = delta, who = extra.who, item = extra.item, n = extra.n })
end
C.OnMoney = OnMoney

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_MONEY")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_ENTERING_WORLD" then lastMoney = GetMoney() return end
    OnMoney()
end)

---------------------------------------------------------------------------
-- Hooks that say what the next change of gold is for
---------------------------------------------------------------------------
local function Hook(tbl, name, fn)
    if not hooksecurefunc then return end
    if type(tbl) == "string" then
        if _G[tbl] then pcall(hooksecurefunc, tbl, fn) end
    elseif type(tbl) == "table" and tbl[name] then
        pcall(hooksecurefunc, tbl, name, fn)
    end
end

Hook("RepairAllItems", nil, function() Expect("repair", { sign = -1, who = C.NPC("merchant") }) end)
Hook("BuyMerchantItem", nil, function(index, quantity)
    local link = GetMerchantItemLink and GetMerchantItemLink(index)
    local name = link and tostring(link):match("%[(.-)%]")
    Expect("buy", { sign = -1, who = C.NPC("merchant"), item = name, n = quantity })
end)
Hook("BuyTrainerService", nil, function(index)
    local name = GetTrainerServiceInfo and GetTrainerServiceInfo(index)
    Expect("trainer", { sign = -1, who = C.NPC("trainer"), item = name })
end)
Hook("TakeTaxiNode", nil, function(index)
    local name = TaxiNodeName and TaxiNodeName(index)
    Expect("flight", { sign = -1, item = name })
    C.flightTo, C.flightAt = name, GetTime()
end)
-- the auction house: old and new interfaces
for _, fn in ipairs({ "PostAuction", "StartAuction" }) do
    Hook(fn, nil, function() Expect("deposit", { sign = -1 }) end)
end
Hook("PlaceAuctionBid", nil, function() Expect("auctionbuy", { sign = -1 }) end)
if C_AuctionHouse then
    Hook(C_AuctionHouse, "PostItem", function() Expect("deposit", { sign = -1 }) end)
    Hook(C_AuctionHouse, "PostCommodity", function() Expect("deposit", { sign = -1 }) end)
    Hook(C_AuctionHouse, "PlaceBid", function() Expect("auctionbuy", { sign = -1 }) end)
    Hook(C_AuctionHouse, "ConfirmCommoditiesPurchase", function() Expect("auctionbuy", { sign = -1 }) end)
end

---------------------------------------------------------------------------
-- The mailbox: auction results and mail from others, read from the letter as you take it
---------------------------------------------------------------------------
local AUCTION = { -- subject patterns -> what
    { C.GlobalPattern("AUCTION_SOLD_MAIL_SUBJECT", "Auction successful: %s"), "auctionsold" },
    { C.GlobalPattern("AUCTION_WON_MAIL_SUBJECT", "Auction won: %s"), "auctionwon" },
    { C.GlobalPattern("AUCTION_EXPIRED_MAIL_SUBJECT", "Auction expired: %s"), "auctionexpired" },
    { C.GlobalPattern("AUCTION_OUTBID_MAIL_SUBJECT", "Outbid on %s"), "outbid" },
    { C.GlobalPattern("AUCTION_REMOVED_MAIL_SUBJECT", "Auction cancelled: %s"), "auctioncancelled" },
}

local function Letter(index)
    if not GetInboxHeaderInfo then return end
    local _, _, sender, subject, money = GetInboxHeaderInfo(index)
    for _, a in ipairs(AUCTION) do
        local item = a[1] and subject and subject:match(a[1])
        if item then return a[2], sender, item, money end
    end
    return "mail", sender, nil, money
end
C.Letter = Letter

local function OnTake(index, isMoney)
    local what, sender, item, money = Letter(index)
    if not what then return end
    if isMoney then
        Expect(what, { sign = 1, who = sender, item = item })
        if what == "auctionsold" then ns:Fire("AUCTION_SOLD", item, index) end
    elseif what == "auctionwon" or what == "auctionexpired" or what == "auctioncancelled" then
        -- the item arrives in the bags; log it now with what it was
        Log.Add("mailitem", { what = what, who = sender, item = item })
    end
end
Hook("TakeInboxMoney", nil, function(index) OnTake(index, true) end)
Hook("TakeInboxItem", nil, function(index) OnTake(index, false) end)
Hook("AutoLootMailItem", nil, function(index)
    local _, _, _, _, money, _, _, hasItem = GetInboxHeaderInfo and GetInboxHeaderInfo(index)
    if money and money > 0 then OnTake(index, true) end
    if hasItem then OnTake(index, false) end
end)

---------------------------------------------------------------------------
-- Trades with players: what each side put in, logged when the trade completes
---------------------------------------------------------------------------
local trade
local function ReadTrade()
    local t = { who = UnitName and UnitName("NPC") or nil, give = {}, get = {} }
    t.cOut = GetPlayerTradeMoney and GetPlayerTradeMoney() or 0
    t.cIn = GetTargetTradeMoney and GetTargetTradeMoney() or 0
    for i = 1, 6 do
        local name, _, count = GetTradePlayerItemInfo and GetTradePlayerItemInfo(i)
        if name then t.give[#t.give + 1] = name .. C.Count(count) end
        local tname, _, tcount = GetTradeTargetItemInfo and GetTradeTargetItemInfo(i)
        if tname then t.get[#t.get + 1] = tname .. C.Count(tcount) end
    end
    return t
end

local tf = CreateFrame("Frame")
for _, ev in ipairs({ "TRADE_SHOW", "TRADE_ACCEPT_UPDATE", "TRADE_MONEY_CHANGED", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED", "UI_INFO_MESSAGE" }) do
    pcall(tf.RegisterEvent, tf, ev)
end
tf:SetScript("OnEvent", function(_, event, a, b)
    if event == "UI_INFO_MESSAGE" then
        local msg = type(b) == "string" and b or a
        if trade and msg == (ERR_TRADE_COMPLETE or "Trade complete.") then
            Log.Add("trade", { who = trade.who, c = trade.cIn - trade.cOut,
                give = #trade.give > 0 and table.concat(trade.give, ", ") or nil,
                get = #trade.get > 0 and table.concat(trade.get, ", ") or nil })
            trade = nil
        end
    else
        trade = ReadTrade()
    end
end)
C.tradeFrame = tf

---------------------------------------------------------------------------
-- How they read in the log
---------------------------------------------------------------------------
local WHAT = {
    sell = "Sold to %s", buy = "Bought from %s", repair = "Repaired at %s", trainer = "Trained at %s",
    flight = "Flight to %s", mail = "Mail from %s", postage = "Postage",
    auctionsold = "Auction sold: %s", auctionwon = "Auction won: %s", auctionexpired = "Auction expired: %s",
    outbid = "Outbid, refunded: %s", auctioncancelled = "Auction cancelled: %s",
    auction = "Auction house", auctionbuy = "Auction house purchase", deposit = "Auction deposit",
    other = "Gold changed",
}

Log.Kind({ key = "money", cat = "Money",
    Text = function(e)
        local fmt = WHAT[e.what] or (e.what or "Gold")
        local subject = e.item and (e.what == "buy" and (C.Q(e.item) .. C.Count(e.n) .. (e.who and (" from " .. e.who) or "")) or e.item) or e.who or "?"
        local text = fmt:find("%%s") and fmt:format(subject) or fmt
        if e.what == "buy" and e.item then text = "Bought " .. subject end
        if e.what == "trainer" and e.item then text = "Trained " .. e.item .. (e.who and (" at " .. e.who) or "") end
        return text, C.Signed(e.c or 0)
    end,
    Sum = function(e, s)
        local c = e.c or 0
        if c >= 0 then s.goldIn = (s.goldIn or 0) + c else s.goldOut = (s.goldOut or 0) - c end
    end,
})

-- spending counts as Spending in the window, earnings as Money
Log.Kind({ key = "mailitem", cat = "Money",
    Text = function(e) return (WHAT[e.what] or "Mail: %s"):format(C.Q(e.item)), nil end,
})

Log.Kind({ key = "trade", cat = "Money",
    Text = function(e)
        local parts = {}
        if e.give then parts[#parts + 1] = "gave " .. e.give end
        if e.get then parts[#parts + 1] = "got " .. e.get end
        return "Traded with " .. (e.who or "?") .. (#parts > 0 and (": " .. table.concat(parts, "; ")) or ""),
            (e.c and e.c ~= 0) and C.Signed(e.c) or nil
    end,
    Sum = function(e, s)
        local c = e.c or 0
        if c >= 0 then s.goldIn = (s.goldIn or 0) + c else s.goldOut = (s.goldOut or 0) - c end
    end,
})

-- Spending vs income for the window's filters: a money event that took gold is Spending.
function C.MoneyCategory(e)
    if e.kind == "money" and (e.c or 0) < 0 then return "Spending" end
end
