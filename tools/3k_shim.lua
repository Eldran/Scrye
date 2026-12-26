-- ---------- 3Kingdoms' feed ----------
-- GENERATED FILE: this plugin is the 3Scapes one with 3Kingdoms' feed in front of it. Change
-- the 3S plugin, tools/3k_shim.lua or tools/derive_3k.py and run `python3 tools/derive_3k.py`.
--
-- 3Kingdoms has no GMCP; its MIP names the room by number (BAH) since December 2026. The client
-- hands that over as Mip.Room, Mip.Thing and Mip.XP (plugin API 1.29), and the block below
-- gives the code under it a `scrye` that turns them into the packages it was written for:
--   Room.Info      Mip.Room. No area, and every exit's destination is 0 (withheld).
--   Room.Contents  the Mip.Things (HAA) between a room's number and the next prompt, or those of
--                  a 'look', which sends the things again without the number - or, when
--                  the MUD sends none, the =M= / =P= lines of its display settings.
--   Char.Combat    the enemy MIP reports (enemy.name, enemy.health, combat.round).
--   Char.XP        Mip.XP. The server rounds it, so the rates are worked out here over minutes.
-- Room.Map, Room.Death and the Guild packages have no counterpart and are never heard.
do
  local host = scrye
  local clock = 0
  local k3 = {
    key = {},          -- a thing's name -> the word HAA says the MUD knows it by
    haa = false,       -- a Mip.Thing has arrived since the plugin loaded
    things = {},       -- what the room being described holds, so far
    room = nil,        -- its number: set by Mip.Room, cleared when the contents are handed on
    bare = 0,          -- rooms entered while nothing has ever said what a room holds
  }
  scrye = setmetatable({ k3 = k3 }, { __index = host })
  host.every(1, function() clock = clock + 1 end)

  -- ---- what is in the room ----
  local function flush()
    if k3.timer then host.cancel(k3.timer) ; k3.timer = nil end
    local num, items = k3.room, k3.things
    k3.room, k3.things = nil, {}
    local exits = k3.exits
    k3.exits = nil
    if not num then
      -- exits, but no number: a look, the heartbeat repeating them - or a room that has none
      if exits and k3.on_exits then k3.on_exits(exits) end
      if #items == 0 or not k3.last then return false end
      num = k3.last                       -- a look: the whole list again, for the same room
    end
    k3.last = num
    if #items > 0 then k3.bare = 0
    elseif not k3.haa and not k3.marked then
      k3.bare = k3.bare + 1
      if k3.bare == 8 and k3.on_bare then k3.on_bare() end
    end
    if k3.contents then k3.contents(host.json.encode({ num = num, items = items })) end
    return true
  end
  local function start_contents(fn)
    k3.contents = fn
    host.onGmcp("Mip.Room", function(json)
      local ok, r = pcall(host.json.decode, json)
      if not ok or type(r) ~= "table" then return end
      if k3.room then k3.things = {} end  -- the last room never got its prompt: its things are not this one's
      k3.room = tonumber(r.num)
      k3.exits = nil
      if k3.timer then host.cancel(k3.timer) end
      -- a prompt the client never flagged must not leave the room unread
      k3.timer = host.after(2, function() k3.timer = nil ; if flush() and k3.prompt then k3.prompt() end end)
    end)
    host.onGmcp("Mip.Exits", function(json)
      local ok, t = pcall(host.json.decode, json)
      if ok and type(t) == "table" and type(t.exits) == "table" then k3.exits = t.exits end
    end)
    host.onDisconnect(function() k3.room, k3.last, k3.exits, k3.things = nil, nil, nil, {} end)
    host.onGmcp("Mip.Thing", function(json)
      local ok, t = pcall(host.json.decode, json)
      if not ok or type(t) ~= "table" then return end
      if not k3.haa then k3.haa = true ; k3.things = {} end      -- the =M= lines step aside
      local name = tostring(t.name or "")
      if tostring(t.key or "") ~= "" then k3.key[name] = tostring(t.key) end
      k3.things[#k3.things + 1] = { name = name, type = t.type }
    end)
    local function marker(kind)
      return function(name)
        if k3.haa then return end
        k3.marked = true
        k3.things[#k3.things + 1] = { name = tostring(name or ""), type = kind }
      end
    end
    host.addTrigger{ pattern = [[^\s*(?:=M= ?|\[MONSTAR!\])(.+?)\s*$]], regex = true, run = marker("monster") }
    host.addTrigger{ pattern = [[^\s*(?:=P= ?|\[PLAYAR!\])(.+?)\s*$]], regex = true, run = marker("player") }
    host.onPrompt(function() flush() ; if k3.prompt then k3.prompt() end end)
  end

  -- ---- the fight ----
  local function start_combat(fn)
    local dead, last_hp                   -- dead: the enemy whose killing blow was seen
    local function plain(s) return (tostring(s or ""):lower():gsub("^the ", ""):gsub("^an? ", "")) end
    local function push(path)
      local name, raw = tostring(host.getState("enemy.name") or ""), host.getState("enemy.health")
      local hp = tonumber(raw)
      -- MIP can go on naming a mob after it died; the next one of the same name arrives healthier
      if path == "enemy.name" or (dead and hp and last_hp and hp > last_hp) then dead = nil end
      last_hp = hp
      local alive = name ~= "" and dead == nil
      fn(host.json.encode({ attacker = alive and name or "", attacker_hp = hp, rounds = alive and 1 or 0 }))
    end
    for _, path in ipairs({ "enemy.name", "enemy.health", "combat.round" }) do
      host.watch(path, function() push(path) end)
    end
    host.addTrigger{ pattern = [[dealt the killing blow to (.+)\.]], regex = true, run = function(victim)
      local name = tostring(host.getState("enemy.name") or "")
      if name ~= "" and plain(name) == plain(victim) then dead = name ; push("blow") end
    end }
  end

  -- ---- XP ----
  local function start_xp(fn)
    local log = {}                        -- { at, xp }, one a minute at most, an hour of them
    host.onGmcp("Mip.XP", function(json)
      local ok, d = pcall(host.json.decode, json)
      local xp = ok and type(d) == "table" and tonumber(d.xp)
      if not xp then return end
      k3.xp = d
      if #log == 0 or clock - log[#log].at >= 60 then log[#log + 1] = { at = clock, xp = xp } end
      while #log > 1 and clock - log[1].at > 3600 do table.remove(log, 1) end
      local first, half = log[1], log[1]
      for _, s in ipairs(log) do if clock - s.at <= 1800 then half = s break end end
      local secs = clock - first.at
      -- rounded numbers say nothing over a few fights: no rate before ten minutes
      fn(host.json.encode({ xp = xp, gain30 = math.max(0, xp - half.xp),
        per_hour = secs >= 600 and math.max(0, math.floor((xp - first.xp) * 3600 / secs)) or 0 }))
    end)
    host.onDisconnect(function() log = {} end)
  end

  function scrye.onGmcp(pkg, fn)
    if pkg == "Room.Info" then if not k3.no_rooms then host.onGmcp("Mip.Room", fn) end
    elseif pkg == "Room.Contents" then start_contents(fn)
    elseif pkg == "Char.Combat" then start_combat(fn)
    elseif pkg == "Char.XP" then start_xp(fn) end
  end
  -- the room's contents reach the plugin before its own prompt handler looks at them
  function scrye.onPrompt(fn) k3.prompt = fn end
  local SAME = { ["char.vitals.hp"] = "character.health.current", ["char.vitals.maxhp"] = "character.health.max",
                 ["char.vitals.sp"] = "character.spell.current",  ["char.vitals.maxsp"] = "character.spell.max" }
  function scrye.getState(path) return host.getState(SAME[path] or path) end
--@FARMER@
end

