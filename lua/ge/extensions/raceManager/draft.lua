-- Race Manager: BeamNG's DRAFTING, on or off by the server's switch.
--
-- The game's drafting is the GE extension core_interAero: every frame it gives
-- each car a wind (veh:setWindAero) worked out from the cars around it. It
-- never asks whether a car is a ghost, so a ghost still gives and takes a tow.
-- Off: unload it, then zero the wind it left on every car (the last one sticks).
--
-- Each client runs it for its own car, so the switch is the server's: a driver
-- with it off alone loses the tow and nobody else does.
--
-- ASK isExtensionLoaded, NEVER READ extensions.core_interAero: the extensions
-- table loads whatever name is read from it. The game loads it again on every
-- level load (presetExtensions in lua/ge/main.lua), so the check runs every
-- frame while the switch is off. We put it back only if we took it out.

local D = {}
local host

local EXT = 'core_interAero'

D.on = true          -- the server's switch
D.unloaded = false   -- we took it out, so it goes back when the switch is on

function D.init(h) host = h end

local function loaded()
  return type(extensions) == 'table' and type(extensions.isExtensionLoaded) == 'function'
    and extensions.isExtensionLoaded(EXT) == true
end

local function calm()
  host.forEachVehicle(nil, function (veh)
    pcall(function () veh:setWindAero(0, 0, 0) end)
  end)
end

-- One comparison a frame while drafting is on.
function D.update()
  if D.on then
    if D.unloaded then
      D.unloaded = false
      if type(extensions) == 'table' and type(extensions.load) == 'function' then
        pcall(extensions.load, EXT)
      end
      log('I', 'raceManager', 'Drafting on: ' .. EXT .. ' loaded again')
    end
    return
  end
  if loaded() then
    pcall(extensions.unload, EXT)
    calm()
    D.unloaded = true
    log('I', 'raceManager', 'Drafting off: ' .. EXT .. ' unloaded, wind cleared on every car')
  end
end

-- The broadcast's switch. Only false turns it off: an older server sends none.
function D.sync(on)
  D.on = on ~= false
  D.update()
end

-- Leaving the server or unloading the mod: the league's rule stays behind.
function D.restore()
  D.on = true
  D.update()
end

return D
