-- Harness for 3s-shaman. Sections 1-9 use payloads built to the shapes the guild's own
-- gmcp.h sends (as its coder shared it, 17 Nov 2026): the key names and record shapes are
-- the file's, the VALUES are made up - they cover what no capture has shown yet (power
-- kinds 1-3, the bond flag, a second realm, negative discord). Sections 10 on replay the
-- first live capture word for word (Hardy, a level 1 shaman, 5 Dec 2026).
--
--   lua5.4 shaman_test.lua      (from anywhere; tests/plugins/run.sh runs them all, as CI does)

local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGIN = HERE .. "../../src/Scrye.App/plugins/3s-shaman/main.lua"

local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end

-- ---- a small JSON reader (the payloads below are the plugin's real input) ----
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

-- ---- the client ----
local printed, gmcp_hooks, aliases, state, panel, timers, next_id, triggers, sent, connect_hooks, command_hooks

-- the clock is the test's: the Session tab reads os.time
local CLOCK = 1796500000
os.time = function() return CLOCK end

local function fresh_client()
  printed, gmcp_hooks, aliases = {}, {}, {}
  triggers = {}
  sent = {}
  connect_hooks = {}
  command_hooks = {}
  state, panel, timers, next_id = {}, nil, {}, 0
  scrye = {
    id = "3s-shaman",
    print = function(x) printed[#printed + 1] = tostring(x) end,
    json = { decode = decode },
    onGmcp = function(pkg, fn) gmcp_hooks[#gmcp_hooks + 1] = { pkg = pkg, fn = fn } end,
    addAlias = function(a) aliases[#aliases + 1] = a end,
    addTrigger = function(t) triggers[#triggers + 1] = t end,
    addPanel = function(pn) panel = pn end,
    send = function(x) sent[#sent + 1] = tostring(x) end,
    onConnect = function(fn) connect_hooks[#connect_hooks + 1] = fn end,
    onCommand = function(fn) command_hooks[#command_hooks + 1] = fn end,
    setState = function(k, v) state[k] = v end,
    getState = function(k) return state[k] end,
    after = function(d, fn) next_id = next_id + 1; timers[next_id] = fn; return next_id end,
    every = function() return 0 end,
    cancel = function() end,
  }
end

local function gmcp(pkg, json)
  for _, h in ipairs(gmcp_hooks) do if h.pkg == pkg then h.fn(json) end end
end
local function fire_timers()
  for _ = 1, 4 do
    local due = {}
    for id, fn in pairs(timers) do due[#due + 1] = { id = id, fn = fn } end
    if #due == 0 then return end
    table.sort(due, function(a, b) return a.id < b.id end)
    for _, d in ipairs(due) do timers[d.id] = nil; d.fn() end
  end
end
local function st(k) return tostring(state["plugin.3s-shaman." .. k] or "") end
local function said(pat)
  for _, l in ipairs(printed) do if l:find(pat, 1, true) then return true end end
  return false
end

-- ---- payloads, in the shapes gmcp.h builds (no capture exists yet) ----
local STATE = '{ "guild": "shaman", "full": 1, "subguild": "ursus", "rank": "Initiatus", "title": "Kuben the Spirit-Touched", "guild_level": 12, "guild_age": 90000, "combat_age": 45000, "gp1_name": "Vis Terrae", "gp1": 800, "gp1_max": 1000, "gp2_name": "Vis Caeli", "gp2": 150, "gp2_max": 600, "terra": 3, "caelum": 1, "fervor": 40, "claw_depth": 2, "spirits_learned": 5 }'
local SKILLS = '{ "guild": "shaman", "cats": [ { "cat": 1, "gxp": 2500, "last": 0, "skills": 9, "held": 0, "maxed": 0, "levels": 0 }, { "cat": 0, "gxp": 1234567, "last": 321, "skills": 10, "held": 4, "maxed": 1, "levels": 37 }, { "cat": 2, "gxp": 10, "last": 5, "skills": 2, "held": 2, "maxed": 2, "levels": 20 } ] }'
local POWERS = '{ "guild": "shaman", "party": 0, "powers": [ { "id": "scutum_spiritale", "k": 0, "on": 0, "m": 0 }, { "id": "ira_ursi", "k": 0, "on": 1, "m": 1 }, { "id": "lupus_venator", "k": 3, "on": 0, "m": 0, "b": 0 }, { "id": "aquila_custos", "k": 3, "on": 1, "m": 0, "b": 1 }, { "id": "pellis_dura", "k": 1, "on": 1, "m": 1 }, { "id": "vinculum", "k": 2, "on": 0, "m": 1 } ] }'
local LEY = '{ "guild": "shaman", "here_label": "Farmland", "here_discord": 12, "realms": [ { "realm": "fantasy", "d": 30 }, { "realm": "science", "d": -75 } ], "regions": [ { "r": "Farmland", "d": 12, "realm": "fantasy" }, { "r": "Megacity", "d": -75, "realm": "science" }, { "r": "Smurfland", "d": 18, "realm": "fantasy" } ] }'

local function line_of(text, needle)
  for l in text:gmatch("[^\n]+") do if l:find(needle, 1, true) then return l end end
  return ""
end
local function at(text, needle, from) return text:find(needle, from or 1, true) end

-- 1. nothing yet
fresh_client(); dofile(PLUGIN)
check(at(st("status"), "waiting for Guild.State") and at(st("skills"), "waiting for Guild.Skills")
      and at(st("powers"), "waiting for Guild.Powers") and at(st("leyline"), "waiting for Guild.Leyline"), "empty: every tab waits")
check(at(st("summary"), "waiting") ~= nil, "empty: summary waits")
check(panel ~= nil and panel.title == "Shaman" and #panel.tabs == 6 and panel.tabs[5].title == "Map" and panel.tabs[6].title == "Session", "the panel has six tabs, Map and Session last")
do
  local known = { value = 1, text = 1, label = 1, colorgrid = 1, gauge = 1, list = 1, table = 1, buttonrow = 1, input = 1, row = 1 }
  local bad = 0
  for _, t in ipairs(panel.tabs) do for _, w in ipairs(t.widgets) do if not known[w.type] or (not w.bind and w.type ~= "buttonrow" and w.type ~= "label" and not (w.type == "gauge" and w.value and w.max)) then bad = bad + 1 end end end
  check(bad == 0, "every widget has a type the host knows and a bind (a button row has its buttons)")
  local btn
  for _, t in ipairs(panel.tabs) do
    for _, w in ipairs(t.widgets) do
      if w.type == "buttonrow" and t.title == "Skills" then check(t.widgets[1] == w and #w.buttons == 1, "a button row heads the Skills tab"); btn = w.buttons[1] end
    end
  end
  check(btn ~= nil and btn.text == "Refresh (shskills)" and #sent == 0, "the Refresh button is there, and nothing is sent on its own")
  if btn then btn.action() end
  check(#sent == 1 and sent[1] == "shskills", "Refresh sends shskills, once")
end

-- 2. Guild.State
gmcp("Guild.State", STATE); fire_timers()
local s = st("status")
check(at(s, "-- Kuben the Spirit-Touched --") and at(s, "Rank         Initiatus") and at(s, "Subguild     Ursus"), "title, rank and subguild")
check(at(s, "Guild level  12") and at(s, "Spirits      5"), "guild level and spirits learned")
local function cells(l) local _, f = l:gsub("\u{2588}", ""); local _, e = l:gsub("\u{2591}", ""); return f, e end
do
  local f, e = cells(line_of(s, "Vis Terrae"))
  check(f == 16 and e == 4 and at(line_of(s, "Vis Terrae"), "Vis Terrae   @{#F6E7A9}") and at(line_of(s, "Vis Terrae"), "@{success}800@{}@{dim} / 1,000@{}"),
        "pool 1 under the server's name: 80% is sixteen cells of twenty, light ochre first, the number green (" .. f .. "/" .. e .. ")")
  f, e = cells(line_of(s, "Vis Caeli"))
  check(f == 5 and e == 15 and at(line_of(s, "Vis Caeli"), "@{error}150@{}@{dim} / 600@{}") and not at(s, "####"), "pool 2 at 25% is five cells, its number red; no '#' bars (" .. f .. "/" .. e .. ")")
end
check(at(s, "Terra        3") and at(s, "Caelum       1") and at(s, "Fervor       40") and at(s, "Claw depth   2"), "the four combat resources")
check(at(s, "Guild age    1d 1h") and at(s, "In combat    12h 30m") and at(s, "50% of it"), "guild age and the combat share")
check(not at(s, "Powers  "), "no Guild.Powers yet: no powers line")
local sum = st("summary")
check(at(sum, "Initiatus") and at(sum, "Vis Terrae 800/1,000") and at(sum, "Vis Caeli 150/600") and at(sum, "Terra 3")
      and at(sum, "Caelum 1") and at(sum, "Fervor 40") and at(sum, "Claw 2"), "the summary line (" .. sum .. ")")
check(st("gp1") == "800" and st("gp1_max") == "1000" and st("gp2") == "150" and st("gp1_name") == "Vis Terrae", "the pools are published as numbers")
-- a delta keeps the rest; a pool with no max is just its number
gmcp("Guild.State", '{ "guild": "shaman", "gp1": 400, "fervor": 55 }'); fire_timers()
s = st("status")
check(cells(line_of(s, "Vis Terrae")) == 8 and at(line_of(s, "Vis Terrae"), "@{warning}400@{}") and at(s, "Fervor       55") and at(s, "Rank         Initiatus"), "a delta changes what it carries and keeps the rest")
gmcp("Guild.State", '{ "guild": "shaman", "full": 1, "rank": "Magus", "gp1": 7, "gp1_max": 0 }'); fire_timers()
s = st("status")
check(at(s, "-- Shaman --") and at(s, "Rank         Magus") and not at(s, "Fervor") and not at(s, "Guild age"), "a full message starts over; no title falls back to Shaman")
check(at(line_of(s, "GP1"), "GP1          7") and not at(line_of(s, "GP1"), "#"), "a pool with no name and no max is its number (" .. line_of(s, "GP1") .. ")")

-- 3. Guild.Skills
gmcp("Guild.Skills", SKILLS); fire_timers()
local k = st("skills")
local i0, i1, i2 = at(k, "De Bello Spirituali "), at(k, "Comes Spiritualis "), at(k, "Magia Spiritualis ")
check(i0 and i1 and i2 and i0 < i1 and i1 < i2, "the categories in their own order, whatever order they came in")
check(at(line_of(k, "De Bello Spirituali "), "1,234,567") and at(line_of(k, "De Bello Spirituali "), "321") and at(line_of(k, "De Bello Spirituali "), "4/10")
      and at(line_of(k, "De Bello Spirituali "), "37"), "a category's gxp, last round, held of skills and levels (" .. line_of(k, "De Bello Spirituali ") .. ")")
check(line_of(k, "Comes Spiritualis "):sub(1, 6) == "@{dim}", "a category with nothing held is dim")
check(line_of(k, "Magia Spiritualis "):sub(1, 10) == "@{success}", "a category with every skill maxed is green")
check(line_of(k, "De Bello Spirituali "):sub(1, 2) ~= "@{", "a category in progress is plain")
check(at(line_of(k, "All "), "1,237,077") and at(line_of(k, "All "), "326") and at(line_of(k, "All "), "6/21") and at(line_of(k, "All "), "57"),
      "the total row adds them up (" .. line_of(k, "All ") .. ")")
check(at(k, "shskills") ~= nil, "it points at shskills for the skills themselves")
gmcp("Guild.Skills", '{ "guild": "shaman", "cats": [] }'); fire_timers()
check(at(st("skills"), "(no categories reported)") and not at(st("skills"), "De Bello Spirituali"), "an empty list says so")
gmcp("Guild.Skills", '{ "guild": "shaman", "cats": [ { "cat": 7, "gxp": 1, "skills": 1, "held": 1 } ] }'); fire_timers()
check(at(st("skills"), "Category 7") ~= nil, "a category the plugin has no label for shows its number")

-- 4. Guild.Powers
gmcp("Guild.Powers", POWERS); fire_timers()
local p = st("powers")
local b, be, sp, so = at(p, "-- Potestates Belli --"), at(p, "-- Potestates Bestiarum --"), at(p, "-- Maintained spells --"), at(p, "-- De Societate --")
check(b and be and sp and so and b < be and be < sp and sp < so, "four groups, in shmaintain's order")
check(at(p, "Ira Ursi") < at(p, "Scutum Spiritale") and at(p, "Scutum Spiritale") < be, "combat powers: the running one first, ids shown as names")
check(at(line_of(p, "Ira Ursi"), "@{success}on @{}") and at(line_of(p, "Ira Ursi"), "maintained"), "a running, maintained power")
check(at(line_of(p, "Scutum Spiritale"), "@{dim}off@{}") and not at(line_of(p, "Scutum Spiritale"), "maintained")
      and not at(line_of(p, "Scutum Spiritale"), "bonded"), "an idle power: off, no flags, no bond column")
check(at(line_of(p, "Lupus Venator"), "@{warning}  not bonded@{}") and at(line_of(p, "Aquila Custos"), "@{dim}  bonded@{}"), "pet skillsets say whether the spirit is bonded")
check(at(line_of(p, "}Ira Ursi@{}"), "@{info,menu=Maintain Ira Ursi|shmaintain ira ursi;Help Ira Ursi|shhelp skills/ira ursi,rclick=shhelp skills/ira ursi,click=shmaintain ira ursi}Ira Ursi@{}") == 1,
      "a power: click toggles it with shmaintain, the menu has the help page (" .. line_of(p, "}Ira Ursi@{}") .. ")")
check(at(line_of(p, "}Vinculum@{}"), "menu=Maintain Vinculum|shmaintain vinculum;Raise or drop now|shactivate vinculum;Help Vinculum|shhelp skills/vinculum,") ~= nil
      and not at(line_of(p, "}Pellis Dura@{}"), "shactivate") and not at(line_of(p, "}Aquila Custos@{}"), "shactivate"),
      "only a De Societate bond offers shactivate")
do
  local _, hints = p:gsub("click: shmaintain", "")
  check(hints == 1 and at(p, "click: shmaintain") < at(p, "}Ira Ursi@{}"), "one line says what a click does, under the first heading")
end
check(at(p, "Aquila Custos") > be and at(p, "Aquila Custos") < sp and at(p, "Pellis Dura") > sp and at(p, "Vinculum") > so, "each power under its own group")
check(at(line_of(p, "Party"), "@{dim}none@{}") ~= nil, "the party's state under De Societate")
check(at(st("status"), "Powers       @{dim}none running@{}") == nil and at(st("status"), "Powers") == nil, "status has no combat block after the bare full message, so no powers line")
gmcp("Guild.State", STATE); fire_timers()
check(at(st("status"), "Powers       @{success}3 running@{}") ~= nil, "status counts the running powers")
-- a later message replaces the list; party on; an unknown kind is not lost
gmcp("Guild.Powers", '{ "guild": "shaman", "party": 1, "powers": [ { "id": "Scutum Spiritale", "k": 0, "on": 0, "m": 0 }, { "id": "novum", "k": 9, "on": 1, "m": 0 } ] }'); fire_timers()
p = st("powers")
check(not at(p, "Ira Ursi") and not at(p, "Potestates Bestiarum") and not at(p, "Maintained spells"), "a new list replaces the old; empty groups are not drawn")
check(at(line_of(p, "Party"), "@{success}active@{}") and at(p, "-- De Societate --"), "De Societate shows the party even with no powers of its own")
check(at(p, "-- Other --") and at(p, "Novum") > at(p, "-- Other --"), "a kind the plugin does not know lands under Other")
check(at(line_of(p, "}Scutum Spiritale@{}"), "click=shmaintain scutum spiritale}") ~= nil, "an id that came as a name is still sent in lower case")
check(at(p, "Scutum Spiritale") ~= nil, "an id that is already a name is left as it came")
check(at(st("status"), "Powers       @{success}1 running@{}") ~= nil, "...and the status count follows")
gmcp("Guild.Powers", '{ "guild": "shaman", "powers": [ { "id": "aaa", "k": 0, "on": 0, "m": 0 }, { "id": "zzz", "k": 0, "on": 1, "m": 0 } ] }'); fire_timers()
check(at(st("powers"), "Zzz") < at(st("powers"), "Aaa"), "running comes before the alphabet")
gmcp("Guild.Powers", '{ "guild": "shaman", "full": 1, "powers": [] }'); fire_timers()
check(at(st("powers"), "(no powers trained yet)") ~= nil and not at(st("powers"), "shmaintain"), "no powers and no party: says so, and promises no click")
gmcp("Guild.Powers", '{ "guild": "shaman", "powers": [ { "id": "bad,click=quit", "k": 0, "on": 1, "m": 0 }, { "id": "x|y;z", "k": 2, "on": 0, "m": 0 } ] }'); fire_timers()
check(not at(st("powers"), "shmaintain bad") and not at(st("powers"), "shactivate") and at(st("powers"), "Bad,Click=Quit") and at(st("powers"), "X|Y;Z"),
      "a power id that could carry a command gets no link")

-- 5. a paged power list is one list
fresh_client(); dofile(PLUGIN)
gmcp("Guild.Powers", '{ "guild": "shaman", "page": 1, "pages": 2, "party": 0, "powers": [ { "id": "ira_ursi", "k": 0, "on": 1, "m": 1 } ] }')
fire_timers()
check(at(st("powers"), "waiting for Guild.Powers") ~= nil, "paged: nothing is drawn from half a list")
gmcp("Guild.Powers", '{ "guild": "shaman", "page": 2, "pages": 2, "powers": [ { "id": "pellis_dura", "k": 1, "on": 1, "m": 1 } ] }')
fire_timers()
check(at(st("powers"), "Ira Ursi") and at(st("powers"), "Pellis Dura"), "paged: both pages make the list")
gmcp("Guild.Powers", '{ "guild": "shaman", "page": 1, "pages": 1, "powers": [ { "id": "vinculum", "k": 2, "on": 1, "m": 1 } ] }')
fire_timers()
check(at(st("powers"), "Vinculum") and not at(st("powers"), "Ira Ursi") and at(st("powers"), "Party"), "paged: the next burst replaces the list and keeps the party")

-- 6. Guild.Leyline
gmcp("Guild.Leyline", LEY); fire_timers()
local l = st("leyline")
check(at(l, "@{info,click=shley}shley@{}") == 1, "the Leyline tab opens with a link to shley")
check(at(line_of(l, "discord"), "Farmland") and at(line_of(l, "discord"), "@{warning}+12@{}"), "where you stand and its discord (" .. line_of(l, "discord") .. ")")
local rs, as = at(l, "-- Realms --"), at(l, "-- Areas --")
check(at(l, "Science") > rs and at(l, "Science") < at(l, "Fantasy") and at(l, "Fantasy") < as, "realms, most disturbed first")
check(at(line_of(l, "Science"), "@{info}-75@{}") and at(line_of(l, "Fantasy  "), "@{warning}+30@{}"), "lowered is blue, raised is amber")
check(at(l, "Megacity") > as and at(l, "Megacity") < at(l, "Smurfland") and at(l, "Smurfland") < at(l, "Farmland", as), "areas, most disturbed first")
check(at(line_of(l:sub(as), "Megacity"), "-75") and at(line_of(l:sub(as), "Megacity"), "Science"), "an area's discord and realm")
check(at(line_of(l:sub(as), "Farmland"), "<- here") and not at(line_of(l:sub(as), "Megacity"), "<- here"), "the area you stand in is marked")
gmcp("Guild.Leyline", '{ "guild": "shaman", "here_label": "", "here_discord": 0, "realms": [], "regions": [] }'); fire_timers()
l = st("leyline")
check(at(l, "(the server names no area here)") and at(l, "@{dim}0@{}"), "an unnamed area says so, discord 0 is dim")
local _, nd = l:gsub("%(none has drifted%)", "")
check(nd == 2 and not at(l, "Megacity"), "an untouched world: both lists say nothing has drifted")

-- 7. another guild's same-named packages are not ours; an unstamped one is taken
fresh_client(); dofile(PLUGIN)
gmcp("Guild.State", '{ "power": 4912, "power_max": 4912, "heat_pct": 0, "guild": "cyborg", "full": 1 }')
gmcp("Guild.Skills", '{ "guild": "juggernaut", "cats": [ { "cat": 0, "gxp": 1 } ] }')
gmcp("Guild.Powers", '{ "guild": "viking", "powers": [ { "id": "x", "k": 0, "on": 1 } ] }')
fire_timers()
check(at(st("status"), "waiting for Guild.State") and at(st("skills"), "waiting") and at(st("powers"), "waiting"), "another guild is ignored")
gmcp("Guild.State", '{ "guild": "Shamans", "rank": "Magus" }')
gmcp("Guild.Skills", '{ "cats": [ { "cat": 0, "gxp": 1, "skills": 1, "held": 1 } ] }')
fire_timers()
check(at(st("status"), "Rank         Magus") and at(st("skills"), "De Bello Spirituali "), "a stamp containing 'shaman', or none at all, is ours")
gmcp("Guild.State", "not json") ; gmcp("Guild.Powers", '{ "guild": "shaman", "powers": "nope" }') ; fire_timers()
check(at(st("status"), "Rank         Magus") and at(st("powers"), "waiting for Guild.Powers"), "junk does not break it")

-- 8. the alias
fresh_client(); dofile(PLUGIN)
gmcp("Guild.State", STATE); fire_timers()
printed = {}
for _, a in ipairs(aliases) do if a.pattern == "^shhud$" then a.run() end end
check(said("[shaman]") and said("Vis Terrae"), "shhud: prints the status page")

-- 9. the markup never lets a server @ through as a colour code
fresh_client(); dofile(PLUGIN)
gmcp("Guild.State", '{ "guild": "shaman", "full": 1, "title": "a@{error}bad", "rank": "x" }')
gmcp("Guild.Leyline", '{ "guild": "shaman", "here_label": "b@{error}ad", "here_discord": 1, "realms": [], "regions": [] }')
fire_timers()
check(at(st("status"), "a@@{error}bad") and at(st("leyline"), "b@@{error}ad"), "@ in server text is escaped")

-- ======================================================================================
-- The live capture (Hardy, 5 Dec 2026), payloads as they came off the wire.
-- ======================================================================================
local function run_alias(line)
  for _, a in ipairs(aliases) do
    -- the two aliases are regexes for the host; here they are told apart by hand
    if a.pattern == "^shaman skill$" and line == "shaman skill" then a.run(); return true end
    if a.pattern:find("shaman skill (", 1, true) and line:match("^shaman skill %d+ .+$") then
      a.run(line:match("^shaman skill (%d+ .+)$")); return true
    end
  end
  return false
end

-- 10. Guild.State: one full message, then deltas every 2 s
fresh_client(); dofile(PLUGIN)
gmcp("Guild.State", '{ "gp2_max": 29, "rank": "Tiro Spirituum", "terra": 0, "title": "Tiro Spirituum", "fervor": 0, "gp2_name": "Vis Major", "subguild": "Tiro Spirituum", "gp1_name": "Vis", "full": 1, "claw_depth": 0, "guild": "shaman", "spirits_learned": 0, "gp1_max": 58, "guild_level": 1, "guild_age": 0, "gp2": 29, "gp1": 58, "caelum": 0, "combat_age": 0 }')
fire_timers()
s = st("status")
check(at(s, "-- Tiro Spirituum --") and not at(s, "Rank  ") and not at(s, "Subguild"), "live: title, rank and subguild are the same words and are said once")
check(at(line_of(s, "Vis  "), "@{success}58@{}@{dim} / 58@{}") and at(line_of(s, "Vis Major"), "@{success}29@{}@{dim} / 29@{}"), "live: Vis and Vis Major, both full")
check(at(line_of(s, "Vis Major"), "@{#8A650A}\u{2588}@{}  @{success}29@{}") and not at(line_of(s, "Vis Major"), "\u{2591}"), "live: a full pool's bar runs all the way to the darkest ochre")
gmcp("Guild.State", '{ "guild": "shaman", "guild_age": 2 }')
gmcp("Guild.State", '{ "guild_age": 1994, "claw_depth": 1, "gp1": 55, "fervor": 4, "guild": "shaman", "combat_age": 202 }')
fire_timers()
s = st("status")
check(at(s, "Guild age    33m") and at(s, "In combat    3m") and at(s, "10% of it"), "live: the ages are seconds (" .. line_of(s, "In combat") .. ")")
check(at(s, "Fervor       4") and at(s, "Claw depth   1") and at(line_of(s, "Vis  "), "@{success}55@{}@{dim} / 58@{}") and at(s, "Guild level  1"),
      "live: a delta moves fervor, claw depth and Vis and keeps the rest")
check(at(st("summary"), "Tiro Spirituum   Vis 55/58   Vis Major 29/29") ~= nil, "live: the summary (" .. st("summary") .. ")")
-- Guild.Companions
check(not at(s, "Companions"), "no Guild.Companions yet: no companions line")
gmcp("Guild.Companions", '{ "full": 1, "guild": "shaman", "bond_cap": 2, "spirits": [] }'); fire_timers()
check(at(line_of(st("status"), "Companions"), "@{dim}none@{}@{dim}   bond cap 2@{}") ~= nil, "live: no spirit bonded, bond cap 2 (" .. line_of(st("status"), "Companions") .. ")")
gmcp("Guild.Companions", '{ "guild": "shaman", "spirits": [ { "x": 1 } ] }'); fire_timers()
check(at(line_of(st("status"), "Companions"), "Companions@{}   1@{dim}   bond cap 2@{}") ~= nil, "a spirit in the list is counted, the cap kept")
check(at(line_of(st("status"), "Companions"), "@{info,click=shcompanion}Companions@{}") == 1, "the Companions label opens shcompanion")

-- 11. Guild.Skills: always paged, merged by category as the pages land
local CAT = function(n, gxp, skills, last) return string.format('{ "cat": %d, "last": %d, "gxp": %d, "levels": 0, "maxed": 0, "skills": %d, "level_cap": %d, "held": 0 }', n, last or 0, gxp, skills, skills * 100) end
local function page1(g0, g2, l0) return '{ "pages": 2, "page": 1, "cats": [ ' .. table.concat({ CAT(0, g0, 9, l0), CAT(1, 0, 26), CAT(2, g2, 18), CAT(3, 0, 6), CAT(4, 0, 11) }, ", ") .. ' ], "guild": "shaman" }' end
fresh_client(); dofile(PLUGIN)
gmcp("Guild.Skills", '{ "can_train_here": 0, "full": 1, "pages": 3, "guild": "shaman", "page": 1 }')
gmcp("Guild.Skills", '{ "full": 1, "pages": 3, "guild": "shaman", "cats": [ ' .. table.concat({ CAT(0, 0, 9), CAT(1, 0, 26), CAT(2, 0, 18), CAT(3, 0, 6), CAT(4, 0, 11) }, ", ") .. ' ], "page": 2 }')
gmcp("Guild.Skills", '{ "full": 1, "pages": 3, "guild": "shaman", "cats": [ ' .. CAT(5, 0, 9) .. ' ], "page": 3 }')
fire_timers()
k = st("skills")
do
  local names, last = { "De Bello Spirituali ", "Comes Spiritualis ", "Magia Spiritualis ", "De Natura ", "De Societate ", "De Praesidiis " }, 0
  local ordered = true
  for _, nm in ipairs(names) do local p = at(k, nm); if not p or p < last then ordered = false end; last = p or last end
  check(ordered, "live: the first three-page burst gives all six categories, in order")
end
check(at(line_of(k, "Comes Spiritualis "), "0/26") and at(line_of(k, "Comes Spiritualis "), "0/2,600") and at(line_of(k, "All "), "0/79") and at(line_of(k, "All "), "0/7,900"),
      "live: held of skills and levels of the level cap (" .. line_of(k, "All ") .. ")")
check(not at(k, "You can train here"), "live: can_train_here 0 says nothing")
do
  local plain = function(x) return (x:gsub("@{[^}]*}", "")) end
  check(#plain(line_of(k, "De Bello Spirituali ")) == #plain(line_of(k, "Maxed")) and #plain(line_of(k, "De Natura ")) == #plain(line_of(k, "Maxed")),
        "the longest category name still lines up under the header")
end
gmcp("Guild.Skills", page1(55, 171, 1))
gmcp("Guild.Skills", '{ "pages": 2, "page": 2, "cats": [ ' .. CAT(5, 10, 9) .. ' ], "guild": "shaman" }')
fire_timers()
k = st("skills")
check(at(line_of(k, "De Bello Spirituali "), " 55 ") and at(line_of(k, "Magia Spiritualis "), " 171 ") and at(line_of(k, "De Praesidiis "), " 10 ") and at(line_of(k, "All "), " 236 "),
      "live: a two-page update moves the gxp (" .. line_of(k, "All ") .. ")")
-- page 1 on its own (the capture cannot say whether page 2 always follows): still drawn
gmcp("Guild.Skills", page1(60, 171, 0)); fire_timers()
k = st("skills")
check(at(line_of(k, "De Bello Spirituali "), " 60 ") and at(line_of(k, "De Praesidiis "), " 10 ") and at(line_of(k, "All "), " 241 "), "a lone page 1 updates its categories and keeps the sixth")
gmcp("Guild.Skills", '{ "can_train_here": 1, "full": 1, "pages": 3, "guild": "shaman", "page": 1 }'); fire_timers()
check(at(st("skills"), "You can train here.") and not at(st("skills"), "De Bello Spirituali "), "a full first page starts over; can_train_here 1 says so")

-- 12. Guild.SkillHelpN: rows of cat|name|text, texts cut over rows and pages
fresh_client(); dofile(PLUGIN)
gmcp("Guild.SkillHelp0", '{ "rows": [ "0|Custodio|Stand guard over an ally with shdefend: their blows are softened, and some fall on you instead. Every shaman begins h", "0|Custodio|ere.", "0|Depellere|Beat an incoming strike away with your own. Opens off Vitare: you must learn to slip a blow before you can answer on", "0|Depellere|e." ], "full": 1, "pages": 5, "guild": "shaman", "page": 1 }')
gmcp("Guild.SkillHelp0", '{ "rows": [ "0|Ictum Excipere|Take the hit and let the spirits carry it. Raises how much raw damage you absorb rather than avoid.", "0|Ictus Gravis|Find the seam in a foe and drive the claws through it. Needs Ungues Spiritualis 25 -- a claw critical wants claws", "0|Ictus Gravis| first.", "0|Responsum Ictu|Turn a parry into an answer, opening the foe up for a claw counter in the same breath." ], "full": 1, "pages": 5, "guild": "shaman", "page": 2 }')
gmcp("Guild.SkillHelp0", '{ "rows": [ "0|Simulatus Impetus|Feign an attack. A successful feint lets your bonded companion strike if Impetus Opportunitatis is running.", "0|Ungues Spiritualis|Spirit-claws on your OWN hands -- not the companion\'s. This is the shaman\'s melee, and the root of every cl", "0|Ungues Spiritualis|aw power." ], "full": 1, "pages": 5, "guild": "shaman", "page": 3 }')
gmcp("Guild.SkillHelp0", '{ "rows": [ "0|Vis Terrae|Draw the earth\'s strength into your claw-chain. At 25 the chain may run one strike deeper than it could before, and", "0|Vis Terrae| at 60 one deeper again. Neither is given: the chain still has to hold together to reach it, and a failed strike en" ], "full": 1, "pages": 5, "guild": "shaman", "page": 4 }')
fire_timers()
check(at(st("skills"), "waiting for Guild.Skills") ~= nil, "skill help: nothing is drawn from four pages of five")
gmcp("Guild.SkillHelp0", '{ "rows": [ "0|Vis Terrae|ds it where it stands. Training this also steadies the follow-up itself, making the deeper reaches likelier. It len", "0|Vis Terrae|gthens the follow-up part of the chain, so it needs Ungues Spiritualis 20, where follow-up strikes begin.", "0|Vitare|Read the blow before it lands and simply not be there. The other opening defence, and the root of Depellere." ], "full": 1, "pages": 5, "guild": "shaman", "page": 5 }')
-- category 1 comes in three packages (1, 6 and 7); two rows of each are enough here
gmcp("Guild.SkillHelp1", '{ "rows": [ "1|Duritia Ursi|The Ursus\'s indifference to pain: shrug a blow off outright. A success opens the way to Corrium Crassum.", "1|Furor|The fighting strength of the bonded spirit itself -- how hard your companion hits." ], "full": 1, "pages": 1, "guild": "shaman", "page": 1 }')
gmcp("Guild.SkillHelp6", '{ "rows": [ "1|Ictus Gravis|Your companion finds the killing seam. The companion\'s own critical strike, trained apart from your claws." ], "full": 1, "pages": 1, "guild": "shaman", "page": 1 }')
gmcp("Guild.SkillHelp2", '{ "rows": [ "2|Lineas Telluris Nectere|Weave the local ley lines to reduce discord\'s effect on casting." ], "full": 1, "pages": 1, "guild": "shaman", "page": 1 }')
gmcp("Guild.SkillHelp7", '{ "rows": [ "1|Mordere|the shared Earth\\/Sky chain; effective skill", "1|Agnosce|The Corvus\'s knowing eye: name an item\'s properties on sight." ], "full": 1, "pages": 1, "guild": "shaman", "page": 1 }')
fire_timers()
k = st("skills")
local hc, hp = at(k, "-- De Bello Spirituali --"), at(k, "-- Comes Spiritualis --")
check(hc and hp and hc < hp and not at(k, "Skills by category") and not at(k, " GXP --"), "skill help alone: the skills under their categories, no table and no GXP in the headings without Guild.Skills")
do
  local n = 0
  for l in k:sub(hc, hp - 1):gmatch("[^\n]+") do if l:find("|shaman skill 0 ", 1, true) then n = n + 1 end end
  check(n == 9, "live: the nine combat skills, one line and one link each (" .. n .. ")")
end
check(at(k, "Custodio") < at(k, "Depellere") and at(k, "Depellere") < at(k, "}Vitare@{}") and at(k, "}Vitare@{}") < at(k, "}Vis Terrae@{}") and at(k, "}Vis Terrae@{}") < hp,
      "skills by tier, then by name: the one secondary skill of De Bello Spirituali comes last")
check(line_of(k, "}Vitare@{}"):sub(1, 14) == "@{dim}I   @{}@" and line_of(k, "}Vis Terrae@{}"):sub(1, 14) == "@{dim}II  @{}@", "the tier leads the line")
do
  local function pos(x) return at(k, x, hp) or 0 end
  check(pos("}Furor@{}") > 0 and pos("}Furor@{}") < pos("}Mordere@{}") and pos("}Mordere@{}") < pos("}Ictus Gravis@{}")
        and pos("}Ictus Gravis@{}") < pos("@{accent}Ursus Avitus@{}") and pos("@{accent}Ursus Avitus@{}") < pos("}Duritia Ursi@{}")
        and pos("}Duritia Ursi@{}") < pos("@{accent}Corvi Aviti@{}") and pos("@{accent}Corvi Aviti@{}") < pos("}Agnosce@{}"),
        "category 1 is one list out of three packages: any companion's skills by tier, then each spirit's own under its name")
  check(not at(k, "Lupus Avitus") and not at(k:sub(1, hp), "Ursus Avitus"), "a spirit with no skill listed has no heading, and no other category has spirits")
  check(line_of(k, "|shaman skill 1 Ictus Gravis,"):sub(1, 14) == "@{dim}III @{}@" and line_of(k, "|shaman skill 0 Ictus Gravis,"):sub(1, 14) == "@{dim}I   @{}@",
        "the two Ictus Gravis have their own tiers")
end
check(at(line_of(k, "|shaman skill 0 Vitare"), "@{info,menu=Train Vitare|shtrain Vitare;Show here|shaman skill 0 Vitare,rclick=shtrain Vitare,click=shhelp skills/vitare}Vitare@{}") and at(line_of(k, "|shaman skill 0 Vitare"), "@{dim}Read the blow before it la..@{}"),
      "a skill line: the link and the start of its text (" .. line_of(k, "|shaman skill 0 Vitare") .. ")")
check(at(k, "menu=Train Lineas Telluris Nectere|shtrain Lineas Telluris Nectere;Show here|shaman skill 2 Lineas Telluris Nectere,rclick=shtrain Lineas Telluris Nectere,click=shhelp skills/lineas telluris nectere}") ~= nil,
      "a click is the game's help page, in lower case; the menu trains with the whole name or shows the text here; menu before rclick before click")
do
  local longest = 0
  for spec in k:gmatch("@{([^}]*)}") do if #spec > longest then longest = #spec end end
  check(longest > 100 and longest <= 512, "the longest link spec fits the host's 512 (" .. longest .. ")")
end
check(at(k, "|shaman skill 0 Ictus Gravis,") and at(k, "|shaman skill 1 Ictus Gravis,"), "the same name in two categories is two skills")
check(run_alias("shaman skill 0 Vis Terrae"), "the menu's Show here is an alias")
k = st("skills")
local flat = (k:gsub("\n", " "))
check(at(k, "-- Vis Terrae --") and at(k, "-- Vis Terrae --") < at(k, "-- De Bello Spirituali --")
      and at(flat, "a failed strike ends it where it stands. Training this also steadies") ~= nil
      and at(flat, "It lengthens the follow-up part of the chain, so it needs Ungues Spiritualis 20, where follow-up strikes begin.") ~= nil,
      "live: a text cut over four rows and two pages reads as one, folded to the panel")
do
  local wide = 0
  for l in k:sub(1, at(k, "-- De Bello Spirituali --") - 1):gmatch("[^\n]+") do if #l:gsub("@{[^}]*}", "") > 58 then wide = wide + 1 end end
  check(wide == 0, "the open text is folded at 58")
end
run_alias("shaman skill 1 ictus gravis")
k = st("skills")
check(at(k, "-- Ictus Gravis --") and at(k, "-- Ictus Gravis --") < at(k, "-- De Bello Spirituali --") and at(k, "Your companion finds the killing seam.") and at(k, "@{dim}Comes Spiritualis - Tertiary@{}") and not at(k, "-- Vis Terrae --"),
      "another skill replaces the open one; the category picks the right Ictus Gravis")
run_alias("shaman skill 1 Ictus Gravis")
check(not at(st("skills"), "-- Ictus Gravis --"), "the same link again closes it")
gmcp("Guild.SkillHelp3", '{ "rows": [ "3|Hiberno|a name a spirit skill also has, in another category" ], "full": 1, "pages": 1, "guild": "shaman", "page": 1 }'); fire_timers()
do
  local _, n = st("skills"):gsub("Ursus Avitus", "")
  check(n == 1 and line_of(st("skills"), "|shaman skill 3 Hiberno,"):sub(1, 14) == "@{dim}    @{}@", "the spirits belong to Comes Spiritualis only; a skill with no known tier has none")
end
run_alias("shaman skill 1 Duritia Ursi")
check(at(st("skills"), "@{dim}Comes Spiritualis - Secondary - Ursus Avitus@{}") ~= nil, "an open skill says its category, tier and spirit")
run_alias("shaman skill 1 Duritia Ursi")
run_alias("shaman skill 0 Vitare"); run_alias("shaman skill")
check(not at(st("skills"), "-- Vitare --"), "a bare 'shaman skill' closes it")
printed = {}
run_alias("shaman skill 3 Vitare")
check(said("no skill called 'Vitare'") and not at(st("skills"), "-- Vitare --"), "a skill that is not in that category opens nothing")
check(at(st("skills"), "the shared Earth/Sky chain") ~= nil, "an escaped slash is a slash")
gmcp("Guild.SkillHelp7", '{ "rows": [ "1|Bad,click=quit|x", "1|A@{error}t|y", "junk row", "1||z" ], "full": 1, "pages": 1, "guild": "shaman", "page": 1 }'); fire_timers()
k = st("skills")
check(line_of(k, "A@@{error}t"):sub(1, 14) == "@{dim}    @{}A" and not at(k, "shtrain Bad") and not at(k, "|shaman skill 1 Bad") and not at(k, "shhelp skills/bad") and at(k, "Bad,click=quit") and at(k, "A@@{error}t") and not at(k, "junk row"),
      "a name that could carry a command gets no link, @ is escaped, a malformed row is dropped")
check(not at(k, "Mordere") and at(k, "Furor"), "a package sent again replaces its own rows only")
gmcp("Guild.Skills", page1(60, 171, 0)); fire_timers()
check(at(st("skills"), "-- De Bello Spirituali   60 GXP --") and at(st("skills"), "-- Comes Spiritualis   0 GXP --"), "with the feed and no shskills yet, the headings have the feed's GXP")

-- 13. Guild.Powers: the effect text
fresh_client(); dofile(PLUGIN)
gmcp("Guild.Powers", '{ "party": 0, "powers": [ { "effect": "A shield of spirit between you and the world, turning every damage type but edged and blunt.", "k": 0, "on": 0, "m": 0, "id": "scutum_spiritale" } ], "full": 1, "guild": "shaman" }')
fire_timers()
p = st("powers")
check(at(line_of(p, "Scutum Spiritale"), "@{dim}off@{}") and at(p, "  @{dim}A shield of spirit between you and the world, turning@{}\n  @{dim}every damage type but edged and blunt.@{}"),
      "live: a power, off, with what it does folded under it")
gmcp("Guild.Powers", '{ "guild": "shaman", "powers": [ { "effect": "A shield of spirit between you and the world, turning every damage type but edged and blunt.", "k": 0, "on": 1, "m": 1, "id": "scutum_spiritale" } ] }')
fire_timers()
p = st("powers")
check(at(line_of(p, "Scutum Spiritale"), "@{success}on @{}") and at(line_of(p, "Scutum Spiritale"), "maintained") and at(line_of(p, "Party"), "@{dim}none@{}"),
      "live: the delta turns it on and maintained, the party is kept")

-- 14. Guild.Leyline: here_label never came; deltas carry what moved
fresh_client(); dofile(PLUGIN)
gmcp("Guild.Leyline", '{ "full": 1, "here_discord": 0, "regions": [ { "d": 3008, "realm": "chaos", "r": "Chaossea" } ], "realms": [ { "d": 3008, "realm": "chaos" }, { "d": 2201, "realm": "fantasy" } ], "guild": "shaman", "here_label": "" }')
fire_timers()
l = st("leyline")
check(at(line_of(l, "discord"), "(the server names no area here)") and at(line_of(l, "discord"), "@{dim}0@{}"), "live: no label and no discord here")
check(at(line_of(l, "Chaos  "), "+3008") and at(line_of(l, "Fantasy"), "+2201") and at(line_of(l, "Chaossea"), "+3008"), "live: realms and the one drifted area")
gmcp("Guild.Leyline", '{ "guild": "shaman", "realms": [ { "d": 3008, "realm": "chaos" }, { "d": 2217, "realm": "fantasy" } ] }'); fire_timers()
l = st("leyline")
check(at(line_of(l, "Fantasy"), "+2217") and at(line_of(l, "Chaossea"), "+3008"), "live: a realms-only delta keeps the areas")
gmcp("Guild.Leyline", '{ "realms": [ { "d": 9551, "realm": "chaos" }, { "d": 1471, "realm": "fantasy" } ], "guild": "shaman", "regions": [ { "d": 9410, "realm": "chaos", "r": "Chaossea" }, { "d": 141, "realm": "chaos", "r": "The Chronicles of Thomas Covenant" } ], "here_discord": 141 }')
fire_timers()
l = st("leyline")
check(at(line_of(l, "discord "), "The Chronicles of Thomas Covenant") and at(line_of(l, "discord "), "@{warning}+141@{}") and at(line_of(l, "discord "), "(by its discord)"),
      "live: an unlabelled here is the one area with the same discord (" .. line_of(l, "discord ") .. ")")
do
  local areas = l:sub((at(l, "-- Areas --")))
  check(at(line_of(areas, "Covenant"), "<- here") and not at(line_of(areas, "Chaossea"), "<- here"), "...and that area is marked")
end
gmcp("Guild.Leyline", '{ "guild": "shaman", "regions": [ { "d": 141, "realm": "chaos", "r": "A" }, { "d": 141, "realm": "chaos", "r": "B" } ] }'); fire_timers()
check(at(line_of(st("leyline"), "discord "), "(the server names no area here)") and not at(st("leyline"), "<- here"), "two areas with that discord: no guess")
gmcp("Guild.Leyline", '{ "guild": "shaman", "here_label": "B" }'); fire_timers()
check(at(line_of(st("leyline"), "discord "), "B   ") and not at(st("leyline"), "by its discord"), "a label, if one ever comes, is used as it is")

-- 15. `shskills` read off the screen (Joakim's paste, 6 Dec 2026, every line of it)
local SHSKILLS = {
  [==[-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-]==],
  [==[-~*  Manifestation Skills                                 *~-]==],
  [==[-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-]==],
  [==[-~*  Indent shows tier; branches show a sole lower-tier   *~-]==],
  [==[-~*  skill prerequisite. Other roots have no single       *~-]==],
  [==[-~*  parent here (multiple, same-tier or no skill         *~-]==],
  [==[-~*  gates). Spirit groups are associations, not gates.   *~-]==],
  [==[-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-]==],
  [==[-~*  De Bello Spirituali  (GXP: 101)                      *~-]==],
  [==[-~*  Skill                            Lvl   Next          *~-]==],
  [==[-~*  Custodio                         2/100 101/9         *~-]==],
  [==[-~*  Depellere                      (locked)              *~-]==],
  [==[-~*  Ictum Excipere                   2/100 101/9         *~-]==],
  [==[-~*  Ictus Gravis                   (locked)              *~-]==],
  [==[-~*  Responsum Ictu                 (locked)              *~-]==],
  [==[-~*  Simulatus Impetus              (locked)              *~-]==],
  [==[-~*  Ungues Spiritualis              12/100 101/117       *~-]==],
  [==[-~*  Vitare                           4/100 101/15        *~-]==],
  [==[-~*    - Vis Terrae                 (locked)              *~-]==],
  [==[-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-]==],
  [==[-~*  Comes Spiritualis  (GXP: 0)                          *~-]==],
  [==[-~*  Skill                            Lvl   Next          *~-]==],
  [==[-~*  Distrahere                       0/100 0/3           *~-]==],
  [==[-~*    - Ictum Intercipere          (locked)              *~-]==],
  [==[-~*  Furor                            0/100 0/3           *~-]==],
  [==[-~*    - Impetus Opportunitatis     (locked)              *~-]==],
  [==[-~*  Mordere                          0/100 0/3           *~-]==],
  [==[-~*  Rastrum                          0/100 0/3           *~-]==],
  [==[-~*      - Gratia Aeris             (locked)              *~-]==],
  [==[-~*      - Ictus Gravis             (locked)              *~-]==],
  [==[-~*    Ursus Avitus                                       *~-]==],
  [==[-~*    - Duritia Ursi               (locked)              *~-]==],
  [==[-~*      - Corrium Crassum          (locked)              *~-]==],
  [==[-~*    - Hiberno                    (locked)              *~-]==],
  [==[-~*    Lupus Avitus                                       *~-]==],
  [==[-~*    - Ulula                      (locked)              *~-]==],
  [==[-~*      - Tremere                  (locked)              *~-]==],
  [==[-~*    - Vestigia Dignoscere        (locked)              *~-]==],
  [==[-~*    Lyncis Avitae                                      *~-]==],
  [==[-~*    - Dissimulatio               (locked)              *~-]==],
  [==[-~*    - Gradus Tacitus             (locked)              *~-]==],
  [==[-~*      - Impetum Facere           (locked)              *~-]==],
  [==[-~*    Noctua Maiorum                                     *~-]==],
  [==[-~*    - Conscientia Tactica        (locked)              *~-]==],
  [==[-~*      - Ictus Vitalis            (locked)              *~-]==],
  [==[-~*    - Visus Nocturnus            (locked)              *~-]==],
  [==[-~*    Corvi Aviti                                        *~-]==],
  [==[-~*    - Agnosce                    (locked)              *~-]==],
  [==[-~*    - Infirmitatem Dignoscere    (locked)              *~-]==],
  [==[-~*      - Loricam Penetrare        (locked)              *~-]==],
  [==[-~*    Aquila Avitea                                      *~-]==],
  [==[-~*    - Impetus Deorsum            (locked)              *~-]==],
  [==[-~*      - Sanguinatio              (locked)              *~-]==],
  [==[-~*    - Splendor Aquilae           (locked)              *~-]==],
  [==[-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-]==],
  [==[-~*  Magia Spiritualis  (GXP: 1088)                       *~-]==],
  [==[-~*  Skill                            Lvl   Next          *~-]==],
  [==[-~*  Aptitudo Spiritualis            10/100 1088/99       *~-]==],
  [==[-~*    - Meditatio                  (locked)              *~-]==],
  [==[-~*  Lineas Telluris Nectere         10/100 1088/99       *~-]==],
  [==[-~*  Manifestatio                    10/100 1088/99       *~-]==],
  [==[-~*  Recursus Spiritualis            10/100 1088/99       *~-]==],
  [==[-~*  Retexere                        10/100 1088/99       *~-]==],
  [==[-~*  Visus Spiritualis               10/100 1088/99       *~-]==],
  [==[-~*    - Impetus Vitae              (locked)              *~-]==],
  [==[-~*    - Incrementum Effrenatum     (locked)              *~-]==],
  [==[-~*    - Lineas Telluris Sanare     (locked)              *~-]==],
  [==[-~*    - Radicare                   (locked)              *~-]==],
  [==[-~*    - Ungues Aucti               (locked)              *~-]==],
  [==[-~*    - Volare                     (locked)              *~-]==],
  [==[-~*      - Diluvium Vitae           (locked)              *~-]==],
  [==[-~*      - Flumen Vitae             (locked)              *~-]==],
  [==[-~*      - Fons Virium              (locked)              *~-]==],
  [==[-~*      - Lineas Telluris Urgens   (locked)              *~-]==],
  [==[-~*      - Terrere                  (locked)              *~-]==],
  [==[-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-]==],
  [==[-~*  De Natura  (GXP: 0)                                  *~-]==],
  [==[-~*  Skill                            Lvl   Next          *~-]==],
  [==[-~*  Herbas Colligere                 0/100 0/3           *~-]==],
  [==[-~*  Restitutio Soli                  0/100 0/3           *~-]==],
  [==[-~*  Scientia Herbarum                0/100 0/3           *~-]==],
  [==[-~*    - Herbas Para                (locked)              *~-]==],
  [==[-~*    - Sanatio Herbaria           (locked)              *~-]==],
  [==[-~*      - Venustas Naturae         (locked)              *~-]==],
  [==[-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-]==],
  [==[-~*  De Societate  (GXP: 0)                               *~-]==],
  [==[-~*  Skill                            Lvl   Next          *~-]==],
  [==[-~*  Concordia                        0/100 0/3           *~-]==],
  [==[-~*    - Animum Compendibus Vincire (locked)              *~-]==],
  [==[-~*    - Corpus Compendibus Vincire (locked)              *~-]==],
  [==[-~*                                                       *~-]==],
  [==[-~*    - Damnum Repellere           (locked)              *~-]==],
  [==[-~*    - Ictum Dissipare            (locked)              *~-]==],
  [==[-~*                                                       *~-]==],
  [==[-~*    - Furor Gregis               (locked)              *~-]==],
  [==[-~*    - Impetus Ordinatus          (locked)              *~-]==],
  [==[-~*                                                       *~-]==],
  [==[-~*    - Mens Greges                (locked)              *~-]==],
  [==[-~*    - Vigor Greges               (locked)              *~-]==],
  [==[-~*                                                       *~-]==],
  [==[-~*    - Spiraculum Vitae           (locked)              *~-]==],
  [==[-~*    - Tranquillitas Animi        (locked)              *~-]==],
  [==[-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-]==],
  [==[-~*  De Praesidiis  (GXP: 11)                             *~-]==],
  [==[-~*  Skill                            Lvl   Next          *~-]==],
  [==[-~*    - Scutum Spiritale             4/100 11/60         *~-]==],
  [==[-~*      - Scientia Acida             0/100 11/10         *~-]==],
  [==[-~*      - Scientia Energiae          2/100 11/30         *~-]==],
  [==[-~*      - Scientia Fulminum          0/100 11/10         *~-]==],
  [==[-~*      - Scientia Glaciei           0/100 11/10         *~-]==],
  [==[-~*      - Scientia Ignis             0/100 11/10         *~-]==],
  [==[-~*      - Scientia Mentis            0/100 11/10         *~-]==],
  [==[-~*      - Scientia Radiationis       4/100 capped        *~-]==],
  [==[-~*      - Scientia Venorum           0/100 11/10         *~-]==],
  [==[-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-]==],
  [==[-~*  shskills               this view                     *~-]==],
  [==[-~*  shskills <category>    one category                  *~-]==],
  [==[-~*  shskills pick          De Societate unlock panel     *~-]==],
  [==[-~*  shskills pick <skill>  spend one Concordia unlock    *~-]==],
  [==[-~*  shtrain <skill>        train a skill                 *~-]==],
  [==[-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-]==]
}
-- the host matches the trigger's regex; here the same cut is made by hand: what stands
-- between "-~*" and "*~-" on a line that is nothing else
local function screen(line)
  local inner = line:match("^%s*%-~%*(.*)%*~%-%s*$")
  if inner then triggers[1].run(inner); return end
  -- [[^((?:\S ){4,}\S?)\s*$]]: single cells with a space between, five or more
  local body = line:gsub("%s+$", "")
  local grid = #body >= 9 and #body % 2 == 1
  for i = 1, #body do
    if ((i % 2 == 1) and body:sub(i, i) == " ") or ((i % 2 == 0) and body:sub(i, i) ~= " ") then grid = false end
  end
  if grid then triggers[2].run(body .. (line:find(" $") and " " or "")); return end
  local seed = line:match("^North is up%. Seed (%d+)")
  if seed then triggers[3].run(seed) end
end
local function help_all()
  -- a row for every skill the paste lists, so each has a line to carry its level
  local cat, rows = nil, {}
  local no = { ["De Bello Spirituali"] = 0, ["Comes Spiritualis"] = 1, ["Magia Spiritualis"] = 2, ["De Natura"] = 3, ["De Societate"] = 4, ["De Praesidiis"] = 5 }
  for _, l in ipairs(SHSKILLS) do
    local inner = l:match("^%-~%*(.*)%*~%-$") or ""
    local h = inner:match("^%s*(.-)%s+%(GXP")
    if h then cat = no[h] end
    local name = inner:match("^%s*%-?%s*(.-)%s+%(locked%)") or inner:match("^%s*%-?%s*(.-)%s+%d+/%d+%s")
    if cat and name and name ~= "" then rows[#rows + 1] = '"' .. cat .. "|" .. name .. '|text"' end
  end
  gmcp("Guild.SkillHelp0", '{ "rows": [ ' .. table.concat(rows, ", ") .. ' ], "full": 1, "guild": "shaman" }')
end
local function cats_msg(g0, l0, g2, l2, g5, l5)
  local function c(n, gxp, levels, skills) return string.format('{ "cat": %d, "last": 0, "gxp": %d, "levels": %d, "maxed": 0, "skills": %d, "level_cap": %d, "held": 0 }', n, gxp, levels, skills, skills * 100) end
  return '{ "guild": "shaman", "cats": [ ' .. table.concat({ c(0, g0, l0, 9), c(1, 0, 0, 26), c(2, g2, l2, 18), c(3, 0, 0, 6), c(4, 0, 0, 11), c(5, g5, l5, 9) }, ", ") .. ' ] }'
end
fresh_client(); dofile(PLUGIN)
check(#triggers == 3 and triggers[1].regex == true and triggers[1].pattern == [[^\s*-~\*(.*)\*~-\s*$]], "the first trigger takes every framed line")
help_all(); gmcp("Guild.State", STATE); fire_timers()
k = st("skills")
check(at(k, "@{info,click=shskills}shskills@{}@{dim}   run it to see levels and what can be trained@{}") and at(line_of(k, "}Custodio@{}"), "@{dim}text@{}")
      and not at(st("status"), "Train  "), "before shskills: a link to run it, the skill lines as they were, no Train line")
for _, l in ipairs(SHSKILLS) do screen(l) end
fire_timers()
k = st("skills")
check(at(line_of(k, "}Custodio@{}"), "@{success,menu=Train Custodio|") and at(line_of(k, "}Custodio@{}"), "  2/100 @{success}ready@{}@{dim}  costs 9@{}"),
      "a skill its category's GXP covers is green and ready (" .. line_of(k, "}Custodio@{}") .. ")")
check(at(line_of(k, "}Ungues Spiritualis@{}"), "@{info,menu=") and at(line_of(k, "}Ungues Spiritualis@{}"), " 12/100 @{dim}next 117, 16 short@{}"),
      "one it does not cover says how much is missing (" .. line_of(k, "}Ungues Spiritualis@{}") .. ")")
check(at(line_of(k, "}Vis Terrae@{}"), "@{dim}        locked@{}") and at(line_of(k, "}Vis Terrae@{}"), "@{info,menu="), "a locked skill says so and is not ready")
check(at(line_of(k, "}Scientia Radiationis@{}"), "  4/100 @{warning}capped@{}") and at(line_of(k, "}Scientia Radiationis@{}"), "@{info,menu="), "a capped skill says so and is not ready")
check(at(line_of(k, "}Scientia Acida@{}"), "  0/100 @{success}ready@{}@{dim}  costs 10@{}") and at(line_of(k, "}Scientia Energiae@{}"), "next 30, 19 short")
      and at(line_of(k, "}Scutum Spiritale@{}"), "  4/100 @{dim}next 60, 49 short@{}"), "De Praesidiis at 11 GXP: the 10s are ready, 30 and 60 are not")
check(at(line_of(k, "}Distrahere@{}"), "  0/100 @{dim}next 3, 3 short@{}") ~= nil, "no GXP, nothing ready")
check(at(line_of(k, "|shaman skill 1 Ictus Gravis,"), "locked") and at(line_of(k, "|shaman skill 0 Ictus Gravis,"), "locked")
      and at(line_of(k, "}Aptitudo Spiritualis@{}"), " 10/100 @{success}ready@{}@{dim}  costs 99@{}"), "each category's rows land in that category")
check(at(k, "@{info,click=shskills}shskills@{}@{dim}   levels and costs as last listed; GXP is live@{}") ~= nil, "after shskills: the line says where the numbers are from")
check(at(k, "-- De Bello Spirituali   101 GXP --") and at(k, "-- Magia Spiritualis   1,088 GXP --") and at(k, "-- Comes Spiritualis   0 GXP --") and at(k, "-- De Praesidiis   11 GXP --"),
      "each category's heading over its skills says the GXP it has - from the listing, before the feed gives it")
check(at(st("status"), "Train        @{success}15 skills ready@{}") and at(st("status"), "\n  @{dim}De Bello Spirituali 3, Magia Spiritualis 6, De Praesidiis 6@{}") ~= nil,
      "status counts what can be trained, by category (" .. line_of(st("status"), "Train  ") .. ")")
-- the feed's GXP is the live one: a kill later the pool covers Ungues Spiritualis too
gmcp("Guild.Skills", cats_msg(117, 20, 1088, 60, 11, 10)); fire_timers()
k = st("skills")
check(at(k, "-- De Bello Spirituali   117 GXP --") and not at(k, "101 GXP"), "the heading follows the feed's GXP once the feed has it")
check(at(line_of(k, "}Ungues Spiritualis@{}"), "@{success}ready@{}@{dim}  costs 117@{}") and at(st("status"), "De Bello Spirituali 4,") and at(st("status"), "16 skills ready"), "GXP from the feed moves a skill to ready")
gmcp("Guild.Skills", cats_msg(5, 20, 1088, 60, 11, 10)); fire_timers()
check(at(line_of(st("skills"), "}Custodio@{}"), "next 9, 4 short") and not at(st("status"), "De Bello"), "...and spending it takes them back")
-- a level trained since the listing: that category's costs are old
gmcp("Guild.Skills", cats_msg(101, 21, 1088, 60, 11, 10)); fire_timers()
k = st("skills")
check(at(line_of(k, "}Custodio@{}"), "  2/100 @{dim}next 9 ?@{}") and at(line_of(k, "}Custodio@{}"), "@{info,menu=")
      and at(k, "@{warning}costs are from before the last level - shskills@{}") and at(k, "@{warning,click=shskills}shskills@{}"),
      "a level changed: nothing in that category is called ready, and the tab asks for shskills again")
check(at(line_of(k, "}Aptitudo Spiritualis@{}"), "@{success}ready@{}") and at(st("status"), "@{success}12 skills ready@{}") and at(st("status"), "@{dim}Magia Spiritualis 6, De Praesidiis 6@{}"), "...the other categories are not touched")
-- reading the listing again settles it; a one-category listing replaces only that category
screen("-~*  De Bello Spirituali  (GXP: 92)                       *~-")
screen("-~*  Custodio                         3/100 92/12         *~-")
screen("-~*  Ungues Spiritualis              12/100 92/117        *~-")
screen("-~*  Vitare                           4/100 92/15         *~-")
screen("-~*  Ictum Excipere                   2/100 92/9          *~-")
screen("-~*  shskills               this view                     *~-")
gmcp("Guild.Skills", cats_msg(92, 21, 1088, 60, 11, 10)); fire_timers()
k = st("skills")
check(at(line_of(k, "}Custodio@{}"), "  3/100 @{success}ready@{}@{dim}  costs 12@{}") and not at(k, "costs are from before") and at(line_of(k, "}Aptitudo Spiritualis@{}"), "ready"),
      "a fresh listing of one category replaces that category only")
check(at(line_of(k, "}Vis Terrae@{}"), "@{dim}text@{}") ~= nil, "a skill the new listing did not mention goes back to its text")
-- outside a listing the guild's other framed pages change nothing
local before = st("skills")
screen("-~*  Custodio                         9/100 92/1          *~-")
screen("-~*  Some Other Page  (GXP: 5)                            *~-")
screen("-~*  Vitare                           9/100 5/1           *~-")
fire_timers()
check(st("skills") == before, "a framed line after the listing's foot, or under a heading that is no category, is not read")
screen("-~*  De Natura  (GXP: 0)                                  *~-")
screen("-~*  Some Other Page  (GXP: 5)                            *~-")
screen("-~*  Herbas Colligere                 7/100 0/1           *~-")
fire_timers()
check(not at(line_of(st("skills"), "}Herbas Colligere@{}"), "7/100"), "a heading that is no category ends the reading even without the foot")
before = st("skills")
screen("-~* Shaman *~- Skuggis: Laf."); fire_timers()
check(st("skills") == before, "a channel line is not a framed line")

-- 16. shskills is asked for once per connection, for a shaman only
fresh_client(); dofile(PLUGIN); fire_timers()
check(#sent == 0, "nothing is sent before the guild feed speaks")
gmcp("Guild.State", '{ "guild": "cyborg", "full": 1, "power": 1 }'); fire_timers()
check(#sent == 0, "another guild's character is never sent shskills")
gmcp("Guild.State", STATE)
check(#sent == 0, "the first shaman Guild.State does not send at once: it waits for the login to pass")
fire_timers()
check(#sent == 1 and sent[1] == "shskills", "...and then sends shskills")
gmcp("Guild.State", '{ "guild": "shaman", "guild_age": 2 }'); gmcp("Guild.State", STATE); fire_timers()
check(#sent == 1, "once: the ticks and a later full message send nothing more")
help_all()
for _, l in ipairs(SHSKILLS) do screen(l) end
fire_timers()
check(at(line_of(st("skills"), "}Custodio@{}"), "ready") ~= nil, "the listing it asked for is read")
screen("-~*  De Natura  (GXP: 0)                                  *~-")   -- a listing cut short by the link dropping
for _, fn in ipairs(connect_hooks) do fn() end
fire_timers()
check(#connect_hooks == 1 and #sent == 1 and not at(st("skills"), "2/100") and at(st("skills"), "run it to see levels"), "a new connection drops what was read, and sends nothing by itself")
screen("-~*  Herbas Colligere                 7/100 0/1           *~-"); fire_timers()
check(not at(st("skills"), "7/100"), "...and a half-read listing does not carry over")
gmcp("Guild.State", STATE); fire_timers()
check(#sent == 2 and sent[2] == "shskills", "the reconnect's first shaman Guild.State asks again, once")
gmcp("Guild.State", STATE); fire_timers()
check(#sent == 2, "...and only once")

-- 17. `shmap` read off the screen (Joakim's paste, 6 Dec 2026, every line of it)
local SHMAP = {
  [==[-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-]==],
  [==[-~*  The Shaman Wilds                                     *~-]==],
  [==[-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-]==],
  [==[]==],
  [==[. . . . . . . . . . . . . . . . . . . . . . . . . ]==],
  [==[. . . . . . . . . . . . . . . . . . . . . . . . . ]==],
  [==[. . . . . . . . . . . . . . . . . . . . . . . . . ]==],
  [==[. . . . . . . . . . . . . . . . . . . . . . . . . ]==],
  [==[. . . . . . . . . . . . . . . . . . . ^ ^ ^ . . . ]==],
  [==[. . . . . . . . . . . . . . . . . . ^ ^ ^ ^ ^ ^ . ]==],
  [==[. . . . . . . . . . . . . . . f . . . ^ ^ ^ ^ . . ]==],
  [==[f . . . h . . . . h . . . . f f f . . . h . . . . ]==],
  [==[h . . . h h . . . h h h . h f f f . . . h h . . . ]==],
  [==[h . h h h h h . h h h h . h h f f . f f f f h . h ]==],
  [==[^ h ~ ~ ~ ~ h h h h ^ h h h h f f f f f f f f h h ]==],
  [==[h h h h h ~ h h h h ^ h h h h h f f f f f f h h h ]==],
  [==[h h h h h ~ h h h h ^ h X h h h h f f f f f h h h ]==],
  [==[h h h h h ~ h h h h ^ ^ h h h h h h f f f f h h ^ ]==],
  [==[h h h h f ~ h h h h ^ ^ ^ h h h h h h f f h h h ^ ]==],
  [==[h h h h f ~ h h h h ^ ^ ^ ^ ^ ^ h h h h f h h ^ ^ ]==],
  [==[h h h h h f h h h ~ h h h h h h h h h f f f h h h ]==],
  [==[h h h h h f h h h ~ h h h h h h h h f f f f f f f ]==],
  [==[h h h h h h h h h ~ f h h h h h h h f f f f f f f ]==],
  [==[h h h h h h h f f ~ f f h h h h h f f f f f f f = ]==],
  [==[h h h h h h h f f ~ f f f h h h h f f f f = = = = ]==],
  [==[h h h h h f f f f ~ f f f h h h h f f f = = = = = ]==],
  [==[h h h h f f f f f ~ ~ ~ ~ ~ ~ ^ h f f f = = = = = ]==],
  [==[h h h f f f f f f = = f f h h ^ h f f f = = = = f ]==],
  [==[h h f f f f f f = = = f f f h ^ h f f = = = = f f ]==],
  [==[]==],
  [==[Legend: H hall  f forest  h hills  ^ mountains  . icy plain  = lake  ~]==],
  [==[river  X you]==],
  [==[North is up. Seed 20260827.]==],
  [==[]==],
  [==[-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-]==],
  [==[-~*  Wildlife abroad: bear x3, boar x4, elk x8, fox x5,   *~-]==],
  [==[-~*  hare x8, lynx x4, raven x10, reindeer x6, wolf x6    *~-]==],
  [==[-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-]==],
  [==[]==]
}
fresh_client(); dofile(PLUGIN); fire_timers()
check(triggers[2].pattern == [[^((?:\S ){4,}\S?)\s*$]] and triggers[3].pattern == [[^North is up\. Seed (\d+)]], "two more triggers: a grid row, and the line that ends the grid")
local maptab = panel.tabs[5]
local grid, mapbtn
for _, w in ipairs(maptab.widgets) do
  if w.type == "colorgrid" then grid = w end
  if w.type == "buttonrow" then mapbtn = w.buttons[1] end
end
check(st("map") == "" and at(st("maphdr"), "no map yet") and st("wildlife") == "", "before shmap: the tab says there is no map")
check(mapbtn and mapbtn.text == "Refresh (shmap)" and #sent == 0, "the Map tab has its Refresh button; no map is asked for unasked")
mapbtn.action()
check(#sent == 1 and sent[1] == "shmap", "Refresh sends shmap")
for i = 1, 20 do screen(SHMAP[i]) end
fire_timers()
check(st("map") == "", "half a map draws nothing")
for i = 21, #SHMAP do screen(SHMAP[i]) end
fire_timers()
local m = st("map")
do
  local rows = {}
  for r in m:gmatch("[^\n]+") do rows[#rows + 1] = r end
  local square = #rows == 25
  for _, r in ipairs(rows) do if #r ~= 25 then square = false end end
  check(square, "live: 25 rows of 25 cells, the spaces between them gone (" .. #rows .. ")")
  check(rows[1] == string.rep(".", 25) and rows[13] == "hhhhh~hhhh^hXhhhhfffffhhh" and rows[25] == "hhffffff===fffh^hff====ff", "live: the rows as printed, the first, yours and the last")
  local ok = true
  for ch in m:gmatch("[^\n]") do if not grid.palette[ch] then ok = false end end
  check(ok, "every cell of the map has a colour in the palette")
end
check(st("maphdr") == "The Shaman Wilds   25 x 25   you at 13,13 (the hall)   seed 20260827", "the heading: size, where you are, the seed (" .. st("maphdr") .. ")")
local w = st("wildlife")
check(at(w, "-- Wildlife abroad --") and at(w, "bear     @{info}  3@{}") and at(w, "raven    @{info} 10@{}") and at(w, "wolf     @{info}  6@{}") and at(w, "@{dim}54 in all@{}"),
      "live: the wildlife sentence over two framed lines is one list, with a total")
do
  local _, n = w:gsub("@{info}", "")
  check(n == 9, "nine kinds of wildlife (" .. n .. ")")
end
check(not at(st("skills"), "Wildlife") and at(st("skills"), "waiting for Guild.Skills"), "shmap's framed lines are not taken for shskills")
-- a click on the map
printed = {}
grid.onClick(12, 12, "X")
check(said("you, in the hall") and said("(13,13)") and not said("of you"), "a click on yourself says so, and that no H on the map puts the hall under you")
printed = {}
grid.onClick(19, 4, "^")
check(said("mountains") and said("(20,5)") and said("8 north, 7 east of you"), "a click says the terrain and how far it is (" .. tostring(printed[1]) .. ")")
printed = {}
grid.onClick(0, 24, "h")
check(said("hills") and said("12 south, 12 west of you"), "south and west likewise")
-- a second shmap replaces the first: you have moved, the hall shows, the wildlife is kept until its own lines come
screen("-~*  The Shaman Wilds                                     *~-")
screen(". . f . . ")
screen(". X H . . ")
screen("h h h h h")
screen("a line of words that is no grid row")
screen("x y")
screen("North is up. Seed 5.")
fire_timers()
check(st("map") == "..f..\n.XH..\nhhhhh" and st("maphdr") == "The Shaman Wilds   3 x 5   you at 2,2   seed 5", "a new map replaces the old; a row with or without the trailing space (" .. st("maphdr") .. ")")
check(at(st("wildlife"), "54 in all") ~= nil, "the wildlife stays until the new sentence arrives")
-- what X stands on: an earlier map of the same seed and size showed that cell
screen("-~*  The Shaman Wilds                                     *~-")
screen(". . X . . "); screen(". . H . . "); screen("h h h h h "); screen("North is up. Seed 5."); fire_timers()
check(st("maphdr") == "The Shaman Wilds   3 x 5   you at 3,1 (forest)   seed 5", "a cell seen before is remembered under X (" .. st("maphdr") .. ")")
printed = {}
grid.onClick(2, 0, "X")
check(said("you, on forest"), "...and a click on yourself says it")
screen("-~*  The Shaman Wilds                                     *~-")
screen(". . f . . "); screen(". . X . . "); screen("h h h h h "); screen("North is up. Seed 5."); fire_timers()
check(at(st("maphdr"), "you at 3,2 (the hall)") ~= nil, "back on the hall: no H on the map again")
screen("-~*  The Shaman Wilds                                     *~-")
screen(". . X . . "); screen(". . H . . "); screen("h h h h h "); screen("North is up. Seed 6."); fire_timers()
check(st("maphdr") == "The Shaman Wilds   3 x 5   you at 3,1   seed 6", "another seed is another land: nothing is remembered across it")
screen("-~*  The Shaman Wilds                                     *~-")
screen(". . f . . "); screen(". X H . . "); screen("h h h h h "); screen("North is up. Seed 5."); fire_timers()
screen("-~*  Wildlife abroad: elk x2                               *~-")
screen("-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-~*~-")
fire_timers()
check(at(st("wildlife"), "elk      @{info}  2@{}") and at(st("wildlife"), "@{dim}2 in all@{}") and not at(st("wildlife"), "bear"), "...and then replaces it")
-- outside a map, grid-looking lines and the closing line change nothing
local keep = st("map")
screen("-~*  The Shaman Wilds                                     *~-")
screen("^ ^ ^ ^ ^ ")
screen("-~*  The Shaman Wilds                                     *~-")
screen("= = = = = "); screen("North is up. Seed 7."); fire_timers()
check(st("map") == "=====", "a map heading in the middle of a map starts the map over")
keep = st("map")
screen("f f f f f"); screen("North is up. Seed 9."); fire_timers()
check(st("map") == keep, "rows with no map heading before them are not a map")
screen("-~*  The Shaman Wilds                                     *~-")
screen(". . . . . "); screen(". . . "); screen(". . . . . . . "); screen("North is up. Seed 9."); fire_timers()
check(st("map") == ".....", "a row of another width than the first is left out")
for _, fn in ipairs(connect_hooks) do fn() end
fire_timers()
check(st("map") == "" and at(st("maphdr"), "no map yet"), "a new connection drops the map")

-- 18. the mark follows you between two shmaps (dead reckoning on Room.Info; the room
-- payloads are MADE UP in Room.Info's real shape - no capture has a walk in the wilds)
local function room(num, name, exits, area)
  gmcp("Room.Info", string.format('{ "exits": { %s }, "area": "%s", "name": "%s", "num": %d }', exits or "", area or "Shaman Wilds", name, num))
  fire_timers()
end
local function typed(c) for _, fn in ipairs(command_hooks) do fn(c) end end
local function small_map(l1, l2, l3, seed)
  screen("-~*  The Shaman Wilds                                     *~-")
  screen(l1); screen(l2); screen(l3); screen("North is up. Seed " .. (seed or 5) .. "."); fire_timers()
end
fresh_client(); dofile(PLUGIN); fire_timers()
check(#command_hooks == 1, "the plugin listens to the command line for directions")
room(100, "The Shaman Guild Hall", '"n": 101, "e": 102, "inside": 60546')
check(st("map") == "", "a room before any map moves nothing")
small_map("f f f f f ", "h h X h h ", "^ ^ ^ ^ ^ ")
check(st("maphdr") == "The Shaman Wilds   3 x 5   you at 3,2 (the hall)   seed 5", "the map, you on the hall")
-- a step whose direction the exits give
room(101, "A forest", '"s": 100, "n": 0')
check(st("map") == "ffXff\nhhHhh\n^^^^^" and st("maphdr") == "The Shaman Wilds   3 x 5   you at 3,1 (forest)   seed 5   - followed 1 step",
      "north by the exit that leads there: the mark moves, the hall shows again (" .. st("maphdr") .. ")")
-- a step whose exit carries no number: the direction typed decides
typed("e"); room(103, "A forest", '"w": 0, "e": 0')
check(st("map") == "fffXf\nhhHhh\n^^^^^" and at(st("maphdr"), "you at 4,1 (forest)") and at(st("maphdr"), "followed 2 steps"), "east as typed, where the exits carry no room numbers")
typed("southwest"); room(104, "The Shaman Guild Hall", '"n": 101')
check(st("map") == "fffff\nhhXhh\n^^^^^" and at(st("maphdr"), "you at 3,2 (the hall)"), "a long direction word, and the hall is the hall again")
-- the same room again (a look) is no step; a typed direction is used once
typed("s"); room(104, "The Shaman Guild Hall", '"n": 101')
check(at(st("maphdr"), "you at 3,2") and at(st("maphdr"), "followed 3 steps"), "the same room number is not a step")
room(105, "Hills", '"e": 0')
check(at(st("maphdr"), "- you have moved: Refresh") and st("map") == "fffff\nhhXhh\n^^^^^", "a move with no direction to read is not guessed: the heading asks for a refresh")
typed("w"); room(106, "Hills", '"e": 0')
check(st("map") == "fffff\nhhXhh\n^^^^^", "...and nothing is moved while the position is lost")
-- arriving in the hall puts the mark back on it
room(100, "The Shaman Guild Hall", '"n": 101')
check(not at(st("maphdr"), "you have moved") and at(st("maphdr"), "you at 3,2 (the hall)"), "arriving in the hall finds the position again")
-- off the edge of the map
typed("s"); room(107, "Mountains", '"n": 0')
typed("s"); room(108, "Beyond", '"n": 0')
check(at(st("maphdr"), "you have moved: Refresh") and st("map") == "fffff\nhhHhh\n^^X^^", "a step off the map's edge is not drawn")
-- a fresh shmap always wins
small_map("f f f f f ", "h h H h h ", "^ X ^ ^ ^ ")
check(st("maphdr") == "The Shaman Wilds   3 x 5   you at 2,3 (mountains)   seed 5", "a new shmap sets the mark and clears the count (" .. st("maphdr") .. ")")
-- outside the wilds nothing follows; coming back in by a non-direction does not either
typed("n"); room(200, "Aula Shamanorum", '"out": 100', "Shaman Hall")
typed("n"); room(109, "Hills", '"s": 0')
check(st("maphdr") == "The Shaman Wilds   3 x 5   you at 2,3 (mountains)   seed 5", "a room of another area, and the step that comes back from it, move nothing")
-- a cell you stood on that no map has shown bare
fresh_client(); dofile(PLUGIN); fire_timers()
room(300, "Hills", '"e": 301')
small_map("f f f f f ", "h X h H h ", "^ ^ ^ ^ ^ ", 8)
room(301, "Hills", '"w": 300')
check(st("map") == "fffff\nh?XHh\n^^^^^" and grid ~= nil and grid.palette["?"] ~= nil, "the cell left behind is '?' when no map has shown what is there")
room(300, "Hills", '"e": 301')
check(st("map") == "fffff\nhXhHh\n^^^^^" and at(st("maphdr"), "you at 2,2   seed 8"), "...and walking back onto it is still not knowing it")

-- the exit that leads there is believed over what was typed; exit names may be long; a look is no step
small_map("f f f f f ", "h X h H h ", "^ ^ ^ ^ ^ ", 8)
room(300, "Hills", '"north": 310, "e": 301')
typed("e"); room(310, "A forest", '"south": 300')
check(st("map") == "fXfff\nh?hHh\n^^^^^", "the exit that leads to the new room wins over the direction typed, and 'north' is n")
typed("e"); room(310, "A forest", '"south": 300')
check(st("map") == "fXfff\nh?hHh\n^^^^^" and at(st("maphdr"), "followed 1 step"), "the same room again is a look, not a step, whatever was typed")

-- 19. the Session tab: GXP earned, per round, per fight, per hour, by category
do
  local function skills(g0, g2, g5, lv0)
    gmcp("Guild.Skills", cats_msg(g0, lv0 or 0, g2, 0, g5, 0)); fire_timers()
  end
  local function combat(who, rounds, hp)
    gmcp("Char.Combat", string.format('{ "target": "%s", "rounds": %d, "attacker": "%s", "attacker_hp": %d }', who == "" and "" or "you", rounds, who, hp or 50)); fire_timers()
  end
  local function ses() return st("session") end
  local function fights() return st("session_fights") end
  local resetbtn
  fresh_client(); dofile(PLUGIN); fire_timers()
  for _, w in ipairs(panel.tabs[6].widgets) do if w.type == "buttonrow" then resetbtn = w.buttons[1] end end
  check(at(ses(), "waiting for Guild.Skills") and resetbtn and resetbtn.text == "Reset session",
        "before the feed the tab waits; it has a Reset button")
  gmcp("Guild.State", '{ "guild": "shaman", "full": 1, "guild_age": 100, "combat_age": 40, "gp1": 5, "gp1_max": 5 }'); fire_timers()
  skills(100, 300, 7)
  check(at(ses(), "GXP earned   @{success}0@{}") and at(ses(), "Per round    -") and at(ses(), "over 0 fights") and not at(ses(), "By category"),
        "the first pools seen are where counting starts: nothing earned yet")
  -- a fight: three rounds, GXP in two categories
  combat("A Stonedowner Farmer", 0, 100)
  CLOCK = CLOCK + 2; combat("A Stonedowner Farmer", 1); skills(102, 300, 7)
  CLOCK = CLOCK + 2; combat("A Stonedowner Farmer", 2); skills(105, 307, 7)
  check(at(ses(), "-- This fight --") and at(ses(), "A Stonedowner Farmer\n  @{dim}round @{}2@{dim}   gxp @{}@{success}12@{}@{dim}   per round @{}6.0"),
        "the fight in hand: its rounds, its GXP, per round")
  check(at(ses(), "GXP earned   @{success}12@{}") and at(ses(), "Per round    6.0@{dim}   over 2 rounds@{}") and at(ses(), "Per fight    -@{dim}   over 0 fights@{}"),
        "the totals count the fight in hand's rounds; per fight waits for one to end (" .. line_of(ses(), "Per fight") .. ")")
  CLOCK = CLOCK + 2; combat("A Stonedowner Farmer", 3); skills(106, 307, 7)
  gmcp("Guild.State", '{ "guild": "shaman", "guild_age": 106, "combat_age": 46 }')
  combat("", 0, 0)
  CLOCK = CLOCK + 1; skills(110, 307, 7)        -- the kill's share lands after the fight has ended
  check(not at(ses(), "This fight") and at(ses(), "GXP earned   @{success}17@{}") and not at(ses(), "of it in fights"),
        "GXP landing just after a fight's end is still that fight's")
  check(at(ses(), "Per round    5.7@{dim}   over 3 rounds@{}") and at(ses(), "Per fight    17.0@{dim}   over 1 fight@{}"), "per round and per fight (" .. line_of(ses(), "Per round") .. ")")
  check(at(line_of(fights(), "A Stonedowner Farmer   "), "     3     17     5.7") ~= nil, "the fight is listed with its rounds, GXP and rate (" .. line_of(fights(), "A Stonedowner Farmer   ") .. ")")
  check(at(ses(), "@{dim}   in combat 6s") ~= nil, "time in combat is the guild's own clock, counted from the first seen")
  -- by category: a bar of twenty cells that runs from a light ochre to a dark one
  do
    local FULL, EMPTY = "\u{2588}", "\u{2591}"
    local a, b = at(ses(), "De Bello Spirituali      10 "), at(ses(), "Magia Spiritualis         7 ")
    check(a and b and a < b, "by category, the biggest earner first (" .. line_of(ses(), "De Bello Spirituali      10 ") .. ")")
    local l0, l2 = line_of(ses(), "De Bello Spirituali      10 "), line_of(ses(), "Magia Spiritualis         7 ")
    local _, n0 = l0:gsub(FULL, ""); local _, n2 = l2:gsub(FULL, ""); local _, e0 = l0:gsub(EMPTY, "")
    check(n0 == 12 and e0 == 8 and n2 == 8 and at(l0, "@{dim}  59%@{}") and at(l2, " 41%"), "59% is twelve cells of twenty, 41% is eight, the rest dim (" .. n0 .. "/" .. e0 .. "/" .. n2 .. ")")
    local function shades(l)
      local out = {}
      for hex in l:gmatch("@{#(%x%x%x%x%x%x)}" .. FULL) do out[#out + 1] = hex end
      return out
    end
    local s0, s2 = shades(l0), shades(l2)
    local darker = #s0 == 12 and #s2 == 8
    for i = 2, #s0 do if tonumber(s0[i], 16) >= tonumber(s0[i - 1], 16) then darker = false end end
    check(darker and s0[1] == "F6E7A9" and s2[1] == "F6E7A9" and s0[8] == s2[8] and s0[12] ~= "8A650A",
          "each cell has its own step of the gradient: a bar starts light and every cell on is darker, so a fuller bar reaches a darker ochre")
    check(not at(ses(), "#####") and panel.tabs[6].widgets[2].type == "text", "no '#' bars, and no gauges: the bars are in the text")
  end
  skills(110, 100307, 7)
  do
    local l0, l2 = line_of(ses(), "De Bello Spirituali      10 "), line_of(ses(), "Magia Spiritualis   100,007 ")
    local _, n0 = l0:gsub("\u{2588}", ""); local _, n2 = l2:gsub("\u{2588}", "")
    check(n0 == 1 and n2 == 20 and at(l2, "@{#8A650A}") and not at(l2, "\u{2591}"), "a full bar ends on the darkest cell; a sliver still shows one (" .. n0 .. "/" .. n2 .. ")")
  end
  resetbtn.action(); skills(100, 300, 7)
  combat("A Stonedowner Farmer", 0, 100); combat("A Stonedowner Farmer", 1); skills(102, 300, 7)
  combat("A Stonedowner Farmer", 2); skills(105, 307, 7); combat("A Stonedowner Farmer", 3); skills(106, 307, 7)
  gmcp("Guild.State", '{ "guild": "shaman", "guild_age": 106, "combat_age": 46 }'); combat("", 0, 0); skills(110, 307, 7)
  -- spending: the pool falls as a level is trained, and that is not earning
  CLOCK = CLOCK + 60; skills(1, 307, 7, 1)
  check(at(ses(), "GXP earned   @{success}17@{}") ~= nil, "a pool that falls (training) takes nothing off what was earned")
  skills(4, 307, 7, 1)
  check(at(ses(), "GXP earned   @{success}20@{}") and at(ses(), "@{dim}   17 of it in fights@{}"), "...and earning goes on from the new pool; GXP outside a fight is counted but not as a fight's")
  -- per hour
  CLOCK = 1796500000 + 3600
  gmcp("Guild.State", '{ "guild": "shaman", "guild_age": 3700, "combat_age": 640 }'); fire_timers()
  check(at(ses(), "Time         59m@{dim}   in combat 9m (17%)@{}") and at(ses(), "Per hour     20@{dim}   103 per hour of combat@{}"),
        "per hour over the session, and per hour of combat (" .. line_of(ses(), "Per hour") .. " / " .. line_of(ses(), "Time  ") .. ")")
  -- a second mob straight after the first, with no pause between them, is a second fight
  combat("Lena", 0, 100); combat("Lena", 4); skills(8, 307, 7, 1)
  combat("Atiaran", 0, 100); combat("Atiaran", 2); skills(8, 307, 9, 1)
  check(at(ses(), "over 2 fights") and at(ses(), "-- This fight --@{}\nAtiaran") and at(line_of(fights(), "Lena   "), "     4      4     1.0"), "a new attacker's name closes the fight before it")
  check(at(ses(), "Per fight    10.5@{dim}   over 2 fights@{}") ~= nil, "per fight is over the fights that have ended; the one in hand is not in it (" .. line_of(ses(), "Per fight") .. ")")
  combat("", 0, 0)
  do
    local a, l, f = at(fights(), "Atiaran   "), at(fights(), "Lena   "), at(fights(), "A Stonedowner Farmer   ")
    check(a and l and f and a < l and l < f, "the last fights, newest first")
  end
  -- more than eight fights: the list keeps eight, the totals keep all
  for i = 1, 9 do combat("Mob " .. i, 0, 100); combat("Mob " .. i, 1); combat("", 0, 0) end
  do
    local _, n = fights():gsub("\nMob %d", "")
    check(n == 8 and not at(fights(), "Atiaran") and at(ses(), "over 12 fights"), "eight fights listed, twelve counted")
  end
  -- another guild's fights are not a shaman's session
  resetbtn.action()
  check(at(ses(), "GXP earned   @{success}0@{}") and at(ses(), "over 0 fights") and fights() == "" and not at(ses(), "By category") and at(ses(), "Time         0s"), "Reset starts the session over")
  skills(9, 307, 9, 1)
  check(at(ses(), "GXP earned   @{success}1@{}") ~= nil, "...from the pools as they stand, so nothing is counted twice")
  for _, fn in ipairs(connect_hooks) do fn() end
  fire_timers()
  combat("A Wolf", 3)
  check(at(ses(), "waiting for Guild.Skills") ~= nil, "a new connection starts over: the tab waits again")
  gmcp("Guild.State", '{ "guild": "shaman", "full": 1, "guild_age": 1, "combat_age": 0 }'); skills(0, 0, 0)
  check(not at(ses(), "This fight") and at(ses(), "over 0 rounds"), "a fight seen before any shaman message was not taken up")
end

print(string.format("shaman_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
