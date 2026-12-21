-- Harness for the "drawn page" snippet the guild plugins share (21 Dec 2026).
--
-- Thirteen plugins carry the same block of Lua between "-- ---- the drawn page" and the end of
-- rich_dress(): it files every line a page builder writes a second time, as a row for the
-- drawn widgets of plugin API 1.26. A plugin is one file, so the block is copied, and a copy
-- can drift. This harness (1) holds the copies to each other, line for line, and (2) tests
-- the block itself, loaded on its own - so what passes here passes in every plugin that
-- carries it. What each plugin's own pages come out as is in that plugin's harness.
--
--   lua5.4 drawnpage_test.lua      (from anywhere; tests/plugins/run.sh runs them all, as CI does)

local HERE = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or "./"
local PLUGINS = HERE .. "../../src/Scrye.App/plugins/"
local CARRIERS = { "3s-changeling", "3s-cyborg", "3s-bladesinger", "3s-juggernaut", "3s-elemental",
                   "3s-gentech", "3s-mage", "3s-corpses", "3s-shaman", "3s-balatro", "3s-viking-kingdom",
                   "3s-viking-status-gmcp", "3s-viking-world" }

local pass, fail = 0, 0
local function check(ok, what) if ok then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. what) end end

-- the block, as a list of lines
local function block(id)
  local f = assert(io.open(PLUGINS .. id .. "/main.lua", "rb"))
  local src = f:read("a"):gsub("\r\n", "\n") ; f:close()
  local a = src:find("\n%-%- %-+ the drawn page\n")
  local b0 = a and src:find("\nlocal function rich_dress%(spec%)\n", a)
  local b = b0 and select(2, src:find("\nend\n", b0))
  if not (a and b) then return nil end
  local out = {}
  for l in src:sub(a + 1, b):gmatch("([^\n]*)\n") do out[#out + 1] = l end
  return out
end
-- ...and what of it must be the same everywhere: the code. Comments may say "flush()" in
-- one plugin and "draw()" in another; the label column differs; and a plugin whose bar
-- helper stands above the block declares meter_next there instead.
local function code(lines)
  local out = {}
  for _, l in ipairs(lines) do
    if not l:find("^%s*%-%-") then
      l = l:gsub("^local LABEL_W = %d+$", "local LABEL_W = ?"):gsub("^local page, meter_next$", "local page")
      out[#out + 1] = l
    end
  end
  return table.concat(out, "\n")
end

local first
for _, id in ipairs(CARRIERS) do
  local lines = block(id)
  check(lines ~= nil and #lines > 60, id .. " carries the drawn-page block")
  if lines then
    first = first or code(lines)
    check(code(lines) == first, id .. ": its copy of the block is the same code as " .. CARRIERS[1] .. "'s")
  end
end

-- ---- the block on its own ----
local state, API
local function load_block(api, width)
  state, API = {}, api
  local lines = block(CARRIERS[1])
  local src = table.concat(lines, "\n"):gsub("local LABEL_W = %d+", "local LABEL_W = " .. (width or 13))
  local chunk = [[
    local scrye, P = ...
    local function esc(s) return (tostring(s or ""):gsub("@", "@@")) end
    local meter_next
  ]] .. src .. [[

    return { RICH = RICH, mkadd = mkadd, publish = rich_publish, head = rich_head, dress = rich_dress, rrow = rrow,
             open = function() page = { rows = {}, meters = {} } end, close = function() page = nil end,
             meter = function(m) meter_next = m end, rows = function() return page.rows end,
             meters = function() return page.meters end }
  ]]
  local fn = assert(load(chunk, "=drawn-page"))
  return fn({ api = api, setState = function(k, v) state[k] = v end }, "plugin.x.")
end

-- 1. the version gate
check(load_block(nil).RICH == false, "no scrye.api: not drawn")
check(load_block("1.25").RICH == false, "1.25: not drawn")
check(load_block("1.26").RICH == true, "1.26: drawn")
check(load_block("1.30").RICH == true and load_block("2.0").RICH == true, "later versions: drawn")

-- 2. the text page is what it always was, drawn or not
local B = load_block("1.26")
local L = {}
local add = B.mkadd(L)
add("-- Power --") ; add("Power        12") ; add("")
check(L[1] == "@{accent,bold}-- Power --@{}" and L[2] == "Power        12" and L[3] == "" and #L == 3,
      "with no page open add() only writes the text, headings in the accent")

-- 3. lines as rows
local function filed(fn)
  B.open() ; local out = {} ; fn(B.mkadd(out)) ; local r, m = B.rows(), B.meters() ; B.close()
  return r, m, out
end
local r, m = filed(function(add)
  add("-- Power --")
  add("Power        4,912")
  add("")
  add("  per round  12")
  add("Weapon array 6")
  add("Reserve      7,600@{dim}   stored@{}")
  add("free text that is not a label and a value")
  add("@{dim}a dim note@{}")
  add("lower case   value")
  add("Mob  name    value")
  add("    indented continuation")
  add("A knight                 149  12,236")
  add("Label        ")
  add("-- Slots -- 3 used, 2 free --")
  add("Tab\there     x\ty")
  add("Freeformtextwithout a gap where the column ends")
  add("Mail a@@b    value")
end)
check(r[1] == "# Power", "a line between dashes is a group heading (" .. tostring(r[1]) .. ")")
check(r[2] == "Power\t4,912", "label column, then the value: a row")
check(r[3] == "> per round\t12", "an empty line is nothing; two leading spaces make a sub-row (" .. tostring(r[3]) .. ")")
check(r[4] == "Weapon array\t6", "a label that fills its column to the last space is still a row")
check(r[5] == "Reserve\t7,600@{dim}   stored@{}", "markup in the value comes through")
check(r[6] == "| free text that is not a label and a value", "no space where the label column ends: a line of text")
check(r[7] == "| @{dim}a dim note@{}", "a line that opens with markup is a line of text")
check(r[8] == "| lower case   value", "a label starts with a capital - a lower-case start is text")
check(r[9] == "| Mob  name    value", "two spaces inside the label column: columns of a table, so text")
check(r[10] == "|     indented continuation", "four leading spaces are a continuation, not a sub-row")
check(r[11] == "A knight\t149  12,236", "(a table row whose first column is short does read as a row: such tables pass their rows by hand)")
check(r[12] == "| Label        ", "a label with nothing after it is text")
check(r[13] == "# Slots \u{00B7} 3 used, 2 free", "dashes inside a heading become a dot (" .. tostring(r[13]) .. ")")
check(r[14] == "Tab here\tx y", "a tab in the text cannot split a row into more fields (" .. tostring(r[14]) .. ")")
check(r[15] == "| Freeformtextwithout a gap where the column ends", "a capital start is not enough: the label column must end in a space")
check(r[16] == "| Mail a@@b    value", "markup or an @ inside the label column: text, not a row (" .. tostring(r[16]) .. ")")
check(#r == 16 and #m == 0, "nothing else was filed (" .. #r .. ")")

-- 4. meters
r, m = filed(function(add)
  B.meter({ 4825, 4912, "success" }) ; add("Power        4,825/4,912  @{success}98%@{}")
  add("Reserve      7,600")                                   -- the meter was for the line before only
  B.meter({ 84.05, 100, "warning" }) ; add("Suit         gnome  level 63  @{warning}########@{}@{dim}..@{} 84.05%")
  B.meter({ 5100, 5100, "#4A1F7A", "#D9B8FF" }) ; add("Nekra        @{#4A1F7A}\u{2588}@{}@{#D9B8FF}\u{2588}@{}@{dim}\u{2591}\u{2591}@{}  @{success}5,100@{} / 5,100")
  B.meter({ 1, 2, "error" }) ; add("  sub row    1/2")
  B.meter({ 1, 2, "error" }) ; add("not a label line")
  add("Clean        1")
  B.meter({ 3, 4, "error" }) ; add("Byhand       x", "by\thand")
  add("After        2")
end)
check(m[1] == "Power\t4825\t4912\t4,825/4,912  98%\tsuccess\t", "a ratio line is a meter: value, max, its text as the caption, its colour (" .. tostring(m[1]) .. ")")
check(r[1] == "Reserve\t7,600", "the numbers are for one line: the next is a row again")
check(m[2] == "Suit\t84.05\t100\tgnome  level 63  84.05%\twarning\t", "the ten cells of a text bar are not in the caption (" .. tostring(m[2]) .. ")")
check(m[3] == "Nekra\t5100\t5100\t5,100 / 5,100\t#4A1F7A\t#D9B8FF", "nor are block cells; two colours are a gradient (" .. tostring(m[3]) .. ")")
check(r[2] == "> sub row\t1/2" and r[3] == "| not a label line" and #m == 3, "a sub-row or a text line never becomes a meter")
check(r[4] == "Clean\t1", "...and their numbers do not leak onto the next line")
check(r[5] == "by\thand" and r[6] == "After\t2" and #r == 6 and #m == 3, "a row passed by hand is taken as given, and drops the numbers too")

-- 5. rows by hand
r = filed(function(add)
  add("-- Table --")
  add("@{dim}name   n@{}", false)
  add("A knight                 149", B.rrow("A knight", "149 rounds", "12", "error"))
  add("x", B.rrow("t\tx", "n\nn"))
end)
check(r[1] == "# Table" and r[2] == "A knight\t149 rounds\t12\terror" and #r == 3, "false leaves a line out; a row by hand is title, note, badge, colour")
check(r[3] == "t x\tn n\t\t", "rrow flattens tabs and newlines in a field (" .. tostring(r[3]) .. ")")

-- 6. publishing a section
B.open()
do
  local add = B.mkadd({})
  add("-- Pools --") ; B.meter({ 1, 2, "error" }) ; add("Umbra        1/2")
  add("-- Workings --") ; add("Gem          90%")
  add("-- Empty --")
  add("-- Last --") ; add("@{dim}note@{}")
  add("-- Trailing --")
end
B.publish("status") ; B.close()
check(state["plugin.x.r.status"] == "# Workings\nGem\t90%\n# Last\n| @{dim}note@{}",
      "a heading with nothing left under it is not published (" .. tostring(state["plugin.x.r.status"]):gsub("\n", " // ") .. ")")
check(state["plugin.x.m.status"] == "Umbra\t1\t2\t1/2\terror\t", "the meters go under m.<section>")

-- 7. the summary as a heading
B.head("slime   Proto 50%   Stam 9%   ADRENALIZE")
check(state["plugin.x.r.head"] == "slime\tProto 50% \u{00B7} Stam 9% \u{00B7} ADRENALIZE", "the first part is the title, the rest the line under it")
B.head("waiting for the feed")
check(state["plugin.x.r.head"] == "waiting for the feed\t", "one part: a title alone")
B.head("a@b   c\td")
check(state["plugin.x.r.head"] == "a@@b\tc d", "the summary is plain text: an @ is doubled, a tab flattened (" .. tostring(state["plugin.x.r.head"]) .. ")")
B.head(nil)
check(state["plugin.x.r.head"] == "\t", "no summary: an empty heading, no error")

-- 8. the panel
local function spec()
  return { title = "X", tabs = {
    { title = "Status", widgets = {
      { type = "value", text = "", bind = "plugin.x.summary", color = "info" },
      { type = "gauge", text = "Umbra", value = "plugin.x.umbra", max = "plugin.x.umbra_max" },
      { type = "text", bind = "plugin.x.status" },
      { type = "buttonrow", buttons = {} },
    } },
    { title = "Energy", widgets = {
      { type = "label", bind = "plugin.x.energy_head", color = "info" },
      { type = "text", bind = "plugin.x.energy_tab" },
      { type = "label", text = "a fixed hint", color = "dim" },
      { type = "value", text = "On: ", bind = "plugin.x.onoff" },
      { type = "text", bind = "char.other" },
    } },
  } }
end
local d = B.dress(spec())
local s1, s2 = d.tabs[1].widgets, d.tabs[2].widgets
check(#s1 == 4 and s1[1].type == "entries" and s1[1].bind == "plugin.x.r.head" and s1[1].style == nil, "the summary value becomes the heading")
check(s1[2].type == "meters" and s1[2].bind == "plugin.x.m.status" and s1[3].type == "entries" and s1[3].bind == "plugin.x.r.status"
      and s1[3].style == "compact", "a text page becomes its meters over its striped list; the gauge is gone")
check(s1[4].type == "buttonrow", "buttons stay")
check(s2[1].type == "section" and s2[1].text == "Energy" and s2[1].bind == "plugin.x.energy_head", "a bound label becomes the tab's heading with the label as its note")
check(s2[2].bind == "plugin.x.m.energy" and s2[3].bind == "plugin.x.r.energy", "a page bound to <section>_tab draws <section>")
check(s2[4].type == "label" and s2[4].text == "a fixed hint" and s2[5].type == "value" and s2[5].bind == "plugin.x.onoff",
      "a fixed label and any other value are left alone")
check(s2[6].type == "text" and s2[6].bind == "char.other" and #s2 == 6, "a text widget bound outside the plugin's own state is left alone")
local old = load_block("1.25").dress(spec())
check(#old.tabs[1].widgets == 4 and old.tabs[1].widgets[1].type == "value" and old.tabs[1].widgets[3].type == "text",
      "on an older host the panel is handed back untouched")

print(string.format("drawnpage_test: %d passed, %d failed", pass, fail))
if fail > 0 then os.exit(1) end
