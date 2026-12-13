-- Gear: lowest and average durability, and what a full repair would cost.
-- The cost is read from each equipped item's tooltip, the way the game works it out;
-- at a vendor that can repair, the vendor's own figure is used.
local ADDON, ns = ...

local Gear = {}
ns.Gear = Gear

local SLOTS = { 1, 3, 5, 6, 7, 8, 9, 10, 16, 17, 18 }
local cost, lowest, average = 0, 100, 100
local scanner

local function SlotCost(slot)
    if C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
        local ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", slot)
        if ok and type(data) == "table" and data.repairCost then return data.repairCost end
    end
    if not scanner then
        scanner = CreateFrame("GameTooltip", "SessionLedgerScanTooltip", nil, "GameTooltipTemplate")
    end
    if scanner.SetOwner then scanner:SetOwner(WorldFrame, "ANCHOR_NONE") end
    local ok, _, _, repair = pcall(scanner.SetInventoryItem, scanner, "player", slot)
    if scanner.Hide then scanner:Hide() end
    return ok and tonumber(repair) or 0
end

function Gear.Refresh()
    local total, sum, n, low = 0, 0, 0, 100
    for _, slot in ipairs(SLOTS) do
        local cur, max = GetInventoryItemDurability(slot)
        if cur and max and max > 0 then
            local pct = cur / max * 100
            sum, n = sum + pct, n + 1
            if pct < low then low = pct end
            if cur < max then total = total + SlotCost(slot) end
        end
    end
    if MerchantFrame and MerchantFrame.IsShown and MerchantFrame:IsShown()
        and CanMerchantRepair and CanMerchantRepair() and GetRepairAllCost then
        local vendorCost = GetRepairAllCost()
        if vendorCost then total = vendorCost end
    end
    cost, lowest, average = total, low, n > 0 and sum / n or 100
    ns:Fire("DATA_CHANGED")
end

function Gear.RepairCost() return cost end
function Gear.Durability() return lowest, average end

local pending
local function Soon()
    if pending then return end
    pending = true
    C_Timer.After(0.5, function() pending = false Gear.Refresh() end)
end

local f = CreateFrame("Frame")
f:RegisterEvent("UPDATE_INVENTORY_DURABILITY")
f:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
f:RegisterEvent("MERCHANT_SHOW")
f:RegisterEvent("MERCHANT_CLOSED")
f:SetScript("OnEvent", Soon)
ns:On("ENTERING_WORLD", Gear.Refresh)
