-- Drops under each total: the most valuable notable items (green or better, or worth a set
-- amount at the auction house), "+N more" for the rest, and pickpocketing.
-- One section per total: This run, Outdoors and Since login, each on its total's page.
local ADDON, ns = ...

local MUTED = { 0.6, 0.6, 0.6 }

-- The notable items in a run, session or the login, most valuable first.
function ns.NotableItems(t)
    local list = ns.Runs.Breakdown(t, "all")
    local out = {}
    for _, e in ipairs(list) do
        if (e.quality or 0) >= ns.db.notableQuality or (not e.atVendor and e.value >= ns.db.notableValue) then
            out[#out + 1] = e
        end
    end
    return out
end

local function PickpocketShown(t)
    local _, class = UnitClass("player")
    return class == "ROGUE" or (t.pickpocket or 0) > 0 or (t.lockboxes or 0) > 0
end

local function DropRow(e, showValue)
    local id = e.id
    local excluded = id and ns.db.blacklist[id]
    local link = e.link or "?"
    return {
        key = "drops", link = link,
        label = link .. (e.qty > 1 and (" |cff999999x" .. e.qty .. "|r") or ""),
        value = showValue and (ns.MoneyShort(e.value) .. (excluded and " |cff999999(vendor)|r" or "")) or nil,
        hint = excluded and "Alt-click: count it at auction value again" or "Alt-click: count it at vendor value (blacklist)",
        onClick = function()
            if not (IsAltKeyDown and IsAltKeyDown()) or not id then return end
            if excluded then ns.Prices.Unblacklist(id)
            else ns.Prices.Blacklist(id, tostring(link):match("%[(.-)%]")) end
        end,
    }
end

-- key: the section's key; get: returns the totals it lists (nil to hide it).
local function LootSection(key, name, page, order, get)
    ns:RegisterSection({
        key = key, name = name, order = order, page = page,
        lines = {
            { key = "time", name = "Notable count" },
            { key = "drops", name = "Drops" },
            { key = "value", name = "Item values" },
            { key = "more", name = "\"+N more\" line" },
            { key = "pickpocket", name = "Pickpocketed" },
            { key = "status", name = "\"Nothing notable yet\" note" },
        },
        Build = function()
            if not ns.Feed.connected then return end
            local t = get()
            if not t then return end
            local items = ns.NotableItems(t)
            local rows, listed = {}, ns.db.notableShown
            local showValue = ns:RowShown(key, "value")
            for i = 1, math.min(listed, #items) do rows[#rows + 1] = DropRow(items[i], showValue) end
            if #items > listed then
                local rest, restValue = {}, 0
                for i = listed + 1, #items do rest[#rest + 1] = items[i] restValue = restValue + items[i].value end
                local n = #items - listed
                rows[#rows + 1] = {
                    key = "more", label = "+" .. n .. " more", value = ns.MoneyShort(restValue),
                    labelColor = MUTED, valueColor = MUTED,
                    tooltip = function(tt)
                        tt:SetText("More drops")
                        ns.AddItemLines(tt, rest, 0, 0)
                    end,
                }
            end
            if #items == 0 then rows[#rows + 1] = { key = "status", label = "Nothing notable yet.", labelColor = MUTED } end
            if PickpocketShown(t) then
                local boxes = t.lockboxes or 0
                rows[#rows + 1] = {
                    key = "pickpocket", label = "Pickpocketed",
                    value = ns.Money(t.pickpocket or 0) .. (boxes > 0 and ("  |cff999999" .. boxes .. (boxes == 1 and " lockbox" or " lockboxes") .. "|r") or ""),
                }
            end
            return "Drops", #items > 0 and (#items .. " notable") or nil, rows
        end,
    })
end

-- "notable" is This run's (the key DungeonLedger used for its notable drops)
LootSection("notable", "Drops", "run", 11, function() return ns.Runs.Current() end)
LootSection("outdoorLoot", "Drops", "outdoor", 13, function() return ns.Runs.Outdoor() end)
LootSection("loginLoot", "Drops", "login", 21, function() return ns.Runs.Login() end)
