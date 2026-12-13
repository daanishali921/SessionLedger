-- Reputation: every faction that moved this run (in a dungeon) or this outdoor session,
-- each drawn like a line of Forever's Reputation window: name and change on the left, the
-- window's own bar on the right in the standing colour, with the standing inside.
-- Hover a faction for the numbers; click it to watch it on the experience bar.
local ADDON, ns = ...

local MUTED = { 0.6, 0.6, 0.6 }

-- What the page is about right now: the run in a dungeon, else the outdoor session.
local function Context()
    if ns.Runs.InDungeon() then return ns.Runs.Current(), ns.Runs.Elapsed(ns.Runs.Current()), "This run" end
    return ns.Runs.Outdoor(), ns.Runs.OutdoorElapsed(), "Outdoors"
end

local function PerHour(gain, seconds)
    if not seconds or seconds < 60 then return nil end
    return gain * 3600 / seconds
end

local function FactionTooltip(tt, e, info, seconds, where)
    local W, L = { 1, 1, 1 }, { 0.8, 0.8, 0.8 }
    local function Line(a, b) tt:AddDoubleLine(a, b, L[1], L[2], L[3], W[1], W[2], W[3]) end
    tt:SetText(e.name)
    if info then
        Line(ns.Rep.Standing(info.reaction), info.capped and "" or (ns.Big(info.rank) .. " / " .. ns.Big(info.max)))
    end
    Line(where, ns.SignedText(e.gain))
    Line("Since login", ns.SignedText(ns.Runs.RepFor(ns.Runs.Login(), e.name)))
    local perHour = PerHour(e.gain, seconds)
    if perHour then Line("Per hour", ns.Big(perHour)) end
    if info and not info.capped then
        local left = info.max - info.rank
        Line("To " .. ns.Rep.Standing(info.reaction + 1), ns.Big(left))
        if perHour and perHour > 0 then Line("At this pace", "about " .. ns.Duration(left / perHour * 3600)) end
    end
end

-- The tooltip on a total's "Reputation" line: its factions, biggest change first.
function ns.RepSummaryTooltip(tt, t)
    tt:SetText("Reputation")
    local list = ns.Runs.RepList(t)
    for i, e in ipairs(list) do
        if i > 10 then
            tt:AddLine("+" .. (#list - 10) .. " more", MUTED[1], MUTED[2], MUTED[3])
            break
        end
        tt:AddDoubleLine(e.name, ns.SignedText(e.gain), 1, 1, 1, 1, 1, 1)
    end
end

local function FactionRow(e, seconds, where)
    local id = e.id or ns.Rep.IDFor(e.name)
    local info = id and ns.Rep.Info(id)
    local row = {
        key = "faction", label = e.name, labelColor = { 1, 1, 1 },
        value = ns.SignedText(e.gain),
        tooltip = function(tt) FactionTooltip(tt, e, info, seconds, where) end,
    }
    if info then
        local r, g, b = ns.Rep.Color(info.reaction)
        row.bar = { fill = info.capped and 1 or (info.max > 0 and info.rank / info.max or 0),
                    r = r, g = g, b = b, text = ns.Rep.Standing(info.reaction) }
        row.hint = ns.Rep.IsWatched(id) and "Shown on your experience bar." or "Click to watch it on the experience bar."
        row.onClick = function() ns.Rep.Watch(id) end
    end
    return row
end

ns:RegisterSection({
    key = "reputation", name = "Reputation", order = 25, page = "rep",
    lines = {
        { key = "time", name = "Total and per hour" },
        { key = "faction", name = "Factions" },
        { key = "more", name = "\"+N more\" line" },
        { key = "status", name = "\"No changes yet\" note" },
    },
    Build = function()
        local t, seconds, where = Context()
        if not t then
            return "Reputation", nil, { { key = "status", label = "Not in a dungeon.", labelColor = MUTED } }
        end
        local list = ns.Runs.RepList(t)
        local rows, listed = {}, ns.db.repShown
        for i = 1, math.min(listed, #list) do rows[#rows + 1] = FactionRow(list[i], seconds, where) end
        if #list > listed then
            local rest = {}
            for i = listed + 1, #list do rest[#rest + 1] = list[i] end
            rows[#rows + 1] = {
                key = "more", label = "+" .. #rest .. " more", labelColor = MUTED,
                tooltip = function(tt)
                    tt:SetText("More factions")
                    for _, e in ipairs(rest) do tt:AddDoubleLine(e.name, ns.SignedText(e.gain), 1, 1, 1, 1, 1, 1) end
                end,
            }
        end
        if #list == 0 then
            rows[1] = { key = "status", label = "No reputation changes yet.", labelColor = MUTED }
            return "Reputation", nil, rows
        end
        local total = ns.Runs.RepTotal(t)
        local perHour = PerHour(total, seconds)
        local right = ns.SignedText(total) .. (perHour and ("  |cff999999" .. ns.Big(perHour) .. "/h|r") or "")
        return "Reputation", right, rows
    end,
})
