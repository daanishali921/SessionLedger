-- Bags: free slots and what your grey items would sell for.
local ADDON, ns = ...

local Bags = {}
ns.Bags = Bags

local free, total, junk, junkCount = 0, 0, 0, 0

local C = C_Container or {}
local NumSlots = C.GetContainerNumSlots or GetContainerNumSlots
local NumFree = C.GetContainerNumFreeSlots or GetContainerNumFreeSlots

local function SlotInfo(bag, slot)
    if C.GetContainerItemInfo then
        local info = C.GetContainerItemInfo(bag, slot)
        if info then return info.quality, info.stackCount, info.hyperlink, info.hasNoValue end
        return
    end
    local _, count, _, quality, _, _, link, _, noValue = GetContainerItemInfo(bag, slot)
    return quality, count, link, noValue
end

function Bags.Refresh()
    local f, t, j, jc = 0, 0, 0, 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local slots = NumSlots and NumSlots(bag) or 0
        local freeSlots, bagType = 0, 0
        if NumFree then freeSlots, bagType = NumFree(bag) end
        if (bagType or 0) == 0 then -- ammo, soul and profession bags don't hold loot
            t, f = t + slots, f + (freeSlots or 0)
        end
        for slot = 1, slots do
            local quality, count, link, noValue = SlotInfo(bag, slot)
            if quality == 0 and link and not noValue then
                j = j + ns.Prices.Vendor(link) * (count or 1)
                jc = jc + 1
            end
        end
    end
    free, total, junk, junkCount = f, t, j, jc
    ns:Fire("DATA_CHANGED")
end

function Bags.Status() return free, total, junk, junkCount end

local pending
local f = CreateFrame("Frame")
f:RegisterEvent("BAG_UPDATE_DELAYED")
f:SetScript("OnEvent", function()
    if pending then return end
    pending = true
    C_Timer.After(0.3, function() pending = false Bags.Refresh() end)
end)
ns:On("ENTERING_WORLD", Bags.Refresh)
