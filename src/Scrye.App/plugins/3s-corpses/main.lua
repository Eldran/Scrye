-- 3S Corpses -- what to do with the corpse just made: into the coffin, preserved and
-- carried, taken by the undead follower, or absorbed. 3Scapes; it ACTS for a necromancer
-- only (the first guild it knows the commands of), and only when a bot asks it to.
--
-- Designed with Joakim, 15-19 Dec 2026. The rule, in his order:
--   1. the coffin has room      -> `wrap ground keep`: the corpse at your feet, not one you
--      carry (a bare `wrap` took a preserved corpse out of his pack and left the kill's
--      own corpse lying), and nothing unwrapped to make room.
--   2. otherwise `preserve corpse`, which leaves it lying on the ground, and then:
--        under `min` corpses on you (10 unless set)   -> `get corpse`: yours
--        from there on, with a follower raised        -> `=get corpse`: the follower picks
--                                                        it up off the ground itself
--      and each stands in for the other: what the follower cannot carry you pick up, and
--      what you cannot carry the follower takes.
--   3. nobody can carry it      -> `absorb`. A preserved corpse on the ground can still be
--      absorbed, so nothing is lost.
--
-- What is known comes from two places.
--
-- The counts (capture: Biffen, 19 Dec 2026), which decide the plan:
--   Char.Vitals   coffin / coffin_max - every guild; enc, about a point a corpse (34 -> 21
--                 as twelve left his hands). Shown; a fallback, not the rule.
--   Guild.Undead  corpses (on you), follower_corpses (on the follower; the two never
--                 overlap), follower_state none / unraised / raised, follower_name.
--   Guild.State   reagents{}: preserving uses ginseng and goldenrod, so with either at none
--                 the corpse is absorbed. (Read from the preserve line, not seen to fail.)
--
-- The game's own lines (Joakim's pastes, 19 Dec 2026), which say how each step went - at
-- once, where the counts can lag well behind the command:
--   "You prepare the corpse with a mixture of ginseng and goldenrod silk."
--        the preserving has landed: the pick-up goes out on it
--   "~(----*) a preserved, corroded corpse of Huge glutton: Taken."     you picked it up
--   "You cannot carry that much."                                       you could not
--   "The quarin takes corpse"  (then "Ok.")                             the follower took it
--   "The quarin cannot carry that much."                                the follower could not
--   "You pick up ~(----*) a preserved, corroded corpse of Being and wrap it" / "up into
--        the coffin's protective hold!"            the wrap, and which corpse it took
--   "Undead follower can't carry that much more."  a hand-over by `give corpse to undead`
--        refused (the plugin no longer gives, but by hand it still tells it something)
-- A refusal in words makes that carrier FULL on the spot. Silence is not a refusal: 0.1.0
-- read it as one and called Joakim full at 19% encumbered. With no line at all, a pick-up
-- of yours counts as refused only at 90% encumbered or more, and the follower only after
-- three takes in a row went unanswered with its count unchanged half a minute on.
-- Whoever counts as full is tried again once their load is seen to drop, after ten
-- minutes, or on 'corpses reset'.
--
-- History of the hand-over: up to 0.3.5 the corpse went through your hands (`get corpse`,
-- `give corpse to undead`, carried across by the familiar some seconds later). The
-- follower's own `=get` is quicker, answers at once, does not touch your load - and works
-- when you are the one who is full.
--
-- Topping up (Joakim, 19 Dec 2026): the minimum works the other way too. With 30 set and
-- 30 on you, absorbing a few takes you under it - and the follower gives you corpses back
-- (`=give corpse`, one at a time) until you carry the minimum again or it has none left.
-- This one runs whenever it is switched on, bot or no bot: it is his own standing order,
-- not a decision about a corpse. What `=give corpse` prints has not been seen, so it goes
-- by the count on you alone: each corpse asked for is counted as on its way until the
-- count rises; asked-for corpses that never show within TOPUP_WAIT are written off, and
-- after two such rounds it stops asking until a count moves.
--
-- Who asks. A bot that has just killed emits `corpse.kill`; this plugin answers
-- `corpse.busy` at once, works the corpse, and emits `corpse.done` - the bot holds its next
-- step between the two. 3S Farmer and 3S Chaos Sea do this while they are running, and
-- they do it FIRST, before their own looting: the loot stays on the ground when the corpse
-- is dealt with. Played by hand nothing is sent: the panel says what the next corpse would
-- get, and 'corpses do' runs the rule once on the corpse at your feet.

local P = "plugin." .. scrye.id .. "."
local GUILD = "necromancer"

local WRAP = "wrap ground keep"   -- from the ground only, and never unwrapping to make room (coffinhelp)
local WAIT_COFFIN   = 4      -- seconds the coffin is given to answer `wrap`
local GET_GAP       = 2      -- seconds the pick-up waits for the preserving's own line before going anyway
local WAIT_GET      = 5      -- seconds you are given to answer `get corpse`
local WAIT_FOLLOWER = 4      -- seconds the follower is given to answer `=get corpse`
local FULL_ENC      = 90     -- % encumbered from which an UNANSWERED pick-up means "full"
local GIVE_MISSES   = 3      -- unanswered takes by the follower in a row ...
local GIVE_MISS_AGE = 30     -- ... and seconds since the first, before it counts as full
local FULL_FOR      = 600    -- seconds a carrier stays "full" with nothing seen to change
local TOPUP_WAIT    = 20     -- seconds a corpse asked of the follower is given to show on you
local DEATH_FRESH   = 45     -- a Room.Death older than this says nothing about the corpse here

-- ---------------------------------------------------------------- helpers
local function esc(s) return (tostring(s or ""):gsub("@", "@@")) end
local function col(c, s) return "@{" .. c .. "}" .. esc(s) .. "@{}" end
local function S(x) return x == nil and "" or tostring(x) end
local function N(x) return tonumber(x) or 0 end
local function now() return os.time() end
local function note(s) scrye.print("@{#C9B79C,bold}[corpses]@{} " .. s) end

-- ---------------------------------------------------------------- settings
local on  = (scrye.store.get("on") or "1") ~= "0"            -- answer the bots at all
local min = tonumber(scrye.store.get("min") or "") or 10     -- corpses on you before the follower gets any
local topup = (scrye.store.get("topup") or "1") ~= "0"       -- the follower gives corpses back when you are under it

-- ---------------------------------------------------------------- the picture
local V = {}                 -- Char.Vitals, as last sent
local U = {}                 -- Guild.Undead, a necromancer's only
local R = nil                -- Guild.State's reagents block, once seen
local guild = nil            -- the last guild stamp on a Guild.* message
local death = nil            -- the last Room.Death: { t, corpse, name }
local full = {}              -- full.me / full.follower = { t, load } while that carrier is taken as full
local misses = nil           -- hand-overs not confirmed yet: { n, t0, base }
local LOG = {}               -- the last few things done, newest first
local job = nil              -- the corpse being worked: { step, want, base, timer, manual }
local queue = 0              -- corpses asked for while one was being worked
local draw

local function is_necro() return guild == GUILD end
local function coffin_room() return V.coffin ~= nil and V.coffin_max ~= nil and N(V.coffin) < N(V.coffin_max) end
local function has_follower() return S(U.follower_state) == "raised" end

local function logline(s)
  table.insert(LOG, 1, os.date("%H:%M:%S") .. "  " .. s)
  while #LOG > 8 do table.remove(LOG) end
end

-- A carrier taken as full is tried again once its load has dropped: for you, fewer corpses
-- or less encumbrance than when it was refused; for the follower, fewer corpses.
local function still_full(who)
  local f = full[who]
  if not f then return false end
  local load = (who == "me") and (N(U.corpses) + N(V.enc)) or N(U.follower_corpses)
  if now() - f.t >= FULL_FOR or load < f.load then full[who] = nil ; return false end
  return true
end
local function mark_full(who)
  full[who] = { t = now(), load = (who == "me") and (N(U.corpses) + N(V.enc)) or N(U.follower_corpses) }
end

-- three takes the follower never answered, the first half a minute ago, its count unmoved: full
local function settle_misses()
  if not misses then return end
  if N(U.follower_corpses) > misses.base then misses = nil ; return end
  if misses.n >= GIVE_MISSES and now() - misses.t0 >= GIVE_MISS_AGE then
    mark_full("follower") ; misses = nil
  end
end

local function me_ok() return not still_full("me") end
local function follower_ok() return has_follower() and not still_full("follower") end

-- The part of the rule past the coffin: who carries it, or nobody.
-- Returns "keep" (you), "give" (the follower) or "absorb", and a few words for the panel.
local function decide_carry()
  -- preserving is done with ginseng and goldenrod: without either there is only absorbing
  if R then
    if N(R.ginseng) <= 0 then return "absorb", "no ginseng to preserve with" end
    if N(R.goldenrod) <= 0 then return "absorb", "no goldenrod to preserve with" end
  end
  local mine, theirs = me_ok(), follower_ok()
  if mine and N(U.corpses) < min then return "keep", "under " .. min .. " on you" end
  if theirs then return "give", mine and (min .. " or more on you") or "you cannot carry another" end
  if mine then return "keep", has_follower() and "the follower cannot carry another" or "no follower raised" end
  return "absorb", has_follower() and "neither you nor the follower can carry another" or "you cannot carry another"
end

-- What the next corpse gets, and why - the one place the rule is written down.
-- Returns a plan ("wrap" | "keep" | "give" | "absorb" | nil) and a few words for the panel.
local function decide()
  if not is_necro() then return nil, "only a necromancer's corpses are handled so far" end
  settle_misses()
  if coffin_room() then return "wrap", "the coffin has room" end
  return decide_carry()
end

local WORDS = { wrap = "wrap it into the coffin", keep = "preserve it and carry it",
                give = "preserve it for the follower to take", absorb = "absorb it" }

-- ---------------------------------------------------------------- the work
local finish
local topup_soon             -- defined under "topping up"

-- Wait for the step in hand to be answered: `key` is the count that would rise (coffin,
-- corpses, follower_corpses), on_ok runs when it or the step's own line says yes, on_fail
-- when the line says no (on_fail(true)) or nothing came in `secs` (on_fail()).
local function expect(key, what, secs, on_ok, on_fail)
  job.want = { key = key, base = (key == "coffin") and N(V.coffin) or N(U[key]), enc = N(V.enc),
               ok = on_ok, fail = on_fail, what = what }
  local mine = job
  job.timer = scrye.after(secs, function()
    if job ~= mine or not job.want then return end
    local w = job.want ; job.want = nil
    w.fail()
  end)
end

-- the step in hand is answered, yes or no; nil when no step of that kind is waiting
local function answer(key, yes)
  if not (job and job.want and job.want.key == key) then return nil end
  local w = job.want ; job.want = nil
  if job.timer then pcall(scrye.cancel, job.timer) ; job.timer = nil end
  if yes then w.ok() else w.fail(true) end
  return true
end

-- a count arrived: is it the one the step in hand is waiting for?
local function check_want()
  if not job or not job.want then return end
  local w = job.want
  local cur = (w.key == "coffin") and N(V.coffin) or N(U[w.key])
  -- a corpse in your hands also shows as weight, and Char.Vitals is the quicker of the two
  if cur > w.base or (w.key == "corpses" and N(V.enc) > w.enc) then answer(w.key, true) end
end

local function absorb(why)
  scrye.send("absorb")
  finish("absorb", "absorbed" .. (why and (" - " .. why) or ""))
end

local to_me, to_follower

-- you pick the preserved corpse up
to_me = function()
  job.tried_me = true
  scrye.send("get corpse")
  expect("corpses", "get", WAIT_GET, function()
    finish("keep", "preserved and carried")
  end, function(refused)
    local enc = N(V.enc)
    local at = V.enc ~= nil and (" at " .. enc .. "% encumbered") or ""
    -- "You cannot carry that much." - or silence when all but full: you are full
    if refused or (V.enc ~= nil and enc >= FULL_ENC) then
      mark_full("me")
      if not job.tried_follower and follower_ok() then
        logline("you cannot carry that much" .. at .. " - the follower takes it")
        return to_follower()
      end
      return absorb("you cannot carry that much" .. at .. ", you count as full")
    end
    -- nowhere near the weight limit and not a word of refusal: the answer is late
    finish("keep", "preserved and picked up - not confirmed yet (" .. enc .. "% encumbered, not full)")
  end)
  draw()
end

-- the follower picks the preserved corpse up off the ground itself
to_follower = function()
  job.tried_follower = true
  local base = N(U.follower_corpses)
  scrye.send("=get corpse")
  expect("follower_corpses", "follower", WAIT_FOLLOWER, function()
    misses = nil
    finish("give", "preserved, taken by the follower")
  end, function(refused)
    if refused then
      -- "The quarin cannot carry that much.": full, on the game's own word
      mark_full("follower") ; misses = nil
      if not job.tried_me and me_ok() then
        logline("the follower cannot carry that much - you take it")
        return to_me()
      end
      return absorb("neither you nor the follower can carry it")
    end
    -- not a word: perhaps it is not in the room. Counted, and you take the corpse if you can.
    if misses then misses.n = misses.n + 1 else misses = { n = 1, t0 = now(), base = base } end
    if not job.tried_me and me_ok() then
      logline("the follower did not answer - you take it")
      return to_me()
    end
    finish("give", "preserved, left for the follower - not confirmed")
  end)
  draw()
end

-- preserve the corpse, then whoever `who` names ("me" / "follower") picks it up
local function preserve(who)
  scrye.send("preserve corpse")
  local mine = job
  job.want = nil
  job.what = "preserve"
  -- the pick-up goes out when the preserving's own line comes (job.pickup, fired by the
  -- trigger below), or after GET_GAP when it does not
  local function pickup()
    if job ~= mine or job.got then return end
    job.got = true
    if job.timer then pcall(scrye.cancel, job.timer) ; job.timer = nil end
    if who == "follower" then to_follower() else to_me() end
  end
  job.pickup = pickup
  job.timer = scrye.after(GET_GAP, pickup)
end

local function carry()
  local plan, why = decide_carry()
  if plan == "keep" then preserve("me")
  elseif plan == "give" then preserve("follower")
  else absorb(why) end
end

local function start_job(manual)
  local plan, why = decide()
  job = { manual = manual }
  if not manual then scrye.emit("corpse.busy", "{}") end
  if not plan then return finish("skip", why) end
  -- the last death this room saw left no corpse: there is nothing to work
  if not manual and death and now() - death.t <= DEATH_FRESH and death.corpse == false then
    return finish("skip", "that kill left no corpse")
  end
  if plan == "wrap" then
    -- Should the wrap line name a PRESERVED corpse (one left lying here earlier), the
    -- kill's own corpse is still on the ground and gets the rest of the rule.
    job.from_pack = false
    scrye.send(WRAP)
    expect("coffin", "wrap", WAIT_COFFIN, function()
      if not job.from_pack then return finish("wrap", "wrapped into the coffin") end
      logline("the coffin took a preserved corpse that was lying here")
      carry()
      draw()
    end,
      -- the coffin said it had room and did not take it: say so and leave the corpse be,
      -- since a missing corpse looks the same and preserving nothing helps nobody
      function() finish("skip", "wrap did not take - left as it lies") end)
  else
    carry()
  end
  draw()
end

finish = function(did, text)
  local manual = job and job.manual
  if job and job.timer then pcall(scrye.cancel, job.timer) end
  job = nil
  if did ~= "skip" or manual then logline(text) end
  if manual then note(text) end
  if not manual then scrye.emit("corpse.done", scrye.json.encode({ did = did })) end
  draw()
  if queue > 0 then queue = queue - 1 ; start_job(false) else topup_soon() end
end

-- ---------------------------------------------------------------- topping up
-- pend.n corpses have been asked of the follower and not yet seen on you
local pend = { n = 0, t = 0, stalls = 0 }
local topup_timer = nil
local topup_tick

local topup_due = nil
topup_soon = function(secs)
  local due = now() + (secs or 1)
  if topup_timer then
    if topup_due <= due then return end          -- one is already coming at least as soon
    pcall(scrye.cancel, topup_timer)
  end
  topup_due = due
  topup_timer = scrye.after(secs or 1, function() topup_timer = nil ; topup_tick() end)
end

topup_tick = function()
  if not topup or not is_necro() or not has_follower() then pend.n = 0 ; return end
  if job then return end                       -- finish() calls again
  if pend.n > 0 and now() - pend.t >= TOPUP_WAIT then
    pend.n = 0 ; pend.stalls = pend.stalls + 1   -- asked for and never seen
    draw()
  end
  if pend.stalls >= 2 or still_full("me") then return end
  local need = min - N(U.corpses) - pend.n
  local left = N(U.follower_corpses) - pend.n
  if need > 0 and left > 0 then
    scrye.send("=give corpse")
    pend.n = pend.n + 1 ; pend.t = now()
    draw()
    return topup_soon(1)
  end
  if pend.n > 0 then topup_soon(TOPUP_WAIT) end   -- come back to write off what never shows
end

-- ---------------------------------------------------------------- the game's own lines
scrye.addTrigger{ pattern = [[^You prepare the corpse with a mixture of]], regex = true, run = function()
  if job and job.pickup and not job.got then job.pickup() end
end }
-- you: picked up, or not
scrye.addTrigger{ pattern = [[corpse of .+: Taken\.]], regex = true, run = function() answer("corpses", true) end }
scrye.addTrigger{ pattern = [[^You cannot carry that much]], regex = true, run = function()
  if answer("corpses", false) then return end
  -- said to a corpse the follower was handing back: you are full, and the asking stops
  if pend.n > 0 then pend.n = 0 ; mark_full("me") ; draw() end
end }
-- the follower: "The quarin takes corpse" / "The quarin cannot carry that much." It is
-- named by its kind, so any name is taken. Said outside a job (you tried it by hand), the
-- refusal still tells the plugin the follower is full.
scrye.addTrigger{ pattern = [[^The .+ takes corpse]], regex = true, run = function() answer("follower_corpses", true) end }
scrye.addTrigger{ pattern = [[^The .+ cannot carry that much]], regex = true, run = function()
  if not answer("follower_corpses", false) and has_follower() then
    mark_full("follower") ; misses = nil ; draw()
  end
end }
-- a hand-over by `give corpse to undead`, refused: the same news by another road
scrye.addTrigger{ pattern = [[^Undead follower can't carry that much more]], regex = true, run = function()
  if has_follower() then mark_full("follower") ; misses = nil ; draw() end
end }
-- "You pick up ~(----*) a preserved, corroded corpse of Being and wrap it" / "up into the
-- coffin's protective hold!" - the wrap, and which corpse it took. The line breaks where
-- the game wraps it, so only its start is matched; "preserved" comes before "corpse of".
scrye.addTrigger{ pattern = [[^You pick up (.*corpse of.*)]], regex = true, run = function(what)
  if job and job.want and job.want.key == "coffin" then
    job.from_pack = tostring(what or ""):find("preserved", 1, true) ~= nil
    answer("coffin", true)
  end
end }

-- a bot has killed
scrye.on("corpse.kill", function()
  if not on then return end                 -- no corpse.busy: the bot does not wait
  if job then queue = queue + 1 ; scrye.emit("corpse.busy", "{}") ; return draw() end
  start_job(false)
end)

-- ---------------------------------------------------------------- feeds
scrye.onGmcp("Char.Vitals", function(json)
  local ok, t = pcall(scrye.json.decode, json)
  if not ok or type(t) ~= "table" then return end
  V = t
  check_want() ; draw()
end)

scrye.onGmcp("Guild.Undead", function(json)
  local ok, t = pcall(scrye.json.decode, json)
  if not ok or type(t) ~= "table" then return end
  if t.guild ~= nil then
    guild = tostring(t.guild):lower()
    if guild ~= GUILD then return draw() end
  end
  local was_me, was_f = N(U.corpses), N(U.follower_corpses)
  if tonumber(t.full) == 1 then U = {} end
  for k, v in pairs(t) do if k ~= "guild" and k ~= "full" then U[k] = v end end
  if misses and N(U.follower_corpses) > misses.base then misses = nil end
  -- corpses asked of the follower that have now shown up; and any moved count is a fresh start
  if N(U.corpses) > was_me then pend.n = math.max(0, pend.n - (N(U.corpses) - was_me)) end
  if N(U.corpses) ~= was_me or N(U.follower_corpses) ~= was_f then pend.stalls = 0 end
  check_want() ; draw()
  topup_soon()
end)

-- any guild package says which guild the character is in now
scrye.onGmcp("Guild.State", function(json)
  local ok, t = pcall(scrye.json.decode, json)
  if ok and type(t) == "table" and t.guild ~= nil then
    local g = tostring(t.guild):lower()
    if g ~= guild then guild = g ; draw() end
    -- the reagents come whole, in the login message and whenever one of them moves
    if g == GUILD and type(t.reagents) == "table" then
      R = R or {}
      for k, v in pairs(t.reagents) do R[k] = v end
      draw()
    elseif g == GUILD and tonumber(t.full) == 1 then R = nil end
  end
end)

scrye.onGmcp("Room.Death", function(json)
  local ok, t = pcall(scrye.json.decode, json)
  if not ok or type(t) ~= "table" then return end
  death = { t = now(), corpse = not (t.corpse == 0 or t.corpse == false), name = S(t.name) }
end)

-- ---------------------------------------------------------------- panel
-- ------------------------------------------------------ the drawn page
-- (shared snippet, 21 Dec 2026) On a Scrye with plugin API 1.26 the tabs are drawn, not
-- written: bars are meters, and the lines of a page a striped list under its headings.
-- The builders below are not told. They write their page of text as they always did - it
-- is what an older Scrye shows and what the alias prints - and add() files each line a
-- second time, as a row:
--   "-- Power --"              a group heading
--   "Label        value"       a row: the label column is LABEL_W wide on every page, and
--                              two leading spaces make it a sub-row of the row above
--   the same after a ratio     a meter (ratio() and bar() leave their numbers in
--                              meter_next); a tab's meters are gathered above its list
--   anything else              a line of text, as written
-- A line that should read differently when drawn passes its row as add's second argument
-- (false leaves it out). draw() publishes the rows under r.status and the meters under
-- m.status; rich_dress() swaps the panel's text widgets for the drawn ones.
local RICH = (function()
  local maj, min = tostring(scrye.api or ""):match("^(%d+)%.(%d+)")
  maj, min = tonumber(maj), tonumber(min)
  return maj ~= nil and (maj > 1 or (maj == 1 and min >= 26))
end)()
local LABEL_W = 13
local page, meter_next

local function plain(s) return (tostring(s or ""):gsub("@{[^}]*}", ""):gsub("@@", "@")) end
local function flat(s) return (tostring(s or ""):gsub("[\t\r\n]", " ")) end
local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
-- a row by hand: the fields of an entries row, each already markup (esc() what the game sent)
local function rrow(title, note, badge, colour)
  return flat(title) .. "\t" .. flat(note or "") .. "\t" .. flat(badge or "") .. "\t" .. (colour or "")
end

local function file_line(s, head)
  local rows = page.rows
  if head then rows[#rows + 1] = "# " .. flat(head:gsub(" %-%- ", " \u{00B7} ")) ; return end
  if s == "" then return end
  s = flat(s)                 -- a tab in the game's text must not split a row into more fields
  local label, rest = s:sub(1, LABEL_W), s:sub(LABEL_W + 1)
  local name = trim(label)
  local sub = label:find("^  %S") ~= nil
  if rest ~= "" and label:sub(-1) == " " and name ~= "" and not label:find("@", 1, true)
     and not name:find("  ", 1, true) and (sub or label:find("^%u") ~= nil) then
    rest = trim(rest)
    if meter_next and not sub then
      -- the caption is what stood beside the bar, without the bar the text page drew
      local caption = plain(rest):gsub("\u{2588}", ""):gsub("\u{2591}", ""):gsub(string.rep("[#%.]", 10), "")
      caption = trim(caption):gsub("%s%s+", "  ")
      page.meters[#page.meters + 1] = name .. "\t" .. meter_next[1] .. "\t" .. meter_next[2] .. "\t" .. caption
        .. "\t" .. meter_next[3] .. "\t" .. (meter_next[4] or "")
    else
      rows[#rows + 1] = (sub and "> " or "") .. name .. "\t" .. rest
    end
  else
    rows[#rows + 1] = "| " .. s
  end
end

local function mkadd(L)
  return function(s, row)
    s = tostring(s or "")
    local head = s:match("^%-%- (.*) %-%-$")
    if page then
      if row == nil then file_line(s, head) elseif row then page.rows[#page.rows + 1] = row end
    end
    meter_next = nil
    if head then s = "@{accent,bold}" .. s .. "@{}" end
    L[#L + 1] = s
  end
end

local function rich_publish(sec)
  -- a heading whose lines all became meters has nothing left under it
  local out = {}
  for i, r in ipairs(page.rows) do
    local nxt = page.rows[i + 1]
    if r:sub(1, 2) ~= "# " or (nxt and nxt:sub(1, 2) ~= "# ") then out[#out + 1] = r end
  end
  scrye.setState(P .. "r." .. sec, table.concat(out, "\n"))
  scrye.setState(P .. "m." .. sec, table.concat(page.meters, "\n"))
end

-- the one-line summary as the panel's heading: its first part large, the rest under it
local function rich_head(sum)
  local bits = {}
  for b in (tostring(sum or "") .. "   "):gmatch("(.-)   ") do
    b = trim(b)
    if b ~= "" then bits[#bits + 1] = esc(flat(b)) end
  end
  scrye.setState(P .. "r.head", (bits[1] or "") .. "\t" .. table.concat(bits, " \u{00B7} ", 2))
end

local function rich_dress(spec)
  if not RICH then return spec end
  for _, tab in ipairs(spec.tabs) do
    local out = {}
    for _, w in ipairs(tab.widgets) do
      local key = type(w.bind) == "string" and w.bind:sub(1, #P) == P and w.bind:sub(#P + 1) or ""
      if w.type == "value" and key == "summary" then
        out[#out + 1] = { type = "entries", bind = P .. "r.head" }
      elseif w.type == "text" and key ~= "" then
        local sec = key:gsub("_tab$", "")
        out[#out + 1] = { type = "meters", bind = P .. "m." .. sec }
        out[#out + 1] = { type = "entries", bind = P .. "r." .. sec, style = "compact" }
      elseif w.type == "gauge" then
        -- the meters over the list are these
      elseif w.type == "label" and key ~= "" then
        out[#out + 1] = { type = "section", text = tab.title, bind = w.bind }
      else
        out[#out + 1] = w
      end
    end
    tab.widgets = out
  end
  return spec
end

draw = function()
  settle_misses()
  local L = {}
  page = RICH and { rows = {}, meters = {} } or nil
  local add = mkadd(L)
  add("-- Corpses --")
  if V.coffin ~= nil then
    local c, m = N(V.coffin), N(V.coffin_max)
    meter_next = { c, m, c < m and "success" or "warning" }     -- drawn: the coffin is a bar
    add("Coffin       " .. col(c < m and "success" or "warning", c) .. col("dim", " / " .. m)
        .. (c >= m and col("dim", "   full") or ""))
  else add("Coffin       " .. col("dim", "waiting for Char.Vitals...")) end
  if is_necro() then
    add("On you       " .. esc(N(U.corpses)) .. col("dim", "   preserved")
        .. (still_full("me") and col("warning", "   counts as full") or ""))
    if has_follower() then
      add("Follower     " .. esc(N(U.follower_corpses)) .. col("dim", "   on " .. (S(U.follower_name) ~= "" and S(U.follower_name) or "the follower"))
          .. (still_full("follower") and col("warning", "   counts as full") or ""))
    else
      add("Follower     " .. col("dim", S(U.follower_state) == "unraised" and "not raised" or "none"))
    end
  end
  if V.enc ~= nil then add("Load         " .. esc(N(V.enc)) .. col("dim", "% encumbered")) end
  add("")
  local plan, why = decide()
  if job then add("Working      " .. col("info", job.want and job.want.what or job.what or "...") .. (queue > 0 and col("dim", "   +" .. queue .. " waiting") or ""))
  elseif plan then add("Next corpse  " .. col(plan == "absorb" and "warning" or "info", WORDS[plan]) .. col("dim", "   " .. why))
  else add("Next corpse  " .. col("dim", why)) end
  if is_necro() and has_follower() and topup then
    if pend.n > 0 then
      add("Topping up   " .. col("info", pend.n .. " asked of the follower") .. col("dim", "   to reach " .. min .. " on you"))
    elseif pend.stalls >= 2 and N(U.corpses) < min and N(U.follower_corpses) > 0 then
      add("Topping up   " .. col("warning", "the follower's corpses did not arrive") .. col("dim", "   waiting for a count to move"))
    end
  end
  add(col("dim", on and "Acts when a bot asks (Farmer, Chaos Sea); by hand: 'corpses do'." or "Off: the bots are not answered. By hand: 'corpses do'."))
  if #LOG > 0 then
    add("")
    add("-- Done --")
    for _, l in ipairs(LOG) do add(esc(l)) end
  end
  scrye.setState(P .. "status", table.concat(L, "\n"))
  if page then rich_publish("status") end
  page = nil
  scrye.setState(P .. "min", tostring(min))
  scrye.setState(P .. "onoff", on and "on" or "off")
  scrye.setState(P .. "topup", topup and "on" or "off")
  local c = V.coffin ~= nil and (N(V.coffin) .. "/" .. N(V.coffin_max)) or "?"
  local sum = "Coffin " .. c
    .. (is_necro() and ("   you " .. N(U.corpses) .. (has_follower() and ("   follower " .. N(U.follower_corpses)) or "")) or "")
    .. (plan and ("   next: " .. plan) or "")
  scrye.setState(P .. "summary", sum)
  if RICH then rich_head(sum) end
end

local function set_min(n)
  min = math.max(0, math.min(500, math.floor(N(n))))
  scrye.store.set("min", tostring(min))
  pend.stalls = 0
  draw()
  topup_soon()
end
local function set_topup(v)
  topup = v
  scrye.store.set("topup", v and "1" or "0")
  pend.n, pend.stalls = 0, 0
  draw()
  if v then topup_soon() end
end
local function set_on(v)
  on = v
  scrye.store.set("on", v and "1" or "0")
  draw()
end

-- ---------------------------------------------------------------- aliases
scrye.addAlias{ pattern = [[^corpses(?:\s+(.*))?$]], regex = true, run = function(arg)
  local verb, rest = S(arg):match("^(%S*)%s*(.-)%s*$")
  if verb == "" then
    draw()
    for line in (scrye.getState(P .. "status") or ""):gmatch("[^\n]+") do note(line) end
  elseif verb == "min" and tonumber(rest) then
    set_min(rest) ; note("the follower gets corpses once you carry " .. min)
  elseif verb == "on" or verb == "off" then
    set_on(verb == "on") ; note(on and "answering the bots" or "off - the bots are not answered")
  elseif verb == "topup" and (rest == "on" or rest == "off") then
    set_topup(rest == "on")
    note(topup and ("the follower tops you up to " .. min) or "the follower no longer tops you up")
  elseif verb == "do" then
    if job then note("already working a corpse")
    elseif not is_necro() then note("only a necromancer's corpses are handled so far")
    else start_job(true) end
  elseif verb == "reset" then
    full = {} ; misses = nil ; pend.n, pend.stalls = 0, 0 ; draw() ; note("nobody counts as full any more") ; topup_soon()
  else
    note("corpses              the counts and what the next corpse gets")
    note("corpses do           work the corpse at your feet now, by the rule")
    note("corpses min <n>      corpses on you before the follower gets any (now " .. min .. ")")
    note("corpses on | off     answer the bots or not")
    note("corpses topup on|off the follower gives corpses back while you carry fewer than the minimum")
    note("corpses reset        forget who counted as full")
  end
end }

scrye.addPanel(rich_dress{
  title = "Corpses",
  width = 400,
  accent = "#C9B79C",          -- signature: old bone
  tabs = {
    { title = "Status", widgets = {
        { type = "value", text = "", bind = P .. "summary", color = "info" },
        { type = "text",  bind = P .. "status" },
        { type = "buttonrow", buttons = {
            { text = "Do this corpse", action = function()
                if job then return end
                if is_necro() then start_job(true) else note("only a necromancer's corpses are handled so far") end
              end },
            { text = "Forget full", action = function() full = {} ; misses = nil ; draw() end },
        } },
    } },
    { title = "Settings", widgets = {
        { type = "value", text = "Answering the bots: ", bind = P .. "onoff", color = "info" },
        { type = "buttonrow", buttons = {
            { text = "On",  action = function() set_on(true) end },
            { text = "Off", action = function() set_on(false) end },
        } },
        { type = "value", text = "Minimum corpses on you: ", bind = P .. "min", color = "info" },
        { type = "buttonrow", buttons = {
            { text = "-5", action = function() set_min(min - 5) end },
            { text = "-1", action = function() set_min(min - 1) end },
            { text = "+1", action = function() set_min(min + 1) end },
            { text = "+5", action = function() set_min(min + 5) end },
        } },
        { type = "label", color = "dim",
          text = "Under the minimum a preserved corpse stays with you; from the minimum on the follower takes it. 'corpses min <n>' sets it too." },
        { type = "value", text = "Follower tops you up to the minimum: ", bind = P .. "topup", color = "info" },
        { type = "buttonrow", buttons = {
            { text = "Top up on",  action = function() set_topup(true) end },
            { text = "Top up off", action = function() set_topup(false) end },
        } },
        { type = "label", color = "dim",
          text = "When you fall under the minimum - you absorbed or used some - the follower gives corpses back, one at a time, until you carry the minimum again. 'corpses topup on|off'." },
    } },
  },
})

draw()
