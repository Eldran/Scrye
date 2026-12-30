-- 3S Loot -- picks up what a kill leaves, by rules per area and per character (Joakim,
-- 30 Dec 2026: "different looting options depending on which area and which character").
--
-- WHAT IT GOES BY. 3Scapes sends Room.Contents when you walk into a room and at no other
-- time (every list but the login one carries "entry": 1; 175 lists to 175 rooms in Duffman's
-- capture of 16 Dec 2026). So GMCP says who died (Room.Death) and what lay in the room when
-- you came, and never what a kill left. That is read from the game's own text:
--
--   > look at corpse                                   > look at corpse
--   This is the dead body of Wiremouth.                That is not here or it is uninteresting. (corpse?)
--   ...
--   It looks heavy.                                    > get all from corpse
--   	It contains:                                     coins (1275): Taken.
--   A really large pile of gold coins.                 A scrappy looking pistol: Ok.
--   A scrappy looking pistol.
--   >                                                  > get pistol from corpse
--                                                      Ok.
--   > get bag
--   bag: Taken.
--
-- (Joakim's pastes, 30 Dec 2026, made with an alias of his, 'la' - a plugin's commands go
-- straight to the game, past aliases; an empty corpse has no "It contains:".) A room ends in
--       There are two obvious exits: west, east
--   Bag of dried worm protein.
--   A battle-hardened einherjer {2}.
--   >
-- so after a guild power has removed the corpse and its things lie on the ground, one `look`
-- and the list of what was there before tell what fell. Things and creatures are not told
-- apart in the text: a name GMCP has listed as a monster or player, and one that could not
-- be picked up, is not tried.
--
-- THE PARTY. `members` lists it (Joakim, 30 Dec 2026):
--    Name        Guild       [  HP/ MAX] [  SP/ MAX] GLV LVL +XP% Role I
--   *Goran       Viking      [8832/9310] [4885/  84] 321 150   0% Norm
--                      Seid: [14777/14815] Vig: [13582/13585]
-- It is read when the party setting goes on, when a kill in the room is by somebody it does not
-- know, and again when what it knows is old; one you type yourself is read too. What the '*'
-- marks is not known, so it names you only when you are the whole party.
--
-- THE COFFIN (0.2.0, Joakim, 30 Dec 2026: every guild has one). With the setting on, the corpse
-- is wrapped after the guild power, and its things then lie on the ground:
--   "You pick up The sliced up, freshly slain corpse of Hirdmadr and wrap it" / "up into the
--        coffin's protective hold!"          wrapped
--   "There are no corpses here to wrap!"     the power has taken it
-- Anything else, or a full coffin (Char.Vitals coffin / coffin_max), and the corpse is still
-- there to be looted. A corpse 3S Corpses has dealt with (`corpse.done`, did = anything but
-- "skip") is not touched at all: what it held is on the ground, and 'look at corpse' could find
-- one that is being carried.
--
-- COINS IN A PARTY go by `divvy`, which shares them out (Joakim, 30 Dec 2026). In Goran's log of
-- 27 Dec it takes them off the ground, after his rite has buried the corpse:
--   [PARTY] Divvy of 1244 coins called by Goran.
--   Your share is 1244 coins.
-- Whether it reaches coins still in a corpse is not known: with a guild power set it is sent
-- after the power, without one it is tried once and 'get coins' takes over if it does not.
--
-- ORDER. From the corpse: loot, then the guild power. From the ground: the power, then loot.
-- Auto looks at the corpse and does whichever fits. A bot (3S Farmer, 3S Chaos Sea) lets
-- 3S Corpses go first, then emits `loot.kill`; the answer is `loot.busy` at once and
-- `loot.done` at the end, and the bot waits. Its `corpse.kill`, sent at the killing blow with
-- "loot": 1, is how a kill is known to be a bot's and not taken up here a second time.

local P = "plugin." .. scrye.id .. "."
local MINE = scrye.store
local BOOK = scrye.shared                 -- per MUD: every character's rules, for 'loot copy'

local START_DELAY = 0.5       -- after a kill by hand: several may fall at once, and guild powers of your own go
local ANSWER = 3              -- seconds the game is given to answer a command
local WRAP = "wrap ground keep"      -- from the ground only, nothing unwrapped to make room (as 3S Corpses)
local QUIET = 0.75            -- this long without a line ends an answer that has no clear end
local FALL_WAIT = 1.5         -- after the guild power, before the first look at the ground
local JOB_MAX = 14            -- the whole of one corpse; the bots give up at 15
local SEEN_CAP = 40           -- different things remembered per area
local HELPERS_DEFAULT = { "hirdmadr" }

-- --------------------------------------------------------------- small things
local function S(x) return x == nil and "" or tostring(x) end
local function esc(s) return (S(s):gsub("@", "@@")) end
local function flat(s) return (S(s):gsub("[\t\r\n]", " ")) end
local function trim(s) return (S(s):gsub("^%s+", ""):gsub("%s+$", "")) end
local function now() return os.time() end
local function note(s) scrye.print("@{#D9A441,bold}[loot]@{} " .. s) end
local function decode(s)
  if s == nil or s == "" then return nil end
  local ok, t = pcall(scrye.json.decode, s)
  return ok and type(t) == "table" and t or nil
end
local function plural(n, w) return n .. " " .. w .. (n == 1 and "" or "s") end

-- "A scrappy looking pistol." and "a scrappy looking pistol" are one thing
local function key_of(name)
  local k = trim(name):lower():gsub("%.$", "")
  return (k:gsub("^the ", ""):gsub("^an? ", ""))
end
local function is_coins(name) return key_of(name):find("coins?$") ~= nil end
local function is_corpse(name)
  local k = key_of(name)
  return k:find("%f[%a]corpse%f[%A]") ~= nil or k:find("%f[%a]remains of ") ~= nil
end
-- a line of a list: the name and how many ("A rune covered axe {2}.")
local function listed(line)
  local n = trim(line):gsub("%.$", "")
  local name, count = n:match("^(.-)%s*{(%d+)}$")
  if name then return name, tonumber(count) end
  return n, 1
end
-- The words the game may know a thing by, the likeliest first: what comes before "of", "with"
-- and the like ("Bag of dried worm protein" is a bag), then the last word, then the first.
local function words_of(name)
  if is_coins(name) then return { "coins" } end
  local k = key_of(name):gsub("%b[]", " "):gsub("%b{}", " "):gsub("%b()", " "):gsub('"', " ")
  local head = k
  for _, w in ipairs({ " of ", " with ", " from ", " for ", " in ", " on ", " that ", " painted ", " named ", " labeled ", " labelled " }) do
    local i = head:find(w, 1, true)
    if i and i > 1 then head = head:sub(1, i - 1) end
  end
  head = head:match("^([^,]+)") or head
  local out, had = {}, {}
  local function add(w)
    w = S(w):gsub("^[^%w]+", ""):gsub("[^%w]+$", "")
    if w ~= "" and not had[w] and #out < 3 then had[w] = true ; out[#out + 1] = w end
  end
  add(head:match("(%S+)%s*$")) ; add(k:match("(%S+)%s*$")) ; add(k:match("^%s*(%S+)"))
  return out
end

-- --------------------------------------------------------------- settings, this character's
local function flag(k, default)
  local v = MINE.get(k)
  if v == nil or v == "" then return default end
  return v ~= "0"
end
local SET = {
  on = flag("on", true), divvy = flag("divvy", true), coffin = flag("coffin", false), party = flag("party", false), hide = flag("hide", true),
  from = MINE.get("from") or "auto",       -- auto | corpse | ground
  power = MINE.get("power") or "",         -- the guild power, "" for none
  me = MINE.get("me") or "",
}
if SET.from ~= "corpse" and SET.from ~= "ground" then SET.from = "auto" end
local function strings(t)
  local out = {}
  for _, x in ipairs(type(t) == "table" and t or {}) do if type(x) == "string" and x ~= "" then out[#out + 1] = x end end
  return out
end
local HELPERS = MINE.get("helpers") and strings(decode(MINE.get("helpers"))) or { table.unpack(HELPERS_DEFAULT) }
local PARTY = strings(decode(MINE.get("partynames")))

local MODES = { all = "Everything", list = "Only my list", none = "Nothing" }
local MODE_COLOUR = { all = "success", list = "info", none = "dim" }
-- rules: { mode = the default's, every = { words }, coins = bool, areas = { [area] = { mode, take } } }
local function clean_rules(t)
  t = type(t) == "table" and t or {}
  local r = { mode = MODES[t.mode] and t.mode or "none", every = strings(t.every), coins = t.coins ~= false, areas = {} }
  for area, a in pairs(type(t.areas) == "table" and t.areas or {}) do
    if type(a) == "table" then r.areas[S(area)] = { mode = MODES[a.mode] and a.mode or nil, take = strings(a.take) } end
  end
  return r
end
local RULES = clean_rules(decode(MINE.get("rules")))
local UNDO = nil

local function publish_rules()
  if not BOOK or SET.me == "" then return end
  local all = decode(BOOK.get("rules")) or {}
  all[SET.me] = RULES
  BOOK.set("rules", scrye.json.encode(all))
end
local function save_rules()
  MINE.set("rules", scrye.json.encode(RULES))
  publish_rules()
end

local SEEN = decode(MINE.get("seen")) or {}     -- area -> key -> { name, n = seen, t = taken }
local seen_dirty = false

-- --------------------------------------------------------------- where you are
local HERE = { num = nil, area = nil, name = "" }
local BEFORE = {}             -- what lay in the room: key -> count (creatures too, as printed)
local CREATURE = {}           -- keys GMCP has listed as a monster or player this session
local ARRIVED = {}            -- who has walked in while you stood there ("Stabby arrives, following Goran.")
local STUCK = {}              -- keys that could not be picked up from the ground this session
local UNREAD = 0              -- deaths in this room whose leavings have not been looked at
local OTHERS = {}             -- the players here when you walked in, without you
local fight_at = 0            -- the last moment Char.Combat named an opponent
local merc = ""
local job, queue, pending = nil, {}, {}
local bot_at = 0              -- a bot's killing blow whose Room.Death has not come yet
local LOG = {}                -- the Log tab, newest first: { who, area, what, at }; this session's
local LOG_CAP = 100
local draw, finish

local function rule_here()
  local a = HERE.area and RULES.areas[HERE.area]
  if a and a.mode then return a.mode, a end
  return RULES.mode, a
end
-- the word on a list that takes this here, and whose list it is: "area", "everywhere"
local function listed_by(name)
  local k = key_of(name)
  local a = HERE.area and RULES.areas[HERE.area]
  for _, w in ipairs(a and a.take or {}) do if k:find(w, 1, true) then return w, "area" end end
  for _, w in ipairs(RULES.every) do if k:find(w, 1, true) then return w, "everywhere" end end
end
-- is this on the list for here?
local function wanted(name)
  if is_coins(name) then return RULES.coins end
  return listed_by(name) ~= nil
end
local function saw(name, n, taken)
  if is_corpse(name) then return end
  local area = HERE.area or "(no area)"
  local t = SEEN[area]
  if type(t) ~= "table" then t = {} ; SEEN[area] = t end
  local k = is_coins(name) and "coins" or key_of(name)
  if type(t[k]) ~= "table" then
    local kinds = 0
    for _ in pairs(t) do kinds = kinds + 1 end
    if kinds >= SEEN_CAP then return end
    t[k] = { name = k == "coins" and "Coins" or trim(name):gsub("%.$", ""), n = 0, t = 0 }
  end
  t[k].n = (tonumber(t[k].n) or 0) + n
  t[k].t = (tonumber(t[k].t) or 0) + taken
  seen_dirty = true
end
local function log(who, what)
  table.insert(LOG, 1, { who = who, area = HERE.area or "", what = what, at = os.date("%H:%M") })
  while #LOG > LOG_CAP do table.remove(LOG) end
end

-- --------------------------------------------------------------- one corpse
-- job = { mob, bot, manual, mode, t0, got = {names}, left, ask = the command being answered }
local function stop_timer() if job and job.timer then pcall(scrye.cancel, job.timer) ; job.timer = nil end end
local function wait(secs, fn)
  stop_timer()
  local mine = job
  mine.timer = scrye.after(secs, function() if job == mine then mine.timer = nil ; fn() end end)
end
-- send a command and hand every line that follows to `on_line`, which returns true for a line
-- that is part of the answer and may be hidden; `on_quiet` runs when no line has come for
-- ANSWER seconds
-- the last things sent and what came back, for 'loot trace'
local TRACE = {}
local function trace(s)
  TRACE[#TRACE + 1] = os.date("%H:%M:%S") .. "  " .. S(s)
  if #TRACE > 160 then table.remove(TRACE, 1) end
end
local function ask(cmd, on_line, on_quiet)
  job.ask = { line = on_line, quiet = on_quiet }
  trace("> " .. cmd)
  scrye.send(cmd)
  wait(ANSWER, function() job.ask = nil ; trace("  (no answer)") ; on_quiet() end)
end
local function answered(fn) job.ask = nil ; stop_timer() ; return fn() end
local NOT_HERE = "^That is not here or it is uninteresting"
local FULL = "^You cannot carry that much"
-- "There is no amulet here." (Goran's log, 27 Dec) and the refusals of a thing that stays put
local function refused(line)
  return line:find(NOT_HERE) or line:find("^There is no .+ here") or line:find("^You cannot ") or line:find("^You can't ") or line:find("^You can not ")
end

local function power(next_step)
  if SET.power == "" or job.powered then return next_step() end
  job.powered = true
  trace("> " .. SET.power)
  scrye.send(SET.power)
  return next_step()
end

local COFFIN = { n = nil, max = nil, told = false }
local function coffin_full() return COFFIN.n ~= nil and (COFFIN.max or 0) > 0 and COFFIN.n >= COFFIN.max end
local function coffin_on() return SET.coffin and not coffin_full() end
-- the guild power, then the coffin: next_step(gone), gone = nothing is left to loot from
local function put_away(next_step)
  return power(function()
    if not SET.coffin then return next_step(false) end
    if coffin_full() then
      if not COFFIN.told then COFFIN.told = true ; note("the coffin is full - corpses are left where they lie") end
      return next_step(false)
    end
    local function wrap()
      ask(WRAP, function(line)
        if line:find("^There are no corpses here to wrap") then answered(function() return next_step(true) end)
        elseif line:find("^You pick up .*corpse") or line:find("coffin's protective hold", 1, true) then
          -- a preserved one that lay here from before: the kill's own is still there
          local other = line:find("a preserved,", 1, true) ~= nil
          answered(function() return next_step(not other) end)
        end
        return false
      end, function() return next_step(false) end)
    end
    if SET.power ~= "" then return wait(0.5, wrap) end
    return wrap()
  end)
end

-- for the log, short: "Coins", "scrappy looking pistol", two of a kind as "2 x"
-- 3S Compendium is told what a kill left, taken or not (0.3.0), once for each kill and only when
-- it is certain whose it was: a corpse says so itself, the ground only after a single death.
local function tell(mob, list)
  if S(mob) == "" then return end
  local items = {}
  for _, it in ipairs(list) do items[#items + 1] = { name = it.name, n = it.n } end
  scrye.emit("loot.seen", scrye.json.encode({ mob = mob, items = items }))
end
local function took(name)
  name = is_coins(name) and "Coins" or name:lower():find("^coins? %(") and name or trim(name):gsub("%.$", ""):gsub("^[Aa]n? ", ""):gsub("^[Tt]he ", "")
  for _, g in ipairs(job.got) do if g.name == name then g.n = g.n + 1 ; return end end
  job.got[#job.got + 1] = { name = name, n = 1 }
end

-- pick things up one at a time: list = { { name, n } }, tail = " from corpse" or ""
local function pick_up(list, tail, done)
  local i, word, left = 1, 1, list[1] and list[1].n or 0
  local step
  local function next_item() i = i + 1 ; word = 1 ; left = list[i] and list[i].n or 0 ; return step() end
  local function failed()
    local it = list[i]
    if word < #it.words then word = word + 1 ; return step() end
    -- not a thing, or one that stays put: left alone after the second kill it was tried at
    if tail == "" and not is_coins(it.name) then
      local k = key_of(it.name)
      STUCK[k] = (STUCK[k] or 0) + 1
    end
    job.missed = (job.missed or 0) + 1
    return next_item()
  end
  step = function()
    if now() - job.t0 > JOB_MAX - ANSWER then return done() end
    local it = list[i]
    if not it then return done() end
    it.words = it.words or words_of(it.name)
    if #it.words == 0 then return next_item() end
    ask("get " .. it.words[word] .. tail, function(line)
      if line:find("^Ok%.") or line:find(": Taken%.") or line:find(": Ok%.") then
        it.took = (it.took or 0) + 1
        took(it.name)
        saw(it.name, 0, 1)
        -- "Ok." names nothing: 3S Compendium, which reads "<thing>: Taken.", is told
        if line:find("^Ok%.") and not is_coins(it.name) then
          scrye.emit("loot.took", scrye.json.encode({ name = it.name, mob = job.mob }))
        end
        left = left - 1
        answered(function() if left > 0 then return step() end return next_item() end)
      elseif line:find(FULL) then
        job.full = true
        answered(done)
      elseif refused(line) then answered(failed) end
      return false
    end, failed)
  end
  return step()
end

-- everything out of the corpse in one go
local function get_all(done, absent)
  local any = false
  local function over() job.ask = nil ; return done() end
  ask("get all from corpse", function(line)
    local what = line:match("^(.+): Taken%.") or line:match("^(.+): Ok%.")
    if what then
      any = true
      took(what)
      saw(what:gsub("^coins? %b()", "coins"), job.looked and 0 or 1, 1)
      wait(QUIET, over)
    elseif line:find(FULL) then any = true ; job.full = true ; wait(QUIET, over)
    elseif not any and line:find(NOT_HERE) then answered(absent) end
    return false
  end, done)
end

-- Coins, when you are in a party: `divvy`. `then_get` = the tails to fall back on with 'get coins'
-- when it is not answered. Any divvy will do - another member may have been quicker.
local party_now               -- party_now(fn): fn(true) when `members` lists a party
local DIVVY = { corpse = nil }     -- does it reach into a corpse? found out once a session
local function share(coins, tails, done)
  local amount
  ask("divvy", function(line)
    local n = line:match("^%[PARTY%] Divvy of (%d+) coins?")
    if n then
      amount = n
      wait(QUIET, function() job.ask = nil ; job.shared = true ; took("coins (" .. n .. " shared)") ; saw("coins", 0, 1)
        scrye.emit("loot.took", scrye.json.encode({ name = "coins (" .. n .. ")", mob = job.mob })) ; return done() end)
    elseif amount and line:find("^Your share is ") then
      local mine = line:match("^Your share is (%d+)")
      answered(function()
        job.shared = true
        took("coins (" .. S(mine or "?") .. " of " .. amount .. " shared)")
        saw("coins", 0, 1)
        scrye.emit("loot.took", scrye.json.encode({ name = "coins (" .. amount .. ")", mob = job.mob }))
        return done()
      end)
    end
    return false
  end, function()
    local i = 0
    local function fall_back()
      i = i + 1
      if job.shared or coins.took or not tails[i] then return done() end
      coins.words = nil
      return pick_up({ coins }, tails[i], fall_back)
    end
    return fall_back()
  end)
end
-- the list without its coins, and the coins
local function split(list)
  local rest, coins = {}, nil
  for _, it in ipairs(list) do if is_coins(it.name) then coins = { name = it.name, n = 1, k = it.k } else rest[#rest + 1] = it end end
  return rest, coins
end

-- what is in the corpse: found({ { name, n } }) or absent()
local function look_in(found, absent)
  local body, inside, things, part, whose = false, false, {}, "", nil
  local function over() return found(things, whose) end
  ask("look at corpse", function(line, raw)
    -- the prompt, with the next text run into it: "> You hit Einherjer 1 time ..."
    if body and raw:find("^>%s*%S") then answered(over) ; return false end
    if not body and line:find(NOT_HERE) then answered(absent) ; return true end
    if not body then
      if not (line:find("^This is the dead body of") or line:find("^It contains:")) then return false end
      body = true
      whose = line:match("^This is the dead body of (.+)%.$")
      wait(QUIET, function() job.ask = nil ; over() end)
    end
    if line == "" then
      -- the end - unless the description itself has an empty line in it, before its weight
      if raw == ">" or inside or body == "weighed" then answered(over) end
      return raw ~= ">"
    end
    wait(QUIET, function() job.ask = nil ; over() end)
    if line:find("^It contains:") then inside = true
    elseif inside then
      part = part ~= "" and (part .. " " .. line) or line
      if part:find("%.$") then
        local name, n = listed(part)
        things[#things + 1] = { name = name, n = n }
        part = ""
      end
    elseif line:find("^It looks ") then body = "weighed" end
    return true
  end, absent)
end

-- what lies in the room now: found({ key -> { name, n } }), or found(nil) when nothing answered
local function look_round(found)
  local on, inside, there, part, exits_go_on = false, false, {}, "", false
  local function over() return found(there) end
  ask("look", function(line, raw)
    if not on then
      -- the map stands far to the right, over the room's name
      if raw:find("^%s+%S") and #(raw:match("^%s+")) >= 50 or (HERE.name ~= "" and line:sub(1, #HERE.name) == HERE.name) then on = true
      elseif not line:find("obvious exit") then return false end
      on = true
    end
    if inside and line == "" then answered(over) ; return raw ~= ">" end
    if inside and raw:find("^>%s*%S") then answered(over) ; return false end      -- the prompt, run into
    wait(QUIET, function() job.ask = nil ; if inside then over() else found(nil) end end)
    if line:find("obvious exit") then inside = true ; exits_go_on = line:find(",$") ~= nil
    elseif exits_go_on then exits_go_on = line:find(",$") ~= nil      -- a long list of exits wraps
    elseif inside then
      part = part ~= "" and (part .. " " .. line) or line
      if part:find("%.$") then
        local name, n = listed(part)
        local k = key_of(name)
        if there[k] then there[k].n = there[k].n + n else there[k] = { name = name, n = n } end
        part = ""
      end
    end
    return true
  end, function() found(nil) end)
end

-- not a thing, as far as can be told: listed as a creature, tagged like one ("{Offensive}"),
-- somebody's guard, your mercenary, or seen to walk in
local function creature(k)
  if k:find("^you ") or k:find("^your ") or k:find(" arrives?[,. ]") or k:find(" arrives?$") then return true end
  if CREATURE[k] or k:find("{%a") or k:find(" in service to ", 1, true) or k:find("under the control of ", 1, true)
     or (merc ~= "" and k:sub(1, #merc) == merc) then return true end
  for who in pairs(ARRIVED) do if k:sub(1, #who) == who then return true end end
  return false
end

-- off the ground: what lies there now and did not when you came
local function from_ground(done)
  local function try(again)
    look_round(function(there)
      if not there then
        if again then return wait(1, function() try(false) end) end
        job.why = "the look at the room was not answered"
        return done()
      end
      local fell, corpse, certain = {}, false, {}
      for k, it in pairs(there) do
        local more = it.n - (BEFORE[k] or 0)
        if is_corpse(it.name) then corpse = corpse or more > 0
        -- a pile of coins on a pile of coins has the same name: coins are there or they are not
        elseif is_coins(it.name) then
          fell[#fell + 1] = { name = it.name, n = 1, k = k }
          if more > 0 then certain[#certain + 1] = fell[#fell] end      -- or it may have lain there
        elseif more > 0 and (STUCK[k] or 0) < 2 and not creature(k) then
          fell[#fell + 1] = { name = it.name, n = more, k = k }
          certain[#certain + 1] = fell[#fell]
        end
      end
      if #fell == 0 and corpse and again then return wait(2, function() try(false) end) end
      if #fell == 0 and corpse then job.why = "the corpse is still there" end
      if UNREAD == 1 and not corpse then tell(job.mob, certain) end
      if not corpse then UNREAD = 0 end
      -- what is there now is known from here on, so the next kill is not charged with it
      BEFORE = {}
      for k, it in pairs(there) do BEFORE[k] = it.n end
      table.sort(fell, function(a, b)
        local p, q = is_coins(a.name), is_coins(b.name)
        if p ~= q then return p end                          -- the coins first
        return a.k < b.k
      end)
      local list = {}
      for _, it in ipairs(fell) do
        saw(it.name, it.n, 0)
        if job.mode == "all" or wanted(it.name) then list[#list + 1] = it end
      end
      job.left = #fell - #list
      local function over()
        for _, it in ipairs(list) do
          BEFORE[it.k] = is_coins(it.name) and job.shared and 0 or math.max(0, (BEFORE[it.k] or 0) - (it.took or 0))
        end
        return done()
      end
      local rest, coins = split(list)
      if not coins then return pick_up(list, "", over) end
      return party_now(function(party)
        if not party then return pick_up(list, "", over) end
        -- the coins first: nothing else may use up the time, and somebody else may be quicker
        return share(coins, { "" }, function() return pick_up(rest, "", over) end)
      end)
    end)
  end
  return try(true)
end

local run
run = function()
  local mode = job.mode
  if job.handled then                       -- 3S Corpses had it: only the ground is left
    if mode == "none" then return finish() end
    return from_ground(finish)
  end
  if mode == "none" and not job.manual then return put_away(function() return finish() end) end
  if job.from == "ground" then
    return put_away(function()
      if SET.power ~= "" and not SET.coffin then return wait(FALL_WAIT, function() from_ground(finish) end) end
      return from_ground(finish)
    end)
  end
  -- the coffin goes before the looting: what it takes leaves its things on the ground
  if job.from == "auto" and coffin_on() and not job.put_away then
    job.put_away = true
    return put_away(function(gone)
      if gone then return from_ground(finish) end
      return run()
    end)
  end
  local function no_corpse()
    if job.from == "auto" then return from_ground(finish) end
    job.why = "no corpse here"
    return finish()
  end
  local function then_power()
    if job.put_away then return finish() end
    return put_away(function() return finish() end)
  end
  -- straight to it when everything goes and the corpse is where you said it is
  if job.from == "corpse" and mode == "all" and not SET.divvy then return get_all(then_power, no_corpse) end
  return look_in(function(things, whose)
    job.looked = true
    if UNREAD > 0 then
      UNREAD = UNREAD - 1
      if whose or #queue == 0 then tell(whose or job.mob, things) end
    end
    local list = {}
    for _, it in ipairs(things) do
      saw(it.name, it.n, 0)
      if mode == "all" or wanted(it.name) then list[#list + 1] = it end
    end
    job.left = #things - #list
    if #list == 0 then return then_power() end
    local function plain()
      if #list == #things then return get_all(then_power, no_corpse) end
      return pick_up(list, " from corpse", then_power)
    end
    local rest, coins = split(list)
    local removes = not job.put_away and (SET.power ~= "" or coffin_on())     -- the corpse will go
    if not coins or (not removes and DIVVY.corpse == false) then return plain() end
    return party_now(function(party)
      if not party then return plain() end
      return pick_up(rest, " from corpse", function()
        if job.full then return then_power() end
        if removes then
          return put_away(function() return wait(FALL_WAIT, function() share(coins, { "", " from corpse" }, finish) end) end)
        end
        return share(coins, { " from corpse" }, function()
          if DIVVY.corpse == nil and not job.shared and coins.took then
            DIVVY.corpse = false
            note("'divvy' does not reach the coins in a corpse - they are picked up as before. With a guild power that removes the corpse, set it under Settings and they are shared.")
          end
          return finish()
        end)
      end)
    end)
  end, no_corpse)
end

local function start(k)
  local mode = rule_here()
  if k.manual and mode == "none" then mode = "all" end      -- 'loot now' was asked for in so many words
  job = { mob = k.mob, bot = k.bot, manual = k.manual, mode = mode, from = SET.from, handled = k.handled, t0 = now(), got = {} }
  if k.no_corpse and job.from ~= "ground" then job.from = "ground" end
  if job.bot then scrye.emit("loot.busy", "{}") end
  trace("# " .. (k.mob ~= "" and k.mob or "corpse") .. " - " .. (HERE.area or "no area") .. ", " .. mode .. ", " .. job.from .. (job.handled and ", 3S Corpses: " .. job.handled or "") .. (SET.coffin and ", coffin " .. S(COFFIN.n) .. "/" .. S(COFFIN.max) or ""))
  local mine = job
  scrye.after(JOB_MAX, function() if job == mine then job.why = "took too long" ; finish() end end)
  run()
  draw()
end

finish = function()
  local j = job
  if not j then return end
  trace("= " .. (#j.got > 0 and "took " .. #j.got .. " kind(s)" or "nothing taken") .. (j.left and j.left > 0 and ", left " .. j.left or "") .. (j.why and ", " .. j.why or ""))
  stop_timer()
  job = nil
  local who = j.mob ~= "" and j.mob or "the corpse"
  if #j.got > 0 then
    local what = {}
    for _, g in ipairs(j.got) do what[#what + 1] = (g.n > 1 and g.n .. " x " or "") .. g.name end
    log(who, table.concat(what, ", "))
  elseif j.manual or j.missed or j.full then log(who, "nothing taken" .. (j.why and " - " .. j.why or "")) end
  if j.full then note("you cannot carry any more - the rest of " .. esc(who) .. " was left") end
  if j.manual and #j.got == 0 then note("nothing taken" .. (j.why and " - " .. j.why or "")) end
  if j.bot then scrye.emit("loot.done", "{}") end
  if #queue > 0 then start(table.remove(queue, 1)) end
  draw()
end

local function take_up(k)
  if job then
    queue[#queue + 1] = k
    if k.bot then scrye.emit("loot.busy", "{}") end
    return
  end
  start(k)
end

-- you walked: what was left is left
local VISIT = 0               -- one up for every room walked into
local function moved()
  VISIT = VISIT + 1
  UNREAD = 0
  for _, p in ipairs(pending) do pcall(scrye.cancel, p.timer) end
  pending = {}
  local waits = job and job.bot
  for _, k in ipairs(queue) do waits = waits or k.bot end
  queue = {}
  if job then trace("= left the room") ; stop_timer() ; job = nil end
  if waits then scrye.emit("loot.done", "{}") end
end

-- --------------------------------------------------------------- whose kill
local function in_list(list, name)
  name = S(name):lower()
  for _, w in ipairs(list) do if name:find(w, 1, true) then return true end end
  return false
end
-- MEM: the party as `members` gave it last: list = names, at = when; read = one under way
local MEM = { list = {}, at = 0, read = nil }
local MEMBERS_FRESH, MEMBERS_AGAIN = 300, 60    -- trusted this long; an unknown name asks again after this
local function member(name)
  -- a whole word anywhere in it: "Jarl of Ein, Walker hinn Hersir af Sigurdsson"
  local words = " " .. S(name):lower():gsub("[^%w'%-]+", " ") .. " "
  for _, m in ipairs(MEM.list) do if words:find(" " .. m:lower() .. " ", 1, true) then return true end end
  return in_list(PARTY, name)
end
-- the kill of a party member, or of somebody's pet where only members are
local function party_kill(killer)
  if S(killer) ~= "" and member(killer) then return true end
  for _, o in ipairs(OTHERS) do if not member(o) then return false end end
  return #OTHERS > 0
end
local function counts(killer)
  local k = S(killer):lower()
  if k ~= "" and ((SET.me ~= "" and k == SET.me:lower()) or (merc ~= "" and k == merc) or in_list(HELPERS, k)) then return true end
  -- nobody else came in with you to: a kill in your own fight is yours, whatever name it is under
  return #OTHERS == 0 and now() - fight_at <= 10
end

local MERC_SAID = nil         -- what 3S Mercenary answered, asked by us or by a bot
scrye.on("merc.buried", function(data)
  local d = decode(data)
  local why = d and S(d.why) or ""
  MERC_SAID = why == "" and "sent" or why
  trace("merc bury: " .. MERC_SAID)
end)
local HANDLED = nil           -- what 3S Corpses did with the bot's latest kill, nil when nothing
local function nothing_to_do() return rule_here() == "none" and SET.power == "" and not SET.coffin end
local blow = nil              -- "You dealt the killing blow to X." { mob, at }: the Room.Death with it names you
local function set_me(name, how)
  name = trim(name)
  if name == "" or name == SET.me or #name > 30 or name:find("[%c%s@{}]") then return end
  SET.me = name
  MINE.set("me", name)
  publish_rules()
  note("your character is " .. esc(name) .. (how and " (" .. how .. ")" or ""))
  draw()
end

-- the `members` list, ours or one you typed. Returns true for a line of it, and "end" for the
-- prompt after it
local function members_done()
  local r = MEM.read
  if not r then return end
  if r.timer then pcall(scrye.cancel, r.timer) end
  MEM.read = nil
  MEM.at, MEM.list = now(), r.got
  if #r.got == 1 then set_me(r.got[1], "you are the whole party") end
  for _, fn in ipairs(r.after) do fn() end
  draw()
end
local function members_wait(secs)
  local r = MEM.read
  if r.timer then pcall(scrye.cancel, r.timer) end
  r.timer = scrye.after(secs, function() if MEM.read == r then r.timer = nil ; members_done() end end)
end
local function members_line(raw)
  local r = MEM.read
  if raw:find("^[>%s]*Name%s+Guild%s+%[") then
    if not r then r = { got = {}, after = {}, typed = true } ; MEM.read = r end
    r.on = true
    members_wait(QUIET)
    return true
  end
  if not (r and r.on) then return false end
  if raw:find("^%s*>?%s*$") then members_done() ; return "end" end
  local name = raw:match("^[* ](%a[%w'%-]*)%s+.-%[%s*%-?%d+/")
  if name then r.got[#r.got + 1] = name end
  members_wait(QUIET)
  return true
end
local function read_members(after)
  if MEM.read then MEM.read.after[#MEM.read.after + 1] = after ; return end
  MEM.read = { got = {}, after = { after } }
  members_wait(ANSWER)
  scrye.send("members")
end

party_now = function(fn)
  if not SET.divvy then return fn(false) end
  if MEM.at > 0 and now() - MEM.at <= MEMBERS_FRESH then return fn(#MEM.list > 0) end
  local mine = job
  read_members(function() if job == mine then return fn(#MEM.list > 0) end end)
end

scrye.onGmcp("Room.Death", function(json)
  local d = decode(json)
  if not d or tonumber(d.npc) == 0 or d.npc == false then return end
  UNREAD = UNREAD + 1
  local mob = trim(S(d.name):gsub("%b{}", ""):gsub("%b[]", ""))
  if blow and now() - blow.at <= 2 and key_of(blow.mob) == key_of(mob) then set_me(d.killer, "learned from a kill") end
  blow = nil
  if bot_at > 0 and now() - bot_at <= 2 then bot_at = 0 ; return end   -- the bot asks when it is time
  if not SET.on or (nothing_to_do() and merc == "") then return end
  local function go()
    local p = { mob = mob, no_corpse = d.corpse == 0 or d.corpse == false }
    p.timer = scrye.after(START_DELAY, function()
      for i, q in ipairs(pending) do if q == p then table.remove(pending, i) break end end
      -- the mercenary first, also where nothing is picked up; 3S Mercenary knows whether to
      if not p.no_corpse then
        MERC_SAID = nil
        scrye.emit("merc.bury", "{}")
        if merc ~= "" and not MERC_SAID then trace("merc bury: no answer - is 3S Mercenary 1.3.0 or later on?") end
      end
      if not nothing_to_do() then take_up(p) end
    end)
    pending[#pending + 1] = p
  end
  if counts(d.killer) then return go() end
  if not SET.party then return end
  local known, age = party_kill(d.killer), now() - MEM.at
  if known and (age <= MEMBERS_FRESH or in_list(PARTY, S(d.killer))) then return go() end
  if not known and age <= MEMBERS_AGAIN then return end
  local room = VISIT
  read_members(function() if VISIT == room and party_kill(d.killer) then go() end end)
end)
scrye.addTrigger{ pattern = [[^You dealt the killing blow to (.+)\.]], regex = true, run = function(mob)
  blow = { mob = S(mob), at = now() }
end }

-- a bot's killing blow: that kill is the bot's to hand over
scrye.on("corpse.kill", function(data)
  HANDLED = nil
  local d = decode(data)
  if not d or tonumber(d.loot) ~= 1 then return end          -- an older bot never asks for looting
  local p = table.remove(pending)
  if p then pcall(scrye.cancel, p.timer) else bot_at = now() end
end)
scrye.on("loot.kill", function(data)
  if not SET.on then return end                              -- no loot.busy: the bot does not wait
  local d = decode(data) or {}
  local handled = HANDLED
  HANDLED = nil
  if handled and rule_here() == "none" or nothing_to_do() then return end
  take_up{ mob = trim(S(d.mob):gsub("%b{}", ""):gsub("%b[]", "")), bot = true, handled = handled }
end)
scrye.on("corpse.done", function(data)
  local d = decode(data)
  local did = d and S(d.did) or ""
  HANDLED = did ~= "" and did ~= "skip" and did or nil
end)

-- --------------------------------------------------------------- the feeds
scrye.onLine(function(line)
  local came = S(line):match("^[>%s]*(%u.-) arrives?[,. ]")
  if came and #came <= 60 then ARRIVED[key_of(came)] = true end
  local raw = S(line):gsub("%s+$", "")
  local ours = MEM.read and not MEM.read.typed
  local of_members = members_line(raw)
  if of_members == "end" then return end
  if of_members then if ours and SET.hide then return false end return end
  local a = job and job.ask
  if not a then return end
  local text = trim(raw:gsub("^%s*>%s?", ""))
  trace("  " .. raw)
  if a.line(text, raw) and SET.hide then return false end
end)

scrye.onGmcp("Room.Info", function(json)
  local r = decode(json)
  if not r then return end
  if tonumber(r.num) ~= HERE.num then moved() end
  HERE.num = tonumber(r.num)
  HERE.name = S(r.name)
  local area = trim(r.area)
  HERE.area = area ~= "" and area ~= "Unknown" and area or nil
  draw()
end)
-- the map knows areas the server calls Unknown
scrye.on("map.room", function(data)
  local r = decode(data)
  local area = r and trim(r.area) or ""
  if area == "" or area == "Unknown" or tonumber(r.num) ~= HERE.num or area == HERE.area then return end
  HERE.area = area
  draw()
end)

scrye.onGmcp("Room.Contents", function(json)
  local r = decode(json)
  if not r then return end
  if (tonumber(r.page) or 1) <= 1 then
    if tonumber(r.entry) == 1 then moved() end               -- the Sea of Chaos: every room has the one number
    BEFORE, OTHERS, ARRIVED = {}, {}, {}
  end
  for _, it in ipairs(type(r.items) == "table" and r.items or {}) do
    if type(it) == "table" and S(it.name) ~= "" then
      local k, kind = key_of(it.name), S(it.type):lower()
      BEFORE[k] = (BEFORE[k] or 0) + (tonumber(it.count) or 1)
      if kind == "monster" or kind == "player" then CREATURE[k] = true end
      if kind == "player" and not (SET.me ~= "" and k:sub(1, #SET.me) == SET.me:lower()) then OTHERS[#OTHERS + 1] = S(it.name) end
    end
  end
end)
scrye.onGmcp("Char.Combat", function(json)
  local d = decode(json)
  if d and S(d.attacker) ~= "" then fight_at = now() end
end)
scrye.onGmcp("Char.Vitals", function(json)
  local d = decode(json)
  if not d or d.coffin == nil then return end
  local n, max = tonumber(d.coffin), tonumber(d.coffin_max) or COFFIN.max
  if n == COFFIN.n and max == COFFIN.max then return end
  COFFIN.n, COFFIN.max = n, max
  if not coffin_full() then COFFIN.told = false end
  draw()
end)
scrye.onGmcp("Merc.Info", function(json)
  local d = decode(json)
  if d and S(d.merc) ~= "" then merc = S(d.merc):lower() end
end)
-- a line you sent on a channel or in a tell names you, and nobody else can send it
scrye.onGmcp("Comm.Channel.Text", function(json)
  local d = decode(json)
  if d and tonumber(d.outgoing) == 1 then set_me(d.talker) end
end)
scrye.onConnect(function() moved() ; fight_at, bot_at = 0, 0 ; MEM.list, MEM.at, MEM.read = {}, 0, nil ; draw() end)

-- --------------------------------------------------------------- the panel
local function list_text(words, verb)
  local out = {}
  for _, w in ipairs(words) do out[#out + 1] = flat(esc(w)) .. "\t\tx\t" end
  return table.concat(out, "\n")
end
local SWITCHES = {
  { "on", "Looting", "off: sends nothing" },
  { "coins", "Coins with my list", "Everything always does" },
  { "party", "The party's kills", "off: your own" },
  { "coffin", "Wrap into the coffin", "after the power" },
  { "divvy", "Share coins in a party", "divvy" },
  { "hide", "Hide its looking", "look at corpse and look" },
}
local function switch_on(k) if k == "coins" then return RULES.coins end return SET[k] end
local ITEMS = {}              -- the names behind the rows of the Seen list

draw = function()
  local mode, a = rule_here()
  local own = a and a.mode ~= nil
  scrye.setState(P .. "head", flat(esc(HERE.area or "No area name here")) .. "\t"
    .. (not SET.on and "looting is off" or own and "this area's own rule" or "the default rule")
    .. "\t" .. MODES[mode] .. "\t" .. (SET.on and MODE_COLOUR[mode] or "dim"))
  scrye.setState(P .. "note", not HERE.area and "@{dim}The game and the map name no area here, so the default rule counts.@{}" or "")
  scrye.setState(P .. "take", list_text(a and a.take or {}))
  scrye.setState(P .. "take_note", mode == "list" and "click one to remove it" or "used with Only my list")
  scrye.setState(P .. "every", list_text(RULES.every))
  local rows = {}
  ITEMS = {}
  local seen = type(SEEN[HERE.area or "(no area)"]) == "table" and SEEN[HERE.area or "(no area)"] or {}
  local keys = {}
  for k, it in pairs(seen) do if type(it) == "table" then keys[#keys + 1] = k end end
  table.sort(keys, function(x, y)
    local p, q = tonumber(seen[x].n) or 0, tonumber(seen[y].n) or 0
    if p ~= q then return p > q end
    return x < y
  end)
  for _, k in ipairs(keys) do
    ITEMS[#ITEMS + 1] = k
    local yes = wanted(k)
    rows[#rows + 1] = flat(esc(seen[k].name)) .. "\t" .. S(seen[k].n) .. "x, taken " .. S(seen[k].t) .. "\t"
      .. (yes and "on my list" or "+ add") .. "\t" .. (yes and "success" or "info") .. "\t" .. (yes and "" or "info")
  end
  scrye.setState(P .. "seen_note", "click one to add or remove it")
  scrye.setState(P .. "seen", table.concat(rows, "\n"))
  local lines = {}
  for _, e in ipairs(LOG) do
    lines[#lines + 1] = flat(esc(e.who)) .. "\t" .. flat(esc(e.area)) .. "\t" .. e.at
    lines[#lines + 1] = "| " .. flat(esc(e.what))
  end
  scrye.setState(P .. "log", table.concat(lines, "\n"))
  scrye.setState(P .. "log_count", #LOG > 0 and plural(#LOG, "corpse") or "")
  scrye.setState(P .. "log_note", #LOG == 0 and "@{dim}Nothing taken yet since you opened this character.@{}" or "")
  local sw = {}
  for _, s in ipairs(SWITCHES) do
    local v = switch_on(s[1])
    local about = s[3]
    if s[1] == "coffin" and COFFIN.n and COFFIN.max then about = COFFIN.n .. "/" .. COFFIN.max end
    sw[#sw + 1] = s[2] .. "\t" .. about .. "\t" .. (v and "on" or "off") .. "\t" .. (v and "success" or "dim")
  end
  scrye.setState(P .. "switches", table.concat(sw, "\n"))
  scrye.setState(P .. "defrow", "Areas without a rule\t\t" .. MODES[RULES.mode] .. "\t" .. MODE_COLOUR[RULES.mode])
  scrye.setState(P .. "fromrow", "Take from\t" .. (SET.from == "auto" and "corpse, or else ground"
    or SET.from == "corpse" and "before the guild power" or "after the guild power") .. "\t" .. SET.from .. "\tinfo")
  scrye.setState(P .. "power", SET.power)
  local party = {}
  for _, m in ipairs(MEM.list) do party[#party + 1] = flat(esc(m)) .. "\t\tmember\tsuccess" end
  local named = list_text(PARTY)
  if named ~= "" then party[#party + 1] = named end
  scrye.setState(P .. "partylist", table.concat(party, "\n"))
  scrye.setState(P .. "party_note", MEM.at > 0 and (#MEM.list == 0 and "'members' named nobody" or "read " .. os.date("%H:%M", MEM.at))
    or SET.party and "read at the next kill" or "")
  local names = {}
  local all = BOOK and decode(BOOK.get("rules")) or {}
  for who, r in pairs(all) do
    if who ~= SET.me and type(r) == "table" then
      local n = 0
      for _ in pairs(type(r.areas) == "table" and r.areas or {}) do n = n + 1 end
      names[#names + 1] = flat(esc(who)) .. "\t" .. plural(n, "area") .. "\tcopy\tinfo"
    end
  end
  table.sort(names)
  scrye.setState(P .. "others", table.concat(names, "\n"))
  scrye.setState(P .. "me", SET.me)
end

-- --------------------------------------------------------------- changing things
local function area_rule()
  if not HERE.area then note("no area name here - 'loot default all|list|none' and 'loot everywhere <word>' count in such places") return nil end
  RULES.areas[HERE.area] = RULES.areas[HERE.area] or { take = {} }
  return RULES.areas[HERE.area]
end
local function set_mode(m)
  local a = area_rule()
  if not a then return end
  a.mode = m
  if not m and #a.take == 0 then RULES.areas[HERE.area] = nil end
  save_rules() ; draw()
  note(esc(HERE.area) .. ": " .. (m and MODES[m]:lower() or "the default (" .. MODES[RULES.mode]:lower() .. ")"))
  if m == "list" and #a.take + #RULES.every == 0 then
    note("the list is empty - 'loot take <word>', the box, or a click on something under Seen here")
  end
end
local function set_default(m) RULES.mode = m ; save_rules() ; draw() ; note("areas without a rule: " .. MODES[m]:lower()) end
local function edit(list, text, where)
  text = trim(text)
  local drop = text:sub(1, 1) == "-"
  local w = drop and trim(text:sub(2)):lower() or key_of(text)
  if w == "" then return false end
  for i, x in ipairs(list) do
    if x == w then
      if not drop then note("'" .. esc(w) .. "' is already on the list" .. where) return false end
      table.remove(list, i)
      note("'" .. esc(w) .. "' is off the list" .. where)
      return true
    end
  end
  if drop then note("'" .. esc(w) .. "' is not on the list" .. where) return false end
  list[#list + 1] = w
  note("'" .. esc(w) .. "' is on the list" .. where)
  return true
end
local function edit_area(text)
  if trim(text) == "" then return end
  local a = area_rule()
  if a and edit(a.take, text, " for " .. esc(HERE.area)) then save_rules() end
  draw()
end
-- a click under Seen here: on this area's list, or off it
local function toggle(k)
  if k == "coins" then
    RULES.coins = not RULES.coins
    save_rules() ; draw()
    return note("coins are " .. (RULES.coins and "on" or "off") .. " your list, in every area")
  end
  local w, whose = listed_by(k)
  if whose == "area" then return edit_area("-" .. w) end
  if whose == "everywhere" then return note("'" .. esc(w) .. "' on the everywhere list takes it - 'loot everywhere -" .. esc(w) .. "' removes that") end
  if not HERE.area then return note("no area name here - right-click it to take it everywhere") end
  edit_area(k)
  if rule_here() ~= "list" then
    note("  this area is on '" .. MODES[(rule_here())] .. "' now - the list counts when you press '" .. MODES.list .. "'")
  end
end
local function forget(k)
  local t = SEEN[HERE.area or "(no area)"]
  if type(t) ~= "table" or not t[k] then return note("'" .. esc(k) .. "' has not been seen here") end
  t[k] = nil
  seen_dirty = true
  draw()
end
local function edit_every(text) if edit(RULES.every, text, " for everywhere") then save_rules() end ; draw() end
local function edit_names(list, store, text, what)
  if edit(list, text, " of " .. what) then MINE.set(store, scrye.json.encode(list)) end
  draw()
end
local function set_switch(k, v)
  if k == "coins" then RULES.coins = v ; save_rules() else SET[k] = v ; MINE.set(k, v and "1" or "0") end
  if k == "on" and not v then moved() end
  if k == "divvy" then DIVVY.corpse = nil end
  if k == "party" and v then read_members(function() end) end
  draw()
  for _, s in ipairs(SWITCHES) do if s[1] == k then note(s[2]:lower() .. ": " .. (v and "on" or "off")) end end
end
local function set_from(v) SET.from = v ; MINE.set("from", v) ; draw() ; note("takes from: " .. v) end
local function set_power(v)
  v = trim(v)
  if v == "-" then v = "" end
  SET.power = v ; MINE.set("power", v) ; draw()
  note(v == "" and "no guild power is sent" or "guild power: '" .. esc(v) .. "', "
    .. (SET.from == "ground" and "before the looting" or "after the looting"))
end
local function copy_from(who)
  local all = BOOK and decode(BOOK.get("rules")) or {}
  for name, r in pairs(all) do
    if name:lower() == trim(who):lower() and name ~= SET.me then
      UNDO = RULES
      RULES = clean_rules(r)
      save_rules() ; draw()
      return note("the rules are " .. esc(name) .. "'s now - 'loot undo' brings yours back")
    end
  end
  note("no rules by the name of '" .. esc(trim(who)) .. "' - a character's are there once its name is known ('loot me <name>' on it)")
end
local function loot_now()
  if job then return note("busy with a corpse already") end
  start{ mob = "", manual = true }
end

local function help()
  for _, l in ipairs({
    "loot                       the rule here and the lists",
    "loot all | list | none     this area: everything, only my list, nothing",
    "loot area default          this area goes back to the default rule",
    "loot take <word> | -<word> this area's list, parts of names",
    "loot everywhere <word> | -<word>   the list that counts in every area",
    "loot default all|list|none areas without a rule of their own",
    "loot coins on|off          coins with 'only my list'",
    "loot coffin on|off         wrap the corpse, after the guild power",
    "loot divvy on|off          in a party, share coins with 'divvy'",
    "loot from auto|corpse|ground",
    "loot power <command> | -   a guild power for each corpse",
    "loot party on|off, loot party read   the party's kills too",
    "loot party <name> | -<name>   somebody 'members' does not list",
    "loot helper <name> | -<name>   a killer that counts as you (hirdmadr does)",
    "loot now                   the corpse at your feet",
    "loot log [clear]           what was taken; loot forget <name>   off Seen here",
    "loot copy <character>, loot undo",
    "loot trace                 what was sent for the last kills, and the answers",
    "loot on | off, loot hide on|off, loot me <name>" }) do note(l) end
end

local function command(typed)
  local cmd, arg = trim(typed):match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  local low = arg:lower()
  local onoff = low == "on" or low == "off"
  if cmd == "" then
    local mode, a = rule_here()
    note((SET.on and "" or "OFF - ") .. esc(HERE.area or "no area name here") .. ": " .. MODES[mode]:lower()
      .. (a and a.mode and "" or " (the default)"))
    if a and #a.take > 0 then note("  list here: " .. esc(table.concat(a.take, ", "))) end
    if #RULES.every > 0 then note("  everywhere: " .. esc(table.concat(RULES.every, ", "))) end
    note("  takes from: " .. SET.from .. ", guild power: " .. (SET.power ~= "" and "'" .. esc(SET.power) .. "'" or "none")
      .. ", party: " .. (SET.party and "on" or "off") .. ", coins with the list: " .. (RULES.coins and "on" or "off"))
  elseif MODES[cmd] and arg == "" then set_mode(cmd)
  elseif cmd == "area" and low == "default" then set_mode(nil)
  elseif cmd == "take" and arg ~= "" then edit_area(arg)
  elseif cmd == "everywhere" and arg ~= "" then edit_every(arg)
  elseif cmd == "default" and MODES[low] then set_default(low)
  elseif (cmd == "on" or cmd == "off") and arg == "" then set_switch("on", cmd == "on")
  elseif (cmd == "coins" or cmd == "hide" or cmd == "party" or cmd == "divvy" or cmd == "coffin") and onoff then set_switch(cmd, low == "on")
  elseif cmd == "party" and low == "read" then
    read_members(function()
      note(#MEM.list > 0 and "the party: " .. esc(table.concat(MEM.list, ", ")) or "'members' named nobody - are you in a party?")
    end)
  elseif cmd == "party" and arg ~= "" then edit_names(PARTY, "partynames", arg, "the party")
  elseif cmd == "helper" and arg ~= "" then edit_names(HELPERS, "helpers", arg, "your helpers")
  elseif cmd == "from" and (low == "auto" or low == "corpse" or low == "ground") then set_from(low)
  elseif cmd == "power" and arg ~= "" then set_power(arg)
  elseif cmd == "log" then
    if low == "clear" then LOG = {} ; draw() ; return note("the log is empty") end
    if #LOG == 0 then note("nothing taken yet") end
    for i = math.min(20, #LOG), 1, -1 do
      local e = LOG[i]
      note("@{dim}" .. e.at .. "@{}  " .. esc(e.who) .. (e.area ~= "" and "@{dim}, " .. esc(e.area) .. "@{}" or "") .. ": " .. esc(e.what))
    end
  elseif cmd == "trace" then
    if #TRACE == 0 then return note("nothing sent yet") end
    note("the last kills, what was sent (>) and what came back:")
    for _, l in ipairs(TRACE) do scrye.print("@{dim}" .. esc(l) .. "@{}") end
  elseif cmd == "forget" and arg ~= "" then forget(key_of(arg))
  elseif cmd == "now" then loot_now()
  elseif cmd == "me" and arg ~= "" then set_me(arg)
  elseif cmd == "copy" and arg ~= "" then copy_from(arg)
  elseif cmd == "undo" then
    if not UNDO then return note("nothing to undo") end
    RULES, UNDO = UNDO, RULES
    save_rules() ; draw() ; note("your rules are back")
  else help() end
end
scrye.addAlias{ pattern = [[^loot(?:\s+(.*))?$]], regex = true, run = function(arg) command(S(arg)) end }

local function mode_buttons(fn)
  return { type = "buttonrow", buttons = {
    { text = MODES.all, action = function() fn("all") end },
    { text = MODES.list, action = function() fn("list") end },
    { text = MODES.none, action = function() fn("none") end },
  } }
end
scrye.addPanel{
  title = "Loot",
  width = 400,
  accent = "#D9A441",          -- signature: old gold
  tabs = {
    { title = "Here", widgets = {
      { type = "entries", bind = P .. "head" },
      { type = "text", bind = P .. "note" },
      mode_buttons(set_mode),
      { type = "section", text = "My list here", bind = P .. "take_note" },
      { type = "entries", bind = P .. "take", style = "compact", onRowClick = function(_, i)
          local a = HERE.area and RULES.areas[HERE.area]
          if a and a.take[i] then edit_area("-" .. a.take[i]) end
        end },
      { type = "input", text = "Take", bind = P .. "takebox", width = 26, onSubmit = function(t) edit_area(t) ; scrye.setState(P .. "takebox", "") end },
      { type = "section", text = "Seen here", value = P .. "seen", bind = P .. "seen_note" },
      { type = "entries", bind = P .. "seen", style = "compact",
        onRowClick = function(_, i) if ITEMS[i] then toggle(ITEMS[i]) end end,
        onRowMenu = function(_, i)
          local k = ITEMS[i]
          if not k then return end
          if k == "coins" then return { { RULES.coins and "Not on my list" or "On my list", "loot coins " .. (RULES.coins and "off" or "on") } } end
          local w, whose = listed_by(k)
          local menu = {}
          if whose == "area" then menu[1] = { "Not in this area", "loot take -" .. w }
          elseif whose == "everywhere" then menu[1] = { "Not everywhere", "loot everywhere -" .. w }
          else
            if HERE.area then menu[1] = { "Take in this area", "loot take " .. k } end
            menu[#menu + 1] = { "Take everywhere", "loot everywhere " .. k }
          end
          menu[#menu + 1] = { "Off this list until seen again", "loot forget " .. k }
          return menu
        end },
    } },
    { title = "Log", widgets = {
      { type = "section", text = "Taken", bind = P .. "log_count" },
      { type = "text", bind = P .. "log_note" },
      { type = "entries", bind = P .. "log", style = "compact" },
      { type = "button", text = "Clear", action = function() command("log clear") end },
    } },
    { title = "Settings", widgets = {
      { type = "entries", bind = P .. "switches", style = "compact", onRowClick = function(_, i)
          local s = SWITCHES[i]
          if s then set_switch(s[1], not switch_on(s[1])) end
        end },
      { type = "entries", bind = P .. "defrow", style = "compact" },
      mode_buttons(set_default),
      { type = "section", text = "Everywhere list" },
      { type = "entries", bind = P .. "every", style = "compact", onRowClick = function(_, i)
          if RULES.every[i] then edit_every("-" .. RULES.every[i]) end
        end },
      { type = "input", text = "Take", bind = P .. "everybox", width = 26, onSubmit = function(t) edit_every(t) ; scrye.setState(P .. "everybox", "") end },
      { type = "section", text = "The corpse" },
      { type = "entries", bind = P .. "fromrow", style = "compact" },
      { type = "buttonrow", buttons = {
        { text = "Auto", action = function() set_from("auto") end },
        { text = "Corpse", action = function() set_from("corpse") end },
        { text = "Ground", action = function() set_from("ground") end },
      } },
      { type = "input", text = "Guild power", bind = P .. "power", width = 26, onSubmit = function(t) set_power(t) end },
      { type = "section", text = "Party", bind = P .. "party_note" },
      { type = "entries", bind = P .. "partylist", style = "compact", onRowClick = function(_, i)
          local w = PARTY[i - #MEM.list]                      -- the members stand first
          if w then edit_names(PARTY, "partynames", "-" .. w, "the party") end
        end },
      { type = "button", text = "Read the members now", action = function() command("party read") end },
      { type = "input", text = "Also", bind = P .. "partybox", width = 26, onSubmit = function(t) edit_names(PARTY, "partynames", t, "the party") ; scrye.setState(P .. "partybox", "") end },
      { type = "input", text = "Your name", bind = P .. "me", width = 26, onSubmit = function(t) set_me(t) end },
      { type = "section", text = "Copy another character's rules", value = P .. "others" },
      { type = "entries", bind = P .. "others", style = "compact", onRowClick = function(name) copy_from(name) end },
    } },
  },
}

local function save_seen() if seen_dirty then seen_dirty = false ; MINE.set("seen", scrye.json.encode(SEEN)) end end
scrye.every(30, save_seen)
scrye.onDisconnect(function() moved() ; save_seen() end)
draw()
