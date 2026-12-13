-- Lua errors: recorded quietly in the log (the first few of each kind per session), so if
-- something breaks mid-dungeon it can be looked at afterwards. The game's own error
-- handling still runs as before.
local ADDON, ns = ...
local Log = ns.Log

local seen = {}       -- [message] = times this session
local PER_KIND = 3    -- the same error repeating (every frame) is logged only this often

local function Record(msg)
    msg = tostring(msg or "?"):sub(1, 240)
    local n = (seen[msg] or 0) + 1
    seen[msg] = n
    if n <= PER_KIND then Log.Add("error", { note = msg, n = n }) end
end
ns.Collect.RecordError = Record

ns:On("INIT", function()
    if not (geterrorhandler and seterrorhandler) then return end
    local previous = geterrorhandler()
    seterrorhandler(function(msg, ...)
        pcall(Record, msg)
        if previous then return previous(msg, ...) end
    end)
end)
ns:On("LOG_SESSION_STARTED", function() seen = {} end)

Log.Kind({ key = "error", cat = "Other",
    Text = function(e) return "|cffff5050Lua error|r " .. (e.note or ""), (e.n or 1) >= PER_KIND and "|cff999999(repeating)|r" or nil end,
})
