# Changelog

## 1.3.0 (Dec 13, 2026)
- Session log: every login is a session, and everything in it is logged: loot (with its source), money by
  what it was for, spending and consumables, XP (source, rested), levels, reputation, skill-ups, recipes,
  crafts (with reagent cost), kills, deaths and what killed you, bosses, PvP (killing blows, honorable kills,
  Honor and Rank Points, battlegrounds, flagging), quests, zones, dungeons, flights, group and loot rolls,
  start/end snapshots (level, gold, bags, bank, net worth, played, skills), away time, Lua errors. Each event
  has its time, zone, subzone and map position.
- Log window (`/sledger log`, or "Session log" in History): sessions with their net worth change, totals,
  category filters, search, run bands, details on hover, CSV export.
- Finished sessions are packed losslessly (columns, lookup list, gap encoding, LibDeflate). Last 30 kept.
- `tools/sessionledger_archive.py`: the saved file to a Parquet archive (sessions, events, snapshots).
- Auction value only for items you've sold on the auction house (last 30 days by default, or ever, or off),
  from your auction mail and TSM's records.
- Tests run on LuaJIT (Lua 5.1, as in WoW): `python3 tests/run.py tests/ledger.lua ../Looti_by_D`. 297 checks.

## 1.2.0 (Dec 12, 2026)
- Renamed from DungeonLedger to SessionLedger (`/sledger`); DungeonLedger's saved data carries over.
- Pages, turned with the mouse wheel or the spellbook's page buttons; page order and shown pages per view.
- Reputation page, drawn like Forever's Reputation window; reputation in totals and history.
- Drops and pickpocketing under This run, Outdoors and Since login.
- Fix: a negative "After repairs" no longer throws errors (losses show as a red minus).

## 1.1.0 and 1.0.0 (as DungeonLedger)
- Slide-out drawer for dungeon runs: loot at vendor and auction value, gold, per hour, repairs, notable
  drops, instances this hour, durability, bags, outdoor sessions, history window, Edit Mode placement.
