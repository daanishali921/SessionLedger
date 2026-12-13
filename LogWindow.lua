-- Log window: every session on the left, and the chosen session's events on the right,
-- with its totals, a checkbox per category, a search box, and Export for a CSV to copy.
-- Opened with /sledger log, or the Log button in the history window.
local ADDON, ns = ...
local Log = ns.Log

local LogWindow = {}
ns.LogWindow = LogWindow

local W, H = 960, 600
local LIST_W = 250
local ROWS, ROW_H = 24, 17
local SESSION_ROWS, SESSION_H = 14, 34
local frame, sessionRows, rows, summary, countText, search, scroll, sessionOffset
local checks = {}
local selected          -- the session shown (a table from Log.Sessions())
local events, shown = {}, {}
local offset = 0
local dirty = true

local CAT_COLORS = {
    Loot = { 0.12, 0.8, 0.12 }, Money = { 1, 0.82, 0 }, Spending = { 0.9, 0.3, 0.3 }, Reputation = { 0.2, 0.7, 0.4 },
    XP = { 0.6, 0.4, 0.9 }, Professions = { 0.3, 0.6, 0.9 }, Kills = { 0.7, 0.2, 0.2 }, Deaths = { 0.4, 0.4, 0.4 },
    PvP = { 0.8, 0.3, 0.8 }, Quests = { 0.9, 0.75, 0.3 }, Places = { 0.6, 0.5, 0.3 }, Group = { 0.4, 0.8, 0.9 },
    Snapshots = { 1, 0.82, 0 }, Other = { 0.5, 0.5, 0.5 },
}

local function Plain(text) return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

---------------------------------------------------------------------------
-- Session list
---------------------------------------------------------------------------
local function SessionList()
    local list, out = Log.Sessions(), {}
    for i = #list, 1, -1 do out[#out + 1] = list[i] end -- newest first
    return out
end

local function DayLabel(t)
    local today = date("%Y-%m-%d", ns.Clock())
    local yesterday = date("%Y-%m-%d", ns.Clock() - 86400)
    local day = date("%Y-%m-%d", t)
    local clock = date("%H:%M", t)
    if day == today then return "Today, " .. clock end
    if day == yesterday then return "Yesterday, " .. clock end
    return date("%a, %b %d", t) .. ", " .. clock
end

local function NetChange(s)
    if s.netStart and s.netEnd then return s.netEnd - s.netStart end
    return (s.goldIn or 0) - (s.goldOut or 0)
end

function LogWindow.RefreshSessions()
    local list = SessionList()
    sessionOffset = math.max(0, math.min(sessionOffset or 0, #list - SESSION_ROWS))
    for i, row in ipairs(sessionRows) do
        local sess = list[sessionOffset + i]
        row.sess = sess
        if sess then
            local s = Log.Totals(sess)
            local live = Log.Current() == sess
            local dur = (sess.stop or sess.lastSeen or sess.start) - sess.start
            local lv = (s.lvlStart and s.lvlEnd and s.lvlEnd ~= s.lvlStart) and (s.lvlStart .. "→" .. s.lvlEnd) or tostring(s.lvlEnd or sess.level or "?")
            row.a:SetText(DayLabel(sess.start))
            row.ar:SetText(live and "now" or ns.Duration(dur))
            row.b:SetText((sess.char or "?") .. " · " .. lv .. (live and (" · " .. ns.Duration(dur)) or ""))
            local net = NetChange(s)
            row.br:SetText(net >= 0 and ("|cff40e040+" .. ns.MoneyShort(net) .. "|r") or ns.MoneyShort(net))
            row.hl:SetShown(sess == selected)
            row:Show()
        else
            row:Hide()
        end
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local function Filtered()
    local out = {}
    local needle = search and search:GetText() or ""
    needle = needle:lower()
    local hidden = ns.db.logHidden or {}
    for _, e in ipairs(events) do
        if not hidden[e.cat] then
            local ok = true
            if needle ~= "" then
                local text, value = Log.Describe(e)
                local hay = (Plain(text) .. " " .. Plain(value) .. " " .. (e.z or "") .. " " .. (e.s or "")):lower()
                ok = hay:find(needle, 1, true) ~= nil
            end
            if ok then out[#out + 1] = e end
        end
    end
    return out
end
LogWindow.Filtered = function() return shown end

local function SummaryText(sess)
    local s = Log.Summarize(sess, events)
    local parts = { "|cffffd100" .. DayLabel(sess.start) .. "|r" }
    parts[#parts + 1] = "Gold in " .. ns.MoneyShort(s.goldIn)
    parts[#parts + 1] = "out " .. ns.MoneyShort(-s.goldOut)
    if s.netStart then
        local net = (s.netEnd or s.netStart) - s.netStart
        if s.netEnd then parts[#parts + 1] = "Net worth " .. (net >= 0 and "|cff40e040+" or "") .. ns.MoneyShort(net) .. (net >= 0 and "|r" or "") end
    end
    parts[#parts + 1] = "Loot " .. ns.MoneyShort(s.loot)
    parts[#parts + 1] = "XP " .. ns.Big(s.xp)
    parts[#parts + 1] = "Rep " .. ns.SignedText(s.rep)
    if s.honor ~= 0 then parts[#parts + 1] = "Honor " .. ns.Big(s.honor) end
    parts[#parts + 1] = "Kills " .. s.kills
    parts[#parts + 1] = "Deaths " .. s.deaths
    return table.concat(parts, "    ")
end

function LogWindow.Rebuild()
    if not selected then selected = Log.Current() or SessionList()[1] end
    events = selected and Log.Events(selected) or {}
    dirty = false
end

function LogWindow.Refresh()
    if not frame or not frame:IsShown() then return end
    if dirty then LogWindow.Rebuild() end
    LogWindow.RefreshSessions()
    shown = Filtered()
    summary:SetText(selected and SummaryText(selected) or "No sessions logged yet.")
    local maxOffset = math.max(0, #shown - ROWS)
    offset = math.max(0, math.min(offset, maxOffset))
    if scroll and FauxScrollFrame_Update then
        FauxScrollFrame_Update(scroll, #shown, ROWS, ROW_H)
        offset = FauxScrollFrame_GetOffset(scroll) or offset
    end
    for i, row in ipairs(rows) do
        local e = shown[offset + i]
        row.e = e
        if e then
            local text, value = Log.Describe(e)
            local def = Log.KindDef(e.kind)
            local band = def and def.Band
            row.band:SetShown(band and true or false)
            row.tm:SetText(band and "" or date("%H:%M:%S", e.time))
            row.tx:SetText(band and ("|cffffd100" .. Plain(text) .. "|r") or text)
            row.vl:SetText(value or "")
            local where = e.z and (e.s and e.s ~= e.z and (e.z .. " · " .. e.s) or e.z) or ""
            if e.x and e.y then where = where .. " · " .. math.floor(e.x / 10 + 0.5) .. "," .. math.floor(e.y / 10 + 0.5) end
            row.zn:SetText(band and "" or where)
            local c = CAT_COLORS[e.cat] or CAT_COLORS.Other
            row.dot:SetColorTexture(c[1], c[2], c[3], band and 0 or 0.9)
            row:Show()
        else
            row:Hide()
        end
    end
    local total = selected and selected.n or 0
    local note = selected and selected.packed and "  ·  packed" or (selected and Log.Current() == selected and "  ·  this session" or "")
    countText:SetText(#shown .. " of " .. #events .. " events" .. note .. ((selected and selected.dropped) and ("  ·  " .. selected.dropped .. " past the limit") or ""))
end

function LogWindow.Select(sess)
    selected = sess
    offset = 0
    dirty = true
    if scroll and FauxScrollFrame_OnVerticalScroll then scroll:SetVerticalScroll(0) end
    LogWindow.Refresh()
end

---------------------------------------------------------------------------
-- Export: the shown events as CSV, to copy
---------------------------------------------------------------------------
local BASE_COLS = { "time", "seconds", "category", "kind", "zone", "subzone", "x", "y" }

local function CSVCell(v)
    if v == nil then return "" end
    v = tostring(v)
    if v:find('[,"\n]') then v = '"' .. v:gsub('"', '""') .. '"' end
    return v
end

function LogWindow.CSV(list, sess)
    local extra, seen = {}, {}
    local skip = { time = 1, t = 1, k = 1, kind = 1, cat = 1, z = 1, s = 1, x = 1, y = 1 }
    for _, e in ipairs(list) do
        for name in pairs(e) do
            if not skip[name] and not seen[name] then seen[name] = true extra[#extra + 1] = name end
        end
    end
    table.sort(extra)
    local lines = { table.concat(BASE_COLS, ",") .. (#extra > 0 and ("," .. table.concat(extra, ",")) or "") }
    for _, e in ipairs(list) do
        local cells = { date("%Y-%m-%d %H:%M:%S", e.time), string.format("%.1f", (e.t or 0) / 10), e.cat, e.kind,
                        e.z, e.s, e.x and string.format("%.1f", e.x / 10) or nil, e.y and string.format("%.1f", e.y / 10) or nil }
        local out = {}
        for i = 1, #BASE_COLS do out[i] = CSVCell(cells[i]) end
        for _, name in ipairs(extra) do out[#out + 1] = CSVCell(e[name]) end
        lines[#lines + 1] = table.concat(out, ",")
    end
    return table.concat(lines, "\n")
end

local exportFrame, exportBox
local function ShowExport()
    if not exportFrame then
        exportFrame = CreateFrame("Frame", "SessionLedgerExport", UIParent, "BackdropTemplate")
        exportFrame:SetSize(640, 420)
        exportFrame:SetPoint("CENTER")
        exportFrame:SetFrameStrata("FULLSCREEN_DIALOG")
        exportFrame:EnableMouse(true)
        exportFrame:SetBackdrop({ bgFile = ns.Media.dialogBgDark, edgeFile = ns.Media.tooltipBorder,
            tile = true, tileSize = 32, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
        exportFrame:SetBackdropBorderColor(0.6, 0.6, 0.6)
        local t = exportFrame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
        t:SetPoint("TOPLEFT", 14, -12)
        t:SetText("Export (CSV)")
        local hint = exportFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        hint:SetPoint("TOPLEFT", 14, -34)
        hint:SetText("It's all selected: press Ctrl+C to copy, then paste it into a file or a spreadsheet.")
        local close = CreateFrame("Button", nil, exportFrame, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
        local sf = CreateFrame("ScrollFrame", "SessionLedgerExportScroll", exportFrame, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 14, -54)
        sf:SetPoint("BOTTOMRIGHT", -32, 14)
        exportBox = CreateFrame("EditBox", nil, sf)
        exportBox:SetMultiLine(true)
        exportBox:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
        exportBox:SetWidth(580)
        exportBox:SetAutoFocus(false)
        exportBox:SetScript("OnEscapePressed", function() exportFrame:Hide() end)
        sf:SetScrollChild(exportBox)
        if UISpecialFrames then table.insert(UISpecialFrames, "SessionLedgerExport") end
    end
    exportBox:SetText(LogWindow.CSV(shown, selected))
    exportFrame:Show()
    exportBox:SetFocus()
    exportBox:HighlightText()
end
LogWindow.ShowExport = ShowExport

---------------------------------------------------------------------------
-- Building the window
---------------------------------------------------------------------------
local function EventTooltip(row)
    local e = row.e
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_CURSOR")
    if e.iid then
        GameTooltip:SetHyperlink("item:" .. e.iid)
    else
        local text = Log.Describe(e)
        GameTooltip:SetText(Plain(text), 1, 1, 1, 1, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("When", date("%Y-%m-%d %H:%M:%S", e.time), 0.6, 0.6, 0.6, 1, 1, 1)
    GameTooltip:AddDoubleLine("Category", e.cat .. " · " .. e.kind, 0.6, 0.6, 0.6, 1, 1, 1)
    local names = {}
    for name in pairs(e) do
        if not ({ time = 1, t = 1, k = 1, kind = 1, cat = 1 })[name] then names[#names + 1] = name end
    end
    table.sort(names)
    for _, name in ipairs(names) do GameTooltip:AddDoubleLine(name, tostring(e[name]), 0.6, 0.6, 0.6, 1, 1, 1) end
    GameTooltip:Show()
end

local function Build()
    frame = CreateFrame("Frame", "SessionLedgerLog", UIParent, "BackdropTemplate")
    frame:SetSize(W, H)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetBackdrop({ bgFile = ns.Media.dialogBgDark, edgeFile = ns.Media.tooltipBorder,
        tile = true, tileSize = 32, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    frame:SetBackdropBorderColor(0.6, 0.6, 0.6)
    frame:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "SessionLedgerLog") end

    local title = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("SessionLedger log")
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    ns.UI.Button(frame, "History", 200, -10, 90, function() frame:Hide() ns.History:Show() end)

    -- sessions
    local left = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    left:SetPoint("TOPLEFT", 12, -40)
    left:SetSize(LIST_W, H - 54)
    left:SetBackdrop({ bgFile = ns.Media.tooltipBg, edgeFile = ns.Media.tooltipBorder, tile = true, tileSize = 16,
        edgeSize = 10, insets = { left = 2, right = 2, top = 2, bottom = 2 } })
    left:SetBackdropColor(0, 0, 0, 0.5)
    left:SetBackdropBorderColor(0.4, 0.4, 0.4)
    local lh = left:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    lh:SetPoint("TOPLEFT", 8, -6)
    lh:SetText("Sessions")
    sessionRows = {}
    for i = 1, SESSION_ROWS do
        local r = CreateFrame("Button", nil, left)
        r:SetSize(LIST_W - 10, SESSION_H)
        r:SetPoint("TOPLEFT", 5, -22 - (i - 1) * (SESSION_H + 2))
        r.hl = r:CreateTexture(nil, "BACKGROUND")
        r.hl:SetAllPoints()
        r.hl:SetColorTexture(1, 0.82, 0, 0.14)
        r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        r.a = r:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        r.a:SetPoint("TOPLEFT", 4, -3)
        r.ar = r:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        r.ar:SetPoint("TOPRIGHT", -4, -3)
        r.b = r:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
        r.b:SetPoint("BOTTOMLEFT", 4, 4)
        r.br = r:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        r.br:SetPoint("BOTTOMRIGHT", -4, 4)
        r:SetScript("OnClick", function(self) if self.sess then LogWindow.Select(self.sess) end end)
        sessionRows[i] = r
    end
    left:EnableMouseWheel(true)
    left:SetScript("OnMouseWheel", function(_, d) sessionOffset = (sessionOffset or 0) - d LogWindow.RefreshSessions() end)

    -- right side
    local x0 = 12 + LIST_W + 10
    summary = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    summary:SetPoint("TOPLEFT", x0, -44)
    summary:SetPoint("TOPRIGHT", -14, -44)
    summary:SetJustifyH("LEFT")

    local cx, cy = x0 - 4, -62
    for i, cat in ipairs(Log.CATEGORIES) do
        local cb = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
        cb:SetSize(20, 20)
        local col, line = (i - 1) % 7, math.floor((i - 1) / 7)
        cb:SetPoint("TOPLEFT", cx + col * 92, cy - line * 20)
        local fs = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        fs:SetPoint("LEFT", cb, "RIGHT", 0, 1)
        fs:SetText(cat)
        cb:SetScript("OnClick", function(self)
            ns.db.logHidden = ns.db.logHidden or {}
            ns.db.logHidden[cat] = not self:GetChecked() or nil
            offset = 0
            LogWindow.Refresh()
        end)
        checks[cat] = cb
    end
    search = CreateFrame("EditBox", "SessionLedgerLogSearch", frame, "InputBoxTemplate")
    search:SetSize(150, 20)
    search:SetPoint("TOPRIGHT", -18, -82)
    search:SetAutoFocus(false)
    search:SetScript("OnTextChanged", function() offset = 0 LogWindow.Refresh() end)
    search:SetScript("OnEscapePressed", search.ClearFocus)
    local sl = search:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    sl:SetPoint("RIGHT", search, "LEFT", -6, 0)
    sl:SetText("Search")

    local listTop = -108
    local box = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    box:SetPoint("TOPLEFT", x0, listTop)
    box:SetPoint("BOTTOMRIGHT", -14, 40)
    box:SetBackdrop({ bgFile = ns.Media.tooltipBg, edgeFile = ns.Media.tooltipBorder, tile = true, tileSize = 16,
        edgeSize = 10, insets = { left = 2, right = 2, top = 2, bottom = 2 } })
    box:SetBackdropColor(0, 0, 0, 0.5)
    box:SetBackdropBorderColor(0.4, 0.4, 0.4)

    local ok, sf = pcall(CreateFrame, "ScrollFrame", "SessionLedgerLogScroll", box, "FauxScrollFrameTemplate")
    if ok and sf then
        scroll = sf
        scroll:SetPoint("TOPLEFT", 4, -4)
        scroll:SetPoint("BOTTOMRIGHT", -26, 4)
        scroll:SetScript("OnVerticalScroll", function(self, value)
            if FauxScrollFrame_OnVerticalScroll then FauxScrollFrame_OnVerticalScroll(self, value, ROW_H, LogWindow.Refresh) end
        end)
    end
    rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Frame", nil, box)
        r:SetHeight(ROW_H)
        r:SetPoint("TOPLEFT", 6, -4 - (i - 1) * ROW_H)
        r:SetPoint("TOPRIGHT", -28, -4 - (i - 1) * ROW_H)
        if i % 2 == 0 then
            local stripe = r:CreateTexture(nil, "BACKGROUND")
            stripe:SetAllPoints()
            stripe:SetColorTexture(1, 1, 1, 0.03)
        end
        r.band = r:CreateTexture(nil, "BACKGROUND")
        r.band:SetAllPoints()
        r.band:SetColorTexture(1, 0.82, 0, 0.08)
        r.tm = r:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
        r.tm:SetPoint("LEFT", 2, 0)
        r.tm:SetWidth(56)
        r.tm:SetJustifyH("LEFT")
        r.dot = r:CreateTexture(nil, "ARTWORK")
        r.dot:SetSize(8, 8)
        r.dot:SetPoint("LEFT", 60, 0)
        r.zn = r:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
        r.zn:SetPoint("RIGHT", -2, 0)
        r.zn:SetWidth(150)
        r.zn:SetJustifyH("RIGHT")
        r.vl = r:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        r.vl:SetPoint("RIGHT", r.zn, "LEFT", -8, 0)
        r.vl:SetJustifyH("RIGHT")
        r.tx = r:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        r.tx:SetPoint("LEFT", 74, 0)
        r.tx:SetPoint("RIGHT", r.vl, "LEFT", -8, 0)
        r.tx:SetJustifyH("LEFT")
        if r.tx.SetWordWrap then r.tx:SetWordWrap(false) end
        r:EnableMouse(true)
        r:SetScript("OnEnter", EventTooltip)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        rows[i] = r
    end
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(_, d)
        if scroll and scroll.GetVerticalScroll then
            local max = math.max(0, (#shown - ROWS) * ROW_H)
            scroll:SetVerticalScroll(math.max(0, math.min(max, scroll:GetVerticalScroll() - d * 3 * ROW_H)))
        else
            offset = offset - d * 3
            LogWindow.Refresh()
        end
    end)

    countText = frame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    countText:SetPoint("BOTTOMLEFT", x0, 18)
    ns.UI.Button(frame, "Export...", W - 130, -(H - 34), 116, ShowExport)

    frame:SetScript("OnShow", function()
        for cat, cb in pairs(checks) do cb:SetChecked(not (ns.db.logHidden or {})[cat]) end
        dirty = true
        LogWindow.Refresh()
    end)
end

function LogWindow.Show()
    if not frame then Build() end
    frame:Show()
    for cat, cb in pairs(checks) do cb:SetChecked(not (ns.db.logHidden or {})[cat]) end
    dirty = true
    LogWindow.Refresh()
end
function LogWindow.Hide() if frame then frame:Hide() end end
function LogWindow.IsShown() return frame ~= nil and frame:IsShown() end
function LogWindow.Toggle() if LogWindow.IsShown() then LogWindow.Hide() else LogWindow.Show() end end
function LogWindow.Rows() return rows, sessionRows end
function LogWindow.Selected() return selected end

local queued
ns:On("LOG_ADDED", function()
    if not LogWindow.IsShown() or selected ~= Log.Current() then return end
    dirty = true
    if queued then return end
    queued = true
    C_Timer.After(0.5, function() queued = false LogWindow.Refresh() end)
end)
ns:On("LOG_SESSION_STARTED", function() selected = nil dirty = true end)
