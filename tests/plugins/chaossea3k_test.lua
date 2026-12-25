-- Harness for 3k-chaossea (the classic Chaos Sea mapper) - its panel only.
--
-- The plugin had no harness before 21 Dec 2026, when its status lines became a drawn heading
-- and tiles on a Scrye with plugin API 1.26. This one loads the real plugin on an older host
-- and on a 1.26 host and holds the panel and the states behind it, and the Companion's notify switch; the walking and mapping
-- are not exercised here.
--
--   lua5.4 chaossea3k_test.lua      (from anywhere; tests/plugins/run.sh runs them all, as CI does)

local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGIN = HERE .. "../../src/Scrye.App/plugins/3k-chaossea/main.lua"

local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end

local state, panel, panels, aliases, repeats, printed
local function fresh_client(api)
  state, panel, panels, aliases, repeats, printed = {}, nil, 0, {}, {}, {}
  local store = {}
  scrye = setmetatable({
    id = "3k-chaossea",
    api = api,
    print = function(s) printed[#printed + 1] = tostring(s) end,
    store = { get = function(k) return store[k] end, set = function(k, v) store[k] = v end, delete = function(k) store[k] = nil end },
    addPanel = function(pn) panel = pn ; panels = panels + 1 end,
    addAlias = function(a) aliases[#aliases + 1] = a end,
    setState = function(k, v) state[k] = v end,
    getState = function(k) return state[k] end,
    every = function(_, fn) repeats[#repeats + 1] = fn ; return #repeats end,
    after = function() return 0 end,
  }, { __index = function() return function() end end })   -- anything else the plugin registers is accepted and ignored
end
local P = "plugin.3k-chaossea."
local function kinds()
  local n = {}
  for _, w in ipairs(panel.widgets) do n[w.type] = (n[w.type] or 0) + 1 end
  return n
end
local function tick() for _, fn in ipairs(repeats) do fn() end end

-- 1. an older host: the panel as it was
fresh_client(nil) ; dofile(PLUGIN) ; tick()
check(panel ~= nil and panel.title == "Chaos Sea (classic)", "the panel is registered")
local k = kinds()
check(k.value == 5 and k.colorgrid == 1 and not k.entries and not k.stats, "older host: five value lines and the map, nothing drawn (" .. tostring(k.value) .. ")")
check(panel.widgets[1].type == "value" and panel.widgets[1].bind == P .. "status" and panel.widgets[2].bind == P .. "stats", "older host: the status and position lines lead")
check(tostring(state[P .. "status"]):find("^OFF") ~= nil and state[P .. "r.head"] == nil and state[P .. "r.tiles"] == nil,
      "older host: the status says OFF and no drawn row is written (" .. tostring(state[P .. "status"]) .. ")")
local old_buttons = (k.buttonrow or 0) + (k.button or 0)

-- 2. a 1.26 host: a heading and tiles in their place, everything else untouched
fresh_client("1.26") ; dofile(PLUGIN) ; tick()
k = kinds()
check(panel.widgets[1].type == "entries" and panel.widgets[1].bind == P .. "r.head" and panel.widgets[2].type == "stats"
      and panel.widgets[2].bind == P .. "r.tiles" and panel.widgets[2].style == "compact", "1.26: a heading and a row of tiles lead the panel")
check(k.value == 3 and k.colorgrid == 1 and (k.buttonrow or 0) + (k.button or 0) == old_buttons and old_buttons >= 5,
      "1.26: the map, the hunt, sea and Sea # lines and every button stay (" .. tostring(k.value) .. " values)")
check(state[P .. "r.head"] == "Off\tpress On in your start room\toff\tdim", "1.26: off is a heading with what to do under it and a grey badge (" .. tostring(state[P .. "r.head"]) .. ")")
local tiles = {}
for l in (tostring(state[P .. "r.tiles"]) .. "\n"):gmatch("([^\n]*)\n") do tiles[#tiles + 1] = l end
check(#tiles == 6 and tiles[1] == "Pos\t0,0" and tiles[2] == "Level\t1" and tiles[3]:find("^Rooms\t%d+$") ~= nil
      and tiles[4]:find("^Left\t%d+\t") ~= nil and tiles[5]:find("^Dives\t%d+$") ~= nil,
      "1.26: position, level, rooms, frontier and dives are tiles (" .. table.concat(tiles, " | ") .. ")")
check(tiles[6] == "Sea timer\tnone\tdim", "1.26: with no sea entered the timer tile says none (" .. tostring(tiles[6]) .. ")")
check(tostring(state[P .. "status"]):find("^OFF") ~= nil and tostring(state[P .. "stats"]):find("^0,0  level 1") ~= nil,
      "1.26: the plain status and position are still written")

-- 3. the Companion panel's notify switch (1.4.1): the command on the row is this plugin's
-- own - it said "cs notify", which is the GMCP bot's - and running it flips the row
local function notify_row() return tostring(state[P .. "notify"]):match("\t(%a+)\t([^\t]+)$") end
local function run(cmd)
  local arg = cmd:match("^csc%s+(.*)$")
  if not arg then return false end
  for _, a in ipairs(aliases) do if a.pattern:find("^csc", 1, true) then a.run(arg) ; return true end end
  return false
end
local on, cmd = notify_row()
check(on == "on" and cmd == "csc notify off", "notify: on by default, the switch sends csc notify off (" .. tostring(cmd) .. ")")
check(run(cmd or ""), "notify: the command is taken by this plugin's own alias")
on, cmd = notify_row()
check(on == "off" and cmd == "csc notify on", "notify: it is off now, and the switch turns it on again (" .. tostring(on) .. ", " .. tostring(cmd) .. ")")
printed = {} ; for _, a in ipairs(aliases) do if a.pattern:find("^csc", 1, true) then a.run("") end end
check(not table.concat(printed, "\n"):find("%f[%w]cs %l"), "help: no line names the GMCP bot's cs")

print(string.format("chaossea3k_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
