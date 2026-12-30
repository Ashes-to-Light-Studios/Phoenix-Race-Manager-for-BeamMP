-- PhoenixRM: DISCORD, an optional add-on that posts results to a channel through a
-- webhook (docs/ARCHITECTURE.md). Nothing depends on it: without this file, or with
-- onlineFeatures off or no webhook set, nothing starts a process or touches the
-- network.
--
-- THE WEBHOOK URL IS A SECRET: whoever holds it can post to the channel. It is never
-- sent to a client and never printed; the panel sees the last digits of its id. Only
-- a URL that passes checkWebhook is stored, so nothing an admin types reaches a
-- shell, and curl reads it from a config file: any user on a Linux host can read a
-- command line.
--
-- A post is BUILT when the session ends, so it is a snapshot, and SENT from the tick,
-- one at a time, by curl in a process of its own that leaves a .done file.
--
-- A RACE'S POST IS EDITED when its results become final or are ruled on afterwards
-- (review.lua): `data.post` keeps which message it became.
--
-- ON A PHOENIXMP SERVER the server sends the post itself (websend.lua): no process, no
-- files, and its owner says which sites it may reach.
--
-- NOTHING GLOBAL AT FILE SCOPE: the RM_Discord* handlers come from init().

local M = {}
local host
local disk = require('disk')
local web = require('websend')
-- Not require(): a hosted install has no hosttools.lua, and a copy of this file
-- left there by a full one must still run on its own without an error.
local haveTools, tools = pcall(require, 'hosttools')
if not haveTools then tools = {} end

local IS_WINDOWS = package.config:sub(1, 1) == '\\'

M.FILE        = 'discord.json'
M.SECONDS     = 30          -- curl's limit for one post
M.MAX_QUEUE   = 10
M.TRIES       = 3           -- for a post Discord asked to slow down, or that never connected
M.WAIT        = { 10, 30 }  -- seconds before the second and third try
M.ROWS        = 20          -- table rows in a post; the attached file has the rest
M.MAX_ATTACH  = 1024 * 1024

-- Relative to the server's working directory. Tests point these at scratch.
M.paths = { root = '', data = 'Resources/Server/PhoenixRM Server/Data' }

-- Process calls, as a table so the tests can stand in for them.
M.sys = { popen = io.popen, execute = os.execute }

-- Every post carries this name and avatar, so it does not show the webhook's
-- own (Discord names a new one "Captain Hook"). useWebhookName in discord.json
-- leaves them out. The avatar must be a public URL, and Discord caches it by
-- URL: a new picture needs a new file name, not a replaced file.
M.NAME   = 'Phoenix Race Manager'
M.AVATAR = 'https://phoenixracemanager.com/favicon.png'

M.KINDS = { 'race', 'quali', 'derby', 'drag' }
local DEFAULT_POST = { race = true, quali = false, derby = true, drag = true }

local COLOR = { race = 0xF39C12, quali = 0x3498DB, derby = 0xE74C3C, drag = 0x2ECC71,
                test = 0x95A5A6 }

-- A game host cut a server off the internet after it fetched on its own, every
-- join refused until a restart (update.lua, M.online). A post is the same curl.
function M.online()
  return web.on() or (host ~= nil and host.CFG ~= nil and host.CFG.onlineFeatures == true)
end
M.OFF = 'Discord posts are off on this server (Online features on the Admin tab, '
  .. 'or onlineFeatures in config.json)'

M.queue  = {}
M.job    = nil   -- the post curl is sending
M.last   = nil   -- { ok, what, at, error }: the last post that finished
M.failed = nil   -- the last post that gave up, for Retry
M.build  = {}

-- ---------------------------------------------------------------------------
-- Files
-- ---------------------------------------------------------------------------
local function at(p) return disk.under(M.paths.root, p) end

local function cfgPath() return M.paths.data .. '/' .. M.FILE end
local function jobDir() return M.paths.data .. '/discord' end

-- ---------------------------------------------------------------------------
-- Text
-- ---------------------------------------------------------------------------
-- Printable, valid UTF-8, at most `max` characters. A driver's name is their
-- own typing, and Discord refuses a post with a broken byte in it.
local function clean(s, max)
  s = tostring(s or ''):gsub('[%z\1-\31\127]', ' ')
  if not utf8.len(s) then s = s:gsub('[\128-\255]', '?') end
  s = s:gsub('^%s+', ''):gsub('%s+$', '')
  if max and utf8.len(s) > max then
    s = s:sub(1, utf8.offset(s, max) - 1) .. '\u{2026}'
  end
  return s
end
M.clean = clean

-- Outside a code block: a name like *Bob* or [x](y) stays a name.
local function md(s, max)
  return (clean(s, max):gsub('[\\%*_~|`>%[%]%(%)#%-<:]', '\\%0'))
end

-- Inside one only a backtick can break out.
local function code(s, max) return (clean(s, max):gsub('`', "'")) end

-- Widths count characters, not bytes, or an accented name pushes its row out.
local function padTo(s, w)
  local n = utf8.len(s) or #s
  return n < w and (s .. string.rep(' ', w - n)) or s
end

local function grid(head, rows, widths)
  local function line(cells)
    local out = {}
    for i = 1, #widths do
      local s = code(cells[i] or '', widths[i])
      out[i] = i < #widths and padTo(s, widths[i]) or s
    end
    return (table.concat(out, ' '):gsub('%s+$', ''))
  end
  local lines = { line(head) }
  for i = 1, math.min(#rows, M.ROWS) do lines[#lines + 1] = line(rows[i]) end
  return '```\n' .. table.concat(lines, '\n') .. '\n```'
end

local function capital(s)
  s = clean(s, 200)
  return (s:gsub('^%l', string.upper))
end

local function mmss(t)
  t = tonumber(t)
  if not t then return '-' end
  local m = math.floor(t / 60)
  return string.format('%d:%02d', m, math.floor(t - m * 60))
end

local function secs(t)
  t = tonumber(t)
  return t and string.format('%.3f', t) or '-'
end

local function lap(t) return t and host.fmtLap(t) or '-' end

-- ---------------------------------------------------------------------------
-- The webhook
-- ---------------------------------------------------------------------------
local HOSTS = { ['discord.com'] = true, ['discordapp.com'] = true,
                ['ptb.discord.com'] = true, ['canary.discord.com'] = true }

-- The URL rebuilt from its checked parts, or nil. Copy Webhook URL gives
-- https://discord.com/api/webhooks/<id>/<token>; ?thread_id= posts into a
-- forum post or thread.
function M.checkWebhook(url)
  if type(url) ~= 'string' or #url > 300 then return nil end
  url = url:gsub('^%s+', ''):gsub('%s+$', '')
  local site, ver, id, token, rest =
    url:match('^https://([%w%.]+)/api/(v?%d*/?)webhooks/(%d+)/([%w_%-]+)(.*)$')
  if not site or not HOSTS[site:lower()] then return nil end
  if ver ~= '' and not ver:match('^v%d+/$') then return nil end
  if #id > 25 or #token < 20 or #token > 100 then return nil end
  local thread = rest:match('^%?thread_id=(%d+)$')
  if rest ~= '' and not (thread and #thread <= 25) then return nil end
  return 'https://' .. site:lower() .. '/api/webhooks/' .. id .. '/' .. token
    .. (thread and ('?thread_id=' .. thread) or '')
end

-- What the panel and the log show: the last digits of the id, never the token.
function M.hint(url)
  local id = type(url) == 'string' and url:match('/webhooks/(%d+)/')
  return id and ('\u{2026}' .. id:sub(-4)) or nil
end

-- ---------------------------------------------------------------------------
-- Settings: Data/discord.json, read on every use so a hand edit applies to
-- the next post. A file that does not parse posts nothing and is never
-- written over.
-- ---------------------------------------------------------------------------
local warnedText = nil

function M.config()
  local cfg = { post = {}, attach = true, useWebhookName = false }
  for k, v in pairs(DEFAULT_POST) do cfg.post[k] = v end
  local text = disk.read(at(cfgPath()))
  if not text then return cfg, true end
  local ok, data = pcall(host.jsonParse, text)
  if not ok or type(data) ~= 'table' then
    if warnedText ~= text then
      warnedText = text
      print('[PhoenixRM] Could not parse ' .. cfgPath() .. ': nothing is posted to Discord '
        .. 'until it is fixed. It is left exactly as it is.')
    end
    return cfg, false
  end
  if type(data.webhook) == 'string' and data.webhook ~= '' then
    cfg.webhook = M.checkWebhook(data.webhook)
    if not cfg.webhook and warnedText ~= text then
      warnedText = text
      print('[PhoenixRM] The webhook in ' .. cfgPath() .. ' is not a Discord webhook URL, '
        .. 'so nothing is posted to Discord')
    end
  end
  for _, k in ipairs(M.KINDS) do
    if type(data.post) == 'table' and type(data.post[k]) == 'boolean' then
      cfg.post[k] = data.post[k]
    end
  end
  if type(data.attach) == 'boolean' then cfg.attach = data.attach end
  if type(data.useWebhookName) == 'boolean' then cfg.useWebhookName = data.useWebhookName end
  return cfg, true
end

local function save(cfg)
  host.makeDirectory(at(M.paths.data))
  local status = host.writeFile(at(cfgPath()), host.jsonStringify({
    webhook = cfg.webhook or '', post = cfg.post, attach = cfg.attach,
    useWebhookName = cfg.useWebhookName }))
  return status ~= nil and status ~= false
end

-- ---------------------------------------------------------------------------
-- Posts. Each builder returns { what, embed, file } or nil for nothing to say.
-- ---------------------------------------------------------------------------
local function serverName()
  if not (MP.Settings and MP.Settings.Name ~= nil) then return nil end
  local ok, name = pcall(MP.Get, MP.Settings.Name)
  if not ok or type(name) ~= 'string' then return nil end
  name = clean(name:gsub('%^%w', ''), 60)
  return name ~= '' and name or nil
end

local function footer(note)
  local parts = {}
  if note and note ~= '' then parts[#parts + 1] = capital(note) end
  local name = serverName()
  if name then parts[#parts + 1] = name end
  parts[#parts + 1] = 'Phoenix Race Manager v' .. tostring(host.RM_BUILD)
  return { text = clean(table.concat(parts, ' \u{00B7} '), 2000) }
end

-- Each line is cleaned as it is built; clean() here would take the newlines.
local function embed(kind, title, lines, fields, note)
  local text = table.concat(lines, '\n')
  if (utf8.len(text) or 0) > 4000 then text = text:sub(1, utf8.offset(text, 3990) - 1) .. '\n```' end
  return {
    title = clean(title, 250), color = COLOR[kind], description = text,
    fields = fields or {}, footer = footer(note),
    -- closedAt: when the race ended, for one posted again (review.lua).
    timestamp = os.date('!%Y-%m-%dT%H:%M:%SZ', host.race.closedAt),
  }
end

local function addField(fields, name, value)
  if value and value ~= '' then
    fields[#fields + 1] = { name = name, value = clean(value, 1000), inline = true }
  end
end

local function trackName()
  local layout = host.race.layout
  return type(layout) == 'table' and type(layout.name) == 'string' and layout.name or nil
end

local function where(name)
  local map = host.mapLabel(host.getCurrentMap())
  return name and ('**' .. md(name, 60) .. '** on ' .. md(map, 60)) or ('On ' .. md(map, 60))
end

-- The rows past M.ROWS are in the results file: attached to the post, saved
-- on the server, or neither (the admin panel's Save results row is off).
local function more(rows, data)
  local extra = #rows - M.ROWS
  if extra <= 0 then return nil end
  local where = data.attached and ' in the results file attached'
    or data.file and ' in the results file on the server' or ''
  return string.format('and %d more%s', extra, where)
end

local function sessionTitle(base)
  local r = host.race
  if (r.heatCount or 0) > 0 then
    if (r.heatCurrent or 0) > 0 then return 'Heat ' .. r.heatCurrent .. ' results' end
    return 'Feature results'
  end
  return base
end

function M.build.race(data)
  local final = host.raceClassification()
  if #final == 0 then return nil end
  local r = host.race
  local pace = r.racePaceLapRun and 1 or 0
  local function lapsRun(rec)
    local n = host.lapsDone(rec) - pace
    return n > 0 and n or 0
  end
  local leaderLaps = 0
  for _, rec in ipairs(final) do leaderLaps = math.max(leaderLaps, lapsRun(rec)) end

  local winner = final[1].finishTime and final[1].status ~= 'dsq' and final[1] or nil
  -- The classified time: the flag plus every penalty on it, checkpoint skips
  -- and missed pit stops, which is what put the order in this order.
  local function flagTime(rec)
    return rec.finishTime + (rec.penaltySeconds or 0) + (rec.pitStopPenalty or 0)
  end
  local rows = {}
  -- A Cut column only when a lap was: a plain race posts as always.
  local cuts = false
  for _, rec in ipairs(final) do cuts = cuts or (rec.cutLaps or 0) > 0 end
  -- Room for a penalty note when one is shown (the cell is cut at its width).
  local timeW = 10
  for i, rec in ipairs(final) do
    local pos, time
    if rec.status == 'dsq' then
      pos, time = 'DSQ', 'DSQ'
    elseif rec.finishTime then
      pos = 'P' .. i
      local down = leaderLaps - lapsRun(rec)
      if down > 0 then
        time = '+' .. down .. (down == 1 and ' lap' or ' laps')
      elseif winner and rec ~= winner then
        local gap = flagTime(rec) - flagTime(winner)
        time = '+' .. (gap >= 60 and host.fmtLap(gap) or string.format('%.3f', gap))
      else
        time = host.fmtLap(flagTime(rec))
      end
      -- Said as the results file says it (penalties.note): every time
      -- penalty as one total, checkpoint skips and missed pit stops added up.
      local pen, pit = rec.penaltySeconds or 0, rec.pitStopPenalty or 0
      local note
      if pen > 0 and pit > 0 then
        note = string.format('(+%.1fs pen incl. %.1fs pit)', pen + pit, pit)
      elseif pen > 0 then
        note = string.format('(+%.1fs pen)', pen)
      elseif pit > 0 then
        note = string.format('(+%.1fs pit)', pit)
      end
      if note then
        time = time .. ' ' .. note
        timeW = math.max(timeW, #time)
      end
    else
      pos, time = 'DNF', 'DNF'
    end
    rows[i] = { pos, host.displayName(rec), lap(rec.raceBest), time }
    if cuts then table.insert(rows[i], 4, (rec.cutLaps or 0) > 0 and tostring(rec.cutLaps) or '-') end
  end

  local lines = { string.format('%s \u{00B7} %s \u{00B7} %d driver%s', where(trackName()),
    host.raceLength(), #final, #final == 1 and '' or 's') }
  lines[#lines + 1] = cuts and grid({ 'Pos', 'Driver', 'Best', 'Cut', 'Time' }, rows, { 4, 18, 9, 3, timeW })
    or grid({ 'Pos', 'Driver', 'Best', 'Time' }, rows, { 4, 18, 9, timeW })
  lines[#lines + 1] = more(rows, data)
  if cuts then lines[#lines + 1] = 'Cut: laps completed that set no time, for a track cut.' end

  local fields = {}
  local awards = host.sessionAwards(final)
  local players = host.players
  local fastest = awards.fastestLapPid and players[awards.fastestLapPid] or nil
  local pole = host.qualiClassification()[1]
  local hc = awards.hardChargerPid and players[awards.hardChargerPid] or nil
  addField(fields, 'Winner', winner and md(host.displayName(winner), 40))
  addField(fields, 'Fastest lap', fastest and awards.fastestLapTime
    and (md(host.displayName(fastest), 40) .. ' ' .. host.fmtLap(awards.fastestLapTime)))
  addField(fields, 'Pole', pole and pole.qualiBest
    and (md(host.displayName(pole), 40) .. ' ' .. host.fmtLap(pole.qualiBest)))
  addField(fields, 'Hard charger', hc and string.format('%s P%d \u{2192} P%d',
    md(host.displayName(hc), 40), awards.hardChargerFrom, awards.hardChargerTo))

  -- Race control's rulings since the flag, a line each. A field holds 1024.
  local after, room = {}, 950
  for i, line in ipairs(data.after or {}) do
    local s = md(line, 90)
    room = room - utf8.len(s) - 1
    if room < 0 then after[i] = string.format('and %d more', #data.after - i + 1) break end
    after[i] = s
  end
  if #after > 0 then
    fields[#fields + 1] = { name = 'After the race', value = table.concat(after, '\n'), inline = false }
  end
  if data.ends then
    -- <t:> shows each reader their own clock.
    fields[#fields + 1] = { name = 'Provisional', inline = false,
      value = string.format('Race control may change these results until <t:%d:t>.', data.ends) }
  end

  local title = sessionTitle('Race results')
  return { what = title:lower(), file = data.file,
    embed = embed('race', title .. (data.standing and ' (' .. data.standing .. ')' or ''), lines, fields,
      data.reason) }
end

-- By best lap, not qualiClassification: until Generate Grid, gridPos is the
-- slot each car STARTED qualifying from.
function M.build.quali(data)
  local list = {}
  for _, rec in pairs(host.players) do
    if rec.qualiBest or (rec.qualiLaps or 0) > 0 then list[#list + 1] = rec end
  end
  table.sort(list, function (a, b)
    if (a.qualiBest ~= nil) ~= (b.qualiBest ~= nil) then return a.qualiBest ~= nil end
    if a.qualiBest and a.qualiBest ~= b.qualiBest then return a.qualiBest < b.qualiBest end
    return (a.id or 0) < (b.id or 0)
  end)
  local rows, lapsW = {}, 4
  local pole = list[1] and list[1].qualiBest and list[1] or nil
  for i, rec in ipairs(list) do
    local laps, cut = tostring(rec.qualiLaps or 0), rec.qualiCutLaps or 0
    -- Completed, and set no time.
    if cut > 0 then laps = string.format('%s (%d cut)', laps, cut) end
    lapsW = math.max(lapsW, #laps)
    rows[i] = { 'P' .. i, host.displayName(rec), lap(rec.qualiBest), laps }
  end
  if #rows == 0 then return nil end
  local lines = { string.format('%s \u{00B7} %d driver%s', where(trackName()),
    #rows, #rows == 1 and '' or 's') }
  lines[#lines + 1] = grid({ 'Pos', 'Driver', 'Best', 'Laps' }, rows, { 4, 18, 9, lapsW })
  lines[#lines + 1] = more(rows, {})
  local fields = {}
  addField(fields, 'Pole', pole and (md(host.displayName(pole), 40) .. ' ' .. lap(pole.qualiBest)))
  return { what = 'qualifying results',
    embed = embed('quali', 'Qualifying results', lines, fields, data.reason) }
end

function M.build.derby(data)
  local list = type(data.list) == 'table' and data.list or {}
  if #list == 0 then return nil end
  local rows = {}
  for i, rec in ipairs(list) do
    local result, out
    if rec.status == 'winner' then
      result, out = 'WINNER', rec.elimTime and mmss(rec.elimTime) or 'survived'
    elseif rec.status == 'alive' then
      result, out = 'Running', '-'
    else
      result, out = rec.reason or 'Out', mmss(rec.elimTime)
    end
    rows[i] = { 'P' .. i, host.displayName(rec), result, out }
  end
  local lines = { string.format('%s \u{00B7} %s \u{00B7} %d driver%s',
    where(type(data.arena) == 'string' and data.arena or nil), mmss(data.duration),
    #list, #list == 1 and '' or 's') }
  lines[#lines + 1] = grid({ 'Pos', 'Driver', 'Result', 'Out at' }, rows, { 4, 18, 16, 8 })
  lines[#lines + 1] = more(rows, data)
  local fields = {}
  addField(fields, 'Winner', type(data.winner) == 'string' and md(data.winner, 40) or nil)
  return { what = 'derby results', file = data.file,
    embed = embed('derby', 'Demo derby results', lines, fields, data.reason) }
end

local DRAG_FORMAT = { single = 'Single elimination', double = 'Double elimination',
                      points = 'Points shootout' }

function M.build.drag(data)
  local list = type(data.list) == 'table' and data.list or {}
  if #list == 0 then return nil end
  local rows = {}
  for i, row in ipairs(list) do
    rows[i] = { 'P' .. (row.pos or i), row.name, (row.wins or 0) .. '-' .. (row.losses or 0),
      secs(row.bestET), secs(row.bestRT) }
  end
  local lines = { string.format('%s \u{00B7} %s \u{00B7} %d entrant%s', where(trackName()),
    DRAG_FORMAT[data.format] or clean(data.format, 30), tonumber(data.entrants) or #list,
    (tonumber(data.entrants) or #list) == 1 and '' or 's') }
  lines[#lines + 1] = grid({ 'Pos', 'Driver', 'W-L', 'Best ET', 'Best RT' }, rows,
    { 4, 18, 5, 8, 7 })
  lines[#lines + 1] = more(rows, data)
  local fields = {}
  addField(fields, 'Winner', type(data.champion) == 'string' and md(data.champion, 40) or nil)
  return { what = 'drag results', file = data.file,
    embed = embed('drag', 'Drag tournament results', lines, fields, data.reason) }
end

function M.build.test(data)
  local on = {}
  local names = { race = 'races', quali = 'qualifying', derby = 'derbies', drag = 'drag tournaments' }
  for _, k in ipairs(M.KINDS) do
    if data.post and data.post[k] then on[#on + 1] = names[k] end
  end
  local lines = { #on > 0
    and ('Results from this server are posted here: ' .. table.concat(on, ', ') .. '.')
    or 'Every kind of result is switched off, so nothing is posted yet.' }
  return { what = 'test message',
    embed = embed('test', 'Phoenix Race Manager is connected', lines, {}, data.who
      and ('Sent by ' .. data.who) or nil) }
end

-- The attachment, taken now: a rerun appends to the same file later. The
-- session hands over its text (`results`), which need not be on the server's
-- disk at all: saving there is the admin panel's choice. Else the file is read.
local function attachment(data)
  local name, text
  if type(data.results) == 'table' and type(data.results.text) == 'string' then
    name, text = data.results.name, data.results.text
  elseif type(data.file) == 'string' then
    name, text = data.file, disk.read(data.file)
  end
  if not text or text == '' then return nil end
  name = type(name) == 'string' and name or 'results.txt'
  if #text > M.MAX_ATTACH then
    print('[PhoenixRM] Discord: ' .. name .. ' is too large to attach, so the post goes without it')
    return nil
  end
  name = (name:gsub(string.char(92), '/'):match('([^/]+)$') or 'results.txt')
    :gsub('[^%w%-_%.]', '_')
  if not name:match('%.txt$') then name = name .. '.txt' end
  return { name = name, data = text }
end

-- `edit`: for a message already there, whose name and picture stay as posted.
-- The attachments it lists are the ones it keeps, so with no file it says none.
local function payload(built, file, cfg, edit)
  local p = {
    embeds = { built.embed },
    -- A driver called @everyone pings nobody.
    allowed_mentions = { parse = {} },
  }
  if not cfg.useWebhookName and not edit then p.username, p.avatar_url = M.NAME, M.AVATAR end
  if file then p.attachments = { { id = 0, filename = file.name } }
  elseif edit then p.attachments = {} end
  return host.jsonStringify(p)
end

-- ---------------------------------------------------------------------------
-- Sending
-- ---------------------------------------------------------------------------
local function push()
  if host and host.pushAdmins then pcall(host.pushAdmins) end
end

local function notice(pid, msg)
  if pid then
    MP.TriggerClientEvent(pid, 'RM_Notice', Util.JsonEncode({
      kind = 'session', msg = 'Discord', sub = msg }))
  end
end

local shQuote = tools.shQuote

function M.cwd() return tools.folder(M) end

local JOB_FILES = { 'post.cfg', 'payload.json', 'post.code', 'post.resp', 'post.err',
                    'post.done', 'post.cmd', 'post.sh' }

local function clearJob(job)
  local dir = jobDir()
  for _, name in ipairs(JOB_FILES) do os.remove(at(dir .. '/' .. name)) end
  if job and job.file then os.remove(at(dir .. '/' .. job.file.name)) end
end

-- Every file the script names is in its own folder, so no path is quoted into
-- a form field, and the URL is in post.cfg.
function M.jobScript(job)
  local ua = 'PhoenixRaceManager/' .. tostring(host and host.RM_BUILD or '0')
  local form = '-F "payload_json=<payload.json;type=application/json"'
    .. (job.file and (' -F "files[0]=@' .. job.file.name .. ';type=text/plain"') or '')
  if IS_WINDOWS then
    return table.concat({
      '@echo off',
      'rem Written by PhoenixRM to post to Discord. Safe to delete.',
      'cd /d "%~dp0"',
      '"%SystemRoot%\\System32\\curl.exe" -sS --connect-timeout 15 --max-time ' .. M.SECONDS
        .. ' -A "' .. ua .. '" -K post.cfg ' .. form
        .. ' -o post.resp -w "%%{http_code}" >post.code 2>post.err',
      '>post.done echo %errorlevel%',
      '',
    }, '\r\n')
  end
  return table.concat({
    '#!/bin/bash',
    '# Written by PhoenixRM to post to Discord. Safe to delete.',
    -- The server's sockets, closed: see the relaunch helper in maps.lua.
    'if [ -n "$BASH_VERSION" ]; then',
    '  for fd in /proc/$$/fd/*; do n=${fd##*/}',
    '    case $n in 0|1|2|255) ;; *) eval "exec $n>&-" ;; esac',
    '  done 2>/dev/null',
    'fi',
    'cd "$(dirname "$0")" || exit 1',
    'if ! command -v curl >/dev/null 2>&1; then echo 127 > post.done; exit 0; fi',
    'curl -sS --connect-timeout 15 --max-time ' .. M.SECONDS .. ' -A ' .. shQuote(ua)
      .. ' -K post.cfg ' .. form .. " -o post.resp -w '%{http_code}' >post.code 2>post.err",
    'echo $? > post.done',
    '',
  }, '\n')
end

-- PowerShell takes a moment to start, which is why this happens on the tick
-- after a session closes and not inside it.
function M.spawn(path, dir) return tools.spawn(M, path, dir) end

local timerOn, timerOff

-- A newer version of the same race's post that is still waiting to go, or nil.
local function newer(job)
  for _, j in ipairs(M.queue) do
    if job.post and j.post == job.post and j ~= job then return j end
  end
end

local function finish(job, ok, why)
  M.last = { ok = ok, what = job.what, at = os.time(), error = why }
  local did = job.editing and 'updated' or 'posted'
  if ok then
    print('[PhoenixRM] Discord: ' .. did .. ' the ' .. job.what)
    if M.failed == job then M.failed = nil end
    notice(job.notify, did:gsub('^%l', string.upper) .. ' the ' .. job.what .. ' to Discord.')
  else
    local were = job.what:find('results', 1, true) and ' were' or ' was'
    print('[PhoenixRM] Discord: the ' .. job.what .. were .. ' not ' .. did .. ': ' .. why)
    if job.kind ~= 'test' then
      M.failed = job
      if host.tellAdmins then
        host.tellAdmins('[PhoenixRM] Discord: the ' .. job.what .. were .. ' not ' .. did .. ' ('
          .. why .. '). Retry is on the Admin tab.')
      end
    end
    notice(job.notify, 'Not ' .. did .. ': ' .. why .. '.')
  end
  push()
end

-- Where a job goes: a new message (`wait` has Discord answer with it, for its id), or
-- the message this race already has. One posted through another webhook is not this
-- one's to edit.
local function address(job, webhook)
  local url, thread = webhook:match('^([^%?]+)%??(.*)$')
  local post = job.post
  job.editing = post ~= nil and post.id ~= nil and post.webhook == webhook
  if job.editing then
    url = url .. '/messages/' .. post.id
  elseif post then
    thread = 'wait=true' .. (thread ~= '' and '&' .. thread or '')
  end
  return url .. (thread ~= '' and '?' .. thread or ''), job.editing and 'PATCH' or 'POST'
end

-- The same, as curl's config file has it.
local function whereTo(job, webhook)
  local url, method = address(job, webhook)
  return 'url = "' .. url .. '"\n' .. (method == 'PATCH' and 'request = "PATCH"\n' or '')
end

local function begun(job)
  job.tries = (job.tries or 0) + 1
  job.started = os.time()
  M.job = job
end

local function startWeb(job, webhook)
  job.webhook, job.answer = webhook, nil
  local url, method = address(job, webhook)
  local parts = { { name = 'payload_json', type = 'application/json',
    data = job.editing and job.edit or job.body } }
  if job.file then
    parts[2] = { name = 'files[0]', file = job.file.name, type = 'text/plain', data = job.file.data }
  end
  local ok, why = web.send('Discord', url, { method = method, parts = parts }, function (code, http, body)
    job.answer = { code, http, body }
  end)
  if not ok then return finish(job, false, why) end
  begun(job)
end

local function start(job, webhook)
  -- The one door to the network: every post comes through here.
  if not M.online() then return finish(job, false, M.OFF) end
  if web.on() then return startWeb(job, webhook) end
  local cwd = M.cwd()
  if not cwd then return finish(job, false, 'could not tell which folder the server runs in') end
  local dir = jobDir()
  host.makeDirectory(at(dir))
  clearJob(job)
  local script = dir .. (IS_WINDOWS and '/post.cmd' or '/post.sh')
  job.webhook = webhook
  local wrote = disk.write(at(dir .. '/post.cfg'), whereTo(job, webhook))
    and disk.write(at(dir .. '/payload.json'), job.editing and job.edit or job.body)
    and (not job.file or disk.write(at(dir .. '/' .. job.file.name), job.file.data))
    and disk.write(at(script), M.jobScript(job))
  if not wrote then
    clearJob(job)
    return finish(job, false, 'could not write to ' .. dir)
  end
  local abs = at(script)
  if not (abs:match('^%a:') or abs:sub(1, 1) == '/') then abs = cwd .. '/' .. abs end
  if not M.spawn(abs, abs:match('^(.*)/[^/]+$')) then
    clearJob(job)
    return finish(job, false, 'could not start curl')
  end
  begun(job)
end

local CURL = {
  [6]    = 'could not look up discord.com (is the server offline?)',
  [7]    = 'could not connect to Discord',
  [28]   = 'Discord took too long to answer',
  [35]   = 'the secure connection to Discord failed',
  [60]   = 'the secure connection to Discord failed (certificates)',
  [127]  = 'curl is not installed on this server',
  [9009] = 'curl.exe is missing (Windows 10 1803 and later include it)',
}
local AGAIN = { [6] = true, [7] = true, [28] = true, [35] = true, [52] = true, [55] = true,
                [56] = true }
local HTTP = {
  [400] = 'Discord refused the post',
  [401] = 'Discord refused the webhook token: set the webhook again',
  [403] = 'Discord refused the webhook: it may not post to that thread',
  [404] = 'Discord has no such webhook: it was deleted, or the URL is wrong',
  [413] = 'the post is too large for Discord',
  [429] = 'Discord asked for fewer posts',
}

-- nil for a post that landed, else why, whether trying again can help, and
-- how long Discord asked us to wait.
function M.postError(code, http, body)
  if type(code) == 'string' then return code, true end   -- websend.lua's own words
  if code ~= 0 then
    return CURL[code] or ('curl failed (code ' .. tostring(code) .. ')'), AGAIN[code] == true
  end
  http = tonumber(http) or 0
  if http >= 200 and http < 300 then return nil end
  local msg = type(body) == 'string' and body:match('"message"%s*:%s*"([^"]*)"') or nil
  local why = (HTTP[http] or (http >= 500 and 'Discord is having trouble' or 'Discord refused the post'))
    .. ' (HTTP ' .. http .. ((msg and http ~= 404) and (': ' .. clean(msg, 120)) or '') .. ')'
  local wait = http == 429 and type(body) == 'string'
    and tonumber(body:match('"retry_after"%s*:%s*([%d%.]+)')) or nil
  return why, http == 429 or http >= 500 or http == 0, wait
end

local function poll()
  local job = M.job
  local dir = jobDir()
  local text = not web.on() and disk.read(at(dir .. '/post.done'))
  local code = text and tonumber(text:match('%d+')) or (job.answer and job.answer[1])
  if not code then
    if os.time() - job.started <= M.SECONDS + 30 then return end
    M.job = nil
    clearJob(job)
    return finish(job, false, 'no answer after ' .. (M.SECONDS + 30) .. ' seconds')
  end
  M.job = nil
  local http = job.answer and job.answer[2] or disk.read(at(dir .. '/post.code'))
  local body = job.answer and job.answer[3] or disk.read(at(dir .. '/post.resp'))
  clearJob(job)
  local why, again, wait = M.postError(code, http and http:match('%d+'), body)
  if not why then
    if job.post and not job.editing then
      local ok, message = pcall(host.jsonParse, body or '')
      local id = ok and type(message) == 'table' and message.id or nil
      job.post.id = type(id) == 'string' and id:match('^%d+$') or nil
      job.post.webhook = job.webhook
    end
    return finish(job, true)
  end
  -- Someone deleted the message: these results are posted as a new one.
  if job.editing and code == 0 and tonumber(http and http:match('%d+')) == 404 then
    job.post.id = nil
    if newer(job) then return push() end
    job.tries, job.notBefore = 0, 0
    table.insert(M.queue, 1, job)
    print('[PhoenixRM] Discord: the ' .. job.what .. ' were deleted there: posting them again')
    return push()
  end
  local delay = again and (wait and math.min(math.ceil(wait) + 1, 120) or M.WAIT[job.tries] or 30) or 0
  local instead = newer(job)
  if instead then
    instead.notBefore = math.max(instead.notBefore, os.time() + delay)
    print('[PhoenixRM] Discord: ' .. why .. '; the corrected ' .. job.what .. ' go next')
    return push()
  end
  if again and job.tries < M.TRIES then
    job.notBefore = os.time() + delay
    table.insert(M.queue, 1, job)
    print('[PhoenixRM] Discord: ' .. why .. '; trying the ' .. job.what .. ' again in '
      .. delay .. 's')
    return push()
  end
  return finish(job, false, why)
end

function M.tick()
  if M.job then return poll() end
  local job = M.queue[1]
  if not job then return timerOff() end
  if not M.online() then
    M.queue = {}
    timerOff()
    return push()
  end
  if os.time() < (job.notBefore or 0) then return end
  table.remove(M.queue, 1)
  local cfg = M.config()
  if not cfg.webhook then
    M.queue = {}
    print('[PhoenixRM] Discord: the webhook was removed, so the waiting posts were dropped')
    timerOff()
    return push()
  end
  start(job, cfg.webhook)
  push()
end

timerOn = function ()
  if M.ticking then return end
  M.ticking = true
  MP.CreateEventTimer('RM_DiscordTick', 1000)
end

timerOff = function ()
  if not M.ticking then return end
  M.ticking = false
  MP.CancelEventTimer('RM_DiscordTick')
end

function M.enqueue(job)
  -- Retry must not send an older version over this one.
  if M.failed and job.post and M.failed.post == job.post then M.failed = nil end
  local waiting = newer(job)
  if waiting then
    -- One edit for several rulings: the version still waiting becomes this one.
    waiting.what, waiting.file, waiting.body, waiting.edit = job.what, job.file, job.body, job.edit
    return true
  end
  if #M.queue >= M.MAX_QUEUE then
    print('[PhoenixRM] Discord: ' .. #M.queue .. ' posts are already waiting, so the '
      .. job.what .. ' are not posted')
    return false
  end
  job.tries, job.notBefore = 0, 0
  M.queue[#M.queue + 1] = job
  timerOn()
  push()
  return true
end

-- From main.lua, derby.lua and drag.lua as each session closes: `kind` is
-- race, quali, derby or drag; `data` what that kind's builder reads. A race also
-- brings `post` (see the top), and comes again when its results change.
function M.post(kind, data)
  if not M.online() then return false end
  local cfg = M.config()
  if not cfg.webhook or not cfg.post[kind] then return false end
  data = data or {}
  local file = cfg.attach and attachment(data) or nil
  data.attached = file ~= nil
  local built = M.build[kind](data)
  if not built then return false end
  return M.enqueue({ kind = kind, what = built.what, file = file, body = payload(built, file, cfg),
    post = data.post, edit = data.post and payload(built, file, cfg, true) or nil })
end

-- ---------------------------------------------------------------------------
-- The panel
-- ---------------------------------------------------------------------------
-- It rides each admin's own RM_Update (prmDiscord), as update.lua's state
-- does, so a client that bound its events before this add-on existed still
-- gets it.
function M.snapshot(pid)
  local cfg, ok = M.config()
  return {
    online     = M.online(),
    configured = cfg.webhook ~= nil,
    hint       = M.hint(cfg.webhook),
    thread     = cfg.webhook and cfg.webhook:find('thread_id=', 1, true) ~= nil or nil,
    post       = cfg.post,
    attach     = cfg.attach,
    sending    = M.job ~= nil,
    queued     = #M.queue,
    last       = M.last,
    canRetry   = M.failed ~= nil and M.job ~= M.failed or nil,
    canEdit    = host.isFull(pid) == true,
    error      = not ok and ('Data/' .. M.FILE .. ' on the server does not parse: nothing is '
      .. 'posted until it is fixed or deleted.') or nil,
  }
end

local function decode(raw)
  local ok, data = pcall(Util.JsonDecode, raw or '')
  if ok and type(data) == 'table' then return data end
  return {}
end

local function refuse(pid, msg)
  notice(pid, msg)
  push()
end

-- The admin tier's: the webhook speaks for the server in public.
function M.set(pid, raw)
  if not host.requireFull(pid) then return end
  if not M.online() then return refuse(pid, M.OFF .. '.') end
  local data = decode(raw)
  local cfg, ok = M.config()
  if not ok then
    return refuse(pid, 'Data/' .. M.FILE .. ' on the server does not parse, so it cannot be '
      .. 'changed from here. Fix it or delete it.')
  end
  local said = {}
  if data.clear == true then
    if cfg.webhook then said[#said + 1] = 'webhook ' .. M.hint(cfg.webhook) .. ' removed' end
    cfg.webhook = nil
  elseif data.webhook ~= nil then
    local url = M.checkWebhook(data.webhook)
    if not url then
      return refuse(pid, 'That is not a Discord webhook URL. In Discord: Edit Channel, '
        .. 'Integrations, Webhooks, Copy Webhook URL.')
    end
    if web.on() then
      local may, why = web.allowed(url)
      if not may then return refuse(pid, web.ask(why)) end
    end
    cfg.webhook = url
    said[#said + 1] = 'webhook ' .. M.hint(url) .. ' set'
  end
  if type(data.post) == 'table' then
    for _, k in ipairs(M.KINDS) do
      if type(data.post[k]) == 'boolean' and cfg.post[k] ~= data.post[k] then
        cfg.post[k] = data.post[k]
        said[#said + 1] = k .. (data.post[k] and ' on' or ' off')
      end
    end
  end
  if type(data.attach) == 'boolean' and cfg.attach ~= data.attach then
    cfg.attach = data.attach
    said[#said + 1] = 'results file ' .. (data.attach and 'attached' or 'not attached')
  end
  if #said == 0 then return push() end
  if not save(cfg) then return refuse(pid, 'Could not write Data/' .. M.FILE .. ' on the server.') end
  print('[PhoenixRM] Discord: ' .. table.concat(said, ', ') .. ' by '
    .. tostring(MP.GetPlayerName(pid) or pid))
  push()
end

function M.test(pid)
  if not host.requireFull(pid) then return end
  if not M.online() then return refuse(pid, M.OFF .. '.') end
  local cfg = M.config()
  if not cfg.webhook then return refuse(pid, 'Set a webhook first.') end
  local built = M.build.test({ post = cfg.post, who = MP.GetPlayerName(pid) })
  M.enqueue({ kind = 'test', what = built.what, body = payload(built, nil, cfg), notify = pid })
end

-- Either tier: it sends what already failed to send, nothing new.
function M.retry(pid)
  if not host.requireAuth(pid) then return end
  if not M.online() then return refuse(pid, M.OFF .. '.') end
  local job = M.failed
  if not job or M.job == job then return push() end
  M.failed = nil
  job.notify = pid
  M.enqueue(job)
end

-- At boot: clear what a post left behind (post.cfg holds the URL) and say
-- whether posting is on.
function M.warm()
  local dir = jobDir()
  local listed, found = pcall(host.listDirectory, at(dir))
  for _, name in ipairs(listed and found or {}) do os.remove(at(dir .. '/' .. name)) end
  local cfg = M.config()
  if cfg.webhook and not M.online() then
    print('[PhoenixRM] ' .. M.OFF .. ', so webhook ' .. M.hint(cfg.webhook) .. ' gets nothing')
  elseif cfg.webhook then
    local on = {}
    for _, k in ipairs(M.KINDS) do if cfg.post[k] then on[#on + 1] = k end end
    print('[PhoenixRM] Discord: posting ' .. (#on > 0 and table.concat(on, ', ') or 'nothing')
      .. ' results to webhook ' .. M.hint(cfg.webhook))
  end
end

-- The RM_Discord* globals, installed here and not at file scope: see the top.
function M.init(h)
  host = h
  M.host = h
  function RM_onDiscordSet(pid, raw) M.set(pid, raw) end
  function RM_onDiscordTest(pid) M.test(pid) end
  function RM_onDiscordRetry(pid) M.retry(pid) end
  function RM_DiscordTick() M.tick() end
end

return M
