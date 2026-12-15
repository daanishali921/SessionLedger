-- Mover: move and resize the drawer in Blizzard's Edit Mode or with /sledger unlock.
-- The same approach as ProgressionToast: it looks like an Edit Mode system (same
-- highlight art) but never calls into Edit Mode, so it can't taint Blizzard's frames.
-- It only listens for EditMode.Enter / EditMode.Exit. While it's up the drawer stays out.
local ADDON, ns = ...

local Mover = {}
ns.Mover = Mover

local MIN_SCALE, MAX_SCALE, SCALE_STEP = 0.6, 1.6, 0.05

Mover.EDGES = {
    { value = "auto",   text = "Nearest edge" },
    { value = "RIGHT",  text = "Right (slides left)" },
    { value = "LEFT",   text = "Left (slides right)" },
    { value = "TOP",    text = "Top (slides down)" },
    { value = "BOTTOM", text = "Bottom (slides up)" },
}
Mover.TAB_POSITIONS = {
    { value = "start",  text = "Start" },
    { value = "middle", text = "Middle" },
    { value = "end",    text = "End" },
}
local box, grip, dialog
local dialogRefresh = {}

-- Blizzard's EditModeSystemSelectionLayout (local in their file, so copied here).
local SELECTION_LAYOUT = {
    TopRightCorner    = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = 8 },
    TopLeftCorner     = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = 8 },
    BottomLeftCorner  = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = -8, y = -8 },
    BottomRightCorner = { atlas = "%s-NineSlice-Corner", mirrorLayout = true, x = 8, y = -8 },
    TopEdge    = { atlas = "_%s-NineSlice-EdgeTop" },
    BottomEdge = { atlas = "_%s-NineSlice-EdgeBottom" },
    LeftEdge   = { atlas = "!%s-NineSlice-EdgeLeft" },
    RightEdge  = { atlas = "!%s-NineSlice-EdgeRight" },
    Center     = { atlas = "%s-NineSlice-Center", x = -8, y = 8, x1 = 8, y1 = -8 },
}
local KIT = { highlight = "editmode-actionbar-highlight", selected = "editmode-actionbar-selected" }

local function Clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

local function AtlasInfo(name)
    if C_Texture and C_Texture.GetAtlasInfo then
        local ok, info = pcall(C_Texture.GetAtlasInfo, name)
        if ok and info then return info end
    end
end

---------------------------------------------------------------------------
-- Look
---------------------------------------------------------------------------
local function SetLook(state)
    if box.look == state then return end
    box.look = state
    local applied = false
    if NineSliceUtil and NineSliceUtil.ApplyLayout and AtlasInfo(KIT[state] .. "-NineSlice-Corner") then
        applied = pcall(NineSliceUtil.ApplyLayout, box, SELECTION_LAYOUT, KIT[state])
    end
    box.fallback:SetShown(not applied)
    if not applied then
        if state == "selected" then box.fallback:SetBackdropBorderColor(1, 0.82, 0)
        else box.fallback:SetBackdropBorderColor(0.3, 0.6, 1) end
    end
    box.label:SetShown(true)
end

---------------------------------------------------------------------------
-- Box
---------------------------------------------------------------------------
-- Rotation (radians) that turns the left-pointing arrow to point the way it slides out.
local ARROW = { RIGHT = 0, LEFT = math.pi, TOP = math.pi / 2, BOTTOM = -math.pi / 2 }
local STRIP = 16

-- Puts the strip highlight, arrow and notes where they belong for the current edge.
function Mover:UpdateGuides()
    if not box then return end
    local anchor, e = ns.Panel.anchor, ns.Panel.edge
    local hover = ns.db.hoverOpen
    local s = box.strip
    s:ClearAllPoints()
    if e == "RIGHT" or e == "LEFT" then
        s:SetPoint("TOP" .. e, anchor, "TOP" .. e, 0, 0)
        s:SetPoint("BOTTOM" .. e, anchor, "BOTTOM" .. e, 0, 0)
        s:SetWidth(STRIP)
    else
        s:SetPoint(e .. "LEFT", anchor, e .. "LEFT", 0, 0)
        s:SetPoint(e .. "RIGHT", anchor, e .. "RIGHT", 0, 0)
        s:SetHeight(STRIP)
    end
    if hover then s:SetColorTexture(1, 0.82, 0, 0.45) else s:SetColorTexture(0.5, 0.5, 0.5, 0.35) end

    box.arrow:ClearAllPoints()
    box.arrow:SetPoint("CENTER", s, "CENTER")
    if box.arrow.SetRotation then box.arrow:SetRotation(ARROW[e] or 0) end
    box.arrow:SetShown(hover)

    local note = box.stripNote
    note.text:SetText(hover and "Mouse over this edge to slide it out" or "Mouseover is off: use the tab or a key")
    note:SetSize((note.text:GetStringWidth() or 200) + 16, 20)
    note:ClearAllPoints()
    local inward = { RIGHT = "LEFT", LEFT = "RIGHT", TOP = "BOTTOM", BOTTOM = "TOP" }
    local gap = { RIGHT = { -6, 0 }, LEFT = { 6, 0 }, TOP = { 0, -6 }, BOTTOM = { 0, 6 } }
    note:SetPoint(e, s, inward[e], gap[e][1], gap[e][2])

    -- labels go on the side away from the screen edge, so they stay on screen
    box.label:ClearAllPoints()
    box.where:ClearAllPoints()
    if e == "TOP" then
        box.label:SetPoint("TOP", box, "BOTTOM", 0, -10)
        box.where:SetPoint("TOP", box.label, "BOTTOM", 0, -2)
    else
        box.label:SetPoint("BOTTOM", box, "TOP", 0, 10)
        box.where:SetPoint("BOTTOM", box.label, "TOP", 0, 2)
    end
    box.heightGrip:ClearAllPoints()
    if e == "BOTTOM" then box.heightGrip:SetPoint("CENTER", box, "TOP", 0, -4)
    else box.heightGrip:SetPoint("CENTER", box, "BOTTOM", 0, 4) end
    ns.Panel.Place()
end

function Mover:Resize()
    if not box then return end
    local anchor = ns.Panel.anchor
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", anchor, "TOPLEFT", -4, 4)
    box:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", 4, -4)
    self:UpdateGuides()
end

local function StartResize()
    local es = UIParent:GetEffectiveScale()
    local x = GetCursorPosition() / es
    local cx = box:GetCenter() * box:GetEffectiveScale() / es
    grip.start = { scale = ns.db.scale, dist = math.max(20, math.abs(x - cx)) }
    grip:SetScript("OnUpdate", function()
        local cur = GetCursorPosition() / es
        local d = math.max(10, math.abs(cur - cx))
        local s = grip.start.scale * d / grip.start.dist
        s = Clamp(math.floor(s / SCALE_STEP + 0.5) * SCALE_STEP, MIN_SCALE, MAX_SCALE)
        if math.abs(s - ns.db.scale) > 1e-9 then ns:Set("scale", s) end
    end)
end

local function StopResize()
    grip:SetScript("OnUpdate", nil)
    grip.start = nil
end

local function CreateBox()
    local anchor = ns.Panel.anchor
    box = CreateFrame("Frame", "SessionLedgerMover", UIParent)
    box:SetFrameStrata("DIALOG")
    box:EnableMouse(true)
    box:RegisterForDrag("LeftButton")
    box:Hide()

    -- shown only if Edit Mode art isn't available
    box.fallback = CreateFrame("Frame", nil, box, "BackdropTemplate")
    box.fallback:SetAllPoints()
    box.fallback:SetBackdrop({
        bgFile = ns.Media.tooltipBg, edgeFile = ns.Media.tooltipBorder,
        edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    box.fallback:SetBackdropColor(0.1, 0.3, 0.6, 0.35)

    box.label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    box.label:SetText("SessionLedger")

    -- where it opens: always shown while editing, so you know where the window ends up
    box.where = box:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    box.where:SetText("Opens here")

    -- the strip that slides it out, with an arrow the way it slides
    box.strip = box:CreateTexture(nil, "OVERLAY")
    box.arrow = box:CreateTexture(nil, "OVERLAY")
    box.arrow:SetTexture("Interface\\MoneyFrame\\Arrow-Left-Up")
    box.arrow:SetSize(16, 16)
    box.stripNote = CreateFrame("Frame", nil, box, "BackdropTemplate")
    box.stripNote:SetBackdrop({ bgFile = ns.Media.tooltipBg, edgeFile = ns.Media.tooltipBorder,
        edgeSize = 10, insets = { left = 2, right = 2, top = 2, bottom = 2 } })
    box.stripNote:SetBackdropColor(0, 0, 0, 0.85)
    box.stripNote:SetBackdropBorderColor(1, 0.82, 0, 0.8)
    box.stripNote.text = box.stripNote:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    box.stripNote.text:SetPoint("CENTER")

    box:SetScript("OnDragStart", function()
        anchor:StartMoving()
        box.dragging = true
        box:SetScript("OnUpdate", function()
            local _, _, guides = ns.Snap:Solve(box, Mover.source)
            if #guides > 0 then ns.Snap:ShowGuides(guides) else ns.Snap:HideGuides() end
        end)
    end)
    box:SetScript("OnDragStop", function()
        anchor:StopMovingOrSizing()
        box.dragging = false
        box:SetScript("OnUpdate", nil)
        ns.Snap:HideGuides()
        local dx, dy = ns.Snap:Solve(box, Mover.source)
        local point = ns.Panel.ReadPosition()
        point[3], point[4] = point[3] + dx, point[4] + dy
        ns:SavePoint(point)
    end)
    box:SetScript("OnMouseDown", function() Mover:Select() end)
    box:SetScript("OnEnter", function() box.hover = true box.label:Show() end)
    box:SetScript("OnLeave", function() box.hover = false end)

    grip = CreateFrame("Button", nil, box)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() Mover:Select() StartResize() end)
    grip:SetScript("OnMouseUp", StopResize)
    grip:SetScript("OnHide", StopResize)
    -- the height handle: a bar on the edge that's free to move (the bottom, or the top when
    -- it's attached to the bottom of the screen). Drag it to set the most room it may take.
    box.heightGrip = CreateFrame("Button", nil, box)
    box.heightGrip:SetSize(60, 10)
    box.heightGrip.tex = box.heightGrip:CreateTexture(nil, "OVERLAY")
    box.heightGrip.tex:SetAllPoints()
    box.heightGrip.tex:SetColorTexture(1, 0.82, 0, 0.6)
    box.heightGrip:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    box.heightGrip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Height: " .. ns.Panel.MaxHeight())
        GameTooltip:AddLine("Drag to set the most room it takes. Longer pages scroll.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    box.heightGrip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    box.heightGrip:SetScript("OnMouseDown", function(self)
        Mover:Select()
        local es = anchor:GetEffectiveScale()
        local _, y = GetCursorPosition()
        self.start = { y = y / es, h = ns.Panel.MaxHeight() }
        self:SetScript("OnUpdate", function(me)
            local _, cy = GetCursorPosition()
            cy = cy / es
            local grow = (ns.Panel.edge == "BOTTOM") and (cy - me.start.y) or (me.start.y - cy)
            local h = math.floor((me.start.h + grow) / 10 + 0.5) * 10
            h = Clamp(h, ns.Panel.MIN_HEIGHT, ns.Panel.MAX_HEIGHT)
            if h ~= ns.Panel.MaxHeight() then ns:Set("maxHeight", h) end
            if GameTooltip:IsOwned(me) then GameTooltip:SetText("Height: " .. h) GameTooltip:Show() end
        end)
    end)
    box.heightGrip:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
    box.heightGrip:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)

    box:SetScript("OnHide", function()
        if box.dragging then anchor:StopMovingOrSizing() box.dragging = false end
        box:SetScript("OnUpdate", nil)
        ns.Snap:HideGuides()
    end)
end

---------------------------------------------------------------------------
-- Dialog (settings next to the box, like Edit Mode's system dialog)
---------------------------------------------------------------------------
local function CreateDialog()
    dialog = CreateFrame("Frame", "SessionLedgerEditDialog", UIParent, "BackdropTemplate")
    dialog:SetSize(340, 434)
    dialog:SetFrameStrata("DIALOG")
    dialog:SetFrameLevel(box:GetFrameLevel() + 10)
    dialog:SetClampedToScreen(true)
    dialog:EnableMouse(true)
    dialog:SetMovable(true)
    dialog:RegisterForDrag("LeftButton")
    dialog:SetScript("OnDragStart", dialog.StartMoving)
    dialog:SetScript("OnDragStop", dialog.StopMovingOrSizing)
    dialog:SetBackdrop({
        bgFile = ns.Media.tooltipBg, edgeFile = ns.Media.tooltipBorder,
        edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    dialog:SetBackdropColor(0.05, 0.05, 0.05, 0.92)
    dialog:SetBackdropBorderColor(0.6, 0.6, 0.6)
    dialog:Hide()

    local titleText = dialog:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
    titleText:SetPoint("TOP", 0, -14)
    titleText:SetText("SessionLedger")
    local close = CreateFrame("Button", nil, dialog, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() Mover:Deselect() end)

    local UI, r, x = ns.UI, dialogRefresh, 20
    local function Label(text, y)
        local fs = dialog:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        fs:SetPoint("TOPLEFT", x, y)
        fs:SetText(text)
    end
    UI.Slider(r, dialog, "Size", x, -48, MIN_SCALE, MAX_SCALE, SCALE_STEP, "%.2f",
        function() return ns.db.scale end, function(v) ns:Set("scale", v) end, 300)

    UI.Slider(r, dialog, "Height (taller pages scroll)", x, -90, ns.Panel.MIN_HEIGHT, ns.Panel.MAX_HEIGHT, 10, "%d",
        function() return ns.Panel.MaxHeight() end, function(v) ns:Set("maxHeight", v) end, 300)

    UI.Check(r, dialog, "Outside dungeons: show outdoor stats", x - 4, -132,
        function() return ns.db.outdoorView end, function(v) ns:Set("outdoorView", v) end)
    UI.Check(r, dialog, "In dungeons: add the Outdoors page", x - 4, -152,
        function() return ns.db.dungeonBoth end, function(v) ns:Set("dungeonBoth", v) end)
    Label("Attach to", -174)
    UI.Cycler(r, dialog, x + 80, -170, 220, function() return Mover.EDGES end,
        function() return ns.db.edge end,
        function(v)
            ns:Set("edge", v)
            if v ~= "auto" then ns.Panel.DockTo(v) end
        end)
    Label("Tab at", -204)
    UI.Choice(r, dialog, x + 80, -200, 71, Mover.TAB_POSITIONS,
        function() return ns.db.tabPosition end, function(v) ns:Set("tabPosition", v) end)

    UI.Check(r, dialog, "Show the tab on the edge", x - 4, -230,
        function() return ns.db.showTab end, function(v) ns:Set("showTab", v) end)
    UI.Check(r, dialog, "Slide out when the mouse touches the edge", x - 4, -254,
        function() return ns.db.hoverOpen end, function(v) ns:Set("hoverOpen", v) end)
    UI.Check(r, dialog, "Keep it open (don't slide away)", x - 4, -278,
        function() return ns.db.pinned end, function(v) ns:Set("pinned", v) end)
    UI.Check(r, dialog, "Snap (hold Shift to place freely)", x - 4, -302,
        function() return ns.db.snap end, function(v) ns:Set("snap", v) end)

    UI.Button(dialog, "Preview the slide", x, -336, 300, function() ns.Panel.PreviewSlide() end)
    UI.Button(dialog, "Pages", x, -366, 95, function() ns:OpenPagesOptions() end)
    UI.Button(dialog, "What's shown", x + 102, -366, 96, function() ns:OpenDisplayOptions() end)
    UI.Button(dialog, "History", x + 205, -366, 95, function() ns.History:Show() end)
    UI.Button(dialog, "Reset position", x, -396, 145, function()
        local d = ns.DEFAULTS.point
        ns:Set("edge", "auto")
        ns:SavePoint({ d[1], d[2], d[3], d[4] })
    end)
    UI.Button(dialog, "More options", x + 155, -396, 145, function() ns:OpenOptions() end)
end

function Mover:PlaceDialog()
    if not dialog then return end
    dialog:ClearAllPoints()
    local e = ns.Panel.edge
    if e == "RIGHT" then dialog:SetPoint("RIGHT", box, "LEFT", -16, 0)
    elseif e == "LEFT" then dialog:SetPoint("LEFT", box, "RIGHT", 16, 0)
    else
        -- top or bottom: beside it, on whichever side has more room
        local x = box:GetCenter()
        if x and x > UIParent:GetWidth() / 2 then dialog:SetPoint("TOPRIGHT", box, "TOPLEFT", -16, 0)
        else dialog:SetPoint("TOPLEFT", box, "TOPRIGHT", 16, 0) end
    end
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------
function Mover:Show(source)
    if not box then CreateBox() CreateDialog() end
    self.active, self.source = true, source
    ns.Panel.Refresh()
    self:Resize()
    box.look = nil
    SetLook("highlight")
    box:Show()
end

function Mover:Hide()
    if not box then return end
    self.active, self.source = false, nil
    self:Deselect()
    box:Hide()
end

function Mover:Select()
    if not self.active then return end
    self.selected = true
    SetLook("selected")
    ns.UI.Refresh(dialogRefresh)
    self:PlaceDialog()
    dialog:Show()
end

function Mover:Deselect()
    self.selected = false
    if box and box:IsShown() then SetLook("highlight") end
    if dialog then dialog:Hide() end
end

function Mover:Toggle()
    if self.active then self:Hide() else self:Show("unlock") end
end

---------------------------------------------------------------------------
-- Wiring
---------------------------------------------------------------------------
ns:On("INIT", function()
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("EditMode.Enter", function()
            if ns.db.editMode then Mover:Show("editmode") end
        end, Mover)
        EventRegistry:RegisterCallback("EditMode.Exit", function()
            if Mover.source == "editmode" then Mover:Hide() end
        end, Mover)
    end
    if EditModeManagerFrame and EditModeManagerFrame.SelectSystem and hooksecurefunc then
        hooksecurefunc(EditModeManagerFrame, "SelectSystem", function() Mover:Deselect() end)
    end
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
    ev:RegisterEvent("PLAYER_REGEN_DISABLED")
    ev:SetScript("OnEvent", function(_, event)
        if event == "EDIT_MODE_LAYOUTS_UPDATED" then
            ns.Panel.ApplyPosition()
        elseif event == "PLAYER_REGEN_DISABLED" and Mover.source == "unlock" then
            Mover:Hide()
        end
    end)
end)

ns:On("SETTINGS_CHANGED", function(key)
    if not Mover.active then return end
    if key == "scale" or key == "point" or key == "all" or key == "sections" or key == "rows"
        or key == "edge" or key == "showTab" or key == "hoverOpen" or key == "tabPosition" then
        Mover:Resize() Mover:PlaceDialog()
    end
    if Mover.selected then ns.UI.Refresh(dialogRefresh) end
end)
