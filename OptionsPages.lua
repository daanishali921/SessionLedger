-- Options > SessionLedger > Pages: which pages the panel shows, in what order, and how
-- turning works. Each view (in a dungeon / outside dungeons) has its own list.
local ADDON, ns = ...

local page
local refresh = {}
local ROW_H = 26
local VIEWS = {
    { key = "dungeon", title = "In a dungeon" },
    { key = "outdoor", title = "Outside dungeons" },
}

-- Blizzard's scroll arrows, as small up/down buttons.
local function ArrowButton(parent, dir)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(18, 18)
    local base = "Interface\\Buttons\\UI-ScrollBar-Scroll" .. dir .. "Button-"
    b:SetNormalTexture(base .. "Up")
    b:SetPushedTexture(base .. "Down")
    b:SetDisabledTexture(base .. "Disabled")
    b:SetHighlightTexture(base .. "Highlight", "ADD")
    return b
end

-- One view's list: a checkbox, the page's name and up/down buttons per row.
local function PageList(parent, view, x, y)
    ns.UI.Header(parent, view.title, x, y)
    local rows = {}
    local count = #ns.Panel.PageOrder(view.key)
    for i = 1, count do
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(250, ROW_H)
        row:SetPoint("TOPLEFT", x - 4, y - 18 - (i - 1) * ROW_H)
        row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
        row.check:SetSize(24, 24)
        row.check:SetPoint("LEFT", 0, 0)
        row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        row.text:SetPoint("LEFT", row.check, "RIGHT", 2, 1)
        row.down = ArrowButton(row, "Down")
        row.down:SetPoint("RIGHT", -4, 0)
        row.up = ArrowButton(row, "Up")
        row.up:SetPoint("RIGHT", row.down, "LEFT", -2, 0)
        row.check:SetScript("OnClick", function(self)
            if row.key then ns.Panel.SetPageShown(view.key, row.key, self:GetChecked() and true or false) end
        end)
        row.up:SetScript("OnClick", function() if row.key then ns.Panel.MovePage(view.key, row.key, -1) end end)
        row.down:SetScript("OnClick", function() if row.key then ns.Panel.MovePage(view.key, row.key, 1) end end)
        rows[i] = row
    end
    table.insert(refresh, function()
        local order = ns.Panel.PageOrder(view.key)
        for i, row in ipairs(rows) do
            local key = order[i]
            row.key = key
            if key then
                local def = ns.Panel.PageDef(key)
                row.text:SetText(i .. ".  " .. (def and def.name or key))
                row.check:SetChecked(ns.Panel.PageShownSetting(view.key, key))
                if i > 1 then row.up:Enable() else row.up:Disable() end
                if i < #order then row.down:Enable() else row.down:Disable() end
                row:Show()
            else
                row:Hide()
            end
        end
    end)
    return y - 18 - count * ROW_H
end

local function Build()
    page = CreateFrame("Frame", "SessionLedgerPagesOptions")
    page.name = "Pages"
    page.parent = "SessionLedger"
    local UI, x = ns.UI, 16

    local t = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    t:SetPoint("TOPLEFT", x, -16)
    t:SetText("SessionLedger: pages")
    UI.Note(page, "The panel shows one page at a time. Scroll the mouse wheel over it, or click its arrows, to turn.", x, -38)
    UI.Note(page, "Use the arrows to change the order. Untick a page to leave it out. An empty page is skipped.", x, -54)

    local bottom = -80
    for i, view in ipairs(VIEWS) do
        bottom = math.min(bottom, PageList(page, view, x + (i - 1) * 300, -80))
    end

    local y = bottom - 16
    UI.Header(page, "Turning", x, y)
    UI.Check(refresh, page, "Past the last page, go back to the first", x - 4, y - 18,
        function() return ns.db.loopPages end, function(v) ns:Set("loopPages", v) end)
    UI.Check(refresh, page, "Open on the page you left (off: always the first page)", x - 4, y - 42,
        function() return ns.db.openLast end, function(v) ns:Set("openLast", v) end)
    UI.Note(page, "Key Bindings > AddOns > SessionLedger has keys for the next and previous page.", x, y - 70)

    UI.Button(page, "Default order", x, y - 96, 140, function()
        ns.db.pageOrder = ns.Copy(ns.DEFAULTS.pageOrder)
        ns.db.pageHidden = ns.Copy(ns.DEFAULTS.pageHidden)
        ns:Set("dungeonBoth", false)
        ns:Fire("SETTINGS_CHANGED", "pages")
    end)

    page:SetScript("OnShow", function() ns.UI.Refresh(refresh) end)
    if ns.settingsCategory and Settings and Settings.RegisterCanvasLayoutSubcategory then
        ns.pagesCategory = Settings.RegisterCanvasLayoutSubcategory(ns.settingsCategory, page, "Pages")
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(page)
    end
end

function ns:OpenPagesOptions()
    if ns.pagesCategory and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(ns.pagesCategory:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(page)
        InterfaceOptionsFrame_OpenToCategory(page)
    else
        ns:OpenOptions()
    end
end

function ns.PagesOptionsRefresh() ns.UI.Refresh(refresh) end

-- after Options.lua's INIT handler has made the main category
ns:On("INIT", Build)
ns:On("SETTINGS_CHANGED", function()
    if page and page:IsShown() then ns.UI.Refresh(refresh) end
end)
