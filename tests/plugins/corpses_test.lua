-- Harness for 3s-corpses. The counts are the plugin's real input and are taken from Biffen's
-- capture of 19 Dec 2026 (gmcp-fields-Biffen-20261219-062926.md): coffin 5 of 5, 17 corpses
-- on him, a quarin raised, then 12 + 4 and 4 + 12. The commands and the order are Joakim's
-- (15-19 Dec 2026), and so is every line of game text here: they are his pastes of that
-- morning. Silence alone is not "full" - 0.1.0 thought so and called him full at 19%
-- encumbered, with the count merely late.
--
--   lua5.4 corpses_test.lua    (from anywhere; tests/plugins/run.sh runs them all, as CI does)

local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGIN = HERE .. "../../src/Scrye.App/plugins/3s-corpses/main.lua"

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
local printed, gmcp_hooks, aliases, state, panel, timers, next_id, sent, emitted, event_hooks, store, triggers
local clock = 1000000
local real_time = os.time
os.time = function(t) if t then return real_time(t) end return clock end

local function fresh_client()
  printed, gmcp_hooks, aliases = {}, {}, {}
  sent, emitted, event_hooks = {}, {}, {}
  triggers = {}
  store = store or {}
  state, panel, timers, next_id = {}, nil, {}, 0
  clock = 1000000
  scrye = {
    id = "3s-corpses",
    api = HOST_API,          -- nil for the suite: a host older than the drawn widgets
    tape = (function() TAPES = TAPES or {} ; TAPES[#TAPES + 1] = {} ; return #TAPES end)(),
    print = function(x) printed[#printed + 1] = tostring(x) end,
    json = { decode = decode, encode = function(t) local b = {} ; for k, v in pairs(t) do b[#b + 1] = '"' .. k .. '": "' .. tostring(v) .. '"' end ; return "{ " .. table.concat(b, ", ") .. " }" end },
    -- every message a hook is handed goes on this client's tape, for the drawn-panel replay at the end
    onGmcp = function(pkg, fn)
      local tape = TAPES[#TAPES]
      gmcp_hooks[#gmcp_hooks + 1] = { pkg = pkg, fn = function(j)
        local last = tape[#tape]
        if not (last and last[1] == pkg and last[2] == j) then tape[#tape + 1] = { pkg, j } end
        return fn(j)
      end }
    end,
    addAlias = function(a) aliases[#aliases + 1] = a end,
    addPanel = function(pn) panel = pn end,
    setState = function(k, v) state[k] = v ; if DUMP_SEEN and #tostring(v) >= #(DUMP_SEEN[k] or "") then DUMP_SEEN[k] = tostring(v) end end,
    getState = function(k) return state[k] end,
    after = function(d, fn) next_id = next_id + 1; timers[next_id] = { at = clock + d, fn = fn }; return next_id end,
    every = function() return 0 end,
    cancel = function(id) timers[id] = nil end,
    send = function(c) sent[#sent + 1] = c end,
    addTrigger = function(t) triggers[#triggers + 1] = t end,
    store = { get = function(k) return store[k] end, set = function(k, v) store[k] = v end },
    json_unused = nil,
    on = function(ev, fn) event_hooks[#event_hooks + 1] = { ev = ev, fn = fn } end,
    emit = function(ev, data) emitted[#emitted + 1] = ev end,
  }
end

local function gmcp(pkg, json)
  for _, h in ipairs(gmcp_hooks) do if h.pkg == pkg then h.fn(json) end end
end
-- timers fire when the test's clock has reached them, in the order they fall due
local function fire_timers()
  for _ = 1, 50 do
    local best
    for id, t in pairs(timers) do
      if t.at <= clock and (not best or t.at < timers[best].at or (t.at == timers[best].at and id < best)) then best = id end
    end
    if not best then return end
    local t = timers[best] ; timers[best] = nil ; t.fn()
  end
end
local function advance(secs) for _ = 1, secs do clock = clock + 1 ; fire_timers() end end
local function st(k) return tostring(state["plugin.3s-corpses." .. k] or "") end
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

-- ---- what the game sends ----
local function vitals(coffin, max, enc)
  gmcp("Char.Vitals", string.format('{ "maxsp": 1050, "sp": 1050, "qp_required": 805, "maxhp": 1532, "coffin_max": %d, "enc": %d, "qp": 906, "hp": 1532, "coffin": %d, "guild": "necromancer" }', max, enc, coffin))
end
local UNDEAD      = '{ "full": 1, "familiar_name": "Bert", "follower_state": "none", "corpses": 17, "guild": "necromancer", "familiar_kind": "black raven" }'
local UNRAISED    = '{ "guild": "necromancer", "follower_state": "unraised" }'
local RAISED      = '{ "follower_hp_pct": 100, "follower_state": "raised", "follower_corpses": 0, "follower_kind": "quarin", "follower_name": "A quarin", "guild": "necromancer" }'
local DEATH       = '{ "corpse": 1, "killer": "Biffen", "npc": 1, "name": "a volatile organism {easy}" }'
local function undead(me, follower)
  gmcp("Guild.Undead", follower and string.format('{ "corpses": %d, "guild": "necromancer", "follower_corpses": %d }', me, follower)
                                 or string.format('{ "guild": "necromancer", "corpses": %d }', me))
end
local function reagents(ginseng, goldenrod)
  gmcp("Guild.State", string.format('{ "guild": "necromancer", "death_favor": 685, "reagents": { "black_pearl": 2000, "pine_needle": 2000, "mandrake": 1945, "bloodmoss": 0, "nightshade": 1998, "goldenrod": %d, "ginseng": %d, "spider_web": 1996 } }', goldenrod, ginseng))
end
local function bot_kill() for _, h in ipairs(event_hooks) do if h.ev == "corpse.kill" then h.fn("{}", "3s-farmer") end end end
local function alias(text)
  for _, a in ipairs(aliases) do
    local arg = text:match("^corpses%s+(.*)$")
    if text == "corpses" or arg then a.run(arg) end
  end
end
local function sent_is(...) return table.concat(sent, "|") == table.concat({ ... }, "|") end
local function ev_is(...) return table.concat(emitted, "|") == table.concat({ ... }, "|") end
local function reset() sent, emitted = {}, {} end
local function fresh() store = {} ; fresh_client() ; dofile(PLUGIN) end
local function was_sent() return table.concat(sent, "|") end
local BUSY, DONE = "corpse.busy", "corpse.done"

-- the plugin's regexes, and the same thing as a Lua pattern for this harness
local LUA_OF = {
  ["^You prepare the corpse with a mixture of"] = "^You prepare the corpse with a mixture of",
  ["corpse of .+: Taken\\."] = "corpse of .+: Taken%.",
  ["^You cannot carry that much"] = "^You cannot carry that much",
  ["^The .+ takes corpse"] = "^The .+ takes corpse",
  ["^The .+ cannot carry that much"] = "^The .+ cannot carry that much",
  ["^Undead follower can't carry that much more"] = "^Undead follower can't carry that much more",
  ["^You pick up (.*corpse of.*)"] = "^You pick up (.*corpse of.*)",
}
local function line(text)
  for _, t in ipairs(triggers) do
    local lp = LUA_OF[t.pattern]
    if lp and text:find(lp) then t.run(text:match(lp)) end
  end
end
-- the lines, as pasted
local PREP       = "You prepare the corpse with a mixture of ginseng and goldenrod silk."
local TAKEN      = "~(----*) a preserved, corroded corpse of Huge glutton: Taken."
local CANT_CARRY = "You cannot carry that much."
local F_TAKES    = "The quarin takes corpse"
local F_CANT     = "The quarin cannot carry that much."
local WRAP_FRESH = "You pick up The glowing, freshly slain corpse of Wiremouth and wrap it up into the coffin's protective hold!"
local WRAP_PACK  = "You pick up ~(----*) a preserved, corroded corpse of Blob-like"
local W = "wrap ground keep"

-- 1. nothing known yet
fresh()
check(at(st("status"), "waiting for Char.Vitals") and at(st("status"), "only a necromancer"), "empty: waits, and says whom it works for")
check(panel ~= nil and panel.title == "Corpses" and #panel.tabs == 2, "the panel has Status and Settings")
check(st("min") == "10" and st("onoff") == "on", "defaults: on, 10 on you before the follower gets any")
do
  local n = 0
  for _, t in ipairs(triggers) do if LUA_OF[t.pattern] then n = n + 1 end end
  check(#triggers == 7 and n == 7, "seven triggers, with the patterns this harness knows")
end
bot_kill()
check(#sent == 0 and ev_is(BUSY, DONE), "not a necromancer: a bot is answered at once and nothing is sent")

-- 2. the coffin has room: wrapped from the ground, nothing unwrapped to make room
reset()
gmcp("Guild.Undead", UNDEAD); vitals(3, 5, 34)
check(at(st("status"), "Next corpse") and at(st("status"), "wrap it into the coffin") and at(line_of(st("status"), "Coffin"), "@{success}3@{}"), "coffin 3 of 5: the next corpse is wrapped")
check(at(line_of(st("status"), "On you"), "17") and at(line_of(st("status"), "Follower"), "none") and at(line_of(st("status"), "Load"), "34"), "the counts")
gmcp("Room.Death", DEATH); bot_kill()
check(sent_is(W) and ev_is(BUSY), "'wrap ground keep' - not a bare wrap, which takes a corpse you carry - and the bot is told to hold")
check(at(st("status"), "Working"), "the panel says it is at work")
line(WRAP_FRESH)
check(ev_is(BUSY, DONE) and at(st("status"), "wrapped into the coffin") and sent_is(W), "the wrap line: done, though 17 corpses are on you")
advance(10)
check(sent_is(W) and ev_is(BUSY, DONE), "the timeout of a step that worked does nothing")
-- the coffin count alone confirms it too
reset(); vitals(3, 5, 34); bot_kill(); vitals(4, 5, 34)
check(sent_is(W) and ev_is(BUSY, DONE), "no line, the coffin count rose: done")
-- a wrap line naming a PRESERVED corpse (one left lying earlier): the kill's own corpse is still there
reset(); bot_kill(); line(WRAP_PACK)
check(sent_is(W, "preserve corpse") and ev_is(BUSY), "it took a preserved one: the fresh corpse goes on to be preserved, the bot still held")
line(PREP); line(TAKEN)
check(sent_is(W, "preserve corpse", "get corpse") and ev_is(BUSY, DONE) and at(st("status"), "the coffin took a preserved corpse that was lying here"), "and is picked up")
-- a wrap that does not take leaves the corpse alone
reset(); vitals(2, 5, 30); bot_kill(); advance(5)
check(sent_is(W) and ev_is(BUSY, DONE), "no line and no count: the bot is released, nothing else is sent")
-- a kill that left no corpse is not worked at all
reset()
gmcp("Room.Death", '{ "corpse": 0, "killer": "Biffen", "npc": 1, "name": "a wisp" }'); bot_kill()
check(#sent == 0 and ev_is(BUSY, DONE), "Room.Death said no corpse: nothing is sent")
clock = clock + 60; bot_kill()
check(sent_is(W), "an old Room.Death says nothing about this kill")
line(WRAP_FRESH)

-- 3. the coffin is full, under the minimum on you: preserved, and you pick it up
fresh(); reset()
gmcp("Guild.Undead", UNDEAD); undead(4); vitals(5, 5, 21)
check(at(st("status"), "preserve it and carry it") and at(st("status"), "under 10 on you") and at(line_of(st("status"), "Coffin"), "full"), "coffin full, 4 on you: preserved and kept")
line(PREP); line(TAKEN); line(CANT_CARRY); line(F_TAKES)
check(#sent == 0 and #emitted == 0, "the game's lines with no corpse in hand do nothing")
bot_kill()
check(sent_is("preserve corpse"), "preserve first")
line(PREP)
check(sent_is("preserve corpse", "get corpse"), "'You prepare the corpse...': the pick-up goes out on the line")
advance(2)
check(sent_is("preserve corpse", "get corpse"), "and is not sent again when the two seconds are up")
line(TAKEN)
check(ev_is(BUSY, DONE) and at(st("status"), "preserved and carried") and not at(st("status"), "not confirmed"), "'...: Taken.': confirmed at once")
-- without the preserve line the pick-up goes after two seconds; a count confirms as well as a line
reset(); bot_kill(); advance(1)
check(sent_is("preserve corpse"), "(one second: not yet)")
advance(1)
check(sent_is("preserve corpse", "get corpse"), "no line: the pick-up two seconds later")
undead(5)
check(ev_is(BUSY, DONE), "the count on you rose: done")
reset(); bot_kill(); line(PREP); vitals(5, 5, 22)
check(ev_is(BUSY, DONE), "encumbrance rose: that is the corpse in your hands")
undead(6)
reset(); bot_kill(); line(PREP); undead(6); vitals(5, 5, 22)
check(ev_is(BUSY), "the same counts again are not the step working")
line("coins (1600): Taken.")
check(ev_is(BUSY), "'coins (1600): Taken.' is not the corpse")
line(TAKEN)

-- 4. silence is not a refusal (the bug of 0.1.0): 19% encumbered and no answer is a late answer
reset(); vitals(5, 5, 19)
bot_kill(); line(PREP); advance(5)
check(sent_is("preserve corpse", "get corpse") and ev_is(BUSY, DONE), "19% encumbered, no answer: nothing is absorbed (" .. was_sent() .. ")")
check(not at(line_of(st("status"), "On you"), "counts as full") and at(st("status"), "not confirmed yet") and at(st("status"), "19% encumbered, not full"), "and you do not count as full")
reset(); vitals(5, 5, 89); bot_kill(); line(PREP); advance(5)
check(sent_is("preserve corpse", "get corpse") and not at(line_of(st("status"), "On you"), "counts as full"), "89% and silence: still not full")
-- silence at 90% or more is the weight limit
reset(); vitals(5, 5, 90); bot_kill(); line(PREP); advance(5)
check(sent_is("preserve corpse", "get corpse", "absorb") and ev_is(BUSY, DONE) and at(line_of(st("status"), "On you"), "counts as full"), "90% and silence: absorbed, and you count as full")
alias("corpses reset")

-- 5. "You cannot carry that much." - the refusal in words, whatever the encumbrance reads
reset(); vitals(5, 5, 55)
bot_kill(); line(PREP); line(CANT_CARRY)
check(sent_is("preserve corpse", "get corpse", "absorb") and ev_is(BUSY, DONE), "refused at 55% with no follower: absorbed where it lies, at once (" .. was_sent() .. ")")
check(at(line_of(st("status"), "On you"), "counts as full") and at(st("status"), "you cannot carry that much at 55% encumbered")
      and at(st("status"), "@{warning}absorb it@{}") and at(st("status"), "you cannot carry another"), "you count as full; the next is absorbed outright")
reset(); bot_kill()
check(sent_is("absorb") and ev_is(BUSY, DONE), "full: straight to absorb - no reagents spent on a corpse nobody can lift")
-- the load drops: carrying again
undead(3)
check(at(st("status"), "preserve it and carry it") and not at(line_of(st("status"), "On you"), "counts as full"), "fewer corpses on you: no longer full")
-- or ten minutes pass, or 'corpses reset'
reset(); bot_kill(); line(PREP); line(CANT_CARRY)
check(at(line_of(st("status"), "On you"), "counts as full"), "full again")
clock = clock + 601; vitals(5, 5, 55)
check(not at(line_of(st("status"), "On you"), "counts as full"), "ten minutes on, it is tried again")
bot_kill(); line(PREP); line(CANT_CARRY)
alias("corpses reset")
check(not at(line_of(st("status"), "On you"), "counts as full") and said("nobody counts as full"), "'corpses reset' forgets it at once")

-- 6. at the minimum with a follower raised: the follower picks it up off the ground itself
fresh(); reset()
gmcp("Guild.Undead", UNDEAD); vitals(5, 5, 21)
gmcp("Guild.Undead", UNRAISED); undead(16)
check(at(st("status"), "preserve it and carry it") and at(st("status"), "no follower raised") and at(line_of(st("status"), "Follower"), "not raised"), "16 on you, the follower not raised: kept")
gmcp("Guild.Undead", RAISED)
check(at(st("status"), "preserve it for the follower to take") and at(st("status"), "10 or more on you") and at(line_of(st("status"), "Follower"), "A quarin"), "a raised follower gets the next one")
bot_kill(); line(PREP)
check(sent_is("preserve corpse", "=get corpse") and ev_is(BUSY), "'=get corpse': the follower takes it from the ground - it never passes through your hands (" .. was_sent() .. ")")
line(F_TAKES); line("Ok.")
check(ev_is(BUSY, DONE) and at(st("status"), "taken by the follower") and sent_is("preserve corpse", "=get corpse"), "'The quarin takes corpse': done")
-- the follower's count confirms it as well as its line
reset(); bot_kill(); line(PREP); undead(16, 1)
check(ev_is(BUSY, DONE), "the follower's count rose: done")
check(at(st("summary"), "you 16") and at(st("summary"), "follower 1") and at(st("summary"), "next: give"), "summary (" .. st("summary") .. ")")
-- exactly at the minimum the follower starts getting them; one under, it does not
undead(10, 1)
check(at(st("status"), "for the follower to take"), "10 on you with a minimum of 10: the follower's turn")
undead(9, 1)
check(at(st("status"), "preserve it and carry it") and at(st("status"), "under 10 on you"), "9 on you: still yours")
undead(12, 1)

-- 7. "The quarin cannot carry that much.": the follower is full on the spot, and YOU take the corpse
reset(); bot_kill(); line(PREP); line(F_CANT)
check(sent_is("preserve corpse", "=get corpse", "get corpse") and ev_is(BUSY), "the follower refused: you pick it up instead (" .. was_sent() .. ")")
line(TAKEN)
check(ev_is(BUSY, DONE) and at(line_of(st("status"), "Follower"), "counts as full") and at(st("status"), "the follower cannot carry that much - you take it"), "done; the follower counts as full, on the game's word")
check(at(st("status"), "preserve it and carry it") and at(st("status"), "the follower cannot carry another"), "the next corpse is yours from the start")
reset(); bot_kill(); line(PREP); line(TAKEN)
check(sent_is("preserve corpse", "get corpse") and ev_is(BUSY, DONE), "and the follower is not asked while it counts as full")
-- its count falls (`=drop corpse`): it is asked again
undead(12, 0)
check(at(st("status"), "for the follower to take") and not at(line_of(st("status"), "Follower"), "counts as full"), "its count fell: it gets the next one")
-- the refusal said by hand, outside any job, tells the plugin the same
line(F_CANT)
check(at(line_of(st("status"), "Follower"), "counts as full"), "'=get corpse' by hand, refused: the follower counts as full")
alias("corpses reset")
line("Undead follower can't carry that much more.")
check(at(line_of(st("status"), "Follower"), "counts as full"), "so does a refused 'give corpse to undead' by hand")
alias("corpses reset")

-- 8. you are full, the follower is not: the follower takes it - the case a hand-over through
--    your own hands could never serve
reset(); undead(4, 0)
bot_kill(); line(PREP); line(CANT_CARRY)
check(sent_is("preserve corpse", "get corpse", "=get corpse") and ev_is(BUSY), "you cannot carry it: the follower is asked, nothing absorbed (" .. was_sent() .. ")")
line(F_TAKES)
check(ev_is(BUSY, DONE) and at(st("status"), "taken by the follower") and at(line_of(st("status"), "On you"), "counts as full"), "taken; you count as full")
check(at(st("status"), "for the follower to take") and at(st("status"), "you cannot carry another"), "while you are full the follower gets them all, minimum or not")
reset(); bot_kill(); line(PREP)
check(sent_is("preserve corpse", "=get corpse"), "straight to the follower")
-- and when it too refuses, with nobody left: absorbed
line(F_CANT)
check(sent_is("preserve corpse", "=get corpse", "absorb") and ev_is(BUSY, DONE), "neither can carry it: absorbed (" .. was_sent() .. ")")
check(at(st("status"), "@{warning}absorb it@{}") and at(st("status"), "neither you nor the follower can carry another"), "and the next is absorbed outright")
reset(); bot_kill()
check(sent_is("absorb") and ev_is(BUSY, DONE), "no reagents spent, no waiting")
alias("corpses reset")
-- refused by both the other way round: the follower first, then you
reset(); undead(12, 0); bot_kill(); line(PREP); line(F_CANT); line(CANT_CARRY)
check(sent_is("preserve corpse", "=get corpse", "get corpse", "absorb") and ev_is(BUSY, DONE), "the follower, then you, then absorbed - each asked once (" .. was_sent() .. ")")
alias("corpses reset")

-- 9. a follower that does not answer at all: you take the corpse; three such, half a minute
--    on with its count unmoved, and it counts as full
reset(); undead(12, 4)
bot_kill(); line(PREP); advance(4)
check(sent_is("preserve corpse", "=get corpse", "get corpse") and ev_is(BUSY), "no answer from the follower: you pick it up")
line(TAKEN)
check(ev_is(BUSY, DONE) and not at(line_of(st("status"), "Follower"), "counts as full") and at(st("status"), "for the follower to take"), "one silence is not 'full': it is asked again next time")
bot_kill(); line(PREP); advance(4); line(TAKEN)
bot_kill(); line(PREP); advance(4); line(TAKEN)
check(not at(line_of(st("status"), "Follower"), "counts as full"), "three silences in a few seconds: not yet")
advance(25); vitals(5, 5, 22)
check(at(line_of(st("status"), "Follower"), "counts as full"), "half a minute on and still 4 on it: the follower counts as full")
alias("corpses reset")
-- an answer in between wipes the silences
bot_kill(); line(PREP); advance(4); line(TAKEN)
bot_kill(); line(PREP); advance(4); line(TAKEN)
bot_kill(); line(PREP); line(F_TAKES)
bot_kill(); line(PREP); advance(4); line(TAKEN)
advance(40); vitals(5, 5, 23)
check(not at(line_of(st("status"), "Follower"), "counts as full"), "a take that was answered wipes the silences before it")

-- 10. preserving uses ginseng and goldenrod: with either gone, the corpse is absorbed
reagents(1925, 1999)
check(at(st("status"), "for the follower to take"), "both reagents in stock: preserved as ever")
reagents(0, 1999)
check(at(st("status"), "@{warning}absorb it@{}") and at(st("status"), "no ginseng to preserve with"), "no ginseng: absorbed, and the panel says why")
reset(); bot_kill()
check(sent_is("absorb") and ev_is(BUSY, DONE), "and it is, with no preserve tried")
reagents(5, 0)
check(at(st("status"), "no goldenrod to preserve with"), "no goldenrod: the same")
vitals(4, 5, 19)
check(at(st("status"), "wrap it into the coffin"), "the coffin needs no reagents")
reset(); bot_kill(); line(WRAP_PACK)
check(sent_is(W, "absorb") and ev_is(BUSY, DONE), "a wrap that took a preserved one, no goldenrod: the fresh corpse is absorbed")
vitals(5, 5, 19); reagents(5, 3)
check(at(st("status"), "for the follower to take"), "restocked: preserved again")

-- 10b. topping up: under the minimum, the follower gives corpses back (Joakim, 19 Dec 2026:
--      "say I have 30 on me and absorb so I go under 30, the follower would give me corpses")
local function gives() local n = 0 ; for _, c in ipairs(sent) do if c == "=give corpse" then n = n + 1 end end ; return n end
fresh(); reset()
check(st("topup") == "on", "topping up is on unless switched off")
gmcp("Guild.Undead", UNDEAD); gmcp("Guild.Undead", RAISED); vitals(5, 5, 30)
alias("corpses min 30"); undead(30, 12); advance(3)
check(gives() == 0, "30 on you with a minimum of 30: nothing is asked for")
undead(27, 12)                                      -- three absorbed
advance(1)
check(gives() == 1, "three under: the first corpse is asked of the follower")
advance(5)
check(gives() == 3 and sent_is("=give corpse", "=give corpse", "=give corpse"), "one a second, and no more than the three you are short (" .. was_sent() .. ")")
check(at(line_of(st("status"), "Topping up"), "3 asked of the follower") and at(line_of(st("status"), "Topping up"), "to reach 30"), "the panel says so")
undead(30, 9); advance(5)
check(gives() == 3 and not at(st("status"), "Topping up"), "they arrived: 30 on you, nothing more is asked")
-- the follower has fewer than you are short: it gives what it has, and stops
reset(); undead(20, 2); advance(8)
check(gives() == 2, "ten short, two on the follower: two are asked for (" .. gives() .. ")")
undead(22, 0); advance(8)
check(gives() == 2, "the follower is empty: nothing more")
-- corpses asked for that never show are written off after 20 s, tried once more, then left
-- alone until a count moves
reset(); undead(22, 5); advance(6)
check(gives() == 5, "(five asked for)")
advance(25)
check(gives() == 10, "none showed in twenty seconds: asked again, once (" .. gives() .. ")")
advance(60)
check(gives() == 10 and at(line_of(st("status"), "Topping up"), "did not arrive"), "still none: it stops asking, and the panel says why")
undead(23, 4); advance(6)
check(gives() > 10, "a count moved: it asks again")
-- while a corpse is being worked nothing is asked of the follower; afterwards it goes on
undead(30, 9); advance(3); reset()
undead(26, 9)                                       -- four short...
bot_kill(); line(PREP)                              -- ...and a kill in the same breath
check(sent_is("preserve corpse", "get corpse"), "under the minimum the kill's own corpse is kept by you")
advance(3)
check(gives() == 0, "and nothing is asked of the follower while a corpse is being worked")
line(TAKEN); undead(27, 9)
advance(8)
check(gives() == 3, "afterwards the topping up goes on, for the three still missing (" .. gives() .. ")")
undead(30, 6); advance(3)
-- "You cannot carry that much." to a corpse being handed back: you are full, the asking stops
reset(); undead(28, 5); advance(1)
check(gives() == 1, "(asked)")
line(CANT_CARRY); advance(10)
check(gives() == 1 and at(line_of(st("status"), "On you"), "counts as full"), "you cannot carry it: you count as full and no more are asked for")
alias("corpses reset"); advance(5)
-- off
undead(30, 3); reset()
alias("corpses topup off")
check(st("topup") == "off" and store["topup"] == "0" and said("no longer tops you up"), "'corpses topup off'")
undead(20, 3); advance(10)
check(gives() == 0, "off: nothing is asked for, however short you are")
for _, t in ipairs(panel.tabs) do if t.title == "Settings" then
  for _, w in ipairs(t.widgets) do if w.type == "buttonrow" then
    for _, b in ipairs(w.buttons) do if b.text == "Top up on" then b.action() end end
  end end
end end
advance(3)
check(st("topup") == "on" and gives() >= 1, "the 'Top up on' button switches it back, and it starts")
-- no follower raised: nothing to ask
fresh(); reset()
gmcp("Guild.Undead", UNDEAD); vitals(5, 5, 30); alias("corpses min 30"); undead(5); advance(10)
check(gives() == 0, "no follower raised: nothing is asked for")

-- 11. two kills before the first corpse is done: one after the other
fresh(); reset()
gmcp("Guild.Undead", UNDEAD); undead(2); vitals(5, 5, 20)
bot_kill(); bot_kill(); line(PREP)
check(sent_is("preserve corpse", "get corpse") and ev_is(BUSY, BUSY) and at(st("status"), "+1 waiting"), "the second waits its turn, its bot held too")
line(TAKEN)
check(sent_is("preserve corpse", "get corpse", "preserve corpse") and ev_is(BUSY, BUSY, DONE, BUSY), "the first is done, the second starts")
line(PREP); line(TAKEN)
check(emitted[#emitted] == DONE and #sent == 4, "and is done")

-- 12. by hand: nothing is sent on a kill; 'corpses do' runs the rule once and tells no bot
reset()
gmcp("Room.Death", DEATH)
check(#sent == 0 and #emitted == 0, "a kill by hand sends nothing")
alias("corpses do"); line(PREP)
check(sent_is("preserve corpse", "get corpse") and #emitted == 0, "'corpses do' works the corpse, no bot events")
line(TAKEN)
check(said("preserved and carried") and #emitted == 0, "and says what it did")
alias("corpses")
check(said("On you") and said("Next corpse"), "'corpses' prints the page")

-- 13. settings: the minimum, and off
undead(5)
alias("corpses min 3")
check(st("min") == "3" and store["min"] == "3" and said("once you carry 3"), "'corpses min 3' is kept")
gmcp("Guild.Undead", RAISED)
check(at(st("status"), "for the follower to take") and at(st("status"), "3 or more on you"), "5 on you is now past the minimum")
for _, t in ipairs(panel.tabs) do if t.title == "Settings" then
  for _, w in ipairs(t.widgets) do if w.type == "buttonrow" then
    for _, b in ipairs(w.buttons) do if b.text == "+5" then b.action() end end
  end end
end end
check(st("min") == "8" and at(st("status"), "under 8 on you"), "the +5 button moves it")
alias("corpses off")
reset(); bot_kill()
check(#sent == 0 and #emitted == 0 and st("onoff") == "off" and store["on"] == "0", "off: a bot gets no answer and does not wait")
alias("corpses do"); line(PREP); line(TAKEN)
check(sent_is("preserve corpse", "get corpse"), "off: by hand still works")
fresh_client(); dofile(PLUGIN)
check(st("min") == "8" and st("onoff") == "off", "restart: the settings are still there")

-- 14. another guild's undead package is not a necromancer's
fresh()
gmcp("Guild.Undead", UNDEAD); vitals(5, 5, 20)
gmcp("Guild.State", '{ "guild": "druid", "will": 563 }')
check(at(st("status"), "only a necromancer") and not at(st("status"), "On you"), "after a gswap nothing is offered")
reset(); bot_kill()
check(#sent == 0 and ev_is(BUSY, DONE), "and nothing is sent")
alias("corpses do")
check(#sent == 0 and said("only a necromancer"), "'corpses do' says why not")
gmcp("Guild.Undead", '{ "guild": "necromancer", "corpses": 3 }')
check(at(line_of(st("status"), "On you"), "3"), "back as a necromancer")

-- ============================================================
-- THE DRAWN PANEL (plugin API 1.26, 21 Dec 2026). Everything above ran as an older host (no
-- scrye.api): the text pages, as they always were. Here the fullest run of messages the
-- suite fed (taped by the client above) is played again to the plugin loaded on a 1.26 host.
do
  local PRE = "plugin.3s-corpses."
  local function walk(pn, f) for ti, t in ipairs(pn.tabs) do for _, w in ipairs(t.widgets) do f(w, t, ti) end end end
  local function count(pn, kind) local n = 0 ; walk(pn, function(w) if w.type == kind then n = n + 1 end end) ; return n end
  local function lines(v) local t = {} ; for l in (tostring(v or "") .. "\n"):gmatch("([^\n]*)\n") do if l ~= "" then t[#t + 1] = l end end ; return t end
  local function has_line(key, text)
    for _, l in ipairs(lines(state[PRE .. key])) do if l == text then return true end end
    return false
  end
  local function shown(key) return (tostring(state[PRE .. key] or ""):gsub("\t", " | "):gsub("\n", " // ")) end

  -- the older host, as the suite left it
  local old_tabs, old_text, drawn_keys = #panel.tabs, count(panel, "text"), 0
  for k in pairs(state) do if k:find(PRE .. "r.", 1, true) or k:find(PRE .. "m.", 1, true) then drawn_keys = drawn_keys + 1 end end
  check(old_text >= 1 and count(panel, "entries") == 0 and count(panel, "meters") == 0 and drawn_keys == 0,
        "drawn: an older host keeps the text panel and no drawn row is written (" .. old_text .. " text, " .. drawn_keys .. " keys)")

  local best = {}
  for _, t in ipairs(TAPES) do if #t > #best then best = t end end
  local function replay(api)
    HOST_API = api
    fresh_client() ; dofile(PLUGIN)
    for _, m in ipairs(best) do for _, h in ipairs(gmcp_hooks) do if h.pkg == m[1] then h.fn(m[2]) end end end
    if fire_timers then fire_timers() end
  end
  replay(nil)
  local text = {}
  for k, v in pairs(state) do text[k] = v end
  replay("1.26")

  check(#panel.tabs == old_tabs, "drawn: the same tabs (" .. #panel.tabs .. "/" .. old_tabs .. ")")
  local stray = 0
  for k, v in pairs(text) do if state[k] ~= v then stray = stray + 1 end end
  check(stray == 0 and #best > 0, "drawn: every text page reads exactly as it does on an older host (" .. stray .. " differ)")
  if os.getenv("DRAWN") then for k, v in pairs(state) do if k:find(PRE .. "r.", 1, true) or k:find(PRE .. "m.", 1, true) then print(k, shown(k:sub(#PRE + 1))) end end end
  check(count(panel, "entries") == 2 and count(panel, "meters") == 1 and count(panel, "text") == 0 and count(panel, "buttonrow") >= 4,
        "drawn: the status page is a heading, a meter and a list; every button is still there")
  check(has_line("m.status", "Coffin\t5\t5\t5 / 5  full\twarning\t"), "drawn: the coffin is a meter, amber when full (" .. shown("m.status") .. ")")
  check(has_line("r.head", "Coffin 5/5\tyou 12 · follower 4 · next: give"), "drawn: the summary is the heading (" .. shown("r.head") .. ")")
  check(has_line("r.status", "Follower\t4@{dim}   on A quarin@{}"), "drawn: the follower is a row (" .. shown("r.status") .. ")")
  check(tostring(state[PRE .. "r.status"] or ""):find("Coffin", 1, true) == nil, "drawn: the coffin is not also a row (" .. shown("r.status") .. ")")
  HOST_API = nil
end

print(string.format("corpses_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
