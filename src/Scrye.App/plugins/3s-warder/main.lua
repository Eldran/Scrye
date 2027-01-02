-- 3S Warder -- the Warder guild HUD, built on the Guild.* GMCP packages the guild's own feed
-- sends. 3Scapes only.
--
-- Built from Rocky's capture (2 Jan 2027, Joakim's own warder, guild level 92: 85 minutes of
-- fighting around Angarboda). What a field means is taken from its name and from how it moved;
-- where that is a reading and not a fact it says so here and the panel shows the server's word.
--
-- Packages consumed (all stamped "guild": "warder"):
--   Guild.State   TWO pages at login, one field or two at a time after that:
--                   focus{current,max,delta}   the guild pool, 850; delta is the last change
--                   bars{gp1,gp1_max,gp2,gp2_max}   the same focus, and the voids
--                   glvl, darkfriends_killed, box, salutes (a sentence)
--                   skills{}, talents{}        name -> level; the feed has no maximum for them
--                   treasury
--   Guild.Info    whole at login, then changes:
--                   gxp{total,gtnl,spent,to_spend}   gtnl is what is left to the next level
--                   tgxp{}, cgpx{} (sic)       spent / to_spend: read as the gxp of the two
--                                              other things a warder trains, talents and character
--                   voids{}, boils{}           current / max
--                   next_reset                 a percent, counting up. It wrapped the same second
--                                              the voids went from 0 back to 3
--                   cstrat                     "assist balefire"
--                   pwards                     "A*S*F*W*E": the five Powers in an order the
--                                              player has chosen (another warder had F*W*A*E*S)
--                   baijan                     "Cair"
--                   gp1_name / gp2_name        "Focus" / "Voids"
--   Guild.Extra   character{}                  seafolk, aiel, borderlander ... -> level
--
-- The feed's own rules (the same as the Priests'): full: 1 replaces the picture, a message
-- without it is merged in, and a set of numbered pages is gathered before use.
--
-- Hit points and the coffin are Char.Vitals, which 3S Vitals draws. The package NAMES are
-- shared with every other guild, so a message stamped with another is left alone.

local P = "plugin." .. scrye.id .. "."
local GUILD = "warder"

-- ---------------------------------------------------------------- helpers
local function esc(s) return (tostring(s or ""):gsub("@", "@@")) end
local function col(c, s) return "@{" .. c .. "}" .. esc(s) .. "@{}" end
local function S(x) return x == nil and "" or tostring(x) end
local function N(x) return tonumber(x) or 0 end
local function T(x) return type(x) == "table" and x or {} end
local function now() return os.time() end
local function clamp(v) return math.max(0, math.min(100, v)) end

local function comma(n)
  local s, k = tostring(math.floor(N(n))), nil
  repeat s, k = s:gsub("^(%-?%d+)(%d%d%d)", "%1,%2") until k == 0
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
  if v >= 75 then return "success" end
  if v >= 40 then return "warning" end
  return "error"
end

local function nice(key) return (S(key):gsub("_", " "):gsub("^%l", string.upper)) end
local function sorted_keys(t)
  local ks = {}
  for k in pairs(t) do ks[#ks + 1] = tostring(k) end
  table.sort(ks)
  return ks
end
local function is_list(v) return type(v) == "table" and v[1] ~= nil end

-- A widget's key holds rows of tab-separated fields read as markup, so a tab or a line break
-- from the game becomes a space and an '@' is doubled.
local function cell(x) return (S(x):gsub("[\t\r\n]", " "):gsub("@", "@@")) end
local function row(...)
  local f = table.pack(...)
  for i = 1, f.n do f[i] = cell(f[i]) end
  return table.concat(f, "\t")
end
local function put(key, rows) scrye.setState(P .. key, table.concat(rows, "\n")) end
local function set(key, v) scrye.setState(P .. key, v) end

local G_FOCUS  = { "#0F5A4A", "#8CEBCB" }   -- jade
local G_CLOCK  = { "#3A4658", "#D6E2F2" }   -- steel

local function meter(label, cur, max, caption, g, capcol)
  return row(label, N(cur), N(max), caption, g[1], g[2], capcol or "")
end
local function pool_meter(label, cur, max, g)
  cur, max = N(cur), N(max)
  if max <= 0 then return meter(label, 0, 100, comma(cur), g) end
  return meter(label, cur, max, comma(cur) .. " / " .. comma(max), g, pctcol(cur * 100 / max))
end

-- ------------------------------------------------------------- snapshots
local ST, INFO, EX = {}, {}, {}
local now_guild = nil          -- the last guild stamp seen on any Guild.* message

-- ------------------------------------------------------- clocks and pace
-- next_reset is a whole number that steps up by one and starts over; nothing on the wire says
-- how fast (about 12 seconds a step in the capture), so the pace is taken from its steps.
local clocks = {}
local function clock_sample(name, v)
  if v == nil then return end
  v = N(v)
  local c = clocks[name]
  if not c then clocks[name] = { steps = {}, prev = v }; return end
  if v < c.prev then c.steps = {} end
  if v ~= c.prev then
    local t = now()
    c.steps[#c.steps + 1] = { t = t, v = v }
    while #c.steps > 2 and t - c.steps[2].t >= 900 do table.remove(c.steps, 1) end
    local a, b = c.steps[1], c.steps[#c.steps]
    if b.t > a.t and b.v > a.v then c.rate = (b.v - a.v) / (b.t - a.t) end
  end
  c.prev = v
end
local function clock_meter(label, name)
  local c = clocks[name]
  if not c then return nil end
  local caption = comma(c.prev) .. "%"
  if c.rate then
    local last = c.steps[#c.steps]
    local left = (100 - c.prev) / c.rate - (last and (now() - last.t) or 0)
    caption = caption .. "   " .. fmt_span(math.max(0, left))
  end
  return meter(label, clamp(c.prev), 100, caption, G_CLOCK)
end

-- gxp an hour over the last half hour, standing still included, once two minutes have been
-- seen. A lower total than last time is another count: start over.
local gx = {}
local function gxp_sample(v)
  if v == nil then return end
  v = N(v)
  if #gx > 0 and v < gx[#gx].v then gx = {} end
  local t = now()
  gx[#gx + 1] = { t = t, v = v }
  while #gx > 2 and t - gx[2].t >= 1800 do table.remove(gx, 1) end
end
local function gxp_rate()
  local a, b = gx[1], gx[#gx]
  if not a or now() - a.t < 120 or b.v <= a.v then return nil end
  return (b.v - a.v) / (now() - a.t)       -- gxp a second
end

-- focus: the net change a minute over the last minute, spending and regeneration together.
-- The feed is silent while focus stands still, so a figure holds until the next one comes.
local fo = {}
local function focus_sample(v)
  if v == nil then return end
  v = N(v)
  if #fo > 0 and fo[#fo].v == v then return end
  fo[#fo + 1] = { t = now(), v = v }
  while #fo > 1 and fo[2].t <= now() - 60 do table.remove(fo, 1) end
end
local function focus_flow()
  while #fo > 1 and fo[2].t <= now() - 60 do table.remove(fo, 1) end
  if #fo < 2 then return nil end
  local from = math.max(fo[1].t, now() - 60)
  if now() - from < 15 then return nil end
  local r = (fo[#fo].v - fo[1].v) / (now() - from) * 60
  if math.abs(r) < 1 then return nil end
  return r
end

-- The voids come twice, as Guild.Info voids and as Guild.State gp2: the one that moved last.
local voids, voids_max, last_gp2, last_void = nil, nil, nil, nil
local function voids_sample()
  local b, v = T(ST.bars), T(INFO.voids)
  if b.gp2 ~= nil and b.gp2 ~= last_gp2 then last_gp2 = b.gp2; voids = N(b.gp2) end
  if v.current ~= nil and v.current ~= last_void then last_void = v.current; voids = N(v.current) end
  voids_max = v.max or b.gp2_max or voids_max
end

local dark0 = nil              -- darkfriends_killed when this session began

local function forget()
  clocks, gx, fo = {}, {}, {}
  voids, voids_max, last_gp2, last_void, dark0 = nil, nil, nil, nil, nil
end

-- ------------------------------------------------------- dirty / flush
local dirty, flush_pending, flush = {}, false, nil
local function mark(...)
  for _, s in ipairs({ ... }) do dirty[s] = true end
  if flush_pending then return end
  flush_pending = true
  scrye.after(1, function() flush() end)
end

-- the line over a tab: nothing has come yet, or what is shown is from before a gswap
local function note(key, have, pkg)
  local away = now_guild and now_guild ~= GUILD
  local L = {}
  if not have then
    L[1] = col("dim", "waiting for " .. pkg .. "...")
    if away then L[2] = col("dim", "this character is in the " .. now_guild .. " guild") end
  elseif away then
    L[1] = col("warning", "now in the " .. now_guild .. " guild") .. col("dim", " - this is from the last time as a warder")
  end
  set(key, table.concat(L, "\n"))
end

-- ------------------------------------------------------------- Status tab
local function charge(label, cur, max)
  cur, max = N(cur), N(max)
  return row(label, comma(cur) .. "/" .. comma(max), cur > 0 and "success" or "warning",
             (max > 0 and max <= 12) and (math.floor(cur) .. "/" .. math.floor(max)) or "")
end

local POWERS = { A = "Air", S = "Spirit", F = "Fire", W = "Water", E = "Earth" }
-- "A*S*F*W*E" -> "Air, Spirit, Fire, Water, Earth"; anything else is shown as it came
local function pwards(s)
  local out = {}
  for x in S(s):gmatch("[^*]+") do
    if not POWERS[x] then return S(s) end
    out[#out + 1] = POWERS[x]
  end
  return table.concat(out, " \u{00B7} ")
end

local function focus_now()
  local f, b = T(ST.focus), T(ST.bars)
  if f.current ~= nil then return N(f.current), N(f.max), f.delta end
  if b.gp1 ~= nil then return N(b.gp1), N(b.gp1_max), nil end
end

local function build_status()
  local have = next(ST) ~= nil or next(INFO) ~= nil
  note("s.note", have, "Guild.State")

  local who = {}
  if have then who[1] = row("Warder", ST.glvl ~= nil and ("guild level " .. S(ST.glvl)) or "") end
  put("s.who", who)

  local cur, max, delta = focus_now()
  local bars = {}
  if cur then
    local m = pool_meter(S(INFO.gp1_name) ~= "" and S(INFO.gp1_name) or "Focus", cur, max, G_FOCUS)
    -- the last change, while there is one worth a look: full and quiet is just full
    if N(delta) ~= 0 and cur < max then
      m = meter(S(INFO.gp1_name) ~= "" and S(INFO.gp1_name) or "Focus", cur, max,
                comma(cur) .. " / " .. comma(max) .. "   " .. (N(delta) > 0 and "+" or "") .. comma(delta),
                G_FOCUS, pctcol(max > 0 and cur * 100 / max or 0))
    end
    bars[1] = m
  end
  bars[#bars + 1] = clock_meter("Reset", "reset")
  put("s.bars", bars)

  local tiles, second = {}, {}
  if voids ~= nil then tiles[#tiles + 1] = charge(S(INFO.gp2_name) ~= "" and S(INFO.gp2_name) or "Voids", voids, voids_max) end
  if type(INFO.boils) == "table" then tiles[#tiles + 1] = charge("Boils", INFO.boils.current, INFO.boils.max) end
  local flow = cur and focus_flow()
  if flow then
    second[1] = row("Focus / min", (flow > 0 and "+" or "") .. comma(flow < 0 and math.ceil(flow) or flow), flow < 0 and "warning" or "success")
    if flow < 0 and cur > 0 then
      local left = cur / -flow * 60
      second[2] = row("Empty in", fmt_span(left), left < 60 and "error" or "warning")
    end
  end
  if #tiles > 0 and #second > 0 then tiles[#tiles + 1] = "" end
  for _, l in ipairs(second) do tiles[#tiles + 1] = l end
  put("s.tiles", tiles)

  local set_rows = {}
  if S(INFO.cstrat) ~= "" then set_rows[#set_rows + 1] = row("Strategy", "", INFO.cstrat, "info") end
  if S(INFO.pwards) ~= "" then set_rows[#set_rows + 1] = row("Pwards", pwards(INFO.pwards)) end
  if S(INFO.baijan) ~= "" then set_rows[#set_rows + 1] = row("Baijan", "", INFO.baijan) end
  put("s.set", set_rows)

  local lv, g = {}, T(INFO.gxp)
  local rate = gxp_rate()
  if g.gtnl ~= nil then lv[#lv + 1] = row("To go", comma(g.gtnl)) end
  if rate then
    lv[#lv + 1] = row("Gxp / hour", comma(rate * 3600), "success")
    if N(g.gtnl) > 0 then lv[#lv + 1] = row("Time left", fmt_span(N(g.gtnl) / rate)) end
  end
  put("s.level", lv)

  local dk = {}
  if ST.darkfriends_killed ~= nil then
    dk[1] = row("Killed", comma(ST.darkfriends_killed))
    dk[2] = row("This session", comma(N(ST.darkfriends_killed) - (dark0 or N(ST.darkfriends_killed))))
  end
  put("s.dark", dk)
end

-- ------------------------------------------------------------- Skills tab
-- The feed sends levels and no maximum, so a level is a number and not a bar.
local NAMES = { taveren = "Ta'veren" }
local function level_tiles(t)
  local out, none, n = {}, {}, 0
  for _, k in ipairs(sorted_keys(T(t))) do
    local label = NAMES[k] or nice(k)
    if N(t[k]) > 0 then
      if n > 0 and n % 3 == 0 then out[#out + 1] = "" end       -- three tiles, then a new row
      n = n + 1
      out[#out + 1] = row(label, comma(t[k]))
    else
      none[#none + 1] = label
    end
  end
  return out, none, n
end

local function build_skills()
  note("k.note", ST.skills ~= nil or ST.talents ~= nil or EX.character ~= nil, "Guild.State")
  for _, b in ipairs({ { "skills", ST.skills }, { "talents", ST.talents }, { "char", EX.character } }) do
    local tiles, none, n = level_tiles(b[2])
    put("k." .. b[1], tiles)
    set("k." .. b[1] .. "n", type(b[2]) == "table" and (n .. " of " .. (n + #none)) or "")
    set("k." .. b[1] .. "0", #none > 0 and col("dim", "not trained: " .. table.concat(none, ", ")) or "")
  end
end

-- -------------------------------------------------------------- Guild tab
local KNOWN_STATE, KNOWN_INFO, KNOWN_EX = {}, {}, { character = true }
for _, k in ipairs({ "focus", "bars", "glvl", "darkfriends_killed", "skills", "talents", "treasury", "box", "salutes" }) do KNOWN_STATE[k] = true end
for _, k in ipairs({ "gxp", "tgxp", "cgpx", "voids", "boils", "next_reset", "cstrat", "pwards", "baijan", "gp1_name", "gp2_name" }) do KNOWN_INFO[k] = true end

local function build_guild()
  note("g.note", next(ST) ~= nil or next(INFO) ~= nil, "Guild.Info")
  local x = {}
  for _, p in ipairs({ { "gxp", "Skills" }, { "tgxp", "Talents" }, { "cgpx", "Character" } }) do
    local v = INFO[p[1]]
    if type(v) == "table" and v.to_spend ~= nil then
      x[#x + 1] = row(p[2], p[1] .. " \u{00B7} " .. comma(v.spent) .. " spent", comma(v.to_spend), "success")
    end
  end
  put("g.gxp", x)

  local r = {}
  if T(INFO.gxp).total ~= nil then r[#r + 1] = row("Gxp in all", "", comma(INFO.gxp.total)) end
  if ST.treasury ~= nil then r[#r + 1] = row("Treasury", "", comma(ST.treasury)) end
  if ST.box ~= nil then r[#r + 1] = row("Box", "", comma(ST.box)) end
  if S(ST.salutes) ~= "" then
    r[#r + 1] = row("Salutes")
    r[#r + 1] = "| " .. col("dim", (S(ST.salutes):gsub("[\t\r\n]", " ")))
  end
  put("g.guild", r)

  -- what the plugin has no row for, one level down as well
  local rest = {}
  local function sweep(t, known)
    for _, k in ipairs(sorted_keys(t)) do
      if not known[k] then
        if type(t[k]) ~= "table" then rest[#rest + 1] = row(k, "", S(t[k]))
        else
          for _, kk in ipairs(sorted_keys(t[k])) do
            local v = t[k][kk]
            if v == nil then v = t[k][tonumber(kk)] end
            if type(v) ~= "table" then rest[#rest + 1] = row(k .. "." .. kk, "", S(v)) end
          end
        end
      end
    end
  end
  sweep(ST, KNOWN_STATE); sweep(INFO, KNOWN_INFO); sweep(EX, KNOWN_EX)
  put("g.rest", rest)
end

-- ------------------------------------------------------------- one-liner
local function summary()
  if next(ST) == nil and next(INFO) == nil then
    if now_guild and now_guild ~= GUILD then return "in the " .. now_guild .. " guild" end
    return "waiting for the warder feed"
  end
  local bits = {}
  if now_guild and now_guild ~= GUILD then bits[#bits + 1] = "(now " .. now_guild .. ")" end
  local cur, max = focus_now()
  if cur then bits[#bits + 1] = "Focus " .. comma(cur) .. "/" .. comma(max) end
  if voids ~= nil then bits[#bits + 1] = "Voids " .. comma(voids) .. "/" .. comma(voids_max) end
  if type(INFO.boils) == "table" then bits[#bits + 1] = "Boils " .. comma(INFO.boils.current) .. "/" .. comma(INFO.boils.max) end
  if INFO.next_reset ~= nil then bits[#bits + 1] = "Reset " .. S(INFO.next_reset) .. "%" end
  if S(INFO.cstrat) ~= "" then bits[#bits + 1] = S(INFO.cstrat) end
  if ST.glvl ~= nil then
    bits[#bits + 1] = "Level " .. S(ST.glvl) .. (T(INFO.gxp).gtnl ~= nil and (", " .. comma(INFO.gxp.gtnl) .. " to go") or "")
  end
  return table.concat(bits, "   ")
end

local BUILDERS = { status = build_status, skills = build_skills, guild = build_guild }
flush = function()
  flush_pending = false
  local todo = dirty
  dirty = {}
  for sec in pairs(todo) do
    local ok, err = pcall(BUILDERS[sec])
    if not ok then scrye.print("[warder] " .. sec .. " tab: " .. tostring(err)) end
  end
end
local function mark_all() mark("status", "skills", "guild") end

-- ---------------------------------------------------------------- feeds
-- Every message is stamped with its guild, read first. Then, by the feed's rules: a page set
-- is gathered whole before anything is applied; full: 1 starts the picture over; anything else
-- is merged in, a block of named fields (focus, gxp) field by field.
local function feed(pkg, on_snap)
  local snap, burst, bfull, expect, last_page = {}, nil, false, nil, 0
  local function apply(msg, full)
    if full then snap = {} end
    for k, v in pairs(msg) do
      local old = snap[k]
      if type(v) == "table" and next(v) ~= nil and not is_list(v) and type(old) == "table" and not is_list(old) then
        for kk, vv in pairs(v) do old[kk] = vv end
      else
        snap[k] = v
      end
    end
    on_snap(snap)
  end

  scrye.onGmcp(pkg, function(json)
    local ok, t = pcall(scrye.json.decode, json)
    if not ok or type(t) ~= "table" then return end
    if t.guild ~= nil then
      local g = tostring(t.guild):lower()
      if g ~= now_guild then
        now_guild = g
        if g == GUILD then forget() end      -- leaving keeps the last picture, coming back starts anew
        mark_all()
      end
      if g ~= GUILD then burst = nil; return end
    end
    local page, pages = tonumber(t.page) or 0, tonumber(t.pages)
    local full = tonumber(t.full) == 1
    t.guild, t.full, t.page, t.pages = nil, nil, nil, nil
    if not pages or pages <= 1 then
      burst = nil
      return apply(t, full)
    end
    if not burst or pages ~= expect or page <= last_page then burst, bfull, expect, last_page = {}, false, pages, 0 end
    if page ~= last_page + 1 then burst = nil; return end      -- a page is missing: half a list is not a list
    last_page = page
    bfull = bfull or full
    for k, v in pairs(t) do
      if is_list(v) and is_list(burst[k]) then
        for _, e in ipairs(v) do burst[k][#burst[k] + 1] = e end
      else
        burst[k] = v
      end
    end
    if page == pages then
      local whole = burst
      burst = nil
      apply(whole, bfull)
    end
  end)
end

-- Focus moves every round and the levels almost never: a tab is drawn again when something on
-- it may have changed, not with every message.
local function same(a, b)
  a, b = T(a), T(b)
  for k, v in pairs(a) do if b[k] ~= v then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end
local function copy(t) local o = {}; for k, v in pairs(T(t)) do o[k] = v end return o end
local drawn_skills, drawn_talents = nil, nil

feed("Guild.State", function(s)
  ST = s
  focus_sample((focus_now()))
  voids_sample()
  if ST.darkfriends_killed ~= nil then dark0 = dark0 or N(ST.darkfriends_killed) end
  mark("status", "guild")
  if not drawn_skills or not same(ST.skills, drawn_skills) or not same(ST.talents, drawn_talents) then
    drawn_skills, drawn_talents = copy(ST.skills), copy(ST.talents)
    mark("skills")
  end
end)
feed("Guild.Info", function(s)
  INFO = s
  clock_sample("reset", INFO.next_reset)
  gxp_sample(T(INFO.gxp).total)
  voids_sample()
  mark("status", "guild")
end)
feed("Guild.Extra", function(s) EX = s; mark("skills", "guild") end)

-- ----------------------------------------------------------------- alias
-- wdhud: one line in the output window, for a glance without the panel
scrye.addAlias{ pattern = "^wdhud$", regex = true, run = function()
  scrye.print("@{#8CEBCB,bold}[warder]@{} " .. esc(summary()))
end }

-- ----------------------------------------------------------------- panel
-- A heading with `value` hides while that state is empty, so a block and its heading come and
-- go together.
scrye.addPanel{
  title = "Warder",
  width = 430,
  accent = "#8CEBCB",          -- signature: jade
  tabs = {
    { title = "Status", widgets = {
        { type = "text",    bind = P .. "s.note" },
        { type = "entries", bind = P .. "s.who" },
        { type = "meters",  bind = P .. "s.bars" },
        { type = "stats",   bind = P .. "s.tiles" },
        { type = "section", text = "Set to", value = P .. "s.set" },
        { type = "entries", bind = P .. "s.set", style = "compact" },
        { type = "section", text = "Next guild level", value = P .. "s.level" },
        { type = "stats",   bind = P .. "s.level" },
        { type = "section", text = "Darkfriends", value = P .. "s.dark" },
        { type = "stats",   bind = P .. "s.dark", style = "compact" },
    } },
    { title = "Skills", widgets = {
        { type = "text",    bind = P .. "k.note" },
        { type = "section", text = "Skills", bind = P .. "k.skillsn", value = P .. "k.skillsn" },
        { type = "stats",   bind = P .. "k.skills", style = "compact" },
        { type = "text",    bind = P .. "k.skills0" },
        { type = "section", text = "Talents", bind = P .. "k.talentsn", value = P .. "k.talentsn" },
        { type = "stats",   bind = P .. "k.talents", style = "compact" },
        { type = "text",    bind = P .. "k.talents0" },
        { type = "section", text = "Character", bind = P .. "k.charn", value = P .. "k.charn" },
        { type = "stats",   bind = P .. "k.char", style = "compact" },
        { type = "text",    bind = P .. "k.char0" },
    } },
    { title = "Guild", widgets = {
        { type = "text",    bind = P .. "g.note" },
        { type = "section", text = "Gxp to spend", value = P .. "g.gxp" },
        { type = "entries", bind = P .. "g.gxp", style = "compact" },
        { type = "section", text = "Guild", value = P .. "g.guild" },
        { type = "entries", bind = P .. "g.guild", style = "compact" },
        { type = "section", text = "Also sent", value = P .. "g.rest" },
        { type = "entries", bind = P .. "g.rest", style = "compact" },
    } },
  },
}

for s in pairs(BUILDERS) do dirty[s] = true end
flush()
