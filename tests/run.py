#!/usr/bin/env python3
"""Runs a SessionLedger test under LuaJIT (Lua 5.1, the same language version as WoW),
with Looti by D loaded first through its own mocks.
From the SessionLedger folder: python3 tests/run.py tests/ledger.lua ../Looti_by_D
Needs: pip install lupa"""
import sys
from lupa import luajit21

test = sys.argv[1] if len(sys.argv) > 1 else "tests/ledger.lua"
looti = sys.argv[2] if len(sys.argv) > 2 else "../Looti_by_D"
lua = luajit21.LuaRuntime(unpack_returned_tuples=True)
g = lua.globals()
g.ADDON_DIR = looti
g.TOC = open(looti + "/Looti_by_D.toc", encoding="utf-8").read()
g.DL_TOC = open("SessionLedger.toc", encoding="utf-8").read()
# Lua 5.2+ names the mocks use
lua.execute("table.unpack = table.unpack or unpack")
try:
    lua.execute("dofile(...)", test)
except Exception as e:
    print("LUA ERROR:", e)
    sys.exit(1)

# --dump <file>: write the saved data the way WoW does, to try the archive tool on it
if "--dump" in sys.argv:
    out = sys.argv[sys.argv.index("--dump") + 1]
    dump = lua.eval("""function(name, value)
        local parts = {}
        local function put(v, indent)
            local t = type(v)
            if t == "table" then
                parts[#parts + 1] = "{\\n"
                for k, x in pairs(v) do
                    local key = type(k) == "number" and ("[" .. k .. "]") or ("[" .. string.format("%q", k) .. "]")
                    parts[#parts + 1] = indent .. "\\t" .. key .. " = "
                    put(x, indent .. "\\t")
                    parts[#parts + 1] = ",\\n"
                end
                parts[#parts + 1] = indent .. "}"
            elseif t == "string" then parts[#parts + 1] = string.format("%q", v)
            elseif t == "number" or t == "boolean" then parts[#parts + 1] = tostring(v)
            else parts[#parts + 1] = "nil" end
        end
        parts[#parts + 1] = "\\n" .. name .. " = "
        put(value, "")
        parts[#parts + 1] = "\\n"
        return table.concat(parts)
    end""")
    text = dump("SessionLedgerDB", lua.globals().SessionLedgerDB)
    open(out, "w", encoding="utf-8").write(text)
    print("dumped", len(text), "bytes to", out)
