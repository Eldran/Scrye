-- Harness for 3k-vitals. The numbers and guild line are Keyser's `.mip fields` of 26 Dec 2026.
local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGIN = HERE .. "../../src/Scrye.App/plugins/3k-vitals/main.lua"
local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end

local state, store, watches, aliases, panel, builds, printed, sent
local function set(path, v)
  if state[path] == v then return end
  state[path] = v
  for _, w in ipairs(watches) do if path == w.p or path:sub(1, #w.p + 1) == w.p .. "." then w.fn(v, path) end end
end
local function client(keep)
  state, watches, aliases, panel, builds, printed, sent = {}, {}, {}, nil, 0, {}, 0
  if not keep then store = {} end
  scrye = {
    id = "3k-vitals", print = function(s) printed[#printed + 1] = s end, send = function() sent = sent + 1 end,
    getState = function(p) return state[p] end, setState = set,
    watch = function(p, fn) watches[#watches + 1] = { p = p, fn = fn } end,
    store = { get = function(k) return store[k] end, set = function(k, v) store[k] = v end },
    addAlias = function(a) aliases[#aliases + 1] = a end, addPanel = function(p) panel = p ; builds = builds + 1 end,
  }
end
local function login()
  set("character.health.current", "846") ; set("character.health.max", "846")
  set("character.spell.current", "89") ; set("character.spell.max", "216")
  set("character.gold.a", "240") ; set("character.gold.amax", "240") ; set("character.gold.b", "240") ; set("character.gold.bmax", "240")
  set("character.gline1", " [N] [Chaos Flux: 0/82%]  [FF(9): 64.11%]  [Slime] ")
  set("character.gline1.raw", " <y[N]> [Chaos Flux: 0/82%]  <y[FF(9): 64.11%]>  [Slime] ")
  set("mip.xp.xp", "482615152") ; set("mip.xp.start", "47000") ; set("mip.xp.next", "67000") ; set("mip.xp.level", "17")
end
local function rows(k)
  local out = {}
  for line in tostring(state["plugin.3k-vitals." .. k] or ""):gmatch("[^\n]+") do
    local f = {}
    for x in (line .. "\t"):gmatch("(.-)\t") do f[#f + 1] = x end
    out[#out + 1] = f ; out[f[1]] = f
  end
  return out
end
local function bars()                            -- the names of the bars the panel draws, top to bottom
  local t = {}
  for _, w in ipairs(panel.tabs[1].widgets) do
    if w.type == "meters" then for _, r in ipairs(rows(w.bind:match("[^.]+$"))) do t[#t + 1] = r[1] end end
  end
  return table.concat(t, ",")
end
local function S(k) return state["plugin.3k-vitals." .. k] end
local function cmd(a) aliases[1].run(a) end
local function has_bind(k) for _, w in ipairs(panel.tabs[1].widgets) do if w.bind == "plugin.3k-vitals." .. k then return true end end return false end

client() ; dofile(PLUGIN)
check(bars() == "HP,Enemy", "before the feed: no bars for pools nothing is known of: " .. bars())
login()
check(bars() == "HP,SP,GP1,GP2,Enemy", "the four vitals: " .. bars())
check(S("guild") == "@{#E8D44D}[N]@{} [Chaos Flux: 0/82%] @{#E8D44D}[FF(9): 64.11%]@{}\n[Slime]", "the guild line in its colours: " .. S("guild"))
check(S("xp"):find("17", 1, true) and S("xp"):find("482.6M", 1, true) and S("xp"):find("can advance", 1, true), "level: " .. S("xp"))
local n = builds
set("character.health.current", "500") ; set("character.gold.a", "100")
check(builds == n, "a changed value does not rebuild the panel")
check(table.concat(rows("bars").HP, "|") == "HP|500|846|500 / 846|#1F5A32|#8FE0A0", "HP follows, in green: " .. table.concat(rows("bars").HP, "|"))
check(rows("bars").SP[5] == "#1B3F8F" and rows("bars").GP1[4] == "100 / 240" and rows("bars").GP1[5] ~= rows("bars").GP2[5], "SP in blue, the pools apart")

set("enemy.name", "Johney the little boy") ; set("enemy.health", "64") ; set("combat.round", "3")
check(S("enemy"):find("Johney", 1, true) and S("enemy"):find("round 3", 1, true) and table.concat(rows("enemybar")[1], "|") == "Enemy|64|100|64%|#6E1616|#FF9A8A", "the enemy, its condition and the round")
set("enemy.name", "")
check(S("enemy"):find("no enemy", 1, true) and rows("enemybar")[1][2] == "0" and rows("enemybar")[1][4] == "", "the percent MIP leaves behind is not an enemy")
set("enemy.name", "a@{error}b") ; check(S("enemy"):find("a@@{error}b", 1, true), "a name cannot carry markup") ; set("enemy.name", "")

cmd("gp1 Rage") ; check(bars() == "HP,SP,Rage,GP2,Enemy", "a pool named by you: " .. bars())
set("mip.bba", "Blood") ; set("mip.bbb", "Focus")
check(bars() == "HP,SP,Rage,Focus,Enemy", "the MUD's name where you gave none: " .. bars())
cmd("gp1 a@b\tc") ; check(rows("bars")[3][1] == "a@@b c", "a name cannot carry markup or break the row: " .. bars())
cmd("gp1 -") ; check(bars() == "HP,SP,Blood,Focus,Enemy", "'-' goes back to the MUD's: " .. bars())
client(true) ; dofile(PLUGIN) ; login() ; check(bars() == "HP,SP,Blood,Focus,Enemy", "and it is kept for the logins it does not come at: " .. bars())
panel.tabs[2].widgets[2].onSubmit("Pow") ; check(bars():find("Pow", 1, true) and S("gp1name") == "Pow", "named from the panel")

cmd("sp") ; check(not bars():find("SP", 1, true), "hidden") ; cmd("sp") ; check(bars():find("SP", 1, true), "and back")
cmd("guild") ; check(not has_bind("guild"), "the guild lines hidden") ; panel.tabs[2].widgets[6].onClick("", 1) ; check(has_bind("guild"), "and back by the button")
cmd("xp") ; check(not has_bind("xp"), "the level hidden") ; check(S("lines"):find("Level: off", 1, true), "the button says so")
set("character.gold.bmax", "0") ; check(not bars():find("Focus", 1, true), "a pool the guild does not have: no bar")
set("mip.xp.start", "400000000") ; set("mip.xp.next", "500000000") ; check(S("xp"):find("82%%"), "part of a level: " .. S("xp"))
set("character.gline1.raw", "<qodd> a<b ^^ <bshield>") ; check(S("guild") == "@{text}odd@{} a<b ~ @{#6FA8FF}shield@{}", "an unknown letter is white, a stray '<' is left: " .. S("guild"))
set("character.gline1.raw", "<yEmit> : <r16>  <gForm>: <cTime left>(<r1550>)  <cRating of the realm>: <r745>")
for l in (S("guild") .. "\n"):gmatch("(.-)\n") do
  local plain = l:gsub("@{[^}]*}", "") ; check(#plain <= 40 and select(2, l:gsub("@{}", "")) * 2 == select(2, l:gsub("@{", "")), "a wrapped line fits, colours closed: " .. l)
end
check(S("guild"):gsub("@{[^}]*}", ""):gsub("\n", " ") == "Emit : 16 Form: Time left(1550) Rating of the realm: 745", "and loses nothing: " .. S("guild"))
check(sent == 0, "it never sends anything")
print(string.format("%d passed, %d failed", pass, fail)) ; os.exit(fail == 0 and 0 or 1)
