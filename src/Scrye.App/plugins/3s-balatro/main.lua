-- 3S Balatro -- a table for the Balatro card game, built on the six Balatro.* GMCP
-- packages. 3Scapes only, any guild: the game belongs to the account, not the character.
--
-- Built from five captures of one run (Goran, 11 Dec 2026: a Red Deck at White stake),
-- taken at the first blind select, with the first hand dealt, after `balatro sort`, in the
-- first shop, and in the third shop with three Jokers owned. Between them they establish
-- the envelope, the run record, the three blinds, the poker hands, the deck counts, the
-- profile, a playing card, a scored hand, the shop's three shelves, a Joker as owned (the
-- shop's item, cost 0) and joker_details ({ id, line1 }: the game's own line about each
-- Joker). What has still only been seen EMPTY: consumables you own, an opened pack, tags
-- waiting, matches, invitations and tournaments. Consumables and packed cards are drawn
-- like the shop's items; the rest get a generic row (the item's name, then whatever else
-- it carries under the server's own words).
--
-- THE NUMBERS. The game's text commands take the numbers it prints beside its cards
-- (`balatro play 1 4 5`, `balatro buy 2`). A list on the wire is in exactly that order:
-- the dealt hand came as 5S QC QS 8D 10S 3C 8C QH and the game printed [1] 5S ... [8] QH;
-- after `balatro sort` the feed came as QS 10S 5S QH QC 8C 3C 8D and `balatro short`
-- printed (1) QS ... (8) 8D; the shop came as Spare Trousers, Jolly Joker and the game
-- printed [1] and [2]. So an item's place in its list is its number, and that is what the
-- clicks send.
--
-- The envelope, the same on all six packages:
--   session, revision, schema, snapshot, full
--                 session is "" until the game has opened one ("user-18091-..."), and
--                 Balatro.Info gives the command the game's own client drives it with:
--                 "balatro do <session> <revision> <action> [stable ids]". The action
--                 words are not on the wire, so this plugin sends the documented text
--                 commands instead (balatro blind, balatro skip, ...).
--   page / pages  a long message is cut into pages by the server, and the cut falls
--                 ANYWHERE: the three blinds came as two on page 2 and one on page 3, a
--                 list segment as its items on page 1 and its "total" alone on page 2.
--                 Pages are gathered, lists joined, and the message read when the last
--                 page lands.
--   area, segment / segments, total, items[]
--                 a list. Each list is sent in segments of about six items, and a whole
--                 message is either a list segment (it has "area") or the package's
--                 record (it has not).
--
-- Packages consumed:
--   Balatro.State    record: phase ("idle" with no run, "blind_select"), mode ("solo"),
--                    deck ("b_red"), stake (1-8), ante, round, money, hands_left,
--                    discards_left, score and target (numbers as strings, below),
--                    campaign_slot (the blind that is up: "small"), blind / blind_name /
--                    blind_rule (the blind being played; "" and "Rule unavailable."
--                    outside one), blinds[] of slot, name, blind, target, state
--                    ("select" / "locked"), rule, tag (what skipping it pays:
--                    "tag_charm") and orbital_hand, plus challenge_name, endless, won,
--                    paused, processing, boss_reroll and wheel_seq / wheel_result /
--                    wheel_joker, shown under the server's own words when they are set.
--                    lists: poker_hands (name, level, chips, mult, played), deck_counts
--                    (name, remaining, total: "All cards", the four suits, the thirteen
--                    ranks, "Stone"), pending_tags, joker_details, matches, invitations,
--                    tournaments (all five only ever seen empty).
--                    Later phases and blind states are not in any capture's kept
--                    payloads; the game's text names them "playing" / "round eval" and
--                    "playing" / "beaten", and whatever arrives is shown as sent.
--   Balatro.Cards    lists: hand, jokers, consumables. An item is one record whatever it
--                    is: kind ("Playing", and in the shop "Joker", "Voucher", "Booster"),
--                    name, id ("i-0777..."), centre ("c_base", "j_jolly"), art, cost,
--                    sell_cost, edition, seal, enhancement ("c_base" on a plain card),
--                    debuff, hidden, selectable, and for a playing card rank (a number:
--                    5, 8, 10, 12 for a Queen - so 11 Jack, 13 King, and the Ace taken to
--                    be 14) and suit ("Spades"), plus forced (a card that must be played).
--                    A playing card's name is "Default Base", so it is named from rank
--                    and suit. A hand is cut one card to a page.
--   Balatro.Shop     record: shop (an id, "user-...:shop:1", while the shop is open and
--                    "" when it is not), reroll_cost (5), pack, pack_kind, choices (the
--                    last three only seen empty); lists: cards, vouchers, boosters (items
--                    as above, with stickers), pack (only ever seen empty)
--   Balatro.Score    record: score ("3.44e2"), target ("3e2"), hand_name ("Full
--                    house"), chips ("8.6e1"), mult ("4e0"), last_hand ("3.44e2")
--   Balatro.Profile  record: decks[] of id, name, unlocked, max_stake; the career counts
--                    (solo_runs / solo_wins / solo_losses, pvp_*, npc_*), unlocked_count,
--                    discovered_count. lists: challenges (number, name, unlocked,
--                    completed), achievements (name, earned, requirement)
--   Balatro.Info     record: ready, release ("public"), schema, rules_version, command
--
-- Numbers that can grow without limit travel as strings in scientific notation: a target
-- of 300 is "3e2", 450 is "4.5e2", a mult of 2 is "2e0". They are written out in full
-- while that is readable and left in the game's own form once they are not.

local P = "plugin." .. scrye.id .. "."

-- ---------------------------------------------------------------- helpers
local function esc(s) return (tostring(s or ""):gsub("@", "@@")) end
local function col(c, s) return "@{" .. c .. "}" .. esc(s) .. "@{}" end
local function S(x) return x == nil and "" or tostring(x) end
local function N(x) return tonumber(x) or 0 end

local function comma(n)
  local s = tostring(math.floor(N(n)))
  while true do
    local a, b = s:gsub("^(%-?%d+)(%d%d%d)", "%1,%2")
    s = a; if b == 0 then break end
  end
  return s
end

-- A figure off the wire, for reading: "3e2" -> "300", "4.5e2" -> "450", "1.5e0" -> "1.5".
-- Past a thousand million million it stays as the game wrote it. "" and nil are nil, and
-- a word that is not a number comes back as it is.
local function num(x)
  if x == nil or x == "" then return nil end
  local v = tonumber(x)
  if not v then return tostring(x) end
  if v ~= v then return tostring(x) end
  if math.abs(v) < 1e15 then
    if v == math.floor(v) then return comma(v) end
    local whole = v < 0 and math.ceil(v) or math.floor(v)
    local frac = string.format("%.2f", math.abs(v - whole)):sub(2):gsub("0+$", "")
    return (v < 0 and whole == 0 and "-" or "") .. comma(whole) .. frac
  end
  local m, e = tostring(x):match("^(%-?[%d%.]+)[eE]%+?(%-?%d+)$")
  if m then return m .. "e" .. e end
  return string.format("%.3e", v)
end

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

-- a word that can go into a click= command without cutting the markup short
local function plain(word) return S(word):find("^[%w_%-]+$") ~= nil end
local function link(colour, cmd, text) return "@{" .. colour .. ",click=" .. cmd .. "}" .. esc(text) .. "@{}" end

-- What a tab says until its package has spoken. The game sends its feed when it is asked
-- about the game, not merely at login, so the way out of an empty panel is one command.
local function waiting(add, pkg)
  add("waiting for " .. pkg .. "...")
  add(col("dim", "the game sends its table when you ask for it: ") .. link("info", "balatro status", "balatro status"))
end

-- The eight stakes, by number, as the game's help names them (balatro help 11).
local STAKES = { "White", "Red", "Green", "Black", "Blue", "Purple", "Orange", "Gold" }
local function stake_name(n)
  n = tonumber(n)
  return n and STAKES[n] or (n and ("stake " .. n) or "")
end

-- ------------------------------------------------------------- snapshots
-- REC[pkg] is a package's record, AREA[pkg][area] one of its lists once every segment of
-- it has arrived, SEEN[pkg] whether anything at all has come.
local REC  = { state = {}, cards = {}, shop = {}, score = {}, profile = {}, info = {} }
local AREA = { state = {}, cards = {}, shop = {}, score = {}, profile = {}, info = {} }
local SEEN = {}

-- "b_red" -> "Red Deck": the profile's deck list knows the name; without it, the id.
local function deck_name(id)
  id = S(id)
  if id == "" then return "" end
  if type(REC.profile.decks) == "table" then
    for _, d in ipairs(REC.profile.decks) do
      if type(d) == "table" and S(d.id) == id and S(d.name) ~= "" then return S(d.name) end
    end
  end
  return nice((id:gsub("^b_", ""))) .. " Deck"
end

-- "tag_charm" -> "Charm Tag". The name is not on the wire, so it is made from the id.
local TAG_WORDS = { d_six = "D6" }
local function tag_name(id)
  id = S(id)
  if id == "" then return "" end
  local w = id:gsub("^tag_", "")
  if TAG_WORDS[w] then return TAG_WORDS[w] .. " Tag" end
  w = w:gsub("_", " "):gsub("(%a)([%w]*)", function(a, b) return a:upper() .. b end)
  return w .. " Tag"
end

-- ------------------------------------------------------------- the cards
local FACES = { [1] = "A", [11] = "J", [12] = "Q", [13] = "K", [14] = "A" }
local SUITS = {
  Spades   = { "\u{2660}", "#C9D1E0" },
  Hearts   = { "\u{2665}", "#FF5C5C" },
  Clubs    = { "\u{2663}", "#6FD08C" },
  Diamonds = { "\u{2666}", "#FFA23D" },
}

local function is_playing(c) return type(c) == "table" and S(c.kind) == "Playing" end

-- a playing card as the rank and the suit's sign, how wide that is, and its colour;
-- a face-down card is "??"
local function card_face(c)
  if N(c.hidden) ~= 0 then return "??", 2, "dim" end
  local r = math.floor(N(c.rank))
  local rank = FACES[r] or (r > 0 and tostring(r) or "?")
  local suit = SUITS[S(c.suit)]
  if suit then return rank .. suit[1], #rank + 1, suit[2] end
  local s = S(c.suit):sub(1, 1)
  return rank .. s, #rank + #s, "text"
end

-- "m_glass" -> "glass", "e_foil" -> "foil": an id made readable, whatever its prefix is
local function tidy_id(id)
  return (S(id):gsub("^%a_", ""):gsub("_", " "))
end

-- what makes a card more than a plain one, in words; "" for a plain card
local function card_mods(c)
  local m = {}
  if N(c.hidden) == 0 then
    local enh = S(c.enhancement)
    if enh ~= "" and enh ~= "c_base" and is_playing(c) then m[#m + 1] = tidy_id(enh) end
    if S(c.edition) ~= "" then m[#m + 1] = tidy_id(c.edition) end
    if S(c.seal) ~= "" then m[#m + 1] = tidy_id(c.seal) .. " seal" end
    if S(c.stickers) ~= "" then m[#m + 1] = tidy_id(c.stickers) end
  end
  if N(c.debuff) ~= 0 then m[#m + 1] = "debuffed" end
  if N(c.forced) ~= 0 then m[#m + 1] = "must be played" end
  return table.concat(m, ", ")
end

-- the cards picked in the hand, by id, in the order they were clicked: the game scores
-- played cards in the order they are named
local SEL = {}
local NOTE = nil               -- one line under the hand: why the last click did nothing

local function hand() return type(AREA.cards.hand) == "table" and AREA.cards.hand or {} end
local function card_key(c, i) return S(c.id) ~= "" and S(c.id) or ("#" .. i) end

local function sel_index(key)
  for i, k in ipairs(SEL) do if k == key then return i end end
  return nil
end

-- the picked cards as { n = place in the hand, card = the card }, in picking order; a
-- card that has left the hand drops out of the pick
local function picked()
  local at = {}
  for i, c in ipairs(hand()) do if type(c) == "table" then at[card_key(c, i)] = i end end
  local out, keep = {}, {}
  for _, k in ipairs(SEL) do
    if at[k] then out[#out + 1] = { n = at[k], card = hand()[at[k]] }; keep[#keep + 1] = k end
  end
  SEL = keep
  return out
end

-- What the picked cards make, and which of them score: the poker hand's name and the
-- cards that belong to it. nil unless every one is a face-up playing card of a known
-- suit. Ace is high, and low in A-2-3-4-5.
local function evaluate(cards)
  local n = #cards
  if n == 0 or n > 5 then return nil end
  local by, order = {}, {}
  for _, c in ipairs(cards) do
    if not is_playing(c) or N(c.hidden) ~= 0 or not SUITS[S(c.suit)] then return nil end
    local r = math.floor(N(c.rank))
    if r == 1 then r = 14 end
    if r < 2 or r > 14 then return nil end
    if not by[r] then by[r] = {}; order[#order + 1] = r end
    by[r][#by[r] + 1] = c
  end
  table.sort(order, function(a, b)
    if #by[a] ~= #by[b] then return #by[a] > #by[b] end
    return a > b
  end)
  local flush = n == 5
  for _, c in ipairs(cards) do if S(c.suit) ~= S(cards[1].suit) then flush = false end end
  local straight = false
  if n == 5 and #order == 5 then
    local hi, lo = 0, 99
    for _, r in ipairs(order) do hi = math.max(hi, r); lo = math.min(lo, r) end
    straight = hi - lo == 4 or (by[14] and by[2] and by[3] and by[4] and by[5]) ~= nil
  end
  local top, second = #by[order[1]], order[2] and #by[order[2]] or 0
  local function group(k) local g = {}; for i = 1, k do for _, c in ipairs(by[order[i]]) do g[#g + 1] = c end end; return g end
  if top == 5 then return flush and "Flush five" or "Five of a kind", cards end
  if flush and top == 3 and second == 2 then return "Flush house", cards end
  if straight and flush then return "Straight flush", cards end
  if top == 4 then return "Four of a kind", group(1) end
  if top == 3 and second == 2 then return "Full house", cards end
  if flush then return "Flush", cards end
  if straight then return "Straight", cards end
  if top == 3 then return "Three of a kind", group(1) end
  if top == 2 and second == 2 then return "Two pair", group(2) end
  if top == 2 then return "Pair", group(1) end
  return "High card", { by[order[1]][1] }
end

-- the chips a scoring card adds: its rank, 10 for a face card, 11 for an Ace, nothing
-- while it is debuffed (balatro help 5)
local function card_chips(c)
  if N(c.debuff) ~= 0 then return 0 end
  local r = math.floor(N(c.rank))
  if r == 14 or r == 1 then return 11 end
  if r >= 11 then return 10 end
  return r
end

-- "Full house   (40 + 46) x 4 = 344": the hand's own chips and mult at its level, from
-- the Run tab's list, with the scoring cards' chips. Jokers and card effects are not in it.
local function estimate(name, scoring)
  local list = AREA.state.poker_hands
  if type(list) ~= "table" then return nil end
  for _, h in ipairs(list) do
    if type(h) == "table" and S(h.name):lower() == name:lower() then
      local base, mult = tonumber(h.chips), tonumber(h.mult)
      if not base or not mult then return nil end
      local add = 0
      for _, c in ipairs(scoring) do add = add + card_chips(c) end
      return "(" .. num(base) .. " + " .. num(add) .. ") x " .. num(mult) .. " = " .. num((base + add) * mult)
    end
  end
  return nil
end

-- a name that can sit in a click= command: the game's own item names do ("Oops! All
-- 6s"), a name with markup's own punctuation in it does not
local function plain_name(name)
  name = S(name)
  return name ~= "" and not name:find("[,;|{}@]")
end

-- ------------------------------------------------------- dirty / flush
-- what has come in, for `balhud debug`: per package the messages heard, the whole ones
-- put together, the bursts thrown away and the segments dropped
local STAT = { errors = 0, last_error = nil, flushes = 0, feeds = {} }
local dirty = {}
local flush_pending = false
local flush

local function schedule_flush()
  if flush_pending then return end
  flush_pending = true
  scrye.after(0.3, function() flush() end)
end

-- ------------------------------------------------------ the drawn page
-- (shared snippet, 21 Dec 2026) On a Scrye with plugin API 1.26 the tabs are drawn, not
-- written: bars are meters, and the lines of a page a striped list under its headings.
-- The builders below are not told. They write their page of text as they always did - it
-- is what an older Scrye shows and what the alias prints - and add() files each line a
-- second time, as a row:
--   "-- Power --"              a group heading
--   "Label        value"       a row: the label column is LABEL_W wide on every page, and
--                              two leading spaces make it a sub-row of the row above
--   the same after a ratio     a meter (ratio() and bar() leave their numbers in
--                              meter_next); a tab's meters are gathered above its list
--   anything else              a line of text, as written
-- A line that should read differently when drawn passes its row as add's second argument
-- (false leaves it out). flush() publishes a section's rows under r.<section> and its
-- meters under m.<section>; rich_dress() swaps the panel's text widgets for the drawn ones.
local RICH = (function()
  local maj, min = tostring(scrye.api or ""):match("^(%d+)%.(%d+)")
  maj, min = tonumber(maj), tonumber(min)
  return maj ~= nil and (maj > 1 or (maj == 1 and min >= 26))
end)()
local LABEL_W = 13
local page, meter_next

local function plain(s) return (tostring(s or ""):gsub("@{[^}]*}", ""):gsub("@@", "@")) end
local function flat(s) return (tostring(s or ""):gsub("[\t\r\n]", " ")) end
local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
-- a row by hand: the fields of an entries row, each already markup (esc() what the game sent)
local function rrow(title, note, badge, colour)
  return flat(title) .. "\t" .. flat(note or "") .. "\t" .. flat(badge or "") .. "\t" .. (colour or "")
end

local function file_line(s, head)
  local rows = page.rows
  if head then rows[#rows + 1] = "# " .. flat(head:gsub(" %-%- ", " \u{00B7} ")) ; return end
  if s == "" then return end
  s = flat(s)                 -- a tab in the game's text must not split a row into more fields
  local label, rest = s:sub(1, LABEL_W), s:sub(LABEL_W + 1)
  local name = trim(label)
  local sub = label:find("^  %S") ~= nil
  if rest ~= "" and label:sub(-1) == " " and name ~= "" and not label:find("@", 1, true)
     and not name:find("  ", 1, true) and (sub or label:find("^%u") ~= nil) then
    rest = trim(rest)
    if meter_next and not sub then
      -- the caption is what stood beside the bar, without the bar the text page drew
      local caption = plain(rest):gsub("\u{2588}", ""):gsub("\u{2591}", ""):gsub(string.rep("[#%.]", 10), "")
      caption = trim(caption):gsub("%s%s+", "  ")
      page.meters[#page.meters + 1] = name .. "\t" .. meter_next[1] .. "\t" .. meter_next[2] .. "\t" .. caption
        .. "\t" .. meter_next[3] .. "\t" .. (meter_next[4] or "")
    else
      rows[#rows + 1] = (sub and "> " or "") .. name .. "\t" .. rest
    end
  else
    rows[#rows + 1] = "| " .. s
  end
end

local function mkadd(L)
  return function(s, row)
    s = tostring(s or "")
    local head = s:match("^%-%- (.*) %-%-$")
    if page then
      if row == nil then file_line(s, head) elseif row then page.rows[#page.rows + 1] = row end
    end
    meter_next = nil
    if head then s = "@{accent,bold}" .. s .. "@{}" end
    L[#L + 1] = s
  end
end

local function rich_publish(sec)
  -- a heading whose lines all became meters has nothing left under it
  local out = {}
  for i, r in ipairs(page.rows) do
    local nxt = page.rows[i + 1]
    if r:sub(1, 2) ~= "# " or (nxt and nxt:sub(1, 2) ~= "# ") then out[#out + 1] = r end
  end
  scrye.setState(P .. "r." .. sec, table.concat(out, "\n"))
  scrye.setState(P .. "m." .. sec, table.concat(page.meters, "\n"))
end

-- the one-line summary as the panel's heading: its first part large, the rest under it
local function rich_head(sum)
  local bits = {}
  for b in (tostring(sum or "") .. "   "):gmatch("(.-)   ") do
    b = trim(b)
    if b ~= "" then bits[#bits + 1] = esc(flat(b)) end
  end
  scrye.setState(P .. "r.head", (bits[1] or "") .. "\t" .. table.concat(bits, " \u{00B7} ", 2))
end

local function rich_dress(spec)
  if not RICH then return spec end
  for _, tab in ipairs(spec.tabs) do
    local out = {}
    for _, w in ipairs(tab.widgets) do
      local key = type(w.bind) == "string" and w.bind:sub(1, #P) == P and w.bind:sub(#P + 1) or ""
      if w.type == "value" and key == "summary" then
        out[#out + 1] = { type = "entries", bind = P .. "r.head" }
      elseif w.type == "text" and key ~= "" then
        local sec = key:gsub("_tab$", "")
        out[#out + 1] = { type = "meters", bind = P .. "m." .. sec }
        out[#out + 1] = { type = "entries", bind = P .. "r." .. sec, style = "compact" }
      elseif w.type == "gauge" then
        -- the meters over the list are these
      elseif w.type == "label" and key ~= "" then
        out[#out + 1] = { type = "section", text = tab.title, bind = w.bind }
      else
        out[#out + 1] = w
      end
    end
    tab.widgets = out
  end
  return spec
end

-- ------------------------------------------------------ the generic row
-- For a list nobody has seen filled yet: the item's name, then every other plain field it
-- carries, under the server's own word for it. A figure in the game's notation is
-- written out.
local function field_value(v)
  if type(v) == "string" and v:find("^%-?%d+%.?%d*[eE]%-?%d+$") then return num(v) end
  if type(v) == "number" then return num(v) end
  return S(v)
end

local function describe(it)
  if type(it) ~= "table" then return esc(S(it)) end
  local name = S(it.name)
  local rest = {}
  for _, k in ipairs(sorted_keys(it)) do
    local v = it[k]
    if k ~= "name" and type(v) ~= "table" and S(v) ~= "" then
      rest[#rest + 1] = k .. " " .. field_value(v)
    end
  end
  local out = name ~= "" and esc(name) or ""
  if #rest > 0 then out = out .. col("dim", (name ~= "" and "   " or "") .. table.concat(rest, "  ")) end
  if out == "" then out = col("dim", "(an item with nothing in it)") end
  return out
end

-- a titled block of generic rows; nothing at all for a list that is empty or not sent
local function block(add, title, list, lead)
  if type(list) ~= "table" or #list == 0 then return false end
  if lead then add("") end
  add("-- " .. title .. " (" .. #list .. ") --")
  for _, it in ipairs(list) do add("  " .. describe(it)) end
  return true
end

local function count(list) return type(list) == "table" and #list or 0 end

-- ------------------------------------------------ what is held, in rows
-- An item's price or what it sells for, with its other marks, after its name
local function item_tail(it, price)
  local bits = {}
  if price then bits[#bits + 1] = price end
  local mods = card_mods(it)
  if mods ~= "" then bits[#bits + 1] = mods end
  return #bits > 0 and col("dim", "   " .. table.concat(bits, "   ")) or ""
end

local function item_name(it)
  if is_playing(it) then return (card_face(it)) end
  return S(it.name) ~= "" and S(it.name) or tidy_id(it.centre)
end

-- Jokers and consumables you own. Click one for the game's own explanation; the right
-- button sells it, and uses a consumable - on the picked cards too, for the ones that
-- want targets (`balatro use 1 3 4`).
-- Balatro.State's joker_details: one { id, line1 [, line2 ...] } per Joker you own, the
-- text the game prints under it ("Adds 8 Mult when the hand contains Pair.", "Stored: +4
-- Mult", "Current: +120 Chips"). By the Joker's id: its lines, in order.
local function joker_lines()
  local by = {}
  local list = AREA.state.joker_details
  if type(list) ~= "table" then return by end
  for _, d in ipairs(list) do
    if type(d) == "table" and S(d.id) ~= "" then
      local keys = {}
      for k, v in pairs(d) do
        if type(k) == "string" and k:match("^line%d+$") and S(v) ~= "" then keys[#keys + 1] = k end
      end
      table.sort(keys, function(a, b) return tonumber(a:match("%d+")) < tonumber(b:match("%d+")) end)
      local lines = {}
      for _, k in ipairs(keys) do lines[#lines + 1] = S(d[k]) end
      by[S(d.id)] = lines
    end
  end
  return by
end

-- the details no owned Joker answers to, or that carry something other than an id and
-- lines: those still get a generic block, so nothing the game says goes missing
local function stray_details()
  local own = {}
  if type(AREA.cards.jokers) == "table" then
    for _, j in ipairs(AREA.cards.jokers) do if type(j) == "table" then own[S(j.id)] = true end end
  end
  local out = {}
  local list = AREA.state.joker_details
  if type(list) ~= "table" then return out end
  for _, d in ipairs(list) do
    local plain = type(d) == "table" and own[S(d.id)]
    if plain then
      for k in pairs(d) do if k ~= "id" and not (type(k) == "string" and k:match("^line%d+$")) then plain = false end end
    end
    if not plain then out[#out + 1] = d end
  end
  return out
end

local function owned_rows(add, title, list, what)
  if type(list) ~= "table" or #list == 0 then return end
  add("")
  add("-- " .. title .. " (" .. #list .. ") --")
  local details = what == "joker" and joker_lines() or {}
  for i, it in ipairs(list) do
    if type(it) ~= "table" then
      add("  " .. describe(it))
    else
      local name = item_name(it)
      local shown = esc(name)
      if plain_name(name) then
        local menu = {}
        if what == "consumable" then
          menu[#menu + 1] = "Use|balatro use " .. i
          menu[#menu + 1] = "Use on the picked cards|balhud use " .. i
        end
        -- Jokers score left to right, so their order is yours to set
        if what == "joker" and i > 1 then menu[#menu + 1] = "Move left|balhud joker " .. i .. " left" end
        if what == "joker" and i < #list then menu[#menu + 1] = "Move right|balhud joker " .. i .. " right" end
        menu[#menu + 1] = "Sell for $" .. comma(it.sell_cost) .. "|balatro sell " .. what .. " " .. i
        local view = what == "joker" and ("balatro view joker " .. i) or ("balatro view " .. name)
        shown = "@{info,menu=" .. table.concat(menu, ";") .. ",rclick=" .. view .. ",click=" .. view .. "}" .. esc(name) .. "@{}"
      end
      add(col("dim", string.format("[%d] ", i)) .. shown .. item_tail(it, "sells $" .. comma(it.sell_cost)),
          -- drawn: its place and linked name, its marks as the note, what it sells for as the figure
          rrow(col("dim", i .. "  ") .. shown, col("dim", card_mods(it)), col("dim", "sells ") .. esc("$" .. comma(it.sell_cost))))
      for _, l in ipairs(details[S(it.id)] or {}) do add("    " .. col("accent", l), "| " .. col("accent", l)) end
    end
  end
end

-- The hand, four cards to a line, each under the number the game knows it by. Click a
-- card to pick it (again to put it back); Play and Discard send the picked numbers.
local function hand_rows(add)
  local h = hand()
  if #h == 0 then return end
  add("")
  add("-- Hand (" .. #h .. ") --")
  local line, cells = "", 0
  local marked = {}
  for i, c in ipairs(h) do
    local cell
    if type(c) ~= "table" then
      cell = esc(string.format("[%d] %-5s", i, S(c)))
    else
      local face, width, colour = card_face(c)
      if not is_playing(c) and N(c.hidden) == 0 then face = item_name(c); width = #face; colour = "text" end
      local on = sel_index(card_key(c, i)) ~= nil
      local mark = on and "*" or (N(c.forced) ~= 0 and "!" or " ")
      local num_s = string.format("[%d]", i)
      cell = "@{" .. (on and "warning,bold" or "dim") .. ",click=balhud pick " .. i .. "}" .. num_s .. mark .. "@{}"
             .. "@{" .. colour .. (on and ",bold" or "") .. ",click=balhud pick " .. i .. "}" .. esc(face) .. "@{}"
             .. string.rep(" ", math.max(1, 9 - #num_s - 1 - width))
      if card_mods(c) ~= "" then marked[#marked + 1] = { i, c } end
    end
    line, cells = line .. cell, cells + 1
    if cells == 4 then add((line:gsub("%s+$", ""))); line, cells = "", 0 end
  end
  if cells > 0 then add((line:gsub("%s+$", ""))) end
  for _, m in ipairs(marked) do
    add(col("dim", string.format("[%d] ", m[1])) .. esc((card_face(m[2]))) .. col("dim", "  " .. card_mods(m[2])))
  end

  local pk = picked()
  if #pk == 0 then
    add(col("dim", "click cards to pick up to five, then Play or Discard"))
  else
    local names, cards = {}, {}
    for _, p in ipairs(pk) do
      local face, _, colour = card_face(p.card)
      names[#names + 1] = col(colour, face); cards[#cards + 1] = p.card
    end
    add("Picked       " .. table.concat(names, " "))
    local name, scoring = evaluate(cards)
    if name then
      local est = estimate(name, scoring)
      add("Makes        " .. col("success", name) .. (est and (col("dim", "   base ") .. esc(est)) or ""))
      if est then
        add(col("dim", count(AREA.cards.jokers) > 0 and "             your Jokers and card effects come on top of that"
                                                     or "             card effects come on top of that"))
      end
    end
  end
  if NOTE then add(col("warning", NOTE)) end
end

-- -------------------------------------------------------------- Table tab
local function in_run()
  local st = REC.state
  local phase = S(st.phase)
  if phase == "idle" then return false end
  return phase ~= "" or S(st.deck) ~= "" or S(st.mode) ~= ""
end

local MODES = { solo = "Solo campaign" }

local STATE_COL = { select = "info", playing = "warning", beaten = "success", defeated = "success", locked = "dim" }

-- score against target, from Balatro.Score when it has them, else from the run record
local function score_pair()
  local sc, st = REC.score, REC.state
  local score = S(sc.score) ~= "" and sc.score or st.score
  local target = S(sc.target) ~= "" and sc.target or st.target
  return num(score) or "0", num(target)
end

local function build_table()
  local L = {}
  local add = mkadd(L)
  local st = REC.state
  if not SEEN.state then
    waiting(add, "Balatro.State")
    scrye.setState(P .. "table", table.concat(L, "\n"))
    return
  end
  if not in_run() then
    add("No run.")
    add("Start one with " .. link("info", "balatro new", "balatro new")
        .. col("dim", "   or pick a deck on the Profile tab"))
    scrye.setState(P .. "table", table.concat(L, "\n"))
    return
  end

  local head = deck_name(st.deck)
  if stake_name(st.stake) ~= "" then head = head .. (head ~= "" and "  |  " or "") .. stake_name(st.stake) .. " stake" end
  add("-- " .. esc(head ~= "" and head or "Balatro") .. " --")
  local mode = MODES[S(st.mode)] or nice(st.mode)
  if S(st.challenge_name) ~= "" then mode = "Challenge: " .. S(st.challenge_name) end
  if mode ~= "" then add("Mode         " .. esc(mode)) end
  if S(st.phase) ~= "" then add("Phase        " .. col("info", nice(st.phase))) end
  if st.ante ~= nil then
    add("Ante         " .. esc(comma(st.ante)) .. (N(st.endless) ~= 0 and col("warning", "   endless") or col("dim", " of 8")))
  end
  if st.round ~= nil then add("Round        " .. esc(comma(st.round))) end
  if st.money ~= nil then add("Money        " .. col("success", "$" .. comma(st.money))) end
  if st.hands_left ~= nil or st.discards_left ~= nil then
    add("Hands        " .. esc(comma(st.hands_left)) .. "      Discards  " .. esc(comma(st.discards_left)))
  end
  local score, target = score_pair()
  add("Score        " .. esc(score) .. col("dim", " / ") .. (target and esc(target) or col("dim", "--")))
  if N(st.won) ~= 0 then add(col("success", "Won - balatro endless to go on, balatro finish to stop")) end
  if N(st.paused) ~= 0 then add(col("warning", "Paused - ") .. link("warning", "balatro resume", "balatro resume") .. col("warning", " retries the saved work")) end
  if N(st.processing) ~= 0 then add(col("dim", "the game is working on your last action...")) end
  if N(st.boss_reroll) ~= 0 then add("Boss reroll  " .. esc(S(st.boss_reroll))) end
  if S(st.wheel_result) ~= "" or S(st.wheel_joker) ~= "" then
    add("Wheel        " .. esc(S(st.wheel_result)) .. (S(st.wheel_joker) ~= "" and ("   " .. esc(S(st.wheel_joker))) or ""))
  end

  -- the blind being played, and the hand the game last scored
  local sc = REC.score
  if S(st.blind_name) ~= "" then
    add("")
    add("-- " .. esc(S(st.blind_name)) .. " --")
    local rule = S(st.blind_rule)
    if rule ~= "" and rule ~= "Rule unavailable." then add(col("warning", rule)) end
  end
  -- The hand the game last scored. Score keeps its name, chips and mult into the next
  -- round (16:54: "Two pair 48 x 12" under a boss nobody had played a card against yet);
  -- last_hand is what empties when a round starts, so that is what says there is one.
  if S(sc.last_hand) ~= "" and S(sc.hand_name) ~= "" then
    add("Last hand    " .. esc(S(sc.hand_name))
        .. ((sc.chips ~= nil and sc.mult ~= nil) and ("   " .. col("info", num(sc.chips)) .. col("dim", " x ") .. col("error", num(sc.mult))) or "")
        .. col("dim", " = ") .. esc(num(sc.last_hand)))
  elseif S(sc.last_hand) ~= "" then
    add("Last hand    " .. esc("+" .. num(sc.last_hand)))
  end

  -- the three blinds of this ante; the one that is up is marked
  if type(st.blinds) == "table" and #st.blinds > 0 then
    add("")
    add("-- Blinds --")
    local up = S(st.campaign_slot)
    for _, b in ipairs(st.blinds) do
      if type(b) == "table" then
        local name = S(b.name) ~= "" and S(b.name) or nice(b.slot)
        local target_s = num(b.target) or "--"
        local state = S(b.state)
        local line = (S(b.slot) ~= "" and S(b.slot) == up and col("info", "> ") or "  ")
                     .. esc(name) .. string.rep(" ", math.max(1, 15 - #name))
                     .. string.rep(" ", math.max(0, 9 - #target_s)) .. esc(target_s) .. "  "
                     .. col(STATE_COL[state] or "text", string.format("%-8s", state))
        if S(b.tag) ~= "" then
          line = line .. col("dim", " skip: ") .. esc(tag_name(b.tag))
                 .. (S(b.orbital_hand) ~= "" and col("dim", " (" .. S(b.orbital_hand) .. ")") or "")
        end
        -- drawn: the blind (the one that is up in the info colour), its skip tag as the note,
        -- the score to beat and its state as the badge
        local is_up = S(b.slot) ~= "" and S(b.slot) == up
        add(line, rrow(is_up and col("info", name) or esc(name),
                       (S(b.tag) ~= "" and (col("dim", "skip: ") .. esc(tag_name(b.tag))
                          .. (S(b.orbital_hand) ~= "" and col("dim", " (" .. S(b.orbital_hand) .. ")") or "")) or "")
                       .. (S(b.tag) ~= "" and " \u{00B7} " or "") .. esc(target_s),
                       state, STATE_COL[state] or ""))
        if S(b.slot) == "boss" and S(b.rule) ~= "" then add("    " .. col("warning", S(b.rule)), "| " .. col("warning", S(b.rule))) end
      end
    end
  end

  -- what is held: Jokers and consumables by their number, then the hand
  local jokers, cons = AREA.cards.jokers, AREA.cards.consumables
  if count(jokers) + count(cons) + #hand() == 0 then
    if SEEN.cards then add(""); add(col("dim", "no Jokers, no consumables, no cards in hand")) end
  else
    owned_rows(add, "Jokers", jokers, "joker")
    owned_rows(add, "Consumables", cons, "consumable")
    hand_rows(add)
  end
  block(add, "Joker details", stray_details(), true)
  block(add, "Tags waiting", AREA.state.pending_tags, true)
  scrye.setState(P .. "table", table.concat(L, "\n"))
end

-- ---------------------------------------------------------------- Run tab
local function build_run()
  local L = {}
  local add = mkadd(L)
  local hands, deck = AREA.state.poker_hands, AREA.state.deck_counts
  if count(hands) == 0 and count(deck) == 0 then
    if SEEN.state then add("No run: the poker hands and the deck come with one.") else waiting(add, "Balatro.State") end
    scrye.setState(P .. "run", table.concat(L, "\n"))
    return
  end

  if count(hands) > 0 then
    add("-- Poker hands --")
    add(col("dim", string.format("%-17s %3s  %14s  %6s", "", "Lvl", "Chips x Mult", "Played")), false)
    for _, h in ipairs(hands) do
      if type(h) == "table" then
        local name = S(h.name)
        local cm = (num(h.chips) or "0") .. " x " .. (num(h.mult) or "0")
        local lvl = N(h.level)
        add(esc(name) .. string.rep(" ", math.max(1, 18 - #name))
            .. col(lvl > 1 and "success" or "text", string.format("%3s", comma(lvl))) .. "  "
            .. esc(string.format("%14s", cm)) .. "  "
            .. col(N(h.played) > 0 and "text" or "dim", string.format("%6s", comma(h.played))),
            -- drawn: the hand, chips x mult and how often it was played, its level as the badge
            rrow(esc(name), esc(cm) .. col("dim", " \u{00B7} played " .. comma(h.played)),
                 "lvl " .. comma(lvl), lvl > 1 and "success" or ""))
      end
    end
  end

  if count(deck) > 0 then
    if #L > 0 then add("") end
    -- "All cards" is the heading; the rest go two to a line, left in the pile of the total
    local rows = {}
    local head = "-- Deck --"
    for _, d in ipairs(deck) do
      if type(d) == "table" then
        if S(d.name) == "All cards" then
          head = "-- Deck: " .. comma(d.remaining) .. " of " .. comma(d.total) .. " left to draw --"
        else
          rows[#rows + 1] = d
        end
      end
    end
    add(head)
    local function cell(d)
      local left, total = N(d.remaining), N(d.total)
      local c = (total > 0 and left == 0) and "error" or (left < total and "warning" or "text")
      local name = S(d.name)
      return esc(name) .. string.rep(" ", math.max(1, 10 - #name))
             .. col(c, string.format("%2s", comma(left))) .. col("dim", "/" .. string.format("%-4s", comma(total)))
    end
    for i = 1, #rows, 2 do
      add(cell(rows[i]) .. (rows[i + 1] and ("     " .. cell(rows[i + 1])) or ""))
    end
  end
  scrye.setState(P .. "run", table.concat(L, "\n"))
end

-- --------------------------------------------------------------- Shop tab
-- The three shelves and an opened pack. A row is the item's number, its price (green
-- when the money covers it) and its name: click the name for the game's explanation of
-- it (`balatro view <name>`), right-click to buy it. The record's "shop" is only an id.
local SHELVES = {
  { "cards",    "For sale",      "Buy",    "balatro buy " },
  { "vouchers", "Vouchers",      "Redeem", "balatro redeem " },
  { "boosters", "Booster packs", "Open",   "balatro open " },
  { "pack",     "Opened pack",   "Pick",   "balatro pick " },
}

local function shelf_rows(add, shelf, money)
  local list = AREA.shop[shelf[1]]
  if type(list) ~= "table" or #list == 0 then return end
  add("")
  add("-- " .. shelf[2] .. " (" .. #list .. ") --")
  local free = shelf[1] == "pack"
  for i, it in ipairs(list) do
    if type(it) ~= "table" then
      add("  " .. describe(it))
    else
      local name = item_name(it)
      local cost = N(it.cost)
      local price = free and "" or (col(cost <= money and "success" or "error", string.format("$%-3s", comma(cost))) .. " ")
      local label = shelf[3] .. (free and "" or (" for $" .. comma(cost)))
      local shown
      if is_playing(it) then
        local face, _, colour = card_face(it)
        shown = "@{" .. colour .. ",menu=" .. label .. "|" .. shelf[4] .. i .. ",rclick=" .. shelf[4] .. i .. "}" .. esc(face) .. "@{}"
      elseif plain_name(name) then
        shown = "@{info,menu=" .. label .. "|" .. shelf[4] .. i .. ",rclick=" .. shelf[4] .. i
                .. ",click=balatro view " .. name .. "}" .. esc(name) .. "@{}"
      else
        shown = esc(name)
      end
      local kind = S(it.kind)
      add(col("dim", string.format("[%d] ", i)) .. price .. shown
          .. item_tail(it, (kind ~= "" and kind ~= "Playing" and shelf[1] == "cards") and kind or nil),
          -- drawn: its place and linked name, its kind and marks as the note, the price as the
          -- badge - green when the money covers it, red when it does not
          rrow(col("dim", i .. "  ") .. shown,
               col("dim", trim(((kind ~= "" and kind ~= "Playing" and shelf[1] == "cards") and kind or "") .. "   " .. card_mods(it))),
               free and "" or ("$" .. comma(cost)), free and "" or (cost <= money and "success" or "error")))
    end
  end
end

local function build_shop()
  local L = {}
  local add = mkadd(L)
  if not SEEN.shop then
    waiting(add, "Balatro.Shop")
    scrye.setState(P .. "shop", table.concat(L, "\n"))
    return
  end
  local sh = REC.shop
  local items = 0
  for _, s in ipairs(SHELVES) do items = items + count(AREA.shop[s[1]]) end
  if S(sh.shop) == "" and S(sh.pack) == "" and items == 0 then
    add("The shop is closed.")
    add(col("dim", "it opens when a blind is beaten and you ") .. link("info", "balatro cashout", "balatro cashout"))
    scrye.setState(P .. "shop", table.concat(L, "\n"))
    return
  end
  local money = N(REC.state.money)
  add("-- Shop --")
  if REC.state.money ~= nil then add("Money        " .. col("success", "$" .. comma(money))) end
  if N(sh.reroll_cost) > 0 then
    add("Reroll       " .. col(N(sh.reroll_cost) <= money and "success" or "error", "$" .. comma(sh.reroll_cost)))
  end
  if S(sh.pack) ~= "" or S(sh.pack_kind) ~= "" then
    add("Pack         " .. esc(S(sh.pack_kind) ~= "" and S(sh.pack_kind) or S(sh.pack))
        .. (N(sh.choices) > 0 and col("dim", "   " .. comma(sh.choices) .. " to pick") or "")
        .. "   " .. link("info", "balatro skippack", "skip it"))
  end
  add(col("dim", "click a name for what it does, right-click to buy"))
  for _, s in ipairs(SHELVES) do shelf_rows(add, s, money) end
  scrye.setState(P .. "shop", table.concat(L, "\n"))
end

-- ------------------------------------------------------------ Profile tab
local function build_profile()
  local L = {}
  local add = mkadd(L)
  if not SEEN.profile then
    waiting(add, "Balatro.Profile")
    scrye.setState(P .. "profile", table.concat(L, "\n"))
    return
  end
  local pr = REC.profile

  if pr.solo_runs ~= nil or pr.pvp_matches ~= nil or pr.npc_matches ~= nil then
    add("-- Career --")
    if pr.solo_runs ~= nil then
      add("Solo         " .. esc(comma(pr.solo_runs) .. " runs") .. "   " .. col("success", comma(pr.solo_wins) .. " won")
          .. "   " .. col("dim", comma(pr.solo_losses) .. " lost"))
    end
    if pr.pvp_matches ~= nil then
      add("Players      " .. esc(comma(pr.pvp_matches) .. " matches") .. "   " .. col("success", comma(pr.pvp_wins) .. " won")
          .. "   " .. col("dim", comma(pr.pvp_losses) .. " lost   " .. comma(pr.pvp_draws) .. " drawn"))
    end
    if pr.npc_matches ~= nil then
      add("NPCs         " .. esc(comma(pr.npc_matches) .. " matches") .. "   " .. col("success", comma(pr.npc_wins) .. " won")
          .. "   " .. col("dim", comma(pr.npc_losses) .. " lost"))
    end
    if pr.unlocked_count ~= nil then add("Unlocked     " .. esc(comma(pr.unlocked_count))) end
    if pr.discovered_count ~= nil then add("Discovered   " .. esc(comma(pr.discovered_count))) end
  end

  -- Decks: an unlocked one starts a run with a click (the game refuses while a run is
  -- still going), and with more than one stake earned on it the right button picks one.
  if type(pr.decks) == "table" and #pr.decks > 0 then
    if #L > 0 then add("") end
    local open = 0
    for _, d in ipairs(pr.decks) do if type(d) == "table" and N(d.unlocked) ~= 0 then open = open + 1 end end
    add("-- Decks: " .. open .. " of " .. #pr.decks .. " unlocked --")
    add(col("dim", "click an unlocked deck to start a run with it"))
    for _, d in ipairs(pr.decks) do
      if type(d) == "table" then
        local name = S(d.name) ~= "" and S(d.name) or deck_name(d.id)
        local pad = string.rep(" ", math.max(1, 17 - #name))
        if N(d.unlocked) == 0 then
          add(col("dim", name .. pad .. "locked"), rrow(col("dim", name), "", "locked", "dim"))
        else
          local word = name:match("^(%S+)"):lower()
          local top = math.max(1, math.min(8, math.floor(N(d.max_stake))))
          local shown = col("success", name)
          if plain(word) and not name:find("[,;|{}]") then
            local menu = ""
            if top > 1 then
              local e = {}
              for n = 1, top do e[#e + 1] = STAKES[n] .. " stake|balatro new " .. word .. " " .. n end
              menu = ",menu=" .. table.concat(e, ";") .. ",rclick=balatro new " .. word .. " " .. top
            end
            shown = "@{success" .. menu .. ",click=balatro new " .. word .. "}" .. esc(name) .. "@{}"
          end
          add(shown .. pad .. col("dim", top > 1 and ("up to " .. STAKES[top] .. " stake") or "White stake"),
              rrow(shown, col("dim", top > 1 and ("up to " .. STAKES[top] .. " stake") or "White stake")))
        end
      end
    end
  end

  -- Challenges: an unlocked one starts with a click
  local ch = AREA.profile.challenges
  if count(ch) > 0 then
    if #L > 0 then add("") end
    local open, done = 0, 0
    for _, c in ipairs(ch) do
      if type(c) == "table" then
        if N(c.unlocked) ~= 0 then open = open + 1 end
        if N(c.completed) ~= 0 then done = done + 1 end
      end
    end
    add("-- Challenges: " .. done .. " of " .. #ch .. " completed, " .. open .. " unlocked --")
    for _, c in ipairs(ch) do
      if type(c) == "table" then
        local n, name = math.floor(N(c.number)), S(c.name)
        local lead = esc(string.format("%2d  ", n))
        if N(c.completed) ~= 0 then
          add(lead .. link("success", "balatro challenge " .. n, name) .. col("success", "   completed"),
              rrow(col("dim", lead) .. link("success", "balatro challenge " .. n, name), "", "completed", "success"))
        elseif N(c.unlocked) ~= 0 then
          add(lead .. link("info", "balatro challenge " .. n, name),
              rrow(col("dim", lead) .. link("info", "balatro challenge " .. n, name), "", "open", "info"))
        else
          add(col("dim", string.format("%2d  %s", n, name)), rrow(col("dim", string.format("%2d  %s", n, name)), "", "locked", "dim"))
        end
      end
    end
  end

  local ac = AREA.profile.achievements
  if count(ac) > 0 then
    if #L > 0 then add("") end
    local got = 0
    for _, a in ipairs(ac) do if type(a) == "table" and N(a.earned) ~= 0 then got = got + 1 end end
    add("-- Achievements: " .. got .. " of " .. #ac .. " earned --")
    for _, a in ipairs(ac) do
      if type(a) == "table" then
        add(col(N(a.earned) ~= 0 and "success" or "text", S(a.name))
            .. (S(a.requirement) ~= "" and col("dim", "   " .. S(a.requirement)) or ""),
            rrow(col(N(a.earned) ~= 0 and "success" or "text", S(a.name)), col("dim", S(a.requirement)),
                 N(a.earned) ~= 0 and "earned" or "", "success"))
      end
    end
  end

  -- playing together: three lists that have only ever arrived empty
  block(add, "Matches", AREA.state.matches, #L > 0)
  block(add, "Invitations", AREA.state.invitations, #L > 0)
  block(add, "Tournaments", AREA.state.tournaments, #L > 0)

  local info = REC.info
  if SEEN.info then
    add("")
    add(col("dim", "Balatro rules " .. S(info.rules_version ~= nil and info.rules_version or "?")
        .. (S(info.release) ~= "" and (", " .. S(info.release)) or "")
        .. ((info.ready ~= nil and N(info.ready) == 0) and ", not ready" or "")))
  end
  scrye.setState(P .. "profile", table.concat(L, "\n"))
end

-- ------------------------------------------------------------- one-liner
local function summary()
  if not SEEN.state then return "waiting for the Balatro feed" end
  if not in_run() then return "no run - balatro new starts one" end
  local st = REC.state
  local bits = {}
  if st.ante ~= nil then bits[#bits + 1] = "Ante " .. comma(st.ante) end
  if S(st.phase) ~= "" then bits[#bits + 1] = nice(st.phase) end
  if st.money ~= nil then bits[#bits + 1] = "$" .. comma(st.money) end
  if st.hands_left ~= nil then bits[#bits + 1] = "Hands " .. comma(st.hands_left) end
  if st.discards_left ~= nil then bits[#bits + 1] = "Discards " .. comma(st.discards_left) end
  local score, target = score_pair()
  bits[#bits + 1] = "Score " .. score .. (target and (" / " .. target) or "")
  return table.concat(bits, "   ")
end

local BUILDERS = { table = build_table, run = build_run, shop = build_shop, profile = build_profile }

flush = function()
  flush_pending = false
  STAT.flushes = STAT.flushes + 1
  for sec in pairs(dirty) do
    local b = BUILDERS[sec]
    if b then
      -- a page that cannot be drawn says so, in place, instead of keeping its old text
      page = RICH and { rows = {}, meters = {} } or nil
      local ok, err = pcall(b)
      if ok and page then rich_publish(sec) end
      page = nil
      if not ok then
        STAT.errors = STAT.errors + 1; STAT.last_error = sec .. ": " .. tostring(err)
        scrye.setState(P .. sec, "@{error}This page could not be drawn:@{}\n" .. esc(tostring(err))
                                 .. "\n@{dim}type balhud debug and send what it prints@{}")
      end
    end
  end
  local sum = summary()
  scrye.setState(P .. "summary", sum)
  if RICH then rich_head(sum) end
  dirty = {}
end

local function mark_all()
  for s in pairs(BUILDERS) do dirty[s] = true end
  schedule_flush()
end

-- ---------------------------------------------------------------- feeds
-- Two layers, as the envelope has two. First the pages of one message are gathered (a
-- burst starts on page 1; a page out of turn throws the burst away, so half a message is
-- never read as a whole one). Then the whole message is either a list segment - kept
-- until the last segment of its list is in, and only then put in place of the old list -
-- or the record, which "full": 1 starts over and anything else is merged into.
local ENVELOPE = { full = true, page = true, pages = true, schema = true, snapshot = true,
                   segment = true, segments = true, total = true, area = true, items = true }

local function feed(pkg, key)
  local burst, expect, last = nil, nil, 0
  local seg = {}
  local stat = { pkg = pkg, heard = 0, whole = 0, bad_json = 0, bursts_dropped = 0, segments_dropped = 0, last = "" }
  STAT.feeds[#STAT.feeds + 1] = stat
  local function is_list(v) return type(v) == "table" and v[1] ~= nil end

  local function whole(t)
    SEEN[key] = true
    stat.whole = stat.whole + 1
    local area = t.area
    if type(area) == "string" and area ~= "" then
      local n, of = tonumber(t.segment) or 1, tonumber(t.segments) or 1
      if n == 1 then seg[area] = { items = {}, next = 1 } end
      local s = seg[area]
      if not s or n ~= s.next then seg[area] = nil; stat.segments_dropped = stat.segments_dropped + 1; return end
      if type(t.items) == "table" then
        for _, it in ipairs(t.items) do s.items[#s.items + 1] = it end
      end
      s.next = n + 1
      if n >= of then
        AREA[key][area] = s.items
        seg[area] = nil
        if key == "cards" and area == "hand" then NOTE = nil end
        mark_all()
      end
      return
    end
    local rec = REC[key]
    if tonumber(t.full) == 1 then rec = {} end
    for k, v in pairs(t) do if not ENVELOPE[k] then rec[k] = v end end
    REC[key] = rec
    mark_all()
  end

  scrye.onGmcp(pkg, function(json)
    stat.heard = stat.heard + 1
    stat.last = tostring(json):sub(1, 70)
    local ok, t = pcall(scrye.json.decode, json)
    if not ok or type(t) ~= "table" then stat.bad_json = stat.bad_json + 1; return end
    local page, pages = tonumber(t.page), tonumber(t.pages)
    if not pages then burst = nil; whole(t); return end
    page = page or 1
    if page == 1 then
      burst, expect, last = {}, pages, 0
    elseif not burst or pages ~= expect or page ~= last + 1 then
      burst = nil
      stat.bursts_dropped = stat.bursts_dropped + 1
      return
    end
    last = page
    for k, v in pairs(t) do
      if k ~= "page" and k ~= "pages" then
        if is_list(v) and is_list(burst[k]) then
          for _, e in ipairs(v) do burst[k][#burst[k] + 1] = e end
        else
          burst[k] = v
        end
      end
    end
    if page >= pages then
      local done = burst
      burst = nil
      whole(done)
    end
  end)
end

feed("Balatro.Info", "info")
feed("Balatro.State", "state")
feed("Balatro.Cards", "cards")
feed("Balatro.Shop", "shop")
feed("Balatro.Score", "score")
feed("Balatro.Profile", "profile")

-- ------------------------------------------------------ picking and playing
local function refresh() dirty.table = true; flush() end

-- balhud pick <n>: what a click on a hand card runs
local function pick(n)
  n = tonumber(n)
  local c = n and hand()[n]
  NOTE = nil
  if type(c) ~= "table" then return refresh() end
  local key = card_key(c, n)
  local at = sel_index(key)
  if at then
    table.remove(SEL, at)
  elseif c.selectable ~= nil and N(c.selectable) == 0 then
    NOTE = "the game says that card cannot be picked right now"
  elseif #picked() >= 5 then
    NOTE = "five cards at most - click a picked card to put it back"
  else
    SEL[#SEL + 1] = key
  end
  refresh()
end

-- the picked cards' numbers, in picking order: "1 4 5 6 8"
local function numbers()
  local ns = {}
  for _, p in ipairs(picked()) do ns[#ns + 1] = tostring(p.n) end
  return table.concat(ns, " ")
end

-- Play / Discard: the game's own text command with the picked numbers. Nothing goes out
-- with no card picked, or while the game says it is still working on the last action -
-- the hand on the panel may be about to change, and the numbers with it.
local function act(verb)
  local ns = numbers()
  if ns == "" then
    NOTE = "pick the cards first: click them in the hand"
  elseif N(REC.state.processing) ~= 0 then
    NOTE = "the game is still working on your last action - try again in a moment"
  else
    NOTE = nil
    scrye.send("balatro " .. verb .. " " .. ns)
    SEL = {}
  end
  refresh()
end

local function clear_pick() SEL = {}; NOTE = nil; refresh() end

-- --------------------------------------------------------------- aliases
-- balhud: the table in the output window. ("balatro" itself is the game's own command.)
scrye.addAlias{ pattern = "^balhud$", regex = true, run = function()
  dirty.table = true; flush()
  for line in (scrye.getState(P .. "table") or ""):gmatch("[^\n]+") do
    scrye.print("@{#E0483C,bold}[balatro]@{} " .. line)
  end
end }
-- balhud debug: what the plugin has heard, for when a tab stays on "waiting"
scrye.addAlias{ pattern = "^balhud debug$", regex = true, run = function()
  local function say(s) scrye.print("@{#E0483C,bold}[balatro]@{} " .. s) end
  say("3S Balatro 0.3.0   pages drawn " .. STAT.flushes .. " times   draw errors " .. STAT.errors)
  if STAT.last_error then say("last error: " .. esc(STAT.last_error)) end
  local total = 0
  for _, f in ipairs(STAT.feeds) do
    total = total + f.heard
    say(string.format("%-16s heard %d  whole %d  unreadable %d  bursts dropped %d  segments dropped %d",
                      f.pkg, f.heard, f.whole, f.bad_json, f.bursts_dropped, f.segments_dropped))
    if f.last ~= "" then say("@{dim}   last: " .. esc(f.last) .. "@{}") end
  end
  if total == 0 then
    say("nothing has arrived on any Balatro package since the plugin loaded")
  end
end }
scrye.addAlias{ pattern = "^balhud pick (\\d+)$", regex = true, run = function(n) pick(n) end }
scrye.addAlias{ pattern = "^balhud play$", regex = true, run = function() act("play") end }
scrye.addAlias{ pattern = "^balhud discard$", regex = true, run = function() act("discard") end }
scrye.addAlias{ pattern = "^balhud clear$", regex = true, run = clear_pick }
-- balhud joker <n> left|right: swap Joker n with its neighbour. The game wants the whole
-- new order, every Joker's number (`balatro reorder 2 1`).
scrye.addAlias{ pattern = "^balhud joker (\\d+ (?:left|right))$", regex = true, run = function(arg)
  local n, dir = S(arg):match("^(%d+) (%a+)$")
  n = tonumber(n)
  local have = count(AREA.cards.jokers)
  local m = n and (dir == "left" and n - 1 or n + 1)
  if not n or n < 1 or n > have or m < 1 or m > have then return end
  local order = {}
  for i = 1, have do order[i] = tostring(i) end
  order[n], order[m] = order[m], order[n]
  scrye.send("balatro reorder " .. table.concat(order, " "))
end }
-- balhud use <n>: consumable n on the picked cards (`balatro use 1 3 4`)
scrye.addAlias{ pattern = "^balhud use (\\d+)$", regex = true, run = function(n)
  local ns = numbers()
  scrye.send("balatro use " .. tonumber(n) .. (ns ~= "" and (" " .. ns) or ""))
  SEL = {}; NOTE = nil; refresh()
end }

-- --------------------------------------------------------------- panel
-- The buttons send the game's own text commands, the ones `balatro help 2` documents.
local function cmd(text) return function() scrye.send(text) end end

scrye.addPanel(rich_dress{
  title = "Balatro",
  width = 460,
  accent = "#E0483C",          -- signature: the red of the deck everyone starts with
  tabs = {
    { title = "Table", widgets = {
        { type = "value", text = "", bind = P .. "summary", color = "info" },
        { type = "buttonrow", buttons = {
            { text = "Start blind", action = cmd("balatro blind") },
            { text = "Skip blind",  action = cmd("balatro skip") },
            { text = "Cash out",    action = cmd("balatro cashout") },
            { text = "Status",      action = cmd("balatro status") },
        } },
        { type = "buttonrow", buttons = {
            { text = "Play",      action = function() act("play") end },
            { text = "Discard",   action = function() act("discard") end },
            { text = "Clear",     action = clear_pick },
            { text = "Sort suit", action = cmd("balatro sort") },
            { text = "Sort rank", action = cmd("balatro sort nosuit") },
        } },
        { type = "text", bind = P .. "table" },
    } },
    { title = "Run", widgets = { { type = "text", bind = P .. "run" } } },
    { title = "Shop", widgets = {
        { type = "buttonrow", buttons = {
            { text = "Reroll",     action = cmd("balatro reroll") },
            { text = "Leave shop", action = cmd("balatro leave") },
        } },
        { type = "text", bind = P .. "shop" },
    } },
    { title = "Profile", widgets = { { type = "text", bind = P .. "profile" } } },
  },
})

-- ------------------------------------------------------------------ init
for s in pairs(BUILDERS) do dirty[s] = true end
flush()
