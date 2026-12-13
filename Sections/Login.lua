-- Since logging on: every item and coin looted this session, dungeons or not.
local ADDON, ns = ...

ns:RegisterSection({
    key = "login", name = "Since login", order = 20,
    page = "login",
    lines = {
        { key = "time", name = "Time since login" },
        { key = "gold", name = "Gold looted" },
        { key = "vendorTotal", name = "Vendor total" }, { key = "auctionTotal", name = "Auction total" }, { key = "perHour", name = "Per hour" },
        { key = "rep", name = "Reputation" },
        { key = "runs", name = "Dungeon runs" },
        { key = "mail", name = "Mailbox gold" },
    },
    Build = function()
        local login = ns.Runs.Login()
        if not login or not ns.Feed.connected then return end
        local elapsed = ns.Runs.LoginElapsed()
        local rows = ns.RepRow(login, ns.TotalsRows(login, elapsed, {}))
        local runs = ns.Runs.Current() and 1 or 0
        for _, h in ipairs(ns.db.history) do if h.start >= login.start then runs = runs + 1 end end
        if runs > 0 then rows[#rows + 1] = { key = "runs", label = "Dungeon runs", value = tostring(runs) } end
        if (login.mail or 0) > 0 then
            rows[#rows + 1] = { key = "mail", label = "From the mailbox (not loot)", value = ns.Money(login.mail), labelColor = { 0.6, 0.6, 0.6 } }
        end
        return "Since login", ns.Duration(elapsed), rows
    end,
})
