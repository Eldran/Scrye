-- Harness for 3s-worldevents.
--
-- The announcement is the first one seen (27 Dec 2026, 20:40:31): its text is VERBATIM from the
-- transcript and its field names from Scrye's shape memory. How the server fills them was not
-- kept: "theme" and the split between fields and lines are a GUESS, so both ways round are
-- tested. WorldEvent.Status has never been seen; its payload here is made up.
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

local function kv(data)
  return { data = data, get = function(k) return data[k] end, set = function(k, v) data[k] = v end }
end
-- one character: its own store, the MUD's shared one
local function client(shared, own)
  local c = { printed = {}, state = {}, notes = {}, beeps = 0, hooks = {}, timers = {}, own = own or {}, alias = nil }
  local host = {
    id = "3s-worldevents", api = "1.29",
    print = function(x) c.printed[#c.printed + 1] = tostring(x) end,
    json = { decode = decode, encode = encode },
    onGmcp = function(pkg, fn) c.hooks[pkg] = fn end,
    onConnect = function(fn) c.connect = fn end,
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
check(a.st("now") == "" and a.st("past") == "", "and draws no rows")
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

-- 3. a second character hears the same one, and it is one event
local b = client(shared)
b.settle()
check(b.st("now"):find("Undead tower", 1, true) ~= nil, "another character sees the list")
NOW = NOW + 2
b.gmcp("Announce", TOWER)
check(#b.notes == 0 and b.beeps == 0, "no second notification")
check(#decode(shared.events) == 1, "listed once")

-- 4. the same tower another day is a new event
NOW = NOW + 86400
b.gmcp("Announce", TOWER)
check(#decode(shared.events) == 2 and #b.notes == 1, "the same announcement a day later counts")
check(b.st("past"):find("Undead tower", 1, true) ~= nil and b.st("past_note") == "1", "the first is under Earlier")

-- 5. time moves on; the first character's panel picks up what the second heard
NOW = NOW + 12 * 60
a.tick()
check(a.st("now"):find("\t12 min ago\t", 1, true) ~= nil, "12 min ago")
check(a.st("past") ~= "", "the other's event arrived on the tick")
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
check(#d.notes == 0 and d.beeps == 0, "a replayed event does not notify")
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

-- 9. a message with nothing in it is kept, not shown
e.gmcp("Announce", '{ "full": 1 }')
check(e.st("now"):find("^A b c") ~= nil and #e.notes == 3, "an empty announcement is no event")
check(e.type("wev raw"):find('{ "full": 1 }', 1, true) ~= nil, "but 'wev raw' has it")
e.gmcp("Announce", "not json")
check(#e.notes == 3, "nor is a broken one")

-- 10. Status: whatever it is, under its own names; changes merge, a snapshot starts over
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

-- 13. an earlier event opens and closes on a click
check(a.st("past"):find("@{click=wev show 2}Undead tower@{}", 1, true) ~= nil, "a past event is a link")
a.type("wev show 2")
check(a.st("past"):find("| A dark gateway", 1, true) ~= nil, "opened")
a.type("wev show 2")
check(a.st("past"):find("| ", 1, true) == nil, "closed")
check(a.type("wev show 99"):find("no event 99", 1, true) ~= nil, "a number not in the list")

-- 14. printing
local h = a.type("wev history")
check(select(2, h:gsub("Undead tower", "")) == 2 and h:find("Invasion - Chaos, Hard", 1, true) ~= nil, "history lists them all")
check(a.type("wev"):find("Invasion", 1, true) ~= nil, "'wev' is the latest")
check(a.type("wev nonsense"):find("no such command: nonsense", 1, true) ~= nil, "a wrong command says so")

-- 15. the list is bounded
for i = 1, 70 do NOW = NOW + 600; a.gmcp("Announce", '{ "theme": "e' .. i .. '" }') end
check(#decode(shared.events) == 50, "fifty events kept")

print(string.format("%d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
