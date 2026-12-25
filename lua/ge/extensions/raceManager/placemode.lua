-- PhoenixRM: PLACE MODE, moving placed gates and slots with the mouse.
--
-- From free cam, on whichever list the editor is pointed at. In the code it is
-- "nudge": the extension's state table, which the renderer reads too. Only its
-- functions are here.

local D = {}

-- What the panel calls, by name: raceManager.lua copies it onto the extension.
local M = {}
D.panel = M

-- Assigned by init. `ext` is the extension: an action called through it is
-- refused while a session is running (editor.lua, closeInSession).
local TUNE, DERBY_TARGETS, nudge, branch, edit, session, props, derby, editor, startgrid
local ext, liftAboveGround, lowerToGround, sessionRunning, pushRouteState

-- The cursor helpers are lua/ge/client/canvas.lua, reached with
-- require('client/canvas'); there is NO core_canvas global. Resolved once and
-- remembered as false: a failed require walks the whole package path.
function D.canvas()
  if nudge.cv ~= nil then return nudge.cv or nil end
  local ok, mod = pcall(require, 'client/canvas')
  nudge.cv = (ok and type(mod) == 'table' and type(mod.showCursor) == 'function')
    and mod or false
  return nudge.cv or nil
end

-- Was the cursor free when we arrived? No Lua getter exists, so this probes the
-- Canvas; nil means unknown (see D.release).
function D.cursorFree()
  local ok, on = pcall(function ()
    local c = scenetree and scenetree.findObject('Canvas')
    return c and c:isCursorOn()
  end)
  if ok and type(on) == 'boolean' then return on end
  return nil
end

-- Show or hide the cursor; lockMouse alone still frees the mouse from the
-- camera, which is the half that matters.
function D.cursor(show)
  local cv = D.canvas()
  if cv then
    local ok = pcall(function ()
      if show then cv.showCursor() else cv.hideCursor() end
    end)
    if ok then return true end
  end
  if type(lockMouse) == 'function' then
    return pcall(lockMouse, not show) and true or false
  end
  return false
end

-- Which pieces are missing, named, so a refusal says what.
function D.missing()
  local gaps = {}
  local okIm, im = pcall(function () return ui_imgui end)
  nudge.im = (okIm and type(im) == 'table' and type(im.IsMouseDown) == 'function')
    and im or nil
  if not nudge.im then gaps[#gaps + 1] = 'ui_imgui' end
  if type(cameraMouseRayCast) ~= 'function' then gaps[#gaps + 1] = 'cameraMouseRayCast' end
  if not (D.canvas() or type(lockMouse) == 'function') then
    gaps[#gaps + 1] = 'the cursor lock'
  end
  return gaps
end

function D.available()
  if nudge.ready ~= nil then return nudge.ready end
  local gaps = D.missing()
  nudge.ready = (#gaps == 0)
  if not nudge.ready then
    log('W', 'raceManager', 'Nudge mode unavailable, missing: '
      .. table.concat(gaps, ', '))
  end
  return nudge.ready
end

-- Give the mouse back, on every exit. RE-LOCK ONLY when the probe positively
-- said it was locked when we arrived: re-locking a cursor the admin already had
-- free left them unable to click anything. Unknown leaves it free.
function D.release()
  if not nudge.on then return end
  nudge.lift = nil   -- a held arrow ends with the mode
  -- Send anything un-sent, or the panel and the arena disagree.
  D.flush()
  if nudge.routeDirty then nudge.routeDirty = false; pushRouteState() end
  nudge.on, nudge.sel, nudge.dragging, nudge.list = false, nil, false, nil
  if nudge.wasFree == false then
    D.cursor(false)
    log('I', 'raceManager', 'Nudge mode off, mouse handed back to the camera')
  else
    log('I', 'raceManager', 'Nudge mode off, cursor left free (it was not ours to take)')
  end
  nudge.wasFree = nil
end

function D.set(on)
  on = on and true or false
  if on == nudge.on then return end
  if not on then D.release(); pushRouteState(); return end
  if not D.available() then
    guihooks.trigger('RaceManagerEditorMsg', {
      msg = 'Place mode cannot start, missing: ' .. table.concat(D.missing(), ', ') })
    return
  end
  nudge.on, nudge.sel, nudge.dragging = true, nil, false
  -- Recorded BEFORE the cursor is touched.
  nudge.wasFree = D.cursorFree()
  D.cursor(true)
  log('I', 'raceManager', 'Nudge mode on, mouse released from the camera')
  pushRouteState()
end

-- Nearest gate to the cursor ray by perpendicular distance to its center; not
-- behind the camera.
function D.pick(list, ray)
  if not (ray and ray.pos and ray.dir) then return nil end
  local ox, oy, oz = ray.pos.x, ray.pos.y, ray.pos.z
  local dx, dy, dz = ray.dir.x, ray.dir.y, ray.dir.z
  local dlen = math.sqrt(dx * dx + dy * dy + dz * dz)
  if dlen < 1e-6 then return nil end
  dx, dy, dz = dx / dlen, dy / dlen, dz / dlen
  local best, bestD = nil, nudge.PICK_RADIUS
  for i, wp in ipairs(list) do
    local vx, vy, vz = wp.x - ox, wp.y - oy, wp.z - oz
    local along = vx * dx + vy * dy + vz * dz
    if along > 0 then
      local px, py, pz = vx - dx * along, vy - dy * along, vz - dz * along
      local d = math.sqrt(px * px + py * py + pz * pz)
      if d < bestD then best, bestD = i, d end
    end
  end
  return best
end

-- Turn a gate in place, renormalized: a drifted heading changes the gate width.
function D.turn(wp, radians)
  if not wp then return end
  local hx, hy = tonumber(wp.hx) or 0, tonumber(wp.hy) or 1
  local c, s = math.cos(radians), math.sin(radians)
  local nx, ny = hx * c - hy * s, hx * s + hy * c
  local len = math.sqrt(nx * nx + ny * ny)
  if len < 1e-6 then return end
  wp.hx, wp.hy = nx / len, ny / len
end

-- Where the cursor ray crosses the horizontal plane at `z`. A DRAG FOLLOWS THIS,
-- not the world raycast, which jumps between ground and canopy over trees. The
-- drag moves a gate at its own height; height is the wheel's and buttons' job.
-- nil when the ray is too flat to meet the plane.
function D.planeAt(ray, z)
  if not (ray and ray.pos and ray.dir) then return nil end
  local dz = ray.dir.z
  if not dz or math.abs(dz) < 1e-4 then return nil end
  local t = (z - ray.pos.z) / dz
  if t <= 0 or t > TUNE.NUDGE_MAX_REACH * 4 then return nil end
  return ray.pos.x + ray.dir.x * t, ray.pos.y + ray.dir.y * t
end

-- Unused: kept. A drag follows planeAt.
-- Move a gate keeping its height above the ground. `newGround` is probed from
-- the gate's own height (below any canopy) by the caller; hit.z over trees is
-- the treetops.
function D.moveTo(wp, hit, ground, newGround)
  if not (wp and hit) then return end
  local lift = wp.z - (ground or wp.z)
  wp.x, wp.y = hit.x, hit.y
  wp.z = (newGround or hit.z) + lift
end

-- Heading for a clicked gate: from the gate it follows toward the new point, so
-- clicking along a road faces each gate down it. The first gate takes the
-- camera's flattened direction.
function D.headingFor(list, x, y, ray, after)
  local prev = after or list[#list]
  if prev then
    local dx, dy = x - prev.x, y - prev.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 1e-3 then return dx / len, dy / len end
  end
  if ray and ray.dir then
    local dx, dy = ray.dir.x, ray.dir.y
    local len = math.sqrt(dx * dx + dy * dy)
    if len > 1e-3 then return dx / len, dy / len end
  end
  return 0, 1
end

-- Ctrl+click: a new gate there, appended, or inserted after the selected gate.
-- Goes through the ordinary editor entry points.
function D.place(list, hit, ray)
  if not (hit and hit.pos) then return end
  local x, y = hit.pos.x, hit.pos.y
  -- The ray lands on the ground; a gate clears it like a driven one.
  local z = liftAboveGround(x, y, hit.pos.z, TUNE.GROUND_CLEAR)
  -- Headed from the gate it goes AFTER (an insert with a selection), not the
  -- last gate of the route.
  local after = (nudge.sel and edit.target ~= 'branch') and list[nudge.sel] or list[#list]
  local hx, hy = D.headingFor(list, x, y, ray, after)
  local place = { x = x, y = y, z = z, hx = hx, hy = hy }
  -- The arena is the server's: request it and draw what the broadcast returns.
  -- The selection is left alone; the new index is unknown until then.
  if DERBY_TARGETS[edit.target] then
    derby.editPlace(edit.target, place)
    nudge.dragging = false
    return
  end
  -- A branch gate belongs to a slot, not an order: always an add.
  if nudge.sel and edit.target ~= 'branch' then
    local at = nudge.sel + 1
    ext.insertCheckpoint(at, place)
    nudge.sel = at
  else
    ext.editorAdd(place)
    nudge.sel = #list
  end
  -- A new slot is the pick, alone.
  if edit.target == 'start' then startgrid.pick(nudge.sel, true, true) end
  nudge.dragging = false
  pushRouteState()
end

-- Send an arena edit ONCE, when it stops moving: a drag moves the local copy
-- every frame, and every frame to the server would be a lobby broadcast.
-- `nudge.pending` is the index that moved, which the selection may not be.
function D.flush()
  local i = nudge.pending
  nudge.pending = nil
  if not i then return end
  if not DERBY_TARGETS[edit.target] then return end
  local list = derby.editList(edit.target)
  local wp = list and list[i]
  if wp then derby.editMove(edit.target, i, wp) end
end

-- Turn the picked gate from the panel (for a mouse with no wheel). `dir` -1 or 1.
function M.nudgeTurn(dir)
  -- Only from the panel: ignore the world click this CEF click also produced.
  nudge.uiGrace = TUNE.NUDGE_UI_GRACE
  if not (nudge.on and nudge.sel and nudge.list) then return end
  local wp = nudge.list[nudge.sel]
  if not wp then return end
  local angle = (tonumber(dir) or 1) >= 0 and nudge.TURN_PER_STEP or -nudge.TURN_PER_STEP
  if edit.target == 'start' then
    startgrid.turnGroup(nudge.sel, angle)
  else
    D.turn(wp, angle)
  end
  if edit.target == 'branch' then editor.rebuild() end
  -- One discrete change: send it now.
  if DERBY_TARGETS[edit.target] then
    nudge.pending = nudge.sel
    D.flush()
  end
  pushRouteState()
end

-- Move the picked gate (or picked slots) up or down by `step`. A gate stops at
-- its ground clearance and a prop on the ground; slots go by stepSlot. Nothing
-- is sent or pushed. Returns whether it moved, and whether a slot landed.
function D.liftBy(up, step)
  local wp = nudge.sel and nudge.list and nudge.list[nudge.sel]
  if not wp then return false, false end
  if edit.target == 'start' then return startgrid.liftGroup(nudge.sel, up, step) end
  local clear = (edit.target == 'prop') and 0 or TUNE.GROUND_CLEAR
  local was = wp.z
  if up then
    wp.z = liftAboveGround(wp.x, wp.y, wp.z + step, clear)
  else
    wp.z = lowerToGround(wp.x, wp.y, wp.z, step, clear)
  end
  if edit.target == 'branch' then editor.rebuild() end
  return math.abs(wp.z - was) > 1e-6, false
end

-- Why a slot did not move, once per press or hold.
function D.liftStuck(up)
  if edit.target ~= 'start' then return end
  guihooks.trigger('RaceManagerEditorMsg', { msg = up
    and 'Start positions sit on the ground: Raise only undoes Lower'
    or 'Start positions go at most ' .. TUNE.SLOT_SINK_MAX .. ' m under the ground' })
end

-- One LIFT_STEP up or down for the picked gate, from the panel.
function M.nudgeLift(dir)
  -- Only from the panel (see nudgeTurn).
  nudge.uiGrace = TUNE.NUDGE_UI_GRACE
  if not (nudge.on and nudge.sel and nudge.list) then return end
  local up = (tonumber(dir) or 1) >= 0
  if not D.liftBy(up, TUNE.LIFT_STEP) then D.liftStuck(up) end
  if DERBY_TARGETS[edit.target] then
    nudge.pending = nudge.sel
    D.flush()
  end
  pushRouteState()
end

-- An arrow HELD on the panel: one LIFT_STEP now, then D.liftTick moves it
-- faster the longer it is held. The panel repeats this while held (a keep-alive)
-- and sends dir 0 on release. A slot lowered onto the ground stops there: going
-- under it takes another press.
function M.nudgeLiftHold(dir)
  nudge.uiGrace = TUNE.NUDGE_UI_GRACE
  dir = tonumber(dir) or 0
  local h = nudge.lift
  if dir == 0 then
    if h then D.liftEnd() end
    return
  end
  local up = dir > 0
  if h and h.up == up then h.quiet = 0; return end
  if h then D.liftEnd() end
  if not (nudge.on and nudge.sel and nudge.list) then return end
  h = { up = up, age = 0, quiet = 0, stuck = false, halt = false }
  nudge.lift = h
  local moved, landed = D.liftBy(up, TUNE.LIFT_STEP)
  if not moved then h.stuck = true; D.liftStuck(up) end
  h.halt = landed
  -- The arena hears it once, on release (as a drag).
  if DERBY_TARGETS[edit.target] then nudge.pending = nudge.sel end
  pushRouteState()
end

-- The hold is over: send what moved.
function D.liftEnd()
  nudge.lift = nil
  D.flush()
  nudge.routeDirty = false
  pushRouteState()
end

-- One frame of a held arrow. Ends itself when the panel stops repeating.
function D.liftTick(dt)
  local h = nudge.lift
  if not h then return end
  h.age, h.quiet = h.age + dt, h.quiet + dt
  if h.quiet > TUNE.LIFT_HOLD_TIMEOUT or not (nudge.sel and nudge.list) then
    D.liftEnd()
    return
  end
  if h.halt or h.age < TUNE.LIFT_HOLD_DELAY then return end
  local v = math.min(TUNE.LIFT_HOLD_SPEED
    + TUNE.LIFT_HOLD_ACCEL * (h.age - TUNE.LIFT_HOLD_DELAY), TUNE.LIFT_HOLD_MAX)
  local moved, landed = D.liftBy(h.up, v * dt)
  if moved then
    h.stuck, h.halt = false, landed
    if DERBY_TARGETS[edit.target] then nudge.pending = nudge.sel end
    nudge.routeDirty = true
  elseif not h.stuck then
    h.stuck = true
    D.liftStuck(h.up)
  end
end

-- Delete the picked gate, from the panel rather than a guessed keybind.
function M.nudgeDelete()
  -- Reached only from the panel: see the note on nudgeTurn.
  nudge.uiGrace = TUNE.NUDGE_UI_GRACE
  if not (nudge.on and nudge.sel) then return end
  local i = nudge.sel
  nudge.sel, nudge.dragging = nil, false
  if DERBY_TARGETS[edit.target] then
    derby.editRemove(edit.target, i)
    pushRouteState()
    return
  end
  if edit.target == 'start' then
    startgrid.removeGroup(i)
  else
    ext.removeCheckpoint(i)
  end
  pushRouteState()
end

-- One frame of the mode, fully guarded: a throw here takes the mod down.
function D.update(dt)
  if not nudge.on then return end
  -- Ends when its editor closes, the admin logs out or a session starts. The
  -- arena's targets need the Derby Editor open, the track's the track editor.
  local ownerOpen
  if DERBY_TARGETS[edit.target] then
    ownerOpen = derby.derbyState.editorOpen
  else
    ownerOpen = edit.open
  end
  if not (ownerOpen and session.isAdmin) or sessionRunning() then
    D.release()
    return
  end
  local im = nudge.im
  if not im then return end
  -- Never steal a click meant for a UI panel.
  local wantsUi = false
  pcall(function () wantsUi = im.GetIO().WantCaptureMouse end)
  -- A panel press cannot become a drag (the grace may arrive a frame late; a
  -- drag needs several frames of held movement anyway).
  if nudge.uiGrace > 0 then
    nudge.uiGrace = nudge.uiGrace - 1
    nudge.dragging = false
    nudge.grabX, nudge.grabY = nil, nil
  end

  local list = editor.activeRoute()
  nudge.list = list
  -- A held panel arrow (its uiGrace keeps the press from picking or dragging).
  D.liftTick(tonumber(dt) or 0)
  local ray, hit
  pcall(function () ray = getCameraMouseRay() end)
  pcall(function () hit = cameraMouseRayCast(false) end)

  local down, held, up = false, false, false
  pcall(function ()
    down = im.IsMouseClicked(0)
    held = im.IsMouseDown(0)
    up   = im.IsMouseReleased(0)
  end)

  local ctrl, shift = false, false
  pcall(function ()
    local io_ = im.GetIO()
    ctrl, shift = io_.KeyCtrl == true, io_.KeyShift == true
  end)

  -- Ctrl+click PLACES, checked first so one click never places and then drags.
  if down and ctrl and not wantsUi then
    D.place(list, hit, ray)
    return
  end

  -- A click that picks nothing keeps the selection: a panel press arrives here
  -- as a world click too, and clearing on a miss greyed out the buttons.
  if down and not wantsUi and nudge.uiGrace <= 0 then
    local picked = D.pick(list, ray)
    local grid = edit.target == 'start'
    if grid and shift and picked then
      -- Shift+click adds a grid slot to the group or takes it out. No drag.
      startgrid.pick(picked, nil)
      if branch.gridTool.picked[list[picked]] then nudge.sel = picked end
      startgrid.syncSel()
      picked = nil
      pushRouteState()
    elseif grid and picked then
      -- A slot outside the group starts a new one; inside, the group is held.
      if not branch.gridTool.picked[list[picked]] then startgrid.pick(picked, true, true) end
      nudge.sel = picked
      pushRouteState()
    elseif picked and picked ~= nudge.sel then
      nudge.sel = picked
      pushRouteState()
    end
    nudge.dragging = picked ~= nil
    -- Where the cursor was at the grab. A drag moves the gate BY the cursor's
    -- travel, never TO the ray hit (it passes through the gate to the ground
    -- behind, which teleported gates under the map; a click is several frames).
    local wpSel = picked and list[picked]
    if wpSel then
      -- The drag plane stays at the grab height: a slot reseated on the ground
      -- mid-drag would otherwise move the plane, and the plane the slot.
      nudge.grabZ = wpSel.z
      nudge.grabX, nudge.grabY = D.planeAt(ray, wpSel.z)
      nudge.lifts = grid and startgrid.groupLifts(startgrid.groupOf(picked)) or nil
    else
      nudge.grabX, nudge.grabY = nil, nil
    end
  end
  if up then
    nudge.dragging = false
    nudge.grabX, nudge.grabY = nil, nil
    nudge.lifts = nil
    -- A drag ending is when the arena's owner is told.
    D.flush()
  end

  local wp = nudge.sel and list[nudge.sel]
  if not wp then
    if nudge.sel ~= nil then
      nudge.sel, nudge.dragging = nil, false
      pushRouteState()
    end
    nudge.dragging = false
    return
  end

  -- No early returns: the scroll handling shares this frame. A drag is purely
  -- horizontal on the plane at the grab height; the floor can only lift a gate
  -- out of a hill, and a grid slot keeps its height over the ground.
  if nudge.dragging and held and nudge.grabX then
    local cx, cy = D.planeAt(ray, nudge.grabZ or wp.z)
    if cx then
      local dx, dy = cx - nudge.grabX, cy - nudge.grabY
      local d2 = dx * dx + dy * dy
      if d2 > TUNE.NUDGE_MAX_REACH * TUNE.NUDGE_MAX_REACH then
        -- The plane crossing shot off past the horizon: re-anchor, do not apply.
        nudge.grabX, nudge.grabY = cx, cy
      elseif d2 >= TUNE.NUDGE_DRAG_MIN * TUNE.NUDGE_DRAG_MIN then
        nudge.grabX, nudge.grabY = cx, cy
        -- A gate dragged into rising ground lifts only. A prop follows it.
        if edit.target == 'start' then
          startgrid.dragGroup(nudge.sel, dx, dy, nudge.lifts)
        elseif edit.target == 'prop' then
          wp.x, wp.y = wp.x + dx, wp.y + dy
          props.seat(wp)
        else
          wp.x, wp.y = wp.x + dx, wp.y + dy
          wp.z = liftAboveGround(wp.x, wp.y, wp.z, TUNE.GROUND_CLEAR)
        end
        if edit.target == 'branch' then editor.rebuild() end
        if edit.target == 'start' then branch.gridTool.generated = false end
        -- Noted, not sent: D.flush sends it on release.
        if DERBY_TARGETS[edit.target] then nudge.pending = nudge.sel end
        nudge.routeDirty = true
      end
    end
  end
  -- The world draws the local copy every frame; the panel hears a drag or a
  -- held arrow every few frames and once more when it ends.
  if nudge.routeDirty then
    nudge.pushIn = (nudge.pushIn or 0) - 1
    if nudge.pushIn <= 0 or not (nudge.dragging or nudge.lift) then
      nudge.routeDirty, nudge.pushIn = false, TUNE.NUDGE_PUSH_FRAMES
      pushRouteState()
    end
  end

  -- Scroll turns the selected gate; SHIFT+SCROLL raises and lowers it, the only
  -- control that moves a gate vertically (the size sliders set its extent, not
  -- its position, and cannot dig a buried gate out). A picked grid group turns
  -- and lifts as one block.
  local wheel = 0
  pcall(function () wheel = im.GetIO().MouseWheel or 0 end)
  if wheel ~= 0 and not wantsUi then
    if shift then
      -- The arrows' step; floored as they are (D.liftBy).
      if not D.liftBy(wheel > 0, math.abs(wheel) * TUNE.LIFT_STEP) then
        D.liftStuck(wheel > 0)
      end
    elseif edit.target == 'start' then
      startgrid.turnGroup(nudge.sel, wheel * nudge.TURN_PER_STEP)
    else
      D.turn(wp, wheel * nudge.TURN_PER_STEP)
    end
    if edit.target == 'branch' then editor.rebuild() end
    pushRouteState()
  end
end

-- Console: dump(raceManager.nudgeStatus()). Why Place mode will not turn on.
function M.nudgeStatus()
  local gaps = D.missing()
  return {
    on          = nudge.on,
    selected    = nudge.sel,
    usable      = #gaps == 0,
    missing     = gaps,
    imgui       = nudge.im ~= nil,
    rayCast     = type(cameraMouseRayCast) == 'function',
    mouseRay    = type(getCameraMouseRay) == 'function',
    canvas      = D.canvas() ~= nil,
    lockMouse   = type(lockMouse) == 'function',
    -- nil: no isCursorOn to ask, so leaving the mode leaves the cursor free.
    cursorProbe = D.cursorFree(),
    cursorWasFree = nudge.wasFree,
    editorOpen  = edit.open,
    isAdmin     = session.isAdmin,
  }
end

function M.setNudgeMode(on)
  D.set(on == true or on == 'true')
end

function D.init(h)
  TUNE, DERBY_TARGETS, nudge, branch = h.TUNE, h.DERBY_TARGETS, h.nudge, h.branch
  edit, session, props, derby, editor = h.edit, h.session, h.props, h.derby, h.editor
  startgrid, ext, liftAboveGround = h.startgrid, h.ext, h.liftAboveGround
  lowerToGround, sessionRunning = h.lowerToGround, h.sessionRunning
  pushRouteState = h.pushRouteState
end

return D
