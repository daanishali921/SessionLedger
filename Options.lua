-- Options: the settings panel (Esc > Options > AddOns > SessionLedger) and slash commands.
local ADDON, ns = ...

local panel
local refresh = {}

local QUALITIES = {
    { value = 1, text = "|cffffffffCommon|r and better" },
    { value = 2, text = "|cff1eff00Uncommon|r and better" },
    { value = 3, text = "|cff0070ddRare|r and better" },
    { value = 4, text = "|cffa335eeEpic|r and better" },
}

local function Refresh() ns.UI.Refresh(refresh) end

local function Build()
    panel = CreateFrame("Frame", "SessionLedgerOptions")
    panel.name = "SessionLedger"
    local UI, x = ns.UI, 16

    local t = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    t:SetPoint("TOPLEFT", x, -16)
    t:SetText("SessionLedger")
    UI.Note(panel, "Move it in Edit Mode, or with /sledger unlock. Touch the screen edge to slide it out.", x, -38)

    -- Panel
    UI.Header(panel, "Panel", x, -64)
    UI.Check(refresh, panel, "Outside dungeons: show outdoor stats", x - 4, -82,
        function() return ns.db.outdoorView end, function(v) ns:Set("outdoorView", v) end)
    UI.Check(refresh, panel, "In dungeons: add the Outdoors page", x - 4, -106,
        function() return ns.db.dungeonBoth end, function(v) ns:Set("dungeonBoth", v) end)
    UI.Check(refresh, panel, "Keep it open (don't slide away)", x - 4, -130,
        function() return ns.db.pinned end, function(v) ns:Set("pinned", v) end)
    UI.Check(refresh, panel, "Show a movable box in Edit Mode", x - 4, -154,
        function() return ns.db.editMode end, function(v) ns:Set("editMode", v) end)
    UI.Check(refresh, panel, "Remember a position for each Edit Mode layout", x - 4, -178,
        function() return ns.db.perLayout end, function(v) ns:Set("perLayout", v) ns.Panel.ApplyPosition() end)
    UI.Slider(refresh, panel, "Size", x, -206, 0.6, 1.6, 0.05, "%.2f",
        function() return ns.db.scale end, function(v) ns:Set("scale", v) end, 220)

    -- Prices
    UI.Header(panel, "Auction value (TSM)", x, -256)
    UI.Check(refresh, panel, "Use TSM prices", x - 4, -274,
        function() return ns.db.useTSM end, function(v) ns:Set("useTSM", v) end)
    local tsmNote = UI.Note(panel, "", x + 180, -280)
    table.insert(refresh, function()
        tsmNote:SetText(type(TSM_API) == "table" and "|cff20ff20TSM found|r" or "|cffff6060TSM not loaded|r")
    end)
    local pl = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    pl:SetPoint("TOPLEFT", x, -306)
    pl:SetText("Price")
    UI.Cycler(refresh, panel, x + 50, -302, 200, ns.Prices.ValidSources,
        function() return ns.db.priceSource end, function(v) ns:Set("priceSource", v) end)
    UI.Button(panel, "Rarities and blacklist", x + 50, -328, 200, function() ns:OpenAuctionOptions() end)

    -- Notable drops
    UI.Header(panel, "Notable drops", x, -362)
    UI.Cycler(refresh, panel, x, -380, 230, function() return QUALITIES end,
        function() return ns.db.notableQuality end, function(v) ns:Set("notableQuality", v) end)
    UI.Slider(refresh, panel, "...or worth at auction at least (gold)", x, -410, 0, 100, 1, "%dg",
        function() return math.floor(ns.db.notableValue / 10000) end, function(v) ns:Set("notableValue", v * 10000) end, 230)

    -- Right column: instances, history, sections
    local x2 = 330
    UI.Header(panel, "Instances this hour", x2, -64)
    UI.Slider(refresh, panel, "Hourly limit", x2, -84, 1, 10, 1, "%d",
        function() return ns.db.lockoutLimit end, function(v) ns:Set("lockoutLimit", v) end, 220)
    local cl = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    cl:SetPoint("TOPLEFT", x2, -138)
    cl:SetText("Count")
    UI.Choice(refresh, panel, x2 + 50, -134, 100, { { text = "Account", value = "account" }, { text = "Character", value = "character" } },
        function() return ns.db.lockoutScope end, function(v) ns:Set("lockoutScope", v) end)

    UI.Header(panel, "History", x2, -172)
    UI.Slider(refresh, panel, "Runs and outdoor sessions kept", x2, -192, 10, 200, 10, "%d",
        function() return ns.db.historySize end, function(v) ns:Set("historySize", v) end, 220)

    UI.Header(panel, "Pages and what's shown", x2, -244)
    UI.Note(panel, "Page order, and switching off sections or single lines.", x2, -262)
    UI.Button(panel, "Pages", x2, -280, 120, function() ns:OpenPagesOptions() end)
    UI.Button(panel, "What's shown", x2 + 126, -280, 120, function() ns:OpenDisplayOptions() end)

    UI.Header(panel, "Edge and tab", x2, -322)
    local al = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    al:SetPoint("TOPLEFT", x2, -344)
    al:SetText("Attach to")
    UI.Cycler(refresh, panel, x2 + 70, -340, 180, function() return ns.Mover.EDGES end,
        function() return ns.db.edge end,
        function(v) ns:Set("edge", v) if v ~= "auto" then ns.Panel.DockTo(v) end end)
    local tl = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    tl:SetPoint("TOPLEFT", x2, -374)
    tl:SetText("Tab at")
    UI.Choice(refresh, panel, x2 + 70, -370, 58, ns.Mover.TAB_POSITIONS,
        function() return ns.db.tabPosition end, function(v) ns:Set("tabPosition", v) end)
    UI.Check(refresh, panel, "Show the tab on the edge", x2 - 4, -398,
        function() return ns.db.showTab end, function(v) ns:Set("showTab", v) end)
    UI.Check(refresh, panel, "Slide out when the mouse touches the edge", x2 - 4, -422,
        function() return ns.db.hoverOpen end, function(v) ns:Set("hoverOpen", v) end)
    UI.Note(panel, "With both off, open it with a key (Key Bindings > AddOns) or /sledger toggle.", x2, -450)

    UI.Button(panel, "Start a new run", x, -480, 150, function() ns.Runs.Finish() ns.Runs.CheckZone() end)
    UI.Button(panel, "Open the history", x + 160, -480, 150, function() ns.History:Show() end)
    UI.Button(panel, "Reset settings", x + 320, -480, 150, function() ns:ResetSettings() Refresh() end)

    panel:SetScript("OnShow", Refresh)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(panel, "SessionLedger")
        Settings.RegisterAddOnCategory(category)
        ns.settingsCategory = category
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

---------------------------------------------------------------------------
-- Display page: switch off anything on the panel
---------------------------------------------------------------------------
local display
local displayRefresh = {}

local function BuildDisplay()
    display = CreateFrame("Frame", "SessionLedgerDisplayOptions")
    display.name = "Display"
    display.parent = "SessionLedger"
    local UI = ns.UI

    local t = display:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    t:SetPoint("TOPLEFT", 16, -16)
    t:SetText("SessionLedger: what's shown")
    UI.Note(display, "Untick anything you don't need. A section with nothing ticked disappears.", 16, -38)

    local scroll = CreateFrame("ScrollFrame", nil, display, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -58)
    scroll:SetPoint("BOTTOMRIGHT", -28, 8)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(600, 800)
    scroll:SetScrollChild(content)
    local r = displayRefresh

    UI.Header(content, "Panel", 16, -4)
    UI.Check(r, content, "Title and lock", 12, -22,
        function() return ns.db.showTitle end, function(v) ns:Set("showTitle", v) end)
    UI.Check(r, content, "Tab on the screen edge", 12, -46,
        function() return ns.db.showTab end, function(v) ns:Set("showTab", v) end)
    UI.Check(r, content, "Section headings", 12, -70,
        function() return ns.db.showHeaders end, function(v) ns:Set("showHeaders", v) end)
    UI.Slider(r, content, "Drops listed under a total", 300, -22, 1, 8, 1, "%d",
        function() return ns.db.notableShown end, function(v) ns:Set("notableShown", v) end, 220)
    UI.Slider(r, content, "Factions listed on the Reputation page", 300, -72, 3, 12, 1, "%d",
        function() return ns.db.repShown end, function(v) ns:Set("repShown", v) end, 220)
    UI.Slider(r, content, "Recent runs listed", 300, -122, 1, 10, 1, "%d",
        function() return ns.db.historyShown end, function(v) ns:Set("historyShown", v) end, 220)
    UI.Slider(r, content, "Items listed when you hover a total", 12, -122, 3, 15, 1, "%d",
        function() return ns.db.tooltipItems end, function(v) ns:Set("tooltipItems", v) end, 220)

    -- sections in two columns, each with its own lines indented under it
    local colY = { -176, -176 }
    local pageName = function(def) local p = ns.Panel.PageDef(def.page) return p and p.name or "" end
    for _, def in ipairs(ns.Panel.Sections()) do
        local lines = def.lines or {}
        local col = colY[1] >= colY[2] and 1 or 2
        local x, y = 12 + (col - 1) * 290, colY[col]
        local head = UI.Check(r, content, def.name .. "  |cff999999(" .. pageName(def) .. ")|r", x, y,
            function() return ns:SectionShown(def.key) end,
            function(v) ns.db.sections[def.key] = v ns:Fire("SETTINGS_CHANGED", "sections") end)
        y = y - 22
        for _, line in ipairs(lines) do
            UI.Check(r, content, line.name, x + 22, y,
                function() return ns:RowShown(def.key, line.key) end,
                function(v) ns:SetRowShown(def.key, line.key, v) end)
            y = y - 20
        end
        colY[col] = y - 10
    end
    content:SetHeight(-math.min(colY[1], colY[2]) + 20)

    UI.Button(content, "Show everything", 12, math.min(colY[1], colY[2]) - 4, 150, function()
        wipe(ns.db.sections) wipe(ns.db.rows)
        ns.db.showTitle, ns.db.showTab, ns.db.showHeaders = true, true, true
        ns:Fire("SETTINGS_CHANGED", "all")
    end)

    display:SetScript("OnShow", function() ns.UI.Refresh(displayRefresh) end)

    if ns.settingsCategory and Settings and Settings.RegisterCanvasLayoutSubcategory then
        ns.displayCategory = Settings.RegisterCanvasLayoutSubcategory(ns.settingsCategory, display, "Display")
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(display)
    end
end

---------------------------------------------------------------------------
-- Auction value page: price source, rarities and the blacklist
---------------------------------------------------------------------------
local auctionPage
local auctionRefresh = {}
local RARITIES = {
    { q = 0, text = "|cff9d9d9dPoor (grey)|r" }, { q = 1, text = "|cffffffffCommon (white)|r" },
    { q = 2, text = "|cff1eff00Uncommon (green)|r" }, { q = 3, text = "|cff0070ddRare (blue)|r" },
    { q = 4, text = "|cffa335eeEpic (purple)|r" },
}
local LIST_ROWS = 12

local function BuildAuctionPage()
    auctionPage = CreateFrame("Frame", "SessionLedgerAuctionOptions")
    auctionPage.name = "Auction value"
    auctionPage.parent = "SessionLedger"
    local UI, r, x = ns.UI, auctionRefresh, 16

    local t = auctionPage:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    t:SetPoint("TOPLEFT", x, -16)
    t:SetText("SessionLedger: auction value")
    UI.Note(auctionPage, "What counts at TSM's price in the auction total. Anything left out counts at vendor price.", x, -38)

    UI.Header(auctionPage, "Count at auction value", x, -64)
    for i, rar in ipairs(RARITIES) do
        UI.Check(r, auctionPage, rar.text, x - 4, -82 - (i - 1) * 24,
            function() return ns.db.auctionRarity[rar.q] ~= false end,
            function(v) ns.db.auctionRarity[rar.q] = v ns:Fire("SETTINGS_CHANGED", "auctionRarity") end)
    end

    -- only items you've sold there
    UI.Header(auctionPage, "Which items count at auction value", x, -212)
    local modes = { { "30d", "Sold on the auction house in the last 30 days" }, { "ever", "Sold on the auction house ever" },
                    { "minbuyout", "Lowest buyout beats vendor by more than:" }, { "off", "Every item" } }
    for i, m in ipairs(modes) do
        UI.Check(r, auctionPage, m[2], x - 4, -230 - (i - 1) * 24,
            function() return (ns.db.auctionOnlySold or "off") == m[1] end,
            function() ns:Set("auctionOnlySold", m[1]) ns.UI.Refresh(auctionRefresh) end)
    end
    UI.Slider(r, auctionPage, "Margin (within it, vendor value)", x + 20, -330, 0, 100, 1, "%ds",
        function() return math.floor((ns.db.auctionMargin or 0) / 100) end,
        function(v) ns:Set("auctionMargin", v * 100) end, 200)
    local cl = auctionPage:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    cl:SetPoint("TOPLEFT", x + 20, -384)
    cl:SetText("Compare")
    UI.Cycler(r, auctionPage, x + 82, -380, 160, ns.Prices.ValidSources,
        function() return ns.db.auctionCheckSource end, function(v) ns:Set("auctionCheckSource", v) end)
    local known = UI.Note(auctionPage, "", x, -412)
    table.insert(r, function()
        known:SetText("Sales known: " .. ns.Sales.Count() .. " items (your auction mail, and TSM's records).")
    end)

    -- blacklist
    local bx = 300
    UI.Header(auctionPage, "Blacklist (always vendor price)", bx, -64)
    local input = CreateFrame("EditBox", "SessionLedgerBlacklistInput", auctionPage, "InputBoxTemplate")
    input:SetSize(190, 20)
    input:SetPoint("TOPLEFT", bx + 6, -84)
    input:SetAutoFocus(false)
    local function Add()
        local id, name = ns.Prices.ParseItem(input:GetText())
        if id then ns.Prices.Blacklist(id, name) input:SetText("") input:ClearFocus()
        else ns:Print("Couldn't find that item. Try its item ID, or Shift-click it into the box.") end
    end
    input:SetScript("OnEnterPressed", Add)
    input:SetScript("OnEscapePressed", input.ClearFocus)
    UI.Button(auctionPage, "Add", bx + 204, -82, 60, Add)
    UI.Note(auctionPage, "Item ID, name, or Shift-click an item into the box.", bx, -108)
    -- Shift-clicking an item while the box has focus puts its link there
    if hooksecurefunc and ChatEdit_InsertLink then
        hooksecurefunc("ChatEdit_InsertLink", function(link)
            if input:HasFocus() and link then input:SetText(link) end
        end)
    end

    local lines = {}
    for i = 1, LIST_ROWS do
        local line = CreateFrame("Frame", nil, auctionPage)
        line:SetSize(270, 20)
        line:SetPoint("TOPLEFT", bx, -126 - (i - 1) * 22)
        line.text = line:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        line.text:SetPoint("LEFT", 4, 0)
        line.text:SetWidth(190)
        line.text:SetJustifyH("LEFT")
        line.remove = UI.Button(line, "Remove", 196, 0, 70, function()
            if line.id then ns.Prices.Unblacklist(line.id) end
        end)
        lines[i] = line
    end
    local empty = UI.Note(auctionPage, "Nothing blacklisted. You can also Alt-click a notable drop on the panel.", bx, -126)
    local more = UI.Note(auctionPage, "", bx, -126 - LIST_ROWS * 22)
    table.insert(r, function()
        local ids = {}
        for id in pairs(ns.db.blacklist) do ids[#ids + 1] = id end
        table.sort(ids, function(a, b) return tostring(ns.db.blacklist[a]) < tostring(ns.db.blacklist[b]) end)
        for i, line in ipairs(lines) do
            local id = ids[i]
            line.id = id
            if id then line.text:SetText(ns.db.blacklist[id] .. "  |cff999999(" .. id .. ")|r") line:Show() else line:Hide() end
        end
        empty:SetShown(#ids == 0)
        more:SetText(#ids > LIST_ROWS and ("+" .. (#ids - LIST_ROWS) .. " more (/sledger blacklist lists them all)") or "")
    end)

    auctionPage:SetScript("OnShow", function() ns.UI.Refresh(auctionRefresh) end)
    if ns.settingsCategory and Settings and Settings.RegisterCanvasLayoutSubcategory then
        ns.auctionCategory = Settings.RegisterCanvasLayoutSubcategory(ns.settingsCategory, auctionPage, "Auction value")
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(auctionPage)
    end
end

function ns:OpenAuctionOptions()
    if ns.auctionCategory and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(ns.auctionCategory:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(auctionPage)
        InterfaceOptionsFrame_OpenToCategory(auctionPage)
    else
        ns:OpenOptions()
    end
end

function ns:OpenDisplayOptions()
    if ns.displayCategory and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(ns.displayCategory:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(display)
        InterfaceOptionsFrame_OpenToCategory(display)
    else
        ns:OpenOptions()
    end
end

function ns:OpenOptions()
    if ns.settingsCategory and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(ns.settingsCategory:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end

ns:On("INIT", function() Build() BuildDisplay() BuildAuctionPage() end)
ns:On("SETTINGS_CHANGED", function()
    if panel and panel:IsShown() then Refresh() end
    if display and display:IsShown() then ns.UI.Refresh(displayRefresh) end
    if auctionPage and auctionPage:IsShown() then ns.UI.Refresh(auctionRefresh) end
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local HELP = {
    "/sledger - settings",
    "/sledger show | hide - keep it out, or stop",
    "/sledger toggle - open or close it (also a key binding)",
    "/sledger next | prev - turn the page (also key bindings)",
    "/sledger pages - page order",
    "/sledger log - the session log",
    "/sledger pin | unpin - keep it open, or let it slide away",
    "/sledger unlock | lock - move it outside Edit Mode",
    "/sledger history - past dungeon runs and outdoor sessions",
    "/sledger newrun - end this run and start a new one",
    "/sledger newsession - save the outdoor session to the history and start a new one",
    "/sledger clearhistory - forget all runs and outdoor sessions",
    "/sledger display - choose what's shown",
    "/sledger exclude <item> | include <item> - blacklist from the auction total, or undo",
    "/sledger blacklist - list blacklisted items",
    "/sledger reset - restore default settings",
}

-- Key Bindings > AddOns > SessionLedger (Bindings.xml)
BINDING_HEADER_SESSIONLEDGER = "SessionLedger"
BINDING_NAME_SESSIONLEDGER_TOGGLE = "Open or close the panel"
BINDING_NAME_SESSIONLEDGER_NEXTPAGE = "Next page"
BINDING_NAME_SESSIONLEDGER_PREVPAGE = "Previous page"

SLASH_SESSIONLEDGER1 = "/sledger"
SLASH_SESSIONLEDGER2 = "/sessionledger"
SLASH_SESSIONLEDGER3 = "/dledger" -- the old name's command, while you get used to the new one
SlashCmdList.SESSIONLEDGER = function(msg)
    local cmd = strtrim(msg or ""):lower()
    if cmd == "" then ns:OpenOptions()
    elseif cmd == "show" then ns.Panel.forced = true ns.Panel.Open()
    elseif cmd == "hide" then ns.Panel.forced = false
    elseif cmd == "toggle" then ns.Panel.Toggle()
    elseif cmd == "next" then ns.Panel.Turn(1)
    elseif cmd == "prev" or cmd == "previous" then ns.Panel.Turn(-1)
    elseif cmd == "pages" then ns:OpenPagesOptions()
    elseif cmd == "log" then ns.LogWindow.Toggle()
    elseif cmd == "pin" then ns:Set("pinned", true)
    elseif cmd == "unpin" then ns:Set("pinned", false)
    elseif cmd == "unlock" then ns.Mover:Show("unlock")
    elseif cmd == "lock" then ns.Mover:Hide()
    elseif cmd == "history" then ns.History:Toggle()
    elseif cmd == "newsession" then ns.Runs.FinishOutdoor() ns:Print("Outdoor session saved; a new one has started.")
    elseif cmd == "newrun" then ns.Runs.Finish() ns.Runs.CheckZone() ns:Print("Started a new run.")
    elseif cmd == "clearhistory" then wipe(ns.db.history) wipe(ns.db.outdoorHistory) ns:Fire("DATA_CHANGED") ns:Print("History cleared.")
    elseif cmd == "display" then ns:OpenDisplayOptions()
    elseif cmd:match("^exclude ") or cmd:match("^include ") then
        local word = cmd:match("^(%a+)")
        local id, name = ns.Prices.ParseItem(strtrim(msg):sub(#word + 2))
        if not id then ns:Print("Couldn't find that item. Use its item ID, or Shift-click it after the command.")
        elseif word == "exclude" then ns.Prices.Blacklist(id, name) ns:Print((name or id) .. " now counts at vendor price.")
        else ns.Prices.Unblacklist(id) ns:Print((name or id) .. " counts at auction value again.") end
    elseif cmd == "blacklist" then
        local n = 0
        for id, name in pairs(ns.db.blacklist) do n = n + 1 ns:Print(name .. " (" .. id .. ")") end
        if n == 0 then ns:Print("Nothing blacklisted.") end
    elseif cmd == "reset" then ns:ResetSettings() ns:Print("Settings reset.")
    else for _, line in ipairs(HELP) do ns:Print(line) end end
end
