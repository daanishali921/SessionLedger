-- This run: what the dungeon you're in has paid so far.
local ADDON, ns = ...

local GOLD = { 1, 0.82, 0 }
local MUTED = { 0.6, 0.6, 0.6 }

-- Rows shared by this run and since login.
function ns.TotalsRows(t, seconds, rows)
    local tsm = ns.Prices.HasTSM()
    local v = ns.Runs.Values(t)
    -- each item counts in one total only; gold is a row of its own
    rows[#rows + 1] = { key = "gold", label = "Gold looted", value = ns.Money(v.gold) }
    local vendorColor = (not tsm) and GOLD or nil
    rows[#rows + 1] = { key = "vendorTotal", label = "Vendor total", value = ns.Money(v.vendorTotal),
        labelColor = vendorColor, valueColor = vendorColor,
        tooltip = function(tt) ns.TotalTooltip(tt, t, "vendor") end }
    if tsm then
        rows[#rows + 1] = { key = "auctionTotal", label = "Auction total", value = ns.Money(v.auctionTotal),
            labelColor = GOLD, valueColor = GOLD, tooltip = function(tt) ns.TotalTooltip(tt, t, "auction") end }
    end
    local perHour = ns.PerHour(ns.Runs.Total(t), seconds)
    rows[#rows + 1] = { key = "perHour", label = "Per hour", value = perHour and ns.MoneyShort(perHour) or "...", valueColor = (not perHour) and MUTED or nil,
        tooltip = function(tt)
            tt:SetText("Per hour")
            tt:AddLine("Gold looted plus the " .. (tsm and "vendor and auction totals" or "vendor total")
                .. ": " .. ns.MoneyShort(ns.Runs.Total(t)) .. ".", 1, 1, 1, true)
        end }
    return rows
end

-- The one-line reputation total under a total (This run, Outdoors, Since login).
function ns.RepRow(t, rows)
    if not next(t.rep or {}) then return rows end
    rows[#rows + 1] = { key = "rep", label = "Reputation", value = ns.SignedText(ns.Runs.RepTotal(t)),
        hint = "The Reputation page has every faction.",
        tooltip = function(tt) ns.RepSummaryTooltip(tt, t) end }
    return rows
end

-- Compact item tooltip for a total: the most valuable items, one line each
-- ("Wool Cloth x14   2g 52s"), the rest summed in one line, then gold and the total.
-- A small grey "v" marks an item counted at vendor price in the auction figures.
local function ItemName(link)
    local color = tostring(link):match("|c(%x%x%x%x%x%x%x%x)") or "ffffffff"
    local name = tostring(link):match("%[(.-)%]") or "?"
    return "|c" .. color .. name .. "|r"
end

-- input: the tooltip, a title, the item list (from Runs.Breakdown or a saved top list),
--        what's not listed (count and value), the gold, the total, and "auction" or "vendor"
function ns.ItemsTooltip(tt, title, items, restCount, restValue, total, mode)
    local G = { 0.6, 0.6, 0.6 }
    tt:SetText(title)
    ns.AddItemLines(tt, items, restCount, restValue)
    tt:AddDoubleLine("Total", ns.MoneyShort(total), 1, 0.82, 0, 1, 0.82, 0)
    if mode == "auction" then
        tt:AddLine("Items that count at auction value. The rest are in the vendor total.", G[1], G[2], G[3], true)
    elseif ns.Prices.HasTSM() then
        tt:AddLine("Items that don't count at auction value (Options > Auction value). Gold isn't included.", G[1], G[2], G[3], true)
    end
end

-- The item lines alone (also used under the history details). Returns whether any
-- item was marked as counted at vendor price.
function ns.AddItemLines(tt, items, restCount, restValue)
    local G = { 0.6, 0.6, 0.6 }
    local shown, anyVendor = ns.db.tooltipItems, false
    for i, e in ipairs(items) do
        if i > shown then
            restCount, restValue = restCount + 1, restValue + e.value
        else
            local left = ItemName(e.link) .. (e.qty > 1 and (" |cff999999x" .. e.qty .. "|r") or "")
            local right = ns.MoneyShort(e.value) .. (e.atVendor and " |cff999999v|r" or "")
            tt:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1)
            if e.atVendor then anyVendor = true end
        end
    end
    if #items == 0 and restValue == 0 then tt:AddLine("No items yet.", G[1], G[2], G[3]) end
    if restCount > 0 or restValue > 0 then
        local what = restCount > 0 and ("+" .. restCount .. " more item" .. (restCount == 1 and "" or "s")) or "Earlier loot"
        tt:AddDoubleLine(what, ns.MoneyShort(restValue), G[1], G[2], G[3], G[1], G[2], G[3])
    end
    return anyVendor
end

-- The tooltip for a live run, outdoor session or login total.
function ns.TotalTooltip(tt, t, mode)
    local list, legacy = ns.Runs.Breakdown(t, mode)
    local v = ns.Runs.Values(t)
    local title = mode == "auction" and "Auction total" or "Vendor total"
    local total = mode == "auction" and v.auctionTotal or v.vendorTotal
    ns.ItemsTooltip(tt, title, list, 0, legacy, total, mode)
end

ns:RegisterSection({
    key = "run", name = "This run", order = 10,
    page = "run",
    lines = {
        { key = "time", name = "Time in the dungeon" },
        { key = "gold", name = "Gold looted" },
        { key = "vendorTotal", name = "Vendor total" }, { key = "auctionTotal", name = "Auction total" }, { key = "perHour", name = "Per hour" },
        { key = "repairs", name = "Repairs and after repairs" },
        { key = "rep", name = "Reputation" },
        { key = "lastRun", name = "Last run, outside dungeons" },
        { key = "status", name = "\"Not in a dungeon\" note" },
    },
    Build = function()
        if not ns.Feed.connected then
            return "This run", nil, { { label = "Needs Looti by D to count loot.", labelColor = MUTED } }
        end
        local run = ns.Runs.Current()
        if not run then
            local last = ns.db.history[1]
            local rows = { { key = "status", label = "Not in a dungeon.", labelColor = MUTED } }
            if last then
                rows[#rows + 1] = { key = "lastRun", label = "Last: " .. last.name, value = ns.Money(ns.Runs.Total(last)) }
            end
            return "This run", nil, rows
        end
        local elapsed = ns.Runs.Elapsed(run)
        local rows = ns.TotalsRows(run, elapsed, {})
        local repairs = math.max(0, ns.Gear.RepairCost() - (run.repairStart or 0))
        if repairs > 0 then
            rows[#rows + 1] = { key = "repairs", label = "Repairs so far", value = ns.Money(repairs), valueColor = { 1, 0.4, 0.4 } }
            rows[#rows + 1] = { key = "repairs", label = "After repairs", value = ns.Money(ns.Runs.Total(run) - repairs),
                tooltip = function(tt) tt:SetText("After repairs") tt:AddLine("Gold looted plus the item totals, minus repairs so far.", 1, 1, 1, true) end }
        end
        ns.RepRow(run, rows)
        local header = run.name
        local right = ns.Duration(elapsed) .. (run.leftAt and "  |cff999999(outside)|r" or "")
        return header, right, rows
    end,
})
