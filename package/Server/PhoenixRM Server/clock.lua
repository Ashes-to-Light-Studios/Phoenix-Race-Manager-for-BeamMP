-- PhoenixRM: A SESSION'S CLOCK: the real seconds from one tick to the next, for
-- a race (main.lua), a derby and a drag pass.
--
-- TICKS ARE NOT TIME. BeamMP starts an event timer again from when it noticed it
-- was due, so one set to 100 ms fires about every 110, and counting them loses
-- a tenth of the time.
--
-- NOTHING GLOBAL AT FILE SCOPE: BeamMP runs every .lua in the plugin folder on
-- its own too.

local M = {}

-- The longest step, in seconds; a longer stall counts as this. A car that
-- crossed the line in one is heard after it, so the whole stall could make an
-- honest lap look too quick (lapTimeSlack, 5), and it would run a countdown out
-- in one tick.
M.LONGEST = 2

-- For something ticked every `ms`: start() where its time goes to 0, step() on
-- every tick.
function M.new(ms)
  local fixed = ms / 1000
  local clock, timer, last = {}, nil, nil

  local function read()
    local ok, t = pcall(function () return timer:GetCurrent() end)
    return ok and type(t) == 'number' and t or nil
  end

  -- A new timer every time: GetCurrent is a 32-bit float, too coarse for a tick
  -- once a server has been up for some days.
  function clock.start()
    local ok, t = pcall(function () return MP.CreateTimer() end)
    timer = ok and t or nil
    last = read()
  end

  -- The fixed step where there is no timer (os.time only has whole seconds), and
  -- for a reading that did not go forward: on Linux the clock can be set back.
  function clock.step()
    local was, now = last, read()
    last = now
    if not was or not now or now <= was then return fixed end
    return math.min(now - was, M.LONGEST)
  end

  return clock
end

return M
