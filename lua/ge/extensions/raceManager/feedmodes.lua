-- Phoenix Race Manager: THE BROADCAST FEED's derby and drag sections.
--
-- feed.lua builds the race from RM_Update; this builds the two parallel game
-- modes from their own broadcasts the same way: an explicit list of keys per
-- object (what is not named here never leaves the game), every key always
-- present, and a ready-made text beside each number an overlay binds.
--
-- RM_DragUpdate comes in two shapes: the whole board, and the pass alone (no
-- entrants, no board) up to eight times a pass. feed.lua merges the second
-- onto the first before it gets here, as the panel does.
--
-- Its own file for feed.lua's locals. The helpers it shares arrive once
-- through init().

local F = {}
local H = {}

function F.init(helpers)
  H = helpers
end

-- ---------------------------------------------------------------------------
-- The schema. docs/REFERENCE.md "Broadcast feed" names every key
-- (tests/feed_test.lua checks it does).
-- ---------------------------------------------------------------------------
local IDENTITY = { 'number', 'team', 'teamName', 'teamShort', 'teamColor', 'teamLogo', 'color' }
local function withIdentity(keys)
  for _, k in ipairs(IDENTITY) do keys[#keys + 1] = k end
  return keys
end

F.DERBY_KEYS = {
  'phase', 'phaseText', 'format', 'formatText', 'lives', 'time', 'timeText', 'over',
  'countdown', 'arena', 'entrants', 'standing', 'winner', 'winnerId', 'oobLimit', 'stopLimit',
  'players',
}
F.DERBY_PLAYER_KEYS = withIdentity({
  'id', 'name', 'account', 'position', 'posText', 'slot', 'status', 'statusText', 'out',
  'outReason', 'outAt', 'outAtText', 'lives', 'resets', 'ready',
})
F.DERBY_PLAYER_KEYS[#F.DERBY_PLAYER_KEYS + 1] = 'onCamera'

F.DRAG_KEYS = {
  'phase', 'phaseText', 'format', 'formatText', 'lanes', 'advance', 'tree', 'dialIn', 'practice',
  'round', 'roundLabel', 'roundCount', 'passIndex', 'passCount', 'passText',
  'champion', 'championId', 'lights', 'entrants', 'rounds', 'current',
}
F.DRAG_ENTRANT_KEYS = withIdentity({
  'id', 'name', 'seed', 'position', 'posText', 'status', 'statusText', 'out', 'online',
  'wins', 'losses', 'points', 'recordText', 'passes', 'outRound', 'dial', 'dialText',
  'bestET', 'bestETText', 'bestRT', 'bestRTText', 'bestSpeed', 'bestSpeedText',
  'lastET', 'lastETText', 'lastRT', 'lastRTText', 'lastSpeed', 'lastSpeedText',
})
F.DRAG_ENTRANT_KEYS[#F.DRAG_ENTRANT_KEYS + 1] = 'onCamera'
F.DRAG_ROUND_KEYS = { 'n', 'side', 'label', 'done', 'live', 'passes' }
F.DRAG_PASS_KEYS = { 'index', 'bye', 'done', 'live', 'winner', 'lanes' }
F.DRAG_LANE_KEYS = withIdentity({
  'lane', 'seed', 'id', 'name', 'dial', 'dialText', 'rt', 'rtText', 'et', 'etText',
  'speed', 'speedText', 'foul', 'brokeOut', 'dnf', 'pos', 'through', 'note',
})
F.DRAG_CURRENT_KEYS = { 'round', 'roundLabel', 'index', 'count', 'practice', 'time', 'lanes' }
F.DRAG_CURRENT_LANE_KEYS = {}
for i, k in ipairs(F.DRAG_LANE_KEYS) do F.DRAG_CURRENT_LANE_KEYS[i] = k end
for _, k in ipairs({ 'delay', 'ready', 'prestaged', 'staged', 'home' }) do
  F.DRAG_CURRENT_LANE_KEYS[#F.DRAG_CURRENT_LANE_KEYS + 1] = k
end

-- The app's words (app.js derbyPhaseLabel, DRAG_PHASE_LABEL, dragEntrantStatus).
local DERBY_PHASE_TEXT = {
  idle = 'No derby', forming = 'Forming up', countdown = 'Countdown', running = 'Live',
  finished = 'Finished',
}
local DERBY_FORMAT_TEXT = { lms = 'Last man standing', dm = 'Deathmatch' }
local DRAG_PHASE_TEXT = {
  idle = 'No ladder', ready = 'Ready', staging = 'Staging', tree = 'Tree',
  running = 'On the strip', result = 'Result', complete = 'Complete',
}
local DRAG_FORMAT_TEXT = { single = 'Single elimination', double = 'Double elimination', points = 'Points' }
local TREE_STAGES = {
  off = true, staged = true, amber1 = true, amber2 = true, amber3 = true, green = true, red = true,
}

local function str(v, max)
  if type(v) ~= 'string' then return nil end
  if max and #v > max then return v:sub(1, max) end
  return v
end

-- Three decimals: the third decides passes. Blank, never "--".
local function fmt3(t)
  t = H.num(t)
  return t and string.format('%.3f', t) or ''
end

local function fmt1(v)
  v = H.num(v)
  return v and string.format('%.1f', v) or ''
end

local function rowName(src)
  local alias = src.alias
  if type(alias) == 'string' and alias ~= '' then return alias end
  return type(src.name) == 'string' and src.name or ''
end

-- ---------------------------------------------------------------------------
-- The derby. `ctx.identity(d, id)` puts the player's number, team and color on
-- `d` from their race row, false when the id is somebody else's now; `ctx.camera`
-- is the player id the camera is on.
-- ---------------------------------------------------------------------------
function F.idleDerby()
  local o = H.keyed(F.DERBY_KEYS)
  o.phase, o.phaseText = 'idle', DERBY_PHASE_TEXT.idle
  o.format, o.formatText = 'lms', DERBY_FORMAT_TEXT.lms
  o.lives, o.timeText, o.over = 1, '', false
  o.entrants, o.standing = 0, 0
  o.players = {}
  o.byId = {}
  return o
end

function F.derby(raw, ctx, countdown)
  local o = F.idleDerby()
  if type(raw) ~= 'table' then return o end
  local phase = DERBY_PHASE_TEXT[raw.derbyPhase] and raw.derbyPhase or 'idle'
  o.phase = phase
  o.over = raw.derbyOver == true
  o.phaseText = (phase == 'running' and o.over) and 'Decided' or DERBY_PHASE_TEXT[phase]
  o.format = raw.derbyMode == 'dm' and 'dm' or 'lms'
  o.formatText = DERBY_FORMAT_TEXT[o.format]
  o.lives = math.max(math.floor(H.num(raw.lives) or 1), 1)
  local live = phase == 'running' or phase == 'finished'
  o.time = live and H.num(raw.derbyTime) or nil
  o.timeText = o.time and H.fmtClock(o.time) or ''
  o.countdown = (phase == 'countdown' or phase == 'forming') and countdown or nil
  o.arena = str(raw.arena, 64)
  o.oobLimit, o.stopLimit = H.num(raw.oobLimit), H.num(raw.demoLimit)

  local rows = type(raw.players) == 'table' and raw.players or {}
  local standing, winner = 0, nil
  for i, src in ipairs(rows) do
    if type(src) == 'table' then
      local p = H.keyed(F.DERBY_PLAYER_KEYS)
      local status = (src.status == 'winner' or src.status == 'eliminated') and src.status or 'alive'
      p.id = src.id
      p.name = rowName(src)
      p.account = type(src.name) == 'string' and src.name or ''
      p.position = i
      -- Still in while it runs has no place yet: the field is sorted by id.
      local placed = status ~= 'alive' or phase == 'finished'
      p.posText = placed and ('P' .. H.istr(i)) or ''
      p.slot = H.num(src.slot)
      p.status = status
      p.out = status == 'eliminated'
      p.outReason = p.out and str(src.reason, 40) or nil
      p.outAt = p.out and H.num(src.elimTime) or nil
      p.outAtText = p.outAt and H.fmtClock(p.outAt) or ''
      p.lives = p.out and 0 or math.max(math.floor(H.num(src.lives) or 1), 0)
      p.resets = H.num(src.resets) or 0
      if phase == 'forming' then p.ready = src.ready ~= false end
      if status == 'winner' then p.statusText = 'WINNER'
      elseif p.out then p.statusText = p.outReason or 'Eliminated'
      elseif phase == 'forming' then p.statusText = src.ready == false and 'Not ready' or 'Ready'
      else p.statusText = 'In arena' end
      if not p.out then standing = standing + 1 end
      if status == 'winner' then winner = p end
      local theirs = ctx.identity(p, p.id)
      p.onCamera = theirs and ctx.camera ~= nil and p.id ~= nil and tostring(p.id) == ctx.camera
      o.players[#o.players + 1] = p
      if p.id ~= nil then o.byId[p.id] = p end
    end
  end
  o.entrants = #o.players > 0 and #o.players or math.max(math.floor(H.num(raw.entrants) or 0), 0)
  o.standing = #o.players > 0 and standing or 0
  o.winner = winner and winner.name or str(raw.winner, 64)
  o.winnerId = winner and winner.id or nil
  return o
end

-- ---------------------------------------------------------------------------
-- The drag ladder
-- ---------------------------------------------------------------------------
local function laneNote(src, staging)
  if staging and src.ready == false then return 'NOT READY' end
  if src.foul then return 'RED LIGHT' end
  if src.brokeOut then return 'BREAKOUT' end
  if src.dnf then return 'DNF' end
  return ''
end

-- One lane of a pass. `ids` finds a lane's player by seed (the board rows
-- carry none); `extra` adds the live pass's staging fields.
local function lane(src, ctx, ids, extra, staging)
  local l = H.keyed(extra and F.DRAG_CURRENT_LANE_KEYS or F.DRAG_LANE_KEYS)
  l.lane = H.num(src.lane)
  l.seed = H.num(src.seed)
  l.id = src.id
  if l.id == nil and l.seed then l.id = ids[l.seed] end
  l.name = str(src.name, 64) or ''
  l.dial = H.num(src.dial)
  l.dialText = fmt3(l.dial)
  l.rt, l.et, l.speed = H.num(src.rt), H.num(src.et), H.num(src.speed)
  l.rtText, l.etText, l.speedText = fmt3(l.rt), fmt3(l.et), fmt1(l.speed)
  l.foul = src.foul == true
  l.brokeOut = src.brokeOut == true
  l.dnf = src.dnf == true
  l.pos = H.num(src.pos)
  l.through = src.through == true
  l.note = laneNote(src, staging)
  ctx.identity(l, l.id)
  if extra then
    l.delay = H.num(src.delay) or 0
    l.ready = src.ready
    if l.ready ~= nil then l.ready = l.ready == true end
    l.prestaged = src.prestaged == true
    l.staged = src.staged == true
    l.home = src.home == true
  end
  return l
end

-- The board in standings order (app.js dragStandings).
local function standings(list, points)
  table.sort(list, function (a, b)
    if points then
      if a.points ~= b.points then return a.points > b.points end
    else
      local ao = a.status == 'out' and (a.outRound or 0) or math.huge
      local bo = b.status == 'out' and (b.outRound or 0) or math.huge
      if ao ~= bo then return ao > bo end
      if a.wins ~= b.wins then return a.wins > b.wins end
    end
    local ea, eb = a.bestET or math.huge, b.bestET or math.huge
    if ea ~= eb then return ea < eb end
    return (a.seed or 0) < (b.seed or 0)
  end)
end

function F.idleDrag()
  local o = H.keyed(F.DRAG_KEYS)
  o.phase, o.phaseText = 'idle', DRAG_PHASE_TEXT.idle
  o.format, o.formatText = 'single', DRAG_FORMAT_TEXT.single
  o.lanes, o.advance, o.tree, o.dialIn, o.practice = 2, 1, 'sportsman', false, false
  o.roundCount, o.passCount, o.passText = 0, 0, ''
  o.lights = 'off'
  o.entrants, o.rounds = {}, {}
  o.byId = {}
  return o
end

-- `lights` is the tree as this PC's game shows it.
function F.drag(raw, ctx, lights)
  local o = F.idleDrag()
  o.lights = TREE_STAGES[lights] and lights or 'off'
  if type(raw) ~= 'table' then return o end
  local phase = DRAG_PHASE_TEXT[raw.dragPhase] and raw.dragPhase or 'idle'
  o.phase, o.phaseText = phase, DRAG_PHASE_TEXT[phase]
  o.format = DRAG_FORMAT_TEXT[raw.format] and raw.format or 'single'
  o.formatText = DRAG_FORMAT_TEXT[o.format]
  o.lanes = math.floor(H.num(raw.lanes) or 2)
  o.advance = math.floor(H.num(raw.advance) or 1)
  o.tree = raw.tree == 'pro' and 'pro' or 'sportsman'
  o.dialIn = raw.dialIn == true
  o.practice = raw.practice == true
  o.round = H.num(raw.round)
  if o.round == 0 then o.round = nil end
  o.roundLabel = str(raw.roundLabel, 40)
  o.roundCount = math.floor(H.num(raw.roundCount) or 0)
  o.passIndex = H.num(raw.passIndex)
  if o.passIndex == 0 then o.passIndex = nil end
  o.passCount = math.floor(H.num(raw.passCount) or 0)
  o.passText = (o.passIndex and o.passCount > 0) and (H.istr(o.passIndex) .. '/' .. H.istr(o.passCount)) or ''
  if phase == 'idle' then o.round, o.roundLabel, o.passIndex, o.passText = nil, nil, nil, '' end

  -- The entrants, and their ids by seed for the lanes (board rows carry none).
  local ids = {}
  local points = o.format == 'points'
  for _, src in ipairs(type(raw.entrants) == 'table' and raw.entrants or {}) do
    if type(src) == 'table' then
      local e = H.keyed(F.DRAG_ENTRANT_KEYS)
      e.id = src.id
      e.name = str(src.name, 64) or ''
      e.seed = H.num(src.seed)
      e.status = (src.status == 'out' or src.status == 'champion' or src.status == 'withdrawn')
        and src.status or 'in'
      e.out = e.status == 'out' or e.status == 'withdrawn'
      e.online = src.online == true
      e.wins, e.losses = H.num(src.wins) or 0, H.num(src.losses) or 0
      e.points, e.passes = H.num(src.points) or 0, H.num(src.passes) or 0
      e.recordText = points and (H.istr(e.points) .. ' pts') or (H.istr(e.wins) .. '-' .. H.istr(e.losses))
      e.outRound = H.num(src.outRound)
      if e.status == 'champion' then e.statusText = 'WINNER'
      elseif e.status == 'withdrawn' then e.statusText = 'Withdrawn'
      elseif e.status == 'out' then e.statusText = 'Out' .. (e.outRound and (' (R' .. H.istr(e.outRound) .. ')') or '')
      elseif not e.online then e.statusText = 'Offline'
      else e.statusText = 'In' end
      e.dial = H.num(src.dial)
      e.dialText = fmt3(e.dial)
      for _, k in ipairs({ 'bestET', 'bestRT', 'lastET', 'lastRT' }) do
        e[k] = H.num(src[k])
        e[k .. 'Text'] = fmt3(e[k])
      end
      e.bestSpeed, e.lastSpeed = H.num(src.bestSpeed), H.num(src.lastSpeed)
      e.bestSpeedText, e.lastSpeedText = fmt1(e.bestSpeed), fmt1(e.lastSpeed)
      ctx.identity(e, e.id)
      e.onCamera = ctx.camera ~= nil and e.id ~= nil and tostring(e.id) == ctx.camera
      if e.seed and e.id ~= nil then ids[e.seed] = e.id end
      o.entrants[#o.entrants + 1] = e
      if e.id ~= nil then o.byId[e.id] = e end
      if e.status == 'champion' then o.champion, o.championId = e.name, e.id end
    end
  end
  standings(o.entrants, points)
  for i, e in ipairs(o.entrants) do
    e.position = i
    e.posText = e.status == 'withdrawn' and '-' or ('P' .. H.istr(i))
  end
  o.champion = o.champion or str(raw.champion, 64)

  -- The pass on the strip, or called next.
  local cur = type(raw.current) == 'table' and raw.current or nil
  local staging = phase == 'staging'
  if cur and phase ~= 'idle' then
    local c = H.keyed(F.DRAG_CURRENT_KEYS)
    c.round = H.num(cur.round)
    c.roundLabel = str(cur.roundLabel, 40)
    c.index = H.num(cur.index)
    c.count = H.num(cur.count)
    c.practice = cur.practice == true
    c.time = H.num(cur.time)
    c.lanes = {}
    for _, src in ipairs(type(cur.lanes) == 'table' and cur.lanes or {}) do
      if type(src) == 'table' then c.lanes[#c.lanes + 1] = lane(src, ctx, ids, true, staging) end
    end
    o.current = c
  end

  -- The bracket. The live pass's results land on the board only once it
  -- settles, so its lanes come from `current` until then.
  local settled = phase == 'complete'
  for _, r in ipairs(type(raw.board) == 'table' and raw.board or {}) do
    if type(r) == 'table' then
      local ro = H.keyed(F.DRAG_ROUND_KEYS)
      ro.n = H.num(r.n)
      ro.side = (r.side == 'l' or r.side == 'f') and r.side or 'w'
      ro.label = str(r.label, 40) or ''
      ro.done = r.done == true
      ro.live = not settled and ro.n ~= nil and ro.n == o.round
      ro.passes = {}
      for pi, p in ipairs(type(r.passes) == 'table' and r.passes or {}) do
        if type(p) == 'table' then
          local po = H.keyed(F.DRAG_PASS_KEYS)
          po.index = pi
          po.bye = p.bye == true
          po.done = p.done == true
          po.live = ro.live and pi == o.passIndex
          po.winner = str(p.winner, 64)
          po.lanes = {}
          local src = p.lanes
          if po.live and o.current and not o.current.practice and o.current.round == ro.n
              and o.current.index == pi and not po.done then
            po.lanes = o.current.lanes
          else
            for _, l in ipairs(type(src) == 'table' and src or {}) do
              if type(l) == 'table' then po.lanes[#po.lanes + 1] = lane(l, ctx, ids, false, false) end
            end
          end
          ro.passes[#ro.passes + 1] = po
        end
      end
      o.rounds[#o.rounds + 1] = ro
    end
  end
  return o
end

-- ---------------------------------------------------------------------------
-- What the broadcast is about: `race`, `derby` or `drag`. A live race session
-- wins, then a derby under way, then a ladder in progress (the app's
-- derbyOnBoard and dragOnBoard). With none of them live, a finished derby or
-- ladder stays up until something else starts.
-- ---------------------------------------------------------------------------
local RACE_LIVE = { grid = true, countdown = true, racing = true, qualifying = true }
local DERBY_LIVE = { forming = true, countdown = true, running = true }
local DRAG_LIVE = { ready = true, staging = true, tree = true, running = true, result = true }

function F.show(prev, racePhase, derby, drag)
  if RACE_LIVE[racePhase] then return 'race' end
  if DERBY_LIVE[derby.phase] then return 'derby' end
  if DRAG_LIVE[drag.phase] then return 'drag' end
  if prev == 'derby' and derby.phase == 'finished' then return 'derby' end
  if prev == 'drag' and drag.phase == 'complete' then return 'drag' end
  return 'race'
end

-- ---------------------------------------------------------------------------
-- Events: what changed between two snapshots of each mode. `add(kind, fields,
-- who, clock)` is feed.lua's.
-- ---------------------------------------------------------------------------
local DERBY_STATE_TEXT = {
  forming = 'Demo derby: forming up', running = 'Demo derby: under way',
  decided = 'Demo derby: decided', finished = 'Demo derby: over',
  cancelled = 'Demo derby: called off',
}

local function derbyState(add, state, clock)
  add('derby', { state = state, text = DERBY_STATE_TEXT[state] }, nil, clock)
end

function F.diffDerby(prev, cur, add)
  if not prev or not cur then return end
  local clock = cur.time
  if prev.phase ~= cur.phase then
    if cur.phase == 'forming' then derbyState(add, 'forming', clock)
    elseif cur.phase == 'running' then derbyState(add, 'running', clock)
    elseif cur.phase == 'finished' then derbyState(add, 'finished', clock)
    elseif cur.phase == 'idle' and DERBY_LIVE[prev.phase] then derbyState(add, 'cancelled', clock) end
  end
  if cur.over and not prev.over and cur.phase == 'running' then derbyState(add, 'decided', clock) end
  if cur.phase ~= 'running' and cur.phase ~= 'finished' then return end
  for _, p in ipairs(cur.players) do
    local was = p.id ~= nil and prev.byId[p.id] or nil
    if was then
      if p.out and not was.out then
        add('derbyOut', { reason = p.outReason, position = p.position, standing = cur.standing,
          text = p.name .. ' is out' .. (p.outReason and (': ' .. p.outReason) or '')
            .. ' (' .. H.istr(cur.standing) .. ' left)' }, p, clock)
      elseif not p.out and p.lives < was.lives then
        add('derbyLife', { lives = p.lives,
          text = p.name .. ' counted out: ' .. H.istr(p.lives) .. (p.lives == 1 and ' life' or ' lives')
            .. ' left' }, p, clock)
      end
      if p.status == 'winner' and was.status ~= 'winner' then
        add('derbyWinner', { text = p.name .. ' wins the demo derby' }, p, clock)
      end
    end
  end
end

-- A settled pass, said the way a commentator would: who won, on what.
local function passLine(roundLabel, lanes, practice)
  local first, rest = nil, {}
  for _, l in ipairs(lanes) do
    if l.pos == 1 then first = l else rest[#rest + 1] = l end
  end
  if not first then return nil end
  local head = (practice and 'Practice' or (roundLabel or 'Pass')) .. ': '
  local how = first.etText ~= '' and (' ' .. first.etText .. (first.speedText ~= ''
    and (' @ ' .. first.speedText .. ' mph') or '')) or ''
  if #rest == 0 then return head .. first.name .. how, first end
  table.sort(rest, function (a, b) return (a.pos or 99) < (b.pos or 99) end)
  local second = rest[1]
  local why = ''
  if second.foul then why = ' (' .. second.name .. ' red-lit)'
  elseif second.brokeOut then why = ' (' .. second.name .. ' broke out)'
  elseif second.dnf then why = ' (' .. second.name .. ' no time)' end
  if #rest == 1 then
    return head .. first.name .. ' beats ' .. second.name .. ',' .. how .. why, first
  end
  return head .. first.name .. ' wins,' .. how .. why, first
end

function F.diffDrag(prev, cur, add)
  if not prev or not cur then return end
  if cur.round and cur.round ~= prev.round and cur.roundLabel and cur.phase ~= 'idle' then
    add('dragRound', { round = cur.round, roundLabel = cur.roundLabel,
      text = 'Drag racing: ' .. cur.roundLabel }, nil, nil)
  end
  -- A pass settles: its lanes get places. Seen on the live pass, which holds
  -- the result while it stands (phase `result`).
  local c = cur.current
  if c and cur.phase == 'result' and prev.phase ~= 'result' then
    local text, first = passLine(c.roundLabel, c.lanes, c.practice)
    if text then
      add('dragPass', { round = c.round, roundLabel = c.roundLabel, pass = c.index,
        et = first.et, etText = first.etText, speed = first.speed, speedText = first.speedText,
        text = text }, first, nil)
    end
  end
  if cur.champion and cur.champion ~= prev.champion then
    add('dragChampion', { text = cur.champion .. ' wins the drag ladder' },
      { id = cur.championId, name = cur.champion }, nil)
  end
end

-- Exposed for the test and the docs check.
F.EVENT_EXTRA = {
  derby = { 'state' },
  derbyOut = { 'reason', 'position', 'standing' },
  derbyLife = { 'lives' },
  derbyWinner = {},
  dragRound = { 'round', 'roundLabel' },
  dragPass = { 'round', 'roundLabel', 'pass', 'et', 'etText', 'speed', 'speedText' },
  dragChampion = {},
}

return F
