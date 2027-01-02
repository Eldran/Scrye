-- 3S Priest -- the Priest guild HUD, built on the Guild.* GMCP packages the guild's own feed
-- sends. 3Scapes only.
--
-- Built from ONE capture: Whiskey's (2 Jan 2027, 30 minutes of fighting in Megacity, a Divine
-- priest of Galan, guild level 79). Nobody at hand plays a priest, so a row says what the
-- server sent and no more; what the capture did not hold is named where it is drawn.
--
-- Packages consumed (all stamped "guild": "priest"):
--   Guild.State       mana / mana_max, piety / piety_max, favor ("Earth Shattering"; it moves
--                     every few rounds), faith, morale, offered_mana (runs down 26 a round
--                     after an offering), last_gxp; mends{current,max,reset_pct},
--                     cleansing{beseech,beseech_max,reset_pct}, invincibility{current,max,
--                     round_pct,unlocked}, chariot{ready,unlocked}, healall and
--                     maname{reset_pct,unlocked}; and the flags protection, meditating,
--                     reciting, strayed, holy_burden
--   Guild.Progress    guild_level / guild_level_max, gxp_pct (the percent of the way to the
--                     next guild level, with decimals), standing, donated, age_seconds ...
--   Guild.Effects     effects[]: id, label, active, status, detail, location, count. PAGED,
--                     and every change sends the whole list again - so an effect that is no
--                     longer in it has ended
--   Guild.Assets      acolyte{} and servant{}
--   Guild.Abilities   every command of the guild, as FLAT lists of six values a command, in
--                     the order `fields` gives. PAGED by size, not by command: a page can end
--                     in the middle of one, so the pages are joined before they are cut up
--   Guild.Reagents    reagents[] name / quantity, and maximum
--   Guild.Automation  paction, hplan, hplan2, contingency
--   Guild.Info        rank, role, path, sect, deity, major_spheres[]
--
-- The feed's own rules (the same as the Necromancers'): full: 1 replaces the picture, a
-- message without it is merged in, and a set of numbered pages is gathered before use.
--
-- Hit points, spell points and the coffin are Char.Vitals, which 3S Vitals draws. The package
-- NAMES are shared with every other guild, so a message stamped with another is left alone.

local P = "plugin." .. scrye.id .. "."
local GUILD = "priest"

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

local G_MANA   = { "#1B3F8F", "#8FC2FF" }   -- blue
local G_PIETY  = { "#6B4A16", "#F7DC8C" }   -- candle gold
local G_LEVEL  = { "#1F5A32", "#8FE0A0" }   -- green
local G_CLOCK  = { "#3A4658", "#D6E2F2" }   -- steel
local G_STOCK  = { "#6B5E48", "#F2E8D0" }   -- bone

local function meter(label, cur, max, caption, g, capcol)
  return row(label, N(cur), N(max), caption, g[1], g[2], capcol or "")
end
local function pool_meter(label, cur, max, g)
  cur, max = N(cur), N(max)
  if max <= 0 then return meter(label, 0, 100, comma(cur), g) end
  return meter(label, cur, max, comma(cur) .. " / " .. comma(max), g, pctcol(cur * 100 / max))
end

-- ------------------------------------------------------------- snapshots
local ST, PR, EF, AS, AB, RG, AU, INFO = {}, {}, {}, {}, {}, {}, {}, {}
local now_guild = nil          -- the last guild stamp seen on any Guild.* message

-- ------------------------------------------------------- clocks and pace
-- reset_pct is a whole number that steps up by one and starts over; nothing on the wire says
-- how fast, so the pace is taken from the steps of the last fifteen minutes.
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

-- the guild level: percent an hour over the last half hour, standing still included, once
-- two minutes have been seen. A lower number than last time is a new level: start over.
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
  return (b.v - a.v) / (now() - a.t)       -- percent a second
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
    L[1] = col("warning", "now in the " .. now_guild .. " guild") .. col("dim", " - this is from the last time as a priest")
  end
  set(key, table.concat(L, "\n"))
end

-- ------------------------------------------------------------- Status tab
-- healall, maname and a chariot not yet earned come as unlocked: 0. The first two have only
-- been seen locked, so an unlocked one shows its reset percent and is not called ready.
local function power_rows()
  local out = {}
  for _, p in ipairs({ { "chariot", "Chariot" }, { "healall", "Heal all" }, { "maname", "Maname" } }) do
    local v = ST[p[1]]
    if type(v) == "table" then
      local pct = v.reset_pct ~= nil and N(v.reset_pct) > 0 and ("reset " .. comma(v.reset_pct) .. "%") or ""
      if N(v.unlocked) == 0 then out[#out + 1] = row(p[2], "", "locked", "dim", "dim")
      elseif v.ready ~= nil then
        out[#out + 1] = row(p[2], pct, N(v.ready) > 0 and "ready" or "used", N(v.ready) > 0 and "success" or "warning")
      else out[#out + 1] = row(p[2], pct, "unlocked", "success") end
    end
  end
  return out
end

-- charges as tiles; the host draws at most twelve dots, so a longer count is a number alone
local function charge(label, cur, max)
  cur, max = N(cur), N(max)
  return row(label, comma(cur) .. "/" .. comma(max), cur > 0 and "success" or "warning",
             (max > 0 and max <= 12) and (math.floor(cur) .. "/" .. math.floor(max)) or "")
end

local FLAGS = { { "protection", "Protection", "success" }, { "meditating", "Meditating", "info" },
                { "reciting", "Reciting", "info" }, { "strayed", "Strayed", "error" },
                { "holy_burden", "Holy burden", "warning" } }

local function build_status()
  local have = next(ST) ~= nil or next(PR) ~= nil or next(INFO) ~= nil
  note("s.note", have, "Guild.State")

  local who = {}
  local pct = PR.gxp_pct ~= nil and N(PR.gxp_pct) or nil
  if have then
    local sub = {}
    if S(INFO.path) ~= "" then sub[#sub + 1] = S(INFO.path) .. " path" end
    if S(INFO.sect) ~= "" then sub[#sub + 1] = S(INFO.sect) end
    if PR.guild_level ~= nil then
      sub[#sub + 1] = "guild level " .. S(PR.guild_level) .. (PR.guild_level_max ~= nil and (" of " .. S(PR.guild_level_max)) or "")
    end
    if S(PR.standing) ~= "" then sub[#sub + 1] = S(PR.standing) end
    who[1] = row(S(INFO.rank) ~= "" and S(INFO.rank) or "Priest", table.concat(sub, " \u{00B7} "))
  end
  put("s.who", who)

  local bars = {}
  if ST.mana ~= nil then bars[#bars + 1] = pool_meter(S(INFO.mana_name) ~= "" and S(INFO.mana_name) or "Mana", ST.mana, ST.mana_max, G_MANA) end
  if ST.piety ~= nil then bars[#bars + 1] = pool_meter(S(INFO.piety_name) ~= "" and S(INFO.piety_name) or "Piety", ST.piety, ST.piety_max, G_PIETY) end
  local rate = gxp_rate()
  if pct then
    bars[#bars + 1] = meter("Next level", clamp(pct), 100, string.format("%.2f%%", pct)
                            .. (rate and ("   " .. fmt_span(math.max(0, 100 - pct) / rate)) or ""), G_LEVEL)
  end
  put("s.bars", bars)

  -- two tiles on the first row: "Earth Shattering" does not fit in a third of the panel
  local tiles, second = {}, {}
  for _, f in ipairs({ { "favor", "Favor" }, { "faith", "Faith" } }) do
    if S(ST[f[1]]) ~= "" then tiles[#tiles + 1] = row(f[2], ST[f[1]]) end
  end
  if S(ST.morale) ~= "" then second[#second + 1] = row("Morale", ST.morale) end
  if ST.last_gxp ~= nil then second[#second + 1] = row("Last gxp", comma(ST.last_gxp)) end
  if rate then second[#second + 1] = row("Level / hour", string.format("%.2f%%", rate * 3600), "success") end
  if N(ST.offered_mana) > 0 then second[#second + 1] = row("Offered mana", comma(ST.offered_mana), "info") end
  if #tiles > 0 and #second > 0 then tiles[#tiles + 1] = "" end
  for _, l in ipairs(second) do tiles[#tiles + 1] = l end
  put("s.tiles", tiles)

  local flags = {}
  for _, f in ipairs(FLAGS) do
    local v = ST[f[1]]
    if v ~= nil and S(v) ~= "" and S(v) ~= "0" then
      flags[#flags + 1] = row(f[2], "", S(v) == "1" and "yes" or S(v), f[3])
    end
  end
  put("s.flags", flags)

  local ch, cl = {}, {}
  if type(ST.mends) == "table" then
    ch[#ch + 1] = charge("Mends", ST.mends.current, ST.mends.max)
    cl[#cl + 1] = clock_meter("Mends reset", "mends")
  end
  if type(ST.cleansing) == "table" then
    ch[#ch + 1] = charge("Beseech", ST.cleansing.beseech, ST.cleansing.beseech_max)
    cl[#cl + 1] = clock_meter("Cleansing reset", "cleansing")
  end
  local inv = ST.invincibility
  if type(inv) == "table" and N(inv.unlocked) > 0 then
    ch[#ch + 1] = charge("Invincibility", inv.current, inv.max)
    -- the percent of a round has only been seen as 0
    if N(inv.round_pct) > 0 then cl[#cl + 1] = meter("Invincibility", clamp(N(inv.round_pct)), 100, comma(inv.round_pct) .. "%", G_CLOCK) end
  end
  put("s.charges", ch)
  put("s.clocks", cl)
  put("s.powers", power_rows())
end

-- ------------------------------------------------------------ Effects tab
local ended = {}            -- { label, t }, newest first: what has dropped off the list
local seen_fx = nil         -- key -> label, from the last list

local function fx_key(e) return S(e.id) .. "|" .. S(e.location) end
local function fx_label(e) return S(e.label) ~= "" and S(e.label) or nice(e.id) end
local function fx_on(e) return e.active == nil or N(e.active) > 0 end

local function effects_sample()
  if EF.effects == nil then return end
  local cur = {}
  for _, e in ipairs(T(EF.effects)) do
    if type(e) == "table" and fx_on(e) then cur[fx_key(e)] = fx_label(e) end
  end
  for i = #ended, 1, -1 do if cur[ended[i].key] then table.remove(ended, i) end end
  if seen_fx then
    for _, k in ipairs(sorted_keys(seen_fx)) do
      if not cur[k] then table.insert(ended, 1, { key = k, label = seen_fx[k], t = now() }) end
    end
    while #ended > 8 do table.remove(ended) end
  end
  seen_fx = cur
end

local function build_effects()
  local have = EF.effects ~= nil or next(AS) ~= nil
  note("f.note", have, "Guild.Effects")

  local list, on = {}, 0
  for _, e in ipairs(T(EF.effects)) do
    if type(e) == "table" then
      local bits = {}
      if S(e.detail) ~= "" then bits[#bits + 1] = S(e.detail) end
      if S(e.location) ~= "" then bits[#bits + 1] = S(e.location) end
      if N(e.count) > 0 then bits[#bits + 1] = "x " .. comma(e.count) end
      local is_on = fx_on(e)
      if is_on then on = on + 1 end
      list[#list + 1] = row(fx_label(e), table.concat(bits, " \u{00B7} "),
                            S(e.status) ~= "" and S(e.status) or (is_on and "active" or "off"),
                            is_on and "success" or "warning")
    end
  end
  if have and #list == 0 then list[1] = row("None", "", "", "", "dim") end
  put("f.list", list)
  set("f.count", have and (on .. " active") or "")

  local gone = {}
  for _, e in ipairs(ended) do gone[#gone + 1] = row(e.label, os.date("%H:%M", e.t), "ended", "warning") end
  put("f.ended", gone)

  local cards, bars, tiles = {}, {}, {}
  local a = AS.acolyte
  if type(a) == "table" and N(a.available) > 0 then
    local act = N(a.active) > 0
    cards[#cards + 1] = row(S(a.name) ~= "" and a.name or "Acolyte", S(a.type), act and "here" or "not summoned", act and "success" or "dim")
    if act then
      if N(a.mana_max) > 0 then bars[1] = pool_meter("Acolyte mana", a.mana, a.mana_max, G_MANA) end
      if N(a.beseech_max) > 0 then tiles[#tiles + 1] = charge("Acolyte beseech", a.beseech, a.beseech_max) end
    end
    -- the recast has only been seen as 0, so its unit is not known: the figure as sent
    if N(a.recast) > 0 then tiles[#tiles + 1] = row("Recast", comma(a.recast), "warning") end
  end
  local v = AS.servant
  if type(v) == "table" and N(v.available) > 0 then
    local act = N(v.active) > 0
    local bits = {}
    for _, k in ipairs({ "type", "location" }) do if S(v[k]) ~= "" then bits[#bits + 1] = S(v[k]) end end
    cards[#cards + 1] = row(S(v.name) ~= "" and v.name or "Servant", table.concat(bits, " \u{00B7} "),
                            act and "here" or "not summoned", act and "success" or "dim")
  end
  put("f.assets", cards)
  put("f.assetbars", bars)
  put("f.assettiles", tiles)
end

-- ------------------------------------------------------------- Spells tab
-- The lists are <group><n> ("attack1", "miscellaneous3"), `groups` says how many of each,
-- and `fields` names the six values of a command. Utility and other are the guild's everyday
-- commands (gwho, hpbar, settitle ...), which cost nothing: they are counted, not listed.
local DEFAULT_FIELDS = { "command", "sphere", "required_level", "sp_cost", "mana_cost", "reagents" }
local SPELL_GROUPS = { { "attack", "Attack" }, { "healing", "Healing" }, { "staff", "Staff" }, { "miscellaneous", "Miscellaneous" } }
local QUIET = { utility = true, other = true }

local function abilities()
  local fields = is_list(AB.fields) and AB.fields or DEFAULT_FIELDS
  local w, by = #fields, {}
  local keys = {}
  for k, v in pairs(AB) do
    local g, n = S(k):match("^(%a+)(%d+)$")
    if g and is_list(v) then keys[#keys + 1] = { g = g, n = tonumber(n), v = v } end
  end
  table.sort(keys, function(a, b) if a.g ~= b.g then return a.g < b.g end return a.n < b.n end)
  for _, k in ipairs(keys) do
    by[k.g] = by[k.g] or {}
    for i = 1, #k.v - w + 1, w do
      local a = {}
      for j = 1, w do a[fields[j]] = k.v[i + j - 1] end
      table.insert(by[k.g], a)
    end
  end
  return by
end

local function stock_of()
  if not is_list(RG.reagents) then return nil end
  local s = {}
  for _, r in ipairs(RG.reagents) do if type(r) == "table" then s[S(r.name):lower()] = N(r.quantity) end end
  return s
end

local function spell_row(a, stock)
  local bits, missing = {}, {}
  if S(a.sphere) ~= "" then bits[#bits + 1] = S(a.sphere) end
  if PR.guild_level ~= nil and N(a.required_level) > N(PR.guild_level) then bits[#bits + 1] = "level " .. S(a.required_level) end
  if S(a.reagents) ~= "" then
    bits[#bits + 1] = S(a.reagents)
    for r in S(a.reagents):gmatch("[^,]+") do
      r = r:match("^%s*(.-)%s*$")
      -- only a reagent the stock lists with none left: one it does not list is not known
      if stock and stock[r:lower()] == 0 then missing[#missing + 1] = r end
    end
  end
  if #missing > 0 then bits[#bits + 1] = "out of " .. table.concat(missing, ", ") end
  local cost = {}
  if N(a.sp_cost) > 0 then cost[#cost + 1] = comma(a.sp_cost) .. " sp" end
  if N(a.mana_cost) > 0 then cost[#cost + 1] = comma(a.mana_cost) .. " mana" end
  local locked = PR.guild_level ~= nil and N(a.required_level) > N(PR.guild_level)
  return row(a.command, table.concat(bits, " \u{00B7} "), table.concat(cost, " + "), "",
             #missing > 0 and "error" or (locked and "dim" or ""))
end

local function build_spells()
  local by = abilities()
  local have = next(by) ~= nil
  note("p.note", have, "Guild.Abilities")
  local list, total, quiet, done = {}, 0, 0, {}
  local stock = stock_of()
  local function group(g, title)
    done[g] = true
    if not by[g] then return end
    list[#list + 1] = "# " .. cell(title) .. " \u{00B7} " .. #by[g]
    for _, a in ipairs(by[g]) do list[#list + 1] = spell_row(a, stock); total = total + 1 end
  end
  for _, g in ipairs(SPELL_GROUPS) do group(g[1], g[2]) end
  for _, g in ipairs(sorted_keys(by)) do
    if QUIET[g] then quiet = quiet + #by[g] elseif not done[g] then group(g, nice(g)) end
  end
  put("p.list", list)
  set("p.count", have and (total .. " spells" .. (quiet > 0 and (" \u{00B7} " .. quiet .. " other commands") or "")) or "")
end

-- ----------------------------------------------------------- Reagents tab
local function build_reagents()
  local have = is_list(RG.reagents)
  note("r.note", have, "Guild.Reagents")
  local max = N(RG.maximum)
  local all, low = {}, {}
  for _, r in ipairs(T(RG.reagents)) do
    if type(r) == "table" then
      local q = N(r.quantity)
      local c = ""
      if q <= 0 then c = "error" elseif max > 0 and q < max * 0.25 then c = "warning" end
      if #all % 3 == 2 then all[#all + 1] = "" end       -- two tiles, then a new row
      all[#all + 1] = row(r.name, comma(q), c)
      if max > 0 and q < max then low[#low + 1] = { name = S(r.name), q = q } end
    end
  end
  put("r.all", all)
  table.sort(low, function(a, b) if a.q ~= b.q then return a.q < b.q end return a.name < b.name end)
  local bars = {}
  for i = 1, math.min(6, #low) do bars[i] = pool_meter(low[i].name, low[i].q, max, G_STOCK) end
  put("r.low", bars)
  set("r.lownote", #low > 0 and (#low .. " below " .. comma(max)) or "")
  set("r.count", have and (#RG.reagents .. " kinds" .. (max > 0 and (" \u{00B7} room for " .. comma(max) .. " each") or "")) or "")
end

-- -------------------------------------------------------------- Setup tab
local KNOWN_STATE = {}
for _, k in ipairs({ "mana", "mana_max", "mana_base_max", "piety", "piety_max", "piety_pct", "favor", "faith", "morale",
  "offered_mana", "last_gxp", "protection", "meditating", "reciting", "strayed", "holy_burden" }) do KNOWN_STATE[k] = true end
local PROG_ROWS = { { "donated", "Donated" }, { "guild_quest_points", "Guild quest points" },
  { "explorer_bonus", "Explorer bonus" }, { "quest_bonus", "Quest bonus" } }
local KNOWN_PROG = { guild_level = true, guild_level_max = true, gxp_pct = true, standing = true, age_seconds = true }
for _, r in ipairs(PROG_ROWS) do KNOWN_PROG[r[1]] = true end
local INFO_ROWS = { { "role", "Role" }, { "deity", "Deity" }, { "path", "Path" }, { "sect", "Sect" } }
local KNOWN_INFO = { rank = true, mana_name = true, piety_name = true }
for _, r in ipairs(INFO_ROWS) do KNOWN_INFO[r[1]] = true end

local function fact(label, v)
  v = S(v)
  if tonumber(v) and math.type(tonumber(v)) == "integer" then v = comma(v) end
  if #v > 18 then return row(label, v) end
  return row(label, "", v)
end

local function auto_rows()
  local out = {}
  local function add(label, a, when)
    if type(a) ~= "table" then return end
    if a.available ~= nil and N(a.available) == 0 then out[#out + 1] = row(label, "", "not available", "dim", "dim"); return end
    local cmd = S(a.command)
    if cmd == "" and a.command_count ~= nil then cmd = comma(a.command_count) .. " commands" end
    local bits = {}
    if cmd ~= "" then bits[#bits + 1] = cmd end
    if when ~= "" then bits[#bits + 1] = when end
    local on = N(a.active) > 0
    out[#out + 1] = row(label, table.concat(bits, " \u{00B7} "), on and "active" or "off", on and "success" or "dim")
  end
  local p, h, h2, c = AU.paction, AU.hplan, AU.hplan2, AU.contingency
  add("paction", p, N(T(p).hp) > 0 and ("at " .. comma(p.hp) .. " hp") or "")
  add("hplan", h, S(T(h).mode))
  add("hplan2", h2, S(T(h2).mode))
  for _, x in ipairs(T(AU.hplan2_commands)) do
    -- no command has been seen in the list: plain text, or its command field
    out[#out + 1] = "> " .. row(type(x) == "table" and (x.command or x.name or "?") or x)
  end
  add("contingency", c, N(T(c).threshold) > 0 and ("at " .. comma(c.threshold) .. " " .. S(c.trigger)) or "")
  return out
end

local function build_setup()
  local have = next(AU) ~= nil or next(INFO) ~= nil or next(PR) ~= nil
  note("e.note", have, "Guild.Automation")
  put("e.auto", auto_rows())

  local g = {}
  for _, r in ipairs(INFO_ROWS) do if S(INFO[r[1]]) ~= "" then g[#g + 1] = fact(r[2], INFO[r[1]]) end end
  if is_list(INFO.major_spheres) then 
    -- a row's note is one line; eleven spheres are three, as text under the row
    g[#g + 1] = row("Major spheres", "", #INFO.major_spheres)
    local line = ""
    for _, s in ipairs(INFO.major_spheres) do
      if line ~= "" and #line + #S(s) > 42 then g[#g + 1] = "| " .. col("dim", line); line = "" end
      line = line .. (line ~= "" and ", " or "") .. S(s)
    end
    g[#g + 1] = "| " .. col("dim", line)
  end
  for _, r in ipairs(PROG_ROWS) do if PR[r[1]] ~= nil then g[#g + 1] = fact(r[2], PR[r[1]]) end end
  if PR.age_seconds ~= nil then g[#g + 1] = row("Guild age", "", fmt_span(PR.age_seconds)) end
  put("e.guild", g)

  local rest = {}
  local function sweep(t, known)
    for _, k in ipairs(sorted_keys(t)) do
      if not known[k] and type(t[k]) ~= "table" then rest[#rest + 1] = row(k, "", S(t[k])) end
    end
  end
  sweep(ST, KNOWN_STATE); sweep(PR, KNOWN_PROG); sweep(INFO, KNOWN_INFO)
  put("e.rest", rest)
end

-- ------------------------------------------------------------- one-liner
local function summary()
  if next(ST) == nil then
    if now_guild and now_guild ~= GUILD then return "in the " .. now_guild .. " guild" end
    return "waiting for the priest feed"
  end
  local bits = {}
  if now_guild and now_guild ~= GUILD then bits[#bits + 1] = "(now " .. now_guild .. ")" end
  local function pool(label, a, b)
    if ST[a] ~= nil then bits[#bits + 1] = label .. " " .. comma(ST[a]) .. (N(ST[b]) > 0 and ("/" .. comma(ST[b])) or "") end
  end
  pool("Mana", "mana", "mana_max"); pool("Piety", "piety", "piety_max")
  if S(ST.favor) ~= "" then bits[#bits + 1] = "Favor " .. S(ST.favor) end
  if type(ST.mends) == "table" then bits[#bits + 1] = "Mends " .. comma(ST.mends.current) .. "/" .. comma(ST.mends.max) end
  if PR.gxp_pct ~= nil then bits[#bits + 1] = "Level " .. S(PR.guild_level) .. " " .. string.format("%.2f%%", N(PR.gxp_pct)) end
  return table.concat(bits, "   ")
end

local BUILDERS = { status = build_status, effects = build_effects, spells = build_spells,
                   reagents = build_reagents, setup = build_setup }
flush = function()
  flush_pending = false
  local todo = dirty
  dirty = {}
  for sec in pairs(todo) do
    local ok, err = pcall(BUILDERS[sec])
    if not ok then scrye.print("[priest] " .. sec .. " tab: " .. tostring(err)) end
  end
end
local function mark_all() mark("status", "effects", "spells", "reagents", "setup") end

-- ---------------------------------------------------------------- feeds
-- Every message is stamped with its guild, read first. Then, by the feed's rules: a page set
-- is gathered whole before anything is applied, a list on more than one page joined in page
-- order; full: 1 starts the picture over; anything else is merged in, a block of named fields
-- (mends, acolyte) field by field and a list as the whole new list.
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
        seen_fx, ended, gx, clocks = nil, {}, {}, {}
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

feed("Guild.State", function(s)
  ST = s
  clock_sample("mends", T(ST.mends).reset_pct)
  clock_sample("cleansing", T(ST.cleansing).reset_pct)
  mark("status", "setup")
end)
local drawn_level = nil      -- the spells are drawn for a level; a merge changes the table in place
feed("Guild.Progress", function(s)
  PR = s
  gxp_sample(PR.gxp_pct)
  mark("status", "setup")
  if PR.guild_level ~= drawn_level then drawn_level = PR.guild_level; mark("spells") end
end)
feed("Guild.Info",       function(s) INFO = s; mark("status", "setup") end)
feed("Guild.Effects",    function(s) EF = s; effects_sample(); mark("effects") end)
feed("Guild.Assets",     function(s) AS = s; mark("effects") end)
feed("Guild.Abilities",  function(s) AB = s; mark("spells") end)
feed("Guild.Reagents",   function(s) RG = s; mark("reagents", "spells") end)
feed("Guild.Automation", function(s) AU = s; mark("setup") end)

-- ----------------------------------------------------------------- alias
-- prhud: one line in the output window, for a glance without the panel
scrye.addAlias{ pattern = "^prhud$", regex = true, run = function()
  scrye.print("@{#F7DC8C,bold}[priest]@{} " .. esc(summary()))
end }

-- ----------------------------------------------------------------- panel
-- A heading with `value` hides while that state is empty, so a block and its heading come and
-- go together.
scrye.addPanel{
  title = "Priest",
  width = 430,
  accent = "#F7DC8C",          -- signature: candle gold
  tabs = {
    { title = "Status", widgets = {
        { type = "text",    bind = P .. "s.note" },
        { type = "entries", bind = P .. "s.who" },
        { type = "meters",  bind = P .. "s.bars" },
        { type = "stats",   bind = P .. "s.tiles" },
        { type = "entries", bind = P .. "s.flags", style = "compact" },
        { type = "section", text = "Charges", value = P .. "s.charges" },
        { type = "stats",   bind = P .. "s.charges" },
        { type = "meters",  bind = P .. "s.clocks" },
        { type = "section", text = "Powers", value = P .. "s.powers" },
        { type = "entries", bind = P .. "s.powers", style = "compact" },
    } },
    { title = "Effects", widgets = {
        { type = "text",    bind = P .. "f.note" },
        { type = "section", text = "Effects", bind = P .. "f.count", value = P .. "f.list" },
        { type = "entries", bind = P .. "f.list", style = "compact" },
        { type = "section", text = "Ended", value = P .. "f.ended" },
        { type = "entries", bind = P .. "f.ended", style = "compact" },
        { type = "section", text = "Helpers", value = P .. "f.assets" },
        { type = "entries", bind = P .. "f.assets", style = "card" },
        { type = "meters",  bind = P .. "f.assetbars" },
        { type = "stats",   bind = P .. "f.assettiles" },
    } },
    { title = "Spells", widgets = {
        { type = "text",    bind = P .. "p.note" },
        { type = "section", text = "Spells", bind = P .. "p.count", value = P .. "p.list" },
        { type = "entries", bind = P .. "p.list", style = "compact" },
    } },
    { title = "Reagents", widgets = {
        { type = "text",    bind = P .. "r.note" },
        { type = "section", text = "Lowest", bind = P .. "r.lownote", value = P .. "r.low" },
        { type = "meters",  bind = P .. "r.low" },
        { type = "section", text = "Stock", bind = P .. "r.count", value = P .. "r.all" },
        { type = "stats",   bind = P .. "r.all", style = "compact" },
    } },
    { title = "Setup", widgets = {
        { type = "text",    bind = P .. "e.note" },
        { type = "section", text = "Automation", value = P .. "e.auto" },
        { type = "entries", bind = P .. "e.auto", style = "compact" },
        { type = "section", text = "Guild", value = P .. "e.guild" },
        { type = "entries", bind = P .. "e.guild", style = "compact" },
        { type = "section", text = "Also sent", value = P .. "e.rest" },
        { type = "entries", bind = P .. "e.rest", style = "compact" },
    } },
  },
}

for s in pairs(BUILDERS) do dirty[s] = true end
flush()
