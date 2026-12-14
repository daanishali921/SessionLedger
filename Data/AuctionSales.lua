-- Auction sales since login: each item sold on the auction house, what it sold for, the
-- auction house's fee, and what you got. Kept in the login totals (ns.db.login.ahSales).
--   A buyer is found: the "A buyer has been found for your auction of X." line adds the sale,
--   waiting in the mail (price not known yet).
--   You take the gold from the "Auction successful" mail: its invoice fills in the quantity,
--   the price and the fee. A sale from before you logged in is added then.
local ADDON, ns = ...
local C = ns.Collect

local AH = {}
ns.AuctionSales = AH

function AH.List()
    local login = ns.Runs.Login()
    if not login then return {} end
    login.ahSales = login.ahSales or {}
    return login.ahSales
end

-- Totals: sold (what buyers paid), fee (the auction house's cut), got (sold - fee) for the
-- sales whose gold you've taken; waiting: sales still in the mail.
function AH.Totals()
    local t = { sold = 0, fee = 0, got = 0, count = 0, waiting = 0 }
    for _, s in ipairs(AH.List()) do
        if s.pending then t.waiting = t.waiting + 1
        else
            t.count = t.count + 1
            t.sold, t.fee = t.sold + (s.sold or 0), t.fee + (s.fee or 0)
        end
    end
    t.got = t.sold - t.fee
    return t
end

function AH.BuyerFound(name)
    if not name or name == "" then return end
    table.insert(AH.List(), 1, { name = name, pending = true, t = ns.Clock(), found = true })
    ns:Fire("DATA_CHANGED")
end

-- From the mail as you take its gold: name, how many, sale price, fee; money is the mail's
-- gold, used when the client gives no invoice.
function AH.Collected(name, qty, sold, fee, money, extra)
    if not name then return end
    if not sold then -- no invoice: the gold in the mail is what's known (fee unknown)
        sold, fee = money or 0, 0
    end
    local list = AH.List()
    local entry
    for i = #list, 1, -1 do -- the oldest sale of that item still waiting
        if list[i].pending and list[i].name == name then entry = list[i] break end
    end
    if not entry then
        entry = { name = name, t = ns.Clock() }
        table.insert(list, 1, entry)
    end
    entry.pending = nil
    entry.qty, entry.sold, entry.fee = qty or 1, sold, fee or 0
    entry.got = ns.Clock()
    if extra then entry.buyer, entry.deposit, entry.noInvoice = extra.buyer, extra.deposit, extra.noInvoice end
    ns:Fire("DATA_CHANGED")
end

local SOLD = C.GlobalPattern("ERR_AUCTION_SOLD_S", "A buyer has been found for your auction of %s.")
function AH.OnSystem(msg)
    if type(msg) ~= "string" or (ns.IsSecret and ns.IsSecret(msg)) then return end
    local name = SOLD and msg:match(SOLD)
    if name then AH.BuyerFound(name) end
end

ns:On("AUCTION_SOLD", function(name, index)
    local qty, sold, fee, money
    local extra = { noInvoice = true }
    if index and GetInboxInvoiceInfo then
        local ok, kind, _, buyer, bid, _, deposit, cut, _, _, _, count = pcall(GetInboxInvoiceInfo, index)
        if ok and kind == "seller" and type(bid) == "number" then
            sold, fee, qty = bid, cut or 0, count
            extra = { buyer = buyer, deposit = deposit }
        end
    end
    if index and GetInboxHeaderInfo then
        local ok, _, _, _, _, m = pcall(GetInboxHeaderInfo, index)
        if ok then money = m end
    end
    AH.Collected(name, qty, sold, fee, money, extra)
end)

local f = CreateFrame("Frame")
pcall(f.RegisterEvent, f, "CHAT_MSG_SYSTEM")
f:SetScript("OnEvent", function(_, _, msg) AH.OnSystem(msg) end)
AH.frame = f
