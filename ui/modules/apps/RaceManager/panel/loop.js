      // ----------------------------------------------------------------
      // The event loop (server/RaceManager/loop.lua)
      // ----------------------------------------------------------------
      // `loop` is the one running, for everyone, null when none is. `loops` is the
      // saved ones: admins' own sends only, and null for a server without them.
      $scope.loop = null;
      $scope.loops = null;
      // Behind a dot: the tab is an ng-if and its rows an ng-repeat. `edit` is the
      // copy being edited (null: none), `was` the name it was saved under.
      $scope.loopUi = { edit: null, was: '', menu: null, start: '', remove: '', stop: false, leave: false };

      // The server sends only on a change while everyone waits, so the clock runs here.
      var loopEndsAt = 0, loopTicker = null;
      function loopTick(on) {
        if (on && !loopTicker) { loopTicker = $interval(function () {}, 1000); }
        if (!on && loopTicker) { $interval.cancel(loopTicker); loopTicker = null; }
      }
      $scope.$on('$destroy', function () { loopTick(false); });

      function takeLoop(l) {
        var was = $scope.loop;
        $scope.loop = l && typeof l === 'object' && l.name ? l : null;
        l = $scope.loop;
        var at = l && typeof l.left === 'number' ? Date.now() + l.left * 1000 : 0;
        // Every send rounds the time left up: only a real change moves the clock.
        if (!at || !loopEndsAt || !was || was.stage !== l.stage || Math.abs(at - loopEndsAt) > 1500) {
          loopEndsAt = at;
        }
        loopTick(loopEndsAt > 0 && !l.short);
        if (!l) { $scope.loopUi.stop = false; $scope.loopUi.leave = false; }
      }
      function takeLoops(l) {
        $scope.loops = {
          list: toArray(l.list).map(function (x) {
            x.events = toArray(x.events);
            return x;
          }),
          last: l.last || null,
          broken: l.broken || null
        };
      }

      function loopClock() {
        if (!loopEndsAt) { return ''; }
        var s = Math.max(Math.ceil((loopEndsAt - Date.now()) / 1000), 0);
        return Math.floor(s / 60) + ':' + (s % 60 < 10 ? '0' : '') + (s % 60);
      }
      // What the loop is doing, and for how long.
      $scope.loopNow = function () {
        var l = $scope.loop;
        if (!l) { return ''; }
        var at = loopClock();
        if (l.stage === 'practice') {
          if (l.short) {
            var more = Math.max((l.need || 1) - (l.joined || 0), 1);
            return 'Waiting for ' + more + ' more driver' + (more === 1 ? '' : 's') + ' to join';
          }
          if (l.what === 'derby') { return 'The derby is called in ' + at; }
          return 'Practice: ' + (l.what === 'quali' ? 'qualifying' : 'the race') + ' is called in ' + at;
        }
        if (l.stage === 'grid') {
          return (l.what === 'quali' ? 'Qualifying' : l.what === 'derby' ? 'The derby' : 'The race')
            + ' starts once everyone is ready' + (at ? ', in ' + at + ' at the latest' : '');
        }
        if (l.stage === 'run') {
          if (l.what === 'derby') { return 'Derby' + (at ? ', ' + at + ' left at most' : ''); }
          return l.what === 'quali' ? 'Qualifying' : 'Racing';
        }
        if (l.thenRace) { return 'Qualifying is over: the race grid in ' + at; }
        if (l.up) { return 'Results. Next: ' + l.up + ' in ' + at; }
        return 'Results of the last event' + (l.again ? '. A new cup starts in ' + at : '');
      };

      // In and out, at any time. Leaving a race under way is retiring, so it asks.
      $scope.loopJoin = function () { $scope.setSpectating(false); };
      $scope.loopLeave = function () {
        if ($scope.canRetire() && !$scope.loopUi.leave) { $scope.loopUi.leave = true; return; }
        $scope.loopUi.leave = false;
        $scope.setSpectating(true);
      };

      // --- Race control ----------------------------------------------------
      function loopSend(op, more) {
        var d = more || {};
        d.op = op;
        bngApi.engineLua('raceManager.loopOp(' + luaStr(JSON.stringify(d)) + ')');
      }
      $scope.loopSkip = function () { loopSend('skip'); };
      $scope.loopResume = function () { loopSend('resume'); };
      $scope.loopStop = function () {
        if (!$scope.loopUi.stop) { $scope.loopUi.stop = true; return; }
        $scope.loopUi.stop = false;
        loopSend('stop');
      };
      $scope.loopSkipTitle = function () {
        var s = $scope.loop && $scope.loop.stage;
        return s === 'practice' ? 'Call the grid now'
          : s === 'grid' ? 'Put everyone on their place and start'
          : s === 'run' ? 'End this session now' : 'Go on now';
      };
      // Why none can be started now, '' when one can.
      $scope.loopBlock = function () {
        if ($scope.sessionRunning() || $scope.derbyActive()) { return 'A session is on: end it first.'; }
        if ($scope.cup.standings.length && !$scope.isFullAdmin()) {
          return 'The cup has points, and starting a loop resets them: that needs the admin password.';
        }
        return '';
      };
      // Starting one ends the cup there is, so over points it asks.
      $scope.loopStart = function (l) {
        if ($scope.loopBlock()) { return; }
        if ($scope.cup.standings.length && $scope.loopUi.start !== l.name) {
          $scope.loopUi.start = l.name;
          return;
        }
        $scope.loopUi.start = '';
        loopSend('start', { name: l.name });
      };
      $scope.loopDelete = function (l) {
        if ($scope.loopUi.remove !== l.name) { $scope.loopUi.remove = l.name; return; }
        $scope.loopUi.remove = '';
        loopSend('delete', { name: l.name });
      };
      $scope.loopCancel = function () { $scope.loopUi.start = ''; $scope.loopUi.remove = ''; };
      $scope.loopFacts = function (l) {
        var derbies = l.events.filter(function (e) { return e.kind === 'derby'; }).length;
        var races = l.events.length - derbies;
        return [races && plural(races, 'race'), derbies && (derbies + (derbies === 1 ? ' derby' : ' derbies'))]
          .filter(Boolean).join(', ')
          + (l.after === 'stop' ? ', then stops' : l.after === 'loop' ? ', then ' + l.next : ', then starts over');
      };

      // --- The editor ------------------------------------------------------
      // In minutes here, in seconds on the server.
      function mins(s) { return Math.round((Number(s) || 0) / 6) / 10; }
      function secs(m) { return typeof m === 'number' ? Math.round(m * 60) : undefined; }
      function editable(l) {
        return {
          name: l.name || '', minDrivers: l.minDrivers, gridTime: l.gridTime, breakTime: l.breakTime,
          after: l.after, next: l.next || '',
          events: l.events.map(function (e) {
            return { kind: e.kind, track: e.track, before: mins(e.before), rules: e.rules || '',
                     quali: mins(e.quali), length: e.length || 'rules', laps: e.laps || 5, time: mins(e.time) || 10,
                     lives: e.lives || 1, limit: mins(e.limit) || 10 };
          })
        };
      }
      $scope.loopEdit = function (l) {
        $scope.loopUi.menu = null;
        $scope.loopUi.was = l ? l.name : '';
        $scope.loopUi.edit = editable(l || { minDrivers: 2, gridTime: 90, breakTime: 60, after: 'again', events: [] });
        if (!l) { $scope.loopAdd('race'); }
      };
      $scope.loopClose = function () { $scope.loopUi.edit = null; $scope.loopUi.menu = null; };
      // On the track (or arena) that is loaded, as the likely one.
      $scope.loopAdd = function (kind) {
        var names = $scope.loopPlaces(kind);
        var on = kind === 'derby' ? $scope.loadedArena : $scope.loadedLayout;
        $scope.loopUi.edit.events.push({
          kind: kind, track: names.indexOf(on) >= 0 ? on : (names[0] || ''), before: kind === 'derby' ? 2 : 5,
          rules: '', quali: 5, length: 'rules', laps: 5, time: 10, lives: 1, limit: 10
        });
      };
      $scope.loopMove = function (i, by) {
        var ev = $scope.loopUi.edit.events, to = i + by;
        if (to < 0 || to >= ev.length) { return; }
        ev.splice(to, 0, ev.splice(i, 1)[0]);
        $scope.loopUi.menu = null;
      };
      $scope.loopRemove = function (i) {
        $scope.loopUi.edit.events.splice(i, 1);
        $scope.loopUi.menu = null;
      };
      // Drag strips are run from the Drag tab.
      $scope.loopPlaces = function (kind) {
        var from = kind === 'derby' ? $scope.derbyLayouts
          : $scope.layouts.filter(function (l) { return l.drag !== true; });
        return from.map(function (l) { return l.name; });
      };
      $scope.loopGone = function (e) { return !!e.track && $scope.loopPlaces(e.kind).indexOf(e.track) < 0; };
      $scope.loopOthers = function () {
        return !$scope.loops ? [] : $scope.loops.list.map(function (l) { return l.name; })
          .filter(function (n) { return n !== $scope.loopUi.was; });
      };
      $scope.loopMenu = function (key) { $scope.loopUi.menu = $scope.loopUi.menu === key ? null : key; };
      $scope.loopPick = function (on, field, value) {
        on[field] = value;
        $scope.loopUi.menu = null;
      };
      // Why it cannot be saved yet, '' when it can. The server checks again.
      $scope.loopProblem = function () {
        var e = $scope.loopUi.edit, name = (e && e.name || '').trim();
        if (!e) { return ''; }
        if (!name) { return 'Give it a name.'; }
        if (/[^A-Za-z0-9 \-_.]/.test(name)) { return 'A name takes letters, digits, spaces and - _ . only.'; }
        if (!e.events.length) { return 'Add a race or a derby.'; }
        for (var i = 0; i < e.events.length; i++) {
          if (!e.events[i].track) {
            return 'Event ' + (i + 1) + (e.events[i].kind === 'derby' ? ' needs an arena.' : ' needs a track.');
          }
        }
        if (e.after === 'loop' && !e.next) { return 'Pick the loop that comes next.'; }
        var taken = $scope.loopOthers().some(function (n) { return n.toLowerCase() === name.toLowerCase(); });
        return taken ? 'There is a loop called that already.' : '';
      };
      $scope.loopSave = function () {
        if ($scope.loopProblem()) { return; }
        var e = $scope.loopUi.edit;
        loopSend('save', { was: $scope.loopUi.was || undefined, loop: {
          name: e.name.trim(), minDrivers: e.minDrivers, gridTime: e.gridTime, breakTime: e.breakTime,
          after: e.after, next: e.after === 'loop' ? e.next : undefined,
          events: e.events.map(function (x) {
            var out = { kind: x.kind, track: x.track, before: secs(x.before), rules: x.rules || undefined };
            if (x.kind === 'derby') { out.lives = x.lives; out.limit = secs(x.limit); return out; }
            out.quali = secs(x.quali);
            out.length = x.length;
            out.laps = x.laps;
            out.time = secs(x.time);
            return out;
          })
        } });
        $scope.loopClose();
      };
