#!/usr/bin/env python3
"""SessionLedger archive: turns SessionLedger's saved file into analysis-ready tables.

Reads one or more SessionLedger.lua saved-variable files (WTF\\Account\\<account>\\<realm>\\
<character>\\SavedVariables\\SessionLedger.lua), unpacks every session of the session log
(packed or not), and adds them to a Parquet archive. Sessions already in the archive are
skipped, so it can be run again and again; nothing is ever lost once archived.

Tables (one Parquet file each, in the archive folder):
  sessions.parquet   one row per login: character, realm, start, end, played and away time,
                     gold in and out, loot value, net worth at start and end, XP, reputation...
  events.parquet     one row per thing that happened: session, timestamp, seconds into the
                     session, category, kind, zone, subzone, map x/y, and a column per detail
                     (item, iid, q, n, v, av, c, src, who, lvl, cls, race, fac, d, ...), empty
                     where it doesn't apply
  snapshots.parquet  the start and end snapshots: level, gold, bags, bank, net worth, played,
                     honor, rank points, skills

Usage:
  python sessionledger_archive.py <SessionLedger.lua> [more files...] --out <archive folder> [--csv]

Needs: pip install lupa pandas pyarrow
"""
import argparse
import datetime as dt
import os
import zlib

import pandas as pd
from lupa import luajit21

FORMAT = "SLLOG1"
ALPHABET = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789()"
SIX = {c: i for i, c in enumerate(ALPHABET)}

# Kinds -> category, as in the addon (a kind not listed here is "Other").
CATEGORY = {
    "loot": "Loot", "coin": "Loot", "open": "Loot",
    "money": "Money", "mailitem": "Money", "trade": "Money",
    "item": "Spending", "rep": "Reputation", "xp": "XP", "level": "XP",
    "skill": "Professions", "learned": "Professions", "craft": "Professions",
    "kill": "Kills", "boss": "Kills", "death": "Deaths",
    "pvpkill": "PvP", "hk": "PvP", "bg": "PvP", "bgjoin": "PvP", "bgleave": "PvP", "pvpflag": "PvP", "currency": "PvP",
    "quest": "Quests", "zone": "Places", "subzone": "Places", "instance": "Places", "run": "Places", "flight": "Places",
    "group": "Group", "roll": "Group", "snapshot": "Snapshots",
}


def category(kind, row):
    if kind == "money" and (row.get("c") or 0) < 0:
        return "Spending"
    if kind == "item":
        return {"used": "Spending", "reagent": "Professions"}.get(row.get("what"), "Money")
    if kind == "death" and row.get("pvp") == 1:
        return "PvP"
    return CATEGORY.get(kind, "Other")


def decode_for_print(s):
    """LibDeflate:DecodeForPrint: 4 characters -> 3 bytes, then the last few bits."""
    s = s.strip()
    out, i, n = bytearray(), 0, len(s)
    while n - i >= 4:
        x = SIX[s[i]] + SIX[s[i + 1]] * 64 + SIX[s[i + 2]] * 4096 + SIX[s[i + 3]] * 262144
        out += bytes((x & 255, (x >> 8) & 255, (x >> 16) & 255))
        i += 4
    cache = bits = 0
    while i < n:
        cache += SIX[s[i]] << bits
        bits += 6
        i += 1
        while bits >= 8:
            out.append(cache & 255)
            cache >>= 8
            bits -= 8
    return bytes(out)


def deserialize(text):
    """Log.Deserialize: the packed text back into rows and the lookup list."""
    lines = text.split("\n")
    if lines[0] != FORMAT:
        raise ValueError("unknown format")
    words = lines[1].split("\x1f") if lines[1] != "" else []
    fields = [tuple(spec.split(":")) for spec in lines[2].split(",") if spec]
    count = int(lines[3] or 0)
    rows = [{} for _ in range(count)]
    for fi, (name, kind) in enumerate(fields):
        line = lines[4 + fi] if 4 + fi < len(lines) else ""
        last = 0
        values = line.split(",") if line != "" else []
        for i, v in enumerate(values[:count]):
            if v == "":
                continue
            n = int(v)
            if kind == "g":
                last += n
                rows[i][name] = last
            elif kind == "d":
                rows[i][name] = ("@", n)  # a word by number
            else:
                rows[i][name] = n
    return rows, words


def lua_table(t):
    """A Lua table as a Python dict/list."""
    if t is None or not hasattr(t, "items"):
        return t
    d = {k: lua_table(v) for k, v in t.items()}
    if d and all(isinstance(k, int) for k in d):
        return [d[i] for i in sorted(d)]
    return d


def session_rows(sess):
    """A session's rows and words, packed or not."""
    if sess.get("rows") is not None:
        rows = []
        for r in sess.get("rows") or []:
            row = {}
            for k, v in (r or {}).items():
                if isinstance(v, list):  # text: { word number }
                    row[k] = ("@", v[0])
                elif k in ("k", "z", "s"):
                    row[k] = ("@", v)
                else:
                    row[k] = v
            rows.append(row)
        return rows, list(sess.get("dict") or [])
    packed = sess.get("packed")
    if not packed:
        return [], []
    tag, body = packed[0], packed[1:]
    if tag == "Z":
        text = zlib.decompress(decode_for_print(body), -15).decode("utf-8", "replace")
    else:
        text = body
    return deserialize(text)


def load(path):
    lua = luajit21.LuaRuntime()
    with open(path, encoding="utf-8", errors="replace") as fh:
        lua.execute(fh.read())
    g = lua.globals()
    db = g.SessionLedgerDB or g.DungeonLedgerDB
    if db is None:
        return {}
    return lua_table(db)


def tables(paths):
    sessions, events, snapshots = [], [], []
    for path in paths:
        db = load(path)
        for sess in ((db.get("log") or {}).get("sessions") or []):
            sid = f"{sess.get('char')}-{sess.get('realm')}-{sess.get('id')}"
            start = sess.get("start") or 0
            rows, words = session_rows(sess)
            word = lambda v: words[v[1] - 1] if isinstance(v, tuple) and 0 < v[1] <= len(words) else v
            evs = []
            for r in rows:
                e = {k: word(v) for k, v in r.items()}
                kind = e.pop("k", None)
                t = e.pop("t", 0) or 0
                row = {
                    "session_id": sid, "timestamp": dt.datetime.fromtimestamp(start + t // 10),
                    "seconds": t / 10, "category": category(kind, e), "kind": kind,
                    "zone": e.pop("z", None), "subzone": e.pop("s", None),
                    "x": (e.pop("x") / 10) if e.get("x") is not None else None,
                    "y": (e.pop("y") / 10) if e.get("y") is not None else None,
                }
                e.pop("x", None), e.pop("y", None)
                row.update(e)
                evs.append(row)
                if kind == "snapshot":
                    snapshots.append({"session_id": sid, "timestamp": row["timestamp"], "what": e.get("what"),
                                      "level": e.get("lvl"), "gold": e.get("gold"), "bags": e.get("bags"),
                                      "bank": e.get("bank"), "net_worth": e.get("net"), "played": e.get("played"),
                                      "honor": e.get("honor"), "rank_points": e.get("rank"), "skills": e.get("note")})
            events.extend(evs)
            s = dict(sess.get("summary") or {})
            # net worth from the snapshots themselves: an "end" with no gold and empty bags was
            # taken after the game emptied them at logout (before 1.3.1), so it's skipped
            snaps = [x for x in snapshots if x["session_id"] == sid]
            starts = [x["net_worth"] for x in snaps if x["what"] == "start"]
            ends = [x["net_worth"] for x in snaps if x["what"] == "end"
                    and not (not x["gold"] and not x["bags"] and not x["bank"])]
            if starts: s["netStart"] = starts[0]
            s["netEnd"] = ends[-1] if ends else None
            stop = sess.get("stop") or sess.get("lastSeen") or start
            sessions.append({
                "session_id": sid, "character": sess.get("char"), "realm": sess.get("realm"),
                "class": sess.get("class"), "start": dt.datetime.fromtimestamp(start),
                "end": dt.datetime.fromtimestamp(stop), "seconds": stop - start, "away_seconds": sess.get("away") or 0,
                "finished": bool(sess.get("stop")), "events": len(evs), "dropped": sess.get("dropped") or 0,
                "gold_in": s.get("goldIn"), "gold_out": s.get("goldOut"), "loot_value": s.get("loot"),
                "supplies": s.get("supplies"), "net_worth_start": s.get("netStart"), "net_worth_end": s.get("netEnd"),
                "xp": s.get("xp"), "reputation": s.get("rep"), "honor": s.get("honor"), "kills": s.get("kills"),
                "deaths": s.get("deaths"), "quests": s.get("quests"),
            })
    return pd.DataFrame(sessions), pd.DataFrame(events), pd.DataFrame(snapshots)


def merge(path, new, finished_ids):
    """Adds new rows to an archive table; a session already archived as finished is kept as is."""
    if os.path.exists(path):
        old = pd.read_parquet(path)
        if len(new):
            replace = set(new["session_id"]) - finished_ids
            old = old[~old["session_id"].isin(replace)]
            new = new[new["session_id"].isin(replace)]
        new = pd.concat([old, new], ignore_index=True)
    return new


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("files", nargs="+")
    ap.add_argument("--out", required=True)
    ap.add_argument("--csv", action="store_true", help="also write CSV copies")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    sessions, events, snapshots = tables(a.files)
    done = set()
    sp = os.path.join(a.out, "sessions.parquet")
    if os.path.exists(sp):
        old = pd.read_parquet(sp)
        done = set(old.loc[old["finished"], "session_id"])
    added = len(set(sessions["session_id"]) - done) if len(sessions) else 0  # new, or still in progress
    for name, df in (("sessions", sessions), ("events", events), ("snapshots", snapshots)):
        path = os.path.join(a.out, name + ".parquet")
        out = merge(path, df, done)
        if len(out):
            out.to_parquet(path, index=False)
            if a.csv:
                out.to_csv(os.path.join(a.out, name + ".csv"), index=False)
    print(f"{added} new or updated sessions; archive: {a.out}")


if __name__ == "__main__":
    main()
