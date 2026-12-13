-- Runs: the current dungeon run, outdoor loot, totals since logging on, and the history
-- of finished runs and earlier outdoor sessions.
-- Outdoors means anywhere that isn't a dungeon or raid; its clock only runs while you're out
-- there, so outdoor gold per hour isn't watered down by time spent in dungeons.
-- A run starts when you zone into a dungeon or raid. Leaving (dying and running back,
-- or stepping out to repair) only pauses it; it ends when you enter a different
-- instance, reset it, start a new one by hand, or stay out longer than OUTSIDE_LIMIT.
-- Reputation changes are kept the same way: per faction, in the run (or outdoor session)
-- and the login totals.
-- Fires DATA_CHANGED whenever a number on the panel may have moved.
local ADDON, ns = ...

local Runs = {}
ns.Runs = Runs

Runs.OUTSIDE_LIMIT = 15 * 60 -- seconds outside before a paused run is put in the history
Runs.MIN_RUN = 60            -- shorter runs with nothing looted aren't kept

-- Lockboxes and junkboxes a rogue can find or pickpocket (item IDs).
Runs.LOCKBOXES = {
    [4632] = true, [4633] = true, [4634] = true, [4636] = true, [4637] = true, [4638] = true,
    [5758] = true, [5759] = true, [5760] = true,
    [16882] = true, [16883] = true, [16884] = true, [16885] = true,
}

local MAX_NOTABLE = 30

-- Each run and the login keep every item looted (by item ID, with its prices when
-- looted), so the auction filters can be changed afterwards and the totals follow.
local function NewTotals()
    return { items = {}, itemCount = 0, gold = 0, pickpocket = 0, mail = 0, lockboxes = 0, rep = {} }
end

-- Totals saved by version 1.0 kept sums only; they're carried as a fixed amount.
local function Upgrade(t)
    if not t or type(t.items) == "table" then return t end
    t.legacy = { vendor = t.vendor or 0, auction = (t.best or 0) }
    t.itemCount = t.items or 0
    t.items, t.vendor, t.auction, t.best = {}, nil, nil, nil
    return t
end
Runs.Upgrade = Upgrade

local function UpgradeHistory()
    for _, h in ipairs(ns.db.history) do
        if not h.vendorTotal then
            local gold = h.gold or 0
            h.itemsVendor, h.itemsAuction = h.vendor or 0, h.best or h.vendor or 0
            h.vendorTotal, h.auctionTotal = gold + h.itemsVendor, gold + h.itemsAuction
        end
    end
end

-- What counts as a dungeon: 5-man dungeons and raids.
function Runs.InDungeon()
    local inInstance, kind = IsInInstance()
    return inInstance and (kind == "party" or kind == "raid")
end

---------------------------------------------------------------------------
-- Reading
---------------------------------------------------------------------------
function Runs.Current() return ns.db.run end
function Runs.Login() return ns.db.login end

-- Seconds spent in the run, not counting time outside.
function Runs.Elapsed(run)
    if not run then return 0 end
    local now = ns.Clock()
    local outside = run.outside or 0
    if run.leftAt then outside = outside + (now - run.leftAt) end
    return math.max(0, now - run.start - outside)
end

function Runs.LoginElapsed()
    local login = ns.db.login
    return login and math.max(0, ns.Clock() - login.start) or 0
end

-- Does this item go in the auction total? (TSM has a price for it, and the auction rules
-- in Options > Auction value let it count there.) Every other item goes in the vendor total.
local function AtAuction(id, e)
    return e.auction and ns.Prices.HasTSM() and ns.Prices.CountsAtAuction(id, e.quality) and true or false
end
Runs.AtAuction = AtAuction

-- The money in a run or the login, worked out from its items with the current filters.
-- Each item counts in one total only:
--   vendorTotal  the items that count at vendor price (no gold)
--   auctionTotal the items that count at auction value (no gold)
--   total        gold + vendorTotal + auctionTotal: what per hour and "after repairs" go by
-- itemsVendor/itemsAuction are the same two sums, under their older names.
-- A finished run in the history has these saved already (split = true from 1.3.1 on;
-- older entries have totals that included gold, and every item in the vendor total).
-- How many of an item were sold to a vendor (never more than were looted).
local function SoldQty(e) return math.min(e.sold or 0, e.qty) end
Runs.SoldQty = SoldQty

function Runs.Values(t)
    if t.vendorTotal then return t end
    local v, a, left, vs = 0, 0, 0, 0
    for id, e in pairs(t.items or {}) do
        -- what's been sold to a vendor counts there, at the vendor price, whatever the rules
        local sold = SoldQty(e)
        local rest = e.qty - sold
        vs = vs + (e.vendor or 0) * sold
        if AtAuction(id, e) then
            a = a + ns.Prices.CountedValue(id, e.auction) * rest
        else
            v = v + (e.vendor or 0) * rest
            if e.auction and rest > 0 then left = left + 1 end
        end
    end
    v = v + vs
    -- value carried from 1.0, with no item list: in the auction total with TSM, else vendor
    if t.legacy then
        if ns.Prices.HasTSM() then a = a + t.legacy.auction else v = v + t.legacy.vendor end
    end
    local gold = t.gold or 0
    return {
        gold = gold, itemsVendor = v, itemsAuction = a,
        vendorTotal = v, auctionTotal = a, total = gold + v + a, leftOut = left, split = true,
        vendorSold = vs, -- the part of the vendor total already sold to a vendor
    }
end

-- The items in one total, most valuable first, for the item tooltips.
-- mode "auction": the items that count at auction value
-- mode "vendor":  the rest that's still in your bags, at vendor price
-- mode "sold":    what's been sold to a vendor, at vendor price
-- mode "all":     every item at the value it counts at (atVendor = true for vendor price)
-- Returns the list, plus any value carried from version 1.0 that has no item list.
function Runs.Breakdown(t, mode)
    local list = {}
    for id, e in pairs(t.items or {}) do
        local auction = AtAuction(id, e)
        local sold = SoldQty(e)
        local rest = e.qty - sold
        local each = auction and ns.Prices.CountedValue(id, e.auction) or (e.vendor or 0)
        local qty, value
        if mode == "all" then qty, value = e.qty, each * rest + (e.vendor or 0) * sold
        elseif mode == "sold" then qty, value = sold, (e.vendor or 0) * sold
        elseif auction == (mode == "auction") then qty, value = rest, each * rest
        else qty = 0 end
        if qty > 0 then
            list[#list + 1] = { id = id, link = e.link, qty = qty, quality = e.quality, value = value,
                atVendor = (mode == "all" and not auction) or nil }
        end
    end
    table.sort(list, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.id < b.id
    end)
    local legacy = 0
    if t.legacy and mode ~= "all" and mode ~= "sold" then
        local tsm = ns.Prices.HasTSM()
        if mode == "auction" and tsm then legacy = t.legacy.auction
        elseif mode == "vendor" and not tsm then legacy = t.legacy.vendor end
    end
    return list, legacy
end

-- The few most valuable items, kept with a finished run or session so the history
-- tooltips can show them after the full item list is gone.
local TOP_SAVED = 15
local function TopItems(t, mode)
    local list, legacy = Runs.Breakdown(t, mode)
    local top, restCount, restValue = {}, 0, legacy
    for i, e in ipairs(list) do
        if i <= TOP_SAVED then
            top[#top + 1] = { link = e.link, qty = e.qty, value = e.value }
        else
            restCount, restValue = restCount + 1, restValue + e.value
        end
    end
    return { items = top, restCount = restCount, restValue = restValue }
end

-- The total that per hour, "after repairs" and the history go by: gold and every item.
-- (History entries from before 1.3.1 kept gold in their totals: their auction total, or
-- vendor total without TSM.)
function Runs.Total(t)
    local values = Runs.Values(t)
    if values.total then return values.total end
    return ns.Prices.HasTSM() and values.auctionTotal or values.vendorTotal
end

-- Reputation in a run, outdoor session or the login: the net change over every faction,
-- and the factions, biggest change first ({ name, id, gain }).
-- A finished run or session in the history keeps repTotal and repTop instead.
function Runs.RepTotal(t)
    if not t then return 0 end
    if t.repTotal then return t.repTotal end
    local sum = 0
    for _, e in pairs(t.rep or {}) do sum = sum + e.gain end
    return sum
end

function Runs.RepList(t)
    if not t then return {} end
    if t.repTop then return t.repTop end
    local list = {}
    for name, e in pairs(t.rep or {}) do
        if e.gain ~= 0 then list[#list + 1] = { name = name, id = e.id, gain = e.gain } end
    end
    table.sort(list, function(a, b)
        if math.abs(a.gain) ~= math.abs(b.gain) then return math.abs(a.gain) > math.abs(b.gain) end
        return a.name < b.name
    end)
    return list
end

-- One faction's change in a run, session or the login (0 if none).
function Runs.RepFor(t, name)
    if not t then return 0 end
    if t.repTop then
        for _, e in ipairs(t.repTop) do if e.name == name then return e.gain end end
        return 0
    end
    local e = t.rep and t.rep[name]
    return e and e.gain or 0
end

local REP_SAVED = 8
local function RepSaved(t)
    local top = {}
    for i, e in ipairs(Runs.RepList(t)) do
        if i > REP_SAVED then break end
        top[i] = { name = e.name, id = e.id, gain = e.gain }
    end
    return Runs.RepTotal(t), top
end

---------------------------------------------------------------------------
-- Writing
---------------------------------------------------------------------------
local function Changed() ns:Fire("DATA_CHANGED") end

function Runs.Start(name, mapID)
    local run = NewTotals()
    run.name, run.mapID = name or "Dungeon", mapID
    run.start = ns.Clock()
    run.outside = 0
    run.notable = {}
    run.repairStart = ns.Gear and ns.Gear.RepairCost() or 0
    ns.db.run = run
    ns:Fire("RUN_STARTED", run)
    Changed()
    return run
end

-- Ends the current run and puts it in the history if it's worth keeping.
function Runs.Finish()
    local run = ns.db.run
    if not run then return end
    ns.db.run = nil
    local elapsed = Runs.Elapsed(run)
    if elapsed >= Runs.MIN_RUN or Runs.Total(run) > 0 or next(run.rep or {}) then
        local values = Runs.Values(run)
        local entry = {
            name = run.name, mapID = run.mapID, start = run.start, duration = elapsed,
            gold = values.gold, itemsVendor = values.itemsVendor, itemsAuction = values.itemsAuction,
            vendorTotal = values.vendorTotal, auctionTotal = values.auctionTotal, total = values.total, split = true,
            pickpocket = run.pickpocket, lockboxes = run.lockboxes, itemCount = run.itemCount,
            notable = #run.notable,
            topAuction = TopItems(run, "auction"), topVendor = TopItems(run, "vendor"),
            topSold = TopItems(run, "sold"), vendorSold = values.vendorSold,
            repairs = math.max(0, (ns.Gear and ns.Gear.RepairCost() or 0) - (run.repairStart or 0)),
        }
        entry.repTotal, entry.repTop = RepSaved(run)
        table.insert(ns.db.history, 1, entry)
        while #ns.db.history > (ns.db.historySize or 10) do table.remove(ns.db.history) end
    end
    ns:Fire("RUN_FINISHED", run)
    Changed()
end

-- Totals that this gain goes into: always the login, and the run while you're inside it,
-- or the outdoor session while you're not in a dungeon.
local function Targets()
    local out = { ns.db.login }
    local run = ns.db.run
    if Runs.InDungeon() then
        if run and not run.leftAt then out[#out + 1] = run end
    elseif ns.db.outdoor then
        out[#out + 1] = ns.db.outdoor
    end
    return out
end

---------------------------------------------------------------------------
-- Outdoors
---------------------------------------------------------------------------
Runs.MIN_OUTDOOR = 5 * 60 -- shorter outdoor sessions with nothing looted aren't kept
local lastTick

function Runs.Outdoor() return ns.db.outdoor end
function Runs.OutdoorElapsed() return ns.db.outdoor and ns.db.outdoor.time or 0 end

-- Counts time spent outside dungeons since the last tick.
local function TickOutdoor()
    local now = ns.Clock()
    local o = ns.db.outdoor
    if o and lastTick and not Runs.InDungeon() then
        o.time = o.time + math.max(0, math.min(now - lastTick, 60)) -- never a big jump (sleep, alt-tab)
    end
    lastTick = now
end
Runs.TickOutdoor = TickOutdoor

function Runs.StartOutdoor()
    local o = NewTotals()
    o.start, o.time = ns.Clock(), 0
    ns.db.outdoor = o
    lastTick = ns.Clock()
    Changed()
end

-- Files the outdoor session in the history if it's worth keeping, and starts a new one.
function Runs.FinishOutdoor()
    local o = ns.db.outdoor
    if o then
        local values = Runs.Values(o)
        if o.time >= Runs.MIN_OUTDOOR or Runs.Total(o) > 0 or next(o.rep or {}) then
            local repTotal, repTop = RepSaved(o)
            table.insert(ns.db.outdoorHistory, 1, {
                repTotal = repTotal, repTop = repTop,
                name = "Outdoors", start = o.start, duration = o.time,
                gold = values.gold, itemsVendor = values.itemsVendor, itemsAuction = values.itemsAuction,
                vendorTotal = values.vendorTotal, auctionTotal = values.auctionTotal, total = values.total, split = true,
                pickpocket = o.pickpocket, lockboxes = o.lockboxes, itemCount = o.itemCount,
                topAuction = TopItems(o, "auction"), topVendor = TopItems(o, "vendor"),
                topSold = TopItems(o, "sold"), vendorSold = values.vendorSold,
            })
            while #ns.db.outdoorHistory > (ns.db.historySize or 10) do table.remove(ns.db.outdoorHistory) end
        end
    end
    Runs.StartOutdoor()
end

function Runs.AddItem(link, quantity)
    quantity = quantity or 1
    local id = ns.Prices.ItemID(link)
    if not id then return end
    local vendorEach = ns.Prices.Vendor(link)
    local auctionEach = ns.Prices.Auction(link)
    local quality = ns.Prices.Quality(link)
    local lockbox = Runs.LOCKBOXES[id]

    for _, t in ipairs(Targets()) do
        local e = t.items[id]
        if not e then
            e = { link = link, qty = 0, vendor = vendorEach, quality = quality }
            t.items[id] = e
        end
        e.qty = e.qty + quantity
        if auctionEach then e.auction = auctionEach end
        t.itemCount = t.itemCount + quantity
        if lockbox then t.lockboxes = t.lockboxes + quantity end
    end

    local run = ns.db.run
    if run and not run.leftAt then
        local auction = (auctionEach or 0) * quantity
        local counts = ns.Prices.CountsAtAuction(id, quality)
        local value = math.max(vendorEach * quantity, counts and auction or 0)
        if quality >= ns.db.notableQuality or (counts and auction >= ns.db.notableValue) then
            table.insert(run.notable, 1, { link = link, id = id, quantity = quantity, value = value })
            while #run.notable > MAX_NOTABLE do table.remove(run.notable) end
        end
    end
    Changed()
end

-- Sold to a vendor / bought back: marks that many of the item as sold in every live total
-- that has it (the login, the dungeon run even while you've stepped out, the outdoor session).
-- Only what was looted there can be marked; items you already had don't count.
local function MarkSold(id, delta)
    if not id or not delta or delta == 0 then return end
    local any = false
    for _, t in ipairs({ ns.db.login, ns.db.run, ns.db.outdoor }) do
        local e = t and t.items and t.items[id]
        if e then
            local sold = math.max(0, math.min(e.qty, (e.sold or 0) + delta))
            e.sold = sold > 0 and sold or nil
            any = true
        end
    end
    if any then Changed() end
end
function Runs.SoldToVendor(id, n) MarkSold(id, n or 1) end
function Runs.BoughtBack(id, n) MarkSold(id, -(n or 1)) end

function Runs.AddMoney(copper, source)
    if source == "mail" then
        -- not loot: kept apart so it never inflates a run
        ns.db.login.mail = (ns.db.login.mail or 0) + copper
        Changed()
        return
    end
    for _, t in ipairs(Targets()) do
        t.gold = t.gold + copper
        if source == "pickpocket" then t.pickpocket = t.pickpocket + copper end
    end
    Changed()
end

function Runs.AddRep(name, id, delta)
    if not name or not delta or delta == 0 then return end
    for _, t in ipairs(Targets()) do
        t.rep = t.rep or {}
        local e = t.rep[name]
        if not e then e = { gain = 0 } t.rep[name] = e end
        e.gain = e.gain + delta
        e.id = e.id or id
    end
    Changed()
end

---------------------------------------------------------------------------
-- Zoning
---------------------------------------------------------------------------
function Runs.CheckZone()
    TickOutdoor()
    local run = ns.db.run
    if Runs.InDungeon() then
        local name, _, _, _, _, _, _, mapID = GetInstanceInfo()
        if run and run.mapID == mapID and not run.reset then
            if run.leftAt then -- back in: resume
                run.outside = (run.outside or 0) + (ns.Clock() - run.leftAt)
                run.leftAt = nil
                Changed()
            end
            ns:Fire("INSTANCE_ENTERED", mapID, false)
        else
            if run then Runs.Finish() end
            Runs.Start(name, mapID)
            ns:Fire("INSTANCE_ENTERED", mapID, true)
        end
    elseif run and not run.leftAt then
        run.leftAt = ns.Clock()
        ns:Fire("INSTANCE_LEFT", run.mapID)
        Changed()
    end
end

-- Puts a paused run away once you've been outside long enough.
function Runs.Tick()
    TickOutdoor()
    local run = ns.db.run
    if run then run.lastSeen = ns.Clock() end
    if run and run.leftAt and ns.Clock() - run.leftAt >= Runs.OUTSIDE_LIMIT then
        Runs.Finish()
    end
end

-- Time logged out doesn't count toward a run; a long break ends it.
local function CatchUpOffline()
    local run = ns.db.run
    if not (run and run.lastSeen) then return end
    local gap = ns.Clock() - run.lastSeen
    if gap <= 30 then return end
    if run.leftAt then return end -- already paused; the time outside covers it
    if gap >= Runs.OUTSIDE_LIMIT then
        run.leftAt = run.lastSeen
        Runs.Finish()
    else
        run.outside = (run.outside or 0) + gap
    end
end

ns:On("ENTERING_WORLD", function(isInitialLogin)
    Upgrade(ns.db.run)
    Upgrade(ns.db.login)
    UpgradeHistory()
    Upgrade(ns.db.outdoor)
    if isInitialLogin or not ns.db.login then
        ns.db.login = NewTotals()
        ns.db.login.start = ns.Clock()
    end
    -- a new login is a new outdoor session; the last one goes into the history
    if isInitialLogin or not ns.db.outdoor then Runs.FinishOutdoor() end
    lastTick = ns.Clock() -- time away from the game never counts
    CatchUpOffline()
    Runs.CheckZone()
    if ns.db.run then ns.db.run.lastSeen = ns.Clock() end
end)

ns:On("ITEM_LOOTED", Runs.AddItem)
ns:On("VENDOR_SOLD", Runs.SoldToVendor)
ns:On("VENDOR_BOUGHTBACK", Runs.BoughtBack)
ns:On("MONEY_LOOTED", Runs.AddMoney)
ns:On("REP_CHANGED", Runs.AddRep)

-- An instance reset means the next entry is a fresh instance, so a paused run ends.
ns:On("INSTANCE_RESET", function()
    local run = ns.db.run
    if run and run.leftAt then Runs.Finish() end
end)

local f = CreateFrame("Frame")
f:RegisterEvent("ZONE_CHANGED_NEW_AREA")
f:SetScript("OnEvent", function() if ns.db then Runs.CheckZone() end end)
if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(5, function() if ns.db then Runs.Tick() end end)
end
