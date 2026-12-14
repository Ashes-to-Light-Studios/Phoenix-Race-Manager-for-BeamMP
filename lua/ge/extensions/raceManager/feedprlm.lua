-- Phoenix Race Manager: THE LEAGUE MANAGER PAGE, served by the feed at /prlm.
--
-- For a race server that does not go online by itself (a rented host: see
-- onlineFeatures). A server linked to a league (server/RaceManager/prlm.lua)
-- sends each session's prm-results JSON to the admins' PCs, beside the text
-- copy, into settings/raceManager/results. This page lists those files and
-- posts them to the league's Phoenix Racing League Manager from the browser,
-- with the link file the admin drops into it once. The key is kept in the
-- browser on this PC, never in the game and never sent to the race server.
--
-- READ ONLY, like the rest of the feed: three GETs. The files are results
-- every driver on the server already saw, and the feed answers this PC and
-- the local network only. The page posts nothing to the game.
--
-- The Feed panel shows the link only while the server says it is linked: a
-- league that does not use the League Manager sees nothing of this.

local P = {}

P.DIR = 'settings/raceManager/results'
P.PAGE = '/ui/modules/apps/RaceManager/prlm.html'
-- Only the names the server writes (raceManager.onResultsFile keeps to them).
P.NAME = '^[A-Za-z_]*results_[%d_%-]+%.json$'
P.MAX = 65536
P.LIST = 50

local FALLBACK = '<!doctype html><html><head><meta charset="utf-8">'
  .. '<title>PRM League Manager</title></head><body style="font:16px system-ui">'
  .. 'The League Manager page is missing from this install.</body></html>'

local page = nil

function P.page()
  if page == nil then
    page = false
    pcall(function ()
      if type(FS) == 'table' and FS.fileExists and not FS:fileExists(P.PAGE) then return end
      if type(readFile) ~= 'function' then return end
      local text = readFile(P.PAGE)
      if type(text) == 'string' and #text > 0 then page = text end
    end)
  end
  return page or FALLBACK
end

-- The date and time in a name, for newest first across results_, derby_ and drag_.
local function stamp(name) return name:match('results_([%d_%-]+)%.json$') or '' end

-- This PC's results JSON names, newest first.
function P.list()
  local names = {}
  if not (type(FS) == 'table' and FS.findFiles) then return names end
  local ok, files = pcall(function () return FS:findFiles(P.DIR, '*.json', 0, false, false) end)
  for _, path in pairs(ok and type(files) == 'table' and files or {}) do
    local name = tostring(path):match('([^/\\]+)$')
    if name and #name <= 64 and name:match(P.NAME) then names[#names + 1] = name end
  end
  table.sort(names, function (a, b)
    local sa, sb = stamp(a), stamp(b)
    if sa ~= sb then return sa > sb end
    return a < b
  end)
  while #names > P.LIST do table.remove(names) end
  return names
end

-- One file's text, or nil.
function P.read(name)
  if type(name) ~= 'string' or #name > 64 or not name:match(P.NAME) then return nil end
  if type(readFile) ~= 'function' then return nil end
  local ok, text = pcall(readFile, P.DIR .. '/' .. name)
  if not ok or type(text) ~= 'string' or #text == 0 or #text > P.MAX then return nil end
  return text
end

-- GET /prlm, /prlm/files.json and /prlm/file?name=...: code, type, body.
function P.route(path, query)
  if path == '/prlm' or path == '/prlm.html' then
    return 200, 'text/html; charset=utf-8', P.page()
  end
  if path == '/prlm/files.json' then
    local names = P.list()
    return 200, 'application/json; charset=utf-8',
      #names == 0 and '[]' or ('["' .. table.concat(names, '","') .. '"]')
  end
  if path == '/prlm/file' then
    local name = ('&' .. (query or '')):match('&name=([%w_%-%.]+)')
    local text = P.read(name)
    if not text then return 404, 'text/plain; charset=utf-8', 'No such results file\n' end
    return 200, 'application/json; charset=utf-8', text
  end
  return nil
end

return P
