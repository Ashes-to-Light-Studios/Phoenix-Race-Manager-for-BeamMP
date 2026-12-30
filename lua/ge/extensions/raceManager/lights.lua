-- PhoenixRM: THE LIGHTS, client side. One light for the Lights app, decided here
-- and pushed on RaceManagerLights only when it changes, so the app adds nothing to
-- the digest. The lift meter and the countdowns (a pit stop's, the derby's) are
-- pushed faster, up to ten times a second, and only when what they show moved.
--
-- The SOUNDS play from here, so a driver hears them with the app off the screen.

local D = { soundOn = true }
-- KEPT, OFF: a beep on GET READY, which drivers went on.
D.READY_BEEP = false
local host

-- What was last pushed, the countdown number showing (3..1), and the drag
-- tree's payload while it is lit.
local lightShown = 'off'
-- Whether the field was held under it (fieldHeld).
local heldShown = false
local countdownNum = nil
local treeLit = nil

-- The game's own race beeps, as BeamJoy plays them.
local SOUND = {
  beep = 'event:UI_Countdown1',
  go   = 'event:UI_CountdownGo',
  stop = 'event:>UI>Main>Cancel',
}

-- Seconds a moment holds before the app falls back to the standing light. The
-- app keeps the time, so nothing here runs on a clock.
local HOLD = {
  go = 3, green = 4, white = 4, checkered = 6, blue = 4, pitGo = 2,
  liftServed = 2, blackServed = 3, dsq = 6, demolished = 6, limits = 5,
}

-- THE LIFT METER. The serve window arrives three times a second (cpRow.window)
-- and is counted down here between, paused when the server pauses it. `k*` is
-- what the app last got, so a frame that changes nothing pushes nothing.
local METER_EVERY = 0.1
local meter = {
  win = nil, age = 0, due = 0, was = false,
  kLeft = -1, kWin = -1, kSt = nil, kMore = -1,
}
-- The black flag last pushed: a second one moves the lap without a new light.
local blackShown = { sec = nil, by = nil }
-- The cars to let by last pushed: another one moves the names, not the light.
local letByShown = nil
-- The countdown over the lamps: which one was on, and what the app last got.
local stop = { was = nil, due = 0, k = -1 }

-- The standing lights a race is HELD under. Leaving one for plain racing is the
-- green flag, whichever way it happened: pace lap, restart, red lifted.
local HELD = {
  pace = true, ready = true, readyRestart = true, restart = true, caution = true,
  cautionBack = true, yellow = true, red = true, slow = true, letby = true,
}
-- SLOW DOWN as last pushed, so the frame check is one comparison. And the lap
-- cut, the same.
local slowWas = false
local cutWas = false
-- TRACK LIMITS: our own row's tallies as last seen. nil until the first, so a
-- reload mid-race does not flash an old one.
local limitSeen = { hits = nil, warn = 0, warned = false }

function D.init(h)
  host = h
end

local function play(which)
  if not D.soundOn then return end
  local audio = Engine and Engine.Audio
  if audio and audio.playOnce then pcall(audio.playOnce, 'AudioGui', SOUND[which]) end
end

local function running()
  local p = host.session.phase
  return p == 'racing' or p == 'qualifying'
end

-- The standing light. ORDER IS PRIORITY: red stops everything, a countdown
-- beats the flags, and GET READY beats the caution or pace lap it is ending.
-- GET READY is two lights, one per yellow it ends, so the app can keep that
-- yellow's lamps and change only the words: nothing moves before the green.
-- `under`: what SLOW DOWN is covering.
local function standing(under)
  local s = host.session
  if treeLit then return 'tree' end
  if running() and s.raceFlag == 'red' then return 'red' end
  if countdownNum then return 'count' .. countdownNum end
  if not running() then
    if s.phase == 'grid' or s.phase == 'countdown' then return 'grid' end
    if host.cutLap() then return 'cutLap' end   -- practice
    return 'off'
  end
  -- Over the caution speed, before any instruction about position.
  if s.slow.over and not under then return 'slow' end
  if s.greenReady and s.pacing then return 'ready' end
  if s.greenReady and s.restartPending then return 'readyRestart' end
  -- Passed under the caution: said until the place is given back.
  if s.letBy() then return 'letby' end
  if s.restartPending then return 'restart' end
  -- Official is not locked: a car still on its way back is racing.
  if s.slow.racingBack() then return 'cautionBack' end
  if s.caution then return 'caution' end
  if s.pacing then return 'pace' end
  -- A hazard yellow too: every light about the whole field outranks this
  -- driver's own penalties. The HUD line still counts a lift down under it.
  if s.raceFlag == 'yellow' then return 'yellow' end
  if s.lift.active then return 'lift' end
  if s.black and not s.spectatorLock then return 'black' end
  -- Until the line: this lap sets no time.
  if host.cutLap() then return 'cutLap' end
  return 'off'
end

-- What a driver races under once a held light goes: nothing, or a penalty of
-- their own. Leaving a held light for any of them is the green flag.
local RACING = { off = true, lift = true, black = true, cutLap = true }

-- SLOW DOWN FOR THE PIT LANE HOLDS THIS CAR, NOT THE FIELD: slowing to that
-- speed is no green, and a green can fall while it is up. The caution's own
-- counts as the caution.
local function fieldHeld(light)
  if light == 'slow' and host.session.slow.kind == 'pit' then light = standing(true) end
  return HELD[light] == true
end

local function windowLeft()
  if not meter.win then return nil end
  local w = meter.win - meter.age
  return w > 0 and w or 0
end

-- What the meter shows, noted as shown.
local function liftData()
  local s = host.session
  local L = s.lift
  local left, win, st, owed = math.max(L.left or 0, 0), windowLeft(), L.state(), L.owed()
  meter.kLeft = math.floor(left * 10 + 0.5)
  meter.kWin  = win and math.ceil(win) or -1
  meter.kSt, meter.kMore = st, owed
  return { left = left, full = s.cpSkip.liftSec, win = win, more = math.max(owed - 1, 0), st = st }
end

local function blackData()
  local b = host.session.black
  blackShown.sec, blackShown.by = b.sec, b.by
  return { sec = b.sec, by = b.by }
end

-- What a time off the track cost: a warning, the penalty, or the lap's time.
local function limitData()
  local s = host.session
  if s.phase == 'qualifying' then return { lap = s.join.boardLap() } end
  if s.phase ~= 'racing' then return {} end
  if limitSeen.warned then return { warn = limitSeen.warn, of = s.limits.rule.warnings } end
  local kind = s.cpSkip.type
  return { sec = kind ~= 'lift' and s.cpSkip.penaltySec or nil, lift = kind ~= 'time' or nil }
end

-- A COUNTDOWN GOES OVER THE STANDING LIGHT, not among them: a pit stop, or the
-- derby's two (out of the arena first, as on the panel). The clock is what its
-- driver needs, a caution included. lightShown goes on underneath, so the green
-- still sounds. Which one, and its seconds left.
local function clock()
  local d = host.derby
  if (d.oobLeft or 0) > 0 then return 'derbyOut', d.oobLeft end
  if (d.demoLeft or 0) > 0 then return 'derbyStop', d.demoLeft end
  if host.pit.active then return 'pit', math.max(host.pit.left or 0, 0) end
end

-- A red, the start's countdown and the drag tree stay on top.
local function clockShown()
  return lightShown ~= 'red' and lightShown ~= 'tree' and not countdownNum
end

local function push(moment)
  local on, left = clock()
  stop.was = on
  if not clockShown() then on = nil end
  if on then stop.k = math.ceil(left * 10) end
  letByShown = lightShown == 'letby' and host.session.letBy() or nil
  local limits = moment == 'limits' and limitData() or nil
  guihooks.trigger('RaceManagerLights', {
    light = on or lightShown, tree = treeLit, moment = moment,
    -- A lift owed has a meter to show: the flag is not up for long over it.
    hold = moment and (limits and limits.lift and 2 or HOLD[moment]) or nil,
    limits = limits,
    lift = lightShown == 'lift' and liftData() or nil,
    black = lightShown == 'black' and blackData() or nil,
    -- The limit in the driver's units, for the SLOW DOWN caption.
    slow = lightShown == 'slow' and host.session.slow.short or nil,
    -- `extra`: how many seconds of the stop are a penalty or a wrong stall.
    pit = on == 'pit' and { left = left, extra = host.pit.hold.extra or 0 } or nil,
    warn = on and on ~= 'pit' and { left = left } or nil,
    letby = letByShown,
  })
end

-- Work the light out again and push it if it moved. A moment always pushes.
local function settle(moment)
  local light = standing()
  local was, wasHeld = lightShown, heldShown
  heldShown = fieldHeld(light)
  local green = wasHeld and not heldShown and (RACING[light] or light == 'slow')
    and running() and not moment
  if light == was and not moment and not green then return end
  lightShown = light
  if green then
    moment = 'green'
    play('go')
  elseif light ~= was then
    if (light == 'ready' or light == 'readyRestart') and D.READY_BEEP then
      play('beep')
    elseif light == 'red' then
      play('stop')
    end
  end
  push(moment)
end

-- After every state broadcast. A black flag stacked on one already out keeps
-- the light and moves the lap, so it is pushed too.
function D.lightsSync()
  local s = host.session
  meter.win, meter.age = s.cpRow.window, 0
  -- Track limits in a race, once the server has ruled. Qualifying and practice
  -- have no ruling: the client says those (session.limits).
  local seen, row = limitSeen, s.cpRow
  local ruled = seen.hits ~= nil and row.limitHits > seen.hits and s.phase == 'racing'
  seen.warned = row.limitWarn > seen.warn
  seen.hits, seen.warn = row.limitHits, row.limitWarn
  if ruled and not s.spectatorLock then
    settle('limits')
    return
  end
  local b = s.black
  if lightShown == 'black' and b and standing() == 'black'
     and (b.sec ~= blackShown.sec or b.by ~= blackShown.by) then
    push()
    return
  end
  if lightShown == 'letby' and standing() == 'letby' and s.letBy() ~= letByShown then
    push()
    return
  end
  settle()
end

-- Every frame: a few comparisons unless a lift or a countdown is on.
function D.lightsUpdate(dt)
  local s = host.session
  local active = s.lift.active
  if active ~= meter.was then
    meter.was = active
    settle()
  end
  if s.slow.over ~= slowWas then
    slowWas = s.slow.over
    settle()
  end
  if s.lapCut ~= cutWas then
    cutWas = s.lapCut
    settle()
  end
  local on, left = clock()
  if on ~= stop.was then
    stop.due = 0
    push()
  elseif on then
    stop.due = stop.due - dt
    if stop.due <= 0 and clockShown() and math.ceil(left * 10) ~= stop.k then
      stop.due = METER_EVERY
      push()
    end
  end
  if lightShown ~= 'lift' then return end
  if not (s.caution or s.cautionPending or s.pacing or s.raceFlag == 'red') then
    meter.age = meter.age + dt
  end
  meter.due = meter.due - dt
  if meter.due > 0 then return end
  local L = s.lift
  local w = windowLeft()
  if math.floor(math.max(L.left or 0, 0) * 10 + 0.5) == meter.kLeft
     and (w and math.ceil(w) or -1) == meter.kWin
     and L.state() == meter.kSt and L.owed() == meter.kMore then
    return
  end
  meter.due = METER_EVERY
  push()
end

-- 3, 2, 1, then 0 for GO, or -1 for a countdown called off. `derby` is set
-- for the derby's countdown, which the race's pace-lap rule has nothing to do with.
function D.lightsCountdown(n, derby)
  n = tonumber(n)
  if n and n > 0 then
    countdownNum = math.floor(n)
    play('beep')
    settle()
    return
  end
  countdownNum = nil
  if n == 0 then
    -- A START BEHIND THE PACE CAR IS NOT A GREEN. The lights go out and the
    -- pace lap's yellow follows on the next broadcast; green here would tell
    -- the field to race the formation lap.
    if not derby and host.pacedStart() then
      play('beep')
      settle()
    else
      play('go')
      settle('go')
    end
    return
  end
  settle()
end

-- This driver's own flags: 'white', 'checkered', 'blue', and the penalty
-- moments: 'liftServed', 'blackServed', 'dsq', and a derby's 'demolished'. And
-- 'pitGo', released from a stop, and 'limits', off the track.
function D.lightsMoment(kind)
  if HOLD[kind] then settle(kind) end
end

-- The drag tree, as drag.lua pushes it to the panel. The bulbs move inside one
-- standing light, so every change is pushed rather than only a new light.
function D.lightsTree(t)
  local stage = type(t) == 'table' and t.stage or 'off'
  local was = treeLit and treeLit.stage or 'off'
  treeLit = (stage ~= 'off') and t or nil
  if stage ~= was then
    if stage == 'amber1' or stage == 'amber2' or stage == 'amber3' then
      play('beep')
    elseif stage == 'green' then
      play('go')
    end
  end
  lightShown = standing()
  heldShown = fieldHeld(lightShown)
  push()
end

-- The app asking for the light it missed (it loaded, or the UI reloaded).
-- Without the moment: one that is already over must not replay.
function D.lightsResend()
  push()
end

function D.lightsSetSound(on)
  D.soundOn = on ~= false
end

return D
