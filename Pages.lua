-- Pages: what the panel can show, one page at a time. Each section says which page it's on.
-- views: where the page is offered. "dungeon" is inside a dungeon or raid, "outdoor" anywhere
-- else. The order (and which pages are shown) is the player's choice: Options > Pages.
-- To add a page: register it here, add its key to the defaults' pageOrder in Core.lua (or
-- leave it out: it's added at the end), and give sections `page = "<key>"`.
local ADDON, ns = ...

ns:RegisterPage({ key = "run",       name = "This run",    views = { dungeon = true } })
ns:RegisterPage({ key = "outdoor",   name = "Outdoors",    views = { outdoor = true } }) -- in dungeons too, by choice
ns:RegisterPage({ key = "rep",       name = "Reputation",  views = { dungeon = true, outdoor = true } })
ns:RegisterPage({ key = "login",     name = "Since login", views = { dungeon = true, outdoor = true } })
ns:RegisterPage({ key = "ahsales",   name = "Auction sales", views = { dungeon = true, outdoor = true } })
ns:RegisterPage({ key = "character", name = "Character",   views = { dungeon = true, outdoor = true } })
ns:RegisterPage({ key = "history",   name = "Recent runs", views = { dungeon = true, outdoor = true } })
