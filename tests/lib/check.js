// One Node test file's checks, as check.lua is for the Lua ones:
//
//   const { check, same, done } = require('./lib/check.js')('panel_test');
//   check(laps === 3, 'what must hold');
//   same(panel.last(), 'raceManager.startRace()', 'what was sent');
//   done();   // the last line: prints the count, and exits 1 if any failed

module.exports = function (name) {
  let checks = 0, fails = 0;
  function check(cond, msg) {
    checks++;
    if (!cond) { fails++; console.log('FAIL: ' + msg); }
  }
  function same(got, want, msg) {
    const g = JSON.stringify(got), w = JSON.stringify(want);
    check(g === w, msg + (g === w ? '' : ': got ' + g + ', wanted ' + w));
  }
  function done() {
    if (!fails) { console.log(name + ': ' + checks + ' checks, 0 failures'); return; }
    console.log(name + ': ' + fails + ' FAILURES of ' + checks + ' checks');
    process.exitCode = 1;
  }
  return { check, same, done };
};
