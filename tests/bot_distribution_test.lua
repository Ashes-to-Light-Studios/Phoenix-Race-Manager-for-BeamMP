-- Three PCs, with asynchronous removal and join callbacks like PhoenixMP.
local check, done = dofile('tests/lib/check.lua')('bot_distribution_test')
local B = dofile('server/RaceManager/bots.lua')
local people, by, pending, drops = { [0] = 'A', 'B', 'C' }, {}, {}, {}
local idle, serial = true, 10
MP = {
  GetBotDriver = function (pid) return by[pid] end,
  GetPlayerName = function (pid) return people[pid] end,
  TriggerClientEvent = function () end,
  AddBot = function (name, pc) pending[#pending + 1] = { name, pc } end,
  DropPlayer = function (pid) assert(not drops[pid]) drops[pid] = true end,
}
Util = { JsonEncode = function () return '{}' end }
B.init({ onlinePlayers = function () return people end, idle = function () return idle end,
  isAuthed = function (pid) return pid == 0 end, jsonStringify = Util.JsonEncode, broadcast = function () end })
B.can = true
local function settle()
  for pass = 1, 4 do
    B.sync()
    for pid in pairs(drops) do
      B.left(pid)
      people[pid], by[pid] = nil, nil
    end
    drops = {}
    for i = #pending, 1, -1 do
      local p = pending[i]
      serial = serial + 1
      people[serial], by[serial] = p[1], p[2]
      B.joined({ id = serial, name = p[1] })
    end
    pending = {}
  end
  local counts, roster, levels = { 0, 0, 0 }, {}, {}
  if people[3] then counts[4] = 0 end
  for _, b in ipairs(B.snapshot().drivers) do
    local slot = by[b.pid] + 1
    counts[slot] = counts[slot] + 1
    roster[b.name], levels[b.skill] = b.skill, true
  end
  local n = 0
  for _ in pairs(levels) do n = n + 1 end
  return table.concat(counts, '/'), roster, n
end
B.apply(0, { count = 12, spec = { model = 'covet' }, low = 60, high = 90 })
local load, original = settle()
check(load == '12/0/0', 'one host initially')
idle = false
B.apply(0, { share = true })
check(settle() == '12/0/0', 'no moves during a race')
idle = true
local shared, roster = settle()
check(shared == '4/4/4', 'existing drivers shared when idle')
for name, skill in pairs(original) do check(roster[name] == skill, name .. ' keeps skill') end
local before = serial
B.apply(0, { nerve = 40 })
check(settle() == '4/4/4' and serial == before, 'no churn for unrelated settings')
people[3] = 'D'
settle()
check(serial == before + 3, 'only three move when a fourth host joins')
people[3] = nil
settle()
B.apply(0, { count = 15 })
check(settle() == '5/5/5', 'field grows evenly')
B.apply(0, { share = false })
check(settle() == '15/0/0', 'back on one host')
for n = 1, 15 do
  B.apply(0, { count = n, share = true })
  local _, _, levels = settle()
  check(levels == n, 'distinct skill ranks for ' .. n)
end
done()
