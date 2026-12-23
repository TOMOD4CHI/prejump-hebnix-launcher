-- Talks to prejump.com. The site is an Inertia.js app, so asking for only the
-- "packs" prop returns about 9 KB of JSON instead of a 220 KB page. Inertia
-- requires the site's current build version and answers 409 when it changes;
-- we then read the new version from a page and retry once.
local M = {}

local BASE = "https://prejump.com"
M.RANKS = {"Any rank", "Bronze", "Silver", "Gold", "Platinum", "Diamond", "Champion",
  "Grand Champion", "Supersonic Legend"}
M.TAGS = {"Any tag", "1 Touch", "1v1", "2 Touches", "Aerial control", "Aerials", "Air dribbles",
  "Air rolls", "Awkward reads", "Backboards", "Ceiling", "Clears", "Competitive", "Creative",
  "Defensive", "Dribbling", "First touch", "Flicks", "Flip reset", "Focus on control",
  "Focus on placement", "Focus on power", "Focus on speed", "Follow your shot", "Freestyle",
  "Good for beginners", "Ground Shots", "High Intensity", "Hockey", "Hoops", "Long shots",
  "Low Intensity", "Non-standard Map", "Off the wall", "Offensive", "Pre-flips", "Rebounds",
  "Recoveries", "Redirects", "Saves", "Self setup", "Tight angles", "Variety", "Wall Shots",
  "Warmup"}
M.SORTS = {"Best match", "Popular this month", "Popular all time", "Top rated", "Newest"}
local SORT_VALUES = {
  ["Best match"] = "relevance",
  ["Popular this month"] = "most_popular|month",
  ["Popular all time"] = "most_popular|all_time",
  ["Top rated"] = "top_rated",
  ["Newest"] = "created_at",
}

local seq, current, done = 0, nil, nil

local function encode(text)
  return (tostring(text):gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end))
end

-- JSON null may arrive as a non-nil value, so accept only the type we expect.
local function str(v, default) return type(v) == "string" and v or default end
local function num(v, default) return type(v) == "number" and math.floor(v) or default end

-- "abcd1234..." or "ABCD-1234-..." -> "ABCD-1234-ABCD-1234", anything else -> nil
function M.normalize_code(text)
  if type(text) ~= "string" then return nil end
  local hex = text:upper():gsub("[%s%-]", "")
  if #hex ~= 16 or hex:find("[^0-9A-F]") then return nil end
  return (hex:gsub("(%x%x%x%x)(%x%x%x%x)(%x%x%x%x)(%x%x%x%x)", "%1-%2-%3-%4"))
end

function M.build_url(q)
  local parts = {}
  local function add(k, v) parts[#parts + 1] = k .. "=" .. encode(v) end
  if q.text and q.text ~= "" then add("search", q.text) end
  if q.rank and q.rank ~= M.RANKS[1] then add("difficulty", q.rank) end
  if q.tag and q.tag ~= M.TAGS[1] then add("tags%5B%5D", q.tag) end
  local sort = SORT_VALUES[q.sort]
  -- "relevance" only means something when there is text to match
  if sort and not (sort == "relevance" and (q.text or "") == "") then add("sort", sort) end
  if (q.page or 1) > 1 then add("page", q.page) end
  return BASE .. "/training-packs" .. (#parts > 0 and "?" .. table.concat(parts, "&") or "")
end

local function request_packs()
  hebnix.http_get_async("packs:" .. current.id, current.url, {
    ["Accept"] = "application/json",
    ["X-Inertia"] = "true",
    ["X-Inertia-Version"] = hebnix.get_string("site_version", ""),
    ["X-Inertia-Partial-Component"] = "TrainingPacks",
    ["X-Inertia-Partial-Data"] = "packs",
  })
end

local function request_version()
  current.refreshed = true
  hebnix.http_get_async("version:" .. current.id, BASE .. "/privacy", {["Accept"] = "text/html"})
end

local function finish(result, err)
  local callback = done
  current, done = nil, nil
  if callback then callback(result, err) end
end

-- callback(result, err); result = {packs = {...}, page, last_page, total}
-- A newer search replaces an older one: late answers are ignored by id.
function M.search(q, callback)
  seq = seq + 1
  current, done = {id = seq, url = M.build_url(q)}, callback
  if hebnix.get_string("site_version", "") == "" then request_version() else request_packs() end
end

function M.parse(body)
  local ok, doc = pcall(hebnix.json_decode, body)
  local packs = ok and type(doc) == "table" and type(doc.props) == "table" and doc.props.packs
  if type(packs) ~= "table" or type(packs.data) ~= "table" then return nil end
  local out = {}
  for _, p in ipairs(packs.data) do
    local code = type(p) == "table" and M.normalize_code(p.code)
    if code then
      out[#out + 1] = {
        code = code,
        name = str(p.name, "Untitled pack"),
        creator = str(p.creator, "Unknown"),
        rank = str(p.difficulty, "Unranked"),
        shots = num(p.shotCount, 0),
        plays = num(p.plays, 0),
      }
    end
  end
  local meta = type(packs.meta) == "table" and packs.meta or {}
  return {packs = out, page = num(meta.current_page, 1), last_page = num(meta.last_page, 1),
    total = num(meta.total, #out)}
end

function M.on_http_response(id, status, body)
  local kind, n = id:match("^(%a+):(%d+)$")
  if not current or tonumber(n) ~= current.id then return end
  if kind == "version" then
    local version = status == 200 and body:match("&quot;version&quot;:&quot;(%w+)&quot;")
    if not version then return finish(nil, "Could not reach prejump.com (status " .. status .. ")") end
    hebnix.set("site_version", version)
    request_packs()
  elseif kind == "packs" then
    if status == 409 and not current.refreshed then return request_version() end
    if status ~= 200 then
      return finish(nil, status == 0 and "No connection to prejump.com"
        or "prejump.com answered with status " .. status)
    end
    local result = M.parse(body)
    if not result then return finish(nil, "prejump.com sent a page this plugin does not understand") end
    finish(result)
  end
end

return M
