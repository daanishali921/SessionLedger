-- Feed: listens to Looti by D, which counts every item and coin exactly once,
-- and passes them on as ITEM_LOOTED (link, quantity) and MONEY_LOOTED (copper, source).
-- source is "loot", "pickpocket" or "mail". Without Looti by D the loot sections say so.
local ADDON, ns = ...

local Feed = {}
ns.Feed = Feed
Feed.connected = false

ns:On("INIT", function()
    if type(LootiByD) ~= "table" or type(LootiByD.RegisterCallback) ~= "function" then return end
    Feed.connected = true
    LootiByD.RegisterCallback(function(event, a, b, c)
        if event == "ITEM" then
            -- only real loot; items bought, crafted or handed out by quests don't count
            if c == "loot" then ns:Fire("ITEM_LOOTED", a, b or 1) end
        elseif event == "MONEY" then
            local source = b
            if source == "loot" and ns.Pickpocket.IsActive() then source = "pickpocket" end
            ns:Fire("MONEY_LOOTED", a, source)
        end
    end)
end)
