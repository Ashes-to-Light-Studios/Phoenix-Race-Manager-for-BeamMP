-- PhoenixRM: TRACK LIMITS, inside the car: is every tire off the paved track?
--
-- raceManager/limits.lua loads this into the driver's own car while the rule is
-- on, and judges what it says. Apart from tireWear.lua, which is not in the car
-- with tires off and which a driver may switch off.

local M = {}

-- The game's ground numbers (lua/common/particles.json): 14 to 22 are dirt,
-- sand, mud, gravel, grass, ice and snow, but 17 is a sandy road. The rest is
-- hard, curbs (29) included. 4 is the tire's own rubber: the ground is then in
-- the other number.
local RUBBER = 4
local LOOSE = { [14] = true, [15] = true, [16] = true, [18] = true, [19] = true, [20] = true,
  [21] = true, [22] = true }

local off = nil   -- nil: not known yet

local function tell()
  obj:queueGameEngineLua(('if raceManager then raceManager.onTrackLimits(%d,%s) end')
    :format(objectId, tostring(off)))
end

-- One tire on hard ground is on the track. Off takes half of them down on loose
-- ground: with fewer (a jump, a car on its roof) the last answer holds.
local function updateGFX()
  local all, down = 0, 0
  for _, wd in pairs(wheels.wheels) do
    if not wd.isBroken then
      all = all + 1
      local id = wd.contactMaterialID1
      if id == RUBBER then id = wd.contactMaterialID2 end
      if id and id >= 0 and id ~= RUBBER then
        if not LOOSE[id] then
          if off ~= false then off = false; tell() end
          return
        end
        down = down + 1
      end
    end
  end
  if not off and down > 0 and down * 2 >= all then off = true; tell() end
end

M.updateGFX = updateGFX
M.onReset = function () off = nil end
M.onExtensionLoaded = tell
-- The game side asks: this reload may be one it never heard of.
M.hello = tell

return M
