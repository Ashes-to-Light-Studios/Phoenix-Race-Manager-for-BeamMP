-- PhoenixRM: HITS AND TAKEDOWNS, scored in a derby or a banger race
-- (docs/REFERENCE.md, "Hits and takedowns"). Off until an admin turns the rule
-- on; while it is off nothing here runs and no game watches for contacts.
--
-- contacts.lua finds the contacts, pairs the two games' reports and judges who
-- did it. This keeps the score of one session: it starts at the green, ends
-- with the session, and works from the rules as they stood at the green.
--
-- ONLY A CONFIRMED CONTACT SCORES. A contact one game alone reported is counted
-- (the share both games saw is what says whether to trust the scores) and gives
-- nobody anything.
--
-- The score is on the driver's own record (`rec.hit`), so it follows a driver
-- who drops out and comes back:
--   n hits that counted, p points, t takedowns, l m h hits by grade, f fouls.
--
-- Loaded through race.optional and installed through M.init, like prlm.lua:
-- the RM_* global is defined there, not at file scope.

local M = {}
local host, race, contacts

M.STOOD = 1.0     -- a car that stood this long was standing, not turning round
M.SHOVE = 2.0     -- and one hit while standing is still that car this long after
M.JITTER = 0.3    -- seconds the two reports of one moment may disagree by
M.AGREE = 80      -- under this percent seen by both games, the admins are told

local S = nil     -- the session being scored
M.last = nil      -- the one just over: results, awards, the League Manager
M.KEYS = {}       -- the rules an admin may set from the panel

-- 3 for 3.0, 1.5 for 1.5, never 0.99000000000001.
local function tidy(n)
  n = math.floor(n * 100 + 0.5) / 100
  return n == math.floor(n) and math.floor(n) or n
end
local function show(n) return string.format('%g', math.floor((n or 0) * 10 + 0.5) / 10) end
M.show = show

-- The rules in force. contacts.RULES stands in without rules.lua.
function M.rules()
  local D = contacts.RULES
  local function rule(key, other)
    if race[key] == nil then return other end
    return race[key]
  end
  return {
    light = rule('hitLight', D.light), medium = rule('hitMedium', D.medium), heavy = rule('hitHeavy', D.heavy),
    mutual = rule('hitMutual', D.mutual), out = rule('hitOut', D.out), again = rule('hitRepeatSeconds', D.again),
    door = rule('hitDoorFoul', D.door), takedown = rule('hitTakedown', 10), window = rule('hitTakedownSeconds', 5),
  }
end

local function pidOf(car) return tonumber(car:match('^(%d+)%-')) end

local function rivalOf(c, car) return car == c.a and c.b or c.a end

-- ---------------------------------------------------------------------------
-- Who was in it, and when it counted, at the moment of a touch
-- ---------------------------------------------------------------------------
-- A contact is judged up to EXPIRE seconds after it happened, so what counts is
-- how things stood then: the crash that brings the caution out still scores.
local IN = {
  race = function (rec) return rec.status == 'racing' and not rec.joinOut end,
  derby = function (rec) return rec.status == 'alive' or rec.status == 'winner' end,
}

-- From every broadcast: a few comparisons, and none while nothing is scored.
function M.sync()
  if not S then return end
  local live = host.live(S.kind)
  if live == nil then return M.finish() end
  local now = contacts.now()
  if not live then
    S.quietFrom = S.quietFrom or now
  elseif S.quietFrom then
    S.quiet[#S.quiet + 1] = { S.quietFrom, now }
    S.quietFrom = nil
  end
  for pid, rec in pairs(host.field(S.kind)) do
    if IN[S.kind](rec) then
      S.since[pid], S.out[pid] = S.since[pid] or now, nil
    elseif S.since[pid] and not S.out[pid] then
      S.out[pid] = now
    end
  end
end

-- 'in', 'out', or nil for a car that was not part of it yet, or at all.
local function was(pid, at)
  if not S.since[pid] or at < S.since[pid] then return nil end
  return S.out[pid] and at >= S.out[pid] and 'out' or 'in'
end

local function quiet(at)
  if S.quietFrom and at >= S.quietFrom then return true end
  for _, q in ipairs(S.quiet) do
    if at >= q[1] and at < q[2] then return true end
  end
  return false
end

local function board(pid)
  local rec = host.field(S.kind)[pid]
  if not rec then return nil end
  rec.hit = rec.hit or { n = 0, p = 0 }
  return rec.hit, rec
end

local function tally(h, key, n) h[key] = tidy((h[key] or 0) + n) end

-- ---------------------------------------------------------------------------
-- A contact, judged
-- ---------------------------------------------------------------------------
-- What a car's own takedown is worked out from: every hit it took, who from
-- (nil when it was its own doing, or cannot count) and how long it had stood.
local function remember(c, car, still, counts)
  if not still then return end
  local pid, from = pidOf(car), rivalOf(c, car)
  local by = counts and (c.by == nil or c.by == from) and was(pidOf(from), c.at) == 'in'
    and c.kph >= contacts.GRADES.still * 3.6 and pidOf(from) or nil
  local door = car == c.a and c.doorA or car == c.b and c.doorB
  local list = S.hits[pid] or {}
  S.hits[pid] = list
  list[#list + 1] = { at = c.at, still = still, by = by, foul = by and S.rules.door and door or nil }
  if #list > 40 then table.remove(list, 1) end
end

-- From contacts.lua, for each contact once it is settled.
function M.contact(c)
  if not S then return end
  M.sync()
  if not S then return end
  local a, b = pidOf(c.a), pidOf(c.b)
  local stateA, stateB = was(a, c.at), was(b, c.at)
  if not (stateA and stateB) then return end
  if c.confirmed then S.both = S.both + 1 else S.one = S.one + 1 end
  local counts = c.confirmed and not quiet(c.at)
  if S.kind == 'derby' then
    remember(c, c.a, c.stillA, counts)
    remember(c, c.b, c.stillB, counts)
  end
  if not counts then return end
  local points, why = contacts.points(c, S.memo, S.rules, { [c.a] = stateA == 'out', [c.b] = stateB == 'out' })
  for car, n in pairs(points) do
    local h, rec = nil, nil
    if (car == c.a and stateA or stateB) == 'in' then h, rec = board(pidOf(car)) end
    if h then
      tally(h, 'p', n)
      if not why[car] then
        tally(h, 'n', 1)
        tally(h, c.severity:sub(1, 1), 1)
      elseif why[car] == 'door' then
        tally(h, 'f', 1)
        host.tellAdmins(string.format('%s hit %s on the driver\'s door: no points.', host.displayName(rec),
          host.displayName(host.field(S.kind)[pidOf(rivalOf(c, car))])), 'Door foul')
      end
    end
  end
end

-- ---------------------------------------------------------------------------
-- Takedowns
-- ---------------------------------------------------------------------------
-- Who put a car out: the last car to land a confirmed hit on it while it was
-- still moving, no more than `window` seconds before it stopped for good (or
-- left the arena), at `stop`. A hit on the car once it stood earns nothing AND
-- its shove restarted that car's stopped timer, so the stop goes back to when
-- it was already standing. Returns the attacker's id, or nil.
function M.creditFor(list, stop, window)
  local hits = {}
  for i, h in ipairs(list) do hits[i] = h end
  table.sort(hits, function (x, y) return x.at > y.at end)
  local function shoved(h, i)
    for j = i + 1, #hits do
      if h.at - hits[j].at > M.SHOVE then return false end
      if hits[j].still >= M.STOOD then return true end
    end
    return false
  end
  for i, h in ipairs(hits) do
    if h.at > stop + M.JITTER or (h.still > 0 and h.at - h.still > stop - M.JITTER) then
      -- After the stop, on a car it did not move.
    elseif h.still >= M.STOOD then
      stop = h.at - h.still
    elseif not shoved(h, i) then
      if stop - h.at > window then return nil end
      -- A foul ends it: no takedown for the foul, nor for whoever hit before.
      if h.foul then return nil end
      if h.by then return h.by end
    end
  end
  return nil
end

local function judge(q)
  local list = S.hits[q.pid] or {}
  local by = M.creditFor(list, q.at, S.rules.window)
  -- A life lost is settled here: the next one starts from nothing.
  local after = {}
  for _, h in ipairs(list) do
    if h.at > q.told then after[#after + 1] = h end
  end
  S.hits[q.pid] = after
  local victim = host.field(S.kind)[q.pid]
  local h, rec
  if by then h, rec = board(by) end
  if not (h and victim) then return end
  tally(h, 't', 1)
  tally(h, 'p', S.rules.takedown)
  local who, whom = host.displayName(rec), host.displayName(victim)
  victim.takenBy = who
  S.takedowns[#S.takedowns + 1] = { by = by, victim = q.pid, byName = who, victimName = whom, time = q.time, how = q.how }
  MP.SendChatMessage(-1, string.format('[PhoenixRM] TAKEDOWN: %s took out %s.', who, whom))
  print(string.format('[PhoenixRM] Hits: takedown, %s on %s', who, whom))
end

-- A car is out of the derby, or has lost a life: it stopped for good, or left
-- the arena, `ago` seconds back. Judged once no report from then can still come.
function M.down(pid, ago, how, time)
  if not S or S.kind ~= 'derby' then return end
  local now = contacts.now()
  S.downs[#S.downs + 1] = { pid = pid, at = now - ago, told = now, how = how, time = time }
  M.tick()
end

-- With contacts.lua's sweep, twice a second.
function M.tick()
  if not S then return end
  local now, keep = contacts.now(), {}
  for _, q in ipairs(S.downs) do
    if now >= q.at + contacts.EXPIRE + M.JITTER then judge(q) else keep[#keep + 1] = q end
  end
  S.downs = keep
  M.sync()
end

-- ---------------------------------------------------------------------------
-- A session
-- ---------------------------------------------------------------------------
-- At every green, scored or not: the last session's score must not be printed
-- under this one. Returns true when this one is scored.
function M.start(kind)
  if S then M.finish() end
  M.last = nil
  if race[kind == 'derby' and 'hitsDerby' or 'hitsRace'] ~= true then return false end
  S = { kind = kind, rules = M.rules(), since = {}, out = {}, quiet = {}, hits = {}, memo = {}, downs = {},
    takedowns = {}, both = 0, one = 0 }
  for _, rec in pairs(host.field(kind)) do rec.hit, rec.takenBy = nil, nil end
  contacts.score(true)
  M.sync()
  print('[PhoenixRM] Hits: scoring this ' .. kind)
  return true
end

-- "41 contacts, 36 seen by both games (88%)", and that percent.
local function agreement(L)
  local total = L.both + L.one
  if total == 0 then return 'no contacts', nil end
  local pct = math.floor(L.both * 100 / total + 0.5)
  return string.format('%d contact%s, %d seen by both games (%d%%)', total, total == 1 and '' or 's', L.both, pct), pct
end

function M.finish()
  if not S then return end
  for _, q in ipairs(S.downs) do judge(q) end
  local L = { kind = S.kind, rules = S.rules, takedowns = S.takedowns, both = S.both, one = S.one }
  S, M.last = nil, L
  contacts.score(false)
  local text, pct = agreement(L)
  local low = pct and pct < M.AGREE
  text = text .. (low and string.format('. Under %d%%: many real hits went unscored.', M.AGREE) or '.')
  print('[PhoenixRM] Hits: ' .. text)
  host.tellAdmins(text:sub(1, 1):upper() .. text:sub(2), 'Hits scored')
end

-- Is there a hit score to show for this kind of session: one under way, or the
-- one just over?
function M.board(kind, over)
  if S then return S.kind == kind end
  return over == true and M.last ~= nil and M.last.kind == kind
end

-- Most Lethal: the most takedowns. Best Wrecker: the most points. `list` is the
-- classification, which breaks the last tie. nil when nobody earned it.
function M.best(kind, list)
  if not (M.last and M.last.kind == kind) then return nil end
  local keys = kind == 'derby' and { 't', 'p', 'n' } or { 'p', 'h', 'n' }
  local top
  for _, rec in ipairs(list) do
    local h = rec.hit
    if h and (h[keys[1]] or 0) > 0 then
      local better = top == nil
      for _, k in ipairs(top and keys or {}) do
        local x, y = h[k] or 0, top.hit[k] or 0
        if x ~= y then better = x > y; break end
      end
      if better then top = rec end
    end
  end
  return top
end

-- Said to everyone as the session ends. Returns the award for the board.
function M.announce(kind, list)
  local top = M.best(kind, list)
  if not top then return nil end
  local name, h = host.displayName(top), top.hit
  local what = kind == 'derby' and 'MOST LETHAL' or 'BEST WRECKER'
  local first = kind == 'derby' and string.format('%s takedown%s, ', show(h.t), h.t == 1 and '' or 's') or ''
  MP.SendChatMessage(-1, string.format('[PhoenixRM] %s: %s (%s%s points).', what, name, first, show(h.p)))
  return { name = name, t = h.t, p = h.p }
end

-- ---------------------------------------------------------------------------
-- The results file
-- ---------------------------------------------------------------------------
function M.results(kind, list)
  local L = M.last
  if not (L and L.kind == kind) then return {} end
  local R, derby = L.rules, kind == 'derby'
  local lines = {}
  local function put(...) lines[#lines + 1] = string.format(...) end
  put('')
  put('--- %s ---', derby and 'HITS AND TAKEDOWNS' or 'HITS')
  put(' Light %s, medium %s, heavy %s, mutual %d%% each%s. The same car again within %ds: 0', show(R.light),
    show(R.medium), show(R.heavy), R.mutual, derby and ', takedown ' .. show(R.takedown) or '', R.again)
  local rows = {}
  for i, rec in ipairs(list) do rows[i] = { rec = rec, h = rec.hit or {}, i = i } end
  table.sort(rows, function (x, y)
    local p, q = x.h.p or 0, y.h.p or 0
    if p ~= q then return p > q end
    return x.i < y.i
  end)
  local function row(name, h, ...)
    local cells = { ... }
    local out = string.format('%-28s %-7s', name, cells[1])
    if derby then out = out .. string.format(' %-10s', cells[2]) end
    out = out .. string.format(' %-5s %-6s %-7s %-6s', cells[3], cells[4], cells[5], cells[6])
    if R.door then out = out .. ' ' .. cells[7] end
    lines[#lines + 1] = (out:gsub('%s+$', ''))
  end
  row('Driver', nil, 'Points', 'Takedowns', 'Hits', 'Light', 'Medium', 'Heavy', 'Door fouls')
  for _, r in ipairs(rows) do
    local h = r.h
    row(host.displayName(r.rec), h, show(h.p), show(h.t), show(h.n), show(h.l), show(h.m), show(h.h), show(h.f))
  end
  local top = M.best(kind, list)
  if top then
    put('')
    if derby then
      put(' MOST LETHAL: %s  (%s takedown%s, %s points)', host.displayName(top), show(top.hit.t),
        top.hit.t == 1 and '' or 's', show(top.hit.p))
    else
      put(' BEST WRECKER: %s  (%s points, %s hit%s)', host.displayName(top), show(top.hit.p), show(top.hit.n),
        top.hit.n == 1 and '' or 's')
    end
  end
  if #L.takedowns > 0 then
    put('')
    put(' TAKEDOWNS')
    for _, t in ipairs(L.takedowns) do
      put('  %d:%02d  %s took out %s (%s)', math.floor((t.time or 0) / 60), math.floor((t.time or 0) % 60),
        t.byName, t.victimName, t.how)
    end
  end
  put('')
  put(' Contacts between cars: %s. One seen by one game alone scores nothing.', (agreement(L)))
  return lines
end

-- ---------------------------------------------------------------------------
-- The panel
-- ---------------------------------------------------------------------------
-- The rules, for the settings: an admin's own sends, and the one broadcast
-- after a change (a loaded ruleset and the console change them too).
local sent = {}
function M.wire(targetPid, isAdmin)
  if targetPid and not isAdmin then return nil end
  local out, moved = {}, false
  for _, key in ipairs(M.KEYS) do
    out[key] = race[key]
    if sent[key] ~= race[key] then moved = true end
  end
  if targetPid then return out end
  if not moved then return nil end
  sent = out
  return out
end

-- RM_SetHitRule: { key, value }, from either admin tier, as every race rule is.
function M.setRule(pid, raw)
  if not host.requireAuth(pid) then return end
  if type(raw) ~= 'string' or #raw > 200 then return end
  local ok, d = pcall(Util.JsonDecode, raw)
  if not ok or type(d) ~= 'table' then return end
  local known = false
  for _, key in ipairs(M.KEYS) do if key == d.key then known = true end end
  local v = d.value
  if type(v) == 'boolean' then v = v and 'on' or 'off' end
  if not known or (type(v) ~= 'string' and type(v) ~= 'number') then return end
  local done, why
  if race.derbyUnderWay() then why = 'Not while a derby is formed up or running.'
  else done, why = race.rules.setOne(d.key, v) end
  if done then
    print(string.format('[PhoenixRM] Hits: %s set to %s by %s', d.key, tostring(race[d.key]),
      tostring(MP.GetPlayerName(pid) or pid)))
    return
  end
  MP.TriggerClientEvent(pid, 'RM_Notice', Util.JsonEncode({ kind = 'session', msg = 'Hit scoring', sub = why }))
end

function M.init(h)
  host, race, contacts = h, h.race, h.contacts
  S, M.last, M.KEYS, sent = nil, nil, {}, {}
  if race.rules then
    for _, s in ipairs(race.rules.SPEC) do
      if s[1]:match('^hit') then M.KEYS[#M.KEYS + 1] = s[1] end
    end
  end
  function RM_onSetHitRule(pid, raw) M.setRule(pid, raw) end
end

return M
