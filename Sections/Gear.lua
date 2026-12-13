-- Gear: durability and the cost of a full repair.
local ADDON, ns = ...

ns:RegisterSection({
    key = "gear", name = "Durability", order = 60,
    page = "character",
    lines = {
        { key = "lowest", name = "Lowest item" },
        { key = "average", name = "Average" },
        { key = "repairCost", name = "Repair cost" },
    },
    Build = function()
        local lowest, average = ns.Gear.Durability()
        local color = lowest < 20 and { 1, 0.3, 0.3 } or (lowest < 50 and { 1, 0.82, 0 } or { 1, 1, 1 })
        return "Durability", nil, {
            { key = "lowest", label = "Lowest item", value = string.format("%d%%", lowest), valueColor = color },
            { key = "average", label = "Average", value = string.format("%d%%", average) },
            { key = "repairCost", label = "Repair cost", value = ns.Money(ns.Gear.RepairCost()) },
        }
    end,
})
