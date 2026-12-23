-- Prejump Launcher: search prejump.com and open training packs in Rocket League.
local site = require("prejump")
local launcher = require("launcher")
local INBOX = require("inbox")

local POLL_SECONDS = 0.4
local MAX_AGE_MS = 120000
local AUTO_DELAY, AUTO_MIN = 0.8, 3

local result, search_error, searching
local query = {text = "", rank = site.RANKS[1], tag = site.TAGS[1], sort = site.SORTS[1]}
local searched, searched_key, typed_key, typed_at
local last_raw, last_request_id
local recent
local next_poll = 0
local capture_target
local hotkey_down = false

local function query_key() return table.concat({query.text, query.rank, query.tag, query.sort}, "\0") end

local function run_search(on_done)
  searching, search_error = true, nil
  site.search(searched, function(found, err)
    searching, search_error = false, err
    if found then result = found end
    if on_done and found then on_done(found) end
  end)
end

local function search(on_done)
  searched = {text = query.text, rank = query.rank, tag = query.tag, sort = query.sort, page = 1}
  searched_key = query_key()
  run_search(on_done)
end

-- Pages belong to the search on screen, not to filters changed since then.
local function turn_page(page)
  searched.page = page
  run_search()
end

local function load_recent()
  local ok, list = pcall(hebnix.json_decode, hebnix.get_string("recent", "[]"))
  recent = {}
  for _, p in ipairs(ok and type(list) == "table" and list or {}) do
    if type(p) == "table" and site.normalize_code(p.code) and type(p.name) == "string" then
      recent[#recent + 1] = {code = p.code, name = p.name}
    end
  end
end

local function remember(code, name)
  local out = {{code = code, name = name}}
  for _, p in ipairs(recent) do
    if p.code ~= code and #out < 6 then out[#out + 1] = p end
  end
  recent = out
  hebnix.set("recent", hebnix.json_encode(out))
end

local function launch(code, name)
  if launcher.request(code, name) then remember(code, name) end
end

-------------------------------------------------- requests from the browser

local function read_request()
  local raw = hebnix.read_file(INBOX)
  -- the file rarely changes, so only decode it when it does
  if type(raw) ~= "string" or raw == last_raw or #raw > 4096 then return nil end
  last_raw = raw
  local ok, req = pcall(hebnix.json_decode, raw)
  if not ok or type(req) ~= "table" or type(req.id) ~= "string" then return nil end
  return req
end

local function poll_browser()
  local req = read_request()
  if not req or req.id == last_request_id then return end
  last_request_id = req.id
  local age = type(req.sentAt) == "number" and hebnix.unix_millis() - req.sentAt or math.huge
  if age > MAX_AGE_MS or age < -MAX_AGE_MS then return end
  local code = site.normalize_code(req.code)
  if not code then return hebnix.log("Ignored a browser request without a valid pack code") end
  local name = type(req.name) == "string" and req.name:gsub("%c", " "):sub(1, 80) or ""
  launch(code, name ~= "" and name or code)
end

----------------------------------------------------------------------- UI

local function toggle_window()
  if hebnix.window.is_open() then return hebnix.window.close() end
  hebnix.window.open({title = "Prejump training packs", width = 560, height = 640,
    close_button = true, opacity = 0.96})
end

local function draw_results(ui)
  if searching then ui.label("Searching prejump.com...") end
  if search_error then ui.colored_label("#ff7b72", search_error) end
  if not result then return end
  ui.label(result.total .. " packs, page " .. result.page .. " of " .. result.last_page)
  if #result.packs == 0 then return ui.label("No packs match. Try fewer filters") end
  for _, p in ipairs(result.packs) do
    ui.horizontal(function(row)
      if row.button("Launch") then launch(p.code, p.name) end
      if row.button("Copy") then row.copy_to_clipboard(p.code) end
      row.label(p.name)
      row.colored_label("#8f9baa", p.rank .. " | " .. p.shots .. " shots | " .. p.creator)
    end)
  end
  ui.horizontal(function(row)
    if result.page > 1 and row.button("Previous page") then turn_page(result.page - 1) end
    if result.page < result.last_page and row.button("Next page") then turn_page(result.page + 1) end
  end)
end

local function draw_recent(ui)
  if #recent == 0 then return end
  ui.collapsing("Recently launched", function(inner)
    for _, p in ipairs(recent) do
      inner.horizontal(function(row)
        if row.button("Launch") then launch(p.code, p.name) end
        row.label(p.name .. "  " .. p.code)
      end)
    end
  end)
end

local function draw_status(ui)
  ui.colored_label(launcher.has_route() and "#46e6a3" or "#ffb454", launcher.status)
  if launcher.is_busy() and ui.button("Cancel launch") then launcher.cancel() end
end

local function on_window(ui)
  draw_status(ui)
  if not launcher.has_route() then
    ui.label("One-time setup needed: open this plugin's settings and record the menu route")
  end
  ui.separator()
  query.text = ui.text_input("search_text", "Search, e.g. flip reset")
  query.rank = ui.combo_box("rank", "Rank", site.RANKS)
  query.tag = ui.combo_box("tag", "Tag", site.TAGS)
  query.sort = ui.combo_box("sort", "Sort by", site.SORTS)
  ui.horizontal(function(row)
    if row.button("Search") then search() end
    if row.button("Launch best match") then
      search(function(found)
        local top = found.packs[1]
        if top then launch(top.code, top.name) else launcher.status = "No packs match" end
      end)
    end
    row.checkbox("auto_search", "Search as I type", true)
  end)
  -- search by itself once the filters stop changing
  local key, t = query_key(), hebnix.monotonic_seconds()
  if key ~= typed_key then typed_key, typed_at = key, t end
  local worth_it = query.text == "" or #query.text >= AUTO_MIN
  if hebnix.get_bool("auto_search", true) and key ~= searched_key and worth_it
    and t - typed_at >= AUTO_DELAY then search() end
  ui.separator()
  draw_results(ui)
  draw_recent(ui)
end

local function bind_row(ui, key, label, default)
  ui.horizontal(function(row)
    row.label(label .. ": " .. hebnix.get_string(key, default):upper())
    if capture_target == key then row.label("press a key...")
    elseif row.button("Change " .. label:lower()) and hebnix.capture_bind_async(10) then
      capture_target = key
    end
  end)
end

local function on_settings(ui)
  draw_status(ui)
  if ui.button("Open pack search") then toggle_window() end
  ui.separator()
  ui.heading("Menu route (one-time setup)")
  ui.label("Rocket League has no command to open a pack, so this plugin replays your own key presses.")
  local m = launcher.marker():upper()
  ui.label("1. Press Record, then go to the Rocket League main menu and press " .. m)
  ui.label("2. Using only the keyboard, go to the box where you enter a pack code. Press " .. m)
  ui.label("3. Type any pack code. Press " .. m)
  ui.label("4. Start the pack with the keyboard. Press " .. m .. " if it does not finish by itself")
  if launcher.is_recording() then
    if ui.button("Stop recording") then launcher.cancel_recording() end
  elseif ui.button(launcher.has_route() and "Record again" or "Record") then
    launcher.start_recording()
  end
  ui.label("Route: " .. launcher.describe_route())
  ui.separator()
  ui.heading("Options")
  bind_row(ui, "window_key", "Search window key", "f7")
  bind_row(ui, "marker_key", "Recording key", "f8")
  ui.slider("slowdown", "Slow down key presses", 1, 3, 1)
  ui.checkbox("type_dashes", "Type the dashes in pack codes", true)
  ui.checkbox("browser_launch", "Accept launches from the browser extension", true)
end

local function tick_binds()
  if capture_target then
    local status, bind = hebnix.capture_bind_result()
    if status == "done" and type(bind) == "string" then hebnix.set(capture_target, bind) end
    if status ~= "pending" then capture_target = nil end
    hotkey_down = true -- do not act on the key that was just bound
    return
  end
  local down = hebnix.is_bind_pressed(hebnix.get_string("window_key", "f7")) == true
  -- the key is read system-wide, so ignore it while another program has focus
  if down and not hotkey_down and not launcher.is_recording()
    and (hebnix.is_gui_open() or launcher.game_state() ~= "unfocused") then toggle_window() end
  hotkey_down = down
end

return {
  on_load = function()
    launcher.load()
    load_recent()
    -- a request that was already there is old news, not a new click
    local req = read_request()
    last_request_id = req and req.id
  end,
  on_unload = function()
    launcher.cancel()
    hebnix.window.close()
  end,
  on_tick = function()
    tick_binds()
    launcher.tick()
    local t = hebnix.monotonic_seconds()
    if t >= next_poll then
      next_poll = t + POLL_SECONDS
      if hebnix.get_bool("browser_launch", true) then poll_browser() end
    end
  end,
  on_game_event = function(kind) launcher.on_game_event(kind) end,
  on_http_response = function(id, status, body) site.on_http_response(id, status, body) end,
  on_window = on_window,
  on_settings = on_settings,
}
