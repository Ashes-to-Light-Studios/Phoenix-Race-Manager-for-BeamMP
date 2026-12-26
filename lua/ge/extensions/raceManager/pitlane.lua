-- PhoenixRM: THE PIT LANE AND THE SPEED LIMITER.
--
-- The pit lane runs from crossing a pit entry gate, or a stop in a stall, to
-- crossing a pit exit gate. A layout without both has it within the stall
-- radius instead (session.pitSpeed.radius): a lane right beside the track wants
-- the gates, or the radius reaches the track too.

local D = {}

-- What the car calls, by name: raceManager.lua copies it onto the extension.
local M = {}
D.panel = M

-- Assigned by init. `lane` is pit.lane, read by the warning and the reports too.
-- reportNow sends the next progress report this frame.
local TUNE, pitstop, pit, lane, track, session
local gateDims, rectCrossesGate, sampledVehicle, ownVehicle, vehicleId
local sessionRunning, pushNotice, reportNow

-- 'gates' (an entry and an exit), 'stalls' (the radius round them), or nil:
-- no pit lane on this layout.
function D.mode()
  if #track.pitEntry > 0 and #track.pitExit > 0 then return 'gates' end
  if #track.pitRoute > 0 then return 'stalls' end
  return nil
end

-- Within `r` metres of a stall, across the ground (PIT_LANE_DZ up or down).
function D.nearStall(pos, r)
  local r2 = r * r
  for _, wp in ipairs(track.pitRoute) do
    local dx, dy = pos.x - wp.x, pos.y - wp.y
    if dx * dx + dy * dy <= r2 and math.abs(pos.z - (wp.z or pos.z)) <= TUNE.PIT_LANE_DZ then
      return true
    end
  end
  return false
end

local function anyWithin(list, pos, r2)
  for _, wp in ipairs(list) do
    local dx, dy = pos.x - wp.x, pos.y - wp.y
    if dx * dx + dy * dy <= r2 then return true end
  end
  return false
end

-- Through `wp` this frame: (crossed, backwards). `side`: metres the gate grows
-- each side, for the crossings that take a car OUT of the lane; it grows by
-- PIT_LANE_SLACK up and down then.
local function crossing(wp, prev, cur, side)
  local w, h, d = gateDims(wp)
  if side then
    local k = TUNE.PIT_LANE_SLACK
    w, h, d = w + 2 * side, h + k, d + k
  end
  return rectCrossesGate(wp, prev, cur, w, h, d)
end

-- In or out of the lane through its gates, the way each gate faces (the way
-- the car was driven through it when it was placed). Backwards through the
-- entry is out; backwards through the exit is in. EVERY WAY IN STARTS THE GATE
-- COUNT OVER: the gates driven since the last visit read as an exit missed, and
-- a car out for more than a lap was put straight back out.
local function throughGates(prev, cur, inside)
  for _, wp in ipairs(track.pitEntry) do
    local c, back = crossing(wp, prev, cur)
    if c and not back then inside, lane.gates = true, 0 end
    c, back = crossing(wp, prev, cur, TUNE.PIT_LANE_SLACK)
    if c and back then inside = false end
  end
  local side = #track.pitExit == 1 and TUNE.PIT_LANE_PAST or TUNE.PIT_LANE_SLACK
  for _, wp in ipairs(track.pitExit) do
    local c, back = crossing(wp, prev, cur, side)
    if c and not back then inside = false end
    c, back = crossing(wp, prev, cur)
    if c and back then inside, lane.gates = true, 0 end
  end
  return inside
end

-- Told on the way in and out: the speed, and that the limiter holds it.
-- Nothing with the pit lane speed off: the lane is only watched then.
local function told(inside)
  if not session.pitSpeed.limiter then return end
  local slow = session.slow
  if inside then
    pushNotice('pit', 'PIT LANE', { sub = 'limiter on, ' .. (slow.pitText or '') .. '. This stop: '
      .. pitstop.planText(pitstop.effective(pit.plan)), color = 'amber' })
  else
    pushNotice('pit', 'PIT EXIT', { sub = 'limiter off', color = 'green' })
  end
end

-- Every frame, before the warning and the limiter read it. Only where stalls
-- work (a session or practice), and only on a layout that has a pit lane;
-- anywhere else it is out and forgotten. Gates are watched with the pit lane
-- speed off too: the server is told who is in the pits (reportProgress). The
-- stall radius is only for the speed.
function D.update()
  local mode = D.mode()
  local veh, pos = nil, nil
  if mode and (session.pitSpeed.limiter or mode == 'gates') and pitstop.live() then veh, pos = sampledVehicle() end
  if not pos then
    lane.inside, lane.known, lane.prev, lane.mode = false, false, nil, mode
    return
  end
  local id = vehicleId(veh)
  -- Another car, or the layout changed under it: read afresh.
  if mode ~= lane.mode or id ~= lane.veh then lane.known, lane.prev = false, nil end
  lane.mode, lane.veh = mode, id
  local was = lane.inside
  if mode == 'stalls' then
    -- A few metres more to leave than to arrive, so a car on the edge does not
    -- flicker in and out.
    lane.inside = D.nearStall(pos, session.pitSpeed.radius + (was and 5 or 0))
  elseif pit.active then
    -- Held in a stall is in the pits, the entry gate crossed or not: a car that
    -- went by the end of it had no limiter on the way out.
    lane.inside = true
  elseif not lane.known then
    -- A field gridded in the stalls starts in the pit lane; anybody else is
    -- in once they cross an entry.
    lane.inside = (session.gridFromPits and sessionRunning()
      and D.nearStall(pos, TUNE.PIT_LANE_SEED)) or false
  elseif lane.prev then
    lane.inside = throughGates(lane.prev, pos, was)
    -- The exit missed altogether: nowhere near the pits is not in them, nor is
    -- a car a lap of gates on, where the whole track is near them.
    if lane.inside then
      local r2 = TUNE.PIT_LANE_FAR * TUNE.PIT_LANE_FAR
      if lane.gates > #track.route or not (anyWithin(track.pitEntry, pos, r2) or anyWithin(track.pitExit, pos, r2)
          or anyWithin(track.pitRoute, pos, r2)) then
        lane.inside = false
      end
    end
  end
  -- Told only on a change seen while driving, not on the first read. The server
  -- hears of it on the next report, sent this frame.
  if lane.inside ~= was then reportNow(); lane.gates = 0 end
  -- Not over a stop's own notice, which says what it is doing.
  if lane.known and lane.inside ~= was and not pit.active then told(lane.inside) end
  lane.known = true
  -- In place, as checkGates does: a steady frame allocates nothing.
  local pp = lane.prev
  if pp then
    pp.x, pp.y, pp.z = pos.x, pos.y, pos.z
  else
    lane.prev = { x = pos.x, y = pos.y, z = pos.z }
  end
end

-- A session starting: the lane is read afresh (gridded in the stalls or not).
function D.forget()
  lane.inside, lane.known, lane.prev = false, false, nil
end

-- THE SPEED LIMITER. BeamNG v0.40's vehicle controller has a temporary top
-- speed limit: a PID on the throttle against wheel speed, the one a factory
-- limiter uses, so any input device and either gearbox mode is held the same
-- way. It only takes throttle away: it never brakes, so a car arriving fast
-- coasts down to it. A car's reset takes it off, so it is put on again every
-- LIMIT_EVERY while wanted.
--
-- What it is on: vehId the car, mps the limit it was set to in m/s, kind what
-- holds it ('caution', 'pace' or 'pit'), due the next re-assert, supported what
-- the car said when asked (true has one, false has none, nil unknown), toldNone
-- the car its driver was told has none.
local lim = {}
D.limiter = lim

-- Run in the vehicle VM. Guarded down to the functions: a car whose main
-- controller is not BeamNG's (some mods), or an older game, has none, and the
-- car says which. `rm` names: tests/scope_test.lua scans these strings as code.
lim.ON = [=[
pcall(function ()
  local rmC = controller and controller.mainController
  local rmHas = rmC and rmC.setTopSpeedLimitTemporary and rmC.setTopSpeedLimitTemporaryActive
  if rmHas then
    rmC.setTopSpeedLimitTemporary(%.3f)
    rmC.setTopSpeedLimitTemporaryActive(true)
  end
  obj:queueGameEngineLua('raceManager.onLimiterAck(' .. tostring(obj:getID()) .. ',' .. (rmHas and 'true' or 'false') .. ')')
end)
]=]
lim.OFF = [=[
pcall(function ()
  local rmC = controller and controller.mainController
  if rmC and rmC.setTopSpeedLimitTemporaryActive then rmC.setTopSpeedLimitTemporaryActive(false) end
end)
]=]

local function send(vehId, mps, veh)
  if not veh then
    local ok, v = pcall(getObjectByID, vehId)
    veh = ok and v or nil
  end
  if not veh then return end
  pcall(veh.queueLuaCommand, veh, mps and string.format(lim.ON, mps) or lim.OFF)
end

-- The limit this car is held to by its limiter in m/s, and what holds it, or
-- nil. The warning's own rule (slow.applies, slow.pitApplies), where the admin
-- has the limiter on for it; in the pit lane under a caution, the lower. Set
-- LIMIT_UNDER below the number so the car settles at it, not just over.
function lim.wanted()
  local slow = session.slow
  local mps, kind = nil, nil
  if session.cautionSpeed.limiter and slow.applies() then
    mps, kind = slow.limitMps(), session.pacing and 'pace' or 'caution'
  end
  if slow.pitApplies() then
    local p = slow.pitMps()
    if not mps or p < mps then mps, kind = p, 'pit' end
  end
  if not mps then return nil end
  return math.max(mps - TUNE.LIMIT_UNDER, 1), kind
end

-- Off on the car it is on, now.
function lim.off()
  if lim.vehId == nil then return end
  send(lim.vehId, nil)
  lim.vehId, lim.mps, lim.kind, lim.due, lim.supported = nil, nil, nil, 0, nil
end

function lim.update(dt)
  local mps, kind = lim.wanted()
  local veh = mps and ownVehicle() or nil
  local id = veh and vehicleId(veh) or nil
  -- Not wanted any more, or on another car than ours now.
  if lim.vehId ~= nil and lim.vehId ~= id then lim.off() end
  if not id then return end
  lim.kind = kind
  lim.due = lim.due - dt
  if id == lim.vehId and mps == lim.mps and lim.due > 0 then return end
  lim.due = TUNE.LIMIT_EVERY
  lim.vehId, lim.mps = id, mps
  send(id, mps, veh)
end

-- Our car reset (a repair, a pit stop's service, a recovery): the reload took
-- the limiter off with everything else. On again this frame, not in a quarter
-- of a second.
function lim.onReset(vehId)
  if vehId ~= nil and vehId == lim.vehId then lim.due = 0 end
end

-- A car gone takes its limiter with it: nothing to switch off.
function lim.forget(vehId)
  if vehId ~= nil and vehId == lim.vehId then
    lim.vehId, lim.mps, lim.kind, lim.due, lim.supported = nil, nil, nil, 0, nil
  end
end

-- The car's answer: it has a limiter (true) or none (false). Told once per car
-- that has none: the warning is all it gets.
function M.onLimiterAck(vehId, has)
  vehId = tonumber(vehId)
  if vehId == nil or vehId ~= lim.vehId then return end
  lim.supported = has == true
  if not lim.supported and lim.toldNone ~= vehId then
    lim.toldNone = vehId
    pushNotice('pit', 'NO SPEED LIMITER ON THIS CAR',
      { sub = 'hold ' .. ((lim.kind == 'pit' and session.slow.pitShort or session.slow.cautionShort) or 'the speed')
        .. ' yourself', color = 'amber' })
    log('W', 'raceManager', 'Speed limiter: this car has none (vehicle ' .. tostring(vehId) .. ')')
  end
end

function D.init(h)
  TUNE, pitstop, pit, lane = h.TUNE, h.pitstop, h.pit, h.pit.lane
  track, session = h.track, h.session
  gateDims, rectCrossesGate = h.gateDims, h.rectCrossesGate
  sampledVehicle, ownVehicle, vehicleId = h.sampledVehicle, h.ownVehicle, h.vehicleId
  sessionRunning, pushNotice, reportNow = h.sessionRunning, h.pushNotice, h.reportNow
  -- Fresh at every init: a module outlives a reload of the extension.
  lim.vehId, lim.mps, lim.kind, lim.due, lim.supported, lim.toldNone = nil, nil, nil, 0, nil, nil
end

return D
