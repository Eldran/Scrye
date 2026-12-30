#!/usr/bin/env python3
"""Make Map 3K and Farmer 3K from 3S Map and 3S Farmer.

    python3 tools/derive_3k.py            write src/Scrye.App/plugins/3k-map and 3k-farmer
    python3 tools/derive_3k.py --check    fail if they are not what this script would write

The two are never edited by hand. Each edit below is anchored on text of the 3S plugin and must
match exactly once, so a 3S change that moves an anchor stops the script instead of silently
dropping a 3K feature. The feed itself is translated by tools/3k_shim.lua.
"""
import json, re, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLUGINS = ROOT / "src/Scrye.App/plugins"
TOOLS = ROOT / "tools"
MAP_VERSION, FARMER_VERSION = "0.1.1", "0.2.2"


def read(p): return p.read_text(encoding="utf-8").replace("\r\n", "\n")


class Source:
    def __init__(self, path): self.path, self.s = path, read(path)

    def rep(self, old, new):
        n = self.s.count(old)
        if n != 1: sys.exit(f"{self.path}: anchor found {n} times, wanted 1:\n{old}")
        self.s = self.s.replace(old, new)

    def shim(self, title, extra=""):
        shim = read(TOOLS / "3k_shim.lua").replace("--@FARMER@\n", extra)
        self.s = f"-- {title}\n" + shim + self.s

    def rename(self, *pairs):
        for a, b in pairs: self.s = re.sub(a, b, self.s)


FARM_WORD = (r"\bfarm\b(?=[ :(][^\n]*|\|)", "farmk")
IDS = [(r"3s-map-gmcp", "3k-map"), (r"3s-farmer", "3k-farmer"),
       (r"3S Map \(GMCP\)", "Map 3K"), (r"3S Farmer", "Farmer 3K")]


def make_map():
    m = Source(PLUGINS / "3s-map-gmcp/main.lua")
    # -- the area: ours to keep, since the MUD does not say --
    m.rep('  local area  = tostring(r.area or "")\n  local exits = type(r.exits)',
          '  local area  = HL.area_for(num)\n  local exits = type(r.exits)')
    m.rep('-- ---------- the feed ----------\nlocal function on_room_info(json)', '''-- ---------- areas (3K) ----------
-- MIP names no area, but the MUD has a command that does (see 'rating' below). Until it has
-- answered, and where it does not: a known room keeps the area it has; a new room belongs to the area of the
-- room you walked in from. Not walked in (a teleport), or in through an exit marked as a border
-- ('mapg border <dir>'): "Unknown", until you name it ('mapg area <name>').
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
        note("the MUD does not answer 'rating', so areas are yours to name ('mapg area <name>')")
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
local function on_room_info(json)''')
    m.rep('  walk_arrived()        -- last, so \'here\' and the store are already correct\n', '''  -- The question goes out before the walker's next step, or it would be asked in the next room.
  -- A sweep fenced to an area waits for the answer: it is what says whether we are still inside.
  if HL.rate_ask() and exploring and explore_area then
    local w = walk
    HL.R.after = function() if w and walk == w then walk_arrived() end end
    return
  end
  walk_arrived()        -- last, so 'here' and the store are already correct
''')
    m.rep('  if walk and walk.custom_parts and (walk.custom_parts[word] or 0) > 0 then\n', '''  if word == "rating" then
    if HL.R.ask and HL.R.ask.ours and not HL.R.ask.sent then HL.R.ask.sent = true ; return end    -- ours going out
    if not HL.R.ask and here and rooms[here] and #moves == 0 then HL.rate_open(false) end
  end
  if walk and walk.custom_parts and (walk.custom_parts[word] or 0) > 0 then
''')
    # room number 0 (or none) is a room the MUD gives no identity: not mappable
    m.rep('  if held_by or sea then\n', '  if held_by or sea or num <= 0 then\n')
    # Walking is the only teacher here, so moves typed faster than the rooms arrive must teach too:
    # a move sent while another was on its way starts from wherever that one landed.
    m.rep('  local mv = table.remove(moves, 1)\n', '''  local mv = table.remove(moves, 1)
  if mv and mv.from == from and from ~= num then
    for _, q in ipairs(moves) do if q.from == from then q.from = num end end
  end
''')
    # and one that was refused must not be paired with the next arrival
    m.rep('scrye.addTrigger{ pattern = "^You cannot go ", regex = true, run = function()\n',
          'scrye.addTrigger{ pattern = "^You cannot go ", regex = true, run = function()\n  prune_moves() ; table.remove(moves, 1)\n')
    # a dark room lists no exits: keep the ones it is known to have, and let walking teach there
    m.rep('  local from = here\n  local prev = rooms[num]\n', '''  local from = here
  local prev = rooms[num]
  if prev and prev.exits and next(exits) == nil then for d, v in pairs(prev.exits) do exits[d] = v end end
''')
    # every first walk through an exit "learns" where it goes here; saying so each time is noise
    m.rep('''    if learned and from then
      note(string.format("  learned %d %s> %d - the server would not say where that went",
                         from, mv.dir, num))
    end
''', '')
    # -- ways back nobody has walked --
    m.rep('''local function link(r, dir)
''', '''-- Ways back (3K, asked for by Joakim 27 Dec 2026). The MUD never says where an exit leads, so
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
''')
    m.rep('''  if t and t ~= 0 then return t, "told" end
''', '''  if t and t ~= 0 then return t, "told" end
  if t == 0 and HL.assume then
    local b = HL.back_of(r, dir)
    if b then return b, "assumed" end
  end
''')
    m.rep('''    local dest = link(r, dir)
    if dest then out[#out + 1] = { dir = dir, to = dest } end
''', '''    local dest, how = link(r, dir)
    if dest then out[#out + 1] = { dir = dir, to = dest, guess = how == "assumed" or nil } end
''')
    m.rep('(how == "walked" and "*" or "")', '(how == "walked" and "*" or how == "assumed" and "?" or "")')
    m.rep('forget_adjacency = function() ', 'forget_adjacency = function() HL.back = nil ; ')
    m.rep('table.insert(steps, 1, { dir = p.dir, to = cur, custom = p.custom })',
          'table.insert(steps, 1, { dir = p.dir, to = cur, custom = p.custom, guess = p.guess })')
    m.rep('prev[e.to] = { from = at, dir = e.dir, custom = e.custom }',
          'prev[e.to] = { from = at, dir = e.dir, custom = e.custom, guess = e.guess }')
    # nothing follows a guess until it has landed
    m.rep('if HL.in_flight() > 0 and (nxt.custom or (last and last.custom)) then break end',
          'if HL.in_flight() > 0 and (nxt.custom or (last and (last.custom or last.guess))) then break end')
    m.rep('''-- Called from the feed once the arrival has been recorded, so 'here' is the
-- room we are actually in''', '''-- A step along a guessed way back went elsewhere, or nowhere. The map knows better now (the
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
-- room we are actually in''')
    m.rep('''  if not st.any and here ~= st.to then
''', '''  if st.guess and here ~= st.to then
    HL.guess_wrong(st, "it goes to " .. here .. " " .. name_of(here))
    return
  end
  if not st.any and here ~= st.to then
''')
    m.rep('''    local mid_fight = fighting
    walk_stop(string.format(
''', '''    local mid_fight = fighting
    if HL.guess_shut("nothing arrived in " .. WALK_WAIT .. "s") then return end
    walk_stop(string.format(
''')
    m.rep('''  elseif walk and walk.settling then return ''', '''  elseif HL.guess_shut("'You cannot go'") then return
  elseif walk and walk.settling then return ''')
    # what goes to the Farmer is what is known; a guess goes as "not known" (0), and it makes its own
    m.rep('if resolved[e.dir] ~= nil and (tonumber(resolved[e.dir]) or 0) == 0 then',
          'if not e.guess and resolved[e.dir] ~= nil and (tonumber(resolved[e.dir]) or 0) == 0 then')
    m.rep('''      for _, e in ipairs(neighbours(r)) do ex[e.dir] = e.to end
''', '''      for _, e in ipairs(neighbours(r)) do ex[e.dir] = not e.guess and e.to or 0 end
      for dir in pairs(r.exits or {}) do if not ex[dir] and HL.back_of(r, dir) then ex[dir] = 0 end end
''')
    m.rep('HL.fast = scrye.store.get("fast") ~= "0"\n', 'HL.assume = scrye.store.get("assume") ~= "0"\nHL.fast = scrye.store.get("fast") ~= "0"\n')
    # an area given by hand carries a counter, so two characters' maps agree on the newer name
    m.rep('  if type(r.note) == "string" and r.note ~= "" then room.note = r.note:sub(1, NT.MAX) end\n',
          '  if type(r.note) == "string" and r.note ~= "" then room.note = r.note:sub(1, NT.MAX) end\n'
          '  room.arev, room.rated, room.hand = tonumber(r.arev), r.rated or nil, r.hand or nil\n')
    m.rep('  if not mine.note and theirs.note then',
          '  if (theirs.arev or 0) > (mine.arev or 0) then\n'
          '    mine.area, mine.arev, mine.rated, mine.hand = theirs.area, theirs.arev, theirs.rated, theirs.hand ; changed = true\n  end\n'
          '  if not mine.note and theirs.note then')
    m.rep('                        note = r.note }\n  end\n  local names = {}',
          '                        note = r.note, arev = r.arev, rated = r.rated, hand = r.hand }\n  end\n  local names = {}')
    m.rep('''scrye.addAlias{
  pattern = "^mapg(''', '''-- 'mapg area [all] [<name>]': what area this room - or the whole map you stand on - is in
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
    if not HL.rate_ask() then note("the MUD's own name is asked for as you walk ('mapg rating' says whether that is on)") end
    return
  end
  if name == "" then
    note("this room is in '" .. area_of(rooms[here]) .. "'")
    note("  mapg area <name>      name it: rooms found walking on from here belong to it too")
    note("  mapg area all <name>  name every room of the map you stand on, up to its borders")
    note("  mapg area auto        back to the MUD's own name for it")
    note("  mapg border <dir>     the area ends at this exit")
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

-- 'mapg rating [on|off]': whether the map asks the MUD for the area's name
function HL.rating_cmd(rest)
  local R = HL.R
  rest = rest:lower()
  if rest == "on" or rest == "off" then
    R.on = rest == "on" ; scrye.store.set("rating", R.on and "1" or "0")
    if R.on then R.dead, R.misses, R.none = false, 0, {} end
  end
  note(R.on and "area names: asked of the MUD, 'rating' once in every room (hidden)" .. (R.dead and " - but it does not answer" or "")
             or "area names: yours to give ('mapg area <name>') - 'mapg rating on' asks the MUD")
  if R.on then HL.rate_ask() end
end

-- 'mapg assume [on|off]': whether an unwalked exit back along a walked one is taken to lead back
function HL.assume_cmd(rest)
  rest = rest:lower()
  if rest == "on" or rest == "off" then
    HL.assume = rest == "on" ; scrye.store.set("assume", HL.assume and "1" or "0")
    forget_adjacency() ; draw()
  end
  note(HL.assume and "ways back: assumed - north in means south out, until it is walked ('?' after its number in the room lines)"
                  or "ways back: only the ones you have walked - an explore tries every one of them")
end

-- 'mapg border <dir> [off]': the area you stand in ends at this exit
function HL.border_cmd(rest)
  local r = here and rooms[here]
  if not r then note("we are not anywhere yet - walk one room first") return end
  local dir, off = rest:lower():match("^(%S+)%s*(%S*)$")
  if not dir or (off ~= "" and off ~= "off") then
    note("mapg border <dir> [off]   this area ends at that exit: 'explore area' does not take it, and a new room behind it is not in the area")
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
  pattern = "^mapg(''')
    m.rep('    elseif verb == "areas" then areas()\n',
          '    elseif verb == "areas" then areas()\n    elseif verb == "area" then HL.area_cmd(rest)\n'
          '    elseif verb == "rating" then HL.rating_cmd(rest)\n'
          '    elseif verb == "assume" then HL.assume_cmd(rest)\n'
          '    elseif verb == "border" then HL.border_cmd(rest)\n')
    m.rep('      note("mapg areas        rooms grouped by area")\n',
          '      note("mapg areas        rooms grouped by area")\n'
          '      note("mapg area [all] <name>  name the area this room (or this whole map) is in yourself; mapg area auto: the MUD\'s name")\n'
          '      note("mapg rating on|off  ask the MUD for area names (once in every room, hidden)")\n'
          '      note("mapg assume on|off  take an unwalked exit back the way you came to lead back (on)")\n'
          '      note("mapg border <dir> [off] the area ends at this exit")\n')
    m.rep('  if #menu == 0 then return end\n  return menu\nend\n\nlocal function row_go', '''  if #menu == 0 then return end
  if num == here then
    for _, dir in ipairs(sorted_dirs(r.exits or {})) do
      local on = r.edge and r.edge[dir]
      menu[#menu + 1] = { (on and "Not a border: " or "Area ends at: ") .. dir, "mapg border " .. dir .. (on and " off" or "") }
    end
  end
  return menu
end

local function row_go''')
    m.rep('      { type = "label", bind = P .. "explore", color = "accent" },\n',
          '      { type = "input", text = "area", bind = P .. "areabox",\n'
          '        onSubmit = function(text) HL.area_cmd((tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""))) end },\n'
          '      { type = "label", bind = P .. "explore", color = "accent" },\n')
    m.rep('    if drawing then scrye.setState(P .. "explore", explore_line()) end\n',
          '    if drawing then scrye.setState(P .. "explore", explore_line()) end\n'
          '    if drawing then scrye.setState(P .. "areabox", here and rooms[here] and area_of(rooms[here]) or "") end\n')
    # an area with no borders marked has no end: a sweep of one stops by itself
    m.rep('  explore_area = fenced and area_of(rooms[here]) or nil\n', '''  -- which area is this? The answer first, where the room has not been asked about yet
  if fenced and HL.rate_ask() then
    HL.R.after = function() explore_start(fenced, budget) end
    return
  end
  explore_area = fenced and area_of(rooms[here]) or nil
''')
    m.rep('HL.fast = scrye.store.get("fast") ~= "0"\n', 'HL.fast = scrye.store.get("fast") ~= "0"\nHL.R.on = scrye.store.get("rating") ~= "0"\n')
    m.rep('  explore_budget = budget or 0\n', '''  explore_budget = budget or 0
  if fenced and not budget and (not HL.R.seen or explore_area == "Unknown") then
    explore_budget = HL.AREA_CAP
    note(HL.R.seen and "town and the realms go on and on, up to the doors of the areas."
      or "the MUD does not say where an area ends: mark its ways out with 'mapg border <dir>'.")
    note("  Stopping after " .. HL.AREA_CAP .. " new rooms - 'mapg explore area <n>' for another number")
  end
''')
    m.rep("""    note("this area is 'Unknown' - the label every connective realm on the MUD carries, so the")
    note("  fence may hold hundreds of corridor rooms. Sweeping it anyway; 'mapg stop' when you have enough")
""", """    note("this is no area: town, or a realm between areas ('mapg area <name>' if you want to call it one)")
""")
    # -- what the texts say about the feed --
    m.rep('  note("no Room.Info in " .. QUIET_SECS .. "s. This plugin needs GMCP and does nothing without it.")\n'
          "  note(\"  '.gmcp' says whether it was negotiated and what has arrived.\")\n"
          "  note(\"  Room packages are sent when you ENTER a room - 'look' does not resend them,\")\n",
          '  note("no room number in " .. QUIET_SECS .. "s. This plugin is for 3Kingdoms and needs MIP (BAH frames).")\n'
          "  note(\"  '.mip fields' lists the frames that have arrived. On 3Scapes, use 3S Map instead.\")\n"
          '  note("  A room is named when you ENTER it,")\n')
    m.rep("nothing has arrived. '.gmcp' will say whether GMCP is negotiated at all.",
          "nothing has arrived. '.mip fields' lists the MIP frames that have.")
    m.rep('%d Room.Info message(s)', '%d room frame(s)')
    # a 3Scapes map must not import here, nor one from here there: the numbers mean other rooms
    m.rep('local EXPORT_FORMAT = "scrye-map"', 'local EXPORT_FORMAT = "scrye-map-3k"')
    m.shim("Map 3K - 3S Map for 3Kingdoms.")
    m.rename((r"\bmapg\b", "mapk"), *IDS, (r'"farm room', '"farmk room'), (r"'farm room'", "'farmk room'"),
             (r"3s-map-%s", "3k-map-%s"))
    return m.s


def make_farmer():
    f = Source(PLUGINS / "3s-farmer/main.lua")
    # 3Kingdoms' party list has not been seen: nothing is sent for it
    f.rep('local MEM = { cmd = "members",', 'local MEM = { cmd = "",')
    # the word the MUD knows a mob by goes first
    f.rep('  if head then take(head); take(tail) else take(n) end\n',
          '  if scrye.k3.key[name] then take(scrye.k3.key[name]:lower()) end\n'
          '  if head then take(head); take(tail) else take(n) end\n')
    f.rep('    if roster_key(name) == key then\n',
          '    if roster_key(name) == key or roster_key(scrye.k3.key[name]) == key then\n')
    # contents of a room the map did not report (held, unnumbered) are not this room's
    f.rep('  if not ok or type(info) ~= "table" then return end\n  B.seen = true\n',
          '  if not ok or type(info) ~= "table" then return end\n'
          '  if tonumber(info.num) ~= here then return end\n  B.seen = true\n')
    # XP is rounded: a run's gain and a rate, never one fight's worth
    f.rep('  if active and not was and XP.seen then XP.fight0 = XP.xp end   -- a fight\'s XP counts from here\n', '')
    f.rep('  local base = XP.fight0\n  if XP.seen and base then\n', '  local base = nil      -- 3K: XP.fight0 is never set\n  if XP.seen and base then\n')
    f.rep('  local parts = { big(XP.per_hour) .. "/h", "+" .. big(XP.gain30) .. " in 30m" }\n', '''  local parts = { XP.per_hour > 0 and ("~" .. big(XP.per_hour) .. "/h") or "rate after 10m", "~+" .. big(XP.gain30) .. " in 30m" }
  local lv = scrye.k3.xp
  if lv and tonumber(lv.next) and tonumber(lv.start) and lv.next > lv.start then
    -- start and next are what the levels cost, and the total is all you have: a level 17 with
    -- 482,615,152 XP and costs of 47,000 and 67,000 (Keyser, 26 Dec 2026) is not at 2,412,840%
    local level, pct = math.floor(tonumber(lv.level) or 0), math.floor((lv.xp - lv.start) * 100 / (lv.next - lv.start))
    parts[#parts + 1] = pct >= 100 and string.format("level %d, enough for the next", level)
      or string.format("level %d, %d%%", level, math.max(0, pct))
  end
''')
    f.rep('parts[#parts + 1] = "run +" .. big(r)', 'parts[#parts + 1] = "run ~+" .. big(r)')
    f.rep('        e.xp and big(e.xp) or "-")\n    end\n    local others', '        "")\n    end\n    local others')
    f.rep('columns = { "Mob", "Kills", "Avg", "XP" }', 'columns = { "Mob", "Kills", "Avg", "" }')
    f.rep('string.format("  %-30s %4d kill(s)  avg fight %-5s  last %s XP", name, e.kills,\n'
          '              timed > 0 and ((e.secs // timed) .. "s") or "-", e.xp and big(e.xp) or "-"))',
          'string.format("  %-30s %4d kill(s)  avg fight %-5s", name, e.kills,\n'
          '              timed > 0 and ((e.secs // timed) .. "s") or "-"))')
    # an unnamed area is one you have not named, and that is what there is to do about it
    how = """    note("this room is in no named area - town and the realms are not - and an area is what a patrol stays inside.")
    note("  Walk into one: the map takes its name from the MUD's 'rating'. For a place without a name:")
    note("  mapg border <dir> at each way out, then mapg area all <name> inside")
"""
    f.rep("""    note("'" .. (area == "" and "?" or area) .. "' is not one place - it is every stretch of")
    note("  connective realm on the MUD. Walk into a named area and read that.")
""", how)
    f.rep("""    note("refusing to lock to '" .. (area == "" and "?" or area) .. "' - that is not one place,")
    note("  it is every stretch of connective realm on the MUD. Farm a named area.")
""", how)
    f.rep('no Char.XP from the server yet', 'no XP from the MUD yet')
    f.rep('neither Char.Vitals nor MIP.', 'no MIP vitals.')
    f.rep('scrye.print("[farm] "', 'scrye.print("[farmk] "')
    f.rep('kills <n>   farm areas in turn', 'kills <n>   patrol areas in turn')
    f.shim("Farmer 3K - 3S Farmer for 3Kingdoms.", read(TOOLS / "3k_shim_farmer.lua"))
    f.rename(*IDS, FARM_WORD, (r"\^farm\(", "^farmk("), (r"\bmapg\b", "mapk"))
    return f.s


def manifest(src, **over):
    d = json.loads(read(PLUGINS / src / "plugin.json"))
    d.update(over)
    d["feeds"] = ["mip"]
    if d["id"] == "3k-map": d["permissions"] += ["output.read", "output.modify"]     # 'rating', read and hidden
    d["requires"] = {"scryeApi": ">=1.29 <2.0"}
    return json.dumps(d, indent=2, ensure_ascii=False) + "\n"


OUT = {
    "3k-map/main.lua": make_map(),
    "3k-map/plugin.json": manifest("3s-map-gmcp", id="3k-map", name="Map 3K", version=MAP_VERSION, description=(
        "3S Map for 3Kingdoms: the automapper on the room numbers 3Kingdoms' MIP sends (BAH). Alias 'mapk', and the "
        "same commands and panel as 3S Map ('mapk help'). Two things differ because MIP says less than 3Scapes' GMCP. "
        "It never says where an exit leads, so a link is known once you have walked it, and the way straight back is "
        "assumed until you do ('mapk assume off' stops that). And it names "
        "no area, so the map asks: it sends 'rating' once in every room, takes the area's name from the answer and hides "
        "it ('mapk rating off' stops that). 'mapk area <name>' names an area yourself, 'mapk area all <name>' the whole map "
        "you stand on up to its borders, 'mapk border <dir>' marks an exit the area ends at. The map is kept apart from 3S Map's. For 3Scapes, use 3S Map.")),
    "3k-farmer/main.lua": make_farmer(),
    "3k-farmer/plugin.json": manifest("3s-farmer", id="3k-farmer", name="Farmer 3K", version=FARMER_VERSION, description=(
        "3S Farmer for 3Kingdoms: patrols the explored rooms of the area you stand in and fights what stands there. "
        "Needs Map 3K, which gives it the rooms and the area. Alias 'farmk', and the same commands and panel as 3S Farmer "
        "('farmk help'). What a room holds comes from MIP's HAA frames, which it turns on when you log in, or from the "
        "=M= and =P= display markers when there are none. XP is the MUD's rounded figure: a rate and the run's gain, "
        "nothing per kill. There is no line-of-sight map on 3Kingdoms, so it walks to the room it has not seen for the "
        "longest. For 3Scapes, use 3S Farmer.")),
}

if __name__ == "__main__":
    stale = []
    for rel, text in OUT.items():
        p = PLUGINS / rel
        if "--check" in sys.argv:
            if not p.exists() or read(p) != text: stale.append(rel)
        else:
            p.parent.mkdir(exist_ok=True)
            p.write_text(text, encoding="utf-8", newline="\n")
    if stale: sys.exit("not what tools/derive_3k.py writes (run it): " + ", ".join(stale))
