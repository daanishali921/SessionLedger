-- Sales: which items you've actually sold on the auction house, and when. With the
-- "items you've sold" rule on (Options > Auction value), an item counts at auction value
-- only if you've sold it there (in the last 30 days, or ever); otherwise at vendor value,
-- since that's what you'd really get for it.
-- Sales come from the "Auction successful" mails you take from now on, and, to cover the
-- past, from the dated sales TSM keeps (and TSM's average sell price for "ever").
-- Saved for the account in SessionLedgerAccountDB.sales: [itemID] = time of the last sale,
-- and salesByName for sales whose item ID isn't known yet.
local ADDON, ns = ...

local Sales = {}
ns.Sales = Sales

Sales.WINDOW = 30 * 24 * 3600

local function Store()
    ns.account.sales = ns.account.sales or {}
    ns.account.salesByName = ns.account.salesByName or {}
    return ns.account.sales, ns.account.salesByName
end

local function ItemName(id)
    local info = C_Item and C_Item.GetItemInfo or GetItemInfo
    return info and (info(id)) or nil
end

function Sales.Record(itemID, name, when)
    local byID, byName = Store()
    when = when or ns.Clock()
    if itemID then
        if (byID[itemID] or 0) < when then byID[itemID] = when end
    elseif name then
        if (byName[name] or 0) < when then byName[name] = when end
    end
end

-- When an item last sold (nil if never, as far as SessionLedger knows).
function Sales.LastSold(itemID)
    local byID, byName = Store()
    local t = itemID and byID[itemID]
    local name = itemID and ItemName(itemID)
    local tn = name and byName[name]
    if tn and (not t or tn > t) then t = tn end
    return t
end

-- TSM's average sell price for the item (its own sales records, all time).
local function TSMSold(itemID)
    if not (itemID and type(TSM_API) == "table" and TSM_API.GetCustomPriceValue) then return false end
    local ok, value = pcall(TSM_API.GetCustomPriceValue, "AvgSell", "i:" .. itemID)
    return ok and type(value) == "number" and value > 0
end

-- Does the "items you've sold" rule let this item count at auction value?
function Sales.Allows(itemID)
    local mode = ns.db.auctionOnlySold or "off"
    if (mode ~= "30d" and mode ~= "ever") or not itemID then return true end
    local last = Sales.LastSold(itemID)
    if mode == "ever" then return last ~= nil or TSMSold(itemID) end
    return last ~= nil and ns.Clock() - last <= Sales.WINDOW
end

function Sales.Count()
    local byID, byName = Store()
    local n = 0
    for _ in pairs(byID) do n = n + 1 end
    for _ in pairs(byName) do n = n + 1 end
    return n
end

---------------------------------------------------------------------------
-- Past sales from TSM: its accounting keeps every sale as a line of text with a date
-- ("itemString,stackSize,quantity,price,otherPlayer,player,time,source").
---------------------------------------------------------------------------
function Sales.ImportTSM()
    local db = rawget(_G, "TradeSkillMasterDB")
    if type(db) ~= "table" then return 0 end
    local found = 0
    for key, value in pairs(db) do
        if type(key) == "string" and key:find("csvSales$") and type(value) == "string" then
            local header, cols = true, nil
            for line in value:gmatch("[^\n]+") do
                if header then
                    cols = {}
                    local i = 0
                    for name in line:gmatch("[^,]+") do i = i + 1 cols[name] = i end
                    header = false
                else
                    local fields, i = {}, 0
                    for v in (line .. ","):gmatch("(.-),") do i = i + 1 fields[i] = v end
                    local item = fields[cols.itemString or 1] or ""
                    local id = tonumber(item:match("^i:(%d+)")) or tonumber(item:match("item:(%d+)"))
                    local when = tonumber(fields[cols.time or 7])
                    local source = fields[cols.source or 8]
                    if id and when and (source == nil or source == "Auction") then
                        Sales.Record(id, nil, when)
                        found = found + 1
                    end
                end
            end
        end
    end
    return found
end

-- Mail: "Auction successful: <item>" as you take the gold
ns:On("AUCTION_SOLD", function(name)
    if not name then return end
    local link = select(2, (C_Item and C_Item.GetItemInfo or GetItemInfo)(name))
    local id = link and ns.Prices.ItemID(link)
    Sales.Record(id, not id and name or nil)
    ns:Fire("SETTINGS_CHANGED", "sales") -- totals may change
end)

ns:On("ENTERING_WORLD", function(isInitialLogin)
    if isInitialLogin or not ns.account.salesImported then
        -- TSM has loaded its saved data by now
        C_Timer.After(2, function()
            pcall(Sales.ImportTSM)
            ns.account.salesImported = ns.Clock()
        end)
    end
end)
