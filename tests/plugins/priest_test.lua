-- Harness for 3s-priest. The payloads in CAP are the plugin's real input, taken from Whiskey's
-- capture of 2 Jan 2027 (gmcp-fields-3S_Whiskey-20270102-093758.md). What it does not hold is
-- marked SYNTHETIC.
--
--   lua5.4 priest_test.lua    (from anywhere; tests/plugins/run.sh runs them all, as CI does)

local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGIN = HERE .. "../../src/Scrye.App/plugins/3s-priest/main.lua"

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

local CAP = {}
CAP.state = {
  [==[{ "healall": { "reset_pct": 0, "unlocked": 0 }, "maname": { "reset_pct": 0, "unlocked": 0 }, "mana_max": 2550, "piety": 1025, "last_gxp": 485, "full": 1, "faith": "Exemplary", "pages": 2, "cleansing": { "beseech": 3, "beseech_max": 3, "reset_pct": 28 }, "chariot": { "ready": 1, "unlocked": 1 }, "guild": "priest", "morale": "Strong", "mana": 2486, "mana_base_max": 2550, "holy_burden": 0, "favor": "Overpowering", "meditating": 0, "offered_mana": 0, "page": 1, "invincibility": { "current": 2, "round_pct": 0, "max": 2, "unlocked": 1 }, "mends": { "current": 14, "reset_pct": 18, "max": 14 } }]==],
  [==[{ "piety_pct": 96, "strayed": 0, "protection": 1, "piety_max": 1065, "full": 1, "pages": 2, "reciting": 0, "guild": "priest", "page": 2 }]==],
  [==[{ "piety": 1024, "mana": 2548, "guild": "priest", "favor": "Earth Shattering" }]==],
  [==[{ "piety": 1023, "mana": 2472, "guild": "priest", "favor": "Overpowering" }]==],
  [==[{ "mana": 2513, "piety": 1024, "guild": "priest" }]==],
  [==[{ "piety": 1023, "mana": 2504, "guild": "priest", "favor": "Earth Shattering" }]==],
  [==[{ "mana": 2384, "piety": 1022, "guild": "priest", "piety_pct": 95 }]==],
  [==[{ "mana": 2421, "piety": 1021, "guild": "priest", "favor": "Staggering", "mends": { "current": 14, "reset_pct": 19, "max": 14 } }]==],
  [==[{ "piety": 1020, "mana": 2464, "guild": "priest", "favor": "Overpowering" }]==],
  [==[{ "cleansing": { "beseech": 3, "beseech_max": 3, "reset_pct": 29 }, "mana": 2433, "piety": 1021, "guild": "priest", "favor": "Earth Shattering" }]==],
  [==[{ "mana": 2383, "piety": 1020, "guild": "priest", "last_gxp": 456, "favor": "Overpowering" }]==],
  [==[{ "piety": 1019, "mana": 2382, "guild": "priest", "last_gxp": 485 }]==],
  [==[{ "offered_mana": 481, "piety": 1052, "mana": 2550, "guild": "priest", "last_gxp": 452, "favor": "Awe Inspiring", "mends": { "current": 14, "reset_pct": 66, "max": 14 } }]==],
  [==[{ "offered_mana": 455, "mana": 2377, "piety": 1051, "guild": "priest", "last_gxp": 485 }]==],
  [==[{ "offered_mana": 429, "mana": 2469, "piety": 1052, "guild": "priest", "last_gxp": 440 }]==],
  [==[{ "offered_mana": 403, "piety": 1051, "mana": 2463, "guild": "priest", "last_gxp": 485, "favor": "Earth Shattering" }]==],
  [==[{ "offered_mana": 377, "piety": 1050, "mana": 2438, "guild": "priest", "last_gxp": 440, "favor": "Awe Inspiring" }]==],
  [==[{ "offered_mana": 351, "piety": 1049, "mana": 2495, "guild": "priest", "last_gxp": 481, "favor": "Earth Shattering" }]==],
  [==[{ "offered_mana": 325, "piety": 1048, "mana": 2550, "guild": "priest", "last_gxp": 485, "favor": "Awe Inspiring", "mends": { "current": 14, "reset_pct": 67, "max": 14 } }]==],
  [==[{ "offered_mana": 299, "mana": 2510, "piety": 1049, "guild": "priest", "last_gxp": 465 }]==],
  [==[{ "offered_mana": 273, "piety": 1048, "cleansing": { "beseech": 3, "beseech_max": 3, "reset_pct": 16 }, "mana": 2522, "guild": "priest", "favor": "Earth Shattering", "last_gxp": 485 }]==],
  [==[{ "offered_mana": 247, "mana": 2550, "piety": 1047, "guild": "priest", "last_gxp": 448 }]==],
  [==[{ "offered_mana": 221, "piety": 1046, "mana": 2529, "guild": "priest", "last_gxp": 473, "favor": "Staggering" }]==],
  [==[{ "offered_mana": 195, "piety": 1045, "mana": 2516, "guild": "priest", "last_gxp": 444, "favor": "Earth Shattering" }]==]
}
CAP.progress = {
  [==[{ "donated": 10233700, "guild_level": 79, "age_seconds": 3246218, "quest_bonus": "none", "explorer_bonus": "small", "guild_level_max": 125, "full": 1, "box_status": -1820479, "guild_quest_points": 13, "guild": "priest", "standing": "Sapphire", "gxp_pct": 42.020004716981134 }]==],
  [==[{ "guild": "priest", "age_seconds": 3246234, "gxp_pct": 42.024716981132073 }]==],
  [==[{ "guild": "priest", "age_seconds": 3246250, "gxp_pct": 42.029307547169815 }]==],
  [==[{ "guild": "priest", "age_seconds": 3246266, "gxp_pct": 42.03387547169811 }]==],
  [==[{ "guild": "priest", "age_seconds": 3246286, "gxp_pct": 42.036218867924525 }]==],
  [==[{ "guild": "priest", "age_seconds": 3247970, "gxp_pct": 42.400612264150944 }]==],
  [==[{ "guild": "priest", "age_seconds": 3247986, "gxp_pct": 42.405265094339626 }]==],
  [==[{ "guild": "priest", "age_seconds": 3248002, "gxp_pct": 42.40982830188679 }]==]
}
CAP.effects = {
  [==[{ "full": 1, "pages": 3, "guild": "priest", "effects": [ { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Barkskin", "id": "barkskin" }, { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Beneficence", "id": "beneficence" }, { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Blade field", "id": "blade_field" }, { "count": 0, "status": "active", "detail": "Galan", "location": "", "active": 1, "label": "Cold protection", "id": "cold_protection" } ], "page": 1 }]==],
  [==[{ "full": 1, "pages": 3, "guild": "priest", "effects": [ { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Fire protection", "id": "fire_protection" }, { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Injury protection", "id": "injury_protection" }, { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Lightning protection", "id": "lightning_protection" } ], "page": 2 }]==],
  [==[{ "full": 1, "pages": 3, "guild": "priest", "effects": [ { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Tree form", "id": "tree_form" }, { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Magical vestment", "id": "vestment" } ], "page": 3 }]==],
  [==[{ "pages": 3, "page": 1, "effects": [ { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Barkskin", "id": "barkskin" }, { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Beneficence", "id": "beneficence" }, { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Blade field", "id": "blade_field" }, { "count": 0, "status": "active", "detail": "Galan", "location": "", "active": 1, "label": "Cold protection", "id": "cold_protection" } ], "guild": "priest" }]==],
  [==[{ "pages": 3, "page": 2, "effects": [ { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Fire protection", "id": "fire_protection" }, { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Injury protection", "id": "injury_protection" }, { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Lightning protection", "id": "lightning_protection" } ], "guild": "priest" }]==],
  [==[{ "pages": 3, "page": 3, "effects": [ { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Magical vestment", "id": "vestment" } ], "guild": "priest" }]==],
  [==[{ "pages": 3, "page": 3, "effects": [ { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Summoned creature", "id": "summoned_creature" }, { "count": 0, "status": "active", "detail": "", "location": "", "active": 1, "label": "Magical vestment", "id": "vestment" } ], "guild": "priest" }]==]
}
CAP.reagents = {
  [==[{ "full": 1, "pages": 4, "maximum": 4050, "guild": "priest", "page": 1 }]==],
  [==[{ "full": 1, "pages": 4, "guild": "priest", "reagents": [ { "quantity": 4050, "name": "acorn" }, { "quantity": 4047, "name": "bark" }, { "quantity": 4050, "name": "berry" }, { "quantity": 4050, "name": "chalk" }, { "quantity": 4049, "name": "clay" }, { "quantity": 4050, "name": "crushed gems" }, { "quantity": 4049, "name": "dirt" }, { "quantity": 3741, "name": "dung" }, { "quantity": 4029, "name": "feather" }, { "quantity": 4050, "name": "flint" }, { "quantity": 4050, "name": "foxfire" }, { "quantity": 4045, "name": "incense" }, { "quantity": 4050, "name": "iron rod" }, { "quantity": 4050, "name": "lead" } ], "page": 2 }]==],
  [==[{ "full": 1, "pages": 4, "guild": "priest", "reagents": [ { "quantity": 4050, "name": "lodestone" }, { "quantity": 4050, "name": "mercury" }, { "quantity": 4050, "name": "oil" }, { "quantity": 4050, "name": "pebble" }, { "quantity": 4050, "name": "phosphorous" }, { "quantity": 4050, "name": "pine sap" }, { "quantity": 4050, "name": "shamrock" }, { "quantity": 4050, "name": "silver" }, { "quantity": 4050, "name": "silver mirror" }, { "quantity": 4050, "name": "snake scale" }, { "quantity": 4050, "name": "sulphur" }, { "quantity": 4050, "name": "sumac leaf" } ], "page": 3 }]==],
  [==[{ "full": 1, "pages": 4, "guild": "priest", "reagents": [ { "quantity": 4050, "name": "thistledown" }, { "quantity": 4050, "name": "tiny hammer" }, { "quantity": 4048, "name": "twig" }, { "quantity": 4050, "name": "vellum" }, { "quantity": 4049, "name": "vine" }, { "quantity": 4036, "name": "white cloth" } ], "page": 4 }]==],
  [==[{ "pages": 3, "page": 1, "reagents": [ { "quantity": 4050, "name": "acorn" }, { "quantity": 4047, "name": "bark" }, { "quantity": 4050, "name": "berry" }, { "quantity": 4050, "name": "chalk" }, { "quantity": 4049, "name": "clay" }, { "quantity": 4050, "name": "crushed gems" }, { "quantity": 4049, "name": "dirt" }, { "quantity": 3741, "name": "dung" }, { "quantity": 4029, "name": "feather" }, { "quantity": 4050, "name": "flint" }, { "quantity": 4050, "name": "foxfire" }, { "quantity": 4044, "name": "incense" }, { "quantity": 4050, "name": "iron rod" }, { "quantity": 4050, "name": "lead" } ], "guild": "priest" }]==],
  [==[{ "pages": 3, "page": 2, "reagents": [ { "quantity": 4050, "name": "lodestone" }, { "quantity": 4050, "name": "mercury" }, { "quantity": 4050, "name": "oil" }, { "quantity": 4050, "name": "pebble" }, { "quantity": 4050, "name": "phosphorous" }, { "quantity": 4050, "name": "pine sap" }, { "quantity": 4050, "name": "shamrock" }, { "quantity": 4050, "name": "silver" }, { "quantity": 4050, "name": "silver mirror" }, { "quantity": 4050, "name": "snake scale" }, { "quantity": 4050, "name": "sulphur" }, { "quantity": 4050, "name": "sumac leaf" } ], "guild": "priest" }]==],
  [==[{ "pages": 3, "page": 3, "reagents": [ { "quantity": 4050, "name": "thistledown" }, { "quantity": 4050, "name": "tiny hammer" }, { "quantity": 4048, "name": "twig" }, { "quantity": 4050, "name": "vellum" }, { "quantity": 4049, "name": "vine" }, { "quantity": 4036, "name": "white cloth" } ], "guild": "priest" }]==],
  [==[{ "pages": 3, "page": 1, "reagents": [ { "quantity": 4050, "name": "acorn" }, { "quantity": 4047, "name": "bark" }, { "quantity": 4050, "name": "berry" }, { "quantity": 4050, "name": "chalk" }, { "quantity": 4049, "name": "clay" }, { "quantity": 4050, "name": "crushed gems" }, { "quantity": 4049, "name": "dirt" }, { "quantity": 3740, "name": "dung" }, { "quantity": 4029, "name": "feather" }, { "quantity": 4050, "name": "flint" }, { "quantity": 4050, "name": "foxfire" }, { "quantity": 4044, "name": "incense" }, { "quantity": 4050, "name": "iron rod" }, { "quantity": 4050, "name": "lead" } ], "guild": "priest" }]==]
}
CAP.abilities = {
  [==[{ "attack1": [ "acidspray", "Celestial", 55, 75, 0, "", "armageddon", "Celestial", 55, 125, 0, "", "chilltouch", "Combat", 30, 80, 0, "", "earthquake", "Partic", 53, 50, 0, "clay, dirt, pebble", "ffire", "Weather", 3, 50, 0, "foxfire", "firestorm", "Partic", 54, 100, 0, "", "flamestrike", "Combat", 43, 80, 0, "", "hammer", "Combat", 6, 40, 0, "tiny hammer", "lstrike", "Weather", 50, 60, 0, "", "mstone", "Combat", 2, 20, 0, "pebble", "paralyze", "Charcom", 32, 60, 0, "dung, lead, silver", "phold", "Celestial", 55, 75, 0, "iron rod", "smite", "Combat", 17, 35, 0, "", "souls", "Combat" ], "full": 1, "pages": 18, "guild": "priest", "page": 1 }]==],
  [==[{ "attack1": [ 48, 100, 0, "", "sunray", "Weather", 54, 80, 0, "", "twister", "Weather", 53, 80, 0, "", "vtouch", "Mortic", 54, 40, 30, "", "word", "Combat", 10, 50, 0, "" ], "full": 1, "pages": 18, "guild": "priest", "page": 2 }]==],
  [==[{ "full": 1, "pages": 18, "groups": { "staff": 0, "healing": 1, "other": 1, "miscellaneous": 4, "attack": 1, "utility": 4 }, "page": 3, "fields": [ "command", "sphere", "required_level", "sp_cost", "mana_cost", "reagents" ], "guild": "priest" }]==],
  [==[{ "healing1": [ "cblind", "Mortic", 51, 0, 100, "", "cleanse", "Mortic", 19, 50, 0, "", "createbw", "Summoning", 9, 0, 30, "", "cure", "Healing", 1, 0, 0, "", "golife", "Mortic", 9, 0, 15, "pine sap, white cloth", "gomind", "Mortic", 9, 0, 30, "pine sap, white cloth", "goodberry", "Nature", 53, 0, 75, "berry", "hsymbol", "Healing", 14, 0, 30, "mercury, phosphorous", "inspirit", "Healing", 11, 0, 50, "", "invigorate", "Healing", 15, 0, 10, "", "lifeforce", "Healing", 20, 0, 1, "", "massheal", "Healing", 27, 0, 0, "", "radiance", "Healing", 16, 0, 20, "", "regenerate", "Mortic", 22, 0, 50, "" ], "full": 1, "pages": 18, "guild": "priest", "page": 4 }]==],
  [==[{ "healing1": [ "rejuvenate", "Healing", 30, 0, 140, "", "restore", "Healing", 11, 0, 25, "", "resurrect", "Mortic", 30, 0, 140, "", "soulforce", "Healing", 25, 0, 10, "" ], "full": 1, "pages": 18, "guild": "priest", "page": 5 }]==],
  [==[{ "full": 1, "pages": 18, "miscellaneous1": [ "atone", "", 15, 80, 80, "flint, incense", "augury", "Divination", 1, 10, 0, "", "awe", "Celestial", 55, 20, 20, "", "barkskin", "Nature", 8, 50, 0, "bark", "battlelore", "Divination", 50, 25, 0, "", "beneficence", "Charm", 54, 80, 0, "", "blade", "Summoning", 51, 75, 0, "", "bless", "Charm", 50, 100, 0, "", "channel", "", 16, 0, 0, "", "chariot", "Celestial", 55, 150, 0, "chalk", "commune", "Divpro", 32, 100, 100, "", "confess", "Charm", 16, 50, 0, "vellum", "create", "Celestial", 55, 0, 200, "", "curse", "Charm", 51, 150, 0, "dung", "cwind", "Weather", 51, 30, 0, "", "cwindi", "Weather", 7, 2, 0, "" ], "guild": "priest", "page": 6 }]==],
  [==[{ "full": 1, "pages": 18, "miscellaneous1": [ "detect", "Divination", 2, 10, 0, "", "detectmagic", "", 3, 20, 0, "", "detpois", "Divination", 51, 75, 0, "vellum", "devalue", "Summoning", 12, 60, 0, "", "dispel", "", 4, 20, 0, "" ], "guild": "priest", "page": 7 }]==],
  [==[{ "miscellaneous2": [ "divine", "Divination", 53, 25, 0, "", "enchant", "Summoning", 12, 0, 0, "", "entangle", "Nature", 14, 20, 0, "vine", "enthrall", "Charpar", 52, 50, 0, "", "fdeath", "Mortic", 50, 40, 0, "", "ffog", "Divwea", 37, 50, 10, "foxfire", "fireseed", "Nature", 7, 20, 0, "acorn", "flameblade", "Partic", 51, 100, 0, "sumac leaf", "ftouch", "Summoning", 23, 0, 200, "feather", "glight", "Weather", 1, 20, 0, "", "glyph", "Protection", 13, 10, 0, "chalk", "growth", "Nature", 51, 150, 0, "", "guardian", "Protection", 5, 10, 0, "", "haste", "Charm", 14, 50, 0, "", "headstone", "Summoning", 21, 0 ], "full": 1, "pages": 18, "guild": "priest", "page": 8 }]==],
  [==[{ "miscellaneous2": [ 0, "chalk, shamrock", "healall", "", 55, 0, 0, "", "hforest", "Charnat", 32, 100, 0, "", "hunttrack", "hun", 16, 50, 0, "", "implore", "Divination", 20, 15, 0, "", "insight", "Divination", 6, 20, 0, "incense", "invin", "Celestial", 55, 0, 100, "" ], "full": 1, "pages": 18, "guild": "priest", "page": 9 }]==],
  [==[{ "miscellaneous3": [ "know", "Divination", 11, 30, 0, "", "locate", "Divination", 54, 125, 0, "lodestone", "maname", "", 55, 0, 0, "", "mend", "", 10, 0, 0, "", "messenger", "Nature", 5, 10, 0, "", "obscurement", "Weather", 11, 20, 0, "", "pass", "Nature", 15, 10, 0, "flint, oil, twig", "peace", "Charm", 8, 20, 0, "", "piouszeal", "Charm", 16, 100, 0, "", "plague", "Mornat", 52, 40, 0, "dung, snake scale", "planeshift", "Summoning", 54, 200, 0, "chalk, incense", "profire", "Protection", 16, 40, 0, "", "prolight", "Protection", 17, 40, 0, "", "protection", "Protection", 19, 150, 0, "incense" ], "full": 1, "pages": 18, "guild": "priest", "page": 10 }]==],
  [==[{ "miscellaneous3": [ "psummon", "Summoning", 53, 200, 0, "", "raisedead", "Mortic", 18, 70, 0, "", "rcold", "Protection", 51, 120, 0, "", "recite", "Charpar", 37, 50, 0, "", "recognize", "Divination", 10, 0, 100, "", "remcurse", "Charm", 12, 50, 0, "incense", "remfear", "Charm", 22, 50, 0, "" ], "full": 1, "pages": 18, "guild": "priest", "page": 11 }]==],
  [==[{ "full": 1, "pages": 18, "guild": "priest", "miscellaneous4": [ "rempar", "Charm", 53, 60, 0, "", "replenish", "", 10, 0, 0, "", "repulse", "Celestial", 55, 20, 20, "", "retribution", "Protection", 54, 200, 200, "", "reverence", "Celestial", 55, 0, 50, "", "sanctuary", "Protection", 53, 200, 0, "silver mirror", "servant", "Summoning", 10, 50, 0, "", "shillelagh", "Combat", 18, 100, 0, "shamrock, twig", "silence", "Charm", 23, 30, 0, "", "sober", "Healing", 20, 0, 5, "", "succor", "Divsum", 52, 50, 0, "crushed gems, twig", "taproot", "Nature", 54, 50, 0, "clay, dirt, vine", "tempt", "Charheal", 27, 0, 300 ], "page": 12 }]==],
  [==[{ "full": 1, "pages": 18, "guild": "priest", "miscellaneous4": [ "lodestone, silver mirror", "tree", "Nature", 50, 50, 0, "bark, twig", "unmorph", "", 1, 0, 0, "", "vestment", "Protection", 12, 100, 0, "white cloth", "windwalk", "Partic", 50, 80, 0, "flint, oil", "wings", "Partic", 17, 65, 0, "feather", "wthorn", "Summoning", 50, 20, 0, "twig" ], "page": 13 }]==],
  [==[{ "other1": [ "aretrieve", "", 15, 0, 0, "", "astore", "", 15, 0, 0, "", "beseech", "", 15, 0, 0, "", "burn", "inq", 1, 0, 0, "", "hplan", "", 1, 0, 0, "", "hplan2", "", 10, 0, 0, "", "offer", "", 1, 0, 0, "", "paction", "", 1, 0, 0, "" ], "full": 1, "pages": 18, "guild": "priest", "page": 14 }]==],
  [==[{ "full": 1, "pages": 18, "guild": "priest", "utility1": [ "=", "", 10, 0, 0, "", "aname", "", 5, 0, 0, "", "annchist", "", 1, 0, 0, "", "arecast", "", 5, 0, 0, "", "block", "", 1, 0, 0, "", "chant", "", 1, 0, 0, "", "chante", "", 1, 0, 0, "", "chat", "", 1, 0, 0, "", "chatjoin", "", 1, 0, 0, "", "chatlist", "", 1, 0, 0, "", "chatunjoin", "", 1, 0, 0, "", "chatwho", "", 1, 0, 0, "", "contingency", "", 15, 0, 0, "", "creport", "", 1, 0, 0, "", "creset", "", 1, 0, 0, "", "gansi", "", 1, 0, 0, "", "gbug", "", 1, 0, 0, "", "gfinger", "", 1, 0, 0, "", "gpamphlet", "", 10, 0, 0, "", "gquestlist", "", 1, 0, 0, "", "gsave", "", 1, 0, 0, "" ], "page": 15 }]==],
  [==[{ "utility2": [ "gscore", "", 1, 0, 0, "", "gscore2", "", 1, 0, 0, "", "gsoul", "", 5, 0, 0, "", "gsoulblock", "", 1, 0, 0, "", "gtitle", "", 1, 0, 0, "", "gwho", "", 1, 0, 0, "", "gwho2", "", 1, 0, 0, "", "gwho3", "", 1, 0, 0, "", "gwho4", "", 5, 0, 0, "", "hp", "", 1, 0, 0, "", "hp2", "", 1, 0, 0, "", "hpbar", "", 1, 0, 0, "", "hpbar2", "", 1, 0, 0, "", "i", "", 1, 0, 0, "", "i2", "", 1, 0, 0, "", "i3", "", 1, 0, 0, "", "ihide", "", 1, 0, 0, "", "lifesense", "cur", 1, 0, 0, "", "meditate", "", 1, 0, 0, "", "mendcheck", "", 10, 0, 0, "", "mendhog", "", 1, 0, 0, "" ], "full": 1, "pages": 18, "guild": "priest", "page": 16 }]==],
  [==[{ "full": 1, "pages": 18, "utility3": [ "mpread", "STAFF", 1, 0, 0, "", "nomend", "", 10, 0, 0, "", "pbrief", "", 1, 0, 0, "", "pread", "", 1, 0, 0, "", "pstatus", "", 1, 0, 0, "", "pzot", "", 1, 0, 0, "", "pzot2", "", 1, 0, 0, "", "rcost", "", 1, 0, 0, "", "reagents", "", 1, 0, 0, "", "recall", "", 1, 0, 0, "", "recruit", "", 16, 0, 0, "", "recruits", "", 1, 0, 0, "", "rrequired", "", 1, 0, 0, "", "save", "", 1, 0, 0, "", "setmheal", "", 15, 0, 0, "", "setmsg", "", 16, 0, 0, "", "setoffer", "", 1, 0, 0, "", "settitle", "", 1, 0, 0, "", "setword", "", 1, 0, 0, "", "showloc", "", 1, 0, 0, "", "showstats", "", 1, 0, 0, "" ], "guild": "priest", "page": 17 }]==],
  [==[{ "full": 1, "pages": 18, "utility4": [ "snakes", "", 1, 0, 0, "", "sname", "", 7, 0, 0, "", "spells", "", 1, 0, 0, "", "sptitle", "", 30, 0, 0, "", "ssoul", "", 10, 0, 0, "", "summary", "", 1, 0, 0, "", "summary2", "", 1, 0, 0, "" ], "guild": "priest", "page": 18 }]==]
}
CAP.automation = {
  [==[{"paction": {"command": "lifeforce", "hp": 2200, "active": 1}, "full": 1, "hplan": {"command": "acidspray", "mode": "combat", "active": 1}, "guild": "priest", "contingency": {"threshold": 150, "command": "soulforce", "available": 1, "trigger": "sp", "active": 1}, "hplan2": {"available": 1, "active": 0, "mode": "regular", "command_count": 0, "enabled": 1}, "hplan2_commands": []}]==]
}
CAP.info = {
  [==[{"rank": "Alpha&Omega of Galan", "role": "Priest", "major_spheres": ["Celestial", "Charm", "Combat", "Divination", "Healing", "Mortic", "Nature", "Partic", "Protection", "Summoning", "Weather"], "sect": "", "mana_name": "Mana", "piety_name": "Piety", "full": 1, "path": "Divine", "guild": "priest", "deity": "Galan"}]==]
}
CAP.assets = {
  [==[{"full": 1, "guild": "priest", "acolyte": {"type": "powerful", "beseech_max": 3, "mana_max": 120, "mana": 120, "beseech": 3, "recast": 0, "available": 1, "name": "Acolyte", "active": 1}, "servant": {"type": "", "available": 1, "location": "", "name": "", "active": 0}}]==]
}
-- ---- the client, with a clock the test owns ----
local printed, hooks, aliases, state, panel, timers, clock
local real_time = os.time
os.time = function(t) if t then return real_time(t) end return clock end
local function fresh()
  printed, hooks, aliases, state, panel, timers, clock = {}, {}, {}, {}, nil, {}, 1000000
  scrye = {
    id = "3s-priest", api = "1.27",
    print = function(x) printed[#printed + 1] = tostring(x) end,
    json = { decode = decode },
    onGmcp = function(pkg, fn) hooks[pkg] = fn end,
    addAlias = function(a) aliases[#aliases + 1] = a end,
    addPanel = function(p) panel = p end,
    setState = function(k, v) assert(type(v) == "string", k .. " is not text") ; state[k] = v end,
    getState = function(k) return state[k] end,
    after = function(_, fn) timers[#timers + 1] = fn ; return #timers end,
  }
  dofile(PLUGIN)
end
local function fire() while #timers > 0 do table.remove(timers, 1)() end end
local function send(pkg, ...) for _, j in ipairs({ ... }) do hooks[pkg](j) end ; fire() end
local function st(k) return state["plugin.3s-priest." .. k] or "" end
-- the row with this title, as its fields
local function row(key, title)
  for l in st(key):gmatch("[^\n]+") do
    local f = {}
    for x in (l .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = x end
    if f[1] == title then return f end
  end
  return {}
end
local function has(s, x) return s ~= nil and s:find(x, 1, true) ~= nil end
local function count(key) return select(2, (st(key) .. "\n"):gsub("[^\n]+\n", "")) end
local function login()
  fresh()
  send("Guild.State", CAP.state[1], CAP.state[2])
  send("Guild.Progress", CAP.progress[1])
  send("Guild.Info", CAP.info[1])
  send("Guild.Assets", CAP.assets[1])
  send("Guild.Automation", CAP.automation[1])
  send("Guild.Effects", CAP.effects[1], CAP.effects[2], CAP.effects[3])
  send("Guild.Reagents", table.unpack(CAP.reagents, 1, 4))
  send("Guild.Abilities", table.unpack(CAP.abilities))
end

-- 1. nothing yet, and another guild
fresh()
check(has(st("s.note"), "waiting for Guild.State") and has(st("f.note"), "waiting") and has(st("p.note"), "waiting")
  and has(st("r.note"), "waiting") and has(st("e.note"), "waiting"), "every tab waits")
check(#panel.tabs == 5, "five tabs")
do
  local known, unset = { text = 1, entries = 1, meters = 1, section = 1, stats = 1 }, {}
  for _, t in ipairs(panel.tabs) do for _, w in ipairs(t.widgets) do
    check(known[w.type], "a widget the host knows: " .. w.type)
    for _, k in ipairs({ w.bind or false, w.value or false }) do if k and state[k] == nil then unset[#unset + 1] = k end end
  end end
  check(#unset == 0, "every bind is a key the plugin writes: " .. table.concat(unset, ", "))
end
send("Guild.State", '{ "guild": "druid", "full": 1, "mana": 5, "mana_max": 9 }')
check(st("s.bars") == "" and has(st("s.note"), "druid"), "a druid's Guild.State is left alone, and the wait says why")

-- 2. the login
login()
check(#printed == 0, "no tab failed: " .. table.concat(printed, " / "))
check(st("s.note") == "", "no note once the feed is in")
local who = row("s.who", "Alpha&Omega of Galan")
check(who[2] == "Divine path \u{00B7} guild level 79 of 125 \u{00B7} Sapphire", "rank, path, level, standing (" .. st("s.who") .. ")")
check(row("s.bars", "Mana")[4] == "2,486 / 2,550" and row("s.bars", "Mana")[7] == "success", "mana bar")
check(row("s.bars", "Piety")[4] == "1,025 / 1,065", "piety bar: its max is on the second page")
check(row("s.bars", "Next level")[4] == "42.02%", "the way to the next level")
check(row("s.tiles", "Favor")[2] == "Overpowering" and row("s.tiles", "Faith")[2] == "Exemplary" and row("s.tiles", "Morale")[2] == "Strong", "favor, faith, morale")
check(row("s.tiles", "Offered mana")[1] == nil, "no offering: no tile")
check(row("s.flags", "Protection")[3] == "yes" and row("s.flags", "Strayed")[1] == nil, "only the flags that are on")
check(row("s.charges", "Mends")[2] == "14/14" and row("s.charges", "Mends")[4] == "", "14 mends: more than the host draws dots for")
check(row("s.charges", "Beseech")[4] == "3/3" and row("s.charges", "Invincibility")[4] == "2/2", "beseech and invincibility in dots")
check(row("s.clocks", "Mends reset")[4] == "18%" and row("s.clocks", "Cleansing reset")[4] == "28%", "the clocks, no time yet")
check(row("s.powers", "Chariot")[3] == "ready" and row("s.powers", "Heal all")[3] == "locked" and row("s.powers", "Maname")[3] == "locked", "powers")

-- 3. the deltas that followed
for i = 3, 12 do send("Guild.State", CAP.state[i]) end
check(row("s.bars", "Mana")[4] == "2,382 / 2,550" and row("s.bars", "Piety")[4] == "1,019 / 1,065", "deltas merge: the maxima stay")
check(row("s.tiles", "Faith")[2] == "Exemplary" and row("s.tiles", "Favor")[2] == "Overpowering", "what a delta leaves out stays")
check(row("s.clocks", "Mends reset")[4] == "19%", "one step is not a pace")
for i = 13, 24 do send("Guild.State", CAP.state[i]) end
check(row("s.tiles", "Offered mana")[2] == "195", "the offering runs down")
check(st("e.rest"):find("offered_mana") == nil and st("e.rest"):find("mana_base_max") == nil, "known fields are not listed as extras")

-- 4. a clock's pace: 36 s a percent
login()
for i = 1, 4 do clock = clock + 36 ; send("Guild.State", '{ "guild": "priest", "mends": { "current": 13, "reset_pct": ' .. (18 + i) .. ', "max": 14 } }') end
check(row("s.clocks", "Mends reset")[4] == "22%   46m 48s", "78% left at 36 s each (" .. tostring(row("s.clocks", "Mends reset")[4]) .. ")")
check(row("s.charges", "Mends")[2] == "13/14", "a mend used")
send("Guild.State", '{ "guild": "priest", "mends": { "current": 0, "reset_pct": 1, "max": 14 } }')
check(has(row("s.clocks", "Mends reset")[4], "59m 24s"), "after the reset the pace it had is kept (" .. tostring(row("s.clocks", "Mends reset")[4]) .. ")")
check(row("s.charges", "Mends")[3] == "warning", "none left is amber")
for i = 2, 21 do clock = clock + 72 ; send("Guild.State", '{ "guild": "priest", "mends": { "current": 0, "reset_pct": ' .. i .. ', "max": 14 } }') end
check(row("s.clocks", "Mends reset")[4] == "21%   1h 34m", "a new round at half the speed: 79% at 72 s (" .. tostring(row("s.clocks", "Mends reset")[4]) .. ")")

-- 5. the level's pace
login()
clock = clock + 60 ; send("Guild.Progress", '{ "guild": "priest", "gxp_pct": 42.05 }')
check(row("s.tiles", "Level / hour")[1] == nil, "a minute is too short to say")
clock = clock + 840 ; send("Guild.Progress", '{ "guild": "priest", "gxp_pct": 42.220004716981134 }')
check(row("s.tiles", "Level / hour")[2] == "0.80%" and row("s.bars", "Next level")[4] == "42.22%   3d 0h", "0.2% in 15 minutes (" .. st("s.tiles") .. ")")
send("Guild.Progress", '{ "guild": "priest", "gxp_pct": 0.5, "guild_level": 80 }')
check(row("s.tiles", "Level / hour")[1] == nil and has(st("s.who"), "guild level 80"), "a new level starts the pace over")
clock = clock + 900 ; send("Guild.Progress", '{ "guild": "priest", "gxp_pct": 1.0 }')
check(row("s.tiles", "Level / hour")[2] == "2.00%", "...and is measured from there")
check(row("e.guild", "Donated")[3] == "10,233,700" and row("e.guild", "Guild quest points")[3] == "13", "the guild facts")
check(row("e.rest", "box_status")[3] == "-1820479", "a field with no row of its own is under Also sent")

-- 6. effects
login()
check(count("f.list") == 9 and st("f.count") == "9 active", "three pages, nine effects (" .. st("f.count") .. ")")
check(row("f.list", "Cold protection")[2] == "Galan" and row("f.list", "Tree form")[3] == "active", "the detail and the status")
check(st("f.ended") == "", "nothing has ended at login")
send("Guild.Effects", CAP.effects[4])
check(st("f.count") == "9 active", "a page alone changes nothing")
send("Guild.Effects", CAP.effects[5], CAP.effects[6])
check(st("f.count") == "8 active" and row("f.ended", "Tree form")[3] == "ended", "tree form dropped off")
send("Guild.Effects", CAP.effects[4], CAP.effects[5], CAP.effects[7])
check(row("f.list", "Summoned creature")[3] == "active" and count("f.ended") == 1, "a summoned creature came")
send("Guild.Effects", CAP.effects[4], CAP.effects[5], CAP.effects[3])
check(row("f.ended", "Tree form")[1] == nil and row("f.ended", "Summoned creature")[1] ~= nil, "what comes back leaves Ended")
send("Guild.Effects", CAP.effects[4], CAP.effects[6])
check(count("f.list") == 9, "a set with a page missing is not taken for the list")
send("Guild.Effects", '{ "guild": "priest", "effects": [ ] }')
check(st("f.count") == "0 active" and count("f.ended") == 8, "SYNTHETIC: all gone, the last eight kept")
check(row("f.assets", "Acolyte")[2] == "powerful" and row("f.assets", "Acolyte")[3] == "here" and row("f.assets", "Servant")[3] == "not summoned", "the helpers")
check(row("f.assetbars", "Acolyte mana")[4] == "120 / 120" and row("f.assettiles", "Acolyte beseech")[4] == "3/3", "the acolyte's mana and beseeches")
send("Guild.Assets", '{ "guild": "priest", "acolyte": { "mana": 40 } }')
check(row("f.assetbars", "Acolyte mana")[4] == "40 / 120", "SYNTHETIC: a block is merged field by field")

-- 7. spells: cut up after the pages are joined
login()
check(has(st("p.list"), "# Attack \u{00B7} 18") and has(st("p.list"), "# Healing \u{00B7} 18"), "groups with their counts (" .. st("p.count") .. ")")
check(row("p.list", "souls")[2] == "Combat" and row("p.list", "souls")[3] == "100 sp", "souls is split over two pages (" .. tostring(row("p.list", "souls")[3]) .. ")")
check(row("p.list", "headstone")[2] == "Summoning \u{00B7} chalk, shamrock", "so is headstone")
check(row("p.list", "tempt")[3] == "300 mana" and has(row("p.list", "tempt")[2], "silver mirror"), "and tempt")
check(row("p.list", "vtouch")[3] == "40 sp + 30 mana" and row("p.list", "cure")[3] == "", "both costs, and none")
check(row("p.list", "gwho")[1] == nil and has(st("p.count"), "other commands"), "everyday commands are counted, not listed")
check(row("p.list", "curse")[5] == "", "dung in stock")
send("Guild.Reagents", '{ "guild": "priest", "reagents": [ { "quantity": 0, "name": "dung" }, { "quantity": 900, "name": "clay" } ] }')
check(row("p.list", "curse")[5] == "error" and has(row("p.list", "curse")[2], "out of dung"), "SYNTHETIC: out of dung")
check(row("p.list", "earthquake")[5] == "", "a reagent the stock does not list is not called missing")
send("Guild.Progress", '{ "guild": "priest", "guild_level": 20 }')
check(has(row("p.list", "acidspray")[2], "level 55") and row("p.list", "acidspray")[5] == "dim", "SYNTHETIC: a spell above the guild level")

-- 8. reagents
login()
check(st("r.count") == "32 kinds \u{00B7} room for 4,050 each", "the stock (" .. st("r.count") .. ")")
check(has(st("r.low"):match("^[^\n]+"), "dung\t3741\t4050") and count("r.low") == 6, "the lowest first, six of them")
check(row("r.all", "dung")[2] == "3,741" and row("r.all", "white cloth")[2] == "4,036", "every kind")
send("Guild.Reagents", CAP.reagents[8], CAP.reagents[6], CAP.reagents[7])
check(row("r.all", "dung")[2] == "3,740" and has(st("r.count"), "4,050") and has(st("r.count"), "32"), "a new list keeps the maximum")
send("Guild.Reagents", '{ "guild": "priest", "reagents": [ { "quantity": 0, "name": "dung" }, { "quantity": 900, "name": "clay" } ] }')
check(row("r.all", "dung")[3] == "error" and row("r.all", "clay")[3] == "warning", "SYNTHETIC: out, and low")

-- 9. setup
login()
check(row("e.auto", "paction")[2] == "lifeforce \u{00B7} at 2,200 hp" and row("e.auto", "paction")[3] == "active", "paction")
check(row("e.auto", "hplan")[2] == "acidspray \u{00B7} combat" and row("e.auto", "contingency")[2] == "soulforce \u{00B7} at 150 sp", "hplan and contingency")
check(row("e.auto", "hplan2")[3] == "off" and has(row("e.auto", "hplan2")[2], "0 commands"), "hplan2 is off")
check(row("e.guild", "Major spheres")[3] == "11" and has(st("e.guild"), "| @{dim}Celestial, Charm") and has(st("e.guild"), "Weather") and row("e.guild", "Deity")[3] == "Galan" and row("e.guild", "Guild age")[3] == "37d 13h", "the guild facts (" .. st("e.guild") .. ")")

-- 10. the alias, and leaving the guild
aliases[1].run()
check(aliases[1].pattern == "^prhud$" and has(printed[#printed], "Mana 2,486/2,550") and has(printed[#printed], "Level 79 42.02%"), "prhud (" .. tostring(printed[#printed]) .. ")")
send("Guild.State", '{ "guild": "warder", "mana": 1 }')
check(has(st("s.note"), "now in the warder guild") and row("s.bars", "Mana")[4] == "2,486 / 2,550", "after a gswap the priest figures stay, with a note")

print(string.format("priest_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
