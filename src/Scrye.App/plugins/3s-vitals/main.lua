-- 3S Vitals -- the fight-glance bars, and nothing else.
--
-- 2.0: rebuilt for the two-feed world. Every gauge still BINDS to state the host
-- keeps live - no polling, no assembler, no machinery - but the paths now come in
-- two flavours per set:
--
--   * GMCP (3Scapes with the new feed): Char.Vitals files under char.vitals.*,
--     Guild.State's points/bars/target blocks under guild.state.* (each block
--     arrives whole in one message, so the automatic state filing is reliable for
--     them - unlike the paged LISTS the big viking plugins assemble), and the
--     enemy comes from Char.Combat (attacker = the enemy's name, attacker_hp =
--     its health percent).
--   * MIP (3K, and 3S with MIP on): the classic character.* / vik.* / enemy.*
--     paths, unchanged - this plugin ships on both MUDs.
--
-- Which feed is live is detected per prompt (char.vitals.hp only exists under
-- GMCP); which GUILD'S bars to draw is the Settings tab:
--
--   * Auto (default): a Viking is recognised by guild.state.guild == "viking"
--     (GMCP) or the vik.mseid key the BBE feed writes (MIP), and gets the named
--     pools - Seid/Vig/Rad from guild.state.points (vitka/viga/drotta), which
--     cannot drift when GP1/GP2 are retoggled in game (the same reasoning as the
--     classic's vik.seid-by-name rule). Everyone else gets the generic set - and
--     under GMCP the GP bars are labelled with THE SERVER'S OWN NAMES for that
--     guild (guild.info.gp1_name / gp2_name), so any guild's pools come out
--     correctly named without this file knowing the guild at all.
--   * Viking / Generic: pin a set regardless of detection (persisted).
--
-- New in 2.0 besides the above: a Coffin gauge under GMCP (char.vitals.coffin -
-- the plan's coffin-alert idea, in its natural home).

local P = "plugin." .. scrye.id .. "."

-- ---------------------------------------------------------------- the sets
-- Each entry: { label, value path, max path (or number) }.

-- A note for whoever debugs blinking gauges next: Seid/Vig/Rad used to drop to
-- zero at random while HP sat still, and the cause was NOT here. Guild.State
-- arrives paged - bars on page 1, points on page 3 - and StateStore.SetJson
-- pruned every key a payload did not carry, so each page deleted the one before
-- it and guild.state.points.* existed only between page 3 and the next page 1.
-- HP was steady because char.vitals.* is never paged. Fixed in the host (31 Aug):
-- a package seen to arrive paged is never pruned again. Nothing in this file
-- needed to change, and nothing here should be changed to work around it.
local function viking_set(gmcp)
  if gmcp then
    return {
      { "HP",   "char.vitals.hp",           "char.vitals.maxhp"          },
      { "Seid", "guild.state.points.vitka", "guild.state.points.mvitka"  },
      { "Vig",  "guild.state.points.viga",  "guild.state.points.mviga"   },
      { "Rad",  "guild.state.points.drotta","guild.state.points.mdrotta" },
      { "Coffin", "char.vitals.coffin",     "char.vitals.coffin_max"     },
    }
  end
  -- MIP: named vik.* keys, which cannot drift when GP1/GP2 are retoggled
  return {
    { "HP",   "character.health.current", "character.health.max" },
    { "Seid", "vik.seid",                 "vik.mseid"            },
    { "Vig",  "vik.vig",                  "vik.mvig"             },
    { "Rad",  "vik.rad",                  "vik.mrad"             },
  }
end

-- Cyborg (capture: Lobo, 1 Sep 2026). Nothing here is shared with the Viking
-- set: a Cyborg's Guild.State carries power and heat where a Viking's carries
-- bars and points, so the two only look alike because the package has the same
-- name. Power is the resource, heat is what stops you using it, and both are on
-- Guild.State. Coffin comes from Char.Vitals like everyone else's.
--
-- Heat is a percent, so its max is the literal 100 rather than a path - the
-- gauge widget takes either.
local function cyborg_set(gmcp)
  if gmcp then
    return {
      { "HP",     "char.vitals.hp",         "char.vitals.maxhp"      },
      { "Power",  "guild.state.power",      "guild.state.power_max"  },
      { "Heat",   "guild.state.heat_pct",   100                      },
      { "Coffin", "char.vitals.coffin",     "char.vitals.coffin_max" },
    }
  end
  -- No MIP shape for this guild has been seen. Rather than guess at key names,
  -- a MIP cyborg falls back to the generic set, which is at least correct.
  return nil
end

-- Gentech (capture: another player's character, 1 Sep 2026). PU is the working
-- pool and CPC the second one; both carry their own max on Guild.State. SP is
-- real for this guild (202/202, unlike the junk a Viking or Cyborg gets in it)
-- but the two guild pools are the ones that move in a fight, so they take the
-- slots. Nobody at hand plays Gentech, so this set is the conservative reading
-- of the capture rather than a player's preference - easy to change.
local function gentech_set(gmcp)
  if gmcp then
    return {
      { "HP",     "char.vitals.hp",      "char.vitals.maxhp"      },
      { "PU",     "guild.state.pu",      "guild.state.pu_max"     },
      { "CPC",    "guild.state.cpc",     "guild.state.cpc_max"    },
      { "Coffin", "char.vitals.coffin",  "char.vitals.coffin_max" },
    }
  end
  return nil   -- no MIP shape seen for this guild either
end

-- Mage (capture: Eldran, Joakim's own, 3 Sep 2026). Umbra and concentration
-- are the guild pools and both carry their max on Guild.State. SP is real for a
-- mage - spells cost it, and the perform setting has an SP threshold - so it
-- keeps its bar, and the two guild pools follow it. HP can sit ABOVE its max
-- (14,520/2,662 in the capture, a warded mage); the gauge draws what it is told.
local function mage_set(gmcp)
  if gmcp then
    return {
      { "HP",     "char.vitals.hp",              "char.vitals.maxhp"             },
      { "SP",     "char.vitals.sp",              "char.vitals.maxsp"             },
      { "Umbra",  "guild.state.umbra",           "guild.state.umbra_max"         },
      { "Conc",   "guild.state.concentration",   "guild.state.concentration_max" },
      { "Coffin", "char.vitals.coffin",          "char.vitals.coffin_max"        },
    }
  end
  return nil   -- no MIP shape seen for this guild
end

-- Juggernaut (capture: icewind, 25 Sep 2026). SP is real (785/785 and it moves),
-- heat is the mech's limit and stims the reserve that drains in a fight; both are
-- percents on Guild.State, so their max is the literal 100.
local function juggernaut_set(gmcp)
  if gmcp then
    return {
      { "HP",     "char.vitals.hp",         "char.vitals.maxhp"      },
      { "SP",     "char.vitals.sp",         "char.vitals.maxsp"      },
      { "Heat",   "guild.state.heat_pct",   100                      },
      { "Stim",   "guild.state.stim_pct",   100                      },
      { "Coffin", "char.vitals.coffin",     "char.vitals.coffin_max" },
    }
  end
  return nil   -- no MIP shape seen for this guild
end

-- Elemental (captures: Keyser, Joakim's own, 25 Nov 2026). Energy is the guild pool, and
-- it lives on Guild.INFO, not Guild.State: energy on every tick, max_energy only in the
-- whole message at login - which the state store keeps, because Guild.Info speaks in
-- snapshots and deltas. The maximum follows wisdom, so after a wisdom change the pool can
-- read over it until the next login; the gauge draws what it is told. SP is real and moves
-- in a fight, so it keeps its bar.
local function elemental_set(gmcp)
  if gmcp then
    return {
      { "HP",     "char.vitals.hp",     "char.vitals.maxhp"      },
      { "SP",     "char.vitals.sp",     "char.vitals.maxsp"      },
      { "Energy", "guild.info.energy",  "guild.info.max_energy"  },
      { "Coffin", "char.vitals.coffin", "char.vitals.coffin_max" },
    }
  end
  return nil   -- no MIP shape seen for this guild
end

-- Bladesinger (capture: Erebseth, Joakim's own, 26 Nov 2026). Nekra and sokra are the guild
-- pools, both on Guild.State with their own max - the max only in the whole message at
-- login, which the state store keeps, because Guild.State speaks in snapshots and deltas
-- for this guild. Nekra is the one that drains in a fight (26 a tick in the capture). SP is
-- real and moves, so it keeps its bar; it can sit above its max (1,314 of 882 at login).
local function bladesinger_set(gmcp)
  if gmcp then
    return {
      { "HP",     "char.vitals.hp",     "char.vitals.maxhp"      },
      { "SP",     "char.vitals.sp",     "char.vitals.maxsp"      },
      { "Nekra",  "guild.state.nekra",  "guild.state.nekra_max"  },
      { "Sokra",  "guild.state.sokra",  "guild.state.sokra_max"  },
      { "Coffin", "char.vitals.coffin", "char.vitals.coffin_max" },
    }
  end
  return nil   -- no MIP shape seen for this guild
end

-- Shaman (capture: Hardy, Joakim's own, 5 Dec 2026). The two Vis pools are gp1 and gp2
-- straight on Guild.State - not under a bars block, which is why the generic set reads
-- nothing for a shaman - each with its max and with the server's own name beside it
-- (gp1_name "Vis", gp2_name "Vis Major"). The names and maxima come only in the whole
-- message at login, which the state store keeps, because Guild.State speaks in snapshots
-- and deltas for this guild. The bars wear the server's names; until they have arrived
-- they are Vis and Vis Major. SP is real (763 of 486 in the capture, over its max).
local function shaman_set(gmcp, gp1, gp2)
  if gmcp then
    return {
      { "HP",     "char.vitals.hp",     "char.vitals.maxhp"      },
      { "SP",     "char.vitals.sp",     "char.vitals.maxsp"      },
      { gp1,      "guild.state.gp1",    "guild.state.gp1_max"    },
      { gp2,      "guild.state.gp2",    "guild.state.gp2_max"    },
      { "Coffin", "char.vitals.coffin", "char.vitals.coffin_max" },
    }
  end
  return nil   -- no MIP shape seen for this guild
end

-- Necromancer (capture: Biffen, Joakim's own, 14 Dec 2026). Necro points are the guild pool,
-- np against np_max on Guild.State - the max only in the whole message at login, which the
-- state store keeps, because Guild.State speaks in snapshots and deltas for this guild. The
-- guild's feed says in so many words that hp, sp and the coffin are Char.Vitals' to carry,
-- so those bind there. SP is real and can sit above its max (780 of 672 in the capture).
local function necromancer_set(gmcp)
  if gmcp then
    return {
      { "HP",     "char.vitals.hp",     "char.vitals.maxhp"      },
      { "SP",     "char.vitals.sp",     "char.vitals.maxsp"      },
      { "NP",     "guild.state.np",     "guild.state.np_max"     },
      { "Coffin", "char.vitals.coffin", "char.vitals.coffin_max" },
    }
  end
  return nil   -- no MIP shape seen for this guild
end

-- Priest (capture: Whiskey, another player's, 2 Jan 2027). Mana and piety are the guild pools,
-- both on Guild.State with their own max - the max only in the whole message at login, which
-- the state store keeps. SP is real and moves every round (spells cost it), and like HP it can
-- sit above its max.
local function priest_set(gmcp)
  if gmcp then
    return {
      { "HP",     "char.vitals.hp",     "char.vitals.maxhp"      },
      { "SP",     "char.vitals.sp",     "char.vitals.maxsp"      },
      { "Mana",   "guild.state.mana",   "guild.state.mana_max"   },
      { "Piety",  "guild.state.piety",  "guild.state.piety_max"  },
      { "Coffin", "char.vitals.coffin", "char.vitals.coffin_max" },
    }
  end
  return nil   -- no MIP shape seen for this guild
end

-- Warder (capture: Rocky, Joakim's own, 2 Jan 2027). Focus is the guild pool and the voids are
-- its second, both on Guild.State; the boils are on Guild.Info, whole at login. SP is left
-- out: it stood at 850 / 850 all through the fights while focus, with the same maximum, was
-- what the weaves cost.
local function warder_set(gmcp)
  if gmcp then
    return {
      { "HP",     "char.vitals.hp",              "char.vitals.maxhp"       },
      { "Focus",  "guild.state.focus.current",   "guild.state.focus.max"   },
      { "Voids",  "guild.state.bars.gp2",        "guild.state.bars.gp2_max" },
      { "Boils",  "guild.info.boils.current",    "guild.info.boils.max"    },
      { "Coffin", "char.vitals.coffin",          "char.vitals.coffin_max"  },
    }
  end
  return nil   -- no MIP shape seen for this guild
end

local function generic_set(gmcp, gp1, gp2)
  if gmcp then
    return {
      { "HP", "char.vitals.hp", "char.vitals.maxhp" },
      { "SP", "char.vitals.sp", "char.vitals.maxsp" },
      { gp1,  "guild.state.bars.gp1", "guild.state.bars.gp1_max" },
      { gp2,  "guild.state.bars.gp2", "guild.state.bars.gp2_max" },
      { "Coffin", "char.vitals.coffin", "char.vitals.coffin_max" },
    }
  end
  -- MIP: the standard vitals every guild reports. SP is real outside the Viking
  -- guild (Vikings get junk in it, which is why they need their own set at all).
  return {
    { "HP",  "character.health.current", "character.health.max" },
    { "SP",  "character.spell.current",  "character.spell.max"  },
    { gp1,   "character.gold.a",         "character.gold.amax"  },
    { gp2,   "character.gold.b",         "character.gold.bmax"  },
  }
end

-- ---------------------------------------------------------------- settings
local pref = scrye.store.get("guild") or "auto"   -- auto | viking | generic
local set_pref   -- forward decl (the Settings buttons call it; apply is below)

-- ------------------------------------------------------------------- bars
-- 2.7.0: on a Scrye with the `meters` widget (API 1.26) the bars are drawn like the guild
-- panels': the number beside the bar, and a gradient from dark to light along the whole
-- track, cut off where the fill ends - light at the tip when full, darker the lower it gets.
-- HP is green, SP blue and the enemy red for every guild; the guild's own pools take the
-- other colours in the order they are listed. An older Scrye keeps the gauges.
local METERS = (function()
  local major, minor = tostring(scrye.api or ""):match("^(%d+)%.(%d+)")
  major, minor = tonumber(major), tonumber(minor)
  return major ~= nil and (major > 1 or major == 1 and minor >= 26)
end)()
local GRADIENT = {                               -- the guild panels' hues
  HP     = { "#1F5A32", "#8FE0A0" },   -- green
  SP     = { "#1B3F8F", "#8FC2FF" },   -- blue
  Enemy  = { "#6E1616", "#FF9A8A" },   -- red
  Coffin = { "#6B5E48", "#F2E8D0" },   -- bone
  Heat   = { "#7A3410", "#FFB070" },   -- orange
}
local POOLS = {
  { "#4A1F7A", "#D9B8FF" },   -- violet
  { "#6B4A16", "#F2C56B" },   -- brass
  { "#0F5A5E", "#8CEBEA" },   -- teal
}

local ENEMY = { "Enemy", "char.combat.attacker_hp", 100 }
local ENEMY_MIP = { "Enemy", "enemy.health", 100 }
local drawn, drawn_enemy = {}, nil               -- the bars on the panel now
local watched = {}

local function num(path)
  if type(path) == "number" then return path end
  return tonumber(scrye.getState(path) or "")
end
local function comma(n)
  local s, k = string.format("%.0f", n), nil
  repeat s, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2") until k == 0
  return s
end
local function meter(g, colours)
  local cur, max = num(g[2]), num(g[3])
  local caption = ""
  if cur and type(g[3]) == "number" then caption = comma(cur) .. "%"
  elseif cur then caption = comma(cur) .. (max and max > 0 and " / " .. comma(max) or "") end
  local label = tostring(g[1]):gsub("[%c]", " "):gsub("@", "@@")
  -- without a maximum there is nothing to measure against: an empty bar, and the number
  local has_max = max and max > 0
  return table.concat({ label, has_max and (cur or 0) or 0, has_max and max or 100, caption, colours[1], colours[2] }, "\t")
end
local function draw_bars()
  local rows, pool = {}, 0
  for _, g in ipairs(drawn) do
    local colours = GRADIENT[g[1]]
    if not colours then pool = pool + 1 ; colours = POOLS[(pool - 1) % #POOLS + 1] end
    rows[#rows + 1] = meter(g, colours)
  end
  scrye.setState(P .. "bars", table.concat(rows, "\n"))
end
local function draw_enemy()
  if drawn_enemy then scrye.setState(P .. "enemy", meter(drawn_enemy, GRADIENT.Enemy)) end
end
-- A path is watched once, however often the set changes; a path no longer drawn costs a redraw
-- of the same text, which the state store drops.
local function follow(path, draw)
  if type(path) ~= "string" or watched[path] then return end
  watched[path] = true
  scrye.watch(path, draw)
end

-- ------------------------------------------------------------------ build
local built_sig = nil

local function build(set, gmcp, why)
  local w = {}
  if METERS then
    drawn, drawn_enemy = set, gmcp and ENEMY or ENEMY_MIP
    for _, g in ipairs(set) do follow(g[2], draw_bars) ; follow(g[3], draw_bars) end
    follow(drawn_enemy[2], draw_enemy)
    draw_bars() ; draw_enemy()
    w[1] = { type = "meters", bind = P .. "bars" }
    w[2] = { type = "value", text = "Enemy: ", bind = gmcp and "char.combat.attacker" or "enemy.name", color = "error" }
    w[3] = { type = "meters", bind = P .. "enemy" }
  else
    for _, g in ipairs(set) do
      -- dim = true: the bar darkens as the value drops (green base for stats)
      w[#w + 1] = { type = "gauge", text = g[1], value = g[2], max = g[3], dim = true }
    end
  end
  if METERS then                               -- drawn above
  elseif gmcp then
    -- Char.Combat: attacker = the enemy's name, attacker_hp = its health percent
    w[#w + 1] = { type = "value", text = "Enemy: ", bind = "char.combat.attacker", color = "error" }
    w[#w + 1] = { type = "gauge", text = "Enemy", value = "char.combat.attacker_hp", max = 100,
                  dim = true, color = "error" }
  else
    w[#w + 1] = { type = "value", text = "Enemy: ", bind = "enemy.name", color = "error" }
    w[#w + 1] = { type = "gauge", text = "Enemy", value = "enemy.health", max = 100,
                  dim = true, color = "error" }
  end
  -- Same title every time: the host replaces a panel under the same key rather
  -- than adding a second one, keeping position and the companion's panel id.
  scrye.addPanel{
    title = "Vitals",
    width = METERS and 300 or 240,         -- the numbers stand beside the bars
    accent = "#D855B8",          -- signature: vitals rose (validated accent set)
    tabs = {
      { title = "Bars", widgets = w },
      { title = "Settings", widgets = {
          { type = "value", text = "Showing: ", bind = P .. "mode", color = "info" },
          { type = "label", text = "Which guild's bars to draw:", color = "dim" },
          { type = "buttonrow", buttons = {
              { text = "Auto",    action = function() set_pref("auto") end },
              { text = "Viking",  action = function() set_pref("viking") end },
              { text = "Cyborg",  action = function() set_pref("cyborg") end },
              { text = "Gentech", action = function() set_pref("gentech") end },
              { text = "Mage",    action = function() set_pref("mage") end },
              { text = "Juggernaut", action = function() set_pref("juggernaut") end },
              { text = "Elemental", action = function() set_pref("elemental") end },
              { text = "Bladesinger", action = function() set_pref("bladesinger") end },
              { text = "Shaman", action = function() set_pref("shaman") end },
              { text = "Necromancer", action = function() set_pref("necromancer") end },
              { text = "Priest", action = function() set_pref("priest") end },
              { text = "Warder", action = function() set_pref("warder") end },
              { text = "Generic", action = function() set_pref("generic") end },
          } },
          { type = "label", color = "dim",
            text = "Auto reads the feed (guild.state.guild / the vik.* keys). Viking gets HP/Seid/Vig/Rad, Cyborg gets HP/Power/Heat, Gentech gets HP/PU/CPC, Mage gets HP/SP/Umbra/Conc, Juggernaut gets HP/SP/Heat/Stim, Elemental gets HP/SP/Energy, Bladesinger gets HP/SP/Nekra/Sokra, Shaman gets HP/SP/Vis/Vis Major, Necromancer gets HP/SP/NP, Priest gets HP/SP/Mana/Piety, Warder gets HP/Focus/Voids/Boils, and Generic labels the GP bars with the server's own names for your guild. ('vitals guild auto|viking|cyborg|gentech|mage|juggernaut|elemental|bladesinger|shaman|necromancer|priest|warder|generic' works too.)" },
      } },
    },
  }
  scrye.setState(P .. "mode", why)
end

-- ------------------------------------------------------------------ apply
-- Which set does this character want right now? Cheap state reads, a rebuild
-- only when the answer changes - in practice once per character, then nothing.
local function apply()
  local gmcp = (scrye.getState("char.vitals.hp") or "") ~= ""
  -- guild.state.guild is the one field every guild's Guild.State carries, and it
  -- is on every page of a paged burst, so it is the identity to read. (Char.Vitals
  -- also carries `guild` for a cyborg but NOT for a viking, so it is not a
  -- dependable source - noted rather than used.)
  local gname = gmcp and (scrye.getState("guild.state.guild") or ""):lower() or ""
  local is_viking, is_cyborg, is_gentech, is_mage, is_jugg, is_elem, is_blade, is_shaman, is_necro, is_priest, is_warder
  if gmcp then
    is_viking = gname == "viking"
    is_cyborg = gname == "cyborg"
    is_gentech = gname == "gentech"
    is_mage = gname == "mage"
    is_jugg = gname == "juggernaut"
    is_elem = gname == "elemental"
    is_blade = gname == "bladesinger"
    is_shaman = gname == "shaman"
    is_necro = gname == "necromancer"
    is_priest = gname == "priest"
    is_warder = gname == "warder"
  else
    is_viking = (scrye.getState("vik.mseid") or "") ~= ""
  end
  local choice = pref
  if choice == "auto" then
    choice = (is_viking and "viking") or (is_cyborg and "cyborg")
          or (is_gentech and "gentech") or (is_mage and "mage") or (is_jugg and "juggernaut")
          or (is_elem and "elemental") or (is_blade and "bladesinger")
          or (is_shaman and "shaman") or (is_necro and "necromancer") or (is_priest and "priest")
          or (is_warder and "warder") or "generic"
  end

  -- A guild with no GMCP has no known shape, so it falls through to generic
  -- rather than to an empty set: decided BEFORE the chain below, because that
  -- chain is an if/elseif and a late reassignment of `choice` would not be seen.
  if choice == "cyborg"  and not cyborg_set(gmcp)  then choice = "generic" end
  if choice == "gentech" and not gentech_set(gmcp) then choice = "generic" end
  if choice == "mage"    and not mage_set(gmcp)    then choice = "generic" end
  if choice == "juggernaut" and not juggernaut_set(gmcp) then choice = "generic" end
  if choice == "elemental" and not elemental_set(gmcp) then choice = "generic" end
  if choice == "bladesinger" and not bladesinger_set(gmcp) then choice = "generic" end
  if choice == "shaman" and not shaman_set(gmcp, "", "") then choice = "generic" end
  if choice == "necromancer" and not necromancer_set(gmcp) then choice = "generic" end
  if choice == "priest" and not priest_set(gmcp) then choice = "generic" end
  if choice == "warder" and not warder_set(gmcp) then choice = "generic" end

  local set, why
  if choice == "warder" then
    set = warder_set(gmcp)
    why = "Warder"
  elseif choice == "priest" then
    set = priest_set(gmcp)
    why = "Priest"
  elseif choice == "necromancer" then
    set = necromancer_set(gmcp)
    why = "Necromancer"
  elseif choice == "shaman" then
    local gp1 = scrye.getState("guild.state.gp1_name") or ""
    local gp2 = scrye.getState("guild.state.gp2_name") or ""
    if gp1 == "" then gp1 = "Vis" end
    if gp2 == "" then gp2 = "Vis Major" end
    set = shaman_set(gmcp, gp1, gp2)
    why = "Shaman"
  elseif choice == "bladesinger" then
    set = bladesinger_set(gmcp)
    why = "Bladesinger"
  elseif choice == "elemental" then
    set = elemental_set(gmcp)
    why = "Elemental"
  elseif choice == "juggernaut" then
    set = juggernaut_set(gmcp)
    why = "Juggernaut"
  elseif choice == "mage" then
    set = mage_set(gmcp)
    why = "Mage"
  elseif choice == "gentech" then
    set = gentech_set(gmcp)
    why = "Gentech"
  elseif choice == "cyborg" then
    set = cyborg_set(gmcp)
    why = "Cyborg"
  elseif choice == "viking" then
    set = viking_set(gmcp)
    why = "Viking"
  else
    -- generic: under GMCP the server names the guild's pools itself
    local gp1 = scrye.getState("guild.info.gp1_name") or ""
    local gp2 = scrye.getState("guild.info.gp2_name") or ""
    if gp1 == "" then gp1 = "GP1" end
    if gp2 == "" then gp2 = "GP2" end
    set = generic_set(gmcp, gp1, gp2)
    why = "Generic (" .. gp1 .. "/" .. gp2 .. ")"
  end
  why = why .. (gmcp and " - GMCP" or " - MIP") .. (pref == "auto" and " (auto)" or " (pinned)")

  -- rebuild only when something visible changed (set, labels, feed, or source)
  local sig = why
  for _, g in ipairs(set) do sig = sig .. "|" .. g[1] .. "=" .. g[2] end
  if sig == built_sig then
    scrye.setState(P .. "mode", why)   -- keep the Settings line fresh regardless
    return
  end
  built_sig = sig
  build(set, gmcp, why)
end

set_pref = function(v)
  pref = v
  scrye.store.set("guild", v)
  scrye.print("[vitals] guild bars: " .. v)
  apply()
end

scrye.addAlias{
  pattern = "^vitals guild (auto|viking|cyborg|gentech|mage|juggernaut|elemental|bladesinger|shaman|necromancer|priest|warder|generic)$", regex = true,
  run = function(v) set_pref(v) end,
}

-- Nothing is known at load - start on what the state already says (fresh load
-- mid-session has live state; a cold connect gets the generic MIP set until the
-- first data lands). The prompt is the cheapest place to notice changes.
apply()
scrye.onPrompt(apply)
