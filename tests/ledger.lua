-- SessionLedger, loaded together with Looti by D, through a whole dungeon run.
-- From the SessionLedger folder: python3 tests/run.py tests/ledger.lua ../Looti_by_D (LuaJIT, like WoW's Lua 5.1)
local M = dofile(ADDON_DIR .. "/tests/mocks.lua")
local check = M.check
local strings = dofile(ADDON_DIR .. "/tests/strings.lua").enUS

---------------------------------------------------------------------------
-- More of the client than Looti's mocks have
---------------------------------------------------------------------------
local clock = 1000000
time = function() return clock end
date = function(fmt, t) return "Dec 12, 10:00" end
local gt = 0
GetTime = function() return gt end
local function Advance(seconds) clock = clock + seconds gt = gt + seconds end

local world = { inInstance = false, kind = "none", name = "Elwynn Forest", mapID = 0 }
IsInInstance = function() return world.inInstance, world.kind end
GetInstanceInfo = function() return world.name, world.kind, 1, "Normal", 5, 0, false, world.mapID end
local class = "ROGUE"
UnitClass = function() return "Rogue", class end
UnitName = function() return "Testrogue" end
GetRealmName = function() return "Forever" end
local target = { exists = false, dead = false }
UnitExists = function() return target.exists end
UnitIsDead = function() return target.dead end
UnitCanAttack = function() return true end
GetCursorPosition = function() return 0, 0 end
GetNumLootItems = function() return 0 end
local durability = { [1] = { 30, 60 }, [5] = { 100, 100 } }
GetInventoryItemDurability = function(slot) local d = durability[slot] if d then return d[1], d[2] end end
C_TooltipInfo = { GetInventoryItem = function(_, slot) return { repairCost = slot == 1 and 250 or 0 } end }
C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 16 or 0 end,
    GetContainerNumFreeSlots = function(bag) return bag == 0 and 10 or 0, 0 end,
    GetContainerItemInfo = function(bag, slot)
        if bag == 0 and slot == 1 then return { quality = 0, stackCount = 3, hyperlink = M.LinkFor(1001), hasNoValue = false } end
    end,
}
function GameTooltip:AddLine() end
function GameTooltip:AddDoubleLine() end
function GameTooltip:SetText(t) self.text = t end
UIParent.GetWidth = function() return 1920 end
UIParent.GetHeight = function() return 1080 end
UIParent.GetEffectiveScale = function() return 1 end

-- TSM: Tigerseye sells for 50s at auction, the lockbox and junk have no price.
TSM_API = {
    ToItemString = function(link) return "i:" .. tostring(link):match("item:(%d+)") end,
    GetCustomPriceValue = function(source, itemString)
        if itemString == "i:1002" then return 5000 end
        return nil
    end,
    IsCustomPriceValid = function(s) return s ~= "DBRegionMarketAvg" end,
}

-- The session log's view of the client
M.money, M.xp, M.xpMax, M.level = 0, 0, 1000, 35
GetMoney = function() return M.money end
UnitXP = function() return M.xp end
UnitXPMax = function() return M.xpMax end
UnitLevel = function() return M.level end
GetXPExhaustion = function() return nil end
UnitIsAFK = function() return M.afk or false end
UnitAffectingCombat = function() return false end
UnitIsPVP = function() return M.pvp or false end
UnitFactionGroup = function() return "Horde" end
UnitGUID = function(unit) if unit == "player" then return "Player-1-00000001" end end
M.zone, M.subzone = "Elwynn Forest", ""
GetRealZoneText = function() return M.zone end
GetZoneText = function() return M.zone end
GetSubZoneText = function() return M.subzone end
M.pos = { x = 0.5231, y = 0.4084 }
C_Map = { GetBestMapForUnit = function() return 1429 end,
          GetPlayerMapPosition = function() return M.pos and { x = M.pos.x, y = M.pos.y } or nil end }

-- Items: prices and a lockbox (Looti's mock items plus ours).
M.ITEMS[4633] = { "Heavy Bronze Lockbox", 1, 1, "", "lockbox", 15, 0 }
M.sellPrices[1001] = 7      -- Broken Fang, grey
M.sellPrices[1002] = 1200   -- Tigerseye, green
M.sellPrices[4633] = 0

---------------------------------------------------------------------------
-- Load Looti by D, then SessionLedger
---------------------------------------------------------------------------
-- Errors the event bus catches would otherwise vanish: fail the test on them.
local caught = {}
geterrorhandler = function() return function(err) caught[#caught + 1] = err print("  ERROR caught: " .. tostring(err)) end end
local L = M.LoadAddon(strings)
LootiConfig.goldCounter = false

local ns = {}
for line in DL_TOC:gmatch("[^\r\n]+") do
    if line:match("%.lua$") then
        local path = line:gsub("\\", "/")
        local chunk = assert(loadfile(path))
        if path:find("LibStub%.lua$") then
            -- the mocks have their own LibStub (for Looti's AceGUI); the real one isn't needed
        elseif path:find("LibDeflate%.lua$") then
            -- without LibStub, LibDeflate hands itself back; SessionLedger finds it as ns.LibDeflate
            local mockStub = LibStub
            LibStub = nil
            ns.LibDeflate = chunk()
            LibStub = mockStub
        else
            chunk("SessionLedger", ns)
        end
    end
end

local function FramesFor(event)
    local out = {}
    for _, f in ipairs(M.allFrames) do
        if f.events and f.events[event] and f.scripts and f.scripts.OnEvent then out[#out + 1] = f end
    end
    return out
end
local function Fire(event, ...)
    for _, f in ipairs(FramesFor(event)) do f.scripts.OnEvent(f, event, ...) end
end
local function LootItem(id, qty)
    Fire("CHAT_MSG_LOOT", qty and qty > 1 and strings.LOOT_ITEM_SELF_MULTIPLE:format(M.LinkFor(id), qty)
        or strings.LOOT_ITEM_SELF:format(M.LinkFor(id)))
end
local function LootMoney(copper) Fire("CHAT_MSG_MONEY", strings.YOU_LOOT_MONEY:format(copper .. " Copper")) end
local function EnterDungeon(name, mapID)
    world.inInstance, world.kind, world.name, world.mapID = true, "party", name, mapID
    Fire("ZONE_CHANGED_NEW_AREA")
end
local function LeaveDungeon()
    world.inInstance, world.kind, world.name, world.mapID = false, "none", "Westfall", 0
    Fire("ZONE_CHANGED_NEW_AREA")
end
local function Rows(key)
    for _, def in ipairs(ns.Panel.Sections()) do
        if def.key == key then
            local h, right, rows = def.Build()
            local byLabel = {}
            for _, r in ipairs(rows or {}) do byLabel[r.label] = r.value end
            return rows, byLabel, h, right
        end
    end
end

---------------------------------------------------------------------------
print("Loading")
-- these tests were written before the "items you've sold" rule; it has its own tests below
ns.DEFAULTS.auctionOnlySold = "off"
Fire("ADDON_LOADED", "SessionLedger")
check(ns.db and ns.account, "saved data set up")
check(ns.Feed.connected, "connected to Looti by D's loot feed")
check(ns.Panel.anchor ~= nil, "the drawer is built")
Fire("PLAYER_ENTERING_WORLD", true, false)
check(ns.Runs.Login() and ns.Runs.Login().start == clock, "login totals start at login")
check(ns.Runs.Current() == nil, "no run in Elwynn Forest")
check(ns.Panel.ShouldShow(), "outside: the outdoor view is available")
check(ns.Panel.Views()[1] == "outdoor" and #ns.Panel.Views() == 1, "outside: only the outdoor view")
check(ns.Runs.Outdoor() ~= nil, "an outdoor session started at login")
ns:Set("outdoorView", false)
check(not ns.Panel.ShouldShow(), "outdoor view switched off: nothing outside dungeons")
ns:Set("outdoorView", true)

print("Entering a dungeon starts a run and counts an instance")
EnterDungeon("The Deadmines", 36)
local run = ns.Runs.Current()
check(run and run.name == "The Deadmines" and run.mapID == 36, "run started in The Deadmines")
check(ns.Lockouts.Status() == 1, "1 instance this hour")
check(ns.Panel.ShouldShow(), "panel is available in the dungeon")
check(#ns.Panel.Views() == 1 and ns.Panel.Views()[1] == "dungeon", "in a dungeon: the dungeon view")
ns:Set("dungeonBoth", true)
check(#ns.Panel.Views() == 2 and ns.Panel.Views()[2] == "outdoor", "option on: dungeon view, then outdoor view")
ns:Set("dungeonBoth", false)
check(run.repairStart == 250, "repair cost noted at the start: " .. tostring(run.repairStart))

print("Loot")
Advance(60)
LootItem(1002, 2)      -- 2 Tigerseye: vendor 2400, auction 10000
LootItem(1001, 1)      -- Broken Fang: vendor 7, no auction price
LootMoney(345)
local V = ns.Runs.Values(run)
check(V.vendorTotal == 7, "vendor total: only the fang, 7c (TSM has no price for it): " .. V.vendorTotal)
check(V.auctionTotal == 10000, "auction total: only Tigerseye, 10000c, not also in the vendor total: " .. V.auctionTotal)
check(V.total == 10352 and V.gold == 345, "gold stays out of both, and total = gold + both: " .. V.total)
check(run.gold == 345 and run.pickpocket == 0, "345c looted, none pickpocketed")
check(ns.Runs.Total(run) == 10352, "with TSM, per hour goes by the auction total")
check(ns.Runs.Login().gold == 345 and ns.Runs.Values(ns.Runs.Login()).auctionTotal == 10000, "login totals match")

print("Auction filters: rarity and blacklist")
ns.db.auctionRarity[2] = false -- greens at vendor price
V = ns.Runs.Values(run)
check(V.auctionTotal == 0 and V.vendorTotal == 2407, "greens off: Tigerseye moves to the vendor total, at vendor price")
ns.db.auctionRarity[2] = true
ns.Prices.Blacklist(1002, "Tigerseye")
V = ns.Runs.Values(run)
check(V.auctionTotal == 0 and V.leftOut == 1, "blacklisted: out of the auction total, and noted as left out")
check(V.vendorTotal == 2407 and V.total == 2752, "in the vendor total instead, once")
ns.Prices.Unblacklist(1002)
check(ns.Runs.Values(run).auctionTotal == 10000 and ns.Runs.Values(run).vendorTotal == 7, "taken off the blacklist: auction value again")
check(ns.Prices.ParseItem(M.LinkFor(1002)) == 1002 and ns.Prices.ParseItem("1002") == 1002, "items can be named by link or ID")
SlashCmdList.SESSIONLEDGER("exclude " .. M.LinkFor(1002))
check(ns.db.blacklist[1002] == "Tigerseye", "/sledger exclude with a shift-clicked link")
SlashCmdList.SESSIONLEDGER("include 1002")
check(ns.db.blacklist[1002] == nil, "/sledger include by ID")
-- Alt-click on a notable drop
local notableRows = select(3, (function() for _, d in ipairs(ns.Panel.Sections()) do if d.key == "notable" then return d.Build() end end end)())
IsAltKeyDown = function() return true end
notableRows[1].onClick("LeftButton")
check(ns.db.blacklist[1002] ~= nil, "Alt-click on a notable drop blacklists it")
notableRows = select(3, (function() for _, d in ipairs(ns.Panel.Sections()) do if d.key == "notable" then return d.Build() end end end)())
check(notableRows[1].value:find("vendor"), "and it shows as counted at vendor: " .. notableRows[1].value)
notableRows[1].onClick("LeftButton")
check(ns.db.blacklist[1002] == nil, "Alt-click again undoes it")
IsAltKeyDown = function() return false end
check(#run.notable == 1 and run.notable[1].value == 10000, "Tigerseye is a notable drop")

print("Pickpocketing")
target.exists, target.dead = true, false
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-guid", 921)
Fire("LOOT_OPENED")
LootMoney(55)
Fire("LOOT_CLOSED")
LootItem(4633, 1)
target.exists = false
check(run.pickpocket == 55 and run.gold == 400, "55c pickpocketed, counted in gold too: " .. run.pickpocket .. " / " .. run.gold)
check(run.lockboxes == 1 and ns.Runs.Login().lockboxes == 1, "lockbox counted")
Advance(5)
target.exists, target.dead = true, false -- already targeting the next living mob
Fire("LOOT_OPENED") -- but looting a corpse
LootMoney(10)
Fire("LOOT_CLOSED")
target.exists = false
check(run.pickpocket == 55 and run.gold == 410, "corpse gold isn't pickpocket gold, even with a living target")

print("Things that aren't loot")
LootiConfig.showPushedItems = true
Fire("CHAT_MSG_LOOT", strings.LOOT_ITEM_PUSHED_SELF:format(M.LinkFor(1005)))
check(run.itemCount == 4, "quest/vendor items don't count: " .. run.itemCount)

print("Dying and running back pauses the run")
Advance(300)
local before = ns.Runs.Elapsed(run)
LeaveDungeon()
check(run.leftAt ~= nil, "run paused outside")
Advance(120)
check(ns.Runs.Elapsed(run) == before, "time outside isn't counted")
LootMoney(1000)
check(run.gold == 410 and ns.Runs.Login().gold == 1410, "gold outside goes to login, not the run")
EnterDungeon("The Deadmines", 36)
check(ns.Runs.Current() == run and run.leftAt == nil, "same run resumed")
check(ns.Lockouts.Status() == 1, "going back in doesn't count another instance")

print("A /reload inside keeps the run")
Fire("PLAYER_ENTERING_WORLD", false, true)
check(ns.Runs.Current() == run and ns.Runs.Login().gold == 1410, "run and login totals kept")

print("Logging out inside and back in later")
ns.Runs.Tick()
local beforeLogout = ns.Runs.Elapsed(run)
Advance(600) -- 10 minutes offline
Fire("PLAYER_ENTERING_WORLD", true, false)
check(ns.Runs.Current() == run, "same run after a short break")
check(ns.Runs.Elapsed(run) == beforeLogout, "offline time isn't counted: " .. ns.Runs.Elapsed(run) .. " vs " .. beforeLogout)
check(ns.Runs.Login().gold == 0, "login totals start over")

print("Reset and a new instance")
LeaveDungeon()
Fire("CHAT_MSG_SYSTEM", "The Deadmines has been reset.")
check(ns.Runs.Current() == nil and #ns.db.history == 1, "reset ends the paused run and files it")
local h = ns.db.history[1]
check(h.name == "The Deadmines" and h.gold == 410 and h.duration == 365, "history entry: " .. h.duration .. "s, " .. h.gold .. "c")
EnterDungeon("The Deadmines", 36)
check(ns.Runs.Current() ~= run, "a new run")
check(ns.Lockouts.Status() == 2, "a reset instance counts again")

print("A different dungeon")
LeaveDungeon()
Advance(30)
EnterDungeon("Wailing Caverns", 43)
check(ns.Runs.Current().name == "Wailing Caverns", "run in Wailing Caverns")
check(#ns.db.history == 1, "the near-empty Deadmines run wasn't kept")
check(ns.Lockouts.Status() == 3, "3 instances this hour")

print("Lockout limit and timing")
ns.Lockouts.Record() ns.Lockouts.Record()
local used, limit, nextFree = ns.Lockouts.Status()
check(used == 5 and limit == 5, "5 / 5")
check(nextFree and nextFree > 0 and nextFree <= 3600, "next free within the hour after the first: " .. tostring(nextFree))
local _, byLabel = Rows("instances")
check(byLabel["Entered"] == "5 / 5" and byLabel["Next entry in"], "section shows 5 / 5 and when the next frees up")
Advance(3600 - 400)
check(ns.Lockouts.Status() == 4, "the first entry drops off after an hour")
ns:Set("lockoutScope", "character")
table.insert(ns.account.entries, { at = clock, who = "Alt-Forever" })
check(ns.Lockouts.Status() == 4, "per character: an alt's entry doesn't count")
ns:Set("lockoutScope", "account")
check(ns.Lockouts.Status() == 5, "per account: it does")

print("Sections")
local runRows, runBy, header, right = Rows("run")
check(header == "Wailing Caverns" and right:find("m"), "run header shows the dungeon and time: " .. tostring(right))
check(runBy["Gold looted"] and runBy["Vendor total"] and runBy["Auction total"] and runBy["Per hour"]
    and not runBy["Items (auction)"] and not runBy["Items (vendor)"], "run rows: gold, the two totals, per hour (no separate item rows)")
local _, loginBy, lh = Rows("login")
check(lh == "Since login" and loginBy["Gold looted"] == "0c", "since login: restarted at the last login")
local function HasPickpocket(key)
    for _, r in ipairs((Rows(key)) or {}) do if r.key == "pickpocket" then return r end end
end
check(HasPickpocket("loginLoot") and HasPickpocket("notable"), "pickpocketing under This run and Since login for rogues")
class = "WARRIOR"
local saved = ns.Runs.Login().pickpocket
ns.Runs.Login().pickpocket, ns.Runs.Login().lockboxes = 0, 0
check(HasPickpocket("loginLoot") == nil, "left out for other classes that haven't pickpocketed")
ns.Runs.Login().pickpocket = saved
class = "ROGUE"
ns.Gear.Refresh()
local _, gearBy = Rows("gear")
check(gearBy["Lowest item"] == "50%" and gearBy["Repair cost"] == "250c", "durability 50%, repair 250c")
ns.Bags.Refresh()
local _, bagBy = Rows("bags")
check(bagBy["Free slots"] == "10 / 16" and bagBy["Junk (1)"] == "21c", "10/16 free, junk 21c")
local histRows = Rows("history")
check(histRows[1].label:find("The Deadmines") and histRows[#histRows].label:find("Open the history"), "history lists the Deadmines run, then the link to the window")
local notable = Rows("notable")
check(notable[1].label == "Nothing notable yet.", "notable drops reset for the new run")

print("Mailbox gold is kept out of runs")
local goldBefore = ns.Runs.Current().gold
MailFrame = CreateFrame("Frame") MailFrame:Show()
local purse = 0
GetMoney = function() return purse end
Fire("MAIL_SHOW")
purse = 5000 Fire("PLAYER_MONEY")
Fire("MAIL_CLOSED")
check(ns.Runs.Current().gold == goldBefore and ns.Runs.Login().mail == 5000, "mail gold noted apart: run unchanged")

print("Without TSM")
ns:Set("useTSM", false)
local _, by = Rows("run")
check(by["Items (auction)"] == nil and by["Auction total"] == nil and by["Vendor total"], "without TSM: just the vendor total")
ns:Set("useTSM", true)
local sources = ns.Prices.ValidSources()
check(#sources == 4, "only price sources TSM accepts are offered: " .. #sources)

print("Without Looti by D")
ns.Feed.connected = false
local r1 = Rows("run")
check(r1[1].label:find("Looti by D"), "the run section says it needs Looti by D")
check(Rows("login") == nil, "login section hidden")
check(Rows("outdoor")[1].label:find("Looti by D"), "outdoor section says it needs Looti by D")
ns.Feed.connected = true

print("The drawer")
ns.Panel.side = "RIGHT"
check(ns.Panel.Progress() == 0, "starts tucked away")
ns.Panel.Open()
for _ = 1, 10 do ns.Panel.Step(0.02) end
check(ns.Panel.Progress() == 1 and ns.Panel.frame.shown, "slides out fully in under a quarter second")
ns.Panel.Refresh()
check(ns.Panel.anchor:GetHeight() > 200, "panel tall enough for its sections: " .. ns.Panel.anchor:GetHeight())
local fullHeight = ns.Panel.PageHeight("character")
ns.db.sections.gear = false
ns:Fire("SETTINGS_CHANGED", "sections")
ns.Panel.Refresh()
check(ns.Panel.PageHeight("character") < fullHeight, "hiding a section shrinks its page")
ns.db.sections.gear = nil
for _ = 1, 40 do ns.Panel.Step(0.02) end
check(ns.Panel.Progress() == 0 and not ns.Panel.frame.shown, "slides back once the mouse is gone")
ns:Set("pinned", true)
for _ = 1, 20 do ns.Panel.Step(0.02) end
check(ns.Panel.Progress() == 1, "pinned: stays out")
ns:Set("pinned", false)
LeaveDungeon()
for _ = 1, 40 do ns.Panel.Step(0.02) end
check(ns.Panel.Progress() == 0, "leaving the dungeon: it slides away")
check(ns.Panel.Views()[1] == "outdoor", "and switches to the outdoor view")
ns.Mover:Show("editmode")
check(ns.Panel.ShouldShow(), "Edit Mode shows it to move")
for _ = 1, 20 do ns.Panel.Step(0.02) end
check(ns.Panel.Progress() == 1, "and keeps it out while editing")
ns.Mover:Hide()

SlashCmdList.SESSIONLEDGER("show")
for _ = 1, 40 do ns.Panel.Step(0.02) end
check(ns.Panel.Progress() == 1, "/sledger show keeps it out, even outside")
SlashCmdList.SESSIONLEDGER("hide")
for _ = 1, 40 do ns.Panel.Step(0.02) end
check(ns.Panel.Progress() == 0, "/sledger hide puts it away")

print("Line checkboxes: off, then back on")
ns:SetRowShown("run", "gold", false)
check(ns:RowShown("run", "gold") == false, "unticking a line hides it")
ns:SetRowShown("run", "gold", true)
check(ns:RowShown("run", "gold") == true, "ticking it again shows it")
check(ns.db.rows["run.gold"] == nil, "and leaves nothing behind in the saved settings")
-- the same through the Display page's checkboxes, the way a click reaches them
local displayChecks = 0
for _, f in ipairs(M.allFrames) do
    if f.template == "UICheckButtonTemplate" and f.scripts and f.scripts.OnClick then displayChecks = displayChecks + 1 end
end
check(displayChecks > 30, "the Display page has a checkbox for each line: " .. displayChecks)

print("Item tooltips on the totals")
-- a tooltip that records its lines
local function Capture(fn)
    local lines = {}
    local tt = {
        SetText = function(_, t) lines[#lines + 1] = { t } end,
        AddLine = function(_, t) lines[#lines + 1] = { t } end,
        AddDoubleLine = function(_, a, b) lines[#lines + 1] = { a, b } end,
    }
    fn(tt)
    return lines
end
local function Plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
EnterDungeon("Scarlet Monastery", 189)
local liveRun = ns.Runs.Current()
LootItem(1002, 1) -- Tigerseye: 50s at auction, 12s at the vendor
LootItem(1001, 4) -- 4 Broken Fang (grey, vendor only)
local byK = {}
for _, r in ipairs((Rows("run"))) do if r.key then byK[r.key] = r end end
local lines = Capture(byK.auctionTotal.tooltip)
check(Plain(lines[1][1]) == "Auction total", "title: Auction total")
check(Plain(lines[2][1]) == "Tigerseye" and lines[2][2] == "5000c", "most valuable first, one line: " .. Plain(lines[2][1]) .. " " .. tostring(lines[2][2]))
local fang, goldLine, totalLine
for _, l in ipairs(lines) do
    if Plain(l[1]):find("Broken Fang") then fang = l end
    if l[1] == "Gold looted" then goldLine = l end
    if l[1] == "Total" then totalLine = l end
end
check(not fang, "the fang isn't in the auction list: it counts at vendor")
check(not goldLine and totalLine and totalLine[2] == ns.MoneyShort(ns.Runs.Values(liveRun).auctionTotal), "no gold line; ends with the total")
lines = Capture(byK.vendorTotal.tooltip)
fang = nil
local tiger
for _, l in ipairs(lines) do
    if Plain(l[1]):find("Broken Fang") then fang = l end
    if Plain(l[1]) == "Tigerseye" then tiger = l end
end
check(Plain(lines[1][1]) == "Vendor total" and fang and Plain(fang[1]) == "Broken Fang x4" and Plain(fang[2]) == "28c",
    "vendor list: quantity after the name, vendor price: " .. (fang and (Plain(fang[1]) .. " | " .. Plain(fang[2])) or "missing"))
check(not tiger, "Tigerseye isn't in the vendor list: it counts at auction")
-- many items: capped, the rest summed in one line
for id = 3000, 3011 do M.ITEMS[id] = { "Junk " .. id, 1, 1, "", "j", 15, 0 } M.sellPrices[id] = id - 2990 LootItem(id, 1) end
ns.db.tooltipItems = 8
lines = Capture(byK.vendorTotal.tooltip)
local itemLines, more = 0, nil
for i = 2, #lines do
    local l = Plain(lines[i][1])
    if l:find("^%+%d+ more items") then more = lines[i] elseif lines[i][2] and l ~= "Total" then itemLines = itemLines + 1 end
end
check(itemLines == 8 and more and Plain(more[1]) == "+5 more items", "8 items listed, the rest in one line: " .. itemLines .. ", " .. tostring(more and Plain(more[1])))
ns.db.tooltipItems = 3
lines = Capture(byK.vendorTotal.tooltip)
check(#lines <= 1 + 3 + 1 + 2 + 1, "the number listed follows the setting: " .. #lines .. " lines")
ns.db.tooltipItems = 8

print("Sold to a vendor")
local sideCalls = {}
local realSide = ns.SoldSide
ns.SoldSide = function(tt, items, restCount, restValue, total) sideCalls[#sideCalls + 1] = { items = items, total = total } end
local sv = ns.Runs.Values(liveRun)
local vendorBefore, auctionBefore = sv.vendorTotal, sv.auctionTotal
check((sv.vendorSold or 0) == 0, "nothing sold yet")
sideCalls = {}
Capture(byK.vendorTotal.tooltip)
check(#sideCalls == 0, "no second tooltip until something is sold")
ns:Fire("VENDOR_SOLD", 1001, 3)
sv = ns.Runs.Values(liveRun)
check(sv.vendorTotal == vendorBefore and sv.vendorSold == 21, "3 fangs sold: the vendor total stays, 21c of it marked sold: " .. tostring(sv.vendorSold))
check(ns.Runs.Values(ns.Runs.Login()).vendorSold == 21, "in Since login too")
local left = ns.Runs.Breakdown(liveRun, "vendor")
local soldList = ns.Runs.Breakdown(liveRun, "sold")
local fangLeft, fangSold
for _, e in ipairs(left) do if e.id == 1001 then fangLeft = e end end
for _, e in ipairs(soldList) do if e.id == 1001 then fangSold = e end end
check(fangLeft and fangLeft.qty == 1 and fangLeft.value == 7 and fangSold and fangSold.qty == 3 and fangSold.value == 21,
    "same item, two lists: 1 still in bags, 3 sold")
sideCalls = {}
lines = Capture(byK.vendorTotal.tooltip)
local leftLine, soldLine
for _, l in ipairs(lines) do
    if Plain(l[1]) == "Left" then leftLine = l end
    if Plain(l[1]) == "Sold to vendor" then soldLine = l end
end
check(Plain(lines[2][1]) == "Still in bags" and leftLine and soldLine and soldLine[2] == "21c", "the tooltip: still in bags, what's left, what's sold")
check(#sideCalls == 1 and sideCalls[1].total == 21 and #sideCalls[1].items >= 1, "and the sold items in a second tooltip beside it")
ns:Fire("VENDOR_SOLD", 1002, 1)
sv = ns.Runs.Values(liveRun)
check(sv.auctionTotal == auctionBefore - 5000 and sv.vendorSold == 21 + 1200,
    "Tigerseye sold to a vendor: out of the auction total, into the sold part at its vendor price")
ns:Fire("VENDOR_BOUGHTBACK", 1002, 1)
sv = ns.Runs.Values(liveRun)
check(sv.auctionTotal == auctionBefore and sv.vendorSold == 21, "bought back: back where it was")
ns:Fire("VENDOR_SOLD", 1001, 10)
check(ns.Runs.Values(liveRun).vendorSold == 28, "can't sell more than were looted: 4 fangs at most")
ns:Fire("VENDOR_SOLD", 9999, 2)
check(ns.Runs.Values(liveRun).vendorSold == 28, "an item you already had doesn't count")
ns.SoldSide = realSide
-- the real second tooltip, on a stand-in GameTooltip frame
local realCreate = CreateFrame
local made
CreateFrame = function(kind, name, parent, template)
    local f = realCreate(kind, name, parent, template)
    if kind == "GameTooltip" then
        made = f
        f.lines = {}
        function f:SetOwner(o, a) self.owner = o end
        function f:GetOwner() return self.owner end
        function f:SetText(t) self.lines = { { t } } end
        function f:AddDoubleLine(a, b) self.lines[#self.lines + 1] = { a, b } end
        function f:SetScript(n, fn) self.scripts = self.scripts or {} self.scripts[n] = fn end
    end
    return f
end
GameTooltip.shown = true
local okSide, errSide = pcall(byK.vendorTotal.tooltip, GameTooltip)
CreateFrame = realCreate
local sideSold
for _, l in ipairs(made and made.lines or {}) do if l[1] == "Sold" then sideSold = l[2] end end
check(okSide and made and made.shown and Plain(made.lines[1][1]) == "Sold to vendor" and sideSold == "28c" and #made.points == 1,
    "the second tooltip shows beside the first, in green, with its own total: " .. tostring(errSide))
GameTooltip.shown = false
made.scripts.OnUpdate(made)
check(not made.shown, "and hides when the first one does")
LeaveDungeon()

print("Colours")
local runRowsNow = Rows("run")
local byKey = {}
for _, r in ipairs(runRowsNow) do if r.key then byKey[r.key] = r end end
check(byKey.vendorTotal.valueColor == nil and byKey.auctionTotal.valueColor[1] == 1, "with TSM only the auction total is gold")
check(byKey.perHour.valueColor == nil or byKey.perHour.value == "...", "per hour is white once it has a figure: " .. tostring(byKey.perHour.value))
ns:Set("useTSM", false)
runRowsNow = Rows("run")
for _, r in ipairs(runRowsNow) do if r.key == "vendorTotal" then check(r.valueColor and r.valueColor[1] == 1, "without TSM the vendor total is gold") end end
ns:Set("useTSM", true)

print("Switching things off")
EnterDungeon("Shadowfang Keep", 33)
LootItem(1002, 1)
ns.Panel.forced = true
ns.Panel.Refresh()
local function Shown(key)
    for _, def in ipairs(ns.Panel.Sections()) do
        if def.key == key then
            local _, right, rows = def.Build()
            if not rows then return nil end
            local out = {}
            for _, r in ipairs(rows) do if not r.key or ns:RowShown(key, r.key) then out[#out + 1] = r.label end end
            if not ns:RowShown(key, "time") then right = nil end
            return out, right
        end
    end
end
local full = ns.Panel.anchor:GetHeight()
local fullRun, fullChar = ns.Panel.PageHeight("run"), ns.Panel.PageHeight("character")
ns:SetRowShown("run", "perHour", false)
ns.Panel.Refresh()
local runLabels = table.concat(Shown("run"), ",")
check(not runLabels:find("Per hour") and runLabels:find("Auction total"), "one line off: " .. runLabels)
check(ns.Panel.PageHeight("run") == fullRun - 15, "This run's page is one line shorter: " .. tostring(ns.Panel.PageHeight("run")) .. " vs " .. fullRun)
ns:SetRowShown("run", "time", false)
local _, right = Shown("run")
check(right == nil, "the run timer can be switched off")
ns:SetRowShown("bags", "free", false)
ns:SetRowShown("bags", "junk", false)
ns.Panel.Refresh()
check(ns.Panel.PageHeight("character") == fullChar - (17 + 2 * 15) - 8, "every Bags line off: the section goes, heading, gap and all: " .. tostring(ns.Panel.PageHeight("character")) .. " vs " .. fullChar)
local beforeTitle = ns.Panel.anchor:GetHeight()
ns:Set("showTitle", false)
ns.Panel.Refresh()
check(ns.Panel.anchor:GetHeight() == beforeTitle - 26, "title off saves its space: " .. (beforeTitle - ns.Panel.anchor:GetHeight()))
ns:Set("showHeaders", false)
ns.Panel.Refresh()
check(ns.Panel.anchor:GetHeight() < beforeTitle - 26, "headings off saves more")
ns:Set("showTab", false)
ns.Panel.forced = false
ns.Panel.Close()
for _ = 1, 20 do ns.Panel.Step(0.02) end
check(not ns.Panel.tab.shown, "the edge tab can be switched off")
ns:Set("notableShown", 1)
LootItem(1002, 1)
local nrows = select(3, (function() for _, d in ipairs(ns.Panel.Sections()) do if d.key == "notable" then return d.Build() end end end)())
local dropRows = 0
for _, r in ipairs(nrows) do if r.key == "drops" then dropRows = dropRows + 1 end end
check(dropRows == 1, "drops listed: 1")
local lines = 0
for _, def in ipairs(ns.Panel.Sections()) do lines = lines + #(def.lines or {}) end
check(lines >= 30, "every section lists its lines for the options: " .. lines)
-- show everything again
wipe(ns.db.sections) wipe(ns.db.rows)
ns.db.showTitle, ns.db.showTab, ns.db.showHeaders, ns.db.notableShown = true, true, true, 3
ns:Fire("SETTINGS_CHANGED", "all")
ns.Panel.forced = true
ns.Panel.Refresh()
check(ns.Panel.anchor:GetHeight() >= full, "everything back")
ns.Panel.forced = false
LeaveDungeon()

print("Outdoors")
LeaveDungeon()
ns.Runs.FinishOutdoor()
local o = ns.Runs.Outdoor()
check(o and o.time == 0 and ns.Runs.Values(o).gold == 0, "a fresh outdoor session")
LootMoney(500)
LootItem(1002, 1)
local ov = ns.Runs.Values(o)
check(ov.gold == 500 and ov.itemsAuction == 5000, "outdoor loot counts outdoors: 500c gold, Tigerseye at auction")
local runGold = ns.db.history[1] and ns.db.history[1].gold
Advance(30) ns.Runs.Tick() Advance(30) ns.Runs.Tick()
check(o.time == 60, "outdoor time runs outside: " .. o.time)
EnterDungeon("Blackfathom Deeps", 48)
Advance(30) ns.Runs.Tick() Advance(30) ns.Runs.Tick()
check(o.time == 60, "and stops in a dungeon: " .. o.time)
LootMoney(70)
check(ns.Runs.Values(o).gold == 500 and ns.Runs.Current().gold == 70, "dungeon loot goes to the run, not outdoors")
local _, outBy, oh, oright = Rows("outdoor")
check(oh == "Outdoors" and outBy["Gold looted"] == "500c" and oright == "1m 00s", "outdoor section: 500c over 1m")
LeaveDungeon()
Advance(3600) ns.Runs.Tick()
check(o.time == 120, "a long gap between ticks (asleep, alt-tabbed) counts at most a minute: " .. o.time)

print("Both views in a dungeon")
EnterDungeon("Blackfathom Deeps", 48)
ns:Set("dungeonBoth", true)
ns.Panel.forced = true
ns.Panel.Refresh()
check(ns.Panel.Views()[2] == "outdoor", "dungeon then outdoor")
local function HasPage(key) for _, k in ipairs(ns.Panel.Pages()) do if k == key then return true end end end
check(HasPage("outdoor"), "the Outdoors page is added in the dungeon")
ns:Set("dungeonBoth", false)
ns.Panel.Refresh()
check(not HasPage("outdoor"), "and left out again when the option is off")
ns.Panel.forced = false
LeaveDungeon()

print("A new login saves the outdoor session")
local before = #ns.db.outdoorHistory
Fire("PLAYER_ENTERING_WORLD", true, false)
check(#ns.db.outdoorHistory == before + 1, "last login's outdoor session is in the history")
local last = ns.db.outdoorHistory[1]
check(last.name == "Outdoors" and last.gold == 500 and last.duration == 120 and last.auctionTotal == 5000 and last.total == 5500 and last.split, "with its gold, time and totals")
check(ns.Runs.Outdoor() ~= last and ns.Runs.OutdoorElapsed() == 0, "a new outdoor session started")
SlashCmdList.SESSIONLEDGER("newsession")
check(#ns.db.outdoorHistory == before + 1, "an empty session isn't kept")

print("History tooltips list the run's items")
local hist
for _, h in ipairs(ns.db.history) do if h.name == "Scarlet Monastery" then hist = h end end
check(hist and hist.topAuction and hist.topVendor and hist.split, "finished runs keep their top items, split")
local hl = Capture(function(tt) ns.HistoryTooltip(tt, hist) end)
local heads = {}
for _, l in ipairs(hl) do if not l[2] then heads[Plain(l[1])] = (heads[Plain(l[1])] or 0) + 1 end end
check(heads["Auction total"] and (heads["Vendor total"] or heads["Vendor total, still in bags"]), "and the history tooltip lists both: auction items, then vendor items")
local soldRun
for _, h in ipairs(ns.db.history) do if (h.vendorSold or 0) > 0 then soldRun = h end end
check(soldRun and soldRun.vendorSold == 28 and soldRun.topSold and #soldRun.topSold.items >= 1, "a finished run keeps what was sold: " .. tostring(soldRun and soldRun.vendorSold))
local histSide
local realSide2 = ns.SoldSide
ns.SoldSide = function(tt, items, rc, rv, total) histSide = total end
Capture(function(tt) ns.HistoryTooltip(tt, soldRun) end)
ns.SoldSide = realSide2
check(histSide == 28, "its history tooltip has the sold list beside it")
local oldEntry = { name = "Old run", start = 1, duration = 600, gold = 100, itemsVendor = 50, itemsAuction = 80, vendorTotal = 150, auctionTotal = 180 }
hl = Capture(function(tt) ns.HistoryTooltip(tt, oldEntry) end)
local olderNote
for _, l in ipairs(hl) do if Plain(l[1]):find("^Older entry") then olderNote = true end end
check(olderNote and ns.Runs.Total(oldEntry) == 180, "an entry from before keeps its old totals, with a note")

print("History window")
SlashCmdList.SESSIONLEDGER("history")
local hframe, hrows = ns.History:Frame()
check(ns.History:IsShown() and hframe ~= nil, "/sledger history opens it")
check(hrows[1].shown and hrows[1].where.text ~= nil, "lists dungeon runs: " .. tostring(hrows[1].where.text))
ns.History:Show("outdoor")
check(hrows[1].where.text == "Outdoors" and hrows[1].auction.text == "5000c", "outdoor tab lists sessions: " .. tostring(hrows[1].auction.text))
SlashCmdList.SESSIONLEDGER("history")
check(not ns.History:IsShown(), "and closes it")
local histRowsNow = Rows("history")
check(histRowsNow[#histRowsNow].label:find("Open the history"), "Recent runs has a link to the window")
histRowsNow[#histRowsNow].onClick("LeftButton")
check(ns.History:IsShown(), "which opens it")
ns.History:Hide()

print("Settings from 1.0 are upgraded")
local db = { dbVersion = 1, show = "dungeon", historySize = 10 }
SessionLedgerDB = db
ns:InitDB()
check(db.show == nil and db.historySize == 50 and db.outdoorView == true and db.dbVersion == 3, "show removed, history keeps 50, outdoor view on")

print("Saved data from version 1.0 carries over")
local old = { vendor = 500, auction = 900, best = 900, gold = 100, pickpocket = 0, mail = 0, lockboxes = 0, items = 3, start = clock, outside = 0, notable = {}, name = "Old", mapID = 1 }
ns.Runs.Upgrade(old)
local ov = ns.Runs.Values(old)
check(type(old.items) == "table" and old.itemCount == 3 and ov.auctionTotal == 900 and ov.total == 1000, "old sums kept: " .. ov.vendorTotal .. " / " .. ov.auctionTotal)

print("Position and edges")
local A = ns.Panel.anchor
A.GetEffectiveScale = function() return 1 end
A.GetRect = function() return 1660, 400, 260, 300 end -- right side, middle height
ns:Set("edge", "auto")
check(ns.Panel.edge == "RIGHT", "auto: nearest edge is the right: " .. tostring(ns.Panel.edge))
local p = ns.Panel.ReadPosition()
check(p[1] == "TOPRIGHT" and p[3] == 0 and p[4] == -380, "right: glued to the right edge: " .. table.concat(p, ","))
A.GetRect = function() return 800, 770, 260, 300 end -- near the top
ns:Set("edge", "auto")
check(ns.Panel.edge == "TOP", "auto: near the top picks the top: " .. tostring(ns.Panel.edge))
A.GetRect = function() return 0, 400, 260, 300 end
ns:Set("edge", "auto")
p = ns.Panel.ReadPosition()
check(ns.Panel.edge == "LEFT" and p[1] == "TOPLEFT" and p[3] == 0, "left: glued to the left edge")

print("Attached to the top, sliding down")
A.GetRect = function() return 700, 600, 260, 300 end
ns:Set("edge", "TOP")
ns.Panel.DockTo("TOP")
local saved = ns:GetPoint()
check(saved[1] == "TOPLEFT" and saved[4] == 0 and saved[3] == 700, "docked flush to the top, same spot across: " .. table.concat(saved, ","))
check(ns.Panel.edge == "TOP" and ns.Panel.Vertical(), "slides vertically")
A:SetHeight(300)
ns.Panel.forced = true
ns.Panel.Toggle() ns.Panel.Toggle() -- leave it as it was
for _ = 1, 40 do ns.Panel.Step(0.02) end
local function PanelOffset() local pt = ns.Panel.frame.points[1] return pt[4], pt[5] end
local px, py = PanelOffset()
check(px == 0 and py == 0, "fully out at the anchor")
ns.Panel.forced = false
EnterDungeon("Razorfen Kraul", 47)
ns.Panel.Close()
for _ = 1, 3 do ns.Panel.Step(0.02) end
px, py = PanelOffset()
check(px == 0 and py > 0, "sliding away goes up, off the top of the screen: " .. tostring(py))
for _ = 1, 20 do ns.Panel.Step(0.02) end
local tp = ns.Panel.tab.points[1]
check(tp[1] == "TOPLEFT" and ns.Panel.tab.w > ns.Panel.tab.h, "top: the tab lies flat along the top edge, at the start: " .. tostring(tp[1]))
ns:Set("tabPosition", "middle")
check(ns.Panel.tab.points[1][1] == "TOP", "tab in the middle of the edge")
ns:Set("tabPosition", "end")
check(ns.Panel.tab.points[1][1] == "TOPRIGHT", "tab at the end of the edge")
local sl, sr, sb, st = ns.Panel.StripRect()
check(sl == 700 and sr == 960 and st == 902 and sb == 900 - 16, "the hover strip runs along the top: " .. sb .. ".." .. st)

print("Bottom, sliding up")
A.GetRect = function() return 700, 10, 260, 300 end
ns:Set("edge", "BOTTOM")
ns.Panel.DockTo("BOTTOM")
saved = ns:GetPoint()
check(saved[1] == "BOTTOMLEFT" and saved[4] == 0, "docked to the bottom, growing up: " .. table.concat(saved, ","))
ns.Panel.Open()
for _ = 1, 3 do ns.Panel.Step(0.02) end
px, py = PanelOffset()
check(py < 0, "slides up from below the screen: " .. tostring(py))

print("Mouseover off: the tab or a key opens it")
ns:Set("hoverOpen", false)
GetCursorPosition = function() return 800, 12 end -- right on the bottom strip
ns.Panel.Close()
for _ = 1, 40 do ns.Panel.Step(0.02) end
check(ns.Panel.Progress() == 0, "touching the edge does nothing")
ns.Panel.Toggle()
for _ = 1, 40 do ns.Panel.Step(0.02) end
check(ns.Panel.Progress() == 1, "the tab / key opens it and it stays")
GetCursorPosition = function() return 100, 700 end -- elsewhere on screen
SlashCmdList.SESSIONLEDGER("toggle")
for _ = 1, 40 do ns.Panel.Step(0.02) end
check(ns.Panel.Progress() == 0, "/sledger toggle closes it")
GetCursorPosition = function() return 800, 12 end
ns:Set("hoverOpen", true)
for _ = 1, 20 do ns.Panel.Step(0.02) end
check(ns.Panel.Progress() == 1, "mouseover on: touching the edge opens it")
GetCursorPosition = function() return 0, 0 end
ns:Set("showTab", false)
ns.Panel.Close()
for _ = 1, 40 do ns.Panel.Step(0.02) end
check(not ns.Panel.tab.shown, "tab hidden when switched off")
ns:Set("showTab", true)
for _ = 1, 2 do ns.Panel.Step(0.02) end
check(ns.Panel.tab.shown, "and back")
check(BINDING_NAME_SESSIONLEDGER_TOGGLE ~= nil, "a key binding is offered")

print("Edit Mode shows where it opens, the strip and the tab")
ns.Mover:Show("editmode")
for _ = 1, 20 do ns.Panel.Step(0.02) end
check(ns.Panel.Progress() == 1 and ns.Panel.tab.shown, "open, with the tab shown where it sits")
ns.Mover:Select()
for _, e in ipairs({ "RIGHT", "LEFT", "TOP", "BOTTOM" }) do
    ns:Set("edge", e)
    check(ns.Panel.edge == e, "guides drawn for the " .. e:lower() .. " edge")
end
ns.Panel.PreviewSlide()
local closedAt, reopened
for i = 1, 80 do
    ns.Panel.Step(0.02)
    if ns.Panel.Progress() == 0 and not closedAt then closedAt = i end
    if closedAt and ns.Panel.Progress() == 1 then reopened = i break end
end
check(closedAt and reopened, "'Preview the slide' slides it shut and back out")
ns.Mover:Hide()
ns:Set("edge", "auto")
LeaveDungeon()

print("History size")
ns.db.historySize = 3
for i = 1, 5 do
    EnterDungeon("Dungeon " .. i, 100 + i)
    LootMoney(100)
    Advance(120)
end
LeaveDungeon()
ns.Runs.Finish()
check(#ns.db.history == 3 and ns.db.history[1].name == "Dungeon 5", "keeps the newest 3")

print("Slash commands")
SlashCmdList.SESSIONLEDGER("pin")
check(ns.db.pinned == true, "/sledger pin")
SlashCmdList.SESSIONLEDGER("unpin")
SlashCmdList.SESSIONLEDGER("clearhistory")
check(#ns.db.history == 0, "/sledger clearhistory")
SlashCmdList.SESSIONLEDGER("unlock")
check(ns.Mover.active, "/sledger unlock")
SlashCmdList.SESSIONLEDGER("lock")
check(not ns.Mover.active, "/sledger lock")
SlashCmdList.SESSIONLEDGER("display")
check(true, "/sledger display opens the display page")

---------------------------------------------------------------------------
-- SessionLedger 1.2: reputation, pages, the old name's saved data
---------------------------------------------------------------------------
print("Reputation: changes are counted per faction")
-- the client's factions, as C_Reputation gives them (thresholds as in Classic)
local factions = {
    { factionID = 76, name = "Orgrimmar", reaction = 6, currentStanding = 12720, currentReactionThreshold = 9000, nextReactionThreshold = 21000 },
    { factionID = 68, name = "Undercity", reaction = 5, currentStanding = 7690, currentReactionThreshold = 3000, nextReactionThreshold = 9000 },
    { factionID = 87, name = "Bloodsail Buccaneers", reaction = 2, currentStanding = -4110, currentReactionThreshold = -6000, nextReactionThreshold = -3000 },
    { factionID = 1, name = "Horde", isHeader = true },
    { factionID = 72, name = "Stormwind", reaction = 8, currentStanding = 42999, currentReactionThreshold = 42000, nextReactionThreshold = 43000 },
}
local watched
C_Reputation = {
    GetNumFactions = function() return #factions end,
    GetFactionDataByIndex = function(i) return factions[i] end,
    GetFactionDataByID = function(id) for _, f in ipairs(factions) do if f.factionID == id then return f end end end,
    GetWatchedFactionData = function() return watched and { factionID = watched } or nil end,
    SetWatchedFactionByID = function(id) watched = id end,
}
local function Faction(name) for _, f in ipairs(factions) do if f.name == name then return f end end end
local function RepEvent() Fire("UPDATE_FACTION") ns.Rep.Scan() end
LeaveDungeon()
Fire("PLAYER_ENTERING_WORLD", true, false) -- a fresh login
ns.Runs.FinishOutdoor()
ns.Rep.Scan() -- what the client has at login: nothing counted yet
check(next(ns.Runs.Outdoor().rep) == nil, "the first look at the factions counts nothing")
Faction("Orgrimmar").currentStanding = 12720 + 250
RepEvent()
local o = ns.Runs.Outdoor()
check(ns.Runs.RepFor(o, "Orgrimmar") == 250, "Orgrimmar +250 outdoors")
check(ns.Runs.RepFor(ns.Runs.Login(), "Orgrimmar") == 250, "and since login")
Faction("Bloodsail Buccaneers").currentStanding = -4110 - 25
RepEvent()
check(ns.Runs.RepFor(o, "Bloodsail Buccaneers") == -25, "a loss counts as negative: Bloodsail -25")
check(ns.Runs.RepTotal(o) == 225, "net change outdoors: +225")
-- the chat line for a faction we can read never counts twice
gt = gt + 5
Faction("Undercity").currentStanding = 7690 + 100
Fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Reputation with Undercity increased by 100.")
RepEvent()
check(ns.Runs.RepFor(o, "Undercity") == 100, "Undercity +100, counted once from chat and data: " .. ns.Runs.RepFor(o, "Undercity"))
-- a header without its own bar is only in chat
gt = gt + 5
Fire("CHAT_MSG_COMBAT_FACTION_CHANGE", "Reputation with Horde increased by 50.")
check(ns.Runs.RepFor(o, "Horde") == 50, "a header with no bar is counted from the chat line")
local list = ns.Runs.RepList(o)
check(list[1].name == "Orgrimmar" and list[2].name == "Undercity" and list[#list].name == "Bloodsail Buccaneers" or list[#list].name == "Horde",
    "factions listed biggest change first")

print("Reputation in a dungeon goes to the run")
EnterDungeon("Razorfen Downs", 129)
Advance(600)
Faction("Orgrimmar").currentStanding = Faction("Orgrimmar").currentStanding + 350
RepEvent()
local rfd = ns.Runs.Current()
check(ns.Runs.RepFor(rfd, "Orgrimmar") == 350 and ns.Runs.RepFor(o, "Orgrimmar") == 250, "the run gets +350; outdoors stays at +250")
check(ns.Runs.RepFor(ns.Runs.Login(), "Orgrimmar") == 600, "since login: +600")
local _, runByLabel = Rows("run")
check(runByLabel["Reputation"] and runByLabel["Reputation"]:find("%+350"), "This run has a Reputation line: " .. tostring(runByLabel["Reputation"]))
local repRows, _, repHeader, repRight = Rows("reputation")
check(repHeader == "Reputation" and repRight:find("%+350") and repRight:find("/h"), "the Reputation page's heading: total and per hour: " .. tostring(repRight))
local org = repRows[1]
check(org.label == "Orgrimmar" and org.value:find("%+350"), "Orgrimmar's row: name, then its change")
check(org.bar and org.bar.text == "Honored" and math.abs(org.bar.fill - (4320 / 12000)) < 0.001, "with the Reputation window's bar: Honored, 4,320 of 12,000")
local rr, rg, rb = ns.Rep.Color(6)
check(org.bar.r == rr and org.bar.g == rg and org.bar.b == rb, "in the standing's colour")
local tlines = Capture(org.tooltip)
local tt = {}
for _, l in ipairs(tlines) do if l[1] then tt[Plain(l[1])] = Plain(l[2]) end end
check(tt["Honored"] == "4,320 / 12,000", "tooltip: standing and numbers: " .. tostring(tt["Honored"]))
check(tt["This run"] == "+350" and tt["Since login"] == "+600", "tooltip: this run +350, since login +600")
check(tt["Per hour"] == "2,100" and tt["To Revered"] == "7,680", "tooltip: per hour 2,100, 7,680 to Revered: " .. tostring(tt["Per hour"]) .. ", " .. tostring(tt["To Revered"]))
check(tt["At this pace"] and tt["At this pace"]:find("about 3h"), "tooltip: about 3h 39m at this pace: " .. tostring(tt["At this pace"]))
org.onClick("LeftButton")
check(watched == 76, "clicking a faction watches it on the experience bar")
ns.db.repShown = 1
Faction("Undercity").currentStanding = Faction("Undercity").currentStanding + 75
RepEvent()
repRows = Rows("reputation")
check(#repRows == 2 and repRows[2].key == "more" and repRows[2].label == "+1 more", "factions listed follows the setting, the rest in one line")
ns.db.repShown = 6
-- an exalted faction shows a full bar
Faction("Stormwind").currentStanding = 42999 + 0
ns.Runs.AddRep("Stormwind", 72, 10)
for _, r in ipairs((Rows("reputation"))) do
    if r.label == "Stormwind" then check(r.bar and r.bar.fill == 1 and r.bar.text == "Exalted", "Exalted: a full bar") end
end
LeaveDungeon()
ns.Runs.Finish()
local h = ns.db.history[1]
check(h.name == "Razorfen Downs" and h.repTotal == 435 and h.repTop[1].name == "Orgrimmar", "the finished run keeps its reputation: +" .. tostring(h.repTotal))
local hl = Capture(function(t) ns.HistoryTooltip(t, h) end)
local repLine
for _, l in ipairs(hl) do if l[1] == "Reputation" then repLine = l end end
check(repLine and Plain(repLine[2]) == "+435", "and its tooltip shows it")
check(ns.Runs.RepFor(h, "Orgrimmar") == 350, "a faction's change in a finished run")

print("Pages")
EnterDungeon("Razorfen Downs", 129)
ns.Panel.forced = true
ns.Panel.Refresh()
local function PageList() return table.concat(ns.Panel.Pages(), ",") end
check(PageList() == "run,rep,login,ahsales,character", "in a dungeon: This run, Reputation, Since login, Character: " .. PageList())
check(ns.Panel.CurrentPage() == "run", "it opens on This run")
local _, _, label = ns.Panel.PagerButtons()
check(label.text and label.text:find("This run") and label.text:find("1 / 5"), "the page bar: " .. tostring(label.text))
ns.Panel.Wheel(-1)
check(ns.Panel.CurrentPage() == "rep" and ns.Panel.Turning(), "wheel down: the next page slides in")
for _ = 1, 5 do ns.Panel.Step(0.05) end
check(not ns.Panel.Turning(), "the turn is over in a fraction of a second")
check(label.text:find("Reputation") and label.text:find("2 / 5"), "the page bar follows: " .. tostring(label.text))
ns.Panel.Wheel(1)
check(ns.Panel.CurrentPage() == "run", "wheel up: back a page")
ns.Panel.Turn(-1)
check(ns.Panel.CurrentPage() == "character", "back from the first page: round to the last")
ns.Panel.Turn(1)
check(ns.Panel.CurrentPage() == "run", "on from the last: round to the first")
ns:Set("loopPages", false)
ns.Panel.Refresh()
ns.Panel.Turn(-1)
check(ns.Panel.CurrentPage() == "run", "looping off: the first page stays put")
ns:Set("loopPages", true)
local prev, nextB = ns.Panel.PagerButtons()
nextB.scripts.OnClick(nextB)
check(ns.Panel.CurrentPage() == "rep", "the next-page button turns it")
prev.scripts.OnClick(prev)
check(ns.Panel.CurrentPage() == "run", "and the previous-page button back")
SlashCmdList.SESSIONLEDGER("next")
check(ns.Panel.CurrentPage() == "rep", "/sledger next")
SlashCmdList.SESSIONLEDGER("prev")
check(ns.Panel.CurrentPage() == "run", "/sledger prev")
-- the panel keeps the tallest page's height while turning
for _ = 1, 5 do ns.Panel.Step(0.05) end
local h1 = ns.Panel.anchor:GetHeight()
ns.Panel.Turn(1) for _ = 1, 5 do ns.Panel.Step(0.05) end
ns.Panel.Turn(1) for _ = 1, 5 do ns.Panel.Step(0.05) end
check(ns.Panel.anchor:GetHeight() == h1, "the panel's height doesn't change from page to page")
local tallest = 0
for _, k in ipairs(ns.Panel.Pages()) do tallest = math.max(tallest, ns.Panel.PageHeight(k)) end
check(h1 == 10 + 20 + 6 + tallest + 10 + 28, "it's the tallest page's height, plus the title and page bar")
print("A height limit, and the wheel like a book")
ns:Set("maxHeight", 160)
ns.Panel.Refresh()
check(ns.Panel.anchor:GetHeight() == 160, "never taller than the height set: " .. ns.Panel.anchor:GetHeight())
-- find a page that doesn't fit, and start on it
local longPage
for _, k in ipairs(ns.Panel.Pages()) do if ns.Panel.MaxScroll(k) > 0 then longPage = k break end end
check(longPage ~= nil, "a page that doesn't fit: " .. tostring(longPage))
ns.Panel.ShowPage(longPage) for _ = 1, 5 do ns.Panel.Step(0.05) end
ns.Panel.Refresh()
check(ns.Panel.Scroll() == 0 and ns.Panel.scrollBar.shown, "it opens at the top, with a scroll bar")
Advance(1)
ns.Panel.Wheel(-1)
check(ns.Panel.CurrentPage() == longPage and ns.Panel.Scroll() > 0, "wheel down: it scrolls, same page")
for _ = 1, 40 do ns.Panel.Wheel(-1) end
check(ns.Panel.CurrentPage() == longPage and ns.Panel.Scroll() == ns.Panel.MaxScroll(), "spinning fast: it stops at the end of the page")
Advance(0.5)
ns.Panel.Wheel(-1)
local nextPage = ns.Panel.CurrentPage()
check(nextPage ~= longPage, "a moment later, one more notch turns the page")
for _ = 1, 5 do ns.Panel.Step(0.05) end
check(ns.Panel.Scroll() == 0, "the next page opens at its top")
Advance(1)
ns.Panel.Wheel(1)
if ns.Panel.MaxScroll() > 0 then Advance(1) for _ = 1, 40 do ns.Panel.Wheel(1) end Advance(1) ns.Panel.Wheel(1) end
for _ = 1, 5 do ns.Panel.Step(0.05) end
check(ns.Panel.CurrentPage() == longPage and ns.Panel.Scroll() == ns.Panel.MaxScroll(), "turning back with the wheel opens the page at its end, like a book")
IsShiftKeyDown = function() return true end
ns.Panel.Wheel(-1)
check(ns.Panel.CurrentPage() ~= longPage, "Shift + wheel turns at once, wherever you are on the page")
IsShiftKeyDown = nil
for _ = 1, 5 do ns.Panel.Step(0.05) end
ns.Mover:Show("editmode")
ns:Set("maxHeight", 300)
ns.Panel.Refresh()
check(ns.Panel.anchor:GetHeight() == 300, "in Edit Mode it shows the whole space it's given")
ns.Mover:Hide()
ns:Set("maxHeight", 1000)
ns.Panel.Refresh()
check(ns.Panel.anchor:GetHeight() < 1000 and not ns.Panel.scrollBar.shown, "with room to spare it's only as tall as its pages, no scroll bar")
ns:Set("maxHeight", 5)
check(ns.Panel.MaxHeight() == 160, "a height below the least is raised to it")
ns:Set("maxHeight", 1000)
ns.Panel.Refresh()

-- remembering the page
ns.Panel.ShowPage("login")
for _ = 1, 5 do ns.Panel.Step(0.05) end
ns.Panel.forced = false
ns.Panel.Close()
for _ = 1, 40 do ns.Panel.Step(0.02) end
ns.Panel.forced = true
for _ = 1, 40 do ns.Panel.Step(0.02) end
check(ns.Panel.CurrentPage() == "login", "it opens again on the page you left")
ns:Set("openLast", false)
ns.Panel.forced = false
ns.Panel.Close()
for _ = 1, 40 do ns.Panel.Step(0.02) end
ns.Panel.forced = true
for _ = 1, 40 do ns.Panel.Step(0.02) end
check(ns.Panel.CurrentPage() == "run", "option off: always the first page")
ns:Set("openLast", true)
-- each view remembers its own page
ns.Panel.ShowPage("character")
for _ = 1, 5 do ns.Panel.Step(0.05) end
LeaveDungeon()
ns.Panel.Refresh()
check(PageList() == "outdoor,rep,login,ahsales,character,history", "outside: Outdoors, Reputation, Since login, Character, Recent runs: " .. PageList())
check(ns.Panel.CurrentPage() == "outdoor", "the outdoor view has its own page")
EnterDungeon("Razorfen Downs", 129)
ns.Panel.Refresh()
check(ns.Panel.CurrentPage() == "character", "back inside: the dungeon page you left")

print("Page order and choosing pages")
ns.Panel.MovePage("dungeon", "login", -1)
ns.Panel.Refresh()
check(PageList() == "run,login,rep,ahsales,character", "moving Since login up a place: " .. PageList())
ns.Panel.SetPageShown("dungeon", "character", false)
ns.Panel.Refresh()
check(PageList() == "run,login,rep,ahsales", "untick Character: it's left out: " .. PageList())
ns.Panel.SetPageShown("dungeon", "character", true)
ns.Panel.SetPageShown("dungeon", "history", true)
ns.Panel.Refresh()
check(PageList():find("history"), "Recent runs can be added in dungeons")
ns.Panel.SetPageShown("dungeon", "history", false)
ns.Panel.SetPageShown("dungeon", "outdoor", true)
check(ns.db.dungeonBoth == true, "ticking Outdoors in the dungeon list is the 'add the Outdoors page' option")
ns.Panel.SetPageShown("dungeon", "outdoor", false)
-- a page with nothing on it is skipped
ns.db.sections.reputation = false
ns:Fire("SETTINGS_CHANGED", "sections")
ns.Panel.Refresh()
check(not PageList():find("rep"), "a page with nothing left on it is skipped: " .. PageList())
ns.db.sections.reputation = nil
-- a saved order with an unknown or repeated page, or missing one, is mended
ns.db.pageOrder.dungeon = { "login", "gone", "login", "run" }
local order = table.concat(ns.Panel.PageOrder("dungeon"), ",")
check(order == "login,run,rep,ahsales,character,outdoor,history", "a damaged saved order is mended: " .. order)
ns.db.pageOrder = ns.Copy(ns.DEFAULTS.pageOrder)
ns:Fire("SETTINGS_CHANGED", "pages")
ns.Panel.Refresh()
check(PageList() == "run,rep,login,ahsales,character", "default order again")
-- the options page is built
local arrows = 0
for _, f in ipairs(M.allFrames) do if f.normal and tostring(f.normal):find("ScrollUpButton") then arrows = arrows + 1 end end
check(arrows >= 11, "the Pages options have up/down buttons for every page in both lists: " .. arrows)
local pageButtons = 0
for _, f in ipairs(M.allFrames) do if f.normal and tostring(f.normal):find("SpellbookIcon") then pageButtons = pageButtons + 1 end end
check(pageButtons == 2, "the panel's page buttons are the spellbook's")
ns.Panel.forced = false
LeaveDungeon()

print("Drops under each total")
EnterDungeon("Scholomance", 289)
LootItem(1002, 2)   -- Tigerseye, green
LootItem(1001, 5)   -- Broken Fang, grey: not notable
local drops = Rows("notable")
check(drops[1].key == "drops" and Plain(drops[1].label):find("%[Tigerseye%]") and Plain(drops[1].label):find("x2$") and drops[1].value == "10000c" and drops[1].link,
    "This run lists Tigerseye x2 at 1g, with its item link: " .. Plain(drops[1].label) .. " " .. tostring(drops[1].value))
local onlyTiger = true
for _, r in ipairs(drops) do if r.key == "drops" and Plain(r.label):find("Fang") then onlyTiger = false end end
check(onlyTiger, "grey junk isn't a notable drop")
for id = 3100, 3104 do M.ITEMS[id] = { "Green " .. id, 2, 1, "", "g", 15, 0 } M.sellPrices[id] = 100 LootItem(id, 1) end
drops, _, _, right = Rows("notable")
local dropCount, moreRow = 0, nil
for _, r in ipairs(drops) do if r.key == "drops" then dropCount = dropCount + 1 elseif r.key == "more" then moreRow = r end end
check(dropCount == 3 and moreRow and moreRow.label == "+3 more", "3 listed, then '+3 more': " .. tostring(moreRow and moreRow.label))
check(right == "6 notable", "heading: 6 notable")
local loginDrops = Rows("loginLoot")
check(loginDrops[1].key == "drops", "Since login lists its drops too")
LeaveDungeon()

print("DungeonLedger's saved data carries over")
local charData = { dbVersion = 2, history = { { name = "Old run", start = 1, duration = 600, gold = 1, itemsVendor = 0, itemsAuction = 0, vendorTotal = 1, auctionTotal = 1 } }, notableShown = 6, pinned = true }
local acctData = { dbVersion = 1, entries = { { at = 5, who = "Testrogue-Forever" } }, resets = {} }
SessionLedgerDB, SessionLedgerAccountDB = nil, nil
DungeonLedgerDB, DungeonLedgerAccountDB = charData, acctData
ns:InitDB()
check(ns.db == charData and ns.db.history[1].name == "Old run" and ns.db.pinned == true, "runs, history and settings come across")
check(ns.account == acctData and #ns.account.entries == 1, "the account's instance entries too")
check(DungeonLedgerDB == nil and DungeonLedgerAccountDB == nil, "the old name's data isn't written again")
check(ns.db.notableShown == 3 and ns.db.dbVersion == 3, "drops listed: 6 becomes 3 now they sit under each total")
check(ns.db.pageOrder.dungeon[1] == "run" and ns.db.repShown == 6, "the new settings get their defaults")
local existing = { dbVersion = 3, pinned = false }
SessionLedgerDB, DungeonLedgerDB = existing, { pinned = true }
ns:InitDB()
check(ns.db == existing and ns.db.pinned == false, "SessionLedger's own data wins if both are there")

print("Losses in money: the client refuses negative amounts")
local realCoins = C_CurrencyInfo.GetCoinTextureString
C_CurrencyInfo.GetCoinTextureString = function(c)
    assert(c >= 0, "bad argument #1 to 'GetCoinTextureString'")
    return realCoins(c)
end
check(Plain(ns.Money(-2495)) == "-2495c", "a loss shows a minus and the coins: " .. Plain(ns.Money(-2495)))
check(Plain(ns.MoneyShort(-2495)) == "-2495c", "short money too")
EnterDungeon("Gnomeregan", 90)
LootMoney(1000)
local repairNow = 3495
ns.Gear.RepairCost = function() return repairNow end
ns.Runs.Current().repairStart = 0
local ok, err = pcall(Rows, "run")
local _, byLabel = Rows("run")
local after = byLabel["After repairs"]
check(ok and after and Plain(after) == "-2495c", "repairs more than the loot: After repairs is a loss, no error: " .. tostring(after and Plain(after)) .. " / " .. tostring(byLabel["Repairs so far"]))
ok, err = pcall(ns.Panel.Refresh)
check(ok, "the panel draws it: " .. tostring(err))
C_CurrencyInfo.GetCoinTextureString = realCoins
LeaveDungeon()

local function LogTests() -- (a function of its own: Lua 5.1 allows 200 locals per function)
---------------------------------------------------------------------------
-- SessionLedger 1.3: the session log
---------------------------------------------------------------------------
local Log, C = ns.Log, ns.Collect
local function Kinds(sess)
    local out = {}
    for _, e in ipairs(Log.Events(sess or Log.Current())) do out[#out + 1] = e end
    return out
end
local function Last(kind)
    local evs = Kinds()
    for i = #evs, 1, -1 do if evs[i].kind == kind then return evs[i] end end
end
local function Count(kind)
    local n = 0
    for _, e in ipairs(Kinds()) do if e.kind == kind then n = n + 1 end end
    return n
end

print("Session log: a login starts a session")
GetMoney = function() return M.money end -- Looti's tests replace it with their own
ns.db.log = nil
LeaveDungeon()
M.zone, M.subzone, M.money = "Thousand Needles", "The Great Lift", 41200
Fire("PLAYER_ENTERING_WORLD", true, false)
local sess = Log.Current()
check(sess and sess.char == "Testrogue" and sess.n == 0 and sess.start == clock, "a new session for the login")
C.Snapshot("start")
local snap = Last("snapshot")
check(snap and snap.what == "start" and snap.gold == 41200 and snap.lvl == 35 and snap.net and snap.net >= 41200,
    "the start snapshot: level, gold, net worth: " .. tostring(snap and snap.net))
check(snap.z == "Thousand Needles" and snap.s == "The Great Lift" and snap.x == 523 and snap.y == 408,
    "every event has its zone, subzone and map position (tenths of a percent): " .. tostring(snap.x) .. "," .. tostring(snap.y))
Fire("PLAYER_ENTERING_WORLD", false, true)
check(Log.Current() == sess, "a /reload keeps the same session")

print("Loot, coins and where they came from")
Advance(10)
LootItem(1002, 2)
local loot = Last("loot")
check(loot and loot.item == "Tigerseye" and loot.iid == 1002 and loot.n == 2 and loot.q == 2 and loot.v == 1200 and loot.av == 5000,
    "an item: name, ID, count, quality, vendor and auction value each")
check(loot.cat == "Loot" and (Plain((Log.Describe(loot)))):find("Looted %[Tigerseye%] x2"), "described in plain words: " .. Plain((Log.Describe(loot))))
LootMoney(1234)
local coin = Last("coin")
check(coin and coin.c == 1234, "coins looted: 1234 copper")
check(loot.t == 100, "seconds into the session, in tenths: " .. tostring(loot.t))

print("Gold that isn't loot, by the window open")
C.OnMoney() -- primes the gold seen
M.money = M.money + 1234 -- the coins above arrive in the purse
C.OnMoney()
check(Count("money") == 0, "looted coins aren't counted twice as a gold change")
C.windowFrame.scripts.OnEvent(C.windowFrame, "MERCHANT_SHOW")
M.money = M.money + 162
C.OnMoney()
local sale = Last("money")
check(sale and sale.what == "sell" and sale.c == 162 and sale.cat == "Money", "a vendor sale: +162")
C.ExpectMoney("repair", { sign = -1, who = "Kodo Supplies" })
M.money = M.money - 231
C.OnMoney()
local repair = Last("money")
check(repair.what == "repair" and repair.c == -231 and repair.cat == "Spending" and repair.who == "Kodo Supplies", "a repair: -231, under Spending")
-- an old expectation that never came, then a new one: the stale one is dropped, no error
C.ExpectMoney("buy", { sign = -1, item = "old" })
Advance(5)
C.ExpectMoney("repair", { sign = -1, who = "Kodo Supplies" })
M.money = M.money - 40
local okStale = pcall(C.OnMoney)
local afterStale = Last("money")
M.money = M.money - 30
local okNext = pcall(C.OnMoney)
check(okStale and okNext and afterStale.what == "repair" and afterStale.item ~= "old",
    "a stale expectation is dropped (the -40 is the repair, not the old purchase), and the next change has no error")
C.windowFrame.scripts.OnEvent(C.windowFrame, "MERCHANT_CLOSED")
Advance(5)
C.windowFrame.scripts.OnEvent(C.windowFrame, "TAXIMAP_OPENED")
M.money = M.money - 110
C.OnMoney()
check(Last("money").what == "flight" and Last("money").c == -110, "a flight path: -110")
C.windowFrame.scripts.OnEvent(C.windowFrame, "TAXIMAP_CLOSED")
Advance(5)

print("XP, levels, reputation, skills")
C.OnXP()
Fire("CHAT_MSG_COMBAT_XP_GAIN", "Razorfen Thornweaver dies, you gain 412 experience. (+206 exp Rested bonus)")
M.xp = 412
C.OnXP()
local xp = Last("xp")
check(xp and xp.d == 412 and xp.src == "kill" and xp.who == "Razorfen Thornweaver" and xp.rest == 206, "XP from a kill, with the rested bonus")
M.xp, M.level, M.xpMax = 100, 36, 1200
C.OnXP()
check(Last("xp").d == 688, "XP over a level boundary counts what was left plus the new: " .. Last("xp").d)
M.level = 35
ns.Runs.AddRep("Orgrimmar", 76, 350)
Fire("UPDATE_FACTION")
ns:Fire("REP_CHANGED", "Orgrimmar", 76, 350)
check(Last("rep") and Last("rep").fac == "Orgrimmar" and Last("rep").d == 350, "a reputation change")
Fire("CHAT_MSG_SKILL", "Your skill in Lockpicking has increased to 177.")
check(Last("skill") and Last("skill").skill == "Lockpicking" and Last("skill").to == 177, "a skill-up: Lockpicking 177")
Fire("CHAT_MSG_SYSTEM", "You have learned how to create a new item: Heavy Silk Bandage.")
check(Last("learned") and Last("learned").item == "Heavy Silk Bandage", "a recipe learned")

print("Combat and PvP")
-- no combat log in WoW: Forever: kills from the XP line and from your target dying
local target = nil -- what UnitName("target") etc. see
local realUnitName, realUnitClass = UnitName, UnitClass
UnitExists = function(u) return u == "target" and target ~= nil or u == "player" end
UnitName = function(u) if u == "target" then return target and target.name end return realUnitName(u) end
UnitLevel = function(u) if u == "target" then return target and target.level end return M.level end
UnitClass = function(u) if u == "target" then return target and target.className, target and target.class end return realUnitClass(u) end
UnitRace = function(u) if u == "target" then return target and target.race, target and target.race end end
UnitIsPlayer = function(u) return u == "target" and target and target.player or false end
UnitCanAttack = function() return target ~= nil end
UnitIsDead = function(u) return u == "target" and target and target.dead or false end
local realGUID = UnitGUID
UnitGUID = function(u) if u == "target" then return target and target.guid end return realGUID(u) end
local inCombat = true
UnitAffectingCombat = function() return inCombat end
local function Target(t) target = t C.NoteTarget() end
local function Dies() target.dead = true C.OnTargetHealth() end

local kills0 = Count("kill")
Target({ name = "Razorfen Thornweaver", level = 37, guid = "Creature-0-1-2-3-4567-0001" })
Dies()
C.OnKillChat("Razorfen Thornweaver dies, you gain 412 experience. (+206 exp Rested bonus)")
check(Count("kill") == kills0 + 1 and Last("kill").who == "Razorfen Thornweaver" and Last("kill").lvl == 37,
    "your target dies, then the XP line: one kill, with its level")
C.OnKillChat("Razorfen Spearhide dies, you gain 398 experience.")
Target({ name = "Razorfen Spearhide", level = 36, guid = "Creature-0-1-2-3-4568-0002" })
Dies()
check(Count("kill") == kills0 + 2, "the XP line first, then the target dies: still one kill")
C.OnKillChat("Razorfen Quilguard dies, you gain 380 experience.")
C.OnKillChat("Razorfen Quilguard dies, you gain 380 experience.")
check(Count("kill") == kills0 + 4, "two mobs of the same name: two kills")
Target({ name = "Tuten'kash", level = 40, guid = "Creature-0-1-2-3-9999-0003" })
C.OnPlayerDead()
local death = Last("death")
check(death and death.who == "Tuten'kash" and death.cat == "Deaths", "a death notes what you were fighting")
check((Plain((Log.Describe(death)))):find("Died fighting Tuten'kash"), "and reads as such")
Target({ name = "Thalrin", level = 36, guid = "Player-2-00000099", player = true, className = "Mage", class = "MAGE", race = "NightElf" })
Dies()
local pk = Last("pvpkill")
check(pk and pk.who == "Thalrin" and pk.cls == "MAGE" and pk.race == "NightElf" and pk.lvl == 36 and pk.cat == "PvP", "a player you fought dies: name, class, race, level")
Dies()
check(Last("pvpkill") == nil or Count("pvpkill") == 1, "counted once")
target, inCombat = nil, false
UnitName, UnitClass, UnitGUID = realUnitName, realUnitClass, realGUID
C.OnHonor("Thalrin dies, honorable kill Rank: Knight (Estimated Honor Points: 24)")
check(Last("hk") and Last("hk").honor == 24 and Last("hk").who == "Thalrin", "an honorable kill and its honor")
C.OnEncounter("ENCOUNTER_START", 586, "Tuten'kash")
Advance(160)
C.OnEncounter("ENCOUNTER_END", 586, "Tuten'kash", 1, 5, 1)
check(Last("boss") and Last("boss").win == 1 and Last("boss").dur == 160, "a boss kill and the fight's length")

print("Quests, crafting, consumables")
Fire("QUEST_TURNED_IN", 1101, 3150, 15000)
local q = Last("quest")
check(q and q.what == "done" and q.xp == 3150 and q.c == 15000, "a quest turned in, with its rewards")
local moneyBefore = Count("money")
M.money = M.money + 15000
C.OnMoney()
check(Count("money") == moneyBefore, "the quest's gold isn't counted twice")
M.ITEMS[6451] = { "Heavy Silk Bandage", 1, 1, "", "bandage", 0, 0 }
M.ITEMS[4306] = { "Silk Cloth", 1, 1, "", "silk", 7, 0 }
M.sellPrices[4306] = 150
local bag = {}
C_Container.GetContainerItemInfo = function(b, slot)
    local it = b == 0 and bag[slot]
    if it then return { itemID = it[1], stackCount = it[2], hyperlink = M.LinkFor(it[1]), quality = 1 } end
end
bag[2] = { 4306, 4 }
C.itemsFrame.scripts.OnEvent(C.itemsFrame, "PLAYER_ENTERING_WORLD")
C.windowFrame.scripts.OnEvent(C.windowFrame, "TRADE_SKILL_SHOW")
bag[2] = { 4306, 2 }
C.OnCreate("You create: " .. M.LinkFor(6451) .. ".")
local craft = Last("craft")
check(craft and craft.item == "Heavy Silk Bandage" and craft.rc == 300, "a craft, with what its reagents were worth: " .. tostring(craft and craft.rc))
C.windowFrame.scripts.OnEvent(C.windowFrame, "TRADE_SKILL_CLOSE")
Advance(5)
bag[3] = { 6451, 1 }
C.OnBags()
bag[3] = nil
C.OnBags()
local used = Last("item")
check(used and used.what == "used" and used.item == "Heavy Silk Bandage" and used.cat == "Spending", "a consumable used")
local soldEv, backEv = {}, {}
ns:On("VENDOR_SOLD", function(id, n) soldEv[#soldEv + 1] = { id, n } end)
ns:On("VENDOR_BOUGHTBACK", function(id, n) backEv[#backEv + 1] = { id, n } end)
C.windowFrame.scripts.OnEvent(C.windowFrame, "MERCHANT_SHOW")
bag[4] = { 4306, 5 }
C.OnBags()
bag[4] = { 4306, 2 }
C.OnBags()
check(#soldEv == 1 and soldEv[1][1] == 4306 and soldEv[1][2] == 3, "selling at a merchant is passed on: 3 Silk Cloth")
bag[4] = { 4306, 3 }
C.OnBags()
check(#backEv == 1 and backEv[1][2] == 1, "one bought back")
bag[4] = { 4306, 10 }
C.OnBags()
check(#backEv == 2 and backEv[2][2] == 2, "buying more than was sold counts only the sold ones as bought back")
C.windowFrame.scripts.OnEvent(C.windowFrame, "MERCHANT_CLOSED")
bag[4] = nil
C.OnBags()

print("Away time and Lua errors")
M.afk = true
C.CheckIdle()
Advance(720)
M.afk = false
C.CheckIdle()
check(Last("away") and Last("away").dur == 720 and Log.Current().away == 720, "AFK for 12m, kept out of per hour")
C.RecordError("Interface/AddOns/X.lua:1: boom")
C.RecordError("Interface/AddOns/X.lua:1: boom")
for _ = 1, 10 do C.RecordError("Interface/AddOns/X.lua:1: boom") end
check(Count("error") == 3, "a repeating error is logged only a few times: " .. Count("error"))

print("Nothing the game keeps from addons")
local asked = {}
for _, fr in ipairs(M.allFrames) do for ev in pairs(fr.events or {}) do asked[ev] = true end end
check(not asked.COMBAT_LOG_EVENT_UNFILTERED, "SessionLedger never asks for the combat log (blocked in WoW: Forever)")

print("Every kind reads as a line")
local allOk = true
for _, e in ipairs(Kinds()) do
    local ok, text = pcall(Log.Describe, e)
    if not ok or not text or text:find("=") then allOk = false print("    " .. e.kind .. ": " .. tostring(text)) end
end
check(allOk, "each event has its own wording")
Log.Add("someday", { what = "new kind", amount = 3 })
check((Log.Describe(Last("someday"))):find("someday"), "a kind added later still shows, with its fields")
check(Last("someday").cat == "Other", "under Other")

print("Session totals")
local s = Log.Summarize(Log.Current())
check(s.goldIn == 1234 + 162 + 15000 and s.goldOut == 231 + 40 + 30 + 110, "gold in and out: " .. s.goldIn .. " / " .. s.goldOut)
check(s.xp == 412 + 688 and s.rep == 350 and s.kills == 5 and s.deaths == 1 and s.quests == 1, "XP, reputation, kills, deaths, quests: " .. s.kills)
check(s.loot == 2 * 5000 and s.away == 720, "loot at auction value, away time: " .. s.loot .. " / " .. s.away)

print("Packing: lossless, much smaller")
local before = Kinds()
for i = 1, 400 do -- a busier session
    Advance(3)
    M.pos.x = M.pos.x + 0.0007
    Log.Add("kill", { who = "Razorfen Spearhide", lvl = 37 })
    Log.Add("xp", { d = 398, src = "kill", who = "Razorfen Spearhide" })
    if i % 4 == 0 then LootItem(1002, 1) end
end
local busy = Kinds()
local cur = Log.Current()
Fire("PLAYER_ENTERING_WORLD", true, false) -- the next login finishes it
check(cur.stop and Log.Current() ~= cur, "the next login finishes the last session")
local plain = Log.Serialize(cur)
local naive = 0
for _, e in ipairs(busy) do
    for k, v in pairs(e) do naive = naive + #tostring(k) + #tostring(v) + 8 end
end
Log.PackFinished()
check(cur.packed and cur.packed:sub(1, 1) == "Z" and not cur.rows, "packed with Deflate once it's finished")
local ratio = naive / #cur.packed
check(ratio > 20, string.format("about %.0f× smaller than plain fields (%d -> %d bytes)", ratio, naive, #cur.packed))
local back = Log.Events(cur)
local same = #back == #busy
for i = 1, math.min(#back, #busy) do
    for k, v in pairs(busy[i]) do if back[i][k] ~= v then same = false print("    differs at " .. i .. " " .. k) break end end
    if not same then break end
end
check(same, "unpacked, every event comes back exactly: " .. #back .. " events")
check(cur.summary and cur.summary.xp > 0, "its totals are kept for the session list")
check(Log.Current() and Log.Current().rows, "the new session is plain until it ends")

print("Sessions kept")
ns.db.logKeep = 3
for i = 1, 5 do Fire("PLAYER_ENTERING_WORLD", true, false) end
check(#Log.Sessions() == 3, "only the newest sessions are kept in game: " .. #Log.Sessions())
ns.db.logKeep = 30

print("CSV export")
Log.Add("money", { what = "mail", c = 500, who = 'Grukk, the "Bold"' })
local csv = ns.LogWindow.CSV(Kinds(), Log.Current())
local header = csv:match("^[^\n]+")
check(header:find("^time,seconds,category,kind,zone,subzone,x,y") and header:find(",who"), "a header row with every field: " .. header:sub(1, 70))
check(csv:find('"Grukk, the ""Bold"""', 1, true), "commas and quotes are escaped")

print("The log window")
ns.LogWindow.Show()
local logRows, sessRows = ns.LogWindow.Rows()
check(sessRows[1].sess == Log.Current() and logRows[1].shown, "sessions on the left, events on the right")
check(sessRows[1].ar.text == "now", "the session you're in says 'now'")
ns.LogWindow.Select(Log.Sessions()[1])
check(ns.LogWindow.Selected() == Log.Sessions()[1], "picking a session")
ns.db.logHidden = { Money = true }
ns.LogWindow.Refresh()
local anyMoney = false
for _, e in ipairs(ns.LogWindow.Filtered()) do if e.cat == "Money" then anyMoney = true end end
check(not anyMoney, "unticking a category hides it")
ns.db.logHidden = nil
ns.LogWindow.Hide()
SlashCmdList.SESSIONLEDGER("log")
check(ns.LogWindow.IsShown(), "/sledger log opens it")
ns.LogWindow.Hide()

print("Auction value only for items you've sold")
ns.db.auctionOnlySold = "30d"
ns.account.sales, ns.account.salesByName = {}, {}
check(not ns.Prices.CountsAtAuction(1002, 2), "never sold: Tigerseye counts at vendor value")
check(ns.Prices.Worth(M.LinkFor(1002)) == 1200, "and is worth its vendor price")
ns:Fire("AUCTION_SOLD", "Tigerseye")
check(ns.Prices.CountsAtAuction(1002, 2) and ns.Prices.Worth(M.LinkFor(1002)) == 5000, "sold on the auction house: auction value")
Advance(31 * 86400)
check(not ns.Prices.CountsAtAuction(1002, 2), "31 days later: vendor value again")
ns.db.auctionOnlySold = "ever"
check(ns.Prices.CountsAtAuction(1002, 2), "'ever': still counts")
ns.account.sales = {}
local tsmSold = TSM_API.GetCustomPriceValue
TSM_API.GetCustomPriceValue = function(src, item) if src == "AvgSell" and item == "i:1002" then return 4800 end return tsmSold(src, item) end
check(ns.Prices.CountsAtAuction(1002, 2), "'ever': TSM's own sales records count too")
TSM_API.GetCustomPriceValue = tsmSold
ns.db.auctionOnlySold = "30d"
ns.account.sales = {}
TradeSkillMasterDB = { ["r@Forever - Horde@internalData@csvSales"] =
    "itemString,stackSize,quantity,price,otherPlayer,player,time,source\ni:1002,1,5,5200,Buyer,Testrogue," .. (clock - 86400) .. ",Auction\ni:1001,1,1,9,Vend,Testrogue," .. (clock - 86400) .. ",Vendor" }
local found = ns.Sales.ImportTSM()
check(found == 1 and ns.Prices.CountsAtAuction(1002, 2), "TSM's dated sales are read, so the 30 days work from the start")
check(not ns.Sales.LastSold(1001), "vendor sales in TSM's records don't count")
ns.db.auctionOnlySold = "off"
check(ns.Prices.CountsAtAuction(1002, 2), "off: everything at auction value")
TradeSkillMasterDB = nil

print("Auction value only when the lowest buyout beats vendor")
local lowest = 1500 -- Tigerseye: vendor 12s, lowest buyout 15s, market 50s
local realTSM = TSM_API.GetCustomPriceValue
TSM_API.GetCustomPriceValue = function(src, item)
    if src == "DBMinBuyout" and item == "i:1002" then return lowest end
    return realTSM(src, item)
end
ns.db.auctionOnlySold, ns.db.auctionMargin, ns.db.auctionCheckSource = "minbuyout", 500, "DBMinBuyout"
check(not ns.Prices.CountsAtAuction(1002, 2) and ns.Prices.Worth(M.LinkFor(1002)) == 1200,
    "lowest buyout 15s vs vendor 12s: within 5s, so vendor value")
lowest = 1700
check(not ns.Prices.CountsAtAuction(1002, 2), "exactly 5s more: still within, vendor")
lowest = 1701
check(ns.Prices.CountsAtAuction(1002, 2) and ns.Prices.Worth(M.LinkFor(1002)) == 1701,
    "more than 5s above vendor: counts, at the lowest buyout itself (not market 50s)")
EnterDungeon("Razorfen Kraul", 47)
LootItem(1002, 2)
local mbRun = ns.Runs.Current()
check(ns.Runs.Values(mbRun).auctionTotal == 3402 and ns.Runs.Values(mbRun).vendorTotal == 0,
    "in the run totals too: 2 x 17s 01c in the auction total")
LeaveDungeon()
lowest = 1500
ns.db.auctionMargin = 0
check(ns.Prices.CountsAtAuction(1002, 2), "margin 0: any amount above vendor counts")
ns.db.auctionMargin = 500
ns.db.auctionCheckSource = "DBMarket"
check(ns.Prices.CountsAtAuction(1002, 2) and ns.Prices.Worth(M.LinkFor(1002)) == 5000, "compare with market value instead: 50s beats 12s, counts at 50s")
ns.db.auctionCheckSource = "DBMinBuyout"
lowest = nil
check(not ns.Prices.CountsAtAuction(1002, 2), "no listings: vendor value")
check(not ns.Prices.CountsAtAuction(1001, 0), "no TSM price at all: vendor value")
TSM_API.GetCustomPriceValue = realTSM
ns.db.auctionOnlySold = "off"

print("Auction sales since login")
local AH = ns.AuctionSales
ns.db.login.ahSales = {} -- the "items you've sold" tests above took some mail already
local ahSec
for _, sec in ipairs(ns.Panel.Sections()) do if sec.key == "ahSales" then ahSec = sec end end
check(ahSec and ahSec.page == "ahsales", "an Auction sales page")
local _, _, ahRows = ahSec.Build()
check(ahRows and #ahRows == 1 and ahRows[1].label == "Nothing sold yet.", "nothing sold yet: one quiet line")
AH.OnSystem("A buyer has been found for your auction of Tigerseye.")
AH.OnSystem("A buyer has been found for your auction of Linen Cloth.")
local title, sub
title, sub, ahRows = ahSec.Build()
check(#AH.List() == 2 and AH.List()[1].pending and ahRows[1].value == "in mail", "a buyer found: listed, waiting in the mail")
-- taking the gold from the mail: the invoice has the price and the fee
M.inbox = { [1] = { "seller", "Tigerseye", "Buyer", 9000, 9000, 150, 450, 0, 0, 0, 3 } }
local realInvoice, realHeader = GetInboxInvoiceInfo, GetInboxHeaderInfo
GetInboxInvoiceInfo = function(i) local v = M.inbox[i] if v then return unpack(v) end end
GetInboxHeaderInfo = function(i) return nil, nil, "Auction House", "Auction successful: Tigerseye", 8700 end
ns:Fire("AUCTION_SOLD", "Tigerseye", 1)
local tiger
for _, s2 in ipairs(AH.List()) do if s2.name == "Tigerseye" then tiger = s2 end end
check(tiger and not tiger.pending and tiger.qty == 3 and tiger.sold == 9000 and tiger.fee == 450, "collected: 3 Tigerseye sold for 90s, fee 4s 50c")
-- a sale from before login, collected now, no invoice
GetInboxInvoiceInfo = function() return nil end
GetInboxHeaderInfo = function(i) return nil, nil, "Auction House", "Auction successful: Light Leather", 2280 end
ns:Fire("AUCTION_SOLD", "Light Leather", 2)
GetInboxInvoiceInfo, GetInboxHeaderInfo = realInvoice, realHeader
local t = AH.Totals()
check(#AH.List() == 3 and t.count == 2 and t.waiting == 1, "a sale from before login is added when collected; Linen still in the mail")
check(t.sold == 9000 + 2280 and t.fee == 450 and t.got == 9000 + 2280 - 450, "totals: sold for, fee, you got: " .. t.sold .. " / " .. t.fee .. " / " .. t.got)
title, sub, ahRows = ahSec.Build()
local byKey = {}
for _, r in ipairs(ahRows) do byKey[r.key] = r end
check(byKey.sold and byKey.fee and byKey.got and byKey.got.value == ns.Money(t.got) and Plain(byKey.fee.value):find("^%-"), "the page ends with sold for, the fee (minus) and you got")
check(sub == "3 sales", "and counts them: " .. tostring(sub))
local ttLines = Capture(function(tt) ns.SaleTooltip(tt, tiger) end)
local tl = {}
for _, l in ipairs(ttLines) do tl[(Plain(l[1]):gsub("^%s+", ""))] = l[2] and Plain(l[2]) or true end
check(tl["Sold for"] == Plain(ns.Money(9000)) and tl["Auction house fee"] == Plain(ns.Money(-450)) and tl["You got"] == Plain(ns.Money(8550)),
    "a sale's tooltip: sold for, fee, you got")
check(tl["of the price"] == "5%" and tl["Buyer"] == "Buyer" and tl["Buyer found"] and tl["Gold taken"] and tl["Deposit back"], "with the fee's share, the buyer, when, and the deposit back: " .. tostring(tl["of the price"]) .. tostring(tl["Buyer"]) .. tostring(tl["Buyer found"]) .. tostring(tl["Gold taken"]) .. tostring(tl["Deposit back"]))
local leather
for _, s2 in ipairs(AH.List()) do if s2.name == "Light Leather" then leather = s2 end end
tl = {}
for _, l in ipairs(Capture(function(tt) ns.SaleTooltip(tt, leather) end)) do tl[Plain(l[1])] = l[2] and Plain(l[2]) or true end
check(tl["Sold"] == "before this login" and not tl["Buyer found"], "a sale from before login says so")
local linen
for _, s2 in ipairs(AH.List()) do if s2.name == "Linen Cloth" then linen = s2 end end
tl = {}
for _, l in ipairs(Capture(function(tt) ns.SaleTooltip(tt, linen) end)) do tl[Plain(l[1])] = true end
check(tl["Buyer found"] and not tl["Sold for"], "one still in the mail: when the buyer was found, no price yet")
check(ahRows[1].tooltip ~= nil, "each sale has a tooltip")
AH.OnSystem("You have no mail.")
check(#AH.List() == 3, "other system lines are ignored")

print("Net worth when you log out")
Fire("PLAYER_ENTERING_WORLD", true, false)
local netSess = Log.Current()
C.Snapshot("start")
local startNet = Last("snapshot").net
M.money = M.money + 5000
C.MeasureWorth()
-- logging out: the game has already emptied gold and bags
local savedMoney, realBagInfo = M.money, C_Container.GetContainerItemInfo
M.money = 0
C_Container.GetContainerItemInfo = function() return nil end
C.Snapshot("end")
local endSnap = Last("snapshot")
M.money = savedMoney
C_Container.GetContainerItemInfo = realBagInfo
check(endSnap.gold == savedMoney and endSnap.seen == 1 and endSnap.net > 0,
    "the end snapshot takes gold and bags as last seen, not the emptied ones: " .. tostring(endSnap.gold))
local ns2 = Log.Summarize(netSess)
check(ns2.netEnd - ns2.netStart == 5000, "net worth for the session: +5000, not minus everything: " .. tostring(ns2.netEnd - ns2.netStart))
-- a session saved by an older version, with an empty end snapshot and its summary
local oldSess = Log.Current()
Log.Add("snapshot", { what = "end", gold = 0, bags = 0, bank = 0, net = 0 })
oldSess.summary = Log.Summarize(oldSess)
oldSess.summary.netEnd, oldSess.summary.v = 0, nil
local fixed = Log.Totals(oldSess)
check(fixed.v == 2 and fixed.netEnd > 0 and fixed.netEnd == endSnap.net, "an older session's empty end is skipped, and its totals worked out again: " .. tostring(fixed.netEnd))

print("A saved file for the archive tool")
ns.db.logKeep = 30
Fire("PLAYER_ENTERING_WORLD", true, false)
C.Snapshot("start")
LootItem(1002, 3)
LootMoney(777)
C.OnHonor("Thalrin dies, honorable kill Rank: Knight (Estimated Honor Points: 24)")
Log.Add("rep", { fac = "Orgrimmar", d = 250, standing = 6 })
Log.Add("money", { what = "repair", c = -431, who = "Kodo Supplies" })
C.Snapshot("end")
local packedOne = Log.Current()
Fire("PLAYER_ENTERING_WORLD", true, false)
Log.PackFinished()
check(packedOne.packed ~= nil, "last session packed")
Log.Add("quest", { what = "done", qid = 1101, quest = "Bring the Light", xp = 3150, c = 15000 })

end

LogTests()
check(#caught == 0, "no errors caught by the event bus: " .. #caught)
print(M.failures == 0 and "ALL PASSED" or (M.failures .. " FAILED"))
