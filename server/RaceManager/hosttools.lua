-- PhoenixRM: HOST TOOLS. Every process the server half starts, in one file:
-- the restart after a map switch or an update, the map zips moved and the Map
-- line rewritten for it, sending to the League Manager, the background job
-- update.lua and discord.lua start, and the shell fallbacks for a BeamMP build
-- with no FS functions.
--
-- THE HOSTED RELEASE LEAVES THIS FILE OUT, with update.lua and discord.lua
-- (tools/deploy.py, FULL_ONLY): some game hosts refuse a plugin that can start
-- programs. Nothing may need it. Each user asks with pcall(require) and does
-- without, and tests/hosted_test.lua fails any other file that starts a process
-- itself.
--
-- NOTHING GLOBAL AT FILE SCOPE: BeamMP runs every .lua in the plugin folder on
-- its own too.

local H = {}
local disk = require('disk')

local IS_WINDOWS = package.config:sub(1, 1) == '\\'

local function batQuote(s) return (tostring(s):gsub('%%', '%%%%')) end
local function shQuote(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end
local function psQuote(s) return "'" .. tostring(s):gsub("'", "''") .. "'" end

local function native(p) return IS_WINDOWS and (p:gsub('/', '\\')) or p end
H.batQuote, H.shQuote, H.native = batQuote, shQuote, native

-- ---------------------------------------------------------------------------
-- For main.lua: what FS does on a current BeamMP
-- ---------------------------------------------------------------------------
function H.mkdir(dir)
  if IS_WINDOWS then
    -- cmd's mkdir creates intermediates; "exists" is the normal case, so muted.
    os.execute('mkdir "' .. native(dir) .. '" 2>nul')
  else
    os.execute('mkdir -p "' .. dir .. '"')
  end
end

-- File names (not paths) directly inside dir; empty when it does not exist.
function H.list(dir)
  local names = {}
  local p = io.popen(IS_WINDOWS
    and ('dir /b "' .. native(dir) .. '" 2>nul')
    or  ('ls -1 "' .. dir .. '" 2>/dev/null'))
  if p then
    for name in p:lines() do
      name = name:gsub('%s+$', '')
      if name ~= '' then names[#names + 1] = name end
    end
    p:close()
  end
  return names
end

-- The folder the server runs in, or nil.
function H.cwd()
  local ok, pipe = pcall(io.popen, IS_WINDOWS and 'cd' or 'pwd')
  if not (ok and pipe) then return nil end
  local line = pipe:read('l')
  pipe:close()
  return line
end

-- ---------------------------------------------------------------------------
-- A job of its own: curl for prlm.lua, discord.lua and update.lua
-- ---------------------------------------------------------------------------
-- `M` is the module's own table: `sys` is its process calls, which its test
-- stands in for, and `paths.root` a test's scratch folder.

-- The server's folder, asked once. A test's absolute root stands in for it.
function H.folder(M)
  if M.cwdCache then return M.cwdCache end
  local root = M.paths.root
  if root:match('^%a:') or root:sub(1, 1) == '/' then
    M.cwdCache = root
    return root
  end
  local ok, pipe = pcall(M.sys.popen, IS_WINDOWS and 'cd' or 'pwd')
  if ok and pipe then
    local line = pipe:read('l')
    pipe:close()
    if type(line) == 'string' and line:match('%S') then
      M.cwdCache = (line:gsub('%s+$', ''):gsub([[\]], '/'))
    end
  end
  return M.cwdCache
end

-- A script, left running by itself. On Windows through Start-Process, so it
-- holds none of the server's sockets: see spawnRelauncher.
function H.spawn(M, path, dir)
  local ok, res
  if IS_WINDOWS then
    ok, res = pcall(M.sys.execute, 'powershell -NoProfile -NonInteractive -Command "'
      .. 'Start-Process -FilePath ' .. psQuote(native(path))
      .. ' -WorkingDirectory ' .. psQuote(native(dir)) .. ' -WindowStyle Hidden"')
  else
    ok, res = pcall(M.sys.execute, '(command -v bash >/dev/null && nohup bash ' .. shQuote(path)
      .. ' || nohup sh ' .. shQuote(path) .. ') > /dev/null 2>&1 < /dev/null &')
  end
  return ok and res == true
end

-- ===========================================================================
-- MAPS THAT NEED A RESTART
-- ===========================================================================
-- Put on the maps module itself, where update.lua and the tests reach them.
-- `k` is maps.lua's own file helpers. Without this a server still switches to
-- every map it already has loaded.
--
-- RESTART is CFG.mapRestart:
--   auto      under the Management Tool: watch. In a container (a game
--             panel, Docker): exit. Anything else: relaunch.
--   watch     let the tool's "Check for config update and restart" do it
--   relaunch  start a helper that waits for this process to end and starts
--             the server again, then exit()
--   exit      exit() and let a service manager or panel start it again
--   manual    stage the switch and wait for somebody to restart by hand
function H.maps(M, k)
  local at, readFile, exists, pause = k.at, disk.read, disk.exists, disk.pause
  local rename, move, clientDir, storeDir = k.rename, k.move, k.clientDir, k.storeDir
  local dataPath, writeJson, boot, cfg = k.dataPath, k.writeJson, k.boot, k.cfg
  local fail, timerOff, writePin, pendingPath = k.fail, k.timerOff, k.writePin, k.pendingPath

  -- Process control, as a table so the tests can stand in for it. `exit` is
  -- BeamMP's graceful shutdown (3.1+); os.exit would skip the server's own.
  M.sys = {
    popen   = io.popen,
    execute = os.execute,
    exit    = rawget(_G, 'exit'),
    getenv  = os.getenv,
  }
  -- A map that is not loaded can be switched to (maps.lua, begin).
  M.restarts = true
  -- A game panel's crash restart (Pterodactyl's Wings) gives up when the server
  -- stopped less than 60 seconds after the last time: a restart this soon after
  -- starting waits until the server has been up this long.
  M.RESTART_SPACING = 75
  -- The relaunch helper's tries (about a second each) before it stops an old
  -- server that has not finished exiting.
  M.KILL_AFTER = 60

  -- ---------------------------------------------------------------------------
  -- ServerConfig.toml
  -- ---------------------------------------------------------------------------
  -- Only the Map value changes; every other byte, line endings included, stays
  -- as it was. BeamMP rewrites this file at every start, and the Management
  -- Tool restarts on ANY difference, so a reformatted file would restart twice.
  function M.rewriteMap(text, value)
    local out, n = ('\n' .. text):gsub('(\n[ \t]*Map[ \t]*=[ \t]*)["\'][^"\'\r\n]*["\']',
      function (lead) return lead .. '"' .. value .. '"' end, 1)
    if n ~= 1 then return nil end
    return out:sub(2)
  end

  -- A CHANGE THE TOOL SEES AND BEAMMP KEEPS, for the updater, which has no Map
  -- line to change. BeamMP rebuilds the whole file at every start, so a comment
  -- would be dropped and the tool would restart the server a second time.
  -- UpdateReminderTime is a string BeamMP writes back verbatim, and its parser
  -- (stof over `\d+\.?\d*(min|[dhs])`) reads 30s and 30.0s alike: the value
  -- swaps between two spellings of the same time. nil when there is no such line
  -- in that form.
  function M.respellReminder(text)
    local s = '\n' .. text
    local a, b, lead, q, num, unit = s:find(
      '(\n[ \t]*UpdateReminderTime[ \t]*=[ \t]*)(["\'])(%d+%.?%d*)(%a+)%2')
    if not a then return nil end
    if unit ~= 'min' and unit ~= 'd' and unit ~= 'h' and unit ~= 's' then return nil end
    local alt
    if not num:find('.', 1, true) then alt = num .. '.0'
    elseif num:sub(-2) == '.0' then alt = num:sub(1, -3)
    elseif num:sub(-1) == '0' or num:sub(-1) == '.' then alt = num:sub(1, -2)
    else alt = num .. '0' end
    return (s:sub(1, a - 1) .. lead .. q .. alt .. unit .. q .. s:sub(b + 1)):sub(2)
  end

  -- Written beside and renamed over, so the tool never reads half a file: a
  -- truncated config restarts the server with its AuthKey missing. `edit` turns
  -- the text into the new text, or returns nil and why not.
  local function writeConfigWith(edit)
    local path = at(M.paths.config)
    local text = readFile(path)
    if not text then return false, 'ServerConfig.toml is not in the server folder' end
    local new, why = edit(text)
    if not new then return false, why end
    local tmp = path .. '.rm-tmp'
    local f = io.open(tmp, 'wb')
    if not f then return false, 'cannot write ' .. tmp end
    f:write(new)
    f:close()
    -- os.rename cannot replace a file on Windows, so there it needs BeamMP's.
    local canReplace = (FS and FS.Rename) or not IS_WINDOWS
    if not (canReplace and rename(tmp, path)) then
      os.remove(tmp)
      for try = 1, 4 do
        f = io.open(path, 'wb')
        if f then f:write(new); f:close(); break end
        if try < 4 then pause(0.25) end
      end
    end
    if readFile(path) ~= new then return false, 'ServerConfig.toml did not take the change' end
    return true
  end

  local function writeConfig(value)
    return writeConfigWith(function (text)
      local new = M.rewriteMap(text, value)
      if not new then return nil, 'ServerConfig.toml has no Map line' end
      return new
    end)
  end

  -- For update.lua: can the tool's config check be made to fire, and fire it.
  function M.canNudge()
    local text = readFile(at(M.paths.config))
    return text ~= nil and M.respellReminder(text) ~= nil
  end

  function M.nudgeConfig()
    return writeConfigWith(function (text)
      local new = M.respellReminder(text)
      if not new then return nil, 'ServerConfig.toml has no UpdateReminderTime to change' end
      return new
    end)
  end

  -- Seconds between the Management Tool's config checks, nil when the probe did
  -- not find it checking.
  function M.checkEvery(info)
    local mt = type(info) == 'table' and info.mtconfig == 'True' and type(info.mt) == 'table' and info.mt
    local secs = mt and mt.checkRestartCfgTimer == 'True' and tonumber(mt.checkRestartCfgTimerSeconds)
    return (secs and secs > 0) and secs or nil
  end

  -- THE TOOL MISSES A CHANGE WRITTEN JUST AFTER A CHECK. It compares the file
  -- with a copy it takes as it re-arms, up to a few tenths of a second after
  -- each check, so a write in that gap is in the copy. Once a second while
  -- waiting (`s` is the waiting state, with its probe): every interval plus 2
  -- seconds UpdateReminderTime is respelt again. Never two in one interval:
  -- the second would spell it back to the copy.
  function M.renudge(s)
    if s.every == nil then
      local secs = M.checkEvery(s.probe)
      s.every = secs and (secs + 2) or false
      s.nudgeIn = s.every or 0
    end
    if not s.every then return false end
    s.nudgeIn = s.nudgeIn - 1
    if s.nudgeIn > 0 then return false end
    s.nudgeIn = s.every
    return M.canNudge() and M.nudgeConfig() == true
  end

  -- ---------------------------------------------------------------------------
  -- Who started this server
  -- ---------------------------------------------------------------------------
  -- The chain on Windows is BeamMP-Server -> cmd (io.popen) -> powershell, so
  -- the server is the grandparent of $PID and ITS parent tells us whether the
  -- Management Tool is in charge. The tool keeps its restart settings in
  -- user.config, and an unsaved setting is absent there, which means off.
  -- No double quotes inside: the whole thing rides in one cmd argument.
  local PS_PROBE = table.concat({
    "$p = Get-CimInstance Win32_Process -Filter ('ProcessId=' + $PID);",
    "$c = Get-CimInstance Win32_Process -Filter ('ProcessId=' + $p.ParentProcessId);",
    "$s = Get-CimInstance Win32_Process -Filter ('ProcessId=' + $c.ParentProcessId);",
    "$t = Get-CimInstance Win32_Process -Filter ('ProcessId=' + $s.ParentProcessId);",
    "'pid=' + $s.ProcessId; 'exe=' + $s.ExecutablePath; 'name=' + $s.Name;",
    "'cmd=' + $s.CommandLine; 'cwd=' + (Get-Location).Path; 'parent=' + $t.Name;",
    "if ($t.Name -like '*Management*') {",
    "  $u = Get-ChildItem -Path ($env:LOCALAPPDATA + '\\*\\BeamMP.Server.Management*\\*\\user.config')",
    "    -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1;",
    "  'mtconfig=' + [bool]$u;",
    "  if ($u) { $x = [xml](Get-Content -Raw $u.FullName);",
    "    foreach ($n in $x.configuration.userSettings.ChildNodes.setting) { 'mt.' + $n.name + '=' + $n.value } }",
    "}",
  }, ' ')

  -- /bin/sh from popen is a direct child, so $PPID is the server.
  local SH_PROBE = table.concat({
    'echo pid=$PPID;',
    'echo exe=$(readlink /proc/$PPID/exe);',
    'echo cwd=$(readlink /proc/$PPID/cwd);',
    'echo parent=$(ps -o comm= -p $(ps -o ppid= -p $PPID) 2>/dev/null);',
    "tr '\\000' '\\n' < /proc/$PPID/cmdline | tail -n +2 | sed 's/^/arg=/'",
  }, ' ')

  -- { pid, exe, name, cmd, cwd, parent, args = {}, mt = { setting = value } }.
  -- Blocks for a second or so on Windows, which is why it runs once, at the
  -- start of a switch, when no session is running.
  function M.probe()
    local info = { args = {}, mt = {} }
    local cmd = IS_WINDOWS
      and ('powershell -NoProfile -NonInteractive -Command "' .. PS_PROBE .. '"')
      or SH_PROBE
    local ok, pipe = pcall(M.sys.popen, cmd)
    if ok and pipe then
      for line in pipe:lines() do
        local k, v = line:match('^([%w%.]+)=(.*)$')
        if k then
          v = v:gsub('%s+$', '')
          if k == 'arg' then info.args[#info.args + 1] = v
          elseif k:sub(1, 3) == 'mt.' then info.mt[k:sub(4)] = v
          else info[k] = v end
        end
      end
      pipe:close()
    end
    info.pid = tonumber(info.pid)
    if not info.cwd or info.cwd == '' then
      ok, pipe = pcall(M.sys.popen, IS_WINDOWS and 'cd' or 'pwd')
      if ok and pipe then
        info.cwd = (pipe:read('l') or ''):gsub('%s+$', '')
        pipe:close()
      end
    end
    return info
  end

  -- { container, panel }: whether this server runs in a container, from what one
  -- leaves behind, so asking starts no process. Pterodactyl and Pelican set
  -- P_SERVER_UUID and run in /home/container; Docker leaves /.dockerenv, Podman
  -- /run/.containerenv. When the server exits its container stops, and takes any
  -- helper it started with it. Tests set hostingCache.
  M.hostingCache = nil
  function M.hosting()
    if M.hostingCache then return M.hostingCache end
    local h = { container = false, panel = false }
    if not IS_WINDOWS then
      if os.getenv('P_SERVER_UUID') or os.getenv('HOME') == '/home/container' then
        h.container, h.panel = true, true
      elseif exists('/.dockerenv') or exists('/run/.containerenv')
          or os.getenv('KUBERNETES_SERVICE_HOST') then
        h.container = true
      end
    end
    M.hostingCache = h
    return h
  end

  -- Seconds a self-stop has to wait on a game panel (see RESTART_SPACING).
  function M.restartHold(method)
    if method ~= 'exit' or not M.hosting().panel then return 0 end
    return math.max(0, boot().at + M.RESTART_SPACING - os.time())
  end

  local function serverPort()
    local text = readFile(at(M.paths.config)) or ''
    return tonumber(text:match('\n[ \t]*Port[ \t]*=[ \t]*(%d+)')) or 30814
  end

  -- Picks the method and says, in one sentence, what will happen. `noWatch` is
  -- the updater's when it has no config line to change (canNudge), so the tool's
  -- watch would never fire.
  function M.resolveRestart(info, noWatch)
    local want = cfg('mapRestart', 'auto')
    local underTool = type(info.parent) == 'string' and info.parent:lower():find('management') ~= nil
    local grace = cfg('mapRestartGrace', 90)
    local note
    local boxed = M.hosting().container
    if want == 'auto' then want = underTool and 'watch' or (boxed and 'exit' or 'relaunch') end
    if noWatch and want == 'watch' then
      want = 'relaunch'
      note = underTool and 'PhoenixRM restarts the server itself, outside the Management Tool.' or nil
    end
    if want == 'watch' and underTool and info.mtconfig == 'True' then
      local secs = M.checkEvery(info)
      if secs then
        -- Two intervals: room for the respell after a missed check (renudge).
        return 'watch', 2 * secs + 15, 'The Management Tool restarts the server within '
          .. secs .. ' seconds of the change.'
      end
      want = 'relaunch'
      note = "The Management Tool's config check is off, so PhoenixRM restarts "
        .. 'the server itself, outside the tool. Turn on "Check for config update '
        .. 'and restart" to keep the tool in charge.'
    end
    -- Only these two stop the server from here; watch leaves it to the tool.
    if (want == 'relaunch' or want == 'exit') and not M.sys.exit then
      return 'manual', grace, 'This BeamMP build cannot stop itself. Restart the server by hand to finish.'
    end
    if want == 'watch' then
      return 'watch', grace, 'Waiting up to ' .. grace .. ' seconds for the config '
        .. 'check to restart the server'
        .. (M.sys.exit and ', then PhoenixRM restarts it itself.' or '.')
    end
    if want == 'relaunch' then
      return 'relaunch', grace, note or 'PhoenixRM starts the server again once it has stopped.'
    end
    if want == 'exit' then
      return 'exit', grace, boxed
        and 'The server stops, and your host starts it again. If it stays off, start it from your panel.'
        or 'The server stops, and your service manager starts it again.'
    end
    return 'manual', grace, 'Restart the server by hand to finish.'
  end

  -- The helper that outlives this process. It waits until the old server is gone
  -- (its PID when the probe found one) AND its UDP port is free, then starts the
  -- same command line in the same folder, and gives up after five minutes.
  --
  -- THE PORT, NOT ONLY THE PID: a new server that cannot bind UDP shuts itself
  -- straight down, and the log says only "bind() failed".
  --
  -- A GRACEFUL EXIT CAN HANG, and the server sat down for minutes: still
  -- running after KILL_AFTER tries (about a second each), the old server is
  -- stopped hard. Everyone is off and the files are in by then.
  function M.relaunchScript(info)
    local cwd = (info.cwd and info.cwd ~= '') and info.cwd or '.'
    local port = serverPort()
    if IS_WINDOWS then
      local exe = (info.exe and info.exe ~= '') and info.exe or (cwd .. '\\BeamMP-Server.exe')
      local image = (info.name and info.name ~= '') and info.name or exe:match('[^\\/]+$')
      local command = (info.cmd and info.cmd ~= '') and info.cmd or ('"' .. exe .. '"')
      -- Full paths: with Git or Cygwin on PATH, `find` is the Unix one, every
      -- check reads as "gone", and the new server starts on top of the old.
      local sys32 = '%SystemRoot%\\System32\\'
      local lines = {
        '@echo off',
        'rem Written by PhoenixRM to restart the server. Safe to delete.',
        'title PhoenixRM: restarting BeamMP',
        'cd /d "' .. batQuote(cwd) .. '"',
        'set n=0',
        ':wait',
      }
      if info.pid then
        lines[#lines + 1] = sys32 .. 'tasklist.exe /NH /FI "PID eq ' .. info.pid .. '" 2>nul | '
          .. sys32 .. 'find.exe /I "' .. image .. '" >nul'
        lines[#lines + 1] = 'if errorlevel 1 goto free'
        lines[#lines + 1] = 'if %n% equ ' .. M.KILL_AFTER .. ' ' .. sys32 .. 'taskkill.exe /F /PID '
          .. info.pid .. ' >nul 2>&1'
        lines[#lines + 1] = 'goto again'
        lines[#lines + 1] = ':free'
      end
      for _, l in ipairs({
        sys32 .. 'netstat.exe -ano | ' .. sys32 .. 'find.exe "UDP" | '
          .. sys32 .. 'find.exe ":' .. port .. ' " >nul',
        'if errorlevel 1 goto start',
        ':again',
        'set /a n+=1',
        'if %n% geq 300 exit /b 1',
        sys32 .. 'PING.EXE -n 2 127.0.0.1 >nul',
        'goto wait',
        ':start',
        'start "BeamMP-Server" ' .. batQuote(command),
        '',
      }) do lines[#lines + 1] = l end
      return table.concat(lines, '\r\n')
    end
    local exe = (info.exe and info.exe ~= '') and info.exe or './BeamMP-Server'
    local argv = { shQuote(exe) }
    for _, a in ipairs(info.args or {}) do argv[#argv + 1] = shQuote(a) end
    local alive = info.pid and ('kill -0 ' .. info.pid .. ' 2>/dev/null || ') or ''
    local kill = info.pid and ('  [ $n -eq ' .. M.KILL_AFTER .. ' ] && kill -9 ' .. info.pid .. ' 2>/dev/null')
      or '  :'
    return table.concat({
      '#!/bin/bash',
      '# Written by PhoenixRM to restart the server. Safe to delete.',
      -- Anything inherited from the old server, closed. A socket still open here
      -- keeps its port. bash only: dash reads "exec 12>&-" as a command and exits.
      -- 255 is bash reading this file.
      'if [ -n "$BASH_VERSION" ]; then',
      '  for fd in /proc/$$/fd/*; do n=${fd##*/}',
      '    case $n in 0|1|2|255) ;; *) eval "exec $n>&-" ;; esac',
      '  done 2>/dev/null',
      'fi',
      'cd ' .. shQuote(cwd) .. ' || exit 1',
      'n=0',
      'while ' .. alive .. "ss -uln 2>/dev/null | grep -q ':" .. port .. " '; do",
      '  n=$((n+1)); [ $n -ge 300 ] && exit 1',
      kill,
      '  sleep 1',
      'done',
      'exec ' .. table.concat(argv, ' '),
      '',
    }, '\n')
  end

  local function scriptPath()
    return at(M.paths.data .. (IS_WINDOWS and '/relaunch.cmd' or '/relaunch.sh'))
  end

  -- NOT `start` FROM HERE. Anything this process starts inherits its open
  -- sockets and files, and `start` passes them on again, so the helper, and the
  -- server it starts, kept the old server's UDP socket and the new one could
  -- not bind its own port. Start-Process goes through ShellExecute, which
  -- inherits nothing. The cmd and powershell in between exit at once.
  local function spawnRelauncher(info)
    M.host.makeDirectory(at(M.paths.data))
    local path = scriptPath()
    local f = io.open(path, 'wb')
    if not f then return false end
    f:write(M.relaunchScript(info))
    f:close()
    local ok, res
    if IS_WINDOWS then
      local cwd = (info.cwd and info.cwd ~= '') and info.cwd or nil
      local abs = path
      if not abs:match('^%a:') and cwd then abs = cwd .. '\\' .. path end
      abs = abs:gsub('/', '\\')
      ok, res = pcall(M.sys.execute, 'powershell -NoProfile -NonInteractive -Command "'
        .. 'Start-Process -FilePath ' .. psQuote(abs)
        .. (cwd and (' -WorkingDirectory ' .. psQuote(cwd)) or '')
        .. ' -WindowStyle Minimized"')
    else
      local log = at(M.paths.data .. '/relaunch.log')
      ok, res = pcall(M.sys.execute, '(command -v bash >/dev/null && nohup bash ' .. shQuote(path)
        .. ' || nohup sh ' .. shQuote(path) .. ') > ' .. shQuote(log) .. ' 2>&1 < /dev/null &')
    end
    -- os.execute is true only for exit code 0: PowerShell exits 1 if Start-Process failed.
    return ok and res == true
  end

  local function stopServer(why)
    print('[PhoenixRM] Stopping the server (' .. why .. ')')
    -- For the next start: how long the server was down says whether the host
    -- started it again by itself.
    writeJson(dataPath('lastStop.json'), { at = os.time(), why = why })
    M.sys.exit()
  end

  -- For maps.lua itself, and update.lua, which restarts the same way.
  function M.spawnRelauncher(info) return spawnRelauncher(info) end
  function M.stopServer(why) return stopServer(why) end

  -- Move the zips, rewrite the config, then restart. Any failure before the
  -- config is written puts the zips back, and the server carries on as it was.
  function M.moveAndRestart()
    local s = M.state
    local target, from = s.target, s.fromEntry
    local client, store = clientDir(), storeDir()
    local moved = {}
    local function undo()
      for i = #moved, 1, -1 do rename(moved[i][2], moved[i][1]) end
    end

    if from and from.where == 'client' and from.zip and from.zip ~= target.zip then
      M.host.makeDirectory(store)
      local a, b = client .. '/' .. from.zip, store .. '/' .. from.zip
      local ok, err = move(a, b)
      if not ok then return fail(err) end
      moved[#moved + 1] = { a, b }
    end
    if target.where == 'store' then
      local a, b = store .. '/' .. target.zip, client .. '/' .. target.zip
      local ok, err = move(a, b)
      if not ok then undo(); return fail(err) end
      moved[#moved + 1] = { a, b }
    end

    local value = '/levels/' .. target.name .. '/info.json'
    local ok, err = writeConfig(value)
    if not ok then undo(); return fail(err) end
    -- In memory too, so a server that is never restarted still hands the new
    -- map to anyone joining. Harmless when it is.
    if MP.Set and MP.Settings and MP.Settings.Map ~= nil then
      pcall(MP.Set, MP.Settings.Map, value)
    end

    M.host.makeDirectory(at(M.paths.data))
    local f = io.open(pendingPath(), 'w')
    if f then
      f:write(M.host.jsonStringify({
        to = target.name, label = target.label, from = s.from, at = os.time(), method = s.method,
      }))
      f:close()
    end
    print(string.format('[PhoenixRM] Map switch: ServerConfig.toml now says %s (%s)',
      value, s.method))
    -- A panel writes its own Map at the next start: remember this one. Anywhere
    -- else the config just written holds it.
    if M.hosting().panel then writePin(target) else M.clearPin() end

    if s.method == 'relaunch' then
      if spawnRelauncher(s.probe) then return stopServer('map switch, relaunch') end
      s.method, s.note = 'manual', 'Could not start the relaunch helper. Restart the server by hand.'
    elseif s.method == 'exit' then
      return stopServer('map switch, exit')
    elseif s.method == 'watch' then
      s.phase, s.left = 'restarting', s.grace
      return
    end
    s.phase = 'staged'
    timerOff()
    print('[PhoenixRM] Map switch staged: restart the server to load ' .. target.label)
  end
end

-- ===========================================================================
-- SENDING TO THE LEAGUE MANAGER (prlm.lua)
-- ===========================================================================
-- curl in a process of its own, as discord.lua does. Without this an admin's
-- own PC sends the results.
function H.prlm(M, k)
  local at, jobDir, baseDir, writeFile = k.at, k.jobDir, k.baseDir, disk.write

  -- Process calls, as a table so the tests can stand in for them.
  M.sys = { popen = io.popen, execute = os.execute }
  M.canSend = true

  function M.cwd() return H.folder(M) end

  local JOB_FILES = { 'send.cfg', 'payload.json', 'send.code', 'send.resp', 'send.err',
                      'send.done', 'send.cmd', 'send.sh' }

  function M.clearJob()
    for _, name in ipairs(JOB_FILES) do os.remove(at(jobDir() .. '/' .. name)) end
  end

  -- The URL and the key are in send.cfg; a send posts payload.json, a ping
  -- posts nothing (a GET).
  function M.jobScript(job)
    local ua = 'PhoenixRaceManager/' .. tostring(M.host and M.host.RM_BUILD or '0')
    local body = job.kind == 'send' and ' --data-binary @payload.json' or ''
    if IS_WINDOWS then
      return table.concat({
        '@echo off',
        'rem Written by PhoenixRM to send results to the League Manager. Safe to delete.',
        'cd /d "%~dp0"',
        '"%SystemRoot%\\System32\\curl.exe" -sS --connect-timeout 15 --max-time ' .. M.SECONDS
          .. ' -A "' .. ua .. '" -K send.cfg' .. body
          .. ' -o send.resp -w "%%{http_code}" >send.code 2>send.err',
        '>send.done echo %errorlevel%',
        '',
      }, '\r\n')
    end
    return table.concat({
      '#!/bin/bash',
      '# Written by PhoenixRM to send results to the League Manager. Safe to delete.',
      -- The server's sockets, closed: see the relaunch helper above.
      'if [ -n "$BASH_VERSION" ]; then',
      '  for fd in /proc/$$/fd/*; do n=${fd##*/}',
      '    case $n in 0|1|2|255) ;; *) eval "exec $n>&-" ;; esac',
      '  done 2>/dev/null',
      'fi',
      'cd "$(dirname "$0")" || exit 1',
      'if ! command -v curl >/dev/null 2>&1; then echo 127 > send.done; exit 0; fi',
      'curl -sS --connect-timeout 15 --max-time ' .. M.SECONDS .. ' -A ' .. shQuote(ua)
        .. ' -K send.cfg' .. body .. " -o send.resp -w '%{http_code}' >send.code 2>send.err",
      'echo $? > send.done',
      '',
    }, '\n')
  end

  function M.spawn(path, dir) return H.spawn(M, path, dir) end

  M.CURL = {
    [6]    = 'could not look up the League Manager (is the server offline?)',
    [7]    = 'could not connect to the League Manager',
    [28]   = 'the League Manager took too long to answer',
    [35]   = 'the secure connection to the League Manager failed',
    [60]   = 'the secure connection to the League Manager failed (certificates)',
    [127]  = 'curl is not installed on this server',
    [9009] = 'curl.exe is missing (Windows 10 1803 and later include it)',
  }
  M.AGAIN = { [6] = true, [7] = true, [28] = true, [35] = true, [52] = true, [55] = true,
                  [56] = true }
  local PATHS = {
    send = '/api/v1/prm/submissions', ping = '/api/v1/prm/ping', tonight = '/api/v1/prm/tonight',
  }

  function M.start(job, link)
    if not M.online() then return false, 'this server does not go online by itself' end
    local cwd = M.cwd()
    if not cwd then return false, 'could not tell which folder the server runs in' end
    local dir = jobDir()
    M.host.makeDirectory(at(baseDir()))
    M.host.makeDirectory(at(dir))
    M.clearJob()
    local path = PATHS[job.kind]
    local cfg = 'url = "' .. link.site .. path .. '"\n'
      .. 'header = "Authorization: Bearer ' .. link.key .. '"\n'
      .. (job.kind == 'send' and 'header = "Content-Type: application/json"\n' or '')
    local script = dir .. (IS_WINDOWS and '/send.cmd' or '/send.sh')
    local wrote = writeFile(at(dir .. '/send.cfg'), cfg)
      and (job.kind ~= 'send' or writeFile(at(dir .. '/payload.json'), job.body))
      and writeFile(at(script), M.jobScript(job))
    if not wrote then
      M.clearJob()
      return false, 'could not write to ' .. dir
    end
    local abs = at(script)
    if not (abs:match('^%a:') or abs:sub(1, 1) == '/') then abs = cwd .. '/' .. abs end
    if not M.spawn(abs, abs:match('^(.*)/[^/]+$')) then
      M.clearJob()
      return false, 'could not start curl'
    end
    job.started = os.time()
    M.job = job
    return true
  end
end

return H
