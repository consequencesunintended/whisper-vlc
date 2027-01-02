-- SubAhead: settings panel (View > SubAhead).
-- The work is done by lua/intf/whisper_subs_loop.lua and helper.py; this
-- panel only edits the settings file they share.

local MODELS = { "tiny", "base", "small", "medium", "large-v3" }
local TASKS = { "translate", "transcribe" }
local dlg, status, model_dd, task_dd, lang_in, ahead_in, wait_box, files_dd
local files, confirmed  -- downloaded models; the one whose deletion was asked once
local gone = {}         -- models deleted since the panel opened
local files_row         -- where that list is

-- Not a top-level constant: `vlc` does not exist while VLC scans this file.
local function open(name, mode)
  return ((vlc.io and vlc.io.open) or io.open)(name, mode)
end

function descriptor()
  return {
    title = "SubAhead",
    version = "1.0",
    shortdesc = "SubAhead",
    description = "Live translated subtitles, generated locally with Whisper.",
    capabilities = {},
  }
end

local function path(name)
  return vlc.config.userdatadir() .. "/whisper_subs/" .. (name or "settings.txt")
end

-- speed.txt, where the helper notes what suits this computer, looks the same.
local function load_settings(name)
  local s = { enabled = "0", model = "small", task = "translate", language = "auto", lookahead = "10", wait = "1" }
  local f = open(path(name), "r")
  if f then
    for k, v in (f:read("*a") or ""):gmatch("([%w_]+)=([^\r\n]*)") do s[k] = v end
    f:close()
  end
  return s
end

local function save(enabled)
  local lang = lang_in:get_text():lower():gsub("[^%a]", "")
  local ahead = tonumber(ahead_in:get_text()) or 10
  ahead = math.max(3, math.min(60, math.floor(ahead)))
  local f = open(path(), "w")
  if not f then
    status:set_text("Cannot save the settings. Run the installer again.")
    return false
  end
  f:write("enabled=" .. enabled .. "\n"
    .. "model=" .. MODELS[model_dd:get_value()] .. "\n"
    .. "task=" .. TASKS[task_dd:get_value()] .. "\n"
    .. "language=" .. (lang == "" and "auto" or lang) .. "\n"
    .. "lookahead=" .. ahead .. "\n"
    .. "wait=" .. (wait_box:get_checked() and "1" or "0") .. "\n")
  f:close()
  status:set_text(enabled == "1" and "Subtitles are ON" or "Subtitles are OFF")
  return true
end

local function turn_on()
  if save("1") then vlc.deactivate() end  -- closes the panel
end
local function turn_off() save("0") end

-- VLC dropdowns select whichever entry was added first.
local function fill(dd, names, current)
  for i, n in ipairs(names) do if n == current then dd:add_value(n, i) end end
  for i, n in ipairs(names) do if n ~= current then dd:add_value(n, i) end end
end

-- models.txt is written by the helper: <model>=<bytes>, and error=<text>.
-- delete.txt holds the names of models it has yet to delete.
local delete_model
local function list_files()
  files = {}
  local problem = ""
  local f = open(path("delete.txt"), "r")
  if f then
    for name in (f:read("*a") or ""):gmatch("[^\r\n]+") do gone[name] = true end
    f:close()
  end
  f = open(path("models.txt"), "r")
  if f then
    for k, v in (f:read("*a") or ""):gmatch("([%w%-]+)=([^\r\n]*)") do
      if k == "error" then problem = v
      elseif not gone[k] then files[#files + 1] = { k, tonumber(v) or 0 } end
    end
    f:close()
  end
  -- Adding or removing widgets makes the window jump, so only the list itself changes.
  -- On Windows and Linux VLC keeps showing the entries of a cleared one: make it again.
  if files_dd and vlc.config.homedir():match("^/Users/") then
    files_dd:clear()
  else
    if files_dd then dlg:del_widget(files_dd) end
    files_dd = dlg:add_dropdown(1, files_row, 1, 1)
  end
  for i, m in ipairs(files) do
    files_dd:add_value(string.format("%s (%d MB)", m[1]:gsub("%-old$", ", old version"), math.floor(m[2] / 1000000 + 0.5)), i)
  end
  if #files == 0 then files_dd:add_value("none", 0) end
  return problem
end

function delete_model()
  local chosen = files[files_dd:get_value()]
  if not chosen then
    status:set_text("There is no model to delete.")
    return
  end
  local name, s = chosen[1], load_settings()
  if s.enabled == "1" and s.model == name then
    status:set_text(name .. " is in use. Turn on another model first.")
    return
  end
  if confirmed ~= name then
    confirmed = name
    status:set_text("Click Delete again to remove " .. name .. ".")
    return
  end
  confirmed = nil
  local f = open(path("delete.txt"), "a")
  if not f then
    status:set_text("Cannot delete it. Run the installer again.")
    return
  end
  f:write(name .. "\n")
  f:close()
  -- Extensions cannot wait for the helper; a failure shows when the panel reopens.
  gone[name] = true
  list_files()
  status:set_text("Deleted " .. name .. ".")
end

function activate()
  local s = load_settings()
  dlg = vlc.dialog("SubAhead")
  -- No row may stay empty: on a Mac that leaves a big gap.
  local row = 1
  dlg:add_label("Model (bigger = better, slower):", 1, row, 1, 1)
  model_dd = dlg:add_dropdown(2, row, 1, 1)
  fill(model_dd, MODELS, s.model)
  local speed = load_settings("speed.txt")
  if speed.size then
    row = row + 1
    dlg:add_label("Recommended for this computer: " .. speed.model .. " (" .. speed.size .. " MB)", 1, row, 2, 1)
  end
  row = row + 1
  dlg:add_label("Task (translate = to English):", 1, row, 1, 1)
  task_dd = dlg:add_dropdown(2, row, 1, 1)
  fill(task_dd, TASKS, s.task)
  row = row + 1
  dlg:add_label("Spoken language (auto, ja, es, ...):", 1, row, 1, 1)
  lang_in = dlg:add_text_input(s.language, 2, row, 1, 1)
  row = row + 1
  dlg:add_label("Seconds to prepare ahead:", 1, row, 1, 1)
  ahead_in = dlg:add_text_input(s.lookahead, 2, row, 1, 1)
  row = row + 1
  wait_box = dlg:add_check_box("Hold the video until its first subtitles are ready", s.wait ~= "0", 1, row, 2, 1)
  row = row + 1
  dlg:add_label("Downloaded models:", 1, row, 2, 1)
  row = row + 1
  files_dd, files_row = nil, row  -- on the left, as a Mac cuts long names off on the right
  dlg:add_button("Delete", delete_model, 2, row, 1, 1)
  row = row + 1
  status = dlg:add_label(s.enabled == "1" and "Subtitles are ON" or "Subtitles are OFF", 1, row, 2, 1)
  row = row + 1
  dlg:add_button("Turn on / apply", turn_on, 1, row, 1, 1)
  dlg:add_button("Turn off", turn_off, 2, row, 1, 1)
  row = row + 1
  dlg:add_label("While watching, the Y key turns them on and off.", 1, row, 2, 1)
  confirmed, gone = nil, {}
  local problem = list_files()
  if problem ~= "" then status:set_text("Not deleted: " .. problem) end
  dlg:show()
end

-- Closing the panel leaves the subtitles in whatever state they were in.
function close() vlc.deactivate() end
function deactivate() if dlg then dlg:delete(); dlg = nil end end
function meta_changed() end
