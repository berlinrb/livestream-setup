-- Berlin.rb: step through the evening's scenes, and mark each in the recording.
--
-- Page Down goes to the next scene and Page Up to the previous one, so the
-- scene list is the running order (presentation clickers send these keys
-- too). Scenes after "Ending" are tools, out of that order.
--
-- While recording, every scene change adds a chapter named after the scene,
-- which bin/cut reads to find each talk.

obs = obslua

local LAST = "Ending"
local hotkeys = {}

local function scene_names()
  local names = {}
  local scenes = obs.obs_frontend_get_scenes()
  for _, scene in ipairs(scenes) do
    table.insert(names, obs.obs_source_get_name(scene))
  end
  obs.source_list_release(scenes)
  return names
end

local function current_name()
  local scene = obs.obs_frontend_get_current_scene()
  if scene == nil then return nil end
  local name = obs.obs_source_get_name(scene)
  obs.obs_source_release(scene)
  return name
end

local function step(by)
  local names = scene_names()
  local last = #names
  for index, name in ipairs(names) do
    if name == LAST then last = index end
  end
  local current = current_name()
  local at = 1
  for index, name in ipairs(names) do
    if name == current then at = index end
  end
  local target = math.max(1, math.min(last, at + by))
  if at > last then target = by > 0 and at or last end
  if target == at then return end

  local scenes = obs.obs_frontend_get_scenes()
  obs.obs_frontend_set_current_scene(scenes[target])
  obs.source_list_release(scenes)
end

local function mark()
  if not obs.obs_frontend_recording_active() then return end
  local name = current_name()
  if name then obs.obs_frontend_recording_add_chapter(name) end
end

local function bind(name, description, key, callback)
  local id = obs.obs_hotkey_register_frontend(name, description, function(pressed)
    if pressed then callback() end
  end)
  local bindings = obs.obs_data_array_create()
  local binding = obs.obs_data_create()
  obs.obs_data_set_string(binding, "key", key)
  obs.obs_data_array_push_back(bindings, binding)
  obs.obs_hotkey_load(id, bindings)
  obs.obs_data_release(binding)
  obs.obs_data_array_release(bindings)
  hotkeys[name] = id
end

function script_description()
  return "Berlin.rb: Page Down / Page Up step through the scenes; scene changes become chapters in the recording."
end

function script_load(settings)
  bind("berlinrb.next_scene", "Berlin.rb: next scene", "OBS_KEY_PAGEDOWN", function() step(1) end)
  bind("berlinrb.previous_scene", "Berlin.rb: previous scene", "OBS_KEY_PAGEUP", function() step(-1) end)
  obs.obs_frontend_add_event_callback(function(event)
    if event == obs.OBS_FRONTEND_EVENT_SCENE_CHANGED or event == obs.OBS_FRONTEND_EVENT_RECORDING_STARTED then
      mark()
    end
  end)
end
