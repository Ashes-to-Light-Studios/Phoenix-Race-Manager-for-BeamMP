-- Every .lua file in a folder, so a check covers a new module without being told.
--
--   for _, path in ipairs(dofile('tests/lib/modules.lua')('server/RaceManager')) do

return function (folder)
  local out = {}
  -- git, not the folder: a file not yet added counts, an ignored one does not.
  local p = assert(io.popen('git ls-files -co --exclude-standard "' .. folder .. '/*.lua"'))
  for path in p:lines() do
    path = path:gsub('%s+$', '')
    local f = io.open(path, 'r')   -- still listed when it has been deleted
    if f then f:close(); out[#out + 1] = path end
  end
  p:close()
  table.sort(out)
  assert(#out > 0, 'no .lua files found in ' .. folder)
  return out
end
