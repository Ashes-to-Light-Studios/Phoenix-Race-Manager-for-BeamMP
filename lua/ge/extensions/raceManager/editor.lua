-- PhoenixRM: THE TRACK EDITOR.
--
-- Placing, moving, sizing and ordering gates on whichever list the panel is
-- pointed at (edit.target), branch gates, sectors, markers and props. The start
-- grid's own tools are in startgrid.lua, and the mouse in placemode.lua.

local D = {}

-- What the panel calls, by name: raceManager.lua copies it onto the extension.
local M = {}
D.panel = M

-- Assigned by init.
local TUNE, DERBY_TARGETS, track, branch, edit, marker, props, timing, session, derby
local startgrid, pitstop, releaseMouse, clampWidth, clampHeight, clampDepth
local vehiclePlacement, placeOnStartPosition, clearTrackState, invalidateLabels
local inMultiplayer, editorMsg, pushRouteState

function M.setEditorOpen(open)
  edit.open = open == true
  -- A closed editor cannot keep the mouse.
  if not edit.open then releaseMouse() end
end

-- Sprint or circuit, and whether the sprint is a drag strip. Told to the
-- server, which owns the lap count.
function M.setPointToPoint(on, drag)
  track.pointToPoint = on == true
  track.dragStrip    = track.pointToPoint and drag == true
  invalidateLabels()      -- the gate labels say which mode this is
  if inMultiplayer() then
    TriggerServerEvent('RM_SetPointToPoint', jsonEncode({
      enabled = track.pointToPoint, drag = track.dragStrip,
    }))
  end
  pushRouteState()
  log('I', 'raceManager', 'Track mode: ' .. (track.dragStrip and 'DRAG STRIP'
    or track.pointToPoint and 'POINT TO POINT' or 'circuit'))
end

function M.setEditorTarget(target)
  target = tostring(target or 'main')
  if target ~= 'joker' and target ~= 'start' and target ~= 'pit'
     and target ~= 'pitEntry' and target ~= 'pitExit'
     and target ~= 'branch' and target ~= 'marker' and target ~= 'prop'
     and not DERBY_TARGETS[target] then target = 'main' end
  edit.target = target
  pushRouteState()
  log('I', 'raceManager', 'Editor target: ' .. edit.target)
end

function D.activeRoute()
  -- The arena's lists first (the derby module answers nil for track targets).
  if DERBY_TARGETS[edit.target] then
    return derby.editList(edit.target) or {}
  end
  if edit.target == 'joker' then return track.jokerRoute end
  if edit.target == 'pit'   then return track.pitRoute end
  if edit.target == 'pitEntry' then return track.pitEntry end
  if edit.target == 'pitExit'  then return track.pitExit end
  if edit.target == 'start' then return track.startPositions end
  if edit.target == 'branch' then return branch.list end
  if edit.target == 'marker' then return marker.list end
  if edit.target == 'prop' then return props.list end
  return track.route
end

-- Rebuild slot -> branch gates after every edit, so the editor and the crossing
-- code agree. A slot with none gets no entry (the crossing path tests for nil).
function D.rebuild()
  local bySlot = {}
  for _, g in ipairs(branch.list) do
    local slot = tonumber(g.slot)
    if slot then
      slot = math.floor(slot)
      local at = bySlot[slot]
      if not at then at = {}; bySlot[slot] = at end
      at[#at + 1] = g
    end
  end
  branch.bySlot = bySlot
end

-- The lowest checkpoint with no branch gate yet, for drive-and-click mirror laps.
function D.nextFreeSlot()
  for i = 1, math.max(#track.route, 1) do
    if not branch.bySlot[i] then return i end
  end
  return math.max(#track.route, 1)
end

-- Which checkpoint the next placed branch gate belongs to.
function M.setBranchSlot(slot)
  slot = math.floor(tonumber(slot) or 1)
  if slot < 1 then slot = 1 end
  if #track.route > 0 and slot > #track.route then slot = #track.route end
  branch.editSlot = slot
  pushRouteState()
end

-- The gate the out lap arms first. The S/F line counts: a grid can sit between
-- the last checkpoint and the line.
function M.setFirstCheckpoint(slot)
  slot = math.floor(tonumber(slot) or 1)
  if slot < 1 or slot > #track.route then slot = 1 end
  track.firstCheckpoint = slot
  pushRouteState()
  log('I', 'raceManager', 'Out lap starts at checkpoint ' .. slot)
end

-- The gate an out lap from the pit stalls arms first.
function M.setPitFirstCheckpoint(slot)
  slot = math.floor(tonumber(slot) or 1)
  if slot < 1 or slot > #track.route then slot = 1 end
  track.pitFirstCheckpoint = slot
  pushRouteState()
  log('I', 'raceManager', 'Out lap from the pit stalls starts at checkpoint ' .. slot)
end

-- --- Sectors ------------------------------------------------------------------
-- Stretches of the lap timed on their own, named by the gates they run between
-- (0 is the line). Display only: nothing is scored by them. Every edit forgets
-- this driver's bests, which belonged to the sectors as they were.
local function sectorEnd(v)
  v = math.floor(tonumber(v) or 0)
  if v < 0 or v >= #track.route then v = 0 end
  return v
end

-- A new sector starts where the last one ends and runs to the next gate, so
-- adding them one after another walks round the lap.
function M.addSector()
  if #track.route < 2 then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Place the main route first' })
    return
  end
  if #track.sectors >= TUNE.MAX_SECTORS then
    guihooks.trigger('RaceManagerEditorMsg', {
      msg = 'A layout has at most ' .. TUNE.MAX_SECTORS .. ' sectors',
    })
    return
  end
  local last = track.sectors[#track.sectors]
  local from = last and timing.gateKey(last.to) or 0
  track.sectors[#track.sectors + 1] = { from = from, to = sectorEnd(from + 1) }
  timing.bestSector = {}
  pushRouteState()
  log('I', 'raceManager', 'Sector ' .. #track.sectors .. ' added')
end

-- Either end, or both; nil leaves that end where it is.
function M.setSector(index, from, to)
  local sec = track.sectors[math.floor(tonumber(index) or 0)]
  if not sec then return end
  if from ~= nil then sec.from = sectorEnd(from) end
  if to ~= nil then sec.to = sectorEnd(to) end
  timing.bestSector = {}
  pushRouteState()
end

-- The ones after it close up and take the numbers down by one.
function M.removeSector(index)
  index = math.floor(tonumber(index) or 0)
  if not track.sectors[index] then return end
  table.remove(track.sectors, index)
  timing.bestSector = {}
  pushRouteState()
  log('I', 'raceManager', 'Sector ' .. index .. ' removed')
end

-- Re-point a placed branch gate at another checkpoint (two on one is fine).
function M.setBranchGateSlot(index, slot)
  index = math.floor(tonumber(index) or 0)
  local g = branch.list[index]
  if not g then return end
  slot = math.floor(tonumber(slot) or 1)
  if slot < 1 then slot = 1 end
  if #track.route > 0 and slot > #track.route then slot = #track.route end
  g.slot = slot
  D.rebuild()
  pushRouteState()
end

-- Drop one branch gate; its checkpoint keeps its other gates.
function M.removeBranchGate(index)
  index = math.floor(tonumber(index) or 0)
  if not branch.list[index] then return end
  table.remove(branch.list, index)
  D.rebuild()
  pushRouteState()
  log('I', 'raceManager', 'Branch gate ' .. index .. ' removed')
end

-- Place at the car (or `place`). A gate's size is fixed HERE, inherited from
-- the gate before it, never read live from a global (a slider once resized a
-- whole circuit retroactively). Start positions get no dimensions.
function M.editorAdd(place)
  local driven = place == nil
  place = place or vehiclePlacement()
  if not place then
    log('W', 'raceManager', 'Editor: no player vehicle, cannot place')
    return
  end
  local target = D.activeRoute()
  -- A prop has no gate size; a driven one goes in front of the car.
  if edit.target == 'prop' then
    target[#target + 1] = props.fromPlace(place, driven)
    pushRouteState()
    return
  end
  if edit.target ~= 'start' then
    local prev = target[#target]
    place.width  = clampWidth(prev and prev.width  or track.checkpointWidth)
    place.height = clampHeight(prev and prev.height or track.checkpointHeight)
    place.depth  = clampDepth(prev and prev.depth  or track.checkpointDepth)
    if edit.target == 'pit' then pitstop.sizeFrom(place, prev) end
  end
  -- A branch gate is placed AGAINST a checkpoint, and a second one ADDS another
  -- way through it (moving is Nudge or Move Here).
  if edit.target == 'branch' then
    if #track.route == 0 then
      guihooks.trigger('RaceManagerEditorMsg', { msg = 'Place the main route first' })
      return
    end
    local slot = math.floor(branch.editSlot or 1)
    if slot < 1 then slot = 1 end
    if slot > #track.route then slot = #track.route end
    place.slot = slot
    branch.list[#branch.list + 1] = place
    D.rebuild()
    branch.editSlot = D.nextFreeSlot()
    pushRouteState()
    log('I', 'raceManager', 'Branch gate added for CP ' .. slot)
    return
  end
  -- A marker takes the editor's current symbol, changeable afterwards.
  if edit.target == 'marker' then
    place.kind = marker.validKind(marker.kind) or 'right'
  end
  -- A slot is the ground under its level footprint, not the car's ref node.
  if edit.target == 'start' then startgrid.seatSlot(place, 0) end
  target[#target + 1] = place
  -- A hand-placed slot ends the generator's ownership of the grid.
  if edit.target == 'start' then branch.gridTool.generated = false end
  pushRouteState()
end

-- `index` nil sets the symbol for the next marker; a number re-labels that
-- placed marker without moving it.
function M.setMarkerKind(kind, index)
  local k = marker.validKind(kind)
  if not k then return end
  local i = tonumber(index)
  if i then
    i = math.floor(i)
    local m = marker.list[i]
    if not m then return end
    m.kind = k
    log('I', 'raceManager', 'Marker ' .. i .. ' set to ' .. k)
  else
    marker.kind = k
    log('I', 'raceManager', 'Next marker will be ' .. k)
  end
  pushRouteState()
end

-- `index` nil sets what the next prop is; a number swaps that placed prop.
function M.setPropKind(kind, index)
  if props.setKind(kind, index) then pushRouteState() end
end

-- A ghost prop is drawn and never collides: a guide, not a wall.
function M.setPropSolid(index, on)
  if props.setSolid(index, on) then pushRouteState() end
end

-- Half a turn, for a board whose face came out on the far side.
function M.flipProp(index)
  if props.flip(index) then pushRouteState() end
end

function M.editorUndo()
  local target = D.activeRoute()
  if #target > 0 then
    target[#target] = nil
    if edit.target == 'joker' then
      if session.jokerArmed > #track.jokerRoute then session.jokerArmed = math.max(#track.jokerRoute, 1) end
    elseif edit.target == 'main' and session.armedWp > #track.route then
      session.armedWp = math.max(#track.route, 1)
    elseif edit.target == 'branch' then
      D.rebuild()
      branch.editSlot = D.nextFreeSlot()
    end
    pushRouteState()
  end
end

function M.editorClear()
  -- Each target clears its own list; only main clears the track.
  if edit.target == 'pit' then
    track.pitRoute = {}
    pushRouteState()
    log('I', 'raceManager', 'Pit stalls cleared')
    return
  end
  -- Without this, clearing on the Marker tab wiped the main route.
  if edit.target == 'marker' then
    marker.list = {}
    pushRouteState()
    log('I', 'raceManager', 'Markers cleared')
    return
  end
  if edit.target == 'prop' then
    props.list = {}
    pushRouteState()
    log('I', 'raceManager', 'Props cleared')
    return
  end
  if edit.target == 'joker' then
    track.jokerRoute   = {}
    session.jokerArmed   = 1
    session.jokerTaken   = false
    session.jokerLapUsed = nil
    session.jokerRuns    = 0
    pushRouteState()
    log('I', 'raceManager', 'Joker route cleared')
    return
  end
  if edit.target == 'start' then
    track.startPositions = {}
    session.gridSlot = nil
    branch.gridTool.generated = false
    pushRouteState()
    log('I', 'raceManager', 'Start positions cleared')
    return
  end
  -- Branch gates only: the lap they branch off survives.
  if edit.target == 'branch' then
    branch.list   = {}
    branch.bySlot = {}
    branch.editSlot = 1
    pushRouteState()
    log('I', 'raceManager', 'Branch gates cleared')
    return
  end
  clearTrackState('editor clear')
end

-- Move a placed gate (any editor list) to where the car is, keeping its size.
function M.moveCheckpoint(index)
  index = math.floor(tonumber(index) or 0)
  local list = D.activeRoute()
  local wp = list[index]
  if not wp then
    log('W', 'raceManager', 'moveCheckpoint: nothing at index ' .. tostring(index))
    return
  end
  local place = vehiclePlacement()
  if not place then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Get in a vehicle first' })
    return
  end
  -- A prop goes in front of the car, as when placed, keeping its kind.
  if edit.target == 'prop' then place = props.fromPlace(place, true, wp.kind) end
  wp.x, wp.y, wp.z = place.x, place.y, place.z
  wp.hx, wp.hy = place.hx, place.hy
  pushRouteState()
  log('I', 'raceManager', string.format('%s %d moved to the current vehicle',
    edit.target, index))
end

-- Stand the car on a placed gate, facing the way through it, so the creator can
-- see what a driver will see. Never freezes: this is an editor convenience.
function M.previewCheckpoint(index)
  index = math.floor(tonumber(index) or 0)
  local wp = D.activeRoute()[index]
  if not wp then return end
  -- On a prop is inside it: stand back and face it instead.
  if edit.target == 'prop' then wp = props.viewpoint(wp) end
  if not placeOnStartPosition(wp) then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Could not move the vehicle' })
  end
end

-- --- Taking things back -----------------------------------------------------
-- Remove, insert and reorder on whichever list the editor is pointed at. Each
-- must renumber the BRANCH GATES in step: they address a checkpoint by number.
function D.shiftSlots(from, delta)
  for _, g in ipairs(branch.list) do
    local s = tonumber(g.slot)
    if s and s >= from then g.slot = s + delta end
  end
  -- The out lap's first checkpoint is addressed by number too.
  local f = track.firstCheckpoint or 1
  if f > 1 and f >= from then track.firstCheckpoint = math.max(f + delta, 1) end
  local pf = track.pitFirstCheckpoint or 1
  if pf > 1 and pf >= from then track.pitFirstCheckpoint = math.max(pf + delta, 1) end
  -- And the ends of the sectors. The line (0) is not a number that moves.
  for _, sec in ipairs(track.sectors) do
    if sec.from > 0 and sec.from >= from then sec.from = math.max(sec.from + delta, 0) end
    if sec.to > 0 and sec.to >= from then sec.to = math.max(sec.to + delta, 0) end
  end
end

-- Drop the branch gates of a checkpoint that is going away.
function D.dropSlot(slot)
  local dropped = 0
  for i = #branch.list, 1, -1 do
    if tonumber(branch.list[i].slot) == slot then
      table.remove(branch.list, i)
      dropped = dropped + 1
    end
  end
  return dropped
end

function M.removeCheckpoint(index)
  index = math.floor(tonumber(index) or 0)
  local list = D.activeRoute()
  if not list[index] then
    log('W', 'raceManager', 'removeCheckpoint: nothing at index ' .. tostring(index))
    return
  end
  table.remove(list, index)
  if edit.target == 'main' then
    local dropped = D.dropSlot(index)
    timing.sectorsLoseGate(index)
    D.shiftSlots(index + 1, -1)
    D.rebuild()
    if dropped > 0 then
      guihooks.trigger('RaceManagerEditorMsg', {
        msg = 'Checkpoint ' .. index .. ' removed: ' .. dropped
          .. ' branch gate(s) on that slot dropped with it',
      })
    end
    if session.armedWp > #track.route then session.armedWp = math.max(#track.route, 1) end
  elseif edit.target == 'joker' then
    if session.jokerArmed > #track.jokerRoute then session.jokerArmed = math.max(#track.jokerRoute, 1) end
  elseif edit.target == 'branch' then
    D.rebuild()
    branch.editSlot = D.nextFreeSlot()
  end
  pushRouteState()
  log('I', 'raceManager', string.format('%s %d removed', edit.target, index))
end

-- Place a gate BEFORE an existing one, at the car.
function M.insertCheckpoint(index, place)
  index = math.floor(tonumber(index) or 0)
  local list = D.activeRoute()
  if index < 1 then index = 1 end
  if index > #list + 1 then index = #list + 1 end
  local driven = place == nil
  place = place or vehiclePlacement()
  if not place then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Get in a vehicle first' })
    return
  end
  if edit.target == 'prop' then
    place = props.fromPlace(place, driven)
  elseif edit.target == 'start' then
    startgrid.floorSlot(place)
  else
    local prev = list[index] or list[#list]
    place.width  = clampWidth(prev and prev.width  or track.checkpointWidth)
    place.height = clampHeight(prev and prev.height or track.checkpointHeight)
    place.depth  = clampDepth(prev and prev.depth  or track.checkpointDepth)
    if edit.target == 'pit' then pitstop.sizeFrom(place, prev) end
  end
  if edit.target == 'branch' then
    guihooks.trigger('RaceManagerEditorMsg', {
      msg = 'Branch gates are placed against a slot, not in an order',
    })
    return
  end
  table.insert(list, index, place)
  if edit.target == 'main' then
    D.shiftSlots(index, 1)
    D.rebuild()
  end
  pushRouteState()
  log('I', 'raceManager', string.format('%s inserted at %d', edit.target, index))
end

-- Move one gate (or grid slot) in the order; slot 1 of a grid is pole.
function M.reorderCheckpoint(from, to)
  from = math.floor(tonumber(from) or 0)
  to   = math.floor(tonumber(to) or 0)
  local list = D.activeRoute()
  if not list[from] or from == to then return end
  if to < 1 then to = 1 end
  if to > #list then to = #list end
  local item = table.remove(list, from)
  table.insert(list, to, item)
  if edit.target == 'main' then
    -- Branch slots follow: `from` goes to `to`, everything between shifts one.
    local lo, hi, step = math.min(from, to), math.max(from, to), (from < to) and -1 or 1
    for _, g in ipairs(branch.list) do
      local s = tonumber(g.slot)
      if s == from then g.slot = to
      elseif s and s >= lo and s <= hi then g.slot = s + step end
    end
    local f = track.firstCheckpoint or 1
    if f > 1 then
      if f == from then track.firstCheckpoint = to
      elseif f >= lo and f <= hi then track.firstCheckpoint = f + step end
    end
    local pf = track.pitFirstCheckpoint or 1
    if pf > 1 then
      if pf == from then track.pitFirstCheckpoint = to
      elseif pf >= lo and pf <= hi then track.pitFirstCheckpoint = pf + step end
    end
    timing.sectorsReorder(from, to)
    D.rebuild()
  end
  pushRouteState()
  log('I', 'raceManager', string.format('%s %d moved to %d', edit.target, from, to))
end

function M.setCheckpointWidth(w)
  track.checkpointWidth = clampWidth(w)
  pushRouteState()
end

function M.setCheckpointHeight(h)
  track.checkpointHeight = clampHeight(h)
  pushRouteState()
end

function M.setCheckpointDepth(d)
  track.checkpointDepth = clampDepth(d)
  pushRouteState()
end

-- Per-gate size. Blank (or zero) width or height inherits the default.
function M.setCheckpointOverride(index, w, h, d)
  index = math.floor(tonumber(index) or 0)
  local wp = D.activeRoute()[index]
  if not wp then
    log('W', 'raceManager', 'setCheckpointOverride: no checkpoint at index ' .. tostring(index))
    return
  end
  local function opt(v, clamp)
    v = tonumber(v)
    if not v or v <= 0 then return nil end
    return clamp(v)
  end
  wp.width  = opt(w, clampWidth)
  wp.height = opt(h, clampHeight)
  -- Depth zero is real (a gate that stops at the surface): only nil inherits.
  local dv = tonumber(d)
  wp.depth = dv and clampDepth(dv) or clampDepth(track.checkpointDepth)
  pushRouteState()
end

-- A pit stall's box: car-sized, so not setCheckpointOverride's ranges.
function M.setPitStallSize(index, w, l)
  local wp = track.pitRoute[math.floor(tonumber(index) or 0)]
  if not wp then
    log('W', 'raceManager', 'setPitStallSize: no pit stall at index ' .. tostring(index))
    return
  end
  w, l = tonumber(w), tonumber(l)
  wp.width  = (w and w > 0) and w or nil
  wp.length = (l and l > 0) and l or nil
  wp.width, wp.length = pitstop.dims(wp)
  pushRouteState()
end

function M.editorToggleVisualize()
  edit.visualize = not edit.visualize
  pushRouteState()
end

-- Drawing only: a hidden gate still arms, scores and catches a skip. Anything
-- but false or 'false' is on, so a missing preference never hides a gate.
function M.setShowPoles(on)
  edit.poles = on ~= false and on ~= 'false'
end
function M.setShowPitGates(on)
  edit.pitGates = on ~= false and on ~= 'false'
end
function M.setShowJokerGates(on)
  edit.jokerGates = on ~= false and on ~= 'false'
end

-- Console helper: creates a one-gate circuit (a bare start/finish line).
-- raceManager.setFinishLine(x, y, z [, headingX, headingY])
function M.setFinishLine(x, y, z, hx, hy)
  local len = math.sqrt((hx or 0) ^ 2 + (hy or 0) ^ 2)
  if len > 1e-4 then hx, hy = hx / len, hy / len else hx, hy = 0, 1 end
  track.route = { { x = x, y = y, z = z, hx = hx, hy = hy } }
  session.armedWp = 1
  pushRouteState()
end

-- CLOSED WHILE A SESSION IS RUNNING. Every action below mutates the route
-- buffer, and the panel's own guards once missed qualifying everywhere. One
-- wrapper pass, so a new editor action is covered by adding its name. Previews
-- and the visualise toggle are deliberately absent; so are save, load and
-- delete, which the SERVER refuses mid-session on its own (slightly different)
-- terms.
function D.closeInSession(ext)
  for _, name in ipairs({
    'editorAdd', 'editorUndo', 'editorClear', 'setFinishLine',
    'moveCheckpoint', 'removeCheckpoint', 'insertCheckpoint', 'reorderCheckpoint',
    'setCheckpointWidth', 'setCheckpointHeight', 'setCheckpointDepth',
    'setCheckpointOverride', 'setPitStallSize', 'setPointToPoint',
    'moveStartPosition', 'removeStartPosition',
    'generateStartPositions', 'respaceGrid', 'flipStartPositions',
    'setBranchSlot', 'setBranchGateSlot', 'removeBranchGate', 'setFirstCheckpoint',
    'setPitFirstCheckpoint',
    'addSector', 'setSector', 'removeSector',
    'nudgeTurn', 'nudgeLift', 'nudgeLiftHold', 'nudgeDelete',
  }) do
    local inner = ext[name]
    -- A missing name is a typo here: say so at load rather than wrap nil.
    if type(inner) ~= 'function' then
      log('E', 'raceManager', 'editor guard: no such action "' .. name .. '"')
    else
      ext[name] = function (...)
        if not edit.canConfigure() then
          editorMsg('Not while a session is running: end it first.')
          return
        end
        return inner(...)
      end
    end
  end
end

function D.init(h)
  TUNE, DERBY_TARGETS, track, branch = h.TUNE, h.DERBY_TARGETS, h.track, h.branch
  edit, marker, props, timing, session = h.edit, h.marker, h.props, h.timing, h.session
  derby, startgrid, pitstop = h.derby, h.startgrid, h.pitstop
  releaseMouse, clampWidth, clampHeight = h.releaseMouse, h.clampWidth, h.clampHeight
  clampDepth, vehiclePlacement = h.clampDepth, h.vehiclePlacement
  placeOnStartPosition, clearTrackState = h.placeOnStartPosition, h.clearTrackState
  invalidateLabels, inMultiplayer = h.invalidateLabels, h.inMultiplayer
  editorMsg, pushRouteState = h.editorMsg, h.pushRouteState
end

return D
