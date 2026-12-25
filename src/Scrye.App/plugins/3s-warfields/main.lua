-- 3S Warfields - a HUD for the Warfields, the battles beyond the War Gate.
--
-- WHAT THE SERVER GIVES, AND WHAT IT DOES NOT (two `.gmcp fields` captures of Goran on the
-- field of Nagashino, 13 Dec 2026):
--   * There is no Warfields GMCP package. The battle, the scale, the map, the log and the
--     honours exist only as what 'warstatus', 'warmap', 'warlog' and 'honours' print, so
--     those four are READ OFF THE SCREEN: each prints one box framed by "+=-=-=...=-+"
--     borders with "| ... |" lines, and its title says which it is.
--   * Room.Info names the area "Warfields". The Hall of Gates and a muster ground have room
--     numbers of their own; every room of a battle's FIELD shares one (62440 for Nagashino),
--     with exits that point back at that same number - unmappable, like the Sea of Chaos, so
--     the automapper is held while you are on one.
--   * Room.Contents lists soldiers as monsters, named by rank and regiment:
--       "Colonel Naito Masatoyo of the Kai Retainers", "A Takeda ashigaru of the Kai
--       Retainers" x3, "Lord Takeda Katsuyori, commander of the Takeda army".
--     Nothing marks whose they are; the side is worked out from the names (see side_of).
--   * The [Warfields] news line is plain text, not on the channel feed.
--
-- NOT SEEN YET, and so not built or only guessed at - each marked UNSEEN where it is used:
--   a battle lost, ranks past "Stranger". Volleys, charges and
--   guns making ready have been seen; nothing is done about them.
-- The map's ground colours (cyan yours, red the enemy's) are colour codes on the line and
-- do not reach a trigger, which sees its text; the units' marks do.
--
-- 0.2.0 (25 Dec 2026), from a read-through, before the next visit:
--   * a regiment's name that fits regiments of BOTH sides ("the Arquebusiers") is "side not
--     known"; it was whichever side the table walk met first, a different one from run to run
--   * a crowded room's Room.Contents comes in pages; every page counts, not only the last
--   * strength and morale are read by their columns, so a state of two words stays whole
--   * the colour tokens are the client's own (success / warning)
--   * on a Scrye with plugin API 1.26 the tabs are drawn, and the map is a grid of tiles
--
-- 0.5.1 (25 Dec 2026): a taken colour goes home. 'wf fight' attacked everyone it met on the way with
--   it; now it finishes the room, walks past the rest, plants, and only then fights on (it fights
--   on the way when they do not let it by). A target you clicked before the colour was taken waits
--   for it. From Goran's log of Fredericksburg:
--   * one square of the map is one room there, and 2 x 2 at Fushimi and Fort Wagner: every way was
--     worked out on a field twice its size. The steps between two maps now tell which it is.
--   * a colour is planted in one room only, the camp by name, and the game says so elsewhere
--   * 'warstatus' breaks the line about the colour anywhere ("...division. Plant it / in your camp")
--   * "You cannot go east." is a step not taken: it was counted, and put the camp in the wrong place
--   * the colour planted in the camp was read as a soldier, of the regiment it was taken from
--   * your own units on the move drew the walker off its way to the enemy
--
-- 0.5.0 (25 Dec 2026): what wins a battle, on the Battle tab: the rule for all of them, and your
--   side's task from the battle's briefing ('battles <number>'), which is read and kept.
--
-- 0.4.1 (25 Dec 2026): 'warmap' marks only the units you can see, and at a battle's start that may
--   be none of the enemy's. The walker then makes for the enemy's camp, across the front, and no
--   longer begins with the unseen ground around your own.
--
-- 0.4.0 (25 Dec 2026), from the logs of Goran's battle at Fort Wagner, seen through to its win:
--   * a scattered regiment's men lose its name ("A Confederate infantryman") and its mark on the
--     map. They are soldiers all the same, and with nothing marked the walker now goes looking:
--     where the scouts say, what the line of sight shows, then the ground not yet seen.
--   * a taken colour is carried to the camp and planted ('wf fight'), for whoever carries one
--     loses the next. A decided battle ends the walk.
--   * news broken over two lines is one piece; "A handful of menwavering" is two.
--
-- 0.3.2 (25 Dec 2026): the units move while you fight, so the walker reads the map again as soon
--   as a room is finished, and when the room it came to for an enemy unit is empty.
--
-- 0.3.1 (25 Dec 2026): the room you are sent to on enlisting is remembered. It is the one you
--   can leave a battle from before it is decided ('muster'); 'wf camp' walks back to it.
--
-- 0.3.0 (25 Dec 2026), from Eldran's log and captures of Fushimi Castle and Goran's of Fort Wagner:
--   * the plugin walks the field: 'wf walk' goes to the enemy and leaves the fighting to you,
--     'wf fight' goes and fights, a click on the map goes there. See "the walker" below.
--   * a fact that makes it possible: one square of warmap is 2 x 2 rooms at Fushimi. Every map
--     in that log agrees with it, room by room. (Not on every field: see W.scale, 0.5.1.)
--   * an army is not always called what its side is: "The West" fields "A Western ashigaru",
--     "Tokugawa" fields "An Oda-Tokugawa ashigaru". See side_of.
--   * the news line is "[Warfields]: ..."; five more kinds of ground (wall, breach, ...)

local P = "plugin.3s-warfields."
local OWN, FOE, YOU = "#4BE4FF", "#FF5A5A", "#FFE14B"

local function S(x) return x == nil and "" or tostring(x) end
local function esc(s) return (S(s):gsub("@", "@@")) end
local function col(c, s) return "@{" .. c .. "}" .. esc(s) .. "@{}" end
local function trim(s) return (S(s):gsub("^%s+", ""):gsub("%s+$", "")) end
local function rtrim(s) return (S(s):gsub("%s+$", "")) end
local function say(msg) scrye.print("@{#C0392B,bold}[warfields]@{} " .. msg) end
local function clock()
  local ok, t = pcall(os.date, "%H:%M")
  return ok and tostring(t) or "?"
end

-- ------------------------------------------------------------------ what is known
local BATTLE = nil       -- the last 'warstatus': { name, size, hard, mine, sides = {}, bar, scale, armies = {}, at }
local MAP = nil          -- the last 'warmap': { name, local_view, rows = {}, x, y, units = {}, at, walked }
local LOG = nil          -- the last 'warlog': { name, lines = { { min, text } }, at }
local HON = nil          -- the last 'honours': { pairs = { { k, v } }, notes = {}, at }
local HERE = { list = {}, room = nil }   -- the room's soldiers, from Room.Contents
local NEWS = {}          -- the [Warfields] line, newest last
local NEWS_MAX = 30
local ROOM = nil         -- the last Room.Info
local FIELD = {}         -- room numbers known to be a battle's field (shared by all its rooms)
local on_field, holding = false, false
local ARMY_MINE = {}     -- what an army's own men call it ("Western") -> true yours, false the enemy's
local UNIT_SIDE = {}     -- regiment (lower case) -> side, learned from a soldier whose name says it;
                         -- false once soldiers of both sides have claimed the name

-- ------------------------------------------------------------------ whose soldier
-- "Oda and Tokugawa" fields soldiers named for either: any of a side's own words in a
-- soldier's name is that side's.
local function side_words(side)
  local out = {}
  for w in (S(side) .. " and "):gmatch("(.-) and ") do
    w = trim(w)
    if w ~= "" then out[#out + 1] = w end
  end
  return out
end

local function sides()
  local out = {}
  if BATTLE then for _, s in ipairs(BATTLE.sides) do out[#out + 1] = s.name end end
  return out
end

-- a phrase in a text as whole words
local function has_words(text, w)
  return (" " .. text .. " "):find("%f[%w]" .. w:gsub("%p", "%%%0") .. "%f[%W]") ~= nil
end

-- the ONE side whose word is in the text; nil when none is, or both are (then also true)
local function named_for(text)
  local found = nil
  for _, side in ipairs(sides()) do
    for _, w in ipairs(side_words(side)) do
      if has_words(text, w) then
        if found and found ~= side then return nil, true end
        found = side
      end
    end
  end
  return found
end

-- the enemy's name, when there is exactly one
local function enemy_side()
  local other = nil
  for _, n in ipairs(sides()) do
    if BATTLE.mine and n ~= BATTLE.mine then
      if other then return nil end
      other = n
    end
  end
  return other
end

-- "A Western ashigaru" -> "Western": the army's word in a common soldier's name. Never read
-- from an officer, whose capitals are his own name.
local function army_word(who) return S(who):match("^An? (%u[%w%-']*) %l") end

-- how many letters two words have in common from the start
local function common(a, b)
  local n = 0
  while n < #a and n < #b and a:byte(n + 1) == b:byte(n + 1) do n = n + 1 end
  return n
end

-- The side an army's word belongs to: as learned (the men in the camp you enlisted into are
-- yours, a man who attacks you is not), or by the word itself, which starts as the side's name
-- does: "The West" - "Western", "The Confederacy" - "Confederate". One side only, or it tells
-- nothing.
local function army_side(word)
  if not word then return nil end
  if ARMY_MINE[word] == true then return BATTLE and BATTLE.mine end
  if ARMY_MINE[word] == false then return enemy_side() end
  local found = nil
  for _, side in ipairs(sides()) do
    for _, own in ipairs(side_words(side)) do
      own = own:lower():gsub("^the ", "")
      for part in word:lower():gmatch("%a+") do
        local n = common(own, part)
        if n >= 4 and n >= 0.6 * math.min(#own, #part) then
          if found and found ~= side then return nil end
          found = side
        end
      end
    end
  end
  return found
end

local function unit_key(unit) return (S(unit):lower():gsub("^the ", "")) end

-- The side of a soldier of `unit` called `who`. In order: a commander's own army; a side's
-- word in the soldier's name ("A Takeda ashigaru"); his army's word (army_side); what a comrade's name has already told
-- of the regiment; the regiment's name, whole or within one of those 'warstatus' lists ("the
-- Kai Retainers" in "Kosaka's troop of the Kai retainers"), when only one side has such a
-- regiment. Otherwise unknown - and never a guess: this is what tells friend from foe.
local function side_of(who, unit, army)
  if army then return named_for(army) or army_side(army) or army end
  local s, both = named_for(who)
  if not s and not both then s = army_side(army_word(who)) end
  local key = unit_key(unit)
  if s then
    if key ~= "" then
      if UNIT_SIDE[key] == nil then UNIT_SIDE[key] = s
      elseif UNIT_SIDE[key] ~= s then UNIT_SIDE[key] = false end
    end
    return s
  end
  if key == "" then return nil end
  if UNIT_SIDE[key] ~= nil then return UNIT_SIDE[key] or nil end
  s = named_for(unit)
  if s then return s end
  if BATTLE then
    -- the whole name first, then the name within a longer one; each only if one side has it
    for _, whole in ipairs({ true, false }) do
      local found, both = nil, false
      for side, regs in pairs(BATTLE.armies) do
        for _, r in ipairs(regs) do
          local name = unit_key(r.name)
          if (whole and name == key) or (not whole and has_words(name, key)) then
            if found and found ~= side then both = true end
            found = side
          end
        end
      end
      if both then return nil end
      if found then return found end
    end
  end
  return nil
end

local PACE = { ["Drummer"] = true, ["Conch-blower"] = true, ["Piper"] = true, ["Trumpeter"] = true,
               ["Bugler"] = true, ["Fifer"] = true }
local COLOUR = { ["Standard-bearer"] = true, ["Ensign"] = true }

-- One Room.Contents monster as a soldier: who, the regiment, and what he is to it.
local function soldier(name, count)
  name = S(name)
  if name:find("^The taken .-colour of ") then return nil end          -- the one planted in the camp
  local who, army = name:match("^(.-), commander of the (.+) army$")
  if who then return { who = who, unit = "", army = army, role = "commander", count = count } end
  local w, unit = name:match("^(.-) of (.+)$")
  if not w then                      -- a scattered regiment's man: "A Confederate infantryman"
    if name:find("^An? %u[%w%-']* %l") then return { who = name, unit = "", role = "men", count = count } end
    return nil
  end
  local first = w:match("^(%S+)")
  local role = "officer"
  if COLOUR[first] or w:find("^Colou?r sergeant ") then role = "colour"
  elseif PACE[first] then role = "pace"
  elseif first == "A" or first == "An" then role = "men" end
  return { who = w, unit = unit, role = role, count = count }
end

-- ------------------------------------------------------------------ reading the boxes
-- "Baba's horsemen                   Full strength  steady": the name is padded to 34
-- characters and the strength to 15, so either may be more than one word. A name longer than
-- its column runs straight into the strength: "...the Kai retainersFull strength".
local NAME_W, STRENGTH_W = 34, 15
local function read_regiment(line)
  local s = trim(line)
  local name, rest
  if #s <= NAME_W then return { name = s } end
  if s:sub(NAME_W, NAME_W) == " " then
    name, rest = s:sub(1, NAME_W), s:sub(NAME_W + 1)
  else
    name, rest = s:match("^(.-%l)(%u.*)$", 1)
    -- the join is the first small letter with a capital straight behind it
    if not name then name, rest = s:sub(1, NAME_W), s:sub(NAME_W + 1) end
  end
  local strength, morale = rest:match("^(.-)%s%s+(.+)$")
  if not strength then strength, morale = rest:match("^(.- men)(%a.*)$") end       -- "A handful of menwavering"
  if not strength then
    if #rest > STRENGTH_W then strength, morale = rest:sub(1, STRENGTH_W), rest:sub(STRENGTH_W + 1)
    else strength = rest end
  end
  morale = morale and trim(morale) or nil
  return { name = trim(name), strength = trim(strength), morale = morale ~= "" and morale or nil }
end

local function read_status(body)
  local b = { sides = {}, armies = {}, army_order = {}, at = clock() }
  local mode, army = nil, nil
  for _, raw in ipairs(body) do
    local line = rtrim(raw)
    local t = trim(line)
    if t == "" then
      if mode == "sides" or mode == "carry" then mode = nil end
    elseif not b.name and t:find("%(.+%)$") then
      b.name, b.size, b.hard = t:match("^(.-)%s*%(([^,]+),%s*([^)]+)%)$")
      if not b.name then b.name = t end
    elseif t:find("^You fight for ") then
      b.mine = t:match("^You fight for (.-)%.?$")
    elseif t:find("^Side%s+Players") then
      mode = "sides"
    elseif mode == "sides" then
      local n, pl, se, co = t:match("^(.-)%s+(%d+)%s+(%d+)%s+(%d+)$")
      if n then b.sides[#b.sides + 1] = { name = n, players = tonumber(pl), sectors = tonumber(se), colours = tonumber(co) } end
    elseif t:find("^%[[=|%-%s<>#]*%]$") then
      b.bar = t
    elseif t:find("^You carry the taken ") or mode == "carry" then      -- two sentences, broken anywhere
      b.carrying = (mode == "carry" and b.carrying .. " " or "") .. t
      mode = "carry"
      b.carry = trim(((b.carrying:match(" colour of (.*)$") or ""):gsub("%.? Plant.*$", ""):gsub("%.$", "")))
      b.camp = b.carrying:match(" Plant it in your camp, about (.-)%.?$")
    elseif t:find("^The scale: ") then
      b.scale = t:match("^The scale: (.-)%.?$")
    elseif t:find(": %d+ regiments? still in the field") then
      army = t:match("^(.-): %d+ regiments?")
      b.armies[army] = {}
      b.army_order[#b.army_order + 1] = army
      mode = "army"
    elseif mode == "army" and army and line:find("^%s%s+%S") then
      local regs = b.armies[army]
      regs[#regs + 1] = read_regiment(line)
    end
  end
  -- "You fight for the Union." beside "The Union" in the table: one name
  local function bare(n) return (S(n):lower():gsub("^the ", "")) end
  for _, s in ipairs(b.sides) do if b.mine and bare(s.name) == bare(b.mine) then b.mine = s.name end end
  return b
end

-- a grid row is single cells a space apart, and nothing else: ". w . . . # ~"
local function grid_row(t)
  if #t < 9 or #t % 2 == 0 then return false end
  for i = 1, #t do
    local sp = t:sub(i, i) == " "
    if (i % 2 == 0) ~= sp then return false end
  end
  return true
end

local function read_map(title, body)
  local m = { rows = {}, units = {}, at = clock(), walked = 0 }
  m.name = title:gsub(": around you$", "")
  m.local_view = title:find(": around you$") ~= nil
  local in_units = false
  for _, raw in ipairs(body) do
    local t = trim(raw)
    if t:find("^Mark%s+Type%s+Unit") then
      in_units = true
    elseif in_units then
      local mark, kind, name, men, state = t:match("^(%a)%s+(%a+)%s+(.-)%s+(%d+)%s+(%a.*)$")
      if mark then m.units[#m.units + 1] = { mark = mark, kind = kind, name = name, men = tonumber(men), state = state } end
    elseif grid_row(t) then
      m.rows[#m.rows + 1] = (t:gsub(" ", ""))
    end
  end
  for y, r in ipairs(m.rows) do
    local x = r:find("X", 1, true)
    if x then m.x, m.y = x, y end
  end
  return m
end

local function read_log(title, body)
  local l = { name = trim((title:gsub("^War log:%s*", ""))), lines = {}, at = clock() }
  for _, raw in ipairs(body) do
    local min, text = raw:match("^%s*(%d+) (.+)$")
    if min then
      l.lines[#l.lines + 1] = { min = tonumber(min), text = rtrim(text) }
    elseif #l.lines > 0 and trim(raw) ~= "" then
      local last = l.lines[#l.lines]
      last.text = last.text .. " " .. trim(raw)       -- a wrapped line carries on
    end
  end
  return l
end

local function read_honours(body)
  local h = { pairs = {}, notes = {}, at = clock() }
  for _, raw in ipairs(body) do
    local t = trim(raw)
    local k, v = t:match("^(.-)%s%s+(.+)$")
    if not k then k, v = t:match("^(.-)%s+(%d+)$") end
    if k then h.pairs[#h.pairs + 1] = { k = k, v = v }
    elseif t ~= "" then h.notes[#h.notes + 1] = t end
  end
  return h
end

-- ------------------------------------------------------------------ drawing
local TERRAIN = { ["."] = "open", ["%"] = "woods", [","] = "marsh", ["^"] = "hill", ["~"] = "river",
                  [":"] = "ford", ["|"] = "bridge", ["+"] = "road", ["#"] = "redoubt", ['"'] = "village",
                  ["*"] = "camp", ["w"] = "baggage", ["="] = "wall", ["/"] = "breach", ["&"] = "bastion",
                  ["-"] = "trench" }
local GROUND = { ["."] = "#6B7A5A", ["%"] = "#2E8B3A", [","] = "#5E7F6E", ["^"] = "#B8A068", ["~"] = "#3991B7",
                 [":"] = "#7FC8E0", ["|"] = "#C9B27A", ["+"] = "#A89878", ["#"] = "#9A9A9A", ['"'] = "#D0A070",
                 ["*"] = "#E0D060", ["w"] = "#B07840", ["="] = "#54545C", ["/"] = "#E08030", ["&"] = "#A0A0B4",
                 ["-"] = "#7A6248" }
local MORALE = { eager = "success", steady = "info" }  -- UNSEEN: any other word is drawn as a warning

local function morale_col(m) return MORALE[S(m):lower()] or "warning" end

-- ---- the drawn tabs (plugin API 1.26): the same facts as rows, beside the text an older
-- Scrye shows. One state per widget, under r.
local RICH = (function()
  local maj, min = S(scrye.api):match("^(%d+)%.(%d+)")
  maj, min = tonumber(maj), tonumber(min)
  return maj ~= nil and (maj > 1 or (maj == 1 and min >= 26))
end)()
local function row(title, note, badge, badge_col, title_col)
  return table.concat({ esc(title), esc(note), esc(badge), S(badge_col), S(title_col) }, "\t")
end
local function rput(key, rows) if RICH then scrye.setState(P .. "r." .. key, table.concat(rows, "\n")) end end
local function plural(n, one, many) return n .. " " .. (n == 1 and one or (many or one .. "s")) end
local function side_col(name) return BATTLE and name == BATTLE.mine and OWN or FOE end

-- What wins this battle, as lines { kind, title, text }.
local function objectives()
  local b = BATTLE
  local out = { { "Any battle", "Tip the scale all the way, or leave the enemy no unit to fight with." } }
  local text = S(scrye.store.get("brief." .. S(b.name)))
  if text == "" then
    out[2] = { "This battle's own task", "Not read yet: press Objectives (in the Hall of Gates it reads every battle's)." }
    return out
  end
  local function bare(n) return (S(n):lower():gsub("^the ", "")) end
  for l in text:gmatch("[^\n]+") do
    local f = {}
    for x in (l .. "\t"):gmatch("(.-)\t") do f[#f + 1] = x end
    if f[1] == "more" then out[#out + 1] = { "This battle", f[2] }
    elseif bare(f[2]) == bare(b.mine) then
      out[#out + 1] = { "Your task", f[4] }
      if S(f[5]) ~= "" then out[#out + 1] = { "The odds", f[5] } end
    elseif b.mine then out[#out + 1] = { "Their commander", f[3] .. ". In some battles his fall ends it." } end
  end
  return out
end

local function rich_battle()
  if not RICH then return end
  local b = BATTLE
  if not b then
    rput("head", { row(on_field and "On the field" or "No battle read yet", "press Refresh, or type warstatus") })
    rput("battle", {})
    return
  end
  rput("head", { row(b.name, (b.size and (b.size .. ", " .. S(b.hard)) or "") .. "  \u{00B7}  read at " .. b.at,
    b.mine and ("for " .. b.mine) or "", b.mine and OWN or "") })
  local L = {}
  if b.scale then
    L[#L + 1] = row("The scale", "", b.scale)
    if b.bar then L[#L + 1] = "| " .. col("dim", b.bar) end
  end
  if b.carry then L[#L + 1] = row("You carry a colour", b.carry .. (b.camp and ("  \u{00B7}  camp " .. b.camp) or ""), "plant it", "warning") end
  L[#L + 1] = "# To win"
  for _, o in ipairs(objectives()) do L[#L + 1] = "| " .. col("accent", o[1] .. ": ") .. esc(o[2]) end
  L[#L + 1] = "# Sides"
  for _, s in ipairs(b.sides) do
    L[#L + 1] = row(s.name, plural(s.players, "player") .. ", " .. plural(s.sectors, "sector") .. ", " .. plural(s.colours, "colour"),
      b.mine and (s.name == b.mine and "yours" or "enemy") or "", b.mine and side_col(s.name) or "", side_col(s.name))
  end
  for _, army in ipairs(b.army_order) do
    local regs = b.armies[army]
    L[#L + 1] = "# " .. esc(army .. " - " .. plural(#regs, "regiment") .. " in the field")
    for _, r in ipairs(regs) do
      L[#L + 1] = row(r.name, r.strength, r.morale, r.morale and morale_col(r.morale) or "")
    end
  end
  rput("battle", L)
end

-- the map as tiles: a unit's or your own mark keeps its letter; baggage, whose mark is a small
-- letter like an enemy unit's, becomes "$" so the palette can tell them apart
local GRID_PAL = { ["X"] = YOU, ["$"] = GROUND["w"], ["?"] = "#7A7A7A" }
for ch, c in pairs(GROUND) do if ch ~= "w" then GRID_PAL[ch] = c end end
for i = 0, 25 do
  local up, low = string.char(65 + i), string.char(97 + i)
  if up ~= "X" then GRID_PAL[up] = OWN end
  GRID_PAL[low] = FOE
end
GRID_PAL["@"] = "#35D07F"           -- the square of the room you came in by
local HOME_SQUARE = nil            -- { cx, cy } of it, once known; kept by the walker
local GRID_LABELS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz?"
local LEGEND_ORDER = { ".", "%", ",", "^", "~", ":", "|", "+", "#", '"', "*", "w", "=", "/", "&", "-" }

local function rich_map()
  if not RICH then return end
  local m = MAP
  if not m then rput("grid", {}) ; rput("units", {}) ; return end
  local marks = {}
  for _, u in ipairs(m.units) do marks[u.mark] = true end
  local G = {}
  for _, r in ipairs(m.rows) do
    G[#G + 1] = (r:gsub(".", function(ch)
      if ch == "w" and not marks["w"] then return "$" end
      return GRID_PAL[ch] and ch or "?"
    end))
  end
  local h = HOME_SQUARE
  if h and not m.local_view and G[h[2]] and not G[h[2]]:sub(h[1], h[1]):find("%a") then
    G[h[2]] = G[h[2]]:sub(1, h[1] - 1) .. "@" .. G[h[2]]:sub(h[1] + 1)
  end
  rput("grid", G)
  local own, foe = {}, {}
  for _, u in ipairs(m.units) do
    local mine = u.mark:find("%u") ~= nil
    local t = mine and own or foe
    t[#t + 1] = row(u.mark .. "  " .. u.name, u.kind .. "  \u{00B7}  " .. u.men .. (u.men == 1 and " man" or " men"),
      u.state, morale_col(u.state), mine and OWN or FOE)
  end
  local L = {}
  if #own > 0 then L[#L + 1] = "# Your side's units" for _, l in ipairs(own) do L[#L + 1] = l end end
  if #foe > 0 then L[#L + 1] = "# The enemy's units" for _, l in ipairs(foe) do L[#L + 1] = l end end
  rput("units", L)
end

local function build_battle()
  rich_battle()
  if not BATTLE then
    scrye.setState(P .. "summary", on_field and "on the field - press Refresh (warstatus)" or "no battle read yet")
    scrye.setState(P .. "battle", col("dim", "Nothing read yet. On a battle's field, 'warstatus' (or the button above) fills this tab."))
    return
  end
  local b = BATTLE
  local head = S(b.name)
  if b.size then head = head .. "  -  " .. b.size .. ", " .. S(b.hard) end
  scrye.setState(P .. "summary", head .. (b.mine and ("  -  for " .. b.mine) or ""))
  local L = {}
  if b.mine then L[#L + 1] = "You fight for " .. col(OWN .. ",bold", b.mine) .. "." end
  if b.carry then L[#L + 1] = "You carry the colour of " .. col("warning", b.carry) .. (b.camp and (" - your camp is about " .. esc(b.camp)) or "") .. "." end
  for _, o in ipairs(objectives()) do L[#L + 1] = col("accent", o[1] .. ": ") .. esc(o[2]) end
  if b.scale then L[#L + 1] = "The scale: " .. col("accent,bold", b.scale) .. (b.bar and ("   " .. col("dim", b.bar)) or "") end
  L[#L + 1] = ""
  L[#L + 1] = col("dim", string.format("%-28s %7s %7s %7s", "Side", "Players", "Sectors", "Colours"))
  for _, s in ipairs(b.sides) do
    local c = (s.name == b.mine) and OWN or FOE
    L[#L + 1] = col(c, string.format("%-28s", s.name)) .. esc(string.format(" %7d %7d %7d", s.players, s.sectors, s.colours))
  end
  for _, army in ipairs(b.army_order) do
    local regs = b.armies[army]
    L[#L + 1] = ""
    L[#L + 1] = col(((army == b.mine) and OWN or FOE) .. ",bold", army) .. col("dim", "   " .. #regs .. (#regs == 1 and " regiment" or " regiments") .. " in the field")
    for _, r in ipairs(regs) do
      L[#L + 1] = "  " .. esc(string.format("%-42s", r.name)) .. " " .. esc(string.format("%-14s", S(r.strength)))
                  .. " " .. col(morale_col(r.morale), S(r.morale))
    end
  end
  L[#L + 1] = ""
  L[#L + 1] = col("dim", "read at " .. b.at)
  scrye.setState(P .. "battle", table.concat(L, "\n"))
end

local function build_map()
  rich_map()
  if not MAP then
    scrye.setState(P .. "maphdr", "no map yet - press Refresh (warmap)")
    scrye.setState(P .. "map", "")
    scrye.setState(P .. "units", "")
    return
  end
  local m = MAP
  local hdr = m.name .. (m.local_view and "  -  around you" or "  -  the whole field") .. "   read at " .. m.at
  if m.walked > 0 then hdr = hdr .. "   - you have walked " .. m.walked .. (m.walked == 1 and " room" or " rooms") .. " since" end
  scrye.setState(P .. "maphdr", hdr)
  local marks = {}
  for _, u in ipairs(m.units) do marks[u.mark] = true end
  local L = {}
  for _, r in ipairs(m.rows) do
    local cells = {}
    for i = 1, #r do
      local ch = r:sub(i, i)
      local c
      if ch == "X" then c = YOU .. ",bold"
      elseif ch:find("%u") then c = OWN .. ",bold"
      elseif ch:find("%l") and (ch ~= "w" or marks["w"]) then c = FOE .. ",bold"
      else c = GROUND[ch] or "dim" end
      cells[#cells + 1] = col(c, ch)
    end
    L[#L + 1] = table.concat(cells, " ")
  end
  scrye.setState(P .. "map", table.concat(L, "\n"))
  local U = {}
  U[#U + 1] = col("dim", string.format("%-4s %-6s %-40s %4s  %s", "Mark", "Type", "Unit", "Men", "State"))
  for _, u in ipairs(m.units) do
    local c = u.mark:find("%u") and OWN or FOE
    U[#U + 1] = col(c .. ",bold", string.format("%-4s", u.mark)) .. " " .. esc(string.format("%-6s %-40s %4d", u.kind, u.name, u.men))
                .. "  " .. col(morale_col(u.state), u.state)
  end
  scrye.setState(P .. "units", table.concat(U, "\n"))
end

local ROLE_ORDER = { commander = 1, officer = 2, colour = 3, pace = 4, men = 5 }
local ROLE_NOTE = { commander = "the army's commander", colour = "carries the colour", pace = "sets the pace" }

local function build_here()
  if not on_field then
    scrye.setState(P .. "here", col("dim", "Not on a battle's field."))
    rput("here", { row("Not on a battle's field") })
    return
  end
  local L = {}
  L[#L + 1] = col("accent,bold", ROOM and S(ROOM.name) or "?")
  local R = { "# " .. esc(ROOM and S(ROOM.name) or "?") }
  if #HERE.list == 0 then
    R[#R + 1] = row(col("dim", "No soldiers here"))
    rput("here", R)
    L[#L + 1] = col("dim", "No soldiers here.")
    scrye.setState(P .. "here", table.concat(L, "\n"))
    return
  end
  -- first everyone's word is heard, so that a man's side does not hang on who is listed
  -- before him; then each is put with his regiment ON HIS SIDE - both armies may have one of
  -- that name in the room
  for _, s in ipairs(HERE.list) do side_of(s.who, s.unit, s.army) end
  local units, order = {}, {}
  for _, s in ipairs(HERE.list) do
    local name = s.unit ~= "" and s.unit or (s.army and ("the " .. s.army .. " army") or "Men of no regiment")
    local side = side_of(s.who, s.unit, s.army)
    local key = name .. "\0" .. S(side)
    if not units[key] then units[key] = { name = name, side = side, men = {} }; order[#order + 1] = key end
    local u = units[key]
    u.men[#u.men + 1] = s
  end
  for _, key in ipairs(order) do
    local u = units[key]
    table.sort(u.men, function(a, b)
      if ROLE_ORDER[a.role] ~= ROLE_ORDER[b.role] then return ROLE_ORDER[a.role] < ROLE_ORDER[b.role] end
      return a.who < b.who
    end)
    local mine = BATTLE and BATTLE.mine
    local c, whose = "warning", "side not known"
    if u.side then
      if not mine then c, whose = "info", u.side
      elseif u.side == mine then c, whose = OWN, u.side .. " - yours"
      else c, whose = FOE, u.side .. " - the enemy" end
    end
    local n = 0
    for _, s in ipairs(u.men) do n = n + (tonumber(s.count) or 1) end
    L[#L + 1] = ""
    L[#L + 1] = col(c .. ",bold", u.name) .. col("dim", "   " .. whose .. ", " .. n .. " here")
    R[#R + 1] = row(u.name, n .. " here", whose, c, c)
    for _, s in ipairs(u.men) do
      local cnt = (tonumber(s.count) or 1) > 1 and (" x" .. s.count) or ""
      local note = ROLE_NOTE[s.role] and col("accent", "   " .. ROLE_NOTE[s.role]) or ""
      L[#L + 1] = "  " .. esc(s.who .. cnt) .. note
      R[#R + 1] = "> " .. row(s.who .. cnt, ROLE_NOTE[s.role])
    end
  end
  if not BATTLE then
    L[#L + 1] = ""
    L[#L + 1] = col("dim", "Whose they are is told once 'warstatus' has been read.")
    R[#R + 1] = "| " .. col("dim", "Whose they are is told once 'warstatus' has been read.")
  end
  scrye.setState(P .. "here", table.concat(L, "\n"))
  rput("here", R)
end

local function build_log()
  local L = {}
  if #NEWS > 0 then
    L[#L + 1] = col("accent,bold", "[Warfields]")
    for _, n in ipairs(NEWS) do L[#L + 1] = col("dim", n.at .. "  ") .. esc(n.text) end
    L[#L + 1] = ""
  end
  if LOG then
    L[#L + 1] = col("accent,bold", "War log: " .. LOG.name) .. col("dim", "   read at " .. LOG.at .. "; the numbers are minutes of the battle")
    for _, e in ipairs(LOG.lines) do L[#L + 1] = col("info", string.format("%4d", e.min)) .. "  " .. esc(e.text) end
  elseif #NEWS == 0 then
    L[#L + 1] = col("dim", "Nothing yet. 'warlog' (or the button above) reads the battle's log; news on the [Warfields] line collects here as it comes.")
  end
  scrye.setState(P .. "log", table.concat(L, "\n"))
end

local function build_honours()
  if RICH then
    local R = {}
    if HON then
      R[#R + 1] = "# The Order of the Unforgotten - read at " .. HON.at
      for _, p in ipairs(HON.pairs) do R[#R + 1] = row(p.k, "", p.v) end
      for _, n in ipairs(HON.notes) do R[#R + 1] = "| " .. esc(n) end
    else R[1] = row("Not read yet", "press Refresh, or type honours") end
    rput("honours", R)
  end
  if not HON then
    scrye.setState(P .. "honours", col("dim", "Not read yet - press Refresh (honours)."))
    return
  end
  local L = {}
  for _, p in ipairs(HON.pairs) do L[#L + 1] = esc(string.format("%-28s", p.k)) .. col("info,bold", p.v) end
  if #HON.notes > 0 then L[#L + 1] = "" end
  for _, n in ipairs(HON.notes) do L[#L + 1] = esc(n) end
  L[#L + 1] = ""
  L[#L + 1] = col("dim", "read at " .. HON.at)
  scrye.setState(P .. "honours", table.concat(L, "\n"))
end

local function build_all() build_battle(); build_map(); build_here(); build_log(); build_honours() end

-- ------------------------------------------------------------------ the frame
-- A box is: border, title, border, body..., border. ('warlog' adds a footer line and a
-- fourth border: that leftover border opens a box nothing follows, which the next real
-- box's first border simply starts over.)
local BOX = nil
local BOX_MAX = 200
local on_whole_map, carrying, briefed, board_read  -- the walker's, below

-- A briefing: "Fort Wagner, 18 July 1863 (Skirmish, Light)", its history, a paragraph for each
-- side ("The Union, under Brigadier General Truman Seymour." / the task / "Hard: ..."), how
-- fierce it is, and the sides in a table. UNSEEN: a briefing that says more, such as a battle
-- that turns on its commander; any paragraph beyond these is kept and shown as it stands.
local function read_briefing(body)
  local paras, cur = {}, nil
  for _, raw in ipairs(body) do
    local t = trim(raw)
    if t == "" then cur = nil
    elseif t:find("^Side%s+Players") then break
    else
      if not cur then cur = {}; paras[#paras + 1] = cur end
      cur[#cur + 1] = t
    end
  end
  local head = table.concat(paras[1] or {}, " ")
  local name = head:match("^(.-), .+%([^)]*%)$") or head:match("^(.-)%s*%([^)]*%)$")
  if not name then return nil end
  local b = { name = name, sides = {}, more = {} }
  for i = 2, #paras do
    local text = table.concat(paras[i], " ")
    local p = paras[i]
    if p[2] and p[1]:find("^.-, under ") and not p[1]:find("%.$") then p[2] = p[1] .. " " .. p[2]; table.remove(p, 1) end      -- a long name, wrapped
    local side, chief = p[1]:match("^(.-), under (.+)%.$")
    if side then
      local task, odds = {}, nil
      for j = 2, #paras[i] do
        local l = paras[i][j]
        if odds then odds = odds .. " " .. l
        elseif l:find("^%u%l+ ?%l*: ") then odds = l
        else task[#task + 1] = l end
      end
      b.sides[#b.sides + 1] = { name = side, chief = chief, task = table.concat(task, " "), odds = odds or "" }
    elseif #b.sides > 0 and not text:find("^The fighting here is ") then b.more[#b.more + 1] = text end
  end
  return #b.sides > 0 and b or nil
end

local function keep_briefing(b)
  local L = {}
  for _, x in ipairs(b.sides) do L[#L + 1] = table.concat({ "side", x.name, x.chief, x.task, x.odds }, "\t") end
  for _, x in ipairs(b.more) do L[#L + 1] = "more\t" .. x end
  scrye.store.set("brief." .. b.name, table.concat(L, "\n"))
end

local function box_done(box)
  local title = trim(box.title)
  local is_map = false
  for _, l in ipairs(box.body) do if l:find("Mark%s+Type%s+Unit") then is_map = true break end end
  if title == "Your battle" then
    local was = BATTLE and S(BATTLE.name) .. "/" .. S(BATTLE.mine)
    BATTLE = read_status(box.body)
    UNIT_SIDE = {}
    carrying(BATTLE.carry)
    -- the men in the camp are met before the first warstatus: only ANOTHER battle forgets them
    if was and was ~= S(BATTLE.name) .. "/" .. S(BATTLE.mine) then ARMY_MINE = {} end
    build_battle(); build_here()
  elseif title:find("^War log:") then
    LOG = read_log(title, box.body)
    build_log()
  elseif title == "Briefing" then
    local b = read_briefing(box.body)
    if b then keep_briefing(b); build_battle() end
    briefed(b)
  elseif title == "Battles being fought" then
    local n = 0
    for _, l in ipairs(box.body) do n = math.max(n, tonumber(l:match("^%s*(%d+)%.%s")) or 0) end
    board_read(n)
  elseif title == "The Order of the Unforgotten" then
    HON = read_honours(box.body)
    build_honours()
  elseif is_map then
    MAP = read_map(title, box.body)
    build_map()
    if not MAP.local_view then pcall(on_whole_map, MAP) end
  end
end

local function on_border()
  if not BOX or BOX.stage == 1 or os.time() - BOX.t > 5 then
    BOX = { stage = 1, title = nil, body = {}, t = os.time() }
  elseif BOX.stage == 2 then
    BOX.stage = 3
  else
    local box = BOX
    BOX = nil
    box_done(box)
  end
end

local function on_boxline(inner)
  if not BOX then return end
  if BOX.stage == 1 then
    BOX.title = S(inner)
    BOX.stage = 2
  elseif BOX.stage == 3 then
    if #BOX.body >= BOX_MAX then BOX = nil return end
    BOX.body[#BOX.body + 1] = rtrim(inner)
  else
    BOX = nil                       -- a second line where the title's border should be: not one of ours
  end
end

-- ------------------------------------------------------------------ the field
local function save_fields()
  local t = {}
  for num in pairs(FIELD) do t[#t + 1] = tostring(num) end
  table.sort(t)
  scrye.store.set("fields", table.concat(t, ","))
end

local function hold(on)
  if holding == on then return end
  holding = on
  scrye.emit("map.hold", scrye.json.encode({ on = on }))
end

local ENLISTED = nil          -- the ledger line has been read and the camp not yet: its men are yours
local arrived, room_changed, came_home   -- the walker's, below

local function on_room(t)
  local was = on_field
  ROOM = t
  local num = tonumber(t.num)
  local field = false
  if S(t.area) == "Warfields" and num then
    for _, to in pairs(type(t.exits) == "table" and t.exits or {}) do
      if tonumber(to) == num and not FIELD[num] then FIELD[num] = true; save_fields() end
    end
    field = FIELD[num] == true
  end
  -- the camp you are sent to on enlisting lists no exits: the ledger line says it is a field
  if ENLISTED and S(t.area) == "Warfields" and num and type(t.exits) == "table" and next(t.exits) == nil then
    if not FIELD[num] then FIELD[num] = true; save_fields() end
    field = true
  end
  on_field = field
  hold(field)
  if field ~= was then
    if not field then HERE.list = {} end
    build_battle()
    room_changed()
  end
  build_here()
end

local function on_contents(t)
  if not (ROOM and S(ROOM.area) == "Warfields") then return end
  if type(t.items) ~= "table" then return end
  -- A crowded room comes in pages, each marked "full": the first (or an unpaged list) starts
  -- the room afresh and the later ones add to it.
  if (tonumber(t.page) or 1) <= 1 then HERE.list = {} end
  local seen = {}
  for _, s in ipairs(HERE.list) do seen[s.name] = s end
  for _, it in ipairs(t.items) do
    if type(it) == "table" and S(it.type):lower() == "monster" then
      local s = soldier(it.name, tonumber(it.count) or 1)
      if s then
        s.name = S(it.name)
        if seen[s.name] then seen[s.name].count = seen[s.name].count + s.count     -- split over two pages
        else HERE.list[#HERE.list + 1] = s; seen[s.name] = s end
      end
    end
  end
  local came_in = ENLISTED and on_field
  if came_in then
    for _, s in ipairs(HERE.list) do
      local w = s.army or army_word(s.who)
      if w then ARMY_MINE[w] = true end
    end
    ENLISTED = nil
  end
  -- "entry" marks the listing you get on coming into a room; one after a death has none
  if tonumber(t.entry) == 1 and (tonumber(t.page) or 1) <= 1 then arrived() end
  if came_in then came_home() end
  build_here()
end

local scouted                 -- the walker's, below
local function on_news(text)
  text = trim(text)
  if text:find("^Your scouts ") then scouted(text) end
  if text == "" then return end
  NEWS[#NEWS + 1] = { at = clock(), text = text }
  while #NEWS > NEWS_MAX do table.remove(NEWS, 1) end
  build_log()
end

-- ------------------------------------------------------------------ the walker
-- Two modes, one walk. "walk": it goes to the enemy, stops, and the fighting is yours; when the
-- room is clear it goes on. "fight": it does the fighting as well, falls back under the HP
-- floor and rests. Both go to the nearest square an enemy unit is marked on, or to the square
-- or unit you clicked.
--
-- WHERE WE ARE. All field rooms share one number, so the place is worked out: a square of the
-- whole-field map is one room, or 2 x 2 of them (W.scale), which leaves four rooms the X may mean; each step and each
-- map after it, and the exits against the walls, strike some out. `POS` is the list still
-- standing, counted in rooms from the map's top left.
--
-- WHO IS HERE. Room.Contents is sent on coming into a room and NOT AGAIN on the field: in
-- Goran's fight at Fort Wagner three men died and three regiments marched in without a word of
-- it, and 'look' did not bring one either. So after a fight, after "... arrives from the north."
-- and now and then while enemies stand here, the walker sends 'look' and reads the list it
-- prints ("A Confederate infantryman of the 51st North Carolina [scratched] {3}.").
--
-- WHOM IT FIGHTS. Only a soldier known for the enemy's, and only by a word no other soldier in
-- the room answers to: his army's ("kill confederate", as Goran did it with his own infantrymen
-- beside him), or the last of his name.
local W = {}                  -- the walker's functions and settings (one table: Lua caps locals)
W.floor, W.resume = 50, 90    -- percent of HP: fall back under the one, go on at the other
W.now = 0                     -- seconds, from our own timer
W.FULL = nil                  -- the last WHOLE-field map
W.ground = {}                 -- "x,y" of a square -> its ground, kept from maps where no unit hid it
W.barred = {}                 -- "x,y,dir" of a room -> true: the way that was not there
W.trail = {}                  -- the steps that led here, for falling back
W.pending = {}                -- steps sent (yours or ours) and not yet seen to arrive
W.combat = { at = -99 }
W.prev = {}                   -- names listed in the room before this one: what follows you about
local POS = nil
local RUN = nil               -- { mode, goal, once, next, ... } while walking

local DIRS = { n = { 0, -1 }, s = { 0, 1 }, w = { -1, 0 }, e = { 1, 0 } }
local LONG = { north = "n", south = "s", west = "w", east = "e" }
local BACK = { n = "s", s = "n", w = "e", e = "w" }
local STEP_WAIT, SETTLE, MAP_AGE, MAP_WAIT, KILL_WAIT, SEEN_FOR, LOOK_EVERY = 4, 1, 15, 6, 4, 45, 12

-- Rooms to a side of one square. The map is made to fit the box: Fushimi and Fort Wagner, 10 squares
-- wide, are 20 rooms; Fredericksburg, 16 wide, is 16. So a narrow map is a halved one - a guess, which
-- the steps between two maps confirm or put right (W.gauge), and what they said is kept.
W.scale, W.votes, W.trip = 2, 0, nil
function W.square(p) return math.ceil(p.x / W.scale), math.ceil(p.y / W.scale) end
function W.key(x, y) return x .. "," .. y end

function W.glyph(cx, cy)
  local r = W.FULL and W.FULL.rows[cy]
  if not r or cx < 1 or cx > #r then return nil end
  return W.ground[W.key(cx, cy)] or r:sub(cx, cx)
end
function W.wall(cx, cy) local g = W.glyph(cx, cy) return g == nil or g == "=" end

local function walking() return RUN ~= nil end

local function walk_draw()
  local s
  if RUN then
    s = col(RUN.mode == "fight" and "warning,bold" or "success,bold", RUN.mode == "fight" and "Walking and fighting" or "Walking - you fight")
        .. col("dim", "   " .. S(RUN.status))
  else
    s = col("dim", "Not walking." .. (W.last and ("  " .. W.last) or ""))
  end
  s = s .. "\n" .. col("dim", W.floor > 0 and ("Falls back under " .. W.floor .. "% HP, goes on at " .. W.resume .. "%  (wf hp)")
      or "No HP floor  (wf hp)")
  if s ~= W.drawn then W.drawn = s; scrye.setState(P .. "walk", s) end
end

local function walk_stop(why, alert)
  if not RUN then return end
  RUN = nil
  W.last = why and ("Stopped: " .. why .. ".") or nil
  if why then say("walk stopped - " .. why) end
  if alert then scrye.notify("Warfields: walk stopped - " .. S(why)) end
  walk_draw()
end

local function status(s) if RUN then RUN.status = s; walk_draw() end end

-- said once for as long as it stays the same news
local function tell(what) if RUN and RUN.told ~= what then RUN.told = what; say(what) end end

-- ---- where we are
local function on_vitals(t)
  W.hp, W.maxhp = tonumber(t.hp) or W.hp, tonumber(t.maxhp) or W.maxhp
end
local function hp_pct()
  if not W.hp or not W.maxhp or W.maxhp <= 0 then return nil end
  return W.hp * 100 / W.maxhp
end

function W.exits()
  local ex = ROOM and type(ROOM.exits) == "table" and ROOM.exits or {}
  if next(ex) == nil then return nil end           -- the camp lists none and has four: unknown
  return ex
end

-- Strike out the rooms whose walls do not fit the exits.
function W.refine()
  local ex = W.exits()
  if not POS or #POS < 2 or not ex then return end
  local keep = {}
  for _, p in ipairs(POS) do
    local cx, cy = W.square(p)
    local fits = true
    for d, v in pairs(DIRS) do
      local nx, ny = W.square({ x = p.x + v[1], y = p.y + v[2] })
      if nx == cx and ny == cy then fits = fits and ex[d] ~= nil          -- the same square: open
      elseif W.wall(nx, ny) or W.glyph(nx, ny) == nil then fits = fits and ex[d] == nil end
    end
    if fits then keep[#keep + 1] = p end
  end
  if #keep > 0 then POS = keep end
end

-- the rooms we may be in lie in different squares: a map now tells which it is
function W.torn()
  if #POS < 2 then return false end
  local cx, cy = W.square(POS[1])
  for _, p in ipairs(POS) do
    local x, y = W.square(p)
    if x ~= cx or y ~= cy then return true end
  end
  return false
end

-- ---- the room you came in by, the one to leave from. Its place is known by the steps taken
-- since (W.off); once a map has placed us it is a place on the map, and outlives a wimpy, a
-- disconnect and a restart. W.home = { name = the battle, at = the rooms it may be }
function W.keep_home(home)
  W.home = home
  if home then home.scale = home.scale or W.scale end
  local sq = nil
  if home and W.FULL and home.name == W.FULL.name then
    for i, p in ipairs(home.at) do
      local cx, cy = W.square(p)
      if i == 1 then sq = { cx, cy } elseif cx ~= sq[1] or cy ~= sq[2] then sq = nil break end
    end
  end
  HOME_SQUARE = sq
  local L = {}
  for _, p in ipairs(home and home.at or {}) do L[#L + 1] = p.x .. "," .. p.y end
  local text = home and (home.scale .. ":" .. table.concat(L, ";") .. "|" .. home.name) or ""
  if text ~= W.home_saved then W.home_saved = text; scrye.store.set("home", text) end
end
function W.place_home()
  if not (W.off and POS and W.FULL) then return end
  if W.home and W.home.name == W.FULL.name and #W.home.at <= #POS then return end        -- no better than what we have
  local at = {}
  for _, p in ipairs(POS) do at[#at + 1] = { x = p.x - W.off.x, y = p.y - W.off.y } end
  W.keep_home({ name = W.FULL.name, at = at })
end
-- A colour is planted in one room only, "In the Union camp at Falmouth": next door the game says
-- "Plant it in your own army's camp". So the name of the room you were sent to is kept as well.
function W.keep_camp(name)
  W.camp = S(name) ~= "" and name or nil
  scrye.store.set("camp", S(name))
end
function W.in_camp()
  local name = ROOM and S(ROOM.name) or ""
  if not name:find(" camp") then return false end
  return name == W.camp or ARMY_MINE[name:match("^In the (.-) camp") or ""] == true
end
function W.is_home(p)
  for _, h in ipairs(W.home_rooms()) do if h.x == p.x and h.y == p.y then return true end end
  return false
end
-- the rooms the camp may be: where it is known to be, less those that were not it, then round about
function W.camp_rooms(g)
  local home, out = W.home_rooms(), {}
  for _, p in ipairs(home) do out[W.key(p.x, p.y)] = not g.no[W.key(p.x, p.y)] or nil end
  if next(out) then return out end
  for _, p in ipairs(home) do
    for dx = -3, 3 do for dy = -3, 3 do
      local k = W.key(p.x + dx, p.y + dy)
      if not g.no[k] and not W.wall(W.square({ x = p.x + dx, y = p.y + dy })) then out[k] = true end
    end end
  end
  return out
end
-- The steps since then say it to the room even while the map leaves two or four possible.
function W.home_rooms()
  if W.off then return { { x = POS[1].x - W.off.x, y = POS[1].y - W.off.y } } end
  return W.home and W.home.name == W.FULL.name and W.home.at or {}
end
came_home = function()
  W.colour, W.before, W.decided, W.leave, W.foe_word = nil, nil, nil, nil, nil
  W.keep_home(nil)
  W.keep_camp(ROOM and ROOM.name)
  W.off, W.fallen = { x = 0, y = 0 }, nil
end

-- could `rooms` steps along one axis have moved the X by `squares`, at k rooms to a square?
function W.fits(rooms, squares, k)
  for o = 0, k - 1 do if (o + rooms) // k == squares then return true end end
  return false
end
function W.set_scale(k)
  W.scale, W.votes, W.barred, POS = k, 0, {}, nil
  if W.home and W.home.scale ~= k then W.keep_home(nil) end
  if RUN then RUN.seen, RUN.swept, RUN.heads, RUN.far, RUN.about = {}, {}, {}, nil, nil end
end
-- the steps since the last map against how far the X went: twice the same objection, and it is so
function W.gauge(m)
  local t = W.trip
  W.trip = { x = 0, y = 0, cx = m.x, cy = m.y }
  if not t then return end
  local sx, sy = m.x - t.cx, m.y - t.cy
  if W.fits(t.x, sx, W.scale) and W.fits(t.y, sy, W.scale) then
    if math.abs(t.x) + math.abs(t.y) >= 2 then W.votes = 0 end
    return
  end
  local other = 3 - W.scale
  -- neither: steps were miscounted, and with them the way back
  if not (W.fits(t.x, sx, other) and W.fits(t.y, sy, other)) then W.off = nil return end
  -- a map that came a step late is no objection
  if other == 2 and math.max(math.abs(t.x - sx), math.abs(t.y - sy)) < 2 then return end
  if other == 1 and math.max(math.abs(sx), math.abs(sy)) < 2 then return end
  W.votes = W.votes + 1
  if W.votes >= 2 then
    W.set_scale(other)
    scrye.store.set("scale." .. S(m.name), other)
  end
end

on_whole_map = function(m)
  if not m.x then return end
  if not W.FULL or W.FULL.name ~= m.name or #W.FULL.rows ~= #m.rows then
    W.ground, W.barred, W.trip, POS = {}, {}, nil, nil
    W.set_scale(tonumber(scrye.store.get("scale." .. S(m.name))) or (#S(m.rows[1]) > 10 and 1 or 2))
  end
  W.FULL = m
  W.gauge(m)
  local marks = {}
  for _, u in ipairs(m.units) do marks[u.mark] = true end
  for cy, r in ipairs(m.rows) do
    for cx = 1, #r do
      local ch = r:sub(cx, cx)
      if not marks[ch] and ch ~= "X" then W.ground[W.key(cx, cy)] = ch end
    end
  end
  local keep = {}
  for _, p in ipairs(POS or {}) do
    local cx, cy = W.square(p)
    if cx == m.x and cy == m.y then keep[#keep + 1] = p end
  end
  if #keep == 0 then
    for dx = 0, W.scale - 1 do for dy = 0, W.scale - 1 do keep[#keep + 1] = { x = W.scale * m.x - dx, y = W.scale * m.y - dy } end end
  end
  POS = keep
  W.refine()
  W.keep_home(W.home)
  W.place_home()
  build_map()
  W.map_at, W.asked = W.now, nil
  if RUN then RUN.map_tries = 0 end
end

function W.ask_status()
  W.hush, W.borders, W.hush_to = W.now, 0, 3
  scrye.send("warstatus")
end
local function ask_map()
  W.asked = W.now
  W.hush, W.borders, W.hush_to = W.now, 0, 3
  scrye.send("warmap")
end

-- ---- the briefings: one battle's, or in the Hall of Gates every one's in turn
function W.in_hall() return ROOM ~= nil and S(ROOM.name) == "The Hall of Gates" end
function W.ask_brief(cmd)
  W.brief.at = W.now
  W.hush, W.borders, W.hush_to = W.now, 0, 4            -- these two have a footer in the frame
  scrye.send(cmd)
end
local function ask_objectives()
  if W.brief then say("still reading the briefings") return end
  if W.in_hall() then
    W.brief = { all = true, got = 0 }
    say("reading every battle's briefing - half a minute, off your screen")
    return W.ask_brief("battles")
  end
  if not (BATTLE and BATTLE.name) then say("no battle read yet: 'warstatus' on a field, or do this in the Hall of Gates for all of them") return end
  W.brief = { name = BATTLE.name, got = 0 }
  W.ask_brief("battles " .. BATTLE.name:lower())
end
function W.brief_over(why)
  local b = W.brief
  W.brief = nil                                        -- (the frame's footer is still to come, and hidden)
  if b.got == 0 then W.hush = nil end
  if b.all then say("briefings read: " .. b.got .. (why and (" - " .. why) or ""))
  elseif b.got > 0 then say("the objectives are on the Battle tab")
  else say("the game gives no briefing here - press Objectives in the Hall of Gates, which reads every battle's") end
end
board_read = function(n)
  local b = W.brief
  if b and b.all and not b.last then b.last, b.next = n, 1; b.go = W.now + 0.5 end
end
briefed = function(got)
  local b = W.brief
  if not b then return end
  if got then b.got = b.got + 1 end
  if not b.all then return W.brief_over() end
  b.next = b.next + 1
  b.go = W.now + 0.5
end
function W.brief_tick()
  local b = W.brief
  if not b then return end
  if b.go then
    if W.now < b.go then return end
    b.go = nil
    if b.next > b.last then return W.brief_over() end
    if not W.in_hall() then return W.brief_over("you left the hall") end
    return W.ask_brief("battles " .. b.next)
  end
  if W.now - b.at >= 5 then W.brief_over(b.all and "the game stopped answering" or nil) end
end

-- the lines of the map WE asked for, and of no other box
local function hides(line)
  if not W.hush then return false end
  if W.now - W.hush > MAP_WAIT then W.hush = nil; return false end
  line = S(line)
  if line:find("^%+=[%-=]+%+") or line:find("^|.*|%s*$") then
    if line:find("^%+=") then
      W.borders = (W.borders or 0) + 1
      if W.borders >= (W.hush_to or 3) then W.borders, W.hush = nil, nil end
    end
    return true
  end
  return false
end

function W.moved(d)
  local v = DIRS[d]
  if W.trip then W.trip.x, W.trip.y = W.trip.x + v[1], W.trip.y + v[2] end
  for _, p in ipairs(POS or {}) do p.x, p.y = p.x + v[1], p.y + v[2] end
  if W.off then W.off.x, W.off.y = W.off.x + v[1], W.off.y + v[2] end
  if RUN and RUN.backing then RUN.backing = nil; table.remove(W.trail)      -- a step back is not a new one
  else
    W.trail[#W.trail + 1] = d
    if #W.trail > 60 then table.remove(W.trail, 1) end
  end
end

-- a room has been come into: by the oldest step still under way, or by something else
arrived = function()
  while W.pending[1] and W.now - W.pending[1].at > STEP_WAIT do table.remove(W.pending, 1) end
  local step = table.remove(W.pending, 1)
  if step then W.moved(step.dir) else POS, W.lost_off, W.off, W.trip = nil, W.off, nil, nil end      -- carried off: the next map tells where to
  if MAP then MAP.walked = MAP.walked + 1; build_map() end
  W.prev, W.names = W.names or {}, {}
  for _, s in ipairs(HERE.list) do W.names[s.name] = true end
  W.stale, W.listed_at, W.look = false, W.now, nil       -- the listing that came with it is of now
  if RUN then
    RUN.sent, RUN.fails, RUN.next, RUN.kill, RUN.shy = nil, 0, W.now + SETTLE, nil, nil
    RUN.dud, RUN.looks, RUN.look_at, RUN.about = {}, 0, nil, nil
  end
end

-- "The Confederate line bars the way north."
local function refused(d)
  d = LONG[S(d):lower()] or S(d):lower()
  for i, p in ipairs(W.pending) do if p.dir == d then table.remove(W.pending, i) break end end
  W.stale = true
  if RUN and RUN.sent and RUN.sent.dir == d then
    RUN.sent, RUN.backing = nil, nil
    RUN.fails = (RUN.fails or 0) + 1
    RUN.next = W.now + SETTLE
    if RUN.fails >= 8 then walk_stop("their line bars the way " .. d, true) end
  end
end

-- "You cannot go east.": the step was not taken, yours or ours
function W.no_way(d)
  d = LONG[S(d):lower()] or S(d):lower()
  for i, p in ipairs(W.pending) do if p.dir == d then table.remove(W.pending, i) break end end
  if RUN and RUN.sent and RUN.sent.dir == d then
    RUN.sent, RUN.backing = nil, nil
    RUN.fails = (RUN.fails or 0) + 1
    RUN.next = W.now + SETTLE
    W.map_at = nil
    if POS and #POS == 1 then W.barred[W.key(POS[1].x, POS[1].y) .. "," .. d] = true end
    if RUN.fails >= 8 then walk_stop("cannot get on, last try " .. d, true) end
  end
end

-- ---- the list 'look' prints, yours or ours: after the exits, a name to a line (a long one
-- wrapped), each ending in a full stop, up to the prompt
function W.read_list(line)
  if line:find("^%s+There (.-) obvious exits?:") then W.look = { names = {}, buf = "" } return end
  local k = W.look
  if not k then return end
  if line:find("^%s") and k.buf == "" and #k.names == 0 and not line:find("^%s*$") then return end     -- more exits
  if line:find("^>") or line:find("^%s*$") then
    W.look = nil
    if not on_field then return end
    HERE.list = {}
    for _, n in ipairs(k.names) do
      local count = 1
      n = n:gsub("%s*{(%d+)}$", function(c) count = tonumber(c) return "" end):gsub("%s*%[[^%]]*%]$", "")
      local s = soldier(n, count)
      if s then s.name = n; HERE.list[#HERE.list + 1] = s end
    end
    W.stale, W.listed_at = false, W.now
    if RUN then RUN.look_at, RUN.looks = nil, 0 end
    build_here()
    return
  end
  k.buf = k.buf == "" and line or (k.buf .. " " .. trim(line))
  if k.buf:find("%.%s*$") and not k.buf:find(" %u%.%s*$") then             -- "George C." is not an end
    k.names[#k.names + 1] = trim(k.buf):gsub("%.$", "")
    k.buf = ""
  end
end
local function read_line(line) W.read_list(S(line)); W.join(S(line)) end
local function marched() if on_field then W.stale = true end end

-- on or off the field: nothing known of the place holds any more
room_changed = function()
  W.off, W.lost_off, W.scout, W.los, W.part = nil, nil, nil, nil, nil
  W.trip = nil
  POS, W.pending, W.trail, W.map_at, W.asked, W.hush, W.borders = nil, {}, {}, nil, nil, nil, nil
  W.prev, W.names, W.stale, W.look, W.listed_at = {}, {}, false, nil, nil
  if not on_field and RUN then walk_stop("you are off the field") end
end

-- Room.Contents is silent when it would repeat itself; the room's map is not.
local function room_drawn(json)
  W.drawn_at = W.now
  local ok, t = pcall(scrye.json.decode, json)
  if ok and type(t) == "table" and type(t.rows) == "table" then W.los = t.rows end
end

local function on_command(text)
  local d = trim(text):lower()
  d = LONG[d] or d
  if d == "plant colour" then W.planting = W.now end
  if DIRS[d] and on_field then W.pending[#W.pending + 1] = { dir = d, at = W.now } end
end

local function on_wimpy(d)
  d = S(d):lower()
  d = LONG[d] or d
  if DIRS[d] then
    W.trail[#W.trail + 1] = d                                    -- so the way back starts here
    if W.lost_off then W.off, W.lost_off = { x = W.lost_off.x + DIRS[d][1], y = W.lost_off.y + DIRS[d][2] }, nil end
  end
  if RUN then walk_stop("your wimpy took you " .. d .. " - 'wf " .. RUN.mode .. "' to go on", true) end
end

-- ---- who is here
local function on_combat(t)
  if S(t.attacker) == "" and S(W.combat.who) ~= "" then       -- a fight has ended: who is left?
    W.stale = true
    if RUN then RUN.kill, RUN.next = nil, W.now + SETTLE end
  end
  W.combat.who = S(t.attacker)
  W.combat.at = W.now
  -- whoever attacks us is the enemy's, and so is all his army - unless his army is known for ours
  if on_field and S(t.target) == "you" then
    local s = soldier(t.attacker, 1)
    local w = s and army_word(s.who)
    if w and ARMY_MINE[w] == nil and army_side(w) == nil then ARMY_MINE[w] = false; build_here() end
  end
end
local function fighting() return S(W.combat.who) ~= "" and W.now - W.combat.at < 10 end

-- the words a soldier answers to, best first
function W.words(who)
  local out = {}
  local army = army_word(who)
  if army and army:find("^%a+$") then out[1] = army:lower() end
  out[#out + 1] = S(who):lower():match("(%a+)%s*$")
  if not army and W.foe_word then out[#out + 1] = W.foe_word end         -- an officer answers to his army's too
  return out
end

function W.present()
  local foes, others, strange = {}, {}, {}
  for _, s in ipairs(HERE.list) do
    local side = side_of(s.who, s.unit, s.army)
    if side and BATTLE and BATTLE.mine and side ~= BATTLE.mine then
      foes[#foes + 1] = s
      local w = army_word(s.who)
      if w and w:find("^%a+$") then W.foe_word = w:lower() end
    else
      others[#others + 1] = s
      if not side and not W.prev[s.name] then strange[#strange + 1] = s end      -- not one that follows you
    end
  end
  return foes, others, strange
end

local function names(list)
  local t = {}
  for _, s in ipairs(list) do t[#t + 1] = s.who .. ((tonumber(s.count) or 1) > 1 and (" x" .. s.count) or "") end
  return table.concat(t, ", ")
end

-- The first word that only enemies here answer to, and that has not failed in this room; when
-- there is none, one they share. The game itself lets nobody strike his own side ("you cannot
-- strike them", help warfields), so the worst a shared word does is fail.
function W.target(foes, others)
  local taken = {}
  for _, s in ipairs(others) do
    for w in s.who:lower():gmatch("%a+") do taken[w] = true end
  end
  for _, shared in ipairs({ false, true }) do
    for _, s in ipairs(foes) do
      for _, w in ipairs(W.words(s.who)) do
        if (shared or not taken[w]) and not RUN.dud[w] then return w end
      end
    end
  end
end

local function not_here(w)
  if not RUN or not RUN.kill or RUN.kill.word ~= S(w):lower() then return end
  RUN.dud[RUN.kill.word], RUN.kill = true, nil
  W.stale = true
  RUN.next = W.now + SETTLE
end

-- ---- the way there
-- Rivers may be waded or not (no capture says), so a way round is tried first; a square with
-- an enemy unit is gone round too, unless it is where we are going.
function W.cost(cx, cy, enemy)
  local g = W.glyph(cx, cy)
  if g == nil or g == "=" then return nil end
  return (g == "~" and 30 or 1) + (enemy[W.key(cx, cy)] and 8 or 0)
end

-- the first step of the cheapest way from `from` to any of `goals` ("x,y" of rooms -> true)
function W.route(from, goals, enemy)
  local dist, first, open, done = {}, {}, {}, {}
  local k0 = W.key(from.x, from.y)
  dist[k0] = 0
  open[1] = { x = from.x, y = from.y, k = k0, d = 0 }
  while #open > 0 do
    local bi = 1
    for i = 2, #open do if open[i].d < open[bi].d then bi = i end end
    local c = open[bi]
    open[bi] = open[#open]; open[#open] = nil
    if not done[c.k] then
      done[c.k] = true
      if goals[c.k] then return first[c.k] or "here", c.d end
      for _, d in ipairs({ "n", "e", "s", "w" }) do
        local x, y = c.x + DIRS[d][1], c.y + DIRS[d][2]
        local cx, cy = W.square({ x = x, y = y })
        local cost = not W.barred[c.k .. "," .. d] and W.cost(cx, cy, enemy)
        local k = W.key(x, y)
        if cost and not done[k] and (not dist[k] or c.d + cost < dist[k]) then
          dist[k] = c.d + cost
          first[k] = first[c.k] or d
          open[#open + 1] = { x = x, y = y, k = k, d = dist[k] }
        end
      end
    end
  end
  return nil
end

function W.rooms_of(cx, cy, into)
  local k = W.scale
  for dx = 0, k - 1 do for dy = 0, k - 1 do into[W.key(k * cx - dx, k * cy - dy)] = true end end
end

-- The squares enemy units stand on; one whose letter is nowhere on the map is under the X,
-- or under one of your own side's units.
function W.enemy_squares(name)
  local m, out, listed, hidden = W.FULL, {}, 0, false
  for _, u in ipairs(m.units) do
    if u.mark:find("%l") and (not name or u.name == name) then
      listed = listed + 1
      local found = false
      for cy, r in ipairs(m.rows) do
        local cx = r:find(u.mark, 1, true)
        if cx then out[W.key(cx, cy)] = { cx, cy }; found = true end
      end
      if not found then out[W.key(m.x, m.y)] = { m.x, m.y }; hidden = true end
    end
  end
  return out, listed, hidden
end

-- What the room's line of sight shows (Room.Map: "#-O-m-@-O-O", two characters a room): an
-- empty room is looked into from here, one with somebody in it is worth a visit.
function W.look_about()
  local at_y, at_x
  for y, r in ipairs(W.los or {}) do local x = r:find("@", 1, true) if x then at_y, at_x = y, x end end
  if not at_y or not POS then return end
  -- A room in sight is no wall: that alone often tells which of the rooms we may be in this is.
  local fit = {}
  for _, p in ipairs(POS) do
    local ok = true
    for y, r in ipairs(W.los) do
      if (y - at_y) % 2 == 0 then
        for x = 1 + (at_x - 1) % 2, #r, 2 do
          local ch = r:sub(x, x)
          if (ch == "O" or ch == "m") and W.wall(W.square({ x = p.x + (x - at_x) // 2, y = p.y + (y - at_y) // 2 })) then ok = false end
        end
      end
    end
    if ok then fit[#fit + 1] = p end
  end
  if #fit > 0 then POS = fit end
  for y, r in ipairs(W.los) do
    if (y - at_y) % 2 == 0 then
      for x = 1 + (at_x - 1) % 2, #r, 2 do
        local ch = r:sub(x, x)
        local k = W.key(POS[1].x + (x - at_x) // 2, POS[1].y + (y - at_y) // 2)
        if ch == "O" then RUN.seen[k], RUN.swept[k], RUN.heads[k] = W.now, W.now, nil
        elseif ch == "m" then
          -- not where one of your own units stands, whichever of the rooms we may be in this is
          local own = false
          for _, p in ipairs(POS) do
            local cx, cy = W.square({ x = p.x + (x - at_x) // 2, y = p.y + (y - at_y) // 2 })
            local mark = (W.FULL.rows[cy] or ""):sub(cx, cx)
            if mark ~= "X" and mark:find("%u") then own = true end
          end
          if not own then RUN.heads[k] = W.now end
        end
      end
    end
  end
end

-- "The nearest is the Charleston Battalion, about 9 rooms to the east."
local COMPASS = { north = { 0, -1 }, south = { 0, 1 }, east = { 1, 0 }, west = { -1, 0 },
                  ["north-east"] = { 0.5, -0.5 }, ["north-west"] = { -0.5, -0.5 },
                  ["south-east"] = { 0.5, 0.5 }, ["south-west"] = { -0.5, 0.5 } }
scouted = function(text)
  local n, way = text:match("about (%d+) rooms? to the ([%a%-]+)")
  local v = COMPASS[S(way):lower()]
  if text:find("close by", 1, true) then n, v = 0, { 0, 0 } end
  if not v or not POS then return end
  W.scout = { x = POS[1].x + tonumber(n) * v[1], y = POS[1].y + tonumber(n) * v[2], at = W.now }
end

-- ground not looked at since `since`: whole squares nobody has seen a room of first, then the rest
function W.unswept(since, near)
  local squares, rooms = {}, {}
  for cy, r in ipairs(W.FULL.rows) do
    for cx = 1, #r do
      local g = W.glyph(cx, cy)
      if g ~= "=" and g ~= "~" and (not near or (math.abs((cx - 0.5) * W.scale + 0.5 - near.x) <= 4 and math.abs((cy - 0.5) * W.scale + 0.5 - near.y) <= 4)) then
        local mine, any = {}, false
        W.rooms_of(cx, cy, mine)
        for k in pairs(mine) do
          if RUN.swept[k] and RUN.swept[k] >= since then any = true else rooms[k] = true end
        end
        if not any then for k in pairs(mine) do squares[k] = true end end
      end
    end
  end
  return next(squares) and not RUN.every_room and squares or rooms
end

-- Where the enemy comes from: the camp ("*") farthest from the room you came in by, or from here
-- when that is not known; on a field that marks no other camp, its farthest square.
function W.far_side()
  local from = W.home_rooms()[1] or POS[1]
  local fx, fy = W.square(from)
  local best, best_d, best_camp = nil, 0, false
  for cy, r in ipairs(W.FULL.rows) do
    for cx = 1, #r do
      if not W.wall(cx, cy) then
        local d, camp = math.abs(cx - fx) + math.abs(cy - fy), W.glyph(cx, cy) == "*"
        if d > 2 and ((camp and not best_camp) or (camp == best_camp and d > best_d)) then best, best_d, best_camp = { cx, cy }, d, camp end
      end
    end
  end
  return best
end

function W.by_own(k)
  local x, y = k:match("^(-?%d+),(-?%d+)$")
  local cx, cy = W.square({ x = tonumber(x), y = tonumber(y) })
  for dy = -1, 1 do
    local r = W.FULL.rows[cy + dy] or ""
    for dx = math.max(-1, 1 - cx), 1 do
      local ch = r:sub(cx + dx, cx + dx)
      if ch ~= "X" and ch:find("%u") then return true end
    end
  end
  return false
end

local LOOKING = "looking for them"
-- the rooms to make for, whether anything is marked, and what we are doing
function W.goals()
  local g = RUN.goal
  local rooms = {}
  if g and g.camp then
    return W.camp_rooms(g), true, g.colour and "carrying the colour to your camp" or "on the way to your camp"
  end
  if g and g.cx then W.rooms_of(g.cx, g.cy, rooms); return rooms, true, "on the way" end
  local squares, listed, hidden = W.enemy_squares(g and g.unit)
  for _, c in pairs(squares) do W.rooms_of(c[1], c[2], rooms) end
  if hidden then
    for cy, r in ipairs(W.FULL.rows) do
      for cx = 1, #r do
        if r:sub(cx, cx):find("%u") and r:sub(cx, cx) ~= "X" then W.rooms_of(cx, cy, rooms) end
      end
    end
  end
  if not (g and g.unit) then
    for k, t in pairs(RUN.heads) do
      -- your own units move about: next to where one was, men in sight are likely its, while the map marks an enemy
      if W.now - t < SEEN_FOR and not (listed > 0 and W.by_own(k)) then rooms[k] = true end
    end
  end
  for k in pairs(rooms) do
    if RUN.seen[k] and W.now - RUN.seen[k] < SEEN_FOR then rooms[k] = nil end      -- looked in there just now
  end
  if next(rooms) or (g and g.unit) then return rooms, listed > 0, g and ("on the way to " .. g.unit) or "on the way to the enemy" end
  if listed > 0 and W.now - W.map_at >= 2 and W.now - (RUN.reread or -99) >= 10 then RUN.reread = W.now return nil end    -- marked, and seen not to be there: have they moved?
  -- nothing marked: scattered men and units out of sight are not
  if W.scout and W.now - W.scout.at < 240 then
    rooms = W.unswept(W.scout.at, W.scout)
    if next(rooms) then return rooms, true, "looking where the scouts say" end
  end
  if RUN.far == nil then RUN.far = W.far_side() or false end
  if RUN.far then
    rooms = {}
    W.rooms_of(RUN.far[1], RUN.far[2], rooms)
    for k in pairs(rooms) do if RUN.swept[k] then rooms = {} break end end
    if next(rooms) then return rooms, true, "no enemy in sight yet - making for their camp" end
    RUN.far = false
  end
  return W.unswept(W.now - 300), true, LOOKING
end

local function send_step(d, back)
  RUN.sent = { dir = d, at = W.now }
  RUN.backing = back
  if not scrye.onCommand then on_command(d) end
  scrye.send(d)
end

local function reached(what)
  if RUN.once then walk_stop(what)
  else tell(what); RUN.goal = nil end
end

function W.leave_colour(g, why)
  W.leave, RUN.goal = S(W.colour):lower(), g.back
  scrye.notify("Warfields: the colour was not planted")
  say("the colour was not planted (" .. why .. ") - that one I leave to you")
end
function W.plant_here(g)
  if g.unsure then                                       -- no answer to the last try: do you still carry it?
    g.unsure = nil
    RUN.next = W.now + 3
    return W.ask_status()
  end
  g.tries = (g.tries or 0) + 1
  if g.tries > 3 then return W.leave_colour(g, "three tries") end
  if g.tries > 1 and #(W.present()) > 0 and not g.fight then g.fight = true return end      -- not with them about, perhaps
  tell("planting the colour of " .. S(W.colour))
  g.unsure, W.planting = true, W.now
  RUN.next = W.now + 3
  scrye.send("plant colour")
end
function W.planted()
  if not W.planting or W.now - W.planting > 6 then return end          -- another player's
  W.planting, W.fallen = nil, nil
  -- so this is the camp, wherever it was thought to be
  if POS and #POS == 1 and W.FULL and not W.is_home(POS[1]) then
    W.off = { x = 0, y = 0 }
    W.keep_home({ name = W.FULL.name, at = { { x = POS[1].x, y = POS[1].y } } })
  end
  if W.colour then say("the colour of " .. W.colour .. " is planted") end
  W.colour, W.before = nil, nil
  if RUN then RUN.next = W.now + 1; W.ask_status() end
end
function W.not_camp()
  local g = RUN and RUN.goal
  W.planting = nil
  if not (g and g.colour and g.unsure and POS) then return end
  g.unsure, g.tries, g.wrong = nil, g.tries - 1, (g.wrong or 0) + 1
  g.no = g.no or {}
  g.no[W.key(POS[1].x, POS[1].y)] = true
  RUN.next = W.now + SETTLE
  if g.wrong >= 6 or W.in_camp() then W.leave_colour(g, "the game does not take it there") end
end

local function walk_on()
  W.refine()
  W.place_home()
  if not POS or not W.map_at or W.now - W.map_at >= (RUN.blind and MAP_AGE / 3 or MAP_AGE) or W.torn() then
    if W.asked and W.now - W.asked < MAP_WAIT then return end
    if W.asked then
      RUN.map_tries = (RUN.map_tries or 0) + 1
      if RUN.map_tries >= 3 then return walk_stop("'warmap' does not answer", true) end
    end
    status("reading the map")
    return ask_map()
  end
  local g = RUN.goal
  local cx, cy = W.square(POS[1])
  if g and g.camp then
    local home, k = W.home_rooms(), W.key(POS[1].x, POS[1].y)
    g.no = g.no or {}
    if g.colour and (W.in_camp() or (W.is_home(POS[1]) and not g.no[k])) then return W.plant_here(g) end
    if #home == 0 then return walk_stop("the room you came in by is not known for this battle") end
    if W.is_home(POS[1]) and (not W.camp or not ROOM or ROOM.name == W.camp) then
      walk_stop(#home == 1 and "you are back in the room you came in by" or "the room you came in by is this one or one beside it")
      if W.colour then say("'plant colour' plants the colour of " .. W.colour .. " here") end
      if W.decided then return say("the battle is decided: 'muster' leaves, and costs nothing") end
      return say("'muster' leaves from here, if nothing is fighting you. Before the battle is decided that strikes you from its rolls.")
    end
    if W.camp_rooms(g)[k] then g.no[k], g.missed = true, (g.missed or 0) + 1 end          -- where it should be, and is not
    if (g.missed or 0) >= 16 or not next(W.camp_rooms(g)) then
      if not g.colour then return walk_stop("your camp is not where I had it", true) end
      return W.leave_colour(g, "your camp is not where I had it")
    end
  end
  if g and g.cx and cx == g.cx and cy == g.cy then return reached("you are there") end
  local room = W.key(POS[1].x, POS[1].y)
  if RUN.about ~= room then
    W.look_about()
    room = W.key(POS[1].x, POS[1].y)
    cx, cy = W.square(POS[1])
    RUN.about = room
  end
  if not (g and g.camp and #(W.present()) > 0) then
    RUN.seen[room], RUN.swept[room], RUN.heads[room] = W.now, W.now, nil      -- no enemy here, or we would not be walking
  end
  local rooms, any, doing = W.goals()
  if not rooms then W.map_at = nil; return ask_map() end
  RUN.blind = RUN.far and true or nil                    -- on the way to nobody we can see: look at the map oftener
  if g and g.unit and not any then return reached(g.unit .. " is no longer on the map") end
  if next(rooms) == nil then return status("nobody found - waiting") end
  local enemy = W.enemy_squares()
  if not (g and g.camp) and enemy[W.key(cx, cy)] and RUN.empty ~= room and W.now - W.map_at >= 1 then       -- marked here, and not here
    RUN.empty = room
    W.map_at = nil
    return ask_map()
  end
  local ex = W.exits()
  local turns = 0
  for _ = 1, 8 do
    local d = W.route(POS[1], rooms, enemy)
    if not d or d == "here" then
      turns = turns + 1
      if turns < #POS then table.insert(POS, table.remove(POS, 1))       -- from another of the rooms this may be?
      else
        if g then return reached("no way found to it") end
        if doing == LOOKING and not RUN.every_room then
          RUN.every_room = true                            -- the squares left are out of reach: now every room that is not
          return
        end
        if doing == LOOKING then
          RUN.every_room = nil
          RUN.swept, RUN.next = {}, W.now + 10             -- what is left cannot be reached: begin again
          return status("nobody found - waiting")
        end
        for k in pairs(rooms) do RUN.seen[k], RUN.swept[k] = W.now, W.now end      -- no way there: look elsewhere
        return
      end
    elseif ex and ex[d] == nil then
      -- the map says there is a way and the room says not: another of the rooms, or barred
      if #POS > 1 then table.remove(POS, 1)
      else W.barred[W.key(POS[1].x, POS[1].y) .. "," .. d] = true end
    else
      status(doing)
      return send_step(d)
    end
  end
end

local function step_failed()
  local d = RUN.sent.dir
  RUN.sent, RUN.backing, W.pending = nil, nil, {}
  RUN.fails = (RUN.fails or 0) + 1
  RUN.next = W.now + SETTLE
  local g = RUN.goal
  if g and g.colour and RUN.fails >= 2 and (#(W.present()) > 0 or fighting()) then      -- they do not let it by
    RUN.fails, g.fight = 0, true
    return tell("cannot get past them with the colour - fighting here first")
  end
  if RUN.fails >= 4 then return walk_stop("could not get on, last try " .. d, true) end
  W.map_at = nil                                    -- look again before the next try
  if RUN.fails == 2 and POS and #POS == 1 then W.barred[W.key(POS[1].x, POS[1].y) .. "," .. d] = true end
end

local function fall_back()
  local d = W.trail[#W.trail]
  if not d then
    if not RUN.cornered then RUN.cornered = true; scrye.notify("Warfields: HP low and no way back known") end
    return tell("HP low and no way back known - get out yourself")
  end
  status("falling back")
  send_step(BACK[d], true)
end

local function attack(foes, others)
  if fighting() then status("fighting"); return end
  if RUN.kill then
    if W.now - RUN.kill.at < KILL_WAIT then return end
    return not_here(RUN.kill.word)                  -- neither a fight nor an answer
  end
  local w = W.target(foes, others)
  if not w then
    status("no word to attack them by - yours to start")
    return tell("not attacking: no word I know works on " .. names(foes) .. ". Yours to start.")
  end
  status("attacking " .. w)
  RUN.kill = { word = w, at = W.now }
  scrye.send("kill " .. w)
end

local function walk_tick()
  W.now = W.now + 0.5
  W.brief_tick()
  if W.part and W.now - W.part.at >= 1.5 then W.flush() end
  -- a step whose room listing was not sent, being the same as the last
  local p = W.pending[1]
  if p and W.drawn_at and W.drawn_at >= p.at and W.now - p.at >= 1.5 and W.now - p.at <= STEP_WAIT then
    W.drawn_at = nil
    arrived()
  end
  if not RUN then return end
  if RUN.sent then
    if W.now - RUN.sent.at >= STEP_WAIT then step_failed() end
    return
  end
  if W.now < (RUN.next or 0) then return end
  -- on the way out nothing holds it up: not low HP, and not an enemy it can walk away from
  local g = RUN.goal
  if g and g.camp and not g.colour then return walk_on() end
  -- with a colour the fighting waits until it is planted, unless they do not let it by
  if g and g.colour then
    if not W.colour or RUN.won then RUN.goal = g.back
    elseif not g.fight then return walk_on() end
  end
  if not (BATTLE and BATTLE.mine) then
    if (RUN.status_at or -99) + MAP_WAIT > W.now then return end
    RUN.status_tries = (RUN.status_tries or 0) + 1
    if RUN.status_tries > 3 then return walk_stop("'warstatus' does not say whom you fight for", true) end
    RUN.status_at = W.now
    status("asking whom you fight for")
    return scrye.send("warstatus")
  end
  -- is the list of who is here still true?
  local at_war = fighting()
  local foes, others, strange = W.present()
  if not at_war and (W.stale or (#foes > 0 and W.now - (W.listed_at or 0) >= LOOK_EVERY)) then
    if RUN.look_at and W.now - RUN.look_at < STEP_WAIT then return end
    RUN.looks = (RUN.looks or 0) + 1
    if RUN.looks > 4 then return walk_stop("'look' does not say who is here", true) end
    RUN.look_at = W.now
    return scrye.send("look")
  end
  local hp = hp_pct()
  local fight = RUN.mode == "fight"
  if hp and W.floor > 0 then
    if RUN.rest and hp >= W.resume then RUN.rest = nil; tell("HP " .. math.floor(hp) .. "% - going on")
    elseif not RUN.rest and hp < W.floor then
      RUN.rest = true
      tell("HP " .. math.floor(hp) .. "% - " .. (fight and "falling back" or "not walking on") .. " until " .. W.resume .. "%")
    end
  end
  if RUN.rest and fight and (#foes > 0 or fighting()) then return fall_back() end
  if #foes > 0 or fighting() then RUN.met = true end
  if #foes > 0 then
    if fight then return attack(foes, others) end
    status("the enemy is here - your fight")
    return tell("the enemy is here: " .. names(foes) .. " - your fight; I walk on when they are gone")
  end
  if fighting() then return status(fight and "fighting" or "your fight") end
  if RUN.met then                                    -- the room is finished: where have they got to?
    RUN.met = nil
    W.map_at = nil
    return ask_map()
  end
  g = RUN.goal
  if g and g.colour then g.fight = nil return walk_on() end      -- the room is clear: on with it
  if RUN.rest then return status("resting until " .. W.resume .. "% HP") end
  if #strange > 0 then
    RUN.shy = RUN.shy or W.now
    if W.now - RUN.shy < 10 then
      status("waiting to see whose they are")
      return tell("side not known: " .. names(strange) .. " - not attacking; I walk on in a moment")
    end
  end
  if RUN.won then return walk_stop("the battle is decided") end
  RUN.told = nil
  -- one may have come into your hands unnoticed: 'warstatus' tells, before we walk off with it
  if not W.colour and (W.fallen or RUN.check) then
    W.fallen, RUN.check = nil, nil
    RUN.next = W.now + 2
    return W.ask_status()
  end
  if W.colour and W.colour:lower() ~= W.leave and not RUN.own and not (g and g.camp) then
    local known = W.off or (W.home and (not W.FULL or W.home.name == W.FULL.name))
    if fight and W.plant and known then
      say("carrying the colour of " .. W.colour .. " to your camp - no fighting on the way")
      RUN.goal = { camp = true, colour = true, back = g }
    elseif RUN.reminded ~= W.colour then
      RUN.reminded = W.colour
      if known then say("you carry the colour of " .. W.colour .. ": 'wf camp' walks to where it is planted")
      else say("you carry the colour of " .. W.colour .. ", but I did not see which room you came in by: that one is yours to plant") end
    end
  end
  walk_on()
end

-- ---- a taken colour, and the end
W.plant = true                -- "wf colours on|off": carry a taken colour home when fighting
carrying = function(name)
  W.status_at = W.now
  local g = RUN and RUN.goal
  if not name and W.colour and g and g.colour and g.tries then say("the colour of " .. W.colour .. " is planted") end
  if name and not (W.colour and W.colour:lower() == name:lower()) then W.colour = name
  elseif not name then W.colour = nil end
end

-- One piece of news, whole: the game breaks it at the screen's edge.
function W.piece(text)
  local news = text:match("^%[Warfields%]:?%s*(.*)$")
  if news then return on_news(news) end
  local c = text:match("^You take up the fallen colour of (.-)!")
  if c then W.before, W.colour = W.colour, c return end
  c = text:match("^The taken .- colour of (.-) shudders")            -- a second colour is lost beside the first
  if c then if W.colour == c and W.before then W.colour = W.before end return end
  if text:find("^The battle is ") and on_field then
    W.decided = true
    on_news(text)
    if RUN then RUN.won = true; scrye.notify("Warfields: " .. (text:match("^(.-)[!%.]") or text)) end
  end
end
function W.flush() local p = W.part; W.part = nil; if p then W.piece(p.text) end end
function W.join(line)
  local starts = line:find("^%[Warfields%]") or line:find("^You take up the fallen colour of ")
                 or line:find("^The taken .- colour of ") or line:find("^The battle is ")
  if starts then W.flush(); W.part = { text = trim(line), at = W.now, n = 1 }
  elseif not W.part then return
  elseif line:find("^>") or line:find("^%s*$") then return W.flush()
  else W.part.text = W.part.text .. " " .. trim(line); W.part.n = W.part.n + 1 end
  local t = W.part.text
  if W.part.n >= 6 or (t:find("[%.!%?]$") and not t:find(" %u%.$")) then W.flush() end
end

-- ---- starting it
local function walk_start(mode, goal)
  if not on_field then say("not on a battle's field - enlist first") return end
  if mode == "fight" and W.floor > 0 and not hp_pct() then
    say("your HP has not been reported yet, and a floor needs it - try again in a moment ('wf hp 0' for no floor)") return
  end
  if RUN then
    RUN.mode, RUN.goal, RUN.told = mode, goal, nil
    RUN.own = goal and not goal.camp and W.colour and true or nil      -- sent somewhere with a colour in hand: there it goes
    if not goal then RUN.once = nil elseif goal.camp then RUN.once, RUN.rest, RUN.kill = true, nil, nil end
  else
    RUN = { mode = mode, goal = goal, once = goal ~= nil, seen = {}, swept = {}, heads = {}, dud = {}, next = W.now, fails = 0,
            check = W.now - (W.status_at or -99) > 30 or nil,
            own = goal and not goal.camp and W.colour and true or nil }
    W.map_at, W.asked = nil, nil                    -- start from a map of now
  end
  say((mode == "fight" and "walking and fighting" or "walking - the fighting is yours")
      .. (goal and (" - to " .. (goal.camp and "the room you came in by" or goal.unit or "that square")) or " - to the nearest enemy") .. ". 'wf stop' stops it.")
  status("starting")
end

local function walk_camp()
  if on_field and not W.home and not W.off then
    say("I did not see you enlist in this battle, so the room you came in by is not known") return
  end
  walk_start("walk", { camp = true })
end

local function walk_click(cx, cy)
  cx, cy = (tonumber(cx) or -1) + 1, (tonumber(cy) or -1) + 1
  if not on_field then say("not on a battle's field") return end
  if not MAP or MAP.local_view or not W.FULL then say("walking goes by the whole field's map: press Whole field first") return end
  local g = W.glyph(cx, cy)
  if not g then return end
  if g == "=" then say("that is a wall") return end
  local mark = W.FULL.rows[cy]:sub(cx, cx)
  local goal = { cx = cx, cy = cy }
  for _, u in ipairs(W.FULL.units) do
    if u.mark == mark and mark:find("%l") then goal = { unit = u.name } end
  end
  walk_start(RUN and RUN.mode or W.mode or "walk", goal)
end

local function walk_command(arg)
  if arg == "walk" or arg == "fight" then W.mode = arg; walk_start(arg) return true end
  if arg == "camp" then walk_camp() return true end
  if arg == "objectives" or arg == "goals" then ask_objectives() return true end
  if arg == "stop" then
    if RUN then walk_stop("as you asked") else say("not walking") end
    return true
  end
  local c = arg:match("^colou?rs?%s*(%a*)$")
  if c then
    if c == "on" or c == "off" then W.plant = c == "on"; scrye.store.set("plant", c) end
    say(W.plant and "'wf fight' carries a taken colour to your camp and plants it ('wf colours off' to leave that to you)"
        or "taken colours are left to you ('wf colours on' for 'wf fight' to carry them home)")
    return true
  end
  local a, b = arg:match("^hp%s+(%d+)%s*(%d*)$")
  if a then
    a, b = tonumber(a), tonumber(b) or W.resume
    if a > 100 or (a > 0 and b < a) then say("wf hp <fall back under %> <go on at %>, like 'wf hp 50 90'") return true end
    W.floor, W.resume = a, b
    scrye.store.set("hp", a .. " " .. b)
    say(a == 0 and "no HP floor" or ("falls back under " .. a .. "% HP, goes on at " .. b .. "%"))
    walk_draw()
    return true
  end
  if arg == "hp" then say("the HP floor is " .. W.floor .. "%, going on at " .. W.resume .. "% - 'wf hp 50 90' sets it, 'wf hp 0' turns it off") return true end
  return false
end

local function walk_help()
  say("'wf walk' walks to the enemy and leaves the fighting to you; 'wf fight' walks and fights; 'wf stop' stops.")
  say("'wf objectives' reads what your side is to do; in the Hall of Gates it reads every battle's.")
  say("'wf camp' walks back to the room you came in by: the one 'muster' leaves an undecided battle from.")
  say("'wf colours off': leave taken colours to you; otherwise 'wf fight' carries them to your camp and plants them.")
  say("'wf hp 50 90': when it fights, fall back under 50% HP and go on at 90%. On the Map tab, click a square or a unit to walk there.")
end

do
  local a, b = S(scrye.store.get("hp")):match("^(%d+) (%d+)$")
  if a then W.floor, W.resume = tonumber(a), tonumber(b) end
  W.camp = S(scrye.store.get("camp")) ~= "" and scrye.store.get("camp") or nil
  local k, at, name = S(scrye.store.get("home")):match("^(%d):([%d,;]+)|(.+)$")          -- (before 0.5.1 without the scale)
  if scrye.store.get("plant") == "off" then W.plant = false end
  if at then
    W.home = { name = name, at = {}, scale = tonumber(k) }
    for x, y in at:gmatch("(%d+),(%d+)") do W.home.at[#W.home.at + 1] = { x = tonumber(x), y = tonumber(y) } end
  end
end

-- ------------------------------------------------------------------ wiring
do
  local saved = scrye.store.get("fields")
  for num in S(saved):gmatch("%d+") do FIELD[tonumber(num)] = true end
end

scrye.onGmcp("Room.Info", function(json)
  local ok, t = pcall(scrye.json.decode, json)
  if ok and type(t) == "table" then pcall(on_room, t) end
end)
scrye.onGmcp("Room.Contents", function(json)
  local ok, t = pcall(scrye.json.decode, json)
  if ok and type(t) == "table" then pcall(on_contents, t) end
end)

scrye.addTrigger{ pattern = [[^\+=(?:-=)+-\+]], regex = true, run = function() pcall(on_border) end }
scrye.addTrigger{ pattern = [[^\|(.*)\|\s*$]], regex = true, run = function(inner) pcall(on_boxline, inner) end }
-- "The Shimazu warriors is working round your north side!" - told to you alone, before a flank closes
scrye.addTrigger{ pattern = [[^(.+ (?:is|are) working round your \w+ side!)\s*$]], regex = true, run = function(text) pcall(on_news, text) end }
scrye.addTrigger{ pattern = [[^Your name goes into the ledger of (.+?)\.]], regex = true, run = function()
  -- a new battle: nothing read of the last one holds, and the first men you meet are yours
  ENLISTED, ARMY_MINE, UNIT_SIDE, BATTLE, MAP, W.FULL = true, {}, {}, nil, nil, nil
  build_battle(); build_map()
end }
scrye.addTrigger{ pattern = [[^Your legs run away with you (\w+)]], regex = true, run = function(d) pcall(on_wimpy, d) end }
scrye.addTrigger{ pattern = [[^There is no (.+) here\.\s*$]], regex = true, run = function(w) pcall(not_here, w) end }
-- "The 51st North Carolina arrives from the north." "Men cut off in the ditch marches north."
scrye.addTrigger{ pattern = [[^.+ (?:arrives? from|leaves?(?: to)?|marche?s?(?: off)?(?: to)?|withdraws?(?: to)?) (?:the )?(?:north|south|east|west)\.\s*$]], regex = true, run = function() marched() end }
scrye.addTrigger{ pattern = [[^You cannot go (\w+)\.\s*$]], regex = true, run = function(d) pcall(W.no_way, d) end }
-- "Goran plants the taken colour of McLaws' division before the camp, and / the army roars!"
scrye.addTrigger{ pattern = [[^\S+ plants the taken .*colour of ]], regex = true, run = function() pcall(W.planted) end }
scrye.addTrigger{ pattern = [[^Plant it in your own army's camp]], regex = true, run = function() pcall(W.not_camp) end }
scrye.addTrigger{ pattern = [[^The colour of .+ goes down( |$)]], regex = true, run = function() if on_field then W.fallen = true end end }
scrye.addTrigger{ pattern = [[^The .+ line bars the way (\w+)\.]], regex = true, run = function(d) pcall(refused, d) end }

scrye.onGmcp("Char.Vitals", function(json)
  local ok, t = pcall(scrye.json.decode, json)
  if ok and type(t) == "table" then on_vitals(t) end
end)
scrye.onGmcp("Char.Combat", function(json)
  local ok, t = pcall(scrye.json.decode, json)
  if ok and type(t) == "table" then on_combat(t) end
end)
scrye.onGmcp("Room.Map", function(json) room_drawn(json) end)
if scrye.onCommand then scrye.onCommand(function(text) on_command(text) end) end
-- the maps the walker asks for fill the Map tab without filling your screen
scrye.onLine(function(line)
  pcall(read_line, line)
  if hides(line) then return false end
end)
scrye.every(0.5, function() walk_tick() end)
if scrye.onIdle then
  scrye.onIdle(function() if walking() then walk_stop("the idle guard fired", true) end end)
end

if scrye.onDisconnect then
  scrye.onDisconnect(function()
    -- the hold is the mapper's for this connection only: let it go, and take it again on the next field room
    walk_stop()
    W.brief = nil
    hold(false)
    on_field = false
    BOX = nil
    room_changed()
  end)
end

local function refresh() scrye.send("warstatus"); scrye.send("warmap") end

scrye.addAlias{ pattern = [[^wf(?:\s+(.*))?$]], regex = true, run = function(arg)
  arg = trim(arg):lower()
  if walk_command(arg) then return end
  if arg == "refresh" then
    if not on_field then say("not on a battle's field - 'warstatus' and 'warmap' answer there") return end
    refresh()
  elseif arg == "forget" then
    walk_stop()
    BATTLE, MAP, LOG, HON, NEWS, UNIT_SIDE = nil, nil, nil, nil, {}, {}
    build_all()
    say("what was read of the last battle is forgotten")
  else
    say("3S Warfields - reads 'warstatus', 'warmap', 'warlog' and 'honours' as you (or the tabs' buttons) send them.")
    say(BATTLE and (S(BATTLE.name) .. (BATTLE.mine and (", for " .. BATTLE.mine) or "") .. (BATTLE.scale and (" - the scale: " .. BATTLE.scale) or ""))
        or "no battle read yet")
    say("'wf refresh' sends warstatus and warmap; 'wf forget' clears what was read.")
    walk_help()
  end
end }

-- the ground's colours, for the drawn map
local function legend()
  local L, line = {}, {}
  for _, ch in ipairs(LEGEND_ORDER) do
    line[#line + 1] = "@{" .. GROUND[ch] .. "}\u{25A0}@{} " .. string.format("%-9s", TERRAIN[ch])
    if #line == 6 then L[#L + 1] = table.concat(line) ; line = {} end
  end
  if #line > 0 then L[#L + 1] = table.concat(line) end
  return table.concat(L, "\n")
end
if RICH then scrye.setState(P .. "r.legend", legend()) end

-- the text widgets an older Scrye shows, and what stands in their place on one that draws
local DRAWN = {
  summary = { { type = "entries", bind = P .. "r.head" } },
  battle  = { { type = "entries", bind = P .. "r.battle", style = "compact" } },
  map     = { { type = "colorgrid", bind = P .. "r.grid", palette = GRID_PAL, labels = GRID_LABELS, cell = 22,
                onClick = function(cx, cy) walk_click(cx, cy) end },
              { type = "text", bind = P .. "r.legend" },
              { type = "label", color = "dim", text = "X you   blue: your side's units   red: the enemy's   north is up" },
              { type = "label", color = "dim", text = "Click a square or a unit to walk there. Green: the room you came in by." } },
  units   = { { type = "entries", bind = P .. "r.units", style = "compact" } },
  here    = { { type = "entries", bind = P .. "r.here", style = "compact" } },
  honours = { { type = "entries", bind = P .. "r.honours", style = "compact" } },
}
local function dress(spec)
  if not RICH then return spec end
  for _, tab in ipairs(spec.tabs) do
    local out = {}
    for _, w in ipairs(tab.widgets) do
      local d = type(w.bind) == "string" and DRAWN[w.bind:sub(#P + 1)] or nil
      if d then for _, x in ipairs(d) do out[#out + 1] = x end
      elseif w.type ~= "label" then out[#out + 1] = w end        -- the printed map's own legend
    end
    tab.widgets = out
  end
  return spec
end

scrye.addPanel(dress{
  title = "Warfields",
  width = 470,
  accent = "#C0392B",
  tabs = {
    { title = "Battle", widgets = {
        { type = "buttonrow", buttons = {
            { text = "Refresh (warstatus)", action = function() scrye.send("warstatus") end },
            { text = "Objectives", action = function() ask_objectives() end },
        } },
        { type = "value", text = "", bind = P .. "summary", color = "info" },
        { type = "text", bind = P .. "battle" },
    } },
    { title = "Map", widgets = {
        { type = "buttonrow", buttons = {
            { text = "Walk (you fight)", action = function() walk_start("walk") end },
            { text = "Walk and fight", action = function() walk_start("fight") end },
            { text = "To camp", action = function() walk_camp() end },
            { text = "Stop", action = function() if walking() then walk_stop("stopped", false) else say("not walking") end end },
        } },
        { type = "text", bind = P .. "walk" },
        { type = "buttonrow", buttons = {
            { text = "Whole field (warmap)", action = function() scrye.send("warmap") end },
            { text = "Around you (warmap local)", action = function() scrye.send("warmap local") end },
        } },
        { type = "value", text = "", bind = P .. "maphdr", color = "info" },
        { type = "text", bind = P .. "map" },
        { type = "label", color = "dim",
          text = "X you   . open  % woods  , marsh  ^ hill  ~ river  : ford  | bridge  + road  # redoubt  \" village  * camp  w baggage  = wall  / breach  & bastion  - trench.   Blue capitals: your side's units; red small letters: the enemy's. North is up." },
        { type = "text", bind = P .. "units" },
    } },
    { title = "Here", widgets = { { type = "text", bind = P .. "here" } } },
    { title = "Log", widgets = {
        { type = "buttonrow", buttons = {
            { text = "Refresh (warlog)", action = function() scrye.send("warlog") end },
        } },
        { type = "text", bind = P .. "log" },
    } },
    { title = "Honours", widgets = {
        { type = "buttonrow", buttons = {
            { text = "Refresh (honours)", action = function() scrye.send("honours") end },
        } },
        { type = "text", bind = P .. "honours" },
    } },
  },
})

build_all()
walk_draw()
