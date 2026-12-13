-- Shared by the collectors: which windows are open (vendor, mailbox, auction house...),
-- item details for an event, chat-line patterns made from the game's own strings, and the
-- kill/target memory that tells a corpse's name from its GUID.
local ADDON, ns = ...

local C = {}
ns.Collect = C

---------------------------------------------------------------------------
-- Open windows: what a change of gold or bags was for
---------------------------------------------------------------------------
local open = {}   -- [context] = GetTime() opened
local npc = {}    -- [context] = the NPC's name
local closedAt = {}
local WINDOWS = {
    MERCHANT_SHOW = { "merchant", true }, MERCHANT_CLOSED = { "merchant", false },
    MAIL_SHOW = { "mail", true }, MAIL_CLOSED = { "mail", false },
    AUCTION_HOUSE_SHOW = { "auction", true }, AUCTION_HOUSE_CLOSED = { "auction", false },
    TRAINER_SHOW = { "trainer", true }, TRAINER_CLOSED = { "trainer", false },
    TAXIMAP_OPENED = { "taxi", true }, TAXIMAP_CLOSED = { "taxi", false },
    TRADE_SHOW = { "trade", true }, TRADE_CLOSED = { "trade", false },
    BANKFRAME_OPENED = { "bank", true }, BANKFRAME_CLOSED = { "bank", false },
    TRADE_SKILL_SHOW = { "craft", true }, TRADE_SKILL_CLOSE = { "craft", false },
    CRAFT_SHOW = { "craft", true }, CRAFT_CLOSE = { "craft", false },
    LOOT_OPENED = { "loot", true }, LOOT_CLOSED = { "loot", false },
    QUEST_COMPLETE = { "quest", true }, QUEST_FINISHED = { "quest", false },
}
local GRACE = 1.5 -- gold or bag changes can arrive just after a window closes

function C.IsOpen(context)
    if open[context] then return true end
    return closedAt[context] ~= nil and GetTime() - closedAt[context] <= GRACE
end

function C.NPC(context) return npc[context] end

-- The window a change of gold most likely belongs to, or nil.
function C.Context()
    for _, c in ipairs({ "trade", "taxi", "trainer", "auction", "mail", "merchant", "quest", "loot", "craft", "bank" }) do
        if C.IsOpen(c) then return c end
    end
end

local wf = CreateFrame("Frame")
for event in pairs(WINDOWS) do pcall(wf.RegisterEvent, wf, event) end
wf:SetScript("OnEvent", function(_, event)
    local w = WINDOWS[event]
    if not w then return end
    if w[2] then
        open[w[1]] = GetTime()
        closedAt[w[1]] = nil
        npc[w[1]] = UnitName and (UnitName("npc") or UnitName("target")) or nil
    else
        if open[w[1]] then closedAt[w[1]] = GetTime() end
        open[w[1]] = nil
    end
    ns:Fire("COLLECT_WINDOW", w[1], w[2])
end)
C.windowFrame = wf -- for tests

---------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------
local function ItemInfo(item)
    if C_Item and C_Item.GetItemInfo then return C_Item.GetItemInfo(item) end
    if GetItemInfo then return GetItemInfo(item) end
end
C.ItemInfo = ItemInfo

-- Fields for an item in an event: name, id, quality, count, and value of one at vendor
-- and (with TSM) at auction.
function C.ItemFields(link, count, fields)
    fields = fields or {}
    local name, _, quality, _, _, _, _, _, _, _, vendor, classID = ItemInfo(link)
    fields.item = name or tostring(link):match("%[(.-)%]") or tostring(link)
    fields.iid = ns.Prices.ItemID(link) or (type(link) == "number" and link) or nil
    fields.q = quality
    fields.n = count or 1
    fields.v = vendor or 0
    fields.av = ns.Prices.Auction(link) or nil
    fields.ic = classID
    return fields
end

-- What one of an item is worth: auction value when TSM has one, else vendor.
function C.Worth(link) return ns.Prices.Worth(link) end

-- An item's value in an event (all of them, auction value where known).
function C.EventWorth(e)
    local each = e.v or 0
    if e.av and e.av > each and ns.Prices.CountsAtAuction(e.iid, e.q) then each = e.av end
    return each * (e.n or 1)
end

---------------------------------------------------------------------------
-- Chat lines: patterns from the game's own strings ("You create: %s." -> "^You create: (.+)%.$")
---------------------------------------------------------------------------
function C.Pattern(fmt)
    if type(fmt) ~= "string" then return nil end
    local s = fmt:gsub("%%%d?%$?s", "\1"):gsub("%%%d?%$?d", "\2")
    s = s:gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0")
    return "^" .. s:gsub("\1", "(.+)"):gsub("\2", "(%%d+)") .. "$"
end

-- A pattern for a global string, with an English fallback.
function C.GlobalPattern(name, fallback)
    return C.Pattern(_G[name] or fallback)
end

---------------------------------------------------------------------------
-- Units by GUID: names and levels seen, so a corpse or a killer has a name and level
---------------------------------------------------------------------------
local seen = {}   -- [guid] = { name, level, class, race }
local SEEN_MAX = 400
local seenCount = 0

function C.Remember(guid, name, level)
    if not guid then return end
    local s = seen[guid]
    if not s then
        seenCount = seenCount + 1
        if seenCount > SEEN_MAX then seen, seenCount = {}, 1 end
        s = {}
        seen[guid] = s
    end
    if name then s.name = name end
    if level and level > 0 then s.level = level end
end

function C.Seen(guid) return guid and seen[guid] end

local function RememberUnit(unit)
    if not (UnitExists and UnitExists(unit)) then return end
    local guid = UnitGUID(unit)
    if not guid or ns.IsSecret(guid) then return end
    C.Remember(guid, UnitName(unit), UnitLevel(unit))
end
C.RememberUnit = RememberUnit

local uf = CreateFrame("Frame")
uf:RegisterEvent("PLAYER_TARGET_CHANGED")
uf:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
pcall(uf.RegisterEvent, uf, "NAME_PLATE_UNIT_ADDED")
uf:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_TARGET_CHANGED" then RememberUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then RememberUnit("mouseover")
    elseif unit then RememberUnit(unit) end
end)

-- "Creature", "Player", "GameObject", "Item", "Pet"... from a GUID.
function C.GUIDType(guid)
    if type(guid) ~= "string" or ns.IsSecret(guid) then return nil end
    return guid:match("^(%a+)")
end

-- Class, race and realm of a player from a GUID (nil if unknown).
function C.PlayerInfo(guid)
    if not (GetPlayerInfoByGUID and guid) then return end
    local ok, _, class, _, race, _, name, realm = pcall(GetPlayerInfoByGUID, guid)
    if ok then return class, race, name, realm end
end

-- Copper as "12g 34s 5c" for event text (a loss in red).
function C.Money(c)
    if not c then return nil end
    return ns.Money(c)
end

function C.Signed(c)
    if not c then return nil end
    if c >= 0 then return "|cff40e040+|r" .. ns.Money(c) end
    return ns.Money(c) -- ns.Money draws the red minus
end

function C.Q(name, quality)
    if not name then return "?" end
    local hex = ITEM_QUALITY_COLORS and quality and ITEM_QUALITY_COLORS[quality] and ITEM_QUALITY_COLORS[quality].hex
    return (hex or "|cffffffff") .. "[" .. name .. "]|r"
end

function C.Count(n) return (n and n > 1) and (" x" .. n) or "" end
