-- Local to this PC. The key identifies a driver, a car setup and one recorded course.
-- Store only numbers. Never put a file's contents straight into a vehicle command.
local M = {}
local FILE, MAX = '/settings/phoenixRM-driving-v1.json', 96
local entries
local function digest(text)
  local a, b = 17, 23
  for i = 1, #text do
    local c = text:byte(i)
    a, b = (a * 131 + c) % 2147483647, (b * 257 + c) % 2147483629
  end
  return tostring(a) .. '-' .. tostring(b)
end

-- Lua tables can arrive in a different order on the next connection.
local function stable(v)
  if type(v) ~= 'table' then return type(v) .. string.format('%q', tostring(v)) end
  local parts = {}
  for k, x in pairs(v) do parts[#parts + 1] = stable(k) .. '=' .. stable(x) end
  table.sort(parts)
  return '{' .. table.concat(parts, ',') .. '}'
end

function M.course(map, name, closed, points, pace)
  return digest(stable({ map, name, closed }) .. points .. '/' .. pace)
end

function M.key(course, name, car)
  return course .. '-' .. digest(stable({ name, car }))
end

-- grip, steering gain, then groups of x, y, speed multiplier, clean passes.
local function valid(a)
  if type(a) ~= 'table' or #a < 2 or #a > 162 or (#a - 2) % 4 ~= 0 then return end
  for i = 1, #a do
    local v = a[i]
    if type(v) ~= 'number' or v ~= v or math.abs(v) > 100000 then return end
  end
  if a[1] < 0.1 or a[1] > 2 or a[2] < 0.02 or a[2] > 0.5 then return end
  for i = 3, #a, 4 do
    if a[i+2] < 0.55 or a[i+2] > 1 or (a[i+3] ~= 0 and a[i+3] ~= 1) then return end
  end
  return true
end

local function load()
  if entries then return end
  entries = {}
  if not jsonReadFile then return end
  local ok, data = pcall(jsonReadFile, FILE)
  if ok and type(data) == 'table' then
    for _, e in ipairs(data) do
      if type(e) == 'table' and type(e.key) == 'string' and #e.key < 64 and valid(e.values) then
        entries[#entries + 1] = e
        if #entries >= MAX then break end
      end
    end
  end
end

M.valid = valid

function M.commandValues(values)
  if not valid(values) then return end
  local nums = {}
  for i = 1, #values do nums[i] = string.format('%.10g', values[i]) end
  return '{' .. table.concat(nums, ',') .. '}'
end

function M.read(key)
  load()
  for _, e in ipairs(entries) do
    if e.key == key then return M.commandValues(e.values) end
  end
end

function M.save(key, values)
  if not key or not valid(values) or not jsonWriteFile then return false end
  load()
  for i = #entries, 1, -1 do
    if entries[i].key == key then table.remove(entries, i) end
  end
  table.insert(entries, 1, { key = key, values = values })
  entries[MAX + 1] = nil
  local ok, result = pcall(jsonWriteFile, FILE, entries, false)
  return ok and result ~= false
end

return M
