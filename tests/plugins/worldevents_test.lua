-- Harness for 3s-worldevents.
--
-- TOMB is VERBATIM, from 'wev raw' (28 Dec 2026, 05:32:36). TOWER is the first event seen (27
-- Dec): its text is from the transcript, the rest of the message made up before a whole one had
-- been kept. The Status messages, the rooms and the walk through them are from Goran's visit to an
-- elven ruins dungeon on 28 Dec 2026; a few further Status payloads are made up, and say so.
--
--   lua5.4 worldevents_test.lua      (from anywhere; tests/plugins/run.sh runs them all, as CI does)

local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGIN = HERE .. "../../src/Scrye.App/plugins/3s-worldevents/main.lua"

local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end

-- ---- a small JSON reader (the same as merc_test.lua's) ----
local decode
do
  local pos, src
  local function ws() pos = src:find("[^ \t\r\n]", pos) or #src + 1 end
  local function value()
    ws()
    local c = src:sub(pos, pos)
    if c == "{" then
      local t = {} ; pos = pos + 1 ; ws()
      if src:sub(pos, pos) == "}" then pos = pos + 1 ; return t end
      while true do
        ws()
        local k = value() ; ws() ; pos = pos + 1
        t[k] = value() ; ws()
        local d = src:sub(pos, pos) ; pos = pos + 1
        if d == "}" then return t end
      end
    elseif c == "[" then
      local t = {} ; pos = pos + 1 ; ws()
      if src:sub(pos, pos) == "]" then pos = pos + 1 ; return t end
      while true do
        t[#t + 1] = value() ; ws()
        local d = src:sub(pos, pos) ; pos = pos + 1
        if d == "]" then return t end
      end
    elseif c == '"' then
      local out, i = {}, pos + 1
      while true do
        local ch = src:sub(i, i)
        if ch == "\\" then out[#out + 1] = src:sub(i + 1, i + 1) ; i = i + 2
        elseif ch == '"' then pos = i + 1 ; return table.concat(out)
        else out[#out + 1] = ch ; i = i + 1 end
      end
    else
      local lit = src:match("^%-?%d+%.?%d*", pos)
      if lit then pos = pos + #lit ; return tonumber(lit) end
      lit = src:match("^%a+", pos)
      pos = pos + #(lit or "")
      if lit == "true" then return true elseif lit == "false" then return false end
      return nil
    end
  end
  decode = function(s)
    if type(s) ~= "string" then return nil end
    src, pos = s, 1
    local ok, v = pcall(value)
    return ok and v or nil
  end
end


local function encode(v)
  if type(v) == "table" then
    local out = {}
    if #v > 0 or next(v) == nil then
      for _, x in ipairs(v) do out[#out + 1] = encode(x) end
      return "[" .. table.concat(out, ",") .. "]"
    end
    for k, x in pairs(v) do out[#out + 1] = encode(tostring(k)) .. ":" .. encode(x) end
    return "{" .. table.concat(out, ",") .. "}"
  elseif type(v) == "string" then return '"' .. v:gsub('[\\"]', "\\%0") .. '"' end
  return tostring(v)
end

-- ---- the client ----
local NOW = 1798400431                       -- 27 Dec 2026, 20:40:31 in Sweden
local real_time = os.time
os.time = function(t) if t then return real_time(t) end return NOW end
local real_date = os.date                    -- "today" is NOW's day, whatever day this runs
os.date = function(f, t) return real_date(f, t or NOW) end

local function kv(data)
  return { data = data, get = function(k) return data[k] end, set = function(k, v) data[k] = v end }
end
-- one character: its own store, the MUD's shared one
local function client(shared, own)
  local c = { printed = {}, state = {}, notes = {}, beeps = 0, hooks = {}, timers = {}, own = own or {}, alias = nil, emitted = {}, triggers = {}, sends = {} }
  local host = {
    id = "3s-worldevents", api = "1.29",
    print = function(x) c.printed[#c.printed + 1] = tostring(x) end,
    json = { decode = decode, encode = encode },
    onGmcp = function(pkg, fn) c.hooks[pkg] = fn end,
    onConnect = function(fn) c.connect = fn end,
    onDisconnect = function(fn) c.disconnect = fn end,
    onCommand = function(fn) c.sent = fn end,
    addTrigger = function(t) c.triggers[#c.triggers + 1] = t end,
    send = function(x) c.sends[#c.sends + 1] = x end,
    emit = function(name, data) c.emitted[#c.emitted + 1] = name .. " " .. data end,
    addAlias = function(a) c.alias = a end,
    addPanel = function(p) c.panel = p end,
    setState = function(k, v) c.state[k] = v end,
    after = function(d, fn) c.timers[#c.timers + 1] = fn end,
    every = function(d, fn) c.tick = fn end,
    notify = function(x) c.notes[#c.notes + 1] = x end,
    sound = function() c.beeps = c.beeps + 1 end,
    store = kv(c.own), shared = kv(shared),
  }
  local env = setmetatable({ scrye = host }, { __index = _G })
  assert(loadfile(PLUGIN, "t", env))()
  function c.settle() local due = c.timers; c.timers = {}; for _, fn in ipairs(due) do fn() end end
  function c.gmcp(pkg, json) c.hooks["WorldEvent." .. pkg](json) end
  function c.st(k) return c.state["plugin.3s-worldevents." .. k] or "" end
  function c.said() local s = table.concat(c.printed, "\n"); c.printed = {}; return s end
  -- the alias's regex, as Lua: "wev" alone, or "wev <rest>"
  function c.type(line)
    assert(line == "wev" or line:sub(1, 4) == "wev ")
    c.alias.run(line:sub(5))
    return c.said()
  end
  return c
end

local TOWER = '{ "theme": "undead_tower", "full": 1, "realm": "Fantasy", "difficulty": "Normal", "lines": [ '
  .. '"A dark gateway manifests, leading to a tower of undeath!", '
  .. '"Unholy energies pulse as legions of undead serve their dark master.", '
  .. '"Only death awaits the unprepared in this citadel of necromancy." ] }'
local TOMB = '{ "lines": [ "A @mystical gateway@white: reveals the entrance to an ancient burial chamber!", '
  .. '"Long-dormant guardians stir as sacred seals are broken.", '
  .. '"Forgotten treasures and deadly curses await those who dare disturb the dead." ], '
  .. '"full": 1, "realm": "fantasy", "theme": "ancient_tomb", "difficulty": "easy" }'
-- the other way the server may do it: the notice as printed, nothing in theme
local PRINTED = '{ "theme": "", "full": 1, "realm": "Fantasy", "difficulty": "Normal", "lines": [ '
  .. '"[WORLD EVENT NOTICE]", "", "A dark gateway manifests, leading to a tower of undeath!", '
  .. '"Difficulty: Normal", "Realm: Fantasy" ] }'
local OTHER = '{ "theme": "invasion", "full": 1, "realm": "Chaos", "difficulty": "Hard", "lines": [ "mail me @ the rift" ] }'

-- =====================================================================
-- 1. before anything
local shared = {}
local a = client(shared)
check(a.st("note"):find("No world event heard yet", 1, true) ~= nil, "says there has been none")
check(a.st("now") == "", "and draws no rows")
check(a.type("wev"):find("none heard yet", 1, true) ~= nil, "'wev' says so too")
a.settle()

-- 2. an event is announced
a.gmcp("Announce", TOWER)
local now = a.st("now")
check(now:match("^[^\n]*") == "Undead tower\tjust now\tFantasy\t#B48CF0", "theme, age, realm in its colour: " .. now:match("^[^\n]*"))
check(select(2, now:gsub("\n| ", "")) == 3, "the three lines are under it")
check(a.st("facts") == "Difficulty\tNormal\nAnnounced\t" .. os.date("%H:%M", NOW), "difficulty and when: " .. a.st("facts"))
check(a.st("note") == "", "the 'none yet' line goes")
check(#a.notes == 1 and a.notes[1] == "World event: A dark gateway manifests, leading to a tower of undeath! (Fantasy, Normal)", "one notification: " .. tostring(a.notes[1]))
check(a.beeps == 1, "one beep")
check(a.panel.attention == "plugin.3s-worldevents.attention" and a.st("attention") ~= "", "the panel's tab is lit")

-- 3. a second character hears the same one, and it is one event
local b = client(shared)
b.settle()
check(b.st("now"):find("Undead tower", 1, true) ~= nil, "another character sees the list")
NOW = NOW + 2
b.gmcp("Announce", TOWER)
check(#b.notes == 0 and b.beeps == 0, "no second notification")
check(b.st("attention") ~= "", "but its own window's tab is lit too")
local lit = b.st("attention")
check(#decode(shared.events) == 1, "listed once")

-- 4. the same tower another day is a new event
NOW = NOW + 86400
b.gmcp("Announce", TOWER)
check(#decode(shared.events) == 2 and #b.notes == 1, "the same announcement a day later counts")
check(b.st("attention") ~= lit, "and lights it again")

-- 5. time moves on; the first character's panel picks up what the second heard
NOW = NOW + 12 * 60
a.tick()
check(a.st("now"):find("\t12 min ago\t", 1, true) ~= nil, "12 min ago")
NOW = NOW + 3 * 3600
a.tick()
check(a.st("now"):find("\t3 h 12 min ago\t", 1, true) ~= nil, "3 h 12 min ago")

-- 6. reloaded: the last message is played back, and is not news
local c = client(shared, b.own)
c.gmcp("Announce", TOWER)
check(#decode(shared.events) == 2 and #c.notes == 0, "a replayed event already listed changes nothing")
c.settle()
-- switched on after the event: listed, without a time of its own
local late_shared = {}
local d = client(late_shared)
d.gmcp("Announce", TOWER)
check(#d.notes == 0 and d.beeps == 0 and d.st("attention") == "", "a replayed event does not notify, nor light the tab")
check(d.st("now"):match("^[^\n]*") == "Undead tower\t\tFantasy\t#B48CF0", "nor claim an age: " .. d.st("now"):match("^[^\n]*"))
check(d.st("facts"):find("Announced\tbefore ", 1, true) ~= nil, "'before' when it was heard")
d.settle()

-- 7. the notice as printed: its heading and the facts are not repeated, no theme needed
local e = client({})
e.settle()
e.gmcp("Announce", PRINTED)
check(e.st("now") == "World event\tjust now\tFantasy\t#B48CF0\n| A dark gateway manifests, leading to a tower of undeath!", "read either way: " .. e.st("now"))

-- 8. text from the game cannot break the rows or the markup
NOW = NOW + 1000
e.gmcp("Announce", OTHER)
check(e.st("now"):find("| mail me @@ the rift", 1, true) ~= nil, "an @ is doubled")
check(e.st("now"):find("Chaos\t#E0605A", 1, true) ~= nil, "Chaos in its colour")
e.gmcp("Announce", '{ "theme": "a\tb\nc", "lines": "one line" }')
check(e.st("now") == "A b c\tjust now\t\tdim\n| one line", "tabs and breaks are spaces, a bare string is a line: " .. e.st("now"))
check(#e.notes == 3, "each notified")

-- 8b. the real message: the game's colour codes are colours, not text
local t = client({})
t.settle()
t.gmcp("Announce", TOMB)
check(t.st("now"):match("^[^\n]*") == "Ancient tomb\tjust now\tFantasy\t#B48CF0", "lower-case names are tidied: " .. t.st("now"))
check(t.st("now"):find("\n| A @{#B48CF0}mystical gateway@{} reveals the entrance to an ancient burial chamber!\n", 1, true) ~= nil, "the coloured words, in the realm's colour: " .. t.st("now"))
check(t.st("facts"):find("Difficulty\tEasy", 1, true) ~= nil, "Easy")
check(t.notes[1] == "World event: A mystical gateway reveals the entrance to an ancient burial chamber! (Fantasy, Easy)", "no codes in the notification: " .. tostring(t.notes[1]))
check(t.type("wev"):find("white:", 1, true) == nil and t.type("wev history"):find("A mystical gateway reveals", 1, true) ~= nil, "nor in what is printed")
check(t.type("wev raw"):find("@@mystical gateway@@white:", 1, true) ~= nil, "'wev raw' keeps them")
t.gmcp("Announce", '{ "realm": "chaos", "lines": [ "A @red:rift@white: and a @storm", "a @ b" ] }')
check(t.st("now"):find("| A @{#E0605A}rift@{} and a @{#E0605A}storm@{}\n| a @@ b", 1, true) ~= nil, "a named colour, one left open, a plain @: " .. t.st("now"))

-- 9. a message with nothing in it is kept, not shown
e.gmcp("Announce", '{ "full": 1 }')
check(e.st("now"):find("^A b c") ~= nil and #e.notes == 3, "an empty announcement is no event")
check(e.type("wev raw"):find('{ "full": 1 }', 1, true) ~= nil, "but 'wev raw' has it")
e.gmcp("Announce", "not json")
check(#e.notes == 3, "nor is a broken one")

-- 10. Status outside the known fields: under its own names; changes merge, a snapshot starts over
-- (these payloads are made up)
e.gmcp("Status", '{ "full": 1, "state": "open", "floors": { "left": 4 } }')
check(e.st("status") == "floors.left\t4\nstate\topen", "raw names: " .. e.st("status"))
e.gmcp("Status", '{ "state": "closing" }')
check(e.st("status") == "floors.left\t4\nstate\tclosing", "a change keeps the rest")
e.gmcp("Status", '{ "full": 1, "state": "over" }')
check(e.st("status") == "state\tover", "a snapshot replaces")
e.connect()
check(e.st("status") == "" and e.st("now") ~= "", "a new connection clears Status, not the events")

-- 11. the messages survive a restart, and Status cannot push an announcement out
for i = 1, 100 do e.gmcp("Status", '{ "n": ' .. i .. " }") end
e.settle()
local kept = decode(e.own.raw)
local ann = 0
for _, m in ipairs(kept) do if m.pkg == "WorldEvent.Announce" then ann = ann + 1 end end
check(#kept == 60 and ann == 4, "60 kept, the four announcements among them: " .. #kept .. "/" .. ann)
local f = client({}, e.own)
check(f.type("wev raw"):find("undeath", 1, true) ~= nil, "'wev raw' after a restart")

-- 12. the switches
check(a.type("wev notify off"):find("notify off", 1, true) ~= nil, "notify off")
a.type("wev sound off")
check(a.st("notify"):find("\toff\twev notify on", 1, true) ~= nil and a.st("notify"):find("\toff\twev sound on", 1, true) ~= nil, "the Companion's switches follow")
local before = #a.notes
a.gmcp("Announce", OTHER)
check(#a.notes == before and a.beeps == 1, "quiet")
local a2 = client(shared, a.own)
check(a2.type("wev notify"):find("notify is off", 1, true) ~= nil, "remembered")
check(a.type("wev sound"):find("sound is off", 1, true) ~= nil, "bare 'wev sound' reports")

-- 14. printing
local h = a.type("wev history")
check(select(2, h:gsub("Undead tower", "")) == 2 and h:find("Invasion - Chaos, Hard", 1, true) ~= nil, "history lists them all")
check(a.type("wev"):find("Invasion", 1, true) ~= nil, "'wev' is the latest")
check(a.type("wev nonsense"):find("no such command: nonsense", 1, true) ~= nil, "a wrong command says so")

-- 15. the list is bounded
for i = 1, 70 do NOW = NOW + 600; a.gmcp("Announce", '{ "theme": "e' .. i .. '" }') end
check(#decode(shared.events) == 50, "fifty events kept")

-- =====================================================================
-- THE MAP. The rooms Goran walked, in the order first seen, and everything he did that matters:
-- a direction or a look, '!' a step refused, a number the room that came up.
local ROOMS = {
  "Ancient Dungeon|e,portal,se", "Crumbling stone intersection|w,n,sw", "Echoing passage tunnel|n,s",
  "Weathered sanctum tunnel|n,s,nw,ne", "Damp sanctum room|se,ne", "Musty sanctum tunnel|sw",
  "Stone Stairway|d,sw,ne", "Dusty crypt crossing|w,sw", "Cobwebbed passage archway|e,nw",
  "Damp catacomb alcove|se", "Crumbling vault intersection|e,sw,se,ne", "Cobwebbed vault gallery|e,sw,ne",
  "Shadowed vault alcove|e,sw,ne", "Ancient dungeon junction|nw,se,ne", "Cobwebbed dungeon room|nw",
  "Musty sanctum pathway|se", "Dusty stone archway|w,s,nw,ne", "Damp chamber junction|n,se,ne",
  "Weathered crypt intersection|n,nw,se,ne", "Dusty passage gallery|nw", "Treasure Cache|w,n,sw,se,ne",
  "Ancient catacomb junction|s,nw", "Cobwebbed crypt junction|w,sw,nw,se", "Dusty chamber pathway|n,se",
  "Forgotten chamber intersection|w,s,ne", "Damp dungeon intersection|n,sw,nw",
  "Weathered crypt junction|s,sw", "Crumbling stone alcove|ne", "Damp stone junction|e",
  "Ancient catacomb pathway|s", "Cobwebbed chamber alcove|e,w,nw,se,ne", "Musty dungeon gallery|nw",
  "Crumbling vault room|e,sw,se,ne", "Echoing passage intersection|w,se", "Shadowed dungeon junction|nw",
  "Damp stone crossing|w,sw", "Crumbling sanctum junction|e,nw", "Treasure Vault|w",
  "Ancient hall corridor|n,sw", "Echoing tomb room|n,s,ne", "Ancient sanctum archway|s,se",
  "Echoing chamber pathway|n,sw", "Musty crypt crossing|s", "Forgotten hall crossing|e,nw",
  "Echoing stone pathway|e,w,n,sw", "Cobwebbed catacomb corridor|e,n,s", "Ancient stone tunnel|s",
  "Dusty stone corridor|w", "Weathered vault archway|w,se,ne", "Dusty chamber archway|sw",
  "Shadowed sanctum alcove|n,nw", "Damp crypt gallery|e,s,se", "Ancient vault alcove|w",
  "Forgotten hall archway|e,nw", "Weathered tomb archway|w", "Forgotten crypt pathway|e,s",
  "Shadowed crypt archway|se",
}
local WALK = [[
1 e 2 n 3 n 4 l 4 nw 5 ne 6 sw 5 se 4 ne 7 l 7 ne 8 w 9 l 9 nw 10 se 9 e 8 sw 7 d !d sw 4 s 3 s 2 w 1 e
2 sw 11 l 11 sw 12 l 12 sw 13 l 13 sw 14 se 15 nw 14 nw 16 l 16 se 14 ne 13 e 17 l 17 s 18 se 19 se 20
nw 19 ne 21 l 21 n 22 l 22 nw 23 w 12 e 23 nw 24 n 25 ne 26 l 26 n 27 l 27 sw 28 ne 27 s 26 sw 25 w 29 l
29 e 25 s 24 se 23 w 12 ne 11 ne 2 w 1 e 2 n 3 n 4 n 30 s 4 ne 7 d !d l 7 ne 8 w 9 e 8 s !s sw 7 sw 4 w
!w n 30 s 4 nw 5 ne 6 sw 5 se 4 s 3 s 2 w 1 se 31 l 31 w 11 sw 12 sw 13 sw 14 nw 16 se 14 se 15 nw 14 ne
13 e 17 s 18 se 19 se 20 nw 19 ne 21 n 22 s 21 se 32 nw 21 ne 33 e 34 l 34 se 35 nw 34 w 33 ne 36 l 36 w
37 nw 31 e 38 l 38 l 38 w 31 w 11 e 31 ne 39 l 39 n 40 n 41 l 41 s 40 ne 42 n 43 s 42 sw 40 n 41 se 44 e
45 n 46 l 46 n 47 s 46 e 48 l 48 w 46 n 47 s 46 s 45 e 49 l 49 ne 50 sw 49 se 51 l 51 n 52 e 53 w 52 se
54 l 54 e 55 w 54 nw 52 s 51 n 52 e 53 w 52 s 51 nw 49 ne 50 sw 49 w 45 n 46 n 47 s 46 e 48 w 46 s 45 w
44 nw 41 s 40 ne 42 sw 40 s 39 sw 31 e 38 w 31 se 37 e 36 w 37 nw 31 w 11 sw 12 e 23 sw 17 s 18 se 19 se
20 nw 19 ne 21 se 32 nw 21 w 56 l 56 e 21 w 56 s 19 nw 18 n 17 w 13 ne 12 ne 11 ne 2 n 3 n 4 n 30 s 4 sw
!sw nw 5 ne 6 sw 5 se 4 s 3 s 2 w 1 e 2 n 3 n 4 ne 7 d !d sw 4 s 3 s 2 sw 11 e 31 e 38 w 31 w 11 sw 12 e
23 w 12 se !se sw 13 e 17 s 18 se 19 se 20 nw 19 ne 21 se 32 nw 21 w 56 s 19 n 56 e 21 n 22 nw 23 sw 17
ne 23 nw 24 n 25 w 29 e 25 ne 26 sw 25 s 24 n 25 ne 26 n 27 sw 28 ne 27 s 26 n 27 s 26 nw 57 se 26 sw 25
s 24 se 23 se 22 s 21 se 32 nw 21 w 56 e 21 n 22 s 21 ne 33 e 34 se 35 nw 34 w 33 ne 36 w 37 nw 31 w 11
sw 12 sw 13 ne 12 ne 11 e 31 nw 1 se 31 e 38 w 31 se 37 e 36 sw 33 e 34 se 35 nw 34 w 33 ne 36 w 37 nw
31 e 38 w 31 ne 39 n 40 ne 42 n 43 s 42 sw 40 n 41 se 44 e 45 n 46 n 47 s 46 e 48 w 46 s 45 e 49 ne 50
sw 49 se 51 n 52 e 53 w 52 se 54 e 55 w 54
]]

local STATUS = '{ "inside": 1, "type": "dungeon", "modifiers": [ "no_escape" ], "theme": "elven_ruins", "enemies": 59, "full": 1, "depth": 2, "remaining": 20892, "difficulty": "easy" }'
local LONG = { n = "north", s = "south", e = "east", w = "west", ne = "northeast", nw = "northwest", se = "southeast", sw = "southwest" }
local function info(name, exits, floor, to)
  local x = {}
  for d in exits:gmatch("[^,]+") do x[#x + 1] = '"' .. d .. '": ' .. (to or 0) end
  return '{ "exits": { ' .. table.concat(x, ", ") .. ' }, "no_explorer": 0, "area": "Unknown", "name": "'
    .. name .. (floor and " - Level " .. floor or "") .. '", "num": 51667 }'
end
-- the client's part in a walk
local function walker(c)
  local w = {}
  function w.room(name, exits, floor) c.hooks["Room.Info"](info(name, exits, floor or 1)) end
  function w.town() c.hooks["Room.Info"](info("Commercial Boulevard", "n,s", nil, 5)) end
  function w.go(d) c.sent(d) end
  function w.play(walk)
    for t in walk:gmatch("%S+") do
      if t:match("^%d+$") then
        local n, x = ROOMS[tonumber(t)]:match("^(.*)|(.*)$")
        w.room(n, x)
      elseif t:sub(1, 1) ~= "!" then w.go(t) end    -- a refusal is only text: nothing tells us
    end
  end
  return w
end
local function tile(c, name) return c.st("map_tiles"):match(name .. "\t([^\t\n]*)") end
local function count(text, ch) return select(2, text:gsub(ch:gsub("%W", "%%%0"), "")) end
local function badge(c) return c.st("map_head"):match("\t([^\t]*)\t[^\t]*$") end

-- 16. the whole walk
local m = client({})
m.settle()
local w = walker(m)
check(m.st("map") == "" and m.st("map_note"):find("Step into", 1, true) ~= nil and m.st("map_head") == "", "nothing before the first visit")
w.town()
check(#m.emitted == 0, "an ordinary room is not our business")
w.play(WALK:match("^%s*(%d+)"))              -- stepped in
m.gmcp("Status", STATUS)
check(m.emitted[1] == 'map.hold {"on":true}', "3S Map looks away")
check(tile(m, "Rooms") == "1" and tile(m, "Floor") == "1 of 2" and tile(m, "Enemies") == "59", "the tiles: " .. m.st("map_tiles"))
check(tile(m, "Time") == "5 h 48 min", "time left: " .. tostring(tile(m, "Time")))
check(m.st("map_head") == "Elven ruins\tEasy, no escape\tinside\tsuccess", "the heading: " .. m.st("map_head"))
w.play(WALK:gsub("^%s*%d+", "", 1))
check(tile(m, "Rooms") == "57", "57 rooms, as walked: " .. tostring(tile(m, "Rooms")))
check(badge(m) == "inside", "never lost")
check(tile(m, "Unwalked") == "5", "the five exits he did not take: " .. tostring(tile(m, "Unwalked")))
local map = m.st("map")
check(count(map, "@") == 1 and count(map, "E") == 1 and count(map, "v") == 1 and count(map, "T") == 2 and count(map, "#") == 52, "you, the entrance, the stairs, two treasure rooms, the rest")
check(count(map, "?") == 5, "the unwalked are drawn")
check(count(map, "x") > 0, "crossing diagonals are a crossing")
local lines = {}
for l in (map .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
check(#lines == 29 and #lines[1] == 33, "the grid is 17 x 15 rooms with links between")
m.settle()
check(#m.printed == 0, "and not a word in the output")

-- 17. walked with looks that send the room again, and all of it typed ahead of the answers
do
  local c = client({})
  c.settle()
  local v = walker(c)
  v.town()
  v.room("Ancient Dungeon", "e,portal,se")
  v.go("east") v.go("n") v.go("look") v.go("N")          -- three steps and a look before one answer
  v.room("Crumbling stone intersection", "w,n,sw")
  v.room("Echoing passage tunnel", "n,s")
  v.room("Echoing passage tunnel", "n,s")
  v.room("Weathered sanctum tunnel", "n,s,nw,ne")
  check(tile(c, "Rooms") == "4" and badge(c) == "inside", "typed ahead: " .. c.st("map_tiles"))
  -- a step that nothing answered (no line we know): the next one is still read right
  v.go("n") v.go("s")
  v.room("Echoing passage tunnel", "n,s")
  check(tile(c, "Rooms") == "4" and badge(c) == "inside", "a silent refusal does not shift the map: " .. c.st("map_tiles"))
  -- the room shown again unasked
  v.room("Echoing passage tunnel", "n,s")
  check(tile(c, "Rooms") == "4", "shown again is not a new room")

  -- 18. led by someone else: known rooms are found, and the only way that fits is taken
  v.room("Crumbling stone intersection", "w,n,sw")
  check(tile(c, "Rooms") == "4" and badge(c) == "inside", "led to a known room")
  v.room("Crumbling vault intersection", "e,sw,se,ne")
  check(tile(c, "Rooms") == "5" and badge(c) == "inside", "led to a new one, by the one exit that has a way back")

  -- 19. moved out of all reckoning: lost, nothing drawn wrong, found again
  v.room("Strange hall", "n")
  check(badge(c) == "lost" and tile(c, "Rooms") == "5" and c.st("map_note"):find("Lost track", 1, true) ~= nil, "lost says so")
  check(count(c.st("map"), "@") == 0, "and does not guess where you are")
  v.go("n") v.room("Another hall", "s")
  check(tile(c, "Rooms") == "5", "nothing is added while lost")
  v.go("s") v.room("Weathered sanctum tunnel", "n,s,nw,ne")
  check(badge(c) == "inside" and tile(c, "Rooms") == "5", "a known room and it goes on")
  v.go("s") v.room("Echoing passage tunnel", "n,s")
  check(badge(c) == "inside" and tile(c, "Rooms") == "5", "from there by steps again")

  -- 20. another floor has its own map, and the way back up is known
  v.go("s") v.room("Crumbling stone intersection", "w,n,sw")
  v.go("n") v.room("Echoing passage tunnel", "n,s")
  v.go("n") v.room("Weathered sanctum tunnel", "n,s,nw,ne")
  v.go("ne") v.room("Stone Stairway", "d,sw,ne")
  v.go("d")                                  -- the barrier: nothing comes of it
  v.go("d") v.room("Lower landing", "u,e", 2)
  check(tile(c, "Floor") == "2" and tile(c, "Rooms") == "1" and count(c.st("map"), "E") == 0, "floor 2 starts empty: " .. c.st("map_tiles"))
  v.go("e") v.room("Lower hall", "w", 2)
  v.go("w") v.room("Lower landing", "u,e", 2)
  v.go("u") v.room("Stone Stairway", "d,sw,ne")
  check(tile(c, "Floor") == "1" and tile(c, "Rooms") == "6" and badge(c) == "inside", "back up on the stairs")

  -- 21. out and in again: the same map
  v.town()
  check(badge(c) == "left" and c.emitted[#c.emitted] == 'map.hold {"on":false}', "out: 3S Map is let go, the map stays")
  v.room("Ancient Dungeon", "e,portal,se")
  check(tile(c, "Rooms") == "6" and badge(c) == "inside" and count(c.st("map"), "@") == 1, "in again on the same map")
  -- and after a restart of Scrye
  c.disconnect()
  local r = client({}, c.own)
  r.settle()
  r.connect()
  local rv = walker(r)
  rv.room("Stone Stairway", "d,sw,ne")
  check(tile(r, "Rooms") == "6" and badge(r) == "inside", "a restart in the middle of it")

  -- 22. another dungeon behind the same sort of entrance: told by its rooms
  rv.town()
  rv.room("Ancient Dungeon", "e,portal,se")
  check(tile(r, "Rooms") == "6", "the entrance alone cannot tell")
  rv.go("e") rv.room("Mossy corner", "w,s")
  check(tile(r, "Rooms") == "2" and badge(r) == "inside", "the first room that differs does: " .. r.st("map_tiles"))
  -- told by an entrance never seen
  rv.town()
  rv.room("Dragon gate", "n,portal")
  check(tile(r, "Rooms") == "1", "a new entrance is a new dungeon")
  -- told by Status, the theme and then the clock
  r.gmcp("Status", STATUS)
  rv.go("n") rv.room("Lair", "s")
  rv.town() rv.room("Dragon gate", "n,portal")
  check(tile(r, "Rooms") == "2", "same again")
  r.gmcp("Status", (STATUS:gsub("elven_ruins", "dragon_lair")))
  check(tile(r, "Rooms") == "1", "another theme")
  rv.go("n") rv.room("Lair", "s")
  rv.town() NOW = NOW + 6 * 3600
  rv.room("Dragon gate", "n,portal")
  check(tile(r, "Rooms") == "1", "the old one's time was up")

  -- 23. Start over
  rv.go("n") rv.room("Lair", "s")
  r.type("wev map new")
  check(tile(r, "Rooms") == "1" and badge(r) == "inside" and count(r.st("map"), "@") == 1, "starts again from here")
end

do                                           -- a step into a room with no way back is not that step
  local c = client({})
  c.settle()
  local v = walker(c)
  v.town() v.room("Gate", "e,portal")
  v.go("e") v.room("Pit", "n,s")
  check(tile(c, "Rooms") == "1" and badge(c) == "lost", "no way back: not where the step led")
end

-- 24. the clock and the count follow the server; another event's news leaves them alone
do
  local c = client({})
  c.settle()
  local v = walker(c)
  v.town() v.room("Ancient Dungeon", "e,portal,se")
  c.gmcp("Status", STATUS)
  NOW = NOW + 192
  c.gmcp("Status", '{ "remaining": 20700, "enemies": 57 }')
  check(tile(c, "Enemies") == "57" and tile(c, "Time") == "5 h 45 min", "a change: " .. c.st("map_tiles"))
  c.gmcp("Announce", TOMB)
  check(tile(c, "Enemies") == "57" and tile(c, "Floor") == "1 of 2", "a new announcement does not wipe where you are")
  NOW = NOW + 20700 - 600
  c.tick()
  check(c.st("map_tiles"):find("Time\t10 min\terror", 1, true) ~= nil, "ten minutes left, in red")
  NOW = NOW + 700
  c.tick()
  check(tile(c, "Time") == "over", "over")
end

-- 25. a floor larger than the view follows you
do
  local c = client({})
  c.settle()
  local v = walker(c)
  v.town() v.room("Gate", "e,portal")
  for i = 1, 30 do v.go("e") v.room("Hall " .. i, "e,w") end
  check(tile(c, "Rooms") == "31" and count(c.st("map"), "@") == 1 and count(c.st("map"), "E") == 0, "you stay in view")
  local grid = c.panel.tabs[2].widgets[5]
  local col = select(1, c.st("map"):match("[^\n]*@[^\n]*")):find("@", 1, true) - 1
  local row = 0
  for l in (c.st("map") .. "\n"):gmatch("([^\n]*)\n") do if l:find("@", 1, true) then break end row = row + 1 end
  grid.onHover(col, row)
  check(c.st("map_hover") == "Hall 30 @{dim}(e,w)@{}", "the room under the pointer: " .. c.st("map_hover"))
  grid.onHover(-1, -1)
  check(c.st("map_hover") == "", "and none when it leaves")
end

-- 26. THE CHART, verbatim from 'study patterns' on floor 2 (28 Dec 2026), and the room it was in
local PATTERN = [=[
Legend: [E] Entrance  [B] Boss  [T] Treasure  [P] Puzzle
        [M] Map  [S] Stairs  [.] Room  [X] You
--- Level 2 ---
                  [.]            
               [.][.][.][.]      
            [.][.][P][.][.][.][.]
               [.][.][.][.][.][.]
         [.][.][.][.][.][.][.]   
   [.]      [.][.][.][.][X][.][.]
   [.][.][.][.][.][S][T][.][.][.]
[.][.][.][.][.][.][.][.][.][.][.]
      [.][.][.][.][.][.][.]      
      [.][.][.]      [.]         
   [.][.][.]                     
         [B]
]=]
-- the two triggers' regexes, as Lua
local function study(c, text)
  for l in text:gmatch("([^\n]*)\n") do
    local floor = l:match("^%-%-%- Level (%d+) %-%-%-")
    if floor then c.triggers[1].run(floor) end
    if l:find("[", 1, true) and l:gsub(" *%[[A-Z.]%]", "") :find("^%s*$") then c.triggers[2].run((l:gsub("%s+$", ""))) end
  end
  c.settle()
end
do
  local c = client({})
  c.settle()
  local v = walker(c)
  v.town() v.room("Ancient Dungeon", "e,portal,se")
  v.go("e") v.room("Stone Stairway", "d,w")
  v.go("d") v.room("Landing", "s,u,w", 2)
  -- a few made-up rooms to the real one, which had these four exits
  v.go("s") v.room("Dusty crypt alcove", "n,sw,se,w", 2)
  check(tile(c, "Rooms") == "2", "two rooms before the pattern")
  study(c, PATTERN)
  check(tile(c, "Rooms") == "2 of 69", "the whole floor: " .. tostring(tile(c, "Rooms")))
  local map = c.st("map")
  check(count(map, "B") == 1 and count(map, "P") == 1 and count(map, "T") == 1 and count(map, "S") == 1 and count(map, "@") == 1, "boss, puzzle, treasure, stairs and you")
  check(count(map, "^") == 1, "the way up is where it was walked")
  -- where they lie from you: T is southwest, S west of that, as printed
  local g = {}
  for l in (map .. "\n"):gmatch("([^\n]*)\n") do g[#g + 1] = l end
  local yr, yc
  for i, l in ipairs(g) do local q = l:find("@", 1, true) if q then yr, yc = i, q end end
  check(g[yr + 2]:sub(yc - 2, yc - 2) == "T" and g[yr + 2]:sub(yc - 4, yc - 4) == "S", "treasure to the southwest")
  check(g[yr + 1]:sub(yc - 1, yc - 1) == "/", "with the way to it drawn")
  -- walking on fills it in, and the pattern's own room keeps its letter
  v.go("sw") v.room("Treasure Cache", "ne,e", 2)
  map = c.st("map")
  check(tile(c, "Rooms") == "3 of 69" and count(map, "M") == 1 and count(map, "T") == 0, "a step on it: " .. c.st("map_tiles"))
  -- the pointer over a room not visited
  local gridw
  for _, q in ipairs(c.panel.tabs[2].widgets) do if q.type == "colorgrid" then gridw = q end end
  local row, col = 0
  for l in (map .. "\n"):gmatch("([^\n]*)\n") do col = l:find("B", 1, true) if col then break end row = row + 1 end
  gridw.onHover(col - 1, row)
  check(c.st("map_hover") == "Boss @{dim}(on the pattern, not visited)@{}", "the boss under the pointer: " .. c.st("map_hover"))
  -- the other floor has none, and it comes through a restart
  c.disconnect()
  local saved = { map = c.own.map }
  local r = client({}, c.own)
  r.settle() r.connect()
  local rv = walker(r)
  rv.room("Ancient Dungeon", "e,portal,se")
  check(tile(r, "Rooms") == "2", "floor 1 is as it was")
  rv.go("e") rv.room("Stone Stairway", "d,w")
  rv.go("d") rv.room("Landing", "s,u,w", 2)
  check(tile(r, "Rooms") == "3 of 69" and count(r.st("map"), "B") == 1, "floor 2's pattern is kept")
  -- another dungeon does not inherit it
  rv.town() rv.room("Dragon gate", "n,portal")
  rv.go("n") rv.room("Steps", "s,d")
  rv.go("d") rv.room("Cave", "n,u", 2)
  check(tile(r, "Rooms") == "1" and count(r.st("map"), "B") == 0, "a new dungeon has no pattern yet")

  -- a pattern that cannot lie over what was walked is refused, not forced
  rv.go("n") rv.room("Cave mouth", "s,n", 2)
  for i = 1, 14 do rv.go("n") rv.room("Shaft " .. i, "s,n", 2) end
  study(r, PATTERN)
  check(tile(r, "Rooms") == "16" and r.said():find("does not fit", 1, true) ~= nil, "a pattern that does not fit is not used")
  -- lost on the floor: the pattern says where we are, if it can lie only one way
  local z = client({}, saved)
  z.settle() z.connect()
  local zv = walker(z)
  zv.room("Treasure Cache", "ne,e", 2)
  zv.room("Nowhere", "", 2)
  check(badge(z) == "lost", "lost")
  zv.room("Dusty crypt alcove", "n,sw,se,w", 2)
  study(z, PATTERN)
  check(badge(z) == "inside" and tile(z, "Rooms") == "3 of 69", "found")
end
-- lost before ever seeing the pattern, in a room not on the map: the pattern places both
do
  local c = client({})
  c.settle()
  local v = walker(c)
  v.town() v.room("Gate", "d,portal")
  v.go("d") v.room("Far west", "e,u", 2)
  -- the bottom row but one, walked from its west end: only one way to lay eleven in a row
  for i = 1, 9 do v.go("e") v.room("Row " .. i, "e,w", 2) end
  v.go("e") v.room("Far east", "w", 2)
  v.room("Dusty crypt alcove", "n,sw,se", 2)
  check(badge(c) == "lost" and tile(c, "Rooms") == "11", "lost in a room never mapped")
  study(c, PATTERN)
  check(badge(c) == "inside" and tile(c, "Rooms") == "12 of 69" and count(c.st("map"), "@") == 1, "the pattern places it: " .. c.st("map_tiles"))
end

-- lost with too little walked: the pattern could lie many ways, so it is not guessed
do
  local c = client({})
  c.settle()
  local v = walker(c)
  v.town() v.room("Gate", "d,portal")
  v.go("d") v.room("Landing", "e,u", 2)
  v.room("Dusty crypt alcove", "n,sw,se", 2)
  check(badge(c) == "lost", "lost")
  study(c, PATTERN)
  check(badge(c) == "lost" and tile(c, "Rooms") == "1", "a pattern that could lie many ways is not guessed at")
end

-- 27. floor 2 for real: rooms of Goran's second capture (28 Dec 2026, 07:45), laid the one way
-- they fit the pattern, and the end of it. The pattern's room has a number of its own (51668).
do
  local c = client({})
  c.settle()
  local v = walker(c)
  v.town()
  v.room("Shadowed vault crossing", "nw", 2)
  c.gmcp("Status", '{ "inside": 1, "type": "dungeon", "modifiers": [ "no_escape" ], "theme": "elven_ruins", "enemies": 10, "full": 1, "depth": 2, "remaining": 21900, "difficulty": "easy" }')
  v.go("nw") v.room("Damp passage crossing", "se,w", 2)
  v.go("w") v.room("Musty sanctum room", "ne,se,s,e", 2)
  v.go("s")
  c.hooks["Room.Info"]('{ "exits": { "se": 0, "sw": 0, "n": 0, "w": 0 }, "no_explorer": 0, "area": "Unknown", "name": "Shadowed crypt alcove - Level 2", "num": 51668 }')
  c.hooks["Room.Contents"]('{ "entry": 1, "full": 1, "items": [ { "type": "item", "count": 1, "name": "Swirling patterns of energy" } ] }')
  check(c.st("map_note"):find("study patterns", 1, true) ~= nil, "it says what the room is for")
  study(c, PATTERN)
  check(tile(c, "Rooms") == "4 of 69" and c.st("map_note") == "", "the real pattern over the real rooms: " .. c.st("map_tiles"))
  v.go("w") v.room("Shadowed vault corridor", "sw,e", 2)
  v.go("sw") v.room("Stone Stairway", "ne,u,w", 2)
  v.go("w") v.room("Dusty tomb tunnel", "se,n,e", 2)
  v.go("n") v.room("Echoing sanctum corridor", "ne,n,s", 2)
  v.go("ne") v.room("Cobwebbed passage pathway", "ne,n,sw,nw", 2)
  check(tile(c, "Rooms") == "9 of 69" and badge(c) == "inside", "on it all the way: " .. c.st("map_tiles"))
  check(count(c.st("map"), "^") == 1 and count(c.st("map"), "S") == 0 and count(c.st("map"), "M") == 1, "its stairs are the way up, where the pattern has them")
  -- an exit that names a number in there is still in there
  c.hooks["Room.Info"]('{ "exits": { "ne": 51668, "n": 0, "sw": 0, "nw": 0 }, "area": "Unknown", "name": "Cobwebbed passage pathway - Level 2", "num": 51667 }')
  check(badge(c) == "inside", "a numbered exit does not put us outside")

  -- the boss dies and the game puts you out
  c.gmcp("Status", '{ "remaining": -1 }')
  check(badge(c) == "finished" and tile(c, "Time") == nil, "finished: " .. c.st("map_head"))
  c.hooks["Room.Info"]('{ "exits": { "s": 18, "climb": 0 }, "no_explorer": 0, "area": "Frost Giant Lair and Ice Crevice", "name": "Icelands", "num": 12050 }')
  c.gmcp("Status", '{ "full": 1, "inside": 0 }')
  check(c.st("map_head") == "Elven ruins\tEasy, no escape\tfinished\tinfo" and tile(c, "Rooms") == "9 of 69", "the map can still be read: " .. c.st("map_head"))
  check(c.emitted[#c.emitted] == 'map.hold {"on":false}', "3S Map is let go")
  -- the next dungeon starts empty, whatever its first room looks like
  v.room("Shadowed vault crossing", "nw", 2)
  check(tile(c, "Rooms") == "1" and badge(c) == "inside", "the next one is a new map")
end

-- 28. the region, sent since 29 Dec 2026 (VERBATIM, Goran's capture, 04:02:14)
do
  local LAB = '{ "lines": [ "A @hazard rift@white: opens to a quarantined bio-lab!", "Mutated viral strains have infected all personnel and security systems.", "Contamination spreads as biohazard protocols fail catastrophically." ], "full": 1, "theme": "viral_containment", "realm": "science", "region": "Plains", "difficulty": "normal" }'
  local mud = {}
  local c = client(mud)
  c.settle()
  c.gmcp("Announce", LAB)
  check(c.st("facts"):find("^Region\tPlains\nDifficulty\tNormal\nAnnounced\t") ~= nil, "region on the card: " .. c.st("facts"))
  check(c.notes[1] == "World event: A hazard rift opens to a quarantined bio-lab! (Science, Plains, Normal)", "in the notification: " .. tostring(c.notes[1]))
  check(c.type("wev"):find("Science, Plains, Normal", 1, true) ~= nil and c.type("wev history"):find("Plains", 1, true) ~= nil, "in what is printed")
  local other = client(mud)
  other.settle()
  other.gmcp("Announce", (LAB:gsub("Plains", "Hills")))
  check(#other.notes == 1 and #decode(mud.events) == 2, "the same theme elsewhere is another event")
  -- listed by 0.2.0, which dropped the region: the replay at load is that event, not a new one
  local old = {}
  local a1 = client(old) ; a1.settle()
  a1.gmcp("Announce", (LAB:gsub('"region": "Plains", ', "")))
  check(a1.st("facts"):find("Region") == nil, "no region, no tile")
  client(old).gmcp("Announce", LAB)
  check(#decode(old.events) == 1, "an upgrade does not list it twice")
end

-- 29. what is OPEN, sent to everyone since 30 Dec 2026 (VERBATIM, Goran's capture: the three pages
-- of the login, and the list 964 s later when the primordial's time was up)
do
  local LOGIN = {
[=[{ "boss_token_ready_at": 0, "inside": 0, "boss_token_cooldown": 0, "next_portal_minutes": 120, "boss_token_remaining": { "normal": 690, "hard": 1005, "easy": 395, "extreme": 1340 }, "boss_token_earned": 0, "boss_token_reset_at": 0, "full": 1, "next_primordial_minutes": 300, "pages": 3, "boss_token_limits": { "normal": 690, "hard": 1005, "extreme": 1340, "easy": 395 }, "page": 1 }]=],
[=[{ "pages": 3, "portals": [ { "theme": "mirror_dimension", "region": "Eastern Chaos", "realm": "chaos", "remaining": 136346, "difficulty": "hard" }, { "theme": "reality_storm", "region": "Eastern Chaos", "realm": "chaos", "remaining": 124354, "difficulty": "hard" }, { "theme": "nightmare_realm", "region": "Western Chaos", "realm": "chaos", "remaining": 169390, "difficulty": "hard" } ], "page": 2, "full": 1 }]=],
[=[{ "token_legacy": 0, "token_earned": 0, "primordials": [ { "theme": "cybernetic_factory", "region": "Houston", "realm": "science", "remaining": 964, "overtime": 0, "difficulty": "easy", "name": "Axon, the Foundry Mind" } ], "token_remaining": { "normal": 690, "easy": 395, "hard": 1005 }, "token_limits": { "normal": 690, "hard": 1005, "easy": 395 }, "token_reset_at": 0, "token_cooldown": 0, "full": 1, "pages": 3, "token_ready_at": 0, "page": 3 }]=] }
  local LATER = [=[{ "primordials": [ ], "portals": [ { "theme": "mirror_dimension", "region": "Eastern Chaos", "realm": "chaos", "remaining": 135382, "difficulty": "hard" }, { "theme": "reality_storm", "region": "Eastern Chaos", "realm": "chaos", "remaining": 123390, "difficulty": "hard" }, { "theme": "nightmare_realm", "region": "Western Chaos", "realm": "chaos", "remaining": 168426, "difficulty": "hard" } ] }]=]
  local function login(c) for _, m in ipairs(LOGIN) do c.gmcp("Status", m) end end
  local mud, own = {}, {}
  local c = client(mud, own)
  c.settle() ; c.connect() ; login(c)
  local want = "Axon, the Foundry Mind\tprimordial - Houston, Science, Easy\t17 min\twarning\t#5FA8F5\n"
    .. "Reality storm\tEastern Chaos, Hard\t34 h 32 min\tsuccess\t#E0605A\n"
    .. "Mirror dimension\tEastern Chaos, Hard\t37 h 52 min\tsuccess\t#E0605A\n"
    .. "Nightmare realm\tWestern Chaos, Hard\t47 h 03 min\tsuccess\t#E0605A"
  check(c.st("open") == want, "open: the primordial, then the portals by what closes first:\n" .. c.st("open"))
  check(c.st("status") == "" and c.st("map_head") == "", "open: none of it on the Map tab: " .. c.st("status"))
  check(c.st("note") == "", "open: no 'none heard yet' over a list")
  check(c.st("tokens") == "Portal tokens\teasy 395, normal 690, hard 1005\t0 earned\nBoss tokens\teasy 395, normal 690, hard 1005, extreme 1340\t0 earned", "tokens, as the game's page has them: " .. c.st("tokens"))
  check(c.st("next") == "@{dim}Next portal in under 2 h 00 min, next primordial in under 5 h 00 min@{}", "next: " .. c.st("next"))
  c.settle()
  check(#c.notes == 0 and c.beeps == 0 and c.st("attention") == "", "open: what was open at login is not news")

  -- it counts down by itself, and after a restart; a message played back at load is not newer
  NOW = NOW + 600
  c.tick()
  check(c.st("open"):find("^Axon, the Foundry Mind\t[^\t]*\t7 min\terror") ~= nil, "open: counts down: " .. c.st("open"))
  local again = client(mud, own)
  check(again.st("open") == c.st("open"), "open: kept over a restart")
  login(again)
  check(again.st("open") == c.st("open"), "open: the replay at load does not turn the clock back")
  again.settle() ; again.settle()
  check(#again.notes == 0, "open: nor is it news")
  NOW = NOW + 364
  c.gmcp("Status", LATER)
  check(c.st("open"):find("Axon") == nil and c.st("open"):find("^Reality storm\t[^\t]*\t34 h 16 min") ~= nil, "open: the primordial's time is up: " .. c.st("open"))
  check(c.type("wev open"):find("Nightmare realm@{} - Western Chaos, Hard @{dim}(closes in 46 h 47 min)", 1, true) ~= nil, "open: printed")

  -- something opens: announced as always, and told once
  local NEW = LATER:gsub('"portals": %[', '"portals": [ { "theme": "viral_containment", "region": "Plains", "realm": "science", "remaining": 172800, "difficulty": "normal" },', 1)
  c.gmcp("Announce", '{ "lines": [ "A @hazard rift@white: opens to a quarantined bio-lab!" ], "full": 1, "theme": "viral_containment", "realm": "science", "region": "Plains", "difficulty": "normal" }')
  check(c.st("facts"):find("Closes") == nil, "open: announced, not listed yet: nothing claimed (" .. c.st("facts") .. ")")
  c.gmcp("Status", NEW) ; c.settle()
  check(#c.notes == 1 and c.beeps == 1, "open: one notification for it: " .. table.concat(c.notes, "|"))
  check(c.st("facts"):find("\nCloses in\t48 h 00 min$") ~= nil, "open: the announcement says when it closes: " .. c.st("facts"))
  -- its time is cut short, then it is gone from the list
  c.gmcp("Status", (NEW:gsub("172800", "840")))
  check(c.st("facts"):find("Closes in\t14 min\terror", 1, true) ~= nil, "open: the server's word goes: " .. c.st("facts"))
  c.settle() ; NOW = NOW + 5
  c.gmcp("Status", LATER)
  check(c.st("now") == "" and c.st("facts") == "" and #c.notes == 1, "open: closed, its announcement goes: " .. c.st("now"))
  check(c.type("wev history"):find("Viral containment", 1, true) ~= nil, "open: and stays in the history")
  -- one that opens with no announcement is told from the list, once for the MUD
  NOW = NOW + 600
  local BOSS = LATER:gsub('"primordials": %[ %]', '"primordials": [ { "theme": "cybernetic_factory", "region": "Houston", "realm": "science", "remaining": 1800, "overtime": 0, "difficulty": "easy", "name": "Axon, the Foundry Mind" } ]')
  c.gmcp("Status", BOSS)
  check(#c.notes == 1, "open: it waits for an announcement first")
  NOW = NOW + 3 ; c.settle()
  check(c.notes[2] == "Primordial: Axon, the Foundry Mind (Houston, Science, Easy)" and c.st("attention"):find("axon", 1, true) ~= nil, "open: none came, so the list tells it: " .. tostring(c.notes[2]))
  local d = client(mud) ; d.settle() ; d.connect() ; d.gmcp("Status", LATER) ; d.gmcp("Status", BOSS) ; d.settle()
  check(#d.notes == 0 and d.st("attention") ~= "", "open: another character's tab is lit, without a second notification")
  c.gmcp("Status", (BOSS:gsub('"overtime": 0', '"overtime": 1')))
  check(c.st("open"):find("Easy\tovertime\terror", 1, true) ~= nil, "open: overtime is said")
  -- nothing more from the server: what is past its time goes after a while
  c.gmcp("Status", BOSS) ; NOW = NOW + 1810 ; c.tick()
  check(c.st("open"):find("^Axon[^\n]*\tclosing\terror") ~= nil, "open: at its time it is closing")
  NOW = NOW + 300 ; c.tick()
  check(c.st("open"):find("Axon") == nil, "open: and then gone")
  c.gmcp("Status", '{ "primordials": [ ], "portals": [ ] }')
  check(c.st("open") == "" and c.st("attention") == "" and c.type("wev open"):find("nothing is open", 1, true) ~= nil, "open: nothing open, and the light is out")

  -- tokens, once some are earned
  c.gmcp("Status", '{ "boss_token_remaining": { "normal": 690, "hard": 1005, "easy": 275, "extreme": 1340 }, "boss_token_earned": 120 }')
  check(c.st("tokens"):find("\nBoss tokens\teasy 275, normal 690, hard 1005, extreme 1340\t120 earned", 1, true) ~= nil, "tokens: " .. c.st("tokens"))
  check(c.st("status") == "", "tokens: not on the Map tab")

  -- 'worldevent' goes out once for every login, never for a reload
  local g = {}
  local q = client({}, g)
  login(q) ; q.settle() ; q.gmcp("Status", LATER) ; q.settle()
  check(#q.sends == 0, "login: a plugin loaded while playing sends nothing")
  q.connect() ; q.settle()
  check(#q.sends == 0, "login: not at the name prompt either")
  login(q) ; q.settle() ; q.gmcp("Status", LATER) ; q.settle()
  check(#q.sends == 1 and q.sends[1] == "worldevent", "login: once, when the character is in: " .. table.concat(q.sends, ","))
  q.connect() ; login(q) ; q.settle()
  check(#q.sends == 2, "login: again after a relogin")
  q.type("wev login off") ; q.connect() ; login(q) ; q.settle()
  check(#q.sends == 2 and g.login == "0" and q.type("wev login"):find("login is off", 1, true) ~= nil, "login: switched off")

  -- the newest announcement still open is the one shown
  local two = client({})
  two.settle() ; two.connect() ; two.gmcp("Status", LATER)
  two.gmcp("Announce", '{ "lines": [ "One." ], "theme": "reality_storm", "realm": "chaos", "region": "Eastern Chaos", "difficulty": "hard" }')
  NOW = NOW + 60
  two.gmcp("Announce", '{ "lines": [ "Two." ], "theme": "viral_containment", "realm": "science", "region": "Plains", "difficulty": "normal" }')
  NOW = NOW + 60 ; two.gmcp("Status", LATER)
  check(two.st("now"):find("^Reality storm") ~= nil, "open: the later one closed, the earlier is shown: " .. two.st("now"))

  -- THE NEXT ONES. 'worldevent' as Goran saw it 68 minutes after the login above (VERBATIM)
  local n = client({})
  local function page(text)
    for _, l in ipairs(text) do
      for _, t in ipairs(n.triggers) do
        local word = t.pattern:match("Next (.-) in under")
        if word then
          local a, u = l:match("^%s*Next " .. word .. " in under (%d+) (%a+)")
          if a then t.run(a, (u:gsub("s$", ""))) end
        end
      end
    end
  end
  n.settle() ; n.connect() ; login(n)
  NOW = NOW + 68 * 60 ; n.tick()
  check(n.st("next"):find("Next portal in under 52 min, next primordial in under 3 h 52 min", 1, true) ~= nil, "next: counted down from the login: " .. n.st("next"))
  page{ "  Next portal build in under 30 minutes.", "  No Primordials are active.", "  Next Primordial in under 4 hours." }
  check(n.st("next"):find("Next portal in under 30 min, next primordial in under 3 h 52 min", 1, true) ~= nil, "next: the page's tighter word is taken, its looser one is not: " .. n.st("next"))
  check(n.type("wev open"):find("Next portal in under 30 min", 1, true) ~= nil, "next: printed")
  -- one opens: how long until the one after is not known; the primordial's wait goes on
  n.gmcp("Status", NEW)
  check(n.st("next") == "@{dim}Next primordial in under 3 h 52 min@{}", "next: a portal opened: " .. n.st("next"))
  n.gmcp("Status", '{ "next_portal_minutes": 180 }')
  check(n.st("next"):find("Next portal in under 3 h 00 min", 1, true) ~= nil and n.st("open") ~= "", "next: until the server says: " .. n.st("next"))
  NOW = NOW + 4 * 3600 ; n.tick()
  check(n.st("next") == "", "next: past its time it is left out")
  n.gmcp("Status", '{ "primordials": [ ], "portals": [ ] }')
  check(n.st("open") == "" and n.st("open_any") == "1" and n.st("next") == "@{dim}Nothing is open.@{} ", "next: nothing open, and it says so")

  -- THE MAP. Logging in again does not touch it, inside or out of the dungeon
  local m = client({})
  m.settle() ; m.connect() ; login(m)
  local v = walker(m)
  v.town()
  v.room("Ancient Dungeon", "s,portal", 1)
  m.gmcp("Status", '{ "inside": 1, "type": "dungeon", "modifiers": [ "no_escape" ], "theme": "elven_ruins", "enemies": 59, "full": 1, "depth": 2, "remaining": 20892, "difficulty": "easy" }')
  v.go("s") v.room("Dusty hall", "n,e", 1)
  local function map() return tile(m, "Rooms") .. " " .. m.st("map_head") .. " " .. tile(m, "Time") .. " " .. tile(m, "Enemies") end
  local before = map()
  m.gmcp("Status", LATER)
  check(map() == before, "map: a change in the lists leaves it alone: " .. map())
  m.connect() ; login(m)
  check(tile(m, "Rooms") == "2" and m.st("status") == "", "map: logged in outside, the walked rooms stay: " .. m.st("map_tiles"))
  -- in pages, inside: the dungeon's fields on the first, the lists after
  m.gmcp("Status", '{ "inside": 1, "type": "dungeon", "theme": "elven_ruins", "enemies": 40, "full": 1, "pages": 3, "page": 1, "depth": 2, "remaining": 20000, "difficulty": "easy" }')
  m.gmcp("Status", LOGIN[2]) ; m.gmcp("Status", LOGIN[3])
  check(tile(m, "Rooms") == "2" and tile(m, "Enemies") == "40" and m.st("map_head"):find("^Elven ruins\tEasy") ~= nil, "map: the pages after the first do not blank the dungeon: " .. m.st("map_tiles"))
  m.connect()
  m.gmcp("Status", '{ "inside": 1, "type": "dungeon", "theme": "ancient_tomb", "enemies": 70, "full": 1, "pages": 3, "page": 1, "depth": 2, "remaining": 21600, "difficulty": "hard" }')
  m.gmcp("Status", LOGIN[2]) ; m.gmcp("Status", LOGIN[3])
  check(m.st("map") == "", "map: the old dungeon's rooms go")
  walker(m).room("Ancient Dungeon", "e,portal", 1)
  check(tile(m, "Rooms") == "1" and m.st("map_head"):find("^Ancient tomb\tHard") ~= nil, "map: another dungeon in pages still starts a new map: " .. m.st("map_head") .. m.st("map_tiles"))
end

print(string.format("%d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
