-- Phoenix Race Manager: AI DRIVERS, client side. Each is a player of its own to the
-- server (server/RaceManager/bots.lua), and this PC runs their cars: puts them on
-- their slots, times them through the gates, and tells each car's own driver
-- (lua/vehicle/extensions/raceManager/racer.lua) where to go and how fast.
--
-- ONLY ON PHOENIXMP, which lets a PC speak for a second player: the PhoenixMPBots
-- table, there while we are on such a server. Anywhere else this file does nothing.
--
-- An AI driver keeps every rule a person's client keeps, by the same gate test and
-- the same reports, so the server cannot tell the two apart and need not.

local Line = require('raceManager/racingline')
local memory = require('raceManager/experience')
local serial = 0

local D = {}
local host
local link              -- PhoenixMPBots, once bound
local bots = {}         -- [pid] = one AI driver
local state = {}        -- the last RM_Update, whole
local rows = {}         -- its driver rows by id
local lines = { at = -math.huge }  -- worked out for the track on screen
local clock, phase = 0, 'waiting'

local LAP_AGAIN  = 2.0   -- seconds: a line crossed twice within this is one crossing
local REPORT     = 0.3   -- seconds between progress reports
local THINK      = 0.1   -- seconds between orders
local SPAWN_GAP  = 0.7   -- seconds between cars being made
local STUCK      = 14    -- seconds going nowhere before being put back
local FLIPPED    = 4     -- seconds on its roof before that
local GHOST_FOR  = 4     -- seconds a car put back is a ghost, at least
local STAND      = 6     -- seconds a stop takes, whatever else it is for
local COOL_SPEED = 12    -- m/s after the flag

function D.init(h) host = h end

local function warn(text) host.log('W', 'raceManager', 'AI drivers: ' .. text) end
local function veh(b) return b.vid and host.getVehicle(b.vid) or nil end
local function send(b, name, t) link.send(b.pid, name, t and host.encode(t) or '') end
local function lua(b, code)
  local v = veh(b)
  if v then v:queueLuaCommand(code) end
end
local function order(b, call)
  lua(b, "extensions.load('raceManager_racer') raceManager_racer." .. call)
end

-- Their own dice, so a field does not move as one, and a replay of a test does.
local function dice(b)
  b.seedNow = (b.seedNow * 16807 + 11) % 2147483647
  return b.seedNow / 2147483647
end

-- ---------------------------------------------------------------------------
-- The lines
-- ---------------------------------------------------------------------------
local function gates(list)
  local out = {}
  for i, g in ipairs(list or {}) do
    out[i] = { x = g.x, y = g.y, z = g.z, hx = g.hx, hy = g.hy, width = (host.gateDims(g)) }
  end
  return out
end

local function closed() return not host.track().pointToPoint end

local function ray(x, y, z, dx, dy, dz, most)
  if type(castRayStatic) ~= 'function' then return nil end
  local ok, hit = pcall(castRayStatic, vec3(x, y, z), vec3(dx, dy, dz), most)
  return ok and type(hit) == 'number' and hit < most and hit or nil
end

local function mainLine()
  if lines.main == nil then
    local track = host.track()
    lines.main = false
    if #track.route > 0 then
      local flat, pace = Line.course({
        gates = gates(track.route), outline = host.outline(), pace = host.pace(), closed = closed(),
        road = tonumber(state.bots and state.bots.road) or nil, start = track.startPositions[1], ground = host.ground,
        clear = Line.clearance(ray, host.ground),
      })
      lines.main, lines.pace = flat or false, pace
    end
    if not lines.main then warn('no line could be worked out for this track') end
  end
  return lines.main
end

local function recorded(kind)
  for _, p in ipairs(host.paths() or {}) do
    if p.kind == kind then return p.points end
  end
end

-- Does a way round take in every checkpoint? A pit lane that leaves one out costs a
-- person the lap as well.
local function leavesOut(flat)
  local route = host.track().route
  local n = math.floor(#flat / 5)
  local seen = {}
  local a = { x = flat[(n - 1) * 5 + 1], y = flat[(n - 1) * 5 + 2], z = flat[(n - 1) * 5 + 3] }
  for i = 0, n - 1 do
    local b = { x = flat[i * 5 + 1], y = flat[i * 5 + 2], z = flat[i * 5 + 3] }
    for k = 1, #route do
      if not seen[k] and host.crossedAt(k, a, b) then seen[k] = true end
    end
    a = b
  end
  for k = 1, #route do if not seen[k] then return k end end
end

-- The lap by way of a stall, or of the joker section: { flat, from, to, leaves, joins }.
local function other(name, t)
  if lines[name] == nil then
    local main = mainLine()
    t.closed, t.ground, t.pace = closed(), host.ground, lines.pace
    local flat, part, pace
    if main then flat, part, pace = Line.detour(main, t) end
    local out = flat and leavesOut(flat)
    lines[name] = flat and not out and { flat = flat, part = part, pace = pace } or false
    if not flat then warn('no way could be worked out for ' .. name)
    elseif out then warn('not used: ' .. name .. ' goes around checkpoint ' .. out .. '. Make that gate wide enough for both.') end
  end
  return lines[name]
end
local function pitLine(stall)
  local track = host.track()
  local s = track.pitRoute[stall]
  if not s or not closed() then return false end
  local lane = {}
  if track.pitEntry[1] and track.pitExit[1] then lane = gates({ track.pitEntry[1], track.pitExit[1] }) end
  return other('pit ' .. stall, { path = recorded('pit'), gates = lane, stop = s })
end
local function jokerLine()
  local track = host.track()
  if #track.jokerRoute == 0 or not closed() then return false end
  return other('joker', { path = recorded('joker'), gates = gates(track.jokerRoute) })
end

local function use(b, name, l)
  if b.line == name then return end
  local flat = l and l.flat or mainLine()
  if not flat then return end
  b.line, b.part, b.flat, b.at = name, l and l.part or nil, flat, nil
  b.told = nil
  local text = not l and lines.text or '{' .. table.concat(flat, ',') .. '}'
  local loop = closed() and 'true' or 'false'
  local pace
  if l then pace = l.pace else pace = lines.pace end
  if b.driving and b.lap0 ~= host.pace() then order(b, 'forget()') end
  b.lap0 = host.pace()
  pace = not l and lines.speeds or (pace and '{' .. table.concat(pace, ',') .. '}' or 'nil')
  local restore
  if not l then
    if not lines.key then
      lines.text, lines.speeds = text, pace
      local map = getCurrentLevelIdentifier and getCurrentLevelIdentifier() or ''
      lines.key = memory.course(map, host.track().name or '', closed(), text, pace)
    end
    -- The server supplies the driver identity. Leave it out of the shared
    -- key so same-setup drivers can contribute on the same surface.
    local key = memory.key(lines.key, b.shared and b.surface or b.name, b.car)
    if key ~= b.key or not b.driving then
      serial = serial + 1
      b.key, b.token = key, serial
      if b.shared then
        b.pending = true
        send(b, 'RM_BotMemory', { key = key, token = serial })
      else
        restore = memory.read(key)
      end
      if not restore and b.driving then restore = 'nil' end
    end
  end
  if b.driving then
    order(b, 'reline(' .. text .. ',' .. loop .. ',' .. pace .. ',' .. tostring(l ~= nil) .. ')')
  else
    b.driving = true
    order(b, string.format('follow(%s,{closed=%s,go=false,skill=%.3f,nerve=%.3f,seed=%d,pace=%s,style=%d})', text, loop, b.skill, b.nerve, b.pid, pace, b.style or 0))
  end
  if restore then order(b, 'remember(' .. restore .. ')') end
end

function D.botLearned(vid, token, values)
  for _, b in pairs(bots) do
    if b.vid == vid and b.token == token then
      if b.shared then
        if memory.valid(values) then send(b, 'RM_BotMemory', { token = token, values = values }) end
      elseif not memory.save(b.key, values) then warn('could not save driving experience') end
      return
    end
  end
end

-- ---------------------------------------------------------------------------
-- Their cars
-- ---------------------------------------------------------------------------
local function clearAt(x, y, but)
  for _, v in ipairs(host.vehicles()) do
    if v:getID() ~= but then
      local p = v:getPosition()
      if (p.x - x) ^ 2 + (p.y - y) ^ 2 < 25 then return false end
    end
  end
  return true
end

-- Where a car waits until there is a grid: the back of the grid, else a stall, else
-- behind whoever is at this PC.
local function parking()
  local track = host.track()
  for i = #track.startPositions, 1, -1 do
    local s = track.startPositions[i]
    if clearAt(s.x, s.y) then return s end
  end
  for _, s in ipairs(track.pitRoute) do
    if clearAt(s.x, s.y) then return s end
  end
  local me = host.ownVehicle()
  if not me then return nil end
  local p, d = me:getPosition(), me:getDirectionVector()
  for i = 1, 40 do
    local x, y = p.x - d.x * 9 * i, p.y - d.y * 9 * i
    if clearAt(x, y) then return { x = x, y = y, z = (host.ground(x, y, p.z + 1) or p.z) + 0.5, hx = d.x, hy = d.y } end
  end
end

local function make(b)
  local s = parking()
  if not s then return end
  local vid, why = link.spawn(b.pid, b.car, s.x, s.y, s.z, s.hx or 0, s.hy or 1)
  if vid then
    b.vid, b.driving, b.line, b.lost = vid, nil, nil, 0
    host.log('I', 'raceManager', 'AI driver ' .. b.name .. ': car ' .. tostring(vid))
    -- The grid may have formed while it was being made.
    if b.slot then b.place = clock + 0.5 end
  else
    b.fails = (b.fails or 0) + 1
    warn(b.name .. ' has no car: ' .. tostring(why))
    if b.fails == 3 then send(b, 'RM_BotFailed', { why = tostring(why) }) end
  end
end

local function ghost(b, on)
  if b.ghosted == on then return end
  b.ghosted = on
  host.ghost(b.vid, 'bot', on)
end

-- Onto a spot, standing. `reset`: put back during a session, which costs what a
-- person's reset costs.
local function put(b, s, reset, keepDamage)
  local v = veh(b)
  if not v then return end
  ghost(b, true)
  b.solidAt = clock + (reset and GHOST_FOR or 2)
  local rot = host.headingRot(s.hx or 0, s.hy or 1)
  local z = host.carZ(s, v)
  if not (keepDamage and host.moveKeep(v, s.x, s.y, z, rot)) then
    v:setPositionRotation(s.x, s.y, z, rot.x, rot.y, rot.z, rot.w)
  end
  b.prev, b.anchor, b.flat3, b.at = nil, nil, nil, nil
  b.told = nil
  if reset then
    send(b, 'RM_VehicleReset')
    send(b, 'RM_GhostStart', { duration = GHOST_FOR })
    b.ghostSent = true
  end
end

local function slotOf(b)
  local track = host.track()
  local list = b.fromPits and track.pitRoute or track.startPositions
  return b.slot and list[b.slot]
end

-- ---------------------------------------------------------------------------
-- Laps
-- ---------------------------------------------------------------------------
local function running() return phase == 'racing' or phase == 'qualifying' end
local function outLap(b) return state.qualiOutLap == true and b.lap <= 1 end

local function lapsToRun()
  if host.track().pointToPoint then return 1 end
  return host.lapTarget()
end

-- What this driver means to do in this race.
local function plan(b)
  b.pitLaps, b.jokerLap = {}, nil
  local n = lapsToRun() or 0
  local r = state.pitStopRule
  local need = type(r) == 'table' and r.active and math.floor(tonumber(r.required) or 0) or 0
  for i = 1, need do
    local at = n > 0 and n * (i - 0.5 + (dice(b) - 0.5) * 0.7) / need or i * 4
    b.pitLaps[i] = math.max(2, math.floor(at + 0.5))
    if n > 2 then b.pitLaps[i] = math.min(b.pitLaps[i], n - 1) end
  end
  if state.jokerEnabled and phase == 'racing' then
    local first = state.jokerLap1 and 1 or 2
    local last = math.max(n > 0 and n - 1 or 6, first)
    b.jokerLap = first + math.floor(dice(b) * (last - first + 0.999))
  end
end

local function start(b)
  b.lap, b.armed, b.jokerAt, b.jokerRuns = 1, 1, 1, 0
  b.lapStart, b.timing, b.prev, b.report = clock, false, nil, 0
  b.stop, b.inLane, b.anchor = nil, b.fromPits == true, nil
  -- Nobody reacts at once, a good driver sooner.
  b.goAt = clock + 0.12 + (1 - b.skill) * 0.3 + dice(b) * 0.2
  plan(b)
end

local function progress(b, pos)
  local route = host.track().route
  local out = outLap(b)
  local wp = out and route[#route] or host.nearestAt(b.armed, pos)
  if not wp then return end
  local dx, dy, dz = pos.x - wp.x, pos.y - wp.y, pos.z - wp.z
  local t = { lap = b.lap, cp = b.armed - 1, dist = math.sqrt(dx * dx + dy * dy + dz * dz) }
  if out or b.armed >= #route then
    t.toLine = host.metersTo(wp, pos)
    -- The run to a green is watched closely.
    if b.armed >= #route and (state.pacing or state.restartPending) and t.toLine <= 50 then b.report = 0.05 end
  end
  local track = host.track()
  if #track.pitEntry > 0 and #track.pitExit > 0 then t.pit = b.inLane == true end
  send(b, 'RM_Progress', t)
end

local function lapDone(b)
  local t = clock - b.lapStart
  if b.timing and t < LAP_AGAIN then return end
  if not b.shared and b.token and b.driving and not (state.caution or state.pacing or b.inLane) then
    order(b, string.format('report(%d)', b.token))
  end
  send(b, 'RM_Lap', { lapTime = t })
  b.lap, b.lapStart, b.timing = b.lap + 1, clock, true
end

-- Put back onto the line where it is now, or short of the gate it missed.
local function recover(b, why, gate)
  local main = mainLine()
  local v = veh(b)
  if not main or not v then return end
  local most = tonumber(state.maxResets) or -1
  local row = rows[b.pid]
  if most >= 0 and row and (row.resets or 0) >= most then
    host.log('I', 'raceManager', b.name .. ' retires: ' .. why .. ', and no resets left')
    b.gone = true
    return send(b, 'RM_Retire')
  end
  -- Where it went wrong is driven slower from now on, by this driver.
  order(b, 'careful()')
  use(b, 'main')
  local p = gate or v:getPosition()
  local n = math.floor(#main / 5)
  local at = Line.near(main, p.x, p.y)
  if gate then at = at - 7 end
  local function point(i)
    i = closed() and (i - 1) % n + 1 or math.max(1, math.min(i, n))
    local o = (i - 1) * 5
    return main[o + 1], main[o + 2], main[o + 3]
  end
  local x, y, z = point(at)
  local x2, y2 = point(at + 2)
  local len = math.max(math.sqrt((x2 - x) ^ 2 + (y2 - y) ^ 2), 1e-6)
  put(b, { x = x, y = y, z = z + 0.3, hx = (x2 - x) / len, hy = (y2 - y) / len }, true)
  b.goAt, b.stop = clock + 1.5, nil
  host.log('I', 'raceManager', b.name .. ' put back on track: ' .. why)
end

local function throughGates(b, pos)
  local track = host.track()
  local route = track.route
  local from = b.prev
  b.prev = { x = pos.x, y = pos.y, z = pos.z }
  if not from or #route == 0 then return end
  if (from.x - pos.x) ^ 2 + (from.y - pos.y) ^ 2 > 40 ^ 2 then return end   -- moved, not driven
  for _, g in ipairs(track.pitEntry) do if host.crosses(g, from, pos) then b.inLane = true end end
  for _, g in ipairs(track.pitExit) do if host.crosses(g, from, pos) then b.inLane = false end end
  if state.jokerEnabled and phase == 'racing' and track.jokerRoute[b.jokerAt] and host.crosses(track.jokerRoute[b.jokerAt], from, pos) then
    b.jokerAt = b.jokerAt + 1
    if b.jokerAt > #track.jokerRoute then
      b.jokerAt, b.jokerRuns = 1, b.jokerRuns + 1
      send(b, 'RM_JokerLap', { lap = math.max(b.lap - (state.paceLap and 1 or 0), 1) })
    end
  end
  if host.crossedAt(b.armed, from, pos) then
    if b.armed >= #route then
      lapDone(b)
      b.armed = 1
    else
      b.armed = b.armed + 1
    end
    b.report = 0
  elseif b.armed < #route and host.crossedForwardAt(b.armed + 1, from, pos) then
    recover(b, 'missed a checkpoint', route[b.armed])
  end
end

-- ---------------------------------------------------------------------------
-- What to do next
-- ---------------------------------------------------------------------------
local function pitReason(b, row)
  local track = host.track()
  if #track.pitRoute == 0 or not closed() then return nil end
  if row.blackFlag then return 'black' end
  local due = b.pitLaps and b.pitLaps[(row.pitCounted or 0) + 1]
  if due and b.lap >= due and phase == 'racing' and not state.pacing then return 'stop' end
end

local function stallFor(b, row)
  local n = #host.track().pitRoute
  local s = tonumber(row.pitStall)
  if s and s >= 1 and s <= n then return math.floor(s) end
  -- Somebody in it: the next one along.
  local want = b.pid % n
  for i = 0, n - 1 do
    local k = (want + i) % n + 1
    local g = host.track().pitRoute[k]
    if clearAt(g.x, g.y, b.vid) then return k end
  end
  return want + 1
end

-- Not on the stretch the other way round leaves out, nor just before it.
local function clearOf(b, l)
  if b.line ~= 'main' or not b.at then return false end
  local n = l.part.n
  local ahead = (l.part.leaves - b.at) % n
  local whole = (l.part.joins - l.part.leaves) % n
  return ahead > 6 and ahead < n - whole - 2
end

local function pitStop(b, row, v, pos, o)
  local s = b.stop
  if not s then
    local why = pitReason(b, row)
    if not why or b.line ~= 'main' then return end
    local k = stallFor(b, row)
    local l = pitLine(k)
    if not l then b.pitLaps = {} return end
    if clearOf(b, l) then
      b.stop = { stall = k, why = why, at = 'in' }
      use(b, 'pit ' .. k, l)
    end
    return
  end
  local g = host.track().pitRoute[s.stall]
  if not g then b.stop = nil return end
  -- Slow by the time the lane begins, and all along it.
  local ps = state.pitSpeed
  if type(ps) == 'table' and tonumber(ps.v) then
    local lane = host.pitMps() * 0.96
    local entry = host.track().pitEntry[1]
    local most = o.limit or math.huge
    if b.inLane then
      o.limit = math.min(most, lane)
    elseif entry and s.at == 'in' then
      local d = math.sqrt((entry.x - pos.x) ^ 2 + (entry.y - pos.y) ^ 2)
      if d < 250 then o.limit = math.min(most, math.sqrt(lane * lane + 2 * 4.5 * math.max(d - 6, 0))) end
    end
  end
  if s.at == 'in' then
    o.halt = g
    local vel = v:getVelocity()
    if host.inStall(g, pos) and vel.x * vel.x + vel.y * vel.y < 0.25 then
      s.at = 'stopped'
      local black = tonumber(row.blackFlag)
      s.till = clock + math.max(STAND + dice(b) * 2, black or 0) + 0.3
      s.black = black
      send(b, 'RM_PitStop', { stall = s.stall, serving = 0, black = black, fuel = true })
    end
  elseif s.at == 'stopped' then
    o.halt = g
    if clock >= s.till then
      s.at = 'out'
      if s.black then send(b, 'RM_PenaltyServed', { seconds = 0, black = true }) end
    end
  elseif b.at and b.part and (b.at < b.part.from - 1 or b.at > b.part.to + 1) then
    -- Back on the lap: that was the stop.
    b.stop = nil
    use(b, 'main')
  end
end

local function joker(b, row)
  if b.line == 'joker' then
    if b.at and b.jokerRuns >= (row.jokerDue or 1) and (b.at < b.part.from - 1 or b.at > b.part.to + 1) then use(b, 'main') end
    return
  end
  if not b.jokerLap or b.stop or b.lap < b.jokerLap + (state.paceLap and 1 or 0) then return end
  if b.jokerRuns >= (row.jokerDue or 1) or not state.jokerEnabled or state.pacing or state.caution then return end
  local l = jokerLine()
  if not l then b.jokerLap = nil return end
  if clearOf(b, l) then use(b, 'joker', l) end
end

local function think(b, v, pos)
  local row = rows[b.pid] or {}
  local o = { go = true, limit = false, aside = false, calm = false, halt = false }
  if b.flat then b.at = Line.near(b.flat, pos.x, pos.y, b.at) end
  -- The server knows which lap this is: a lap given or taken arrives on the row.
  local lap = tonumber(row.currentLap)
  if lap and lap ~= b.lap then
    b.lapOff = (b.lapOff or 0) + THINK
    if b.lapOff > 2 then b.lap, b.lapOff = lap, 0 end
  else
    b.lapOff = 0
  end
  if clock < (b.goAt or 0) or state.flag == 'red' then o.go = false end
  local held = state.cautionSpeed or {}
  local mps = host.limitMps()
  local locked = state.caution and row.cautionDown ~= nil
  if state.pacing then
    o.calm = true
    o.limit = (held.only and not row.inPack) and mps * 1.15 or mps * 0.97
  elseif locked or state.restartPending then
    o.calm = true
    o.limit = (held.leader and not row.inPack) and mps * 1.4 or mps * 0.97
    if type(row.ucPassed) == 'table' and next(row.ucPassed) ~= nil then
      o.limit, o.aside = mps * 0.6, 3
    end
  elseif row.blue then
    o.aside = 2.5
  end
  pitStop(b, row, v, pos, o)
  joker(b, row)
  return o
end

local function tell(b, o)
  local text = string.format('tell({go=%s,limit=%s,aside=%s,calm=%s,halt=%s})', tostring(o.go),
    o.limit and string.format('%.1f', o.limit) or 'false', o.aside and string.format('%.1f', o.aside) or 'false',
    tostring(o.calm), o.halt and string.format('{%.2f,%.2f}', o.halt.x, o.halt.y) or 'false')
  if text == b.told then return end
  b.told = text
  order(b, text)
end
local STAY = { go = false, limit = false, aside = false, calm = false, halt = false }

-- Going nowhere, or on its roof.
local function trouble(b, v, pos, o, dt)
  if not o.go or o.halt then b.anchor, b.flat3 = nil, nil return end
  local a = b.anchor
  if not a or (a.x - pos.x) ^ 2 + (a.y - pos.y) ^ 2 > 16 then
    b.anchor = { x = pos.x, y = pos.y, at = clock }
  elseif clock - a.at > STUCK then
    return recover(b, 'stuck')
  end
  local up = v:getDirectionVectorUp()
  if up and up.z < 0.25 then
    b.flat3 = (b.flat3 or 0) + dt
    if b.flat3 > FLIPPED then return recover(b, 'on its roof') end
  else
    b.flat3 = nil
  end
end

-- A derby and a drag pass use their own grids, clocks and reports. Keep
-- each assignment on its driver, including when one PC runs both lanes.
local function pedals(b, steer, gas, brake, park)
  local cmd = string.format('direct(%.3f,%.3f,%.3f,%d)',
    math.max(-1, math.min(1, steer)), gas, brake, park)
  if cmd ~= b.lastInput or clock >= b.refresh then
    order(b, cmd)
    b.lastInput, b.refresh = cmd, clock + 0.25
  end
end

local function stand(b) pedals(b, 0, 0, 0, 1) end

local function assign(b, kind, t)
  b.slot, b.place, b.line, b.driving, b.lastInput = nil, nil, nil, nil, nil
  b.out, b.gone, b.outAt = nil, nil, nil
  b.event = not t.release and { kind = kind, data = t, age = 0, still = 0, outside = 0 } or nil
  if veh(b) then
    if t.release then order(b, 'stop()') else stand(b) end
  end
end

local function derbyDrive(b, e, v, p, dt)
  local rules = host.derby
  local a = rules.derbyState
  if a.phase == 'running' and not a.alive[b.pid] then
    -- An eliminated car is a free-rolling wreck.
    b.event = nil
    return order(b, 'stop()')
  end
  if a.phase ~= 'running' or a.over or e.pending then return stand(b) end
  local vel = v:getVelocity()
  local speed = math.sqrt(vel.x^2 + vel.y^2 + vel.z^2)
  e.age = e.age + dt
  e.still = speed <= rules.stopSpeed and e.still + dt or 0
  local poly = a.boundary
  local inside = #poly < 3 or rules.inside(p.x, p.y, poly)
  e.outside = inside and 0 or e.outside + dt
  if not inside and e.outside >= a.oobLimit then
    e.pending = true
    send(b, 'RM_DerbyDisqualified', { ago = e.outside })
    return stand(b)
  end
  if math.min(e.age - rules.startGrace, e.still) >= rules.stopGrace + a.demoLimit then
    e.pending = true
    send(b, 'RM_DerbyDemolished', { ago = e.still })
    return stand(b)
  end
  if e.nextAim and clock < e.nextAim then return end
  e.nextAim = clock + 0.12
  -- Aim at a live entrant, never a spectator. An inside position gives
  -- us a way back even in arenas whose geometric centre is outside.
  local x, y, best
  if inside then
    e.safe = { x = p.x, y = p.y }
    for id in pairs(a.alive) do
      if id ~= b.pid then
        local other = bots[id] and veh(bots[id]) or host.vehicleFor(id)
        if other then
          local q = other:getPosition()
          local d = (q.x-p.x)^2 + (q.y-p.y)^2
          if (not best or d < best) and (#poly < 3 or rules.inside(q.x, q.y, poly)) then
            local w = other:getVelocity()
            local lead = math.min(0.7, math.sqrt(d) / 25) * b.skill
            x, y, best = q.x + lead*w.x, q.y + lead*w.y, d
          end
        end
      end
    end
  end
  if not x and #poly >= 3 then
    local home = e.home or e.safe
    if home and rules.inside(home.x, home.y, poly) then x, y = home.x, home.y
    else
      x, y = 0, 0
      for _, q in ipairs(poly) do x, y = x + q.x/#poly, y + q.y/#poly end
    end
  end
  if not x then return stand(b) end
  local f = v:getDirectionVector()
  local dx, dy = x-p.x, y-p.y
  local forward = dx*f.x + dy*f.y
  local side = dx*f.y - dy*f.x
  -- Back away from a jam, then take another run. Arcade uses brake for reverse.
  if e.still > 1.5 and clock >= (e.retry or 0) then
    e.escape, e.retry = clock + 1.4, clock + 3
    e.back = forward >= 0
  end
  local escape = clock < (e.escape or 0)
  local back = forward < -1
  if escape then back = e.back end
  local steer = side / math.max(2, math.abs(forward)*0.48)
  if escape then steer = 0.55 end
  local power = 0.62 + 0.38*b.nerve
  pedals(b, steer, back and 0 or power, back and power or 0, 0)
end

local function dragDrive(b, e, v, p)
  local t, s = e.data, e.home
  local phaseNow = host.drag.dragState.phase
  if t.lineup then return stand(b) end
  if e.done then
    local vel, f = v:getVelocity(), v:getDirectionVector()
    if vel.x*f.x + vel.y*f.y > 2 then return pedals(b, 0, 0, 0.8, 0) end
    return stand(b)
  end
  if phaseNow ~= 'tree' and phaseNow ~= 'running' and phaseNow ~= 'staging' then
    b.event = nil
    return stand(b)
  end
  local dx, dy = p.x-s.x, p.y-s.y
  local d = dx*s.hx + dy*s.hy
  local vel, f = v:getVelocity(), v:getDirectionVector()
  local speed = vel.x*s.hx + vel.y*s.hy
  local side = dx*s.hy - dy*s.hx
  local steer = (s.hx*f.y - s.hy*f.x - side/math.max(5, speed*0.55))
                * math.min(2, 35/math.max(1, speed))
  if not e.green then
    if not t.rollup then return stand(b) end
    local pre = d >= t.prestageAt and d <= t.stagePast
    local staged = d >= t.stageAt and d <= t.stagePast
    if pre ~= e.pre or staged ~= e.staged then
      e.pre, e.staged = pre, staged
      send(b, 'RM_DragStaged', { prestaged = pre, staged = staged })
    end
    if staged then return stand(b) end
    if d > t.stagePast then return pedals(b, 0, 0, 0.18, 0) end
    local target = math.min(2, 0.6 + math.max(0, -d)*0.4)
    if speed > target + 0.3 then return pedals(b, steer, 0, 0.22, 0) end
    return pedals(b, steer, speed < target and 0.22 or 0, 0, 0)
  end
  e.anchor = e.anchor or p
  if not e.launch and (p.x-e.anchor.x)^2 + (p.y-e.anchor.y)^2 >= host.drag.launchDist^2 then
    e.launch = clock
  end
  local route = host.track().route
  local gate = route[#route]
  local finish = e.launch and e.prev and gate and host.crosses(gate, e.prev, p)
  e.prev = p
  if finish or clock >= e.timeout then
    e.done = true
    local result = {}
    if e.launch then result.rt = e.launch - e.green end
    if e.launch and e.launch < e.green then result.foul = true end
    if finish then
      result.et = clock - e.launch
      result.speed = math.sqrt(vel.x^2 + vel.y^2 + vel.z^2) * 2.236936
    end
    send(b, 'RM_DragResult', result)
    return stand(b)
  end
  if clock < e.go then return stand(b) end
  pedals(b, steer, 1, 0, 0)
end

local function eventDrive(b, v, pos, dt)
  local e = b.event
  local arena = e.kind == 'derby'
  if not e.placed then
    local t = e.data
    local slots = arena and host.derby.derbyState.starts or host.track().startPositions
    local s = slots[tonumber(t.slot)]
    if not s and not arena then
      if e.timeout and clock >= e.timeout then
        b.event = nil
        send(b, 'RM_DragResult', {})
      end
      return stand(b)
    end
    if not arena and t.refuel == false and t.repair ~= false and not e.saved then
      order(b, "dragFuel('save')")
      e.saved = true
      return stand(b)
    end
    e.placed, e.home = true, s
    if s then
      local back = t.rollup and t.back or 0
      put(b, { x = s.x-back*s.hx, y = s.y-back*s.hy, z = s.z, hx = s.hx, hy = s.hy }, false, t.repair == false)
      if e.saved then order(b, "dragFuel('restore')")
      elseif t.repair == false and t.refuel ~= false then order(b, "dragFuel('fill')") end
      b.lastInput = nil
      return stand(b)
    end
  end
  if arena then return derbyDrive(b, e, v, pos, dt) end
  return dragDrive(b, e, v, pos)
end

local function drive(b, v, dt)
  local pos = v:getPosition()
  if b.place and clock >= b.place then
    b.place = nil
    local s = slotOf(b)
    if s then
      put(b, s)
      use(b, 'main')
      tell(b, STAY)
    end
  end
  if b.solidAt and clock >= b.solidAt and (clearAt(pos.x, pos.y, b.vid) or clock > b.solidAt + 8) then
    b.solidAt = nil
    ghost(b, false)
    if b.ghostSent then b.ghostSent = nil send(b, 'RM_GhostEnd') end
  end
  if b.event then return eventDrive(b, v, pos, dt) end
  if not running() or not b.slot then
    if b.driving then tell(b, STAY) end
    return
  end
  if b.out or b.gone then
    -- Home, or out of it: a slow lap back, then stand. A ghost to everybody.
    b.outAt = b.outAt or clock
    local roll = b.out and clock - b.outAt < 25
    return tell(b, { go = roll, limit = COOL_SPEED, aside = 3, calm = true, halt = false })
  end
  throughGates(b, pos)
  b.report = b.report - dt
  if b.report <= 0 then
    b.report = REPORT
    progress(b, pos)
  end
  b.wait = (b.wait or 0) - dt
  if b.wait <= 0 then
    b.wait = THINK
    local o = think(b, v, pos)
    tell(b, o)
    b.orders = o
  end
  if b.orders then trouble(b, v, pos, b.orders, dt) end
end

-- ---------------------------------------------------------------------------
-- From the server
-- ---------------------------------------------------------------------------
local on = {}

-- Who they are and what they drive. Again: a changed skill.
function on.RM_BotSet(b, t)
  b.name = tostring(t.name or 'AI')
  b.personality = t.personality
  b.skill = math.max(0, math.min(tonumber(t.skill) or 0.7, 1))
  b.nerve = math.max(0, math.min(tonumber(t.nerve) or 0.5, 1))
  b.car = type(t.car) == 'table' and t.car or b.car or { model = 'covet' }
  if b.driving then order(b, string.format('tell({skill=%.3f,nerve=%.3f})', b.skill, b.nerve)) end
end

-- A late reply must never change a moving car or a different grid.
function on.RM_BotMemory(b, t)
  if not b.shared or not b.pending or t.token ~= b.token or running() or not b.driving then return end
  local values = memory.commandValues(t.values)
  if not values then return end
  b.pending, b.restored, b.pooled = nil, true, t.pooled == true
  order(b, 'remember(' .. values .. ')')
end

function on.RM_BotRecord(b, t)
  if b.shared and b.driving and b.token and t.token == b.token and not (b.inLane or state.caution or state.pacing) then
    order(b, string.format('report(%d)', b.token))
  end
end

local styles = { 'aggressive', 'patient', 'defensive', 'technical', 'opportunistic', 'rookie' }

function on.RM_DerbyGridAssign(b, t) assign(b, 'derby', t) end
function on.RM_DerbyLifeLost(b, t) assign(b, 'derby', t) end
function on.RM_DragLane(b, t) assign(b, 'drag', t) end
function on.RM_DragTree(b, t)
  local e = b.event
  if not e or e.kind ~= 'drag' or e.data.lane ~= t.lane or e.green then return end
  e.green = clock + (t.preroll or 1.5) + (t.delay or 0) + host.drag.lightsFor(t.pattern)
  e.go = e.green + 0.05 + (1-b.skill)*0.3 + dice(b)*0.07
  e.timeout = e.green + (t.timeout or 60)
  local v = veh(b)
  if v and e.placed then e.anchor = v:getPosition() end
end

function on.RM_GridAssign(b, t)
  b.event = nil
  local slot = tonumber(t.slot)
  b.slot, b.fromPits = slot and math.floor(slot) or nil, t.grid == 'pits'
  b.out, b.gone, b.outAt, b.stop = nil, nil, nil, nil
  if not b.slot then return end
  local cfg = state.bots or {}
  local shared = cfg.learning == true
  local style = 0
  for i, label in ipairs(styles) do if label == b.personality then style = i break end end
  if shared or b.shared or style > 0 or (b.style or 0) > 0 then
    -- Never seed a server profile from a private session, or vice versa.
    b.driving, b.key, b.token, b.pending, b.restored = nil, nil, nil, nil, nil
  end
  b.shared, b.surface, b.style, b.pooled = shared, cfg.surface or 'dry', style, nil
  -- A grid forming works the lines out afresh: the track may have been edited.
  if clock - lines.at > 5 then lines = { at = clock } end
  b.line = nil
  b.place = clock + 0.12 * math.min(tonumber(t.order) or 1, 20)
end

function on.RM_HoldCorrect(b, t)
  if tonumber(t.x) and tonumber(t.y) and tonumber(t.z) then put(b, t) end
end
function on.RM_ForceSpectate(b) b.out, b.outAt = true, clock end
function on.RM_ReleaseSpectate(b) b.out, b.outAt = nil, nil end
function on.RM_LapCredit(b, t)
  local lap = tonumber(t.lap)
  if lap and lap > 0 then b.lap = math.floor(lap) end
end

local function event(pid, name, data)
  local f = on[name]
  if not f then return end
  local ok, t = pcall(host.decode, data)
  t = ok and type(t) == 'table' and t or {}
  local b = bots[pid]
  if not b then
    if name ~= 'RM_BotSet' then return end
    b = { pid = pid, seedNow = 7919 * (pid + 3), spawnAt = clock, skill = 0.7, nerve = 0.5, lap = 1, armed = 1, report = 0 }
    bots[pid] = b
  end
  f(b, t)
end

-- Every RM_Update, before anything here reads it.
function D.botsState(data)
  state = data
  rows = {}
  if type(data.drivers) == 'table' then
    for _, d in pairs(data.drivers) do
      if type(d) == 'table' and d.id ~= nil then rows[tonumber(d.id) or d.id] = d end
    end
  end
  local now = data.phase or 'waiting'
  if now == phase then return end
  phase = now
  for _, b in pairs(bots) do
    if running() or now == 'finished' or now == 'waiting' then b.pending = nil end
    if running() and b.slot then
      start(b)
    elseif not running() then
      b.stop, b.out, b.gone, b.outAt = nil, nil, nil, nil
      if now == 'waiting' or now == 'finished' then b.slot = nil end
    end
  end
end

-- What this PC is running, for the panel and the tests.
function D.botsList()
  local list = {}
  for pid, b in pairs(bots) do
    list[#list + 1] = { pid = pid, name = b.name, vid = b.vid, slot = b.slot, lap = b.lap, cp = b.armed,
      personality = styles[b.style] or 'classic', pooled = b.pooled, restored = b.restored, shared = b.shared, line = b.line, stop = b.stop and b.stop.at, out = b.out or b.gone or false }
  end
  table.sort(list, function (x, y) return x.pid < y.pid end)
  return list
end

-- ---------------------------------------------------------------------------
-- The panel
-- ---------------------------------------------------------------------------
function D.onBots(raw)
  local ok, t = pcall(host.decode, raw)
  if ok and type(t) == 'table' then host.ui('RaceManagerBots', t) end
end

function D.botsRequest() host.server('RM_BotsRequest', '') end

-- What the panel's Apply sends. `withMine`: the car at this PC goes along.
function D.botsApply(t, withMine)
  if type(t) ~= 'table' then return end
  if withMine then
    local v = host.ownVehicle()
    t.spec = v and link and link.describe(v:getID()) or nil
    t.label = t.spec and t.spec.model or nil
    if not t.spec then host.say('Get in the car the AI drivers should have first') return end
  end
  host.server('RM_BotsSet', host.encode(t))
end

local nextSpawn, reportAt = 0, 0
function D.botsUpdate(dt)
  clock = clock + dt
  local now = rawget(_G, 'PhoenixMPBots')
  if now ~= link then
    link, bots, phase = now, {}, 'waiting'
    if link then link.on(event) end
  end
  if link and link.performance and state.bots and state.bots.auto and clock >= reportAt then
    reportAt = clock + 2
    local sample = link.performance()
    if sample then host.server('RM_BotLoad', host.encode(sample)) end
  end
  if not link or next(bots) == nil then return end
  for pid, b in pairs(bots) do
    local v = veh(b)
    if v then
      b.lost = 0
      local ok, err = pcall(drive, b, v, dt)
      if not ok and b.err ~= err then
        b.err = err
        host.log('E', 'raceManager', 'AI driver ' .. b.name .. ': ' .. tostring(err))
      end
    elseif b.vid then
      -- Its car went. With the driver, or on its own?
      b.lost = (b.lost or 0) + dt
      if b.lost > 2 then
        if rows[pid] and not rows[pid].away and (b.fails or 0) < 3 then
          b.vid, b.spawnAt = nil, clock
        else
          bots[pid] = nil
        end
      end
    elseif b.car and clock >= nextSpawn and clock >= b.spawnAt and (b.fails or 0) < 3 then
      nextSpawn = clock + SPAWN_GAP
      make(b)
      if not b.vid then b.spawnAt = clock + 3 end
    end
  end
end

return D
