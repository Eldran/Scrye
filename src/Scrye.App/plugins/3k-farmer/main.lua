-- Farmer 3K - Farmer 3K for 3Kingdoms.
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

  -- ---- the Farmer's own part ----
  -- Rooms come from Map 3K (map.room), never straight from the feed: MIP names no area, and
  -- the area - the fence a patrol stays inside - is something only the map knows.
  k3.no_rooms = true
  local function say(s) host.print("[farmk] " .. s) end
  local rooms, mapped, asked = 0, false, false
  host.on("map.room", function() mapped = true end)
  host.onGmcp("Mip.Room", function()
    -- HAA is off after the client's handshake. A room has just been named, so the handshake
    -- is done: turn it on, once per login.
    if not asked then asked = true ; host.send("3klient HAA on") end
    rooms = rooms + 1
    if rooms == 3 and not mapped then
      say("Map 3K is not telling me where we are - the Farmer needs it: turn on Map 3K in the plugin manager")
    end
  end)
  host.onConnect(function() asked = false ; rooms = 0 end)
  -- a second login on the same connection sends the handshake again
  host.onCommand(function(cmd) if tostring(cmd):lower():match("^3klient haa off") then asked = false end end)
  k3.on_bare = function()
    say("eight rooms and nothing has said what is in them, so nothing will be fought.")
    say("  The MUD has sent no HAA frames. The =M= and =P= display markers work instead, if you turn them on.")
  end
end

-- 3k-farmer — the area farming bot's chassis (docs/Plan-Map-Farmer.md, phase 2).
--
-- Phase 2 built the FEET: lock to the area you are standing in, patrol its explored rooms
-- one confirmed step at a time, and stop for everything a walk would stop for. Phase 3
-- adds the FISTS, ported from the chaos-sea bot's proven loop and adapted: the target is
-- whatever monster Room.Contents says is in the room, minus the area's excludes and minus
-- anything belonging to the party (which is how your own guards are protected - put your
-- own name on the party list and "A warband in service to <you>" stops being a target).
-- A player in the room who is not party means hands off everything and walk on. Kill
-- timing reads the client's own combat state (enemy.name), not delays guessed from text.
-- Phase B (Plan-Map-Farmer-Round2, 2 Sep) gave it EYES: the server's line-of-sight grid
-- (Room.Map) names, through the farmer's own graph, which fenced rooms hold monsters and
-- which hold players, and the patrol goes where the mobs are and not where the people
-- are; the mapper's map.room feed closes the arrival race; 'farmk after' loots; and the
-- HUD says what it is doing and why.
--
-- Three design decisions carried in from the plan:
--
--   * ITS OWN EYES. It builds a featherweight graph of its own from Room.Info - the same
--     feed arrives at every plugin for free - because plugin stores are private and it
--     cannot read the mapper's. A room enters the graph only when you STAND in it, which
--     makes the graph the record of what has actually been explored.
--
--   * ITS OWN FEET, VERIFIED BY NUMBER. One step at a time, and the arrival must be the
--     room number the graph promised. Outside the Sea of Chaos every room has an identity,
--     so there is no dead reckoning and nothing to drift: a step either lands where the
--     graph said or the patrol stops and says so.
--
--   * THE FENCE IS THE GRAPH. The patrol only ever takes an exit whose destination is a
--     room it has stood in, in the locked area. Explore first, then farmk - the workflow is
--     the boundary. Locking to 'Unknown' is refused outright: that label names every
--     stretch of connective realm on the MUD, not a place.
--
-- What stops the patrol, and stays stopped: a move you typed, an arrival nothing ordered
-- (a wimpy, a teleport, anything that moved us), a step that lands in the wrong room, a
-- step that never lands, 'farmk stop'. What merely PAUSES it: combat - fighting is this
-- bot's eventual job, so a fight is waited out (phase 3 will join in), and the patrol
-- resumes when Char.Combat says it is over. That resume is the one deliberate exception to
-- "nothing resumes on its own", and it exists because a farmer in an aggro area that
-- retired at the first bite would never farmk anything.

local DIRS = { n = "s", s = "n", e = "w", w = "e", ne = "sw", sw = "ne", nw = "se",
               se = "nw", u = "d", d = "u",
               north = "south", south = "north", east = "west", west = "east",
               up = "down", down = "up" }

local G = {}              -- graph: num -> { area, name, exits = {dir->dest}, last }
local S = {               -- the run
  on = false,             -- patrolling
  paused = false,         -- 'farmk pause' - the hand brake, distinct from combat
  lock = nil,             -- area name locked at start
  fighting = false,       -- Char.Combat says so
  step = nil,             -- { dir, to, at } - the one outstanding step
  visited = 0,            -- rooms stepped into this run (panel)
  timer = nil,            -- the pending pace timer, so stop can cancel it
  due = false,            -- that timer is the next patrol STEP (schedule_step): at pace 0
                          -- the room's prompt takes it early
  route = nil,            -- the rooms of the leg being walked, for the map to light
  started = 0,            -- clock stamp when this patrol began (session counter)
  ended = nil,            -- final length of the LAST patrol, frozen at stop
  seek = nil,             -- 'farmk seek <name>' (1.9.0): the player looked for - lowercase,
                          -- matched as whole words in Room.Contents' player names. While
                          -- set, the patrol is a search: it fights nothing and stops on them
  queue = nil,            -- a search's burst: the steps sent after S.step, landing in order
  adrift = 0,             -- burst steps still in flight after one was refused: arrivals
                          -- they cause are expected, not "something moved us"
  adrift_at = 0,
  found = nil,            -- { num, name }: the player was seen with a burst still in flight;
                          -- the search walks back there once the burst has landed
  recheck = nil,          -- the room walked back to: its Contents says whether they are
                          -- still there (found) or have moved on (search on)
}
local MAX_BREATH = 30     -- the longest after-kill delay 'farmk delay' takes, in seconds
local C = {               -- knobs (persisted)
  pace = 0,               -- seconds between arrival and the next step; 0 = fast: step as
                          -- soon as the room has shown (its prompt) - 1.8.0
  timeout = 10,           -- seconds a step may stay unanswered
  breath = 2,             -- seconds after a killing blow, so YOUR looting triggers go first ('farmk delay')
  rest_below = 0,         -- Seid floor; 0 = off
  rest_secs = 30,         -- how long to sit when below it
  hp_start = 50,          -- HP% floor for STARTING a fight or a step; 0 = off
  hp_panic = 0,           -- HP% under which a fight is abandoned outright; 0 = off
  hp_resume = 0,          -- HP% a rest waits for before the patrol goes on; 0 = hp_start
  sp_start = 0,           -- SP% floor (char.vitals.sp/maxsp), like hp_start; 0 = off
  sp_resume = 0,          -- SP% a rest waits for; 0 = sp_start
  panic_cmd = "",         -- one command sent at the panic floor ("flee", "wimpy"...); "" = none
  hunt_wait = 8,          -- seconds a 'kill' may go unanswered before the name is given up
  after = {},             -- commands sent, in order, after each killing blow's breath
                          -- ("get all from corpse", "skin corpse"...); 'farmk after add|del'
  limit_secs = 0,         -- run limit: stop after this long (0 = none) - session only
  limit_kills = 0,        -- ...or after this many kills (0 = none) - session only
  seek_burst = 3,         -- steps a search sends at once (1.9.0); 1 = one at a time
}
-- THE PARTY, from the game's own `members` (Joakim, 30 Dec 2026):
--    Name        Guild       [  HP/ MAX] [  SP/ MAX] GLV LVL +XP% Role I
--   *Goran       Viking      [8832/9310] [4885/  84] 321 150   0% Norm
--                      Seid: [14777/14815] Vig: [13582/13585]
-- Sent only when it matters - a player who is not known stands between us and a fight - and at
-- most once a minute (five when the last answer named nobody). Every plugin sees every line,
-- also one another plugin hides, so a list one of them asked for, or you typed, serves all.
-- The names are on top of the ones put in by hand and are not kept over a login. A player is
-- matched by whole words ("Jarl of Ein, Walker hinn Hersir"), a creature only by its master:
-- "A nightmare of Goran" is a mob like any other.
local MEM = { cmd = "", on = true, list = {}, at = nil, read = nil, changed = function() end }
do
  local function finish()
    local r = MEM.read
    if not r then return end
    if r.timer then scrye.cancel(r.timer) end
    MEM.read, MEM.at, MEM.list = nil, os.time(), r.got
    MEM.changed()
    if r.after then r.after() end
  end
  local function wait(secs)
    local r = MEM.read
    if r.timer then scrye.cancel(r.timer) end
    r.timer = scrye.after(secs, function() if MEM.read == r then r.timer = nil ; finish() end end)
  end
  function MEM.ask(after)
    if MEM.read then return end
    MEM.read = { got = {}, ours = true, after = after }
    wait(3)
    scrye.send(MEM.cmd)
  end
  function MEM.due()
    return MEM.on and MEM.cmd ~= "" and not MEM.read
       and (not MEM.at or os.time() - MEM.at >= (#MEM.list > 0 and 60 or 300))
  end
  function MEM.has(name, creature)
    local words = " " .. tostring(name or ""):lower():gsub("[^%w'%-]+", " ") .. " "
    for _, m in ipairs(MEM.list) do
      local w = " " .. m:lower() .. " "
      if creature then
        if words:find(" in service to" .. w, 1, true) or words:find(" under the control of" .. w, 1, true) then return true end
      elseif words:find(w, 1, true) then return true end
    end
    return false
  end
  -- false hides the line: ours to ask for, nobody's to read
  function MEM.line(line)
    local r = MEM.read
    line = tostring(line or "")
    if line:find("^[>%s]*Name%s+Guild%s+%[") then
      if not r then r = { got = {} } ; MEM.read = r end
      r.on = true
      wait(0.75)
    elseif not (r and r.on) then return
    elseif line:find("^%s*>?%s*$") then return finish()
    else
      local name = line:match("^[* ](%a[%w'%-]*)%s+.-%[%s*%-?%d+/")
      if name then r.got[#r.got + 1] = name end
      wait(0.75)
    end
    if r.ours then return false end
  end
  scrye.onLine(MEM.line)
  scrye.onConnect(function() MEM.list, MEM.at, MEM.read = {}, nil, nil end)
end

local X = {}              -- excludes: area -> { "name fragment", ... } (persisted)
local AV = {}             -- avoid (1.14.0): area -> { [monster key] = true }, the monsters
                          -- tagged 'avoid' in the 3S Compendium ('mdb tag <name> = avoid').
                          -- Not the farmer's and not stored: asked for at every start
                          -- (event mdb.query.tagged) and told on every change (mdb.tagged).
                          -- Without the compendium nobody answers and it stays empty.
local PT = {}             -- party: real player names (lowercase fragments) who are not
                          -- strangers - their presence does not park the fists (persisted)
local PF = {}             -- prefer: area -> { "name fragment", ... } in order - the mob to
                          -- attack first when several are in the room (persisted, shared)
local SP = { areas = {} } -- spawns: area -> { "name", ... } - mobs a kill can bring out in the room
                          -- (Idavallen: an Einherjer dies, a Valkyrie may appear). No list
                          -- ever names them, so the patrol tries each once the room is
                          -- clear, before it walks on (Joakim, 28 Dec 2026; persisted, shared)
local AL = {}             -- always: mob name fragments attacked even with a stranger in the
                          -- room - the aggro ones that will not let you walk on (persisted, shared)
local RT = { on = false, areas = {}, idle = 300, kills = 0 }   -- area rotation ('farmk rota'): after a
                          -- full circuit with no kill for `idle` seconds, travel to the next
                          -- area in the list and farmk there (persisted, private).
                          -- `kills` > 0 (1.13.0, 'farmk rota kills <n>') also moves on once
                          -- the patrol has made that many kills in the area, empty or not
local last_kill_at = 0    -- clock stamp of the last killing blow this run
local TALLY = { kills = 0, first = nil, last = nil, by = {} }   -- every killing blow seen
-- Char.XP (23 Sep 2026, after Core subscribed to it): { xp, per_hour, gain30, to_spend,
-- to_next, maxed, eta_secs, modifier }. The server's own rate (per_hour, gain30 over the
-- last 30 minutes) is shown as it comes; the run's gain is xp now minus xp when the patrol
-- started (or when the farmer first saw the feed, off patrol).
local XP = { seen = false, xp = 0, per_hour = 0, gain30 = 0, base = nil, run0 = nil, run1 = nil,
             fight0 = nil }   -- fight0: xp when the current fight began (the kill log's XP column)
local KILL_PAIR = 3       -- clock ticks (seconds) a kill's text line and its Room.Death may lie apart
local ME = ""             -- your character's name, learned by pairing the two (store 'me')
local RECENT = {}         -- late kill reports awaiting their pair: { src, key, at, killer, raw, kl, ours, you }
-- Killers whose kills are YOURS (Joakim, 23 Sep 2026: "make the hird kills count as
-- mine"): your hird fights as "Hirdmadr" in Room.Death. Lower-case names; 'farmk mine'
-- edits the list, stored per character ('mine'), default the hird.
local MINE_DEFAULT = { "hirdmadr" }
local MINE = {}
                          -- since load or 'farmk log clear', yours and your party's, patrolling
                          -- or not - the counter that keeps counting when someone else's bot
                          -- is leading (22 Sep); `by` = killer -> kills ("you" for yours)
local NL = {}             -- no-loot: area -> { "name fragment", ... } - mobs whose corpses
                          -- get none of the after-kill commands (persisted with the graph)
local NV = {}             -- the never-list: mob names never attacked ANYWHERE (persisted).
local RR = {}             -- room rules: num -> "avoid" (never enter) | "pass" (walk through,
                          -- never fight there). Set from the map's right-click menu or
                          -- 'farmk room <n> avoid|pass|-'. Persisted with the graph (shared).
                          -- This is where guild followers go - a warband and its cousins
                          -- are mob-typed, follow you across every area, and drift into
                          -- the room a round behind you, changing Room.Contents when they
                          -- do. Per-area excludes cannot cover something that goes
                          -- everywhere you go; this list can.
local B = {               -- the current room's population and the fight (never persisted)
  mobs = {},              -- monster full names, from Room.Contents, freshest wins
  count = {},             -- name -> how many of it Room.Contents listed
  los = nil,              -- what the last Room.Map showed: { mobs = {num=true}, players = {num=true} }
  player = false,         -- a non-party player is here: hands off, walk on
  seen = false,           -- Room.Contents has spoken for this room (absence proves nothing)
  parked = false,         -- the player-present note was said for this population
  parking = false,        -- the run limit was reached: walking to the rest room to stop there
  hunting = false,        -- committed to clearing this room before patrolling on
  target = nil,           -- { name, kw } of the mob last attacked
  tries = {},             -- spawns still to try in this room (see SP), refilled by every kill
  foes = {},              -- bare names Char.Combat has named since the hunt opened
  hunt_at = 0,            -- clock stamp of the last 'kill' sent (times the fight)
  live_at = 0,            -- last sign of life in the hunt: the 'kill' sent, or a fight ending
  breath_until = 0,       -- when the after-kill delay armed last runs out: waiting on purpose
  engaged = false,        -- the last 'kill' became a fight (Char.Combat went active)
  skip = {},              -- names given up on in THIS room: a 'kill' nothing answered
  kwidx = {},             -- name -> which keyword candidate is being tried
  kills = 0,
  resting = false,
  rest_until = 0,
  retreat = nil,          -- the rest room the patrol is walking to before it rests there
}
local KL = {}             -- the kill log, per place: place -> name -> { kills, secs, timed, xp }
                          -- (a place is the area, and its floor when the room names one - 1.5.0)
                          -- (persisted in the private store; 'farmk log clear' empties it)
local SKL = {}            -- the same log for THIS session only (since Scrye loaded the plugin,
                          -- like the tally) - never persisted (1.6.0)
local KLV = "all"         -- which log the panel shows: "all" (all time) or "session" (persisted)
local kl_rows = {}        -- panel row index -> name, for the log table
-- The log's rows are sorted and formatted only when the log changed (1.14.2). draw() runs on
-- every Char.Combat round, and with a long log - 1,500 names in one place - sorting it there
-- cost 4 ms a round (.profile, 25 Nov 2026). Every write to KL / SKL bumps KLGEN; the rows
-- are rebuilt when it, the place or the view differs from what they were built for.
local KLGEN = 0
local KL_SHOW = 50        -- the panel lists this many, most killed first; 'farmk log' prints them all (1.15.0)
local kl_built = { key = nil, rows = "", place = "" }
local T = {               -- travel ('farmk go', phase 4 - never persisted)
  going = nil,            -- the area we asked the mapper to walk us to
  quiet = nil,            -- the nobody-answered timer, cancelled by any walk event
}
local here = nil          -- num of the room we are standing in (tracked even when off)
local now = 1            -- starts at ONE: stamp 0 is reserved for "not visited this run",
                         -- so the room you log in to (stamped before the first clock tick)
                         -- still counts as visited
local P = "plugin.3k-farmer."
-- World-truth - the explored graph, the excludes, the party, the never-list - lives in the
-- MUD-shared store (scrye.shared, API 1.14) when the host offers one, so every character on
-- this MUD farms off the same knowledge: explore on one, farmk on another, and 'farmk never
-- warband' said once protects them all. Character-ish knobs (pace, the Seid rest floor)
-- stay in scrye.store. On an older host WORLD degrades to the private store.
local WORLD = scrye.shared or scrye.store
local draw                -- defined with the panel
local farm_cmd            -- the command dispatcher ('farmk ...'), defined with the aliases

local function note(s) scrye.print("[farmk] " .. s) end

-- ---------- persistence ----------
local dirty = false
-- The two big ones are written only when THEY changed (1.16.0). save() used to encode the
-- whole graph (560 KB for 4,600 rooms) and the whole kill log (220 KB) every time anything
-- at all was dirty - and walking into a room made it dirty, because the room's visit
-- stamp had moved. That stamp is this session's clock; load() has always thrown the saved
-- one away. So thirty seconds of walking cost a megabyte file rewritten to store a number
-- nobody reads (measured on Joakim's data, 13 Dec 2026). The stamp is no longer saved, the
-- graph goes out when a room or a link in it changed (graph_dirty), and the log when a
-- kill was written to it (KLGEN moved on from kl_saved).
local graph_dirty = false
local kl_saved = 0
-- ONE MAP (1.16.0). The Farmer used to keep its own saved copy of every room - 4,644 of the
-- map plugin's 4,645 on Joakim's MUD, a second megabyte on disk, and behind the map by every
-- link the mapper had walked since (424 rooms). It only ever needs the area it is working
-- in, and it has asked the map plugin for exactly that at every start since 1.3.0. So when
-- the map plugin is there - the moment it is first heard this session - the saved copy is
-- dropped and never written again: G becomes this session's working copy, filled by the
-- mapper (an area the first time you stand in it, and again at every start) and by the
-- rooms as you walk them. With no map plugin loaded nothing changes: the Farmer learns by
-- walking and keeps its own graph, as before.
local MAP = { heard = false,   -- the map plugin has spoken this session
              seeded = false,  -- G was read from the saved copy at load
              asked = {},      -- areas already asked for this session
              quiet = false }  -- the answer now arriving was not asked for by a command
local HANDED_OVER = '{"rooms":[],"by":"3k-map"}'   -- what the saved copy is replaced with
local function save()
  if not dirty then return end
  dirty = false
  if graph_dirty and MAP.heard then graph_dirty = false end   -- the map plugin keeps the map
  if graph_dirty then
    graph_dirty = false
    local rooms = {}
    for num, r in pairs(G) do
      rooms[#rooms + 1] = { num = num, area = r.area, name = r.name, exits = r.exits, shift = r.shift }
    end
    WORLD.set("graph", scrye.json.encode({ rooms = rooms }))
  end
  WORLD.set("excludes", scrye.json.encode(X))
  WORLD.set("party", scrye.json.encode(PT))
  WORLD.set("never", scrye.json.encode(NV))
  do
    local rules = {}
    for num, rule in pairs(RR) do rules[#rules + 1] = { num = num, rule = rule } end
    WORLD.set("roomrules", scrye.json.encode(rules))
  end
  scrye.store.set("pace", tostring(C.pace))
  scrye.store.set("seek_burst", tostring(C.seek_burst))
  scrye.store.set("breath", tostring(C.breath))
  scrye.store.set("rest", C.rest_below .. " " .. C.rest_secs)
  scrye.store.set("hp", C.hp_start .. " " .. C.hp_panic .. " " .. C.hp_resume)
  scrye.store.set("sp", C.sp_start .. " " .. C.sp_resume)
  scrye.store.set("panic_cmd", C.panic_cmd)
  scrye.store.set("after_cmd", table.concat(C.after, "\n"))
  WORLD.set("noloot", scrye.json.encode(NL))
  WORLD.set("prefer", scrye.json.encode(PF))
  WORLD.set("spawns", scrye.json.encode(SP.areas))
  WORLD.set("always", scrye.json.encode(AL))
  scrye.store.set("rota", scrye.json.encode(RT))
  if KLGEN ~= kl_saved then
    kl_saved = KLGEN
    local log = {}
    for place, t in pairs(KL) do
      for name, e in pairs(t) do
        log[#log + 1] = { place = place, name = name, kills = e.kills, secs = e.secs, timed = e.timed, xp = e.xp }
      end
    end
    scrye.store.set("killlog", scrye.json.encode(log))
  end
  scrye.store.set("klview", KLV)
end

local function load()
  -- One-time migration: data saved before scrye.shared existed sits in the private store.
  -- Adopt anything the shared store does not have yet; the private copies stay as backups
  -- (nothing writes them again).
  if scrye.shared then
    for _, key in ipairs({ "graph", "excludes", "party", "never" }) do
      if scrye.shared.get(key) == nil then
        local old = scrye.store.get(key)
        if old ~= nil then scrye.shared.set(key, old) end
      end
    end
  end
  local ok, data = pcall(scrye.json.decode, WORLD.get("graph") or "")
  if ok and type(data) == "table" and type(data.rooms) == "table" then
    for _, r in ipairs(data.rooms) do
      local num = tonumber(r.num)
      if num then
        -- last = 0, NEVER the saved stamp. The clock is session-local (it starts at zero
        -- every load), so a saved stamp is meaningless here - and loading it was a live
        -- bug: last session's rooms came back stamped in the hundreds, this session's
        -- walking stamped rooms near zero, and "smallest stamp first" then orbited only
        -- the rooms touched this session, forever. A loaded room has not been visited
        -- THIS run, and zero says exactly that.
        MAP.seeded = true
        G[num] = { area = tostring(r.area or ""), name = tostring(r.name or ""),
                   exits = type(r.exits) == "table" and r.exits or {},
                   last = 0,
                   shift = (type(r.shift) == "table" and next(r.shift) ~= nil) and r.shift or nil }
      end
    end
  end
  local ok2, ex = pcall(scrye.json.decode, WORLD.get("excludes") or "")
  if ok2 and type(ex) == "table" then X = ex end
  local ok3, pt = pcall(scrye.json.decode, WORLD.get("party") or "")
  if ok3 and type(pt) == "table" then PT = pt end
  local ok4, nv = pcall(scrye.json.decode, WORLD.get("never") or "")
  if ok4 and type(nv) == "table" then NV = nv end
  local ok5, rr = pcall(scrye.json.decode, WORLD.get("roomrules") or "")
  if ok5 and type(rr) == "table" then
    RR = {}
    for _, e in ipairs(rr) do
      local n = tonumber(e.num)
      if n and (e.rule == "avoid" or e.rule == "pass" or e.rule == "rest") then RR[n] = e.rule end
    end
  end
  C.pace = tonumber(scrye.store.get("pace")) or C.pace
  C.seek_burst = tonumber(scrye.store.get("seek_burst")) or C.seek_burst
  do   -- the after-kill delay (1.10.0); a stored value out of range keeps the default
    local b = tonumber(scrye.store.get("breath"))
    if b and b >= 0 and b <= MAX_BREATH then C.breath = b end
  end
  -- 1.8.0: 1 was the old default AND the lowest pace there was, so a stored 1 is almost
  -- never a choice - move it to fast once. A pace set after this sticks ('pace_v' marks it).
  if scrye.store.get("pace_v") ~= "2" then
    if C.pace == 1 then C.pace = 0 end
    scrye.store.set("pace_v", "2")
    scrye.store.set("pace", tostring(C.pace))
  end
  local rb, rs = tostring(scrye.store.get("rest") or ""):match("^(%d+) (%d+)$")
  if rb then C.rest_below, C.rest_secs = tonumber(rb), tonumber(rs) end
  local hs, hpn, hpr = tostring(scrye.store.get("hp") or ""):match("^(%d+) (%d+) ?(%d*)$")
  if hs then C.hp_start, C.hp_panic, C.hp_resume = tonumber(hs), tonumber(hpn), tonumber(hpr) or 0 end
  local ss, sr = tostring(scrye.store.get("sp") or ""):match("^(%d+) (%d+)$")
  if ss then C.sp_start, C.sp_resume = tonumber(ss), tonumber(sr) end
  if scrye.store.get("klview") == "session" then KLV = "session" end
  local ok6, log = pcall(scrye.json.decode, scrye.store.get("killlog") or "")
  if ok6 and type(log) == "table" then
    for _, e in ipairs(log) do
      if type(e) == "table" and e.name then
        -- a log saved before 1.5.0 has no places: its entries stay together as "earlier"
        local place = (e.place and tostring(e.place) ~= "") and tostring(e.place) or "earlier"
        KL[place] = KL[place] or {}
        KL[place][tostring(e.name)] = { kills = tonumber(e.kills) or 0, secs = tonumber(e.secs) or 0,
                                 timed = tonumber(e.timed) or tonumber(e.kills) or 0, xp = tonumber(e.xp) }
      end
    end
  end
  KLGEN = KLGEN + 1
  ME = tostring(scrye.store.get("me") or "")
  MEM.on = scrye.store.get("members") ~= "0"
  do
    local raw = scrye.store.get("mine")
    MINE = {}
    if raw == nil then
      for _, n in ipairs(MINE_DEFAULT) do MINE[#MINE + 1] = n end
    else
      for n in tostring(raw):gmatch("[^\n]+") do MINE[#MINE + 1] = n end
    end
  end
  C.panic_cmd = tostring(scrye.store.get("panic_cmd") or "")
  C.after = {}
  for line in tostring(scrye.store.get("after_cmd") or ""):gmatch("[^\n]+") do C.after[#C.after + 1] = line end
  local ok7, nl = pcall(scrye.json.decode, WORLD.get("noloot") or "")
  if ok7 and type(nl) == "table" then NL = nl end
  local ok8, pf = pcall(scrye.json.decode, WORLD.get("prefer") or "")
  if ok8 and type(pf) == "table" then PF = pf end
  local ok11, sp = pcall(scrye.json.decode, WORLD.get("spawns") or "")
  if ok11 and type(sp) == "table" then SP.areas = sp end
  local ok9, al = pcall(scrye.json.decode, WORLD.get("always") or "")
  if ok9 and type(al) == "table" then AL = al end
  local ok10, rt = pcall(scrye.json.decode, scrye.store.get("rota") or "")
  if ok10 and type(rt) == "table" then
    RT.on = rt.on == true
    RT.idle = tonumber(rt.idle) or RT.idle
    RT.kills = math.max(0, math.floor(tonumber(rt.kills) or 0))
    RT.areas = {}
    for _, a in ipairs(type(rt.areas) == "table" and rt.areas or {}) do RT.areas[#RT.areas + 1] = tostring(a) end
  end
end

-- ---------- the fight ----------
-- Combat truth, from the best feed available. The client's enemy.name state is fed by
-- MIP as well as GMCP - and 3Scapes runs them TOGETHER (verified live 29 Aug; the 25 Aug
-- "one or the other" belief was wrong) - but a no-MIP character has only GMCP, and there
-- whether a terminal Char.Combat
-- arrives at the kill, and what it carries, is unverified. So the raw stream this plugin
-- already reads is tracked with a shelf life: attacker + live rounds = fighting, and
-- silence longer than CC_STALE means the fight is over whatever the last payload said.
-- The state read stays as the fallback for a character still on MIP without GMCP.
local CC = { seen = false, active = false, at = 0 }
local CC_STALE = 8

local function in_combat()
  if CC.seen then
    return CC.active and (now - CC.at) < CC_STALE
  end
  local e = scrye.getState("enemy.name")
  return e ~= nil and e ~= ""
end

-- Seid, from the best feed available. Guild.State (the Viking GMCP, live 27 Aug) carries
-- it as points.vitka - the number in the status line's S[cur|max] slot - and the MIP
-- vik.* state is dead on a GMCP world, so the GMCP number wins once seen. The vik.*
-- reads stay as the fallback for a MIP character. (vitka = Seid is read off the live
-- capture where points.vitka tracked S[..] exactly; if resting ever floors on the wrong
-- number, this mapping is the first thing to re-check.)
local seid_gmcp = nil
scrye.onGmcp("Guild.State", function(json)
  local ok, t = pcall(scrye.json.decode, json)
  if not ok or type(t) ~= "table" then return end
  local p = t.points
  if type(p) == "table" and tonumber(p.vitka) then seid_gmcp = tonumber(p.vitka) end
end)

local function get_seid()
  if seid_gmcp then return seid_gmcp end
  local v = tonumber(scrye.getState("vik.seid"))
  if v then return v end
  local ser = scrye.getState("vik.ser") or ""
  return tonumber(ser:match("%f[%w]SEID=(%d+)"))
end

-- HP as a percent, from the best feed available: Char.Vitals (GMCP) files hp/maxhp
-- under char.vitals.*, MIP under character.health.*. nil when neither has spoken -
-- and nil is NOT "fine": a floor with no number behind it refuses to run (see start()).
local function get_hp()
  local cur, max = tonumber(scrye.getState("char.vitals.hp")), tonumber(scrye.getState("char.vitals.maxhp"))
  if not cur or not max then
    cur, max = tonumber(scrye.getState("character.health.current")), tonumber(scrye.getState("character.health.max"))
  end
  if not cur or not max or max <= 0 then return nil end
  return math.floor(cur * 100 / max)
end

-- SP as a percent off Char.Vitals, or nil: no feed, or a feed whose max is below its
-- current (the 17 Sep capture had sp 4885 over maxsp 53 - a server-side quirk, and a
-- percent of that would be a lie), so an SP floor over such a feed never fires.
local function get_sp()
  local cur, max = tonumber(scrye.getState("char.vitals.sp")), tonumber(scrye.getState("char.vitals.maxsp"))
  if not cur or not max or max <= 0 or cur > max then return nil end
  return math.floor(cur * 100 / max)
end

-- Why we are not fit to start a fight or a step right now, or nil. One gate for every
-- floor - Seid (guild-specific, the original), HP and SP (any guild) - so the patrol and
-- the prompt agree on it: a mob in the room is not attacked at 20% HP any more than the
-- next room is walked into. `resuming` asks the higher bar a rest waits for (farmk hp's
-- third number, farmk sp's second): a rest that ended at the same floor it began at
-- would fight one round and rest again.
local function unfit(resuming)
  if C.rest_below > 0 then
    local seid = get_seid()
    if seid and seid < C.rest_below then
      return string.format("Seid low (%s < %d)", tostring(seid), C.rest_below)
    end
  end
  if C.hp_start > 0 then
    local hp = get_hp()
    local floor = resuming and math.max(C.hp_start, C.hp_resume) or C.hp_start
    if hp and hp < floor then
      return string.format("HP low (%d%% < %d%%)", hp, floor)
    end
  end
  if C.sp_start > 0 then
    local sp = get_sp()
    local floor = resuming and math.max(C.sp_start, C.sp_resume) or C.sp_start
    if sp and sp < floor then
      return string.format("SP low (%d%% < %d%%)", sp, floor)
    end
  end
  return nil
end

local function in_party(name, creature)
  local low = tostring(name or ""):lower()
  for _, member in ipairs(PT) do
    if low:find(member, 1, true) then return true end
  end
  return MEM.has(name, creature)
end

local function no_loot(name)
  name = tostring(name or ""):lower()
  for _, frag in ipairs(S.lock and NL[S.lock] or {}) do
    if name:find(frag, 1, true) then return true end
  end
  return false
end

-- The compendium's key for a name: its tags and article off, lower case, one space between
-- words - "Wiremouth {angry}" and "the wiremouth" are both "wiremouth". Unlike an exclude
-- this is the WHOLE name: 'avoid' on the orc chieftain leaves the orcs alone.
local function avoid_key(name)
  local k = tostring(name or ""):gsub("%b[]", ""):gsub("%b{}", ""):gsub("%b()", "")
  k = k:lower():gsub("^%s+", ""):gsub("%s+$", "")
  k = k:gsub("^the ", ""):gsub("^an? ", "")
  return (k:gsub("%s+", " "))
end
local function is_avoided(name)
  local av = S.lock and AV[S.lock]
  return av ~= nil and av[avoid_key(name)] == true
end

local function is_excluded(name)
  if is_avoided(name) then return true end
  local low = tostring(name or ""):lower()
  for _, frag in ipairs(NV) do
    if low:find(frag, 1, true) then return true end
  end
  for _, frag in ipairs(S.lock and X[S.lock] or {}) do
    if low:find(frag, 1, true) then return true end
  end
  return false
end

-- The words the MUD's parser might take for a name, best first: strip the bracketed
-- tags, drop the little words that are never a noun, and take the plain words from the
-- END - the noun is usually last ("Small cur" -> cur, small; "Blob-like abhorrence" ->
-- abhorrence, blob, like). A name of the shape "<something> to <owner>" is two halves,
-- and the owner is the wrong half to swing at: "A warband in service to Goran" ->
-- warband, goran. Tried in order on "There is no X here"; when the last one fails the
-- mob leaves the roster. Letters only, so the property "every kill is 'kill <word>'"
-- holds.
local STOP = { the = true, of = true, a = true, an = true, ["in"] = true, to = true, ["and"] = true,
               with = true, at = true, on = true, ["for"] = true, service = true, some = true }
local function keywords(name)
  local n = tostring(name or ""):gsub("%b[]", ""):gsub("%b{}", ""):gsub("%b()", ""):lower()
  local head, tail = n:match("^(.-)%s+to%s+(.*)$")
  local out, seen = {}, {}
  local function take(part)
    local words = {}
    for w in part:gmatch("%a+") do
      if not STOP[w] and not seen[w] then seen[w] = true; words[#words + 1] = w end
    end
    for i = #words, 1, -1 do out[#out + 1] = words[i] end
  end
  if scrye.k3.key[name] then take(scrye.k3.key[name]:lower()) end
  if head then take(head); take(tail) else take(n) end
  return out
end

-- the candidate being tried for a name, or nil once they are all used up
local function keyword(name)
  local list = keywords(name)
  local i = B.kwidx[name] or 1
  return list[i], #list
end

-- The next mob worth killing, from the freshest roster: not excluded, not the party's,
-- not given up on in this room.
-- The always-list: a mob attacked even with a stranger in the room (it will not let you
-- walk on anyway). Fragments, case-blind, everywhere - like the never-list.
local function is_always(name)
  name = tostring(name or ""):lower()
  for _, frag in ipairs(AL) do if name:find(frag, 1, true) then return true end end
  return false
end

-- The roster in the order it is fought: the area's preference list first (the first
-- fragment that matches anything in the room wins, then the second...), then the
-- server's own order for the rest. So the valuable mob dies first when several stand
-- together, and nothing is fought twice.
local function fight_order()
  local out, taken = {}, {}
  for _, frag in ipairs(S.lock and PF[S.lock] or {}) do
    for _, name in ipairs(B.mobs) do
      if not taken[name] and name:lower():find(frag, 1, true) then taken[name] = true ; out[#out + 1] = name end
    end
  end
  for _, name in ipairs(B.mobs) do
    if not taken[name] then taken[name] = true ; out[#out + 1] = name end
  end
  return out
end

-- The mob to swing at: the first in fight order that is not excluded, party, given up on
-- here - and, with a stranger in the room, not on the always-list either (the stranger
-- rule: hands off, unless the mob is one you fight regardless). `despite_stranger` asks
-- the same question with the stranger rule off - what WOULD be fought - for the notes.
--
-- A STRANGER NOBODY LISTS (1.17.0). A player who is invisible is left out of Room.Contents
-- altogether - and of the room as the MUD prints it - so the stranger rule never saw them
-- and the patrol swung at a mob they were fighting (a player's report and capture, 16 Dec
-- 2026: one room's Room.Contents with and without its "player" entry, the unseen one's
-- "A grimare under the control of Tmx" and spell clutter there both times). Two things
-- still give them away:
--   * the map. Room.Map draws 'p' for a room with a player in it, seen or not - but not
--     for the room you stand in, which is '@'. So a 'p' the grid showed on a room within
--     the last UNSEEN.keep seconds, when you then stand in that room and the roster lists
--     no party member to explain it, is a stranger out of sight;
--   * what they brought. A monster "under the control of <Name>" is somebody's creature:
--     its master is here unless that is you or party. (Until the farmer has learned your
--     own name - see ME - this half is off, or your own creature would park you.)
-- Either one is the stranger rule exactly as for a player in plain view. It errs toward
-- hands off: a player who walked out a moment before you came in costs one room's mobs.
local UNSEEN = { sight = {}, keep = 90 }     -- room num -> clock stamp the grid last showed a player there
local function stranger()
  if B.player then return true, "a player is here" end
  if B.owner then return true, B.owner .. " is here unseen (their creature is)" end
  if not B.ghost then return false end
  for _, name in ipairs(B.players or {}) do if in_party(name) then return false end end   -- the 'p' was company
  return true, "the map showed a player here that the room does not list"
end
local function fightable(name, despite_stranger)
  return not is_excluded(name) and not in_party(name, true) and not B.skip[name]
     and (despite_stranger or not stranger() or is_always(name))
end
local function pick_from_roster(despite_stranger)
  if S.seek then return nil end                  -- a search fights nothing it is not made to
  if here and (RR[here] == "pass" or RR[here] == "rest") then return nil end   -- walk through, never fight here
  for _, name in ipairs(fight_order()) do
    if fightable(name, despite_stranger) then
      local kw = keyword(name)
      if kw then return name, kw end
    end
  end
  return nil
end
local function next_target() return pick_from_roster(false) end

-- The mob the hunt was already fighting, if the room still holds it: finish what was
-- started. Matched with the wound tags and article stripped - "A Wiremouth guard" is
-- "A Wiremouth guard [scratched]" a few rounds in, a NEW roster name, and fight order
-- may put another mob ahead of it.
local function bare(n)
  local k = tostring(n or ""):gsub("%b[]", ""):gsub("%b{}", ""):gsub("%b()", "")
  k = k:lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("^the ", ""):gsub("^an? ", "")
  return k
end
local function current_target()
  local t = B.target
  if not t then return nil end
  if here and (RR[here] == "pass" or RR[here] == "rest") then return nil end
  local key = bare(t.name)
  for _, name in ipairs(B.mobs) do
    if bare(name) == key and fightable(name, false) then
      local kw = keyword(name)
      if kw then return name, kw end
    end
  end
  return nil
end

-- ---------- the patrol ----------
local function in_area(num)
  local r = G[num]
  return r ~= nil and S.lock ~= nil and r.area == S.lock
end

-- Is stepping `dir` into `dest` a patrol step? In the fence - and not through a door whose
-- way back is SHIFTING (the mapper's mark, handed over with the room: an elevator car's
-- 's' names a different floor every ride). The car sits in the same area as its lobbies
-- and the lobby's 'n' leads straight into it, so by area alone it is a room to patrol -
-- and the patrol rode the Megacity lift (Joakim, 17 Sep 2026). The rule is the mapper's
-- own layout rule: a link into a room whose reverse exit shifts joins nothing.
local function patrol_link(dir, dest)
  if not in_area(dest) then return false end
  if RR[dest] == "avoid" then return false end     -- a room you said never to enter
  local sh = G[dest].shift
  local back = DIRS[dir]
  return not (sh and back and sh[back])
end

-- A room the patrol walks through but never stands in for its own sake: a pass room,
-- or the rest room (where it stands only to rest)
local function passing(num) return RR[num] == "pass" or RR[num] == "rest" end

-- Where an exit leads. On 3Kingdoms the MUD never says: a destination is known only once it
-- has been walked, so an area walked one way has no way back in the graph, and the patrol
-- stood where it was started (Land of the Ice People, 27 Dec 2026: 79 rooms, not one step).
-- There, an exit nobody has walked that points straight back along one somebody has is
-- taken to lead back. The step is checked on landing like any other and what it proves is
-- written down; the assumption itself never is. 3Scapes names its destinations, so an
-- unnamed one there is news, and is left alone. Second result: true when it is assumed.
function S.way(at, dir)
  local g = G[at]
  local dest = g and tonumber(g.exits[dir]) or nil
  if dest ~= 0 then return dest, false end
  local b = S.back and S.back[at] and S.back[at][dir] or nil
  return b or 0, b ~= nil and b ~= false
end

function S.ways_back()
  S.back = nil
  if not scrye.k3 then return end
  local back = {}
  for at, g in pairs(G) do
    if in_area(at) then
      for dir, dest in pairs(g.exits) do
        dest = tonumber(dest)
        local rev, to = DIRS[dir], dest and G[dest]
        if rev and to and dest ~= at and tonumber(to.exits[rev]) == 0
           and not (g.shift and g.shift[dir]) and not (to.shift and to.shift[rev]) then
          back[dest] = back[dest] or {}
          -- two rooms leading here the same way: no telling which one the way back means
          if back[dest][rev] == nil then back[dest][rev] = at else back[dest][rev] = false end
        end
      end
    end
  end
  S.back = back
end

-- Breadth-first over the fenced graph. Collects every reachable in-area room, the first
-- step toward each and the room each was reached from, in one pass - target choice,
-- routing and the leg the map lights all come out of the same search.
local function survey()
  if not here or not in_area(here) then return nil end
  S.ways_back()
  local first, order, prev = {}, {}, {}
  local seen, queue, qi = { [here] = true }, { here }, 1
  while queue[qi] do
    local at = queue[qi] ; qi = qi + 1
    for dir in pairs(G[at].exits) do
      local dest = S.way(at, dir)
      if dest and not seen[dest] and patrol_link(dir, dest) then
        seen[dest] = true
        first[dest] = (at == here) and dir or first[at]
        prev[dest] = at
        order[#order + 1] = dest
        queue[#queue + 1] = dest
      end
    end
  end
  return order, first, prev
end

-- The rooms from here to `target`, in walking order, off the survey's parent links
local function leg_to(target, prev)
  local path, cur = {}, target
  while cur and cur ~= here do table.insert(path, 1, cur) ; cur = prev[cur] end
  return path
end

-- The nearest rest room the fence can reach (BFS order is distance order), or nil
local function nearest_rest()
  if here and RR[here] == "rest" then return here end
  local order = survey()
  if not order then return nil end
  for _, num in ipairs(order) do if RR[num] == "rest" then return num end end
  return nil
end

-- The next room worth standing in: the reachable in-area room we have not stood in for the
-- longest - and among equally-stale rooms, the NEAREST, which BFS order gives for free
-- (survey() visits rooms in increasing distance, so the first room carrying the minimum
-- stamp is the closest one carrying it). The old lowest-number tie-break marched a fresh
-- patrol across the whole area to its lowest-numbered corner first - from Smurfette's
-- house that is four rooms of walking before anything nearby gets visited, which watched
-- live looks exactly like an orbit. Nearest-first spreads from where you stand.
-- Room.Map (phase B): the server draws a line-of-sight grid on every arrival, 'm' where a
-- neighbouring room holds monsters and 'p' where it holds players, several rooms out.
-- The grid has no numbers, but it has GEOMETRY: rooms sit two cells apart with a link
-- glyph between, and the direction of each hop is an exit of the room we came from - so
-- from '@', following the links and pairing each hop with G[num].exits[dir] names the
-- room in every cell the graph can name. Cells the graph cannot name are left alone: the
-- patrol never walks anywhere the graph does not know.
local LINKS = { e = { 1, 0, "-" }, w = { -1, 0, "-" }, n = { 0, -1, "|" }, s = { 0, 1, "|" },
                ne = { 1, -1, "/" }, sw = { -1, 1, "/" }, nw = { -1, -1, "\\" }, se = { 1, 1, "\\" } }
local ROOM_GLYPH = { O = true, m = true, p = true, ["^"] = true, v = true, ["+"] = true, E = true, ["@"] = true }

local function los_scan(rows)
  if type(rows) ~= "table" or not here or not G[here] then return nil end
  local at_r, at_c
  for r, line in ipairs(rows) do
    local c = line:find("@", 1, true)
    if c then at_r, at_c = r, c ; break end
  end
  if not at_r then return nil end
  local function cell(r, c)
    local line = rows[r]
    if not line or c < 1 or c > #line then return " " end
    return line:sub(c, c)
  end
  local seen = { [here] = true }
  local out = { mobs = {}, players = {}, seen = seen }   -- seen: every room the grid named
  local queue, qi = { { num = here, r = at_r, c = at_c } }, 1
  while queue[qi] do
    local cur = queue[qi] ; qi = qi + 1
    for dir, lk in pairs(LINKS) do
      local dest = tonumber(G[cur.num] and G[cur.num].exits[dir])
      if dest and dest ~= 0 and not seen[dest] then
        local mid = cell(cur.r + lk[2], cur.c + lk[1])
        local g = cell(cur.r + 2 * lk[2], cur.c + 2 * lk[1])
        if (mid == lk[3] or mid == "X") and ROOM_GLYPH[g] then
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

-- Rooms whose mobs are nothing we fight (Joakim, 7 Oct 2026: stuck in a small part of
-- The Corpse Dump, 21 of its 125 rooms stood in, with mobs elsewhere). The grid marks 'm'
-- for ANY monster - a never-listed golem, an excluded one, a guild follower - so where
-- those stand, 'go where the mobs are' became a chase from one to the next, round and
-- round a corner of the area, and the stalest-room fallback never got a turn. When the
-- prompt finds a room's roster holding mobs but none to fight, the room is a dud: its 'm'
-- no longer pulls the patrol at all - "it should just ignore the mob and keep walking"
-- (Joakim). The grid cannot say WHICH monster stands in a cell, so the first look is
-- needed; after that the room is simply walked in its turn by the staleness rule, and
-- that visit is what clears it (a roster with something to fight, or none at all).
-- Session-only.
local DUD = {}            -- room num -> clock stamp it was last found holding only non-targets
local function is_dud(num) return DUD[num] ~= nil end

-- Rooms a search stood in that held players, none of them the one sought (1.9.0). The grid
-- draws 'p' for ANY player, so without this a search would sit between two strangers'
-- rooms; a checked room stops pulling it for SEEK_RECHECK seconds - people move, so it is
-- a while, not for good. Session-only.
local SEEN_P = {}

-- The steps we have sent that have not come back through scrye.onCommand yet. Every command
-- that goes to the MUD - ours included - is echoed to every plugin's onCommand, and the
-- echo is how a move YOU type is told from ours. 1.9.0 only recognised the step in hand
-- (S.step), and a search's burst sends its steps at once: their echoes all arrive before
-- the first one lands, so in a burst that turned a corner ('s', 'w') the 'w' echo read as
-- you moving and stopped the search - "it just stops though they are still in the area"
-- (Joakim, 22 Oct 2026). Counted per direction; reset when the patrol stops.
local ECHO = {}
local function go(dir)
  ECHO[dir] = (ECHO[dir] or 0) + 1
  scrye.send(dir)
end
local SEEK_RECHECK = 120

-- Does a player name from Room.Contents name the player sought? Whole words, any case:
-- 'walker' finds "Jarl of Ein, Walker hinn Hersir af Sigurdsson", not "Skywalkers".
local function is_sought(name)
  if not S.seek then return false end
  return (" " .. tostring(name or ""):lower() .. " "):find("%f[%w]" .. S.seek:gsub("%p", "%%%0") .. "%f[%W]") ~= nil
end

local function on_room_map(json)
  local ok, t = pcall(scrye.json.decode, json)
  if not ok or type(t) ~= "table" then return end
  B.los = los_scan(t.rows)
  -- a room the grid names WITHOUT its 'p' has been left: only the newest look counts
  if B.los then
    for num in pairs(B.los.seen) do UNSEEN.sight[num] = B.los.players[num] and now or nil end
  end
end

-- The next room worth standing in. First choice: the NEAREST reachable in-area room the
-- line-of-sight map shows monsters in - go where the mobs are, instead of walking every
-- room to find out. A room it shows players in is skipped (walk in, park, walk out is
-- worse than not walking in). With nothing in sight the patrol falls back to the room we
-- have not stood in for the longest - and among equally-stale rooms, the NEAREST, which
-- BFS order gives for free (survey() visits rooms in increasing distance, so the first
-- room carrying the minimum stamp is the closest one carrying it).
local function pick_target()
  local order, first, prev = survey()
  if not order then return nil end
  local los = B.los
  if S.seek and S.found then
    -- seen as a burst went through: back to where they were
    for _, num in ipairs(order) do
      if num == S.found.num then return num, first[num], "back to where " .. S.seek .. " was seen", prev end
    end
    S.found = nil                -- cannot get back there: search on
  end
  if S.seek then
    -- A search goes where the PEOPLE are - the nearest room the grid shows a player in that
    -- has not been checked lately - and otherwise sweeps by staleness, players or not.
    -- Every room is a place to look, pass-through and rest rooms included: those are rules
    -- about FIGHTING, and 1.9.0 never chose one as a destination, so somebody standing in a
    -- corridor marked 'pass' was only found if a route happened to cross it.
    if los then
      for _, num in ipairs(order) do
        if los.players[num] and not (SEEN_P[num] and now - SEEN_P[num] < SEEK_RECHECK) then
          return num, first[num], "a player in sight", prev
        end
      end
    end
    local best, best_last = nil, nil
    for _, num in ipairs(order) do
      local l = G[num].last
      if best_last == nil or l < best_last then best, best_last = num, l end
    end
    if not best then return nil end
    return best, first[best], nil, prev
  end
  if los then
    for _, num in ipairs(order) do
      -- a cell is 'm' or 'p', never both; an 'm' on the room we just left, whose roster
      -- was only ever our own followers, is them catching up - not a reason to turn round;
      -- and a pass-through room is never a destination, mobs or no mobs
      local followers = B.left and B.left.num == num and B.left.quiet
      if los.mobs[num] and not followers and not passing(num) and not is_dud(num) then return num, first[num], "mobs in sight", prev end
    end
  end
  local best, best_last = nil, nil
  for _, num in ipairs(order) do
    local l = G[num].last
    if not passing(num) and not (los and los.players[num]) and (best_last == nil or l < best_last) then
      best, best_last = num, l
    end
  end
  if not best then return nil end
  return best, first[best], nil, prev
end

local function stop_patrol(why)
  if not S.on then return end
  S.ended = now - (S.started or now)   -- freeze the session clock at its final length
  XP.run1 = XP.seen and XP.xp or nil   -- ...and the run's XP with it
  S.on = false ; S.step = nil ; S.route = nil
  S.seek = nil                         -- a stopped search is over
  S.queue = nil ; S.adrift = 0 ; S.found = nil ; S.recheck = nil
  ECHO = {}
  B.hunting = false ; B.target = nil   -- no patrol, no hunt: the HUD shows no target
  B.retreat = nil ; B.parking = false ; B.resting = false
  if S.timer then scrye.cancel(S.timer) ; S.timer = nil end
  if why then note(why .. " - patrol stopped. 'farmk start' starts it again") end
  draw()
end

local step_out   -- forward: the rest timer below resumes into it

local retreat_step   -- forward: the walk to the rest room, one step per arrival

local function rest_over()
  if not B.resting or B.parking then return end
  local why = unfit(true)
  if why then
    B.rest_until = now + C.rest_secs
    note(why .. (B.retreat and " still - on the way to the rest room" or (" still - resting " .. C.rest_secs .. "s more")))
    scrye.after(C.rest_secs, rest_over)
    return
  end
  -- fit again - on the way to the rest room as much as at it: the walk there was for
  -- the rest, and there is no rest to have
  B.resting = false ; B.retreat = nil
  note("recovered - patrol resuming")
  if S.on and not S.paused then
    if S.timer then scrye.cancel(S.timer) end
    S.timer = scrye.after(C.pace, function() S.timer = nil ; step_out() end)
  end
  draw()
end

-- Sit out a floor: nothing is sent until rest_over finds us fit again - at the rest
-- room, when the fence has one ('farmk room <n> rest', or the map's right-click): the
-- patrol walks there first, fighting nothing on the way, and rests where you chose.
local function begin_rest(why)
  B.resting = true
  B.rest_until = now + C.rest_secs
  local rr = nearest_rest()
  if rr and rr ~= here then
    B.retreat = rr
    note(why .. " - going to rest at " .. (G[rr] and G[rr].name or "?") .. " (" .. rr .. ")")
    if S.timer then scrye.cancel(S.timer) ; S.timer = nil end
    if not S.step then retreat_step() end     -- a step in flight lands first; its arrival goes on
  else
    note(why .. " - resting " .. C.rest_secs .. "s before going on")
  end
  scrye.after(C.rest_secs, rest_over)
  draw()
end

-- Why the patrol is standing still, in words, or nil when it is not. Read by the panel
-- (the 'Waiting' row), by 'farm', and by step_out when a tick finds nothing to do - so a
-- patrol that is not moving always says why, instead of sitting silently on a roster it
-- will not fight (Joakim, 16 Sep 2026: 'Wiremouth guard - next', and nothing happened).
local consider            -- the attack decision; defined with the prompt, used by the tick
local function blocker()
  if not S.on then return nil end
  if S.paused then return "paused" end
  if B.resting then return B.retreat and ((B.parking and "parking at rest room " or "retreating to rest room ") .. B.retreat) or "resting" end
  if S.fighting then return "in combat (Char.Combat)" end
  if B.hunting then return "hunting " .. (B.target and B.target.name or "?") end
  if in_combat() then
    return "in combat (enemy.name = '" .. tostring(scrye.getState("enemy.name")) .. "')"
  end
  local name = next_target()
  if name then return "about to attack " .. name end
  local strange, why_strange = stranger()
  local held = strange and pick_from_roster(true)
  if held then return why_strange .. " - leaving " .. held .. " alone" end
  if S.step then return "stepping " .. S.step.dir end
  if S.nowhere then return "no known way on from this room" end
  return nil
end

-- A tick that cannot step does not go quiet for good: it re-arms itself and says once
-- what it is waiting on. Every reason here clears through an event that reschedules
-- (combat ending, a kill, rest ending) - but a stale enemy.name, or a prompt that never
-- arrives, cleared nothing, and the patrol stood forever. Now it looks again.
local function hold(why)
  if why and why ~= S.held_on then S.held_on = why ; note("holding - " .. why) end
  S.timer = scrye.after(math.max(C.pace, 1) * 5, step_out)
end

-- One step toward the rest room. The same one-step-per-confirmed-arrival chassis as the
-- patrol, over the same fence; a room in the way is walked through whatever is in it,
-- because the point is to get out of here.
retreat_step = function()
  if not (S.on and B.resting and B.retreat) or S.paused or S.step then return end
  if here == B.retreat then B.retreat = nil ; S.route = nil ; draw() ; return end
  local _, first, prev = survey()
  local dir = first and first[B.retreat]
  if not dir then
    note("no way to the rest room from here - resting where we stand")
    B.retreat = nil ; S.route = nil ; draw()
    return
  end
  S.route = leg_to(B.retreat, prev)
  local to, guess = S.way(here, dir)
  S.step = { dir = dir, to = to, at = now, guess = guess }
  S.led = false
  go(dir)
  draw()
end

step_out = function()
  S.timer = nil ; S.due = false
  if not S.on or S.paused or S.step or S.adrift > 0 then return end
  if MEM.read and not S.seek then S.timer = scrye.after(1, step_out) return end
  -- A search does not stand and fight (Joakim, 20 Oct 2026: "if I get attacked I want it
  -- to keep going"): whatever is hitting us, the next step goes out.
  if not S.seek and (S.fighting or B.hunting or in_combat()) then hold(blocker()) return end
  if next_target() ~= nil then
    -- A fight is about to start. The prompt is where attacks are decided, but the tick
    -- is entitled to the same decision: a prompt the client never flagged (no telnet
    -- GA that time) must not leave a live target unfought and the patrol frozen.
    consider()
    if not B.hunting then hold(blocker()) end
    return
  end
  if B.resting then retreat_step() return end
  S.held_on = nil
  if not S.seek then
    -- the floors are for fighting: a search resting in place would only stand there being
    -- hit (the panic floor still applies - it works from the clock)
    local why = unfit()
    if why then begin_rest(why) return end
  end
  local target, dir, why_target, prev = pick_target()
  if not target then
    -- A one-room area, or the fence has nothing else reachable. Not an error: sit here
    -- (phase 3 fights what respawns) and look again in a while. The circuit, such as it
    -- is, is done - so a rotation can move on from here. Said once: a patrol that stands
    -- still without a word looks broken.
    S.swept = true
    if not S.nowhere then
      S.nowhere = true
      note("standing here: no other explored room of " .. S.lock .. " can be reached from this one by a way the map knows.")
      note("  Fighting what turns up. Walk on yourself, or 'mapk explore area' to learn the ways, then start again.")
    end
    S.timer = scrye.after(math.max(C.pace, 1) * 5, step_out)
    return
  end
  if target == here then
    -- we are already the stalest room; wait for time to pass rather than jitter in place
    -- (and the circuit is trivially done - a one-room fence counts as swept)
    S.swept = true
    S.timer = scrye.after(math.max(C.pace, 1) * 5, step_out)
    return
  end
  -- The stalest reachable room already visited this run = a full circuit is done. Said
  -- once per patrol: from then on "the same rooms again" is the loop working, not stuck.
  if not S.swept and G[target].last > 0 then
    S.swept = true
    if S.seek then
      note(string.format("every reachable %s room searched - no %s yet; going round again", S.lock, S.seek))
    else
      note(string.format("full circuit - every reachable %s room visited this run; looping", S.lock))
    end
  end
  S.nowhere = nil
  local dest, guess = S.way(here, dir)
  S.step = { dir = dir, to = dest, at = now, guess = guess }
  S.led = why_target ~= nil
  S.route = prev and leg_to(target, prev) or { dest }   -- the leg, for the map to light
  -- A search sends the first few steps of the leg AT ONCE (1.9.0, Joakim: "make it quicker
  -- than the normal patrol, so we get hit as little as possible"): one step per arrival
  -- costs a round trip to the server per room. Each arrival is still checked against the
  -- step it answers, in order; anything else stops the search exactly as for one step.
  S.queue = nil
  if S.seek and C.seek_burst > 1 then
    S.queue = {}
    local from = dest
    for i = 2, math.min(#S.route, C.seek_burst) do
      local to, d2 = S.route[i], nil
      for d, v in pairs(G[from] and G[from].exits or {}) do
        if tonumber(v) == to and patrol_link(d, to) then d2 = d ; break end
      end
      if not d2 then break end
      S.queue[#S.queue + 1] = { dir = d2, to = to }
      from = to
    end
  end
  go(dir)
  for _, q in ipairs(S.queue or {}) do go(q.dir) end
  draw()
end

local function schedule_step()
  if S.timer then scrye.cancel(S.timer) end
  S.timer = scrye.after(C.pace, step_out)
  S.due = true
end

-- ---------- the feed ----------
-- A place the farmer will lock to: named, and not 'Unknown' - which labels every stretch
-- of connective realm on the MUD rather than one place.
-- The map plugin has just spoken (a room of its own, or an area handed over). The first
-- time, the Farmer's saved copy of the map goes: out of the store, and - unless a patrol is
-- running on it right now - out of memory, so that what G holds from here on is what the
-- mapper says and what we walk. See MAP.
local function mapper_heard()
  if MAP.heard then return end
  MAP.heard = true
  graph_dirty = false
  if MAP.seeded and not S.on then
    local n = 0 ; for _ in pairs(G) do n = n + 1 end
    G = {}
    note(string.format("the map plugin is here: the Farmer reads its rooms from it now, and its own saved copy"
      .. " (%d rooms) is dropped", n))
  end
  if (WORLD.get("graph") or "") ~= HANDED_OVER then WORLD.set("graph", HANDED_OVER) end
end

-- An area the map plugin has not been asked about this session: ask, once, a moment later
-- (not from inside the room's own arrival - the answer rewrites G), and say nothing about
-- the answer. A start or 'farmk area' asks again, aloud.
local function ask_mapper(area)
  if not MAP.heard or MAP.asked[area] then return end
  MAP.asked[area] = true
  scrye.after(0.2, function()
    MAP.quiet = true
    scrye.emit("map.query.area", scrye.json.encode({ area = area }))
    MAP.quiet = false
  end)
end

local function named_area(a)
  return a ~= nil and a ~= "" and a:lower() ~= "unknown"
end

local function on_room_info(json)
  local ok, r = pcall(scrye.json.decode, json)
  if not ok or type(r) ~= "table" then return end
  local num = tonumber(r.num)
  if not num then return end
  local area = tostring(r.area or "")
  local exits = {}
  if type(r.exits) == "table" then
    for d, v in pairs(r.exits) do exits[tostring(d):lower()] = tonumber(v) or 0 end
  end

  local moved = (num ~= here)
  local explained = S.step ~= nil and S.step.to == num
  if moved then
    -- The room we are leaving, and whether its roster held anything worth a swing. Your
    -- own followers - a Viking's hirdmadrs, any guild's cousin of them - are mob-typed
    -- and trail one room behind, so the grid on arrival shows 'm' exactly where you just
    -- stood. If that room's roster was NOTHING BUT non-targets when you left (never-listed,
    -- excluded, party), the 'm' there now is them, and steering toward it is a two-room
    -- dance with your own guards (Goran, 17 Sep 2026). A room that was simply empty is
    -- not "quiet" in this sense: an 'm' appearing there is something new, worth a look.
    B.left = { num = here, quiet = #B.mobs > 0 and pick_from_roster(true) == nil }   -- B.mobs is still that room's
    B.skip = {} ; B.kwidx = {} ; B.tries = {} ; B.los = nil   -- give-ups, keyword tries and the LOS picture are per room
    -- did the grid show a player in the room we are walking into? (see stranger())
    B.ghost = UNSEEN.sight[num] ~= nil and now - UNSEEN.sight[num] <= UNSEEN.keep
    B.owner = nil
    if S.recheck and num ~= S.recheck then S.recheck = nil end   -- moved on before its Contents came
  end

  -- The roster is deliberately NOT touched on arrival. The server suppresses a
  -- Room.Contents whose payload is IDENTICAL to the last one it sent - so silence on
  -- crossing a threshold means "same population as the room you left", and the carried
  -- roster is exactly right: walk from one cur-room into another and the suppressed
  -- Contents is the server saying the cur is here too. A differing population always
  -- arrives and replaces the roster wholesale (on_room_contents rebuilds it). Nothing is
  -- cached about what to do with it either: the prompt asks the roster fresh every time.

  -- The graph learns from every arrival, on patrol or not: standing in a room is what
  -- makes it farmable later.
  -- The shifting marks: the mapper's map.room feed carries them, the server's Room.Info
  -- never does - so a payload without the field keeps what the room already had.
  local shift = type(r.shift) == "table" and next(r.shift) ~= nil and r.shift
                or (G[num] and G[num].shift) or nil
  -- An exit the server lists but WITHHOLDS (0) keeps the destination this graph already
  -- knows - the one the mapper resolved by walking and handed over at 'farmk start'.
  -- Megacity withholds most of its destinations ('e>?' on the map, '*' where the mapper
  -- walked it), and replacing the exits wholesale on every arrival threw the handover
  -- away one room at a time, until only the told links were left: a four-room orbit
  -- around the Central Plaza (Joakim, 17 Sep 2026). The server's LISTING still wins: a
  -- direction it no longer names is gone, and a destination it names is its own.
  local old = G[num] and G[num].exits or nil
  if old then
    for d, v in pairs(exits) do
      if v == 0 and (tonumber(old[d]) or 0) ~= 0 then exits[d] = old[d] end
    end
  end
  -- Did the room tell the graph anything it did not have? (Only then is there something
  -- to write: the visit stamp below is this session's own and is never saved.)
  do
    local was = G[num]
    local same = was ~= nil and was.area == area and was.name == tostring(r.name or "")
                 and (was.shift ~= nil) == (shift ~= nil)
    if same and shift and was.shift ~= shift then
      for d, v in pairs(shift) do if was.shift[d] ~= v then same = false end end
      for d, v in pairs(was.shift) do if shift[d] ~= v then same = false end end
    end
    if same then
      for d, v in pairs(exits) do if was.exits[d] ~= v then same = false ; break end end
      if same then for d in pairs(was.exits) do if exits[d] == nil then same = false ; break end end end
    end
    if not same then graph_dirty = true ; dirty = true end
  end
  G[num] = { area = area, name = tostring(r.name or ""), exits = exits, last = now, shift = shift }
  if named_area(area) then ask_mapper(area) end

  -- A step along an assumed way back (see S.way) has landed: now it is known where that exit
  -- leads, right or wrong. Wrong, but still inside the area: no reason to stop.
  if S.on and moved and S.step and S.step.guess and G[here] and G[here].exits[S.step.dir] then
    G[here].exits[S.step.dir] = num
    graph_dirty = true ; dirty = true
    if not explained and in_area(num) then
      note(string.format("'%s' did not lead straight back - it goes to %d %s; walking on from there",
                         S.step.dir, num, tostring(r.name or "")))
      if B.retreat then B.retreat = nil ; S.route = nil end     -- rest where we stand instead
      explained = true
    end
  end

  if S.on and moved and not explained and S.adrift > 0 then
    -- one of a refused burst's later steps, landing from wherever we actually were
    here = num
    S.visited = S.visited + 1
    S.adrift = S.adrift - 1
    if S.adrift == 0 then schedule_step() end
  elseif S.on and moved then
    if explained then
      here = num
      S.step = nil
      S.visited = S.visited + 1
      if S.queue and #S.queue > 0 then
        -- the burst goes on: this arrival answered its step, the next is already on its way
        S.step = table.remove(S.queue, 1)
        S.step.at = now
      elseif S.seek and S.found and num == S.found.num then
        -- Back where they were seen. Whether they are STILL here is the room's Contents,
        -- arriving now, to say (1.9.0 stopped on arrival and called it found - a player who
        -- had walked on meant a search stopped in an empty room). If they are gone, the
        -- search walks on from here.
        S.found = nil
        S.recheck = num
        schedule_step()
      elseif B.retreat then
        if num == B.retreat and B.parking then
          B.retreat = nil ; S.route = nil ; B.resting = false ; B.parking = false
          stop_patrol("parked at the rest room")
          scrye.notify("farmk: run limit reached - parked at the rest room, patrol stopped")
        elseif num == B.retreat then
          B.retreat = nil ; S.route = nil
          note("at the rest room - resting " .. C.rest_secs .. "s before going on")
        else
          if S.timer then scrye.cancel(S.timer) end
          S.timer = scrye.after(C.pace, function() S.timer = nil ; retreat_step() end)
        end
      else
        schedule_step()
      end
    elseif S.step then
      here = num
      stop_patrol(string.format("stepped %s expecting %d but arrived in %d %s",
                                S.step.dir, S.step.to, num, tostring(r.name or "")))
    else
      -- Nothing ordered a move and we moved anyway: a wimpy, a teleport, a summon,
      -- someone dragging us. Whatever it was, the patrol is not in charge any more.
      here = num
      stop_patrol("moved by something that was not the patrol (" .. tostring(r.name or "") .. ")")
    end
  else
    here = num
    -- Off patrol the lock follows the named area you stand in (Joakim, 7 Oct 2026: excludes
    -- could not be set before the first start, and after a stop they went to the area the
    -- LAST patrol was in). So the Mobs tab, a click on the roster and 'farmk exclude' always
    -- mean the area you are in, and you set it up before pressing Start.
    if not S.on then S.lock = named_area(area) and area or nil end
  end
  draw()
end

-- ---------- the room's population (Room.Contents) ----------
-- Typed and named by the server, so no mob file exists anywhere: the target list IS the
-- feed. An empty payload ({ "items": [] }) is a positive statement of emptiness; no
-- payload at all is silence and proves nothing - the chaos-sea lesson, kept.
local function on_room_contents(json)
  local ok, info = pcall(scrye.json.decode, json)
  if not ok or type(info) ~= "table" then return end
  if tonumber(info.num) ~= here then return end
  B.seen = true
  -- A crowded room arrives paged (23 Sep 2026: corpses and gear over 3 pages): page 1
  -- (or an unpaged list) starts the roster afresh, later pages add to it - a monster
  -- listed on page 3 must not be wiped by the page after it.
  local page = tonumber(info.page) or 1
  if page <= 1 then
    B.mobs = {}
    B.count = {}
    B.player = false
    B.players = {}        -- every player listed, party or not, for the roster
    B.owner = nil         -- the master of a creature listed here, when that is a stranger
  end
  if type(info.items) ~= "table" then return end
  for _, it in ipairs(info.items) do
    if type(it) == "table" then
      local name = tostring(it.name or "")
      local kind = tostring(it.type or ""):lower()
      if name ~= "" then
        if kind == "monster" then
          if not B.count[name] then B.mobs[#B.mobs + 1] = name end
          B.count[name] = (B.count[name] or 0) + (tonumber(it.count) or 1)
          local master = name:match("under the control of ([%a'%-]+)")
          if master and ME ~= "" and master:lower() ~= ME:lower() and not in_party(master) then B.owner = master end
        elseif kind == "player" then
          B.players[#B.players + 1] = name
          if not in_party(name) then B.player = true end
        end
      end
    end
  end
  if page <= 1 then B.parked = false end   -- a new population: the player-present note may be due again
  if S.on and S.seek then
    for _, name in ipairs(B.players) do
      if is_sought(name) and S.step then
        -- a step of the burst is already on its way: let it land, then walk back here
        S.found = { num = here, name = here and G[here] and G[here].name or "?" }
        note(string.format("%s spotted in %s (%s) - the burst is still moving; walking back",
                           S.seek, S.found.name, tostring(here)))
        draw()
        return
      end
      if is_sought(name) then
        local who, where = S.seek, here and G[here] and G[here].name or "?"
        local back = S.recheck ~= nil and S.recheck == here
        stop_patrol(nil)
        note(string.format("found %s here - %s (%s)%s. Search stopped.", who, where, tostring(here or "?"),
                           back and ": seen as we went through, walked back" or ""))
        scrye.notify("farmk: found " .. who .. " - " .. where)
        return
      end
    end
    if S.recheck ~= nil and S.recheck == here then
      S.recheck = nil
      note(string.format("%s has moved on from %s - searching on", S.seek, here and G[here] and G[here].name or "?"))
    end
    if #B.players > 0 and here then SEEN_P[here] = now end   -- somebody, not them
  end
  draw()                  -- the roster IS the panel's middle: show it as it arrives
end

-- ---------- the prompt: where attacks are decided ----------
-- The whole room has printed by the prompt, so we know by then whether a player is
-- standing here. A player who is not party means hands off EVERYTHING in the room -
-- their guards arrive typed as monsters, and a fight you start next to a stranger is a
-- fight you may not be starting alone.
local function attack()
  -- ONE FIGHT AT A TIME (1.8.1, Joakim 18 Oct 2026: it opened on a Wiremouth guard and
  -- a few rounds later swung at another mob in the room). While anything is still hitting
  -- us no new 'kill' goes out - in 3K that would switch the target mid-fight. The hunt
  -- stays open; the fight's end (on_combat - the clock ends a stale one there) resumes it.
  if in_combat() then return end
  local name, kw = current_target()
  if not name then name, kw = next_target() end
  -- the room is clear as far as anybody told us: what the kill may have brought out
  local try = nil
  while not name and #B.tries > 0 do
    try = table.remove(B.tries, 1)
    if S.on and not (here and passing(here)) and fightable(try, false) then name, kw = try, try end
  end
  if not name then
    B.hunting = false
    B.target = nil
    if S.on and not S.paused then schedule_step() end
    return
  end
  B.target = { name = name, kw = kw, try = try }
  B.hunting = true
  B.hunt_at = now
  B.live_at = now
  B.engaged = false
  B.foes = {}
  scrye.send("kill " .. kw)
  draw()
end

consider = function()
  if not S.on or S.paused or B.resting then return end
  if MEM.read and not S.seek then return end          -- who that is, is on its way
  if B.hunting or in_combat() then return end
  if not next_target() then
    -- a stranger holding the fists off something we would otherwise fight: say so once
    local strange, why_strange = stranger()
    if strange and (B.player or B.owner) and pick_from_roster(true) and MEM.due() then
      -- somebody not known, and something we would fight: is it the party?
      return MEM.ask(function() if S.on then consider() end end)
    end
    if strange and pick_from_roster(true) and not B.parked then
      B.parked = true
      note(why_strange .. " - leaving the room's mobs alone, walking on")
      schedule_step()
    end
    return
  end
  do
    -- the same gate the patrol uses: a mob is not a reason to fight at 20% HP
    local why = unfit()
    if why then
      if S.timer then scrye.cancel(S.timer) ; S.timer = nil end
      begin_rest(why)
      return
    end
  end
  if S.timer then scrye.cancel(S.timer) ; S.timer = nil end   -- fight first, step later
  attack()
end
-- Pace 0 (1.8.0, Joakim 7 Oct 2026: "speed up the farmer ... when its walking between
-- mobs"): host timers tick once a second, so even the shortest wait cost up to a second a
-- room. But the room has fully shown by its prompt - the same moment attacks are decided -
-- so a step that is due goes out right there, as fast as the server answers; step_out
-- still makes every decision itself (a fight, a pause, a floor each hold it). The timer
-- stays armed as the fallback for a prompt the client never flags. A walk to the rest
-- room keeps its own timer - resting is not patrolling.
local function on_prompt()
  -- what this room's mobs are worth, for the line-of-sight chase (see DUD)
  if S.on and here and B.seen and not S.seek then   -- a search fights nothing: no verdicts
    if #B.mobs > 0 and not next_target() then DUD[here] = now else DUD[here] = nil end
  end
  consider()
  if C.pace == 0 and S.on and S.timer and S.due and not B.resting then
    scrye.cancel(S.timer)
    step_out()
  end
end

-- ---------- after the blow ----------
-- Your own killing-blow triggers (looting, skinning) go first: a short breath, then the
-- roster - which the server refreshes itself, since a death CHANGES Room.Contents and a
-- changed payload is never suppressed - says whether anything is left to fight.
-- The breath, armed. While it runs the hunt is waiting on purpose, not unanswered: the
-- watchdog counts hunt_wait from the breath's END, so a long after-kill delay ('farm
-- delay 20') cannot read as a 'kill' nobody answered and give up a name still standing here.
local function breathe(fn)
  B.breath_until = math.max(B.breath_until, now + C.breath)
  return scrye.after(C.breath, fn)
end
local resume_hunt
resume_hunt = function()
  if not (S.on and B.hunting) then return end
  if in_combat() then
    breathe(resume_hunt)
    return
  end
  attack()   -- next mob from the fresh roster, or hunting ends and the patrol resumes
end

-- ---------- a mob that came to us ----------
-- The server lists a room when you walk in and never again (25 Nov 2026 capture: no list
-- after any of 14 kills; Joakim, 28 Dec 2026: a 'look' brings none either). So a mob that
-- wanders in afterwards is on no roster, and Char.Combat naming it as our attacker is the
-- first we hear of it. Between hunts, that fight becomes the hunt, so its kill is looted
-- and counted like one we opened. No 'kill' is sent: the fight is already on. A mob we are
-- told to leave alone (excluded, party, never) is still only waited out.
function B.take_on(name)
  if not S.on or S.paused or S.seek or S.step or S.adrift > 0 then return false end
  if B.hunting or B.resting or B.parking then return false end
  if here and (RR[here] == "pass" or RR[here] == "rest") then return false end
  if not fightable(name, false) then return false end
  B.target = { name = name, kw = keyword(name) or "" }
  B.hunting = true
  B.hunt_at = now
  B.live_at = now
  B.foes = {}
  if S.timer then scrye.cancel(S.timer) ; S.timer = nil end
  note("attacked by " .. name .. " - fighting it")
  return true
end

-- Which mob a kill of the hunt was: the target, unless the blow names another one exactly -
-- on the roster, or among those that joined the fight. The blow's wording can differ from
-- the roster's ("Wiremouth" for "Wiremouth guard"), so a name that is nobody's is the target's.
function B.killed(victim)
  local t = B.target and B.target.name
  local key = bare(victim)
  if key == "" or not t then return t end
  if key == bare(t) and t ~= B.target.try then return t end
  for _, name in ipairs(B.mobs) do if bare(name) == key then return name end end
  -- a spawn is only known by the word it was tried with: the blow names it better
  return B.foes[key] or (not B.target.try or t ~= B.target.try) and t or nil
end

-- ---------- combat we did not start: wait it out ----------
-- Char.Combat active means something is on us - our own attack or an aggro mob's. Either
-- way no steps go out until it ends; when it ends and we were hunting, the hunt continues
-- (the killblow trigger usually gets there first; this is the net under it).
local function on_combat(json)
  local ok, c = pcall(scrye.json.decode, json)
  if not ok or type(c) ~= "table" then return end
  -- A named attacker is a fight. Rounds count per ATTACKER and start at 0: the 23 Oct
  -- capture opens every fight - and every new attacker joining one - at rounds 0 with the
  -- attacker's name and HP, then 1, 2... 1.11 and earlier wanted rounds > 0, so a fight's
  -- first seconds (and a second mob joining in) read as no fight: the hunt never engaged,
  -- the watchdog gave the live target up and 'kill' went out at the next mob (Joakim,
  -- 8 Nov 2026: "You turn to attack Red Veil" mid-fight with Dagger Jack). The end is the
  -- empty payload; a terminal that keeps the name but reports its HP dead/0 is an end too,
  -- and a fight that just goes quiet ends on the shelf life (CC_STALE).
  local hp = c.attacker_hp
  local dead = hp == 0 or hp == "0" or tostring(hp or ""):lower() == "dead"
  local active = tostring(c.attacker or "") ~= ""
    and ((tonumber(c.rounds) or 0) > 0 or not dead)
  CC.seen = true
  CC.active = active
  if active then CC.at = now end
  local took = active and B.take_on(tostring(c.attacker))
  if active then B.foes[bare(c.attacker)] = tostring(c.attacker) end
  -- the hunt's 'kill' became a fight: from here on only the fight's END resumes the hunt
  if active and B.hunting then
    B.engaged = true
    -- a spawn we tried is there: from here on it goes by the name the server gives it
    if B.target and B.target.try and tostring(c.attacker):lower():find(B.target.try, 1, true) then
      B.target.name = tostring(c.attacker)
    end
  end
  local was = S.fighting
  S.fighting = active
  if active and not was and S.on and S.seek then
    note("attacked - the search walks on")
  elseif active and not was and S.on then
    if S.timer then scrye.cancel(S.timer) ; S.timer = nil end
    if not took then note("combat - patrol waiting for it to end") end
  elseif was and not active and S.on and S.seek then
    -- nothing to resume: the search never stopped for it
  elseif was and not active and S.on and not S.paused then
    if B.hunting then
      -- a spawn's fight that ended with no kill: it is on no roster to be found again, so
      -- it is asked for once more ("There is no X here" if it fled)
      if B.target and B.target.try then table.insert(B.tries, 1, B.target.try) end
      B.engaged = false          -- the fight is over: resume_hunt takes it from here
      B.live_at = now
      breathe(resume_hunt)
    else
      note("combat over - patrol resuming")
      schedule_step()
    end
  end
  draw()
end

-- ---------- excludes (stored now, enforced by the phase-3 kill loop) ----------
local function excludes_here() return S.lock and X[S.lock] or nil end
-- the compendium's 'avoid' monsters in this area, sorted, or nil when there are none
local function avoided_here()
  local av = S.lock and AV[S.lock]
  if not av then return nil end
  local list = {}
  for k in pairs(av) do list[#list + 1] = k end
  if #list == 0 then return nil end
  table.sort(list)
  return list
end

local function exclude(name)
  if not S.lock then note("not standing in a named area - excludes are per area") return end
  name = name:lower()
  X[S.lock] = X[S.lock] or {}
  for _, e in ipairs(X[S.lock]) do
    if e == name then note("'" .. name .. "' is already excluded in " .. S.lock) return end
  end
  table.insert(X[S.lock], name)
  dirty = true ; save()
  note("excluded in " .. S.lock .. ": " .. name .. " (substring match, case-insensitive)")
  draw()
end

local function after_add(cmd)
  C.after[#C.after + 1] = cmd
  dirty = true ; save() ; draw()
  note(string.format("after each kill, %d%s: '%s'", #C.after,
    #C.after == 1 and "st" or #C.after == 2 and "nd" or #C.after == 3 and "rd" or "th", cmd))
end
local function after_del(i)
  local gone = C.after[i] and table.remove(C.after, i)
  if not gone then return end
  dirty = true ; save() ; draw()
  note("after-kill command removed: '" .. gone .. "'")
end

local function noloot_here() return S.lock and NL[S.lock] or nil end
local function noloot_add(name)
  if not S.lock then note("not standing in a named area - no-loot is per area") return end
  name = name:lower()
  NL[S.lock] = NL[S.lock] or {}
  for _, e in ipairs(NL[S.lock]) do
    if e == name then note("'" .. name .. "' already gets no after-kill commands in " .. S.lock) return end
  end
  table.insert(NL[S.lock], name)
  dirty = true ; save()
  note("no loot in " .. S.lock .. ": " .. name .. " - the after-kill commands skip it (substring, case-insensitive)")
  draw()
end
local function noloot_drop(name)
  if not S.lock or not NL[S.lock] then note("nothing is on the no-loot list here") return end
  name = name:lower()
  for i, e in ipairs(NL[S.lock]) do
    if e == name then
      table.remove(NL[S.lock], i)
      if #NL[S.lock] == 0 then NL[S.lock] = nil end
      dirty = true ; save()
      note("'" .. name .. "' gets the after-kill commands again in " .. S.lock)
      draw()
      return
    end
  end
  note("'" .. name .. "' is not on the no-loot list here")
end

local function prefer_here() return S.lock and PF[S.lock] or nil end
local function prefer_add(name)
  if not S.lock then note("not standing in a named area - preferences are per area") return end
  name = name:lower()
  PF[S.lock] = PF[S.lock] or {}
  for _, e in ipairs(PF[S.lock]) do
    if e == name then note("'" .. name .. "' is already preferred in " .. S.lock) return end
  end
  table.insert(PF[S.lock], name)
  dirty = true ; save()
  note("preferred in " .. S.lock .. ", in order: " .. table.concat(PF[S.lock], ", "))
  draw()
end
local function prefer_drop(name)
  if not S.lock or not PF[S.lock] then note("nothing is preferred here") return end
  name = name:lower()
  for i, e in ipairs(PF[S.lock]) do
    if e == name then
      table.remove(PF[S.lock], i)
      if #PF[S.lock] == 0 then PF[S.lock] = nil end
      dirty = true ; save() ; draw()
      note("'" .. name .. "' no longer preferred in " .. S.lock)
      return
    end
  end
  note("'" .. name .. "' is not preferred here")
end

function SP.here() return S.lock and SP.areas[S.lock] or nil end
function SP.add(name)
  if not S.lock then note("not standing in a named area - spawns are per area") return end
  name = name:lower()
  if not name:match("^%a[%a '%-]*$") then note("a spawn is the word you would kill it by, e.g. 'farmk spawn valkyrie'") return end
  SP.areas[S.lock] = SP.areas[S.lock] or {}
  for _, e in ipairs(SP.areas[S.lock]) do
    if e == name then note("'" .. name .. "' is already tried after kills in " .. S.lock) return end
  end
  table.insert(SP.areas[S.lock], name)
  dirty = true ; save()
  note("tried once a room is cleared in " .. S.lock .. ", before walking on: " .. table.concat(SP.areas[S.lock], ", "))
  draw()
end
function SP.drop(name)
  name = name:lower()
  for i, e in ipairs(SP.here() or {}) do
    if e == name then
      table.remove(SP.areas[S.lock], i)
      if #SP.areas[S.lock] == 0 then SP.areas[S.lock] = nil end
      dirty = true ; save() ; draw()
      note("'" .. name .. "' no longer tried after kills in " .. S.lock)
      return
    end
  end
  note("'" .. name .. "' is not on the spawn list here")
end
local function always_add(who)
  for _, m in ipairs(AL) do if m == who then note("'" .. who .. "' is already on the always-list") return end end
  AL[#AL + 1] = who
  dirty = true ; save() ; draw()
  note("attacked even with a stranger in the room: " .. table.concat(AL, ", "))
end
local function always_drop(who)
  for i, m in ipairs(AL) do if m == who then table.remove(AL, i) break end end
  dirty = true ; save() ; draw()
  note(#AL > 0 and ("always-list: " .. table.concat(AL, ", ")) or "always-list empty")
end

-- Room rules, the one way they change - the typed verb, the map's menu and the panel's
-- table all come here. An avoided room drops out of the fence at once: a patrol standing
-- in it walks out on the next step, and a route through it is re-found around it.
local function room_rule(num, rule)
  local old = RR[num]
  RR[num] = rule
  dirty = true ; save()
  local name = G[num] and G[num].name or ("room " .. num)
  if rule == "avoid" then note(name .. " (" .. num .. "): the patrol will never enter it")
  elseif rule == "pass" then note(name .. " (" .. num .. "): the patrol may pass through, never fights there")
  elseif rule == "rest" then note(name .. " (" .. num .. "): the patrol rests here when a floor is reached (and never fights here)")
  elseif old then note(name .. " (" .. num .. "): rule cleared")
  else note(name .. " (" .. num .. ") had no rule") end
  draw()
end

-- The party list, the two ways it changes - the typed verb and the panel both come here.
-- A change re-reads the room: the player already standing here stops (or starts) being a
-- stranger the moment the list changes, not on the next Room.Contents.
local function party_recount()
  B.player = false
  for _, name in ipairs(B.players or {}) do if not in_party(name) then B.player = true end end
  if B.owner and in_party(B.owner) then B.owner = nil end
end
MEM.changed = function() party_recount() ; draw() end

local function party_add(who)
  for _, m in ipairs(PT) do if m == who then note("'" .. who .. "' is already in the party list") return end end
  PT[#PT + 1] = who
  party_recount()
  dirty = true ; save() ; draw()
  note("party: " .. table.concat(PT, ", "))
end

local function party_drop(who)
  for i, m in ipairs(PT) do if m == who then table.remove(PT, i) break end end
  party_recount()
  dirty = true ; save() ; draw()
  note("party: " .. (#PT > 0 and table.concat(PT, ", ") or "(empty)"))
end

-- The never-list, the two ways it changes - the typed verb and the panel both come here.
local function never_add(who)
  for _, m in ipairs(NV) do if m == who then note("'" .. who .. "' is already on the never-list") return end end
  NV[#NV + 1] = who
  dirty = true ; save() ; draw()
  note("never attacked anywhere: " .. table.concat(NV, ", "))
end

local function never_drop(who)
  for i, m in ipairs(NV) do if m == who then table.remove(NV, i) break end end
  dirty = true ; save() ; draw()
  note("never-list: " .. (#NV > 0 and table.concat(NV, ", ") or "(empty)"))
end

local function include(name)
  if not S.lock or not X[S.lock] then note("nothing is excluded here") return end
  name = name:lower()
  for i, e in ipairs(X[S.lock]) do
    if e == name then
      table.remove(X[S.lock], i)
      if #X[S.lock] == 0 then X[S.lock] = nil end
      dirty = true ; save()
      note("no longer excluded in " .. S.lock .. ": " .. name)
      draw()
      return
    end
  end
  note("'" .. name .. "' was not excluded here - 'farmk excludes' lists what is")
end

-- ---------- commands ----------
local function area_rooms(name)
  local n = 0
  for _, r in pairs(G) do if r.area == name then n = n + 1 end end
  return n
end

-- 'farmk area' / the Read area button (1.7.0): read the area in without starting - the
-- mapper hands over its rooms, the lock is set, and the note says what the patrol would
-- work with. Then set the excludes, the preferences and the settings for THIS area, and
-- press Start when it is right.
local function read_area()
  if S.on then note("patrolling " .. tostring(S.lock) .. " already - 'farmk stop' first") return end
  if not here or not G[here] then
    note("we are not anywhere yet - walk one room and try again")
    return
  end
  local area = G[here].area
  if not named_area(area) then
    note("this room is in no named area - town and the realms are not - and an area is what a patrol stays inside.")
    note("  Walk into one: the map takes its name from the MUD's 'rating'. For a place without a name:")
    note("  mapk border <dir> at each way out, then mapk area all <name> inside")
    return
  end
  -- (the lock already follows you off patrol - see on_room_info - so it is this area)
  scrye.emit("map.query.area", scrye.json.encode({ area = area }))
  note(string.format("%s read in - %d explored room(s). Not patrolling yet:", area, area_rooms(area)))
  note("  set excludes (click a mob on the roster, or the Mobs tab) and settings, then Start.")
  local ex = excludes_here()
  if ex then note("  already excluded here: " .. table.concat(ex, ", ")) end
  draw()
end

local function start()
  if S.on then note("already patrolling - 'farmk stop' first") return end
  if not here or not G[here] then
    note("we are not anywhere yet - walk one room and try again")
    return
  end
  local area = G[here].area
  if area == "" or area:lower() == "unknown" then
    note("this room is in no named area - town and the realms are not - and an area is what a patrol stays inside.")
    note("  Walk into one: the map takes its name from the MUD's 'rating'. For a place without a name:")
    note("  mapk border <dir> at each way out, then mapk area all <name> inside")
    return
  end
  if (C.hp_start > 0 or C.hp_panic > 0) and get_hp() == nil then
    note("an HP floor is set (farmk hp) but no HP feed has spoken - no MIP vitals.")
    note("  refusing to start: a floor with no number behind it is no floor. 'farmk hp 0 0' turns it off.")
    return
  end
  S.on = true ; S.paused = false ; S.lock = area ; S.visited = 0 ; S.step = nil
  B.skip = {} ; B.kwidx = {} ; B.tries = {}
  scrye.emit("mdb.query.tagged", '{ "tag": "avoid" }')   -- the compendium, if it is there, answers at once
  S.swept = false ; S.nowhere = nil
  S.held_on = nil
  S.started = now ; S.ended = nil
  XP.run0 = XP.seen and XP.xp or nil ; XP.run1 = nil   -- the run's gain counts from here
  last_kill_at = now
  B.kills = 0 ; B.hunting = false ; B.parked = false ; B.resting = false
  -- Ask the mapper what it knows about this area; its answer (map.area.rooms) arrives
  -- before this emit returns - events dispatch in-process - so the note below already
  -- counts the adopted rooms.
  scrye.emit("map.query.area", scrye.json.encode({ area = area }))
  note(string.format("patrolling %s - %d explored room(s). The fence is the explored map:",
                     area, area_rooms(area)))
  note("  only rooms you have stood in, only in this area. 'farmk stop' stops it; so does")
  note("  moving yourself, or anything moving you.")
  do
    local out = 0
    for num, g in pairs(G) do if g.area == area and RR[num] ~= "avoid" then out = out + 1 end end
    local near = #(survey() or {})
    out = out - 1 - near
    -- none reachable at all is said by the first step, which finds nowhere to go
    if out > 0 and near > 0 then
      note(string.format("  %d of them cannot be reached from here by a way the map knows - 'mapk explore area' finds the ways.", out))
    end
  end
  schedule_step()
  draw()
end

-- 'farmk seek <name>' (1.9.0, Joakim 20 Oct 2026): walk the area looking for a player -
-- "it wouldn't stop to fight mobs, just keeps going until it finds the person". The
-- patrol's own chassis (the fence, every step confirmed by the room it lands in), with no
-- targets, no stopping for a fight something else starts and no resting on the HP floors,
-- steps sent a few at a time ('farmk seek burst'), steered toward the players the
-- line-of-sight grid shows, and stopped by Room.Contents naming them. A running patrol
-- turns into the search; otherwise one starts here.
local SEEK_MAX = 30       -- characters of a name a search uses (the panel box is that wide)
local function seek(name)
  name = tostring(name or ""):lower():gsub("^%s+", ""):sub(1, SEEK_MAX):gsub("%s+$", "")
  if name == "" then return end
  for _, pn in ipairs(B.players or {}) do
    local was = S.seek ; S.seek = name
    local hit = is_sought(pn)
    S.seek = was
    if hit then note(name .. " is right here - nothing to search for") return end
  end
  if S.on then
    S.seek = name
    B.hunting = false ; B.target = nil
    S.swept = false
    note(string.format("searching %s for %s - fighting nothing, stopping when they are found", S.lock, name))
    draw()
    return
  end
  S.seek = name
  start()
  if not S.on then S.seek = nil return end      -- start refused, and said why
  note(string.format("  searching for %s - fighting nothing, walking on when attacked, %d step(s)", name, C.seek_burst))
  note("  at a time; stopping when they are in the room. 'farmk stop' ends the search.")
  draw()
end

-- 'farmk go <area>': ask the mapper (map.goto) to walk us into the area, and start the
-- patrol on arrival. The farmer does not walk this itself - long-haul routing is the
-- mapper's craft, and the walk contract already reports exactly one of arrived/stopped.
-- The mapper picks the NEAREST room whose area matches what you typed (substring,
-- case-insensitive), so the patrol locks to whatever exact area you land in - 'farmk go
-- smurf' can land in Smurfland 2 if that is closer, and the start note names it.
local function travel(area)
  if T.going then note("already traveling to '" .. T.going .. "' - 'farmk stop' cancels it") return end
  if S.on then stop_patrol(nil) ; note("patrol stopped - traveling first") end
  T.going = area
  -- Armed BEFORE the ask: the mapper answers during the emit (events dispatch in-process),
  -- so by the time the emit returns, an answering mapper has already cancelled this. Only
  -- silence - no mapper loaded, or one too old to know map.goto - lets it fire.
  T.quiet = scrye.after(2, function()
    T.quiet = nil
    if T.going then
      T.going = nil
      note("no mapper answered - is the map plugin loaded?")
      draw()
    end
  end)
  note("asking the mapper for a walk to '" .. area .. "' - the patrol starts on arrival")
  scrye.emit("map.goto", scrye.json.encode({ area = area }))
  draw()
end

local function travel_answered()
  if T.quiet then scrye.cancel(T.quiet) ; T.quiet = nil end
end

-- The kill log's PLACE for a room (Joakim, 23 Sep 2026: "megacity floor 30 would be one
-- log and floor 40 would be another"): the area, and the floor or level when the room's
-- name carries one - every Megacity floor is area "Megacity" to the server, but its rooms
-- say "Central Plaza Open Core floor 30" / "Floor 30   Elevator Lobby".
local function place_of(num)
  local r = num and G[num]
  if not r then return "unknown" end
  local area = tostring(r.area or "")
  if area == "" then area = "unknown" end
  local name = tostring(r.name or ""):lower()
  local fl = name:match("floor%s*(%-?%d+)")
  if fl then return area .. " floor " .. fl end
  local lv = name:match("level%s*(%-?%d+)")
  if lv then return area .. " level " .. lv end
  return area
end

-- 198923091820 -> "198.9G": the feed's numbers are too big to read whole
local function big(n)
  n = tonumber(n) or 0
  local a = math.abs(n)
  if a >= 1e9 then return string.format("%.1fG", n / 1e9) end
  if a >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if a >= 1e4 then return string.format("%.1fk", n / 1e3) end
  return string.format("%d", math.floor(n + 0.5))
end

-- the run's XP gain: live while patrolling, frozen at the stop; nil before any feed
local function run_xp()
  if not XP.run0 then return nil end
  return (XP.run1 or XP.xp) - XP.run0
end

local function xp_line()
  if not XP.seen then return nil end
  local parts = { XP.per_hour > 0 and ("~" .. big(XP.per_hour) .. "/h") or "rate after 10m", "~+" .. big(XP.gain30) .. " in 30m" }
  local lv = scrye.k3.xp
  if lv and tonumber(lv.next) and tonumber(lv.start) and lv.next > lv.start then
    -- start and next are what the levels cost, and the total is all you have: a level 17 with
    -- 482,615,152 XP and costs of 47,000 and 67,000 (Keyser, 26 Dec 2026) is not at 2,412,840%
    local level, pct = math.floor(tonumber(lv.level) or 0), math.floor((lv.xp - lv.start) * 100 / (lv.next - lv.start))
    parts[#parts + 1] = pct >= 100 and string.format("level %d, enough for the next", level)
      or string.format("level %d, %d%%", level, math.max(0, pct))
  end
  local r = run_xp()
  if r then
    parts[#parts + 1] = "run ~+" .. big(r) .. (B.kills > 0 and (" (" .. big(r / B.kills) .. "/kill)") or "")
  elseif XP.base then
    parts[#parts + 1] = "+" .. big(XP.xp - XP.base) .. " since load"
  end
  return table.concat(parts, " - ")
end

local function status()
  note("phase 2 - the chassis: patrols, fences, waits out combat. The kill loop is phase 3.")
  if T.going then note("  traveling to '" .. T.going .. "' - the patrol starts on arrival") end
  if S.on then
    if S.seek then note("  searching for " .. S.seek .. " - fighting nothing") end
    note(string.format("  patrolling %s%s%s%s - %d room(s), %d visited, %d kill(s) this run",
      S.lock, S.paused and " (PAUSED)" or "", S.fighting and " (in combat)" or "",
      B.resting and " (resting)" or "", area_rooms(S.lock), S.visited, B.kills))
    local why = blocker()
    if why then note("  waiting: " .. why) end
  elseif here and G[here] then
    note(string.format("  off. Standing in %d %s [%s] - %d explored room(s) in this area",
      here, G[here].name, G[here].area, area_rooms(G[here].area)))
  else
    note("  off, and not anywhere yet")
  end
  if TALLY.kills > 0 then
    local ks = {}
    for k in pairs(TALLY.by) do ks[#ks + 1] = k end
    table.sort(ks, function(a, b) return TALLY.by[a] > TALLY.by[b] end)
    local parts = {}
    for _, k in ipairs(ks) do parts[#parts + 1] = k .. " " .. TALLY.by[k] end
    note(string.format("  tally: %d kill(s) since load or 'farmk log clear', patrolling or not (%s)", TALLY.kills, table.concat(parts, ", ")))
  end
  if xp_line() then note("  XP: " .. xp_line()) end
  local rooms = 0 ; for _ in pairs(G) do rooms = rooms + 1 end
  if MAP.heard then
    note(string.format("  graph: %d room(s) in hand this session - the map plugin keeps the map, and hands an area over when you stand in it", rooms))
  else
    note(string.format("  graph: %d room(s) stood in, across all areas", rooms))
  end
  local ex = excludes_here()
  if ex then note("  excluded here: " .. table.concat(ex, ", ")) end
  local hp = get_hp()
  note(string.format("  HP %s - floors: start %s, panic %s%s",
    hp and (hp .. "%") or "unknown (no feed)",
    C.hp_start > 0 and (C.hp_start .. "%") or "off",
    C.hp_panic > 0 and (C.hp_panic .. "%") or "off",
    C.panic_cmd ~= "" and (" -> '" .. C.panic_cmd .. "'") or ""))
end

farm_cmd = function(args)
    args = tostring(args or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local verb, rest = args:match("^(%S*)%s*(.*)$")
    verb = verb:lower()
    if verb == "" or verb == "status" then status()
    elseif verb == "start" then start()
    elseif (verb == "seek" or verb == "find") and rest:lower():match("^burst") then
      local n = tonumber(rest:match("(%d+)%s*$"))
      if not n then
        note("farmk seek burst <n>   steps a search sends at once (now " .. C.seek_burst .. "; 1 = one at a time)")
      else
        C.seek_burst = math.max(1, math.min(6, math.floor(n))) ; dirty = true ; save()
        note("a search now sends " .. C.seek_burst .. " step(s) at once")
      end
    elseif verb == "seek" or verb == "find" then
      if rest == "" then
        note(S.seek and ("searching for " .. S.seek .. " in " .. tostring(S.lock) .. " - 'farmk stop' ends it")
                    or "farmk seek <name>   walk this area's explored rooms until that player is found")
      else seek(rest) end
    elseif verb == "area" or verb == "read" then read_area()
    elseif verb == "go" then
      if rest == "" then note("farmk go <area>   travel there (the mapper walks), then lock and start")
      else travel(rest) end
    elseif verb == "stop" then
      local did = false
      if T.going then
        T.going = nil
        travel_answered()
        scrye.emit("map.stop", "{}")           -- take the mapper's walk down with the trip
        note("travel cancelled")
        did = true
      end
      if S.on then stop_patrol(nil) ; note("patrol stopped") ; did = true end
      if not did then note("not patrolling") end
    elseif verb == "pause" then
      if not S.on then note("not patrolling") return end
      S.paused = not S.paused
      if S.paused then
        if S.timer then scrye.cancel(S.timer) ; S.timer = nil end
        note("patrol PAUSED - 'farmk pause' again to continue")
      else
        note("patrol resuming")
        schedule_step()
      end
      draw()
    elseif verb == "pace" then
      local n = tonumber(rest)
      if rest:lower() == "fast" then n = 0 end
      if not n or n < 0 then note("farmk pace <seconds> - currently " .. (C.pace == 0 and "0 (fast)" or C.pace) .. "; 0 = fast") return end
      C.pace = math.floor(n) ; dirty = true ; save() ; draw()
      if C.pace == 0 then note("pace: fast - each step as soon as the room has shown (its prompt)")
      else note("pace: one step every " .. C.pace .. "s (after each arrival)") end
    elseif verb == "delay" or verb == "breath" then
      -- The after-kill delay: how long the patrol stands over a body before the after-kill
      -- commands and the next mob - the time your own looting/skinning triggers get. Tenths
      -- of a second are kept; 0 is allowed (the next tick), 30 is the ceiling.
      local n = tonumber(rest)
      if not n or n < 0 or n > MAX_BREATH then
        note(string.format("farmk delay <seconds> - after each kill, 0 to %d (now %gs; default 2)", MAX_BREATH, C.breath))
        return
      end
      C.breath = math.floor(n * 10 + 0.5) / 10 ; dirty = true ; save() ; draw()
      note(string.format("after-kill delay: %gs - then the after-kill commands and the next mob", C.breath))
    elseif verb == "never" then
      if rest == "" then
        note(#NV > 0 and ("never attacked anywhere: " .. table.concat(NV, ", "))
                      or "never-list empty - 'farmk never <name>' adds. Guild followers go here:")
        if #NV == 0 then note("  a warband (or any guild's cousin of one) is mob-typed and follows you everywhere") end
      elseif rest:sub(1, 1) == "-" then
        never_drop((rest:sub(2):lower():gsub("^%s+", "")))
      else
        never_add(rest:lower())
      end
    elseif verb == "mine" then
      -- killers whose kills count as yours (the hird by default)
      if rest ~= "" then
        local minus = rest:sub(1, 1) == "-"
        local name = (minus and rest:sub(2) or rest):lower():gsub("^%s+", ""):gsub("%s+$", "")
        local at
        for i, n in ipairs(MINE) do if n == name then at = i end end
        if minus and at then table.remove(MINE, at)
        elseif not minus and not at and name ~= "" then MINE[#MINE + 1] = name end
        scrye.store.set("mine", table.concat(MINE, "\n"))
      end
      note((#MINE > 0 and ("kills counted as yours: " .. table.concat(MINE, ", ")) or "only your own blows count as yours")
        .. (ME ~= "" and (" (and " .. ME .. ", you)") or "") .. " - 'farmk mine <name>' adds, '-<name>' drops")
    elseif verb == "members" then
      if MEM.cmd == "" then note("this MUD's party list is not read - 'farmk party <name>' adds a member")
      elseif rest == "on" or rest == "off" then
        MEM.on = rest == "on"
        scrye.store.set("members", MEM.on and "1" or "0")
        if not MEM.on then MEM.list, MEM.at = {}, nil ; MEM.changed() end
        note(MEM.on and "the party is read from 'members' when an unknown player is in the way"
                    or "'members' is not sent - only 'farmk party' names count")
        draw()
      else
        MEM.ask(function()
          note(#MEM.list > 0 and "in the party: " .. table.concat(MEM.list, ", ") or "'members' named nobody - are you in a party?")
        end)
      end
    elseif verb == "party" then
      if rest == "" then
        note(#PT > 0 and ("party (players who are not strangers): " .. table.concat(PT, ", "))
                      or "party list empty - 'farmk party <name>' adds real player party members")
        if #MEM.list > 0 then note("  and from 'members': " .. table.concat(MEM.list, ", ")) end
      elseif rest:sub(1, 1) == "-" then
        party_drop((rest:sub(2):lower():gsub("^%s+", "")))
      else
        party_add(rest:lower())
      end
    elseif verb == "rest" then
      local below, secs = rest:match("^(%d+)%s+(%d+)$")
      if not below then
        note(string.format("farmk rest <seid floor> <seconds>  (now: %s)",
             C.rest_below > 0 and (C.rest_below .. " for " .. C.rest_secs .. "s") or "off"))
        note("farmk rest 0 0    switches it off")
      else
        C.rest_below, C.rest_secs = tonumber(below), math.max(5, tonumber(secs))
        if C.rest_below == 0 then note("resting off")
        else note(string.format("resting %ds whenever Seid drops under %d", C.rest_secs, C.rest_below)) end
        dirty = true ; save() ; draw()
      end
    elseif verb == "hp" then
      local start_, panic, resume = rest:match("^(%d+)%s+(%d+)%s+(%d+)$")
      if not start_ then start_, panic = rest:match("^(%d+)%s+(%d+)$") ; resume = start_ and tostring(C.hp_resume) end
      if not start_ then start_ = rest:match("^(%d+)$") ; panic = start_ and tostring(C.hp_panic) ; resume = start_ and tostring(C.hp_resume) end
      if not start_ then
        note(string.format("farmk hp <start%%> [<panic%%>] [<resume%%>]   (now: start %s, panic %s, resume %s)",
             C.hp_start > 0 and (C.hp_start .. "%") or "off", C.hp_panic > 0 and (C.hp_panic .. "%") or "off",
             C.hp_resume > 0 and (C.hp_resume .. "%") or "at start%"))
        note("  under start%, no new fight and no step - it rests like the Seid floor, at the rest room if the")
        note("  fence has one ('farmk room <n> rest'); under panic% a fight is abandoned: a notify, 'farmk panic <cmd>'")
        note("  if set, then the rest room - or the patrol stops if there is none. A rest ends at resume%. 0 = off")
      else
        C.hp_start, C.hp_panic, C.hp_resume = math.min(100, tonumber(start_)), math.min(100, tonumber(panic)), math.min(100, tonumber(resume))
        dirty = true ; save() ; draw()
        note(string.format("HP floors: start below %s, panic below %s, rest until %s",
             C.hp_start > 0 and (C.hp_start .. "%") or "off", C.hp_panic > 0 and (C.hp_panic .. "%") or "off",
             C.hp_resume > 0 and (C.hp_resume .. "%") or "start%"))
      end
    elseif verb == "sp" then
      local floor, resume = rest:match("^(%d+)%s+(%d+)$")
      if not floor then floor = rest:match("^(%d+)$") ; resume = floor and tostring(C.sp_resume) end
      if not floor then
        local sp = get_sp()
        note(string.format("farmk sp <floor%%> [<resume%%>]   (now: floor %s, resume %s; SP %s)",
             C.sp_start > 0 and (C.sp_start .. "%") or "off", C.sp_resume > 0 and (C.sp_resume .. "%") or "at floor%",
             sp and (sp .. "%") or "unknown - no usable char.vitals.sp/maxsp"))
      else
        C.sp_start, C.sp_resume = math.min(100, tonumber(floor)), math.min(100, tonumber(resume))
        dirty = true ; save() ; draw()
        note(string.format("SP floor: rest below %s, until %s",
             C.sp_start > 0 and (C.sp_start .. "%") or "off", C.sp_resume > 0 and (C.sp_resume .. "%") or "floor%"))
      end
    elseif verb == "log" then
      local low = rest:lower()
      -- 'farmk log session ...' reads this session's log instead of the all-time one
      local LOG, which = KL, "kill log"
      local sl = low:match("^session%s*(.-)$")
      if sl then LOG, which, low = SKL, "kill log this session", sl ; rest = rest:gsub("^%S+%s*", "") end
      if low == "clear" and not sl then
        KL = {} ; SKL = {} ; KLGEN = KLGEN + 1 ; TALLY = { kills = 0, by = {} } ; RECENT = {} ; dirty = true ; save() ; draw()
        note("kill log (every place) and tally cleared")
      elseif low == "clear here" and not sl then
        local place = place_of(here)
        KL[place] = nil ; SKL[place] = nil ; KLGEN = KLGEN + 1 ; dirty = true ; save() ; draw()
        note("kill log for " .. place .. " cleared")
      elseif low == "clear" or low == "clear session" then   -- 'farmk log clear session' / 'farmk log session clear'
        SKL = {} ; KLGEN = KLGEN + 1 ; TALLY = { kills = 0, by = {} } ; RECENT = {} ; draw()
        note("this session's kill log and tally cleared (the all-time log is kept)")
      elseif low == "view" or low == "view all" or low == "view session" then
        if low ~= "view" then KLV = low == "view session" and "session" or "all" ; dirty = true ; save() ; draw() end
        note("the panel shows the kill log " .. (KLV == "session" and "for this session" or "for all time")
             .. " ('farmk log view all|session')")
      else
        -- 'farmk log' = the place you stand in, 'farmk log all' = every place, 'farmk log <text>'
        -- = the places whose name contains it ("floor 40")
        local places = {}
        for place in pairs(LOG) do
          if (low == "all") or (low == "" and place == place_of(here))
             or (low ~= "" and low ~= "all" and place:lower():find(low, 1, true)) then
            places[#places + 1] = place
          end
        end
        table.sort(places)
        if #places == 0 then
          local others = 0 ; for _ in pairs(LOG) do others = others + 1 end
          note(which .. ": nothing for " .. (low == "" and place_of(here) or ("'" .. rest .. "'"))
               .. (others > 0 and (" - " .. others .. " other place(s), 'farmk log " .. (sl and "session " or "") .. "all'") or ""))
          return
        end
        for _, place in ipairs(places) do
          local t = LOG[place]
          local names = {}
          for name in pairs(t) do names[#names + 1] = name end
          table.sort(names, function(a, b) return t[a].kills > t[b].kills end)
          note(which .. ", " .. place .. " (" .. #names .. " mob(s)):")
          for _, name in ipairs(names) do
            local e = t[name]
            local timed = e.timed or e.kills
            note(string.format("  %-30s %4d kill(s)  avg fight %-5s", name, e.kills,
              timed > 0 and ((e.secs // timed) .. "s") or "-"))
          end
        end
      end
    elseif verb == "after" then
      local sub, arg = rest:match("^(%S+)%s*(.-)$")
      if rest == "" then
        if #C.after == 0 then note("farmk after add <command>   sent after each killing blow's breath, in the order added")
        else
          note(#C.after .. " after-kill command(s), in order:")
          for i, cmd in ipairs(C.after) do note(string.format("  %d. %s", i, cmd)) end
        end
        note("  'farmk after add <cmd>' / 'farmk after del <n>' / 'farmk after -' (clear all); 'farmk noloot <name>' skips a mob")
      elseif sub == "add" and arg ~= "" then
        after_add(arg)
      elseif sub == "del" and tonumber(arg) and C.after[tonumber(arg)] then
        after_del(tonumber(arg))
      elseif rest == "-" then
        C.after = {} ; dirty = true ; save() ; draw()
        note("after-kill commands cleared")
      elseif sub == "add" or sub == "del" then
        note("farmk after add <command> | farmk after del <n> | farmk after -")
      else
        -- the old one-command form still works: it becomes the whole list
        C.after = { rest } ; dirty = true ; save() ; draw()
        note("after each kill: '" .. rest .. "'  ('farmk after add' appends more)")
      end
    elseif verb == "prefer" then
      if rest == "" then
        local pf = prefer_here()
        if pf then note("preferred in " .. S.lock .. ", in order: " .. table.concat(pf, ", "))
        else note(S.lock and ("no preference in " .. S.lock .. " - the roster's own order") or "not in a named area - preferences are per area") end
      elseif rest:sub(1, 1) == "-" then prefer_drop((rest:sub(2):gsub("^%s+", "")))
      else prefer_add(rest) end
    elseif verb == "spawn" then
      if rest == "" then
        local sp = SP.here()
        note(sp and ("tried once a room is cleared in " .. S.lock .. ": " .. table.concat(sp, ", "))
          or "no spawns set here - 'farmk spawn <name>' tries 'kill <name>' once a room is cleared, before walking on")
      elseif rest:sub(1, 1) == "-" then SP.drop((rest:sub(2):gsub("^%s+", "")))
      else SP.add(rest) end
    elseif verb == "always" then
      if rest == "" then
        note(#AL > 0 and ("attacked even with a stranger in the room: " .. table.concat(AL, ", ")) or "always-list empty - 'farmk always <name>' adds a mob")
      elseif rest:sub(1, 1) == "-" then always_drop((rest:sub(2):gsub("^%s+", "")):lower())
      else always_add(rest:lower()) end
    elseif verb == "rota" then
      local sub, arg = rest:match("^(%S*)%s*(.-)$")
      sub = sub:lower()
      -- 'farmk rota here' / the Add this area button (1.12.0): the area you stand in, by
      -- the exact name the patrol locks to - which is the name the rotation looks itself
      -- up by, so a list built this way always knows where in it you are.
      if sub == "here" then
        local area = here and G[here] and G[here].area
        if not named_area(area) then
          note("rotation: you are not standing in a named area - walk into one, then add it")
          return
        end
        sub, arg = "add", area
      end
      if rest == "" then
        if #RT.areas == 0 then note("rotation: no areas - 'farmk rota add <area>' adds one; 'farmk rota on' turns it on")
        else
          note(string.format("rotation %s - %s; after %sa full circuit with no kill for %ds the next area is farmed",
            RT.on and "ON" or "off", table.concat(RT.areas, " -> "),
            RT.kills > 0 and (RT.kills .. " kill(s) in an area, or ") or "", RT.idle))
        end
      elseif sub == "add" and arg ~= "" then
        for _, a in ipairs(RT.areas) do if a:lower() == arg:lower() then note("'" .. a .. "' is already in the rotation") return end end
        RT.areas[#RT.areas + 1] = arg
        dirty = true ; save() ; draw()
        note("rotation: " .. table.concat(RT.areas, " -> "))
      elseif sub == "del" and arg ~= "" then
        for i, a in ipairs(RT.areas) do
          if a:lower() == arg:lower() then table.remove(RT.areas, i) ; dirty = true ; save() ; draw() ; note("rotation: " .. (#RT.areas > 0 and table.concat(RT.areas, " -> ") or "(empty)")) return end
        end
        note("'" .. arg .. "' is not in the rotation")
      elseif sub == "on" or sub == "off" then
        RT.on = sub == "on" ; dirty = true ; save() ; draw()
        note("rotation " .. (RT.on and "on" or "off"))
      elseif sub == "idle" and tonumber(arg) then
        RT.idle = math.max(30, tonumber(arg)) ; dirty = true ; save()
        note("rotation moves on after " .. RT.idle .. "s without a kill (once the circuit is done)")
      elseif sub == "kills" and tonumber(arg) then
        -- the kill quota (1.13.0, Joakim 19 Nov 2026: "so its not just going off if the
        -- area is empty"): that many kills by the patrol in an area and it moves on,
        -- whatever is still standing; 0 turns it off. The idle rule stays beside it.
        RT.kills = math.max(0, math.floor(tonumber(arg))) ; dirty = true ; save() ; draw()
        note(RT.kills > 0
          and string.format("rotation moves on after %d kill(s) in an area - or sooner, when it is farmed out (%ds without a kill once the circuit is done)", RT.kills, RT.idle)
          or "rotation kill quota off - it moves on only when an area is farmed out")
      else
        note("farmk rota add <area> | here | del <area> | on | off | idle <secs> | kills <n>")
      end
    elseif verb == "noloot" then
      if rest == "" then
        local nl = noloot_here()
        if nl then note("no loot in " .. S.lock .. ": " .. table.concat(nl, ", "))
        else note(S.lock and ("everything killed in " .. S.lock .. " gets the after-kill commands") or "not in a named area - no-loot is per area") end
      elseif rest:sub(1, 1) == "-" then noloot_drop((rest:sub(2):gsub("^%s+", "")))
      else noloot_add(rest) end
    elseif verb == "limit" then
      local n, unit = rest:lower():match("^(%d+)%s*(%a*)$")
      if rest == "" then
        note(string.format("farmk limit <N>m | <N>h | <N>k | -   (now: %s)", (C.limit_secs > 0 or C.limit_kills > 0)
          and ((C.limit_secs > 0 and (C.limit_secs // 60 .. " minute(s)") or "") .. (C.limit_secs > 0 and C.limit_kills > 0 and ", " or "")
               .. (C.limit_kills > 0 and (C.limit_kills .. " kill(s)") or "")) or "none"))
        note("  the patrol finishes its fight, parks in the rest room if this area has one, stops, and tells your phone")
      elseif rest == "-" then
        C.limit_secs, C.limit_kills = 0, 0
        note("run limit cleared")
      elseif n and (unit == "m" or unit == "min" or unit == "") then
        C.limit_secs = tonumber(n) * 60 ; note("run limit: " .. n .. " minute(s) from the start of the run")
      elseif n and unit == "h" then
        C.limit_secs = tonumber(n) * 3600 ; note("run limit: " .. n .. " hour(s) from the start of the run")
      elseif n and (unit == "k" or unit == "kills") then
        C.limit_kills = tonumber(n) ; note("run limit: " .. n .. " kill(s)")
      else
        note("farmk limit 45m | 2h | 50k | -")
      end
      draw()
    elseif verb == "panic" then
      if rest == "" then
        note("farmk panic <command>   one command sent at the panic floor (now: "
             .. (C.panic_cmd ~= "" and ("'" .. C.panic_cmd .. "'") or "none") .. "); 'farmk panic -' clears")
      else
        C.panic_cmd = rest == "-" and "" or rest
        dirty = true ; save() ; draw()
        note(C.panic_cmd ~= "" and ("at the panic floor: '" .. C.panic_cmd .. "'") or "panic command cleared")
      end
    elseif verb == "room" then
      local n, what = rest:match("^(%d+)%s*(%S*)$")
      n = tonumber(n)
      if not n then
        local list = {}
        for num, rule in pairs(RR) do list[#list + 1] = { num = num, rule = rule } end
        table.sort(list, function(a, b) return a.num < b.num end)
        if #list == 0 then note("no room rules - 'farmk room <n> avoid' never enters it, 'farmk room <n> pass' walks through without fighting; '-' clears")
        else
          note(#list .. " room rule(s):")
          for _, e in ipairs(list) do
            note(string.format("  %-6d %-30s %s", e.num, G[e.num] and G[e.num].name or "?",
              e.rule == "avoid" and "never enter" or e.rule == "rest" and "rest room" or "pass through, no fighting"))
          end
        end
      elseif what == "avoid" or what == "pass" or what == "rest" then
        room_rule(n, what)
      elseif what == "-" or what == "clear" then
        room_rule(n, nil)
      else
        note("farmk room <n> avoid | pass | rest | -")
      end
    elseif verb == "exclude" and rest ~= "" then exclude(rest)
    elseif verb == "include" and rest ~= "" then include(rest)
    elseif verb == "excludes" then
      local ex = excludes_here()
      if ex then note("excluded in " .. S.lock .. ": " .. table.concat(ex, ", "))
      else note(S.lock and ("nothing excluded in " .. S.lock)
                        or "not in a named area - excludes are per area") end
      local av = avoided_here()
      if av then note("tagged 'avoid' in the compendium, so left alone here too: " .. table.concat(av, ", ")) end
    elseif verb == "rooms" then
      -- The coverage report: what the fence holds, what the patrol can reach from here,
      -- and what it has visited this run. This is how "it only walks the same rooms" gets
      -- settled by numbers instead of by watching names scroll past - a patrolled area is
      -- MOSTLY re-walked spine on any circuit, which looks like an orbit from the outside.
      local area = S.lock or (here and G[here] and G[here].area) or nil
      if not area or area == "" then note("stand somewhere (or 'farmk start') first") return end
      local reach = {}
      do
        local order = survey()
        for _, num in ipairs(order or {}) do reach[num] = true end
        if here and G[here] and G[here].area == area then reach[here] = true end
      end
      local nums = {}
      for num, r in pairs(G) do if r.area == area then nums[#nums + 1] = num end end
      table.sort(nums)
      local visited, total = 0, #nums
      note(string.format("%s - %d explored room(s):", area, total))
      for _, num in ipairs(nums) do
        local r = G[num]
        local state
        if not S.on or S.lock ~= area then
          state = ""
        elseif not reach[num] then
          state = "  NO PATH inside the fence"
        elseif r.last > 0 or num == here then
          state = string.format("  visited this run%s", num == here and " (here)" or "")
        else
          state = "  not yet this run"
        end
        if r.last > 0 or num == here then visited = visited + 1 end
        note(string.format("  %d  %s%s", num, r.name, state))
      end
      if S.on and S.lock == area then
        note(string.format("  visited %d of %d this run", visited, total))
      end
    elseif verb == "wipe" and rest:lower() == "yes" then
      G = {} ; here = nil ; graph_dirty = true ; dirty = true ; save()
      MAP.asked = {}
      note(MAP.heard and "graph wiped - the map plugin hands an area over again when you next stand in it or start"
                      or "graph wiped - walk the area again to re-learn it")
      draw()
    elseif verb == "help" then
      note("farmk area       read this area in without starting - set excludes, then start")
      note("farmk start      lock to this area and patrol its explored rooms")
      note("farmk go <area>  travel there (the mapper walks), then lock and start")
      note("farmk seek <name>   search this area for a player - fights nothing, stops on finding them")
      note("farmk seek burst <n>   steps a search sends at once (default 3; 1 = one at a time)")
      note("farmk stop       stop; so does moving yourself or anything moving you")
      note("farmk pause      hand brake, toggles")
      note("farmk pace <s>   seconds between arrival and the next step, 0 = fast (now " .. C.pace .. ")")
      note(string.format("farmk delay <s>  seconds after each kill before the after-kill commands and the next mob (now %g)", C.breath))
      note("farmk exclude <name>   never attack this here (phase 3) - substring match")
      note("farmk room <n> avoid|pass|-   never enter that room / walk through but never fight there / clear")
      note("farmk include <name>   un-exclude")
      note("farmk excludes   list this area's excludes (and the compendium's 'avoid' tags here)")
      note("farmk party [<name>|-<name>]   real players whose presence is not a stranger's")
      note("farmk members [on|off]         the party from the game's 'members', read now or by itself")
      note("farmk mine [<name>|-<name>]    killers whose kills count as yours (default: hirdmadr, your hird)")
      note("farmk never [<name>|-<name>]   mobs never attacked anywhere - guild followers go here")
      note("farmk rest <seid> <secs>       sit out low Seid between fights")
      note("farmk hp <start%> [<panic%>]   no new fight or step under start%; abandon under panic%")
      note("farmk panic <cmd>              the one command sent at the panic floor ('-' clears)")
      note("farmk after <cmd>              sent after each kill's delay, e.g. get all from corpse ('-' clears)")
      note("farmk rooms      this area's rooms: reachable, visited this run, or cut off")
      note("farmk prefer <name> | -<name>   fought first in this area (in the order added)")
      note("farmk spawn <name> | -<name>   a mob a kill can bring out in this area: tried once the room is clear, before walking on")
      note("farmk always <name> | -<name>   attacked even with a stranger in the room")
      note("farmk rota add|del <area> | here | on|off | idle <s> | kills <n>   patrol areas in turn: on to the next once one is farmed out, or after <n> kills in it ('here' adds the area you stand in; kills 0 = off)")
      note("farmk log [all|<place>]   the kill log, all time; 'farmk log session [all|<place>]' this session only")
      note("farmk log view all|session   which of the two the panel shows; 'farmk log clear [here|session]'")
      note("farmk after add|del|-  farmk noloot <name>  farmk limit 45m|50k  farmk sp <floor>")
      note("farmk wipe yes   forget the graph")
    else
      note("don't know 'farmk " .. args .. "' - 'farmk help' lists what there is")
    end
end

scrye.addAlias{
  pattern = "^farmk(?:\\s+(.*))?$",
  regex = true,
  run = function(args) farm_cmd(args) end,
}

-- ---------- what stops us ----------
scrye.onCommand(function(cmd)
  local word = tostring(cmd or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
  if not DIRS[word] then return end
  if (ECHO[word] or 0) > 0 then ECHO[word] = ECHO[word] - 1 ; return end   -- one of ours echoing back
  if S.on then stop_patrol("you moved yourself") end
end)

-- Every kill SEEN is logged and tallied, patrol or no patrol - yours and your party's
-- (Joakim, 22 Sep 2026: "both mine and my party members' kills"). Two reports of one kill
-- can arrive: the text line ("You dealt the killing blow to X." / "<Name> dealt the
-- killing blow to X.") and, since the 23 Sep server, GMCP Room.Death { killer, name,
-- npc, corpse }. Whichever comes first counts; the other, arriving within KILL_PAIR
-- clock ticks for the same victim, is the same kill and only adds what it knows. That
-- pairing is also how the farmer learns your character's name - no GMCP package states
-- it: a "You dealt..." line paired with a Room.Death names you, the name is kept
-- ('me' in the store), and from then on a Room.Death whose killer is you counts as
-- yours even when no text line comes. A Room.Death with npc = false is a player's
-- death, not a kill, and is not tallied (npc arrives as 1 / 0).
-- The mob's name in the log is the roster name swung at when the patrol opened the fight
-- (the blow's own wording can differ), else Room.Death's name, else the blow's; the fight
-- is timed only when the patrol timed it, so an observed kill counts without skewing the
-- average. Only a fight the patrol opened moves its own counters.

local function victim_key(v)
  local k = tostring(v or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  k = k:gsub("^the ", ""):gsub("^an? ", "")
  return k
end

local function mob_label(v)
  local name = tostring(v or "?"):gsub("^[Tt]he ", ""):gsub("^[Aa]n? ", "")
  return name:sub(1, 1):upper() .. name:sub(2)
end

-- The given source's report of this victim, if one came within KILL_PAIR - taken out, so
-- a second kill of the same mob a moment later pairs with its own report.
local function take_pair(src, key)
  for i = #RECENT, 1, -1 do
    local r = RECENT[i]
    if now - r.at > KILL_PAIR then table.remove(RECENT, i)
    elseif r.src == src and r.key == key then table.remove(RECENT, i) ; return r end
  end
  return nil
end

local function learn_me(name)
  name = tostring(name or "")
  if name == "" or name == ME then return end
  ME = name
  scrye.store.set("me", ME)
  note("your character is " .. ME .. " (learned from a kill) - Room.Death kills by that name count as yours")
end

scrye.onGmcp("Char.XP", function(json)
  local ok, d = pcall(scrye.json.decode, json or "")
  if not ok or type(d) ~= "table" or tonumber(d.xp) == nil then return end
  XP.xp = tonumber(d.xp)
  XP.per_hour = tonumber(d.per_hour) or 0
  XP.gain30 = tonumber(d.gain30) or 0
  if not XP.seen then
    XP.seen = true
    XP.base = XP.xp
    if S.on and not XP.run0 then XP.run0 = XP.xp end   -- a run that began before the feed did
  end
end)

-- a killer whose kill is yours: you by name, or one of your own ('farmk mine')
local function is_mine(name)
  name = tostring(name or "")
  if name == "" then return false end
  if ME ~= "" and name == ME then return true end
  local low = name:lower()
  for _, n in ipairs(MINE) do if n == low then return true end end
  return false
end

local function tally(killer, kl)
  TALLY.kills = TALLY.kills + 1
  TALLY.first = TALLY.first or now
  TALLY.last = now
  TALLY.by[killer] = (TALLY.by[killer] or 0) + 1
  local place = place_of(here)
  KL[place] = KL[place] or {}
  local e = KL[place][kl] or { kills = 0, secs = 0, timed = 0 }
  e.kills = e.kills + 1
  KL[place][kl] = e
  -- and the session's own entry, which the all-time one carries along (e.sess) so a fight's
  -- time and XP land in both; save() writes only the fields it names, so it is never stored
  SKL[place] = SKL[place] or {}
  local se = SKL[place][kl] or { kills = 0, secs = 0, timed = 0 }
  se.kills = se.kills + 1
  SKL[place][kl] = se
  e.sess = se
  KLGEN = KLGEN + 1
  dirty = true
  -- The XP this kill was worth: Char.XP's xp now, a breath after the blow (the kill's
  -- own award lands just after it), minus xp when the fight began - every hit pays, so
  -- the fight's whole take is the mob's worth. The next fight counts from here, so a
  -- mob killed straight after another is not charged with the first one's XP.
  local base = nil      -- 3K: XP.fight0 is never set
  if XP.seen and base then
    XP.fight0 = nil
    scrye.after(1, function()
      e.xp = XP.xp - base
      se.xp = e.xp
      KLGEN = KLGEN + 1
      if not XP.fight0 then XP.fight0 = XP.xp end
      dirty = true
      draw()
    end)
  end
  return e
end

-- The patrol's own consequences of a kill it opened: the fight's time, its counters, the
-- breath, the after-chain, the next target. Runs once per kill, from whichever report
-- recognised it as yours first.
-- ---------- the corpse ----------
-- 3S Corpses, when it is loaded and switched on, decides what the corpse gets (coffin,
-- preserved, the follower, absorbed). It goes FIRST, straight after a kill of ours: the
-- loot stays on the ground when the corpse is dealt with (Joakim, 19 Dec 2026), so the
-- breath and the after-kill commands follow it. It is told `corpse.kill`; it answers
-- `corpse.busy` on the spot when it takes the corpse, and `corpse.done` when it has
-- finished - a few seconds at most, since it waits on the counts. The breath starts
-- after that. No answer (the plugin is not there, or is off) is no wait.
local CORPSE = { busy = false }
local CORPSE_WAIT = 12          -- seconds, then on regardless: a plugin that never answers must not stop the run
scrye.on("corpse.busy", function() CORPSE.busy = true end)
scrye.on("corpse.done", function() CORPSE.busy = false end)
-- 3S Loot, when it is loaded and on, picks things up by the area's rules (1.21.0). It is asked
-- the same way, after the corpse is dealt with - `loot.kill`, `loot.busy`, `loot.done` - and
-- the "loot" in corpse.kill tells it this kill is ours to hand over, not one to take up itself.
local LOOT = { busy = false }
local LOOT_WAIT = 15
scrye.on("loot.busy", function() LOOT.busy = true end)
scrye.on("loot.done", function() LOOT.busy = false end)
local function hand_over(who, event, data, secs, fn)
  who.busy = false
  scrye.emit(event, scrye.json.encode(data))
  if not who.busy then return fn() end
  local give_up = now + secs
  local function poll()
    if not who.busy or now >= give_up then who.busy = false ; return fn() end
    B.breath_until = math.max(B.breath_until, now + 1)     -- waiting on purpose, as in the breath
    scrye.after(0.5, poll)
  end
  poll()
end
local function corpse_handoff(mob, fn)
  scrye.emit("merc.bury", "{}")            -- 3S Mercenary, before anybody touches the corpse
  hand_over(CORPSE, "corpse.kill", { bot = "3k-farmer", loot = 1 }, CORPSE_WAIT, function()
    if not S.on or no_loot(mob) then return fn() end
    hand_over(LOOT, "loot.kill", { bot = "3k-farmer", mob = mob }, LOOT_WAIT, fn)
  end)
end

local function own_kill(e, victim, name)
  if e then
    local secs = math.max(0, now - (B.hunt_at or now))
    for _, x in ipairs({ e, e.sess }) do
      x.secs = x.secs + secs
      x.timed = (x.timed or 0) + 1
    end
    KLGEN = KLGEN + 1
  end
  B.hunt_at = now              -- another mob still in this fight is timed from here
  B.kills = B.kills + 1
  if B.target then B.target.try = nil end
  B.tries = { table.unpack(SP.here() or {}) }
  last_kill_at = now
  draw()
  local victim_name = name or tostring(victim or "")
  local function after_corpse()
    breathe(function()
      -- your own looting triggers went first, during the breath; the commands you asked
      -- for go now, in order, before the roster is consulted for the next mob - unless
      -- this mob is on the area's no-loot list ('farmk noloot <name>')
      if S.on and not no_loot(victim_name) then
        for _, cmd in ipairs(C.after) do scrye.send(cmd) end
      end
      resume_hunt()
    end)
  end
  -- the corpse first (3S Corpses, if it is there), then 3S Loot, then the breath and the looting
  if S.on then corpse_handoff(victim_name, after_corpse) else after_corpse() end
end

-- A kill seen here takes that mob off the roster at once (Joakim, 6 Oct 2026: after a kill
-- the patrol swung at three guards and the mob it had just killed, one "There is no X
-- here" each). The server's refreshed Room.Contents does come, but often after the breath
-- - the roster the hunt consulted still held the dead. Matched by name with the tags and
-- article stripped ("Wiremouth" is "Wiremouth {angry}"), one off the count; the refresh,
-- when it lands, replaces the roster wholesale anyway.
local function roster_key(name)
  local n = tostring(name or ""):gsub("%b[]", ""):gsub("%b{}", ""):gsub("%b()", "")
  return victim_key(n)
end
local function roster_drop_dead(victim)
  local key = roster_key(victim)
  if key == "" then return end
  for i, name in ipairs(B.mobs) do
    if roster_key(name) == key or roster_key(scrye.k3.key[name]) == key then
      local left = (B.count[name] or 1) - 1
      if left > 0 then B.count[name] = left
      else B.count[name] = nil ; table.remove(B.mobs, i) end
      return
    end
  end
end

scrye.addTrigger{ pattern = [[^(\S+) dealt the killing blow to (.+)\.]], regex = true, run = function(who, victim)
  who = tostring(who or "")
  local you = (who == "You" or who == "you")
  local mine = you or is_mine(who)
  local ours = mine and S.on and B.hunting
  local key = victim_key(victim)
  local m = take_pair("gmcp", key)
  if m then
    -- Room.Death already counted it. If it is yours, it moves the tally over to "you"
    -- when it had to count it under the name - and "You dealt..." learns your name.
    if mine then
      if you then learn_me(m.raw) end
      if m.killer ~= "you" then
        TALLY.by[m.killer] = (TALLY.by[m.killer] or 1) - 1
        if TALLY.by[m.killer] <= 0 then TALLY.by[m.killer] = nil end
        TALLY.by.you = (TALLY.by.you or 0) + 1
      end
    end
    if ours and not m.ours then own_kill(m.e, victim, B.killed(victim)) else draw() end
    return
  end
  local killer = mine and "you" or who
  local name = ours and B.killed(victim) or nil
  local kl = name or mob_label(victim)
  local e = tally(killer, kl)
  roster_drop_dead(victim)
  RECENT[#RECENT + 1] = { src = "text", key = key, at = now, killer = killer, e = e, ours = ours, you = you }
  if ours then own_kill(e, victim, name) else draw() end
end }

scrye.onGmcp("Room.Death", function(json)
  local ok, d = pcall(scrye.json.decode, json or "")
  if not ok or type(d) ~= "table" then return end
  -- a player died, not a kill. The server sends npc as a number (23 Sep capture:
  -- "npc": 1), so 0 is the false case; a boolean false is taken the same way.
  if d.npc == false or tonumber(d.npc) == 0 then return end
  local raw = tostring(d.killer or "")
  local key = victim_key(d.name)
  local m = take_pair("text", key)
  if m then
    -- the text line counted it; a "You dealt..." line names you through this killer
    if m.you then learn_me(raw) end
    return
  end
  local mine = is_mine(raw)
  local ours = mine and S.on and B.hunting
  local killer = mine and "you" or (raw ~= "" and raw or "someone")
  local name = ours and B.killed(d.name) or nil
  local kl = name or mob_label(d.name)
  local e = tally(killer, kl)
  roster_drop_dead(d.name)
  RECENT[#RECENT + 1] = { src = "gmcp", key = key, at = now, killer = killer, raw = raw, e = e, ours = ours }
  if ours then own_kill(e, d.name, name) else draw() end
end)

scrye.addTrigger{ pattern = [[^There is no (.+) here\.\s*$]], regex = true, run = function(what)
  -- We swung at a name the room no longer holds - it died to someone else, wandered off,
  -- or the roster was a beat stale. Drop it and consult the roster again.
  if not (S.on and B.hunting) then return end
  local gone = tostring(what or ""):lower()
  local t = B.target
  if t and t.kw == gone then
    -- the word we swung with is not one the parser takes for anything here. If the
    -- name has another word, try it next; when they are all spent the mob is not here
    -- under any name we can say, and it leaves the roster until the server refreshes it.
    -- That goes for EVERY roster name whose next swing is the same word: "There is no
    -- guard here" answers for "A guard {angry}" and "A guard [scratched]" alike, so one
    -- refusal spends it for all of them rather than one refusal each.
    local names = {}
    for _, name in ipairs(B.mobs) do
      if name == t.name or keyword(name) == gone then names[#names + 1] = name end
    end
    for _, name in ipairs(names) do
      local _, n = keyword(name)
      local i = (B.kwidx[name] or 1) + 1
      if i <= n then
        B.kwidx[name] = i
      else
        for j, m in ipairs(B.mobs) do if m == name then table.remove(B.mobs, j) break end end
      end
    end
  else
    for i, name in ipairs(B.mobs) do
      if name:lower():find(gone, 1, true) then table.remove(B.mobs, i) break end
    end
  end
  attack()
end }

scrye.addTrigger{ pattern = [[^You cannot go ]], regex = true, run = function()
  -- The graph promised an exit the room does not have. Drop the edge so it is not
  -- promised twice, and carry on - by-number verification means we know exactly where
  -- we still are.
  if not S.step then
    -- a refused burst's later step, refused too: one fewer still in flight
    if S.adrift > 0 then
      S.adrift = S.adrift - 1
      if S.adrift == 0 and S.on then schedule_step() end
    end
    return
  end
  local bad = S.step
  S.step = nil
  if here and G[here] then G[here].exits[bad.dir] = nil ; graph_dirty = true ; dirty = true end
  if S.on then
    if S.queue and #S.queue > 0 then
      -- the burst's later steps were already sent: they land (or are refused) from HERE,
      -- not from where they were planned. Take whatever they do, then replan.
      S.adrift, S.adrift_at = #S.queue, now
      S.queue = nil
      note("refused going " .. bad.dir .. " - edge dropped; " .. S.adrift
           .. " step(s) of the burst still in flight, replanning once they land")
      return
    end
    note("refused going " .. bad.dir .. " - edge dropped, picking another way")
    schedule_step()
  end
end }

scrye.onDisconnect(function() stop_patrol(nil) ; save() end)
scrye.onIdle(function() stop_patrol("idle guard") end)

-- ---------- the clock ----------
scrye.every(1, function()
  now = now + 1
  if S.on and S.adrift > 0 and not S.step and (now - S.adrift_at) > C.timeout then
    S.adrift = 0               -- whatever the rest of a refused burst did, it is done
    schedule_step()
  end
  if S.step and (now - S.step.at) > C.timeout then
    stop_patrol(string.format("step '%s' never landed - nothing arrived in %ds",
                              S.step.dir, C.timeout))
  end
  -- The hunt watchdog: a 'kill' that never became a fight - an unattackable NPC, a word
  -- the parser swallowed without a "There is no X here", a mob that left between roster
  -- and swing - would otherwise hold B.hunting forever and the patrol with it. Give the
  -- name up for this room and ask the roster again.
  -- Only a 'kill' that never BECAME a fight, timed from the hunt's last sign of life (the
  -- send, or a fight ending). 1.8 timed it from the send alone and did not ask whether a
  -- fight had started, so one quiet moment more than hunt_wait into a long fight read as
  -- "unanswered", gave the live target up and swung at the next name. A fight that goes
  -- quiet for good is ended by the stale-combat check at the bottom of this tick, through
  -- on_combat, like any other fight.
  if S.on and B.hunting and not B.engaged and not in_combat() and C.hunt_wait > 0
     and (now - math.max(B.live_at, B.breath_until)) > C.hunt_wait then
    local t = B.target
    if t then
      B.skip[t.name] = true
      note("'kill " .. t.kw .. "' went unanswered for " .. C.hunt_wait .. "s - giving up on "
           .. t.name .. " here")
    end
    attack()          -- the next name, or the hunt ends and the patrol steps on
  end
  -- The panic floor: a fight that is going wrong is not a fight to finish. Stop the
  -- patrol (nothing here resumes on its own), say so where the phone hears it, and send
  -- the one command the player chose for this moment - a flee or a wimpy moves us, which
  -- the arrival-nothing-ordered rule already treats as the end of the patrol.
  if S.on and C.hp_panic > 0 and not B.resting then
    local hp = get_hp()
    if hp and hp < C.hp_panic then
      local why = string.format("HP %d%% under the panic floor of %d%%", hp, C.hp_panic)
      B.hunting = false ; B.target = nil
      scrye.notify("farmk: " .. why)
      if C.panic_cmd ~= "" then scrye.send(C.panic_cmd) end
      local rr = nearest_rest()
      if rr then
        -- a rest room to run to: the fight is abandoned and the patrol goes there (20 Sep)
        if S.timer then scrye.cancel(S.timer) ; S.timer = nil end
        begin_rest(why)
      else
        stop_patrol(why)
      end
    end
  end
  -- Area rotation: the circuit done and nothing killed for RT.idle seconds, the area is
  -- farmed out for now - ask the mapper for a walk to the next one in the list; the
  -- patrol starts there on arrival. Never mid-fight, never while resting or parking.
  -- The kill quota ('farmk rota kills <n>', 1.13.0) is a second way out: the patrol's own
  -- kills in this area (B.kills, zeroed at every start) reaching it moves on with no
  -- circuit and no idle time asked - between fights like the other, and the hunt holds
  -- through the after-kill delay and the rest of the room's mobs, so the looting is done.
  if S.on and not S.seek and RT.on and #RT.areas > 0 and not S.paused and not B.resting and not B.parking
     and not (S.fighting or B.hunting or in_combat()) then
    local quota = RT.kills > 0 and B.kills >= RT.kills
    local idle = S.swept and (now - last_kill_at) >= RT.idle
    if quota or idle then
      local cur = 0
      for i, a in ipairs(RT.areas) do if a:lower() == tostring(S.lock):lower() then cur = i end end
      local nxt = RT.areas[cur % #RT.areas + 1]
      if nxt and nxt:lower() ~= tostring(S.lock):lower() then
        if quota then
          note(string.format("rotation: %d kill(s) in %s - moving on to %s", B.kills, S.lock, nxt))
        else
          note(string.format("rotation: no kill in %s for %ds since the circuit - moving on to %s", S.lock, RT.idle, nxt))
        end
        travel(nxt)
      end
    end
  end
  -- The run limit: reached, the patrol finishes what it is fighting, then parks in the
  -- rest room when the area has one (stopping on arrival) or stops on the spot; either
  -- way the phone hears about it. Checked between fights only - a limit is not a reason
  -- to walk away from a mob mid-swing.
  if S.on and not B.parking and (C.limit_secs > 0 or C.limit_kills > 0)
     and not (S.fighting or B.hunting or in_combat()) then
    local secs = now - (S.started or now)
    local why = (C.limit_secs > 0 and secs >= C.limit_secs) and string.format("run limit: %d minute(s) up", C.limit_secs // 60)
             or (C.limit_kills > 0 and B.kills >= C.limit_kills) and string.format("run limit: %d kill(s) reached", C.limit_kills)
             or nil
    if why then
      C.limit_secs, C.limit_kills = 0, 0        -- one run, one limit
      local rr = nearest_rest()
      if rr and rr ~= here then
        B.parking = true
        B.hunting = false ; B.target = nil
        note(why .. " - parking at the rest room, then stopping")
        if S.timer then scrye.cancel(S.timer) ; S.timer = nil end
        B.resting = true ; B.retreat = rr
        retreat_step()
      else
        stop_patrol(why .. (rr and " - parked at the rest room" or ""))
        scrye.notify("farmk: " .. why .. " - patrol stopped" .. (rr and " at the rest room" or ""))
      end
    end
  end
  do
    local hp = get_hp()
    scrye.setState(P .. "hp", hp and tostring(hp) or "")
  end
  if S.on then draw() end        -- the session clock on the panel ticks visibly
  -- No terminal Char.Combat ever arrived and the rounds stopped coming: the fight is
  -- over. One empty snapshot through the ordinary handler keeps a single code path for
  -- combat ending - the same resume logic, the same notes.
  if CC.seen and CC.active and (now - CC.at) >= CC_STALE then
    on_combat('{ "attacker": "", "rounds": 0 }')
  end
  if now % 30 == 0 then save() end
end)

-- ---------- the panel ----------
-- How long this farmk session has run: live while patrolling, frozen at its final length
-- once stopped - "how long did that run go" should survive the stop that ends it.
local function session_secs()
  if S.on then return now - (S.started or now) end
  return S.ended or 0
end

local function session_clock()
  local s = session_secs()
  if s >= 3600 then return string.format("%d:%02d:%02d", s // 3600, (s % 3600) // 60, s % 60) end
  return string.format("%d:%02d", s // 60, s % 60)
end

-- The panel's MOOD: one word naming the state the widgets should be coloured for. The
-- widget set is fixed once a panel is built, so a colour change means rebuilding the panel
-- - done only when this word changes, never per tick (build_panel below), and on a host that
-- draws (RICH) not even then: there the mood is a badge.
local function mood()
  if T.going then return "travel" end
  if not S.on then return "off" end
  if S.fighting or B.hunting then return "fight" end
  if S.paused or B.resting then return "hold" end
  return "patrol"
end
local MOOD_COLOR = { travel = "accent", off = "dim", fight = "error", hold = "warning", patrol = "success" }
local build_panel      -- forward: defined with the panel below
local panel_look = nil

-- The roster as the panel shows it: every monster Room.Contents listed, how many, and what
-- the farmer makes of it - the same verdict next_target() would reach, spelled out, so a
-- mob that is not being attacked says WHY on the HUD rather than in a 'farmk status' dump.
local roster_names = {}   -- panel row index -> the mob's name as listed, for row clicks
local rule_rows = {}      -- panel row index -> the room number of that rule row
local function roster_rows()
  local rows = {}
  roster_names = {}
  for _, name in ipairs(B.mobs) do
    roster_names[#rows + 1] = name
    local verdict
    if B.hunting and B.target and B.target.name == name then verdict = "fighting"
    elseif here and RR[here] == "pass" then verdict = "pass room"
    elseif in_party(name, true) then verdict = "party"
    elseif is_avoided(name) then verdict = "avoid tag"
    elseif is_excluded(name) then verdict = "excluded"
    elseif B.skip[name] then verdict = "gave up"
    elseif not keyword(name) then verdict = "no keyword"
    else verdict = "next" end
    rows[#rows + 1] = name .. "\t" .. tostring(B.count[name] or 1) .. "\t" .. verdict
  end
  -- players, by name: party members are company, anyone else parks the fists. A click
  -- on a player row toggles them in the party list (see the table's onRowClick).
  for _, name in ipairs(B.players or {}) do
    roster_names[#rows + 1] = name
    rows[#rows + 1] = name .. "\t\t" .. (in_party(name) and "party" or "stranger - hands off")
  end
  return table.concat(rows, "\n")
end

-- ================================================================ the drawn panel
-- Plugin API 1.26 brought widgets that are not tables of text: a heading with a badge,
-- tiles, striped lists and section headings. On a Scrye that has them the panel below is
-- re-dressed in those (see build_panel) and the rows they are bound to are written here,
-- under r.*. Nothing about the patrol changes: every row is derived from what draw() has
-- just published for the plain panel, in the same order - so a row's index means what it
-- always meant to the click and menu callbacks - and a key is only written when its source
-- changed, because draw() runs often and in a fight.
local RICH = (function()
  local maj, min = tostring(scrye.api or ""):match("^(%d+)%.(%d+)")
  maj, min = tonumber(maj), tonumber(min)
  return maj ~= nil and (maj > 1 or (maj == 1 and min >= 26))
end)()

local rich_last = {}
local function rset(key, value)
  if rich_last[key] ~= value then rich_last[key] = value ; scrye.setState(P .. key, value) end
end
-- a field is read as markup by the host: an '@' from the game is doubled, a tab flattened
local function rtx(x) return (tostring(x or ""):gsub("[\t\r\n]", " "):gsub("@", "@@")) end
local function rget(key) return tostring(scrye.getState(P .. key) or "") end
local function rlines(text)
  local out = {}
  for l in (text .. "\n"):gmatch("(.-)\n") do if l ~= "" then out[#out + 1] = l end end
  return out
end
local function rfields(l)
  local f = {}
  for c in (l .. "\t"):gmatch("(.-)\t") do f[#f + 1] = c end
  return f
end

local VERDICT_COLOR = { fighting = "error", next = "success", party = "info", excluded = "dim",
  ["pass room"] = "dim", ["avoid tag"] = "warning", ["gave up"] = "warning", ["no keyword"] = "warning",
  ["stranger - hands off"] = "warning" }
local MOOD_WORD = { travel = "travelling", off = "off", fight = "fighting", hold = "holding", patrol = "patrolling" }

-- One of the plain panel's lists as list rows. The plain table says "(nothing - ...)" in a
-- row of its own when the list is empty; here that sentence goes under an empty list as a
-- dim hint, so a click never lands on a row that is not an entry.
local function rich_list(key)
  local src = rget(key)
  if rich_last["src." .. key] == src then return end
  rich_last["src." .. key] = src
  local bare = src:gsub("\t+$", "")
  if not bare:find("\n", 1, true) and bare:sub(1, 1) == "(" and bare:sub(-1) == ")" then
    scrye.setState(P .. "r." .. key, "")
    scrye.setState(P .. "r." .. key .. "_hint", "@{dim}" .. rtx(bare:sub(2, -2)) .. "@{}")
    return
  end
  local rows = {}
  for _, l in ipairs(rlines(src)) do
    local f = rfields(l)
    for i = 1, #f do f[i] = rtx(f[i]) end
    rows[#rows + 1] = table.concat(f, "\t")
  end
  scrye.setState(P .. "r." .. key, table.concat(rows, "\n"))
  scrye.setState(P .. "r." .. key .. "_hint", "")
end
local RICH_LISTS = { "neverlist", "partylist", "exlist", "preferlist", "spawnlist", "alwayslist", "afterlist", "nolootlist", "rotalist", "rules" }

local function rich_draw()
  -- what the patrol is doing: a heading, what goes with it under it, the mood as a badge
  local title, sub = "Off", {}
  if T.going then
    title = "Travelling to " .. tostring(T.going)
  elseif S.on then
    title = (S.seek and ("Seeking " .. tostring(S.seek) .. " in ") or "Patrolling ") .. tostring(S.lock)
    -- Always a line, and never one that comes and goes with a fight (the badge says that):
    -- everything under the heading would move at every mob (Joakim, 29 Dec 2026: "jerky").
    sub[#sub + 1] = here and G[here] and tostring(G[here].name) or "unknown room"
    if S.paused then sub[#sub + 1] = "paused" end
    if B.resting then sub[#sub + 1] = "resting" end
  elseif here and G[here] then
    title = tostring(G[here].name)
    sub[#sub + 1] = "#" .. here
    sub[#sub + 1] = tostring(G[here].area)
    if S.lock then sub[#sub + 1] = area_rooms(S.lock) .. " room(s) ready - set Mobs, then Start" end
  end
  local m = mood()
  rset("r.status", rtx(title) .. "\t" .. rtx(table.concat(sub, " \u{00B7} ")) .. "\t" .. (MOOD_WORD[m] or m) .. "\t" .. (MOOD_COLOR[m] or "dim"))
  rset("r.target", (B.hunting and B.target) and (rtx(B.target.name) .. "\t\tfighting\terror\terror")
    or S.on and "no target\t\t\t\tdim" or "")          -- on patrol the card keeps its place

  -- the roster: one row a line of the plain one, so index -> roster_names[index] still holds
  local src = rget("roster")
  if rich_last["src.roster"] ~= src then
    rich_last["src.roster"] = src
    local rows = {}
    for _, l in ipairs(rlines(src)) do
      local f = rfields(l)
      local n = tonumber(f[2]) or 1
      rows[#rows + 1] = rtx(f[1]) .. "\t" .. (n > 1 and ("x " .. n) or "") .. "\t" .. rtx(f[3]) .. "\t" .. (VERDICT_COLOR[f[3] or ""] or "")
    end
    rich_last.roster_rows = table.concat(rows, "\n")
  end
  -- an empty room keeps one line on patrol; no name goes with it, so a click on it does nothing
  local mobs = rich_last.roster_rows or ""
  rset("r.roster", mobs == "" and S.on and "nobody here\t\t\t\tdim" or mobs)

  -- the counters: the four that are a number as tiles, the rest as a list; one that has
  -- nothing to say ("-") is left out - but on patrol the two that change from room to room
  -- keep their lines, or the list would grow and shrink with every fight
  src = rget("counters")
  local on = S.on and true or false
  if rich_last["src.counters"] ~= src or rich_last.counters_on ~= on then
    rich_last["src.counters"], rich_last.counters_on = src, on
    local tiles, facts = {}, {}
    for i, l in ipairs(rlines(src)) do
      local f = rfields(l)
      if i <= 4 then tiles[#tiles + 1] = rtx(f[1]) .. "\t" .. rtx(f[2])
      elseif f[2] == "-" and on and (f[1] == "Next room" or f[1] == "Waiting") then
        facts[#facts + 1] = f[1] .. "\t@{dim}-@{}"
      elseif f[2] ~= "-" and f[2] ~= "" then facts[#facts + 1] = rtx(f[1]) .. "\t" .. rtx(f[2]) end
    end
    scrye.setState(P .. "r.tiles", table.concat(tiles, "\n"))
    scrye.setState(P .. "r.facts", table.concat(facts, "\n"))
  end

  -- the kill log: the mob, its average fight and what the last one paid, the kills at the right
  src = rget("killlog")
  if rich_last["src.killlog"] ~= src then
    rich_last["src.killlog"] = src
    local bare = src:gsub("\t+$", "")
    if bare:sub(1, 1) == "(" and not bare:find("\n", 1, true) then
      scrye.setState(P .. "r.killlog", "")
      scrye.setState(P .. "r.killlog_hint", "@{dim}" .. rtx(bare:sub(2, -2)) .. "@{}")
    else
      local rows = {}
      for _, l in ipairs(rlines(src)) do
        local f = rfields(l)
        local bits = {}
        if f[3] and f[3] ~= "-" then bits[#bits + 1] = f[3] end
        if f[4] and f[4] ~= "-" then bits[#bits + 1] = f[4] .. " xp" end
        rows[#rows + 1] = rtx(f[1]) .. "\t" .. rtx(table.concat(bits, " \u{00B7} ")) .. "\t" .. rtx(f[2])
      end
      scrye.setState(P .. "r.killlog", table.concat(rows, "\n"))
      scrye.setState(P .. "r.killlog_hint", "")
    end
  end
  rset("r.klview", KLV == "session" and "this session" or "all time")

  for _, key in ipairs(RICH_LISTS) do rich_list(key) end
end

-- The plain panel's widgets, re-dressed for a host that draws: the status label becomes a
-- heading with the mood as its badge, the target a card, the counters tiles and a list, and
-- every one-column table a section heading over a striped list - with the same callbacks,
-- which is why this works on the spec rather than being a second panel to keep in step.
local function rich_dress(spec)
  spec.width = 380
  -- Session goes over what changes with every mob, so a longer or shorter roster moves only
  -- what is under it
  local patrol = spec.tabs[1].widgets
  local at_target, at_counters
  for i, w in ipairs(patrol) do
    if w.bind == P .. "target" then at_target = i elseif w.bind == P .. "counters" then at_counters = i end
  end
  table.insert(patrol, at_target, table.remove(patrol, at_counters))
  for _, tab in ipairs(spec.tabs) do
    local out = {}
    local function add(w) out[#out + 1] = w end
    for _, w in ipairs(tab.widgets) do
      local key = type(w.bind) == "string" and w.bind:sub(#P + 1) or ""
      if w.type == "label" and key == "status" then
        add({ type = "entries", bind = P .. "r.status" })
      elseif w.type == "value" and key == "target" then
        add({ type = "section", text = "Target", value = P .. "r.target" })
        add({ type = "entries", bind = P .. "r.target", style = "card" })
      elseif w.type == "table" and key == "roster" then
        add({ type = "section", text = "In the room", value = P .. "r.roster" })
        add({ type = "entries", bind = P .. "r.roster", style = "compact", onRowClick = w.onRowClick, onRowMenu = w.onRowMenu })
      elseif w.type == "list" and key == "counters" then
        add({ type = "section", text = "Session" })
        add({ type = "stats", bind = P .. "r.tiles" })
        add({ type = "entries", bind = P .. "r.facts", style = "compact" })
      elseif w.type == "text" and key == "klplace" then
        add({ type = "section", text = "Kill log", bind = P .. "r.klview" })
        add(w)
      elseif w.type == "value" and key == "klview" then
        -- said on the Kill log heading
      elseif w.type == "table" and key == "killlog" then
        add({ type = "entries", bind = P .. "r.killlog", style = "compact" })
        add({ type = "text", bind = P .. "r.killlog_hint" })
      elseif w.type == "table" then
        -- "Never attacked anywhere (click to allow)" -> the heading and its tip
        local head = type(w.columns) == "table" and tostring(w.columns[1] or "") or ""
        local name, tip = head:match("^(.-)%s*%((.-)%)%s*$")
        scrye.setState(P .. "r." .. key .. "_tip", tip or "")
        add({ type = "section", text = name or head, bind = P .. "r." .. key .. "_tip" })
        add({ type = "entries", bind = P .. "r." .. key, style = "compact", onRowClick = w.onRowClick, onRowMenu = w.onRowMenu })
        add({ type = "text", bind = P .. "r." .. key .. "_hint" })
      else
        add(w)
      end
    end
    tab.widgets = out
  end
  return spec
end

draw = function()
  local bits = {}
  if T.going then
    bits[#bits + 1] = "traveling to '" .. T.going .. "'"
  elseif S.on and S.seek then
    bits[#bits + 1] = "SEEKING " .. S.seek .. " in " .. tostring(S.lock)
    if S.paused then bits[#bits + 1] = "paused" end
    if S.fighting then bits[#bits + 1] = "combat" end
    if B.resting then bits[#bits + 1] = "resting" end
  elseif S.on then
    bits[#bits + 1] = "PATROLLING " .. tostring(S.lock)
    if S.paused then bits[#bits + 1] = "paused" end
    if S.fighting then bits[#bits + 1] = "combat" end
    if B.resting then bits[#bits + 1] = "resting" end
  elseif here and G[here] then
    bits[#bits + 1] = string.format("off - %d %s [%s]", here, G[here].name, G[here].area)
    if S.lock then
      bits[#bits + 1] = string.format("ready: %d room(s) - set Mobs, then Start", area_rooms(S.lock))
    end
  else
    bits[#bits + 1] = "off"
  end
  scrye.setState(P .. "status", table.concat(bits, "  -  "))
  scrye.setState(P .. "target", (B.hunting and B.target) and B.target.name or "-")
  scrye.setState(P .. "roster", roster_rows())
  local secs = session_secs()
  local kph = secs >= 60 and string.format("%.0f", B.kills * 3600 / secs) or "-"
  scrye.setState(P .. "counters", table.concat({
    "Session\t" .. session_clock(),
    "Rooms\t" .. tostring(S.visited),
    "Kills\t" .. tostring(B.kills),
    "Kills/h\t" .. kph,
    "XP\t" .. (xp_line() or "- (no XP from the MUD yet)"),
    "Tally\t" .. (TALLY.kills > 0 and string.format("%d since %s (%s/h)%s", TALLY.kills,
        (function() local a = now - TALLY.first ; return a >= 3600 and (a // 3600 .. "h" .. (a % 3600) // 60 .. "m") or (a // 60 .. "m") end)(),
        (now - TALLY.first) >= 60 and string.format("%.0f", TALLY.kills * 3600 / (now - TALLY.first)) or "-",
        (function()
          local ks = {}
          for k in pairs(TALLY.by) do ks[#ks + 1] = k end
          if #ks < 2 and (ks[1] == nil or ks[1] == "you") then return "" end
          table.sort(ks, function(a, b)
            if TALLY.by[a] ~= TALLY.by[b] then return TALLY.by[a] > TALLY.by[b] end
            return a < b
          end)
          local parts = {}
          for _, k in ipairs(ks) do parts[#parts + 1] = k .. " " .. TALLY.by[k] end
          return " - " .. table.concat(parts, ", ")
        end)()) or "0 - yours and your party's, patrol or not"),
    "Next room\t" .. (S.on and S.route and S.route[1] and
      string.format("%s (%s)", (G[S.route[#S.route]] and G[S.route[#S.route]].name or "?"):sub(1, 22),
        B.retreat and "rest room" or S.led and "mobs in sight" or "stalest") or "-"),
    "Waiting\t" .. (blocker() or "-"),
    "Rotation\t" .. ((RT.on and #RT.areas > 0) and (table.concat(RT.areas, " > ")
        .. (S.on and RT.kills > 0 and string.format(" (%d of %d kills)", B.kills, RT.kills) or "")
        .. (S.on and S.swept
        and string.format(" (%ds without a kill moves on)", math.max(0, RT.idle - (now - last_kill_at))) or "")) or "-"),
    "Limit\t" .. ((C.limit_secs > 0 or C.limit_kills > 0) and
      ((C.limit_secs > 0 and (math.max(0, C.limit_secs - session_secs()) // 60 .. "m left") or "")
       .. (C.limit_secs > 0 and C.limit_kills > 0 and ", " or "")
       .. (C.limit_kills > 0 and (math.max(0, C.limit_kills - B.kills) .. " kill(s) left") or "")) or "-"),
  }, "\n"))
  do
    local rows = {}
    for i, cmd in ipairs(C.after) do rows[#rows + 1] = string.format("%d. %s", i, cmd) end
    scrye.setState(P .. "afterlist", #rows > 0 and table.concat(rows, "\n") or "(none - type a command below: get all from corpse)")
    scrye.setState(P .. "delayhint", string.format("after each kill: wait %gs for your own triggers, then the commands above, then the next mob", C.breath))
    -- What each Settings box is set to NOW, defaults included (Joakim, 2 Nov 2026: the HP
    -- floor's 50% made the patrol rest after a kill, and no box said it was on)
    -- (short: the panel is 220 px wide unless resized, and a label does not wrap)
    local def = " (default)"
    scrye.setState(P .. "hint_pace", C.pace == 0 and "now: fast" .. def or string.format("now: a step every %ds", C.pace))
    local hp_now = C.hp_start > 0
      and string.format("now: rest under %d%% until %d%%", C.hp_start, math.max(C.hp_start, C.hp_resume))
      or "now: off"
    if C.hp_panic > 0 then hp_now = hp_now .. string.format(", panic %d%%", C.hp_panic) end
    if C.hp_start == 50 and C.hp_panic == 0 and C.hp_resume == 0 then hp_now = hp_now .. def end
    scrye.setState(P .. "hint_hp", hp_now)
    scrye.setState(P .. "hint_sp", C.sp_start > 0
      and string.format("now: rest under %d%% until %d%%", C.sp_start, math.max(C.sp_start, C.sp_resume))
      or "now: off" .. def)
    scrye.setState(P .. "hint_rest", (C.rest_below > 0
      and string.format("now: under Seid %d, %ds rests", C.rest_below, C.rest_secs)
      or string.format("now: Seid off, %ds rests", C.rest_secs))
      .. ((C.rest_below == 0 and C.rest_secs == 30) and def or ""))
    local lim = {}
    if C.limit_secs > 0 then lim[#lim + 1] = (C.limit_secs // 60) .. " min" end
    if C.limit_kills > 0 then lim[#lim + 1] = C.limit_kills .. " kills" end
    scrye.setState(P .. "hint_limit", #lim > 0 and ("now: " .. table.concat(lim, " or ")) or "now: none" .. def)
    scrye.setState(P .. "hint_panic", C.panic_cmd ~= "" and ("now: '" .. C.panic_cmd .. "'") or "now: none" .. def)
    local nl = noloot_here()
    scrye.setState(P .. "nolootlist", nl and table.concat(nl, "\n")
      or (S.lock and "(every kill in " .. S.lock .. " gets them)" or "(per area - stand in a named area)"))
    local sp = SP.here()
    scrye.setState(P .. "spawnlist", sp and table.concat(sp, "\n")
      or (S.lock and "(none in " .. S.lock .. " - a mob that can appear after a kill)" or "(per area - stand in a named area)"))
    local pf = prefer_here()
    local prows = {}
    for i, frag in ipairs(pf or {}) do prows[#prows + 1] = i .. ". " .. frag end
    scrye.setState(P .. "preferlist", #prows > 0 and table.concat(prows, "\n")
      or (S.lock and "(the roster's own order in " .. S.lock .. ")" or "(per area - stand in a named area)"))
    scrye.setState(P .. "alwayslist", #AL > 0 and table.concat(AL, "\n") or "(none - a stranger in the room parks the fists for every mob)")
    scrye.setState(P .. "rotalist", #RT.areas > 0 and table.concat(RT.areas, "\n") or "(none - add an area below)")
    scrye.setState(P .. "rotahint", #RT.areas > 0 and (RT.on and "rotation ON - click an area to drop it" or "rotation off ('farmk rota on') - click an area to drop it")
      or "areas farmed in turn - 'farmk rota on' turns it on")
    scrye.setState(P .. "rotakillshint", RT.kills > 0
      and string.format("moves on after %d kill(s) in an area, or when it is farmed out (0 = off)", RT.kills)
      or "moves on only when an area is farmed out - set a number of kills to move on after")
  end
  -- the kill log, most killed first: row index -> kl_rows[index]
  -- ...for the place you stand in (1.5.0: one log per area and floor)
  local place = place_of(here)
  local kl_key = KLV .. "\0" .. KLGEN .. "\0" .. place
  if kl_built.key ~= kl_key then
    local LOG = KLV == "session" and SKL or KL
    local t = LOG[place] or {}
    kl_rows = {}
    for name in pairs(t) do kl_rows[#kl_rows + 1] = name end
    table.sort(kl_rows, function(a, b)
      if t[a].kills ~= t[b].kills then return t[a].kills > t[b].kills end
      return a < b
    end)
    -- the panel's share: a thousand-row table is not read, and it is the client that lays it out
    local logged = #kl_rows
    for i = logged, KL_SHOW + 1, -1 do kl_rows[i] = nil end
    local rows = {}
    for _, name in ipairs(kl_rows) do
      local e = t[name]
      local timed = e.timed or e.kills
      rows[#rows + 1] = string.format("%s\t%d\t%s\t%s", name:sub(1, 26), e.kills,
        timed > 0 and ((e.secs // timed) .. "s") or "-",
        "")
    end
    local others = 0
    for p2, t2 in pairs(LOG) do if p2 ~= place and next(t2) then others = others + 1 end end
    kl_built.key = kl_key
    kl_built.rows = #rows > 0 and table.concat(rows, "\n")
      or (KLV == "session" and "(no kills here this session)\t\t\t" or "(no kills logged here yet)\t\t\t")
    kl_built.place = (KLV == "session" and "Kill log, this session: " or "Kill log: ") .. place
      .. (logged > KL_SHOW and string.format(" - top %d of %d ('farmk log%s' prints all)", KL_SHOW, logged,
                                             KLV == "session" and " session" or "") or "")
      .. (others > 0 and string.format(" (%d other place%s - 'farmk log %sall')", others, others == 1 and "" or "s",
                                       KLV == "session" and "session " or "") or "")
  end
  do
    scrye.setState(P .. "killlog", kl_built.rows)
    scrye.setState(P .. "klplace", kl_built.place)
    scrye.setState(P .. "klview", KLV == "session" and "Showing: this session" or "Showing: all time")
  end
  -- the leg being walked, for the map to light: "num,num,..." (empty = nothing to light)
  scrye.setState(P .. "route", (S.on and S.route) and table.concat(S.route, ",") or "")
  local ex = excludes_here()
  local av = avoided_here()
  scrye.setState(P .. "excludes", (ex and ("excluded here: " .. table.concat(ex, ", ")) or "")
    .. ((ex and av) and " - " or "") .. (av and ("avoid tag: " .. table.concat(av, ", ")) or ""))
  -- The two lists as tables, one name per row, so they can be read - and clicked away.
  -- Row index -> name is the table's own order, which is the lists' own order.
  scrye.setState(P .. "neverlist", #NV > 0 and table.concat(NV, "\n") or "(nothing - click a mob's row, right-click, 'Never attack anywhere')")
  scrye.setState(P .. "partylist", #PT > 0 and table.concat(PT, "\n") or "(nobody - any player in a room parks the fists; click a player's row to add them)")
  scrye.setState(P .. "exlist", ex and table.concat(ex, "\n")
                 or (S.lock and "(nothing excluded in " .. S.lock .. ")" or "(per area - stand in a named area)"))
  scrye.setState(P .. "membersline", MEM.cmd == "" and "" or not MEM.on and "the game's 'members' is not read (farmk members on)"
    or #MEM.list > 0 and "in the party by 'members': " .. table.concat(MEM.list, ", ") or "party members are read from 'members' when needed")
  scrye.setState(P .. "exhint", S.lock and ("only in " .. S.lock .. ":") or "per area - stand in one first")
  -- room rules, sorted by number: row index -> rule_rows[index] for the click
  rule_rows = {}
  for num in pairs(RR) do rule_rows[#rule_rows + 1] = num end
  table.sort(rule_rows)
  local rr = {}
  for _, num in ipairs(rule_rows) do
    rr[#rr + 1] = string.format("%d %s\t%s", num, (G[num] and G[num].name or "?"):sub(1, 24),
                                RR[num] == "avoid" and "never enter" or RR[num] == "rest" and "rest room" or "pass, no fights")
  end
  scrye.setState(P .. "rules", #rr > 0 and table.concat(rr, "\n") or "(none - right-click a room on the map)\t")
  -- and for the map, which colours these rooms: "num:rule,num:rule"
  local pub = {}
  for _, num in ipairs(rule_rows) do pub[#pub + 1] = num .. ":" .. RR[num] end
  scrye.setState(P .. "roomrules", table.concat(pub, ","))
  if RICH then rich_draw() end
  -- The drawn panel shows the mood on its badge: only the Pause button's word needs a rebuild,
  -- which lays the whole panel out again and must not happen at every mob.
  local m = mood()
  local look = RICH and (S.paused and "paused" or "running") or m .. (S.paused and " paused" or "")
  if look ~= panel_look and build_panel then panel_look = look ; build_panel(m) end
end

-- The panel. Widget vocabulary per PanelSpec: `widgets` + `type` (the first version of
-- this panel used keys the host has never had - `layout`/`kind`/`children` - and the host
-- rendered NOTHING, silently; the harness cannot catch that, only eyes on the HUD can).
-- Rebuilt (same title = replaced) whenever the mood changes: the status line takes the
-- mood's colour and the Pause button reads "Resume" while paused. Buttons themselves have
-- no colour in the widget spec, so the line above them carries it.
build_panel = function(m)
  local spec = {
  title = "Farmer 3K",
  tabs = {
    { title = "Patrol", widgets = {
      { type = "label", bind = P .. "status", color = MOOD_COLOR[m] or "dim" },
      { type = "buttonrow", buttons = {
        { text = "Read area", action = function() read_area() end },
        { text = "Start", action = function() start() end },
        { text = S.paused and "Resume" or "Pause", action = function()
            if not S.on then note("not patrolling") ; return end
            S.paused = not S.paused
            if S.paused then
              if S.timer then scrye.cancel(S.timer) ; S.timer = nil end
              note("patrol PAUSED - Pause again to continue")
            else
              note("patrol resuming")
              schedule_step()
            end
            draw()
          end },
        { text = "Stop", action = function()
            -- the same full stop the typed verb does: a trip in flight goes down too
            if T.going then
              T.going = nil ; travel_answered()
              scrye.emit("map.stop", "{}")
              note("travel cancelled")
            end
            if S.on then stop_patrol(nil) ; note("patrol stopped") end
            draw()
          end },
      } },
      { type = "input", width = 30, text = "seek <player>", bind = P .. "seekbox",
        onSubmit = function(t) farm_cmd("seek " .. tostring(t or "")) end },
      -- No HP or enemy-health bars here (1.14.1): 3S Vitals shows both, from the same feeds.
      { type = "value", text = "Target: ", bind = P .. "target" },
      { type = "table", bind = P .. "roster", separator = "\t", columns = { "Mob", "N", "Verdict" },
        align = { "left", "right", "left" },
        -- Excluding from the roster itself: a left click on a mob row toggles it in THIS
        -- area's exclude list (the exact name, so the toggle finds its own entry again);
        -- right-click offers the never-list too, for the guild follower that turns up in
        -- every area. Every entry is the typed command, so 'farmk excludes' / 'farmk never'
        -- and the panel can never disagree about what is excluded.
        onRowClick = function(_, index)
          local name = roster_names[index]
          if not name then return end
          local low = name:lower()
          for _, pn in ipairs(B.players or {}) do
            if pn == name then           -- a player row: toggle them in the party list
              for _, m in ipairs(PT) do if m == low then party_drop(low) return end end
              party_add(low) return
            end
          end
          for _, e in ipairs(S.lock and X[S.lock] or {}) do
            if e == low then include(low) return end
          end
          exclude(low)
        end,
        onRowMenu = function(_, index)
          local name = roster_names[index]
          if not name then return end
          local low = name:lower()
          for _, pn in ipairs(B.players or {}) do
            if pn == name then
              for _, m in ipairs(PT) do
                if m == low then return { { "Not in my party", "farmk party -" .. low } } end
              end
              return { { "In my party", "farmk party " .. low } }
            end
          end
          local here_x, never = false, false
          for _, e in ipairs(S.lock and X[S.lock] or {}) do if e == low then here_x = true end end
          for _, e in ipairs(NV) do if e == low then never = true end end
          return {
            here_x and { "Attack again here",      "farmk include " .. low }
                   or { "Exclude here",           "farmk exclude " .. low },
            never  and { "Allow everywhere again", "farmk never -" .. low }
                   or { "Never attack anywhere",  "farmk never " .. low },
          }
        end },
      { type = "list", bind = P .. "counters" },
      -- The kill log of the place you stand in (area + floor, 1.5.0): every mob killed there
      -- (it persists), how many, how long a fight takes on average, and the XP the last one
      -- of its kind was worth (Char.XP, the fight's whole take).
      { type = "text", bind = P .. "klplace" },
      -- this session or all time (1.6.0): the same columns, two logs - the all-time one is
      -- what persists, the session one starts empty each time Scrye loads the plugin
      { type = "buttonrow", buttons = {
        { text = "This session", action = function() KLV = "session" ; dirty = true ; save() ; draw() end },
        { text = "All time", action = function() KLV = "all" ; dirty = true ; save() ; draw() end },
      } },
      { type = "value", text = "", bind = P .. "klview" },
      { type = "table", bind = P .. "killlog", separator = "\t", columns = { "Mob", "Kills", "Avg", "" },
        align = "lrrr" },
    } },
    { title = "Mobs", widgets = {
      -- The lists themselves, visible (Joakim, 17 Sep 2026: "so it's easier to see"). A row
      -- click removes that name - the typed command, so the list and the panel agree - and
      -- the box under the never-list adds one by hand for a follower that is not in the
      -- room right now. Placeholder rows (no entries) carry no name and do nothing.
      { type = "table", bind = P .. "neverlist", columns = { "Never attacked anywhere (click to allow)" },
        onRowClick = function(_, index)
          local name = NV[index]
          if name then never_drop(name) end
        end },
      { type = "input", text = "never <name>", bind = P .. "neverbox",
        onSubmit = function(text)
          text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
          if text ~= "" then never_add(text) ; scrye.setState(P .. "neverbox", "") end
        end },
      { type = "label", bind = P .. "membersline", color = "dim" },
      { type = "table", bind = P .. "partylist", columns = { "Party - players who are not strangers (click to drop)" },
        onRowClick = function(_, index)
          local name = PT[index]
          if name then party_drop(name) end
        end },
      { type = "input", text = "party <name>", bind = P .. "partybox",
        onSubmit = function(text)
          text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
          if text ~= "" then party_add(text) ; scrye.setState(P .. "partybox", "") end
        end },
      -- This area's excludes: never attacked HERE, attacked everywhere else. The label names
      -- the area (the one you stand in, or the one being farmed); the box adds one by hand
      -- (Joakim, 2 Nov 2026), like the never-list's - 'farmk exclude', substring match.
      { type = "label", bind = P .. "exhint", color = "dim" },
      { type = "table", bind = P .. "exlist", columns = { "Excluded in this area (click to allow)" },
        onRowClick = function(_, index)
          local ex = excludes_here()
          local name = ex and ex[index]
          if name then include(name) end
        end },
      { type = "input", text = "exclude <name> (this area only)", bind = P .. "exbox",
        onSubmit = function(text)
          text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
          if text ~= "" then scrye.setState(P .. "exbox", "") ; exclude(text) end
        end },
      -- Fight order and the always-list (round three): the mobs fought first in this area,
      -- and the ones fought even with a stranger in the room.
      { type = "table", bind = P .. "preferlist", columns = { "Fought first in this area, in order (click to drop)" },
        onRowClick = function(_, index)
          local pf = prefer_here()
          local name = pf and pf[index]
          if name then prefer_drop(name) end
        end },
      { type = "input", text = "prefer <name>", bind = P .. "preferbox",
        onSubmit = function(text)
          text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
          if text ~= "" then scrye.setState(P .. "preferbox", "") ; prefer_add(text) end
        end },
      -- what a kill can bring out here, tried before the patrol walks on
      { type = "table", bind = P .. "spawnlist", columns = { "Tried after a kill in this area, before moving on (click to drop)" },
        onRowClick = function(_, index)
          local name = (SP.here() or {})[index]
          if name then SP.drop(name) end
        end },
      { type = "input", text = "spawn <name> (e.g. valkyrie)", bind = P .. "spawnbox",
        onSubmit = function(text)
          text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
          if text ~= "" then scrye.setState(P .. "spawnbox", "") ; SP.add(text) end
        end },
      { type = "table", bind = P .. "alwayslist", columns = { "Attacked even with a stranger here (click to drop)" },
        onRowClick = function(_, index)
          local name = AL[index]
          if name then always_drop(name) end
        end },
      { type = "input", text = "always <name>", bind = P .. "alwaysbox",
        onSubmit = function(text)
          text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
          if text ~= "" then scrye.setState(P .. "alwaysbox", "") ; always_add(text) end
        end },
    } },
    { title = "Settings", widgets = {
      -- After each kill: the commands, in order (a row click removes one; the box adds one),
      -- and the mobs in this area whose corpses get none of them (click to allow again).
      { type = "table", bind = P .. "afterlist", columns = { "After each kill, in order (click to remove)" },
        onRowClick = function(_, index) after_del(index) end },
      { type = "input", text = "after add <command>", bind = P .. "afterbox",
        onSubmit = function(text)
          text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
          if text ~= "" then scrye.setState(P .. "afterbox", "") ; after_add(text) end
        end },
      -- the after-kill delay: how long the patrol waits over a body before the list above
      { type = "label", bind = P .. "delayhint", color = "dim" },
      { type = "input", text = "delay <s> (after each kill)", bind = P .. "set_delay",
        onSubmit = function(t) farm_cmd("delay " .. tostring(t or "")) end },
      { type = "table", bind = P .. "nolootlist", columns = { "No loot in this area (click to allow)" },
        onRowClick = function(_, index)
          local nl = noloot_here()
          local name = nl and nl[index]
          if name then noloot_drop(name) end
        end },
      -- Area rotation
      { type = "label", bind = P .. "rotahint", color = "dim" },
      { type = "table", bind = P .. "rotalist", columns = { "Rotation - areas farmed in turn" },
        onRowClick = function(_, index)
          local a = RT.areas[index]
          if a then farm_cmd("rota del " .. a) end
        end },
      { type = "buttonrow", buttons = {
        { text = "Add this area", action = function() farm_cmd("rota here") end },
      } },
      { type = "input", text = "rota add <area>", bind = P .. "rotabox",
        onSubmit = function(text)
          text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
          if text ~= "" then scrye.setState(P .. "rotabox", "") ; farm_cmd("rota add " .. text) end
        end },
      -- the kill quota: how many kills in an area before the rotation moves on (0 = off)
      { type = "label", bind = P .. "rotakillshint", color = "dim" },
      { type = "input", text = "rota kills <n> (kills per area)", bind = P .. "rotakillsbox",
        onSubmit = function(text)
          text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
          if text ~= "" then scrye.setState(P .. "rotakillsbox", "") ; farm_cmd("rota kills " .. text) end
        end },
      -- Settings, as boxes: each is the typed command with its arguments, so the panel and
      -- the commands cannot disagree; the box shows the current value once set.
      { type = "label", text = "settings (Enter applies; same as the typed commands)", color = "dim" },
      -- each with a line over it saying what it is set to now, defaults included (2 Nov)
      { type = "label", bind = P .. "hint_pace", color = "dim" },
      { type = "input", text = "pace <s>", bind = P .. "set_pace", onSubmit = function(t) farm_cmd("pace " .. tostring(t or "")) end },
      { type = "label", bind = P .. "hint_hp", color = "dim" },
      { type = "input", text = "hp <start> <panic> <resume>", bind = P .. "set_hp", onSubmit = function(t) farm_cmd("hp " .. tostring(t or "")) end },
      { type = "label", bind = P .. "hint_sp", color = "dim" },
      { type = "input", text = "sp <floor> <resume>", bind = P .. "set_sp", onSubmit = function(t) farm_cmd("sp " .. tostring(t or "")) end },
      { type = "label", bind = P .. "hint_rest", color = "dim" },
      { type = "input", text = "rest <seid> <secs>", bind = P .. "set_rest", onSubmit = function(t) farm_cmd("rest " .. tostring(t or "")) end },
      { type = "label", bind = P .. "hint_limit", color = "dim" },
      { type = "input", text = "limit 45m | 50k | -", bind = P .. "set_limit", onSubmit = function(t) farm_cmd("limit " .. tostring(t or "")) end },
      { type = "label", bind = P .. "hint_panic", color = "dim" },
      { type = "input", text = "panic <cmd> | -", bind = P .. "set_panic", onSubmit = function(t) farm_cmd("panic " .. tostring(t or "")) end },
      -- Room rules, set from the map's right-click menu ('Farmer: never enter' / 'Farmer:
      -- pass through only' - typed 'farmk room <n> ...' commands); a row click clears one.
      { type = "table", bind = P .. "rules", separator = "\t", columns = { "Room rule (click to clear)", "Rule" },
        onRowClick = function(_, index)
          local num = rule_rows[index]
          if num then room_rule(num, nil) end
        end },
    } },
  },
  }
  scrye.addPanel(RICH and rich_dress(spec) or spec)
end
build_panel("off") ; panel_look = RICH and "running" or "off"


-- ---------- the mapper's memory (map.area.rooms) ----------
-- The farmer's own graph only grows while the farmer is loaded - but "explored" should
-- mean every room anybody stood in, including sessions before this plugin existed. That
-- record is the mapper's, and plugin stores are private, so at 'farmk start' the farmer
-- ASKS: it emits map.query.area and the mapper answers with the area's rooms, exits
-- resolved. Seeded rooms arrive with last = 0 - never visited this run - so the patrol
-- heads for them first.
--
-- The mapper is the authority on WHERE a room is. A room already in G whose filed area
-- disagrees with the offer is CORRECTED - area, name and exits refreshed, only the
-- farmer's own visit stamp kept. This is the cure for the live 4-room-orbit's second
-- mechanism (Joakim, 25 Aug): an earlier adoption had persisted rooms under the right
-- numbers but the wrong (empty) area into the shared graph, so every later offer said
-- "already known" while the exact-area fence could not see them - poison that add-only
-- adoption could never heal. A room whose filed area already agrees is left alone: the
-- farmer's fresher copy (pruned exits and all) is never stomped by a matching offer.
scrye.on("map.area.rooms", function(data)
  local ok, t = pcall(scrye.json.decode, data)
  if not ok or type(t) ~= "table" or type(t.rooms) ~= "table" then return end
  mapper_heard()
  local quiet = MAP.quiet
  MAP.asked[tostring(t.area or "")] = true
  local asked = tostring(t.area or "")
  local added, fixed, linked, marked = 0, 0, 0, 0
  local elsewhere = {}         -- offered rooms whose area is a different NAME: they matched
                               -- the mapper's substring search but not the exact fence
  for _, r in ipairs(t.rooms) do
    local num = tonumber(r.num)
    if num then
      -- The room's area, with a fallback: an answer that lost its per-room area in
      -- transit still only contains rooms that matched the area we ASKED about.
      local a = tostring(r.area or "")
      if a == "" then a = asked end
      local exits = {}
      if type(r.exits) == "table" then
        for d, v in pairs(r.exits) do exits[tostring(d):lower()] = tonumber(v) or 0 end
      end
      local shift = type(r.shift) == "table" and next(r.shift) ~= nil and r.shift or nil
      local g = G[num]
      if g and (g.shift ~= nil) ~= (shift ~= nil) then marked = marked + 1 end
      if g then g.shift = shift end          -- the mapper's mark is the truth, both ways
      if not g then
        G[num] = { area = a, name = tostring(r.name or ""), exits = exits, last = 0, shift = shift }
        added = added + 1
      elseif g.area ~= a then
        g.area = a
        if tostring(r.name or "") ~= "" then g.name = tostring(r.name or "") end
        if next(exits) then g.exits = exits end
        fixed = fixed + 1
      else
        -- Same room, same area - but the mapper may have RESOLVED exits this copy has not:
        -- it fills destinations in by walking, where the server's own payload says 0 for
        -- some exits even outside the sea (live: Smurfland 1849's n reads 0, yet the
        -- mapper walked it and knows it is 2295 - without this merge that room is forever
        -- outside the fence). Only gaps are filled; a destination this graph already
        -- names is its own. (A 'You cannot go'-pruned exit can come back this way until
        -- the mapper forgets it too - one refused step per farmk start, self-pruned again.)
        for d, v in pairs(exits) do
          if v ~= 0 and (tonumber(g.exits[d]) or 0) == 0 then
            g.exits[d] = v
            linked = linked + 1
          end
        end
      end
      if a ~= asked then elsewhere[a] = (elsewhere[a] or 0) + 1 end
    end
  end
  if added > 0 or fixed > 0 or linked > 0 or marked > 0 then graph_dirty = true ; dirty = true ; save() end
  if quiet then draw() return end
  note(string.format("the mapper offered %d room(s) for this area - %d adopted, %d corrected, %d already right",
                     #t.rooms, added, fixed, #t.rooms - added - fixed))
  if linked > 0 then
    note(string.format("  and %d exit destination(s) the mapper had resolved were filled in", linked))
  end
  local names = {}
  for a, n in pairs(elsewhere) do names[#names + 1] = string.format("%s (%d)", a, n) end
  if #names > 0 then
    table.sort(names)
    note("  filed under other area names, outside this fence: " .. table.concat(names, ", "))
  end
  draw()
end)

-- ---------- the trip (map.walk.*) ----------
-- Only ever ours while T.going is set: the contract promises exactly one of
-- arrived/stopped per walk, and the farmer never has a walk of its own in flight while
-- traveling (the patrol is stopped before the ask). A walk someone ELSE started while we
-- wait would end our trip state with it - a real race, accepted: two drivers were giving
-- orders, and stopping is the honest reading.
scrye.on("map.walk.started", function()
  if not T.going then return end
  travel_answered()
  note("the mapper is walking us toward '" .. T.going .. "'")
end)

scrye.on("map.walk.stopped", function(data)
  if not T.going then return end
  travel_answered()
  local ok, t = pcall(scrye.json.decode, data)
  local why = (ok and type(t) == "table" and tostring(t.reason or "")) or ""
  note("the trip to '" .. T.going .. "' did not finish" .. (why ~= "" and (" - " .. why) or ""))
  T.going = nil
  draw()
end)

-- map.room: the mapper's own arrival feed, emitted for every mapped arrival BEFORE its
-- walk narration, in exactly Room.Info's shape. Fed through the same handler, so by the
-- time map.walk.arrived follows it `here` already names the room we landed in whichever
-- order the client fans the burst out - the one-beat timer this used to need is gone.
-- Idempotent with our own Room.Info hook: the second copy of an arrival is not a move.
scrye.on("map.room", function(data) mapper_heard() ; on_room_info(data) end)

-- The compendium's 'avoid' list (1.14.0): its answer to the question asked at start, and
-- its own broadcast whenever a monster gains or loses the tag. Each message is the WHOLE
-- list for the tag, so it replaces what was held.
scrye.on("mdb.tagged", function(data)
  local ok, d = pcall(scrye.json.decode, data or "")
  if not ok or type(d) ~= "table" or tostring(d.tag or ""):lower() ~= "avoid" then return end
  local before = table.concat(avoided_here() or {}, ", ")
  AV = {}
  if type(d.areas) == "table" then
    for area, keys in pairs(d.areas) do
      if type(keys) == "table" then
        local set = {}
        for _, k in ipairs(keys) do if type(k) == "string" and k ~= "" then set[k] = true end end
        if next(set) ~= nil then AV[tostring(area)] = set end
      end
    end
  end
  local after = table.concat(avoided_here() or {}, ", ")
  if S.on and after ~= before then
    note(after ~= "" and ("compendium 'avoid' tags - left alone in " .. S.lock .. ": " .. after)
                      or ("compendium: nothing is tagged 'avoid' in " .. S.lock .. " any more"))
  end
  draw()
end)

scrye.on("map.walk.arrived", function()
  if not T.going then return end
  travel_answered()
  T.going = nil
  start()
end)

scrye.onGmcp("Room.Info", on_room_info)
scrye.onGmcp("Room.Contents", on_room_contents)
scrye.onGmcp("Room.Map", on_room_map)
scrye.onGmcp("Char.Combat", on_combat)
scrye.onPrompt(on_prompt)

load()
kl_saved = KLGEN          -- what load() read is what the store holds
draw()
