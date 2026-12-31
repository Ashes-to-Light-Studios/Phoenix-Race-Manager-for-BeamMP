-- Headless test for THE TRACK MAP on the server: RM_SaveOutline and the map's
-- way out to the clients (server/RaceManager/main.lua).
--
-- What is pinned here: only an admin saves a map, and only a well formed one
-- for a layout saved on this map; it is kept with the layout through a restart
-- and through a re-save from the editor; it rides RM_ApplyLayout and the layout
-- list; and a map recorded for the loaded track goes out on exactly one
-- RM_Update broadcast, never on a targeted send.
--
-- Run from the repo root: lua5.3 tests/trackmap_server_test.lua

local DIR = 'Resources/Server/PhoenixRM Server'

local checks, fails = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then fails = fails + 1; print('FAIL: ' .. msg) end
end
local function removeTree(path)
  if package.config:sub(1, 1) == '\\' then
    os.execute('rmdir /s /q "' .. path:gsub('/', '\\') .. '" 2>nul')
  else
    os.execute('rm -rf "' .. path .. '"')
  end
end
removeTree(DIR)
os.execute(package.config:sub(1, 1) == '\\'
  and ('mkdir "' .. DIR:gsub('/', '\\') .. '" 2>nul')
  or  ('mkdir -p "' .. DIR .. '"'))

local out, chat = {}, {}
local connected = { [0] = 'Admin', [1] = 'Driver' }
MP = {
  GetPlayerName = function (pid) return connected[pid] end,
  SendChatMessage = function (pid, msg) chat[#chat + 1] = { pid = pid, msg = msg } end,
  GetPlayers = function () return connected end,
  TriggerClientEvent = function (target, event, payload)
    out[#out + 1] = { target = target, event = event, payload = payload }
  end,
  RegisterEvent = function () end,
  CreateEventTimer = function () end,
  CancelEventTimer = function () end,
  RemoveVehicle = function () end,
  Settings = { Map = 0 },
  Get = function () return '/levels/italy/info.json' end,
}
Util = {
  JsonEncode = function (t) return t end,
  JsonDecode = function (s)
    local body = s:gsub('"([%w_]+)"%s*:', '%1='):gsub('%[', '{'):gsub('%]', '}')
    return load('return ' .. body)()
  end,
}

local function boot()
  dofile('server/RaceManager/main.lua')
  onInit()
  RM_onLogin(0, '{"password":"phoenix"}')
  RM_onPlayerJoin(0)
  RM_onPlayerJoin(1)
end
local function sentOf(event, target)
  local list = {}
  for _, e in ipairs(out) do
    if e.event == event and (target == nil or e.target == target) then list[#list + 1] = e.payload end
  end
  return list
end
local function lastOf(event, target)
  local l = sentOf(event, target)
  return l[#l]
end
local function lastChat()
  return chat[#chat] and chat[#chat].msg or ''
end
local function layoutIn(list, name)
  for _, l in ipairs(list and list.layouts or {}) do
    if l.name == name then return l end
  end
end

local CLUB = '{"name":"Club","width":20,"checkpoints":['
  .. '{"x":100,"y":0,"z":0,"hx":1,"hy":0},{"x":200,"y":100,"z":0,"hx":0,"hy":1},'
  .. '{"x":0,"y":100,"z":0,"hx":0,"hy":-1}]}'
local MAP = '{"name":"Club","outline":[0,0,200.04,0,200,200,0,200]}'

boot()
RM_onSaveLayout(0, CLUB)

-- ---------------------------------------------------------------------------
-- Who may save one, and what
-- ---------------------------------------------------------------------------
out = {}
RM_onSaveOutline(1, MAP)
check(#sentOf('RM_Layouts') == 0, 'a driver cannot save a map')

RM_onSaveOutline(0, '{"name":"Club","outline":[0,0,1,1,2]}')
check(#sentOf('RM_Layouts') == 0, 'an odd count of numbers is refused')
check(lastChat():find('did not check out', 1, true) ~= nil, 'and the admin is told')
RM_onSaveOutline(0, '{"name":"Club","outline":[0,0,1,1]}')
check(#sentOf('RM_Layouts') == 0, 'two points are no map')
RM_onSaveOutline(0, '{"name":"Club","outline":[0,0,1,1,2,2000000]}')
check(#sentOf('RM_Layouts') == 0, 'a point off any map is refused')
do
  local big = {}
  for i = 1, 1202 do big[i] = tostring(i % 50) end
  RM_onSaveOutline(0, '{"name":"Club","outline":[' .. table.concat(big, ',') .. ']}')
  check(#sentOf('RM_Layouts') == 0, 'over 600 points is refused')
end
RM_onSaveOutline(0, '{"name":"Nowhere","outline":[0,0,1,1,2,2]}')
check(#sentOf('RM_Layouts') == 0 and lastChat():find('no layout', 1, true) ~= nil,
  'a map for a layout that is not saved here is refused, and the admin told')

-- ---------------------------------------------------------------------------
-- Saved, while the layout is not loaded
-- ---------------------------------------------------------------------------
out = {}
RM_onSaveOutline(0, MAP)
local club = layoutIn(lastOf('RM_Layouts', 0), 'Club')
check(club and type(club.outline) == 'table' and #club.outline == 8, 'the map rides the layout list')
check(club and club.outline[3] == 200, 'a tenth of a meter (200.04 is 200)')
local upd = lastOf('RM_Update')
check(upd == nil or upd.trackOutline == nil, 'not loaded: no RM_Update carries it')

-- ---------------------------------------------------------------------------
-- Loaded: it rides the apply, and one broadcast after a new one
-- ---------------------------------------------------------------------------
out = {}
RM_onLoadLayout(0, '{"name":"Club"}')
local applied = lastOf('RM_ApplyLayout', -1)
check(applied and type(applied.outline) == 'table' and #applied.outline == 8, 'the map rides RM_ApplyLayout')
for _, u in ipairs(sentOf('RM_Update')) do
  check(u.trackOutline == nil, 'loading a layout sends no trackOutline (the apply carries the map)')
end

out = {}
RM_onSaveOutline(0, '{"name":"club","outline":[0,0,100,0,100,100,0,100,0,50]}')
local ups = sentOf('RM_Update', -1)
check(#ups == 1 and type(ups[1].trackOutline) == 'table', 'a new map for the loaded track: one broadcast carries it')
check(ups[1] and ups[1].trackOutline and ups[1].trackOutline.name == 'Club'
  and #ups[1].trackOutline.points == 10, 'named for the layout, case as saved, with every point')
check(#sentOf('RM_ApplyLayout') == 0, 'and the track is not applied again')
out = {}
RM_onSetRaceLimits(0, '{"laps":5,"mode":"laps"}')
for _, u in ipairs(sentOf('RM_Update')) do
  check(u.trackOutline == nil, 'the next broadcast does not carry it again')
end
out = {}
RM_onRequestState(0, '{"haveTrack":true}')
for _, u in ipairs(sentOf('RM_Update')) do
  check(u.trackOutline == nil, 'nor a targeted send')
end
out = {}
RM_onRequestState(1, '')
applied = lastOf('RM_ApplyLayout', 1)
check(applied and #applied.outline == 10, 'a client without the track gets the new map with it')

-- ---------------------------------------------------------------------------
-- Kept through a re-save and a restart; replaced by a re-save that brings one
-- ---------------------------------------------------------------------------
RM_onSaveLayout(0, CLUB)
out = {}
boot()
RM_onRequestLayouts(0)
club = layoutIn(lastOf('RM_Layouts', 0), 'Club')
check(club and club.outline and #club.outline == 10, 'a re-save without a map keeps it, through a restart')
RM_onSaveLayout(0, CLUB:sub(1, -2) .. ',"outline":[5,5,6,6,7,7]}')
club = layoutIn(lastOf('RM_Layouts', 0), 'Club')
check(club and club.outline and #club.outline == 6, 'a save that brings a map (a shared file\'s) replaces it')

-- ---------------------------------------------------------------------------
-- The pace: how fast the lap was driven, for the AI drivers
-- ---------------------------------------------------------------------------
do
  local LAP = '{"name":"Club","outline":[5,5,6,6,7,7],"pace":[%s]}'
  local function save(numbers) RM_onSaveOutline(0, LAP:format(numbers)) return layoutIn(lastOf('RM_Layouts', 0), 'Club') end
  RM_onLoadLayout(0, '{"name":"Club"}')
  out = {}
  club = save('10,11,12.34,13,14,15,16,17')
  check(club.pace and #club.pace == 8 and club.pace[3] == 12.3, 'kept with the lap, a tenth of a meter a second')
  local u = lastOf('RM_Update', -1)
  check(u and u.trackOutline and u.trackOutline.pace and #u.trackOutline.pace == 8, 'and sent to everybody with it')
  RM_onSaveLayout(0, CLUB)
  out = {}
  boot()
  RM_onRequestLayouts(0)
  club = layoutIn(lastOf('RM_Layouts', 0), 'Club')
  check(club.pace and #club.pace == 8, 'a re-save without a map keeps it, through a restart')
  for what, bad in pairs({ ['too few'] = '1,2,3', ['a negative one'] = '1,2,3,4,5,6,7,-8', ['one no car does'] = '1,2,3,4,5,6,7,201',
    ['words'] = '1,2,3,4,5,6,7,"x"', ['too many'] = ('1,'):rep(600) .. '1' }) do
    club = save(bad)
    check(club.outline and #club.outline == 6 and club.pace == nil, what .. ': the lap is kept, the pace is not')
  end
  save('10,11,12,13,14,15,16,17')
  RM_onSaveOutline(0, '{"name":"Club","outline":[5,5,6,6,8,8]}')
  club = layoutIn(lastOf('RM_Layouts', 0), 'Club')
  check(club.pace == nil, 'another lap without one drops the old one\'s')
  save('10,11,12,13,14,15,16,17')
  RM_onSaveLayout(0, CLUB:sub(1, -2) .. ',"outline":[5,5,6,6,7,7],"pace":[9,9,9,9,9,9,9,9]}')
  club = layoutIn(lastOf('RM_Layouts', 0), 'Club')
  check(club.pace and club.pace[1] == 9, 'a shared file brings its own')
end

-- ---------------------------------------------------------------------------
-- Extra routes: the pit lane, the joker, branches
-- ---------------------------------------------------------------------------
out = {}
RM_onLoadLayout(0, '{"name":"Club"}')
out = {}
RM_onSaveOutline(0, '{"name":"Club","kind":"pit","outline":[0,0,-40,50,-40,150,0,200]}')
club = layoutIn(lastOf('RM_Layouts', 0), 'Club')
check(club and club.paths and #club.paths == 1 and club.paths[1].kind == 'pit' and #club.paths[1].points == 8,
  'a pit lane is kept beside the lap')
check(club and club.outline and #club.outline == 6, 'and the lap is left as it was')
ups = sentOf('RM_Update', -1)
check(#ups == 1 and ups[1].trackOutline and ups[1].trackOutline.paths
  and #ups[1].trackOutline.paths == 1 and #ups[1].trackOutline.points == 6,
  'the one broadcast carries the whole map: the lap and every extra')
check(lastChat():find('pit lane', 1, true) ~= nil, 'and the admin is told which route was saved')

RM_onSaveOutline(0, '{"name":"Club","kind":"pit","outline":[0,0,-50,100]}')
club = layoutIn(lastOf('RM_Layouts', 0), 'Club')
check(#club.paths == 1 and #club.paths[1].points == 4, 'a pit lane driven again replaces the first')

RM_onSaveOutline(0, '{"name":"Club","kind":"branch","slot":2,"alt":1,"outline":[100,0,260,100,100,200]}')
RM_onSaveOutline(0, '{"name":"Club","kind":"branch","slot":2,"alt":2,"outline":[100,0,280,100,100,200]}')
RM_onSaveOutline(0, '{"name":"Club","kind":"joker","outline":[200,100,100,260,0,100]}')
club = layoutIn(lastOf('RM_Layouts', 0), 'Club')
check(#club.paths == 4, 'two branches of one checkpoint and a joker: four extras (got ' .. #club.paths .. ')')

out = {}
RM_onSaveOutline(0, '{"name":"Club","kind":"branch","slot":9,"alt":1,"outline":[0,0,1,1]}')
RM_onSaveOutline(0, '{"name":"Club","kind":"branch","outline":[0,0,1,1]}')
RM_onSaveOutline(0, '{"name":"Club","kind":"tunnel","outline":[0,0,1,1]}')
RM_onSaveOutline(0, '{"name":"Club","kind":"pit","outline":[0,0]}')
check(#sentOf('RM_Layouts') == 0, 'a branch of a checkpoint that is not there, one with no checkpoint, '
  .. 'an unknown kind and a one-point route are all refused')
RM_onSaveOutline(1, '{"name":"Club","kind":"pit","outline":[0,0,5,5]}')
check(#sentOf('RM_Layouts') == 0, 'and a driver saves no extra either')

-- A re-save keeps them; one with fewer checkpoints drops a branch route whose
-- checkpoint went with them.
RM_onSaveLayout(0, CLUB)
RM_onRequestLayouts(0)
club = layoutIn(lastOf('RM_Layouts', 0), 'Club')
check(club and club.paths and #club.paths == 4, 'a re-save without a map keeps every extra')
RM_onSaveLayout(0, '{"name":"Club","width":20,"confirmDrop":true,"checkpoints":['
  .. '{"x":100,"y":0,"z":0,"hx":1,"hy":0}]}')
club = layoutIn(lastOf('RM_Layouts', 0), 'Club')
check(club and club.paths and #club.paths == 2, 'a route of one checkpoint: both branches of checkpoint 2 go (got '
  .. tostring(club and club.paths and #club.paths) .. ')')

removeTree(DIR)
print(string.format('trackmap_server_test: %d checks, %d failures', checks, fails))
if fails > 0 then os.exit(1) end
