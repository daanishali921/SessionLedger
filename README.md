# SessionLedger

A slide-out panel that keeps the books for each session in WoW: Forever: loot at vendor and auction value,
gold, reputation, gold per hour, the instance limit, durability, bags, and a history of runs. Touch the edge
of the screen and it slides out; move the mouse away and it slides back. It shows one page at a time:
scroll the mouse wheel over it, or click its page buttons, to turn.

SessionLedger was called DungeonLedger until 1.2. Its runs, history and settings carry over.
1.3 adds the session log and the "items you've sold" auction rule.

Needs **Looti by D** for loot (it counts every item and coin exactly once). **TSM** is optional and
adds auction value.

## Install
Copy this `SessionLedger` folder to `World of Warcraft\_forever_\Interface\AddOns\`, and remove the old
`DungeonLedger` folder (the two must not run together).
To keep DungeonLedger's runs and history, copy its saved-variable files before starting the game, in
`_forever_\WTF\Account\<account>\SavedVariables\` and in each character's
`_forever_\WTF\Account\<account>\<realm>\<character>\SavedVariables\`: `DungeonLedger.lua` to
`SessionLedger.lua`. SessionLedger reads them once and keeps its own from then on.
In game: `/sledger` opens the options. Move it in Edit Mode, like ProgressionToast.

## Pages
| Page | What's on it |
|---|---|
| This run | Dungeon and time inside, gold, items at vendor and auction value, totals, per hour, repairs, reputation; then the run's top drops, "+N more", and pickpocketing |
| Outdoors | The same for loot outside dungeons this login, over the time spent outdoors |
| Reputation | Every faction that moved this run (or this outdoor session), drawn like the Reputation window: name, change, and the window's own bar with the standing inside. Hover for the numbers, per hour and how far to the next standing; click to watch it on the experience bar |
| Since login | The same totals and drops for the whole login, plus how many dungeon runs |
| Character | Instances this hour, durability and repair cost, bag space and junk value |
| Recent runs | The last finished runs (hover for the details) and a link to the history window |

- In a dungeon: This run, Reputation, Since login, Character. Outside: Outdoors, Reputation, Since login,
  Character, Recent runs.
- The order is yours, separately for each: Options > SessionLedger > Pages (arrows to move, tick to show).
  "In dungeons: add the Outdoors page" and Recent runs can be added in dungeons there too.
- The panel keeps its tallest page's height, so it never jumps while you turn. A page with nothing on it is
  skipped. Past the last page it goes back to the first (can be turned off). It opens on the page you left,
  per view (can be turned off).
- The wheel only turns pages while the panel is out, so it never takes camera zoom. Keys for the next and
  previous page: Key Bindings > AddOns > SessionLedger.

The art is the game's own: Blizzard's dialog background and tooltip border, coin icons, item links,
the spellbook's page buttons, and the Reputation window's bar (ColoredProgressBarTemplate) in the
standing colours, with the same fallbacks as ProgressionToast when a client doesn't have them.

## Session log
Every login is a session, and everything in it is logged, whether or not the panel shows it yet:
- **Loot:** every item and coin, its value, and what it came from (a corpse and whose, a pickpocket, a
  herb or ore node, skinning, fishing, a lockbox or other container). Opening a container.
- **Money:** vendor sales, auction sales, refunds and other mail, trades with players.
- **Spending:** repairs, vendor purchases, class trainers, flight paths, auction deposits and purchases,
  postage, consumables used (potions, food, bandages, poisons).
- **Progress:** XP with its source (kill, quest, exploring) and rested bonus, level-ups, reputation.
- **Professions:** skill-ups (weapons, professions, lockpicking), recipes learned, crafts with what their
  reagents were worth, reagents used.
- **Combat:** kills, your deaths and what you were fighting, dungeon bosses (kills, wipes, fight length).
  WoW: Forever keeps the combat log from addons, so kills come from the XP line and from your target
  dying while you fight it.
- **PvP:** players killed while you fought them (name, class, race, level), deaths to players, honorable kills,
  Honor and Rank Points, battlegrounds (result and your scoreboard line), PvP flagging.
- **Quests** accepted, turned in (with XP and gold), abandoned. **Places:** zones, subzones and contested
  zones, dungeon entries, leaves and resets, flights and how long they took. **Group:** who joins and
  leaves, your loot rolls and what you won.
- **Snapshots** at the start and end: level, gold, bags and bank at what they're worth, net worth, time
  played, skills, Honor and Rank Points. **Away time** (AFK, or 5 minutes without moving or acting), kept
  out of per-hour figures. **Lua errors**, recorded quietly (a few of each per session).

Every event has its time, the zone and subzone, and your map position.

`/sledger log` (or "Session log" in the history window) shows the sessions on the left, with each one's
net worth change, and the chosen session's events on the right: its totals, a checkbox per category,
a search box, dungeon runs as bands, and details on hover. **Export...** gives a CSV of what's shown.

**Storage.** The session you're in is kept as plain rows, so a crash or `/reload` loses nothing. At the
next login, the finished session is packed: one column per field, text kept once in a lookup list,
steady numbers (time, position) as the change from the one before, then Deflate (LibDeflate) and a
print-safe encoding. Nothing is lost, and it's usually 30-40× smaller. The last 30 sessions are kept in
game (up to 5,000 events each).

**Out of the game.** WoW writes the saved file at logout or `/reload`. `tools/sessionledger_archive.py`
(in the development folder, not the addon) reads it and adds every session to a Parquet archive:
`sessions`, `events` and `snapshots` tables, ready for pandas. Run it again any time; it only adds what's new.

**Adding a collector:** a new file in `Data\Collect\` that calls `ns.Log.Add(kind, fields)` when something
happens, and `ns.Log.Kind({ key, cat, Text = function(e) return text, value end, Sum = ... })` for how it
reads. Add it to the .toc. A kind with no wording yet still shows (under Other) and exports.

## Which items count at auction value
Options > Auction value, one of:
- **Sold on the auction house in the last 30 days** (the default) or **ever**: an item counts at auction
  value only if you've sold it there. Sales come from the "Auction successful" mails you take, and from
  the dated sales TSM keeps (TSM's average sell price counts for "ever").
- **Lowest buyout beats vendor by more than a margin**: an item counts at auction value only if TSM's
  lowest buyout is more than the margin (5 silver by default, 0-100s) above its vendor price; within
  the margin it counts at vendor value. An item that passes counts at that lowest buyout. The price
  compared (and counted) can be changed (market value, recent...).
- **Every item.**
Anything else counts at vendor value, since that's what you'd really get. Applies to the totals, new
history entries, net worth and the log. Except under the lowest-buyout rule, the auction value counted is
the Price chosen above it.

## Edges and the tab
It can hide behind any screen edge: right, left, top (slides down) or bottom (slides up), or the nearest one
(the default). Pick one in Edit Mode or the options and it moves flush against that edge.

It slides out when the mouse touches that edge, or when you hover the small tab. Both can be switched off;
then open it with the tab, a key (Key Bindings > AddOns > SessionLedger) or `/sledger toggle`.
The tab can sit at the start, middle or end of the edge.

In Edit Mode the panel stays open where it will appear, the strip that slides it out is highlighted with an
arrow showing the way it slides, the tab is shown in place, and "Preview the slide" plays the movement once.

## History
The book on the panel (or "Open the history..." under Recent runs, or `/sledger history`) opens a window
with every finished dungeon run and every earlier outdoor session: when, where, time, vendor total,
auction total and per hour, with the details (items and reputation) on hover and a summary at the top.
Each login's outdoor session is saved there when you next log in (or with `/sledger newsession`).

## Totals
Each item counts in one total only. **Auction total**: the items that count at auction value (TSM has a
price, and the rule in Options > Auction value lets it count). **Vendor total**: every other item, at vendor
price. Gold looted is its own line and isn't in either. Per hour and "after repairs" go by gold plus both.
History entries from before 1.3.1 kept gold and every item in both totals; they're greyed in the history.

**Height and scrolling.** The drawer never grows taller than the height you give it (420 by default): in
Edit Mode drag the gold bar on its bottom edge (the top, when it's attached to the bottom of the screen),
or use the Height slider. A page that doesn't fit scrolls, with a thin scroll bar you can drag. The mouse
wheel works like a book: it scrolls the page, and at the end, after a short pause, the next notch turns
the page (turning back opens the previous page at its end). Pages that fit turn at once, as before.
Shift + wheel always turns the page.

**Auction sales** (a page of its own): what you've sold on the auction house since login. A sale shows
as soon as a buyer is found ("in mail"), and gets its price once you take the gold from the mail: the
invoice gives how many, what it sold for and the auction house's fee. A sale from before you logged in
is added when you take its gold. At the bottom: Sold for, Auction house fee, You got. Hover a sale for its
details: sold for (and each), the fee and its share of the price, you got (and each), the deposit back,
when the buyer was found and when you took the gold, and the buyer.

**Sold to a vendor.** Hover the vendor total once you've sold some of your loot to a vendor: the tooltip
lists what's still in your bags, and a second tooltip beside it (away from the panel) lists what you've
sold, in green. An item with some sold and some not is in both, with its counts. Only items looted in that
run or session count; selling things you already had doesn't. An item sold to a vendor counts in the
vendor total at its vendor price, even if it would count at auction, since that's what you got for it.
Buying it back moves it back. Finished runs keep what was sold.
Anything can be switched off: whole sections, single lines, the title, the edge tab and the section
headings (`/sledger display`). A section with nothing left in it disappears.

## How a run works
A run starts when you zone into a dungeon or raid. Leaving (dying and running back, stepping out to repair)
only pauses it; the time outside isn't counted. It ends when you go into a different instance, reset it,
use `/sledger newrun`, or stay out 15 minutes. Gold from the mailbox never counts as loot.

## Reputation
Every reputation change is counted per faction, in the run (or outdoor session) and the login, the way
Forever's Reputation window reads factions. Losses count too (shown in red). A header with no bar of its own
("Horde") is counted from the chat line. A finished run keeps its total and its top factions.

## Instances this hour
WoW: Forever allows 5 instance entries an hour (hotfix of Nov 20, 2026). Going back into the same instance
doesn't count; a reset does. Blizzard hasn't said whether it's per character or per account, so both
the limit and what's counted are settings (default: every character on the account).

## Commands
| Command | What it does |
|---|---|
| `/sledger` | Open the options |
| `/sledger show` / `hide` | Keep it out, even outside dungeons, or stop |
| `/sledger toggle` | Open or close it (also a key binding) |
| `/sledger next` / `prev` | Turn the page (also key bindings) |
| `/sledger pages` | Page order |
| `/sledger log` | The session log |
| `/sledger pin` / `unpin` | Keep it open, or let it slide away |
| `/sledger unlock` / `lock` | Move and resize outside Edit Mode |
| `/sledger history` | Open the history window |
| `/sledger newrun` | End this run and start a new one |
| `/sledger newsession` | Save the outdoor session and start a new one |
| `/sledger exclude` / `include` | Blacklist an item from the auction total, or undo |
| `/sledger blacklist` | List blacklisted items |
| `/sledger clearhistory` | Forget finished runs |
| `/sledger display` | Choose what's shown |
| `/sledger reset` | Restore default settings |

`/dledger` still works, while you get used to the new name.

## How it's built
```
Core.lua            settings (SessionLedgerDB per character, SessionLedgerAccountDB for the instance count),
                    carrying over DungeonLedger's data, event bus, money and number helpers
UI.lua, Snap.lua    widget kit and Edit Mode snapping, shared with ProgressionToast
Data\Prices.lua     vendor price, TSM auction price
Data\Pickpocket.lua tells a Pick Pocket loot window from a corpse
Data\Feed.lua       listens to Looti by D's loot feed -> ITEM_LOOTED, MONEY_LOOTED
Data\Gear.lua       durability and repair cost
Data\Bags.lua       free slots and junk value
Data\Runs.lua       the current run, outdoor session, since-login totals (loot and reputation), history
Data\Lockouts.lua   instance entries this hour
Data\Reputation.lua reputation changes -> REP_CHANGED; standing names, colours and bar numbers
Data\Sales.lua      items you've sold on the auction house (mail, TSM's records) for the auction rule
Data\Log.lua        the session log: sessions, events, packing (columns, lookup list, Deflate)
Data\Collect\*.lua  one collector per kind of activity: Loot, Money, Items, Progress, Combat, World,
                    Snapshots (and away time), Errors; Common has what they share
Libs\               LibStub and LibDeflate (zlib license)
Panel.lua           the drawer: hover strip, slide, tab, pages, page turning, section layout
Pages.lua           the pages (one line each)
HistoryWindow.lua   the history window
LogWindow.lua       the session log window and CSV export
Sections\*.lua      one file per section; each calls ns:RegisterSection(...) with its page
Mover.lua           Edit Mode box, drag, snap, resize, settings dialog
Options.lua         settings panel, display page, auction page, slash commands
OptionsPages.lua    the Pages options: order, shown pages, turning
Bindings.xml        key bindings: open/close, next page, previous page
```
Modules only talk through `ns:On(event, fn)` / `ns:Fire(event, ...)`:
`INIT`, `ENTERING_WORLD`, `ITEM_LOOTED`, `MONEY_LOOTED`, `REP_CHANGED`, `RUN_STARTED`, `RUN_FINISHED`,
`INSTANCE_ENTERED`, `INSTANCE_LEFT`, `INSTANCE_RESET`, `DATA_CHANGED`, `SETTINGS_CHANGED`,
`AUCTION_SOLD`, `LOG_ADDED`, `LOG_SESSION_STARTED`, `LOG_SESSION_FINISHED`, `LOG_LOGOUT`.

## Adding a section
1. Create `Sections\MySection.lua`:
```lua
local ADDON, ns = ...
ns:RegisterSection({
    key = "mine", name = "My section", order = 90,   -- order sets where it sits on its page
    page = "character",                               -- which page it's on
    lines = { { key = "thing", name = "Something" } }, -- what can be switched off in the options
    Build = function()
        -- return nil to hide it; rows: { key, label, value, labelColor, valueColor, link, tooltip = fn(tt),
        -- onClick = fn(button), bar = { fill, r, g, b, text } }
        return "Header", "right side of the header", { { key = "thing", label = "Something", value = "42" } }
    end,
})
```
2. Add `Sections\MySection.lua` to `SessionLedger.toc` (before `Mover.lua`).

It gets a show/hide checkbox for itself and each of its lines in the options automatically.

## Adding a page
Add `ns:RegisterPage({ key = "mypage", name = "My page", views = { dungeon = true, outdoor = true } })`
to `Pages.lua`, and give sections `page = "mypage"`. It's added at the end of each view's order, and gets
a row in the Pages options.

## Tests
From this folder, with Looti_by_D next to it: `python3 tests/run.py tests/ledger.lua ../Looti_by_D`
(needs `pip install lupa`). It runs on LuaJIT, the same Lua version (5.1) as WoW. 358 checks.
