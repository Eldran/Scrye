-- Harness for 3s-warder. The payloads in CAP are the plugin's real input, taken from Rocky's
-- capture of 2 Jan 2027 (gmcp-fields-3S_Rocky-20270102-144436.md). What it does not hold is
-- marked SYNTHETIC.
--
--   lua5.4 warder_test.lua    (from anywhere; tests/plugins/run.sh runs them all, as CI does)

local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGIN = HERE .. "../../src/Scrye.App/plugins/3s-warder/main.lua"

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

local CAP = {}
CAP.state = {
  [==[{ "box": 261356, "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 850, "gp2": 3 }, "salutes": "You have saluted an immeasurable amount of foes.", "full": 1, "pages": 2, "focus": { "current": 850, "delta": 0, "max": 850 }, "darkfriends_killed": 58315, "glvl": 92, "skills": { "blade": 20, "sedai_strength": 10, "dodge": 10, "blocking": 10, "mind": 10, "dedication": 10, "counter": 10, "sedai_defense": 10, "sedai_finesse": 10, "endurance": 8, "speed": 5, "sedai_offense": 10, "sedai_healing": 10 }, "page": 1, "guild": "warder" }]==],
  [==[{ "treasury": 106341411, "full": 1, "pages": 2, "page": 2, "talents": { "sedai_strength": 10, "dodge": 10, "taveren": 0, "whitecloak": 10, "sedai_defense": 10, "aligner": 10, "gameplayer": 0, "sedai_healing": 10, "blade": 10, "gleeman": 0, "blocking": 10, "counter": 0, "sedai_finesse": 0, "artificier": 0, "sedai_offense": 10, "sniffer": 10 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 847, "gp2": 3 }, "focus": { "current": 847, "delta": -3, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 844, "gp2": 3 }, "focus": { "current": 844, "delta": -3, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 841, "gp2": 3 }, "focus": { "current": 841, "delta": -3, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 838, "gp2": 3 }, "focus": { "current": 838, "delta": -3, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 835, "gp2": 3 }, "focus": { "current": 835, "delta": -3, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 832, "gp2": 3 }, "focus": { "current": 832, "delta": -3, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 829, "gp2": 3 }, "focus": { "current": 829, "delta": -3, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 826, "gp2": 3 }, "focus": { "current": 826, "delta": -3, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 825, "gp2": 3 }, "focus": { "current": 825, "delta": -1, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 822, "gp2": 3 }, "focus": { "current": 822, "delta": -3, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 850, "gp2": 0 }, "focus": { "current": 850, "delta": 191, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 807, "gp2": 0 }, "focus": { "current": 807, "delta": -43, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 809, "gp2": 0 }, "focus": { "current": 809, "delta": 2, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 850, "gp2": 0 }, "focus": { "current": 850, "delta": 41, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 743, "gp2": 0 }, "focus": { "current": 743, "delta": -107, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 745, "gp2": 0 }, "focus": { "current": 745, "delta": 2, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 744, "gp2": 0 }, "focus": { "current": 744, "delta": -1, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 746, "gp2": 0 }, "focus": { "current": 746, "delta": 2, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 708, "gp2": 0 }, "focus": { "current": 708, "delta": -38, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 763, "gp2": 0 }, "focus": { "current": 763, "delta": 55, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 818, "gp2": 0 }, "focus": { "current": 818, "delta": 55, "max": 850 }, "guild": "warder" }]==],
  [==[{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": 850, "gp2": 0 }, "focus": { "current": 850, "delta": 32, "max": 850 }, "guild": "warder" }]==]
}
CAP.info = {
  [==[{ "cgpx": { "spent": 622069000, "to_spend": 38215438 }, "tgxp": { "spent": 10216500, "to_spend": 487179163 }, "pwards": "A*S*F*W*E", "gp2_name": "Voids", "next_reset": 81, "voids": { "current": 3, "max": 3 }, "gxp": { "total": 482747511, "gtnl": 4835604, "spent": 247749815, "to_spend": 10164396 }, "cstrat": "assist disjoin", "boils": { "current": 10, "max": 10 }, "gp1_name": "Focus", "full": 1, "baijan": "Cair", "guild": "warder" }]==],
  [==[{ "guild": "warder", "next_reset": 82 }]==],
  [==[{ "guild": "warder", "cstrat": "assist balefire" }]==],
  [==[{ "guild": "warder", "next_reset": 83 }]==],
  [==[{ "guild": "warder", "next_reset": 84 }]==],
  [==[{ "guild": "warder", "next_reset": 85 }]==],
  [==[{ "guild": "warder", "next_reset": 86 }]==],
  [==[{ "guild": "warder", "next_reset": 87 }]==],
  [==[{ "guild": "warder", "next_reset": 88 }]==],
  [==[{ "guild": "warder", "next_reset": 89 }]==],
  [==[{ "guild": "warder", "next_reset": 90 }]==],
  [==[{ "guild": "warder", "next_reset": 91 }]==],
  [==[{ "tgxp": { "spent": 10216500, "to_spend": 487261112 }, "cgpx": { "spent": 622069000, "to_spend": 38327954 }, "guild": "warder", "gxp": { "total": 482860676, "gtnl": 4722439, "spent": 247749815, "to_spend": 10277561 } }]==],
  [==[{ "tgxp": { "spent": 10216500, "to_spend": 487261179 }, "cgpx": { "spent": 622069000, "to_spend": 38328023 }, "guild": "warder", "gxp": { "total": 482860743, "gtnl": 4722372, "spent": 247749815, "to_spend": 10277628 } }]==],
  [==[{ "tgxp": { "spent": 10216500, "to_spend": 487261212 }, "cgpx": { "spent": 622069000, "to_spend": 38328092 }, "guild": "warder", "gxp": { "total": 482860810, "gtnl": 4722305, "spent": 247749815, "to_spend": 10277695 } }]==],
  [==[{ "cgpx": { "spent": 622069000, "to_spend": 38328178 }, "next_reset": 86, "tgxp": { "spent": 10216500, "to_spend": 487261294 }, "guild": "warder", "gxp": { "total": 482860892, "gtnl": 4722223, "spent": 247749815, "to_spend": 10277777 } }]==],
  [==[{ "tgxp": { "spent": 10216500, "to_spend": 487261361 }, "cgpx": { "spent": 622069000, "to_spend": 38328247 }, "guild": "warder", "gxp": { "total": 482860959, "gtnl": 4722156, "spent": 247749815, "to_spend": 10277844 } }]==],
  [==[{ "tgxp": { "spent": 10216500, "to_spend": 487261394 }, "cgpx": { "spent": 622069000, "to_spend": 38328316 }, "guild": "warder", "gxp": { "total": 482861026, "gtnl": 4722089, "spent": 247749815, "to_spend": 10277911 } }]==],
  [==[{ "tgxp": { "spent": 10216500, "to_spend": 487261427 }, "cgpx": { "spent": 622069000, "to_spend": 38328385 }, "guild": "warder", "gxp": { "total": 482861093, "gtnl": 4722022, "spent": 247749815, "to_spend": 10277978 } }]==],
  [==[{ "tgxp": { "spent": 10216500, "to_spend": 487261526 }, "cgpx": { "spent": 622069000, "to_spend": 38328492 }, "guild": "warder", "gxp": { "total": 482861192, "gtnl": 4721923, "spent": 247749815, "to_spend": 10278077 } }]==],
  [==[{ "cgpx": { "spent": 622069000, "to_spend": 38328561 }, "next_reset": 87, "tgxp": { "spent": 10216500, "to_spend": 487261559 }, "guild": "warder", "gxp": { "total": 482861259, "gtnl": 4721856, "spent": 247749815, "to_spend": 10278144 } }]==],
  [==[{ "tgxp": { "spent": 10216500, "to_spend": 487261645 }, "cgpx": { "spent": 622069000, "to_spend": 38328653 }, "guild": "warder", "gxp": { "total": 482861345, "gtnl": 4721770, "spent": 247749815, "to_spend": 10278230 } }]==],
  [==[{ "tgxp": { "spent": 10216500, "to_spend": 487261712 }, "cgpx": { "spent": 622069000, "to_spend": 38328722 }, "guild": "warder", "gxp": { "total": 482861412, "gtnl": 4721703, "spent": 247749815, "to_spend": 10278297 } }]==],
  [==[{ "tgxp": { "spent": 10216500, "to_spend": 487261729 }, "cgpx": { "spent": 622069000, "to_spend": 38328761 }, "guild": "warder", "gxp": { "total": 482861446, "gtnl": 4721669, "spent": 247749815, "to_spend": 10278331 } }]==]
}
CAP.extra = [==[{"full": 1,"character": {"seafolk": 17,"aiel": 18,"borderlander": 20,"tinker": 17,"gleeman": 17,"sheepherder": 17},"guild": "warder"}]==]

-- ---- the client, with a clock the test owns ----
local printed, hooks, aliases, state, panel, timers, clock
local real_time = os.time
os.time = function(t) if t then return real_time(t) end return clock end
local function fresh()
  printed, hooks, aliases, state, panel, timers, clock = {}, {}, {}, {}, nil, {}, 1000000
  scrye = {
    id = "3s-warder", api = "1.27",
    print = function(x) printed[#printed + 1] = tostring(x) end,
    json = { decode = decode },
    onGmcp = function(pkg, fn) hooks[pkg] = fn end,
    addAlias = function(a) aliases[#aliases + 1] = a end,
    addPanel = function(p) panel = p end,
    setState = function(k, v) assert(type(v) == "string", k .. " is not text") ; state[k] = v end,
    getState = function(k) return state[k] end,
    after = function(_, fn) timers[#timers + 1] = fn ; return #timers end,
  }
  dofile(PLUGIN)
end
local function fire() while #timers > 0 do table.remove(timers, 1)() end end
local function send(pkg, ...) for _, j in ipairs({ ... }) do hooks[pkg](j) end ; fire() end
local function st(k) return state["plugin.3s-warder." .. k] or "" end
-- the row with this title, as its fields
local function row(key, title)
  for l in st(key):gmatch("[^\n]+") do
    local f = {}
    for x in (l .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = x end
    if f[1] == title then return f end
  end
  return {}
end
local function has(s, x) return s ~= nil and s:find(x, 1, true) ~= nil end
local function count(key) return select(2, (st(key) .. "\n"):gsub("[^\n]+\n", "")) end

local function login()
  fresh()
  send("Guild.Info", CAP.info[1])
  send("Guild.State", CAP.state[1], CAP.state[2])
  send("Guild.Extra", CAP.extra)
end
local function focus(v, d) send("Guild.State", '{ "bars": { "gp1_max": 850, "gp2_max": 3, "gp1": ' .. v .. ', "gp2": 3 }, "focus": { "current": ' .. v .. ', "delta": ' .. (d or 0) .. ', "max": 850 }, "guild": "warder" }') end

-- 1. before anything has come, and another guild
fresh()
check(#panel.tabs == 3 and panel.title == "Warder", "three tabs")
check(has(st("s.note"), "waiting for Guild.State") and st("s.who") == "" and st("s.bars") == "", "nothing yet")
send("Guild.State", '{ "guild": "priest", "focus": { "current": 1, "max": 2 }, "glvl": 5 }')
check(has(st("s.note"), "in the priest guild") and st("s.bars") == "", "another guild's message is left alone")
aliases[1].run() ; check(has(printed[#printed], "in the priest guild"), "wdhud says so too")

-- 2. the status tab at login
login()
check(st("s.note") == "", "no note")
check(row("s.who", "Warder")[2] == "guild level 92", "the level")
check(row("s.bars", "Focus")[4] == "850 / 850" and row("s.bars", "Focus")[7] == "success", "focus full")
check(row("s.bars", "Reset")[4] == "81%", "the reset clock without a pace (" .. st("s.bars") .. ")")
check(row("s.tiles", "Voids")[2] == "3/3" and row("s.tiles", "Voids")[4] == "3/3", "voids")
check(row("s.tiles", "Boils")[2] == "10/10" and row("s.tiles", "Boils")[4] == "10/10", "boils")
check(row("s.tiles", "Focus / min")[1] == nil, "no flow yet")
check(row("s.set", "Strategy")[3] == "assist disjoin" and row("s.set", "Baijan")[3] == "Cair", "the settings")
check(row("s.set", "Pwards")[2] == "Air \u{00B7} Spirit \u{00B7} Fire \u{00B7} Water \u{00B7} Earth", "pwards spelled out")
check(row("s.level", "To go")[2] == "4,835,604", "to the next level")
check(row("s.dark", "Killed")[2] == "58,315" and row("s.dark", "This session")[2] == "0", "darkfriends")
send("Guild.Info", CAP.info[3])
check(row("s.set", "Strategy")[3] == "assist balefire" and row("s.set", "Baijan")[3] == "Cair", "a change is merged in")
send("Guild.Info", '{ "guild": "warder", "pwards": "A*X" }')
check(row("s.set", "Pwards")[2] == "A*X", "SYNTHETIC: pwards it cannot read are shown as sent")
send("Guild.State", '{ "guild": "warder", "darkfriends_killed": 58319 }')
check(row("s.dark", "Killed")[2] == "58,319" and row("s.dark", "This session")[2] == "4", "SYNTHETIC: four more")

-- 3. the reset clock: twelve seconds a percent, as in the capture
login()
for i = 2, 12 do if has(CAP.info[i], "next_reset") then clock = clock + 12 ; send("Guild.Info", CAP.info[i]) end end
check(row("s.bars", "Reset")[4] == "91%   1m 48s", "nine percent left at 12 s each (" .. tostring(row("s.bars", "Reset")[4]) .. ")")
clock = clock + 120 ; send("Guild.Info", '{ "guild": "warder", "next_reset": 1 }')
check(row("s.bars", "Reset")[4] == "1%   19m 48s", "the pace is kept over the wrap (" .. tostring(row("s.bars", "Reset")[4]) .. ")")

-- 4. focus: the capture's fight, then a steady drain
login()
send("Guild.State", CAP.state[#CAP.state - 7])
check(row("s.bars", "Focus")[4] == "743 / 850   -107" and row("s.bars", "Focus")[7] == "success", "the last change beside the bar")
check(row("s.tiles", "Voids")[2] == "0/3" and row("s.tiles", "Voids")[3] == "warning", "the voids are used up")
send("Guild.Info", '{ "guild": "warder", "next_reset": 88 }')
check(row("s.tiles", "Voids")[2] == "0/3", "...and the login's figure does not bring them back")
send("Guild.Info", '{ "guild": "warder", "voids": { "current": 2, "max": 3 } }')
check(row("s.tiles", "Voids")[2] == "2/3", "SYNTHETIC: a void from Guild.Info counts")
send("Guild.State", CAP.state[#CAP.state - 6])
check(row("s.tiles", "Voids")[2] == "2/3", "...and a State whose gp2 stands still does not undo it")
send("Guild.State", CAP.state[#CAP.state])
check(row("s.bars", "Focus")[4] == "850 / 850", "full again: no change shown")
login()
focus(840, -10) ; check(row("s.tiles", "Focus / min")[1] == nil, "too soon for a pace")
for i = 1, 12 do clock = clock + 5 ; focus(840 - 20 * i, -20) end
check(row("s.tiles", "Focus / min")[2] == "-240" and row("s.tiles", "Empty in")[2] == "2m 30s", "240 a minute, 600 left (" .. st("s.tiles") .. ")")
check(row("s.bars", "Focus")[7] == "warning", "amber under three quarters")
for i = 1, 12 do clock = clock + 5 ; focus(600 - 40 * i, -40) end
check(row("s.tiles", "Empty in")[3] == "error" and row("s.bars", "Focus")[7] == "error", "under a minute is red (" .. st("s.tiles") .. ")")
clock = clock + 5 ; focus(850, 730)
check((row("s.tiles", "Focus / min")[2] or ""):sub(1, 1) == "+" and row("s.tiles", "Empty in")[1] == nil, "a refill is no drain")
clock = clock + 61 ; send("Guild.Info", '{ "guild": "warder", "next_reset": 90 }')
check(row("s.tiles", "Focus / min")[1] == nil, "a quiet minute has no pace")

-- 5. gxp an hour and the time left
login()
clock = clock + 60 ; send("Guild.Info", '{ "guild": "warder", "gxp": { "total": 482757511, "gtnl": 4825604, "spent": 247749815, "to_spend": 10174396 } }')
check(row("s.level", "Gxp / hour")[1] == nil, "a minute is too short")
clock = clock + 540 ; send("Guild.Info", '{ "guild": "warder", "gxp": { "total": 482767511, "gtnl": 4815604, "spent": 247749815, "to_spend": 10184396 } }')
check(row("s.level", "Gxp / hour")[2] == "120,000" and row("s.level", "Time left")[2] == "1d 16h", "20,000 in ten minutes (" .. st("s.level") .. ")")

-- 6. skills
login()
check(st("k.skillsn") == "13 of 13" and row("k.skills", "Blade")[2] == "20" and row("k.skills", "Sedai healing")[2] == "10", "skills")
check(select(2, st("k.skills"):gsub("\n\n", "")) == 4, "three to a row")
check(st("k.talentsn") == "10 of 16" and row("k.talents", "Whitecloak")[2] == "10", "talents (" .. st("k.talentsn") .. ")")
check(has(st("k.talents0"), "not trained: Artificier, Counter, Gameplayer, Gleeman, Sedai finesse, Ta'veren"), "the untrained in one line (" .. st("k.talents0") .. ")")
check(st("k.charn") == "6 of 6" and row("k.char", "Borderlander")[2] == "20" and st("k.char0") == "", "character")
send("Guild.State", '{ "guild": "warder", "skills": { "speed": 6 } }')
check(row("k.skills", "Speed")[2] == "6" and row("k.skills", "Blade")[2] == "20", "SYNTHETIC: one skill trained, the rest kept")

-- 7. the guild tab
login()
check(row("g.gxp", "Skills")[3] == "10,164,396" and row("g.gxp", "Talents")[3] == "487,179,163" and has(row("g.gxp", "Character")[2], "cgpx \u{00B7} 622,069,000 spent"), "gxp to spend")
send("Guild.Info", CAP.info[#CAP.info])
check(row("g.gxp", "Character")[3] == "38,328,761" and row("g.guild", "Gxp in all")[3] == "482,861,446", "...and as it grows")
check(row("g.guild", "Treasury")[3] == "106,341,411" and row("g.guild", "Box")[3] == "261,356" and has(st("g.guild"), "| @{dim}You have saluted an immeasurable"), "the guild's own")
check(st("g.rest") == "", "the capture holds no field without a row (" .. st("g.rest") .. ")")
send("Guild.State", '{ "guild": "warder", "shiny": 1, "weave": { "left": 7 } }')
check(row("g.rest", "shiny")[3] == "1" and row("g.rest", "weave.left")[3] == "7", "SYNTHETIC: what is new is under Also sent")

-- 8. the alias, leaving, and coming back
login()
aliases[1].run()
check(aliases[1].pattern == "^wdhud$" and has(printed[#printed], "Focus 850/850   Voids 3/3   Boils 10/10   Reset 81%   assist disjoin   Level 92, 4,835,604 to go"), "wdhud (" .. tostring(printed[#printed]) .. ")")
send("Guild.State", '{ "guild": "mage", "focus": { "current": 1 } }')
check(has(st("s.note"), "now in the mage guild") and row("s.bars", "Focus")[4] == "850 / 850" and row("s.tiles", "Voids")[2] == "3/3", "after a gswap the warder figures stay, with a note")
send("Guild.State", CAP.state[3])
check(st("s.note") == "" and row("s.bars", "Focus")[4] == "847 / 850   -3", "and back")

-- 9. a page alone is not the picture
fresh()
send("Guild.State", CAP.state[2]) ; check(st("s.who") == "", "page 2 without page 1 is dropped")
for _, l in ipairs(printed) do check(not has(l, " tab: "), l) end

print(string.format("warder_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
