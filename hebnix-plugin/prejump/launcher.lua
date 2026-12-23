-- Opens a pack from its code, in one of two ways.
--
-- With hebnix-patch/load-training-pack.lua in the game: it opens the pack itself and
-- answers with a TrainingPackLaunch event. Applying needs full Hebnix, but it stays on Lite.
--
-- Without the patch: the game ignores that command. Neither its StatsAPI nor
-- Hebnix has a "load this pack" command, and the arrow keys, Tab and Page Down do not
-- reach the Enter Code button. So after ANSWER_TTL the launch assumes that button is on
-- screen: the player clicks it, then we type the code and press Enter.
-- Hebnix itself refuses synthetic keys during a match or when Rocket League is
-- not the focused window, and any such error while typing stops the launch.
local M = {}

local ANSWER_TTL = 1        -- how long the game has to answer a direct launch
local CLICK_TTL = 120       -- forget a launch whose Enter Code click never came
local FOCUS_SETTLE = 0.3    -- the click that switches to the game must not count
local CLICK_SETTLE = 0.6    -- the code box needs a moment to open
local TYPE_GAP = 0.04
local CONFIRM_GAP = 0.6
local CLEAR_KEYS = 24       -- backspaces that empty a half-typed code box
local WAIT_POLL = 0.1       -- how often to check that the game has focus
local BINDS = {"left mouse button", "controller_x"}

local asking             -- {code, name, expires}: sent to the game, no answer yet
local pending            -- {code, name, expires}: waiting for the click
local run                -- {steps, i, due, name}: typing
local last               -- {code, name}: what the type key types, never by itself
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
  local typed, cancelled, clicked = pressed(M.type_key()), pressed("escape"), false
  for _, bind in ipairs(BINDS) do clicked = pressed(bind) or clicked end
  return clicked, typed, cancelled
end

-- Clicks and keys meant for other programs or for Hebnix itself do not count.
local function in_game(state)
  return state == "ready" and not hebnix.is_gui_open() and not hebnix.window.is_open()
end

function M.type_key() return hebnix.get_string("type_key", "f8") end
function M.is_busy() return asking ~= nil or pending ~= nil or run ~= nil end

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

local function wait_for_click(code, name)
  pending = {code = code, name = name, expires = now() + CLICK_TTL}
  focus_since, next_check = nil, 0
  read_binds()
  say("Click Enter Code to open " .. name)
end

function M.request(code, name)
  if run or asking then say("Already opening a pack"); return false end
  if probe() == "match" then
    say("Leave the match or freeplay first, then launch the pack again")
    return false
  end
  pending, confirm_until = nil, nil
  hebnix.window.close()  -- it could cover the Enter Code button
  if hebnix.get_bool("direct_launch", true) then
    asking = {code = code, name = name, expires = now() + ANSWER_TTL}
    M.status = "Opening " .. name
    hebnix.stats_send("LoadReplay", {TrainingCode = code})
  else
    wait_for_click(code, name)
  end
  return true
end

-- Only the patched game sends this. A late answer still stops the wait for a click.
function M.on_accepted()
  local pack = asking or pending
  if not pack then return end
  asking, pending = nil, nil
  last = {code = pack.code, name = pack.name}
  confirm_until = now() + 30
  pressed(M.type_key())
  say("Opening " .. pack.name)
end

function M.cancel()
  if M.is_busy() then M.status = "Launch cancelled" end
  asking, pending, run, last, confirm_until = nil, nil, nil, nil, nil
end

-- Hebnix cannot hold Ctrl, so there is no pasting. Sending every key in one call
-- is as quick, and leaves next to no time for anything to interrupt it.
-- `again` means the code box is open already and may hold part of a code.
local function begin_typing(t, pack, again)
  local keys = M.code_keys(pack.code, hebnix.get_bool("type_dashes", true))
  local steps = {}
  if again then
    local clear = {}
    for i = 1, CLEAR_KEYS do clear[i] = "backspace" end
    steps[1] = {clear, 0.1}
  end
  if hebnix.get_bool("type_at_once", true) then
    steps[#steps + 1] = {keys, again and 0.1 or CLICK_SETTLE}
  else
    for i, key in ipairs(keys) do
      steps[#steps + 1] = {{key}, i > 1 and TYPE_GAP or again and 0.1 or CLICK_SETTLE}
    end
  end
  steps[#steps + 1] = {{"enter"}, CONFIRM_GAP}
  run = {steps = steps, i = 1, due = t + steps[1][2], name = pack.name}
  last = {code = pack.code, name = pack.name}
  pending, confirm_until = nil, nil
  M.status = "Typing the code for " .. pack.name
end

local function tick_pending(t)
  local clicked, typed, cancelled = read_binds()
  if t > pending.expires then
    pending = nil
    return say("Launch cancelled: Enter Code was not clicked")
  end
  if not (clicked or typed or cancelled) and t < next_check then return end
  next_check = t + WAIT_POLL
  local state = probe()
  if state == "match" then return M.cancel() end
  if not in_game(state) then
    focus_since = nil
    return
  end
  focus_since = focus_since or t
  if t - focus_since < FOCUS_SETTLE then return end
  if cancelled then return M.cancel() end
  if clicked or typed then begin_typing(t, pending, typed) end
end

-- The last pack stays saved until it opens, so the type key can type it again.
local function tick_type_key(t)
  if pressed(M.type_key()) and in_game(probe()) then begin_typing(t, last, true) end
end

local function tick_run(t)
  if t < run.due then return end
  local ok, err = pcall(hebnix.input.send, table.unpack(run.steps[run.i][1]))
  if not ok then
    hebnix.log("Launch stopped at step " .. run.i .. ": " .. tostring(err))
    run = nil
    pressed(M.type_key())
    return say("Typing was interrupted. With the code box open, press " .. M.type_key():upper() .. " to type it again")
  end
  run.i = run.i + 1
  if run.steps[run.i] then
    run.due = t + run.steps[run.i][2]
  else
    M.status = "Sent the code for " .. run.name .. ". If it did not open, press " .. M.type_key():upper() .. " with the code box open"
    pressed(M.type_key())
    confirm_until = t + 30
    run = nil
  end
end

function M.tick()
  local t = now()
  if run then return tick_run(t) end
  if asking then
    if t > asking.expires then
      local pack = asking
      asking = nil
      wait_for_click(pack.code, pack.name)
    end
    return
  end
  if pending then return tick_pending(t) end
  if confirm_until then
    if hebnix.in_match() then
      M.status = "Training pack loaded"
      confirm_until, last = nil, nil
      return
    elseif t > confirm_until then confirm_until = nil end
  end
  if last then tick_type_key(t) end
end

return M
