-- Pickpocket: knows when the loot window is a rogue's pickpocket rather than a corpse.
-- Only a Pick Pocket cast counts: looking at the target can't tell, since in a dungeon
-- you often loot a corpse while already targeting the next living mob.
local ADDON, ns = ...

local Pickpocket = {}
ns.Pickpocket = Pickpocket

local PICK_POCKET = 921   -- spell ID
local CAST_WINDOW = 2     -- the loot window opens right after the cast
local GRACE = 1.0         -- coins can be reported just after the window closes

local open, closedAt, castAt = false, nil, nil

local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    if GetSpellInfo then return (GetSpellInfo(id)) end
end

-- By ID, or by name in case the client uses another ID for the same spell.
function Pickpocket.IsPickPocket(spellID)
    if spellID == PICK_POCKET then return true end
    local name = SpellName(PICK_POCKET)
    return name ~= nil and SpellName(spellID) == name
end

function Pickpocket.IsActive()
    if open then return true end
    return closedAt ~= nil and ns.Now() - closedAt <= GRACE
end

local f = CreateFrame("Frame")
f:RegisterEvent("LOOT_OPENED")
f:RegisterEvent("LOOT_CLOSED")
f:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
f:SetScript("OnEvent", function(_, event, unit, _, spellID)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if unit == "player" and Pickpocket.IsPickPocket(spellID) then castAt = ns.Now() end
    elseif event == "LOOT_OPENED" then
        open = castAt ~= nil and ns.Now() - castAt <= CAST_WINDOW
        castAt = nil
        closedAt = nil
    elseif event == "LOOT_CLOSED" then
        if open then closedAt = ns.Now() end
        open = false
    end
end)
