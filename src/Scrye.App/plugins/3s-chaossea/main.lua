-- ============================================================
-- 3S Chaos Sea - Scrye port of ThreeS_ChaosSea (MUSHclient)
-- Maps rooms on a 3D grid as you move, queues unexplored exits and
-- walks to the nearest frontier room (BFS through known rooms).
-- ============================================================
-- NOTE: dropped / simplified vs the original:
--  * 'cs win' and all miniwindow show/hide/drag/resize handling: the HUD
--    panel is managed by Scrye itself.
--  * Area/Deadman tab handover (CallPlugin into the area-bot plugin) and
--    the 'Bots' tab bar: no cross-plugin calls in Scrye.
--  * The 'Set #' inputbox button -> alias 'cs seanum <n>' (1-120) instead
--    (utils.inputbox does not exist here); the New Sea button remains.
--  * Party check in cs_on_player reads the world variable 'party'
--    (GetPluginVariable into the stepper plugin is not available).
--  * Combat truth (MIP enemy_name) read via scrye.getState("enemy.name");
--    Seid via scrye.getState("vik.seid") with a vik.ser fallback.
--  * No os.time: elapsed time (rest countdown, watchdog, sea age) is
--    counted with a 1 s ticker. The sea-age clock is persisted as elapsed
--    seconds, so it does not advance while Scrye is closed.
--  * Sub-second DoAfterSpecial delays (0.5 s) rounded up to 1 s
--    (scrye.after granularity is 1 s).
--  * Map miniwindow -> colorgrid widget showing the current Z level
--    centred on you (north = up). Exit connector lines are not drawn;
--    a room with a down exit shows as 'v' (the original's blue dot).
--    Original colours kept in the palette.
-- ============================================================
-- Reads the room from GMCP and from the MUD's own room header, so none of the '=S=',
-- '=M=', '=P=' or '=A|W|I=' display markers are needed. Those triggers remain as a fallback
-- for a character or MUD without GMCP; each stands down for any room GMCP has described.
--
-- The sea has NO room identity: Room.Info.num is 60494 for every room on every layer,
-- and every exit destination is 60494 or 0. The whole sea is one room object re-dressed
-- as you walk, so the 3s-map-gmcp trick -- key rooms by the number the server gives them
-- and position can never drift -- does not apply here. x/y is still dead-reckoned.
--
-- What GMCP does give the sea:
--   * Room.Info fires on a room CHANGE and at no other time ('look' produces none), so
--     its arrival IS the move. That retires the whole sent_q apparatus.
--   * Room.Info.name is the LAYER, so depth is told rather than counted.
--   * Room.Info.exits keys are the exit list, authoritative and complete.
-- and, the point of the exercise: none of it costs a MUD display setting, so the '=S='
-- markers can be switched off and the room read the way a player reads it.
-- ============================================================
-- KEEPING THE COUNT (2.6.0). Position is dead-reckoned, so it is exactly as good as the
-- pairing of each step with the answer to it. Four ways that pairing slipped, all found by
-- running the bot against a simulated sea (grid mazes, the header for every move, GMCP only
-- when a payload changed, a link that can stall, monsters moving in sight) and each fixed
-- where it is commented below:
--   * the step timeout counted seconds across steps (cs_step_timeout);
--   * silence was read as a step that failed, when it is lag (STEP_LAG_MAX);
--   * a Room.Map of the same maze was taken for an arrival (on_room_map);
--   * after one slipped answer every later step was confirmed by the answer before it,
--     for good (`hold`, `taken`).
-- And, since no list of causes is ever complete, the map now notices: a room that has
-- stated its exits and states different ones on a later visit is a different room
-- (`contradicts`, off_the_map), and the bot looks for itself instead of writing over it.
-- 'cs trail' keeps the last moves and what answered them, for the day it is lost anyway.
-- ============================================================

local P = "plugin." .. scrye.id .. "."

-- On a Scrye with plugin API 1.26 the status banner is drawn as a heading with the bot's
-- state as a coloured badge, and the layer, rooms, kills and sea timer as tiles (cs_draw
-- writes them under r.*); the map, the legend, the hunt and sea lines and the buttons are
-- as they were.
local RICH = (function()
  local maj, min = tostring(scrye.api or ""):match("^(%d+)%.(%d+)")
  maj, min = tonumber(maj), tonumber(min)
  return maj ~= nil and (maj > 1 or (maj == 1 and min >= 26))
end)()

-- ---------- state ----------
local rooms = {}            -- rooms[z][x][y] = { exits = {dir=true} }
local frontier = {}         -- LIFO list of { x=, y=, z=, dir= }
local pos = { x = 0, y = 0, z = 0 }
local enabled = false
local auto = false
local fighting = false
local pending_mob = nil        -- mob seen this room; attack decided at the prompt
-- (2.6.0, see `companion` under "mobs / combat")
local MOBS = { here = {},        -- monsters the room's listing holds that we would attack
               fought = false,   -- something was fought in this room
               doubt = {},       -- name -> rooms in which it stood by while there was "no <keyword> here"
               spared = {} }     -- names left alone for the rest of the session
local idle_fight_prompts = 0   -- self-heal counter when combat fizzles out
local armed = false            -- a room was parsed; ok to auto-step on next prompt
local plan = nil               -- walking plan: one confirmed move at a time
local last_dir = nil           -- last direction actually sent (avoid instant backtrack)
-- The last movement direction YOU typed, and when. Observe-only, and deliberately a
-- SCALAR: nothing about correctness depends on it any more, so it needs no queue.
--
-- It used to. Arrival was learned by parsing the '=S=' room header out of the output,
-- which meant working out which command that block of output was answering -- a real
-- problem, because commands pipeline and every plugin's sends share the stream. That is
-- what sent_q existed for, with a TTL, a self-limit, a prune on every prompt and the
-- watchdog's '!glance' to shake a header loose; and it still drifted by one whenever a
-- command produced no prompt at all.
--
-- GMCP removes the question instead of answering it: Room.Info is sent when you change
-- room and at no other time, so its arrival IS the move. All that survives is telling
-- "you walked out of a fight" from "wimpy dragged you out" -- which picks the wording of
-- a message and decides nothing.
local last_typed = nil         -- { dir = "n", at = tick } -- a direction the USER sent
local TYPED_TTL = 3            -- ticks a typed direction stays a plausible explanation
local layer_base = nil         -- pos.z + layer, at the room where the two were tied together
local blind_steps = 0          -- consecutive re-orient steps after a maze shift
local relearns = 0             -- map relearns this sea (see cs_step's last resort)
local killname = "mutant"
local goal = "cask portal"
local goals = {}
local kill_delay = 2.5
local paused = false
local rest_below = 0           -- 0 = off
local rest_secs = 60
local resting = false
local rest_until = 0
local goal_found = false
local room_goal_idx = nil      -- index in `goals` of the best match seen this room
local room_goal_word = nil     -- the matched word, acted on at the prompt
local excluded = {}            -- mob long names never to attack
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
local MEM = { cmd = "members", on = true, list = {}, at = nil, read = nil, changed = function() end }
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

local party = {}               -- lowercased group member names: seeing one is NOT "a player is here"
local steps_done = 0
local kills = 0                -- mobs killed since the map was last reset (a new sea zeroes
                               -- it, so it reads as "this sea" rather than "for ever")
local seanum = 1
local sea_time = nil           -- `now` value when the current sea was entered
local sea_started_here = false -- true only if THIS session started the sea (see cs_new_sea)
local sea_entering = false     -- New Sea sequence in flight: the swap is sent over several
                               -- seconds, and TWO of those commands change room -- 'retreat
                               -- from the sea' and 'enter sea' -- so Room.Info arrives twice
                               -- mid-swap. Nothing may walk or unpause while it is set, and
                               -- arrivals are ignored: the first is a room outside the sea
                               -- and mapping it would seed the new maze with a phantom.
local now = 0                  -- seconds since plugin load (1 s ticker)
-- Loop (2.3.0): at the cask, clear the room, then run New Sea by itself and carry on. A
-- SETTING, kept in the store like notify; it only ever acts at a cask the bot has paused at.
local loop = scrye.store.get("loop") == "1"
local loop_wait = false        -- the cask is found: a new sea is owed once the room is quiet
local loop_quiet = 0           -- seconds without combat since loop_wait began
local loop_age_said = false    -- the "sea too young" wait has been announced
local LOOP_SETTLE = 3          -- quiet seconds before the swap: the last corpse's loot first
local LOOP_STALE = 10          -- a fight flag with no combat this long is a missed line

-- A direction the user typed recently enough to still explain a move we did not order.
-- Only ever used to word a message.
local function typed_recently()
  if last_typed and now - last_typed.at < TYPED_TTL then return last_typed.dir end
  return nil
end
local map_serial = 1           -- bumped on every GRAPH change (rooms/exits), not moves —
                               -- the wasm pathfinder caches the graph keyed on this

local cs_flags = { item = false, gold = false, player = false }
-- (2.11.1) Two more kept there. `handing`: corpses being dealt with by 3S Corpses / 3S Loot -
-- nothing is attacked and no step goes out until they are done. `looks`: every 'look' at the
-- room sent to the MUD, by you or any plugin, whose header has not printed yet. Commands are
-- answered in the order they went out, so `seq` counts looks and steps alike and tells whose
-- header the next one is.
cs_flags.handing, cs_flags.looks, cs_flags.seq = 0, {}, 0
-- Is the header that has just printed the answer to a look, not to our step? Uses the look up.
function cs_flags.look_answered(step_out, step_seq)
  local q = cs_flags.looks
  while q[1] and now - q[1].at > 10 do table.remove(q, 1) end     -- never answered
  if not q[1] or (step_out and q[1].seq > (step_seq or 0)) then return false end
  table.remove(q, 1)
  return true
end
-- Has Room.Contents spoken for the room we are standing in? It arrives BEFORE the MUD
-- prints the same contents as text, so when it has, the '=M=' / '=P=' / '=A|W|I=' triggers
-- are redundant and must not run: they would set the same flags a second time from lines
-- naming the same creatures. Cleared on arrival, so a room whose contents only ever come
-- as text still works exactly as before -- which is what lets the markers be turned off one
-- at a time rather than all at once.
local contents_seen = false
-- The sea moves you without being asked: "Suddenly you find yourself elsewhere..". The
-- Room.Info that follows is NOT the step we sent, and confirming it as one would advance
-- pos by a direction we never travelled and quietly poison every plan after it.
local teleported = false
-- A real wimpy retreat announces itself AND names the direction: "Your legs run away with
-- you east". So it costs us nothing -- we know exactly where we ended up. What matters more
-- is what its ABSENCE means: an arrival mid-fight with no retreat line and nothing typed is
-- not a retreat at all, it is the maze rearranging itself around us, which it does
-- constantly. Guessing "wimpy" from the absence of everything else stopped the bot several
-- times an hour for nothing.
local wimpy_dir = nil

-- FINDING OURSELVES ON THE SAVED MAP (2.4.0). The sea is static once made, so the map we
-- built of it stays true even when our idea of where we stand in it does not - after a
-- teleport, or a desync that leaves every queued exit unreachable. What we have seen of the
-- room we are standing in is kept here, and matched against the map instead of throwing it
-- away (see 'the locator' below).
--   exits: the room's full exit set (Room.Info's keys, or the room header's list)
--   pic:   the Room.Map picture read as rooms and links around us
-- Emptied whenever we leave the room, so a picture of one room is never matched with the
-- exits of another.
local obs = {}
local obs_prev = nil          -- the room we just tried to leave, for a move that was refused
local last_pic = nil          -- the last Room.Map read: an unsent one would have been the same
local last_layer = nil        -- the layer the last Room.Info named (a suppressed one is the same)
-- Set while the position is unknown and we are looking: { resume = was the bot walking,
-- cands = the places that still fit, base/dir = the fits before the move you made and its
-- direction, at = when it began, told = the phone has heard }. The bot is paused meanwhile.
local lost = nil

-- LETTING THE LINE GO QUIET (2.6.0). A refusal for an exit the map has, a room that is not
-- the one the map has, a step nothing confirmed: each says the count of steps and answers
-- may have slipped - and if an answer is still on its way, the next step we send is
-- confirmed by IT, and every step after by the one before, for good ("one behind": the
-- position a room ahead of the truth, each plan refused, nothing ever catching up). So
-- after any of them nothing is sent for a moment, and whatever was still coming lands
-- with no step out for it to be mistaken for. `hold_until` is the clock second walking
-- may resume at.
-- WALKED, AND STILL UNWALKED (2.6.0). Every exploring walk ends by taking an exit the map
-- has as never walked. If the same exit of the same room comes up as never walked again
-- after we have "taken" it - twice - then we never did: the steps are being counted against
-- some other room. (Seen on a simulated sea as a bot pacing two rooms of a corridor for
-- ever, each step confirmed by the answer to the one before.) `taken[z|x|y|dir]` counts them
-- for this map; a relearn, a reset or finding ourselves again starts it over.
local taken = {}
local HOLD_SECS = 2
local hold_until = 0
local function hold() hold_until = math.max(hold_until, now + HOLD_SECS) end

-- FOLLOWING SOMEONE ELSE (2.7.0). Led through a sea by another player you send nothing, so
-- there is no step of ours for an arrival to answer - and until now every such room was
-- written over the one before it. With Follow on the bot stays passive (nothing sent,
-- nothing attacked) and works out WHICH WAY each arrival went, so the map and the frontier
-- are there to take over with ('cs auto on'). See "following" below for how.
--   on:     the mode
--   here:   the room we stand in as last described - { exits = set, pic = picture }
--   info:   this arrival's Room.Info, kept until its header prints (the end of the burst)
--   pic1:   a Room.Map this arrival that draws a different maze from the one before
--   hint / leave: what the MUD's text said about the move (see the two triggers)
--   last:   the direction of the last step followed
--   shelf:  the map from before a step nobody could place (see F.shelve)
--   cands:  the places on the shelved map that fitted the room we are leaving
local F = { on = false, steps = 0 }

-- forward declarations (mutually recursive)
local cs_draw, cs_step, cs_advance, mark_dirty, build_panel
local soft_relearn
local lost_check, begin_lost, off_the_map

-- Leaving the room: what we saw of it no longer describes where we stand - unless the move
-- is refused, and then it does again.
-- (Called twice for one move in the real client - the send, then onCommand seeing it - so
-- only the first, with something to put aside, counts.)
local function leave_room()
  if next(obs) then
    obs_prev = obs
    if lost then lost.moved = lost.moved + 1 end
  end
  obs = {}
end
local function stay_in_room()
  if obs_prev then
    obs = obs_prev ; obs_prev = nil
    if lost then lost.moved = math.max(0, lost.moved - 1) end
  end
end
-- what the buttons last showed, so the panel is only rebuilt when it would look different
local panel_on, panel_auto, panel_paused, panel_loop = nil, nil, nil, nil
-- The 3D view (2.5.0): on/off (persisted), whether this Scrye can draw it at all (plugin
-- API 1.24 brought both the scene3d widget and scrye.api), the camera-reset token, the
-- last scene sent, and what the panel was last built with.
local V3 = { on = false, has = false, token = 0, last = "", panel = nil }
do
  local maj, min = tostring(scrye.api or ""):match("^(%d+)%.(%d+)")
  maj, min = tonumber(maj), tonumber(min)
  V3.has = maj ~= nil and (maj > 1 or (maj == 1 and min >= 24))
  V3.on = V3.has and scrye.store.get("view3d") == "1"
  -- plugin API 1.27 draws a map as rooms with borders and connectors, flat and in 3D (2.10.0)
  V3.rooms = maj ~= nil and (maj > 1 or (maj == 1 and min >= 27))
end

-- the original drew ":: CSS ::" in red/grey/red before every message
local function note(s) scrye.print("@{#FD2083,bold}::@{} @{#4BE4FF}CSS@{} @{#FD2083,bold}::@{} " .. s) end

-- THE TRAIL (2.6.0): the last moves and what answered them, kept so that a bot found lost
-- can say how it got there - 'cs trail' prints it. Each line is the plugin clock's second
-- and one event: a step sent, what confirmed it and where that put us, a refusal, a wait.
local TRAIL_MAX = 80
local trail_log = {}
local function trail(s)
  trail_log[#trail_log + 1] = string.format("%5d  %s", now, s)
  if #trail_log > TRAIL_MAX then table.remove(trail_log, 1) end
end

-- ---------- phone notifications (plugin.<id>.notify convention) ----------
-- Default ON: this is an AFK bot, and every notify below is a moment it has STOPPED
-- and is waiting on you — the goal in the room, a wimpy retreat, the sea explored out.
local notify_on = scrye.store.get("notify") ~= "0"

local function publish_notify_state()
  scrye.setState(P .. "notify",
    string.format("Bot pauses & finds\tgoal found / wimpy pause / out of rooms\t%s\tcs notify %s",
      notify_on and "on" or "off", notify_on and "off" or "on"))
end

local function pnotify(s) if notify_on then scrye.notify(s) end end

local function parse_goals()
  goals = {}
  for w in goal:lower():gmatch("[%w_]+") do goals[#goals + 1] = w end
end
parse_goals()

-- ---------- coordinates (diagonals: x/y only) ----------
local DELTA = {
  n = {0,1,0},  s = {0,-1,0}, e = {1,0,0},  w = {-1,0,0},
  u = {0,0,1},  d = {0,0,-1},
  ne = {1,1,0}, nw = {-1,1,0}, se = {1,-1,0}, sw = {-1,-1,0},
  north = {0,1,0}, south = {0,-1,0}, east = {1,0,0}, west = {-1,0,0},
  up = {0,0,1}, down = {0,0,-1},
  northeast = {1,1,0}, northwest = {-1,1,0}, southeast = {1,-1,0}, southwest = {-1,-1,0},
}
-- opposite direction (short forms), to avoid an immediate backtrack on a blind step
local OPP = { n="s", s="n", e="w", w="e", u="d", d="u", ne="sw", sw="ne", nw="se", se="nw" }

local function moved(p, dir)
  local d = DELTA[dir]
  if not d then return nil end
  return { x = p.x + d[1], y = p.y + d[2], z = p.z + d[3] }
end

local function get_room(p)
  local zt = rooms[p.z]; if not zt then return nil end
  local xt = zt[p.x]; if not xt then return nil end
  return xt[p.y]
end

local function add_room(p)
  rooms[p.z] = rooms[p.z] or {}
  rooms[p.z][p.x] = rooms[p.z][p.x] or {}
  if not rooms[p.z][p.x][p.y] then
    rooms[p.z][p.x][p.y] = { exits = {} }
    map_serial = map_serial + 1
  end
  return rooms[p.z][p.x][p.y]
end

local function room_count()
  local n = 0
  for _, zt in pairs(rooms) do
    for _, xt in pairs(zt) do
      for _ in pairs(xt) do n = n + 1 end
    end
  end
  return n
end

-- We took this exit, so it is walked -- whatever the server has got round to saying. The
-- server's own bit only reaches us inside a Room.Info for the room we LEFT, and Room.Info is
-- suppressed whenever the payload has not changed, so waiting for it left exits reading
-- "never walked" long after we had walked them, and the frontier kept handing them back.
local function mark_walked(p, dir)
  local room = get_room(p)
  if room and room.exits[dir] then room.exits[dir] = "old" end
end

-- Is this exit already queued? set_exits blanks the room and re-adds every exit each time
-- the room is described, and a room is described on every visit, so without this each visit
-- queued the same unwalked exits again. The pile then outgrew the bounded BFS sweep and the
-- reachable entries sat behind forty stale copies of the unreachable ones.
local function queued(p, dir)
  for i = 1, #frontier do
    local e = frontier[i]
    if e.dir == dir and e.x == p.x and e.y == p.y and e.z == p.z then return true end
  end
  return false
end

-- `state` is what the SERVER says about this exit: "new" (never walked), "old" (walked), or
-- nil when we only know the exit's name -- the room header lists directions and no
-- destinations, so it must not overwrite what we already knew.
local function add_exit(p, dir, state)
  local room = get_room(p) or add_room(p)
  if not room.exits[dir] then
    room.exits[dir] = state or true
    map_serial = map_serial + 1
    local target = moved(p, dir)
    -- The server's answer comes FIRST. Our own test -- "is there a room at the coordinate
    -- this exit leads to?" -- is only as good as the dead reckoning behind it, and a
    -- collision (two real rooms landing on one square) makes an unwalked exit look visited.
    -- That is how a barely-touched sea once reported "Out of rooms!". An exit the server
    -- still reports as 0 has never been walked, whatever our coordinates believe.
    if (state == "new" or (target and not get_room(target))) and not queued(p, dir) then
      frontier[#frontier + 1] = { x = p.x, y = p.y, z = p.z, dir = dir }
    end
  elseif state then
    room.exits[dir] = state
  end
end

-- ---------- persistence (scrye.store, strings only) ----------
-- "map":      one room per line  "z|x|y|dir1,dir2,..."
-- "frontier": one entry per line "z|x|y|dir"
-- "pos":      "x|y|z"
-- "excluded": one long name per line
-- scalars:    killname, goal, kill_delay, rest_below, rest_secs, seanum,
--             sea_elapsed (seconds into the current sea, if one is running)
local function save_state()
  local out = {}
  for z, zt in pairs(rooms) do
    for x, xt in pairs(zt) do
      for y, room in pairs(xt) do
        local ex = {}
        for d in pairs(room.exits) do ex[#ex + 1] = d end
        out[#out + 1] = z .. "|" .. x .. "|" .. y .. "|" .. table.concat(ex, ",")
      end
    end
  end
  scrye.store.set("map", table.concat(out, "\n"))
  local fr = {}
  for _, e in ipairs(frontier) do fr[#fr + 1] = e.z .. "|" .. e.x .. "|" .. e.y .. "|" .. e.dir end
  scrye.store.set("frontier", table.concat(fr, "\n"))
  scrye.store.set("pos", pos.x .. "|" .. pos.y .. "|" .. pos.z)
  scrye.store.set("killname", killname)
  scrye.store.set("goal", goal)
  scrye.store.set("kill_delay", tostring(kill_delay))
  scrye.store.set("rest_below", tostring(rest_below))
  scrye.store.set("rest_secs", tostring(rest_secs))
  scrye.store.set("seanum", tostring(seanum))
  if sea_time then
    scrye.store.set("sea_elapsed", tostring(now - sea_time))
  else
    scrye.store.delete("sea_elapsed")
  end
  local exl = {}
  for n in pairs(excluded) do exl[#exl + 1] = n end
  scrye.store.set("excluded", table.concat(exl, "\n"))
end

-- debounced write-through: any cs_draw marks dirty, flushed 3 s later
local dirty_timer = nil
mark_dirty = function()
  if dirty_timer then return end
  dirty_timer = scrye.after(3, function()
    dirty_timer = nil
    save_state()
  end)
end

local function load_state()
  local r = scrye.store.get("map")
  if r and r ~= "" then
    for line in r:gmatch("[^\n]+") do
      local z, x, y, ex = line:match("^(-?%d+)|(-?%d+)|(-?%d+)|(.*)$")
      if z then
        local room = add_room({ x = tonumber(x), y = tonumber(y), z = tonumber(z) })
        for d in ex:gmatch("[^,]+") do room.exits[d] = true end
      end
    end
  end
  local f = scrye.store.get("frontier")
  if f and f ~= "" then
    for line in f:gmatch("[^\n]+") do
      local z, x, y, d = line:match("^(-?%d+)|(-?%d+)|(-?%d+)|(.*)$")
      if z then frontier[#frontier + 1] = { x = tonumber(x), y = tonumber(y), z = tonumber(z), dir = d } end
    end
  end
  local p = scrye.store.get("pos")
  if p then
    local x, y, z = p:match("^(-?%d+)|(-?%d+)|(-?%d+)$")
    if x then pos = { x = tonumber(x), y = tonumber(y), z = tonumber(z) } end
  end
  local exl = scrye.store.get("excluded")
  if exl then for n in exl:gmatch("[^\n]+") do excluded[n] = true end end
  local pty = scrye.store.get("party")
  if pty then for n in pty:gmatch("[^\n]+") do party[n] = true end end
  MEM.on = scrye.store.get("members") ~= "0"
  killname = scrye.store.get("killname") or "mutant"
  goal = scrye.store.get("goal") or "cask portal"
  parse_goals()
  kill_delay = tonumber(scrye.store.get("kill_delay") or "") or 2.5
  rest_below = tonumber(scrye.store.get("rest_below") or "") or 0
  rest_secs = tonumber(scrye.store.get("rest_secs") or "") or 60
  seanum = tonumber(scrye.store.get("seanum") or "") or 1
  local se = tonumber(scrye.store.get("sea_elapsed") or "")
  if se then sea_time = now - se end
  if not get_room(pos) then add_room(pos) end
end

-- ---------- party whitelist ----------
-- The MUSHclient version read the area-bot plugin's "party" variable, which Scrye has
-- no equivalent for (no cross-plugin reads), so the whitelist had no producer and every
-- =P= line stopped the bot killing. Names are kept here instead; a world variable named
-- "party" is still honoured if anything else sets one.

local function party_list()
  local t = {}
  for n in pairs(party) do t[#t + 1] = n end
  table.sort(t)
  return t
end

local function save_party()
  scrye.store.set("party", table.concat(party_list(), "\n"))
end

local function in_party(name)
  if MEM.has(name) then return true end
  local low = (name or ""):lower()
  for member in pairs(party) do
    if low:find(member, 1, true) then return true end
  end
  local wv = scrye.getVariable("party")
  if wv ~= nil and wv ~= "" then
    for member in wv:gmatch("[^\n,]+") do
      member = member:gsub("^%s+", ""):gsub("%s+$", ""):lower()
      if member ~= "" and low:find(member, 1, true) then return true end
    end
  end
  return false
end

-- ---------- wasm pathfinder delegation ----------
-- Same protocol 3s-map speaks (see sdk/rust/plugins/3s-pathfinder): searches are
-- delegated over synchronous inter-plugin events, the graph ships only when our
-- map_serial says the pathfinder's per-area cache is stale, and no reply at all means
-- no pathfinder is loaded — callers fall back to the local bfs below.
local SHORT_DIR = {
  n="n", s="s", e="e", w="w", u="u", d="d", ne="ne", nw="nw", se="se", sw="sw",
  north="n", south="s", east="e", west="w", up="u", down="d",
  northeast="ne", northwest="nw", southeast="se", southwest="sw",
}

local function rooms_to_list()
  local list = {}
  for z, zt in pairs(rooms) do
    for x, xt in pairs(zt) do
      for y, r in pairs(xt) do
        local seen, ex = {}, {}
        for d in pairs(r.exits) do
          local c = SHORT_DIR[d]
          if c and not seen[c] then seen[c] = true; ex[#ex + 1] = c end
        end
        list[#list + 1] = { x = x, y = y, z = z, exits = ex }
      end
    end
  end
  return list
end

local path_req_id = 0
local path_reply = nil
scrye.on("map.path.result", function(data)
  local t = scrye.json.decode(data)
  if type(t) == "table" then path_reply = t end
end)

-- One synchronous exchange. opts = { to = {x,y,z} } or { targets = { {x,y,z}, ... } }
-- (targets in PRIORITY order — the reply's index is the first reachable one).
-- Returns the reply table, or nil when no pathfinder answered.
local function ask_pathfinder(opts, allow_up)
  path_req_id = path_req_id + 1
  local req = {
    id = path_req_id, area = "chaos-sea", serial = map_serial,
    allowUp = allow_up and true or false,
    from = { x = pos.x, y = pos.y, z = pos.z },
    to = opts.to, targets = opts.targets,
  }
  path_reply = nil
  scrye.emit("map.path.find", scrye.json.encode(req))
  if type(path_reply) == "table" and path_reply.id == path_req_id and path_reply.needArea then
    req.rooms = rooms_to_list()
    path_reply = nil
    scrye.emit("map.path.find", scrye.json.encode(req))
  end
  local r = path_reply
  path_reply = nil
  if type(r) ~= "table" or r.id ~= path_req_id or r.needArea then return nil end
  return r
end

-- ---------- BFS through known rooms, returns dir list ----------
-- allow_up: if false/nil, the path never climbs 'up' (so exploration won't
-- wander back onto an already-cleared floor). cs_leave passes true to go home.
local function bfs(src, dst, allow_up)
  if src.x == dst.x and src.y == dst.y and src.z == dst.z then return {} end
  local key = function(p) return p.z .. "|" .. p.x .. "|" .. p.y end
  local came = { [key(src)] = { dir = false } }
  local queue, qi = { src }, 1
  local found = nil
  while queue[qi] do
    local cur = queue[qi]; qi = qi + 1
    if cur.x == dst.x and cur.y == dst.y and cur.z == dst.z then found = cur break end
    local room = get_room(cur)
    if room then
      for dir in pairs(room.exits) do
        if allow_up or (dir ~= "u" and dir ~= "up") then
          local nxt = moved(cur, dir)
          if nxt and get_room(nxt) and not came[key(nxt)] then
            came[key(nxt)] = { dir = dir, prev = cur }
            queue[#queue + 1] = nxt
          end
        end
      end
    end
    if qi > 50000 then break end
  end
  if not found then return nil end
  local path = {}
  local node = came[key(found)]
  while node and node.dir do
    table.insert(path, 1, node.dir)
    node = came[key(node.prev)]
  end
  return path
end

-- ---------- room exits (from Room.Info) ----------
-- The server states exits as an OBJECT, direction -> destination room number. In the sea
-- every destination is the sea's own number or 0, so the VALUES carry nothing at all. The
-- KEYS are the answer, and they are complete -- which the '(n,s,e)' text in the room header
-- was not always, and which no longer costs a MUD display setting to obtain.
-- `dests` is Room.Info's exits object: direction -> destination room number. Optional,
-- because the room header gives names only.
--
-- The destination NUMBER is worthless in the maze -- every room is 60494 -- but whether it is
-- zero is not. 0 means you have not taken that exit; a number means you have. That is the
-- server keeping the exploration record for us, and it cannot drift the way our coordinates
-- can. `out` is the exception that proves it: it always points at 266, the sea's entrance.
-- `replace` says the caller's list is the WHOLE truth about this room and anything missing
-- from it is gone. Only two sources may claim that: Room.Info's exits object and the room
-- header's '(n,s,e)' list, both of which state every exit the room has. The LOS picture is a
-- reading of a drawing that is cropped to what is in sight, so it merges: it may add an exit
-- it can see and may never remove one it cannot.
-- A set of exit names as one comparable word: "e,n,s" (short forms, sorted; 'out' and
-- anything else that is not a direction left out).
local function exits_word(names)
  local seen, t = {}, {}
  for _, k in ipairs(names) do
    local d = SHORT_DIR[k]
    if d and not seen[d] then seen[d] = true ; t[#t + 1] = d end
  end
  table.sort(t)
  return table.concat(t, ",")
end

-- IS THIS THE ROOM THE MAP HAS HERE? (2.6.0) The sea is static, so a room that has stated
-- its exits in full states the same ones on every visit. When the room we have just walked
-- into says something else, the map is not wrong - WE are, about where we stand - and
-- writing this room over that one is how one missed step used to turn into a map nothing
-- could be routed through. Returns nil when they agree or the map has nothing firm to
-- compare (`told`: the room stated its exits itself this session, and no refusal has
-- taken one away since), else the two exit lists, the map's and the room's.
local function contradicts(keys)
  local room = get_room(pos)
  if not (room and room.told) then return nil end
  local have = {}
  for k in pairs(room.exits) do have[#have + 1] = k end
  local a, b = exits_word(have), exits_word(keys)
  if a ~= b then return a, b end
  return nil
end

local function set_exits(keys, dests, replace)
  local room = get_room(pos) or add_room(pos)
  local prev = room.exits or {}
  if replace ~= false then room.exits = {} ; room.told = true end
  for _, exit in ipairs(keys) do
    -- What the server says about this exit, or what we already knew if it said nothing.
    -- Never downgrade: the header path carries no destinations and must not erase the bit.
    local state
    local d = dests and dests[exit]
    if d ~= nil then state = (d == 0) and "new" or "old"
    else               state = prev[exit] end

    if exit == "out" then
      -- the way out of the sea, don't queue it
    elseif exit == "u" or exit == "up" then
      -- remember it for pathing back, but never queue it for exploring
      room.exits[exit] = state or true
    elseif DELTA[exit] then
      add_exit(pos, exit, state)
      if exit == "d" or exit == "down" then
        local t = moved(pos, exit)
        if state == "new" or (t and not get_room(t)) then note("DOWN exit here!") end
      end
    end
  end
end

-- "Layer three of the Sea of Chaos" -> 3. Word forms, because that is what the server
-- writes; anything unrecognised returns nil and dead reckoning simply stands.
local LAYER_WORD = { one=1, two=2, three=3, four=4, five=5, six=6, seven=7, eight=8,
  nine=9, ten=10, eleven=11, twelve=12, thirteen=13, fourteen=14, fifteen=15,
  sixteen=16, seventeen=17, eighteen=18, nineteen=19, twenty=20 }
local function layer_of(name)
  local w = tostring(name or ""):match("^[Ll]ayer%s+(%w+)")
  if not w then return nil end
  return LAYER_WORD[w:lower()] or tonumber(w)
end

-- The layer the server names is the one coordinate in the sea that cannot drift, so where
-- dead reckoning disagrees with it the server wins. ANCHORED rather than assigned: nothing
-- here assumes which way the layer numbers run or where they start, only that the layer and
-- z move together by one. The first layer seen ties the two together; every one after that
-- is checked against it.
local function anchor_layer(layer)
  if not layer then return end
  if not layer_base then layer_base = pos.z + layer return end
  local z = layer_base - layer
  if z ~= pos.z then
    note(string.format("layer %d: z corrected %d -> %d", layer, pos.z, z))
    pos.z = z
  end
end

-- ---------- Seid, from the best feed available ----------
-- Guild.State (the Viking GMCP, live 27 Aug) carries Seid as points.vitka - the number
-- in the status line's S[cur|max] slot - and the MIP vik.* state is dead on a GMCP
-- world, so the GMCP number wins once seen. The vik.* reads stay as the fallback for a
-- MIP character. (vitka = Seid is read off the live capture where points.vitka tracked
-- S[..] exactly; if resting ever floors on the wrong number, re-check that mapping.)
local seid_gmcp = nil
scrye.onGmcp("Guild.State", function(json)
  local ok, t = pcall(scrye.json.decode, json)
  if not ok or type(t) ~= "table" then return end
  local p = t.points
  if type(p) == "table" and tonumber(p.vitka) then seid_gmcp = tonumber(p.vitka) end
end)

local function get_seid()
  if seid_gmcp then return seid_gmcp end
  local s = tonumber(scrye.getState("vik.seid"))
  if s then return s end
  local ser = scrye.getState("vik.ser") or ""
  return tonumber(ser:match("%f[%w]SEID=(%d+)"))
end

-- The truth about combat, from the best feed available. The client's enemy.name state is
-- fed by MIP as well as GMCP - and 3Scapes runs them TOGETHER (verified live 29 Aug; the
-- 25 Aug "one or the other" belief was wrong) - but a character that skips the MIP
-- handshake has only GMCP, and there the fight END went unreliable:
-- whether a terminal Char.Combat arrives at the kill, and what it carries, is unverified.
-- Every recovery path in this bot gates on in_combat(), so one stale enemy.name wedged it
-- over a corpse for good. So: track the RAW Char.Combat stream ourselves, and give
-- activity a shelf life - rounds arrive every couple of seconds while anything is hitting
-- us, and silence longer than CC_STALE means the fight is over no matter what the last
-- payload said. No terminal needed; any terminal shape accepted. A character still on
-- MIP without GMCP never sees a Char.Combat and keeps the old state fallback.
local cc_seen   = false   -- a Char.Combat has arrived: GMCP is the combat authority now
local cc_active = false   -- ...and the last one said something is hitting us
local cc_at     = 0       -- clock stamp of the last one that said so
local CC_STALE  = 8       -- seconds of silence after which a "fight" is a memory

scrye.onGmcp("Char.Combat", function(json)
  local ok, c = pcall(scrye.json.decode, json)
  if not ok or type(c) ~= "table" then return end
  cc_seen = true
  -- BOTH attacker and live rounds: a terminal that keeps the attacker's name but zeroes
  -- the rounds is a fight report, not a fight.
  cc_active = tostring(c.attacker or "") ~= "" and (tonumber(c.rounds) or 0) > 0
  if cc_active then cc_at = now end
end)

local function in_combat()
  if cc_seen then
    return cc_active and (now - cc_at) < CC_STALE
  end
  local e = scrye.getState("enemy.name")
  return e ~= nil and e ~= ""
end

-- ---------- seid resting ----------
local function cs_rest_over()
  if not resting then return end
  resting = false
  local seid = get_seid()
  if rest_below > 0 and seid and seid < rest_below then
    -- still low: rest another round (cs_start_rest inlined below via recursion)
    resting = true
    rest_until = now + rest_secs
    note(string.format("Seid low (%s < %d) - resting %ds before moving on", tostring(seid), rest_below, rest_secs))
    scrye.after(rest_secs, cs_rest_over)
    cs_draw()
    return
  end
  note("Seid recovered - resuming")
  if enabled and not paused and not fighting then
    if plan then cs_advance()
    elseif auto then cs_step() end
  end
  cs_draw()
end

local function cs_start_rest(seid)
  resting = true
  rest_until = now + rest_secs
  note(string.format("Seid low (%s < %d) - resting %ds before moving on", tostring(seid), rest_below, rest_secs))
  scrye.after(rest_secs, cs_rest_over)
  cs_draw()
end

-- ---------- walking (one confirmed move at a time) ----------
-- plan = { dirs = {...}, idx = n, awaiting = bool, kind = "explore"|"leave", entry = frontier-entry }

cs_advance = function()
  if not enabled or not plan or plan.awaiting or paused or resting then return end
  if fighting or in_combat() then fighting = true return end
  if plan.idx > #plan.dirs then
    local kind, plan_entry = plan.kind, plan.entry
    plan = nil
    if kind == "explore" then
      steps_done = steps_done + 1
      local e = plan_entry
      if e then
        local k = e.z .. "|" .. e.x .. "|" .. e.y .. "|" .. e.dir
        taken[k] = (taken[k] or 0) + 1
      end
      -- Deliberately NOT cs_step() here. This runs on the PROMPT, and the prompt can arrive
      -- before Room.Map does -- Room.Map being what ends an arrival burst. Stepping straight
      -- on would put the next move on the wire while the burst for the room we are standing
      -- in is still coming, and that burst's Room.Map would then confirm the step that had
      -- only just gone out. The real arrival would find nothing awaiting it, and mid-fight
      -- that reads as a wimpy retreat.
      --
      -- What it does instead is ASK whether the burst has ended, and `armed` is exactly that
      -- answer: only Room.Map sets it. So when Room.Map has already been and gone, stepping
      -- straight on is safe and the walk keeps its old pace; when it has not, this does
      -- nothing and the arming itself starts the step on the next prompt.
      --
      -- Waiting unconditionally was wrong, and visibly so: after every kill the prompt that
      -- retires the plan is the one AFTER the fight, by which time Room.Map is long past.
      -- The bot sat there until the watchdog nudged it, twenty seconds a corpse.
      if auto then cs_step() end   -- the gate in cs_advance decides whether it may go
    else
      note("arrived back at start")
      auto = false
    end
    cs_draw()
    return
  end
  -- THE GATE, and the only one. Every movement this plugin ever sends leaves through the
  -- line below -- the idle step, the continuation of a route, the blind re-orient step -- so
  -- this is where the rule belongs rather than in each caller.
  --
  -- The rule: a step may go out only once Room.Map has ended the burst for the room we are
  -- standing in, and `armed` is exactly that fact -- nothing else sets it. Send inside a
  -- burst and that burst's own Room.Map, still in flight, confirms the step which has only
  -- just left; pos then advances twice for one real move, two rooms land on one coordinate,
  -- and the router starts planning through exits that are not there. The symptom is a
  -- refusal for a direction the room visibly does not have.
  --
  -- Gating the callers one at a time missed this. The CONTINUATION of a multi-step route
  -- goes out from here on the prompt, which can beat Room.Map -- so single-step plans were
  -- fine and long routes drifted, which is why it only happened sometimes.
  if not armed then return end
  if now < hold_until then return end      -- the line is being let go quiet: the ticker resumes
  if cs_flags.handing > 0 then return end  -- the corpse first: the kill after it resumes the walk
  armed = false
  plan.awaiting = true
  cs_flags.seq = cs_flags.seq + 1
  plan.seq = cs_flags.seq
  plan.sent_at = now            -- anything older than this is not what is printing
  plan.answered = nil           -- no prompt since THIS step went out (see cs_step_timeout)
  plan.lag_said = nil
  -- The room we are leaving stops being interesting the moment we commit to leaving it, and
  -- clearing HERE rather than on arrival is what makes a Room.Info-less move safe: the new
  -- room's Room.Contents can land before anything confirms we arrived.
  cs_flags.item = false; cs_flags.gold = false; cs_flags.player = false
  room_goal_idx = nil; room_goal_word = nil
  pending_mob = nil
  contents_seen = false
  MOBS.here = {} ; MOBS.fought = false
  last_dir = plan.dirs[plan.idx]
  leave_room()                  -- what we saw belongs to the room behind us now
  trail(string.format("> %s  from [%d %d %d]", plan.dirs[plan.idx], pos.x, pos.y, pos.z))
  scrye.send(plan.dirs[plan.idx])
end

-- The room that has just described itself is not the one the map has where we believe we
-- are. Nothing is written; the position is treated as unknown and looked for on the saved
-- map, exactly as after a teleport - `soft`: if it cannot be found, the bot relearns from
-- where it stands instead of waiting for you (it was never thrown anywhere; it miscounted).
-- Only for a step the bot took itself, or any arrival while it is exploring on Auto: with
-- Auto off you are walking, and a room the bot cannot account for is yours to explain -
-- it is written where the bot believes it stands, as it always was.
-- Returns true when it has taken the arrival over.
off_the_map = function(keys, ours)
  if paused or lost or sea_entering or not (ours or auto) then return false end
  local have, see = contradicts(keys)
  if not have then return false end
  note(string.format("this is not the room the map has at [%d %d %d] (map: %s - here: %s)",
    pos.x, pos.y, pos.z, have ~= "" and have or "no exits", see ~= "" and see or "no exits"))
  trail(string.format("  MISMATCH at [%d %d %d]: map %s, room %s", pos.x, pos.y, pos.z, have, see))
  if plan and plan.entry then table.insert(frontier, 1, plan.entry) end
  begin_lost("a step went astray somewhere")
  lost.soft = true
  hold()
  cs_draw()
  return true
end

-- ---------- arrival (Room.Info) ----------
-- Room.Info is sent when you CHANGE ROOM and at no other time -- 'look' and '!glance'
-- produce none -- so this firing IS a move. None of the old "was that our step, or a
-- redisplay somebody else asked for?" reasoning is needed; what remains is only WHOSE
-- move it was, and the bot already knows whether it ordered one.
local function on_room_info(json)
  if not enabled then return end
  local ok, info = pcall(scrye.json.decode, json)
  if not ok or type(info) ~= "table" then
    note("Room.Info did not decode as an object - ignoring")
    return
  end
  -- Keys AND destinations. The number itself says nothing -- every maze room is 60494 -- but
  -- whether it is ZERO is the server's own record of which exits you have walked, which is
  -- worth more than anything dead reckoning can work out. Sorted so the exit list is stable
  -- between rooms and can be compared.
  local keys, dests = {}, {}
  if type(info.exits) == "table" then
    for d, v in pairs(info.exits) do
      local k = tostring(d):lower()
      keys[#keys + 1] = k
      local n = tonumber(v)
      if n then dests[k] = n end     -- unparseable: leave it unknown rather than guess
    end
    table.sort(keys)
  end
  local layer = layer_of(info.name)
  local was_layer = last_layer
  local tp = teleported
  teleported = false
  -- A new room (or the same one re-sent): its exits and layer, and no picture of it yet.
  local left_judged = obs.judged
  if layer then
    local set = {}
    for _, k in ipairs(keys) do
      local d = SHORT_DIR[k]
      if d then set[d] = true end
    end
    obs = { exits = set }
    last_layer = layer
  else
    obs = {}
  end

  -- Dragged a room by wimpy while lost: for the search, a move like any other (the room we
  -- left, moved that way); for the map, nothing - where we were is what we are looking for.
  if lost and wimpy_dir then
    local d = SHORT_DIR[wimpy_dir]
    wimpy_dir = nil
    lost.base = left_judged and lost.cands or nil
    lost.dir = d
    lost.moved = lost.moved + 1
    return
  end

  -- Two ways the arrival is not ours to confirm.
  --
  -- A teleport: the sea moved us, so the room is real but our position is not. Nothing in
  -- the payload can tell us where we are -- every maze room is num 60494 -- so the honest
  -- answer is to stop and say so, exactly as a wimpy retreat does.
  --
  -- Or we are not in the maze at all. The layer rooms are named "Layer N of the Sea of
  -- Chaos"; the sea's entrance is "A swirling Sea of Chaos", num 266, area "The Sea of
  -- Chaos", with 'out' for an exit. A room that names no layer is not one of the maze rooms
  -- this bot maps, and mapping it would put a room that does not belong onto the grid.
  if not paused and (tp or not layer) then
    plan = nil
    paused = true
    -- Three cases, and they need three different things done about them. You cannot leave
    -- the maze by accident -- the only ways out are the 'out' exit (never queued), 'retreat
    -- from the sea', and 'enter portal' at the cask -- so a room outside it means either the
    -- sea threw us out or you took one of those deliberately. Either way the recovery is to
    -- go back IN, not to reset a map that is about to be replaced.
    if tp and not layer then
      note(string.format("the sea threw us out to %s - 'enter sea' to go back in.", tostring(info.name)))
      pnotify("Chaos sea: thrown out of the maze - bot paused")
    elseif tp then
      begin_lost("teleported inside the maze")
    else
      note(string.format("left the maze (%s) - bot PAUSED.", tostring(info.name)))
      pnotify("Chaos sea: left the maze - bot paused")
    end
    cs_draw()
    return
  end

  -- A retreat we were told about, with the direction it took. Apply it: the map stays
  -- right, the pause happens at a position we actually know, and 'cs pause' is enough to
  -- carry on -- no 'cs set x y z' guessing.
  if wimpy_dir and not (plan and plan.awaiting) then
    local d = wimpy_dir
    wimpy_dir = nil
    local p2 = moved(pos, d)
    if p2 then pos = p2 end
    add_room(pos)
    plan = nil
    paused = true
    fighting = false
    set_exits(keys, dests)
    note(string.format("WIMPY - your legs ran away with you %s. Bot PAUSED at [%d %d %d];"
      .. " 'cs pause' to carry on.", d, pos.x, pos.y, pos.z))
    pnotify("Chaos sea: wimpy retreat " .. d .. " - bot paused")
    cs_draw()
    return
  end

  -- Following: nobody ordered this room, and which way it lies is worked out when its
  -- header has printed (F.header) - by then the picture is in too. Nothing is written here.
  if F.on and not (plan and plan.awaiting) then
    F.info = layer and { keys = keys, dests = dests, layer = layer, was = was_layer, at = now } or nil
    cs_flags.item = false; cs_flags.gold = false; cs_flags.player = false
    room_goal_idx = nil; room_goal_word = nil
    pending_mob = nil
    contents_seen = false
    return
  end

  local ours = false
  if plan and plan.awaiting then
    -- the bot's own move arriving: always confirm it, even mid-pause
    mark_walked(pos, plan.dirs[plan.idx])
    local p2 = moved(pos, plan.dirs[plan.idx])
    if p2 then pos = p2 end
    add_room(pos)
    trail(string.format("  = Room.Info (%s)  now [%d %d %d]", exits_word(keys), pos.x, pos.y, pos.z))
    cs_flags.owed = { at = now, word = exits_word(keys) }    -- this room's header is still to print
    plan.idx = plan.idx + 1
    plan.awaiting = false
    last_typed = nil          -- our step, not yours: do not let it explain a later move
    ours = true
    anchor_layer(layer)
    if paused then
      set_exits(keys, dests)         -- it's the bot's own maze room: map it
      cs_draw()
      return
    end
  elseif paused then
    -- Frozen: rooms you walk through while paused are ignored. This also covers the New Sea
    -- swap, which runs entirely while paused and changes room twice on the way -- 'retreat
    -- from the sea' lands somewhere that is not in the sea at all, and mapping it would seed
    -- the new maze with a phantom room and a frontier pointing at rooms that do not exist.
    return
  elseif fighting then
    local typed = typed_recently()
    if typed then
      -- You walked out of the fight yourself. Still worth stopping for: the bot was mid-kill
      -- and you have taken the controls.
      note("You walked " .. typed .. " during a fight - bot PAUSED. Walk back to the fight room,")
      pnotify("Chaos sea: you moved mid-fight - bot paused")
      paused = true
      note("then 'cs pause' to continue (or 'cs set x y z' if unsure where you are).")
      cs_draw()
      return
    end
    -- Nothing ordered a move and nothing announced one. A retreat SAYS so and names its
    -- direction, so this is not one: the maze rearranged itself around us and the server
    -- re-sent the room because its exits changed. We have not moved. Re-read the exits and
    -- carry on fighting -- calling this a wimpy is what was pausing the bot mid-kill and
    -- leaving the monster it had just walked up to unattacked.
    trail(string.format("  Room.Info mid-fight, nothing sent (%s)", exits_word(keys)))
    set_exits(keys, dests)
    cs_draw()
    return
  else
    -- A room nobody ordered, outside a fight. If you typed a direction a moment ago, that
    -- is the move: follow it, so walking a step by hand between the bot's own does not
    -- leave it believing it is still where it was (2.6.0).
    local typed = typed_recently()
    local p2 = typed and moved(pos, typed)
    if p2 then
      mark_walked(pos, SHORT_DIR[typed] or typed)
      pos = p2
      add_room(pos)
      last_typed = nil
      trail(string.format("  you walked %s  now [%d %d %d]", typed, pos.x, pos.y, pos.z))
    else
      trail(string.format("  Room.Info, nothing sent (%s)  at [%d %d %d]", exits_word(keys), pos.x, pos.y, pos.z))
    end
  end
  anchor_layer(layer)
  cs_flags.item = false; cs_flags.gold = false; cs_flags.player = false
  room_goal_idx = nil; room_goal_word = nil
  pending_mob = nil
  contents_seen = false          -- a new room: nothing has spoken for it yet
  if layer and off_the_map(keys, ours) then return end
  set_exits(keys, dests)
  -- NOT armed here. Room.Info is the FIRST thing in an arrival burst, not the last; arming
  -- on it let the bot send its next step while Room.Contents and Room.Map for the room it
  -- was standing in were still in flight -- and Room.Map confirms an outstanding step, so
  -- the tail of the old burst would confirm the step that had only just gone out. The step
  -- then had nothing awaiting it when the real arrival landed, and a Room.Info during a
  -- fight with no step outstanding reads as a wimpy retreat. It was not one.
  cs_draw()
end

-- the GOAL: a room with a cask (or whatever 'cs goal' is set to)
local function cs_reach_goal(gw)
  -- target item (cask/portal) is in the room: just PAUSE the bot. paused is the
  -- robust stop - cs_step/cs_advance/cs_on_prompt/watchdog all honour it.
  local mob_here = pending_mob
  paused = true
  plan = nil
  pending_mob = nil
  room_goal_idx = nil; room_goal_word = nil   -- handled; don't re-pause on unpause
  if loop and gw == "cask" then
    -- Loop: the swap opens the cask and leaves the sea, and a fight still going would come
    -- along - so the room is cleared first, by the ordinary kill chain (a killing blow
    -- re-kills until 'There is no X here'), and cs_loop_tick runs New Sea once it is quiet.
    -- Never with a player in the room: then it only waits for any fight to end.
    loop_wait, loop_quiet, loop_age_said = true, 0, false
    if mob_here and not cs_flags.player then
      fighting = true
      scrye.send("kill " .. killname)
    end
    note("CASK found - Loop: new sea once the room is clear ('cs loop off' to stop here).")
    pnotify("Chaos sea: CASK found - looping to a new sea")
    cs_draw()
    return
  end
  note(string.upper(gw) .. " found - bot PAUSED ('cs pause' / Pause button to continue).")
  pnotify("Chaos sea: " .. string.upper(gw) .. " found - bot paused")
  cs_draw()
end

local function cs_on_item(line)
  if not enabled or paused then return end
  cs_flags.item = true
  if not goal_found then
    local low = line:lower()
    for i, gw in ipairs(goals) do
      -- whole-word match: gw must be bounded by non-word chars (or line ends),
      -- so "cask" does not fire on "casket"/"cascade". gw is alnum/underscore
      -- only (see parse_goals), so it needs no pattern-escaping.
      if low:find("%f[%w]" .. gw .. "%f[%W]") then
        -- record only the highest-priority goal in the room (lower index in
        -- `goals` = higher priority). The action runs at the prompt, so cask
        -- beats portal no matter which item line printed first.
        if not room_goal_idx or i < room_goal_idx then
          room_goal_idx = i
          room_goal_word = gw
        end
        break
      end
    end
  end
end

local function cs_blocked()
  if not enabled or not plan or not plan.awaiting then return end
  local d = plan.dirs[plan.idx]
  plan.awaiting = false
  local room = get_room(pos)
  -- (the room's record is no longer what the room itself stated: not to be compared against)
  if room and d then room.exits[d] = nil ; room.told = nil end
  trail(string.format("  REFUSED %s  at [%d %d %d]", tostring(d), pos.x, pos.y, pos.z))
  hold()
  -- The refused step consumed the arming, and no Room.Map follows a move that did not
  -- happen -- so nothing would re-arm us and the bot would sit here. We are still standing
  -- in a room whose burst ended long ago; say so.
  armed = true
  note("blocked going " .. (d or "?") .. " - exit removed, replanning")
  if plan.entry then table.insert(frontier, 1, plan.entry) end   -- don't lose the in-flight target
  plan = nil
  if auto then scrye.after(1, function() cs_step() end) end
  cs_draw()
end

-- ---------- mobs / combat ----------
-- WHAT WALKS IN WITH YOU IS NOT THE SEA'S (2.6.0). Room.Contents files a companion as a
-- monster like any other - type, count, name, nothing about whose it is - so a Shaman's
-- manifestation or a pet that follows you made every room look occupied: 'kill mutant',
-- "There is no mutant here.", a second's wait, in every room of the sea, and a fight flag
-- raised for nothing each time (Joakim, 13 Dec 2026: the bot "stops going forward
-- sometimes" with a manifestation along). Two ways it is told apart:
--   * by its name, for the kinds seen: "A clear manifestation of Sapientia Mundi, Noctua
--     Maiorum" (the Shaman's - "growing", "clear", whatever the first word), and a pet,
--     named, titled and with its stance in braces: "Erm, the Genetic Experiment
--     {Offensive}", "Stabby, the Entropy Herald {Offensive}";
--   * by what the MUD says, for the kinds not seen: a monster still listed in the room
--     when our 'kill' is answered "There is no <keyword> here." - and nothing was fought
--     there - does not answer to the keyword. Twice, in two rooms, and it is left alone
--     for the session (once could be a mob that walked out as we swung).
local function companion(name)
  if name:lower():find("manifestation of ", 1, true) then return true end
  -- (the sea's own wear braces too - "A enormous misfigured abomination {chaotic}" - so it is
  --  the whole shape that says pet: "<its name>, the <what it is> {Stance}")
  if name:find("^[^,]+, the .+ {%u%a*}%s*$") then return true end
  if name:match("Tibbers the bright calico cat") or name:match("otter") then return true end
  return false
end

local function cs_on_mob(name)
  if not enabled then return end
  if excluded[name] or companion(name) or MOBS.spared[name] then return end
  MOBS.here[name] = true
  if fighting or paused then return end
  -- don't attack yet: wait for the prompt so we know if a player is here
  pending_mob = killname
end

local function cs_on_player(name)
  if not enabled then return end
  if in_party(name) then return end
  if not cs_flags.player then MEM.here = {} end      -- who is in the way, to ask about again
  MEM.here[#MEM.here + 1] = name
  cs_flags.player = true
end

local function cs_no_mob(name)
  if not (enabled and fighting) then return end
  if name ~= killname then return end      -- only OUR target counts as room-clear
  if cs_flags.handing > 0 then return end  -- the corpse is being dealt with: we ask again after it
  if in_combat() then return end           -- something is still hitting us
  -- Nothing here answers to the keyword, nothing was fought here, and the room still lists
  -- a monster: that one is not what we hunt (see `companion`).
  if not MOBS.fought then
    for n in pairs(MOBS.here) do
      MOBS.doubt[n] = (MOBS.doubt[n] or 0) + 1
      if MOBS.doubt[n] >= 2 and not MOBS.spared[n] then
        MOBS.spared[n] = true
        note(string.format("'%s' has been in two rooms with no %s to kill - it is not one: leaving it be for this"
          .. " session ('cs exclude %s' makes that permanent)", n, killname, n))
      end
    end
  end
  MOBS.here = {}
  fighting = false
  idle_fight_prompts = 0
  if paused then cs_draw() return end      -- e.g. the cask room cleared for Loop: stay put
  if plan then scrye.after(1, function() cs_advance() end)
  elseif auto then scrye.after(1, function() cs_step() end) end
  cs_draw()
end

-- 3S Corpses, when it is loaded and switched on, decides what the corpse gets (coffin,
-- preserved, the follower, absorbed). It goes FIRST, at the killing blow: the loot stays
-- on the ground when the corpse is dealt with (Joakim, 19 Dec 2026), so the post-kill
-- delay - your own looting - starts after it. It is told `corpse.kill`; it answers
-- `corpse.busy` on the spot when it takes the corpse and `corpse.done` when it has
-- finished, a few seconds at most. No answer (the plugin is not there, or is off) is no
-- wait at all.
local CORPSE = { busy = false, wait = 12 }   -- seconds, then on regardless
scrye.on("corpse.busy", function() CORPSE.busy = true end)
scrye.on("corpse.done", function() CORPSE.busy = false end)
-- 3S Loot, when it is loaded and on, picks things up by the area's rules (2.11.0). It is asked
-- the same way once the corpse is dealt with: `loot.kill`, `loot.busy`, `loot.done`. The "loot"
-- in corpse.kill tells it this kill is ours to hand over, not one to take up itself.
local LOOT = { busy = false, wait = 15 }
scrye.on("loot.busy", function() LOOT.busy = true end)
scrye.on("loot.done", function() LOOT.busy = false end)
local function hand_over(who, event, data, fn)
  who.busy = false
  scrye.emit(event, data)
  if not who.busy then return fn() end
  local tries = 0
  local function poll()
    tries = tries + 1
    if not who.busy or tries > who.wait * 2 then who.busy = false ; return fn() end
    scrye.after(0.5, poll)
  end
  poll()
end
local function corpse_handoff(fn)
  cs_flags.handing = cs_flags.handing + 1
  scrye.emit("merc.bury", "{}")            -- 3S Mercenary, before anybody touches the corpse
  hand_over(CORPSE, "corpse.kill", '{ "bot": "3s-chaossea", "loot": 1 }', function()
    hand_over(LOOT, "loot.kill", '{ "bot": "3s-chaossea" }', function()
      cs_flags.handing = cs_flags.handing - 1
      idle_fight_prompts = 0
      return fn()
    end)
  end)
end

local function cs_after_kill()
  if not (enabled and fighting) then return end
  if cs_flags.handing > 0 then return end   -- another fell meanwhile: its own hand-over ends here too
  if in_combat() then
    -- still fighting the next one: check again soon instead of giving up
    scrye.after(2, cs_after_kill)
    return
  end
  -- the room may hold more mobs: try again; "There is no X here." resumes the walk
  scrye.send("kill " .. killname)
end

local function cs_killblow()
  if not (enabled and fighting) then return end
  MOBS.fought = true
  kills = kills + 1
  cs_draw()          -- the count is on the panel; show it now, not at the next redraw
  -- the corpse first (3S Corpses, if it is there), then 3S Loot, then kill_delay so your own
  -- killing-blow triggers and looting act before the next swing
  corpse_handoff(function() scrye.after(math.max(1, kill_delay), cs_after_kill) end)
end

-- ---------- exits from the line-of-sight map ----------
-- Room.Map draws the rooms in sight as a grid: rooms every 2 columns and 2 rows, with the
-- link characters between them. The links touching '@' ARE the current room's exits.
--
-- This exists because Room.Info is not sent for every move. The server appears to send it
-- only when the payload CHANGES, and in the maze every room is num 60494, area "Unknown",
-- named for its layer -- so stepping between two rooms with the same exit set produces a
-- byte-identical payload and nothing goes out at all. Room.Map is sent every time.
--
-- Planar exits only. Up and down are not read from the payload's 'up'/'down' fields: they
-- have been 0 in every capture, so what a non-zero value means is unverified, and a phantom
-- down exit is the most damaging kind of error this bot can make -- DOWN always wins.
-- A room that gains or loses a 'd' has an exit set that DIFFERS, so Room.Info is sent for
-- it, and the map is not the only thing describing it.
local function exits_from_map(m)
  local rows = m and m.rows
  if type(rows) ~= "table" then return {} end
  local function at(r, c)
    local line = rows[r]
    if type(line) ~= "string" or c < 1 then return " " end
    return line:sub(c, c)
  end
  local r0, c0
  for r = 1, #rows do
    local line = rows[r]
    if type(line) == "string" then
      local c = line:find("@", 1, true)
      if c then r0, c0 = r, c break end
    end
  end
  if not r0 then
    -- No '@'. That is not a broken map: when the room you are standing in has a down exit,
    -- the marker for it REPLACES you at your own cell -- 'v' where '@' would be. '@' has
    -- been horizontally centred in every capture (col 8 of w:17), so look down that column
    -- for a marker instead.
    --
    -- What is deliberately NOT done here is turning that 'v' into a 'd' exit. Reading the
    -- position slightly wrong shows up immediately, because the exits then disagree with
    -- Room.Info. A phantom DOWN sends the bot hunting a descent that does not exist, and
    -- DOWN outranks everything in valid_entry -- the costs are not symmetric, and one
    -- sighting is not enough to spend the expensive one on. A room that HAS a 'd' has an
    -- exit set that differs from its neighbour's, so Room.Info is sent for it anyway.
    local mid = math.floor((tonumber(m.w) or 17) / 2) + 1
    for r = 1, #rows do
      local ch = at(r, mid)
      if ch == "v" or ch == "^" or ch == "+" then r0, c0 = r, mid break end
    end
  end
  -- Still nothing to stand on. Return nil rather than an empty list: an empty list would be
  -- written over the room's exits as "dead end", which is a far worse answer than "I could
  -- not read this map, keep what Room.Info already told us".
  if not r0 then return nil end
  local function orth(ch) return ch == "-" or ch == "|" end
  local found = {}
  if orth(at(r0, c0 - 1)) then found[#found + 1] = "w" end
  if orth(at(r0, c0 + 1)) then found[#found + 1] = "e" end
  if orth(at(r0 - 1, c0)) then found[#found + 1] = "n" end
  if orth(at(r0 + 1, c0)) then found[#found + 1] = "s" end
  -- Diagonals are drawn with the slash that points along them. 'X' is two links crossing
  -- and says nothing about which of them touches us, so it is not read.
  if at(r0 - 1, c0 - 1) == "\\" then found[#found + 1] = "nw" end
  if at(r0 - 1, c0 + 1) == "/"  then found[#found + 1] = "ne" end
  if at(r0 + 1, c0 - 1) == "/"  then found[#found + 1] = "sw" end
  if at(r0 + 1, c0 + 1) == "\\" then found[#found + 1] = "se" end
  table.sort(found)
  -- No link touching us is NOT "this room is a dead end". It is "this drawing did not show
  -- me one" -- the picture is cropped to what is in sight, and a link to a room outside it
  -- is simply not drawn. Returning the empty list here let it be written over the room as a
  -- dead end, which stranded the room: no exits meant no edges for BFS to walk and no
  -- frontier entry to walk to, and the bot re-oriented until it gave up. Same answer as an
  -- unreadable map: keep what we were told.
  if #found == 0 then return nil end
  return found
end

-- ---------- the locator: where on the saved map is this room? (2.4.0) ----------
-- Every maze room is num 60494, so a room cannot be recognised by name or number - but it
-- can by its SHAPE. The Room.Map picture is a patch of the maze around us: rooms every 2
-- columns and rows, the links between them drawn in. Slide that patch over the saved map
-- of the layer and look for the places where it fits.
--
-- A place FITS when nothing there contradicts what we see:
--   * the room mapped there has EXACTLY this room's exits (Room.Info / header: complete);
--   * every link the picture draws is an exit of a mapped room at one end or the other,
--     and a mapped room at either end that lacks it rules the place out;
--   * two rooms drawn side by side with NO link drawn between them, where the map has one,
--     rule it out too (the picture draws every link of what is in sight - even one leading
--     to a room out of sight);
--   * a room the picture draws where the map has none says nothing: unmapped.
--
-- Fitting is not enough to MOVE there. The danger is not two mapped places fitting - that is
-- seen and waited out - but the room we are in not being on the map at all while one mapped
-- place happens to look the same: a corridor looks like every other corridor (a review's
-- simulation placed 56 of 100 landings in unexplored rooms wrongly on that rule alone). So
-- a place must also EARN it, in bits of evidence: each room stood in is worth -log2 of how
-- common its exit set is on this map (a junction says far more than a corridor), and each
-- link the picture confirms on the map one bit more - each counted once along a walk.
-- Enough of it, a single surviving place, and no trail leading off the map: only then.
-- "Enough" grows with the map, because every mapped room is one more chance of a lookalike:
-- LOC_BITS plus log2 of the rooms mapped on the layer (~30 bits at 1000 rooms). Tuned on
-- simulated mazes - corridor-heavy ones the hardest - to zero wrong placements in
-- thousands of landings, mapped and unmapped.
local LOC_BITS = 20
local LINK_CHARS = { ["-"] = true, ["|"] = true, ["/"] = true, ["\\"] = true, ["X"] = true, ["x"] = true }

-- Where we stand in a Room.Map picture: rows, and '@' (or the down/up marker that replaces
-- it) as row, column - the same search exits_from_map makes for the links touching us.
local function find_self(m)
  local rows = m and m.rows
  if type(rows) ~= "table" then return nil end
  for r = 1, #rows do
    local line = rows[r]
    if type(line) == "string" then
      local c = line:find("@", 1, true)
      if c then return rows, r, c end
    end
  end
  local mid = math.floor((tonumber(m.w) or 17) / 2) + 1
  for r = 1, #rows do
    local line = rows[r]
    local ch = type(line) == "string" and line:sub(mid, mid) or " "
    if ch == "v" or ch == "^" or ch == "+" then return rows, r, mid end
  end
  return nil
end

-- The picture as map offsets from us (x east, y north): rooms; links, each as the room it
-- starts from and one of e, s, se, ne; and GAPS - two rooms drawn side by side with no link
-- between them. 'X' (two diagonals crossing) is not read, as in exits_from_map, and the two
-- pairs it might join are no gap either.
local function read_patch(m)
  local rows, r0, c0 = find_self(m)
  if not r0 then return nil end
  local cells, links, selfx = {}, {}, {}
  local cellset, linkset = {}, {}
  for r = 1, #rows do
    local line = rows[r]
    if type(line) == "string" then
      for c = 1, #line do
        local ch = line:sub(c, c)
        if ch ~= " " then
          local dr, dc = r - r0, c - c0
          local er, ec = dr % 2 == 0, dc % 2 == 0
          local l
          if er and ec then
            if not LINK_CHARS[ch] then
              cells[#cells + 1] = { dc // 2, -(dr // 2) }
              cellset[(dc // 2) .. "|" .. -(dr // 2)] = true
            end
          elseif ch == "-" and er then l = { (dc - 1) // 2, -(dr // 2), "e" }
          elseif ch == "|" and ec then l = { dc // 2, -((dr - 1) // 2), "s" }
          elseif ch == "/" and not er and not ec then l = { (dc - 1) // 2, -((dr + 1) // 2), "ne" }
          elseif ch == "\\" and not er and not ec then l = { (dc - 1) // 2, -((dr - 1) // 2), "se" }
          elseif (ch == "X" or ch == "x") and not er and not ec then
            linkset[((dc - 1) // 2) .. "|" .. -((dr + 1) // 2) .. "|ne"] = true   -- unknown: not a gap
            linkset[((dc - 1) // 2) .. "|" .. -((dr - 1) // 2) .. "|se"] = true
          end
          if l then
            links[#links + 1] = l
            linkset[l[1] .. "|" .. l[2] .. "|" .. l[3]] = true
            local dd = DELTA[l[3]]
            if l[1] == 0 and l[2] == 0 then selfx[l[3]] = true end
            if l[1] + dd[1] == 0 and l[2] + dd[2] == 0 then selfx[OPP[l[3]]] = true end
          end
        end
      end
    end
  end
  local gaps = {}
  for _, a in ipairs(cells) do
    for _, d in ipairs({ "e", "s", "se", "ne" }) do
      local dd = DELTA[d]
      if cellset[(a[1] + dd[1]) .. "|" .. (a[2] + dd[2])] and not linkset[a[1] .. "|" .. a[2] .. "|" .. d] then
        gaps[#gaps + 1] = { a[1], a[2], d }
      end
    end
  end
  return { cells = cells, links = links, self = selfx, gaps = gaps }
end

-- The maze a picture draws, as one comparable word: its rooms and links by offset from us,
-- whatever stands in the rooms left out.
local function pic_word(pic)
  local t = {}
  for _, c in ipairs(pic.cells) do t[#t + 1] = "c" .. c[1] .. "," .. c[2] end
  for _, l in ipairs(pic.links) do t[#t + 1] = "l" .. l[1] .. "," .. l[2] .. l[3] end
  table.sort(t)
  return table.concat(t, " ")
end

-- Both halves of the room in hand, and from the SAME room: every link the picture draws
-- from us must be one of the exits. A picture of the next room with the exits of this one
-- (a step in flight) disagrees with itself and is not matched at all.
local function obs_ready(o)
  if not (o.exits and o.pic) then return false end
  for d in pairs(o.pic.self) do
    if not o.exits[d] then return false end
  end
  return true
end

local function has_exit(room, d)
  for k in pairs(room.exits) do
    if SHORT_DIR[k] == d then return true end
  end
  return false
end

local function exit_key(set)
  local t = {}
  for d in pairs(set) do t[#t + 1] = d end
  table.sort(t)
  return table.concat(t, ",")
end

-- How surprising an exit set is on THIS map, in bits: -log2 of its share of the mapped
-- rooms of the layer (smoothed, so a set the map has never seen is worth a little more
-- than its rarest; every layer when it is not known).
-- `given`: a direction the room is already known to have - the way back, when we walked in
-- - so only what the set says BEYOND that counts. Walk west into a room and its east exit
-- is no news; counting it as news is how a simulation once "proved" a wrong place in four
-- rooms of corridor.
local function exit_bits(z)
  local counts, sets = {}, {}
  for lz, zt in pairs(rooms) do
    for _, xt in pairs((z == nil or lz == z) and zt or {}) do
      for _, r in pairs(xt) do
        local s = {}
        for k in pairs(r.exits) do
          local d = SHORT_DIR[k]
          if d then s[d] = true end
        end
        local key = exit_key(s)
        if not counts[key] then counts[key] = 0 ; sets[key] = s end
        counts[key] = counts[key] + 1
      end
    end
  end
  return function(set, given)
    local n, kinds = 0, 0
    for key, c in pairs(counts) do
      if not given or sets[key][given] then n = n + c ; kinds = kinds + 1 end
    end
    return -math.log(((counts[exit_key(set)] or 0) + 1) / (n + kinds + 1), 2)
  end
end

-- Does the observation fit with us standing at p? nil if anything contradicts it. Else
-- what it adds as evidence: `self` (bits for this room's exit set; nil when p is not on the
-- map - only a walk can lead a candidate there), and `links`, the keys of the links the map
-- confirms (evidence() leaves out the ones a room stood in already accounts for).
local function fit(p, o, bits_of, given)
  local here = get_room(p)
  local self_bits = nil
  if here then
    local stored = {}
    for k in pairs(here.exits) do
      local d = SHORT_DIR[k]
      if d then stored[d] = true end
    end
    for d in pairs(o.exits) do
      if not stored[d] then return nil end
    end
    for d in pairs(stored) do
      if not o.exits[d] then return nil end
    end
    self_bits = bits_of(o.exits, given)
  end
  local links = {}
  for _, l in ipairs(o.pic.links) do
    local dd = DELTA[l[3]]
    local ax, ay = p.x + l[1], p.y + l[2]
    local a = get_room({ x = ax, y = ay, z = p.z })
    local b = get_room({ x = ax + dd[1], y = ay + dd[2], z = p.z })
    if (a and has_exit(a, l[3])) or (b and has_exit(b, OPP[l[3]])) then
      links[#links + 1] = ax .. "|" .. ay .. "|" .. p.z .. "|" .. l[3]
    elseif a or b then
      return nil          -- a mapped room at the end of a drawn link, without the exit
    end
  end
  for _, g in ipairs(o.pic.gaps) do
    local dd = DELTA[g[3]]
    local a = get_room({ x = p.x + g[1], y = p.y + g[2], z = p.z })
    local b = get_room({ x = p.x + g[1] + dd[1], y = p.y + g[2] + dd[2], z = p.z })
    if (a and has_exit(a, g[3])) or (b and has_exit(b, OPP[g[3]])) then
      return nil          -- the map links two rooms the picture draws apart
    end
  end
  return { self = self_bits, links = links }
end

-- A candidate place: where, and the evidence for it so far (rooms stood in, links seen -
-- keyed, so walking past the same thing twice does not count it twice). `off` = the trail
-- has led it off the map: not checkable, and while it lives nothing is certain.
local function candidate(p, r, from)
  local c = { x = p.x, y = p.y, z = p.z, rooms = {}, lk = {}, off = r.self == nil }
  if from then
    for k, v in pairs(from.rooms) do c.rooms[k] = v end
    for k in pairs(from.lk) do c.lk[k] = true end
  end
  if r.self then c.rooms[p.x .. "|" .. p.y .. "|" .. p.z] = r.self end
  for _, k in ipairs(r.links) do c.lk[k] = true end
  return c
end

-- Rooms stood in, by their exit sets; and one bit for each confirmed link that is NOT an
-- exit of a room stood in - those are already in that room's exit set, and counting them
-- twice is how evidence piles up faster than the facts behind it.
local function evidence(c)
  local bits = 0
  for _, b in pairs(c.rooms) do bits = bits + b end
  for k in pairs(c.lk) do
    local x, y, z, d = k:match("^(%-?%d+)|(%-?%d+)|(%-?%d+)|(%a+)$")
    local dd = DELTA[d]
    x, y = tonumber(x), tonumber(y)
    if not c.rooms[x .. "|" .. y .. "|" .. z] and not c.rooms[(x + dd[1]) .. "|" .. (y + dd[2]) .. "|" .. z] then
      bits = bits + 1
    end
  end
  return bits
end

-- The layer to search: the one the server named, through the anchor. Unknown (no anchor
-- yet) searches every layer.
local function target_z()
  if last_layer and layer_base then return layer_base - last_layer end
  return nil
end

local function layer_rooms(z)
  local n = 0
  for lz, zt in pairs(rooms) do
    if z == nil or lz == z then
      for _, xt in pairs(zt) do
        for _ in pairs(xt) do n = n + 1 end
      end
    end
  end
  return n
end

local function all_fits(o, z, bits_of)
  bits_of = bits_of or exit_bits(z)
  local out = {}
  for lz, zt in pairs(rooms) do
    if z == nil or lz == z then
      for x, xt in pairs(zt) do
        for y in pairs(xt) do
          local p = { x = x, y = y, z = lz }
          local r = fit(p, o, bits_of)
          if r then out[#out + 1] = candidate(p, r) end
        end
      end
    end
  end
  return out
end

-- The evidence a place needs on a layer of this many mapped rooms.
local function needed(z) return LOC_BITS + math.log(math.max(2, layer_rooms(z)), 2) end

-- The one place: nothing else still possible, on the map, and with the evidence behind it.
local function sure(cands)
  local c = #cands == 1 and cands[1]
  if c and not c.off and evidence(c) >= needed(c.z) then return c end
  return nil
end

local function fmt_pos(p) return string.format("[%d %d %d]", p.x, p.y, p.z) end

-- Stand at c. The map is untouched: only where we are on it changes.
local function relocate(c, how)
  if plan and plan.entry then table.insert(frontier, 1, plan.entry) end   -- not lost with the plan
  pos = { x = c.x, y = c.y, z = c.z }
  taken = {}
  if last_layer and not layer_base then layer_base = pos.z + last_layer end
  local was = lost
  lost = nil
  plan = nil
  blind_steps = 0
  teleported = false        -- a teleport seen while lost belongs to the search, now over
  fighting = false          -- in_combat() is the truth from here; a stale flag only stalls
  local walked = (was and was.moved > 0) and string.format(", after walking %d room(s)", was.moved) or ""
  note(string.format("%s: this room is at %s on the saved map (%.1f bits of evidence%s)",
    how, fmt_pos(pos), evidence(c), walked))
  trail("  found on the map: now " .. fmt_pos(pos))
  if was and was.resume then
    paused = false
    note(auto and "carrying on exploring" or "unpaused - 'cs step' or 'cs auto on' to go on")
    -- The room's own Room.Map or header arms the step, and the prompt after it takes it;
    -- but a prompt that came BEFORE Room.Map is already gone, so ask once more ourselves.
    -- (cs_step does nothing while a step it started is still in flight.)
    if auto then scrye.after(1, function() cs_step() end) end
    if was.told then pnotify("Chaos sea: found itself on the map again - carrying on") end
  end
  cs_draw()
end

-- Position unknown: pause, and look for the room on the map as its picture and exits come in.
-- `resume`: the bot was walking, so it goes on by itself once found - and, on Auto, walks
-- to find itself (see lost_walk).
begin_lost = function(what)
  lost = { resume = true, at = now, steps = 0, moved = 0 }
  plan = nil
  paused = true
  pending_mob = nil          -- a mob in the room we were thrown out of
  note(what .. " - position unknown; looking for this room on the saved map"
    .. " ('cs reset' here starts the map over instead)")
end

-- How far the bot walks looking for itself before it gives up and waits for you.
local LOST_WALK = 30

-- A move while lost: the places that fitted this room are where to look from next - but only
-- if this room was ever judged; a room passed through unjudged (its picture never came)
-- would hand on fits from the room before it, a step behind.
local function lost_move(d)
  lost.base = obs.judged and lost.cands or nil
  lost.dir = d
  lost.at_move = now
end

-- A move that did not happen. The room is the one we were in, so what we saw of it stands
-- again (and its fits are still lost.cands); while lost, the way that was refused is not
-- tried again from here.
local function lost_refused()
  stay_in_room()
  if lost and lost.dir then
    lost.blocked = lost.blocked or {}
    lost.blocked[lost.dir] = true
    lost.base, lost.dir, lost.at_move = nil, nil, nil
    obs.reported = nil                       -- judge this room again: another way out
  end
end

-- One step while lost, through a real exit of this room, never up or down (one-way doors)
-- and not straight back if anything else is open. Nothing is written to the map: the bot is
-- paused, and paused arrivals are only LOOKED at. Returns false if there is no way to go.
local function lost_walk()
  local choices = {}
  local blocked = lost.blocked or {}
  local function add(back_ok)
    for d in pairs(obs.exits) do
      if DELTA[d] and d ~= "u" and d ~= "d" and not blocked[d]
         and (back_ok or d ~= OPP[lost.last or ""]) then
        choices[#choices + 1] = d
      end
    end
  end
  add(false)
  if #choices == 0 then add(true) end
  if #choices == 0 then return false end
  table.sort(choices)                 -- pairs() order is not stable; the pick should be
  local d = choices[math.random(#choices)]
  lost.steps = lost.steps + 1
  lost.last = d
  lost.echo = d                       -- the client shows us our own send: not a typed move
  lost_move(d)
  leave_room()
  scrye.send(d)
  return true
end

local function fits_text(cands)
  if #cands == 0 then return "this room is not on the saved map" end
  if #cands == 1 then
    local c = cands[1]
    if c.off then return "it may have walked off the saved map" end
    return string.format("one place on the saved map fits %s, not yet surely (%.1f of %.1f bits)",
      fmt_pos(c), evidence(c), needed(c.z))
  end
  return string.format("this room fits %d places on the saved map", #cands)
end

-- The room has printed and still does not fit one place: walk on (Auto), or say so and wait.
local function lost_final(cands)
  if obs.reported then return end
  if lost.resume and auto then
    if in_combat() then return end          -- not while something is hitting us: next prompt
    if now < hold_until then return end     -- nor until the line has gone quiet: the ticker asks again
    if lost.steps < LOST_WALK then
      obs.reported = true
      if lost.steps == 0 then note(fits_text(cands) .. " - walking until it is sure") end
      if lost_walk() then return end
    end
    obs.reported = true
    if lost.soft and relearns < 3 and obs.exits then
      -- Nobody threw us anywhere: we miscounted a step, went looking, and did not find the
      -- way back. The honest remedy is the stuck router's own - keep this room, forget the
      -- rest, and map on from here - rather than standing still until somebody looks.
      relearns = relearns + 1
      note(string.format("walked %d room(s) and could not place them on the saved map - forgetting"
        .. " the map and relearning from this room (%d/3)", lost.steps, relearns))
      trail("  not found: relearning from here")
      local here = get_room(pos) or add_room(pos)
      here.exits = {}
      for d in pairs(obs.exits) do here.exits[d] = true end
      soft_relearn()
      lost = nil
      paused = false
      blind_steps = 0
      armed = true
      hold()
      cs_draw()
      return
    end
    note(string.format("walked %d room(s) and could not place them on the saved map - bot paused"
      .. " ('cs reset' here starts the map over, 'cs locate' tries again)", lost.steps))
  else
    obs.reported = true
    note(fits_text(cands) .. " - walk a step and it looks again ('cs reset' here starts the map over)")
  end
  if not lost.told then
    lost.told = true
    pnotify("Chaos sea: teleported - bot paused, position unknown")
  end
end

-- Called as each piece of the room arrives, and with `final` set once the room has printed
-- (the prompt, or the watchdog for a prompt that beat Room.Map).
lost_check = function(final)
  if not lost then return end
  if F.on then return end      -- following has its own way with a room it cannot place (F.shelve)
  if not obs_ready(obs) then return end
  local bits_of = exit_bits(target_z())
  local cands
  if lost.base and lost.dir then
    -- We walked: the places that fitted the last room, moved the way we went, that also
    -- fit this one - including a step off the map, which cannot be checked and is kept.
    -- Recomputed from the same base each time the room fills in.
    cands = {}
    for _, c in ipairs(lost.base) do
      local t = moved(c, lost.dir)
      local r = t and fit(t, obs, bits_of, OPP[lost.dir])
      if r then cands[#cands + 1] = candidate(t, r, c) end
    end
    if #cands == 0 then cands = nil end      -- the trail went cold: start again from here
    lost.blocked = nil                       -- a new room: its walls are its own
  end
  cands = cands or all_fits(obs, target_z(), bits_of)
  lost.cands = cands
  obs.judged = true
  local c = sure(cands)
  if c then relocate(c, "found it") return end
  if final then lost_final(cands) end
end

-- A stuck route: before re-orienting or relearning, ask whether the room we are in fits the
-- map somewhere else - surely, from this one look. Returns the place, or nil.
local function stuck_locate()
  if not obs_ready(obs) then return nil end
  local c = sure(all_fits(obs, target_z() or pos.z))
  if c and not (c.x == pos.x and c.y == pos.y and c.z == pos.z) then return c end
  return nil
end

-- ---------- following (2.7.0) ----------
-- Led by someone else, an arrival answers no step of ours, so its direction has to be read
-- off the arrival itself. In order of trust:
--   * a direction you typed a moment ago (you walked it yourself);
--   * the layer changed: down or up;
--   * the MUD said which way you followed (see the trigger - wording unconfirmed);
--   * only one exit of the room we left has its way back in the room we are in;
--   * the two map pictures: shift the old one a room each possible way, and one way alone
--     leaves the two drawings and the two exit lists agreeing;
--   * somebody was seen leaving that way a moment before;
--   * the only ways left are on and straight back - a corridor that looks the same from
--     every room - and on it is: assumed, and the trail says so.
-- When none of that settles it, nothing is guessed - see F.shelve. A room that is not the
-- one the map has where the step led is the same case.
-- All of it happens at the room's HEADER - the one line every arrival prints, and the last
-- of its burst, so the exits and the picture are both in hand.
local function set_copy(s)
  local t = {}
  for k in pairs(s or {}) do t[k] = true end
  return t
end

-- Does a picture contradict a room with exit set `ex` standing at offset (ox, oy) in it?
function F.pic_vs_room(pic, ox, oy, ex)
  for _, l in ipairs(pic.links) do
    local dd = DELTA[l[3]]
    if l[1] == ox and l[2] == oy and not ex[l[3]] then return true end
    if l[1] + dd[1] == ox and l[2] + dd[2] == oy and not ex[OPP[l[3]]] then return true end
  end
  for _, g in ipairs(pic.gaps) do
    local dd = DELTA[g[3]]
    if g[1] == ox and g[2] == oy and ex[g[3]] then return true end
    if g[1] + dd[1] == ox and g[2] + dd[2] == oy and ex[OPP[g[3]]] then return true end
  end
  return false
end

-- Could the room `new` be one step `d` from the room `was`? Each picture against the other
-- room's exits, and the two pictures against each other where both draw the same pair of
-- rooms: a link in one and a gap in the other is not the same maze.
function F.shift_fits(was, new, d)
  local dd = DELTA[d]
  if was.pic and F.pic_vs_room(was.pic, dd[1], dd[2], new.exits) then return false end
  if new.pic and F.pic_vs_room(new.pic, -dd[1], -dd[2], was.exits) then return false end
  if was.pic and new.pic then
    local a = {}
    for _, l in ipairs(was.pic.links) do a[l[1] .. "|" .. l[2] .. "|" .. l[3]] = "link" end
    for _, g in ipairs(was.pic.gaps) do a[g[1] .. "|" .. g[2] .. "|" .. g[3]] = "gap" end
    local function clash(list, kind)
      for _, l in ipairs(list) do
        local o = a[(l[1] + dd[1]) .. "|" .. (l[2] + dd[2]) .. "|" .. l[3]]
        if o and o ~= kind then return true end
      end
      return false
    end
    if clash(new.pic.links, "link") or clash(new.pic.gaps, "gap") then return false end
  end
  return true
end

-- Which way did that arrival go? The direction and how it is known, or nil.
function F.which(was, new, info, typed, hint, leave)
  if typed and (not was or was.exits[typed]) then return typed, "you walked it" end
  if info and info.layer and info.was and info.layer ~= info.was then
    return (info.layer > info.was) and "d" or "u", "the layer changed"
  end
  if hint and (not was or was.exits[hint.dir]) then return hint.dir, "the MUD said so" end
  if not was then
    if leave and new.exits[OPP[leave.dir]] then return leave.dir, "seen leaving that way" end
    return nil
  end
  local C = {}
  for d in pairs(was.exits) do
    if d ~= "u" and d ~= "d" and DELTA[d] and new.exits[OPP[d]] then C[#C + 1] = d end
  end
  table.sort(C)
  if #C == 0 then return nil end
  if #C == 1 then return C[1], "the only way back fits" end
  local fits = {}
  for _, d in ipairs(C) do
    if F.shift_fits(was, new, d) then fits[#fits + 1] = d end
  end
  if #fits == 1 then return fits[1], "by the map picture" end
  if #fits == 0 then fits = C end           -- the pictures agree with nothing: not to be trusted
  for _, d in ipairs(fits) do
    if leave and leave.dir == d then return d, "seen leaving that way" end
  end
  -- The only ways still open are on and straight back: a corridor that looks the same from
  -- every room of it (often nothing at all differed, and the header is all that came). On,
  -- then - whoever leads is going somewhere. (Anywhere wider, two rooms that look alike say
  -- nothing about the way between them.)
  if F.last then
    local on, other = false, false
    for _, d in ipairs(fits) do
      if d == F.last then on = true elseif d ~= OPP[F.last] then other = true end
    end
    if on and not other then return F.last, "straight on, assumed" end
  end
  return nil
end

-- NO TELLING WHICH WAY. Nothing is guessed and nothing stops: the map so far is put on a
-- SHELF, whole, and a new piece is begun in the room we stand in - so the rooms we are led
-- through next are still mapped. Each room after that is also held against the shelved map,
-- the way a teleported bot looks for itself (same fits, same evidence, the steps between
-- known), and when one place on it is sure the new piece is laid onto the old map there
-- and the two are one again. Until then Auto would take over on the piece we stand in.
-- (One shelf: lose the way twice and the larger of the two maps is the one kept.)
function F.shelve(why)
  local n = room_count()
  if n > 1 then
    if F.shelf and F.shelf.n >= n then
      note(string.format("following: %s - starting another new piece (the %d rooms mapped before are"
        .. " still kept to join; the %d since are dropped)", why, F.shelf.n, n))
    else
      if F.shelf then
        note(string.format("following: %s - starting another new piece (these %d rooms are kept to"
          .. " join instead of the %d before)", why, n, F.shelf.n))
      else
        note(string.format("following: %s - the %d rooms so far are kept, and mapping goes on from"
          .. " here as a new piece; it is joined on when the bot knows a room again", why, n))
      end
      F.shelf = { rooms = rooms, frontier = frontier, layer_base = layer_base, n = n }
    end
  end
  rooms = {} ; frontier = {} ; taken = {}
  map_serial = map_serial + 1
  pos = { x = 0, y = 0, z = 0 }
  layer_base = nil
  lost = nil ; paused = false ; plan = nil
  F.cands = nil
  F.last = nil
  add_room(pos)
end

-- Lay the piece we are mapping onto the shelved map, our room at `c` on it. False (and
-- nothing changed) if a room of the piece is not the room the old map has there.
function F.join(c)
  local sh, piece = F.shelf, rooms
  local ox, oy, oz = c.x - pos.x, c.y - pos.y, c.z - pos.z
  local function old_room(x, y, z)
    local zt = sh.rooms[z] ; local xt = zt and zt[x]
    return xt and xt[y]
  end
  for z, zt in pairs(piece) do
    for x, xt in pairs(zt) do
      for y, r in pairs(xt) do
        local o = old_room(x + ox, y + oy, z + oz)
        if o and o.told and r.told then
          local a, b = {}, {}
          for k in pairs(o.exits) do a[#a + 1] = k end
          for k in pairs(r.exits) do b[#b + 1] = k end
          if exits_word(a) ~= exits_word(b) then return false end
        end
      end
    end
  end
  local n_piece = room_count()
  rooms, frontier, layer_base = sh.rooms, sh.frontier, sh.layer_base
  F.shelf = nil
  for z, zt in pairs(piece) do
    for x, xt in pairs(zt) do
      for y, r in pairs(xt) do
        local q = { x = x + ox, y = y + oy, z = z + oz }
        local o = get_room(q) or add_room(q)
        for dir, st in pairs(r.exits) do
          local state = (st == "new" or st == "old") and st or nil
          if dir == "u" or dir == "up" or not DELTA[dir] then
            o.exits[dir] = state or o.exits[dir] or true
          else
            add_exit(q, dir, state)
          end
        end
        o.told = o.told or r.told
      end
    end
  end
  pos = { x = c.x, y = c.y, z = c.z }
  taken = {}
  map_serial = map_serial + 1
  note(string.format("following: this room is at %s on the map from before (%.1f bits of evidence) -"
    .. " the %d rooms mapped since are joined to it: %d rooms", fmt_pos(pos), evidence(c), n_piece, room_count()))
  trail("  following: joined the piece to the map, now " .. fmt_pos(pos))
  return true
end

-- Hold the room we stand in against the shelved map. `d`: the way we came, when known.
function F.rejoin(set, pic, d)
  local sh = F.shelf
  if not sh then return end
  local o = { exits = set, pic = pic }
  if not (pic and obs_ready(o)) then F.cands = nil return end
  -- the locator reads the map in hand: put the shelved one there while it looks
  local live_rooms, live_base = rooms, layer_base
  rooms, layer_base = sh.rooms, sh.layer_base
  local z = target_z()
  local bits_of = exit_bits(z)
  local cands
  if d and F.cands then
    cands = {}
    for _, c in ipairs(F.cands) do
      local t = moved(c, d)
      local r = t and fit(t, o, bits_of, OPP[d])
      if r then cands[#cands + 1] = candidate(t, r, c) end
    end
    if #cands == 0 then cands = nil end
  end
  cands = cands or all_fits(o, z, bits_of)
  local c = sure(cands)
  rooms, layer_base = live_rooms, live_base
  F.cands = cands
  if c and F.join(c) then F.cands = nil end
end

-- The header of a room while following. `keys` its exits as printed, `set` the same as a set.
function F.header(keys, set)
  local info, pic1, looked, hint, leave = F.info, F.pic1, F.looked, F.hint, F.leave
  F.info, F.pic1, F.looked, F.hint, F.leave = nil, nil, nil, nil, nil
  if info and now - info.at > 5 then info = nil end
  if pic1 and now - pic1.at > 5 then pic1 = nil end
  if looked and now - looked > 5 then looked = nil end
  if hint and now - hint.at > 3 then hint = nil end
  if leave and (leave.amb or now - leave.at > 3) then leave = nil end
  local typed = typed_recently()
  typed = typed and SHORT_DIR[typed]

  if paused and not lost then
    -- You paused it: rooms are not followed. If one went by, where we stand is not known
    -- to be where we stood (see cs_pause_toggle).
    obs.exits = set ; obs.exits_at = now
    if info or pic1 or typed then F.here = nil end
    return
  end

  local was = F.here
  local new = { exits = set_copy(set), pic = last_pic }
  -- An arrival, or the same room shown again? Room.Info and a new picture only ever come
  -- with a move; a header with neither is a move through a stretch where nothing differs,
  -- unless you asked for it yourself ('look') or it is the first room we are shown.
  local arrival = info ~= nil or pic1 ~= nil or typed ~= nil or hint ~= nil
                  or (was ~= nil and not looked)
  F.here = new
  if not arrival then
    obs.exits = set ; obs.exits_at = now
    if not lost and #keys > 0 and not contradicts(keys) then set_exits(keys) end
    armed = true
    cs_draw()
    return
  end
  last_typed = nil

  local d, how = F.which(was, new, info, typed, hint, leave)
  if lost then lost = nil ; paused = false ; d = nil end      -- thrown somewhere: the way is not known
  local dests = (info and exits_word(info.keys) == exits_word(keys)) and info.dests or nil
  local moved_to = d and moved(pos, d)
  local why = nil
  if not moved_to then
    d = nil
    why = "could not tell which way that step went"
    trail(string.format("  following: an arrival (%s), and no telling which way", exits_word(keys)))
  else
    mark_walked(pos, d)
    pos = moved_to
    if info then anchor_layer(info.layer) end
    F.last = d
    trail(string.format("  followed %s (%s)  now %s (%s)", d, how, fmt_pos(pos), exits_word(keys)))
    local have = contradicts(keys)
    if have then
      why = string.format("this is not the room the map has at %s (map: %s - here: %s)",
        fmt_pos(pos), have ~= "" and have or "no exits", exits_word(keys))
      trail(string.format("  MISMATCH at %s: map %s, room %s", fmt_pos(pos), have, exits_word(keys)))
      d = nil
    end
  end
  if why then
    F.shelve(why)
    if info then anchor_layer(info.layer) end
  else
    add_room(pos)
  end
  F.steps = F.steps + 1
  obs = { exits = set, pic = new.pic, exits_at = now }
  set_exits(keys, dests)
  F.rejoin(set, new.pic, d)
  armed = true                           -- the burst is over: Auto may take it from here
  cs_draw()
end

-- A line of the MUD's that names the way somebody went. `sure`: it was about YOU.
function F.saw_move(word, sure)
  local d = SHORT_DIR[tostring(word or ""):lower()]
  if not d then return end
  if sure then F.hint = { dir = d, at = now }
  elseif F.leave and now - F.leave.at <= 2 and F.leave.dir ~= d then F.leave.amb = true   -- two ways at once: no hint
  else F.leave = { dir = d, at = now } end
end

-- Follow off, whoever asked. A shelved map goes with it: the bot only knows where it stands
-- on the piece it is mapping, and that is the map there is to take over with.
function F.off()
  F.on = false
  if F.shelf then
    note(string.format("(the %d rooms mapped before the bot lost the way were never joined on - forgotten;"
      .. " the map is the %d rooms it stands in)", F.shelf.n, room_count()))
  end
  F.shelf, F.cands, F.info, F.pic1 = nil, nil, nil, nil
end

function F.set(on)
  if on == F.on then note("follow is already " .. (on and "on" or "off")) return end
  if not on then
    F.off()
    note(string.format("follow off (%d rooms followed)", F.steps))
    cs_draw()
    return
  end
  if sea_entering then note("swapping seas - turn Follow on once you are in") return end
  if not enabled then
    enabled = true
    goal_found = false
    if not get_room(pos) then add_room(pos) end
    scrye.emit("map.hold", scrye.json.encode({ on = true }))
  end
  if plan and plan.entry then table.insert(frontier, 1, plan.entry) end
  plan = nil
  auto = false
  fighting = false
  resting = false
  pending_mob = nil
  F.here = (obs.exits and not lost) and { exits = set_copy(obs.exits), pic = obs.pic or last_pic } or nil
  lost = nil                   -- following places itself its own way
  paused = false
  F.on = true
  F.steps = 0
  F.info, F.pic1, F.looked, F.hint, F.leave, F.last, F.cands, F.shelf = nil, nil, nil, nil, nil, nil, nil, nil
  note("FOLLOWING - the rooms you are led through are mapped; nothing is sent and nothing attacked.")
  note("  'cs auto on' (or Auto) takes over from where you stand. If this is not the sea the"
    .. " saved map is of, 'cs reset' first.")
  if not F.here and room_count() > 1 then
    note("  (the bot has not seen the room you stand in: 'look' once and the first step is placed from "
      .. fmt_pos(pos) .. " - without it the map so far is set aside until a room is recognised)")
  end
  cs_draw()
end

-- ---------- arrival with no Room.Info (Room.Map) ----------
-- The step landed, the server redrew the map, and said nothing about the room because there
-- was nothing new to say. Confirm from the map instead of sitting out the step timeout.
--
-- Nothing here clears the per-room flags. Room.Contents arrives BEFORE Room.Map in the
-- burst, so by now it may already have told us what is in the room we just walked into --
-- clearing here would throw that away. The clearing happens when the step is SENT.
local function on_room_map(json)
  if not enabled then return end
  local ok, m = pcall(scrye.json.decode, json)
  if not ok or type(m) ~= "table" then return end
  local before = last_pic
  obs.pic = read_patch(m)
  last_pic = obs.pic
  -- Following: a picture of a different maze is the room we have been led into (the same
  -- maze is something moving in sight). Its header decides what to do with it.
  if F.on and obs.pic and not (plan and plan.awaiting)
     and not (before and pic_word(before) == pic_word(obs.pic)) then
    F.pic1 = { at = now }
  end
  if lost then lost_check(false) end
  if paused then return end
  if not (plan and plan.awaiting) then
    -- Not an arrival -- Room.Map also fires when something moves in sight. Arm anyway: it
    -- is the end of whatever burst it belongs to, and arming is only permission to think
    -- about a step, not a step.
    armed = true
    return
  end

  if teleported then
    teleported = false
    begin_lost("teleported - the sea moved us")   -- the exits come with the header
    cs_draw()
    return
  end

  -- The same maze around us as in the last picture - only what stands in it has changed -
  -- is a monster moving in sight of the room we are leaving, not the room we are walking
  -- into: no arrival. Taking it for one confirmed the step before it had landed, and a step
  -- then refused left us a room ahead of ourselves. A real arrival with an unchanged picture
  -- (a uniform corridor) is confirmed by its header, a line later, as every arrival is.
  if before and obs.pic and pic_word(before) == pic_word(obs.pic) then
    trail("  Room.Map, same maze as before: not an arrival")
    return
  end

  mark_walked(pos, plan.dirs[plan.idx])
  local p2 = moved(pos, plan.dirs[plan.idx])
  if p2 then pos = p2 end
  add_room(pos)
  trail(string.format("  = Room.Map  now [%d %d %d]", pos.x, pos.y, pos.z))
  cs_flags.owed = { at = now }       -- this room's header is still to print (its exits not told yet)
  plan.idx = plan.idx + 1
  plan.awaiting = false
  last_typed = nil
  local ex = exits_from_map(m)
  -- MERGE, never replace: see set_exits. The header is a line behind this and states the
  -- room's exits in full, so the picture is only ever a head start on it.
  -- ...and not at all for a room that has already stated its own exits: the picture can
  -- add nothing to those, and if it seems to, we are not in that room (the header, next,
  -- says so - and must find the map's record of it untouched).
  local known = get_room(pos)
  if ex and not (known and known.told) then set_exits(ex, nil, false) end
  -- The burst is over: the room is as described as it is going to get, and only now may the
  -- next step go out. Everything after this belongs to the room we walk into next.
  armed = true
  cs_draw()
end

-- ---------- the sea's own room header ----------
-- The one arrival signal the server never suppresses.
--
-- GMCP withholds ANY package whose payload has not changed since the last one -- Room.Info,
-- Room.Map and Room.Contents alike. Walk a uniform corridor and all three can be identical
-- to the room before, so NOTHING is sent and there is no arrival to detect. Captured over
-- four steps in one corridor: two produced no Room.Map whatsoever, and 'look' produces no
-- GMCP at all.
--
-- The MUD's own header prints every time regardless, carries the exits, and needs no display
-- setting switched on:
--     Layer five of the Sea of Chaos (s,n)
-- It is also the LAST thing in a room's output before the prompt, which makes it a better
-- burst terminator than Room.Map: nothing can still be in flight behind it.
--
-- 'look' prints it too, which is why only the CONFIRM half is gated on a step being
-- outstanding. Typing 'look' in the moment a step is in flight would confirm it wrongly --
-- the same risk the old '=S=' design carried, and rarer than the stall it replaces.
local function on_sea_header(exitstr)
  if not enabled then return end
  local keys = {}
  for d in tostring(exitstr or ""):gmatch("[^,%s]+") do keys[#keys + 1] = d:lower() end
  table.sort(keys)
  -- the room's full exit list, for the locator - paused or not
  local set = {}
  for _, k in ipairs(keys) do
    local d = SHORT_DIR[k]
    if d then set[d] = true end
  end
  if F.on and not (plan and plan.awaiting) then F.header(keys, set) return end
  -- THE ANSWER TO A LOOK (2.11.1). A 'look' that went out before our step is answered before
  -- it, with the header of the room we are leaving - 3S Loot sends one after a wrap, its
  -- output hidden. Taken for the arrival it put the bot a room ahead, and every step after
  -- was confirmed by the one before (Goran's log, 2 Jan 2027). A header still owed by a room
  -- GMCP has described is that room's, and comes before any look sent from it.
  local owes = cs_flags.owed and now - cs_flags.owed.at <= 5
  local out = plan and plan.awaiting
  if not owes and cs_flags.look_answered(out, out and plan.seq) and out then
    trail(string.format("  header (%s) answers a look sent before the step: not an arrival", exits_word(keys)))
    return
  end
  obs.exits = set
  obs.exits_at = now
  if lost then lost_check(false) end
  if paused then return end

  -- THE HEADER OF THE ROOM WE ARE ALREADY LEAVING (2.6.2). GMCP describes a room before the
  -- MUD prints it, so Room.Info / Room.Map confirm an arrival a line or more AHEAD of that
  -- room's header - and Room.Map arms the next step. A prompt that lands in that gap (the
  -- one still owed from the room before, shown only when the next text arrives; a second
  -- prompt after a companion's line) sends the step, and then this header - the room we
  -- stand in, not the one we are walking to - found a step awaiting and confirmed it. pos
  -- ran a room ahead with the old room's exits, the next arrival was a MISMATCH, and a
  -- few of those were "map went bad: relearning from here" (a player's cs trail, 16 Dec
  -- 2026: "= Room.Info (s,w) now [6 4 0]", "> s", "= header (s,w) now [6 3 0]").
  -- So a GMCP-confirmed arrival OWES a header, and the next one to print within a few
  -- seconds is that room's: with a step already out it confirms nothing. Where Room.Info
  -- told the room's exits the header must also read the same - a different list is the
  -- next room's, and is the arrival after all.
  local owed = cs_flags.owed
  cs_flags.owed = nil
  if owed and now - owed.at <= 5 and plan and plan.awaiting
     and (owed.word == nil or owed.word == exits_word(keys)) then
    trail(string.format("  header (%s) of the room we are leaving: not an arrival", exits_word(keys)))
    if #keys > 0 then set_exits(keys) end
    return                           -- and not armed: a step is in flight
  end

  local confirmed = false
  if plan and plan.awaiting then
    if teleported then
      teleported = false
      begin_lost("teleported - the sea moved us")
      cs_draw()
      return
    end
    mark_walked(pos, plan.dirs[plan.idx])
    local p2 = moved(pos, plan.dirs[plan.idx])
    if p2 then pos = p2 end
    add_room(pos)
    trail(string.format("  = header (%s)  now [%d %d %d]", exits_word(keys), pos.x, pos.y, pos.z))
    plan.idx = plan.idx + 1
    plan.awaiting = false
    last_typed = nil
    confirmed = true
  elseif not fighting then
    -- The header of a room nobody ordered, a moment after you typed a direction, and no
    -- Room.Info came for it (the next room looked the same): that is your step landing.
    local typed = typed_recently()
    local p2 = typed and moved(pos, typed)
    if p2 then
      mark_walked(pos, SHORT_DIR[typed] or typed)
      pos = p2
      add_room(pos)
      last_typed = nil
      trail(string.format("  you walked %s (header)  now [%d %d %d]", typed, pos.x, pos.y, pos.z))
    end
  end
  if not fighting and #keys > 0 and off_the_map(keys, confirmed) then return end
  -- Applied whether or not it confirmed anything, and this is the point of the header.
  --
  -- Room.Map arrives a moment BEFORE this line and confirms the step too, so gating the
  -- exits on "did I confirm" handed the room to whichever of the two got there first -- and
  -- the LOS picture is a cropped drawing, while this list is the room's exits in full. A
  -- room whose picture showed fewer exits than it has kept the shorter set for good: no
  -- edges for BFS, no frontier entry to walk to, and the bot re-orienting until it stopped
  -- with "unexplored exits but no path". The header is the LAST thing the room prints, so
  -- letting it have the final word costs nothing and settles the disagreement the right way.
  if #keys > 0 then set_exits(keys) end
  if confirmed then cs_draw() end
  -- Arms whether or not it confirmed anything: the header is the end of the room's output
  -- either way, and that is all `armed` claims.
  armed = true
end

-- ---------- room contents (Room.Contents) ----------
-- Typed, named and counted, so the mob / player / item triggers -- and the '=M=', '=P='
-- and '=A|W|I=' display markers they depend on -- are not needed to read a room.
--
-- It is NOT sent for every room -- 78 messages against 134 arrivals in one capture -- but
-- when it does come for an empty room it comes as { "full": 1, "items": [] }, an explicit
-- "nothing here" rather than silence. So absence still proves nothing and the flags are
-- cleared on ARRIVAL; an empty payload is simply a room with nothing to loop over.
-- Ordering is settled by capture: Room.Info, then Room.Contents, then Room.Map.
--
-- Names arrive whole ("A warband in service to Goran [Legendary] [Grey-bearded] [6]"), and
-- go to the same handlers the text triggers fed, so `excluded` and the party whitelist keep
-- working -- provided their entries match the name the SERVER gives, which is not always
-- the one the '=M=' line printed.
local function on_room_contents(json)
  if not enabled then return end
  local ok, info = pcall(scrye.json.decode, json)
  if not ok or type(info) ~= "table" then
    note("Room.Contents did not decode as an object - ignoring")
    return
  end
  -- Set even for an EMPTY payload. Room.Contents arrives as { "full": 1, "items": [] } for
  -- a room with nothing in it, which is a positive statement that the room is empty -- and
  -- the marker triggers must stand down for it just as firmly as for a room full of mobs.
  contents_seen = true
  if type(info.items) ~= "table" then return end
  if info.full then MOBS.here = {} end      -- a full listing is the room as it now stands
  for _, it in ipairs(info.items) do
    if type(it) == "table" then
      local name = tostring(it.name or "")
      local kind = tostring(it.type or ""):lower()
      if name ~= "" then
        -- Anything not named a monster or a player is treated as an item, which is what
        -- the '=A|W|I=' markers covered between them: armour, weapon, item. A type we have
        -- never seen is more likely to be another kind of thing lying there than a
        -- creature, and reading it as an item risks nothing worse than a goal match.
        if kind == "monster" then cs_on_mob(name)
        elseif kind == "player" then cs_on_player(name)
        else cs_on_item(name) end
      end
    end
  end
end

-- ---------- prompt: goals + keep the plan moving ----------
local function cs_on_prompt()
  -- A prompt while a step is out: the MUD has answered something since it left. (The prompt
  -- that ends the step's own arrival comes after the header has confirmed it, so not here.)
  if plan and plan.awaiting then plan.answered = true end
  if enabled and lost then lost_check(true) end
  if not enabled or paused or resting then return end
  if F.on then return end        -- following: the room is mapped, and that is all
  -- whole room is printed now: if a goal item was here, act on the
  -- highest-priority one (cask before portal), ignoring print order.
  if not goal_found and room_goal_idx then
    cs_reach_goal(room_goal_word)
    return
  end
  if MEM.read then return end    -- who that player is, is on its way
  if pending_mob and not fighting and not in_combat() then
    if cs_flags.player and MEM.due() then return MEM.ask(function() MEM.on_prompt() end) end
    local mob = pending_mob
    pending_mob = nil
    if cs_flags.player then
      note("player in the room - leaving the mob alone, moving on")
    else
      fighting = true
      do
        local names = {}
        for n in pairs(MOBS.here) do names[#names + 1] = n end
        table.sort(names)
        trail("  kill " .. mob .. "  (listed: " .. (#names > 0 and table.concat(names, "; ") or "?") .. ")")
      end
      scrye.send("kill " .. mob)
      cs_draw()
      return
    end
  end
  if fighting or in_combat() then
    if in_combat() then
      MOBS.fought = true
      fighting = true
      idle_fight_prompts = 0
    elseif fighting and cs_flags.handing == 0 then
      -- flagged as fighting but MIP says no enemy (mob fled / killed by
      -- someone else): after a few prompts, probe the room to recover
      idle_fight_prompts = idle_fight_prompts + 1
      if idle_fight_prompts >= 3 then
        idle_fight_prompts = 0
        scrye.send("kill " .. killname)
      end
    end
    return
  end
  if plan then
    cs_advance()
  elseif auto and armed then
    cs_step()          -- cs_advance consumes `armed` when the step actually goes out
  end
end

-- ---------- frontier selection: DOWN exits always win ----------
local function valid_entry(e)
  local from_room = get_room({ x = e.x, y = e.y, z = e.z })
  local t = moved({ x = e.x, y = e.y, z = e.z }, e.dir)
  if not (t and from_room and from_room.exits[e.dir]) then return nil end
  -- Unexplored by the server's reckoning, or by ours. The server's is the one that survives a
  -- coordinate collision; ours is the fallback for an exit it has told us nothing about.
  if from_room.exits[e.dir] == "new" then return t end
  if not get_room(t) then return t end
  return nil
end

-- One pass over the pile, newest first, validating each entry once. Returns the
-- candidate list in pop priority order: an unexplored down exit in the CURRENT room
-- first, then queued down exits newest-first, then the rest newest-first. Consumes
-- the frontier -- stale entries are pruned, valid ones become candidates, and
-- cs_step's stash/restore puts the losers back.
--
-- The dive candidate is synthesized from the room's own exits, NOT taken from the
-- pile -- which is why this is one pass and not a pop-until-empty loop: popping
-- repeatedly re-synthesized the same dive forever (the instruction budget caught
-- exactly that as "script exceeded its execution budget" mid-exploration).
local function collect_candidates()
  local dive = nil
  local cur = get_room(pos)
  if cur then
    for _, dd in ipairs({ "d", "down" }) do
      if not dive and cur.exits[dd] then
        local t = moved(pos, dd)
        if t and not get_room(t) then
          dive = { entry = { x = pos.x, y = pos.y, z = pos.z, dir = dd }, target = t }
        end
      end
    end
  end
  local downs, rest = {}, {}
  for i = #frontier, 1, -1 do
    local e = frontier[i]
    -- entries duplicating the dive are consumed with it, like the old step 1 did
    local dup = dive and e.x == pos.x and e.y == pos.y and e.z == pos.z
                and (e.dir == "d" or e.dir == "down")
    if not dup then
      local t = valid_entry(e)
      if t then
        local list = (e.dir == "d" or e.dir == "down") and downs or rest
        list[#list + 1] = { entry = e, target = t }
      end
    end
    frontier[i] = nil
  end
  local out = {}
  if dive then out[#out + 1] = dive end
  for _, c in ipairs(downs) do out[#out + 1] = c end
  for _, c in ipairs(rest) do out[#out + 1] = c end
  return out
end

-- ---------- pause / stepping ----------
local function cs_pause_toggle()
  if sea_entering then note("swapping seas - the new one comes up unpaused") return end
  paused = not paused
  if paused then
    note("PAUSED - 'cs pause' (or the Pause button) to continue")
  else
    if lost then lost = nil ; F.here = nil ; note("(no longer looking for this room on the map - carrying on from " .. fmt_pos(pos) .. ")") end
    -- Paused arrivals arm nothing, and a teleported step had used the arming up: going on is
    -- your say-so that the room has finished printing. A teleport seen while paused is
    -- forgotten with everything else a pause ignores.
    if not (plan and plan.awaiting) then armed = true end
    teleported = false
    note("resuming")
    if enabled and not fighting and not in_combat() then
      if plan then cs_advance()
      elseif auto then scrye.after(1, function() cs_step() end) end
    end
  end
  cs_draw()
end

-- `asked` marks a step YOU asked for -- the 'cs step' command or the Step button -- as
-- opposed to one the bot took on its own.
--
-- The burst gate in cs_advance refuses to send until Room.Map or the room header has ended
-- the arrival burst, which is what stops a step being sent inside somebody else's output and
-- confirmed by it. Nothing has ended a burst when you have only just enabled the bot on a map
-- restored from the store, so a deliberate 'cs step' would sit there doing nothing at all,
-- silently. One step you asked for is not the race the gate exists to stop: the automatic
-- paths -- the walk continuation, the watchdog, the post-kill resume -- stay gated, and they
-- are the ones that fire in the middle of arriving output.
cs_step = function(asked)
  if not enabled then note("not enabled - 'cs enable' first") return end
  if paused then note("paused - unpause first") return end
  if resting then note("resting (Seid low) - back in " .. math.max(0, rest_until - now) .. "s") return end
  if asked and F.on then F.off() ; note("follow off - stepping on our own") end
  if asked then armed = true ; hold_until = 0 end   -- your say-so outranks the bot's own waiting
  if rest_below > 0 then
    local seid = get_seid()
    if seid and seid < rest_below then
      cs_start_rest(seid)
      return
    end
  end
  if fighting or in_combat() then
    fighting = true
    note("in combat - will continue when the room is clear")
    return
  end
  if plan then cs_advance() return end
  -- Candidates in pop-priority order (collect_candidates prunes stale entries).
  -- With the wasm pathfinder loaded, ONE delegated sweep answers the whole list — the
  -- reply's index is the first reachable candidate, exactly what the old
  -- one-bfs-per-candidate loop computed. Without it, the same loop runs locally.
  local candidates = collect_candidates()
  local chosen, path = nil, nil
  if #candidates > 0 then
    local tgts = {}
    for i, c in ipairs(candidates) do
      tgts[i] = { x = c.entry.x, y = c.entry.y, z = c.entry.z }
    end
    local r = ask_pathfinder({ targets = tgts }, false)
    if r then
      if r.found and r.index then chosen, path = r.index, r.dirs or {} end
    else
      -- Local fallback: BFS per candidate until one is reachable, as before the wasm
      -- pathfinder existed -- but bounded, so a pile of unreachable exits degrades to
      -- the blind-step recovery below instead of tripping the instruction budget.
      for i = 1, math.min(#candidates, 40) do
        local c = candidates[i]
        local p = bfs(pos, { x = c.entry.x, y = c.entry.y, z = c.entry.z })
        if p then chosen, path = i, p break end
      end
    end
  end
  local entry, target
  local stash = {}
  if chosen and candidates[chosen] then
    entry = candidates[chosen].entry
    target = candidates[chosen].target
    for i = 1, chosen - 1 do stash[#stash + 1] = candidates[i].entry end
    -- candidates past the winner were never really "popped": restore them so the
    -- next pop sees them in the same order
    for i = #candidates, chosen + 1, -1 do frontier[#frontier + 1] = candidates[i].entry end
  else
    for i = 1, #candidates do stash[#stash + 1] = candidates[i].entry end
  end
  -- unreachable exits go back at the BOTTOM of the pile, never lost
  for i = #stash, 1, -1 do table.insert(frontier, 1, stash[i]) end
  if not entry and auto then
    -- Before anything else: maybe the map is fine and WE are wrong about where we are on
    -- it. If this room fits exactly one other place, stand there and plan again. Asked on
    -- every stuck step, so each room a blind step shows us is another chance. (Planning
    -- again cannot land back here: from the corrected position the only fit is where we are.)
    local c = stuck_locate()
    if c then
      note(string.format("lost: this room fits the saved map at %s, not %s - position corrected",
        fmt_pos(c), fmt_pos(pos)))
      pos = { x = c.x, y = c.y, z = c.z }
      cs_step()
      return
    end
  end
  if not entry then
    -- The sea itself is static once made (Joakim, 26 Oct 2026), but our dead-reckoned
    -- position is not: a missed or doubled step and the map stops matching where we stand,
    -- and BFS finds no route to any unexplored exit. (The locator above has already asked
    -- whether this room fits the map somewhere else.) Rather than dropping auto, step blindly through a REAL exit of this room
    -- (exits are re-parsed accurately every room) to re-orient, then keep exploring. The fresh
    -- room's exits become a reachable frontier, so normal pathing resumes on the next tick.
    -- Not conditional on there being unreachable exits left. An EMPTY frontier in the sea
    -- does not mean the sea is explored -- it means our dead-reckoned map says so, and in a
    -- maze that rearranges itself that is a statement about the map, not about the sea.
    -- Two different rooms collide onto one x,y often enough that every neighbour ends up
    -- "known" while most of the sea has never been walked; the giveaway is the router
    -- planning a direction the room in front of you does not have, and being told so.
    -- Blind-stepping is the same remedy either way: walk a real exit, let the fresh room's
    -- exits become a reachable frontier, and normal pathing resumes.
    if auto and blind_steps < 20 then
      local cur = get_room(pos)
      local choices = {}
      if cur then
        -- Never DOWN. A blind step is a recovery walk, and a descent is a one-way door: BFS
        -- does not path up, so dropping a layer mid-recovery strands every queued exit above
        -- us for the rest of the sea. A descent worth taking is found as a dive candidate by
        -- the normal selection, never stumbled into here.
        local function usable(d, allow_back)
          return DELTA[d] and d ~= "u" and d ~= "up" and d ~= "d" and d ~= "down"
                 and (allow_back or d ~= OPP[last_dir])
        end
        for d in pairs(cur.exits) do
          if usable(d, false) then choices[#choices + 1] = d end
        end
        if #choices == 0 then   -- only the way we came: take it rather than stall
          for d in pairs(cur.exits) do
            if usable(d, true) then choices[#choices + 1] = d end
          end
        end
      end
      if #choices > 0 then
        blind_steps = blind_steps + 1
        local d = choices[math.random(#choices)]
        note(string.format("maze shifted - blind step %s (re-orient %d) from [%d %d %d]",
          d, blind_steps, pos.x, pos.y, pos.z))
        plan = { dirs = { d }, idx = 1, awaiting = false, kind = "explore" }
        cs_advance(); cs_draw()
        return
      end
    end
    -- Nothing left to try: no route to any queued exit, and blind wandering has used its
    -- budget (or there is nothing to wander through). That is not a fact about the sea --
    -- the sea is static -- it is a fact about OUR MAP: somewhere it went wrong, and every
    -- path the router plans crosses the wrong part. The map is the one thing we can replace.
    --
    -- So: forget it. Keep the exits of the room we are standing in -- they were read off
    -- this room's own header moments ago -- wipe everything else, and relearn from here.
    -- The sea has not changed and the server still marks every exit 0-or-not, so nothing is
    -- lost but the bad data, and every frontier entry from now on emanates from a room we
    -- have actually walked, which BFS can always reach. Three strikes a sea, so a map that
    -- goes bad for a REASON (something is desyncing us) stops instead of thrashing.
    if auto and relearns < 3 then
      relearns = relearns + 1
      local byz = {}
      for _, e in ipairs(frontier) do byz[e.z] = (byz[e.z] or 0) + 1 end
      local parts = {}
      for z, n in pairs(byz) do parts[#parts + 1] = string.format("z%+d:%d", z, n) end
      table.sort(parts)
      note(string.format(
        "map went bad at [%d %d %d]: %d queued exits, none reachable (%s). Forgetting the map"
        .. " and relearning from this room (%d/3).",
        pos.x, pos.y, pos.z, #frontier, table.concat(parts, " "), relearns))
      trail("  map went bad: relearning from here")
      soft_relearn()
      blind_steps = 0
      cs_draw()
      local fresh = get_room(pos)
      if fresh and next(fresh.exits) ~= nil then
        cs_step()   -- the kept exits are the new frontier, one step away by construction
      else
        -- Nothing to keep: refusals have eaten this room's own record too, which is what a
        -- position desync does - every refusal deleted a REAL exit from the WRONG room.
        -- The one describer left is the room itself: 'look' prints the sea's own header,
        -- the header's exit list always applies, and it re-arms. The prompt after it
        -- drives the next step. This is the only place the bot ever asks the MUD to
        -- re-describe a room, and it is one command deep in the last resort.
        note("this room's own exits are gone from the map too - asking it to describe itself")
        scrye.send("look")
      end
      return
    end
    if relearns >= 3 then
      note(string.format("still stuck after %d relearns - stopping. Something is desyncing the"
        .. " bot; a capture of the last few rooms would tell us what.", relearns))
      pnotify("Chaos sea: stuck after relearning - bot stopped")
    elseif #stash > 0 then
      note(string.format("%d unexplored exits but no path and no exit to blind-step from [%d %d %d] - stopping",
        #stash, pos.x, pos.y, pos.z))
      pnotify("Chaos sea: stuck - unexplored exits but no path (bot stopped)")
    else
      note("no exits to walk at all - stopping")
      pnotify("Chaos sea: nowhere to go - bot stopped")
    end
    auto = false
    blind_steps = 0
    cs_draw()
    return
  end
  do
    local k = entry.z .. "|" .. entry.x .. "|" .. entry.y .. "|" .. entry.dir
    if auto and (taken[k] or 0) >= 2 then
      -- see `taken`: not where the map says. Look for ourselves instead of pacing.
      table.insert(frontier, 1, entry)
      taken = {}
      note(string.format("took '%s' out of [%d %d %d] twice and it still reads as never walked - the steps are"
        .. " not landing where the map says", entry.dir, entry.x, entry.y, entry.z))
      trail(string.format("  PACING: %s from [%d %d %d] taken twice, still unwalked", entry.dir, entry.x, entry.y, entry.z))
      begin_lost("a step went astray somewhere")
      lost.soft = true
      hold()
      cs_draw()
      return
    end
  end
  blind_steps = 0   -- found a reachable exit: real progress, reset the re-orient counter
  if #stash > 0 then
    note(string.format("(%d unreachable exits kept for later)", #stash))
  end
  path[#path + 1] = entry.dir
  plan = { dirs = path, idx = 1, awaiting = false, kind = "explore", entry = entry }
  note(string.format("[%d %d %d] -> [%d %d %d]: %d steps",
    pos.x, pos.y, pos.z, target.x, target.y, target.z, #path))
  cs_advance()
  cs_draw()
end

local function cs_leave()
  if plan and plan.entry then table.insert(frontier, 1, plan.entry) end
  plan = nil
  auto = false
  if F.on then F.off() end
  local path
  local r = ask_pathfinder({ to = { x = 0, y = 0, z = 0 } }, true)
  if r then path = r.found and (r.dirs or {}) or nil
  else path = bfs(pos, { x = 0, y = 0, z = 0 }, true) end   -- going home may need to climb up
  if not path then note("no path back to start!") return end
  if #path == 0 then note("already at start") return end
  note("returning to 0 0 0 (" .. #path .. " steps)")
  plan = { dirs = path, idx = 1, awaiting = false, kind = "leave" }
  cs_advance()
end

-- cs_step's last resort. Unlike reset() this keeps what the current room's own header just
-- told us, so the relearn starts with a frontier it can reach, and it does NOT touch the
-- relearn counter -- reset() clears it, because a hand reset or a new sea is a fresh start.
soft_relearn = function()
  taken = {}
  local cur = get_room(pos)
  local keep = {}
  if cur then for d, st in pairs(cur.exits) do keep[d] = st end end
  rooms = {}; frontier = {}
  map_serial = map_serial + 1
  pos = { x = 0, y = 0, z = 0 }   -- coordinates are labels; the character has not moved
  layer_base = nil                -- re-anchor on the next Room.Info
  plan = nil
  add_room(pos)
  for d, st in pairs(keep) do
    if d == "u" or d == "up" then
      get_room(pos).exits[d] = st
    else
      -- "new"/"old" ride along for honesty's sake, though no behavioural difference is
      -- constructible: a room with a "new" exit never stalls (a new exit is always
      -- immediately walkable), so a relearn can only ever inherit walked or unknown ones,
      -- and those two act identically everywhere. The suite deliberately does not claim to
      -- isolate this line -- mutating it to nil is an equivalent mutant.
      add_exit(pos, d, (st == "new" or st == "old") and st or nil)
    end
  end
end

local function reset()
  rooms = {}; frontier = {}
  taken = {}
  lost = nil                   -- a fresh map: nothing to look for on the old one
  F.shelf, F.cands, F.last = nil, nil, nil   -- ...nor a shelved one to join
  wimpy_dir = nil              -- ...and a retreat nobody acted on
  contents_seen = false        -- ...and what we thought had described the room
  teleported = false           -- ...and a teleport nobody acted on
  last_typed = nil             -- "start over" includes what we thought explained a move
  layer_base = nil             -- a new sea re-numbers the layers: re-anchor on the next one
  map_serial = map_serial + 1
  pos = { x = 0, y = 0, z = 0 }
  plan = nil; fighting = false; steps_done = 0; kills = 0
  goal_found = false; paused = false
  blind_steps = 0; relearns = 0
  add_room(pos)
  cs_draw()
end

-- ---------- watchdog (every 5 s) ----------
local LOST_IDLE = 15           -- seconds lost with nothing to judge before the bot stirs itself
local stuck_since = nil
local idle_ticks = 0
local cs_last_sea_min = nil

local function cs_watchdog()
  -- A teleport that has not been found again in 10 s - no picture came, say - is a bot
  -- standing still; that is what the phone is for. (A found one never buzzes.)
  if lost and not lost.told and now - lost.at >= 10 then
    lost.told = true
    pnotify("Chaos sea: teleported - bot paused, position unknown")
  end
  if lost and enabled then
    -- GMCP sends nothing whose payload has not changed, so in a uniform corridor the next
    -- room's Room.Map may never come: two seconds after its header, the last picture IS
    -- this room's.
    if obs.exits and not obs.pic and last_pic and now - (obs.exits_at or now) >= 2 then
      obs.pic = last_pic
    end
    -- A move that nothing answered - not a room, not a refusal we know the words of - in
    -- ten seconds did not happen: back to the room we were in, and another way out.
    if lost.dir and lost.at_move and not next(obs) and now - lost.at_move >= 10 then
      lost_refused()
    end
    -- The prompt can beat Room.Map, and then nothing judges the finished room: do it here.
    if obs_ready(obs) and not obs.reported then lost_check(true) end
    -- Lost, on Auto, and nothing to judge: the room's two halves never both came, or came
    -- from different rooms (a refused step puts back what we saw of the room before - which,
    -- when the count had slipped, is not this one), and nothing more will arrive by itself.
    -- Fifteen seconds of that and the bot asks the room for its exits - 'look' prints the
    -- header - and, with exits in hand and still no picture that agrees with them, walks
    -- on without one: the next room brings both. (2.6.0; before, it stood there for good.)
    if lost and lost.resume and auto and not obs_ready(obs) and not in_combat() and now >= hold_until then
      lost.idle = lost.idle or now
      if now - lost.idle >= LOST_IDLE then
        lost.idle = nil
        if obs.exits and next(obs.exits) then
          obs.pic = nil
          if lost.steps < LOST_WALK and lost_walk() then
            trail("  lost, nothing to judge: walking on")
          end
        else
          obs = {}
          trail("  lost, nothing to judge: look")
          scrye.send("look")
        end
      end
    elseif lost then
      lost.idle = nil
    end
  end
  -- tick the sea-age timer even while idle/paused: redraw once per minute change
  if sea_time then
    local m = math.floor((now - sea_time) / 60)
    if m ~= cs_last_sea_min and m <= 60 then cs_last_sea_min = m; cs_draw() end
  end
  if not enabled or paused or resting or goal_found then
    stuck_since = nil
    idle_ticks = 0
    return
  end
  if cs_flags.handing > 0 then stuck_since = nil ; return end   -- busy with the corpse, not stuck
  if fighting and not in_combat() then
    -- fight flag stuck but the mud says no enemy (missed killblow, fled mob...)
    stuck_since = stuck_since or now
    if now - stuck_since >= 5 then
      stuck_since = nil
      note("watchdog: combat seems over - checking the room")
      scrye.send("kill " .. killname)
    end
    return
  end
  stuck_since = nil
  -- auto mode but nothing happening at all for ~20s: nudge it
  -- ...and a route walked to its end is nothing happening too (2.6.1): it is retired by the
  -- prompt after its last room, and a prompt that never comes (see "A PROMPT THE NEXT LINE
  -- RAN INTO") left it standing as a plan for good, which kept this from ever looking.
  local walked_out = plan and not plan.awaiting and plan.idx > #plan.dirs
  if auto and (not plan or walked_out) and not fighting and not in_combat() then
    idle_ticks = idle_ticks + 1
    if idle_ticks >= 4 then
      idle_ticks = 0
      note("watchdog: nudging the explorer")
      if walked_out then cs_on_prompt() else cs_step() end
    end
  else
    idle_ticks = 0
  end
end

-- ---------- a step that was never confirmed (every second) ----------
-- A step went out and no Room.Info came back. With GMCP that is evidence rather than a
-- guess -- the server reports every room change -- so after a few seconds the step did not
-- land. Re-sending the direction is not an option: if it DID land and only the report was
-- lost, sending it again walks us one room further than we think.
--
-- The likeliest cause in the sea is the maze moving the exit out from under the step, which
-- is why the exit is DROPPED as well as the plan. Without that, the router keeps finding
-- the same phantom exit, walking into it, and waiting again -- which is what a stuck bot
-- looks like from the outside. Nothing is lost by being wrong: the next arrival in that
-- room rewrites its exits from Room.Info wholesale.
--
-- On its own second, not the 5 s watchdog's: three seconds of silence is the whole of the
-- pause a player sees, and waiting three watchdog ticks made it fifteen.
local STEP_TIMEOUT = 3
-- ...unless the MUD has not answered ANYTHING since the step went out. Every command is
-- answered, and every answer ends in a prompt: a room, a refusal, "What?". No prompt at all
-- is not a step that failed, it is a link or a server that has stalled, and the answer is
-- still coming - with our step in it. Giving up on it then is the one sure way to be wrong:
-- the room arrives a moment later, confirms nothing (or, worse, the NEXT step, sent
-- meanwhile), and the position is off from there on. So silence is waited out, this long.
local STEP_LAG_MAX = 30
local awaiting_secs = 0

local function cs_step_timeout()
  if not enabled or paused or resting then awaiting_secs = 0 return end
  if not (plan and plan.awaiting) then awaiting_secs = 0 return end
  -- THIS step's age, not "seconds in which some step was in flight". The count used to run
  -- on across steps: a bot walking a long route is waiting on one step or another at nearly
  -- every tick, so three ticks into any unbroken walk the step that had left a moment ago
  -- was declared lost, its arrival then confirmed nothing, and the position was a room off
  -- from there on (2.6.0; found on a simulated sea, where it was most of the desyncs).
  awaiting_secs = now - (plan.sent_at or now)
  if awaiting_secs < STEP_TIMEOUT then return end
  if not plan.answered and awaiting_secs < STEP_LAG_MAX then
    if not plan.lag_said then
      plan.lag_said = true
      trail("  no answer at all yet: waiting (lag)")
      note(string.format("nothing back from the MUD since '%s' went out - lag; waiting for its answer",
        tostring(plan.dirs[plan.idx] or "?")))
    end
    return
  end
  awaiting_secs = 0
  local d = plan.dirs[plan.idx]
  -- The exit is NOT dropped any more. A wall announces itself -- "You cannot go north."
  -- fires cs_blocked at once, with evidence, and removes it there. Silence is not evidence
  -- of a wall; it has an innocent cause. Walk a uniform corridor and every room is the same
  -- layer, the same exits, the same num, and the same picture on the LOS map -- so nothing
  -- in the payload CHANGES and the server sends nothing at all. There is no arrival signal
  -- to miss, and dropping an exit each time deleted the corridor out from under the bot:
  -- first 'n', then 's', until the room had no exits and it stopped with "no exit to
  -- blind-step from". It had walked into a perfectly ordinary corridor and dismantled it.
  note(string.format("no room from '%s' in %ds - the step is unconfirmed, replanning (the exit is kept)",
    tostring(d or "?"), STEP_TIMEOUT))
  trail(string.format("  UNCONFIRMED %s after %ds", tostring(d or "?"), now - (plan.sent_at or now)))
  hold()
  plan.awaiting = false
  armed = true       -- as with a refusal: we never left, so nothing else would re-arm us
  if plan.entry then table.insert(frontier, 1, plan.entry) end
  plan = nil
  if auto then scrye.after(1, function() cs_step() end) end
  cs_draw()
end

-- ---------- new sea (only while paused at the cask) ----------
-- The one button you press at the cask: loot it, swap to a fresh sea, throw the old
-- maze away and glance at the room you land in. Everything up to and including the
-- reset used to be four separate clicks (open cask / get all / New Sea / Reset).
local function cs_new_sea()
  if sea_entering then note("already swapping seas - hold on") return end
  if not paused then note("New Sea only works while paused (at the cask)") return end
  if F.on then F.off() end     -- a sea of our own: nobody to follow in it
  -- the game's `unsetsea` only works once the sea is 60 min old; refuse until then so
  -- we never fire the sequence early (which would leave you in the same sea). When there
  -- is no active timer we can't tell the age, so allow it and let the game decide.
  -- `now` is seconds since plugin load, not wall clock, so a sea_elapsed restored from
  -- the store stops ageing while Scrye is closed. Only enforce the 60 min guard when we
  -- started this sea in this session and can therefore trust the clock; otherwise let the
  -- game reject an early `unsetsea` itself (which is what the MUSHclient version did).
  if sea_time and sea_started_here then
    local elm = math.floor((now - sea_time) / 60)
    if elm < 60 then
      note(string.format("sea only %dm old - new sea in %dm (unsetsea needs 60m)", elm, 60 - elm))
      return
    end
  end
  note("looting the cask & starting new sea #" .. seanum)
  sea_entering = true
  scrye.send("open cask")
  scrye.after(1, function() scrye.send("get all") end)     -- the cask is why you came
  scrye.after(2, function() scrye.send("retreat from the sea") end)
  scrye.after(3, function() scrye.send("unsetsea") end)
  scrye.after(4, function() scrye.send("setsea " .. seanum) end)
  -- The reset goes HERE, immediately before the command that enters the new sea, and not
  -- after it. A new sea is a NEW MAZE, so the old map is not stale, it is wrong; reset()
  -- drops it, recentres on 0,0,0 and clears paused/goal_found. Entering IS a room change,
  -- so Room.Info maps the arrival room and arms the stepper by itself -- but only if the
  -- map it lands in is already the fresh one. Resetting afterwards, as this did while a
  -- glance was doing the mapping, would wipe the one arrival that mattered and leave the
  -- bot in a new sea with no room and nothing able to seed it.
  scrye.after(5, function()
    reset()                  -- clears the old maze, the goal flag and the pause
    sea_entering = false     -- ...and from here the next arrival is the new sea's own
    scrye.send("enter sea")
  end)
  scrye.after(7, function()
    if auto then
      note("new sea #" .. seanum .. " ready - auto-exploring")
    else
      note("new sea #" .. seanum .. " ready - press Auto (or Step) to go")
    end
    cs_draw()
  end)
  sea_time = now   -- start the sea-age clock
  sea_started_here = true
  cs_last_sea_min = nil
  cs_draw()
end

-- adjust the sea number New Sea will use (clamped 1-120); persists + redraws via cs_draw
local function cs_set_seanum(n)
  seanum = math.max(1, math.min(120, math.floor(tonumber(n) or seanum)))
  note("sea number set to " .. seanum)
  cs_draw()
end

-- ---------- Loop: the cask room is clear -> New Sea (every second) ----------
-- "Clear" is combat-quiet for LOOP_SETTLE seconds AND the kill chain finished (fighting
-- dropped by 'There is no X here'); a fight flag that outlives LOOP_STALE quiet seconds is
-- a line we missed, not a monster. A monster that attacks us here keeps the kill chain
-- going, so the LAST one dies before the cask is touched. The 60-minute unsetsea rule is
-- waited out rather than refused, so a sea finished early still loops - just later.
local function cs_loop_tick()
  if not loop_wait then return end
  if not (loop and enabled and paused) or sea_entering then
    -- Loop switched off, the bot disabled, or you unpaused it yourself: the cask is yours
    loop_wait = false
    cs_draw()
    return
  end
  if in_combat() then
    loop_quiet = 0
    if not fighting and not cs_flags.player then fighting = true end   -- keep re-killing
    return
  end
  loop_quiet = loop_quiet + 1
  if fighting and loop_quiet < LOOP_STALE then return end
  if loop_quiet < LOOP_SETTLE then return end
  if sea_time and sea_started_here and now - sea_time < 3600 then
    if not loop_age_said then
      loop_age_said = true
      note(string.format("Loop: room clear - sea only %dm old, new sea in %dm (unsetsea needs 60m)",
        math.floor((now - sea_time) / 60), math.ceil((3600 - (now - sea_time)) / 60)))
      cs_draw()
    end
    return
  end
  loop_wait = false
  fighting = false
  note("Loop: room clear - opening the cask and starting the next sea")
  cs_new_sea()
end

local function cs_set_loop(on)
  loop = on
  scrye.store.set("loop", loop and "1" or "0")
  if not loop then loop_wait = false end
  note("Loop " .. (loop and "ON - at the cask: clear the room, New Sea, go again" or "off")
    .. ((loop and not auto) and " (Auto is off: each new sea waits for you to press Auto)" or ""))
  cs_draw()
end

-- ---------- the 3D view (2.5.0) ----------
-- Every layer of the sea at once, as the host's scene3d widget draws it: a point per
-- mapped room at its grid position (z is the layer, so a way down is a line down), the
-- links between rooms that know each other, the frontier targets the bot will walk to,
-- the start room and you - the 2D map's letters and colours. Sent only while the 3D view
-- is on, and only when it changed; the 2D map is drawn regardless, because the phone
-- always shows that one.
function V3.publish()
  if not V3.on then
    if V3.last ~= "" then V3.last = "" ; scrye.setState(P .. "scene3d", "") end
    return
  end
  local nodes, links, index = {}, {}, {}
  local function key(x, y, z) return x .. "|" .. y .. "|" .. z end
  -- rooms, in a stable order so an unchanged sea is an unchanged string
  local zs = {}
  for z in pairs(rooms) do zs[#zs + 1] = z end
  table.sort(zs)
  for _, z in ipairs(zs) do
    local xs = {}
    for x in pairs(rooms[z]) do xs[#xs + 1] = x end
    table.sort(xs)
    for _, x in ipairs(xs) do
      local ys = {}
      for y in pairs(rooms[z][x]) do ys[#ys + 1] = y end
      table.sort(ys)
      for _, y in ipairs(ys) do
        local room = rooms[z][x][y]
        local ch = "#"
        if room.exits.d or room.exits.down then ch = "v" end
        if x == 0 and y == 0 and z == 0 then ch = "S" end
        if x == pos.x and y == pos.y and z == pos.z then ch = "@" end
        index[key(x, y, z)] = #nodes
        nodes[#nodes + 1] = { "", x, y, z, ch }
      end
    end
  end
  local seen = {}
  for k, i in pairs(index) do
    local n = nodes[i + 1]
    local room = rooms[n[4]][n[2]][n[3]]
    for dir in pairs(room.exits) do
      local t = moved({ x = n[2], y = n[3], z = n[4] }, dir)
      local j = t and index[key(t.x, t.y, t.z)]
      if j then                          -- (an exit never leads to its own square)
        local a, b = math.min(i, j), math.max(i, j)
        if not seen[a .. ":" .. b] then
          seen[a .. ":" .. b] = true
          links[#links + 1] = { a, b, t.z ~= n[4] and "|" or "-" }
        end
      end
    end
  end
  -- the frontier: where the bot will go next, small, off the room it is reached from
  local fronts = {}
  for _, e in ipairs(frontier) do
    local t = moved({ x = e.x, y = e.y, z = e.z }, e.dir)
    local from = index[key(e.x, e.y, e.z)]
    if t and from and not index[key(t.x, t.y, t.z)] and not fronts[key(t.x, t.y, t.z)] then
      fronts[key(t.x, t.y, t.z)] = true
      nodes[#nodes + 1] = { "", t.x, t.y, t.z, V3.rooms and "?" or "f", 0.6 }   -- '?': a dashed outline
      links[#links + 1] = { from, #nodes - 1, "-" }
    end
  end
  table.sort(links, function(p, q) return p[1] < q[1] or (p[1] == q[1] and p[2] < q[2]) end)
  local json = scrye.json.encode({ nodes = nodes, links = links,
    focus = index[key(pos.x, pos.y, pos.z)] or -1, level = pos.z, view = V3.token,
    zscale = V3.rooms and 5 or 2.5,            -- layers lie straight under each other: apart, they can be read
    yaw = V3.rooms and 35 or nil })            -- the rooms look reads as 3D from a corner
  if json ~= V3.last then
    V3.last = json
    scrye.setState(P .. "scene3d", json)
  end
end

-- 'cs view 2d|3d' and the panel's 3D button. The phone always shows the 2D map.
function V3.view(rest)
  rest = tostring(rest or ""):lower()
  if rest == "3d" or rest == "2d" then
    if rest == "3d" and not V3.has then
      note("the 3D view needs a Scrye with plugin API 1.24 or newer - this one speaks "
           .. (scrye.api and tostring(scrye.api) or "an older one"))
      return
    end
    -- switched on, it opens at its starting angle, not at wherever it was last turned to
    if rest == "3d" and not V3.on then V3.token = V3.token + 1 end
    V3.on = rest == "3d"
    scrye.store.set("view3d", V3.on and "1" or "0")
    cs_draw()
  elseif rest ~= "" then
    note("cs view 2d|3d") ; return
  end
  note(V3.on and "view: 3D - every layer at once; drag to turn, Shift+drag to pan, the wheel zooms, double-click resets (the phone shows 2D)"
       or "view: 2D ('cs view 3d' for every layer at once)")
end

-- ---------- HUD panel state (replaces the miniwindow) ----------
local COLS, ROWS = 20, 16   -- same viewport as the original 280x224 @ 14px cells

-- The flat map in the rooms look (2.10.0): the layer you are on, you in the middle, with the
-- links between its rooms. The host draws even rows and columns as rooms and the odd ones
-- between them as connectors, so every room square is two characters on from the last. A few
-- rooms fewer than the plain map shows, so that each is still big enough for its border.
-- An unexplored target is '?' (a dashed outline); one aimed at a square the map already has a
-- room on is 'f', that room in the frontier's amber.
V3.COLS, V3.ROWS = 17, 15
function V3.flat(zt, fronts)
  local COLS, ROWS = V3.COLS, V3.ROWS
  local x0, y0 = pos.x - COLS // 2, pos.y + ROWS // 2
  local g = {}
  for r = 0, 2 * ROWS - 2 do
    g[r] = {}
    for c = 0, 2 * COLS - 2 do g[r][c] = (r % 2 == 0 and c % 2 == 0) and "." or " " end
  end
  local function room_at(x, y) return zt[x] and zt[x][y] end
  -- a connector between two squares a step apart, when both are in view
  local function link(x1, y1, x2, y2)
    local c1, r1, c2, r2 = 2 * (x1 - x0), 2 * (y0 - y1), 2 * (x2 - x0), 2 * (y0 - y2)
    if not (g[r1] and g[r1][c1] and g[r2] and g[r2][c2]) then return end
    local dc, dr = c2 - c1, r2 - r1
    if math.abs(dc) > 2 or math.abs(dr) > 2 or (dc == 0 and dr == 0) then return end
    local ch = dr == 0 and "-" or dc == 0 and "|" or ((dc > 0) == (dr > 0) and "\\" or "/")
    local r, c = r1 + dr // 2, c1 + dc // 2
    local was = g[r][c]
    if (was == "/" and ch == "\\") or (was == "\\" and ch == "/") or was == "x" then ch = "x" end
    g[r][c] = ch
  end
  for cy = 0, ROWS - 1 do
    for cx = 0, COLS - 1 do
      local x, y = x0 + cx, y0 - cy
      local room = room_at(x, y)
      local ch = "."
      if room then
        ch = (room.exits.d or room.exits.down) and "v" or "#"
        for dir in pairs(room.exits) do
          local t = moved({ x = x, y = y, z = pos.z }, dir)
          if t and t.z == pos.z and room_at(t.x, t.y) then link(x, y, t.x, t.y) end
        end
      end
      if x == 0 and y == 0 and pos.z == 0 and room then ch = "S" end
      if fronts[x .. "|" .. y] then ch = room and "f" or "?" end
      if x == pos.x and y == pos.y then ch = "@" end
      g[2 * cy][2 * cx] = ch
    end
  end
  for _, e in ipairs(frontier) do
    if e.z == pos.z then
      local t = moved({ x = e.x, y = e.y, z = e.z }, e.dir)
      if t and t.z == pos.z then link(e.x, e.y, t.x, t.y) end
    end
  end
  local out = {}
  for r = 0, 2 * ROWS - 2 do out[#out + 1] = table.concat(g[r], "", 0, 2 * COLS - 2) end
  return table.concat(out, "\n")
end

cs_draw = function()
  -- exposed for other plugins, as the original did with SetVariable
  scrye.setVariable("cs_auto", auto and "1" or "0")
  scrye.setVariable("cs_enabled", enabled and "1" or "0")

  -- The buttons carry the bot's state in their colour, so the panel has to be rebuilt
  -- when that state changes -- but ONLY then. cs_draw runs on every room and every
  -- watchdog tick, and replacing the panel at that rate would be wasteful and visibly
  -- twitchy for a picture that has not changed.
  if build_panel and (enabled ~= panel_on or auto ~= panel_auto or paused ~= panel_paused
                      or loop ~= panel_loop or V3.on ~= V3.panel or F.on ~= F.panel) then
    panel_on, panel_auto, panel_paused, panel_loop, V3.panel = enabled, auto, paused, loop, V3.on
    F.panel = F.on
    build_panel()
  end

  -- status banner: what is the bot doing RIGHT NOW
  local modetxt
  if not enabled then       modetxt = "OFF - press On in your start room"
  elseif loop_wait then     modetxt = loop_age_said
                              and string.format("LOOP - new sea in %dm (sea age)",
                                    math.max(0, math.ceil((3600 - (now - (sea_time or now))) / 60)))
                              or "LOOP - cask found, new sea when the room is clear"
  elseif lost then          modetxt = "LOST - looking for this room on the saved map"
  elseif paused then        modetxt = "PAUSED - press Pause to continue"
  elseif F.on then          modetxt = F.shelf
                              and string.format("FOLLOWING - on a new piece (%d rooms), %d from before to join",
                                    room_count(), F.shelf.n)
                              or string.format("FOLLOWING - mapping as you are led (%d rooms)", F.steps)
  elseif resting then       modetxt = string.format("RESTING - Seid low, %ds left", math.max(0, rest_until - now))
  elseif fighting then      modetxt = "FIGHTING - resumes when clear"
  elseif plan then          modetxt = "WALKING..."
  elseif auto then          modetxt = "AUTO-EXPLORING"
  else                      modetxt = "READY - Step or Auto"
  end
  scrye.setState(P .. "status", modetxt)
  -- The layer the SERVER named, not one inferred from z. `1 - pos.z` was the old guess and
  -- it assumed you entered on layer one: on a sea entered at layer two it read 4 where the
  -- game said "Layer five". layer_base ties z to the layer the first Room.Info reported, so
  -- this is the same number the room header prints. Falls back to the old guess only before
  -- anything has been anchored.
  local layer_now = layer_base and (layer_base - pos.z) or (1 - pos.z)
  scrye.setState(P .. "stats", string.format("%d   rooms %d   kills %d",
    layer_now, room_count(), kills))
  if RICH then
    local word, colour
    if not enabled then word, colour = "off", "dim"
    elseif loop_wait then word, colour = "loop", "info"
    elseif lost then word, colour = "lost", "error"
    elseif paused then word, colour = "paused", "warning"
    elseif F.on then word, colour = "following", "info"
    elseif resting then word, colour = "resting", "warning"
    elseif fighting then word, colour = "fighting", "error"
    elseif plan then word, colour = "walking", "info"
    elseif auto then word, colour = "auto", "success"
    else word, colour = "ready", "info" end
    local head, rest = modetxt:match("^(.-) %- (.*)$")
    head = head or (modetxt:gsub("%.%.%.$", ""))
    head = head:sub(1, 1) .. head:sub(2):lower()
    scrye.setState(P .. "r.head", head .. "\t" .. (tostring(rest or ""):gsub("[\t\r\n]", " "):gsub("@", "@@")) .. "\t" .. word .. "\t" .. colour)
    local sea
    if sea_time then
      local left = 60 - math.floor((now - sea_time) / 60)
      sea = left > 0 and ("New sea in\t" .. left .. "m") or "New sea\tready\tsuccess"
    else
      sea = "Sea timer\tnone\tdim"
    end
    scrye.setState(P .. "r.tiles", table.concat({
      "Layer\t" .. layer_now,
      "Rooms\t" .. room_count(),
      "Kills\t" .. kills .. "\t" .. (kills > 0 and "error" or "dim"),
      sea,
    }, "\n"))
  end
  scrye.setState(P .. "hunt", string.format("%s  (stops at: %s, delay %.1fs)", killname, goal, kill_delay))

  -- sea timer: time since the last New Sea (unsetsea only works after 60 min)
  local seatxt
  if sea_time then
    local elm = math.floor((now - sea_time) / 60)
    local left = 60 - elm
    if left > 0 then
      seatxt = string.format("#%d  age %dm, new sea in %dm", seanum, elm, left)
    else
      seatxt = string.format("#%d  ready for a new sea", seanum)
    end
  else
    seatxt = string.format("#%d  no active sea timer", seanum)
  end
  scrye.setState(P .. "sea", seatxt)
  scrye.setState(P .. "seanum", tostring(seanum))

  -- map of current level, centered on player, north = up
  local x0 = pos.x - COLS // 2
  local y0 = pos.y + ROWS // 2
  local zt = rooms[pos.z] or {}
  -- frontier targets on this level
  local fronts = {}
  for _, e in ipairs(frontier) do
    local t = moved({ x = e.x, y = e.y, z = e.z }, e.dir)
    if t and t.z == pos.z then fronts[t.x .. "|" .. t.y] = true end
  end
  local grid = {}
  for cy = 0, ROWS - 1 do
    local row = {}
    for cx = 0, COLS - 1 do
      local wx, wy = x0 + cx, y0 - cy
      local ch = "."
      local xt = zt[wx]
      local room = xt and xt[wy]
      if room then
        ch = "#"
        if room.exits.d or room.exits.down then ch = "v" end   -- the original's blue dot
      end
      if wx == 0 and wy == 0 and pos.z == 0 and room then ch = "S" end
      if fronts[wx .. "|" .. wy] then ch = "f" end
      if wx == pos.x and wy == pos.y then ch = "@" end
      row[#row + 1] = ch
    end
    grid[#grid + 1] = table.concat(row)
  end
  scrye.setState(P .. "map", V3.rooms and V3.flat(zt, fronts) or table.concat(grid, "\n"))
  V3.publish()
  mark_dirty()
end

-- The panel is rebuilt whenever the bot's state changes, so its buttons can show that
-- state. addPanel with the same title REPLACES in place -- position, size and the
-- selected tab survive -- and this panel has no input fields, so a rebuild can never
-- eat something you were half-way through typing.
local LIT  = "#6BEF75"   -- armed: the same green the map draws you in
local HELD = "#DA950B"   -- deliberately held: the frontier amber
local MAP_PALETTE = {
  ["."] = "#080A0C",   -- unknown / wall (map background)
  ["#"] = "#856D52",   -- explored room (soft tan)
  ["v"] = "#3BAECE",   -- room with a down exit (cyan)
  ["f"] = "#DA950B",   -- frontier target (amber: still to explore)
  ["S"] = "#FFFFFF",   -- start room 0 0 0
  ["@"] = "#6BEF75",   -- you (neon green)
  ["-"] = "#5A4A38",   -- a link (3D view: the room tan, darker)
  ["|"] = "#3BAECE",   -- a way down (3D view: the down-exit cyan)
}

-- The rooms look's colours: Scrye's own, so the map follows the colour scheme - the frames,
-- letters and connectors of 3S Map, with this map's letters.
V3.PALETTE = {
  ["."] = "inset", ["#"] = "dim", ["v"] = "info", ["S"] = "text", ["@"] = "success",
  ["?"] = "warning", ["f"] = "warning",
  ["-"] = "#4A7DB8", ["/"] = "#4A7DB8", ["\\"] = "#4A7DB8", ["x"] = "#4A7DB8",
  ["|"] = "#4A7DB8",           -- flat: a link north-south
}
V3.PALETTE3D = {}
for k, v in pairs(V3.PALETTE) do V3.PALETTE3D[k] = v end
V3.PALETTE3D["|"] = "text"     -- 3D: a way down

-- The map widget: the 2D grid, or - on a Scrye that can draw it - the 3D view with the
-- grid as its 2D stand-in (drawn while the scene is empty, and always on the phone).
function V3.widget(grid)
  if not V3.has then return grid end
  if V3.rooms then
    grid.palette, grid.labels, grid.weave, grid.style = V3.PALETTE, "fvS", true, "rooms"
    return { type = "scene3d", bind = P .. "scene3d", height = 280, palette = V3.PALETTE3D,
             style = "rooms", labels = "fvS", widgets = { grid } }
  end
  return { type = "scene3d", bind = P .. "scene3d", height = 280, palette = MAP_PALETTE,
           widgets = { grid } }
end

-- The panel's widgets, with the 3D buttons added at the end where the host can draw 3D (a
-- nil in the middle of the list would end it there).
function V3.with_buttons(list)
  if V3.has then
    list[#list + 1] = { type = "buttonrow", buttons = {
      { text = V3.on and "3D ON" or "3D", color = V3.on and LIT or nil,
        action = function() V3.view(V3.on and "2d" or "3d") end },
      -- the camera back to its starting angle, the whole sea in view
      { text = "Reset view", action = function() V3.token = V3.token + 1 ; cs_draw() end },
    } }
  end
  return list
end

build_panel = function()
scrye.addPanel{
  title = "3S Chaos Sea",
  width = 300,
  accent = "#0B9DB3",          -- signature: chaos-sea teal (validated accent set)
  widgets = V3.with_buttons{
    RICH and { type = "entries", bind = P .. "r.head" }
          or { type = "value", text = "", bind = P .. "status", color = "info" },      -- semantic: status line
    RICH and { type = "stats", bind = P .. "r.tiles", style = "compact" }
          or { type = "value", text = "layer ", bind = P .. "stats" },
    -- Marker colours are OKLCH-stepped and validated all-pairs on the map surface
    -- (worst pair ΔE 13.0 under simulated colour-blindness); labels draws the marker
    -- letters on their tiles, so the markers never rely on colour alone.
    V3.widget({ type = "colorgrid", bind = P .. "map", labels = "@fvS", palette = MAP_PALETTE }),
    -- legend, each entry in its own map color
    { type = "label", text = V3.rooms and "ringed: you" or "@ you", color = V3.rooms and "success" or "#6BEF75" },
    { type = "label", text = V3.rooms and "dashed or f: frontier" or "f frontier", color = V3.rooms and "warning" or "#DA950B" },
    { type = "label", text = "v down exit", color = V3.rooms and "info" or "#3BAECE" },
    { type = "label", text = "S start",     color = V3.rooms and "text" or "#FFFFFF" },
    -- "hunt", not "kills": this row is what the bot is LOOKING for, and the stats row above
    -- now carries an actual kill count. Two rows labelled kills would be a puzzle.
    { type = "value", text = "hunt: ",  bind = P .. "hunt", color = "error" },
    { type = "value", text = "sea ",    bind = P .. "sea",  color = "#0B9DB3" },   -- sea id echoes the panel accent
    -- controls laid out two per row (Delay +/- dropped; use "cs delay <n>" if needed)
    -- The three state buttons carry their own colour: green when the thing they control
    -- is ON, amber for a deliberate hold. A bot you cannot tell the state of at a glance
    -- is a bot you end up prodding to find out.
    { type = "buttonrow", buttons = {
        { text = enabled and "On" or "Off", color = enabled and LIT or nil,
          action = function() cs_interface(enabled and "disable" or "enable") end },
        { text = "Step", action = function() cs_step(true) end },   -- you asked for it
    } },
    { type = "buttonrow", buttons = {
        { text = auto and "Auto ON" or "Auto", color = auto and LIT or nil,
          action = function() cs_interface(auto and "auto off" or "auto on") end },
        { text = paused and "PAUSED" or "Pause", color = paused and HELD or nil,
          action = function() cs_pause_toggle() end },
    } },
    -- Follow: led through someone else's sea, map it without sending or attacking anything
    { type = "buttonrow", buttons = {
        { text = F.on and "Follow ON" or "Follow", color = F.on and LIT or nil,
          action = function() F.set(not F.on) end },
    } },
    { type = "buttonrow", buttons = {
        { text = "Leave", action = function() cs_leave() end },
        { text = "Reset", action = function() cs_interface("reset") end },
    } },
    { type = "value", text = "Sea #: ", bind = P .. "seanum", color = "info" },
    { type = "buttonrow", buttons = {
        { text = "Sea# -", action = function() cs_set_seanum(seanum - 1) end },
        { text = "Sea# +", action = function() cs_set_seanum(seanum + 1) end },
    } },
    { type = "buttonrow", buttons = {
        { text = "New Sea", action = function() cs_new_sea() end },
        -- Loop: green while on, like the other state buttons
        { text = loop and "Loop ON" or "Loop", color = loop and LIT or nil,
          action = function() cs_set_loop(not loop) end },
    } },
  },
}
end

build_panel()

-- ---------- command interface ----------
function cs_interface(args)
  args = (args or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if args == "" then
    note("Chaos sea stepper:")
    note("  cs enable|disable     parse rooms on/off (enable in your start room)")
    note("  cs step               walk to next unexplored room")
    note("  cs auto on|off        keep stepping, kill mobs on the way")
    note("  cs follow on|off      led by someone else: map the rooms as you go, send nothing (now: "
      .. (F.on and "on" or "off") .. ")")
    note("  cs leave              walk back to 0 0 0")
    note("  cs reset              wipe map        (map lives in the HUD panel)")
    note("  cs set/find <x> <y> <z>")
    note("  cs locate             find this room on the saved map (also automatic after a teleport)")
    note("  cs trail              the last moves and what answered them - paste it if the bot got lost")
    note("  cs kill <name>        cs exclude <mob long name>")
    note("  cs goal <word>        stop + open it when seen (default: cask)")
    note("  cs delay <secs>       pause after killing blows (default 2.5s)")
    note("  cs rest <seid> [secs] rest when Seid drops below <seid> (0 = off)")
    note("  cs seanum <n>         set the sea number (1-120) for New Sea")
    note("  (New Sea, at the cask, also loots it and resets the map for you)")
    note("  cs loop on|off        at the cask: clear the room, New Sea, explore again (now: "
      .. (loop and "on" or "off") .. ")")
    note("  cs party <names>      group members to ignore (comma separated; 'clear' to reset)")
    note("  cs members [on|off]   the party from the game's 'members', read now or by itself")
    note("  cs pause              hold everything / continue (also the Pause button)")
    note("  cs view 2d|3d         the map one layer at a time, or every layer at once in 3D (now: "
      .. (V3.on and "3D" or "2D") .. ")")
    note("  cs notify on|off      buzz the phone when the bot pauses or runs out (now: "
      .. (notify_on and "on" or "off") .. ")")
  elseif args == "view" or args:match("^view ") then
    V3.view(args:match("^view%s*(.*)$"))
  elseif args == "follow on" or args == "follow off" then
    F.set(args == "follow on")
  elseif args == "follow" then
    F.set(not F.on)
  elseif args == "loop on" or args == "loop off" then
    cs_set_loop(args == "loop on")
  elseif args == "loop" then
    cs_set_loop(not loop)
  elseif args == "notify on" or args == "notify off" then
    notify_on = (args == "notify on")
    scrye.store.set("notify", notify_on and "1" or "0")
    note("phone notify: " .. (notify_on and "on" or "off"))
    publish_notify_state()
  elseif args == "enable" then
    enabled = true
    goal_found = false
    paused = false
    resting = false
    if not get_room(pos) then add_room(pos) end
    -- hold the world automapper: the sea is a fresh random instance, and our steps
    -- must not dead-reckon phantom rooms into whatever real area 3s-map was in
    scrye.emit("map.hold", scrye.json.encode({ on = true }))
    -- Nothing can re-describe the room you are STANDING in any more: Room.Info is sent on
    -- a room change, and 'look' produces none. The map seeds itself on your first step.
    note("enabled - walk one step to seed the map, then 'cs step' or 'cs auto on'")
  elseif args == "trail" then
    if #trail_log == 0 then note("no moves on the trail yet")
    else
      note(string.format("the last %d events (second on the bot's clock, then what happened):", #trail_log))
      for _, l in ipairs(trail_log) do note("  " .. l) end
    end
  elseif args == "locate" then
    if not obs_ready(obs) then
      note("nothing to match yet - this room's map picture and exits have not both arrived (walk a step)")
    else
      local cands = all_fits(obs, target_z())
      local c = sure(cands)
      if c and c.x == pos.x and c.y == pos.y and c.z == pos.z then
        note("this room fits the saved map exactly where we think we are, " .. fmt_pos(pos))
      elseif c then
        relocate(c, "located")
      elseif #cands == 0 then
        note("this room does not fit anywhere on the saved map")
      elseif #cands == 1 then
        note(fits_text(cands))
      else
        note(string.format("this room fits %d places on the saved map - walk a step and try again", #cands))
      end
    end
  elseif args == "disable" then
    enabled = false; auto = false; lost = nil
    if F.on then F.off() end
    scrye.emit("map.hold", scrye.json.encode({ on = false }))   -- release the automapper
    note("disabled")
  elseif args == "reset" then
    reset(); note("map reset")
  elseif args == "step" then
    cs_step(true)          -- you asked for it
  elseif args == "auto on" then
    if not enabled then scrye.emit("map.hold", scrye.json.encode({ on = true })) end
    enabled = true; auto = true; goal_found = false; blind_steps = 0
    if F.on then F.off() ; note(string.format("follow off - taking over (%d rooms followed)", F.steps)) end
    note("auto-exploring (kill: " .. killname .. ", stops at: " .. goal .. ")")
    -- map the CURRENT room first (a reload wipes the map, so the frontier may be empty). The
    -- glance re-parses the room, seeds the frontier, arms us, and the next prompt starts stepping.
    -- Only fall straight into cs_step() if we already have somewhere to go.
    --
    -- Mid-swap, do neither: the room we are standing in is the old sea (or nowhere at all)
    -- and the map is about to be thrown away. Arming `auto` here is the whole point -- New
    -- Sea's own glance, seconds from now, is what will start the walking.
    if sea_entering then note("...as soon as the new sea is ready")
    elseif #frontier > 0 then cs_step()
    else note("no room known yet - walk one step and the server will name it") end
  elseif args == "auto off" then
    auto = false; note("auto off")
  elseif args == "pause" then
    cs_pause_toggle()
  elseif args == "leave" then
    cs_leave()
  elseif args == "win" then
    -- NOTE: dropped - the map is a HUD panel now; Scrye manages show/hide
    note("'cs win' is gone: the map lives in the HUD sidebar (Scrye manages show/hide)")
  elseif args == "debug_all" then
    note(string.format("Current position %d %d %d", pos.x, pos.y, pos.z))
    for z, zt in pairs(rooms) do
      note("Level " .. z)
      for x, xt in pairs(zt) do
        for y, room in pairs(xt) do
          local ex = {}
          for d in pairs(room.exits) do ex[#ex + 1] = d end
          note(string.format("  [ %d %d ] : %s", x, y, table.concat(ex, ", ")))
        end
      end
    end
  else
    local parts = {}
    for w in args:gmatch("%S+") do parts[#parts + 1] = w end
    if parts[1] == "set" then
      pos.x = tonumber(parts[2]) or pos.x
      pos.y = tonumber(parts[3]) or pos.y
      pos.z = tonumber(parts[4]) or pos.z
      add_room(pos)
      lost = nil
      note(string.format("position set to %d %d %d", pos.x, pos.y, pos.z))
    elseif parts[1] == "find" then
      local dst = { x = tonumber(parts[2]) or 0, y = tonumber(parts[3]) or 0, z = tonumber(parts[4]) or 0 }
      local path
      local rr = ask_pathfinder({ to = dst }, true)
      if rr then path = rr.found and (rr.dirs or {}) or nil
      else path = bfs(pos, dst, true) end
      note("Result is: " .. (path and table.concat(path, " ") or "no path"))
    elseif parts[1] == "kill" then
      killname = parts[2] or "mutant"; note("kill target: " .. killname)
    elseif parts[1] == "rest" then
      rest_below = tonumber(parts[2]) or 0
      if parts[3] then rest_secs = math.max(10, math.min(600, tonumber(parts[3]) or 60)) end
      if rest_below > 0 then
        note("rest when Seid < " .. rest_below .. " (for " .. rest_secs .. "s at a time)")
      else
        resting = false
        note("seid rest: off")
      end
    elseif parts[1] == "delay" then
      kill_delay = math.max(0.5, math.min(10, tonumber(parts[2]) or 2.5))
      note("post-kill delay: " .. kill_delay .. "s")
    elseif parts[1] == "goal" then
      goal = args:gsub("^goal%s+", "")
      goal_found = false
      parse_goals()
      note("goal: stop when any of these is in the room: " .. goal)
    elseif parts[1] == "exclude" then
      local name = args:gsub("^exclude%s+", "")
      excluded[name] = true; note("excluded: " .. name)
    elseif parts[1] == "members" then
      if parts[2] == "on" or parts[2] == "off" then
        MEM.on = parts[2] == "on"
        scrye.store.set("members", MEM.on and "1" or "0")
        if not MEM.on then MEM.list, MEM.at = {}, nil ; MEM.changed() end
        note(MEM.on and "the party is read from 'members' when an unknown player is in the way"
                    or "'members' is not sent - only 'cs party' names count")
      else
        MEM.ask(function()
          note(#MEM.list > 0 and "in the party: " .. table.concat(MEM.list, ", ") or "'members' named nobody - are you in a party?")
        end)
      end
    elseif parts[1] == "party" then
      local rest = args:gsub("^party%s*", "")
      if rest == "" then
        local l = party_list()
        note("party (mobs are still fought when these are in the room): "
          .. (#l > 0 and table.concat(l, ", ") or "(nobody)"))
        if #MEM.list > 0 then note("  and from 'members': " .. table.concat(MEM.list, ", ")) end
      elseif rest:lower() == "clear" then
        party = {}; save_party(); note("party list cleared")
      else
        local added = {}
        for n in rest:gmatch("[^,]+") do
          n = n:gsub("^%s+", ""):gsub("%s+$", ""):lower()
          if n ~= "" then party[n] = true; added[#added + 1] = n end
        end
        save_party()
        note("party: " .. table.concat(party_list(), ", ")
          .. (#added > 0 and ("   (added " .. table.concat(added, ", ") .. ")") or ""))
      end
    elseif parts[1] == "seanum" then
      local n = tonumber(parts[2])
      if n and n >= 1 and n <= 120 then
        seanum = math.floor(n)
        note("sea number set to " .. seanum)
      else
        note("sea number must be 1-120")
      end
    else
      note("unknown command '" .. args .. "' - 'cs' for help")
    end
  end
  cs_draw()
end

-- ---------- triggers ----------
-- The room header. Not a marker -- this prints with every display setting off -- and the
-- only thing that arrives for EVERY move.
--
-- Unanchored at the END because the client renders the map on the same line, and the '=S='
-- marker (when the player still has it switched on) appears there too.
--
-- Optional '=S=' at the START for the same reason, and it is not cosmetic: the marker is a
-- PREFIX, so with it enabled the line does not begin with "Layer" at all --
--     =S=Layer three of the Sea of Chaos (s,n)                   =S=
-- and a pattern anchored on "Layer" misses every one of them. That would have handed the
-- corridor stall straight back to anyone who had not turned the markers off.
-- ...and an optional prompt in front (2.6.2): "> Layer two of the Sea of Chaos (e,w)" is the
-- prompt of the room before with this room's header run into it. Missing it there left
-- the header owed above to be paid by the NEXT room's.
scrye.addTrigger{ pattern = [[^(?:>\s*)*(?:=S=)?Layer \w+ of the Sea of Chaos \(([^)]*)\)]], regex = true,
  run = function(ex) on_sea_header(ex or "") end }

-- A wimpy retreat, which names the direction it dragged you. GMCP reports the room that
-- results, never why -- and "why" is the whole difference between a retreat and the maze
-- shifting under a fight.
scrye.addTrigger{ pattern = [[^Your legs run away with you (\w+)]], regex = true,
  run = function(w1) if enabled then wimpy_dir = tostring(w1 or ""):lower() end end }

-- The sea's own teleport. Text, because GMCP does not say WHY a room arrived -- only that
-- one did -- and this is the difference between our step landing and being thrown across
-- the maze.
scrye.addTrigger{ pattern = [[^Suddenly you find yourself elsewhere]], regex = true,
  run = function()
    if not enabled then return end
    trail("  TELEPORT line")
    teleported = true
    obs, obs_prev = {}, nil                    -- what we saw was of the room we left
    if lost then lost.base, lost.dir = nil, nil end   -- thrown again: start the search over
  end }

-- Following (2.7.0): what the MUD says about a move nobody here ordered. The wording of
-- both is a GUESS at 3Scapes' own (no capture of a follow yet), which is why neither is
-- needed: the direction is read off the room and its picture first, and these only help
-- where that leaves two ways open. "You follow Akida north." is about you and trusted;
-- "Akida leaves north." (or "..., following Akida.") may as well be somebody else walking
-- off, and only breaks a tie. One word before "leaves": a player or a pet, not "A mutant".
scrye.addTrigger{ pattern = [[^(?:>\s*)*You follow \S+ (\w+)\.?\s*$]], regex = true,
  run = function(w1) F.saw_move(w1, true) end }
scrye.addTrigger{ pattern = [[^(?:>\s*)*\S+ leaves (\w+)(?:\.|,)]], regex = true,
  run = function(w1) F.saw_move(w1, false) end }

-- The marker triggers are now the FALLBACK, not the source: they stand down for any room
-- Room.Contents has already described. Keeping them means the markers can be switched off
-- one at a time, and that a MUD or a character without GMCP still works.
scrye.addTrigger{ pattern = [[^(?:=M= ?|\[MONSTAR!\])(.+?)\s*$]], regex = true,
  run = function(w1) if not contents_seen then cs_on_mob(w1 or "") end end }
scrye.addTrigger{ pattern = [[^(?:=P= ?|\[PLAYAR!\])(.+?)\s*$]], regex = true,
  run = function(w1) if not contents_seen then cs_on_player(w1 or "") end end }
scrye.addTrigger{ pattern = [[^=[AWI]= ?(.*?)\s*$]], regex = true,
  run = function(w1) if not contents_seen then cs_on_item(w1 or "") end end }
scrye.addTrigger{ pattern = [[ gold coins\.\s*$]], regex = true,
  run = function() cs_flags.gold = true end }
-- Trailing whitespace allowed on every end-anchored line (2.3.1): a Changeling's output is
-- padded with spaces, so an exact "here\.$" never matched, the room-clear signal never came,
-- and the bot re-sent 'kill mutant' into an empty room for good (Joakim, 25 Oct 2026).
-- ShippedPluginTriggerTests holds every shipped plugin to it.
scrye.addTrigger{ pattern = [[^There is no (.+) here\.\s*$]], regex = true,
  run = function(w1) cs_no_mob(w1 or "") end }
-- Deliberately NOT anchored at the end. This was [[^You cannot go (\w+)\.$]], which fails
-- on a single trailing space -- and a refusal that does not match costs the full step
-- timeout before the bot works out for itself that it did not move. The direction was
-- captured and then ignored anyway: cs_blocked reads the one it sent.
-- A move you tried while the bot was lost did not happen: the search stays where it was.
scrye.addTrigger{ pattern = [[^You cannot go ]], regex = true,
  run = function() lost_refused() ; cs_blocked() end }
scrye.addTrigger{ pattern = [[^You are unable to penetrate the wall that]], regex = true,
  run = function() lost_refused() ; cs_blocked() end }
scrye.addTrigger{ pattern = [[dealt the killing blow to (.+)\.]], regex = true,
  run = function() cs_killblow() end }

-- the original's "^>\s*$" prompt trigger
scrye.onPrompt(cs_on_prompt)
MEM.on_prompt = cs_on_prompt
MEM.changed = function()
  if not cs_flags.player then return end
  local strange = false
  for _, name in ipairs(MEM.here or {}) do strange = strange or not in_party(name) end
  cs_flags.player = strange
end

-- A PROMPT THE NEXT LINE RAN INTO (2.6.1). 3Scapes sends its prompt as "> " with no newline
-- and no GA, so the client can only call it a prompt once the line ends or the server has
-- been quiet for a third of a second. Text that arrives inside that moment and does not
-- begin with a newline joins it instead:
--     > Erm arrives, following Akida.
-- one line, not a prompt, and onPrompt never fires for it. Nothing is owed to us after
-- that - the room has said all it will - so the bot stood there until something else made
-- the MUD print a prompt: a 'look' by hand. A companion that follows a moment behind does
-- this in the second room after every kill (a log and 'cs trail' from another player,
-- 13 Dec 2026: every stall was there, and none had a line in the trail).
-- The prompt was there, in front of the text: act on it, then on what the text says - the
-- two lines the bot waits on are anchored at the line's start and would miss it too.
scrye.addTrigger{ pattern = [[^(?:>\s*)+(\S.*)]], regex = true,
  run = function(rest)
    rest = tostring(rest or "")
    if enabled then trail("  prompt, run into: " .. rest:sub(1, 40)) end
    cs_on_prompt()
    local none = rest:match("^There is no (.+) here%.%s*$")
    if none then cs_no_mob(none)
    elseif rest:find("^You cannot go ") or rest:find("^You are unable to penetrate the wall that") then
      lost_refused() ; cs_blocked()
    end
  end }

-- Every command that goes to the MUD, whoever sent it. Observe-only, and now ONLY so
-- that "you walked out of a fight" can be told from "wimpy dragged you out" -- which
-- words a message and decides nothing. Directions alone are worth recording, and not
-- while the bot has a step of its own in flight: that one is already accounted for.
scrye.onCommand(function(text)
  local first = tostring(text or ""):match("^%s*(%S+)")
  if not first then return end
  first = first:lower()
  -- Following: a header you asked for yourself is the same room shown again, not an arrival.
  -- (Of the room, that is: 'look at corpse', which 3S Loot sends after every kill, shows no header.)
  if (first == "l" or first == "look" or first == "glance" or first == "gl")
     and not tostring(text):find("^%s*%S+%s+%S") then
    if F.on then F.looked = now
    elseif enabled then
      cs_flags.seq = cs_flags.seq + 1
      cs_flags.looks[#cs_flags.looks + 1] = { at = now, seq = cs_flags.seq }
    end
  end
  if DELTA[first] and not (plan and plan.awaiting) then
    -- The search walk's own step, seen coming back through here: already accounted for.
    if lost and lost.echo == SHORT_DIR[first] then lost.echo = nil ; return end
    last_typed = { dir = first, at = now }
    -- Lost and walking: the places that fit here, moved your way, are where to look next.
    if lost then lost_move(SHORT_DIR[first]) end
    leave_room()                               -- you are leaving this room
  end
end)

-- Room.Info is the arrival signal; Room.Contents is what is in the room when there is
-- anything. Nothing else is subscribed to.
scrye.onGmcp("Room.Info", on_room_info)
scrye.onGmcp("Room.Contents", on_room_contents)
-- Room.Map is the only one sent for EVERY move, so it is the backstop arrival signal.
scrye.onGmcp("Room.Map", on_room_map)

-- ---------- alias ----------
scrye.addAlias{ pattern = [[^cs(?:\s+(.*))?$]], regex = true,
  run = function(w1) cs_interface(w1) end }

-- ---------- timers ----------
-- When a hold ends, nothing else would start the walk again: no prompt is owed to us.
local function hold_tick()
  if hold_until == 0 or now < hold_until then return end
  hold_until = 0
  if not enabled then return end
  if lost then
    if obs_ready(obs) and not obs.reported then lost_check(true) end
    return
  end
  if paused or resting or fighting or in_combat() then return end
  if plan then cs_advance()
  elseif auto then cs_step() end
end

scrye.every(1, function() now = now + 1; cs_step_timeout(); cs_loop_tick(); hold_tick() end)   -- the clock (no os.time in Scrye)
scrye.every(5, cs_watchdog)

-- MUSHclient called OnPluginSaveState on world save/close; Scrye has no such hook, so
-- flush the 3 s debounce when the world goes away rather than losing the last edits.
scrye.onDisconnect(function()
  if dirty_timer then scrye.cancel(dirty_timer); dirty_timer = nil end
  save_state()
end)

-- The client's idle guard fired: nobody is at the keyboard. The MUSHclient deadman switch
-- did exactly this by reaching in from the area-bot plugin ("cs auto off"); now the client
-- owns the clock and simply tells us. Mapping state is kept, so 'cs auto on' picks it up.
scrye.onIdle(function()
  if auto then
    auto = false
    note("idle guard fired - auto off. 'cs auto on' when you are back.")
    -- the one notify aimed squarely at the phone: the guard firing MEANS you are away
    pnotify("Chaos sea: idle guard stopped the bot")
    cs_draw()
  end
end)

-- ---------- startup (was OnPluginInstall) ----------
load_state()
cs_draw()
publish_notify_state()
