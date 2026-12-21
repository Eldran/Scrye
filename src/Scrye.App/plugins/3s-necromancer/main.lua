-- 3S Necromancer -- the Necromancer guild HUD, built on the nine Guild.* GMCP packages
-- the guild's own feed sends. 3Scapes only.
--
-- Built from ONE capture of Joakim's own necromancer (Biffen, 14 Dec 2026: 2,537 messages,
-- 97 minutes - leaving the druids, joining the necromancers at circle 2, advancing to
-- circle 9 and becoming a reaper, then a walk round the guild hall), from the guild's own
-- help page, `info gmcp`, and from a second capture an hour later (3,411 messages: circle
-- 12, drain and protection memorized, a shadowsave set, 25 kills in the Land and the Sea of
-- Chaos). Still unseen: a follower, a bloodkin, a rage, a used power, and Corpsecion's
-- `until` above 0 - those are laid out from the help page's words and draw whatever
-- arrives, under the server's own field names where this file has no better one.
--
-- Packages consumed (all stamped "guild": "necromancer"):
--   Guild.State      np / np_max (necro points), hpfuse / spfuse with their maxima, hp_gain
--                    (the regen rate), globes_open / globes_max / globes_freeing (memory
--                    globes), worth, protection, veil, repower_pct, teleports, glamors and
--                    deathsaves each with a max, death_favor, and reagents{} - eight of
--                    them. A were or pure form also gets its moon or plane cycle here;
--                    neither has been seen, so they land under "Also sent" on Setup.
--   Guild.Combat     enemy (the guild's short name for it: "Big Being" for "a big mutated
--                    being"), enemy_condition - seen as perfect, bruises, bleeding,
--                    emergency, Death, in that order - rage_state, rage_prime, rage_pct
--   Guild.Blood      bonded, and the bloodkin's vitals once there is one
--   Guild.Undead     follower_state (none / unraised / raised) and, once raised,
--                    follower_name, follower_kind, follower_hp_pct; familiar_name,
--                    familiar_kind; corpses (preserved, on you) and follower_corpses (on the
--                    follower) - two counts that never overlap (capture of 19 Dec 2026)
--   Guild.Cooldowns  powers[]: name, available, charges, form_locked, and `until` on
--                    Corpsecion. PAGED at login (2 pages), and a later change is a delta
--                    that carries ONLY the row that changed - so a delta's rows are merged
--                    into the list by name, never taken as the whole list.
--   Guild.Powers     memorized[] - name, tier, amount; a change sends the whole list -
--                    and the globe accounting again (memorizing 600 drain took the open
--                    globes from 1,655 to 155)
--   Guild.Info       title, form_string, class, circle, circle_pct, ordination_roman,
--                    sponsor, join_date, sponsored, sponsored_remaining, avenged and a few
--                    more. circle_pct is a string: the percent of the way to the next
--                    guild level (the circle). It runs past 100: 100 is enough gxp to
--                    advance, and 200 is enough for two levels the size of the current one
--                    (Joakim, 14 Dec 2026) - not two advances, since the next costs more.
--   Guild.Kills      kills[] - index, time, class, name - the fifteen most recent, oldest
--                    first; logged, how many kills there have been; and total, which is
--                    the CLASS of the fifteen listed added up (58,105 and 64,280 in the
--                    capture are exactly those sums), not a count. PAGED, four pages, on
--                    every kill: the list on the first three, the two numbers on the last.
--   Guild.Triggers   wimpy, comtrance, comtrance2 with comtrance2_stat / _pct / _value,
--                    shadowsave as shadowsave_command / _hp / _pct
--                    (deathguard is taken to come the same way), and the hscan / gscan /
--                    highlight / gbrief / gore toggles
--
-- The feed's own rules, from the help page, and what the feed() below does with them:
--   * a message with full: 1 REPLACES the picture - a field it omits is gone;
--   * a message without it is a delta, merged in;
--   * a big message comes as numbered pages: every page is gathered first, and a list that
--     is on more than one page is joined in page order.
--
-- Hit points, spell points and the coffin are not in these packages; they are Char.Vitals,
-- which 3S Vitals draws. These package NAMES are shared with every other guild's, so a
-- message stamped with another guild is left alone - and the panel says which guild the
-- character is in now, since what it shows is then old.

local P = "plugin." .. scrye.id .. "."
local GUILD = "necromancer"

-- ---------------------------------------------------------------- helpers
local function esc(s) return (tostring(s or ""):gsub("@", "@@")) end
local function col(c, s) return "@{" .. c .. "}" .. esc(s) .. "@{}" end
local function S(x) return x == nil and "" or tostring(x) end
local function N(x) return tonumber(x) or 0 end
local function has(t, k) return t[k] ~= nil end
local function now() return os.time() end

local function comma(n)
  local s = tostring(math.floor(N(n)))
  while true do
    local a, b = s:gsub("^(%-?%d+)(%d%d%d)", "%1,%2")
    s = a; if b == 0 then break end
  end
  return s
end

-- seconds -> "3d 4h" / "5h 12m" / "4m 05s" / "30s"
local function fmt_span(secs)
  secs = math.floor(N(secs))
  if secs >= 86400 then return string.format("%dd %dh", secs // 86400, (secs % 86400) // 3600) end
  if secs >= 3600  then return string.format("%dh %dm", secs // 3600, (secs % 3600) // 60) end
  if secs >= 60    then return string.format("%dm %02ds", secs // 60, secs % 60) end
  return secs .. "s"
end

local function pctcol(v)
  v = N(v)
  if v >= 75 then return "success" end
  if v >= 40 then return "warning" end
  return "error"
end

-- A bar is ten solid cells running from a dark shade at the empty end to a light one at
-- the full end; the cells it has not reached are dim. Each thing measured has its own hue.
local function ramp(from, to)
  local out = {}
  for i = 1, 10 do
    local t = (i - 1) / 9
    local function mix(k) return math.floor(from[k] + (to[k] - from[k]) * t + 0.5) end
    out[i] = string.format("@{#%02X%02X%02X}\u{2588}@{}", mix(1), mix(2), mix(3))
  end
  return out
end
local BAR_NP     = ramp({ 0x1F, 0x5A, 0x3C }, { 0xB4, 0xF5, 0xC8 })   -- grave green
local BAR_GLOBES = ramp({ 0x4A, 0x1F, 0x7A }, { 0xD9, 0xB8, 0xFF })   -- violet
local BAR_CLOCK  = ramp({ 0x3A, 0x46, 0x58 }, { 0xD6, 0xE2, 0xF2 })   -- steel
local BAR_CIRCLE = ramp({ 0x6B, 0x5E, 0x48 }, { 0xF2, 0xE8, 0xD0 })   -- bone
local BAR_RAGE   = ramp({ 0x6E, 0x16, 0x16 }, { 0xFF, 0x9A, 0x8A })   -- blood

local function cells(bar, pct)
  local n = math.max(0, math.min(10, math.floor(N(pct) / 10 + 0.5)))
  return table.concat(bar, "", 1, n) .. (n < 10 and col("dim", string.rep("\u{2591}", 10 - n)) or "")
end

local BRIGHT = "#D6E2F2"
-- the bar for a pool and "cur / max" beside it; with no max, just the number
local function pool(bar, cur, max)
  cur, max = N(cur), N(max)
  if max <= 0 then return esc(comma(cur)) end
  local pct = math.max(0, math.min(100, cur * 100 / max))
  return cells(bar, pct) .. "  " .. col(pctcol(pct), comma(cur)) .. col(BRIGHT, " / " .. comma(max))
end

-- a count of charges against its max: none left is amber
local function charges(cur, max)
  cur = N(cur)
  local c = col(cur > 0 and "success" or "warning", comma(cur))
  return max ~= nil and (c .. col(BRIGHT, " / " .. comma(max))) or c
end

-- "sponsored_remaining" -> "Sponsored remaining": a field with no row of its own
local function nice(key)
  local s = S(key):gsub("_", " ")
  return (s:gsub("^%l", string.upper))
end

local function sorted_keys(t)
  local ks = {}
  for k in pairs(t) do ks[#ks + 1] = tostring(k) end
  table.sort(ks)
  return ks
end

local function is_list(v) return type(v) == "table" and v[1] ~= nil end

-- how the enemy is doing, in the guild's own words; the worse for it, the greener
local CONDITION = { perfect = "dim", bruises = "warning", bleeding = "warning", emergency = "success", death = "success" }
local function condition(c)
  return col(CONDITION[S(c):lower()] or "text", S(c))
end

-- One line for a list entry whose shape this file has not seen (a kill, a memorized
-- power): its name first when it has one, then every other plain field, by name.
local NAME_KEYS = { "name", "short", "power", "mob", "enemy", "victim" }
local function row_text(e)
  if type(e) ~= "table" then return esc(S(e)) end
  local name, used
  for _, k in ipairs(NAME_KEYS) do
    if e[k] ~= nil and type(e[k]) ~= "table" then name, used = S(e[k]), k; break end
  end
  local bits = {}
  for _, k in ipairs(sorted_keys(e)) do
    if k ~= used and type(e[k]) ~= "table" then bits[#bits + 1] = k .. " " .. S(e[k]) end
  end
  local rest = #bits > 0 and col("dim", table.concat(bits, "   ")) or ""
  if name then return esc(string.format("%-26s ", name)) .. rest end
  return rest
end

-- ------------------------------------------------------------- snapshots
local ST, CB, BL, UN, CD, PW, INFO, KL, TR = {}, {}, {}, {}, {}, {}, {}, {}, {}
local now_guild = nil          -- the last guild stamp seen on any Guild.* message

-- ------------------------------------------------------------ the repower
-- repower_pct is a whole number that steps up one at a time (about every 80 s in the
-- capture) and nothing on the wire says how fast, so the pace is taken from the steps
-- themselves: the first and the last one seen in the last fifteen minutes. A lower number
-- than last time is the repower having happened; the pace it had is kept.
local REPOWER_WINDOW = 900
local rp = { steps = {}, prev = nil, rate = nil }

local function repower_sample(v)
  local t = now()
  if rp.prev ~= nil and v < rp.prev then rp.steps = {} end
  if rp.prev ~= nil and v ~= rp.prev then
    rp.steps[#rp.steps + 1] = { t = t, v = v }
    while #rp.steps > 2 and t - rp.steps[2].t >= REPOWER_WINDOW do table.remove(rp.steps, 1) end
    local a, b = rp.steps[1], rp.steps[#rp.steps]
    if b.t > a.t and b.v > a.v then rp.rate = (b.v - a.v) / (b.t - a.t) end
  end
  rp.prev = v
end

-- seconds until the repower, or nil until two steps have been seen
local function repower_eta()
  if not rp.prev or not rp.rate or rp.rate <= 0 then return nil end
  local last = rp.steps[#rp.steps]
  local gone = last and (now() - last.t) or 0
  return math.max(0, math.floor((100 - rp.prev) / rp.rate - gone + 0.5))
end

local function repower_row(label)
  local v = N(ST.repower_pct)
  local eta = repower_eta()
  return label .. cells(BAR_CLOCK, math.max(0, math.min(100, v))) .. "  " .. esc(comma(v) .. "%")
         .. (eta and ("   " .. col(BRIGHT, fmt_span(eta))) or "")
end

-- ------------------------------------------------------- dirty / flush
local dirty = {}
local flush_pending = false
local flush

local function schedule_flush()
  if flush_pending then return end
  flush_pending = true
  scrye.after(1, function() flush() end)
end

local function mkadd(L)
  return function(s)
    s = tostring(s or "")
    if s:find("^%-%- ") and s:find(" %-%-$") then s = "@{accent,bold}" .. s .. "@{}" end
    L[#L + 1] = s
  end
end

-- the character has gswapped away: what the panel holds is from before
local function away_note(add)
  if now_guild and now_guild ~= GUILD then
    add(col("warning", "now in the " .. now_guild .. " guild") .. col("dim", " - this is from the last time as a necromancer"))
    add("")
  end
end

local function waiting(key, pkg)
  local L = { "waiting for " .. pkg .. "..." }
  if now_guild and now_guild ~= GUILD then L[#L + 1] = col("dim", "this character is in the " .. now_guild .. " guild") end
  scrye.setState(P .. key, table.concat(L, "\n"))
end

-- the globes: the same three numbers ride on Guild.State and Guild.Powers
local function globe(k) if ST[k] ~= nil then return ST[k] end return PW[k] end

-- ------------------------------------------------------------- Status tab
local REAGENTS = { "black_pearl", "bloodmoss", "ginseng", "goldenrod",
                   "mandrake", "nightshade", "pine_needle", "spider_web" }

local function reagent_cell(name, n)
  return col(N(n) > 0 and "text" or "dim", string.format("%-12s %5s", (name:gsub("_", " ")), comma(n)))
end

local function build_status()
  if next(ST) == nil and next(INFO) == nil then return waiting("status", "Guild.State") end
  local L = {}
  local add = mkadd(L)
  away_note(add)

  add("-- Necromancer --")
  if S(INFO.title) ~= "" then add(col(BRIGHT, S(INFO.title))) end
  if S(INFO.form_string) ~= "" or S(INFO.class) ~= "" then
    add("Form         " .. esc(S(INFO.form_string) ~= "" and S(INFO.form_string) or "--")
        .. (S(INFO.class) ~= "" and (col("dim", "   class ") .. esc(S(INFO.class))) or ""))
  end
  if has(INFO, "circle") then
    local line = "Circle       " .. esc(S(INFO.circle))
               .. (S(INFO.ordination_roman) ~= "" and (col("dim", "   ordination ") .. esc(S(INFO.ordination_roman))) or "")
    add(line)
    if has(INFO, "circle_pct") then
      local pct = N(INFO.circle_pct)
      add("To the next  " .. cells(BAR_CIRCLE, math.min(100, pct)) .. "  " .. esc(string.format("%.1f%%", pct))
          .. (pct >= 100 and col("success", "   enough to advance") or "")
          .. (pct >= 200 and col("dim", "   " .. math.floor(pct / 100) .. "x this level's gxp") or ""))
    end
  end
  if has(ST, "np") then add("Necro points " .. pool(BAR_NP, ST.np, ST.np_max)) end
  if globe("globes_open") ~= nil then
    add("Globes open  " .. pool(BAR_GLOBES, globe("globes_open"), globe("globes_max"))
        .. (N(globe("globes_freeing")) > 0 and col("dim", "   " .. comma(globe("globes_freeing")) .. " freeing") or ""))
  end
  if has(ST, "repower_pct") then add(repower_row("Repower      ")) end
  if has(ST, "hpfuse") or has(ST, "spfuse") then
    local function fuse(k)
      if not has(ST, k) then return "--" end
      return comma(ST[k]) .. (has(ST, k .. "_max") and (" / " .. comma(ST[k .. "_max"])) or "")
    end
    add("Fuse         " .. col("dim", "hp ") .. esc(fuse("hpfuse")) .. col("dim", "   sp ") .. esc(fuse("spfuse")))
  end
  if has(ST, "hp_gain") then add("Regen        " .. esc("+" .. comma(ST.hp_gain) .. " hp")) end
  do
    local bits = {}
    for _, r in ipairs({ { "worth", "Worth" }, { "protection", "Protection" }, { "veil", "Veil" } }) do
      if has(ST, r[1]) then bits[#bits + 1] = col("dim", r[2] .. " ") .. esc(S(ST[r[1]])) end
    end
    if #bits > 0 then add("Wards        " .. table.concat(bits, "   ")) end
  end

  if has(ST, "teleports") or has(ST, "glamors") or has(ST, "deathsaves") or has(ST, "death_favor") then
    add("")
    add("-- Charges --")
    if has(ST, "teleports")  then add("Teleports    " .. charges(ST.teleports, ST.teleports_max)) end
    if has(ST, "glamors")    then add("Glamors      " .. charges(ST.glamors, ST.glamors_max)) end
    if has(ST, "deathsaves") then add("Deathsaves   " .. charges(ST.deathsaves, ST.deathsaves_max)) end
    if has(ST, "death_favor") then add("Death favor  " .. esc(comma(ST.death_favor))) end
  end

  -- the fight block is only there while Guild.Combat names an enemy or a rage
  if S(CB.enemy) ~= "" or S(CB.rage_state) ~= "" or N(CB.rage_pct) > 0 then
    add("")
    add("-- Fight --")
    if S(CB.enemy) ~= "" then
      add("Enemy        " .. col("error", S(CB.enemy))
          .. (S(CB.enemy_condition) ~= "" and ("   " .. condition(CB.enemy_condition)) or ""))
    end
    if S(CB.rage_state) ~= "" or N(CB.rage_pct) > 0 then
      add("Rage         " .. cells(BAR_RAGE, math.max(0, math.min(100, N(CB.rage_pct)))) .. "  " .. esc(comma(CB.rage_pct) .. "%")
          .. (S(CB.rage_state) ~= "" and ("   " .. esc(S(CB.rage_state))) or "")
          .. (N(CB.rage_prime) > 0 and col("success", "   prime") or ""))
    end
  end

  if type(ST.reagents) == "table" then
    add("")
    add("-- Reagents --")
    local names, seen = {}, {}
    for _, k in ipairs(REAGENTS) do if ST.reagents[k] ~= nil then names[#names + 1] = k; seen[k] = true end end
    for _, k in ipairs(sorted_keys(ST.reagents)) do if not seen[k] then names[#names + 1] = k end end
    local half = math.ceil(#names / 2)
    for i = 1, half do
      local a, b = names[i], names[i + half]
      add(reagent_cell(a, ST.reagents[a]) .. (b and ("    " .. reagent_cell(b, ST.reagents[b])) or ""))
    end
    if #names == 0 then add(col("dim", "(none reported)")) end
  end
  scrye.setState(P .. "status", table.concat(L, "\n"))
end

-- ------------------------------------------------------------- Powers tab
-- The repower panel as the server sends it: every repower-restricted power, whether it can
-- be used now, and how many charges it holds. Below it, what is memorized this cycle.
local function power_row(p)
  local name = S(p.name)
  local state
  if N(p.form_locked) > 0 then state = col("dim", "not in this form")
  elseif N(p.available) > 0 then state = col("success", "ready")
  else state = col("warning", "used") end
  local extra = ""
  if N(p.charges) > 0 then extra = extra .. col(BRIGHT, "   " .. comma(p.charges) .. (N(p.charges) == 1 and " charge" or " charges")) end
  -- Corpsecion carries its reset time. It has only been seen as 0, so both readings are
  -- taken: a number the size of a clock time is one, and the time left is counted from it;
  -- a small number is the seconds left as sent.
  local u = N(p["until"])
  if u > 1000000000 then u = u - now() end
  if u > 0 then extra = extra .. col("dim", "   back in ") .. esc(fmt_span(u)) end
  return col(N(p.form_locked) > 0 and "dim" or "text", string.format("%-26s ", name)) .. state .. extra
end

-- a memorized power: its name, its tier, and how many of it
local function mem_row(e)
  if type(e) ~= "table" or e.name == nil then return row_text(e) end
  return esc(string.format("%-18s ", S(e.name)))
         .. (e.tier ~= nil and (col("dim", "tier ") .. esc(string.format("%-3s", S(e.tier)))) or "        ")
         .. (e.amount ~= nil and col(BRIGHT, string.format(" %7s", "x " .. comma(e.amount))) or "")
end

local function build_powers()
  if next(CD) == nil and next(PW) == nil then return waiting("powers", "Guild.Cooldowns") end
  local L = {}
  local add = mkadd(L)
  away_note(add)

  if has(ST, "repower_pct") then add(repower_row("Repower      ")); add("") end
  add("-- Repower powers --")
  local rows = is_list(CD.powers) and CD.powers or {}
  local ready = 0
  for _, p in ipairs(rows) do
    if type(p) == "table" then
      if N(p.available) > 0 and N(p.form_locked) == 0 then ready = ready + 1 end
      add(power_row(p))
    end
  end
  if #rows == 0 then add(col("dim", "(none reported)"))
  else add(col("dim", ready .. " of " .. #rows .. " ready")) end

  add("")
  add("-- Memorized --")
  local mem = is_list(PW.memorized) and PW.memorized or {}
  for _, e in ipairs(mem) do add(mem_row(e)) end
  if #mem == 0 then add(col("dim", "(nothing memorized this cycle)")) end
  if globe("globes_open") ~= nil then
    add("Globes open  " .. pool(BAR_GLOBES, globe("globes_open"), globe("globes_max"))
        .. (N(globe("globes_freeing")) > 0 and col("dim", "   " .. comma(globe("globes_freeing")) .. " freeing") or ""))
  end
  scrye.setState(P .. "powers", table.concat(L, "\n"))
end

-- ------------------------------------------------------------- Undead tab
local KNOWN_UNDEAD = { follower_state = 1, familiar_name = 1, familiar_kind = 1, corpses = 1,
  follower_name = 1, follower_kind = 1, follower_hp_pct = 1, follower_corpses = 1 }

-- a kill: when, what, and its class. The server lists them oldest first; the panel turns
-- that round, so the kill just made is the top row.
local function kill_row(e)
  if type(e) ~= "table" or e.name == nil then return row_text(e) end
  local t = N(e.time)
  return col("dim", (t > 0 and os.date("%H:%M", t) or "  -  ") .. "  ")
         .. esc(string.format("%-26s", S(e.name)))
         .. (e.class ~= nil and col(BRIGHT, string.format(" %7s", comma(e.class))) or "")
end

local function build_undead()
  if next(UN) == nil and next(BL) == nil and next(KL) == nil then return waiting("undead", "Guild.Undead") end
  local L = {}
  local add = mkadd(L)
  away_note(add)

  add("-- Undead --")
  local fs = S(UN.follower_state)
  -- follower_state is none, unraised or raised (capture of 19 Dec 2026); a raised one comes
  -- with its name, its kind and its health
  if fs == "" or fs == "none" then add("Follower     " .. col("dim", "none"))
  elseif fs == "unraised" then add("Follower     " .. col("warning", "not raised"))
  else
    local nm, kind = S(UN.follower_name), S(UN.follower_kind)
    local line = "Follower     " .. esc(nm ~= "" and nm or (kind ~= "" and kind or fs))
    if kind ~= "" and nm ~= "" and not nm:lower():find(kind:lower(), 1, true) then line = line .. col("dim", "   " .. kind) end
    if fs ~= "raised" then line = line .. col("dim", "   " .. fs) end
    if has(UN, "follower_hp_pct") then line = line .. "   " .. col(pctcol(UN.follower_hp_pct), comma(UN.follower_hp_pct) .. "%") end
    add(line)
  end
  if S(UN.familiar_name) ~= "" or S(UN.familiar_kind) ~= "" then
    local nm, kind = S(UN.familiar_name), S(UN.familiar_kind)
    add("Familiar     " .. esc(nm ~= "" and nm or kind)
        .. ((kind ~= "" and nm ~= "" and not nm:lower():find(kind:lower(), 1, true)) and col("dim", "   " .. kind) or ""))
  end
  -- preserved corpses: what you carry and what the follower carries are two counts, and
  -- neither holds the other (17, then 12 and 4, then 4 and 12 as he handed them over)
  if has(UN, "corpses") or has(UN, "follower_corpses") then
    add("Corpses      " .. esc(comma(UN.corpses)) .. col("dim", " on you")
        .. (has(UN, "follower_corpses") and ("   " .. esc(comma(UN.follower_corpses)) .. col("dim", " on the follower")) or ""))
  end
  for _, k in ipairs(sorted_keys(UN)) do
    if not KNOWN_UNDEAD[k] and type(UN[k]) ~= "table" then add(esc(string.format("%-12s %s", nice(k), S(UN[k])))) end
  end

  add("")
  add("-- Bloodkin --")
  -- bonded has only been seen as 0; a number above that, or a name, is a bond
  local b = BL.bonded
  local bonded = (tonumber(b) or 0) > 0 or (tonumber(b) == nil and S(b) ~= "" and b ~= false)
  if next(BL) == nil then add(col("dim", "waiting for Guild.Blood..."))
  elseif not bonded then add(col("dim", "no bond"))
  else add("Bonded       " .. col("success", tonumber(b) and "yes" or S(b))) end
  -- the bloodkin's vitals have not been seen: whatever comes is listed by its own name
  for _, k in ipairs(sorted_keys(BL)) do
    if k ~= "bonded" and type(BL[k]) ~= "table" then add(esc(string.format("%-12s %s", nice(k), S(BL[k])))) end
  end

  add("")
  add("-- Recent kills --")
  local kills = is_list(KL.kills) and KL.kills or {}
  if has(KL, "logged") then add("Logged       " .. esc(comma(KL.logged))) end
  -- total is the class of the kills listed, added up - so an average says more than it does
  if has(KL, "total") and #kills > 0 then
    add("Class        " .. esc(comma(KL.total)) .. col("dim", "   over the last " .. #kills .. ", ")
        .. esc(comma(N(KL.total) / #kills + 0.5)) .. col("dim", " each"))
  end
  if #kills > 0 then add(col("dim", string.format("%-7s%-26s %7s", "", "", "class"))) end
  for i = #kills, 1, -1 do add(kill_row(kills[i])) end
  if #kills == 0 then add(col("dim", "(no kills logged)")) end
  scrye.setState(P .. "undead", table.concat(L, "\n"))
end

-- -------------------------------------------------------------- Setup tab
local THRESHOLDS = { { "wimpy", "Wimpy" }, { "comtrance", "Comtrance" } }
-- a save is three fields: <stem>_command, <stem>_hp and <stem>_pct. Only shadowsave has
-- been seen; deathguard is taken to be sent the same way, and a bare <stem> is read too.
local SAVES = { { "shadowsave", "Shadowsave" }, { "deathguard", "Deathguard" } }
local TOGGLES = { "hscan", "gscan", "highlight", "gbrief", "gore" }
local INFO_ROWS = { { "sponsor", "Sponsor" }, { "join_date", "Joined" }, { "sponsored", "Recruits" },
  { "sponsored_remaining", "Recruits left" }, { "avenged", "Avenged" }, { "golden", "Golden" },
  { "shifted", "Shifted" }, { "scribe_available", "Scribe" }, { "explorer_bonus", "Explorer" },
  { "quest_bonus", "Quests" } }
local KNOWN_STATE = { np = 1, np_max = 1, hpfuse = 1, hpfuse_max = 1, spfuse = 1, spfuse_max = 1, hp_gain = 1,
  globes_open = 1, globes_max = 1, globes_freeing = 1, worth = 1, protection = 1, veil = 1, repower_pct = 1,
  teleports = 1, teleports_max = 1, glamors = 1, glamors_max = 1, deathsaves = 1, deathsaves_max = 1,
  death_favor = 1, reagents = 1 }
local KNOWN_INFO = { title = 1, form_string = 1, class = 1, circle = 1, circle_pct = 1, ordination_roman = 1 }
for _, r in ipairs(INFO_ROWS) do KNOWN_INFO[r[1]] = 1 end
local KNOWN_COMBAT = { enemy = 1, enemy_condition = 1, rage_state = 1, rage_prime = 1, rage_pct = 1 }
local KNOWN_TRIG = {}
for _, r in ipairs(THRESHOLDS) do KNOWN_TRIG[r[1]] = 1 end
for _, k in ipairs(TOGGLES) do KNOWN_TRIG[k] = 1 end
for _, k in ipairs({ "comtrance2", "comtrance2_stat", "comtrance2_pct", "comtrance2_value" }) do KNOWN_TRIG[k] = 1 end
for _, r in ipairs(SAVES) do
  for _, suf in ipairs({ "", "_command", "_hp", "_pct" }) do KNOWN_TRIG[r[1] .. suf] = 1 end
end

-- "drain   below 1,078 hp (90%)", or nil when the server has sent nothing for it
local function save_line(stem)
  local cmd, hp, pct, bare = TR[stem .. "_command"], TR[stem .. "_hp"], TR[stem .. "_pct"], TR[stem]
  if cmd == nil and hp == nil and pct == nil and bare == nil then return nil end
  if S(cmd) == "" and N(hp) <= 0 and N(pct) <= 0 and (S(bare) == "" or S(bare) == "0") then return col("dim", "not set") end
  local bits = {}
  if S(cmd) ~= "" then bits[#bits + 1] = col("info", S(cmd)) end
  if S(bare) ~= "" and S(bare) ~= "0" then bits[#bits + 1] = col("info", S(bare)) end
  if N(hp) > 0 then
    bits[#bits + 1] = esc("below " .. comma(hp) .. " hp") .. (N(pct) > 0 and col("dim", " (" .. comma(pct) .. "%)") or "")
  elseif N(pct) > 0 then
    bits[#bits + 1] = esc("below " .. comma(pct) .. "%")
  end
  return table.concat(bits, "   ")
end

-- a toggle as the server words it: 0 / "off" / "none" is off
local function toggle_text(v)
  local s = S(v):lower()
  if s == "" or s == "0" then return col("dim", "off") end
  if s == "off" or s == "none" then return col("dim", s) end
  return col("success", s == "1" and "on" or s)
end

local function build_setup()
  if next(TR) == nil and next(INFO) == nil and next(ST) == nil then return waiting("setup", "Guild.Triggers") end
  local L = {}
  local add = mkadd(L)
  away_note(add)

  add("-- Triggers --")
  if next(TR) == nil then add(col("dim", "waiting for Guild.Triggers...")) end
  for _, r in ipairs(THRESHOLDS) do
    if has(TR, r[1]) then
      local v = S(TR[r[1]])
      add(esc(string.format("%-12s ", r[2])) .. ((v == "" or v == "0") and col("dim", "not set") or col("info", v)))
    end
  end
  -- the second comtrance: a command, and the stat it watches with the value it fires at
  if has(TR, "comtrance2") or has(TR, "comtrance2_stat") then
    local cmd, stat = S(TR.comtrance2), S(TR.comtrance2_stat)
    if cmd == "" or cmd == "0" then add("Comtrance 2  " .. col("dim", "not set"))
    else
      local at = ""
      if stat ~= "" and has(TR, "comtrance2_value") then
        at = "   " .. esc(stat .. " at " .. comma(TR.comtrance2_value))
             .. (N(TR.comtrance2_pct) > 0 and col("dim", " (" .. comma(TR.comtrance2_pct) .. "%)") or "")
      elseif stat ~= "" and N(TR.comtrance2_pct) > 0 then
        at = "   " .. esc(stat .. " at " .. comma(TR.comtrance2_pct) .. "%")
      end
      add("Comtrance 2  " .. col("info", cmd) .. at)
    end
  end
  for _, r in ipairs(SAVES) do
    local line = save_line(r[1])
    if line then add(esc(string.format("%-12s ", r[2])) .. line) end
  end
  do
    local bits = {}
    for _, k in ipairs(TOGGLES) do
      if has(TR, k) then bits[#bits + 1] = col("dim", k .. " ") .. toggle_text(TR[k]) end
    end
    if #bits > 0 then add("Display      " .. table.concat(bits, "   ")) end
  end

  local any = false
  for _, r in ipairs(INFO_ROWS) do if has(INFO, r[1]) then any = true end end
  if any then
    add("")
    add("-- Guild --")
    for _, r in ipairs(INFO_ROWS) do
      if has(INFO, r[1]) then add(esc(string.format("%-13s %s", r[2], S(INFO[r[1]])))) end
    end
  end

  local rest = {}
  local function sweep(t, known)
    for _, k in ipairs(sorted_keys(t)) do
      if not known[k] and type(t[k]) ~= "table" then rest[#rest + 1] = { k, t[k] } end
    end
  end
  sweep(ST, KNOWN_STATE); sweep(INFO, KNOWN_INFO); sweep(CB, KNOWN_COMBAT); sweep(TR, KNOWN_TRIG)
  if #rest > 0 then
    add("")
    add("-- Also sent --")
    for _, r in ipairs(rest) do add(esc(string.format("%-22s %s", r[1], S(r[2])))) end
  end
  scrye.setState(P .. "setup", table.concat(L, "\n"))
end

-- ------------------------------------------------------------- one-liner
local function summary()
  if next(ST) == nil and next(INFO) == nil then
    if now_guild and now_guild ~= GUILD then return "in the " .. now_guild .. " guild" end
    return "waiting for the necromancer feed"
  end
  local bits = {}
  if now_guild and now_guild ~= GUILD then bits[#bits + 1] = "(now " .. now_guild .. ")" end
  if has(INFO, "circle") then bits[#bits + 1] = "Circle " .. S(INFO.circle) end
  if has(ST, "np") then
    bits[#bits + 1] = "NP " .. comma(ST.np) .. (N(ST.np_max) > 0 and ("/" .. comma(ST.np_max)) or "")
  end
  if globe("globes_open") ~= nil then
    bits[#bits + 1] = "Globes " .. comma(globe("globes_open")) .. (N(globe("globes_max")) > 0 and ("/" .. comma(globe("globes_max"))) or "")
  end
  if has(ST, "repower_pct") then bits[#bits + 1] = "Repower " .. comma(ST.repower_pct) .. "%" end
  return table.concat(bits, "   ")
end

-- ================================================================ the drawn panel
-- Plugin API 1.26 brought widgets that are not text: section headings, bars with the number
-- beside them, tiles and rows with badges. On a Scrye that has them the panel is built from
-- those, each bound to its own state key below (s.* Status, p.* Powers, u.* Undead, e.* Setup); the
-- text pages above are still written - `nchud` prints one, and an older Scrye shows them.
-- A key holds rows of tab-separated fields, so a tab or a line break in a name from the
-- game is flattened to a space on the way in.
local RICH = (function()
  local maj, min = tostring(scrye.api or ""):match("^(%d+)%.(%d+)")
  maj, min = tonumber(maj), tonumber(min)
  return maj ~= nil and (maj > 1 or (maj == 1 and min >= 26))
end)()

-- a field is read as markup by the host, so an '@' from the game is doubled to stay an '@'
local function cell(x) return (S(x):gsub("[\t\r\n]", " "):gsub("@", "@@")) end
local function row(...)
  local f = { ... }
  for i = 1, #f do f[i] = cell(f[i]) end
  return table.concat(f, "\t")
end
local function put(key, rows) scrye.setState(P .. key, table.concat(rows, "\n")) end

-- the same hues the text bars run through, as the two ends of a gradient
local G_NP     = { "#1F5A3C", "#B4F5C8" }   -- grave green
local G_GLOBES = { "#4A1F7A", "#D9B8FF" }   -- violet
local G_CLOCK  = { "#3A4658", "#D6E2F2" }   -- steel
local G_CIRCLE = { "#6B5E48", "#F2E8D0" }   -- bone
local G_RAGE   = { "#6E1616", "#FF9A8A" }   -- blood

local function meter(label, cur, max, caption, g, capcol)
  return row(label, N(cur), N(max), caption, g[1], g[2], capcol or "")
end
-- a pool: the bar, "cur / max" beside it in the colour of how full it is
local function pool_meter(label, cur, max, g, extra)
  cur, max = N(cur), N(max)
  if max <= 0 then return meter(label, 0, 100, comma(cur) .. (extra or ""), g) end
  local pct = math.max(0, math.min(100, cur * 100 / max))
  return meter(label, cur, max, comma(cur) .. " / " .. comma(max) .. (extra or ""), g, pctcol(pct))
end
local function repower_meter()
  local v = N(ST.repower_pct)
  local eta = repower_eta()
  return meter("Repower", math.max(0, math.min(100, v)), 100,
               comma(v) .. "%" .. (eta and ("   " .. fmt_span(eta)) or ""), G_CLOCK)
end
local function globes_meter()
  return pool_meter("Globes open", globe("globes_open"), globe("globes_max"), G_GLOBES,
                    N(globe("globes_freeing")) > 0 and ("   " .. comma(globe("globes_freeing")) .. " freeing") or nil)
end

-- the line over a tab: nothing has come yet, or what is shown is from another guild's time
local function rich_note(key, have, pkg)
  local away = now_guild and now_guild ~= GUILD
  local L = {}
  if not have then
    L[1] = col("dim", "waiting for " .. pkg .. "...")
    if away then L[2] = col("dim", "this character is in the " .. now_guild .. " guild") end
  elseif away then
    L[1] = col("warning", "now in the " .. now_guild .. " guild") .. col("dim", " - this is from the last time as a necromancer")
  end
  scrye.setState(P .. key, table.concat(L, "\n"))
end

-- a list entry of a shape this file has not seen, as a title and a note
local function plain_row(e)
  if type(e) ~= "table" then return row(S(e)) end
  local name, used
  for _, k in ipairs(NAME_KEYS) do
    if e[k] ~= nil and type(e[k]) ~= "table" then name, used = S(e[k]), k; break end
  end
  local bits = {}
  for _, k in ipairs(sorted_keys(e)) do
    if k ~= used and type(e[k]) ~= "table" then bits[#bits + 1] = k .. " " .. S(e[k]) end
  end
  return row(name or "", table.concat(bits, "   "))
end

local function rich_status()
  local have = next(ST) ~= nil or next(INFO) ~= nil
  rich_note("s.note", have, "Guild.State")

  -- who: the title large, form / class / circle under it, and a badge once the next circle
  -- is paid for (circle_pct is the percent to the next glvl; 200 is two levels' worth)
  local who = {}
  local pct = N(INFO.circle_pct)
  if have then
    local sub = {}
    if S(INFO.form_string) ~= "" then sub[#sub + 1] = S(INFO.form_string) .. " form" end
    if S(INFO.class) ~= "" then sub[#sub + 1] = S(INFO.class) .. " class" end
    if has(INFO, "circle") then sub[#sub + 1] = "circle " .. S(INFO.circle) end
    if S(INFO.ordination_roman) ~= "" then sub[#sub + 1] = "ordination " .. S(INFO.ordination_roman) end
    local badge = ""
    if has(INFO, "circle_pct") and pct >= 100 then
      badge = pct >= 200 and ("Can advance x" .. math.floor(pct / 100)) or "Can advance"
    end
    who[1] = row(S(INFO.title) ~= "" and S(INFO.title) or "Necromancer", table.concat(sub, " \u{00B7} "), badge, "success")
  end
  put("s.who", who)

  local bars = {}
  if has(INFO, "circle_pct") then
    bars[#bars + 1] = meter("To next circle", math.max(0, math.min(100, pct)), 100, string.format("%.1f%%", pct),
                            G_CIRCLE, pct >= 100 and "success" or "")
  end
  if has(ST, "np") then bars[#bars + 1] = pool_meter("Necro points", ST.np, ST.np_max, G_NP) end
  if globe("globes_open") ~= nil then bars[#bars + 1] = globes_meter() end
  if has(ST, "repower_pct") then bars[#bars + 1] = repower_meter() end
  put("s.bars", bars)

  -- charges: a tile each, with a dot a charge when the max is known; none left is amber
  local ch = {}
  for _, c in ipairs({ { "teleports", "Teleports" }, { "glamors", "Glamors" }, { "deathsaves", "Deathsaves" } }) do
    if has(ST, c[1]) then
      local cur, max = N(ST[c[1]]), ST[c[1] .. "_max"]
      ch[#ch + 1] = row(c[2], max ~= nil and (comma(cur) .. "/" .. comma(max)) or comma(cur),
                        cur > 0 and "success" or "warning",
                        max ~= nil and (math.floor(cur) .. "/" .. math.floor(N(max))) or "")
    end
  end
  put("s.charges", ch)

  -- body and wards: two rows of tiles
  local b1, b2 = {}, {}
  for _, f in ipairs({ { "hpfuse", "Fuse HP" }, { "spfuse", "Fuse SP" } }) do
    if has(ST, f[1]) then
      b1[#b1 + 1] = row(f[2], comma(ST[f[1]]) .. (has(ST, f[1] .. "_max") and ("/" .. comma(ST[f[1] .. "_max"])) or ""))
    end
  end
  if has(ST, "hp_gain") then b1[#b1 + 1] = row("Regen", "+" .. comma(ST.hp_gain), "success") end
  if has(ST, "death_favor") then b1[#b1 + 1] = row("Death favor", comma(ST.death_favor)) end
  for _, r in ipairs({ { "worth", "Worth" }, { "protection", "Protection" }, { "veil", "Veil" } }) do
    if has(ST, r[1]) then b2[#b2 + 1] = row(r[2], S(ST[r[1]])) end
  end
  if #b1 > 0 and #b2 > 0 then b1[#b1 + 1] = "" end
  for _, l in ipairs(b2) do b1[#b1 + 1] = l end
  put("s.body", b1)

  -- the fight: only while Guild.Combat names an enemy or a rage
  local fight, rage = {}, {}
  if S(CB.enemy) ~= "" then
    fight[1] = row(CB.enemy, "", S(CB.enemy_condition), CONDITION[S(CB.enemy_condition):lower()] or "text", "error")
  end
  if S(CB.rage_state) ~= "" or N(CB.rage_pct) > 0 then
    rage[1] = meter("Rage", math.max(0, math.min(100, N(CB.rage_pct))), 100,
                    comma(CB.rage_pct) .. "%" .. (S(CB.rage_state) ~= "" and ("   " .. S(CB.rage_state)) or "")
                    .. (N(CB.rage_prime) > 0 and "   prime" or ""), G_RAGE, N(CB.rage_prime) > 0 and "success" or "")
  end
  put("s.fight", fight)
  put("s.rage", rage)
  scrye.setState(P .. "s.fighting", (#fight > 0 or #rage > 0) and "1" or "")

  -- reagents: four small tiles a row, one that has run out in red
  local reag, note = {}, ""
  if type(ST.reagents) == "table" then
    local names, seen = {}, {}
    for _, k in ipairs(REAGENTS) do if ST.reagents[k] ~= nil then names[#names + 1] = k; seen[k] = true end end
    for _, k in ipairs(sorted_keys(ST.reagents)) do if not seen[k] then names[#names + 1] = k end end
    local out = 0
    for i, k in ipairs(names) do
      local n = N(ST.reagents[k])
      if n <= 0 then out = out + 1 end
      if i > 1 and (i - 1) % 4 == 0 then reag[#reag + 1] = "" end
      reag[#reag + 1] = row((k:gsub("_", " ")), comma(n), n > 0 and "" or "error")
    end
    if #names == 0 then note = "none reported"
    elseif out == #names then note = "all " .. #names .. " out"
    elseif out > 0 then note = out .. " out" end
  end
  put("s.reagents", reag)
  scrye.setState(P .. "s.reagents_note", note)
  scrye.setState(P .. "s.reagents_on", type(ST.reagents) == "table" and "1" or "")
end

local function rich_powers()
  local have = next(CD) ~= nil or next(PW) ~= nil
  rich_note("p.note", have, "Guild.Cooldowns")

  local bars = {}
  if have and has(ST, "repower_pct") then bars[#bars + 1] = repower_meter() end
  if have and globe("globes_open") ~= nil then bars[#bars + 1] = globes_meter() end
  put("p.bars", bars)

  -- every repower power: ready, used, or not for this form - with its charges, and for
  -- Corpsecion the time until it is back (see power_row for the two readings of `until`)
  local list, ready, n = {}, 0, 0
  for _, p in ipairs(is_list(CD.powers) and CD.powers or {}) do
    if type(p) == "table" then
      n = n + 1
      local locked = N(p.form_locked) > 0
      local state, colour = "used", "warning"
      if locked then state, colour = "not in this form", "dim"
      elseif N(p.available) > 0 then state, colour = "ready", "success"; ready = ready + 1 end
      local bits = {}
      if N(p.charges) > 0 then bits[#bits + 1] = comma(p.charges) .. (N(p.charges) == 1 and " charge" or " charges") end
      local u = N(p["until"])
      if u > 1000000000 then u = u - now() end
      if u > 0 then bits[#bits + 1] = "back in " .. fmt_span(u) end
      list[#list + 1] = row(p.name, table.concat(bits, "   "), state, colour, locked and "dim" or "")
    end
  end
  put("p.list", list)
  scrye.setState(P .. "p.ready", not have and "" or (n == 0 and "none reported" or (ready .. " of " .. n .. " ready")))

  local mem = {}
  for _, e in ipairs(is_list(PW.memorized) and PW.memorized or {}) do
    if type(e) == "table" and e.name ~= nil then
      mem[#mem + 1] = row(e.name, e.tier ~= nil and ("tier " .. S(e.tier)) or "",
                          e.amount ~= nil and ("x " .. comma(e.amount)) or "")
    else
      mem[#mem + 1] = plain_row(e)
    end
  end
  put("p.mem", mem)
  scrye.setState(P .. "p.memnote", not have and "" or (#mem == 0 and "nothing this cycle" or (#mem .. " memorized")))
  scrye.setState(P .. "p.on", have and "1" or "")
end

local function rich_undead()
  local have = next(UN) ~= nil or next(BL) ~= nil or next(KL) ~= nil
  rich_note("u.note", have, "Guild.Undead")

  -- the follower: none, not raised, or raised with its name, kind and health
  local fol, hp = {}, {}
  local fs = S(UN.follower_state)
  if not have then -- nothing to say yet
  elseif fs == "" or fs == "none" then fol[1] = row("No follower", "", "", "", "dim")
  elseif fs == "unraised" then
    fol[1] = row(S(UN.follower_kind) ~= "" and S(UN.follower_kind) or "Follower", "", "not raised", "warning")
  else
    local nm, kind = S(UN.follower_name), S(UN.follower_kind)
    local distinct = kind ~= "" and nm ~= "" and not nm:lower():find(kind:lower(), 1, true)
    fol[1] = row(nm ~= "" and nm or (kind ~= "" and kind or fs), distinct and kind or "", fs, fs == "raised" and "success" or "text")
    if has(UN, "follower_hp_pct") then
      local v = N(UN.follower_hp_pct)
      hp[1] = meter("Health", math.max(0, math.min(100, v)), 100, comma(v) .. "%", G_NP, pctcol(v))
    end
  end
  put("u.follower", fol)
  put("u.followerhp", hp)

  local fam = {}
  if S(UN.familiar_name) ~= "" or S(UN.familiar_kind) ~= "" then
    local nm, kind = S(UN.familiar_name), S(UN.familiar_kind)
    local distinct = kind ~= "" and nm ~= "" and not nm:lower():find(kind:lower(), 1, true)
    fam[1] = row(nm ~= "" and nm or kind, distinct and kind or "")
  end
  put("u.familiar", fam)

  -- preserved corpses: on you and on the follower, two counts that never overlap; then
  -- whatever else Guild.Undead carries, under its own name
  local corpses, cnote = {}, ""
  if has(UN, "corpses") or has(UN, "follower_corpses") then
    corpses[#corpses + 1] = row("On you", comma(UN.corpses))
    if has(UN, "follower_corpses") then corpses[#corpses + 1] = row("On the follower", comma(UN.follower_corpses)) end
    cnote = comma(N(UN.corpses) + N(UN.follower_corpses)) .. " carried"
  end
  local extra = {}
  for _, k in ipairs(sorted_keys(UN)) do
    if not KNOWN_UNDEAD[k] and type(UN[k]) ~= "table" then extra[#extra + 1] = row(nice(k), S(UN[k])) end
  end
  if #corpses > 0 and #extra > 0 then corpses[#corpses + 1] = "" end
  for _, l in ipairs(extra) do corpses[#corpses + 1] = l end
  put("u.corpses", corpses)
  scrye.setState(P .. "u.corpses_note", cnote)

  -- the bloodkin: bonded has only been seen as 0; a number above that, or a name, is a bond
  local blood, bstats = {}, {}
  local b = BL.bonded
  local bonded = (tonumber(b) or 0) > 0 or (tonumber(b) == nil and S(b) ~= "" and b ~= false)
  if not have then -- nothing to say yet
  elseif next(BL) == nil then blood[1] = row("Waiting for Guild.Blood", "", "", "", "dim")
  elseif not bonded then blood[1] = row("No bond", "", "", "", "dim")
  else blood[1] = row(tonumber(b) and "Bonded" or S(b), "", "bonded", "success") end
  for _, k in ipairs(sorted_keys(BL)) do
    if k ~= "bonded" and type(BL[k]) ~= "table" then bstats[#bstats + 1] = row(nice(k), S(BL[k])) end
  end
  put("u.blood", blood)
  put("u.bloodstats", bstats)

  -- recent kills, the one just made on top; the heading carries the count and what a kill
  -- was worth on average (total is the class of the kills listed, added up)
  local kills = is_list(KL.kills) and KL.kills or {}
  local rows = {}
  for i = #kills, 1, -1 do
    local e = kills[i]
    if type(e) == "table" and e.name ~= nil then
      local t = N(e.time)
      rows[#rows + 1] = row(e.name, t > 0 and os.date("%H:%M", t) or "",
                            e.class ~= nil and ("class " .. comma(e.class)) or "")
    else
      rows[#rows + 1] = plain_row(e)
    end
  end
  put("u.kills", rows)
  local kn = {}
  if has(KL, "logged") then kn[#kn + 1] = comma(KL.logged) .. " logged" end
  if has(KL, "total") and #kills > 0 then kn[#kn + 1] = "class " .. comma(N(KL.total) / #kills + 0.5) .. " each" end
  if #kn == 0 and have and #kills == 0 then kn[1] = "none logged" end
  scrye.setState(P .. "u.kills_note", table.concat(kn, " \u{00B7} "))
  scrye.setState(P .. "u.on", have and "1" or "")
end

-- Setup, drawn: what is set as a striped list (the thing, when it fires as the note, the
-- command or value at the right), the display toggles as a row of tiles, the guild facts as
-- a list, and whatever has no row of its own under the server's name for it.
local function setting(label, value, when)
  local v = S(value)
  if v == "" or v == "0" then return row(label, "not set") end
  return row(label, when or "", v)
end
-- a save's command and "below 1,078 hp (90%)", as save_line reads them; nil when not sent
local function save_row(stem, label)
  local cmd, hp, pct, bare = TR[stem .. "_command"], TR[stem .. "_hp"], TR[stem .. "_pct"], TR[stem]
  if cmd == nil and hp == nil and pct == nil and bare == nil then return nil end
  local what = S(cmd) ~= "" and S(cmd) or ((S(bare) ~= "" and S(bare) ~= "0") and S(bare) or "")
  local when = ""
  if N(hp) > 0 then when = "below " .. comma(hp) .. " hp" .. (N(pct) > 0 and (" (" .. comma(pct) .. "%)") or "")
  elseif N(pct) > 0 then when = "below " .. comma(pct) .. "%" end
  if what == "" and when == "" then return row(label, "not set") end
  return row(label, when, what)
end
-- a long value reads better as the dim note than as a bold figure
local function fact(label, value)
  local v = S(value)
  if #v > 18 then return row(label, v) end
  return row(label, "", v)
end

local function rich_setup()
  local have = next(TR) ~= nil or next(INFO) ~= nil or next(ST) ~= nil
  rich_note("e.note", have, "Guild.Triggers")

  local trig = {}
  if have and next(TR) == nil then trig[1] = row("Waiting for Guild.Triggers", "", "", "", "dim") end
  for _, r in ipairs(THRESHOLDS) do
    if has(TR, r[1]) then trig[#trig + 1] = setting(r[2], TR[r[1]]) end
  end
  -- the second comtrance: its command, and the stat it watches with the value it fires at
  if has(TR, "comtrance2") or has(TR, "comtrance2_stat") then
    local stat, when = S(TR.comtrance2_stat), ""
    if stat ~= "" and has(TR, "comtrance2_value") then
      when = stat .. " at " .. comma(TR.comtrance2_value)
             .. (N(TR.comtrance2_pct) > 0 and (" (" .. comma(TR.comtrance2_pct) .. "%)") or "")
    elseif stat ~= "" and N(TR.comtrance2_pct) > 0 then
      when = stat .. " at " .. comma(TR.comtrance2_pct) .. "%"
    end
    trig[#trig + 1] = setting("Comtrance 2", TR.comtrance2, when)
  end
  for _, r in ipairs(SAVES) do
    local l = save_row(r[1], r[2])
    if l then trig[#trig + 1] = l end
  end
  put("e.trig", trig)

  -- the display toggles, as the server words them: 0 / "off" / "none" is off
  local disp = {}
  for _, k in ipairs(TOGGLES) do
    if has(TR, k) then
      local v = S(TR[k]):lower()
      local off = v == "" or v == "0" or v == "off" or v == "none"
      disp[#disp + 1] = row(k, (v == "" or v == "0") and "off" or (v == "1" and "on" or v), off and "dim" or "success")
    end
  end
  put("e.display", disp)

  local guild = {}
  for _, r in ipairs(INFO_ROWS) do
    if has(INFO, r[1]) then guild[#guild + 1] = fact(r[2], INFO[r[1]]) end
  end
  put("e.guild", guild)

  local rest = {}
  local function sweep(t, known)
    for _, k in ipairs(sorted_keys(t)) do
      if not known[k] and type(t[k]) ~= "table" then rest[#rest + 1] = fact(k, t[k]) end
    end
  end
  sweep(ST, KNOWN_STATE); sweep(INFO, KNOWN_INFO); sweep(CB, KNOWN_COMBAT); sweep(TR, KNOWN_TRIG)
  put("e.rest", rest)
end

-- a tab's text page, and its drawn one where there is a host to draw it
local function both(text_page, drawn_page)
  if not RICH then return text_page end
  return function()
    text_page()
    drawn_page()
  end
end

local BUILDERS = { status = both(build_status, rich_status), powers = both(build_powers, rich_powers),
                   undead = both(build_undead, rich_undead), setup = both(build_setup, rich_setup) }

flush = function()
  flush_pending = false
  for sec in pairs(dirty) do
    local b = BUILDERS[sec]
    if b then pcall(b) end
  end
  scrye.setState(P .. "summary", summary())
  dirty = {}
end

local function mark(...)
  for _, s in ipairs({ ... }) do dirty[s] = true end
  schedule_flush()
end
local function mark_all()
  for s in pairs(BUILDERS) do dirty[s] = true end
  schedule_flush()
end

-- ---------------------------------------------------------------- feeds
-- The guild stamp is read first, on every message, ours or not. Then, by the feed's rules:
-- a page set is gathered whole before anything is applied, its lists joined page after
-- page; full: 1 starts the picture over; anything else is merged in. `rows_by` names the
-- lists whose DELTA carries only the rows that changed (Guild.Cooldowns' powers, by name):
-- those rows replace their namesakes and a new name is added at the end. A block of named
-- fields (reagents) is merged field by field.
local function feed(pkg, on_snap, rows_by)
  local snap, burst, bfull, expect, last_page = {}, nil, false, nil, 0
  rows_by = rows_by or {}

  local function apply(msg, full)
    if full then snap = {} end
    for k, v in pairs(msg) do
      local old = snap[k]
      if not full and rows_by[k] and is_list(v) and is_list(old) then
        local key = rows_by[k]
        for _, row in ipairs(v) do
          local hit
          if type(row) == "table" then
            for i, o in ipairs(old) do
              if type(o) == "table" and o[key] == row[key] then hit = i; break end
            end
          end
          if hit then old[hit] = row else old[#old + 1] = row end
        end
      elseif not full and type(v) == "table" and next(v) ~= nil and not is_list(v)
             and type(old) == "table" and not is_list(old) then
        for kk, vv in pairs(v) do old[kk] = vv end
      else
        snap[k] = v
      end
    end
    pcall(on_snap, snap)
  end

  scrye.onGmcp(pkg, function(json)
    local ok, t = pcall(scrye.json.decode, json)
    if not ok or type(t) ~= "table" then return end
    if t.guild ~= nil then
      local g = tostring(t.guild):lower()
      if g ~= now_guild then now_guild = g; mark_all() end
      if g ~= GUILD then burst = nil; return end
    end
    local page, pages = tonumber(t.page), tonumber(t.pages)
    local full = tonumber(t.full) == 1
    t.guild, t.full, t.page, t.pages = nil, nil, nil, nil
    if not pages or pages <= 1 then
      burst = nil
      return apply(t, full)
    end
    if not burst or pages ~= expect or (page or 0) <= last_page then
      burst, bfull, expect = {}, false, pages
    end
    last_page = page or 0
    if full then bfull = true end
    for k, v in pairs(t) do
      if is_list(v) and is_list(burst[k]) then
        for _, e in ipairs(v) do burst[k][#burst[k] + 1] = e end
      else
        burst[k] = v
      end
    end
    if page == pages then
      local whole, was_full = burst, bfull
      burst, bfull, expect, last_page = nil, false, nil, 0
      apply(whole, was_full)
    end
  end)
end

feed("Guild.State", function(s)
  ST = s
  if has(ST, "repower_pct") then repower_sample(N(ST.repower_pct)) end
  mark("status", "powers", "setup")
end)
feed("Guild.Info",      function(s) INFO = s; mark("status", "setup") end)
feed("Guild.Combat",    function(s) CB = s;   mark("status", "setup") end)
feed("Guild.Blood",     function(s) BL = s;   mark("undead") end)
feed("Guild.Undead",    function(s) UN = s;   mark("undead") end)
feed("Guild.Cooldowns", function(s) CD = s;   mark("powers") end, { powers = "name" })
feed("Guild.Powers",    function(s) PW = s;   mark("powers", "status") end)
feed("Guild.Kills",     function(s) KL = s;   mark("undead") end)
feed("Guild.Triggers",  function(s) TR = s;   mark("setup") end)

-- --------------------------------------------------------------- aliases
-- nchud: the status page in the output window, for a glance without the panel
scrye.addAlias{ pattern = "^nchud$", regex = true, run = function()
  dirty.status = true; flush()
  for line in (scrye.getState(P .. "status") or ""):gmatch("[^\n]+") do
    scrye.print("@{#B4F5C8,bold}[necromancer]@{} " .. line)
  end
end }

-- --------------------------------------------------------------- panel
-- On a Scrye with plugin API 1.26 the four tabs are drawn: headings, bars, tiles and rows.
-- A heading with `value` hides while that state is empty, so the Fight block and its heading
-- come and go together. An older Scrye gets the text panel it always had.
if RICH then
  scrye.addPanel{
    title = "Necromancer",
    width = 430,
    accent = "#B4F5C8",          -- signature: grave green
    tabs = {
      { title = "Status", widgets = {
          { type = "text",    bind = P .. "s.note" },
          { type = "entries", bind = P .. "s.who" },
          { type = "meters",  bind = P .. "s.bars" },
          { type = "section", text = "Charges", value = P .. "s.charges" },
          { type = "stats",   bind = P .. "s.charges" },
          { type = "section", text = "Body and wards", value = P .. "s.body" },
          { type = "stats",   bind = P .. "s.body" },
          { type = "section", text = "Fight", value = P .. "s.fighting" },
          { type = "entries", bind = P .. "s.fight", style = "card" },
          { type = "meters",  bind = P .. "s.rage" },
          { type = "section", text = "Reagents", bind = P .. "s.reagents_note", value = P .. "s.reagents_on" },
          { type = "stats",   bind = P .. "s.reagents", style = "compact" },
      } },
      { title = "Powers", widgets = {
          { type = "text",    bind = P .. "p.note" },
          { type = "meters",  bind = P .. "p.bars" },
          { type = "section", text = "Repower powers", bind = P .. "p.ready", value = P .. "p.on" },
          { type = "entries", bind = P .. "p.list", style = "compact" },
          { type = "section", text = "Memorized", bind = P .. "p.memnote", value = P .. "p.on" },
          { type = "entries", bind = P .. "p.mem", style = "compact" },
      } },
      { title = "Undead", widgets = {
          { type = "text",    bind = P .. "u.note" },
          { type = "section", text = "Follower", value = P .. "u.follower" },
          { type = "entries", bind = P .. "u.follower", style = "card" },
          { type = "meters",  bind = P .. "u.followerhp" },
          { type = "section", text = "Familiar", value = P .. "u.familiar" },
          { type = "entries", bind = P .. "u.familiar", style = "card" },
          { type = "section", text = "Preserved corpses", bind = P .. "u.corpses_note", value = P .. "u.corpses" },
          { type = "stats",   bind = P .. "u.corpses" },
          { type = "section", text = "Bloodkin", value = P .. "u.blood" },
          { type = "entries", bind = P .. "u.blood", style = "card" },
          { type = "stats",   bind = P .. "u.bloodstats" },
          { type = "section", text = "Recent kills", bind = P .. "u.kills_note", value = P .. "u.on" },
          { type = "entries", bind = P .. "u.kills", style = "compact" },
      } },
      { title = "Setup", widgets = {
          { type = "text",    bind = P .. "e.note" },
          { type = "section", text = "Triggers", value = P .. "e.trig" },
          { type = "entries", bind = P .. "e.trig", style = "compact" },
          { type = "section", text = "Display", value = P .. "e.display" },
          { type = "stats",   bind = P .. "e.display" },
          { type = "section", text = "Guild", value = P .. "e.guild" },
          { type = "entries", bind = P .. "e.guild", style = "compact" },
          { type = "section", text = "Also sent", value = P .. "e.rest" },
          { type = "entries", bind = P .. "e.rest", style = "compact" },
      } },
    },
  }
else
  scrye.addPanel{
    title = "Necromancer",
    width = 430,
    accent = "#B4F5C8",          -- signature: grave green
    tabs = {
      { title = "Status", widgets = {
          { type = "value", text = "", bind = P .. "summary", color = "info" },
          { type = "text",  bind = P .. "status" },
      } },
      { title = "Powers", widgets = { { type = "text", bind = P .. "powers" } } },
      { title = "Undead", widgets = { { type = "text", bind = P .. "undead" } } },
      { title = "Setup",  widgets = { { type = "text", bind = P .. "setup" } } },
    },
  }
end

-- ------------------------------------------------------------------ init
for s in pairs(BUILDERS) do dirty[s] = true end
flush()
