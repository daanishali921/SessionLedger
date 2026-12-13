-- Lockouts: counts instance entries against WoW Forever's hourly limit
-- (5 per hour since the Nov 20, 2026 hotfix; the number and whether it's per
-- character or per account are settings, since Blizzard hasn't confirmed the latter).
-- An entry counts when you go into a different dungeon, the same one after a reset,
-- or the same one after half an hour away (the old instance is gone by then).
local ADDON, ns = ...

local Lockouts = {}
ns.Lockouts = Lockouts

Lockouts.WINDOW = 3600       -- the limit is per rolling hour
Lockouts.EXPIRE = 30 * 60    -- an empty instance closes after about this long

local function Mine(entry)
    return ns.db.lockoutScope ~= "character" or entry.who == ns:PlayerKey()
end

local function Prune()
    local now, keep = ns.Clock(), {}
    for _, e in ipairs(ns.account.entries) do
        if now - e.at < Lockouts.WINDOW then keep[#keep + 1] = e end
    end
    ns.account.entries = keep
end

-- Entries in the last hour that count for you, oldest first.
function Lockouts.Recent()
    Prune()
    local out = {}
    for _, e in ipairs(ns.account.entries) do
        if Mine(e) then out[#out + 1] = e end
    end
    table.sort(out, function(a, b) return a.at < b.at end)
    return out
end

-- used, limit, and seconds until the oldest entry drops off (nil if none)
function Lockouts.Status()
    local recent = Lockouts.Recent()
    local nextFree
    if #recent > 0 then nextFree = math.max(0, recent[1].at + Lockouts.WINDOW - ns.Clock()) end
    return #recent, ns.db.lockoutLimit, nextFree
end

function Lockouts.Record()
    table.insert(ns.account.entries, { at = ns.Clock(), who = ns:PlayerKey() })
    ns:Fire("DATA_CHANGED")
end

ns:On("INSTANCE_ENTERED", function(mapID)
    local last = ns.db.lastInstance
    local reset = ns.account.resets[ns:PlayerKey()]
    local fresh = not last or last.mapID ~= mapID
        or (reset and last.leftAt and reset >= last.leftAt)
        or (last.leftAt and ns.Clock() - last.leftAt >= Lockouts.EXPIRE)
    if fresh then Lockouts.Record() end
    ns.db.lastInstance = { mapID = mapID }
end)

ns:On("INSTANCE_LEFT", function(mapID)
    ns.db.lastInstance = { mapID = mapID, leftAt = ns.Clock() }
end)

-- "Deadmines has been reset." -> the next entry is a new instance
local function ResetPattern()
    local fmt = INSTANCE_RESET_SUCCESS or "%s has been reset."
    local escaped = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    local pattern = escaped:gsub("%%s", ".+")
    return "^" .. pattern .. "$"
end

local f = CreateFrame("Frame")
f:RegisterEvent("CHAT_MSG_SYSTEM")
f:SetScript("OnEvent", function(_, _, message)
    if ns.db and type(message) == "string" and message:match(ResetPattern()) then
        ns.account.resets[ns:PlayerKey()] = ns.Clock()
        ns:Fire("INSTANCE_RESET")
        ns:Fire("DATA_CHANGED")
    end
end)
