// The Lights app's own script, on stand-in lamps: what it draws for each thing
// lua/ge/extensions/raceManager/lights.lua sends. From the repo root:
//   node tests/lights_app_test.js

const fs = require('fs');
const vm = require('vm');

let checks = 0, fails = 0;
function check(ok, what) {
  checks++;
  if (!ok) { fails++; console.log('FAIL: ' + what); }
}

let now = 1000;
class Clock extends Date { static now() { return now; } }

function node() {
  return { attrs: {}, textContent: '',
    setAttribute(k, v) { this.attrs[k] = v; }, removeAttribute(k) { delete this.attrs[k]; },
    getComputedTextLength: () => 100 };
}
function svg() {
  const race = [0, 1, 2, 3, 4].map(node), drag = [0, 1, 2, 3, 4].map(node), one = {};
  return { race, one,
    querySelectorAll: (q) => (q.includes('.rml-race') ? race : drag),
    querySelector: (q) => (one[q] = one[q] || node()) };
}
const wide = svg(), tall = svg(), classes = new Set(), timers = [];
const root = { clientWidth: 500, clientHeight: 170,
  querySelector: (q) => (q === 'svg.rml-wide' ? wide : tall),
  classList: { toggle(c, on) { if (on) { classes.add(c); } else { classes.delete(c); } } } };

let directive;
const on = {};
vm.runInNewContext(fs.readFileSync('ui/modules/apps/RaceManagerLights/app.js', 'utf8'), {
  angular: { module: () => ({ directive(name, def) { directive = def[def.length - 1](); return this; } }) },
  window: {}, Date: Clock,
  setTimeout: (fn) => timers.push(fn), clearTimeout() {}
});
const controller = directive.controller;
controller[controller.length - 1]({ $on(name, fn) { on[name] = fn; } }, [root]);

const send = (data) => on.RaceManagerLights({}, data);
const caption = () => wide.one['.rml-cap'].textContent;
const big = (s) => s.one['.rml-big'].textContent;
const bigClass = () => wide.one['.rml-big'].attrs.class;
const lamps = () => wide.race.map((n) => n.attrs.class.replace('rml-lamp', '').trim());

// The derby's countdowns: a number where the lamps were.
send({ light: 'derbyOut', warn: { left: 4.21 } });
check(classes.has('rml-bigmode') && !classes.has('rml-hidden'), 'out of bounds shows the big number');
check(big(wide) === '4.3' && big(tall) === '5', 'tenths when wide, seconds when tall: ' + big(wide) + ', ' + big(tall));
check(caption() === 'OUT OF BOUNDS', 'and says why: ' + caption());
check(/rml-big-out/.test(bigClass()), 'in red');
send({ light: 'derbyStop', warn: { left: 8 } });
check(big(wide) === '8.0' && caption() === 'VEHICLE STOPPED', 'stopped: ' + big(wide) + ' ' + caption());
check(/rml-big-stop/.test(bigClass()) && !/rml-big-out/.test(bigClass()), 'in its own color');

// The ruling, once the countdown is gone.
send({ light: 'off', moment: 'demolished', hold: 6 });
check(caption() === 'DEMOLISHED' && !classes.has('rml-bigmode'), 'demolished: ' + caption());
check(lamps().every((c) => /rml-k/.test(c)), 'on black lamps');
now += 7000;
timers[timers.length - 1]();
check(classes.has('rml-hidden'), 'and it goes out by itself');

// The pit stop, drawn by the same number.
send({ light: 'pit', pit: { left: 3.2, extra: 5 } });
check(big(wide) === '3.2' && caption() === 'PIT STOP · +5s PENALTY', 'the pit stop: ' + big(wide) + ' ' + caption());
check(!/rml-big-(out|stop|go)/.test(bigClass()), 'in white');
send({ light: 'off', moment: 'pitGo', hold: 2 });
check(big(wide) === 'GO!' && /rml-big-go/.test(bigClass()), 'and its GO in green');
now += 3000;

// Track limits: the black and white flag, and what it cost.
const tallCaption = () => tall.one['.rml-cap'].textContent;
for (const [limits, wideSays, tallSays] of [
  [{ warn: 1, of: 3 }, 'TRACK LIMITS · WARNING 1/3', 'WARNING 1/3'],
  [{ warn: 3, of: 3 }, 'TRACK LIMITS · LAST WARNING', 'LAST WARNING'],
  [{ sec: 5 }, 'TRACK LIMITS · +5s PENALTY', '+5s PENALTY'],
  [{ lift: true }, 'TRACK LIMITS · LIFT OFF', 'LIFT OFF'],
  [{ sec: 2.5, lift: true }, 'TRACK LIMITS · +2.5s · LIFT OFF', '+2.5s · LIFT OFF'],
  [{ lap: 2 }, 'TRACK LIMITS · NO TIME LAP 2', 'NO TIME LAP 2'],
  [{}, 'TRACK LIMITS · NO LAP TIME', 'NO LAP TIME']]) {
  send({ light: 'cutLap', moment: 'limits', hold: 5, limits });
  check(caption() === wideSays && tallCaption() === tallSays, caption() + ' / ' + tallCaption());
}
check(lamps().every((c) => /rml-d rml-blink/.test(c)), 'on five black and white lamps, flashing');
send({ light: 'cutLap' });
check(caption() === 'TRACK LIMITS · NO LAP TIME', 'a push under it leaves it up');
now += 6000;
timers[timers.length - 1]();
check(caption() === 'NO TIME THIS LAP' && tallCaption() === 'NO TIME', 'then the lap, until the line: ' + caption());
check(lamps().filter((c) => /rml-d/.test(c)).length === 1 && !lamps().some((c) => /blink/.test(c)), 'on one lamp, steady');
send({ light: 'off' });
check(classes.has('rml-hidden'), 'and it goes out');
send({ light: 'red', moment: 'limits', hold: 5, limits: { warn: 1, of: 3 } });
check(caption() === 'RED FLAG', 'a red flag stays on top');

// Every light and moment the client can send has words of its own.
const lua = fs.readFileSync('lua/ge/extensions/raceManager/lights.lua', 'utf8');
const names = new Set();
for (const m of lua.matchAll(/return '(\w+)'/g)) { names.add(m[1]); }
for (const m of lua.match(/local HOLD = \{([\s\S]*?)\n\}/)[1].matchAll(/(\w+) =/g)) { names.add(m[1]); }
['tree', 'off'].forEach((n) => names.delete(n));
check(names.size > 20 && names.has('derbyOut') && names.has('demolished'), 'the names are found: ' + names.size);
for (const name of names) {
  now += 10000;
  if (name === 'count') { continue; }   // numbered: count1 to count3
  send(new RegExp('\\b' + name + ' = \\d').test(lua) ? { light: 'off', moment: name, hold: 3 } : { light: name });
  check(caption() !== 'LIGHTS' && caption() !== '', name + ' has a caption');
}

console.log(fails ? `lights_app_test: ${fails} FAILURES of ${checks} checks`
  : `lights_app_test: ${checks} checks, 0 failures`);
process.exit(fails ? 1 : 0);
