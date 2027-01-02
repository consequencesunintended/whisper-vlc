-- SubAhead: settings panel (View > SubAhead).
-- The work is done by lua/intf/whisper_subs_loop.lua and helper.py; this
-- panel only edits the settings file they share.

local MODELS = { "tiny", "base", "small", "medium", "large-v3" }
local TASKS = { "translate", "transcribe" }
local dlg, status, model_dd, task_dd, lang_in, ahead_in, wait_box, files_dd
local files, confirmed  -- downloaded models; the one whose deletion was asked once
local gone = {}         -- models deleted since the panel opened
local files_row = {}    -- widgets of the list, absent when nothing is downloaded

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
  -- New widgets each time: VLC keeps showing the entries of a cleared list.
  for _, w in ipairs(files_row) do dlg:del_widget(w) end
  files_row = {}
  if #files == 0 then return problem end
  files_dd = dlg:add_dropdown(2, 7, 1, 1)
  files_row = { files_dd, dlg:add_label("Downloaded models:", 1, 7, 1, 1),
    dlg:add_button("Delete", delete_model, 2, 8, 1, 1) }
  for i, m in ipairs(files) do
    files_dd:add_value(string.format("%s (%d MB)", m[1]:gsub("%-old$", ", old version"), math.floor(m[2] / 1000000 + 0.5)), i)
  end
  return problem
end

function delete_model()
  local chosen = files[files_dd:get_value()]
  if not chosen then return end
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
  dlg:add_label("Model (bigger = better, slower):", 1, 1, 1, 1)
  model_dd = dlg:add_dropdown(2, 1, 1, 1)
  fill(model_dd, MODELS, s.model)
  local speed = load_settings("speed.txt")
  if speed.size then
    dlg:add_label("Recommended for this computer: " .. speed.model .. " (" .. speed.size .. " MB)", 1, 2, 2, 1)
  end
  dlg:add_label("Task (translate = to English):", 1, 3, 1, 1)
  task_dd = dlg:add_dropdown(2, 3, 1, 1)
  fill(task_dd, TASKS, s.task)
  dlg:add_label("Spoken language (auto, ja, es, ...):", 1, 4, 1, 1)
  lang_in = dlg:add_text_input(s.language, 2, 4, 1, 1)
  dlg:add_label("Seconds to prepare ahead:", 1, 5, 1, 1)
  ahead_in = dlg:add_text_input(s.lookahead, 2, 5, 1, 1)
  wait_box = dlg:add_check_box("Hold the video until its first subtitles are ready", s.wait ~= "0", 1, 6, 2, 1)
  status = dlg:add_label(s.enabled == "1" and "Subtitles are ON" or "Subtitles are OFF", 1, 9, 2, 1)
  dlg:add_button("Turn on / apply", turn_on, 1, 10, 1, 1)
  dlg:add_button("Turn off", turn_off, 2, 10, 1, 1)
  dlg:add_label("While watching, the Y key turns them on and off.", 1, 11, 2, 1)
  confirmed, files_row, gone = nil, {}, {}
  local problem = list_files()
  if problem ~= "" then status:set_text("Not deleted: " .. problem) end
  dlg:show()
end

-- Closing the panel leaves the subtitles in whatever state they were in.
function close() vlc.deactivate() end
function deactivate() if dlg then dlg:delete(); dlg = nil end end
function meta_changed() end
