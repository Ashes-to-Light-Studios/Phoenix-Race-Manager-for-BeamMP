-- PhoenixRM: TIRE WEAR, WARM-UP AND BRAKE COOLING, client side.
--
-- The server's switches (RM_Update tireWear = { on, rate, grip, flat, warmup,
-- warmRate, coldGrip, resetFresh, brakeHeat, heatWear, overheat, hotGrip,
-- brakeCooling }) put the vehicle extension raceManager_tireWear into
-- this driver's OWN car, and only that: a remote BeamMP car is driven by its
-- owner's game, which wears and warms it there. Nothing about tires is sent
-- between clients or to the server.
--
-- With race control's leave (optOut), a driver may switch all of it off for their
-- own car while free: no session and no started practice. Auto practice is
-- free, so its laps with tires off set no practice times. Any event runs on
-- the server's rules.
--
-- The car keeps its own wear and heat and reports them twice a second. This
-- side keeps a copy per car, because a vehicle reload (parts change, Ctrl+R)
-- drops the extension with them: during a session or practice the copy goes
-- back, outside them the reload fits fresh tires, as a reset does there. With
-- resetFresh both fit fresh tires in a session too, but only a reset the
-- driver was allowed: a pit stop's repair, a refused reset and our own
-- teleports are resets as well, and would each be a free set.
--
-- BRAKE COOLING rides along in the same extension: with race control's leave a
-- driver sets the front and rear of their own car between sessions, kept here for
-- each model of car they drive.

local D = {}
local host

local ASK_EVERY = 1.0   -- seconds between checks that our car carries the extension
local SILENT    = 3.0   -- no report for this long: load it again
local QUIET     = 1.0   -- reports ignored after a fit: one may predate it

local EXT = 'raceManager_tireWear'

local function blank()
  return { on = false, rate = 100, grip = 85, flat = false, warm = false, warmRate = 100, cold = 90,
    resetFresh = false, brakeHeat = false, heatWear = false, overheat = false, hot = 85, cooling = false }
end
-- What our car runs. on: wear. warm: warm-up. flat: a tire worn out goes flat.
-- cooling: the driver's brake cooling. Rates and grips in percent.
D.rules = blank()
-- The server's rules. D.rules is the same, or all off while the driver has
-- switched tires off (mine), race control allows it, and no event is running.
D.server = blank()
D.allow, D.mine = false, false
-- vehId -> { wear = { [wheel] = 0..1 }, heat = { [wheel] = 0.. }, temp =
-- { [wheel] = { inner, center, outer, core, effective } in C }, detail, wheels
-- = { {n,f,l,r,d} }, window = { lo, hi, air } in C, at, quiet }
D.cars = {}
-- The driver's own, both of them: the figures behind the grip, and a log of
-- every tire to a file of its own in DIR, for a spreadsheet. A car loading the
-- extension again starts another file.
D.details = false
D.logging = false
D.logFile = nil      -- the file being written, once the car says it opened it
D.DIR = 'settings/raceManager/tirelogs'
-- { cars = { [model] = { front, rear } in percent of stock } }, stock left out.
D.COOL_FILE = 'settings/raceManager/brakecooling.json'
D.COOL_MIN, D.COOL_MAX = 50, 150
local cooling        -- model -> { front, rear }, read once
local askIn, asked = 0, {}
local wasFree, wasCan = nil, false

function D.init(h) host = h end

-- Wear or warm-up: there are tires to look after.
function D.active()
  return D.rules.on or D.rules.warm
end

-- And what puts the extension in the car: those, or brake cooling on its own.
local function needed()
  return D.active() or D.rules.cooling
end

local function percent(x)
  x = tonumber(x)
  if not x or x ~= x then return 100 end
  return math.min(math.max(math.floor(x + 0.5), D.COOL_MIN), D.COOL_MAX)
end

local function savedCooling()
  if cooling then return cooling end
  cooling = {}
  local ok, data = pcall(function () return jsonReadFile(D.COOL_FILE) end)
  for model, s in pairs(ok and type(data) == 'table' and type(data.cars) == 'table' and data.cars or {}) do
    if type(s) == 'table' then cooling[tostring(model)] = { front = percent(s.front), rear = percent(s.rear) } end
  end
  return cooling
end

-- Read each time: another car can take over the same id.
local function modelOf(id)
  local veh = id and host.byId(id)
  local ok, model = pcall(function () return tostring(veh:getJBeamFilename()) end)
  return veh and ok and model or nil
end

-- The driver's front and rear for car `id`, percent of stock.
local function coolingOf(id)
  local s = savedCooling()[modelOf(id) or '']
  return s and s.front or 100, s and s.rear or 100
end

-- The driver's switch has taken off what the server has on. Such laps set no
-- practice times.
function D.offRules()
  local r, s = D.rules, D.server
  return r.on ~= s.on or r.warm ~= s.warm or r.cooling ~= s.cooling
end

local function send(veh, code)
  if veh then pcall(function () veh:queueLuaCommand(code) end) end
end

local function rulesCode(id)
  local r = D.rules
  local front, rear = 100, 100
  if r.cooling then front, rear = coolingOf(id) end
  return string.format('if %s then %s.setRules({wear=%s,rate=%d,grip=%.3f,flat=%s,warm=%s,warmRate=%d,cold=%.3f,'
    .. 'brakeHeat=%s,heatWear=%s,overheat=%s,hot=%.3f,cooling=%s,front=%.2f,rear=%.2f}) end',
    EXT, EXT, tostring(r.on), r.rate, r.grip / 100, tostring(r.flat), tostring(r.warm), r.warmRate, r.cold / 100,
    tostring(r.brakeHeat), tostring(r.heatWear), tostring(r.overheat), r.hot / 100,
    tostring(r.cooling), front / 100, rear / 100)
end

local function unloadCode()
  return string.format('if %s then extensions.unload(%q) end', EXT, EXT)
end

-- The driver's own two, for car `id`. Kept apart: a log sent again starts
-- another file.
local function detailsCode()
  return string.format('if %s then %s.setDetails(%s) end', EXT, EXT, tostring(D.details))
end

local function logCode(id)
  if not D.logging then return string.format('if %s then %s.setLog(nil) end', EXT, EXT) end
  if FS and FS.directoryCreate then pcall(function () FS:directoryCreate(D.DIR, true) end) end
  return string.format('if %s then %s.setLog(%q) end', EXT, EXT,
    string.format('%s/tires_%s_%d.csv', D.DIR, os.date('%Y-%m-%d_%H%M%S'), id))
end

local function car(id)
  local c = D.cars[id]
  if not c then
    c = { wear = {}, zones = {}, heat = {}, over = {}, temp = {}, detail = {}, wheels = {}, at = -1, quiet = -1 }
    D.cars[id] = c
  end
  return c
end

-- Fresh, cold tires as far as GE knows.
local function wipe(c)
  c.wear, c.zones, c.heat, c.over, c.temp = {}, {}, {}, {}, {}
end

local function names(list)
  local parts = {}
  for _, n in ipairs(list) do parts[#parts + 1] = string.format('%q', tostring(n)) end
  return '{' .. table.concat(parts, ',') .. '}'
end

-- A tire's grip against new and warm, as the car extension works it out.
local function gripOf(wear, heat, over)
  local r, g = D.rules, 1
  if r.on then g = 1 - (1 - r.grip / 100) * wear end
  if r.warm then g = g * (r.cold / 100 + (1 - r.cold / 100) * math.min(heat, 1) - (1 - r.hot / 100) * (r.overheat and over or 0)) end
  return g
end

-- The HUD (the panel's TIRES readout and the PhoenixRM Tire Wear app): our driven
-- car's tires, front left first. zones: wear of the inner, center and outer
-- tread, wear their mean; one can pass 1. heat: 0 at the air's temperature, 1 at the
-- bottom of the window. temp: inner, center, outer, core and effective in C,
-- window the two C it is judged by, its own by its tread, both only with
-- warm-up on. gone: no tire on the hub. detail: as the car sent it, for a
-- driver who asked. pit: the set the next stop changes, all
-- of them with wear off, or nil. cooling: the driver's brakes, with tires on or
-- off: front and rear in percent, the discs' C at each end, none for a car with
-- no brake temperatures, which cooling does nothing for.
local function push(id)
  local c = id and D.cars[id]
  local r = D.rules
  local pit = host.pitTires and host.pitTires() or nil
  if pit and not r.on then pit = 'all' end
  -- canOff: the driver's switch is live. off: it is set. features: the rest of
  -- what is in force, each only where what it needs is on too.
  local out = { on = D.active() and c ~= nil, wear = r.on, warm = r.warm, set = host.tireSet(), pit = pit,
    wheels = {}, canOff = wasCan == true, off = D.mine, details = D.details, logging = D.logging,
    logFile = D.logging and D.logFile or nil, window = r.warm and c and c.window or nil,
    features = { resetFresh = r.resetFresh, brakeHeat = r.warm and r.brakeHeat,
      heatWear = r.on and r.warm and r.heatWear, overheat = r.warm and r.overheat, cooling = r.cooling } }
  if r.cooling and id then
    local front, rear = coolingOf(id)
    local discs = c and c.discs
    out.cooling = { front = front, rear = rear, locked = host.locked(),
      frontC = discs and discs.front, rearC = discs and discs.rear,
      none = discs ~= nil and not discs.front and not discs.rear }
  end
  if out.on then
    for _, w in ipairs(c.wheels) do
      local wear, heat = c.wear[w.n] or 0, c.heat[w.n] or 0
      -- Just fitted, and not reported yet: at the air's temperature.
      local temp = c.temp[w.n]
      if r.warm and not temp and c.window then
        local a = c.window.air
        temp = { a, a, a, a, a }
      end
      local own = r.warm and c.window and w.o
      out.wheels[#out.wheels + 1] = { name = w.n, wear = wear, zones = r.on and (c.zones[w.n] or { wear, wear, wear }) or nil,
        heat = heat, grip = gripOf(wear, heat, c.over[w.n] or 0),
        front = w.f, left = w.l, right = w.r, flat = w.d, gone = w.g, temp = r.warm and temp or nil,
        window = own and { lo = own.lo, hi = own.hi, air = c.window.air } or nil,
        detail = D.details and c.detail[w.n] or nil }
    end
    table.sort(out.wheels, function (a, b)
      if a.front ~= b.front then return a.front end
      if a.left ~= b.left then return a.left end
      return a.name < b.name
    end)
  end
  guihooks.trigger('RaceManagerTires', out)
end

local function pct(x, lo, hi, default)
  return math.min(math.max(math.floor(tonumber(x) or default), lo), hi)
end

-- Our car's rules from the server's and the driver's switch. All off unloads
-- the extension, which gives the grip back; back on is fresh tires.
local function apply()
  local s, r = D.server, D.rules
  wasFree = host.free()
  local can = D.allow and (s.on or s.warm or s.cooling) and wasFree
  local off = can and D.mine
  local n = {}
  for k, val in pairs(s) do
    if type(val) == 'boolean' then n[k] = val and not off else n[k] = val end
  end
  local canMoved = can ~= wasCan
  wasCan = can
  local same = true
  for k, val in pairs(n) do same = same and r[k] == val end
  if same then
    if canMoved then D.refresh() end
    return
  end
  for k, val in pairs(n) do r[k] = val end
  local now = needed()
  for id, c in pairs(D.cars) do
    local veh = host.byId(id)
    if veh and host.isOwn(id) then send(veh, now and rulesCode(id) or unloadCode()) end
    -- The extension may stay for the brakes: off is still fresh tires.
    if not D.active() then wipe(c) end
  end
  if not now then D.cars = {} end
  asked, askIn = {}, 0
  D.refresh()
end

-- From RM_Update. optOut: race control lets drivers switch tires off between
-- events.
function D.sync(t)
  if type(t) ~= 'table' then return end
  D.server = {
    on = t.on == true, rate = pct(t.rate, 10, 1000, 100), grip = pct(t.grip, 50, 99, 85),
    flat = t.flat == true, warm = t.warmup == true, warmRate = pct(t.warmRate, 25, 400, 100), cold = pct(t.coldGrip, 50, 99, 90),
    resetFresh = t.resetFresh == true, brakeHeat = t.brakeHeat == true, heatWear = t.heatWear == true,
    overheat = t.overheat == true, hot = pct(t.hotGrip, 50, 99, 85), cooling = t.brakeCooling == true,
  }
  D.allow = t.optOut == true
  apply()
end

-- The driver's own switch, from the panel. Stays set: it applies again once
-- the event that overrode it is over.
function D.setMine(on)
  D.mine = on == true
  apply()
  D.refresh()
end

-- Leaving the server: no rules, no wear, the grip given back.
function D.off()
  D.logging, D.logFile = false, nil
  local s = D.server
  D.sync({ on = false, rate = s.rate, grip = s.grip, flat = s.flat, warmup = false, warmRate = s.warmRate,
    coldGrip = s.cold, hotGrip = s.hot })
end

-- The driver's brake cooling, for every car of theirs of the model they are in.
-- Not while a session runs.
function D.setCooling(front, rear)
  local veh = host.ownVehicle()
  local model = modelOf(veh and host.vehicleId(veh))
  if D.rules.cooling and model and not host.locked() then
    front, rear = percent(front), percent(rear)
    local all = savedCooling()
    all[model] = (front ~= 100 or rear ~= 100) and { front = front, rear = rear } or nil
    if not pcall(function () jsonWriteFile(D.COOL_FILE, { cars = all }, true) end) then
      log('W', 'raceManager', 'Brake cooling: could not save ' .. D.COOL_FILE)
    end
    for id in pairs(D.cars) do
      if host.isOwn(id) and modelOf(id) == model then send(host.byId(id), rulesCode(id)) end
    end
  end
  D.refresh()
end

-- The driver's own two, from the panel: every car of ours is told.
local function tellOwn(code)
  for id in pairs(D.cars) do
    local veh = host.isOwn(id) and host.byId(id)
    if veh then send(veh, code(id)) end
  end
  D.refresh()
end

function D.setDetails(on)
  if D.details == (on == true) then return end
  D.details = on == true
  for _, c in pairs(D.cars) do c.detail = {} end
  tellOwn(detailsCode)
end

function D.setLogging(on)
  if D.logging == (on == true) then return end
  D.logging, D.logFile = on == true, nil
  tellOwn(logCode)
end

-- The car opened its log file, or could not, or could not go on writing it.
function D.onLog(id, ok, path)
  if not D.logging or not host.isOwn(tonumber(id)) then return end
  if ok == true then
    D.logFile = tostring(path)
  else
    D.setLogging(false)
    host.notice('Tire log stopped: the file could not be written')
  end
  D.refresh()
end

-- Our driven car carries the extension while either is on. The load is asked
-- for again only when the car has gone quiet: a reload dropped it. An event
-- starting or ending moves the driver's switch in or out of force.
function D.update(dt)
  if host.free() ~= wasFree then apply() end
  if not needed() then return end
  askIn = askIn - dt
  if askIn > 0 then return end
  askIn = ASK_EVERY
  local veh = host.ownVehicle()
  local id = veh and host.vehicleId(veh)
  if not id then return end
  local now = host.now()
  local c = D.cars[id]
  if c and now - c.at < SILENT then return end
  if asked[id] and now - asked[id] < SILENT then return end
  asked[id] = now
  send(veh, string.format('if not %s then extensions.load(%q) else %s end', EXT, EXT, rulesCode(id)))
end

-- The extension loaded in car `id`: its rules, and the wear and heat it had
-- if the reload happened during a session or practice.
function D.onHello(id)
  id = tonumber(id)
  if not id or not host.isOwn(id) then return end
  local veh = host.byId(id)
  if not veh then return end
  if not needed() then
    send(veh, unloadCode())
    return
  end
  local c = car(id)
  local code = rulesCode(id)
  if D.active() and host.keepWear() and (next(c.wear) ~= nil or next(c.temp) ~= nil) then
    local parts, seen = {}, {}
    for _, list in ipairs({ c.wear, c.temp }) do
      for n in pairs(list) do
        if not seen[n] then
          seen[n] = true
          local t = c.temp[n]
          local z = c.zones[n]
          parts[#parts + 1] = string.format('[%q]={%.4f%s%s}', n, c.wear[n] or 0,
            t and string.format(',%.1f,%.1f,%.1f,%.1f', t[1], t[2], t[3], t[4]) or '',
            z and string.format(',z={%.4f,%.4f,%.4f}', z[1], z[2], z[3]) or '')
        end
      end
    end
    code = code .. string.format(' if %s then %s.restore({%s}) end', EXT, EXT, table.concat(parts, ','))
  else
    wipe(c)
  end
  c.at = host.now()
  send(veh, code .. ' ' .. detailsCode() .. (D.logging and ' ' .. logCode(id) or ''))
end

-- The car's report: { n = wheel, w = wear, h = heat, v = overheated, f = front, l = left,
-- r = right, d = flat, g = gone, u = wear by zone, t = temperatures, o = its window, x = detail },
-- a slick's window with the air, and with brake cooling on the discs { f, r } in
-- C. A car reporting under other rules is put right.
function D.onReport(id, on, list, window, discs)
  id = tonumber(id)
  if not id or type(list) ~= 'table' or not host.isOwn(id) then return end
  local veh = host.byId(id)
  if (on == true) ~= needed() then
    send(veh, needed() and rulesCode(id) or unloadCode())
    return
  end
  local c = car(id)
  local now = host.now()
  c.at = now
  c.discs = type(discs) == 'table' and { front = tonumber(discs.f), rear = tonumber(discs.r) } or nil
  if now < c.quiet then return end
  if type(window) == 'table' and tonumber(window.lo) and tonumber(window.hi) and tonumber(window.air) then
    c.window = { lo = tonumber(window.lo), hi = tonumber(window.hi), air = tonumber(window.air) }
  end
  local wear, zones, heat, over, temp, detail, wheels = {}, {}, {}, {}, {}, {}, {}
  for _, w in ipairs(list) do
    if type(w) == 'table' and type(w.n) == 'string' then
      wear[w.n] = math.min(math.max(tonumber(w.w) or 0, 0), 1)
      heat[w.n] = math.max(tonumber(w.h) or 0, 0)
      over[w.n] = math.min(math.max(tonumber(w.v) or 0, 0), 1)
      if type(w.u) == 'table' and #w.u == 3 then zones[w.n] = w.u end
      if type(w.t) == 'table' and #w.t == 5 then temp[w.n] = w.t end
      if type(w.x) == 'table' then detail[w.n] = w.x end
      local lo, hi = type(w.o) == 'table' and tonumber(w.o[1]), type(w.o) == 'table' and tonumber(w.o[2])
      wheels[#wheels + 1] = { n = w.n, f = w.f == true, l = w.l == true, r = w.r == true, d = w.d == true,
        g = w.g == true, o = lo and hi and { lo = lo, hi = hi } or nil }
    end
  end
  c.wear, c.zones, c.heat, c.over, c.temp, c.detail, c.wheels = wear, zones, heat, over, temp, detail, wheels
  local own = host.ownVehicle()
  if own and host.vehicleId(own) == id then push(id) end
end

-- Fresh, cold tires on car `id`: the named wheels, all of them with no list.
function D.fit(id, list)
  if not D.active() then return end
  local veh = id and host.byId(id)
  if not veh then return end
  local c = car(id)
  if list then
    for _, n in ipairs(list) do c.wear[n], c.zones[n], c.heat[n], c.over[n], c.temp[n] = 0, nil, 0, 0, nil end
  else
    wipe(c)
  end
  c.quiet = host.now() + QUIET
  send(veh, string.format('if %s then %s.fit(%s) end', EXT, EXT, list and names(list) or 'nil'))
  push(id)
end

-- Every car of ours fresh: a session is starting. A driver's switch gives way
-- first; the car then loads the extension with fresh tires.
function D.fresh()
  if host.free() ~= wasFree then apply() end
  if not D.active() then return end
  for id in pairs(D.cars) do
    if host.isOwn(id) then D.fit(id, nil) end
  end
end

-- Our car reset. Outside a session or practice that is a fresh car, tires
-- included. A reset may have reloaded the car's VM and the extension with it,
-- so the next check asks rather than waiting for the reports to stop.
function D.onReset(id)
  id = tonumber(id)
  if not needed() or not id or not host.isOwn(id) then return end
  local c = D.cars[id]
  if not c then return end
  c.at, asked[id], askIn = -1, nil, 0
  if not host.keepWear() then D.fit(id, nil) end
end

-- And that reset was the driver's own, allowed: in a session or practice,
-- fresh tires when race control has a reset fit them.
function D.onDriverReset(id)
  id = tonumber(id)
  if not D.rules.resetFresh or not host.keepWear() or not id or not host.isOwn(id) then return end
  D.fit(id, nil)
end

-- Our car spawned: a reload (Ctrl+R, a parts change), which is no reset. With
-- resetFresh there is nothing for the hello to put back.
function D.onSpawned(id)
  id = tonumber(id)
  local c = id and D.cars[id]
  if c and D.rules.resetFresh and host.isOwn(id) then wipe(c) end
end

local PICK = {
  front = function (w) return w.f end,
  rear  = function (w) return not w.f end,
  left  = function (w) return w.l end,
  right = function (w) return w.r end,
  fl    = function (w) return w.f and w.l end,
  fr    = function (w) return w.f and w.r end,
  rl    = function (w) return not w.f and w.l end,
  rr    = function (w) return not w.f and w.r end,
}

-- The wheels of a set on car `id`: 'all', 'front', 'rear', 'left', 'right'
-- or one corner, 'fl', 'fr', 'rl', 'rr'. nil while the car has not reported
-- its wheels.
function D.setNames(id, set)
  local c = id and D.cars[id]
  if not c or #c.wheels == 0 then return nil end
  local keep = PICK[set]
  local out = {}
  for _, w in ipairs(c.wheels) do
    if not keep or keep(w) then out[#out + 1] = w.n end
  end
  return out
end

-- A car gone: its id may come back as another car.
function D.forget(id)
  id = tonumber(id)
  if id then D.cars[id], asked[id] = nil, nil end
end

-- The HUD again, for the driven car (a plan change moves the set shown).
function D.refresh()
  local veh = host.ownVehicle()
  push(veh and host.vehicleId(veh))
end

return D
