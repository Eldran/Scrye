-- Harness for 3s-farmer (docs/Plan-Map-Farmer.md phase 2): the chassis. Room payload
-- shapes follow the same captures the mapper harnesses use.
--
-- The property at the bottom: everything it ever sends is a single bare direction, a
-- 'kill <word>', the panic command or the after-kill command.
--
-- Equivalent mutants (documented, not hunted): pick_target's map branch once read
-- `los.mobs[num] and not los.players[num]` - a grid cell is one glyph, 'm' or 'p', never
-- both, so the second half could not be false when the first was true; it is gone.
-- The after-kill delay's watchdog stamp is B.breath_until = math.max(B.breath_until, now +
-- C.breath); a plain `now + C.breath` differs only when a breath is armed while a LONGER
-- one is still pending - the delay lowered mid-breath - which no test stages.
-- load()'s KLGEN bump (1.14.2) guards a draw() that ran before the stored log was read;
-- none does today - load() is the chunk's last act before the first draw - so dropping it
-- changes nothing a test can see.

-- Run from anywhere: paths are resolved relative to THIS file, which sits
-- beside the plugin it tests.
local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
-- The plugin ships (src/Scrye.App/plugins/3s-farmer, promoted at 1.0.0); this file lives in
-- tests/plugins, not beside it, because the plugin folder is copied into the build output
-- and a test has no business shipping. CI runs it (tests/plugins/run.sh).
local PLUGIN = HERE .. "../../src/Scrye.App/plugins/3s-farmer/main.lua"
local MANIFEST = HERE .. "../../src/Scrye.App/plugins/3s-farmer/plugin.json"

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

-- ---- the client, as far as the plugin can tell ----
local printed, sent
local emitted
local triggers, prompt_hooks
local shared
local gmcp_hooks, aliases, timers, connect_hooks, disconnect_hooks, command_hooks
local event_hooks
local idle_hooks
local store, repeats, next_timer
local panel, state
local notified = {}
local timer_secs = {}           -- timer id -> the seconds it was armed with
local every_sent = {}          -- every command sent all suite long, never reset

local function fresh_client(keep_store)
  printed, sent, emitted = {}, {}, {}
  gmcp_hooks, aliases, timers, triggers, prompt_hooks = {}, {}, {}, {}, {}
  event_hooks = {}
  connect_hooks, disconnect_hooks, command_hooks = {}, {}, {}
  idle_hooks = {}
  repeats = {}
  panel, state = nil, {}
  -- a healthy character by default: the HP gate (2 Sep) refuses to start with a floor set
  -- and no feed, and every test before it assumed a fit farmer
  state["char.vitals.hp"], state["char.vitals.maxhp"] = "1000", "1000"
  next_timer = 0
  if not keep_store then store = {} ; shared = {} end
  scrye = {
    id = "3s-farmer",
    api = HOST_API,          -- nil for the suite: a host older than the drawn widgets
    print = function(s) printed[#printed + 1] = tostring(s) end,
    notify = function(s) notified[#notified + 1] = tostring(s) end,
    send  = function(s)
      sent[#sent + 1] = tostring(s)
      every_sent[#every_sent + 1] = tostring(s)
    end,
    json  = { decode = decode, encode = encode },
    store = {
      get = function(k)
        if k == "members" and store[k] == nil then return MEMBERS or "0" end   -- asking for the party: off but where it is tested
        return store[k]
      end,
      set = function(k, v) store[k] = v end,
      delete = function(k) store[k] = nil end,
      setMany = function(t) for k, v in pairs(t) do store[k] = v end end,
    },
    shared = {
      get = function(k) return shared[k] end,
      set = function(k, v) shared[k] = v end,
      delete = function(k) shared[k] = nil end,
      setMany = function(t) for k, v in pairs(t) do shared[k] = v end end,
    },
    onGmcp = function(pkg, fn) gmcp_hooks[#gmcp_hooks + 1] = { pkg = pkg, fn = fn } end,
    on = function(ev, fn) event_hooks[#event_hooks + 1] = { ev = ev, fn = fn } end,
    emit = function(ev, data) emitted[#emitted + 1] = { ev = ev, data = data } end,
    onConnect = function(fn) connect_hooks[#connect_hooks + 1] = fn end,
    onDisconnect = function(fn) disconnect_hooks[#disconnect_hooks + 1] = fn end,
    onIdle = function(fn) idle_hooks[#idle_hooks + 1] = fn end,
    onCommand = function(fn) command_hooks[#command_hooks + 1] = fn end,
    addAlias = function(a) aliases[#aliases + 1] = a end,
    addTrigger = function(t) triggers[#triggers + 1] = t end,
    onLine = function(fn) LINE = fn end,
    onPrompt = function(fn) prompt_hooks[#prompt_hooks + 1] = fn end,
    getVariable = function() return nil end,
    addPanel = function(pn) panel = pn end,
    setState = function(k, v) state[k] = v end,
    getState = function(k) return state[k] end,
    after = function(secs, fn) next_timer = next_timer + 1; timers[next_timer] = fn; timer_secs[next_timer] = secs; return next_timer end,
    every = function(_, fn) next_timer = next_timer + 1; repeats[next_timer] = fn; return next_timer end,
    cancel = function(id) if id then timers[id] = nil; repeats[id] = nil end end,
  }
end

local function load_plugin() dofile(PLUGIN) end
-- every widget of every tab, in order (the panel grew tabs on 20 Sep)
local function pw()
  local out = {}
  for _, t in ipairs(panel and panel.tabs or {}) do for _, w in ipairs(t.widgets) do out[#out + 1] = w end end
  return out
end

-- ---- driving it the way the client does ----
local function room(json)
  for _, h in ipairs(gmcp_hooks) do if h.pkg == "Room.Info" then h.fn(json) end end
end
local function cmd(text) for _, h in ipairs(command_hooks) do h(text) end end
local function emit(ev, data, source)
  for _, h in ipairs(event_hooks) do if h.ev == ev then h.fn(data, nil, source) end end
end
local function farm(arg) aliases[1].run(arg) end
local function prompt() for _, fn in ipairs(prompt_hooks) do fn() end end
local function contents(json)
  for _, h in ipairs(gmcp_hooks) do if h.pkg == "Room.Contents" then h.fn(json) end end
end
local function combat(json)
  for _, h in ipairs(gmcp_hooks) do if h.pkg == "Char.Combat" then h.fn(json) end end
end
local function NV_of()
  local t = {}
  for line in ((state["plugin.3s-farmer.neverlist"] or "") .. "\n"):gmatch("([^\n]*)\n") do
    if line ~= "" and not line:find("^%(") then t[#t + 1] = line end
  end
  return t
end
local function fire_trigger(needle, ...)
  for _, t in ipairs(triggers) do
    if t.pattern:find(needle, 1, true) then t.run(...) return true end
  end
  return false
end
local function fire_timers()
  local t = timers; timers = {}
  for _, fn in pairs(t) do fn() end
end
local function tick() for _, fn in pairs(repeats) do fn() end end
local function disconnect() for _, fn in ipairs(disconnect_hooks) do fn() end end
local function idle() for _, fn in ipairs(idle_hooks) do fn() end end
local function connect() for _, fn in ipairs(connect_hooks) do fn() end end
local function said(pat)
  for _, l in ipairs(printed) do if l:find(pat, 1, true) then return true end end
  return false
end
local function last_line() return printed[#printed] or "" end
-- the last emitted event of a name, decoded
local function emitted_ev(name)
  for i = #emitted, 1, -1 do
    if emitted[i].ev == name then return decode(emitted[i].data) end
  end
  return nil
end
local function emitted_count(name)
  local n = 0
  for _, e in ipairs(emitted) do if e.ev == name then n = n + 1 end end
  return n
end
local function clear() printed = {} end
-- nothing attacked: at pace 0 (1.8.0) a prompt with nothing to fight steps on at once,
-- so "no fight" is "no kill", not "nothing sent"
local function no_kill()
  for _, c in ipairs(sent) do if c:find("^kill ") then return false end end
  return true
end

-- ---- the world ----
-- A little farmland: 1 -e- 2 -e- 3, with 3 also touching the Woods (room 4, mapped, other
-- area) and a door n to room 9 nobody has stood in. Exit values are real numbers, as the
-- ordinary world gives them.
local F1 = '{ "num": 1, "name": "Barn",    "area": "Farmland", "exits": { "e": 2 } }'
local F2 = '{ "num": 2, "name": "Yard",    "area": "Farmland", "exits": { "w": 1, "e": 3 } }'
local F3 = '{ "num": 3, "name": "Fence",   "area": "Farmland", "exits": { "w": 2, "e": 4, "n": 9 } }'
local W4 = '{ "num": 4, "name": "Thicket", "area": "Woods",    "exits": { "w": 3 } }'
local U0 = '{ "num": 7, "name": "A Vortex","area": "Unknown",  "exits": { "s": 8 } }'

-- walk the farmland so it is explored: 1, 2, 3, into the woods and back, ending on 3
local function explore()
  room(F1) ; tick()
  room(F2) ; tick()
  room(F3) ; tick()
  room(W4) ; tick()
  room(F3) ; tick()
end

-- ============================================================
fresh_client()
load_plugin()

-- 1. It reads the room feed and the fight feed, and only those.
check(#gmcp_hooks == 7, "seven GMCP hooks registered")
do
  local pkgs = {}
  for _, h in ipairs(gmcp_hooks) do pkgs[h.pkg] = true end
  check(pkgs["Room.Info"] and pkgs["Room.Contents"] and pkgs["Room.Map"] and pkgs["Char.Combat"]
        and pkgs["Guild.State"] and pkgs["Room.Death"] and pkgs["Char.XP"],
        "...Room.Info, Room.Contents, Room.Map, Char.Combat, Guild.State (Seid), Room.Death and Char.XP, nothing else")
end
check(#prompt_hooks == 1, "one prompt hook - attacks are decided at the prompt")
check(#aliases == 1, "one alias dispatcher")
check(panel ~= nil, "the panel is registered")

-- 1b. THE PANEL SPEAKS THE HOST'S SCHEMA. The first version of this panel used keys the
--     host has never had (`layout`/`kind`/`children`) and the HUD rendered an empty box,
--     silently, for weeks (Joakim's screenshot, 25 Aug) - the harness captured the spec
--     and never looked inside it. These checks are that look: `widgets` + `type` from the
--     PanelSpec vocabulary, buttonrows carrying `buttons`, binds carrying state.
do
  local KNOWN = { label=1, value=1, progress=1, gauge=1, text=1, colorgrid=1, button=1,
                  row=1, list=1, table=1, buttonrow=1, input=1 }
  check(type(panel.tabs) == "table" and #panel.tabs == 3 and panel.tabs[1].title == "Patrol"
        and panel.tabs[2].title == "Mobs" and panel.tabs[3].title == "Settings" and #panel.tabs[1].widgets > 0,
        "the panel declares three tabs of `widgets` - Patrol, Mobs, Settings (not the imaginary `layout`)")
  local bad = 0
  for _, w in ipairs(pw()) do
    if not KNOWN[tostring(w.type)] then bad = bad + 1 end
    if w.type == "buttonrow" and type(w.buttons) ~= "table" then bad = bad + 1 end
  end
  check(bad == 0, "every widget has a `type` the host knows; buttonrows carry `buttons`")
  -- 1.14.1: the HP and Enemy bars are 3S Vitals' to show; the farmer keeps its Target row
  local gauges, target = 0, false
  for _, w in ipairs(pw()) do
    if w.type == "gauge" or w.type == "progress" then gauges = gauges + 1 end
    if w.type == "value" and w.text == "Target: " then target = true end
  end
  check(gauges == 0, "the panel draws no HP or enemy bar - the vitals plugin has them (" .. gauges .. ")")
  check(target, "the Target row is still on the panel")
end

-- 1c. The buttons DO what they say, and the counters count.
do
  local function button(label)
    for _, w in ipairs(pw()) do
      if w.type == "buttonrow" then
        for _, b in ipairs(w.buttons) do if b.text == label then return b.action end end
      end
    end
  end
  check(button("Start") and button("Pause") and button("Stop"), "Start, Pause and Stop exist")
  explore()                                  -- a real little world to step in
  clear()
  button("Start")()
  check(said("patrolling Farmland"), "the Start button starts the patrol")
  for _ = 1, 65 do tick() end                -- a minute passes, NOTHING else happens
  local counters = state["plugin.3s-farmer.counters"] or ""
  check(counters:find("Session\t1:0", 1, true) ~= nil,
        "the session clock ticks visibly between arrivals, m:ss")
  check(counters:find("Kills\t0", 1, true) ~= nil, "kills starts at zero")
  sent = {}
  fire_timers() ; room(F2) ; tick()          -- one room traveled
  check((state["plugin.3s-farmer.counters"] or ""):find("Rooms\t1", 1, true) ~= nil,
        "rooms traveled counts the step")
  clear()
  button("Pause")()
  check(said("PAUSED"), "the Pause button pauses")
  check(button("Resume") ~= nil and panel.tabs[1].widgets[1].color == "warning",
        "paused: the button reads Resume and the status line turns warning-coloured (panel rebuilt)")
  button("Resume")()
  check(said("resuming"), "...and unpauses")
  check(button("Pause") ~= nil and panel.tabs[1].widgets[1].color == "success",
        "...and the panel is rebuilt back: Pause, status line success-coloured")
  clear()
  button("Stop")()
  check(said("patrol stopped"), "the Stop button stops the patrol")
  local frozen = (state["plugin.3s-farmer.counters"] or ""):match("Session\t([%d:]+)")
  check(frozen ~= nil and frozen ~= "0:00",
        "the stopped run's clock still shows the length it reached, not zero")
  for _ = 1, 30 do tick() end
  farm("status") ; -- any redraw path
  room(F3) ; tick()
  check((state["plugin.3s-farmer.counters"] or ""):match("Session\t([%d:]+)") == frozen,
        "...and it stays frozen there while time passes after the stop")
  fresh_client() ; load_plugin()             -- leave following tests a clean slate
end

-- 2. The graph is what you have stood in.
explore()
clear()
farm("status")
check(said("4 room(s) stood in"), "an arrival per room puts four rooms in the graph")

-- 3. Start refuses the places it must refuse.
fresh_client() ; load_plugin()
clear() ; farm("start")
check(said("not anywhere yet"), "start from nowhere refuses")
room(U0)
clear() ; farm("start")
check(said("refusing to lock"), "start in 'Unknown' refuses - that is not one place")
check(not said("patrolling"), "...and does not start")

-- 4. THE PATROL: lock, then one step per confirmed arrival, toward the stalest room.
fresh_client() ; load_plugin()
explore()                          -- standing on 3; room 1 is the stalest
clear() ; sent = {}
farm("start")
check(said("patrolling Farmland"), "start locks to the area underfoot")
check(#sent == 0, "...and the first step waits for the pace timer")
fire_timers()
check(#sent == 1 and sent[1] == "w", "the first step goes toward the stalest room (1)")
room(F2) ; fire_timers()
check(#sent == 2 and sent[2] == "w", "...arrival confirmed by number, next step follows")
room(F1) ; fire_timers()
check(#sent == 3 and sent[3] == "e", "...and at the stalest room it turns to the next stalest")
clear()
farm("status")
check(said("2 visited"), "the run counts the rooms it stepped into")

-- 5. THE FENCE, decisively: stand in a Farmland room whose ONLY neighbours are a mapped
--    room in the WRONG area (e -> 4, Woods) and a door nobody has stood in (n -> 9). Both
--    are refused even though they are the only options - the patrol waits rather than
--    leaks. Then the positive control: once an in-area neighbour is explored, it walks it.
fresh_client() ; load_plugin()
room(F3) ; tick()                  -- only 3 (Farmland) and...
room(W4) ; tick()                  -- ...4 (Woods) are in the graph
room(F3) ; tick()                  -- standing back on 3; 2 was never stood in
farm("start")
sent = {}
fire_timers()
check(#sent == 0, "wrong-area and never-stood-in exits are both refused, even alone")
clear() ; farm("status")
check(said("patrolling Farmland"), "...the patrol waits inside the fence, still on")
farm("stop")
room(F2) ; tick()                  -- now 2 IS explored...
room(F3) ; tick()
farm("start")
sent = {}
fire_timers()
check(#sent == 1 and sent[1] == "w", "...and the moment an in-area room exists, it walks it")

-- 6. An arrival nothing ordered stops the patrol: a wimpy, a teleport, a summon.
fresh_client() ; load_plugin()
explore()
farm("start") ; fire_timers()      -- step w outstanding
room(F2)                           -- lands: explained
clear() ; sent = {}
room(F1)                           -- nothing ordered this
check(said("moved by something that was not the patrol"), "an unexplained arrival stops it")
fire_timers()
check(#sent == 0, "...and no further step goes out")

-- 7. A step that lands in the WRONG room stops the patrol.
fresh_client() ; load_plugin()
explore()
farm("start") ; fire_timers()      -- step w outstanding, expecting 2
clear()
room(F1)                           -- arrived in 1 instead
check(said("expecting 2 but arrived in 1"), "a wrong-numbered landing stops it and says both")

-- 8. You typing a move stops it; our own step echoing back does not.
fresh_client() ; load_plugin()
explore()
farm("start") ; fire_timers()
cmd(sent[#sent])
check(not said("you moved yourself"), "our own step echoing through onCommand is not you")
cmd("n")
check(said("you moved yourself"), "a move of yours is, and it stops the patrol")

-- 9. A refusal drops the lying edge and picks another way - here, standing on 2 with the
--    step toward 1 refused, the other in-area way (e, to 3) is taken instead.
fresh_client() ; load_plugin()
explore()
farm("start") ; fire_timers()      -- step w toward 2, from 3
room(F2)                           -- standing on 2 now; next step is scheduled
fire_timers()                      -- step w toward 1 goes out
check(sent[#sent] == "w", "(the step about to be refused is w)")
clear() ; sent = {}
fire_trigger("You cannot go")
check(said("edge dropped"), "a refusal drops the edge")
fire_timers()
check(#sent == 1 and sent[1] == "e", "...and the patrol takes the other in-area way instead")

-- 10. Combat pauses the patrol and its end resumes it - the one deliberate resume.
fresh_client() ; load_plugin()
explore()
farm("start") ; farm("exclude angry bull") ; fire_timers()   -- left alone, so only waited out
room(F2)                           -- arrived; next step now on the pace timer
clear()
combat('{ "attacker": "an angry bull", "attacker_hp": "healthy", "rounds": 1, "target": "you" }')
check(said("combat - patrol waiting"), "combat starting parks the patrol")
sent = {}
fire_timers()
check(#sent == 0, "...no step goes out while fighting")
farm("pause") ; farm("pause")      -- unpausing schedules a fresh timer even mid-fight...
fire_timers()
check(#sent == 0, "...and even a freshly scheduled step holds while the fight is on")
clear()
combat('{ "attacker": "", "rounds": 0 }')
check(said("combat over - patrol resuming"), "combat ending resumes it")
fire_timers()
check(#sent == 1, "...and the next step goes out")

-- 10b. GMCP-only combat end (MIP coexists on 3Scapes - verified 29 Aug - but a no-MIP
--      character has only GMCP, where the fight END is unreliable): a terminal
--      Char.Combat may keep the attacker's name
--      with the rounds zeroed, or never come at all. A ZOMBIE terminal is a report, not a
--      fight - the patrol resumes.
fresh_client() ; load_plugin()
explore()
farm("start") ; farm("exclude angry bull") ; fire_timers()   -- left alone, so only waited out
room(F2)
combat('{ "attacker": "an angry bull", "attacker_hp": "healthy", "rounds": 2, "target": "you" }')
clear()
combat('{ "attacker": "an angry bull", "attacker_hp": "dead", "rounds": 0, "target": "you" }')
check(said("combat over - patrol resuming"),
      "a terminal that keeps the attacker's name but zeroes the rounds still ends the fight")
sent = {}
fire_timers()
check(#sent == 1, "...and the patrol steps on")

-- 10c. NO terminal at all: the rounds just stop coming. The shelf life ends the fight
--      through the ordinary combat-over path - same note, same resume.
fresh_client() ; load_plugin()
explore()
farm("start") ; farm("exclude angry bull") ; fire_timers()   -- left alone, so only waited out
room(F2)
combat('{ "attacker": "an angry bull", "attacker_hp": "healthy", "rounds": 1, "target": "you" }')
clear()
for _ = 1, 9 do tick() end                 -- nine silent seconds outlive the shelf life
check(said("combat over - patrol resuming"),
      "total silence at the kill cannot wedge the patrol: staleness ends the fight")
sent = {}
fire_timers()
check(#sent == 1, "...and the patrol steps on")

-- 10d. ...but a LONG fight with live rounds is not ended by impatience: each heartbeat
--      refreshes the shelf life, well past its length.
fresh_client() ; load_plugin()
explore()
farm("start") ; fire_timers()
room(F2)
clear()
for _ = 1, 10 do
  combat('{ "attacker": "an angry bull", "attacker_hp": "healthy", "rounds": 3, "target": "you" }')
  tick()
end
check(not said("combat over"), "rounds arriving keep the fight alive past the shelf life")
sent = {}
fire_timers()
check(#sent == 0, "...and no step goes out mid-fight")
combat('{ "attacker": "", "rounds": 0 }')
fire_timers()

-- 11. A step that never lands stops the patrol via the clock.
fresh_client() ; load_plugin()
explore()
farm("start") ; fire_timers()      -- step outstanding
clear()
for _ = 1, 12 do tick() end
check(said("never landed"), "a silent step times out and stops the patrol")

-- 12. Pause is a hand brake, and start-while-on refuses.
fresh_client() ; load_plugin()
explore()
farm("start")
clear() ; farm("start")
check(said("already patrolling"), "start while on refuses")
farm("pause")
sent = {}
fire_timers()
check(#sent == 0, "paused sends nothing")
farm("pause")
fire_timers()
check(#sent == 1, "unpaused resumes")

-- 13. Excludes: per area, settable now, enforced in phase 3.
fresh_client() ; load_plugin()
explore()
farm("start")
clear()
farm("exclude smurfette")
check(said("excluded in Farmland: smurfette"), "an exclude lands in the locked area's list")
farm("exclude smurfette")
check(said("already excluded"), "...once")
clear() ; farm("excludes")
check(said("smurfette"), "the list shows it")
farm("include smurfette")
clear() ; farm("excludes")
check(said("nothing excluded"), "include removes it")

-- 14. The graph and the excludes survive a reload.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("exclude gnome")
disconnect()                       -- flushes the store
fresh_client(true) ; load_plugin() -- same store, fresh client
clear()
farm("status")
check(said("4 room(s) stood in"), "the graph survives a reload")
room(F3)
farm("start")
clear() ; farm("excludes")
check(said("gnome"), "...and so do the excludes")

-- 15. A one-room area patrols by standing still, not by crashing.
fresh_client() ; load_plugin()
room('{ "num": 50, "name": "Clearing", "area": "Glade", "exits": { } }')
farm("start")
sent = {}
fire_timers()
check(#sent == 0, "one room, nowhere to step: it waits where it is")
clear() ; farm("status")
check(said("patrolling Glade"), "...and is still on patrol")

-- ============================================================
-- THE FISTS (phase 3): the target list IS the feed; a kill is a room being cleared
-- before the patrol moves on.

local CUR    = '{ "full": 1, "items": [ { "name": "Small cur", "type": "monster" } ] }'
local TWO    = '{ "full": 1, "items": [ { "name": "Small cur", "type": "monster" }, '
            .. '{ "name": "Blob-like abhorrence", "type": "monster" } ] }'
local BLOB   = '{ "full": 1, "items": [ { "name": "Blob-like abhorrence", "type": "monster" } ] }'
local EMPTY  = '{ "full": 1, "items": [] }'
local MIXED  = '{ "full": 1, "items": [ { "name": "Small cur", "type": "monster" }, '
            .. '{ "name": "Stabby, the Entropy Herald {Offensive}", "type": "player" } ] }'
local GUARD  = '{ "full": 1, "items": [ '
            .. '{ "name": "A warband in service to Goran [Legendary] [Grey-bearded] [6]", "type": "monster" } ] }'

-- 17. A monster in the room is attacked at the prompt, by its last plain word, and the
--     patrol holds its step while the hunt is on.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(CUR)
sent = {}
prompt()
check(#sent == 1 and sent[1] == "kill cur", "the mob is attacked by keyword at the prompt")
fire_timers()
check(#sent == 1, "...and the pace timer sends no step while hunting")
farm("pause") ; farm("pause")              -- unpausing schedules a fresh step timer...
fire_timers()
check(#sent == 1, "...which the hunt still holds: no step while the fists are out")

-- 17b. The pace timer can fire in the gap between the roster arriving and the prompt
--      deciding. The step must hold for the imminent fight - walking away from a mob the
--      prompt was about to attack leaves a trail of half-decisions around the area.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(CUR)
sent = {}
fire_timers()                              -- pace timer fires BEFORE any prompt
check(#sent == 1 and sent[1] == "kill cur",
      "a live target holds the step, and the tick attacks it itself - no prompt required")
prompt()
check(#sent == 1, "...and the prompt that follows does not attack it twice")
check((state["plugin.3s-farmer.counters"] or ""):find("Waiting\thunting Small cur", 1, true) ~= nil,
      "the panel's Waiting row says what the patrol is standing still for")

-- 18. The killing blow counts, breathes, consults the FRESH roster, and moves to the next
--     mob - then, roster empty, the patrol resumes.
state["enemy.name"] = "cur"
fire_trigger("dealt the killing blow", "You", "You")
state["enemy.name"] = nil                  -- combat over by the time the breath ends
contents(BLOB)                             -- the server refreshed the room: cur is gone
sent = {}
fire_timers()                              -- the breath timer
check(#sent == 1 and sent[1] == "kill abhorrence",
      "after the breath the next mob from the fresh roster is attacked")
fire_trigger("dealt the killing blow", "You", "You")
contents(EMPTY)
sent = {}
fire_timers()                              -- breath again: roster now empty
check(#sent == 0 or sent[1] ~= "kill abhorrence", "(no re-attack on an empty roster)")
fire_timers()                              -- the patrol's pace timer
local stepped = false
for _, c in ipairs(sent) do if c == "w" or c == "e" then stepped = true end end
check(stepped, "...and with the room clear the patrol steps on")
clear() ; farm("status")
check(said("2 kill(s)"), "both kills counted")

-- 19. Excluded mobs are not touched - and with only excluded mobs, the patrol walks on.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("exclude small cur")
contents(CUR)
sent = {}
prompt()
check(no_kill(), "an excluded mob is not attacked")
fire_timers()
check(#sent == 1 and (sent[1] == "w" or sent[1] == "e"), "...and the patrol simply walks on")

-- 19b. Excluding from the roster itself: a left click on a mob's row toggles it in this
--      area's excludes; the right-click menu offers the same and the never-list, every
--      entry the typed command. The row's verdict follows on the panel.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(TWO)
local roster
for _, w in ipairs(pw()) do if w.bind == "plugin.3s-farmer.roster" then roster = w end end
check(roster and type(roster.onRowClick) == "function", "the roster table takes row clicks")
clear()
roster.onRowClick(nil, 1)                          -- row 1 is Small cur
check(said("excluded in Farmland: small cur"), "clicking a mob row excludes it in this area")
check((state["plugin.3s-farmer.roster"] or ""):find("Small cur\t1\texcluded", 1, true) ~= nil,
      "...and its row now says so")
sent = {}
prompt()
check(#sent == 1 and sent[1] == "kill abhorrence", "...so the next mob is the one attacked")
fire_trigger("dealt the killing blow", "You", "You") ; contents(CUR) ; fire_timers()
clear()
roster.onRowClick(nil, 1)
check(said("no longer excluded in Farmland: small cur"), "clicking it again includes it")
local m = roster.onRowMenu(nil, 1)
check(m and m[1][1] == "Exclude here" and m[1][2] == "farm exclude small cur"
        and m[2][1] == "Never attack anywhere" and m[2][2] == "farm never small cur",
      "the row menu offers the exclude and the never-list, as typed commands")
farm("never small cur")
m = roster.onRowMenu(nil, 1)
check(m and m[2][1] == "Allow everywhere again" and m[2][2] == "farm never -small cur",
      "...and the reverse once it is on the never-list")
check((state["plugin.3s-farmer.roster"] or ""):find("Small cur\t1\texcluded", 1, true) ~= nil,
      "a never-listed mob's row says excluded straight away")
clear() ; farm("never small cur")
check(said("already on the never-list"), "the never-list does not take a name twice")
farm("never -small cur")
check(roster.onRowMenu(nil, 99) == nil, "a row past the roster has no menu")

-- 19c. The lists are ON the panel (17 Sep): the never-list and this area's excludes as
--      tables, a row click allows that name again, and a box adds to the never-list by
--      hand - for the follower that is not in the room right now.
fresh_client() ; load_plugin()
explore()
farm("start")
local never_w, box_w, ex_w
for _, w in ipairs(pw()) do
  if w.bind == "plugin.3s-farmer.neverlist" then never_w = w end
  if w.bind == "plugin.3s-farmer.neverbox" then box_w = w end
  if w.bind == "plugin.3s-farmer.exlist" then ex_w = w end
end
check(never_w and never_w.type == "table" and box_w and box_w.type == "input" and ex_w and ex_w.type == "table",
      "the panel carries the never-list table, its add box, and the excludes table")
check((state["plugin.3s-farmer.neverlist"] or ""):find("nothing", 1, true) ~= nil, "an empty never-list says so on the panel")
never_w.onRowClick(nil, 1)                       -- a placeholder row carries no name
check(#NV_of() == 0, "clicking the placeholder row does nothing")
box_w.onSubmit("  Hirdmadr ")
check((state["plugin.3s-farmer.neverlist"] or "") == "hirdmadr", "the box adds to the never-list, trimmed and lowercased")
check((state["plugin.3s-farmer.neverbox"] or "") == "", "...and clears itself")
box_w.onSubmit("warband")
check((state["plugin.3s-farmer.neverlist"] or "") == "hirdmadr\nwarband", "one name per row, in list order")
clear()
never_w.onRowClick(nil, 1)
check(said("never-list: warband"), "clicking a never-list row allows that name again")
check((state["plugin.3s-farmer.neverlist"] or "") == "warband", "...and the table follows")
farm("exclude small cur") ; farm("exclude blob")
check((state["plugin.3s-farmer.exlist"] or "") == "small cur\nblob", "this area's excludes are listed the same way")
clear()
ex_w.onRowClick(nil, 2)
check(said("no longer excluded in Farmland: blob"), "clicking an exclude row includes it again")
check((state["plugin.3s-farmer.exlist"] or "") == "small cur", "...and the table follows")
farm("stop")
fresh_client() ; load_plugin()
check((state["plugin.3s-farmer.exlist"] or ""):find("per area", 1, true) ~= nil, "with no area locked yet the excludes table says the list is per area")

-- 19e. THE PARTY ON THE PANEL (17 Sep): players are on the roster by name - "party" or
--      "stranger - hands off" - a click on a player's row toggles them in the party list,
--      the list is a table (click to drop) with a box to add by name.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(MIXED)                             -- a cur and a stranger
local ros = state["plugin.3s-farmer.roster"] or ""
check(ros:find("\t\tstranger - hands off", 1, true) ~= nil, "a player in the room is a roster row, named, hands off")
check((state["plugin.3s-farmer.partylist"] or ""):find("nobody", 1, true) ~= nil, "an empty party list says so")
local roster_w, party_w, pbox_w
for _, w in ipairs(pw()) do
  if w.bind == "plugin.3s-farmer.roster" then roster_w = w end
  if w.bind == "plugin.3s-farmer.partylist" then party_w = w end
  if w.bind == "plugin.3s-farmer.partybox" then pbox_w = w end
end
check(party_w and party_w.type == "table" and pbox_w and pbox_w.type == "input", "the party table and its box are on the panel")
-- find the player's row
local prow
local i = 0
for line in (ros .. "\n"):gmatch("([^\n]*)\n") do i = i + 1 ; if line:find("stranger", 1, true) then prow = i end end
check(prow ~= nil, "(the stranger's row is found)")
local pname = ros:match("([^\n]-)\t\tstranger")
clear()
roster_w.onRowClick(nil, prow)
check(said("party: " .. pname:lower()), "clicking a player's row puts them in the party")
check((state["plugin.3s-farmer.roster"] or ""):find(pname .. "\t\tparty", 1, true) ~= nil, "...and the row now says party")
check((state["plugin.3s-farmer.partylist"] or "") == pname:lower(), "...and the party table lists them")
local m = roster_w.onRowMenu(nil, prow)
check(m and m[1][1] == "Not in my party" and m[1][2] == "farm party -" .. pname:lower(), "the row menu offers the reverse")
sent = {}
prompt()
check(#sent == 1 and sent[1] == "kill cur", "with the player in the party the cur is fair game")
clear()
party_w.onRowClick(nil, 1)
check(said("party: (empty)"), "clicking the party row drops them")
pbox_w.onSubmit(" Bjorn ")
check((state["plugin.3s-farmer.partylist"] or "") == "bjorn", "the box adds a name, trimmed and lowercased")
clear() ; pbox_w.onSubmit("bjorn")
check(said("already in the party list"), "...and not twice")
farm("stop")

-- 20. A player in the room means hands off EVERYTHING, and walk on.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(MIXED)
clear() ; sent = {}
prompt()
check(said("a player is here"), "a non-party player parks the fists")
check(no_kill(), "...nothing is attacked")
fire_timers()
check(#sent == 1 and (sent[1] == "w" or sent[1] == "e"), "...and the patrol walks on")

-- 21. A PARTY player does not count as a stranger; the mob beside them is fair game.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("party stabby")
contents(MIXED)
sent = {}
prompt()
check(#sent == 1 and sent[1] == "kill cur", "a party member watching is not a stranger")

-- 22. GUILD FOLLOWERS. A warband (and every guild's cousin of it) is mob-typed, follows
--     you across every area, and drifts in a round BEHIND you - so it is not in the
--     arrival's roster, it appears in the REFRESH that its own entrance causes. The
--     never-list has to catch it there, mid-room, and in every area without re-adding.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("never warband")
sent = {}
contents(EMPTY)                            -- we arrive first: the room is empty...
prompt()
fire_timers()                              -- ...so the patrol steps out
check(#sent == 1, "(arrived first, room empty, patrol stepping)")
room(F2)                                   -- landing in the next room...
contents(GUARD)                            -- ...and the warband drifts in behind us
sent = {}
prompt()
check(no_kill(), "the follower's own entrance refreshes the roster; the never-list holds")
-- and the never-list is GLOBAL: same follower, different area, no re-adding
farm("stop")
room(W4)                                   -- standing in the Woods now
farm("start")
contents(GUARD)
sent = {}
prompt()
check(#sent == 0, "...in every area, without excluding it again")

-- 22b. The never-list survives a reload, like the rest of the configuration.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("never warband")
disconnect()
fresh_client(true) ; load_plugin()
room(F3)
farm("start")
contents(GUARD)
sent = {}
prompt()
check(no_kill(), "the never-list survives a reload")

-- 23. 'There is no X here.' mid-hunt drops the stale name and consults the roster.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(TWO)
prompt()                                   -- kill cur goes out
sent = {}
fire_trigger("There is no", "cur")         -- the parser does not take "cur" for it...
check(#sent == 1 and sent[1] == "kill small",
      "the name's next word is tried before the mob is given up on (2 Sep: keyword candidates)")
sent = {}
fire_trigger("There is no", "small")       -- ...nor "small": it is not here under any word
check(#sent == 1 and sent[1] == "kill abhorrence",
      "a target missing under every word is dropped and the next one attacked")

-- 23a. A fight that ends WITHOUT our killing-blow line - the mob fled, or died to a wound
--      we did not land last - still continues the hunt off the Char.Combat edge, rather
--      than the patrol strolling away from what is left in the room.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(TWO)
prompt()                                   -- kill cur goes out
combat('{ "attacker": "Small cur", "attacker_hp": "hurt", "rounds": 2, "target": "you" }')
contents(BLOB)                             -- cur gone from the room...
sent = {}
combat('{ "attacker": "", "rounds": 0 }')  -- ...and the fight just ends, no blow of ours
fire_timers()                              -- the breath scheduled off the combat edge
check(#sent == 1 and sent[1] == "kill abhorrence",
      "a fight ending without our blow still hunts what is left, not the exit")

-- 23b. The breath does not swing while something is still hitting us: the roster is only
--      consulted once the client's combat state clears.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(TWO)
prompt()                                   -- kill cur
state["enemy.name"] = "cur"
fire_trigger("dealt the killing blow", "You", "You")
contents(BLOB)
sent = {}
fire_timers()                              -- breath ends but enemy.name is still set
check(#sent == 0, "still in combat at the breath's end: no swing yet")
state["enemy.name"] = nil
fire_timers()                              -- the re-armed breath
check(#sent == 1 and sent[1] == "kill abhorrence", "...combat clear, the hunt continues")

-- 23b. A stale enemy.name (MIP said fighting, nothing ever cleared it, no Char.Combat
--      has spoken) used to freeze the patrol for good: the tick saw combat, returned, and
--      nothing re-armed it. Now it holds, says why ONCE, and keeps looking - and steps
--      the moment the state clears. Same for a live target no prompt ever decided.
fresh_client() ; load_plugin()
explore()
state["enemy.name"] = "a ghost of a fight"
farm("start")
clear()
sent = {}
fire_timers()
check(#sent == 0, "a stale enemy.name still holds the step (it might be a real fight)")
check(said("holding - in combat (enemy.name = 'a ghost of a fight')"),
      "...but the patrol says what it is waiting on")
check((state["plugin.3s-farmer.counters"] or ""):find("Waiting\tin combat (enemy.name", 1, true) ~= nil,
      "...on the panel too")
clear() ; farm("")
check(said("waiting: in combat"), "...and in 'farm'")
clear()
fire_timers()
check(not said("holding"), "the same hold is not repeated every tick")
state["enemy.name"] = nil
fire_timers()
check(#sent == 1 and sent[1] ~= "kill cur" and #sent[1] <= 2,
      "the state cleared: the next tick steps out, nothing had to re-arm it")

-- 24. An explicitly EMPTY room attacks nothing and patrols on; so does a SILENT room -
--     absence proves nothing, but it also targets nothing.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(EMPTY)
sent = {}
prompt()
check(no_kill(), "an explicitly empty room starts no fight")
fire_timers()
check(#sent == 1, "...and the patrol steps")
room(F2)                                   -- next room: Contents suppressed, nothing arrives
sent = {}
prompt()
check(no_kill(), "a silent room starts no fight either")

-- 25. THE ROSTER CARRIES ACROSS THE THRESHOLD - deliberately. The server suppresses a
--     Room.Contents identical to the last one sent, so a silent arrival means "same
--     population as the room you left". Walk from one cur-room into the next and the
--     suppressed Contents IS the server saying the cur is here too: the carried roster
--     attacks it. (A differing population always arrives and replaces the roster.)
--     This was nearly built the other way; the mutation run caught it.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("exclude small cur")                  -- so the patrol keeps walking past the first cur
contents(CUR)
fire_timers()                              -- steps out of the cur-room normally
room(F2)                                   -- next room: Contents suppressed (identical)
farm("include small cur")                  -- now curs are fair game again
sent = {}
prompt()
check(#sent == 1 and sent[1] == "kill cur",
      "a suppressed Contents means same population: the carried roster attacks")

-- 26. Seid resting: below the floor no step goes out; recovery resumes the patrol.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("rest 100 30")
state["vik.seid"] = "40"
sent = {}
fire_timers()                              -- pace timer: rest check trips
check(#sent == 0, "below the Seid floor no step goes out")
check(said("Seid low"), "...and it says it is resting")
state["vik.seid"] = "150"
fire_timers()                              -- the rest timer
check(said("recovered - patrol resuming"), "recovery is announced")
fire_timers()                              -- the rescheduled pace timer
check(#sent == 1, "...and the patrol steps again")

-- 26b. Seid over GMCP (the Viking Guild.State, live 27 Aug). MIP's vik.* state is dead
--      on a GMCP world; Guild.State page carries the number as points.vitka - the value
--      in the status line's S[cur|max] slot - and once seen it OUTRANKS the vik.* reads.
local function guild(json)
  for _, h in ipairs(gmcp_hooks) do if h.pkg == "Guild.State" then h.fn(json) end end
end
fresh_client() ; load_plugin()
explore()
farm("start")
farm("rest 100 30")
-- no vik.* state exists at all: only the GMCP number
guild('{ "guild": "viking", "page": 3, "pages": 3, "points": { "vitka": 40, "mvitka": 7152, "viga": 8082 } }')
sent = {}
fire_timers()
check(#sent == 0 and said("Seid low"), "Guild.State's points.vitka drives the rest floor")
guild('{ "guild": "viking", "page": 3, "pages": 3, "points": { "vitka": 150, "mvitka": 7152 } }')
fire_timers()
check(said("recovered - patrol resuming"), "...and its recovery resumes the patrol")
fire_timers()
check(#sent == 1, "...which steps again")
room(F2) ; tick()                          -- land the step so the patrol is free again
-- a Guild.State PAGE WITHOUT the points block (page 1 has bars/gline instead) must not
-- forget the number: the last seen vitka stands until a points block replaces it
clear()
guild('{ "guild": "viking", "page": 1, "pages": 3, "bars": { "gp1": 150, "gp1_max": 7152 } }')
state["vik.seid"] = "40"                   -- even a (stale) MIP value must not outrank it
sent = {}
fire_timers()
check(#sent == 1 and not said("Seid low"),
      "a pointless page keeps the last GMCP Seid, and it outranks vik.*")

-- 28. THE MAPPER'S MEMORY. The live gap this closes (Joakim, 25 Aug): the farmer looped
--     only rooms stepped this session, ignoring everything explored and saved to the
--     mapper's map in earlier sessions. 'farm start' now ASKS the mapper for the area
--     (map.query.area) and adopts its answer - so "explored" means every room anybody
--     ever stood in, not every room this plugin happened to be loaded for.
fresh_client() ; load_plugin()
room(F3) ; tick()                          -- this session we have only stood in room 3
farm("start")
check(emitted[#emitted] ~= nil and emitted[#emitted].ev == "map.query.area",
      "farm start asks the mapper about the area")
-- the mapper's answer: rooms 1 and 2, explored in some earlier session
emit("map.area.rooms",
  '{ "area": "Farmland", "rooms": [ '
  .. '{ "num": 1, "name": "Barn", "area": "Farmland", "exits": { "e": 2 } }, '
  .. '{ "num": 2, "name": "Yard", "area": "Farmland", "exits": { "w": 1, "e": 3 } } ] }',
  "3s-map-gmcp")
check(said("offered 2 room(s) for this area - 2 adopted, 0 corrected"), "the mapper's rooms are adopted and announced")
sent = {}
fire_timers()
check(#sent == 1 and sent[1] == "w",
      "...and the patrol heads straight for them: adopted rooms are the stalest")
room(F2) ; fire_timers()
check(#sent == 2 and sent[2] == "w", "...walking the adopted map exactly as its own")

-- 28b. The farmer's own fresher knowledge is never overwritten by the mapper's older copy.
fresh_client() ; load_plugin()
explore()                                  -- room 3 stood in, exits w/e/n known fresh
farm("start")
emit("map.area.rooms",
  '{ "area": "Farmland", "rooms": [ '
  .. '{ "num": 3, "name": "Stale Fence", "area": "Farmland", "exits": { } } ] }',
  "3s-map-gmcp")
check(said("offered 1 room(s) for this area - 0 adopted, 0 corrected"),
      "a room the farmer has stood in, filed under the SAME area, is not adopted over")
clear() ; farm("status")
check(not said("Stale Fence"), "...and keeps its own fresher record")

-- 28c. The mapper's answer never smuggles other areas past the fence: adopted or not,
--      the area lock still holds. (The mapper only sends the asked-for area, but the
--      farmer does not TRUST that - a wrong-area room in the payload is still fenced.)
fresh_client() ; load_plugin()
room(F3) ; tick()
farm("start")
emit("map.area.rooms",
  '{ "area": "Farmland", "rooms": [ '
  .. '{ "num": 4, "name": "Thicket", "area": "Woods", "exits": { "w": 3 } } ] }',
  "3s-map-gmcp")
sent = {}
fire_timers()
check(#sent == 0, "an adopted wrong-area room is still outside the fence")
check(said("filed under other area names, outside this fence: Woods (1)"),
      "...and the answer SAYS which offered rooms live under other names")

-- 27. THE SHARED STORE (API 1.14): world-truth is shared across characters; knobs are not.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("never warband")
farm("exclude smurfette")
farm("party stabby")
farm("pace 3")
disconnect()
check(shared["graph"] ~= nil and shared["never"] ~= nil and shared["excludes"] ~= nil
      and shared["party"] ~= nil, "graph, never-list, excludes and party land in the shared store")
check(store["graph"] == nil and store["never"] == nil, "...not in the private one")
check(store["pace"] == "3", "...while the pace knob stays private to this profile")
check(shared["pace"] == nil, "...and never leaks into the shared file")

-- 27b. Pre-shared data is adopted once; a shared value already present wins.
fresh_client()
store["never"] = '["warband"]'
load_plugin()
room(F3)
farm("start")
sent = {}
contents(GUARD)
prompt()
check(#sent == 0, "an old private never-list is adopted and enforced")
check(shared["never"] ~= nil, "...into the shared store")

-- 27c. No scrye.shared on the host: everything still works out of the private store.
fresh_client()
scrye.shared = nil
load_plugin()
explore()
farm("start")
farm("never warband")
disconnect()
check(store["never"] ~= nil, "no scrye.shared: the never-list saves privately as before")

-- 29. STAMPS DO NOT SURVIVE A RELOAD - the live 4-room-orbit bug (Joakim, 25 Aug).
--     The clock is session-local, so persisted stamps from last session (large) made every
--     already-touched room this session (stamps near zero) permanently "staler" than the
--     rooms not yet reached, and the patrol orbited the same few rooms forever. On load
--     every room is stamp-zero: not visited THIS run, all equally due.
fresh_client() ; load_plugin()
explore()                                  -- rooms 1..4 with stamps 1..5 on the old clock
for _ = 1, 200 do tick() end               -- the old session runs long: big clock
room(F1) ; room(F3)                        -- restamp a couple of rooms up at ~200
farm("start") ; farm("stop")
disconnect()                               -- persists the graph, big stamps and all
fresh_client(true) ; load_plugin()         -- new session: the clock is back at zero
room(F3) ; tick()                          -- we stand in 3; its stamp is now ~0
farm("start")
local visited = {}
for i = 1, 12 do
  sent = {}
  fire_timers()
  local mv = sent[1]
  if not mv then break end
  -- answer honestly from room 3's little world: 3 -w- 2 -w- 1
  local at = { w = { [3] = F2, [2] = F1 }, e = { [1] = F2, [2] = F3 } }
  -- track where we are by replaying: simplest is to accept either direction and feed the
  -- right room; the check below is about COVERAGE, not the exact route
  if mv == "w" then
    room(visited.at == 1 and F1 or (visited.at == 2 and F1 or F2))
    visited.at = (visited.at == 2) and 1 or 2
  else
    room(visited.at == 1 and F2 or F3)
    visited.at = (visited.at == 1) and 2 or 3
  end
  visited[visited.at] = true
end
check(visited[1] and visited[2], "after a reload the patrol reaches the OLD rooms, not an orbit")

-- 30. A POISONED GRAPH HEALS - the second live orbit mechanism (Joakim, 25 Aug): the
--     shared graph held rooms under the right NUMBERS but the wrong (empty) area, so the
--     mapper's offer said "already known" while the exact-area fence could not see them,
--     and no amount of re-offering ever fixed it. The mapper is the authority on where a
--     room is: a filed-area disagreement is corrected in place, stamp kept, and the
--     correction is saved - the poison is gone from the store, not just from this session.
fresh_client()
shared["graph"] = '{ "rooms": [ '
  .. '{ "num": 1, "name": "Ruin",   "area": "", "exits": { } }, '
  .. '{ "num": 2, "name": "Rubble", "area": "", "exits": { } } ] }'
load_plugin()
room(F3) ; tick()
farm("start")                              -- counts 1 room: the poison is invisible
emit("map.area.rooms",
  '{ "area": "Farmland", "rooms": [ '
  .. '{ "num": 1, "name": "Barn", "area": "Farmland", "exits": { "e": 2 } }, '
  .. '{ "num": 2, "name": "Yard", "area": "Farmland", "exits": { "w": 1, "e": 3 } } ] }',
  "3s-map-gmcp")
check(said("offered 2 room(s) for this area - 0 adopted, 2 corrected"),
      "rooms known by number but filed under the wrong area are corrected, and it says so")
sent = {}
fire_timers()
check(#sent == 1 and sent[1] == "w", "...and the fence reaches them at once")
local g30 = decode(shared["graph"] or "") or {}
local persisted = false
for _, r in ipairs(g30.rooms or {}) do
  if tonumber(r.num) == 1 and r.area == "Farmland" and r.name == "Barn"
     and type(r.exits) == "table" and tonumber(r.exits.e) == 2 then persisted = true end
end
check(not persisted and shared["graph"] == '{"rooms":[],"by":"3s-map-gmcp"}',
      "...and the Farmer's own saved copy is handed over: the map plugin keeps the map now (1.16.0)")

-- 30b. An answer that lost its per-room areas in transit still files rooms under the
--      area the farmer ASKED about - it is the only area the mapper was asked for, and
--      "" would just brew fresh poison.
fresh_client() ; load_plugin()
room(F3) ; tick()
farm("start")
emit("map.area.rooms",
  '{ "area": "Farmland", "rooms": [ { "num": 2, "name": "Yard", "exits": { "w": 1, "e": 3 } } ] }',
  "3s-map-gmcp")
check(said("offered 1 room(s) for this area - 1 adopted, 0 corrected"),
      "a room offered with no area at all is still adopted")
sent = {}
fire_timers()
check(#sent == 1 and sent[1] == "w", "...filed under the asked-for area, inside the fence")

-- 31. THE MAPPER'S RESOLVED EXITS FILL THIS GRAPH'S GAPS - the live 2295 case (Joakim,
--     25 Aug): the server reports some exits with destination 0 even outside the sea
--     (Smurfland 1849's n reads 0), so the room behind one is in the graph but no edge
--     reaches it - NO PATH inside the fence, forever. The mapper resolves such exits by
--     walking them; its offer carries the number, and the merge adopts it. 'farm rooms'
--     is the report that shows the room cut off before and reachable after.
fresh_client()
shared["graph"] = '{ "rooms": [ '
  .. '{ "num": 1, "name": "Barn", "area": "Farmland", "exits": { "e": 2 } }, '
  .. '{ "num": 2, "name": "Yard", "area": "Farmland", "exits": { "w": 0, "e": 3 } } ] }'
load_plugin()
room(F3) ; tick()
farm("start")
clear() ; farm("rooms")
check(said("1  Barn  NO PATH inside the fence"),
      "a room behind an unresolved (0) exit is reported cut off")
check(said("2  Yard  not yet this run"), "...its neighbour is reachable, just not visited")
clear()
emit("map.area.rooms",
  '{ "area": "Farmland", "rooms": [ '
  .. '{ "num": 2, "name": "Yard", "area": "Farmland", "exits": { "w": 1, "e": 3 } } ] }',
  "3s-map-gmcp")
check(said("and 1 exit destination(s) the mapper had resolved were filled in"),
      "the mapper's resolved destination fills the gap, and the answer says so")
clear() ; farm("rooms")
check(said("1  Barn  not yet this run"), "...and the cut-off room is now inside the fence")
local g31 = decode(shared["graph"] or "") or {}
local merged = false
for _, r in ipairs(g31.rooms or {}) do
  if tonumber(r.num) == 2 and type(r.exits) == "table" and tonumber(r.exits.w) == 1 then merged = true end
end
check(not merged and shared["graph"] == '{"rooms":[],"by":"3s-map-gmcp"}',
      "...and nothing of it is written to a copy of the Farmer's own (1.16.0)")
clear()
emit("map.area.rooms",
  '{ "area": "Farmland", "rooms": [ '
  .. '{ "num": 2, "name": "Yard", "area": "Farmland", "exits": { "w": 1, "e": 3, "n": 0 } } ] }',
  "3s-map-gmcp")
check(not said("filled in"),
      "an unresolved (0) destination in the offer fills nothing - and does not claim to")
sent = {}
fire_timers() ; room(F2) ; tick()
fire_timers()
check(#sent == 2 and sent[1] == "w" and sent[2] == "w",
      "...and the patrol walks through the healed edge to the once-cut-off room")

-- 32. NEAREST-STALEST AND THE CIRCUIT NOTE. Among equally-stale rooms the patrol goes to
--     the NEAREST (the old lowest-number rule marched a fresh start across the area to
--     its lowest-numbered corner - watched live, that reads as an orbit). And the first
--     time the stalest reachable room is one already visited this run, the patrol says a
--     full circuit is done - once - so "the same rooms again" reads as looping, not stuck.
room(F1) ; tick()
clear()
fire_timers()                              -- all visited now: the next target is a re-visit
check(said("full circuit - every reachable Farmland room visited this run; looping"),
      "the first re-visit target announces the circuit is complete")
clear()
room(F2) ; tick()
fire_timers()
check(not said("full circuit"), "...and it is said once per patrol, not every lap")
clear() ; farm("rooms")
check(said("visited 3 of 3 this run"), "'farm rooms' counts the whole circuit as visited")

-- 32b. NEAREST beats lowest-numbered. Room 9 one step away (n) and room 1 two steps away
--      (w,w) are equally stale; the patrol must take the near one. The old rule picked
--      the lowest number - room 1 - and a fresh start in a big area walked its whole
--      length before touching the room next door.
fresh_client()
shared["graph"] = '{ "rooms": [ '
  .. '{ "num": 1, "name": "Barn", "area": "Farmland", "exits": { "e": 2 } }, '
  .. '{ "num": 9, "name": "Shed", "area": "Farmland", "exits": { "s": 3 } } ] }'
load_plugin()
room(F2) ; tick()                          -- rooms 2 and 3 are stamped by standing in them;
room(F3) ; tick()                          -- 1 (far) and 9 (adjacent) are equally stale
farm("start")
sent = {}
fire_timers()
check(#sent == 1 and sent[1] == "n",
      "of two equally-stale rooms the patrol goes to the NEAR one, not the low-numbered one")

-- 32c. A new patrol gets its own circuit note.
room('{ "num": 9, "name": "Shed", "area": "Farmland", "exits": { "s": 3 } }') ; tick()
room(F1) ; tick()                          -- an unexplained move: stops the patrol, stamps 1
farm("start")                              -- every reachable room now carries a stamp
sent = {} ; clear()
fire_timers()                              -- the very first pick is a re-visit
check(said("full circuit"), "a restarted patrol announces its own completed circuit anew")
room(F2) ; tick()                          -- land the step so the next patrol starts clean
farm("stop")
farm("start")
sent = {} ; clear()
fire_timers()
check(said("full circuit"),
      "...and again after the NEXT restart: the flag is per patrol, not per load")

-- 33. TRAVEL (phase 4): 'farm go <area>' asks the mapper (map.goto) and starts the patrol
--     on map.walk.arrived. The farmer never walks the trip itself - the mapper's walk
--     contract answers with exactly one of arrived/stopped, and both ends are handled.

-- 33a. The ask goes out; silence (no mapper loaded) is caught, not waited on forever.
fresh_client() ; load_plugin()
room(F3) ; tick()
farm("go farmland")
local ask = emitted_ev("map.goto")
check(ask ~= nil and ask.area == "farmland", "'farm go' asks the mapper with the typed area")
check(said("asking the mapper"), "...and says it is asking")
clear()
fire_timers()                                -- the nobody-answered timer
check(said("no mapper answered"), "silence is reported: no mapper, or one too old for map.goto")
clear() ; farm("status")
check(not said("traveling"), "...and the trip state is cleared")

-- 33b. A refusal (map.walk.stopped) ends the trip and repeats the mapper's reason.
farm("go farmland")
emit("map.walk.stopped", '{ "reason": "no known route into \'farmland\'" }', "3s-map-gmcp")
check(said("did not finish - no known route"), "a stopped walk ends the trip, reason and all")
clear()
fire_timers()
check(not said("no mapper answered"), "...and the silence timer went down with it")

-- 33b2. An answered trip's timer is CANCELLED, not just outlived: a second trip started
--       inside the first one's two-second window must not be shot down by the first
--       trip's stale timer when it fires.
farm("go farmland")
emit("map.walk.stopped", '{ "reason": "held" }', "3s-map-gmcp")
farm("go woods")                             -- within the first trip's window
emit("map.walk.started", '{ "target": 9, "steps": 4 }', "3s-map-gmcp")
clear()
fire_timers()
check(not said("no mapper answered"),
      "an earlier trip's silence timer cannot kill the trip after it")
clear() ; farm("status")
check(said("traveling to 'woods'"), "...which is still in flight")
farm("stop")

-- 33c. The good path: started is narrated, arrived starts the patrol where we landed.
farm("go farmland")
emit("map.walk.started", '{ "target": 1, "steps": 2 }', "3s-map-gmcp")
check(said("walking us toward"), "the mapper taking the walk is narrated")
clear()
emit("map.walk.arrived", '{ "num": 3 }', "3s-map-gmcp")   -- we stand in 3 already
check(said("patrolling Farmland"), "arrival starts the patrol, locked where we landed")
clear() ; farm("status")
check(not said("traveling"), "...and the trip is over - arrived consumed it")
farm("stop")

-- 33d. The dispatch-order race (phase B, F5): the mapper announces the arrival BEFORE
--      our own Room.Info hook has processed the same burst. Its map.room feed - emitted
--      right before the arrival, in Room.Info's shape - is what closes the gap: fed
--      through the same handler, `here` is right by the time arrived follows it, and the
--      start is immediate. No timer is armed for it any more.
clear()
farm("go farmland")
emit("map.room", F1, "3s-map-gmcp")                        -- the mapper saw room 1 first
emit("map.walk.arrived", '{ "num": 1 }', "3s-map-gmcp")   -- our own hook has not run yet
check(said("patrolling Farmland"), "map.room ahead of the arrival: the start is immediate and locks the right area")
room(F1) ; tick()                            -- our own copy of the burst lands late...
clear() ; farm("status")
check(said("patrolling") and not said("stopped"), "...and the late second copy is not a move: the patrol is untouched")
farm("stop")

-- 33e. 'farm stop' mid-trip cancels it and takes the mapper's walk down too.
clear()
farm("go farmland")
farm("stop")
check(said("travel cancelled"), "'farm stop' cancels a trip in flight")
check(emitted[#emitted] ~= nil and emitted[#emitted].ev == "map.stop",
      "...and tells the mapper to stop the walk")
clear()
emit("map.walk.arrived", '{ "num": 1 }', "3s-map-gmcp")
check(not said("patrolling"), "...and a late arrival event starts nothing")

-- 33f. 'farm go' while patrolling stops the patrol first - one driver at a time.
farm("start")
clear()
farm("go elsewhere")
check(said("patrol stopped - traveling first"), "a running patrol yields to the trip")
farm("stop")

-- =====================================================================
-- PHASE A SAFETY (2 Sep 2026, Plan-Map-Farmer-Round2 F1-F3): the three that decide
-- whether the bot can be left alone for ten minutes.

-- 34. THE HP GATE. Under the start floor no fight is started and no step goes out - it
--     rests exactly as the Seid floor does - and the prompt honours it too: a mob in the
--     room is not a reason to fight at 20% HP.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("hp 50")
state["char.vitals.hp"] = "200"            -- 20% of 1000
contents(CUR)
sent = {}
prompt()
check(#sent == 0, "hp gate: a mob in the room is NOT attacked under the start floor")
check(said("HP low (20% < 50%)"), "...and the reason names the numbers")
fire_timers()                              -- pace timer / rest timer
check(#sent == 0, "hp gate: no step goes out either")
state["char.vitals.hp"] = "900"
fire_timers()                              -- the rest timer finds us fit
check(said("recovered - patrol resuming"), "hp gate: recovery resumes")
sent = {}
prompt()
check(#sent == 1 and sent[1] == "kill cur", "hp gate: ...and the mob is attacked once fit")

-- 34b. MIP is the fallback feed for the same gate.
fresh_client() ; load_plugin()
state["char.vitals.hp"], state["char.vitals.maxhp"] = nil, nil
state["character.health.current"], state["character.health.max"] = "300", "1000"
explore()
farm("start")
farm("hp 50")
contents(CUR)
sent = {}
prompt()
check(#sent == 0 and said("HP low (30% < 50%)"), "hp gate: reads character.health.* when Char.Vitals is absent")

-- 34c. A floor with no number behind it refuses to run - "unknown" is not "fine".
fresh_client() ; load_plugin()
state["char.vitals.hp"], state["char.vitals.maxhp"] = nil, nil
explore()
clear()
farm("start")
check(said("no HP feed has spoken") and not said("patrolling Farmland"), "hp gate: no feed + a floor = refused start")
farm("hp 0 0")
farm("start")
check(said("patrolling Farmland"), "hp gate: ...and with the floors off it starts")

-- 34d. Floors persist, and 'farm hp' alone reports them.
fresh_client(true) ; load_plugin()
clear() ; farm("hp")
check(said("start off, panic off"), "hp: the floors survive a reload and are reported")
farm("hp 40 15") ; farm("panic flee")
fresh_client(true) ; load_plugin()
clear() ; farm("hp")
check(said("start 40%, panic 15%"), "hp: set floors survive a reload")
clear() ; farm("panic")
check(said("'flee'"), "panic: the command survives a reload")
farm("panic -") ; farm("hp 50 0")

-- 34x. THE ELEVATOR IS NOT A ROOM TO PATROL (17 Sep). The car is in the same area as its
--      lobbies and the lobby's 'n' leads into it, so by area alone it is fenced in - and
--      the patrol rode the Megacity lift. The mapper's shifting mark on the car's 's'
--      rides along in map.area.rooms and map.room; a link into a room whose way back is
--      marked shifting is not a patrol link - the mapper's own layout rule.
local LOBBY = '{ "num": 30, "name": "Floor 30 Lobby", "area": "Tower", "exits": { "n": 46, "e": 31 } }'
local HALL  = '{ "num": 31, "name": "Floor 30 Hall",  "area": "Tower", "exits": { "w": 30 } }'
local CAR   = '{ "num": 46, "name": "Elevator",       "area": "Tower", "exits": { "s": 30 } }'
fresh_client() ; load_plugin()
room(LOBBY) ; tick() ; room(CAR) ; tick()          -- stood in the car once, by the server's
room(LOBBY) ; tick() ; room(HALL) ; tick() ; room(LOBBY) ; tick()   -- mark-less payload
farm("start")
emit("map.area.rooms",
  '{ "area": "Tower", "rooms": [ '
  .. '{ "num": 30, "name": "Floor 30 Lobby", "area": "Tower", "exits": { "n": 46, "e": 31 } }, '
  .. '{ "num": 31, "name": "Floor 30 Hall",  "area": "Tower", "exits": { "w": 30 } }, '
  .. '{ "num": 46, "name": "Elevator",       "area": "Tower", "exits": { }, "shift": { "s": true } } ] }',
  "3s-map-gmcp")
sent = {}
for _ = 1, 6 do fire_timers() ; if #sent > 0 then break end end
check(#sent >= 1 and sent[1] ~= "n",
      "the car - never visited, so the stalest room - is NOT stepped into: its way back shifts")
check(sent[1] == "e", "...the hall is the patrol's next room instead")
clear() ; farm("rooms")
check(not said("cut off") or said("46"), "(the car is simply outside the fence)")
-- The mark survives the round trip through the graph store, and arrives by map.room too.
disconnect() ; fresh_client(true) ; load_plugin()
room(HALL) ; tick() ; room(LOBBY) ; tick()  -- these two fresh, the car (last 0) the stalest
farm("start") ; sent = {}
for _ = 1, 6 do fire_timers() ; if #sent > 0 then break end end
check(sent[1] == "e", "the mark is persisted with the graph: a fresh session still keeps out of the car")
farm("stop")
fresh_client() ; load_plugin()
room(LOBBY) ; tick()
emit("map.room", '{ "num": 46, "name": "Elevator", "area": "Tower", "exits": { "s": 30 }, "shift": { "s": true } }', "3s-map-gmcp")
room(CAR) ; tick()                          -- the server's own payload, mark-less, follows...
room(LOBBY) ; tick() ; room(HALL) ; tick() ; room(LOBBY) ; tick()   -- ...and the car is stalest
farm("start") ; sent = {}
for _ = 1, 6 do fire_timers() ; if #sent > 0 then break end end
check(sent[1] == "e", "a mark learned from map.room is kept through the server's own mark-less Room.Info")

-- 34y. WITHHELD DESTINATIONS SURVIVE THE ARRIVAL (17 Sep). Megacity lists most exits
--      with destination 0; the mapper walks them and hands the destinations over at
--      'farm start'. Each arrival then REPLACED the room's exits with the server's
--      zeros, and the handover leaked away one room at a time until only told links
--      were left - a four-room orbit round the Central Plaza.
local PZ1 = '{ "num": 61, "name": "Plaza",  "area": "Plaza", "exits": { "e": 0, "w": 0 } }'   -- both withheld
local PZ2 = '{ "num": 62, "name": "East",   "area": "Plaza", "exits": { "w": 0 } }'
local PZ3 = '{ "num": 63, "name": "West",   "area": "Plaza", "exits": { "e": 0 } }'
fresh_client() ; load_plugin()
room(PZ1) ; tick()
farm("start")
emit("map.area.rooms",
  '{ "area": "Plaza", "rooms": [ '
  .. '{ "num": 61, "name": "Plaza", "area": "Plaza", "exits": { "e": 62, "w": 63 } }, '
  .. '{ "num": 62, "name": "East",  "area": "Plaza", "exits": { "w": 61 } }, '
  .. '{ "num": 63, "name": "West",  "area": "Plaza", "exits": { "e": 61 } } ] }',
  "3s-map-gmcp")
check(said("2 exit destination(s) the mapper had resolved were filled in"), "the mapper's walked destinations fill the plaza's withheld exits")
sent = {}
fire_timers()
check(#sent == 1 and (sent[1] == "e" or sent[1] == "w"), "...and the patrol can leave the plaza")
local went = sent[1]
room(went == "e" and PZ2 or PZ3) ; tick()          -- the server's own zeros again, on arrival
fire_timers()                                       -- back to the plaza (the only link)
room(PZ1) ; tick()                                  -- and the PLAZA's arrival: zeros for e and w
sent = {}
fire_timers()
check(#sent == 1 and sent[1] == (went == "e" and "w" or "e"),
      "an arrival's withheld destinations keep what the handover resolved: the other side is still reachable")
clear() ; farm("rooms")
check(not said("NO PATH"), "...and nothing is cut off - no orbit")
-- a direction the server no longer lists IS gone, and one it names is its own
room('{ "num": 61, "name": "Plaza", "area": "Plaza", "exits": { "e": 99 } }') ; tick()
clear() ; farm("rooms")
check(said("63  West  NO PATH"), "a direction the server dropped is dropped: the west room is cut off now")

-- 35. THE PANIC FLOOR. Mid-fight, HP under it: the patrol stops for good, a notify goes
--     out (the phone hears it), and the chosen command is sent once.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("hp 0 30") ; farm("panic flee")
contents(CUR)
prompt()                                   -- kill cur
combat('{ "attacker": "Small cur", "rounds": 3, "target": "you" }')
state["char.vitals.hp"] = "250"            -- 25%
sent = {}
clear()
tick()
check(said("HP 25% under the panic floor of 30%") and said("patrol stopped"), "panic: the patrol stops with the reason")
check(#sent == 1 and sent[1] == "flee", "panic: the chosen command goes out once")
check(#notified > 0 and notified[#notified]:find("panic floor", 1, true) ~= nil, "panic: ...and it notifies")
sent = {}
tick()
check(#sent == 0, "panic: nothing more is sent on the next tick - stopped is stopped")
clear() ; farm("status")
check(said("off."), "panic: ...and the patrol is off")
farm("panic -")

-- 36. THE HUNT WATCHDOG. A 'kill' nothing answers - no combat, no "There is no X here" -
--     gives the name up for this room and asks the roster again; with nothing left the
--     patrol steps on instead of standing forever with its fists up.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(TWO)
prompt()                                   -- kill cur, and then... nothing
sent = {}
for _ = 1, 8 do tick() end                 -- hunt_wait is 8 s
check(#sent == 0, "watchdog: nothing happens inside the wait")
clear()
tick()
check(said("went unanswered for 8s") and said("giving up on Small cur"), "watchdog: the name is given up after the wait")
check(#sent == 1 and sent[1] == "kill abhorrence", "watchdog: ...and the next name is tried")
sent = {}
for _ = 1, 9 do tick() end
check(#sent == 0 or sent[1] ~= "kill abhorrence", "watchdog: the second name is given up too")
fire_timers()                              -- the pace timer the hunt's end scheduled
local stepped = false
for _, c in ipairs(sent) do if c == "w" or c == "e" then stepped = true end end
check(stepped, "watchdog: ...and with nothing left to swing at, the patrol steps on")
-- the give-ups are per room: back in the room later, the roster is trusted again
-- the give-ups are per room: the step lands in the Yard, the same two names there are
-- a fresh roster, and the cur is swung at again
room(sent[#sent] == "w" and F2 or W4)
sent = {}
contents(TWO)
prompt()
check(#sent == 1 and sent[1] == "kill cur", "watchdog: give-ups are forgotten in the next room")

-- 36b. A fight that DID start is not a watchdog case, however long it runs.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(CUR)
prompt()
combat('{ "attacker": "Small cur", "rounds": 1, "target": "you" }')
sent = {} ; clear()
for _ = 1, 12 do combat('{ "attacker": "Small cur", "rounds": 5, "target": "you" }') ; tick() end
check(#sent == 0 and not said("went unanswered"), "watchdog: a live fight never trips it")

-- 36c. NO SWITCHING MID-FIGHT (1.8.1, Joakim 18 Oct 2026: it opened on a Wiremouth guard
--      and a few rounds later swung at a mob with another name in the same room). The
--      watchdog timed a 'kill' from when it was SENT, so one quiet Char.Combat more than
--      hunt_wait into a long fight read as "unanswered", gave the live target up and
--      swung at the next name. A new 'kill' now goes out only once the fight is over.
local function fight_two()
  fresh_client() ; load_plugin()
  explore()
  farm("start")
  contents(TWO)
  prompt()                                 -- kill cur
  combat('{ "attacker": "Small cur", "rounds": 1, "target": "you" }')
  for _ = 1, 10 do combat('{ "attacker": "Small cur", "rounds": 3, "target": "you" }') ; tick() end
  sent = {} ; clear()
end
local function swung_other()
  for _, c in ipairs(sent) do if c == "kill abhorrence" then return true end end
  return false
end

-- one quiet payload between rounds, ten seconds into the fight
fight_two()
combat('{ "attacker": "", "rounds": 0, "target": "" }')
tick() ; tick()
combat('{ "attacker": "Small cur", "rounds": 3, "target": "you" }')   -- the fight goes on
fire_timers() ; tick()
check(not swung_other(), "mid-fight: a quiet moment does not switch to another mob")
check(not said("giving up on Small cur"), "mid-fight: ...and the live target is not given up on")

-- 36d. THE REAL SHAPE (Joakim, 8 Nov 2026, Southern Walkway floor 40: it opened on Dagger
--      Jack and a few rounds later "You turn to attack Red Veil"). Char.Combat starts a
--      fight - and every NEW attacker joining it - at rounds 0 with the attacker's name and
--      HP (the 23 Oct capture: rounds 0, then 1, 2...). Reading rounds 0 as "no fight"
--      called a live fight over, or never engaged the hunt, and the next 'kill' went out.
local function fight_real()
  fresh_client() ; load_plugin()
  explore()
  farm("start")
  contents(TWO)
  prompt()                                 -- kill cur
  sent = {} ; clear()
end
fight_real()
for _ = 1, 12 do
  combat('{ "target": "you", "rounds": 0, "attacker": "Small cur", "attacker_hp": 95 }') ; tick()
end
fire_timers() ; tick()
check(not swung_other(), "rounds 0 with a named attacker is a fight: no second 'kill' (" .. table.concat(sent, ",") .. ")")
check(not said("giving up on Small cur"), "...and the target it is fighting is not given up on")
fight_real()
combat('{ "target": "you", "rounds": 1, "attacker": "Small cur", "attacker_hp": 90 }')
combat('{ "target": "you", "rounds": 2, "attacker": "Small cur", "attacker_hp": 80 }')
clear()
combat('{ "target": "you", "rounds": 0, "attacker": "Vile abhorrence", "attacker_hp": 100 }')   -- joins in
check(not said("combat over"), "a second attacker joining at rounds 0 does not end the fight")
for _ = 1, 4 do tick() end
fire_timers() ; tick()
check(not swung_other(), "...and does not pull a 'kill' onto it (" .. table.concat(sent, ",") .. ")")
-- the real end is still an end
sent = {}
combat('{ "target": "", "rounds": 0, "attacker": "", "attacker_hp": 0 }')
fire_timers()
check(sent[1] == "kill cur", "the empty payload still ends the fight: the hunt goes on (" .. table.concat(sent, ",") .. ")")
-- ...and so does a terminal that keeps the name but reports the HP at 0
fight_real()
combat('{ "target": "you", "rounds": 3, "attacker": "Small cur", "attacker_hp": 20 }')
sent = {}
combat('{ "target": "you", "rounds": 0, "attacker": "Small cur", "attacker_hp": 0 }')
fire_timers()
check(sent[1] == "kill cur" or sent[1] == "kill abhorrence", "a named terminal at 0 HP ends the fight too (" .. table.concat(sent, ",") .. ")")

-- a second mob joining in: still the first one until it is dead
fight_two()
combat('{ "attacker": "Vile abhorrence", "rounds": 1, "target": "you" }')
for _ = 1, 5 do tick() end
fire_timers()
check(not swung_other(), "mid-fight: a second attacker does not pull the target over")

-- the payloads simply stop (no terminal at all): over only once it has gone stale, and
-- then the same mob is checked first - the cur is still listed, so it is the cur
fight_two()
for _ = 1, 14 do tick() end                -- CC_STALE is 8: over by staleness, well past hunt_wait
fire_timers()
check(not swung_other(), "mid-fight: a fight gone quiet does not jump to another name")
check(not said("giving up on Small cur"), "mid-fight: ...nor give up the mob it was fighting")
check(sent[#sent] == "kill cur", "mid-fight: the room is checked with the same mob first ("
      .. tostring(sent[#sent]) .. ")")

-- wounded, it is a new roster name, and the refresh may list the other mob first: the
-- mob being fought is still the one swung at once the fight has gone quiet
fight_two()
contents('{ "full": 1, "items": [ { "name": "Vile abhorrence", "type": "monster" }, '
         .. '{ "name": "Small cur [scratched]", "type": "monster" } ] }')
for _ = 1, 14 do tick() end
fire_timers()
check(sent[#sent] == "kill cur", "mid-fight: a wound tag and a reordered roster do not change the target ("
      .. tostring(sent[#sent]) .. ")")

-- and once the cur is really dead, the next mob IS fought - after the breath
fight_two()
fire_trigger("dealt the killing blow", "You", "Small cur")
combat('{ "attacker": "", "rounds": 0, "target": "" }')
fire_timers()
check(swung_other(), "after the kill: the next mob in the room is fought")

-- a 'kill' that is refused mid-fight ("There is no X here") waits for the fight as well
fight_two()
fire_trigger("There is no", "cur")
check(#sent == 0, "mid-fight: a refusal does not send another kill while the fight is on")

-- 37. KEYWORD CANDIDATES: the owner in "in service to <owner>" is never the first swing.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(GUARD)
sent = {}
prompt()
check(#sent == 1 and sent[1] == "kill warband", "keywords: 'A warband in service to Goran' swings at the warband, not at Goran")
fresh_client() ; load_plugin()
explore()
farm("start")
contents('{ "full": 1, "items": [ { "name": "A guard of the gate (sleeping)", "type": "monster" } ] }')
sent = {}
prompt()
check(#sent == 1 and sent[1] == "kill gate", "keywords: last plain word first, a (parenthesis) stripped")
fire_trigger("There is no", "gate")
check(sent[#sent] == "kill guard", "keywords: ...then the next word back")

-- =====================================================================
-- PHASE B (Plan-Map-Farmer-Round2 F4/F5/F7): the line-of-sight grid decides where the
-- patrol goes next, and one command of yours goes out after every kill.

local function losmap(rows)
  local q = {}
  for i, r in ipairs(rows) do q[i] = '"' .. r .. '"' end
  local json = '{ "kind": "los", "rows": [ ' .. table.concat(q, ", ") .. ' ] }'
  for _, h in ipairs(gmcp_hooks) do if h.pkg == "Room.Map" then h.fn(json) end end
end
local function first_move()
  for _, c in ipairs(sent) do if MOVES_B[c] then return c end end
  return nil
end
MOVES_B = { n=1,s=1,e=1,w=1,ne=1,nw=1,se=1,sw=1,u=1,d=1 }

-- 40. Mobs in sight beat staleness. Standing in the Yard (2) with the Fence (3) the
--     stalest room but the grid showing monsters west in the Barn (1): the patrol goes west.
fresh_client() ; load_plugin()
explore()                                   -- ends on 3
room(F2) ; tick() ; room(F1) ; tick() ; room(F2) ; tick()   -- 3 is now the stalest
losmap({ "m-@-O" })
farm("start")
sent = {}
fire_timers()
check(first_move() == "w", "LOS: the room the grid shows monsters in is chosen over the stalest one")
farm("stop")

-- 40a. Your own followers are not mobs in sight. Standing in the Yard (2) with never-listed
--      hirdmadrs in the roster, step east to the Fence (3): they trail a room behind, so
--      the grid on arrival shows 'm' in the Yard. The Yard was quiet when we left it
--      (nothing attackable), so that 'm' is them - the patrol does not turn round for it.
fresh_client() ; load_plugin()
explore()                                   -- ends on 3
farm("never hirdmadr")
room(F2) ; tick()
contents('{ "full": 1, "items": [ { "name": "Goran\'s hirdmadr", "type": "monster" }, { "name": "Goran\'s hirdmadr", "type": "monster" } ] }')
room(F1) ; tick() ; room(F2) ; tick()       -- 3 is now the stalest, we stand in 2
farm("start")
sent = {}
fire_timers()                               -- steps e to 3
check(first_move() == "e", "(setup) the patrol steps east to the stalest room")
room(F3) ; tick()
losmap({ "m-@-O" })                         -- the guards, one room behind, in the Yard
sent = {}
fire_timers()
check((state["plugin.3s-farmer.counters"] or ""):find("(stalest)", 1, true) ~= nil,
      "LOS: an 'm' on the quiet room we just left is our own followers, not a target - staleness led the step")
farm("stop")
-- ...but a room we left EMPTY is not "quiet" in that sense: an 'm' appearing there is
-- something new (a spawn, a wanderer), and the patrol goes to look
fresh_client() ; load_plugin()
explore()
room(F2) ; tick()
contents(EMPTY)
room(F1) ; tick() ; room(F2) ; tick()
farm("start")
sent = {}
fire_timers()                               -- steps e to 3
room(F3) ; tick()
losmap({ "m-@-O" })
sent = {}
fire_timers()
check((state["plugin.3s-farmer.counters"] or ""):find("(mobs in sight)", 1, true) ~= nil,
      "LOS: an 'm' on a room that was empty when we left it is a room worth going back to - the map led")
farm("stop")

-- 41. SEEK (1.9.0, Joakim 20 Oct 2026): "search for a party member in an area ... it
--     wouldn't stop to fight mobs, just keeps going until it finds the person".
local WALKER   = '{ "full": 1, "items": [ { "name": "Jarl of Ein, Walker hinn Hersir af Sigurdsson", "type": "player" } ] }'
local STRANGER = '{ "full": 1, "items": [ { "name": "Skeksis the Shadow", "type": "player" } ] }'
local SKY      = '{ "full": 1, "items": [ { "name": "Lord Skywalkers", "type": "player" } ] }'

-- it fights nothing on the way
fresh_client() ; load_plugin()
explore()
farm("seek walker")
check(said("searching for walker"), "seek: it says what it is looking for")
contents(TWO)
sent = {}
prompt() ; fire_timers()
local killed = false
for _, c in ipairs(sent) do if c:find("^kill ") then killed = true end end
check(not killed, "seek: monsters in the room are not attacked")
check(first_move() ~= nil, "seek: ...it walks on past them")
farm("stop")

-- it goes TOWARD a player the grid shows (the patrol goes away from them)
fresh_client() ; load_plugin()
explore()
room(F2) ; tick() ; room(F1) ; tick() ; room(F2) ; tick()   -- 3 is the stalest, we stand in 2
losmap({ "p-@-O" })                         -- a player west, in the Barn
farm("seek walker")
sent = {}
fire_timers()
check(first_move() == "w", "seek: the room the grid shows a player in is chosen over the stalest one")

-- the wrong player: it keeps going, and that room stops pulling it for a while
room(F1) ; tick()
contents(STRANGER)
check(not said("found"), "seek: somebody else is not who it is looking for")
sent = {}
fire_timers()                               -- to the stalest room, the Fence: Barn > Yard > Fence
check(#sent == 2 and sent[1] == "e" and sent[2] == "e",
      "seek: a burst - the leg's steps go out at once (" .. table.concat(sent, ",") .. ")")
room(F2) ; tick()                           -- the first lands; the second is already on its way
losmap({ "p-@-O" })                         -- Skeksis is still in the Barn
sent = {}
fire_timers()
check(#sent == 0, "seek: mid-burst nothing more goes out, and the checked Barn does not pull it back")
clear()
for _ = 1, 9 do tick() end
check(not said("never landed") and not said("patrol stopped"), "seek: the burst's later step is awaited like any step")

-- the right player: it stops, says where, and buzzes the phone
room(F3) ; tick()
clear() ; notified = {}
contents(WALKER)
check(said("found walker here - Fence (3)"), "seek: finding them stops the search and says where")
check(#notified > 0 and notified[#notified]:find("found walker", 1, true) ~= nil, "seek: ...and notifies")
sent = {}
for _ = 1, 15 do tick() end ; fire_timers()
check(first_move() == nil, "seek: nothing walks after the find")
clear() ; farm("status")
check(said("off."), "seek: ...the search is off")

-- names match whole words only (checked in the room the search starts from: moving the
-- character ourselves would read as "something moved us" and stop it)
fresh_client() ; load_plugin()
explore()
farm("seek walker")
clear()
contents(SKY)
check(not said("found"), "seek: 'walker' does not find 'Skywalkers'")
check((state["plugin.3s-farmer.status"] or ""):find("SEEKING", 1, true) ~= nil, "seek: ...and the search goes on")
farm("stop")

-- a search leaves no verdicts behind: the rooms it walked past mobs in are not "nothing
-- worth fighting" to the next patrol, which still goes where the grid shows monsters
fresh_client() ; load_plugin()
explore()                                   -- ends on 3
farm("seek walker")
contents(TWO) ; prompt()                    -- mobs in the Fence, not fought
farm("stop")
room(F2) ; contents(EMPTY) ; tick() ; room(F3) ; contents(TWO) ; tick()
room(F2) ; contents(EMPTY) ; tick()         -- the Barn (1) is the stalest now
losmap({ "O-@-m" })                         -- the Fence's mobs, east
farm("start")
sent = {}
fire_timers()
check(first_move() == "e", "seek: the next patrol still goes to the mobs the search walked past")
farm("stop")

-- the rotation never moves a search on to another area
fresh_client() ; load_plugin()
explore()
farm("rota add Farmland") ; farm("rota add Woods") ; farm("rota idle 30") ; farm("rota on")
farm("seek walker")
sent = {} ; fire_timers() ; cmd(sent[#sent]) ; room(F2) ; fire_timers() ; cmd(sent[#sent]) ; room(F1)
fire_timers() ; cmd(sent[#sent]) ; room(F2)
check(said("no walker yet; going round again"), "seek: a full circuit without them says so and keeps going")
clear()
for _ = 1, 40 do tick() end
check(not said("moving on"), "seek: the rotation does not take a search to another area")
farm("stop")

-- already in the room: nothing to search
fresh_client() ; load_plugin()
explore()
contents(WALKER)
clear()
farm("seek Walker")
check(said("walker is right here"), "seek: the player already here is not searched for")
clear() ; farm("status")
check(said("off."), "seek: ...and nothing started")

-- attacked, it walks on (Joakim, 20 Oct 2026: "if I get attacked I want it to keep going")
fresh_client() ; load_plugin()
explore()
farm("seek walker")
clear()
combat('{ "attacker": "Small cur", "rounds": 2, "target": "you" }')
check(said("attacked - the search walks on"), "seek: being attacked is noted, not obeyed")
sent = {}
fire_timers() ; tick()
check(first_move() ~= nil, "seek: a step goes out while something is hitting us")
local swung = false
for _, c in ipairs(sent) do if c:find("^kill ") then swung = true end end
check(not swung, "seek: ...and it never swings back")
farm("stop")

-- low HP is not a reason for a search to stand still being hit (the patrol would rest)
fresh_client() ; load_plugin()
explore()
state["char.vitals.hp"] = "200"            -- 20%, under the default start floor of 50%
farm("seek walker")
sent = {}
fire_timers()
check(first_move() ~= nil and not said("resting"), "seek: the HP start floor does not park a search")
farm("stop")
state["char.vitals.hp"] = "1000"

-- seen in the FIRST room of a burst: the rest lands, then it walks back and stops there
fresh_client() ; load_plugin()
explore()                                   -- ends on 3
room(F2) ; tick() ; room(F3) ; tick()       -- the Barn (1) is the stalest now; we stand in 3
farm("seek walker")
sent = {}
fire_timers()
check(#sent == 2 and sent[1] == "w" and sent[2] == "w", "(setup) a two-step burst west to the Barn")
room(F2) ; tick()
clear()
contents(WALKER)                            -- there they are - and the second step is already gone
check(said("walker spotted in Yard (2) - the burst is still moving; walking back"), "seek: a sighting mid-burst is held")
room(F1) ; tick()                           -- the burst's last step lands
sent = {}
fire_timers()
check(first_move() == "e", "seek: ...and it walks back toward where they were seen")
room(F2) ; tick()
check(not said("found walker here"), "seek: arriving back is not yet finding them - the room's Contents says")
contents(WALKER)
check(said("found walker here - Yard (2): seen as we went through, walked back"), "seek: back there, the search stops")

-- 1.9.1: walked back, and they have moved on - the search goes on instead of stopping in
-- an empty room (1.9.0 called the arrival itself "found")
fresh_client() ; load_plugin()
explore()
room(F2) ; tick() ; room(F3) ; tick()
farm("seek walker")
sent = {}
fire_timers()                               -- w, w
room(F2) ; tick()
contents(WALKER)                            -- seen mid-burst
room(F1) ; tick()
sent = {}
fire_timers()                               -- back east toward the Yard
clear()
room(F2) ; tick()
contents(STRANGER)                          -- somebody else stands there now
check(not said("found walker"), "seek: back where they were seen, but gone: not found")
check(said("walker has moved on from Yard - searching on"), "seek: ...it says so")
check((state["plugin.3s-farmer.status"] or ""):find("SEEKING", 1, true) ~= nil, "seek: ...and the search goes on")
sent = {}
fire_timers()
check(first_move() ~= nil, "seek: ...walking on from there")
farm("stop")

-- 1.9.1: a burst's steps all echo back through onCommand before the first one lands. A
-- burst that turns a corner ('s' then 'w') had its second echo read as YOU moving, and the
-- search stopped ("it just stops though they are still in the area", Joakim 22 Oct 2026).
local T11 = '{ "num": 11, "name": "Mill", "area": "Turnland", "exits": { "e": 12 } }'
local T12 = '{ "num": 12, "name": "Lane", "area": "Turnland", "exits": { "w": 11, "n": 13 } }'
local T13 = '{ "num": 13, "name": "Pond", "area": "Turnland", "exits": { "s": 12 } }'
fresh_client() ; load_plugin()
room(T11) ; tick() ; room(T12) ; tick() ; room(T13) ; tick()   -- the Mill is stalest; we stand in the Pond
farm("seek walker")
sent = {}
fire_timers()
check(#sent == 2 and sent[1] == "s" and sent[2] == "w",
      "(setup) a burst round a corner: s, w (" .. table.concat(sent, ",") .. ")")
clear()
for _, c in ipairs(sent) do cmd(c) end      -- as the client does: every send echoes, all before any arrival
check(not said("you moved yourself") and not said("patrol stopped"),
      "seek: the burst's own steps echoing back are not you - round a corner too")
room(T12) ; tick() ; room(T11) ; tick()
check(not said("patrol stopped"), "seek: ...and both steps land as the search's own")
check((state["plugin.3s-farmer.status"] or ""):find("SEEKING", 1, true) ~= nil, "seek: ...still searching")
cmd("w")                                    -- you, at the keyboard - the same word as an echo already
                                            -- spent: each send excuses ONE echo, not that word for good
check(said("you moved yourself"), "seek: a move you type mid-search still stops it")

-- the plain patrol's steps echo too, and are not you either
fresh_client() ; load_plugin()
room(T11) ; tick() ; room(T12) ; tick() ; room(T13) ; tick()
farm("start")
sent = {}
fire_timers() ; prompt()
clear()
for _, c in ipairs(sent) do cmd(c) end
check(#sent > 0 and not said("you moved yourself"), "patrol: its own step echoing back is not you")
farm("stop")

-- 1.9.1: a search looks in pass-through rooms too - 'pass' is a rule about fighting, and
-- 1.9.0 never chose one as a destination, so a player standing in one went unfound
fresh_client() ; load_plugin()
room(T11) ; tick() ; room(T12) ; tick() ; room(T13) ; tick()
farm("room 11 pass")                        -- the Mill, the stalest room, is pass-through
farm("seek walker")
sent = {}
fire_timers()
check(#sent == 2 and sent[1] == "s" and sent[2] == "w", "seek: the search heads for the pass room like any other")
farm("stop")

-- a step of a burst refused: the rest still lands from where we are, and the search goes on
fresh_client() ; load_plugin()
explore()
room(F2) ; tick() ; room(F3) ; tick()
farm("seek walker")
sent = {}
fire_timers()                               -- w, w toward the Barn
clear()
fire_trigger("You cannot go", "west")       -- the first 'w' refused: we are still in the Fence
check(said("1 step(s) of the burst still in flight"), "seek: a refusal mid-burst says what is still coming")
room(F2) ; tick()                           -- the second 'w' lands - from the Fence, into the Yard
check(not said("not the patrol") and not said("patrol stopped"), "seek: ...and its arrival is expected, not a stop")
sent = {}
fire_timers()
check(first_move() ~= nil, "seek: then it plans again from where it really is")
farm("stop")

-- ...and until the rest of the burst has landed nothing new goes out, even when something
-- asks for a step (here: pause and resume in between); a lost one is given up after the
-- step timeout, and the search plans again
fresh_client() ; load_plugin()
explore()
room(F2) ; tick() ; room(F3) ; tick()
farm("seek walker")
sent = {}
fire_timers()                               -- w, w
fire_trigger("You cannot go", "west")
room(F3)                                    -- the Fence described again: its 'w' is back
farm("pause") ; farm("pause")               -- resume schedules a step
sent = {}
fire_timers() ; prompt()
check(#sent == 0, "seek: with burst steps still in flight, no new step goes out")
for _ = 1, 12 do tick() end                 -- the second 'w' never lands nor is refused
fire_timers()
check(first_move() ~= nil, "seek: a burst step that never lands is given up, and the search plans again")
farm("stop")

-- the burst is a setting: 1 is one step at a time, like the patrol
fresh_client() ; load_plugin()
explore()
room(F2) ; tick() ; room(F3) ; tick()
farm("seek burst 1")
check(store["seek_burst"] == "1", "seek burst: kept")
farm("seek walker")
sent = {}
fire_timers()
check(#sent == 1, "seek burst 1: one step at a time")
farm("stop")

-- a running patrol turns into a search; a stop ends it, and the next start is a patrol again
fresh_client() ; load_plugin()
explore()
farm("start")
farm("seek walker")
check((state["plugin.3s-farmer.status"] or ""):find("SEEKING walker in Farmland", 1, true) ~= nil,
      "seek: a running patrol becomes the search (the panel says so)")
farm("stop")
farm("start")
contents(CUR)
sent = {}
prompt()
check(sent[1] == "kill cur", "seek: after a stop the next start is an ordinary patrol that fights")
farm("stop")

-- the panel has the box
local seekbox = false
for _, tab in ipairs(panel.tabs or {}) do
  for _, w in ipairs(tab.widgets or {}) do
    if w.type == "input" and tostring(w.bind):find("seekbox", 1, true) then seekbox = w end
  end
end
check(seekbox and seekbox.onSubmit, "seek: a 'seek <player>' box on the panel")
check(seekbox and seekbox.width == 30, "seek: the box is 30 characters wide")
fresh_client() ; load_plugin()
explore()
clear()
farm("seek " .. string.rep("w", 40))
check(said("searching for " .. string.rep("w", 30) .. " -") or said("searching for " .. string.rep("w", 30) .. " in"),
      "seek: a name is cut to 30 characters")
check(not said(string.rep("w", 31)), "seek: ...not one character more")
farm("stop")

-- 40b. Without a grid the fallback still walks to the stalest room (3, east).
fresh_client() ; load_plugin()
explore()
room(F2) ; tick() ; room(F1) ; tick() ; room(F2) ; tick()
farm("start")
sent = {}
fire_timers()
check(first_move() == "e", "no grid: the stalest room is still the target")
farm("stop")

-- 40c. Players in sight are avoided, both as a mob room and as a stale room.
fresh_client() ; load_plugin()
explore()
room(F2) ; tick() ; room(F1) ; tick() ; room(F2) ; tick()
losmap({ "O-@-p" })                         -- someone stands in the stalest room (3)
farm("start")
sent = {}
fire_timers()
check(first_move() == "w", "LOS: a room with a player in it is skipped even when it is the stalest")
farm("stop")
fresh_client() ; load_plugin()
explore()
room(F2) ; tick() ; room(F1) ; tick() ; room(F2) ; tick()
losmap({ "m-@-p" })
farm("start")
sent = {}
fire_timers()
check(first_move() == "w", "LOS: monsters west and a player east - west")
farm("stop")

-- 40d. The grid cannot lead the patrol out of the fence or into a room the graph has not
--      stood in: on the Fence (3), monsters east in the Woods (4) and north in unmapped
--      room 9 are both ignored, and the patrol walks west to the stalest farmland room.
fresh_client() ; load_plugin()
explore()                                   -- ends on 3; 1 is the stalest
losmap({ "  m  ", "  |  ", "O-@-m" })
farm("start")
sent = {}
fire_timers()
check(first_move() == "w", "LOS: monsters outside the fence or in unmapped rooms do not pull the patrol")
farm("stop")

-- 40e. The grid is only read along real links: an 'm' two cells east with NO link glyph
--      between is not the room east (a diagonal neighbour drawn on the same row, say).
fresh_client() ; load_plugin()
explore()
room(F2) ; tick()                           -- on 2; the Barn (1) is the stalest, west
losmap({ "O-@ m" })
farm("start")
sent = {}
fire_timers()
check(first_move() == "w", "LOS: a glyph with no link to it is not a neighbour - the stale fallback (west) wins")
farm("stop")

-- 40f. Two hops, and the picture is dropped on arrival. From the Barn (1) the grid shows a
--      PLAYER two rooms east (3, the stalest); the patrol heads for the Yard (2) instead
--      (first step e). Landing in 2 with no grid yet for it, the stale picture must not
--      keep steering: 3 is the stalest and is walked to (e) - a remembered 'p' there would
--      have sent the patrol back west.
fresh_client() ; load_plugin()
explore()                                   -- ends on 3
room(F2) ; tick() ; room(F1) ; tick()      -- on 1; stamps: 3 oldest, then 2
losmap({ "@-O-p" })
farm("start")
sent = {}
fire_timers()
check(first_move() == "e", "LOS: a player two links away is seen through the graph (the patrol still steps toward 2)")
room(F2) ; tick()                           -- arrived; the grid for THIS room has not come yet
sent = {}
fire_timers()
check(first_move() == "e", "...and on arrival the old picture is gone: the stalest room (3) is walked to, not avoided")
farm("stop")

-- 40d. ROOM RULES (17 Sep): 'farm room <n> avoid' - the patrol never enters it, and a
--      route through it is found around it; 'farm room <n> pass' - walked through, never a
--      destination, never a fight. Set from the map's right-click menu; cleared from the
--      panel's table. Persisted with the graph.
fresh_client() ; load_plugin()
explore()                                   -- 1-2-3, ends on 3
room(F2) ; tick() ; room(F1) ; tick() ; room(F2) ; tick()   -- 3 stalest, we stand in 2
farm("start")
clear() ; farm("room 3 avoid")
check(said("Fence (3): the patrol will never enter it"), "'farm room <n> avoid' names the room and the rule")
sent = {}
fire_timers()
check(#sent == 1 and sent[1] == "w", "an avoided room is not a destination: the patrol goes the other way")
clear() ; farm("rooms")
check(said("3  Fence  NO PATH"), "...and 'farm rooms' shows it cut off")
check((state["plugin.3s-farmer.rules"] or ""):find("3 Fence\tnever enter", 1, true) ~= nil, "the rule is on the panel")
check(state["plugin.3s-farmer.roomrules"] == "3:avoid", "...and published for the map to colour")
farm("room 3 -")
check((state["plugin.3s-farmer.rules"] or ""):find("none", 1, true) ~= nil, "'-' clears it")
-- pass: standing in a pass room, a mob there is not attacked, and the patrol moves on
room(F1) ; tick() ; room(F2) ; tick()       -- now in 2 again, 3 stalest (moving by hand stopped the patrol)
farm("start")
farm("room 2 pass")
contents(CUR)
sent = {}
prompt() ; fire_timers()
check(#sent == 1 and sent[1] == "e", "in a pass room the cur is not attacked and the patrol walks on")
check((state["plugin.3s-farmer.roster"] or ""):find("Small cur\t1\tpass room", 1, true) ~= nil, "...and the roster says why")
room(F3) ; tick()
farm("stop")
-- a pass room is never a destination: not for mobs in sight, not for staleness
fresh_client() ; load_plugin()
explore()                                   -- ends on 3
room(F2) ; tick()                           -- in 2: 1 is the stalest, 3 fresher
farm("room 3 pass")
losmap({ "O-@-m" })                         -- monsters east, in the pass room
farm("start")
sent = {}
fire_timers()
check(#sent == 1 and sent[1] == "w" and (state["plugin.3s-farmer.counters"] or ""):find("(stalest)", 1, true) ~= nil,
      "a pass room is never 'mobs in sight': it is transit, not a place to farm")
farm("stop")
fresh_client() ; load_plugin()
explore() ; room(F2) ; tick()
farm("room 1 pass")                         -- the stalest room is a pass room
farm("start")
sent = {}
fire_timers()
check(#sent == 1 and sent[1] == "e", "...nor the stalest: the patrol goes to the stalest room it may farm")
farm("stop")
fresh_client() ; load_plugin()
explore() ; room(F2) ; tick() ; farm("start") ; farm("room 2 pass")
-- the panel's table clears a rule by row click
local rules_w
for _, w in ipairs(pw()) do if w.bind == "plugin.3s-farmer.rules" then rules_w = w end end
check(rules_w ~= nil, "the rules table is on the panel")
clear()
rules_w.onRowClick(nil, 1)
check(said("Yard (2): rule cleared"), "clicking a rule row clears it")
-- persistence
farm("room 1 avoid")
disconnect() ; fresh_client(true) ; load_plugin()
check((state["plugin.3s-farmer.rules"] or ""):find("1 Barn\tnever enter", 1, true) ~= nil, "room rules survive a reload")
clear() ; farm("room")
check(said("1 room rule(s)") and said("never enter"), "'farm room' lists them")
clear() ; farm("room 5 wibble")
check(said("farm room <n> avoid | pass | rest | -"), "a bad rule word is usage")

-- 41. 'farm after <cmd>' goes out once after each kill's breath, before the next swing;
--     it survives a reload; '-' clears it; and the property test below knows about it.
fresh_client() ; load_plugin()
explore()
farm("after get all from corpse")
check(said("after each kill: 'get all from corpse'"), "'farm after' is confirmed")
farm("start")
contents(BLOB)
sent = {}
prompt()
check(sent[1] == "kill abhorrence", "(a fight starts)")
state["enemy.name"] = "abhorrence"
fire_trigger("dealt the killing blow", "You", "You")
state["enemy.name"] = nil
contents(EMPTY)
sent = {}
fire_timers()                              -- the breath
check(sent[1] == "get all from corpse", "the after-kill command goes out when the breath ends")
local n_after = 0
for _, c in ipairs(sent) do if c == "get all from corpse" then n_after = n_after + 1 end end
check(n_after == 1, "...exactly once")
farm("stop")
fresh_client(true) ; load_plugin()
clear() ; farm("after")
check(said("1. get all from corpse"), "the after-kill command survives a reload")
farm("after -")
check(said("after-kill commands cleared"), "'farm after -' clears it")
explore() ; farm("start")
contents(BLOB) ; prompt()
state["enemy.name"] = "abhorrence"
fire_trigger("dealt the killing blow", "You", "You")
state["enemy.name"] = nil ; contents(EMPTY)
sent = {}
fire_timers()
check(#sent == 0, "...and nothing is sent after a kill once cleared")
farm("stop")

-- 42. THE HUD (F6): target, roster with verdicts, kills per hour, what led the last step,
--     and a panel rebuilt in the fight's colour while hunting.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("exclude blob")
contents('{ "full": 1, "items": [ { "name": "Blob-like abhorrence", "type": "monster", "count": 3 }, { "name": "A mangy cur", "type": "monster" }, { "name": "A statue of nothing", "type": "monster" } ] }')
prompt()
local roster = state["plugin.3s-farmer.roster"] or ""
check(roster:find("Blob-like abhorrence\t3\texcluded", 1, true) ~= nil, "HUD roster: an excluded mob says so, with its count")
check(roster:find("A mangy cur\t1\tfighting", 1, true) ~= nil, "HUD roster: the mob under attack says 'fighting'")
check(roster:find("A statue of nothing\t1\tnext", 1, true) ~= nil, "HUD roster: the one after it says 'next'")
check(state["plugin.3s-farmer.target"] == "A mangy cur", "HUD target names the mob being fought")
check(panel.tabs[1].widgets[1].color == "error", "hunting: the status line is fight-coloured")
for _ = 1, 10 do tick() end                  -- the hunt watchdog gives the cur up
roster = state["plugin.3s-farmer.roster"] or ""
check(roster:find("A mangy cur\t1\tgave up", 1, true) ~= nil, "HUD roster: a name the watchdog gave up on says so")
farm("stop")
check(state["plugin.3s-farmer.target"] == "-", "off: no target shown")
check(panel.tabs[1].widgets[1].color == "dim", "off: the status line is dim")

-- 42b. Kills per hour needs a minute of session first, then is kills * 3600 / secs.
fresh_client() ; load_plugin()
explore()
farm("start")
check((state["plugin.3s-farmer.counters"] or ""):find("Kills/h\t-", 1, true) ~= nil, "kills/h is '-' in the first minute")
contents(BLOB) ; prompt()
state["enemy.name"] = "abhorrence"
fire_trigger("dealt the killing blow", "You", "You")
state["enemy.name"] = nil ; contents(EMPTY) ; fire_timers()
for _ = 1, 120 do tick() end                 -- two minutes in
check((state["plugin.3s-farmer.counters"] or ""):find("Kills/h\t30", 1, true) ~= nil, "one kill in two minutes reads 30/h")

-- 42c. 'Next room' says whether the map led the last step or staleness did.
fresh_client() ; load_plugin()
explore()
room(F2) ; tick() ; room(F1) ; tick() ; room(F2) ; tick()
losmap({ "m-@-O" })
farm("start") ; fire_timers()
check((state["plugin.3s-farmer.counters"] or ""):find("(mobs in sight)", 1, true) ~= nil, "a map-led step is labelled on the HUD")
room(F1) ; tick() ; fire_timers()            -- arrived; no grid for this room: staleness leads
check((state["plugin.3s-farmer.counters"] or ""):find("(stalest)", 1, true) ~= nil, "...and a staleness-led step too")
farm("stop")

-- 16. THE PROPERTY: everything the farmer ever sends is a single bare direction.
local MOVES = {}
for k in pairs({ n=1,s=1,e=1,w=1,ne=1,nw=1,se=1,sw=1,u=1,d=1 }) do MOVES[k] = true end
do
  local bad = {}
  for _, c in ipairs(every_sent) do
    if not MOVES[c] and not c:match("^kill %l+$") and c ~= "flee" and c ~= "get all from corpse" then
      bad[#bad + 1] = c
    end
  end
  check(#bad == 0, "nothing but bare directions, 'kill <word>', the panic command and the after-kill command was ever sent ("
        .. table.concat(bad, ", ") .. ")")
  check(#every_sent > 0, "...and the suite did exercise sending")
end

-- =====================================================================
-- ROUND ONE (20 Sep 2026): the leg the map lights, the kill log, the rest room and the
-- retreat to it, the SP floor and the resume bar.

-- 50. THE ROUTE. Every step publishes the leg it is on - the rooms to the room it is
--     heading for - and the panel names that room; the patrol stopping clears it.
fresh_client() ; load_plugin()
explore()                          -- standing on 3; room 1 is the stalest, two rooms west
farm("start")
sent = {} ; fire_timers()          -- the first step: toward 1, via 2
check(sent[1] == "w" and state["plugin.3s-farmer.route"] == "2,1",
      "a step publishes the leg to the room it is heading for (" .. tostring(state["plugin.3s-farmer.route"]) .. ")")
check((state["plugin.3s-farmer.counters"] or ""):find("Next room\tBarn (stalest)", 1, true) ~= nil,
      "...and the panel names the room the leg ends in")
cmd("w") ; room(F2) ; fire_timers()   -- arrived in 2, the next step
check(state["plugin.3s-farmer.route"] == "1", "the leg shortens as it is walked")
farm("stop")
check(state["plugin.3s-farmer.route"] == "", "stopping clears the leg")

-- 51. THE KILL LOG. A killing blow is logged under the roster name swung at, the fight
--     timed from the 'kill' that opened it; the table sorts most-killed first; it
--     persists; 'farm log' prints it and 'farm log clear' empties it.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(CUR)
prompt()                           -- 'kill cur'
tick() ; tick() ; tick()           -- three seconds of fighting
fire_trigger("dealt the killing blow", "You", "a small cur")
check((state["plugin.3s-farmer.killlog"] or ""):find("Small cur\t1\t3s\t", 1, true) ~= nil,
      "the log row: name, kills, average fight length (" .. tostring(state["plugin.3s-farmer.killlog"]) .. ")")
contents(CUR)                      -- the server refreshed: another cur is here
fire_timers()                      -- the breath, then 'kill cur' again
prompt()
tick()
fire_trigger("dealt the killing blow", "You", "a small cur")
check((state["plugin.3s-farmer.killlog"] or ""):find("Small cur\t2\t2s\t", 1, true) ~= nil,
      "a second kill averages the fight length")
clear() ; farm("log")
check(said("Small cur") and said("2 kill(s)") and said("avg fight 2s"), "'farm log' prints the log")
farm("stop")
-- it persists: a reload shows the same kills
fire_timers()
for _, fn in pairs(repeats) do end
farm("log")                        -- (save runs on the 30 s tick; force one by stopping)
disconnect() ; local saved = store["killlog"]
check(type(saved) == "string" and saved:find("Small cur", 1, true) ~= nil, "the log is written to the store")
fresh_client(true) ; load_plugin() ; explore()
check((state["plugin.3s-farmer.killlog"] or ""):find("Small cur\t2\t", 1, true) ~= nil, "...and comes back on reload")
farm("log clear")
check((state["plugin.3s-farmer.killlog"] or ""):find("no kills logged", 1, true) ~= nil, "'farm log clear' empties it")
check(panel ~= nil and (function()
  for _, w in ipairs(panel.tabs and panel.tabs[1].widgets or panel.widgets or {}) do
    if w.bind == "plugin.3s-farmer.killlog" and w.type == "table" then return true end
  end
  return false
end)(), "the panel carries the kill log table")

-- 52. THE REST ROOM. 'farm room <n> rest' marks it (published to the map like the other
--     rules); the patrol never fights there and never picks it as a destination; at a
--     floor it WALKS there first, fighting nothing on the way, and rests where you chose;
--     the rest ends at the resume bar, not the floor.
fresh_client() ; load_plugin()
explore()
clear() ; farm("room 1 rest")
check(said("rests here"), "'farm room <n> rest' says what it does")
check((state["plugin.3s-farmer.roomrules"] or ""):find("1:rest", 1, true) ~= nil, "the rest room is published to the map")
check((state["plugin.3s-farmer.rules"] or ""):find("rest room", 1, true) ~= nil, "...and the rules table names it")
farm("start")
farm("hp 50 0 80")
state["char.vitals.hp"] = "400"            -- 40%: under the start floor
sent = {} ; clear()
fire_timers()                              -- the pace timer finds us unfit
check(said("going to rest at Barn (1)"), "under the floor with a rest room in the fence, the patrol goes there")
check(#sent == 1 and sent[1] == "w", "...one step at a time, the first toward it")
check(state["plugin.3s-farmer.route"] == "2,1", "...the leg lit for the map")
check((state["plugin.3s-farmer.counters"] or ""):find("Waiting\tretreating to rest room 1", 1, true) ~= nil,
      "...and the panel says so")
cmd("w") ; room(F2)
contents(CUR)                              -- a mob in the room on the way
sent = {} ; prompt()
check(#sent == 0, "on the way to the rest room nothing is attacked")
fire_timers()                              -- the pace timer: the next retreat step
check(#sent == 1 and sent[1] == "w", "...and the next step toward the rest room goes out")
clear() ; cmd("w") ; room(F1)
check(said("at the rest room - resting"), "arriving at the rest room, the rest begins")
check((state["plugin.3s-farmer.counters"] or ""):find("Waiting\tresting", 1, true) ~= nil, "...and the panel says resting")
state["char.vitals.hp"] = "600"            -- 60%: over the floor, under the resume bar
sent = {} ; clear()
fire_timers()                              -- the rest timer
check(said("HP low (60% < 80%) still"), "the rest waits for the RESUME bar, not the floor")
check(#sent == 0, "...nothing sent meanwhile")
state["char.vitals.hp"] = "850"
fire_timers()
check(said("recovered - patrol resuming"), "at the resume bar the patrol goes on")
sent = {} ; fire_timers()
check(#sent == 1 and sent[1] == "e", "...stepping out of the rest room, which is never a destination")
-- the rest room is transit: standing in it, its mobs are left alone
cmd("e") ; room(F2) ; cmd("w") ; room(F1) ; contents(CUR) ; sent = {} ; prompt()
check(#sent == 0, "a mob in the rest room is never fought")
farm("stop")

-- 52a. The rest room is never a destination, even as the stalest room: standing on 2
--      with 1 (rest, stalest) west and 3 east, the patrol goes east.
fresh_client() ; load_plugin()
explore()
cmd("w") ; room(F2) ; tick()               -- on 2: 1 is the stalest, 3 fresher
farm("room 1 rest")
farm("start")
sent = {} ; fire_timers()
check(#sent == 1 and sent[1] == "e", "the stalest room being the rest room, the patrol goes the other way")
farm("stop")

-- 52a'. Fit again on the way to the rest room: the patrol resumes there and then.
fresh_client() ; load_plugin()
explore()
farm("room 1 rest")
farm("start")
farm("hp 50")
state["char.vitals.hp"] = "400"
sent = {} ; fire_timers()                  -- unfit: the retreat's first step
cmd("w") ; room(F2)
state["char.vitals.hp"] = "900"
clear() ; sent = {}
fire_timers()                              -- the rest timer finds us fit on the way
check(said("recovered - patrol resuming") and not said("on the way"), "fit again mid-retreat, the patrol resumes where it is")
farm("stop")

-- 52b. No rest room: rest in place, as before.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("hp 50")
state["char.vitals.hp"] = "400"
sent = {} ; clear()
fire_timers()
check(said("resting 30s before going on") and #sent == 0, "with no rest room the patrol rests where it stands")
farm("stop")

-- 52c. THE PANIC FLOOR with a rest room: the fight is abandoned, the panic command sent,
--      and the patrol RETREATS instead of stopping.
fresh_client() ; load_plugin()
explore()
farm("room 1 rest")
farm("start")
farm("hp 50 30")
farm("panic flee")
contents(CUR) ; prompt()                   -- 'kill cur'
state["char.vitals.hp"] = "200"            -- 20%: under the panic floor
sent = {} ; clear()
tick()                                     -- the 1 s tick is the panic watch
check(sent[1] == "flee", "at the panic floor the panic command goes first")
check(said("going to rest at Barn (1)") and not said("patrol stopped"), "...then the patrol retreats to the rest room instead of stopping")
check(sent[2] == "w", "...the first step of the retreat")
check(state["plugin.3s-farmer.status"]:find("PATROLLING", 1, true) ~= nil, "the patrol is still on")
tick()
check(#sent == 2, "the panic floor fires once - not every second while resting")
farm("stop")

-- 52d. ...and without one it stops, as before.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("hp 50 30")
contents(CUR) ; prompt()
state["char.vitals.hp"] = "200"
clear() ; tick()
check(said("patrol stopped"), "no rest room: the panic floor stops the patrol")

-- 53. THE SP FLOOR: like the HP floor, off char.vitals.sp/maxsp; a feed whose max is
--     under its current is not a percent and never fires it.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("sp 40")
state["char.vitals.sp"], state["char.vitals.maxsp"] = "30", "100"
contents(CUR) ; sent = {} ; clear() ; prompt()
check(#sent == 0 and said("SP low (30% < 40%)"), "sp gate: a mob is not attacked under the SP floor")
state["char.vitals.sp"], state["char.vitals.maxsp"] = "4885", "53"
fresh_client() ; load_plugin() ; explore() ; farm("start") ; farm("sp 40")
state["char.vitals.sp"], state["char.vitals.maxsp"] = "4885", "53"
contents(CUR) ; sent = {} ; prompt()
check(#sent == 1 and sent[1] == "kill cur", "sp gate: the 17 Sep feed (sp over maxsp) is no percent - the floor stays quiet")
clear() ; farm("sp")
check(said("unknown - no usable"), "...and 'farm sp' says why")
farm("stop")

-- =====================================================================
-- ROUND TWO (20 Sep 2026): the after-kill chain and the no-loot list; run limits.

-- 54. THE CHAIN. 'farm after add' appends; the commands go out in order after the
--     breath; 'del <n>' removes one; the panel lists them and its box adds one; a mob on
--     the area's no-loot list gets none of them.
fresh_client() ; load_plugin()
explore()
farm("start")
clear()
farm("after add get all from corpse")
farm("after add skin corpse")
farm("after add bury corpse")
check(said("after each kill, 3rd: 'bury corpse'"), "'farm after add' appends, numbered")
check((state["plugin.3s-farmer.afterlist"] or "") == "1. get all from corpse\n2. skin corpse\n3. bury corpse", "the panel lists the chain in order")
farm("after del 2")
check((state["plugin.3s-farmer.afterlist"] or "") == "1. get all from corpse\n2. bury corpse", "'farm after del <n>' removes one, the rest close up")
contents(CUR) ; prompt()                   -- 'kill cur'
fire_trigger("dealt the killing blow", "You", "a small cur")
contents(EMPTY) ; sent = {}
fire_timers()                              -- the breath
check(sent[1] == "get all from corpse" and sent[2] == "bury corpse", "after the breath the chain goes out in order (" .. table.concat(sent, "; ") .. ")")
-- the panel's box and row click
local after_tbl, after_box
for _, w in ipairs(pw()) do
  if w.bind == "plugin.3s-farmer.afterlist" then after_tbl = w end
  if w.bind == "plugin.3s-farmer.afterbox" then after_box = w end
end
check(after_tbl and after_box, "the panel carries the after-kill table and box")
after_box.onSubmit("sacrifice corpse")
check((state["plugin.3s-farmer.afterlist"] or ""):find("3. sacrifice corpse", 1, true) ~= nil, "the box appends a command")
after_tbl.onRowClick(nil, 1)
check((state["plugin.3s-farmer.afterlist"] or "") == "1. bury corpse\n2. sacrifice corpse", "a row click removes that command")
-- no-loot: the chain is skipped for that mob, in this area only
clear() ; farm("noloot cur")
check(said("no loot in Farmland: cur"), "'farm noloot <name>' lists the mob for this area")
check((state["plugin.3s-farmer.nolootlist"] or "") == "cur", "...and the panel shows it")
contents(CUR) ; prompt()
fire_trigger("dealt the killing blow", "You", "a small cur")
contents(EMPTY) ; sent = {}
fire_timers()
local looted = false
for _, c in ipairs(sent) do if c:find("corpse", 1, true) then looted = true end end
check(not looted, "a no-loot mob gets none of the chain")
contents(BLOB) ; prompt()
fire_trigger("dealt the killing blow", "You", "a blob-like abhorrence")
contents(EMPTY) ; sent = {}
fire_timers()
check(sent[1] == "bury corpse", "...while any other mob still does")
clear() ; farm("noloot -cur")
check(said("gets the after-kill commands again"), "'farm noloot -<name>' allows it again")
-- it persists with the graph
farm("noloot cur")
disconnect()
fresh_client(true) ; load_plugin()
room(F3) ; farm("start")
check((state["plugin.3s-farmer.nolootlist"] or "") == "cur", "the no-loot list survives a reload")
check((state["plugin.3s-farmer.afterlist"] or "") == "1. bury corpse\n2. sacrifice corpse", "...and so does the chain")
farm("stop")

-- 55. RUN LIMITS. 'farm limit 50k' / '45m': between fights, the limit reached parks the
--     patrol in the rest room (stopping on arrival, a notify) or stops it on the spot.
fresh_client() ; load_plugin()
explore()
farm("room 1 rest")
farm("start")
clear() ; farm("limit 2k")
check(said("run limit: 2 kill(s)"), "'farm limit <N>k' sets a kill limit")
check((state["plugin.3s-farmer.counters"] or ""):find("Limit\t2 kill(s) left", 1, true) ~= nil, "...shown on the panel")
contents(CUR) ; prompt()
fire_trigger("dealt the killing blow", "You", "a small cur")
contents(CUR) ; fire_timers()              -- a fresh cur; breath, 'kill cur' again
tick()
check(state["plugin.3s-farmer.status"]:find("PATROLLING", 1, true) ~= nil, "one kill: the patrol goes on")
prompt()
fire_trigger("dealt the killing blow", "You", "a small cur")
contents(EMPTY) ; fire_timers()            -- the breath: roster empty, hunt ends
sent = {} ; clear()
tick()                                     -- the tick sees the limit reached, no fight on
check(said("run limit: 2 kill(s) reached - parking at the rest room"), "the second kill reaches the limit: parking")
check(sent[1] == "w", "...the first step toward the rest room")
check((state["plugin.3s-farmer.counters"] or ""):find("parking at rest room 1", 1, true) ~= nil, "...and the panel says parking")
cmd("w") ; room(F2)
contents(CUR) ; sent = {} ; prompt()
check(#sent == 0, "on the way nothing is fought")
fire_timers() ; check(sent[1] == "w", "...the next step")
clear() ; cmd("w") ; room(F1)
check(said("parked at the rest room - patrol stopped"), "at the rest room the patrol stops")
check(#notified > 0 and notified[#notified]:find("parked at the rest room", 1, true) ~= nil, "...and the phone hears")
check(state["plugin.3s-farmer.status"]:find("off", 1, true) ~= nil, "...off")
check((state["plugin.3s-farmer.counters"] or ""):find("Limit\t-", 1, true) ~= nil, "a limit is for one run")

-- 55b. A time limit, no rest room: stops on the spot; and never mid-fight.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("limit 1m")
contents(CUR) ; prompt()                   -- fighting
state["enemy.name"] = "cur"
for _ = 1, 65 do tick() end                -- a minute passes, mid-fight
state["enemy.name"] = nil
check(state["plugin.3s-farmer.status"]:find("PATROLLING", 1, true) ~= nil, "a time limit does not stop a fight in progress")
clear()
fire_trigger("dealt the killing blow", "You", "a small cur")
contents(EMPTY) ; fire_timers()            -- the hunt ends
tick()
check(said("run limit: 1 minute(s) up") and said("patrol stopped"), "...the fight over, it stops")
check(notified[#notified]:find("1 minute(s) up", 1, true) ~= nil, "...and notifies")
clear() ; farm("limit")
check(said("(now: none)"), "the limit is spent")

-- 55c. A rest timer still pending when the limit parks the patrol must not resume it.
fresh_client() ; load_plugin()
explore()
farm("start")
farm("hp 50")
state["char.vitals.hp"] = "400"
fire_timers()                              -- unfit, no rest room: resting in place (timer armed)
farm("room 1 rest")                        -- now there is one
farm("limit 1m")
for _ = 1, 61 do tick() end                -- the limit: parking at the rest room
check((state["plugin.3s-farmer.counters"] or ""):find("parking at rest room 1", 1, true) ~= nil, "resting in place, the limit parks the patrol")
state["char.vitals.hp"] = "900"
clear() ; fire_timers()                    -- the old rest timer fires, fit again
check(not said("recovered - patrol resuming"), "...and the stale rest timer does not resume it")
check((state["plugin.3s-farmer.counters"] or ""):find("parking at rest room 1", 1, true) ~= nil, "...still parking")
farm("limit 3h") ; check(said("3 hour(s)"), "'farm limit <N>h'")
farm("limit -") ; check(said("run limit cleared"), "'farm limit -' clears")

-- =====================================================================
-- ROUND THREE (20 Sep 2026): fight order and the always-list; area rotation; settings
-- boxes on the panel.

-- 56. PREFER. With a cur and an abhorrence in the room the roster's order attacks the
--     cur; 'farm prefer abhor' puts the abhorrence first; per area; persisted.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(TWO) ; sent = {} ; prompt()
check(sent[1] == "kill cur", "the roster's own order: the cur first")
farm("stop") ; farm("start")
clear() ; farm("prefer abhor")
check(said("preferred in Farmland, in order: abhor"), "'farm prefer <name>' lists the fragment for this area")
check((state["plugin.3s-farmer.preferlist"] or "") == "1. abhor", "...and the panel shows the order")
contents(TWO) ; sent = {} ; prompt()
check(sent[1] == "kill abhorrence", "the preferred mob is attacked first")
farm("prefer cur")
farm("prefer -abhor")
check((state["plugin.3s-farmer.preferlist"] or "") == "1. cur", "'-<name>' drops one, the rest close up")
farm("stop")
room(W4) ; farm("start")                    -- another area: no preference here
check((state["plugin.3s-farmer.preferlist"] or ""):find("roster's own order in Woods", 1, true) ~= nil, "preferences are per area")
farm("stop")
disconnect() ; fresh_client(true) ; load_plugin()
room(F3) ; farm("start")
check((state["plugin.3s-farmer.preferlist"] or "") == "1. cur", "the preference survives a reload")
farm("stop")

-- 57. ALWAYS. A stranger in the room parks the fists - unless the mob is on the
--     always-list; then it is fought, and the Waiting row says what is held back.
fresh_client() ; load_plugin()
explore()
farm("start")
contents(MIXED) ; sent = {} ; clear() ; prompt()
check(no_kill() and said("a player is here - leaving the room's mobs alone"), "a stranger: hands off (as before)")
check((state["plugin.3s-farmer.counters"] or ""):find("Waiting\ta player is here - leaving Small cur alone", 1, true) ~= nil,
      "...and the Waiting row names what is held back")
clear() ; farm("always cur")
check(said("attacked even with a stranger in the room: cur"), "'farm always <name>' adds a mob")
check((state["plugin.3s-farmer.alwayslist"] or "") == "cur", "...and the panel lists it")
contents(MIXED) ; sent = {} ; prompt()
check(sent[1] == "kill cur", "an always-list mob is attacked with the stranger there")
farm("stop") ; fresh_client() ; load_plugin() ; explore() ; farm("start")
farm("always cur") ; farm("always -cur")
contents(MIXED) ; sent = {} ; prompt()
check(no_kill(), "'farm always -<name>' drops it: hands off again")
farm("stop")

-- 58. ROTATION. Areas farmed in turn: the circuit done and no kill for the idle time, the
--     patrol asks the mapper for the next area; never mid-fight; off by default.
fresh_client() ; load_plugin()
explore()
farm("start")
clear()
farm("rota add Farmland") ; farm("rota add Woods") ; farm("rota idle 30")
check(said("rotation: Farmland -> Woods"), "'farm rota add' builds the list")
check((state["plugin.3s-farmer.rotalist"] or "") == "Farmland\nWoods", "...shown on the panel")
-- walk the circuit: 1 and 2 are stale; after both, the stalest is one already visited
sent = {} ; fire_timers() ; cmd(sent[#sent]) ; room(F2) ; fire_timers() ; cmd(sent[#sent]) ; room(F1)
fire_timers() ; cmd(sent[#sent]) ; room(F2)          -- (the pace timer stays pending: no step in flight)
check(said("full circuit"), "(the circuit is done)")
for _ = 1, 40 do tick() end
check(#emitted == 0 or emitted[#emitted].ev ~= "map.goto", "rotation off: nothing moves on")
farm("rota on")
clear()
for _ = 1, 40 do tick() end
check(said("rotation: no kill in Farmland for 30s since the circuit - moving on to Woods"), "rotation on: the idle time up, it moves on to the next area")
check(emitted[#emitted] and emitted[#emitted].ev == "map.goto" and emitted[#emitted].data:find("Woods", 1, true) ~= nil,
      "...by asking the mapper for a walk there")
check(state["plugin.3s-farmer.status"]:find("traveling", 1, true) ~= nil or not state["plugin.3s-farmer.status"]:find("PATROLLING", 1, true),
      "...the patrol handed over to the trip")
-- the list wraps: from the last area back to the first
emit("map.walk.started", '{ "target": 4, "steps": 1 }', "3s-map-gmcp")
cmd("e") ; room(W4)
emit("map.walk.arrived", '{ "num": 4 }', "3s-map-gmcp")
check(said("patrolling Woods"), "arrived: the patrol starts in the next area")
-- a one-room area is its own circuit: the stalest room is this one. The list wraps.
fire_timers()                              -- the pace timer: nowhere to go, the circuit is done
clear()
for _ = 1, 40 do tick() end
check(said("moving on to Farmland"), "from the last area the rotation wraps to the first")
farm("stop")

-- 58b. A kill resets the idle clock, and a fight in progress never rotates.
fresh_client() ; load_plugin()
explore()
farm("start") ; farm("rota add Farmland") ; farm("rota add Woods") ; farm("rota idle 30") ; farm("rota on")
sent = {} ; fire_timers() ; cmd(sent[#sent]) ; room(F2) ; fire_timers() ; cmd(sent[#sent]) ; room(F1)
fire_timers() ; cmd(sent[#sent]) ; room(F2)          -- (the pace timer stays pending: no step in flight)
for _ = 1, 25 do tick() end
contents(CUR) ; prompt()                   -- a fight at second 25
state["enemy.name"] = "cur"
for _ = 1, 10 do tick() end                -- second 35, mid-fight
check(not said("moving on"), "mid-fight the rotation waits")
state["enemy.name"] = nil
fire_trigger("dealt the killing blow", "You", "a small cur")
contents(EMPTY) ; fire_timers()
for _ = 1, 20 do tick() end                -- 20 s after the kill
check(not said("moving on"), "a kill reset the idle clock")
for _ = 1, 15 do tick() end
check(said("moving on to Woods"), "...which runs out again 30 s after it")
farm("stop")

-- 58c. ADD THIS AREA (1.12.0). The Settings tab's button - 'farm rota here' - puts the
--      area you stand in on the rotation by its exact name; nowhere, or in a place with no
--      name of its own, it says so and adds nothing; twice is once.
fresh_client() ; load_plugin()
do
  local function button(label)
    for _, w in ipairs(pw()) do
      if w.type == "buttonrow" then
        for _, b in ipairs(w.buttons) do if b.text == label then return b.action end end
      end
    end
  end
  local RL = "plugin.3s-farmer.rotalist"
  check(button("Add this area") ~= nil, "the panel has an Add this area button")
  clear() ; button("Add this area")()
  check(said("not standing in a named area") and not (state[RL] or ""):find("\n", 1, true) and not (state[RL] or ""):find("Farmland", 1, true),
        "Add this area before any room says why it cannot, and adds nothing")
  room(U0) ; tick()
  clear() ; button("Add this area")()
  check(said("not standing in a named area") and not (state[RL] or ""):find("Unknown", 1, true),
        "...and the same in an area with no name of its own")
  room(F1) ; tick()
  sent = {} ; emitted = {}
  clear() ; button("Add this area")()
  check(said("rotation: Farmland") and state[RL] == "Farmland", "Add this area in Farmland puts Farmland on the rotation")
  check(#sent == 0 and #emitted == 0, "...sending nothing to the MUD and asking the mapper nothing")
  clear() ; button("Add this area")()
  check(said("'Farmland' is already in the rotation") and state[RL] == "Farmland", "...and pressed again it is not added twice")
  room(F2) ; tick() ; room(F3) ; tick() ; room(W4) ; tick()
  clear() ; farm("rota here")
  check(said("rotation: Farmland -> Woods") and state[RL] == "Farmland\nWoods", "'farm rota here' is the typed form: the Woods join the list")
  -- patrolling, it is still the room you stand in that names the area
  farm("rota del Woods") ; farm("start")
  clear() ; button("Add this area")()
  check(said("rotation: Farmland -> Woods"), "on patrol the button adds the area being patrolled")
  farm("stop")
end

-- 58d. THE KILL QUOTA (1.13.0). 'farm rota kills <n>': that many kills in an area and the
--      rotation moves on - no circuit, no idle time; never before the count, never with a
--      mob of the room still to fight; 0 is off; the count starts again in the next area.
fresh_client() ; load_plugin()
farm("after -")
explore()
farm("start") ; farm("rota add Farmland") ; farm("rota add Woods") ; farm("rota idle 600") ; farm("rota on")
clear() ; farm("rota kills 2")
check(said("rotation moves on after 2 kill(s) in an area"), "'farm rota kills 2' sets the quota and says so")
check((state["plugin.3s-farmer.rotakillshint"] or ""):find("after 2 kill(s)", 1, true) ~= nil, "...shown on the Settings tab")
clear() ; farm("rota")
check(said("after 2 kill(s) in an area, or a full circuit with no kill for 600s"), "'farm rota' names both rules")
emitted = {}
contents('{ "full": 1, "items": [ { "name": "Small cur", "type": "monster" }, { "name": "Small cur", "type": "monster" } ] }')
prompt()                                   -- two curs in the room: kill cur
state["enemy.name"] = "cur"
for _ = 1, 3 do tick() end
state["enemy.name"] = nil
fire_trigger("dealt the killing blow", "You", "a small cur")
contents(CUR)
clear()
for _ = 1, 5 do tick() end                 -- one kill of two, the second cur still here
check(not said("moving on") and emitted_ev("map.goto") == nil, "quota: one kill of two moves nothing")
fire_timers()                              -- the after-kill delay ends: the second cur
state["enemy.name"] = "cur"
for _ = 1, 3 do tick() end
check(not said("moving on"), "quota: mid-fight it waits, whatever the count")
state["enemy.name"] = nil
fire_trigger("dealt the killing blow", "You", "a small cur")
contents(EMPTY)
clear() ; tick()
check(not said("moving on"), "quota: reached, it still waits out the after-kill delay")
fire_timers() ; tick()                     -- the delay ends, the room is empty
check(said("rotation: 2 kill(s) in Farmland - moving on to Woods"), "quota: the second kill moves on, circuit or no circuit")
check(emitted_ev("map.goto") ~= nil, "...asking the mapper for the walk")
-- arriving starts the count again
room(W4) ; emit("map.walk.arrived", '{ "num": 4 }', "3s-map-gmcp")
clear()
for _ = 1, 5 do tick() end
check(not said("moving on"), "quota: the count starts again in the next area")
farm("stop")
-- 0 turns it off: two kills and the idle rule alone decides
fresh_client() ; load_plugin()
farm("after -")
explore()
farm("start") ; farm("rota add Farmland") ; farm("rota add Woods") ; farm("rota idle 600") ; farm("rota on")
farm("rota kills 2") ; clear() ; farm("rota kills 0")
check(said("kill quota off"), "'farm rota kills 0' turns the quota off")
contents(CUR) ; prompt()
state["enemy.name"] = "cur" ; tick() ; state["enemy.name"] = nil
fire_trigger("dealt the killing blow", "You", "a small cur") ; contents(CUR) ; fire_timers()
state["enemy.name"] = "cur" ; tick() ; state["enemy.name"] = nil
fire_trigger("dealt the killing blow", "You", "a small cur") ; contents(EMPTY) ; fire_timers()
clear()
for _ = 1, 5 do tick() end
check(not said("moving on"), "quota off: kills alone move nothing")
farm("stop")
-- one short of the quota, the room empty and the delay over: nothing moves
fresh_client() ; load_plugin()
farm("after -")
explore()
farm("start") ; farm("rota add Farmland") ; farm("rota add Woods") ; farm("rota idle 600") ; farm("rota on") ; farm("rota kills 2")
contents(CUR) ; prompt()
state["enemy.name"] = "cur" ; tick() ; state["enemy.name"] = nil
fire_trigger("dealt the killing blow", "You", "a small cur") ; contents(EMPTY) ; fire_timers()
clear()
for _ = 1, 5 do tick() end
check(not said("moving on"), "quota: one short of it, with the room empty, moves nothing")
farm("stop")
-- the quota is kept: a reload reads it back
fresh_client(true) ; load_plugin()
clear() ; farm("rota")
check(said("after 2 kill(s) in an area, or "), "the quota survives a reload")
-- and the idle rule still wants its circuit: the idle time alone, mid-circuit, moves nothing
fresh_client() ; load_plugin()
explore()
farm("start") ; farm("rota add Farmland") ; farm("rota add Woods") ; farm("rota idle 30") ; farm("rota on")
clear()
for _ = 1, 40 do tick() end
check(not said("moving on"), "idle rule: no circuit yet, the idle time alone moves nothing")
farm("stop")

-- 59. SETTINGS BOXES. Each is the typed command with its arguments.
fresh_client() ; load_plugin()
local boxes = {}
for _, w in ipairs(pw()) do
  if w.type == "input" and w.bind and w.bind:find("plugin.3s-farmer.set_", 1, true) then boxes[w.bind:match("set_(%w+)")] = w end
end
check(boxes.pace and boxes.hp and boxes.sp and boxes.rest and boxes.limit and boxes.panic, "six settings boxes on the panel")
clear() ; boxes.hp.onSubmit("60 30 90")
check(said("HP floors: start below 60%, panic below 30%, rest until 90%"), "the hp box is 'farm hp'")
clear() ; boxes.pace.onSubmit("3")
check(said("pace"), "the pace box is 'farm pace'")
clear() ; boxes.limit.onSubmit("45m")
check(said("run limit: 45 minute(s)"), "the limit box is 'farm limit'")
clear() ; boxes.panic.onSubmit("flee")
check(said("at the panic floor: 'flee'"), "the panic box is 'farm panic'")

-- 59b. WHAT THE SETTINGS ARE NOW (2 Nov 2026: the patrol rested after kills at the HP
--      floor's default 50%, and no box said it was on). A dim line over each box says
--      what it is set to now, "(default)" while it is the default, and follows a change.
fresh_client() ; load_plugin()
do
  local H = "plugin.3s-farmer.hint_"
  local function hint(k) return state[H .. k] or "" end
  local ws = pw()
  local over = 0
  for i, w in ipairs(ws) do
    local k = w.type == "input" and w.bind and w.bind:match("^plugin%.3s%-farmer%.set_(%w+)$")
    if k and k ~= "delay" and ws[i - 1] and ws[i - 1].type == "label" and ws[i - 1].bind == H .. k then over = over + 1 end
  end
  check(over == 6, "settings: each of the six boxes has its 'now' line right above it (" .. over .. ")")
  check(hint("hp") == "now: rest under 50% until 50% (default)", "settings: the HP floor shows its default 50% (" .. hint("hp") .. ")")
  check(hint("pace") == "now: fast (default)", "settings: pace shows fast, the default")
  check(hint("sp") == "now: off (default)", "settings: the SP floor shows off")
  check(hint("rest") == "now: Seid off, 30s rests (default)",
        "settings: the Seid rest shows off, and how long a rest is")
  check(hint("limit") == "now: none (default)" and hint("panic") == "now: none (default)", "settings: limit and panic show none")
  farm("hp 30 10 60")
  check(hint("hp") == "now: rest under 30% until 60%, panic 10%", "settings: 'farm hp' updates its line (" .. hint("hp") .. ")")
  farm("hp 0 0 0")
  check(hint("hp") == "now: off", "settings: 'farm hp 0' shows it off")
  farm("hp 50 10 0")
  check(not hint("hp"):find("(default)", 1, true), "settings: 50% with a panic floor is not the default")
  farm("hp 50 0 70")
  check(hint("hp") == "now: rest under 50% until 70%", "settings: ...nor is 50% with a higher resume")
  farm("hp 50 0 0")
  check(hint("hp"):find("(default)", 1, true), "settings: ...and back at 50 it is the default again")
  farm("sp 20 40")
  check(hint("sp") == "now: rest under 20% until 40%", "settings: 'farm sp' updates its line")
  farm("sp 20 0")
  check(hint("sp") == "now: rest under 20% until 20%", "settings: an SP resume of 0 rests until the floor")
  farm("rest 0 20")
  check(hint("rest") == "now: Seid off, 20s rests", "settings: a shorter rest is not the default")
  farm("rest 40 30")
  check(hint("rest") == "now: under Seid 40, 30s rests", "settings: a Seid floor is not the default, even at 30s")
  farm("rest 40 20")
  check(hint("rest") == "now: under Seid 40, 20s rests", "settings: 'farm rest' updates its line")
  farm("pace 3")
  check(hint("pace") == "now: a step every 3s", "settings: 'farm pace' updates its line")
  farm("limit 45m") ; farm("limit 50k")
  check(hint("limit") == "now: 45 min or 50 kills", "settings: 'farm limit' updates its line")
  farm("limit -")
  check(hint("limit") == "now: none (default)", "settings: ...and '-' clears it")
  farm("panic flee")
  check(hint("panic") == "now: 'flee'", "settings: 'farm panic' updates its line")
  fresh_client(true) ; load_plugin()
  check(hint("hp"):find("(default)", 1, true) and hint("rest") == "now: under Seid 40, 20s rests"
        and hint("panic") == "now: 'flee'", "settings: the lines are right straight after a reload")
end

-- 59c. NEVER IN ONE AREA, FROM THE PANEL (2 Nov 2026). Under this area's excludes a box
--      adds one by hand, like the never-list's box; a line over the table names the area.
fresh_client() ; load_plugin()
do
  local ws = pw()
  local hi, ti, bi
  for i, w in ipairs(ws) do
    if w.bind == "plugin.3s-farmer.exhint" then hi = i end
    if w.bind == "plugin.3s-farmer.exlist" then ti = i end
    if w.bind == "plugin.3s-farmer.exbox" then bi = i end
  end
  check(hi and ti and bi and hi == ti - 1 and bi == ti + 1 and ws[hi].type == "label" and ws[bi].type == "input",
        "area excludes: a line names the area over the table, and a box sits under it")
  local box = ws[bi]
  check((state["plugin.3s-farmer.exhint"] or "") == "per area - stand in one first", "area excludes: with no area yet the line says where to stand")
  clear() ; box.onSubmit("small cur")
  check(said("not standing in a named area"), "area excludes: ...and the box says why it cannot add")
  explore()
  check((state["plugin.3s-farmer.exhint"] or "") == "only in Farmland:",
        "area excludes: standing in the area, the line names it")
  state["plugin.3s-farmer.exbox"] = "  Small Cur "          -- what the box holds as you press Enter
  clear() ; box.onSubmit("  Small Cur ")
  check(said("excluded in Farmland: small cur"), "area excludes: the box excludes in this area, trimmed and lowercased")
  check((state["plugin.3s-farmer.exlist"] or "") == "small cur", "area excludes: ...the table shows it")
  check((state["plugin.3s-farmer.exbox"] or "") == "", "area excludes: ...and the box clears itself")
  box.onSubmit("   ")
  check((state["plugin.3s-farmer.exlist"] or "") == "small cur", "area excludes: a blank box adds nothing")
  clear() ; farm("never")
  check(said("never-list empty") and not said("small cur"), "area excludes: it is not on the never-list - other areas still fight it")
end

-- 60. KILLS OFF PATROL (22 Sep). Following someone else's bot, your killing blows still
--     go in the log and the tally; the patrol's own counter and the fight timing do not.
fresh_client() ; load_plugin()
explore()                                  -- off: nobody patrolling
clear()
fire_trigger("dealt the killing blow", "You", "a small cur")
tick() ; tick()
fire_trigger("dealt the killing blow", "You", "the Blob-like abhorrence")
fire_trigger("dealt the killing blow", "You", "a small cur")
local kl = state["plugin.3s-farmer.killlog"] or ""
check(kl:find("Small cur\t2\t-\t", 1, true) ~= nil, "off patrol: a kill is logged under the blow's name, no fight time (" .. kl:gsub("\n", "|") .. ")")
check(kl:find("Blob-like abhorrence\t1\t-\t", 1, true) ~= nil, "...the article stripped, capitalised like a roster name")
check((state["plugin.3s-farmer.counters"] or ""):find("Kills\t0", 1, true) ~= nil, "...the patrol's own counter stays at zero")
check((state["plugin.3s-farmer.counters"] or ""):find("Tally\t3 since", 1, true) ~= nil, "...and the tally counts them")
check(#sent == 0, "...nothing is sent - the after-kill chain is the patrol's")
clear() ; farm("status")
check(said("tally: 3 kill(s) since load"), "'farm' reports the tally")
-- a party member's blow is tallied under their name, in the same log
fire_trigger("dealt the killing blow", "Bob", "a small cur")
fire_trigger("dealt the killing blow", "Bob", "a rat")
kl = state["plugin.3s-farmer.killlog"] or ""
check(kl:find("Small cur\t3\t-\t", 1, true) ~= nil and kl:find("Rat\t1\t-\t", 1, true) ~= nil, "a party member's kills go in the same log")
check((state["plugin.3s-farmer.counters"] or ""):find("Tally\t5 since", 1, true) ~= nil
      and (state["plugin.3s-farmer.counters"] or ""):find("- you 3, Bob 2", 1, true) ~= nil, "...and the tally counts per killer (" .. tostring((state["plugin.3s-farmer.counters"] or ""):match("Tally[^\n]*")) .. ")")
clear() ; farm("status")
check(said("(you 3, Bob 2)"), "'farm' names the killers")
-- a party member's blow mid-patrol-hunt is theirs, not the patrol's: the hunt goes on
farm("start")
contents(CUR) ; prompt()                   -- 'kill cur', hunting
sent = {}
fire_trigger("dealt the killing blow", "Bob", "a small cur")
fire_timers()
check((state["plugin.3s-farmer.counters"] or ""):find("Kills\t0", 1, true) ~= nil, "a party member's blow during our hunt is not the patrol's kill")
check(#sent == 0 or not sent[1]:find("corpse", 1, true), "...and does not run our after-kill chain")
farm("stop")
-- a patrol kill adds to the same log entry and times it; the average is over timed fights
farm("start")
contents(CUR) ; prompt() ; tick() ; tick() ; tick() ; tick()
fire_trigger("dealt the killing blow", "You", "a small cur")
kl = state["plugin.3s-farmer.killlog"] or ""
check(kl:find("Small cur\t5\t4s\t", 1, true) ~= nil, "a patrol kill joins the entry and the average is over TIMED fights only (" .. kl:gsub("\n", "|") .. ")")
check((state["plugin.3s-farmer.counters"] or ""):find("Kills\t1", 1, true) ~= nil and (state["plugin.3s-farmer.counters"] or ""):find("Tally\t7 since", 1, true) ~= nil,
      "...the run counter and the tally both move")
farm("stop")
disconnect() ; fresh_client(true) ; load_plugin() ; explore()
check((state["plugin.3s-farmer.killlog"] or ""):find("Small cur\t5\t4s\t", 1, true) ~= nil, "the timed count survives a reload with the log")
clear() ; farm("log clear")
check(said("kill log (every place) and tally cleared") and (state["plugin.3s-farmer.counters"] or ""):find("Tally\t0", 1, true) ~= nil, "'farm log clear' clears the tally too")

-- 61. ROOM.DEATH (23 Sep). The server reports a kill in GMCP too; with the text line it is
--     ONE kill, whichever comes first. Pairing "You dealt..." with a Room.Death learns
--     your name, so a Room.Death alone then counts as yours.
local function death(killer, name, npc)
  -- the live shape (23 Sep 15:34 capture): corpse and npc are numbers
  local j = string.format('{ "corpse": 1, "killer": "%s", "npc": %s, "name": "%s" }',
                          killer, npc == false and "0" or (npc == "bool" and "false" or "1"), name)
  for _, h in ipairs(gmcp_hooks) do if h.pkg == "Room.Death" then h.fn(j) end end
end
local function tally_row() return (state["plugin.3s-farmer.counters"] or ""):match("Tally[^\n]*") or "" end
fresh_client() ; load_plugin()
explore()
clear()
death("Goran", "Wiremouth guard")          -- GMCP first, name not known yet
check(tally_row():find("Tally\t1 since", 1, true) ~= nil and tally_row():find("Goran 1", 1, true) ~= nil,
      "a Room.Death alone is a kill, under its killer's name while yours is unknown (" .. tally_row() .. ")")
check((state["plugin.3s-farmer.killlog"] or ""):find("Wiremouth guard\t1\t-\t", 1, true) ~= nil, "...logged under Room.Death's name")
fire_trigger("dealt the killing blow", "You", "the Wiremouth guard")
check(tally_row():find("Tally\t1 since", 1, true) ~= nil, "the text line of the same kill does not count it twice (" .. tally_row() .. ")")
check(store.me == "Goran" and said("your character is Goran"), "...and learns your name, and keeps it")
clear() ; farm("status")
check(said("(you 1)") and not tally_row():find("Goran", 1, true), "...it moves the kill over to 'you'")
tick() ; tick() ; tick() ; tick()
death("Goran", "Wiremouth guard")
clear() ; farm("status")
check(tally_row():find("Tally\t2 since", 1, true) ~= nil and said("(you 2)"),
      "a later Room.Death by your name alone counts as yours (" .. tally_row() .. ")")
fire_trigger("dealt the killing blow", "You", "the Wiremouth guard")
check(tally_row():find("Tally\t2 since", 1, true) ~= nil, "...and its own text line pairs with it")
tick() ; tick() ; tick() ; tick()
fire_trigger("dealt the killing blow", "You", "the Wiremouth guard")
check(tally_row():find("Tally\t3 since", 1, true) ~= nil, "a text line with no Room.Death still counts (the fallback)")
tick() ; tick() ; tick() ; tick()
death("Goran", "Wiremouth guard")
check(tally_row():find("Tally\t4 since", 1, true) ~= nil, "...and a Room.Death after the pairing window is a new kill")
-- text first, a party member's
fire_trigger("dealt the killing blow", "Bob", "a rat")
death("Bob", "rat")
check(tally_row():find("Tally\t5 since", 1, true) ~= nil and tally_row():find("Bob 1", 1, true) ~= nil,
      "a party member's kill reported both ways is one kill (" .. tally_row() .. ")")
check(store.me == "Goran", "...and does not rename you")
-- the same mob twice in a breath: each report pairs with its own
fire_trigger("dealt the killing blow", "You", "a small cur") ; death("Goran", "small cur")
fire_trigger("dealt the killing blow", "You", "a small cur") ; death("Goran", "small cur")
check(tally_row():find("Tally\t7 since", 1, true) ~= nil, "two kills of one mob name in the same second are two kills")
tick() ; tick() ; tick() ; tick()
death("Goran", "small cur") ; fire_trigger("dealt the killing blow", "You", "a small cur")
fire_trigger("dealt the killing blow", "You", "a small cur")
check(tally_row():find("Tally\t9 since", 1, true) ~= nil, "a report pairs once: a second text line is a second kill")
death("Goran", "Bob", false)
check(tally_row():find("Tally\t9 since", 1, true) ~= nil, "a Room.Death with npc 0 is a player's death, not a kill")
death("Goran", "Bob", "bool")
check(tally_row():find("Tally\t9 since", 1, true) ~= nil, "...and so is a boolean npc false")
death("Goran", "Stray")
check(tally_row():find("Tally\t10 since", 1, true) ~= nil, "npc 1: a kill")
death("Hirdmadr", "Wiremouth guard")        -- the capture's killer: your hird
clear() ; farm("status")
check(said("(you 10, Bob 1)") and not tally_row():find("Hirdmadr", 1, true), "your hird's kill counts as yours (Joakim, 23 Sep)")
-- the name survives a reload
fresh_client(true) ; load_plugin()
explore()
death("Goran", "Wiremouth guard")
clear() ; farm("status")
check(said("(you 1)"), "your learned name survives a reload (" .. tally_row() .. ")")
-- a patrol kill reported only by Room.Death still runs the patrol's own consequences, once
farm("after get all from corpse")
tick() ; tick() ; tick() ; tick()
farm("start")
contents(CUR) ; prompt()                   -- 'kill cur', hunting
tick() ; tick()
sent = {}
death("Goran", "small cur")
check((state["plugin.3s-farmer.counters"] or ""):find("Kills\t1", 1, true) ~= nil, "a Room.Death by you mid-hunt is the patrol's kill")
fire_trigger("dealt the killing blow", "You", "a small cur")
check((state["plugin.3s-farmer.counters"] or ""):find("Kills\t1", 1, true) ~= nil, "...and its text line does not count it again")
contents(EMPTY)
fire_timers()
local loots = 0
for _, c in ipairs(sent) do if c == "get all from corpse" then loots = loots + 1 end end
check(loots == 1, "...the after-kill chain runs once (" .. loots .. ")")
check((state["plugin.3s-farmer.killlog"] or ""):find("Small cur\t1\t2s\t", 1, true) ~= nil,
      "...and the fight is timed (" .. (state["plugin.3s-farmer.killlog"] or ""):gsub("\n", "|") .. ")")
farm("stop")
-- text first, name unknown: the patrol's text kill, then Room.Death, learns the name without a second chain
fresh_client() ; load_plugin()
explore()
farm("after get all from corpse")
farm("start")
contents(CUR) ; prompt()
sent = {}
fire_trigger("dealt the killing blow", "You", "a small cur")
death("Lobo", "small cur")
contents(EMPTY) ; fire_timers()
loots = 0
for _, c in ipairs(sent) do if c == "get all from corpse" then loots = loots + 1 end end
check(store.me == "Lobo" and loots == 1 and (state["plugin.3s-farmer.counters"] or ""):find("Kills\t1", 1, true) ~= nil,
      "text first: one kill, one chain, and the name learned from the Room.Death that follows")
farm("stop")
clear() ; farm("log clear")
check(tally_row():find("Tally\t0", 1, true) ~= nil, "'farm log clear' clears it all")

-- 62. 'farm mine' (23 Sep): the killers whose kills are yours - the hird by default.
fresh_client() ; load_plugin()
explore()
store.me = nil
clear() ; farm("mine")
check(said("kills counted as yours: hirdmadr"), "'farm mine' lists the hird by default")
fire_trigger("dealt the killing blow", "Hirdmadr", "a small cur")
death("Hirdmadr", "small cur")
clear() ; farm("status")
check(said("(you 1)") and store.me == nil, "a hird kill reported both ways is one kill, yours - and names nobody as you")
tick() ; tick() ; tick() ; tick()
death("Hirdmadr", "small cur")
fire_trigger("dealt the killing blow", "Hirdmadr", "a small cur")
clear() ; farm("status")
check(said("(you 2)") and store.me == nil, "...the other way round too")
tick() ; tick() ; tick() ; tick()
farm("mine -hirdmadr")
check(store.mine == "", "'farm mine -<name>' drops it, and the empty list is kept")
fresh_client(true) ; load_plugin()
explore()
death("Hirdmadr", "small cur")
check(tally_row():find("Hirdmadr 1", 1, true) ~= nil, "...after which the hird's kills are its own again")
farm("mine Warband")
fresh_client(true) ; load_plugin()
explore()
clear() ; farm("mine")
check(said("kills counted as yours: warband") and not said("hirdmadr"), "the list survives a reload, lower-cased")
farm("mine hirdmadr")
-- mid-hunt, the hird's Room.Death is the patrol's kill: counters, chain, next target
farm("after get all from corpse")
farm("start")
contents(CUR) ; prompt()
tick() ; tick()
sent = {}
death("Hirdmadr", "small cur")
check((state["plugin.3s-farmer.counters"] or ""):find("Kills\t1", 1, true) ~= nil, "a hird kill mid-hunt is the patrol's kill")
contents(EMPTY) ; fire_timers()
local hl = 0
for _, c in ipairs(sent) do if c == "get all from corpse" then hl = hl + 1 end end
check(hl == 1, "...and loots the corpse once")
farm("stop")

-- 63. CHAR.XP (23 Sep 15:49 capture - it arrives since Core asks for it). The server's
--     rate is shown as it comes; the run's gain is xp now minus xp at the start, frozen
--     at the stop, and divided by the run's kills.
local function xp(v, ph, g30)
  local j = string.format('{ "eta_secs": 0, "modifier": 0, "to_spend": 7736091820, "to_next": 0, "maxed": 1, "per_hour": %d, "gain30": %d, "xp": %d }', ph, g30, v)
  for _, h in ipairs(gmcp_hooks) do if h.pkg == "Char.XP" then h.fn(j) end end
end
local function xp_row() return (state["plugin.3s-farmer.counters"] or ""):match("XP\t[^\n]*") or "" end
fresh_client() ; load_plugin()
explore()
farm("status")
check(xp_row():find("no Char.XP", 1, true) ~= nil, "no feed yet: the XP row says so")
xp(198895068482, 0, 0)
xp(198895079035, 21106, 10553)
clear() ; farm("status")
check(said("XP: 21.1k/h - +10.6k in 30m - +10.6k since load"), "off patrol: the server's rate and the gain since load (" .. xp_row() .. ")")
farm("start")
contents(CUR) ; prompt()
xp(198895579035, 56046676, 28023338)      -- +500k on the kill
fire_trigger("dealt the killing blow", "You", "a small cur")
clear() ; farm("status")
check(said("56.0M/h - +28.0M in 30m - run +500.0k (500.0k/kill)"), "on patrol: the run's gain and per kill, big numbers shortened")
farm("stop")
xp(198896579035, 56046676, 28023338)      -- more XP after the stop
clear() ; farm("status")
check(said("run +500.0k (500.0k/kill)"), "the run's gain is frozen at the stop")
farm("start")
clear() ; farm("status")
check(said("run +0"), "a new run counts from its own start")
farm("stop")
-- a run started before the feed counts from the first message
fresh_client() ; load_plugin()
explore()
farm("start")
xp(1000, 0, 0) ; xp(4000, 0, 0)
clear() ; farm("status")
check(said("run +3000"), "a run that began before the feed counts from the first message")
farm("stop")

-- 64. PAGED ROOM.CONTENTS (23 Sep 15:49): a crowded room over several pages, items
--     counted. Page 1 starts the roster, later pages add to it.
fresh_client() ; load_plugin()
explore()
contents('{ "items": [ { "type": "item", "count": 6, "name": "The sliced up, freshly slain corpse of Wiremouth" } ], "full": 1, "entry": 1, "pages": 3, "page": 1 }')
contents('{ "items": [ { "type": "monster", "count": 2, "name": "Wiremouth guard" } ], "full": 1, "entry": 1, "pages": 3, "page": 2 }')
contents('{ "items": [ { "type": "item", "count": 1, "name": "A truss" } ], "full": 1, "entry": 1, "pages": 3, "page": 3 }')
farm("start")
sent = {}
prompt()
check(sent[1] == "kill guard", "a monster on page 2 survives page 3 (" .. tostring(sent[1]) .. ")")
farm("stop")
contents('{ "entry": 1, "full": 1, "items": [ ] }')
farm("start")
sent = {}
prompt()
check(sent[1] ~= "kill guard", "an unpaged list starts afresh")
farm("stop")

-- 65. ONE KILL LOG PER PLACE, AND ITS XP (23 Sep): Megacity's floors are one area to the
--     server, so the place is the area plus the floor the room's name gives. The Last
--     column became XP: what the last kill of that mob was worth (Char.XP over the fight).
local M30 = '{ "num": 44942, "name": "Central Plaza Open Core floor 30", "area": "Megacity", "exits": { "n": 44943 } }'
local L30 = '{ "num": 44401, "name": "Floor 30   Elevator Lobby", "area": "Megacity", "exits": { "s": 44346 } }'
local M40 = '{ "num": 45042, "name": "Central Plaza Open Core floor 40", "area": "Megacity", "exits": { "n": 45043 } }'
local GS  = '{ "num": 45664, "name": "Grinder Street", "area": "Megacity", "exits": { "e": 45665 } }'
local function kl_state() return state["plugin.3s-farmer.killlog"] or "" end
local function kl_place() return state["plugin.3s-farmer.klplace"] or "" end
fresh_client() ; load_plugin()
xp(1000, 0, 0)
room(M30)
combat('{ "target": "you", "rounds": 1, "attacker": "Wiremouth guard", "attacker_hp": 93 }')
xp(1300, 0, 0) ; xp(1500, 0, 0)
fire_trigger("dealt the killing blow", "You", "the Wiremouth guard")
xp(1600, 0, 0)                               -- the kill's own award, just after the blow
fire_timers()
check(kl_place() == "Kill log: Megacity floor 30", "the place is the area and the floor (" .. kl_place() .. ")")
check(kl_state():find("Wiremouth guard\t1\t-\t600", 1, true) ~= nil, "the XP column: the fight's whole take, the award after the blow included (" .. kl_state() .. ")")
xp(1700, 0, 0)                               -- the next guard, same fight
fire_trigger("dealt the killing blow", "You", "the Wiremouth guard")
fire_timers()
check(kl_state():find("Wiremouth guard\t2\t-\t100", 1, true) ~= nil, "...a mob killed straight after another is charged only its own XP (" .. kl_state() .. ")")
room(L30)
check(kl_state():find("Wiremouth guard\t2", 1, true) ~= nil, "the floor's elevator lobby is the same place")
room(M40)
check(kl_state():find("no kills logged here", 1, true) ~= nil and kl_place():find("floor 40 (1 other place", 1, true) ~= nil,
      "another floor is another log, and the line says one other place has one (" .. kl_place() .. ")")
combat('{ "target": "", "rounds": 0, "attacker": "", "attacker_hp": 0 }')
combat('{ "target": "you", "rounds": 1, "attacker": "Rat", "attacker_hp": 9 }')
xp(1750, 0, 0)
fire_trigger("dealt the killing blow", "Bob", "a rat")
fire_timers()
check(kl_state():find("Rat\t1\t-\t50", 1, true) ~= nil and not kl_state():find("Wiremouth", 1, true), "floor 40 logs its own kills")
room(GS)
check(kl_place() == "Kill log: Megacity (2 other places - 'farm log all')", "a room with no floor in its name is the area itself")
clear() ; farm("log all")
check(said("kill log, Megacity floor 30 (1 mob(s))") and said("kill log, Megacity floor 40 (1 mob(s))"), "'farm log all' prints every place")
check(said("last 100 XP"), "...with the XP of the last kill")
clear() ; farm("log floor 30")
check(said("Megacity floor 30") and not said("floor 40"), "'farm log <text>' prints the places matching it")
room(M40)
clear() ; farm("log clear here")
check(said("kill log for Megacity floor 40 cleared") and kl_state():find("no kills logged here", 1, true) ~= nil, "'farm log clear here' clears this place only")
clear() ; farm("log all")
check(said("floor 30") and not said("floor 40"), "...the others stay")
-- saved per place, and a log from before places reads back as "earlier"
disconnect()
fresh_client(true) ; load_plugin() ; room(M30)
check(kl_state():find("Wiremouth guard\t2\t-\t100", 1, true) ~= nil, "the place and the XP survive a reload")
fresh_client() ; store["killlog"] = '[{"name":"Rat","kills":3,"secs":12,"timed":3}]' ; load_plugin()
clear() ; farm("log all")
check(said("kill log, earlier (1 mob(s))") and said("Rat"), "a pre-1.5 log reads back under 'earlier'")
-- no XP feed, or no fight seen: the column says so
fresh_client() ; load_plugin() ; room(M30)
fire_trigger("dealt the killing blow", "You", "a rat")
fire_timers()
check(kl_state():find("Rat\t1\t-\t-", 1, true) ~= nil, "no Char.XP: the XP column is '-'")

-- 66. THIS SESSION OR ALL TIME (1.6.0, 1 Oct): the all-time log persists as before; a
--     session log starts empty each time the plugin loads, and the panel shows either.
local function kl_view() return state["plugin.3s-farmer.klview"] or "" end
local function kl_button(label)
  for _, w in ipairs(panel and panel.tabs and panel.tabs[1].widgets or {}) do
    if w.type == "buttonrow" then
      for _, b in ipairs(w.buttons) do if b.text == label then return b.action end end
    end
  end
end
fresh_client() ; load_plugin() ; room(M30)
fire_trigger("dealt the killing blow", "You", "a rat")
fire_timers()
check(kl_view() == "Showing: all time" and kl_state():find("Rat\t1\t", 1, true) ~= nil, "all time is the default view")
kl_button("This session")()
check(kl_view() == "Showing: this session" and kl_state():find("Rat\t1\t", 1, true) ~= nil
      and kl_place():find("Kill log, this session: Megacity floor 30", 1, true) ~= nil, "the session view has this session's kill")
disconnect()
fresh_client(true) ; load_plugin() ; room(M30)
check(kl_view() == "Showing: this session", "the chosen view is remembered")
check(kl_state():find("no kills here this session", 1, true) ~= nil, "a new session starts its log empty")
fire_trigger("dealt the killing blow", "You", "a rat")
fire_timers()
check(kl_state():find("Rat\t1\t", 1, true) ~= nil, "...and counts from there")
kl_button("All time")()
check(kl_view() == "Showing: all time" and kl_state():find("Rat\t2\t", 1, true) ~= nil, "all time has both sessions")
clear() ; farm("log session")
check(said("kill log this session, Megacity floor 30 (1 mob(s))") and said("1 kill(s)"), "'farm log session' prints this session's")
clear() ; farm("log")
check(said("kill log, Megacity floor 30 (1 mob(s))") and said("2 kill(s)"), "'farm log' still prints all time")
farm("log clear session")
check(said("this session's kill log and tally cleared") and kl_state():find("Rat\t2\t", 1, true) ~= nil, "'farm log clear session' keeps all time")
farm("log view session")
check(kl_state():find("no kills here this session", 1, true) ~= nil, "'farm log view session' switches the panel")
-- ...and its XP column
fresh_client() ; load_plugin()
xp(1000, 0, 0)
room(M30)
farm("log view session")
combat('{ "target": "you", "rounds": 1, "attacker": "Wiremouth guard", "attacker_hp": 93 }')
xp(1500, 0, 0)
fire_trigger("dealt the killing blow", "You", "the Wiremouth guard")
xp(1600, 0, 0)
fire_timers()
check(kl_state():find("Wiremouth guard\t1\t-\t600", 1, true) ~= nil, "the session log has the XP too (" .. kl_state() .. ")")
farm("log clear here")
check(kl_state():find("no kills here this session", 1, true) ~= nil, "'farm log clear here' clears the place in both logs")
-- a fight the patrol timed is timed in the session log too
fresh_client() ; load_plugin()
explore()
farm("log view session")
farm("start")
contents(CUR)
prompt()                           -- 'kill cur'
tick() ; tick()                    -- two seconds of fighting
fire_trigger("dealt the killing blow", "You", "a small cur")
check(kl_state():find("Small cur\t1\t2s\t", 1, true) ~= nil,
      "the session log times the fight too (" .. kl_state():gsub("\n", "|") .. ")")
farm("stop")

-- THE LOG'S ROWS ARE BUILT ONCE PER CHANGE (1.14.2), not on every draw: with 1,500 names in
-- one place the sort cost 4 ms on every Char.Combat round. These are the changes the cached
-- rows must still follow when neither the place nor the view moved.
-- ...a session log cleared while it is the one on show
fresh_client() ; load_plugin()
room(M30)
farm("log view session")
fire_trigger("dealt the killing blow", "You", "the Rat")
check(kl_state():find("Rat\t1\t", 1, true) ~= nil, "cache: a kill shows in the session view (" .. kl_state() .. ")")
farm("log clear session")
check(kl_state():find("no kills here this session", 1, true) ~= nil,
      "cache: 'farm log clear session' empties the session view on show (" .. kl_state() .. ")")
-- ...a fight's time that lands after the kill was counted: Room.Death under a name the
-- farmer does not know as yours counts it, the "You dealt" line then makes it the patrol's
fresh_client() ; load_plugin()
explore()
farm("start")
contents(CUR)
prompt()                           -- 'kill cur'
tick() ; tick()
death("Keyser", "Small cur", 1)
check(kl_state():find("Small cur\t1\t-\t", 1, true) ~= nil, "cache: counted, not yet timed (" .. kl_state():gsub("\n", "|") .. ")")
fire_trigger("dealt the killing blow", "You", "a small cur")
check(kl_state():find("Small cur\t1\t2s\t", 1, true) ~= nil,
      "cache: the fight's time shows once the kill turns out to be the patrol's (" .. kl_state():gsub("\n", "|") .. ")")
farm("stop")
-- ...combat rounds in between change nothing, and the next kill still shows at once
fresh_client() ; load_plugin()
room(M30)
fire_trigger("dealt the killing blow", "You", "the Rat")
local before_rows = kl_state()
for i = 1, 5 do combat('{ "target": "you", "rounds": ' .. i .. ', "attacker": "Rat", "attacker_hp": 50 }') end
check(kl_state() == before_rows and before_rows:find("Rat\t1\t", 1, true) ~= nil, "cache: combat rounds leave the log's rows as they were")
fire_trigger("dealt the killing blow", "You", "the Rat")
check(kl_state():find("Rat\t2\t", 1, true) ~= nil, "cache: the next kill is on the panel at once")

-- THE PANEL LISTS THE TOP 50 (1.15.0, Joakim 25 Nov 2026); 'farm log' still prints them all.
fresh_client() ; load_plugin()
room(M30)
for i = 1, 50 do fire_trigger("dealt the killing blow", "You", string.format("Mob %02d", i)) end
do
  local _, lines = kl_state():gsub("[^\n]+", "")
  check(lines == 50 and not kl_place():find("top", 1, true), "top 50: fifty mobs are all listed, with no note (" .. lines .. ", " .. kl_place() .. ")")
end
for i = 51, 60 do fire_trigger("dealt the killing blow", "You", string.format("Mob %02d", i)) end
fire_trigger("dealt the killing blow", "You", "Mob 60")     -- the newest name, killed twice: it leads
do
  local rows, lines = kl_state(), 0
  for _ in rows:gmatch("[^\n]+") do lines = lines + 1 end
  check(lines == 50, "top 50: sixty mobs show as fifty rows (" .. lines .. ")")
  check(rows:find("^Mob 60\t2\t") ~= nil, "top 50: most killed first, so a mob past the cut that pulls ahead comes onto the panel")
  check(rows:find("Mob 49\t1\t", 1, true) ~= nil and rows:find("Mob 50\t", 1, true) == nil,
        "top 50: the cut falls after the 49 next names (ties by name)")
  check(kl_place():find("top 50 of 60 ('farm log' prints all)", 1, true) ~= nil, "top 50: the heading says how many there are (" .. kl_place() .. ")")
end
clear() ; farm("log")
check(said("(60 mob(s))") and said("Mob 55"), "top 50: 'farm log' prints every mob")
farm("log view session")
check(kl_place():find("top 50 of 60 ('farm log session' prints all)", 1, true) ~= nil, "top 50: the session view names its own command (" .. kl_place() .. ")")

-- 6 Oct: after a kill the patrol swung at three tag-variant guards and the mob it had
-- just killed, one "There is no X here" each, because the refreshed Room.Contents had not
-- come yet. The dead leave the roster at once; one refusal spends a word for every name.
local WIRE = '{ "full": 1, "items": [ { "name": "Wiremouth {angry}", "type": "monster" }, '
  .. '{ "name": "A guard {angry}", "type": "monster" }, { "name": "A guard [scratched]", "type": "monster" }, '
  .. '{ "name": "A guard", "type": "monster" } ] }'
fresh_client() ; load_plugin()
explore()
farm("start")
contents(WIRE)
prompt()
check(sent[#sent] == "kill wiremouth", "(setup) the fight opens on Wiremouth (" .. tostring(sent[#sent]) .. ")")
sent = {}
fire_trigger("dealt the killing blow", "You", "Wiremouth")
fire_timers()
local wire_again = false
for _, c in ipairs(sent) do if c == "kill wiremouth" then wire_again = true end end
check(not wire_again, "a mob just killed is not swung at again before the refresh (" .. table.concat(sent, ",") .. ")")
check(sent[#sent] == "kill guard", "...the hunt goes on to what is left")
sent = {}
fire_trigger("There is no", "guard")
local guards = 0
for _, c in ipairs(sent) do if c == "kill guard" then guards = guards + 1 end end
check(guards == 0, "one 'There is no guard here' spends 'guard' for every guard on the roster (" .. table.concat(sent, ",") .. ")")

-- ...and a death another player lands (Room.Death, no text line) does the same
fresh_client() ; load_plugin()
explore()
contents('{ "full": 1, "items": [ { "name": "Small cur", "type": "monster", "count": 2 } ] }')
local death_fn
for _, h in ipairs(gmcp_hooks) do if h.pkg == "Room.Death" then death_fn = h.fn end end
death_fn('{ "killer": "Bob", "name": "a small cur", "npc": 1 }')
check((state["plugin.3s-farmer.roster"] or ""):find("Small cur\t1", 1, true) ~= nil,
      "a Room.Death takes one off the count (" .. tostring(state["plugin.3s-farmer.roster"]) .. ")")
death_fn('{ "killer": "Bob", "name": "a small cur", "npc": 1 }')
check((state["plugin.3s-farmer.roster"] or ""):find("Small cur", 1, true) == nil,
      "...and the last one off the roster")

-- 1.7.0 READ THE AREA FIRST (Joakim, 7 Oct 2026: "you cant add excluded mobs to the list
--     before you start to patrol"). Off patrol the lock follows the named area you stand
--     in, so excludes land there; 'farm area' / Read area reads it in without starting.
fresh_client() ; load_plugin()
do
  local function button(label)
    for _, w in ipairs(pw()) do
      if w.type == "buttonrow" then
        for _, b in ipairs(w.buttons) do if b.text == label then return b.action end end
      end
    end
  end
  check(button("Read area") ~= nil, "the panel has a Read area button")
  clear() ; farm("exclude small cur")
  check(said("not standing in a named area"), "before any room, an exclude says why it cannot")
  room(F1) ; tick()
  clear() ; farm("exclude small cur")
  check(said("excluded in Farmland: small cur"), "standing in Farmland, never started: the exclude lands in Farmland")
  check(state["plugin.3s-farmer.status"]:find("ready", 1, true) ~= nil, "the status line says ready, off patrol")
  sent = {} ; emitted = {}
  clear() ; button("Read area")()
  check(said("Farmland read in") and said("Not patrolling yet"), "Read area reads the area in and says it is not patrolling")
  check(said("already excluded here: small cur"), "...and names what is already excluded")
  check(emitted_ev("map.query.area") ~= nil, "...asking the mapper for the area's rooms")
  check(#sent == 0, "...and sends nothing to the MUD")
  check(state["plugin.3s-farmer.status"]:find("PATROLLING", 1, true) == nil, "...the patrol is not running")
  contents(CUR) ; sent = {} ; prompt()
  check(#sent == 0, "a mob in the room is not attacked before Start")
  room(F2) ; tick() ; room(F3) ; tick()
  clear() ; button("Start")()
  check(said("patrolling Farmland"), "Start starts the patrol in the area read in")
  contents(CUR) ; sent = {} ; prompt()
  local swung = false
  for _, c in ipairs(sent) do if c:find("^kill") then swung = true end end
  check(not swung, "the exclude set before Start is honoured on patrol")
  farm("stop")
  -- after a stop, walking into another area moves the lock with you
  room(W4) ; tick()
  clear() ; farm("exclude thorn")
  check(said("excluded in Woods: thorn"), "stopped and walked into the Woods: the exclude lands in the Woods, not Farmland")
  clear() ; farm("excludes")
  check(said("excluded in Woods: thorn") and not said("small cur"), "'farm excludes' lists the Woods' own")
  room(U0) ; tick()
  clear() ; farm("exclude thing")
  check(said("not standing in a named area"), "in 'Unknown' there is no area to exclude in")
  clear() ; farm("area")
  check(said("is not one place"), "'farm area' in 'Unknown' refuses")
  clear() ; room(F3) ; tick() ; farm("start") ; clear() ; farm("area")
  check(said("already - 'farm stop' first"), "'farm area' while patrolling refuses")
  farm("stop")
end

-- 1.8.0 PACE 0 = FAST (Joakim, 7 Oct 2026: "speed up the farmer ... when its walking
--     between mobs"). Host timers tick once a second; at pace 0 the step that is due goes
--     out on the room's prompt instead, and the timer stays as the fallback.
fresh_client() ; load_plugin()
explore()
farm("start")
fire_timers()                              -- the first step goes out on the timer
local first = sent[#sent]
check(first == "w" or first == "e" or first == "n", "(setup) a first step (" .. tostring(first) .. ")")
sent = {}
cmd(first) ; room(F2)                      -- arrival: the next step is due
contents(EMPTY)
check(#sent == 0, "pace 0: nothing goes out on the arrival itself")
prompt()
check(#sent == 1 and not sent[1]:find("^kill"), "pace 0: the room's prompt sends the next step at once (" .. table.concat(sent, ",") .. ")")
local n1 = #sent
prompt()
check(#sent == n1, "...and a second prompt before the arrival sends nothing more")
-- a mob in the room: the prompt fights, it does not step
cmd(sent[#sent]) ; room(sent[#sent] == "w" and F1 or F3)
contents(CUR) ; sent = {} ; clear() ; prompt()
check(#sent == 1 and sent[1] == "kill cur", "pace 0: a mob on the prompt is fought, not walked past (" .. table.concat(sent, ",") .. ")")
sent = {} ; prompt()
check(no_kill() and #sent == 0, "...and while hunting a prompt steps nowhere")
check(not said("holding"), "...nor wakes the patrol to say it is holding")
farm("stop")
-- in combat nothing a prompt does moves us: the hold is not a step
fresh_client() ; load_plugin()
explore()
farm("start")
state["enemy.name"] = "cur"
fire_timers()                              -- the tick finds a fight: hold
sent = {} ; prompt() ; prompt()
check(#sent == 0, "pace 0: a held patrol (in combat) does not step on prompts")
do
  local shortest = math.huge
  for id in pairs(timers) do shortest = math.min(shortest, timer_secs[id] or 0) end
  check(shortest >= 5, "pace 0: a hold still looks again in seconds, not every tick (" .. tostring(shortest) .. ")")
end
state["enemy.name"] = nil
farm("stop")
-- pace 1 keeps the old timing: the prompt does not step, the timer does
fresh_client() ; load_plugin()
explore()
clear() ; farm("pace 1")
check(said("one step every 1s"), "'farm pace 1' sets the old timing")
farm("start")
fire_timers()
local d = sent[#sent]
cmd(d) ; room(F2) ; contents(EMPTY)
sent = {} ; prompt()
check(#sent == 0, "pace 1: the prompt does not step")
fire_timers()
check(#sent == 1, "pace 1: the timer does")
clear() ; farm("pace fast")
check(said("pace: fast"), "'farm pace fast' is pace 0")
clear() ; farm("pace -1")
check(said("0 = fast"), "a negative pace is refused, naming 0 = fast")
farm("stop")

-- ...a stored 1 (the old default and floor) moves to fast once; a pace set since sticks
fresh_client() ; store["pace"] = "1" ; load_plugin()
clear() ; farm("help")
check(said("0 = fast (now 0)"), "a stored pace 1 from before 1.8.0 becomes fast")
fresh_client(true) ; load_plugin()
clear() ; farm("help")
check(said("0 = fast (now 0)"), "...and is still fast after the next load")
fresh_client() ; store["pace"] = "3" ; load_plugin()
clear() ; farm("help")
check(said("(now 3)"), "...any other stored pace is kept")
fresh_client() ; load_plugin() ; farm("pace 1")
fresh_client(true) ; load_plugin()
clear() ; farm("help")
check(said("(now 1)"), "...and a pace 1 chosen after the move stays 1")

-- 1.8.0 DUD ROOMS (Joakim, 7 Oct 2026: stuck in a corner of The Corpse Dump with mobs
--     elsewhere). The grid's 'm' is any monster; a room whose roster held only things we
--     do not fight stops pulling the patrol until it is walked again in its turn.
local GOLEM = '{ "full": 1, "items": [ { "name": "A stone golem", "type": "monster" } ] }'
local function dud_run(wait, rosters)
  fresh_client() ; load_plugin()
  explore()                                -- ends on 3
  farm("never golem") ; farm("pace 1")
  room(F2) ; tick() ; room(F1) ; tick()    -- stand in the Barn (1)
  farm("start")
  for _, r in ipairs(rosters or { GOLEM }) do contents(r) ; prompt() end   -- only a never-listed golem: a dud
  sent = {} ; fire_timers()
  local d1 = first_move()
  cmd(d1 or "e") ; room(F2) ; tick() ; contents(EMPTY) ; prompt()
  sent = {} ; fire_timers()
  local d2 = first_move()
  cmd(d2 or "e") ; room(F3) ; tick() ; prompt()
  for _ = 1, wait do tick() end
  losmap({ "m-O-@" })                      -- the golem, two rooms west, in the Barn
  sent = {} ; fire_timers()
  local why = (state["plugin.3s-farmer.counters"] or "")
  farm("stop")
  return d1, d2, why
end
do
  local d1, d2, why = dud_run(0)
  check(d1 == "e" and d2 == "e", "(setup) the patrol walks east to the Fence (" .. tostring(d1) .. "," .. tostring(d2) .. ")")
  check(why:find("(stalest)", 1, true) ~= nil and why:find("(mobs in sight)", 1, true) == nil,
        "a room found holding only a never-listed mob does not pull the patrol back - staleness leads")
  local _, _, why2 = dud_run(600)
  check(why2:find("(stalest)", 1, true) ~= nil and why2:find("(mobs in sight)", 1, true) == nil,
        "...however long ago: it is walked in its turn, never chased")
  local _, _, why3 = dud_run(0, { EMPTY })
  check(why3:find("(mobs in sight)", 1, true) ~= nil, "a room left empty is no dud - an 'm' there later is something new")
  local _, _, why4 = dud_run(0, { GOLEM, EMPTY })
  check(why4:find("(mobs in sight)", 1, true) ~= nil, "a dud that is then seen empty is a dud no longer")
end

-- 70. THE AFTER-KILL DELAY (1.10.0, Joakim 25 Oct 2026: "extend the after kill delay, in
--     the UI"). 'farm delay <s>' - and its Settings box - sets the breath after a kill:
--     the time your own looting triggers get before the after-kill commands and the next
--     mob. It persists, it is bounded, and the hunt watchdog waits it out.
local function armed()          -- the seconds of every timer now pending, sorted
  local t = {}
  for id in pairs(timers) do t[#t + 1] = timer_secs[id] or -1 end
  table.sort(t)
  return t
end
local function has(list, v) for _, x in ipairs(list) do if x == v then return true end end return false end
fresh_client() ; load_plugin()
clear() ; farm("delay")
check(said("farm delay <seconds> - after each kill, 0 to 30 (now 2s; default 2)"), "delay: bare 'farm delay' says the current value and the range")
check((state["plugin.3s-farmer.delayhint"] or ""):find("wait 2s", 1, true) ~= nil, "delay: the Settings tab shows the default 2s")
explore() ; farm("start")
contents(CUR) ; prompt()                   -- kill cur
fire_trigger("dealt the killing blow", "You", "a small cur")
check(has(armed(), 2), "delay: by default the breath after a kill is 2s")
farm("stop") ; timers = {}
-- set it
clear() ; farm("delay 6.5")
check(said("after-kill delay: 6.5s"), "delay: 'farm delay 6.5' sets it, decimals kept")
check(store["breath"] == "6.5", "delay: ...and stores it (" .. tostring(store["breath"]) .. ")")
check((state["plugin.3s-farmer.delayhint"] or ""):find("wait 6.5s", 1, true) ~= nil, "delay: ...and the Settings tab shows it")
clear() ; farm("help")
check(said("farm delay <s>") and said("(now 6.5)"), "delay: the help lists it with the current value")
clear() ; farm("delay 2.36")
check(said("after-kill delay: 2.4s"), "delay: kept to tenths of a second, rounded")
clear() ; farm("breath 0")
check(said("after-kill delay: 0s"), "delay: 'farm breath' is the same command; 0 is allowed")
for _, bad in ipairs({ "31", "-1", "abc", "1e999" }) do
  clear() ; farm("delay " .. bad)
  check(said("farm delay <seconds>") and said("now 0s"), "delay: '" .. bad .. "' is refused and changes nothing")
end
clear() ; farm("delay 30")
check(said("after-kill delay: 30s"), "delay: 30 is the ceiling, and allowed")
-- the Settings box is the typed command
local dbox
for _, w in ipairs(pw()) do if w.bind == "plugin.3s-farmer.set_delay" then dbox = w end end
check(dbox and dbox.type == "input" and dbox.onSubmit, "delay: a Settings box for it")
local dhint = false
for _, w in ipairs(pw()) do if w.bind == "plugin.3s-farmer.delayhint" and w.type == "label" then dhint = true end end
check(dhint, "delay: ...with a live label beside it")
clear() ; dbox.onSubmit("12")
check(said("after-kill delay: 12s"), "delay: the box is 'farm delay'")
-- it survives a reload
fresh_client(true) ; load_plugin()
clear() ; farm("delay")
check(said("now 12s"), "delay: the setting survives a reload")
-- a stored value out of range is not trusted
for _, bad in ipairs({ "99", "-1", "x" }) do
  store["breath"] = bad
  fresh_client(true) ; load_plugin()
  clear() ; farm("delay")
  check(said("now 2s"), "delay: a stored '" .. bad .. "' is not trusted - the default stands")
end
store["breath"] = "12"
fresh_client(true) ; load_plugin()
-- the kill uses it: the after-kill commands wait the whole delay
explore() ; farm("start")
farm("after add get all from corpse")
contents(CUR) ; prompt()                   -- kill cur
fire_trigger("dealt the killing blow", "You", "a small cur")
check(has(armed(), 12), "delay: the kill's breath is armed with the set delay (" .. table.concat(armed(), ",") .. ")")
contents(EMPTY) ; sent = {}
for _ = 1, 5 do tick() end
check(#sent == 0, "delay: nothing goes out inside the delay")
fire_timers()
check(sent[1] == "get all from corpse", "delay: ...and the after-kill commands when it ends")
farm("stop")
-- a fight that ends (Char.Combat) breathes the set delay too
fresh_client(true) ; load_plugin()
explore() ; farm("start")
contents(TWO) ; prompt()
combat('{ "attacker": "Small cur", "rounds": 2, "target": "you" }')
timers = {}
combat('{ "attacker": "", "rounds": 0 }')
check(has(armed(), 12), "delay: the fight's end breathes the set delay (" .. table.concat(armed(), ",") .. ")")
farm("stop")
-- THE WATCHDOG WAITS IT OUT. With no Char.Combat the hunt's last sign of life is the
-- 'kill' sent; a delay longer than hunt_wait (8 s) would read as a 'kill' nobody answered
-- and give up the name - and a second cur still standing here with it.
local CURS = '{ "full": 1, "items": [ { "name": "Small cur", "type": "monster" }, { "name": "Small cur", "type": "monster" } ] }'
fresh_client(true) ; load_plugin()
farm("after -")                            -- just the hunt here
explore() ; farm("start")
contents(CURS) ; prompt()                  -- kill cur
fire_trigger("dealt the killing blow", "You", "a small cur")
contents(CUR)                              -- one cur left
sent = {} ; clear()
for _ = 1, 15 do tick() end                -- past hunt_wait, inside the 12 s delay + 8
check(not said("went unanswered") and #sent == 0, "delay: the watchdog does not fire inside a long delay (" .. table.concat(sent, "; ") .. ")")
fire_timers()                              -- the delay ends
check(sent[1] == "kill cur", "delay: ...and the cur still here is swung at after it (" .. table.concat(sent, "; ") .. ")")
sent = {} ; clear()
for _ = 1, 9 do tick() end                 -- this 'kill' nobody answers
check(said("went unanswered for 8s"), "delay: the watchdog still works once the delay is over")
farm("stop")
-- ...and a breath that ends with something still hitting us re-arms the whole delay, which
-- the watchdog waits out too: the fight clears a moment later, the cur is still swung at.
fresh_client(true) ; load_plugin()
farm("after -")
explore() ; farm("start")
contents(CURS) ; prompt()                  -- kill cur
state["enemy.name"] = "cur"
fire_trigger("dealt the killing blow", "You", "a small cur")
contents(CUR)
for _ = 1, 12 do tick() end
fire_timers()                              -- the delay ends mid-combat: armed again
state["enemy.name"] = nil                  -- and the combat clears
sent = {} ; clear()
for _ = 1, 10 do tick() end                -- past hunt_wait from the first delay's end
check(not said("went unanswered") and #sent == 0, "delay: a re-armed delay is waited out too (" .. table.concat(sent, "; ") .. ")")
fire_timers()
check(sent[1] == "kill cur", "delay: ...and then the cur still here is swung at (" .. table.concat(sent, "; ") .. ")")
farm("stop")

-- THE COMPENDIUM'S 'AVOID' TAG (1.14.0). The 3S Compendium answers mdb.query.tagged with
-- mdb.tagged { tag, areas = { <area> = { <key>, ... } } } and broadcasts the same on every
-- change. A monster tagged 'avoid' there is left alone here, in the area it is tagged in,
-- by its whole name - and nothing changes when no compendium answers.
local function avoid_msg(areas) return encode({ tag = "avoid", areas = areas }) end
local ANGRY = '{ "full": 1, "items": [ { "name": "Small cur {angry}", "type": "monster" } ] }'
fresh_client(true) ; load_plugin()
farm("after -")
explore() ; emitted = {} ; farm("start")
do
  local q = emitted_ev("mdb.query.tagged")
  check(q ~= nil and q.tag == "avoid", "avoid: starting asks the compendium who is tagged 'avoid'")
end
clear()
emit("mdb.tagged", avoid_msg({ Farmland = { "small cur" }, Woods = { "wolf" } }), "3s-compendium")
check(said("compendium 'avoid' tags - left alone in Farmland: small cur"), "avoid: the answer is announced for the area being farmed")
check((state["plugin.3s-farmer.excludes"] or ""):find("avoid tag: small cur", 1, true) ~= nil, "avoid: the panel's exclude line names it (" .. tostring(state["plugin.3s-farmer.excludes"]) .. ")")
sent = {}
contents(CUR) ; prompt()
check(no_kill(), "avoid: a tagged monster is not attacked (" .. table.concat(sent, "; ") .. ")")
clear() ; farm("excludes")
check(said("tagged 'avoid' in the compendium, so left alone here too: small cur"), "avoid: 'farm excludes' lists it")
clear()
emit("mdb.tagged", avoid_msg({ Farmland = { "small cur" }, Woods = { "wolf" } }), "3s-compendium")
check(not said("compendium"), "avoid: the same list again is not announced twice")
farm("stop")
-- the server's {tag} on the name does not hide it
fresh_client(true) ; load_plugin()
farm("after -")
explore() ; farm("start")
emit("mdb.tagged", avoid_msg({ Farmland = { "small cur" } }), "3s-compendium")
sent = {}
contents(ANGRY) ; prompt()
check(no_kill(), "avoid: 'Small cur {angry}' is the tagged small cur (" .. table.concat(sent, "; ") .. ")")
farm("stop")
-- the whole name, not a fragment; and only in the area it is tagged in
fresh_client(true) ; load_plugin()
farm("after -")
explore() ; farm("start")
emit("mdb.tagged", avoid_msg({ Farmland = { "cur" }, Woods = { "small cur" } }), "3s-compendium")
sent = {}
contents(CUR) ; prompt()
check(sent[1] == "kill cur", "avoid: 'cur' tagged here and 'small cur' tagged in another area do not protect the small cur (" .. table.concat(sent, "; ") .. ")")
farm("stop")
-- the tag comes off: the list empties and the monster is a target again
fresh_client(true) ; load_plugin()
farm("after -")
explore() ; farm("start")
emit("mdb.tagged", avoid_msg({ Farmland = { "small cur" } }), "3s-compendium")
clear()
emit("mdb.tagged", avoid_msg({}), "3s-compendium")
check(said("nothing is tagged 'avoid' in Farmland any more"), "avoid: losing the tag is announced")
check((state["plugin.3s-farmer.excludes"] or "") == "", "avoid: and it is off the panel")
sent = {}
contents(CUR) ; prompt()
check(sent[1] == "kill cur", "avoid: an untagged monster is attacked again (" .. table.concat(sent, "; ") .. ")")
farm("stop")
-- other tags and junk change nothing
fresh_client(true) ; load_plugin()
farm("after -")
explore() ; farm("start")
emit("mdb.tagged", "not json", "3s-compendium")
emit("mdb.tagged", '{ "tag": "avoid", "areas": { "Farmland": "small cur" } }', "3s-compendium")
emit("mdb.tagged", encode({ tag = "quest", areas = { Farmland = { "small cur" } } }), "3s-compendium")
sent = {}
contents(CUR) ; prompt()
check(sent[1] == "kill cur", "avoid: junk, a malformed list and another tag protect nobody (" .. table.concat(sent, "; ") .. ")")
farm("stop")
-- ...and another tag's list does not wipe the avoid list either
fresh_client(true) ; load_plugin()
farm("after -")
explore() ; farm("start")
emit("mdb.tagged", avoid_msg({ Farmland = { "small cur" } }), "3s-compendium")
emit("mdb.tagged", encode({ tag = "quest", areas = {} }), "3s-compendium")
sent = {}
contents(CUR) ; prompt()
check(no_kill(), "avoid: a message about another tag leaves the avoid list as it was (" .. table.concat(sent, "; ") .. ")")
farm("stop")

-- ============================================================
-- 1.16.0: THE BIG WRITES GO OUT WHEN THEY CHANGED. save() used to encode the whole graph
-- and the whole kill log whenever anything was dirty - and walking into a room made it
-- dirty, for a visit stamp that load() throws away. On Joakim's data (4,644 rooms): a
-- megabyte file rewritten every thirty seconds of walking, to store nothing.
-- ============================================================
do
  local writes
  local function watch()
    writes = {}
    local s1, s2 = scrye.shared.set, scrye.store.set
    scrye.shared.set = function(k, v) writes[k] = (writes[k] or 0) + 1 ; return s1(k, v) end
    scrye.store.set = function(k, v) writes[k] = (writes[k] or 0) + 1 ; return s2(k, v) end
  end
  local function n(k) return writes[k] or 0 end
  local function half_minute() for _ = 1, 30 do tick() end end

  fresh_client() ; watch() ; load_plugin()
  room(F1) ; room(F2) ; room(F3)
  half_minute()
  check(n("graph") == 1, "three rooms the graph did not have: written once, at the half-minute (" .. n("graph") .. ")")
  check(not shared["graph"]:find('"last"', 1, true), "the visit stamp is not saved: it is this session's clock, and load() never read it")
  local g = decode(shared["graph"])
  check(#g.rooms == 3 and shared["graph"]:find('"Fence"', 1, true) ~= nil, "(the rooms themselves are: " .. #g.rooms .. ")")
  local log0 = n("killlog")

  -- two minutes of walking rooms it has: nothing new, nothing written
  for _ = 1, 4 do
    room(F2) ; room(F1) ; room(F2) ; room(F3)
    half_minute()
  end
  check(n("graph") == 1, "two minutes of walking rooms the graph has: it is not written again (" .. n("graph") .. ")")
  check(n("killlog") == log0, "...nor is the kill log, with nothing killed (" .. n("killlog") - log0 .. ")")
  -- a setting changed saves the settings - and still neither of the big ones
  local pace0 = n("pace")
  farm("pace 3")
  check(n("pace") == pace0 + 1 and n("graph") == 1 and n("killlog") == log0, "a setting saved does not carry the graph or the log along ("
        .. n("graph") .. ", " .. n("killlog") - log0 .. ")")
  farm("pace 0")

  -- a room that says something new is written
  room('{ "num": 2, "name": "Yard",    "area": "Farmland", "exits": { "w": 1, "e": 3, "s": 5 } }')
  half_minute()
  check(n("graph") == 2 and shared["graph"]:find('"s":5', 1, true) ~= nil, "a room with a new exit: written at the next half-minute (" .. n("graph") .. ")")
  room('{ "num": 2, "name": "The yard", "area": "Farmland", "exits": { "w": 1, "e": 3, "s": 5 } }')
  half_minute()
  check(n("graph") == 3 and shared["graph"]:find("The yard", 1, true) ~= nil, "...a new name too")
  room('{ "num": 2, "name": "The yard", "area": "Farmland", "exits": { "w": 1, "e": 3 } }')
  half_minute()
  check(n("graph") == 4 and not shared["graph"]:find('"s":5', 1, true), "...and an exit the room no longer lists")
  room('{ "num": 2, "name": "The yard", "area": "Farm", "exits": { "w": 1, "e": 3 } }')
  half_minute()
  check(n("graph") == 5, "...and a changed area")
  -- the mapper's shifting mark, on and off, is the graph's business
  emit("map.room", '{ "num": 3, "name": "Fence", "area": "Farmland", "exits": { "w": 2, "e": 4, "n": 9 }, "shift": { "n": true } }', "3s-map-gmcp")
  half_minute()
  -- (1.16.0) ...which is also the map plugin speaking for the first time: from here the
  -- map is its to keep, and the Farmer's saved copy is replaced by a note saying so
  local HANDED = '{"rooms":[],"by":"3s-map-gmcp"}'
  check(n("graph") == 6 and shared["graph"] == HANDED, "the map plugin heard: the saved copy is handed over, in one write (" .. n("graph") .. ")")
  emit("map.room", '{ "num": 3, "name": "Fence", "area": "Farm", "exits": { "w": 2, "e": 4, "n": 9, "u": 12 } }', "3s-map-gmcp")
  half_minute()
  check(n("graph") == 6 and shared["graph"] == HANDED, "...and a room that changes after that is the mapper's to write, not ours")
  clear()
  emit("map.area.rooms", encode({ area = "Farm", rooms = { { num = 6, name = "Shed", area = "Farm", exits = { n = 2 } } } }), "3s-map-gmcp")
  half_minute()
  check(n("graph") == 6 and said("1 adopted"), "a room adopted from the mapper is in hand, and not written either")

  -- a kill is written to the log, and only then
  xp(1000, 0, 0)
  room(F1)
  combat('{ "target": "you", "rounds": 1, "attacker": "A small cur", "attacker_hp": 90 }')
  fire_trigger("dealt the killing blow", "You", "the small cur")
  fire_timers()
  half_minute()
  check(n("killlog") == log0 + 1 and (store["killlog"] or ""):find("mall cur", 1, true) ~= nil, "a kill is written to the log at the next half-minute (" .. n("killlog") - log0 .. ")")
  room(F2) ; half_minute() ; room(F1) ; half_minute()
  check(n("killlog") == log0 + 1, "...and not again until the next one")

  -- what was saved is what a new session loads
  fresh_client(true) ; watch() ; load_plugin()
  emit("map.room", F1, "3s-map-gmcp")
  half_minute()
  check(n("graph") == 0 and n("killlog") == 0, "a fresh session with the map plugin there writes neither: the copy is already handed over (" .. n("graph") .. ", " .. n("killlog") .. ")")
  farm("pace 3")
  check(n("graph") == 0 and n("killlog") == 0, "...nor when a setting is saved: what it loaded is what the store holds")
  farm("pace 0")

  -- an exit a refusal took away, and a wiped graph, are written
  fresh_client() ; watch() ; load_plugin()
  explore()
  half_minute()                          -- (the explored rooms are written: nothing is owed)
  farm("start") ; fire_timers()
  room(F2) ; fire_timers()               -- the step west toward the Barn goes out...
  local before = n("graph")
  clear()
  fire_trigger("You cannot go")          -- ...and is refused: the edge is dropped
  check(said("edge dropped"), "(a refused step)")
  farm("stop")
  half_minute()
  check(n("graph") == before + 1, "an exit dropped after a refusal is written (" .. n("graph") - before .. ")")
  do
    local yard
    for _, r in ipairs(decode(shared["graph"]).rooms) do if r.num == 2 then yard = r end end
    check(yard and yard.exits.w == nil and yard.exits.e == 3, "...the room saved without it")
  end
  before = n("graph")
  farm("wipe yes")
  check(n("graph") == before + 1 and #decode(shared["graph"]).rooms == 0, "'farm wipe yes' writes the empty graph at once")
end

-- ============================================================
-- 1.16.0: ONE MAP. With the map plugin there, the Farmer keeps no saved map of its own: G
-- is the session's working copy, filled by the mapper and by walking. Without it, nothing
-- changes.
-- ============================================================
do
  local HANDED = '{"rooms":[],"by":"3s-map-gmcp"}'
  local function asked_for()
    local out = {}
    for _, e in ipairs(emitted) do
      if e.ev == "map.query.area" then out[#out + 1] = (decode(e.data) or {}).area end
    end
    return table.concat(out, ", ")
  end
  local function in_hand()
    clear() ; farm("status")
    for _, l in ipairs(printed) do
      local n = l:match("graph: (%d+) room")
      if n then return tonumber(n), l end
    end
    return -1, ""
  end

  -- a session with no map plugin learns by walking and saves what it learned, as ever
  fresh_client() ; load_plugin()
  room(F1) ; room(F2) ; room(F3)
  for _ = 1, 30 do tick() end
  check(#decode(shared["graph"]).rooms == 3, "(no map plugin: three rooms walked, three saved)")
  local n0, line0 = in_hand()
  check(n0 == 3 and line0:find("stood in, across all areas", 1, true) ~= nil, "(...and the status line counts them as its own)")

  -- the next session has the map plugin: the first thing it says ends the saved copy
  fresh_client(true) ; load_plugin()
  check(in_hand() == 3, "(the saved copy is read in at load, as it always was)")
  clear() ; emitted = {}
  emit("map.room", F2, "3s-map-gmcp")
  check(said("the map plugin is here: the Farmer reads its rooms from it now, and its own saved copy (3 rooms) is dropped"),
        "the map plugin's first word: the Farmer's saved copy is dropped, and it says so once")
  check(shared["graph"] == HANDED, "...out of the store")
  local n1, line1 = in_hand()
  check(n1 == 1 and line1:find("the map plugin keeps the map", 1, true) ~= nil, "...and out of memory: one room in hand, the one we stand in (" .. line1 .. ")")
  clear()
  emit("map.room", F3, "3s-map-gmcp")
  check(not said("the map plugin is here"), "...said once, not on every room")

  -- an area is asked for the first time we stand in it - a moment later, quietly, once
  check(asked_for() == "", "(nothing is asked from inside the room's own arrival)")
  fire_timers()
  check(asked_for() == "Farmland", "the area under foot is asked of the mapper, once (" .. asked_for() .. ")")
  clear()
  emit("map.area.rooms", encode({ area = "Farmland", rooms = {
    { num = 1, name = "Barn", area = "Farmland", exits = { e = 2 } },
    { num = 2, name = "Yard", area = "Farmland", exits = { w = 1, e = 3 } },
    { num = 3, name = "Fence", area = "Farmland", exits = { w = 2, e = 4, n = 9 } },
    { num = 9, name = "Loft", area = "Farmland", exits = { s = 3 } } } }), "3s-map-gmcp")
  check(in_hand() == 4, "its answer is the area in hand: every room the mapper has there")
  emitted = {}
  emit("map.room", F2, "3s-map-gmcp") ; emit("map.room", F1, "3s-map-gmcp") ; fire_timers()
  check(asked_for() == "", "the same area is not asked for again as you walk it")
  emit("map.room", W4, "3s-map-gmcp") ; fire_timers()
  check(asked_for() == "Woods", "another area is (" .. asked_for() .. ")")
  emitted = {}
  emit("map.room", U0, "3s-map-gmcp") ; fire_timers()
  check(asked_for() == "", "the connective realm, which is no one place, is not")
  -- an answer nobody typed for says nothing; one a command asked for still does
  fresh_client() ; load_plugin()
  emit("map.room", F1, "3s-map-gmcp")
  clear()
  local answer = encode({ area = "Farmland", rooms = { { num = 2, name = "Yard", area = "Farmland", exits = { w = 1 } } } })
  -- (the harness has no mapper to answer the timer's question in the same breath, so the
  --  quiet answer is delivered the way the mapper would: while the question is being asked)
  local real_emit = scrye.emit
  scrye.emit = function(ev, data)
    real_emit(ev, data)
    if ev == "map.query.area" then emit("map.area.rooms", answer, "3s-map-gmcp") end
  end
  fire_timers()
  check(not said("the mapper offered") and in_hand() == 2, "the answer to its own quiet question adopts the rooms and says nothing")
  clear() ; farm("area")
  check(said("the mapper offered 1 room(s) for this area"), "...the answer to 'farm area' still reports")
  scrye.emit = real_emit

  -- nothing saved to drop: nothing is dropped, and nothing is said
  fresh_client() ; load_plugin()
  room(F1)                                 -- (the room's own GMCP reaches the Farmer first)
  clear()
  emit("map.room", F1, "3s-map-gmcp")
  check(not said("is dropped") and in_hand() == 1, "with no saved copy the map plugin's first word drops nothing")
  -- no map plugin, no questions
  fresh_client() ; load_plugin()
  emitted = {}
  room(F1) ; room(F2) ; fire_timers()
  check(asked_for() == "", "with no map plugin heard, nobody is asked anything")
  -- an area already handed over (a start, 'farm area') is not asked for again on foot
  fresh_client() ; load_plugin()
  emit("map.area.rooms", encode({ area = "Farmland", rooms = { { num = 2, name = "Yard", area = "Farmland", exits = { w = 1 } } } }), "3s-map-gmcp")
  emitted = {}
  emit("map.room", F1, "3s-map-gmcp") ; fire_timers()
  check(asked_for() == "", "an area the mapper has already handed over is not asked for again")

  -- a patrol already running on the saved copy keeps it for the session: nothing is pulled
  -- out from under a walk
  fresh_client() ; load_plugin()
  explore()
  for _ = 1, 30 do tick() end
  fresh_client(true) ; load_plugin()
  room(F3)
  farm("start") ; fire_timers()
  local before = in_hand()
  clear()
  emit("map.room", F2, "3s-map-gmcp")
  check(not said("is dropped") and in_hand() == before and before >= 3, "a patrol running when the map plugin first speaks keeps the rooms it is walking (" .. before .. ")")
  check(shared["graph"] == HANDED, "...the saved copy goes all the same")
  farm("stop")

  -- an old private copy (from before the shared store) is not brought back to life
  fresh_client() ; load_plugin()
  emit("map.room", F1, "3s-map-gmcp")
  store["graph"] = '{ "rooms": [ { "num": 50, "name": "Old", "area": "Attic", "exits": {} } ] }'
  fresh_client(true) ; load_plugin()
  check(in_hand() == 0 and shared["graph"] == HANDED, "a pre-shared private copy is not migrated back over the handed-over one")

  -- and without the map plugin a later session learns and saves again, as before
  room(F1) ; room(F2)
  for _ = 1, 30 do tick() end
  check(#decode(shared["graph"]).rooms == 2, "with the map plugin gone, the Farmer keeps its own graph again")
end

-- ============================================================
-- 90. A stranger nobody lists (1.17.0). An invisible player is in neither Room.Contents nor
--     the room as printed; the map still draws 'p' on their room, and what they brought
--     ("... under the control of <Name>") is still listed. Either parks the fists.
-- ============================================================
do
  local MOB = '{ "entry": 1, "full": 1, "items": [ { "type": "monster", "count": 1, "name": "Small cur" } ] }'
  local function fresh()
    fresh_client() ; load_plugin()
    explore()                                 -- ends on 3 (Fence); 2 is the Yard, west
  end
  -- walked there by hand, the patrol started in the room: what the arrival knew is what counts
  local function go(json) room(json) ; farm("start") ; sent = {} ; clear() end

  -- the grid shows a player in the Yard; we walk in; the room lists a mob and nobody
  fresh()
  losmap({ "O-p-@" })
  go(F2) ; contents(MOB) ; prompt()
  check(no_kill(), "a 'p' on the map, then standing there with no player listed: hands off")
  check(said("the map showed a player here that the room does not list - leaving the room's mobs alone"),
        "... and it says why")
  check((state["plugin.3s-farmer.counters"] or ""):find("Waiting\tthe map showed a player here", 1, true) ~= nil
        or not (state["plugin.3s-farmer.counters"] or ""):find("Waiting", 1, true),
        "... the Waiting row, when drawn, names the unseen player")

  -- no 'p' on the map: the same room is fought as ever
  fresh()
  losmap({ "O-m-@" })
  go(F2) ; contents(MOB) ; prompt()
  check(not no_kill(), "no 'p' on the map: the mob is fought")

  -- the 'p' was on ANOTHER room (the Barn, two west): the Yard is fought
  fresh()
  losmap({ "p-O-@" })
  go(F2) ; contents(MOB) ; prompt()
  check(not no_kill(), "a 'p' two rooms off does not park the room between")

  -- the 'p' was a party member, listed on arrival: company, not a stranger
  fresh()
  farm("party bob") ; sent = {}
  losmap({ "O-p-@" })
  go(F2)
  contents('{ "entry": 1, "full": 1, "items": [ { "type": "player", "count": 1, "name": "Bob the brave" }, { "type": "monster", "count": 1, "name": "Small cur" } ] }')
  prompt()
  check(not no_kill(), "the 'p' was party, and is listed: the mob is fought")

  -- a later look that shows the room WITHOUT its 'p' takes the sighting back
  fresh()
  losmap({ "O-p-@" })
  losmap({ "O-O-@" })
  go(F2) ; contents(MOB) ; prompt()
  check(not no_kill(), "the newest map no longer shows the player: fought")

  -- the sighting goes stale: 2 minutes on, it is not a reason any more
  fresh()
  losmap({ "O-p-@" })
  for _ = 1, 120 do tick() end
  go(F2) ; contents(MOB) ; prompt()
  check(not no_kill(), "a sighting two minutes old does not park the room")

  -- the next room is judged afresh
  fresh()
  losmap({ "O-p-@" })
  go(F2) ; contents(MOB) ; prompt()
  farm("stop") ; go(F1) ; contents(MOB .. " ") ; prompt()
  check(not no_kill(), "walking on from the unseen player's room: the next room is fought")

  -- an always-mob is fought regardless, exactly as with a stranger in plain view
  fresh()
  farm("always cur") ; sent = {}
  losmap({ "O-p-@" })
  go(F2) ; contents(MOB) ; prompt()
  check(not no_kill(), "an always-mob is fought with an unseen player there too")

  -- somebody's creature. Until your own name is known the rule is off...
  local PET = '{ "entry": 1, "full": 1, "items": [ { "type": "monster", "count": 1, "name": "A grimare under the control of Tmx" }, { "type": "monster", "count": 1, "name": "Small cur" } ] }'
  fresh()
  farm("exclude grimare") ; sent = {}
  go(F2) ; contents(PET) ; prompt()
  check(not no_kill(), "a creature, your own name not yet known: no rule (it could be yours)")
  -- ... with it known, a stranger's creature means its master is here
  store["me"] = "Duffman"
  fresh_client(true) ; load_plugin()
  explore() ; farm("exclude grimare")
  go(F2) ; contents(PET) ; prompt()
  check(no_kill() and said("Tmx is here unseen (their creature is) - leaving the room's mobs alone"),
        "a stranger's creature in the room: hands off, and it names them")
  -- your own creature is not a stranger's
  store["me"] = "Tmx"
  fresh_client(true) ; load_plugin()
  explore() ; farm("exclude grimare")
  go(F2) ; contents(PET) ; prompt()
  check(not no_kill(), "your own creature: fought as ever")
  -- a party member's creature is company
  store["me"] = "Duffman"
  fresh_client(true) ; load_plugin()
  explore() ; farm("party tmx")
  go(F2) ; contents(PET) ; prompt()
  check(not no_kill(), "a party member's creature: fought as ever")
  -- and the creature's room is forgotten on the next page-one roster
  store["me"] = "Duffman"
  fresh_client(true) ; load_plugin()
  explore() ; farm("party -tmx")
  go(F2) ; contents(PET) ; prompt()
  check(no_kill(), "(Tmx a stranger again: parked)")
  fresh_client(true) ; load_plugin()
  explore()
  go(F2) ; contents(PET) ; contents(MOB) ; prompt()     -- (before the prompt: a parked patrol has stepped on)
  check(not no_kill(), "the creature gone from the roster: the mob is fought")
  store["me"] = nil
end

-- NN. The corpse goes to 3S Corpses FIRST, straight after the kill - the loot stays on the
--     ground when the corpse is dealt with - and the breath, the after-kill commands and the
--     hunt follow its `corpse.done`. With no such plugin (nobody answers `corpse.busy`)
--     nothing waits.
do
  local plain
  local function a_kill(answering)
    fresh_client() ; load_plugin()
    explore()
    farm("after get all from corpse")
    farm("start")
    contents(BLOB)
    sent = {} ; prompt()
    plain = scrye.emit
    if answering then
      scrye.emit = function(ev, data)
        plain(ev, data)
        if ev == "corpse.kill" then emit("corpse.busy", "{}", "3s-corpses") end
      end
    end
    sent = {} ; emitted = {}
    state["enemy.name"] = "abhorrence"
    fire_trigger("dealt the killing blow", "You", "You")
    state["enemy.name"] = nil
    contents(EMPTY)
  end
  local function asked()
    local n = 0
    for _, e in ipairs(emitted) do if e.ev == "corpse.kill" then n = n + 1 end end
    return n
  end
  local function looted() for _, c in ipairs(sent) do if c == "get all from corpse" then return true end end return false end
  local function moved() return looted() and #sent > 1 end   -- anything after the looting command is the hunt going on
  -- nobody answers
  a_kill(false)
  check(asked() == 1 and not looted(), "corpse: 3S Corpses is told at the kill, before any looting")
  fire_timers()                                      -- the breath
  check(looted(), "corpse: no answer, no wait - the breath runs and the after-kill command goes out")
  fire_timers()
  check(moved(), "corpse: and the hunt goes on (" .. table.concat(sent, "|") .. ")")
  -- 3S Corpses answers: busy at once, done later
  a_kill(true)
  check(asked() == 1, "corpse: asked")
  fire_timers() ; fire_timers() ; tick() ; fire_timers()
  check(not looted() and #sent == 0, "corpse: busy - no looting, no move, while the corpse is worked (" .. table.concat(sent, "|") .. ")")
  emit("corpse.done", '{ "did": "wrap" }', "3s-corpses")
  fire_timers()                                      -- the poll sees it: the breath starts
  check(not looted(), "corpse: done - the breath comes first")
  fire_timers()                                      -- the breath ends
  check(sent[1] == "get all from corpse", "corpse: then the after-kill command, for the loot left on the ground")
  fire_timers()
  check(moved() and asked() == 1, "corpse: then the hunt goes on, asked once for the one kill (" .. table.concat(sent, "|") .. ")")
  -- 3S Loot (1.21.0): asked once the corpse is done with, and waited for the same way
  local order = {}
  a_kill(true)
  do
    local bury, corpse
    for i, e in ipairs(emitted) do if e.ev == "merc.bury" then bury = i elseif e.ev == "corpse.kill" then corpse = corpse or i end end
    check(bury and corpse and bury < corpse, "merc: the mercenary is asked before the corpse is handed over")
  end
  local answer = scrye.emit
  scrye.emit = function(ev, data)
    answer(ev, data) ; order[#order + 1] = ev
    if ev == "loot.kill" then emit("loot.busy", "{}", "3s-loot") end
  end
  emit("corpse.done", "{}", "3s-corpses")
  fire_timers() ; fire_timers()
  check(order[1] == "loot.kill" and not looted() and #sent == 0, "loot: asked after the corpse, and waited for (" .. table.concat(order, "|") .. ")")
  emit("loot.done", "{}", "3s-loot")
  fire_timers() ; fire_timers()
  check(looted(), "loot: then the breath and the after-kill commands")
  -- a plugin that never says done cannot stop the run
  a_kill(true)
  for _ = 1, 5 do tick() ; fire_timers() end
  check(not looted(), "corpse: five seconds without an answer is still a wait")
  for _ = 1, 9 do tick() ; fire_timers() end
  fire_timers() ; fire_timers()
  check(moved(), "corpse: after twelve seconds the run goes on regardless (" .. table.concat(sent, "|") .. ")")
  -- stopped: nothing is asked
  fresh_client() ; load_plugin()
  explore()
  farm("start")
  contents(BLOB)
  prompt()
  farm("stop")
  emitted = {}
  state["enemy.name"] = "abhorrence"
  fire_trigger("dealt the killing blow", "You", "You")
  state["enemy.name"] = nil
  fire_timers()
  check(asked() == 0, "corpse: a stopped farmer hands nothing over")
end

-- ============================================================
-- THE DRAWN PANEL (plugin API 1.26, 21 Dec). On a host with the drawn widgets the same
-- panel is re-dressed: no tables, the same callbacks, the rows under r.*. Everything above
-- ran as an older host (no scrye.api) and saw the plain panel - which is the first check.
do
  local R = "plugin.3s-farmer.r."
  local function kinds()
    local n = {}
    for _, w in ipairs(pw()) do n[w.type] = (n[w.type] or 0) + 1 end
    return n
  end
  local function bound(key, tab)
    for ti, t in ipairs(panel.tabs) do
      if not tab or tab == ti then
        for _, w in ipairs(t.widgets) do if w.bind == R .. key and w.type ~= "section" and w.type ~= "text" then return w end end
      end
    end
  end
  local function rows(key)
    local t = {}
    for l in ((state[R .. key] or "") .. "\n"):gmatch("([^\n]*)\n") do if l ~= "" then t[#t + 1] = l end end
    return t
  end
  local old = kinds()
  check((old.table or 0) > 5 and not old.entries and not old.stats and not old.section and state[R .. "status"] == nil,
        "drawn: a host older than 1.26 keeps the plain panel and no r.* row is written")

  HOST_API = "1.26"
  fresh_client() ; load_plugin()
  local k = kinds()
  check(not k.table and not k.list and (k.entries or 0) >= 12 and k.stats == 1 and (k.section or 0) >= 12,
        "drawn: on 1.26 every table and list is a drawn widget (" .. tostring(k.table) .. "/" .. tostring(k.entries) .. "/" .. tostring(k.section) .. ")")
  check(#panel.tabs == 3 and panel.tabs[1].title == "Patrol" and panel.tabs[2].title == "Mobs" and panel.tabs[3].title == "Settings",
        "drawn: the same three tabs")
  local inputs, buttons = 0, 0
  for _, w in ipairs(pw()) do
    if w.type == "input" then inputs = inputs + 1 elseif w.type == "buttonrow" or w.type == "button" then buttons = buttons + 1 end
  end
  HOST_API = nil ; fresh_client() ; load_plugin()
  local oi, ob = 0, 0
  for _, w in ipairs(pw()) do
    if w.type == "input" then oi = oi + 1 elseif w.type == "buttonrow" or w.type == "button" then ob = ob + 1 end
  end
  check(inputs == oi and buttons == ob and oi > 5, "drawn: no input and no button is lost in the re-dressing (" .. inputs .. "/" .. oi .. ", " .. buttons .. "/" .. ob .. ")")

  HOST_API = "1.26"
  fresh_client() ; load_plugin()
  check(state[R .. "status"] == "Off\t\toff\tdim", "drawn: before any room the heading says Off, badge off (" .. tostring(state[R .. "status"]) .. ")")
  check(state[R .. "target"] == "" , "drawn: no target card while nothing is hunted")
  -- empty lists: no row to click, the plain panel's sentence as a dim hint under them
  check(state[R .. "neverlist"] == "" and (state[R .. "neverlist_hint"] or ""):find("^@{dim}nothing %- click a mob's row") ~= nil,
        "drawn: an empty list has no rows, its sentence is the hint (" .. tostring(state[R .. "neverlist_hint"]) .. ")")
  check(state[R .. "rules"] == "" and (state[R .. "rules_hint"] or ""):find("right%-click a room on the map") ~= nil,
        "drawn: the room rules too, though their plain row ends in a tab")
  check(state[R .. "neverlist_tip"] == "click to allow" and state[R .. "partylist_tip"] == "click to drop",
        "drawn: the old column header's bracket is the heading's note")
  local sec
  for _, w in ipairs(panel.tabs[2].widgets) do if w.type == "section" and w.bind == R .. "neverlist_tip" then sec = w end end
  check(sec and sec.text == "Never attacked anywhere", "drawn: ...and the rest of it the heading (" .. tostring(sec and sec.text) .. ")")

  explore()
  check((state[R .. "status"] or ""):find("\toff\tdim$") ~= nil and (state[R .. "status"] or ""):find("^Off") == nil
        and (state[R .. "status"] or ""):find("#%d+") ~= nil,
        "drawn: standing in a mapped room the heading is the room, its number and area under it (" .. tostring(state[R .. "status"]) .. ")")
  farm("start")
  check((state[R .. "status"] or ""):find("^Patrolling ") ~= nil and (state[R .. "status"] or ""):find("\tpatrolling\tsuccess$") ~= nil,
        "drawn: started, it says Patrolling <area> with a green badge (" .. tostring(state[R .. "status"]) .. ")")
  contents('{ "full": 1, "items": [ { "name": "Blob-like abhorrence", "type": "monster" }, { "name": "Blob-like abhorrence", "type": "monster" }, { "name": "A gnome@work", "type": "monster" } ] }')
  prompt()
  local ro, plain = rows("roster"), {}
  for l in ((state["plugin.3s-farmer.roster"] or "") .. "\n"):gmatch("([^\n]*)\n") do if l ~= "" then plain[#plain + 1] = l end end
  check(#ro == #plain and #ro >= 2, "drawn: the roster has a row for each plain one, so an index means the same mob (" .. #ro .. "/" .. #plain .. ")")
  local blob, gnome
  for _, l in ipairs(ro) do
    if l:find("^Blob%-like abhorrence\t") then blob = l end
    if l:find("gnome", 1, true) then gnome = l end
  end
  check(blob and blob:find("^Blob%-like abhorrence\tx 2\t") ~= nil, "drawn: two of a mob read 'x 2' as the row's note (" .. tostring(blob) .. ")")
  check(blob and (blob:find("\tfighting\terror$") or blob:find("\tnext\tsuccess$")) ~= nil, "drawn: the verdict is the badge, in its colour (" .. tostring(blob) .. ")")
  check(gnome and gnome:find("gnome@@work\t\t", 1, true) ~= nil, "drawn: an @ in a mob's name is doubled, and one of a kind has no count (" .. tostring(gnome) .. ")")
  check((state[R .. "target"] or ""):find("\t\tfighting\terror\terror$") ~= nil and (state[R .. "status"] or ""):find("\tfighting\terror$") ~= nil,
        "drawn: hunting, the target is a red card and the badge says fighting (" .. tostring(state[R .. "target"]) .. ")")
  -- the callbacks went with the widget: the roster's click and menu, by index
  local rw = bound("roster", 1)
  check(rw and rw.type == "entries" and rw.style == "compact" and type(rw.onRowClick) == "function" and type(rw.onRowMenu) == "function",
        "drawn: the roster list carries the table's click and menu callbacks")
  local menu = rw.onRowMenu("anything", 1)
  check(type(menu) == "table" and #menu > 0, "drawn: a right-click on roster row 1 still answers with a menu")

  -- tiles and facts
  local tiles = rows("tiles")
  check(#tiles == 4 and tiles[1]:find("^Session\t") and tiles[2]:find("^Rooms\t%d") and tiles[3] == "Kills\t0" and tiles[4]:find("^Kills/h\t"),
        "drawn: Session, Rooms, Kills and Kills/h are the four tiles (" .. table.concat(tiles, "|") .. ")")
  for _, l in ipairs(rows("facts")) do
    check(not l:find("\t%-$"), "drawn: a counter with nothing to say is left off the list (" .. l .. ")")
  end
  check(bound("tiles", 1) and bound("tiles", 1).type == "stats" and bound("facts", 1).type == "entries", "drawn: tiles are stats, the rest a list")

  -- a list with entries: rows are the names, the hint goes, the click still removes
  farm("stop")
  farm("never gnome")
  local nv = rows("neverlist")
  check(#nv == 1 and nv[1] == NV_of()[1] and state[R .. "neverlist_hint"] == "", "drawn: a never-attack entry is a row and the hint is gone (" .. table.concat(nv, "|") .. ")")
  local nw = bound("neverlist", 2)
  check(nw and nw.type == "entries" and type(nw.onRowClick) == "function", "drawn: the never list is clickable")
  nw.onRowClick(nv[1], 1)
  check(#rows("neverlist") == 0 and #NV_of() == 0 and (state[R .. "neverlist_hint"] or "") ~= "", "drawn: a click on the row allows the mob again, and the hint is back")

  -- the kill log
  check(state[R .. "killlog"] == "" and (state[R .. "killlog_hint"] or ""):find("no kills") ~= nil, "drawn: an empty kill log is a hint, not a row (" .. tostring(state[R .. "killlog_hint"]) .. ")")
  check(state[R .. "klview"] == "this session" or state[R .. "klview"] == "all time", "drawn: the Kill log heading says which view (" .. tostring(state[R .. "klview"]) .. ")")
  fire_trigger("dealt the killing blow", "You", "a small cur")
  tick() ; tick()
  fire_trigger("dealt the killing blow", "You", "a small cur")
  local kl = rows("killlog")
  check(#kl >= 1 and state[R .. "killlog_hint"] == "", "drawn: with a kill the log has rows and no hint")
  local cur
  for _, l in ipairs(kl) do if l:find("^Small cur\t") then cur = l end end
  check(cur and cur:find("\t2$") ~= nil and not cur:find("\t%-\t") and not cur:find("^Small cur\t%-"),
        "drawn: the kills are the figure at the right, and a missing average is not a dash in the note (" .. tostring(cur) .. ")")
  check(cur and select(2, cur:gsub("\t", "")) == 2, "drawn: a log row is mob, note, kills - three fields, the note there even when empty (" .. tostring(cur) .. ")")
  local plain_kl = state["plugin.3s-farmer.killlog"] or ""
  local xp = plain_kl:match("Small cur\t2\t[^\t]*\t([^\t\n]*)")
  check(xp == "-" or xp == "" or (cur and cur:find(xp .. " xp", 1, true) ~= nil), "drawn: what the last one paid reads '<n> xp' (" .. tostring(cur) .. ")")
  HOST_API = nil
end

-- A MOB THAT CAME TO US (28 Dec 2026). The room is listed only on the way in, so a mob that
-- wanders in later is known only by attacking: between hunts that fight becomes the hunt.
do
  local function foe(name, hp, r) combat('{ "attacker": "' .. name .. '", "attacker_hp": ' .. (hp or 90) .. ', "rounds": ' .. (r or 1) .. ', "target": "you" }') end
  local function over() combat('{ "attacker": "", "attacker_hp": 0, "rounds": 0 }') end
  local function count(cmd) local n = 0 ; for _, c in ipairs(sent) do if c == cmd then n = n + 1 end end ; return n end
  local function kills() return tonumber((state["plugin.3s-farmer.counters"] or ""):match("Kills\t(%d+)")) end
  local function logged(name) return (state["plugin.3s-farmer.killlog"] or ""):find(name .. "\t1\t", 1, true) ~= nil end
  local function begin()
    fresh_client() ; load_plugin() ; explore()
    farm("after get all from corpse")
    farm("start") ; contents(EMPTY) ; sent = {}
  end

  begin()
  foe("a grey wolf", 99, 0) ; foe("a grey wolf", 40, 3)
  check(said("attacked by a grey wolf") and not said("patrol waiting"), "came to us: the attacker is taken on")
  check(#sent == 0, "came to us: no 'kill' and no step goes out, the fight is already on")
  fire_trigger("dealt the killing blow", "You", "a grey wolf") ; over()
  fire_timers() ; fire_timers()
  check(count("get all from corpse") == 1, "came to us: its corpse is looted, once")
  check(kills() == 1, "came to us: it counts as the patrol's kill")
  check(logged("a grey wolf"), "came to us: logged under its own name")
  fire_timers()
  check(#sent >= 2, "came to us: and the patrol walks on")

  begin() ; farm("exclude grey wolf") ; sent = {}
  foe("a grey wolf")
  check(not said("attacked by") and said("patrol waiting"), "came to us: an excluded mob is only waited out")
  fire_trigger("dealt the killing blow", "You", "a grey wolf") ; over() ; fire_timers()
  check(count("get all from corpse") == 0 and kills() == 0, "came to us: ...not looted, not the patrol's")

  begin() ; farm("pause") ; clear() ; foe("a grey wolf")
  check(not said("attacked by"), "came to us: a paused patrol takes nothing on")

  begin() ; contents('{ "items": [ { "type": "player", "name": "Bob", "count": 1 } ] }') ; clear() ; foe("a grey wolf")
  check(not said("attacked by"), "came to us: nor one with a stranger who was here first")

  -- it ends with no kill of ours - it fled, or the rounds just stop coming: the patrol walks on
  begin() ; foe("a grey wolf") ; over() ; fire_timers() ; fire_timers()
  check(#sent == 1 and kills() == 0, "came to us: a fight that ends with no kill lets the patrol go")
  begin() ; foe("a grey wolf")
  for _ = 1, 9 do tick() end
  fire_timers() ; fire_timers()
  check(#sent == 1, "came to us: so does one that goes silent")

  -- the step already on its way lands first
  begin() ; fire_timers() ; clear() ; foe("a grey wolf")
  check(not said("attacked by"), "came to us: nothing is taken on with a step in flight")

  -- a pass room is walked through, whatever is in it
  begin() ; farm("room 1 pass") ; farm("room 2 pass") ; farm("room 3 pass") ; clear() ; foe("a grey wolf")
  check(not said("attacked by"), "came to us: nor in a pass room")

  -- joining a hunt: each kill under its own name, and no-loot asks about the one that died
  begin() ; farm("noloot grey wolf")
  contents(CUR) ; prompt() ; sent = {}
  foe("Small cur") ; foe("a grey wolf")
  check(not said("attacked by"), "joined: a hunt already on is left as it is")
  fire_trigger("dealt the killing blow", "You", "a grey wolf")
  fire_timers()
  check(logged("a grey wolf") and not logged("Small cur"), "joined: logged as the wolf, not as the target")
  check(count("get all from corpse") == 0, "joined: the no-loot list is asked about the wolf")
  foe("Small cur", 20, 5)
  fire_trigger("dealt the killing blow", "You", "a small cur") ; contents(EMPTY) ; over()
  fire_timers() ; fire_timers()
  check(logged("Small cur") and kills() == 2, "joined: then the target under its own")
  check(count("get all from corpse") >= 1, "joined: and the target is looted")

  -- the one still fighting is timed from the other's death, not from the hunt's start
  begin() ; contents(CUR) ; prompt() ; foe("Small cur") ; foe("a grey wolf")
  for _ = 1, 5 do tick() end
  fire_trigger("dealt the killing blow", "You", "a grey wolf")
  for _ = 1, 3 do tick() end
  fire_trigger("dealt the killing blow", "You", "a small cur")
  local log = state["plugin.3s-farmer.killlog"] or ""
  check(log:find("a grey wolf\t1\t5s", 1, true) and log:find("Small cur\t1\t3s", 1, true), "joined: each is timed on its own (" .. log .. ")")

  -- a blow worded unlike any name we know is still the target's
  begin() ; contents(CUR) ; prompt() ; foe("Small cur")
  fire_trigger("dealt the killing blow", "You", "the beast")
  check(logged("Small cur"), "joined: an unknown wording is the target")
end

-- SPAWNS (28 Dec 2026): a mob a kill can bring out is on no list, so once the room is clear
-- it is tried by name before the patrol walks on ('farm spawn valkyrie').
do
  local EIN = '{ "items": [ { "type": "monster", "name": "An Einherjer", "count": 1 } ] }'
  local EIN2 = '{ "items": [ { "type": "monster", "name": "An Einherjer", "count": 2 } ] }'
  local function count(cmd) local n = 0 ; for _, c in ipairs(sent) do if c == cmd then n = n + 1 end end ; return n end
  local function gone(w) fire_trigger("There is no", w) end
  local function over() combat('{ "attacker": "", "attacker_hp": 0, "rounds": 0 }') end
  local function foe(name) combat('{ "attacker": "' .. name .. '", "attacker_hp": 80, "rounds": 2 }') end
  local function slay(name) fire_trigger("dealt the killing blow", "You", name) ; over() ; fire_timers() end
  local function moved() for _, c in ipairs(sent) do if not c:find("^kill") and c ~= "get all from corpse" then return true end end return false end
  local function log() return state["plugin.3s-farmer.killlog"] or "" end
  local function begin(what)
    fresh_client() ; load_plugin() ; explore() ; farm("start")
    farm("spawn " .. (what or "Valkyrie")) ; sent = {}
  end

  begin()
  check(state["plugin.3s-farmer.spawnlist"] == "valkyrie", "spawn: on the Mobs tab")
  contents(EMPTY) ; prompt() ; fire_timers()
  check(count("kill valkyrie") == 0 and moved(), "spawn: not tried in a room nothing died in")

  begin() ; contents(EIN2) ; prompt() ; slay("An Einherjer")
  check(count("kill einherjer") == 2 and count("kill valkyrie") == 0, "spawn: the rest of the room first")
  slay("An Einherjer")
  check(count("kill valkyrie") == 1 and not moved(), "spawn: the room clear, it is tried before any step")
  gone("valkyrie") ; fire_timers()
  check(count("kill valkyrie") == 1 and moved(), "spawn: not there - tried once, and on")

  begin() ; farm("after get all from corpse") ; contents(EIN) ; prompt() ; slay("An Einherjer")
  foe("a Valkyrie of Odin") ; fire_timers()
  check(not moved() and (state["plugin.3s-farmer.target"] or ""):find("Valkyrie of Odin", 1, true) ~= nil, "spawn: there - it is fought, and the panel names it (" .. tostring(state["plugin.3s-farmer.target"]) .. ")")
  slay("a Valkyrie of Odin")
  check(log():find("a Valkyrie of Odin\t1\t", 1, true) and count("get all from corpse") == 2, "spawn: logged by its full name, looted (" .. log() .. ")")
  check(count("kill valkyrie") == 2, "spawn: its own kill asks again")
  gone("valkyrie") ; fire_timers()
  check(moved(), "spawn: then on")

  -- killed before Char.Combat named it: the blow's name, not the word typed
  begin() ; contents(EIN) ; prompt() ; slay("An Einherjer") ; slay("the Valkyrie")
  check(log():find("Valkyrie\t1\t", 1, true) and not log():find("valkyrie\t", 1, true), "spawn: named by the blow (" .. log() .. ")")

  -- the fight ends with no kill: asked for once more, then let go
  begin() ; contents(EIN) ; prompt() ; slay("An Einherjer") ; foe("a Valkyrie") ; over() ; fire_timers()
  check(count("kill valkyrie") == 2, "spawn: a fight that lapsed is taken up again")
  gone("valkyrie") ; fire_timers()
  check(count("kill valkyrie") == 2 and moved(), "spawn: it fled - on")

  -- several, in order; and one nothing answers is given up on
  begin() ; farm("spawn raven") ; contents(EIN) ; prompt() ; slay("An Einherjer") ; gone("valkyrie")
  check(sent[#sent] == "kill raven", "spawn: the next on the list is tried")
  for _ = 1, 12 do tick() end
  fire_timers()
  check(moved(), "spawn: a try nothing answers does not hold the patrol")

  -- what must not be attacked is not tried
  begin() ; farm("never valkyrie") ; contents(EIN) ; prompt() ; slay("An Einherjer") ; fire_timers()
  check(count("kill valkyrie") == 0 and moved(), "spawn: a never-listed one is not tried")

  -- the box, the bad word, the drop, the other area, the reload
  begin() ; clear() ; farm("spawn valkyrie; quit")
  check(said("the word you would kill it by") and state["plugin.3s-farmer.spawnlist"] == "valkyrie", "spawn: only a name is taken")
  farm("spawn valkyrie") ; check(said("already tried"), "spawn: once is enough")
  farm("stop") ; room(W4)
  check(state["plugin.3s-farmer.spawnlist"]:find("none in Woods", 1, true) ~= nil, "spawn: per area")
  disconnect() ; fresh_client(true) ; load_plugin() ; room(F3)
  check(state["plugin.3s-farmer.spawnlist"] == "valkyrie", "spawn: survives a reload")
  farm("spawn -valkyrie")
  check(state["plugin.3s-farmer.spawnlist"]:find("none in Farmland", 1, true) ~= nil, "spawn: dropped")
end

-- STEADY (29 Dec 2026, Joakim: "a bit jerky when it changes mobs"). On a host that draws, a
-- patrol going from fight to fight changes words on the Patrol tab, never its layout: no
-- rebuild of the panel, and nothing above the roster gains or loses a line.
do
  local R = "plugin.3s-farmer.r."
  local EIN2 = '{ "items": [ { "type": "monster", "name": "An Einherjer", "count": 2 }, { "type": "monster", "name": "A gnome", "count": 1 } ] }'
  local function lines(key) local n = 0 ; for l in (state[R .. key] or ""):gmatch("[^\n]+") do if l then n = n + 1 end end return n end
  local function at(key)
    for i, w in ipairs(panel.tabs[1].widgets) do if w.bind == R .. key and w.type ~= "section" then return i end end
  end
  HOST_API = "1.26"
  fresh_client() ; load_plugin() ; explore()
  check(at("tiles") < at("facts") and at("facts") < at("target") and at("target") < at("roster") and at("roster") < at("killlog"),
        "steady: Session stands over what changes with every mob")
  farm("start")
  local was, seen, moods = panel, nil, {}
  local function look(what)
    local sub = (state[R .. "status"] or ""):match("^[^\t]*\t([^\t]*)")
    local now_ = table.concat({ sub ~= "" and "sub" or "bare", lines("tiles"), lines("facts"), lines("target") }, "/")
    check(seen == nil or now_ == seen, "steady: the same lines over the roster " .. what .. " (" .. now_ .. ", was " .. tostring(seen) .. ")")
    seen = now_
    check(lines("roster") >= 1, "steady: the roster keeps a line " .. what)
    moods[(state[R .. "status"] or ""):match("([^\t]*)\t[^\t]*$") or "?"] = true
  end
  local function slay(name)
    fire_trigger("dealt the killing blow", "You", name) ; combat('{ "attacker": "", "attacker_hp": 0, "rounds": 0 }')
    look("as " .. name .. " falls") ; fire_timers() ; look("after it")
  end
  look("at the start")
  contents(EMPTY) ; prompt() ; look("in an empty room")
  check(state[R .. "roster"] == "nobody here\t\t\t\tdim" and state[R .. "target"] == "no target\t\t\t\tdim", "steady: empty, it says so")
  local before = #sent
  for _, w in ipairs(panel.tabs[1].widgets) do if w.bind == R .. "roster" and w.onRowClick then w.onRowClick("nobody here", 1) ; w.onRowMenu("nobody here", 1) end end
  check(#sent == before and (state["plugin.3s-farmer.exlist"] or ""):find("nothing excluded", 1, true) ~= nil, "steady: a click on that line does nothing")
  contents(EIN2) ; prompt() ; look("in a room with mobs")
  combat('{ "attacker": "An Einherjer", "attacker_hp": 80, "rounds": 2 }') ; look("in a fight")
  slay("An Einherjer") ; slay("An Einherjer") ; slay("A gnome")
  room(F2) ; contents(EMPTY) ; prompt() ; tick() ; look("in the next room")
  check(moods.fighting and moods.patrolling, "steady: it did go from patrolling to fighting and back")
  check(panel == was, "steady: and the panel was never rebuilt")

  -- the one word on a button does need it, in a fight too
  local function pause_button()
    for _, w in ipairs(panel.tabs[1].widgets) do
      if w.type == "buttonrow" then for _, b in ipairs(w.buttons) do if b.text == "Pause" or b.text == "Resume" then return b end end end
    end
  end
  pause_button().action()
  check(panel ~= was and pause_button().text == "Resume", "steady: paused, the button says Resume")
  was = panel
  pause_button().action()
  check(panel ~= was and pause_button().text == "Pause", "steady: and Pause again")
  farm("stop")
  check(state[R .. "target"] == "" and state[R .. "status"]:find("\toff\tdim$") ~= nil, "steady: off patrol the target card goes")
  HOST_API = nil
end

-- THE PARTY from the game's 'members' (1.21.0): a player nobody knows, with something here to
-- fight, is asked about once; the patrol waits for the answer.
do
  MEMBERS = "1"
  local function answer(...)
    local hid = LINE("> Name        Guild       [  HP/ MAX] [  SP/ MAX] GLV LVL +XP% Role I") == false
    for i, n in ipairs({ ... }) do
      LINE((i == 1 and "*" or " ") .. string.format("%-12s", n) .. "Viking      [8832/9310] [4885/  84] 321 150   0% Norm  ")
      LINE("                   Seid: [14777/14815] Vig: [13582/13585]")
    end
    LINE(">")
    return hid
  end
  local ROOM = '{ "entry": 1, "full": 1, "items": [ { "type": "player", "count": 1, "name": "Jarl of Ein, Walker hinn Hersir af Sigurdsson" }, { "type": "monster", "count": 1, "name": "Small cur" } ] }'
  local function fresh() fresh_client() ; load_plugin() ; explore() end
  local function go(json) room(json) ; farm("start") ; sent = {} end
  fresh()
  go(F2) ; contents(ROOM) ; prompt()
  check(#sent == 1 and sent[1] == "members", "members: an unknown player and a mob: who is in the party? (" .. table.concat(sent, "|") .. ")")
  prompt() ; check(#sent == 1, "members: nothing moves until the answer is in")
  check(answer("Goran", "Walker") == true, "members: our asking is hidden")
  check(sent[2] == "kill cur", "members: he is party - the mob is fought (" .. table.concat(sent, "|") .. ")")
  check((state["plugin.3s-farmer.membersline"] or ""):find("Goran, Walker", 1, true) ~= nil, "members: the Mobs tab lists them")
  fresh()
  go(F2) ; contents(ROOM) ; prompt() ; answer("Goran", "Walkerson") ; fire_timers()
  check(no_kill() and sent[1] == "members" and #sent > 1, "members: not in it - hands off, and on (" .. table.concat(sent, "|") .. ")")
  farm("stop") ; room(F3) ; go(F2) ; contents(ROOM) ; prompt() ; check(sent[1] ~= "members" and no_kill(), "members: not asked again right away")
  -- your own name is on the list; a mob that carries it is still a mob, your guard is not
  fresh()
  answer("Goran")
  go(F2) ; contents('{ "entry": 1, "full": 1, "items": [ { "type": "monster", "count": 1, "name": "A full hird in service to Goran [Grey-bearded] [10]" }, { "type": "monster", "count": 1, "name": "A nightmare of Goran" } ] }') ; prompt()
  check(sent[1] == "kill nightmare" or sent[1] == "kill goran", "members: 'A nightmare of Goran' is fought, his hird is not (" .. table.concat(sent, "|") .. ")")
  -- no answer: hands off, as without it
  fresh()
  go(F2) ; contents(ROOM) ; prompt() ; fire_timers() ; fire_timers()
  check(no_kill() and #sent > 1, "members: no answer - hands off and on (" .. table.concat(sent, "|") .. ")")
  farm("members off") ; check(store.members == "0", "members: can be switched off")
  farm("stop")
  MEMBERS = nil
end

print(string.format("%d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
