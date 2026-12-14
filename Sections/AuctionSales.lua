-- Auction sales: what you've sold on the auction house since login, and the totals with the
-- auction house's fee. Its own page, offered everywhere.
local ADDON, ns = ...

local MUTED = { 0.6, 0.6, 0.6 }
local GREEN = { 0.13, 1, 0.13 }
local GOLD = { 1, 0.82, 0 }

local function ItemLabel(s)
    local link = GetItemInfo and select(2, GetItemInfo(s.name))
    local name = link and (tostring(link):match("^(|c%x+)") or "") .. s.name .. "|r" or s.name
    return name .. ((s.qty or 1) > 1 and (" |cff999999x" .. s.qty .. "|r") or ""), link
end

local function Clock(t) return t and date("%H:%M", t) or "?" end

-- One sale's details: what it sold for, the fee, what you got, and when.
function ns.SaleTooltip(tt, s)
    local L, W = { 0.8, 0.8, 0.8 }, { 1, 1, 1 }
    local function Line(a, b, c) c = c or W tt:AddDoubleLine(a, b, L[1], L[2], L[3], c[1], c[2], c[3]) end
    tt:SetText((ItemLabel(s)))
    if s.pending then
        Line("Buyer found", Clock(s.t))
        tt:AddLine("Waiting in the mail. The price and fee show once you take the gold.", MUTED[1], MUTED[2], MUTED[3], true)
        return
    end
    local qty, sold, fee = s.qty or 1, s.sold or 0, s.fee or 0
    Line("Sold for", ns.Money(sold))
    if qty > 1 then Line("   each", ns.Money(math.floor(sold / qty + 0.5)), MUTED) end
    Line("Auction house fee", ns.Money(-fee))
    if s.sold and sold > 0 then Line("   of the price", string.format("%.0f%%", fee / sold * 100), MUTED) end
    Line("You got", ns.Money(sold - fee), GOLD)
    if qty > 1 then Line("   each", ns.Money(math.floor((sold - fee) / qty + 0.5)), MUTED) end
    if (s.deposit or 0) > 0 then Line("Deposit back", ns.Money(s.deposit), MUTED) end
    tt:AddLine(" ")
    if s.found then Line("Buyer found", Clock(s.t), MUTED)
    else Line("Sold", "before this login", MUTED) end
    Line("Gold taken", Clock(s.got), MUTED)
    if s.buyer and s.buyer ~= "" then Line("Buyer", s.buyer, MUTED) end
    if s.noInvoice then tt:AddLine("The mail had no invoice: this is the gold it held, fee unknown.", MUTED[1], MUTED[2], MUTED[3], true) end
end

ns:RegisterSection({
    key = "ahSales", name = "Auction sales", order = 25, page = "ahsales",
    lines = {
        { key = "sale", name = "Sales" },
        { key = "sold", name = "Sold for" },
        { key = "fee", name = "Auction house fee" },
        { key = "got", name = "You got" },
    },
    Build = function()
        if not ns.Runs.Login() then return end
        local list = ns.AuctionSales.List()
        local t = ns.AuctionSales.Totals()
        local rows = {}
        for _, s in ipairs(list) do
            local label = ItemLabel(s)
            rows[#rows + 1] = {
                key = "sale", label = label,
                tooltip = function(tt) ns.SaleTooltip(tt, s) end,
                value = s.pending and "in mail" or ns.MoneyShort((s.sold or 0) - (s.fee or 0)),
                valueColor = s.pending and MUTED or GREEN,
            }
        end
        if #list == 0 then
            rows[#rows + 1] = { key = "sale", label = "Nothing sold yet.", labelColor = MUTED }
        else
            rows[#rows + 1] = { key = "sold", label = "Sold for", value = ns.Money(t.sold) }
            rows[#rows + 1] = { key = "fee", label = "Auction house fee", value = ns.Money(-t.fee), labelColor = MUTED }
            rows[#rows + 1] = { key = "got", label = "You got", value = ns.Money(t.got), labelColor = GOLD, valueColor = GOLD }
        end
        local n = t.count + t.waiting
        return "Auction sales", n > 0 and (n .. (n == 1 and " sale" or " sales")) or nil, rows
    end,
})
