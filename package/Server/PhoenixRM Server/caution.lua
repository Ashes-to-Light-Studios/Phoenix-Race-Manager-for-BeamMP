-- PhoenixRM: THE CAUTION: the frozen order, what a car owes under it, and the
-- restart.
--
-- A server without physics can only score a caution, not enforce it. Called, it
-- freezes the order (at each car's next crossing, or at once: cautionMode), and
-- every pass after that is noted, not counted. Its state is on `race` and on the
-- records, not here: the board, the results file and review.lua all read it.
--
-- NOTHING GLOBAL AT FILE SCOPE: the RM_* handlers come from init().

local M = {}

-- main.lua's, from init().
local race, players, progress, CFG, penalties
local adminPayload, broadcastState, displayName, isQualiSession, onTrack, paceLeader
local raceClassification, raceDistance, raceOrderLess, requireAuth, sessionRunning

-- ---------------------------------------------------------------------------
-- In and out of a caution
-- ---------------------------------------------------------------------------
-- Nothing carries a caution, or what race control did in it, into a new session.
function M.clear()
  race.caution      = false
  race.cautionPending = false
  race.restartPending = false
  race.cautionLucky = nil
  race.cautionLap   = nil
  race.cautionLaps  = 0
  race.cautionSeq   = 0
  race.cautionCount = 0
  race.cautionLapsTotal = 0
  race.extraLaps, race.extraCaution = 0, 0
  race.extraGwc, race.gwcTried, race.gwcSaidOut = 0, 0, nil
  race.restartLap, race.cautionCalledOn = nil, nil
  race.cautionRulesUsed = {}
  race.cautionPasses    = {}
  race.cautionPits      = {}
  race.stewardLog       = {}
  race.lapCredits       = {}
  M.thaw()
end

-- Release a frozen caution order.
function M.thaw()
  for _, rec in pairs(players) do
    rec.cautionPos, rec.cautionDown = nil, nil
    -- Laps credited under this caution, and laps awarded and not yet taken
    -- (M.checkTail): the caution's, like its order. Still owed here (the
    -- session ended under the caution), they were never credited, and the
    -- results file says so; the green settles them before it thaws.
    rec.cautionCredited = nil
    if rec.lapsOwedNote then rec.lapsOwedNote.forfeit = true end
    rec.lapsOwed, rec.lapsOwedWhy, rec.lapsOwedNote = nil, nil, nil
    rec.tailSeen, rec.tailBehind = nil, nil
    -- A reset's trip to the tail (penalties.resetToTail), placed or still due.
    rec.resetTail, rec.resetTailDue, rec.cautionTail = nil, nil, nil
    -- And a stop under it not rejoined yet (M.pitted).
    rec.pitRejoin, rec.pitFrom, rec.pitNote = nil, nil, nil
    -- The pass watch belongs to the caution too (M.checkPasses).
    rec.ucSeen, rec.ucPass, rec.ucPassed = nil, nil, nil
    -- And the safety car's pack (M.packWatch).
    rec.inPack = nil
  end
end

-- ---------------------------------------------------------------------------
-- The frozen order
-- ---------------------------------------------------------------------------
-- Who leads under caution: the top of the FROZEN board among cars still
-- circulating, the car the restart waits on.
function M.leader()
  local best = nil
  for _, rec in pairs(players) do
    if onTrack(rec) then
      if not best or raceOrderLess(rec, best) then best = rec end
    end
  end
  return best
end

-- AWARD `laps` to one locked car: the TAIL of its new lap group on the board at
-- once (cautionSeq only grows, so the last stamp is the back), and the laps
-- OWED until it is there on the road (M.checkTail). NOT credited here: a
-- lapped car is wherever it was on the road, often right behind the leader or
-- just ahead of it, and laps it never drove put it THERE by race distance. The
-- board held the frozen order over that until the green, then thawed to the
-- road and the car jumped up the order, to the lead once. Owed, its lap counter
-- stays its own until it has dropped back to where it restarts. `note` is its
-- entry in the results file's record of the caution.
function M.awardLaps(rec, laps, reason, note)
  race.cautionSeq  = race.cautionSeq + 1
  rec.cautionPos   = race.cautionSeq
  rec.cautionDown  = rec.cautionDown - laps
  rec.lapsOwed     = (rec.lapsOwed or 0) + laps
  rec.lapsOwedWhy  = reason
  rec.lapsOwedNote = note
  rec.tailSeen, rec.tailBehind = nil, nil
  -- Dropping to the tail after a reset too: the owed laps' watch covers it.
  rec.resetTail = nil
end

-- CREDIT `laps` to one car, once it is at the tail: its lap counter. The client
-- is told the lap it now owns (RM_LapCredit): RM_onProgress drops telemetry
-- whose lap disagrees with the server's. Its checkpoint telemetry is KEPT: the
-- car has not moved, and with the laps added it is the race distance of the
-- place it took. Cleared, it read as a car at the line, and the next owed car
-- behind it was out of position until its next report.
--
-- A car credited INSIDE ITS OWN CROSSING is still inside RM_onLap. That
-- crossing advances its lap from the credited one and tells the client then
-- (race.crossing): told here, the client would own a lap one short of the
-- server's, and every report after it would be dropped. Credits run off the
-- push now, not the crossing, so this is a guard rather than the common path.
function M.creditLaps(rec, laps, reason)
  if race.lapsMoved then race.lapsMoved(rec, laps) end
  rec.currentLap      = (rec.currentLap or 0) + laps
  rec.cautionCredited = (rec.cautionCredited or 0) + laps
  local crossing = race.crossing
  if crossing and crossing.rec == rec then
    crossing.laps, crossing.reason = crossing.laps + laps, reason
    return
  end
  MP.TriggerClientEvent(rec.id, 'RM_LapCredit', Util.JsonEncode({
    lap = rec.currentLap, laps = laps, reason = reason,
  }))
end

-- The results file's record of one caution's credits.
function M.noteCredits(rule, cars)
  race.lapCredits[#race.lapCredits + 1] = {
    caution = race.cautionCount, rule = rule, cars = cars,
  }
end

-- THE FREE PASS: the highest-placed car a lap or more down (not the furthest
-- back, which would always be the same slowest car) is awarded one lap and the
-- TAIL of the lead lap. The lap is owed until the car is there (M.checkTail).
local function awardLuckyDog(why)
  if not race.luckyDog or race.cautionLucky or not race.caution then return nil end
  local order = raceClassification()
  for _, rec in ipairs(order) do
    if onTrack(rec) and (rec.cautionDown or 0) >= 1 then
      local car = { name = displayName(rec), laps = 1 }
      M.awardLaps(rec, 1, 'luckydog', car)
      race.cautionLucky = rec.id
      M.noteCredits('free pass', { car })
      MP.SendChatMessage(-1, string.format(
        '[PhoenixRM] FREE PASS: %s gets their lap back and restarts at the tail '
        .. 'of the lead lap. It counts once they are there: behind every lead-lap car.',
        displayName(rec)))
      print(string.format('[PhoenixRM] Lucky dog: %s awarded a lap, owed until at the tail (%s)',
        rec.name, why or 'field locked'))
      return rec
    end
  end
  return nil
end

-- LAPS BACK: EVERY car a lap or more down is awarded ALL its laps back and
-- restarts at the tail of the lead lap. The lapped cars keep the order they
-- locked in among themselves (one down ahead of two down, then first back
-- first). The laps are owed until each car is there (M.checkTail).
--
-- No once-per-caution latch, unlike the free pass: an awarded car is on the
-- lead lap on the board (cautionDown 0), so running this again only picks up a
-- car that locked since, which is every lapped car, as the rule says.
function M.awardLapsBack(why)
  if not race.lapsBack or not race.caution then return nil end
  local given = {}
  for _, rec in ipairs(raceClassification()) do
    if onTrack(rec) and (rec.cautionDown or 0) >= 1 then
      given[#given + 1] = rec
    end
  end
  if #given == 0 then return nil end
  local cars, said = {}, {}
  for _, rec in ipairs(given) do
    local laps = rec.cautionDown
    local car = { name = displayName(rec), laps = laps }
    M.awardLaps(rec, laps, 'lapsback', car)
    cars[#cars + 1] = car
    said[#said + 1] = string.format('%s (+%d)', displayName(rec), laps)
    print(string.format('[PhoenixRM] Laps back: %s awarded +%d lap%s, owed until at the tail (%s)',
      rec.name, laps, laps == 1 and '' or 's', why or 'field locked'))
  end
  M.noteCredits('laps back', cars)
  MP.SendChatMessage(-1, string.format(
    '[PhoenixRM] LAPS BACK: every lapped car gets its laps back and restarts at '
    .. 'the tail of the lead lap: %s. They count once each car is there: behind '
    .. 'every lead-lap car.', table.concat(said, ', ')))
  return given
end

-- WHERE OWED LAPS ARE TAKEN: behind every car ahead of it on the frozen board,
-- on the road, counting the laps owed. Held there a second, CONFIRM (reports
-- are a third of a second apart, and two cars side by side swap places in them)
-- and the laps are credited: its race distance is then the place the board
-- gives it, so the green changes nothing. Until then `tailBehind` names the car
-- it must drop behind, the lowest on the board of those it is still not behind,
-- for its own HUD and the board's OUT OF POSITION.
--
-- Cars owing laps themselves are not counted: their road place is not their
-- board place yet. Lapped cars left a lap down (the free pass) are behind on
-- the board, so not counted either: a lead-lap car is ahead of them anyway.
--
-- `final` is the green, with no more waiting: behind them now, the laps are
-- credited, with no margin; still not, they are NOT. The car is then scored
-- where its own laps put it, the only place the board can be right about it.
function M.checkTail(final)
  if not race.caution then return end
  local MARGIN, CONFIRM = final and 0 or 2.0, 1.0
  for _, rec in pairs(players) do
    if (rec.lapsOwed or rec.resetTail) and onTrack(rec) then
      local block = nil
      for _, other in pairs(players) do
        -- Nor a car in the pits: its place is the road's once it rejoins.
        -- Nor one dropping back after a reset: it is no guide either.
        if other ~= rec and onTrack(other) and other.cautionPos and not other.lapsOwed
            and not other.resetTail and not other.pitRejoin and raceOrderLess(other, rec) then
          local ahead = M.aheadOnRoad(other, rec, MARGIN, rec.lapsOwed)
          -- Unknown (a distance not reported yet) holds the watch where it
          -- was; at the green, a car already seen in place keeps it.
          if ahead == false or (ahead == nil and not (final and rec.tailSeen)) then
            if not block or raceOrderLess(block, other) then block = other end
          end
        end
      end
      if block then
        rec.tailSeen   = nil
        rec.tailBehind = displayName(block)
      else
        rec.tailBehind = nil
        rec.tailSeen = rec.tailSeen or race.time
        if final or race.time - rec.tailSeen >= CONFIRM then
          if rec.lapsOwed then M.takeOwedLaps(rec) else penalties.resetAtTail(rec) end
        end
      end
      if final and rec.lapsOwed then M.forfeitOwedLaps(rec) end
      if final and rec.resetTail then penalties.resetTailMissed(rec) end
    end
  end
end

-- PITTED UNDER CAUTION: being in the pits while the order is frozen gives the
-- car's place up, and it RESTARTS WHERE IT REJOINS THE FIELD: behind every car
-- of its lap that went by while it was in there, ahead of those that had not
-- reached it, as a car coming out of the pits does under any caution. Without
-- this the frozen board kept the car in its place, every car that drove by it
-- in the pits was reported as passing under caution and told to give the place
-- back, and it rejoined where it had stopped.
--
-- IN THE PITS is from the pit entry gate to the pit exit gate, a drive through
-- included: rec.pitLane, off the car's own progress reports, true or false on a
-- layout with both gates (M.checkPitLane). With no such gates, or a client
-- too old to say, it is nil: from a stop in a stall to the next gate cleared.
--
-- Until it rejoins it is out of the pass watch, both ways: a car
-- going by a car in the pits passes nobody. Passes on it still owed are not
-- owed any more; its own are moot. It REJOINS as it leaves the pits, or a gate
-- later when who went by cannot be told yet (M.pitPlaceKnown), or at the
-- green if that comes first. A car
-- still racing back to the line (its place not locked) has nothing to give up:
-- its place locks where it crosses.
function M.pitted(rec)
  if not race.caution or not rec.cautionPos or race.sessionKind ~= 'race' then return end
  -- Two stalls on one visit is one stop.
  if rec.pitRejoin then return end
  rec.pitRejoin = true
  -- Sent to the tail after a reset: a stop does not undo that. Placed where it
  -- rejoined, a car out of the pits ahead of the field would be ahead of it.
  if rec.cautionTail then rec.resetTail, rec.resetTailDue = nil, true end
  rec.pitFrom   = { laps = progress.lapsDone(rec), cp = rec.cpCleared or 0, lane = rec.pitLane == true }
  -- `drove`: no stop in a stall on this visit yet. RM_onPitStop takes it off.
  rec.pitNote   = { caution = race.cautionCount, lap = race.boardLap(rec), name = displayName(rec),
    drove = (rec.pitLane == true and not rec.pitStopped) or nil }
  if #race.cautionPits < 200 then race.cautionPits[#race.cautionPits + 1] = rec.pitNote end
  rec.ucSeen, rec.ucPass, rec.ucPassed = nil, nil, nil
  for _, other in pairs(players) do
    if other.ucSeen then other.ucSeen[rec.id] = nil end
  end
  for _, p in ipairs(race.cautionPasses) do
    if not p.restored and (p.passedId == rec.id or p.passerId == rec.id) then
      p.restored, p.pitted = true, true
      local passer = players[p.passerId]
      if passer and passer.ucPass then passer.ucPass[p.passedId] = nil end
      if p.passedId == rec.id and passer then
        MP.SendChatMessage(passer.id, string.format('[PhoenixRM] No need to give the place '
          .. 'back to %s: they pitted.', displayName(rec)))
      end
    end
  end
  MP.SendChatMessage(rec.id, rec.resetTailDue
    and '[PhoenixRM] PITTED UNDER CAUTION: you reset, so you still restart at the tail of your lap.'
    or  '[PhoenixRM] PITTED UNDER CAUTION: you restart where you rejoin the field, behind '
      .. 'every car that goes by while you are in the pits.')
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s pitted under caution: %s.',
    displayName(rec), rec.resetTailDue and 'still to the tail of their lap' or 'restarts where they rejoin'))
  print(string.format('[PhoenixRM] %s pitted under caution #%d', rec.name, race.cautionCount))
end

-- Cars in the pit lane under a caution, stopped or not, and one that was in
-- there as its place locked.
function M.checkPitLane()
  for _, rec in pairs(players) do
    if rec.pitLane == true and onTrack(rec) then M.pitted(rec) end
  end
end

-- Laps done and laps owed: race distance as it is once the laps are credited.
function M.lapsWith(rec)
  return progress.lapsDone(rec) + (rec.lapsOwed or 0)
end

-- Is `a` further round than `b` by the GATES cleared, and through the last one
-- first where both have cleared the same? The second value: they have, so both
-- are on the one leg. Never by the distance to the next gate: that is a
-- straight line, and on a bend the car behind reads closer.
function M.gateFirst(a, b)
  local la, lb = M.lapsWith(a), M.lapsWith(b)
  if la ~= lb then return la > lb, false end
  local ca, cb = a.cpCleared or 0, b.cpCleared or 0
  if ca ~= cb then return ca > cb, false end
  return M.gateStamp(a) < M.gateStamp(b), true
end

-- Is `other`'s place on the road its place on the board, as a guide to where
-- `rec` rejoins? Not one dropping to the tail for a reset, nor one owed laps,
-- unless `rec` is owed laps too.
function M.pitGuide(other, rec)
  return not other.resetTail and (not other.lapsOwed or rec.lapsOwed ~= nil)
end

-- OUT OF THE PIT LANE: can its place be told? Not while a car behind it on the
-- board shares its leg and came onto it later: that car may have gone by while
-- it was in there, or be behind it still, and the next gate is what says.
-- `low`, by id: the cars a gate or more behind it as it came out. They did not
-- go by in the pits, so one that gets by before the place is set has passed it.
function M.pitPlaceKnown(rec, from)
  local laps, cp = M.lapsWith(rec), rec.cpCleared or 0
  local fresh = from.low == nil
  if fresh then from.low, from.laps, from.cp = {}, laps, cp end
  local known = true
  for _, other in pairs(players) do
    if other ~= rec and onTrack(other) and other.cautionPos and M.pitGuide(other, rec)
        and (other.cautionDown or 0) == (rec.cautionDown or 0) then
      local ahead, leg = M.gateFirst(other, rec)
      if fresh and not ahead and not leg then from.low[other.id] = true end
      -- Out of the lane too, and waiting on the same gate: the first through
      -- it is placed first. One still in the lane is not compared.
      local waiting = other.pitRejoin and other.pitLane == false and other.pitFrom and other.pitFrom.lane
      if leg and not from.low[other.id] and (waiting
          or (not other.pitRejoin and not ahead and other.cautionPos > rec.cautionPos)) then
        known = false
      end
    end
  end
  return known or laps > from.laps or (laps == from.laps and cp > from.cp)
end

-- Back out of the pits: through the pit exit where the car says it is in the
-- pit lane, else a gate cleared since the stop. `final` is the green: every
-- car still in the pits takes its place from the road now. The car furthest
-- round goes first, so two coming out together are placed in that order.
function M.checkPitRejoin(final)
  if not race.caution then return end
  local back = nil
  for _, rec in pairs(players) do
    if rec.pitRejoin and onTrack(rec) then
      back = back or {}
      back[#back + 1] = { rec = rec, laps = M.lapsWith(rec), cp = rec.cpCleared or 0,
        at = M.gateStamp(rec) }
    end
  end
  if not back then return end
  table.sort(back, function (a, b)
    if a.laps ~= b.laps then return a.laps > b.laps end
    if a.cp ~= b.cp then return a.cp > b.cp end
    if a.at ~= b.at then return a.at < b.at end
    return a.rec.id < b.rec.id
  end)
  for _, c in ipairs(back) do
    local rec = c.rec
    local from = rec.pitFrom or { laps = 0, cp = 0 }
    local laps, cp = progress.lapsDone(rec), rec.cpCleared or 0
    local out
    if rec.pitLane == true then
      -- A pit lane may have checkpoints in it, or the line: not out yet.
      from.lane, from.low, out = true, nil, false
    elseif from.lane then
      out = final or M.pitPlaceKnown(rec, from)
    else
      out = laps > from.laps or (laps == from.laps and cp > from.cp)
    end
    if final or out then M.pitRejoinSlot(rec, final) end
  end
end

-- ITS PLACE: directly behind the lowest car on the board, of its own lap, that
-- is ahead of it on the road, or was ahead of it on the board and is not in the
-- pits itself: a pit lane shorter than the track must not gain a place. At the
-- head of its lap if there is none. Cars a lap
-- apart are never compared (the board orders laps first), and cars still in the
-- pits are no guide: their road place is not their board place. Every caution
-- place is numbered again in the new order.
--
-- `final` is the green: from the road alone, distances and all. The board goes
-- back to the road next, so a place kept from before the stop would only be a
-- pass its driver has no time left to give back. A car owed laps keeps its
-- board place even so: M.checkTail settles it.
function M.pitRejoinSlot(rec, final)
  local low = rec.pitFrom and rec.pitFrom.low or {}
  rec.pitRejoin, rec.pitFrom = nil, nil
  local down = rec.cautionDown or 0
  local anchor, first = nil, nil
  local locked = {}
  for _, other in pairs(players) do
    if other ~= rec and other.cautionPos then
      locked[#locked + 1] = other
      if onTrack(other) and (other.cautionDown or 0) == down and not other.pitRejoin then
        if not first or other.cautionPos < first.cautionPos then first = other end
        local before = other.cautionPos < rec.cautionPos
        local guide = M.pitGuide(other, rec)
        local ahead
        if final and not rec.lapsOwed then
          ahead = guide and M.aheadOnRoad(other, rec, 0)
          -- A distance not reported yet: the board has to do.
          if ahead == nil then ahead = before end
        else
          ahead = before or (guide and not low[other.id] and (M.gateFirst(other, rec)))
        end
        if ahead and (not anchor or other.cautionPos > anchor.cautionPos) then anchor = other end
      end
    end
  end
  table.sort(locked, function (a, b) return a.cautionPos < b.cautionPos end)
  local seq, placed = 0, false
  for _, other in ipairs(locked) do
    if not placed and not anchor and other == first then
      seq = seq + 1; rec.cautionPos = seq; placed = true
    end
    seq = seq + 1; other.cautionPos = seq
    if not placed and other == anchor then
      seq = seq + 1; rec.cautionPos = seq; placed = true
    end
  end
  -- Nobody of its lap to rejoin among: its own place stands, last of the rest.
  if not placed then seq = seq + 1; rec.cautionPos = seq end
  race.cautionSeq = math.max(race.cautionSeq, seq)
  -- Watched afresh from its new place.
  rec.ucSeen, rec.ucPass, rec.ucPassed = nil, nil, nil
  for _, other in pairs(players) do
    if other.ucSeen then other.ucSeen[rec.id] = nil end
  end
  local behind = anchor and displayName(anchor) or nil
  if rec.pitNote then rec.pitNote.behind = behind or false end
  rec.pitNote = nil
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s rejoined %s after pitting '
    .. 'under caution.', displayName(rec), behind and ('behind ' .. behind) or 'at the head of their lap'))
  -- Reset before the stop or during it: the tail of its lap, from here, and
  -- not told to hold the place it rejoined in.
  if rec.resetTailDue then penalties.sendToTail(rec) return end
  MP.SendChatMessage(rec.id, behind
    and string.format('[PhoenixRM] REJOINED behind %s: that is your place for the restart. '
      .. 'Hold it until the green.', behind)
    or  '[PhoenixRM] REJOINED at the head of your lap: that is your place for the restart. '
      .. 'Hold it until the green.')
end

-- At the tail: the owed laps are credited.
function M.takeOwedLaps(rec)
  local laps = rec.lapsOwed
  rec.lapsOwed, rec.tailSeen, rec.tailBehind = nil, nil, nil
  M.creditLaps(rec, laps, rec.lapsOwedWhy)
  rec.lapsOwedWhy, rec.lapsOwedNote = nil, nil
  MP.SendChatMessage(rec.id, string.format(
    '[PhoenixRM] IN POSITION: %d lap%s back. You restart P%d at the tail of the '
    .. 'lead lap. Hold it until the green.', laps, laps == 1 and '' or 's', rec.position or 0))
  race.tellRaceControl(string.format(
    '[PhoenixRM] Race control: %s is at the tail, +%d lap%s credited.',
    displayName(rec), laps, laps == 1 and '' or 's'))
end

-- Not at the tail when the green fell: the laps are not credited. On the
-- results file's line too, so a steward reading it sees why (as is a session
-- ended under the caution with laps still owed: M.thaw).
function M.forfeitOwedLaps(rec)
  local laps = rec.lapsOwed
  if rec.lapsOwedNote then rec.lapsOwedNote.forfeit = true end
  rec.lapsOwed, rec.lapsOwedWhy, rec.lapsOwedNote = nil, nil, nil
  rec.tailSeen, rec.tailBehind = nil, nil
  MP.SendChatMessage(rec.id, string.format(
    '[PhoenixRM] GREEN FLAG: you were not at the tail of the lead lap, so your '
    .. '%d lap%s back did not count. You race on from your own laps.',
    laps, laps == 1 and '' or 's'))
  race.tellRaceControl(string.format(
    '[PhoenixRM] Race control: %s was not at the tail at the green: +%d lap%s NOT credited.',
    displayName(rec), laps, laps == 1 and '' or 's'))
end

-- The caution's lap credits, whichever rule is on. Laps back covers the free
-- pass (the first car a lap down is one of every lapped car), so with both on
-- only laps back runs.
local function awardLapCredits(why)
  if race.lapsBack then return M.awardLapsBack(why) end
  return awardLuckyDog(why)
end

-- Lock one driver's caution place at their own crossing, ONCE (the field keeps
-- crossing under yellow). `completed` is the lap just finished. The free pass, or
-- laps back, is awarded when the last car locks, so the board shows it before
-- the green.
function M.lock(rec, completed)
  if not race.caution or rec.cautionPos then return end
  local down = (race.cautionLap or completed) - completed
  if down < 0 then down = 0 end
  race.cautionSeq = race.cautionSeq + 1
  rec.cautionPos  = race.cautionSeq
  rec.cautionDown = down
  -- Reset racing back to the line: its place is the tail of its lap. Any
  -- other car locking now goes ahead of the cars already sent there.
  if rec.resetTailDue then penalties.sendToTail(rec) else penalties.keepTailBehind() end
  for _, other in pairs(players) do
    if onTrack(other) and not other.cautionPos then return end
  end
  awardLapCredits('field locked')
end

-- FROZEN AT THE CALL (cautionMode 'call'): the board as it stands this instant
-- is the order, with no race back. Every car on track locks now, in the live
-- order, and its laps down are counted on the road against the leader
-- (progress.lapsBehind: one more lap on the counter is not a lap down until the
-- leader is past). Only as exact as the last position reports, about a third
-- of a second old, so two cars side by side are ordered as they last reported.
function M.freezeAtCall(who, underRed)
  race.cautionPending = false
  race.caution        = true
  local leader = nil
  for _, rec in ipairs(raceClassification()) do
    if onTrack(rec) then
      leader = leader or rec
      race.cautionSeq = race.cautionSeq + 1
      rec.cautionPos  = race.cautionSeq
      rec.cautionDown = progress.lapsBehind(leader, rec)
    end
  end
  -- What a car that joins the track later is measured against (M.lock).
  race.cautionLap = leader and progress.lapsDone(leader) or nil
  -- Under a red the field is stopped where it stands, which is the order taken.
  MP.SendChatMessage(-1, underRed
    and string.format('[PhoenixRM] CAUTION CALLED UNDER THE RED FLAG: positions '
      .. 'are frozen where you stand. Stay stopped; when the red is lifted, hold your '
      .. 'place under caution. By %s.', tostring(who))
    or  string.format('[PhoenixRM] CAUTION - FULL COURSE YELLOW: POSITIONS ARE '
      .. 'FROZEN AS OF NOW. Slow down and hold your place: a pass under yellow does '
      .. 'not count, and race control is told.%s By %s.', M.speedLine(), tostring(who)))
  print(string.format('[PhoenixRM] CAUTION #%d called by %s at %.1fs: frozen at the call',
    race.cautionCount, tostring(who), race.time))
  if leader then M.gwcStretch(leader.currentLap or 0) end
  -- The whole field is locked, so the free pass (or laps back) is decided now.
  awardLapCredits('field frozen at the call')
  broadcastState()
end

-- Is `a` ahead of `b` in the race on the road: laps, then checkpoints, then
-- distance to the next one, by `margin` meters at least. nil when it cannot be
-- told (a distance not reported yet), which leaves the watch where it was.
-- `bLaps`: laps added to b's (the laps it is owed, M.checkTail).
function M.aheadOnRoad(a, b, margin, bLaps)
  local la, lb = progress.lapsDone(a), progress.lapsDone(b) + (bLaps or 0)
  if la ~= lb then return la > lb end
  local ca, cb = a.cpCleared or 0, b.cpCleared or 0
  if ca ~= cb then return ca > cb end
  local da, db = a.distNext, b.distNext
  if not (da and db) then return nil end
  return da + margin < db
end

-- The loaded route as legs, for the pack: each leg's length, gate centre to
-- gate centre in a straight line, and the metres to the start of each. Leg 1
-- starts at the line (the last gate) on a circuit, at the first grid slot on a
-- sprint. Built once per loaded layout; nil with none to measure.
function M.routeGeometry()
  local l = race.layout
  if type(l) ~= 'table' or type(l.checkpoints) ~= 'table' then return nil end
  local geo = race.routeGeo
  if geo and geo.layout == l then return geo end
  local cps, n = l.checkpoints, #l.checkpoints
  if n < 2 then return nil end
  local function xyzOf(p)
    if type(p) ~= 'table' then return nil end
    local x, y = tonumber(p.x), tonumber(p.y)
    if not (x and y) then return nil end
    return x, y, tonumber(p.z) or 0
  end
  local seg, cum = {}, { [0] = 0 }
  for i = 1, n do
    local from = cps[i - 1]
    if i == 1 then
      from = race.pointToPoint and (type(l.startPositions) == 'table' and l.startPositions[1]) or cps[n]
    end
    local ax, ay, az = xyzOf(from)
    local bx, by, bz = xyzOf(cps[i])
    local d = 0
    if ax and bx then
      d = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2 + (bz - az) ^ 2)
    end
    seg[i], cum[i] = d, cum[i - 1] + d
  end
  if cum[n] <= 0 then return nil end
  geo = { layout = l, n = n, seg = seg, cum = cum, total = cum[n], circuit = not race.pointToPoint }
  race.routeGeo = geo
  return geo
end

-- Metres `rec` has come along the route: whole laps, the legs cleared on this
-- one, and the part of the next driven (its length less the distance left to
-- the gate it reported). A curved leg reads short, the same for every car on
-- it, so two cars close together are measured close to right.
function M.routeAt(rec, geo)
  local c = math.floor(tonumber(rec.cpCleared) or 0)
  if c < 0 then c = 0 elseif c > geo.n - 1 then c = geo.n - 1 end
  local leg = geo.seg[c + 1]
  local into = leg - (tonumber(rec.distNext) or leg)
  if into < 0 then into = 0 elseif into > leg then into = leg end
  return progress.lapsDone(rec) * geo.total + geo.cum[c] + into
end

-- THE SAFETY CAR (cautionSpeedLeader). Only the leader is held to the caution
-- speed at first; every other locked car is held once it has caught the pack,
-- so the field closes up behind the leader. rec.inPack goes out on the row and
-- each client holds its own car on it.
--   * THE FRONT CAR PACES: the locked lead-lap car furthest round. That is the
--     frozen leader until it pits or spins and is driven past; then it is the
--     car that went by, so a stop under yellow never lets the field run free.
--   * ROUND THE ROAD from there: a car within cautionCatchGap metres of the
--     pack car ahead of it joins, and leaves at three times that (a pit stop,
--     a spin), so it can drive up again. The first car that has not caught up
--     ends the pack: the cars behind it follow it up the road, not held short
--     of it while it closes.
-- Judged on the last progress reports, a third of a second old: a car arriving
-- fast is held a few metres late, and the limiter only cuts the throttle.
-- With no route to measure (an unsaved one) every locked car is held, as with
-- the switch off.
-- LEADER ONLY (cautionLeaderOnly): the front car, picked the same way, is the
-- only car ever held; there is no pack to join. Needs no route: without one
-- the front car is the frozen leader.
-- ON THE PACE LAP, Leader only holds the pace leader (paceLeader) alone. The
-- safety car without it holds the whole field there, as the switch off does:
-- the field starts nose to tail, so there is nothing to catch up.
function M.packWatch()
  if race.pacing then
    race.packNoRoute = nil
    local lead = race.cautionSpeedLeader and race.cautionLeaderOnly
      and race.cautionSpeedWarn and paceLeader()
    for _, rec in pairs(players) do rec.inPack = rec == lead or nil end
    return
  end
  local on = race.caution and race.cautionSpeedLeader and race.cautionSpeedWarn
  if not on then race.packNoRoute = nil end
  local field = {}
  for _, rec in pairs(players) do
    if on and onTrack(rec) and rec.cautionPos then
      field[#field + 1] = rec
    elseif rec.inPack then
      rec.inPack = nil
    end
  end
  if #field == 0 then return end
  local geo = M.routeGeometry()
  -- LEADER ONLY (cautionLeaderOnly): the front car is held and nobody else,
  -- ever. With no route to measure, the front car is the frozen leader.
  if not geo and race.cautionLeaderOnly then
    local lead = field[1]
    for i = 2, #field do
      local rec = field[i]
      local dr, dl = rec.cautionDown or 0, lead.cautionDown or 0
      if dr < dl or (dr == dl and rec.cautionPos < lead.cautionPos) then lead = rec end
    end
    for _, rec in ipairs(field) do rec.inPack = rec == lead or nil end
    return
  end
  if not geo then
    for _, rec in ipairs(field) do rec.inPack = true end
    -- Otherwise it looks like the switch did nothing. Once per caution.
    if not race.packNoRoute then
      race.packNoRoute = true
      race.tellRaceControl('[PhoenixRM] Race control: the safety car needs a saved '
        .. 'layout loaded to measure the gaps along. None is, so every car is held '
        .. 'as its place locks.')
    end
    return
  end
  local along, lead = {}, nil
  for _, rec in ipairs(field) do
    along[rec] = M.routeAt(rec, geo)
    if not lead then
      lead = rec
    else
      local dr, dl = rec.cautionDown or 0, lead.cautionDown or 0
      if dr < dl or (dr == dl and along[rec] > along[lead]) then lead = rec end
    end
  end
  if race.cautionLeaderOnly then
    for _, rec in ipairs(field) do rec.inPack = rec == lead or nil end
    return
  end
  -- Metres behind the front car on the road. On a circuit a lapped car right
  -- behind it is right behind it; on a sprint nobody is ahead of it.
  local back = {}
  for _, rec in ipairs(field) do
    local d = along[lead] - along[rec]
    if geo.circuit then d = d % geo.total elseif d < 0 then d = 0 end
    back[rec] = rec == lead and -1 or d
  end
  table.sort(field, function (a, b)
    if back[a] ~= back[b] then return back[a] < back[b] end
    return a.cautionPos < b.cautionPos
  end)
  local gap, prev, open = race.cautionCatchGap, 0, true
  for i, rec in ipairs(field) do
    local d = math.max(back[rec], 0)
    if i == 1 then
      rec.inPack = true
    elseif open and d - prev <= (rec.inPack and gap * 3 or gap) then
      rec.inPack, prev = true, d
    else
      rec.inPack, open = nil, false
    end
  end
end

-- Is `a` past a gate `b` has not reached? Laps, then checkpoints: crossings,
-- each reported the frame it happens.
function M.gateAhead(a, b)
  local la, lb = progress.lapsDone(a), progress.lapsDone(b)
  if la ~= lb then return la > lb end
  return (a.cpCleared or 0) > (b.cpCleared or 0)
end

-- When `rec` reached the gate it is past, on the server's clock. Now when
-- unstamped: a lap credit moves the counter without a crossing.
function M.gateStamp(rec)
  local onLap = rec.splits and rec.splits[rec.currentLap or 0]
  return onLap and onLap[rec.cpCleared or 0] or race.time
end

-- THE PASS WATCH. Under a caution the board holds the frozen order whatever
-- happens on the road, so a pass gains nothing while the yellow is out -- but
-- the green thaws the board back to the road, and a place taken under yellow
-- and never given back is kept from then on. So every car locked behind
-- another is compared with it AT THE GATES:
--   * through a gate PASS_LEAD seconds or more before it is a PASS: the driver
--     is told to give it back and race control is told who and whom.
--   * the other car through a gate that far ahead again is the place GIVEN
--     BACK, and both are told.
-- NEVER BY THE DISTANCE TO THE NEXT GATE: it is a straight line, and on a leg
-- that bends away from its gate the car behind reads closer. A pack running
-- nose to tail through such bends logged every car passing every other and
-- giving it back, several times a lap. The lead is timed from the crossing
-- stamps, so the push cadence does not shorten it; under it, two cars side by
-- side through a gate, a ping apart, are no pass.
-- Cars a lap or more down are compared by race distance like everybody, so a
-- lead-lap car going by a backmarker on the road is no pass. A car still OWED
-- laps (the free pass, or laps back) is left out: it is dropping to the tail,
-- and M.checkTail watches it instead. Once credited it is at the tail, its
-- race distance is its place, and a pass from there is a pass like any other.
--
-- `final` is the green: the cars in the pits have just been placed.
function M.checkPasses(final)
  if not race.caution then return end
  -- A car back out of the pits takes its place first, then owed laps: a car
  -- slotted or credited on this push is watched from here.
  if not final then M.checkPitLane() end
  M.checkPitRejoin()
  M.checkTail()
  local PASS_LEAD = 0.5
  local field = {}
  for _, rec in pairs(players) do
    if onTrack(rec) and rec.cautionPos and not rec.lapsOwed and not rec.resetTail
        and not rec.pitRejoin then
      field[#field + 1] = rec
    end
  end
  table.sort(field, function (a, b)
    local da, db = a.cautionDown or 0, b.cautionDown or 0
    if da ~= db then return da < db end
    return a.cautionPos < b.cautionPos
  end)
  for i = 1, #field do
    local a = field[i]
    a.ucSeen = a.ucSeen or {}
    a.ucPass = a.ucPass or {}
    local names = nil
    for j = 1, i - 1 do
      local b = field[j]
      local open = a.ucPass[b.id]
      -- ucSeen: since when the car now in front has led through a gate.
      local front, back = a, b
      if open then front, back = b, a end
      local lead = nil
      if M.gateAhead(front, back) then
        a.ucSeen[b.id] = a.ucSeen[b.id] or M.gateStamp(front)
        lead = race.time - a.ucSeen[b.id] >= PASS_LEAD
      else
        a.ucSeen[b.id] = nil
      end
      if open then
        if lead then
          open.restored = true
          a.ucPass[b.id], a.ucSeen[b.id] = nil, nil
          MP.SendChatMessage(a.id, string.format(
            '[PhoenixRM] Place given back to %s. Hold it until the green.', displayName(b)))
          race.tellRaceControl(string.format(
            '[PhoenixRM] Race control: %s gave the place back to %s.', open.passer, open.passed))
        else
          names = names and (names .. ', ' .. displayName(b)) or displayName(b)
        end
      elseif lead then
        -- Cleared, so it times the give-back from here.
        a.ucSeen[b.id] = nil
        local entry = {
          lap = race.boardLap(a), at = race.time,
          passer = displayName(a), passerId = a.id,
          passed = displayName(b), passedId = b.id, restored = false,
        }
        race.cautionPasses[#race.cautionPasses + 1] = entry
        a.ucPass[b.id] = entry
        names = names and (names .. ', ' .. entry.passed) or entry.passed
        -- Under a red the field is told to stop where it is, so the place
        -- goes back once the red is lifted, not by moving now.
        entry.underRed = race.flag == 'red' or nil
        MP.SendChatMessage(a.id, string.format(entry.underRed
          and '[PhoenixRM] PASSED UNDER THE RED FLAG: you went by %s. Stay stopped, '
            .. 'and give the place back when the red is lifted. Race control has been told.'
          or  '[PhoenixRM] PASSED UNDER CAUTION: you went by %s. Give the place '
            .. 'back now: it does not count, and race control has been told.', entry.passed))
        race.tellRaceControl(string.format(
          '[PhoenixRM] Race control: %s passed %s under %s (lap %d).',
          entry.passer, entry.passed, entry.underRed and 'the red flag' or 'caution', entry.lap))
      end
    end
    a.ucPassed = names
  end
end

-- End the caution: one path for the Green button and Restart.
function M.restart(why)
  if not race.caution then return false end
  -- The fallback award: a car that never crossed again means the field never
  -- fully locked, and the green must not cancel the pass (or the laps back).
  awardLapCredits('restart called before the field was fully locked')
  -- OWED LAPS ARE SETTLED NOW, before the board thaws to the road: credited to
  -- a car at the tail, not to one still out of position. Either way the road
  -- then says what the board said.
  M.checkPitRejoin(true)
  M.checkTail(true)
  -- A pass still not given back is kept from here on, because the board goes
  -- back to the road. Nothing here can take it away (there are no penalties to
  -- give), so race control hears about every one before the order thaws.
  M.checkPasses(true)
  for _, p in ipairs(race.cautionPasses) do
    if not p.restored and not p.reported then
      p.reported = true
      race.tellRaceControl(string.format(
        '[PhoenixRM] Race control: at the green, %s is still ahead of %s after '
        .. 'passing under caution (lap %d).', p.passer, p.passed, p.lap))
    end
  end
  -- Off the frozen board, before it thaws.
  local lead = M.leader()
  local gwc = M.gwcAttempt(lead and lead.currentLap)
  race.caution        = false
  race.cautionPending = false
  race.restartPending = false
  race.flag           = 'green'
  M.thaw()
  MP.SendChatMessage(-1, string.format(
    '[PhoenixRM] GREEN FLAG - RESTART! Racing resumes after %d lap%s under caution.%s',
    race.cautionLaps, race.cautionLaps == 1 and '' or 's', gwc))
  print(string.format('[PhoenixRM] RESTART at %.1fs after %d caution lap(s): %s',
    race.time, race.cautionLaps, why or 'called by an admin'))
  broadcastState()
  return true
end

-- The restart waiting on the leader, gated on them being on the LAST leg (a
-- restart called just past the line would fire at once). With slotCount 0 (an
-- unsaved route) the leader's crossing triggers it instead, in RM_onLap.
function M.watchRestart()
  -- A red flag holds everything.
  if race.flag == 'red' then return end
  if race.slotCount <= 0 then return end
  local leader = M.leader()
  local left = leader and progress.toLine(leader)
  if not left then return end
  if (leader.cpCleared or 0) < race.slotCount - 1 then return end
  if race.greenApproach(leader) then
    local lap = leader.currentLap
    -- Short of the line, so the leader's crossing is still a lap under caution.
    if M.restart(string.format('%s is %.1fm from the line', leader.name, left)) then
      race.restartLap = lap
    end
  end
end

-- RACE CONTROL PLACES A CAR UNDER CAUTION: one driver moved to P`pos` of the
-- frozen board, so the restart order is the one race control wants (a car
-- that lost its place to a wreck, a lock that came out wrong). Within its own
-- lap only: the board orders laps first, and a place on another lap is a lap
-- given or taken (race.adjustDriverLaps). The cars it moves past shift one place
-- the other way, and a pass under caution between it and them is settled: race
-- control has ruled on that order. At the green the board goes back to the
-- road as ever, so the field is told, and the pass watch tells any car ahead
-- of it on the road that is now behind it on the board to give the place.
-- true, or nil and why not.
function M.place(rec, pos, why, by)
  if race.sessionKind ~= 'race' or not sessionRunning() then
    return nil, 'a car is placed only while a race is running'
  end
  if race.cautionPending then
    return nil, 'the field is racing back to the line: wait for the caution to go official'
  end
  if not race.caution then return nil, 'a car is placed only under a caution' end
  local name = displayName(rec)
  if not onTrack(rec) then return nil, name .. ' is not on track' end
  if not rec.cautionPos then
    return nil, name .. ' has not locked its caution place yet: wait until it crosses the line'
  end
  if rec.pitRejoin then return nil, name .. ' is in the pits: it is placed as it rejoins' end
  local n = tonumber(pos)
  if not n or n ~= n or n ~= math.floor(n) or n < 1 then return nil, 'give a place from P1' end
  local order = raceClassification()
  local from = nil
  for i, r in ipairs(order) do
    if r == rec then from = i break end
  end
  if not from then return nil, name .. ' is not on the board' end
  if n == from then return nil, string.format('%s is already P%d', name, n) end
  local target = order[n]
  local down = rec.cautionDown or 0
  if not target or not onTrack(target) or not target.cautionPos or target.pitRejoin
      or (target.cautionDown or 0) ~= down then
    return nil, string.format('P%d is not on the same lap as %s: give or take a lap to move '
      .. 'a car between laps', n, name)
  end
  -- The cars it goes past, and the new numbering: every locked car in its
  -- order, with this one taken out and put where the target was.
  local lo, hi = math.min(from, n), math.max(from, n)
  local past = {}
  for i = lo, hi do
    if order[i] ~= rec then past[order[i]] = true end
  end
  local locked = {}
  for _, other in pairs(players) do
    if other ~= rec and other.cautionPos then locked[#locked + 1] = other end
  end
  table.sort(locked, function (a, b) return a.cautionPos < b.cautionPos end)
  local seq = 0
  for _, other in ipairs(locked) do
    if other == target and n < from then seq = seq + 1; rec.cautionPos = seq end
    seq = seq + 1; other.cautionPos = seq
    if other == target and n > from then seq = seq + 1; rec.cautionPos = seq end
  end
  race.cautionSeq = math.max(race.cautionSeq, seq)
  -- Passes between it and the cars it went past are race control's to rule,
  -- and it has. Its watch starts again from the new place.
  for _, p in ipairs(race.cautionPasses) do
    if not p.restored and ((p.passerId == rec.id and past[players[p.passedId] or false])
        or (p.passedId == rec.id and past[players[p.passerId] or false])) then
      p.restored, p.ruled = true, true
      local passer = players[p.passerId]
      if passer and passer.ucPass then passer.ucPass[p.passedId] = nil end
    end
  end
  rec.ucSeen = nil
  for other in pairs(past) do
    if other.ucSeen then other.ucSeen[rec.id] = nil end
  end
  -- Sent to the tail after a reset: race control's place stands instead, and
  -- the pass watch takes it from there.
  rec.resetTail, rec.tailSeen, rec.tailBehind, rec.cautionTail = nil, nil, nil, nil
  local tail = why and (' (' .. why .. ')') or ''
  MP.SendChatMessage(-1, string.format('[PhoenixRM] Race control: %s placed P%d for the '
    .. 'restart%s. Hold that order on the road until the green.', name, n, tail))
  MP.SendChatMessage(rec.id, string.format('[PhoenixRM] RACE CONTROL: you restart P%d. '
    .. 'Take that place on the road by the green.', n))
  race.tellRaceControl(string.format('[PhoenixRM] Race control: %s moved P%d to P%d under '
    .. 'caution%s%s', name, from, n, tail, by and (', by ' .. by) or ''))
  race.stewardNote(rec, string.format('placed P%d under caution (was P%d)%s', n, from, tail))
  print(string.format('[PhoenixRM] %s moved P%d to P%d under caution by race control%s',
    rec.name, from, n, by and (' (' .. by .. ')') or ''))
  return true
end

-- ---------------------------------------------------------------------------
-- The race distance: no finish under caution, and green-white-checkered
-- ---------------------------------------------------------------------------
-- The leader completed lap `completed` under caution. Inside the last
-- cautionLastLaps laps it does not count: the race goes a lap further, so the
-- leader never takes the flag under yellow.
function M.lapNotCounted(completed)
  -- Green-white-checkered replaces this rule while it is on.
  if (race.gwcAttempts or 0) > 0 then return end
  local n = race.cautionLastLaps or 0
  local target = race.liveLapTarget()
  if n <= 0 or not target or completed <= target - n then return end
  if raceDistance() >= CFG.maxTotalLaps then return end
  race.extraLaps = race.extraLaps + 1
  race.extraCaution = race.extraCaution + 1
  local distance = raceDistance()
  MP.SendChatMessage(-1, string.format('[PhoenixRM] Caution lap not counted (last %d laps): '
    .. 'the race is now %d laps.', n, distance))
  print(string.format('[PhoenixRM] Caution lap on lap %d not counted: distance now %d laps',
    race.boardLap(nil, completed), distance))
end

-- Green-white-checkered is on with a restart left.
function M.gwcLive()
  return race.gwcAttempts > 0 and race.gwcTried < race.gwcAttempts
end

-- GREEN-WHITE-CHECKERED. Under caution the distance stays two laps past `lap`,
-- the lap the leader is running, so a green at the end of it leaves a green lap
-- and a white flag lap. A caution called on the last lap still ends the race.
function M.gwcStretch(lap)
  if race.gwcAttempts <= 0 or not race.caution or race.flagOut then return end
  local target = race.liveLapTarget()
  if not target or (race.cautionCalledOn or lap) >= target or lap + 2 <= target then return end
  if not M.gwcLive() then
    if not race.gwcSaidOut then
      race.gwcSaidOut = true
      MP.SendChatMessage(-1, string.format('[PhoenixRM] Green-white-checkered: all %d attempt%s '
        .. 'used, so the race is not extended. It can end under this caution.',
        race.gwcAttempts, race.gwcAttempts == 1 and '' or 's'))
    end
    return
  end
  local add = math.min(lap + 2 - target, CFG.maxTotalLaps - raceDistance())
  if add <= 0 then return end
  race.extraLaps = race.extraLaps + add
  race.extraGwc  = race.extraGwc + add
  local distance = raceDistance()
  MP.SendChatMessage(-1, string.format('[PhoenixRM] GREEN-WHITE-CHECKERED: the race is now %d laps. '
    .. 'After the restart: a green lap, the white flag, the checkered (attempt %d of %d).',
    distance, race.gwcTried + 1, race.gwcAttempts))
  print(string.format('[PhoenixRM] Green-white-checkered: leader on lap %d under caution, distance now %d laps',
    race.boardLap(nil, lap), distance))
end

-- A green that leaves only a green lap and the white flag lap, in a race the
-- rule has stretched, uses an attempt. The chat sentence, or ''.
function M.gwcAttempt(lap)
  if not lap or not M.gwcLive() or race.extraGwc <= 0 then return '' end
  local target = race.liveLapTarget()
  if not target or target - lap > 2 then return '' end
  race.gwcTried = race.gwcTried + 1
  print(string.format('[PhoenixRM] Green-white-checkered attempt %d of %d', race.gwcTried, race.gwcAttempts))
  return string.format(' GREEN-WHITE-CHECKERED, attempt %d of %d: the white flag is next time by.%s',
    race.gwcTried, race.gwcAttempts, race.gwcTried >= race.gwcAttempts
      and ' Last attempt: a caution now can end the race under yellow.' or '')
end

-- TRUE WHILE THE LEADER'S NEXT CROSSING CANNOT FINISH THE RACE: a finish rule
-- turns a lap under caution into one more. Clients wave no white or checkered.
-- restartLap: the green can fall short of the line on a lap still under caution.
function M.flagsHeld()
  if race.flagOut or not (race.caution or race.cautionPending or race.restartLap) then return false end
  local target = race.liveLapTarget()
  if not target or (race.cautionCalledOn or 0) >= target then return false end
  if race.gwcAttempts > 0 then return M.gwcLive() end
  return race.cautionLastLaps > 0
end

-- ---------------------------------------------------------------------------
-- The caution speed
-- ---------------------------------------------------------------------------
function M.speedText()
  return race.speedText(race.cautionSpeed, race.cautionSpeedUnit)
end

-- The caution chat's speed sentence, or '' with the warning off.
function M.speedLine()
  if not race.cautionSpeedWarn then return '' end
  return ' Caution speed ' .. M.speedText()
    .. (race.cautionSpeedLeader and race.cautionLeaderOnly
      and ': LEADER ONLY, the leader is held to it and every other car is free to close up. No overtaking.'
      or race.cautionSpeedLeader
      and ': SAFETY CAR, the leader is held to it, and every other car once it has caught the car ahead.'
      or '.')
    .. (race.cautionSpeedLimiter and ' Speed limiters hold it.' or '')
end

-- ---------------------------------------------------------------------------
-- Admin events
-- ---------------------------------------------------------------------------
local function installHandlers()
  -- A full-course yellow, during a race only.
  function RM_onCaution(pid)
    if not requireAuth(pid) then return end
    if not sessionRunning() then
      MP.SendChatMessage(pid, '[PhoenixRM] No race is running, so there is nothing to neutralise.')
      return
    end
    -- Qualifying runs but has no order to freeze (a separate test, or it was
    -- told no session was running).
    if isQualiSession() then
      MP.SendChatMessage(pid, '[PhoenixRM] Qualifying has no running order to freeze: '
        .. 'drivers are on their own laps and the board is a list of best times.')
      return
    end
    -- Already under yellow on the pace lap: the green ends it.
    if race.pacing then
      MP.SendChatMessage(pid, '[PhoenixRM] The field is already under yellow on the '
        .. 'pace lap. The green flag is what ends it.')
      return
    end
    if race.caution or race.cautionPending then
      MP.SendChatMessage(pid, '[PhoenixRM] The race is already under caution. '
        .. 'Restart when the track is clear.')
      return
    end
    local lead = M.leader()
    race.cautionCalledOn = lead and lead.currentLap or nil
    race.restartPending = false
    race.cautionLucky   = nil
    -- CALLED UNDER A RED, THE RED STAYS. It used to be overwritten with the
    -- yellow, which lifted the red without a word: the clock ran again and a
    -- stopped field was told to race back. Lifting the red (RM_onSetFlag) is what
    -- puts the field under this caution.
    local underRed = race.flag == 'red'
    if not underRed then race.flag = 'yellow' end
    race.cautionLap     = nil
    race.cautionLaps    = 0
    race.cautionSeq     = 0
    race.cautionCount   = race.cautionCount + 1
    race.cautionRulesUsed[race.cautionMode] = true
    local who = MP.GetPlayerName(pid) or pid
    if race.cautionMode == 'call' then
      M.freezeAtCall(who, underRed)
      -- The cars that reset in the crash it was called for: to the tail.
      penalties.resetCautionCalled()
      return
    end
    -- CALLED, NOT FROZEN: official when the LEADER takes the line (RM_onLap).
    race.cautionPending = true
    if underRed then
      MP.SendChatMessage(-1, string.format(
        '[PhoenixRM] CAUTION CALLED UNDER THE RED FLAG: stay stopped. When the red '
        .. 'is lifted, race back to the line: positions lock as you complete that lap. '
        .. 'By %s.', tostring(who)))
      print(string.format('[PhoenixRM] CAUTION #%d called by %s at %.1fs under the red: '
        .. 'racing back to the line once it is lifted', race.cautionCount, tostring(who), race.time))
      penalties.resetCautionCalled()
      broadcastState()
      return
    end
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] CAUTION - FULL COURSE YELLOW: RACE BACK TO THE LINE. Positions '
      .. 'lock as you complete this lap, and the leader decides which lap that is. '
      .. 'Slow down and hold station once you are past.%s By %s.',
      M.speedLine(), tostring(who)))
    print(string.format('[PhoenixRM] CAUTION #%d called by %s at %.1fs: racing back to the line',
      race.cautionCount, tostring(who), race.time))
    penalties.resetCautionCalled()
    broadcastState()
  end

  -- The restart is CALLED: the admin decides there is one, the leader decides
  -- when (the green on the run to the line, with the field packed up).
  function RM_onRestart(pid)
    if not requireAuth(pid) then return end
    if not race.caution then
      MP.SendChatMessage(pid, race.cautionPending
        and '[PhoenixRM] The field is still racing back to the line. The restart '
            .. 'can be called once the caution is official.'
        or  '[PhoenixRM] The race is not under caution, so there is nothing to restart.')
      return
    end
    if race.restartPending then
      MP.SendChatMessage(pid, '[PhoenixRM] A restart is already called: the green '
        .. 'falls on the run to the line. Cancel it to hold the caution.')
      return
    end
    -- AT THE LATEST NOW, laps back and the free pass are awarded (a car that never
    -- crossed again keeps the field from locking), so a lapped car has the run to
    -- the green to drop to the tail rather than none.
    awardLapCredits('restart called before the field was fully locked')
    M.checkTail()
    race.restartPending = true
    race.drawGreenZone()
    local who = MP.GetPlayerName(pid) or pid
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] RESTART THIS LAP: the green flag can fall anywhere on the run '
      .. 'to the line. Close up, hold position until then. By %s.', tostring(who)))
    -- Race control hears who still has to get to the tail: a lap back not taken
    -- by the green is not credited.
    for _, rec in pairs(players) do
      if rec.lapsOwed and onTrack(rec) then
        race.tellRaceControl(string.format(
          '[PhoenixRM] Race control: %s is OUT OF POSITION: owed %d lap%s back, '
          .. 'and must drop behind %s before the green.', displayName(rec), rec.lapsOwed,
          rec.lapsOwed == 1 and '' or 's', rec.tailBehind or 'the lead lap'))
      elseif rec.resetTail and onTrack(rec) then
        race.tellRaceControl(string.format(
          '[PhoenixRM] Race control: %s is OUT OF POSITION after a reset, and must drop '
          .. 'behind %s before the green.', displayName(rec), rec.tailBehind or 'the last car of their lap'))
      end
    end
    print(string.format('[PhoenixRM] Restart called by %s at %.1fs, waiting on the leader',
      tostring(who), race.time))
    broadcastState()
    -- Judged now too, for a leader already on the last leg.
    M.watchRestart()
  end

  -- Wave a called restart off. Only the call goes: the race stays neutralised and
  -- the caution laps keep counting (pressing Caution again would count a second
  -- yellow).
  function RM_onCancelRestart(pid)
    if not requireAuth(pid) then return end
    if not race.restartPending then
      MP.SendChatMessage(pid, '[PhoenixRM] No restart is called, so there is nothing '
        .. 'to wave off.')
      return
    end
    race.restartPending = false
    local who = MP.GetPlayerName(pid) or pid
    MP.SendChatMessage(-1, string.format(
      '[PhoenixRM] RESTART WAVED OFF: stay under caution, hold your position. '
      .. 'By %s.', tostring(who)))
    print(string.format('[PhoenixRM] Restart cancelled by %s at %.1fs',
      tostring(who), race.time))
    broadcastState()
  end

  -- The free pass rule. NOT idle-locked: it changes nothing until a yellow, and a
  -- marshal deciding mid-race is exactly what the switch is for.
  function RM_onSetLuckyDog(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    race.luckyDog = data.enabled == true or data.enabled == 1
    broadcastState()
    print('[PhoenixRM] Lucky dog ' .. (race.luckyDog and 'ENABLED' or 'disabled')
      .. ' by ' .. (MP.GetPlayerName(pid) or pid))
  end

  -- No finish under caution: caution laps in the last N do not count. NOT
  -- idle-locked: it changes nothing until the leader completes a lap under
  -- caution, and deciding that mid-race is a marshal's call.
  function RM_onSetCautionLastLaps(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    local n = tonumber(data.laps)
    if not n or n ~= n then return end
    race.cautionLastLaps = math.min(math.max(math.floor(n), 0), 50)
    broadcastState()
    print('[PhoenixRM] No finish under caution: ' .. (race.cautionLastLaps > 0
      and ('caution laps in the last ' .. race.cautionLastLaps .. ' do not count') or 'off')
      .. ' (set by ' .. tostring(MP.GetPlayerName(pid) or pid) .. ')')
  end

  -- Green-white-checkered: the restarts a race that would end under caution gets,
  -- 0 off. Not idle-locked either: a marshal may decide mid-race.
  function RM_onSetGwcAttempts(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    local n = tonumber(data.attempts)
    if not n or n ~= n then return end
    race.gwcAttempts = math.min(math.max(math.floor(n), 0), 10)
    broadcastState()
    print('[PhoenixRM] Green-white-checkered: ' .. (race.gwcAttempts > 0
      and (race.gwcAttempts .. ' attempt' .. (race.gwcAttempts == 1 and '' or 's')) or 'off')
      .. ' (set by ' .. tostring(MP.GetPlayerName(pid) or pid) .. ')')
  end

  -- The laps back rule. NOT idle-locked, like the free pass it covers: nothing
  -- changes until a caution's field is locked, and a marshal may decide mid-race.
  -- Set during a caution, it applies to that caution's field from the next lock,
  -- or at the latest at the restart.
  function RM_onSetLapsBack(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    race.lapsBack = data.enabled == true or data.enabled == 1
    broadcastState()
    print('[PhoenixRM] Laps back ' .. (race.lapsBack and 'ENABLED' or 'disabled')
      .. ' by ' .. (MP.GetPlayerName(pid) or pid))
  end

  -- How the next caution freezes the order: 'line' (race back to it) or 'call'
  -- (where the field is when it is called). Not idle-locked, like the free pass,
  -- but REFUSED while a caution is out: the rule it was called under stands until
  -- the green, or half a field would be locked one way and half the other.
  function RM_onSetCautionMode(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    local want = (data.mode == 'call' or data.mode == 'line') and data.mode or nil
    if not want or want == race.cautionMode then return end
    if race.caution or race.cautionPending then
      MP.SendChatMessage(pid, '[PhoenixRM] Not while a caution is out: it runs under '
        .. 'the rule it was called under until the restart.')
      return
    end
    race.cautionMode = want
    broadcastState()
    print('[PhoenixRM] Caution rule: ' .. (want == 'call' and 'freeze at the call'
      or 'race back to the line') .. ' (set by ' .. tostring(MP.GetPlayerName(pid) or pid) .. ')')
  end

  -- The caution speed and its warning. { speed, unit } sets the number in the
  -- admin's own units; { warn } the warning; { limiter } the limiter; { leader }
  -- the safety car; { only } with it, the leader alone held; { gap } its catch
  -- distance in metres. Never locked, a caution included: it scores nothing.
  function RM_onSetCautionSpeed(pid, rawData)
    local data = adminPayload(pid, rawData)
    if not data then return end
    if type(data.warn) == 'boolean' then race.cautionSpeedWarn = data.warn end
    if type(data.limiter) == 'boolean' then race.cautionSpeedLimiter = data.limiter end
    if type(data.leader) == 'boolean' then race.cautionSpeedLeader = data.leader end
    if type(data.only) == 'boolean' then race.cautionLeaderOnly = data.only end
    local g = tonumber(data.gap)
    if g and g == g then
      race.cautionCatchGap = math.min(math.max(math.floor(g + 0.5), 10), 200)
    end
    local v = tonumber(data.speed)
    if v and v == v and (data.unit == 'mph' or data.unit == 'kmh') then
      race.cautionSpeed     = math.min(math.max(math.floor(v + 0.5), 10), 200)
      race.cautionSpeedUnit = data.unit
    end
    broadcastState()
    print('[PhoenixRM] Caution speed ' .. M.speedText() .. ', warning '
      .. (race.cautionSpeedWarn and 'on' or 'off') .. ', limiter '
      .. (race.cautionSpeedLimiter and 'on' or 'off') .. ', safety car '
      .. (race.cautionSpeedLeader and (race.cautionLeaderOnly and 'on, the leader only'
        or ('on, caught up within ' .. race.cautionCatchGap .. ' m')) or 'off')
      .. ' (set by '
      .. tostring(MP.GetPlayerName(pid) or pid) .. ')')
  end
end

function M.init(h)
  race, players, progress, CFG = h.race, h.players, h.progress, h.CFG
  penalties = h.penalties
  adminPayload, broadcastState, displayName = h.adminPayload, h.broadcastState, h.displayName
  isQualiSession, onTrack, paceLeader = h.isQualiSession, h.onTrack, h.paceLeader
  raceClassification, raceDistance = h.raceClassification, h.raceDistance
  raceOrderLess, requireAuth, sessionRunning = h.raceOrderLess, h.requireAuth, h.sessionRunning
  installHandlers()
end

return M
