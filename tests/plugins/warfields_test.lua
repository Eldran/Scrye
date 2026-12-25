-- Harness for 3s-warfields. The four screens are verbatim from Joakim's paste of 13 Dec 2026
-- (Goran, enlisted with Takeda at Nagashino); the Room.Info and Room.Contents payloads are
-- verbatim from his two `.gmcp fields` captures of the same afternoon. What no capture has
-- shown is marked MADE UP where it is used: an enemy soldier's name, a [Warfields] line.
--
-- Equivalent mutant, documented rather than hunted: grid_row's nine-character floor. Every
-- body line of the two maps that passes the cells-a-space-apart test is a grid row already.
--
--   lua5.4 warfields_test.lua      (from anywhere; tests/plugins/run.sh runs them all, as CI does)

local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGIN = HERE .. "../../src/Scrye.App/plugins/3s-warfields/main.lua"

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
local printed, gmcp_hooks, aliases, state, panel, triggers, sent, emitted, disconnect_hooks
local timers, line_hooks, command_hooks, idle_hooks, notified
local store = {}      -- the plugin's private storage: it outlives fresh_client, as it outlives a session
local CLOCK = 1797170000
os.time = function() return CLOCK end

local function encode(t)
  local parts = {}
  for k, v in pairs(t) do parts[#parts + 1] = '"' .. k .. '": ' .. tostring(v) end
  return "{ " .. table.concat(parts, ", ") .. " }"
end

local function fresh_client()
  printed, gmcp_hooks, aliases, triggers, sent, emitted, disconnect_hooks = {}, {}, {}, {}, {}, {}, {}
  state, panel = {}, nil
  timers, line_hooks, command_hooks, idle_hooks, notified = {}, {}, {}, {}, {}
  scrye = {
    id = "3s-warfields",
    api = HOST_API,
    print = function(x) printed[#printed + 1] = tostring(x) end,
    json = { decode = decode, encode = encode },
    onGmcp = function(pkg, fn) gmcp_hooks[#gmcp_hooks + 1] = { pkg = pkg, fn = fn } end,
    addAlias = function(a) aliases[#aliases + 1] = a end,
    addTrigger = function(t) triggers[#triggers + 1] = t end,
    addPanel = function(pn) panel = pn end,
    send = function(x) sent[#sent + 1] = tostring(x) ; for _, h in ipairs(command_hooks) do h(tostring(x)) end end,
    emit = function(k, v) emitted[#emitted + 1] = { k = k, v = v } end,
    store = { get = function(k) return store[k] end, set = function(k, v) store[k] = tostring(v) end },
    onDisconnect = function(fn) disconnect_hooks[#disconnect_hooks + 1] = fn end,
    setState = function(k, v) state[k] = v end,
    getState = function(k) return state[k] end,
    after = function() return 0 end, every = function(_, fn) timers[#timers + 1] = fn return 0 end, cancel = function() end,
    onLine = function(fn) line_hooks[#line_hooks + 1] = fn end,
    onCommand = function(fn) command_hooks[#command_hooks + 1] = fn end,
    onIdle = function(fn) idle_hooks[#idle_hooks + 1] = fn end,
    notify = function(x) notified[#notified + 1] = x end,
  }
end

local function gmcp(pkg, json) for _, h in ipairs(gmcp_hooks) do if h.pkg == pkg then h.fn(json) end end end
local function trig(needle) for _, t in ipairs(triggers) do if t.pattern:find(needle, 1, true) then return t end end end
local shown = 0         -- lines the plugin let through to the screen
-- the screen, a line at a time, to the triggers a line of that shape fires
local function screen(text)
  for line in (text .. "\n"):gmatch("(.-)\n") do
    local hidden = false
    for _, h in ipairs(line_hooks) do if h(line) == false then hidden = true end end
    if not hidden then shown = shown + 1 end
    if line:find("^%+=") then trig([[^\+=]]).run()
    elseif line:find("^|.*|%s*$") then trig([[^\|(.*)\|]]).run(line:match("^|(.*)|%s*$"))
    elseif line:find("^Your name goes into the ledger of ") then trig("ledger").run(line:match("ledger of (.+)%."))
    elseif line:find("^Your legs run away") then trig("legs run").run(line:match("with you (%w+)"))
    elseif line:find("^There is no .+ here%.") then trig("There is no").run(line:match("^There is no (.+) here%."))
    elseif line:find("working round your") then trig("working round").run(line)
    elseif line:find("line bars the way") then trig("line bars").run(line:match("bars the way (%w+)%."))
    elseif line:find("^You cannot go %a+%.") then trig("cannot go").run(line:match("go (%a+)%."))
    elseif line:find("^%S+ plants the taken .*colour of ") then trig("plants the taken").run()
    elseif line:find("^Plant it in your own army's camp") then trig("Plant it in your own").run()
    elseif line:find("^The colour of .+ goes down") then trig("goes down").run()
    elseif line:find(" arrives? from the ") then trig("arrives?").run(line) end
  end
end
local function st(k) return tostring(state["plugin.3s-warfields." .. k] or "") end
local function at(text, needle) return text:find(needle, 1, true) end
local function line_of(text, needle)
  for l in text:gmatch("[^\n]+") do if l:find(needle, 1, true) then return l end end
  return ""
end
local function said(pat) for _, l in ipairs(printed) do if l:find(pat, 1, true) then return true end end return false end
local function wf(arg) aliases[1].run(arg) end
local function S_store(k) return tostring(store[k] or "") end
local function holds() local t = {} for _, e in ipairs(emitted) do if e.k == "map.hold" then t[#t + 1] = e.v end end return t end
local function button(tab, text)
  for _, t in ipairs(panel.tabs) do
    if t.title == tab then
      for _, w in ipairs(t.widgets) do
        if w.type == "buttonrow" then for _, b in ipairs(w.buttons) do if b.text == text then return b end end end
      end
    end
  end
end

local BORDER = "+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+"

local WARSTATUS = [[
> warstatus
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
|                             Your battle                              |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
| Nagashino (Engagement, Bloody)                                       |
| You fight for Takeda.                                                |
|                                                                      |
| Side                                Players  Sectors  Colours        |
| Oda and Tokugawa                          0       26        0        |
| Takeda                                    1       32        0        |
|                                                                      |
| [====================|====================]                          |
| The scale: evenly poised.                                            |
|                                                                      |
| Takeda: 10 regiments still in the field                              |
|   Baba's horsemen                   Full strength  steady            |
|   Katsuyori's bannermen             Full strength  eager             |
|   Kosaka's troop of the Kai retainersFull strength  eager            |
|   Naito's spearmen                  Full strength  eager             |
|   Saigusa's troop of the Shinano retainersFull strength  eager       |
|   Yamagata's red horsemen           Full strength  eager             |
|   The Sanada horsemen               Full strength  steady            |
|   The Takeda arquebusiers           Full strength  eager             |
|   The force besieging the castle    Full strength  steady            |
|   The garrison of Tobigasuyama      Full strength  eager             |
|                                                                      |
| Oda and Tokugawa: 9 regiments still in the field                     |
|   Ieyasu's bannermen                Full strength  eager             |
|   Nobunaga's bannermen              Full strength  eager             |
|   Okubo's company of the Tokugawa retainersFull strength  eager      |
|   Okudaira's garrison of Nagashino  Full strength  steady            |
|   Sakai's raiders                   Full strength  steady            |
|   Sakuma's arquebusiers             Full strength  steady            |
|   The Oda spearmen                  Full strength  eager             |
|   The arquebusiers behind the palisadeFull strength  steady          |
|   The arquebusiers of the right     Full strength  steady            |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
]]

local WARMAP = [[
> warmap
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
|                              Nagashino                               |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
|                                                                      |
|     % % % . . . ~ . . ^ ^ . . .                                      |
|     % % % . . # ~ . . B . . . .                                      |
|     % % % . . # : . X A . . . .                                      |
|     . . . . . # ~ . . . . . . H                                      |
|     . w . . . # ~ . . . E w . .                                      |
|     . * . . . # b . C D . G . .                                      |
|     . w . . . d ~ . . . . . . .                                      |
|     . . . . . # ~ . F . . . . #                                      |
|     . . . . . # : . . . . . " "                                      |
|     . . . . . # ~ . . . . . " &                                      |
|     . . . . . . ~ . . . . . . .                                      |
|                                                                      |
|                                                                      |
|   X you           . open          % woods         , marsh            |
|   ^ hill          ~ river         : ford          | bridge           |
|   + road          # redoubt       " village       * camp             |
|   w baggage                                                          |
|                                                                      |
|   A-Z your side's units      a-z the enemy's                         |
|   Ground in cyan is held by your side, in red by the enemy.          |
|                                                                      |
|   Mark  Type   Unit                                Men  State        |
|   a     Foot   Sakuma's arquebusiers                 3  steady       |
|   A     Horse  Baba's horsemen                       3  steady       |
|   B     Foot   Takeda foragers                       5  steady       |
|   C     Horse  The Sanada horsemen                   3  steady       |
|   D     Foot   Naito's spearmen                      3  eager        |
|   E     Foot   The Takeda arquebusiers               3  eager        |
|   F     Foot   Takeda foragers                       5  steady       |
|   b     Foot   The arquebusiers behind the palisade    3  steady     |
|   c     Foot   Sakai's raiders                       3  steady       |
|   G     Foot   Katsuyori's bannermen                 3  eager        |
|   H     Horse  Takeda scouts                         4  steady       |
|   d     Foot   The arquebusiers of the right         3  steady       |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
>
]]

local WARMAP_LOCAL = [[
> warmap local
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
|                        Nagashino: around you                         |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
|                                                                      |
|                                                                      |
|                                                                      |
|   % % . . . ~ . . ^ ^ . . .                                          |
|   % % . . # ~ . . B . . . .                                          |
|   % % . . # : . X A . . . .                                          |
|   . . . . # ~ . . . . . . H                                          |
|   w . . . # ~ . . . . w . .                                          |
|   * . . . c : b . E F G . .                                          |
|   w . . . # ~ . D . . . . %                                          |
|   . % . . # ~ . . . . . . #                                          |
|                                                                      |
|   X you           . open          % woods         , marsh            |
|   ^ hill          ~ river         : ford          | bridge           |
|   + road          # redoubt       " village       * camp             |
|   w baggage                                                          |
|                                                                      |
|   A-Z your side's units      a-z the enemy's                         |
|   Ground in cyan is held by your side, in red by the enemy.          |
|                                                                      |
|   Mark  Type   Unit                                Men  State        |
|   a     Foot   Sakuma's arquebusiers                 3  steady       |
|   A     Horse  Baba's horsemen                       3  steady       |
|   B     Foot   Takeda foragers                       5  steady       |
|   C     Horse  The Sanada horsemen                   3  eager        |
|   D     Foot   Takeda foragers                       5  steady       |
|   E     Foot   Naito's spearmen                      3  eager        |
|   b     Foot   The arquebusiers behind the palisade    3  steady     |
|   F     Foot   The Takeda arquebusiers               3  eager        |
|   c     Foot   The arquebusiers of the right         3  steady       |
|   d     Foot   Sakai's raiders                       3  steady       |
|   G     Foot   Katsuyori's bannermen                 3  eager        |
|   H     Horse  Takeda scouts                         4  steady       |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
]]

local WARLOG = [[
> warlog
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
|                          War log: Nagashino                          |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
|   0 The Takeda arquebusiers is eager for the fight.                  |
|   0 The garrison of Tobigasuyama is eager for the fight.             |
|   2 The Sanada horsemen moves on the fort of Tobigasuyama.           |
|   2 Naito's spearmen moves on the fort of Tobigasuyama.              |
|   3 Oda and Tokugawa take the palisade on the Rengo.                 |
|   3 Takeda take Nagashino Castle.                                    |
|   3 Fresh oda-tokugawa troops come up from the camp.                 |
|   3 Okubo's company of the Tokugawa retainers is eager for the       |
|     fight.                                                           |
|   5 Fresh takeda troops come up from the camp.                       |
|   5 Saigusa's troop of the Shinano retainers is eager for the fight. |
|   5 Kosaka's troop of the Kai retainers is eager for the fight.      |
|   7 The Sanada horsemen moves on the palisade on the Rengo.          |
|   7 Yamagata's red horsemen moves on the fort of Tobigasuyama.       |
|   8 The Sanada horsemen is eager for the fight.                      |
|   8 Oda and Tokugawa take Nagashino Castle.                          |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
| warlog <lines> for more; the numbers are minutes of the battle       |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
>
]]

local HONOURS = [[
> honours
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
|                     The Order of the Unforgotten                     |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
| Remembrance to spend      0                                          |
| Rank in the Order         Stranger                                   |
| Battles seen to their end 0                                          |
| Battles won               0                                          |
|                                                                      |
| You are only setting out towards Mourner.                            |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
]]

-- Room.Info, in the order the capture has them
local HALL   = '{ "exits": { "reliquary": 0, "se": 0, "s": 0, "nw": 0, "ne": 0, "n": 0, "sw": 0, "out": 1729, "w": 0, "e": 0 }, "area": "Warfields", "name": "The Hall of Gates", "num": 62431 }'
local MUSTER = '{ "exits": { "gate": 62431 }, "area": "Warfields", "name": "Nagashino: the muster ground", "num": 62433 }'
local CAMP   = '{ "exits": { }, "area": "Warfields", "name": "At Takeda Katsuyori\'s headquarters", "num": 62440 }'
local PLAIN  = '{ "exits": { "n": 0, "s": 0, "w": 0, "e": 62440 }, "area": "Warfields", "name": "On the plain of Shitaragahara", "num": 62440 }'
local FENCES = '{ "exits": { "n": 0, "s": 0, "w": 0, "e": 62440 }, "area": "Warfields", "name": "Before the fences", "num": 62440 }'
local ROAD   = '{ "exits": { "n": 1729, "s": 278 }, "area": "Chaos Overlands", "name": "A road leading north-south", "num": 279 }'
-- Room.Contents
local HQ   = '{ "entry": 1, "full": 1, "items": [ { "type": "monster", "count": 1, "name": "Drummer Nobutsuna Tarobei of Lord\'s Bannermen" }, { "type": "monster", "count": 1, "name": "Standard-bearer Nobutsuna Tsuchiya of Lord\'s Bannermen" }, { "type": "monster", "count": 1, "name": "Lord Takeda Katsuyori, commander of the Takeda army" }, { "type": "monster", "count": 3, "name": "A Takeda hatamoto of Lord\'s Bannermen" } ] }'
local KAI  = '{ "entry": 1, "full": 1, "items": [ { "type": "monster", "count": 1, "name": "Drummer Nobuyasu Sahei of the Kai Retainers" }, { "type": "monster", "count": 1, "name": "Standard-bearer Masahide Obata of the Kai Retainers" }, { "type": "monster", "count": 1, "name": "Colonel Naito Masatoyo of the Kai Retainers" }, { "type": "monster", "count": 3, "name": "A Takeda ashigaru of the Kai Retainers" } ] }'
local BABA = '{ "entry": 1, "full": 1, "items": [ { "type": "monster", "count": 1, "name": "Conch-blower Masanobu Gonbei of Baba\'s Horsemen" }, { "type": "monster", "count": 1, "name": "Colonel Baba Nobuharu of Baba\'s Horsemen" }, { "type": "monster", "count": 2, "name": "A Takeda samurai of Baba\'s Horsemen" } ] }'
local HALL_THINGS = '{ "entry": 1, "full": 1, "items": [ { "type": "item", "count": 1, "name": "A great compass rose of brass set into the floor" }, { "type": "item", "count": 1, "name": "A tall sign of blackened oak" } ] }'
local EMPTY = '{ "entry": 1, "full": 1, "items": [ ] }'

local function onto_the_field()
  gmcp("Room.Info", HALL); gmcp("Room.Info", MUSTER); gmcp("Room.Info", CAMP); gmcp("Room.Info", PLAIN)
end

-- 1. nothing read yet
store = {}
fresh_client(); dofile(PLUGIN)
check(panel and panel.title == "Warfields" and #panel.tabs == 5, "the panel has five tabs")
do
  local names = {}
  for _, t in ipairs(panel.tabs) do names[#names + 1] = t.title end
  check(table.concat(names, " ") == "Battle Map Here Log Honours", "...Battle, Map, Here, Log, Honours")
  local known = { value = 1, text = 1, label = 1, buttonrow = 1 }
  local bad = 0
  for _, t in ipairs(panel.tabs) do for _, w in ipairs(t.widgets) do
    if not known[w.type] or (not w.bind and w.type ~= "buttonrow" and w.type ~= "label") then bad = bad + 1 end
  end end
  check(bad == 0, "every widget has a type the host knows and a bind")
end
check(at(st("summary"), "no battle read yet") and at(st("battle"), "Nothing read yet"), "empty: the Battle tab says nothing is read")
check(at(st("maphdr"), "no map yet") and st("map") == "", "empty: no map")
check(at(st("here"), "Not on a battle's field"), "empty: Here says you are not on a field")
check(at(st("honours"), "Not read yet") and at(st("log"), "Nothing yet"), "empty: Honours and Log wait")
check(#sent == 0 and #emitted == 0, "loading sends nothing and holds nothing")

-- 2. warstatus, as it printed
screen(WARSTATUS)
check(at(st("summary"), "Nagashino") and at(st("summary"), "Engagement, Bloody") and at(st("summary"), "for Takeda"),
      "warstatus: the battle, its size and how hard, and your side (" .. st("summary") .. ")")
check(at(st("battle"), "evenly poised") and at(st("battle"), "[====================|====================]"), "the scale and its bar")
do
  local oda, tak = line_of(st("battle"), "Oda and Tokugawa  "), line_of(st("battle"), "Takeda   ")
  check(oda:find("0%s+26%s+0") and tak:find("1%s+32%s+0"), "each side's players, sectors and colours")
  check(at(tak, "#4BE4FF") and at(oda, "#FF5A5A"), "your side in blue, the enemy in red")
  check(at(st("battle"), "10 regiments in the field") and at(st("battle"), "9 regiments in the field"), "ten Takeda regiments, nine of the enemy's")
  local n = 0
  for l in st("battle"):gmatch("[^\n]+") do if l:find("Full strength", 1, true) then n = n + 1 end end
  check(n == 19, "all nineteen regiments listed with their strength (" .. n .. ")")
  local k = line_of(st("battle"), "Kosaka")
  check(k:find("Kosaka's troop of the Kai retainers%s+Full strength") and at(k, "eager"),
        "a long name that ran into its strength is told apart from it: " .. k)
  local p = line_of(st("battle"), "behind the palisade")
  check(p:find("The arquebusiers behind the palisade%s+Full strength") and at(p, "steady"), "...and the enemy's longest")
  check(at(line_of(st("battle"), "Baba's horsemen"), "@{info}steady") and at(k, "@{success}eager"), "eager and steady in their own colours")
end

-- 3. warmap, the whole field
screen(WARMAP)
check(at(st("maphdr"), "Nagashino") and at(st("maphdr"), "the whole field"), "warmap: the whole field of Nagashino")
do
  local rows = {}
  for l in st("map"):gmatch("[^\n]+") do rows[#rows + 1] = l end
  check(#rows == 11, "eleven rows (" .. #rows .. ")")
  local plain = {}
  for i, r in ipairs(rows) do plain[i] = r:gsub("@{[^}]*}", "") end
  check(plain[1] == "% % % . . . ~ . . ^ ^ . . ." and plain[11] == ". . . . . . ~ . . . . . . .", "the grid as printed, top row to bottom: " .. plain[1])
  check(plain[10] == '. . . . . # ~ . . . . . " &', "...village cells, and a glyph the legend does not name (&), as they are: " .. plain[10])
  check(at(rows[3], "@{#FFE14B,bold}X@{}"), "you are the yellow X on the third row")
  check(at(rows[3], "@{#4BE4FF,bold}A@{}") and at(rows[2], "@{#4BE4FF,bold}B@{}"), "your side's units in blue capitals")
  check(at(rows[6], "@{#FF5A5A,bold}b@{}") and at(rows[7], "@{#FF5A5A,bold}d@{}"), "the enemy's in red small letters")
  check(not at(rows[5], "@{#FF5A5A,bold}w@{}") and at(rows[5], "}w@{}"), "baggage (w) is ground, not an enemy unit")
  local u = st("units")
  local n = 0
  for l in u:gmatch("[^\n]+") do if l:find("steady", 1, true) or l:find("eager", 1, true) then n = n + 1 end end
  check(n == 12, "twelve units in the list (" .. n .. ")")
  check(line_of(u, "The arquebusiers behind the palisade"):find("Foot%s+The arquebusiers behind the palisade%s+3"), "a long unit name keeps its men count")
  check(at(line_of(u, "Takeda scouts"), "Horse") and line_of(u, "Takeda scouts"):find("%s4%s"), "type and men of each")
  check(at(line_of(u, "Sakai's raiders"), "#FF5A5A") and at(line_of(u, "Baba's horsemen"), "#4BE4FF"), "the list coloured by side, like the marks")
end
-- ...and around you
screen(WARMAP_LOCAL)
check(at(st("maphdr"), "around you"), "warmap local: says it is the ground around you")
do
  local rows = {}
  for l in st("map"):gmatch("[^\n]+") do rows[#rows + 1] = (l:gsub("@{[^}]*}", "")) end
  check(#rows == 8 and rows[3] == "% % . . # : . X A . . . .", "eight rows of thirteen, X where it was printed: " .. tostring(rows[3]))
  check(at(line_of(st("units"), "Naito's spearmen"), "}E"), "the marks are this print's own (Naito's spearmen is E here, D on the whole field)")
end

-- 4. warlog: a wrapped entry, a footer, and the border the footer leaves behind
screen(WARLOG)
do
  local n = 0
  for l in st("log"):gmatch("[^\n]+") do if l:find("^@{info}") then n = n + 1 end end
  check(n == 15, "fifteen entries (" .. n .. ")")
  check(at(st("log"), "Okubo's company of the Tokugawa retainers is eager for the fight."), "a wrapped entry is one entry again")
  check(at(st("log"), "War log: Nagashino") and not at(st("log"), "warlog <lines> for more"), "titled; the footer is not an entry")
  check(line_of(st("log"), "Oda and Tokugawa take Nagashino Castle"):find("8"), "each with its minute")
end
screen(HONOURS)
check(line_of(st("honours"), "Rank in the Order"):find("Stranger") and line_of(st("honours"), "Remembrance to spend"):find("0"),
      "honours is read straight after warlog, whose footer left a border open")
check(line_of(st("honours"), "Battles seen to their end"):find("Battles seen to their end%s+@{info,bold}0@{}") and at(st("honours"), "Battles won"),
      "...battles seen and won, a number one space from its label still a number")
check(at(st("honours"), "You are only setting out towards Mourner."), "...and how far to the next rank")

-- 5. boxes that are not ours, and one cut short
do
  local before = st("battle")
  screen(BORDER .. "\n|                               Someone else's box                     |\n" .. BORDER .. "\n| Takeda: 3 regiments still in the field |\n" .. BORDER)
  check(st("battle") == before, "a box with another title changes nothing")
  screen(BORDER .. "\n|                             Your battle                              |\n" .. BORDER .. "\n| Half a battle (Skirmish, Light)   |")
  CLOCK = CLOCK + 60                                        -- ...and the rest never came
  screen(HONOURS)
  check(st("battle") == before and at(st("honours"), "Stranger"), "a box cut short is dropped, and the next one is read whole")
end

-- 6. the field: one room number for all of it
store = {}
fresh_client(); dofile(PLUGIN)
gmcp("Room.Info", HALL); gmcp("Room.Info", MUSTER)
check(#holds() == 0 and at(st("here"), "Not on a battle's field"), "the Hall of Gates and the muster ground are ordinary rooms: mapped, not held")
gmcp("Room.Info", CAMP)
check(#holds() == 0, "(a camp that lists no exits cannot be told from an ordinary room yet)")
gmcp("Room.Info", PLAIN)
check(#holds() == 1 and at(holds()[1], '"on": true'), "a room whose exit leads to its own number is a field: the automapper is held")
check(store.fields == "62440", "...and the number is remembered")
gmcp("Room.Info", FENCES)
check(#holds() == 1, "held once, not once a room")
check(at(st("here"), "Before the fences"), "Here names the room you stand in")
check(at(st("summary"), "on the field"), "with no battle read, the Battle tab says you are on a field")
gmcp("Room.Contents", KAI)
gmcp("Room.Info", MUSTER)
check(#holds() == 2 and at(holds()[2], '"on": false'), "back at the muster ground the hold is let go")
check(at(st("here"), "Not on a battle's field"), "...and Here is empty again")
gmcp("Room.Info", PLAIN)
check(at(st("here"), "No soldiers here"), "back on the field, the room is not shown with the soldiers of the one you left")
gmcp("Room.Info", MUSTER)
gmcp("Room.Info", '{ "exits": { "e": 60494, "w": 0 }, "area": "The Sea of Chaos", "name": "Layer three of the Sea of Chaos", "num": 60494 }')
check(#holds() == 4 and store.fields == "62440", "another area's shared room number (the Sea's) is not ours to hold")
-- a later visit knows the camp at once
fresh_client(); dofile(PLUGIN)
gmcp("Room.Info", MUSTER); gmcp("Room.Info", CAMP)
check(#holds() == 1 and at(st("here"), "headquarters"), "next time the camp itself is known for a field room")
gmcp("Room.Info", ROAD)
check(#holds() == 2, "leaving the area altogether lets go as well")
gmcp("Room.Contents", KAI)                 -- some other area's monsters, as it were
gmcp("Room.Info", CAMP)
check(at(st("here"), "No soldiers here"), "what another area's room listed does not follow you onto the field")
gmcp("Room.Info", ROAD)
gmcp("Room.Info", CAMP)
for _, h in ipairs(disconnect_hooks) do h() end
check(#holds() == 6 and at(holds()[6], '"on": false'), "a disconnect lets the hold go")
gmcp("Room.Info", CAMP)
check(#holds() == 7 and at(holds()[7], '"on": true'), "...and it is taken again on the next field room")

-- 7. who is here, and whose they are
store = {}
fresh_client(); dofile(PLUGIN)
onto_the_field()
gmcp("Room.Contents", HQ)
check(at(line_of(st("here"), "the Takeda army"), "Takeda") and not at(st("here"), "yours") and not at(st("here"), "enemy"),
      "before warstatus a commander's army is named, and nobody is called yours or the enemy's")
gmcp("Room.Contents", KAI)
check(at(st("here"), "the Kai Retainers") and at(st("here"), "6 here"), "a regiment in the room, with how many of it are here")
check(at(st("here"), "Takeda") and not at(st("here"), "yours"), "before warstatus a side's name in a soldier's name is not yet a side")
check(at(st("here"), "Whose they are is told once 'warstatus' has been read"), "...and the tab says what is missing")
screen(WARSTATUS)
check(at(line_of(st("here"), "the Kai Retainers"), "Takeda - yours") and at(line_of(st("here"), "the Kai Retainers"), "#4BE4FF"),
      "after warstatus: the Kai Retainers are Takeda's - yours, in blue")
do
  local h = st("here")
  local c, sb, d, m = h:find("Colonel Naito Masatoyo", 1, true), h:find("Standard-bearer Masahide Obata", 1, true),
                      h:find("Drummer Nobuyasu Sahei", 1, true), h:find("A Takeda ashigaru x3", 1, true)
  check(c and sb and d and m and c < sb and sb < d and d < m, "officer, colour, drum, then the men with their count")
  check(at(line_of(h, "Standard-bearer"), "carries the colour") and at(line_of(h, "Drummer"), "sets the pace"), "the colour and the drum are pointed out")
end
gmcp("Room.Contents", HQ)
check(at(line_of(st("here"), "Lord's Bannermen"), "Takeda - yours"), "a regiment no list names is placed by its own men ('A Takeda hatamoto')")
check(at(line_of(st("here"), "Lord Takeda Katsuyori"), "the army's commander"), "the commander is pointed out")
check(at(line_of(st("here"), "the Takeda army"), "yours"), "...under his army")
check(not at(st("here"), "Kai Retainers"), "a full listing replaces the room's")
gmcp("Room.Contents", '{ "full": 1, "items": [ { "type": "monster", "count": 1, "name": "Drummer Nobutsuna Tarobei of Lord\'s Bannermen" } ] }')
check(at(line_of(st("here"), "Lord's Bannermen"), "Takeda - yours"), "...and stays placed when only its drummer is in the next room")
gmcp("Room.Contents", BABA)
check(at(line_of(st("here"), "Baba's Horsemen"), "Takeda - yours") and at(line_of(st("here"), "Conch-blower"), "sets the pace"), "horsemen, and their conch")
-- MADE UP: no enemy soldier has been captured; the regiments are the enemy's own from warstatus
gmcp("Room.Contents", '{ "full": 1, "items": [ { "type": "monster", "count": 1, "name": "Captain Honda Tadakatsu of Sakai\'s Raiders" }, { "type": "monster", "count": 4, "name": "An Oda ashigaru of the Oda Spearmen" }, { "type": "monster", "count": 1, "name": "Captain Niwa Nagahide of the Oda Spearmen" }, { "type": "monster", "count": 2, "name": "A samurai of the Red Horsemen" }, { "type": "monster", "count": 1, "name": "A Tokugawa samurai of Ieyasu\'s Guard" } ] }')
check(at(line_of(st("here"), "Sakai's Raiders"), "Oda and Tokugawa - the enemy") and at(line_of(st("here"), "Sakai's Raiders"), "#FF5A5A"),
      "an officer with no side in his name is placed by his regiment in the enemy's list")
check(at(line_of(st("here"), "the Oda Spearmen"), "the enemy") and at(line_of(st("here"), "Ieyasu's Guard"), "the enemy"),
      "either word of 'Oda and Tokugawa' in a soldier's name is the enemy's")
do
  local h = st("here")
  check(h:find("Captain Niwa Nagahide", 1, true) < h:find("An Oda ashigaru x4", 1, true), "'An ...' is rank and file too, listed after the officer")
  check(at(line_of(h, "the Red Horsemen"), "Takeda - yours"), "'the Red Horsemen' is found in 'Yamagata's red horsemen'")
end
gmcp("Room.Contents", '{ "full": 1, "items": [ { "type": "monster", "count": 2, "name": "A weary straggler of the Lost Company" }, { "type": "monster", "count": 1, "name": "A stray dog" }, { "type": "item", "count": 1, "name": "A cask of sake" } ] }')
check(at(line_of(st("here"), "the Lost Company"), "side not known"), "a regiment nothing places is said to be unknown, not guessed")
check(not at(st("here"), "stray dog") and not at(st("here"), "sake"), "what is not a soldier of a regiment is left out")
gmcp("Room.Contents", EMPTY)
check(at(st("here"), "No soldiers here"), "an empty room says so")
-- what a regiment's men told belongs to the battle it was told in (MADE UP: a second battle)
screen(BORDER .. "\n|                             Your battle                              |\n" .. BORDER
  .. "\n| Hastings (Skirmish, Light)                                           |\n| You fight for Saxons.                                                |\n|                                                                      |"
  .. "\n| Side                                Players  Sectors  Colours        |\n| Normans                                   0        4        0        |\n| Saxons                                    1        6        0        |\n" .. BORDER)
gmcp("Room.Contents", '{ "full": 1, "items": [ { "type": "monster", "count": 1, "name": "Drummer Nobutsuna Tarobei of Lord\'s Bannermen" } ] }')
check(at(line_of(st("here"), "Lord's Bannermen"), "side not known"), "a new battle's warstatus forgets which side the last battle's regiments were on")
screen(WARSTATUS)
-- off the field, a room's monsters are not soldiers
gmcp("Room.Info", ROAD)
gmcp("Room.Contents", KAI)
check(at(st("here"), "Not on a battle's field"), "Room.Contents outside the Warfields is not read")
gmcp("Room.Info", HALL); gmcp("Room.Contents", HALL_THINGS)
check(at(st("here"), "Not on a battle's field"), "...nor the hall's furniture")

-- 8. the map says when it is stale
store = {}
fresh_client(); dofile(PLUGIN)
onto_the_field()
screen(WARMAP)
check(not at(st("maphdr"), "walked"), "a map just read is current")
gmcp("Room.Info", FENCES); gmcp("Room.Contents", EMPTY)
check(at(st("maphdr"), "you have walked 1 room since"), "one room on: the map says so")
gmcp("Room.Contents", EMPTY)          -- (Room.Info is not sent when it would repeat itself)
check(at(st("maphdr"), "you have walked 2 rooms since"), "...and counts")
screen(WARMAP)
check(not at(st("maphdr"), "walked"), "reading it again starts the count over")

-- 9. the [Warfields] line, in the shape Eldran's log has it; the news itself is MADE UP
screen("[Warfields]: The Sanada horsemen have broken!")
check(at(st("log"), "The Sanada horsemen have broken!") and at(st("log"), "[Warfields]") and not at(st("log"), ": The Sanada"), "news on the [Warfields] line collects on the Log tab")
screen(WARLOG)
check(at(st("log"), "The Sanada horsemen have broken!") and at(st("log"), "War log: Nagashino"), "...above the war log, which does not replace it")
for i = 1, 40 do screen("[Warfields]: news " .. i .. ".") end
check(not at(st("log"), "news 10.") and at(st("log"), "news 11") and at(st("log"), "news 40"), "the last thirty are kept")

-- 10. the alias and the buttons
store = {}
fresh_client(); dofile(PLUGIN)
wf(nil)
check(said("no battle read yet") and said("wf refresh"), "'wf' says what it is and that nothing is read")
wf("refresh")
check(#sent == 0 and said("not on a battle's field"), "'wf refresh' off the field sends nothing and says why")
onto_the_field()
wf("refresh")
check(#sent == 2 and sent[1] == "warstatus" and sent[2] == "warmap", "'wf refresh' on the field sends warstatus and warmap")
screen(WARSTATUS); screen(WARMAP); screen(WARLOG); screen(HONOURS); screen("[Warfields]: made-up news.")
printed = {}; wf("")
check(said("Nagashino, for Takeda - the scale: evenly poised"), "'wf' with a battle read gives it in a line")
wf("forget")
check(at(st("summary"), "on the field") and at(st("maphdr"), "no map yet") and at(st("honours"), "Not read yet")
      and at(st("log"), "Nothing yet"), "'wf forget' clears everything that was read")
do
  local want = { { "Battle", "Refresh (warstatus)", "warstatus" }, { "Map", "Whole field (warmap)", "warmap" },
                 { "Map", "Around you (warmap local)", "warmap local" }, { "Log", "Refresh (warlog)", "warlog" },
                 { "Honours", "Refresh (honours)", "honours" } }
  for _, w in ipairs(want) do
    sent = {}
    local b = button(w[1], w[2])
    if b then b.action() end
    check(b ~= nil and #sent == 1 and sent[1] == w[3], "the " .. w[1] .. " tab's '" .. w[2] .. "' sends " .. w[3])
  end
end

-- ============================================================
-- 0.2.0 (25 Dec 2026). The soldiers and the strengths below are MADE UP in the shapes the
-- captures have; the paging is the server's own (a crowded room of Goran's, 2 Sep 2026).
local function one(name, count)
  return '{ "type": "monster", "count": ' .. (count or 1) .. ', "name": "' .. name .. '" }'
end
local function contents(list, head) gmcp("Room.Contents", '{ ' .. (head or '') .. '"full": 1, "items": [ ' .. table.concat(list, ", ") .. ' ] }') end
local function on_nagashino()
  store = {}
  fresh_client(); dofile(PLUGIN); onto_the_field(); screen(WARSTATUS)
end

-- 11. a name that fits both armies is not guessed at
on_nagashino()
for _, u in ipairs({ "the Arquebusiers", "the Bannermen", "the Spearmen", "the Garrison", "the Retainers" }) do
  contents({ one("Captain Somebody of " .. u) })
  check(at(line_of(st("here"), u), "side not known") and at(line_of(st("here"), u), "@{warning,bold}"), u .. " fits regiments of both sides: not known, and said in the warning colour")
end
contents({ one("Captain Somebody of the Takeda Arquebusiers"), one("Captain Another of the Arquebusiers of the Right") })
check(at(line_of(st("here"), "the Takeda Arquebusiers"), "yours") and at(line_of(st("here"), "Arquebusiers of the Right"), "the enemy"),
      "a whole regiment's name, or a side's word, still tells")
contents({ one("Captain Somebody of the Men") })
check(at(line_of(st("here"), "the Men"), "side not known"), "part of a word ('men' in 'spearmen') is no match")
contents({ one("Captain Somebody of the Raider") })
check(at(line_of(st("here"), "the Raider"), "side not known"), "...nor half of one ('raider' in 'Sakai's raiders')")
contents({ one("A Takeda turncoat of the Oda household") })
check(at(line_of(st("here"), "the Oda household"), "Takeda - yours"), "the soldier's own name goes before his regiment's")
contents({ one("A Takeda runner from Oda of the Lost Company") })
check(at(line_of(st("here"), "the Lost Company"), "side not known"), "a name with both sides' words in it tells nothing")
-- both armies field a regiment of one name, in one room
contents({ one("A Takeda ashigaru of the Archers", 3), one("An Oda ashigaru of the Archers", 2), one("Drummer Nobody of the Archers") })
do
  local yours, foes, unknown = 0, 0, 0
  for l in st("here"):gmatch("[^\n]+") do
    if at(l, "the Archers") then
      if at(l, "yours, 3 here") then yours = yours + 1 elseif at(l, "the enemy, 2 here") then foes = foes + 1
      elseif at(l, "side not known, 1 here") then unknown = unknown + 1 end
    end
  end
  check(yours == 1 and foes == 1 and unknown == 1, "two regiments of one name stand apart, and their drummer is claimed by neither")
end
contents({ one("Drummer Nobody of the Archers") })
check(at(line_of(st("here"), "the Archers"), "side not known"), "...nor in the next room, once both have claimed the name")
on_nagashino()
contents({ one("Drummer Nobody of the Scouts"), one("A Takeda rider of the Scouts", 2) })
check(at(line_of(st("here"), "the Scouts"), "yours, 3 here"), "a man listed before the comrade who tells his side is with him all the same")

-- a regiment's whole name goes before the same words inside a longer one
screen(BORDER .. "\n|                             Your battle                              |\n" .. BORDER
  .. "\n| Towton (Skirmish, Light)                                             |\n| You fight for York.                                                  |\n|                                                                      |"
  .. "\n| Side                                Players  Sectors  Colours        |\n| York                                      1        6        0        |\n| Lancaster                                 0        6        0        |"
  .. "\n|                                                                      |\n| York: 1 regiment still in the field                                  |\n|   The Guard                         Full strength  steady            |"
  .. "\n| Lancaster: 1 regiment still in the field                             |\n|   The Guard of the Bridge           Full strength  steady            |\n" .. BORDER)
contents({ one("Captain Somebody of the Guard"), one("Captain Another of the Guard of the Bridge") })
check(at(line_of(st("here"), "}the Guard@"), "York - yours") and at(line_of(st("here"), "the Guard of the Bridge"), "the enemy"),
      "'the Guard' is York's own Guard, not Lancaster's Guard of the Bridge")
on_nagashino()

-- 12. a crowded room's pages add up
contents({ one("Colonel Naito Masatoyo of the Kai Retainers"), one("A Takeda ashigaru of the Kai Retainers", 3) }, '"pages": 2, "page": 1, ')
contents({ one("A Takeda ashigaru of the Kai Retainers", 2), one("Colonel Baba Nobuharu of Baba's Horsemen") }, '"pages": 2, "page": 2, ')
check(at(st("here"), "Colonel Naito Masatoyo") and at(st("here"), "Colonel Baba Nobuharu"), "page two does not wipe page one")
check(at(st("here"), "A Takeda ashigaru x5") and at(line_of(st("here"), "the Kai Retainers"), "6 here"), "...and men split over the two are one count")
contents({ one("Colonel Baba Nobuharu of Baba's Horsemen") })
check(not at(st("here"), "Naito"), "the next listing starts the room afresh")

-- 13. strength and morale of more than one word, by their columns
do
  local function reg(name, strength, morale)
    return "|   " .. string.format("%-34s%-15s%-20s", name, strength, morale):sub(1, 67) .. "|"
  end
  screen(BORDER .. "\n|                             Your battle                              |\n" .. BORDER
    .. "\n| Nagashino (Engagement, Bloody)                                       |\n| You fight for Takeda.                                                |\n|                                                                      |"
    .. "\n| Side                                Players  Sectors  Colours        |\n| Oda and Tokugawa                          0       26        1        |\n| Takeda                                    1       32        0        |"
    .. "\n|                                                                      |\n| Takeda: 6 regiments still in the field                               |\n"
    .. reg("Baba's horsemen", "Half strength", "badly shaken") .. "\n"
    .. reg("Kosaka's troop of the Kai retainers", "Half strength", "badly shaken") .. "\n"
    .. reg("Naito's spearmen", "A bare handful", "steady") .. "\n"
    .. reg("The Sanada horsemen", "Broken", "") .. "\n"
    .. reg("Saigusa's troop", "Down to a third", "falling back") .. "\n"
    .. "|   Yamagata's red horsemen                                            |\n" .. BORDER)
  local function reads(name, strength, morale)
    local l = line_of(st("battle"), name)
    local plain = l:gsub("@{[^}]*}", ""):gsub("%s+$", "")
    local want = (strength ~= "" and (strength .. (morale ~= "" and "%s+" .. morale or "")) or "") .. "$"
    return plain:find(name, 1, true) ~= nil and plain:find(want) ~= nil and (morale == "" or at(l, "}" .. morale .. "@{}") ~= nil), plain
  end
  for _, c in ipairs({ { "Baba's horsemen", "Half strength", "badly shaken" }, { "Kosaka's troop of the Kai retainers", "Half strength", "badly shaken" },
                       { "Naito's spearmen", "A bare handful", "steady" }, { "The Sanada horsemen", "Broken", "" },
                       { "Saigusa's troop", "Down to a third", "falling back" }, { "Yamagata's red horsemen", "", "" } }) do
    local ok, got = reads(c[1], c[2], c[3])
    check(ok, "columns: " .. c[1] .. " / " .. c[2] .. " / " .. c[3] .. "  (" .. got .. ")")
  end
  check(at(line_of(st("battle"), "Baba's horsemen"), "@{warning}badly shaken"), "a morale not seen before is in the warning colour")
  screen((WARMAP:gsub("Baba's horsemen                       3  steady      ", "Baba's horsemen                       3  badly shaken")))
  check(at(line_of(st("units"), "Baba's horsemen"), "@{warning}badly shaken"), "...and a unit on the map keeps its line and its two words")
end

-- 14. only colours the client has
do
  local TOK = { dim = 1, accent = 1, info = 1, success = 1, warning = 1, error = 1, text = 1 }
  local bad = {}
  local function sweep()
    for k, v in pairs(state) do
      for spec in tostring(v):gmatch("@{([^},]+)[^}]*}") do
        if not TOK[spec] and not spec:find("^#%x%x%x%x%x%x$") then bad[#bad + 1] = k .. ":" .. spec end
      end
    end
  end
  sweep() ; contents({ one("Captain Somebody of the Arquebusiers") }) ; sweep()
  check(#bad == 0, "every colour used is one the client knows (" .. table.concat(bad, " ") .. ")")
end

-- 15. the drawn tabs (plugin API 1.26)
check(state["plugin.3s-warfields.r.battle"] == nil and panel.tabs[2].widgets[5].type == "text", "an older host gets the text tabs and no drawn rows")
HOST_API = "1.28"
store = {}
fresh_client(); dofile(PLUGIN)
do
  local kinds, KNOWN = {}, { entries = 1, buttonrow = 1, colorgrid = 1, text = 1, label = 1, value = 1 }
  local ok = true
  for _, t in ipairs(panel.tabs) do for _, w in ipairs(t.widgets) do ok = ok and KNOWN[w.type] ~= nil ; kinds[w.type] = (kinds[w.type] or 0) + 1 end end
  check(ok and kinds.colorgrid == 1 and kinds.entries == 5 and kinds.buttonrow == 5, "drawn: rows on four tabs, a grid for the map, the buttons kept")
end
check(at(st("r.head"), "No battle read yet"), "drawn: nothing read yet says so")
onto_the_field(); screen(WARSTATUS); screen(WARMAP); screen(HONOURS)
check(at(st("r.head"), "Nagashino\tEngagement, Bloody") and at(st("r.head"), "for Takeda\t#4BE4FF"), "drawn: the battle as the heading, your side its badge")
check(line_of(st("r.battle"), "Oda and Tokugawa\t"):find("0 players, 26 sectors, 0 colours\tenemy\t#FF5A5A") ~= nil
      and at(line_of(st("r.battle"), "Takeda\t"), "1 player, "), "drawn: the sides, one player and not players")
check(line_of(st("r.battle"), "Kosaka") == "Kosaka's troop of the Kai retainers\tFull strength\teager\tsuccess\t", "drawn: a regiment is a row: " .. line_of(st("r.battle"), "Kosaka"))
do
  local g, n = {}, 0
  for l in st("r.grid"):gmatch("[^\n]+") do g[#g + 1] = l end
  check(#g == 11 and #g[1] == 14 and g[3] == "%%%..#:.XA....", "drawn: the map a tile a cell: " .. tostring(g[3]))
  check(g[5] == ".$...#~...E$.." , "drawn: baggage is not an enemy's w: " .. tostring(g[5]))
  local grid
  for _, w in ipairs(panel.tabs[2].widgets) do if w.type == "colorgrid" then grid = w end end
  for _, l in ipairs(g) do for ch in l:gmatch(".") do if not grid.palette[ch] then n = n + 1 end end end
  check(n == 0, "drawn: every tile has a colour")
  check(grid.palette["A"] == "#4BE4FF" and grid.palette["a"] == "#FF5A5A" and grid.palette["X"] == "#FFE14B" and at(grid.labels, "A") and at(grid.labels, "a"),
        "drawn: your units blue, the enemy's red, you yellow, the letters on them")
  check(not at(grid.labels, "."), "drawn: bare ground carries no letter")
end
check(at(line_of(st("r.units"), "Sakai's raiders"), "c  Sakai's raiders\tFoot") and at(line_of(st("r.units"), "Sakai's raiders"), "#FF5A5A"), "drawn: the units by side")
gmcp("Room.Contents", KAI)
check(at(line_of(st("r.here"), "the Kai Retainers"), "6 here\tTakeda - yours\t#4BE4FF") and at(line_of(st("r.here"), "Standard-bearer"), "> ")
      and at(line_of(st("r.here"), "Standard-bearer"), "carries the colour"), "drawn: the room's soldiers under their regiment")
check(line_of(st("r.honours"), "Rank in the Order") == "Rank in the Order\t\tStranger\t\t", "drawn: honours")
wf("forget")
check(at(st("r.head"), "On the field") and st("r.battle") == "" and st("r.grid") == "" and st("r.units") == "", "drawn: 'wf forget' clears these too")
HOST_API = nil


-- ============================================================
-- 0.3.0 (25 Dec 2026): Fushimi Castle, from Eldran's log and captures of that morning.
local function framed(title, body)
  local L = { BORDER, "|" .. title .. "|", BORDER }
  for _, l in ipairs(body) do L[#L + 1] = "| " .. l .. string.rep(" ", 68 - #l) .. " |" end
  L[#L + 1] = BORDER
  return table.concat(L, "\n")
end
local function status_of(name, mine, other)
  return framed("                             Your battle                              ", {
    name .. " (Skirmish, Fierce)", "You fight for " .. mine .. ".", "",
    "Side                                Players  Sectors  Colours",
    string.format("%-41s 0        8        0", other), string.format("%-41s 1        6        0", mine), "",
    "[====================|====================]", "The scale: evenly poised." })
end
local FUSHIMI = status_of("Fushimi Castle", "Tokugawa", "The West")
local function a_map(rows, units, name)
  local b = { "" }
  for _, r in ipairs(rows) do b[#b + 1] = "    " .. r:gsub(".", "%0 ") end
  b[#b + 1] = ""
  b[#b + 1] = "  Mark  Type   Unit                                Men  State"
  for _, u in ipairs(units or {}) do b[#b + 1] = string.format("  %s     Foot   %-36s %d  steady", u[1], u[2], u[3] or 4) end
  return framed("                            " .. (name or "Fushimi Castle") .. "                            ", b)
end
local function info(ex, name)
  local t = {}
  for d in ex:gmatch("%a") do t[#t + 1] = '"' .. d .. '": 0' end
  if ex ~= "" then t[1] = t[1]:gsub("0$", "62440") end
  gmcp("Room.Info", '{ "exits": { ' .. table.concat(t, ", ") .. ' }, "area": "Warfields", "name": "' .. (name or "In the castle courtyards") .. '", "num": 62440 }')
end
local function tick(sec) for _ = 1, sec * 2 do for _, f in ipairs(timers) do f() end end end
local function typed(cmd) for _, h in ipairs(command_hooks) do h(cmd) end end
local function vitals(hp) gmcp("Char.Vitals", '{ "hp": ' .. hp .. ', "maxhp": 1000 }') end
local function entry(list) contents(list or {}, '"entry": 1, ') end
local OWN_CAMP = { one("Drummer Nobumasa Hachibei of Lord's Bannermen"), one("Torii Mototada, commander of the Oda-Tokugawa army"), one("An Oda-Tokugawa hatamoto of Lord's Bannermen", 4) }
local UKITA = { one("Lord Kobayakawa Hideaki of the Ukita Retainers"), one("A Western ashigaru of the Ukita Retainers", 3) }
local function enlist()
  store = {}
  fresh_client(); dofile(PLUGIN)
  gmcp("Room.Info", MUSTER)
  screen("Your name goes into the ledger of Tokugawa. You are sent to the camp.")
  info("", "In the garrison's quarters"); entry(OWN_CAMP)
end

-- 16. whose men: an army is not always called what its side is
enlist()
check(#holds() == 1, "the camp you enlist into is a field at once, on a first visit too")
screen(FUSHIMI)
check(at(line_of(st("here"), "Lord's Bannermen"), "Tokugawa - yours") and at(line_of(st("here"), "the Oda-Tokugawa army"), "Tokugawa - yours"),
      "'An Oda-Tokugawa hatamoto' and 'the Oda-Tokugawa army' are Tokugawa's")
info("nsew"); entry(UKITA)
check(at(line_of(st("here"), "the Ukita Retainers"), "The West - the enemy"), "'A Western ashigaru' is The West's, and so is the lord of his regiment")
check(line_of(st("here"), "the Ukita Retainers"):find("4 here") ~= nil, "...all four of them")
-- MADE UP: names no rule can place
entry({ one("A Welsh archer of the Marches", 2) })
check(at(st("here"), "side not known"), "two letters in common with 'The West' make no Western man")
entry({ one("A Butternut rifleman of the Texas Brigade", 2) })
check(at(st("here"), "side not known"), "a name nothing places is not placed")
gmcp("Char.Combat", '{ "target": "Stabby", "rounds": 1, "attacker": "A Butternut rifleman of the Texas Brigade", "attacker_hp": 90 }')
check(at(st("here"), "side not known"), "...nor by whom he fights, when it is not you")
gmcp("Char.Combat", '{ "target": "you", "rounds": 1, "attacker": "A Butternut rifleman of the Texas Brigade", "attacker_hp": 90 }')
check(at(line_of(st("here"), "the Texas Brigade"), "the enemy") or at(line_of(st("here"), "Texas Brigade"), "the enemy"), "a man who attacks you is the enemy's, and so is his army")
gmcp("Char.Combat", '{ "target": "you", "rounds": 1, "attacker": "An Oda-Tokugawa hatamoto of Lord\'s Bannermen", "attacker_hp": 90 }')
entry(OWN_CAMP)
check(at(line_of(st("here"), "Lord's Bannermen"), "yours"), "...but no blow makes an enemy of your own army")
do
  fresh_client(); dofile(PLUGIN); info("nsew")
  screen("Your name goes into the ledger of the Union. You are sent to the camp.")
  info(""); entry({ one("A Federal private of the Iron Brigade", 3) }) ; info("nsew") ; entry({ one("A Butternut private of the Texas Brigade", 3) })
  screen(status_of("Gettysburg", "The Union", "The Confederacy"))
  entry({ one("A Federal private of the 20th Maine", 3) })
  check(at(st("here"), "The Union - yours"), "the men in the camp you enlisted into are yours, whatever they are called")
  entry({ one("A Butternut private of the Texas Brigade", 3) })
  check(at(st("here"), "side not known"), "...and only the camp's: the next room's are not")
  screen(status_of("Hastings", "Normans", "Saxons"))
  entry({ one("A Norman knight of the Household"), one("A Saxon thegn of the Fyrd") })
  check(at(line_of(st("here"), "the Household"), "yours") and at(line_of(st("here"), "the Fyrd"), "the enemy"), "'Normans' fields 'A Norman knight'")
  entry({ one("A Federal private of the 20th Maine", 3) })
  check(at(st("here"), "side not known"), "another battle forgets what the last one's armies were called")
end

-- 17. the map's new ground, and the news
enlist(); screen(FUSHIMI)
screen("[Warfields]: Ukita's bannermen is eager for the fight.")
check(at(st("log"), "}Ukita's bannermen is eager"), "the news line without its colon")
screen("The Shimazu warriors is working round your north side!")
check(at(st("log"), "working round your north side!"), "a flank being turned is news too")
HOST_API = "1.28"
enlist(); screen(FUSHIMI)
screen(a_map({ "...=======", "..b=\"G\"\"\"=", "..-=\"\"\"D\"=", "w..=\"\"F\"\"=", "w*a/\"E\"\"\"=", "...=\"&\"X\"=" }, { { "a", "Kobayakawa's storming party" }, { "b", "The Shimazu warriors" }, { "D", "The defenders" }, { "E", "Ietada's men" }, { "F", "Servants" }, { "G", "The north tower" } }))
do
  local g = {}
  for l in st("r.grid"):gmatch("[^\n]+") do g[#g + 1] = l end
  check(g[5] == '$*a/"E"""=' and g[3] == '..-="""D"=', "walls, breach and trench stay themselves; baggage is told from a wall: " .. tostring(g[5]))
  for _, w in ipairs({ "wall", "breach", "bastion", "trench", "baggage" }) do check(at(st("r.legend"), w), "the legend names the " .. w) end
end
HOST_API = nil

-- 18. one square is 2 x 2 rooms: Eldran's walk, step by step, with the maps he asked for.
-- Each map must agree with where the steps have put us; the plugin shows it by never having
-- to start over - and by knowing, at the end, exactly which room this is.
do
  enlist(); screen(FUSHIMI)
  local function m(rows) screen(a_map(rows, { { "a", "Kobayakawa's storming party" } })) end
  local function go(d, ex) typed(d) ; info(ex) ; entry() end
  local function rows(r5, r6) return { "...=======", "...=\"\"\"\"\"=", "..-=\"\"\"\"\"=", "w..=\"\"\"\"\"=", r5, r6, "..-=\"\"\"\"\"=", "..-=======" } end
  m(rows('w*a/"""""=', '...="&"X"='))
  go("w", "wesn"); go("w", "wesn"); go("w", "wesn")
  m(rows('w*a/"""""=', '...="&X""='))
  go("w", "wesn")
  m(rows('w*a/"""""=', '...="X"""='))
  go("n", "wesn"); go("w", "wesn"); go("w", "wesn"); go("w", "esn")
  m(rows('w*a/"""""=', '...=X&"""='))
  go("n", "wesn"); go("w", "wen")
  m(rows('w*aX"""""=', '...="&"""='))
  go("w", "wen"); go("w", "wesn")
  m(rows('w*X/"""""=', '...="&"""='))
  sent = {}
  -- the south-east room of the third square of the fifth row: the breach is one step east
  wf("walk")
  tick(1)
  check(sent[1] == "warmap", "'wf walk' reads the map first")
  m(rows('w*X/""a""=', '...="&"""='))
  tick(1)
  check(sent[2] == "e", "...then steps for the breach, the one way through the wall (" .. tostring(sent[2]) .. ")")
end

-- ---- a field to walk on: a server that answers as the captures do. SIM.men: rooms -> soldiers.
local SIM
local function sim_new(rows, x, y)
  SIM = { k = 2, rows = rows, x = x, y = y, men = {}, units = {}, hp = 1000, river = false, shut = {}, last = "", kills = {}, log = {} }
  return SIM
end
local function cell(x, y) local r = SIM.rows[math.ceil(y / SIM.k)] ; local c = math.ceil(x / SIM.k) ; return r and c >= 1 and r:sub(c, c) or "" end
local function open(x, y) local c = cell(x, y) ; return c ~= "" and c ~= "=" and not (SIM.river and c == "~") end
local D = { n = { 0, -1 }, s = { 0, 1 }, w = { -1, 0 }, e = { 1, 0 } }
local function sim_exits() local t = "" for _, d in ipairs({ "n", "e", "s", "w" }) do if not SIM.shut[SIM.x .. "," .. SIM.y .. d] and open(SIM.x + D[d][1], SIM.y + D[d][2]) then t = t .. d end end return t end
-- what 'look' prints; on the field it is the only word of who is still there
local function sim_look()
  local L = { "", "In the castle courtyards (w,e,s,n)        @", "", "Trampled ground.", "    There are four obvious exits: north, south,", "                                  east, west" }
  for i, m in ipairs(SIM.men[SIM.x .. "," .. SIM.y] or {}) do
    if m[2] > 0 and not m.ghost then L[#L + 1] = m[1] .. (i == 1 and " [scratched]" or "") .. (m[2] > 1 and " {" .. m[2] .. "}" or "") .. "." end
  end
  L[#L + 1] = "Stabby, the Entropy Herald {Offensive}."
  L[#L + 1] = ">"
  screen(table.concat(L, "\n"))
end
local function sim_list(head)
  local l = {}
  for _, s in ipairs(SIM.men[SIM.x .. "," .. SIM.y] or {}) do if s[2] > 0 then l[#l + 1] = one(s[1], s[2]) end end
  if SIM.pet then l[#l + 1] = one(SIM.pet) end
  contents(l, head)
end
-- what is in sight from here, as Room.Map draws it: two characters a room, "m" where somebody is
local function sim_sight()
  local g = {}
  for y = 1, 9 do g[y] = {} for x = 1, 17 do g[y][x] = " " end end
  g[5][9] = "@"
  for _, d in ipairs({ "n", "e", "s", "w" }) do
    for i = 1, 2 do
      local x, y = SIM.x + D[d][1] * i, SIM.y + D[d][2] * i
      if not open(x, y) then break end
      local n = 0
      for _, m in ipairs(SIM.men[x .. "," .. y] or {}) do n = n + m[2] end
      g[5 + 2 * i * D[d][2]][9 + 2 * i * D[d][1]] = n > 0 and "m" or "O"
    end
  end
  local rows = {}
  for y = 1, 9 do rows[y] = '"' .. table.concat(g[y]) .. '"' end
  gmcp("Room.Map", '{ "rows": [ ' .. table.concat(rows, ", ") .. ' ] }')
end
local function sim_room()
  local ex = sim_exits()
  local name = SIM.names and (SIM.names[SIM.x .. "," .. SIM.y] or "On the plain below the heights")
  if ex .. (name or "") ~= SIM.last then info(ex, name) end          -- not sent when it would repeat itself
  SIM.last = ex .. (name or "")
  if cell(SIM.x, SIM.y) == "~" then SIM.wet = true end
  if not SIM.dark then sim_sight() end
  if SIM.quiet then return else sim_list('"entry": 1, ') end
end
local function sim_map()
  local rows, units = {}, {}
  for i, r in ipairs(SIM.rows) do rows[i] = r end
  local function put(cx, cy, ch) rows[cy] = rows[cy]:sub(1, cx - 1) .. ch .. rows[cy]:sub(cx + 1) end
  for i, u in ipairs(SIM.units) do
    if not u.gone and (not SIM.eyes or math.abs(u.x - SIM.x) + math.abs(u.y - SIM.y) <= SIM.eyes) then put(math.ceil(u.x / SIM.k), math.ceil(u.y / SIM.k), u.mark) ; units[#units + 1] = { u.mark, u.name } end
  end
  put(math.ceil(SIM.x / SIM.k), math.ceil(SIM.y / SIM.k), "X")
  screen(a_map(rows, units, SIM.field))
end
local function sim_answer(cmd)
  SIM.log[#SIM.log + 1] = cmd
  if D[cmd] then
    local x, y = SIM.x + D[cmd][1], SIM.y + D[cmd][2]
    if SIM.names and not open(x, y) then return screen("You cannot go " .. ({ n = "north", s = "south", e = "east", w = "west" })[cmd] .. ".\n>") end
    if SIM.shut[SIM.x .. "," .. SIM.y .. cmd] or (SIM.refuse and SIM.refuse[SIM.x .. "," .. SIM.y .. cmd]) then return end
    if SIM.held == SIM.x .. "," .. SIM.y and SIM.men[SIM.held][1][2] > 0 then return end
    if open(x, y) and not SIM.stuck then SIM.x, SIM.y = x, y ; sim_room() end
  elseif cmd == "warmap" then if not SIM.deaf then sim_map() end
  elseif cmd == "warstatus" then screen(SIM.status or FUSHIMI)
  elseif cmd == "plant colour" then
    if SIM.names and not (SIM.names[SIM.x .. "," .. SIM.y] or ""):find("camp") then
      SIM.wrong = (SIM.wrong or 0) + 1
      return screen("Plant it in your own army's camp, where all can see it.\n>")
    end
    SIM.plants = (SIM.plants or 0) + 1
    if SIM.plants > (SIM.slow or 0) then
      SIM.planted = SIM.x .. "," .. SIM.y ; SIM.status = nil
      if not SIM.wordless then screen("Goran plants the taken colour of McLaws' division before the camp, and\nthe army roars!\n>") end
    end
  elseif cmd == "look" then if not SIM.blind then sim_look() end
  elseif cmd:find("^kill ") then
    local w = cmd:sub(6)
    SIM.kills[#SIM.kills + 1] = w
    for _, s in ipairs(SIM.men[SIM.x .. "," .. SIM.y] or {}) do
      if s[2] > 0 and not s.ghost and (" " .. (s[1]:lower():match("^(.-) of ") or s[1]:lower()) .. " " .. (SIM.army and SIM.army[s[1]] or "") .. " "):find(" " .. w .. " ", 1, true) and not (SIM.dud or {})[w] then SIM.fight = s ; SIM.rounds = 0 return end
    end
    if not SIM.mute then screen("There is no " .. w .. " here.") end
  end
end
-- run the world for some seconds: what was sent is answered, a fight goes a round every two
local beat = 0
local function run(sec)
  for _ = 1, sec * 2 do
    beat = beat + 1
    tick(0.5)
    while #sent > 0 do sim_answer(table.remove(sent, 1)) end
    if SIM.fight and beat % 4 == 0 then
      SIM.rounds = SIM.rounds + 1
      if SIM.hurt then SIM.hp = SIM.hp - SIM.hurt ; vitals(SIM.hp) end
      if SIM.rounds >= 3 and not SIM.endless then
        SIM.fight[2] = SIM.fight[2] - 1 ; SIM.fight = nil
        gmcp("Char.Combat", '{ "target": "", "rounds": 0, "attacker": "", "attacker_hp": 0 }')
        local left = 0
        for _, s in ipairs(SIM.men[SIM.x .. "," .. SIM.y]) do left = left + s[2] end
        if left == 0 then for _, u in ipairs(SIM.units) do if u.x == SIM.x and u.y == SIM.y then u.gone = true end end end
      else gmcp("Char.Combat", '{ "target": "you", "rounds": ' .. SIM.rounds .. ', "attacker": "' .. SIM.fight[1] .. '", "attacker_hp": 50 }') end
    end
  end
end
local function sim_start(hp)
  enlist(); screen(FUSHIMI); vitals(hp or SIM.hp) ; SIM.hp = hp or SIM.hp
  sim_room() ; sent = {}
end
local function walk_text() return (st("walk"):gsub("@{[^}]*}", "")) end
local function count(list, what) local n = 0 for _, x in ipairs(list) do if x == what then n = n + 1 end end return n end
local CASTLE = { "...=======", "...=\"\"\"\"\"=", "...=\"\"\"\"\"=", ".../\"\"\"\"\"=", "...=\"\"\"\"\"=", "...=======" }

-- 19. walk only: to the enemy, and not a blow
sim_new(CASTLE, 17, 9)
SIM.units = { { mark = "a", name = "Kobayakawa's storming party", x = 3, y = 4 } }
SIM.men["3,4"] = { { "Lord Kobayakawa Hideaki of the Ukita Retainers", 1 }, { "A Western ashigaru of the Ukita Retainers", 2 } }
sim_start()
wf("walk") ; run(60)
check(SIM.x == 3 and SIM.y == 4, "walk: through the breach to the room the enemy stands in, wherever in his square (" .. SIM.x .. "," .. SIM.y .. ")")
check(#SIM.kills == 0, "walk: nothing is attacked")
check(said("the enemy is here: Lord Kobayakawa Hideaki, A Western ashigaru x2") and at(walk_text(), "your fight"), "walk: it says who is there and that the fight is yours")
do local n = 0 for _, l in ipairs(printed) do if at(l, "the enemy is here") then n = n + 1 end end check(n == 1, "...once, not every second") end
do
  local moves = 0 for _, c in ipairs(SIM.log) do if D[c] then moves = moves + 1 end end
  check(moves <= 26, "walk: by a short way (" .. moves .. " steps; 19 is the shortest)")
end
-- you win your fight: on it goes, to the next
SIM.units[2] = { mark = "b", name = "Ladder parties", x = 5, y = 11 }
SIM.men["5,11"] = { { "A Western ashigaru of the Ladder Men", 1 } }
SIM.men["3,4"][1][2] = 0 ; SIM.men["3,4"][2][2] = 0 ; SIM.units[1].gone = true         -- (and Room.Contents does not say so)
run(60)
check(SIM.x == 5 and SIM.y == 11 and #SIM.kills == 0, "walk: the room clear, it goes on to the next unit")
wf("stop")
check(at(walk_text(), "Not walking"), "'wf stop' stops it") ; SIM.log = {}
SIM.men["5,11"] = nil ; run(30)
check(#SIM.log == 0, "...and nothing more is sent")

-- 20. walk and fight
sim_new(CASTLE, 17, 9)
SIM.units = { { mark = "a", name = "Kobayakawa's storming party", x = 3, y = 4 }, { mark = "b", name = "Ladder parties", x = 5, y = 11 } }
SIM.men["3,4"] = { { "Lord Kobayakawa Hideaki of the Ukita Retainers", 1 }, { "A Western ashigaru of the Ukita Retainers", 2 } }
SIM.men["5,11"] = { { "A Western ashigaru of the Ladder Men", 1 } }
sim_start()
wf("fight") ; run(240)
check(table.concat(SIM.kills, " "):find("hideaki") and count(SIM.kills, "western") == 3 and #SIM.kills == 4, "fight: each man of both units attacked once (" .. table.concat(SIM.kills, " ") .. ")")
check(SIM.units[1].gone and SIM.units[2].gone and not at(walk_text(), "Not walking"), "fight: both units gone, it goes looking for more (" .. walk_text() .. ")")
check(not at(walk_text(), "Not walking"), "...still at it")
for _, h in ipairs(idle_hooks) do h() end
check(at(walk_text(), "Not walking") and at(walk_text(), "idle guard") and #notified == 1, "the idle guard stops it, and tells you")

-- 21. friend and enemy in one room
local function mixed(foes, dud)
  sim_new(CASTLE, 17, 9)
  SIM.units = { { mark = "a", name = "Kobayakawa's storming party", x = 15, y = 9 } }
  SIM.men["15,9"] = foes
  SIM.dud = dud
  sim_start() ; wf("fight") ; run(40)
end
mixed({ { "An Oda-Tokugawa ashigaru of the Oda Retainers", 2 }, { "A Western ashigaru of the Ukita Retainers", 2 } })
check(count(SIM.kills, "western") == 2 and #SIM.kills == 2 and SIM.men["15,9"][1][2] == 2,
      "fight: beside your own ashigaru the enemy's are attacked by their army's word (" .. table.concat(SIM.kills, " ") .. ")")
mixed({ { "An Oda-Tokugawa samurai of the Oda Retainers", 2 }, { "A Western-born samurai of the Ukita Retainers", 2 } })
check(SIM.kills[1] == "samurai", "fight: with no word of his own, the one he shares with your samurai: the game lets nobody strike his own")
mixed({ { "A Western-born samurai of the Ukita Retainers", 2 } }, { samurai = true })
check(SIM.x == 15 and at(walk_text(), "yours to start") and said("not attacking: no word I know works on A Western-born samurai x2"), "a man no word works on is left to you, and it says so")
wf("stop")
mixed({ { "An Oda-Tokugawa samurai of the Oda Retainers", 2 }, { "Lord Kobayakawa Hideaki of the Ukita Retainers", 1 }, { "A Western-born samurai of the Ukita Retainers", 2 } })
check(SIM.kills[1] == "hideaki", "one with a word of his own goes first")
mixed({ { "An Oda-Tokugawa ashigaru of the Oda Retainers", 2 } })
check(#SIM.kills == 0, "your own men are never attacked")
mixed({ { "A Western ashigaru of the Ukita Retainers", 2 } }, { western = true })
check(SIM.kills[1] == "western" and SIM.kills[2] == "ashigaru" and count(SIM.kills, "western") <= 2 and SIM.men["15,9"][1][2] == 0, "a word the game does not know is followed by the next (" .. table.concat(SIM.kills, " ") .. ")")
mixed({ { "A Butternut rifleman of the Texas Brigade", 2 } })
check(#SIM.kills == 0 and said("side not known: A Butternut rifleman x2"), "a man of a side not known is not attacked")
sim_new(CASTLE, 17, 9)
SIM.pet = "Spirit of the Woods"
SIM.units = { { mark = "a", name = "Kobayakawa's storming party", x = 3, y = 4 } }
SIM.men["3,4"] = { { "A Western ashigaru of the Ukita Retainers", 2 } }
sim_start() ; wf("walk") ; run(60)
check(SIM.x == 3 and SIM.y == 4, "a creature that follows you from room to room does not hold the walk up")

-- 22. the HP floor
sim_new(CASTLE, 17, 9)
SIM.units = { { mark = "a", name = "Kobayakawa's storming party", x = 13, y = 9 } }
SIM.men["13,9"] = { { "A Western ashigaru of the Ukita Retainers", 3 } }
SIM.endless, SIM.hurt = true, 200
sim_start() ; wf("fight")
for _ = 1, 40 do if SIM.x ~= 13 then run(0.5) end end
do
  local at_x = SIM.x
  for _ = 1, 20 do if SIM.x ~= 13 then break end run(1) end
  SIM.fight = nil ; gmcp("Char.Combat", '{ "target": "", "rounds": 0, "attacker": "", "attacker_hp": 0 }')
  local hp = SIM.hp
  check(at_x == 13 and SIM.x ~= 13 and hp < 500 and hp >= 200, "fight: under half its HP it steps back the way it came (at " .. hp .. ")")
  run(15)
  check(SIM.x == 14 or SIM.x == 15, "...as far as the first room without an enemy (" .. SIM.x .. ")")
  check(at(walk_text(), "resting until 90% HP") and said("falling back until 90%"), "...and rests there, saying so")
  local kills = #SIM.kills
  vitals(800) ; run(10)
  check(#SIM.kills == kills and at(walk_text(), "resting"), "80% is not yet enough")
  SIM.hurt, SIM.endless = nil, nil ; vitals(900) ; SIM.hp = 900 ; run(40)
  check(#SIM.kills > kills, "at 90% it goes back and fights on")
end
wf("stop")
sim_new(CASTLE, 17, 9)
SIM.units = { { mark = "a", name = "Kobayakawa's storming party", x = 13, y = 9 } }
SIM.men["13,9"] = { { "A Western ashigaru of the Ukita Retainers", 3 } }
sim_start(400) ; wf("walk") ; run(20)
check(SIM.x == 17 and said("not walking on until 90%"), "walk: under the floor it does not lead you to the next fight")
vitals(1000) ; run(20)
check(SIM.x == 13, "...and does once you are fit")
vitals(300) ; run(20)
check(SIM.x == 13 and SIM.y == 9, "walk: in a fight that is yours it does not pull you out")
wf("stop")
printed = {} ; wf("hp 30 70") ; check(store.hp == "30 70" and at(walk_text(), "under 30% HP, goes on at 70%"), "'wf hp' sets and keeps the floor")
printed = {} ; wf("hp 80 20") ; check(store.hp == "30 70" and said("like 'wf hp 50 90'"), "...a resume under the floor is refused")
wf("hp 0") ; check(at(walk_text(), "No HP floor"), "...0 turns it off")
wf("hp 30 70") ; dofile(PLUGIN) ; check(at(walk_text(), "under 30% HP"), "...and it is there next time")
enlist() ; printed = {} ; wf("fight")
check(at(walk_text(), "Not walking") and said("your HP has not been reported yet"), "no fighting on a floor with no number behind it")

-- 23. carried off, stuck, or off the field
sim_new(CASTLE, 17, 9)
SIM.units = { { mark = "a", name = "Kobayakawa's storming party", x = 3, y = 4 } } ; SIM.men["3,4"] = { { "A Western ashigaru of the X", 1 } } ; SIM.endless = true
sim_start() ; wf("fight") ; run(6)
SIM.y = SIM.y - 1 ; sim_room() ; screen("Your legs run away with you north.")
check(at(walk_text(), "your wimpy took you n") and #notified == 1, "a wimpy retreat stops it")
sent = {} ; run(10) ; check(#SIM.log > 0 and #sent == 0, "...for good")
wf("fight") ; run(60) ; check(SIM.x <= 4 and SIM.y >= 3 and SIM.y <= 4, "'wf fight' again finds its place and goes on (" .. SIM.x .. "," .. SIM.y .. ")")
sim_new(CASTLE, 17, 9)
SIM.units = { { mark = "a", name = "x", x = 3, y = 4 } } ; SIM.stuck = true
sim_start() ; wf("walk") ; run(60)
check(at(walk_text(), "could not get on") and #notified == 1, "steps that lead nowhere stop it")
sim_new(CASTLE, 17, 9) ; SIM.deaf = true
sim_start() ; wf("walk") ; run(60)
check(at(walk_text(), "'warmap' does not answer") and count(SIM.log, "warmap") == 3, "so does a map that never comes")
sim_new(CASTLE, 17, 9) ; SIM.units = { { mark = "a", name = "x", x = 3, y = 4 } }
sim_start() ; wf("walk") ; run(4) ; gmcp("Room.Info", HALL) ; SIM.log = {} ; run(10)
check(at(walk_text(), "off the field") and #SIM.log == 0, "off the field it stops")
printed = {} ; wf("walk") ; check(said("not on a battle's field") and at(walk_text(), "Not walking"), "...and does not start there")
sim_start() ; wf("walk") ; run(2) ; for _, h in ipairs(disconnect_hooks) do h() end
check(at(walk_text(), "Not walking"), "a disconnect stops it")

-- 24. the river: round by the ford when the water is shut, and a square with an enemy in it is gone round
sim_new({ "...~...", "...~...", "...:...", "...~..." }, 1, 1) ; SIM.river = true
SIM.units = { { mark = "a", name = "x", x = 14, y = 1 } } ; SIM.men["14,1"] = { { "A Western ashigaru of the X", 1 } }
sim_start() ; wf("walk") ; run(90)
check(SIM.x == 14 and SIM.y == 1, "over the river by its ford (" .. SIM.x .. "," .. SIM.y .. ")")
do local bumps = 0 for i, c in ipairs(SIM.log) do if D[c] then bumps = bumps + 1 end end check(bumps <= 24, "...without trying the water (" .. bumps .. " steps)") end
HOST_API = nil

do    -- water that can be waded is still gone round when a bridge is near
  sim_new({ "...~...", "...~...", "...|...", "...~..." }, 1, 1)
  SIM.units = { { mark = "a", name = "x", x = 14, y = 1 } } ; SIM.men["14,1"] = { { "A Western ashigaru of the X", 1 } }
  sim_start() ; wf("walk") ; run(90)
  check(SIM.x == 14 and not SIM.wet, "a bridge is taken before the water")
end
-- a way the map shows and the room has not; then one that is offered and refused
local function detour(shut, refuse)
  sim_new({ ".......", ".......", "......." }, 1, 1)
  SIM.shut, SIM.refuse = shut or {}, refuse
  SIM.units = { { mark = "a", name = "x", x = 13, y = 1 } }
  for x = 13, 14 do for y = 1, 2 do SIM.men[x .. "," .. y] = { { "A Western ashigaru of the X", 1 } } end end
  sim_start() ; wf("walk") ; run(90)
  return SIM.x >= 13 and SIM.y <= 2
end
local wall = {}
for y = 1, 5 do wall["6," .. y .. "e"] = true end
check(detour(wall), "a way the map shows but the room does not have is gone round")
check(detour(nil, { ["6,1e"] = true, ["6,2e"] = true }), "...and so is one that is there and refused")
do    -- a step of your own that led nowhere is not taken for the next one that did
  local function steps(bump)
    sim_new(CASTLE, 17, 9)
    SIM.units = { { mark = "a", name = "x", x = 13, y = 9 } } ; SIM.men["13,9"] = { { "A Western ashigaru of the X", 1 } }
    sim_start() ; sim_map() ; if bump then typed("n") end ; run(6) ; SIM.log = {} ; wf("walk") ; run(40)
    return table.concat(SIM.log, " ")
  end
  local a, b = steps(false), steps(true)
  check(a == b and a ~= "", "a step of your own that led nowhere is forgotten (" .. a .. " / " .. b .. ")")
end
sim_new(CASTLE, 17, 9) ; SIM.quiet = true ; SIM.units = { { mark = "a", name = "x", x = 13, y = 9 } }
sim_start() ; wf("walk") ; run(14)
run(26)
check(SIM.x <= 14 and not at(walk_text(), "could not"), "a room whose listing is not repeated still counts as reached (" .. SIM.x .. ")")
-- the way back is the way that was come, corner and all; and after a wimpy it starts with that
for _, wimpy in ipairs({ false, true }) do
  sim_new(CASTLE, 17, 9)
  SIM.men["16,9"] = { { "A Western ashigaru of the X", 1 } } ; SIM.men["16,8"] = { { "A Western ashigaru of the X", 1 } }
  sim_start(1000) ; typed("w") ; sim_answer("w")
  if wimpy then sim_answer("n") ; screen("Your legs run away with you north.") else typed("n") ; sim_answer("n") end
  vitals(400) ; wf("fight") ; run(20)
  check(SIM.x == 17 and SIM.y == 9, "falling back goes round the corner it came by" .. (wimpy and ", a wimpy's step included" or "") .. " (" .. SIM.x .. "," .. SIM.y .. ")")
end
do    -- a step of your own that led nowhere is no part of the way back
  sim_new(CASTLE, 17, 9) ; SIM.men["16,9"] = { { "A Western ashigaru of the X", 1 } }
  sim_start() ; typed("n") ; tick(10) ; typed("w") ; sim_answer("w") ; vitals(400) ; wf("fight") ; run(20)
  check(SIM.x == 17 and SIM.y == 9, "...nor of the way back (" .. SIM.x .. "," .. SIM.y .. ")")
end
-- one listed who is not there, told or not told
for _, mute in ipairs({ false, true }) do
  sim_new(CASTLE, 17, 9) ; SIM.mute = mute
  SIM.men["17,9"] = { { "A Western ashigaru of the X", 1, ghost = true } }
  sim_start() ; wf("fight") ; run(20)
  check(#SIM.kills == 1 and not at(walk_text(), "Not walking"), "a man who is not there is tried once, then looked for" .. (mute and ", with no answer at all" or ""))
end
-- a long fight is one attack
sim_new(CASTLE, 17, 9) ; SIM.endless = true ; SIM.men["17,9"] = { { "A Western ashigaru of the X", 1 } }
sim_start() ; wf("fight") ; run(60)
check(#SIM.kills == 1 and at(st("here"), "Western ashigaru") and at(walk_text(), "fighting"), "a long fight is one attack, and the man is still there")
-- a blow before the first warstatus makes no enemy of your camp
enlist() ; gmcp("Char.Combat", '{ "target": "you", "rounds": 1, "attacker": "An Oda-Tokugawa hatamoto of Lord\'s Bannermen", "attacker_hp": 90 }')
screen(status_of("Fushimi Castle", "The East", "The West")) ; entry(OWN_CAMP)
check(at(line_of(st("here"), "Lord's Bannermen"), "yours"), "a blow before the first warstatus makes no enemy of your camp")

-- 24b. Fort Wagner, from Goran's log of that morning
do
  store = {} ; fresh_client() ; dofile(PLUGIN) ; gmcp("Room.Info", MUSTER)
  screen("Your name goes into the ledger of the Union. You are sent to the camp.")
  info("", "In the Union camp")
  entry({ one("Colour sergeant Elisha Lyman of the 67th Ohio"), one("Brigadier General Truman Seymour, commander of the Union army"), one("An Union infantryman of the 67th Ohio", 8) })
  screen(framed("                             Your battle                              ", {
    "Fort Wagner (Skirmish, Light)", "You fight for the Union.", "", "Side                                Players  Sectors  Colours",
    "The Union                                 1        9        0", "The Confederacy                           0        9        0", "",
    "The Union: 2 regiments still in the field", "  The 48th New York                 Most of its mensteady", "  The 9th Maine                     Half its men   steady", "",
    "The Confederacy: 1 regiment still in the field", "  The 51st North Carolina           Most of its mensteady" }))
  check(at(line_of(st("battle"), "The Union  "), "#4BE4FF") and at(line_of(st("battle"), "The Confederacy  "), "#FF5A5A"), "'You fight for the Union' is The Union of the table")
  check(line_of(st("battle"), "The 48th New York"):find("Most of its men%s+@{info}steady") ~= nil and line_of(st("battle"), "The 9th Maine"):find("Half its men%s+@{info}steady") ~= nil, "'Most of its mensteady' is a strength and a morale")
  check(at(line_of(st("here"), "the 67th Ohio") .. line_of(st("here"), "67th Ohio"), "The Union - yours") and at(line_of(st("here"), "Colour sergeant"), "carries the colour"), "the camp is ours, the colour sergeant carries the colour")
  info("nse") ; entry({ one("A Confederate infantryman of the 51st North Carolina", 3) })
  check(at(line_of(st("here"), "51st North Carolina"), "The Confederacy - the enemy"), "'A Confederate infantryman' is The Confederacy's, before a blow is struck")
  -- 'look', verbatim, with everybody in it and a name broken over two lines
  screen("On the sea face of Battery Wagner (e,s,n)                        @-3      \n\nover them. The rampart of the fortress rises to the west.\n    There are three obvious exits: east, south, north\nA Confederate infantryman of the 51st North Carolina [scratched] {3}.\nBrigadier General George C. Strong of the 54th Massachusetts\n[scratched].\nAn Union infantryman of the 54th Massachusetts [scratched].\nAn Union infantryman of the 54th Massachusetts.\nCaptain Beverly Beasley of the 51st North Carolina.\nColonel Somebody George C.\nStrong of the 7th New Hampshire.\nCaptain Somebody Else of the 63rd Georgia\nheavy artillery.\nA full hird in service to Goran [Battle-hardened] [Grey-bearded] [9].\nStabby, the Entropy Herald {Offensive}.\n>")
  check(at(line_of(st("here"), "}51st North Carolina") .. line_of(st("here"), "the 51st North Carolina"), "the enemy, 4 here"), "'look' tells who is here now: three men and their captain")
  check(at(st("here"), "Brigadier General George C. Strong") and at(line_of(st("here"), "54th Massachusetts"), "yours, 3 here"), "...and a name broken over two lines, on our side")
  check(at(st("here"), "Colonel Somebody George C. Strong") and at(st("here"), "the 63rd Georgia heavy artillery"), "...wherever it is broken (these two are MADE UP)")
  check(not at(st("here"), "scratched") and not at(st("here"), "Stabby") and not at(st("here"), "hird"), "...without wounds, pets and followers")
  vitals(1000) ; sent = {} ; wf("fight") ; tick(2)
  check(sent[1] == "kill confederate", "'kill confederate' beside our own infantrymen, as Goran did it (" .. tostring(sent[1]) .. ")")
end
-- the others come while you stand there; nothing but the line says so
sim_new(CASTLE, 17, 9) ; sim_start() ; wf("fight") ; run(5) ; SIM.log = {}
SIM.men[SIM.x .. "," .. SIM.y] = { { "A Western ashigaru of the X", 1 } } ; screen("The Western spearmen arrives from the north.") ; run(20)
check(SIM.log[1] == "look" and #SIM.kills == 1, "a regiment that marches in is looked at, and met")
sim_new(CASTLE, 17, 9) ; SIM.blind = true ; sim_start() ; wf("walk") ; run(3) ; screen("The Western spearmen arrives from the north.") ; run(40)
check(at(walk_text(), "'look' does not say") and count(SIM.log, "look") == 4, "a look that is never answered stops it")
-- "The Confederate line bars the way north."
sim_new(CASTLE, 17, 9) ; SIM.units = { { mark = "a", name = "x", x = 13, y = 9 } } ; SIM.men["13,9"] = { { "A Western ashigaru of the X", 1 } }
sim_start() ; wf("walk") ; run(1.5) ; tick(1)
do
  local d = sent[#sent] ; sent = {}
  check(D[d] ~= nil, "(a step is under way: " .. tostring(d) .. ")")
  screen("The Western line bars the way " .. ({ n = "north", s = "south", e = "east", w = "west" })[d] .. ".") ; tick(1.5)
  check(sent[1] == "look", "a step their line bars is known at once, and the walker looks who it is (" .. tostring(sent[1]) .. ")")
end

-- 24c. the room you came in by: the one to leave from
local function moves() local n = 0 for _, c in ipairs(SIM.log) do if D[c] then n = n + 1 end end return n end
local function came_in(x, y, foe)
  sim_new(CASTLE, x, y)
  if foe then SIM.units = { { mark = "a", name = "x", x = foe[1], y = foe[2] } } ; SIM.men[foe[1] .. "," .. foe[2]] = { { "A Western ashigaru of the X", 1 } } end
  store = {} ; fresh_client() ; dofile(PLUGIN) ; gmcp("Room.Info", MUSTER)
  screen("Your name goes into the ledger of Tokugawa. You are sent to the camp.")
  info("") ; entry(OWN_CAMP) ; screen(FUSHIMI) ; vitals(1000) ; sent = {}
end
local function go(path) for d in path:gmatch("%a") do typed(d) ; sim_answer(d) end end
for _, start in ipairs({ { 17, 9 }, { 16, 9 }, { 17, 8 }, { 14, 7 } }) do
  came_in(start[1], start[2]) ; go("wwnwn") ; printed = {} ; wf("camp") ; run(40)
  check(SIM.x == start[1] and SIM.y == start[2] and said("you are back in the room you came in by") and said("'muster' leaves from here"),
        "'wf camp' walks back to the very room, with no map read before (" .. SIM.x .. "," .. SIM.y .. ")")
  check(count(SIM.log, "muster") == 0 and at(walk_text(), "Not walking"), "...and leaves the leaving to you")
end
came_in(17, 9, { 3, 4 }) ; wf("fight") ; run(60) ; vitals(100) ; wf("camp") ; run(60)
check(SIM.x == 17 and SIM.y == 9, "from a fight across the field too, whatever your HP (" .. SIM.x .. "," .. SIM.y .. ")")
came_in(17, 9, { 13, 9 }) ; wf("walk") ; run(20) ; local here_x = SIM.x ; wf("camp") ; run(30)
check(here_x == 13 and SIM.x == 17 and #SIM.kills == 0, "an enemy in the room does not hold it")
wf("walk") ; run(20) ; check(SIM.x == 13, "...and 'wf walk' after it goes out again")
-- carried off: before a map, by the wimpy line; after one, by the map
came_in(17, 9) ; go("ww") ; sim_answer("n") ; screen("Your legs run away with you north.") ; go("w") ; wf("camp") ; run(40)
check(SIM.x == 17 and SIM.y == 9, "a wimpy's step is counted")
came_in(17, 9) ; go("ww") ; sim_answer("n") ; printed = {} ; wf("camp") ; run(10)
check(said("I did not see you enlist") and count(SIM.log, "warmap") == 0, "carried off with no word of where to, before any map: it says it does not know")
came_in(17, 9) ; go("ww") ; sim_map() ; go("nw") ; sim_map() ; SIM.x, SIM.y = 9, 5 ; sim_room() ; wf("camp") ; run(60)
check(math.ceil(SIM.x / 2) == 9 and math.ceil(SIM.y / 2) == 5, "...and after a map it is a place on it")
-- it outlives the connection; not another enlisting, nor another battle's map
came_in(17, 9) ; go("wwwnnww") ; sim_map() ; go("w") ; sim_map() ; go("w") ; sim_map()
do
  local keep = SIM ; fresh_client() ; dofile(PLUGIN) ; SIM.last = "" ; sim_room() ; screen(FUSHIMI) ; sent = {} ; wf("camp") ; run(60)
  check(SIM.x == 17 and SIM.y == 9, "after a restart it is still known (" .. SIM.x .. "," .. SIM.y .. ")")
  fresh_client() ; dofile(PLUGIN) ; SIM.last = "" ; sim_room() ; screen(a_map({ ".....X.", "......." }, {}, "Nagashino"))
  sent = {} ; printed = {} ; wf("camp") ; for _ = 1, 4 do tick(1) ; if table.remove(sent, 1) == "warmap" then screen(a_map({ ".....X.", "......." }, {}, "Nagashino")) end end
  check(said("not known for this battle") and at(walk_text(), "Not walking"), "...but not on another battle's field")
end
screen("Your name goes into the ledger of Tokugawa. You are sent to the camp.") ; info("") ; entry(OWN_CAMP)
check(store.home == "", "enlisting again forgets the last one")
HOST_API = "1.28"
came_in(17, 9) ; go("wwww") ; sim_map()
do
  local g = {} for l in st("r.grid"):gmatch("[^\n]+") do g[#g + 1] = l end
  local want = nil for y, l in ipairs(g) do local x = l:find("@", 1, true) if x then want = x .. "," .. y end end
  check(want == "9,5", "the square you came in by is marked on the map (" .. tostring(want) .. ")")
  sim_new(CASTLE, 17, 9)
end
came_in(17, 9) ; sim_map() ; check(not at(st("r.grid"), "@") and at(st("r.grid"), "X"), "...but not over your own mark")
HOST_API = nil
came_in(17, 9) ; go("w") ; button("Map", "To camp").action() ; run(20) ; check(SIM.x == 17, "the To camp button")
gmcp("Room.Info", HALL) ; printed = {} ; wf("camp") ; check(said("not on a battle's field"), "off the field there is nowhere to go")

-- 24d. a finished room: the map is read again before anything else, for the others have moved
for _, mode in ipairs({ "walk", "fight" }) do
  came_in(17, 9, { 15, 9 })
  SIM.units[2] = { mark = "b", name = "Ladder parties", x = 9, y = 3 }
  wf(mode)
  for _ = 1, 40 do if SIM.x ~= 15 then run(0.5) end end
  if mode == "walk" then run(10) ; SIM.men["15,9"][1][2] = 0 ; SIM.units[1].gone = true
  else for _ = 1, 60 do if not SIM.units[1].gone then run(0.5) end end end
  SIM.units[2].x, SIM.units[2].y = 17, 5 ; SIM.men["17,5"] = { { "A Western ashigaru of the Y", 1 } }       -- they have come nearer
  SIM.log = {} ; run(14)
  local first for _, c in ipairs(SIM.log) do if c ~= "look" then first = first or c end end
  check(first == "warmap", mode .. ": the room finished, the map is read before a step (" .. table.concat(SIM.log, " ") .. ")")
  run(10) ; check(mode == "fight" and SIM.units[2].gone or (SIM.x == 17 and SIM.y == 5 and moves() <= 8), mode .. ": ...so it goes to where they are now")
end
came_in(17, 9) ; SIM.units = { { mark = "a", name = "x", x = 13, y = 9 } } ; wf("walk")
for _ = 1, 40 do if SIM.x ~= 14 then run(0.5) end end
SIM.log = {} ; SIM.units[1].x, SIM.units[1].y = 17, 5 ; SIM.men["17,5"] = { { "A Western ashigaru of the Y", 1 } } ; run(30)
check((SIM.log[1] == "warmap" or SIM.log[2] == "warmap") and SIM.x == 17 and SIM.y == 5, "their square in sight and nobody there: the map again, not the rest of the square (" .. table.concat(SIM.log, " ") .. ")")
came_in(17, 9, { 15, 9 }) ; SIM.endless, SIM.hurt = true, 200 ; wf("fight")
for _ = 1, 60 do if SIM.hp >= 500 then run(0.5) end end
SIM.fight = nil ; gmcp("Char.Combat", '{ "target": "", "rounds": 0, "attacker": "", "attacker_hp": 0 }') ; SIM.log = {} ; run(12)
check(count(SIM.log, "warmap") == 1 and at(walk_text(), "resting"), "fallen back, it reads the map once and rests")

-- 24e. a battle seen through (Goran's logs of 25 Dec): scattered men, the search, the colour, the end
-- wrapped news is one piece
came_in(17, 9)
screen("[Warfields]: Your scouts report 2 Confederate regiments still in the\nfield. The nearest is the Charleston Battalion, about 9 rooms to the\neast.\nA shutter bangs in the wind.")
check(at(st("log"), "still in the field. The nearest is the Charleston Battalion, about 9 rooms to the east.") and not at(st("log"), "shutter"), "news broken over three lines is one piece, and stops at its full stop")
screen("[Warfields]: Brigadier General William B.\nTaliaferro has fallen.\n[Warfields]: The 32nd Georgia has\n>\nscattered") ; tick(3)
check(at(st("log"), "William B. Taliaferro has fallen.") and at(st("log"), "The 32nd Georgia has@") == nil and at(st("log"), "The 32nd Georgia has") and not at(st("log"), "scattered"), "...not at an initial's, and at the prompt it is over")
-- six men of no regiment, listed as the capture has them; no mark on the map
came_in(17, 9) ; info("nesw") ; entry({ one("A Western ashigaru", 6) })
check(at(line_of(st("here"), "Men of no regiment"), "The West - the enemy, 6 here"), "scattered men are soldiers, and whose they are is known: " .. line_of(st("here"), "Men of no regiment"))
came_in(17, 9) ; SIM.men["5,11"] = { { "A Western ashigaru", 3 } } ; wf("fight") ; run(600)
check(count(SIM.kills, "western") == 3 and SIM.men["5,11"][1][2] == 0, "with nothing marked it searches the field, and finds and fights them (" .. #SIM.kills .. " attacks)")
check(not at(walk_text(), "Not walking"), "...and goes on looking (" .. walk_text() .. ")")
came_in(17, 9) ; SIM.men["5,11"] = { { "A Western ashigaru", 1 } } ; wf("walk") ; run(600)
check(SIM.x == 5 and SIM.y == 11 and #SIM.kills == 0, "so does the walk that leaves the fight to you")
-- straight to somebody in sight whom no mark explains
came_in(17, 9) ; SIM.men["17,10"] = { { "A Western ashigaru", 1 } } ; sim_sight() ; wf("walk") ; run(12)
check(SIM.x == 17 and SIM.y == 10 and moves() == 1, "somebody in sight is gone to at once (" .. moves() .. " steps)")
-- the scouts
local function by_scouts(tell_it)
  came_in(17, 9) ; SIM.dark = true ; SIM.men["17,3"] = { { "A Western ashigaru", 1 } }
  sim_map() ; wf("walk") ; run(4) ; SIM.log = {} ; local sx, sy = SIM.x, SIM.y
  if tell_it then screen("[Warfields]: Your scouts have found the last Western regiment: Somebody's\ncompany, about 6 rooms to the north.") end
  for i = 1, 900 do run(1) ; if SIM.x == 17 and SIM.y == 3 then return moves() end end
  return 999
end
do local a, b = by_scouts(true), by_scouts(false) ; check(a < 40 and a < b, "the scouts' word is followed (" .. a .. " steps, " .. b .. " without it)") end
-- a unit whose letter one of your own covers
came_in(17, 9) ; SIM.units = { { mark = "a", name = "The Charleston Battalion", x = 9, y = 3 }, { mark = "B", name = "The 6th Connecticut", x = 9, y = 4 } }
SIM.men["9,3"] = { { "A Western ashigaru of the X", 1 } } ; SIM.men["9,4"] = { { "An Oda-Tokugawa ashigaru of the Y", 5 } }
sim_map() ; wf("walk") ; run(40)
check(SIM.x == 9 and SIM.y == 3, "a unit standing under one of yours on the map is looked for there (" .. SIM.x .. "," .. SIM.y .. ")")
-- an officer alone answers to his army's word when his name fails
came_in(17, 9) ; SIM.dud = { tom = true } ; SIM.army = { ["Drummer Hiram Tom of the Ukita Retainers"] = "western" }
SIM.men["17,9"] = { { "A Western ashigaru of the Ukita Retainers", 1 }, { "Drummer Hiram Tom of the Ukita Retainers", 1 } } ; sim_room() ; wf("fight") ; run(60)
check(SIM.men["17,9"][2][2] == 0, "a drummer his name does not reach is attacked by his army's word (" .. table.concat(SIM.kills, " ") .. ")")
-- the colour
local TAKEN = "You take up the fallen colour of the 31st North Carolina! Carry it to\nyour own camp, about 12 rooms to the south, and 'plant colour' there:\nyour army will take heart."
came_in(17, 9, { 13, 9 }) ; wf("fight") ; run(9) ; screen(TAKEN) ; run(60)
check(SIM.planted == "17,9" and count(SIM.log, "plant colour") == 1, "a taken colour is carried to the room you came in by and planted, once (" .. tostring(SIM.planted) .. ")")
check(not at(walk_text(), "Not walking") and said("carrying the colour of the 31st North Carolina"), "...and the fight goes on")
local HOLDING = FUSHIMI:gsub("| The scale: evenly poised.%s+|", "%0\n| You carry the taken confederate colour of the 31st north carolina.   |\n| Plant it in your camp, about 16 rooms to the south-west.             |")
came_in(17, 9, { 13, 9 }) ; SIM.status, SIM.slow = HOLDING, 99 ; wf("fight") ; run(9) ; screen(TAKEN) ; run(90)
check(count(SIM.log, "plant colour") == 3 and said("the colour was not planted") and not at(walk_text(), "Not walking"), "one that does not take is tried three times, said, and left")
check(at(line_of(st("battle"), "You carry the colour"), "31st north carolina") and at(st("battle"), "16 rooms to the south-west"), "the Battle tab shows the colour you carry and how far your camp is")
came_in(17, 9, { 13, 9 }) ; wf("walk") ; screen(TAKEN) ; run(30)
check(SIM.planted == nil and SIM.x == 13 and said("'wf camp' walks to where it is planted"), "walk only: it reminds you, and leaves the colour to you")
came_in(17, 9, { 13, 9 }) ; wf("colours off") ; wf("fight") ; screen(TAKEN) ; run(60)
check(SIM.planted == nil and store.plant == "off", "'wf colours off': nor does the fight")
came_in(17, 9) ; screen(TAKEN) ; screen("You take up the fallen colour of Taliaferro's staff! Carry it to your\nown camp, about 15 rooms to the south, and 'plant colour' there: your\narmy will take heart.\nThe taken Confederate colour of Taliaferro's staff shudders and trembles\nin the presence of another of its kind and explodes!")
printed = {} ; wf("camp") ; run(5) ; check(said("plants the colour of the 31st North Carolina here"), "a second colour is lost beside the first, and the first is still the one you carry")
came_in(17, 9, { 13, 9 }) ; wf("fight") ; for _ = 1, 60 do if not SIM.units[1].gone then run(0.5) end end
SIM.men["15,9"] = { { "A Western ashigaru of the Y", 1 } } ; SIM.men["15,10"] = { { "A Western ashigaru of the Y", 1 } } ; SIM.men["15,8"] = { { "A Western ashigaru of the Y", 1 } } ; SIM.men["15,7"] = { { "A Western ashigaru of the Y", 1 } }
SIM.kills = {} ; screen(TAKEN) ; for _ = 1, 160 do if not SIM.planted then run(0.5) end end
check(SIM.planted == "17,9" and #SIM.kills == 0, "on the way home with it nobody is attacked (" .. #SIM.kills .. ")")
run(120) ; check(#SIM.kills >= 1, "...and once it is planted the fight goes on")
-- the room it was taken in is finished first
came_in(17, 9, { 13, 9 }) ; SIM.men["13,9"][1][2] = 3 ; SIM.men["15,9"] = { { "A Western ashigaru of the Y", 1 } } ; SIM.men["16,9"] = { { "A Western ashigaru of the Y", 1 } }
SIM.men["15,9"][1][2], SIM.men["16,9"][1][2] = 0, 0 ; go("wwww") ; SIM.men["15,9"][1][2], SIM.men["16,9"][1][2] = 1, 1 ; wf("fight") ; for _ = 1, 60 do if #SIM.kills == 0 then run(0.5) end end
screen(TAKEN) ; for _ = 1, 200 do if not SIM.planted then run(0.5) end end
check(SIM.planted == "17,9" and SIM.men["13,9"][1][2] == 0 and #SIM.kills == 3, "the room it was taken in is cleared first, and nobody else is attacked (" .. #SIM.kills .. " attacks)")
check(said("the colour of the 31st North Carolina is planted"), "...and the planting is said")
-- it takes at the second try
came_in(17, 9, { 13, 9 }) ; SIM.status, SIM.slow = HOLDING, 1 ; wf("fight") ; run(9) ; screen(TAKEN) ; run(60)
check(SIM.planted == "17,9" and count(SIM.log, "plant colour") == 2 and not said("the colour was not planted"), "a planting that does not take at once is tried again")
-- one left to you does not end the carrying of the next
came_in(17, 9, { 13, 9 }) ; SIM.status, SIM.slow = HOLDING, 3 ; wf("fight") ; run(9) ; screen(TAKEN) ; run(60)
SIM.status = nil ; screen("You take up the fallen colour of the 32nd Georgia! Carry it to your\nown camp, about 5 rooms to the south, and 'plant colour' there: your\narmy will take heart.") ; run(90)
check(said("the colour was not planted") and SIM.planted == "17,9" and said("carrying the colour of the 32nd Georgia"), "a colour that would not be planted does not stop the next one from being carried")
-- no way past them: then they are fought
came_in(17, 9) ; go("wwww") ; wf("fight") ; screen(TAKEN)
SIM.men["14,9"] = { { "A Western ashigaru of the Y", 2 } } ; SIM.held = "14,9" ; for _ = 1, 400 do if not SIM.planted then run(0.5) end end
check(SIM.planted == "17,9" and #SIM.kills >= 2 and said("cannot get past them"), "held up on the way it fights them, and then goes on home (" .. #SIM.kills .. " attacks, " .. tostring(SIM.planted) .. ")")
-- low HP on the way: home is the way out
came_in(17, 9) ; go("wwww") ; SIM.men["15,9"] = { { "A Western ashigaru of the Y", 9 } } ; wf("fight") ; screen(TAKEN) ; run(3) ; vitals(200) ; run(40)
check(SIM.planted == "17,9" and #SIM.kills == 0, "low HP on the way does not turn it back (" .. tostring(SIM.planted) .. ")")
-- the room you came in by not known
sim_new(CASTLE, 13, 9) ; store = {} ; fresh_client() ; dofile(PLUGIN) ; sim_start() ; wf("fight") ; screen(TAKEN) ; run(20)
check(said("I did not see which room you came in by") and not said("carrying the colour"), "without a known camp it says why it does not carry the colour")
-- a long name runs on in warstatus
came_in(17, 9) ; screen((FUSHIMI:gsub("| The scale: evenly poised.%s+|", "%0\n| You carry the taken confederate colour of wingate's company of the    |\n| 51st north carolina.                                                 |\n| Plant it in your camp, about 16 rooms to the south-west.             |")))
check(at(line_of(st("battle"), "You carry the colour"), "wingate's company of the 51st north carolina") and at(st("battle"), "16 rooms to the south-west"), "a carried colour whose name runs over two lines is read whole")
came_in(17, 9) ; screen(TAKEN) ; screen("Your name goes into the ledger of Tokugawa. You are sent to the camp.") ; info("") ; entry(OWN_CAMP) ; screen(FUSHIMI) ; printed = {} ; wf("camp") ; run(5)
check(not said("plants the colour of"), "a colour crumbles with its battle: the next one starts without")
-- 24f. Goran's battle of Fredericksburg (log of 25 Dec, 10:38): one square of this map is one room
local FRED = { '^^...""....~^^..', '^^#.."""...|^^*.', '^^#.."""...~^^w.', '^^#..."....|^^..', '^^.........~^^..', '%%.........~....', '%%....+....~....',
 '%^%...+....|....', '^^^...+....~..w.', '^^%...+....~....', 'w*....+....~....', '%%....+....~....' }
local MEN, FOE_MAN = "An Oda-Tokugawa ashigaru of the Y", "A Western ashigaru of the X"
local function fred(x, y, field)
  sim_new(field or FRED, x, y) ; SIM.k, SIM.river, SIM.field = 1, true, field and "Somewhere" or "Fredericksburg"
  SIM.names = { [x .. "," .. y] = "In the Union camp at Falmouth" }
  if not field then
    for _, u in ipairs({ { "C", 13, 1 }, { "B", 15, 1 }, { "A", 15, 2 }, { "D", 13, 6 }, { "E", 11, 8 }, { "b", 9, 8 }, { "a", 10, 8 }, { "c", 6, 8 }, { "e", 5, 8 }, { "d", 4, 6 } }) do
      SIM.units[#SIM.units + 1] = { mark = u[1], name = "unit " .. u[1], x = u[2], y = u[3] }
      SIM.men[u[2] .. "," .. u[3]] = { { u[1]:find("%u") and MEN or FOE_MAN, 3 } }
    end
  end
  store = {} ; fresh_client() ; dofile(PLUGIN) ; gmcp("Room.Info", MUSTER)
  screen("Your name goes into the ledger of Tokugawa. You are sent to the camp.")
  info("", "In the Union camp at Falmouth") ; entry(OWN_CAMP) ; screen(FUSHIMI) ; vitals(1000) ; sent = {} ; printed = {}
end
local function until_(what, sec) for _ = 1, sec * 2 do if what() then return true end run(0.5) end return what() end
fred(15, 2) ; wf("fight") ; until_(function() return #SIM.kills > 0 end, 120)
check(#SIM.kills > 0 and moves() <= 18, "Fredericksburg: straight to the enemy, over the bridge (" .. moves() .. " steps; 13 is the shortest)")
-- home from the far side with a colour: the enemy round about, a run into the wall by hand, and the very room
fred(15, 2) ; go("ssssss") ; go("www") ; for _ = 1, 3 do typed("e") end ; screen("You cannot go east.\n>") ; screen("You cannot go east.\n>") ; screen("You cannot go east.\n>")
sim_map() ; SIM.men["13,8"], SIM.men["14,5"] = { { FOE_MAN, 2 } }, { { FOE_MAN, 2 } } ; wf("fight") ; screen(TAKEN) ; until_(function() return SIM.planted end, 60)
check(SIM.planted == "15,2" and #SIM.kills == 0 and not SIM.wrong, "the colour goes home to the camp itself and to no other room (" .. tostring(SIM.planted) .. ", " .. #SIM.kills .. " attacks)")
check(said("the colour of the 31st North Carolina is planted"), "...and what the game answers is understood")
until_(function() return #SIM.kills > 0 end, 90) ; check(#SIM.kills > 0, "...and the fight goes on")
-- the camp one room off from where it was thought to be
fred(15, 2) ; go("s") ; SIM.names = { ["14,2"] = "In the Union camp at Falmouth" } ; wf("fight") ; screen(TAKEN) ; until_(function() return SIM.planted end, 90)
check(SIM.planted == "14,2", "the camp is not where it was thought: looked for by its name, round about (" .. tostring(SIM.planted) .. ")")
fred(15, 2) ; go("s") ; SIM.names = { ["1,1"] = "In the Union camp at Falmouth" } ; wf("fight") ; screen(TAKEN) ; run(240)
check(not SIM.planted and said("the colour was not planted") and #SIM.kills > 0, "nowhere near: it gives up, says so, and fights on")
-- no word about the planting: 'warstatus' settles it
fred(15, 2) ; go("ss") ; SIM.wordless = true ; wf("fight") ; screen(TAKEN) ; until_(function() return SIM.planted end, 60) ; run(8)
check(said("the colour of the 31st North Carolina is planted") and count(SIM.log, "plant colour") == 1, "with no answer 'warstatus' tells whether it is planted")
-- planted by hand; and by somebody else
fred(15, 2) ; screen(TAKEN) ; typed("plant colour") ; sim_answer("plant colour") ; SIM.log = {} ; printed = {} ; wf("fight") ; run(20)
check(count(SIM.log, "plant colour") == 0 and not said("carrying the colour"), "a colour you planted yourself is not carried again")
fred(15, 2) ; go("ss") ; screen(TAKEN) ; screen("Biffen plants the taken colour of McLaws' division before the camp, and\nthe army roars!") ; wf("fight") ; until_(function() return SIM.planted end, 60)
check(SIM.planted == "15,2", "somebody else's planting is not yours")
-- the planted colour is no soldier
fred(15, 2) ; SIM.men["15,2"] = { { "The taken colour of McLaws' division, planted before the camp", 1 }, { MEN, 3 } } ; sim_look()
check(not at(st("here"), "McLaws"), "the colour planted in your camp is not one of the enemy's men")
-- a colour nobody told of: 'warstatus' is asked when an ensign fell here, before it walks on
local HOLDS = FUSHIMI:gsub("| The scale: evenly poised.%s+|", "%0\n| You carry the taken confederate colour of mclaws' division. Plant it |\n| in your camp, about 17 rooms to the east.                            |")
fred(15, 2) ; screen(HOLDS)
check(at(line_of(st("battle"), "You carry the colour"), "mclaws' division") and not at(st("battle"), "division. Plant") and at(st("battle"), "17 rooms to the east"), "'Plant it' on the name's own line is not part of the name: " .. line_of(st("battle"), "You carry the colour"))
fred(15, 2) ; go("sss") ; wf("fight") ; SIM.status = HOLDS ; screen("The colour of Cobb's Georgia brigade goes down with its ensign!") ; until_(function() return SIM.planted end, 60)
check(SIM.planted == "15,2", "a colour that came into your hands unnoticed is found out and taken home")
-- the scale is a guess, and the steps put it right
local SMALL = { "..........", "..........", "..........", "..........", "..........", "..........", ".........." }
fred(2, 2, SMALL) ; sim_map() ; go("eeee") ; sim_map() ; go("sss") ; sim_map() ; go("ee") ; sim_map() ; wf("camp") ; run(40)
check(store["scale.Somewhere"] == "1" and SIM.x == 2 and SIM.y == 2, "a small field drawn room by room is found out from the steps (" .. tostring(store["scale.Somewhere"]) .. "; " .. SIM.x .. "," .. SIM.y .. ")")
local WIDE = {} for i = 1, 8 do WIDE[i] = ("."):rep(16) end
fred(5, 5, WIDE) ; SIM.k = 2 ; sim_map() ; go("eeeeee") ; sim_map() ; go("ssss") ; sim_map() ; go("eeee") ; sim_map() ; wf("camp") ; run(60)
check(store["scale.Somewhere"] == "2" and SIM.x == 5 and SIM.y == 5, "...and a wide one drawn at half size (" .. tostring(store["scale.Somewhere"]) .. "; " .. SIM.x .. "," .. SIM.y .. ")")
fred(5, 5, WIDE) ; sim_map() ; go("ee") ; sim_map() ; go("ee") ; typed("e") ; sim_map() ; sim_answer("e") ; go("e") ; typed("e") ; sim_map() ; sim_answer("e")
check(store["scale.Somewhere"] == nil, "a map that comes a step late changes nothing")
-- your own men in sight are not run to; empty rooms in sight need no visit
came_in(17, 9, { 13, 9 }) ; SIM.units[2] = { mark = "B", name = "The 6th Connecticut", x = 17, y = 7 } ; SIM.men["17,7"] = { { "An Oda-Tokugawa ashigaru of the Y", 5 } } ; sim_sight() ; wf("walk") ; run(15)
check(SIM.x == 13 and SIM.log[2] == "w", "your own men in sight are left alone (" .. table.concat(SIM.log, " ") .. ")")
local function search(dark)
  local sum = 0
  for _, at_room in ipairs({ { 5, 11 }, { 2, 3 }, { 10, 6 }, { 17, 3 }, { 4, 5 } }) do
    came_in(17, 9) ; SIM.dark = dark ; SIM.men[at_room[1] .. "," .. at_room[2]] = { { "A Western ashigaru", 1 } } ; wf("walk")
    for _ = 1, 900 do if SIM.x == at_room[1] and SIM.y == at_room[2] then break end run(1) end
    sum = sum + moves()
  end
  return sum
end
do local a, b = search(false), search(true) ; check(a < b, "rooms in sight need no visit (" .. a .. " steps, " .. b .. " in the dark)") end
-- strengths that fill their column
screen(framed("                             Your battle                              ", { "Fort Wagner (Skirmish, Light)", "You fight for the Union.", "", "The Confederacy: 2 regiments still in the field",
  "  Taliaferro's staff                A handful of mensteady", "  The Charleston Battalion          A handful of menwavering" }))
check(line_of(st("battle"), "Taliaferro's staff"):find("A handful of men%s+@{info}steady") ~= nil and at(line_of(st("battle"), "Charleston"), "@{warning}wavering"), "'A handful of menwavering' is a strength and a morale")
-- the end
local WON = "The battle is won: the Union holds the field! Stay and clear it of the\nlast of the enemy, or 'muster' from anywhere on the field to go back to\nthe muster ground."
came_in(17, 9, { 13, 9 }) ; wf("fight") ; run(9) ; screen(WON) ; run(40)
check(at(walk_text(), "the battle is decided") and SIM.men["13,9"][1][2] == 0, "a won battle: the fight in the room is finished, and the walk is over")
check(#notified == 1 and at(notified[1], "The battle is won: the Union holds the field"), "...and you are told")
printed = {} ; wf("camp") ; run(30) ; check(said("costs nothing"), "leaving costs nothing then")

-- 24f. the start of a battle: no enemy in sight. Across the front, not round your own camp
do
  local FIELD = { ".........*", "..........", "..%%......", "..........", "......,...", "..........", "..........", "*........." }
  local function start_far(rows, foe)
    sim_new(rows, 1, 16) ; SIM.eyes = 8
    SIM.units = { { mark = "a", name = "The Western spearmen", x = foe[1], y = foe[2] } }
    SIM.men[foe[1] .. "," .. foe[2]] = { { "A Western ashigaru of the X", 1 } }
    store = {} ; fresh_client() ; dofile(PLUGIN) ; gmcp("Room.Info", MUSTER)
    screen("Your name goes into the ledger of Tokugawa. You are sent to the camp.")
    info("") ; entry(OWN_CAMP) ; screen(FUSHIMI) ; vitals(1000) ; sent = {} ; wf("walk")
    run(10) ; local words = walk_text()
    for _ = 1, 400 do if SIM.x == foe[1] and SIM.y == foe[2] then break end run(1) end
    return moves(), words
  end
  local n, words = start_far(FIELD, { 14, 7 })
  check(at(words, "making for their camp"), "nobody in sight: it makes for the enemy's camp, and says so (" .. words .. ")")
  check(SIM.x == 14 and SIM.y == 7 and n <= 34, "...and meets them on the way (" .. n .. " steps; 22 is the shortest)")
  n = start_far({ "..........", "..........", "..........", "..........", "..........", ".........*", "..........", "*........." }, { 19, 12 })
  check(SIM.x == 19 and SIM.y == 12 and n <= 30, "their camp, not merely the farthest corner (" .. n .. " steps; 22 is the shortest)")
  local bare = {} for i, r in ipairs(FIELD) do bare[i] = r:gsub("%*", ".") end
  n = start_far(bare, { 17, 4 })
  check(SIM.x == 17 and SIM.y == 4 and n <= 44, "a field that marks no camp: to its far side (" .. n .. " steps; 28 is the shortest)")
  local shut = { "........=*", "........==", "..........", "..........", "..........", "..........", "..........", "*........." }
  n = start_far(shut, { 3, 5 })
  check(SIM.x == 3 and SIM.y == 5, "no way to their camp: it looks elsewhere (" .. n .. " steps)")
end

-- 24g. a marked unit nobody can get to does not stop the search for the others
came_in(17, 9) ; SIM.rows = { "...=======", "..==\"\"\"\"\"=", "..==\"\"\"\"\"=", "...=\"\"\"\"\"=", "...=\"\"\"\"\"=", "...=======" }
SIM.units = { { mark = "a", name = "The Western spearmen", x = 3, y = 4 } } ; SIM.men["9,3"] = { { "A Western ashigaru", 1 } } ; wf("walk") ; run(150)
check(SIM.x == 9 and SIM.y == 3, "a unit behind a wall is left, and the rest are looked for (" .. SIM.x .. "," .. SIM.y .. ", " .. walk_text() .. ")")
check(count(SIM.log, "warmap") <= moves(), "...without a map for every step (" .. count(SIM.log, "warmap") .. " maps, " .. moves() .. " steps)")

-- 24h. what wins it: the briefings, verbatim from Goran's and Eldran's logs
local WAGNER_BRIEF = [[
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
|                               Briefing                               |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
| Fort Wagner, 18 July 1863 (Skirmish, Light)                          |
|                                                                      |
| In the summer of 1863 the Union set out to take Charleston, where    |
| the war had begun. The way in lay past Battery Wagner, a great fort  |
| of sand and palmetto logs across the narrow neck of Morris Island.   |
| On 18 July the siege guns and the ironclads shelled it all day,      |
| while the garrison sheltered in its bombproof. At dusk the 54th      |
| Massachusetts, one of the first regiments of Black soldiers raised   |
| in the North, asked for the honour of leading the assault, and       |
| Colonel Robert Gould Shaw led them up the beach. In history they     |
| reached the parapet, Shaw fell on it, and the assault was thrown     |
| back with terrible loss; but the courage of the 54th convinced the   |
| North that Black soldiers would fight, and two hundred thousand more |
| enlisted. Here the sea face is broken and the men are on the wall,   |
| and the end is yours.                                                |
|                                                                      |
| The Union, under Brigadier General Truman Seymour.                   |
| You storm Battery Wagner with the Union. Carry the broken sea face,  |
| fight through the fort and take the bombproof.                       |
| Hard: a narrow beach under the guns, but the wall is broken.         |
|                                                                      |
| The Confederacy, under Brigadier General William B. Taliaferro.      |
| You hold Battery Wagner for the Confederacy. Throw the assault back  |
| from the sea face, hold the bombproof, and keep the way to           |
| Charleston shut.                                                     |
| Hard: few men and a broken wall, but sand walls and guns.            |
|                                                                      |
| The fighting here is light.                                          |
|                                                                      |
| Side                                      Players                    |
| The Union                                       0                    |
| The Confederacy                                 0                    |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
| enter <number> to go to its muster ground                            |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
>]]
local FUSHIMI_BRIEF = [[
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
|                               Briefing                               |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
| Fushimi Castle, Summer 1600 (Skirmish, Fierce)                       |
|                                                                      |
| In the summer of 1600, as Japan divided between Tokugawa Ieyasu and  |
| the lords who rose against him under Ishida Mitsunari, Ieyasu        |
| marched east and left his old friend Torii Mototada to hold Fushimi  |
| Castle, south of Kyoto, with about two thousand men. Both knew what  |
| it meant. Forty thousand men of the Western Army surrounded the      |
| castle. For ten days it held; then traitors set a tower on fire from |
| inside, and the besiegers broke in. In history Torii and his men     |
| fought to the last, and their stand delayed the Western Army for the |
| battle at Sekigahara. Here the tower is burning and the breach is    |
| open, and the end is yours.                                          |
|                                                                      |
| The West, under Lord Ukita Hideie.                                   |
| You storm Fushimi with the Western Army. Carry the breach, fight     |
| through the courtyards and take the honmaru.                         |
| Moderate: the breach is open and you have the numbers.               |
|                                                                      |
| Tokugawa, under Torii Mototada.                                      |
| You hold Fushimi with Torii Mototada. Throw the Western Army back    |
| from the breach, hold the towers and the honmaru, and buy Lord       |
| Ieyasu time.                                                         |
| Very hard: a few against a great army.                               |
|                                                                      |
| The fighting here is fierce.                                         |
|                                                                      |
| Side                                      Players                    |
| The West                                        0                    |
| Tokugawa                                        0                    |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
| enter <number> to go to its muster ground                            |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+]]
local BOARD = [[
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
|                         Battles being fought                         |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
|  #   Battle                 Size         Year    Danger    Players   |
|  1.  Fushimi Castle         Skirmish     1600    Fierce     0 : 0    |
|  2.  Nagashino              Engagement   1575    Bloody     0 : 0    |
|  3.  Sekigahara             Great battle 1600    Bloody     0 : 0    |
|  4.  Fort Wagner            Skirmish     1863    Light      0 : 0    |
|  5.  Fredericksburg         Engagement   1862    Light      0 : 0    |
|  6.  Gettysburg             Great battle 1863    Hard       0 : 0    |
|  7.  Jaffa                  Skirmish     1192    Bloody     0 : 0    |
|  8.  The Storm of Jerusalem Engagement   1099    Bloody     0 : 0    |
|  9.  Hattin                 Great battle 1187    Deadly     0 : 0    |
| 10.  Mons                   Skirmish     1914    Murderous  0 : 0    |
| 11.  Belleau Wood           Engagement   1918    Murderous  0 : 0    |
| 12.  The Somme              Great battle 1916    Murderous  0 : 0    |
| 13.  Lesnaya                Skirmish     1708    Deadly     0 : 0    |
| 14.  Holowczyn              Engagement   1708    Deadly     0 : 0    |
| 15.  Poltava                Great battle 1709    Murderous  0 : 0    |
| 16.  La Haye Sainte         Skirmish     1815    Murderous  0 : 0    |
| 17.  Hougoumont             Engagement   1815    Murderous  0 : 0    |
| 18.  Waterloo               Great battle 1815    Murderous  0 : 0    |
| 19.  Masada                 Skirmish     AD 73   Fierce     0 : 0    |
| 20.  Watling Street         Engagement   AD 60   Bloody     0 : 0    |
| 21.  Cannae                 Great battle 216 BC  Bloody     0 : 0    |
| 22.  Loudoun Hill           Skirmish     1307    Hard       0 : 0    |
| 23.  Stirling Bridge        Engagement   1297    Hard       0 : 0    |
| 24.  Falkirk                Great battle 1298    Fierce     0 : 0    |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
| enter <number> to go to its muster ground                            |
| battles <number or name> for its history and briefing                |
| help warfields for how the battles are fought                        |
+=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-+
>]]
do
  local function plain() return (st("battle"):gsub("@{[^}]*}", "")) end
  local UNION = framed("                             Your battle                              ", { "Fort Wagner (Skirmish, Light)", "You fight for the Union.", "", "Side                                Players  Sectors  Colours",
    "The Union                                 1        9        0", "The Confederacy                           0        9        0", "" })
  store = {} ; fresh_client() ; dofile(PLUGIN) ; onto_the_field() ; screen(UNION)
  check(at(plain(), "Any battle: Tip the scale all the way, or leave the enemy no unit") and at(plain(), "Not read yet: press Objectives"), "without a briefing: the rule for every battle, and how to get this one's")
  button("Battle", "Objectives").action()
  check(sent[1] == "battles fort wagner", "Objectives on a field asks for this battle's (" .. tostring(sent[1]) .. ")")
  shown = 0 ; screen(WAGNER_BRIEF) ; check(shown <= 1, "...off your screen, footer and all (" .. shown .. " lines shown)")
  check(at(plain(), "Your task: You storm Battery Wagner with the Union. Carry the broken sea face, fight through the fort and take the bombproof."), "your side's task, whole: " .. plain():sub(1, 400))
  check(at(plain(), "The odds: Hard: a narrow beach under the guns, but the wall is broken."), "...how hard it is for you")
  check(at(plain(), "Their commander: Brigadier General William B. Taliaferro.") and not at(plain(), "Throw the assault back"), "...their commander, and not their task as yours")
  check(not at(plain(), "This battle:") and not at(plain(), "In the summer of 1863"), "...without the history")
  fresh_client() ; dofile(PLUGIN) ; onto_the_field() ; screen(UNION)
  check(at(plain(), "Carry the broken sea face"), "it is kept for next time")
  screen(FUSHIMI)
  check(at(plain(), "Not read yet") and not at(plain(), "Battery"), "another battle does not show this one's")
  screen(FUSHIMI_BRIEF)
  check(at(plain(), "You hold Fushimi with Torii Mototada.") and at(plain(), "buy Lord Ieyasu time.") and at(plain(), "The odds: Very hard: a few against a great army."), "one you read yourself is kept as well, 'Very hard' and all")
  -- MADE UP: a commander whose name runs over the line
  screen((WAGNER_BRIEF:gsub("| The Union, under Brigadier General Truman Seymour%.                   |", "| The Union, under Brigadier General Truman Seymour of the Department   |\n| of the South.                                                        |")))
  screen(UNION) ; check(at(plain(), "Your task: You storm Battery Wagner"), "a commander's name over two lines does not lose the task")
  -- MADE UP: a briefing with a word more
  screen((WAGNER_BRIEF:gsub("(| The fighting here is light)", "| If General Taliaferro falls, the battle is over.                      |\n|                                                                      |\n%1")))
  screen(UNION)
  check(at(plain(), "This battle: If General Taliaferro falls, the battle is over."), "a paragraph beyond the usual is shown as it stands")
  -- in the hall: every one
  store = {} ; fresh_client() ; dofile(PLUGIN) ; gmcp("Room.Info", HALL) ; wf("objectives")
  check(sent[1] == "battles", "in the Hall of Gates it reads the board first")
  screen(BOARD) ; sent = {}
  local asked = {}
  for _ = 1, 200 do
    tick(0.5)
    local c = table.remove(sent, 1)
    if c then asked[#asked + 1] = c ; screen(c == "battles 1" and FUSHIMI_BRIEF or WAGNER_BRIEF) end
  end
  check(#asked == 24 and asked[1] == "battles 1" and asked[24] == "battles 24" and said("briefings read: 24"), "...then each of the twenty-four, one at a time (" .. #asked .. ")")
  check(at(S_store("brief.Fushimi Castle"), "Torii Mototada") and at(S_store("brief.Fort Wagner"), "Seymour"), "...and keeps them")
  wf("objectives") ; screen(BOARD) ; tick(1) ; gmcp("Room.Info", MUSTER) ; screen(WAGNER_BRIEF) ; sent = {} ; tick(10)
  check(#sent == 0 and said("you left the hall"), "leaving the hall ends it")
  onto_the_field() ; screen(UNION) ; store = {} ; printed = {} ; wf("objectives") ; tick(6)
  check(said("the game gives no briefing here"), "no answer on a field is said, with where to go")
  shown = 0 ; screen(HONOURS) ; check(shown > 5, "...and nothing of yours is hidden after it")
end

-- 25. a click on the map
HOST_API = "1.28"
local function click(cx, cy)
  for _, w in ipairs(panel.tabs[2].widgets) do if w.type == "colorgrid" then w.onClick(cx - 1, cy - 1, "?") end end
end
sim_new({ ".......", ".......", "......." }, 1, 3)
SIM.units = { { mark = "a", name = "Nearer men", x = 3, y = 4 }, { mark = "b", name = "Farther men", x = 8, y = 3 } }
SIM.men["3,3"] = { { "A Western ashigaru of the X", 1 } } ; SIM.men["3,4"] = SIM.men["3,3"] ; SIM.men["8,3"] = { { "A Western samurai of the Y", 1 } }
sim_start() ; click(4, 2)
check(#sent == 0 and said("press Whole field first"), "a click with no map read says what is missing")
sim_map() ; click(4, 2) ; run(40)
check(SIM.x == 8 and SIM.y == 3 and said("the enemy is here: A Western samurai"), "a click on a unit walks to it, round the one between (" .. SIM.x .. "," .. SIM.y .. ")")
check(#SIM.kills == 0, "...and leaves the fighting to you")
SIM.units[2].gone = true ; SIM.men["8,3"] = nil ; run(30)
check(at(walk_text(), "no longer on the map") and SIM.x == 8, "the unit gone, the walk is over: it was only that one")
click(4, 3) ; run(20)
check(SIM.x >= 7 and SIM.y >= 5 and at(walk_text(), "you are there"), "a click on bare ground walks there and stops")
sim_new(CASTLE, 17, 9) ; sim_start() ; sim_map() ; printed = {} ; click(4, 2)
check(said("that is a wall") and at(walk_text(), "Not walking"), "a wall is not walked to")
screen(WARMAP_LOCAL) ; printed = {} ; click(5, 3)
check(said("press Whole field first"), "nor a square of 'warmap local', whose place on the field is not told")
-- a target clicked on the map waits for a colour, and is gone to afterwards
came_in(17, 9) ; SIM.units = { { mark = "b", name = "Ladder parties", x = 5, y = 11 } } ; SIM.men["5,11"] = { { "A Western ashigaru of the Ladder Men", 1 } }
sim_map() ; wf("fight") ; click(3, 6) ; run(4) ; screen(TAKEN) ; for _ = 1, 100 do if not SIM.planted then run(0.5) end end
check(SIM.planted == "17,9" and #SIM.kills == 0, "a target you clicked does not keep a colour from going home (" .. tostring(SIM.planted) .. ")")
run(90) ; check(SIM.men["5,11"][1][2] == 0, "...and is gone to afterwards")
-- but sent somewhere with the colour in hand, there it goes
came_in(17, 9) ; SIM.units = { { mark = "b", name = "Ladder parties", x = 5, y = 11 } } ; SIM.men["5,11"] = { { "A Western ashigaru of the Ladder Men", 1 } }
sim_map() ; wf("fight") ; screen(TAKEN) ; click(3, 6) ; run(50)
check(SIM.men["5,11"][1][2] == 0 and not SIM.planted, "a click made with the colour in hand is obeyed")
HOST_API = nil

-- 26. the maps it asks for stay off your screen; yours do not
sim_new(CASTLE, 17, 9) ; SIM.units = { { mark = "a", name = "x", x = 3, y = 4 } }
sim_start() ; shown = 0 ; wf("walk") ; run(2)
check(count(SIM.log, "warmap") == 1 and shown == 0, "its own map is hidden (" .. shown .. " lines shown)")
sim_map() ; check(shown > 10, "one you ask for is shown")
shown = 0 ; screen(HONOURS) ; check(shown > 5, "...and every other box")
wf("stop")
do
  local b1, b2, b3 = button("Map", "Walk (you fight)"), button("Map", "Walk and fight"), button("Map", "Stop")
  b1.action() ; check(at(walk_text(), "Walking - you fight"), "the Walk button")
  b2.action() ; check(at(walk_text(), "Walking and fighting"), "Walk and fight switches the running walk over")
  b3.action() ; check(at(walk_text(), "Not walking"), "Stop")
end

print(string.format("warfields_test: %d passed, %d failed", pass, fail))
os.exit(fail == 0 and 0 or 1)
