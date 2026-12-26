-- PhoenixRM: CONTACTS, server side (docs/REFERENCE.md, "Contacts between cars").
--
-- Each game reports its OWN car's contacts (contacts.lua on the GE side): which
-- car, how long ago, how fast each was closing, the side each was hit on, the
-- damage it took. A report from A about B and one from B about A close together
-- in time is one contact both games saw: CONFIRMED. A report the other game
-- never matched is unconfirmed (lag can make a hit that only happened on one
-- screen): it is written down and never scores or counts against anyone.
--
-- Two ways to run it, both off at boot and a full admin's to start:
--   log  every player's car against every other's, to a CSV in Data/contacts.
--   lab  the Contact Lab (contactlab.lua): one admin's own cars against each
--        other, alone on the server, on the scoreboard kept here and nowhere
--        else. Never results, the cup, Discord or the League Manager.
-- Neither changes anything about a race. hits.lua and incidents.lua run the same
-- detection through a session that scores hits or lists its contacts (M.score),
-- beside the log or without it.
--
-- Loaded with pcall(require) and installed through M.init, like prlm.lua: the
-- RM_* globals are defined there, not at file scope.

local M = {}
local host

M.paths = { data = 'Resources/Server/PhoenixRM Server/Data' }
M.WINDOW = 1.0        -- seconds between the two games' times for one contact
M.EXPIRE = 3.5        -- a report waits this long after its touch for the other
M.PER_SECOND = 10     -- reports a player may send a second; the rest are dropped
M.TICK = 500          -- ms between sweeps, only while it is on
M.RECENT = 12         -- contacts the panel lists

-- HOW A HIT IS GRADED, all of it. The speeds and damage are starting values, to
-- be set from what the lab measures.
M.GRADES = {
  mediumKph = 20, heavyKph = 45,          -- closing speed at the touch, unless the
                                          -- rules say otherwise (hitMediumKph)
  mediumDamage = 5000, heavyDamage = 30000, -- the worse car's, in the game's figure
  attacker = 0.65,                        -- share of the closing speed that makes an attacker
  still = 0.5,                            -- m/s: closing slower than this is nobody's hit
}
-- What a hit is worth when nothing says otherwise. The rules in force are
-- rules.lua's (hitLight and the rest), read through host.hitRules.
M.RULES = { light = 1, medium = 3, heavy = 5, mutual = 50, out = 0, again = 5, door = false }

-- The lab's scenarios: what each should give. contactlab.lua has the driving,
-- under the same ids. Zones and `by` go by the cars' numbers in the run; with
-- `door`, that car is hit on its driver's door, whichever side that is.
M.SCENARIOS = {
  { id = 'headon', name = 'Head-on', cars = 2, want = { { 1, 2, by = 0, zones = { 'front', 'front' } } } },
  { id = 'rearend', name = 'Rear-end', cars = 2, want = { { 1, 2, by = 1, zones = { 'front', 'rear' } } } },
  { id = 'tbone', name = 'T-bone', cars = 2, want = { { 1, 2, by = 1, zones = { 'front', 'right' } } } },
  { id = 'door', name = 'Driver\'s door', cars = 2, want = { { 1, 2, by = 1, zones = { 'front', 'left' }, door = 2 } } },
  { id = 'rub', name = 'Long side rub', cars = 2, want = { { 1, 2, by = 1, zones = { 'right', 'left' } } } },
  { id = 'parked', name = 'Parked car', cars = 2, want = { { 1, 2, by = 1, zones = { 'front', 'front' } } } },
  { id = 'pileup', name = 'Three-car pile-up', cars = 3, want = {
    { 1, 2, by = 1, zones = { 'front', 'rear' } }, { 2, 3, by = 2, zones = { 'front', 'rear' } } } },
}
local ZONES = { front = true, rear = true, left = true, right = true }

M.on = nil            -- nil | 'log' | 'lab'
M.scoring = false     -- a session is running on these contacts (M.score)
M.FOLLOW = 5          -- seconds after a contact, in the lab, that a car's fate counts
M.SLACK = 0.3         -- seconds two reports of one moment may disagree by
M.file = nil          -- the CSV this log writes
M.pending = {}        -- reports waiting for the other side
M.stats = nil
M.lab = nil           -- { pid, name, score, results, last, run }
M.ticking = false
local rate = {}       -- pid -> { at, n }
local confirmed = {}  -- pair key -> touch times of its confirmed contacts
local scored = {}     -- "<attacker>><victim>" -> when that last scored
local recent = {}     -- newest first
local users = {}      -- who runs a session on them: 'hits', 'incidents'
local fates = {}      -- car -> what became of it after a touch: { what, at }
local serial = 0
local dirty = false

-- ---------------------------------------------------------------------------
-- The clock: MP.CreateTimer counts in fractions, os.time in whole seconds
-- ---------------------------------------------------------------------------
local timer
function M.now()
  if timer == nil then
    local ok, t = pcall(function () return MP.CreateTimer() end)
    timer = ok and t or false
  end
  if timer then
    local ok, t = pcall(function () return timer:GetCurrent() end)
    if ok and type(t) == 'number' then return t end
  end
  return os.time()
end

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
local function csvFolder() return M.paths.data .. '/contacts' end

-- Only while the log runs: detection for a scored session goes on after it stops.
local function csvRow(fields)
  if M.on ~= 'log' or not M.file then return end
  local f = io.open(M.file, 'a')
  if not f then return end
  local out = {}
  for i = 1, fields.n or #fields do
    local v = fields[i]
    out[i] = tostring(v == nil and '' or v):gsub('[\r\n,"]', ' ')
  end
  f:write(table.concat(out, ','), '\n')
  f:close()
end

local function nameOf(pid)
  local n = MP.GetPlayerName(pid)
  return type(n) == 'string' and n ~= '' and n or ('#' .. tostring(pid))
end

local function push() dirty = false; if host.pushAdmins then host.pushAdmins() end end

local function notice(pid, msg, title)
  MP.TriggerClientEvent(pid, 'RM_Notice', Util.JsonEncode({
    kind = 'session', msg = title or 'Contacts log', sub = msg }))
end

-- A number a client sent, or nil: not one, not finite, or past `max` either way.
local function within(v, max)
  v = tonumber(v)
  if not v or v ~= v or math.abs(v) > max then return nil end
  return v
end

-- "<pid>-<vid>" to the two numbers, or nil.
local function carOf(v)
  if type(v) ~= 'string' or #v > 12 then return nil end
  local pid, vid = v:match('^(%d+)%-(%d+)$')
  return tonumber(pid), tonumber(vid)
end

-- Is that car on the server? Fails open on a BeamMP that cannot say.
local function exists(pid, vid)
  if not MP.GetPlayerName(pid) then return false end
  if type(MP.GetPlayerVehicles) ~= 'function' then return true end
  local ok, cars = pcall(MP.GetPlayerVehicles, pid)
  if not ok then return true end
  if type(cars) ~= 'table' then return false end
  for id in pairs(cars) do if tonumber(id) == vid then return true end end
  return false
end

local function pairKey(a, b) return a < b and a .. '|' .. b or b .. '|' .. a end

local function round(v, n)
  local m = 10 ^ (n or 0)
  return math.floor(v * m + 0.5) / m
end

-- ---------------------------------------------------------------------------
-- Who was in a session, and when a contact in it counted
-- ---------------------------------------------------------------------------
-- A contact is judged up to EXPIRE seconds after it happened, so what counts is
-- how things stood then: the crash that brings the caution out still counts.
local IN = {
  race = function (rec) return rec.status == 'racing' and not rec.joinOut end,
  derby = function (rec) return rec.status == 'alive' or rec.status == 'winner' end,
}

function M.roll(kind)
  local R = {}
  local since, out, quiet, quietFrom = {}, {}, {}, nil
  -- From every broadcast. False once that session is over.
  function R.sync()
    local live = host.live(kind)
    if live == nil then return false end
    local now = M.now()
    if not live then
      quietFrom = quietFrom or now
    elseif quietFrom then
      quiet[#quiet + 1] = { quietFrom, now }
      quietFrom = nil
    end
    for pid, rec in pairs(host.field(kind)) do
      if IN[kind](rec) then
        since[pid], out[pid] = since[pid] or now, nil
      elseif since[pid] and not out[pid] then
        out[pid] = now
      end
    end
    return true
  end
  -- 'in', 'out', or nil for a car that was not part of it yet, or at all.
  function R.was(pid, at)
    if not since[pid] or at < since[pid] then return nil end
    return out[pid] and at >= out[pid] and 'out' or 'in'
  end
  -- Under a caution, a red flag or on the pace lap.
  function R.quiet(at)
    if quietFrom and at >= quietFrom then return true end
    for _, q in ipairs(quiet) do
      if at >= q[1] and at < q[2] then return true end
    end
    return false
  end
  return R
end

-- ---------------------------------------------------------------------------
-- Judging one contact
-- ---------------------------------------------------------------------------
-- p and q: the two games' reports of it (q nil: one game's alone). Each car's
-- zone and damage come from its own game; the speeds are the mean of both.
function M.judge(p, q)
  local c = { a = p.car, b = p.other, at = q and math.min(p.at, q.at) or p.at, confirmed = q ~= nil, inferred = p.inf or (q and q.inf) or false }
  local aIn = q and (p.own + q.oth) / 2 or p.own
  local bIn = q and (p.oth + q.own) / 2 or p.oth
  local closing = math.max(aIn + bIn, 0)
  c.kph = round(closing * 3.6, 1)
  c.zoneA, c.zoneB = p.zone, q and q.zone or p.ozone
  c.dmgA, c.dmgB = p.dmg, q and q.dmg or nil
  -- Only a car's own game knows how long it had stood still, and where its
  -- driver sits.
  c.stillA, c.stillB = p.still, q and q.still or nil
  c.doorA, c.doorB = p.door, q and q.door or false
  c.lapA, c.lapB = tonumber(p.lap), q and tonumber(q.lap) or nil
  c.cp, c.dist = p.cp, p.dist
  local G = M.GRADES
  c.share = closing > 0 and round(math.min(math.max(aIn / closing, 0), 1), 2) or 0.5
  if closing >= G.still then
    if aIn / closing >= G.attacker then c.by = c.a
    elseif bIn / closing >= G.attacker then c.by = c.b end
  end
  -- The speed grades it; damage well past that grade lifts it one step.
  local medium, heavy = G.mediumKph, G.heavyKph
  if host and host.gradeKph then
    local m, h = host.gradeKph()
    medium, heavy = m or medium, h or heavy
  end
  local bySpeed = c.kph >= heavy and 3 or c.kph >= medium and 2 or 1
  local dmg = math.max(c.dmgA or 0, c.dmgB or 0)
  local byDamage = dmg >= G.heavyDamage and 3 or dmg >= G.mediumDamage and 2 or 1
  c.severity = ({ 'light', 'medium', 'heavy' })[byDamage > bySpeed and bySpeed + 1 or bySpeed]
  return c
end

-- Why it was that car, in words, for a person to decide by: "closing 25 km/h
-- faster, front into rear". nil when one game alone saw the contact: nothing is
-- held against anyone on that.
local SIDE = { front = 'front', rear = 'rear', left = 'left side', right = 'right side' }
function M.cause(c)
  if not c.confirmed then return nil end
  local first = c.by ~= c.b
  local zones = first and SIDE[c.zoneA] .. ' into ' .. SIDE[c.zoneB] or SIDE[c.zoneB] .. ' into ' .. SIDE[c.zoneA]
  if not c.by then return string.format('both cars, closing at %.0f km/h, %s', c.kph, zones) end
  local share = first and c.share or 1 - c.share
  local still = first and c.stillB or not first and c.stillA or 0
  if still >= 1 then return string.format('hit a standing car at %.0f km/h, %s', c.kph, zones) end
  if share >= 0.995 then return string.format('closing %.0f km/h faster, %s', c.kph, zones) end
  return string.format('%.0f%% of the %.0f km/h they closed at, %s', share * 100, c.kph, zones)
end

-- ---------------------------------------------------------------------------
-- What became of a car after a touch
-- ---------------------------------------------------------------------------
-- { car, spin = seconds ago, off, stop, reset }, from that car's own game: on
-- its RM_Progress in a race, on RM_ContactLab in the lab.
M.FATES = { 'spin', 'off', 'stop', 'reset' }
function M.fate(pid, d)
  if not (M.scoring or M.on == 'lab') or type(d) ~= 'table' then return end
  if carOf(d.car) ~= tonumber(pid) then return end
  local now, list = M.now(), {}
  for _, e in ipairs(fates[d.car] or {}) do
    if now - e.at < 30 then list[#list + 1] = e end
  end
  for _, what in ipairs(M.FATES) do
    local ago = within(d[what], 10)
    if ago and ago >= 0 and #list < 20 then list[#list + 1] = { what = what, at = now - ago } end
  end
  fates[d.car] = list
  dirty = dirty or M.on == 'lab'
end

-- What became of either car within `seconds` of a contact: { car, what }, each
-- thing once.
function M.followed(c, seconds)
  local out, seen = {}, {}
  for _, car in ipairs({ c.a, c.b }) do
    for _, e in ipairs(fates[car] or {}) do
      local key = car .. e.what
      if not seen[key] and e.at >= c.at - M.SLACK and e.at <= c.at + seconds + M.SLACK then
        seen[key] = true
        out[#out + 1] = { car = car, what = e.what }
      end
    end
  end
  return out
end

-- What a contact is worth: { [car] = points }, and { [car] = why } for each
-- that is not worth its grade: 'door' (a hit on the driver's door, when that is
-- a foul), 'out' (the car hit was already out: `outs`) or 'again' (the same car
-- hitting the same car before `again` seconds were up since it last scored).
-- Only a confirmed contact scores. `memo` holds those last scores.
function M.points(c, memo, R, outs)
  local out, why = {}, {}
  if not c.confirmed then return out, why end
  local worth = R[c.severity] or 0
  local function give(from, to, share)
    local key = from .. '>' .. to
    if R.door and (to == c.a and c.doorA or to == c.b and c.doorB) then
      out[from], why[from] = 0, 'door'
    elseif memo[key] and math.abs(c.at - memo[key]) < R.again then
      out[from], why[from] = 0, 'again'
    elseif outs and outs[to] then
      memo[key], out[from], why[from] = c.at, R.out * share, 'out'
    else
      memo[key], out[from] = c.at, worth * share
    end
  end
  if c.by then give(c.by, c.by == c.a and c.b or c.a, 1)
  else give(c.a, c.b, R.mutual / 100); give(c.b, c.a, R.mutual / 100) end
  return out, why
end

-- ---------------------------------------------------------------------------
-- The lab: its scoreboard and its scenarios
-- ---------------------------------------------------------------------------
local function labScore(c)
  local points, why = M.points(c, scored, host.hitRules and host.hitRules() or M.RULES)
  c.points, c.why = points, why
  for car, n in pairs(points) do
    local s = M.lab.score[car] or { hits = 0, light = 0, medium = 0, heavy = 0, points = 0 }
    M.lab.score[car] = s
    s.hits, s[c.severity], s.points = s.hits + 1, s[c.severity] + 1, s.points + n
  end
  local run = M.lab.run
  if run and run.index[c.a] and run.index[c.b] and c.at >= run.at then
    run.contacts[#run.contacts + 1] = c
  end
end

local function scenario(id)
  for _, s in ipairs(M.SCENARIOS) do if s.id == id then return s end end
end

local function plain(want)
  local z = want.zones
  if want.door then z = { z[1], 'the driver\'s door' } end
  if want.by == 0 then
    return string.format('car %d and car %d, mutual, %s into %s', want[1], want[2], z[1], z[2])
  end
  local first = want.by == want[1]
  return string.format('car %d hits car %d, %s into %s', first and want[1] or want[2],
    first and want[2] or want[1], first and z[1] or z[2], first and z[2] or z[1])
end

-- "2 contacts: car 1 hits car 2, front into rear; ..."
function M.expects(s)
  local out = {}
  for i, w in ipairs(s.want) do out[i] = plain(w) end
  return #s.want .. (#s.want == 1 and ' contact: ' or ' contacts: ') .. table.concat(out, '; ')
end

-- What a run got against what its scenario wants. Returns pass, and in words
-- every way it differed.
function M.compare(s, run)
  local wrong, got = {}, {}
  for _, c in ipairs(run.contacts) do
    local i, j = run.index[c.a], run.index[c.b]
    local flip = i > j
    if flip then i, j = j, i end
    got[#got + 1] = { i, j, by = c.by and run.index[c.by] or 0, confirmed = c.confirmed,
      door = c.doorA and run.index[c.a] or c.doorB and run.index[c.b] or nil,
      zones = { flip and c.zoneB or c.zoneA, flip and c.zoneA or c.zoneB } }
  end
  if #got ~= #s.want then wrong[1] = string.format('%d contacts, not %d', #got, #s.want) end
  for _, w in ipairs(s.want) do
    local hit
    for _, g in ipairs(got) do
      if g[1] == w[1] and g[2] == w[2] and (not hit or (g.confirmed and not hit.confirmed)) then hit = g end
    end
    local who = string.format('car %d and car %d', w[1], w[2])
    if not hit then
      wrong[#wrong + 1] = who .. ' never touched'
    else
      if not hit.confirmed then wrong[#wrong + 1] = who .. ' not confirmed' end
      if hit.by ~= w.by then
        wrong[#wrong + 1] = who .. (hit.by == 0 and ' read as mutual' or ': the attacker read as car ' .. hit.by)
      end
      if w.door then
        if hit.door ~= w.door then
          wrong[#wrong + 1] = string.format('%s read as %s into %s, not the driver\'s door', who, hit.zones[1], hit.zones[2])
        end
      elseif hit.zones[1] ~= w.zones[1] or hit.zones[2] ~= w.zones[2] then
        wrong[#wrong + 1] = string.format('%s read as %s into %s', who, hit.zones[1], hit.zones[2])
      end
    end
  end
  return #wrong == 0, table.concat(wrong, '; ')
end

-- A run is judged once its game says it is over and no report still waits.
local function judgeRun()
  local run = M.lab and M.lab.run
  if not run or not run.done then return end
  for _, r in ipairs(M.pending) do
    if run.index[r.car] and run.index[r.other] then return end
  end
  local s = scenario(run.scenario)
  local pass, why = M.compare(s, run)
  local text = pass and M.expects(s) or why
  if run.lag then text = text .. ' (car 2 lagged ' .. run.lag .. ')' end
  M.lab.last = { run = run.id, scenario = s.id, pass = pass, text = text }
  M.lab.results[s.id] = { pass = pass, text = text }
  M.lab.run = nil
  dirty = true
  print(string.format('[PhoenixRM] Contact Lab: %s %s: %s', s.name, pass and 'PASS' or 'FAIL', text))
end

-- ---------------------------------------------------------------------------
-- Pairing
-- ---------------------------------------------------------------------------
local function wallClock(at) return os.date('!%H:%M:%S', os.time() - math.floor(M.now() - at + 0.5)) end

-- The board's lap: a game's own count, like the server's, has the pace lap in it.
-- 0 is no session under way.
local function lapOf(pid, lap)
  local rec = host.players[pid]
  lap = lap or rec and rec.currentLap
  if not lap or lap < 1 or not host.boardLap then return lap or '' end
  return host.boardLap(lap)
end

local function settled(c, p, q)
  serial = serial + 1
  c.n, c.time = serial, wallClock(c.at)
  local count = c.confirmed and 'confirmed' or 'unconfirmed'
  M.stats[count] = M.stats[count] + 1
  if M.on == 'lab' then labScore(c) end
  if M.scoring and host.onContact then host.onContact(c) end
  table.insert(recent, 1, c)
  recent[M.RECENT + 1] = nil
  dirty = true
  csvRow({ n = 17, c.time, p.lap, c.a, p.name, c.b, p.otherName, c.confirmed and 'both' or 'one',
    c.by == c.a and p.name or c.by == c.b and p.otherName or 'mutual', c.zoneA, c.zoneB, c.kph, c.share,
    c.dmgA, c.dmgB, c.severity, c.inferred and 'yes' or '', q and round(math.abs(p.at - q.at), 3) or '' })
end

-- Reports the other side never matched, once their time is up. One within
-- WINDOW of a contact already confirmed is that contact seen twice by one game.
function M.sweep(now)
  now = now or M.now()
  local keep = {}
  for _, r in ipairs(M.pending) do
    if now - r.at <= M.EXPIRE then
      keep[#keep + 1] = r
    else
      local twice = false
      for _, at in ipairs(confirmed[pairKey(r.car, r.other)] or {}) do
        if math.abs(at - r.at) <= M.WINDOW then twice = true end
      end
      if twice then M.stats.folded = M.stats.folded + 1
      else settled(M.judge(r, nil), r, nil) end
    end
  end
  M.pending = keep
end

local function pairUp(r)
  local best, gap
  for i, p in ipairs(M.pending) do
    local d = math.abs(p.at - r.at)
    if p.car == r.other and p.other == r.car and d <= M.WINDOW and (not gap or d < gap) then best, gap = i, d end
  end
  if not best then
    M.pending[#M.pending + 1] = r
    dirty = true
    return
  end
  local p = table.remove(M.pending, best)
  local key = pairKey(r.car, r.other)
  local times = confirmed[key] or {}
  confirmed[key] = times
  local c = M.judge(p, r)
  table.insert(times, 1, c.at)
  times[6] = nil
  settled(c, p, r)
end

-- ---------------------------------------------------------------------------
-- RM_Contact from a game
-- ---------------------------------------------------------------------------
-- { car, other = "<pid>-<vid>", ago = seconds since the touch, own, oth = m/s
-- each car was closing, zone, ozone = where each was hit, dmg = what our car
-- took, still = seconds our car had been standing before it, door = it was our
-- driver's door, inf = inferred }, or { unsupported = "why" } once, when the
-- game cannot tell. Anything that is not exactly that is refused whole.
local function read(pid, data)
  local from, vid = carOf(data.car)
  local to, toVid = carOf(data.other)
  if from ~= pid or not to or data.car == data.other then return nil, 'not a car of theirs, or no other car' end
  -- The log is about other players' cars, the lab about one admin's own.
  if M.on == 'lab' then
    if pid ~= M.lab.pid or to ~= pid then return nil, 'not a car of the lab' end
  elseif to == pid then return nil, 'two cars of one player' end
  local r = {
    car = from .. '-' .. vid, other = to .. '-' .. toVid,
    own = within(data.own, 150), oth = within(data.oth, 150), dmg = within(data.dmg, 1e7), ago = within(data.ago, 5),
    zone = ZONES[data.zone] and data.zone, ozone = ZONES[data.ozone] and data.ozone, inf = data.inf == true,
    still = data.still == nil and 0 or within(data.still, 1e5), door = data.door == true,
  }
  -- Where it was, for race control. Left out when it is not a place.
  local lap, cp, dist = within(data.lap, 1e4), within(data.cp, 500), within(data.dist, 1e6)
  if lap and lap >= 0 then r.lap = math.floor(lap) end
  if cp and cp >= 0 then r.cp = math.floor(cp) end
  if dist and dist >= 0 then r.dist = dist end
  if not (r.own and r.oth) then return nil, 'a speed no car reaches' end
  if not r.dmg or r.dmg < 0 then return nil, 'a damage figure that cannot be' end
  if not r.ago or r.ago < 0 or not r.still or r.still < 0 then return nil, 'a time that cannot be' end
  if not (r.zone and r.ozone) then return nil, 'no such side of a car' end
  if not exists(from, vid) or not exists(to, toVid) then return nil, 'a car that is not spawned' end
  return r, to
end

-- `why` is always one of our own phrases: it is shown to the admins.
local function refuse(why)
  M.stats.rejected, M.stats.refusedWhy = M.stats.rejected + 1, why
  dirty = true
end

function M.report(pid, raw)
  if not M.on and not M.scoring then return end
  pid = tonumber(pid)
  if not pid then return end
  -- Counted before it is read: junk costs the sender its allowance too.
  local now = M.now()
  local r = rate[pid]
  if not r or now - r.at >= 1 or now < r.at then r = { at = now, n = 0 }; rate[pid] = r end
  r.n = r.n + 1
  if r.n > M.PER_SECOND then
    M.stats.dropped = M.stats.dropped + 1
    dirty = true
    return
  end
  if type(raw) ~= 'string' or #raw > 400 then return refuse('not a report') end
  local ok, data = pcall(Util.JsonDecode, raw)
  if not ok or type(data) ~= 'table' then return refuse('not a report') end
  if type(data.unsupported) == 'string' then
    local why = data.unsupported:sub(1, 120):gsub('[%c]', ' ')
    M.stats.unsupported[nameOf(pid)] = why
    csvRow({ n = 17, os.date('!%H:%M:%S'), '', '', nameOf(pid), '', '', 'unsupported', why })
    dirty = true
    return
  end
  local rep, to = read(pid, data)
  if not rep then return refuse(to) end
  -- A reset ghosts a car AFTER the hit that made its driver reset, so it is the
  -- moment of the touch that counts.
  if host.ghosted and (host.ghosted(pid, rep.ago) or host.ghosted(to, rep.ago)) then
    M.stats.ghosted = M.stats.ghosted + 1
    return
  end
  M.stats.reports = M.stats.reports + 1
  rep.at = now - rep.ago
  rep.name, rep.otherName, rep.lap = nameOf(pid), nameOf(to), lapOf(pid, rep.lap)
  M.sweep(now)
  pairUp(rep)
end

-- ---------------------------------------------------------------------------
-- Start and Stop
-- ---------------------------------------------------------------------------
local function fresh()
  M.stats = { reports = 0, confirmed = 0, unconfirmed = 0, folded = 0, dropped = 0,
    rejected = 0, ghosted = 0, unsupported = {} }
  scored, recent, serial, M.file = {}, {}, 0, nil
  -- A session being scored has reports of its own waiting: a log started beside
  -- it must not drop them.
  if not M.scoring then M.pending, rate, confirmed, fates = {}, {}, {}, {} end
end

local function ticking(want)
  if want == M.ticking then return end
  M.ticking = want
  if want then MP.CreateEventTimer('RM_ContactTick', M.TICK) else MP.CancelEventTimer('RM_ContactTick') end
end

local function stop(why)
  local was, lab = M.on, M.lab
  if not was then return end
  if was == 'log' and not M.scoring then M.sweep(math.huge) end
  M.on, M.lab = nil, nil
  ticking(M.scoring)
  if was == 'lab' then
    MP.TriggerClientEvent(lab.pid, 'RM_ContactLog', 'off')
    if why then notice(lab.pid, why, 'Contact Lab closed') end
    print('[PhoenixRM] Contact Lab: closed' .. (why and ' (' .. why .. ')' or ''))
  elseif not M.scoring then
    MP.TriggerClientEvent(-1, 'RM_ContactLog', 'off')
  end
  push()
end

-- Detection for a session that scores its hits (`who`: 'hits') or lists its
-- contacts ('incidents'), beside the log or alone. On until neither wants it.
-- To the games it is the same 'on'.
function M.score(want, who)
  users[who] = want or nil
  want = next(users) ~= nil
  if want == M.scoring then return end
  if want then
    if M.on == 'lab' then stop('a session is starting') end
    if not M.on then fresh() end
    M.scoring = true
    ticking(true)
    if not M.on then MP.TriggerClientEvent(-1, 'RM_ContactLog', 'on') end
    return
  end
  M.scoring = false
  if M.on then return end
  M.pending = {}
  ticking(false)
  MP.TriggerClientEvent(-1, 'RM_ContactLog', 'off')
end

local function startLog(pid)
  fresh()
  host.makeDirectory(csvFolder())
  M.file = csvFolder() .. '/contacts_' .. os.date('%Y-%m-%d_%H-%M-%S') .. '.csv'
  M.on = 'log'
  csvRow({ 'time_utc', 'lap', 'car_a', 'driver_a', 'car_b', 'driver_b', 'seen_by', 'attacker', 'zone_a', 'zone_b',
    'closing_kph', 'share_a', 'damage_a', 'damage_b', 'severity', 'inferred', 'reports_apart_s' })
  ticking(true)
  print('[PhoenixRM] Contacts log (test): started, writing ' .. M.file)
  notice(pid, 'Started. Every game logs its own contacts; nothing about the race changes.')
  MP.TriggerClientEvent(-1, 'RM_ContactLog', 'on')
  push()
end

local function stopLog(pid)
  stop()
  local s = M.stats
  local total = s.confirmed + s.unconfirmed
  local agree = total > 0 and round(s.confirmed * 100 / total) or 0
  print(string.format('[PhoenixRM] Contacts log (test): stopped. %d contacts, %d seen by both games '
    .. '(%d%%), %d by one only, %d reports dropped, %d refused. %s', total, s.confirmed, agree, s.unconfirmed,
    s.dropped, s.rejected, M.file))
  notice(pid, string.format('Stopped: %d contacts, %d seen by both games (%d%%), %d by one only. %s',
    total, s.confirmed, agree, s.unconfirmed, M.file))
end

local function openLab(pid)
  fresh()
  M.file = nil
  M.on = 'lab'
  M.lab = { pid = pid, name = nameOf(pid), score = {}, results = {} }
  ticking(true)
  print('[PhoenixRM] Contact Lab: opened by ' .. M.lab.name)
  MP.TriggerClientEvent(pid, 'RM_ContactLog', 'lab')
  push()
end

-- RM_ContactLog: 'on' or 'off' (the log), 'lab' (the Contact Lab; 'off' closes
-- it). The full admin tier's.
function M.set(pid, want)
  if not host.requireFull(pid) then return end
  pid = tonumber(pid)
  if want ~= 'on' and want ~= 'lab' then
    if M.on == 'log' then return stopLog(pid) end
    if M.on == 'lab' then return stop(pid ~= M.lab.pid and nameOf(pid) .. ' closed it' or nil) end
    return push()
  end
  if want == 'on' then
    if M.on == 'log' then return push() end
    if M.on == 'lab' then return notice(pid, 'Close the Contact Lab first: it is open for ' .. M.lab.name .. '.') end
    return startLog(pid)
  end
  if M.on == 'lab' and M.lab.pid == pid then return push() end
  if M.on == 'lab' then return notice(pid, 'It is open for ' .. M.lab.name .. '.', 'Contact Lab') end
  if M.on == 'log' then return notice(pid, 'Stop the contacts log first.', 'Contact Lab') end
  if not host.idle() then return notice(pid, 'Not while a session is under way.', 'Contact Lab') end
  openLab(pid)
end

-- RM_ContactLab from the admin whose lab it is: a scenario starting, over or
-- given up, or the scoreboard cleared.
function M.labEvent(pid, raw)
  pid = tonumber(pid)
  if M.on ~= 'lab' or pid ~= M.lab.pid or not host.isFull(pid) then return end
  if type(raw) ~= 'string' or #raw > 400 then return end
  local ok, data = pcall(Util.JsonDecode, raw)
  if not ok or type(data) ~= 'table' then return end
  local lab = M.lab
  if data.what == 'clear' then
    lab.score, lab.results, lab.last, scored, recent = {}, {}, nil, {}, {}
    return push()
  end
  if data.what == 'after' then return M.fate(pid, data) end
  local id = within(data.run, 1e6)
  if data.what == 'run' then
    local s = scenario(data.scenario)
    if not s or not id or type(data.cars) ~= 'table' then return end
    local index = {}
    for i = 1, s.cars do
      local from, vid = carOf(data.cars[i])
      if from ~= pid or not exists(from, vid) or index[from .. '-' .. vid] then return end
      index[from .. '-' .. vid] = i
    end
    local lag = type(data.lag) == 'string' and data.lag:match('^%d+/%d+/%d+$') or nil
    if lag == '0/0/0' then lag = nil end
    -- Every run stands alone: a repeat hit from the last one is not this one's.
    scored = {}
    lab.run = { id = id, scenario = s.id, at = M.now(), index = index, contacts = {}, lag = lag }
    return push()
  end
  if not lab.run or lab.run.id ~= id then return end
  if data.what == 'done' then lab.run.done = true
  elseif data.what == 'cancel' then lab.run = nil; dirty = true end
end

-- Twice a second while it is on: sweep, judge, and tell the panel once.
function M.tick()
  if M.scoring then
    M.sweep()
    if host.onTick then host.onTick() end
  end
  if not M.on then return ticking(M.scoring) end
  if M.on == 'lab' then
    if not host.isFull(M.lab.pid) then return stop('its admin left or logged out') end
    if not host.idle() then return stop('a session is starting') end
  end
  if not M.scoring then M.sweep() end
  if M.on == 'lab' then judgeRun() end
  if dirty then push() end
end

-- A game that asks for the state (joining, or its UI reloading) is told what
-- is running.
function M.joined(pid)
  if M.on == 'log' or M.scoring then MP.TriggerClientEvent(pid, 'RM_ContactLog', 'on')
  elseif M.on == 'lab' and tonumber(pid) == M.lab.pid then MP.TriggerClientEvent(pid, 'RM_ContactLog', 'lab') end
end

-- ---------------------------------------------------------------------------
-- The full admins' panel: nil for everyone else
-- ---------------------------------------------------------------------------
local function row(c)
  local points = {}
  local again = false
  for car, n in pairs(c.points or {}) do
    points[#points + 1] = { car = car, n = n, why = c.why and c.why[car] }
    if c.why and c.why[car] == 'again' then again = true end
  end
  table.sort(points, function (x, y) return x.car < y.car end)
  -- What race control's list would make of it (incidents.lua).
  local after = c.confirmed and M.followed(c, M.FOLLOW) or {}
  return { n = c.n, t = c.time, a = c.a, b = c.b, by = c.by, za = c.zoneA, zb = c.zoneB, kph = c.kph, share = c.share,
    da = c.dmgA, db = c.dmgB, sev = c.severity, ok = c.confirmed, inf = c.inferred or nil,
    pts = points, again = again or nil, cause = M.cause(c), after = after,
    inc = c.confirmed and (c.severity ~= 'light' or #after > 0) or nil,
    door = (c.doorA and c.a or c.doorB and c.b) or nil }
end

function M.snapshot(pid)
  if not host.isFull(pid) then return nil end
  local s = M.stats
  if not s then return { on = false } end
  local unsupported = {}
  for name, why in pairs(s.unsupported) do unsupported[#unsupported + 1] = name .. ': ' .. why end
  table.sort(unsupported)
  local out = {
    on = M.on == 'log', file = M.file, confirmed = s.confirmed, unconfirmed = s.unconfirmed,
    waiting = #M.pending, dropped = s.dropped, rejected = s.rejected,
    refusedWhy = s.refusedWhy,
    unsupported = #unsupported > 0 and table.concat(unsupported, '; ') or nil,
  }
  if M.on ~= 'lab' then return out end
  local lab = M.lab
  out.labBy = lab.name
  if tonumber(pid) ~= lab.pid then return out end
  local rows, score, list = {}, {}, {}
  for i, c in ipairs(recent) do rows[i] = row(c) end
  for car, v in pairs(lab.score) do
    score[#score + 1] = { car = car, hits = v.hits, light = v.light, medium = v.medium, heavy = v.heavy, points = v.points }
  end
  table.sort(score, function (x, y) return x.points > y.points or (x.points == y.points and x.car < y.car) end)
  for i, sc in ipairs(M.SCENARIOS) do
    local r = lab.results[sc.id]
    list[i] = { id = sc.id, name = sc.name, cars = sc.cars, expects = M.expects(sc),
      pass = r and r.pass, text = r and r.text }
  end
  out.lab = { recent = rows, score = score, scenarios = list, last = lab.last,
    running = lab.run and lab.run.scenario or nil }
  return out
end

function M.init(h)
  host = h
  M.host = h
  function RM_onContact(pid, raw) M.report(pid, raw) end
  function RM_onContactLog(pid, raw) M.set(pid, raw) end
  function RM_onContactLab(pid, raw) M.labEvent(pid, raw) end
  function RM_ContactTick() M.tick() end
end

return M
