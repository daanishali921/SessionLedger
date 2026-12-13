-- Run history: the last few finished runs; hover one for the details.
local ADDON, ns = ...

-- The details of a finished run or outdoor session (also used by the history window).
function ns.HistoryTooltip(tt, h)
    local total = ns.Runs.Total(h)
    local perHour = ns.PerHour(total, h.duration)
    local L, W = { 0.8, 0.8, 0.8 }, { 1, 1, 1 }
    local function Line(a, b, c) c = c or W tt:AddDoubleLine(a, b, L[1], L[2], L[3], c[1], c[2], c[3]) end
    tt:SetText(h.name)
    Line("Started", date("%b %d, %H:%M", h.start))
    Line(h.name == "Outdoors" and "Time outdoors" or "Time", ns.Duration(h.duration))
    Line("Gold looted", ns.Money(h.gold))
    if h.split then
        Line("Vendor total", ns.Money(h.vendorTotal))
        if (h.vendorSold or 0) > 0 then Line("   sold to vendor", ns.Money(h.vendorSold), { 0.13, 1, 0.13 }) end
        Line("Auction total", ns.Money(h.auctionTotal))
        Line("Total", ns.Money(h.total), { 1, 0.82, 0 })
    else -- from before 1.3.1: both totals had gold and every item in them
        Line("Items (vendor)", ns.Money(h.itemsVendor))
        Line("Items (auction)", ns.Money(h.itemsAuction))
        Line("Vendor total", ns.Money(h.vendorTotal))
        Line("Auction total", ns.Money(h.auctionTotal), { 1, 0.82, 0 })
        tt:AddLine("Older entry: both totals include gold, and every item.", 0.6, 0.6, 0.6, true)
    end
    if perHour then Line("Per hour", ns.MoneyShort(perHour)) end
    if (h.repairs or 0) > 0 then Line("Repairs", ns.Money(h.repairs), { 1, 0.4, 0.4 }) end
    if (h.pickpocket or 0) > 0 then Line("Pickpocketed", ns.Money(h.pickpocket)) end
    if (h.lockboxes or 0) > 0 then Line("Lockboxes", h.lockboxes) end
    if (h.notable or 0) > 0 then Line("Notable drops", h.notable) end
    if h.repTop and #h.repTop > 0 then
        Line("Reputation", ns.SignedText(h.repTotal or 0))
        for i, e in ipairs(h.repTop) do
            if i > 5 then break end
            tt:AddDoubleLine("   " .. e.name, ns.SignedText(e.gain), 0.6, 0.6, 0.6, 1, 1, 1)
        end
    end
    -- the most valuable items, as they were valued when it finished
    local lists = h.split and { { h.topAuction, "Auction total" }, { h.topVendor, (h.topSold and #h.topSold.items > 0) and "Vendor total, still in bags" or "Vendor total" } }
        or { { ns.Prices.HasTSM() and h.topAuction or h.topVendor, ns.Prices.HasTSM() and "Items (auction)" or "Items (vendor)" } }
    for _, l in ipairs(lists) do
        local top = l[1]
        if top and (#top.items > 0 or (top.restValue or 0) > 0) then
            tt:AddLine(" ")
            tt:AddLine(l[2], 1, 0.82, 0)
            ns.AddItemLines(tt, top.items, top.restCount, top.restValue)
        end
    end
    if h.split and h.topSold and #h.topSold.items > 0 then
        ns.SoldSide(tt, h.topSold.items, h.topSold.restCount, h.topSold.restValue, h.vendorSold or 0)
    end
end


ns:RegisterSection({
    key = "history", name = "Recent runs", order = 80,
    page = "history",
    lines = {
        { key = "time", name = "\"last N of M\" count" },
        { key = "duration", name = "How long each took" },
        { key = "value", name = "Each run's total" },
        { key = "status", name = "\"No finished runs\" note" },
        { key = "open", name = "\"Open the history\" link" },
    },
    Build = function()
        local rows, shown = {}, ns.db.historyShown
        local showDuration, showValue = ns:RowShown("history", "duration"), ns:RowShown("history", "value")
        for i = 1, math.min(shown, #ns.db.history) do
            local h = ns.db.history[i]
            local total = ns.Runs.Total(h)
            rows[#rows + 1] = {
                onClick = function() ns.History:Show("dungeon") end,
                hint = "Click to open the history",
                label = h.name .. (showDuration and ("  |cff999999" .. ns.Duration(h.duration) .. "|r") or ""),
                value = showValue and ns.MoneyShort(total) or nil,
                tooltip = function(tt) ns.HistoryTooltip(tt, h) end,
            }
        end
        if #rows == 0 then rows[1] = { key = "status", label = "No finished runs yet.", labelColor = { 0.6, 0.6, 0.6 } } end
        rows[#rows + 1] = { key = "open", label = "|cff66bbffOpen the history...|r", onClick = function() ns.History:Show() end }
        local more = #ns.db.history > shown and ("last " .. shown .. " of " .. #ns.db.history) or nil
        return "Recent runs", more, rows
    end,
})
