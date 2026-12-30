-- Harness for 3s-loot. The game text is Joakim's, pasted 30 Dec 2026: 'look at corpse' on a full, an
-- empty and a missing corpse, 'get ... from corpse', 'get all from corpse', 'get' off the
-- ground, and the room as 'look' prints it; "{2}" for a count is from Goran's log of 27 Dec.
--
--   lua5.4 loot_test.lua    (from anywhere; tests/plugins/run.sh runs them all, as CI does)

local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGIN = HERE .. "../../src/Scrye.App/plugins/3s-loot/main.lua"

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
local real_time = os.time
local NOW = 1798630000.0
os.time = function(t) if t then return real_time(t) end return math.floor(NOW) end
local function kv(data) return { get = function(k) return data[k] end, set = function(k, v) data[k] = v end } end

-- the game: what lies in the corpse and on the ground; answers commands as 3Scapes does
local function client(opt)
  opt = opt or {}
  local c = { state = {}, hooks = {}, on = {}, timers = {}, sends = {}, printed = {}, emitted = {}, shown = {}, own = opt.own or { divvy = not opt.divvy and "0" or nil }, triggers = {} }
  c.corpse = nil              -- nil = none here, else a list of printed names
  c.ground = {}               -- printed names
  c.answers = {}              -- words 'get' knows: word -> true; nil = whatever the last word of a name is
  local host = {
    id = "3s-loot", api = "1.30",
    print = function(x) c.printed[#c.printed + 1] = tostring(x) end,
    json = { decode = decode, encode = encode },
    onGmcp = function(pkg, fn) c.hooks[pkg] = fn end,
    onConnect = function(fn) c.connect = fn end, onDisconnect = function(fn) c.disconnect = fn end,
    onLine = function(fn) c.online = fn end,
    addTrigger = function(t) c.triggers[#c.triggers + 1] = t end,
    addAlias = function(a) c.alias = a end, addPanel = function(p) c.panel = p end,
    setState = function(k, v) assert(type(v) == "string", k) ; c.state[k] = v end,
    after = function(d, fn) local t = { at = NOW + d, fn = fn } ; c.timers[#c.timers + 1] = t ; return t end,
    cancel = function(t) t.fn = nil end,
    every = function(d, fn) c.tick = fn end,
    on = function(n, fn) c.on[n] = fn end,
    emit = function(n, data) c.emitted[#c.emitted + 1] = { n, data } ; if c.heard then c.heard(n) end end,
    store = kv(c.own), shared = kv(opt.shared or {}),
  }
  function host.send(x) c.sends[#c.sends + 1] = x ; if c.game and not c.deaf then host.after(0.1, function() c.game(x) end) end end
  function c.line(l) if c.online(l) ~= false then c.shown[#c.shown + 1] = l end end
  function c.lines(t) for _, l in ipairs(t) do c.line(l) end end
  local BODY = { "This is the dead body of Wiremouth.", "His lips have been replaced with a crude metal grill, sparking slightly",
    "when he speaks. Wiremouth grins too wide, his teeth filed to points", "watching.", "It looks heavy." }
  local function word_fits(name, w)
    if name:find("coins") then return w == "coins" end
    if name:find("^Bag") then return w == "bag" end
    return name:lower():gsub("%s*{%d+}", ""):match("(%S+)$") == w
  end
  local function take(list, w)
    for i, name in ipairs(list) do if word_fits(name, w) then
      local n = tonumber(name:match("{(%d+)}"))
      if n and n > 1 then list[i] = n > 2 and name:gsub("{%d+}", "{" .. (n - 1) .. "}") or name:gsub("%s*{%d+}", "") else table.remove(list, i) end
      return name
    end end
  end
  function c.game(x)
    if x == "wrap ground keep" then
      if not c.corpse then return c.lines{ "There are no corpses here to wrap!", ">" } end
      if c.no_wrap then return c.lines{ "The coffin does not want it.", ">" } end
      for _, n in ipairs(c.corpse) do c.ground[#c.ground + 1] = n end
      c.corpse = nil
      return c.lines{ "You pick up The sliced up, freshly slain corpse of Wiremouth and wrap it", "up into the coffin's protective hold!", ">" }
    elseif x == "divvy" then
      if c.party and (take(c.ground, "coins") or (c.reaches and c.corpse and take(c.corpse, "coins"))) then
        c.lines{ "[PARTY] Divvy of 1244 coins called by Goran.", "Your share is 622 coins." }
      end
      return c.line(">")
    elseif x == "members" then
      if not c.party then return c.line("You are not in a party.") end
      c.line(" Name        Guild       [  HP/ MAX] [  SP/ MAX] GLV LVL +XP% Role I")
      for i, n in ipairs(c.party) do
        c.line((i == 1 and "*" or " ") .. string.format("%-12s", n) .. "Viking      [8832/9310] [4885/  84] 321 150   0% Norm  ")
        c.line("                   Seid: [14777/14815] Vig: [13582/13585]")
      end
      return c.line(">")
    elseif x == "look at corpse" then
      if not c.corpse then return c.lines{ "That is not here or it is uninteresting. (corpse?)", ">" } end
      c.lines(BODY)
      if #c.corpse > 0 then c.line("\tIt contains:") ; for _, n in ipairs(c.corpse) do c.line(n .. ".") end
      else c.line("") end
      return c.line(">")
    elseif x == "get all from corpse" then
      if not c.corpse then return c.lines{ "That is not here or it is uninteresting. (corpse?)", ">" } end
      for _, n in ipairs(c.corpse) do c.line(n:find("coins") and "coins (1275): Taken." or n .. ": Ok.") end
      c.corpse = {}
      return c.line(">")
    elseif x:find("^get %S+ from corpse$") then
      local w = x:match("^get (%S+) from")
      return c.lines{ c.corpse and take(c.corpse, w) and (c.heavy and "You cannot carry that much." or "Ok.") or "That is not here or it is uninteresting. (" .. w .. "?)", ">" }
    elseif x:find("^get %S+$") then
      local w = x:match("^get (%S+)$")
      return c.lines{ take(c.ground, w) and (w == "coins" and "coins (1275): Taken." or w .. ": Taken.") or "That is not here or it is uninteresting. (" .. w .. "?)", ">" }
    elseif x == "look" then
      c.lines{ "", string.rep(" ", 64) .. "|", "Corridor: Passage of Shadows floor 20 (w,e)                    3-@-O-1-#  ", string.rep(" ", 63) .. "|", "",
        "A long, narrow corridor stretches ahead, its ceiling lost in a haze of", "industrial grime and sporadic neon glows.",
        "    There are two obvious exits: west, east" }
      if c.corpse then c.line("The corpse of Wiremouth.") end
      for _, n in ipairs(c.ground) do c.line(n .. ".") end
      c.lines{ "A full hird in service to Goran [Battle-hardened] [Grey-bearded] [10].", "Stabby, the Entropy Herald {Offensive}." }
      return c.line(">")
    elseif c.on_power and x == c.on_power then
      for _, n in ipairs(c.corpse or {}) do c.ground[#c.ground + 1] = n end
      c.corpse = nil
    end
  end
  assert(loadfile(PLUGIN, "t", setmetatable({ scrye = host }, { __index = _G })))()
  function c.pass(secs)
    local till = NOW + secs
    while true do
      local best
      for i, t in ipairs(c.timers) do if t.fn and t.at <= till and (not best or t.at < c.timers[best].at) then best = i end end
      if not best then break end
      local t = table.remove(c.timers, best)
      NOW = math.max(NOW, t.at) ; t.fn()
    end
    NOW = till
  end
  function c.gmcp(pkg, json) if c.hooks[pkg] then c.hooks[pkg](json) end end
  function c.st(k) return c.state["plugin.3s-loot." .. k] or "" end
  function c.said() local s = table.concat(c.printed, "\n") ; c.printed = {} ; return s end
  function c.type(l) c.alias.run(l:match("^loot%s*(.*)$")) ; return c.said() end
  function c.sent() local s = table.concat(c.sends, "|") ; c.sends = {} ; return s end
  function c.events() local s = {} ; for _, e in ipairs(c.emitted) do s[#s + 1] = e[1] end ; c.emitted = {} ; return table.concat(s, "|") end
  function c.enter(area, items, num)
    c.n = num or (c.n or 100) + 1
    c.gmcp("Room.Info", '{ "num": ' .. c.n .. ', "area": "' .. area .. '", "name": "Corridor: Passage of Shadows floor 20", "exits": {} }')
    c.gmcp("Room.Contents", '{ "entry": 1, "full": 1, "items": [ ' .. (items or "") .. ' ] }')
  end
  function c.fight() c.gmcp("Char.Combat", '{ "target": "you", "rounds": 3, "attacker": "Wiremouth", "attacker_hp": 4 }') end
  function c.death(killer, extra) c.gmcp("Room.Death", '{ "corpse": ' .. (extra or 1) .. ', "killer": "' .. (killer or "Goran") .. '", "npc": 1, "name": "Wiremouth {angry}" }') end
  function c.kill(things, killer) c.corpse = things or { "A really large pile of gold coins", "A scrappy looking pistol" } ; c.fight() ; c.death(killer) end
  return c
end
local MOB = '{ "type": "monster", "count": 1, "name": "Wiremouth" }'
local COINS, PISTOL, BAG = "A really large pile of gold coins", "A scrappy looking pistol", "Bag of dried worm protein"

-- 1. installed: nothing happens until a rule is set
local a = client()
a.enter("Megacity", MOB) ; a.kill() ; a.pass(5)
check(a.sent() == "", "no rule, nothing sent")
check(a.st("head"):find("^Megacity\tthe default rule\tNothing\t") ~= nil, "the panel says so: " .. a.st("head"))

-- 2. everything, from the corpse, auto: it looks first and takes all in one go
a.type("loot all") ; a.enter("Megacity", MOB) ; a.kill() ; a.pass(5)
check(a.sent() == "look at corpse|get all from corpse", "everything: looked and took all")
check(a.st("log"):find("Wiremouth\tMegacity\t", 1, true) ~= nil, "the log says what: " .. a.st("log"))
check(a.st("log"):find("\n| coins (1275), scrappy looking pistol", 1, true) ~= nil and a.st("log_count") == "1 corpse", "in full, under it")
check(a.st("seen"):find("Coins\t1x, taken 1\ton my list", 1, true) ~= nil, "seen here: " .. a.st("seen"))
local shown = table.concat(a.shown, "\n")
check(not shown:find("dead body", 1, true) and not shown:find("It contains", 1, true) and not shown:find("watching", 1, true), "its looking is hidden")
check(shown:find("coins (1275): Taken.", 1, true) ~= nil, "what it took is not")

-- 3. only my list
a.type("loot list") ; a.type("loot take pistol") ; a.type("loot coins off")
a.enter("Megacity", MOB) ; a.emitted = {} ; a.kill{ COINS, PISTOL, BAG } ; a.pass(5)
check(a.sent() == "look at corpse|get pistol from corpse", "only what is on the list")
local told ; for _, e in ipairs(a.emitted) do if e[1] == "loot.took" then told = e end end
check(told and decode(told[2]).name == PISTOL, "the compendium is told what a bare Ok. was")
a.type("loot coins on") ; a.enter("Megacity", MOB) ; a.kill{ COINS, BAG } ; a.pass(5)
check(a.sent() == "look at corpse|get coins from corpse", "coins have their own switch")
a.enter("Megacity", MOB) ; a.kill{ PISTOL .. " {2}", BAG } ; a.pass(5)
check(a.sent() == "look at corpse|get pistol from corpse|get pistol from corpse", "two of a kind are two gets")
a.type("loot everywhere worm protein")
a.enter("Elsewhere", MOB) ; a.type("loot list") ; a.kill{ PISTOL, BAG } ; a.pass(5)
check(a.sent() == "look at corpse|get bag from corpse", "another area: its own list and the everywhere one, 'bag of' is a bag")
a.enter("Elsewhere", MOB) ; a.kill{} ; a.pass(5)
check(a.sent() == "look at corpse", "an empty corpse: looked, that is all")
a.enter("Elsewhere", MOB) ; a.kill{ BAG } ; a.pass(5) ; a.sent()
check(a.type("loot take -zzz"):find("not on the list", 1, true) ~= nil, "taking off what is not on it")

-- 4. a word on the list is a click away: Seen here
a.enter("Megacity", MOB)
local seen_widget
for _, w in ipairs(a.panel.tabs[1].widgets) do if w.bind == "plugin.3s-loot.seen" then seen_widget = w end end
local at, i = nil, 0
for row in a.st("seen"):gmatch("[^\n]+") do i = i + 1 ; if row:find("^Bag of") then at = i end end
check(a.st("seen"):find("Bag of dried worm protein\t[^\n]*on my list\tsuccess") ~= nil, "the everywhere word covers it here")
a.type("loot everywhere -worm protein")
check(a.st("seen"):find("Bag of dried worm protein\t[^\n]*%+ add\tinfo") ~= nil, "off the list: leave")
seen_widget.onRowClick("", at)
check(a.st("take"):find("bag of dried worm protein", 1, true) ~= nil and a.st("seen"):find("Bag of dried worm protein\t[^\n]*on my list\tsuccess") ~= nil, "a click puts it on")
seen_widget.onRowClick("", at)
check(not a.st("take"):find("bag of", 1, true), "another takes it off")
local function row_of(name) local i = 0 ; for row in a.st("seen"):gmatch("[^\n]+") do i = i + 1 ; if row:find(name, 1, true) then return i end end end
seen_widget.onRowClick("", row_of("scrappy")) ; check(a.st("take") == "", "taken by a shorter word: a click takes that word off")
seen_widget.onRowClick("", row_of("scrappy")) ; check(a.st("take"):find("^scrappy looking pistol\t") ~= nil, "and puts the thing itself on")
local menu = seen_widget.onRowMenu("", at)
check(menu[1][2] == "loot take bag of dried worm protein" and menu[2][2] == "loot everywhere bag of dried worm protein", "right-click: here, or everywhere")
a.type(menu[2][2]) ; a.said() ; seen_widget.onRowClick("", at)
check(a.said():find("everywhere list", 1, true) ~= nil and a.st("every") ~= "", "a click does not take it off everywhere")
a.type("loot everywhere -bag of dried worm protein")
a.type("loot all") ; seen_widget.onRowClick("", at)
check(a.said():find("press 'Only my list'", 1, true) ~= nil, "added while the area is on Everything: it says when the list counts")
a.type(seen_widget.onRowMenu("", at)[2][2]) ; check(row_of("Bag of") == nil, "off Seen here")
check(a.type("loot log"):find("Wiremouth", 1, true) ~= nil, "'loot log' prints it")
a.type("loot log clear") ; check(a.st("log") == "" and a.st("log_note") ~= "", "and clears it")

-- 5. the guild power: after the corpse, before the ground
local b = client()
b.on_power = "bury corpse"
b.type("loot all") -- no room yet
b.enter("Megacity", MOB) ; b.type("loot all") ; b.type("loot power bury corpse")
b.kill() ; b.pass(6)
check(b.sent() == "look at corpse|get all from corpse|bury corpse", "auto: looted, then the power")
b.type("loot from corpse") ; b.enter("Megacity", MOB) ; b.kill() ; b.pass(6)
check(b.sent() == "get all from corpse|bury corpse", "corpse: no need to look when everything goes")
b.type("loot from ground") ; b.ground = { "A wooden sign" }
b.enter("Megacity", MOB .. ', { "type": "item", "count": 1, "name": "A wooden sign" }')
b.shown = {} ; b.kill{ COINS, PISTOL .. " {2}", BAG } ; b.pass(8)
local got = b.sent() ; check(got == "bury corpse|look|get coins|get bag|get pistol|get pistol", "ground: the power, a look, and only what fell: " .. got)
check(#b.ground == 1, "the sign stays")
check(b.st("log"):find("2 x scrappy looking pistol", 1, true) ~= nil, "two of a kind in the log: " .. b.st("log"))
shown = table.concat(b.shown, "\n")
check(not shown:find("obvious exits", 1, true) and not shown:find("3-@-O-1", 1, true) and shown:find("bag: Taken.", 1, true) ~= nil, "the look is hidden: " .. shown)
b.kill{ COINS } ; b.pass(8)
check(b.sent() == "bury corpse|look|get coins", "the next one in the same room")
b.type("loot none") ; b.kill{ COINS } ; b.pass(8)
check(b.sent() == "bury corpse", "nothing: the power still goes")

-- 6. auto, and the corpse is gone (a pet or a guild buried it): off the ground
local d = client()
d.enter("Megacity", MOB) ; d.type("loot all")
d.ground = { COINS, BAG } ; d.fight() ; d.death() ; d.pass(6)
local got = d.sent() ; check(got == "look at corpse|look|get coins|get bag", "auto falls back to the ground: " .. got)
d.type("loot list") ; d.ground = { PISTOL, BAG } ; d.fight() ; d.death() ; d.pass(6)
check(d.sent() == "look at corpse|look", "with an empty list the ground is looked at and left")
d.type("loot take pistol") ; d.fight() ; d.death() ; d.pass(6)
check(d.sent() == "look at corpse|look", "what was left before is not a new kill's")
d.type("loot from corpse") ; d.fight() ; d.death() ; d.pass(6)
check(d.sent() == "look at corpse", "corpse only: no look at the ground")
d.type("loot from auto") ; d.ground = { "A statue" } ; d.type("loot all") ; d.death(nil, 0) ; d.pass(9)
check(d.sent():find("^look|get statue") ~= nil, "a death that left no corpse goes straight to the ground")
d.line("A skeletal bat arrives from the west.") ; d.ground = { "A skeletal bat" } ; d.fight() ; d.death() ; d.pass(6)
check(d.sent() == "look at corpse|look", "what walked in is not picked up")
-- a thing that will not be picked up is tried by its words and then left alone
d.game = function(x) if x == "look" then d.lines{ "    There are two obvious exits: west, east", "A green glowing portal.", ">" } elseif x == "look at corpse" then d.lines{ "That is not here or it is uninteresting. (corpse?)" } else d.lines{ "You cannot get that." } end end
d.fight() ; d.death() ; d.pass(14)
check(d.sent() == "look at corpse|look|get portal|get green", "tried by its last word and its first")
d.enter("Megacity") ; d.fight() ; d.death() ; d.pass(14)
check(d.sent() == "look at corpse|look|get portal|get green", "once more at the next kill, should the first have been bad luck")
d.enter("Megacity") ; d.fight() ; d.death() ; d.pass(14)
check(d.sent() == "look at corpse|look", "and then not again")

-- 7. whose kill
local e = client()
e.enter("Megacity", MOB .. ', { "type": "player", "count": 1, "name": "Duffman the Mage (neutral)" }')
e.type("loot all") ; e.kill(nil, "Goran") ; e.pass(5)
check(e.sent() == "", "somebody else here and your name not known: hands off")
e.gmcp("Comm.Channel.Text", '{ "talker": "Goran", "outgoing": 1, "text": "hi" }')
e.kill(nil, "Goran") ; e.pass(5)
check(e.sent() ~= "", "your name learned from a line you sent")
e.kill(nil, "Hirdmadr") ; e.pass(5) ; check(e.sent() ~= "", "your hird's kill is yours")
e.gmcp("Merc.Info", '{ "merc": "Stabby" }') ; e.kill(nil, "Stabby") ; e.pass(5) ; check(e.sent() ~= "", "your mercenary's too")
e.kill(nil, "Duffman") ; e.pass(5) ; check(e.sent() == "", "Duffman's is not")
local LOOTED = "look at corpse|get all from corpse"
e.party = { "Goran", "Keyser" } ; e.shown = {} ; e.type("loot party on") ; e.pass(3)
check(e.sent() == "members", "party on: the members are read")
check(e.st("partylist") == "Goran\t\tmember\tsuccess\nKeyser\t\tmember\tsuccess", "and listed: " .. e.st("partylist"))
check(not table.concat(e.shown, "\n"):find("Name", 1, true) and not table.concat(e.shown, "\n"):find("Seid", 1, true), "the list is hidden")
e.kill(nil, "Keyser") ; e.pass(5) ; check(e.sent() == LOOTED, "a member's kill counts, without asking again")
e.kill(nil, "Duffman") ; e.pass(5) ; check(e.sent() == "", "a stranger's does not")
NOW = NOW + 70 ; e.kill(nil, "Duffman") ; e.pass(5) ; check(e.sent() == "members", "a minute later the list is read again, and he is still not in it")
NOW = NOW + 70 ; e.party[3] = "Duffman" ; e.kill(nil, "Duffman") ; e.pass(5) ; check(e.sent() == "members|" .. LOOTED, "he has joined: read, then looted")
e.enter("Megacity", MOB .. ', { "type": "player", "count": 1, "name": "Baron of Ein, Duffman the Mage" }')
e.kill(nil, "Quarin") ; e.pass(5) ; check(e.sent() == LOOTED, "only members here: their pet's kill counts")
NOW = NOW + 400 ; e.party = { "Goran" } ; e.kill(nil, "Duffman") ; e.pass(5) ; check(e.sent() == "members", "an old list is read again first, and he has left")
e.type("loot party duffman") ; e.kill(nil, "Duffman") ; e.pass(5) ; check(e.sent() == LOOTED, "a name put in by hand")
e.type("loot party -duffman")
e.party = { "Goran", "Duffman" } ; e.shown = {} ; e.game("members") ; e.pass(2)
check(e.st("partylist"):find("Duffman", 1, true) ~= nil and table.concat(e.shown, "\n"):find("Seid", 1, true) ~= nil, "one you type is read too, and shown")
e.party = nil ; e.type("loot party read") ; e.pass(5) ; check(e.sent() == "members" and e.said():find("are you in a party", 1, true) ~= nil, "no party: says so")
e.type("loot party off")
local m = client() ; m.party = { "Goran" } ; m.type("loot party read") ; m.pass(5)
check(m.st("me") == "Goran", "alone in the party: that is you")
e.enter("Megacity", MOB) ; NOW = NOW + 60 ; e.corpse = { COINS } ; e.death("Orc") ; e.pass(5)
check(e.sent() == "", "alone but not in a fight: a mob killed by a mob")
e.gmcp("Room.Death", '{ "corpse": 1, "killer": "Goran", "npc": 0, "name": "Duffman" }') ; e.pass(5)
check(e.sent() == "", "a player's death is not a kill")
e.type("loot off") ; e.kill() ; e.pass(5) ; check(e.sent() == "", "off is off")
e.type("loot now") ; e.pass(5) ; check(e.sent() == "look at corpse|get all from corpse", "'loot now' still does the one at your feet")

-- 7b. coins in a party are shared: 'divvy' in place of 'get coins'
do
  local v = client{ divvy = true } ; v.party = { "Goran", "Keyser" } ; v.on_power = "bury corpse"
  v.enter("Megacity", MOB) ; v.type("loot all") ; v.type("loot power bury corpse")
  v.kill{ COINS, PISTOL } ; v.pass(9)
  local got = v.sent()
  check(got == "look at corpse|members|get pistol from corpse|bury corpse|divvy", "divvy: after the power, when the coins lie on the ground: " .. got)
  check(v.st("log"):find("scrappy looking pistol, coins (622 of 1244 shared)", 1, true) ~= nil, "divvy: the log has your share: " .. v.st("log"))
  local told = v.emitted[#v.emitted] ; check(told[1] == "loot.took" and decode(told[2]).name == "coins (1244)", "divvy: the compendium is told the pile")
  v.kill{ COINS } ; v.pass(9) ; check(v.sent() == "look at corpse|bury corpse|divvy", "divvy: only coins, and the members not read again")
  v.type("loot from ground") ; v.enter("Megacity", MOB) ; v.kill{ COINS, PISTOL } ; v.pass(9)
  check(v.sent() == "bury corpse|look|divvy|get pistol", "divvy: from the ground, the coins first")
  v.kill{ COINS } ; v.pass(9) ; check(v.sent() == "bury corpse|look|divvy", "divvy: and the next pile there")
  v.type("loot from auto") ; v.type("loot list") ; v.type("loot coins off") ; v.kill{ COINS } ; v.pass(9)
  check(v.sent() == "look at corpse|bury corpse", "divvy: coins off the list are left")
  v.type("loot coins on") ; v.type("loot divvy off") ; v.enter("Megacity", MOB) ; v.kill{ COINS, PISTOL } ; v.pass(9)
  check(v.sent() == "look at corpse|get coins from corpse|bury corpse", "divvy: switched off")
  -- no power: tried on the corpse, once
  local w = client{ divvy = true } ; w.party = { "Goran", "Keyser" } ; w.enter("Megacity", MOB) ; w.type("loot all")
  w.kill() ; w.pass(12) ; got = w.sent()
  check(got == "look at corpse|members|get pistol from corpse|divvy|get coins from corpse", "divvy: does not reach the corpse - picked up instead: " .. got)
  check(w.said():find("does not reach", 1, true) ~= nil, "divvy: and says so")
  w.kill() ; w.pass(12) ; check(w.sent() == "look at corpse|get all from corpse", "divvy: not tried again")
  local z = client{ divvy = true } ; z.reaches = true ; z.party = { "Goran", "Keyser" } ; z.enter("Megacity", MOB) ; z.type("loot all")
  z.kill() ; z.pass(12) ; z.sent() ; z.kill() ; z.pass(12) ; check(z.sent() == "look at corpse|get pistol from corpse|divvy", "divvy: if it does reach, it is used")
  -- not in a party: asked once in five minutes, and picked up
  local n = client{ divvy = true } ; n.enter("Megacity", MOB) ; n.type("loot all") ; n.kill() ; n.pass(12)
  check(n.sent() == "look at corpse|members|get all from corpse", "divvy: no party, as before")
end

-- 7c. the coffin (0.2.0)
do
  local v = client() ; v.enter("Megacity", MOB) ; v.type("loot all") ; v.type("loot coffin on")
  v.kill() ; v.pass(9) ; local got = v.sent()
  check(got == "wrap ground keep|look|get coins|get pistol", "coffin: wrapped, then off the ground: " .. got)
  v.on_power = "bury corpse" ; v.type("loot power bury corpse") ; v.enter("Megacity", MOB) ; v.kill() ; v.pass(9) ; got = v.sent()
  check(got == "bury corpse|wrap ground keep|look|get coins|get pistol", "coffin: the power took the corpse, off the ground all the same: " .. got)
  v.on_power = nil ; v.type("loot power gut corpse") ; v.enter("Megacity", MOB) ; v.kill() ; v.pass(9) ; got = v.sent()
  check(got == "gut corpse|wrap ground keep|look|get coins|get pistol", "coffin: a power that leaves the corpse: " .. got)
  v.type("loot from corpse") ; v.enter("Megacity", MOB) ; v.kill() ; v.pass(9) ; got = v.sent()
  check(got == "get all from corpse|gut corpse|wrap ground keep", "coffin: 'corpse' loots first: " .. got)
  v.type("loot from ground") ; v.enter("Megacity", MOB) ; v.kill() ; v.pass(9) ; got = v.sent()
  check(got == "gut corpse|wrap ground keep|look|get coins|get pistol", "coffin: 'ground': " .. got)
  v.type("loot from auto") ; v.type("loot none") ; v.kill() ; v.pass(9)
  check(v.sent() == "gut corpse|wrap ground keep", "coffin: an area on Nothing: wrapped, not looted")
  v.type("loot power -") ; v.kill() ; v.pass(9) ; check(v.sent() == "wrap ground keep", "coffin: without a power too")
  -- it does not take it, or it is full: looted as usual, the power once
  v.type("loot all") ; v.type("loot power gut corpse") ; v.no_wrap = true ; v.enter("Megacity", MOB) ; v.kill() ; v.pass(12) ; got = v.sent()
  check(got == "gut corpse|wrap ground keep|look at corpse|get all from corpse", "coffin: not taken - out of the corpse, the power not sent again: " .. got)
  v.gmcp("Char.Vitals", '{ "coffin": 25, "coffin_max": 25 }') ; v.said() ; v.enter("Megacity", MOB) ; v.kill() ; v.pass(9) ; got = v.sent()
  check(got == "look at corpse|get all from corpse|gut corpse" and v.said():find("coffin is full", 1, true) ~= nil, "coffin: full - not tried, and said: " .. got)
  check(v.st("switches"):find("Wrap into the coffin\t25/25\ton", 1, true) ~= nil, "coffin: the switch shows how full")
  v.kill() ; v.pass(9) ; check(v.said() == "" and v.sent() ~= "", "coffin: said once")
  -- coins in a party
  local w = client{ divvy = true } ; w.party = { "Goran", "Keyser" } ; w.enter("Megacity", MOB) ; w.type("loot all") ; w.type("loot coffin on")
  w.kill() ; w.pass(12) ; got = w.sent()
  check(got == "wrap ground keep|look|members|divvy|get pistol", "coffin: and the coins are shared: " .. got)
  w.type("loot from corpse") ; w.enter("Megacity", MOB) ; w.kill() ; w.pass(12) ; got = w.sent()
  check(got == "look at corpse|get pistol from corpse|wrap ground keep|divvy", "coffin: looted first, the coins shared once it is wrapped: " .. got)
  -- 3S Corpses has dealt with it: only the ground, whatever a look at a corpse would find
  local k = client() ; k.enter("Megacity", MOB) ; k.type("loot all") ; k.type("loot coffin on") ; k.type("loot power absorb")
  local function bots_kill(did)
    k.on["corpse.kill"]('{ "bot": "3s-farmer", "loot": 1 }') ; k.kill{} ; k.ground = { COINS }
    k.on["corpse.done"]('{ "did": "' .. did .. '" }') ; k.on["loot.kill"]('{ "mob": "Wiremouth" }') ; k.pass(9)
    return k.sent()
  end
  got = bots_kill("keep") ; check(got == "look|get coins", "3S Corpses preserved it: no power, no wrap, no look at a corpse: " .. got)
  got = bots_kill("skip") ; check(got:find("^absorb|wrap ground keep") ~= nil, "3S Corpses left it: as without it: " .. got)
  k.type("loot none") ; got = bots_kill("wrap") ; check(got == "", "3S Corpses wrapped it, and nothing to pick up")
end

-- 7e. coins skipped now and then (Joakim, 30 Dec 2026, coffin on, in a party)
do
  local v = client{ divvy = true } ; v.party = { "Goran", "Keyser" } ; v.enter("Megacity", MOB) ; v.type("loot all") ; v.type("loot coffin on")
  v.kill{ COINS } ; v.pass(12) ; v.sent()
  local game, late = v.game, nil
  -- the fight goes on: the prompt after the list has the next text run into it, a new mob stands there
  v.game = function(x)
    if x == "look" then
      v.lines{ "    There are two obvious exits: west, east" }
      for _, n in ipairs(v.ground) do v.line(n .. ".") end
      v.lines{ "A blood-covered einherjer.", "> You hit Einherjer 1 time for 1686 damage.", "Goran's hirdmadrs arrive, forming up to guard." }
    elseif x:find("^get ") and not x:find("coins") and not x:find("pistol") then v.lines{ "There is no " .. x:match("^get (%S+)") .. " here.", ">" }
    else game(x) end
  end
  v.kill() ; v.pass(12) ; local got = v.sent()
  check(got == "wrap ground keep|look|divvy|get einherjer|get blood-covered|get pistol", "fighting on: coins first, no combat line taken for a thing, a refusal costs no time: " .. got)
  -- coins left behind under the same name do not hide the new ones
  v.game = game ; v.ground = { COINS } ; v.enter("Megacity", MOB .. ', { "type": "item", "count": 1, "name": "' .. COINS .. '" }')
  v.kill{} ; v.pass(12) ; got = v.sent() ; check(got == "wrap ground keep|look|divvy", "a pile on a pile of the same name: " .. got)
  -- a look that is not answered is tried once more
  local looks = 0
  v.game = function(x) if x == "look" then looks = looks + 1 ; if looks == 1 then return end end game(x) end
  v.enter("Megacity", MOB) ; v.kill{ COINS } ; v.pass(14) ; got = v.sent()
  check(got == "wrap ground keep|look|look|divvy", "a look without an answer: once more: " .. got)
  -- the wrap's line may break before the corpse's name
  v.game = function(x) if x == "wrap ground keep" then v.corpse = nil ; v.ground = { COINS } ; v.lines{ "You pick up The sliced up, freshly slain corpse", "of Battle-hardened Einherjer and wrap it up into the coffin's protective hold!", ">" } else game(x) end end
  v.enter("Megacity", MOB) ; v.kill{ COINS } ; v.pass(14) ; got = v.sent()
  check(got == "wrap ground keep|look|divvy", "the wrap's line breaks anywhere: " .. got)
  got = v.type("loot trace") ; check(got:find("> divvy", 1, true) ~= nil and got:find("Your share is", 1, true) ~= nil and got:find("# Wiremouth", 1, true) ~= nil, "'loot trace' has it all")
end

-- 7d. the mercenary first (3S Mercenary sends it; this plugin asks)
do
  local v = client() ; v.gmcp("Merc.Info", '{ "merc": "Stabby" }')
  local first ; v.heard = function(n) if n == "merc.bury" then first = #v.sends end end
  v.enter("Megacity", MOB) ; v.type("loot all") ; v.type("loot power bury corpse") ; v.type("loot coffin on") ; v.sends = {} ; v.kill() ; v.pass(9)
  check(first == 0 and #v.sends > 1, "merc: asked before anything is sent about the corpse")
  first = nil ; v.type("loot none") ; v.type("loot power -") ; v.type("loot coffin off") ; v.sends = {} ; v.kill() ; v.pass(5)
  check(first == 0 and #v.sends == 0, "merc: asked where nothing is picked up too")
  first = nil ; v.kill() ; v.on["corpse.kill"]('{ "loot": 1 }') ; v.pass(5) ; check(first == nil, "merc: a bot's kill is the bot's to ask for")
  check(v.type("loot trace"):find("merc bury: no answer", 1, true) ~= nil, "merc: the trace says when nobody answered")
  v.heard = function(n) if n == "merc.bury" then v.on["merc.buried"]('{ "why": "switched off" }') end end ; v.kill() ; v.pass(5)
  check(v.type("loot trace"):find("merc bury: switched off", 1, true) ~= nil, "merc: and what was answered") ; v.heard = nil
  v.type("loot off") ; v.kill() ; v.pass(5) ; check(first == nil, "merc: not with looting off")
end

-- 8. a bot's kills are the bot's to hand over
local g = client()
g.enter("Megacity", MOB) ; g.type("loot all")
g.kill() ; g.on["corpse.kill"]('{ "bot": "3s-farmer", "loot": 1 }') ; g.pass(5)
check(g.sent() == "", "the death first, then the bot: waits to be asked")
g.on["corpse.kill"]('{ "bot": "3s-farmer", "loot": 1 }') ; g.kill() ; g.pass(5)
check(g.sent() == "", "the other way round too")
g.emitted = {} ; g.on["loot.kill"]('{ "bot": "3s-farmer", "mob": "Wiremouth" }')
check(g.events() == "loot.busy", "asked: busy at once")
g.pass(5) ; check(g.sent() == "look at corpse|get all from corpse" and g.events():find("loot.done$") ~= nil, "and done after")
g.on["corpse.kill"]('{ "bot": "3s-farmer" }') ; g.kill() ; g.pass(5)
check(g.sent() == "look at corpse|get all from corpse", "an older bot never asks: taken up here")
g.type("loot none") ; g.emitted = {} ; g.on["loot.kill"]('{}') ; check(g.events() == "", "nothing to do: the bot does not wait")
g.type("loot all") ; g.deaf = true ; g.on["loot.kill"]('{}') ; g.pass(14)
check(g.events():find("loot.busy|loot.done", 1, true) ~= nil, "a silent game does not hold the bot")
g.deaf = false ; g.sent() ; g.corpse = { COINS } ; g.on["loot.kill"]('{}') ; g.emitted = {} ; g.enter("Megacity", MOB) ; g.pass(5)
check(g.events() == "loot.done" and g.sent() == "look at corpse", "walked away: stopped, and the bot is told")

-- 9. two at once, and too heavy
local h = client()
h.enter("Megacity", MOB) ; h.type("loot all") ; h.kill() ; h.death() ; h.pass(8)
check(h.sent() == "look at corpse|get all from corpse|look at corpse", "two deaths: one after the other")
h.type("loot list") ; h.type("loot take pistol") ; h.type("loot take bag") ; h.heavy = true ; h.said() ; h.kill{ COINS, PISTOL, BAG, "A hat" } ; h.pass(8)
check(h.sent() == "look at corpse|get coins from corpse" and h.said():find("cannot carry", 1, true) ~= nil, "too heavy: stops and says so")

-- 10. kept, per character, and copied between them
local shared = {}
local x, y = client{ shared = shared }, client{ shared = shared }
x.enter("Megacity") ; x.type("loot me Goran") ; x.type("loot list") ; x.type("loot take pistol") ; x.type("loot from ground")
local x2 = client{ shared = shared, own = x.own } ; x2.enter("Megacity")
check(x2.st("head"):find("Only my list", 1, true) ~= nil and x2.st("take"):find("pistol", 1, true) ~= nil and x2.st("fromrow"):find("ground", 1, true) ~= nil, "kept over a reload")
y.enter("Megacity") ; y.type("loot me Keyser") ; check(y.st("head"):find("\tNothing\t", 1, true) ~= nil, "another character has its own")
check(y.st("others"):find("^Goran\t1 area\tcopy") ~= nil, "and sees the first one's to copy")
y.type("loot copy goran") ; check(y.st("take"):find("pistol", 1, true) ~= nil, "copied")
y.type("loot take bag") ; check(not x.st("take"):find("bag", 1, true), "a copy, not the same list")
y.type("loot undo") ; check(y.st("head"):find("\tNothing\t", 1, true) ~= nil, "undone")
y.type("loot area default") ; y.enter("Unknown") ; check(y.type("loot all"):find("no area name", 1, true) ~= nil and y.st("note") ~= "", "no area: the default rule")
y.on["map.room"]('{ "num": ' .. y.n .. ', "area": "The Docks" }') ; check(y.st("head"):find("^The Docks") ~= nil, "the map names it")
y.type("loot default all") ; y.kill() ; y.pass(5) ; check(y.sent() == "look at corpse|get all from corpse", "the default rule")
check(y.type("loot"):find("The Docks: everything (the default)", 1, true) ~= nil, "'loot' says what counts here")
check(y.type("loot what"):find("loot take <word>", 1, true) ~= nil, "anything else is the help")

-- 12. 3S Compendium is told what a kill left, taken or not (0.3.0)
do
  local v = client()
  local function told()
    local out = {}
    for _, e in ipairs(v.emitted) do if e[1] == "loot.seen" then
      local d, n = decode(e[2]), {}
      for _, it in ipairs(d.items) do n[#n + 1] = it.name end
      table.sort(n) ; out[#out + 1] = d.mob .. ": " .. table.concat(n, ", ")
    end end
    v.emitted = {} ; return table.concat(out, " | ")
  end
  v.enter("Megacity", MOB) ; v.kill() ; v.pass(9) ; check(told() == "", "told: nothing where it does not look")
  v.type("loot list") ; v.enter("Megacity", MOB) ; v.kill{ COINS, PISTOL, BAG } ; v.pass(9) ; local t = told()
  check(t == "Wiremouth: " .. COINS .. ", " .. PISTOL .. ", " .. BAG, "told: from the corpse, what is left there too: " .. t)
  v.enter("Megacity", MOB) ; v.kill{} ; v.pass(9) ; check(told() == "Wiremouth: ", "told: a kill that left nothing is one looked at")
  v.type("loot now") ; v.pass(9) ; check(told() == "", "told: the same corpse once")
  v.type("loot from ground") ; v.on_power = "bury corpse" ; v.type("loot power bury corpse")
  v.enter("Megacity", MOB) ; v.kill{ PISTOL, BAG } ; v.pass(9) ; t = told()
  check(t == "Wiremouth: " .. PISTOL .. ", " .. BAG, "told: off the ground, not what lay there or walks there: " .. t)
  v.kill{ PISTOL } ; v.pass(9) ; t = told() ; check(t == "Wiremouth: " .. PISTOL, "told: the next kill, not what the first left: " .. t)
  v.kill{ PISTOL } ; v.death("Somebody") ; v.pass(9) ; t = told() ; check(t == "", "told: two deaths and the ground - whose is whose? " .. t)
end

print(pass .. " passed, " .. fail .. " failed")
os.exit(fail == 0 and 0 or 1)
