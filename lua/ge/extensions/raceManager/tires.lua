-- Race Manager: TIRE WEAR AND WARM-UP, client side.
--
-- The server's switches (RM_Update tireWear = { on, rate, grip, flat, warmup,
-- warmRate, coldGrip }) put the vehicle extension raceManager_tireWear into
-- this driver's OWN car, and only that: a remote BeamMP car is driven by its
-- owner's game, which wears and warms it there. Nothing about tires is sent
-- between clients or to the server.
--
-- With race control's leave (optOut), a driver may switch both off for their
-- own car while free: no session and no started practice. Auto practice is
-- free, so its laps with tires off set no practice times. Any event runs on
-- the server's rules.
--
-- The car keeps its own wear and heat and reports them twice a second. This
-- side keeps a copy per car, because a vehicle reload (parts change, Ctrl+R)
-- drops the extension with them: during a session or practice the copy goes
-- back, outside them the reload fits fresh tires, as a reset does there.

local D = {}
local host

local ASK_EVERY = 1.0   -- seconds between checks that our car carries the extension
local SILENT    = 3.0   -- no report for this long: load it again
local QUIET     = 1.0   -- reports ignored after a fit: one may predate it

local EXT = 'raceManager_tireWear'

-- What our car runs. on: wear. warm: warm-up. flat: a tire worn out goes flat.
-- Rates and grips in percent.
D.rules = { on = false, rate = 100, grip = 85, flat = false, warm = false, warmRate = 100, cold = 90 }
-- The server's rules. D.rules is the same, or both off while the driver has
-- switched tires off (mine), race control allows it, and no event is running.
D.server = { on = false, rate = 100, grip = 85, flat = false, warm = false, warmRate = 100, cold = 90 }
D.allow, D.mine = false, false
-- vehId -> { wear = { [wheel] = 0..1 }, heat = { [wheel] = 0.. }, wheels = { {n,f,l,r,d} }, at, quiet }
D.cars = {}
local askIn, asked = 0, {}
local wasFree, wasCan = nil, false

function D.init(h) host = h end

-- Wear or warm-up: either puts the extension in the car.
function D.active()
  return D.rules.on or D.rules.warm
end

-- The driver's switch has taken off what the server has on. Such laps set no
-- practice times.
function D.offRules()
  return D.rules.on ~= D.server.on or D.rules.warm ~= D.server.warm
end

local function send(veh, code)
  if veh then pcall(function () veh:queueLuaCommand(code) end) end
end

local function rulesCode()
  local r = D.rules
  return string.format('if %s then %s.setRules({wear=%s,rate=%d,grip=%.3f,flat=%s,warm=%s,warmRate=%d,cold=%.3f}) end',
    EXT, EXT, tostring(r.on), r.rate, r.grip / 100, tostring(r.flat), tostring(r.warm), r.warmRate, r.cold / 100)
end

local function unloadCode()
  return string.format('if %s then extensions.unload(%q) end', EXT, EXT)
end

local function car(id)
  local c = D.cars[id]
  if not c then
    c = { wear = {}, heat = {}, wheels = {}, at = -1, quiet = -1 }
    D.cars[id] = c
  end
  return c
end

local function names(list)
  local parts = {}
  for _, n in ipairs(list) do parts[#parts + 1] = string.format('%q', tostring(n)) end
  return '{' .. table.concat(parts, ',') .. '}'
end

-- A tire's grip against new and warm, as the car extension works it out.
local function gripOf(wear, heat)
  local r, g = D.rules, 1
  if r.on then g = 1 - (1 - r.grip / 100) * wear end
  if r.warm then g = g * (r.cold / 100 + (1 - r.cold / 100) * math.min(heat, 1)) end
  return g
end

-- The HUD (the panel's TIRES readout and the Tires (PRM) app): our driven
-- car's tires, front left first. heat: 0 cold, 1 at working heat. pit: the
-- set the next stop changes, all of them with wear off, or nil.
local function push(id)
  local c = id and D.cars[id]
  local r = D.rules
  local pit = host.pitTires and host.pitTires() or nil
  if pit and not r.on then pit = 'all' end
  -- canOff: the driver's switch is live. off: it is set.
  local out = { on = D.active() and c ~= nil, wear = r.on, warm = r.warm, set = host.tireSet(), pit = pit,
    wheels = {}, canOff = wasCan == true, off = D.mine }
  if out.on then
    for _, w in ipairs(c.wheels) do
      local wear, heat = c.wear[w.n] or 0, c.heat[w.n] or 0
      out.wheels[#out.wheels + 1] = { name = w.n, wear = wear, heat = heat, grip = gripOf(wear, heat),
        front = w.f, left = w.l, right = w.r, flat = w.d }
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

-- Our car's rules from the server's and the driver's switch. Both off unloads
-- the extension, which gives the grip back; back on is fresh tires.
local function apply()
  local s, r = D.server, D.rules
  wasFree = host.free()
  local can = D.allow and (s.on or s.warm) and wasFree
  local off = can and D.mine
  local n = { on = s.on and not off, rate = s.rate, grip = s.grip, flat = s.flat, warm = s.warm and not off,
    warmRate = s.warmRate, cold = s.cold }
  local canMoved = can ~= wasCan
  wasCan = can
  local same = true
  for k, val in pairs(n) do same = same and r[k] == val end
  if same then
    if canMoved then D.refresh() end
    return
  end
  local was = D.active()
  for k, val in pairs(n) do r[k] = val end
  local now = D.active()
  for id in pairs(D.cars) do
    local veh = host.byId(id)
    if veh and host.isOwn(id) then send(veh, now and rulesCode() or unloadCode()) end
  end
  if not now then D.cars = {} end
  asked, askIn = {}, 0
  if was ~= now or now then
    local veh = host.ownVehicle()
    push(veh and host.vehicleId(veh))
  end
end

-- From RM_Update. optOut: race control lets drivers switch tires off between
-- events.
function D.sync(t)
  if type(t) ~= 'table' then return end
  D.server = {
    on = t.on == true, rate = pct(t.rate, 10, 1000, 100), grip = pct(t.grip, 50, 99, 85),
    flat = t.flat == true, warm = t.warmup == true, warmRate = pct(t.warmRate, 25, 400, 100), cold = pct(t.coldGrip, 50, 99, 90),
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
  local s = D.server
  D.sync({ on = false, rate = s.rate, grip = s.grip, flat = s.flat, warmup = false, warmRate = s.warmRate,
    coldGrip = s.cold })
end

-- Our driven car carries the extension while either is on. The load is asked
-- for again only when the car has gone quiet: a reload dropped it. An event
-- starting or ending moves the driver's switch in or out of force.
function D.update(dt)
  if host.free() ~= wasFree then apply() end
  if not D.active() then return end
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
  send(veh, string.format('if not %s then extensions.load(%q) else %s end', EXT, EXT, rulesCode()))
end

-- The extension loaded in car `id`: its rules, and the wear and heat it had
-- if the reload happened during a session or practice.
function D.onHello(id)
  id = tonumber(id)
  if not id or not host.isOwn(id) then return end
  local veh = host.byId(id)
  if not veh then return end
  if not D.active() then
    send(veh, unloadCode())
    return
  end
  local c = car(id)
  local code = rulesCode()
  if host.keepWear() and (next(c.wear) ~= nil or next(c.heat) ~= nil) then
    local parts, seen = {}, {}
    for _, t in ipairs({ c.wear, c.heat }) do
      for n in pairs(t) do
        if not seen[n] then
          seen[n] = true
          parts[#parts + 1] = string.format('[%q]={%.4f,%.4f}', n, c.wear[n] or 0, c.heat[n] or 0)
        end
      end
    end
    code = code .. string.format(' if %s then %s.restore({%s}) end', EXT, EXT, table.concat(parts, ','))
  else
    c.wear, c.heat = {}, {}
  end
  c.at = host.now()
  send(veh, code)
end

-- The car's report: { n = wheel, w = wear, h = heat, f = front, l = left,
-- r = right, d = flat }. A car reporting under other rules is put right.
function D.onReport(id, on, list)
  id = tonumber(id)
  if not id or type(list) ~= 'table' or not host.isOwn(id) then return end
  local veh = host.byId(id)
  if (on == true) ~= D.active() then
    send(veh, D.active() and rulesCode() or unloadCode())
    return
  end
  local c = car(id)
  local now = host.now()
  c.at = now
  if now < c.quiet then return end
  local wear, heat, wheels = {}, {}, {}
  for _, w in ipairs(list) do
    if type(w) == 'table' and type(w.n) == 'string' then
      wear[w.n] = math.min(math.max(tonumber(w.w) or 0, 0), 1)
      heat[w.n] = math.max(tonumber(w.h) or 0, 0)
      wheels[#wheels + 1] = { n = w.n, f = w.f == true, l = w.l == true, r = w.r == true, d = w.d == true }
    end
  end
  c.wear, c.heat, c.wheels = wear, heat, wheels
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
    for _, n in ipairs(list) do c.wear[n], c.heat[n] = 0, 0 end
  else
    c.wear, c.heat = {}, {}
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
  if not D.active() or not id or not host.isOwn(id) then return end
  local c = D.cars[id]
  if not c then return end
  c.at, asked[id], askIn = -1, nil, 0
  if not host.keepWear() then D.fit(id, nil) end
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
