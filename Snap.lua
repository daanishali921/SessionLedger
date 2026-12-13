-- Snap: Edit Mode-style magnetism for the SessionLedger mover (shared with ProgressionToast).
-- A port of Blizzard's EditModeMagnetismManager rules (screen edges/centre, grid lines, other
-- Edit Mode elements, corner-to-corner), done in our own code. Blizzard's frames are only read
-- (their position and the Snap/Grid settings), never changed, so nothing gets tainted.
local ADDON, ns = ...

local Snap = {}
ns.Snap = Snap

Snap.RANGE = 8 -- screen pixels, same as Blizzard's magnetismRange

---------------------------------------------------------------------------
-- Reading the world (all rects in UIParent units: l, r, b, t)
---------------------------------------------------------------------------
function Snap.Rect(frame)
    if not frame or not frame.GetRect then return end
    local l, b, w, h = frame:GetRect()
    if not l then return end
    local k = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return { l = l * k, r = (l + w) * k, b = b * k, t = (b + h) * k }
end

-- Is snapping on right now? In Edit Mode it follows Edit Mode's own Snap checkbox.
function Snap:IsActive(source)
    if not ns.db.snap then return false end
    if IsShiftKeyDown and IsShiftKeyDown() then return false end -- hold Shift to place freely
    if source == "editmode" then
        local mgr = EditModeManagerFrame
        if mgr and mgr.IsSnapEnabled then
            local ok, on = pcall(mgr.IsSnapEnabled, mgr)
            if ok then return on and true or false end
        end
    end
    return true
end

-- Grid spacing when Edit Mode's grid is showing, else nil.
function Snap:GridSpacing(source)
    if source ~= "editmode" then return end
    local grid = EditModeManagerFrame and EditModeManagerFrame.Grid
    if grid and grid.IsShown and grid:IsShown() and type(grid.gridSpacing) == "number" and grid.gridSpacing > 0 then
        return grid.gridSpacing
    end
end

-- The Edit Mode elements you can snap to (the ones Edit Mode itself would use), as rects.
function Snap:Targets(source, exclude)
    local out = {}
    if source ~= "editmode" then return out end
    local mm = EditModeMagnetismManager
    if not (mm and type(mm.magneticFrames) == "table") then return out end
    for frame in pairs(mm.magneticFrames) do
        if type(frame) == "table" and frame ~= exclude and frame.IsVisible and frame:IsVisible() then
            local rect = Snap.Rect(frame.Selection or frame)
            if rect then table.insert(out, rect) end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- The math (pure: easy to test)
--   me       = rect being moved
--   targets  = rects of other elements
--   W, H     = screen size, spacing = grid spacing or nil, range = snap distance (UIParent units)
-- returns dx, dy (move me by this) and guides = { {x=...} or {y=...}, ... } for preview lines
---------------------------------------------------------------------------
local abs, floor, huge = math.abs, math.floor, math.huge

function Snap.Compute(me, targets, W, H, spacing, range)
    local cx, cy = (me.l + me.r) / 2, (me.b + me.t) / 2
    local best, nearFrame = {}, {}

    local function consider(axis, src, dst, kind, frame)
        local d = abs(dst - src)
        if d > range then return end
        if frame and (not nearFrame[axis] or d < nearFrame[axis].dist) then
            nearFrame[axis] = { dist = d, frame = frame }
        end
        local cur = best[axis]
        if not cur or d < cur.dist then
            best[axis] = { dist = d, delta = dst - src, line = dst, kind = kind, frame = frame }
        end
    end

    -- screen: sides, centre, and our sides against the centre lines
    consider("x", me.l, 0, "screen")      consider("x", me.r, W, "screen")
    consider("x", cx, W / 2, "screen")    consider("x", me.l, W / 2, "screen")    consider("x", me.r, W / 2, "screen")
    consider("y", me.b, 0, "screen")      consider("y", me.t, H, "screen")
    consider("y", cy, H / 2, "screen")    consider("y", me.b, H / 2, "screen")    consider("y", me.t, H / 2, "screen")

    -- grid lines (only those within range of our sides/centre matter)
    if spacing then
        for _, src in ipairs({ me.l, me.r, cx }) do
            local k = floor((src - W / 2) / spacing + 0.5)
            consider("x", src, W / 2 + k * spacing, "grid")
        end
        for _, src in ipairs({ me.b, me.t, cy }) do
            local k = floor((src - H / 2) / spacing + 0.5)
            consider("y", src, H / 2 + k * spacing, "grid")
        end
    end

    -- other elements: butt our edge against the facing edge, if we overlap on the other axis
    for _, f in ipairs(targets) do
        if me.t >= f.b and me.b <= f.t then
            if f.r < me.l then consider("x", me.l, f.r, "frame", f)
            elseif f.l > me.r then consider("x", me.r, f.l, "frame", f) end
        end
        if me.r >= f.l and me.l <= f.r then
            if f.t < me.b then consider("y", me.b, f.t, "frame", f)
            elseif f.b > me.t then consider("y", me.t, f.b, "frame", f) end
        end
    end

    -- corners: line our corner up with a neighbour's corner (not diagonally), preferred when in range
    local corner
    local cornerRange2 = range * range * 2
    for _, axis in ipairs({ "x", "y" }) do
        local f = nearFrame[axis] and nearFrame[axis].frame
        if f then
            local mine = { TL = { me.l, me.t }, TR = { me.r, me.t }, BL = { me.l, me.b }, BR = { me.r, me.b } }
            local theirs = { TL = { f.l, f.t }, TR = { f.r, f.t }, BL = { f.l, f.b }, BR = { f.r, f.b } }
            local diagonal = { TL = "BR", TR = "BL", BL = "TR", BR = "TL" }
            for mk, mp in pairs(mine) do
                for tk, tp in pairs(theirs) do
                    if diagonal[mk] ~= tk then
                        local dx, dy = tp[1] - mp[1], tp[2] - mp[2]
                        local d2 = dx * dx + dy * dy
                        if d2 <= cornerRange2 and (not corner or d2 < corner.d2) then
                            corner = { d2 = d2, dx = dx, dy = dy, x = tp[1], y = tp[2] }
                        end
                    end
                end
            end
        end
    end

    if corner then
        return corner.dx, corner.dy, { { x = corner.x }, { y = corner.y } }
    end
    local bx, by = best.x, best.y
    if bx and by and bx.kind ~= "frame" and by.kind ~= "frame" then
        return bx.delta, by.delta, { { x = bx.line }, { y = by.line } } -- double snap to screen/grid
    end
    if bx and (not by or bx.dist < by.dist) then return bx.delta, 0, { { x = bx.line } } end
    if by then return 0, by.delta, { { y = by.line } } end
    return 0, 0, {}
end

---------------------------------------------------------------------------
-- In-game glue
---------------------------------------------------------------------------
-- Rect of what's being placed (the popups' footprint, i.e. the mover box minus its padding).
local function PlacedRect(box)
    local r = Snap.Rect(box)
    if not r then return end
    local pad = 4 * box:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return { l = r.l + pad, r = r.r - pad, b = r.b + pad, t = r.t - pad }
end

function Snap:Solve(box, source)
    if not self:IsActive(source) then return 0, 0, {} end
    local me = PlacedRect(box)
    if not me then return 0, 0, {} end
    local range = Snap.RANGE / UIParent:GetEffectiveScale()
    return Snap.Compute(me, self:Targets(source, box), UIParent:GetWidth(), UIParent:GetHeight(),
        self:GridSpacing(source), range)
end

-- Red preview lines, like Edit Mode's.
local overlay, lines = nil, {}
local function Line(i)
    if not lines[i] then
        lines[i] = overlay:CreateTexture(nil, "OVERLAY")
        lines[i]:SetColorTexture(1, 0, 0, 1)
    end
    return lines[i]
end

function Snap:ShowGuides(guides)
    if not overlay then
        overlay = CreateFrame("Frame", nil, UIParent)
        overlay:SetAllPoints()
        overlay:SetFrameStrata("FULLSCREEN_DIALOG")
    end
    local thick = 1.5
    if PixelUtil and PixelUtil.GetNearestPixelSize then
        thick = PixelUtil.GetNearestPixelSize(1.5, overlay:GetEffectiveScale(), 1)
    end
    for i, g in ipairs(guides) do
        local t = Line(i)
        t:ClearAllPoints()
        if g.x then
            t:SetPoint("TOPLEFT", UIParent, "TOPLEFT", g.x - thick / 2, 0)
            t:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", g.x - thick / 2, 0)
            t:SetWidth(thick)
        else
            t:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, g.y - thick / 2)
            t:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", 0, g.y - thick / 2)
            t:SetHeight(thick)
        end
        t:Show()
    end
    for i = #guides + 1, #lines do lines[i]:Hide() end
    overlay:Show()
end

function Snap:HideGuides()
    for _, t in ipairs(lines) do t:Hide() end
end
