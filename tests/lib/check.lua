-- One test file's checks. From the repo root:
--
--   local check, done = dofile('tests/lib/check.lua')('pit_test')
--   check(laps == 3, 'what must hold')
--   done()   -- the last line: prints the count, and exits 1 if any failed

return function (name)
  local checks, fails = 0, 0
  -- The plugin's own lines can be switched off by a test's print = ...
  local say = print
  local function check(cond, msg)
    checks = checks + 1
    if not cond then fails = fails + 1; say('FAIL: ' .. msg) end
  end
  local function done()
    if fails == 0 then return say(name .. ': ' .. checks .. ' checks, 0 failures') end
    say(name .. ': ' .. fails .. ' FAILURES of ' .. checks .. ' checks')
    os.exit(1)
  end
  return check, done
end
