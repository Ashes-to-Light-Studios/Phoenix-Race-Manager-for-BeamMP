-- Race Manager: CONTACTS LOG, a test build (docs/plans/PRLM-LINK.md, "Contacts
-- between cars").
--
-- The question it answers: can PRM tell when two cars touch? Each game reports
-- its OWN car's contacts with other players' cars (contacts.lua on the GE
-- side). A report from A about B and one from B about A within WINDOW seconds
-- is a contact both games saw ("both"); a report the other game never matched
-- is "one-sided" (lag can make a hit that only happened on one screen).
--
-- LOG ONLY. Off until a full admin presses Start, never on at boot, and it
-- changes nothing about a race: no results, no penalties, no chat. Each run is
-- a CSV in Data/contacts, and Stop prints how often the two sides agreed.
--
-- Loaded with pcall(require) and installed through M.init, like prlm.lua: the
-- RM_* globals are defined there, not at file scope.

local M = {}
local host

M.paths = { data = 'Resources/Server/PhoenixRM Server/Data' }
M.WINDOW = 2          -- seconds between A's and B's reports of one contact
M.PER_SECOND = 10     -- reports a player may send a second; the rest are dropped
M.on = false
M.file = nil          -- the CSV this run writes
M.pending = {}        -- reports waiting for the other side: { from, to, at, lap, dmg }
M.stats = nil         -- { reports, both, oneSided, dropped, unsupported = { [name] = why } }
local rate = {}       -- pid -> { at, n }

local function at(p) return p end

local function path() return M.paths.data .. '/contacts' end

local function line(fields)
  if not M.file then return end
  local f = io.open(at(M.file), 'a')
  if not f then return end
  local out = {}
  for i, v in ipairs(fields) do
    local s = tostring(v == nil and '' or v):gsub('[\r\n,"]', ' ')
    out[i] = s
  end
  f:write(table.concat(out, ','), '\n')
  f:close()
end

local function nameOf(pid)
  local n = MP.GetPlayerName(pid)
  return type(n) == 'string' and n ~= '' and n or ('#' .. tostring(pid))
end

local function lapOf(pid)
  local rec = host.players[pid]
  return rec and rec.currentLap or ''
end

local function push() if host.pushAdmins then host.pushAdmins() end end

local function notice(pid, msg)
  if pid then
    MP.TriggerClientEvent(pid, 'RM_Notice', Util.JsonEncode({
      kind = 'session', msg = 'Contacts log', sub = msg }))
  end
end

-- Reports the other side never matched, once their window is over.
function M.sweep(now)
  now = now or os.time()
  local keep = {}
  for _, r in ipairs(M.pending) do
    if now - r.at > M.WINDOW then
      M.stats.oneSided = M.stats.oneSided + 1
      line({ os.date('!%H:%M:%S', r.at), r.lap, nameOf(r.from), nameOf(r.to), 'one-sided', r.dmg, '' })
    else
      keep[#keep + 1] = r
    end
  end
  M.pending = keep
end

-- RM_Contact from a game: { other = "<pid>-<vid>", dmg = number } when its car
-- touched another player's, or { unsupported = "why" } once, when the game
-- cannot tell (the spike's other answer).
function M.report(pid, raw)
  if not M.on then return end
  pid = tonumber(pid)
  if not pid then return end
  local ok, data = pcall(Util.JsonDecode, raw or '')
  if not ok or type(data) ~= 'table' then return end
  if type(data.unsupported) == 'string' then
    M.stats.unsupported[nameOf(pid)] = data.unsupported:sub(1, 120)
    line({ os.date('!%H:%M:%S'), '', nameOf(pid), '', 'unsupported', '', data.unsupported:sub(1, 120) })
    return push()
  end
  local now = os.time()
  local r = rate[pid]
  if not r or r.at ~= now then r = { at = now, n = 0 }; rate[pid] = r end
  r.n = r.n + 1
  if r.n > M.PER_SECOND then
    M.stats.dropped = M.stats.dropped + 1
    return
  end
  local other = tonumber(type(data.other) == 'string' and data.other:match('^(%d+)%-%d+$') or nil)
  if not other or other == pid or not MP.GetPlayerName(other) then return end
  local dmg = tonumber(data.dmg)
  dmg = dmg and math.floor(dmg + 0.5) or ''
  M.stats.reports = M.stats.reports + 1
  M.sweep(now)
  for i, p in ipairs(M.pending) do
    if p.from == other and p.to == pid then
      table.remove(M.pending, i)
      M.stats.both = M.stats.both + 1
      line({ os.date('!%H:%M:%S', p.at), p.lap, nameOf(other), nameOf(pid), 'both', p.dmg, dmg })
      return push()
    end
  end
  M.pending[#M.pending + 1] = { from = pid, to = other, at = now, lap = lapOf(pid), dmg = dmg }
  push()
end

local function tellAll(on)
  MP.TriggerClientEvent(-1, 'RM_ContactLog', on and 'on' or 'off')
end

-- Start or Stop: the full admin tier's.
function M.set(pid, want)
  if not host.requireFull(pid) then return end
  want = want == 'on'
  if want == M.on then return push() end
  if want then
    host.makeDirectory(at(path()))
    M.file = path() .. '/contacts_' .. os.date('%Y-%m-%d_%H-%M-%S') .. '.csv'
    M.pending, rate = {}, {}
    M.stats = { reports = 0, both = 0, oneSided = 0, dropped = 0, unsupported = {} }
    M.on = true
    line({ 'time_utc', 'lap', 'reported_by', 'touched', 'seen_by', 'damage_a', 'damage_b' })
    print('[RaceManager] Contacts log (test): started, writing ' .. M.file)
    notice(pid, 'Started. Every game logs its own contacts; nothing about the race changes.')
  else
    M.sweep(math.huge)
    M.on = false
    local s = M.stats
    local total = s.both + s.oneSided
    local agree = total > 0 and math.floor(s.both * 100 / total + 0.5) or 0
    print(string.format('[RaceManager] Contacts log (test): stopped. %d contacts, %d seen by both games '
      .. '(%d%%), %d one-sided, %d reports dropped. %s', total, s.both, agree, s.oneSided, s.dropped, M.file))
    notice(pid, string.format('Stopped: %d contacts, %d seen by both games, %d one-sided. %s',
      total, s.both, s.oneSided, M.file))
  end
  tellAll(M.on)
  push()
end

-- A game that asks for the state (joining, or its UI reloading) is told to
-- log if a run is on.
function M.joined(pid)
  if M.on then MP.TriggerClientEvent(pid, 'RM_ContactLog', 'on') end
end

-- The full admins' row: nil for everyone else.
function M.snapshot(pid)
  if not host.isFull(pid) then return nil end
  local s = M.stats
  if not s then return { on = false } end
  local unsupported = {}
  for name, why in pairs(s.unsupported) do unsupported[#unsupported + 1] = name .. ': ' .. why end
  table.sort(unsupported)
  return {
    on = M.on, file = M.file, both = s.both, oneSided = s.oneSided,
    waiting = #M.pending, dropped = s.dropped,
    unsupported = #unsupported > 0 and table.concat(unsupported, '; ') or nil,
  }
end

function M.init(h)
  host = h
  M.host = h
  function RM_onContact(pid, raw) M.report(pid, raw) end
  function RM_onContactLog(pid, raw) M.set(pid, raw) end
end

return M
