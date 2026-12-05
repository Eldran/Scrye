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
local printed, gmcp_hooks, aliases, state, panel, timers, next_id

local function fresh_client()
  printed, gmcp_hooks, aliases = {}, {}, {}
  state, panel, timers, next_id = {}, nil, {}, 0
  scrye = {
    id = "3s-shaman",
    print = function(x) printed[#printed + 1] = tostring(x) end,
    json = { decode = decode },
    onGmcp = function(pkg, fn) gmcp_hooks[#gmcp_hooks + 1] = { pkg = pkg, fn = fn } end,
    addAlias = function(a) aliases[#aliases + 1] = a end,
    addPanel = function(pn) panel = pn end,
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
check(panel ~= nil and panel.title == "Shaman" and #panel.tabs == 4, "the panel has four tabs")
do
  local known = { value = 1, text = 1, label = 1, gauge = 1, list = 1, table = 1, buttonrow = 1, input = 1, row = 1 }
  local bad = 0
  for _, t in ipairs(panel.tabs) do for _, w in ipairs(t.widgets) do if not known[w.type] or not w.bind then bad = bad + 1 end end end
  check(bad == 0, "every widget has a type the host knows and a bind")
end

-- 2. Guild.State
gmcp("Guild.State", STATE); fire_timers()
local s = st("status")
check(at(s, "-- Kuben the Spirit-Touched --") and at(s, "Rank         Initiatus") and at(s, "Subguild     Ursus"), "title, rank and subguild")
check(at(s, "Guild level  12") and at(s, "Spirits      5"), "guild level and spirits learned")
check(at(line_of(s, "Vis Terrae"), "@{success}########@{}@{dim}..@{}") and at(line_of(s, "Vis Terrae"), "@{success}800@{}@{dim} / 1,000@{}"),
      "pool 1 under the server's name: 80% is eight green cells (" .. line_of(s, "Vis Terrae") .. ")")
check(at(line_of(s, "Vis Caeli"), "@{error}###@{}") and at(line_of(s, "Vis Caeli"), "@{error}150@{}@{dim} / 600@{}"), "pool 2 at 25% is red (" .. line_of(s, "Vis Caeli") .. ")")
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
check(at(line_of(s, "Vis Terrae"), "@{warning}####@{}") and at(s, "Fervor       55") and at(s, "Rank         Initiatus"), "a delta changes what it carries and keeps the rest")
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
check(at(p, "Scutum Spiritale") ~= nil, "an id that is already a name is left as it came")
check(at(st("status"), "Powers       @{success}1 running@{}") ~= nil, "...and the status count follows")
gmcp("Guild.Powers", '{ "guild": "shaman", "powers": [ { "id": "aaa", "k": 0, "on": 0, "m": 0 }, { "id": "zzz", "k": 0, "on": 1, "m": 0 } ] }'); fire_timers()
check(at(st("powers"), "Zzz") < at(st("powers"), "Aaa"), "running comes before the alphabet")
gmcp("Guild.Powers", '{ "guild": "shaman", "full": 1, "powers": [] }'); fire_timers()
check(at(st("powers"), "(no powers trained yet)") ~= nil, "no powers and no party: says so")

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
check(at(line_of(st("status"), "Companions"), "Companions   1@{dim}   bond cap 2@{}") ~= nil, "a spirit in the list is counted, the cap kept")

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
check(hc and hp and hc < hp and not at(k, "Skills by category"), "skill help alone: the skills under their categories, no table without Guild.Skills")
do
  local n = 0
  for l in k:sub(hc, hp - 1):gmatch("[^\n]+") do if l:find("click=shaman skill 0 ", 1, true) then n = n + 1 end end
  check(n == 9, "live: the nine combat skills, one line and one link each (" .. n .. ")")
end
check(at(k, "Custodio") < at(k, "Depellere") and at(k, "Vis Terrae") < at(k, "Vitare") and at(k, "Vitare") < hp, "skills by name inside a category")
check(at(k, "Agnosce", hp) and at(k, "Agnosce", hp) < at(k, "Duritia Ursi", hp) and at(k, "Furor", hp) < at(k, "Ictus Gravis", hp)
      and at(k, "Ictus Gravis", hp) < at(k, "Mordere", hp), "category 1 is one list out of three packages")
check(at(line_of(k, "click=shaman skill 0 Vitare"), "@{info,menu=Train Vitare|shtrain Vitare,rclick=shtrain Vitare,click=shaman skill 0 Vitare}Vitare@{}") and at(line_of(k, "click=shaman skill 0 Vitare"), "@{dim}Read the blow before it lands..@{}"),
      "a skill line: the link and the start of its text (" .. line_of(k, "click=shaman skill 0 Vitare") .. ")")
check(at(k, "menu=Train Lineas Telluris Nectere|shtrain Lineas Telluris Nectere,rclick=shtrain Lineas Telluris Nectere,click=shaman skill 2 Lineas Telluris Nectere}") ~= nil,
      "right-click trains: the whole name goes to shtrain, menu before rclick before click")
check(at(k, "click=shaman skill 0 Ictus Gravis}") and at(k, "click=shaman skill 1 Ictus Gravis}"), "the same name in two categories is two skills")
check(run_alias("shaman skill 0 Vis Terrae"), "the link's command is an alias")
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
check(at(k, "-- Ictus Gravis --") and at(k, "-- Ictus Gravis --") < at(k, "-- De Bello Spirituali --") and at(k, "Your companion finds the killing seam.") and at(line_of(k, "@{dim}Comes Spiritualis@{}"), "Comes Spiritualis") and not at(k, "-- Vis Terrae --"),
      "another skill replaces the open one; the category picks the right Ictus Gravis")
run_alias("shaman skill 1 Ictus Gravis")
check(not at(st("skills"), "-- Ictus Gravis --"), "the same link again closes it")
run_alias("shaman skill 0 Vitare"); run_alias("shaman skill")
check(not at(st("skills"), "-- Vitare --"), "a bare 'shaman skill' closes it")
printed = {}
run_alias("shaman skill 3 Vitare")
check(said("no skill called 'Vitare'") and not at(st("skills"), "-- Vitare --"), "a skill that is not in that category opens nothing")
check(at(st("skills"), "the shared Earth/Sky chain") ~= nil, "an escaped slash is a slash")
gmcp("Guild.SkillHelp7", '{ "rows": [ "1|Bad,click=quit|x", "1|A@{error}t|y", "junk row", "1||z" ], "full": 1, "pages": 1, "guild": "shaman", "page": 1 }'); fire_timers()
k = st("skills")
check(not at(k, "shtrain Bad") and not at(k, "click=shaman skill 1 Bad") and at(k, "Bad,click=quit") and at(k, "A@@{error}t") and not at(k, "junk row"),
      "a name that could carry a command gets no link, @ is escaped, a malformed row is dropped")
check(not at(k, "Mordere") and at(k, "Furor"), "a package sent again replaces its own rows only")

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

print(string.format("shaman_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
