// The panel's controller, running in Node: the game, the page and the clock are
// stand-ins, app.js is the real one. From the repo root:
//
//   const panel = require('./lib/panel.js')();
//   panel.emit('RaceManagerAuth', { success: true, role: 'admin' });
//   panel.scope.startQualifying();
//   panel.last();        // the last Lua the panel sent to the game
//   panel.tick(500);     // half a second passes
//
// There is no template here: an ng-if's child scope is not tested by this.

const fs = require('fs');
const vm = require('vm');

const DIR = 'ui/modules/apps/RaceManager/';
const file = (name) => fs.readFileSync(DIR + name, 'utf8');
// Joined as tools/deploy.py does it.
const read = (name) => file(name).replace(/.*@include (\S+).*\n/g, (line, part) => file(part));

function element() {
  return {
    addEventListener() {}, removeEventListener() {}, appendChild() {}, setAttribute() {},
    querySelector: () => null, querySelectorAll: () => [],
    getBoundingClientRect: () => ({ left: 0, top: 0, width: 400, height: 600, right: 400, bottom: 600 }),
    classList: { toggle() {}, add() {}, remove() {}, contains: () => false },
    style: { setProperty() {}, removeProperty() {} }, parentElement: null
  };
}

// opts.prefs: what localStorage held before the panel opened.
module.exports = function mount(opts) {
  opts = opts || {};
  let now = 1000000, nextId = 1;
  const timers = new Map(), sent = [], handlers = {}, watchers = [], logged = [];
  const store = new Map(Object.entries(opts.prefs || {}));

  const add = (fn, ms, every) => { timers.set(nextId, { fn, at: now + (ms || 0), every }); return nextId++; };
  const clear = (id) => timers.delete(id);

  // --- Angular's part ------------------------------------------------------
  const scope = {};
  const value = (w) => (typeof w.what === 'function' ? w.what(scope)
    : w.what.split('.').reduce((o, k) => (o === null || o === undefined ? undefined : o[k]), scope));
  let queue = [];
  function digest() {
    for (let round = 0; round < 20; round++) {
      const jobs = queue; queue = [];
      jobs.forEach((fn) => fn(scope));
      let moved = jobs.length > 0;
      watchers.forEach((w) => {
        const v = value(w), key = w.deep ? JSON.stringify(v) : v;
        if (!w.seen || !Object.is(key, w.key)) {
          const old = w.seen ? w.last : v;
          w.seen = true; w.key = key; w.last = v; moved = true;
          w.fn(v, old, scope);
        }
      });
      if (!moved) return;
    }
    throw new Error('the digest never settled');
  }
  scope.$on = (name, fn) => { (handlers[name] = handlers[name] || []).push(fn); };
  scope.$evalAsync = (fn) => { if (fn) queue.push(fn); };
  scope.$watch = (what, fn, deep) => { watchers.push({ what, fn, deep }); };
  const $interval = (fn, ms) => add(fn, ms, ms || 1);
  $interval.cancel = clear;

  // --- The page and the game -----------------------------------------------
  class Clock extends Date { static now() { return now; } }
  const document = Object.assign(element(), {
    createElement: element, createElementNS: element, elementFromPoint: () => null
  });
  const localStorage = {
    getItem: (k) => (store.has(k) ? store.get(k) : null),
    setItem: (k, v) => store.set(k, String(v)), removeItem: (k) => store.delete(k)
  };
  const log = (...a) => logged.push(a.join(' '));
  let directive;
  const context = {
    angular: { module: () => ({ directive(name, def) { directive = def[def.length - 1](); return this; } }) },
    bngApi: { engineLua(code, back) { sent.push(code); if (back && opts.reply) back(opts.reply(code)); } },
    window: { localStorage, innerWidth: 1920, innerHeight: 1080 },
    document, localStorage, Date: Clock,
    console: { log, warn: log, error: log, info: log },
    ResizeObserver: class { observe() {} unobserve() {} disconnect() {} },
    setTimeout: (fn, ms) => add(fn, ms), clearTimeout: clear
  };
  vm.runInNewContext(read('app.js'), context, { filename: DIR + 'app.js' });
  const controller = directive.controller;
  controller[controller.length - 1](scope, [element()], $interval);
  digest();

  return {
    scope, sent, logged, handlers, prefs: store, digest,
    template: () => read('app.html'),
    last: () => sent[sent.length - 1],
    // As guihooks delivers it: outside a digest, one follows.
    emit(name, data) { (handlers[name] || []).forEach((fn) => fn({}, data)); digest(); },
    // A click: the handler, then a digest.
    call(name, ...args) { const r = scope[name](...args); digest(); return r; },
    tick(ms) {
      const until = now + ms;
      for (;;) {
        let id = null;
        timers.forEach((t, i) => { if (t.at <= until && (id === null || t.at < timers.get(id).at)) id = i; });
        if (id === null) break;
        const t = timers.get(id);
        now = Math.max(now, t.at);
        if (t.every) t.at += t.every; else timers.delete(id);
        t.fn(); digest();
      }
      now = until;
    },
    timers: () => timers.size
  };
};
