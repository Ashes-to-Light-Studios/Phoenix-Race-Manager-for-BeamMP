-- Static test for THE NAME: it is PhoenixRM, or Phoenix Race Manager (PRM) in
-- full, never the generic "RaceManager" or "Race Manager", anywhere a player,
-- an admin or a host reads it.
--
-- Not covered: internal ids nobody reads (the ui/modules/apps/RaceManager*
-- folders and raceManager directives, which saved HUD layouts are keyed by, and
-- the RaceManager* events), and old CHANGELOG entries.
--
-- Run from the repo root: lua5.3 tests/naming_test.lua

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end

-- What finds an install from before the rename, and one site's own label.
local KEEP = {
  ['server/RaceManager/main.lua'] = { 'oldMain:find', 'RM_BUILD and the [RaceManager] tag', "['race manager']" },
  ['server/RaceManager/prlm.lua'] = { 'BeamMP Race Manager' },
  ['ui/modules/apps/RaceManager/prlm.html'] = { 'BeamMP Race Manager' },
  ['docs/REFERENCE.md'] = { 'BeamMP Race Manager' },
  ['installer/linux/install.sh'] = { "-e '[PhoenixRM]' -e '[RaceManager]'" },
  ['installer/windows/Setup.cs'] = { 'text.Contains("[PhoenixRM]")' },
}

local p = assert(io.popen('git ls-files -co --exclude-standard'))
local files = {}
for name in p:lines() do files[#files + 1] = name:gsub('%s+$', '') end
p:close()
check(#files > 100, 'git lists the files (' .. #files .. ')')

local SHOWN = { '^server/', '^lua/', '^ui/', '^docs/', '^site/', '^changes/', '^installer/', '^README%.md$' }
local TEXT = { lua = true, js = true, html = true, md = true, txt = true, json = true, sh = true, cs = true }
for _, name in ipairs(files) do
  local shown = false
  for _, dir in ipairs(SHOWN) do shown = shown or name:find(dir) ~= nil end
  -- The installers' own tests build an old install to clean up; changes/ says
  -- what was renamed.
  if shown and TEXT[name:match('%.(%w+)$') or ''] and not name:find('^installer/%w+/test') and not name:find('^changes/') then
    local f = io.open(name, 'rb')
    if f then
      local n = 0
      local text = f:read('a')
      -- Over a line break too, where the line by line check cannot see it.
      local before = text:match('([^\n]*)%f[%w]Race%s*\n%s*Manager')
      check(not before or before:find('Phoenix%s*$') ~= nil, name .. ' uses the generic name over a line break')
      for line in (text .. '\n'):gmatch('([^\n]*)\n') do
        n = n + 1
        local bare = line:gsub('Phoenix Race Manager', '')
        local bad = bare:find('Race Manager', 1, true) or bare:find('[RaceManager]', 1, true)
          or bare:find('RaceManager-', 1, true) or bare:find('RaceManager plugin', 1, true)
        for _, keep in ipairs(KEEP[name] or {}) do
          if line:find(keep, 1, true) then bad = nil end
        end
        if bad then check(false, name .. ':' .. n .. ' uses the generic name: ' .. line:sub(1, 120)) end
        -- The HUD apps' names before they began with PhoenixRM.
        if line:find('PRM - ', 1, true) then
          check(false, name .. ':' .. n .. ' uses an old app name: ' .. line:sub(1, 120))
        end
      end
      f:close()
    end
  end
end

-- THE HUD APPS LIST: every app leads with "PhoenixRM ", so they sort together and
-- one search finds them all. "(PRM)" in the description, which the game's search
-- reads too, so the PRM that older guides say to search for still works.
-- Edit Layout shows an app's internal id unless its name has a translation that
-- differs from the name, so the locale file maps each one to itself plus a space.
local function slurp(name)
  local h = io.open(name, 'rb')
  if not h then return '' end
  local s = h:read('a')
  h:close()
  return s
end
local locale = slurp('locales/translations/en-US/phoenixRM.translation.json')
local translated, apps = {}, 0
for key, value in locale:gmatch('"([^"]+)"%s*:%s*"([^"]*)"') do translated[key] = value end
for _, name in ipairs(files) do
  if name:find('^ui/modules/apps/[^/]+/app%.json$') then
    apps = apps + 1
    local shown = slurp(name):match('"name"%s*:%s*"([^"]+)"') or ''
    check(shown:find('^PhoenixRM %S') ~= nil, name .. ' is named "PhoenixRM ...": ' .. shown)
    check((slurp(name):match('"description"%s*:%s*"([^"]+)"') or ''):find('(PRM)', 1, true) ~= nil,
      name .. ' is found by a search for PRM')
    check(translated[shown] == shown .. ' ', 'the locale file has "' .. shown .. '" plus a space')
    translated[shown] = nil
  end
end
check(apps == 5, 'five apps found (' .. apps .. ')')
check(next(translated) == nil, 'the locale file names no app that is gone: ' .. tostring(next(translated)))
check(slurp('tools/deploy.py'):find("'locales/translations'", 1, true) ~= nil, 'the client zip carries the locale file')

-- The release files. One copy keeps the old name, for the updater in 0.36.1 and
-- older (update_test checks it is there).
local f = assert(io.open('.github/workflows/package.yml', 'rb'))
local yml = f:read('a')
local rest = yml:gsub('RaceManager%-%${{ needs%.package%.outputs%.tag }}%.zip', '')
  :gsub('RaceManager%-%$TAG%.zip', '')
check(not rest:find('RaceManager-', 1, true), 'no other release file is named RaceManager')
check(not yml:match('^[^\n]*'):find('RaceManager', 1, true), 'nor the workflow on the Actions page')
f:close()

print(string.format('naming_test: %d checks, %d failed', checks, fails))
if fails > 0 then os.exit(1) end
