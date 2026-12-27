-- Map 3K - 3S Map for 3Kingdoms.
-- ---------- 3Kingdoms' feed ----------
-- GENERATED FILE: this plugin is the 3Scapes one with 3Kingdoms' feed in front of it. Change
-- the 3S plugin, tools/3k_shim.lua or tools/derive_3k.py and run `python3 tools/derive_3k.py`.
--
-- 3Kingdoms has no GMCP; its MIP names the room by number (BAH) since December 2026. The client
-- hands that over as Mip.Room, Mip.Thing and Mip.XP (plugin API 1.29), and the block below
-- gives the code under it a `scrye` that turns them into the packages it was written for:
--   Room.Info      Mip.Room. No area, and every exit's destination is 0 (withheld).
--   Room.Contents  the Mip.Things (HAA) between a room's number and the next prompt, or those of
--                  a 'look', which sends the things again without the number - or, when
--                  the MUD sends none, the =M= / =P= lines of its display settings.
--   Char.Combat    the enemy MIP reports (enemy.name, enemy.health, combat.round).
--   Char.XP        Mip.XP. The server rounds it, so the rates are worked out here over minutes.
-- Room.Map, Room.Death and the Guild packages have no counterpart and are never heard.
do
  local host = scrye
  local clock = 0
  local k3 = {
    key = {},          -- a thing's name -> the word HAA says the MUD knows it by
    haa = false,       -- a Mip.Thing has arrived since the plugin loaded
    things = {},       -- what the room being described holds, so far
    room = nil,        -- its number: set by Mip.Room, cleared when the contents are handed on
    bare = 0,          -- rooms entered while nothing has ever said what a room holds
  }
  scrye = setmetatable({ k3 = k3 }, { __index = host })
  host.every(1, function() clock = clock + 1 end)

  -- ---- what is in the room ----
  local function flush()
    if k3.timer then host.cancel(k3.timer) ; k3.timer = nil end
    local num, items = k3.room, k3.things
    k3.room, k3.things = nil, {}
    local exits = k3.exits
    k3.exits = nil
    if not num then
      -- exits, but no number: a look, the heartbeat repeating them - or a room that has none
      if exits and k3.on_exits then k3.on_exits(exits) end
      if #items == 0 or not k3.last then return false end
      num = k3.last                       -- a look: the whole list again, for the same room
    end
    k3.last = num
    if #items > 0 then k3.bare = 0
    elseif not k3.haa and not k3.marked then
      k3.bare = k3.bare + 1
      if k3.bare == 8 and k3.on_bare then k3.on_bare() end
    end
    if k3.contents then k3.contents(host.json.encode({ num = num, items = items })) end
    return true
  end
  local function start_contents(fn)
    k3.contents = fn
    host.onGmcp("Mip.Room", function(json)
      local ok, r = pcall(host.json.decode, json)
      if not ok or type(r) ~= "table" then return end
      if k3.room then k3.things = {} end  -- the last room never got its prompt: its things are not this one's
      k3.room = tonumber(r.num)
      k3.exits = nil
      if k3.timer then host.cancel(k3.timer) end
      -- a prompt the client never flagged must not leave the room unread
      k3.timer = host.after(2, function() k3.timer = nil ; if flush() and k3.prompt then k3.prompt() end end)
    end)
    host.onGmcp("Mip.Exits", function(json)
      local ok, t = pcall(host.json.decode, json)
      if ok and type(t) == "table" and type(t.exits) == "table" then k3.exits = t.exits end
    end)
    host.onDisconnect(function() k3.room, k3.last, k3.exits, k3.things = nil, nil, nil, {} end)
    host.onGmcp("Mip.Thing", function(json)
      local ok, t = pcall(host.json.decode, json)
      if not ok or type(t) ~= "table" then return end
      if not k3.haa then k3.haa = true ; k3.things = {} end      -- the =M= lines step aside
      local name = tostring(t.name or "")
      if tostring(t.key or "") ~= "" then k3.key[name] = tostring(t.key) end
      k3.things[#k3.things + 1] = { name = name, type = t.type }
    end)
    local function marker(kind)
      return function(name)
        if k3.haa then return end
        k3.marked = true
        k3.things[#k3.things + 1] = { name = tostring(name or ""), type = kind }
      end
    end
    host.addTrigger{ pattern = [[^\s*(?:=M= ?|\[MONSTAR!\])(.+?)\s*$]], regex = true, run = marker("monster") }
    host.addTrigger{ pattern = [[^\s*(?:=P= ?|\[PLAYAR!\])(.+?)\s*$]], regex = true, run = marker("player") }
    host.onPrompt(function() flush() ; if k3.prompt then k3.prompt() end end)
  end

  -- ---- the fight ----
  local function start_combat(fn)
    local dead, last_hp                   -- dead: the enemy whose killing blow was seen
    local function plain(s) return (tostring(s or ""):lower():gsub("^the ", ""):gsub("^an? ", "")) end
    local function push(path)
      local name, raw = tostring(host.getState("enemy.name") or ""), host.getState("enemy.health")
      local hp = tonumber(raw)
      -- MIP can go on naming a mob after it died; the next one of the same name arrives healthier
      if path == "enemy.name" or (dead and hp and last_hp and hp > last_hp) then dead = nil end
      last_hp = hp
      local alive = name ~= "" and dead == nil
      fn(host.json.encode({ attacker = alive and name or "", attacker_hp = hp, rounds = alive and 1 or 0 }))
    end
    for _, path in ipairs({ "enemy.name", "enemy.health", "combat.round" }) do
      host.watch(path, function() push(path) end)
    end
    host.addTrigger{ pattern = [[dealt the killing blow to (.+)\.]], regex = true, run = function(victim)
      local name = tostring(host.getState("enemy.name") or "")
      if name ~= "" and plain(name) == plain(victim) then dead = name ; push("blow") end
    end }
  end

  -- ---- XP ----
  local function start_xp(fn)
    local log = {}                        -- { at, xp }, one a minute at most, an hour of them
    host.onGmcp("Mip.XP", function(json)
      local ok, d = pcall(host.json.decode, json)
      local xp = ok and type(d) == "table" and tonumber(d.xp)
      if not xp then return end
      k3.xp = d
      if #log == 0 or clock - log[#log].at >= 60 then log[#log + 1] = { at = clock, xp = xp } end
      while #log > 1 and clock - log[1].at > 3600 do table.remove(log, 1) end
      local first, half = log[1], log[1]
      for _, s in ipairs(log) do if clock - s.at <= 1800 then half = s break end end
      local secs = clock - first.at
      -- rounded numbers say nothing over a few fights: no rate before ten minutes
      fn(host.json.encode({ xp = xp, gain30 = math.max(0, xp - half.xp),
        per_hour = secs >= 600 and math.max(0, math.floor((xp - first.xp) * 3600 / secs)) or 0 }))
    end)
    host.onDisconnect(function() log = {} end)
  end

  function scrye.onGmcp(pkg, fn)
    if pkg == "Room.Info" then if not k3.no_rooms then host.onGmcp("Mip.Room", fn) end
    elseif pkg == "Room.Contents" then start_contents(fn)
    elseif pkg == "Char.Combat" then start_combat(fn)
    elseif pkg == "Char.XP" then start_xp(fn) end
  end
  -- the room's contents reach the plugin before its own prompt handler looks at them
  function scrye.onPrompt(fn) k3.prompt = fn end
  local SAME = { ["char.vitals.hp"] = "character.health.current", ["char.vitals.maxhp"] = "character.health.max",
                 ["char.vitals.sp"] = "character.spell.current",  ["char.vitals.maxsp"] = "character.spell.max" }
  function scrye.getState(path) return host.getState(SAME[path] or path) end
end

-- ============================================================
-- Map 3K — the automapper rebuilt on what the server tells us.
-- Since 1.8.0 the only mapper Scrye ships: the dead-reckoning 3s-map it
-- grew up beside is retired, and the lab's 3s-map-explorer (the sweep,
-- 'mapk explore') is folded in - "the shipped 3s-map" below names the
-- retired one, whose tile vocabulary and panel this one kept.
--
-- PHASE 1 — the store. Rooms are keyed by the number the server gives
-- them, links are number -> number, and the whole thing persists.
-- PHASE 2a — the picture. A HUD panel, drawn in the same visual language
-- as the old 3s-map so the two could be read side by side.
--
-- COORDINATES ARE A LAYOUT, NOT AN IDENTITY
--   The shipped map stores x,y,z and looks a room up by them, so a wrong
--   coordinate IS a wrong room and there is no way back. Here identity is
--   the number and coordinates are computed from the link graph on
--   demand: a bad layout is a bad drawing of a correct store, and
--   redrawing fixes it. Nothing is ever looked up by position.
--
-- ONE GRID PER AREA PER COMPONENT
--   Not one grid for the world. An area is drawn on its own grid, and an
--   area that turns out to be in two unconnected pieces gets a grid each.
--   That matters most for "Unknown", which is not one place: it is every
--   stretch of connective realm on the MUD wearing the same label. Drawn
--   as one map it would be an unreadable tangle of unrelated corridors.
--   Split by what actually connects, it is a handful of small, honest
--   maps -- and no realm field is needed to do it, only the links.
--   Components are found over COMPASS links alone, because that is
--   exactly the set of links that can be laid out relative to each other.
--   'in', 'out' and 'enter' cross between maps and are drawn as doors.
--
-- PHASE 2b — walking. The first thing here that can move you, and so the
-- first that asks for commands.send.
--
-- A STEP IS CONFIRMED, NOT ASSUMED
--   Every other MUD walker sends its next step on a prompt and hopes. It
--   cannot do better: nothing in the output says which room you are in, so
--   a step into a closed door, a mob blocking the way, or a teleport looks
--   exactly like a step that worked, and the walker keeps going, now lost.
--   Here the next step is sent when Room.Info says we arrived AND says the
--   room is the one the route expected. Anything else stops the walk on
--   the spot and says what happened. That is not caution bolted on; it is
--   the difference a room number makes. Not one command, in any code path. 'mapk path'
-- prints a route; walking it is yours to type. The manifest declares no
-- commands.send, on purpose, and the harness asserts it.
--
-- WHY A NUMBER CHANGES EVERYTHING
--   Dead reckoning has to answer "where am I" by adding up every step
--   since the last known point, so one missed step is wrong forever and
--   it cannot tell that it is wrong. That is the DRIFT? the shipped map
--   reports: not a bad walk, a bad starting point it had no way to
--   question. Here the server answers the question outright, so:
--     * identity is never inferred, and so never drifts;
--     * a link is a fact we were told or a fact we walked;
--     * and when our idea of where we were disagrees with where the
--       server says we are, we can SEE that and decline to learn from
--       it. Detecting the desync is the part dead reckoning cannot do.
--
-- WHAT IS DELIBERATELY NOT DONE
--   Reverse links are not inferred. Walking 'n' from A to B does not
--   write B.s = A. It is nearly always true -- and it is unnecessary,
--   because standing in B we are TOLD B's exits. The only case where
--   inferring would add anything is when B's 's' is 0, i.e. exactly
--   where the server has chosen to withhold the destination, which is
--   the likeliest place for the assumption to be a trap. A store of
--   facts is worth more than a fuller store of mostly-facts.
--
-- What arrives, from four captures on two characters:
--   { "num": 50942, "name": "The gatehouse of Midgard", "area": "Midgard",
--     "exits": { "nw": 50940, "sw": 50943, "in": 50943 } }
-- with every oddity the captures actually contained:
--   * exits is an OBJECT, direction -> destination room number.
--   * 0 means "there is a way here and I will not say where" -- a
--     frontier, not an error.
--   * an exit can point at the room you are standing in.
--   * two exits can lead to the same room ('sw' and 'in' above).
--   * 'in', 'out' and 'enter' are exits; not every key is a compass point.
--   * an EMPTY exits object is not a dead end -- hidden exits are omitted.
--   * area is often "Unknown": the connective realm between named areas,
--     plus the main town. An answer, not a gap.
-- ============================================================

local ROOM_PKG   = "Room.Info"
local STORE_KEY  = "rooms"
-- The MAP lives in the MUD-shared store (scrye.shared, API 1.14) when the host offers one:
-- 3Scapes' map is the same for every character, so a map built on one character should not
-- need rebuilding on the next - every profile on the same host reads one file. Preferences
-- (talking, drawing) stay in scrye.store: those are this profile's, not the world's. On an
-- older host scrye.shared is absent and WORLD degrades to the private store, exactly as
-- before this existed.
local WORLD = scrye.shared or scrye.store
local STORE_VER  = 1

local QUIET_SECS = 20     -- decide the feed is not coming
local MOVE_TTL   = 12     -- a queued move older than this is stale
local FLUSH_SECS = 15     -- dirty-write cadence
local LIST_CAP   = 40     -- lines before a listing says "and N more"
local BFS_CAP    = 20000  -- rooms a search may touch
local WALK_CAP   = 200    -- steps a single walk may take
local WALK_WAIT  = 10     -- seconds to wait for a step to land before giving up

-- The room viewport, and the woven grid it becomes: rooms sit on even
-- (0-based) cells and the connectors between them on the odd ones. 21 by 15
-- is the default zoom; since 1.22.0 the wheel and 'mapk zoom' change all four
-- (HL.view_size), so everything that reads them follows the zoom.
local COLS, ROWS   = 21, 15
local HALF_C, HALF_R = COLS // 2, ROWS // 2
local TCOLS, TROWS = COLS * 2 - 1, ROWS * 2 - 1

local P = "plugin.3k-map."   -- state prefix the panel binds to

-- Which way each compass direction moves the layout. u/d change level only,
-- so they never move x or y -- a room above is not a room to the north.
local DELTA = {
  n  = { 0,  1, 0 }, s  = { 0, -1, 0 }, e  = { 1, 0, 0 }, w  = { -1, 0, 0 },
  ne = { 1,  1, 0 }, nw = { -1, 1, 0 }, se = { 1, -1, 0 }, sw = { -1, -1, 0 },
  u  = { 0, 0, 1 },  d  = { 0, 0, -1 },
}
local OPPOSITE = { n = "s", s = "n", e = "w", w = "e", ne = "sw", sw = "ne", nw = "se", se = "nw",
                   u = "d", d = "u" }

-- The same tile vocabulary as the shipped map, on purpose: '@' you, '#' a
-- room, '?' an exit into nothing mapped, '.' an empty grid position, '^v%'
-- up/down/both, '>' a door to another map, '!' a room the layout could not
-- place where its links say it belongs. Edge cells carry '-|/\x'.
local PALETTE = { ["@"] = "accent", ["#"] = "dim", ["?"] = "warning", ["!"] = "warning",
  ["^"] = "dim", ["v"] = "dim", ["%"] = "dim", [">"] = "info", ["."] = "inset",
  ["-"] = "line", ["|"] = "line", ["/"] = "line", ["\\"] = "line", ["x"] = "line",
  -- the farmer's room rules, read off the state it publishes (17 Sep): 'A' a room it
  -- never enters, 'P' one it passes through without fighting, 'R' where it goes to rest
  ["A"] = "error", ["P"] = "success", ["R"] = "info",
  -- the overlays (20 Sep): what Room.Map shows in sight - 'm' a room with monsters (the
  -- MUD's own purple, the one literal here, because it is the game's convention and not
  -- a theme's), 'p' one with players; and a route - 'o' a room on it, 's' the next
  -- step, 't' its end - your own walk's, or the farmer's when it is the one walking
  ["m"] = "#B36BFF", ["p"] = "success",
  ["o"] = "info", ["s"] = "accent", ["t"] = "info",
  -- a place or a favourite: a room you bookmarked ('mapk place <name>', the Places tab;
  -- 'mapk fav', the Favs tab)
  ["b"] = "info",
  -- a room you wrote a note on ('mapk note', right-click a room)
  ["n"] = "text",
  -- a room whose name matches 'mapk find'
  ["f"] = "warning" }
local TILE_MARKS = "^v%>!APRn"
-- micro-icons (host API 1.8) for the overlay tiles; a text host shows the letters instead
local TILE_ICONS = { m = "cross", p = "person", o = "dot", s = "star", t = "flag", R = "house", b = "anchor", f = "crown" }

-- The farmer's room rules, as it publishes them: "num:avoid,num:pass". Read at draw
-- time, so the map colours a rule the moment the farmer sets one (it redraws on the
-- state changing, below); with no farmer loaded the state is empty and nothing changes.
local FARMER_RULES = "plugin.3k-farmer.roomrules"
local function farmer_rules()
  local out = {}
  for num, rule in tostring(scrye.getState(FARMER_RULES) or ""):gmatch("(%d+):(%a+)") do
    out[tonumber(num)] = rule
  end
  return out
end

-- ---------- what Room.Map shows (the line-of-sight overlay) ----------
-- The server draws a line-of-sight grid on every arrival: 'm' where a neighbouring room
-- holds monsters, 'p' where it holds players, several rooms out. It has no room numbers,
-- but it has geometry - rooms two cells apart with a link glyph between, and each hop is
-- an exit of the room hopped from - so from '@', following the links and pairing each
-- hop with the store's own exits names the room in every cell the store can name. The
-- same walk the farmer does for its targeting; here it paints the map.
local LOS_LINKS = { e = { 1, 0, "-" }, w = { -1, 0, "-" }, n = { 0, -1, "|" }, s = { 0, 1, "|" },
                    ne = { 1, -1, "/" }, sw = { -1, 1, "/" }, nw = { -1, -1, "\\" }, se = { 1, 1, "\\" } }
local LOS_ROOM = { O = true, m = true, p = true, ["^"] = true, v = true, ["+"] = true, E = true, ["@"] = true }
local los = nil           -- { mobs = {num=true}, players = {num=true} } from the last Room.Map

-- A route to draw: { steps = { {dir,to}... }, idx = first step still to take } - your own
-- walk (kept in step with it), a 'Show route' you asked for (shown until you move), or
-- the farmer's, read off the state it publishes as it patrols.
local route_show = nil
local FARMER_ROUTE = "plugin.3k-farmer.route"
local function farmer_route()
  local raw = tostring(scrye.getState(FARMER_ROUTE) or "")
  if raw == "" then return nil end
  local steps = {}
  for num in raw:gmatch("%d+") do steps[#steps + 1] = { to = tonumber(num) } end
  return steps[1] and { steps = steps, idx = 1 } or nil
end

-- The legend under the map: the same tiles, in the same theme colours the palette above
-- gives them, each a swatch (background = the cell's colour) followed by what it means.
-- Built from one table so the palette and the legend cannot drift apart: each entry names
-- the tile, and the swatch takes its colour from PALETTE at the moment it is composed.
-- '@@' is the markup escape for a literal '@' - here it is only the you-tile's colour that
-- matters, so the swatch is blank, exactly as the grid draws it (no mark on '@' or '#').
-- Short rows, because the panel is 280px wide and a text widget wraps mid-entry.
local LEGEND_ROWS = {
  { { "@", "you" }, { "#", "room" }, { ">", "way to another map" } },
  { { "^", "up" }, { "v", "down" }, { "%", "both" } },
  { { "?", "unexplored exit" }, { "!", "drawn off its links" } },
  { { "A", "farmer: never enters" }, { "P", "farmer: passes through" }, { "R", "farmer: rests" } },
  { { "m", "monsters in sight" }, { "p", "players in sight" } },
  { { "o", "route" }, { "s", "next step" }, { "t", "its end" } },
  { { "b", "a place or favourite" }, { "n", "has a note" }, { "f", "matches 'mapk find'" } },
}
local function legend_text()
  local lines = {}
  for _, row in ipairs(LEGEND_ROWS) do
    local bits = {}
    for _, e in ipairs(row) do
      local tile, meaning = e[1], e[2]
      local mark = TILE_MARKS:find(tile, 1, true) and tile or " "
      bits[#bits + 1] = string.format("@{inset/%s,bold} %s @{} %s", PALETTE[tile], mark, meaning)
    end
    lines[#lines + 1] = table.concat(bits, "  ")
  end
  return table.concat(lines, "\n")
end

-- ---------- state ----------
local talking = true
local rooms   = {}        -- num -> { name, area, exits, walked, visits, shift?, vary?, note? }
                          -- note: your own words about the room ('mapk note'), at most
                          -- NT.MAX characters; kept with the map, never exported
                          -- shift: dir -> true, an exit marked SHIFTING (elevator, portal:
                          -- it genuinely ends somewhere different each ride, so no single
                          -- destination is the truth). vary: dir -> how many times a WALK
                          -- through it has ended somewhere new, the auto-mark's evidence.
local known   = 0         -- #rooms
local here    = nil       -- num of the room we are in
local msgs    = 0
local dirty   = false
local moves   = {}        -- queued { dir, from, at } awaiting a Room.Info
-- links added by hand ('mapk link'): one table, because the main chunk is at Lua's
-- 200-local limit. typed = the commands typed since the last arrival (newest last);
-- last_hop = { from, to, cmds }, the last arrival and what was typed before it.
local HL = { typed = {}, last_hop = nil, MAX = 80, REPLANS = 5, SETTLE = 2,
             fast = true, fast_n = 3, FAST_MAX = 6,
             -- the 3D view (1.19.0): on/off (persisted), whether this Scrye can draw it at
             -- all, the camera-reset token Center bumps, and the last scene sent
             view3d = false, has3d = false, view_token = 0, scene_last = "" ,
             -- favourites' names (1.20.0): room -> your name for it; the room the Favs tab's
             -- name box names (aimed by a row's "Name..."), and the room it was last filled for
             favnames = {}, FAVNAME_MAX = 30, favname_aim = nil, favname_box_for = false }

-- On a Scrye with plugin API 1.26 the five lists of the panel (maps, favourites, found
-- rooms, ways off the map, places) are drawn as striped lists instead of tables. The table
-- states are still written exactly as before - an older Scrye shows them, and a row's
-- index is what the click and the right-click menu go by - and HL.dr.table() files each a
-- second time, row for row in the same order, under r.<list>.
-- (All of it hangs off HL: this file sits AT Lua's limit of 200 locals in a chunk, so there
-- is no room for one more.)
HL.dr = {}
HL.dr.on = (function()
  local maj, min = tostring(scrye.api or ""):match("^(%d+)%.(%d+)")
  maj, min = tonumber(maj), tonumber(min)
  return maj ~= nil and (maj > 1 or (maj == 1 and min >= 26))
end)()
-- what a table's three cells become: title, note, badge, badge colour. "> " in front of a
-- name is the you-are-here mark of the text table; drawn, the name takes the accent.
function HL.dr.here(name)
  local rest = name:match("^> (.*)$")
  if rest then return "@{accent,bold}" .. rest .. "@{}", true end
  return name, false
end
HL.dr.row = {
  maplist   = function(f) local t = HL.dr.here(f[1]) ; return t, f[3], f[2], "" end,                       -- Map, Rooms, Borders
  favlist   = function(f)                                                                             -- Name, Room, Map
    local room, at = HL.dr.here(f[2])
    if f[1] ~= "" then return f[1], room .. (f[3] ~= "" and (" \u{00B7} " .. f[3]) or ""), at and "here" or "", "accent" end
    return room, f[3], at and "here" or "", "accent"
  end,
  findlist  = function(f) return f[1], f[2], f[3], "accent" end,                                      -- Room, Map, here
  doorlist  = function(f) return f[1], "from " .. f[2] .. " \u{00B7} lands in " .. f[3], "", "" end,              -- To, From, Lands in
  placelist = function(f) return f[1], f[2] .. (f[3] ~= "" and (" \u{00B7} " .. f[3]) or ""), "", "" end,         -- Place, Room, Map
}
function HL.dr.table(key)
  if not HL.dr.on then return end
  local out = {}
  for l in (tostring(scrye.getState(P .. key) or "") .. "\n"):gmatch("([^\n]*)\n") do
    if l ~= "" then
      local f = {}
      for c in (l .. "\t"):gmatch("(.-)\t") do f[#f + 1] = (c:gsub("[\r\n]", " "):gsub("@", "@@")) end
      for i = #f + 1, 3 do f[i] = "" end
      if f[2] == "" and f[3] == "" and (f[1]:sub(1, 1) == "(" or f[1]:sub(1, 3) == "...") then
        out[#out + 1] = "@{dim}" .. f[1] .. "@{}"          -- "(none yet ...)": still a row, so the indexes agree
      else
        local title, note, badge, colour = HL.dr.row[key](f)
        out[#out + 1] = title .. "\t" .. note .. "\t" .. badge .. "\t" .. (badge ~= "" and colour or "")
      end
    end
  end
  scrye.setState(P .. "r." .. key, table.concat(out, "\n"))
end
-- the panel's tables as lists, with the tables' own click and menu
function HL.dr.dress(spec)
  if not HL.dr.on then return spec end
  for _, tab in ipairs(spec.tabs) do
    for i, w in ipairs(tab.widgets) do
      local key = type(w.bind) == "string" and w.bind:sub(#P + 1) or ""
      if w.type == "table" and HL.dr.row[key] then
        tab.widgets[i] = { type = "entries", bind = P .. "r." .. key, style = "compact", onRowClick = w.onRowClick, onRowMenu = w.onRowMenu }
      end
    end
  end
  return spec
end

-- Can this Scrye draw a scene3d widget? scrye.api arrived with it (plugin API 1.24); an
-- older host has none, and gets the 2D map it always had.
do
  local maj, min = tostring(scrye.api or ""):match("^(%d+)%.(%d+)")
  maj, min = tonumber(maj), tonumber(min)
  HL.has3d = maj ~= nil and (maj > 1 or (maj == 1 and min >= 24))
  HL.has_rooms = maj ~= nil and (maj > 1 or (maj == 1 and min >= 27))   -- style = "rooms" on the flat map
  HL.LINK_COLOUR = "#4A7DB8"   -- a mid blue: clear of every scheme's ground, dark or light, and
                               -- deeper than the light blue ('info') the route is marked in
end
-- Where exit `dir` of room `r` is known to lead: walked beats told; nil when neither says.
function HL.known_end(r, dir, told)
  local w = r.walked and tonumber(r.walked[dir])
  if w and w ~= 0 then return w end
  told = tonumber(told)
  if told and told ~= 0 then return told end
  return nil
end
local mapnames = {}       -- seed room number -> a name you gave that map
local maplist_seeds = {}  -- Maps tab row index -> that row's map seed, for row clicks
local maplist_filter = "" -- Maps tab search text (lowercased); "" = show everything
local favs = {}           -- favourite ROOMS (1.15.0; before it, maps - each saved as the
                          -- room you stood in, which is now simply the room): points to run
                          -- back to. Persisted with the store, shared like it; FAV_CAP.
local favlist_nums = {}   -- Favs tab row index -> that row's room, for clicks
local FAV_CAP = 20
-- notes, gathered in one table for the same reason as HL (the 200-local limit): MAX
-- characters in a note; box_for = the room the Map tab's note box was last filled for
local NT = { MAX = 200, box_for = nil }
local places = {}         -- room bookmarks: { name, num }, in the order made (persisted,
                          -- shared like the store); 'mapk go <name>' walks to one
local placelist_idx = {}  -- Places tab row index -> index into places, for clicks
local PLACE_CAP = 40
local seen = {}           -- num -> what Room.Contents last showed there: { at, mobs, players }
                          -- (this session only: a roster is a moment, not a fact)
local clock = 0           -- seconds since load, for "how long ago"
local find_text = ""      -- 'mapk find': the search, lowercased ("" = none)
local find_hits = {}      -- num -> true for every room whose name matches it
local findlist_nums = {}  -- Find tab row index -> room, for clicks
local doorlist = {}       -- Doors table row index -> { to = room }, for clicks
local detail_num = nil    -- the room the details line is about (re-composed on redraw)
local walk    = nil       -- { steps, idx, target, sent, why } while walking
local stats   = { told = 0, walked = 0, contradictions = 0, desyncs = 0, new = 0 }
local quiet_timer, flush_timer
local warned  = false
local drawing = true      -- keep the panel up to date (persisted)
-- ONE DRAW PER ARRIVAL (1.22.1). An arrival is three messages - Room.Info, the farmer's new
-- leg (a state watch), Room.Map - and each used to end in a full draw(): three of them, about
-- 130 ms on the session loop per room walked (.profile, 1 Dec 2026). Where the server sends
-- Room.Map after every Room.Info, the arrival's draw now waits for it: Room.Info only marks
-- the draw as owed, the route watch sees it is owed and leaves it, and Room.Map pays it with
-- the sight marks already in. A timer pays it instead when no Room.Map comes, and that miss
-- puts the mapper back to drawing on Room.Info until the next Room.Map is seen.
-- The state lives in HL, not in locals: this chunk is at Lua's limit of 200.
HL.map_feed = false      -- a Room.Map has followed a Room.Info on this connection
HL.draw_owed = false     -- an arrival's draw is waiting for its Room.Map
HL.owed_timer = nil
HL.OWED_WAIT = 0.3       -- seconds the owed draw waits before it is paid without a grid
local layout  = nil       -- { map=, at={num->{x,y,z}}, cells=, stretched=, id= }
local view_z  = nil       -- level being looked at, nil = follow the player
local all_sections = false  -- draw every section of a level, not just the nearest (persisted)
local draw_x0, draw_y0, draw_z = 0, 0, 0   -- viewport origin at the last draw
local forget_adjacency, draw               -- defined with the drawing, used by the feed
local walk_stop, walk_arrived              -- defined with the walking, used by the feed
local exploring = false   -- the auto-explore loop is running (never persisted: a reload
                          -- means a human is at the keyboard changing things)
local fighting  = false   -- Char.Combat says something is hitting us
local cc_at     = 0       -- last moment (on the mapper's 1 s clock) something was hitting us
local explore_base = 0    -- rooms known when the explore started, for the summary
local explore_hp = 50     -- HP% under which a sweep stops (persisted; 0 = off)
local explore_area = nil  -- the area this sweep is fenced to (nil = the whole world)
local explore_budget = 0  -- stop after this many NEW rooms (0 = no cap)
local explore_edges = 0   -- exits found leading out of the fenced area, this sweep
local explore_blocked = 0 -- exits found shut, this sweep
local explore_last = ""   -- the last sweep's summary, for the panel
local last_probe = nil    -- { from, dir } of the probe in flight, for the fence check
local sweep_cache = nil   -- the sweep's frontier count, dropped with the other caches
local explore_continue                     -- defined with exploring, used by the walking
local probe_blocked                        -- likewise: a probe that did not land
local explore_end                          -- likewise: every way a sweep stops goes through it
local held_by = nil       -- transient hold via the "map.hold" event (never persisted):
                          -- another plugin owns movement in unmappable space right now
local in_sea  = false     -- last arrival was a Sea of Chaos layer; kept so entering and
                          -- leaving are each said once rather than once per room
local refresh_maplist                      -- defined with the panel, called by the drawing
local refresh_favlist                      -- likewise, for the Favs tab
local refresh_placelist                    -- and the Places tab
local show_detail                          -- the details line; defined with the peek
local fav_toggle                           -- defined with the panel, used by the alias too
local now     = 0         -- seconds, advanced by the 1 s tick (the flush rides every 15th)

local function note(s) scrye.print("[mapk] " .. s) end

-- ---------- directions ----------
-- Compass points first and in compass order, then everything else.
-- Not tidiness: a compass exit reverses (north out is south back, almost
-- always) and a special one need not -- 'in' does not have to come back
-- as 'out'. The split in the list is the split between what a mapper may
-- reason about in both directions and what it must walk to learn.
local COMPASS = { "n", "ne", "e", "se", "s", "sw", "w", "nw", "u", "d" }
local COMPASS_AT = {}
for i, d in ipairs(COMPASS) do COMPASS_AT[d] = i end

-- What a typed command means as an exit key. The keys on the right are
-- the ones the server uses, so a match is a match without translation.
local MOVE = {
  n = "n", north = "n", s = "s", south = "s", e = "e", east = "e",
  w = "w", west = "w", ne = "ne", northeast = "ne", nw = "nw", northwest = "nw",
  se = "se", southeast = "se", sw = "sw", southwest = "sw",
  u = "u", up = "u", d = "d", down = "d",
  ["in"] = "in", out = "out", enter = "enter", exit = "out",
}

local function sorted_dirs(exits)
  local list = {}
  for dir in pairs(exits or {}) do list[#list + 1] = dir end
  table.sort(list, function(a, b)
    local ra, rb = COMPASS_AT[a], COMPASS_AT[b]
    if ra and rb then return ra < rb end
    if ra then return true end
    if rb then return false end
    return a < b
  end)
  return list
end

local function count(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end

local function name_of(num)
  local r = rooms[num]
  if not r then return "room " .. tostring(num) end
  return r.name ~= "" and r.name or ("room " .. tostring(num))
end

local function area_of(r) return (r and r.area ~= "" and r.area) or "?" end

-- Where a direction leads, as far as we know, and how we know.
--   "walked" beats "told": if the server said 0 and we went there anyway,
--   we know better than the thing that declined to say.
-- A learned link in a direction the server's exit listing does not name is a mis-paired
-- move, not a hidden exit: all twenty found in Joakim's store on 23 Sep 2026 reached a
-- room the same room already reached through a LISTED exit (or were the elevator car,
-- whose listing is 's' alone, "walking" n into floor 30's lobby - which seeded floor
-- 30's whole layout from the car and pulled it apart). A room with no listing at all has
-- nothing to contradict, and keeps what it learned.
local function unlisted(r, dir)
  return r.exits ~= nil and next(r.exits) ~= nil and r.exits[dir] == nil
end

-- Ways back (3K, asked for by Joakim 27 Dec 2026). The MUD never says where an exit leads, so
-- an area walked one way had no way back on the map. An exit nobody has walked, pointing straight
-- back along one somebody has, is taken to lead back: routes use it, and an explore does not go
-- and look. It is a guess and stays one - never stored, never handed to the Farmer as fact - until
-- it is walked, which settles it. Two rooms leading in the same way: no telling which, no guess.
function HL.back_of(r, dir)
  if not HL.back then
    HL.back = {}
    for num, from in pairs(rooms) do
      for d, dest in pairs(from.walked or {}) do
        local to, rev = rooms[dest], OPPOSITE[d]
        if to and rev and to ~= from and to.exits and to.exits[rev] == 0
           and not (to.walked and to.walked[rev]) and not (to.shift and to.shift[rev])
           and not (to.blocked and to.blocked[rev]) and not (from.shift and from.shift[d]) and not unlisted(from, d) then
          HL.back[to] = HL.back[to] or {}
          if HL.back[to][rev] == nil then HL.back[to][rev] = num else HL.back[to][rev] = false end
        end
      end
    end
  end
  return HL.back[r] and HL.back[r][dir] or nil
end

local function link(r, dir)
  -- A shifting exit has no destination worth reporting: whatever we walked or
  -- were told is one ride's answer, not the exit's. Everything downstream --
  -- routes, layout, the farmer's handover -- treats it as no link at all.
  if r.shift and r.shift[dir] then return nil, "shift" end
  local w = r.walked and r.walked[dir]
  if w and w ~= 0 and not unlisted(r, dir) then return w, "walked" end
  local t = r.exits and r.exits[dir]
  if t and t ~= 0 then return t, "told" end
  if t == 0 and HL.assume then
    local b = HL.back_of(r, dir)
    if b then return b, "assumed" end
  end
  return nil, nil
end

-- Every way out of a room, resolved to a destination number. (Resolved is not the same as
-- explored -- see frontier_dirs.)
local function neighbours(r)
  local out = {}
  for _, dir in ipairs(sorted_dirs(r.exits)) do
    local dest, how = link(r, dir)
    if dest then out[#out + 1] = { dir = dir, to = dest, guess = how == "assumed" or nil } end
  end
  for _, dir in ipairs(sorted_dirs(r.walked)) do   -- walked a way not listed
    if not (r.exits and r.exits[dir]) and not (r.shift and r.shift[dir]) and not unlisted(r, dir) then
      out[#out + 1] = { dir = dir, to = r.walked[dir] }
    end
  end
  -- Links added by hand ('mapk link', 6 Oct 2026): a door the room does not list - "climb
  -- rope", "say open;enter" - that nothing typed there could ever teach. The key is the
  -- command itself, sent as written (';' separates several), and the router uses it like
  -- any walked exit. One-way: a door back is its own link.
  for _, cmd in ipairs(sorted_dirs(r.custom)) do
    out[#out + 1] = { dir = cmd, to = r.custom[cmd], custom = true }
  end
  return out
end

-- The exits still worth taking. Two different servers' habits meet here: in unmappable
-- space the destination of an unwalked exit is WITHHELD (0) -- that was the original
-- definition of the frontier -- but in the ordinary world the server names the destination
-- of every exit whether you have walked it or not. Under the original definition nothing
-- out there was ever unexplored, and 'mapk explore' stood in a town full of unvisited doors
-- saying nothing was reachable. An exit is unexplored when the room BEHIND it is not in the
-- store, however much the server was willing to say about where it leads.
local function frontier_dirs(r)
  local out = {}
  for _, dir in ipairs(sorted_dirs(r.exits)) do
    -- A shifting exit is never unexplored: there is nothing behind it to LEARN,
    -- only somewhere to be taken. Without this guard link()'s nil would make it
    -- eternal frontier and the explorer would ride the elevator forever.
    if not (r.shift and r.shift[dir]) and not (r.blocked and r.blocked[dir]) then
      local dest = link(r, dir)
      if not dest or not rooms[dest] then out[#out + 1] = dir end
    end
  end
  return out
end

-- "nw>50940  sw>50943  in>50943", with the cases worth seeing called out.
local function describe_exits(r, num)
  local dirs = sorted_dirs(r.exits)
  if #dirs == 0 then return "(no exits listed - they may be hidden)" end
  local parts = {}
  for _, dir in ipairs(dirs) do
    local dest, how = link(r, dir)
    local shown
    if how == "shift" then
      shown = "~"                                    -- marked shifting: no ONE destination
    elseif not dest then
      shown = "?"                                    -- a way out, destination withheld
    elseif num and dest == num then
      shown = tostring(dest) .. "(self)"
    else
      shown = tostring(dest) .. (how == "walked" and "*" or how == "assumed" and "?" or "")
    end
    parts[#parts + 1] = dir .. ">" .. shown
  end
  return table.concat(parts, "  ")
end

-- What really changed between two exit lists, as short notes ("+n", "-w", "e 45233->45240").
-- A destination the server WITHHOLDS (0) is not news against a number it gave another time:
-- the same exit is sent with its number on one visit and 0 on the next (a room just out of
-- sight, Joakim's Megacity walkways, 6 Oct 2026), and counting that flagged EXITS CHANGED on
-- nearly every arrival. Only an exit appearing, vanishing, or naming a DIFFERENT room counts.
local function exits_diff(a, b)
  a, b = a or {}, b or {}
  local out = {}
  for _, dir in ipairs(sorted_dirs(a)) do
    if b[dir] == nil then out[#out + 1] = "-" .. dir end
  end
  for _, dir in ipairs(sorted_dirs(b)) do
    local was, now = a[dir], b[dir]
    if was == nil then out[#out + 1] = "+" .. dir
    elseif was ~= now and was ~= 0 and now ~= 0 then out[#out + 1] = dir .. " " .. was .. "->" .. now end
  end
  return out
end

-- ---------- persistence ----------
-- Rooms are saved as an ARRAY of records with the number inside, not as an
-- object keyed by number: JSON object keys are strings, so the obvious
-- shape would silently turn every room id into "50942" and back again.
-- ---------- places ----------
local function place_named(name)
  name = tostring(name or ""):lower()
  for i, pl in ipairs(places) do if pl.name:lower() == name then return i, pl end end
  return nil
end
local function place_of(num)
  for _, pl in ipairs(places) do if pl.num == num then return pl end end
  return nil
end
local function places_of(num)
  local out = {}
  for _, pl in ipairs(places) do if pl.num == num then out[#out + 1] = pl.name end end
  return out
end
-- a room reference as typed: a number, or a place's name
local function resolve_room(text)
  text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local n = tonumber(text)
  if n then return n end
  local _, pl = place_named(text)
  if pl then return pl.num, pl.name end
  return nil
end

-- ---------- one map, many characters (1.21.0) ----------
-- The map file is shared by every character on the host, but each session holds its OWN
-- copy in memory and used to write that copy over the file whole. With two characters
-- open, the one standing still saved its login-time map every time a room was re-sent -
-- and the other's exploring was gone. Now every write carries a revision (REV_KEY, a
-- second key in the same file write); a session that sees a revision it did not write
-- reads the file and MERGES it before it writes, and checks once a second so another
-- character's new rooms show up while you play. The merge, against `nums` (the rooms
-- the file held when this session last read or wrote it):
--   a room only in the file      -> new from elsewhere, taken - unless it is in `nums`,
--                                   which means it was forgotten HERE: stays forgotten
--   a room only here             -> new here, kept - unless it is in `nums`, which means
--                                   it was forgotten THERE (or wiped): dropped, except
--                                   the room you stand in
--   a room in both               -> field by field: links, shifting marks, edges and doors
--                                   added by hand join up (this side's wins a conflict, and
--                                   a known destination beats a withheld 0), visits take
--                                   the larger count, a note fills an empty one
--   names, favourites, places    -> taken from the file unless this session changed them
--                                   since it last synced (then this session's go out)
-- FLUSH_SECS is the cadence for what the map KNOWS. A visit to a room it already has
-- changes only that room's visit count, and writing the whole map for that - 720 KB
-- encoded and a 1.4 MB file replaced every fifteen seconds of walking, with every other
-- character on the MUD reading it back and merging it each time - bought nothing anyone
-- would miss. Counts alone go out this often instead, and whenever the map is written
-- anyway, at a disconnect, or on 'mapk save' (1.23.0).
HL.VISITS_SECS = 300
HL.visits_dirty = false   -- only visit counts have changed since the last write
HL.saved_at = 0           -- the clock second of the last write
HL.names_gen = 0          -- bumped when a known room is renamed by the server (see the Doors table)
HL.REV_KEY = "rooms.rev"
HL.sync = { rev = nil, nums = {}, meta = "", n = 0, id = tostring({}):match("(%x+)$") or "s" }

-- A saved room record -> (num, room, links pruned); the shape load() has always read.
function HL.room_from(r)
  local num = tonumber(r.num)
  if not num then return nil end
  local room = { name = tostring(r.name or ""), area = tostring(r.area or ""),
                 exits = type(r.exits) == "table" and r.exits or {},
                 walked = type(r.walked) == "table" and r.walked or {},
                 visits = tonumber(r.visits) or 0 }
  -- only kept when non-empty, so an old save (no such fields) loads unchanged
  if type(r.shift) == "table" and next(r.shift) ~= nil then room.shift = r.shift end
  if type(r.vary) == "table" and next(r.vary) ~= nil then room.vary = r.vary end
  if type(r.edge) == "table" and next(r.edge) ~= nil then room.edge = r.edge end
  if type(r.custom) == "table" and next(r.custom) ~= nil then room.custom = r.custom end
  if type(r.note) == "string" and r.note ~= "" then room.note = r.note:sub(1, NT.MAX) end
  room.arev, room.rated, room.hand = tonumber(r.arev), r.rated or nil, r.hand or nil
  -- drop links learned in a direction the room's listing does not name (see unlisted)
  local pruned = 0
  for d in pairs(room.walked) do
    if unlisted(room, d) then room.walked[d] = nil ; pruned = pruned + 1 end
  end
  return num, room, pruned
end

-- Names, favourites (with their names) and places as a saved file holds them, read the
-- way load() always read them: caps applied, a name for a room that is no favourite dropped.
function HL.meta_from(data)
  local m = { names = {}, favs = {}, favnames = {}, places = {} }
  for _, n in ipairs(type(data.names) == "table" and data.names or {}) do
    local seed = tonumber(n.seed)
    if seed and type(n.name) == "string" and n.name ~= "" then m.names[seed] = n.name end
  end
  for _, f in ipairs(type(data.favs) == "table" and data.favs or {}) do
    local num = tonumber(f)
    if num and #m.favs < FAV_CAP then m.favs[#m.favs + 1] = num end
  end
  for _, fn in ipairs(type(data.favnames) == "table" and data.favnames or {}) do
    local num, name = tonumber(fn.num), type(fn.name) == "string" and fn.name or ""
    if num and name ~= "" then
      for _, f in ipairs(m.favs) do
        if f == num then m.favnames[num] = name:sub(1, HL.FAVNAME_MAX) break end
      end
    end
  end
  for _, pl in ipairs(type(data.places) == "table" and data.places or {}) do
    local num, name = tonumber(pl.num), tostring(pl.name or "")
    if num and name ~= "" and #m.places < PLACE_CAP then m.places[#m.places + 1] = { name = name, num = num } end
  end
  return m
end
function HL.meta_now() return { names = mapnames, favs = favs, favnames = HL.favnames, places = places } end
-- One string per state of the meta, to tell "changed here since the last sync" cheaply.
function HL.meta_sig(m)
  local p, seeds = {}, {}
  for seed in pairs(m.names) do seeds[#seeds + 1] = seed end
  table.sort(seeds)
  for _, s in ipairs(seeds) do p[#p + 1] = "m" .. s .. "=" .. m.names[s] end
  for _, f in ipairs(m.favs) do p[#p + 1] = "f" .. f .. "=" .. (m.favnames[f] or "") end
  for _, pl in ipairs(m.places) do p[#p + 1] = "p" .. pl.num .. "=" .. pl.name end
  return table.concat(p, "\n")
end
-- Take it in place: other code holds these tables, so they are emptied and refilled.
function HL.meta_apply(m)
  for k in pairs(mapnames) do mapnames[k] = nil end
  for k, v in pairs(m.names) do mapnames[k] = v end
  for i = #favs, 1, -1 do favs[i] = nil end
  for i, v in ipairs(m.favs) do favs[i] = v end
  HL.favnames = m.favnames
  for i = #places, 1, -1 do places[i] = nil end
  for i, v in ipairs(m.places) do places[i] = v end
end

-- Fold room `theirs` into room `mine`; true if mine changed.
function HL.merge_room(mine, theirs)
  local changed = false
  for _, f in ipairs({ "exits", "walked", "shift", "vary", "edge", "custom" }) do
    if type(theirs[f]) == "table" then
      for k, v in pairs(theirs[f]) do
        local cur = mine[f] and mine[f][k]
        local cn, vn = tonumber(cur), tonumber(v)
        if cur == nil or (f ~= "custom" and cn == 0 and vn and vn ~= 0) then
          mine[f] = mine[f] or {}
          mine[f][k] = v ; changed = true
        end
      end
    end
  end
  if (theirs.visits or 0) > (mine.visits or 0) then mine.visits = theirs.visits ; changed = true end
  if (theirs.arev or 0) > (mine.arev or 0) then
    mine.area, mine.arev, mine.rated, mine.hand = theirs.area, theirs.arev, theirs.rated, theirs.hand ; changed = true
  end
  if not mine.note and theirs.note then mine.note = theirs.note ; changed = true end
  return changed
end

-- Fold a saved file into the map in memory (the rules above). Returns rooms added, rooms
-- dropped, and whether anything else changed.
function HL.absorb(data)
  local S = HL.sync
  local base, theirs = S.nums, {}
  local added, dropped, changed = 0, 0, false
  for _, r in ipairs(type(data.rooms) == "table" and data.rooms or {}) do
    local num, room = HL.room_from(r)
    if num then
      theirs[num] = true
      if rooms[num] then
        if HL.merge_room(rooms[num], room) then changed = true end
      elseif not base[num] then
        rooms[num] = room ; known = known + 1 ; added = added + 1
      end
    end
  end
  for num in pairs(base) do
    if not theirs[num] and rooms[num] and num ~= here then
      rooms[num] = nil ; known = known - 1 ; dropped = dropped + 1
    end
  end
  local m = HL.meta_from(data)
  local msig = HL.meta_sig(m)
  if HL.meta_sig(HL.meta_now()) == S.meta and msig ~= S.meta then
    HL.meta_apply(m) ; changed = true
  end
  S.nums, S.meta = theirs, msig
  if added + dropped > 0 or changed then forget_adjacency() end
  return added, dropped, changed
end

-- Has another session written since we last read or wrote? Then take its work in.
-- Cheap when nothing changed: one small key. An unreadable file is left alone here, as
-- load() leaves it (and not re-read every second).
function HL.sync_in()
  local S = HL.sync
  local rev = WORLD.get(HL.REV_KEY)
  if rev == S.rev then return 0, 0, false end
  S.rev = rev
  local raw = WORLD.get(STORE_KEY)
  local data = { rooms = {} }                 -- no file at all: wiped elsewhere
  if raw ~= nil then
    local ok, d = pcall(scrye.json.decode, raw)
    if not ok or type(d) ~= "table" or type(d.rooms) ~= "table" then return 0, 0, false end
    data = d
  end
  return HL.absorb(data)
end

-- A new revision for a write of ours: unique to this session.
function HL.next_rev()
  HL.sync.n = HL.sync.n + 1
  return HL.sync.id .. "." .. HL.sync.n
end

local function save(force)
  HL.sync_in()      -- another character's rooms first, so this write carries them too
  if not (dirty or force or (HL.visits_dirty and now - HL.saved_at >= HL.VISITS_SECS)) then return end
  local list, nums = {}, {}
  for num, r in pairs(rooms) do
    nums[num] = true
    list[#list + 1] = { num = num, name = r.name, area = r.area,
                        exits = r.exits, walked = r.walked, visits = r.visits,
                        shift = r.shift, vary = r.vary, edge = r.edge, custom = r.custom,
                        note = r.note, arev = r.arev, rated = r.rated, hand = r.hand }
  end
  local names = {}
  for seed, nm in pairs(mapnames) do names[#names + 1] = { seed = seed, name = nm } end
  local pls = {}
  for _, pl in ipairs(places) do pls[#pls + 1] = { name = pl.name, num = pl.num } end
  -- favourites' names as a list: a JSON object's keys would come back as strings
  local fns = {}
  for _, num in ipairs(favs) do
    if HL.favnames[num] then fns[#fns + 1] = { num = num, name = HL.favnames[num] } end
  end
  local doc = scrye.json.encode{ ver = STORE_VER, rooms = list, names = names,
                                 favs = favs, favnames = fns, places = pls }
  local rev = HL.next_rev()
  -- one file write for both, where the host has setMany (API 1.6): a reader never sees
  -- the new map under the old revision
  if WORLD.setMany then WORLD.setMany({ [STORE_KEY] = doc, [HL.REV_KEY] = rev })
  else WORLD.set(STORE_KEY, doc) ; WORLD.set(HL.REV_KEY, rev) end
  HL.sync.rev, HL.sync.nums, HL.sync.meta = rev, nums, HL.meta_sig(HL.meta_now())
  dirty = false
  HL.visits_dirty = false
  HL.saved_at = now
  return #list
end

local function load()
  -- One-time migration: a map saved before scrye.shared existed sits in the private
  -- store. If the shared store is real and empty while the private one has a map, adopt
  -- it - the private copy is left in place as a backup (nothing writes it again).
  if scrye.shared and scrye.shared.get(STORE_KEY) == nil then
    local old = scrye.store.get(STORE_KEY)
    if old ~= nil then
      scrye.shared.set(STORE_KEY, old)
      note("map moved to the MUD-shared store - every character on this world sees it now")
    end
  end
  HL.sync.rev = WORLD.get(HL.REV_KEY)
  local raw = WORLD.get(STORE_KEY)
  if not raw then return end
  local ok, data = pcall(scrye.json.decode, raw)
  if not ok or type(data) ~= "table" or type(data.rooms) ~= "table" then
    note("saved rooms could not be read - starting empty, and NOT overwriting the file yet")
    note("  'mapk save' will overwrite it once you are happy to lose whatever was there")
    return
  end
  local pruned, nums = 0, {}
  for _, r in ipairs(data.rooms) do
    local num, room, p = HL.room_from(r)
    if num then
      if not rooms[num] then known = known + 1 end
      rooms[num] = room ; nums[num] = true
      pruned = pruned + p
    end
  end
  if pruned > 0 then
    dirty = true
    note(string.format("dropped %d learned link(s) in directions their rooms have no exit for - mis-paired moves, not exits", pruned))
  end
  HL.meta_apply(HL.meta_from(data))
  HL.sync.nums, HL.sync.meta = nums, HL.meta_sig(HL.meta_now())
end

-- 'mapk place <name> [<n>]' and the Places box: bookmark a room under a name. A name
-- already in use moves to the new room; numbers are refused as names (they would
-- collide with room numbers in 'mapk go').
local function place_add(name, num)
  name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" then
    note("mapk place <name> [<room>]   bookmark this room (or that one) under a name; 'mapk places' lists them")
  elseif tonumber(name) then note("a place needs a name, not a number")
  elseif not num or not rooms[num] then note("we are not anywhere the store knows - walk one room first")
  else
    local _, old = place_named(name)
    if old then
      old.num = num
      note(string.format("place '%s' moved to %d %s", old.name, num, name_of(num)))
    elseif #places >= PLACE_CAP then
      note("places are full (" .. PLACE_CAP .. ") - 'mapk unplace <name>' frees one")
      return
    else
      places[#places + 1] = { name = name, num = num }
      note(string.format("place '%s': %d %s - 'mapk go %s' walks there", name, num, name_of(num), name))
    end
    dirty = true ; save() ; draw()
  end
end

-- ---------- notes (1.15.0) ----------
-- Your own words about a room - "the guard here hits hard", "lever: pull" - shown when you
-- hover it, in its details line and beside where you stand, and marked 'n' on the map.
-- Written by 'mapk note', by the note box on the Map tab, or from a room's right-click
-- menu. The box edits the room the details line is about (the one you last clicked), or
-- the room you stand in when you have clicked none. Kept with the map, so every character
-- on the MUD sees them; never put in an export - they are yours, not the map's.
function NT.target() return detail_num or here end

-- Fill the box with a room's note when the room it is about CHANGES - not on every
-- redraw, which would wipe what you were half-way through typing.
function NT.fill(num, force)
  if num ~= NT.box_for or force then
    NT.box_for = num
    scrye.setState(P .. "notebox", (num and rooms[num] and rooms[num].note) or "")
  end
end

function NT.set(num, text)
  if not num or not rooms[num] then
    note("no room to write a note on - walk one room first, or click one on the map") ; return
  end
  text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if text == "" or text == "-" then
    if not rooms[num].note then note(string.format("no note on %d %s", num, name_of(num))) ; return end
    rooms[num].note = nil
    note(string.format("note removed from %d %s", num, name_of(num)))
  else
    if #text > NT.MAX then
      note(string.format("(kept the first %d characters)", NT.MAX))
      text = text:sub(1, NT.MAX)
    end
    rooms[num].note = text
    note(string.format("note on %d %s: %s", num, name_of(num), text))
  end
  dirty = true ; save() ; NT.fill(num, true) ; draw()
end

function NT.list()
  local nums = {}
  for num, r in pairs(rooms) do if r.note then nums[#nums + 1] = num end end
  if #nums == 0 then note("no notes yet - 'mapk note <text>' writes one on the room you stand in") ; return end
  table.sort(nums)
  note(#nums .. " note(s):")
  for i, num in ipairs(nums) do
    if i > LIST_CAP then note("  ... and " .. (#nums - LIST_CAP) .. " more") break end
    note(string.format("  %d %s [%s]: %s", num, name_of(num), area_of(rooms[num]), rooms[num].note))
  end
end

-- ---------- find ----------
-- 'mapk find <text>' / the Find tab: every room whose NAME contains the text (case-blind),
-- lit on the map ('f') and listed with the map each is on; blank clears. Session-local.
local refresh_findlist                     -- defined with the panel
local function find_rooms(text)
  HL.gap_for = nil                         -- a search of your own replaces a gap's rooms
  find_text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
  find_hits = {}
  local n = 0
  if find_text ~= "" then
    for num, r in pairs(rooms) do
      if tostring(r.name or ""):lower():find(find_text, 1, true) then find_hits[num] = true ; n = n + 1 end
    end
  end
  if find_text == "" then note("find cleared")
  elseif n == 0 then note("no room named like '" .. find_text .. "' - names only; 'mapk rooms <area>' lists an area")
  else note(n .. " room(s) named like '" .. find_text .. "' - lit on the map, listed on the Find tab") end
  if refresh_findlist then refresh_findlist() end
  draw()
end

-- ---------- the move queue ----------
-- One entry per movement command sent, in send order, each remembering the
-- room it was sent FROM. Pairing a move with the room that followed it is
-- how a link gets learned -- and the 'from' is what makes a wrong pairing
-- detectable instead of silently written down.
local function queue_move(dir, from)
  moves[#moves + 1] = { dir = dir, from = from or here, at = now }
end

local function prune_moves()
  while moves[1] and (now - moves[1].at) > MOVE_TTL do table.remove(moves, 1) end
end

-- ---------- areas (3K) ----------
-- MIP names no area, but the MUD has a command that does (see 'rating' below). Until it has
-- answered, and where it does not: a known room keeps the area it has; a new room belongs to the area of the
-- room you walked in from. Not walked in (a teleport), or in through an exit marked as a border
-- ('mapk border <dir>'): "Unknown", until you name it ('mapk area <name>').
HL.AREA_CAP = 100       -- new rooms 'explore area' takes when no number is given
function HL.area_for(num)
  if rooms[num] then return rooms[num].area end
  prune_moves()
  local mv, src = moves[1], here and rooms[here]
  if src and mv and mv.from == here and not (src.edge and src.edge[mv.dir]) then return src.area end
  return "Unknown"
end

-- 'rating' (Joakim, 26 Dec 2026) prints four lines about where you stand:
--   AREA NAME: Chess Board [Tiro]
--   AREA RATING -> Be on Guard
--   Monster class range since inception: 92 to 17,402,859
--   Monster class range for this boot  : 5,513 to 7,231,703  (Average: 4,308,442)
-- In town, and in the realms between areas, there is no area and it is one line:
--   AREA RATING -> Caution is Advised [Mud]
-- Those rooms are "Unknown", the same as 3Scapes files them.
-- The map asks once in every room, keeps the name (without the bracket) and hides the answer;
-- typed by you it is shown, and read all the same. The question goes out on the arrival and
-- only when no other move is on its way, so the answer is always about that room.
HL.R = { on = true, seen = false, dead = false, misses = 0, none = {}, WAIT = 4 }

-- the room as other plugins hear it, exits resolved: walked beats told
function HL.say_room(num)
  local r, ex = rooms[num], {}
  for d, v in pairs(r.exits or {}) do ex[d] = v end
  for _, e in ipairs(neighbours(r)) do
    if ex[e.dir] ~= nil and (tonumber(ex[e.dir]) or 0) == 0 then ex[e.dir] = e.to end
  end
  scrye.emit("map.room", scrye.json.encode({ num = num, name = r.name, area = r.area, exits = ex,
    shift = (r.shift and next(r.shift) ~= nil) and r.shift or nil }))
end

function HL.rate_over()
  local R = HL.R
  if R.timer then scrye.cancel(R.timer) ; R.timer = nil end
  R.ask = nil
  local f = R.after ; R.after = nil
  if f then f() end
end

function HL.rate_open(ours)
  local R = HL.R
  R.ask = { num = here, ours = ours }
  R.timer = scrye.after(R.WAIT, function()
    R.timer = nil
    if ours then
      R.none[R.ask.num] = true          -- not again this session
      R.misses = R.misses + 1
      if not R.seen and R.misses >= 3 and not R.dead then
        R.dead = true
        note("the MUD does not answer 'rating', so areas are yours to name ('mapk area <name>')")
      end
    end
    HL.rate_over()
  end)
end

-- Ask about the room we stand in, unless it is known or the answer could be about another one.
-- True when the question went out.
function HL.rate_ask()
  local R, r = HL.R, here and rooms[here]
  if not r or r.rated or r.hand or not R.on or R.dead or R.ask or R.none[here] or fighting then return false end
  prune_moves()
  if #moves > 0 then return false end
  HL.rate_open(true)
  scrye.send("rating")
  return true
end

function HL.rate_named(name)
  local R = HL.R
  local num = R.ask.num
  R.seen, R.misses, R.ask.named = true, 0, true
  name = name:gsub("%s*%b[]%s*$", ""):gsub("^%s+", ""):gsub("%s+$", ""):sub(1, 60)
  local r = rooms[num]
  if not r then return end
  r.rated = true ; dirty = true
  if name == "" then name = "Unknown" end
  if r.hand or r.area == name then return end
  HL.keep_name(num)
  r.area = name ; r.arev = (r.arev or 0) + 1
  HL.names_gen = HL.names_gen + 1
  forget_adjacency()
  if talking then note("  " .. num .. (name == "Unknown" and " is in no area (town, or a realm between areas)" or " is in " .. name)) end
  draw()
  if num == here then HL.say_room(num) end
end

scrye.onLine(function(line)
  local R = HL.R
  local text = tostring(line or ""):gsub("^>%s*", "")
  if R.bare then                        -- the prompt after an answer nobody asked to see
    if text:find("^Monster class range") then return false end
    R.bare = nil
    if text == "" then return false end
  end
  if not R.ask then return end
  local hide = nil
  if R.ask.ours then hide = false end      -- false hides the line, nil leaves it alone
  local name = text:match("^AREA NAME:%s*(.-)%s*$")
  if name then
    if not R.ask.named then HL.rate_named(name) end
    return hide
  end
  if text:find("^AREA RATING %->") and not R.ask.named then      -- no name came first: no area here
    R.bare = R.ask.ours or nil
    HL.rate_named("")
    HL.rate_over()
    return hide
  end
  if text:find("^AREA RATING %->") or text:find("^Monster class range since inception") then return hide end
  if text:find("^Monster class range for this boot") then
    R.bare = R.ask.ours or nil
    HL.rate_over()
    return hide
  end
end)
scrye.onDisconnect(function()
  HL.R.after = nil ; HL.rate_over()
  HL.R.none, HL.R.misses, HL.R.dead, HL.R.bare = {}, 0, false, nil
end)

-- ---------- the feed ----------
local function on_room_info(json)
  msgs = msgs + 1
  if quiet_timer then scrye.cancel(quiet_timer); quiet_timer = nil end

  local r = scrye.json.decode(json)
  if type(r) ~= "table" then
    note("Room.Info arrived but did not decode as an object: " .. tostring(json))
    return
  end

  local num = tonumber(r.num)
  if not num then
    note("Room.Info with no usable 'num' - " .. tostring(json))
    return
  end

  local name  = tostring(r.name or "")
  local area  = HL.area_for(num)
  local exits = type(r.exits) == "table" and r.exits or {}

  -- ---- two reasons not to map this arrival ----
  --
  -- A HOLD: another plugin owns movement in unmappable space. Same event and same meaning
  -- as the shipped 3s-map's, so the chaos-sea explorer holds both mappers with one emit and
  -- neither has to know the other exists.
  --
  -- Or the room is a SEA OF CHAOS LAYER, which is unmappable whether anything is holding or
  -- not -- you can walk in there yourself with no bot running. Every layer room on every
  -- layer is num 60494, so recording them would not build a wrong map; it would build ONE
  -- room wearing self-links in every direction you were ever seen to walk, parked in the
  -- Unknown grid beside the main town. Matched by NAME, because the number is exactly what
  -- cannot tell them apart -- that is the whole problem.
  --
  -- The sea's ENTRANCE ("A swirling Sea of Chaos", num 266, area "The Sea of Chaos") is a
  -- real, stable room with a real exit, and stays mapped: it is how you find the sea.
  local sea = name:match("^[Ll]ayer%s+%w+%s+of%s+the%s+Sea%s+of%s+Chaos") ~= nil
  if sea ~= in_sea then
    in_sea = sea
    note(sea and "Sea of Chaos - not mapping in here: every layer room is the same number"
              or "left the Sea of Chaos - mapping again")
  end
  if held_by or sea or num <= 0 then
    -- Forget where we were, exactly as a reconnect does. Otherwise the first arrival back in
    -- real space pairs with the move that took us in, and a link gets learned across ground
    -- nobody mapped -- the sea stitched onto Midgard by a door that does not exist.
    here = nil
    moves = {}
    return             -- (nothing the map stores changed: nothing to write)
  end

  local from = here
  local prev = rooms[num]
  if prev and prev.exits and next(exits) == nil then for d, v in pairs(prev.exits) do exits[d] = v end end
  -- A shifting exit's TOLD destination is one ride's noise -- the elevator names
  -- whichever floor it happens to be at -- so storing it would flag EXITS CHANGED
  -- on every visit and re-teach the lie the mark exists to unlearn. Neutered to 0
  -- (a way out, destination unknown); the mark itself still draws it as '~'.
  if prev and prev.shift then
    for d in pairs(prev.shift) do if exits[d] ~= nil then exits[d] = 0 end end
  end
  local diff = prev and exits_diff(prev.exits, exits) or {}
  local changed = #diff > 0
  -- and keep what we were told before where this visit withholds it
  if prev and prev.exits then
    for d, v in pairs(exits) do
      local old = prev.exits[d]
      if v == 0 and old and old ~= 0 and not (prev.shift and prev.shift[d]) then exits[d] = old end
    end
  end

  local shape_changed = (not prev) or changed or (prev and prev.area ~= area)
  -- Did this visit teach the store anything? A new room, a changed listing, area or name,
  -- or a destination the server names now and withheld before (which is not a "change"
  -- above - the listing is the same - but is new knowledge all the same).
  local learned = shape_changed or (prev and prev.name ~= name) or false
  if prev and not learned then
    for d, v in pairs(exits) do
      if prev.exits[d] ~= v then learned = true ; break end
    end
  end
  if not prev then
    known = known + 1
    stats.new = stats.new + 1
    rooms[num] = { name = name, area = area, exits = exits, walked = {}, visits = 1 }
  else
    if prev.name ~= name then HL.names_gen = HL.names_gen + 1 end   -- the Doors table shows names
    if prev.area ~= area then HL.keep_name(num) end
    prev.name, prev.area, prev.exits = name, area, exits
    prev.visits = prev.visits + 1
  end
  local moved = (here ~= num)
  -- What was typed before an arrival is what took you there; a room re-sent without a move
  -- (a door that refused, a room that changed) clears it, so a command that went nowhere is
  -- never pinned on a later move.
  if moved then HL.last_hop = { from = here, to = num, cmds = HL.typed } end
  HL.typed = {}
  here = num
  if learned then dirty = true else HL.visits_dirty = true end
  if shape_changed then forget_adjacency() end

  -- Pair this arrival with the move that caused it.
  prune_moves()
  local mv = table.remove(moves, 1)
  if mv and mv.from == from and from ~= num then
    for _, q in ipairs(moves) do if q.from == from then q.from = num end end
  end
  local learned, contradiction, rode_shift, auto_shift = nil, nil, false, false
  local fight_skip = false
  if mv then
    if mv.from ~= from then
      -- Our idea of where that move started is not where we actually were.
      -- A move failed, or something moved us. Either way the pairing is
      -- worthless: drop the whole queue rather than write a wrong link.
      stats.desyncs = stats.desyncs + 1
      moves = {}
      if talking then
        note("out of step - a move did not land where the queue expected, so nothing was learned from it")
      end
    elseif from and rooms[from] then
      local src = rooms[from]
      local told = src.exits and src.exits[mv.dir]
      src.walked = src.walked or {}
      if src.shift and src.shift[mv.dir] then
        -- Marked shifting: the ride is real -- 'here' has already moved -- but the
        -- link would be one ride's lie, so nothing is learned from it.
        rode_shift = true
      elseif unlisted(src, mv.dir) then
        -- The room we left has no such exit: this arrival was not that move's doing
        -- (being led, a lag-shuffled queue, a ride). Learn nothing, and let the queue go
        -- - whatever else is in it is out of step too.
        stats.desyncs = stats.desyncs + 1
        moves = {}
        if talking then
          note(string.format("  %d has no exit '%s' - that arrival was not the move's doing; nothing learned", from, mv.dir))
        end
      elseif fighting and HL.known_end(src, mv.dir, told) and HL.known_end(src, mv.dir, told) ~= num then
        -- Mid-fight, a move that lands somewhere other than where that exit is known to go
        -- is a wimpy retreat (or a shove) racing the move, not the exit changing: walks now
        -- carry on through fights, and believing this would rewrite a good link - and
        -- twice would mark it shifting. Learn nothing; the queue is out of step too.
        fight_skip = true
        stats.desyncs = stats.desyncs + 1
        moves = {}
        if talking then
          note(string.format("  mid-fight: %d's '%s' is known to lead to %d, not here - nothing learned",
                             from, mv.dir, HL.known_end(src, mv.dir, told)))
        end
      elseif src.walked[mv.dir] ~= num then
        local old = src.walked[mv.dir]
        src.walked[mv.dir] = num
        stats.walked = stats.walked + 1
        learned = (told == nil or told == 0)
        forget_adjacency()          -- a new edge changes what connects to what
        -- Our own feet have now seen this exit end somewhere NEW. Once is a
        -- correction and the fresh walk deserves the belief it just got; twice is
        -- an elevator (Joakim's Megacity lift, 28 Aug 2026: 44346's 's' names a
        -- different floor's lobby every ride). At twice the exit is marked
        -- shifting automatically and stops being believed at all.
        if old and old ~= 0 then
          src.vary = src.vary or {}
          src.vary[mv.dir] = (src.vary[mv.dir] or 0) + 1
          if src.vary[mv.dir] >= 2 then
            src.shift = src.shift or {}
            src.shift[mv.dir] = true
            src.walked[mv.dir] = nil
            if src.exits and src.exits[mv.dir] ~= nil then src.exits[mv.dir] = 0 end
            src.vary[mv.dir] = nil
            if next(src.vary) == nil then src.vary = nil end
            auto_shift = true
            forget_adjacency()
          end
        end
      end
      -- No DISAGREES for a shifting exit: disagreement is its nature, not news --
      -- and the ride that just triggered the auto-mark said something better.
      if told and told ~= 0 and told ~= num and not (rode_shift or auto_shift or fight_skip) then
        stats.contradictions = stats.contradictions + 1
        contradiction = told
      end
    end
  end

  if talking then
    note(string.format("%-6d %-34s [%s]  %s%s",
      num,
      name ~= "" and name or "(no name)",
      area ~= "" and area or "?",
      describe_exits(rooms[num], num),
      prev and (changed and ("   EXITS CHANGED (" .. table.concat(diff, ", ") .. ")") or "   (again)") or "   NEW"))
    if contradiction and from then
      note(string.format("  DISAGREES: %d says %s leads to %d, but walking it arrived at %d",
                         from, mv.dir, contradiction, num))
      note("  a shifting exit, a portal, or a randomly generated map. The walk is believed.")
      note("  (an elevator or portal? 'mapk shift " .. from .. " " .. mv.dir
           .. "' stops it being believed at all)")
    end
    if rode_shift and from then
      note(string.format("  %s from %d is marked shifting - arrived at %d, nothing recorded",
                         mv.dir, from, num))
    end
    if auto_shift and from then
      note(string.format("  %s from %d has now ended somewhere new twice - marked SHIFTING", mv.dir, from))
      note("  an elevator or a portal: ride it yourself; routes will not use it"
           .. " ('mapk shift " .. from .. " " .. mv.dir .. " off' undoes this)")
    end
  end

  view_z = nil          -- moving means we care about our own level again
  if route_show and moved then route_show = nil end   -- a shown route is for where you stood
  los = nil             -- the sight marks were from the room we left; Room.Map redraws them
  if HL.map_feed and drawing then
    HL.draw_owed = true      -- Room.Map is on its way: it draws this arrival, once
    if HL.owed_timer then scrye.cancel(HL.owed_timer) end
    HL.owed_timer = scrye.after(HL.OWED_WAIT, function()
      HL.owed_timer = nil
      if HL.draw_owed then HL.map_feed = false ; draw() end   -- no grid came: stop waiting for them
    end)
  else
    draw()
  end
  -- The position oracle for other plugins: every mapped arrival, exactly as stored. Held
  -- and sea arrivals never reach this line, so the feed goes quiet exactly when the map
  -- does. Emitted before walk_arrived so a listener hears the room before any step the
  -- walker takes because of it.
  -- Exits go out RESOLVED, as the handover's do: walked beats told, and an exit the
  -- server withholds (0) carries the destination this store learned by walking it, so a
  -- listener's graph keeps the links the server never names. The listing is the
  -- server's: every direction it names is here, unresolved ones still 0.
  local rs = rooms[num].shift
  local resolved = {}
  for d, v in pairs(exits) do resolved[d] = v end
  for _, e in ipairs(neighbours(rooms[num])) do
    if not e.guess and resolved[e.dir] ~= nil and (tonumber(resolved[e.dir]) or 0) == 0 then resolved[e.dir] = e.to end
  end
  scrye.emit("map.room", scrye.json.encode({
    num = num, name = name, area = area, exits = resolved,
    shift = (rs and next(rs) ~= nil) and rs or nil,   -- so a listener's fence sees the mark
  }))
  -- The question goes out before the walker's next step, or it would be asked in the next room.
  -- A sweep fenced to an area waits for the answer: it is what says whether we are still inside.
  if HL.rate_ask() and exploring and explore_area then
    local w = walk
    HL.R.after = function() if w and walk == w then walk_arrived() end end
    return
  end
  walk_arrived()        -- last, so 'here' and the store are already correct
end

local function on_command(cmd)
  local raw = tostring(cmd or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local word = raw:lower()
  -- the parts of a hand-added link the walker is sending: its own, not you moving
  if word == "rating" then
    if HL.R.ask and HL.R.ask.ours and not HL.R.ask.sent then HL.R.ask.sent = true ; return end    -- ours going out
    if not HL.R.ask and here and rooms[here] and #moves == 0 then HL.rate_open(false) end
  end
  if walk and walk.custom_parts and (walk.custom_parts[word] or 0) > 0 then
    walk.custom_parts[word] = walk.custom_parts[word] - 1
    return
  end
  -- One of the walker's own steps going out (several at once with fast walk on): queued
  -- with the room the ROUTE sends it from, because when a burst goes out every echo comes
  -- back before the first step lands - 'here' is still the room the burst left.
  if walk and walk.own then
    for i, o in ipairs(walk.own) do
      if o.dir:lower() == word then
        table.remove(walk.own, i)
        queue_move(o.dir, o.from)
        return
      end
    end
  end
  -- what you typed, for 'mapk link' to name the door you just went through
  if raw ~= "" and not word:match("^mapk") then
    HL.typed[#HL.typed + 1] = raw
    if #HL.typed > 5 then table.remove(HL.typed, 1) end
  end
  local dir = MOVE[word]
  -- The server NAMES nonstandard exits in Room.Info ("exit", "vortex", "portal"...), and
  -- typing one of those names from this room IS a move - the room's own feed says so. Pair
  -- it like any compass step, or the door only ever gets learned one way and the map ends
  -- up with islands no route crosses (Joakim's roads, 25 Aug: every road<->area crossing
  -- was such a door, and 'walk to that map' could not leave the roads). Only words the
  -- CURRENT room's exits table names qualify - a guess ("look"? "flee"?) queued here would
  -- pair with the next real arrival and write a link nobody walked.
  if not dir and here and rooms[here] and rooms[here].exits and rooms[here].exits[word] ~= nil then
    dir = word
  end
  if dir then queue_move(dir) end
  if walk and dir then
    if walk.sent == dir then
      walk.sent = nil                    -- that was our own step going out
    else
      -- You moved while we were walking. Two hands on the wheel is how a
      -- walker ends up somewhere nobody chose; yours wins.
      walk_stop("you moved yourself - walk stopped where you are")
    end
  end
end

-- ---------- search ----------
-- Breadth-first over number -> number links: the shortest known route, in
-- steps. Returns a list of { dir, to } or nil plus why not.
local function bfs(from, want)
  if not rooms[from] then return nil, "we are not in a room this store knows" end
  local prev, seen, queue, touched = {}, { [from] = true }, { from }, 0
  local head = 1
  while head <= #queue do
    local at = queue[head]; head = head + 1
    touched = touched + 1
    if touched > BFS_CAP then return nil, "search got too large" end
    if want(at, rooms[at]) and at ~= from then
      local steps, cur = {}, at
      while cur ~= from do
        local p = prev[cur]
        table.insert(steps, 1, { dir = p.dir, to = cur, custom = p.custom, guess = p.guess })
        cur = p.from
      end
      return steps
    end
    for _, e in ipairs(neighbours(rooms[at])) do
      if rooms[e.to] and not seen[e.to] then
        seen[e.to] = true
        prev[e.to] = { from = at, dir = e.dir, custom = e.custom, guess = e.guess }
        queue[#queue + 1] = e.to
      end
    end
  end
  return nil
end

local function show_path(steps)
  local dirs = {}
  for _, s in ipairs(steps) do dirs[#dirs + 1] = s.dir end
  note(#steps .. " step(s): " .. table.concat(dirs, " "))
  for i, s in ipairs(steps) do
    note(string.format("  %2d. %-5s -> %-6d %s", i, s.dir, s.to, name_of(s.to)))
  end
  note("nothing was sent - phase 1 prints the route, you walk it")
end

-- ---------- maps: area x connected component ----------
-- The adjacency the LAYOUT uses. Compass links only, in both directions: a
-- drawing may place X west of Y because Y says X is east, even though the
-- store never claims you can walk back that way. Positioning is not a claim
-- about walkability -- that distinction is exactly why the store keeps them
-- apart and the picture is free to be generous.
local adj_cache = nil
-- Declared here, above the function that clears them: a local declared after
-- its clearer would leave the clearer assigning to a global of the same name,
-- and the cache would silently never invalidate.
local maps_cache, label_cache = nil, nil
-- A link INTO a room whose way back is marked shifting is not a layout link either. The
-- elevator again: every floor's lobby says 'n' leads to the car, and the car's 's' is
-- shifting - so the car belongs to no floor, and no floor belongs to the car. Without
-- this, the lobbies' own n-links pull every floor into one map through the car, and
-- each lobby then wants the one cell south of it: Joakim's Megacity, 15 Sep 2026, floor
-- 0's rooms drawn displaced over floor 30's. Severed here, each floor is its own map,
-- the car a one-room map of its own, and the lobby's 'n' draws as '>' - a way to another
-- map, which is exactly what an elevator door is. Routes are untouched: bfs walks
-- neighbours(), not this, so 'walk to the car' still works from any lobby.
local function severed(e)
  local back = rooms[e.to]
  return back and back.shift and OPPOSITE[e.dir] and back.shift[OPPOSITE[e.dir]] or false
end

local function adjacency()
  if adj_cache then return adj_cache end
  local fwd, back = {}, {}
  for num, r in pairs(rooms) do
    for _, e in ipairs(neighbours(r)) do
      if DELTA[e.dir] and rooms[e.to] and not severed(e) then
        fwd[num] = fwd[num] or {} ; fwd[num][#fwd[num] + 1] = { dir = e.dir, to = e.to }
        back[e.to] = back[e.to] or {} ; back[e.to][#back[e.to] + 1] = { dir = e.dir, from = num }
      end
    end
  end
  adj_cache = { fwd = fwd, back = back }
  return adj_cache
end
forget_adjacency = function() HL.back = nil ; adj_cache = nil ; layout = nil ; maps_cache = nil ; label_cache = nil ; sweep_cache = nil end

-- Everything reachable from `start` without leaving its area, over compass
-- links either way. This is one map.
local function component_of(start)
  if not rooms[start] then return {}, 0, "?" end
  local area = area_of(rooms[start])
  local a = adjacency()
  local set, queue, head, n = { [start] = true }, { start }, 1, 1
  while head <= #queue do
    local at = queue[head] ; head = head + 1
    for _, e in ipairs(a.fwd[at] or {}) do
      if not set[e.to] and rooms[e.to] and area_of(rooms[e.to]) == area then
        set[e.to] = true ; n = n + 1 ; queue[#queue + 1] = e.to
      end
    end
    for _, e in ipairs(a.back[at] or {}) do
      if not set[e.from] and rooms[e.from] and area_of(rooms[e.from]) == area then
        set[e.from] = true ; n = n + 1 ; queue[#queue + 1] = e.from
      end
    end
  end
  return set, n, area
end

-- A name is filed under one room of the map it names: the lowest-numbered one on the day it
-- was given. A map that grows finds lower numbers, so any room of it may be the one (1.25.1;
-- before, only the lowest was looked at, and exploring lost the name). The lowest, if two maps
-- with a name each turn out to be one. Nil when the map has no name of its own.
function HL.name_key(set)
  local key
  for num in pairs(mapnames) do if set[num] and (not key or num < key) then key = num end end
  return key
end
-- Room `num` is about to leave its map (forgotten, or in another area now): a name filed
-- under it stays with the rooms that are left.
function HL.keep_name(num)
  local name = mapnames[num]
  if not name or not rooms[num] then return end
  local heir
  for m in pairs((component_of(num))) do if m ~= num and (not heir or m < heir) then heir = m end end
  if not heir then return end
  mapnames[num] = nil
  if not mapnames[heir] then mapnames[heir] = name end
end

-- Every map, as { area, seed (lowest room number), size, label }. The seed is
-- what names a map when an area has more than one piece, so the label is
-- stable between sessions rather than depending on where you happened to walk.
-- Cached: this is recomputed on every step otherwise, and it walks every room.
local function all_maps()
  if maps_cache then return maps_cache end
  local done, out = {}, {}
  local nums = {}
  for num in pairs(rooms) do nums[#nums + 1] = num end
  table.sort(nums)
  for _, num in ipairs(nums) do
    if not done[num] then
      local set, n, area = component_of(num)
      for m in pairs(set) do done[m] = true end
      out[#out + 1] = { area = area, seed = num, size = n, set = set }
    end
  end
  -- number the pieces only where an area actually has more than one
  local pieces = {}
  for _, m in ipairs(out) do pieces[m.area] = (pieces[m.area] or 0) + 1 end
  local seen_of = {}
  for _, m in ipairs(out) do
    if pieces[m.area] > 1 then
      seen_of[m.area] = (seen_of[m.area] or 0) + 1
      m.auto = string.format("%s #%d", m.area, seen_of[m.area])
    else
      m.auto = m.area
    end
    -- A name you gave replaces the generated one everywhere: the map list, the
    -- panel, and other maps' borders. "Unknown #1" and "Unknown #2" are correct
    -- and forgettable; "Main town" and "Chaos realm" are what you actually
    -- know. Filed under a room of the map (HL.name_key), so it survives
    -- restarts and does not move when you walk.
    m.label = mapnames[HL.name_key(m.set)] or m.auto
  end
  maps_cache = out
  return out
end

-- Which map each room belongs to, by label.
local function label_of()
  if label_cache then return label_cache end
  local idx = {}
  for _, m in ipairs(all_maps()) do
    for num in pairs(m.set) do idx[num] = m.label end
  end
  label_cache = idx
  return idx
end

-- What a map touches, named by MAP rather than by area. Naming by area is
-- the obvious version and it is useless exactly where it matters: the whole
-- point of the borders line is to tell one piece of "Unknown" from another,
-- and "Unknown #1 borders Unknown" answers nothing. "borders Unknown #2"
-- names which one, so the pieces can be followed as a chain.
-- `keep` (1.23.0): the map (or layout) object the answer is remembered on. Both live exactly
-- as long as the links they were built from - forget_adjacency() drops them - so a list
-- kept there cannot go stale. Without it the Maps tab asked this of EVERY map on EVERY
-- arrival: with 4,600 rooms in a hundred maps that was every room's exits sorted and
-- resolved once per step, 35 ms of each one (measured on Joakim's map, 13 Dec 2026).
local function borders_of(set, keep)
  if keep and keep.borders then return keep.borders end
  -- A map cannot list itself: 'not set[e.to]' already excludes every room it
  -- contains, and labels are one-per-map, so there is no second name for the
  -- map we are standing on. No separate self-check is needed and adding one
  -- would imply a case that cannot arise.
  local idx = label_of()
  local names, list = {}, {}
  for num in pairs(set) do
    for _, e in ipairs(neighbours(rooms[num])) do
      local nr = rooms[e.to]
      if nr and not set[e.to] then
        local lbl = idx[e.to] or area_of(nr)
        if not names[lbl] then names[lbl] = true ; list[#list + 1] = lbl end
      end
    end
  end
  table.sort(list)
  if keep then keep.borders = list end
  return list
end

-- ---------- layout ----------
-- Coordinates are computed here and nowhere else. Nothing is ever LOOKED UP
-- by position, so a wrong cell is a smudge on the drawing rather than a
-- wrong room, and 'mapk redraw' is a complete repair.
local function cell_key(x, y, z) return x .. "," .. y .. "," .. z end

-- A free cell near (x,y) on level z. MUD geometry is not Euclidean -- going
-- n,e,s,w can land you somewhere new -- so two rooms wanting one cell is
-- normal, not a bug. Push the newcomer to the nearest empty spot and mark it,
-- rather than dropping it or drawing a lie without saying so.
--
-- The search is bounded by the number of rooms already placed, which is
-- always enough: a square of side 2r+1 holds (2r+1)^2 cells, so once r
-- passes the placed count there are provably more cells than rooms and one
-- of them is free. Bounding it by a fixed ring instead would let a dense
-- map fail to place a room at all -- including, eventually, the room the
-- player is standing in, which the drawing then cannot draw.
local function free_near(cells, x, y, z, placed)
  for ring = 1, placed + 1 do
    for dx = -ring, ring do
      for dy = -ring, ring do
        if math.abs(dx) == ring or math.abs(dy) == ring then
          if not cells[cell_key(x + dx, y + dy, z)] then return x + dx, y + dy end
        end
      end
    end
  end
  return nil   -- unreachable given the bound above
end

local function build_layout(seed)
  local set, size, area = component_of(seed)
  local a = adjacency()
  local at, cells, displaced, placed = {}, {}, 0, 1
  at[seed] = { x = 0, y = 0, z = 0 }
  cells[cell_key(0, 0, 0)] = seed
  local queue, head = { seed }, 1

  local function place(from, dir, to, sign)
    if at[to] or not set[to] then return end
    local dv = DELTA[dir] ; if not dv then return end
    local p = at[from]
    local x, y, z = p.x + dv[1] * sign, p.y + dv[2] * sign, p.z + dv[3] * sign
    local off = false
    if cells[cell_key(x, y, z)] then
      local nx, ny = free_near(cells, x, y, z, placed)
      if not nx then return end          -- cannot happen; see free_near
      x, y, off = nx, ny, true
      displaced = displaced + 1
    end
    at[to] = { x = x, y = y, z = z, off = off }
    cells[cell_key(x, y, z)] = to
    placed = placed + 1
    queue[#queue + 1] = to
  end

  while head <= #queue do
    local from = queue[head] ; head = head + 1
    for _, e in ipairs(a.fwd[from] or {}) do place(from, e.dir, e.to, 1) end
    for _, e in ipairs(a.back[from] or {}) do place(from, e.dir, e.from, -1) end
  end

  local placed = 0
  for _ in pairs(at) do placed = placed + 1 end

  -- SECTIONS (1.14.0, Joakim 26 Oct 2026: the Ant hole). One level of a map can be several
  -- places that do not join ON that level - the ant hole's west wing one floor down, and
  -- its east wing one floor down, each reached by its own stairs. Same level number, so
  -- the drawing showed the west wing's rooms while you stood in the east wing. A section
  -- is the rooms a level's own links join - links between rooms drawn on the same level;
  -- sections are joined to each other by stairs (any other link), and the drawing shows
  -- only the ones nearest yours (see shown_sections). A link is a way between sections
  -- in BOTH directions here, so a one-way trapdoor still says the floors are near.
  local sec, sec_z, nsec = {}, {}, 0
  local nums = {}
  for num in pairs(at) do nums[#nums + 1] = num end
  for _, start in ipairs(nums) do
    if not sec[start] then
      nsec = nsec + 1
      sec[start], sec_z[nsec] = nsec, at[start].z
      local q, h = { start }, 1
      while h <= #q do
        local num = q[h] ; h = h + 1
        local function join(other)
          if at[other] and not sec[other] and at[other].z == at[num].z then
            sec[other] = nsec ; q[#q + 1] = other
          end
        end
        for _, e in ipairs(a.fwd[num] or {}) do join(e.to) end
        for _, e in ipairs(a.back[num] or {}) do join(e.from) end
      end
    end
  end
  local sadj = {}
  for _, num in ipairs(nums) do
    for _, e in ipairs(a.fwd[num] or {}) do
      local s1, s2 = sec[num], sec[e.to]
      if s2 then                         -- (a link inside a section is a harmless self-loop)
        sadj[s1] = sadj[s1] or {} ; sadj[s1][s2] = true
        sadj[s2] = sadj[s2] or {} ; sadj[s2][s1] = true
      end
    end
  end
  return { area = area, seed = seed, set = set, at = at, cells = cells,
           size = size, placed = placed, displaced = displaced,
           sec = sec, sec_z = sec_z, sadj = sadj }
end

-- The sections of level z to draw: those nearest your own, counting stairs between
-- sections. Your own level shows your section alone; from the ant hole's entrance, the
-- level below shows both wings (one flight each), and from the east wing, the level below
-- that shows the east wing's lower floor, not the west's (three flights round). nil means
-- draw everything ('mapk sections all'). Also returns how many sections of z it leaves out.
local function shown_sections(L, z)
  if all_sections then return nil, 0 end
  local mine = L.sec[here]
  local dist = { [mine] = 0 }            -- flights of stairs from your section
  local q, h = { mine }, 1
  while h <= #q do
    local s = q[h] ; h = h + 1
    for t in pairs(L.sadj[s] or {}) do
      if not dist[t] then dist[t] = dist[s] + 1 ; q[#q + 1] = t end
    end
  end
  local best
  for s, d in pairs(dist) do
    if L.sec_z[s] == z and (not best or d < best) then best = d end
  end
  local show, hidden = {}, 0
  for s, zz in pairs(L.sec_z) do
    if zz == z then
      if dist[s] == best then show[s] = true else hidden = hidden + 1 end
    end
  end
  return show, hidden
end

-- The layout is seeded from the map's LOWEST room number, not from wherever
-- you happen to be standing. Seeding at the player would make every
-- coordinate -- and so every level number -- relative to them, shifting the
-- whole map underfoot each time they move and making "level 2" mean
-- something different one room later. The lowest number is arbitrary but
-- stable, and it is the same seed 'mapk maps' names the map by.
local function current_layout()
  if not here or not rooms[here] then return nil end
  if layout and layout.set[here] then return layout end
  local set = component_of(here)
  local seed = here
  for num in pairs(set) do if num < seed then seed = num end end
  layout = build_layout(seed)
  -- The stable seed is a preference, not a requirement. If the player did
  -- not get placed, seeding at them does place them (they become the
  -- origin), and a map you are on beats a map with tidier level numbers.
  if not layout.at[here] then layout = build_layout(here) end
  return layout
end

-- ---------- drawing ----------
-- What a room is drawn as - the 2D grid's tile and the 3D view's colour alike. ctx holds
-- what is read once per drawing: the farmer's rules, the favourites, the route's rooms.
function HL.room_char(L, num, p, ctx)
  local r = rooms[num]
  local up, down, door = false, false, false
  -- Asked of every room in the window on every draw, and the answer does not depend on
  -- the order the exits come in: so the exits are read as they lie, not sorted, and no
  -- list of neighbours is built just to be looked through (1.23.0 - this was a third of
  -- a draw). The second loop is neighbours() without the list: the same links, by the
  -- same rules - a listed exit resolved by link(), a walked way the listing does not
  -- contradict, a door added by hand.
  for dir in pairs(r.exits or {}) do
    if dir == "u" then up = true elseif dir == "d" then down = true
    elseif not DELTA[dir] then door = true end
    if not door then
      local to = link(r, dir)
      if to and rooms[to] and not L.set[to] then door = true end   -- leads off this map
    end
  end
  if not door then
    for dir, to in pairs(r.walked or {}) do
      if not (r.exits and r.exits[dir]) and not (r.shift and r.shift[dir]) and not unlisted(r, dir)
         and rooms[to] and not L.set[to] then door = true ; break end
    end
  end
  if not door then
    for _, to in pairs(r.custom or {}) do
      if rooms[to] and not L.set[to] then door = true ; break end
    end
  end
  local ch = "#"
  if up and down then ch = "%" elseif up then ch = "^" elseif down then ch = "v" end
  if door then ch = ">" end
  if p.off then ch = "!" end        -- the layout could not honour its links
  if r.note then ch = "n" end
  if find_hits[num] then ch = "f" end
  if place_of(num) or ctx.is_fav[num] then ch = "b" end
  local rule = ctx.rules[num]
  if rule == "avoid" then ch = "A" elseif rule == "pass" then ch = "P"
  elseif rule == "rest" then ch = "R" end
  -- the overlays, most telling on top: a route under the sight marks, the sight
  -- marks under nothing - a room the server shows monsters in is drawn so even when
  -- it is the route's end, because that is the fact the route was chosen for
  if ctx.route_cells[num] then ch = ctx.route_cells[num] end
  if los then
    if los.players[num] then ch = "p" elseif los.mobs[num] then ch = "m" end
  end
  return ch
end

-- The 3D view's scene (1.19.0, Joakim 27 Oct 2026: "lets do option 3"): every level of
-- the map you stand on at once, as the host's scene3d widget draws it - rooms at their
-- layout position (x east, y north, z the level), the links between them, an unexplored
-- exit as a small '?' stub and a door to another map as a small '>' you can click. Each
-- level shows the same section(s) the 2D map would show of it ('mapk sections'). Sent
-- only while the 3D view is on; the 2D grid is drawn regardless, because the companion
-- (the phone) always shows the 2D map. Re-sent only when it changed.
function HL.scene_publish(L, me, ctx)
  if not HL.view3d then              -- (only ever on where the host can draw it)
    if HL.scene_last ~= "" then HL.scene_last = "" ; scrye.setState(P .. "scene3d", "") end
    return
  end
  local shown_z = {}
  local function on_show(num)
    local p = L.at[num]
    if shown_z[p.z] == nil then shown_z[p.z] = shown_sections(L, p.z) or false end
    local show = shown_z[p.z]
    return not show or show[L.sec[num]] == true
  end
  local nums = {}
  for num in pairs(L.at) do if on_show(num) then nums[#nums + 1] = num end end
  table.sort(nums)
  local nodes, links, index, seen = {}, {}, {}, {}
  for _, num in ipairs(nums) do
    local p = L.at[num]
    index[num] = #nodes                          -- 0-based, as the scene counts
    nodes[#nodes + 1] = { tostring(num), p.x, p.y, p.z, num == here and "@" or HL.room_char(L, num, p, ctx) }
  end
  local function stub(num, dv, f, id, ch, size)
    local p = L.at[num]
    nodes[#nodes + 1] = { id, p.x + dv[1] * f, p.y + dv[2] * f, p.z + dv[3] * f, ch, size }
    links[#links + 1] = { index[num], #nodes - 1, "-" }
  end
  for _, num in ipairs(nums) do
    local r, p = rooms[num], L.at[num]
    for _, e in ipairs(neighbours(r)) do
      local j = index[e.to]
      if j then
        local a, b = math.min(index[num], j), math.max(index[num], j)
        local key = a .. ":" .. b
        if a ~= b and not seen[key] then
          seen[key] = true
          links[#links + 1] = { a, b, L.at[e.to].z ~= p.z and "|" or "-" }
        end
      elseif rooms[e.to] and not L.set[e.to] and DELTA[e.dir] then
        stub(num, DELTA[e.dir], 0.6, tostring(e.to), ">", 0.6)   -- a door to another map
      end
    end
    for _, dir in ipairs(frontier_dirs(r)) do
      if DELTA[dir] then stub(num, DELTA[dir], 0.5, "", "?", 0.4) end
    end
  end
  local json = scrye.json.encode({ nodes = nodes, links = links, focus = index[here] or -1,
                                   level = view_z or me.z, view = HL.view_token, zscale = 2.5,
                                   yaw = HL.has_rooms and 35 or nil })   -- the slabs read as 3D at a corner; Center comes back to it
  if json ~= HL.scene_last then
    HL.scene_last = json
    scrye.setState(P .. "scene3d", json)
  end
end

draw = function()
  if not drawing then return end
  local L = current_layout()
  if not L then
    scrye.setState(P .. "grid", "")
    if HL.scene_last ~= "" then HL.scene_last = "" ; scrye.setState(P .. "scene3d", "") end
    scrye.setState(P .. "status", here and "no layout yet" or "not anywhere yet")
    -- The Maps and Favs tabs are lists, not layouts: they must not go stale just
    -- because there is nothing to draw a grid FROM - a wipe lands exactly here, and
    -- lists still showing the erased maps would be a lie.
    if refresh_maplist then refresh_maplist() end
    return
  end
  local me = L.at[here]
  local z = view_z or me.z
  L.marks = {}          -- '>' markers drawn this time: cell -> the off-map room they point at
  do  -- the window: on you, or where a drag or a zoom moved it (HL.view_centre)
    local cx, cy = HL.view_centre(L, me)
    draw_x0 = cx - HALF_C
    draw_y0 = cy + HALF_R
  end
  draw_z  = z

  local grid = {}
  for row = 1, TROWS do
    local line = {}
    for col = 1, TCOLS do
      line[col] = (row % 2 == 1 and col % 2 == 1) and "." or " "
    end
    grid[row] = line
  end
  local function cell_of(x, y) return 2 * (x - draw_x0) + 1, 2 * (draw_y0 - y) + 1 end
  local function put(x, y, ch, weak)
    local col, row = cell_of(x, y)
    if col < 1 or col > TCOLS or row < 1 or row > TROWS then return end
    if weak and grid[row][col] ~= "." then return end   -- a frontier never covers a room
    grid[row][col] = ch
  end
  local function put_edge(x, y, dv)
    local col, row = cell_of(x, y)
    col = col + dv[1] ; row = row - dv[2]
    if col < 1 or col > TCOLS or row < 1 or row > TROWS then return end
    local ch
    if dv[2] == 0 then ch = "-"
    elseif dv[1] == 0 then ch = "|"
    elseif dv[1] * dv[2] > 0 then ch = "/"
    else ch = "\\" end
    local cur = grid[row][col]
    if (cur == "/" and ch == "\\") or (cur == "\\" and ch == "/") then ch = "x" end
    if cur ~= "x" then grid[row][col] = ch end
  end

  local rules = farmer_rules()
  local is_fav = {}
  for _, f in ipairs(favs) do is_fav[f] = true end
  -- the route to light: your own walk while it runs, else a route you asked to see,
  -- else the farmer's - room -> 'o' on the way, 's' the next step, 't' the end
  local route_cells = {}
  do
    local rt = (walk and not walk.probe) and walk or route_show or farmer_route()
    if rt and rt.steps then
      local n = #rt.steps
      local first = rt.idx or 1
      -- the step just landed is where you stand: the route starts at the one after it
      while rt.steps[first] and rt.steps[first].to == here do first = first + 1 end
      for i = first, n do
        local st = rt.steps[i]
        if st.to then route_cells[st.to] = (i == n) and "t" or (i == first) and "s" or "o" end
      end
    end
  end
  local ctx = { rules = rules, is_fav = is_fav, route_cells = route_cells }
  local show, hidden = shown_sections(L, z)
  L.shown = {}          -- the rooms this drawing shows, for hover and click
  for num, p in pairs(L.at) do
    if p.z == z and (not show or show[L.sec[num]]) then
      L.shown[num] = true
    end
    -- Only what can reach the window is drawn (1.23.0). A room puts its own cell, the
    -- link cells beside it and a '?' or '>' one room over - so a room more than one room
    -- outside the window touches nothing in it. This loop used to work out the character
    -- and every exit of EVERY room on the level, then throw away what fell outside: on a
    -- level of a thousand rooms, a thousand rooms' worth for the forty on screen.
    local wc, wr = cell_of(p.x, p.y)
    if p.z == z and (not show or show[L.sec[num]])
       and wc >= -1 and wc <= TCOLS + 2 and wr >= -1 and wr <= TROWS + 2 then
      local r = rooms[num]
      put(p.x, p.y, HL.room_char(L, num, p, ctx), false)

      for _, dir in ipairs(sorted_dirs(r.exits)) do
        local dv = DELTA[dir]
        if dv and dv[3] == 0 then
          local dest = link(r, dir)
          local dp = dest and L.at[dest]
          -- Draw a connector only where the drawing is telling the truth: the
          -- neighbour really is in the cell that direction points at. A link to
          -- a displaced room would otherwise be a line to the wrong place.
          if dp and dp.z == z and dp.x == p.x + dv[1] and dp.y == p.y + dv[2] then
            put_edge(p.x, p.y, dv)
          elseif not dest or not rooms[dest] then
            -- Unexplored, by the same rule as 'mapk frontier': nothing known behind it,
            -- whether the destination was withheld or named-but-never-visited.
            put_edge(p.x, p.y, dv)
            put(p.x + dv[1], p.y + dv[2], "?", true)
          elseif not L.set[dest] then
            -- A known room that is NOT on this map: the way to another map, drawn in the
            -- direction it lies. The room itself is already tinted '>' for it, but the
            -- room you are standing in is drawn '@' on top - so the elevator lobby showed
            -- nothing at all for the door north into the car (Joakim, 15 Sep 2026). The
            -- marker sits in the neighbour cell like a '?', and like a '?' never covers a
            -- room of this map that happens to be drawn there.
            put_edge(p.x, p.y, dv)
            put(p.x + dv[1], p.y + dv[2], ">", true)
            L.marks[cell_key(p.x + dv[1], p.y + dv[2], z)] = dest   -- so hovering it names the room
          end
        end
      end
    end
  end
  if me.z == z then put(me.x, me.y, "@", false) end

  local lines = {}
  for row = 1, TROWS do lines[row] = table.concat(grid[row]) end
  scrye.setState(P .. "grid", table.concat(lines, "\n"))
  HL.scene_publish(L, me, ctx)

  local maps = all_maps()
  local label = L.area
  for _, m in ipairs(maps) do if m.seed == L.seed or m.set[here] then label = m.label break end end
  local bits = { label, L.placed .. " room(s)" }
  if L.displaced > 0 then bits[#bits + 1] = L.displaced .. " displaced (!)" end
  if view_z then bits[#bits + 1] = "level " .. z .. (z == me.z and "" or " (not yours)") end
  if HL.zoom ~= HL.ZOOM_DEFAULT then
    bits[#bits + 1] = HL.zoom and string.format("zoom %d/%d", HL.zoom, #HL.ZOOMS) or "zoomed to fit"
  end
  if HL.pan.dx ~= 0 or HL.pan.dy ~= 0 then bits[#bits + 1] = "moved off you (Center)" end
  if hidden > 0 then
    bits[#bits + 1] = hidden .. " other section(s) of this level hidden ('mapk sections all')"
  end
  do
    local rt = (walk and not walk.probe) and walk or route_show
    if rt then
      local left = 0
      for i = rt.idx or 1, #rt.steps do if rt.steps[i].to ~= here then left = left + 1 end end
      bits[#bits + 1] = string.format("%s: %d step(s) to %s", walk and "walking" or "route",
        left, name_of(rt.steps[#rt.steps].to))
    elseif farmer_route() then
      bits[#bits + 1] = "farmer's route"
    end
  end
  scrye.setState(P .. "status", table.concat(bits, "  -  "))
  scrye.setState(P .. "where", string.format("%d  %s", here, name_of(here))
    .. (rooms[here] and rooms[here].note and ("  -  note: " .. rooms[here].note) or ""))
  if detail_num then show_detail(detail_num) end
  NT.fill(NT.target())
  if refresh_maplist then refresh_maplist() end
end

-- ---------- walking ----------
-- The contract, in one place, because a plugin that can move your character
-- has to be answerable about when it will:
--   * it walks only a route you asked for, by name or by clicking a room;
--   * one step at a time, the next sent only when Room.Info confirms the
--     last one landed in the room the route expected;
--   * anything unexpected -- a different room, no room at all within
--     WALK_WAIT, a move you typed yourself, the idle guard, a disconnect --
--     stops it, and it never resumes on its own;
--   * except a fight (1.17.0): a walk you asked for keeps walking when something
--     attacks you, and when the fight - wimpy, a shove - puts you in a room off the
--     route it plans again from there, at most HL.REPLANS times a walk. An explore
--     still stops the moment a fight starts;
--   * 'mapk stop' stops it, always.
local walk_timer = nil

walk_stop = function(why)
  if not walk then return end
  walk = nil
  if walk_timer then scrye.cancel(walk_timer) ; walk_timer = nil end
  if why then
    note(why)
    -- Stopped-with-a-reason is the abnormal end; a finished walk emits map.walk.arrived
    -- from walk_step instead. A listener that requested the walk gets exactly one of the
    -- two, never both.
    scrye.emit("map.walk.stopped", scrye.json.encode({ reason = why }))
  end
  -- A walk that stopped for a REASON takes the explore down with it. The walk contract is
  -- "anything unexpected stops it, and it never resumes on its own"; an explore that
  -- restarted the walking after the walker had just refused to would make that a lie.
  if why and exploring then
    explore_end(why, "explore stopped with it - 'mapk explore area' (or all) starts it again")
  end
  draw()
end

local function walk_arm_watchdog()
  if walk_timer then scrye.cancel(walk_timer) end
  walk_timer = scrye.after(WALK_WAIT, function()
    walk_timer = nil
    if not walk then return end
    if walk.probe then probe_blocked("nothing arrived in " .. WALK_WAIT .. "s") ; return end
    local mid_fight = fighting
    if HL.guess_shut("nothing arrived in " .. WALK_WAIT .. "s") then return end
    walk_stop(string.format(
      "step %d ('%s') never landed - nothing arrived in %ds. Walk stopped where you stand.",
      walk.idx, walk.steps[walk.idx] and walk.steps[walk.idx].dir or "?", WALK_WAIT))
    if mid_fight then
      note("  you are in a fight - whatever is attacking you may be blocking the way")
    else
      note("  a closed door, something blocking the way, or a room the server did not announce")
    end
  end)
end

-- How many steps go out ahead of the one landing. Fast walk (1.18.0, Joakim: "safe for
-- already explored areas"): a route only ever runs over links the map knows, so instead of
-- one server round trip per room it keeps HL.fast_n steps on the wire, each arrival still
-- checked, in order, against the room its step should reach. A sweep goes one step at a
-- time, routes included - its probes are questions, and the next step depends on the answer.
function HL.burst()
  if not HL.fast or exploring then return 1 end
  return HL.fast_n
end

-- Steps idx..ahead are on the wire: sent, not landed yet.
function HL.in_flight() return walk and math.max(0, (walk.ahead or 0) - walk.idx + 1) or 0 end

-- Send step i of the walk.
local function walk_send(i)
  local st = walk.steps[i]
  walk.ahead = i
  if st.custom then
    -- a hand-added link: its command as written, ';' separating several. Each part is
    -- counted so on_command knows it was ours and not you moving.
    walk.custom_parts = walk.custom_parts or {}
    local parts = {}
    for part in (st.dir .. ";"):gmatch("([^;]*);") do
      part = part:gsub("^%s+", ""):gsub("%s+$", "")
      if part ~= "" then
        parts[#parts + 1] = part
        walk.custom_parts[part:lower()] = (walk.custom_parts[part:lower()] or 0) + 1
      end
    end
    for _, part in ipairs(parts) do scrye.send(part) end
    return
  end
  -- so on_command knows this one was ours, and which room the route sends it from
  walk.own = walk.own or {}
  walk.own[#walk.own + 1] = { dir = st.dir, from = i == 1 and walk.start or walk.steps[i - 1].to }
  scrye.send(st.dir)
end

local function walk_step()
  if not walk then return end
  local st = walk.steps[walk.idx]
  if not st then
    local probe = walk.probe
    local n = #walk.steps
    walk_stop(nil)
    -- A probe is one step through one unexplored exit, taken by the sweep for itself;
    -- announcing and emitting an arrival for every one of those would narrate the whole
    -- sweep to every listener. Requested walks still say and emit where they got to.
    if not probe then
      note(string.format("arrived - %d step(s), %d %s", n, here, name_of(here)))
      scrye.emit("map.walk.arrived", scrye.json.encode({ num = here }))
    end
    if exploring then explore_continue() end
    return
  end
  walk_arm_watchdog()
  -- Top up to the burst. A hand-added door goes out only with nothing ahead of it on the
  -- wire, and nothing follows it until it has landed: its commands may pass through rooms
  -- on the way ("n;climb rope"), and only the room it names says it is done.
  local burst = HL.burst()
  while (walk.ahead or 0) < #walk.steps and HL.in_flight() < burst do
    local nxt = walk.steps[(walk.ahead or 0) + 1]
    local last = walk.steps[walk.ahead or 0]
    if HL.in_flight() > 0 and (nxt.custom or (last and (last.custom or last.guess))) then break end
    walk_send((walk.ahead or 0) + 1)
  end
end

local function walk_begin(steps, what)
  if #steps == 0 then note("you are already there"); return end
  if #steps > WALK_CAP then
    note(string.format("that route is %d steps; the cap is %d. Walk part of the way first.",
                       #steps, WALK_CAP))
    return
  end
  walk = { steps = steps, idx = 1, ahead = 0, start = here, target = steps[#steps].to }
  route_show = nil
  local dirs = {}
  for _, st in ipairs(steps) do dirs[#dirs + 1] = st.dir end
  note(string.format("walking to %s - %d step(s): %s", what, #steps, table.concat(dirs, " ")))
  scrye.emit("map.walk.started", scrye.json.encode({ target = walk.target, steps = #steps }))
  note("  'mapk stop' stops it; so does moving yourself, or anything unexpected - a fight does not"
       .. (HL.burst() > 1 and string.format(" (fast walk: %d steps at a time)", HL.burst()) or ""))
  walk_step()
  draw()          -- the route lights up from the first step
end

-- The fight's re-plan: from wherever the retreat (and any step still in flight) left us,
-- the shortest known route on to the walk's target. At most HL.REPLANS of them a walk - a
-- fight that keeps throwing us about is one to stop and look at.
function HL.replan()
  if here == walk.target then
    walk.idx = #walk.steps + 1           -- the retreat happened to land us there
    walk_step()
    return
  end
  walk.replans = (walk.replans or 0) + 1
  if walk.replans > HL.REPLANS then
    walk_stop(string.format("the fight knocked us off the route %d times - walk stopped in %d %s",
                            HL.REPLANS, here or 0, name_of(here)))
    return
  end
  local steps = here and rooms[here] and bfs(here, function(at) return at == walk.target end)
  if not steps then
    walk_stop(string.format("the fight put us in %s %s, and no known route goes on from there to %d - walk stopped",
                            tostring(here or "?"), name_of(here), walk.target))
    return
  end
  walk.steps, walk.idx, walk.ahead, walk.start, walk.own = steps, 1, 0, here, nil
  note(string.format("knocked off the route in the fight - now in %d %s; %d step(s) on to %d %s",
                     here, name_of(here), #steps, walk.target, name_of(walk.target)))
  walk_step()
  draw()
end

-- Wait for whatever is still on the wire to land, then run `after` - unless the walk was
-- stopped (or replaced) meanwhile. Arrivals in between only move 'here'.
function HL.settle(after)
  local extra = math.max(0, HL.in_flight() - 1)    -- a burst has more to land
  walk.settling = true
  if walk_timer then scrye.cancel(walk_timer) ; walk_timer = nil end
  local w = walk
  scrye.after(HL.SETTLE + extra, function()
    if walk ~= w then return end         -- stopped meanwhile
    walk.settling = nil
    after()
  end)
end

-- A step that went wrong with later steps of the burst already sent: they land from
-- wherever we really are, so stop only once they have, and say where that left us.
function HL.stop_after_burst(why, hint)
  if HL.in_flight() <= 1 then
    walk_stop(why .. " Walk stopped.")
    if hint then note(hint) end
    return
  end
  local more = HL.in_flight() - 1
  HL.settle(function()
    walk_stop(string.format("%s Walk stopped - the %d step(s) already sent after it landed too: you are in %s %s.",
                            why, more, tostring(here or "?"), name_of(here)))
    if hint then note(hint) end
  end)
end

-- A step along a guessed way back went elsewhere, or nowhere. The map knows better now (the
-- arrival taught it, or the exit is marked blocked), so plan again: every guess is spent once.
function HL.guess_wrong(st, why)
  local from = walk.idx == 1 and walk.start or (walk.steps[walk.idx - 1] or {}).to
  note(string.format("'%s' from %s does not lead back to %d - %s", st.dir, tostring(from or "?"), st.to, why))
  if exploring then
    walk = nil
    if walk_timer then scrye.cancel(walk_timer) ; walk_timer = nil end
    last_probe = here ~= from and from and { from = from, dir = st.dir } or nil   -- it looked behind a door after all
    scrye.emit("map.walk.stopped", scrye.json.encode({ reason = "planning again" }))
    explore_continue()
    return
  end
  if here == walk.target then walk.idx = #walk.steps + 1 ; walk_step() return end
  local steps = here and rooms[here] and bfs(here, function(at) return at == walk.target end)
  if not steps then
    walk_stop(string.format("no other known way from here to %d %s - walk stopped", walk.target, name_of(walk.target)))
    return
  end
  walk.steps, walk.idx, walk.ahead, walk.start, walk.own = steps, 1, 0, here, nil
  note(string.format("  another way: %d step(s) on to %d %s", #steps, walk.target, name_of(walk.target)))
  walk_step()
  draw()
end

-- The step in hand was a guess and was refused, or nothing came of it. True when it was dealt with.
function HL.guess_shut(why)
  local st = walk and not walk.settling and not fighting and walk.steps[walk.idx]
  local r = here and rooms[here]
  if not (st and st.guess and r) then return false end
  r.blocked = r.blocked or {} ; r.blocked[st.dir] = true
  forget_adjacency()
  HL.guess_wrong(st, why .. "; left alone for this session")
  return true
end

-- Called from the feed once the arrival has been recorded, so 'here' is the
-- room we are actually in and the store already knows about it.
walk_arrived = function()
  if not walk then return end
  local st = walk.steps[walk.idx]
  if not st then return end
  -- Settling after a fight knocked us about: the timer below plans from wherever we end up.
  if walk.settling then return end
  -- Knocked off the route by a fight: wimpy ran with us ("Your legs run away..."), or a
  -- room the route did not expect arrived while something was hitting us. The walk was
  -- asked for and a fight does not end it - but the steps we sent may still be on their
  -- way, and planning at once would chase them round the map. Wait for the dust to land,
  -- then plan again from wherever that is.
  if walk.fled or (here ~= st.to and fighting and not st.any and not st.custom) then
    walk.fled = nil
    HL.settle(HL.replan)
    return
  end
  if st.custom and here ~= st.to then
    -- A hand-added door of several commands can pass through rooms on its way ("n;climb
    -- rope"): wait for the room it names, and let the watchdog say if it never comes.
    walk_arm_watchdog()
    return
  end
  if st.guess and here ~= st.to then
    HL.guess_wrong(st, "it goes to " .. here .. " " .. name_of(here))
    return
  end
  if not st.any and here ~= st.to then
    -- The step went somewhere else. No other walker can see this happen.
    HL.stop_after_burst(string.format(
      "step %d ('%s') should have reached %d %s, but we are in %d %s.",
      walk.idx, st.dir, st.to, name_of(st.to), here, name_of(here)),
      "  the route is out of date, or something moved you. 'mapk path' will re-plan from here.")
    return
  end
  walk.idx = walk.idx + 1
  walk_step()
end

-- ---------- commands ----------
local function status()
  note("phase 1 - rooms keyed by number, links number to number, sending nothing")
  note(string.format("  %d room(s) known, %d new this session, %d room frame(s)",
                     known, stats.new, msgs))
  if here and rooms[here] then
    local r = rooms[here]
    note(string.format("  here: %d  %s  [%s]", here, name_of(here), area_of(r)))
    note("  exits: " .. describe_exits(r, here))
  elseif msgs == 0 then
    note("  nothing has arrived. '.mip fields' lists the MIP frames that have.")
  end
  -- Rooms arriving and none of them mapped looks like a dead feed from here (8 Dec 2026: a
  -- PAUSED chaos-sea run kept its hold, and status said nothing about it).
  if held_by then
    note("  mapping is HELD by " .. held_by .. " - rooms arrive but are not mapped, and there is no 'here'")
    note("    whoever took the hold releases it (the chaos sea: 'cs off'); reloading this plugin drops it too")
  elseif in_sea then
    note("  in the Sea of Chaos - not mapping in here: every layer room is the same number")
  end
  if walk then
    note(string.format("  WALKING step %d of %d, to %d %s  ('mapk stop')",
                       walk.idx, #walk.steps, walk.target, name_of(walk.target)))
  end
  note(string.format("  links walked %d, disagreements %d, out-of-step %d",
                     stats.walked, stats.contradictions, stats.desyncs))
  note(HL.fast and string.format("  fast walk on - %d steps on the way at once ('mapk fast off')", HL.fast_n)
       or "  fast walk off - one step at a time ('mapk fast on')")
  local shifts = 0
  for _, r in pairs(rooms) do shifts = shifts + count(r.shift) end
  if shifts > 0 then
    note("  " .. shifts .. " exit(s) marked shifting - 'mapk shift' lists them")
  end
  note("  commentary is " .. (talking and "ON" or "off") .. "  ('mapk on' / 'mapk off')")
end

local function areas()
  local names, n = {}, {}
  for _, r in pairs(rooms) do
    local a = area_of(r)
    if not n[a] then names[#names + 1] = a; n[a] = 0 end
    n[a] = n[a] + 1
  end
  if #names == 0 then note("no rooms known yet"); return end
  table.sort(names)
  note(known .. " room(s) across " .. #names .. " area(s):")
  for _, a in ipairs(names) do note(string.format("  %-28s %d", a, n[a])) end
end

local function rooms_list(filter)
  local nums = {}
  for num, r in pairs(rooms) do
    if not filter or area_of(r):lower():find(filter, 1, true) then nums[#nums + 1] = num end
  end
  if #nums == 0 then
    note(filter and ("no rooms known in an area matching '" .. filter .. "'") or "no rooms known yet")
    return
  end
  table.sort(nums)
  note(#nums .. " room(s)" .. (filter and (" in areas matching '" .. filter .. "'") or "") .. ":")
  for i, num in ipairs(nums) do
    if i > LIST_CAP then note("  ... and " .. (#nums - LIST_CAP) .. " more"); break end
    local r = rooms[num]
    note(string.format("  %-6d %-34s [%s]  %d exit(s)  x%d",
      num, name_of(num), area_of(r), count(r.exits), r.visits))
  end
end

local function room_detail(num)
  local r = rooms[num]
  if not r then note("room " .. num .. " is not in the store"); return end
  note(string.format("%d  %s  [%s]  seen %d time(s)", num, name_of(num), area_of(r), r.visits))
  local ns = neighbours(r)
  if #ns == 0 then note("  no known way out") end
  for _, e in ipairs(ns) do
    local _, how = link(r, e.dir)
    if e.custom then how = "added by hand - 'mapk unlink " .. num .. " " .. e.dir .. "' removes it" end
    note(string.format("  %-5s -> %-6d %-30s (%s)", e.dir, e.to, name_of(e.to), how or "walked"))
  end
  local fr = frontier_dirs(r)
  if #fr > 0 then
    local parts = {}
    for _, dir in ipairs(fr) do
      local dest = link(r, dir)
      parts[#parts + 1] = dest and (dir .. ">" .. dest .. "?") or dir
    end
    note("  unexplored: " .. table.concat(parts, " ")
      .. "  (bare = destination withheld, >n? = told but never seen)")
  end
  local sh = sorted_dirs(r.shift)
  if #sh > 0 then
    note("  shifting: " .. table.concat(sh, " ")
      .. "  (ends somewhere different each ride - drawn ~, never routed through)")
  end
  local ed = sorted_dirs(r.edge)
  if #ed > 0 then
    local parts = {}
    for _, d in ipairs(ed) do parts[#parts + 1] = d .. " -> " .. tostring(r.edge[d]) end
    note("  edge: " .. table.concat(parts, "  ") .. "  (leads out of this area - a fenced sweep skips it)")
  end
end

local function frontier()
  local out = {}
  for num, r in pairs(rooms) do
    local fr = frontier_dirs(r)
    if #fr > 0 then out[#out + 1] = { num = num, dirs = fr } end
  end
  if #out == 0 then
    note("no unexplored exits in " .. known .. " known room(s) - every listed way out leads to a mapped room")
    note("  which is not the same as every room being found: hidden exits are omitted entirely")
    return
  end
  table.sort(out, function(a, b) return a.num < b.num end)
  local total = 0
  for _, e in ipairs(out) do total = total + #e.dirs end
  note(total .. " unexplored exit(s) in " .. #out .. " room(s):")
  for i, e in ipairs(out) do
    if i > LIST_CAP then note("  ... and " .. (#out - LIST_CAP) .. " more rooms"); break end
    note(string.format("  %-6d %-34s %s", e.num, name_of(e.num), table.concat(e.dirs, " ")))
  end
end

-- Returns the route, or nil having said why. Shared by 'path' (print it) and
-- 'go' (walk it) so the two can never disagree about what the route is.
-- ---------- the gap (1.16.0) ----------
-- "No known route" used to be the whole answer. But a dry search knows two things it
-- threw away: every room you CAN reach from here, and - searched backwards - every room
-- the map knows a way INTO the target from. The break is between those two sets, and the
-- best clue is a room on your side that the far side is known to lead into: you came that
-- way once, so the way back very likely exists and has simply never been walked (or is a
-- door the room does not list). Those rooms, and the unexplored exits nearest each side,
-- are printed, lit on the map ('f') and listed on the Find tab, so a click walks you to
-- where the fixing starts. `targets` is a set of room numbers (one room, or a whole map).
function HL.gap(from, targets, label)
  local function m(x) return (tostring(x):gsub("@", "@@")) end
  local function room_ref(num)
    return string.format("@{accent,click=mapk go %d}%d %s@{}", num, num, m(name_of(num)))
  end
  -- forward: what you can reach, and how far
  local dr, q, h = { [from] = 0 }, { from }, 1
  while h <= #q and #q < BFS_CAP do
    local at = q[h] ; h = h + 1
    for _, e in ipairs(neighbours(rooms[at])) do
      if rooms[e.to] and not dr[e.to] then dr[e.to] = dr[at] + 1 ; q[#q + 1] = e.to end
    end
  end
  -- backward: what is known to lead to the target, and how far from it
  local into = {}
  for num, r in pairs(rooms) do
    for _, e in ipairs(neighbours(r)) do
      if rooms[e.to] then into[e.to] = into[e.to] or {} ; table.insert(into[e.to], { from = num, dir = e.dir }) end
    end
  end
  local dt = {}
  q, h = {}, 1
  for t in pairs(targets) do if rooms[t] then dt[t] = 0 ; q[#q + 1] = t end end
  while h <= #q and #q < BFS_CAP do
    local at = q[h] ; h = h + 1
    for _, e in ipairs(into[at] or {}) do
      if not dt[e.from] then dt[e.from] = dt[at] + 1 ; q[#q + 1] = e.from end
    end
  end
  local nr, nt = 0, 0
  for _ in pairs(dr) do nr = nr + 1 end
  for num in pairs(dt) do if not targets[num] then nt = nt + 1 end end

  -- the likeliest breaks: a room you can reach that the far side leads INTO
  local breaks = {}
  for b in pairs(dt) do
    for _, e in ipairs(neighbours(rooms[b])) do
      local a = e.to
      if dr[a] then             -- (never also in dt: that would be a route)
        breaks[#breaks + 1] = { a = a, b = b, dir = e.dir, cost = dr[a] + dt[b] }
      end
    end
  end
  table.sort(breaks, function(x, y)
    if x.cost ~= y.cost then return x.cost < y.cost end
    if x.a ~= y.a then return x.a < y.a end
    return x.b < y.b
  end)
  local function why(bk)
    local ra, back = rooms[bk.a], OPPOSITE[bk.dir]
    local tail = string.format("%s's %s leads into it", room_ref(bk.b), m(bk.dir))
    if not back then
      return tail .. string.format(", but the way back is not known - find it from here (try 'out'), or go by hand and 'mapk link'")
    end
    if not (ra.exits and ra.exits[back]) and not (ra.walked and ra.walked[back]) then
      return tail .. string.format(", but it lists no %s - a door it does not show? go by hand to %d, then 'mapk link'", back, bk.b)
    end
    if ra.shift and ra.shift[back] then return tail .. string.format(", but its %s is marked shifting - never routed through", back) end
    if ra.blocked and ra.blocked[back] then return tail .. string.format(", but its %s was found shut this session", back) end
    local dest = link(ra, back)
    if dest and rooms[dest] and dest ~= bk.b then
      return tail .. string.format(", but its %s is known to lead to %d, not %d - one way only?", back, dest, bk.b)
    end
    return tail .. string.format(", and its %s has never been walked - walk %s from %d once", back, back, bk.a)
  end
  local function frontier_near(dist)
    local list = {}
    for num, d in pairs(dist) do
      local fr = frontier_dirs(rooms[num])
      if #fr > 0 then list[#list + 1] = { num = num, d = d, fr = fr } end
    end
    table.sort(list, function(x, y) if x.d ~= y.d then return x.d < y.d end return x.num < y.num end)
    return list
  end

  note(string.format("no known route to %s - the gap, as far as the map can tell:", m(label)))
  note(string.format("  you can reach %d room(s) from here; %s", nr,
    nt > 0 and (nt .. " other known room(s) lead to it") or "no other known room leads to it"))
  local lit, shown, nshown = {}, {}, 0
  for _, bk in ipairs(breaks) do
    if nshown >= 3 then break end
    if not shown[bk.a] then
      shown[bk.a] = true ; nshown = nshown + 1 ; lit[bk.a] = true
      note("  likeliest break: " .. room_ref(bk.a) .. " - " .. why(bk))
    end
  end
  local mine, theirs = frontier_near(dr), frontier_near(dt)
  local function line(list, what)
    if #list == 0 then return end
    local bits = {}
    for i = 1, math.min(3, #list) do
      local f = list[i]
      lit[f.num] = true
      bits[#bits + 1] = room_ref(f.num) .. " (" .. table.concat(f.fr, ",") .. ")"
    end
    note("  unexplored " .. what .. ", nearest first: " .. table.concat(bits, ", "))
  end
  line(mine, "on your side")
  line(theirs, "on its side")
  if nt == 0 and #breaks == 0 then
    note("  nothing the map knows leads INTO it - you have only arrived there by a way it could not")
    note("  read (a teleport, a portal, a typed command). Walk in once from a neighbour, or 'mapk link'")
  end
  if next(lit) then
    HL.gap_for = label
    find_hits = lit
    if refresh_findlist then refresh_findlist() end
    draw()
    note("  lit on the map and listed on the Find tab - click one to walk there. Unexplored ground")
    note("  (or an unlearned door) lies between; a door no room lists: go through by hand, 'mapk link'")
  else
    note("  unexplored ground (or an unlearned door) lies between, and nothing on either side is left")
    note("  to try - a door no room lists? go through it by hand, then 'mapk link'")
  end
end

local function route_to(target)
  if not here then note("we are not anywhere yet - walk one room first"); return nil end
  if not rooms[target] then note("room " .. target .. " is not in the store"); return nil end
  if target == here then note("you are standing in it"); return nil end
  local steps, why = bfs(here, function(at) return at == target end)
  if not steps then
    if why then note("no known route from " .. here .. " to " .. target .. " - " .. why)
    else HL.gap(here, { [target] = true }, target .. " " .. name_of(target)) end
    return nil
  end
  return steps
end

local function path_to(target)
  local steps = route_to(target)
  if not steps then return end
  note(string.format("%d -> %d  (%s)", here, target, name_of(target)))
  show_path(steps)
  route_show = { steps = steps, idx = 1 }     -- lit on the map until you move
  draw()
end

-- The route to the nearest room with an exit nobody has walked. Returns nil
-- and says why when there is nothing to go to, or when we are already on one.
local function route_to_frontier()
  if not here then note("we are not anywhere yet - walk one room first"); return nil end
  if #frontier_dirs(rooms[here] or { exits = {} }) > 0 then
    note("unexplored exits right here: " .. table.concat(frontier_dirs(rooms[here]), " "))
    return nil
  end
  local steps = bfs(here, function(_, r) return #frontier_dirs(r) > 0 end)
  if not steps then
    note("nothing unexplored is reachable from here through known links")
    note("  which is not 'everything is found': hidden exits are omitted from the feed entirely")
    return nil
  end
  return steps
end

-- ---------- auto-explore ----------
-- 'mapk explore all': keep going until nothing unexplored is reachable. One move per
-- confirmed arrival, exactly like a requested walk, because it IS the walker doing it:
-- a route to the nearest frontier room is an ordinary walk, and stepping THROUGH the
-- unexplored exit is a one-step walk with the verification relaxed (st.any) -- the room
-- behind the door is the answer, whatever it turns out to be. Everything that stops a walk
-- stops the explore: a fight starting, a move you typed, the watchdog, 'mapk stop'.
-- HP as a percent from the best feed available - Char.Vitals (GMCP) or MIP - or nil
-- when neither has spoken. nil is not "fine": the floor simply cannot be checked, and
-- the sweep says so once at the start rather than pretending.
local function get_hp()
  local cur, max = tonumber(scrye.getState("char.vitals.hp")), tonumber(scrye.getState("char.vitals.maxhp"))
  if not cur or not max then
    cur, max = tonumber(scrye.getState("character.health.current")), tonumber(scrye.getState("character.health.max"))
  end
  if not cur or not max or max <= 0 then return nil end
  return math.floor(cur * 100 / max)
end

local function under_hp_floor()
  if explore_hp <= 0 then return nil end
  local hp = get_hp()
  if hp and hp < explore_hp then return string.format("HP %d%% is under the explore floor of %d%%", hp, explore_hp) end
  return nil
end

-- The fence (Plan-Map-Farmer-Round2 E2). 'mapk explore area' sweeps only the area you
-- start in. A frontier exit's destination is by definition not in the store, so its area
-- cannot be checked BEFORE probing: the rule is probe, and if the room behind the door
-- belongs to another area, step straight back (compass exits reverse) and mark the exit
-- on the source room edge[dir] = <area seen>, persisted - the boundary room is still
-- mapped, a free gift to the world map, but that exit is never frontier for this area
-- again. A non-compass door (in, enter) has no known way back: the exit is marked and the
-- sweep routes itself back into the fence through known links. 'mapk explore all' is the
-- unfenced form, and 'Unknown' - every stretch of connective realm on the MUD - gets a
-- warning, not a refusal: sometimes a corridor is exactly what you want filled in.
-- OPPOSITE comes from mapk itself (hoisted beside DELTA in 1.7.6)
local function in_fence(r) return explore_area == nil or area_of(r) == explore_area end

-- The exits the SWEEP may probe from a room: the mapper's frontier, minus - inside a fence
-- - the exits already known to lead out of it. Rooms outside the fence offer nothing.
local function sweep_dirs(r)
  if not r or not in_fence(r) then return {} end
  local out = {}
  for _, dir in ipairs(frontier_dirs(r)) do
    if not (explore_area and r.edge and r.edge[dir]) then out[#out + 1] = dir end
  end
  return out
end

-- How many rooms still offer the sweep an exit (fence applied). Counted once per map
-- change - forget_adjacency() drops it with the other caches - not on every draw.
local function sweep_frontier_count()
  if sweep_cache then return sweep_cache end
  local n = 0
  for _, r in pairs(rooms) do if #sweep_dirs(r) > 0 then n = n + 1 end end
  sweep_cache = n
  return n
end

local function route_to_sweep()
  return bfs(here, function(_, r) return #sweep_dirs(r) > 0 end)
end

-- One line for the panel: what the sweep is doing, or what the last one came to.
local function explore_line()
  if exploring then
    return string.format("EXPLORING %s  -  %d unexplored  -  +%d room(s)",
                         explore_area or "everywhere", sweep_frontier_count(), known - explore_base)
  end
  return explore_last
end

-- Every way a sweep ends comes through here, so the chat and the panel tell the same
-- story: what it learned, what it found shut, where the fence turned out to be, and why
-- it stopped. `reason` is the stop's cause; `hint` an optional second line for the chat.
explore_end = function(reason, hint)
  if not exploring then return end
  exploring = false
  last_probe = nil
  local learned = known - explore_base
  explore_last = string.format("%s%s  -  +%d room(s), %d blocked, %d edge(s)",
                               reason == "finished" and "explore finished" or "explore stopped",
                               reason == "finished" and "" or (" (" .. reason .. ")"),
                               learned, explore_blocked, explore_edges)
  note(string.format("%s - %d room(s) learned this sweep, %d exit(s) blocked, %d edge(s) found, %d known",
                     reason == "finished" and "explore finished" or ("explore stopped: " .. reason),
                     learned, explore_blocked, explore_edges, known))
  if hint then note("  " .. hint) end
  draw()
end

explore_continue = function()
  if not exploring or walk then return end
  if fighting then
    explore_end("combat", "'mapk explore area' (or all) starts it again when you are done")
    return
  end
  do
    local low = under_hp_floor()
    if low then
      explore_end(low, "'mapk explore hp <pct>' sets the floor; it never resumes on its own")
      return
    end
  end
  local r = here and rooms[here]
  -- The fence check, on the arrival a probe just made: the room behind that door belongs
  -- to another area. Mark the exit, count the edge, and go back the way we came.
  if explore_area and last_probe and r and not in_fence(r) then
    local p = last_probe ; last_probe = nil
    local src = rooms[p.from]
    if src then
      src.edge = src.edge or {}
      src.edge[p.dir] = area_of(r)
      dirty = true
      explore_edges = explore_edges + 1
      forget_adjacency()
    end
    local back = OPPOSITE[p.dir]
    if back then
      note(string.format("%s from %d leads into '%s' - the fence is here; stepping back %s",
                         p.dir, p.from, area_of(r), back))
      walk = { steps = { { dir = back, to = p.from, any = true } }, idx = 1,
               target = p.from, probe = true }
      walk_arm_watchdog()
      walk.sent = back
      scrye.send(back)
      return
    end
    note(string.format("%s from %d leads into '%s' - the fence is here, and there is no compass way back; routing",
                       p.dir, p.from, area_of(r)))
  end
  last_probe = nil
  if explore_budget > 0 and known - explore_base >= explore_budget then
    explore_end(string.format("budget of %d new room(s) reached", explore_budget))
    return
  end
  local fr = sweep_dirs(r)
  if #fr > 0 then
    local d = fr[1]
    local dest = link(r, d)                 -- a number the server told us, or nil (withheld)
    walk = { steps = { { dir = d, to = dest, any = true } }, idx = 1,
             target = dest or 0, probe = true }
    last_probe = { from = here, dir = d }
    walk_arm_watchdog()
    walk.sent = d
    scrye.send(d)
    return
  end
  local steps = route_to_sweep()
  if not steps then
    explore_end("finished", explore_area and nil
      or "which is not 'everything is found': hidden exits are omitted from the feed entirely")
    return
  end
  local d = steps[#steps].to
  walk_begin(steps, string.format("%d %s (unexplored: %s)", d, name_of(d),
             table.concat(sweep_dirs(rooms[d]), " ")))
end

-- A probe that did not land: no Room.Info followed the step, so we are exactly where we
-- were, and the exit is a door that does not open for us - closed, locked, guarded. It
-- is marked blocked for the session (never saved: a door can open tomorrow), dropped
-- from the frontier so the sweep never walks back to it, and the sweep goes on. Only a
-- PROBE gets this: a requested walk through a blocked exit is a walk that failed, and
-- it stops exactly as before.
probe_blocked = function(why)
  local w = walk
  if not w or not w.probe then return end
  walk = nil
  if walk_timer then scrye.cancel(walk_timer) ; walk_timer = nil end
  local st = w.steps[1]
  local r = here and rooms[here]
  if r and st then
    r.blocked = r.blocked or {}
    r.blocked[st.dir] = true
    if exploring then explore_blocked = explore_blocked + 1 end
    note(string.format("%s from %d is blocked (%s) - skipped for this session, 'mapk blocked' lists them",
                       st.dir, here, why))
    forget_adjacency()
  end
  last_probe = nil
  draw()
  if exploring then explore_continue() end
end

local function blocked_list()
  local out = {}
  for num, r in pairs(rooms) do
    for _, dir in ipairs(sorted_dirs(r.blocked)) do out[#out + 1] = { num = num, dir = dir } end
  end
  if #out == 0 then note("no exits are marked blocked this session") ; return end
  table.sort(out, function(a, b) if a.num ~= b.num then return a.num < b.num end return a.dir < b.dir end)
  note(#out .. " blocked exit(s) this session - a probe went through and nothing arrived:")
  for _, e in ipairs(out) do note(string.format("  %-6d %-34s %s", e.num, name_of(e.num), e.dir)) end
  note("  'mapk blocked clear' forgets them; a restart does too")
end

local function explore_start(fenced, budget)
  if exploring then note("already exploring - 'mapk stop' stops it") ; return end
  if not here then note("we are not anywhere yet - walk one room first") ; return end
  if fighting then note("something is fighting you - not starting an explore into that") ; return end
  if explore_hp > 0 and get_hp() == nil then
    note("no HP feed has spoken yet - the explore floor (" .. explore_hp .. "%) cannot be checked until it does")
  end
  -- which area is this? The answer first, where the room has not been asked about yet
  if fenced and HL.rate_ask() then
    HL.R.after = function() explore_start(fenced, budget) end
    return
  end
  explore_area = fenced and area_of(rooms[here]) or nil
  if explore_area == "Unknown" then
    note("this is no area: town, or a realm between areas ('mapk area <name>' if you want to call it one)")
  end
  explore_budget = budget or 0
  if fenced and not budget and (not HL.R.seen or explore_area == "Unknown") then
    explore_budget = HL.AREA_CAP
    note(HL.R.seen and "town and the realms go on and on, up to the doors of the areas."
      or "the MUD does not say where an area ends: mark its ways out with 'mapk border <dir>'.")
    note("  Stopping after " .. HL.AREA_CAP .. " new rooms - 'mapk explore area <n>' for another number")
  end
  explore_edges, explore_blocked = 0, 0
  sweep_cache = nil
  exploring = true
  explore_base = known
  note(string.format("exploring %s until nothing unexplored is reachable%s - 'mapk stop' stops it, so does",
                     explore_area and ("'" .. explore_area .. "'") or "everywhere",
                     explore_budget > 0 and (" or " .. explore_budget .. " new room(s) are learned") or ""))
  note("  moving yourself, a fight starting, or anything else a walk would stop for")
  draw()
  explore_continue()
end

-- draw() is the mapper's; the explorer adds its line after it. `draw` is a forward-declared
-- local every caller reaches through, so rebinding it here - before the load-time draw()
-- at the end of the file - reaches them all.
do
  local base_draw = draw
  draw = function()
    HL.draw_owed = false     -- whoever draws, the arrival is on screen (1.22.1)
    base_draw()
    if drawing then scrye.setState(P .. "explore", explore_line()) end
    if drawing then scrye.setState(P .. "areabox", here and rooms[here] and area_of(rooms[here]) or "") end
  end
end

local function explore()
  local steps = route_to_frontier()
  if not steps then return end
  local dest = steps[#steps].to
  note(string.format("nearest unexplored: %d  %s  [%s] - %s",
       dest, name_of(dest), area_of(rooms[dest]), table.concat(frontier_dirs(rooms[dest]), " ")))
  show_path(steps)
end

-- Erasing everything is one keystroke away from erasing one room ('mapk
-- forget'), and the store is the only thing here that took real walking to
-- build. So it asks -- and the confirmation has to be typed in full rather
-- than being a bare 'y', which is the sort of thing a fingers-on-autopilot
-- reflex produces by accident.
local wipe_armed = false
local function wipe(confirmed)
  if known == 0 then note("the store is already empty"); return end
  if not confirmed then
    wipe_armed = true
    note(string.format("this will erase all %d room(s) and everything walked about them.", known))
    note("  'mapk wipe yes' to go ahead. Anything else cancels it.")
    return
  end
  if not wipe_armed then
    note("nothing to confirm - 'mapk wipe' first, so this cannot happen by mistyping")
    return
  end
  local n = known
  walk_stop(nil)    -- nothing left to walk to
  rooms, known, here = {}, 0, nil
  moves = {}
  mapnames = {}
  favs = {}                       -- favourites of maps that no longer exist would dangle
  HL.favnames = {} ; HL.favname_aim = nil
  stats = { told = 0, walked = 0, contradictions = 0, desyncs = 0, new = 0 }
  wipe_armed = false
  dirty = false
  WORLD.delete(STORE_KEY)         -- delete, not save-empty: nothing left behind
  -- a new revision over no file: every other character's mapper drops the wiped rooms
  -- (keeping only what it found since and has not saved yet) instead of writing them back
  local rev = HL.next_rev()
  WORLD.set(HL.REV_KEY, rev)
  HL.sync.rev, HL.sync.nums, HL.sync.meta = rev, {}, ""
  scrye.store.delete(STORE_KEY)   -- and the pre-shared backup goes too: a wipe means gone
  forget_adjacency()
  draw()
  note("erased " .. n .. " room(s). Walk into a room and it starts again from there.")
end

local function name_map(text)
  local L = current_layout()
  if not L then note("we are not anywhere yet - walk one room first"); return end
  local seed, set = L.seed, L.set
  local auto
  for _, m in ipairs(all_maps()) do if m.set[here] then auto = m.auto ; seed = m.seed ; set = m.set break end end
  seed = HL.name_key(set) or seed
  if text == "" then
    note("this map is called '" .. (mapnames[seed] or auto or L.area) .. "'"
         .. (mapnames[seed] and (" (it would be '" .. tostring(auto) .. "')") or ""))
    note("  'mapk name <something>' renames it, 'mapk name -' puts it back")
    return
  end
  if text == "-" then
    if not mapnames[seed] then note("that map has no name of its own"); return end
    for num in pairs(mapnames) do if set[num] then mapnames[num] = nil end end
    dirty = true ; forget_adjacency() ; draw()
    note("name cleared - it is '" .. tostring(auto) .. "' again")
    return
  end
  mapnames[seed] = text
  dirty = true ; forget_adjacency() ; draw()
  note("this map is now '" .. text .. "'")
end

-- Maps sorted for READING: alphabetically by label, case-insensitive. The old
-- biggest-first order answered "what have I explored most", which nobody was asking;
-- finding an area by its name in a list of forty is the actual job.
local function sorted_maps()
  local maps = all_maps()
  table.sort(maps, function(a, b)
    local la, lb = tostring(a.label):lower(), tostring(b.label):lower()
    if la ~= lb then return la < lb end
    return a.seed < b.seed
  end)
  return maps
end

-- Does this map match the search text? By its own label, or by a BORDERING map's label -
-- the second half is what makes "chaos" list every area hanging off Chaos realm: an
-- area's realm is its neighbour, and the borders already carry the names you gave them.
local function map_matches(m, borders, f)
  if f == "" then return true end
  if tostring(m.label):lower():find(f, 1, true) then return true end
  for _, lbl in ipairs(borders) do
    if tostring(lbl):lower():find(f, 1, true) then return true end
  end
  return false
end

local function maps_list(filter)
  filter = tostring(filter or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
  local maps = sorted_maps()
  if #maps == 0 then note("no rooms known yet"); return end
  local shown, total = 0, #maps
  local head_said = false
  for _, m in ipairs(maps) do
    local b = borders_of(m.set, m)
    if map_matches(m, b, filter) then
      shown = shown + 1
      if not head_said then
        head_said = true
        note((filter == "" and (total .. " map(s) over " .. known .. " room(s):")
                            or ("maps matching '" .. filter .. "' by name or border:")))
      end
      if shown > LIST_CAP then note("  ... and more") ; break end
      local mine = here and m.set[here] and " <- you are here" or ""
      local touch = #b > 0 and ("  borders " .. table.concat(b, ", ", 1, math.min(#b, 3))) or ""
      note(string.format("  %-30s %3d room(s)%s%s", m.label, m.size, touch, mine))
    end
  end
  if filter ~= "" then
    if shown == 0 then note("nothing matches '" .. filter .. "' by name or border") end
    return
  end
  note("an area in two unconnected pieces gets a map each - 'Unknown' is usually several,")
  note("because it labels every stretch of connective realm on the MUD, not one place")
end

-- ---------- shifting exits ----------
-- An elevator, a portal, a random door: an exit that genuinely ends somewhere
-- different each time it is taken. The ROOMS are never the problem -- each floor
-- is its own number and maps fine -- the LINK is the lie, so the mark lives on
-- the exit: marked shifting, it is never learned, never routed through, never
-- counted unexplored, and its told destination is neutered. You ride it
-- yourself; the map picks you up again on arrival, wherever that turns out to be.
local function shift_list()
  local out = {}
  for num, r in pairs(rooms) do
    for _, dir in ipairs(sorted_dirs(r.shift)) do out[#out + 1] = { num = num, dir = dir } end
  end
  if #out == 0 then
    note("no exits are marked shifting")
    note("  'mapk shift <dir>' marks one here, 'mapk shift <room> <dir>' anywhere;")
    note("  the map also marks one itself after walking it to two different places")
    return
  end
  table.sort(out, function(a, b)
    if a.num ~= b.num then return a.num < b.num end
    return a.dir < b.dir
  end)
  note(#out .. " shifting exit(s) - ridden, never routed:")
  for _, e in ipairs(out) do
    note(string.format("  %-6d %-34s %s", e.num, name_of(e.num), e.dir))
  end
end

local function shift_cmd(rest)
  local words = {}
  for w in tostring(rest or ""):lower():gmatch("%S+") do words[#words + 1] = w end
  if #words == 0 then shift_list() return end
  local num = tonumber(words[1])
  local i = num and 2 or 1
  num = num or here
  local dir, off = words[i], words[i + 1]
  if not num then note("we are not anywhere yet - 'mapk shift <room> <dir>' names one"); return end
  if not dir or (off and off ~= "off") or words[i + 2] then
    note("mapk shift [room] <dir> [off] - or bare 'mapk shift' to list them")
    return
  end
  dir = MOVE[dir] or dir            -- "south" means s; a special word stays itself
  local r = rooms[num]
  if not r then note("room " .. num .. " is not in the store"); return end
  if off then
    if not (r.shift and r.shift[dir]) then
      note(dir .. " from " .. num .. " is not marked shifting")
      return
    end
    r.shift[dir] = nil
    if next(r.shift) == nil then r.shift = nil end
    -- the evidence goes too, or one changed walk would re-mark it instantly
    if r.vary then r.vary[dir] = nil; if next(r.vary) == nil then r.vary = nil end end
    dirty = true ; forget_adjacency() ; draw()
    note(dir .. " from " .. num .. " unmarked - the next walk through it is believed again")
    return
  end
  if r.shift and r.shift[dir] then
    note(dir .. " from " .. num .. " is already marked shifting")
    return
  end
  if not ((r.exits and r.exits[dir] ~= nil) or (r.walked and r.walked[dir])) then
    note("nothing known lists a '" .. dir .. "' exit from " .. num .. " - marking it anyway")
  end
  r.shift = r.shift or {}
  r.shift[dir] = true
  if r.walked then r.walked[dir] = nil end                        -- the lie already learned
  if r.exits and r.exits[dir] ~= nil then r.exits[dir] = 0 end    -- and the one told
  if r.vary then r.vary[dir] = nil; if next(r.vary) == nil then r.vary = nil end end
  dirty = true ; forget_adjacency() ; draw()
  note(dir .. " from " .. num .. " marked SHIFTING - drawn " .. dir
       .. ">~, never learned, never routed through")
end

local function forget(num)
  if not rooms[num] then note("room " .. num .. " is not in the store"); return end
  HL.keep_name(num)
  rooms[num] = nil
  known = known - 1
  if here == num then here = nil end
  dirty = true
  forget_adjacency()
  draw()
  note("forgot room " .. num .. ". Links from other rooms still point at it until they are re-walked.")
end

-- Forgetting a whole MAP (one connected piece, the thing the Maps tab lists) or a whole
-- AREA (every piece whose rooms carry that area name) - because the elevator floors of
-- Megacity are one map each, and dropping them a room at a time is thirty clicks for what
-- is one decision. Asks first, the way 'wipe' does: the same command with 'yes' on the
-- end confirms, only while armed, and only for the SAME target - moving to another map
-- between arming and confirming, or naming a different area, is not a confirmation.
-- What goes: the rooms (favourites that resolved to them lapse on the next refresh, as
-- after any forget). What stays: links INTO them from rooms outside, exactly as after
-- 'mapk forget <n>' - those show as unexplored until re-walked, which is the truth - and
-- any name you gave the map, keyed by its seed room: map that floor again and it comes
-- back wearing its name, which is what a name is for.
local forget_armed = nil     -- { key = seed (a number) | area name lowercased (a string) }
local function forget_many(kind, key, confirmed)
  local set, label = {}, nil
  if kind == "map" then
    local seed = key
    if not seed then
      if not here or not rooms[here] then note("we are not anywhere yet - 'mapk forget map <seed>' names one"); return end
      seed = here
      for num in pairs(component_of(here)) do if num < seed then seed = num end end
    end
    if not rooms[seed] then note("room " .. seed .. " is not in the store"); return end
    set = component_of(seed)
    for num in pairs(set) do if num < seed then seed = num end end   -- the map's true seed
    key = seed
    label = label_of()[seed] or area_of(rooms[seed])
  else
    key = tostring(key or ""):lower()
    if key == "" then note("mapk forget area <name> - 'mapk areas' lists them"); return end
    for num, r in pairs(rooms) do if area_of(r):lower() == key then set[num] = true end end
    label = key
  end
  local n = count(set)
  if n == 0 then note("no rooms carry the area '" .. label .. "' - 'mapk areas' lists them"); return end
  local again = "mapk forget " .. kind .. " " .. (kind == "map" and key or label) .. " yes"
  if not confirmed then
    forget_armed = { key = key }
    note(string.format("this will drop all %d room(s) of '%s' and everything walked about them.", n, label))
    note("  '" .. again .. "' to go ahead. Anything else cancels it.")
    return
  end
  -- One comparison covers the kind too: a map's key is a number and an area's a string,
  -- and Lua never calls 300 and "300" equal - so an armed area cannot confirm a map.
  if not forget_armed or forget_armed.key ~= key then
    note("nothing to confirm for that - arm it first without 'yes', so this cannot happen by mistyping")
    return
  end
  forget_armed = nil
  for num in pairs(set) do
    rooms[num] = nil
    known = known - 1
    if here == num then here = nil end
  end
  if walk then walk_stop("walk stopped - its route ran through rooms just forgotten") end
  dirty = true ; forget_adjacency() ; draw()
  note(string.format("forgot %d room(s) of '%s'.%s Links into them from elsewhere show as unexplored until re-walked.",
       n, label, here and "" or " Walk into a room and the map picks you up again."))
end

-- ---------- export and import (1.12.0, host API 1.21) ----------
-- A map took hours of walking and could not leave the machine it was walked on, nor be
-- looked at anywhere but the HUD. 'mapk export' writes it to Scrye's exports folder
-- (%APPDATA%/Scrye/exports) as two files: the rooms as JSON another player can
-- 'mapk import', and a picture of the map you are on as SVG, which any browser opens.
--
-- IMPORT ADDS, IT NEVER OVERWRITES
--   Someone else's map is somebody else's walking, possibly older than yours, possibly from
--   before the server moved a door. So a room you already have is kept exactly as you
--   have it - its name, area and the exits the server told YOU - and gains only links you
--   have not learned yet, in directions its own listing names. A room you have never seen
--   comes in whole. Map names and places come in only where you have none of your own. The
--   file is data from outside, so everything is checked: numbers are numbers, directions
--   are short words, text is clipped, and an entry that fails is counted and skipped.
local EXPORT_FORMAT = "scrye-map-3k"
local EXPORT_VER    = 1
local NO_EXPORTS    = "this Scrye cannot write files for plugins - it needs plugin API 1.21 (update Scrye)"

local function slug(s)
  local out = tostring(s or ""):lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
  if out == "" then out = "map" end
  return out:sub(1, 40)
end

local function stamp() return os.date("%Y%m%d-%H%M") end

-- the rooms of one area (lowercased) or of everything, as the export file carries them
local function export_data(filter)
  local list, keep = {}, {}
  for num, r in pairs(rooms) do
    if not filter or area_of(r):lower() == filter then
      keep[num] = true
      list[#list + 1] = { num = num, name = r.name, area = r.area, exits = r.exits,
                          walked = (r.walked and next(r.walked) ~= nil) and r.walked or nil,
                          shift = r.shift, edge = r.edge, custom = r.custom }
    end
  end
  table.sort(list, function(a, b) return a.num < b.num end)
  local names, pls = {}, {}
  for seed, nm in pairs(mapnames) do if keep[seed] then names[#names + 1] = { seed = seed, name = nm } end end
  table.sort(names, function(a, b) return a.seed < b.seed end)
  for _, pl in ipairs(places) do if keep[pl.num] then pls[#pls + 1] = { name = pl.name, num = pl.num } end end
  return { format = EXPORT_FORMAT, ver = EXPORT_VER, from = "3k-map", scope = filter or "all",
           made = os.date("!%Y-%m-%dT%H:%M:%SZ"), rooms = list, names = names, places = pls }, #list
end

local function xml(s)
  return (tostring(s or ""):gsub("[&<>\"']", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;",
                                                 ['"'] = "&quot;", ["'"] = "&#39;" }))
end

-- The map you are on, at the level you are looking at, as an SVG picture: rooms as squares
-- where the layout put them, compass links as lines, you in the accent colour, places
-- labelled, stairs and doors marked. Hover a room in a browser for its number and name.
local function map_svg()
  local L = current_layout()
  if not L or not L.at[here] then return nil end
  local lvl = view_z or L.at[here].z
  local minx, maxx, miny, maxy
  local on = {}
  for num, p in pairs(L.at) do
    if p.z == lvl then
      on[num] = p
      minx = math.min(minx or p.x, p.x) ; maxx = math.max(maxx or p.x, p.x)
      miny = math.min(miny or p.y, p.y) ; maxy = math.max(maxy or p.y, p.y)
    end
  end
  if not minx then return nil end
  local S, M, TOP = 28, 36, 44
  local W = (maxx - minx) * S + 2 * M
  local H = (maxy - miny) * S + 2 * M + TOP + 18
  W = math.max(W, 360)
  local function cx(x) return M + (x - minx) * S end
  local function cy(y) return TOP + M + (maxy - y) * S end    -- north is up

  local out = {}
  local function add(s) out[#out + 1] = s end
  add(string.format('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" font-family="Segoe UI, sans-serif">', W, H, W, H))
  add('<style>.room{fill:#8a93a3}.here{fill:#e0a040}.place{fill:#6fb3e0}.off{stroke:#e0c040;stroke-width:1.5;stroke-dasharray:2 2}'
      .. '.link{stroke:#4c5361;stroke-width:2}.door{fill:none;stroke:#b07ad0;stroke-width:1.5}.stair{fill:#c0c6d0}'
      .. '.label{fill:#cfd5de;font-size:10px}.title{fill:#e6e9ee;font-size:14px;font-weight:600}.sub{fill:#8a93a3;font-size:11px}</style>')
  add(string.format('<rect width="%d" height="%d" fill="#1b1e24"/>', W, H))
  local label = label_of()[L.seed] or L.area
  local named = mapnames[HL.name_key(L.set)]
  add(string.format('<text class="title" x="%d" y="22">%s</text>', M, xml(named and (named .. " - " .. label) or label)))
  add(string.format('<text class="sub" x="%d" y="38">level %d - %d room(s) on this level, %d on the map - exported %s by Scrye 3k-map</text>',
      M, lvl, count(on), L.size, os.date("%Y-%m-%d")))

  -- links first, so rooms sit on top of them; each pair once
  local a, drawn = adjacency(), {}
  for num, p in pairs(on) do
    for _, e in ipairs(a.fwd[num] or {}) do
      local q = on[e.to]
      local dv = DELTA[e.dir]
      local key = math.min(num, e.to) .. "-" .. math.max(num, e.to)
      if q and dv and dv[3] == 0 and e.to ~= num and not drawn[key] then
        drawn[key] = true
        add(string.format('<line class="link" x1="%d" y1="%d" x2="%d" y2="%d"/>', cx(p.x), cy(p.y), cx(q.x), cy(q.y)))
      end
    end
  end
  for num, p in pairs(on) do
    local r = rooms[num]
    local x, y = cx(p.x), cy(p.y)
    local cls = num == here and "here" or (place_of(num) and "place" or "room")
    add(string.format('<rect class="%s%s" x="%d" y="%d" width="14" height="14" rx="2"><title>%d %s%s</title></rect>',
        cls, p.off and " off" or "", x - 7, y - 7, num, xml(name_of(num)),
        p.off and " (drawn out of place: its links want a cell another room has)" or ""))
    local ex = r and r.exits or {}
    if ex.u or (r and r.walked and r.walked.u) then add(string.format('<path class="stair" d="M%d %d l4 -5 l4 5 z"/>', x + 8, y - 3)) end
    if ex.d or (r and r.walked and r.walked.d) then add(string.format('<path class="stair" d="M%d %d l4 5 l4 -5 z"/>', x + 8, y + 3)) end
    if ex["in"] or ex.out or ex.enter then add(string.format('<circle class="door" cx="%d" cy="%d" r="3"/>', x - 11, y)) end
    local pl = place_of(num)
    if pl then add(string.format('<text class="label" x="%d" y="%d">%s</text>', x + 10, y + 12, xml(pl.name))) end
  end
  add(string.format('<text class="sub" x="%d" y="%d">orange: where you stood - blue: your places - triangles: up/down - circle: a door to another map - dashed: drawn out of place</text>',
      M, H - 10))
  add("</svg>")
  return table.concat(out, "\n") .. "\n"
end

local function export_map(arg)
  if not scrye.exports then note(NO_EXPORTS) ; return end
  arg = tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local want_data = arg:lower() ~= "svg" and arg:lower() ~= "picture"
  local filter = (want_data and arg ~= "" and arg:lower() ~= "all") and arg:lower() or nil
  local wrote = 0
  if want_data then
    local data, n = export_data(filter)
    if n == 0 then
      note(filter and ("no rooms carry the area '" .. arg .. "' - 'mapk areas' lists them") or "nothing to export - the map is empty")
      return
    end
    local name = string.format("3k-map-%s-%s.json", filter and slug(filter) or "all", stamp())
    local path, err = scrye.exports.write(name, scrye.json.encode(data))
    if not path then note("could not write " .. name .. ": " .. tostring(err)) ; return end
    note(string.format("%d room(s) exported: %s", n, path))
    note("  give the file to another player: they put it in their exports folder and type 'mapk import " .. name .. "'")
    wrote = wrote + 1
  end
  if filter then return end          -- an area export is data; the picture is of the map you are on
  local svg = map_svg()
  if not svg then
    if not want_data then note("no picture: we are not anywhere yet - walk into a room first") end
    return
  end
  local L = current_layout()
  local name = string.format("3k-map-%s-%s.svg", slug(mapnames[HL.name_key(L.set)] or label_of()[L.seed] or L.area), stamp())
  local path, err = scrye.exports.write(name, svg)
  if not path then note("could not write " .. name .. ": " .. tostring(err)) ; return end
  note("picture of this map: " .. path .. " (open it in a browser; hover a room for its name)")
end

-- untrusted text from a file: a string, no control characters, clipped
local function clip(s, n)
  if type(s) ~= "string" then return "" end
  return (s:gsub("%c", " ")):sub(1, n or 120)
end

local function whole(n)
  n = tonumber(n)
  return n and n >= 0 and n == math.floor(n) and n < 2^31 and n or nil
end

-- direction -> room number, keeping only what looks like one
local function clean_links(t)
  local out = {}
  if type(t) ~= "table" then return out end
  for d, to in pairs(t) do
    local n = whole(to)
    if type(d) == "string" and #d <= 12 and d:match("^%a+$") and n then out[d:lower()] = n end
  end
  return out
end

local function clean_marks(t)
  if type(t) ~= "table" then return nil end
  local out
  for d, v in pairs(t) do
    if type(d) == "string" and #d <= 12 and d:match("^%a+$") and v then out = out or {} ; out[d:lower()] = true end
  end
  return out
end


function HL.clean_cmd(c)
  c = tostring(c or ""):gsub("^%s+", ""):gsub("%s+$", "")
  c = c:gsub('^"(.*)"$', "%1"):gsub("^'(.*)'$", "%1")
  if c == "" then return nil, "no command given" end
  if #c > HL.MAX then return nil, "that command is longer than " .. HL.MAX .. " characters" end
  if c:find("[%c]") then return nil, "a command cannot hold control characters" end
  local first = c:sub(1, 1)
  if first == "/" or first == "." then return nil, "a link's command goes to the MUD - not '/' or '.' client commands" end
  if c:lower():match("^mapk") then return nil, "a link cannot run mapk itself" end
  return c
end

local function import_map(name)
  if not scrye.exports then note(NO_EXPORTS) ; return end
  name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
  -- Hand-added links carry COMMANDS the walker will send, so a shared map's are only taken
  -- when asked for by name ('mapk import <file> links') - after reading the list below.
  local take_links = false
  do
    local base = name:match("^(.-)%s+links$")
    if base and base ~= "" then name, take_links = base, true end
  end
  if name == "" then
    local maps = {}
    for _, f in ipairs(scrye.exports.list()) do if f:lower():match("%.json$") then maps[#maps + 1] = f end end
    if #maps == 0 then
      note("no .json files in the exports folder - put a map someone exported there, then 'mapk import <file>'")
    else
      note("map files in the exports folder (newest first) - 'mapk import <file>' adds one to yours:")
      for i = 1, math.min(#maps, LIST_CAP) do note("  " .. maps[i]) end
    end
    return
  end
  local text, err = scrye.exports.read(name)
  if not text then note("could not read " .. name .. ": " .. tostring(err)) ; return end
  local ok, data = pcall(scrye.json.decode, text)
  if not ok or type(data) ~= "table" or data.format ~= EXPORT_FORMAT or type(data.rooms) ~= "table" then
    note(name .. " is not a map exported by 'mapk export'") ; return
  end
  if (tonumber(data.ver) or 0) > EXPORT_VER then
    note(name .. " was exported by a newer mapper (format " .. tostring(data.ver) .. ") - update the plugin first") ; return
  end
  local added, links, kept, bad = 0, 0, 0, 0
  local hand, hand_taken = {}, 0
  for _, r in ipairs(data.rooms) do
    local num = type(r) == "table" and whole(r.num) or nil
    if not num or num == 0 then bad = bad + 1
    else
      for c, to in pairs(type(r.custom) == "table" and r.custom or {}) do
        local cmd = type(c) == "string" and HL.clean_cmd(c) or nil
        local dest = whole(to)
        if cmd and dest and dest ~= num then hand[#hand + 1] = { from = num, cmd = cmd, to = dest } end
      end
      local mine = rooms[num]
      if not mine then
        rooms[num] = { name = clip(r.name), area = clip(r.area, 80), exits = clean_links(r.exits),
                       walked = clean_links(r.walked), visits = 0,
                       shift = clean_marks(r.shift), edge = clean_marks(r.edge) }
        -- the same rule load() applies: a learned link its listing does not name is dropped
        for d in pairs(rooms[num].walked) do
          if unlisted(rooms[num], d) then rooms[num].walked[d] = nil end
        end
        known = known + 1 ; added = added + 1
      else
        kept = kept + 1
        for d, to in pairs(clean_links(r.walked)) do
          if to ~= 0 and not (mine.walked and mine.walked[d]) and not unlisted(mine, d)
             and not (mine.shift and mine.shift[d]) then
            mine.walked = mine.walked or {} ; mine.walked[d] = to ; links = links + 1
          end
        end
      end
    end
  end
  if take_links then
    for _, e in ipairs(hand) do
      local mine = rooms[e.from]
      if mine and rooms[e.to] and not (mine.custom and mine.custom[e.cmd]) then
        mine.custom = mine.custom or {} ; mine.custom[e.cmd] = e.to ; hand_taken = hand_taken + 1
      end
    end
  end
  local newnames, newplaces = 0, 0
  for _, n in ipairs(type(data.names) == "table" and data.names or {}) do
    local seed = type(n) == "table" and whole(n.seed) or nil
    local nm = type(n) == "table" and clip(n.name, 40) or ""
    if seed and rooms[seed] and nm ~= "" and not mapnames[seed] then mapnames[seed] = nm ; newnames = newnames + 1 end
  end
  for _, pl in ipairs(type(data.places) == "table" and data.places or {}) do
    local num = type(pl) == "table" and whole(pl.num) or nil
    local nm = type(pl) == "table" and clip(pl.name, 40) or ""
    if num and rooms[num] and nm ~= "" and not tonumber(nm) and not place_named(nm) and #places < PLACE_CAP then
      places[#places + 1] = { name = nm, num = num } ; newplaces = newplaces + 1
    end
  end
  dirty = true ; forget_adjacency() ; save() ; draw()
  note(string.format("imported %s: %d new room(s), %d new link(s) in rooms you had (%d kept as you had them)%s%s%s",
       name, added, links, kept,
       newnames > 0 and (", " .. newnames .. " map name(s)") or "",
       newplaces > 0 and (", " .. newplaces .. " place(s)") or "",
       bad > 0 and (" - " .. bad .. " unreadable entr" .. (bad == 1 and "y" or "ies") .. " skipped") or ""))
  if take_links then
    note(string.format("  %d hand-added link(s) taken", hand_taken))
  elseif #hand > 0 then
    note(string.format("  the file also has %d hand-added link(s) - commands the walker would send:", #hand))
    for i = 1, math.min(#hand, 10) do
      local e = hand[i]
      note(string.format("    %d --'%s'--> %d", e.from, e.cmd, e.to))
    end
    if #hand > 10 then note("    ... and " .. (#hand - 10) .. " more") end
    note("  'mapk import " .. name .. " links' takes them too, if you trust them")
  end
end

-- ---------- links added by hand ----------
-- A door the room does not list ("climb rope", "say open;enter") is never learned by
-- walking - only commands the room names as exits are, so a guess like 'look' followed by
-- a teleport cannot write a link nobody walked. These tell the mapper about such a door:
--   mapk link                        the move you just made, with the last thing you typed
--   mapk link <command>              the move you just made, with this command (';' = several)
--   mapk link <from> <to> <command>  any two rooms, by number
--   mapk unlink [<room>] <command>   drop one;   mapk links   list them all
-- A link is one-way. The walker sends the command as written.
function HL.add_link(from, cmd, to)
  local ok, why = HL.clean_cmd(cmd)
  if not ok then note(why) ; return end
  cmd = ok
  if not rooms[from] then note("room " .. tostring(from) .. " is not in the store") ; return end
  if not rooms[to] then note("room " .. tostring(to) .. " is not in the store - walk it once first") ; return end
  if from == to then note("a link from a room to itself goes nowhere") ; return end
  local r = rooms[from]
  for c in pairs(r.custom or {}) do
    if c:lower() == cmd:lower() then r.custom[c] = nil end      -- re-adding replaces
  end
  r.custom = r.custom or {}
  r.custom[cmd] = to
  dirty = true ; forget_adjacency() ; save() ; draw()
  if detail_num then show_detail(detail_num) end
  note(string.format("linked: %d %s  --'%s'-->  %d %s", from, name_of(from), cmd, to, name_of(to)))
  note("  routes can use it now. One way only - add the way back too if there is one.")
end

function HL.link_cmd(rest)
  rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local a, b, cmd = rest:match("^(%d+)%s+(%d+)%s+(.+)$")
  if a then HL.add_link(tonumber(a), cmd, tonumber(b)) ; return end
  local hop = HL.last_hop
  if not hop or not hop.from then
    note("no move to link yet - go through the door by hand first, then 'mapk link'")
    note("  or name both rooms: mapk link <from> <to> <command>")
    return
  end
  if here ~= hop.to then
    note("you have moved on since - 'mapk link <from> <to> <command>' names the rooms") ; return
  end
  if rest == "" then
    local cmds = hop.cmds or {}
    if #cmds == 0 then
      note(string.format("nothing typed took you from %d to %d - 'mapk link <command>' says what did", hop.from, hop.to))
      return
    end
    rest = cmds[#cmds]
    if #cmds > 1 then
      note("using the last command, '" .. rest .. "' - if it took several, 'mapk link "
           .. table.concat(cmds, ";") .. "' links them all")
    end
  end
  HL.add_link(hop.from, rest, hop.to)
end

function HL.unlink_cmd(rest)
  rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local num, cmd = rest:match("^(%d+)%s+(.+)$")
  num = tonumber(num) or here
  cmd = cmd or rest
  local r = num and rooms[num]
  if not r or cmd == "" then note("mapk unlink [<room>] <command> - 'mapk links' lists them") ; return end
  for c in pairs(r.custom or {}) do
    if c:lower() == cmd:lower() then
      r.custom[c] = nil
      if next(r.custom) == nil then r.custom = nil end
      dirty = true ; forget_adjacency() ; save() ; draw()
      if detail_num then show_detail(detail_num) end
      note(string.format("unlinked '%s' from %d %s", c, num, name_of(num)))
      return
    end
  end
  note(string.format("%d %s has no hand-added link '%s'", num, name_of(num), cmd))
end

function HL.links_list()
  local rows = {}
  for num, r in pairs(rooms) do
    for c, to in pairs(r.custom or {}) do rows[#rows + 1] = { from = num, cmd = c, to = to } end
  end
  if #rows == 0 then note("no hand-added links - 'mapk link' after going through a door the map does not know") ; return end
  table.sort(rows, function(x, y) if x.from ~= y.from then return x.from < y.from end return x.cmd < y.cmd end)
  note(#rows .. " hand-added link(s):")
  for i = 1, math.min(#rows, LIST_CAP) do
    local e = rows[i]
    note(string.format("  %-6d %-24s --'%s'--> %d %s", e.from, name_of(e.from):sub(1, 24), e.cmd, e.to, name_of(e.to)))
  end
  if #rows > LIST_CAP then note("  ... and " .. (#rows - LIST_CAP) .. " more") end
end

-- ---------- alias ----------
-- One dispatcher rather than several aliases: a pattern like '^mapk (%w+)$'
-- registered beside '^mapk$' swallows whichever was added first, which is a
-- mistake this project has made before and does not need to make again.
-- 'mapk area [all] [<name>]': what area this room - or the whole map you stand on - is in
function HL.area_cmd(rest)
  if not here or not rooms[here] then note("we are not anywhere yet - walk one room first") return end
  local all, name = false, rest
  if rest:lower():match("^all%s") or rest:lower() == "all" then all, name = true, rest:sub(4):gsub("^%s+", "") end
  if not all and name:lower() == "auto" then
    local was = rooms[here].area
    for num, r in pairs(rooms) do
      if r.area == was and r.hand then r.hand, r.rated = nil, nil ; HL.R.none[num] = nil end
    end
    dirty = true
    if not HL.rate_ask() then note("the MUD's own name is asked for as you walk ('mapk rating' says whether that is on)") end
    return
  end
  if name == "" then
    note("this room is in '" .. area_of(rooms[here]) .. "'")
    note("  mapk area <name>      name it: rooms found walking on from here belong to it too")
    note("  mapk area all <name>  name every room of the map you stand on, up to its borders")
    note("  mapk area auto        back to the MUD's own name for it")
    note("  mapk border <dir>     the area ends at this exit")
    return
  end
  name = name:gsub("[%c]", " "):sub(1, 60)
  for _, r in pairs(rooms) do if r.area:lower() == name:lower() then name = r.area break end end
  local set, n = { [here] = true }, 0
  if all then
    -- the map you stand on, up to its borders: a border cuts both ways, whichever side it is on
    local whole, queue, head = component_of(here), { here }, 1
    local adj = adjacency()
    local function cut(a, b)
      for d in pairs(rooms[a].edge or {}) do if link(rooms[a], d) == b then return true end end
      return false
    end
    local function take(at, to)
      if whole[to] and not set[to] and not cut(at, to) and not cut(to, at) then set[to] = true ; queue[#queue + 1] = to end
    end
    while queue[head] do
      local at = queue[head] ; head = head + 1
      for _, e in ipairs(adj.fwd[at] or {}) do take(at, e.to) end
      for _, e in ipairs(adj.back[at] or {}) do take(at, e.from) end
    end
  end
  if not all then HL.keep_name(here) end
  for num in pairs(set) do
    local r = rooms[num]
    r.hand = true
    if r.area ~= name then r.area = name ; r.arev = (r.arev or 0) + 1 ; n = n + 1 end
  end
  dirty = true ; HL.names_gen = HL.names_gen + 1
  forget_adjacency() ; draw()
  note(string.format("%d room(s) now in '%s'%s", n, name, all and "" or " - and new rooms you walk into from here"))
  -- the Farmer follows the area you stand in
  HL.say_room(here)
end

-- 'mapk rating [on|off]': whether the map asks the MUD for the area's name
function HL.rating_cmd(rest)
  local R = HL.R
  rest = rest:lower()
  if rest == "on" or rest == "off" then
    R.on = rest == "on" ; scrye.store.set("rating", R.on and "1" or "0")
    if R.on then R.dead, R.misses, R.none = false, 0, {} end
  end
  note(R.on and "area names: asked of the MUD, 'rating' once in every room (hidden)" .. (R.dead and " - but it does not answer" or "")
             or "area names: yours to give ('mapk area <name>') - 'mapk rating on' asks the MUD")
  if R.on then HL.rate_ask() end
end

-- 'mapk assume [on|off]': whether an unwalked exit back along a walked one is taken to lead back
function HL.assume_cmd(rest)
  rest = rest:lower()
  if rest == "on" or rest == "off" then
    HL.assume = rest == "on" ; scrye.store.set("assume", HL.assume and "1" or "0")
    forget_adjacency() ; draw()
  end
  note(HL.assume and "ways back: assumed - north in means south out, until it is walked ('?' after its number in the room lines)"
                  or "ways back: only the ones you have walked - an explore tries every one of them")
end

-- 'mapk border <dir> [off]': the area you stand in ends at this exit
function HL.border_cmd(rest)
  local r = here and rooms[here]
  if not r then note("we are not anywhere yet - walk one room first") return end
  local dir, off = rest:lower():match("^(%S+)%s*(%S*)$")
  if not dir or (off ~= "" and off ~= "off") then
    note("mapk border <dir> [off]   this area ends at that exit: 'explore area' does not take it, and a new room behind it is not in the area")
    return
  end
  dir = MOVE[dir] or dir
  if off == "off" then
    if r.edge then r.edge[dir] = nil ; if next(r.edge) == nil then r.edge = nil end end
    note(dir .. " is no longer a border")
  else
    if not (r.exits and r.exits[dir] ~= nil) then note("this room lists no '" .. dir .. "' exit") return end
    r.edge = r.edge or {} ; r.edge[dir] = "(border)"
    note(dir .. " is a border of '" .. area_of(r) .. "' now")
  end
  dirty = true ; forget_adjacency() ; draw()
end

-- A room with no number sends no BAH, only its exits (DDD). If a move is still waiting for its
-- room and the exits are not this room's, we are in one: forget where we were, or the next
-- numbered room would be pinned on that move and the map would learn a door that is not there.
scrye.k3.on_exits = function(exits)
  prune_moves()
  local r = here and rooms[here]
  if not r or not moves[1] or next(exits) == nil then return end
  local same = true
  for d in pairs(exits) do if (r.exits or {})[d] == nil then same = false end end
  for d in pairs(r.exits or {}) do if exits[d] == nil then same = false end end
  if same then return end
  if walk then walk_stop("this room has no number - walk stopped") end
  note("this room has no number, so it is not on the map - the next one that has carries on from there")
  here = nil ; moves = {}
  draw()
end

scrye.addAlias{
  pattern = "^mapk(?:\\s+(.*))?$",
  regex = true,
  run = function(arg)
    local a = (arg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local verb, rest = a:match("^(%S+)%s*(.*)$")
    verb = (verb or ""):lower()

    -- Any command that is not the confirmation disarms a pending wipe, so an
    -- armed one cannot sit around waiting to be triggered by a later 'yes'.
    if not (verb == "wipe" and rest:lower() == "yes") then wipe_armed = false end
    if not (verb == "forget" and rest:lower():match("%s+yes$")) then forget_armed = nil end

    if verb == "" or verb == "status" then status()
    elseif verb == "on"    then talking = true;  scrye.store.set("talking", "1"); note("commentary ON")
    elseif verb == "off"   then talking = false; scrye.store.set("talking", "0"); note("commentary off")
    elseif verb == "areas" then areas()
    elseif verb == "area" then HL.area_cmd(rest)
    elseif verb == "rating" then HL.rating_cmd(rest)
    elseif verb == "assume" then HL.assume_cmd(rest)
    elseif verb == "border" then HL.border_cmd(rest)
    elseif verb == "rooms" then rooms_list(rest ~= "" and rest:lower() or nil)
    elseif verb == "here"  then if here then room_detail(here) else note("we are not anywhere yet") end
    elseif verb == "room"  then
      local n = tonumber(rest)
      if n then room_detail(n) elseif here then room_detail(here) else note("mapk room <number>") end
    elseif verb == "path" then
      local n = resolve_room(rest)
      if n then path_to(n) else note("mapk path <room number | place> - 'mapk rooms' lists them") end
    elseif verb == "place" then
      local name, num = rest:match("^(.-)%s+(%d+)$")
      if not name then name = rest ; num = here end
      place_add(name, tonumber(num))
    elseif verb == "find" then
      find_rooms(rest)
    elseif verb == "unplace" then
      local i, pl = place_named(rest)
      if not pl then note("no place called '" .. rest .. "' - 'mapk places' lists them")
      else
        table.remove(places, i)
        dirty = true ; save() ; draw()
        note("place '" .. pl.name .. "' removed")
      end
    elseif verb == "places" then
      if #places == 0 then note("no places yet - 'mapk place <name>' bookmarks the room you stand in")
      else
        note(#places .. " place(s):")
        for _, pl in ipairs(places) do
          note(string.format("  %-16s %-6d %s%s", pl.name, pl.num, name_of(pl.num),
            rooms[pl.num] and "" or "  (room no longer in the store)"))
        end
      end
    elseif verb == "explore"  then
      if rest:lower():match("^all") or rest:lower():match("^area") then
        local mode, n = rest:lower():match("^(%a+)%s*(%d*)$")
        if not mode then note("mapk explore all [N]  -  mapk explore area [N]")
        else explore_start(mode == "area", tonumber(n)) end
      elseif rest:lower():match("^hp") then
        local n = tonumber(rest:match("^hp%s+(%d+)$"))
        if not n then
          note("mapk explore hp <pct> - the sweep stops under this HP (now "
               .. (explore_hp > 0 and (explore_hp .. "%") or "off") .. "; 0 turns it off)")
        else
          explore_hp = math.min(100, n)
          scrye.store.set("explore_hp", tostring(explore_hp))
          note("explore floor: " .. (explore_hp > 0 and ("stop under " .. explore_hp .. "% HP") or "off"))
        end
      elseif rest:lower() == "go" then
        local steps = route_to_frontier()
        if steps then
          local d = steps[#steps].to
          walk_begin(steps, string.format("%d %s (unexplored: %s)", d, name_of(d),
                     table.concat(frontier_dirs(rooms[d]), " ")))
        end
      else explore() end
    elseif verb == "go" then
      local n, pname = resolve_room(rest)
      if not n then note("mapk go <room number | place> - 'mapk path <n>' shows the route without walking it")
      else
        local steps = route_to(n)
        if steps then walk_begin(steps, string.format("%d %s%s", n, name_of(n), pname and (" (" .. pname .. ")") or "")) end
      end
    elseif verb == "blocked" then
      if rest:lower() == "clear" then
        local n = 0
        for _, r in pairs(rooms) do if r.blocked then n = n + count(r.blocked) ; r.blocked = nil end end
        forget_adjacency() ; draw()
        note("forgot " .. n .. " blocked exit(s)")
      else blocked_list() end
    elseif verb == "stop" then
      if walk then walk_stop("walk stopped")   -- takes the explore down with it
      elseif exploring then explore_end("'mapk stop'")
      elseif route_show then route_show = nil ; draw() ; note("route cleared from the map")
      else note("not walking") end
    elseif verb == "frontier" then frontier()
    elseif verb == "maps"     then maps_list(rest)
    elseif verb == "fav"      then
      local n = rest ~= "" and tonumber(rest) or here
      if rest ~= "" and not tonumber(rest) then note("mapk fav [<room>]   save/unsave this room (or that one) as a favourite")
      else fav_toggle(n) end
    elseif verb == "note"     then
      local num, text = rest:match("^#(%d+)%s*(.*)$")
      if num then
        num = tonumber(num)
        if not rooms[num] then note("room " .. num .. " is not in the store")
        elseif text == "" then
          -- aim the box at it: the right-click menu's way in, since a menu cannot ask for text
          show_detail(num) ; NT.fill(num, true)
          note(string.format("%d %s - %s; type in the note box on the Map tab and press Enter"
            .. " (an empty box removes it)", num, name_of(num),
            rooms[num].note and ("its note: " .. rooms[num].note) or "no note yet"))
        else NT.set(num, text) end
      elseif rest == "" then
        local t = NT.target()
        if not t or not rooms[t] then note("we are not anywhere yet - walk one room first")
        elseif rooms[t].note then note(string.format("note on %d %s: %s", t, name_of(t), rooms[t].note))
        else note(string.format("no note on %d %s - 'mapk note <text>' writes one", t, name_of(t))) end
      else NT.set(here, rest) end
    elseif verb == "notes"    then NT.list()
    elseif verb == "favname"  then HL.favname_cmd(rest)
    elseif verb == "gap"      then
      local n = resolve_room(rest)
      if not n then note("mapk gap <room | place> - what separates you from a room the map has no route to")
      elseif not here or not rooms[here] then note("we are not anywhere yet - walk one room first")
      elseif bfs(here, function(at) return at == n end) or n == here then
        note(string.format("there is a known route to %d %s - 'mapk path %d' shows it", n, name_of(n), n))
      else HL.gap(here, { [n] = true }, n .. " " .. name_of(n)) end
    elseif verb == "name"     then name_map(rest)
    elseif verb == "map"      then
      local L = current_layout()
      if not L then note("we are not anywhere yet"); return end
      local b = borders_of(L.set)
      note(string.format("this map: %s - %d room(s), %d drawn", L.area, L.size, L.placed))
      if L.displaced > 0 then
        note(string.format("  %d room(s) could not be drawn where their links say they belong (marked !)", L.displaced))
        note("  MUD geometry is not a grid; the room is right, the cell is approximate")
      end
      if #b > 0 then note("  borders " .. table.concat(b, ", ")) end
    elseif verb == "export"   then export_map(rest)
    elseif verb == "import"   then import_map(rest)
    elseif verb == "redraw"   then forget_adjacency(); draw(); note("laid out again from the links")
    elseif verb == "level"    then
      local L = current_layout()
      if not L then note("we are not anywhere yet"); return end
      local mine = L.at[here].z
      if rest == "up" then view_z = (view_z or mine) + 1
      elseif rest == "down" then view_z = (view_z or mine) - 1
      else view_z = nil end
      draw()
      note("level " .. (view_z or mine) .. (view_z and " (use 'mapk level' to come back)" or ""))
    elseif verb == "fast" then HL.fast_cmd(rest)
    elseif verb == "view" then HL.view_cmd(rest)
    elseif verb == "zoom" then HL.zoom_cmd(rest)
    elseif verb == "sections" then
      if rest == "all" or rest == "near" then
        all_sections = rest == "all"
        scrye.store.set("sections", rest)
        draw()
      elseif rest ~= "" then
        note("mapk sections all|near") return
      end
      note(all_sections and "sections: all - every part of a level is drawn, joined on it or not"
        or "sections: near - a level shows only the part(s) nearest yours by stairs ('mapk sections all' for every part)")
    elseif verb == "draw" then
      if rest == "off" then drawing = false; scrye.store.set("drawing", "0"); note("panel off")
      else drawing = true; scrye.store.set("drawing", "1"); draw(); note("panel on") end
    elseif verb == "shift"    then shift_cmd(rest)
    elseif verb == "link"     then HL.link_cmd(rest)
    elseif verb == "unlink"   then HL.unlink_cmd(rest)
    elseif verb == "links"    then HL.links_list()
    elseif verb == "forget"   then
      local words = {}
      for w in rest:gmatch("%S+") do words[#words + 1] = w end
      local yes = #words > 1 and words[#words]:lower() == "yes"
      if yes then words[#words] = nil end
      local what = (words[1] or ""):lower()
      if what == "map" then
        if words[2] and not tonumber(words[2]) then note("mapk forget map [seed] [yes]")
        else forget_many("map", tonumber(words[2]), yes) end
      elseif what == "area" then
        forget_many("area", table.concat(words, " ", 2), yes)
      else
        local n = tonumber(rest)
        if n then forget(n) else note("mapk forget <room number> | map [seed] | area <name>") end
      end
    elseif verb == "wipe" then wipe(rest:lower() == "yes")
    elseif verb == "save" then note("saved " .. (save(true) or 0) .. " room(s)")
    elseif verb == "help" then
      note("mapk              what the store knows and where we are")
      note("mapk here         this room in full: every link and how it is known")
      note("mapk room <n>     the same for any room")
      note("mapk rooms [area] every room known, optionally filtered by area")
      note("mapk areas        rooms grouped by area")
      note("mapk area [all] <name>  name the area this room (or this whole map) is in yourself; mapk area auto: the MUD's name")
      note("mapk rating on|off  ask the MUD for area names (once in every room, hidden)")
      note("mapk assume on|off  take an unwalked exit back the way you came to lead back (on)")
      note("mapk border <dir> [off] the area ends at this exit")
      note("mapk path <n>     shortest known route to a room - printed, not walked")
      note("mapk go <n>       walk that route, every step confirmed as it lands")
      note("mapk explore go   walk to the nearest room with an unwalked exit")
      note("mapk explore area [N]  sweep THIS area only, stepping back out of any other; stop after N new rooms")
      note("mapk explore all [N]   sweep everything reachable, across areas")
      note("mapk explore hp <pct>  stop a sweep under this HP (default 50, 0 = off)")
      note("mapk blocked      exits a probe found shut this session ('mapk blocked clear' forgets)")
      note("mapk stop         stop walking")
      note("mapk fast on|off|<n>  fast walk: keep n steps (default 3, max " .. HL.FAST_MAX .. ") on the way at once; off = one at a time")
      note("mapk explore      the nearest room with an exit nobody has been through")
      note("mapk frontier     every unexplored exit")
      note("mapk map          which map you are on and what it borders")
      note("mapk maps [text]  every map, alphabetically - text filters by name or border")
      note("mapk fav [<n>]    save/unsave this room (or room n) as a favourite - the Favs tab walks back to it (max 20)")
      note("mapk favname <name>   name the favourite you stand in; 'mapk favname #<n> <name>' any ('-' removes it)")
      note("mapk note <text>  a note on the room you stand in ('-' removes it); 'mapk note #<n> <text>' any room")
      note("mapk notes        every room you wrote a note on - and right-click any room on the map for both")
      note("mapk gap <n>      no route to a room? where the map's knowledge breaks, and what to walk to fix it")
      note("mapk place <name> [<n>]  bookmark this room (or room n) - 'mapk go <name>' walks there; the Places tab")
      note("mapk unplace <name> | mapk places   drop a place / list them")
      note("mapk find <text>  light every room named like that and list them (the Find tab); blank clears")
      note("mapk name <text>  call this map something you will recognise ('mapk name -' undoes it)")
      note("mapk level up|down   look at another level; 'mapk level' comes back")
      note("mapk sections all|near   draw every part of a level, or (default) only the part(s) nearest yours")
      note("mapk view 2d|3d   the map flat, one level at a time, or every level at once in 3D (the Map tab's 3D button)")
      note("mapk zoom in|out|fit|reset|1-6   how much of the flat map shows (the wheel over the map; drag it to look around)")
      note("mapk redraw       lay the current map out again from the links")
      note("mapk export       the whole map as a file to share, plus a picture of this map (SVG)")
      note("mapk export <area> just that area's rooms; 'mapk export svg' just the picture")
      note("mapk import [file] add a shared map to yours (nothing you have is overwritten); no file lists them")
      note("mapk draw on|off  the HUD panel")
      note("mapk shift [n] <dir> [off]  mark an exit shifting (elevator, portal): drawn ~, never routed")
      note("mapk link         a door the room does not list: go through it by hand, then this links it")
      note("mapk link <cmd>   the same, saying which command did it (';' between several)")
      note("mapk link <from> <to> <cmd>  link any two rooms by number - one way only")
      note("mapk unlink [n] <cmd> | mapk links   drop a hand-added link / list them")
      note("mapk forget <n>   drop one room")
      note("mapk forget map [seed] | area <name>   drop a whole map or area (asks first)")
      note("mapk wipe         erase the whole store and start again (asks first)")
      note("mapk save         write the store to disk now")
      note("mapk on|off       the running commentary")
      note("a '*' after a destination means we walked it; no star means the server said so")
      note("a '~' is a shifting exit: it ends somewhere different each ride, so you ride it yourself")
    else
      note("don't know 'mapk " .. verb .. "' - try 'mapk help'")
    end
  end,
}

-- ---------- the panel ----------
-- Same widgets and the same tile alphabet as the shipped 3s-map, so the two
-- panels can sit side by side and be read the same way. One difference, and
-- it is the whole point: clicking a room here PRINTS the route. It does not
-- walk it. Nothing in this plugin walks anything.
local function peek(col, row)
  local L = layout
  if not L or col < 0 or row < 0 or col % 2 == 1 or row % 2 == 1 then
    scrye.setState(P .. "peek", "")
    return nil
  end
  local x, y = draw_x0 + col // 2, draw_y0 - row // 2
  local key = cell_key(x, y, draw_z)
  -- A '>' marker is not a room of this map, but it points at one: hovering it names the
  -- room behind the door (the elevator car), and a click routes there like any room.
  local cell = L.cells[key]
  if cell and L.shown and not L.shown[cell] then cell = nil end   -- a section not drawn
  local num = cell or (L.marks and L.marks[key])
  return HL.peek_room(num, cell ~= nil)
end

-- The hover line for a room: the 2D grid's cell and the 3D view's point alike. on_map is
-- false for the room behind a door to another map (a '>' marker).
function HL.peek_room(num, on_map)
  local L = layout
  if not L or not num or not rooms[num] then scrye.setState(P .. "peek", ""); return nil end
  local r = rooms[num]
  local bits = { tostring(num), name_of(num) }
  if not on_map then bits[#bits + 1] = "[" .. area_of(r) .. " - another map]" end
  local ex = {}
  for _, e in ipairs(neighbours(r)) do ex[#ex + 1] = e.dir end
  if #ex > 0 then bits[#bits + 1] = "exits " .. table.concat(ex, ",") end
  local fr = frontier_dirs(r)
  if #fr > 0 then bits[#bits + 1] = "unexplored " .. table.concat(fr, ",") end
  if L.at[num] and L.at[num].off then bits[#bits + 1] = "[drawn off its links]" end
  local pls = places_of(num)
  if #pls > 0 then bits[#bits + 1] = "place: " .. table.concat(pls, ", ") end
  if r.note then bits[#bits + 1] = "note: " .. r.note end
  scrye.setState(P .. "peek", table.concat(bits, "  "))
  return num
end

-- The details line under the map: a click on any room composes it - what the room is,
-- its ways out, how often you have stood in it, what Room.Contents last showed there
-- and how long ago - with links that walk there, light the route, or print the room in
-- full. Markup, so the links are real ('@' in a name is escaped, as everywhere here).
local function esc(s) return (tostring(s or ""):gsub("@", "@@")) end
local function ago(secs)
  if secs < 60 then return secs .. "s ago" end
  if secs < 3600 then return (secs // 60) .. "m ago" end
  return string.format("%d:%02dh ago", secs // 3600, (secs % 3600) // 60)
end
show_detail = function(num)
  detail_num = num
  local r = num and rooms[num]
  if not r then scrye.setState(P .. "detail", "") ; return end
  local L = {}
  L[#L + 1] = string.format("@{accent,bold}%d %s@{}  @{dim}[%s]@{}", num, esc(name_of(num)), esc(area_of(r)))
  local ex = {}
  for _, e in ipairs(neighbours(r)) do ex[#ex + 1] = e.dir end
  local fr = frontier_dirs(r)
  local bits = {}
  if #ex > 0 then bits[#bits + 1] = "exits " .. table.concat(ex, ",") end
  if #fr > 0 then bits[#bits + 1] = "@{warning}unexplored " .. table.concat(fr, ",") .. "@{}" end
  bits[#bits + 1] = "seen " .. tostring(r.visits or 0) .. "x"
  local pls = places_of(num)
  if #pls > 0 then bits[#bits + 1] = "@{info}place: " .. esc(table.concat(pls, ", ")) .. "@{}" end
  for _, f in ipairs(favs) do
    if f == num then
      bits[#bits + 1] = HL.favnames[num] and ("@{info}favourite: " .. esc(HL.favnames[num]) .. "@{}") or "@{info}favourite@{}"
      break
    end
  end
  L[#L + 1] = table.concat(bits, "  ")
  if r.note then L[#L + 1] = "@{value}note:@{} " .. esc(r.note) end
  local sn = seen[num]
  if sn then
    local what = {}
    if sn.mobs ~= "" then what[#what + 1] = "@{#B36BFF}" .. esc(sn.mobs) .. "@{}" end
    if sn.players ~= "" then what[#what + 1] = "@{success}" .. esc(sn.players) .. "@{}" end
    L[#L + 1] = "last there: " .. (#what > 0 and table.concat(what, ", ") or "nothing") .. "  @{dim}(" .. ago(clock - sn.at) .. ")@{}"
  end
  local links = {}
  if num ~= here then
    links[#links + 1] = string.format("@{accent,click=mapk go %d}[Walk]@{}", num)
    links[#links + 1] = string.format("@{accent,click=mapk path %d}[Route]@{}", num)
  end
  links[#links + 1] = string.format("@{accent,click=mapk room %d}[Details]@{}", num)
  L[#L + 1] = table.concat(links, "  ")
  -- the doors added by hand, each with its own unlink (a command that would not survive
  -- the markup - a comma or brace in it - gets the typed form instead)
  for _, c in ipairs(sorted_dirs(r.custom)) do
    local un = c:find("[,{}@]") and "" or string.format("  @{dim,click=mapk unlink %d %s}[unlink]@{}", num, c)
    L[#L + 1] = string.format("@{info}by hand:@{} '%s' -> %d %s%s", esc(c), r.custom[c], esc(name_of(r.custom[c])), un)
  end
  scrye.setState(P .. "detail", table.concat(L, "\n"))
end

-- A click on a panel row: walk to the map containing that room. The same guards a
-- 'map.goto' request gets, as notes rather than events - the clicker is a person looking
-- at this panel, not a plugin waiting on an answer. The walk itself is an ordinary
-- requested walk and still emits the walk contract, because listeners deserve to know
-- the mapper is moving whoever asked for it.
local function walk_to_map(num, whence)
  if not num or not rooms[num] then note("that map is not in the store any more - redraw") ; return end
  if held_by then note("mapping is held by " .. held_by .. " - not walking") ; return end
  if not here then note("we are not anywhere yet - walk one room first") ; return end
  if walk then note("already walking - 'mapk stop' first") ; return end
  local set = component_of(num)
  if set[here] then note("you are on that map already") ; return end
  local steps, why = bfs(here, function(at) return set[at] ~= nil end)
  if not steps then
    if why then
      note("no known route to that map from here - " .. why)
    else
      -- The search ran dry: no chain of KNOWN rooms connects here to there. That is not
      -- "it cannot be reached" - it is unexplored ground in between, or a door crossed
      -- with a command the mapper could not read as a move. HL.gap says where.
      HL.gap(here, set, "the map " .. (label_of()[num] or area_of(rooms[num])))
    end
    return
  end
  local d = steps[#steps].to
  walk_begin(steps, string.format("%d %s [%s] (from %s)", d, name_of(d), area_of(rooms[d]), whence))
end

-- Right-click on the square you are STANDING ON: no walking to offer, so the menu is
-- about this room's exits instead - one entry per exit, marking it shifting (or unmarking
-- one already marked). That is the elevator case as you live it: ride the Megacity lift
-- once, notice the map believed the floor it named, right-click where you stand and mark
-- the way out - no need to wait for the second ride that would mark it by itself, and no
-- room number to look up for 'mapk shift'. Every entry is the typed command, so the
-- narration and the rules are shift_cmd's own. Exits told AND exits only ever walked both
-- count, because a door the server never names is exactly the sort that shifts.
local function shift_menu(num)
  local r = rooms[num]
  if not r then return end
  local seen = {}
  for d in pairs(r.exits or {}) do seen[d] = true end
  for d in pairs(r.walked or {}) do seen[d] = true end
  for d in pairs(r.shift or {}) do seen[d] = true end
  local menu = {}
  for _, dir in ipairs(sorted_dirs(seen)) do
    if r.shift and r.shift[dir] then
      menu[#menu + 1] = { "Unmark shifting: " .. dir, "mapk shift " .. num .. " " .. dir .. " off" }
    else
      menu[#menu + 1] = { "Mark shifting: " .. dir, "mapk shift " .. num .. " " .. dir }
    end
  end
  if #menu == 0 then return end
  if num == here then
    for _, dir in ipairs(sorted_dirs(r.exits or {})) do
      local on = r.edge and r.edge[dir]
      menu[#menu + 1] = { (on and "Not a border: " or "Area ends at: ") .. dir, "mapk border " .. dir .. (on and " off" or "") }
    end
  end
  return menu
end

local function row_go(index) walk_to_map(maplist_seeds[index], "the Maps tab") end
-- A favourite row: walk to that very room, as 'mapk go' would.
local function fav_go(index)
  local num = favlist_nums[index]
  if not num or not rooms[num] then note("that favourite is not in the store any more") ; return end
  if walk then note("already walking - 'mapk stop' first") ; return end
  local steps = route_to(num)
  if steps then walk_begin(steps, HL.fav_label(num) .. " (a favourite)") end
end

-- 'mapk fav [<room>]', the Favs tab's button and a room's right-click menu: toggle a ROOM
-- in the favourites (1.15.0: a point to run back to - the room itself, not its map).
-- Toggling means removal needs no extra control: the same press again.
fav_toggle = function(num)
  num = num or here
  if not num or not rooms[num] then
    note(num and ("room " .. num .. " is not in the store") or "we are not anywhere yet - walk one room first")
    return
  end
  local what = string.format("%d %s [%s]", num, name_of(num), label_of()[num] or area_of(rooms[num]))
  for i, n in ipairs(favs) do
    if n == num then
      table.remove(favs, i)
      HL.favnames[num] = nil       -- (an aim at it lapses by itself: HL.favname_target)
      dirty = true ; draw()
      note("no longer a favourite: " .. what)
      return
    end
  end
  if #favs >= FAV_CAP then
    note("favourites are full (" .. FAV_CAP .. ") - 'mapk fav <room>' on one drops it")
    return
  end
  favs[#favs + 1] = num
  dirty = true ; draw()
  note(string.format("favourite %d/%d: %s", #favs, FAV_CAP, what))
end

-- ---------- favourites' names (1.20.0, Joakim 4 Nov 2026) ----------
-- Your own name for a favourite room - "bank", "healer", "quest giver" - shown first on its
-- Favs row, in its details line and when a walk there starts. 'mapk favname', or the name
-- box on the Favs tab: it names the favourite a row's "Name..." aimed it at, else the one
-- you stand in. Kept with the favourites (so shared like them) and dropped with one.
function HL.is_fav(num)
  for _, f in ipairs(favs) do if f == num then return true end end
  return false
end

-- The favourite the name box is about: the one aimed at, while it is still a favourite;
-- else the room you stand in, if it is one; else none.
function HL.favname_target()
  if HL.favname_aim and HL.is_fav(HL.favname_aim) then return HL.favname_aim end
  if here and HL.is_fav(here) then return here end
  return nil
end

-- "62 Peak", or "bank (62 Peak)" once named: how a favourite is spoken of
function HL.fav_label(num)
  local nm = HL.favnames[num]
  return nm and string.format("%s (%d %s)", nm, num, name_of(num)) or string.format("%d %s", num, name_of(num))
end

function HL.favname_set(num, text)
  if not num or not HL.is_fav(num) then
    note(num and rooms[num] and string.format("%d %s is not a favourite - 'mapk fav %d' saves it first", num, name_of(num), num)
         or "no favourite to name - right-click one on the Favs tab and pick Name..., or stand in one")
    return
  end
  text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if text == "" or text == "-" then
    if not HL.favnames[num] then note(string.format("favourite %d %s has no name", num, name_of(num))) ; return end
    HL.favnames[num] = nil
    note(string.format("name removed from favourite %d %s", num, name_of(num)))
  else
    if #text > HL.FAVNAME_MAX then
      note(string.format("(kept the first %d characters)", HL.FAVNAME_MAX))
      text = text:sub(1, HL.FAVNAME_MAX)
    end
    HL.favnames[num] = text
    note(string.format("favourite %d %s is now called '%s'", num, name_of(num), text))
  end
  dirty = true ; save() ; HL.favname_box_for = false ; draw()
end

-- 'mapk favname [#<room>] [<name> | -]'
function HL.favname_cmd(rest)
  local num, text = rest:match("^#(%d+)%s*(.*)$")
  if num then
    num = tonumber(num)
    if text == "" then
      -- aim the box at it: the row menu's way in, since a menu cannot ask for text
      if not HL.is_fav(num) then HL.favname_set(num, "") return end
      HL.favname_aim = num ; HL.favname_box_for = false ; draw()
      note(string.format("%d %s - %s; type a name in the box on the Favs tab and press Enter"
        .. " (an empty box removes it)", num, name_of(num),
        HL.favnames[num] and ("now called '" .. HL.favnames[num] .. "'") or "no name yet"))
    else HL.favname_set(num, text) end
  elseif rest == "" then
    note("mapk favname <name>            name the favourite you stand in")
    note("mapk favname #<room> <name>    name any favourite ('-' removes the name)")
  else
    -- typed, it is about where you stand; the box is about the one it was aimed at
    HL.favname_set((here and HL.is_fav(here)) and here or HL.favname_target(), rest)
  end
end

-- ---------- the map widget: the 2D grid, and the 3D view around it (1.19.0) ----------
-- A click on a room: the details line for it, and the route there lit (never walked).
function HL.click_room(num)
  if not num or not rooms[num] then return end
  show_detail(num)                               -- the details line, for any room
  if num ~= here then path_to(num) end           -- prints and lights it; never walks it
end

-- The right-click menu (API 1.18): every entry is a command AS YOU WOULD TYPE IT,
-- so it goes through mapk's own aliases - same caution, same narration, and a
-- pre-1.18 host that ignores the return simply has no menu, nothing breaks.
-- 'Forget room' lives here and not on a left-click: dropping a room takes a
-- deliberate two-step (open the menu, pick the entry), so a slip of the mouse
-- over the map can never erase what took walking to learn.
function HL.menu_for(num)
  if not num or not rooms[num] then return nil end
  -- A note and a favourite, for any room - including the one you stand in. A menu
  -- cannot ask for text, so the note entry aims the Map tab's note box at the room.
  local r = rooms[num]
  local mine = { { r.note and "Edit note..." or "Add note...", "mapk note #" .. num } }
  local faved = false
  for _, f in ipairs(favs) do if f == num then faved = true end end
  if faved then mine[#mine + 1] = { "Name favourite...", "mapk favname #" .. num } end
  mine[#mine + 1] = { faved and "Remove from favourites" or "Add to favourites", "mapk fav " .. num }
  if num == here then
    local menu = shift_menu(num) or {}
    if #menu > 0 then menu[#menu + 1] = { "-" } end
    for _, e in ipairs(mine) do menu[#menu + 1] = e end
    return menu
  end
  local menu = { { "Walk there",   "mapk go "     .. num },
                 { "Show route",   "mapk path "   .. num },
                 { "Room details", "mapk room "   .. num },
                 { "Forget room",  "mapk forget " .. num } }
  menu[#menu + 1] = { "-" }
  for _, e in ipairs(mine) do menu[#menu + 1] = e end
  -- The farmer's room rules, when the farmer is loaded (its panel publishes a
  -- status key): typed 'farmk room' commands, so a farmer that is not there gets
  -- nothing offered rather than a 'What?' from the MUD.
  if (scrye.getState("plugin.3k-farmer.status") or "") ~= "" then
    menu[#menu + 1] = { "-" }
    menu[#menu + 1] = { "Farmer: pass through only", "farmk room " .. num .. " pass" }
    menu[#menu + 1] = { "Farmer: never enter",       "farmk room " .. num .. " avoid" }
    menu[#menu + 1] = { "Farmer: rest here",         "farmk room " .. num .. " rest" }
    menu[#menu + 1] = { "Farmer: clear rule",        "farmk room " .. num .. " -" }
  end
  return menu
end

-- The 3D view's colours: the 2D palette, but a plain room is drawn in the text colour
-- rather than dimmed (in 3D a room is a point in space, not a tile on a dark grid), and
-- links in the dim colour so the rooms stand out from them.
-- (Built in a function: this chunk is at Lua's 200-local limit, and a loop's variables count.)
HL.PALETTE3D = (function()
  local t = {}
  for k, v in pairs(PALETTE) do t[k] = v end
  t["#"] = "text" ; t["-"] = "dim" ; t["|"] = "info"
  return t
end)()

-- ---------- zoom and drag (1.22.0, Scrye plugin API 1.25) ----------
-- The flat map was a fixed window, 21 rooms by 15, centred on you. Now the window's size is
-- a zoom level - the wheel over the map, or 'mapk zoom' - and dragging the map moves the
-- window off you to look around; Fit sizes and places it to show the whole level you are
-- looking at. A moved window stays where you put it while you walk, as long as you are
-- still in it; step out of it, or onto another map, and it comes back to you. Center always
-- does (and undoes a Fit). The zoom level is kept per character; a Fit is not.
HL.ZOOMS = { { 13, 9 }, { 17, 11 }, { 21, 15 }, { 27, 19 }, { 33, 23 }, { 41, 29 } }
HL.ZOOM_DEFAULT = 3
HL.zoom = HL.ZOOM_DEFAULT       -- index into ZOOMS; nil while a Fit size is up
HL.pan = { dx = 0, dy = 0 }     -- window centre minus where you stand (layout units);
                                -- seed, mx, my: the map and your square at the last drawing

function HL.view_size(cols, rows)
  COLS, ROWS = cols, rows
  HALF_C, HALF_R = COLS // 2, ROWS // 2
  TCOLS, TROWS = COLS * 2 - 1, ROWS * 2 - 1
end

-- The window's centre for this drawing (see above for when it follows you).
function HL.view_centre(L, me)
  local pn = HL.pan
  if pn.seed ~= L.seed then
    pn.dx, pn.dy = 0, 0
  elseif pn.mx and (pn.mx ~= me.x or pn.my ~= me.y) and (pn.dx ~= 0 or pn.dy ~= 0) then
    -- you moved: the window stays on the same place while you are still in it
    local dx, dy = pn.mx + pn.dx - me.x, pn.my + pn.dy - me.y
    local inside = dx <= HALF_C and dx >= HALF_C - COLS + 1
               and dy >= -HALF_R and dy <= ROWS - 1 - HALF_R
    if inside then pn.dx, pn.dy = dx, dy else pn.dx, pn.dy = 0, 0 end
  end
  pn.seed, pn.mx, pn.my = L.seed, me.x, me.y
  return me.x + pn.dx, me.y + pn.dy
end

-- The extent of the rooms the last drawing showed (the level, the sections drawn).
function HL.level_bounds(L)
  local x0, x1, y0, y1
  for num in pairs(L.shown or {}) do
    local p = L.at[num]
    if p then
      x0 = x0 and math.min(x0, p.x) or p.x ; x1 = x1 and math.max(x1, p.x) or p.x
      y0 = y0 and math.min(y0, p.y) or p.y ; y1 = y1 and math.max(y1, p.y) or p.y
    end
  end
  return x0, x1, y0, y1
end

-- Put the window's centre at (cx, cy), kept over the map: dragging can look past the
-- edge of the rooms, never off into nothing.
function HL.pan_to(L, me, cx, cy)
  local x0, x1, y0, y1 = HL.level_bounds(L)
  if x0 then
    cx = math.max(x0, math.min(x1, cx))
    cy = math.max(y0, math.min(y1, cy))
  end
  local pn = HL.pan
  pn.dx, pn.dy = cx - me.x, cy - me.y
  pn.seed, pn.mx, pn.my = L.seed, me.x, me.y
end

-- onDrag: the pointer moved dcol, drow grid indices (two to a room on this woven grid);
-- the map follows the pointer, so the window moves the other way.
function HL.drag(dcol, drow)
  local L = current_layout()
  local me = L and L.at[here]
  if not me then return end
  local function rooms_of(v)
    v = math.floor(tonumber(v) or 0)
    return v >= 0 and v // 2 or -((-v) // 2)
  end
  local mx, my = rooms_of(dcol), rooms_of(drow)
  if mx == 0 and my == 0 then return end
  HL.pan_to(L, me, me.x + HL.pan.dx - mx, me.y + HL.pan.dy + my)   -- north is up: rows grow south
  draw()
end

-- The zoom level nearest the window as it is (a Fit size is between levels).
function HL.zoom_nearest()
  local best, bd = HL.ZOOM_DEFAULT, math.huge
  for i, z in ipairs(HL.ZOOMS) do
    local d = math.abs(z[1] - COLS)
    if d < bd then best, bd = i, d end
  end
  return best
end

-- Zoom to level idx. Given the grid cell the wheel turned over, the spot under the pointer
-- stays under it - zoom in on the corner you are looking at, not on yourself.
function HL.zoom_set(idx, col, row)
  local L = current_layout()
  local me = L and L.at[here]
  local ax, ay, fx, fy
  col, row = tonumber(col), tonumber(row)
  if me and col and row and col >= 0 and row >= 0 then
    ax, ay = draw_x0 + col / 2, draw_y0 - row / 2
    fx, fy = (col / 2) / math.max(1, COLS - 1), (row / 2) / math.max(1, ROWS - 1)
  end
  HL.zoom = idx
  HL.view_size(HL.ZOOMS[idx][1], HL.ZOOMS[idx][2])
  scrye.store.set("zoom", tostring(idx))
  if ax then
    local x0 = math.floor(ax - fx * (COLS - 1) + 0.5)
    local y0 = math.floor(ay + fy * (ROWS - 1) + 0.5)
    HL.pan_to(L, me, x0 + HALF_C, y0 - HALF_R)
  end
  draw()
end

-- onWheel: "+" (away from you) zooms in - fewer rooms, bigger squares.
function HL.wheel(col, row, way)
  local idx = HL.zoom or HL.zoom_nearest()
  local new = idx + (way == "+" and -1 or 1)
  if new < 1 or new > #HL.ZOOMS then return end
  HL.zoom_set(new, col, row)
end

-- Fit: the window sized and placed to show the whole level you are looking at, with a
-- square to spare on each side for the ways out. The squares shrink with the width only,
-- so a tall, narrow map is widened rather than drawn as a long column of big squares;
-- past the largest zoom it centres on the middle of the level and you drag for the rest.
function HL.fit()
  local L = current_layout()
  local me = L and L.at[here]
  if not me then note("we are not anywhere yet - walk one room first") ; return end
  local x0, x1, y0, y1 = HL.level_bounds(L)
  if not x0 then note("nothing drawn to fit - 'mapk draw on' first") ; return end
  local w, h = x1 - x0 + 3, y1 - y0 + 3
  local maxc = HL.ZOOMS[#HL.ZOOMS][1]
  local cols = math.max(w, HL.ZOOMS[1][1])
  local rows = math.max(h, HL.ZOOMS[1][2])
  if rows > cols * 1.4 then cols = math.ceil(rows / 1.4) end
  cols = math.min(cols, maxc)
  rows = math.min(rows, math.ceil(cols * 1.4))
  HL.zoom = nil
  HL.view_size(cols, rows)
  local left = cols >= w and (x0 - 1 - (cols - w) // 2) or ((x0 + x1) // 2 - HALF_C)
  local top  = rows >= h and (y1 + 1 + (rows - h) // 2) or ((y0 + y1) // 2 + HALF_R)
  local pn = HL.pan
  pn.dx, pn.dy = left + HALF_C - me.x, top - HALF_R - me.y
  pn.seed, pn.mx, pn.my = L.seed, me.x, me.y
  draw()
end

-- Center: back to you, and out of a Fit to the zoom level you keep.
function HL.recentre()
  HL.pan.dx, HL.pan.dy = 0, 0
  if not HL.zoom then
    local idx = math.floor(tonumber(scrye.store.get("zoom")) or HL.ZOOM_DEFAULT)
    if not HL.ZOOMS[idx] then idx = HL.ZOOM_DEFAULT end
    HL.zoom = idx
    HL.view_size(HL.ZOOMS[idx][1], HL.ZOOMS[idx][2])
  end
end

-- 'mapk zoom [in|out|fit|reset|<1-6>]'
function HL.zoom_cmd(rest)
  rest = tostring(rest or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local n = tonumber(rest)
  if rest == "" then
    note(string.format("zoom %s - %d by %d rooms%s. 'mapk zoom in|out|fit|reset|1-%d'",
         HL.zoom and (HL.zoom .. "/" .. #HL.ZOOMS) or "fit", COLS, ROWS,
         (HL.pan.dx ~= 0 or HL.pan.dy ~= 0) and ", moved off you" or "", #HL.ZOOMS))
  elseif rest == "in" or rest == "out" then
    local idx = HL.zoom or HL.zoom_nearest()
    local new = idx + (rest == "in" and -1 or 1)
    if new < 1 or new > #HL.ZOOMS then note("already zoomed all the way " .. rest) ; return end
    HL.zoom_set(new)
  elseif n and HL.ZOOMS[n] and n == math.floor(n) then
    HL.zoom_set(n)
  elseif rest == "fit" then
    HL.fit()
  elseif rest == "reset" then
    HL.pan.dx, HL.pan.dy = 0, 0
    HL.zoom_set(HL.ZOOM_DEFAULT)
  else
    note("mapk zoom in|out|fit|reset|1-" .. #HL.ZOOMS)
  end
end

function HL.map_widget()
  local grid = { type = "colorgrid", bind = P .. "grid", palette = PALETTE, labels = TILE_MARKS,
    icons = TILE_ICONS, weave = true,
    onHover = function(col, row) peek(col, row) end,
    onClick = function(col, row) HL.click_room(peek(col, row)) end,
    onRightClick = function(col, row) return HL.menu_for(peek(col, row)) end,
    -- Scrye 1.25: drag the map to look around, the wheel zooms (an older Scrye ignores both,
    -- and 'mapk zoom' / the Fit button still work there)
    onDrag = function(dcol, drow) HL.drag(dcol, drow) end,
    onWheel = function(col, row, way) HL.wheel(col, row, way) end }
  -- Since plugin API 1.27 the flat map is drawn as rooms with borders, joined by blue
  -- connectors, on a ground of its own. Only there: an older host would keep its flat tiles
  -- and get the blue lines alone. A copy, because the 3D view and the legend read PALETTE.
  if HL.has_rooms then
    local pal = {}
    for k, v in pairs(PALETTE) do pal[k] = v end
    for c in ("-|/\\x"):gmatch(".") do pal[c] = HL.LINK_COLOUR end
    grid.palette, grid.style = pal, "rooms"
  end
  if not HL.has3d then return grid end
  -- the 3D view (host API 1.24) with the grid as its 2D stand-in: the host draws the grid
  -- while the scene is empty (the 2D setting), and the phone always draws the grid
  local function num_of(id) return tonumber(id) end
  -- in the rooms look the 3D map takes the flat map's colours, marks and icons; '|' is a link
  -- between levels, which the flat map never draws
  local pal3d = HL.PALETTE3D
  if HL.has_rooms then
    pal3d = {}
    for k, v in pairs(grid.palette) do pal3d[k] = v end
    pal3d["|"] = "text"
  end
  return { type = "scene3d", bind = P .. "scene3d", height = 300, palette = pal3d,
    style = grid.style, labels = HL.has_rooms and TILE_MARKS or nil, icons = HL.has_rooms and TILE_ICONS or nil,
    onHover = function(id)
      local num = num_of(id)
      HL.peek_room(num, num ~= nil and layout ~= nil and layout.set[num] ~= nil)
    end,
    onClick = function(id) HL.click_room(num_of(id)) end,
    onRightClick = function(id) return HL.menu_for(num_of(id)) end,
    widgets = { grid } }
end

-- 'mapk view 2d|3d' (and the Map tab's 3D button): which the desktop shows. The phone
-- always shows the 2D map. Kept per character, like the other settings.
function HL.view_cmd(rest)
  rest = tostring(rest or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if rest == "3d" or rest == "2d" then
    if rest == "3d" and not HL.has3d then
      note("the 3D view needs a Scrye with plugin API 1.24 or newer - this one speaks "
           .. (scrye.api and tostring(scrye.api) or "an older one"))
      return
    end
    -- switched on, it opens at its starting angle, not at wherever it was last turned to
    if rest == "3d" and not HL.view3d then HL.view_token = HL.view_token + 1 end
    HL.view3d = rest == "3d"
    scrye.store.set("view3d", HL.view3d and "1" or "0")
    HL.tools_label()
    draw()
  elseif rest ~= "" then
    note("mapk view 2d|3d") ; return
  end
  note(HL.view3d
    and "view: 3D - drag to turn, Shift+drag to pan, the wheel zooms, double-click resets; Center recentres (the phone shows 2D)"
    or "view: 2D ('mapk view 3d' for every level at once in 3D)")
end

-- ---------- fast walk (1.18.0) ----------
function HL.tools_label()
  scrye.setState(P .. "tools", "Link last move\nHand links\nFast walk: " .. (HL.fast and "on" or "off")
    .. "\n3D: " .. (HL.view3d and "on" or "off"))
  HL.help3d()
end

-- How to drive the 3D view, on the Map tab above the note box while 3D is on, and gone
-- (an empty text widget takes no room) while it is off (Joakim, 30 Oct 2026). Short lines:
-- the text widget does not wrap, and the panel is 280 px wide. Bound under a path ending
-- in ".scene3d", which the host keeps off the phone - the phone always shows the flat map,
-- so the how-to would only mislead there.
HL.HELP3D = table.concat({
  "@{accent,bold}3D view@{}",
  "drag: turn and tilt",
  "Shift+drag or middle-drag: pan",
  "wheel: zoom",
  "double-click empty space: reset",
  "hover a room: name and exits",
  "click a room: details, route",
  "right-click a room: its menu",
  "Up/Down: light another level",
  "Center: your level, start angle",
}, "\n") .. (HL.has_rooms and "\npale level: above, red-brown: below" or "")
function HL.help3d()
  scrye.setState(P .. "help.scene3d", HL.view3d and HL.HELP3D or "")
end

-- 'mapk fast' says how it is; on/off switch it (the Map tab's button too); a number sets
-- how many steps are kept on the way at once - and turns it on, 1 meaning one at a time.
function HL.fast_cmd(rest)
  rest = tostring(rest or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local n = tonumber(rest)
  if rest == "on" then
    HL.fast = true
    if HL.fast_n < 2 then HL.fast_n = 3 ; scrye.store.set("fast_n", "3") end
  elseif rest == "off" then HL.fast = false
  elseif n and n >= 1 then
    HL.fast_n = math.min(HL.FAST_MAX, math.floor(n))
    HL.fast = HL.fast_n > 1
    scrye.store.set("fast_n", tostring(HL.fast_n))
  elseif rest ~= "" then
    note("mapk fast on|off|<steps 1-" .. HL.FAST_MAX .. ">") ; return
  end
  scrye.store.set("fast", HL.fast and "1" or "0")
  HL.tools_label()
  note(HL.fast
    and string.format("fast walk ON - a walk keeps %d steps on the way at once, every arrival still checked ('mapk fast off' for one at a time)", HL.fast_n)
    or "fast walk OFF - a walk sends each step when the last one has landed ('mapk fast on' to speed it up)")
  if walk and not walk.probe then note("  the walk in progress picks it up from its next step") end
end

scrye.addPanel(HL.dr.dress{
  title = "Map 3K",
  width = 280,
  tabs = {
    { title = "Map", widgets = {
      { type = "label", bind = P .. "status", color = "dim" },
      HL.map_widget(),
      { type = "buttonrow", buttons = {
        { text = "Up",     action = function()
            local L = current_layout() ; if not L then return end
            view_z = (view_z or L.at[here].z) + 1 ; draw() end },
        { text = "Down",   action = function()
            local L = current_layout() ; if not L then return end
            view_z = (view_z or L.at[here].z) - 1 ; draw() end },
        -- Center: back to your own level - and in 3D, the camera back to its starting angle
        { text = "Center", action = function()
            view_z = nil ; HL.recentre() ; HL.view_token = HL.view_token + 1 ; draw() end },
        { text = "Fit",    action = function() HL.fit() end },
        { text = "Explore", action = function() explore_start(true) end },
        { text = "Stop",   action = function()
            -- a sweep is always mid-walk (probe or route), so walk_stop is the whole
            -- stop; the second branch is the same belt-and-braces 'mapk stop' carries
            if walk then walk_stop("walk stopped")            -- takes the explore down with it
            elseif exploring then explore_end("Stop") end end },
        { text = "Redraw", action = function() forget_adjacency() ; draw() end },
      } },
      -- Bound, so the fast-walk button can say whether it is on: Link last move (a door
      -- the room does not list: go through it by hand, then press this), Hand links, and
      -- Fast walk on/off. The labels come from P.."tools" (HL.tools_label).
      { type = "buttonrow", bind = P .. "tools", action = function(_, idx)
          if idx == 1 then HL.link_cmd("")
          elseif idx == 2 then HL.links_list()
          elseif idx == 3 then HL.fast_cmd(HL.fast and "off" or "on")
          elseif idx == 4 then HL.view_cmd(HL.view3d and "2d" or "3d") end
        end },
      { type = "value", text = "", bind = P .. "where" },
      { type = "value", text = "", bind = P .. "peek" },
      { type = "text", bind = P .. "detail" },       -- the room you clicked, with links
      { type = "text", bind = P .. "help.scene3d", color = "dim" },   -- how to drive 3D, while it is on
      -- the note of the room the details line is about (or where you stand): Enter saves,
      -- an empty box removes it
      { type = "input", text = "note", bind = P .. "notebox",
        onSubmit = function(text) NT.set(NT.target(), text) end },
      { type = "input", text = "area", bind = P .. "areabox",
        onSubmit = function(text) HL.area_cmd((tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""))) end },
      { type = "label", bind = P .. "explore", color = "accent" },
      { type = "text", bind = P .. "legend" },     -- what the colours mean, set once below
    } },
    { title = "Maps", widgets = {
      { type = "label", text = "click a map to walk there", bind = P .. "mapshint", color = "dim" },
      -- The search box: filters the list by map name OR bordering map's name - so a
      -- realm's name (once you have named it below) lists every area hanging off it.
      -- Blank Set clears. Session-local on purpose: a filter that survived a restart
      -- would read as a half-empty map store.
      { type = "input", text = "search", bind = P .. "mapfilter",
        onSubmit = function(text)
          maplist_filter = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
          scrye.setState(P .. "mapfilter", maplist_filter)
          refresh_maplist()
        end },
      { type = "table", bind = P .. "maplist", columns = { "Map", "Rooms", "Borders" }, align = "lrl",
        -- The row click IS 'walk to that map' (API 1.15): the row's index looks up the
        -- map's seed recorded when the list was composed, and the walk is an ordinary
        -- requested walk - same caution, same narration, stopped by everything that stops
        -- one. The label argument is ignored: it carries the "> " you-are-here prefix,
        -- and the seed under the index is the identity the label only displays.
        onRowClick = function(_, index) row_go(index) end,
        -- Right-click a map row for the same three choices the grid menu offers, aimed at
        -- the map's seed room (the identity the row's label only displays)
        onRowMenu = function(_, index)
          local seed = maplist_seeds[index]
          if not seed then return end
          return { { "Walk there",      "mapk go "         .. seed },
                   { "Show route",      "mapk path "       .. seed },
                   { "Room details",    "mapk room "       .. seed },
                   -- arms the drop and prints the exact 'yes' command to confirm it
                   { "Forget this map", "mapk forget map " .. seed } }
        end },
      -- Naming from the panel, for the maps the feed cannot name itself: the realms are
      -- "Unknown" connective space (Chaos, Science... - each hangs off ONE special town
      -- room), so they all land in auto labels like "Unknown #2". The box shows the name
      -- of the map you are STANDING ON and renames that map - same machinery and rules
      -- as 'mapk name': '-' puts the auto label back, blank does nothing. Renaming edits
      -- a label and nothing else, so a slip of the finger cannot damage the map.
      { type = "input", text = "this map", bind = P .. "mapname",
        onSubmit = function(text)
          text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
          if text ~= "" then name_map(text) end
        end },
    } },
    { title = "Favs", widgets = {
      { type = "label", bind = P .. "favhint", color = "dim" },
      { type = "buttonrow", buttons = {
        -- One button, a toggle: stand on a map, press to save it; press again to drop
        -- it. Twenty slots. The rows below walk there, exactly like the Maps tab.
        { text = "Fav this room", action = function() fav_toggle(here) end },
      } },
      { type = "table", bind = P .. "favlist", columns = { "Name", "Room", "Map" }, align = "lll",
        onRowClick = function(_, index) fav_go(index) end,
        onRowMenu = function(_, index)
          local num = favlist_nums[index]
          if not num then return end
          return { { "Walk there",   "mapk go "   .. num },
                   { "Show route",   "mapk path " .. num },
                   { "Room details", "mapk room " .. num },
                   { "Name...",      "mapk favname #" .. num },
                   { "-" },
                   { "Remove from favourites", "mapk fav " .. num } }
        end },
      -- Name a favourite (1.20.0): the line says which one the box names - right-click a row
      -- and pick Name... to aim it at that one; Enter saves, an empty box removes the name
      { type = "label", bind = P .. "favnamehint", color = "dim" },
      { type = "input", text = "name", bind = P .. "favnamebox",
        onSubmit = function(text) HL.favname_set(HL.favname_target(), text) end },
    } },
    { title = "Find", widgets = {
      { type = "label", bind = P .. "findhint", color = "dim" },
      { type = "input", text = "room name", bind = P .. "findbox",
        onSubmit = function(text) find_rooms(text) end },
      { type = "table", bind = P .. "findlist", columns = { "Room", "Map", "" }, align = "lll",
        onRowClick = function(_, index)
          local num = findlist_nums[index]
          if not num or num == here then return end
          if walk then note("already walking - 'mapk stop' first") ; return end
          local steps = route_to(num)
          if steps then walk_begin(steps, string.format("%d %s", num, name_of(num))) end
        end,
        onRowMenu = function(_, index)
          local num = findlist_nums[index]
          if not num then return end
          return { { "Walk there",   "mapk go "   .. num },
                   { "Show route",   "mapk path " .. num },
                   { "Room details", "mapk room " .. num } }
        end },
      -- the ways off the map you stand on: a click walks to the room behind the door
      { type = "label", text = "ways off this map - click to go through", color = "dim" },
      { type = "table", bind = P .. "doorlist", columns = { "To", "From", "Lands in" }, align = "lll",
        onRowClick = function(_, index)
          local e = doorlist[index]
          if not e then return end
          if walk then note("already walking - 'mapk stop' first") ; return end
          local steps = route_to(e.to)
          if steps then walk_begin(steps, string.format("%d %s [%s]", e.to, name_of(e.to), e.label)) end
        end,
        onRowMenu = function(_, index)
          local e = doorlist[index]
          if not e then return end
          return { { "Walk through",   "mapk go "   .. e.to },
                   { "Show route",     "mapk path " .. e.to },
                   { "Room details",   "mapk room " .. e.to } }
        end },
    } },
    { title = "Places", widgets = {
      { type = "label", text = "rooms you named - click one to walk there", color = "dim" },
      -- the box bookmarks the room you STAND IN under the name typed ('mapk place')
      { type = "input", text = "name this room", bind = P .. "placebox",
        onSubmit = function(text)
          text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
          if text ~= "" then scrye.setState(P .. "placebox", "") ; place_add(text, here) end
        end },
      { type = "table", bind = P .. "placelist", columns = { "Place", "Room", "Map" }, align = "llr",
        onRowClick = function(_, index)
          -- to the ROOM, not just its map: a place is one room, by name
          local pl = places[placelist_idx[index] or 0]
          if not pl then return end
          if walk then note("already walking - 'mapk stop' first") ; return end
          local steps = route_to(pl.num)
          if steps then walk_begin(steps, string.format("%d %s (%s)", pl.num, name_of(pl.num), pl.name)) end
        end,
        onRowMenu = function(_, index)
          local pl = places[placelist_idx[index] or 0]
          if not pl then return end
          return { { "Walk there",   "mapk go "      .. pl.num },
                   { "Show route",   "mapk path "    .. pl.num },
                   { "Room details", "mapk room "    .. pl.num },
                   { "Remove place", "mapk unplace " .. pl.name } }
        end },
    } },
  },
})
scrye.setState(P .. "legend", legend_text())   -- static: the palette does not change at runtime
if scrye.watch then scrye.watch(FARMER_RULES, function() draw() end) end   -- a rule set is a redraw
if scrye.watch then scrye.watch(FARMER_ROUTE, function()                    -- so is the farmer's next leg,
  if not HL.draw_owed then draw() end                                           -- unless the arrival's draw will show it
end) end

scrye.every(1, function() clock = clock + 1 end)

-- Room.Contents: what is in the room you stand in, remembered per room for the details
-- line ("last there: 2 small cur"). Names only, counted; this session only.
-- 23 Sep 2026: each item carries a count (two guards arrive as ONE item, count 2), and a
-- crowded room arrives paged (pages/page) - page 1 starts the room afresh, later pages
-- add to it, so a monster on page 3 is not lost to the corpses on page 1.
local rc = nil            -- the room being assembled: { num, mobs, order, players }
scrye.onGmcp("Room.Contents", function(json)
  local ok, t = pcall(scrye.json.decode, json)
  if not ok or type(t) ~= "table" or type(t.items) ~= "table" or not here then return end
  local page = tonumber(t.page) or 1
  if page <= 1 or not rc or rc.num ~= here then
    rc = { num = here, mobs = {}, order = {}, players = {} }
  end
  local mobs, players, order = rc.mobs, rc.players, rc.order
  for _, it in ipairs(t.items) do
    if type(it) == "table" then
      local name, kind = tostring(it.name or ""), tostring(it.type or "")
      if name ~= "" then
        if kind == "player" then players[#players + 1] = name
        elseif kind == "monster" or kind == "mob" or kind == "npc" then
          if not mobs[name] then mobs[name] = 0 ; order[#order + 1] = name end
          mobs[name] = mobs[name] + math.max(1, math.tointeger(tonumber(it.count) or 1) or 1)
        end
      end
    end
  end
  local ms = {}
  for _, name in ipairs(order) do ms[#ms + 1] = (mobs[name] > 1 and (mobs[name] .. " ") or "") .. name end
  seen[here] = { at = clock, mobs = table.concat(ms, ", "), players = table.concat(players, ", ") }
  if detail_num == here then show_detail(here) end
end)

-- Room.Map: the line-of-sight grid, walked from '@' along the store's exits (see los)
HL.los_from = function(json)
  local ok, t = pcall(scrye.json.decode, json)
  if not ok or type(t) ~= "table" or type(t.rows) ~= "table" or not here or not rooms[here] then return end
  local rows = t.rows
  local at_r, at_c
  for r, line in ipairs(rows) do
    local c = tostring(line):find("@", 1, true)
    if c then at_r, at_c = r, c ; break end
  end
  if not at_r then return end
  local function cell(r, c)
    local line = rows[r]
    if type(line) ~= "string" or c < 1 or c > #line then return " " end
    return line:sub(c, c)
  end
  local out = { mobs = {}, players = {} }
  local seen = { [here] = true }
  local queue, qi = { { num = here, r = at_r, c = at_c } }, 1
  while queue[qi] do
    local cur = queue[qi] ; qi = qi + 1
    for dir, lk in pairs(LOS_LINKS) do
      local dest = link(rooms[cur.num], dir)
      if dest and rooms[dest] and not seen[dest] then
        local mid = cell(cur.r + lk[2], cur.c + lk[1])
        local g = cell(cur.r + 2 * lk[2], cur.c + 2 * lk[1])
        if (mid == lk[3] or mid == "X") and LOS_ROOM[g] then
          seen[dest] = true
          if g == "m" then out.mobs[dest] = true end
          if g == "p" then out.players[dest] = true end
          queue[#queue + 1] = { num = dest, r = cur.r + 2 * lk[2], c = cur.c + 2 * lk[1] }
        end
      end
    end
  end
  return out
end
scrye.onGmcp("Room.Map", function(json)
  HL.map_feed = true
  local out = HL.los_from(json)
  if out then los = out ; draw()
  elseif HL.draw_owed then draw() end   -- a grid that cannot be read still ends the wait
end)

-- The Maps tab, refreshed with the drawing. Alphabetical, and filtered by the search box
-- (a map shows when the text matches its label OR a bordering map's label - so searching
-- a realm's name lists the areas hanging off it).
refresh_maplist = function()
  local maps = sorted_maps()
  -- The table widget takes tab-separated columns, newline-separated rows --
  -- a plain string, not JSON. Same as the shipped map's Rooms tab. The seeds are
  -- recorded per row AS COMPOSED - filtered, sorted, capped - so a click can never
  -- act on a map the composition moved: index and seed change together or not at all.
  local rows = {}
  maplist_seeds = {}
  local standing = ""          -- the name box shows the map under your feet
  local total = 0
  for _, m in ipairs(maps) do
    if here and m.set[here] then standing = m.label end
    local b = borders_of(m.set, m)
    if map_matches(m, b, maplist_filter) then
      total = total + 1
      if total <= 60 then
        maplist_seeds[total] = m.seed
        rows[total] = string.format("%s\t%d\t%s",
          (here and m.set[here] and "> " or "") .. m.label,
          m.size,
          table.concat(b, ", ", 1, math.min(#b, 2)))
      end
    end
  end
  scrye.setState(P .. "maplist", table.concat(rows, "\n"))
  HL.dr.table("maplist")
  scrye.setState(P .. "mapname", standing)
  scrye.setState(P .. "mapshint",
    maplist_filter == "" and "click a map to walk there"
    or string.format("matching '%s' - %d map(s). Blank search shows all", maplist_filter, total))
  refresh_favlist(maps)
  refresh_placelist(maps)
  if refresh_findlist then refresh_findlist(maps) end
  -- the Doors table: every way OUT of the map you stand on - which room, which direction,
  -- where it lands and on what map. A click walks to the room behind the door.
  do
    local rows = {}
    doorlist = {}
    local L = layout
    -- The ways off a map change when its links or a room's name do, not when you take a
    -- step on it: kept on the layout (dropped with it by forget_adjacency) and rebuilt
    -- when a name has changed since (HL.names_gen). On an 1,100-room map this was every
    -- room's exits resolved again on every arrival (1.23.0).
    if L and here and L.set[here] and L.doors and L.doors.gen == HL.names_gen then
      doorlist = L.doors.list
      rows = L.doors.rows
    elseif L and here and L.set[here] then
      local idx = label_of()
      local entries = {}
      for num in pairs(L.set) do
        for _, e in ipairs(neighbours(rooms[num])) do
          local nr = rooms[e.to]
          if nr and not L.set[e.to] then
            entries[#entries + 1] = { from = num, dir = e.dir, to = e.to, label = idx[e.to] or area_of(nr) }
          end
        end
      end
      table.sort(entries, function(a, b)
        if a.label ~= b.label then return a.label < b.label end
        if a.from ~= b.from then return a.from < b.from end
        return a.dir < b.dir
      end)
      for _, e in ipairs(entries) do
        doorlist[#doorlist + 1] = e
        rows[#rows + 1] = string.format("%s\t%s %s\t%s", e.label:sub(1, 16), name_of(e.from):sub(1, 14), e.dir, name_of(e.to):sub(1, 16))
      end
      L.doors = { gen = HL.names_gen, list = doorlist, rows = rows }
    end
    scrye.setState(P .. "doorlist", #rows > 0 and table.concat(rows, "\n") or "(no way off this map is known)\t\t")
    HL.dr.table("doorlist")
  end
end

-- The Find tab: the rooms 'mapk find' matched, with the map each is on; a click walks there.
refresh_findlist = function(maps)
  maps = maps or sorted_maps()
  local nums = {}
  for num in pairs(find_hits) do if rooms[num] then nums[#nums + 1] = num end end
  table.sort(nums, function(a, b)
    local na, nb = name_of(a):lower(), name_of(b):lower()
    if na ~= nb then return na < nb end
    return a < b
  end)
  local rows = {}
  findlist_nums = {}
  for i, num in ipairs(nums) do
    if i > 60 then rows[#rows + 1] = string.format("... and %d more\t\t", #nums - 60) break end
    local lbl = ""
    for _, m in ipairs(maps) do if m.set[num] then lbl = m.label break end end
    findlist_nums[#findlist_nums + 1] = num
    rows[#rows + 1] = string.format("%d %s\t%s\t%s", num, name_of(num):sub(1, 20), lbl, num == here and "here" or "")
  end
  scrye.setState(P .. "findlist", #rows > 0 and table.concat(rows, "\n")
    or (find_text == "" and "(type part of a room name above)\t\t" or ("(nothing named like '" .. find_text .. "')\t\t")))
  HL.dr.table("findlist")
  scrye.setState(P .. "findhint", HL.gap_for
    and string.format("the gap to %s: rooms to work from - click one to walk there ('mapk find' clears)", HL.gap_for)
    or find_text == "" and "find rooms by name - click one to walk there"
    or string.format("%d room(s) named like '%s' - lit on the map", #nums, find_text))
end

-- The Favs tab: every favourite room in the order saved, with the map it is on now ('> '
-- marks the one you stand in). A room the store no longer has (a forget, a wipe) is
-- pruned from the saved list.
-- The Places tab: every bookmark, with the map its room is on now. A place whose room
-- the store no longer has (a forget, a wipe) is dropped, like a favourite.
refresh_placelist = function(maps)
  maps = maps or sorted_maps()
  local rows, keep = {}, {}
  placelist_idx = {}
  for _, pl in ipairs(places) do
    if rooms[pl.num] then
      keep[#keep + 1] = pl
      local lbl = ""
      for _, m in ipairs(maps) do if m.set[pl.num] then lbl = m.label break end end
      placelist_idx[#placelist_idx + 1] = #keep
      rows[#rows + 1] = string.format("%s\t%d %s\t%s", pl.name, pl.num, name_of(pl.num):sub(1, 18), lbl)
    else
      dirty = true
    end
  end
  places = keep
  scrye.setState(P .. "placelist", #rows > 0 and table.concat(rows, "\n") or "(none yet - name the room you stand in above)\t\t")
  HL.dr.table("placelist")
end

refresh_favlist = function(maps)
  maps = maps or sorted_maps()
  local rows, keep = {}, {}
  favlist_nums = {}
  for _, num in ipairs(favs) do
    if rooms[num] then
      keep[#keep + 1] = num
      local lbl = ""
      for _, m in ipairs(maps) do if m.set[num] then lbl = m.label break end end
      favlist_nums[#favlist_nums + 1] = num
      rows[#rows + 1] = string.format("%s\t%s%d %s\t%s", HL.favnames[num] or "", num == here and "> " or "",
                                      num, name_of(num):sub(1, 22), lbl)
    else
      dirty = true                 -- a favourite of a forgotten room: quietly let it go
      HL.favnames[num] = nil       -- and its name with it
    end
  end
  favs = keep
  -- the name box: which favourite it names, and its name in the box - filled only when
  -- that favourite changes, so a redraw never wipes what you are typing
  do
    local t = HL.favname_target()
    scrye.setState(P .. "favnamehint", t and ("name for " .. t .. " " .. name_of(t):sub(1, 22) .. ":")
      or (#keep > 0 and "to name one: right-click it, Name..." or ""))
    if t ~= HL.favname_box_for then
      HL.favname_box_for = t
      scrye.setState(P .. "favnamebox", t and HL.favnames[t] or "")
    end
  end
  scrye.setState(P .. "favlist", table.concat(rows, "\n"))
  HL.dr.table("favlist")
  scrye.setState(P .. "favhint",
    #rows == 0 and "no favourites yet - stand in a room and press the button, or right-click one"
    or string.format("%d of %d saved - click one to walk there", #rows, FAV_CAP))
end

-- ---------- the quiet case ----------
-- Saying nothing when nothing arrives is the one thing this must not do:
-- "GMCP is off", "the world has GMCP off" and "you have not moved yet" all
-- look identical from here, and only the last one is fine.
local function check_quiet()
  quiet_timer = nil
  if msgs > 0 or warned then return end
  warned = true
  note("no room number in " .. QUIET_SECS .. "s. This plugin is for 3Kingdoms and needs MIP (BAH frames).")
  note("  '.mip fields' lists the frames that have arrived. On 3Scapes, use 3S Map instead.")
  note("  A room is named when you ENTER it,")
  note("  so if you have not moved since connecting, walk one room and this will clear.")
end

local function arm_quiet_check()
  if quiet_timer then scrye.cancel(quiet_timer) end
  msgs = 0
  warned = false
  walk_stop(nil)    -- a walk cannot survive the connection it was walking on
  here = nil        -- a reconnect is not a step: never pair a move across it
  moves = {}
  quiet_timer = scrye.after(QUIET_SECS, check_quiet)
end

-- ---------- lifecycle ----------
-- The chaos-sea contract, shared with the shipped 3s-map: while another plugin holds the
-- map, its moves are not mapped. Transient by design -- never persisted, released by whoever
-- took it. Source-agnostic, so 3s-chaossea and 3s-chaossea-gmcp both work without either
-- being named here.
scrye.on("map.hold", function(data, _, source)
  local ok, t = pcall(scrye.json.decode, data)
  local on = ok and type(t) == "table" and t.on == true
  local who = tostring(source or "?")
  if on and not held_by then
    held_by = who
    here = nil ; moves = {}
    walk_stop("walk stopped - mapping held by " .. who)
    note("mapping held by " .. who .. " - their moves will not be mapped")
  elseif not on and held_by then
    held_by = nil
    here = nil ; moves = {}     -- the first room back is a fresh start, not a step
    note("mapping resumed (" .. who .. " released the hold)")
  end
end)

-- The request half of the contract. Another plugin asks; the walker answers with the same
-- machinery, the same caution and the same narration a typed 'mapk go' gets - a requested
-- walk is a walk, and everything that stops one stops this one. The requester hears the
-- outcome as exactly one of map.walk.arrived / map.walk.stopped.
--
-- 'map.goto' takes { num = <room> } or { area = "<name>" }; area means the NEAREST known
-- room whose area matches (case-insensitive substring, like every other lookup here). A
-- request that cannot be served emits map.walk.stopped with the reason, so a requester
-- never has to parse our chat to learn its walk is not coming.
local function refuse_goto(reason)
  note("map.goto refused - " .. reason)
  scrye.emit("map.walk.stopped", scrye.json.encode({ reason = reason }))
end

scrye.on("map.goto", function(data, _, source)
  local ok, t = pcall(scrye.json.decode, data)
  if not ok or type(t) ~= "table" then refuse_goto("unreadable request") ; return end
  if held_by then refuse_goto("mapping is held by " .. held_by) ; return end
  if not here then refuse_goto("we are not anywhere yet") ; return end
  if walk then refuse_goto("already walking - map.stop first") ; return end
  local who = tostring(source or "?")
  local num = tonumber(t.num)
  if num then
    if num == here then scrye.emit("map.walk.arrived", scrye.json.encode({ num = here })) ; return end
    if not rooms[num] then refuse_goto("room " .. num .. " is not in the store") ; return end
    local steps, why = bfs(here, function(at) return at == num end)
    if not steps then refuse_goto("no known route to " .. num .. (why and (" - " .. why) or "")) ; return end
    walk_begin(steps, string.format("%d %s (for %s)", num, name_of(num), who))
    return
  end
  local want = tostring(t.area or "")
  if want == "" then refuse_goto("no num and no area in the request") ; return end
  local lw = want:lower()
  local function in_area(_, r) return area_of(r):lower():find(lw, 1, true) ~= nil end
  if in_area(here, rooms[here]) then
    scrye.emit("map.walk.arrived", scrye.json.encode({ num = here }))
    return
  end
  local steps, why = bfs(here, in_area)
  if not steps then refuse_goto("no known route into '" .. want .. "'" .. (why and (" - " .. why) or "")) ; return end
  local d = steps[#steps].to
  walk_begin(steps, string.format("%d %s [%s] (for %s)", d, name_of(d), area_of(rooms[d]), who))
end)

scrye.on("map.stop", function()
  if walk then walk_stop("walk stopped (map.stop)") end
end)

-- 'map.query.area' { area = "<name>" }: hand over everything known about an area, as
-- 'map.area.rooms' { area, rooms = [ { num, name, area, exits = {dir=dest} } ] }. This is
-- how the farmer knows what "explored" means without a second map: its fence is the rooms
-- somebody actually stood in, and this store is the record of that - including every
-- earlier session, which the farmer's own eyes cannot have seen. Exits are handed over
-- RESOLVED (walked beats told, like everything here); an unexplored exit has no
-- destination to hand over and is simply absent. Always answers, even with an empty list -
-- a requester left hanging cannot tell silence from absence.
scrye.on("map.query.area", function(data)
  local ok, t = pcall(scrye.json.decode, data)
  if not ok or type(t) ~= "table" then return end
  local want = tostring(t.area or "")
  if want == "" then return end
  local lw = want:lower()
  local out = {}
  for num, r in pairs(rooms) do
    if area_of(r):lower():find(lw, 1, true) then
      local ex = {}
      for _, e in ipairs(neighbours(r)) do ex[e.dir] = not e.guess and e.to or 0 end
      for dir in pairs(r.exits or {}) do if not ex[dir] and HL.back_of(r, dir) then ex[dir] = 0 end end
      -- The shifting marks ride along (only when there are any): the farmer fences the
      -- same way the layout does - a link INTO a room whose way back is shifting is no
      -- patrol link - and it cannot know that from exits alone. The car's own 's' is
      -- already absent above; this is what keeps the LOBBY's 'n' from leading into it.
      out[#out + 1] = { num = num, name = r.name, area = r.area, exits = ex,
                        shift = (r.shift and next(r.shift) ~= nil) and r.shift or nil }
    end
  end
  scrye.emit("map.area.rooms", scrye.json.encode({ area = want, rooms = out }))
end)

scrye.onGmcp(ROOM_PKG, on_room_info)

-- The one extra package this variant reads. The mapper never fights; an explore that kept
-- walking while something beat on you is how you die in an aggro area, so a combat round
-- starting ends the sweep. Combat ending does not restart it - nothing here ever resumes
-- on its own.
-- A walk you ASKED for is the other way round (1.17.0, Joakim, 27 Oct): you are going
-- somewhere on purpose, and standing still in the room where something attacked you is
-- the worst place to be - walking on is how you get out of it. So a requested walk keeps
-- going through a fight, says so once, and copes with wimpy dragging you off the route
-- (see walk_arrived). 'mapk stop' still stops it, and so does anything else that would.
scrye.onGmcp("Char.Combat", function(json)
  local ok, c = pcall(scrye.json.decode, json)
  if not ok or type(c) ~= "table" then return end
  -- Attacker AND live rounds: on GMCP alone (MIP coexists on 3Scapes - verified 29 Aug -
  -- but a no-MIP character has only this feed) the fight END is unreliable - a terminal
  -- may keep the attacker's name with the rounds zeroed, or never come at all. A zombie
  -- report must not stop a sweep,
  -- and a missing terminal must not leave `fighting` blocking every future
  -- 'mapk explore all'; the shelf-life tick below clears the silence case.
  local active = tostring(c.attacker or "") ~= "" and (tonumber(c.rounds) or 0) > 0
  fighting = active
  if active then cc_at = now end
  if active and (walk or exploring) then
    if exploring then
      if walk then
        walk_stop("combat - stopped")   -- takes the explore down with it (see walk_stop)
      else
        explore_end("combat")
      end
    elseif not walk.fought then
      walk.fought = true
      note("something is attacking you - still walking ('mapk stop' stops the walk)")
    end
  end
end)

-- Wimpy: "Your legs run away with you east". The arrival that follows is the retreat, not
-- whatever move sits at the head of the queue - pairing the two would write a link from
-- the walker's direction to the room wimpy fled into. Drop the queue so the retreat pairs
-- with nothing and teaches nothing; a walk in progress re-plans from where it lands.
scrye.addTrigger{ pattern = [[^Your legs run away with you (\w+)]], regex = true, run = function()
  moves = {}
  if walk then walk.fled = true end
end }

-- "You cannot go <dir>." - the server's own word that a step did nothing. During a probe
-- that is a blocked exit, found in a second instead of the watchdog's ten; during a
-- requested walk it is the walk failing, and it stops now rather than in ten seconds.
scrye.addTrigger{ pattern = "^You cannot go ", regex = true, run = function()
  prune_moves() ; table.remove(moves, 1)
  if walk and walk.probe then probe_blocked("'You cannot go'")
  elseif HL.guess_shut("'You cannot go'") then return
  elseif walk and walk.settling then return       -- a step sent before a retreat, refused after it
  elseif walk and HL.in_flight() > 1 then
    -- the refused step had more of a fast walk behind it, sent from here: let them land
    HL.stop_after_burst(string.format("'You cannot go' - step %d ('%s') was refused; the route is out of date.",
                                      walk.idx, walk.steps[walk.idx] and walk.steps[walk.idx].dir or "?"))
  elseif walk then walk_stop("'You cannot go' - the route is out of date. Walk stopped where you stand.") end
end }
scrye.onCommand(on_command)
scrye.onConnect(arm_quiet_check)
scrye.onDisconnect(function()
  HL.map_feed, HL.draw_owed = false, false
  if HL.owed_timer then scrye.cancel(HL.owed_timer) ; HL.owed_timer = nil end
  walk_stop(nil) ; save(true)
end)
-- The idle guard: stop what we are driving and stay stopped. A walk that
-- silently resumes because you typed 'look' is the surprise the guard exists
-- to prevent.
scrye.onIdle(function() walk_stop("idle guard - walk stopped (it will NOT resume on its own)") end)

talking = scrye.store.get("talking") ~= "0"
explore_hp = tonumber(scrye.store.get("explore_hp")) or explore_hp
drawing = scrye.store.get("drawing") ~= "0"
all_sections = scrye.store.get("sections") == "all"
HL.assume = scrye.store.get("assume") ~= "0"
HL.fast = scrye.store.get("fast") ~= "0"
HL.R.on = scrye.store.get("rating") ~= "0"
HL.view3d = HL.has3d and scrye.store.get("view3d") == "1"
do
  local zi = math.floor(tonumber(scrye.store.get("zoom")) or HL.ZOOM_DEFAULT)
  if HL.ZOOMS[zi] then HL.zoom = zi ; HL.view_size(HL.ZOOMS[zi][1], HL.ZOOMS[zi][2]) end
end
HL.fast_n = math.max(1, math.min(HL.FAST_MAX, math.floor(tonumber(scrye.store.get("fast_n")) or HL.fast_n)))
HL.tools_label()
load()

-- One clock, one second. The move queue's TTL (MOVE_TTL) reads this clock, and when it
-- advanced only on the flush tick it was 15 s coarse: a move typed just before a flush
-- was pruned almost at once, its Room.Info paired with nothing, and the walked link went
-- unlearned - rare, invisible, and exactly the kind of hole a laggy night opens. The
-- flush still runs every FLUSH_SECS; it just rides the finer clock.
flush_timer = scrye.every(1, function()
  now = now + 1
  if now % FLUSH_SECS == 0 then save()
  else
    -- another character on this world saved: its rooms appear here now, not at next login
    local added, dropped, changed = HL.sync_in()
    if added + dropped > 0 or changed then draw() end
  end
  if fighting and (now - cc_at) >= 8 then fighting = false end
  if exploring then
    local low = under_hp_floor()
    if low then
      if walk then walk_stop(low .. " - stopped")   -- takes the explore down with it
      else explore_end(low) end
    end
  end
end)

draw()
note(string.format("phase 1 loaded - %d room(s) known. 'mapk' for status, 'mapk help' for the rest.", known))
arm_quiet_check()
