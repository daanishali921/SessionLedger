-- Prices: vendor price from the game, auction value from TSM when it's installed.
local ADDON, ns = ...

local Prices = {}
ns.Prices = Prices

local function ItemInfo(link)
    if C_Item and C_Item.GetItemInfo then return C_Item.GetItemInfo(link) end
    if GetItemInfo then return GetItemInfo(link) end
end

-- Vendor price of one, in copper (0 if it can't be sold).
function Prices.Vendor(link)
    return select(11, ItemInfo(link)) or 0
end

-- Rarity: 0 grey, 1 white, 2 green, 3 blue, 4 purple.
function Prices.Quality(link)
    return select(3, ItemInfo(link)) or 1
end

function Prices.ItemID(link)
    return tonumber(tostring(link):match("item:(%d+)"))
end

-- Is TSM there with a public price API we can use?
function Prices.HasTSM()
    return ns.db.useTSM and type(TSM_API) == "table" and type(TSM_API.GetCustomPriceValue) == "function"
end

-- Auction value of one from TSM's chosen price source, or nil when TSM has none.
function Prices.Auction(link)
    if not Prices.HasTSM() then return nil end
    local ok, itemString = pcall(TSM_API.ToItemString, link)
    if not ok or not itemString then return nil end
    local ok2, value = pcall(TSM_API.GetCustomPriceValue, ns.db.priceSource, itemString)
    if ok2 and type(value) == "number" and value > 0 then return value end
    return nil
end

-- One of an item at a TSM price source ("DBMinBuyout"...), or nil.
function Prices.TSMValue(source, itemID)
    if not (Prices.HasTSM() and itemID and source) then return nil end
    local ok, value = pcall(TSM_API.GetCustomPriceValue, source, "i:" .. itemID)
    if ok and type(value) == "number" and value > 0 then return value end
    return nil
end

-- The "lowest buyout" rule: does TSM's price (lowest buyout by default) beat the vendor price
-- by more than the margin (5 silver by default)? Within the margin, vendor it.
function Prices.ClearsVendor(itemID)
    local check = Prices.TSMValue(ns.db.auctionCheckSource or "DBMinBuyout", itemID)
    if not check then return false end
    local vendor = select(11, ItemInfo(itemID)) or 0
    return check - vendor > (ns.db.auctionMargin or 0)
end

-- The auction value one of an item counts at in the totals: the Price setting (the value
-- stored when it was looted), except under the lowest-buyout rule, where it's the price
-- the rule compares with vendor (lowest buyout by default), when TSM has one.
function Prices.CountedValue(itemID, stored)
    if ns.db.auctionOnlySold == "minbuyout" then
        return Prices.TSMValue(ns.db.auctionCheckSource or "DBMinBuyout", itemID) or stored
    end
    return stored
end

-- Does this item count at auction value in the auction total? Rarities switched off
-- and blacklisted items count at vendor value instead, and then the rule chosen in
-- Options > Auction value: items you've sold there (in 30 days, or ever), items whose
-- lowest buyout beats vendor by more than a margin, or every item.
function Prices.CountsAtAuction(itemID, quality)
    if itemID and ns.db.blacklist[itemID] then return false end
    if ns.db.auctionRarity[quality or 1] == false then return false end
    if ns.db.auctionOnlySold == "minbuyout" then return Prices.ClearsVendor(itemID) end
    if ns.Sales and not ns.Sales.Allows(itemID) then return false end
    return true
end

-- What one of an item is really worth to you: auction value when it counts at auction
-- (and that's higher), else vendor value.
function Prices.Worth(link)
    local vendor = Prices.Vendor(link)
    local id = Prices.ItemID(link)
    if Prices.CountsAtAuction(id, Prices.Quality(link)) then
        local auction = Prices.Auction(link)
        if auction then auction = Prices.CountedValue(id, auction) end
        if auction and auction > vendor then return auction end
    end
    return vendor
end

function Prices.Blacklist(itemID, name)
    if not itemID then return end
    ns.db.blacklist[itemID] = name or ("item " .. itemID)
    ns:Fire("SETTINGS_CHANGED", "blacklist")
end

function Prices.Unblacklist(itemID)
    ns.db.blacklist[itemID] = nil
    ns:Fire("SETTINGS_CHANGED", "blacklist")
end

-- An item ID from a link, "item:123", a plain number, or a name TSM/the client knows.
function Prices.ParseItem(text)
    text = tostring(text or "")
    local id = tonumber(text:match("item:(%d+)")) or tonumber(text:match("^%s*(%d+)%s*$"))
    if id then return id, (text:match("%[(.-)%]")) end
    local name = text:match("%[(.-)%]") or text:match("^%s*(.-)%s*$")
    if name ~= "" then
        local link = select(2, (C_Item and C_Item.GetItemInfo or GetItemInfo)(name))
        if link then return Prices.ItemID(link), name end
    end
end

-- The price sources offered in the settings; only those TSM accepts are shown.
Prices.SOURCES = {
    { value = "DBMarket",      text = "Market value" },
    { value = "DBMinBuyout",   text = "Lowest buyout" },
    { value = "DBRecent",      text = "Recent value" },
    { value = "DBHistorical",  text = "Historical value" },
    { value = "DBRegionMarketAvg", text = "Region market" },
}

function Prices.ValidSources()
    local out = {}
    for _, s in ipairs(Prices.SOURCES) do
        local ok, valid = true, true
        if type(TSM_API) == "table" and TSM_API.IsCustomPriceValid then
            ok, valid = pcall(TSM_API.IsCustomPriceValid, s.value)
        end
        if ok and valid then out[#out + 1] = s end
    end
    if #out == 0 then out[1] = Prices.SOURCES[1] end
    return out
end
