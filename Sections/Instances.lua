-- Instances this hour, against the hourly entry limit.
local ADDON, ns = ...

ns:RegisterSection({
    key = "instances", name = "Instances this hour", order = 50,
    page = "character",
    lines = {
        { key = "entered", name = "Entered / limit" },
        { key = "nextFree", name = "When the next frees up" },
    },
    Build = function()
        local used, limit, nextFree = ns.Lockouts.Status()
        local color = used >= limit and { 1, 0.3, 0.3 } or (used >= limit - 1 and { 1, 0.82, 0 } or { 0.4, 1, 0.4 })
        local rows = {
            { key = "entered", label = "Entered", value = used .. " / " .. limit, valueColor = color,
              tooltip = function(tt)
                  tt:SetText("Instances this hour")
                  tt:AddLine("WoW: Forever allows " .. limit .. " instance entries an hour. Going back into the same instance doesn't count again; a reset does.", 1, 1, 1, true)
                  tt:AddLine(ns.db.lockoutScope == "account" and "Counting every character on this account." or "Counting this character only.", 0.8, 0.8, 0.8, true)
              end },
        }
        if nextFree then
            rows[#rows + 1] = { key = "nextFree", label = used >= limit and "Next entry in" or "Oldest frees up in", value = ns.Duration(nextFree) }
        end
        return "Instances this hour", nil, rows
    end,
})
