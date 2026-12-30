-- PhoenixRM: TRACK LIMITS, client side.
--
-- While the server's rule is on (RM_Update trackLimits) this driver's OWN car
-- carries raceManager_trackLimits, which says when its last tire leaves the
-- paved track and when one is back on it. Time spent off with the speed kept is
-- an offence: the lap is cut and the server told, which rules on it
-- (RM_onTrackLimit in penalties.lua).
--
-- It reads the ground, so it cannot see paved runoff, nor a dirt track's edge.

local D = {}
local host

local EXT = 'raceManager_trackLimits'
local ASK_EVERY   = 1.0   -- seconds between loads, until our car answers
local CHECK_EVERY = 5.0   -- and after: a reload this side never heard of drops it
local SHORT = 0.2         -- seconds off that are no offence
local JOIN  = 0.3         -- back on for less than this is the same time off
local LONG  = 10          -- off for longer, or
local GATES = 2           -- past this many gates: that is the track, not its edge
local SLOW  = 10          -- m/s: slower than this when it left, it is a car recovering

D.rule = { enabled = false, warnings = 3, keep = 65 }

local cars = {}           -- vehId -> true, a car given the extension
local carId, heard, askIn = nil, false, 0
-- The time off under way: { at, speed, gates, back, backSpeed, void, told }.
-- `void` is why it cannot count, '' where there is nothing to say about it.
local out = nil

function D.init(h) host = h end

local function send(id, code)
  local veh = host.byId(id)
  if veh then pcall(function () veh:queueLuaCommand(code) end) end
end

local function speed()
  local veh = host.ownVehicle()
  local ok, v = pcall(function () return veh:getVelocity() end)
  if not ok or not v then return 0 end
  return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
end

local function blocked()
  local ok, why = host.watching()
  if not ok then return why or '' end
end

-- What the time off comes to now. An offence is reported, once. `over`: it has
-- ended, so one that was let off is logged with the reason.
local function judge(over)
  local o, r = out, D.rule
  if o.told then return end
  local seconds = (o.back or host.now()) - o.at
  local kept = 100 * (o.backSpeed or speed()) / math.max(o.speed, 0.1)
  local why = o.void
  if why then   -- cannot count, whatever it was
  elseif seconds < SHORT - 1e-6 then why = string.format('under %.1f s', SHORT)
  elseif r.keep > 0 and o.speed < SLOW then why = string.format('left at under %.0f km/h', SLOW * 3.6)
  elseif kept < r.keep then why = string.format('kept less than %g%%', r.keep) end
  local shown = math.floor(math.min(kept, 999))
  if not why then
    o.told = true
    host.report(math.floor(seconds * 10 + 0.5) / 10, shown)
  elseif over and why ~= '' then
    host.letOff(seconds, o.speed, shown, why)
  end
end

-- Our car, off the track or on it; nil when it does not know yet.
function D.onGround(id, off)
  id = tonumber(id)
  if not id or id ~= carId or not D.rule.enabled then return end
  heard = true
  if off == true then
    if out then
      out.back, out.backSpeed = nil, nil
    else
      out = { at = host.now(), speed = speed(), gates = host.gates(), void = blocked() }
    end
  elseif off == false and out and not out.back then
    out.back, out.backSpeed = host.now(), speed()
  end
end

-- Before the lap this crossing ends is reported: a time off still running
-- belongs to it. Counted once, however long it goes on.
function D.atLine()
  if not out then return end
  judge(out.back ~= nil)
  if out.back then out = nil end
end

local function carry(dt)
  askIn = askIn - dt
  if askIn > 0 then return end
  askIn = ASK_EVERY
  local veh = host.ownVehicle()
  local id = veh and host.vehicleId(veh)
  if not id then return end
  if id ~= carId then carId, heard, out = id, false, nil end
  if heard then askIn = CHECK_EVERY end
  cars[id] = true
  send(id, string.format('if %s then %s.hello() else extensions.load(%q) end', EXT, EXT, EXT))
end

function D.update(dt)
  if not D.rule.enabled then return end
  carry(dt)
  if not out then return end
  local now, gates = host.now(), host.gates() - out.gates
  if not out.void then
    if gates < 0 then out.void = 'the pit lane'   -- it starts the count again
    elseif gates >= GATES then out.void = string.format('%d gates passed', GATES)
    elseif (out.back or now) - out.at > LONG then out.void = string.format('over %d s', LONG)
    else out.void = blocked() end
  end
  if out.back and now - out.back >= JOIN then
    judge(true)
    out = nil
  end
end

-- The rule off, or no server: out of every car that has it.
function D.off()
  D.rule.enabled = false
  for id in pairs(cars) do send(id, string.format('extensions.unload(%q)', EXT)) end
  cars, carId, heard, askIn, out = {}, nil, false, 0, nil
end

-- A server that sends none has no such rule.
function D.sync(t)
  if type(t) ~= 'table' or t.enabled ~= true then
    if D.rule.enabled then D.off() end
    return
  end
  local r = D.rule
  r.enabled = true
  r.warnings = math.max(0, math.floor(tonumber(t.warnings) or r.warnings))
  r.keep = math.min(math.max(tonumber(t.keep) or r.keep, 0), 100)
end

-- A car was reset or spawned, or the driver changed cars. Ours: the ground under
-- it is new, and the extension may be gone. Any: look again at which is ours.
function D.onReset(id)
  askIn = 0
  if id ~= carId then return end
  if out then
    out.void = out.void or 'a reset'
    judge(true)
  end
  heard, out = false, nil
end

function D.forget(id)
  cars[id] = nil
  if id == carId then carId, heard, askIn, out = nil, false, 0, nil end
end

return D
