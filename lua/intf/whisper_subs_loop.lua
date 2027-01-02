-- Background loop for SubAhead, loaded by VLC as an extra interface.
-- Tells helper.py where playback is (state.txt) and draws the lines it
-- appends to cues.txt. Extensions have no timer, hence a separate script.

local DIR = vlc.config.userdatadir() .. "/whisper_subs/"
local WINDOWS = package.config:sub(1, 1) == "\\"
local TICK = 200000            -- microseconds
local RESPAWN_TICKS = 100      -- wait 20 s before starting the helper again
local open = (vlc.io and vlc.io.open) or io.open

local function read_all(name)
  local f = open(DIR .. name, "r")
  if not f then return nil end
  local text = f:read("*a")
  f:close()
  return text
end

local function read_settings()
  local s = {}
  for k, v in (read_all("settings.txt") or ""):gmatch("([%w_]+)=([^\r\n]*)") do s[k] = v end
  return s
end

local function spawn_helper()
  -- One argument per line, written by the installer.
  local args = {}
  for arg in (read_all("command.txt") or ""):gmatch("[^\r\n]+") do args[#args + 1] = arg end
  if #args == 0 then
    vlc.msg.err("whisper_subs: command.txt is missing, run the installer again")
    return
  end
  if WINDOWS then
    os.execute('start "" /b "' .. table.concat(args, '" "') .. '"')
  else
    local function q(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
    local quoted = {}
    for i, arg in ipairs(args) do quoted[i] = q(arg) end
    -- VLC's own library paths must not leak into Python (macOS, AppImage).
    os.execute("env -u LD_LIBRARY_PATH -u DYLD_LIBRARY_PATH -u PYTHONHOME "
      .. table.concat(quoted, " ") .. " >/dev/null 2>&1 &")
  end
end

-- Position of the selected audio track among the file's audio tracks.
local function audio_index(input)
  local ok, current = pcall(vlc.var.get, input, "audio-es")
  local ok2, ids = pcall(vlc.var.get_list, input, "audio-es")
  if not (ok and ok2 and type(ids) == "table") then return 0 end
  local n = 0
  for _, id in ipairs(ids) do
    if id == current and id ~= -1 then return n end
    if id ~= -1 then n = n + 1 end
  end
  return 0
end

local function wrap(text, width)
  local lines, line = {}, ""
  for word in text:gmatch("%S+") do
    if line ~= "" and #line + #word + 1 > width then
      lines[#lines + 1] = line
      line = word
    else
      line = line == "" and word or line .. " " .. word
    end
  end
  lines[#lines + 1] = line
  return table.concat(lines, "\n")
end

local settings, tick, beat = read_settings(), 0, 0
local session, session_key, last_time = os.time(), nil, nil
local cues, offset, tail = {}, 0, ""
local message, helper_beat, helper_seen = nil, nil, -RESPAWN_TICKS
local shown, shown_until, channel = nil, 0, nil
local session_start = 0        -- the captions of a session run on from here...
local gaps, ready = false, false -- ...unless the helper fell behind; first ones done?
local hint = nil
local hold = nil               -- "wanted", or the tick at which we paused the video
local HOLD_TICKS = 100         -- never keep a video waiting longer than 20 s

local function new_session(t)
  session = session + 1
  cues, message, gaps, ready = {}, nil, false, false
  session_start = t or 0
end

local function write_state(uri, t, input)
  beat = beat + 1
  local f = open(DIR .. "state.txt", "w")
  if not f then return end
  f:write(table.concat({
    "beat=" .. beat, "session=" .. session, "uri=" .. uri,
    "time=" .. string.format("%.3f", t):gsub(",", "."),
    "audio=" .. audio_index(input),
    "model=" .. (settings.model or "small"), "task=" .. (settings.task or "translate"),
    "language=" .. (settings.language or "auto"), "lookahead=" .. (settings.lookahead or "10"),
    "end=1", "" }, "\n"))
  f:close()
end

-- cues.txt lines: C <session> <start ms> <end ms> <text> | M <session> <text>
-- | B <session> <start ms> (where its captions begin) | R <session> (first ones
-- done) | S <session> (skipped a part) | H <session> <text to show once>
local function read_cues()
  local f = open(DIR .. "cues.txt", "r")
  if not f then return end
  local size = f:seek("end")
  if size < offset then offset, tail = 0, "" end
  if size > offset then
    f:seek("set", offset)
    local data = f:read("*a") or ""
    offset = offset + #data
    data = tail .. data
    local done = 1
    for line, stop in data:gmatch("([^\n]*)\n()") do
      done = stop
      local sid, a, b, text = line:match("^C\t(%d+)\t(%d+)\t(%d+)\t(.*)")
      if sid and tonumber(sid) == session then
        cues[#cues + 1] = { a / 1000, b / 1000, wrap(text, 48) }
      end
      sid, text = line:match("^M\t(%d+)\t(.*)")
      if sid and tonumber(sid) == session then message = text ~= "" and text or nil end
      sid, text = line:match("^H\t(%d+)\t(.*)")
      if sid and tonumber(sid) == session then hint = text end
      sid, a = line:match("^B\t(%d+)\t(%d+)")
      if sid and tonumber(sid) == session then session_start = a / 1000 end
      local kind
      kind, sid = line:match("^([RS])\t(%d+)")
      if sid and tonumber(sid) == session then
        if kind == "R" then ready = true else gaps = true end
      end
    end
    tail = data:sub(done)
  end
  f:close()
end

local function watch_helper()
  local seen = read_all("alive.txt")
  if seen and seen ~= helper_beat then
    -- A file left over from an earlier run is not a sign of life.
    if helper_beat then helper_seen = tick end
    helper_beat = seen
  end
  if tick - helper_seen >= RESPAWN_TICKS then
    helper_seen = tick
    spawn_helper()
  end
end

local function draw(text)
  local vout = vlc.object.vout()
  if not vout then shown, channel = nil, nil; return end
  if not channel then channel = vlc.osd.channel_register() end
  if text == shown and (not text or tick < shown_until) then return end
  if shown then vlc.osd.channel_clear(channel) end
  shown = text
  if text then
    -- Lives a little longer than its refresh so it never blinks out.
    vlc.osd.message(text, channel, "bottom", 6000000)
    shown_until = tick + 25
  end
end

-- At the top, and only once. It waits for a picture to be drawn on.
local function draw_hint()
  if not hint or not vlc.object.vout() then return end
  vlc.osd.message(wrap(hint, 60), vlc.osd.channel_register(), "top", 9000000)
  hint = nil
end

-- Pauses a video that just started until its first captions are ready, so that
-- the opening lines are not missed.
local function wait_for_captions(input, t)
  if hold == "wanted" then
    if ready or t > 2 or settings.wait == "0" then
      hold = nil
    elseif vlc.object.vout() and vlc.playlist.status() == "playing" and vlc.var.get(input, "can-pause") then
      vlc.playlist.pause()
      hold = tick
    end
  elseif hold then
    local paused = vlc.playlist.status() == "paused"
    -- A download can take minutes, and an error does not go away by waiting.
    local busy = not message or message:find("^Loading") or message:find("^Preparing")
    if ready or not busy or tick - hold > HOLD_TICKS then
      if paused then vlc.playlist.play() end
      hold = nil
    elseif not paused and tick - hold > 5 then
      hold = nil  -- the viewer pressed play
    end
  end
end

-- VLC writes the file's name over the first captions. Hidden for this run of
-- VLC only, while captions are on; the viewer's preferences are not touched.
-- A video window that is already open keeps the choice it was opened with.
local title
local function show_title(on)
  if title == on then return end
  local playlist = vlc.object.playlist()
  if title == nil then vlc.var.create(playlist, "video-title-show", on)
  else vlc.var.set(playlist, "video-title-show", on) end
  title = on
end

-- Y turns the captions on and off. VLC keeps the last key pressed, which we clear to
-- notice the next one. On a Mac it only does so for keys that have a task, hence one
-- that does nothing without a 10th bookmark, until VLC closes.
local KEY, held = string.byte("y"), -10
if vlc.config.homedir():match("^/Users/") then
  pcall(function()
    if (vlc.config.get("key-play-bookmark10") or "") == "" then vlc.config.set("key-play-bookmark10", "y") end
  end)
end

local function pressed()
  local ok, key = pcall(vlc.var.get, vlc.object.libvlc(), "key-pressed")
  if not ok or key ~= KEY then return false end
  vlc.var.set(vlc.object.libvlc(), "key-pressed", 0)
  local fresh = tick - held > 4  -- rather than held down
  held = tick
  return fresh
end

local function switch()
  local text = read_all("settings.txt")
  local f = text and open(DIR .. "settings.txt", "w")
  if not f then return end
  local on = settings.enabled ~= "1"
  f:write((text:gsub("enabled=%d", "enabled=" .. (on and "1" or "0"), 1)))
  f:close()
  settings.enabled = on and "1" or "0"
  new_session(last_time)
  if vlc.object.vout() then
    vlc.osd.message(on and "Live subtitles on" or "Live subtitles off", vlc.osd.channel_register(), "top", 2000000)
  end
end

local function step()
  tick = tick + 1
  if pressed() and vlc.object.input() then switch() end
  if settings.enabled == "1" then show_title(false)
  elseif title ~= nil then show_title(vlc.config.get("video-title-show") and true or false) end
  if tick % 5 == 0 then
    local old = settings
    settings = read_settings()
    for _, k in ipairs({ "model", "task", "language", "enabled" }) do
      if old[k] ~= settings[k] then new_session(last_time) end
    end
    -- The settings panel wants a model deleted, which is the helper's job.
    if read_all("delete.txt") then watch_helper() end
  end
  local input = vlc.object.input()
  local item = input and vlc.input.item()
  if settings.enabled ~= "1" or not item then
    draw(nil)
    if type(hold) == "number" and item and vlc.playlist.status() == "paused" then vlc.playlist.play() end
    hold = nil
    if item then session_key = nil end  -- turned off, rather than between two plays
    return
  end
  local t = vlc.var.get(input, "time") / 1000000
  local key = item:uri() .. "#" .. audio_index(input)
  local back = last_time and t < last_time - 0.5
  if key ~= session_key or back then
    -- The video output may be a new one, which knows nothing of what we drew.
    if shown and channel then pcall(vlc.osd.channel_clear, channel) end
    shown, channel = nil, nil
  end
  if key ~= session_key then
    session_key = key
    new_session(t)
    hold = "wanted"
  -- Going back, or playing again, within captions we already have needs no new session.
  elseif (last_time and t > last_time + 3) or (back and (gaps or t < session_start)) then
    new_session(t)
    if t < 1 then hold = "wanted" end
  end
  last_time = t
  write_state(item:uri(), t, input)
  watch_helper()
  read_cues()
  wait_for_captions(input, t)
  draw_hint()
  local text
  for i = #cues, 1, -1 do
    if t >= cues[i][1] and t < cues[i][2] then text = cues[i][3]; break end
  end
  draw(text or message or (hold and hold ~= "wanted" and "Preparing subtitles..." or nil))
end

-- Left by the VLC before this one, see the end.
if (read_all("state.txt") or ""):find("^closed") then open(DIR .. "state.txt", "w"):close() end

while not (vlc.misc.should_die and vlc.misc.should_die()) do
  local ok, err = pcall(step)
  if not ok then vlc.msg.warn("whisper_subs: " .. tostring(err)) end
  -- VLC interrupts the wait when it quits.
  local waited, why = pcall(vlc.misc.mwait, vlc.misc.mdate() + TICK)
  if not waited then
    vlc.msg.dbg("whisper_subs loop ended (" .. tostring(why) .. ")")
    break
  end
end

-- VLC is closing, so that the helper can free the memory right away.
local f = open(DIR .. "state.txt", "w")
if f then
  f:write("closed=1\n")
  f:close()
end
