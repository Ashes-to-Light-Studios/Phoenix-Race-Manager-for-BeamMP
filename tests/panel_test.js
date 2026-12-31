// The panel's controller, run (tests/lib/panel.js): what the server's messages
// do to it, and what its buttons send to the game. The template is only checked
// for the functions it calls. From the repo root: node tests/panel_test.js

const vm = require('vm');
const mount = require('./lib/panel.js');
const { check, same, done } = require('./lib/check.js')('panel_test');

const EVENTS = Object.keys(mount().handlers).filter((n) => n !== '$destroy');

// An admin's panel, logged in.
function admin(role) {
  const p = mount();
  p.emit('RaceManagerAuth', { success: true, role: role || 'admin' });
  return p;
}
const car = (id, status, more) => Object.assign({ id, name: 'Car ' + id, status, position: id }, more);
const sentBy = (p, fn) => { const n = p.sent.length; fn(); return p.sent.slice(n); };

// ---------------------------------------------------------------------------
// Opening, and the template
// ---------------------------------------------------------------------------
{
  const p = mount();
  check(p.sent.some((s) => s.includes('extensions.load("raceManager"); raceManager.requestState()')),
    'opening loads the client and asks for the state');
  check(!p.scope.isAdmin && !p.scope.showLogin, 'nobody is an admin, and no login is in the way');

  const html = p.template();
  const code = [...html.matchAll(/ng-[\w-]+="([^"]*)"/g), ...html.matchAll(/\{\{([\s\S]*?)\}\}/g)]
    .map((m) => m[1].replace(/&#39;/g, "'").replace(/'(?:\\.|[^'])*'/g, "''"));
  const called = new Set();
  code.forEach((c) => { for (const m of c.matchAll(/(?<![\w.$'])([A-Za-z_]\w*)\s*\(/g)) called.add(m[1]); });
  called.delete('in');   // ng-repeat="x in (...)"
  check(called.size > 500, 'the template calls functions (' + called.size + ')');
  same([...called].filter((n) => typeof p.scope[n] !== 'function'), [],
    'every function the template calls is on the scope: a button without one does nothing');

  // The parts share one scope: the second to set a name wipes the first's.
  const where = {};
  const DIR = 'ui/modules/apps/RaceManager/panel/';
  require('fs').readdirSync(DIR).filter((f) => f.endsWith('.js')).forEach((f) => {
    for (const m of require('fs').readFileSync(DIR + f, 'utf8').matchAll(/^ {6}\$scope\.(\w+) = (?:\{|function)/gm)) {
      (where[m[1]] = where[m[1]] || []).push(f);
    }
  });
  check(Object.keys(where).length > 500, 'the scope is read (' + Object.keys(where).length + ')');
  same(Object.keys(where).filter((n) => where[n].length > 1), [], 'no two parts set the same name');
}

// ---------------------------------------------------------------------------
// Tags. A browser says nothing about one left open: it closes it at the end of
// the block, and everything after it goes where it goes.
// ---------------------------------------------------------------------------
{
  const PANEL = 'ui/modules/apps/RaceManager/panel/';
  const VOID = new Set(['input', 'br', 'hr', 'img']);
  // Every tag with the ones it stands in: { tag, attrs, line, inside, wrong }.
  const walk = (html) => {
    const open = [], tags = [];
    const code = html.replace(/<!--[\s\S]*?-->/g, (c) => c.replace(/[^\n]/g, ' '));
    let wrong = null;
    for (const m of code.matchAll(/<(\/?)([a-zA-Z][\w-]*)((?:"[^"]*"|'[^']*'|[^'">])*)>/g)) {
      const at = { tag: m[2].toLowerCase(), attrs: m[3], line: code.slice(0, m.index).split('\n').length };
      if (m[1]) {
        const last = open.pop();
        if (!last || last.tag !== at.tag) {
          wrong = wrong || '</' + at.tag + '> on line ' + at.line + ' closes '
            + (last ? '<' + last.tag + '> from line ' + last.line : 'nothing');
        }
        continue;
      }
      at.inside = open.slice();
      tags.push(at);
      if (!VOID.has(at.tag) && !m[3].endsWith('/')) open.push(at);
    }
    return { tags, wrong: wrong || (open.length ? '<' + open[0].tag + '> from line ' + open[0].line + ' is left open' : null) };
  };
  const parts = require('fs').readdirSync(PANEL).filter((f) => f.endsWith('.html'));
  check(parts.length > 20, 'the template has parts (' + parts.length + ')');
  for (const f of parts) same(walk(require('fs').readFileSync(PANEL + f, 'utf8')).wrong, null, f + ' closes every tag it opens');

  // The timing row is up only while a clock runs, so nothing else may be in it.
  for (const [f, name] of [['driverbar.html', 'the driver bar'], ['header.html', 'the header']]) {
    const { tags } = walk(require('fs').readFileSync(PANEL + f, 'utf8'));
    const inTiming = (t) => t.inside.some((o) => /class="rm-timing"/.test(o.attrs));
    const buttons = tags.filter((t) => ['button', 'input'].includes(t.tag));
    check(tags.some((t) => /class="rm-timing"/.test(t.attrs)) && buttons.length > 5, name + ' has a timing row and buttons');
    same(buttons.filter(inTiming).length, 0, name + ': no button or slider is in the timing row');
    check(tags.some((t) => /class="rm-bar-corner"/.test(t.attrs) && !inTiming(t)), name + ': nor is its corner');
    check(tags.some((t) => /class="rm-laptime"/.test(t.attrs) && inTiming(t)), name + ': the lap time is');
  }
}

// ---------------------------------------------------------------------------
// The driver's view paints nothing behind itself, so each row that may show there
// (menu.css puts those second) needs the board's width and a background.
// ---------------------------------------------------------------------------
{
  const css = (f) => [...require('fs').readFileSync('ui/modules/apps/RaceManager/panel/' + f, 'utf8')
    .replace(/\/\*[\s\S]*?\*\//g, '').matchAll(/([^{}]+)\{([^{}]*)\}/g)]
    .map((m) => ({ on: m[1].split(',').map((s) => s.trim()), body: m[2] }));
  const second = css('menu.css').filter((r) => /(^|\s)order: 2;/.test(r.body)).flatMap((r) => r.on)
    .map((s) => s.replace('.rm-root > ', ''))
    .filter((s) => s !== '.rm-update-ask');   // never up in this view
  check(second.includes('.rm-login') && second.length > 8, 'the rows are found (' + second.length + ')');
  const bar = css('driverbar.css');
  const minimal = (row, what) => bar.some((r) => r.on.includes('.rm-minimal ' + row) && what.test(r.body));
  same(second.filter((row) => !minimal(row, /width: var\(--rm-lb-width/)), [], 'every one is as wide as the board');
  // A flag band has its own.
  same(second.filter((row) => row !== '.rm-flagband' && !minimal(row, /background-image:[^;]*--rm-panel-bg/)), [],
    'and has the bar\'s background');
  check(!minimal('.rm-flagband', /background/), 'which is not painted over a flag band');
}

// ---------------------------------------------------------------------------
// Nothing the game sends breaks the panel. An empty Lua list arrives as {}.
// ---------------------------------------------------------------------------
for (const name of EVENTS) {
  for (const data of [undefined, null, {}]) {
    let why = null;
    try { const p = mount(); p.emit(name, data); p.tick(1000); } catch (e) { why = e.message; }
    same(why, null, name + ' with ' + JSON.stringify(data));
  }
}
{
  const p = mount();
  p.emit('RaceManagerUpdate', { phase: 'racing', drivers: {} });
  check(Array.isArray(p.scope.drivers) && p.scope.drivers.length === 0, 'no drivers, sent as {}, is an empty list');
  p.emit('RaceManagerLayouts', { layouts: {}, map: 'italy' });
  check(Array.isArray(p.scope.layouts), 'and so is no layouts');
}

// ---------------------------------------------------------------------------
// Logging in
// ---------------------------------------------------------------------------
{
  const p = mount();
  p.scope.openLogin();
  p.scope.authUi.password = 'secret';
  p.call('login');
  check(p.last().endsWith("raceManager.login('secret')"), 'Login sends the password');
  p.emit('RaceManagerAuth', { success: false, wait: 60 });
  check(p.scope.authError && !p.scope.isAdmin && p.scope.showLogin, 'a wrong one is said, and the login stays up');
  same(p.scope.authWait, '60 seconds', 'with how long the login is locked');
  p.emit('RaceManagerAuth', { success: false, wait: 900 });
  same(p.scope.authWait, '15 minutes', 'in minutes once it is long');
  p.emit('RaceManagerAuth', { success: true, role: 'moderator' });
  check(p.scope.isAdmin && p.scope.isModerator() && !p.scope.isFullAdmin(), 'a moderator is an admin, not a full one');
  check(p.scope.authUi.password === '' && !p.scope.showLogin && !p.scope.authError, 'the box is emptied and closed');
  p.emit('RaceManagerAuth', { success: false, lapsed: true });
  check(!p.scope.isAdmin && p.scope.showLogin && !p.scope.authError, 'a lapsed login asks again and blames nobody');
  p.emit('RaceManagerAuth', { success: true });
  check(p.scope.isFullAdmin(), 'no role is a full admin (offline, or an older server)');
  p.call('logout');
  check(!p.scope.isAdmin && p.last() === 'raceManager.logout()', 'Log out does both halves');
}

// ---------------------------------------------------------------------------
// Typed text reaches Lua as one string, whatever is in it
// ---------------------------------------------------------------------------
// The strings in a line of Lua, or null when it does not read as Lua.
function luaStrings(code) {
  const out = [];
  let rest = '';
  for (let i = 0; i < code.length; i++) {
    const q = code[i];
    if (q !== "'" && q !== '"') { rest += q; continue; }
    let s = '';
    for (i++; code[i] !== q; i++) {
      if (i >= code.length || code[i] === '\n') return null;
      if (code[i] === '\\') i++;
      s += code[i];
    }
    out.push(s);
  }
  return rest.includes('\\') ? null : out;
}
{
  const NASTY = "O'Neil \"x\" ') os.exit() --\\";
  const p = admin();
  p.emit('RaceManagerRoute', { waypoints: [{ x: 0, y: 0, z: 0 }], editing: true });
  p.emit('RaceManagerMaps', { phase: 'idle', list: [{ name: NASTY, label: NASTY }] });
  p.emit('RaceManagerCup', { cupEnabled: true, cupExists: true });
  const boxes = {
    'the login': () => { p.scope.authUi.password = NASTY; p.call('login'); },
    'the admin password': () => { p.scope.authUi.newPassword = NASTY; p.call('changePassword'); },
    'the moderator password': () => { p.scope.authUi.newModPassword = NASTY; p.call('changeModPassword'); },
    'an account name': () => { p.scope.authUi.accountName = NASTY; p.call('accountAdd', 'admins'); },
    'a layout to load': () => { p.scope.layoutUi.selected = NASTY; p.call('loadLayout'); },
    'a layout to edit': () => { p.scope.layoutUi.selected = NASTY; p.call('editLayout'); },
    'a layout to delete': () => {
      p.scope.layoutUi.selected = NASTY; p.call('deleteLayout'); p.call('confirmLayoutAction');
    },
    'a points system': () => { p.scope.cupUi.saveName = NASTY; p.call('cupSavePreset'); },
    'a map': () => { p.call('mapsPick', { name: NASTY }); p.call('mapsSwitch'); },
    'a car class': () => { p.scope.garageClassUi.input[0] = NASTY; p.call('applyGarageClass', 0); }
  };
  for (const [what, press] of Object.entries(boxes)) {
    const sent = sentBy(p, press);
    const strings = sent.length ? luaStrings(sent[sent.length - 1]) : null;
    check(strings !== null && strings.includes(NASTY), what + ' arrives as typed: ' + sent[sent.length - 1]);
  }
  p.scope.cupUi.name = "O'Neil \"x\"";
  p.call('cupStart');
  same(luaStrings(p.last()), ["O'Neil x"], 'a cup name loses its double quotes');
  p.scope.cupUi.name = 'Winter \\';
  p.call('cupStart');
  same(luaStrings(p.last()), ['Winter \\'], 'and one that ends in a backslash still arrives');
}

// ---------------------------------------------------------------------------
// Race and Spectate: not offered to a driver still in a derby, who is refused
// ---------------------------------------------------------------------------
{
  const p = mount();
  const derby = (derbyPhase, status) => p.emit('RaceManagerDerby',
    { derbyPhase, players: [car(1, 'alive'), car(2, status)], boundary: {} });
  p.emit('RaceManagerUpdate', { phase: 'waiting', myPid: 2, drivers: [] });
  check(p.scope.entryOpen(), 'between sessions a driver can sit out');
  derby('forming', 'alive');
  check(!p.scope.entryOpen(), 'not from the derby grid');
  derby('running', 'alive');
  check(!p.scope.entryOpen(), 'nor while they are in it');
  derby('running', 'demolished');
  check(p.scope.entryOpen(), 'but once they are out of it, for the next');
  derby('idle', 'alive');
  check(p.scope.entryOpen(), 'and when it is over');
  p.emit('RaceManagerUpdate', { phase: 'racing', myPid: 2, drivers: [] });
  check(!p.scope.entryOpen(), 'and never during a race');
}

// ---------------------------------------------------------------------------
// A race, from the grid to the flag
// ---------------------------------------------------------------------------
{
  const p = admin();
  same(sentBy(p, () => p.call('generateGrid')), ['raceManager.generateGrid()'], 'Generate Grid');
  const grid = (...status) => p.emit('RaceManagerUpdate', { phase: 'grid', readyCheck: true, totalLaps: 5,
    drivers: status.map((s, i) => car(i + 1, s)) });

  grid('called', 'called');
  check(p.scope.readyNobody(), 'nobody is ready');
  grid('gridded', 'called');
  same(p.scope.readyCount(), { ready: 1, total: 2 }, 'one of two is ready');
  same(sentBy(p, () => p.call('startCountdown')), [], 'starting without somebody asks first');
  same(p.scope.readyUi.confirm, 'countdown', 'which start it was is remembered');
  same(sentBy(p, () => p.call('readyConfirmStart')), ['raceManager.startCountdown()'], 'and yes starts it');
  grid('gridded', 'gridded');
  same(sentBy(p, () => p.call('startRace')), ['raceManager.startRace()'], 'with everyone ready it just starts');

  p.emit('RaceManagerCountdown', { count: 3 });
  p.emit('RaceManagerUpdate', { phase: 'racing', totalLaps: 5, flag: 'yellow', drivers: [car(1, 'racing'), car(2, 'dnf')] });
  same([p.scope.phase, p.scope.flag], ['racing', 'yellow'], 'the phase and the flag follow the server');
  p.emit('RaceManagerUpdate', { phase: 'racing', totalLaps: 5, flag: 'purple', drivers: [] });
  same(p.scope.flag, 'green', 'a flag it does not know is green');
  p.emit('RaceManagerUpdate', { phase: 'racing', totalLaps: 5, drivers: [car(1, 'racing'), car(2, 'waiting', { unlisted: true })] });
  same([p.scope.drivers.length, p.scope.notInField.length, p.scope.everyDriver.length], [1, 1, 2],
    'a driver left off the grid is on no board, and still on the admin list');
}

// ---------------------------------------------------------------------------
// Settings boxes: sent as typed, never half typed, never typed over
// ---------------------------------------------------------------------------
{
  const p = admin();
  const update = (more) => p.emit('RaceManagerUpdate', Object.assign({ phase: 'waiting', drivers: {}, totalLaps: 5 }, more));
  update();
  p.scope.settingsUi.laps = 12;
  same(sentBy(p, () => p.call('applyRaceLimits')), ['raceManager.setRaceLimits(12, 0, "laps")'], 'a lap race has no clock');
  update();
  same(p.scope.settingsUi.laps, 12, 'a broadcast with the old value leaves the box alone');
  update({ totalLaps: 20 });
  same(p.scope.settingsUi.laps, 20, 'a value that moved on the server is shown');
  p.scope.settingsUi.laps = '';
  same(sentBy(p, () => p.call('applyRaceLimits')), [], 'an empty box is still being typed in');
  p.scope.settingsUi.laps = 20;
  p.scope.settingsUi.raceMins = 2.5;
  same(sentBy(p, () => p.call('setRaceLimitMode', 'timed')), ['raceManager.setRaceLimits(20, 150, "timed")'],
    'switching to a timed race sends the clock at once, in seconds');
  p.scope.settingsUi.raceMins = '';
  same(sentBy(p, () => p.call('applyRaceLimits')), [], 'and an empty clock is not a lap race');

  p.scope.settingsUi.resets = -7;
  same(sentBy(p, () => p.call('applyMaxResets')), ['raceManager.setMaxResets(-1)'], 'any negative is unlimited resets');
  p.scope.settingsUi.resets = '';
  same(sentBy(p, () => p.call('applyMaxResets')), [], 'an empty resets box sends nothing');

  p.scope.settingsUi.cpSkipWarnings = '';
  same(sentBy(p, () => p.call('applyCpSkip')), [], 'one empty box holds the whole skip rule back');
  const on = sentBy(p, () => p.call('toggleCpSkip'));
  check(on.length === 1 && on[0].startsWith('raceManager.setCheckpointSkip(true, 1, '),
    'but its switch works, with the value the server has: ' + on[0]);

  // Track limits: its own switch and boxes, the skips' penalty.
  check(!p.scope.cutRules(), 'with both rules off the penalty boxes are closed');
  same(sentBy(p, () => p.call('toggleTrackLimits')), ['raceManager.setTrackLimits(true)'], 'track limits: the switch');
  const limits = { enabled: true, warnings: 2, keep: 90 };
  update({ trackLimits: limits, myCpSkip: { warn: 0, pen: 0, lift: 0, limitWarn: 1 } });
  check(p.scope.cutRules() && !p.scope.cpSkipEnabled, 'on, they are open with checkpoint skips off');
  same([p.scope.settingsUi.limitWarnings, p.scope.settingsUi.limitKeep], [2, 90], 'the boxes show the server\'s values');
  same(p.scope.trackLimitLabel(), '2 warnings, then +5.0s', 'and the rule in a line');
  same(p.scope.myCpLabel(), 'TL 1/2', 'the driver sees the warnings used');
  check(p.scope.cpWarnShown({ limitWarn: 1 }) && p.scope.cpWarnLabel({ limitWarn: 1 }) === 'TL 1/2'
    && !p.scope.cpWarnShown({}), 'so does the board, on the rows that have any');
  same([p.scope.cutLapsLabel(undefined), p.scope.cutLapsLabel(1), p.scope.cutLapsLabel(2)],
    ['', '1 lap cut', '2 laps cut'], 'laps that set no time are counted beside the name');
  p.scope.settingsUi.limitWarnings = 5;
  update({ trackLimits: limits });
  same(p.scope.settingsUi.limitWarnings, 5, 'a broadcast leaves what is being typed');
  same(sentBy(p, () => p.call('applyTrackLimits')), ['raceManager.setTrackLimits(nil, 5, 90)'], 'the boxes are sent together');
  p.scope.settingsUi.limitKeep = '';
  same(sentBy(p, () => p.call('applyTrackLimits')), [], 'and not with one empty');
  update({ trackLimits: undefined });
  check(!p.scope.trackLimit.enabled, 'a server without the rule has it off');
}

// ---------------------------------------------------------------------------
// Race control
// ---------------------------------------------------------------------------
{
  const p = admin();
  const field = (rows, more) => p.emit('RaceManagerUpdate', Object.assign(
    { phase: 'racing', sessionKind: 'race', totalLaps: 9, drivers: rows, bf: { seconds: 10, laps: 3, stalls: 2 } }, more));
  field([car(7, 'racing', { currentLap: 3 }), car(8, 'dnf'), car(9, 'dnf', { away: true })]);
  same(p.scope.stewardDrivers().map((d) => d.id), [7, 8], 'racing, or out and still here: not one who left');
  same(sentBy(p, () => p.call('steward', 'black')), [], 'nothing is sent with no driver picked');
  p.call('stewardPick', p.scope.drivers[0]);
  p.scope.stewardUi.reason = "It's on camera";
  const black = sentBy(p, () => p.call('steward', 'black'));
  check(black.length === 1 && black[0].startsWith("raceManager.steward(7, 'black', ") && black[0].includes("'It\\'s on camera'"),
    'a black flag names the driver and the reason: ' + black[0]);
  p.scope.stewardUi.penalty = 5000;
  const time = sentBy(p, () => p.call('stewardTime', 1));
  check(time.length === 1 && time[0].startsWith('raceManager.stewardTime(7, 600, '), 'ten minutes is the most at once: ' + time[0]);
  same(sentBy(p, () => p.call('stewardTime', -1)), [], 'no time to take off a driver with no penalty');
  field([car(7, 'racing', { currentLap: 3 })], { bf: { seconds: 10, laps: 3, stalls: 0 } });
  check(!p.scope.stewardCan('black'), 'no black flag on a track with nowhere to serve it');
  field([car(8, 'racing')]);
  same(sentBy(p, () => p.call('steward', 'dq')), [], 'nothing is sent for a driver who has gone');
}

// ---------------------------------------------------------------------------
// After the race
// ---------------------------------------------------------------------------
{
  const p = admin();
  p.emit('RaceManagerUpdate', { phase: 'finished', sessionKind: 'race', drivers: [car(1, 'finished'), car(2, 'finished')] });
  p.emit('RaceManagerReview', { minutes: 5, state: 'provisional', most: 5, rulings: {}, list: {}, drivers: [
    { pid: 1, name: 'Ann', status: 'finished', place: 1, laps: 5, pen: 0 },
    { pid: 2, name: 'Bob', status: 'finished', place: 2, laps: 4, pen: 5 }] });
  check(p.scope.revShown(), 'the strip is up');
  same(p.scope.rev.drivers.map(p.scope.revLabel), ['P1 Ann', 'P2 Bob \u00B7 +5.0s'], 'each with their place and penalty');
  p.call('revPick', p.scope.rev.drivers[0]);
  check(!p.scope.revCan('lapup') && !p.scope.revCan('untime') && p.scope.revCan('lapdown'),
    'the winner has every lap and no penalty to take off');
  p.scope.revUi.reason = 'jump start';
  p.scope.revUi.seconds = '';
  const five = sentBy(p, () => p.call('revTime', 1));
  check(five.length === 1 && five[0].startsWith("raceManager.stewardTime(1, 5, 'jump start'"),
    'an empty box adds 5 seconds: ' + five[0]);
  p.call('revPick', p.scope.rev.drivers[1]);
  same(p.scope.revUi.reason, '', "one driver's reason is not the next one's");
  check(p.scope.revCan('lapup') && p.scope.revCan('untime'), 'a lap down and penalized: both can be put right');
  same(sentBy(p, () => p.call('revOp', 'undo', 3)), ["raceManager.reviewOp('undo', 3)"], 'Undo names the ruling');
  same(sentBy(p, () => p.call('revOp', 'final')), ["raceManager.reviewOp('final', nil)"], 'Make final');
}

// ---------------------------------------------------------------------------
// Notices: the flag first, one at a time, none lost to a flood
// ---------------------------------------------------------------------------
{
  const p = mount();
  const say = (kind, msg) => p.emit('RaceManagerNotice', { kind, msg });
  const up = () => p.scope.notice && p.scope.notice.msg;
  say('grid', 'one'); say('grid', 'two');
  same(up(), 'one', 'the first stays up');
  p.tick(9000);
  same(up(), 'two', 'then the next, when its time is over');
  p.tick(300);
  say('flag', 'CAUTION');
  same([up(), !!p.scope.band], ['CAUTION', true], 'a flag goes over it, on the band');
  say('flag', 'GREEN');
  same(up(), 'GREEN', 'and only the latest flag is shown');
  p.tick(4500);
  same(up(), 'two', 'what it covered too soon to be read comes back');
  p.tick(300);
  check(!p.scope.band, 'and the band has gone');
  p.tick(9000);
  same(up(), null, 'nothing is left up');

  for (let i = 0; i < 30; i++) say('grid', 'spin ' + i);
  say('session', 'heat');
  same(up(), 'heat', 'a flood does not bury what matters');
  p.tick(9000 * 40);
  same(up(), null, 'and it runs out');
}

// ---------------------------------------------------------------------------
// The driver's own clock
// ---------------------------------------------------------------------------
{
  const p = mount();
  p.emit('RaceManagerLapTime', { running: true, elapsed: 10, lap: 2 });
  p.tick(200);
  same(p.scope.lapElapsed().toFixed(1), '10.2', 'it runs between two readings');
  p.emit('RaceManagerLapDone', { lapTime: 61.2345, lap: 2, delta: -0.5 });
  check(p.scope.lapHolding(), 'a lap time is held');
  same(p.scope.formatLap(p.scope.lapHold.lapTime), '1:01.234', 'to the thousandth');
  p.tick(3200);
  check(!p.scope.lapHolding(), 'for three seconds');
  p.emit('RaceManagerLapTime', { running: false });
  p.tick(200);
  const idle = p.timers();
  p.tick(5000);
  check(p.scope.lapElapsed() === null && p.timers() <= idle, 'and the clock stops with the car');
  same([p.scope.formatLap(null), p.scope.formatLap(5), p.scope.formatDelta(0.25), p.scope.formatDelta(-1)],
    ['-', '0:05.000', '+0.250', '-1.000'], 'how times are written');
  same([p.scope.deltaClass(-1), p.scope.deltaClass(1), p.scope.deltaClass(0)],
    ['rm-delta-faster', 'rm-delta-slower', ''], 'green is faster');
}

// ---------------------------------------------------------------------------
// Layouts
// ---------------------------------------------------------------------------
{
  const p = admin();
  p.emit('RaceManagerLayouts', { map: 'italy', layouts: [{ name: 'Oval', checkpoints: {} }, { name: 'Long', checkpoints: {} }] });
  p.scope.layoutUi.name = 'New one';
  same(sentBy(p, () => p.call('saveLayout')), [], 'nothing placed, nothing saved');
  p.emit('RaceManagerRoute', { waypoints: [{ x: 0, y: 0, z: 0 }, { x: 9, y: 0, z: 0 }], editing: true });
  same(sentBy(p, () => p.call('saveLayout')), ["raceManager.saveLayout('New one', false)"], 'a new name is saved');
  p.scope.layoutUi.name = 'oval';
  same(sentBy(p, () => p.call('saveLayout')), [], 'a name in use asks first, in any case');
  p.call('cancelLayoutAction');
  same(sentBy(p, () => p.call('confirmLayoutAction')), [], 'and no is no');
  p.scope.layoutUi.selected = 'Oval';
  same(sentBy(p, () => p.call('deleteLayout')), [], 'Delete asks first');
  same(sentBy(p, () => p.call('confirmLayoutAction')), ["raceManager.deleteLayout('Oval')"], 'and yes deletes it');
}

// ---------------------------------------------------------------------------
// The garage list: a list that arrives late is not the newest
// ---------------------------------------------------------------------------
{
  const p = admin();
  const list = (boot, seq, cars) => p.emit('RaceManagerGarage', { boot, seq, garage: cars, garageEnforce: true });
  list(1, 5, [{ name: 'a', spawn: true }, { name: 'b' }]);
  list(1, 4, {});
  same(p.scope.garage.length, 2, 'an older list is dropped');
  same(p.scope.garageSpawnable.map((g) => g.index), [1], 'only a car with its parts can be taken, counted as Lua does');
  list(2, 1, {});
  same(p.scope.garage.length, 0, 'a restarted server counts from the start again');
}

// ---------------------------------------------------------------------------
// AI drivers
// ---------------------------------------------------------------------------
{
  const p = admin();
  const up = (more) => p.emit('RaceManagerUpdate', Object.assign({ phase: 'waiting', drivers: {} }, more));
  const AI = { can: true, count: 4, fill: false, low: 60, high: 90, nerve: 50, cars: 'mine', car: 'Covet', road: 11,
    share: false, max: 15, coming: 0, drivers: { 1: { pid: 11, name: 'AI Alder', skill: 70, by: 'Ann' } } };
  const applied = (call) => JSON.parse(vm.runInNewContext(call.slice(call.indexOf('jsonDecode(') + 11, call.lastIndexOf('), '))));
  up({});
  same(p.scope.bots, null, 'a server without them: no tab');
  up({ bots: { n: 1, road: 11 } });
  same(p.scope.bots.n, 1, 'one with them says how many');
  same(sentBy(p, () => p.call('menuTab', 'bots')).includes('raceManager.botsRequest()'), true, 'the tab asks for the rest as it opens');
  p.emit('RaceManagerBots', AI);
  same(p.scope.aiUi.edit.count, 4, 'and fills its boxes');
  const page = require('fs').readFileSync('ui/modules/apps/RaceManager/panel/bots.html', 'utf8');
  same(['pace', 'line', 'none'].map((k) => page.split(`ng-if="bots.lap === '${k}'"`).length - 1), [1, 1, 1], 'one hint for each kind of lap on record');
  check(!p.scope.aiChanged(), 'nothing to apply yet');
  p.scope.aiUi.edit.count = 6;
  p.emit('RaceManagerBots', Object.assign({}, AI, { coming: 1 }));
  same([p.scope.aiUi.edit.count, p.scope.ai.coming], [6, 1], 'what is being typed stays while they come and go');
  p.scope.aiUi.edit.names = ' Rusty \n\nJoe ';
  const sent = sentBy(p, () => p.call('aiApply', false));
  same(applied(sent[0]).names, ['Rusty', 'Joe'], 'names, one per line');
  same([applied(sent[0]).count, applied(sent[0]).cars, sent[0].endsWith(', false)')], [6, undefined, true], 'Apply keeps the car');
  p.emit('RaceManagerBots', Object.assign({}, AI, { count: 6 }));
  same(p.scope.aiUi.edit.count, 6, "and the server's answer is what shows");
  check(sentBy(p, () => p.call('aiApply', true))[0].endsWith(', true)'), 'Use my car takes the car along');
  p.emit('RaceManagerBots', Object.assign({}, AI, { car: undefined, count: 0, drivers: {} }));
  p.scope.aiUi.edit.count = 3;
  check(sentBy(p, () => p.call('aiApply', false))[0].endsWith(', true)'), 'the first Apply takes the car along too');
  p.emit('RaceManagerBots', Object.assign({}, AI, { car: undefined, count: 3, drivers: {} }));
  check(sentBy(p, () => p.call('aiNone'))[0].endsWith(', false)'), 'sending them home needs no car');
  p.emit('RaceManagerBots', Object.assign({}, AI, { car: undefined, cars: 'garage' }));
  check(sentBy(p, () => p.call('aiApply', false))[0].endsWith(', false)'), 'nor does the Garage List');
}

// ---------------------------------------------------------------------------
// The event loop
// ---------------------------------------------------------------------------
{
  const LOOP = { name: 'Friday', n: 1, of: 2, stage: 'practice', what: 'quali', track: 'GP', left: 90, joined: 3, need: 2 };
  const d = mount();
  const up = (p, more) => p.emit('RaceManagerUpdate', Object.assign({ phase: 'waiting', drivers: {} }, more));
  up(d, {});
  same(d.scope.loop, null, 'no loop, nothing to join');
  up(d, { loop: LOOP });
  same(d.scope.loopNow(), 'Practice: qualifying is called in 1:30', 'a driver sees what is next, and when');
  d.tick(20000);
  same(d.scope.loopNow(), 'Practice: qualifying is called in 1:10', 'and the clock runs with nothing sent');
  up(d, { loop: Object.assign({}, LOOP, { left: 71 }) });
  same(d.scope.loopNow(), 'Practice: qualifying is called in 1:10', 'a send rounded the other way does not move it');
  up(d, { loop: Object.assign({}, LOOP, { short: true, joined: 1, left: 30 }) });
  same(d.scope.loopNow(), 'Waiting for 1 more driver to join', 'too few: it waits');
  same(sentBy(d, () => d.call('loopJoin')), ['raceManager.setSpectating(false)'], 'JOIN');
  same(sentBy(d, () => d.call('loopLeave')), ['raceManager.setSpectating(true)'], 'Leave, at once between sessions');
  up(d, { phase: 'racing', loop: Object.assign({}, LOOP, { stage: 'run', what: 'race', left: undefined }) });
  same(sentBy(d, () => d.call('loopLeave')), [], 'in a race it asks: it is a retirement');
  same(sentBy(d, () => d.call('loopLeave')), ['raceManager.setSpectating(true)'], 'then goes');
  up(d, {});
  same(d.scope.loop, null, 'stopped, it is gone');

  // In or out is on the driver's own send alone: JOIN hangs on it.
  up(d, { loop: LOOP, youSpectating: true });
  check(d.scope.spectating === true, 'out of the loop, the panel knows it and offers JOIN');
  up(d, { loop: LOOP });
  check(d.scope.spectating === true, 'everybody\'s send does not say, and changes nothing');
  up(d, { loop: LOOP, youSpectating: false });
  check(d.scope.spectating === false, 'in, it offers Leave');
  d.emit('RaceManagerRoute', { waypoints: {}, youSpectating: true });
  check(d.scope.spectating === true, 'a panel rebuilt by the pause menu hears it from the client');

  const p = admin();
  const json = (s) => JSON.parse(vm.runInNewContext(s.replace('raceManager.loopOp(', '(')));
  p.emit('RaceManagerLayouts', { layouts: [{ name: 'GP', checkpoints: {} }, { name: 'Strip', drag: true, checkpoints: {} }] });
  up(p, { loops: { list: {} }, layoutName: 'GP' });
  same(p.scope.loops.list, [], 'an admin with none saved');
  p.call('loopEdit', null);
  same(p.scope.loopPlaces('race'), ['GP'], 'a drag strip is not offered');
  check(p.scope.loopProblem() !== '', 'a loop with no name cannot be saved');
  const e = p.scope.loopUi.edit;
  e.name = 'Friday';
  e.events[0].before = 2.5; e.events[0].quali = 0; e.events[0].length = 'laps'; e.events[0].laps = 12;
  p.call('loopAdd', 'derby');
  check(p.scope.loopProblem().includes('needs an arena'), 'nor a derby with no arena');
  p.call('loopRemove', 1);
  same(p.scope.loopProblem(), '', 'now it can');
  const saved = json(sentBy(p, () => p.call('loopSave'))[0]);
  same([saved.op, saved.loop.name, saved.loop.after], ['save', 'Friday', 'again'], 'Save sends the whole loop');
  same([saved.loop.events[0].before, saved.loop.events[0].quali, saved.loop.events[0].laps], [150, 0, 12],
    'its minutes in seconds');
  same(p.scope.loopUi.edit, null, 'and closes the editor');

  const list = [{ name: 'Friday', after: 'loop', next: 'Late', events: [{ kind: 'race', track: 'GP' }, { kind: 'derby', track: 'Bowl' }] }];
  up(p, { loops: { list } });
  same(p.scope.loopFacts(p.scope.loops.list[0]), '1 race, 1 derby, then Late', 'a saved loop in a line');
  same(json(sentBy(p, () => p.call('loopStart', list[0]))[0]), { name: 'Friday', op: 'start' }, 'Start, with no points to lose');
  p.scope.cup.standings = [{ name: 'A', total: 3 }];
  same(sentBy(p, () => p.call('loopStart', list[0])), [], 'over a cup with points it asks');
  same(sentBy(p, () => p.call('loopStart', list[0])).length, 1, 'then starts');
  same(sentBy(p, () => p.call('loopDelete', list[0])), [], 'Delete asks');
  same(json(sentBy(p, () => p.call('loopDelete', list[0]))[0]).op, 'delete', 'then deletes');
  up(p, { loop: LOOP });
  same(sentBy(p, () => p.call('loopStop')), [], 'Stop asks');
  same(json(sentBy(p, () => p.call('loopStop'))[0]).op, 'stop', 'then stops');
  const m = admin('moderator');
  m.scope.cup.standings = [{ name: 'A', total: 3 }];
  check(m.scope.loopBlock().includes('admin password'), 'a moderator cannot reset a cup with points');
}

// ---------------------------------------------------------------------------
// The race view: an admin at the wheel has the driver's HUD and one row
// ---------------------------------------------------------------------------
{
  const at = (p, phase, myStatus, more) => p.emit('RaceManagerUpdate', Object.assign({ phase, myStatus,
    sessionKind: phase === 'qualifying' ? 'quali' : 'race', myPid: 0, drivers: [car(0, myStatus), car(1, 'racing')] }, more));
  const p = admin();
  const slim = () => p.scope.raceView() && p.scope.minimalMode();
  const whole = () => !p.scope.raceView() && !p.scope.minimalMode();

  at(p, 'waiting', 'waiting');
  check(whole(), 'race view: not between sessions');
  at(p, 'grid', 'gridded');
  check(whole(), 'race view: not on the grid, where Start Countdown is on the panel');
  p.call('menuTab', 'race');
  at(p, 'countdown', 'gridded');
  check(slim() && !p.scope.menu.open, 'race view: from the countdown, and the open panel closes');
  at(p, 'racing', 'racing');
  check(slim(), 'race view: through the race');
  at(p, 'racing', 'finished');
  check(whole(), 'race view: home, and the whole panel is back while others race');
  at(p, 'racing', 'dnf');
  check(whole(), 'race view: and when out');
  at(p, 'racing', 'racing', { youSpectating: true });
  check(whole(), 'race view: and when watching');
  at(p, 'qualifying', 'qualifying', { youSpectating: false });
  check(slim(), 'race view: in qualifying too');

  // The whole panel, asked for: until the session ends.
  at(p, 'racing', 'racing');
  p.call('raceViewSet', false);
  check(whole() && p.scope.raceViewOff(), 'Full panel: the whole panel, and a way back');
  p.call('menuTab', 'garage');
  p.call('raceViewSet', true);
  check(slim() && !p.scope.menu.open, 'Race view: back, and the panel opened meanwhile closes');
  p.call('raceViewSet', false);
  at(p, 'racing', 'racing');
  check(whole(), 'Full panel stays through the race');
  at(p, 'finished', 'finished');
  at(p, 'countdown', 'gridded');
  check(slim(), 'and the next session has the race view again');

  // Keep open, with a panel open, keeps what it says.
  at(p, 'waiting', 'waiting');
  p.call('toggleAutoSlim');
  p.call('menuTab', 'race');
  at(p, 'racing', 'racing');
  check(whole() && p.scope.menuShowing() && p.scope.raceViewOff(), 'Keep open: the open panel stays through the start');
  p.call('menuClose');
  check(slim(), 'closed, the race view takes over');
  p.call('toggleAutoSlim');

  // The board follows the race, not the tab an admin was last in.
  at(p, 'waiting', 'waiting');
  p.call('menuTab', 'derby');
  check(p.scope.derbyBoardOnly(), 'on the Derby tab an admin has the derby board');
  at(p, 'racing', 'racing');
  check(slim() && !p.scope.derbyBoardOnly() && !p.scope.dragBoardOnly(), 'racing, the race board');

  // The derby: form-up has its buttons, the running derby the row.
  at(p, 'waiting', 'waiting');
  const derby = (phase, status) => p.emit('RaceManagerDerby', { derbyPhase: phase,
    players: [{ id: 0, name: 'Me', status }, { id: 1, name: 'Bo', status: 'alive' }] });
  derby('forming', 'alive');
  check(whole(), 'derby: Start Derby is on the panel');
  derby('running', 'alive');
  check(slim() && p.scope.derbyBoardOnly(), 'derby: running, the race view on the derby board');
  same(sentBy(p, () => p.call('raceViewEnd')), ['raceManager.derbyEnd()'], 'derby: End ends the derby');
  derby('running', 'out');
  check(whole(), 'derby: out, the whole panel');
  derby('idle', 'out');

  at(p, 'racing', 'racing');
  p.scope.wheelUi.end = true;
  same(sentBy(p, () => p.call('raceViewEnd')), ['raceManager.endRace()'], 'End ends the race');
  check(!p.scope.wheelUi.end, 'and stops asking');

  // What came in meanwhile.
  const hits = (incidents) => p.emit('RaceManagerIncidents', { on: true, count: incidents + 3, incidents, list: [] });
  hits(0);
  same(p.scope.raceNews(), '', 'nothing new, nothing said');
  hits(1);
  same(p.scope.raceNews(), '1 incident', 'an incident while racing is counted');
  hits(4);
  same(p.scope.raceNews(), '4 incidents', 'and the next');
  p.call('raceViewSet', false);
  hits(5);
  p.call('raceViewSet', true);
  same(p.scope.raceNews(), '', 'seen on the panel, they are not new');
  hits(7);
  same(p.scope.raceNews(), '2 incidents', 'only what came after');
  hits(1);
  same(p.scope.raceNews(), '1 incident', 'a new race counts from nothing');
  p.emit('RaceManagerIncidents', { on: false });
  same(p.scope.raceNews(), '', 'with the list off there are none');

  // A driver's view is what it was, and logging in at the wheel keeps it.
  const d = mount();
  at(d, 'racing', 'racing');
  check(d.scope.minimalMode() && !d.scope.raceView() && !d.scope.raceViewOff(), 'a driver has no race control');
  at(d, 'racing', 'dnf');
  check(d.scope.minimalMode(), 'and keeps the leaderboard once out');
  at(d, 'racing', 'racing');
  d.emit('RaceManagerAuth', { success: true, role: 'moderator' });
  check(d.scope.minimalMode() && d.scope.raceView(), 'a moderator logging in at the wheel gets the row, not the panel');

  same(sentBy(p, () => p.call('openLobby')), ['raceManager.lobbyToggle()'], 'Lobby asks the game for the page');

  // Nothing of the panel's race control is left under the race view.
  const rc = require('fs').readFileSync('ui/modules/apps/RaceManager/panel/racecontrol.html', 'utf8');
  const tops = [...rc.replace(/<!--[\s\S]*?-->/g, '').matchAll(/^  <div [^>]*?ng-if="([^"]*)"/gm)].map((m) => m[1]);
  check(tops.length >= 7, 'race control is found (' + tops.length + ')');
  same(tops.filter((c) => !c.includes('!minimalMode()')), [], 'every block of it steps aside');
}

// ---------------------------------------------------------------------------
// Preferences, and closing
// ---------------------------------------------------------------------------
{
  const p = mount();
  p.call('toggleCollapsed');
  same(mount({ prefs: Object.fromEntries(p.prefs) }).scope.hudCollapsed, true, 'a preference is there next time');
  let why = null;
  try { mount({ prefs: { 'raceManager.lb.folds': 'not json', 'raceManager.lb.barScale': '99', 'raceManager.lb.opacity': 'null' } }); }
  catch (e) { why = e.message; }
  same(why, null, 'and a damaged one does not stop the panel');

  p.emit('RaceManagerNotice', { kind: 'grid', msg: 'x' });
  p.emit('$destroy');
  same(p.sent.slice(-2), ['raceManager.setEditorOpen(false)', 'raceManager.setDerbyEditorOpen(false)'],
    'closing the panel tells the game that no editor is open');
}

done();
