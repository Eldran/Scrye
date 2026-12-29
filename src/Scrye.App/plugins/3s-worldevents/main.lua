-- 3S World Events -- 3Scapes' world events, off the WorldEvent.* GMCP packages.
--
-- What is known (the first message kept whole came 28 Dec 2026):
--   WorldEvent.Announce   { "full": 1, "theme": "ancient_tomb", "realm": "fantasy",
--                           "difficulty": "easy", "lines": [
--                             "A @mystical gateway@white: reveals the entrance to an ancient burial chamber!",
--                             ... one whole sentence each, not wrapped as on screen ] }
--                         Since 29 Dec 2026 also "region": "Plains", where to look for the way in.
--                         The '@' and '@white:' are the game's colour codes: on screen the words
--                         between them, and the realm's name, were cyan. See COLOURS below.
--   WorldEvent.Status     sent to a player inside an event, from the moment of stepping in:
--                           { "full": 1, "inside": 1, "type": "dungeon", "theme": "elven_ruins",
--                             "difficulty": "easy", "depth": 2, "modifiers": [ "no_escape" ],
--                             "enemies": 59, "remaining": 20892 }
--                         then { "remaining": 20700, "enemies": 57 } every five minutes.
--                         `remaining` is seconds; an opened chest added an hour. `depth` is the
--                         number of floors. After the boss: { "remaining": -1 }, and once you are
--                         put out of it { "full": 1, "inside": 0 }.
-- An event nobody has stepped into says nothing about when it ends, so the list gives an
-- event's age and never claims it is still on.
--
-- Every message is kept as it came ('wev raw'), so the next event answers what these could not.

local P = "plugin." .. scrye.id .. "."
local BOOK = scrye.shared or scrye.store     -- the events: true for every character on the MUD
local MINE = scrye.store                     -- the switches and raw messages: this character's

local KEEP_EVENTS = 50        -- events in the list
local KEEP_RAW = 60           -- messages as they came
local SAME_WITHIN = 120       -- s: the same announcement again inside this is another character's

local REALM_COLOUR = { chaos = "#E0605A", fantasy = "#B48CF0", science = "#5FA8F5" }  -- 3S Crafting's

-- ---------------------------------------------------------------- helpers
local function S(x) return x == nil and "" or tostring(x) end
local function esc(s) return (S(s):gsub("@", "@@")) end
local function trim(s) return (S(s):gsub("^%s+", ""):gsub("%s+$", "")) end
local function say(s) scrye.print("@{#D9A441,bold}[world event]@{} " .. s) end
-- one line of plain text: no colour codes, tabs or breaks (a tab would split a panel row)
local function clean(s) return trim(S(s):gsub("\27%[[%d;]*%a", ""):gsub("%c", " ")) end
local function words(s)
  s = clean(s):gsub("_", " ")
  return (s:gsub("^%l", string.upper))
end
-- COLOURS. "@mystical gateway@white: reveals": '@' (or '@red:', if they name one) starts a
-- coloured stretch and '@white:' goes back to plain. An '@' in a line without a code is just an
-- '@'. The codes are read when a line is shown, not when it is kept, so events listed by 0.1.0
-- come out right too. paint = nil gives the plain words; a colour gives panel markup.
local function text(l, paint)
  l = S(l)
  if not l:find("@%a+:") then return paint and esc(l) or l end
  l = l:gsub("@white:", "\1"):gsub("@%a+:", "\2"):gsub("@(%S)", "\2%1")
  if not paint then return (l:gsub("[\1\2]", "")) end
  local open = false
  l = esc(l):gsub("[\1\2]", function(c)
    local out = open and "@{}" or ""
    open = c == "\2"
    return out .. (open and "@{" .. paint .. "}" or "")
  end)
  return l .. (open and "@{}" or "")
end
local function plural(n, what) return n .. " " .. what .. (n == 1 and "" or "s") end

local function ago(t)
  local s = math.max(0, os.time() - t)
  if s < 60 then return "just now" end
  if s < 3600 then return math.floor(s / 60) .. " min ago" end
  if s < 86400 then return string.format("%d h %02d min ago", s // 3600, s % 3600 // 60) end
  return plural(s // 86400, "day") .. " ago"
end
local function clock(t)
  if os.date("%Y%m%d", t) == os.date("%Y%m%d") then return os.date("%H:%M", t) end
  return os.date("%Y-%m-%d %H:%M", t)
end

local function decode(v) return v ~= nil and v ~= "" and scrye.json.decode(v) or nil end

-- -------------------------------------------------------------- settings
local notify_on = MINE.get("notify") ~= "0"
local sound_on = MINE.get("sound") ~= "0"

-- the plugin.<id>.notify convention: a switch for each in the Companion panel
local function publish_switches()
  scrye.setState(P .. "notify", table.concat({
    "World events\ta new event is announced\t" .. (notify_on and "on" or "off")
      .. "\twev notify " .. (notify_on and "off" or "on"),
    "Sound\tthe PC beep - the phone buzz is unaffected\t" .. (sound_on and "on" or "off")
      .. "\twev sound " .. (sound_on and "off" or "on"),
  }, "\n"))
end

-- ----------------------------------------------------------- the messages
local raw = decode(MINE.get("raw")) or {}
if type(raw) ~= "table" then raw = {} end
local raw_pending = false

local function save_raw()
  raw_pending = false
  MINE.set("raw", scrye.json.encode(raw))
end
-- Status may come every round for all anyone knows, so writes are gathered ten seconds
local function keep_raw(pkg, json)
  raw[#raw + 1] = { t = os.time(), pkg = pkg, json = json }
  while #raw > KEEP_RAW do
    -- the oldest Status goes before any announcement: those are rare, and the point
    local at = 1
    for i, m in ipairs(raw) do if m.pkg ~= "WorldEvent.Announce" then at = i break end end
    table.remove(raw, at)
  end
  if not raw_pending then raw_pending = true; scrye.after(10, save_raw) end
end

-- ------------------------------------------------------------- the events
-- newest first: { t, theme, realm, region, difficulty, lines = {...}, late }
-- late = heard from the replay a plugin gets when it loads, so the time is only "by then"
local function events()
  local e = decode(BOOK.get("events"))
  return type(e) == "table" and e or {}
end
local function save_events(e)
  while #e > KEEP_EVENTS do e[#e] = nil end
  BOOK.set("events", scrye.json.encode(e))
end

local function read_event(d)
  local e = { theme = clean(d.theme), realm = clean(d.realm), region = clean(d.region), difficulty = clean(d.difficulty), lines = {} }
  local list = type(d.lines) == "table" and d.lines or { d.lines }
  for _, l in ipairs(list) do
    l = clean(l)
    -- the notice's own heading, and the two lines the fields already say
    local low = l:lower()
    if l ~= "" and not low:find("^%[world event") and not low:find("^difficulty:%s") and not low:find("^realm:%s") then
      e.lines[#e.lines + 1] = l
    end
  end
  return e
end
local function key(e)
  return table.concat({ S(e.theme), S(e.realm), S(e.difficulty), table.concat(e.lines or {}, "\n") }, "\n"):lower()
end
-- the same announcement; one kept before the region was sent, or by 0.2.0, has none
local function same_event(a, b)
  local ra, rb = S(a.region):lower(), S(b.region):lower()
  return key(a) == key(b) and (ra == rb or ra == "" or rb == "")
end
local function title(e)
  if S(e.theme) ~= "" then return words(e.theme) end
  return "World event"
end
local function facts(e)
  local f = {}
  if S(e.realm) ~= "" then f[#f + 1] = words(e.realm) end
  if S(e.region) ~= "" then f[#f + 1] = words(e.region) end
  if S(e.difficulty) ~= "" then f[#f + 1] = words(e.difficulty) end
  return table.concat(f, ", ")
end
local function when(e) return (e.late and "before " or "") .. clock(e.t) end

-- --------------------------------------------------------------- the map
-- The dungeon's rooms share one number (but the room with the pattern has its own) and its exits
-- lead to "0", so a room is known by
-- its name and exits, and its place by dead reckoning: the direction typed, one square on.
-- (Goran's walk of 28 Dec 2026: 339 arrivals, 57 rooms, not one contradiction, every exit
-- with a way back.) Nothing is ever sent. What can go wrong with counting steps, and what
-- answers it:
--   a step refused or lost   ("You cannot go south.") an arrival only answers a step that FITS:
--                            the room left has that exit, the room reached has the way back,
--                            and the square is new or holds this very room - otherwise the
--                            next step is tried, so a step nothing answered shifts nothing
--   'look'                   queued like a step, so the room shown again is not an arrival
--   moved by something else  a neighbour that matches, or the one room on the floor that does
--   none of it               LOST: nothing is drawn until a room the map knows turns up
--
-- THE CHART. One room of a floor has "Swirling patterns of energy" on its walls, and 'study
-- patterns' there prints the whole floor (28 Dec 2026, floor 2 of a dungeon):
--     Legend: [E] Entrance  [B] Boss  [T] Treasure  [P] Puzzle
--             [M] Map  [S] Stairs  [.] Room  [X] You
--     --- Level 2 ---
--                       [.]
--                    [.][.][.][.]
--     ...             a cell is three characters, a row one square south of the last
-- It has no exits, but it has [X], so it can be laid over the rooms walked. It is taken only
-- where every room walked, and the square behind every one of their exits, is on it.
local map_draw                -- below, with the page
local STEP = { n = { 0, -1 }, s = { 0, 1 }, e = { 1, 0 }, w = { -1, 0 },
               ne = { 1, -1 }, nw = { -1, -1 }, se = { 1, 1 }, sw = { -1, 1 } }
local BACK = { n = "s", s = "n", e = "w", w = "e", ne = "sw", sw = "ne", nw = "se", se = "nw", u = "d", d = "u" }
local WORD = { north = "n", south = "s", east = "e", west = "w", northeast = "ne", northwest = "nw",
               southeast = "se", southwest = "sw", up = "u", down = "d", l = "look", look = "look" }
for d in pairs(BACK) do WORD[d] = d end
local STALE = 20              -- s: a step nothing has answered by now is not going to be

local M = decode(MINE.get("map"))
if type(M) ~= "table" or type(M.rooms) ~= "table" then M = { rooms = {} } end
if type(M.charts) ~= "table" then M.charts = {} end     -- "floor" -> { v = visit, cells = { { x, y, letter } } }
M.visit = tonumber(M.visit) or 0        -- counts the times stepped in; a room carries its last
local chart = {}              -- "floor|x|y" -> the studied chart's letter
local grid = {}               -- "floor|x|y" -> room { l, x, y, n = name, e = "e,n,s", v = visit }
local here = nil              -- the room we stand in, when we know
local seen = nil              -- the last arrival { l, n, e }, known place or not
local inside, lost = false, false
local outside = false         -- the last room was an ordinary one: the next is a stepping in
local steps = {}              -- { d, t }: directions sent and not answered yet
local holding = false         -- 3S Map told to look away
local map_pending = false

local function at(l, x, y) return grid[l .. "|" .. x .. "|" .. y] end
local function index()
  grid, chart = {}, {}
  for _, r in ipairs(M.rooms) do grid[r.l .. "|" .. r.x .. "|" .. r.y] = r end
  for l, c in pairs(M.charts) do
    for _, q in ipairs(c.cells) do chart[l .. "|" .. q[1] .. "|" .. q[2]] = q[3] end
  end
end
index()
local function charted(l, x, y) return chart[l .. "|" .. x .. "|" .. y] end
-- nothing of the dungeon we had is true of this one
local function clear_map() M.rooms, M.charts, M.sig, M.ends, M.done = {}, {}, nil, nil, nil; index() end
local function save_map() map_pending = false; MINE.set("map", scrye.json.encode(M)) end
local function map_changed()
  if not map_pending then map_pending = true; scrye.after(5, function() if map_pending then save_map() end end) end
end
local function has(r, d) return ("," .. r.e .. ","):find("," .. d .. ",", 1, true) ~= nil end
local function same(a, b) return a.n == b.n and a.e == b.e and a.l == b.l end
local function next_to(r, d) return r.x + STEP[d][1], r.y + STEP[d][2] end

local function hold(on)
  if on == holding then return end
  holding = on
  scrye.emit("map.hold", scrye.json.encode({ on = on }))
end

-- only what this visit has walked: the rest belongs to another dungeon
local function forget_old()
  local keep = {}
  for _, r in ipairs(M.rooms) do if r.v == M.visit then keep[#keep + 1] = r end end
  M.rooms = keep
  for l, c in pairs(M.charts) do if c.v ~= M.visit then M.charts[l] = nil end end
  index()
end

local function stand(l, x, y, a)
  local r = at(l, x, y)
  if not r then
    r = { l = l, x = x, y = y, n = a.n, e = a.e }
    M.rooms[#M.rooms + 1] = r
    grid[l .. "|" .. x .. "|" .. y] = r
  end
  r.v = M.visit
  here, lost = r, false
  map_changed()
end

-- the only room on its floor that looks like this one; and whether the floor has any
local function find(a)
  local hit, n, any = nil, 0, false
  for _, r in ipairs(M.rooms) do
    if r.l == a.l then
      any = true
      if same(r, a) then hit = r; n = n + 1 end
    end
  end
  return n == 1 and hit or nil, any
end

-- does this step explain that arrival? 'clash' when all fits but the square holds another room
local function try(d, a)
  if d == "look" then
    if same(here, a) then return "stay" end
    return nil
  end
  if not has(here, d) then return nil end
  if not STEP[d] then
    return a.l == here.l + (d == "d" and 1 or -1) and "floor" or nil
  end
  if a.l ~= here.l or not has(a, BACK[d]) then return nil end
  local x, y = next_to(here, d)
  if M.charts[tostring(a.l)] and not charted(a.l, x, y) then return nil end    -- no room there
  local r = at(a.l, x, y)
  if r and not same(r, a) then return "clash", x, y end
  return "step", x, y
end

local function other_floor(a)
  local r, any = find(a)
  if r then stand(r.l, r.x, r.y, a)
  elseif not any then stand(a.l, 0, 0, a)      -- the first room seen of a floor is its middle
  else here, lost = nil, true end
end

local function arrive(a)
  local now = os.time()
  while steps[1] and now - steps[1].t > STALE do table.remove(steps, 1) end
  if outside then
    M.visit = M.visit + 1
    steps, here = {}, nil
    if M.done or M.ends and now > M.ends + 60 then clear_map() end
  end
  local was_outside = outside
  outside, inside, seen = false, true, a

  if not here then
    local r, any = find(a)
    if r then stand(r.l, r.x, r.y, a)
    elseif #M.rooms == 0 or not any and not was_outside then stand(a.l, 0, 0, a)
    elseif was_outside or has(a, "portal") then     -- an entrance we do not know: a new dungeon
      clear_map()
      stand(a.l, 0, 0, a)
    else lost = true end
    steps = {}
    return
  end

  -- the first step that leads to this very room on the map, or else the first that could lead
  -- to a new one: with a lost step in the queue, both may fit, and names hardly ever repeat
  local clash, hit
  for i, s in ipairs(steps) do
    local how, x, y = try(s.d, a)
    if how == "clash" then clash = clash or { i = i, x = x, y = y }
    elseif how then
      local known = how ~= "step" or at(a.l, x, y) ~= nil
      if known or not hit then hit = { i = i, how = how, x = x, y = y } end
      if known then break end
    end
  end
  if hit then
    for _ = 1, hit.i do table.remove(steps, 1) end
    if hit.how == "step" then stand(a.l, hit.x, hit.y, a)
    elseif hit.how == "floor" then other_floor(a) end
    return
  end
  if a.l ~= here.l then steps = {}; other_floor(a); return end
  -- the map is from an earlier visit and this square was not walked in this one: another
  -- dungeon behind the same sort of entrance
  if clash and at(a.l, clash.x, clash.y).v ~= M.visit then
    for _ = 1, clash.i do table.remove(steps, 1) end
    forget_old()
    stand(a.l, clash.x, clash.y, a)
    return
  end
  if same(here, a) then return end              -- shown again
  -- moved without a word from us (following someone): a neighbour, known or the only one possible
  local known, open = {}, {}
  for d in pairs(STEP) do
    local how, x, y = try(d, a)
    if how == "step" then
      local t = at(a.l, x, y) and known or open
      t[#t + 1] = { x, y }
    end
  end
  local go = #known == 1 and known[1] or #known == 0 and #open == 1 and not clash and open[1] or nil
  steps = {}
  if go then stand(a.l, go[1], go[2], a); return end
  local r = find(a)
  if r then stand(r.l, r.x, r.y, a) else here, lost = nil, true end
end

scrye.onCommand(function(typed)
  if not inside then return end
  local d = WORD[trim(typed):lower()]
  if d then steps[#steps + 1] = { d = d, t = os.time() } end
end)

-- 'study patterns': the rows as they print, and when they stop, the chart
local studied = nil           -- { l = floor, rows = {} } while one is printing
local function read_chart()
  local got = studied
  studied = nil
  local cells, on, you = {}, {}, nil
  for row, line in ipairs(got.rows) do
    for col, ch in line:gmatch("()%[([A-Z.])%]") do
      local q = { (col - 1) // 3, row - 1, ch }
      cells[#cells + 1] = q
      on[q[1] .. "|" .. q[2]] = true
      if ch == "X" then you = q; q[3] = "M" end          -- you stand where the patterns are
    end
  end
  if not you or not seen or seen.l ~= got.l then return end
  local walked = {}
  for _, r in ipairs(M.rooms) do if r.l == got.l then walked[#walked + 1] = r end end
  -- laid so that chart square (0, 0) is ours (dx, dy): is every room and every way out on it?
  local function fits(dx, dy)
    for _, r in ipairs(walked) do
      if not on[(r.x - dx) .. "|" .. (r.y - dy)] then return false end
      for d in pairs(STEP) do
        if has(r, d) then
          local x, y = next_to(r, d)
          if not on[(x - dx) .. "|" .. (y - dy)] then return false end
        end
      end
    end
    return true
  end
  local dx, dy
  if here and fits(here.x - you[1], here.y - you[2]) then dx, dy = here.x - you[1], here.y - you[2]
  elseif #walked > 0 then
    -- lost, or not where we thought: the one way it can lie over what was walked
    local ways = 0
    for _, q in ipairs(cells) do
      local ox, oy = walked[1].x - q[1], walked[1].y - q[2]
      local r = fits(ox, oy) and at(got.l, you[1] + ox, you[2] + oy)
      if r ~= false and (r == nil or same(r, seen)) then dx, dy, ways = ox, oy, ways + 1 end
    end
    if ways ~= 1 then dx = nil end
  else dx, dy = 0, 0 end
  if not dx then
    say("the pattern does not fit the rooms walked on this floor, so it is not used - 'wev map new' and study it again to go by the pattern")
    return
  end
  for _, q in ipairs(cells) do q[1], q[2] = q[1] + dx, q[2] + dy end
  M.charts[tostring(got.l)] = { v = M.visit, cells = cells }
  index()
  steps = {}
  stand(got.l, you[1], you[2], seen)
  map_draw()
end
scrye.addTrigger{ pattern = [[^--- Level (\d+) ---]], regex = true, run = function(floor)
  if not inside then return end
  studied = { l = tonumber(floor), rows = {} }
  scrye.after(0.5, function() if studied then read_chart() end end)
end }
scrye.addTrigger{ pattern = [[^((?: *\[[A-Z.]\])+)\s*$]], regex = true, run = function(row)
  if studied then studied.rows[#studied.rows + 1] = row end
end }

scrye.onGmcp("Room.Info", function(json)
  local d = scrye.json.decode(json)
  if type(d) ~= "table" or type(d.exits) ~= "table" then return end
  local name, floor = S(d.name):match("^(.-) %- Level (%d+)$")
  local list = {}
  if S(d.area) ~= "" and d.area ~= "Unknown" then name = nil end    -- a real room of that name
  for k in pairs(d.exits) do list[#list + 1] = tostring(k) end
  if not name then
    if inside then inside, here, lost, steps = false, nil, false, {}; map_draw() end
    outside = true
    hold(false)
    return
  end
  hold(true)
  table.sort(list)
  arrive({ l = tonumber(floor), n = clean(name), e = table.concat(list, ",") })
  map_draw()
end)

-- the room that has the pattern: its letter before the pattern is read, and a word about it
scrye.onGmcp("Room.Contents", function(json)
  if not here then return end
  local d = scrye.json.decode(json)
  for _, i in ipairs(type(d) == "table" and type(d.items) == "table" and d.items or {}) do
    if type(i) == "table" and S(i.name):find("^Swirling patterns of energy") and not here.m then
      here.m = 1
      map_changed()
      map_draw()
    end
  end
end)

-- --------------------------------------------------------------- the page
local status = {}
local open_t = nil            -- the time of the past event whose text is open

local function flat(t, prefix, out)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    if type(a) == "number" and type(b) == "number" then return a < b end
    return tostring(a) < tostring(b)
  end)
  for _, k in ipairs(keys) do
    local v, name = t[k], prefix .. (type(k) == "number" and "#" .. k or tostring(k))
    if type(v) == "table" then flat(v, name .. ".", out)
    else out[#out + 1] = esc(clean(name)) .. "\t" .. esc(clean(v)) end
  end
  return out
end

local function colour(e) return REALM_COLOUR[S(e.realm):lower()] end
local function badge(e) return esc(words(e.realm)) .. "\t" .. (colour(e) or "dim") end

local function draw()
  local all = events()
  local now = all[1]
  local out = {}
  if now then
    out[1] = esc(title(now)) .. "\t" .. (now.late and "" or esc(ago(now.t))) .. "\t" .. badge(now)
    for _, l in ipairs(now.lines or {}) do out[#out + 1] = "| " .. text(l, colour(now) or "info") end
    local facts_row = {}
    if S(now.region) ~= "" then facts_row[1] = "Region\t" .. esc(words(now.region)) end
    if S(now.difficulty) ~= "" then facts_row[#facts_row + 1] = "Difficulty\t" .. esc(words(now.difficulty)) end
    facts_row[#facts_row + 1] = "Announced\t" .. esc(when(now))
    scrye.setState(P .. "facts", table.concat(facts_row, "\n"))
    scrye.setState(P .. "note", "")
  else
    scrye.setState(P .. "facts", "")
    scrye.setState(P .. "note", "@{dim}No world event heard yet. One shows here the moment the game announces it.@{}")
  end
  scrye.setState(P .. "now", table.concat(out, "\n"))

  local past = {}
  for i = 2, #all do
    local e = all[i]
    past[#past + 1] = "@{click=wev show " .. i .. "}" .. esc(title(e)) .. "@{}\t"
      .. esc(when(e) .. (S(e.region) ~= "" and ", " .. words(e.region) or "") .. (S(e.difficulty) ~= "" and ", " .. words(e.difficulty) or "")) .. "\t" .. badge(e)
    if e.t == open_t then
      for _, l in ipairs(e.lines or {}) do past[#past + 1] = "| " .. text(l, colour(e) or "info") end
    end
  end
  scrye.setState(P .. "past", table.concat(past, "\n"))
  scrye.setState(P .. "past_note", #all > 1 and tostring(#all - 1) or "")
end

-- the map's page: what the server says of the dungeon, and the floor we are on
local COLS, ROWS = 17, 15     -- rooms in view, as 3S Chaos Sea's
local view = nil              -- { l, x0, y0 } of the last drawing, for the pointer

local function left_text(s)
  if s <= 0 then return "over" end
  if s < 3600 then return math.ceil(s / 60) .. " min" end
  return string.format("%d h %02d min", s // 3600, s % 3600 // 60)
end

local function letter(r)
  if r == here then return "@" end
  if has(r, "portal") then return "E" end
  if has(r, "d") then return "v" end
  if has(r, "u") then return "^" end
  if r.n:find("^Treasure") then return "T" end
  if r.n:find("^Throne Chamber") then return "B" end
  if r.m then return "M" end
  local c = charted(r.l, r.x, r.y)
  return c and c ~= "." and c or "#"
end

local function draw_grid(l)
  -- the floor's extent, unwalked squares too: a floor that fits stays still, a bigger one
  -- is seen around you
  local x1, x2, y1, y2 = math.huge, -math.huge, math.huge, -math.huge
  local ways, unwalked = {}, 0
  local function reach(x, y) x1, x2, y1, y2 = math.min(x1, x), math.max(x2, x), math.min(y1, y), math.max(y2, y) end
  for _, r in ipairs(M.rooms) do
    if r.l == l then
      reach(r.x, r.y)
      for d in pairs(STEP) do
        if has(r, d) then
          local x, y = next_to(r, d)
          reach(x, y)
          if not at(l, x, y) then unwalked = unwalked + 1 end
          ways[#ways + 1] = { r.x, r.y, x, y }
        end
      end
    end
  end
  local c = M.charts[tostring(l)]
  for _, q in ipairs(c and c.cells or {}) do reach(q[1], q[2]) end
  if x1 > x2 then view = nil; return "", 0 end
  local function origin(lo, hi, size, me)
    if hi - lo < size or not me then return lo - (size - (hi - lo + 1)) // 2 end
    return math.max(lo, math.min(me - size // 2, hi - size + 1))
  end
  local x0, y0 = origin(x1, x2, COLS, here and here.x), origin(y1, y2, ROWS, here and here.y)
  view = { l = l, x0 = x0, y0 = y0 }
  -- even rows and columns are rooms, the odd ones between them the links
  local g = {}
  for r = 0, 2 * ROWS - 2 do
    g[r] = {}
    for c = 0, 2 * COLS - 2 do g[r][c] = (r % 2 == 0 and c % 2 == 0) and "." or " " end
  end
  local function put(x, y, ch)
    local r, c = 2 * (y - y0), 2 * (x - x0)
    if g[r] and g[r][c] then g[r][c] = ch end
  end
  for _, q in ipairs(c and c.cells or {}) do put(q[1], q[2], q[3] == "." and "o" or q[3]) end
  for _, w in ipairs(ways) do
    local r, c = w[2] + w[4] - 2 * y0, w[1] + w[3] - 2 * x0
    if g[r] and g[r][c] then
      local dx, dy = w[3] - w[1], w[4] - w[2]
      local ch = dy == 0 and "-" or dx == 0 and "|" or dx == dy and "\\" or "/"
      local was = g[r][c]
      g[r][c] = (was == "x" or was == "/" and ch == "\\" or was == "\\" and ch == "/") and "x" or ch
    end
    if not at(l, w[3], w[4]) and (charted(l, w[3], w[4]) or ".") == "." then put(w[3], w[4], "?") end
  end
  for _, r in ipairs(M.rooms) do if r.l == l then put(r.x, r.y, letter(r)) end end
  local out = {}
  for r = 0, 2 * ROWS - 2 do out[#out + 1] = table.concat(g[r], "", 0, 2 * COLS - 2) end
  return table.concat(out, "\n"), unwalked
end

local SHOWN = { inside = 1, type = 1, theme = 1, difficulty = 1, depth = 1, modifiers = 1, enemies = 1, remaining = 1 }
map_draw = function()
  local l = here and here.l or seen and seen.l or M.rooms[#M.rooms] and M.rooms[#M.rooms].l or 1
  local grid_text, unwalked = draw_grid(l)
  scrye.setState(P .. "map", grid_text)

  local word, colour
  if M.done then word, colour = "finished", "info"
  elseif lost then word, colour = "lost", "warning"
  elseif inside then word, colour = "inside", "success"
  elseif #M.rooms > 0 then word, colour = "left", "dim" end
  local mods = {}
  for _, m in ipairs(type(status.modifiers) == "table" and status.modifiers or {}) do mods[#mods + 1] = clean(m):gsub("_", " ") end
  local about = {}
  if S(status.difficulty) ~= "" then about[1] = words(status.difficulty) end
  if #mods > 0 then about[#about + 1] = table.concat(mods, ", ") end
  scrye.setState(P .. "map_head", word and (esc(S(status.theme) ~= "" and words(status.theme) or "The dungeon")
    .. "\t" .. esc(table.concat(about, ", ")) .. "\t" .. word .. "\t" .. colour) or "")
  scrye.setState(P .. "map_note", not word and "@{dim}Step into a world event and its rooms are drawn here as you walk. Nothing is sent to the game.@{}"
    or lost and "@{warning}Lost track of where you are.@{} Walk to a room that is on the map and it goes on from there, or press Start over."
    or inside and here and here.m and not M.charts[tostring(l)]
      and "The patterns in this room show the whole floor: type @{info}study patterns@{} and it is drawn here."
    or "")

  local tiles, count = {}, 0
  for _, r in ipairs(M.rooms) do if r.l == l then count = count + 1 end end
  if word then
    tiles[1] = "Floor\t" .. l .. (tonumber(status.depth) and " of " .. math.floor(status.depth) or "")
    local c = M.charts[tostring(l)]
    tiles[2] = "Rooms\t" .. count .. (c and " of " .. #c.cells or "")
    tiles[3] = "Unwalked\t" .. unwalked .. "\t" .. (unwalked > 0 and "warning" or "dim")
    if status.enemies ~= nil then tiles[#tiles + 1] = "Enemies\t" .. esc(clean(status.enemies)) end
    if M.ends and not M.done then
      local s = M.ends - os.time()
      tiles[#tiles + 1] = "Time\t" .. left_text(s) .. (s < 900 and "\terror" or "")
    end
  end
  scrye.setState(P .. "map_tiles", table.concat(tiles, "\n"))
  local more = {}
  for k, v in pairs(status) do if not SHOWN[k] then more[k] = v end end
  scrye.setState(P .. "status", table.concat(flat(more, "", {}), "\n"))
end

local function start_over()
  M.rooms, M.charts = {}, {}; index()
  steps, here, lost = {}, nil, false
  if inside and seen then stand(seen.l, 0, 0, seen) else map_changed() end
  map_draw()
end

local KIND = { E = "Entrance", B = "Boss", T = "Treasure", P = "Puzzle", M = "Map", S = "Stairs", ["."] = "A room" }
local EXITS = { "n", "ne", "e", "se", "s", "sw", "w", "nw", "u", "d", "portal" }
local function hover(col, row)
  local r, q
  if view and col >= 0 and col % 2 == 0 and row % 2 == 0 then
    local x, y = view.x0 + col // 2, view.y0 + row // 2
    r, q = at(view.l, x, y), charted(view.l, x, y)
  end
  if not r then
    scrye.setState(P .. "map_hover", q and (KIND[q] or q) .. " @{dim}(on the pattern, not visited)@{}" or "")
    return
  end
  local e = {}
  for _, d in ipairs(EXITS) do if has(r, d) then e[#e + 1] = d end end
  scrye.setState(P .. "map_hover", esc(r.n) .. " @{dim}(" .. table.concat(e, ",") .. ")@{}")
end

-- --------------------------------------------------------------- the feed
-- A plugin loaded mid-session is handed the last message of every package as if it had just
-- come. Those arrive before the first timer: an event already in the list is that one again,
-- and one that is not gets listed without a time of its own or a notification.
local loading = true
scrye.after(1, function() loading = false end)

scrye.onGmcp("WorldEvent.Announce", function(json)
  local d = scrye.json.decode(json)
  if type(d) ~= "table" then return end
  local e = read_event(d)
  if #e.lines == 0 and title(e) == "World event" and facts(e) == "" then
    if not loading then keep_raw("WorldEvent.Announce", json) end
    return                                   -- nothing in it to show; 'wev raw' has it
  end
  e.t = os.time()
  local all = events()
  if loading then
    for _, old in ipairs(all) do if same_event(old, e) then return end end
    e.late = true
  end
  keep_raw("WorldEvent.Announce", json)
  -- the panel's tab lights up when it is behind another page of a book (Scrye API 1.30)
  if not loading then scrye.setState(P .. "attention", e.t .. " " .. key(e) .. S(e.region)) end
  -- another character on this MUD heard it first: it is in the list and has been told
  if all[1] and same_event(all[1], e) and e.t - all[1].t <= SAME_WITHIN then draw(); return end
  table.insert(all, 1, e)
  save_events(all)
  draw()
  if loading then return end
  if notify_on then
    local f = facts(e)
    scrye.notify("World event: " .. (e.lines[1] and text(e.lines[1]) or title(e)) .. (f ~= "" and " (" .. f .. ")" or ""))
  end
  if sound_on then scrye.sound("beep") end
end)

scrye.onGmcp("WorldEvent.Status", function(json)
  local d = scrye.json.decode(json)
  if type(d) ~= "table" then return end
  if not loading then keep_raw("WorldEvent.Status", json) end
  if tonumber(d.inside) == 0 then              -- out of it: what it was stays readable
    if S(status.theme) == "" then status = {} end
    map_draw()
    return
  end
  if tonumber(d.full) == 1 then status = {} end        -- a snapshot; without it, changes
  for k, v in pairs(d) do if k ~= "full" then status[k] = v end end
  local secs = tonumber(d.remaining)
  if secs and secs < 0 then                    -- the boss is dead: the next one is another dungeon
    M.done = true
    map_changed()
    map_draw()
    return
  end
  -- played back at load, `remaining` is as old as the message: what the map remembers is better
  local ends = secs and not (loading and M.ends) and math.floor(os.time() + secs) or nil
  if tonumber(d.full) == 1 then
    local sig = table.concat({ S(d.type), S(d.theme), S(d.difficulty), S(d.depth) }, "|")
    -- the time left can be put forward, never back: this is another dungeon than the map's
    if M.sig and (M.sig ~= sig or ends and M.ends and ends < M.ends - 600) then forget_old() end
    M.sig, M.done = sig, nil
  end
  if ends then M.ends = ends end
  map_changed()
  map_draw()
end)

-- a new connection may be a new boot: what Status said is over, the lists are not, and the
-- first room is a room to be found on the map, not a step from the last
scrye.onConnect(function()
  status = {}
  inside, lost, outside, here, seen, steps = false, false, false, nil, nil, {}
  M.visit = M.visit + 1
  hold(false)
  draw()
  map_draw()
end)
scrye.onDisconnect(function() if map_pending then save_map() end end)

-- "12 min ago" moves on, and another character may have added to the list
scrye.every(30, function() draw(); map_draw() end)

-- --------------------------------------------------------------- commands
local function print_event(e)
  local f = facts(e)
  say("@{bold}" .. esc(title(e)) .. "@{}" .. (f ~= "" and " - " .. esc(f) or "")
    .. " @{dim}(" .. esc(when(e) .. (e.late and "" or ", " .. ago(e.t))) .. ")@{}")
  for _, l in ipairs(e.lines or {}) do say("  " .. text(l, colour(e) or "info")) end
end

local function switch(name, value)
  if value ~= "on" and value ~= "off" then
    say(name .. " is " .. ((name == "notify" and notify_on or name == "sound" and sound_on) and "on" or "off")
      .. " - wev " .. name .. " on|off")
    return
  end
  local on = value == "on"
  if name == "notify" then notify_on = on else sound_on = on end
  MINE.set(name, on and "1" or "0")
  publish_switches()
  say(name .. " " .. value)
end

local function command(typed)
  local cmd, arg = typed:match("^(%S*)%s*(.-)$")
  if cmd == "" then
    local e = events()[1]
    if e then print_event(e) else say("none heard yet - 'wev help' lists the commands") end
  elseif cmd == "history" then
    local all = events()
    if #all == 0 then say("none heard yet") end
    for i = #all, 1, -1 do
      local e, f = all[i], facts(all[i])
      say(esc(when(e)) .. "  " .. esc(title(e)) .. (f ~= "" and " - " .. esc(f) or "")
        .. (e.lines and e.lines[1] and "  @{dim}" .. esc(text(e.lines[1])) .. "@{}" or ""))
    end
  elseif cmd == "show" then                  -- the click on a past event: open or close it
    local e = events()[tonumber(arg) or 0]
    if not e then say("no event " .. esc(arg)); return end
    if e.t == open_t then open_t = nil else open_t = e.t end
    draw()
  elseif cmd == "map" then
    if arg:lower() == "new" then start_over(); say("map started over")
    else say(#M.rooms == 0 and "no dungeon walked yet" or plural(#M.rooms, "room") .. " on the map"
      .. (lost and ", but not this one" or "") .. " - 'wev map new' starts it over") end
  elseif cmd == "notify" or cmd == "sound" then switch(cmd, arg:lower())
  elseif cmd == "raw" then
    if #raw == 0 then say("no WorldEvent message has come yet") end
    for _, m in ipairs(raw) do
      say("@{dim}" .. os.date("%Y-%m-%d %H:%M:%S", m.t) .. "@{} " .. esc(m.pkg) .. " " .. esc(m.json))
    end
  else
    if cmd ~= "help" then say("no such command: " .. esc(cmd)) end
    say("wev - the latest event | wev history | wev notify on|off | wev sound on|off | wev map new | wev raw - the messages as they came")
  end
end

scrye.addAlias{ pattern = "^wev(?:\\s+(.*?))?\\s*$", regex = true,
  run = function(rest) command(trim(rest)) end }

-- ----------------------------------------------------------------- panel
-- 3S Chaos Sea's colours, and 3S Map's for the links
local PALETTE = {
  ["."] = "inset", ["#"] = "dim", ["@"] = "success", ["E"] = "text", ["v"] = "info", ["^"] = "info",
  ["T"] = "#D9A441", ["?"] = "warning",
  ["o"] = "#2B333C", ["S"] = "info", ["B"] = "error", ["P"] = "#B48CF0", ["M"] = "info",   -- off the pattern
  ["-"] = "#4A7DB8", ["|"] = "#4A7DB8", ["/"] = "#4A7DB8", ["\\"] = "#4A7DB8", ["x"] = "#4A7DB8",
}
scrye.addPanel{
  title = "World Events",
  width = 490,
  accent = "#D9A441",
  attention = P .. "attention",
  tabs = {
    { title = "Events", widgets = {
      { type = "text",    bind = P .. "note" },
      { type = "entries", bind = P .. "now", style = "card" },
      { type = "stats",   bind = P .. "facts" },
      { type = "section", text = "Earlier", bind = P .. "past_note", value = P .. "past" },
      { type = "entries", bind = P .. "past", style = "compact" },
    } },
    { title = "Map", widgets = {
      { type = "text",    bind = P .. "map_note" },
      { type = "entries", bind = P .. "map_head" },
      { type = "stats",   bind = P .. "map_tiles", style = "compact" },
      { type = "stats",   bind = P .. "status", style = "compact" },
      { type = "colorgrid", bind = P .. "map", palette = PALETTE, labels = "Ev^TSBPM", weave = true, style = "rooms", cell = 16,
        onHover = hover },
      { type = "text",    bind = P .. "map_hover" },
      { type = "label",   text = "ringed: you   dashed: exit not taken   dark: only seen on the pattern", color = "dim" },
      { type = "label",   text = "E entrance   v ^ S stairs   T treasure   B boss   P puzzle   M the pattern", color = "dim" },
      { type = "button",  text = "Start over", action = start_over },
    } },
  },
}

publish_switches()
draw()
map_draw()
