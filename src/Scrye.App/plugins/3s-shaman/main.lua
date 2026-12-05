-- 3S Shaman -- the Shaman guild HUD, built on the Guild.* GMCP packages a shaman character
-- is sent.
--
-- 0.1.0 was built from the SERVER'S SOURCE before the guild opened (the guild's gmcp.h as
-- its coder shared it, Nisse, 17 Nov 2026). 0.2.0 is checked against the first live capture
-- (Hardy, a level 1 Tiro Spirituum, 5 Dec 2026): what that capture settled is said where it
-- applies, and what it could NOT show - a level 1 shaman has no bonded spirit, no skill
-- level and one power - is marked NOT SEEN LIVE and still shown as the server's own value.
--
-- Packages consumed:
--   Guild.State    (every 2 s: guild_age steps by 2) one full message - subguild, rank,
--                  title, guild_level, guild_age, combat_age (both SECONDS), the two Vis
--                  pools gp1_name / gp1 / gp1_max and gp2_name / gp2 / gp2_max ("Vis" and
--                  "Vis Major"), terra, caelum, fervor, claw_depth, spirits_learned - then
--                  deltas carrying only what moved. A new shaman's rank, title and
--                  subguild are the same words, so each is shown once.
--   Guild.Skills   (on change) cats[]: one record per skill category - cat (0-5), gxp,
--                  last, skills, held, maxed, levels, level_cap - and can_train_here.
--                  ALWAYS paged: five categories on page 1, the sixth on page 2 (the first
--                  burst has a page of its own for can_train_here), so the pages are
--                  merged by category number as they land rather than waited for.
--   Guild.SkillHelp0..7  (once) the skills themselves: rows[] of "cat|name|text", a long
--                  text cut over several rows and pages of the same name. The number in
--                  the package name is a chunk, not a category (1, 6 and 7 are all cat 1).
--   Guild.Powers   powers[]: id, effect (what the power does, in words), k (0 combat
--                  power, 1 maintained spell, 2 De Societate power, 3 pet skillset opener),
--                  on, m (flagged to be re-maintained) and, on k 3 only, b (that spirit is
--                  bonded) - and party. An id is the skill's name in snake case
--                  (scutum_spiritale = "Scutum Spiritale"), so it is shown with capitals.
--                  NOT SEEN LIVE: k 1-3 and b.
--   Guild.Leyline  (every 5 s) here_label / here_discord, realms[] { realm, d } and
--                  regions[] { r, d, realm } - only what has drifted. Deltas: realms every
--                  time, regions and here_discord when they move. here_label stayed EMPTY
--                  in the capture even inside a named region, so an unnamed "here" is
--                  matched to the one drifted area carrying the same discord, if there is one.
--                  When that area settles back to baseline it leaves regions[] and
--                  here_discord 0 arrives (second capture, same day).
--   Guild.Companions  bond_cap and spirits[] (NOT SEEN LIVE with a spirit in it: only
--                  the count is shown).
--   Guild.SkillDetail arrived empty at login and was NOT sent again after two skills were
--                  trained (second capture), so it is not read: per-skill levels are not
--                  on the wire unasked. Guild.Powers likewise comes on a change, not on a tick.
--
-- Every payload is stamped "guild": "shaman". The package NAMES are shared with every
-- other guild's, so a message stamped with another guild is left alone (an unstamped one is
-- taken).

local P = "plugin." .. scrye.id .. "."

-- ---------------------------------------------------------------- helpers
local function esc(s) return (tostring(s or ""):gsub("@", "@@")) end
local function col(c, s) return "@{" .. c .. "}" .. esc(s) .. "@{}" end
local function S(x) return x == nil and "" or tostring(x) end
local function N(x) return tonumber(x) or 0 end
local function has(t, k) return t[k] ~= nil end

local function comma(n)
  local s = tostring(math.floor(N(n)))
  while true do
    local a, b = s:gsub("^(%-?%d+)(%d%d%d)", "%1,%2")
    s = a; if b == 0 then break end
  end
  return s
end

-- seconds -> "3d 4h" / "5h 12m" / "42m" / "30s"
local function fmt_span(secs)
  secs = N(secs)
  if secs >= 86400 then return string.format("%dd %dh", math.floor(secs / 86400), math.floor((secs % 86400) / 3600)) end
  if secs >= 3600  then return string.format("%dh %dm", math.floor(secs / 3600), math.floor((secs % 3600) / 60)) end
  if secs >= 60    then return string.format("%dm", math.floor(secs / 60)) end
  return math.floor(secs) .. "s"
end

-- a pool's colour: full is good
local function pctcol(v)
  v = N(v)
  if v >= 75 then return "success" end
  if v >= 40 then return "warning" end
  return "error"
end

-- a ten-cell bar for a pool, and "cur / max" beside it; with no max, just the number
local function pool(cur, max)
  cur, max = N(cur), N(max)
  if max <= 0 then return esc(comma(cur)) end
  local pct = math.max(0, math.min(100, cur * 100 / max))
  local n = math.max(0, math.min(10, math.floor(pct / 10 + 0.5)))
  return col(pctcol(pct), string.rep("#", n)) .. col("dim", string.rep(".", 10 - n))
         .. "  " .. col(pctcol(pct), comma(cur)) .. col("dim", " / " .. comma(max))
end

-- an id as a name: "scutum_spiritale" -> "Scutum Spiritale". An id that already has a
-- capital or a space in it is the server's own spelling and is left as it came.
local function nice(id)
  local s = S(id)
  if s:find("[%u ]") then return s end
  s = s:gsub("[_%-]+", " ")
  return (s:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

-- words folded to a width, for the long texts (a skill's help, a power's effect)
local function wrap(text, width)
  local out, line = {}, ""
  for word in S(text):gmatch("%S+") do
    if line ~= "" and #line + 1 + #word > width then out[#out + 1] = line; line = word
    else line = line == "" and word or (line .. " " .. word) end
  end
  if line ~= "" then out[#out + 1] = line end
  return out
end

-- discord: a signed number; raised is amber, lowered is blue, level is dim
local function disc(d)
  d = N(d)
  local text = d == 0 and "0" or string.format("%+d", math.floor(d))
  return col(d > 0 and "warning" or d < 0 and "info" or "dim", text)
end

local function by_drift(a, b)
  local x, y = math.abs(N(a.d)), math.abs(N(b.d))
  if x ~= y then return x > y end
  return S(a.r or a.realm) < S(b.r or b.realm)
end

-- ------------------------------------------------------------- snapshots
local ST, SK, PW, LEY, COMP = {}, {}, {}, {}, {}
local HELP = {}          -- chunk number -> that Guild.SkillHelpN's rows
local SKILLS = {}        -- cat -> { { name, text }, ... } by name, rebuilt from HELP
local DETAIL = nil       -- { cat, name }: the skill whose text is open on the Skills tab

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

local function powers_on()
  local n = 0
  for _, p in ipairs(type(PW.powers) == "table" and PW.powers or {}) do
    if type(p) == "table" and N(p.on) == 1 then n = n + 1 end
  end
  return n
end

-- ------------------------------------------------------------- Status tab
local function build_status()
  local L = {}
  local add = mkadd(L)
  if next(ST) == nil then
    add("waiting for Guild.State...")
    scrye.setState(P .. "status", table.concat(L, "\n"))
    return
  end

  add("-- " .. (S(ST.title) ~= "" and esc(S(ST.title)) or "Shaman") .. " --")
  -- a new shaman's title, rank and subguild are the same words: say each once
  local rank, sub = S(ST.rank), S(ST.subguild)
  if rank ~= "" and rank ~= S(ST.title) then add("Rank         " .. esc(rank)) end
  if sub ~= "" and sub ~= "0" and sub ~= rank and sub ~= S(ST.title) then add("Subguild     " .. esc(nice(sub))) end
  if has(ST, "guild_level") then add("Guild level  " .. esc(comma(ST.guild_level))) end
  if has(ST, "spirits_learned") then add("Spirits      " .. esc(comma(ST.spirits_learned)) .. col("dim", " learned")) end
  if has(COMP, "bond_cap") or type(COMP.spirits) == "table" then
    local n = type(COMP.spirits) == "table" and #COMP.spirits or 0
    add("Companions   " .. (n > 0 and esc(comma(n)) or col("dim", "none"))
        .. (has(COMP, "bond_cap") and col("dim", "   bond cap " .. comma(COMP.bond_cap)) or ""))
  end

  if has(ST, "gp1") or has(ST, "gp2") then
    add("")
    add("-- Vis --")
    for _, k in ipairs({ "gp1", "gp2" }) do
      if has(ST, k) then
        local name = S(ST[k .. "_name"]) ~= "" and S(ST[k .. "_name"]) or k:upper()
        add(esc(string.format("%-12s ", name)) .. pool(ST[k], ST[k .. "_max"]))
      end
    end
  end

  if has(ST, "terra") or has(ST, "caelum") or has(ST, "fervor") or has(ST, "claw_depth") then
    add("")
    add("-- Combat --")
    if has(ST, "terra") then add("Terra        " .. esc(comma(ST.terra))) end
    if has(ST, "caelum") then add("Caelum       " .. esc(comma(ST.caelum))) end
    if has(ST, "fervor") then add("Fervor       " .. esc(comma(ST.fervor))) end
    if has(ST, "claw_depth") then add("Claw depth   " .. esc(comma(ST.claw_depth))) end
    if type(PW.powers) == "table" then
      local n = powers_on()
      add("Powers       " .. (n > 0 and col("success", n .. " running") or col("dim", "none running")))
    end
  end

  -- both ages are seconds (guild_age steps by 2 on a 2 s tick)
  if has(ST, "guild_age") then
    add("")
    add("-- Time --")
    add("Guild age    " .. esc(fmt_span(ST.guild_age)))
    if has(ST, "combat_age") then
      local pct = N(ST.guild_age) > 0 and math.floor(N(ST.combat_age) * 100 / N(ST.guild_age) + 0.5) or nil
      add("In combat    " .. esc(fmt_span(ST.combat_age)) .. (pct and col("dim", "   " .. pct .. "% of it") or ""))
    end
  end
  scrye.setState(P .. "status", table.concat(L, "\n"))
end

-- ------------------------------------------------------------- Skills tab
-- The categories arrive as NUMBERS and no package names them. The names are the guild's
-- own, from its `shskills` listing (Joakim's paste, 5 Dec 2026), which heads the six
-- sections in this order with the same skills Guild.SkillHelp files under 0-5.
local CATS = { [0] = "De Bello Spirituali", [1] = "Comes Spiritualis", [2] = "Magia Spiritualis",
               [3] = "De Natura", [4] = "De Societate", [5] = "De Praesidiis" }
local function cat_name(c)
  local n = tonumber(c)
  return (n and CATS[n]) or ("Category " .. S(c))
end

-- Guild.SkillHelpN rows -> SKILLS. A row is "cat|name|text"; a long text runs on over the
-- next rows (and pages) under the same cat and name, cut anywhere, so pieces are joined
-- with nothing between them.
local function rebuild_skills()
  local by, order = {}, {}
  local chunks = {}
  for n in pairs(HELP) do chunks[#chunks + 1] = n end
  table.sort(chunks)
  for _, n in ipairs(chunks) do
    for _, row in ipairs(HELP[n]) do
      local cat, name, text = S(row):match("^(%-?%d+)|([^|]*)|(.*)$")
      if cat and name ~= "" then
        local key = cat .. "|" .. name
        if not by[key] then
          by[key] = { cat = tonumber(cat), name = name, text = "" }
          order[#order + 1] = by[key]
        end
        by[key].text = by[key].text .. text
      end
    end
  end
  SKILLS = {}
  for _, sk in ipairs(order) do
    SKILLS[sk.cat] = SKILLS[sk.cat] or {}
    table.insert(SKILLS[sk.cat], sk)
  end
  for _, list in pairs(SKILLS) do table.sort(list, function(x, y) return x.name < y.name end) end
end

local function find_skill(cat, name)
  for _, sk in ipairs(SKILLS[tonumber(cat) or -1] or {}) do
    if sk.name:lower() == S(name):lower() then return sk end
  end
  return nil
end

-- a skill's name as a link that opens its text on this tab, with training it on the right
-- button. The name goes into a command,
-- so one with anything but letters, digits, spaces, ' and - in it is shown without a link.
local function skill_link(sk)
  if not sk.name:find("^[%w' %-]+$") then return esc(sk.name) end
  -- right button: `shtrain <skill>`, the guild's train command (from the foot of shskills).
  -- menu= is the 1.19 form, rclick= what an older host reads, and both go BEFORE click=.
  return "@{info,menu=Train " .. sk.name .. "|shtrain " .. sk.name .. ",rclick=shtrain " .. sk.name
         .. ",click=shaman skill " .. sk.cat .. " " .. sk.name .. "}" .. esc(sk.name) .. "@{}"
end

local function build_skills()
  local L = {}
  local add = mkadd(L)
  local cats = SK.cats
  if type(cats) ~= "table" and next(SKILLS) == nil then
    add("waiting for Guild.Skills...")
    scrye.setState(P .. "skills", table.concat(L, "\n"))
    return
  end

  local open = DETAIL and find_skill(DETAIL.cat, DETAIL.name)
  if open then
    add("-- " .. esc(open.name) .. " --")
    add(col("dim", cat_name(open.cat)))
    for _, l in ipairs(wrap(open.text, 58)) do add(esc(l)) end
    add("")
  end

  if type(cats) == "table" then
    add("-- Skills by category --")
    if #cats == 0 then add(col("dim", "(no categories reported)")) end
    local rows = {}
    for _, c in ipairs(cats) do if type(c) == "table" then rows[#rows + 1] = c end end
    table.sort(rows, function(a, b) return N(a.cat) < N(b.cat) end)
    local fmt = "%-19s %9s %5s %5s %5s %11s"
    if #rows > 0 then add(col("dim", string.format(fmt, "", "GXP", "Last", "Held", "Maxed", "Levels"))) end
    local t = { gxp = 0, last = 0, skills = 0, held = 0, maxed = 0, levels = 0, level_cap = 0 }
    local function levels(c) return comma(c.levels) .. (N(c.level_cap) > 0 and ("/" .. comma(c.level_cap)) or "") end
    for _, c in ipairs(rows) do
      for k in pairs(t) do t[k] = t[k] + N(c[k]) end
      local line = string.format(fmt, cat_name(c.cat), comma(c.gxp), comma(c.last),
                                 comma(c.held) .. "/" .. comma(c.skills), comma(c.maxed), levels(c))
      -- a category with every skill maxed is done; one with nothing held is not started
      if N(c.skills) > 0 and N(c.maxed) >= N(c.skills) then add(col("success", line))
      elseif N(c.held) == 0 then add(col("dim", line))
      else add(esc(line)) end
    end
    if #rows > 1 then
      add(col("accent", string.format(fmt, "All", comma(t.gxp), comma(t.last),
                                      comma(t.held) .. "/" .. comma(t.skills), comma(t.maxed), levels(t))))
    end
    if N(SK.can_train_here) == 1 then add(""); add(col("success", "You can train here.")) end
  end

  -- the skills themselves, from Guild.SkillHelp: a name opens its text above
  local order = {}
  for c in pairs(SKILLS) do order[#order + 1] = c end
  table.sort(order)
  for _, c in ipairs(order) do
    add("")
    add("-- " .. esc(cat_name(c)) .. " --")
    for _, sk in ipairs(SKILLS[c]) do
      local gist = sk.text
      if #gist > 32 then gist = gist:sub(1, 30):gsub("%s+$", "") .. ".." end
      add(skill_link(sk) .. string.rep(" ", math.max(1, 25 - #sk.name)) .. col("dim", gist))
    end
  end
  if #order == 0 and type(cats) == "table" and #cats > 0 then
    add("")
    add(col("dim", "each skill on its own: shskills"))
  end
  scrye.setState(P .. "skills", table.concat(L, "\n"))
end

-- ------------------------------------------------------------- Powers tab
-- Grouped the way the guild's own shmaintain listing is: combat powers, the pet skillsets
-- apart from them (they are combat powers too, tagged so they can be), then the maintained
-- spells and the De Societate powers.
local GROUPS = {
  { k = 0, title = "Potestates Belli" },
  { k = 3, title = "Potestates Bestiarum" },
  { k = 1, title = "Maintained spells" },
  { k = 2, title = "De Societate" },
}

local function build_powers()
  local L = {}
  local add = mkadd(L)
  local list = PW.powers
  if type(list) ~= "table" then
    add("waiting for Guild.Powers...")
    scrye.setState(P .. "powers", table.concat(L, "\n"))
    return
  end
  local by, other = {}, {}
  for _, g in ipairs(GROUPS) do by[g.k] = {} end
  for _, p in ipairs(list) do
    if type(p) == "table" then
      local bucket = by[tonumber(p.k) or -1] or other
      bucket[#bucket + 1] = p
    end
  end
  local function section(title, rows, k)
    if #rows == 0 and k ~= 2 then return end
    if #rows == 0 and not has(PW, "party") then return end
    if #L > 0 then add("") end
    add("-- " .. title .. " --")
    if k == 2 and has(PW, "party") then
      add("Party        " .. (N(PW.party) ~= 0 and col("success", "active") or col("dim", "none")))
    end
    -- running first, then by name
    table.sort(rows, function(a, b)
      if N(a.on) ~= N(b.on) then return N(a.on) > N(b.on) end
      return nice(a.id) < nice(b.id)
    end)
    for _, p in ipairs(rows) do
      local line = esc(string.format("%-26s ", nice(p.id)))
                .. (N(p.on) == 1 and col("success", "on ") or col("dim", "off"))
      if N(p.m) == 1 then line = line .. col("info", "  maintained") end
      -- a pet skillset without its spirit bonded cannot be raised, whatever its skill
      if p.b ~= nil then line = line .. (N(p.b) == 1 and col("dim", "  bonded") or col("warning", "  not bonded")) end
      add(line)
      for _, l in ipairs(wrap(p.effect, 56)) do add("  " .. col("dim", l)) end
    end
  end
  for _, g in ipairs(GROUPS) do section(g.title, by[g.k], g.k) end
  section("Other", other, -1)
  if #L == 0 then add(col("dim", "(no powers trained yet)")) end
  scrye.setState(P .. "powers", table.concat(L, "\n"))
end

-- ------------------------------------------------------------- Leyline tab
-- World state only: where you stand, the realms' totals and the areas that have drifted.
local function build_leyline()
  local L = {}
  local add = mkadd(L)
  if next(LEY) == nil then
    add("waiting for Guild.Leyline...")
    scrye.setState(P .. "leyline", table.concat(L, "\n"))
    return
  end
  add("-- Here --")
  local here = S(LEY.here_label)
  -- The label has only ever arrived empty. With no label, "here" is the one drifted area
  -- whose discord is the same number - if exactly one is, and the number is not 0.
  local guessed = false
  if here == "" and N(LEY.here_discord) ~= 0 then
    local hit, n = nil, 0
    for _, r in ipairs(type(LEY.regions) == "table" and LEY.regions or {}) do
      if type(r) == "table" and N(r.d) == N(LEY.here_discord) and S(r.r) ~= "" then hit = S(r.r); n = n + 1 end
    end
    if n == 1 then here = hit; guessed = true end
  end
  add((here ~= "" and esc(here) or col("dim", "(the server names no area here)"))
      .. "   " .. col("dim", "discord ") .. disc(LEY.here_discord)
      .. (guessed and col("dim", "   (by its discord)") or ""))

  add("")
  add("-- Realms --")
  local realms = {}
  for _, r in ipairs(type(LEY.realms) == "table" and LEY.realms or {}) do
    if type(r) == "table" then realms[#realms + 1] = r end
  end
  table.sort(realms, by_drift)
  if #realms == 0 then add(col("dim", "(none has drifted)")) end
  for _, r in ipairs(realms) do add(esc(string.format("%-28s ", nice(r.realm))) .. disc(r.d)) end

  add("")
  add("-- Areas --")
  local regions = {}
  for _, r in ipairs(type(LEY.regions) == "table" and LEY.regions or {}) do
    if type(r) == "table" then regions[#regions + 1] = r end
  end
  table.sort(regions, by_drift)
  if #regions == 0 then add(col("dim", "(none has drifted)")) end
  for _, r in ipairs(regions) do
    local mark = (here ~= "" and S(r.r) == here) and col("accent", " <- here") or ""
    add(esc(string.format("%-28s ", S(r.r))) .. disc(r.d)
        .. (S(r.realm) ~= "" and col("dim", "   " .. nice(r.realm)) or "") .. mark)
  end
  scrye.setState(P .. "leyline", table.concat(L, "\n"))
end

-- ------------------------------------------------------------- one-liner
local function summary()
  if next(ST) == nil then return "waiting for the shaman feed" end
  local bits = {}
  if S(ST.rank) ~= "" then bits[#bits + 1] = S(ST.rank) end
  for _, k in ipairs({ "gp1", "gp2" }) do
    if has(ST, k) then
      local name = S(ST[k .. "_name"]) ~= "" and S(ST[k .. "_name"]) or k:upper()
      bits[#bits + 1] = name .. " " .. comma(ST[k]) .. (N(ST[k .. "_max"]) > 0 and ("/" .. comma(ST[k .. "_max"])) or "")
    end
  end
  if has(ST, "terra") then bits[#bits + 1] = "Terra " .. comma(ST.terra) end
  if has(ST, "caelum") then bits[#bits + 1] = "Caelum " .. comma(ST.caelum) end
  if has(ST, "fervor") then bits[#bits + 1] = "Fervor " .. comma(ST.fervor) end
  if has(ST, "claw_depth") then bits[#bits + 1] = "Claw " .. comma(ST.claw_depth) end
  return table.concat(bits, "   ")
end

-- the two Vis pools as numbers, for any plugin (or gauge) that wants a shaman's pools
local function publish_pools()
  for _, k in ipairs({ "gp1", "gp2" }) do
    if has(ST, k) then
      scrye.setState(P .. k, tostring(N(ST[k])))
      scrye.setState(P .. k .. "_max", tostring(N(ST[k .. "_max"])))
      scrye.setState(P .. k .. "_name", S(ST[k .. "_name"]))
    end
  end
end

local BUILDERS = { status = build_status, skills = build_skills, powers = build_powers, leyline = build_leyline }

flush = function()
  flush_pending = false
  for sec in pairs(dirty) do
    local b = BUILDERS[sec]
    if b then pcall(b) end
  end
  scrye.setState(P .. "summary", summary())
  publish_pools()
  dirty = {}
end

-- ---------------------------------------------------------------- feeds
-- The Guild.* page assembler the other guild HUDs use (docs/Plan-Viking-GMCP.md 3), with
-- the guild check in front: an unpaged message is merged key by key (a "full": 1 one
-- starts over); a paged burst is gathered, its lists joined page after page, and applied
-- when the last page lands.
local function ours(t)
  if t.guild == nil then return true end
  return tostring(t.guild):lower():find("shaman", 1, true) ~= nil
end

local function gasm(pkg, on_snap)
  local snap, burst, bfull, expect, last_page = {}, nil, false, nil, 0
  local paged_keys = {}
  local function is_list(v) return type(v) == "table" and v[1] ~= nil end
  scrye.onGmcp(pkg, function(json)
    local ok, t = pcall(scrye.json.decode, json)
    if not ok or type(t) ~= "table" then return end
    if not ours(t) then return end
    local page, pages = tonumber(t.page), tonumber(t.pages)
    if not pages then
      if tonumber(t.full) == 1 then snap = {} ; paged_keys = {} end
      for k, v in pairs(t) do if k ~= "guild" and k ~= "full" then snap[k] = v end end
      pcall(on_snap, snap)
      return
    end
    if not burst or pages ~= expect or (page or 0) <= last_page then
      burst, bfull, expect = {}, false, pages
    end
    last_page = page or 0
    if tonumber(t.full) == 1 then bfull = true end
    for k, v in pairs(t) do
      if k ~= "page" and k ~= "pages" and k ~= "full" and k ~= "guild" then
        if is_list(v) and is_list(burst[k]) then
          for _, e in ipairs(v) do burst[k][#burst[k] + 1] = e end
        else
          burst[k] = v
        end
      end
    end
    if page == pages then
      if bfull then
        local keep = {}
        for k, v in pairs(snap) do if not paged_keys[k] then keep[k] = v end end
        snap = keep
      end
      for k, v in pairs(burst) do snap[k] = v; paged_keys[k] = true end
      burst, bfull, expect, last_page = nil, false, nil, 0
      pcall(on_snap, snap)
    end
  end)
end

local function feed(pkg, set, sections)
  gasm(pkg, function(snap)
    set(snap)
    for _, s in ipairs(sections) do dirty[s] = true end
    schedule_flush()
  end)
end

feed("Guild.State",   function(s) ST = s end,  { "status" })
feed("Guild.Companions", function(s) COMP = s end, { "status" })

-- Guild.Skills is always paged and sent on a change, so it is not put through the
-- assembler: each page is merged by category number as it lands (a "full": 1 first page
-- starts over). A message with no pages is the whole list.
do
  local bycat, scalars = {}, {}
  scrye.onGmcp("Guild.Skills", function(json)
    local ok, t = pcall(scrye.json.decode, json)
    if not ok or type(t) ~= "table" or not ours(t) then return end
    local page, pages = tonumber(t.page), tonumber(t.pages)
    if tonumber(t.full) == 1 and (page or 1) == 1 then bycat, scalars = {}, {} end
    for k, v in pairs(t) do
      if k ~= "cats" and k ~= "page" and k ~= "pages" and k ~= "full" and k ~= "guild" then scalars[k] = v end
    end
    local seen = SK.cats ~= nil
    if type(t.cats) == "table" then
      if not pages then bycat = {} end
      for _, c in ipairs(t.cats) do
        if type(c) == "table" and tonumber(c.cat) then bycat[tonumber(c.cat)] = c end
      end
      seen = true
    end
    local snap = {}
    for k, v in pairs(scalars) do snap[k] = v end
    if seen then
      snap.cats = {}
      for _, c in pairs(bycat) do snap.cats[#snap.cats + 1] = c end
    end
    SK = snap
    dirty.skills = true
    schedule_flush()
  end)
end

-- the skill texts: eight chunks today, room for more
for n = 0, 15 do
  gasm("Guild.SkillHelp" .. n, function(snap)
    HELP[n] = type(snap.rows) == "table" and snap.rows or {}
    rebuild_skills()
    dirty.skills = true
    schedule_flush()
  end)
end
feed("Guild.Powers",  function(s) PW = s end,  { "powers", "status" })
feed("Guild.Leyline", function(s) LEY = s end, { "leyline" })

-- --------------------------------------------------------------- aliases
-- shhud: the status page in the output window, for a glance without the panel
scrye.addAlias{ pattern = "^shhud$", regex = true, run = function()
  dirty.status = true; flush()
  for line in (scrye.getState(P .. "status") or ""):gmatch("[^\n]+") do
    scrye.print("@{#C9A227,bold}[shaman]@{} " .. line)
  end
end }

-- shaman skill <cat> <name>: what the Skills tab's links run - opens that skill's text at
-- the top of the tab; the same link again, or a bare 'shaman skill', closes it
scrye.addAlias{ pattern = "^shaman skill$", regex = true, run = function()
  DETAIL = nil; dirty.skills = true; flush()
end }
scrye.addAlias{ pattern = "^shaman skill (\\d+ .+)$", regex = true, run = function(arg)
  local cat, name = S(arg):match("^(%d+) (.+)$")
  local sk = cat and find_skill(cat, name)
  if not sk then
    scrye.print("@{#C9A227,bold}[shaman]@{} no skill called '" .. esc(name or arg) .. "' in that category")
    return
  end
  if DETAIL and DETAIL.cat == sk.cat and DETAIL.name == sk.name then DETAIL = nil
  else DETAIL = { cat = sk.cat, name = sk.name } end
  dirty.skills = true; flush()
end }

-- --------------------------------------------------------------- panel
scrye.addPanel{
  title = "Shaman",
  width = 440,
  accent = "#C9A227",          -- signature: ochre
  tabs = {
    { title = "Status", widgets = {
        { type = "value", text = "", bind = P .. "summary", color = "info" },
        { type = "text",  bind = P .. "status" },
    } },
    { title = "Skills",  widgets = { { type = "text", bind = P .. "skills" } } },
    { title = "Powers",  widgets = { { type = "text", bind = P .. "powers" } } },
    { title = "Leyline", widgets = { { type = "text", bind = P .. "leyline" } } },
  },
}

-- ------------------------------------------------------------------ init
for s in pairs(BUILDERS) do dirty[s] = true end
flush()
