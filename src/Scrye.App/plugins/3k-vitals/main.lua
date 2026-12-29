-- Vitals 3K -- the fight-glance bars for 3Kingdoms.
--
-- 3S Vitals draws a bar set per guild from 3Scapes' GMCP; on MIP all it has is four unnamed
-- bars. This one is made for what 3Kingdoms' MIP says instead, which is the same for every guild
-- (https://3k.org/resources/mip-reference/):
--   * HP, SP and two pools of guild points. The guild's own names for the pools (BBA, BBB) are
--     sent as you log in, usually before MIP is on, so they can seldom be counted on: when they
--     do come they are kept, and otherwise you name the pools ('vitalsk gp1 <name>').
--   * two status lines the guild writes itself, coloured: "<yFF(9): 64.11%>" is yellow. All a
--     guild tells about itself is in them, so they are shown as the guild wrote them.
--   * who you are fighting, their condition in percent, and the round. The percent is not reset
--     when a fight ends: no name means no enemy, whatever it says.
--   * XP (BCA), rounded by the MUD, with what your level and the next one cost.
-- Everything is state the client keeps live; nothing is polled and nothing is ever sent.

local P = "plugin." .. scrye.id .. "."
local function get(path) return tostring(scrye.getState(path) or "") end
local function note(s) scrye.print("[vitalsk] " .. s) end
local function esc(s) return (tostring(s or ""):gsub("@", "@@")) end

-- ---------------------------------------------------------------- the bars
-- A gradient from dark to light along the whole track, cut off where the fill ends: light at the
-- tip when full, darker the lower it gets. 3S Vitals' colours.
local BARS = {
  { id = "hp",  name = "HP",  value = "character.health.current", max = "character.health.max", from = "#1F5A32", to = "#8FE0A0" },   -- green
  { id = "sp",  name = "SP",  value = "character.spell.current",  max = "character.spell.max",  from = "#1B3F8F", to = "#8FC2FF" },   -- blue
  { id = "gp1", name = "GP1", value = "character.gold.a",         max = "character.gold.amax", tag = "mip.bba", from = "#4A1F7A", to = "#D9B8FF" },   -- violet
  { id = "gp2", name = "GP2", value = "character.gold.b",         max = "character.gold.bmax", tag = "mip.bbb", from = "#6B4A16", to = "#F2C56B" },   -- brass
}
-- the parts that can be switched off, in the order of their buttons
local PARTS = { { "sp", "SP" }, { "gp1", "GP1" }, { "gp2", "GP2" }, { "guild", "Guild" }, { "xp", "Level" } }

local function shown(id) return scrye.store.get("hide." .. id) ~= "1" end
local function bar_name(b)
  local mine = scrye.store.get("name." .. b.id) or ""
  if mine ~= "" then return mine end
  if b.tag then
    local sent = get(b.tag):gsub("%^%^", "~"):gsub("^%s+", ""):gsub("%s+$", "")
    if sent ~= "" then
      if scrye.store.get("sent." .. b.id) ~= sent then scrye.store.set("sent." .. b.id, sent) end
      return sent
    end
    local kept = scrye.store.get("sent." .. b.id) or ""
    if kept ~= "" then return kept end
  end
  return b.name
end
-- a guild with one pool, or none, has no maximum for the other: no bar for it
local function has(b) return b.id == "hp" or (tonumber(get(b.max)) or 0) > 0 end

local function comma(n)
  local s, k = string.format("%.0f", n), nil
  repeat s, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2") until k == 0
  return s
end
local function draw_bars()
  local rows = {}
  for _, b in ipairs(BARS) do
    if shown(b.id) and has(b) then
      local cur, max = tonumber(get(b.value)), tonumber(get(b.max)) or 0
      rows[#rows + 1] = table.concat({ esc(bar_name(b):gsub("%c", " ")), max > 0 and cur or 0, max > 0 and max or 100,
        cur and comma(cur) .. (max > 0 and " / " .. comma(max) or "") or "", b.from, b.to }, "\t")
    end
  end
  scrye.setState(P .. "bars", table.concat(rows, "\n"))
end

-- ---------------------------------------------------------------- the lines
-- The guild's colours: a letter after '<' sets it and is not shown; outside is white.
local COLOUR = { y = "#E8D44D", r = "#FF6B6B", b = "#6FA8FF", g = "#5FD38D", c = "#4BE4FF", v = "#C792EA", s = "#B8C0CC", w = "text" }
-- A text widget does not wrap, and a guild line is wider than the panel: it is broken here,
-- between the guild's own pieces - never inside [brackets] or a coloured stretch.
local WIDTH = 40
local function guild_line(n)
  local raw = get("character.gline" .. n .. ".raw"):gsub("%^%^", "~")
  local lines, line, len = {}, {}, 0
  local function put(piece)
    if piece == "" then return end
    local plain = piece:gsub("<%a([^<>]*)>", "%1")
    local size = utf8.len(plain) or #plain
    if len > 0 and len + 1 + size > WIDTH then lines[#lines + 1] = table.concat(line, " ") ; line, len = {}, 0 end
    line[#line + 1] = (esc(piece):gsub("<(%a)([^<>]*)>", function(c, word) return "@{" .. (COLOUR[c] or "text") .. "}" .. word .. "@{}" end))
    len = len + (len > 0 and 1 or 0) + size
  end
  local from, square, angle = 1, 0, 0
  for at = 1, #raw do
    local c = raw:sub(at, at)
    if c == "[" then square = square + 1 elseif c == "]" then square = math.max(0, square - 1)
    elseif c == "<" and raw:match("^<%a[^<>]*>", at) then angle = 1 elseif c == ">" then angle = 0
    elseif c == " " and angle == 0 and (square == 0 or not raw:find("]", at, true)) then put(raw:sub(from, at - 1)) ; from = at + 1 end
  end
  put(raw:sub(from))
  if len > 0 then lines[#lines + 1] = table.concat(line, " ") end
  return table.concat(lines, "\n")
end

local function short(n)
  if n >= 1e9 then return string.format("%.2fB", n / 1e9) end
  if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
  if n >= 1e4 then return string.format("%.0fk", n / 1e3) end
  return string.format("%.0f", n)
end
local function xp_line()
  local xp, start, next = tonumber(get("mip.xp.xp")), tonumber(get("mip.xp.start")), tonumber(get("mip.xp.next"))
  local level = tonumber(get("mip.xp.level"))
  if not xp or not level then return "" end
  local s = string.format("Level @{text,bold}%d@{} @{dim}· %s XP@{}", level, short(xp))
  if start and next and next > start then
    local pct = math.floor((xp - start) * 100 / (next - start))
    s = s .. (pct >= 100 and " @{dim}·@{} @{success}can advance@{}" or string.format(" @{dim}·@{} %d%%", math.max(0, pct)))
  end
  return s
end

local function draw_guild()
  local out = {}
  for n = 1, 2 do local l = guild_line(n) ; if l ~= "" then out[#out + 1] = l end end
  scrye.setState(P .. "guild", table.concat(out, "\n"))
end
local function draw_xp() scrye.setState(P .. "xp", xp_line()) end
local function enemy_bar(pct)                    -- nil: nobody there
  scrye.setState(P .. "enemybar", table.concat({ "Enemy", pct or 0, 100, pct and comma(pct) .. "%" or "", "#6E1616", "#FF9A8A" }, "\t"))
end
local function draw_enemy()
  local name = get("enemy.name")
  if name == "" then
    scrye.setState(P .. "enemy", "@{dim}no enemy@{}") ; enemy_bar(nil) return
  end
  local round = tonumber(get("combat.round")) or 0
  scrye.setState(P .. "enemy", "@{error}" .. esc(name) .. "@{}"
    .. (round > 0 and string.format("%s@{dim}round %d@{}", #name + 12 > WIDTH and "\n" or " @{dim}·@{} ", round) or ""))
  enemy_bar(tonumber(get("enemy.health")) or 0)
end

-- ---------------------------------------------------------------- the panel
local built
local set_name, toggle
local function labels()
  local out = {}
  for _, p in ipairs(PARTS) do out[#out + 1] = p[2] .. (shown(p[1]) and ": on" or ": off") end
  scrye.setState(P .. "pools", table.concat(out, "\n", 1, 3))      -- two rows: five buttons do not fit in one
  scrye.setState(P .. "lines", table.concat(out, "\n", 4))
  for _, id in ipairs({ "gp1", "gp2" }) do scrye.setState(P .. id .. "name", scrye.store.get("name." .. id) or "") end
end

-- Rebuilt only when a line appears or goes; the bars are rows of one widget and are just drawn again.
local function build()
  local w, sig = { { type = "meters", bind = P .. "bars" } }, {}
  for _, id in ipairs({ "guild", "xp" }) do sig[#sig + 1] = id .. tostring(shown(id)) end
  sig = table.concat(sig, "|")
  if sig == built then return end
  built = sig
  if shown("guild") then w[#w + 1] = { type = "text", bind = P .. "guild" } end
  w[#w + 1] = { type = "text", bind = P .. "enemy" }
  w[#w + 1] = { type = "meters", bind = P .. "enemybar" }
  if shown("xp") then w[#w + 1] = { type = "text", bind = P .. "xp" } end
  scrye.addPanel{
    title = "Vitals 3K", width = 300, accent = "#D855B8",
    tabs = {
      { title = "Bars", widgets = w },
      { title = "Settings", widgets = {
          { type = "label", text = "What your guild calls its pools:", color = "dim" },
          { type = "input", text = "GP1", bind = P .. "gp1name", onSubmit = function(t) set_name("gp1", t) end },
          { type = "input", text = "GP2", bind = P .. "gp2name", onSubmit = function(t) set_name("gp2", t) end },
          { type = "label", text = "Shown on the Bars tab:", color = "dim" },
          { type = "buttonrow", bind = P .. "pools", onClick = function(_, i) if PARTS[i] then toggle(PARTS[i][1]) end end },
          { type = "buttonrow", bind = P .. "lines", onClick = function(_, i) if PARTS[i + 3] then toggle(PARTS[i + 3][1]) end end },
      } },
    },
  }
end

set_name = function(id, name)
  name = tostring(name or ""):gsub("[%c]", " "):gsub("^%s+", ""):gsub("%s+$", "")
  if name == "-" then name = "" end
  scrye.store.set("name." .. id, name:sub(1, 16))
  labels() ; draw_bars()
end
toggle = function(id)
  scrye.store.set("hide." .. id, shown(id) and "1" or "0")
  labels() ; draw_bars() ; build()
end

local function help()
  note("vitalsk gp1 <name> | gp2 <name>   what your guild calls its pools ('-' goes back)")
  note("vitalsk sp | gp1 | gp2 | guild | xp   show or hide that part")
end
scrye.addAlias{ pattern = "^vitalsk(?:\\s+(.*))?$", regex = true, run = function(arg)
  local verb, rest = tostring(arg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  verb = verb:lower()
  if (verb == "gp1" or verb == "gp2") and rest ~= "" then
    set_name(verb, rest)
    for _, b in ipairs(BARS) do if b.id == verb then note(verb .. " is called " .. bar_name(b)) end end
    return
  end
  for _, p in ipairs(PARTS) do
    if verb == p[1] and rest == "" then toggle(verb) ; note(p[2] .. (shown(verb) and ": shown" or ": hidden")) return end
  end
  help()
end }

-- ---------------------------------------------------------------- live
for _, b in ipairs(BARS) do
  scrye.watch(b.value, draw_bars) ; scrye.watch(b.max, draw_bars)
  if b.tag then scrye.watch(b.tag, draw_bars) end
end
for _, path in ipairs({ "character.gline1", "character.gline2" }) do scrye.watch(path, draw_guild) end
for _, path in ipairs({ "enemy.name", "enemy.health", "combat.round" }) do scrye.watch(path, draw_enemy) end
scrye.watch("mip.xp", draw_xp)

labels() ; draw_bars() ; draw_guild() ; draw_enemy() ; draw_xp() ; build()
