
  -- ---- the Farmer's own part ----
  -- Rooms come from Map 3K (map.room), never straight from the feed: MIP names no area, and
  -- the area - the fence a patrol stays inside - is something only the map knows.
  k3.no_rooms = true
  local function say(s) host.print("[farmk] " .. s) end
  local rooms, mapped, asked = 0, false, false
  host.on("map.room", function() mapped = true end)
  host.onGmcp("Mip.Room", function()
    -- HAA is off after the client's handshake. A room has just been named, so the handshake
    -- is done: turn it on, once per login.
    if not asked then asked = true ; host.send("3klient HAA on") end
    rooms = rooms + 1
    if rooms == 3 and not mapped then
      say("Map 3K is not telling me where we are - the Farmer needs it: turn on Map 3K in the plugin manager")
    end
  end)
  host.onConnect(function() asked = false ; rooms = 0 end)
  -- a second login on the same connection sends the handshake again
  host.onCommand(function(cmd) if tostring(cmd):lower():match("^3klient haa off") then asked = false end end)
  k3.on_bare = function()
    say("eight rooms and nothing has said what is in them, so nothing will be fought.")
    say("  The MUD has sent no HAA frames. The =M= and =P= display markers work instead, if you turn them on.")
  end
