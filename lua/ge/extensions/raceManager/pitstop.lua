-- PhoenixRM: THE PIT STOP, the client half.
--
-- The stalls, the stop itself, what it services and how long that takes, the
-- driver's plan, and no refuel on reset. The rules, the times and who has which
-- stall are the server's (RM_Update's pitStopRule).
--
-- `pit` is the extension's state table: the renderer, the lights and the panel
-- read it too. Only its functions are here.

local D = {}

-- What the panel and the car call, by name: raceManager.lua copies it onto the
-- extension.
local M = {}
D.panel = M

-- Assigned by init. isBystander and now are getters: the host reassigns both.
local TUNE, pit, track, session, practice, ghost
local gateDims, headingRot, sampledVehicle, ownVehicle, vehicleId
local inMultiplayer, sessionRunning, isBystander, now
local setLocalVehicleFrozen, noteSelfTeleport, pushNotice, pushRouteState, lightsMoment

-- No refuel on reset (further down): its functions, and the fuel being kept.
local refuel = {}
D.refuel = refuel

-- Is this car standing IN the stall? A box on the stall's own axes, not a
-- crossing: clipping a stall at speed must not trigger a stop.
function D.inside(wp, pos)
  local _, h, d = gateDims(wp)
  local w, len = D.dims(wp)
  local dx, dy, dz = pos.x - wp.x, pos.y - wp.y, pos.z - wp.z
  local fx, fy = wp.hx or 0, wp.hy or 1
  local lat = dx * fy - dy * fx          -- across the stall
  local fwd = dx * fx + dy * fy          -- along it
  return math.abs(lat) <= w * 0.5
     and math.abs(fwd) <= len * 0.5
     and dz <= h and dz >= -d
end

-- A stall's clamped footprint (its own fields, never a gate width). The
-- renderer reads this too, so what is drawn is what is tested.
function D.dims(wp)
  local w = tonumber(wp.width) or TUNE.PIT_BOX_WIDTH
  local l = tonumber(wp.length) or TUNE.PIT_BOX_LENGTH
  if w < TUNE.PIT_BOX_MIN_W then w = TUNE.PIT_BOX_MIN_W elseif w > TUNE.PIT_BOX_MAX_W then w = TUNE.PIT_BOX_MAX_W end
  if l < TUNE.PIT_BOX_MIN_L then l = TUNE.PIT_BOX_MIN_L elseif l > TUNE.PIT_BOX_MAX_L then l = TUNE.PIT_BOX_MAX_L end
  return w, l
end

-- A new stall takes the size of the one it follows, like a gate does; the
-- first takes the default. Overwrites the checkpoint width editorAdd gave it.
function D.sizeFrom(place, prev)
  place.width, place.length = D.dims(prev or {})
end

-- Ghosted for the stop: a frozen car in a stall cannot get out of the way.
-- Gated on the SERVER's reset-ghost switch so every client agrees (a ghost only
-- to its own driver is worse than none); broadcast for the stop's length.
function D.setGhost(on)
  if on then
    if pit.ghostVeh then return end
    if not ghost.rules.onReset then return end   -- server has ghosting off
    -- The server ignores a ghost outside a session: it would be ours alone.
    if not sessionRunning() then return end
    local veh = ownVehicle()
    local vehId = veh and vehicleId(veh) or nil
    if not vehId then return end
    pit.ghostVeh = vehId
    -- reasonRig: a trailer on the hitch is part of the car.
    ghost.reasonRig(vehId, 'pit', true, veh)
    -- Only broadcast if no RESET ghost is running: they share one ghost per
    -- player on the server, and a 5 s pit ghost would cut a 15 s one short.
    pit.ghostSent = inMultiplayer() and ghost.own.vehId == nil
    -- The hold so far, and the most fuel can add if it is not timed yet.
    local hold = pit.left + (pit.fuelAsked and ((pit.fuelWanted and pit.times.fuel + pit.times.fuelTank or 0)
      + pit.times.repair + math.max(pit.times.tireSet, pit.times.tires * 4)) or 0)
    if pit.ghostSent then
      TriggerServerEvent('RM_GhostStart', jsonEncode({ duration = hold }))
    end
    log('I', 'raceManager', string.format('Pit ghost on for vehicle %s (%.1fs)%s',
      tostring(vehId), hold,
      pit.ghostSent and '' or ' (local only: a reset ghost already owns the broadcast)'))
  else
    local vehId = pit.ghostVeh
    if not vehId then return end
    pit.ghostVeh = nil
    ghost.reasonRig(vehId, 'pit', false)
    -- Only end what we started.
    if pit.ghostSent and inMultiplayer() and ghost.own.vehId == nil then
      TriggerServerEvent('RM_GhostEnd', '')
    end
    pit.ghostSent = false
  end
end

function D.release(reason)
  if not pit.active then return end
  pit.active   = false
  pit.left     = 0
  pit.settleLeft = 0
  -- Served only by a stop held to the end; any other release serves nothing.
  local served, black = pit.serving, pit.black
  pit.serving, pit.black = 0, nil
  pit.stall, pit.wrong = nil, 0
  -- The tanks once more, however the stop ended: a reset late under load would
  -- otherwise leave the starting fuel. Then the read is stale.
  if pit.reset then D.fuelSend() end
  pit.reset, pit.fuelWanted, pit.fuelSec, pit.fuelTarget, pit.fuelAsked = false, false, 0, nil, false
  pit.fuelTo = nil
  pit.repairBy, pit.tiresBy, pit.tireSet, pit.tireLabel, pit.tireNames, pit.tireExtra = nil, nil, nil, nil, nil, 0
  pit.tireWhole, pit.flatsLeft = false, 0
  pit.tanks, pit.fuelDue = nil, 0
  -- The stop may have refuelled: the next read is the fuel the car has.
  refuel.afterStop()
  if (served > 0 or black) and reason == 'complete' and inMultiplayer() and sessionRunning() then
    TriggerServerEvent('RM_PenaltyServed', jsonEncode({ seconds = served, black = black ~= nil or nil }))
    if black then pit.blackSentAt = now() end
  end
  pit.cooldown = TUNE.PIT_COOLDOWN
  -- It may not stop in this box again until it has driven out of it.
  pit.mustLeave = true
  D.setGhost(false)
  setLocalVehicleFrozen(false)
  pushRouteState()
  log('I', 'raceManager', 'Pit stop ended (' .. tostring(reason or 'complete') .. ')')
end

-- Stalls work in a session and in practice. Practice is local: no ghost, no report.
-- Not in auto practice: everyone is in it, and a car parked in a stall between
-- sessions is not making a stop.
function D.live()
  if session.spectatorLock then return false end
  -- A bystander parking in a stall is not making a stop: no hold, no repair.
  if isBystander() and sessionRunning() then return false end
  return sessionRunning() or (practice.on and not practice.auto)
end

-- Penalty seconds a stop starting now serves: our row's, in a race, while the
-- rule is on and the window has not closed.
function D.owed()
  local cs, cr = session.cpSkip, session.cpRow
  if practice.on or session.sessionKind ~= 'race' or not sessionRunning() then return 0 end
  if cr.missed then return 0 end
  if cs.enabled and cs.pitMode ~= 'off' then return cr.pen or 0 end
  -- Only the reset penalty's seconds (the server's penalties.pitServable).
  if session.resetRule.mode == 'off' then return 0 end
  return math.min(cr.pen or 0, cr.resetOwed or 0)
end

-- A black flag's seconds a stop starting now serves, or nil. Served whatever
-- the pit rule, in a race only.
function D.blackOwed()
  if practice.on or session.sessionKind ~= 'race' or not sessionRunning() then return nil end
  return session.black and session.black.sec or nil
end

-- Seconds a stop in stall `i` adds for being another driver's: only for a
-- driver with a stall of their own on this layout, only in a race or
-- qualifying. Our own stall, and a stall nobody in the field has, are free.
function D.wrongExtra(i)
  local st = session.stalls
  if practice.on or not sessionRunning() or not (st.wrongSec > 0) then return 0 end
  local mine = st.mine
  if not mine or not track.pitRoute[mine] then return 0 end
  if i == mine or not st.owned[i] then return 0 end
  return st.wrongSec
end

-- The assigned stalls, from RM_Update: the rule's seconds, the team codes
-- when the list comes, our own stall, and who has each. A stall's owners are
-- the drivers in the field with it, spectators left out. Owners and labels
-- are rebuilt only when an assignment, a number or a name moves: a league
-- without stalls pays one field read per row.
function D.syncStalls(data, myId)
  local st = session.stalls
  if type(data.pitStopRule) == 'table' then
    local r, t = data.pitStopRule, pit.times
    st.wrongSec = tonumber(r.wrongStall) or 0
    -- A server without services leaves the shipped times.
    t.repair = tonumber(r.repair) or t.repair
    t.tires = tonumber(r.tires) or t.tires
    t.fuel = tonumber(r.fuel) or t.fuel
    t.fuelTank = tonumber(r.fuelTank) or t.fuelTank
    t.tireSet = tonumber(r.tireSet) or t.tireSet
    -- A server without the limit fills every tank.
    local limit = tonumber(r.fuelLimit)
    if limit and limit == limit then pit.fuelLimit = math.max(limit, 0) end
    -- What a driver may pit for. A server without the switches allows all.
    local a = pit.allow
    if r.allowFuel ~= nil then a.fuel = r.allowFuel == true end
    if r.allowTires ~= nil then a.tires = r.allowTires == true end
    if r.allowRepair ~= nil then a.repair = r.allowRepair == true end
    if r.tireChange == 'set' or r.tireChange == 'pair' or r.tireChange == 'single' then a.change = r.tireChange end
    if r.lockPlan ~= nil then a.lock = r.lockPlan == true end
    local sig = string.format('%s%s%s%s%s', tostring(a.fuel), tostring(a.tires), tostring(a.repair), a.change,
      tostring(a.lock))
    if sig ~= a.sig then
      a.sig = sig
      pushRouteState()
      pit.wear.refresh()
    end
  end
  if type(data.teams) == 'table' then
    local m = {}
    for _, t in pairs(data.teams) do
      if type(t) == 'table' and tonumber(t.id) and type(t.short) == 'string' then m[tonumber(t.id)] = t.short end
    end
    st.teamShort, st.sig = m, nil
  end
  if type(data.drivers) ~= 'table' then return end
  local mine, parts = nil, nil
  for _, d in ipairs(data.drivers) do
    local n = tonumber(d.pitStall)
    if n then
      if myId and tonumber(d.id) == myId then mine = n end
      if not d.spectating and not d.unlisted then
        parts = parts or {}
        parts[#parts + 1] = string.format('%d:%s:%s:%s:%s', n, tostring(d.id), tostring(d.number or ''),
          tostring(d.alias or d.name or ''), tostring(d.team or ''))
      end
    end
  end
  local sig = (parts and table.concat(parts, '|') or '') .. '/' .. tostring(mine)
  st.mine = mine
  if sig == st.sig then return end
  st.sig = sig
  local owners = {}
  for _, d in ipairs(data.drivers) do
    local n = tonumber(d.pitStall)
    if n and not d.spectating and not d.unlisted then
      owners[n] = owners[n] or {}
      owners[n][#owners[n] + 1] = d
    end
  end
  st.owned, st.label = {}, {}
  for n, list in pairs(owners) do
    st.owned[n] = true
    -- Plain ASCII, as every other label drawn in the world.
    local who
    if n == mine then
      who = nil
    else
      -- Teammates sharing it: the team's code. Otherwise numbers, or names.
      local team = list[1].team
      for _, d in ipairs(list) do if d.team ~= team then team = nil end end
      local code = #list > 1 and team ~= nil and st.teamShort[tonumber(team)] or nil
      if code then
        who = code
      else
        local names = {}
        for k, d in ipairs(list) do
          if k > 3 then names[#names + 1] = '+' .. (#list - 3); break end
          local num = type(d.number) == 'string' and d.number ~= '' and ('#' .. d.number) or nil
          names[#names + 1] = num or tostring(d.alias or d.name or '?'):sub(1, 14)
        end
        who = table.concat(names, ' ')
      end
    end
    st.label[n] = who and ('PIT ' .. n .. ': ' .. who) or ('PIT ' .. n .. ' (YOURS)')
  end
end

-- What the stop is holding for, as the driver is told it.
function D.stopText()
  local svc = {}
  if pit.repairBy then
    svc[#svc + 1] = string.format('REPAIR %gs%s', pit.times.repair, pit.repairBy == 'damaged' and ' (DAMAGED)' or '')
  end
  if pit.tiresBy then svc[#svc + 1] = D.tireText() end
  if pit.fuelSec > 0 then
    svc[#svc + 1] = string.format('FUEL %.1fs', pit.fuelSec)
      .. (pit.fuelTo and string.format(' (TO %gL)', pit.fuelTo)
        or pit.fuelPct < 100 and string.format(' (TO %d%%)', pit.fuelPct) or '')
  end
  if #svc == 0 then
    svc[1] = not pit.fuelWanted and 'NO SERVICE' or pit.fuelAsked and 'FUEL'
      or pit.fuelTo and string.format('FUEL LIMIT %gL', pit.fuelTo)
      or pit.fuelPct < 100 and string.format('NO FUEL NEEDED (TO %d%%)', pit.fuelPct) or 'TANK FULL'
  end
  local t = 'PIT STOP: ' .. table.concat(svc, ' + ')
  if pit.wrong > 0 then
    t = t .. string.format(' + NOT YOUR STALL %gs (yours is PIT %d)', pit.wrong, session.stalls.mine or 0)
  end
  if pit.serving > 0 then t = t .. string.format(' + PENALTY %.1fs', pit.serving) end
  if pit.black then t = t .. string.format(' + BLACK FLAG %ds', pit.black) end
  return t
end

-- The pit stop: hold, repair in place, hand back. Never a respawn anchor.
function D.update(dt)
  if pit.cooldown > 0 then pit.cooldown = pit.cooldown - dt end

  -- A stop cannot outlive its session or its practice.
  if pit.active and not D.live() then
    D.release('session or practice ended')
    return
  end

  if pit.active then
    pit.left = pit.left - dt
    -- The hold is only a clock; the service happened on entry. recoverInPlace
    -- reloads the vehicle VM, which drops the freeze and the ghost, so both are
    -- re-asserted until the car settles rather than once at a guessed moment.
    if pit.settleLeft > 0 then
      pit.settleLeft = pit.settleLeft - dt
      local veh = ownVehicle()
      if veh then
        setLocalVehicleFrozen(true, 'pit')
        if pit.ghostVeh then ghost.apply(pit.ghostVeh, veh, true, TUNE.GHOST_ALPHA) end
        -- And the echo window: the reload's reset hook can land several frames
        -- later under load and must not be charged as a driver reset.
        local ok, p2 = pcall(function () return veh:getPosition() end)
        if ok and p2 then noteSelfTeleport(p2.x, p2.y, p2.z) end
      end
      -- And the tanks, for whenever the reset lands.
      pit.fuelDue = pit.fuelDue - dt
      if pit.fuelDue <= 0 then
        pit.fuelDue = TUNE.PIT_FUEL_EVERY / 2
        D.fuelSend()
      end
    end
    if pit.left <= 0 then
      local served, black = pit.serving, pit.black
      D.release('complete')
      if black then
        pushNotice('pit', 'BLACK FLAG SERVED - GO!')
        lightsMoment('blackServed')
      else
        lightsMoment('pitGo')
        pushNotice('pit', served > 0 and string.format('PENALTY SERVED (%.1fs) - GO!', served) or 'GO!')
      end
    end
    return
  end

  if pit.promptLeft > 0 then pit.promptLeft = pit.promptLeft - dt end

  if #track.pitRoute == 0 then return end
  if not D.live() or session.gridFrozen then return end
  local veh, pos = sampledVehicle()
  if not veh or not pos then return end
  D.fuelPoll(veh, dt)

  -- Which stall, worked out before the cooldown so driving out re-arms it.
  local inStall = nil
  for i, wp in ipairs(track.pitRoute) do
    if D.inside(wp, pos) then inStall = i; break end
  end
  if not inStall then
    pit.mustLeave = false
    return
  end
  if pit.mustLeave or pit.cooldown > 0 then return end

  -- The car must be STOPPED in the stall: a driver performs a stop. Running
  -- through costs the lap and nothing else.
  local ok, speed = pcall(function ()
    local v = veh:getVelocity()
    return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
  end)
  if not ok or not speed then return end

  if speed > TUNE.PIT_STOP_SPEED then
    -- In the box and still rolling: prompt, throttled.
    if pit.promptLeft <= 0 then
      pit.promptLeft = TUNE.PIT_PROMPT_EVERY
      pushNotice('pit', 'PIT STALL: come to a stop inside the box')
    end
    return
  end
  pit.active   = true
  -- Penalty seconds go ON TOP of the service hold, so serving costs exactly
  -- what keeping them would.
  pit.serving  = D.owed()
  pit.black    = D.blackOwed()
  pit.stall    = inStall
  pit.wrong    = D.wrongExtra(inStall)
  -- What this stop services: the plan as it stands as the car stops.
  pit.vehId    = vehicleId(veh)
  local plan   = D.effective(pit.plan)
  local read   = pit.tanks
  if read and (read.veh ~= pit.vehId or now() - read.at > TUNE.PIT_FUEL_STALE) then read = nil end
  pit.fuelWanted = plan.fuel == true
  pit.fuelPct  = plan.fuelTo
  pit.repairBy = plan.repair == true and 'chosen' or nil
  pit.tiresBy  = plan.tires == true and 'chosen' or nil
  -- With wear on, tires are changed where the car stands, unless a flat needs
  -- the reset (nothing else fixes one). Wear off, or the car's wheels not yet
  -- reported, a tire stop is the reset. Flats come from the read only.
  pit.tireSet  = pit.tiresBy and pit.wear.rules.on and pit.wear.setNames(pit.vehId, plan.tireSet) or nil
  pit.tireLabel = pit.tireSet and plan.tireSet ~= 'all' and D.SET_TEXT[plan.tireSet] or nil
  -- All of them at once: a whole set, on its own time.
  pit.tireWhole = pit.tiresBy ~= nil and (not pit.wear.rules.on or plan.tireSet == 'all')
  -- Where race control has repairs off nothing resets the car: a flat stays.
  pit.reset    = pit.allow.repair and (plan.repair == true
    or (pit.tiresBy ~= nil and (pit.tireSet == nil or (read ~= nil and read.flats > 0))))
  pit.fuelSec, pit.fuelTarget, pit.fuelTo = 0, nil, nil
  pit.fuelAsked = read == nil and (pit.fuelWanted or pit.reset)
  if read then
    D.fuelPlan(read.list)
    D.fixes(read)
  end
  D.tireWork(read)
  local hold   = pit.hold
  hold.extra   = pit.wrong + pit.serving + (pit.black or 0)
  hold.min     = pit.reset and TUNE.PIT_SETTLE_SEC or TUNE.PIT_MIN_SEC
  hold.total   = D.holdTotal()
  pit.left     = hold.total
  pit.stops    = pit.stops + 1
  pit.promptLeft = 0
  pit.settleLeft = pit.reset and TUNE.PIT_SETTLE_SEC or 0
  pit.fuelDue  = 0
  -- No fresh read: asked for now (filled where it stands if nothing resets
  -- and the fill is to full: short of it, the read's answer sends the fill).
  -- Under a reset it may land after it, so only a fill is put back.
  if pit.fuelAsked then
    pcall(veh.queueLuaCommand, veh, string.format(D.READ,
      (pit.fuelWanted and not pit.reset and pit.fuelLimit <= 0 and pit.fuelPct >= 100) and 'true' or 'false'))
  elseif pit.fuelWanted and not pit.reset then
    D.fuelSend()
  end
  -- SERVICE THE CAR, ONCE, ON ENTRY: straighten it on the stall, repair, freeze,
  -- ghost. Straight BEFORE repaired, because recoverInPlace repairs where the car
  -- is; cars arrive sideways. Noted as our own teleport first, or the reset hook
  -- charges an allowance. No reset (repair or tires), no straightening:
  -- setPositionRotation is a reset too, and would repair the car.
  local stallWp = pit.reset and track.pitRoute[inStall] or nil
  if stallWp then
    local wp = stallWp
    -- The car's own height: it is already on the stall's surface.
    local okPlace = pcall(function ()
      noteSelfTeleport(wp.x, wp.y, pos.z)
      local r = headingRot(wp.hx or 0, wp.hy or 1)
      veh:setPositionRotation(wp.x, wp.y, pos.z, r.x, r.y, r.z, r.w)
    end)
    if not okPlace then
      log('W', 'raceManager', 'Pit stall: could not straighten the car, leaving it as it landed')
    end
  end
  -- The reset reports as a vehicle reset; noteSelfTeleport above covers it.
  if pit.reset then
    pcall(function () veh:queueLuaCommand('recovery.recoverInPlace()') end)
  end
  setLocalVehicleFrozen(true, 'pit')
  D.setGhost(true)
  pushNotice('pit', D.stopText())
  pushRouteState()
  log('I', 'raceManager', string.format(
    'Pit stop %d started in stall %d (%s; repair %s, tires %s, %.1fs fuel%s)%s%s%s', pit.stops, inStall,
    D.planText(plan), tostring(pit.repairBy or 'no'), tostring(pit.tiresBy or 'no'), pit.fuelSec,
    pit.fuelAsked and ', car not read yet' or '',
    pit.wrong > 0 and string.format(', not our stall (+%gs)', pit.wrong) or '',
    pit.serving > 0 and string.format(', serving %.1fs', pit.serving) or '',
    pit.black and string.format(', black flag %ds', pit.black) or ''))
  if inMultiplayer() and sessionRunning() then
    TriggerServerEvent('RM_PitStop', jsonEncode({ stall = inStall, serving = pit.serving,
      black = pit.black, wrong = pit.wrong > 0 and pit.wrong or nil,
      repair = pit.repairBy ~= nil or nil, tires = pit.tiresBy and math.max(#(pit.tireNames or {}), 1) or nil,
      fuel = pit.fuelWanted or nil }))
  end
end

-- ---------------------------------------------------------------------------
-- PIT SERVICES: what a stop does, and how long it takes
-- ---------------------------------------------------------------------------
-- Repair is BeamNG's reset: the whole car back to new, flats and all (nothing
-- else fixes a flat), and the tanks back to the car's STARTING fuel. So the
-- stop charges for what the reset fixes: a reset on a damaged car pays the
-- repair, a reset with a flat pays a tire for each. Tires are charged per tire.
-- With wear off a tire stop is the reset too; with wear on (tires.lua) tires
-- are changed in place unless a flat needs the reset. Fuel is done in place;
-- a reset without fuel puts back the fuel the car came in with, with fuel
-- full. `rm` names in what runs in the vehicle VM: scope_test reads it as code.

-- Read the car: every fuel tank and battery as { name, ratio, capacity, liters }
-- (capacity in J; liters a fuel tank's capacity, the game's own unit, 0 for a
-- battery), the
-- damage figure with flats taken out (each adds 1000 to it), the flat tires
-- (a slow puncture counted) by count and by wheel, and every wheel with a
-- tire. Fill the tanks when %s is true.
D.READ = [=[
pcall(function ()
  local rmFill, rmOut, rmDmg, rmFlats, rmFlatN, rmTires = %s, {}, 0, 0, {}, {}
  pcall(function ()
    rmDmg = beamstate.damage or 0
    for _, rmW in pairs(wheels.wheels or {}) do
      local rmName = string.format('%%q', tostring(rmW.name))
      if rmW.treadNodes and next(rmW.treadNodes) ~= nil then rmTires[#rmTires + 1] = rmName end
      if rmW.isTireDeflated then
        rmFlats, rmDmg = rmFlats + 1, rmDmg - 1000
        rmFlatN[#rmFlatN + 1] = rmName
      elseif rmW.isPunctured then
        rmFlats = rmFlats + 1
        rmFlatN[#rmFlatN + 1] = rmName
      end
    end
  end)
  for rmKey, rmS in pairs(energyStorage.getStorages() or {}) do
    if (rmS.type == 'fuelTank' or rmS.type == 'electricBattery') and (rmS.energyCapacity or 0) > 0 then
      rmOut[#rmOut + 1] = string.format('{%%q,%%.6f,%%.1f,%%.3f}', tostring(rmS.name or rmKey),
        (rmS.storedEnergy or 0) / rmS.energyCapacity, rmS.energyCapacity,
        rmS.type == 'fuelTank' and tonumber(rmS.capacity) or 0)
      if rmFill and rmS.setRemainingRatio then rmS:setRemainingRatio(1) end
    end
  end
  obj:queueGameEngineLua(string.format('raceManager.onPitRead(%%d,{%%s},%%.1f,%%d,{%%s},{%%s})', obj:getID(),
    table.concat(rmOut, ','), math.max(rmDmg, 0), rmFlats, table.concat(rmFlatN, ','), table.concat(rmTires, ',')))
end)
]=]
-- Put each named tank at a share of full: %s is { [name] = ratio }.
D.FUEL_SET = [=[
pcall(function ()
  local rmT = %s
  for rmKey, rmS in pairs(energyStorage.getStorages() or {}) do
    local rmR = rmT[rmS.name or rmKey]
    if rmR and rmS.setRemainingRatio then rmS:setRemainingRatio(rmR) end
  end
end)
]=]

-- A tire set as the driver is told it, the order a key steps through them,
-- and what each of race control's tire choices allows ('single': all).
D.SET_TEXT = { all = 'ALL', front = 'FRONTS', rear = 'REARS', left = 'LEFTS', right = 'RIGHTS',
  fl = 'FRONT LEFT', fr = 'FRONT RIGHT', rl = 'REAR LEFT', rr = 'REAR RIGHT' }
D.SET_ORDER = { 'all', 'front', 'rear', 'left', 'right', 'fl', 'fr', 'rl', 'rr' }
D.SETS = { set = { all = true }, pair = { all = true, front = true, rear = true, left = true, right = true } }

function D.setAllowed(set)
  if not D.SET_TEXT[set] then return false end
  local only = D.SETS[pit.allow.change]
  return not only or only[set] == true
end

-- Tires with wear off are the reset, so they need repairs allowed too.
function D.tiresPossible()
  return pit.allow.tires and ((pit.wear and pit.wear.rules.on) or pit.allow.repair)
end

-- The plan as race control allows it: a service it has off is not done, and
-- a tire set finer than it allows is all of them. Locked, every allowed
-- service, all four tires, a full tank, whatever the driver picked.
D.FULL = { fuel = true, repair = true, tires = true, tireSet = 'all', fuelTo = 100 }
-- How full a driver may have the fuel leave the car, and a key's order.
D.FUEL_STEPS = { 100, 75, 50, 25 }
function D.effective(plan)
  local a = pit.allow
  if a.lock then plan = D.FULL end
  return { fuel = plan.fuel == true and a.fuel, repair = plan.repair == true and a.repair,
    tires = plan.tires == true and D.tiresPossible(),
    tireSet = D.setAllowed(plan.tireSet) and plan.tireSet or 'all', fuelTo = plan.fuelTo }
end

-- 'FUEL (TO 50%) + TIRES (FRONTS) + REPAIR', any part of it, or 'NO SERVICE'. The set
-- is shown with wear on only: without it a stop changes every tire.
function D.planText(plan)
  local t = {}
  if plan.fuel then t[#t + 1] = plan.fuelTo < 100 and string.format('FUEL (TO %d%%)', plan.fuelTo) or 'FUEL' end
  if plan.tires then
    local set = pit.wear.rules.on and plan.tireSet ~= 'all' and D.SET_TEXT[plan.tireSet]
    t[#t + 1] = set and ('TIRES (' .. set .. ')') or 'TIRES'
  end
  if plan.repair then t[#t + 1] = 'REPAIR' end
  return #t > 0 and table.concat(t, ' + ') or 'NO SERVICE'
end

-- The car, read every PIT_FUEL_EVERY while stalls are live and no stop runs.
function D.fuelPoll(veh, dt)
  pit.fuelDue = pit.fuelDue - dt
  if pit.fuelDue > 0 then return end
  pit.fuelDue = TUNE.PIT_FUEL_EVERY
  pcall(veh.queueLuaCommand, veh, string.format(D.READ, 'false'))
end

-- What the reset fixes besides what was chosen, from a read: the repair for a
-- damaged car, the tires for a flat. Only under a reset.
function D.fixes(read)
  if not pit.reset then return end
  if not pit.repairBy and (tonumber(read.damage) or 0) >= TUNE.PIT_DAMAGE_J then pit.repairBy = 'damaged' end
  if not pit.tiresBy and (tonumber(read.flats) or 0) > 0 then pit.tiresBy = 'flat' end
end

-- The tires this stop changes and charges: the chosen set (every tire with
-- wear off), and under a reset each flat, which the reset fixes. Without the
-- reset a flat in the set stays flat, and is neither changed nor charged.
-- Fitted fresh (and cold) with wear or warm-up on. Again when a late read
-- lands: until then a stop with wear off does not know the car's tires.
function D.tireWork(read)
  pit.tireNames, pit.tireExtra, pit.flatsLeft = nil, 0, 0
  if not pit.tiresBy then return end
  local flat = {}
  for _, n in ipairs(read and read.flatNames or {}) do flat[n] = true end
  local out, seen, extra, left = {}, {}, 0, 0
  if pit.tiresBy == 'chosen' then
    for _, n in ipairs(pit.tireSet or (read and read.tires) or {}) do
      if not seen[n] then
        seen[n] = true
        if flat[n] and not pit.reset then left = left + 1 else out[#out + 1] = n end
      end
    end
  end
  if pit.reset and read then
    for _, n in ipairs(read.flatNames or {}) do
      if not seen[n] then seen[n], out[#out + 1], extra = true, n, extra + 1 end
    end
  end
  pit.tireNames, pit.tireExtra, pit.flatsLeft = out, pit.tiresBy == 'chosen' and extra or 0, left
  if #out > 0 then pit.wear.fit(pit.vehId, out) end
end

-- A whole set is its own time; anything less, and the flats, a tire each.
function D.tireSeconds()
  local n = #(pit.tireNames or {})
  if pit.tiresBy == 'chosen' and pit.tireWhole and (pit.flatsLeft or 0) == 0 then
    return pit.times.tireSet + pit.times.tires * (pit.tireExtra or 0)
  end
  return pit.times.tires * n
end

-- 'TIRES 6s (ALL 4)', 'TIRES 3s (FRONTS + 1 FLAT)', 'TIRES 1.5s (1 FLAT)',
-- 'TIRES 1.5s (FRONTS, 1 FLAT LEFT: NO REPAIRS)'.
function D.tireText()
  local n, extra, left = #(pit.tireNames or {}), pit.tireExtra or 0, pit.flatsLeft or 0
  local what
  if pit.tiresBy == 'flat' then
    what = string.format('%d FLAT%s', n, n == 1 and '' or 'S')
  else
    what = pit.tireLabel or (n - extra + left > 0 and string.format('ALL %d', n - extra + left) or 'ALL')
    if extra > 0 then what = what .. string.format(' + %d FLAT%s', extra, extra == 1 and '' or 'S') end
    if left > 0 then what = what .. string.format(', %d FLAT LEFT: NO REPAIRS', left) end
  end
  return string.format('TIRES %gs (%s)', D.tireSeconds(), what)
end

-- The hold: the services charged, fuel, penalties and wrong stall, never
-- under the shortest stop.
function D.holdTotal()
  local h = pit.hold
  return math.max((pit.repairBy and pit.times.repair or 0) + (pit.tiresBy and D.tireSeconds() or 0)
    + pit.fuelSec + h.extra, h.min)
end

-- This stop's fuel from a read of the tanks: the seconds it costs (fuel wanted
-- and more than PIT_FUEL_MIN of a tank to put in) and what each tank is put
-- at after it. Not wanted, each keeps what it had; nothing is sent unless the
-- reset would change it. The fuel tanks together are filled to the driver's
-- percent of what they hold or to race control's limit in liters, the lower,
-- each by the same share of its room, and a car already over it keeps what it
-- has. A battery charges to the percent alone: the limit is liters. `late`: the
-- read may have landed after the reset, so it is the starting fuel rather than
-- the car's: only a fill goes back, and short of full the fill is to the target
-- itself, the starting fuel being no measure of what the car came in with.
function D.fuelPlan(list, late)
  local tanks, cap, liters, litersCap = {}, 0, 0, 0
  for _, s in ipairs(list) do
    local name, r, c, l = nil, nil, nil, nil
    if type(s) == 'table' then name, r, c, l = s[1], tonumber(s[2]), tonumber(s[3]), tonumber(s[4]) end
    if type(name) == 'string' and r and c and c > 0 then
      r = math.min(math.max(r, 0), 1)
      l = l and l > 0 and l or nil
      tanks[#tanks + 1] = { name = name, r = r, c = c, l = l }
      cap = cap + c
      if l then liters, litersCap = liters + r * l, litersCap + l end
    end
  end
  -- scale: what each fuel tank keeps of its read; share: of its room filled.
  local limit, want, scale, share = pit.fuelLimit or 0, pit.fuelPct / 100, 1, 1
  if litersCap > 0 then
    local goal = litersCap * want
    if limit > 0 and limit < goal then goal, pit.fuelTo = limit, limit end
    if late and pit.fuelWanted and liters > goal then scale = goal / liters end
    local have = liters * scale
    local room = litersCap - have
    share = room > 0 and math.max(goal - have, 0) / room or 0
  end
  local added, keep = 0, {}
  for _, t in ipairs(tanks) do
    local to = t.l and t.r * scale or t.r
    if pit.fuelWanted then to = t.l and to + (1 - to) * share or late and want or math.max(t.r, want) end
    added = added + math.max(to - t.r, 0) * t.c
    keep[t.name] = to
  end
  local add = cap > 0 and added / cap or 0
  if pit.fuelWanted and add >= TUNE.PIT_FUEL_MIN then
    pit.fuelSec = math.floor((pit.times.fuel + pit.times.fuelTank * add) * 10 + 0.5) / 10
  end
  pit.fuelTarget = next(keep) ~= nil and (pit.fuelWanted or (pit.reset and not late)) and keep or nil
end

-- The tanks at this stop's target, on our car.
function D.fuelSend()
  local t = pit.fuelTarget
  if not t then return end
  local veh = ownVehicle()
  if not veh or vehicleId(veh) ~= pit.vehId then return end
  local parts = {}
  for name, r in pairs(t) do parts[#parts + 1] = string.format('[%q]=%.6f', name, r) end
  pcall(veh.queueLuaCommand, veh, string.format(D.FUEL_SET, '{' .. table.concat(parts, ',') .. '}'))
end

-- The car's answer to READ. Between stops it is the read a stop starts from.
-- During one, only the read the stop asked for counts: a poll landing now may
-- have read the car after the reset.
function M.onPitRead(vehId, list, damage, flats, flatNames, tireNames)
  vehId = tonumber(vehId)
  if type(list) ~= 'table' or not vehId then return end
  local read = { veh = vehId, list = list, damage = tonumber(damage) or 0, flats = tonumber(flats) or 0,
    flatNames = type(flatNames) == 'table' and flatNames or {},
    tires = type(tireNames) == 'table' and tireNames or {}, at = now() }
  if not pit.active then
    pit.tanks = read
    refuel.onRead(read)
    return
  end
  if not pit.fuelAsked or vehId ~= pit.vehId then return end
  pit.fuelAsked = false
  -- Read after the reset, it is the starting fuel, no damage and no flats:
  -- only a fill goes back (fuelPlan's `late`), and nothing more is charged.
  D.fuelPlan(list, pit.reset)
  D.fixes(read)
  D.tireWork(read)
  local hold = pit.hold
  local total = D.holdTotal()
  pit.left, hold.total = pit.left + total - hold.total, total
  if pit.reset or pit.fuelWanted then D.fuelSend() end
  pushNotice('pit', D.stopText())
  pushRouteState()
end

-- Our car reset: during a stop, the reset is the service, and it refilled the
-- tanks to the starting fuel.
function D.onReset()
  if pit.active and pit.reset then D.fuelSend() end
end

-- ---------------------------------------------------------------------------
-- NO REFUEL ON RESET (the server's resetRefuel off)
-- ---------------------------------------------------------------------------
-- BeamNG's reset puts the tanks back to the car's starting fuel, so with the
-- rule off a reset (either reset mode, and one refused past the allowance,
-- which still reset the car) would be a free refill. The car's tanks are read
-- every PIT_FUEL_EVERY during a session (D.READ, answered on M.onPitRead),
-- and after a reset of ours the last read goes back in, sent for REFUEL_HOLD
-- seconds for whenever the reset lands. Reads in that window may be of the
-- refilled car and are not kept. Outside the pits fuel only goes down, so a
-- read REFUEL_JUMP above the last one is a refill the hook missed (a read that
-- landed after the reset), and the last read goes back in as well. A pit stop
-- does its own fuel: nothing here runs during one, and the read after it is
-- the new level.

function refuel.on()
  return session.resetRefuel == false and (sessionRunning() or session.phase == 'countdown')
    and not session.spectatorLock and not isBystander()
end

function refuel.send()
  local rf = refuel
  local t = rf.target
  if not t then return end
  local veh = ownVehicle()
  if not veh or vehicleId(veh) ~= t.veh then return end
  local parts = {}
  for name, r in pairs(t.ratios) do parts[#parts + 1] = string.format('[%q]=%.6f', name, r) end
  if #parts == 0 then return end
  pcall(veh.queueLuaCommand, veh, string.format(D.FUEL_SET, '{' .. table.concat(parts, ',') .. '}'))
end

-- Put `read` back in the car, now and for REFUEL_HOLD seconds.
function refuel.restore(read, why)
  local rf = refuel
  rf.target, rf.left, rf.every = read, TUNE.REFUEL_HOLD, TUNE.PIT_FUEL_EVERY / 2
  rf.quietUntil = now() + TUNE.REFUEL_HOLD + TUNE.PIT_FUEL_EVERY
  rf.send()
  log('I', 'raceManager', 'Fuel put back after ' .. tostring(why or 'a reset') .. ' (no refuel on reset)')
end

-- Our car reset. Not during a pit stop: the stop does the fuel.
function refuel.onReset(vehId)
  local rf = refuel
  if not rf.on() or pit.active then return end
  local read = rf.read
  if not read or read.veh ~= vehId then return end
  rf.restore(read, 'a reset')
end

-- A read of our car's tanks (M.onPitRead, outside a stop).
function refuel.onRead(read)
  local rf = refuel
  if not rf.on() or rf.left > 0 or now() < rf.quietUntil then return end
  local ratios = {}
  for _, s in ipairs(read.list or {}) do
    local name, r = nil, nil
    if type(s) == 'table' then name, r = s[1], tonumber(s[2]) end
    if type(name) == 'string' and r then ratios[name] = math.min(math.max(r, 0), 1) end
  end
  local old = rf.read
  if old and old.veh == read.veh then
    for name, r in pairs(ratios) do
      local was = old.ratios[name]
      if was and r > was + TUNE.REFUEL_JUMP then
        rf.restore(old, 'a refill outside the pits')
        return
      end
    end
  end
  rf.read = { veh = read.veh, ratios = ratios, at = now() }
end

-- A placement that reset the car and may not refuel it (drag refuel off), in
-- or out of a session: `read` (an M.onPitRead) goes back in, and the restore
-- window runs even though the rule above is off.
function refuel.keep(read)
  local rf = refuel
  local ratios = {}
  for _, s in ipairs(read.list or {}) do
    if type(s) == 'table' and type(s[1]) == 'string' and tonumber(s[2]) then
      ratios[s[1]] = math.min(math.max(tonumber(s[2]), 0), 1)
    end
  end
  if next(ratios) == nil then return end
  rf.force = TUNE.REFUEL_HOLD + TUNE.PIT_FUEL_EVERY
  rf.restore({ veh = read.veh, ratios = ratios, at = now() }, 'a drag placement')
end

-- A pit stop ended: whatever it put in is the car's fuel from here.
function refuel.afterStop()
  local rf = refuel
  rf.read, rf.target, rf.left = nil, nil, 0
  rf.quietUntil = now() + TUNE.PIT_FUEL_EVERY * 2
end

-- Per frame: the restore window, else a read every PIT_FUEL_EVERY (none
-- needed while the pit stalls read the car already).
function refuel.update(dt)
  local rf = refuel
  -- refuel.keep's window, which the session rule does not gate.
  local forced = (rf.force or 0) > 0
  if forced then rf.force = rf.force - dt end
  if (not rf.on() and not forced) or pit.active then
    rf.target, rf.left = nil, 0
    if not rf.on() then rf.read = nil end
    return
  end
  if rf.left > 0 then
    rf.left = rf.left - dt
    rf.every = rf.every - dt
    if rf.every <= 0 then
      rf.every = TUNE.PIT_FUEL_EVERY / 2
      rf.send()
    end
    if rf.left <= 0 then rf.target = nil end
    return
  end
  if not rf.on() then return end
  rf.pollIn = rf.pollIn - dt
  if rf.pollIn > 0 then return end
  rf.pollIn = TUNE.PIT_FUEL_EVERY
  if pit.tanks and now() - pit.tanks.at < TUNE.PIT_FUEL_EVERY then return end
  local veh = ownVehicle()
  if veh then pcall(veh.queueLuaCommand, veh, string.format(D.READ, 'false')) end
end

-- Race control has locked the strategy: the driver is told what every stop
-- does instead.
function D.locked()
  if not pit.allow.lock then return false end
  pushNotice('pit', 'PIT: STRATEGY LOCKED', { sub = 'race control sets every stop: '
    .. D.planText(D.effective(pit.plan)) })
  return true
end

-- The driver's plan: `name` 'fuel', 'tires' or 'repair', on, off, or flipped
-- (nil). From the racer app and the keybinds.
function M.setPitService(name, on)
  if name ~= 'fuel' and name ~= 'repair' and name ~= 'tires' then return end
  if D.locked() then return end
  if on == nil then on = not pit.plan[name] end
  local allowed = name == 'tires' and D.tiresPossible() or (name ~= 'tires' and pit.allow[name])
  if on and not allowed then
    pushNotice('pit', 'PIT: ' .. name:upper() .. ' NOT ALLOWED', { sub = (name == 'tires' and pit.allow.tires)
      and 'without tire wear new tires are a repair, and repairs are off' or 'race control has it off' })
    return
  end
  pit.plan[name] = on and true or false
  pushNotice('pit', 'PIT PLAN: ' .. D.planText(D.effective(pit.plan)),
    pit.active and { sub = 'from your next stop' } or nil)
  pushRouteState()
  if name == 'tires' then pit.wear.refresh() end
end

-- How full a stop's fuel leaves the car: a percent from D.FUEL_STEPS, or the
-- next one (nil). Picking one puts fuel in the plan.
function M.setPitFuelTo(pct)
  if D.locked() then return end
  local to
  for i, step in ipairs(D.FUEL_STEPS) do
    if step == pct then to = step; break end
    if step == pit.plan.fuelTo then to = D.FUEL_STEPS[i % #D.FUEL_STEPS + 1] end
  end
  if pit.allow.fuel then pit.plan.fuelTo = to end
  M.setPitService('fuel', true)
end

-- The tires a stop changes with wear on: a set from D.SET_ORDER, or the
-- next one race control allows (nil). Picking a set puts tires in the plan.
function M.setPitTireSet(set)
  if D.locked() then return end
  if not D.setAllowed(set) then
    local order = {}
    for _, s in ipairs(D.SET_ORDER) do
      if D.setAllowed(s) then order[#order + 1] = s end
    end
    local cur = pit.plan.tireSet
    set = order[1]
    for i, s in ipairs(order) do
      if s == cur then set = order[i % #order + 1]; break end
    end
  end
  pit.plan.tireSet = set
  M.setPitService('tires', true)
  pit.wear.refresh()
end

function D.init(h)
  TUNE, pit, track, session = h.TUNE, h.pit, h.track, h.session
  practice, ghost = h.practice, h.ghost
  gateDims, headingRot, sampledVehicle = h.gateDims, h.headingRot, h.sampledVehicle
  ownVehicle, vehicleId = h.ownVehicle, h.vehicleId
  inMultiplayer, sessionRunning = h.inMultiplayer, h.sessionRunning
  isBystander, now = h.isBystander, h.now
  setLocalVehicleFrozen, noteSelfTeleport = h.setLocalVehicleFrozen, h.noteSelfTeleport
  pushNotice, pushRouteState, lightsMoment = h.pushNotice, h.pushRouteState, h.lightsMoment
  -- Fresh at every init: a module outlives a reload of the extension.
  refuel.read, refuel.target, refuel.force = nil, nil, nil
  refuel.left, refuel.every, refuel.pollIn, refuel.quietUntil = 0, 0, 0, -1
end

return D
