-- 3S World Events -- 3Scapes' world events, off the WorldEvent.* GMCP packages.
--
-- What is known (27 Dec 2026, the first event anyone here saw):
--   WorldEvent.Announce   full, theme, realm, difficulty, lines[]  - the field NAMES, from
--                         Scrye's shape memory; the values were not kept. On screen it read:
--                             [WORLD EVENT NOTICE]
--                             A dark gateway manifests, leading to a tower of undeath!
--                             Unholy energies pulse as legions of undead serve their dark master.
--                             Only death awaits the unprepared in this citadel of necromancy.
--                             Difficulty: Normal
--                             Realm: Fantasy
--   WorldEvent.Status     offered by the server, never seen. Shown raw, under its own names.
-- Nothing seen so far says when an event ENDS, so the panel says how long ago one was
-- announced and never that it is still on.
--
-- Every message is kept as it came ('wev raw'), so the next event answers what this one
-- could not.

local P = "plugin." .. scrye.id .. "."
local BOOK = scrye.shared or scrye.store     -- the events: true for every character on the MUD
local MINE = scrye.store                     -- the switches and raw messages: this character's

local KEEP_EVENTS = 50        -- events in the list
local KEEP_RAW = 60           -- messages as they came
local SAME_WITHIN = 120       -- s: the same announcement again inside this is another character's

local REALM_COLOUR = { chaos = "#E0605A", fantasy = "#B48CF0", science = "#5FA8F5" }  -- 3S Crafting's

-- ---------------------------------------------------------------- helpers
local function S(x) return x == nil and "" or tostring(x) end
local function esc(s) return (S(s):gsub("@", "@@")) end
local function trim(s) return (S(s):gsub("^%s+", ""):gsub("%s+$", "")) end
local function say(s) scrye.print("@{#D9A441,bold}[world event]@{} " .. s) end
-- one line of plain text: no colour codes, tabs or breaks (a tab would split a panel row)
local function clean(s) return trim(S(s):gsub("\27%[[%d;]*%a", ""):gsub("%c", " ")) end
local function words(s)
  s = clean(s):gsub("_", " ")
  return (s:gsub("^%l", string.upper))
end
local function plural(n, what) return n .. " " .. what .. (n == 1 and "" or "s") end

local function ago(t)
  local s = math.max(0, os.time() - t)
  if s < 60 then return "just now" end
  if s < 3600 then return math.floor(s / 60) .. " min ago" end
  if s < 86400 then return string.format("%d h %02d min ago", s // 3600, s % 3600 // 60) end
  return plural(s // 86400, "day") .. " ago"
end
local function clock(t)
  if os.date("%Y%m%d", t) == os.date("%Y%m%d") then return os.date("%H:%M", t) end
  return os.date("%Y-%m-%d %H:%M", t)
end

local function decode(v) return v ~= nil and v ~= "" and scrye.json.decode(v) or nil end

-- -------------------------------------------------------------- settings
local notify_on = MINE.get("notify") ~= "0"
local sound_on = MINE.get("sound") ~= "0"

-- the plugin.<id>.notify convention: a switch for each in the Companion panel
local function publish_switches()
  scrye.setState(P .. "notify", table.concat({
    "World events\ta new event is announced\t" .. (notify_on and "on" or "off")
      .. "\twev notify " .. (notify_on and "off" or "on"),
    "Sound\tthe PC beep - the phone buzz is unaffected\t" .. (sound_on and "on" or "off")
      .. "\twev sound " .. (sound_on and "off" or "on"),
  }, "\n"))
end

-- ----------------------------------------------------------- the messages
local raw = decode(MINE.get("raw")) or {}
if type(raw) ~= "table" then raw = {} end
local raw_pending = false

local function save_raw()
  raw_pending = false
  MINE.set("raw", scrye.json.encode(raw))
end
-- Status may come every round for all anyone knows, so writes are gathered ten seconds
local function keep_raw(pkg, json)
  raw[#raw + 1] = { t = os.time(), pkg = pkg, json = json }
  while #raw > KEEP_RAW do
    -- the oldest Status goes before any announcement: those are rare, and the point
    local at = 1
    for i, m in ipairs(raw) do if m.pkg ~= "WorldEvent.Announce" then at = i break end end
    table.remove(raw, at)
  end
  if not raw_pending then raw_pending = true; scrye.after(10, save_raw) end
end

-- ------------------------------------------------------------- the events
-- newest first: { t, theme, realm, difficulty, lines = {...}, late }
-- late = heard from the replay a plugin gets when it loads, so the time is only "by then"
local function events()
  local e = decode(BOOK.get("events"))
  return type(e) == "table" and e or {}
end
local function save_events(e)
  while #e > KEEP_EVENTS do e[#e] = nil end
  BOOK.set("events", scrye.json.encode(e))
end

local function read_event(d)
  local e = { theme = clean(d.theme), realm = clean(d.realm), difficulty = clean(d.difficulty), lines = {} }
  local list = type(d.lines) == "table" and d.lines or { d.lines }
  for _, l in ipairs(list) do
    l = clean(l)
    -- the notice's own heading, and the two lines the fields already say
    local low = l:lower()
    if l ~= "" and not low:find("^%[world event") and not low:find("^difficulty:%s") and not low:find("^realm:%s") then
      e.lines[#e.lines + 1] = l
    end
  end
  return e
end
local function key(e)
  return table.concat({ S(e.theme), S(e.realm), S(e.difficulty), table.concat(e.lines or {}, "\n") }, "\n"):lower()
end
local function title(e)
  if S(e.theme) ~= "" then return words(e.theme) end
  return "World event"
end
local function facts(e)
  local f = {}
  if S(e.realm) ~= "" then f[#f + 1] = words(e.realm) end
  if S(e.difficulty) ~= "" then f[#f + 1] = words(e.difficulty) end
  return table.concat(f, ", ")
end
local function when(e) return (e.late and "before " or "") .. clock(e.t) end

-- --------------------------------------------------------------- the page
local status, status_at = {}, nil
local open_t = nil            -- the time of the past event whose text is open

local function flat(t, prefix, out)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    if type(a) == "number" and type(b) == "number" then return a < b end
    return tostring(a) < tostring(b)
  end)
  for _, k in ipairs(keys) do
    local v, name = t[k], prefix .. (type(k) == "number" and "#" .. k or tostring(k))
    if type(v) == "table" then flat(v, name .. ".", out)
    else out[#out + 1] = esc(clean(name)) .. "\t" .. esc(clean(v)) end
  end
  return out
end

local function badge(e)
  return esc(words(e.realm)) .. "\t" .. (REALM_COLOUR[S(e.realm):lower()] or "dim")
end

local function draw()
  local all = events()
  local now = all[1]
  local out = {}
  if now then
    out[1] = esc(title(now)) .. "\t" .. (now.late and "" or esc(ago(now.t))) .. "\t" .. badge(now)
    for _, l in ipairs(now.lines or {}) do out[#out + 1] = "| " .. esc(l) end
    local facts_row = {}
    if S(now.difficulty) ~= "" then facts_row[1] = "Difficulty\t" .. esc(words(now.difficulty)) end
    facts_row[#facts_row + 1] = "Announced\t" .. esc(when(now))
    scrye.setState(P .. "facts", table.concat(facts_row, "\n"))
    scrye.setState(P .. "note", "")
  else
    scrye.setState(P .. "facts", "")
    scrye.setState(P .. "note", "@{dim}No world event heard yet. One shows here the moment the game announces it.@{}")
  end
  scrye.setState(P .. "now", table.concat(out, "\n"))

  scrye.setState(P .. "status", table.concat(flat(status, "", {}), "\n"))
  scrye.setState(P .. "status_note", status_at and os.date("%H:%M:%S", status_at) or "")

  local past = {}
  for i = 2, #all do
    local e = all[i]
    past[#past + 1] = "@{click=wev show " .. i .. "}" .. esc(title(e)) .. "@{}\t"
      .. esc(when(e) .. (S(e.difficulty) ~= "" and ", " .. words(e.difficulty) or "")) .. "\t" .. badge(e)
    if e.t == open_t then
      for _, l in ipairs(e.lines or {}) do past[#past + 1] = "| " .. esc(l) end
    end
  end
  scrye.setState(P .. "past", table.concat(past, "\n"))
  scrye.setState(P .. "past_note", #all > 1 and tostring(#all - 1) or "")
end

-- --------------------------------------------------------------- the feed
-- A plugin loaded mid-session is handed the last message of every package as if it had just
-- come. Those arrive before the first timer: an event already in the list is that one again,
-- and one that is not gets listed without a time of its own or a notification.
local loading = true
scrye.after(1, function() loading = false end)

scrye.onGmcp("WorldEvent.Announce", function(json)
  local d = scrye.json.decode(json)
  if type(d) ~= "table" then return end
  local e = read_event(d)
  if #e.lines == 0 and title(e) == "World event" and facts(e) == "" then
    if not loading then keep_raw("WorldEvent.Announce", json) end
    return                                   -- nothing in it to show; 'wev raw' has it
  end
  e.t = os.time()
  local all = events()
  local k = key(e)
  if loading then
    for _, old in ipairs(all) do if key(old) == k then return end end
    e.late = true
  end
  keep_raw("WorldEvent.Announce", json)
  -- another character on this MUD heard it first: it is in the list and has been told
  if all[1] and key(all[1]) == k and e.t - all[1].t <= SAME_WITHIN then draw(); return end
  table.insert(all, 1, e)
  save_events(all)
  status, status_at = {}, nil                -- the last event's
  draw()
  if loading then return end
  if notify_on then
    local f = facts(e)
    scrye.notify("World event: " .. (e.lines[1] or title(e)) .. (f ~= "" and " (" .. f .. ")" or ""))
  end
  if sound_on then scrye.sound("beep") end
end)

scrye.onGmcp("WorldEvent.Status", function(json)
  local d = scrye.json.decode(json)
  if type(d) ~= "table" then return end
  if not loading then keep_raw("WorldEvent.Status", json) end
  if tonumber(d.full) == 1 then status = {} end        -- a snapshot; without it, changes
  for k, v in pairs(d) do if k ~= "full" then status[k] = v end end
  status_at = os.time()
  draw()
end)

-- a new connection may be a new boot: what Status said is over, the list is not
scrye.onConnect(function() status, status_at = {}, nil; draw() end)

-- "12 min ago" moves on, and another character may have added to the list
scrye.every(30, draw)

-- --------------------------------------------------------------- commands
local function print_event(e)
  local f = facts(e)
  say("@{bold}" .. esc(title(e)) .. "@{}" .. (f ~= "" and " - " .. esc(f) or "")
    .. " @{dim}(" .. esc(when(e) .. (e.late and "" or ", " .. ago(e.t))) .. ")@{}")
  for _, l in ipairs(e.lines or {}) do say("  " .. esc(l)) end
end

local function switch(name, value)
  if value ~= "on" and value ~= "off" then
    say(name .. " is " .. ((name == "notify" and notify_on or name == "sound" and sound_on) and "on" or "off")
      .. " - wev " .. name .. " on|off")
    return
  end
  local on = value == "on"
  if name == "notify" then notify_on = on else sound_on = on end
  MINE.set(name, on and "1" or "0")
  publish_switches()
  say(name .. " " .. value)
end

local function command(text)
  local cmd, arg = text:match("^(%S*)%s*(.-)$")
  if cmd == "" then
    local e = events()[1]
    if e then print_event(e) else say("none heard yet - 'wev help' lists the commands") end
  elseif cmd == "history" then
    local all = events()
    if #all == 0 then say("none heard yet") end
    for i = #all, 1, -1 do
      local e, f = all[i], facts(all[i])
      say(esc(when(e)) .. "  " .. esc(title(e)) .. (f ~= "" and " - " .. esc(f) or "")
        .. (e.lines and e.lines[1] and "  @{dim}" .. esc(e.lines[1]) .. "@{}" or ""))
    end
  elseif cmd == "show" then                  -- the click on a past event: open or close it
    local e = events()[tonumber(arg) or 0]
    if not e then say("no event " .. esc(arg)); return end
    if e.t == open_t then open_t = nil else open_t = e.t end
    draw()
  elseif cmd == "notify" or cmd == "sound" then switch(cmd, arg:lower())
  elseif cmd == "raw" then
    if #raw == 0 then say("no WorldEvent message has come yet") end
    for _, m in ipairs(raw) do
      say("@{dim}" .. os.date("%Y-%m-%d %H:%M:%S", m.t) .. "@{} " .. esc(m.pkg) .. " " .. esc(m.json))
    end
  else
    if cmd ~= "help" then say("no such command: " .. esc(cmd)) end
    say("wev - the latest event | wev history | wev notify on|off | wev sound on|off | wev raw - the messages as they came")
  end
end

scrye.addAlias{ pattern = "^wev(?:\\s+(.*?))?\\s*$", regex = true,
  run = function(rest) command(trim(rest)) end }

-- ----------------------------------------------------------------- panel
scrye.addPanel{
  title = "World Events",
  width = 490,
  accent = "#D9A441",
  widgets = {
    { type = "text",    bind = P .. "note" },
    { type = "entries", bind = P .. "now", style = "card" },
    { type = "stats",   bind = P .. "facts" },
    { type = "section", text = "Status", bind = P .. "status_note", value = P .. "status" },
    { type = "stats",   bind = P .. "status", style = "compact" },
    { type = "section", text = "Earlier", bind = P .. "past_note", value = P .. "past" },
    { type = "entries", bind = P .. "past", style = "compact" },
  },
}

publish_switches()
draw()
