-- Harness for 3s-chat (1.1.1, 3 Sep 2026; 1.2.0, 20 Dec 2026): the pane you shape. Channel lines are the
-- shape the MIP/GMCP feed hands scrye.onChannel - a channel name and the text after the
-- server's own banner.
--
-- What this file protects: a hidden channel stays out of the pane and the replay
-- buffer but is still logged and still notifies when subscribed; a colour given by
-- name, token or hex paints the [tag] and survives a reload; a bad colour is refused
-- and changes nothing; the built-in map stays the default; the panel lists every
-- channel that has spoken with click/menu markup that runs the same aliases; and the
-- 1.0 behaviours (watch, notify, banner strip, restore) still hold.
--
--   lua5.4 chat_test.lua      (from anywhere; tests/plugins/run.sh runs them all, as CI does)
--
-- Mutants killed (3 Sep): hide ignored by the pane (4), hide also silencing the log (1),
-- own colour not consulted (11), colour not persisted (2), hide not persisted (1), any
-- colour accepted (2), the hide link inverted (2), paint ignoring the pick (2).
--
-- 1.2.0 (20 Dec 2026), sections 9-15: your own outgoing tell is silent; a watched name is
-- a whole word, one entry whatever its case, and marks the line even when the line
-- notified as a tell; a relayed line has its wrap joined; 'chat' / 'chat help' and the
-- usage answer for a command typed wrong; hide / show / color refuse a channel that never
-- spoke and 'chat forget' unlists one; a subscribed channel's cooldown.
-- Sections 16-18: the name opening a line is a prompt= link to 'tell <name>'; the history
-- is 'chat history <n>' lines a pane with a date line where the day changes; tells or a
-- channel in a pane of their own ('chat pane ... on|off') instead of Chats.
-- Section 19: the panel's 'notify' is a switch per channel (tells: 'chat notify tells').
-- Section 20: the [tag] is the game's banner for the line; the channel learns its name
-- from it and answers to either name.
-- Section 21: the plugin.3s-chat.panes rows behind the client's Panes menu.
-- Mutants killed (20 Dec, 15 of 15): outgoing tell notifying (4), substring watch (6), case
-- kept apart (9), old store not folded (3), mark only on a watch reason (1), relay not
-- joined (1), help silent (1), usage silent (5), unknown channel created (6), forget
-- keeping the channel (3) or the pick (1), no cooldown (6), cooldown holding a watched
-- name (2), cooldown not saved (1), one cooldown for all channels (3). The usage alias's
-- .NET lookahead is not something this file can run: it was checked apart, against the
-- plugin's 33 registered patterns (76 inputs, each taken by exactly the alias meant).
-- Sections 16-18, 14 of 15 killed: no name link, a link on any first word, the rest of a
-- linked line unescaped, no date line, a date line on the first live line, the day not
-- stored, a fixed history, history not saved, one history for all panes, the pane choice
-- ignored / not saved / not undone, a relayed tell left in Chats, the panel's pane link
-- stuck. The survivor is equivalent: storing a line at 'chat history 0' is undone by the
-- trim that follows it.
-- Section 19, 6 of 6: the switch stuck off, the tell line treated as a channel or blind
-- to the tells setting, no panel redraw on notify / unnotify / notify tells.
-- Section 20, 22 of 22: the banner not the tag, the name never learned, a bracket taken
-- only when it spells the channel, a bracket of any length, a tell split, the longer or
-- the bracket name winning, the name / its rank / a line's tag not stored, no lookup by
-- the game's name, defaults / notify / pane blind to it, the log and the notification
-- by the feed's name, a relayed banner kept, 'chat channels' hiding the feed's name.

local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGIN = HERE .. "../../src/Scrye.App/plugins/3s-chat/main.lua"

local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end

-- ---- a small JSON codec (the channel settings round-trip through scrye.json) ----
local function encode(v)
  local t = type(v)
  if t == "number" then return tostring(v) end
  if t == "boolean" then return tostring(v) end
  if t == "nil" then return "null" end
  if t == "string" then return '"' .. v:gsub('[\\"]', '\\%0'):gsub('\n', '\\n') .. '"' end
  local n = 0
  for _ in pairs(v) do n = n + 1 end
  if n == #v and n > 0 then
    local out = {}
    for _, x in ipairs(v) do out[#out + 1] = encode(x) end
    return "[" .. table.concat(out, ",") .. "]"
  end
  if n == 0 then return "[]" end
  local out = {}
  for k, val in pairs(v) do out[#out + 1] = encode(tostring(k)) .. ":" .. encode(val) end
  return "{" .. table.concat(out, ",") .. "}"
end
local decode
do
  local pos, src
  local function ws() pos = src:find("[^ \t\r\n]", pos) or #src + 1 end
  local function value()
    ws()
    local c = src:sub(pos, pos)
    if c == "{" then
      local t = {} ; pos = pos + 1 ; ws()
      if src:sub(pos, pos) == "}" then pos = pos + 1 ; return t end
      while true do
        ws() ; local k = value() ; ws() ; pos = pos + 1
        t[k] = value() ; ws()
        local d = src:sub(pos, pos) ; pos = pos + 1
        if d == "}" then return t end
      end
    elseif c == "[" then
      local t = {} ; pos = pos + 1 ; ws()
      if src:sub(pos, pos) == "]" then pos = pos + 1 ; return t end
      while true do
        t[#t + 1] = value() ; ws()
        local d = src:sub(pos, pos) ; pos = pos + 1
        if d == "]" then return t end
      end
    elseif c == '"' then
      local out, i = {}, pos + 1
      while true do
        local ch = src:sub(i, i)
        if ch == "\\" then out[#out + 1] = src:sub(i + 1, i + 1) ; i = i + 2
        elseif ch == '"' then pos = i + 1 ; return table.concat(out)
        else out[#out + 1] = ch ; i = i + 1 end
      end
    else
      local lit = src:match("^%-?%d+%.?%d*", pos)
      if lit then pos = pos + #lit ; return tonumber(lit) end
      lit = src:match("^%a+", pos) ; pos = pos + #(lit or "")
      if lit == "true" then return true elseif lit == "false" then return false end
      return nil
    end
  end
  decode = function(s)
    if type(s) ~= "string" then return nil end
    src, pos = s, 1
    local ok, v = pcall(value)
    return ok and v or nil
  end
end

-- ---- the client ----
local printed, captured, logged, notified, sounds, aliases, chan_hooks, relay_hooks, disc_hooks
local store, state, panel, timers, next_id
local function fresh_client(keep_store)
  printed, captured, logged, notified, sounds = {}, {}, {}, {}, {}
  aliases, chan_hooks, relay_hooks, disc_hooks = {}, {}, {}, {}
  state, panel, timers, next_id = {}, nil, {}, 0
  if not keep_store then store = {} end
  scrye = {
    id = "3s-chat",
    api = HOST_API,          -- nil for the suite: a host older than the drawn widgets
    print = function(x) printed[#printed + 1] = tostring(x) end,
    capture = function(pane, text) captured[#captured + 1] = { pane = pane, text = tostring(text) } end,
    log = function(x) logged[#logged + 1] = tostring(x) end,
    notify = function(x) notified[#notified + 1] = tostring(x) end,
    sound = function(x) sounds[#sounds + 1] = tostring(x) end,
    json = { encode = encode, decode = decode },
    store = { get = function(k) return store[k] end, set = function(k, v) store[k] = tostring(v) end,
              delete = function(k) store[k] = nil end },
    onChannel = function(fn) chan_hooks[#chan_hooks + 1] = fn end,
    onRelay = function(fn) relay_hooks[#relay_hooks + 1] = fn end,
    onDisconnect = function(fn) disc_hooks[#disc_hooks + 1] = fn end,
    addAlias = function(a) aliases[#aliases + 1] = a end,
    addPanel = function(pn) panel = pn end,
    setState = function(k, v) state[k] = v end,
    getState = function(k) return state[k] end,
    after = function(_, fn) next_id = next_id + 1; timers[next_id] = fn; return next_id end,
    cancel = function(id) timers[id] = nil end,
  }
end
local function load_plugin() dofile(PLUGIN) end
local function chat(chan, text) for _, fn in ipairs(chan_hooks) do fn(chan, text) end end
local function alias(cmd)
  -- the plugin registers Lua-regex-looking patterns for the .NET engine; drive them by
  -- matching the few shapes it uses
  for _, a in ipairs(aliases) do
    local pat = a.pattern
    -- the usage fallback is one .NET lookahead over every taken shape; it is driven
    -- below, after every real alias has had its chance
    if pat:find("(?!(?:", 1, true) then goto continue end
    local lua = pat:gsub("%(%?!tells%(%?:\\s|%$%)%)", ""):gsub("\\S", "%%S"):gsub("\\s", "%%s")
                  :gsub("%(%.%+%?%)", "(.-)"):gsub("%(%.%+%)", "(.+)"):gsub("%(on|off%)", "(%%a+)")
    -- Lua has no '?' on a group: expand "colou?r" by hand
    lua = lua:gsub("colou%?r", "colou?r")
    local ok, a1, a2 = pcall(string.match, cmd, lua)
    if ok and a1 then
      if pat:find("%(%?!tells") and cmd:match("^chat notify tells") then a1 = nil end
      if a1 then a.run(a1, a2) ; return true end
    end
    ::continue::
  end
  -- nothing took it: one of the plugin's own first words gets the usage fallback, any
  -- other first word passes through to the MUD (false)
  local verb = cmd:match("^chat (%a+)")
  local ours = { watch = 1, unwatch = 1, watched = 1, notify = 1, unnotify = 1, cooldown = 1, sound = 1,
    channels = 1, hide = 1, show = 1, color = 1, colour = 1, colors = 1, colours = 1, forget = 1,
    pick = 1, paint = 1, clear = 1, help = 1, pane = 1, history = 1, log = 1 }
  if verb and ours[verb] and (cmd == "chat " .. verb or cmd:sub(#verb + 6, #verb + 6) == " ") then
    for _, a in ipairs(aliases) do
      if a.pattern:find("(?!(?:", 1, true) then a.run(verb) ; return true end
    end
  end
  return false
end
local function fire_timers() local t = timers ; timers = {} ; for _, fn in pairs(t) do fn() end end
local function said(pat) for _, l in ipairs(printed) do if l:find(pat, 1, true) then return true end end return false end
local function pane_has(pat) for _, c in ipairs(captured) do if c.text:find(pat, 1, true) then return true end end return false end
local function panel_text() return tostring(state["plugin.3s-chat.channels"] or "") end

-- ============================================================
-- 1. the 1.0 behaviours still hold
fresh_client() ; load_plugin()
check(panel ~= nil and panel.title == "Chat", "a Chat panel is registered")
check(panel ~= nil and panel.solo == true, "the Chat panel stays out of books (solo, host API 1.22)")
check(tostring(state["plugin.3s-chat.channels"]):find("no channel has", 1, true) ~= nil, "before any chat the panel says so")
chat("Party", "-~* Party *~- Goran: hello")
check(pane_has("@{#93F64E}[Party]@{} @{prompt=tell goran}Goran@{}: hello"), "a Party line lands in the pane in Party's default colour, banner stripped")
check(#logged == 1 and logged[1]:find("[Party] Goran: hello", 1, true), "...and in the log")
chat("Tell", "Stabby tells you: hi")
check(#notified == 1, "a tell notifies")
check(pane_has("@{#4BE4FF}[Tell]@{}"), "...in the tell colour")

-- 2. every channel that speaks is listed on the panel in its colour, with a click that
--    PICKS it and a hide/show link; the colour column paints the picked channel
local function chan_col_text() return tostring(state["plugin.3s-chat.channels"] or "") end
local function colour_col_text() return tostring(state["plugin.3s-chat.colours"] or "") end
check(chan_col_text():find("@{#93F64E,click=chat pick Party}[Party]@{}", 1, true) ~= nil, "panel: Party wears its colour and a click picks it")
check(chan_col_text():find("@{dim,click=chat hide Party}hide@{}", 1, true) ~= nil, "panel: ...with a hide link beside it")
check(colour_col_text():find("@{#DEB218,click=chat paint gold}gold@{}", 1, true) ~= nil, "panel: the colour column offers gold in gold")
check(colour_col_text():find("@{dim,click=chat paint -}default@{}", 1, true) ~= nil, "panel: ...and default")
check(tostring(state["plugin.3s-chat.picked"]):find("click a channel, then a colour", 1, true) ~= nil, "panel: the hint before a pick")
-- every markup spec on the panel is under the 512-character cap that rendered 1.1.0's
-- menus as raw text (3 Sep, live)
do
  local longest = 0
  for spec in (chan_col_text() .. "\n" .. colour_col_text()):gmatch("@{([^}]*)}") do
    if #spec > longest then longest = #spec end
  end
  check(longest <= 200, "panel: the longest markup spec is well under the 512 cap (" .. longest .. ")")
end
clear = function() printed = {} end
clear() ; alias("chat paint gold")
check(said("pick a channel first"), "paint with nothing picked says so")
alias("chat pick Party")
check(tostring(state["plugin.3s-chat.picked"]):find("picked: @{#93F64E}[Party]@{}", 1, true) ~= nil, "pick: the hint names the picked channel")
check(chan_col_text():find("@{accent,bold}>@{}@{#93F64E,bold,click=chat pick Party}", 1, true) ~= nil, "pick: the picked channel is marked and bold")
alias("chat paint gold")
captured = {}
chat("Party", "Goran: painted")
check(pane_has("@{#DEB218}[Party]@{}"), "paint: the picked channel takes the colour")
check(chan_col_text():find("@{#DEB218,bold,click=chat pick Party}", 1, true) ~= nil, "paint: ...and the panel redraws in it")
alias("chat paint -")
-- the pick is what gets painted, not the first channel in the list
alias("chat pick Tell")
alias("chat paint lime")
captured = {}
chat("Tell", "Stabby tells you: lime?") ; chat("Party", "Goran: still default?")
check(pane_has("@{#93F64E}[Tell]@{}") and pane_has("@{#93F64E}[Party]@{}") and not pane_has("@{#4BE4FF}[Tell]@{}"),
  "paint: the PICKED channel (Tell, second in the list) is painted, Party keeps its default")
alias("chat paint -") ; alias("chat pick Party")
clear() ; alias("chat pick Nobody")
check(said("no channel called 'Nobody'"), "pick: an unknown channel is refused")
clear() ; alias("chat channels")
check(said("[Party]") and said("[Tell]") and said("shown"), "chat channels lists both, shown")

-- 3. HIDE: the channel leaves the pane and the replay buffer; the log and a subscribed
--    notify are untouched
captured, logged, notified = {}, {}, {}
alias("chat hide Party")
check(said("[Party] is now hidden"), "hide: says so")
chat("Party", "Goran: still talking")
check(#captured == 0, "hide: the line is NOT captured")
check(#logged == 1, "hide: ...but it is logged")
alias("chat notify party")
notified = {}
chat("Party", "Goran: notify me")
check(#notified == 1, "hide: a subscribed notify still fires on a hidden channel")
check(chan_col_text():find("@{warning,click=chat show Party}show@{}", 1, true) ~= nil, "hide: the panel's link now SHOWS it")
fire_timers()                                  -- the buffer flush
check(not tostring(store["buffer"] or ""):find("still talking", 1, true), "hide: hidden lines are not in the replay buffer")
alias("chat unnotify party")
alias("chat show Party")
captured = {}
chat("Party", "Goran: back")
check(#captured == 1, "show: the line is captured again")

-- 4. COLOUR: by name, by token, by hex; a bad value refused; reset to default
alias("chat color Party gold")
captured = {}
chat("Party", "Goran: golden")
check(pane_has("@{#DEB218}[Party]@{}"), "color: 'gold' paints the tag #DEB218")
check(chan_col_text():find("@{#DEB218,bold,click=chat pick Party}", 1, true) ~= nil, "color: the panel wears it (still picked, so bold)")
alias("chat colour Party #1a2b3c")
captured = {}
chat("Party", "Goran: hex")
check(pane_has("@{#1A2B3C}[Party]@{}"), "colour: a hex is accepted (and upper-cased), British spelling too")
alias("chat color Party info")
captured = {}
chat("Party", "Goran: token")
check(pane_has("@{info}[Party]@{}"), "color: a theme token is accepted")
clear() ; captured = {}
alias("chat color Party purple-ish")
check(said("not a colour"), "color: a bad value is refused with the choices")
chat("Party", "Goran: unchanged")
check(pane_has("@{info}[Party]@{}"), "color: ...and changes nothing")
alias("chat color Party -")
captured = {}
chat("Party", "Goran: default again")
check(pane_has("@{#93F64E}[Party]@{}"), "color: '-' puts the default back")

-- 4b. a channel with no built-in colour takes 'dim', and can be given one
chat("Gossip", "Bob: psst")
check(pane_has("@{dim}[Gossip]@{}"), "an unknown channel is dim by default")
alias("chat color Gossip rose")
captured = {}
chat("Gossip", "Bob: again")
check(pane_has("@{#D855B8}[Gossip]@{}"), "...and takes a colour like any other")

-- 4c. a channel with a space in its name is reachable by command: the colour is the LAST word
chat("Viking Trade", "Goran: selling")
alias("chat color Viking Trade teal")
captured = {}
chat("Viking Trade", "Goran: teal?")
check(pane_has("@{#0B9DB3}[Viking Trade]@{}"), "a two-word channel is coloured by command (last word = colour)")
alias("chat hide Viking Trade")
captured = {}
chat("Viking Trade", "Goran: hidden?")
check(#captured == 0, "...and hidden by command")
alias("chat show Viking Trade")

-- 5. it all survives a reload: hidden stays hidden, the colour stays, the list stays
alias("chat hide Tell")
alias("chat color Party cyan")
for _, fn in ipairs(disc_hooks) do fn() end     -- a disconnect flushes the counts
fresh_client(true) ; load_plugin()
check(chan_col_text():find("[Party]", 1, true) ~= nil and chan_col_text():find("[Gossip]", 1, true) ~= nil,
  "reload: the channel list is back")
captured = {}
chat("Tell", "Stabby tells you: quiet")
check(#captured == 0, "reload: Tell is still hidden")
chat("Party", "Goran: cyan?")
check(pane_has("@{#4BE4FF}[Party]@{}"), "reload: Party is still cyan")
chat("Gossip", "Bob: rose?")
check(pane_has("@{#D855B8}[Gossip]@{}"), "reload: Gossip is still rose")
alias("chat show Tell") ; alias("chat color Party -")

-- 6. the panel's input box takes the verbs without 'chat '
local box
for _, w in ipairs(panel.widgets) do if w.type == "input" then box = w end end
check(box ~= nil, "the panel has a command box")
box.onSubmit("hide Gossip")
captured = {}
chat("Gossip", "Bob: hidden via the box")
check(#captured == 0, "box: 'hide Gossip' hides it")
box.onSubmit("color Gossip lime")
box.onSubmit("color Viking Trade rose")
captured = {}
chat("Viking Trade", "Goran: box rose")
check(pane_has("@{#D855B8}[Viking Trade]@{}"), "box: a two-word channel via the box")
box.onSubmit("show Gossip")
captured = {}
chat("Gossip", "Bob: lime via the box")
check(pane_has("@{#93F64E}[Gossip]@{}"), "box: 'color Gossip lime' then 'show Gossip'")
check(state["plugin.3s-chat.cmd"] == "", "box: the field is cleared after a command")

-- 7. a corrupt store is no store: the plugin still loads with every channel shown
store["channels"] = "not json"
fresh_client(true) ; load_plugin()
captured = {}
chat("Party", "Goran: after corruption")
check(#captured == 1 and pane_has("@{#93F64E}[Party]@{}"), "a corrupt channel store loads as empty, defaults hold")

-- 8. the server's own word-wrap inside a tell - newline plus indent - is one space in
--    the pane, not a gap (15 Sep: "andra          bitarna")
captured = {}
chat("tell", "To Rocky: nods, hitta alla 3 delarna andra\n          bitarna i ladan")
check(pane_has("delarna andra bitarna i ladan"), "a wrapped tell is joined with a single space")
check(not pane_has("andra  "), "...and the server's indent is gone")

-- ============================================================
-- 1.2.0
local function relay(world, chan, text) for _, fn in ipairs(relay_hooks) do fn(world, chan, text) end end
local STAR = "@{accent,bold}*@{}"

-- 9. a tell YOU sent is in the pane and the log, and is silent
fresh_client() ; load_plugin()
chat("Tell", "To Rocky: on my way")
check(#captured == 1 and pane_has("[Tell]@{} To @{prompt=tell rocky}Rocky@{}: on my way"), "outgoing tell: it is in the pane")
check(#logged == 1, "outgoing tell: ...and in the log")
check(#notified == 0 and #sounds == 0, "outgoing tell: no notification and no beep")
chat("Tell", "To Rocky, Goran: both of you")
check(#notified == 0, "outgoing tell: a tell to several is silent too")
chat("Tell", "Rocky: ok")
check(#notified == 1 and #sounds == 1, "an incoming tell still notifies and beeps")
alias("chat watch Rocky")
captured, notified = {}, {}
chat("Tell", "To Rocky: you there?")
check(#notified == 0 and not pane_has(STAR), "outgoing tell: naming a watched player is not a watch hit")

-- 10. a watched name is a whole word, and one entry whatever its case
fresh_client() ; load_plugin()
alias("chat watch Al")
chat("Party", "Goran: also here")
check(#notified == 0 and not pane_has(STAR), "watch: 'Al' is not found inside 'also'")
chat("Party", "Goran: Halvar says hi")
check(#notified == 0, "watch: ...nor inside 'Halvar'")
chat("Party", "Goran: al, come here")
check(#notified == 1 and pane_has(STAR .. "@{#93F64E}[Party]@{}"), "watch: 'al,' is a hit, whatever its case")
chat("Party", "Goran: is that Al's sword?")
check(#notified == 2, "watch: \"Al's\" is a hit")
chat("Party", "Al: here")
check(#notified == 3, "watch: the name opening the line is a hit")
chat("Party", "Goran: where is al")
check(#notified == 4, "watch: the name ending the line is a hit")
alias("chat watch al") ; alias("chat watch AL")
check(store["watches"] == "Al", "watch: 'al' and 'AL' are the 'Al' already watched (" .. tostring(store["watches"]) .. ")")
alias("chat unwatch AL")
check(store["watches"] == "", "unwatch: any case removes it")
notified = {}
chat("Party", "Goran: al?")
check(#notified == 0, "unwatch: ...and it no longer notifies")
-- a store written before 1.2.0 can hold both spellings: one survives
store["watches"] = "Bob\nbob\nStabby"
fresh_client(true) ; load_plugin()
clear() ; alias("chat watched")
check(said("watching: Bob, Stabby"), "an older store's 'Bob' and 'bob' load as one name")
check(tostring(state["plugin.3s-chat.notify"]):find("Bob\t\titem\tchat unwatch Bob", 1, true) ~= nil
  and not tostring(state["plugin.3s-chat.notify"]):find("chat unwatch bob", 1, true),
  "...and the Companion rows list it once")

-- 11. a watched name marks the line even when the line notified for another reason
captured, notified = {}, {}
chat("Tell", "Bob: psst")
check(#notified == 1, "a tell from a watched name is one notification")
check(pane_has(STAR .. "@{#4BE4FF}[Tell]@{}"), "...and it carries the watch mark")
alias("chat notify party")
captured, notified = {}, {}
chat("Party", "Goran: Stabby is here")
check(#notified == 1 and pane_has(STAR .. "@{#93F64E}[Party]@{}"), "a watched name on a subscribed channel: one notification, marked")
captured = {}
chat("Party", "Goran: nobody special")
check(#captured == 1 and not pane_has(STAR), "a line with no watched name is not marked")

-- 12. a relayed line has the server's wrap joined, like a local one
captured, notified = {}, {}
relay("Aardwolf", "Tell", "Bob: one two three\n          four five")
check(pane_has("[Aardwolf]@{} Bob: one two three four five"), "relay: a wrapped tell is joined with a single space")
check(#notified == 0, "relay: ...and still does not notify here")

-- 13. help, and usage for a command typed wrong
fresh_client() ; load_plugin()
clear() ; check(alias("chat") and said("3S Chat commands:") and said("chat watch <name>"), "'chat' on its own lists the commands")
clear() ; check(alias("chat help") and said("chat forget <channel>"), "'chat help' lists them too")
clear() ; check(alias("chat watch") and said("usage: chat watch <name>"), "'chat watch' with no name answers with its usage")
clear() ; check(alias("chat hide") and said("usage: chat hide <channel>"), "'chat hide' with no channel: usage")
chat("Party", "Goran: hello")
clear() ; check(alias("chat colour Party") and said("usage: chat color <channel>"), "'chat colour Party' with no colour: usage (either spelling)")
clear() ; check(alias("chat sound loud and clear") and said("usage: chat sound [on|off]"), "'chat sound loud and clear': usage")
clear() ; check(alias("chat paint") and said("usage: chat paint <name|#hex|->"), "'chat paint' with no colour: usage")
check(alias("chat hello everyone") == false, "a first word that is not the plugin's goes on to the MUD")
check(alias("chatter") == false, "...and so does a longer word")
-- every command in the list is one the plugin registered a shape for
do
  local ok = true
  for _, v in ipairs({ "watch x", "unwatch x", "watched", "notify", "unnotify x", "cooldown", "sound",
      "channels", "hide Party", "show Party", "color Party lime", "colors", "forget Party", "clear", "help",
      "history", "history 50", "log", "log on", "pane", "pane tells on", "pane tells off" }) do
    printed = {}
    if not alias("chat " .. v) then ok = false ; print("  not taken: chat " .. v) end
    if said("usage:") then ok = false ; print("  fell to usage: chat " .. v) end
  end
  check(ok, "every listed command is taken by its own alias, none falls to usage")
end

-- 14. hide / show / color refuse a channel that never spoke; forget unlists one
fresh_client() ; load_plugin()
chat("Party", "Goran: hello") ; chat("Gossip", "Bob: psst")
clear() ; alias("chat hide Gammers")
check(said("no channel called 'Gammers' has spoken yet"), "hide: a channel that never spoke is refused")
check(not panel_text():find("Gammers", 1, true) and not tostring(store["channels"]):find("Gammers", 1, true),
  "hide: ...and is not listed or stored")
clear() ; alias("chat show Gammers") ; check(said("no channel called 'Gammers'"), "show: refused the same way")
clear() ; alias("chat color Gammers lime") ; check(said("no channel called 'Gammers'"), "color: refused the same way")
for _, w in ipairs(panel.widgets) do if w.type == "input" then w.onSubmit("hide Gammers") end end
check(not panel_text():find("Gammers", 1, true), "the panel's box refuses it too")
alias("chat color Gossip rose") ; alias("chat hide Gossip") ; alias("chat pick Gossip")
clear() ; alias("chat forget gossip")
check(said("[Gossip] is off the channel list"), "forget: says so (any case)")
check(not panel_text():find("Gossip", 1, true) and panel_text():find("[Party]", 1, true) ~= nil, "forget: it is off the panel, the others stay")
check(not tostring(store["channels"]):find("Gossip", 1, true), "forget: ...and out of the store")
check(tostring(state["plugin.3s-chat.picked"]):find("click a channel, then a colour", 1, true) ~= nil, "forget: a picked channel is unpicked")
clear() ; alias("chat forget Gossip") ; check(said("no channel called 'Gossip'"), "forget: a second time there is nothing to forget")
captured = {}
chat("Gossip", "Bob: back again")
check(pane_has("@{dim}[Gossip]@{}"), "a forgotten channel that speaks is listed afresh: shown, default colour")
check(panel_text():find("[Gossip]", 1, true) ~= nil, "...and back on the panel")
check(tostring(state["plugin.3s-chat.picked"]):find("click a channel, then a colour", 1, true) ~= nil, "...and not picked again")

-- 15. a subscribed channel notifies once per cooldown; tells and watched names are not held
local real_time, clock = os.time, 1000
os.time = function() return clock end
fresh_client() ; load_plugin()
alias("chat notify gossip")
chat("Gossip", "Bob: one") ; chat("Gossip", "Bob: two") ; clock = 1029 ; chat("Gossip", "Bob: three")
check(#notified == 1 and #sounds == 1, "cooldown: three lines inside 30 s are one notification (" .. #notified .. ")")
check(#captured == 3, "cooldown: ...all three are in the pane")
clock = 1030 ; chat("Gossip", "Bob: four")
check(#notified == 2, "cooldown: the next one after 30 s notifies")
alias("chat notify party")
chat("Party", "Goran: other channel")
check(#notified == 3, "cooldown: it is per channel - another subscribed channel is not held")
alias("chat watch Stabby")
chat("Gossip", "Bob: Stabby!")
check(#notified == 4, "cooldown: a watched name on a cooling channel gets through")
chat("Tell", "Bob: hello?") ; chat("Tell", "Bob: hello??")
check(#notified == 6, "cooldown: tells are never held")
clear() ; alias("chat cooldown")
check(said("every 30 s"), "chat cooldown reports the setting")
clear() ; alias("chat cooldown soon") ; check(said("a whole number from 0"), "cooldown: a bad value is refused")
alias("chat cooldown 0")
notified = {}
chat("Gossip", "Bob: a") ; chat("Gossip", "Bob: b")
check(#notified == 2, "cooldown 0: every line notifies, as before 1.2.0")
alias("chat cooldown 120")
fresh_client(true) ; load_plugin()
chat("Gossip", "Bob: a") ; clock = clock + 40 ; chat("Gossip", "Bob: b") ; clock = clock + 80 ; chat("Gossip", "Bob: c")
check(#notified == 2, "cooldown: the setting survives a reload (120 s: held at 40 s, through at 120 s)")
os.time = real_time

-- 16. the name that opens a line is a link that puts 'tell <name>' in the command bar
fresh_client() ; load_plugin()
chat("Tell", "Stabby tells you: hi")
check(pane_has("[Tell]@{} @{prompt=tell stabby}Stabby@{} tells you: hi"), "name link: 'Stabby tells you:'")
chat("Party", "Goran asks: where?")
check(pane_has("@{prompt=tell goran}Goran@{} asks: where?"), "name link: 'Goran asks:'")
chat("Tell", "To Rocky: on my way")
check(pane_has("To @{prompt=tell rocky}Rocky@{}: on my way"), "name link: a tell you sent links the one it went to")
captured = {}
chat("Events", "The sky darkens over the city.")
chat("Party", "Goran nods.")
chat("Party", "X: one letter is not a name")
check(#captured == 3 and not pane_has("prompt="), "name link: a line that opens with no 'Name:' carries no link")
captured = {}
chat("Party", "B@b: sneaky")
check(pane_has("[Party]@{} B@@b: sneaky") and not pane_has("prompt="), "name link: only letters make a name - '@' stays escaped text")
chat("Party", "Bob: mail me @{red}now")
check(pane_has("@{prompt=tell bob}Bob@{}: mail me @@{red}now"), "name link: the rest of the line is still escaped")
captured = {}
relay("Aardwolf", "Tell", "Bob: from elsewhere")
check(#captured == 1 and not pane_has("prompt="), "name link: a relayed line has none (the name is on another world)")

-- 17. history: 'chat history <n>' lines a pane, and a date line where the day changes
local real_date, fake_now = os.date, nil
os.date = function(fmt, t)
  if fake_now and t == nil and fmt == "%Y-%m-%d %H:%M:%S" then return fake_now end
  return real_date(fmt, t)
end
local function at(text)      -- index of the first captured line holding text, or nil
  for i, c in ipairs(captured) do if c.text:find(text, 1, true) then return i end end
  return nil
end
local function stored_lines()
  local n = 0
  for _ in tostring(store["buffer"] or ""):gmatch("[^\n]+") do n = n + 1 end
  return n
end
fresh_client() ; load_plugin()
fake_now = "2026-12-19 23:58:10"
chat("Party", "Goran: late")
check(#captured == 1 and pane_has("@{dim}23:58 @{}"), "days: the first line into an empty pane has no date line above it")
chat("Party", "Goran: still the 19th")
check(#captured == 2, "days: nor has a second line the same day")
fake_now = "2026-12-20 00:02:00"
chat("Party", "Goran: past midnight")
check(#captured == 4 and at("---- Sun 20 Dec 2026 ----") == 3 and at("past midnight") == 4,
  "days: a date line stands before the first line of a new day")
check(logged[3] and logged[3]:find("[2026-12-20 00:02:00] [Party]", 1, true) ~= nil, "days: the log keeps its full date and time")
fire_timers()
check(tostring(store["buffer"]):find("2026-12-19 23:58\t\tParty\tGoran: late", 1, true) ~= nil, "days: the stored line carries its day")
fresh_client(true) ; load_plugin()
check(at("3 lines from the previous session") == 1, "restore: the opening marker counts the lines")
check(at("---- Sat 19 Dec 2026 ----") == 2 and at("Goran@{}: late") == 3, "restore: the first restored day is named")
check(at("---- Sun 20 Dec 2026 ----") == 5 and at("past midnight") == 6, "restore: ...and so is the day it changes to")
check(at("end of restored history") == 7 and #captured == 7, "restore: the closing marker ends it")
captured = {}
chat("Party", "Goran: same day as the last restored line")
check(#captured == 1, "restore: a live line the same day as the last restored one gets no date line")
fake_now = "2026-12-21 09:00:00"
captured = {}
chat("Party", "Goran: next morning")
check(#captured == 2 and at("---- Mon 21 Dec 2026 ----") == 1, "restore: a live line on a later day gets one")
-- a store written before 1.2.0 has bare HH:MM stamps: it loads, undated
store = { buffer = "12:00\t\tParty\tGoran: old one\n12:01\t*\tTell\tBob: old two" }
fresh_client(true) ; load_plugin()
check(#captured == 4 and pane_has("@{dim}12:00 @{}") and not pane_has("----  ----") and at("Bob@{}: old two") == 3,
  "restore: a pre-1.2.0 history loads with its times and no date lines")
-- 'chat history <n>'
fresh_client() ; load_plugin()
clear() ; alias("chat history")
check(said("the last 100 lines of each pane"), "history: 100 lines by default")
alias("chat history 3")
for i = 1, 5 do chat("Party", "Goran: line " .. i) end
fire_timers()
check(stored_lines() == 3 and tostring(store["buffer"]):find("line 5", 1, true) ~= nil
  and not tostring(store["buffer"]):find("line 2", 1, true), "history 3: the newest three lines are kept")
clear() ; alias("chat history lots") ; check(said("a whole number from 0"), "history: a bad value is refused")
clear() ; alias("chat history 1001") ; check(said("a whole number from 0"), "history: so is one past 1000")
fresh_client(true) ; load_plugin()
check(at("3 lines from the previous session") == 1, "history: three lines come back")
for i = 6, 9 do chat("Party", "Goran: line " .. i) end
fire_timers()
check(stored_lines() == 3, "history: the setting survives a reload")
alias("chat history 2")
check(stored_lines() == 2 and tostring(store["buffer"]):find("line 9", 1, true) ~= nil, "history: lowering it trims the stored lines at once")
alias("chat history 0")
check(stored_lines() == 0, "history 0: nothing is kept")
chat("Party", "Goran: unkept") ; fire_timers()
check(stored_lines() == 0 and pane_has("unkept"), "history 0: a new line is shown and not stored")

-- 18. tells, or a channel, in a pane of their own - instead of Chats
local function pane_of(text) local i = at(text) ; return i and captured[i].pane or nil end
fresh_client() ; load_plugin()
fake_now = "2026-12-20 16:00:00"
chat("Tell", "Bob: first") ; chat("Party", "Goran: hello")
check(pane_of("first") == "Chats" and pane_of("hello") == "Chats", "panes: by default everything is in Chats")
check(panel_text():find("@{dim,click=chat pane Tell on}pane@{}", 1, true) ~= nil, "panes: the panel offers one per channel")
captured = {} ; clear()
alias("chat pane tells on")
check(said("tells now arrive in a pane of their own, Tells"), "pane tells on: says so")
check(#captured == 4 and captured[1].pane == "Tells" and at("1 earlier line") == 1 and pane_of("first") == "Tells",
  "pane tells on: the tells in the history open the new pane")
check(panel_text():find("@{accent,click=chat pane Tell off}pane@{}", 1, true) ~= nil, "pane tells on: the panel's link now turns it off")
captured = {}
chat("Tell", "Bob: second") ; chat("Tell", "To Bob: reply") ; chat("Party", "Goran: again")
check(pane_of("second") == "Tells" and pane_of("reply") == "Tells", "pane tells on: tells in and out go to Tells")
check(#captured == 3 and pane_of("again") == "Chats", "pane tells on: ...and only there; Party stays in Chats")
captured = {}
relay("Aardwolf", "Tell", "Zed: from afar") ; relay("Aardwolf", "Gossip", "Zed: chatter")
check(pane_of("from afar") == "Tells" and pane_of("chatter") == "Chats", "pane tells on: a relayed tell follows, a relayed channel does not")
clear() ; alias("chat pane tells on") ; check(said("already arrive in the Tells pane"), "pane tells on twice: says so")
-- a channel: one that has spoken wears its own spelling, one that has not is as typed
captured = {}
alias("chat pane party on")
chat("Party", "Goran: in my own pane")
check(pane_of("in my own pane") == "Party", "pane party on: Party lines go to a Party pane")
captured = {}
alias("chat pane gossip on")
check(#captured == 1 and captured[1].pane == "Gossip" and pane_has("arrive here from now on"), "pane on for a channel that has not spoken: the pane opens with a note")
chat("gossip", "Bob: psst")
check(pane_of("psst") == "Gossip", "...and its lines land there whatever the case")
clear() ; alias("chat pane")
check(said("Gossip") and said("Party") and said("Tells (tells)"), "chat pane lists them")
-- each pane keeps its own history: channel chatter cannot push the tells out
alias("chat history 2")
for i = 1, 6 do chat("Main", "Zed: noise " .. i) end
fire_timers()
check(tostring(store["buffer"]):find("Bob: second", 1, true) ~= nil and tostring(store["buffer"]):find("To Bob: reply", 1, true) ~= nil,
  "panes: six lines of Main leave the two newest tells in the history")
check(tostring(store["buffer"]):find("noise 6", 1, true) ~= nil and not tostring(store["buffer"]):find("noise 4", 1, true),
  "panes: ...and Chats keeps its own newest two")
-- hidden still wins
alias("chat hide Tell")
captured = {}
chat("Tell", "Bob: hidden")
check(#captured == 0, "panes: a hidden channel is in no pane")
alias("chat show Tell")
-- it survives a reload, and each pane gets its own restored lines
fresh_client(true) ; load_plugin()
check(pane_of("Bob@{}: second") == "Tells" and pane_of("noise 6") == "Chats" and pane_of("in my own pane") == "Party",
  "reload: each pane's lines are restored into it")
do
  local heads = 0
  for _, c in ipairs(captured) do if c.text:find("from the previous session", 1, true) then heads = heads + 1 end end
  check(heads == 4 and captured[1].pane == "Chats", "reload: one opening marker a pane (Chats, Tells, Party, Gossip), Chats first")
end
captured = {}
chat("Tell", "Bob: after reload")
check(pane_of("after reload") == "Tells", "reload: tells still go to Tells")
clear() ; alias("chat pane tells off")
check(said("tells are back in the Chats pane"), "pane tells off: says so")
captured = {}
chat("Tell", "Bob: back in chats")
check(pane_of("back in chats") == "Chats", "pane tells off: tells are in Chats again")
clear() ; alias("chat pane tells off") ; check(said("tells have no pane of their own"), "pane tells off twice: says so")
clear() ; check(alias("chat pane tells") and said("usage: chat pane"), "'chat pane tells' with no on/off: usage")
os.date = real_date

-- 19. the panel's 'notify' on each channel line is a switch
fresh_client() ; load_plugin()
chat("Party", "Goran: hello") ; chat("Tell", "Bob: hi") ; chat("Viking Trade", "Goran: selling")
check(panel_text():find("@{dim,click=chat notify Party}notify@{}", 1, true) ~= nil, "notify switch: an unsubscribed channel shows it dim, and a click subscribes")
check(panel_text():find("@{accent,click=chat notify tells off}notify@{}", 1, true) ~= nil, "notify switch: the tell line is lit (tells notify by default) and switches tells off")
alias("chat notify Party")
check(panel_text():find("@{accent,click=chat unnotify Party}notify@{}", 1, true) ~= nil, "notify switch: subscribing redraws it lit, and a click unsubscribes")
notified = {}
chat("Party", "Goran: ping")
check(#notified == 1, "notify switch: ...and the channel does notify")
alias("chat unnotify Party")
check(panel_text():find("@{dim,click=chat notify Party}notify@{}", 1, true) ~= nil, "notify switch: unsubscribing redraws it dim")
alias("chat notify tells off")
check(panel_text():find("@{dim,click=chat notify tells on}notify@{}", 1, true) ~= nil, "notify switch: tells off redraws the tell line dim")
check(not panel_text():find("chat notify Tell}", 1, true) and not panel_text():find("chat unnotify Tell}", 1, true),
  "notify switch: the tell line never subscribes 'Tell' as a channel")
alias("chat notify tells on")
alias("chat notify Viking Trade")
check(panel_text():find("@{accent,click=chat unnotify Viking Trade}notify@{}", 1, true) ~= nil, "notify switch: a two-word channel")
do
  local longest = 0
  for spec in panel_text():gmatch("@{([^}]*)}") do if #spec > longest then longest = #spec end end
  check(longest <= 200, "notify switch: the panel's specs are still well under the 512 cap (" .. longest .. ")")
end

-- 20. the [tag] is the channel's name as the GAME shows it: the banner on the line, not
--     the feed's command for the channel (25 Nov capture: "crtell" / "-~* Crafting *~-",
--     "ctell" / "[Corp Notify]"; 1 Dec: "[ptell]" in the pane for "[PARTY]")
fresh_client() ; load_plugin()
chat("ptell", "[PARTY] Goran: hi")
check(pane_has("@{#93F64E}[PARTY]@{} @{prompt=tell goran}Goran@{}: hi"), "tag: '[PARTY]' on ptell is the tag, in Party's default lime")
check(not pane_has("ptell") and not pane_has("[PARTY]@{} [PARTY]"), "tag: ...the feed's 'ptell' is not shown, the banner not repeated")
check(logged[1]:find("[PARTY] Goran: hi", 1, true) ~= nil, "tag: the log names the channel the same way")
check(panel_text():find("click=chat pick ptell}[PARTY]@{}", 1, true) ~= nil, "tag: the panel shows the game's name and clicks with the feed's")
chat("crtell", "-~* Crafting *~- Sermi: there we go")
check(pane_has("[Crafting]@{} @{prompt=tell sermi}Sermi@{}: there we go"), "tag: a -~* banner *~- is the tag")
captured = {}
chat("ptell", "Goran: no banner on this one")
check(pane_has("[PARTY]@{} @{prompt=tell goran}Goran@{}: no banner"), "tag: a line without a banner wears the channel's learned name")
-- one channel, two banners: each line wears its own, the channel keeps the plain one
chat("ctell", "[Corp Notify] Elifas has disconnected.")
check(pane_has("[Corp Notify]@{} Elifas has disconnected."), "tag: '[Corp Notify]' is that line's tag")
check(panel_text():find("click=chat pick ctell}[Corp Notify]@{}", 1, true) ~= nil, "tag: ...and the channel's name until a plainer one is seen")
chat("ctell", "[Corp] Elifas: back")
check(pane_has("[Corp]@{} @{prompt=tell elifas}Elifas@{}: back"), "tag: '[Corp]' is the next line's")
check(panel_text():find("click=chat pick ctell}[Corp]@{}", 1, true) ~= nil, "tag: the shorter name becomes the channel's")
captured = {}
chat("ctell", "[Corp Notify] Kimura has reconnected.")
check(pane_has("[Corp Notify]@{} Kimura"), "tag: a later notice still wears its own banner")
check(panel_text():find("click=chat pick ctell}[Corp]@{}", 1, true) ~= nil, "tag: ...and does not rename the channel back")
-- a -~* banner *~- outranks a [bracket], whichever came first and whatever its length
chat("chat el", "[ENTER] Keyser steps through a vortex.")
chat("chat el", "-~* Elemental *~- Bob: welcome")
chat("chat el", "[ENTER] Bob steps through a vortex.")
check(panel_text():find("click=chat pick chat el}[Elemental]@{}", 1, true) ~= nil, "tag: the banner style names the channel over a bracket")
-- the third shape: the speaker first, the channel in angle brackets
captured = {}
chat("gossip", "Brynhild <Gossip>: yep")
check(pane_has("[Gossip]@{} @{prompt=tell brynhild}Brynhild@{}: yep"), "tag: 'Brynhild <Gossip>: yep' is tagged Gossip and reads 'Brynhild: yep'")
check(panel_text():find("click=chat pick gossip}[Gossip]@{}", 1, true) ~= nil, "tag: ...and names the channel")
-- what the client hands over on a GMCP session (prefix put back in front of the text)
chat("vnotify", "-~* Viking Notify *~- Skadi sails for Uppsala.")
check(pane_has("[Viking Notify]@{} Skadi sails for Uppsala."), "tag: a banner in front of a narrative line")
-- what is NOT a banner
captured = {}
chat("Tell", "[ooc] odd way to open a tell")
check(pane_has("[Tell]@{} [ooc] odd way"), "tag: a tell is never split - what opens it is not a banner")
chat("ptell", "[PARTY]")
check(pane_has("[PARTY]@{} [PARTY]"), "tag: a line that is only its banner is left whole")
chat("ptell", "[this bracket is far too long to be a channel name] Goran: hm")
check(pane_has("[PARTY]@{} [this bracket is far too long"), "tag: a bracket over 30 characters is text")
-- every command knows the channel by either name
clear() ; alias("chat channels")
check(said("[PARTY]") and said("ptell") and said("[Crafting]") and said("crtell"), "chat channels shows the game's name with the feed's beside it")
captured = {} ; alias("chat hide party")
chat("ptell", "[PARTY] Goran: hidden?")
check(#captured == 0 and said("[PARTY] is now hidden"), "hide by the game's name (any case)")
alias("chat show ptell")
alias("chat color Crafting gold")
captured = {}
chat("crtell", "-~* Crafting *~- Sermi: golden")
check(pane_has("@{#DEB218}[Crafting]@{}"), "color by the game's name")
alias("chat notify party")
check(tostring(store["notify_chans"]) == "ptell", "notify by the game's name subscribes the channel itself (" .. tostring(store["notify_chans"]) .. ")")
check(panel_text():find("@{accent,click=chat unnotify ptell}notify@{}", 1, true) ~= nil, "...and the panel's switch is lit")
notified = {}
chat("ptell", "[PARTY] Goran: ping")
check(#notified == 1 and notified[1] == "[PARTY] Goran: ping", "...and the notification wears the game's name")
alias("chat unnotify PARTY")
check(tostring(store["notify_chans"]) == "", "unnotify by the game's name")
captured = {}
relay("Aardwolf", "gos", "[Gossip] Zed: from afar")
check(pane_has("[Aardwolf/Gossip]@{} Zed: from afar"), "relay: the other world's banner names its channel too")
-- the names and each line's own tag survive a reload
fire_timers()
fresh_client(true) ; load_plugin()
check(panel_text():find("click=chat pick ptell}[PARTY]@{}", 1, true) ~= nil and panel_text():find("click=chat pick ctell}[Corp]@{}", 1, true) ~= nil,
  "reload: the channels keep their names")
check(pane_has("[Corp Notify]@{} Kimura") and pane_has("[Corp]@{} @{prompt=tell elifas}Elifas@{}: back"), "reload: a restored line keeps its own tag")
chat("chat el", "[ENTER] Zed steps through a vortex.")
check(panel_text():find("click=chat pick chat el}[Elemental]@{}", 1, true) ~= nil, "reload: a banner-style name still outranks a bracket")
-- a history line stored before the tag existed wears the channel's name
store["buffer"] = "2026-12-19 10:00\t\tptell\tGoran: from an older store"
fresh_client(true) ; load_plugin()
check(pane_has("[PARTY]@{} @{prompt=tell goran}Goran@{}: from an older store"), "reload: an untagged stored line wears the channel's name")
-- a subscription or a pane asked for by the game's name BEFORE the channel ever spoke
fresh_client() ; load_plugin()
alias("chat notify party") ; alias("chat pane party on")
captured, notified = {}, {}
chat("ptell", "[PARTY] Goran: first words")
check(#notified == 1, "asked early: 'chat notify party' catches ptell once it says it is PARTY")
check(#captured == 1 and captured[1].pane == "Party", "asked early: 'chat pane party on' does too")
check(panel_text():find("@{accent,click=chat pane ptell off}pane@{}", 1, true) ~= nil
  and panel_text():find("@{accent,click=chat unnotify ptell}notify@{}", 1, true) ~= nil, "asked early: the panel shows both lit")
alias("chat unnotify ptell") ; alias("chat pane ptell off")
captured, notified = {}, {}
chat("ptell", "[PARTY] Goran: after off")
check(#notified == 0 and captured[1].pane == "Chats", "asked early: both are undone by the feed's name")
chat("crtell", "-~* Crafting *~- Sermi: hi")
alias("chat pane crafting on")
captured = {}
chat("crtell", "-~* Crafting *~- Sermi: own pane")
check(captured[1] and captured[1].pane == "Crafting", "a known channel's pane wears the game's name")

-- 21. the rows the client's Panes menu shows (plugin.3s-chat.panes): Tells and Party
--     always, on or off, with the command that flips each
local function pane_rows() return tostring(state["plugin.3s-chat.panes"] or "") end
fresh_client() ; load_plugin()
check(pane_rows():find("Tells\ttells in a Tells pane instead of Chats\toff\tchat pane tells on", 1, true) ~= nil, "panes menu: Tells is offered, off, at load")
check(pane_rows():find("\nParty\tparty chat in a pane of its own instead of Chats\toff\tchat pane party on", 1, true) ~= nil, "panes menu: Party is offered, off")
alias("chat pane tells on")
check(pane_rows():find("Tells\ttells in a Tells pane instead of Chats\ton\tchat pane tells off", 1, true) ~= nil, "panes menu: turning Tells on flips its row and its command")
alias("chat pane party on")
check(pane_rows():find("\ton\tchat pane party off", 1, true) ~= nil, "panes menu: Party on before the channel ever spoke")
chat("ptell", "[PARTY] Goran: hi")
check(pane_rows():find("\ton\tchat pane party off", 1, true) ~= nil, "panes menu: ...and still on once ptell has said it is PARTY")
do
  local n = 0
  for _ in (pane_rows() .. "\n"):gmatch("[^\n]*\n") do n = n + 1 end
  check(n == 2, "panes menu: the party pane is one row, not also listed as a channel (" .. n .. " rows)")
end
alias("chat pane party off") ; alias("chat pane tells off")
check(pane_rows():find("\toff\tchat pane party on", 1, true) ~= nil and pane_rows():find("\toff\tchat pane tells on", 1, true) ~= nil, "panes menu: both off again")
-- party found only by the game's name, the pane asked for by the feed's
alias("chat pane ptell on")
check(pane_rows():find("\ton\tchat pane party off", 1, true) ~= nil, "panes menu: a pane turned on as 'ptell' shows as Party on")
alias("chat pane party off")
-- any other channel with a pane of its own is listed so it can be put back
chat("crtell", "-~* Crafting *~- Sermi: hi")
alias("chat pane crafting on")
check(pane_rows():find("Crafting\tin a pane of its own\ton\tchat pane crtell off", 1, true) ~= nil, "panes menu: another channel's pane is listed, with the command that puts it back")
alias("chat pane crtell off")
check(not pane_rows():find("Crafting", 1, true), "panes menu: ...and leaves the list when it is")
alias("chat pane tells on")
fresh_client(true) ; load_plugin()
check(pane_rows():find("\ton\tchat pane tells off", 1, true) ~= nil, "panes menu: the rows are right after a reload")

-- ============================================================
-- THE DRAWN PANEL (plugin API 1.26, 21 Dec 2026): the dim line over the two columns becomes
-- a section heading with the picked channel as its note. The columns stay text.
do
  check(panel.widgets[1].type == "label" and state["plugin.3s-chat.r.picked"] == nil, "drawn: an older host keeps the dim label")
  HOST_API = "1.26"
  fresh_client() ; load_plugin()
  local w = panel.widgets
  check(#w == 3 and w[1].type == "section" and w[1].text == "Channels" and w[1].bind == "plugin.3s-chat.r.picked"
        and w[2].type == "row" and w[3].type == "input", "drawn: a Channels heading over the two columns and the input")
  check(state["plugin.3s-chat.r.picked"] == "click a channel, then a colour", "drawn: the note before a pick")
  chat("Party", "Goran: hello")
  alias("chat pick Party")
  check(state["plugin.3s-chat.r.picked"] == "picked Party - now click a colour", "drawn: the note names the picked channel, in plain text (" .. tostring(state["plugin.3s-chat.r.picked"]) .. ")")
  check(tostring(state["plugin.3s-chat.picked"]):find("picked: @{", 1, true) ~= nil, "drawn: the marked-up hint is still written for an older panel")
  HOST_API = nil
end

-- ============================================================
-- 'chat log on|off' (1.3.0): the log file is a setting, apart from the pane, the history
-- and the notifications.
do
  fresh_client() ; load_plugin()
  chat("Party", "Goran: one")
  check(#logged == 1, "log: on by default")
  clear() ; alias("chat log") ; check(said("chat log: on"), "log: 'chat log' reports")
  clear() ; alias("chat log off") ; check(said("chat log: off") and store["log"] == "0", "log off: said and stored")
  logged, captured, notified = {}, {}, {}
  chat("Party", "Goran: two") ; chat("tell", "Rocky tells you: psst")
  check(#logged == 0, "log off: neither chat nor a tell is written")
  check(pane_has("two") and #notified == 1, "log off: the pane and the tell's notification are untouched")
  fire_timers()
  check(tostring(store["buffer"]):find("two", 1, true) ~= nil, "log off: the history still keeps the line")
  fresh_client(true) ; load_plugin()
  logged = {} ; chat("Party", "Goran: three")
  check(#logged == 0, "log off: survives a reload")
  alias("chat log on") ; chat("Party", "Goran: four")
  check(#logged == 1 and logged[1]:find("four", 1, true) ~= nil and store["log"] == "1", "log on: writes again")
  alias("chat history 0") ; logged = {} ; chat("Party", "Goran: five")
  check(#logged == 1, "log: 'chat history 0' does not stop it")
  clear() ; alias("chat log on please") ; check(said("usage: chat log [on|off]"), "log: a bad value answers with its usage")
end

-- ============================================================
-- the panel as the Chats pane's settings (plugin API 1.28)
do
  check(panel.pane == "Chats" and panel.width == 320, "pane: an older host is told too, and keeps the narrow panel")
  HOST_API = "1.28"
  fresh_client() ; load_plugin()
  check(panel.pane == "Chats" and panel.width > 320, "pane: on 1.28 the panel belongs to the Chats pane")
  local lines, n = tostring(state["plugin.3s-chat.colours"]), 0
  for _ in lines:gmatch("[^\n]+") do n = n + 1 end
  local links = select(2, lines:gsub("click=chat paint ", ""))
  check(n == 8 and links == 23, "pane: the 23 colours stand three to a line (" .. n .. " lines, " .. links .. " links)")
  local first = lines:match("^[^\n]+"):gsub("@{[^}]*}", "")
  check(first == "cyan     magenta  lime", "pane: ...in columns (" .. first .. ")")
  chat("Party", "Goran: hello") ; alias("chat pick Party") ; alias("chat paint lime")
  check(tostring(store["channels"]):find("#93F64E", 1, true) ~= nil, "pane: picking and painting work as before")
  HOST_API = nil
end

print(string.format("chat_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
