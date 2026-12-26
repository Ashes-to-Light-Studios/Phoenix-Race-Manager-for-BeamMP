-- PhoenixRM: RACE CONTROL'S CONTACTS LIST (docs/REFERENCE.md, "Contacts and
-- incidents in race control"). Every contact between two cars in a race: the
-- lap, where on the track, both drivers, how hard, whether both games saw it.
-- Off until an admin turns the rule on; while it is off nothing here runs.
--
-- A contact is raised to an INCIDENT when it was medium or heavy, or when within
-- incidentSeconds a car in it spun, left the track, stopped, reset or lost a
-- place. With it goes the likely cause and why (contacts.cause).
--
-- IT ONLY LISTS. Nothing here penalizes anyone or tells a driver anything: an
-- admin looks and decides. A contact one game alone saw is listed as that, is
-- never an incident, and names no cause.
--
-- Left out: cautions, red flags, the pace lap, ghosted cars (contacts.lua drops
-- those), and cars not in the race.
--
-- Loaded through race.optional and installed through M.init, like prlm.lua.

local M = {}
local host, race, contacts

M.KEEP = 200      -- contacts kept from one race
M.SHOW = 40       -- the newest of them sent to the panel
M.BEHIND = 0.5    -- seconds the running order trails the road
M.TAIL = 1        -- and past the last report: how long the end of a race is waited for

local S = nil     -- the race being watched
local L = nil     -- its list, kept after the flag until the next green
local dirty = false

local function pidOf(car) return tonumber(car:match('^(%d+)%-')) end

-- A driver is their RECORD here, never the id their car was seen under: that one
-- goes to the next player to join. The panel is sent the id the record has now.

-- ---------------------------------------------------------------------------
-- The running order, as it changes
-- ---------------------------------------------------------------------------
-- From assignPositions, for every car on every pass: one comparison when its
-- place is what it was.
function M.place(rec)
  if not S or S.over then return end
  local t = S.places[rec]
  if t and t[#t].pos == rec.position then return end
  t = t or {}
  S.places[rec] = t
  t[#t + 1] = { at = contacts.now(), pos = rec.position, pit = rec.pitLane == true }
  if #t > 40 then table.remove(t, 1) end
end

-- Did it drop a place in the seconds after `at`? Not one lost in the pits.
local function dropped(rec, at)
  local before
  for _, p in ipairs(S.places[rec] or {}) do
    if p.at <= at + M.BEHIND then before = p.pos
    elseif p.at > at + S.seconds + M.BEHIND then return false
    elseif before and p.pos > before and not p.pit then return true end
  end
  return false
end

-- ---------------------------------------------------------------------------
-- A contact, and whether it is an incident
-- ---------------------------------------------------------------------------
local SAID = { spin = 'spun', off = 'left the track', stop = 'stopped', reset = 'reset', place = 'lost a place' }

-- "120 m before checkpoint 4". The last gate of a lap is the line.
local function where(c)
  if not c.cp then return nil end
  local n, gates = c.cp + 1, race.slotCount or 0
  local to = gates > 0 and n >= gates and 'the line' or 'checkpoint ' .. n
  return c.dist and string.format('%.0f m before %s', c.dist, to) or 'before ' .. to
end

local function judge(e)
  local c, why = e.c, {}
  if not c.confirmed then return end
  for _, f in ipairs(contacts.followed(c, S.seconds)) do
    local rec = f.car == c.a and e.recA or e.recB
    -- A stop in the pits is a pit stop.
    if not (f.what == 'stop' and rec.pitLane) then why[#why + 1] = f end
  end
  if dropped(e.recA, c.at) then why[#why + 1] = { car = c.a, what = 'place' } end
  if dropped(e.recB, c.at) then why[#why + 1] = { car = c.b, what = 'place' } end
  -- What was said once stays said, though the order may swap back.
  for _, f in ipairs(why) do
    local key = f.car .. f.what
    if not e.seen[key] then
      e.seen[key] = true
      e.why[#e.why + 1] = (f.car == c.a and e.nameA or e.nameB) .. ' ' .. SAID[f.what]
      dirty = true
    end
  end
  if not e.incident and (c.severity ~= 'light' or #e.why > 0) then
    e.incident, L.incidents, dirty = true, L.incidents + 1, true
  end
end

-- From contacts.lua, for each contact once it is settled.
function M.contact(c)
  if not S then return end
  M.sync()
  if not S or (S.over and c.at >= S.over) then return end
  local a, b = pidOf(c.a), pidOf(c.b)
  if S.roll.was(a, c.at) ~= 'in' or S.roll.was(b, c.at) ~= 'in' or S.roll.quiet(c.at) then return end
  local recA, recB = host.players[a], host.players[b]
  if not (recA and recB) then return end
  L.count = L.count + 1
  local e = { c = c, n = L.count, recA = recA, recB = recB,
    nameA = host.displayName(recA), nameB = host.displayName(recB),
    time = math.max((race.time or 0) - (contacts.now() - c.at), 0), where = where(c), why = {}, seen = {} }
  table.insert(L.list, 1, e)
  L.list[M.KEEP + 1] = nil
  S.open[#S.open + 1] = e
  dirty = true
  judge(e)
end

-- ---------------------------------------------------------------------------
-- A race
-- ---------------------------------------------------------------------------
-- From every broadcast. The race ends as its last car crosses the line, and a
-- contact just before that still has a report on its way: waited for.
function M.sync()
  if S and not S.over and not S.roll.sync() then S.over = contacts.now() end
end

local function finish()
  for _, e in ipairs(S.open) do judge(e) end
  S = nil
  contacts.score(false, 'incidents')
  print(string.format('[PhoenixRM] Contacts list: %d contact%s, %d incident%s', L.count, L.count == 1 and '' or 's',
    L.incidents, L.incidents == 1 and '' or 's'))
end

-- With contacts.lua's sweep, twice a second: the list goes out when it changed.
function M.tick()
  if S then
    M.sync()
    local now, keep = contacts.now(), {}
    for _, e in ipairs(S.open) do
      judge(e)
      if now <= e.c.at + S.seconds + contacts.EXPIRE then keep[#keep + 1] = e end
    end
    S.open = keep
    if S.over and now > S.over + contacts.EXPIRE + M.TAIL then finish() end
  end
  if dirty then M.push() end
end

-- At every green, listed or not: the last race's list must not stand under this
-- one.
function M.start()
  if S then finish() end
  local had = L ~= nil
  L = nil
  if race.incidentList ~= true then
    if had then M.push() end
    return
  end
  S = { seconds = race.incidentSeconds or 5, roll = contacts.roll('race'), places = {}, open = {} }
  L = { list = {}, count = 0, incidents = 0 }
  contacts.score(true, 'incidents')
  M.sync()
  M.push()
end

-- ---------------------------------------------------------------------------
-- The panel: admins of both tiers, and nobody else
-- ---------------------------------------------------------------------------
function M.wire()
  if not L then return { on = false } end
  local rows = {}
  for i = 1, math.min(#L.list, M.SHOW) do
    local e = L.list[i]
    local c = e.c
    local a, b = e.recA.id, e.recB.id
    local by = c.confirmed and c.by and (c.by == c.a and a or b) or nil
    rows[i] = { n = e.n, time = math.floor(e.time), lapA = c.lapA, lapB = c.lapB, where = e.where,
      a = a, b = b, nameA = e.nameA, nameB = e.nameB, sev = c.severity, ok = c.confirmed,
      inc = e.incident or nil, by = by, why = e.why, cause = contacts.cause(c) }
  end
  return { on = true, count = L.count, incidents = L.incidents, list = rows }
end

function M.send(pid)
  MP.TriggerClientEvent(pid, 'RM_Incidents', Util.JsonEncode(M.wire()))
end

function M.push()
  dirty = false
  local payload
  for pid in pairs(host.admins()) do
    payload = payload or Util.JsonEncode(M.wire())
    MP.TriggerClientEvent(pid, 'RM_Incidents', payload)
  end
end

-- For a report by one driver on another (review.lua), by the ids their records
-- have now: their last contact, or their last on lap `lap` of the board. A line
-- of text, or nil.
function M.between(a, b, lap)
  for _, e in ipairs(L and L.list or {}) do
    local c, one, two = e.c, e.recA.id, e.recB.id
    if (one == a and two == b or one == b and two == a)
        and (not lap or c.lapA == lap or c.lapB == lap) then
      return string.format('#%d in the contacts list: %s%s%s', e.n, c.severity,
        c.lapA and ', lap ' .. c.lapA or '', e.where and ', ' .. e.where or '')
    end
  end
  return nil
end

function M.init(h)
  host, race, contacts = h, h.race, h.contacts
  S, L, dirty = nil, nil, false
end

return M
