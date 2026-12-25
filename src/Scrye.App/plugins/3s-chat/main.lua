-- 3S Chat — Scrye port of the MUSHclient ThreeS_Chat plugin.
--
-- Chat channels and tells (native MIP feed via scrye.onChannel) are routed into
-- the "Chats" capture pane as "[Chan] text" lines (tells arrive as channel
-- "Tell"). The duplicate in-text channel banner is stripped, exactly as the
-- original did. "chat watch <name>" names trigger scrye.notify + a beep when
-- they appear in a message; the watch list persists via scrye.store.
--
-- NOTE: dropped/simplified vs. the MUSHclient original:
--   * Miniwindow drawing (WindowCreate/WindowText/hotspots/buttons) — replaced
--     by the native "Chats" capture pane.
--   * chatwin (show/hide), chatsize (resize) — the pane is managed by Scrye.
--   * chatup / chatdown / chatend (paging) — the pane scrolls natively.
--   * Ring buffer + buffer save/restore — RESTORED: the last 100 lines are kept in
--     scrye.store and replayed into the pane at load, so history survives a restart.
--   * io log file (3s_chat.log) — RESTORED as scrye.log(), which appends to
--     %APPDATA%/Scrye/logs/plugins/<character>/3s-chat.log with a full date+time stamp
--     (one shared 3s-chat.log on a Scrye from before the per-character folders).
--   * Per-line HH:MM timestamps — restored: each pane line is prefixed with the
--     arrival time (HH:MM) so tells/notifications are timestamped regardless of
--     the world's global ".ts" toggle.
--   * Channel colour map — RESTORED via inline colour markup (plugin API 1.2): the
--     [Chan] tag carries the channel's colour, watch hits get an accent "*", and the
--     timestamp is dimmed. Colours are neon rather than the original's muted set.
--     MUD text is escaped before it reaches the pane, so a message containing "@"
--     cannot inject markup.
--   * "chat clear" clears the saved history that is replayed at load; the pane itself
--     is Scrye's, and is cleared from the pane.
--
-- Notifications: scrye.notify() reaches the desktop toast AND, when the mobile
-- companion is running, the phone as a Web Push. Three things fire it:
--   * tells        — always, unless turned off with "chat notify tells off"
--   * channels     — opt-in per channel via "chat notify <channel>"
--   * watch names  — as before, "chat watch <name>"
-- Both lists persist via scrye.store.
--
-- 1.1.0 (3 Sep 2026): the pane is YOURS to shape. Every channel that has ever spoken is
-- listed on the Chat panel; a channel can be hidden from the pane ('chat hide <chan>' -
-- it is still logged, and a notify subscription on it still fires) and given its own
-- colour ('chat color <chan> <name|#hex>', or on the panel: click the channel, click a
-- colour). Both persist. The built-in map below stays as the default a channel starts with.
--
-- 1.2.0 (20 Dec 2026): eight fixes from a read-through, and four additions.
--   * the name that opens a line is a link: a click puts 'tell <name>' in the command bar
--   * the history kept for the next session is 'chat history <n>' lines a pane (100 by
--     default, 0 = none), and a dim date line stands wherever the day changes
--   * 'chat pane tells on' / 'chat pane party on' (any channel) gives those lines a pane of
--     their own - "Tells", "Party" - INSTEAD of the Chats pane, with their own history
--   * the panel's 'notify' on each channel line is a switch (it was a tag): dim = off,
--     lit = on; on the tell line it is 'chat notify tells on|off'
--   * the [tag] on a line is the channel's name AS THE GAME SHOWS IT. The feed names a
--     channel by its command ("ptell", "crtell", "ctell") and the game's own banner rides
--     in the text ("[PARTY]", "-~* Crafting *~-", "[Corp Notify]"); the banner is now the
--     tag - "[PARTY] Goran: hi" where 1.1 showed "[ptell] [PARTY] Goran: hi" - and the
--     channel remembers it, so the panel, 'chat channels' and every command know the
--     channel by either name
--   * the client's Panes menu (the ▾ beside the Panes button) turns the Tells and Party
--     panes on and off: the rows are published as plugin.3s-chat.panes
--   * housekeeping: one clock read for the pane stamp, the day and the log; the unused
--     default-colour helper and a shadowed name are gone
--   * a tell YOU sent ("To Rocky: ...") no longer notifies or beeps
--   * a watched name matches as a whole word ("Al" is not in "also"), whatever its case,
--     and is kept once however it was typed
--   * a watched name puts its "*" on the line even when the line notified for another
--     reason (a tell, a subscribed channel)
--   * a relayed line from another world has the server's wrap joined like a local one
--   * 'chat' / 'chat help' list the commands, and a known command with the wrong
--     arguments answers with its usage instead of going to the MUD
--   * hide / show / color refuse a channel that has never spoken (a typo used to be listed
--     for ever), and 'chat forget <channel>' takes one off the list
--   * a subscribed channel notifies at most once per 'chat cooldown <seconds>' (30 by
--     default, 0 = every line); tells and watched names are never held back
--
-- 1.3.0 (25 Dec 2026): 'chat log on|off' - whether chat is written to the log file, kept
-- per character like every other setting here (on by default, as it always was). It is
-- apart from 'chat history', which is only what the panes replay at load.
--   * on a Scrye with plugin API 1.28 the Chat panel is not a window of its own any more: it
--     is the Chats pane's settings, behind the gear on its tab. The colours stand three to a
--     line there, since the pane is wide and not very high.

local PANE = "Chats"

-- ---------------- colour ----------------------------------------------------
-- Per-channel colours, restoring the original's CHANCOL map in an 80s palette.
-- These are literals rather than theme tokens on purpose: a channel's colour is
-- identity, not semantics -- "Party is green" should not change with the app theme.
--
-- The hues are OKLCH-stepped around the wheel and validated on the output surface
-- (#080A0C): every colour reads at >= 4.5:1 text contrast, and neighbouring hues are
-- separated by lightness as well as hue (worst adjacent pair ΔE 9.5 under simulated
-- colour-blindness, 16.3 with normal vision). The [channel] prefix on every line is
-- the identity fallback, so colour is never the only signal.
local CHANCOL = {
  tell    = "#4BE4FF",   -- electric cyan  (the one you must not miss)
  main    = "#FD2083",   -- hot magenta
  party   = "#93F64E",   -- neon lime
  newbie  = "#2EB88F",   -- deep aqua
  shout   = "#FFFFFF",   -- white
  admin   = "#CA90FB",   -- violet
  events  = "#DEB218",   -- gold
  viking  = "#DF6E1B",   -- deep orange
  whine   = "#7263FD",   -- indigo
  gamers  = "#F2A3C1",   -- soft pink (clearly apart from main's hot magenta)
  lottery = "#A0A7BB",   -- grey
  poll    = "#A0A7BB",   -- grey
}

-- The colours a channel may be given by name: the validated identity set from
-- docs/Plugin-Color-System.md (the CHANCOL hues plus the plugin accents), and the theme
-- tokens, which follow the app scheme. "#RRGGBB" is accepted as well, unvalidated - the
-- eye that picked it is the validator.
local NAMED = {
  cyan = "#4BE4FF", magenta = "#FD2083", lime = "#93F64E", aqua = "#2EB88F", white = "#FFFFFF",
  violet = "#CA90FB", gold = "#DEB218", orange = "#DF6E1B", indigo = "#7263FD", pink = "#F2A3C1",
  grey = "#A0A7BB", gray = "#A0A7BB", red = "#E7574E", blue = "#6288E1", green = "#5AAC47",
  teal = "#0B9DB3", rose = "#D855B8",
}
local NAMED_ORDER = { "cyan", "magenta", "lime", "aqua", "white", "violet", "gold", "orange",
  "indigo", "pink", "grey", "red", "blue", "green", "teal", "rose" }
local TOKENS = { dim = true, accent = true, info = true, success = true, warning = true, error = true, text = true }

-- "cyan" -> "#4BE4FF", "#abc123" -> "#ABC123", "dim" -> "dim", anything else -> nil
local function parse_color(v)
  v = tostring(v or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if NAMED[v] then return NAMED[v] end
  if TOKENS[v] then return v end
  local hex = v:match("^#(%x%x%x%x%x%x)$")
  if hex then return "#" .. hex:upper() end
  return nil
end

-- Per-channel settings, keyed by the channel's lowercased name: { show = bool, color =
-- string|nil, seen = n, label = string|nil, banner = bool }. 'name' is what the FEED
-- calls the channel (its command: "ptell"); 'label' is what the GAME calls it, learned
-- from the banner on its lines ("PARTY") - see split_banner. 'banner' says the label came
-- from a -~* ... *~- banner, which outranks a [bracket] one. A channel is listed from the first line it ever sends; the
-- list and the settings both persist (scrye.store "channels", JSON).
local chans = {}
local chan_order = {}   -- names in first-seen order, for a stable panel

local function chan_key(chan) return (tostring(chan or ""):lower()) end

local function chan_of(chan, create)
  local k = chan_key(chan)
  local c = chans[k]
  if not c and create then
    c = { name = tostring(chan), show = true, color = nil, seen = 0 }
    chans[k] = c
    chan_order[#chan_order + 1] = k
  end
  return c
end

local function save_chans()
  local out = {}
  for _, k in ipairs(chan_order) do
    local c = chans[k]
    out[#out + 1] = { name = c.name, show = c.show, color = c.color, seen = c.seen,
                      label = c.label, banner = c.banner or nil }
  end
  local ok, json = pcall(scrye.json.encode, out)
  if ok and json then scrye.store.set("channels", json) end
end

do
  local raw = scrye.store.get("channels")
  local ok, list = pcall(scrye.json.decode, raw or "")
  if ok and type(list) == "table" then
    for _, e in ipairs(list) do
      if type(e) == "table" and type(e.name) == "string" and e.name ~= "" then
        local c = chan_of(e.name, true)
        c.show = (e.show ~= false)
        c.color = parse_color(e.color)          -- a bad value in the store is no colour
        c.seen = tonumber(e.seen) or 0
        if type(e.label) == "string" and e.label ~= "" then
          c.label = e.label:gsub("[%z\1-\31]", " ")
          c.banner = (e.banner == true)
        end
      end
    end
  end
end

-- the original's fallback: anything Viking-ish takes the Viking colour, else grey - unless
-- the channel has been given a colour of its own, which wins
-- (1.2.0) the defaults are asked by the game's name for the channel as well as the
-- feed's: "ptell" is nobody's default, but its label "PARTY" is Party's lime
local function chancol(chan)
  local c = (chan or ""):lower()
  local cfg = chans[c]
  if cfg and cfg.color then return cfg.color end
  local lab = (cfg and cfg.label or ""):lower()
  local hit = CHANCOL[c] or CHANCOL[lab]
  if hit then return hit end
  if c:find("viking", 1, true) or lab:find("viking", 1, true) then return CHANCOL.viking end
  return "dim"           -- a theme token: unknown channels follow the scheme
end

-- Escape text that came from the MUD before embedding it in markup. Without this a
-- player saying "mail me @{...}" would inject styling into your chat pane.
local function esc(s) return (tostring(s or ""):gsub("@", "@@")) end

-- One clock read, three uses: the log's full "YYYY-MM-DD HH:MM:SS", the day the date
-- lines go by, and the pane's HH:MM. Empty strings when the host gives no clock.
local function clock()
  local ok, s = pcall(os.date, "%Y-%m-%d %H:%M:%S")
  if ok and type(s) == "string" then return s, s:sub(1, 10), s:sub(12, 16) end
  return "", "", ""
end

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- what a channel is called on screen: the game's name for it once learned, else the feed's
local function disp(c) return c.label or c.name end

-- a channel by either name: the feed's ("ptell"), else the game's ("party"), any case
local function find_chan(name)
  local k = trim(name):lower()
  if chans[k] then return chans[k] end
  for _, ck in ipairs(chan_order) do
    local c = chans[ck]
    if c.label and c.label:lower() == k then return c end
  end
  return nil
end

-- A channel's label is learned from its lines and then kept steady: a -~* banner *~-
-- outranks a [bracket], and within one kind the shorter wins ("Viking" over "Viking
-- Announce", "Corp" over "Corp Notify") - the plain name, not one notice's. True when it
-- changed.
local function learn_label(c, label, banner)
  if c.label == label then return false end
  local better = (c.label == nil)
    or (banner and not c.banner)
    or (banner == (c.banner or false) and #label < #c.label)
  if not better then return false end
  c.label, c.banner = label, banner
  return true
end

-- The server word-wraps long tells itself: a newline and a run of indent spaces land
-- INSIDE the text. Turning the newline into a space left the indent behind, so the
-- pane showed "the andra          bitarna" (15 Sep). One break is one space; the pane
-- wraps to its own width. Any other control character becomes a space.
local function clean_text(text)
  return (tostring(text or ""):gsub("%s*[\r\n]+%s*", " "):gsub("[%z\1-\31]", " "))
end

local watches = {}    -- lowercased name -> the name as first typed (1.2.0: one entry per
                      -- name whatever its case; the store keeps the typed spelling)
local notify_chans = {}   -- set: lowercased channel name -> true
-- is this channel subscribed to notifications - under the feed's name or the game's
local function subscribed(chan, c)
  if notify_chans[tostring(chan):lower()] then return true end
  return (c ~= nil and c.label ~= nil and notify_chans[c.label:lower()] == true)
end

local notify_tells = true -- tells notify by default; the whole point of notifications
local cooldown = 30       -- seconds between two notifications from ONE subscribed channel
                          -- (1.2.0; 0 = every line). Tells and watched names are not held.
local sound_on = true     -- the beep half of a notification, separable from the push half
                          -- ("chat sound off"): sitting at the PC you may want quiet, while
                          -- the phone should still buzz when you walk away
local log_on = scrye.store.get("log") ~= "0"   -- (1.3.0) 'chat log off' stops the log file

-- ---------------- watch persistence (scrye.store, newline-joined) -----------

-- the watched names as typed, sorted without regard to case
local function watch_list()
  local t = {}
  for _, n in pairs(watches) do t[#t + 1] = n end
  table.sort(t, function(a, b)
    local la, lb = a:lower(), b:lower()
    if la ~= lb then return la < lb end
    return a < b
  end)
  return t
end

local function save_watches()
  local t = watch_list()
  scrye.store.set("watches", table.concat(t, "\n"))
  return t
end

do
  local w = scrye.store.get("watches")
  if w then
    -- a store from before 1.2.0 may hold "Bob" and "bob": the first spelling stays
    for n in w:gmatch("[^\n]+") do
      n = trim(n)
      local k = n:lower()
      if k ~= "" and not watches[k] then watches[k] = n end
    end
  end
end

-- A watched name is a WORD in the message: "Al" is not in "also", "Bob" is in "Bob's" and
-- in "bob,". A byte counts as part of a word when it is a letter, a digit, or any byte of
-- a UTF-8 character (so a name is not found inside an accented word either).
local function word_byte(b)
  return b ~= nil and (b >= 128 or (b >= 48 and b <= 57) or (b >= 65 and b <= 90) or (b >= 97 and b <= 122))
end

local function has_word(low, name)      -- both already lowercased
  local from = 1
  while true do
    local s, e = low:find(name, from, true)
    if not s then return false end
    if not word_byte(low:byte(s - 1)) and not word_byte(low:byte(e + 1)) then return true end
    from = s + 1
  end
end

-- ---------------- notify channel persistence --------------------------------

local function save_notify_chans()
  local t = {}
  for c in pairs(notify_chans) do t[#t + 1] = c end
  table.sort(t)
  scrye.store.set("notify_chans", table.concat(t, "\n"))
  return t
end

do
  local c = scrye.store.get("notify_chans")
  if c then
    for n in c:gmatch("[^\n]+") do notify_chans[n] = true end
  end
  -- stored as "0"/"1" so an unset value keeps the default rather than reading as off
  local t = scrye.store.get("notify_tells")
  if t == "0" then notify_tells = false end
  local s = scrye.store.get("sound")
  if s == "0" then sound_on = false end
  local cd = tonumber(scrye.store.get("cooldown") or "")
  if cd and cd >= 0 then cooldown = math.floor(cd) end
end

-- One subscribed channel, one notification per cooldown: a busy channel used to beep and
-- push for every line. Asked only when the channel subscription is the reason left, and it
-- stamps the clock when it lets one through. With no clock there is no cooldown.
local last_chan_notify = {}
local function cooling(chan)
  if cooldown <= 0 then return false end
  local ok, t = pcall(os.time)
  t = ok and tonumber(t) or nil
  if not t then return false end
  local k = tostring(chan):lower()
  local last = last_chan_notify[k]
  if last and t >= last and (t - last) < cooldown then return true end
  last_chan_notify[k] = t
  return false
end

-- ---------------- companion notify report -----------------------------------
-- The plugin.<id>.notify convention: the Companion panel renders these rows with live
-- toggles, so "what will buzz my phone" is a UI instead of a memorised command. Format
-- per row: label \t detail \t on|off \t toggle-command. A state that is not literally
-- on/off makes the row informational (no button), which is what the channel and watch
-- lists want — they are collections, not switches.
local function publish_notify_state()
  local rows = {}
  rows[#rows + 1] = string.format("Tells\tsomeone addresses you directly\t%s\t%s",
    notify_tells and "on" or "off",
    "chat notify tells " .. (notify_tells and "off" or "on"))
  rows[#rows + 1] = string.format("Sound\tthe PC beep - the phone buzz is unaffected\t%s\t%s",
    sound_on and "on" or "off",
    "chat sound " .. (sound_on and "off" or "on"))

  -- Editable lists (Companion panel, API 1.10 convention): an "add" row carries a command
  -- TEMPLATE with {} for the typed text, and each existing entry is an "item" row whose
  -- command removes it. The commands are the same aliases you would type, so the panel
  -- never has to understand what a channel or a watched name is.
  local subs = {}
  for c in pairs(notify_chans) do subs[#subs + 1] = c end
  table.sort(subs)
  rows[#rows + 1] = string.format("Notify on channel\t%s\tadd\tchat notify {}",
    #subs > 0 and (#subs .. " channel" .. ((#subs == 1) and "" or "s")) or "none yet")
  for _, c in ipairs(subs) do
    -- NB 'chat notify <c>' only ADDS; removal is its own alias. Sending the add command
    -- again would silently do nothing, which as an ✕ button would be worse than no button.
    rows[#rows + 1] = string.format("%s\t\titem\tchat unnotify %s", c, c)
  end

  local w = watch_list()
  rows[#rows + 1] = string.format("Watch a name\t%s\tadd\tchat watch {}",
    #w > 0 and (#w .. " watched") or "nobody yet")
  for _, n in ipairs(w) do
    rows[#rows + 1] = string.format("%s\t\titem\tchat unwatch %s", n, n)
  end

  scrye.setState("plugin.3s-chat.notify", table.concat(rows, "\n"))
end

-- A tell is the case notifications exist for: someone addressed you personally.
-- The MIP feed names the channel "Tell"; be lenient about exact spelling.
local function is_tell(chan)
  local c = tostring(chan or ""):lower()
  -- whole words only: a substring test also matched channels like "Stellar" or
  -- "Intellect", which would then notify unconditionally with no way to opt out
  for w in c:gmatch("%a+") do if w == "tell" or w == "tells" then return true end end
  return false
end

-- A tell YOU sent: both feeds hand it over as "To <name>: text" (MipProcessor's
-- OutgoingTellPrefix; the GMCP bridge composes the same shape, "To a, b: text" for
-- several). It belongs in the pane and the log, but it is not news to you.
local function is_outgoing(chan, text)
  return is_tell(chan) and text:match("^To [^:]+: ") ~= nil
end

-- ---------------- a pane of its own (1.2.0) -----------------------------------
-- Tells scroll away under channel chatter. 'chat pane tells on' sends them to a "Tells"
-- pane INSTEAD of Chats; 'chat pane party on' (or any channel) does the same for a
-- channel, in a pane that wears the channel's name. Keyed by the lowercased channel name,
-- "tell" standing for every spelling of the tell channel; the value is the pane's name.
-- The panes are not declared in the manifest on purpose: a declared pane is created at
-- load, and these exist only for whoever asked for them (the first line makes the pane).
local own_panes = {}

local function pane_key(chan)
  if is_tell(chan) then return "tell" end
  return tostring(chan or ""):lower()
end

-- by the feed's name for the channel, else by the game's: 'chat pane party on' typed
-- before the channel had spoken still catches "ptell" once its label is known
local function pane_for(chan)
  local k = pane_key(chan)
  local pn = own_panes[k]
  if not pn then
    local c = chans[k]
    if c and c.label then pn = own_panes[c.label:lower()] end
  end
  return pn or PANE
end

local function save_panes()
  local t = {}
  for k, name in pairs(own_panes) do t[#t + 1] = k .. "\t" .. name end
  table.sort(t)
  scrye.store.set("panes", table.concat(t, "\n"))
end

do
  local raw = scrye.store.get("panes")
  if raw then
    for line in raw:gmatch("[^\n]+") do
      local k, name = line:match("^(.-)\t(.+)$")
      if k and k ~= "" then own_panes[k] = name end
    end
  end
end

-- The client's Panes menu (the ▾ beside the Panes button) lists what a plugin publishes
-- as plugin.<id>.panes - the same row shape as the notify report above:
-- label \t detail \t on|off \t the command that flips it. Tells and Party are always
-- offered; any other channel that HAS a pane of its own is listed so it can be put back.
local function publish_pane_state()
  local rows = {}
  local tells = own_panes["tell"] ~= nil
  rows[#rows + 1] = string.format("Tells\ttells in a Tells pane instead of Chats\t%s\tchat pane tells %s",
    tells and "on" or "off", tells and "off" or "on")
  -- party chat: the channel is "ptell" to the feed and "PARTY" to the game
  local pc = find_chan("party")
  local pkey = pc and chan_key(pc.name) or "party"
  local party = pane_for(pkey) ~= PANE
  rows[#rows + 1] = string.format("Party\tparty chat in a pane of its own instead of Chats\t%s\tchat pane party %s",
    party and "on" or "off", party and "off" or "on")
  local others = {}
  for k, name in pairs(own_panes) do
    local c = chans[k]
    local is_party = (k == "party") or (k == pkey) or (c ~= nil and c == pc)
    if k ~= "tell" and not is_party then others[#others + 1] = { k = k, name = name } end
  end
  table.sort(others, function(a, b) return a.name:lower() < b.name:lower() end)
  for _, o in ipairs(others) do
    rows[#rows + 1] = string.format("%s\tin a pane of its own\ton\tchat pane %s off",
      (o.name:gsub("[\t\n]", " ")), (o.k:gsub("[\t\n]", " ")))
  end
  scrye.setState("plugin.3s-chat.panes", table.concat(rows, "\n"))
end

-- ---------------- the game's banner -> the line's tag ------------------------
-- The mud opens a channel line with its own banner, and that banner IS the channel's name
-- as a player knows it. 1.1 threw it away and tagged the line with the feed's name for
-- the channel - its command - and kept a [bracket] that did not happen to spell that
-- command, so party chat read "[ptell] [PARTY] Goran: hi". Now the banner is lifted off
-- the text and becomes the tag: "[PARTY] Goran: hi".
--   banner style:   -~* Viking *~-  /  -^^* Viking Announce *^^-
--   bracket style:  [PARTY]  /  [Viking-Trade]  /  [Corp Notify]
--   speaker style:  Brynhild <Gossip>: yep     -> tag Gossip, text "Brynhild: yep"
-- (On a GMCP session the banner arrives beside the text; the client puts it back in
-- front - MudSession.RaiseGmcpChannel, 20 Dec 2026 - so both feeds hand over one shape.)
-- Returns label|nil, the rest of the text, and whether it was the banner style. A line
-- that is nothing but its banner is left whole. Never asked of a tell: a tell has no
-- banner, and what opens it is a name.
local function split_banner(text)
  local name, rest = text:match("^%-[%~%^]+%*%s*(.-)%s*%*[%~%^]+%-%s*(.*)$")
  if name and #rest > 0 then
    if name ~= "" then return name, rest, true end
    return nil, rest, false
  end
  local br, rest2 = text:match("^%[([%w%-%s]+)%]%s*(.*)$")
  if br and #rest2 > 0 then
    br = trim(br)
    if br ~= "" and #br <= 30 then return br, rest2, false end
  end
  local who, ch, rest3 = text:match("^(%a+) <([%w%-%s]+)>:%s*(.*)$")
  if who and #rest3 > 0 then
    ch = trim(ch)
    if ch ~= "" and #ch <= 30 then return ch, who .. ": " .. rest3, false end
  end
  return nil, text, false
end

-- ---------------- scrollback buffer (survives restarts) ---------------------
-- The capture pane starts empty every run, so we keep the same 100-line tail the
-- MUSHclient version kept and replay it at load. Stored as "stamp\tmark\tchan\ttext";
-- since 1.2.0 the stamp field is "YYYY-MM-DD HH:MM" (a line stored before that has the
-- bare "HH:MM" and simply carries no day).
--
-- 1.2.0: the tail is 'chat history <n>' lines PER PANE - with tells in a pane of their
-- own, a busy channel no longer pushes them out of the history.

local history_max = 100
do
  local h = tonumber(scrye.store.get("history") or "")
  if h and h >= 0 and h <= 1000 then history_max = math.floor(h) end
end
local buffer = {}          -- { {day=, stamp=, mark=, chan=, text=}, ... } oldest first
local buffer_dirty = false

-- The name that opens a line is a link that puts 'tell <name>' in the command bar
-- (prompt=: nothing is sent until you press Enter, so a line that merely LOOKS like it
-- opens with a name costs nothing). "Bob: hi", "Bob tells you: hi", "Bob asks: hi", and
-- for a tell you sent - "To Bob: hi" - the one it went to. The name is letters only, so
-- nothing the MUD sends can write its own markup into the link.
local function with_name_link(text)
  local pre, name = "", nil
  local to = text:match("^To (%a+): ")
  if to then
    pre, name = "To ", to
  else
    name = text:match("^(%a+):") or text:match("^(%a+) %l+ you:") or text:match("^(%a+) %l+:")
  end
  if not name or #name < 2 or #name > 24 then return esc(text) end
  return string.format("%s@{prompt=tell %s}%s@{}%s",
    pre, name:lower(), name, esc(text:sub(#pre + #name + 1)))
end

local function pane_line(e)
  local stamp = (e.stamp ~= "") and string.format("@{dim}%s @{}", esc(e.stamp)) or ""
  local mark  = (e.mark ~= nil and e.mark ~= "") and string.format("@{accent,bold}%s@{}", esc(e.mark)) or ""
  -- the tag is the line's own banner; a line without one wears the channel's label
  local tag = e.tag
  if not tag or tag == "" then
    local c = chans[chan_key(e.chan)]
    tag = c and disp(c) or e.chan
  end
  return string.format("%s%s@{%s}[%s]@{} %s",
    stamp, mark, chancol(e.chan), esc(tag), with_name_link(e.text))
end

-- "2026-12-19" -> "Sat 19 Dec 2026"; anything os.date will not take stays as it is
local function day_label(d)
  local y, m, dd = tostring(d):match("^(%d+)%-(%d+)%-(%d+)$")
  if y then
    local ok, label = pcall(function()
      return os.date("%a %d %b %Y", os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(dd), hour = 12 })
    end)
    if ok and type(label) == "string" and label ~= "" then return label end
  end
  return tostring(d)
end

-- Put a line in its pane. A dim date line goes first wherever the day differs from the
-- line before it in that pane: restored lines carry only HH:MM, so yesterday's read as
-- today's. The first live line into an empty pane gets none (replay = false) - the day it
-- would name is today.
local last_day = {}        -- pane name -> the day of the last line put there
local function show(e, replay)
  local pane = pane_for(e.chan)
  local d = e.day or ""
  if d ~= "" and last_day[pane] ~= d then
    if replay or last_day[pane] ~= nil then
      scrye.capture(pane, string.format("@{dim}---- %s ----@{}", esc(day_label(d))))
    end
    last_day[pane] = d
  end
  scrye.capture(pane, pane_line(e))
end

-- keep the newest history_max lines of each pane (the oldest of a pane goes first)
local function trim_buffer()
  local count = {}
  for _, e in ipairs(buffer) do
    local pn = pane_for(e.chan)
    count[pn] = (count[pn] or 0) + 1
  end
  local i = 1
  while i <= #buffer do
    local pn = pane_for(buffer[i].chan)
    if count[pn] > history_max then
      table.remove(buffer, i)
      count[pn] = count[pn] - 1
    else
      i = i + 1
    end
  end
end

-- the restored lines of one pane, between markers
local function replay_pane(pane, opening)
  local mine = {}
  for _, e in ipairs(buffer) do
    if pane_for(e.chan) == pane then mine[#mine + 1] = e end
  end
  if #mine == 0 then return 0 end
  scrye.capture(pane, string.format(opening, #mine, (#mine == 1) and "" or "s"))
  last_day[pane] = nil
  for _, e in ipairs(mine) do show(e, true) end
  scrye.capture(pane, "@{dim}---- end of restored history ----@{}")
  return #mine
end

local function save_buffer()
  buffer_dirty = false
  local out = {}
  for _, e in ipairs(buffer) do
    -- strip the field separator and newlines so a round trip is lossless
    local function clean(x) return (tostring(x):gsub("[\t\r\n]", " ")) end
    local stamp = ((e.day or "") ~= "") and (e.day .. " " .. e.stamp) or e.stamp
    -- (1.2.0) a fifth field, the line's tag; the text never holds a tab, so a line
    -- stored without one is told apart by its four fields
    out[#out + 1] = table.concat({ clean(stamp), clean(e.mark or ""), clean(e.chan), clean(e.text),
      clean(e.tag or "") }, "\t")
  end
  scrye.store.set("buffer", table.concat(out, "\n"))
end

-- coalesced write-through: chat is bursty, so flush 5 s after the last line
local function mark_buffer_dirty()
  if buffer_dirty then return end
  buffer_dirty = true
  scrye.after(5, function() if buffer_dirty then save_buffer() end end)
end

-- and always flush when the world goes away, so the tail is never lost (the channel
-- line counts ride along - they are not worth a disk write per line)
scrye.onDisconnect(function() if buffer_dirty then save_buffer() end ; save_chans() end)

do
  local b = scrye.store.get("buffer")
  if b and b ~= "" then
    for line in b:gmatch("[^\n]+") do
      local stamp, mark, chan, text, tag = line:match("^(.-)\t(.-)\t(.-)\t(.-)\t(.*)$")
      if not stamp then stamp, mark, chan, text = line:match("^(.-)\t(.-)\t(.-)\t(.*)$") end
      if chan and chan ~= "" then
        local day, hm = stamp:match("^(%d%d%d%d%-%d%d%-%d%d) (.*)$")
        buffer[#buffer + 1] = { day = day or "", stamp = hm or stamp, mark = mark, chan = chan, text = text,
                                tag = tag or "" }
      end
    end
    trim_buffer()          -- the store may be longer than a since-lowered 'chat history'
    -- Chats first, then each pane of its own, each with its own lines
    local panes, seen = { PANE }, { [PANE] = true }
    for _, e in ipairs(buffer) do
      local pn = pane_for(e.chan)
      if not seen[pn] then seen[pn] = true ; panes[#panes + 1] = pn end
    end
    for _, pn in ipairs(panes) do
      replay_pane(pn, "@{dim}---- %d line%s from the previous session ----@{}")
    end
  end
end

local publish_panel   -- defined with the panel below; the feed redraws it on a new channel
local picked = nil    -- lowercased name of the channel the next colour applies to (session-only)

-- ---------------- chat feed -------------------------------------------------

scrye.onChannel(function(chan, text)
  chan = tostring(chan or ""):gsub("[%z\1-\31]", " ")
  text = clean_text(text)
  -- the game's banner comes off the text and becomes this line's tag (never on a tell)
  local label, banner = nil, false
  if not is_tell(chan) then
    local ok, l, rest, b = pcall(split_banner, text)
    if ok and rest then label, text, banner = l, rest, b end
  end

  -- every channel that speaks is listed; the first line from a new one, or a line that
  -- teaches the channel's name, redraws the panel
  local cfg = chan_of(chan, true)
  local learned = (label ~= nil) and learn_label(cfg, label, banner)
  cfg.seen = cfg.seen + 1
  if cfg.seen == 1 or learned then
    save_chans()
    if learned then publish_pane_state() end     -- 'party' may just have found its channel
    if publish_panel then publish_panel() end
  end
  local tag = label or disp(cfg)

  -- your own tell going out is never a reason to buzz you, nor a watch hit (1.2.0)
  local outgoing = is_outgoing(chan, text)

  -- a watched name in the line marks it "*" whatever else is true of the line (1.2.0:
  -- the mark used to be lost when the line notified as a tell or a subscribed channel)
  local hit = false
  if not outgoing then
    local low = text:lower()
    for k in pairs(watches) do
      if has_word(low, k) then hit = true ; break end
    end
  end

  -- Decide once whether this line is worth interrupting someone for, then notify at
  -- most once — a tell from a watched name on a notified channel is still one buzz.
  -- The subscribed channel is asked LAST: it is the one reason with a cooldown, and a
  -- tell or a watched name on that channel must get through while it cools.
  local why = nil
  if outgoing then
    why = nil
  elseif notify_tells and is_tell(chan) then
    why = "tell"
  elseif hit then
    why = "watch"
  elseif subscribed(chan, cfg) and not cooling(chan) then
    why = "channel"
  end

  -- one clock read: the pane's HH:MM (chat-pane specific, independent of the global
  -- ".ts" toggle), the day the date lines go by, and the log's full date+time
  local full, day, stamp = clock()

  -- watched lines carry a leading "*": the original tinted them blue, which a
  -- plain-text capture pane cannot do, but they still need to stand out in scrollback
  local entry = { day = day, stamp = stamp, mark = hit and "*" or "", chan = chan, text = text, tag = tag }
  -- a hidden channel skips the pane and the replay buffer - the log and any notification
  -- it earned still happen, since hiding is about the pane's noise, not the message
  if cfg.show then
    show(entry, false)
    if history_max > 0 then
      buffer[#buffer + 1] = entry
      trim_buffer()
      mark_buffer_dirty()
    end
  end

  -- durable log, one file per character, with the full date+time the original wrote
  if log_on then
    scrye.log(string.format("[%s] [%s] %s%s", full, tag, entry.mark, text))
  end

  if why then
    scrye.notify(string.format("[%s] %s", tag, text))
    if sound_on then scrye.sound("beep") end
  end
end)

-- ---------------- commands --------------------------------------------------

local function note_watching(t)
  scrye.print("watching: " .. (#t > 0 and table.concat(t, ", ") or "(nobody)"))
end

local function chat_watch(name, on)
  name = trim(name)
  local k = name:lower()
  if k == "" then return end
  if on then watches[k] = watches[k] or name else watches[k] = nil end
  note_watching(save_watches())
  publish_notify_state()
end

scrye.addAlias{
  pattern = "^chat watch (.+)$", regex = true,
  run = function(name) chat_watch(name, true) end,
}

scrye.addAlias{
  pattern = "^chat unwatch (.+)$", regex = true,
  run = function(name) chat_watch(name, false) end,
}

scrye.addAlias{
  pattern = "^chat watched$", regex = true,
  run = function() note_watching(watch_list()) end,
}

-- ---------------- notify commands -------------------------------------------

local function note_notifying()
  local t = {}
  for c in pairs(notify_chans) do t[#t + 1] = c end
  table.sort(t)
  scrye.print("notify tells: " .. (notify_tells and "on" or "off"))
  scrye.print("notify sound: " .. (sound_on and "on" or "off"))
  scrye.print("notify channels: " .. (#t > 0 and table.concat(t, ", ") or "(none)")
    .. ((cooldown > 0) and string.format("  (at most one per channel every %d s - chat cooldown <seconds>)", cooldown)
                        or "  (every line - chat cooldown <seconds>)"))
  local w = watch_list()
  scrye.print("watch names: " .. (#w > 0 and table.concat(w, ", ") or "(nobody)"))
end

scrye.addAlias{
  pattern = "^chat notify$", regex = true,
  run = note_notifying,
}

-- bare `chat notify tells` reports the current setting rather than falling through to
-- the channel-subscribe alias below (which used to store a phantom "tells" channel)
scrye.addAlias{
  pattern = "^chat notify tells$", regex = true,
  run = note_notifying,
}

scrye.addAlias{
  pattern = "^chat notify tells (on|off)$", regex = true,
  run = function(state)
    notify_tells = (state:lower() == "on")
    scrye.store.set("notify_tells", notify_tells and "1" or "0")
    note_notifying()
    publish_notify_state()
    if publish_panel then publish_panel() end
  end,
}

-- The beep alone, independent of what notifies: "chat sound off" keeps the phone
-- buzzing and the chat pane marking, it just stops the PC speaker.
scrye.addAlias{
  pattern = "^chat sound$", regex = true,
  run = note_notifying,
}

scrye.addAlias{
  pattern = "^chat sound (on|off)$", regex = true,
  run = function(state)
    sound_on = (state:lower() == "on")
    scrye.store.set("sound", sound_on and "1" or "0")
    note_notifying()
    publish_notify_state()
  end,
}

scrye.addAlias{
  pattern = "^chat notify (?!tells(?:\\s|$))(.+)$", regex = true,
  run = function(chan)
    local c = find_chan(chan)
    notify_chans[c and chan_key(c.name) or trim(chan):lower()] = true
    save_notify_chans()
    note_notifying()
    publish_notify_state()
    if publish_panel then publish_panel() end
  end,
}

-- How often ONE subscribed channel may notify. 0 = every line, as before 1.2.0.
scrye.addAlias{ pattern = "^chat cooldown$", regex = true, run = note_notifying }
scrye.addAlias{
  pattern = "^chat cooldown (\\S+)$", regex = true,
  run = function(v)
    local secs = tonumber(v)
    if not secs or secs < 0 or secs ~= math.floor(secs) or secs > 3600 then
      scrye.print("chat cooldown <seconds> - a whole number from 0 (every line) to 3600")
      return
    end
    cooldown = secs
    last_chan_notify = {}
    scrye.store.set("cooldown", tostring(secs))
    note_notifying()
  end,
}

scrye.addAlias{
  pattern = "^chat unnotify (.+)$", regex = true,
  run = function(chan)
    notify_chans[trim(chan):lower()] = nil
    local c = find_chan(chan)        -- whichever name it was subscribed under
    if c then
      notify_chans[chan_key(c.name)] = nil
      if c.label then notify_chans[c.label:lower()] = nil end
    end
    save_notify_chans()
    note_notifying()
    publish_notify_state()
    if publish_panel then publish_panel() end
  end,
}

-- The pane itself is host-owned, but the saved history is ours to clear.
scrye.addAlias{
  pattern = "^chat clear$", regex = true,
  run = function()
    buffer = {}
    save_buffer()
    scrye.print("saved chat history cleared (the Chats pane itself is managed by Scrye - "
      .. "clear it from the pane).")
  end,
}

-- How many lines of each pane are kept for the next session (1.2.0; it was a fixed 100).
local function note_history()
  scrye.print(string.format("chat history: the last %d line%s of each pane %s kept for the next session"
    .. " (chat history <0-1000>)", history_max, (history_max == 1) and "" or "s", (history_max == 1) and "is" or "are"))
end

scrye.addAlias{ pattern = "^chat history$", regex = true, run = note_history }
scrye.addAlias{
  pattern = "^chat history (\\S+)$", regex = true,
  run = function(v)
    local lines = tonumber(v)
    if not lines or lines < 0 or lines ~= math.floor(lines) or lines > 1000 then
      scrye.print("chat history <lines> - a whole number from 0 (keep none) to 1000")
      return
    end
    history_max = lines
    scrye.store.set("history", tostring(lines))
    trim_buffer()
    save_buffer()
    note_history()
  end,
}

-- The log file, on or off (1.3.0). Off stops the writing; what is in the file stays.
local function note_log()
  scrye.print(log_on
    and "chat log: on - chat and tells are written to the log file, hidden channels too (chat log off stops it)"
    or "chat log: off - nothing is written to the log file (chat log on starts it again)")
end

scrye.addAlias{ pattern = "^chat log$", regex = true, run = note_log }
scrye.addAlias{
  pattern = "^chat log (on|off)$", regex = true,
  run = function(state)
    log_on = (state:lower() == "on")
    scrye.store.set("log", log_on and "1" or "0")
    note_log()
  end,
}

-- ---------------- a pane of its own: commands ----------------------------------

local function note_panes()
  local t = {}
  for k, name in pairs(own_panes) do
    t[#t + 1] = (k == "tell") and (name .. " (tells)") or name
  end
  table.sort(t)
  scrye.print("panes of their own: " .. (#t > 0 and table.concat(t, ", ") or "(none)")
    .. "  - chat pane tells on|off, chat pane <channel> on|off")
end

local function chat_pane(chan, state)
  chan = trim(chan)
  local on = (tostring(state):lower() == "on")
  if chan == "" then return end
  -- a channel may have been given its pane under the feed's name, the game's, or the
  -- name as typed before it ever spoke: all three are looked at, the first is written
  local c = (not is_tell(chan)) and find_chan(chan) or nil
  local key = c and chan_key(c.name) or pane_key(chan)
  local keys = { key }
  if c and c.label then keys[#keys + 1] = c.label:lower() end
  if key ~= "tell" then keys[#keys + 1] = chan:lower() end
  local current
  for _, k in ipairs(keys) do current = current or own_panes[k] end
  local what = (key == "tell") and "tells" or ("[" .. (c and disp(c) or chan) .. "]")
  if not on then
    if not current then scrye.print(what .. " have no pane of their own") ; return end
    local name = current
    for _, k in ipairs(keys) do own_panes[k] = nil end
    save_panes()
    trim_buffer()
    scrye.print(string.format("%s are back in the %s pane (the %s pane is yours to close)", what, PANE, name))
  elseif current then
    scrye.print(string.format("%s already arrive in the %s pane", what, current))
    return
  else
    -- "Tells" for tells; a channel's pane wears the channel's name as the game shows it,
    -- or as typed (first letter raised) when it has not spoken yet
    local name = (key == "tell") and "Tells" or (c and disp(c)) or (chan:sub(1, 1):upper() .. chan:sub(2))
    if name == PANE then name = name .. " channel" end
    own_panes[key] = name
    save_panes()
    -- what the history holds of it moves along, so the new pane does not open empty
    if replay_pane(name, "@{dim}---- %d earlier line%s ----@{}") == 0 then
      scrye.capture(name, string.format("@{dim}---- %s arrive here from now on ----@{}", esc(what)))
    end
    scrye.print(string.format("%s now arrive in a pane of their own, %s, instead of %s ('chat pane %s off' undoes it)",
      what, name, PANE, (key == "tell") and "tells" or chan))
  end
  publish_pane_state()
  if publish_panel then publish_panel() end
end

scrye.addAlias{ pattern = "^chat pane$", regex = true, run = note_panes }
scrye.addAlias{ pattern = "^chat pane (.+?)\\s+(on|off)$", regex = true,
  run = function(chan, state) chat_pane(chan, state) end }

-- ---------------- channels: show / hide / colour ------------------------------

local function note_channels()
  if #chan_order == 0 then scrye.print("no channel has spoken yet") ; return end
  scrye.print("channels seen (chat show|hide <channel>, chat color <channel> <name|#hex|->):")
  for _, k in ipairs(chan_order) do
    local c = chans[k]
    scrye.print(string.format("  @{%s}[%s]@{}%s  %s  %s%s  (%d line%s)",
      chancol(c.name), esc(disp(c)),
      (c.label and c.label:lower() ~= chan_key(c.name)) and ("  @{dim}" .. esc(c.name) .. "@{}") or "",
      c.show and "shown" or "@{warning}hidden@{}",
      esc(chancol(c.name)), c.color and "" or " (default)",
      c.seen, c.seen == 1 and "" or "s"))
  end
end

-- hide / show / color act on a channel that HAS spoken: creating one from the argument
-- meant a typo ('chat hide gammers') sat on the panel for ever (1.2.0)
local function known_chan(chan)
  local c = find_chan(chan)
  if not c then
    scrye.print("no channel called '" .. trim(chan) .. "' has spoken yet ('chat channels' lists them)")
  end
  return c
end

local function chat_show(chan, on)
  local c = known_chan(chan)
  if not c then return end
  c.show = on
  save_chans()
  scrye.print(string.format("[%s] is now %s in the Chats pane%s", disp(c),
    on and "shown" or "hidden", on and "" or " (still logged; a notify on it still fires)"))
  if publish_panel then publish_panel() end
end

local function chat_color(chan, value)
  local c = known_chan(chan)
  if not c then return end
  if value == "-" or value == "default" or value == "" then
    c.color = nil
    save_chans()
    scrye.print(string.format("@{%s}[%s]@{} back to its default colour (%s)", chancol(c.name), esc(disp(c)), chancol(c.name)))
  else
    local col = parse_color(value)
    if not col then
      scrye.print("not a colour: '" .. value .. "' - a name (" .. table.concat(NAMED_ORDER, ", ")
        .. "), a theme token (dim, accent, info, success, warning, error) or #RRGGBB")
      return
    end
    c.color = col
    save_chans()
    scrye.print(string.format("@{%s}[%s]@{} is now %s", col, esc(disp(c)), col))
  end
  if publish_panel then publish_panel() end
end

-- Take a channel off the list: its colour and its hidden/shown choice go with it. Should
-- it ever speak again it is listed afresh, shown, in its default colour.
local function chat_forget(chan)
  local c = known_chan(chan)
  if not c then return end
  local k = chan_key(c.name)
  chans[k] = nil
  for i = #chan_order, 1, -1 do
    if chan_order[i] == k then table.remove(chan_order, i) end
  end
  if picked == k then picked = nil end
  save_chans()
  scrye.print(string.format("[%s] is off the channel list (it is listed again if it speaks)", disp(c)))
  if publish_panel then publish_panel() end
end

scrye.addAlias{ pattern = "^chat channels$", regex = true, run = note_channels }
scrye.addAlias{ pattern = "^chat forget (.+)$", regex = true, run = chat_forget }
scrye.addAlias{ pattern = "^chat show (.+)$", regex = true, run = function(chan) chat_show(chan, true) end }
scrye.addAlias{ pattern = "^chat hide (.+)$", regex = true, run = function(chan) chat_show(chan, false) end }
scrye.addAlias{ pattern = "^chat colou?r (.+?)\\s+(\\S+)$", regex = true,
  run = function(chan, value) chat_color(chan, value) end }
scrye.addAlias{ pattern = "^chat colou?rs$", regex = true, run = function()
  local parts = {}
  for _, n in ipairs(NAMED_ORDER) do parts[#parts + 1] = string.format("@{%s}%s@{}", NAMED[n], n) end
  scrye.print("colours by name: " .. table.concat(parts, " "))
  scrye.print("theme tokens: @{dim}dim@{} @{accent}accent@{} @{info}info@{} @{success}success@{} @{warning}warning@{} @{error}error@{}   or any #RRGGBB")
end }

-- ---------------- the panel ---------------------------------------------------
-- Two columns, the Trade tab's way: click a channel on the left to PICK it, then click a
-- colour on the right to paint it. Each channel line also carries its own hide/show
-- link. Every click is a plain click= (no menus): a menu listing sixteen colours ran
-- past the markup's 512-character spec cap and rendered as raw text (3 Sep, live), and
-- click= is what the companion can tap anyway.

-- since API 1.28 a panel may live inside a capture pane
local IN_PANE = (function()
  local maj, min = tostring(scrye.api or ""):match("^(%d+)%.(%d+)")
  maj, min = tonumber(maj), tonumber(min)
  return maj ~= nil and (maj > 1 or (maj == 1 and min >= 28))
end)()

-- On a Scrye with plugin API 1.26 the dim line over the two columns is a section heading
-- with the picked channel as its note. The columns stay text: a channel line carries four
-- links of its own, which a drawn row has no room for.
local RICH = (function()
  local maj, min = tostring(scrye.api or ""):match("^(%d+)%.(%d+)")
  maj, min = tonumber(maj), tonumber(min)
  return maj ~= nil and (maj > 1 or (maj == 1 and min >= 26))
end)()

local function panel_channel_line(c)
  local k = chan_key(c.name)
  local is_picked = (picked == k)
  local toggle = c.show and ("@{dim,click=chat hide " .. c.name .. "}hide@{}")
                        or ("@{warning,click=chat show " .. c.name .. "}show@{}")
  -- (1.2.0) 'pane': dim while the channel shares Chats, accent once it has its own
  local own = pane_for(c.name) ~= PANE
  local pane = own and ("@{accent,click=chat pane " .. c.name .. " off}pane@{}")
                    or ("@{dim,click=chat pane " .. c.name .. " on}pane@{}")
  -- (1.2.0) 'notify' is a switch, not a tag: dim = this channel does not notify, accent =
  -- it does. The tell line switches tell notifications, which are their own setting.
  local notify
  if is_tell(c.name) then
    notify = notify_tells and "@{accent,click=chat notify tells off}notify@{}"
                           or "@{dim,click=chat notify tells on}notify@{}"
  else
    notify = subscribed(c.name, c) and ("@{accent,click=chat unnotify " .. c.name .. "}notify@{}")
                              or ("@{dim,click=chat notify " .. c.name .. "}notify@{}")
  end
  return string.format("%s@{%s%s,click=chat pick %s}[%s]@{} %s %s %s",
    is_picked and "@{accent,bold}>@{}" or " ",
    chancol(c.name), is_picked and ",bold" or "", c.name, esc(disp(c)),
    toggle, pane, notify)
end

local function panel_colour_lines()
  local L = {}
  if IN_PANE then
    -- three to a line, in columns: the padding stands outside the link
    local row = {}
    local function put(spec, name, value)
      row[#row + 1] = string.format("@{%s,click=chat paint %s}%s@{}%s", spec, value or name, name,
        string.rep(" ", 9 - #name))
      if #row == 3 then L[#L + 1] = (table.concat(row):gsub("%s+$", "")) ; row = {} end
    end
    for _, n in ipairs(NAMED_ORDER) do put(NAMED[n], n) end
    for _, t in ipairs({ "dim", "accent", "info", "success", "warning", "error" }) do put(t, t) end
    put("dim", "default", "-")
    if #row > 0 then L[#L + 1] = (table.concat(row):gsub("%s+$", "")) end
    return L
  end
  for _, n in ipairs(NAMED_ORDER) do
    L[#L + 1] = string.format("@{%s,click=chat paint %s}%s@{}", NAMED[n], n, n)
  end
  L[#L + 1] = ""
  for _, t in ipairs({ "dim", "accent", "info", "success", "warning", "error" }) do
    L[#L + 1] = string.format("@{%s,click=chat paint %s}%s@{}", t, t, t)
  end
  L[#L + 1] = ""
  L[#L + 1] = "@{dim,click=chat paint -}default@{}"
  return L
end

publish_panel = function()
  local L = {}
  if #chan_order == 0 then
    L[1] = "@{dim}no channel has@{}"
    L[2] = "@{dim}spoken yet@{}"
  else
    for _, k in ipairs(chan_order) do L[#L + 1] = panel_channel_line(chans[k]) end
  end
  scrye.setState("plugin.3s-chat.channels", table.concat(L, "\n"))
  scrye.setState("plugin.3s-chat.colours", table.concat(panel_colour_lines(), "\n"))
  local pc = picked and chans[picked]
  scrye.setState("plugin.3s-chat.picked",
    pc and string.format("picked: @{%s}[%s]@{} - click a colour", chancol(pc.name), esc(disp(pc)))
       or "click a channel, then a colour")
  if RICH then
    scrye.setState("plugin.3s-chat.r.picked",
      pc and ("picked " .. tostring(disp(pc)):gsub("[\t\r\n]", " ") .. " - now click a colour") or "click a channel, then a colour")
  end
end

local function chat_pick(chan)
  local c = find_chan(chan)
  if not c then scrye.print("no channel called '" .. tostring(chan) .. "' has spoken yet") ; return end
  picked = chan_key(c.name)
  publish_panel()
end

local function chat_paint(value)
  local c = picked and chans[picked]
  if not c then scrye.print("pick a channel first (click one on the Chat panel, or 'chat pick <channel>')") ; return end
  chat_color(c.name, value)
end

scrye.addAlias{ pattern = "^chat pick (.+)$", regex = true, run = chat_pick }
scrye.addAlias{ pattern = "^chat paint (\\S+)$", regex = true, run = chat_paint }

scrye.addPanel{
  title = "Chat",
  width = IN_PANE and 460 or 320,
  accent = "#4BE4FF",
  pane = PANE,          -- (1.3.0) inside the Chats pane, behind its gear; ignored before API 1.28
  solo = true,          -- (1.1.3) never a page of a book: chat you type into stays in view
  widgets = {
    RICH and { type = "section", text = "Channels", bind = "plugin.3s-chat.r.picked" }
          or { type = "label", bind = "plugin.3s-chat.picked", color = "dim" },
    { type = "row", widgets = {
        { type = "text", bind = "plugin.3s-chat.channels" },
        { type = "text", bind = "plugin.3s-chat.colours" },
    } },
    { type = "input", text = "chat", bind = "plugin.3s-chat.cmd",
      onSubmit = function(text)
        -- "hide gamers", "color party lime", "color party #1a2b3c": the same verbs,
        -- without typing 'chat ' - and the one way to reach a channel with a space in
        -- its name, since 'color' here takes the LAST word as the colour
        text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if text == "" then return end
        local verb, rest = text:match("^(%S+)%s*(.*)$")
        verb = (verb or ""):lower()
        if verb == "hide" and rest ~= "" then chat_show(rest, false)
        elseif verb == "show" and rest ~= "" then chat_show(rest, true)
        elseif (verb == "color" or verb == "colour") then
          local ch, v = rest:match("^(.-)%s+(%S+)$")
          if ch then chat_color(ch, v) else scrye.print("color <channel> <name|#hex|->") end
        else scrye.print("hide <channel> | show <channel> | color <channel> <name|#hex|->") end
        scrye.setState("plugin.3s-chat.cmd", "")
      end },
  },
}

-- ---------------- chat relayed from another open world -----------------------
-- API 1.10. A tell to a character on a different MUD is drawn inline in whichever tab
-- is in front, which means it scrolls away; putting it in the pane too is the whole
-- point of the pane. It is deliberately NOT run through the onChannel path above:
--
--   * no notify -- the world it came from already decided whether to buzz you, and
--     a second notification for one message is worse than none,
--   * no chat log -- another MUD's chat does not belong in this world's log file,
--   * no restore buffer -- replaying foreign lines into this world's pane on a later
--     session would be confusing, and they are still in their own world's history.
--
-- What it does get: the same timestamp, the same escaping, and the source world in
-- place of the channel colour block, so it reads as "from elsewhere" at a glance.
scrye.onRelay(function(world, chan, text)
  world = tostring(world or ""):gsub("[%z\1-\31]", " ")
  chan  = tostring(chan  or ""):gsub("[%z\1-\31]", " ")
  text  = clean_text(text)     -- 1.2.0: the server's wrap is joined here as well

  -- the other world's banner names the channel there, as it does here
  local theirs = nil
  if not is_tell(chan) then
    local ok, l, rest = pcall(split_banner, text)
    if ok and rest then theirs, text = l, rest end
  end

  local _, _, stamp = clock()

  -- "12:04 [Aardwolf] Bob: hi" for a tell, "12:04 [Aardwolf/Guild] ..." for a channel
  local label = is_tell(chan) and world or (world .. "/" .. (theirs or chan))
  -- a tell relayed from another world goes where this world's tells go (1.2.0)
  scrye.capture(is_tell(chan) and own_panes["tell"] or PANE, string.format("%s@{dim}[%s]@{} %s",
    (stamp ~= "") and string.format("@{dim}%s @{}", esc(stamp)) or "",
    esc(label), esc(text)))
end)

-- ---------------- commands the pane makes unnecessary ------------------------
-- These were window controls in MUSHclient. Consume them with an explanation rather
-- than letting them fall through to the MUD as unrecognised commands.
local WINDOW_CMDS = {
  { "^chatwin$",             "the Chats pane is managed by Scrye - show or hide it from the HUD." },
  { "^chatup$",              "the Chats pane scrolls natively - use the mouse wheel or Page Up." },
  { "^chatdown$",            "the Chats pane scrolls natively - use the mouse wheel or Page Down." },
  { "^chatend$",             "the Chats pane follows new lines automatically." },
  { "^chatsize(?: .*)?$",    "the Chats pane is sized by the HUD layout, not by the plugin." },
}
for _, c in ipairs(WINDOW_CMDS) do
  local msg = c[2]
  scrye.addAlias{ pattern = c[1], regex = true, run = function() scrye.print(msg) end }
end

-- ---------------- help, and usage for a command typed wrong -------------------
-- 1.2.0. Until now anything the aliases above did not match went to the MUD as a command:
-- 'chat watch' with no name, 'chat color party' with no colour. HELP is the one table both
-- the listing and the usage line read. A first word that is NOT one of ours ('chat hello')
-- still goes to the MUD on purpose - this plugin loads on every world, and on some MUDs
-- 'chat' is a channel.
local HELP = {
  { "watch",    "chat watch <name>",                     "mark, notify and beep when the name is said" },
  { "unwatch",  "chat unwatch <name>",                   "stop watching it" },
  { "watched",  "chat watched",                          "list the watched names" },
  { "notify",   "chat notify [<channel> | tells on|off]", "show the settings / subscribe a channel / tells" },
  { "unnotify", "chat unnotify <channel>",               "unsubscribe a channel" },
  { "cooldown", "chat cooldown [<seconds>]",             "least time between two notifications from one channel" },
  { "sound",    "chat sound [on|off]",                   "the PC beep" },
  { "channels", "chat channels",                         "every channel that has spoken" },
  { "hide",     "chat hide <channel>",                   "take it out of the pane (still logged)" },
  { "show",     "chat show <channel>",                   "put it back" },
  { "color",    "chat color <channel> <name|#hex|->",    "paint its [tag]; - is the default" },
  { "colors",   "chat colors",                           "the colours by name" },
  { "forget",   "chat forget <channel>",                 "take it off the channel list" },
  { "pane",     "chat pane [tells|<channel> on|off]",    "a pane of its own for tells or a channel, instead of Chats" },
  { "history",  "chat history [<lines>]",                "lines of each pane kept for the next session" },
  { "log",      "chat log [on|off]",                     "write chat to the log file" },
  { "pick",     "chat pick <channel>",                   "choose the channel 'chat paint' colours" },
  { "paint",    "chat paint <name|#hex|->",              "colour the picked channel" },
  { "clear",    "chat clear",                            "clear the history replayed at load (not the log)" },
  { "help",     "chat help",                             "this list" },
}

local function chat_help()
  scrye.print("3S Chat commands:")
  for _, h in ipairs(HELP) do
    if h[1] ~= "pick" and h[1] ~= "paint" then      -- the panel's clicks; usage only
      scrye.print(string.format("  @{accent}%s@{}  @{dim}%s@{}", esc(h[2]), esc(h[3])))
    end
  end
end

local function chat_usage(verb)
  verb = tostring(verb or ""):lower():gsub("colour", "color")
  for _, h in ipairs(HELP) do
    if h[1] == verb then scrye.print("usage: " .. h[2] .. "  - " .. h[3]) ; return end
  end
  chat_help()
end

scrye.addAlias{ pattern = "^chat$", regex = true, run = chat_help }
scrye.addAlias{ pattern = "^chat help$", regex = true, run = chat_help }

-- One of our first words in a shape none of the aliases above takes. The lookahead is the
-- list of every shape that IS taken, so this alias and those never both match one input -
-- keep the two in step when an alias is added or changed.
local TAKEN = table.concat({
  "(?:watch|unwatch|unnotify|show|hide|pick|forget) .+",
  "watched", "clear", "channels", "help", "colou?rs",
  "notify", "notify tells", "notify tells (?:on|off)", "notify (?!tells(?:\\s|$)).+",
  "sound", "sound (?:on|off)",
  "cooldown", "cooldown \\S+",
  "history", "history \\S+",
  "log", "log (?:on|off)",
  "pane", "pane .+?\\s+(?:on|off)",
  "colou?r .+?\\s+\\S+",
  "paint \\S+",
}, "|")
scrye.addAlias{
  pattern = "^chat (?!(?:" .. TAKEN .. ")$)"
    .. "(watch|unwatch|watched|notify|unnotify|cooldown|sound|channels|hide|show|colou?rs?|forget|pane|history|log|pick|paint|clear|help)"
    .. "(?: .*)?$",
  regex = true,
  run = function(verb) chat_usage(verb) end,
}

-- seed the Companion panel's report with whatever the store restored
publish_notify_state()
publish_pane_state()
publish_panel()
