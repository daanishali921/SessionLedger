-- History window: every finished dungeon run and earlier outdoor session, with totals.
-- Opened from the book on the panel, "Open the history" under Recent runs, or /sledger history.
local ADDON, ns = ...

local History = {}
ns.History = History

local ROWS, ROW_H = 14, 18
local COLS = { -- x, width, justify
    when  = { 12, 92, "LEFT" },  where = { 108, 150, "LEFT" }, time = { 262, 60, "RIGHT" },
    vendor = { 326, 84, "RIGHT" }, auction = { 414, 84, "RIGHT" }, hour = { 502, 70, "RIGHT" },
}
local frame, tabs, rows, summary, pageText, emptyText
local list, offset = "dungeon", 0

local function Entries()
    return list == "dungeon" and ns.db.history or ns.db.outdoorHistory
end

local function Cell(parent, col, font)
    local c = COLS[col]
    local fs = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
    fs:SetPoint("LEFT", parent, "LEFT", c[1], 0)
    fs:SetWidth(c[2])
    fs:SetJustifyH(c[3])
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

-- A line under the tabs: how many, the sum, the average per hour, and the best one.
local function Summary(entries)
    if #entries == 0 then return "" end
    local total, seconds, best = 0, 0, nil
    for _, h in ipairs(entries) do
        local t = ns.Runs.Total(h)
        total, seconds = total + t, seconds + (h.duration or 0)
        if not best or t > ns.Runs.Total(best) then best = h end
    end
    local perHour = ns.PerHour(total, seconds)
    local what = list == "dungeon" and (#entries == 1 and "run" or "runs") or (#entries == 1 and "session" or "sessions")
    local text = #entries .. " " .. what .. "   |cffffd100" .. ns.MoneyShort(total) .. "|r"
    if perHour then text = text .. "   " .. ns.MoneyShort(perHour) .. " per hour" end
    if list == "dungeon" and best then text = text .. "   best: " .. best.name .. " " .. ns.MoneyShort(ns.Runs.Total(best)) end
    return text
end

function History:Refresh()
    if not frame or not frame:IsShown() then return end
    local entries = Entries()
    tabs.dungeon:SetText("Dungeon runs (" .. #ns.db.history .. ")")
    tabs.outdoor:SetText("Outdoors (" .. #ns.db.outdoorHistory .. ")")
    if list == "dungeon" then tabs.dungeon:LockHighlight() tabs.outdoor:UnlockHighlight()
    else tabs.outdoor:LockHighlight() tabs.dungeon:UnlockHighlight() end

    offset = math.max(0, math.min(offset, #entries - ROWS))
    for i, row in ipairs(rows) do
        local h = entries[offset + i]
        row.entry = h
        if h then
            local total = ns.Runs.Total(h)
            local perHour = ns.PerHour(total, h.duration)
            row.when:SetText(date("%b %d %H:%M", h.start))
            row.where:SetText(h.name)
            row.time:SetText(ns.Duration(h.duration))
            row.vendor:SetText(ns.MoneyShort(h.vendorTotal or 0))
            row.auction:SetText(ns.MoneyShort(h.auctionTotal or 0))
            -- entries from before 1.3.1 counted gold and every item in both: greyed
            if h.split then row.vendor:SetTextColor(1, 1, 1) row.auction:SetTextColor(1, 0.82, 0)
            else row.vendor:SetTextColor(0.6, 0.6, 0.6) row.auction:SetTextColor(0.6, 0.6, 0.6) end
            row.hour:SetText(perHour and ns.MoneyShort(perHour) or "...")
            row:Show()
        else
            row:Hide()
        end
    end
    emptyText:SetShown(#entries == 0)
    emptyText:SetText(list == "dungeon" and "No finished dungeon runs yet." or "No earlier outdoor sessions yet. Each login's outdoor loot is saved here when you next log in.")
    summary:SetText(Summary(entries))
    local pages = math.max(1, math.ceil(#entries / ROWS))
    pageText:SetText(#entries > ROWS and ("Page " .. (math.floor(offset / ROWS) + 1) .. " of " .. pages) or "")
end

local function Build()
    frame = CreateFrame("Frame", "SessionLedgerHistory", UIParent, "BackdropTemplate")
    frame:SetSize(590, 108 + ROWS * ROW_H + 44)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetBackdrop({
        bgFile = ns.Media.dialogBgDark, edgeFile = ns.Media.tooltipBorder,
        tile = true, tileSize = 32, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    frame:SetBackdropBorderColor(0.6, 0.6, 0.6)
    frame:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "SessionLedgerHistory") end -- Esc closes it

    local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("SessionLedger history")
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    ns.UI.Button(frame, "Session log", 440, -10, 110, function() frame:Hide() ns.LogWindow.Show() end)

    tabs = {
        dungeon = ns.UI.Button(frame, "Dungeon runs", 12, -38, 150, function() list, offset = "dungeon", 0 History:Refresh() end),
        outdoor = ns.UI.Button(frame, "Outdoors", 166, -38, 150, function() list, offset = "outdoor", 0 History:Refresh() end),
    }
    summary = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    summary:SetPoint("TOPLEFT", 14, -68)

    local head = CreateFrame("Frame", nil, frame)
    head:SetPoint("TOPLEFT", 4, -84)
    head:SetSize(580, 18)
    for col, text in pairs({ when = "When", where = "Where", time = "Time", vendor = "Vendor total", auction = "Auction total", hour = "Per hour" }) do
        Cell(head, col, "GameFontNormalSmall"):SetText(text)
    end
    local line = frame:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 0.82, 0, 0.25)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 14, -102)
    line:SetPoint("TOPRIGHT", -14, -102)

    rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Frame", nil, frame)
        row:SetSize(580, ROW_H)
        row:SetPoint("TOPLEFT", 4, -104 - (i - 1) * ROW_H)
        if i % 2 == 0 then
            local stripe = row:CreateTexture(nil, "BACKGROUND")
            stripe:SetAllPoints()
            stripe:SetColorTexture(1, 1, 1, 0.04)
        end
        for col in pairs(COLS) do row[col] = Cell(row, col) end
        row.auction:SetTextColor(1, 0.82, 0)
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            if not self.entry then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            ns.HistoryTooltip(GameTooltip, self.entry)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        rows[i] = row
    end
    emptyText = frame:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    emptyText:SetPoint("TOP", 0, -130)
    emptyText:SetWidth(520)

    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) offset = offset - delta * 3 History:Refresh() end)

    local bottom = -(108 + ROWS * ROW_H + 8)
    ns.UI.Button(frame, "<", 12, bottom, 30, function() offset = offset - ROWS History:Refresh() end)
    ns.UI.Button(frame, ">", 46, bottom, 30, function() offset = offset + ROWS History:Refresh() end)
    pageText = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    pageText:SetPoint("TOPLEFT", 84, bottom - 6)
    ns.UI.Button(frame, "Clear this list", 446, bottom, 130, function()
        StaticPopupDialogs.SESSIONLEDGER_CLEAR = StaticPopupDialogs.SESSIONLEDGER_CLEAR or {
            button1 = YES or "Yes", button2 = NO or "No", timeout = 0, whileDead = true, hideOnEscape = true,
        }
        local d = StaticPopupDialogs.SESSIONLEDGER_CLEAR
        d.text = list == "dungeon" and "Forget every finished dungeon run?" or "Forget every earlier outdoor session?"
        d.OnAccept = function() wipe(Entries()) offset = 0 ns:Fire("DATA_CHANGED") History:Refresh() end
        StaticPopup_Show("SESSIONLEDGER_CLEAR")
    end)
    frame:SetScript("OnShow", function() History:Refresh() end)
end

function History:Show(which)
    if not frame then Build() end
    if which then list, offset = which, 0 end
    frame:Show()
    History:Refresh()
end

function History:Hide() if frame then frame:Hide() end end
function History:IsShown() return frame ~= nil and frame:IsShown() end
function History:Toggle() if History:IsShown() then History:Hide() else History:Show() end end
function History:Frame() return frame, rows end

ns:On("DATA_CHANGED", function() History:Refresh() end)
