-- Panel: the slide-out drawer. It hides off the side of the screen and slides out when
-- the mouse touches that edge (or the small tab), then slides back once the mouse leaves.
-- The hover strip is checked by position, not by a mouse-enabled frame, so it never
-- blocks clicks on action bars that share the screen edge.
-- It shows one page at a time; the mouse wheel over it, or the page buttons at the bottom,
-- turn the pages. Pages and sections register themselves (Pages.lua, Sections\*.lua);
-- the panel only lays them out.
local ADDON, ns = ...

local Panel = {}
ns.Panel = Panel

local WIDTH, PAD, ROW_H, HEAD_H, GAP, TITLE_H = 260, 10, 15, 17, 8, 20
local PAGER_H = 28                 -- the page buttons and their label, with the line above
local SLIDE_TIME, CLOSE_DELAY, STRIP = 0.18, 0.4, 16
local TURN_TIME, TURN_SHIFT = 0.16, 28
local TAB_W, TAB_H = 18, 46
local BAR_SCALE = 0.72             -- reputation bars: the Reputation window's bar at this size
local BAR_W, BAR_H = 160, 29       -- the bar's own size before scaling (as ProgressionToast)
local BAR_ROW_H = 24

local anchor, panel, tab, title, pinButton, historyButton, driver
local pager, prevButton, nextButton, pagerLabel, pagerLine
local progress, target = 0, 0     -- 0 hidden, 1 out
local outsideFor = 0
local sections, sectionFrames = {}, {}
local pages, pageFrames = {}, {}
local shown = {}                   -- the pages with something on them right now, in order
local turn                         -- the page turn in progress: { from, to, dir, t }
local view                         -- the window the pages scroll in, between the title and the page bar
local viewH = 0                    -- its height
local scroll = {}                  -- [page] = how far it's scrolled down
local scrollBar                    -- the thin bar beside a page that doesn't fit
local lastScrollAt = 0             -- when the wheel last scrolled (the pause at the end of a page)
local SCROLL_STEP = 45             -- one notch of the wheel: three lines
local EDGE_REST = 0.35             -- at the end of a page, the wheel rests this long before turning
local MIN_HEIGHT, MAX_HEIGHT = 160, 1000
Panel.forced = false              -- /sledger show

---------------------------------------------------------------------------
-- Registries
---------------------------------------------------------------------------
-- Pages: def = { key, name, views = { dungeon = true, outdoor = true } }
-- A page shows every section whose `page` is its key, in section order.
function ns:RegisterPage(def)
    pages[def.key] = def
end

function Panel.PageDef(key) return pages[key] end
function Panel.AllPages() return pages end

-- def = { key, name, order, page, lines = { { key, name }, ... }, Build = function() return header, headerRight, rows end }
-- rows: { key, label, value, labelColor, valueColor, link, hint, tooltip = function(tt) end,
--         onClick = function(button) end, bar = { fill, r, g, b, text } }
-- A row with `bar` is drawn like a line of the Reputation window: name and value on the
-- left, the window's own bar on the right with its text inside.
-- Build returns nil to hide the section. `lines` lists the parts that can be switched off in
-- the options; a row whose key is switched off is left out, and headerRight is left out when
-- the "time" line is off. A section with every row switched off disappears.
function ns:RegisterSection(def)
    table.insert(sections, def)
    table.sort(sections, function(a, b) return a.order < b.order end)
end

function Panel.Sections() return sections end

---------------------------------------------------------------------------
-- Reputation bar: Blizzard's ColoredProgressBarTemplate (the Reputation window's own bar)
-- when the client has it, else the same atlases by hand, else a plain status bar.
---------------------------------------------------------------------------
local function AtlasInfo(name)
    if C_Texture and C_Texture.GetAtlasInfo then
        local ok, info = pcall(C_Texture.GetAtlasInfo, name)
        if ok and info then return info end
    end
end

local function TemplateBar(parent)
    local ok, bar = pcall(CreateFrame, "Frame", nil, parent, "ColoredProgressBarTemplate")
    if ok and bar and type(bar.SetFillPercent) == "function" and type(bar.Fill) == "table"
        and type(bar.SetText) == "function" then
        return bar
    end
    if ok and bar and bar.Hide then bar:Hide() end
end

local function HandBar(parent)
    local bar = CreateFrame("Frame", nil, parent)
    local hasAtlas = AtlasInfo("common-stat-bar-BG")
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    if hasAtlas then bg:SetAtlas("common-stat-bar-BG") else bg:SetColorTexture(0, 0, 0, 0.6) end
    local area = CreateFrame("Frame", nil, bar)
    area:SetPoint("TOPLEFT", 6, 0)
    area:SetPoint("BOTTOMRIGHT", -6, 0)
    bar.Fill = bar:CreateTexture(nil, "BORDER")
    bar.Fill:SetHeight(hasAtlas and 15 or 11)
    bar.Fill:SetPoint("LEFT", area, "LEFT")
    if hasAtlas then bar.Fill:SetAtlas("common-stat-bar-white") else bar.Fill:SetTexture(ns.Media.statusBar) end
    bar.areaWidth = BAR_W - 12
    function bar:SetFillPercent(p)
        p = math.min(1, math.max(0, p))
        self.Fill:SetShown(p > 0)
        self.Fill:SetWidth(math.max(0.01, p * self.areaWidth))
        if not hasAtlas then self.Fill:SetTexCoord(0, p, 0, 1) end
    end
    function bar:SetText() end
    return bar
end

local function RepBar(row)
    local bar = TemplateBar(row) or HandBar(row)
    bar:SetSize(BAR_W, BAR_H)
    bar:SetScale(BAR_SCALE)
    bar:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    bar:SetText("") -- the text is drawn at full size over it (below), so it stays readable
    row.barText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.barText:SetPoint("CENTER", bar, "CENTER", 0, 0)
    return bar
end

---------------------------------------------------------------------------
-- Building blocks
---------------------------------------------------------------------------
local function RowFrame(parent)
    local r = CreateFrame("Frame", nil, parent)
    r:SetHeight(ROW_H)
    r.label = r:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    r.label:SetJustifyH("LEFT")
    r.value = r:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    r.value:SetJustifyH("RIGHT")
    if r.label.SetWordWrap then r.label:SetWordWrap(false) end
    r:SetScript("OnEnter", function(self)
        if not (self.spec and (self.spec.link or self.spec.tooltip)) then return end
        GameTooltip:SetOwner(self, Panel.side == "RIGHT" and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
        if self.spec.link then GameTooltip:SetHyperlink(self.spec.link) else self.spec.tooltip(GameTooltip) end
        if self.spec.hint then GameTooltip:AddLine(self.spec.hint, 0.5, 0.8, 1, true) end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnMouseUp", function(self, button)
        if self.spec and self.spec.onClick then self.spec.onClick(button) Panel.Refresh() end
    end)
    return r
end

-- Lays a row out as a plain line ("label ... value") or a bar line ("label value [bar]").
local function ShapeRow(r, spec)
    r.label:ClearAllPoints()
    r.value:ClearAllPoints()
    r.label:SetPoint("LEFT", 0, 0)
    if spec.bar then
        r.bar = r.bar or RepBar(r)
        r.bar:Show()
        r.barText:Show()
        r.value:SetPoint("RIGHT", r, "RIGHT", -(BAR_W * BAR_SCALE) - 6, 0)
        local b = spec.bar
        r.bar.Fill:SetVertexColor(b.r or 0, b.g or 0.6, b.b or 0.1)
        r.bar:SetFillPercent(b.fill or 0)
        r.barText:SetText(b.text or "")
        r:SetHeight(BAR_ROW_H)
    else
        if r.bar then r.bar:Hide() r.barText:Hide() end
        r.value:SetPoint("RIGHT", 0, 0)
        r:SetHeight(ROW_H)
    end
    r.label:SetPoint("RIGHT", r.value, "LEFT", -6, 0)
end

local function RowHeight(spec) return spec.bar and BAR_ROW_H or ROW_H end

local function SectionFrame(def)
    local parent = pageFrames[def.page] or panel
    local s = CreateFrame("Frame", nil, parent)
    s.header = s:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    s.header:SetPoint("TOPLEFT", 0, 0)
    s.headerRight = s:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    s.headerRight:SetPoint("TOPRIGHT", 0, -1)
    s.line = s:CreateTexture(nil, "ARTWORK")
    s.line:SetColorTexture(1, 0.82, 0, 0.25)
    s.line:SetHeight(1)
    s.rows = {}
    sectionFrames[def.key] = s
    return s
end

local function Fill(s, header, headerRight, rows)
    local headH = ns.db.showHeaders and HEAD_H or 4
    s.header:SetShown(ns.db.showHeaders)
    s.headerRight:SetShown(ns.db.showHeaders)
    s.line:ClearAllPoints()
    s.line:SetPoint("TOPLEFT", 0, -headH + 3)
    s.line:SetPoint("TOPRIGHT", 0, -headH + 3)
    s.header:SetText(header or "")
    s.headerRight:SetText(headerRight or "")
    local y = headH
    for i, spec in ipairs(rows) do
        local r = s.rows[i] or RowFrame(s)
        s.rows[i] = r
        r.spec = spec
        ShapeRow(r, spec)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -y)
        r:SetPoint("TOPRIGHT", 0, -y)
        r.label:SetText(spec.label or "")
        r.value:SetText(spec.value or "")
        local lc, vc = spec.labelColor or { 0.8, 0.8, 0.8 }, spec.valueColor or { 1, 1, 1 }
        r.label:SetTextColor(lc[1], lc[2], lc[3])
        r.value:SetTextColor(vc[1], vc[2], vc[3])
        r:EnableMouse(spec.link ~= nil or spec.tooltip ~= nil or spec.onClick ~= nil)
        r:Show()
        y = y + RowHeight(spec) + (spec.bar and 2 or 0)
    end
    for i = #rows + 1, #s.rows do s.rows[i]:Hide() end
    s:SetHeight(y)
    return y
end

---------------------------------------------------------------------------
-- Views and pages
---------------------------------------------------------------------------
-- The rows the player hasn't switched off.
local function Visible(def, rows)
    local out = {}
    for _, spec in ipairs(rows) do
        if not spec.key or ns:RowShown(def.key, spec.key) then out[#out + 1] = spec end
    end
    return out
end

-- The view right now: "dungeon" in a dungeon or raid, else "outdoor".
function Panel.View() return ns.Runs.InDungeon() and "dungeon" or "outdoor" end

-- Kept from before pages: the views whose pages are shown, in order.
function Panel.Views()
    if ns.Runs.InDungeon() then
        return ns.db.dungeonBoth and { "dungeon", "outdoor" } or { "dungeon" }
    end
    return { "outdoor" }
end

-- Is a page offered in a view at all (before the player's choices)?
local function Offered(def, view)
    if not def then return false end
    if view == "dungeon" and def.key == "outdoor" then return ns.db.dungeonBoth end
    return (def.views or {})[view] and true or false
end

function Panel.PageShownSetting(view, key)
    if view == "dungeon" and key == "outdoor" then return ns.db.dungeonBoth end
    return not ns.db.pageHidden[view .. "." .. key]
end

function Panel.SetPageShown(view, key, on)
    if view == "dungeon" and key == "outdoor" then ns:Set("dungeonBoth", on) return end
    if on then ns.db.pageHidden[view .. "." .. key] = nil else ns.db.pageHidden[view .. "." .. key] = true end
    ns:Fire("SETTINGS_CHANGED", "pages")
end

-- A view's page order: the saved list, without unknown or repeated pages, with any page
-- it's missing added at the end (so a new page in a later version still turns up).
local function Belongs(key, view)
    local def = pages[key]
    if not def then return false end
    if view == "dungeon" and key == "outdoor" then return true end
    return (def.views or {})[view] and true or false
end

function Panel.PageOrder(view)
    local out, seen = {}, {}
    local function Add(key)
        if not seen[key] and Belongs(key, view) then out[#out + 1] = key seen[key] = true end
    end
    for _, key in ipairs(ns.db.pageOrder[view] or {}) do Add(key) end
    -- missing pages: where the defaults have them, then any others by name
    for _, key in ipairs(ns.DEFAULTS.pageOrder[view] or {}) do Add(key) end
    local rest = {}
    for key in pairs(pages) do if not seen[key] and Belongs(key, view) then rest[#rest + 1] = key end end
    table.sort(rest)
    for _, key in ipairs(rest) do Add(key) end
    ns.db.pageOrder[view] = out
    return out
end

function Panel.MovePage(view, key, dir)
    local order = Panel.PageOrder(view)
    for i, k in ipairs(order) do
        if k == key then
            local j = i + dir
            if j >= 1 and j <= #order then order[i], order[j] = order[j], order[i] end
            break
        end
    end
    ns:Fire("SETTINGS_CHANGED", "pages")
end

-- The pages that could be shown in this view, in the player's order.
function Panel.Candidates(view)
    view = view or Panel.View()
    local out = {}
    for _, key in ipairs(Panel.PageOrder(view)) do
        if Offered(pages[key], view) and Panel.PageShownSetting(view, key) then out[#out + 1] = key end
    end
    return out
end

-- The pages shown right now (candidates with something on them), as of the last refresh.
function Panel.Pages() return shown end

function Panel.CurrentPage()
    local view = Panel.View()
    local key = ns.db.page[view]
    for _, k in ipairs(shown) do if k == key then return key end end
    return shown[1]
end

local function PageIndex(key)
    for i, k in ipairs(shown) do if k == key then return i end end
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------
-- Builds every section on a page into its frame; returns the page's height (0 if empty).
local function LayoutPage(key)
    local frame = pageFrames[key]
    local y = 0
    for _, def in ipairs(sections) do
        if def.page == key then
            local s = sectionFrames[def.key] or SectionFrame(def)
            local header, headerRight, rows
            if ns:SectionShown(def.key) then header, headerRight, rows = def.Build() end
            if rows then
                rows = Visible(def, rows)
                if not ns:RowShown(def.key, "time") then headerRight = nil end
                if #rows == 0 then rows = nil end
            end
            if rows then
                if y > 0 then y = y + GAP end
                s:ClearAllPoints()
                s:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
                s:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -y)
                y = y + Fill(s, header, headerRight, rows)
                s:Show()
            else
                s:Hide()
            end
        end
    end
    frame:SetHeight(math.max(1, y))
    return y
end

local function PageFrame(key)
    local f = pageFrames[key]
    if not f then
        f = CreateFrame("Frame", nil, view)
        f:SetHeight(1)
        f:Hide()
        pageFrames[key] = f
    end
    return f
end

local contentTop = 0
local pageHeights = {}

-- Puts a page where it belongs, shifted by x and faded to alpha (the turn animation).
-- How far a page can scroll: its height past the window (0 when it fits).
local function MaxScroll(key)
    return math.max(0, (pageHeights[key] or 0) - viewH)
end
function Panel.MaxScroll(key) return MaxScroll(key or Panel.CurrentPage()) end
function Panel.Scroll(key) return scroll[key or Panel.CurrentPage()] or 0 end

local function ClampScroll(key)
    scroll[key] = math.max(0, math.min(MaxScroll(key), scroll[key] or 0))
    return scroll[key]
end

local UpdateScrollBar, BuildScrollBar

local function PlacePage(key, x, alpha)
    local f = pageFrames[key]
    if not f then return end
    local y = ClampScroll(key)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", view, "TOPLEFT", PAD + 2 + x, y)
    f:SetPoint("TOPRIGHT", view, "TOPRIGHT", -PAD - 2 + x - (MaxScroll(key) > 0 and 6 or 0), y)
    f:SetAlpha(alpha)
    f:Show()
end

local function ShowPages()
    local current = Panel.CurrentPage()
    for key, f in pairs(pageFrames) do
        local busy = turn and (key == turn.from or key == turn.to)
        if key ~= current and not busy then f:Hide() end
    end
    if turn then
        local k = math.min(1, turn.t / TURN_TIME)
        local e = 1 - (1 - k) * (1 - k) * (1 - k)
        if turn.from and turn.from ~= turn.to then PlacePage(turn.from, -e * TURN_SHIFT * turn.dir, 1 - e) end
        PlacePage(turn.to, (1 - e) * TURN_SHIFT * turn.dir, e)
    elseif current then
        PlacePage(current, 0, 1)
    end
    if UpdateScrollBar then UpdateScrollBar() end
end

local function UpdatePager()
    local n, i = #shown, PageIndex(Panel.CurrentPage()) or 1
    pager:SetShown(n > 1)
    if n <= 1 then return end
    local def = pages[shown[i]]
    pagerLabel:SetText((def and def.name or "") .. "  |cffffffff" .. i .. " / " .. n .. "|r")
    local loop = ns.db.loopPages
    if loop or i > 1 then prevButton:Enable() else prevButton:Disable() end
    if loop or i < n then nextButton:Enable() else nextButton:Disable() end
end

function Panel.Refresh()
    if not panel then return end
    local titleH = ns.db.showTitle and TITLE_H or 0
    title:SetShown(ns.db.showTitle)
    pinButton:SetShown(ns.db.showTitle)
    historyButton:SetShown(ns.db.showTitle)
    title:SetText(ns.Runs.InDungeon() and "SessionLedger" or "SessionLedger  |cff999999Outdoors|r")
    contentTop = -PAD - titleH - (ns.db.showTitle and 6 or 0)

    -- every candidate page is built, so the panel can take the tallest one's height
    -- and never jump while you turn
    local candidates = Panel.Candidates()
    local offered = {}
    for _, key in ipairs(candidates) do offered[key] = true end
    shown = {}
    local tallest = 0
    for _, key in ipairs(candidates) do
        PageFrame(key)
        local h = LayoutPage(key)
        pageHeights[key] = h
        if h > 0 then
            shown[#shown + 1] = key
            tallest = math.max(tallest, h)
        end
    end
    for key, f in pairs(pageFrames) do
        if not offered[key] then f:Hide() end
    end
    -- sections on pages that aren't offered here stay hidden
    for _, def in ipairs(sections) do
        if not offered[def.page] and sectionFrames[def.key] then sectionFrames[def.key]:Hide() end
    end
    if turn and not (PageIndex(turn.to)) then turn = nil end

    UpdatePager()
    ShowPages()
    local pagerH = #shown > 1 and PAGER_H or 0
    local height = math.max(-contentTop + tallest + PAD + pagerH, PAD * 2 + 10)
    -- never taller than the space it's given; in Edit Mode it shows that whole space
    local maxH = Panel.MaxHeight()
    if ns.Mover and ns.Mover.active then height = maxH else height = math.min(height, maxH) end
    anchor:SetHeight(height)
    panel:SetHeight(height)
    viewH = math.max(0, height + contentTop - PAD - pagerH)
    view:ClearAllPoints()
    view:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, contentTop)
    view:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, contentTop)
    view:SetHeight(math.max(1, viewH))
    ShowPages()
    if ns.Mover and ns.Mover.active then ns.Mover:Resize() end
end

local refreshQueued
local function QueueRefresh()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.1, function() refreshQueued = false Panel.Refresh() end)
end

---------------------------------------------------------------------------
-- Turning pages
---------------------------------------------------------------------------
function Panel.MaxHeight()
    return math.max(MIN_HEIGHT, math.min(MAX_HEIGHT, ns.db.maxHeight or 420))
end
Panel.MIN_HEIGHT, Panel.MAX_HEIGHT = MIN_HEIGHT, MAX_HEIGHT

-- Shows a page (by key), sliding it in from the side it comes from. atEnd: open it scrolled
-- to the bottom (turning back with the wheel, like a book).
function Panel.ShowPage(key, dir, atEnd)
    local from = Panel.CurrentPage()
    if not PageIndex(key) or key == from then return end
    scroll[key] = atEnd and MaxScroll(key) or 0
    ns.db.page[Panel.View()] = key
    turn = { from = from, to = key, dir = dir or 1, t = 0 }
    UpdatePager()
    ShowPages()
end

-- dir 1: next page, -1: previous. Past the end it goes round when looping is on.
function Panel.Turn(dir, atEnd)
    local n = #shown
    if n < 2 then return end
    local i = PageIndex(Panel.CurrentPage()) or 1
    local j = i + dir
    if j < 1 or j > n then
        if not ns.db.loopPages then return end
        j = (j - 1) % n + 1
    end
    Panel.ShowPage(shown[j], dir, atEnd)
end

-- Scrolls the current page by pixels; false if it was already at that end.
function Panel.ScrollBy(delta)
    local key = Panel.CurrentPage()
    if not key then return false end
    local before = scroll[key] or 0
    scroll[key] = before + delta
    if ClampScroll(key) == before then return false end
    ShowPages()
    return true
end

function Panel.ScrollTo(key, y)
    scroll[key] = y
    ClampScroll(key)
    ShowPages()
end

-- The mouse wheel, like reading a book: it scrolls a page that doesn't fit, and at the end
-- (after a short rest, so a fast spin stops there) it turns to the next page. A page that
-- fits turns at once. Shift + wheel always turns.
function Panel.OnWheel(delta)
    local dir = delta < 0 and 1 or -1
    if IsShiftKeyDown and IsShiftKeyDown() then Panel.Turn(dir) return end
    local now = GetTime()
    if turn then return end -- one turn at a time
    if Panel.ScrollBy(dir * SCROLL_STEP) then lastScrollAt = now return end
    if MaxScroll(Panel.CurrentPage() or "") > 0 and now - lastScrollAt < EDGE_REST then
        lastScrollAt = now -- still spinning: stay at the end
        return
    end
    Panel.Turn(dir, dir < 0)
end

local function StepTurn(elapsed)
    if not turn then return end
    turn.t = turn.t + elapsed
    if turn.t >= TURN_TIME then
        if turn.from and turn.from ~= turn.to and pageFrames[turn.from] then pageFrames[turn.from]:Hide() end
        turn = nil
    end
    ShowPages()
end

function Panel.Turning() return turn ~= nil end

---------------------------------------------------------------------------
-- Edge, tab and position
---------------------------------------------------------------------------
-- The edge the drawer hides behind and slides out from: LEFT, RIGHT, TOP or BOTTOM.
-- "auto" picks whichever screen edge the panel is nearest.
local EDGES = { LEFT = true, RIGHT = true, TOP = true, BOTTOM = true }

local function Rect(f)
    local l, b, w, h = f:GetRect()
    if not l then return end
    local k = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return l * k, (l + w) * k, b * k, (b + h) * k
end

local function NearestEdge()
    local l, r, b, t = Rect(anchor)
    if not l then
        -- position not known yet at load: go by the saved spot
        if ns.db.lastEdge and EDGES[ns.db.lastEdge] then return ns.db.lastEdge end
        local point = ns:GetPoint()[1] or ""
        return point:find("RIGHT") and "RIGHT" or "LEFT"
    end
    local W, H = UIParent:GetWidth(), UIParent:GetHeight()
    local best, dist = "RIGHT", W - r
    for edge, d in pairs({ LEFT = l, TOP = H - t, BOTTOM = b }) do
        if d < dist then best, dist = edge, d end
    end
    ns.db.lastEdge = best
    return best
end

function Panel.Vertical() return Panel.edge == "TOP" or Panel.edge == "BOTTOM" end

-- Where along its edge the tab sits: "start" (top or left), "middle" or "end".
local function PlaceTab()
    local e, pos = Panel.edge, ns.db.tabPosition
    tab:ClearAllPoints()
    if Panel.Vertical() then
        tab:SetSize(TAB_H, TAB_W)
        local along = pos == "start" and "LEFT" or (pos == "end" and "RIGHT" or "")
        local point = e .. along
        local x = pos == "start" and PAD or (pos == "end" and -PAD or 0)
        tab:SetPoint(point, anchor, point, x, 0)
    else
        tab:SetSize(TAB_W, TAB_H)
        local along = pos == "start" and "TOP" or (pos == "end" and "BOTTOM" or "")
        local point = along .. e
        local y = pos == "start" and -PAD or (pos == "end" and PAD or 0)
        tab:SetPoint(point, anchor, point, 0, y)
    end
end

function Panel.UpdateSide()
    local edge = ns.db.edge
    Panel.edge = EDGES[edge] and edge or NearestEdge()
    Panel.side = Panel.edge -- older name, kept for the mover
    PlaceTab()
end

function Panel.ApplyPosition()
    local p = ns:GetPoint()
    local s = ns.db.scale
    anchor:SetScale(s)
    anchor:ClearAllPoints()
    anchor:SetPoint(p[1], UIParent, p[2], p[3] / s, p[4] / s)
    tab:SetScale(s)
    Panel.UpdateSide()
end

-- The anchor's spot in UIParent units, glued to the corner nearest its edge so it
-- stays put when the screen size changes. Attached to the bottom it grows upward.
function Panel.ReadPosition()
    local l, r, b, t = Rect(anchor)
    local W, H = UIParent:GetWidth(), UIParent:GetHeight()
    local right = (l + r) / 2 > W / 2
    local bottom = Panel.edge == "BOTTOM"
    if Panel.edge == "TOP" or Panel.edge == "BOTTOM" then
        -- horizontal edges: glue to the left or right half
    elseif Panel.edge == "RIGHT" then right = true
    elseif Panel.edge == "LEFT" then right = false end
    local v = bottom and "BOTTOM" or "TOP"
    local h = right and "RIGHT" or "LEFT"
    local x = right and (r - W) or l
    local y = bottom and b or (t - H)
    return { v .. h, v .. h, x, y }
end

-- Moves the panel flush against an edge, keeping it where it was along that edge.
function Panel.DockTo(edge)
    if not EDGES[edge] then return end
    Panel.edge = edge
    local p = Panel.ReadPosition()
    if edge == "TOP" or edge == "BOTTOM" then p[4] = 0 else p[3] = 0 end
    ns:SavePoint(p)
end

---------------------------------------------------------------------------
-- Showing and sliding
---------------------------------------------------------------------------
Panel.held = false   -- opened with the tab, a keybinding or /sledger toggle (this session)
local previewFor = 0 -- Edit Mode's "Preview the slide": closed for this long, then open again

function Panel.ShouldShow()
    if Panel.forced or Panel.held or (ns.Mover and ns.Mover.active) then return true end
    if ns.Runs.InDungeon() then return true end
    return ns.db.outdoorView
end

local function Cursor()
    local x, y = GetCursorPosition()
    local s = UIParent:GetEffectiveScale()
    return x / s, y / s
end

-- The strip along the outer edge that slides the panel out, in UIParent units.
function Panel.StripRect()
    local l, r, b, t = Rect(anchor)
    if not l then return end
    local e = Panel.edge
    if e == "RIGHT" then return r - STRIP, r + 2, b, t end
    if e == "LEFT" then return l - 2, l + STRIP, b, t end
    if e == "TOP" then return l, r, t - STRIP, t + 2 end
    return l, r, b - 2, b + STRIP
end

-- Is the mouse on the strip, the tab, or the open drawer?
local function MouseWants()
    if not ns.db.hoverOpen then
        -- only keep it out while the mouse is on it; opening is up to the tab
        if progress > 0.5 then
            local x, y = Cursor()
            local l, r, b, t = Rect(anchor)
            return l ~= nil and x >= l and x <= r and y >= b and y <= t
        end
        return false
    end
    local x, y = Cursor()
    local sl, sr, sb, st = Panel.StripRect()
    if not sl then return false end
    if x >= sl and x <= sr and y >= sb and y <= st then return true end
    if progress > 0.5 then
        local l, r, b, t = Rect(anchor)
        if x >= l and x <= r and y >= b and y <= t then return true end
    end
    return tab:IsShown() and tab:IsMouseOver() or false
end

function Panel.Open() target = 1 outsideFor = 0 end
function Panel.Close() target = 0 end
function Panel.IsOpen() return progress > 0 end

-- Tab, keybinding and /sledger toggle: open it and keep it open, or put it away.
function Panel.Toggle()
    if Panel.held or ns.db.pinned or (progress > 0.5 and target == 1) then
        Panel.held = false
        if ns.db.pinned then ns:Set("pinned", false) end
        target, outsideFor = 0, 0
    else
        Panel.held = true
        target = 1
    end
end

-- Edit Mode: slide it shut and back out, so you can see the movement.
function Panel.PreviewSlide()
    previewFor = SLIDE_TIME + 0.7
end

local function KeepOpen()
    return ns.db.pinned or Panel.forced or Panel.held or (ns.Mover and ns.Mover.active)
end

local function Place()
    local eased = 1 - (1 - progress) * (1 - progress)
    local off = 1 - eased
    local e = Panel.edge
    local x = (e == "RIGHT" and off * WIDTH) or (e == "LEFT" and -off * WIDTH) or 0
    local height = anchor:GetHeight()
    local y = (e == "TOP" and off * height) or (e == "BOTTOM" and -off * height) or 0
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, y)
    panel:SetAlpha(eased)
    panel:SetShown(progress > 0)
    local editing = ns.Mover and ns.Mover.active
    tab:SetShown(ns.db.showTab and Panel.ShouldShow() and (progress == 0 or editing))
end
Panel.Place = function() if panel then Place() end end

local wasOpen = false
local tickAt = 0
local function OnUpdate(_, elapsed)
    if not Panel.ShouldShow() then
        target, progress = 0, 0
        Place()
        return
    end

    if previewFor > 0 then
        previewFor = previewFor - elapsed
        target = previewFor > 0 and 0 or 1
    elseif KeepOpen() then
        target, outsideFor = 1, 0
    elseif MouseWants() then
        target, outsideFor = 1, 0
    elseif target == 1 then
        outsideFor = outsideFor + elapsed
        if outsideFor >= CLOSE_DELAY then target, outsideFor = 0, 0 end
    end

    if progress ~= target then
        local step = elapsed / SLIDE_TIME
        progress = target > progress and math.min(1, progress + step) or math.max(0, progress - step)
        Place()
    end

    local open = progress > 0
    if open and not wasOpen then
        -- "open on the page you left" off: every time it slides out, start at the first page
        if not ns.db.openLast then ns.db.page[Panel.View()] = nil turn = nil end
        Panel.Refresh()
    end
    wasOpen = open
    StepTurn(elapsed)
    -- timers on the panel tick once a second while it's out
    if open then
        tickAt = tickAt + elapsed
        if tickAt >= 1 then tickAt = 0 Panel.Refresh() end
    end
end

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------
-- The spellbook's page buttons.
local function PageButton(parent, which)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(24, 24)
    local base = "Interface\\Buttons\\UI-SpellbookIcon-" .. which .. "Page-"
    b:SetNormalTexture(base .. "Up")
    b:SetPushedTexture(base .. "Down")
    b:SetDisabledTexture(base .. "Disabled")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    return b
end

local function BuildPager()
    pager = CreateFrame("Frame", nil, panel)
    pager:SetHeight(PAGER_H)
    pager:SetPoint("BOTTOMLEFT", PAD, PAD - 4)
    pager:SetPoint("BOTTOMRIGHT", -PAD, PAD - 4)
    pagerLine = pager:CreateTexture(nil, "ARTWORK")
    pagerLine:SetColorTexture(1, 0.82, 0, 0.18)
    pagerLine:SetHeight(1)
    pagerLine:SetPoint("TOPLEFT", 2, -1)
    pagerLine:SetPoint("TOPRIGHT", -2, -1)
    prevButton = PageButton(pager, "Prev")
    prevButton:SetPoint("BOTTOMLEFT", 0, 0)
    prevButton:SetScript("OnClick", function() Panel.Turn(-1) end)
    nextButton = PageButton(pager, "Next")
    nextButton:SetPoint("BOTTOMRIGHT", 0, 0)
    nextButton:SetScript("OnClick", function() Panel.Turn(1) end)
    pagerLabel = pager:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    pagerLabel:SetPoint("LEFT", prevButton, "RIGHT", 4, 0)
    pagerLabel:SetPoint("RIGHT", nextButton, "LEFT", -4, 0)
    pager:Hide()
    Panel.pager = pager
end

-- The scroll bar: a thin track and thumb on the right, only when the page doesn't fit.
-- Drawn with the client's minimal scroll bar art when it has it. Drag the thumb to scroll.
local function SetArt(tex, atlases, r, g, b, a)
    for _, name in ipairs(atlases) do
        if C_Texture and C_Texture.GetAtlasInfo then
            local ok, info = pcall(C_Texture.GetAtlasInfo, name)
            if ok and info and tex.SetAtlas then tex:SetAtlas(name) return end
        end
    end
    tex:SetColorTexture(r, g, b, a)
end

function BuildScrollBar()
    scrollBar = CreateFrame("Frame", nil, panel)
    scrollBar:SetWidth(6)
    scrollBar.track = scrollBar:CreateTexture(nil, "BACKGROUND")
    scrollBar.track:SetAllPoints()
    SetArt(scrollBar.track, { "minimal-scrollbar-track-middle" }, 1, 1, 1, 0.08)
    scrollBar.thumb = CreateFrame("Button", nil, scrollBar)
    scrollBar.thumb:SetWidth(6)
    scrollBar.thumb.tex = scrollBar.thumb:CreateTexture(nil, "ARTWORK")
    scrollBar.thumb.tex:SetAllPoints()
    SetArt(scrollBar.thumb.tex, { "minimal-scrollbar-thumb-middle", "minimal-scrollbar-small-thumb-middle" }, 1, 0.82, 0, 0.55)
    scrollBar.thumb:EnableMouse(true)
    scrollBar.thumb:SetScript("OnMouseDown", function(self)
        local key = Panel.CurrentPage()
        local _, y = GetCursorPosition()
        self.drag = { key = key, y = y / self:GetEffectiveScale(), from = scroll[key] or 0 }
        self:SetScript("OnUpdate", function(me)
            local _, cy = GetCursorPosition()
            cy = cy / me:GetEffectiveScale()
            local track = scrollBar:GetHeight()
            local thumbH = me:GetHeight()
            local room = math.max(1, track - thumbH)
            local moved = me.drag.y - cy
            Panel.ScrollTo(me.drag.key, me.drag.from + moved / room * MaxScroll(me.drag.key))
        end)
    end)
    scrollBar.thumb:SetScript("OnMouseUp", function(self) self.drag = nil self:SetScript("OnUpdate", nil) end)
    scrollBar.thumb:SetScript("OnHide", function(self) self.drag = nil self:SetScript("OnUpdate", nil) end)
    scrollBar:Hide()
    Panel.scrollBar = scrollBar
end

UpdateScrollBar = function()
    if not scrollBar then return end
    local key = Panel.CurrentPage()
    local max = key and MaxScroll(key) or 0
    if max <= 0 or turn or viewH <= 0 then scrollBar:Hide() return end
    scrollBar:ClearAllPoints()
    scrollBar:SetPoint("TOPRIGHT", view, "TOPRIGHT", -PAD + 4, -2)
    scrollBar:SetHeight(math.max(1, viewH - 4))
    local track = viewH - 4
    local thumbH = math.max(18, track * viewH / (pageHeights[key] or viewH))
    local y = (scroll[key] or 0) / max * (track - thumbH)
    scrollBar.thumb:SetHeight(thumbH)
    scrollBar.thumb:ClearAllPoints()
    scrollBar.thumb:SetPoint("TOP", scrollBar, "TOP", 0, -y)
    scrollBar:Show()
end

local function Build()
    anchor = CreateFrame("Frame", "SessionLedgerAnchor", UIParent)
    anchor:SetSize(WIDTH, 200)
    anchor:SetMovable(true)
    anchor:SetClampedToScreen(true)
    anchor:SetFrameStrata("MEDIUM")
    if anchor.SetClipsChildren then anchor:SetClipsChildren(true) end
    Panel.anchor = anchor

    panel = CreateFrame("Frame", "SessionLedgerPanel", anchor, "BackdropTemplate")
    panel:SetSize(WIDTH, 200)
    panel:SetBackdrop({
        bgFile = ns.Media.dialogBgDark, edgeFile = ns.Media.tooltipBorder,
        tile = true, tileSize = 32, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    panel:SetBackdropColor(1, 1, 1, 0.92)
    panel:SetBackdropBorderColor(0.6, 0.6, 0.6)
    panel:EnableMouse(true) -- tooltips on rows; it only takes the mouse while it's out
    -- the wheel turns pages; the panel only takes it while it's out, so it never takes camera zoom
    if panel.EnableMouseWheel then panel:EnableMouseWheel(true) end
    panel:SetScript("OnMouseWheel", function(_, delta) Panel.OnWheel(delta) end)
    if panel.SetClipsChildren then panel:SetClipsChildren(true) end -- pages slide inside it
    panel:Hide()
    Panel.frame = panel

    -- the pages scroll in this window; what's past its top or bottom isn't drawn
    view = CreateFrame("Frame", nil, panel)
    view:SetHeight(1)
    if view.SetClipsChildren then view:SetClipsChildren(true) end
    Panel.view = view
    BuildScrollBar()

    title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", PAD + 2, -PAD + 1)
    title:SetText("SessionLedger")

    pinButton = CreateFrame("Button", nil, panel)
    pinButton:SetSize(18, 18)
    pinButton:SetPoint("TOPRIGHT", -PAD + 2, -PAD + 3)
    pinButton:SetScript("OnClick", function() ns:Set("pinned", not ns.db.pinned) end)
    pinButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(ns.db.pinned and "Let it slide away" or "Keep it open")
        GameTooltip:Show()
    end)
    pinButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    historyButton = CreateFrame("Button", nil, panel)
    historyButton:SetSize(16, 16)
    historyButton:SetPoint("RIGHT", pinButton, "LEFT", -4, 0)
    historyButton:SetNormalTexture("Interface\\Icons\\INV_Misc_Book_09")
    local bookTexture = historyButton:GetNormalTexture()
    if bookTexture then bookTexture:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    historyButton:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    historyButton:SetScript("OnClick", function() ns.History:Toggle() end)
    historyButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("History")
        GameTooltip:AddLine("Past dungeon runs and outdoor sessions.", 1, 1, 1)
        GameTooltip:Show()
    end)
    historyButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    BuildPager()

    tab = CreateFrame("Button", "SessionLedgerTab", UIParent, "BackdropTemplate")
    tab:SetSize(TAB_W, TAB_H)
    tab:SetFrameStrata("HIGH") -- above the panel, so Edit Mode can show where it sits
    tab:SetBackdrop({
        bgFile = ns.Media.dialogBgDark, edgeFile = ns.Media.tooltipBorder,
        tile = true, tileSize = 16, edgeSize = 10, insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    tab:SetBackdropBorderColor(0.6, 0.6, 0.6)
    tab.icon = tab:CreateTexture(nil, "ARTWORK")
    tab.icon:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
    tab.icon:SetSize(12, 12)
    tab.icon:SetPoint("CENTER")
    tab.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    tab:SetScript("OnClick", function() Panel.Toggle() end)
    tab:SetScript("OnEnter", function(self)
        if ns.db.hoverOpen then return end
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        GameTooltip:SetText("SessionLedger")
        GameTooltip:AddLine("Click to open or close.", 1, 1, 1)
        GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", function() GameTooltip:Hide() end)
    tab:Hide()
    Panel.tab = tab

    driver = CreateFrame("Frame")
    driver:SetScript("OnUpdate", OnUpdate)

    Panel.ApplyPosition()
    Panel.UpdatePin()
    Panel.Refresh()
    Place()
end

function Panel.UpdatePin()
    if not pinButton then return end
    local tex = ns.db.pinned and "Interface\\Buttons\\LockButton-Locked-Up" or "Interface\\Buttons\\LockButton-Unlocked-Up"
    pinButton:SetNormalTexture(tex)
    pinButton:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
end

-- for tests and the Edit Mode box
function Panel.Progress() return progress end
function Panel.Step(elapsed) OnUpdate(nil, elapsed) end
function Panel.Wheel(delta) local f = panel:GetScript("OnMouseWheel") f(panel, delta) end
function Panel.PageHeight(key) return pageHeights[key] end
function Panel.PagerButtons() return prevButton, nextButton, pagerLabel end

ns:On("INIT", Build)
ns:On("DATA_CHANGED", function() if Panel.IsOpen() then QueueRefresh() end end)
ns:On("INSTANCE_ENTERED", function() turn = nil QueueRefresh() end)
ns:On("INSTANCE_LEFT", function() turn = nil QueueRefresh() end)
ns:On("SETTINGS_CHANGED", function(key)
    if not anchor then return end
    if key == "scale" or key == "point" or key == "all" or key == "edge" or key == "tabPosition" then Panel.ApplyPosition() end
    if key == "pinned" or key == "all" then Panel.UpdatePin() end
    if key == "showTab" or key == "all" or key == "edge" then Place() end
    QueueRefresh()
end)
