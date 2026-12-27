-- Harness for Map 3K (3k-map) and Farmer 3K (3k-farmer), loaded together the way a client runs
-- them: one bus, one state tree, the Mip.* packages in and commands out. Both are generated from
-- the 3S plugins (tools/derive_3k.py), whose own harnesses cover everything they share; what is
-- tested here is the feed's translation and what is 3K's alone.
--
-- What each frame holds and when it is sent follows https://3k.org/resources/mip-reference/ (read
-- 26 Dec 2026). No capture of a whole walk exists yet.

local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGINS = HERE .. "../../src/Scrye.App/plugins/"

local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end

-- ---- a real JSON codec, because phase 1 round-trips its store through it ----
local function encode(v)
  local t = type(v)
  if t == "number" then return tostring(v) end
  if t == "boolean" then return tostring(v) end
  if t == "nil" then return "null" end
  if t == "string" then return '"' .. v:gsub('[\\"]', '\\%0'):gsub('\n', '\\n') .. '"' end
  if t ~= "table" then error("cannot encode " .. t) end
  local n = 0
  for _ in pairs(v) do n = n + 1 end
  if n == #v and n > 0 then
    local out = {}
    for _, x in ipairs(v) do out[#out + 1] = encode(x) end
    return "[" .. table.concat(out, ",") .. "]"
  end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do
    local val = v[k] ; if val == nil then val = v[tonumber(k)] end
    out[#out + 1] = encode(k) .. ":" .. encode(val)
  end
  return "{" .. table.concat(out, ",") .. "}"
end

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
        local k = value() ; ws() ; pos = pos + 1        -- past ':'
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

-- ---- one client, two plugins ----
local hosts, state, sent, printed, shared, stores
local function dispatch(what, ...) for _, h in ipairs(hosts) do for _, fn in ipairs(h[what]) do fn(...) end end end
local function set(path, v)
  if state[path] == v then return end
  state[path] = v
  for _, h in ipairs(hosts) do for _, w in ipairs(h.watch) do
    if path == w.path or path:sub(1, #w.path + 1) == w.path .. "." then w.fn(v, path) end
  end end
end
local function send(s) sent[#sent + 1] = s ; dispatch("command", s) end
local function gmcp(pkg, t)
  local json = encode(t)
  for _, h in ipairs(hosts) do for _, g in ipairs(h.gmcp) do if g.pkg == pkg then g.fn(json, pkg) end end end
end
local function store_of(t)
  return { get = function(k) return t[k] end, set = function(k, v) t[k] = v end, delete = function(k) t[k] = nil end,
           setMany = function(m) for k, v in pairs(m) do t[k] = v end end }
end
local function plugin(id)
  local h = { id = id, gmcp = {}, watch = {}, events = {}, prompt = {}, command = {}, connect = {}, disconnect = {},
              idle = {}, line = {}, triggers = {}, aliases = {}, timers = {}, every = {}, n = 0 }
  hosts[#hosts + 1] = h
  stores[id] = stores[id] or {} ; shared[id] = shared[id] or {}
  local function add(list) return function(fn) list[#list + 1] = fn end end
  scrye = {
    id = id, api = "1.29", json = { encode = encode, decode = decode },
    print = function(s) printed[#printed + 1] = tostring(s) end, notify = function() end, send = send,
    store = store_of(stores[id]), shared = store_of(shared[id]),
    onGmcp = function(pkg, fn) h.gmcp[#h.gmcp + 1] = { pkg = pkg, fn = fn } end,
    watch = function(path, fn) h.watch[#h.watch + 1] = { path = path, fn = fn } end,
    on = function(ev, fn) h.events[#h.events + 1] = { ev = ev, fn = fn } end,
    emit = function(ev, data)
      for _, o in ipairs(hosts) do for _, e in ipairs(o.events) do if e.ev == ev then e.fn(data, ev, id) end end end
    end,
    onConnect = add(h.connect), onDisconnect = add(h.disconnect), onIdle = add(h.idle),
    onLine = add(h.line), onCommand = add(h.command), onPrompt = add(h.prompt),
    addAlias = add(h.aliases), addTrigger = add(h.triggers), addPanel = function(p) h.panel = p end,
    getVariable = function() return nil end,
    getState = function(k) return state[k] end, setState = function(k, v) set(k, v) end,
    after = function(secs, fn) h.n = h.n + 1 ; h.timers[h.n] = { left = secs, fn = fn } ; return h.n end,
    every = function(_, fn) h.every[#h.every + 1] = fn ; return "e" .. #h.every end,
    cancel = function(i) h.timers[i] = nil end,
  }
  dofile(PLUGINS .. id .. "/main.lua")
  return h
end
local function tick(n)
  for _ = 1, n or 1 do for _, h in ipairs(hosts) do
    for _, fn in ipairs(h.every) do fn() end
    local due = {}
    for i, t in pairs(h.timers) do t.left = t.left - 1 ; if t.left <= 0 then due[#due + 1] = i end end
    table.sort(due)
    for _, i in ipairs(due) do local t = h.timers[i] ; if t then h.timers[i] = nil ; t.fn() end end
  end end
end
local function said(text) for _, p in ipairs(printed) do if p:find(text, 1, true) then return true end end return false end
local function count(cmd) local n = 0 ; for _, s in ipairs(sent) do if s == cmd then n = n + 1 end end return n end

local M, F
local function mapk(a) M.aliases[1].run(a) end
local function farmk(a) F.aliases[1].run(a) end
-- a trigger by the start of its line, for the patterns the shim adds (a marker line, a kill)
local function line(kind, ...)
  local want = { mob = "=M=", player = "=P=", blow = "killing blow", nogo = "You cannot go" }
  for _, h in ipairs(hosts) do for _, t in ipairs(h.triggers) do
    if t.pattern:find(want[kind], 1, true) then
      if kind == "blow" and not t.pattern:find("%(\\S%+%)") then t.run((select(2, ...))) else t.run(...) end
    end
  end end
end
local function prompt() dispatch("prompt") end
-- the world: num -> { name, exits = { dir = num }, things }
local W = {
  [100] = { "Town square",  { n = 101, enter = 200 } },
  [101] = { "North street", { s = 100 } },
  [200] = { "Forest edge",  { n = 201, out = 100 } },
  [201] = { "Deep forest",  { s = 200, e = 202 }, { { "npc", "Knight", "An Honorable Knight" } } },
  [202] = { "Glade",        { w = 201 } },
}
local at
local haa = true
local function show(num)
  at = num
  local ex = {}
  for d in pairs(W[num][2]) do ex[d] = 0 end
  if num > 0 then gmcp("Mip.Room", { num = num, name = W[num][1], exits = ex }) end   -- no number: no frame
  gmcp("Mip.Exits", { exits = ex })
  for _, t in ipairs(W[num][3] or {}) do
    if haa then gmcp("Mip.Thing", { type = t[1] == "npc" and "monster" or t[1], key = t[2], name = t[3] })
    else line(t[1] == "player" and "player" or "mob", t[3]) end
  end
  prompt()
end
local function land(d) local to = W[at][2][d] ; if to then show(to) else line("nogo", d) ; prompt() end end
local function walk(d) send(d) ; land(d) end
local function client(keep)
  hosts, state, sent, printed = {}, {}, {}, {}
  if not keep then shared, stores = {}, { ["3k-map"] = { fast = "0", rating = "0" } } end
  set("character.health.current", 900) ; set("character.health.max", 1000)
end
local function both(keep) client(keep) ; M = plugin("3k-map") ; F = plugin("3k-farmer") end
local function stored(num)
  mapk("save")
  for _, r in ipairs(decode(shared["3k-map"].rooms).rooms) do if r.num == num then return r end end
end

-- 1. rooms by number, links by walking, areas by hand
both()
show(100)
mapk("area Town")
walk("n") ; walk("s")
check(stored(101).area == "Town", "a room walked into is in the area it was entered from")
check(stored(100).walked.n == 101 and stored(101).walked.s == 100, "links are learned by walking, each way")
mapk("border enter")
walk("enter")
check(stored(200).area == "Unknown", "a new room behind a border is not in the area")
mapk("area Forest")
walk("n") ; walk("e") ; walk("w")
check(stored(201).area == "Forest" and stored(202).area == "Forest" and stored(100).area == "Town", "naming a room does not touch the ones already named")
check(state["plugin.3k-map.areabox"] == "Forest", "the area box shows where you are")
mapk("area forest") ; check(stored(201).area == "Forest", "an area typed in other case is the same area")
mapk("area all Greenwood")
check(stored(200).area == "Greenwood" and stored(202).area == "Greenwood" and stored(100).area == "Town", "'area all' names this map and no other")
show(101) ; W[300] = { "Void", {} } ; show(300)
check(stored(300).area == "Unknown", "a teleport takes no area with it")
show(100) ; gmcp("Mip.Room", { num = 0, name = "Nowhere", exits = {} })
check(stored(0) == nil, "a room with number 0 is not mapped")
check(not said("the server would not say"), "a link learned by walking is not remarked on every time")

-- naming ground already walked: up to the borders, whichever side of the door they were set on
both() ; show(100) ; W[200][2].w = 100 ; W[100][2].e = 200
walk("n") ; walk("s") ; walk("e") ; walk("n") ; walk("s") ; walk("w") ; walk("e")
printed = {} ; farmk("start") ; check(said("mapk border") and said("mapk area all"), "an unnamed area: the Farmer says how to name it")
mapk("border w") ; mapk("area all Forest")
check(stored(200).area == "Forest" and stored(201).area == "Forest" and stored(100).area == "Unknown", "'area all' stops at a border")
walk("w") ; mapk("area all Town")
check(stored(100).area == "Town" and stored(101).area == "Town" and stored(200).area == "Forest", "and the other side is named on its own")
walk("e") ; printed = {} ; farmk("start") ; check(not said("is in no named area") and state["plugin.3k-farmer.status"]:find("Forest"), "then the Farmer starts there")
both() ; show(100) ; walk("e") ; walk("w") ; mapk("border e") ; walk("e") ; mapk("area all Forest")
check(stored(100).area == "Unknown", "a border set on the far side of the door cuts too")
W[200][2].w = nil ; W[100][2].e = nil

-- typed faster than the rooms arrive: every step still teaches, a refused one teaches nothing
both() ; show(200) ; mapk("area Forest")
send("n") ; send("e") ; send("w") ; land("n") ; land("e") ; land("w")
check(stored(200).walked.n == 201 and stored(201).walked.e == 202 and stored(202).walked.w == 201, "three quick steps teach three links")
check(stored(202).area == "Forest", "and keep the area")
W[201][2].nw = 999 ; show(201) ; W[201][2].nw = nil
send("nw") ; send("s") ; land("nw") ; land("s")
check(stored(201).walked.nw == nil and stored(201).walked.s == 200, "a refused step is not pinned on the next arrival")

-- a dark room lists no exits, and does not lose the ones it has
gmcp("Mip.Room", { num = 201, name = "It is dark", exits = {} }) ; prompt()
check(stored(201).exits.e == 0 and stored(201).walked.e == 202, "a dark visit keeps a room's exits and links")

-- a room with no number sends only its exits: the room after it is not pinned on the way in
W[0] = { "Mist", { u = 202, d = 200 } } ; W[200][2].d = 0
show(200) ; send("d") ; show(0) ; send("u") ; show(202)
check(stored(200).walked.d == nil and said("this room has no number"), "through an unnumbered room: no false link, and it says so")
show(200) ; send("n") ; gmcp("Mip.Exits", { exits = { n = 0, out = 0, d = 0 } }) ; prompt() ; land("n")
check(stored(200).walked.n == 201 and stored(201).area == "Forest", "this room's own exits repeated while a move is out change nothing")
W[0] = nil ; W[200][2].d = nil

-- 2. another character's newer area name wins over an older one
do
  local doc = decode(shared["3k-map"].rooms)
  for _, r in ipairs(doc.rooms) do if r.num == 202 then r.area = "Elfwood" ; r.arev = 9 elseif r.num == 201 then r.area = "Old" ; r.arev = 0 end end
  shared["3k-map"].rooms = encode(doc) ; shared["3k-map"].rev = "other.1"
  for k in pairs(shared["3k-map"]) do if k ~= "rooms" then shared["3k-map"][k] = "other.1" end end
  tick(1)
  check(stored(202).area == "Elfwood", "a newer name from another character is taken")
  check(stored(201).area == "Forest", "an older one is not")
end

-- 3. the sweep of an area: does not take a border, learns the ways back
both() ; mapk("assume off")
show(200) ; mapk("area Forest") ; mapk("border out")
sent = {}
mapk("explore area")
check(said("Stopping after 100 new rooms"), "a sweep with no number says it has a limit")
for _ = 1, 40 do local c = sent[#sent] ; if not c or not W[at][2][c] or #sent == F.seen then break end F.seen = #sent ; land(c) end
check(stored(202) and count("out") == 0, "the sweep finds the area and leaves the border alone")
check(stored(202).walked.w == 201 and stored(201).walked.s == 200, "and walks every exit back, since only walking tells")
check(said("explore finished"), "it finishes")

both() ; show(100) ; mapk("area Town") ; mapk("explore all") ; mapk("stop")
check(not said("Stopping after 100"), "only a sweep of an area is limited")
do      -- a corridor longer than the limit
  local keep = W ; W = {}
  for i = 1, 130 do W[1000 + i] = { "Tunnel", { e = 1001 + i, w = 999 + i + 1 - 1 } } end
  both() ; show(1010) ; mapk("area Tunnel") ; mapk("border w") ; sent = {}
  mapk("explore area")
  for _ = 1, 400 do local c = table.remove(sent, 1) ; if not c then break end ; land(c) end
  check(said("budget of 100 new room(s) reached"), "the limit holds")
  W = keep
end

-- 4. HAA is turned on once a login, after the first room
check(count("3klient HAA on") == 0, "not again while exploring")
both() ; check(count("3klient HAA on") == 0, "nothing sent at load")
show(200) ; show(201) ; check(count("3klient HAA on") == 1, "turned on by the first room, once")
send("3klient HAA off") ; show(200) ; check(count("3klient HAA on") == 2, "and again after a new login's handshake")

-- 5. a patrol: swings by HAA's word, one fight at a time, and goes on after the kill
local function patrol_ready()
  both() ; show(200) ; mapk("area Forest") ; mapk("border out") ; mapk("off")
  walk("n") ; walk("e") ; walk("w") ; walk("s")
end
patrol_ready()
farmk("start") ; sent = {}
for _ = 1, 6 do tick(1) ; if #sent > 0 then break end end
check(sent[1] == "n", "the patrol walks: " .. tostring(sent[1]))
sent = {} ; land("n")
check(sent[1] == "kill knight", "and swings by the name the MUD knows: " .. tostring(sent[1]))
sent = {} ; set("enemy.name", "An Honorable Knight") ; set("enemy.health", 100) ; set("combat.round", 1)
for r = 2, 12 do tick(1) ; set("combat.round", r) ; set("enemy.health", 100 - 8 * r) ; prompt() end
check(#sent == 0, "nothing is sent during a fight")
W[201][3] = nil
line("blow", "You", "An Honorable Knight") ; prompt()       -- enemy.name still names the dead
for _ = 1, 6 do tick(1) end
check(sent[1] == "e" or sent[1] == "s", "after the kill it walks on, though MIP still names the dead: " .. tostring(sent[1]))
check(count("kill knight") == 0, "and does not swing at the corpse's name")
farmk("stop")

-- 6. a player in the room: hands off
W[201][3] = { { "npc", "Knight", "An Honorable Knight" }, { "player", "bob", "Bob the Mage" } }
patrol_ready() ; farmk("start") ; for _ = 1, 6 do tick(1) end ; sent = {} ; land("n")
check(count("kill knight") == 0, "a player in the room: nothing is attacked")

-- 7. no HAA: the display markers do
haa = false
W[201][3] = { { "npc", "Knight", "An Honorable Knight" } }
patrol_ready() ; farmk("start") ; for _ = 1, 6 do tick(1) end ; sent = {} ; land("n")
check(sent[1] == "kill knight", "=M= lines give the roster when HAA does not: " .. tostring(sent[1]))
gmcp("Mip.Room", { num = 201, name = "Deep forest", exits = { s = 0, e = 0 } })
line("mob", "A shadow") ; gmcp("Mip.Thing", { type = "monster", key = "Knight", name = "An Honorable Knight" }) ; line("mob", "An Honorable Knight, late") ; prompt()
check(not (state["plugin.3k-farmer.roster"] or ""):find("shadow") and not state["plugin.3k-farmer.roster"]:find("late"), "once HAA speaks, the markers are left out")
W[201][3] = nil
both() ; show(200) ; for _ = 1, 5 do walk("n") ; walk("s") end
check(said("nothing will be fought"), "neither: it says so")
haa = true

-- 8. a look sends the things again without the number; a missed prompt is made good
W[201][3] = { { "npc", "Knight", "An Honorable Knight" } }
patrol_ready() ; walk("n")
gmcp("Mip.Exits", { exits = { s = 0, e = 0 } }) ; prompt()
check((state["plugin.3k-farmer.roster"] or ""):find("Knight"), "the heartbeat repeating the exits does not empty the roster")
gmcp("Mip.Exits", { exits = { s = 0, e = 0 } }) ; gmcp("Mip.Thing", { type = "monster", key = "rat", name = "A rat" }) ; prompt()
check(state["plugin.3k-farmer.roster"]:find("rat") and not state["plugin.3k-farmer.roster"]:find("Knight"), "a look replaces it")
W[201][3] = nil
patrol_ready() ; walk("n")
farmk("start") ; sent = {}
W[202][3] = { { "npc", "rat", "A rat" } }
gmcp("Mip.Room", { num = 201, name = "Deep forest", exits = { s = 0, e = 0 } })
gmcp("Mip.Thing", { type = "monster", key = "rat", name = "A rat" })
tick(3)
check(count("kill rat") == 1, "a room whose prompt was never flagged is read after two seconds")
W[202][3] = nil

-- 9. XP: rounded, so a rate and a level, nothing per kill
both() ; show(200)
gmcp("Mip.XP", { xp = 1000000, start = 900000, next = 1100000, level = 23 })
farmk("") ; check(said("level 23, 50%") and said("rate after 10m"), "level progress, and no rate from one number")
tick(1200) ; gmcp("Mip.XP", { xp = 1100000, start = 900000, next = 1100000, level = 23 })
printed = {} ; farmk("") ; check(said("~300"), "a rate over the twenty minutes")

gmcp("Mip.XP", { xp = 482615152, start = 47000, next = 67000, level = 17 })
printed = {} ; farmk("") ; check(said("level 17, enough for the next") and not said("%"  .. "%"), "far past the next level's cost: says so, no silly percentage")

-- a name of several words, as captured (Keyser, 26 Dec 2026)
W[201][3] = { { "npc", "Johney the Little Boy", "Johney the little boy (Pinnacle)" } }
patrol_ready() ; farmk("start") ; for _ = 1, 6 do tick(1) end ; sent = {} ; land("n")
check(sent[1] == "kill boy", "a name of several words is swung at by its last: " .. tostring(sent[1]))
line("nogo", "x") ; set("enemy.name", "Johney the little boy") ; set("enemy.health", 90)
W[201][3] = nil ; line("blow", "You", "Johney the little boy") ; sent = {} ; prompt() ; for _ = 1, 6 do tick(1) end
check(count("kill boy") == 0 and count("kill little") == 0, "and leaves the roster when killed, the bracket notwithstanding")

-- 10. without Map 3K the Farmer says what is missing
client() ; F = plugin("3k-farmer") ; show(200) ; show(201) ; show(202)
check(said("the Farmer needs it"), "no Map 3K: said")

-- 12. areas from the MUD's own 'rating'
local shown = {}
local function text(s)      -- a line of output: every plugin may hide it
  local hide = false
  for _, h in ipairs(hosts) do for _, fn in ipairs(h.line) do if fn(s) == false then hide = true end end end
  if not hide then shown[#shown + 1] = s end
end
local function rating(name)
  text("AREA NAME: " .. name .. " [Tiro]")
  text("AREA RATING -> Be on Guard")
  text("Monster class range since inception: 92 to 17,402,859")
  text("Monster class range for this boot  : 5,513 to 7,231,703  (Average: 4,308,442)")
  text("> ") ; prompt()
end
local AREA = { [100] = "Pinnacle", [101] = "Pinnacle", [200] = "Chess Board", [201] = "Chess Board", [202] = "Chess Board" }
local function rated() client() ; stores["3k-map"].rating = nil ; M = plugin("3k-map") ; F = plugin("3k-farmer") ; shown = {} end
rated()
show(100) ; check(count("rating") == 1, "a new room is asked about") ; rating("Pinnacle")
check(stored(100).area == "Pinnacle" and stored(100).rated == true, "and takes the name, without the bracket")
check(#shown == 0, "the answer and its prompt are hidden: " .. table.concat(shown, " | "))
walk("n") ; rating("Pinnacle") ; walk("s") ; check(count("rating") == 2, "a room asked about once is not asked again")
walk("enter") ; rating("Chess Board") ; check(stored(200).area == "Chess Board" and stored(100).area == "Pinnacle", "another area: its own name, no border needed")
check((state["plugin.3k-farmer.status"] or ""):find("Chess Board") or F, "the farmer hears")
farmk("start") ; check(not said("is in no named area"), "and can start there")
farmk("stop")
send("rating") ; rating("Chess Board") ; check(#shown == 5, "typed by you, it is shown")
-- typed ahead: the question would be answered in the wrong room, so it is not asked there
rated() ; show(200) ; rating("Chess Board") ; sent = {}
send("n") ; send("e") ; land("n") ; check(count("rating") == 0, "not asked with a move on its way")
land("e") ; check(count("rating") == 1, "asked where the walk ends") ; rating("Chess Board")
-- an answer that comes after you left is about the room it was asked in
W[201][2].u = 100 ; show(201) ; send("u") ; rating("Chess Board") ; land("u") ; rating("Pinnacle")
check(stored(201).area == "Chess Board" and stored(100).area == "Pinnacle", "an answer goes to the room it was asked in")
W[201][2].u = nil
-- your own name stays, until you give it back
mapk("area Home") ; show(100) ; send("rating") ; rating("Pinnacle") ; check(stored(100).area == "Home", "a name you gave stays")
mapk("area auto") ; rating("Pinnacle") ; check(stored(100).area == "Pinnacle", "'area auto' asks the MUD again")
-- town and the realms: one line, no name
local function no_area() text("AREA RATING -> Caution is Advised [Mud]") ; text("> ") ; prompt() end
rated() ; show(100) ; no_area() ; walk("n") ; no_area() ; walk("s") ; walk("enter") ; rating("Chess Board")
check(stored(100).area == "Unknown" and stored(100).rated and stored(200).area == "Chess Board", "town is no area, and the area off it has its name")
check(#shown == 0, "the one-line answer is hidden too: " .. table.concat(shown, " | "))
tick(6) ; W[300] = { "Road", { w = 200 } } ; W[200][2].w = 300 ; walk("w") ; no_area() ; tick(6)
check(stored(300).area == "Unknown", "stepping out of an area into a realm leaves the area's name behind")
check(not said("does not answer 'rating'"), "and it counts as an answer")
printed = {} ; farmk("start") ; check(said("is in no named area"), "the Farmer does not start there")
printed = {} ; mapk("explore area") ; check(said("Stopping after 100"), "a sweep of a realm has a limit") ; mapk("stop")
W[300] = nil ; W[200][2].w = nil

-- a realm's name stays with the realm when the room it is filed under turns out to be an area's
rated() ; stores["3k-map"].rating = "0" ; mapk("rating off")
show(200) ; walk("n") ; mapk("name Chaos realm") ; walk("s")
mapk("rating on") ; rating("Chess Board") ; walk("n") ; no_area() ; printed = {} ; mapk("name")
check(said("this map is called 'Chaos realm'"), "the realm keeps its name")
walk("s") ; printed = {} ; mapk("name") ; check(said("this map is called 'Chess Board'"), "and the area does not get it")

-- the sweep: stays in the area the MUD names, with no border marked and no limit
rated() ; show(200) ; rating("Chess Board") ; sent = {}
mapk("explore area") ; check(not said("Stopping after"), "no limit when the MUD says where an area ends")
do
  local i = 1
  while sent[i] and i < 200 do
    if sent[i] == "rating" then rating(AREA[at]) else land(sent[i]) end
    i = i + 1
  end
end
check(said("explore finished") and stored(202).area == "Chess Board", "the sweep ends by itself")
check(stored(100) and stored(100).area == "Pinnacle" and not stored(101), "it looked through the door, saw another area, and went no further")
check(stored(200).edge and stored(200).edge.out == "Pinnacle", "and remembers the door as an edge")
-- a MUD that does not answer: asked three times, then left alone, and nothing waits for ever
rated() ; show(200) ; tick(5) ; walk("n") ; tick(5) ; walk("e") ; tick(5) ; sent = {} ; W[300] = { "Void", {} } ; show(300)
check(said("does not answer 'rating'") and count("rating") == 0, "no answer: given up, and said")
rated() ; show(200) ; mapk("rating off") ; tick(5) ; sent = {} ; walk("n") ; check(count("rating") == 0, "'rating off' asks nothing")
W[300] = nil

-- 10b. an area walked one way (27 Dec 2026, Land of the Ice People: 79 rooms and not one step).
-- 3K never says where an exit leads, so nothing on the map led back from where the walk ended.
local function answer(n, ticks)       -- the MUD: carries out what the Farmer sends, up to n moves
  local moves = {}
  for _ = 1, ticks or 60 do
    if #moves >= n then break end
    tick(1)
    while #sent > 0 and #moves < n do
      local c = table.remove(sent, 1)
      if c == "rating" then rating("Ice") elseif #c < 6 then moves[#moves + 1] = c ; land(c) end
    end
  end
  return moves
end
local function ice(world)
  for num, r in pairs(world) do W[num] = r end
  rated() ; show(700) ; rating("Ice") ; sent = {}
end
ice({ [700] = { "Ice a", { e = 701 } }, [701] = { "Ice b", { w = 700, n = 702 } }, [702] = { "Ice c", { s = 701 } } })
tick(2) ; walk("e") ; rating("Ice") ; tick(2) ; walk("n") ; rating("Ice") ; tick(2) ; sent, printed = {}, {}
farmk("start")
local went = answer(3)
check(went[1] == "s" and went[2] == "w", "an exit straight back along a walked one is taken to lead back")
check(not said("cannot be reached") and not said("patrol stopped"), "and nothing is wrong")

-- it does not lead back: what it does is learned, and the patrol goes on
ice({ [700] = { "Ice a", { e = 701 } }, [701] = { "Ice b", { n = 702 } }, [702] = { "Ice c", { s = 700 } } })
walk("e") ; rating("Ice") ; walk("n") ; rating("Ice") ; sent, printed = {}, {}
farmk("start") ; went = answer(3)
check(went[1] == "s" and said("did not lead straight back") and not said("patrol stopped"), "a wrong guess is said and learned")
check(#went == 3, "and the patrol walks on")

-- in through a hole, no compass way back: it says why it stands there
ice({ [700] = { "Ice a", { hole = 701 } }, [701] = { "Ice b", { out = 700 } } })
walk("hole") ; sent, printed = {}, {}
farmk("start") ; went = answer(3)
local told = 0 ; for _, p in ipairs(printed) do if p:find("standing here", 1, true) then told = told + 1 end end
check(#went == 0 and told == 1, "a patrol with nowhere to go says so, once")
for num = 700, 704 do W[num] = nil end

-- 10c. the map takes an unwalked exit straight back along a walked one to lead back
local function lands(n) local i = 1 ; while sent[i] and i <= n do if sent[i] == "rating" then rating("Ice") else land(sent[i]) end i = i + 1 end return i - 1 end
local function ways() local t = {} ; for _, c in ipairs(sent) do if c ~= "rating" then t[#t + 1] = c end end return table.concat(t, " ") end
local function line3()
  ice({ [700] = { "Ice a", { e = 701 } }, [701] = { "Ice b", { w = 700, n = 702 } }, [702] = { "Ice c", { s = 701 } } })
  walk("e") ; rating("Ice") ; walk("n") ; rating("Ice") ; sent, printed = {}, {}
end
line3() ; mapk("go 700") ; lands(9)
check(ways() == "s w" and at == 700 and said("arrived"), "a walk goes back the way you came")
check(stored(702).walked.s == 701 and stored(701).walked.w == 700, "and then it is known, not assumed")
line3() ; check(not stored(702).walked or stored(702).walked.s == nil, "an assumption is not stored")
mapk("explore area") ; check(said("explore finished") and ways() == "", "an explore does not go and look")
line3() ; mapk("assume off") ; mapk("go 700") ; check(ways() == "" and said("no known route"), "'assume off': only what was walked")
mapk("explore area") ; lands(20) ; check(ways() == "s w" and said("explore finished"), "and an explore walks them all")

-- with several steps on the way at once, nothing follows an assumed one before it has landed
line3() ; mapk("fast 3") ; mapk("go 700") ; check(ways() == "s", "an assumed step goes alone") ; lands(9)
check(ways() == "s w" and at == 700, "and the walk gets there")

-- it does not lead back: learned, and another way is planned
local function ring() -- c's south goes to d, whose west goes to a
  ice({ [700] = { "Ice a", { e = 701 } }, [701] = { "Ice b", { w = 700, n = 702 } }, [702] = { "Ice c", { s = 703 } }, [703] = { "Ice d", { w = 700 } } })
  walk("e") ; rating("Ice") ; walk("n") ; rating("Ice") ; walk("s") ; rating("Ice") ; walk("w") ; rating("Ice")   -- all of it known...
  mapk("save")
end
ring()
check(stored(702).walked.s == 703, "a walked exit is what it is")
ice({ [700] = { "Ice a", { e = 701, s = 703 } }, [701] = { "Ice b", { w = 700, n = 702 } }, [702] = { "Ice c", { s = 703 } }, [703] = { "Ice d", { n = 700, x = 702 } } })
walk("s") ; rating("Ice") ; walk("n") ; walk("e") ; rating("Ice") ; walk("n") ; rating("Ice") ; sent, printed = {}, {}
mapk("go 700") ; lands(9)
check(ways() == "s n" and at == 700 and said("does not lead back to 701") and said("arrived"), "a wrong one: another way from where it led")
check(stored(702).walked.s == 703, "and what it does lead to is learned")

-- refused: blocked for the session, and the walk says so
line3() ; W[702][2].s = nil ; mapk("go 700") ; sent = {} ; line("nogo", "s") ; prompt()
check(said("left alone for this session") and said("no other known way"), "a refused one stops the walk, with the reason")
sent = {} ; mapk("go 700") ; check(ways() == "", "and is not tried again")

-- two rooms lead north into the same one: no telling which its south goes to
ice({ [700] = { "Ice a", { n = 702, e = 701 } }, [701] = { "Ice b", { w = 700, n = 702 } }, [702] = { "Ice c", { s = 701 } } })
walk("n") ; rating("Ice") ; show(700) ; walk("e") ; rating("Ice") ; walk("n") ; sent, printed = {}, {}
mapk("go 700") ; check(ways() == "", "two ways in: no assumption")

-- after a restart the Farmer has only what the map hands over: it still gets to try the ways back
line3() ; mapk("save") ; both(true) ; show(702) ; tick(2) ; sent, printed = {}, {}
farmk("start") ; went = answer(2)
check(went[1] == "s" and went[2] == "w", "the Farmer gets the exits, not the guess, and makes its own")
for num = 700, 704 do W[num] = nil end

-- 11. nothing of the 3S pair is left in what a player sees or in what they store under
for _, id in ipairs({ "3k-map", "3k-farmer" }) do
  local f = assert(io.open(PLUGINS .. id .. "/main.lua")) ; local s = f:read("a") ; f:close()
  local code = ("\n" .. s):gsub("\n%s*%-%-[^\n]*", "")
  for _, bad in ipairs({ "%f[%w]mapg%f[%W]", "3s%-map%-gmcp", "3s%-farmer", "3S Farmer", "\"farm ", "'farm ", "=farm " }) do
    check(not code:find(bad), id .. " still says " .. bad)
  end
end

print(string.format("%d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
