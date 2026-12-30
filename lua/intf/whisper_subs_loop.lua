-- Background loop for Whisper Subtitles, loaded by VLC as an extra interface.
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

local function new_session()
  session = session + 1
  cues, message = {}, nil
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
    "language=" .. (settings.language or "auto"), "lookahead=" .. (settings.lookahead or "5"),
    "end=1", "" }, "\n"))
  f:close()
end

-- cues.txt lines: C <session> <start ms> <end ms> <text> | M <session> <text>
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

local function step()
  tick = tick + 1
  if tick % 5 == 0 then
    local old = settings
    settings = read_settings()
    for _, k in ipairs({ "model", "task", "language", "enabled" }) do
      if old[k] ~= settings[k] then new_session() end
    end
    -- The settings panel wants a model deleted, which is the helper's job.
    if read_all("delete.txt") then watch_helper() end
  end
  local input = vlc.object.input()
  local item = input and vlc.input.item()
  if settings.enabled ~= "1" or not item then
    draw(nil)
    session_key = nil
    return
  end
  local t = vlc.var.get(input, "time") / 1000000
  local key = item:uri() .. "#" .. audio_index(input)
  -- Seeking back within captions we already have needs no new session.
  local jumped = last_time and (t > last_time + 3 or (t < last_time - 0.5 and not (cues[1] and t >= cues[1][1])))
  if key ~= session_key or jumped then
    session_key = key
    new_session()
  end
  last_time = t
  write_state(item:uri(), t, input)
  watch_helper()
  read_cues()
  local text
  for i = #cues, 1, -1 do
    if t >= cues[i][1] and t < cues[i][2] then text = cues[i][3]; break end
  end
  draw(text or message)
end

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
