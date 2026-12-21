-- Harness for 3s-balatro. The payloads are the plugin's real input: all but the ones
-- marked STAND-IN are taken, byte for byte, from Goran's four captures of 11 Dec 2026
-- (gmcp-fields-Goran-20261211-153250 / -161232 / -161648 / -161937.md): one Red Deck run at
-- its first blind select, with its first hand dealt, after `balatro sort`, and in its first
-- shop. A capture keeps only the first and newest twelve different payloads of a package,
-- so two pieces are stood in for, in the shape of their neighbours: pages 1-3 of the
-- achievements' segments 2-5, and the last page of the shop's booster list.
--
--   lua5.4 balatro_test.lua      (from anywhere; tests/plugins/run.sh runs them all, as CI does)

local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGIN = HERE .. "../../src/Scrye.App/plugins/3s-balatro/main.lua"

local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end

-- ---- a small JSON reader ----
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
        ws()
        local k = value() ; ws() ; pos = pos + 1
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
      lit = src:match("^%a+", pos)
      pos = pos + #(lit or "")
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
local printed, gmcp_hooks, aliases, state, panel, timers, next_id, sent

local function fresh_client()
  printed, gmcp_hooks, aliases, sent = {}, {}, {}, {}
  state, panel, timers, next_id = {}, nil, {}, 0
  scrye = {
    id = "3s-balatro",
    api = HOST_API,          -- nil for the suite: a host older than the drawn widgets
    tape = (function() TAPES = TAPES or {} ; TAPES[#TAPES + 1] = {} ; return #TAPES end)(),
    print = function(x) printed[#printed + 1] = tostring(x) end,
    json = { decode = decode },
    -- every message a hook is handed goes on this client's tape, for the drawn-panel replay at the end
    onGmcp = function(pkg, fn)
      local tape = TAPES[#TAPES]
      gmcp_hooks[#gmcp_hooks + 1] = { pkg = pkg, fn = function(j)
        local last = tape[#tape]
        if not (last and last[1] == pkg and last[2] == j) then tape[#tape + 1] = { pkg, j } end
        return fn(j)
      end }
    end,
    addAlias = function(a) aliases[#aliases + 1] = a end,
    addPanel = function(pn) panel = pn end,
    setState = function(k, v) state[k] = v ; if DUMP_SEEN and #tostring(v) >= #(DUMP_SEEN[k] or "") then DUMP_SEEN[k] = tostring(v) end end,
    getState = function(k) return state[k] end,
    send = function(x) sent[#sent + 1] = tostring(x) end,
    after = function(d, fn) next_id = next_id + 1; timers[next_id] = fn; return next_id end,
    every = function() return 0 end,
    cancel = function() end,
  }
end

local function gmcp(pkg, ...)
  for _, json in ipairs({ ... }) do
    for _, h in ipairs(gmcp_hooks) do if h.pkg == pkg then h.fn(json) end end
  end
end
local function fire_timers()
  for _ = 1, 4 do
    local due = {}
    for id, fn in pairs(timers) do due[#due + 1] = { id = id, fn = fn } end
    if #due == 0 then return end
    table.sort(due, function(a, b) return a.id < b.id end)
    for _, d in ipairs(due) do timers[d.id] = nil; d.fn() end
  end
end
local function st(k) return tostring(state["plugin.3s-balatro." .. k] or "") end
local function said(pat)
  for _, l in ipairs(printed) do if l:find(pat, 1, true) then return true end end
  return false
end
local function line_of(text, needle)
  for l in text:gmatch("[^\n]+") do if l:find(needle, 1, true) then return l end end
  return ""
end
local function at(text, needle, from) return text:find(needle, from or 1, true) end
local function count_of(text, needle) return select(2, text:gsub(needle:gsub("%p", "%%%0"), "")) end

-- ---- payloads, verbatim from the four captures of 11 Dec 2026 (gmcp-fields-Goran-20261211-*.md) ----
local ST_IDLE = [==[{ "target": "", "session": "", "tournament_segments": 1, "snapshot": ":0:0:0:lobby:0:match:0:event:", "full": 1, "wheel_seq": 0, "score": "", "blind_name": "", "challenge_name": "", "hands_left": 0, "paused": 0, "wheel_result": "", "ante": 0, "blind": "", "blind_rule": "", "stake": 0, "money": 0, "processing": 0, "mode": "", "round": 0, "discards_left": 0, "wheel_joker": "", "state_segments": 1, "deck": "", "multiplayer_segments": 1, "phase": "idle", "revision": 0, "schema": 1 }]==]
local ST_P1 = [==[{ "ante": 1, "full": 1, "blind": "", "blind_name": "", "blind_rule": "Rule unavailable.", "pages": 5, "page": 1 }]==]
local ST_P2 = [==[{ "pages": 5, "page": 2, "blinds": [ { "tag": "tag_charm", "target": "3e2", "blind": "bl_small", "state": "select", "slot": "small", "orbital_hand": "", "rule": "Reach the chip target before your hands run out.", "name": "Small Blind" }, { "tag": "tag_d_six", "target": "4.5e2", "blind": "bl_big", "state": "locked", "slot": "big", "orbital_hand": "", "rule": "Reach the chip target before your hands run out.", "name": "Big Blind" } ], "full": 1 }]==]
local ST_P3 = [==[{ "pages": 5, "page": 3, "blinds": [ { "tag": "", "target": "6e2", "blind": "bl_window", "state": "locked", "slot": "boss", "orbital_hand": "", "rule": "Diamonds are debuffed.", "name": "The Window" } ], "full": 1 }]==]
local ST_P4 = [==[{ "target": "", "session": "user-18091-1796999529-971043765", "tournament_segments": 1, "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "campaign_slot": "small", "full": 1, "score": "0", "endless": 0, "pages": 5, "challenge_name": "", "hands_left": 0, "paused": 0, "stake": 1, "boss_reroll": 0, "money": 4, "processing": 0, "mode": "solo", "round": 0, "discards_left": 0, "state_segments": 1, "deck": "b_red", "multiplayer_segments": 1, "phase": "blind_select", "revision": 0, "page": 4, "schema": 1 }]==]
local ST_P5 = [==[{ "wheel_result": "", "full": 1, "wheel_joker": "", "wheel_seq": 0, "pages": 5, "won": 0, "page": 5 }]==]
local PH_S1_P1 = [==[{ "full": 1, "items": [ { "level": 1, "chips": "1e2", "name": "Straight flush", "mult": "8e0", "played": 0 }, { "level": 1, "chips": "6e1", "name": "Four of a kind", "mult": "7e0", "played": 0 }, { "level": 1, "chips": "4e1", "name": "Full house", "mult": "4e0", "played": 0 }, { "level": 1, "chips": "3.5e1", "name": "Flush", "mult": "4e0", "played": 0 }, { "level": 1, "chips": "3e1", "name": "Straight", "mult": "4e0", "played": 0 }, { "level": 1, "chips": "3e1", "name": "Three of a kind", "mult": "3e0", "played": 0 } ], "pages": 2, "revision": 0, "page": 1, "area": "poker_hands", "schema": 1 }]==]
local PH_S1_P2 = [==[{ "total": 9, "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "segment": 1, "pages": 2, "segments": 2, "session": "user-18091-1796999529-971043765", "page": 2 }]==]
local PH_S2 = [==[{ "total": 9, "items": [ { "level": 1, "chips": "2e1", "name": "Two pair", "mult": "2e0", "played": 0 }, { "level": 1, "chips": "1e1", "name": "Pair", "mult": "2e0", "played": 0 }, { "level": 1, "chips": "5e0", "name": "High card", "mult": "1e0", "played": 0 } ], "segment": 2, "segments": 2, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "poker_hands" }]==]
local DK_S1_P1 = [==[{ "items": [ { "remaining": 52, "total": 52, "name": "All cards" }, { "remaining": 13, "total": 13, "name": "Spades" }, { "remaining": 13, "total": 13, "name": "Hearts" }, { "remaining": 13, "total": 13, "name": "Clubs" }, { "remaining": 13, "total": 13, "name": "Diamonds" }, { "remaining": 4, "total": 4, "name": "Ace" } ], "segment": 1, "segments": 4, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "pages": 2, "revision": 0, "page": 1, "schema": 1, "area": "deck_counts" }]==]
local DK_S1_P2 = [==[{ "pages": 2, "total": 19, "page": 2, "full": 1 }]==]
local DK_S2 = [==[{ "total": 19, "items": [ { "remaining": 4, "total": 4, "name": "King" }, { "remaining": 4, "total": 4, "name": "Queen" }, { "remaining": 4, "total": 4, "name": "Jack" }, { "remaining": 4, "total": 4, "name": "10" }, { "remaining": 4, "total": 4, "name": "9" }, { "remaining": 4, "total": 4, "name": "8" } ], "segment": 2, "segments": 4, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "deck_counts" }]==]
local DK_S3 = [==[{ "total": 19, "items": [ { "remaining": 4, "total": 4, "name": "7" }, { "remaining": 4, "total": 4, "name": "6" }, { "remaining": 4, "total": 4, "name": "5" }, { "remaining": 4, "total": 4, "name": "4" }, { "remaining": 4, "total": 4, "name": "3" }, { "remaining": 4, "total": 4, "name": "2" } ], "segment": 3, "segments": 4, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "deck_counts" }]==]
local DK_S4 = [==[{ "total": 19, "items": [ { "remaining": 0, "total": 0, "name": "Stone" } ], "segment": 4, "segments": 4, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "deck_counts" }]==]
local TAGS = [==[{ "total": 0, "items": [ ], "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "pending_tags" }]==]
local JDET = [==[{ "total": 0, "items": [ ], "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "joker_details" }]==]
local MATCHES = [==[{ "total": 0, "items": [ ], "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "matches" }]==]
local INVITES = [==[{ "total": 0, "items": [ ], "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "invitations" }]==]
local TOURNEYS = [==[{ "total": 0, "items": [ ], "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "tournaments" }]==]
local C_HAND = [==[{ "total": 0, "items": [ ], "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "hand" }]==]
local C_JOKERS = [==[{ "total": 0, "items": [ ], "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "jokers" }]==]
local C_CONS = [==[{ "total": 0, "items": [ ], "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "consumables" }]==]
local SH_REC = [==[{ "shop": "", "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "choices": 0, "full": 1, "pack": "", "reroll_cost": 0, "pack_kind": "", "revision": 0, "schema": 1 }]==]
local SH_CARDS = [==[{ "total": 0, "items": [ ], "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "cards" }]==]
local SH_VOUCH = [==[{ "total": 0, "items": [ ], "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "vouchers" }]==]
local SH_BOOST = [==[{ "total": 0, "items": [ ], "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "boosters" }]==]
local SH_PACK = [==[{ "total": 0, "items": [ ], "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "pack" }]==]
local SCORE = [==[{ "target": "", "chips": "", "hand_name": "", "session": "user-18091-1796999529-971043765", "mult": "", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "last_hand": "", "score": "0", "revision": 0, "schema": 1 }]==]
local INFO = [==[{ "art_version": 1, "ready": 1, "wizard_only": 0, "joker_details": 1, "session": "user-18091-1796999529-971043765", "rules_version": 1, "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "command": "balatro do <session> <revision> <action> [stable ids]", "release": "public", "full": 1, "private_test": 0, "revision": 0, "schema": 1 }]==]
local PR_P1 = [==[{ "pages": 5, "ansi": 1, "page": 1, "full": 1 }]==]
local PR_P2 = [==[{ "pages": 5, "decks": [ { "id": "b_abandoned", "name": "Abandoned Deck", "max_stake": 1, "unlocked": 0 }, { "id": "b_anaglyph", "name": "Anaglyph Deck", "max_stake": 1, "unlocked": 0 }, { "id": "b_black", "name": "Black Deck", "max_stake": 1, "unlocked": 0 }, { "id": "b_blue", "name": "Blue Deck", "max_stake": 1, "unlocked": 0 }, { "id": "b_checkered", "name": "Checkered Deck", "max_stake": 1, "unlocked": 0 }, { "id": "b_erratic", "name": "Erratic Deck", "max_stake": 1, "unlocked": 0 } ], "page": 2, "full": 1 }]==]
local PR_P3 = [==[{ "pages": 5, "decks": [ { "id": "b_ghost", "name": "Ghost Deck", "max_stake": 1, "unlocked": 0 }, { "id": "b_green", "name": "Green Deck", "max_stake": 1, "unlocked": 0 }, { "id": "b_magic", "name": "Magic Deck", "max_stake": 1, "unlocked": 0 }, { "id": "b_nebula", "name": "Nebula Deck", "max_stake": 1, "unlocked": 0 }, { "id": "b_painted", "name": "Painted Deck", "max_stake": 1, "unlocked": 0 }, { "id": "b_plasma", "name": "Plasma Deck", "max_stake": 1, "unlocked": 0 }, { "id": "b_red", "name": "Red Deck", "max_stake": 1, "unlocked": 1 } ], "page": 3, "full": 1 }]==]
local PR_P4 = [==[{ "pages": 5, "decks": [ { "id": "b_yellow", "name": "Yellow Deck", "max_stake": 1, "unlocked": 0 }, { "id": "b_zodiac", "name": "Zodiac Deck", "max_stake": 1, "unlocked": 0 } ], "page": 4, "full": 1 }]==]
local PR_P5 = [==[{ "npc_matches": 0, "pvp_matches": 0, "session": "user-18091-1796999529-971043765", "npc_wins": 0, "pvp_losses": 0, "pvp_draws": 0, "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "pages": 5, "solo_runs": 0, "unlocked_count": 224, "solo_wins": 0, "pvp_wins": 0, "profile_segments": 1, "discovered_count": 1, "solo_losses": 0, "npc_losses": 0, "revision": 0, "page": 5, "width": 65, "schema": 1 }]==]
local CH_S1_P1 = [==[{ "items": [ { "completed": 0, "number": 1, "name": "The Omelette", "unlocked": 0 }, { "completed": 0, "number": 2, "name": "15 Minute City", "unlocked": 0 }, { "completed": 0, "number": 3, "name": "Rich get Richer", "unlocked": 0 }, { "completed": 0, "number": 4, "name": "On a Knife's Edge", "unlocked": 0 }, { "completed": 0, "number": 5, "name": "X-ray Vision", "unlocked": 0 }, { "completed": 0, "number": 6, "name": "Mad World", "unlocked": 0 } ], "segment": 1, "segments": 4, "full": 1, "pages": 2, "revision": 0, "schema": 1, "area": "challenges", "page": 1 }]==]
local CH_P2 = [==[{ "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "total": 20, "full": 1, "pages": 2, "session": "user-18091-1796999529-971043765", "page": 2 }]==]
local CH_S2_P1 = [==[{ "items": [ { "completed": 0, "number": 7, "name": "Luxury Tax", "unlocked": 0 }, { "completed": 0, "number": 8, "name": "Non-Perishable", "unlocked": 0 }, { "completed": 0, "number": 9, "name": "Medusa", "unlocked": 0 }, { "completed": 0, "number": 10, "name": "Double or Nothing", "unlocked": 0 }, { "completed": 0, "number": 11, "name": "Typecast", "unlocked": 0 }, { "completed": 0, "number": 12, "name": "Inflation", "unlocked": 0 } ], "segment": 2, "segments": 4, "full": 1, "pages": 2, "revision": 0, "schema": 1, "area": "challenges", "page": 1 }]==]
local CH_S3_P1 = [==[{ "items": [ { "completed": 0, "number": 13, "name": "Bram Poker", "unlocked": 0 }, { "completed": 0, "number": 14, "name": "Fragile", "unlocked": 0 }, { "completed": 0, "number": 15, "name": "Monolith", "unlocked": 0 }, { "completed": 0, "number": 16, "name": "Blast Off", "unlocked": 0 }, { "completed": 0, "number": 17, "name": "Five-Card Draw", "unlocked": 0 }, { "completed": 0, "number": 18, "name": "Golden Needle", "unlocked": 0 } ], "segment": 3, "segments": 4, "full": 1, "pages": 2, "revision": 0, "schema": 1, "area": "challenges", "page": 1 }]==]
local CH_S4 = [==[{ "total": 20, "items": [ { "completed": 0, "number": 19, "name": "Cruelty", "unlocked": 0 }, { "completed": 0, "number": 20, "name": "Jokerless", "unlocked": 0 } ], "segment": 4, "segments": 4, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "challenges" }]==]
local AC_S1_P1 = [==[{ "items": [ { "name": "Ante Up", "earned": 0, "requirement": "Reach Ante 4." }, { "name": "Ante Upper", "earned": 0, "requirement": "Reach Ante 8." }, { "name": "Heads Up", "earned": 0, "requirement": "Win a run." }, { "name": "Low Stakes", "earned": 0, "requirement": "Win at Red stake or higher." }, { "name": "Mid Stakes", "earned": 0, "requirement": "Win at Black stake or higher." }, { "name": "High Stakes", "earned": 0, "requirement": "Win at Gold stake." } ], "full": 1, "pages": 2, "revision": 0, "page": 1, "area": "achievements" }]==]
local AC_S1_P2 = [==[{ "total": 31, "segment": 1, "session": "user-18091-1796999529-971043765", "segments": 6, "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "pages": 2, "schema": 1, "page": 2 }]==]
local AC_S2_P4 = [==[{ "total": 31, "segment": 2, "segments": 6, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "pages": 4, "revision": 0, "page": 4, "schema": 1 }]==]
local AC_S3_P4 = [==[{ "total": 31, "segment": 3, "segments": 6, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "pages": 4, "revision": 0, "page": 4, "schema": 1 }]==]
local AC_S4_P4 = [==[{ "total": 31, "segment": 4, "segments": 6, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "pages": 4, "revision": 0, "page": 4, "schema": 1 }]==]
local AC_S5_P4 = [==[{ "total": 31, "segment": 5, "segments": 6, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "pages": 4, "revision": 0, "page": 4, "schema": 1 }]==]
local AC_S6 = [==[{ "total": 31, "items": [ { "name": "Completionist Plus Plus", "earned": 0, "requirement": "Win at Gold stake with every Joker." } ], "segment": 6, "segments": 6, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:0:0:0:lobby:0:match:0:event:", "full": 1, "revision": 0, "schema": 1, "area": "achievements" }]==]
-- the first hand as dealt (16:12): 5S QC QS 8D 10S 3C, then 8C QH - one card to a page
local HAND_DEALT = {
  [==[{ "pages": 8, "page": 1, "area": "hand", "full": 1 }]==],
  [==[{ "pages": 8, "page": 2, "items": [ { "sell_cost": 0, "seal": "", "rank": 5, "enhancement": "c_base", "art": "playing\/spades_5", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Spades", "id": "i-077766416724145956602028107", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "pages": 8, "page": 3, "items": [ { "sell_cost": 0, "seal": "", "rank": 12, "enhancement": "c_base", "art": "playing\/clubs_12", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Clubs", "id": "i-537920053508286893610847847", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "pages": 8, "page": 4, "items": [ { "sell_cost": 0, "seal": "", "rank": 12, "enhancement": "c_base", "art": "playing\/spades_12", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Spades", "id": "i-195270432969334859555214413", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "pages": 8, "page": 5, "items": [ { "sell_cost": 0, "seal": "", "rank": 8, "enhancement": "c_base", "art": "playing\/diamonds_8", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Diamonds", "id": "i-708257069715912546689589721", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "pages": 8, "page": 6, "items": [ { "sell_cost": 0, "seal": "", "rank": 10, "enhancement": "c_base", "art": "playing\/spades_10", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Spades", "id": "i-472312696864933017899977562", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "pages": 8, "page": 7, "items": [ { "sell_cost": 0, "seal": "", "rank": 3, "enhancement": "c_base", "art": "playing\/clubs_3", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Clubs", "id": "i-611822872156098089683367314", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "total": 8, "segment": 1, "segments": 2, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:1:0:0:lobby:0:match:0:event:", "full": 1, "pages": 8, "revision": 1, "page": 8, "schema": 1 }]==],
  [==[{ "pages": 4, "page": 1, "area": "hand", "full": 1 }]==],
  [==[{ "pages": 4, "page": 2, "items": [ { "sell_cost": 0, "seal": "", "rank": 8, "enhancement": "c_base", "art": "playing\/clubs_8", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Clubs", "id": "i-212324256897100683756163645", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "pages": 4, "page": 3, "items": [ { "sell_cost": 0, "seal": "", "rank": 12, "enhancement": "c_base", "art": "playing\/hearts_12", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Hearts", "id": "i-657560718983340800894545344", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "total": 8, "segment": 2, "segments": 2, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:1:0:0:lobby:0:match:0:event:", "full": 1, "pages": 4, "revision": 1, "page": 4, "schema": 1 }]==],
}
-- the same hand after `balatro sort` (16:16): QS 10S 5S QH QC 8C, then 3C 8D
local HAND_SORTED = {
  [==[{ "pages": 8, "page": 1, "area": "hand", "full": 1 }]==],
  [==[{ "pages": 8, "page": 2, "items": [ { "sell_cost": 0, "seal": "", "rank": 12, "enhancement": "c_base", "art": "playing\/spades_12", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Spades", "id": "i-195270432969334859555214413", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "pages": 8, "page": 3, "items": [ { "sell_cost": 0, "seal": "", "rank": 10, "enhancement": "c_base", "art": "playing\/spades_10", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Spades", "id": "i-472312696864933017899977562", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "pages": 8, "page": 4, "items": [ { "sell_cost": 0, "seal": "", "rank": 5, "enhancement": "c_base", "art": "playing\/spades_5", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Spades", "id": "i-077766416724145956602028107", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "pages": 8, "page": 5, "items": [ { "sell_cost": 0, "seal": "", "rank": 12, "enhancement": "c_base", "art": "playing\/hearts_12", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Hearts", "id": "i-657560718983340800894545344", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "pages": 8, "page": 6, "items": [ { "sell_cost": 0, "seal": "", "rank": 12, "enhancement": "c_base", "art": "playing\/clubs_12", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Clubs", "id": "i-537920053508286893610847847", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "pages": 8, "page": 7, "items": [ { "sell_cost": 0, "seal": "", "rank": 8, "enhancement": "c_base", "art": "playing\/clubs_8", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Clubs", "id": "i-212324256897100683756163645", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "total": 8, "segment": 1, "segments": 2, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:2:0:0:lobby:0:match:0:event:", "full": 1, "pages": 8, "revision": 2, "page": 8, "schema": 1 }]==],
  [==[{ "pages": 4, "page": 1, "area": "hand", "full": 1 }]==],
  [==[{ "pages": 4, "page": 2, "items": [ { "sell_cost": 0, "seal": "", "rank": 3, "enhancement": "c_base", "art": "playing\/clubs_3", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Clubs", "id": "i-611822872156098089683367314", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "pages": 4, "page": 3, "items": [ { "sell_cost": 0, "seal": "", "rank": 8, "enhancement": "c_base", "art": "playing\/diamonds_8", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Diamonds", "id": "i-708257069715912546689589721", "edition": "", "name": "Default Base", "centre": "c_base" } ], "full": 1 }]==],
  [==[{ "total": 8, "segment": 2, "segments": 2, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:2:0:0:lobby:0:match:0:event:", "full": 1, "pages": 4, "revision": 2, "page": 4, "schema": 1 }]==],
}
-- the first shop (16:19): its record, the two Jokers, the voucher, the two packs (their last page is a STAND-IN, below)
local SHOP_OPEN = {
  [==[{ "shop": "user-18091-1796999529-971043765:shop:1", "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:4:0:0:lobby:0:match:0:event:", "choices": 0, "full": 1, "pack": "", "reroll_cost": 5, "pack_kind": "", "revision": 4, "schema": 1 }]==],
  [==[{ "pages": 4, "page": 1, "area": "cards", "full": 1 }]==],
  [==[{ "pages": 4, "page": 2, "items": [ { "sell_cost": 3, "seal": "", "rank": 0, "enhancement": "", "art": "centers\/j_trousers", "hidden": 0, "selectable": 1, "cost": 6, "debuff": 0, "kind": "Joker", "stickers": "", "suit": "", "id": "i-901853658201777994111766237", "edition": "", "name": "Spare Trousers", "centre": "j_trousers" } ], "full": 1 }]==],
  [==[{ "pages": 4, "page": 3, "items": [ { "sell_cost": 1, "seal": "", "rank": 0, "enhancement": "", "art": "centers\/j_jolly", "hidden": 0, "selectable": 1, "cost": 3, "debuff": 0, "kind": "Joker", "stickers": "", "suit": "", "id": "i-466808672787545124622176066", "edition": "", "name": "Jolly Joker", "centre": "j_jolly" } ], "full": 1 }]==],
  [==[{ "total": 2, "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:4:0:0:lobby:0:match:0:event:", "full": 1, "pages": 4, "revision": 4, "page": 4, "schema": 1 }]==],
  [==[{ "items": [ { "sell_cost": 5, "seal": "", "rank": 0, "enhancement": "", "art": "centers\/v_clearance_sale", "hidden": 0, "selectable": 1, "cost": 10, "debuff": 0, "kind": "Voucher", "stickers": "", "suit": "", "id": "i-564747819546934281077893621", "edition": "", "name": "Clearance Sale", "centre": "v_clearance_sale" } ], "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "full": 1, "pages": 2, "revision": 4, "page": 1, "schema": 1, "area": "vouchers" }]==],
  [==[{ "total": 1, "snapshot": "user-18091-1796999529-971043765:4:0:0:lobby:0:match:0:event:", "full": 1, "pages": 2, "page": 2 }]==],
  [==[{ "pages": 4, "page": 1, "area": "boosters", "full": 1 }]==],
  [==[{ "pages": 4, "page": 2, "items": [ { "sell_cost": 2, "seal": "", "rank": 0, "enhancement": "", "art": "centers\/p_buffoon_normal_2", "hidden": 0, "selectable": 1, "cost": 4, "debuff": 0, "kind": "Booster", "stickers": "", "suit": "", "id": "i-761762873623117288958638562", "edition": "", "name": "Buffoon Pack", "centre": "p_buffoon_normal_2" } ], "full": 1 }]==],
  [==[{ "pages": 4, "page": 3, "items": [ { "sell_cost": 2, "seal": "", "rank": 0, "enhancement": "", "art": "centers\/p_buffoon_normal_2", "hidden": 0, "selectable": 1, "cost": 4, "debuff": 0, "kind": "Booster", "stickers": "", "suit": "", "id": "i-995108090687044444081197390", "edition": "", "name": "Buffoon Pack", "centre": "p_buffoon_normal_2" } ], "full": 1 }]==],
}
local SCORED = [==[{ "target": "3e2", "chips": "8.6e1", "hand_name": "Full house", "session": "user-18091-1796999529-971043765", "mult": "4e0", "snapshot": "user-18091-1796999529-971043765:4:0:0:lobby:0:match:0:event:", "full": 1, "last_hand": "3.44e2", "score": "3.44e2", "revision": 4, "schema": 1 }]==]
-- from the fifth capture (17:02, in the third shop): the score as a new round starts with the
-- last round's hand still in it, the score after the boss, the three Jokers as owned
-- (pages 1-4 of that list are STAND-INS below; this is its real last page), their details,
-- the blinds once one is defeated, and a planet card for sale
local SCORE_STALE = [==[{ "target": "6e2", "chips": "4.8e1", "hand_name": "Two pair", "session": "user-18091-1796999529-971043765", "mult": "1.2e1", "snapshot": "user-18091-1796999529-971043765:14:0:0:lobby:0:match:0:event:", "full": 1, "last_hand": "", "score": "0", "revision": 14, "schema": 1 }]==]
local SCORE_BOSS = [==[{ "target": "6e2", "chips": "1.62e2", "hand_name": "Two pair", "session": "user-18091-1796999529-971043765", "mult": "1.4e1", "snapshot": "user-18091-1796999529-971043765:15:0:0:lobby:0:match:0:event:", "full": 1, "last_hand": "2.268e3", "score": "2.268e3", "revision": 15, "schema": 1 }]==]
local JOKERS_P5 = [==[{ "total": 3, "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:16:0:0:lobby:0:match:0:event:", "full": 1, "pages": 5, "revision": 16, "page": 5, "schema": 1 }]==]
local JOKER_DETAILS = [==[{ "total": 3, "items": [ { "id": "i-466808672787545124622176066", "line1": "Adds 8 Mult when the hand contains Pair." }, { "id": "i-901853658201777994111766237", "line1": "Stored: +4 Mult" }, { "id": "i-402449990101515364151339898", "line1": "Current: +120 Chips" } ], "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:16:0:0:lobby:0:match:0:event:", "full": 1, "revision": 16, "schema": 1, "area": "joker_details" }]==]
local BLINDS_P2 = [==[{ "pages": 5, "page": 2, "blinds": [ { "tag": "tag_charm", "target": "3e2", "blind": "bl_small", "state": "defeated", "slot": "small", "orbital_hand": "", "rule": "Reach the chip target before your hands run out.", "name": "Small Blind" }, { "tag": "tag_d_six", "target": "4.5e2", "blind": "bl_big", "state": "select", "slot": "big", "orbital_hand": "", "rule": "Reach the chip target before your hands run out.", "name": "Big Blind" } ], "full": 1 }]==]
local SHOP3_MERCURY = [==[{ "pages": 4, "page": 2, "items": [ { "sell_cost": 1, "seal": "", "rank": 0, "enhancement": "", "art": "centers\/c_mercury", "hidden": 0, "selectable": 1, "cost": 3, "debuff": 0, "kind": "Planet", "stickers": "", "suit": "", "id": "i-641248114738558806521393661", "edition": "", "name": "Mercury", "centre": "c_mercury" } ], "full": 1 }]==]

-- ---- STAND-INS: the pieces the captures did not keep ----
-- the last page of the shop's booster list: the envelope, as the cards list's own last page has it
local BOOST_P4 = '{ "total": 2, "segment": 1, "segments": 1, "session": "user-18091-1796999529-971043765", "snapshot": "user-18091-1796999529-971043765:4:0:0:lobby:0:match:0:event:", "full": 1, "pages": 4, "revision": 4, "page": 4, "schema": 1 }'
-- pages 1-3 of an achievements segment: two goals a page, six a segment
local function ac_pages(seg)
  local out = {}
  for p = 1, 3 do
    local a, b = (seg - 1) * 6 + (p - 1) * 2 + 1, (seg - 1) * 6 + (p - 1) * 2 + 2
    out[p] = string.format('{ "items": [ { "name": "Stand-in %d", "earned": 0, "requirement": "Goal %d." }, { "name": "Stand-in %d", "earned": 0, "requirement": "Goal %d." } ], "full": 1, "pages": 4, "page": %d%s }',
                           a, a, b, b, p, p == 1 and ', "area": "achievements"' or "")
  end
  return out[1], out[2], out[3]
end

-- the whole login burst, in the order the packages' own lists arrive
local function login()
  gmcp("Balatro.Info", INFO)
  gmcp("Balatro.Profile", PR_P1, PR_P2, PR_P3, PR_P4, PR_P5)
  gmcp("Balatro.Profile", CH_S1_P1, CH_P2, CH_S2_P1, CH_P2, CH_S3_P1, CH_P2, CH_S4)
  gmcp("Balatro.Profile", AC_S1_P1, AC_S1_P2)
  for seg, last in ipairs({ false, AC_S2_P4, AC_S3_P4, AC_S4_P4, AC_S5_P4 }) do
    if last then
      local a, b, c = ac_pages(seg)
      gmcp("Balatro.Profile", a, b, c, last)
    end
  end
  gmcp("Balatro.Profile", AC_S6)
  gmcp("Balatro.State", ST_P1, ST_P2, ST_P3, ST_P4, ST_P5)
  gmcp("Balatro.State", PH_S1_P1, PH_S1_P2, PH_S2)
  gmcp("Balatro.State", DK_S1_P1, DK_S1_P2, DK_S2, DK_S3, DK_S4)
  gmcp("Balatro.State", TAGS, JDET, MATCHES, INVITES, TOURNEYS)
  gmcp("Balatro.Cards", C_HAND, C_JOKERS, C_CONS)
  gmcp("Balatro.Shop", SH_REC, SH_CARDS, SH_VOUCH, SH_BOOST, SH_PACK)
  gmcp("Balatro.Score", SCORE)
  fire_timers()
end

local function send_all(pkg, list) for _, j in ipairs(list) do gmcp(pkg, j) end end

-- the three owned Jokers, one to a page as the two-Joker list of 16:5x came (its pages are
-- in the capture; the three-Joker list's first four pages are not). Jolly Joker and Spare
-- Trousers are their real items; Banner's is the same shape with its id from joker_details.
local JOKERS_P1 = '{ "pages": 5, "page": 1, "area": "jokers", "full": 1 }'
local JOKERS_P2 = [==[{ "pages": 5, "page": 2, "items": [ { "sell_cost": 1, "seal": "", "rank": 0, "enhancement": "", "art": "centers\/j_jolly", "hidden": 0, "selectable": 1, "cost": 0, "debuff": 0, "kind": "Joker", "stickers": "", "suit": "", "id": "i-466808672787545124622176066", "edition": "", "name": "Jolly Joker", "centre": "j_jolly" } ], "full": 1 }]==]
local JOKERS_P3 = [==[{ "pages": 5, "page": 3, "items": [ { "sell_cost": 3, "seal": "", "rank": 0, "enhancement": "", "art": "centers\/j_trousers", "hidden": 0, "selectable": 1, "cost": 0, "debuff": 0, "kind": "Joker", "stickers": "", "suit": "", "id": "i-901853658201777994111766237", "edition": "", "name": "Spare Trousers", "centre": "j_trousers" } ], "full": 1 }]==]
local JOKERS_P4 = '{ "pages": 5, "page": 4, "items": [ { "sell_cost": 2, "seal": "", "rank": 0, "enhancement": "", "art": "centers/j_banner", "hidden": 0, "selectable": 1, "cost": 0, "debuff": 0, "kind": "Joker", "stickers": "", "suit": "", "id": "i-402449990101515364151339898", "edition": "", "name": "Banner", "centre": "j_banner" } ], "full": 1 }'

-- 1. nothing yet
fresh_client(); dofile(PLUGIN)
check(at(st("table"), "waiting for Balatro.State") and at(st("run"), "waiting for Balatro.State")
      and at(st("shop"), "waiting for Balatro.Shop") and at(st("profile"), "waiting for Balatro.Profile"), "empty: every tab waits")
do
  local n = 0
  for _, tab in ipairs({ "table", "run", "shop", "profile" }) do
    if at(st(tab), "@{info,click=balatro status}balatro status@{}") then n = n + 1 end
  end
  check(n == 4, "...and each says what brings the feed, as a click (" .. n .. " of 4)")
end
check(st("summary") == "waiting for the Balatro feed", "empty: summary waits")
check(panel ~= nil and panel.title == "Balatro" and #panel.tabs == 4 and panel.tabs[1].title == "Table"
      and panel.tabs[2].title == "Run" and panel.tabs[3].title == "Shop" and panel.tabs[4].title == "Profile", "the panel has four tabs")
do
  local known = { value = 1, text = 1, label = 1, gauge = 1, list = 1, table = 1, buttonrow = 1, input = 1, row = 1 }
  local bad, binds, buttons = 0, {}, {}
  for _, t in ipairs(panel.tabs) do for _, w in ipairs(t.widgets) do
    if not known[w.type] or (not w.bind and w.type ~= "buttonrow") then bad = bad + 1 end
    if w.bind then binds[w.bind] = true end
    if w.type == "buttonrow" then for _, b in ipairs(w.buttons) do buttons[b.text] = b.action end end
  end end
  check(bad == 0, "every widget has a type the host knows, and a bind unless it is a button row")
  local unset = 0
  for b in pairs(binds) do if state[b] == nil then unset = unset + 1 end end
  check(unset == 0, "every bind is a state key the plugin writes")
  check(#sent == 0, "nothing is sent on its own")
  local want = { ["Start blind"] = "balatro blind", ["Skip blind"] = "balatro skip", ["Cash out"] = "balatro cashout",
                 ["Status"] = "balatro status", ["Reroll"] = "balatro reroll", ["Leave shop"] = "balatro leave",
                 ["Sort suit"] = "balatro sort", ["Sort rank"] = "balatro sort nosuit" }
  local n, right = 0, 0
  for text, cmd in pairs(want) do
    n = n + 1
    sent = {}
    if buttons[text] then buttons[text]() end
    if #sent == 1 and sent[1] == cmd then right = right + 1 end
  end
  local have = 0
  for _ in pairs(buttons) do have = have + 1 end
  check(right == n and have == n + 3, "eight buttons each send their one text command (" .. right .. " of " .. n .. ", " .. have .. " buttons)")
  sent = {}
  buttons["Play"](); buttons["Discard"](); buttons["Clear"]()
  check(#sent == 0, "Play, Discard and Clear send nothing with no card picked")
end

-- 2. the record as it stood with no run: one unpaged message, phase idle
gmcp("Balatro.State", ST_IDLE); fire_timers()
check(at(st("table"), "No run.") and at(st("table"), "@{info,click=balatro new}balatro new@{}"), "idle: no run, and balatro new is a click away")
check(st("summary") == "no run - balatro new starts one", "idle: summary (" .. st("summary") .. ")")
check(at(st("run"), "No run:") ~= nil, "idle: the Run tab says the hands and deck come with a run")
check(not at(st("table"), "Blinds") and not at(st("table"), "Ante"), "idle: nothing of a run is drawn")

-- 3. the login burst of a run at its first blind select
fresh_client(); dofile(PLUGIN); login()
local t = st("table")
check(at(t, "-- Red Deck  |  White stake --"), "the deck's name comes from the profile's deck list, the stake from its number (" .. line_of(t, "stake") .. ")")
check(at(t, "Mode         Solo campaign") and at(t, "Phase        @{info}Blind select@{}"), "mode and phase")
check(at(t, "Ante         1@{dim} of 8@{}") and at(t, "Round        0"), "ante and round")
check(at(t, "Money        @{success}$4@{}") and at(t, "Hands        0      Discards  0"), "money, hands and discards")
check(at(t, "Score        0@{dim} / @{}@{dim}--@{}"), "score 0 against no target yet (" .. line_of(t, "Score") .. ")")
check(not at(t, "Paused") and not at(t, "Won") and not at(t, "working") and not at(t, "Wheel") and not at(t, "Boss reroll"), "flags that are 0 or empty draw nothing")
check(not at(t, "Rule unavailable"), "the placeholder rule of no active blind is not shown")
-- the three blinds: two came on page 2, the third on page 3
check(count_of(t, "Blind  ") + count_of(t, "The Window") == 3 and at(t, "Small Blind") < at(t, "Big Blind") and at(t, "Big Blind") < at(t, "The Window"),
      "three blinds joined across two pages, in order")
check(at(line_of(t, "Small Blind"), "@{info}> @{}Small Blind") and at(line_of(t, "Big Blind"), "  Big Blind") == 1, "the blind that is up (campaign_slot) is marked")
check(at(line_of(t, "Small Blind"), " 300  @{info}select  @{}") and at(line_of(t, "Big Blind"), " 450  @{dim}locked  @{}")
      and at(line_of(t, "The Window"), " 600  @{dim}locked  @{}"), "targets 3e2 / 4.5e2 / 6e2 written out, with each blind's state")
check(at(line_of(t, "Small Blind"), "skip: @{}Charm Tag") and at(line_of(t, "Big Blind"), "skip: @{}D6 Tag") and not at(line_of(t, "The Window"), "skip"),
      "skipping pays the tag, named from its id; the boss has none")
check(at(t, "    @{warning}Diamonds are debuffed.@{}") and at(t, "The Window") < at(t, "Diamonds are debuffed") and count_of(t, "Reach the chip target") == 0,
      "the boss's rule sits under it; the small and big blinds' stock rule is left out")
check(at(t, "no Jokers, no consumables, no cards in hand") ~= nil, "three empty card lists are one line")
check(st("summary") == "Ante 1   Blind select   $4   Hands 0   Discards 0   Score 0", "summary (" .. st("summary") .. ")")

local r = st("run")
check(count_of(r, "@{dim}     0@{}") == 9 and at(r, "Straight flush") < at(r, "Two pair") and at(r, "Two pair") < at(r, "Pair  ") and at(r, "Pair  ") < at(r, "High card"),
      "nine poker hands from two segments, in the order sent")
check(at(line_of(r, "Two pair"), "20 x 2") and at(line_of(r, "High card"), " 5 x 1") and at(line_of(r, "Flush  "), "35 x 4"), "chips and mult written out (2e1 x 2e0, 5e0 x 1e0, 3.5e1 x 4e0)")
check(at(r, "-- Deck: 52 of 52 left to draw --") and not at(r, "All cards"), "the deck heading carries the 'All cards' count")
check(at(line_of(r, "Spades"), "Hearts") and at(line_of(r, "Clubs"), "Diamonds") and at(line_of(r, "Ace"), "King") and at(line_of(r, "2         @{"), "Stone"),
      "eighteen deck rows from four segments, two to a line")
check(at(line_of(r, "Spades"), "@{text}13@{}@{dim}/13") and at(line_of(r, "Stone"), "@{text} 0@{}@{dim}/0"), "a full suit is plain, and Stone at 0 of 0 is not an empty pile")

local sh = st("shop")
check(at(sh, "The shop is closed.") and at(sh, "click=balatro cashout}"), "shop: closed, with what opens it")

local p = st("profile")
check(at(p, "Solo         0 runs") and at(p, "Unlocked     224") and at(p, "Discovered   1"), "career counts")
check(at(p, "-- Decks: 1 of 15 unlocked --") and at(p, "Abandoned Deck") < at(p, "Red Deck") and at(p, "Red Deck") < at(p, "Zodiac Deck"),
      "fifteen decks joined across three pages")
check(at(p, "@{success,click=balatro new red}Red Deck@{}") and at(line_of(p, "Red Deck"), "White stake") and not at(line_of(p, "Red Deck"), "menu="),
      "the unlocked deck starts a run on a click; with one stake there is no menu")
check(at(p, "@{dim}Blue Deck        locked@{}") and count_of(p, "click=balatro new") == 1, "a locked deck is dim and is no link")
check(at(p, "-- Challenges: 0 of 20 completed, 0 unlocked --") and at(p, " 1  The Omelette") and at(p, "20  Jokerless")
      and at(p, "On a Knife's Edge") and count_of(p, "click=balatro challenge") == 0, "twenty challenges from four segments, none a link while locked")
check(at(p, "-- Achievements: 0 of 31 earned --") and at(p, "Ante Up@{}@{dim}   Reach Ante 4.") and at(p, "Completionist Plus Plus@{}@{dim}   Win at Gold stake with every Joker."),
      "thirty-one achievements from six segments, each with its requirement")
check(not at(p, "Matches") and not at(p, "Invitations") and not at(p, "Tournaments"), "the three empty play-together lists draw nothing")
check(at(p, "Balatro rules 1, public") and not at(p, "not ready"), "the footer from Balatro.Info")

-- 4. the pager: half a message is never read as a whole one
fresh_client(); dofile(PLUGIN)
gmcp("Balatro.State", ST_P2, ST_P3, ST_P4, ST_P5); fire_timers()
check(at(st("table"), "waiting for Balatro.State") ~= nil, "pages 2-5 without page 1 are thrown away")
gmcp("Balatro.State", ST_P1, ST_P2, ST_P4, ST_P5); fire_timers()
check(at(st("table"), "waiting for Balatro.State") ~= nil, "a burst with page 3 missing is thrown away")
gmcp("Balatro.State", ST_P1, ST_P2, ST_P1, ST_P2, ST_P3, ST_P4, ST_P5); fire_timers()
check(at(st("table"), "-- Blinds --") and count_of(st("table"), "Small Blind") == 1 and at(st("table"), "The Window"),
      "a burst that starts over on page 1 is read once, from the second start")

-- 5. a list is replaced only when its last segment is in
fresh_client(); dofile(PLUGIN); login()
gmcp("Balatro.State", DK_S1_P1, DK_S1_P2, DK_S2); fire_timers()
check(at(st("run"), "Stone") and at(line_of(st("run"), "2         @{"), "Stone"), "two of four segments: the old list still stands")
gmcp("Balatro.State", DK_S4); fire_timers()
check(at(line_of(st("run"), "2         @{"), "Stone") and count_of(st("run"), "Stone") == 1, "a segment out of turn is dropped, and does not finish the list")
gmcp("Balatro.State", '{ "items": [ { "remaining": 44, "total": 52, "name": "All cards" }, { "remaining": 0, "total": 13, "name": "Spades" }, { "remaining": 12, "total": 13, "name": "Hearts" } ], "segment": 1, "segments": 1, "total": 3, "full": 1, "area": "deck_counts" }')
fire_timers()
r = st("run")
check(at(r, "-- Deck: 44 of 52 left to draw --") and not at(r, "Stone") and at(line_of(r, "Spades"), "@{error} 0@{}@{dim}/13") and at(line_of(r, "Hearts"), "@{warning}12@{}"),
      "a one-segment list replaces the old one: a drawn-out suit is red, a thinned one amber")
check(at(st("run"), "Straight flush") ~= nil, "...and the other list of the same package is untouched")

-- 6. the record moves: a blind under way, a scored hand, a pause (shapes from the capture, values invented)
gmcp("Balatro.State", '{ "full": 1, "phase": "playing", "mode": "solo", "deck": "b_red", "stake": 3, "ante": 9, "endless": 1, "round": 25, "money": 1234, "hands_left": 3, "discards_left": 2, "score": "1.2e3", "target": "1.5e45", "blind_name": "The Window", "blind_rule": "Diamonds are debuffed.", "paused": 1, "processing": 1, "won": 1, "boss_reroll": 2, "wheel_result": "nope", "wheel_joker": "j_x" }')
gmcp("Balatro.Score", '{ "full": 1, "score": "1.25e3", "target": "", "hand_name": "Two pair", "chips": "4.5e1", "mult": "2.5e0", "last_hand": "9e1" }')
fire_timers()
t = st("table")
check(at(t, "-- Red Deck  |  Green stake --") and at(t, "Phase        @{info}Playing@{}"), "a phase the plugin has no word for is shown as sent, tidied")
check(at(t, "Ante         9@{warning}   endless@{}") and at(t, "Money        @{success}$1,234@{}"), "endless ante, money with its comma")
check(at(t, "Score        1,250@{dim} / @{}1.5e45"), "Balatro.Score's score wins, the run record's target fills in, and a huge figure stays in the game's notation (" .. line_of(t, "Score ") .. ")")
check(at(t, "-- The Window --") and at(t, "@{warning}Diamonds are debuffed.@{}"), "the blind being played and its rule")
check(at(t, "Last hand    Two pair   @{info}45@{}@{dim} x @{}@{error}2.5@{}@{dim} = @{}90"), "the scored hand: chips x mult = what it scored (" .. line_of(t, "Last hand") .. ")")
check(at(t, "Paused") and at(t, "click=balatro resume}") and at(t, "working on your last action") and at(t, "Won - ")
      and at(t, "Boss reroll  2") and at(t, "Wheel        nope   j_x"), "paused, processing, won, boss reroll and the wheel show when set")
check(not at(t, "-- Blinds --"), "full:1 starts the record over: the old blinds are gone")
check(st("summary") == "Ante 9   Playing   $1,234   Hands 3   Discards 2   Score 1,250 / 1.5e45", "summary (" .. st("summary") .. ")")
gmcp("Balatro.State", '{ "money": 7 }'); fire_timers()
check(at(st("table"), "@{success}$7@{}") and at(st("table"), "-- The Window --"), "a message without full is merged into the record")

-- 7. lists still only seen empty: generic rows (items invented - no capture has one yet)
gmcp("Balatro.State", '{ "area": "pending_tags", "segment": 1, "segments": 1, "total": 2, "full": 1, "items": [ "tag_charm", { "name": "Ta@{error}g", "zz": "x", "chips": "1.1e1", "nested": { "a": 1 }, "blank": "" } ] }')
gmcp("Balatro.State", '{ "area": "joker_details", "segment": 1, "segments": 1, "total": 1, "full": 1, "items": [ { "slot": 1, "text": "adds mult" } ] }')
gmcp("Balatro.State", '{ "area": "matches", "segment": 1, "segments": 1, "total": 1, "full": 1, "items": [ { "name": "vs Rocky", "lives": 3 } ] }')
fire_timers()
t = st("table")
check(at(t, "-- Tags waiting (2) --") and at(t, "  tag_charm"), "an item that is a bare string is shown as it is")
check(at(t, "  Ta@@{error}g@{dim}   chips 11  zz x@{}"), "an item: its name, its @ escaped, then its other plain fields by the server's words, figures written out (" .. line_of(t, "Ta@@") .. ")")
check(not at(t, "nested") and not at(t, "blank"), "a nested table and an empty field are left out")
check(at(t, "-- Joker details (1) --") and at(t, "  @{dim}slot 1  text adds mult@{}"), "an item without a name is its fields")
check(at(st("profile"), "-- Matches (1) --") and at(st("profile"), "  vs Rocky@{dim}   lives 3@{}"), "a match shows on the Profile tab")

-- 8. decks and challenges once more is earned (shapes from the capture, values invented)
gmcp("Balatro.Profile", '{ "full": 1, "decks": [ { "id": "b_blue", "name": "Blue Deck", "max_stake": 3, "unlocked": 1 }, { "id": "b_odd", "name": "Odd;one Deck", "max_stake": 1, "unlocked": 1 }, { "id": "b_ghost", "name": "", "max_stake": 1, "unlocked": 0 } ], "solo_runs": 1234 }')
gmcp("Balatro.Profile", '{ "area": "challenges", "segment": 1, "segments": 1, "total": 3, "full": 1, "items": [ { "completed": 1, "number": 1, "name": "The Omelette", "unlocked": 1 }, { "completed": 0, "number": 2, "name": "15 Minute City", "unlocked": 1 }, { "completed": 0, "number": 3, "name": "Rich get Richer", "unlocked": 0 } ] }')
gmcp("Balatro.Profile", '{ "area": "achievements", "segment": 1, "segments": 1, "total": 2, "full": 1, "items": [ { "name": "Heads Up", "earned": 1, "requirement": "Win a run." }, { "name": "Ante Up", "earned": 0, "requirement": "Reach Ante 4." } ] }')
fire_timers()
p = st("profile")
check(at(p, "@{success,menu=White stake|balatro new blue 1;Red stake|balatro new blue 2;Green stake|balatro new blue 3,rclick=balatro new blue 3,click=balatro new blue}Blue Deck@{}")
      and at(line_of(p, "Blue Deck"), "up to Green stake"), "a deck with three stakes earned offers each from its menu (" .. line_of(p, "Blue Deck") .. ")")
check(at(p, "@{success}Odd;one Deck@{}") and not at(line_of(p, "Odd;one"), "click="), "a deck whose name would cut the markup short keeps its colour and gets no command")
check(at(p, "@{dim}Ghost Deck       locked@{}") ~= nil, "a deck sent without a name is named from its id")
check(at(p, "Solo         1,234 runs") and at(p, "-- Decks: 2 of 3 unlocked --"), "counts")
check(at(p, " 1  @{success,click=balatro challenge 1}The Omelette@{}@{success}   completed@{}") and at(p, " 2  @{info,click=balatro challenge 2}15 Minute City@{}")
      and at(p, "@{dim} 3  Rich get Richer@{}") and at(p, "-- Challenges: 1 of 3 completed, 2 unlocked --"), "challenges: completed, unlocked and locked")
check(at(p, "-- Achievements: 1 of 2 earned --") and at(p, "@{success}Heads Up@{}") and at(p, "@{text}Ante Up@{}"), "an earned achievement is green")
check(at(st("table"), "-- Blue Deck  |") == nil and at(st("table"), "-- Red Deck  |  Green stake --"), "a deck id the list no longer has is still named, from the id")

-- 9. the figures
fresh_client(); dofile(PLUGIN)
local function target_of(s)
  gmcp("Balatro.State", '{ "full": 1, "phase": "x", "score": "' .. s .. '" }'); fire_timers()
  return (line_of(st("table"), "Score  "):gsub("^Score%s+", ""):gsub("@{dim} / @{}@{dim}%-%-@{}$", ""))
end
check(target_of("3e2") == "300" and target_of("4.5e2") == "450" and target_of("0") == "0" and target_of("1e6") == "1,000,000", "3e2, 4.5e2, 0 and 1e6 are written out")
check(target_of("1.5e0") == "1.5" and target_of("2.25e0") == "2.25" and target_of("1.2345e3") == "1,234.5", "a fraction keeps its decimals (" .. target_of("1.2345e3") .. ")")
check(target_of("9.99e14") == "999,000,000,000,000" and target_of("1e15") == "1e15" and target_of("3.21e+120") == "3.21e120", "past 1e15 the game's own notation is kept")
check(target_of("oops") == "oops", "a word where a figure should be is shown, not thrown on")

-- 10. balhud
fresh_client(); dofile(PLUGIN); login()
printed = {}
for _, a in ipairs(aliases) do if a.pattern == "^balhud$" then a.run() end end
check(said("[balatro]") and said("Red Deck") and said("The Window"), "balhud: prints the table")
do
  local own = 0
  for _, a in ipairs(aliases) do if a.pattern:find("^%^balhud") then own = own + 1 end end
  check(#aliases == 8 and own == 8, "eight aliases, every one under balhud - none shadows the game's own 'balatro'")
end

-- 11. junk does not throw, and a server @ never becomes a colour code
fresh_client(); dofile(PLUGIN)
gmcp("Balatro.State", "not json", "[1,2]", '{ "full": 1, "phase": "a@{error}b", "blinds": 3, "deck": "b_q@x", "challenge_name": "c@{error}d" }')
gmcp("Balatro.State", '{ "area": "poker_hands", "segment": 1, "segments": 1, "items": [ 5, { "name": "P@{error}air" } ] }', '{ "area": "deck_counts", "items": 7 }')
gmcp("Balatro.Profile", '{ "full": 1, "decks": [ 4, { "name": "N@{error}o Deck", "unlocked": 1 } ] }', '{ "area": "challenges", "items": [ { "name": "x@y", "number": "q" } ] }')
gmcp("Balatro.Shop", '{ "full": 1, "shop": "s:shop:1" }', '{ "area": "cards", "items": [ 3, { "name": "s@{error}t", "kind": "Joker", "cost": 2 } ] }'); gmcp("Balatro.Score", '{ "hand_name": "h@{error}i", "last_hand": "5e0" }')
fire_timers()
check(at(st("table"), "A@@{error}b") and at(st("table"), "c@@{error}d") and at(st("table"), "h@@{error}i") and at(st("table"), "Q@@x Deck"), "@ in server text is escaped on the table")
check(at(st("run"), "P@@{error}air") and at(st("profile"), "N@@{error}o Deck") and at(st("profile"), "x@@y") and at(st("shop"), "s@@{error}t"), "...and on the other tabs")
check(not at(st("table"), "-- Blinds --"), "blinds that is not a list draws no block, and nothing throws")

-- 12. the hand as it was dealt: 5S QC QS 8D 10S 3C 8C QH, one card to a page
local function alias(pat, arg)
  for _, a in ipairs(aliases) do if a.pattern == pat then a.run(arg) end end
end
local function pick(...) for _, n in ipairs({ ... }) do alias("^balhud pick (\\d+)$", tostring(n)) end end
local function button(text)
  for _, tab in ipairs(panel.tabs) do for _, w in ipairs(tab.widgets) do
    if w.type == "buttonrow" then for _, b in ipairs(w.buttons) do if b.text == text then b.action() end end end
  end end
end
local SP, HE, CL, DI = "\u{2660}", "\u{2665}", "\u{2663}", "\u{2666}"
-- the hand's cards in order, read back off the panel: "5S QC ..."
local function hand_order(text)
  local out, inside = {}, false
  for l in text:gmatch("[^\n]+") do
    if l:find("-- Hand (", 1, true) then inside = true
    elseif inside and l:find("click=balhud pick", 1, true) then
      for face in l:gmatch("click=balhud pick %d+}([^%[@]+)@{}") do
        out[#out + 1] = (face:gsub(SP, "S"):gsub(HE, "H"):gsub(CL, "C"):gsub(DI, "D"))
      end
    elseif inside then break end
  end
  return table.concat(out, " ")
end

fresh_client(); dofile(PLUGIN); login()
send_all("Balatro.Cards", HAND_DEALT); fire_timers()
t = st("table")
check(at(t, "-- Hand (8) --") and not at(t, "no Jokers"), "eight cards from two segments of one-card pages")
check(hand_order(t) == "5S QC QS 8D 10S 3C 8C QH", "the dealt hand in the game's own order, [1] 5S to [8] QH (" .. hand_order(t) .. ")")
check(at(t, "@{dim,click=balhud pick 1}[1] @{}@{#C9D1E0,click=balhud pick 1}5" .. SP .. "@{}") and at(t, "@{#FF5C5C,click=balhud pick 8}Q" .. HE .. "@{}")
      and at(t, "@{#FFA23D,click=balhud pick 4}8" .. DI .. "@{}") and at(t, "@{#6FD08C,click=balhud pick 2}Q" .. CL .. "@{}"),
      "a card is its rank and suit sign in the suit's colour (rank 12 is a Queen), and a click picks it")
check(not at(t, "Default Base") and not at(t, "c_base") and not at(t, "i-0777"), "a plain card shows no name, no centre and no id")
check(select(2, line_of(t, "pick 1}"):gsub("balhud pick", "")) == 8 and select(2, line_of(t, "pick 5}"):gsub("balhud pick", "")) == 8, "four cards to a line")
check(at(t, "click cards to pick up to five") and not at(t, "Picked"), "nothing picked yet: the hint")

-- 13. picking: the game's own full house, Q S, Q H, Q C, 8 D, 8 C
pick(3, 8, 2, 4, 7)
t = st("table")
check(at(t, "@{warning,bold,click=balhud pick 3}[3]*@{}@{#C9D1E0,bold,click=balhud pick 3}Q" .. SP .. "@{}") and at(t, "@{dim,click=balhud pick 1}[1] @{}"), "a picked card is starred and bold, the others are not")
check(at(t, "Picked       @{#C9D1E0}Q" .. SP .. "@{} @{#FF5C5C}Q" .. HE .. "@{} @{#6FD08C}Q" .. CL .. "@{} @{#FFA23D}8" .. DI .. "@{} @{#6FD08C}8" .. CL .. "@{}"), "the pick is listed in the order it was clicked")
check(at(t, "Makes        @{success}Full house@{}@{dim}   base @{}(40 + 46) x 4 = 344") and at(t, "@{dim}             card effects come on top of that@{}"),
      "three Queens and two 8s: a full house at (40 + 46) x 4 = 344 - what the game scored it as (" .. line_of(t, "Makes") .. ")")
pick(1)
check(at(st("table"), "five cards at most") and not at(st("table"), "[1]*"), "a sixth card is refused, and says why")
pick(7)
t = st("table")
check(not at(t, "[7]*") and not at(t, "five cards at most") and at(t, "Makes        @{success}Four of a kind@{}") == nil and at(line_of(t, "Makes"), "Three of a kind@{}@{dim}   base @{}(30 + 30) x 3 = 180"),
      "a click on a picked card puts it back: Q Q Q 8 is three of a kind, and only the Queens score (" .. line_of(t, "Makes") .. ")")
pick(7, 99)
check(at(line_of(st("table"), "Makes"), "Full house"), "a number that is no card changes nothing")

-- 14. the sort: the feed comes in the new order, and the pick follows the CARDS
send_all("Balatro.Cards", HAND_SORTED); fire_timers()
t = st("table")
check(hand_order(t) == "QS 10S 5S QH QC 8C 3C 8D", "after balatro sort the hand is in the order `balatro short` printed: (1) QS ... (8) 8D (" .. hand_order(t) .. ")")
check(at(t, "[1]*") and at(t, "[4]*") and at(t, "[5]*") and at(t, "[6]*") and at(t, "[8]*") and not at(t, "[2]*") and not at(t, "[3]*") and not at(t, "[7]*"),
      "the same five cards are still picked, under their new numbers")
sent = {}
gmcp("Balatro.State", '{ "processing": 1 }'); fire_timers()
button("Play")
check(#sent == 0 and at(st("table"), "still working on your last action"), "Play holds back while the game is processing")
gmcp("Balatro.State", '{ "processing": 0 }'); fire_timers()
button("Play")
check(#sent == 1 and sent[1] == "balatro play 1 4 5 8 6", "Play sends the picked numbers in picking order: the command that won the blind was 1 4 5 6 8 (" .. tostring(sent[1]) .. ")")
check(not at(st("table"), "]*") and not at(st("table"), "Picked"), "the pick is cleared once it is sent")
pick(2, 3); sent = {}
alias("^balhud discard$")
check(#sent == 1 and sent[1] == "balatro discard 2 3", "balhud discard sends the picked numbers (" .. tostring(sent[1]) .. ")")
pick(2); button("Clear")
check(not at(st("table"), "]*"), "Clear empties the pick")
-- a card that leaves the hand leaves the pick
pick(1, 7)
gmcp("Balatro.Cards", '{ "area": "hand", "segment": 1, "segments": 1, "total": 1, "full": 1, "items": [ { "sell_cost": 0, "seal": "", "rank": 3, "enhancement": "c_base", "art": "playing/clubs_3", "hidden": 0, "selectable": 1, "cost": 0, "forced": 0, "debuff": 0, "kind": "Playing", "suit": "Clubs", "id": "i-611822872156098089683367314", "edition": "", "name": "Default Base", "centre": "c_base" } ] }')
fire_timers()
t = st("table")
check(at(t, "-- Hand (1) --") and at(t, "[1]*") and at(line_of(t, "Picked"), "3" .. CL) and not at(line_of(t, "Picked"), "Q"), "a new hand keeps only the picked cards that are still in it")
check(at(line_of(t, "Makes"), "High card@{}@{dim}   base @{}(5 + 3) x 1 = 8"), "one card is a high card (" .. line_of(t, "Makes") .. ")")
gmcp("Balatro.Cards", C_HAND); fire_timers()
check(not at(st("table"), "-- Hand") and not at(st("table"), "Picked"), "an empty hand list clears the hand")

-- 15. what the picked cards make (cards in the capture's shape, ranks and suits invented)
local card_n = 0
local function card(rank, suit, extra)
  card_n = card_n + 1
  return string.format('{ "rank": %d, "suit": "%s", "kind": "Playing", "hidden": 0, "selectable": 1, "enhancement": "c_base", "edition": "", "seal": "", "debuff": 0, "forced": 0, "id": "c%d"%s }',
                       rank, suit, card_n, extra or "")
end
local function makes(cards, picks)
  alias("^balhud clear$")
  gmcp("Balatro.Cards", '{ "area": "hand", "segment": 1, "segments": 1, "full": 1, "items": [ ' .. table.concat(cards, ", ") .. ' ] }'); fire_timers()
  pick(table.unpack(picks))
  return (line_of(st("table"), "Makes"):gsub("^Makes%s+@{success}", ""):gsub("@{}@{dim}   base @{}", " "):gsub("@{}%s*", " "):gsub("%s+$", ""))
end
check(makes({ card(14, "Spades"), card(13, "Spades"), card(12, "Spades"), card(11, "Spades"), card(10, "Spades") }, { 1, 2, 3, 4, 5 }) == "Straight flush (100 + 51) x 8 = 1,208",
      "10 to the Ace in one suit: Ace 11, faces 10 (" .. makes({ card(14, "Spades"), card(13, "Spades"), card(12, "Spades"), card(11, "Spades"), card(10, "Spades") }, { 1, 2, 3, 4, 5 }) .. ")")
check(makes({ card(14, "Spades"), card(2, "Hearts"), card(3, "Spades"), card(4, "Clubs"), card(5, "Spades") }, { 1, 2, 3, 4, 5 }) == "Straight (30 + 25) x 4 = 220", "the Ace is low in A-2-3-4-5")
check(makes({ card(13, "Spades"), card(14, "Hearts"), card(2, "Spades"), card(3, "Clubs"), card(4, "Spades") }, { 1, 2, 3, 4, 5 }) == "High card (5 + 11) x 1 = 16", "K-A-2-3-4 is no straight: the Ace alone scores")
check(makes({ card(2, "Hearts"), card(9, "Hearts"), card(4, "Hearts"), card(7, "Hearts"), card(13, "Hearts") }, { 1, 2, 3, 4, 5 }) == "Flush (35 + 32) x 4 = 268", "five of a suit")
check(makes({ card(2, "Hearts"), card(9, "Hearts"), card(4, "Hearts"), card(7, "Hearts") }, { 1, 2, 3, 4 }) == "High card (5 + 9) x 1 = 14", "four of a suit is no flush")
check(makes({ card(9, "Hearts"), card(9, "Spades"), card(4, "Hearts"), card(4, "Clubs"), card(13, "Hearts") }, { 1, 2, 3, 4, 5 }) == "Two pair (20 + 26) x 2 = 92", "two pair: the kicker adds nothing")
check(makes({ card(9, "Hearts"), card(9, "Spades"), card(13, "Hearts") }, { 1, 2, 3 }) == "Pair (10 + 18) x 2 = 56", "a pair")
check(makes({ card(9, "Hearts"), card(9, "Spades"), card(9, "Clubs"), card(9, "Diamonds"), card(13, "Hearts") }, { 1, 2, 3, 4, 5 }) == "Four of a kind (60 + 36) x 7 = 672", "four of a kind")
check(makes({ card(9, "Hearts"), card(9, "Spades", ', "debuff": 1') }, { 1, 2 }) == "Pair (10 + 9) x 2 = 38", "a debuffed card still makes the pair and adds no chips")
check(makes({ card(9, "Hearts"), card(9, "Spades", ', "hidden": 1') }, { 1, 2 }) == "", "with a face-down card picked nothing is claimed")
check(makes({ card(9, "Hearts"), card(9, "Hearts"), card(9, "Hearts"), card(9, "Hearts"), card(9, "Hearts") }, { 1, 2, 3, 4, 5 }) == "Flush five",
      "a hand the Run tab does not list yet is named, with no figure")
-- marks on a card
gmcp("Balatro.Cards", '{ "area": "hand", "segment": 1, "segments": 1, "full": 1, "items": [ ' .. card(9, "Hearts", ', "enhancement": "m_glass", "edition": "e_foil", "seal": "Red", "forced": 1')
     .. ', ' .. card(4, "Clubs", ', "hidden": 1, "edition": "e_foil"') .. ', ' .. card(5, "Clubs", ', "selectable": 0, "debuff": 1') .. ' ] }'); fire_timers()
alias("^balhud clear$")
t = st("table")
check(at(t, "[1]!@{}") and at(t, "@{dim}  glass, foil, Red seal, must be played@{}"), "a card that must be played is marked !, and its enhancement, edition and seal are spelled out below (" .. line_of(t, "glass") .. ")")
check(at(t, "@{dim,click=balhud pick 2}??@{}") and not at(t, "4" .. CL), "a face-down card is ?? and gives nothing away")
check(at(t, "@{dim}  debuffed@{}") ~= nil, "a debuffed card says so")
pick(3)
check(at(st("table"), "cannot be picked right now") and not at(st("table"), "[3]*"), "a card the game marks as not selectable is not picked")

-- 16. the first shop: two Jokers, a voucher, two packs, and the scored hand on the table
fresh_client(); dofile(PLUGIN); login()
send_all("Balatro.Shop", SHOP_OPEN); gmcp("Balatro.Shop", BOOST_P4); gmcp("Balatro.Score", SCORED)
gmcp("Balatro.State", '{ "money": 10 }'); fire_timers()
sh = st("shop")
check(at(sh, "-- Shop --") and at(sh, "Money        @{success}$10@{}") and at(sh, "Reroll       @{success}$5@{}"), "the shop is open: money and the reroll price")
check(not at(sh, ":shop:1") and not at(sh, "user-18091"), "the record's shop id is not shown")
check(at(sh, "-- For sale (2) --") and at(sh, "@{dim}[1] @{}@{success}$6  @{} @{info,menu=Buy for $6|balatro buy 1,rclick=balatro buy 1,click=balatro view Spare Trousers}Spare Trousers@{}@{dim}   Joker@{}")
      and at(sh, "@{dim}[2] @{}@{success}$3  @{} @{info,menu=Buy for $3|balatro buy 2,rclick=balatro buy 2,click=balatro view Jolly Joker}Jolly Joker@{}"),
      "the two Jokers under the game's numbers: click for `balatro view`, right-click to buy (" .. line_of(sh, "Spare") .. ")")
check(at(sh, "-- Vouchers (1) --") and at(sh, "menu=Redeem for $10|balatro redeem 1,rclick=balatro redeem 1,click=balatro view Clearance Sale}Clearance Sale@{}"), "the voucher is redeemed, not bought")
check(at(sh, "-- Booster packs (2) --") and at(sh, "menu=Open for $4|balatro open 1,") and at(sh, "menu=Open for $4|balatro open 2,") and count_of(sh, "Buffoon Pack@{}") == 2, "two packs, opened by number")
check(not at(sh, "Opened pack") and not at(sh, "Pack  "), "no opened pack, no pack line")
gmcp("Balatro.State", '{ "money": 4 }'); fire_timers()
sh = st("shop")
check(at(sh, "@{error}$6  @{}") and at(sh, "@{success}$3  @{}") and at(sh, "Reroll       @{error}$5@{}"), "a price the money does not cover turns red")
t = st("table")
check(at(t, "Score        344@{dim} / @{}300") and at(t, "Last hand    Full house   @{info}86@{}@{dim} x @{}@{error}4@{}@{dim} = @{}344"),
      "the scored hand: 3.44e2 of 3e2, Full house at 8.6e1 x 4e0 (" .. line_of(t, "Last hand") .. ")")
gmcp("Balatro.Shop", SH_REC, SH_CARDS, SH_VOUCH, SH_BOOST, SH_PACK); fire_timers()
check(at(st("shop"), "The shop is closed.") ~= nil, "the shop closes when its id and shelves empty")

-- 17. Jokers and consumables you own, a pack, a card for sale (the shop's item shape, values invented)
gmcp("Balatro.Cards", '{ "area": "jokers", "segment": 1, "segments": 1, "full": 1, "items": [ { "sell_cost": 1, "kind": "Joker", "name": "Jolly Joker", "centre": "j_jolly", "edition": "", "debuff": 0, "id": "i-1" }, { "sell_cost": 3, "kind": "Joker", "name": "Spare Trousers", "centre": "j_trousers", "edition": "e_foil", "stickers": "eternal", "debuff": 1, "id": "i-2" }, { "sell_cost": 2, "kind": "Joker", "name": "Bad;name", "id": "i-3" } ] }')
gmcp("Balatro.Cards", '{ "area": "consumables", "segment": 1, "segments": 1, "full": 1, "items": [ { "sell_cost": 1, "kind": "Tarot", "name": "The Fool", "centre": "c_fool", "id": "i-4" } ] }')
gmcp("Balatro.Cards", '{ "area": "hand", "segment": 1, "segments": 1, "full": 1, "items": [ ' .. card(9, "Hearts") .. ', ' .. card(4, "Clubs") .. ' ] }')
gmcp("Balatro.Shop", '{ "full": 1, "shop": "s:shop:2", "reroll_cost": 6, "pack": "p1", "pack_kind": "Buffoon", "choices": 1 }')
gmcp("Balatro.Shop", '{ "area": "pack", "segment": 1, "segments": 1, "full": 1, "items": [ { "kind": "Joker", "name": "Blueprint", "cost": 0, "sell_cost": 5, "id": "i-5" } ] }')
gmcp("Balatro.Shop", '{ "area": "cards", "segment": 1, "segments": 1, "full": 1, "items": [ ' .. card(13, "Diamonds", ', "cost": 2') .. ' ] }')
fire_timers()
t = st("table")
check(at(t, "-- Jokers (3) --") and at(t, "@{dim}[1] @{}@{info,menu=Move right|balhud joker 1 right;Sell for $1|balatro sell joker 1,rclick=balatro view joker 1,click=balatro view joker 1}Jolly Joker@{}@{dim}   sells $1@{}"),
      "a Joker you own: click for `balatro view joker 1`, the menu sells it (" .. line_of(t, "Jolly") .. ")")
check(at(line_of(t, "Spare Trousers"), "sells $3   foil, eternal, debuffed"), "its edition, sticker and debuff follow the name (" .. line_of(t, "Spare Trousers") .. ")")
check(at(t, "@{dim}[3] @{}Bad;name@{dim}") and not at(line_of(t, "Bad;name"), "click="), "a name that would cut the markup short gets no command")
check(at(t, "-- Consumables (1) --") and at(t, "menu=Use|balatro use 1;Use on the picked cards|balhud use 1;Sell for $1|balatro sell consumable 1,rclick=balatro view The Fool,click=balatro view The Fool}The Fool@{}"),
      "a consumable: use it, use it on the pick, or sell it (" .. line_of(t, "The Fool") .. ")")
check(at(t, "-- Jokers") < at(t, "-- Consumables") and at(t, "-- Consumables") < at(t, "-- Hand (2) --"), "Jokers, consumables, then the hand")
pick(2); sent = {}
alias("^balhud use (\\d+)$", "1")
check(#sent == 1 and sent[1] == "balatro use 1 2" and not at(st("table"), "]*"), "balhud use sends the consumable's number and the picked cards' (" .. tostring(sent[1]) .. ")")
sent = {}; alias("^balhud use (\\d+)$", "1")
check(#sent == 1 and sent[1] == "balatro use 1", "...and just its number with nothing picked")
sh = st("shop")
check(at(sh, "Pack         Buffoon@{dim}   1 to pick@{}   @{info,click=balatro skippack}skip it@{}"), "an opened pack: its kind, how many to pick, and the way out (" .. line_of(sh, "Pack  ") .. ")")
check(at(sh, "-- Opened pack (1) --") and at(sh, "@{dim}[1] @{}@{info,menu=Pick|balatro pick 1,rclick=balatro pick 1,click=balatro view Blueprint}Blueprint@{}"), "a packed card has no price and is picked by number")
check(at(sh, "@{#FFA23D,menu=Buy for $2|balatro buy 1,rclick=balatro buy 1}K" .. DI .. "@{}"), "a playing card for sale is its face, bought from the menu (" .. line_of(sh, "K" .. DI) .. ")")

-- 18. balhud debug, and a page that cannot be drawn
fresh_client(); dofile(PLUGIN)
printed = {}
alias("^balhud debug$")
check(at(table.concat(printed, "\n"), "nothing has arrived on any Balatro package"), "debug before anything arrives says so")
login()
gmcp("Balatro.State", ST_P2, "not json"); fire_timers()
printed = {}
alias("^balhud debug$")
do
  local out = table.concat(printed, "\n")
  local l = line_of(out, "Balatro.State ")
  check(at(l, "unreadable 1") and at(l, "bursts dropped 1") and not at(l, "heard 0") and not at(l, "whole 0"), "debug counts what was heard, put together, unreadable and dropped (" .. l .. ")")
  check(at(out, "Balatro.Profile") and at(out, "last: ") and not at(out, "nothing has arrived"), "one line a package, with the start of its last message")
end
do
  -- the client refusing one write stands in for whatever a page might trip over
  local real, tripped = scrye.setState, false
  scrye.setState = function(k, v)
    if not tripped and k:find("%.table$") then tripped = true; error("boom") end
    return real(k, v)
  end
  gmcp("Balatro.State", '{ "money": 5 }'); fire_timers()
  scrye.setState = real
end
check(at(st("table"), "This page could not be drawn") and at(st("table"), "boom") and at(st("table"), "balhud debug"), "a page that fails to draw shows the error instead of its old text")
check(at(st("run"), "Straight flush") ~= nil, "...and the other pages are drawn all the same")
printed = {}
alias("^balhud debug$")
check(at(table.concat(printed, "\n"), "last error: table: ") and at(table.concat(printed, "\n"), "draw errors 1"), "...and debug repeats it")
gmcp("Balatro.State", '{ "money": 6 }'); fire_timers()
check(at(st("table"), "$6") and not at(st("table"), "could not be drawn"), "the next message draws the page again")

check(not at(st("table"), "click=balatro status") and not at(st("profile"), "click=balatro status") and not at(st("run"), "waiting"), "once the feed is in, the hint is gone")

-- 19. the third shop's table (17:02): three Jokers with what the game says of each
fresh_client(); dofile(PLUGIN); login()
gmcp("Balatro.Cards", JOKERS_P1, JOKERS_P2, JOKERS_P3, JOKERS_P4, JOKERS_P5)
gmcp("Balatro.State", JOKER_DETAILS); gmcp("Balatro.Score", SCORE_BOSS); fire_timers()
t = st("table")
check(at(t, "-- Jokers (3) --") and at(t, "Jolly Joker@{}@{dim}   sells $1@{}\n    @{accent}Adds 8 Mult when the hand contains Pair.@{}"),
      "a Joker's line from joker_details sits under it (" .. line_of(t, "Adds 8") .. ")")
check(at(t, "Spare Trousers@{}@{dim}   sells $3@{}\n    @{accent}Stored: +4 Mult@{}") and at(t, "Banner@{}@{dim}   sells $2@{}\n    @{accent}Current: +120 Chips@{}"), "each under its own Joker, matched by id")
check(not at(t, "Joker details") and not at(t, "i-4668") and not at(t, "line1"), "no block of raw ids and field names")
check(at(line_of(t, "Jolly Joker"), "menu=Move right|balhud joker 1 right;Sell for $1|") and not at(line_of(t, "Jolly Joker"), "Move left"), "the first Joker can only move right")
check(at(line_of(t, "Spare Trousers"), "menu=Move left|balhud joker 2 left;Move right|balhud joker 2 right;Sell for $3|"), "the middle one both ways")
check(at(line_of(t, "Banner@{}"), "menu=Move left|balhud joker 3 left;Sell for $2|") and not at(line_of(t, "Banner@{}"), "Move right"), "the last only left")
check(at(t, "Last hand    Two pair   @{info}162@{}@{dim} x @{}@{error}14@{}@{dim} = @{}2,268"), "the boss hand: 1.62e2 x 1.4e1 = 2.268e3 (" .. line_of(t, "Last hand") .. ")")
sent = {}
alias("^balhud joker (\\d+ (?:left|right))$", "3 left")
check(#sent == 1 and sent[1] == "balatro reorder 1 3 2", "Move left sends the whole new order (" .. tostring(sent[1]) .. ")")
sent = {}
alias("^balhud joker (\\d+ (?:left|right))$", "1 right")
check(#sent == 1 and sent[1] == "balatro reorder 2 1 3", "Move right likewise (" .. tostring(sent[1]) .. ")")
sent = {}
alias("^balhud joker (\\d+ (?:left|right))$", "1 left"); alias("^balhud joker (\\d+ (?:left|right))$", "3 right"); alias("^balhud joker (\\d+ (?:left|right))$", "9 left")
check(#sent == 0, "a move off either end, or of a Joker that is not there, sends nothing")
-- a detail with a second line, one for a Joker not owned, one with a field of its own
gmcp("Balatro.State", '{ "area": "joker_details", "segment": 1, "segments": 1, "full": 1, "items": [ { "id": "i-466808672787545124622176066", "line2": "se@{x}cond", "line1": "first" }, { "id": "i-gone", "line1": "orphan" }, { "id": "i-901853658201777994111766237", "line1": "Stored", "uses": 2 } ] }')
fire_timers()
t = st("table")
check(at(t, "    @{accent}first@{}\n    @{accent}se@@{x}cond@{}"), "two lines come in their order, escaped")
check(at(t, "-- Joker details (2) --") and at(t, "orphan") and at(t, "uses 2"), "a detail no Joker answers to, or with more than lines, is still shown")

-- 20. a new round: Score keeps the last round's hand, and the table does not
gmcp("Balatro.Score", SCORE_STALE); fire_timers()
t = st("table")
check(at(t, "Score        0@{dim} / @{}600") and not at(t, "Two pair") and not at(t, "Last hand"), "with last_hand empty the old hand is not shown (the boss round began with 'Two pair 48 x 12' on it)")
gmcp("Balatro.State", BLINDS_P2); fire_timers()   -- a page out of its burst: thrown away
gmcp("Balatro.State", '{ "pages": 2, "page": 1 }', (BLINDS_P2:gsub('"pages": 5, "page": 2', '"pages": 2, "page": 2'):gsub(', "full": 1 }$', ' }'))); fire_timers()
check(at(line_of(st("table"), "Small Blind"), "@{success}defeated@{}"), "a defeated blind is green (" .. line_of(st("table"), "Small Blind") .. ")")
-- the Makes line knows whether there are Jokers
gmcp("Balatro.Cards", '{ "area": "hand", "segment": 1, "segments": 1, "full": 1, "items": [ ' .. card(9, "Hearts") .. ', ' .. card(9, "Clubs") .. ' ] }'); fire_timers()
pick(1, 2)
check(at(st("table"), "@{dim}   base @{}(10 + 18) x 2 = 56") and at(st("table"), "your Jokers and card effects come on top of that"), "with Jokers owned, Makes says its figure is the base")
-- a planet card for sale
gmcp("Balatro.Shop", '{ "full": 1, "shop": "s:shop:3", "reroll_cost": 5 }', '{ "pages": 3, "page": 1, "area": "cards", "full": 1 }', (SHOP3_MERCURY:gsub('"pages": 4', '"pages": 3')), '{ "total": 1, "segment": 1, "segments": 1, "full": 1, "pages": 3, "page": 3 }'); fire_timers()
check(at(st("shop"), "click=balatro view Mercury}Mercury@{}@{dim}   Planet@{}"), "a planet card is named with its kind (" .. line_of(st("shop"), "Mercury") .. ")")

-- ============================================================
-- THE DRAWN PANEL (plugin API 1.26, 21 Dec 2026). Everything above ran as an older host (no
-- scrye.api): the text pages, as they always were. Here the fullest run of messages the
-- suite fed (taped by the client above) is played again to the plugin loaded on a 1.26 host.
do
  local PRE = "plugin.3s-balatro."
  local function walk(pn, f) for ti, t in ipairs(pn.tabs) do for _, w in ipairs(t.widgets) do f(w, t, ti) end end end
  local function count(pn, kind) local n = 0 ; walk(pn, function(w) if w.type == kind then n = n + 1 end end) ; return n end
  local function lines(v) local t = {} ; for l in (tostring(v or "") .. "\n"):gmatch("([^\n]*)\n") do if l ~= "" then t[#t + 1] = l end end ; return t end
  local function has_line(key, text)
    for _, l in ipairs(lines(state[PRE .. key])) do if l == text then return true end end
    return false
  end
  local function shown(key) return (tostring(state[PRE .. key] or ""):gsub("\t", " | "):gsub("\n", " // ")) end

  -- the older host, as the suite left it
  local old_tabs, old_text, drawn_keys = #panel.tabs, count(panel, "text"), 0
  for k in pairs(state) do if k:find(PRE .. "r.", 1, true) or k:find(PRE .. "m.", 1, true) then drawn_keys = drawn_keys + 1 end end
  check(old_text >= 1 and count(panel, "entries") == 0 and count(panel, "meters") == 0 and drawn_keys == 0,
        "drawn: an older host keeps the text panel and no drawn row is written (" .. old_text .. " text, " .. drawn_keys .. " keys)")

  local best = {}
  for _, t in ipairs(TAPES) do if #t > #best then best = t end end
  local function replay(api)
    HOST_API = api
    fresh_client() ; dofile(PLUGIN)
    for _, m in ipairs(best) do for _, h in ipairs(gmcp_hooks) do if h.pkg == m[1] then h.fn(m[2]) end end end
    if fire_timers then fire_timers() end
  end
  replay(nil)
  local text = {}
  for k, v in pairs(state) do text[k] = v end
  replay("1.26")

  check(#panel.tabs == old_tabs, "drawn: the same tabs (" .. #panel.tabs .. "/" .. old_tabs .. ")")
  local stray = 0
  for k, v in pairs(text) do if state[k] ~= v then stray = stray + 1 end end
  check(stray == 0 and #best > 0, "drawn: every text page reads exactly as it does on an older host (" .. stray .. " differ)")
  if os.getenv("DRAWN") then for k, v in pairs(state) do if k:find(PRE .. "r.", 1, true) or k:find(PRE .. "m.", 1, true) then print(k, shown(k:sub(#PRE + 1))) end end end
  local pages = 0
  walk(panel, function(w) if w.type == "text" then pages = pages + 1 end end)
  check(pages == 0 and count(panel, "entries") == 5 and count(panel, "meters") == 4,
        "drawn: no text page is left (" .. count(panel, "entries") .. " lists, " .. count(panel, "meters") .. " meter lists)")
  check(has_line("r.head", "Ante 1\tBlind select · $4 · Hands 0 · Discards 0 · Score 0"), "drawn: the summary is the heading (" .. shown("r.head") .. ")")
  check(has_line("r.run", "Straight flush\t100 x 8@{dim} · played 0@{}\tlvl 1\t"), "drawn: a poker hand: chips x mult and plays as the note, its level as the figure (" .. shown("r.run") .. ")")
  check(has_line("r.run", "Three of a kind\t30 x 3@{dim} · played 0@{}\tlvl 1\t"), "drawn: ...whatever the length of its name (" .. shown("r.run") .. ")")
  check(tostring(state[PRE .. "r.run"] or ""):find("Chips x Mult", 1, true) == nil, "drawn: the table header is not drawn (" .. shown("r.run") .. ")")
  check(has_line("r.table", "@{info}Small Blind@{}\t@{dim}skip: @{}Charm Tag · 300\tselect\tinfo"), "drawn: the blind that is up: its skip tag and score as the note, its state as the badge (" .. shown("r.table") .. ")")
  check(has_line("r.table", "The Window\t600\tlocked\tdim"), "drawn: a locked blind (" .. shown("r.table") .. ")")
  check(has_line("r.table", "| @{warning}Diamonds are debuffed.@{}"), "drawn: the boss rule is a line under its blind (" .. shown("r.table") .. ")")
  check(has_line("r.profile", "@{dim}Abandoned Deck@{}\t\tlocked\tdim"), "drawn: a locked deck (" .. shown("r.profile") .. ")")
  check(tostring(state[PRE .. "r.profile"] or ""):find("click=balatro new red}Red Deck@{}\t@{dim}White stake@{}\t\t", 1, true) ~= nil, "drawn: an unlocked deck keeps its link (" .. shown("r.profile") .. ")")
  check(has_line("r.profile", "@{text}Ante Up@{}\t@{dim}Reach Ante 4.@{}\t\tsuccess"), "drawn: an achievement with its requirement (" .. shown("r.profile") .. ")")
  check(count(panel, "buttonrow") == 3, "drawn: the three button rows stay")
  -- what you hold and what the shop sells: every client's messages played again on a 1.26
  -- host, and every row any of them drew kept
  local drew = {}
  local ntapes = #TAPES
  for i = 1, ntapes do
    HOST_API = "1.26" ; fresh_client() ; dofile(PLUGIN)
    for _, m in ipairs(TAPES[i]) do for _, h in ipairs(gmcp_hooks) do if h.pkg == m[1] then h.fn(m[2]) end end ; fire_timers() end
    for k, v in pairs(state) do
      if k:find(PRE .. "r.", 1, true) then for _, l in ipairs(lines(v)) do drew[l] = true end end
    end
  end
  if os.getenv("DRAWN") then for l in pairs(drew) do if l:find("Trousers") or l:find("Fool") or l:find("Buffoon") or l:find("could not") then print("ROW", (l:gsub("\t", " | "))) end end end
  local function drew_like(frag) for l in pairs(drew) do if l:find(frag, 1, true) then return true end end return false end
  check(drew_like("click=balatro view The Fool}The Fool@{}\t@{dim}@{}\t@{dim}sells @{}$1"),
        "drawn: a consumable you hold keeps its menu and link, what it sells for as the figure")
  check(drew_like("click=balatro view joker 2}Spare Trousers@{}\t@{dim}foil, eternal, debuffed@{}\t@{dim}sells @{}$3"),
        "drawn: a Joker you hold: its marks as the note, what it sells for as the figure")
  -- the first shop (16 above) and the third shop's Jokers (19 above), on a 1.26 host
  HOST_API = "1.26" ; fresh_client() ; dofile(PLUGIN) ; login()
  send_all("Balatro.Shop", SHOP_OPEN) ; gmcp("Balatro.Shop", BOOST_P4) ; gmcp("Balatro.Score", SCORED)
  gmcp("Balatro.State", '{ "money": 10 }') ; fire_timers()
  local rshop = tostring(state[PRE .. "r.shop"])
  check(rshop:find("click=balatro view Spare Trousers}Spare Trousers@{}\t@{dim}Joker@{}\t$6\tsuccess", 1, true) ~= nil,
        "drawn: a shop item keeps its buy menu and link; its kind is the note, the price a green badge while the money covers it (" .. shown("r.shop") .. ")")
  check(rshop:find("Clearance Sale@{}\t@{dim}@{}\t$10\tsuccess", 1, true) ~= nil and has_line("r.shop", "Money\t@{success}$10@{}"),
        "drawn: a voucher, and the money as a row")
  gmcp("Balatro.State", '{ "money": 4 }') ; fire_timers()
  check(tostring(state[PRE .. "r.shop"]):find("Spare Trousers@{}\t@{dim}Joker@{}\t$6\terror", 1, true) ~= nil, "drawn: ...and red once it does not")
  HOST_API = "1.26" ; fresh_client() ; dofile(PLUGIN) ; login()
  gmcp("Balatro.Cards", JOKERS_P1, JOKERS_P2, JOKERS_P3, JOKERS_P4, JOKERS_P5)
  gmcp("Balatro.State", JOKER_DETAILS) ; gmcp("Balatro.Score", SCORE_BOSS) ; fire_timers()
  local rt = tostring(state[PRE .. "r.table"])
  check(rt:find("Spare Trousers@{}\t@{dim}@{}\t@{dim}sells @{}$3\t\n| @{accent}Stored: +4 Mult@{}", 1, true) ~= nil,
        "drawn: a Joker you hold - what it sells for as the figure, the game's line about it under it (" .. shown("r.table") .. ")")
  HOST_API = nil
end

print(string.format("balatro_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
