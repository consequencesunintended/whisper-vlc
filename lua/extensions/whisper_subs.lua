-- Whisper Subtitles: settings panel (View > Whisper Subtitles).
-- The work is done by lua/intf/whisper_subs_loop.lua and helper.py; this
-- panel only edits the settings file they share.

local MODELS = { "tiny", "base", "small", "medium", "large-v3" }
local TASKS = { "translate", "transcribe" }
local dlg, status, model_dd, task_dd, lang_in, ahead_in

-- Not a top-level constant: `vlc` does not exist while VLC scans this file.
local function open(name, mode)
  return ((vlc.io and vlc.io.open) or io.open)(name, mode)
end

function descriptor()
  return {
    title = "Whisper Subtitles",
    version = "1.0",
    shortdesc = "Whisper Subtitles",
    description = "Live translated subtitles, generated locally with Whisper.",
    capabilities = {},
  }
end

local function path()
  return vlc.config.userdatadir() .. "/whisper_subs/settings.txt"
end

local function load_settings()
  local s = { enabled = "0", model = "small", task = "translate", language = "auto", lookahead = "5" }
  local f = open(path(), "r")
  if f then
    for k, v in (f:read("*a") or ""):gmatch("([%w_]+)=([^\r\n]*)") do s[k] = v end
    f:close()
  end
  return s
end

local function save(enabled)
  local lang = lang_in:get_text():lower():gsub("[^%a]", "")
  local ahead = tonumber(ahead_in:get_text()) or 5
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
    .. "lookahead=" .. ahead .. "\n")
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

function activate()
  local s = load_settings()
  dlg = vlc.dialog("Whisper Subtitles")
  dlg:add_label("Model (bigger = better, slower):", 1, 1, 1, 1)
  model_dd = dlg:add_dropdown(2, 1, 1, 1)
  fill(model_dd, MODELS, s.model)
  dlg:add_label("Task (translate = to English):", 1, 2, 1, 1)
  task_dd = dlg:add_dropdown(2, 2, 1, 1)
  fill(task_dd, TASKS, s.task)
  dlg:add_label("Spoken language (auto, ja, es, ...):", 1, 3, 1, 1)
  lang_in = dlg:add_text_input(s.language, 2, 3, 1, 1)
  dlg:add_label("Seconds to prepare ahead:", 1, 4, 1, 1)
  ahead_in = dlg:add_text_input(s.lookahead, 2, 4, 1, 1)
  dlg:add_button("Turn on / apply", turn_on, 1, 5, 1, 1)
  dlg:add_button("Turn off", turn_off, 2, 5, 1, 1)
  status = dlg:add_label(s.enabled == "1" and "Subtitles are ON" or "Subtitles are OFF", 1, 6, 2, 1)
  dlg:show()
end

-- Closing the panel leaves the subtitles in whatever state they were in.
function close() vlc.deactivate() end
function deactivate() if dlg then dlg:delete(); dlg = nil end end
function meta_changed() end
