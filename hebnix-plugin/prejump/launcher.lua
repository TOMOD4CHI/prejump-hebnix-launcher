-- Opens a training pack by driving Rocket League's own menus with the keyboard.
--
-- Neither the game's StatsAPI nor Hebnix has a "load this pack" command, so the
-- player records the route from the main menu to the code box once and we replay
-- it. Hebnix itself refuses synthetic keys during a match or when Rocket League
-- is not the focused window, and every error here stops the run.
local M = {}

local MARKER_DEFAULT = "f8"
local REQUEST_TTL = 120    -- forget a request nobody acted on
local FOCUS_SETTLE = 0.8   -- Rocket League must stay focused this long first
local MENU_SETTLE = 6      -- the main menu needs time to load after a match
local TYPE_GAP = 0.04
local WAIT_POLL = 0.2       -- how often to check whether a queued pack can start
local GAP_MIN, GAP_MAX = 0.15, 5

local KEYS = {"up", "down", "left", "right", "enter", "escape", "tab", "space", "backspace",
  "page up", "page down", "home", "end", "[", "]", ",", ".", "-", "="}
for c in ("abcdefghijklmnopqrstuvwxyz0123456789"):gmatch(".") do KEYS[#KEYS + 1] = c end

local route              -- {nav = {{key, gap}...}, confirm = {{key, gap}...}}
local rec                -- active recording
local pending            -- {code, name, expires}
local run                -- {steps, i, due, code, name}
local confirm_until      -- waiting for the training session to appear
local focus_since, left_match_at, post_match = nil, -1e9, false
local next_check = 0
local route_text
local held = {}
M.status = "Ready"

local function now() return hebnix.monotonic_seconds() end
local function say(text) M.status = text; hebnix.toast(text) end

-- With no keys, input.send only runs its safety checks and presses nothing.
local function probe()
  local ok, err = pcall(hebnix.input.send)
  if ok then return "ready" end
  return tostring(err):find("match is in progress", 1, true) and "match" or "unfocused"
end
M.game_state = probe

local function pressed(key)
  local down = hebnix.is_bind_pressed(key) == true
  local edge = down and not held[key]
  held[key] = down
  return edge
end

local function valid_steps(list)
  if type(list) ~= "table" then return false end
  for _, s in ipairs(list) do
    if type(s) ~= "table" or type(s[1]) ~= "string" or type(s[2]) ~= "number" then return false end
  end
  return true
end

function M.load()
  local ok, saved = pcall(hebnix.json_decode, hebnix.get_string("route", ""))
  if ok and type(saved) == "table" and valid_steps(saved.nav) and valid_steps(saved.confirm)
    and #saved.nav > 0 then route = saved end
end

function M.has_route() return route ~= nil end
function M.is_recording() return rec ~= nil end
function M.is_busy() return pending ~= nil or run ~= nil end
function M.marker() return hebnix.get_string("marker_key", MARKER_DEFAULT) end

function M.describe_route()
  if not route then return "Not recorded yet" end
  if route_text then return route_text end
  local names = {}
  for _, s in ipairs(route.nav) do names[#names + 1] = s[1] end
  names[#names + 1] = "<code>"
  for _, s in ipairs(route.confirm) do names[#names + 1] = s[1] end
  route_text = table.concat(names, "  >  ")
  return route_text
end

---------------------------------------------------------------- recording

function M.start_recording()
  M.cancel()
  rec = {stage = "armed", nav = {}, confirm = {}}
  M.status = "Go to the Rocket League main menu, then press " .. M.marker():upper()
end

function M.cancel_recording()
  rec = nil
  M.status = "Recording cancelled"
end

local function save_recording()
  if #rec.nav == 0 then
    rec = nil
    return say("Nothing recorded. Use the keyboard, not the mouse or a controller")
  end
  if #rec.confirm == 0 then rec.confirm = {{"enter", 0.5}} end
  route, route_text = {nav = rec.nav, confirm = rec.confirm}, nil
  hebnix.set("route", hebnix.json_encode(route))
  rec = nil
  say("Menu route saved. Packs can now be launched")
end

local function tick_recording(t)
  local marker = M.marker()
  local state = probe()
  if state == "match" then
    -- The pack opened: that is the natural end of the last stage.
    if rec.stage == "confirm" and #rec.confirm > 0 then return save_recording() end
    M.status = "Leave to the main menu first"
    return
  end
  if state ~= "ready" then return end
  if pressed(marker) then
    rec.last = t
    if rec.stage == "armed" then
      rec.stage = "nav"
      -- keys already down must not count as part of the route
      for _, k in ipairs(KEYS) do pressed(k) end
      say("Recording. Open the code box with the keyboard, then press " .. marker:upper())
    elseif rec.stage == "nav" then
      rec.stage = "code"
      say("Now type any pack code, then press " .. marker:upper())
    elseif rec.stage == "code" then
      rec.stage = "confirm"
      for _, k in ipairs(KEYS) do pressed(k) end
      say("Start the pack with the keyboard, then press " .. marker:upper())
    else
      save_recording()
    end
    return
  end
  local list = rec.stage == "nav" and rec.nav or rec.stage == "confirm" and rec.confirm
  if not list then return end
  for _, k in ipairs(KEYS) do
    if k ~= marker and pressed(k) then
      list[#list + 1] = {k, math.max(GAP_MIN, math.min(GAP_MAX, t - rec.last))}
      rec.last = t
    end
  end
end

---------------------------------------------------------------- launching

-- The top-row digit keys type symbols on some layouts (AZERTY), so digits and
-- dashes go through the numpad, which types the same thing everywhere.
function M.code_keys(code, dashes)
  local keys = {}
  for c in code:lower():gmatch(".") do
    if c == "-" then
      if dashes then keys[#keys + 1] = "num -" end
    elseif c:find("%d") then keys[#keys + 1] = "num " .. c
    else keys[#keys + 1] = c end
  end
  return keys
end

function M.request(code, name)
  if not route then
    say("Record the menu route first, in the plugin's settings")
    return false
  end
  if rec then say("Finish recording first"); return false end
  if run then say("Already opening a pack"); return false end
  pending = {code = code, name = name, expires = now() + REQUEST_TTL}
  focus_since, next_check = nil, 0
  say("Queued " .. name .. ". Switch to Rocket League's main menu")
  return true
end

function M.cancel()
  if pending or run then M.status = "Launch cancelled" end
  pending, run, confirm_until = nil, nil, nil
end

local function begin_run(t)
  local slow = hebnix.get_number("slowdown", 1)
  local steps = {}
  for _, s in ipairs(route.nav) do steps[#steps + 1] = {s[1], s[2] * slow} end
  for i, k in ipairs(M.code_keys(pending.code, hebnix.get_bool("type_dashes", true))) do
    steps[#steps + 1] = {k, i == 1 and 0.5 * slow or TYPE_GAP}
  end
  for _, s in ipairs(route.confirm) do steps[#steps + 1] = {s[1], math.max(0.3, s[2]) * slow} end
  run = {steps = steps, i = 1, due = t + steps[1][2], code = pending.code, name = pending.name}
  M.status = "Opening " .. pending.name
  pending = nil
end

local function tick_pending(t)
  if t < next_check then return end
  next_check = t + WAIT_POLL
  if t > pending.expires then
    pending = nil
    M.status = "Launch request expired"
    return
  end
  local state = probe()
  if state == "match" or post_match then
    focus_since = nil
    M.status = "Waiting: leave to the main menu to open " .. pending.name
  elseif state == "unfocused" then
    focus_since = nil
    M.status = "Waiting: switch to Rocket League to open " .. pending.name
  else
    focus_since = focus_since or t
    if t - focus_since >= FOCUS_SETTLE and t - left_match_at >= MENU_SETTLE then begin_run(t) end
  end
end

local function tick_run(t)
  if t < run.due then return end
  local ok, err = pcall(hebnix.input.send, run.steps[run.i][1])
  if not ok then
    hebnix.log("Launch stopped at step " .. run.i .. ": " .. tostring(err))
    run = nil
    return say("Launch stopped: Rocket League lost focus or a match began")
  end
  run.i = run.i + 1
  if run.steps[run.i] then
    run.due = t + run.steps[run.i][2]
  else
    M.status = "Sent the code for " .. run.name .. ". If it did not open, record the route again"
    confirm_until = t + 30
    run = nil
  end
end

function M.tick()
  local t = now()
  if rec then return tick_recording(t) end
  if run then return tick_run(t) end
  if pending then return tick_pending(t) end
  if confirm_until then
    if hebnix.in_match() then
      M.status = "Training pack loaded"
      confirm_until = nil
    elseif t > confirm_until then confirm_until = nil end
  end
end

function M.on_game_event(kind)
  if kind == "MatchEnded" then post_match = true   -- podium screen, not the menu
  elseif kind == "GameLeft" or kind == "GameDisconnected" then
    post_match = false
    left_match_at = now()
  elseif kind == "MatchCreated" or kind == "MatchInitialized" then post_match = false end
end

return M
