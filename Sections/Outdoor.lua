-- Outdoors: what you've looted outside dungeons this login, over the time spent out there.
local ADDON, ns = ...

ns:RegisterSection({
    key = "outdoor", name = "Outdoors", order = 12,
    page = "outdoor",
    lines = {
        { key = "time", name = "Time outdoors" },
        { key = "gold", name = "Gold looted" },
        { key = "vendorTotal", name = "Vendor total" }, { key = "auctionTotal", name = "Auction total" }, { key = "perHour", name = "Per hour" },
        { key = "rep", name = "Reputation" },
    },
    Build = function()
        local o = ns.Runs.Outdoor()
        if not o then return end
        if not ns.Feed.connected then
            return "Outdoors", nil, { { label = "Needs Looti by D to count loot.", labelColor = { 0.6, 0.6, 0.6 } } }
        end
        local seconds = ns.Runs.OutdoorElapsed()
        return "Outdoors", ns.Duration(seconds), ns.RepRow(o, ns.TotalsRows(o, seconds, {}))
    end,
})
