-- PhoenixRM: THE LEAGUE MANAGER LINK, an optional add-on that hands each
-- session's results to the league's Phoenix Racing League Manager (PRLM,
-- phoenixrlm.com) as prm-results/1 JSON (docs/plans/PRLM-LINK.md).
--
-- PER LEAGUE, AND INVISIBLE UNTIL LINKED. A league that runs on PRLM makes a
-- link file there (League Setup, BeamMP Race Manager) and puts it on the
-- server as Data/prlm.json. Without that file nothing here writes a file,
-- sends an event, shows a row or touches the network: a league that does not
-- use PRLM sees no trace of it. Deleting the file unlinks the server; revoking
-- the key in PRLM does too.
--
-- A LINKED SERVER, as each race, heat, feature, derby and drag tournament
-- closes:
--   1. builds the session as prm-results/1 JSON;
--   2. writes it beside the text results, when those are saved on the server;
--   3. sends it to the admins' PCs with the text copy, and always while the
--      server cannot send it itself: the feed's League Manager page sends it
--      from there, which is the way for a rented server;
--   4. when onlineFeatures is on, sends it to PRLM itself, from an outbox on
--      disk, so a restart or PRLM being down for an evening loses nothing.
-- PRLM files it in the league's review inbox. Nothing is scored until staff
-- press Save there, or the league turned on auto-save.
--
-- EVERY SEND IS A NEW ENTRY in that inbox: nothing replaces the last one. So a
-- race whose results are provisional waits in prlm/held until they are final
-- (review.lua), and one ruled on after that goes once more, named as corrected,
-- a while after the last ruling. The admins' PCs get no .json before then
-- either: the feed's page can send a new file by itself.
--
-- NOTHING GLOBAL AT FILE SCOPE: BeamMP runs every .lua in the plugin folder on
-- its own too, so the RM_Prlm* handlers are installed by init().
--
-- THE KEY IS A SECRET, under discord.lua's rules for the webhook: never sent
-- to a client, never printed (the panel sees its last four characters), only
-- a key of the shape PRLM makes is used, and it never goes on a command line.
--
-- hosttools.lua does the sending itself. A hosted install leaves that file
-- out, and step 3 is the only way there.

local M = {}
local host

M.FILE        = 'prlm.json'
M.SCHEMA      = 'prm-results/1'
M.LINK_SCHEMA = 'prlm-link/1'
M.SECONDS     = 30            -- the limit for one send
M.TRIES       = 3             -- for a send that never connected, or PRLM asked to wait
M.WAIT        = { 30, 120 }   -- seconds before the second and third try
M.MAX_BYTES   = 256 * 1024    -- PRLM refuses more
M.MAX_OUTBOX  = 50
M.KEEP_DAYS   = 7             -- an unsent file older than this is dropped at boot

-- Relative to the server's working directory. Tests point these at scratch.
M.paths = { root = '', data = 'Resources/Server/PhoenixRM Server/Data' }

-- For hosttools.lua to replace: without it nothing is sent from here.
M.canSend = false
M.CURL, M.AGAIN = {}, {}   -- its exit codes: why, and whether to try again
function M.start() return false, 'this server cannot send by itself' end
function M.clearJob() end

M.job     = nil   -- what is being sent: { kind = 'send' | 'ping', name, ... }
M.last    = nil   -- { ok, what, at, error, url }: the last send that finished
M.checked = nil   -- { ok, league, at, error }: the last Test
M.tonight = nil   -- { id, name, track, date, season, series, entered, at }: the race loaded
M.TONIGHT_HOURS = 18 -- a loaded race tags results this long, so next week's never get it
M.tries   = {}    -- outbox name -> { n, notBefore }
M.stalled = false -- the outbox stopped after its tries: Retry starts it again
M.build   = {}

-- A game host cut a server off the internet after it fetched on its own
-- (update.lua, discord.lua). A send is the same.
function M.online()
  return M.canSend and host ~= nil and host.CFG ~= nil and host.CFG.onlineFeatures == true
end

-- ---------------------------------------------------------------------------
-- Files
-- ---------------------------------------------------------------------------
local function at(p)
  if M.paths.root == '' or p:match('^%a:') or p:sub(1, 1) == '/' then return p end
  return M.paths.root .. '/' .. p
end

local function readFile(path)
  local f = io.open(path, 'rb')
  if not f then return nil end
  local s = f:read('a')
  f:close()
  return s
end

local function writeFile(path, data)
  local f = io.open(path, 'wb')
  if not f then return false end
  local ok = f:write(data)
  f:close()
  return ok ~= nil and readFile(path) == data
end

local function cfgPath() return M.paths.data .. '/' .. M.FILE end
local function baseDir() return M.paths.data .. '/prlm' end
local function jobDir() return baseDir() .. '/job' end
local function outboxDir() return baseDir() .. '/outbox' end
local function refusedDir() return baseDir() .. '/refused' end
local function heldDir() return baseDir() .. '/held' end

local function listed(dir)
  local ok, names = pcall(host.listDirectory, at(dir))
  local out = {}
  for _, name in ipairs(ok and type(names) == 'table' and names or {}) do
    if type(name) == 'string' and name:match('%.json$') then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

-- ---------------------------------------------------------------------------
-- Text
-- ---------------------------------------------------------------------------
-- Printable, valid UTF-8, at most `max` characters: a driver's name is their
-- own typing.
local function clean(s, max)
  s = tostring(s or ''):gsub('[%z\1-\31\127]', ' ')
  if not utf8.len(s) then s = s:gsub('[\128-\255]', '?') end
  s = s:gsub('^%s+', ''):gsub('%s+$', '')
  if max and utf8.len(s) > max then s = s:sub(1, utf8.offset(s, max + 1) - 1) end
  return s
end
M.clean = clean

local function iso(t) return os.date('!%Y-%m-%dT%H:%M:%SZ', t) end

local function ms(t)
  t = tonumber(t)
  return t and math.floor(t * 1000 + 0.5) or nil
end

-- ---------------------------------------------------------------------------
-- The link file: Data/prlm.json, as PRLM hands it out
--   { "schema": "prlm-link/1", "site": "https://phoenixrlm.com",
--     "league": { "id": "...", "name": "..." }, "label": "Thursday server",
--     "key": "prm_..." }
-- Read on every use (a hand edit applies to the next session), and checked
-- field by field: the site and the key end up in the sender's config file.
-- ---------------------------------------------------------------------------
-- The site's origin rebuilt from its parts, or nil. https only, except a PRLM
-- running on this machine for a test.
function M.checkSite(s)
  if type(s) ~= 'string' or #s > 200 then return nil end
  s = s:gsub('^%s+', ''):gsub('%s+$', ''):gsub('/+$', '')
  local h, port = s:match('^https://([%w%.%-]+)(:?%d*)$')
  if h and h:find('%.') and not h:find('%.%.') and h:sub(1, 1) ~= '.' and h:sub(-1) ~= '.' then
    if port ~= '' and not port:match('^:%d%d?%d?%d?%d?$') then return nil end
    return 'https://' .. h:lower() .. port
  end
  local lh, lport = s:match('^http://(localhost):(%d+)$')
  if not lh then lh, lport = s:match('^http://(127%.0%.0%.1):(%d+)$') end
  if lh and #lport <= 5 then return 'http://' .. lh .. ':' .. lport end
  return nil
end

-- PRLM's keys: prm_ and 32 to 64 letters and digits.
function M.checkKey(k)
  return type(k) == 'string' and #k >= 36 and #k <= 68 and k:match('^prm_%w+$') ~= nil
end

function M.hint(key)
  return type(key) == 'string' and ('\u{2026}' .. key:sub(-4)) or nil
end

local cache = { text = nil }

-- The link, or nil and why when a file is there but cannot be used. nil, nil
-- when there is no file: this server is not linked and shows nothing.
function M.link()
  local text = readFile(at(cfgPath()))
  if not text then
    cache.text = nil
    return nil, nil
  end
  if cache.text == text then return cache.link, cache.err end
  cache.text, cache.link, cache.err = text, nil, nil
  local ok, data = pcall(host.jsonParse, text)
  local why
  if not ok or type(data) ~= 'table' then
    why = 'Data/' .. M.FILE .. ' is not a link file from the League Manager'
  elseif type(data.schema) ~= 'string' or not data.schema:match('^prlm%-link/%d+$') then
    why = 'Data/' .. M.FILE .. ' is not a link file from the League Manager'
  elseif data.schema ~= M.LINK_SCHEMA then
    why = 'Data/' .. M.FILE .. ' is from a newer League Manager: update PhoenixRM'
  elseif not M.checkSite(data.site) then
    why = 'the site in Data/' .. M.FILE .. ' is not a web address PhoenixRM sends to'
  elseif not M.checkKey(data.key) then
    why = 'the key in Data/' .. M.FILE .. ' is not a League Manager link key'
  elseif type(data.league) ~= 'table' or type(data.league.id) ~= 'string'
      or not data.league.id:match('^[%w_%-]+$') or #data.league.id > 64 then
    why = 'Data/' .. M.FILE .. ' does not say which league it links'
  end
  if why then
    cache.err = why
    print('[PhoenixRM] League Manager: ' .. why .. '. Nothing is sent until it is replaced.')
    return nil, why
  end
  cache.link = {
    site = M.checkSite(data.site),
    key = data.key,
    league = { id = data.league.id, name = clean(data.league.name or 'your league', 80) },
    label = type(data.label) == 'string' and clean(data.label, 60) or nil,
  }
  return cache.link, nil
end

-- ---------------------------------------------------------------------------
-- prm-results/1. Within major version 1 fields are only ever added; a reader
-- ignores what it does not know. No IP address, ever: the BeamMP account id is
-- the only identifier, and a guest has none.
-- ---------------------------------------------------------------------------
local function serverName()
  if not (MP.Settings and MP.Settings.Name ~= nil) then return nil end
  local ok, name = pcall(MP.Get, MP.Settings.Name)
  if not ok or type(name) ~= 'string' then return nil end
  name = clean(name:gsub('%^%w', ''), 60)
  return name ~= '' and name or nil
end

local function trackName()
  local layout = host.race.layout
  return type(layout) == 'table' and type(layout.name) == 'string' and layout.name or nil
end

-- The racing name, and the BeamMP name and account behind it.
local function driver(rec)
  local d = { name = clean(host.displayName(rec), 64) }
  if type(rec.name) == 'string' and rec.name ~= d.name then d.beammp_name = clean(rec.name, 64) end
  local account = host.accountOf(rec)
  if account ~= nil and tostring(account):match('^%w+$') then d.beammp_id = tostring(account) end
  return d
end

local function entry(rec, row)
  if host.teamOf then pcall(host.teamOf, rec) end
  row.number = type(rec.number) == 'string' and clean(rec.number, 8) or nil
  local team = rec.team and host.teamName and host.teamName(rec.team) or nil
  row.team = type(team) == 'string' and clean(team, 60) or nil
  row.class = type(rec.class) == 'string' and clean(rec.class, 40) or nil
  row.car = type(rec.carLabel) == 'string' and clean(rec.carLabel, 80) or nil
  return row
end

-- What a driver's hits came to, in a session that scored them.
local function hitFields(row, kind, rec)
  local last = host.race.hitsLast and host.race.hitsLast()
  if not (last and last.kind == kind) then return end
  local h = rec.hit or {}
  row.hits, row.hit_points = h.n or 0, h.p or 0
  if kind == 'derby' then row.takedowns = h.t or 0 end
  if last.rules.door then row.door_fouls = h.f or 0 end
end

-- Every lap (laps.lua).
local function lapFields(row, rec, kind)
  local laps = host.race.lapsLeague and host.race.lapsLeague(rec, kind)
  for k, v in pairs(laps or {}) do row[k] = v end
  return row
end

-- Qualifying by best lap (not the grid: until Generate Grid, gridPos is the
-- slot a car started qualifying from).
local function qualiSession()
  local list = {}
  for _, rec in pairs(host.players) do
    if rec.qualiBest or (rec.qualiLaps or 0) > 0 then list[#list + 1] = rec end
  end
  local timed = false
  for _, rec in ipairs(list) do if rec.qualiBest then timed = true break end end
  if not timed then return nil end
  table.sort(list, function (a, b)
    if (a.qualiBest ~= nil) ~= (b.qualiBest ~= nil) then return a.qualiBest ~= nil end
    if a.qualiBest and a.qualiBest ~= b.qualiBest then return a.qualiBest < b.qualiBest end
    return (a.id or 0) < (b.id or 0)
  end)
  local rows = {}
  for i, rec in ipairs(list) do
    rows[i] = lapFields(entry(rec, { pos = i, status = rec.qualiBest and 'finished' or 'dns',
      driver = driver(rec), best_lap_ms = ms(rec.qualiBest), laps = rec.qualiLaps or 0 }), rec, 'quali')
  end
  return { kind = 'qualifying', name = 'Qualifying', rows = rows }
end

function M.build.race(data)
  local r = host.race
  local final = host.raceClassification()
  if #final == 0 then return nil end
  local pace = r.racePaceLapRun and 1 or 0
  local function lapsRun(rec)
    local n = host.lapsDone(rec) - pace
    return n > 0 and n or 0
  end
  local leaderLaps = 0
  for _, rec in ipairs(final) do leaderLaps = math.max(leaderLaps, lapsRun(rec)) end

  local rows = {}
  for i, rec in ipairs(final) do
    local status = rec.status == 'dsq' and 'dsq' or (rec.finishTime and 'finished' or 'dnf')
    local row = { pos = i, status = status, start = rec.gridPos, driver = driver(rec),
      laps = lapsRun(rec), laps_led = rec.lapsLed or 0, best_lap_ms = ms(rec.raceBest) }
    if status == 'finished' then
      row.race_time_ms = ms(host.flagTime(rec))
      row.laps_down = leaderLaps - row.laps
    else
      row.reason = clean(rec.outReason or (status == 'dsq' and 'Disqualified' or 'DNF'), 120)
      row.held_pos = rec.heldPos
    end
    local pen = (rec.penaltySeconds or 0) + (rec.pitStopPenalty or 0)
    if pen > 0 then row.penalty_ms = ms(pen) end
    row.class_pos = rec.class and rec.classPos or nil
    if (r.maxResets or -1) >= 0 then
      row.resets = { used = rec.resets or 0, allowed = r.maxResets, blocked = rec.resetsBlocked or 0 }
    end
    if r.jokerEnabled then row.joker = { taken = rec.jokerTaken or 0, lap = rec.jokerLap } end
    hitFields(row, 'race', rec)
    local pits = type(r.pitStopRun) == 'table' and r.pitStopRun.required or 0
    if pits > 0 then row.pit_stops = { made = rec.pitCounted or 0, required = pits } end
    rows[i] = lapFields(entry(rec, row), rec, 'race')
  end

  local kind, name = 'race', 'Race'
  if (r.heatCount or 0) > 0 then
    if (r.heatCurrent or 0) > 0 then
      kind, name = 'heat', 'Heat ' .. r.heatCurrent
    else
      kind, name = 'feature', 'Feature'
    end
  end
  local distance
  if r.pointToPoint then
    distance = { point_to_point = true }
  elseif r.raceMode == 'timed' then
    distance = { minutes = math.floor((r.raceTimeLimit or 0) / 60), plus_laps = 1 }
  elseif r.raceMode == 'endurance' then
    distance = { laps = host.raceDistance(), minutes = math.floor((r.raceTimeLimit or 0) / 60) }
  else
    distance = { laps = host.raceDistance() }
  end

  local awards, aw = host.sessionAwards(final), {}
  local p = host.players
  local fl = awards.fastestLapPid and p[awards.fastestLapPid]
  if fl and awards.fastestLapTime then
    aw.fastest_lap = { driver = driver(fl), lap_ms = ms(awards.fastestLapTime) }
  end
  local half = awards.halfWayPid and p[awards.halfWayPid]
  if half then aw.halfway_leader = { driver = driver(half), lap = awards.halfWayLap } end
  local hc = awards.hardChargerPid and p[awards.hardChargerPid]
  if hc then
    aw.hard_charger = { driver = driver(hc), from = awards.hardChargerFrom, to = awards.hardChargerTo }
  end

  local bw = r.hitsBest and r.hitsBest('race', final)
  if bw then
    aw.best_wrecker = { driver = driver(bw), hit_points = bw.hit.p, hits = bw.hit.n }
  end

  -- The inbox shows this name, so it is where a correction says it is one.
  if data.corrected then
    name = name .. ' (corrected' .. (data.corrected > 1 and ' ' .. data.corrected or '') .. ')'
  end

  local race = { kind = kind, name = name, heat = kind == 'heat' and r.heatCurrent or nil,
    distance = distance, laps_run = leaderLaps, ended = data.reason and clean(data.reason, 120) or nil,
    restart = data.restart == true or nil, cautions = (r.cautionCount or 0) > 0 and r.cautionCount or nil,
    rows = rows, awards = next(aw) and aw or nil }
  -- Qualifying rides with the race it set the grid for: a lone race, or the
  -- first heat. Later heats and the feature would only repeat it.
  local sessions = {}
  if kind == 'race' or (kind == 'heat' and r.heatCurrent == 1) then
    sessions[#sessions + 1] = qualiSession()
  end
  sessions[#sessions + 1] = race
  return sessions
end

function M.build.derby(data)
  local list = type(data.list) == 'table' and data.list or {}
  if #list == 0 then return nil end
  local rows = {}
  for i, rec in ipairs(list) do
    local result = rec.status == 'winner' and 'winner' or rec.status == 'alive' and 'survived'
      or 'eliminated'
    local row = { pos = i, status = 'finished', result = result, driver = driver(rec) }
    -- Decided on points, the winner may be a car that went out.
    if result == 'eliminated' or (result == 'winner' and rec.elimTime) then
      row.out_at_ms = ms(rec.elimTime)
      row.reason = rec.reason and clean(rec.reason, 80) or nil
    end
    hitFields(row, 'derby', rec)
    rows[i] = entry(rec, row)
  end
  -- Who wrecked whom, in the order the cars went.
  local r, byId, takedowns = host.race, {}, nil
  for _, rec in ipairs(list) do byId[rec.id] = rec end
  local last = r.hitsLast and r.hitsLast()
  for _, t in ipairs(last and last.kind == 'derby' and last.takedowns or {}) do
    if byId[t.by] and byId[t.victim] then
      takedowns = takedowns or {}
      takedowns[#takedowns + 1] = { driver = driver(byId[t.by]), victim = driver(byId[t.victim]),
        at_ms = ms(t.time), how = t.how }
    end
  end
  local top = r.hitsBest and r.hitsBest('derby', list)
  return { { kind = 'derby', name = 'Demo Derby', takedowns = takedowns,
    decided_on = last and last.kind == 'derby' and data.byPoints and 'points' or nil,
    awards = top and { most_lethal = { driver = driver(top), takedowns = top.hit.t, hit_points = top.hit.p } } or nil,
    arena = type(data.arena) == 'string' and clean(data.arena, 60) or nil,
    duration_ms = ms(data.duration), ended = data.reason and clean(data.reason, 120) or nil,
    rows = rows } }
end

function M.build.drag(data)
  local list = type(data.list) == 'table' and data.list or {}
  if #list == 0 then return nil end
  -- The cup's classification carries each entrant's account, in the same order.
  local who = type(data.classified) == 'table' and data.classified or {}
  local rows = {}
  for i, row in ipairs(list) do
    local e = who[i] and who[i].name == row.name and who[i] or { name = row.name }
    rows[i] = { pos = row.pos or i, status = 'finished', driver = driver(e),
      seed = row.seed, wins = row.wins or 0, losses = row.losses or 0, points = row.points,
      passes = row.passes, out_round = row.outRound,
      best_et_ms = ms(row.bestET), best_rt_ms = ms(row.bestRT),
      best_speed_mph = tonumber(row.bestSpeed) and math.floor(row.bestSpeed * 10 + 0.5) / 10 or nil }
  end
  return { { kind = 'drag', name = 'Drag tournament',
    format = type(data.format) == 'string' and data.format or nil,
    entrants = tonumber(data.entrants) or #list,
    ended = data.reason and clean(data.reason, 120) or nil, rows = rows } }
end

-- tonightId, as it was when the race was run: `data.post` is one table per race
-- (review.lua), and the next one may be loaded before this one is final.
local function raceId(data)
  local post = data.post
  if not post then return M.tonightId() end
  if post.prlmRace == nil then post.prlmRace = M.tonightId() or false end
  return post.prlmRace or nil
end

-- The whole file for one closed session: `sessions` from a builder.
function M.document(sessions, data)
  local map = host.getCurrentMap()
  local track = trackName()
  local name = serverName()
  return {
    schema = M.SCHEMA,
    generator = { name = 'Phoenix Race Manager', version = tostring(host.RM_BUILD) },
    server = name and { name = name } or nil,
    map = type(map) == 'string' and map or nil,
    map_name = type(map) == 'string' and clean(host.mapLabel(map), 60) or nil,
    layout = track and { name = clean(track, 60), point_to_point = host.race.pointToPoint == true }
      or nil,
    -- closedAt: when the race ended, for one sent once it is final.
    ended_at = iso(host.race.closedAt),
    results_file = type(data.name) == 'string' and data.name or nil,
    provisional = data.hold and not data.corrected or nil,
    corrected = data.corrected,
    -- Phase 4: the PRLM race this session was loaded from, so it arrives attached.
    prlm_race_id = raceId(data),
    sessions = sessions,
  }
end

-- The document without its laps, for a copy they make too big, or nil when it
-- has none. Takes them out of `doc`.
function M.trimmed(doc)
  for _, session in ipairs(doc.sessions) do
    for _, row in ipairs(session.rows or {}) do
      if row.lap_times_ms then doc.laps_trimmed = true end
      row.lap_times_ms, row.lap_marks, row.lap_places = nil, nil, nil
    end
  end
  return doc.laps_trimmed and doc or nil
end

-- ---------------------------------------------------------------------------
-- Sending: hosttools.lua's, one job at a time from the tick. The outbox is on disk; a file leaves it when PRLM
-- answers 2xx, or refuses it for good (moved to refused/ for a manual import).
-- ---------------------------------------------------------------------------
local function push()
  if host and host.pushAdmins then pcall(host.pushAdmins) end
end

local function tell(msg)
  print(msg)
  if host and host.tellAdmins then pcall(host.tellAdmins, msg) end
end

local function notice(pid, msg)
  if pid then
    MP.TriggerClientEvent(pid, 'RM_Notice', Util.JsonEncode({
      kind = 'session', msg = 'League Manager', sub = msg }))
  end
end

local HTTP = {
  [400] = 'the League Manager could not read the results',
  [401] = 'the League Manager refused the link key: it was revoked, or replaced. '
    .. 'Make a new link file in League Setup',
  [403] = 'the League Manager refused the link key',
  [404] = 'the League Manager has no such address: check the site in Data/prlm.json',
  [413] = 'the results are too large for the League Manager',
  [422] = 'the League Manager could not read the results',
  [429] = 'the League Manager asked for fewer sends',
}

-- nil for a send that landed, else why, whether trying again can help, and
-- whether the file can never go (refused for good).
function M.sendError(code, http, body)
  if code ~= 0 then
    return M.CURL[code] or ('the send failed (code ' .. tostring(code) .. ')'), M.AGAIN[code] == true, false
  end
  http = tonumber(http) or 0
  if http >= 200 and http < 300 then return nil end
  local msg = type(body) == 'string' and body:match('"error"%s*:%s*"([^"]*)"') or nil
  local why = (HTTP[http] or (http >= 500 and 'the League Manager is having trouble'
    or 'the League Manager refused the results'))
    .. ' (HTTP ' .. http .. ((msg and http ~= 401 and http ~= 404) and (': ' .. clean(msg, 120)) or '')
    .. ')'
  local again = http == 429 or http >= 500 or http == 0
  local never = http == 400 or http == 413 or http == 422
  return why, again, never
end

-- The review link PRLM answers with, if it is on the linked site.
local function reviewUrl(body, link)
  local url = type(body) == 'string' and body:match('"review_url"%s*:%s*"([^"]+)"') or nil
  if not url or not link then return nil end
  url = url:gsub('\\/', '/')
  if url:sub(1, #link.site + 1) ~= link.site .. '/' or url:find('[%s"<>]') or #url > 300 then
    return nil
  end
  return url
end

local timerOn, timerOff

local function outboxCount() return #listed(outboxDir()) end

-- A ping (Test) has answered.
local function pinged(job, why, body)
  local league = type(body) == 'string' and body:match('"name"%s*:%s*"([^"]*)"') or nil
  M.checked = { ok = why == nil, at = os.time(), error = why,
    league = league and clean(league, 80) or nil }
  if why then
    print('[PhoenixRM] League Manager: the test failed: ' .. why)
    notice(job.notify, 'Test failed: ' .. why .. '.')
  else
    print('[PhoenixRM] League Manager: the test reached ' .. tostring(M.checked.league))
    notice(job.notify, 'Linked to ' .. (M.checked.league or 'the League Manager') .. '.')
  end
  push()
end

-- The race a loaded "tonight" names, while it is fresh: results the server
-- sends carry it, and arrive in the League Manager with that race chosen.
function M.tonightId()
  local t = M.tonight
  if not t or os.time() - (t.at or 0) > M.TONIGHT_HOURS * 3600 then return nil end
  return t.id
end

-- GET /api/v1/prm/tonight has answered.
local function loadedTonight(job, why, body)
  if not why then
    local parsed, doc = false, nil
    if type(body) == 'string' then parsed, doc = pcall(host.jsonParse, body) end
    if not parsed then doc = nil end
    local race = type(doc) == 'table' and type(doc.race) == 'table' and doc.race or nil
    local id = race and type(race.id) == 'string' and race.id or nil
    if type(doc) ~= 'table' then
      why = 'the League Manager answered with something unreadable'
    elseif not race then
      M.tonight = nil
      local link = M.link()
      notice(job.notify, 'The League Manager has no BeamNG race coming up for '
        .. (link and link.league.name or 'this league') .. '.')
      return push()
    elseif not id or not id:match('^[%w_%-]+$') or #id > 64 then
      why = 'the League Manager named its race oddly'
    else
      local function opt(v, max)
        local c = type(v) == 'string' and clean(v, max) or ''
        return c ~= '' and c or nil
      end
      M.tonight = {
        id = id, at = os.time(),
        name = opt(race.name, 60) or 'Race', track = opt(race.track, 60),
        date = opt(race.date, 10), season = opt(race.season, 60), series = opt(race.series, 60),
        heats = race.heat_format == true or nil,
        entered = type(doc.entries) == 'table' and #doc.entries or 0,
      }
      print('[PhoenixRM] League Manager: tonight is ' .. M.tonight.name
        .. (M.tonight.track and (' at ' .. M.tonight.track) or '')
        .. (M.tonight.date and (' (' .. M.tonight.date .. ')') or '')
        .. ', ' .. M.tonight.entered .. ' entered')
      notice(job.notify, 'Results will go to ' .. M.tonight.name
        .. (M.tonight.date and (' (' .. M.tonight.date .. ')') or '') .. '.')
      return push()
    end
  end
  print('[PhoenixRM] League Manager: could not load tonight\'s race: ' .. why)
  notice(job.notify, 'Could not load tonight\'s race: ' .. why .. '.')
  push()
end

local function sent(job, why, again, never, body)
  local link = M.link()
  local name = job.name
  if not why then
    os.remove(at(outboxDir() .. '/' .. name))
    M.tries[name] = nil
    local url = reviewUrl(body, link)
    M.last = { ok = true, what = job.what, at = os.time(), url = url }
    tell('[PhoenixRM] ' .. job.what:gsub('^%l', string.upper) .. ' sent to '
      .. (link and link.league.name or 'the League Manager')
      .. (url and (': review them at ' .. url) or '.'))
    return push()
  end
  local t = M.tries[name] or { n = 0 }
  t.n = t.n + 1
  M.tries[name] = t
  if never then
    -- Kept for a manual import (Smart Import takes the file), never sent again.
    host.makeDirectory(at(refusedDir()))
    local data = readFile(at(outboxDir() .. '/' .. name))
    if data then writeFile(at(refusedDir() .. '/' .. name), data) end
    os.remove(at(outboxDir() .. '/' .. name))
    M.tries[name] = nil
    M.last = { ok = false, what = job.what, at = os.time(), error = why }
    tell('[PhoenixRM] League Manager: the ' .. job.what .. ' were not sent: ' .. why
      .. '. The file is kept in Data/prlm/refused for Smart Import.')
    return push()
  end
  if again and t.n < M.TRIES then
    local delay = M.WAIT[t.n] or 120
    t.notBefore = os.time() + delay
    print('[PhoenixRM] League Manager: ' .. why .. '; trying the ' .. job.what .. ' again in '
      .. delay .. 's')
    return push()
  end
  M.stalled = true
  M.last = { ok = false, what = job.what, at = os.time(), error = why }
  tell('[PhoenixRM] League Manager: the ' .. job.what .. ' were not sent (' .. why
    .. '). They wait on the server: Retry is on the Admin tab.')
  push()
end

local function poll()
  local job = M.job
  local dir = jobDir()
  local text = readFile(at(dir .. '/send.done'))
  local code = text and tonumber(text:match('%d+'))
  if not code then
    if os.time() - job.started <= M.SECONDS + 30 then return end
    M.job = nil
    M.clearJob()
    local why = 'no answer after ' .. (M.SECONDS + 30) .. ' seconds'
    if job.kind == 'ping' then return pinged(job, why) end
    if job.kind == 'tonight' then return loadedTonight(job, why) end
    return sent(job, why, true, false)
  end
  M.job = nil
  local http = readFile(at(dir .. '/send.code'))
  local body = readFile(at(dir .. '/send.resp'))
  M.clearJob()
  local why, again, never = M.sendError(code, http and http:match('%d+'), body)
  if job.kind == 'ping' then return pinged(job, why, body) end
  if job.kind == 'tonight' then return loadedTonight(job, why, body) end
  sent(job, why, again, never, body)
end

-- The oldest outbox file whose wait is over, or nil.
local function nextFile()
  local now = os.time()
  for _, name in ipairs(listed(outboxDir())) do
    local t = M.tries[name]
    if not t or (t.n < M.TRIES and now >= (t.notBefore or 0)) then return name end
  end
  return nil
end

local function whatOf(name)
  if name:find('corrected_', 1, true) then return 'corrected race results' end
  if name:find('derby', 1, true) then return 'derby results' end
  if name:find('drag', 1, true) then return 'drag results' end
  return 'race results'
end

function M.tick()
  if M.job then return poll() end
  local link = M.link()
  if not link or not M.online() then return timerOff() end
  if M.pingWanted then
    local pid = M.pingWanted
    M.pingWanted = nil
    local ok, why = M.start({ kind = 'ping', what = 'test', notify = pid }, link)
    if not ok then pinged({ notify = pid }, why) end
    return push()
  end
  if M.tonightWanted then
    local pid = M.tonightWanted
    M.tonightWanted = nil
    local ok, why = M.start({ kind = 'tonight', what = 'tonight', notify = pid }, link)
    if not ok then loadedTonight({ notify = pid }, why) end
    return push()
  end
  if M.stalled then return timerOff() end
  local name = nextFile()
  if not name then
    -- Waiting out a retry delay keeps the timer; an empty outbox stops it.
    for _, t in pairs(M.tries) do if t.n < M.TRIES then return end end
    return timerOff()
  end
  local body = readFile(at(outboxDir() .. '/' .. name))
  if not body then
    M.tries[name] = nil
    return
  end
  local ok, why = M.start({ kind = 'send', name = name, what = whatOf(name), body = body }, link)
  if not ok then sent({ kind = 'send', name = name, what = whatOf(name) }, why, false, false) end
  push()
end

timerOn = function ()
  if M.ticking then return end
  M.ticking = true
  MP.CreateEventTimer('RM_PrlmTick', 1000)
end

timerOff = function ()
  if not M.ticking then return end
  M.ticking = false
  MP.CancelEventTimer('RM_PrlmTick')
end

-- Into the outbox, under a name that sorts by when it was made.
local seq = 0
function M.enqueue(name, text)
  if outboxCount() >= M.MAX_OUTBOX then
    tell('[PhoenixRM] League Manager: ' .. M.MAX_OUTBOX .. ' results are already waiting to '
      .. 'send, so these are not queued. They are on the admins\' PCs if Save results is on.')
    return false
  end
  host.makeDirectory(at(baseDir()))
  host.makeDirectory(at(outboxDir()))
  seq = seq + 1
  local file = string.format('%d_%03d_%s', os.time(), seq % 1000, name)
  if not writeFile(at(outboxDir() .. '/' .. file), text) then
    tell('[PhoenixRM] League Manager: could not write to ' .. outboxDir()
      .. ', so these results are not sent.')
    return false
  end
  M.stalled = false
  timerOn()
  push()
  return true
end

-- ---------------------------------------------------------------------------
-- From main.lua, derby.lua and drag.lua as each session closes: `kind` is
-- race, derby or drag; `data` what that kind's builder reads, plus `name`
-- (the text results' name) and `file` (its path on the server, if saved
-- there). True when the results were kept somewhere by this: on the server,
-- on an admin's PC, or on their way to PRLM. A race also brings `hold` while it
-- may still change, `corrected`, the number of the correction, and `post`.
-- ---------------------------------------------------------------------------
-- The file this race left in held/: a newer version replaces it. One from
-- before a restart is not touched (M.warm).
local held = nil
local function release()
  if held then os.remove(at(heldDir() .. '/' .. held)) end
  held = nil
end

function M.session(kind, data)
  local link = M.link()
  if not link or not M.build[kind] then return false end
  data = data or {}
  local sessions = M.build[kind](data)
  if not sessions or #sessions == 0 then return false end
  local doc = M.document(sessions, data)
  local text = host.jsonStringify(doc)
  local short = M.trimmed(doc)
  local brief = short and host.jsonStringify(short)
  local base = type(data.name) == 'string' and data.name:gsub('%.txt$', '')
    or os.date((kind == 'race' and '' or (kind .. '_')) .. 'results_%Y-%m-%d_%H-%M-%S')
  -- A name of its own: the feed's page keeps track of what it sent by name.
  if data.corrected then
    base = 'corrected_' .. base .. (data.corrected > 1 and '_' .. data.corrected or '')
  end
  local name = base .. '.json'
  local kept = false
  -- 1. Beside the text file on the server.
  if type(data.file) == 'string' and data.file:match('%.txt$') then
    if writeFile(data.file:gsub('%.txt$', '.json'), text) then kept = true end
  end
  if kind == 'race' then release() end
  if data.hold then
    host.makeDirectory(at(baseDir()))
    host.makeDirectory(at(heldDir()))
    held = name
    return writeFile(at(heldDir() .. '/' .. name), text) or kept
  end
  -- 2. The admins' PCs: with the text copy, and always while the server
  -- cannot send it itself (the feed's League Manager page sends it from there).
  if host.CFG.copyResultsToAdmins or not M.online() then
    local n = host.sendToAdmins and host.sendToAdmins(name, text, brief) or 0
    if (n or 0) > 0 then kept = true end
  end
  -- 3. To PRLM, from the outbox.
  if M.online() then
    if #text > M.MAX_BYTES and brief then text = brief end
    if #text > M.MAX_BYTES then
      tell('[PhoenixRM] League Manager: these results are too large to send (' .. #text
        .. ' bytes). Import the .json file in Smart Import instead.')
    elseif M.enqueue(name, text) then
      kept = true
    end
  end
  return kept
end

-- ---------------------------------------------------------------------------
-- The panel. prmLeague rides each admin's own RM_Update, and only on a linked
-- server: a league that does not use PRLM has no row.
-- ---------------------------------------------------------------------------
function M.snapshot(pid)
  local link, why = M.link()
  if not link and not why then return nil end
  if not link then return { error = why .. '.', canTest = false } end
  local queued = outboxCount()
  return {
    league   = link.league.name,
    label    = link.label,
    site     = link.site,
    hint     = M.hint(link.key),
    online   = M.online(),
    queued   = queued,
    sending  = M.job ~= nil and M.job.kind == 'send' or nil,
    testing  = (M.job ~= nil and M.job.kind == 'ping') or M.pingWanted ~= nil or nil,
    stalled  = (M.stalled and queued > 0) or nil,
    last     = M.last,
    checked  = M.checked,
    canTest  = host.isFull(pid) == true and M.online(),
    refused  = #listed(refusedDir()),
    loading  = (M.job ~= nil and M.job.kind == 'tonight') or M.tonightWanted ~= nil or nil,
    tonight  = M.tonightId() and {
      name = M.tonight.name, track = M.tonight.track, date = M.tonight.date,
      season = M.tonight.season, series = M.tonight.series, entered = M.tonight.entered,
      heats = M.tonight.heats,
    } or nil,
  }
end

local function refuse(pid, msg)
  notice(pid, msg)
  push()
end

-- The admin tier's: it uses the key.
function M.test(pid)
  if not host.requireFull(pid) then return end
  local link, why = M.link()
  if not link then return refuse(pid, why or 'This server is not linked to a league.') end
  if not M.online() then
    return refuse(pid, 'This server does not go online by itself (Online features). '
      .. 'The League Manager page on the feed sends from your PC instead.')
  end
  M.pingWanted = pid
  timerOn()
  push()
end

-- The admin tier's, like Test: asks the League Manager for tonight's race, so
-- what this server sends arrives with that race chosen (and, where the league
-- saves automatically, can save itself).
function M.loadTonight(pid)
  if not host.requireFull(pid) then return end
  local link, why = M.link()
  if not link then return refuse(pid, why or 'This server is not linked to a league.') end
  if not M.online() then
    return refuse(pid, 'This server does not go online by itself (Online features). '
      .. 'The League Manager page on the feed loads tonight\'s race from your PC instead.')
  end
  M.tonightWanted = pid
  timerOn()
  push()
end

function M.clearTonight(pid)
  if not host.requireFull(pid) then return end
  M.tonight = nil
  notice(pid, 'Results go to the League Manager\'s inbox without a race chosen.')
  push()
end

-- Either tier: it sends what is already waiting, nothing new.
function M.retry(pid)
  if not host.requireAuth(pid) then return end
  if not M.link() or not M.online() then return push() end
  M.stalled = false
  M.tries = {}
  timerOn()
  push()
end

-- At boot: clear what a send left behind (send.cfg holds the key), drop
-- outbox files past their week, say whether this server is linked, and send
-- what waited over the restart.
function M.warm()
  for _, name in ipairs(listed(jobDir())) do os.remove(at(jobDir() .. '/' .. name)) end
  M.clearJob()
  local link, why = M.link()
  if not link then
    if why then print('[PhoenixRM] League Manager: ' .. why) end
    return
  end
  local old = os.time() - M.KEEP_DAYS * 86400
  for _, name in ipairs(listed(outboxDir())) do
    local made = tonumber(name:match('^(%d+)_'))
    if made and made < old then
      os.remove(at(outboxDir() .. '/' .. name))
      print('[PhoenixRM] League Manager: dropped ' .. name .. ', unsent for '
        .. M.KEEP_DAYS .. ' days')
    end
  end
  -- Results that were still provisional when the server went down stand as they
  -- were. With nobody here yet to hand them to, a server that does not send
  -- leaves them where they are.
  for _, name in ipairs(listed(heldDir())) do
    if M.online() then
      local text = readFile(at(heldDir() .. '/' .. name))
      if text and M.enqueue(name, text) then os.remove(at(heldDir() .. '/' .. name)) end
    else
      print('[PhoenixRM] League Manager: ' .. name .. ' was not sent before the restart. It is in '
        .. heldDir() .. ' for Smart Import.')
    end
  end
  local waiting = outboxCount()
  print('[PhoenixRM] League Manager: linked to ' .. link.league.name
    .. (link.label and (' (' .. link.label .. ')') or '') .. ', key ' .. M.hint(link.key)
    .. (M.online() and '' or '. This server does not go online by itself, so results go to '
      .. 'the admins\' PCs for the feed\'s League Manager page to send')
    .. (waiting > 0 and ('; ' .. waiting .. ' result file(s) waiting to send') or ''))
  if waiting > 0 and M.online() then timerOn() end
end

-- The RM_Prlm* globals, installed here and not at file scope: see the top.
function M.init(h)
  host = h
  M.host = h
  function RM_onPrlmTest(pid) M.test(pid) end
  function RM_onPrlmRetry(pid) M.retry(pid) end
  function RM_onPrlmTonight(pid) M.loadTonight(pid) end
  function RM_onPrlmTonightClear(pid) M.clearTonight(pid) end
  function RM_PrlmTick() M.tick() end
end

-- The half that sends, when this install has it.
local haveTools, tools = pcall(require, 'hosttools')
if haveTools and type(tools) == 'table' and tools.prlm then
  tools.prlm(M, { at = at, jobDir = jobDir, baseDir = baseDir, writeFile = writeFile })
end

return M
