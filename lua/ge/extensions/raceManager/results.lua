-- PhoenixRM: RESULTS COPIES, on an admin's own PC.
--
-- While Save results is on for admins' PCs, the server sends each logged-in admin
-- a copy as a session closes. This writes it, opens the folder and clears it.

local D = {}

-- What the panel calls, by name: raceManager.lua copies it onto the extension.
local M = {}
D.panel = M

-- Assigned by init.
local pushNotice

function D.init(h) pushNotice = h.pushNotice end

-- This client's results copies, inside BeamNG's user folder: exploreFolder
-- refuses anything outside the virtual filesystem. On M for the locals ceiling.
M.RESULTS_LOCAL_DIR = 'settings/raceManager/results'
-- The server never sends over 60000 bytes (MAX_RESULTS_PUSH), so anything
-- bigger is not a results file and does not reach the disk.
M.RESULTS_LOCAL_MAX = 65536

-- A copy of the results for an admin who is not the server owner, sent while
-- the server's Save results is on for admins' PCs.
function M.onResultsFile(rawData)
  local ok, data = pcall(jsonDecode, rawData)
  if not ok or type(data) ~= 'table' then return end
  local text = tostring(data.text or '')
  if text == '' then return end
  if #text > M.RESULTS_LOCAL_MAX then
    log('W', 'raceManager', 'Results copy refused: ' .. #text .. ' bytes')
    pushNotice('session', 'Results too large to copy to this PC')
    return
  end
  -- ONLY THE SHAPE THE SERVER WRITES, else a name of our own. This is the folder
  -- My Results opens in Explorer, which hides known extensions, and Clear My
  -- Results deletes .txt only: a results.txt.cmd from a server would sit there.
  -- The .json beside it is the same session for the League Manager (the
  -- server's prlm.lua), sent only by a server linked to a league.
  local name = tostring(data.name or '')
  local ext = name:match('%.json$') and '.json' or '.txt'
  if #name > 64 or not name:match('^[A-Za-z_]*results_[%d_%-]+%' .. ext .. '$') then
    name = 'results_' .. os.date('%Y-%m-%d_%H-%M-%S') .. ext
    log('W', 'raceManager', 'Results copy: unexpected file name from the server, saved as ' .. name)
  end

  if FS and FS.directoryCreate then pcall(function () FS:directoryCreate(M.RESULTS_LOCAL_DIR, true) end) end
  local path = M.RESULTS_LOCAL_DIR .. '/' .. name
  local wrote = false
  if type(writeFile) == 'function' then
    -- writeFile RETURNS nil on failure rather than raising: pcall alone reads
    -- every failed write as saved.
    local called, done = pcall(writeFile, path, text)
    wrote = called and done == true
  else
    local f = io.open(path, 'w')
    if f then f:write(text); f:close(); wrote = true end
  end
  if not wrote then
    log('W', 'raceManager', 'Could not write a local results copy to ' .. path)
    pushNotice('session', 'Could not save your results copy on this PC')
    return
  end
  log('I', 'raceManager', 'Results saved locally: ' .. path .. ' (' .. #text .. ' bytes)')
  -- One notice for the pair: the text copy says it.
  if ext == '.txt' then pushNotice('session', 'Results saved to your own copy: ' .. name) end
end

-- Open this client's results folder (inside BeamNG's files, so it can).
function M.openLocalResults()
  if FS and FS.directoryCreate then pcall(function () FS:directoryCreate(M.RESULTS_LOCAL_DIR, true) end) end
  local real = nil
  if FS and FS.getFileRealPath then
    local okR, r = pcall(function () return FS:getFileRealPath(M.RESULTS_LOCAL_DIR) end)
    if okR then real = r end
  end
  if Engine and Engine.Platform and Engine.Platform.exploreFolder then
    pcall(Engine.Platform.exploreFolder, '/' .. M.RESULTS_LOCAL_DIR .. '/')
  end
  log('I', 'raceManager', 'Local results folder: ' .. tostring(real or M.RESULTS_LOCAL_DIR))
  pushNotice('session', 'Your results copies: ' .. tostring(real or M.RESULTS_LOCAL_DIR))
end

-- Delete THIS PC's results copies, and nothing else: the server's record is
-- untouched, so this needs no admin. Depth 0, *.txt and the League Manager's
-- *.json beside them, only.
function M.clearLocalResults()
  if not (FS and FS.findFiles and FS.removeFile) then
    pushNotice('session', 'This build has no file access, so the copies cannot be removed')
    log('W', 'raceManager', 'clearLocalResults: FS:findFiles/removeFile unavailable')
    return
  end
  local okList, files = pcall(function ()
    local all = {}
    for _, pattern in ipairs({ '*.txt', '*.json' }) do
      for _, path in pairs(FS:findFiles(M.RESULTS_LOCAL_DIR, pattern, 0, false, false) or {}) do
        all[#all + 1] = path
      end
    end
    return all
  end)
  if not okList or type(files) ~= 'table' then
    pushNotice('session', 'Could not read your results folder')
    log('W', 'raceManager', 'clearLocalResults: findFiles failed: ' .. tostring(files))
    return
  end
  -- pairs and a counter: the list from C is not promised to be hole-free, and
  -- ipairs would stop at a hole and leave files behind.
  local found, removed = 0, 0
  for _, path in pairs(files) do
    found = found + 1
    if pcall(function () FS:removeFile(path) end) then removed = removed + 1 end
  end
  log('I', 'raceManager', 'Local results cleared: ' .. removed .. ' of ' .. found .. ' file(s)')
  -- Counted, not assumed.
  if found == 0 then
    pushNotice('session', 'You had no saved results copies to clear')
  elseif removed == found then
    pushNotice('session', 'Your results copies cleared: ' .. removed
      .. ' file' .. (removed == 1 and '' or 's') .. ' removed from this PC')
  else
    pushNotice('session', 'Cleared ' .. removed .. ' of ' .. found
      .. ' results copies: the rest could not be deleted')
  end
end

-- The server's results folder is SHOWN, not opened: exploreFolder fails
-- internally (no raise) for a path outside the virtual filesystem.
function M.openResultsFolder(path)
  path = tostring(path or '')
  if path == '' then
    pushNotice('session', 'The server did not report where its results are kept')
    return
  end
  log('I', 'raceManager', 'Results folder: ' .. path)
  pushNotice('session', 'Results are on the server at: ' .. path)
end

return D
