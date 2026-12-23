-- Types a pack code into Rocket League's Training Browser.
--
-- Neither the game's StatsAPI nor Hebnix has a "load this pack" command, and the
-- arrow keys, Tab and Page Down do not reach the Enter Code button. So a launch assumes that button is
-- on screen: the player clicks it, then we type the code and press Enter.
-- Hebnix itself refuses synthetic keys during a match or when Rocket League is
-- not the focused window, and any such error while typing stops the launch.
local M = {}

local CLICK_TTL = 120       -- forget a launch whose Enter Code click never came
local FOCUS_SETTLE = 0.3    -- the click that switches to the game must not count
local CLICK_SETTLE = 0.6    -- the code box needs a moment to open
local TYPE_GAP = 0.04
local CONFIRM_GAP = 0.6
local WAIT_POLL = 0.1       -- how often to check that the game has focus
local BINDS = {"left mouse button", "controller_x"}

local pending            -- {code, name, expires}: waiting for the click
local run                -- {keys, i, due, name}: typing
local confirm_until      -- waiting for the training session to appear
local focus_since
local next_check = 0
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

-- Every bind is read each time, so a button that was already down never counts.
local function read_binds()
  local clicked, cancelled = pressed(M.type_key()), pressed("escape")
  for _, bind in ipairs(BINDS) do clicked = pressed(bind) or clicked end
  return clicked, cancelled
end

function M.type_key() return hebnix.get_string("type_key", "f8") end
function M.is_busy() return pending ~= nil or run ~= nil end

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
  if run then say("Already opening a pack"); return false end
  if probe() == "match" then
    say("Open the Training Browser first, then launch the pack again")
    return false
  end
  pending = {code = code, name = name, expires = now() + CLICK_TTL}
  focus_since, next_check, confirm_until = nil, 0, nil
  read_binds()
  hebnix.window.close()  -- it could cover the Enter Code button
  say("Click Enter Code to open " .. name)
  return true
end

function M.cancel()
  if pending or run then M.status = "Launch cancelled" end
  pending, run, confirm_until = nil, nil, nil
end

local function begin_typing(t)
  local keys = M.code_keys(pending.code, hebnix.get_bool("type_dashes", true))
  keys[#keys + 1] = "enter"
  run = {keys = keys, i = 1, due = t + CLICK_SETTLE, name = pending.name}
  M.status = "Typing the code for " .. pending.name
  pending = nil
end

local function tick_pending(t)
  local clicked, cancelled = read_binds()
  if t > pending.expires then
    pending = nil
    return say("Launch cancelled: Enter Code was not clicked")
  end
  if not (clicked or cancelled) and t < next_check then return end
  next_check = t + WAIT_POLL
  local state = probe()
  if state == "match" then return M.cancel() end
  -- clicks in other programs or on Hebnix itself are not Enter Code
  if state == "unfocused" or hebnix.is_gui_open() or hebnix.window.is_open() then
    focus_since = nil
    return
  end
  focus_since = focus_since or t
  if t - focus_since < FOCUS_SETTLE then return end
  if cancelled then return M.cancel() end
  if clicked then begin_typing(t) end
end

local function tick_run(t)
  if t < run.due then return end
  local ok, err = pcall(hebnix.input.send, run.keys[run.i])
  if not ok then
    hebnix.log("Launch stopped at key " .. run.i .. ": " .. tostring(err))
    run = nil
    return say("Launch stopped: Rocket League lost focus or a match began")
  end
  run.i = run.i + 1
  if run.keys[run.i] then
    run.due = t + (run.i == #run.keys and CONFIRM_GAP or TYPE_GAP)
  else
    M.status = "Sent the code for " .. run.name .. ". If it did not open, launch it again"
    confirm_until = t + 30
    run = nil
  end
end

function M.tick()
  local t = now()
  if run then return tick_run(t) end
  if pending then return tick_pending(t) end
  if confirm_until then
    if hebnix.in_match() then
      M.status = "Training pack loaded"
      confirm_until = nil
    elseif t > confirm_until then confirm_until = nil end
  end
end

return M
