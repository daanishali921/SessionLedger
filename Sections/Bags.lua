-- Bags: free space and what the grey items would sell for.
local ADDON, ns = ...

ns:RegisterSection({
    key = "bags", name = "Bags", order = 70,
    page = "character",
    lines = {
        { key = "free", name = "Free slots" },
        { key = "junk", name = "Junk value" },
    },
    Build = function()
        local free, total, junk, junkCount = ns.Bags.Status()
        local color = free <= 2 and { 1, 0.3, 0.3 } or (free <= 6 and { 1, 0.82, 0 } or { 1, 1, 1 })
        return "Bags", nil, {
            { key = "free", label = "Free slots", value = free .. " / " .. total, valueColor = color },
            { key = "junk", label = "Junk (" .. junkCount .. ")", value = ns.Money(junk) },
        }
    end,
})
