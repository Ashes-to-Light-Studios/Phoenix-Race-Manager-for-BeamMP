-- Headless test for the tire heat model
-- (lua/vehicle/extensions/raceManager/tireThermals.lua): the math alone, on a
-- lap logged in the game (docs/TIRE_MODEL.md) and lockups made up here. The
-- car's side of it is in tire_wear_test.
--
-- The figures checked are the ones the constants were set to reach.
--
-- Run from the repo root: lua5.3 tests/tire_thermals_test.lua

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end
local function near(a, b, eps) return type(a) == 'number' and math.abs(a - b) < (eps or 1e-3) end

local T = dofile('lua/vehicle/extensions/raceManager/tireThermals.lua')
local K = T.K
local AIR = 20

-- A 68 s lap of Hirochi Raceway's short circuit in a Bruckell Bastion Sport GT,
-- driven hard enough to slide the fronts in every corner: the left tires, a row a
-- second. { slip W, load N, speed m/s, transfer, camber degrees, brake C }.
local LAP = {
  FL = {
    { 4214, 5432, 9.9, 0.00, 0.5, 237 }, { 3794, 5222, 14.4, -0.05, -0.3, 235 }, { 878, 4535, 18.5, 0.01, 0.3, 234 },
    { 176, 5043, 23.7, 0.06, 0.1, 231 }, { 892, 6172, 28.1, 0.18, -0.4, 229 }, { 8, 5436, 31.3, 0.05, -0.0, 226 },
    { 11, 4959, 34.7, -0.06, -0.1, 222 }, { 2854, 4854, 37.0, -0.03, 0.1, 219 }, { 5747, 6575, 33.9, -0.02, -0.9, 226 },
    { 34951, 5925, 24.0, -0.23, 2.5, 244 }, { 24975, 2521, 20.7, -0.60, 4.6, 257 }, { 38113, 2741, 19.9, -0.55, 6.5, 258 },
    { 39576, 2794, 20.8, -0.55, 6.4, 256 }, { 18175, 2708, 25.0, -0.56, 2.3, 253 }, { 5116, 6036, 29.7, 0.08, -0.2, 250 },
    { 3098, 3134, 31.9, -0.43, 0.2, 247 }, { 80920, 8912, 28.7, 0.45, -3.2, 244 }, { 95203, 9445, 27.4, 0.58, -3.3, 242 },
    { 10526, 5995, 28.5, 0.18, 1.1, 240 }, { 7316, 6547, 28.1, -0.11, -2.3, 239 }, { 9896, 7877, 27.8, 0.49, -0.6, 239 },
    { 14585, 5249, 26.9, -0.08, 1.6, 240 }, { 46479, 3036, 19.3, -0.52, 6.9, 240 }, { 44978, 3845, 13.6, -0.46, 7.5, 238 },
    { 14552, 2274, 15.4, -0.60, 4.4, 236 }, { 5651, 4033, 19.4, -0.29, 0.4, 234 }, { 12906, 2780, 20.6, -0.55, 1.9, 232 },
    { 27809, 3009, 22.0, -0.57, 3.3, 230 }, { 7868, 3818, 24.5, -0.41, -1.0, 227 }, { 4670, 4099, 26.5, -0.28, 0.3, 225 },
    { 339, 4020, 30.3, -0.22, -0.2, 223 }, { 60, 5601, 33.9, 0.06, -0.4, 220 }, { 7, 5026, 37.1, -0.02, -0.3, 217 },
    { 12, 5595, 39.7, 0.03, -0.6, 213 }, { 75, 5819, 42.2, 0.08, -0.5, 210 }, { 20351, 7542, 34.7, 0.01, -1.3, 218 },
    { 992, 6123, 31.8, -0.06, -0.9, 248 }, { 1303, 4186, 31.9, -0.27, -0.2, 257 }, { 18362, 2241, 32.9, -0.60, 1.7, 255 },
    { 39958, 2996, 30.7, -0.51, 2.1, 252 }, { 50309, 3272, 27.1, -0.51, 5.3, 249 }, { 72198, 4353, 19.6, -0.39, 5.9, 246 },
    { 57959, 4996, 13.7, -0.25, -0.3, 243 }, { 39374, 4875, 9.8, -0.25, -1.2, 241 }, { 9801, 4596, 8.5, -0.22, -1.3, 239 },
    { 1292, 5793, 11.4, 0.13, -0.7, 238 }, { 444, 5704, 16.3, 0.13, -0.4, 237 }, { 299, 4685, 21.0, -0.06, 0.0, 236 },
    { 938, 3998, 25.8, -0.22, -0.0, 233 }, { 659, 4129, 29.3, -0.21, -0.1, 231 }, { 12851, 8093, 28.7, 0.24, -1.7, 232 },
    { 9687, 8811, 28.1, 0.48, -1.5, 237 }, { 102265, 9651, 24.8, 0.58, -4.1, 236 }, { 32478, 8128, 26.0, 0.40, -1.5, 235 },
    { 31859, 8565, 24.9, 0.36, -1.9, 238 }, { 5037, 6922, 27.8, 0.28, -0.1, 241 }, { 2543, 5775, 30.3, 0.13, -0.5, 240 },
    { 1220, 5392, 33.4, 0.07, -0.4, 237 }, { 48430, 9644, 30.6, 0.35, -2.9, 238 }, { 111332, 10156, 23.0, 0.50, -4.6, 248 },
    { 104700, 11002, 18.8, 0.47, -5.2, 252 }, { 45083, 9802, 19.3, 0.59, -2.3, 252 }, { 4409, 8132, 21.6, 0.43, -0.9, 256 },
    { 48774, 9192, 24.1, 0.45, -3.1, 256 }, { 130000, 9252, 13.1, 0.46, -4.6, 256 }, { 80938, 8090, 21.9, 0.48, -3.5, 258 },
    { 100329, 8336, 7.0, 0.31, -4.3, 258 }, { 45983, 5027, 2.1, -0.13, -4.1, 257 },
  },
  RL = {
    { 4036, 5668, 11.3, 0.05, -2.0, 184 }, { 4455, 6230, 15.2, 0.08, -2.5, 182 }, { 6883, 6070, 19.7, 0.10, -2.1, 181 },
    { 5531, 6013, 25.0, 0.05, -2.3, 179 }, { 2868, 6218, 28.9, 0.13, -2.3, 177 }, { 3666, 5738, 32.4, 0.06, -1.9, 175 },
    { 2696, 5314, 35.8, -0.03, -2.1, 172 }, { 1721, 4909, 38.3, -0.02, -1.7, 169 }, { 125, 3506, 34.4, -0.02, -1.1, 172 },
    { 7179, 2075, 23.0, -0.34, -0.5, 181 }, { 10245, 1641, 22.1, -0.62, -0.6, 191 }, { 6985, 2827, 26.1, -0.46, -1.1, 191 },
    { 9339, 2614, 27.7, -0.52, -1.1, 189 }, { 8986, 2828, 28.9, -0.50, -1.4, 186 }, { 12637, 6076, 31.4, 0.08, -2.2, 184 },
    { 6432, 3325, 33.3, -0.39, -1.5, 181 }, { 7826, 5890, 30.7, 0.46, -1.5, 180 }, { 13570, 7616, 31.5, 0.51, -2.1, 180 },
    { 19672, 5496, 34.6, 0.18, -1.5, 178 }, { 16541, 4110, 28.3, -0.21, -1.8, 175 }, { 17338, 6981, 30.5, 0.32, -1.8, 173 },
    { 5014, 5296, 29.2, 0.01, -1.5, 171 }, { 18027, 1280, 12.5, -0.59, -0.3, 175 }, { 19819, 1418, 5.2, -0.60, -0.2, 180 },
    { 9142, 2801, 19.6, -0.43, -1.1, 179 }, { 9033, 4236, 20.8, -0.18, -1.7, 178 }, { 11291, 3088, 24.0, -0.42, -1.4, 176 },
    { 11323, 3343, 26.7, -0.47, -1.6, 174 }, { 12795, 3058, 27.2, -0.46, -1.7, 172 }, { 6568, 4448, 28.3, -0.21, -1.7, 170 },
    { 4009, 4564, 31.5, -0.17, -2.0, 167 }, { 2914, 5915, 34.9, 0.07, -2.2, 165 }, { 2442, 5452, 38.1, 0.01, -2.1, 162 },
    { 621, 5499, 40.5, 0.04, -2.1, 160 }, { 1397, 5734, 43.0, 0.09, -2.1, 157 }, { 686, 3267, 36.9, 0.02, -0.7, 161 },
    { 131, 3905, 31.7, -0.05, -1.5, 174 }, { 3223, 4097, 33.0, -0.20, -1.8, 175 }, { 13097, 2812, 37.9, -0.47, -1.2, 173 },
    { 20372, 2517, 37.0, -0.49, -1.1, 170 }, { 1658, 1941, 31.0, -0.55, -0.7, 168 }, { 31028, 2165, 14.1, -0.43, -1.1, 169 },
    { 20156, 1712, 6.6, -0.59, -0.7, 173 }, { 12764, 1828, 6.4, -0.57, -0.8, 173 }, { 3764, 3168, 8.8, -0.32, -1.6, 172 },
    { 4581, 6340, 12.3, 0.13, -2.3, 170 }, { 5137, 6554, 17.2, 0.13, -2.4, 169 }, { 6243, 5838, 22.5, -0.01, -2.3, 167 },
    { 4323, 4914, 27.2, -0.14, -2.0, 165 }, { 3376, 4516, 30.6, -0.18, -1.9, 163 }, { 2440, 5307, 28.4, 0.26, -1.8, 164 },
    { 7935, 7577, 28.9, 0.47, -2.4, 165 }, { 21921, 7993, 30.4, 0.60, -2.0, 164 }, { 21671, 7109, 32.1, 0.42, -1.9, 161 },
    { 15539, 7398, 30.6, 0.42, -2.0, 159 }, { 10949, 6655, 30.6, 0.33, -1.6, 157 }, { 9788, 5674, 31.8, 0.10, -1.8, 155 },
    { 3200, 5472, 34.5, 0.02, -2.0, 153 }, { 4217, 6032, 32.1, 0.40, -1.8, 153 }, { 4479, 6352, 27.5, 0.64, -1.6, 159 },
    { 7255, 6458, 21.7, 0.66, -1.7, 168 }, { 35107, 8162, 22.7, 0.60, -2.1, 172 }, { 11157, 7604, 22.8, 0.37, -2.5, 171 },
    { 18090, 8998, 27.6, 0.45, -2.8, 169 }, { 51599, 7859, 30.1, 0.52, -2.1, 167 }, { 13188, 7272, 27.5, 0.49, -2.0, 165 },
    { 40331, 5591, 31.4, 0.31, -1.6, 163 }, { 104645, 4071, 39.2, -0.24, -1.8, 160 },
  },
}

local function drive(tire, laps, o)
  o = o or {}
  local dt = 0.05
  local t, w = T.fresh(AIR), {}
  local out = { sum = { 0, 0, 0, 0 }, n = 0, eff = 0, time = 0, max = 0 }
  for lap = 1, laps do
    for _, s in ipairs(LAP[tire]) do
      T.weights(w, s[5] + (o.camber or 0), s[4])
      for _ = 1, 20 do
        T.step(t, w, dt, o.rate or 1, s[1] * (o.push or 1), s[2], s[3], o.brake and s[6] or nil, AIR)
        out.time = out.time + dt
        local e = T.effective(t, w)
        if not out.reach and e >= K.WINDOW_LOW then out.reach = out.time end
        if lap == laps then
          for z = 1, 4 do out.sum[z] = out.sum[z] + t[z] end
          out.n, out.eff, out.max = out.n + 1, out.eff + e, math.max(out.max, e)
        end
      end
    end
  end
  for z = 1, 4 do out.sum[z] = out.sum[z] / out.n end
  out.eff = out.eff / out.n
  return out
end

-- ===========================================================================
-- Which zone works
-- ===========================================================================
do
  local w = T.weights({}, 0, 0)
  check(near(w[1], 1 / 3) and near(w[2], 1 / 3) and near(w[3], 1 / 3), 'level and straight: a third each')
  w = T.weights({}, -3, 0)
  check(w[1] > w[2] and w[2] > w[3], 'negative camber works the inner zone')
  w = T.weights({}, 3, 0)
  check(w[3] > w[2] and w[2] > w[1], 'positive camber the outer')
  w = T.weights({}, 0, 0.6)
  check(w[3] > w[2] and w[2] > w[1], 'the loaded tire of a corner works its outer zone')
  w = T.weights({}, 0, -0.6)
  check(w[1] > w[3], 'the unloaded one its inner')
  for _, c in ipairs({ { -40, 1 }, { 40, -1 }, { 0 / 0, 0 }, { 0, 0 / 0 }, { math.huge, 0 } }) do
    w = T.weights({}, c[1], c[2])
    check(near(w[1] + w[2] + w[3], 1) and w[1] > 0 and w[2] > 0 and w[3] > 0,
      'shares always add up to one: ' .. tostring(c[1]) .. ', ' .. tostring(c[2]))
  end
  w = T.weights({}, 0, 0, 0.1)
  check(w[2] > w[1] and near(w[1], w[3]), 'the pressure hook: over-inflated works the center')
end

-- ===========================================================================
-- Calibration
-- ===========================================================================
do
  local front, rear = drive('FL', 6), drive('RL', 6)
  local figures = string.format(' (front %.0f, highest %.0f, window at %s s; rear %.0f, highest %.0f, window at %s s)',
    front.eff, front.max, tostring(front.reach), rear.eff, rear.max, tostring(rear.reach))
  check(front.reach and front.reach < 2 * #LAP.FL, 'pushing reaches the window within two laps' .. figures)
  check(front.eff > K.WINDOW_LOW + 5 and front.eff < 120, 'fronts that slide every corner settle about the top of it' .. figures)
  check(front.max < 190, 'and stay off the limit' .. figures)
  check(rear.eff > 70 and rear.max > K.WINDOW_LOW, 'rears that do not are just under it' .. figures)
  check(drive('FL', 6, { push = 0.05 }).eff < 70, 'cruising stays cold')

  local camber = drive('FL', 6, { camber = -3 }).sum
  check(camber[1] > camber[2] and camber[2] > camber[3], 'three more degrees of negative camber: inner, center, outer')
  check(camber[1] - camber[3] >= 5 and camber[1] - camber[3] <= 20,
    '5 to 20 C across the tread (' .. camber[1] - camber[3] .. ')')

  local braked = drive('FL', 6, { brake = true }).sum
  check(braked[4] - front.sum[4] > 4, 'hot brakes warm the core (' .. braked[4] - front.sum[4] .. ')')

  -- A second or two of locked wheel: as much slip as the log's own lockups.
  for _, l in ipairs({ { 1, 12, 25 }, { 2, 20, 40 } }) do
    local t, w = { 90, 90, 90, 88 }, T.weights({}, 0, 0)
    for _ = 1, l[1] * 50 do T.step(t, w, 0.02, 1, 130000, 6000, 20, nil, AIR) end
    local up = t[2] - 90
    check(up >= l[2] and up <= l[3], l[1] .. ' s locked: the tread spikes (' .. up .. ')')
    check(t[4] - 88 < up / 3, 'the core hardly follows')
    for _ = 1, 3 * 50 do T.step(t, w, 0.02, 1, 400, 4500, 25, nil, AIR) end
    check(t[2] - 90 < up * 0.5, 'and it is gone in a few seconds (' .. t[2] - 90 .. ')')
  end

  -- A straight.
  local t, w = { 110, 110, 110, 95 }, T.weights({}, 0, 0)
  for _ = 1, 500 do T.step(t, w, 0.02, 1, 300, 3600, 45, nil, AIR) end
  check(t[2] < 80 and t[4] > 85, 'on a straight the tread cools, the core hardly (' .. t[2] .. ', ' .. t[4] .. ')')
end

-- ===========================================================================
-- The sums
-- ===========================================================================
do
  -- The same run at any frame rate.
  local function run(dt)
    local t, w = T.fresh(AIR), T.weights({}, -2, 0.3)
    for _ = 1, math.floor(40 / dt + 0.5) do T.step(t, w, dt, 1, 6000, 4000, 30, 300, AIR) end
    return t
  end
  local fine = run(0.001)
  for _, dt in ipairs({ 1 / 240, 1 / 60, 1 / 15, 0.5, 4 }) do
    local t = run(dt)
    for z = 1, 4 do
      check(near(t[z], fine[z], 0.15), string.format('zone %d the same at %.3f s a frame (%.2f, %.2f)', z, dt, t[z], fine[z]))
    end
  end

  -- Heat in and out accounts for every degree.
  local t, w, f = T.fresh(AIR), T.weights({}, -3, 0.3), T.newFlow()
  for _ = 1, 1800 do T.step(t, w, 1 / 60, 1.5, 6000, 4000, 30, 350, AIR, f) end
  for z = 1, 4 do
    local sum = 0
    for k = 0, #T.FLOWS - 1 do sum = sum + f[4 * k + z] end
    check(near(sum, (t[z] - AIR) * (z < 4 and K.ZONE_HEAT or K.CORE_HEAT), 1), 'the flows add up, zone ' .. z)
  end
  check(near(f[21] + f[22] + f[23] + f[24], 0, 0.01), 'conduction only moves heat about')
  check(near(f[1] + f[2] + f[3] + f[4], T.kept(6000, 4000) * 1.5 * 30, 1), 'the slip heat the tire keeps goes in, times the rate')

  check(T.kept(0, 4000) == 0 and T.kept(5000, 0) > 0, 'no slip, or none of the load: still a number')
  check(T.kept(100000, 5000) > T.kept(50000, 5000) and T.kept(100000, 5000) < 2 * T.kept(50000, 5000) * 0.8,
    'a faster slide heats more, the road taking a bigger share')

  -- Paused, and nonsense from the game.
  local before = t[1]
  T.step(t, w, 0, 1, 1e9, 1e9, 1e9, 1e9, AIR)
  T.step(t, w, -1, 1, 1e9, 1e9, 1e9, 1e9, AIR)
  check(t[1] == before, 'paused: nothing moves')
  local nan = 0 / 0
  for _, bad in ipairs({ nan, math.huge, -math.huge, 1e12, -1e12 }) do
    for at = 1, 4 do
      local args = { 5000, 4000, 30, 300 }
      args[at] = bad
      t = T.fresh(AIR)
      for _ = 1, 20 do T.step(t, w, 0.05, 1, args[1], args[2], args[3], args[4], AIR) end
      local ok = true
      for z = 1, 4 do ok = ok and t[z] == t[z] and t[z] >= AIR - K.UNDER and t[z] <= K.MAX end
      check(ok, 'input ' .. at .. ' as ' .. tostring(bad) .. ': still a temperature')
    end
  end
  t = { nan, 90, 90, 90 }
  T.step(t, w, 0.02, 1, 0, 0, 0, nil, AIR)
  check(t[1] == t[1], 'a temperature that went bad starts over')

  -- The old single heat.
  check(T.heat(AIR, AIR) == 0 and near(T.heat(K.WINDOW_LOW, AIR), 1) and T.heat(AIR - 3, AIR) == 0,
    'heat: 0 at the air, 1 at the bottom of the window')
  check(near(T.heat(60, AIR, 60), 1) and T.heat(60, AIR) < 1, 'or of the tire\'s own window')

  check(T.over(105, 105) == 0 and T.over(20, 105) == 0 and near(T.over(105 + K.OVERHEAT / 2, 105), 0.5)
    and T.over(105 + K.OVERHEAT, 105) == 1 and T.over(400, 105) == 1, 'overheated: 0 in the window, 1 from 40 C over it')

  -- Tire types: the game's treadCoef, 0 a slick to 1 all blocks.
  local function window(tread) return table.concat({ T.window(tread) }, ' ') end
  check(window(0) == window(nil) and window(nan) == window(0) and T.window(0) == K.WINDOW_LOW, 'a slick, or no figure')
  local lo, hi = T.window(1)
  check(near(lo, K.WINDOW_LOW - K.WINDOW_TREAD) and near(hi - lo, K.WINDOW_HIGH - K.WINDOW_LOW),
    'all blocks: a cooler window, as wide')
  check(window(7) == window(1) and window(-1) == window(0), 'a figure out of range is held to it')

  -- Surfaces.
  check(T.ground(10, 4) == 1 and T.ground(4, 10) == 1 and T.ground(-1, -1) == 1 and T.ground() == 1,
    'hard ground, the air and no figure: all of the work is the tire\'s')
  check(T.ground(16, 4) == T.ground(4, 16) and T.ground(16, 4) < 1, 'sand takes its part, either way round')
  for id, g in pairs(K.GROUND) do
    check(type(g[1]) == 'string' and g[2] > 0 and g[2] < 1, 'ground ' .. id .. ' has a name and a share')
  end
  -- Wear by zone: the mean is the whole, however it is spread.
  local third = { 1 / 3, 1 / 3, 1 / 3 }
  local z = { 0, 0, 0 }
  check(near(T.wear(z, third, 0.3), 0.3) and near(z[1], 0.3) and near(z[3], 0.3), 'even work wears the zones evenly')
  local lean = T.weights({}, -3, 0)
  z = { 0, 0, 0 }
  check(near(T.wear(z, lean, 0.3), 0.3) and z[1] > z[2] and z[2] > z[3],
    'negative camber wears the inner zone most, and the tire no faster')
  for _ = 1, 10 do T.wear(z, lean, 0.3) end
  check(T.wear(z, lean, 0.3) == 1 and z[1] > 1, 'a tire stops at worn out, a zone may be past it')

  -- And by heat.
  local function rate(c) return T.heatWear(c, 85, 105, AIR) end
  check(rate(85) == 1 and rate(95) == 1 and rate(105) == 1, 'in the window heat changes nothing')
  check(rate(110) > 1 and rate(125) - rate(115) > rate(115) - rate(105) and rate(400) == K.HOT_WEAR_MAX,
    'over it wear rises steeply, to a limit')
  check(rate(60) > 1 and rate(AIR) == 1 + K.COLD_WEAR and rate(-40) == rate(AIR), 'and a little when cold')
  z = { 0, 0, 0 }
  T.wear(z, third, 0.1, { 130, 95, 95 }, 85, 105, AIR)
  check(z[1] > z[2] and near(z[2], z[3]), 'only the hot zone wears faster')

  -- And by the rubber.
  check(T.softWear(nil) == 1 and T.softWear(K.SOFT_EVEN) == 1 and T.softWear(1) > 1 and T.softWear(0.3) < 1
    and T.softWear(-5) > 0 and T.softWear(nan) == 1, 'soft rubber wears faster, hard slower')
  check(near(T.effective({ 100, 100, 100, 60 }, { 1 / 3, 1 / 3, 1 / 3 }), 90), 'effective: three quarters tread')
end

-- docs/TIRE_MODEL.md says what every constant is.
do
  local f = assert(io.open('docs/TIRE_MODEL.md', 'rb'))
  local doc = f:read('a')
  f:close()
  for key in pairs(K) do check(doc:find('`' .. key .. '`', 1, true) ~= nil, key .. ' is in TIRE_MODEL.md') end
end

print(string.format('tire_thermals_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
