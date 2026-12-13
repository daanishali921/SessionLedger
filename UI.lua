-- Small widget kit shared by the options panel and the Edit Mode dialog.
-- Every constructor takes `refresh` (a list); call ns.UI.Refresh(refresh) to sync widgets with settings.
local ADDON, ns = ...

local UI = {}
ns.UI = UI

function UI.Refresh(refresh)
    for _, fn in ipairs(refresh) do fn() end
end

function UI.Header(parent, text, x, y)
    local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetText(text)
    return fs
end

function UI.Note(parent, text, x, y)
    local fs = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetTextColor(0.7, 0.7, 0.7)
    fs:SetText(text)
    return fs
end

function UI.Button(parent, text, x, y, w, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w or 110, 22)
    b:SetPoint("TOPLEFT", x, y)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

function UI.Check(refresh, parent, label, x, y, get, set)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", x, y)
    local fs = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    fs:SetPoint("LEFT", cb, "RIGHT", 2, 1)
    fs:SetText(label)
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    table.insert(refresh, function() cb:SetChecked(get()) end)
    return cb
end

function UI.Slider(refresh, parent, label, x, y, minV, maxV, step, fmt, get, set, width)
    local title = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    title:SetPoint("TOPLEFT", x, y)

    local s = CreateFrame("Slider", nil, parent, "BackdropTemplate")
    s:SetOrientation("HORIZONTAL")
    s:SetSize(width or 220, 17)
    s:SetPoint("TOPLEFT", x, y - 16)
    s:SetBackdrop({
        bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
        edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
        tile = true, tileSize = 8, edgeSize = 8,
        insets = { left = 3, right = 3, top = 6, bottom = 6 },
    })
    s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    s:SetMinMaxValues(minV, maxV)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(self, delta) self:SetValue(self:GetValue() + delta * step) end)

    local lo = s:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    lo:SetPoint("TOPLEFT", s, "BOTTOMLEFT", 2, -1)
    lo:SetText(fmt:format(minV))
    local hi = s:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    hi:SetPoint("TOPRIGHT", s, "BOTTOMRIGHT", -2, -1)
    hi:SetText(fmt:format(maxV))

    local function Label(v) title:SetText(label .. ":  |cffffd100" .. fmt:format(v) .. "|r") end
    s:SetScript("OnValueChanged", function(self, v)
        v = math.floor(v / step + 0.5) * step
        Label(v)
        if not self.syncing and math.abs(v - get()) > 1e-9 then set(v) end
    end)
    table.insert(refresh, function()
        s.syncing = true
        s:SetValue(get())
        s.syncing = false
        Label(get())
    end)
    return s
end

-- A row of buttons acting as one choice; the selected one stays highlighted.
function UI.Choice(refresh, parent, x, y, w, options, get, set)
    local buttons = {}
    for i, opt in ipairs(options) do
        local b = UI.Button(parent, opt.text, x + (i - 1) * (w + 4), y, w, function() set(opt.value) end)
        b.value = opt.value
        table.insert(buttons, b)
    end
    table.insert(refresh, function()
        for _, b in ipairs(buttons) do
            if b.value == get() then b:LockHighlight() else b:UnlockHighlight() end
        end
    end)
    return buttons
end

-- "<  Name  >" cycler through a list of {text, value}.
function UI.Cycler(refresh, parent, x, y, w, getOptions, get, set)
    local prev = UI.Button(parent, "<", x, y, 24)
    local nextB = UI.Button(parent, ">", x + w - 24, y, 24)
    local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", prev, "RIGHT", 4, 0)
    label:SetPoint("RIGHT", nextB, "LEFT", -4, 0)
    local function step(dir)
        local opts, cur = getOptions(), get()
        local idx = 1
        for i, o in ipairs(opts) do if o.value == cur then idx = i end end
        idx = (idx - 1 + dir) % #opts + 1
        set(opts[idx].value)
    end
    prev:SetScript("OnClick", function() step(-1) end)
    nextB:SetScript("OnClick", function() step(1) end)
    table.insert(refresh, function()
        for _, o in ipairs(getOptions()) do if o.value == get() then label:SetText(o.text) end end
    end)
end

