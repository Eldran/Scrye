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
-- 0.3.0 (6 Dec 2026) adds what the feed does not carry, from the guild's own help pages
-- and its `shskills` listing: each skill's tier and, in Comes Spiritualis, its spirit; and
-- the commands behind the links - `shmaintain <name>` toggles any raised power or bond
-- and is remembered, `shactivate <name>` raises or drops a De Societate bond at once,
-- `shhelp skills/<name>` is a skill's page (a click on a skill), `shley` and `shcompanion` the game's own views.
-- NOT SEEN LIVE: that shmaintain / shactivate take the full lower-case name.
-- Levels and training costs are not in the feed at all: they are read off the screen when
-- `shskills` is run (see read_shskills) and set against the live GXP of Guild.Skills.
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

-- The bar: twenty solid cells running from a light ochre at the empty end to a dark one
-- at the full end, each cell its own step of the way, so a fuller bar reaches a darker
-- colour; the cells not reached are dim. (The host's gauge widget has one colour a bar,
-- so the bars are text, as 3S Elemental's are.) Used for the Vis pools and for the
-- Session tab's shares.
local SHARE_FROM, SHARE_TO = { 0xF6, 0xE7, 0xA9 }, { 0x8A, 0x65, 0x0A }   -- light ochre -> dark ochre
local SHARE_CELLS = 20
local SHARE = {}
for i = 1, SHARE_CELLS do
  local t = (i - 1) / (SHARE_CELLS - 1)
  local function mix(k) return math.floor(SHARE_FROM[k] + (SHARE_TO[k] - SHARE_FROM[k]) * t + 0.5) end
  SHARE[i] = string.format("@{#%02X%02X%02X}\u{2588}@{}", mix(1), mix(2), mix(3))
end
local function share_bar(pct)
  local n = math.max(0, math.min(SHARE_CELLS, math.floor(pct * SHARE_CELLS / 100 + 0.5)))
  -- anything above nothing shows at least one cell
  if n == 0 and pct > 0 then n = 1 end
  return table.concat(SHARE, "", 1, n) .. (n < SHARE_CELLS and col("dim", string.rep("\u{2591}", SHARE_CELLS - n)) or "")
end

-- the bar for a pool, and "cur / max" beside it, the number in the pool's own colour (full
-- is good); with no max, just the number
local function pool(cur, max)
  cur, max = N(cur), N(max)
  if max <= 0 then return esc(comma(cur)) end
  local pct = math.max(0, math.min(100, cur * 100 / max))
  return share_bar(pct) .. "  " .. col(pctcol(pct), comma(cur)) .. col("dim", " / " .. comma(max))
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
local LV = {}            -- cat -> { [name] = { lvl, max, cost, locked, capped } }: the last `shskills` read
local LV_GXP = {}        -- cat -> the GXP its `shskills` heading printed
local WILDS = nil         -- the last `shmap` read: { rows = { "..hf^", ... }, seed, x, y, wild = { {name, n}, ... } }
local ready_counts, cat_name   -- defined further down (Skills tab), used by the Status page above it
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
    add("@{info,click=shcompanion}Companions@{}   " .. (n > 0 and esc(comma(n)) or col("dim", "none"))
        .. (has(COMP, "bond_cap") and col("dim", "   bond cap " .. comma(COMP.bond_cap)) or ""))
  end

  do
    local rc = ready_counts()
    if #rc > 0 then
      local bits, total = {}, 0
      for _, r in ipairs(rc) do bits[#bits + 1] = cat_name(r.cat) .. " " .. r.n; total = total + r.n end
      add("Train        " .. col("success", total .. (total == 1 and " skill" or " skills") .. " ready") .. col("dim", "   shtrain, or the Skills tab"))
      add("  " .. col("dim", table.concat(bits, ", ")))
    end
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
-- Tier and spirit are not on the wire either. The tiers are from the guild's help pages
-- (every skill's page says Path and Tier; read 6 Dec 2026), and `shskills` shows the same
-- thing as indent. The Comes Spiritualis "Ictus Gravis" has no page of its own - its tier
-- is its indent in `shskills`, as are the six spirit groups, in that listing's order. A
-- skill that is not in these tables is simply shown without a tier.
local TIERS = {
  [0] = {
    [1] = "Custodio|Depellere|Ictum Excipere|Ictus Gravis|Responsum Ictu|Simulatus Impetus|Ungues Spiritualis|Vitare",
    [2] = "Vis Terrae",
  },
  [1] = {
    [1] = "Distrahere|Furor|Mordere|Rastrum",
    [2] = "Agnosce|Conscientia Tactica|Dissimulatio|Duritia Ursi|Gradus Tacitus|Hiberno|Ictum Intercipere|Impetus Deorsum|Impetus Opportunitatis|Infirmitatem Dignoscere|Splendor Aquilae|Ulula|Vestigia Dignoscere|Visus Nocturnus",
    [3] = "Corrium Crassum|Gratia Aeris|Ictus Gravis|Ictus Vitalis|Impetum Facere|Loricam Penetrare|Sanguinatio|Tremere",
  },
  [2] = {
    [1] = "Aptitudo Spiritualis|Lineas Telluris Nectere|Manifestatio|Recursus Spiritualis|Retexere|Visus Spiritualis",
    [2] = "Impetus Vitae|Incrementum Effrenatum|Lineas Telluris Sanare|Meditatio|Radicare|Ungues Aucti|Volare",
    [3] = "Diluvium Vitae|Flumen Vitae|Fons Virium|Lineas Telluris Urgens|Terrere",
  },
  [3] = {
    [1] = "Herbas Colligere|Restitutio Soli|Scientia Herbarum",
    [2] = "Herbas Para|Sanatio Herbaria",
    [3] = "Venustas Naturae",
  },
  [4] = {
    [1] = "Concordia",
    [2] = "Animum Compendibus Vincire|Corpus Compendibus Vincire|Damnum Repellere|Furor Gregis|Ictum Dissipare|Impetus Ordinatus|Mens Greges|Spiraculum Vitae|Tranquillitas Animi|Vigor Greges",
  },
  [5] = {
    [2] = "Scutum Spiritale",
    [3] = "Scientia Acida|Scientia Energiae|Scientia Fulminum|Scientia Glaciei|Scientia Ignis|Scientia Mentis|Scientia Radiationis|Scientia Venorum",
  },
}
local SPIRITS = {
  { "Ursus Avitus",   "Duritia Ursi|Corrium Crassum|Hiberno" },
  { "Lupus Avitus",   "Ulula|Tremere|Vestigia Dignoscere" },
  { "Lyncis Avitae",  "Dissimulatio|Gradus Tacitus|Impetum Facere" },
  { "Noctua Maiorum", "Conscientia Tactica|Ictus Vitalis|Visus Nocturnus" },
  { "Corvi Aviti",    "Agnosce|Infirmitatem Dignoscere|Loricam Penetrare" },
  { "Aquila Avitea",  "Impetus Deorsum|Sanguinatio|Splendor Aquilae" },
}
local TIER_OF, SPIRIT_OF = {}, {}       -- "cat|Name" -> 1..3 ; "Name" -> spirit (cat 1 only)
for c, byt in pairs(TIERS) do
  for t, names in pairs(byt) do
    for name in names:gmatch("[^|]+") do TIER_OF[c .. "|" .. name] = t end
  end
end
for _, sp in ipairs(SPIRITS) do
  for name in sp[2]:gmatch("[^|]+") do SPIRIT_OF[name] = sp[1] end
end
local TIER_MARK = { "I", "II", "III" }
local TIER_NAME = { "Primary", "Secondary", "Tertiary" }
local function tier_of(sk) return TIER_OF[S(sk.cat) .. "|" .. S(sk.name)] end
local function spirit_of(sk) return tonumber(sk.cat) == 1 and SPIRIT_OF[S(sk.name)] or nil end

cat_name = function(c)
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
  -- lowest tier first, then by name; a skill with no known tier goes last
  for _, list in pairs(SKILLS) do
    table.sort(list, function(x, y)
      local a, b = tier_of(x) or 9, tier_of(y) or 9
      if a ~= b then return a < b end
      return x.name < y.name
    end)
  end
end

local function find_skill(cat, name)
  for _, sk in ipairs(SKILLS[tonumber(cat) or -1] or {}) do
    if sk.name:lower() == S(name):lower() then return sk end
  end
  return nil
end

-- ---- what `shskills` printed ----
-- The feed has no skill's level or the cost of its next one, but the game's own listing
-- does, a framed line each (Joakim's paste, 6 Dec 2026):
--     -~*  De Bello Spirituali  (GXP: 101)                      *~-     a category, its pool
--     -~*  Ungues Spiritualis              12/100 101/117       *~-     level/cap, pool/cost
--     -~*    - Vis Terrae                 (locked)              *~-
--     -~*      - Scientia Radiationis       4/100 capped        *~-
-- One trigger hands every framed line's inside to read_shskills. A category heading
-- starts that category over; the listing's foot (or a heading it does not know) ends the
-- reading, so the guild's other framed pages are left alone.
local CAT_NO = {}
for n, name in pairs(CATS) do CAT_NO[name:lower()] = n end
local reading = nil      -- the category whose rows are arriving

local function read_shskills(inner)
  local text = S(inner):gsub("^%s+", ""):gsub("%s+$", "")
  local cname, gxp = text:match("^(.-)%s+%(GXP:%s*(%d+)%)$")
  if cname then
    reading = CAT_NO[cname:lower()]
    if reading then LV[reading] = {}; LV_GXP[reading] = N(gxp); return true end
    return false
  end
  if not reading then return false end
  if text:find("^shskills%s") or text:find("^shtrain%s") then reading = nil; return false end
  text = text:gsub("^%-%s+", "")
  local name = text:match("^(.-)%s+%(locked%)$")
  if name and name ~= "" then LV[reading][name] = { locked = true }; return true end
  local lvl, max, nxt
  name, lvl, max, nxt = text:match("^(.-)%s+(%d+)/(%d+)%s+(%S+)$")
  if name and name ~= "" then
    local cost = nxt:match("^%d+/(%d+)$")
    LV[reading][name] = { lvl = N(lvl), max = N(max), cost = tonumber(cost), capped = (nxt == "capped") }
    return true
  end
  return false
end

local function cat_rec(c)
  for _, r in ipairs(type(SK.cats) == "table" and SK.cats or {}) do
    if type(r) == "table" and tonumber(r.cat) == c then return r end
  end
  return nil
end

-- the pool to spend: the feed's, which moves as you fight; before the feed, the listing's
local function cat_gxp(c)
  local r = cat_rec(c)
  if r and r.gxp ~= nil then return N(r.gxp) end
  return N(LV_GXP[c])
end

-- A level trained since the listing was read changes that skill's cost, and the feed only
-- says so as the category's total: when it no longer equals the levels read, the costs of
-- that category are old and nothing in it is called ready until `shskills` is read again.
local function stale(c)
  local r = cat_rec(c)
  if not LV[c] or not r or r.levels == nil then return false end
  local sum = 0
  for _, v in pairs(LV[c]) do sum = sum + N(v.lvl) end
  return sum ~= N(r.levels)
end

local function level_of(sk) return LV[tonumber(sk.cat) or -1] and LV[tonumber(sk.cat)][sk.name] or nil end

local function ready(sk)
  local v = level_of(sk)
  if not v or v.locked or v.capped or not v.cost or stale(sk.cat) then return false end
  return cat_gxp(sk.cat) >= v.cost
end

-- how many skills of each category can be trained right now
ready_counts = function()
  local out = {}
  for c, list in pairs(SKILLS) do
    local n = 0
    for _, sk in ipairs(list) do if ready(sk) then n = n + 1 end end
    if n > 0 then out[#out + 1] = { cat = c, n = n } end
  end
  table.sort(out, function(a, b) return a.cat < b.cat end)
  return out
end

-- a skill's name as a link: a click runs `shhelp skills/<skill>`, the game's own page
-- for it (the form the guild's help pages give). The menu on the right button has
-- `shtrain <skill>` (the foot of shskills) and "Show here", which opens the short text the
-- feed carries at the top of this tab. The name goes into a command, so one with anything
-- but letters, digits, spaces, ' and - in it is shown without a link.
-- menu= is the 1.19 form, rclick= what an older host reads, and both go BEFORE click=.
local function plain_name(name) return S(name):find("^[%w' %-]+$") ~= nil end
local function skill_link(sk, colour)
  if not plain_name(sk.name) then return esc(sk.name) end
  return "@{" .. (colour or "info") .. ",menu=Train " .. sk.name .. "|shtrain " .. sk.name
         .. ";Show here|shaman skill " .. sk.cat .. " " .. sk.name
         .. ",rclick=shtrain " .. sk.name
         .. ",click=shhelp skills/" .. sk.name:lower() .. "}" .. esc(sk.name) .. "@{}"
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
    local where = cat_name(open.cat)
    if tier_of(open) then where = where .. " - " .. TIER_NAME[tier_of(open)] end
    if spirit_of(open) then where = where .. " - " .. spirit_of(open) end
    add(col("dim", where))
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

  -- the skills themselves, from Guild.SkillHelp
  local order = {}
  for c in pairs(SKILLS) do order[#order + 1] = c end
  table.sort(order)
  -- levels and costs come from the game's listing, not the feed: say where they stand
  if #order > 0 then
    local any_stale = false
    for c in pairs(LV) do if stale(c) then any_stale = true end end
    add("")
    if next(LV) == nil then
      add("@{info,click=shskills}shskills@{}" .. col("dim", "   run it to see levels and what can be trained"))
    elseif any_stale then
      add("@{warning,click=shskills}shskills@{}" .. col("warning", "   a level has changed - run it again for the new costs"))
    else
      add("@{info,click=shskills}shskills@{}" .. col("dim", "   levels and costs as last listed; GXP is live"))
    end
  end
  for _, c in ipairs(order) do
    add("")
    -- the category's GXP to spend beside its name: the feed's, or the listing's before the feed
    local pool_known = (cat_rec(c) and cat_rec(c).gxp ~= nil) or LV_GXP[c] ~= nil
    add("-- " .. esc(cat_name(c)) .. (pool_known and ("   " .. comma(cat_gxp(c)) .. " GXP") or "") .. " --")
    if stale(c) then add(col("warning", "costs are from before the last level - shskills")) end
    local function row(sk)
      local v = level_of(sk)
      local tail
      if not v then
        -- nothing read from shskills for it: the start of what it does
        local gist = sk.text
        if #gist > 28 then gist = gist:sub(1, 26):gsub("%s+$", "") .. ".." end
        tail = col("dim", gist)
      elseif v.locked then
        tail = col("dim", "        locked")
      else
        tail = esc(string.format("%3d/%-3d ", v.lvl, v.max))
        if v.capped then tail = tail .. col("warning", "capped")
        elseif not v.cost then tail = tail .. ""
        elseif stale(c) then tail = tail .. col("dim", "next " .. comma(v.cost) .. " ?")
        elseif ready(sk) then tail = tail .. col("success", "ready") .. col("dim", "  costs " .. comma(v.cost))
        else tail = tail .. col("dim", "next " .. comma(v.cost) .. ", " .. comma(v.cost - cat_gxp(c)) .. " short") end
      end
      add(col("dim", string.format("%-4s", TIER_MARK[tier_of(sk) or 0] or ""))
          .. skill_link(sk, ready(sk) and "success" or "info")
          .. string.rep(" ", math.max(1, 25 - #sk.name)) .. tail)
    end
    -- the spirits' own skills under their spirit, after the ones any companion has
    for _, sk in ipairs(SKILLS[c]) do if not spirit_of(sk) then row(sk) end end
    for _, sp in ipairs(SPIRITS) do
      local first = true
      for _, sk in ipairs(SKILLS[c]) do
        if spirit_of(sk) == sp[1] then
          if first then add(col("accent", sp[1])); first = false end
          row(sk)
        end
      end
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

local PW_HINTED = false
local function build_powers()
  PW_HINTED = false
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
    if not PW_HINTED then add(col("dim", "click: shmaintain (toggle)   right-click: more")); PW_HINTED = true end
    if k == 2 and has(PW, "party") then
      add("Party        " .. (N(PW.party) ~= 0 and col("success", "active") or col("dim", "none")))
    end
    -- running first, then by name
    table.sort(rows, function(a, b)
      if N(a.on) ~= N(b.on) then return N(a.on) > N(b.on) end
      return nice(a.id) < nice(b.id)
    end)
    for _, p in ipairs(rows) do
      -- A click toggles it with `shmaintain <name>`, which covers every kind and is
      -- remembered over a relog. The menu also has the game's help page and, for a De
      -- Societate bond, `shactivate <name>`: up or down now, nothing recorded.
      local name = nice(p.id)
      local shown = esc(name)
      if plain_name(name) then
        local low = name:lower()
        local menu = "Maintain " .. name .. "|shmaintain " .. low
        if tonumber(p.k) == 2 then menu = menu .. ";Raise or drop now|shactivate " .. low end
        menu = menu .. ";Help " .. name .. "|shhelp skills/" .. low
        shown = "@{info,menu=" .. menu .. ",rclick=shhelp skills/" .. low .. ",click=shmaintain " .. low .. "}" .. esc(name) .. "@{}"
      end
      local line = shown .. string.rep(" ", math.max(1, 27 - #name))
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
  add("@{info,click=shley}shley@{}" .. col("dim", "   the damaged lines and the healing rites, in game"))
  add("")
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

-- ------------------------------------------------------------- Map tab
-- The Shaman Wilds, as `shmap` prints them (Joakim's paste, 6 Dec 2026). The feed has no
-- map, so this too is read off the screen:
--     -~*  The Shaman Wilds                                     *~-     starts it
--     . . . f . . ^ ^ ^ . .                 one line a row, a space between the cells
--     Legend: H hall  f forest  h hills  ^ mountains  . icy plain  = lake  ~ river  X you
--     North is up. Seed 20260827.           ends the grid
--     -~*  Wildlife abroad: bear x3, boar x4, ...               *~-     over one or more lines
-- Between two shmaps the mark follows you by dead reckoning (see on_room).
-- X stands ON a cell and hides its terrain, and H is hidden the same way while you stand
-- in the hall (see read_shmap_end for how what is under X is worked out). The picture is as old as the last shmap: nothing moves X between two.
local TERRAIN = { ["?"] = "not seen yet", H = "the hall", f = "forest", h = "hills", ["^"] = "mountains", ["."] = "icy plain",
                  ["="] = "lake", ["~"] = "river", X = "you" }
local WILDS_PAL = {
  ["."] = "#C4D4DC",                       -- icy plain
  ["f"] = "#208020",                       -- forest
  ["h"] = "#BAB245",                       -- hills
  ["^"] = "#7A7A7A",                       -- mountains
  ["="] = "#2F6FB0", ["~"] = "#3991B7",    -- lake, river
  ["H"] = "#C9A227",                       -- the hall, in the guild's ochre
  ["X"] = "#FF4040",                       -- you
  ["?"] = "#404040",                       -- a cell you stood on that no map has shown bare
}
local map_rows = nil     -- the rows of a map that is arriving, or nil
local SEEN = nil         -- { seed, w, h, cells = { ["x,y"] = ch } }: terrain seen on earlier maps of this seed
local wild_text = nil    -- the wildlife sentence while its lines arrive

local function build_map()
  if not WILDS then
    scrye.setState(P .. "maphdr", "no map yet - press Refresh (shmap)")
    scrye.setState(P .. "map", "")
    scrye.setState(P .. "wildlife", "")
    return
  end
  local hdr = "The Shaman Wilds   " .. #WILDS.rows .. " x " .. #(WILDS.rows[1] or "")
  if WILDS.x then
    hdr = hdr .. "   you at " .. (WILDS.x + 1) .. "," .. (WILDS.y + 1)
    if WILDS.under then hdr = hdr .. " (" .. (WILDS.under == "H" and "the hall" or (TERRAIN[WILDS.under] or WILDS.under)) .. ")" end
  end
  if WILDS.seed then hdr = hdr .. "   seed " .. WILDS.seed end
  if WILDS.lost then hdr = hdr .. "   - you have moved: Refresh"
  elseif WILDS.steps then hdr = hdr .. "   - followed " .. WILDS.steps .. (WILDS.steps == 1 and " step" or " steps") end
  scrye.setState(P .. "maphdr", hdr)
  scrye.setState(P .. "map", table.concat(WILDS.rows, "\n"))
  local L = {}
  local add = mkadd(L)
  if WILDS.wild and #WILDS.wild > 0 then
    add("-- Wildlife abroad --")
    local total, bits = 0, {}
    for _, w in ipairs(WILDS.wild) do
      total = total + w.n
      bits[#bits + 1] = esc(string.format("%-9s", w.name)) .. col("info", string.format("%3d", w.n))
    end
    -- three to a line
    for i = 1, #bits, 3 do add(table.concat({ bits[i], bits[i + 1], bits[i + 2] }, "    ")) end
    add(col("dim", total .. " in all"))
  end
  scrye.setState(P .. "wildlife", table.concat(L, "\n"))
end

-- a framed line while a map may be starting or its wildlife arriving; true if it was ours
local function read_shmap_framed(inner)
  local text = S(inner):gsub("^%s+", ""):gsub("%s+$", "")
  if text == "The Shaman Wilds" then map_rows = {}; wild_text = nil; return true end
  if text:find("^Wildlife abroad:") then wild_text = text:gsub("^Wildlife abroad:%s*", ""); return true end
  if wild_text then
    if text ~= "" and not text:find("^[~%-%*]+$") then wild_text = wild_text .. " " .. text; return true end
    -- the rule under the sentence: it is whole
    if WILDS then
      WILDS.wild = {}
      for name, n in wild_text:gmatch("([%a][%a %-']-)%s+x(%d+)") do
        WILDS.wild[#WILDS.wild + 1] = { name = name, n = N(n) }
      end
      dirty.map = true; schedule_flush()
    end
    wild_text = nil
    return true
  end
  return false
end

-- one line of the grid: cells with a space between them
local function read_shmap_row(line)
  if not map_rows then return end
  local row = S(line):gsub("%s+$", "")
  if #row < 9 or #row % 2 == 0 then return end
  local cells = {}
  for i = 1, #row do
    local ch = row:sub(i, i)
    if i % 2 == 1 then
      if ch == " " then return end
      cells[#cells + 1] = ch
    elseif ch ~= " " then
      return
    end
  end
  cells = table.concat(cells)
  -- every row of one map is as wide as its first
  if map_rows[1] and #map_rows[1] ~= #cells then return end
  map_rows[#map_rows + 1] = cells
end

-- "North is up. Seed N." closes the grid
local function read_shmap_end(seed)
  if not map_rows then return end
  local rows = map_rows
  map_rows = nil
  if #rows == 0 then return end
  local w = { rows = rows, seed = tonumber(seed), wild = WILDS and WILDS.wild or nil }
  local hall = false
  for y, r in ipairs(rows) do
    local x = r:find("X", 1, true)
    if x then w.x, w.y = x - 1, y - 1 end
    if r:find("H", 1, true) then hall = true end
  end
  -- What X stands on. The hall is always on the map, so a map with no H has it under X
  -- (Joakim, 6 Dec 2026). Otherwise it is whatever an earlier map of the same seed showed
  -- in that cell, if one did.
  if not (SEEN and SEEN.seed == w.seed and SEEN.h == #rows and SEEN.w == #rows[1]) then
    SEEN = { seed = w.seed, h = #rows, w = #rows[1], cells = {} }
  end
  for y, r in ipairs(rows) do
    for x = 1, #r do
      local ch = r:sub(x, x)
      if ch ~= "X" then SEEN.cells[(x - 1) .. "," .. (y - 1)] = ch end
    end
  end
  if w.x then
    if not hall then w.under = "H"; SEEN.cells[w.x .. "," .. w.y] = "H"
    else w.under = SEEN.cells[w.x .. "," .. w.y] end
  end
  WILDS = w
  dirty.map = true; schedule_flush()
end

-- ---- following you between two shmaps ----
-- The guild sends no map and no position (asked, 6 Dec 2026), so between two `shmap`s
-- the mark is moved by dead reckoning on Room.Info, which every room sends: in the wilds
-- (area "Shaman Wilds") a new room number means a step, and its direction is the exit of
-- the room before that leads to the new number - or, where the exits carry no numbers,
-- the direction last typed. NOT SEEN LIVE: no capture has a walk in the wilds in it. A
-- move the plugin cannot read (no direction, off the edge) marks the position as lost
-- rather than guessing, and the next shmap always puts it right. Arriving in the hall
-- puts the mark on the hall, when the map has shown where that is.
local STEP = { n = { 0, -1 }, s = { 0, 1 }, e = { 1, 0 }, w = { -1, 0 },
               ne = { 1, -1 }, nw = { -1, -1 }, se = { 1, 1 }, sw = { -1, 1 } }
local LONG = { north = "n", south = "s", east = "e", west = "w", northeast = "ne", northwest = "nw",
               southeast = "se", southwest = "sw" }
local HALL_ROOM = "the shaman guild hall"
local last_room = nil    -- { num, exits, wilds } of the room before
local typed_dir = nil    -- the last direction typed since the last Room.Info

local function cell_at(x, y)
  local r = WILDS.rows[y + 1]
  return r and r:sub(x + 1, x + 1) or ""
end
local function set_cell(x, y, ch)
  local r = WILDS.rows[y + 1]
  if r then WILDS.rows[y + 1] = r:sub(1, x) .. ch .. r:sub(x + 2) end
end

-- put the mark on (nx, ny): the cell left gets its terrain back, "?" if never seen
local function mark_at(nx, ny)
  if WILDS.x then set_cell(WILDS.x, WILDS.y, WILDS.under or "?") end
  local there = cell_at(nx, ny)
  WILDS.under = (there ~= "X" and there ~= "?" and there ~= "") and there or (SEEN and SEEN.cells[nx .. "," .. ny]) or nil
  WILDS.x, WILDS.y = nx, ny
  set_cell(nx, ny, "X")
end

local function hall_cell()
  if not SEEN then return nil end
  for key, ch in pairs(SEEN.cells) do
    if ch == "H" then
      local x, y = key:match("^(%d+),(%d+)$")
      return tonumber(x), tonumber(y)
    end
  end
  return nil
end

local function on_room(t)
  local here = { num = tonumber(t.num), exits = type(t.exits) == "table" and t.exits or {},
                 wilds = S(t.area):lower():find("shaman wilds", 1, true) ~= nil }
  local before, typed = last_room, typed_dir
  last_room, typed_dir = here, nil
  if not WILDS or not WILDS.x or not here.wilds then return end
  if S(t.name):lower() == HALL_ROOM then
    local hx, hy = hall_cell()
    if hx and not (hx == WILDS.x and hy == WILDS.y and not WILDS.lost) then
      mark_at(hx, hy); WILDS.lost = nil; WILDS.steps = (WILDS.steps or 0) + 1
      dirty.map = true; schedule_flush()
    end
    return
  end
  if not before or not before.wilds or before.num == here.num then return end
  -- the exit of the room before that leads here, if exactly one does
  local dir, n = nil, 0
  for k, v in pairs(before.exits) do
    if tonumber(v) and tonumber(v) ~= 0 and tonumber(v) == here.num then dir = S(k):lower(); n = n + 1 end
  end
  if n ~= 1 then dir = typed end
  dir = LONG[dir or ""] or dir
  local d = STEP[dir or ""]
  if WILDS.lost then return end
  if not d then WILDS.lost = true; dirty.map = true; schedule_flush(); return end
  local nx, ny = WILDS.x + d[1], WILDS.y + d[2]
  if ny < 0 or ny >= #WILDS.rows or nx < 0 or nx >= #WILDS.rows[1] then
    WILDS.lost = true
  else
    mark_at(nx, ny); WILDS.steps = (WILDS.steps or 0) + 1
  end
  dirty.map = true; schedule_flush()
end

-- a click on the map says what is there and how far it is from you
local function map_click(cx, cy, ch)
  if not WILDS or ch == nil or ch == "" or ch == " " then return end
  local what = TERRAIN[ch] or ("'" .. tostring(ch) .. "'")
  if ch == "X" and WILDS.under then
    what = what .. ", " .. (WILDS.under == "H" and "in the hall" or ("on " .. (TERRAIN[WILDS.under] or WILDS.under)))
  end
  local where = ""
  if WILDS.x and not (cx == WILDS.x and cy == WILDS.y) then
    local dx, dy = cx - WILDS.x, cy - WILDS.y
    local bits = {}
    if dy ~= 0 then bits[#bits + 1] = math.abs(dy) .. (dy < 0 and " north" or " south") end
    if dx ~= 0 then bits[#bits + 1] = math.abs(dx) .. (dx < 0 and " west" or " east") end
    where = " - " .. table.concat(bits, ", ") .. " of you"
  end
  scrye.print("@{#C9A227,bold}[shaman]@{} " .. esc(what) .. col("dim", " (" .. (cx + 1) .. "," .. (cy + 1) .. ")" .. where))
end

-- ------------------------------------------------------------- Session tab
-- What this session has earned, worked out from the feed alone:
--   Guild.Skills  each category's GXP pool, sent when it changes. A rise is GXP earned.
--                 A fall is GXP spent on training and is left out - the feed does not
--                 label it, so a rise and a fall landing in one message read low by the
--                 fall. The first pool seen for a category is where counting starts.
--   Char.Combat   attacker and rounds: a fight runs while there is an attacker, and a
--                 new name is a new fight. GXP that lands within a few seconds of a
--                 fight's end is still that fight's (the kill's own share arrives late).
--   Guild.State   combat_age, the guild's own count of seconds spent fighting.
-- Lifetime figures are not in the feed. The session starts over on a new connection and
-- with the Reset button.
local SES
local function session_reset()
  SES = { start = nil, gxp = 0, bycat = {}, prev = {}, fights = 0, rounds = 0, fight_gxp = 0,
          combat0 = nil, combat = nil, fight = nil, last_end = nil, recent = {} }
end
session_reset()
local is_shaman = false     -- a shaman's Guild.State has been seen: Char.Combat carries no guild stamp
local function now() return os.time() end

local function close_fight()
  local f = SES.fight
  if not f then return end
  SES.fight = nil
  SES.fights = SES.fights + 1
  SES.rounds = SES.rounds + f.rounds
  SES.last_end = now()
  table.insert(SES.recent, 1, f)
  while #SES.recent > 8 do table.remove(SES.recent) end
end

-- one category record of Guild.Skills, as it arrives
local function session_cat(rec)
  local c = tonumber(rec.cat)
  if not c or rec.gxp == nil then return end
  local prev = SES.prev[c]
  SES.prev[c] = N(rec.gxp)
  if not SES.start then SES.start = now() end
  if not prev then return end
  local gain = N(rec.gxp) - prev
  if gain <= 0 then return end
  SES.gxp = SES.gxp + gain
  SES.bycat[c] = (SES.bycat[c] or 0) + gain
  local f = SES.fight
  if not f and SES.recent[1] and SES.last_end and now() - SES.last_end <= 4 then f = SES.recent[1] end
  if f then f.gxp = f.gxp + gain; SES.fight_gxp = SES.fight_gxp + gain end
end

local function session_combat(t)
  if not is_shaman then return end
  local who = S(t.attacker)
  if who == "" then close_fight(); return end
  if SES.fight and SES.fight.name ~= who then close_fight() end
  if not SES.fight then SES.fight = { name = who, rounds = 0, gxp = 0 } end
  if N(t.rounds) > SES.fight.rounds then SES.fight.rounds = N(t.rounds) end
end

local function rate(n, d) return d > 0 and string.format("%.1f", n / d) or "-" end

local function build_session()
  local L = {}
  local add = mkadd(L)
  if not SES.start then
    add("waiting for Guild.Skills...")
    scrye.setState(P .. "session", table.concat(L, "\n"))
    scrye.setState(P .. "session_fights", "")
    return
  end
  local secs = math.max(0, now() - SES.start)
  local csecs = (SES.combat and SES.combat0) and math.max(0, SES.combat - SES.combat0) or 0
  local rounds = SES.rounds + (SES.fight and SES.fight.rounds or 0)
  add("-- Session --")
  add("Time         " .. esc(fmt_span(secs))
      .. (csecs > 0 and col("dim", "   in combat " .. fmt_span(csecs)
            .. (secs > 0 and (" (" .. math.floor(csecs * 100 / secs + 0.5) .. "%)") or "")) or ""))
  add("GXP earned   " .. col("success", comma(SES.gxp))
      .. (SES.gxp ~= SES.fight_gxp and col("dim", "   " .. comma(SES.fight_gxp) .. " of it in fights") or ""))
  add("Per hour     " .. esc(secs >= 60 and comma(SES.gxp * 3600 / secs) or "-")
      .. (csecs >= 60 and col("dim", "   " .. comma(SES.fight_gxp * 3600 / csecs) .. " per hour of combat") or ""))
  add("Per round    " .. esc(rate(SES.fight_gxp, rounds)) .. col("dim", "   over " .. comma(rounds) .. (rounds == 1 and " round" or " rounds")))
  add("Per fight    " .. esc(rate(SES.fight_gxp - (SES.fight and SES.fight.gxp or 0), SES.fights))
      .. col("dim", "   over " .. comma(SES.fights) .. (SES.fights == 1 and " fight" or " fights")))

  if SES.fight then
    local f = SES.fight
    add("")
    add("-- This fight --")
    add(esc(f.name))
    add("  " .. col("dim", "round ") .. esc(comma(f.rounds)) .. col("dim", "   gxp ") .. col("success", comma(f.gxp))
        .. col("dim", "   per round ") .. esc(rate(f.gxp, f.rounds)))
  end

  -- What each category earned, biggest first, with the gradient bar of its share.
  local cats = {}
  for c, n in pairs(SES.bycat) do cats[#cats + 1] = { c = c, n = n } end
  if #cats > 0 then
    table.sort(cats, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.c < b.c end)
    add("")
    add("-- By category --")
    for _, r in ipairs(cats) do
      local pct = r.n * 100 / SES.gxp
      add(esc(string.format("%-19s %7s ", cat_name(r.c), comma(r.n))) .. share_bar(pct)
          .. col("dim", string.format(" %3d%%", math.floor(pct + 0.5))))
    end
  end
  scrye.setState(P .. "session", table.concat(L, "\n"))

  -- the fights, in a text of their own
  L = {}
  add = mkadd(L)
  if #SES.recent > 0 then
    add("-- Last fights --")
    add(col("dim", string.format("%-30s %6s %6s %7s", "", "Rounds", "GXP", "/round")))
    for _, f in ipairs(SES.recent) do
      local name = #f.name > 30 and (f.name:sub(1, 28) .. "..") or f.name
      add(esc(string.format("%-30s %6s %6s %7s", name, comma(f.rounds), comma(f.gxp), rate(f.gxp, f.rounds))))
    end
  end
  scrye.setState(P .. "session_fights", table.concat(L, "\n"))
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

local BUILDERS = { status = build_status, skills = build_skills, powers = build_powers, leyline = build_leyline, map = build_map, session = build_session }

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

-- `shskills` is asked for once per connection, so the levels are there without a click:
-- on the first Guild.State stamped shaman (a login, a reconnect, or this plugin loading
-- into a running session), a few seconds on so it lands after the login's own output.
-- Another guild's character never gets it sent. A new connection may be another
-- character, so what was read before is dropped.
local asked = false
feed("Guild.State", function(s)
  ST = s
  is_shaman = true
  -- the guild's own clock of seconds in combat: the session counts from the first one seen
  if s.combat_age ~= nil then
    SES.combat = N(s.combat_age)
    if not SES.combat0 then SES.combat0 = SES.combat end
  end
  dirty.session = true
  if not asked then
    asked = true
    scrye.after(3, function() scrye.send("shskills") end)
  end
end, { "status" })
if scrye.onConnect then
  scrye.onConnect(function()
    asked = false
    LV = {}; LV_GXP = {}; reading = nil
    WILDS = nil; map_rows = nil; wild_text = nil; SEEN = nil
    last_room = nil; typed_dir = nil
    session_reset(); is_shaman = false; dirty.session = true
    dirty.skills = true; dirty.status = true; dirty.map = true
    schedule_flush()
  end)
end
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
        if type(c) == "table" and tonumber(c.cat) then bycat[tonumber(c.cat)] = c; session_cat(c) end
      end
      dirty.session = true
      seen = true
    end
    local snap = {}
    for k, v in pairs(scalars) do snap[k] = v end
    if seen then
      snap.cats = {}
      for _, c in pairs(bycat) do snap.cats[#snap.cats + 1] = c end
    end
    SK = snap
    dirty.skills = true; dirty.status = true
    schedule_flush()
  end)
end

-- the skill texts: eight chunks today, room for more
for n = 0, 15 do
  gasm("Guild.SkillHelp" .. n, function(snap)
    HELP[n] = type(snap.rows) == "table" and snap.rows or {}
    rebuild_skills()
    dirty.skills = true; dirty.status = true
    schedule_flush()
  end)
end
feed("Guild.Powers",  function(s) PW = s end,  { "powers", "status" })
feed("Guild.Leyline", function(s) LEY = s end, { "leyline" })

-- every framed line the guild prints; read_shskills picks the listing's out
if scrye.addTrigger then
  scrye.addTrigger{ pattern = [[^\s*-~\*(.*)\*~-\s*$]], regex = true, run = function(inner)
    if read_shmap_framed(inner) then return end
    if read_shskills(inner) then dirty.skills = true; dirty.status = true; schedule_flush() end
  end }
  -- shmap's grid lines are not framed: a row of single cells, and the line that ends them
  scrye.addTrigger{ pattern = [[^((?:\S ){4,}\S?)\s*$]], regex = true, run = function(line) read_shmap_row(line) end }
  scrye.addTrigger{ pattern = [[^North is up\. Seed (\d+)]], regex = true, run = function(seed) read_shmap_end(seed) end }
end

-- the fight in hand, for the Session tab
scrye.onGmcp("Char.Combat", function(json)
  local ok, t = pcall(scrye.json.decode, json)
  if ok and type(t) == "table" then
    session_combat(t)
    dirty.session = true; schedule_flush()
  end
end)

-- where you walk: Room.Info for the step, the command line for its direction
scrye.onGmcp("Room.Info", function(json)
  local ok, t = pcall(scrye.json.decode, json)
  if ok and type(t) == "table" then pcall(on_room, t) end
end)
if scrye.onCommand then
  scrye.onCommand(function(cmd)
    local c = S(cmd):lower():gsub("^%s+", ""):gsub("%s+$", "")
    c = LONG[c] or c
    if STEP[c] then typed_dir = c end
  end)
end

-- --------------------------------------------------------------- aliases
-- shhud: the status page in the output window, for a glance without the panel
scrye.addAlias{ pattern = "^shhud$", regex = true, run = function()
  dirty.status = true; flush()
  for line in (scrye.getState(P .. "status") or ""):gmatch("[^\n]+") do
    scrye.print("@{#C9A227,bold}[shaman]@{} " .. line)
  end
end }

-- shaman skill <cat> <name>: "Show here" on a skill's menu - opens that skill's text at
-- the top of the tab; the same again, or a bare 'shaman skill', closes it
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
    { title = "Skills",  widgets = {
        -- levels and costs are read off the screen (read_shskills): the button asks for them
        { type = "buttonrow", buttons = {
            { text = "Refresh (shskills)", action = function() scrye.send("shskills") end },
        } },
        { type = "text", bind = P .. "skills" },
    } },
    { title = "Powers",  widgets = { { type = "text", bind = P .. "powers" } } },
    { title = "Leyline", widgets = { { type = "text", bind = P .. "leyline" } } },
    { title = "Map", widgets = {
        { type = "buttonrow", buttons = {
            { text = "Refresh (shmap)", action = function() scrye.send("shmap") end },
        } },
        { type = "value", text = "", bind = P .. "maphdr", color = "info" },
        { type = "colorgrid", bind = P .. "map", palette = WILDS_PAL, cell = 16, onClick = map_click },
        { type = "label", color = "dim",
          text = "X you  H hall  f forest  h hills  ^ mountains  . icy plain  = lake  ~ river   North is up. Click a cell for what it is." },
        { type = "text", bind = P .. "wildlife" },
    } },
    { title = "Session", widgets = {
        { type = "buttonrow", buttons = {
            { text = "Reset session", action = function()
                local keep = SES.prev
                session_reset()
                -- the pools already seen stay the starting point, so nothing is counted twice
                SES.prev = keep; SES.start = now()
                SES.combat0 = ST.combat_age ~= nil and N(ST.combat_age) or nil; SES.combat = SES.combat0
                dirty.session = true; flush()
              end },
        } },
        { type = "text", bind = P .. "session" },
        { type = "text", bind = P .. "session_fights" },
    } },
  },
}

-- ------------------------------------------------------------------ init
for s in pairs(BUILDERS) do dirty[s] = true end
flush()
