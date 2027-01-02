-- Harness for 3s-vitals 2.0. State values mirror the 27-28 Aug captures (a viking
-- under GMCP: char.vitals hp 6323/6333, guild.state.points vitka 5852/7152; the
-- Char.Combat enemy "a growing misfigured cur" at 85%); the non-viking guild is
-- SYNTHETIC (a made-up "bard" with server-named Mana/Focus pools) - no capture from
-- another guild exists yet, which is exactly why the generic set takes its labels
-- from guild.info rather than a table in the plugin.
--
-- What this file protects: feed detection (GMCP vs MIP paths per set), guild
-- detection + the Settings override (persisted), the server-named GP labels, the
-- drift-proof viking bindings (points.vitka by name, never bars.gp1), the enemy
-- block per feed, the coffin gauge, rebuild-only-on-change, and the panel
-- vocabulary.

local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGIN = HERE .. "../../src/Scrye.App/plugins/3s-vitals/main.lua"

local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end

local printed, aliases, store, state, panel, panel_builds, prompt_hooks

local function fresh_client()
  printed, aliases = {}, {}
  store, state, panel, panel_builds = {}, {}, nil, 0
  prompt_hooks = {}
  scrye = {
    id = "3s-vitals",
    print = function(x) printed[#printed + 1] = tostring(x) end,
    store = {
      get = function(k) return store[k] end,
      set = function(k, v) store[k] = tostring(v) end,
    },
    addAlias = function(a) aliases[#aliases + 1] = a end,
    addPanel = function(pn) panel = pn; panel_builds = panel_builds + 1 end,
    setState = function(k, v) state[k] = v end,
    getState = function(k) return state[k] end,
    onPrompt = function(fn) prompt_hooks[#prompt_hooks + 1] = fn end,
  }
end

local function prompt() for _, fn in ipairs(prompt_hooks) do fn() end end
local function gauges()
  local out = {}
  for _, tab in ipairs(panel.tabs) do
    if tab.title == "Bars" then
      for _, w in ipairs(tab.widgets) do
        if w.type == "gauge" then out[#out + 1] = w end
      end
    end
  end
  return out
end
local function gauge(label)
  for _, g in ipairs(gauges()) do if g.text == label then return g end end
end
local function enemy_value()
  for _, tab in ipairs(panel.tabs) do
    if tab.title == "Bars" then
      for _, w in ipairs(tab.widgets) do
        if w.type == "value" and w.text == "Enemy: " then return w end
      end
    end
  end
end
local function set_alias(v)
  for _, a in ipairs(aliases) do
    -- match on the verb, not the exact alternation: the guild list grows
    if tostring(a.pattern):find("^%^vitals guild ") then a.run(v) return end
  end
end
local function mode() return tostring(state["plugin.3s-vitals.mode"] or "") end

-- =====================================================================
-- cold load, nothing known: the generic MIP set (correct for every guild but
-- one, and populates for a Viking too until the feed speaks)
fresh_client(); dofile(PLUGIN)
check(panel ~= nil and gauge("HP") and gauge("HP").value == "character.health.current",
  "cold load: generic MIP set")
check(gauge("GP1") and gauge("GP1").value == "character.gold.a", "cold load: unlabelled GP slots")
check(mode():find("MIP", 1, true) and mode():find("auto", 1, true), "cold load: mode line says MIP + auto")

-- MIP viking: the BBE feed speaks -> the named vik.* set (classic behaviour)
state["vik.mseid"] = "7152"
prompt()
check(gauge("Seid") and gauge("Seid").value == "vik.seid", "MIP viking: Seid by its named key")
check(gauge("Rad") and gauge("Rad").max == "vik.mrad", "MIP viking: Rad max path")
check(enemy_value().bind == "enemy.name", "MIP: enemy from the MIP paths")
check(mode():find("Viking", 1, true), "MIP viking: mode line")

-- =====================================================================
-- GMCP viking (capture values): char.vitals + guild.state -> the GMCP set
fresh_client(); dofile(PLUGIN)
state["char.vitals.hp"] = "6323"
state["guild.state.guild"] = "viking"
prompt()
check(gauge("HP").value == "char.vitals.hp" and gauge("HP").max == "char.vitals.maxhp",
  "GMCP viking: HP from Char.Vitals")
check(gauge("Seid") and gauge("Seid").value == "guild.state.points.vitka"
  and gauge("Seid").max == "guild.state.points.mvitka",
  "GMCP viking: Seid = points.vitka BY NAME (drift-proof), never bars.gp1")
check(gauge("Vig").value == "guild.state.points.viga" and gauge("Rad").value == "guild.state.points.drotta",
  "GMCP viking: Vig/Rad from points.viga/.drotta")
check(gauge("Coffin") and gauge("Coffin").value == "char.vitals.coffin",
  "GMCP: the coffin gauge rides along")
check(enemy_value().bind == "char.combat.attacker", "GMCP: enemy name from Char.Combat")
local eg
for _, g in ipairs(gauges()) do if g.text == "Enemy" then eg = g end end
check(eg and eg.value == "char.combat.attacker_hp" and eg.max == 100,
  "GMCP: enemy health = attacker_hp out of 100")

-- rebuild only on change: another prompt with the same state builds nothing new
local builds = panel_builds
prompt(); prompt()
check(panel_builds == builds, "no rebuild while nothing changed")

-- =====================================================================
-- GMCP, another guild (SYNTHETIC): the server names the pools itself
fresh_client(); dofile(PLUGIN)
state["char.vitals.hp"] = "1200"
state["guild.state.guild"] = "bard"
state["guild.info.gp1_name"] = "Mana"
state["guild.info.gp2_name"] = "Focus"
prompt()
check(gauge("Mana") and gauge("Mana").value == "guild.state.bars.gp1",
  "GMCP generic: gp1 bar wears the server's name for it")
check(gauge("Focus") and gauge("Focus").max == "guild.state.bars.gp2_max",
  "GMCP generic: gp2 likewise")
check(gauge("SP") and gauge("SP").value == "char.vitals.sp", "GMCP generic: SP is real here")
check(mode():find("Mana/Focus", 1, true), "mode line names the pools")

-- late-arriving names relabel the bars (one rebuild)
state["guild.info.gp1_name"] = "Chi"
prompt()
check(gauge("Chi") ~= nil and gauge("Mana") == nil, "a changed pool name relabels the bar")

-- =====================================================================
-- the Settings override: pin Generic on a viking, persisted; back to Auto
fresh_client(); dofile(PLUGIN)
state["char.vitals.hp"] = "6323"
state["guild.state.guild"] = "viking"
prompt()
check(gauge("Seid") ~= nil, "auto on a viking: viking set")
set_alias("generic")
check(gauge("Seid") == nil and gauge("GP1") ~= nil, "pinned generic on a viking")
check(store["guild"] == "generic", "the pin persists")
check(mode():find("pinned", 1, true), "mode line says pinned")
set_alias("auto")
check(gauge("Seid") ~= nil, "back to auto: viking set again")

-- a restart honours the stored pin
fresh_client()
store["guild"] = "generic"
dofile(PLUGIN)
state["char.vitals.hp"] = "6323"
state["guild.state.guild"] = "viking"
prompt()
check(gauge("Seid") == nil and gauge("GP1") ~= nil, "restart: the stored pin still holds")

-- the Settings buttons drive the same path as the alias
local btns
for _, tab in ipairs(panel.tabs) do
  if tab.title == "Settings" then
    for _, w in ipairs(tab.widgets) do
      if w.type == "buttonrow" then btns = w.buttons end
    end
  end
end
do
  local labels = {}
  for _, b in ipairs(btns or {}) do labels[#labels + 1] = b.text end
  local joined = table.concat(labels, ",")
  check(joined == "Auto,Viking,Cyborg,Gentech,Mage,Juggernaut,Elemental,Bladesinger,Shaman,Necromancer,Priest,Warder,Generic",
    "settings: a button per guild set, Auto first (got " .. joined .. ")")
end
btns[2].action()   -- "Viking"
check(gauge("Seid") ~= nil and store["guild"] == "viking", "the Viking button pins the viking set")

-- =====================================================================
-- panel vocabulary
local VALID = { gauge = true, value = true, label = true, buttonrow = true }
local ok_types = true
for _, tab in ipairs(panel.tabs) do
  for _, w in ipairs(tab.widgets) do
    if not VALID[w.type] then ok_types = false; print("bad widget: " .. tostring(w.type)) end
  end
end
check(ok_types and #panel.tabs == 2, "panel: Bars + Settings, every widget a known type")

-- =====================================================================
-- Cyborg (capture: Lobo, 1 Sep 2026). Values verbatim: power 4825/4912,
-- heat_pct 0, hp 8434/9576, coffin 2/25. The point of this block is that a
-- cyborg must NOT be handed the generic set - guild.info carries no gp1_name or
-- gp2_name for this guild, and guild.state has no bars at all, so the generic
-- bars would bind paths that do not exist and read empty.
do
  fresh_client(); dofile(PLUGIN)
  state["char.vitals.hp"] = 8434
  state["char.vitals.maxhp"] = 9576
  state["char.vitals.coffin"] = 2
  state["char.vitals.coffin_max"] = 25
  state["guild.state.guild"] = "cyborg"
  state["guild.state.power"] = 4825
  state["guild.state.power_max"] = 4912
  state["guild.state.heat_pct"] = 0
  prompt()

  check(gauge("Power") ~= nil, "cyborg: auto-detection gives a Power gauge")
  check(gauge("Power") and gauge("Power").value == "guild.state.power"
    and gauge("Power").max == "guild.state.power_max",
    "cyborg: Power is bound to power/power_max")
  check(gauge("Heat") ~= nil and gauge("Heat").max == 100,
    "cyborg: Heat is a percent, so its max is the literal 100")
  check(gauge("HP") ~= nil and gauge("HP").value == "char.vitals.hp",
    "cyborg: HP still comes from Char.Vitals")
  check(gauge("Coffin") ~= nil, "cyborg: the coffin gauge is kept")
  check(gauge("Seid") == nil and gauge("Vig") == nil, "cyborg: no viking bars")
  check(gauge("SP") == nil, "cyborg: no SP - a cyborg's sp reads 315/45 and means nothing here")
  check(gauge("GP1") == nil, "cyborg: NOT the generic set (guild.info names no pools for it)")
  check(tostring(state["plugin.3s-vitals.mode"]):find("Cyborg", 1, true) ~= nil,
    "cyborg: the Settings line says which set is showing")

  -- the pin works, and survives a restart
  set_alias("cyborg")
  check(store["guild"] == "cyborg", "cyborg: the pin is persisted")
  check(gauge("Power") ~= nil, "cyborg: pinned gives the same set auto did")
  check(mode():find("pinned", 1, true) ~= nil,
    "cyborg: ...and the Settings line stops saying auto")

  -- a viking on the same host still gets viking bars: the sets are chosen by
  -- guild.state.guild, so one guild's arrival must not have taught the plugin
  -- anything sticky about the other
  fresh_client(); dofile(PLUGIN)
  state["char.vitals.hp"] = 6323
  state["char.vitals.maxhp"] = 6333
  state["guild.state.guild"] = "viking"
  state["guild.state.points.vitka"] = 5852
  state["guild.state.points.mvitka"] = 7152
  prompt()
  check(gauge("Seid") ~= nil and gauge("Power") == nil,
    "cyborg: a viking is unaffected by the cyborg set existing")
end

-- =====================================================================
-- Gentech (capture: another player's character, 1 Sep 2026). PU 9750/11250 and
-- CPC 10000/10000 are the guild pools; SP is REAL for this guild (202/202) but
-- does not take a slot, because the pools are what move in a fight.
do
  fresh_client(); dofile(PLUGIN)
  state["char.vitals.hp"] = 3931
  state["char.vitals.maxhp"] = 3931
  state["char.vitals.coffin"] = 5
  state["char.vitals.coffin_max"] = 14
  state["char.vitals.sp"] = 202
  state["guild.state.guild"] = "gentech"
  state["guild.state.pu"] = 9750
  state["guild.state.pu_max"] = 11250
  state["guild.state.cpc"] = 10000
  state["guild.state.cpc_max"] = 10000
  prompt()

  check(gauge("PU") ~= nil and gauge("PU").value == "guild.state.pu"
    and gauge("PU").max == "guild.state.pu_max", "gentech: PU is bound to pu/pu_max")
  check(gauge("CPC") ~= nil, "gentech: CPC is the second pool")
  check(gauge("HP") ~= nil and gauge("Coffin") ~= nil, "gentech: HP and Coffin as everywhere else")
  check(gauge("SP") == nil, "gentech: SP is real here but does not take a slot")
  check(gauge("Power") == nil and gauge("Seid") == nil, "gentech: no other guild's bars")
  check(gauge("GP1") == nil, "gentech: NOT the generic set")
  check(mode():find("Gentech", 1, true) ~= nil, "gentech: the Settings line names the set")

  -- three guilds now detect from the same field, so one must not shadow another
  fresh_client(); dofile(PLUGIN)
  state["char.vitals.hp"] = 8434
  state["guild.state.guild"] = "cyborg"
  state["guild.state.power"] = 4825
  state["guild.state.power_max"] = 4912
  prompt()
  check(gauge("Power") ~= nil and gauge("PU") == nil,
    "gentech: a cyborg still gets the cyborg set")
end

-- Juggernaut (capture: icewind, 25 Sep 2026): HP / SP / Heat / Stim / Coffin
do
  fresh_client(); dofile(PLUGIN)
  state["char.vitals.hp"] = 863
  state["char.vitals.maxhp"] = 955
  state["char.vitals.sp"] = 785
  state["char.vitals.maxsp"] = 785
  state["guild.state.guild"] = "juggernaut"
  state["guild.state.heat_pct"] = 44
  state["guild.state.stim_pct"] = 56
  prompt()
  check(gauge("Heat") ~= nil and gauge("Heat").value == "guild.state.heat_pct" and gauge("Heat").max == 100,
    "juggernaut: heat is a percent of 100")
  check(gauge("Stim") ~= nil and gauge("Stim").value == "guild.state.stim_pct", "juggernaut: stims")
  check(gauge("SP") ~= nil and gauge("HP") ~= nil and gauge("Coffin") ~= nil, "juggernaut: HP, SP and Coffin")
  check(gauge("Power") == nil and gauge("GP1") == nil, "juggernaut: not the cyborg or the generic set")
  check(mode():find("Juggernaut", 1, true) ~= nil, "juggernaut: the Settings line names the set")
  set_alias("juggernaut")
  check(mode():find("pinned", 1, true) ~= nil, "juggernaut: 'vitals guild juggernaut' pins it")
end

-- =====================================================================
-- Elemental (Keyser's captures, 25 Nov 2026): energy is on Guild.Info
do
  fresh_client(); dofile(PLUGIN)
  state["char.vitals.hp"] = 3193
  state["char.vitals.maxhp"] = 3534
  state["char.vitals.sp"] = 759
  state["char.vitals.maxsp"] = 759
  state["guild.state.guild"] = "elemental"
  state["guild.info.energy"] = 1524
  state["guild.info.max_energy"] = 1576
  prompt()
  check(gauge("Energy") ~= nil and gauge("Energy").value == "guild.info.energy" and gauge("Energy").max == "guild.info.max_energy",
    "elemental: energy is bound to guild.info, with its own max")
  check(gauge("SP") ~= nil and gauge("HP") ~= nil and gauge("Coffin") ~= nil, "elemental: HP, SP and Coffin")
  check(gauge("GP1") == nil and gauge("Mana") == nil and gauge("PU") == nil and gauge("Heat") == nil, "elemental: not the generic set, nor another guild's")
  check(mode():find("Elemental", 1, true) ~= nil and mode():find("auto", 1, true) ~= nil, "elemental: the Settings line names the set (" .. mode() .. ")")
  -- the gswap: the same character as a gentech gets the gentech bars, and back again
  state["guild.state.guild"] = "gentech"
  prompt()
  check(gauge("PU") ~= nil and gauge("Energy") == nil, "elemental: after a gswap to gentech the bars follow")
  state["guild.state.guild"] = "elemental"
  prompt()
  check(gauge("Energy") ~= nil and gauge("PU") == nil, "elemental: and back")
  set_alias("generic")
  check(gauge("Energy") == nil, "elemental: 'vitals guild generic' still overrides")
  set_alias("elemental")
  check(gauge("Energy") ~= nil and mode():find("pinned", 1, true) ~= nil, "elemental: 'vitals guild elemental' pins it")
  do
    local pat = ""
    for _, a in ipairs(aliases) do if tostring(a.pattern):find("^%^vitals guild ") then pat = a.pattern end end
    check(pat:find("|elemental|", 1, true) ~= nil, "elemental: the alias takes 'vitals guild elemental' (" .. pat .. ")")
  end
  -- on MIP there is no known shape: the pin falls back to generic, not to nothing
  fresh_client(); dofile(PLUGIN)
  set_alias("elemental")
  check(gauge("HP") ~= nil and gauge("Energy") == nil and mode():find("Generic", 1, true) ~= nil, "elemental: pinned on MIP falls back to the generic set")
end

-- =====================================================================
-- Bladesinger (Erebseth's capture, 26 Nov 2026): nekra and sokra are on Guild.State
do
  fresh_client(); dofile(PLUGIN)
  state["char.vitals.hp"] = 1634
  state["char.vitals.maxhp"] = 1634
  state["char.vitals.sp"] = 1091
  state["char.vitals.maxsp"] = 1106
  state["guild.state.guild"] = "bladesinger"
  state["guild.state.nekra"] = 4444
  state["guild.state.nekra_max"] = 5100
  state["guild.state.sokra"] = 3700
  state["guild.state.sokra_max"] = 3700
  prompt()
  check(gauge("Nekra") ~= nil and gauge("Nekra").value == "guild.state.nekra" and gauge("Nekra").max == "guild.state.nekra_max",
    "bladesinger: nekra is bound to guild.state, with its own max")
  check(gauge("Sokra") ~= nil and gauge("Sokra").value == "guild.state.sokra" and gauge("Sokra").max == "guild.state.sokra_max",
    "bladesinger: sokra likewise")
  do
    local order = {}
    for _, g in ipairs(gauges()) do order[#order + 1] = g.text end
    check(table.concat(order, ",") == "HP,SP,Nekra,Sokra,Coffin,Enemy", "bladesinger: HP, SP, the two pools, Coffin, then the enemy (" .. table.concat(order, ",") .. ")")
  end
  check(gauge("GP1") == nil and gauge("Energy") == nil and gauge("Seid") == nil and gauge("Heat") == nil, "bladesinger: not the generic set, nor another guild's")
  check(mode():find("Bladesinger", 1, true) ~= nil and mode():find("auto", 1, true) ~= nil, "bladesinger: the Settings line names the set (" .. mode() .. ")")
  -- another guild on the same host is unaffected, and a swap is followed
  state["guild.state.guild"] = "elemental"
  prompt()
  check(gauge("Energy") ~= nil and gauge("Nekra") == nil, "bladesinger: an elemental still gets the elemental set")
  state["guild.state.guild"] = "bladesinger"
  prompt()
  check(gauge("Nekra") ~= nil and gauge("Energy") == nil, "bladesinger: and back")
  set_alias("generic")
  check(gauge("Nekra") == nil, "bladesinger: 'vitals guild generic' still overrides")
  set_alias("bladesinger")
  check(gauge("Nekra") ~= nil and store["guild"] == "bladesinger" and mode():find("pinned", 1, true) ~= nil, "bladesinger: 'vitals guild bladesinger' pins it")
  do
    local pat = ""
    for _, a in ipairs(aliases) do if tostring(a.pattern):find("^%^vitals guild ") then pat = a.pattern end end
    check(pat:find("|bladesinger|", 1, true) ~= nil, "bladesinger: the alias takes 'vitals guild bladesinger' (" .. pat .. ")")
  end
  -- the Settings button drives the same path
  fresh_client(); dofile(PLUGIN)
  state["char.vitals.hp"] = 1634
  for _, tab in ipairs(panel.tabs) do
    if tab.title == "Settings" then
      for _, w in ipairs(tab.widgets) do
        if w.type == "buttonrow" then
          for _, b in ipairs(w.buttons) do if b.text == "Bladesinger" then b.action() end end
        end
      end
    end
  end
  check(gauge("Nekra") ~= nil and store["guild"] == "bladesinger", "bladesinger: the button pins the set")
  -- on MIP there is no known shape: the pin falls back to generic, not to nothing
  fresh_client(); dofile(PLUGIN)
  set_alias("bladesinger")
  check(gauge("HP") ~= nil and gauge("Nekra") == nil and mode():find("Generic", 1, true) ~= nil, "bladesinger: pinned on MIP falls back to the generic set")
end

-- =====================================================================
-- Shaman (Hardy's capture, 5 Dec 2026): gp1 / gp2 straight on Guild.State, named by the server
do
  fresh_client(); dofile(PLUGIN)
  state["char.vitals.hp"] = 2138
  state["char.vitals.maxhp"] = 2297
  state["char.vitals.sp"] = 763
  state["char.vitals.maxsp"] = 486
  state["guild.state.guild"] = "shaman"
  state["guild.state.gp1"] = 55
  state["guild.state.gp1_max"] = 58
  state["guild.state.gp2"] = 29
  state["guild.state.gp2_max"] = 29
  prompt()
  -- the names come only in the whole message at login: without them the bars still have names
  check(gauge("Vis") ~= nil and gauge("Vis").value == "guild.state.gp1" and gauge("Vis").max == "guild.state.gp1_max",
    "shaman: Vis is bound to guild.state.gp1, not to a bars block")
  check(gauge("Vis Major") ~= nil and gauge("Vis Major").value == "guild.state.gp2" and gauge("Vis Major").max == "guild.state.gp2_max",
    "shaman: Vis Major likewise")
  do
    local order = {}
    for _, g in ipairs(gauges()) do order[#order + 1] = g.text end
    check(table.concat(order, ",") == "HP,SP,Vis,Vis Major,Coffin,Enemy", "shaman: HP, SP, the two pools, Coffin, then the enemy (" .. table.concat(order, ",") .. ")")
  end
  check(gauge("GP1") == nil and gauge("Nekra") == nil and gauge("Energy") == nil and gauge("Seid") == nil, "shaman: not the generic set, nor another guild's")
  check(mode():find("Shaman", 1, true) ~= nil and mode():find("auto", 1, true) ~= nil, "shaman: the Settings line names the set (" .. mode() .. ")")
  -- the server's own names, as they are in the capture, and a renamed pool relabels its bar
  state["guild.state.gp1_name"] = "Vis"
  state["guild.state.gp2_name"] = "Vis Major"
  local builds = panel_builds
  prompt()
  check(panel_builds == builds and gauge("Vis") ~= nil, "shaman: the server's names are the ones already shown - no rebuild")
  state["guild.state.gp2_name"] = "Vis Maxima"
  prompt()
  check(gauge("Vis Maxima") ~= nil and gauge("Vis Maxima").value == "guild.state.gp2" and gauge("Vis Major") == nil, "shaman: a pool the server names differently wears that name")
  state["guild.state.gp2_name"] = "Vis Major"
  -- guild.info names (another guild's leftovers) are not a shaman's
  state["guild.info.gp1_name"] = "Mana"
  prompt()
  check(gauge("Mana") == nil and gauge("Vis") ~= nil, "shaman: guild.info's pool names are not read")
  state["guild.info.gp1_name"] = nil
  -- another guild on the same host is unaffected, and a swap is followed
  state["guild.state.guild"] = "bladesinger"
  prompt()
  check(gauge("Nekra") ~= nil and gauge("Vis") == nil, "shaman: a bladesinger still gets the bladesinger set")
  state["guild.state.guild"] = "shaman"
  prompt()
  check(gauge("Vis") ~= nil and gauge("Nekra") == nil, "shaman: and back")
  set_alias("generic")
  check(gauge("Vis") == nil and gauge("GP1") ~= nil, "shaman: 'vitals guild generic' still overrides")
  set_alias("shaman")
  check(gauge("Vis") ~= nil and store["guild"] == "shaman" and mode():find("pinned", 1, true) ~= nil, "shaman: 'vitals guild shaman' pins it")
  do
    local pat = ""
    for _, a in ipairs(aliases) do if tostring(a.pattern):find("^%^vitals guild ") then pat = a.pattern end end
    check(pat:find("|shaman|", 1, true) ~= nil, "shaman: the alias takes 'vitals guild shaman' (" .. pat .. ")")
  end
  -- the Settings button drives the same path
  fresh_client(); dofile(PLUGIN)
  state["char.vitals.hp"] = 2138
  for _, tab in ipairs(panel.tabs) do
    if tab.title == "Settings" then
      for _, w in ipairs(tab.widgets) do
        if w.type == "buttonrow" then
          for _, b in ipairs(w.buttons) do if b.text == "Shaman" then b.action() end end
        end
      end
    end
  end
  check(gauge("Vis") ~= nil and gauge("Vis Major") ~= nil and store["guild"] == "shaman", "shaman: the button pins the set")
  -- on MIP there is no known shape: the pin falls back to generic, not to nothing
  fresh_client(); dofile(PLUGIN)
  set_alias("shaman")
  check(gauge("HP") ~= nil and gauge("Vis") == nil and mode():find("Generic", 1, true) ~= nil, "shaman: pinned on MIP falls back to the generic set")
end

-- =====================================================================
-- Necromancer (Biffen's capture, 14 Dec 2026): np / np_max on Guild.State; hp, sp and the
-- coffin from Char.Vitals, as the guild's feed says they are. Values verbatim: hp 1198/1198,
-- sp 780/672 (over its max), coffin 0/5, np 10/10.
do
  fresh_client(); dofile(PLUGIN)
  state["char.vitals.hp"] = 1198
  state["char.vitals.maxhp"] = 1198
  state["char.vitals.sp"] = 780
  state["char.vitals.maxsp"] = 672
  state["char.vitals.coffin"] = 0
  state["char.vitals.coffin_max"] = 5
  state["guild.state.guild"] = "necromancer"
  state["guild.state.np"] = 10
  state["guild.state.np_max"] = 10
  prompt()
  check(gauge("NP") ~= nil and gauge("NP").value == "guild.state.np" and gauge("NP").max == "guild.state.np_max",
    "necromancer: NP is bound to guild.state.np against np_max")
  check(gauge("HP").value == "char.vitals.hp" and gauge("SP").value == "char.vitals.sp" and gauge("SP").max == "char.vitals.maxsp"
    and gauge("Coffin").value == "char.vitals.coffin", "necromancer: hp, sp and the coffin from Char.Vitals")
  do
    local order = {}
    for _, g in ipairs(gauges()) do order[#order + 1] = g.text end
    check(table.concat(order, ",") == "HP,SP,NP,Coffin,Enemy", "necromancer: HP, SP, NP, Coffin, then the enemy (" .. table.concat(order, ",") .. ")")
  end
  check(gauge("GP1") == nil and gauge("Vis") == nil and gauge("Nekra") == nil and gauge("Seid") == nil, "necromancer: not the generic set, nor another guild's")
  check(mode():find("Necromancer", 1, true) ~= nil and mode():find("auto", 1, true) ~= nil, "necromancer: the Settings line names the set (" .. mode() .. ")")
  local builds = panel_builds
  prompt(); prompt()
  check(panel_builds == builds, "necromancer: no rebuild while nothing changed")
  -- the capture opens as a druid, which has no set of its own, and joins the necromancers
  state["guild.state.guild"] = "druid"
  prompt()
  check(gauge("NP") == nil and gauge("GP1") ~= nil, "necromancer: a druid gets the generic set")
  state["guild.state.guild"] = "necromancer"
  prompt()
  check(gauge("NP") ~= nil and gauge("GP1") == nil, "necromancer: and the swap is followed")
  set_alias("generic")
  check(gauge("NP") == nil and gauge("GP1") ~= nil, "necromancer: 'vitals guild generic' still overrides")
  set_alias("necromancer")
  check(gauge("NP") ~= nil and store["guild"] == "necromancer" and mode():find("pinned", 1, true) ~= nil, "necromancer: 'vitals guild necromancer' pins it")
  do
    local pat = ""
    for _, a in ipairs(aliases) do if tostring(a.pattern):find("^%^vitals guild ") then pat = a.pattern end end
    check(pat:find("|necromancer|", 1, true) ~= nil, "necromancer: the alias takes 'vitals guild necromancer' (" .. pat .. ")")
  end
  -- the Settings button drives the same path
  fresh_client(); dofile(PLUGIN)
  state["char.vitals.hp"] = 1198
  for _, tab in ipairs(panel.tabs) do
    if tab.title == "Settings" then
      for _, w in ipairs(tab.widgets) do
        if w.type == "buttonrow" then
          for _, b in ipairs(w.buttons) do if b.text == "Necromancer" then b.action() end end
        end
      end
    end
  end
  check(gauge("NP") ~= nil and store["guild"] == "necromancer", "necromancer: the button pins the set")
  -- on MIP there is no known shape: the pin falls back to generic, not to nothing
  fresh_client(); dofile(PLUGIN)
  set_alias("necromancer")
  check(gauge("HP") ~= nil and gauge("NP") == nil and mode():find("Generic", 1, true) ~= nil, "necromancer: pinned on MIP falls back to the generic set")
end

-- =====================================================================
-- Priest (capture: Whiskey, 2 Jan 2027)
do
  fresh_client(); dofile(PLUGIN)
  state["char.vitals.hp"] = 2954
  state["guild.state.guild"] = "priest"
  prompt()
  local order = {}
  for _, g in ipairs(gauges()) do order[#order + 1] = g.text end
  check(table.concat(order, ",") == "HP,SP,Mana,Piety,Coffin,Enemy", "priest: HP, SP, Mana, Piety, Coffin, then the enemy (" .. table.concat(order, ",") .. ")")
  check(gauge("Mana").value == "guild.state.mana" and gauge("Mana").max == "guild.state.mana_max"
    and gauge("Piety").value == "guild.state.piety" and gauge("Piety").max == "guild.state.piety_max", "priest: the pools are bound to Guild.State")
  check(mode():find("Priest", 1, true) and mode():find("auto", 1, true), "priest: the Settings line names the set (" .. mode() .. ")")
  state["guild.state.guild"] = "druid" ; prompt()
  check(gauge("Mana") == nil and gauge("GP1") ~= nil, "priest: another guild's character gets its own set")
  set_alias("priest")
  check(gauge("Mana") ~= nil and store["guild"] == "priest", "priest: 'vitals guild priest' pins it")
  local pat = ""
  for _, a in ipairs(aliases) do if tostring(a.pattern):find("^%^vitals guild ") then pat = a.pattern end end
  check(pat:find("|priest|", 1, true) ~= nil, "priest: the alias takes 'vitals guild priest'")
  fresh_client(); dofile(PLUGIN) ; set_alias("priest")
  check(gauge("HP") ~= nil and gauge("Mana") == nil, "priest: pinned on MIP falls back to the generic set")
end

-- =====================================================================
-- Warder (capture: Rocky, 2 Jan 2027)
do
  fresh_client(); dofile(PLUGIN)
  state["char.vitals.hp"] = 5188
  state["guild.state.guild"] = "warder"
  prompt()
  local order = {}
  for _, g in ipairs(gauges()) do order[#order + 1] = g.text end
  check(table.concat(order, ",") == "HP,Focus,Voids,Boils,Coffin,Enemy", "warder: HP, Focus, Voids, Boils, Coffin, then the enemy (" .. table.concat(order, ",") .. ")")
  check(gauge("Focus").value == "guild.state.focus.current" and gauge("Focus").max == "guild.state.focus.max"
    and gauge("Voids").value == "guild.state.bars.gp2" and gauge("Voids").max == "guild.state.bars.gp2_max"
    and gauge("Boils").value == "guild.info.boils.current" and gauge("Boils").max == "guild.info.boils.max", "warder: the pools and where they come from")
  check(mode():find("Warder", 1, true) and mode():find("auto", 1, true), "warder: the Settings line names the set (" .. mode() .. ")")
  state["guild.state.guild"] = "druid" ; prompt()
  check(gauge("Focus") == nil and gauge("GP1") ~= nil, "warder: another guild's character gets its own set")
  set_alias("warder")
  check(gauge("Focus") ~= nil and store["guild"] == "warder", "warder: 'vitals guild warder' pins it")
  local pat = ""
  for _, a in ipairs(aliases) do if tostring(a.pattern):find("^%^vitals guild ") then pat = a.pattern end end
  check(pat:find("|warder|", 1, true) ~= nil, "warder: the alias takes 'vitals guild warder'")
  fresh_client(); dofile(PLUGIN) ; set_alias("warder")
  check(gauge("HP") ~= nil and gauge("Focus") == nil, "warder: pinned on MIP falls back to the generic set")
end

-- =====================================================================
-- 2.7.0: gradient bars where the host has `meters` (API 1.26). Everything above ran without
-- scrye.api, as an old host: there the gauges stay.
do
  local watches
  local function new_client(api)
    fresh_client()
    watches = {}
    scrye.api = api
    scrye.watch = function(path, fn) watches[#watches + 1] = { path, fn } end
    dofile(PLUGIN)
  end
  local function feed(path, v)
    state[path] = v
    for _, w in ipairs(watches) do if w[1] == path then w[2](v, path) end end
  end
  local function rows(key)
    local out = {}
    for line in tostring(state["plugin.3s-vitals." .. key] or ""):gmatch("[^\n]+") do
      local f = {}
      for x in (line .. "\t"):gmatch("(.-)\t") do f[#f + 1] = x end
      out[#out + 1] = f
      out[f[1]] = f
    end
    return out
  end

  new_client("1.29")
  feed("char.vitals.hp", 6323) feed("char.vitals.maxhp", 6333)
  feed("guild.state.guild", "viking")
  feed("guild.state.points.vitka", 5852) feed("guild.state.points.mvitka", 7152)
  prompt()
  check(#gauges() == 0 and panel.tabs[1].widgets[1].type == "meters" and panel.tabs[1].widgets[3].type == "meters", "meters: bars, then the enemy's")
  check(enemy_value().bind == "char.combat.attacker", "meters: the enemy's name between them")
  check(panel.width == 300, "meters: room for the numbers")
  local b = rows("bars")
  check(#b == 5 and b[1][1] == "HP" and b[2][1] == "Seid" and b[5][1] == "Coffin", "meters: the viking set, in order")
  check(table.concat(b.HP, "|") == "HP|6323|6333|6,323 / 6,333|#1F5A32|#8FE0A0", "meters: HP in green: " .. table.concat(b.HP, "|"))
  check(b.Seid[4] == "5,852 / 7,152", "meters: seid's numbers")
  check(b.Vig[2] == "0" and b.Vig[4] == "", "meters: nothing known yet is an empty bar")
  local seen, clash = {}, false
  for _, r in ipairs(b) do if seen[r[6]] then clash = true end seen[r[6]] = true end
  check(not clash and not seen["#FF9A8A"], "meters: no two alike, and none in the enemy's red")

  -- live: a value moves without a prompt and without a rebuild
  local builds, n = panel_builds, #watches
  feed("char.vitals.hp", 1500)
  check(rows("bars").HP[2] == "1500" and panel_builds == builds, "meters: the bar follows the value")
  feed("char.combat.attacker_hp", 85)
  check(table.concat(rows("enemy")[1], "|") == "Enemy|85|100|85%|#6E1616|#FF9A8A", "meters: the enemy in red, in percent")

  -- another guild: SP is blue, and the paths already watched are not watched twice
  feed("char.vitals.sp", 1314) feed("char.vitals.maxsp", 882)
  feed("guild.state.guild", "bladesinger")
  feed("guild.state.nekra", 4444) feed("guild.state.nekra_max", 5100)
  prompt()
  b = rows("bars")
  check(b.SP[5] == "#1B3F8F" and b.SP[4] == "1,314 / 882", "meters: SP in blue, over its max as sent")
  check(b.Nekra[5] ~= b.Sokra[5] and b.Seid == nil, "meters: the pools apart, the viking's gone")
  feed("guild.state.guild", "viking") prompt()
  feed("guild.state.guild", "bladesinger") prompt()
  local count = {}
  for _, w in ipairs(watches) do count[w[1]] = (count[w[1]] or 0) + 1 end
  local twice = false
  for _, c in pairs(count) do if c > 1 then twice = true end end
  check(not twice and #watches > n, "meters: each path is watched once")

  -- heat: a percent, in its own orange
  feed("guild.state.guild", "juggernaut") feed("guild.state.heat_pct", 44) feed("guild.state.stim_pct", 56)
  prompt()
  b = rows("bars")
  check(b.Heat[3] == "100" and b.Heat[4] == "44%" and b.Heat[5] == "#7A3410" and b.Stim[4] == "56%", "meters: heat and stims in percent")

  -- a pool the server names: tabs and markup in the name cannot break the row
  feed("guild.state.guild", "bard") feed("guild.info.gp1_name", "Ma\tn@") feed("guild.state.bars.gp1", 7)
  prompt()
  b = rows("bars")
  check(b[3][1] == "Ma n@@" and b[3][2] == "0" and b[3][4] == "7", "meters: a pool without a max shows its number: " .. table.concat(b[3], "|"))

  -- MIP
  new_client("1.26")
  feed("enemy.health", 40)
  feed("character.health.current", 90) feed("character.health.max", 100)
  check(rows("bars").HP[4] == "90 / 100" and rows("enemy")[1][2] == "40" and enemy_value().bind == "enemy.name", "meters: the MIP paths")
  -- hosts without the widget
  for _, api in ipairs({ "1.25", "1.9", "" }) do
    new_client(api)
    check(#gauges() > 0 and #watches == 0 and panel.width == 240, "API '" .. api .. "' keeps the gauges")
  end
  new_client("2.0")
  check(#gauges() == 0, "API 2.0 has them")
  scrye.api, scrye.watch = nil, nil
end

print(string.format("vitals_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
