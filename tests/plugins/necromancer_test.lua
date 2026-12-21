-- Harness for 3s-necromancer. The payloads are the plugin's real input: every one marked
-- "capture" is taken verbatim from Biffen's two captures of 14 Dec 2026
-- (gmcp-fields-Biffen-20261214-010946.md - leaving the druids, joining the necromancers,
-- advancing from circle 2 to 9 - and gmcp-fields-Biffen-20261214-020239.md - circle 12,
-- powers memorized, a shadowsave set, 25 kills). What neither holds (a follower, a bloodkin,
-- a rage, a used power) is marked SYNTHETIC and follows the guild's own help page,
-- `info gmcp`. The druid messages are from the same capture: these package
-- names are shared by every guild.
--
--   lua5.4 necromancer_test.lua    (from anywhere; tests/plugins/run.sh runs them all, as CI does)

local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGIN = HERE .. "../../src/Scrye.App/plugins/3s-necromancer/main.lua"

local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end

-- ---- a small JSON reader ----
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

-- ---- the client, with a clock the test owns ----
local printed, gmcp_hooks, aliases, state, panel, timers, next_id
local clock = 1000000
local real_time = os.time
os.time = function(t) if t then return real_time(t) end return clock end

local function fresh_client()
  printed, gmcp_hooks, aliases = {}, {}, {}
  state, panel, timers, next_id = {}, nil, {}, 0
  clock = 1000000
  scrye = {
    id = "3s-necromancer",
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
local function st(k) return tostring(state["plugin.3s-necromancer." .. k] or "") end
local function said(pat)
  for _, l in ipairs(printed) do if l:find(pat, 1, true) then return true end end
  return false
end
local function line_of(text, needle)
  for l in text:gmatch("[^\n]+") do if l:find(needle, 1, true) then return l end end
  return ""
end
local function last_line_of(text, needle)
  local hit = ""
  for l in text:gmatch("[^\n]+") do if l:find(needle, 1, true) then hit = l end end
  return hit
end
local function at(text, needle, from) return text:find(needle, from or 1, true) end
-- the bar: how many cells are lit and how many are not
local FULL, EMPTY = "\u{2588}", "\u{2591}"
local function lit(line) return select(2, line:gsub(FULL, "")) end
local function unlit(line) return select(2, line:gsub(EMPTY, "")) end

-- ---- payloads ----
-- capture: the druid's, sent before the swap
local DR_STATE = '{ "will": 563, "ohp_max": 0, "raud_max": 3, "will_max": 563, "cadaver_max": 400, "pain_long": "You\'re unbothered", "full": 1, "cadaver": 0, "casting": "", "verdant": 0, "pain": "Unbothered", "cast_left": -1, "gxp_last": 0, "heal_ohp": 0, "nhp": 778, "guild": "druid", "essence_max": 0, "focus_max": 5, "essence": 0, "drench": "dry", "reservoir": 0, "raud": 0, "verdant_max": 400, "reservoir_max": 0, "gtnl": -2009, "heal_ahp": 0, "ohp": 0, "heal_nhp": 0, "focus": 5 }'
local DR_INFO  = '{ "joined": 1764959595, "rank": 10, "age": 4224, "tier": 0, "mind_triggers": [ ], "full": 1, "rank_title": "Querent", "glevel": 500, "mindscapes": 0, "guild": "druid", "combat_age": 0 }'
-- capture: the necromancer's
local STATE    = '{ "repower_pct": 0, "spfuse": 0, "glamors": 0, "death_favor": 0, "reagents": { "black_pearl": 0, "pine_needle": 0, "mandrake": 0, "bloodmoss": 0, "nightshade": 0, "goldenrod": 0, "ginseng": 0, "spider_web": 0 }, "deathsaves_max": 1, "np": 1, "protection": 0, "full": 1, "worth": 100, "globes_freeing": 0, "glamors_max": 5, "hp_gain": 785, "guild": "necromancer", "hpfuse_max": 100, "deathsaves": 1, "globes_open": 1320, "teleports_max": 1, "spfuse_max": 100, "veil": 0, "np_max": 10, "hpfuse": 0, "teleports": 0, "globes_max": 1320 }'
local STATE_D1 = '{ "hp_gain": 1, "np": 2, "guild": "necromancer" }'
local STATE_D2 = '{ "np": 9, "repower_pct": 1, "guild": "necromancer" }'
local STATE_D3 = '{ "repower_pct": 57, "guild": "necromancer", "death_favor": 862 }'
local INFO     = '{ "title": "Biffen the Neophyte", "join_date": "Sun Dec 13 17:52:31 2026", "explorer_bonus": "You have a small bonus from explored rooms.", "class": "jade", "sponsored": 0, "full": 1, "guild": "necromancer", "ordination_roman": "", "circle": 2, "shifted": 0, "sponsor": "TheFirst", "golden": 0, "circle_pct": "400.00", "quest_bonus": "You have a no bonus from quest points.", "form_string": "necro", "avenged": 0, "scribe_available": 0, "sponsored_remaining": 0 }'
local INFO_D1  = '{ "guild": "necromancer", "circle": 5, "circle_pct": "725.00" }'
local INFO_D2  = '{ "form_string": "reaper", "title": "Biffen, Reaper of the Scythe", "guild": "necromancer" }'
local INFO_D3  = '{ "guild": "necromancer", "circle": 9, "circle_pct": "88.89" }'
local COMBAT   = '{ "rage_prime": 0, "full": 1, "rage_state": "", "enemy_condition": "", "enemy": "", "rage_pct": 0, "guild": "necromancer" }'
local BLOOD    = '{ "bonded": 0, "full": 1, "guild": "necromancer" }'
local UNDEAD   = '{ "full": 1, "familiar_name": "a sparrow", "follower_state": "none", "corpses": 0, "guild": "necromancer", "familiar_kind": "sparrow" }'
local CD_P1    = '{ "powers": [ { "available": 1, "charges": 0, "form_locked": 0, "name": "Daemon Graft" }, { "available": 1, "charges": 0, "form_locked": 0, "name": "Create Embalming Kit" }, { "available": 1, "charges": 0, "form_locked": 0, "name": "Spiritgrasp" }, { "available": 1, "charges": 0, "form_locked": 0, "name": "Funeral Pyre" }, { "available": 1, "charges": 0, "form_locked": 0, "name": "Cryptwalk" }, { "available": 1, "charges": 0, "form_locked": 0, "name": "Unholy Ground" } ], "full": 1, "pages": 2, "guild": "necromancer", "page": 1 }'
local CD_P2    = '{ "powers": [ { "available": 1, "charges": 0, "form_locked": 0, "name": "Revenant" }, { "available": 1, "charges": 2, "form_locked": 0, "name": "Invoke Prime" }, { "available": 1, "charges": 0, "form_locked": 0, "name": "Diurnum\\/Nocturnum\\/Prime" }, { "until": 0, "available": 1, "charges": 0, "form_locked": 0, "name": "Corpsecion" }, { "available": 1, "charges": 1, "form_locked": 0, "name": "Deathsaves" } ], "full": 1, "pages": 2, "guild": "necromancer", "page": 2 }'
local CD_D1    = '{ "guild": "necromancer", "powers": [ { "available": 1, "charges": 2, "form_locked": 0, "name": "Deathsaves" } ] }'
local POWERS   = '{ "full": 1, "globes_freeing": 0, "globes_open": 1320, "memorized": [ ], "guild": "necromancer", "globes_max": 1320 }'
local POWERS_D = '{ "globes_open": 1740, "guild": "necromancer", "globes_max": 1740 }'
local KILLS    = '{ "logged": 0, "total": 0, "full": 1, "kills": [ ], "guild": "necromancer" }'
local TRIG     = '{ "gbrief": "off", "gscan": 0, "full": 1, "hscan": "none", "highlight": 0, "gore": 0, "guild": "necromancer", "wimpy": 50 }'
local TRIG_D   = '{ "guild": "necromancer", "comtrance": "invoke edged" }'

local function login()
  gmcp("Guild.State", STATE); gmcp("Guild.Info", INFO); gmcp("Guild.Combat", COMBAT)
  gmcp("Guild.Blood", BLOOD); gmcp("Guild.Undead", UNDEAD)
  gmcp("Guild.Cooldowns", CD_P1); gmcp("Guild.Cooldowns", CD_P2)
  gmcp("Guild.Powers", POWERS); gmcp("Guild.Kills", KILLS); gmcp("Guild.Triggers", TRIG)
  fire_timers()
end

-- 1. nothing yet
fresh_client(); dofile(PLUGIN)
check(at(st("status"), "waiting for Guild.State") and at(st("powers"), "waiting for Guild.Cooldowns")
      and at(st("undead"), "waiting for Guild.Undead") and at(st("setup"), "waiting for Guild.Triggers"), "empty: every tab waits")
check(at(st("summary"), "waiting") ~= nil, "empty: summary waits")
check(panel ~= nil and panel.title == "Necromancer" and #panel.tabs == 4 and panel.tabs[2].title == "Powers"
      and panel.tabs[3].title == "Undead", "the panel has four tabs")
do
  local known = { value = 1, text = 1, label = 1, gauge = 1, list = 1, table = 1, buttonrow = 1, input = 1, row = 1 }
  local bad, binds = 0, {}
  for _, t in ipairs(panel.tabs) do for _, w in ipairs(t.widgets) do
    if not known[w.type] or not w.bind then bad = bad + 1 end
    binds[w.bind or "?"] = true
  end end
  check(bad == 0, "every widget has a type the host knows and a bind")
  local unset = 0
  for b in pairs(binds) do if state[b] == nil then unset = unset + 1 end end
  check(unset == 0, "every bind is a state key the plugin writes")
end

-- 2. another guild's packages are not a necromancer's (the capture opens as a druid)
gmcp("Guild.State", DR_STATE); gmcp("Guild.Info", DR_INFO); fire_timers()
check(at(st("status"), "waiting for Guild.State") and at(st("status"), "in the druid guild"), "druid messages are ignored, and the wait says why")
check(st("summary") == "in the druid guild", "summary names the other guild (" .. st("summary") .. ")")
check(not at(st("status"), "Querent") and not at(st("setup"), "cadaver") and not at(st("setup"), "will"), "nothing of the druid's leaks in")

-- 3. joining the necromancers: the whole messages
login()
local s = st("status")
check(not at(s, "druid"), "after the swap the other-guild note is gone")
check(at(s, "-- Necromancer --") and at(s, "Biffen the Neophyte"), "heading and title")
check(at(line_of(s, "Form  "), "necro") and at(line_of(s, "Form  "), "jade"), "form and class (" .. line_of(s, "Form  ") .. ")")
check(at(line_of(s, "Circle  "), "Circle       2") and not at(line_of(s, "Circle  "), "ordination"), "circle 2, no ordination while it is empty")
check(lit(line_of(s, "To the next")) == 10 and at(line_of(s, "To the next"), "400.0%") and at(line_of(s, "To the next"), "enough to advance"),
      "circle_pct 400.00 is a full bar and enough to advance (" .. line_of(s, "To the next") .. ")")
check(at(line_of(s, "To the next"), "4x this level's gxp"), "400% is the gxp of four levels like this one")
check(lit(line_of(s, "Necro points")) == 1 and at(line_of(s, "Necro points"), "@{error}1@{}@{#D6E2F2} / 10@{}"), "np 1 of 10 (" .. line_of(s, "Necro points") .. ")")
check(lit(line_of(s, "Globes open")) == 10 and at(line_of(s, "Globes open"), "1,320@{}@{#D6E2F2} / 1,320") and not at(line_of(s, "Globes open"), "freeing"),
      "globes 1,320 of 1,320, none freeing")
check(at(line_of(s, "Necro points"), "@{#1F5A3C}" .. FULL) and at(line_of(s, "Globes open"), "@{#4A1F7A}" .. FULL), "the pools have their own colours")
check(lit(line_of(s, "Repower")) == 0 and at(line_of(s, "Repower"), "0%") and not at(line_of(s, "Repower"), "#D6E2F2"), "repower 0%, no time yet")
check(at(line_of(s, "Fuse  "), "0 / 100") and at(line_of(s, "Regen  "), "+785 hp"), "fuses and regen")
check(at(line_of(s, "Wards  "), "Worth @{}100") and at(line_of(s, "Wards  "), "Protection @{}0") and at(line_of(s, "Wards  "), "Veil @{}0"), "worth, protection, veil (" .. line_of(s, "Wards  ") .. ")")
check(at(s, "-- Charges --") and at(line_of(s, "Teleports"), "@{warning}0@{}@{#D6E2F2} / 1@{}") and at(line_of(s, "Glamors"), "@{warning}0@{}@{#D6E2F2} / 5@{}")
      and at(line_of(s, "Deathsaves"), "@{success}1@{}@{#D6E2F2} / 1@{}") and at(line_of(s, "Death favor"), "Death favor  0"), "charges: none left is amber")
check(not at(s, "-- Fight --"), "no fight block while Guild.Combat names nobody")
check(at(s, "-- Reagents --") and at(line_of(s, "black pearl"), "mandrake") and at(line_of(s, "goldenrod"), "spider web")
      and at(line_of(s, "black pearl"), "@{dim}black pearl      0@{}"), "reagents: eight in two columns, none held is dim (" .. line_of(s, "black pearl") .. ")")
check(st("summary") == "Circle 2   NP 1/10   Globes 1,320/1,320   Repower 0%", "summary (" .. st("summary") .. ")")

-- 4. the Powers tab: two pages make one list, in page order
local p = st("powers")
check(at(p, "-- Repower powers --") and at(p, "11 of 11 ready"), "cooldowns: eleven powers from two pages (" .. line_of(p, "ready@{}") .. ")")
check(at(p, "Daemon Graft") and at(p, "Deathsaves") and at(p, "Daemon Graft") < at(p, "Revenant") and at(p, "Revenant") < at(p, "Deathsaves"), "cooldowns: page 1 before page 2")
check(at(p, "Diurnum/Nocturnum/Prime"), "cooldowns: a name with slashes")
check(at(line_of(p, "Invoke Prime"), "@{success}ready@{}") and at(line_of(p, "Invoke Prime"), "2 charges") and at(line_of(p, "Deathsaves "), "1 charge@{}")
      and not at(line_of(p, "Daemon Graft"), "charge"), "cooldowns: charges only where there are some")
check(not at(line_of(p, "Corpsecion"), "back in"), "cooldowns: until 0 is no clock")
check(at(p, "-- Memorized --") and at(p, "nothing memorized this cycle") and at(line_of(p, "Globes open"), "1,320"), "powers: nothing memorized, the globes")
-- a page set is not applied until its last page
fresh_client(); dofile(PLUGIN)
gmcp("Guild.Cooldowns", CD_P1); fire_timers()
check(at(st("powers"), "waiting for Guild.Cooldowns"), "cooldowns: page 1 alone shows nothing")
gmcp("Guild.Cooldowns", CD_P2); fire_timers()
check(at(st("powers"), "11 of 11 ready"), "cooldowns: page 2 completes the set")

-- 5. a delta carries only the row that changed: it is merged by name, the rest stay
fresh_client(); dofile(PLUGIN); login()
gmcp("Guild.Cooldowns", CD_D1); fire_timers()
p = st("powers")
check(at(p, "11 of 11 ready") and at(p, "Daemon Graft") and at(p, "Corpsecion"), "delta: the other ten powers are still there")
check(at(line_of(p, "Deathsaves "), "2 charges"), "delta: Deathsaves now holds 2 (" .. line_of(p, "Deathsaves ") .. ")")
check(select(2, p:gsub("Deathsaves", "")) == 1, "delta: the row is replaced, not added again")
-- SYNTHETIC: a power is used, another is form-locked, Corpsecion carries its reset time, a new one appears
clock = 1797210000                         -- a real clock time, so `until` reads as one
gmcp("Guild.Cooldowns", '{ "guild": "necromancer", "powers": [ { "available": 0, "charges": 0, "form_locked": 0, "name": "Cryptwalk" }, { "available": 0, "charges": 0, "form_locked": 1, "name": "Revenant" }, { "until": ' .. (clock + 754) .. ', "available": 0, "charges": 0, "form_locked": 0, "name": "Corpsecion" }, { "available": 1, "charges": 0, "form_locked": 0, "name": "Bone Wall" } ] }')
fire_timers()
p = st("powers")
check(at(line_of(p, "Cryptwalk"), "@{warning}used@{}"), "a used power is amber")
check(at(line_of(p, "Revenant"), "@{dim}not in this form@{}"), "a form-locked power says so")
check(at(line_of(p, "Corpsecion"), "used") and at(line_of(p, "Corpsecion"), "12m 34s"), "Corpsecion: time until its reset (" .. line_of(p, "Corpsecion") .. ")")
gmcp("Guild.Cooldowns", '{ "guild": "necromancer", "powers": [ { "until": 90, "available": 0, "charges": 0, "form_locked": 0, "name": "Corpsecion" } ] }'); fire_timers()
check(at(line_of(st("powers"), "Corpsecion"), "back in @{}1m 30s"), "Corpsecion: a small number is the seconds left (" .. line_of(st("powers"), "Corpsecion") .. ")")
gmcp("Guild.Cooldowns", '{ "guild": "necromancer", "powers": [ { "until": 1797200000, "available": 1, "charges": 0, "form_locked": 0, "name": "Corpsecion" } ] }'); fire_timers()
check(not at(line_of(st("powers"), "Corpsecion"), "back in") and at(line_of(st("powers"), "Corpsecion"), "ready"), "Corpsecion: a reset time already past is no clock")
p = st("powers")
check(at(p, "Bone Wall") and at(p, "10 of 12 ready"), "a power not seen before is added (" .. line_of(p, "ready@{}") .. ")")
-- a whole set again replaces the list
gmcp("Guild.Cooldowns", CD_P1); gmcp("Guild.Cooldowns", CD_P2); fire_timers()
p = st("powers")
check(at(p, "11 of 11 ready") and not at(p, "Bone Wall") and at(line_of(p, "Cryptwalk"), "ready"), "full: 1 replaces - a row it omits is gone")

-- 6. deltas merge; the maxima and the reagents stay
gmcp("Guild.State", STATE_D1); gmcp("Guild.State", STATE_D2); fire_timers()
s = st("status")
check(at(line_of(s, "Necro points"), "@{success}9@{}@{#D6E2F2} / 10@{}") and lit(line_of(s, "Necro points")) == 9, "np 9 of 10 after two deltas")
check(at(line_of(s, "Regen  "), "+1 hp") and at(line_of(s, "Repower"), "1%") and at(line_of(s, "Globes open"), "1,320"), "regen, repower; the globes untouched")
check(at(s, "-- Reagents --") and at(s, "black pearl"), "the reagents block survives a delta")
-- SYNTHETIC: a reagent delta that names one reagent leaves the other seven
gmcp("Guild.State", '{ "guild": "necromancer", "reagents": { "mandrake": 12 } }'); fire_timers()
s = st("status")
check(at(line_of(s, "mandrake"), "@{text}mandrake        12@{}") and at(s, "spider web") and at(s, "nightshade"), "reagents: one moved, eight still listed (" .. line_of(s, "mandrake") .. ")")
-- the globes grow with the circle; Guild.Powers carries them (capture)
gmcp("Guild.Powers", POWERS_D); fire_timers()
check(at(line_of(st("powers"), "Globes open"), "1,320"), "Guild.State's globes win while it has them")
fresh_client(); dofile(PLUGIN)
gmcp("Guild.Powers", POWERS); gmcp("Guild.Powers", POWERS_D); gmcp("Guild.Info", INFO); fire_timers()
check(at(line_of(st("status"), "Globes open"), "1,740@{}@{#D6E2F2} / 1,740") and at(st("summary"), "Globes 1,740/1,740"), "globes from Guild.Powers when Guild.State has none (" .. st("summary") .. ")")

-- 7. advancing: circle 5, reaper, circle 9 at 88.89%
fresh_client(); dofile(PLUGIN); login()
gmcp("Guild.Info", INFO_D1); gmcp("Guild.Info", INFO_D2); fire_timers()
s = st("status")
check(at(s, "Biffen, Reaper of the Scythe") and not at(s, "Neophyte") and at(line_of(s, "Form  "), "reaper") and at(line_of(s, "Form  "), "jade"), "title and form follow, class stays")
check(at(line_of(s, "Circle  "), "Circle       5") and at(line_of(s, "To the next"), "725.0%"), "circle 5")
gmcp("Guild.Info", INFO_D3); fire_timers()
s = st("status")
check(at(line_of(s, "Circle  "), "Circle       9") and at(line_of(s, "To the next"), "88.9%") and lit(line_of(s, "To the next")) == 9
      and not at(line_of(s, "To the next"), "enough"), "circle 9 at 88.9%: not enough yet (" .. line_of(s, "To the next") .. ")")
check(at(st("summary"), "Circle 9"), "summary follows the circle")
-- second capture: gxp comes in at circle 12 - 120.83 is enough, but not twice over; 262.50 is
gmcp("Guild.Info", '{ "guild": "necromancer", "circle": 12, "circle_pct": "83.33" }')
gmcp("Guild.Info", '{ "guild": "necromancer", "circle_pct": "120.83" }'); fire_timers()
check(at(line_of(st("status"), "To the next"), "enough to advance") and not at(line_of(st("status"), "To the next"), "this level's gxp"), "120.8%: enough to advance, no multiple")
gmcp("Guild.Info", '{ "guild": "necromancer", "circle_pct": "262.50" }'); fire_timers()
check(at(line_of(st("status"), "To the next"), "262.5%") and at(line_of(st("status"), "To the next"), "2x this level's gxp"), "262.5%: twice this level's gxp (" .. line_of(st("status"), "To the next") .. ")")
-- SYNTHETIC: an ordination
gmcp("Guild.Info", '{ "guild": "necromancer", "ordination_roman": "III" }'); fire_timers()
check(at(line_of(st("status"), "Circle  "), "ordination @{}III"), "an ordination rank is shown beside the circle")

-- 8. the repower clock is timed from its own steps: one percent every 81 s
fresh_client(); dofile(PLUGIN); login()
do
  local pct = 0
  clock = clock + 40
  pct = 1; gmcp("Guild.State", '{ "repower_pct": 1, "guild": "necromancer" }'); fire_timers()
  check(not at(line_of(st("status"), "Repower"), "#D6E2F2"), "repower: one step is not a pace")
  for _ = 1, 4 do
    clock = clock + 81; pct = pct + 1
    gmcp("Guild.State", string.format('{ "repower_pct": %d, "guild": "necromancer", "death_favor": 900 }', pct))
  end
  fire_timers()
  -- at 5%: 95 steps of 81 s = 7,695 s = 2h 8m
  check(at(line_of(st("status"), "Repower"), "5%") and at(line_of(st("status"), "Repower"), "@{#D6E2F2}2h 8m@{}"), "repower: time left from the pace of the steps (" .. line_of(st("status"), "Repower") .. ")")
  check(at(line_of(st("powers"), "Repower  "), "2h 8m"), "repower: on the Powers tab too")
  -- a message that does not move it is not a step, and the time left runs down between steps
  clock = clock + 60
  gmcp("Guild.State", '{ "guild": "necromancer", "death_favor": 899 }'); fire_timers()
  check(at(line_of(st("status"), "Repower"), "2h 7m"), "repower: the time runs down between steps (" .. line_of(st("status"), "Repower") .. ")")
  -- the repower happens: the clock starts over and keeps its pace
  clock = clock + 21
  gmcp("Guild.State", '{ "repower_pct": 0, "guild": "necromancer" }'); fire_timers()
  check(lit(line_of(st("status"), "Repower")) == 0 and at(line_of(st("status"), "Repower"), "@{#D6E2F2}2h 15m@{}"), "repower: a turned clock keeps its pace (" .. line_of(st("status"), "Repower") .. ")")
  -- and it is timed afresh from the turn: two steps 40 s apart leave 98 x 40 s = 1h 5m
  for i = 1, 2 do
    clock = clock + 40
    gmcp("Guild.State", string.format('{ "repower_pct": %d, "guild": "necromancer" }', i))
  end
  fire_timers()
  check(at(line_of(st("status"), "Repower"), "@{#D6E2F2}1h 5m@{}"), "repower: timed from the turn, not from before it (" .. line_of(st("status"), "Repower") .. ")")
end
-- capture: late in the session
gmcp("Guild.State", STATE_D3); fire_timers()
check(lit(line_of(st("status"), "Repower")) == 6 and at(line_of(st("status"), "Repower"), "57%") and at(line_of(st("status"), "Death favor"), "862")
      and at(st("summary"), "Repower 57%"), "repower 57%, death favor 862")

-- 9. the Undead tab
fresh_client(); dofile(PLUGIN); login()
local u = st("undead")
check(at(u, "-- Undead --") and at(line_of(u, "Follower"), "@{dim}none@{}"), "no follower")
check(at(line_of(u, "Familiar"), "a sparrow") and not at(line_of(u, "Familiar"), "sparrow@{}"), "familiar: the kind is not said twice (" .. line_of(u, "Familiar") .. ")")
check(at(line_of(u, "Corpses"), "Corpses      0"), "corpses carried")
check(at(u, "-- Bloodkin --") and at(u, "no bond"), "no bloodkin")
check(at(u, "-- Recent kills --") and at(line_of(u, "Logged"), "Logged       0") and at(u, "no kills logged") and not at(u, "Class  "), "no kills")
-- SYNTHETIC: a follower, a bond with vitals, two kills, a memorized power
gmcp("Guild.Undead", '{ "guild": "necromancer", "follower_state": "a zombie follows you", "corpses": 3 }')
gmcp("Guild.Blood", '{ "bonded": 1, "full": 1, "guild": "necromancer", "name": "Mordra", "hp_pct": 80 }')
gmcp("Guild.Kills", '{ "logged": 2, "total": 41, "full": 1, "guild": "necromancer", "kills": [ { "mob": "a grave rat", "rounds": 4 }, "Friar Tuck" ] }')
gmcp("Guild.Powers", '{ "guild": "necromancer", "memorized": [ { "power": "Bone Spear", "count": 3 } ] }')
fire_timers()
u = st("undead")
check(at(line_of(u, "Follower"), "a zombie follows you") and at(line_of(u, "Familiar"), "a sparrow") and at(line_of(u, "Corpses"), "3"), "a follower; the familiar stays through the delta")
check(at(line_of(u, "Bonded"), "@{success}yes@{}") and at(line_of(u, "Name  "), "Mordra") and at(line_of(u, "Hp pct"), "80") and not at(u, "no bond"), "a bond lists what the bloodkin sends (" .. line_of(u, "Hp pct") .. ")")
check(at(line_of(u, "Logged"), "2") and at(line_of(u, "a grave rat"), "rounds 4") and at(u, "Friar Tuck") and not at(u, "no kills logged"), "kills: a row of a shape nobody has seen is still listed")
check(at(line_of(st("powers"), "Bone Spear"), "count 3") and not at(st("powers"), "nothing memorized"), "a memorized power of another shape is listed with what it carries")
-- a whole Guild.Blood without the bond drops the bloodkin's fields
gmcp("Guild.Blood", BLOOD); fire_timers()
check(at(st("undead"), "no bond") and not at(st("undead"), "Mordra"), "full: 1 drops the fields it omits")

-- 10. a fight (second capture): the enemy by the guild's short name, its condition step by step
gmcp("Guild.Combat", '{ "enemy": "Thing", "enemy_condition": "perfect", "guild": "necromancer" }'); fire_timers()
s = st("status")
check(at(s, "-- Fight --") and at(line_of(s, "Enemy  "), "@{error}Thing@{}") and at(line_of(s, "Enemy  "), "@{dim}perfect@{}") and not at(s, "Rage  "), "fight: the enemy, unhurt; no rage row without a rage (" .. line_of(s, "Enemy  ") .. ")")
gmcp("Guild.Combat", '{ "guild": "necromancer", "enemy_condition": "bruises" }'); fire_timers()
check(at(line_of(st("status"), "Enemy  "), "Thing") and at(line_of(st("status"), "Enemy  "), "@{warning}bruises@{}"), "fight: a condition delta keeps the enemy")
gmcp("Guild.Combat", '{ "guild": "necromancer", "enemy_condition": "bleeding" }'); fire_timers()
check(at(line_of(st("status"), "Enemy  "), "@{warning}bleeding@{}"), "fight: bleeding")
gmcp("Guild.Combat", '{ "guild": "necromancer", "enemy_condition": "emergency" }'); fire_timers()
check(at(line_of(st("status"), "Enemy  "), "@{success}emergency@{}"), "fight: emergency")
gmcp("Guild.Combat", '{ "guild": "necromancer", "enemy_condition": "Death" }'); fire_timers()
check(at(line_of(st("status"), "Enemy  "), "@{success}Death@{}"), "fight: Death")
gmcp("Guild.Combat", '{ "enemy": "", "enemy_condition": "", "guild": "necromancer" }'); fire_timers()
check(not at(st("status"), "-- Fight --"), "fight: over when the enemy is cleared")
-- SYNTHETIC: a rage, and a condition the guild has not used yet
gmcp("Guild.Combat", '{ "guild": "necromancer", "enemy": "Friar Tuck", "enemy_condition": "badly wounded", "rage_state": "frenzied", "rage_pct": 60, "rage_prime": 1 }'); fire_timers()
s = st("status")
check(at(s, "-- Fight --") and at(line_of(s, "Enemy  "), "@{error}Friar Tuck@{}") and at(line_of(s, "Enemy  "), "@{text}badly wounded@{}"), "fight: an unknown condition is shown plain")
check(lit(line_of(s, "Rage  ")) == 6 and at(line_of(s, "Rage  "), "frenzied") and at(line_of(s, "Rage  "), "prime"), "fight: rage (" .. line_of(s, "Rage  ") .. ")")
gmcp("Guild.Combat", COMBAT); fire_timers()
check(not at(st("status"), "-- Fight --"), "the fight block goes when the fight does")

-- 11. Setup: triggers, guild facts, and what has no row
local e = st("setup")
check(at(e, "-- Triggers --") and at(line_of(e, "Wimpy"), "@{info}50@{}") and not at(e, "Comtrance"), "wimpy 50; comtrance not sent yet")
check(at(line_of(e, "Display"), "hscan @{}@{dim}none@{}") and at(line_of(e, "Display"), "gbrief @{}@{dim}off@{}") and at(line_of(e, "Display"), "gore @{}@{dim}off@{}"), "toggles (" .. line_of(e, "Display") .. ")")
gmcp("Guild.Triggers", TRIG_D); fire_timers()
e = st("setup")
check(at(line_of(e, "Comtrance"), "@{info}invoke edged@{}") and at(line_of(e, "Wimpy"), "50"), "comtrance arrives as a delta, wimpy stays")
check(at(e, "-- Guild --") and at(line_of(e, "Sponsor"), "TheFirst") and at(line_of(e, "Joined"), "Sun Dec 13 17:52:31 2026")
      and at(line_of(e, "Explorer"), "small bonus"), "guild facts")
check(not at(e, "-- Also sent --"), "nothing unknown in the capture")
-- SYNTHETIC: a were form's cycle, which nobody has seen
gmcp("Guild.State", '{ "guild": "necromancer", "moon_phase": "waxing" }'); fire_timers()
e = st("setup")
check(at(e, "-- Also sent --") and at(line_of(e, "moon_phase"), "waxing"), "a field with no row is still shown, under its own name")
-- a whole Guild.State without it: gone again
gmcp("Guild.State", STATE); fire_timers()
check(not at(st("setup"), "moon_phase"), "and dropped when a full message omits it")

-- 11b. the second capture: memorized powers, the shadowsave, the kill list
fresh_client(); dofile(PLUGIN); login()
gmcp("Guild.Powers", '{ "globes_open": 1970, "guild": "necromancer", "globes_max": 1970 }')
gmcp("Guild.Powers", '{ "globes_open": 1955, "memorized": [ { "amount": 5, "tier": 3, "name": "protection" } ], "guild": "necromancer" }')
gmcp("Guild.Powers", '{ "globes_open": 1655, "memorized": [ { "amount": 100, "tier": 3, "name": "drain" }, { "amount": 5, "tier": 3, "name": "protection" } ], "guild": "necromancer" }')
gmcp("Guild.Powers", '{ "globes_open": 155, "memorized": [ { "amount": 600, "tier": 3, "name": "drain" }, { "amount": 5, "tier": 3, "name": "protection" } ], "guild": "necromancer" }')
fire_timers()
p = st("powers")
check(at(line_of(p, "drain  "), "tier @{}3") and at(line_of(p, "drain  "), "x 600@{}") and at(line_of(p, "protection  "), "x 5@{}"), "memorized: name, tier and amount (" .. line_of(p, "drain  ") .. ")")
check(select(2, p:gsub("protection", "")) == 1 and at(p, "drain  ") < at(p, "protection  ") and not at(p, "nothing memorized"), "memorized: each change is the whole list, not rows to add")
-- Guild.State still says 1,320 open from login; give it the same news, as the server does
gmcp("Guild.State", '{ "guild": "necromancer", "globes_open": 155, "globes_max": 1970 }'); fire_timers()
check(lit(line_of(st("powers"), "Globes open")) == 1 and at(line_of(st("powers"), "Globes open"), "@{error}155@{}@{#D6E2F2} / 1,970@{}"), "memorizing takes the globes (" .. line_of(st("powers"), "Globes open") .. ")")

gmcp("Guild.Triggers", '{ "gscan": 0, "gbrief": "off", "full": 1, "comtrance": "invoke edged", "highlight": 0, "hscan": "none", "gore": 0, "wimpy": 50, "guild": "necromancer" }'); fire_timers()
check(not at(st("setup"), "Shadowsave") and not at(st("setup"), "Deathguard"), "no shadowsave row until the server sends one")
gmcp("Guild.Triggers", '{ "shadowsave_pct": 90, "shadowsave_command": "drain", "shadowsave_hp": 1078, "guild": "necromancer" }'); fire_timers()
e = st("setup")
check(at(line_of(e, "Shadowsave"), "@{info}drain@{}") and at(line_of(e, "Shadowsave"), "below 1,078 hp") and at(line_of(e, "Shadowsave"), "(90%)"), "shadowsave: command, hp and percent on one row (" .. line_of(e, "Shadowsave") .. ")")
check(not at(e, "-- Also sent --") and not at(e, "shadowsave_pct") and at(line_of(e, "Wimpy"), "50") and at(line_of(e, "Comtrance"), "invoke edged"), "shadowsave: its three fields are not listed again as unknown")
-- SYNTHETIC: cleared, and a deathguard the same way
gmcp("Guild.Triggers", '{ "shadowsave_pct": 0, "shadowsave_command": "", "shadowsave_hp": 0, "deathguard_command": "cryptwalk", "deathguard_pct": 25, "guild": "necromancer" }'); fire_timers()
e = st("setup")
check(at(line_of(e, "Shadowsave"), "@{dim}not set@{}") and at(line_of(e, "Deathguard"), "@{info}cryptwalk@{}") and at(line_of(e, "Deathguard"), "below 25%"), "a cleared save says so; deathguard reads the same way (" .. line_of(e, "Deathguard") .. ")")

-- the kill list: four pages on every kill, the kills on three and the numbers on the fourth
local K1 = '{ "full": 1, "pages": 4, "guild": "necromancer", "kills": [ { "index": 1, "time": 1797207159, "class": 3715, "name": "Stonedowner Artisan" }, { "index": 2, "time": 1797207253, "class": 3710, "name": "Stonedowner Artisan" }, { "index": 3, "time": 1797207305, "class": 4015, "name": "Stonedowner Farmer" }, { "index": 4, "time": 1797207337, "class": 3820, "name": "Stonedowner Herder" }, { "index": 5, "time": 1797207367, "class": 3405, "name": "Stonedowner Shepherd" }, { "index": 6, "time": 1797207437, "class": 3410, "name": "Stonedowner Artisan" } ], "page": 1 }'
local K2 = '{ "full": 1, "pages": 4, "guild": "necromancer", "kills": [ { "index": 7, "time": 1797207473, "class": 4170, "name": "Stonedowner Herder" }, { "index": 8, "time": 1797207509, "class": 4020, "name": "Stonedowner Artisan" }, { "index": 9, "time": 1797207545, "class": 3635, "name": "Stonedowner Farmer" }, { "index": 10, "time": 1797207699, "class": 3970, "name": "Stonedowner Shepherd" }, { "index": 11, "time": 1797207745, "class": 3970, "name": "Stonedowner Farmer" }, { "index": 12, "time": 1797207785, "class": 3970, "name": "Stonedowner Farmer" } ], "page": 2 }'
local K3 = '{ "full": 1, "pages": 4, "guild": "necromancer", "kills": [ { "index": 13, "time": 1797207837, "class": 4305, "name": "Stonedowner Shepherd" }, { "index": 14, "time": 1797207871, "class": 3970, "name": "Stonedowner Farmer" }, { "index": 15, "time": 1797207905, "class": 4020, "name": "Stonedowner Farmer" } ], "page": 3 }'
local K4 = '{ "total": 58105, "logged": 15, "full": 1, "pages": 4, "page": 4, "guild": "necromancer" }'
gmcp("Guild.Kills", K1); gmcp("Guild.Kills", K2); gmcp("Guild.Kills", K3); fire_timers()
check(at(st("undead"), "no kills logged"), "kills: three pages of four show nothing yet")
gmcp("Guild.Kills", K4); fire_timers()
u = st("undead")
local function count(text, needle) return select(2, text:gsub(needle, "")) end
check(count(u, "Stonedowner") == 15 and at(line_of(u, "Logged"), "Logged       15"), "kills: fifteen rows from three pages, logged from the fourth")
check(at(line_of(u, "Class  "), "58,105") and at(line_of(u, "Class  "), "over the last 15") and at(line_of(u, "Class  "), "3,874"), "kills: total is the class of those listed, so an average is given (" .. line_of(u, "Class  ") .. ")")
check(at(u, os.date("%H:%M", 1797207905) .. "  @{}Stonedowner Farmer") and at(line_of(u, os.date("%H:%M", 1797207159)), "3,715"), "kills: time, name, class")
check(at(u, "4,020") < at(u, "3,715"), "kills: the newest is the top row")
-- the next kills: the same four pages without full, the whole list again, slid along
gmcp("Guild.Kills", '{ "pages": 4, "page": 1, "kills": [ { "index": 11, "time": 1797207745, "class": 3970, "name": "Stonedowner Farmer" }, { "index": 12, "time": 1797207785, "class": 3970, "name": "Stonedowner Farmer" }, { "index": 13, "time": 1797207837, "class": 4305, "name": "Stonedowner Shepherd" }, { "index": 14, "time": 1797207871, "class": 3970, "name": "Stonedowner Farmer" }, { "index": 15, "time": 1797207905, "class": 4020, "name": "Stonedowner Farmer" }, { "index": 16, "time": 1797209575, "class": 10640, "name": "Thing" }, { "index": 17, "time": 1797209632, "class": 1965, "name": "Growing Thing" } ], "guild": "necromancer" }')
gmcp("Guild.Kills", '{ "pages": 4, "page": 2, "kills": [ { "index": 18, "time": 1797209691, "class": 1685, "name": "Cur" }, { "index": 19, "time": 1797209751, "class": 10640, "name": "Big Thing" }, { "index": 20, "time": 1797209803, "class": 1575, "name": "Tiny Thing" }, { "index": 21, "time": 1797209863, "class": 1970, "name": "Small Organism" }, { "index": 22, "time": 1797209925, "class": 10640, "name": "Varmint" }, { "index": 23, "time": 1797209983, "class": 1685, "name": "Growing Creature" }, { "index": 24, "time": 1797210037, "class": 1500, "name": "Tiny Being" } ], "guild": "necromancer" }')
gmcp("Guild.Kills", '{ "pages": 4, "page": 3, "kills": [ { "index": 25, "time": 1797210095, "class": 1745, "name": "Growing Thing" } ], "guild": "necromancer" }')
fire_timers()
check(count(st("undead"), "Stonedowner") == 15 and not at(st("undead"), "Varmint"), "kills: an unfinished set changes nothing")
gmcp("Guild.Kills", '{ "total": 64280, "logged": 25, "pages": 4, "guild": "necromancer", "page": 4 }'); fire_timers()
u = st("undead")
check(count(u, "Stonedowner") == 5 and at(u, "Varmint") and at(u, "Tiny Being") and count(u, "Growing Thing") == 2, "kills: the list is replaced, not grown - still fifteen")
check(at(line_of(u, "Logged"), "25") and at(line_of(u, "Class  "), "64,280") and at(line_of(u, "Class  "), "4,285"), "kills: logged 25, class 64,280 (" .. line_of(u, "Class  ") .. ")")
check(at(u, "Growing Thing") < at(u, "Tiny Being") and at(line_of(u, "Big Thing"), "10,640"), "kills: the last kill made leads")

-- a login that sends Guild.Cooldowns whole in one message, with one power (second capture)
gmcp("Guild.Cooldowns", '{ "powers": [ { "available": 1, "charges": 2, "form_locked": 0, "name": "Deathsaves" } ], "full": 1, "guild": "necromancer" }'); fire_timers()
check(at(st("powers"), "1 of 1 ready") and not at(st("powers"), "Daemon Graft"), "cooldowns: an unpaged full message replaces the list too")

-- 11c. the third capture (19 Dec 2026): a follower raised and handed corpses, a second comtrance
fresh_client(); dofile(PLUGIN); login()
gmcp("Guild.Undead", '{ "full": 1, "familiar_name": "Bert", "follower_state": "none", "corpses": 17, "guild": "necromancer", "familiar_kind": "black raven" }'); fire_timers()
u = st("undead")
check(at(line_of(u, "Follower"), "@{dim}none@{}") and at(line_of(u, "Familiar"), "Bert") and at(line_of(u, "Familiar"), "black raven")
      and at(line_of(u, "Corpses"), "17@{dim} on you@{}") and not at(line_of(u, "Corpses"), "follower"), "17 corpses on you, a named familiar, no follower (" .. line_of(u, "Corpses") .. ")")
gmcp("Guild.Undead", '{ "guild": "necromancer", "follower_state": "unraised" }'); fire_timers()
check(at(line_of(st("undead"), "Follower"), "@{warning}not raised@{}"), "an unraised follower")
gmcp("Guild.Undead", '{ "guild": "necromancer", "corpses": 16 }')
gmcp("Guild.Undead", '{ "follower_hp_pct": 100, "follower_state": "raised", "follower_corpses": 0, "follower_kind": "quarin", "follower_name": "A quarin", "guild": "necromancer" }'); fire_timers()
u = st("undead")
check(at(line_of(u, "Follower"), "A quarin") and at(line_of(u, "Follower"), "@{success}100%@{}") and not at(line_of(u, "Follower"), "quarin@{}")
      and not at(line_of(u, "Follower"), "raised"), "raised: its name and health, the kind not said twice (" .. line_of(u, "Follower") .. ")")
check(at(line_of(u, "Corpses"), "16@{dim} on you@{}") and at(line_of(u, "Corpses"), "0@{dim} on the follower@{}"), "raising it took one corpse; it carries none yet")
gmcp("Guild.Undead", '{ "corpses": 12, "guild": "necromancer", "follower_corpses": 4 }')
gmcp("Guild.Undead", '{ "corpses": 4, "guild": "necromancer", "follower_corpses": 12 }'); fire_timers()
u = st("undead")
check(at(line_of(u, "Corpses"), "4@{dim} on you@{}") and at(line_of(u, "Corpses"), "12@{dim} on the follower@{}"), "handed over: 4 on you, 12 on the follower (" .. line_of(u, "Corpses") .. ")")
check(not at(u, "Follower corpses") and not at(u, "Follower hp pct") and not at(u, "Follower kind"), "the follower's fields are not listed again under their raw names")
gmcp("Guild.Undead", '{ "guild": "necromancer", "follower_hp_pct": 35 }'); fire_timers()
check(at(line_of(st("undead"), "Follower"), "@{error}35%@{}"), "a hurt follower is red")
gmcp("Guild.Triggers", '{ "shadowsave_command": "drain", "gbrief": "off", "gscan": 0, "shadowsave_pct": 90, "shadowsave_hp": 1378, "comtrance2_stat": "sp", "comtrance2": "dream z", "full": 1, "hscan": "none", "highlight": 0, "comtrance2_pct": 10, "comtrance": "invoke corrosion", "comtrance2_value": 105, "gore": 0, "guild": "necromancer", "wimpy": 50 }'); fire_timers()
e = st("setup")
check(at(line_of(e, "Comtrance 2"), "@{info}dream z@{}") and at(line_of(e, "Comtrance 2"), "sp at 105") and at(line_of(e, "Comtrance 2"), "(10%)"), "the second comtrance: command, stat and value (" .. line_of(e, "Comtrance 2") .. ")")
check(at(line_of(e, "Comtrance  "), "invoke corrosion") and at(line_of(e, "Shadowsave"), "below 1,378 hp") and not at(e, "-- Also sent --"), "the first comtrance and the shadowsave beside it, nothing left over")

-- 12. gswap away: the figures stay, with a note; the other guild's numbers do not come in
gmcp("Guild.State", DR_STATE); fire_timers()
s = st("status")
check(at(s, "now in the druid guild") and at(s, "Necro points") and at(st("summary"), "(now druid)"), "after a gswap the panel says so and keeps its figures")
check(at(st("powers"), "now in the druid guild") and at(st("undead"), "now in the druid guild") and at(st("setup"), "now in the druid guild"), "every tab says so")
check(not at(st("setup"), "cadaver"), "the druid's fields stay out")
gmcp("Guild.State", STATE_D1); fire_timers()
check(not at(st("status"), "druid") and at(line_of(st("status"), "Necro points"), "2@{}"), "and back")

-- 13. a broken message does no harm
gmcp("Guild.State", "{ not json"); gmcp("Guild.Cooldowns", '"powers"'); fire_timers()
check(at(st("status"), "Necro points"), "junk is ignored")

-- 14. nchud prints the status page
for _, a in ipairs(aliases) do if a.pattern == "^nchud$" then a.run() end end
check(said("[necromancer]") and said("Necro points"), "nchud prints the Status page")
check(#aliases == 1, "one alias")

-- 15. the drawn panel (plugin API 1.26). The client above has no scrye.api, as a Scrye
-- before 1.24 has none: every check so far ran against the text panel. Here the host says
-- 1.26, and the same captures fill the rows the section / meters / stats / entries widgets
-- are bound to - tab-separated fields, a line a row.
local function fields(text, n)      -- the n-th row's fields
  local i = 0
  for l in (text .. "\n"):gmatch("(.-)\n") do
    i = i + 1
    if i == n then
      local f = {}
      for c in (l .. "\t"):gmatch("(.-)\t") do f[#f + 1] = c end
      return f
    end
  end
  return {}
end
local function rows_of(text) local n = 0; for l in text:gmatch("[^\n]+") do n = n + 1 end return n end
local function types(tab)
  local t = {}
  for _, w in ipairs(tab.widgets) do t[#t + 1] = w.type .. (w.style and ("/" .. w.style) or "") end
  return table.concat(t, " ")
end

check(panel.tabs[1].widgets[2].type == "text" and state["plugin.3s-necromancer.s.bars"] == nil,
      "a host without scrye.api gets the text panel, and no drawn rows are written")
for _, v in ipairs({ "1.25", "0.99", "nonsense" }) do
  fresh_client(); scrye.api = v; dofile(PLUGIN); login()
  check(panel.tabs[1].widgets[2].type == "text" and state["plugin.3s-necromancer.s.bars"] == nil,
        "API " .. v .. " is before the drawn widgets: the text panel")
end

fresh_client(); scrye.api = "1.26"; dofile(PLUGIN); fire_timers()
check(types(panel.tabs[1]) == "text entries meters section stats section stats section entries/card meters section stats/compact",
      "Status is built from the drawn widgets: " .. types(panel.tabs[1]))
check(types(panel.tabs[2]) == "text meters section entries/compact section entries/compact", "Powers is drawn: " .. types(panel.tabs[2]))
check(panel.tabs[3].widgets[2].type == "section" and #panel.tabs == 4, "Undead is drawn")
check(types(panel.tabs[4]) == "text section entries/compact section stats section entries/compact section entries/compact",
      "Setup is drawn: " .. types(panel.tabs[4]))
check(at(st("s.note"), "waiting for Guild.State") and st("s.who") == "" and st("s.bars") == "",
      "before the feed: a waiting line and no rows")
check(st("p.on") == "" and st("u.on") == "" and st("s.fighting") == "" and st("s.reagents_on") == "",
      "before the feed every heading that follows its content is hidden")
for _, w in ipairs(panel.tabs[1].widgets) do
  if w.type == "section" and w.text == "Fight" then check(w.value == "plugin.3s-necromancer.s.fighting", "the Fight heading follows s.fighting") end
end

login()
check(st("s.note") == "", "with the feed in, no note over the Status tab")
check(at(st("status"), "Necro points"), "the text page is still written beside the drawn one (nchud prints it)")
local who = fields(st("s.who"), 1)
check(who[1] == "Biffen the Neophyte" and at(who[2], "necro form") and at(who[2], "jade class") and at(who[2], "circle 2"),
      "who: the title, then form / class / circle (capture)")
check(who[3] == "Can advance x4" and who[4] == "success", "circle_pct 400 is four levels' worth: a badge says so")
local b = fields(st("s.bars"), 1)
check(b[1] == "To next circle" and b[2] == "100" and b[3] == "100" and b[4] == "400.0%" and b[7] == "success",
      "the circle bar is full at 400% and its caption says the real figure")
check(b[5] == "#6B5E48" and b[6] == "#F2E8D0", "the circle bar runs bone dark to bone light, as the text bar did")
b = fields(st("s.bars"), 2)
check(b[1] == "Necro points" and b[2] == "1" and b[3] == "10" and b[4] == "1 / 10" and b[7] == "error", "necro points 1 / 10, low is red (capture)")
b = fields(st("s.bars"), 3)
check(b[1] == "Globes open" and b[4] == "1,320 / 1,320" and b[7] == "success", "globes 1,320 / 1,320 (capture)")
check(fields(st("s.bars"), 4)[1] == "Repower" and rows_of(st("s.bars")) == 4, "four bars: circle, necro points, globes, repower")

local c = fields(st("s.charges"), 1)
check(c[1] == "Teleports" and c[2] == "0/1" and c[3] == "warning" and c[4] == "0/1", "no teleport left: amber, one empty dot")
c = fields(st("s.charges"), 3)
check(c[1] == "Deathsaves" and c[2] == "1/1" and c[3] == "success" and c[4] == "1/1", "a deathsave in hand: green, one filled dot")
check(at(st("s.body"), "Regen\t+785\tsuccess") and at(st("s.body"), "Death favor\t0"), "regen and death favor are tiles (capture)")
check(at(st("s.body"), "Death favor\t0\n\nWorth\t100"), "a blank line starts the wards' row of tiles")
check(st("s.fight") == "" and st("s.rage") == "" and st("s.fighting") == "", "no fight: no rows, and the Fight heading is hidden")
check(rows_of(st("s.reagents")) == 8 and at(st("s.reagents"), "goldenrod\t0\terror\n\nmandrake"), "eight reagents, four a row")
check(st("s.reagents_note") == "all 8 out" and st("s.reagents_on") == "1", "the Reagents heading says all eight are out (capture)")

-- a fight: the enemy as a card with its condition as the badge, a rage as a bar. A tab or a
-- line break in a name from the game would split a row, so it is flattened.
gmcp("Guild.Combat", '{ "enemy": "Huge\tglutton", "enemy_condition": "bleeding", "guild": "necromancer", "rage_pct": 40, "rage_state": "building" }')
fire_timers()
local f = fields(st("s.fight"), 1)
check(f[1] == "Huge glutton" and f[3] == "bleeding" and f[4] == "warning" and f[5] == "error" and rows_of(st("s.fight")) == 1,
      "the enemy is one card: name in red, bleeding in amber, a tab in the name flattened")
check(st("s.fighting") == "1", "the Fight heading shows")
local r = fields(st("s.rage"), 1)
check(r[1] == "Rage" and r[2] == "40" and at(r[4], "40%") and at(r[4], "building") and r[5] == "#6E1616", "the rage is a blood-red bar (SYNTHETIC)")
gmcp("Guild.Combat", '{ "enemy": "", "enemy_condition": "", "guild": "necromancer", "rage_pct": 0, "rage_state": "" }'); fire_timers()
check(st("s.fight") == "" and st("s.fighting") == "", "the fight over, the card and its heading go")

-- Powers
check(rows_of(st("p.list")) == 11 and st("p.ready") == "11 of 11 ready" and st("p.on") == "1", "eleven repower powers, all ready (capture)")
local pw = fields(st("p.list"), 8)
check(pw[1] == "Invoke Prime" and pw[2] == "2 charges" and pw[3] == "ready" and pw[4] == "success", "Invoke Prime: ready, 2 charges (capture)")
check(st("p.mem") == "" and st("p.memnote") == "nothing this cycle", "nothing memorized: the heading says so")
check(fields(st("p.bars"), 1)[1] == "Repower" and fields(st("p.bars"), 2)[1] == "Globes open", "Powers opens with the repower clock and the globes")
gmcp("Guild.Cooldowns", '{ "guild": "necromancer", "powers": [ { "available": 0, "charges": 0, "form_locked": 0, "name": "Cryptwalk" }, { "available": 0, "charges": 0, "form_locked": 1, "name": "Revenant" }, { "until": 754, "available": 0, "charges": 0, "form_locked": 0, "name": "Corpsecion" } ] }')
fire_timers()
pw = fields(st("p.list"), 5)
check(pw[1] == "Cryptwalk" and pw[3] == "used" and pw[4] == "warning", "a used power is amber")
pw = fields(st("p.list"), 7)
check(pw[1] == "Revenant" and pw[3] == "not in this form" and pw[4] == "dim" and pw[5] == "dim", "a form-locked power is dim, name and all")
pw = fields(st("p.list"), 10)
check(pw[1] == "Corpsecion" and pw[2] == "back in 12m 34s" and pw[3] == "used", "Corpsecion says when it is back")
check(st("p.ready") == "8 of 11 ready", "three fewer ready")
gmcp("Guild.Powers", '{ "guild": "necromancer", "memorized": [ { "name": "drain", "tier": 2, "amount": 3 }, { "power": "Bone Spear", "count": 3 } ] }'); fire_timers()
local m = fields(st("p.mem"), 1)
check(m[1] == "drain" and m[2] == "tier 2" and m[3] == "x 3" and st("p.memnote") == "2 memorized", "a memorized power: name, tier, how many")
m = fields(st("p.mem"), 2)
check(m[1] == "Bone Spear" and m[2] == "count 3", "an entry of an unseen shape keeps its name and lists the rest")

-- Undead
check(fields(st("u.follower"), 1)[1] == "No follower" and st("u.followerhp") == "", "no follower: one dim card, no health bar")
check(fields(st("u.blood"), 1)[1] == "No bond", "no bloodkin bond (capture)")
check(st("u.kills") == "" and at(st("u.kills_note"), "logged"), "no kills listed: the heading carries the count")
gmcp("Guild.Undead", '{ "guild": "necromancer", "follower_state": "raised", "follower_name": "Bert the quarin", "follower_kind": "quarin", "follower_hp_pct": 86, "familiar_name": "Bert", "familiar_kind": "imp", "corpses": 12, "follower_corpses": 4, "leash": 3 }')
fire_timers()
local u = fields(st("u.follower"), 1)
check(u[1] == "Bert the quarin" and u[2] == "" and u[3] == "raised" and u[4] == "success", "a raised follower: its name, and the kind not said twice")
u = fields(st("u.followerhp"), 1)
check(u[1] == "Health" and u[2] == "86" and u[4] == "86%" and u[7] == "success", "its health is a bar")
u = fields(st("u.familiar"), 1)
check(u[1] == "Bert" and u[2] == "imp", "the familiar: name, and its kind as the note")
check(at(st("u.corpses"), "On you\t12\nOn the follower\t4") and st("u.corpses_note") == "16 carried", "12 on you and 4 on the follower are 16 carried")
check(at(st("u.corpses"), "\n\nLeash\t3"), "a field this file does not know is a tile of its own, under its own name")
gmcp("Guild.Undead", '{ "guild": "necromancer", "follower_state": "unraised" }'); fire_timers()
u = fields(st("u.follower"), 1)
check(u[3] == "not raised" and u[4] == "warning" and st("u.followerhp") == "", "an unraised follower is amber and has no health bar")
gmcp("Guild.Kills", '{ "logged": 2, "total": 41, "full": 1, "guild": "necromancer", "kills": [ { "name": "a grave rat", "class": 20, "time": 0 }, { "name": "Friar Tuck", "class": 21, "time": 0 } ] }'); fire_timers()
local k = fields(st("u.kills"), 1)
check(k[1] == "Friar Tuck" and k[3] == "class 21" and rows_of(st("u.kills")) == 2, "kills: the one just made on top")
check(at(st("u.kills_note"), "2 logged") and at(st("u.kills_note"), "class 21 each"), "the heading: how many, and what one was worth")

-- Setup: what is set as rows (the thing, when it fires, the command), the toggles as tiles
check(at(st("setup"), "-- Triggers --"), "the Setup text page is still written beside the drawn one")
local t1 = fields(st("e.trig"), 1)
check(t1[1] == "Wimpy" and t1[2] == "" and t1[3] == "50" and rows_of(st("e.trig")) == 1, "wimpy 50 is a row; comtrance not sent yet (capture)")
local d = fields(st("e.display"), 1)
check(d[1] == "hscan" and d[2] == "none" and d[3] == "dim" and rows_of(st("e.display")) == 5, "five display toggles as tiles, an off one dim (capture)")
check(at(st("e.display"), "gscan\toff\tdim") and not at(st("e.display"), "\n\n"), "a toggle sent as 0 reads off; the five share one row")
local g = fields(st("e.guild"), 1)
check(g[1] == "Sponsor" and g[2] == "" and g[3] == "TheFirst", "guild facts: a short value is the figure at the right (capture)")
local found
for i = 1, rows_of(st("e.guild")) do local x = fields(st("e.guild"), i); if x[1] == "Explorer" then found = x end end
check(found and at(found[2], "small bonus") and (found[3] or "") == "", "a sentence for a value is the row's note, not a bold figure")
check(st("e.rest") == "", "nothing unknown in the capture: no Also sent block")
gmcp("Guild.Triggers", '{ "guild": "necromancer", "comtrance": "invoke edged", "comtrance2": "invoke blunt", "comtrance2_stat": "sp", "comtrance2_value": 500, "comtrance2_pct": 40, "shadowsave_pct": 90, "shadowsave_command": "drain", "shadowsave_hp": 1078, "deathguard_command": "", "deathguard_hp": 0, "deathguard_pct": 0, "gore": 1 }')
gmcp("Guild.State", '{ "guild": "necromancer", "moon_phase": "waxing" }'); fire_timers()
t1 = fields(st("e.trig"), 2)
check(t1[1] == "Comtrance" and t1[3] == "invoke edged", "a comtrance arriving as a delta is a row")
t1 = fields(st("e.trig"), 3)
check(t1[1] == "Comtrance 2" and t1[2] == "sp at 500 (40%)" and t1[3] == "invoke blunt", "the second comtrance: command, and the stat and value it fires at (SYNTHETIC)")
t1 = fields(st("e.trig"), 4)
check(t1[1] == "Shadowsave" and t1[2] == "below 1,078 hp (90%)" and t1[3] == "drain", "the shadowsave: command, hp and percent on one row")
t1 = fields(st("e.trig"), 5)
check(t1[1] == "Deathguard" and t1[2] == "not set" and (t1[3] or "") == "" and rows_of(st("e.trig")) == 5, "a save sent empty reads not set")
check(at(st("e.display"), "gore\ton\tsuccess"), "a toggle switched on is green")
gmcp("Guild.Triggers", '{ "guild": "necromancer", "comtrance": 0 }'); fire_timers()
t1 = fields(st("e.trig"), 2)
check(t1[1] == "Comtrance" and t1[2] == "not set" and (t1[3] or "") == "", "a comtrance cleared to 0 reads not set, not 0")
gmcp("Guild.Triggers", '{ "guild": "necromancer", "comtrance": "invoke edged" }'); fire_timers()
local r1 = fields(st("e.rest"), 1)
check(r1[1] == "moon_phase" and r1[3] == "waxing" and rows_of(st("e.rest")) == 1, "a field with no row is listed under its own name, and a save's fields are not")

-- gswapped away: the rows stay, under a note
gmcp("Guild.State", DR_STATE); fire_timers()
check(at(st("s.note"), "now in the") and fields(st("s.who"), 1)[1] == "Biffen the Neophyte", "away in another guild: a note, and the last figures stay")
check(at(st("e.note"), "now in the") and fields(st("e.trig"), 1)[1] == "Wimpy", "and the same over Setup")

print(string.format("necromancer_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
