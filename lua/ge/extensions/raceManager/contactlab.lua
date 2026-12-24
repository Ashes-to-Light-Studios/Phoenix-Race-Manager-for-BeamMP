-- PhoenixRM: THE CONTACT LAB, game side: contact detection tested alone.
--
-- A full admin opens it on their own server with two or more cars of their own
-- spawned. Car 1 is the one they sit in; the rest are driven from here by the
-- game's own AI (ai.lua's slotTraffic mode: drive at a point, at a speed, no
-- road map needed). contacts.lua measures every car as it would in a session
-- and the server judges the reports, on the lab's own scoreboard.
--
-- ONE GAME SIMULATES EVERY CAR HERE, so the lab proves detection, attribution
-- and scoring. It cannot prove that two games agree under real lag.

local M = {}

M.DIR = 'settings/raceManager/contactLab'
M.TUNE = {
  PLACE = 1.5,       -- seconds for a placed car to drop and settle
  ARM = 0.8,         -- in gear and on the brakes before it moves
  RUNUP = 1.2,       -- from moving to touching
  LET_GO = 0.2,      -- before the touch, the speed is left to the car
  BRAKE = 0.1,       -- after the touch, everyone brakes
  RUB = 2.0,         -- or, in a rub, leans on this long first
  AFTER = 3.0,       -- from the brakes to the end of the run
  MISSED = 1.0,      -- no touch this long after it was due: they missed, so brake
  VERDICT = 8,       -- the server gets this long to judge
  EVERY = 0.1,       -- between commands to a car (the AI brakes after 0.5 s without one)
  BACK = 2.5,        -- a rammer reverses this long between hits
  STUCK = 2,         -- and gives up a charge that has stood still this long
  FRAMES = 6000,     -- a trace never grows past this
}
local T = M.TUNE

local host = {}
local on = false
local clock = 0
local list = {}          -- our cars, car 1 first: { id, sid, name, car }
local listAt, listKey = 0, ''
local act, ramming = nil, {}   -- nil | 'hold' | 'ram' | 'each'; sid -> { step, t, touched }
local cmdAt = 0
local queue = {}         -- car 2's reports held back by the simulated lag
local stage = nil        -- where scenarios run: { x, y, z, hx, hy }
local run = nil          -- the scenario under way
local runId = 0
local msg, file = '', nil
M.speed = 40                                -- km/h, for the ram buttons
M.lag = { delay = 0, jitter = 0, drop = 0 } -- ms, ms, percent

function M.init(h) host = h end

local function push()
  guihooks.trigger('RaceManagerContactLab', {
    on = on, act = act, speed = M.speed, lag = M.lag, msg = msg, file = file,
    spot = stage ~= nil, run = run and { scenario = run.scenario, step = run.step } or nil,
    cars = (function ()
      local out = {}
      for i, c in ipairs(list) do out[i] = { n = i, sid = c.sid, name = c.name } end
      return out
    end)(),
  })
end

local function say(text)
  msg = text or ''
  push()
end

local function toServer(payload)
  if host.inMultiplayer() then TriggerServerEvent('RM_ContactLab', jsonEncode(payload)) end
end

-- ---------------------------------------------------------------------------
-- Driving a car we do not sit in (vehicle VM: level-one long strings, `rm`)
-- ---------------------------------------------------------------------------
M.DRIVE = [=[
pcall(function ()
  if not ai.setSlotTrafficTarget then
    obj:queueGameEngineLua("raceManager.contactLab('noai')")
    return
  end
  ai.setSlotTrafficTarget(%.2f, %.2f, %.2f, %.2f)
end)
]=]
-- Reverse is the brake pedal in arcade gears, which is how the AI does it.
M.BACK = [=[
pcall(function ()
  if ai.mode ~= 'disabled' then ai.setMode('disabled') end
  local rmC = controller.mainController
  if rmC and rmC.setGearboxMode then
    rmLabGears = rmLabGears or electrics.values.gearboxMode or 'arcade'
    rmC.setGearboxMode('arcade')
  end
  input.event('steering', 0, 1)
  input.event('throttle', 0, 1)
  input.event('parkingbrake', 0, 1)
  input.event('brake', 0.7, 1)
end)
]=]
-- Hands off: the AI out, its gears back as they were, the parking brake as given.
M.RELEASE = [=[
pcall(function ()
  if ai.mode ~= 'disabled' then ai.setMode('disabled') end
  if rmLabGears then
    controller.mainController.setGearboxMode(rmLabGears)
    rmLabGears = nil
  end
  input.event('steering', 0, 1)
  input.event('throttle', 0, 1)
  input.event('brake', 0, 1)
  input.event('parkingbrake', %d, 1)
end)
]=]

local function tell(c, code)
  pcall(function () c.car.veh:queueLuaCommand(code) end)
end

local function drive(c, x, y, z, mps) tell(c, M.DRIVE:format(x, y, z, mps)) end
local function release(c, brake) tell(c, M.RELEASE:format(brake and 1 or 0)) end

local scratch = {}
local function pose(c)
  local s = scratch[c.sid] or {}
  scratch[c.sid] = s
  return host.contacts.read(c.car, s) and s or nil
end

local function heightOf(c)
  local ok, z = pcall(function () return c.car.veh:getPosition().z end)
  return ok and z or 0
end

-- Bring a car to `mps` the way it points. ADDED to every node, not set: setting
-- it would stop the wheels turning.
local function carry(c, mps)
  local s = pose(c)
  if not s then return end
  local dv = mps - (s.vx * s.hx + s.vy * s.hy)
  if math.abs(dv) < 0.2 then return end
  pcall(function ()
    local veh = c.car.veh
    veh:applyClusterVelocityScaleAdd(veh:getRefNodeId(), 1, s.hx * dv, s.hy * dv, 0)
  end)
end

-- ---------------------------------------------------------------------------
-- The cars
-- ---------------------------------------------------------------------------
local function relist()
  listAt = clock + 0.5
  local me = host.ownVehicle()
  local meId = me and host.vehicleId(me)
  local found = {}
  for id, car in pairs(host.contacts.cars()) do
    if car.mine then
      found[#found + 1] = { id = id, sid = car.sid, name = car.model or '', car = car,
        order = id == meId and -1 or tonumber(car.sid:match('%-(%d+)$')) or 0 }
    end
  end
  table.sort(found, function (a, b) return a.order < b.order end)
  -- No car 1 without a car of ours to sit in: nothing may drive in its place.
  if found[1] and found[1].order ~= -1 then found = {} end
  -- They took the seat of a car we were driving: it is theirs now.
  if act and found[1] and list[1] and found[1].sid ~= list[1].sid then
    release(found[1], false)
    ramming = {}
  end
  list = found
  local key = ''
  for _, c in ipairs(list) do key = key .. c.sid .. c.name .. ' ' end
  if key ~= listKey then listKey = key; push() end
end

-- ---------------------------------------------------------------------------
-- Simulated lag, on car 2's reports only
-- ---------------------------------------------------------------------------
-- `ago` was set as the report was made and is not touched here, which is what
-- a slow connection does to it.
function M.send(payload)
  local slow = list[2] and payload.car == list[2].sid
  local wait = 0
  if slow and (M.lag.delay > 0 or M.lag.jitter > 0 or M.lag.drop > 0) then
    if math.random() * 100 < M.lag.drop then
      if run then run.lags[#run.lags + 1] = 'drop' end
      return
    end
    wait = math.max(M.lag.delay + (math.random() * 2 - 1) * M.lag.jitter, 0) / 1000
    if run then run.lags[#run.lags + 1] = string.format('%.0f', wait * 1000) end
  end
  if wait > 0 then
    queue[#queue + 1] = { at = clock + wait, payload = payload }
  elseif host.inMultiplayer() then
    TriggerServerEvent('RM_Contact', jsonEncode(payload))
  end
end

local function flush()
  for i = #queue, 1, -1 do
    if clock >= queue[i].at then
      local q = table.remove(queue, i)
      if host.inMultiplayer() then TriggerServerEvent('RM_Contact', jsonEncode(q.payload)) end
    end
  end
end

function M.setLag(delay, jitter, drop)
  local function n(v, max) return math.min(math.max(math.floor(tonumber(v) or 0), 0), max) end
  M.lag = { delay = n(delay, 3000), jitter = n(jitter, 1000), drop = n(drop, 100) }
  push()
end

-- ---------------------------------------------------------------------------
-- The ram buttons
-- ---------------------------------------------------------------------------
local function victimOf(i)
  if act == 'ram' then return list[1] end
  return list[i + 1] or list[2]
end

local function ramOne(c, victim, st, dt)
  st.t = st.t + dt
  if st.step == 'back' then
    if st.t >= T.BACK then st.step, st.t, st.touched = 'go', 0, nil end
    return
  end
  local a, b = pose(c), pose(victim)
  if not (a and b) then return end
  local speed = math.sqrt(a.vx * a.vx + a.vy * a.vy)
  if (st.touched and clock - st.touched > 0.4) or (st.t > T.STUCK and speed < 1) then
    st.step, st.t = 'back', 0
    tell(c, M.BACK)
    return
  end
  -- Where the other car will be, not where it is.
  local mps = M.speed / 3.6
  local lead = math.min(math.sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2) / math.max(mps, 3), 1.5)
  local dx, dy = b.x + b.vx * lead - a.x, b.y + b.vy * lead - a.y
  -- The AI steers by the sideways angle alone, which is small for a point
  -- behind it: it would drive away from one. So turn hard first.
  if dx * a.hx + dy * a.hy < 0 then
    local side = dx * a.hy - dy * a.hx >= 0 and 8 or -8
    dx, dy = a.hx * 4 + a.hy * side, a.hy * 4 - a.hx * side
    mps = math.min(mps, 6)
  end
  drive(c, a.x + dx, a.y + dy, heightOf(victim), mps)
end

local function setAct(want, brake)
  for i = 2, #list do release(list[i], brake or want == 'hold') end
  act, ramming = want, {}
end

-- ---------------------------------------------------------------------------
-- Scenarios. The ids are the server's (contacts.lua SCENARIOS), which says what
-- each should give and judges it.
-- ---------------------------------------------------------------------------
-- Where each car is AS THEY TOUCH: f ahead and r to the right of car 1's center
-- (meters, from the cars' own sizes), the way it points (hf, hr), and its speed
-- in m/s. A run starts each car RUNUP seconds back from there.
M.SCENARIOS = {
  headon = function (a, b)
    return { { f = 0, hf = 1, v = 9 }, { f = a.hl + b.hl, hf = -1, v = 9 } }
  end,
  rearend = function (a, b)
    return { { f = 0, hf = 1, v = 14 }, { f = a.hl + b.hl, hf = 1, v = 5 } }
  end,
  -- Car 2 crosses left to right, so it is hit on its right side.
  tbone = function (a, b)
    return { { f = 0, hf = 1, v = 12 }, { f = a.hl + b.hw, hr = 1, v = 4 } }
  end,
  -- The same from its driver's side, the nose at the seat.
  door = function (a, b, _, seat)
    local hr = seat.side == 'right' and 1 or -1
    return { { f = 0, hf = 1, v = 12 }, { f = a.hl + b.hw, r = -hr * seat.along, hr = hr, v = 2 } }
  end,
  -- Side by side; car 1 leans over. Car 2 a little ahead, so car 1's front
  -- corner meets its side and not the other way about.
  rub = function (a, b)
    return { rub = true, { f = 0, hf = 1, v = 8 }, { f = 1, r = a.hw + b.hw + 0.8, hf = 1, v = 8 } }
  end,
  -- Nose to nose, so only the speeds can say who did it.
  parked = function (a, b)
    return { { f = 0, hf = 1, v = 12 }, { f = a.hl + b.hl, hf = -1, v = 0, brake = true } }
  end,
  -- Car 2 rolls free into car 3.
  pileup = function (a, b, c)
    return { { f = 0, hf = 1, v = 14 }, { f = a.hl + b.hl, hf = 1, v = 0 },
      { f = a.hl + 2 * b.hl + c.hl + 2.5, hf = 1, v = 0, brake = true } }
  end,
}

local function at(f, r)
  return stage.x + stage.hx * f + stage.hy * r, stage.y + stage.hy * f - stage.hx * r
end

local function setStage()
  local s = list[1] and pose(list[1])
  if not s then return false end
  local z = heightOf(list[1])
  stage = { x = s.x, y = s.y, z = host.groundAt(s.x, s.y, z) or z, hx = s.hx, hy = s.hy }
  return true
end

-- Is the spot level and empty from f0 to f1, r0 to r1? nil, or what is wrong.
-- The line of sight follows the ground, or a gentle slope would read as a wall.
local function blocked(f0, f1, r0, r1)
  if type(castRayStatic) ~= 'function' then return nil end
  for r = r0, r1, math.max((r1 - r0) / 2, 1) do
    local first, last
    for f = f0, f1, 5 do
      local x, y = at(f, r)
      local z = host.groundAt(x, y, (last or stage.z) + 1)
      if not z or (last and math.abs(z - last) > 0.5) then return 'the ground is not level' end
      first, last = first or z, z
    end
    local x0, y0 = at(f0, r)
    local x1, y1 = at(f1, r)
    local dir = vec3(x1 - x0, y1 - y0, last - first)
    local len = math.sqrt(dir.x * dir.x + dir.y * dir.y + dir.z * dir.z)
    dir = vec3(dir.x / len, dir.y / len, dir.z / len)
    local ok, dist = pcall(castRayStatic, vec3(x0, y0, first + 1), dir, len)
    if ok and type(dist) == 'number' and dist < len - 0.1 then return 'something is in the way' end
  end
  return nil
end

-- A car's middle on a point of the stage. The engine places the ref node, which
-- is not the middle. This is a vehicle reset, so it repairs too.
local function putCar(c, f, r, hx, hy)
  local ok, err = pcall(function ()
    local veh = c.car.veh
    local s = pose(c)
    local p = veh:getPosition()
    local dx, dy = s.x - p.x, s.y - p.y
    local lf, lr = dx * s.hx + dy * s.hy, dx * s.hy - dy * s.hx
    local x, y = at(f, r)
    local z = (host.groundAt(x, y, stage.z + 1) or stage.z) + host.refHeight(veh) + 0.05
    x, y = x - hx * lf - hy * lr, y - hy * lf + hx * lr
    local q = host.headingRot(hx, hy)
    if c == list[1] then host.noteSelfTeleport(x, y, z) end
    veh:setPositionRotation(x, y, z, q.x, q.y, q.z, q.w)
  end)
  if not ok then log('W', 'raceManager', 'Contact Lab: could not place a car: ' .. tostring(err)) end
  return ok
end

local function start(id)
  local build = M.SCENARIOS[id]
  if not build then return end
  local need = id == 'pileup' and 3 or 2
  if #list < need then return say('This one needs ' .. need .. ' cars of yours. You have ' .. #list .. '.') end
  for i = 1, need do
    if not pose(list[i]) then return say('Car ' .. i .. ' could not be read. Try again.') end
  end
  local seat = {}
  if id == 'door' then
    seat.along, seat.side = host.contacts.seat(list[2].car, pose(list[2]))
    if not seat.along then return say('The game does not say where car 2\'s driver sits. Try another car.') end
  end
  setAct(nil)
  if not stage and not setStage() then return end
  local plan = build(list[1].car, list[2].car, list[3] and list[3].car, seat)
  local back = plan.rub and 0 or T.RUNUP
  for _, p in ipairs(plan) do
    p.hf, p.hr, p.r = p.hf or 0, p.hr or 0, p.r or 0
    p.sf, p.sr = p.f - p.hf * p.v * back, p.r - p.hr * p.v * back
  end
  -- Car 1 starts where the stage is; the rest shift with it.
  local shift = -plan[1].sf
  local f1, r0, r1 = 0, -2, 2
  for _, p in ipairs(plan) do
    p.sf, p.f = p.sf + shift, p.f + shift
    f1 = math.max(f1, p.sf + 5, p.f + (plan.rub and 30 or 15))
    r0, r1 = math.min(r0, p.sr - 2), math.max(r1, p.sr + 2)
  end
  local why = blocked(-3, f1, r0, r1)
  if why then
    stage = nil
    return say(string.format('Not here: %s. Car 1 needs about %.0f m of flat, open ground ahead of it.', why, f1))
  end
  -- A car with no part in it goes behind car 1 if it stands in the way.
  for i = need + 1, #list do
    local s = pose(list[i])
    if s then
      local dx, dy = s.x - stage.x, s.y - stage.y
      local f, r = dx * stage.hx + dy * stage.hy, dx * stage.hy - dy * stage.hx
      if f > -8 and f < f1 + 3 and r > r0 - 3 and r < r1 + 3 then
        putCar(list[i], -14 - 8 * (i - need - 1), 0, stage.hx, stage.hy)
      end
    end
  end
  runId = runId + 1
  run = { id = runId, scenario = id, plan = plan, step = 'place', t = 0, cars = {}, frames = {}, lags = {}, index = {} }
  for i = 1, need do
    local p = plan[i]
    p.hx = stage.hx * p.hf + stage.hy * p.hr
    p.hy = stage.hy * p.hf - stage.hx * p.hr
    run.cars[i], run.index[list[i].id] = list[i], i
    if not putCar(list[i], p.sf, p.sr, p.hx, p.hy) then
      run = nil
      return say('Car ' .. i .. ' could not be placed. Try again.')
    end
  end
  cmdAt = 0
  say('Hands off the controls.')
end

-- One command each to the run's cars. `mps`: nil is each one's own speed.
local function command(mps)
  for i, p in ipairs(run.plan) do
    local c = run.cars[i]
    if p.v > 0 then
      local s = pose(c)
      if s then
        local x, y = s.x + p.hx * 40, s.y + p.hy * 40
        if run.plan.rub then
          -- Car 1 aims at a point ahead of car 2; car 2 keeps to its line.
          local b = pose(run.cars[2])
          if i == 1 and b then x, y = b.x + p.hx * 12, b.y + p.hy * 12 else x, y = at(p.f + 200, p.r) end
        end
        drive(c, x, y, stage.z, mps or p.v)
      end
    end
  end
end

local function hold()
  for i, p in ipairs(run.plan) do if p.v > 0 then carry(run.cars[i], p.v) end end
end

local function step(name) run.step, run.t = name, 0; push() end

local function abort(why)
  if not run then return end
  for _, c in ipairs(run.cars) do release(c, false) end
  if run.told then toServer({ what = 'cancel', run = run.id }) end
  run = nil
  say(why or '')
end

local function runStep(dt)
  run.t = run.t + dt
  local due = clock >= cmdAt
  if due then cmdAt = clock + T.EVERY end
  if run.step == 'place' then
    if run.t < T.PLACE then return end
    for i, p in ipairs(run.plan) do release(run.cars[i], p.brake) end
    local sids = {}
    for i, c in ipairs(run.cars) do sids[i] = c.sid end
    toServer({ what = 'run', scenario = run.scenario, run = run.id, cars = sids,
      lag = string.format('%d/%d/%d', M.lag.delay, M.lag.jitter, M.lag.drop) })
    run.told = true
    step('arm')
  elseif run.step == 'arm' then
    if due then command(0) end
    if run.t < T.ARM then return end
    command()
    hold()
    step('go')
  elseif run.step == 'go' then
    local rub, since = run.plan.rub, run.touchAt and clock - run.touchAt
    if not run.brakeAt and (since and since >= (rub and T.RUB or T.BRAKE)
        or not since and run.t >= (rub and T.RUB or T.RUNUP) + T.MISSED) then
      run.brakeAt = clock
    end
    if due then
      command(run.brakeAt and 0 or nil)
      if not since and not run.brakeAt and (rub or run.t < T.RUNUP - T.LET_GO) then hold() end
    end
    if run.brakeAt and clock - run.brakeAt >= T.AFTER then
      for i, c in ipairs(run.cars) do release(c, i > 1) end
      step('wait')
    end
  elseif run.step == 'wait' then
    -- Not before every held-back report has gone, or it is judged without them.
    if #queue > 0 then return end
    toServer({ what = 'done', run = run.id })
    step('judge')
  elseif run.step == 'judge' and run.t >= T.VERDICT then
    M.verdict(nil)
  end
end

-- contacts.lua saw one of our cars touch another.
-- What became of a car after a touch. No race here to carry it, so it is sent.
function M.onAfter(car, what, ago)
  if host.inMultiplayer() then
    TriggerServerEvent('RM_ContactLab', jsonEncode({ what = 'after', car = car.sid, [what] = ago }))
  end
end

function M.onTouch(car, other)
  if run and run.step == 'go' and run.index[car.id] and run.index[other.id] then
    run.touchAt = run.touchAt or clock
  end
  local st = ramming[car.sid]
  if st and st.victim == other.sid then st.touched = st.touched or clock end
end

-- ---------------------------------------------------------------------------
-- The trace: every frame contacts.lua saw, for tests/contact_lab_test.lua to
-- play back through the same code
-- ---------------------------------------------------------------------------
function M.onFrame(dt)
  if not run or not run.told or run.step == 'judge' or #run.frames >= T.FRAMES then return end
  local row = { string.format('%.4f', dt) }
  for i, c in ipairs(run.cars) do
    local s = pose(c)
    if not s then return end
    local o = map.objects[c.id]
    local hits = ''
    for otherId in pairs(o and o.objectCollisions or {}) do
      if run.index[otherId] then hits = hits .. run.index[otherId] end
    end
    row[i + 1] = string.format('%.3f %.3f %.3f %.3f %.4f %.4f %.0f %d %s', s.x, s.y, s.vx, s.vy, s.hx, s.hy,
      s.dmg, c.car.flats or 0, hits ~= '' and hits or '-')
  end
  run.frames[#run.frames + 1] = table.concat(row, '|')
end

local function save(verdict)
  local out = {
    'prm-contact-trace/1',
    'build=' .. tostring(host.build),
    'game=' .. tostring(beamng_versionb or beamng_version or '?'),
    'scenario=' .. run.scenario,
    'expect=' .. (verdict == nil and 'none' or verdict.pass and 'pass' or 'fail'),
    'verdict=' .. tostring(verdict and verdict.text or 'the server gave none'):gsub('[\r\n]', ' '),
    'lags=' .. table.concat(run.lags, ','),
  }
  for i, c in ipairs(run.cars) do
    local s = pose(c)
    local along, side = nil, nil
    if s then along, side = host.contacts.seat(c.car, s) end
    out[#out + 1] = string.format('car=%d %s %s %.3f %.3f', i, c.sid, c.name:gsub('%s', '_'), c.car.hl, c.car.hw)
      .. (along and string.format(' %.3f %s', along, side) or '')
  end
  out[#out + 1] = 'frames=' .. #run.frames
  for _, f in ipairs(run.frames) do out[#out + 1] = f end
  local text = table.concat(out, '\n') .. '\n'
  local path = string.format('%s/%s_%s_%s.txt', M.DIR, os.date('%Y-%m-%d_%H-%M-%S'), run.scenario,
    verdict == nil and 'none' or verdict.pass and 'pass' or 'fail')
  if FS and FS.directoryCreate then pcall(function () FS:directoryCreate(M.DIR, true) end) end
  local wrote = false
  if type(writeFile) == 'function' then
    local called, done = pcall(writeFile, path, text)
    wrote = called and done == true
  end
  return wrote and path or nil
end

-- The server's word on the run (nil: it never came).
function M.verdict(v)
  if not run then return end
  file = save(v)
  run = nil
  say((v == nil and 'The server gave no verdict.' or v.pass and 'Pass.' or 'Fail: ' .. tostring(v.text))
    .. (file and '' or ' The trace could not be saved.'))
end

-- prmContacts off RM_Update.
function M.onState(prm)
  local last = on and run and run.step == 'judge' and type(prm) == 'table' and type(prm.lab) == 'table' and prm.lab.last
  if type(last) == 'table' and last.run == run.id then M.verdict(last) end
end

-- ---------------------------------------------------------------------------
-- On, off, the buttons, every frame
-- ---------------------------------------------------------------------------
function M.onMode(mode)
  local want = mode == 'lab'
  -- Told again: a panel that has just loaded wants the state.
  if want == on then return want and push() end
  if not want then
    abort()
    for i = 1, #list do release(list[i], false) end
  end
  on, act, ramming, queue, list, listKey, stage = want, nil, {}, {}, {}, '', nil
  listAt = 0
  say('')
end

function M.lab(what, arg)
  if what == 'state' then return push() end
  if what == 'open' or what == 'close' then
    if host.inMultiplayer() then TriggerServerEvent('RM_ContactLog', what == 'open' and 'lab' or 'off') end
    return
  end
  if what == 'folder' then
    if FS and FS.directoryCreate then pcall(function () FS:directoryCreate(M.DIR, true) end) end
    if Engine and Engine.Platform and Engine.Platform.exploreFolder then
      pcall(Engine.Platform.exploreFolder, '/' .. M.DIR .. '/')
    end
    return
  end
  if not on then return end
  if what == 'noai' then
    setAct(nil)
    abort('This game build has no AI that drives at a point. The lab drives cars with BeamNG 0.41 or later.')
  elseif what == 'speed' then
    M.speed = math.min(math.max(tonumber(arg) or 40, 10), 120)
    push()
  elseif what == 'clear' then
    toServer({ what = 'clear' })
  elseif what == 'spot' then
    if run then return end
    if setStage() then say('Scenarios run from where car 1 is now.') end
  elseif what == 'run' then
    if run then return say('Let the one under way finish, or press Stop.') end
    relist()
    start(arg)
  elseif what == 'stop' then
    abort()
    setAct(nil, true)
    say('Stopped.')
  elseif what == 'hold' or what == 'ram' or what == 'each' then
    if run then return say('A scenario is under way. Press Stop first.') end
    relist()
    local need = what == 'each' and 3 or 2
    if #list < need then
      return say('That needs ' .. (need - 1) .. (need == 3 and ' other cars' or ' other car') .. ' of yours.')
    end
    setAct(what)
    say('')
  end
end

function M.update(dt)
  if not on then return end
  clock = clock + dt
  if clock >= listAt and not run then relist() end
  flush()
  if run then return runStep(dt) end
  if (act == 'ram' or act == 'each') and clock >= cmdAt then
    cmdAt = clock + T.EVERY
    for i = 2, #list do
      local c, victim = list[i], victimOf(i)
      if victim and victim ~= c then
        local st = ramming[c.sid]
        if not st or st.victim ~= victim.sid then
          st = { step = 'go', t = 0, victim = victim.sid }
          ramming[c.sid] = st
        end
        ramOne(c, victim, st, T.EVERY)
      end
    end
  end
end

return M
