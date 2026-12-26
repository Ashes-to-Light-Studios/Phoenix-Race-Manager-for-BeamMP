-- PhoenixRM: THE START GRID in the track editor.
--
-- Placing, generating, turning and moving the grid's slots, one or several at
-- once, and keeping each on the ground. The slots are track.startPositions; what
-- was generated and what is picked is branch.gridTool, which the renderer reads.
-- No slot carries a direction: it points the car, and Flip splits a head-on field.

local D = {}

-- What the panel calls, by name: raceManager.lua copies it onto the extension.
local M = {}
D.panel = M

-- Assigned by init. `ext` is the extension: an action called through it is
-- refused while a session is running (editor.lua, closeInSession).
local TUNE, track, branch, edit, nudge, session, ext, turnPlace, groundAt
local vehiclePlacement, placeOnStartPosition, pushRouteState

-- --- Start position editing -------------------------------------------------
-- Placed slots stay editable: move one to where the car is standing now, or
-- drop it and let the rest of the grid close up.
function M.moveStartPosition(index)
  index = math.floor(tonumber(index) or 0)
  if not track.startPositions[index] then
    log('W', 'raceManager', 'moveStartPosition: no start position at ' .. tostring(index))
    return
  end
  local place = vehiclePlacement()
  if not place then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Get in a vehicle first' })
    return
  end
  D.floorSlot(place)
  local picked = branch.gridTool.picked
  if picked[track.startPositions[index]] then picked[place] = true end
  track.startPositions[index] = place
  -- Hand-placed now: the grid sliders let go of it.
  branch.gridTool.generated = false
  pushRouteState()
  log('I', 'raceManager', 'Start position ' .. index .. ' moved to the current vehicle')
end

function M.removeStartPosition(index)
  index = math.floor(tonumber(index) or 0)
  if not track.startPositions[index] then return end
  table.remove(track.startPositions, index)
  if session.gridSlot and session.gridSlot > #track.startPositions then session.gridSlot = nil end
  branch.gridTool.generated = false
  pushRouteState()
end

-- Preview: stand the car on a placed slot so the creator can check spacing
-- without starting a race. Never freezes - this is an editor convenience.
function M.previewStartPosition(index)
  index = math.floor(tonumber(index) or 0)
  local sp = track.startPositions[index]
  if not sp then return end
  if not placeOnStartPosition(sp) then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Could not move the vehicle' })
  end
end

-- --- Building a grid without driving it -------------------------------------

-- --- Keeping a slot out of the ground ---------------------------------------
-- A slot is drawn, and a car dropped, as a LEVEL box START_SLOT_LEN by
-- START_SLOT_WIDE. On a hill or a banking the centre can clear the ground with
-- one end in it, so every slot height here is taken over the whole footprint.

-- The ground at (x, y) near height `z`: the first surface down from
-- SLOT_PROBE_UP above it, else groundAt's search.
function D.groundNear(x, y, z)
  if type(castRayStatic) == 'function' then
    local from = z + TUNE.SLOT_PROBE_UP
    local reach = TUNE.SLOT_PROBE_UP + TUNE.GROUND_PROBE_DOWN
    local ok, dist = pcall(castRayStatic, vec3(x, y, from), vec3(0, 0, -1), reach)
    if ok and type(dist) == 'number' and dist < reach then return from - dist end
  end
  return groundAt(x, y, z)
end

-- The ground at (x1, y1), walked to from (x0, y0) where it is g0, a step at a
-- time: one probe from far away starts under a climb and misses it. g0 when
-- nothing is found.
function D.groundToward(x0, y0, g0, x1, y1)
  local dx, dy = x1 - x0, y1 - y0
  local n = math.ceil(math.sqrt(dx * dx + dy * dy) / TUNE.SLOT_PROBE_STEP)
  if n < 1 then n = 1 end
  local g = g0
  for s = 1, n do
    g = D.groundNear(x0 + dx * s / n, y0 + dy * s / n, g) or g
  end
  return g
end

-- The highest ground under a slot's footprint (centre and corners) probed near
-- `z`, and the ground at its centre. nil, nil with no ground found.
function D.footGround(sp, z)
  local fx, fy = sp.hx or 0, sp.hy or 1
  local rx, ry = fy, -fx
  local hl, hw = TUNE.START_SLOT_LEN * 0.5, TUNE.START_SLOT_WIDE * 0.5
  local mid = D.groundNear(sp.x, sp.y, z)
  local top = mid
  for sf = -1, 1, 2 do
    for sr = -1, 1, 2 do
      local g = D.groundNear(sp.x + fx * sf * hl + rx * sr * hw,
                                  sp.y + fy * sf * hl + ry * sr * hw, z)
      if g and (not top or g > top) then top = g end
    end
  end
  return top, mid
end

-- A slot's height off the highest ground under it, held to its band: 0 on the
-- ground, down to -SLOT_SINK_MAX when lowered by hand. A floating slot reads 0,
-- so its next move puts it on the ground.
function D.bandLift(lift)
  return math.min(math.max(tonumber(lift) or 0, -TUNE.SLOT_SINK_MAX), 0)
end

function D.slotLift(sp)
  local top = D.footGround(sp, sp.z)
  if not top then return 0 end
  return D.bandLift(sp.z - top)
end

-- Stand a slot `lift` off the highest ground under it, probed near `z` (its
-- own height by default). Left where it is when no ground is found.
function D.seatSlot(sp, lift, z)
  local top = D.footGround(sp, z or sp.z)
  if top then sp.z = top + D.bandLift(lift) end
end

-- Hold a slot to its band where it stands: a floating one comes down onto the
-- ground, a buried one up to SLOT_SINK_MAX under it.
function D.floorSlot(sp)
  D.seatSlot(sp, D.slotLift(sp))
end

-- Raise or lower a slot by `step`. Down lands a floating slot on the ground
-- first, then sinks it a step at a time; up never lifts it off the ground (a
-- car lands on the ground under a floating slot anyway). Free with no ground.
-- Returns whether it moved, and whether it just landed on the ground.
function D.stepSlot(sp, step, up)
  step = math.abs(step)
  local was = sp.z
  local top = D.footGround(sp, sp.z)
  if not top then
    sp.z = up and (sp.z + step) or (sp.z - step)
    return true, false
  end
  local lo = top - TUNE.SLOT_SINK_MAX
  if up then
    sp.z = math.max(math.min(sp.z + step, math.max(top, sp.z)), lo)
  elseif sp.z > top + 1e-3 then
    sp.z = top
    return true, true
  else
    -- A slot already past the band (an old layout) is not sunk further.
    sp.z = math.max(sp.z - step, math.min(lo, sp.z))
  end
  return math.abs(sp.z - was) > 1e-6, false
end

-- Lay N slots back down an anchor's heading, `width` abreast, each row CENTERED
-- on the anchor (so changing the width does not walk the grid sideways).
-- `stagger` is the gap between adjacent cars across a row.
function D.layOutGrid(anchor, count, spacing, stagger, width, replace)
  local fx, fy = anchor.hx, anchor.hy
  local rx, ry = fy, -fx        -- the right-hand perpendicular
  width = math.floor(tonumber(width) or 2)
  if width < 1 then width = 1 end
  if width > TUNE.GRID_MAX_WIDTH then width = TUNE.GRID_MAX_WIDTH end
  if replace then track.startPositions = {} end
  local mid = (width - 1) * 0.5
  -- Every slot stands on the highest ground under its own footprint, probed
  -- from the anchor's height, so no corner is under the map (a flat plane
  -- through a hill buries rows; a bridge grid stays on the deck). The anchor's
  -- z is a car's ref node or a slot, so no offset is taken from it.
  local _, under = D.footGround(anchor, anchor.z)
  -- Walked to from the slot a row ahead in the same column, so a climb or a
  -- banking away from the anchor is followed rather than probed from below.
  local ahead = {}
  local base = { x = anchor.x, y = anchor.y, g = under or anchor.z }
  for i = 0, count - 1 do
    local row  = math.floor(i / width)
    local col  = i % width
    local back = row * spacing
    local side = (col - mid) * stagger
    local x = anchor.x - fx * back + rx * side
    local y = anchor.y - fy * back + ry * side
    local from = ahead[col] or base
    local g = D.groundToward(from.x, from.y, from.g, x, y)
    local sp = { x = x, y = y, z = g, hx = fx, hy = fy }
    D.seatSlot(sp, 0)
    ahead[col] = { x = x, y = y, g = g }
    track.startPositions[#track.startPositions + 1] = sp
  end
end

-- Generate start positions. `from` names a placed slot to anchor on (its
-- heading too), else the car. NOT M.generateGrid: that later definition forms
-- the race grid, and last-assignment-wins erased this one.
function M.generateStartPositions(count, spacing, stagger, from, width)
  count   = math.floor(tonumber(count) or 0)
  spacing = tonumber(spacing) or 8
  stagger = tonumber(stagger) or 6
  width   = math.floor(tonumber(width) or 2)
  if width < 1 then width = 1 end
  if width > TUNE.GRID_MAX_WIDTH then width = TUNE.GRID_MAX_WIDTH end
  if count < 1 then return end
  if count > 60 then count = 60 end

  local anchor, replace
  local slot = math.floor(tonumber(from) or 0)
  if track.startPositions[slot] then
    -- Rebuild the grid from an existing slot, keeping everything before it.
    local sp = track.startPositions[slot]
    anchor = { x = sp.x, y = sp.y, z = sp.z, hx = sp.hx, hy = sp.hy }
    for i = #track.startPositions, slot, -1 do table.remove(track.startPositions, i) end
    replace = false
  else
    anchor = vehiclePlacement()
    if not anchor then
      guihooks.trigger('RaceManagerEditorMsg', { msg = 'Get in a vehicle first' })
      return
    end
    replace = false
  end

  D.layOutGrid(anchor, count, spacing, stagger, width, replace)
  -- Remembered for the sliders.
  branch.gridTool.generated = true
  branch.gridTool.anchor    = anchor
  branch.gridTool.count     = count
  branch.gridTool.spacing   = spacing
  branch.gridTool.stagger   = stagger
  branch.gridTool.width     = width
  pushRouteState()
  guihooks.trigger('RaceManagerEditorMsg', {
    msg = 'Generated ' .. count .. ' start positions, ' .. width .. ' abreast ('
      .. spacing .. 'm between rows, ' .. stagger .. 'm across)',
  })
  log('I', 'raceManager', 'Generated ' .. count .. ' start positions, '
    .. width .. ' abreast')
end

-- Re-lay the generated grid (the sliders). Only the slots it built; a hand-built
-- grid is never respaced.
function M.respaceGrid(spacing, stagger, width)
  if not branch.gridTool.generated or not branch.gridTool.anchor then return end
  spacing = tonumber(spacing) or branch.gridTool.spacing
  stagger = tonumber(stagger) or branch.gridTool.stagger
  width   = math.floor(tonumber(width) or branch.gridTool.width)
  if spacing < 1 then spacing = 1 end
  if spacing > 60 then spacing = 60 end
  if stagger < 0 then stagger = 0 end
  if stagger > 30 then stagger = 30 end
  if width < 1 then width = 1 end
  if width > TUNE.GRID_MAX_WIDTH then width = TUNE.GRID_MAX_WIDTH end
  -- The generator owns the last `count` slots.
  local keep = #track.startPositions - branch.gridTool.count
  if keep < 0 then keep = 0 end
  -- Headings survive the move: on a head-on grid the way a car faces is the
  -- only thing saying which direction it races.
  -- So do picks: the slots are new tables after this.
  local picked = branch.gridTool.picked
  local held = {}
  for i = keep + 1, #track.startPositions do
    local sp = track.startPositions[i]
    held[i - keep] = sp and { hx = sp.hx, hy = sp.hy, picked = picked[sp] } or nil
  end
  for i = #track.startPositions, keep + 1, -1 do table.remove(track.startPositions, i) end
  D.layOutGrid(branch.gridTool.anchor, branch.gridTool.count,
    spacing, stagger, width, false)
  for i = 1, branch.gridTool.count do
    local sp, was = track.startPositions[keep + i], held[i]
    if sp and was and was.hx and was.hy then
      -- Laid out square to the anchor: a slot turned off that axis has a
      -- different footprint, so it is floored again on its own.
      local skew = math.abs(was.hx * sp.hy - was.hy * sp.hx) > 1e-3
      sp.hx, sp.hy = was.hx, was.hy
      if skew then D.floorSlot(sp) end
    end
    if sp and was and was.picked then picked[sp] = true end
  end
  -- Headings follow the slot, not the row, when the width re-flows them.
  branch.gridTool.spacing = spacing
  branch.gridTool.stagger = stagger
  branch.gridTool.width   = width
  pushRouteState()
end

-- Turn a range of grid slots around: a head-on grid from one generated block.
function M.flipStartPositions(from, to)
  from = math.floor(tonumber(from) or 1)
  to   = math.floor(tonumber(to) or #track.startPositions)
  if from < 1 then from = 1 end
  if to > #track.startPositions then to = #track.startPositions end
  local n = 0
  for i = from, to do
    local sp = track.startPositions[i]
    if sp then
      sp.hx, sp.hy = -(sp.hx or 0), -(sp.hy or 1)
      n = n + 1
    end
  end
  pushRouteState()
  guihooks.trigger('RaceManagerEditorMsg', { msg = 'Turned ' .. n .. ' start position(s) around' })
end

-- --- Moving several slots at once -------------------------------------------
-- Picked from the panel's ticks or shift+click in Place mode. Every edit Place
-- mode makes to a picked slot is made to all of them, as one rigid block.

-- The picked slots in grid order, as { i, sp }.
function D.pickedSlots()
  local picked, out = branch.gridTool.picked, {}
  for i, sp in ipairs(track.startPositions) do
    if picked[sp] then out[#out + 1] = { i = i, sp = sp } end
  end
  return out
end

-- The same as slot numbers, for the panel.
function D.pickedIndices()
  local out = {}
  for _, m in ipairs(D.pickedSlots()) do out[#out + 1] = m.i end
  return out
end

-- What an edit to slot `i` moves: the picked group when `i` is in it, else `i`.
function D.groupOf(i)
  local sp = track.startPositions[i]
  if not sp then return {} end
  if branch.gridTool.picked[sp] then return D.pickedSlots() end
  return { { i = i, sp = sp } }
end

-- Each member's height over its ground, taken BEFORE a move.
function D.groupLifts(members)
  local lifts = {}
  for _, m in ipairs(members) do lifts[m.sp] = D.slotLift(m.sp) end
  return lifts
end

-- Place mode's handle stays on a picked slot: the one it was on, else the first.
function D.syncSel()
  if not (nudge.on and edit.target == 'start') then return end
  local cur = nudge.sel and track.startPositions[nudge.sel]
  if cur and branch.gridTool.picked[cur] then return end
  local first = D.pickedSlots()[1]
  nudge.sel = first and first.i or nil
  nudge.dragging = false
end

-- `on` true/false sets slot `i`, nil toggles it. `only` drops every other pick.
function D.pick(i, on, only)
  local sp = track.startPositions[i]
  if not sp then return end
  local picked = branch.gridTool.picked
  if only then
    for k in pairs(picked) do picked[k] = nil end
  end
  if on == nil then on = not picked[sp] end
  picked[sp] = on or nil
end

-- Slide the group BY (dx, dy), each slot keeping its height over the ground
-- under it, so a block dragged over a crest neither buries nor floats.
function D.dragGroup(i, dx, dy, lifts)
  for _, m in ipairs(D.groupOf(i)) do
    local sp = m.sp
    local lift = lifts and lifts[sp] or D.slotLift(sp)
    sp.x, sp.y = sp.x + dx, sp.y + dy
    D.seatSlot(sp, lift)
  end
end

-- Turn the group about its centre, positions and headings together. One slot
-- turns in place; its footprint still moves, so it is reseated too.
function D.turnGroup(i, radians)
  local members = D.groupOf(i)
  if #members == 0 then return end
  local lifts = D.groupLifts(members)
  local cx, cy = 0, 0
  for _, m in ipairs(members) do cx, cy = cx + m.sp.x, cy + m.sp.y end
  cx, cy = cx / #members, cy / #members
  local c, s = math.cos(radians), math.sin(radians)
  for _, m in ipairs(members) do
    local sp = m.sp
    local ox, oy = sp.x - cx, sp.y - cy
    sp.x, sp.y = cx + ox * c - oy * s, cy + ox * s + oy * c
    turnPlace(sp, radians)
    D.seatSlot(sp, lifts[sp])
  end
  if #members > 1 then branch.gridTool.generated = false end
end

-- Raise or lower the group, each slot against its own ground (stepSlot).
-- Returns whether any slot moved, and whether any landed on the ground.
function D.liftGroup(i, up, step)
  local moved, landed = false, false
  for _, m in ipairs(D.groupOf(i)) do
    local mv, ld = D.stepSlot(m.sp, step, up)
    moved, landed = moved or mv, landed or ld
    -- Mid-drag, the drag would put the old height back on its next frame.
    if nudge.lifts then nudge.lifts[m.sp] = D.slotLift(m.sp) end
  end
  return moved, landed
end

-- Delete the group, last first so the indices still name the right slots.
function D.removeGroup(i)
  local members = D.groupOf(i)
  for k = #members, 1, -1 do ext.removeStartPosition(members[k].i) end
end

-- The panel's tick on slot `index`: `on` true/false, or nil to toggle.
function M.pickStartPosition(index, on)
  -- A panel press is a world click too (see nudgeTurn).
  nudge.uiGrace = TUNE.NUDGE_UI_GRACE
  index = math.floor(tonumber(index) or 0)
  if on ~= nil then on = (on == true or on == 'true') end
  D.pick(index, on)
  local sp = track.startPositions[index]
  -- A tick in Place mode hands the mouse that slot.
  if sp and branch.gridTool.picked[sp] and nudge.on and edit.target == 'start' then
    nudge.sel, nudge.dragging = index, false
  end
  D.syncSel()
  pushRouteState()
end

-- Pick every slot, or none.
function M.pickAllStartPositions(on)
  nudge.uiGrace = TUNE.NUDGE_UI_GRACE
  on = (on == true or on == 'true')
  local picked = branch.gridTool.picked
  for k in pairs(picked) do picked[k] = nil end
  if on then
    for _, sp in ipairs(track.startPositions) do picked[sp] = true end
  end
  D.syncSel()
  pushRouteState()
end

-- Move the picked slots as one block so the first of them lands where the car
-- is, turned to face the way it faces. Each keeps its height over the ground.
function M.movePickedStartPositions()
  nudge.uiGrace = TUNE.NUDGE_UI_GRACE
  local members = D.pickedSlots()
  if #members == 0 then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Pick the slots to move first' })
    return
  end
  local place = vehiclePlacement()
  if not place then
    guihooks.trigger('RaceManagerEditorMsg', { msg = 'Get in a vehicle first' })
    return
  end
  local lead = members[1].sp
  local turn = math.atan2(place.hy, place.hx) - math.atan2(lead.hy or 1, lead.hx or 0)
  local c, s = math.cos(turn), math.sin(turn)
  local lifts = D.groupLifts(members)
  local lx, ly = lead.x, lead.y
  -- Every slot's ground is walked to from the car's, not probed from wherever
  -- the block used to be: that can be a hill away.
  local ground = groundAt(place.x, place.y, place.z) or (place.z - TUNE.GROUND_CLEAR)
  for _, m in ipairs(members) do
    local sp = m.sp
    local ox, oy = sp.x - lx, sp.y - ly
    sp.x, sp.y = place.x + ox * c - oy * s, place.y + ox * s + oy * c
    turnPlace(sp, turn)
    local g = D.groundToward(place.x, place.y, ground, sp.x, sp.y)
    sp.z = g + lifts[sp]
    D.seatSlot(sp, lifts[sp])
  end
  branch.gridTool.generated = false
  pushRouteState()
  guihooks.trigger('RaceManagerEditorMsg', {
    msg = 'Moved ' .. #members .. ' start position(s) to your car' })
  log('I', 'raceManager', 'Moved ' .. #members .. ' picked start positions to the current vehicle')
end

function D.init(h)
  TUNE, track, branch, edit, nudge = h.TUNE, h.track, h.branch, h.edit, h.nudge
  session, ext, turnPlace, groundAt = h.session, h.ext, h.turnPlace, h.groundAt
  vehiclePlacement, placeOnStartPosition = h.vehiclePlacement, h.placeOnStartPosition
  pushRouteState = h.pushRouteState
end

return D
