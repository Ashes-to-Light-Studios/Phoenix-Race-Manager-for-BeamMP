      // ----------------------------------------------------------------
      // DRAG RACING: broadcasts in, commands out
      // ----------------------------------------------------------------
      // Overwrite an input only while it still shows the last server value
      // `seen` (eight inputs, hence the helper).
      function dragSeed(key, uiKey, value) {
        if (value === undefined || value === null) { return; }
        if (dragCfgSeen[key] === null || $scope.dragUi[uiKey] === dragCfgSeen[key]
            || Number($scope.dragUi[uiKey]) === dragCfgSeen[key]) {
          $scope.dragUi[uiKey] = value;
        }
        dragCfgSeen[key] = value;
      }

      $scope.$on('RaceManagerDrag', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          var d = $scope.drag;
          // Absent is not empty: a lane report leaves the ladder, entrants and
          // rules out, so only fields that arrived are written.
          function take(key, target, fallback) {
            if (data[key] === undefined || data[key] === null) { return; }
            d[target || key] = data[key];
            if (fallback !== undefined && d[target || key] === null) {
              d[target || key] = fallback;
            }
          }
          d.phase = data.dragPhase || 'idle';
          if (d.phase !== 'staging' && $scope.readyUi.confirm === 'drag') {
            $scope.readyUi.confirm = null;
          }
          take('format'); take('lanes'); take('advance'); take('cut');
          take('roundLimit'); take('tree'); take('seed'); take('timeout');
          take('stripLanes'); take('stripGates');
          take('round'); take('roundLabel'); take('roundSide');
          take('roundCount'); take('passIndex'); take('passCount');
          if (data.practice !== undefined) { d.practice = data.practice === true; }
          if (data.stageMode !== undefined) { d.stageMode = data.stageMode; }
          if (data.autoStart !== undefined) { d.autoStart = data.autoStart === true; }
          if (data.stageWait !== undefined) { d.stageWait = data.stageWait; }
          if (data.dialIn !== undefined) { d.dialIn = data.dialIn === true; }
          if (data.breakout !== undefined) { d.breakout = data.breakout !== false; }
          if (data.repair !== undefined) { d.repair = data.repair !== false; }
          if (data.refuel !== undefined) { d.refuel = data.refuel !== false; }
          // Ladder, field, finishing order and `champion` only arrive on a full
          // broadcast; absence must not clear the winner mid-pass.
          if (data.entrants !== undefined) {
            d.entrants = toArray(data.entrants);
            d.board = toArray(data.board);
            d.finishOrder = toArray(data.finishOrder);
            d.champion = data.champion || null;
          }
          d.current = (data.current && typeof data.current === 'object')
            ? data.current : null;
          // Rules re-seed only while the strip is empty (the server refuses
          // mid-pass changes anyway).
          if (!$scope.dragActive()) {
            dragSeed('format', 'format', data.format);
            dragSeed('lanes', 'lanes', data.lanes);
            dragSeed('advance', 'advance', data.advance);
            dragSeed('cut', 'cut', data.cut);
            dragSeed('rounds', 'rounds', data.roundLimit);
            dragSeed('tree', 'tree', data.tree);
            dragSeed('seed', 'seed', data.seed);
            dragSeed('timeout', 'timeout', data.timeout);
            $scope.dragUi.dialIn = d.dialIn;
            $scope.dragUi.breakout = d.breakout;
            $scope.dragUi.stageMode = d.stageMode;
            $scope.dragUi.autoStart = d.autoStart;
            $scope.dragUi.repair = d.repair;
            $scope.dragUi.refuel = d.refuel;
            dragSeed('stageWait', 'stageWait', data.stageWait);
          }
          // The dial box follows this driver's own entry, so somebody who set
          // one on a previous evening sees it rather than an empty field.
          var me = $scope.dragMyEntry();
          if (me && me.dial != null && $scope.dragUi.dial === '') {
            $scope.dragUi.dial = me.dial;
          }
          buildBoardDrag();
        });
      });

      // The lights, pushed by the Lua module as they change.
      $scope.$on('RaceManagerDragTree', function (event, data) {
        $scope.$evalAsync(function () {
          $scope.dragLight.stage = (data && data.stage) || 'off';
          $scope.dragLight.lane  = data && data.lane;
          $scope.dragLight.delay = (data && data.delay) || 0;
          $scope.dragLight.dial  = data && data.dial;
          $scope.dragLight.prestaged = !!(data && data.prestaged);
          $scope.dragLight.staged    = !!(data && data.staged);
          $scope.dragLight.rollup    = !!(data && data.rollup);
        });
      });

      // This driver's own numbers, the moment they have them.
      $scope.$on('RaceManagerDragRun', function (event, data) {
        $scope.$evalAsync(function () {
          // `clear` (slip expired) and `aborted` (waved off) both mean no run to
          // show.
          if (!data || data.clear || data.aborted) {
            $scope.dragLast = { rt: null, et: null, speed: null, foul: false };
            return;
          }
          $scope.dragLast = { rt: data.rt, et: data.et, speed: data.speed,
                              foul: data.foul === true };
          // A solo practice pass goes on the practice list, as a lap does. A
          // pass with no time still gets a row: the driver ran it.
          if (data.practice === true) {
            var et = (typeof data.et === 'number') ? data.et : null;
            if (et !== null && ($scope.practiceBest === null || et < $scope.practiceBest)) {
              $scope.practiceBest = et;
            }
            var prev = $scope.practiceLaps[0];
            $scope.practiceLaps.unshift({
              lap: data.pass || ($scope.practiceLaps.length + 1),
              time: et,
              delta: (et !== null && prev && typeof prev.time === 'number')
                ? et - prev.time : null,
              rt: (typeof data.rt === 'number') ? data.rt : null,
              speed: (typeof data.speed === 'number') ? data.speed : null,
              foul: data.foul === true
            });
            if ($scope.practiceLaps.length > 10) { $scope.practiceLaps.pop(); }
          }
        });
      });

      // --- what the panel asks about the ladder ---------------------------
      // Cars on the strip, from placement to the result hold: every mid-pass
      // rule is gated on this.
      $scope.dragActive = function () {
        var p = $scope.drag.phase;
        return p === 'staging' || p === 'tree' || p === 'running' || p === 'result';
      };
      // A ladder exists at all. Distinct from the above: between passes there
      // is a tournament running and nothing on the strip.
      $scope.dragLive = function () {
        return $scope.drag.phase !== 'idle';
      };
      // The drag board: an admin's by tab, a driver's while a ladder runs. Defers
      // to derbyBoardOnly (a live derby has cars in an arena now), and for a
      // driver to a live race session, as the derby board does: a ladder left
      // built between passes must not cover the race table.
      $scope.dragBoardOnly = function () {
        if ($scope.derbyBoardOnly()) { return false; }
        return $scope.boardByMode() ? $scope.isMode('drag')
          : ($scope.dragLive() && !$scope.raceSessionLive());
      };
      // MY OWN ROW, marked by the Lua module before the board got here -- the
      // server sends one broadcast to everybody and cannot address it. Used for
      // the driver's own dial-in box and for highlighting them on the board.
      $scope.dragMyEntry = function () {
        var list = $scope.drag.entrants || [];
        for (var i = 0; i < list.length; i++) {
          if (list[i].you) { return list[i]; }
        }
        return null;
      };
      // A driver's own dial is locked only while their car is in the pass on the
      // strip: that is the one time the server refuses it (a head start already
      // handed out). Everybody waiting for a later pass can still change theirs.
      $scope.dragDialLocked = function () {
        if (!$scope.dragActive()) { return false; }
        var lanes = ($scope.drag.current && toArray($scope.drag.current.lanes)) || [];
        for (var i = 0; i < lanes.length; i++) {
          if (lanes[i] && lanes[i].you) { return true; }
        }
        return false;
      };
      var DRAG_PHASE_LABEL = {
        idle: 'No ladder', ready: 'Ready', staging: 'Staging',
        tree: 'Tree', running: 'On the strip', result: 'Result',
        complete: 'Complete'
      };
      $scope.dragPhaseLabel = function () {
        return DRAG_PHASE_LABEL[$scope.drag.phase] || $scope.drag.phase;
      };
      // Three decimals, because the third one decides passes. A missing number
      // is a dash rather than a zero somebody will read as a very good run.
      $scope.dragET = function (t) {
        return (t === null || t === undefined) ? '--' : Number(t).toFixed(3);
      };
      $scope.dragMPH = function (v) {
        return (v === null || v === undefined) ? '--' : Number(v).toFixed(1);
      };
      $scope.dragLaneNote = function (lane) {
        if (!lane) { return ''; }
        if ($scope.drag.phase === 'staging' && lane.ready === false) { return 'Not ready'; }
        if (lane.foul) { return 'RED'; }
        if (lane.brokeOut) { return 'BREAKOUT'; }
        if (lane.dnf) { return 'DNF'; }
        return '';
      };
      $scope.dragEntrantStatus = function (e) {
        if (!e) { return ''; }
        if (e.status === 'champion') { return 'WINNER'; }
        if (e.status === 'withdrawn') { return 'Withdrawn'; }
        if (e.status === 'out') {
          return 'Out' + (e.outRound ? ' (R' + e.outRound + ')' : '');
        }
        if (!e.online) { return 'Offline'; }
        return 'In';
      };
      // The board: a finished ladder in finishing order, a running one with the
      // drivers still in first.
      $scope.dragStandings = function () {
        var list = ($scope.drag.entrants || []).slice();
        var points = $scope.drag.format === 'points';
        list.sort(function (a, b) {
          if (points) {
            if (a.points !== b.points) { return b.points - a.points; }
          } else {
            var ao = a.status === 'out' ? (a.outRound || 0) : Infinity;
            var bo = b.status === 'out' ? (b.outRound || 0) : Infinity;
            if (ao !== bo) { return bo - ao; }
            if (a.wins !== b.wins) { return b.wins - a.wins; }
          }
          var ae = a.bestET == null ? Infinity : a.bestET;
          var be = b.bestET == null ? Infinity : b.bestET;
          if (ae !== be) { return ae - be; }
          return a.seed - b.seed;
        });
        return list;
      };

      // --- the broadcast board's ladder -----------------------------------
      // A ladder takes the spectator's board as a derby does: the pass on the
      // strip, the bracket, the standings. The feed's `show` (feedmodes.lua
      // F.show) switches with it. A decided ladder stays until it is cleared,
      // as on the driver's board; only the feed gives way to a race run after.
      $scope.dragOnBoard = function () {
        return !$scope.derbyOnBoard() && $scope.dragLive() && !$scope.raceSessionLive();
      };
      // The race view's readouts: neither mode on the board.
      $scope.raceOnBoard = function () {
        return !$scope.bcDerbyOnBoard() && !$scope.dragOnBoard();
      };
      // A settled lane's word on the board: the ruling, else who went through.
      $scope.bcLaneResult = function (ln) {
        var note = $scope.dragLaneNote(ln);
        if (note || !ln) { return note; }
        if (ln.pos === 1) { return 'WIN'; }
        return ln.through ? 'THROUGH' : '';
      };
      // Built once per drag broadcast, not per digest: ng-repeat over fresh
      // arrays never settles.
      $scope.bcDrag = { w: [], l: [], champion: null, low: null, still: 0, total: 0 };
      // The rounds still to come in a single-elimination ladder, as the server
      // will draw them (drag.lua roundLabel: survivors that fit one pass run the
      // final), so the bracket reads to the end. Seeds are not known yet.
      function dragProjected(d, last, drawn) {
        if (d.format !== 'single' || d.phase === 'complete' || !last || last.passes.length <= 1) { return []; }
        var lanes = Math.max(2, d.lanes || 2), adv = Math.max(1, d.advance || 1);
        function through(size) { return size <= 1 ? 1 : Math.min(adv, size - 1); }
        var n = 0;
        last.passes.forEach(function (p) { n += p.bye ? 1 : through(p.lanes.length); });
        var out = [], k = drawn;
        while (n > 1 && out.length < 8) {
          k += 1;
          var count = n <= lanes ? 1 : Math.ceil(n / lanes), sizes = [], next = 0;
          for (var i = 0; i < count; i++) { sizes.push(Math.floor(n / count) + (i < n % count ? 1 : 0)); }
          sizes.forEach(function (s) { next += through(s); });
          out.push({ key: 't' + k, side: 'w', label: count === 1 ? 'Final' : (next <= lanes ? 'Semifinal' : 'Round ' + k),
            live: false, tbd: true, passes: sizes.map(function (s, j) {
              var empty = [];
              for (var e = 0; e < s; e++) { empty.push({ key: e + 1, seed: null, name: '' }); }
              return { key: j, live: false, done: false, bye: s === 1, tbd: true, lanes: empty };
            }) });
          if (count === 1) { break; }
          n = next;
        }
        return out;
      }
      function buildBoardDrag() {
        var d = $scope.drag, complete = d.phase === 'complete', points = d.format === 'points';
        if ($scope.dragLive()) { bcDerbyHeld = false; }
        var bySeed = {}, low = null, still = 0, entrants = toArray(d.entrants), champion = null;
        entrants.forEach(function (e) {
          if (e.seed !== null && e.seed !== undefined) { bySeed[e.seed] = e; }
          if (e.status === 'in' || e.status === 'champion') { still += 1; }
          if (e.status === 'champion') { champion = e; }
          if (e.bestET !== null && e.bestET !== undefined && (!low || e.bestET < low.bestET)) { low = e; }
        });
        var sides = { w: [], l: [] }, last = null, drawn = 0;
        toArray(d.board).forEach(function (r) {
          if (!r || !r.n) { return; }
          var side = r.side === 'l' ? 'l' : (r.side === 'f' ? 'f' : 'w');
          var live = !complete && r.n === d.round;
          var col = { key: side + r.n, side: side, label: r.label || ('Round ' + r.n), live: live, tbd: false,
            passes: toArray(r.passes).map(function (p, i) {
              var lanes = toArray(p.lanes);
              return { key: i, live: live && i + 1 === d.passIndex && !p.done, done: !!p.done, bye: !!p.bye,
                tbd: false, lanes: lanes.map(function (ln) {
                  var win = !!p.done && (points ? ln.pos === 1 : !!ln.through);
                  var who = bySeed[ln.seed];
                  return { key: ln.lane, seed: ln.seed, name: ln.name, id: who ? who.id : null, et: ln.et,
                    note: p.done ? $scope.dragLaneNote(ln) : '', win: win, lose: !!p.done && !win };
                }) };
            }) };
          sides[side === 'l' ? 'l' : 'w'].push(col);
          last = col;
          drawn += 1;
        });
        sides.w = sides.w.concat(dragProjected(d, last, drawn));
        $scope.bcDrag = { w: sides.w, l: sides.l, champion: champion || (d.champion ? { name: d.champion } : null),
          low: low, still: still, total: entrants.length };
        bracketLinesSoon();
      }
      // A lane on the strip, as a row the camera can be put on: the live pass
      // carries its player's id, a board lane only its seed.
      $scope.dragWatchLane = function (ln) {
        if (!ln) { return; }
        if (ln.id !== null && ln.id !== undefined) { $scope.watchDriver(ln); return; }
        var e = toArray($scope.drag.entrants).filter(function (x) { return x.seed === ln.seed; })[0];
        if (e) { $scope.watchDriver(e); }
      };
      // The tree on the board: the one this game shows, which a spectator gets
      // too (RM_DragTreeWatch). The ambers stay lit as they step down.
      $scope.bcAmber = function (i) {
        var m = /^amber([123])$/.exec($scope.dragLight.stage || '');
        return !!m && Number(m[1]) >= i;
      };
      // The bracket's lines, measured once the cards are drawn: each driver
      // from the pass they came through to the one they race next. The ladder
      // is seeded again every round, so they cross. DOM only, no digest; the
      // final also draws from the losers bracket.
      var SVG_NS = 'http://www.w3.org/2000/svg';
      var bracketTimer = null;
      function bracketLinesSoon() {
        if (bracketTimer) { return; }
        bracketTimer = setTimeout(function () { bracketTimer = null; drawBracketLines(); }, 0);
      }
      function drawBracketLines() {
        var inner = $element[0].querySelector('.rm-bc-bk-inner');
        var layer = inner && inner.querySelector('.rm-bc-bk-lines');
        if (!layer) { return; }
        while (layer.firstChild) { layer.removeChild(layer.firstChild); }
        if ($scope.drag.format === 'points') { return; }
        var base = inner.getBoundingClientRect();
        var svg = document.createElementNS(SVG_NS, 'svg');
        svg.setAttribute('width', String(Math.ceil(inner.scrollWidth)));
        svg.setAttribute('height', String(Math.ceil(inner.scrollHeight)));
        function r1(v) { return Math.round(v * 10) / 10; }
        function link(from, card, to, cls) {
          var a = card.getBoundingClientRect(), s = from.getBoundingClientRect(), b = to.getBoundingClientRect();
          var x1 = a.right - base.left, y1 = s.top + s.height / 2 - base.top;
          var x2 = b.left - base.left, y2 = b.top + b.height / 2 - base.top;
          var mx = x1 + Math.max(6, (x2 - x1) / 2);
          var path = document.createElementNS(SVG_NS, 'path');
          if (cls) { path.setAttribute('class', cls); }
          path.setAttribute('d', 'M ' + r1(x1) + ' ' + r1(y1) + ' C ' + r1(mx) + ' ' + r1(y1) + ' '
            + r1(mx) + ' ' + r1(y2) + ' ' + r1(x2) + ' ' + r1(y2));
          svg.appendChild(path);
        }
        function closest(node, cls) {
          while (node && node !== inner && !(node.classList && node.classList.contains(cls))) { node = node.parentNode; }
          return node && node !== inner ? node : null;
        }
        // [data-side]: the winner's column is a column too, but not a round.
        var cols = Array.prototype.slice.call(inner.querySelectorAll('.rm-bc-bk-col[data-side]'));
        var lastL = null, prev = { w: null, l: null };
        cols.forEach(function (c) { if (c.getAttribute('data-side') === 'l') { lastL = c; } });
        cols.forEach(function (col) {
          var side = col.getAttribute('data-side'), row = side === 'l' ? 'l' : 'w';
          var from = side === 'f' ? [prev.w, lastL] : [prev[row]];
          if (col.classList.contains('rm-bc-bk-tbd') && prev[row]) {
            var was = prev[row].querySelectorAll('.rm-bc-match'), now = col.querySelectorAll('.rm-bc-match');
            for (var i = 0; i < was.length && now.length; i++) {
              link(was[i], was[i], now[Math.min(now.length - 1, Math.floor(i * now.length / was.length))], 'rm-bc-bk-tbdline');
            }
          }
          // The lane they went through from first: a grand final's
          // loser-bracket driver also has the winners-bracket pass they lost.
          Array.prototype.forEach.call(col.querySelectorAll('.rm-bc-mlane[data-seed]'), function (ln) {
            var seed = ln.getAttribute('data-seed');
            if (!seed) { return; }
            var picks = ['.rm-bc-mlane-win[data-seed="' + seed + '"]', '.rm-bc-mlane[data-seed="' + seed + '"]'];
            for (var q = 0; q < picks.length; q++) {
              for (var k = 0; k < from.length; k++) {
                var src = from[k] && from[k].querySelector(picks[q]);
                if (src) {
                  var card = closest(ln, 'rm-bc-match');
                  link(src, closest(src, 'rm-bc-match'), card, card && card.classList.contains('rm-bc-match-live') ? 'rm-bc-bk-live' : null);
                  return;
                }
              }
            }
          });
          prev[row] = col;
        });
        var champ = inner.querySelector('.rm-bc-champ');
        var won = champ && prev.w ? prev.w.querySelector('.rm-bc-mlane-win') : null;
        if (won) { link(won, closest(won, 'rm-bc-match'), champ, 'rm-bc-bk-live'); }
        if (svg.firstChild) { layer.appendChild(svg); }
      }
      // The board coming up, or its view changing, draws them again.
      $scope.$watch(function () {
        return $scope.broadcastMode() && $scope.broadcastView('race') && $scope.dragOnBoard();
      }, function (on) { if (on) { bracketLinesSoon(); } });
      // Can a ladder be built at all? The strip has to exist first, and saying
      // WHY it cannot is the whole point of asking separately.
      $scope.dragStripReady = function () {
        return $scope.drag.stripGates >= 1 && $scope.drag.stripLanes >= 2;
      };
      // A practice pass needs ONE lane, not Build Ladder's two.
      $scope.dragStripTestable = function () {
        return $scope.drag.stripGates >= 1 && $scope.drag.stripLanes >= 1;
      };

      // --- commands -------------------------------------------------------
      $scope.dragApplyConfig = function () {
        var u = $scope.dragUi;
        var lanes = parseInt(u.lanes, 10);
        var advance = parseInt(u.advance, 10);
        if (isNaN(lanes) || lanes < 2) { lanes = 2; }
        if (isNaN(advance) || advance < 1) { advance = 1; }
        // Advancing everybody out of a pass is a round that narrows nothing.
        // The server clamps this too; doing it here as well means the box shows
        // the number that was actually applied.
        if (advance > lanes - 1) { advance = lanes - 1; u.advance = advance; }
        var cut = parseInt(u.cut, 10);
        var rounds = parseInt(u.rounds, 10);
        var timeout = parseInt(u.timeout, 10);
        if (isNaN(cut) || cut < 0) { cut = 0; }
        if (isNaN(rounds) || rounds < 1) { rounds = 1; }
        if (isNaN(timeout) || timeout < 10) { timeout = 10; }
        bngApi.engineLua('raceManager.dragSetConfig(' + luaStr(u.format || 'single')
          + ', ' + lanes + ', ' + advance + ', ' + cut + ', ' + rounds
          + ', ' + luaStr(u.tree || 'sportsman') + ', ' + luaStr(u.seed || 'random')
          + ', ' + (u.dialIn ? 'true' : 'false') + ', '
          + (u.breakout ? 'true' : 'false') + ', ' + timeout + ')');
      };
      // Applies at once: it changes which boxes are on screen (as derbySetMode).
      $scope.dragSetFormat = function (f) {
        if (f !== 'single' && f !== 'double' && f !== 'points') { return; }
        $scope.dragUi.format = f;
        $scope.dragApplyConfig();
      };
      $scope.dragSetTree = function (t) {
        if (t !== 'pro' && t !== 'sportsman') { return; }
        $scope.dragUi.tree = t;
        $scope.dragApplyConfig();
      };
      $scope.dragSetSeed = function (sd) {
        if (sd !== 'random' && sd !== 'order' && sd !== 'quali') { return; }
        $scope.dragUi.seed = sd;
        $scope.dragApplyConfig();
      };
      // The start procedure, applied on the press for the same reason.
      $scope.dragApplyStaging = function () {
        var wait = parseInt($scope.dragUi.stageWait, 10);
        if (isNaN(wait) || wait < 5) { wait = 5; }
        bngApi.engineLua('raceManager.dragSetStaging('
          + luaStr($scope.dragUi.stageMode || 'rollup') + ', '
          + ($scope.dragUi.autoStart ? 'true' : 'false') + ', ' + wait + ')');
      };
      $scope.dragSetStageMode = function (m) {
        if (m !== 'hold' && m !== 'rollup') { return; }
        $scope.dragUi.stageMode = m;
        $scope.dragApplyStaging();
      };
      $scope.dragToggleAutoStart = function () {
        $scope.dragUi.autoStart = !$scope.dragUi.autoStart;
        $scope.dragApplyStaging();
      };
      // Repair and refuel when a car is put on the strip, applied on the press.
      $scope.dragApplyService = function () {
        bngApi.engineLua('raceManager.dragSetService('
          + ($scope.dragUi.repair ? 'true' : 'false') + ', '
          + ($scope.dragUi.refuel ? 'true' : 'false') + ')');
      };
      $scope.dragToggleRepair = function () {
        $scope.dragUi.repair = !$scope.dragUi.repair;
        $scope.dragApplyService();
      };
      $scope.dragToggleRefuel = function () {
        $scope.dragUi.refuel = !$scope.dragUi.refuel;
        $scope.dragApplyService();
      };
      // How many lanes are in the beams, for the header. Under roll-up this is
      // the one number an admin watches between pressing Stage and the tree.
      $scope.dragStagedCount = function () {
        var lanes = ($scope.drag.current && $scope.drag.current.lanes) || [];
        var n = 0;
        for (var i = 0; i < lanes.length; i++) { if (lanes[i].staged) { n++; } }
        return n;
      };
      $scope.dragToggleDialIn = function () {
        $scope.dragUi.dialIn = !$scope.dragUi.dialIn;
        $scope.dragApplyConfig();
      };
      $scope.dragToggleBreakout = function () {
        $scope.dragUi.breakout = !$scope.dragUi.breakout;
        $scope.dragApplyConfig();
      };
      $scope.dragBuild = function () {
        bngApi.engineLua('raceManager.dragBuild()');
      };
      $scope.dragClearLadder = function () {
        bngApi.engineLua('raceManager.dragClear()');
      };
      $scope.dragStage = function () {
        bngApi.engineLua('raceManager.dragStage()');
      };
      // THE DRAG GRID: the strip's start positions past the lanes, one group of
      // `lanes` spots per pass. How many whole passes fit, the lanes included.
      $scope.dragGridPasses = function () {
        var lanes = Number($scope.drag.lanes) || 2;
        return Math.floor((Number($scope.drag.stripLanes) || 0) / lanes);
      };
      $scope.dragGenerateGrid = function () {
        $scope.dragPick.seed = null;
        bngApi.engineLua('raceManager.dragGrid()');
      };
      // The live round's passes still to run, in running order, as the grid
      // spots they take: the next on the lanes, each after it one group back.
      // '' for a pass past the last spot, done, or in another round.
      $scope.dragGridLabel = function (r, idx) {
        if (!r || r.n !== $scope.drag.round || $scope.drag.practice) { return ''; }
        var lanes = Number($scope.drag.lanes) || 2;
        var passes = r.passes || [];
        var onStrip = $scope.dragActive();
        var k = 0;
        for (var i = 0; i < passes.length; i++) {
          if (passes[i].done) { continue; }
          if (i === idx) {
            var first = k * lanes + 1;
            if (first + lanes - 1 > (Number($scope.drag.stripLanes) || 0)) { return ''; }
            return (first === 1 ? (onStrip ? 'on the strip' : 'lanes ') : 'grid ')
              + (first === 1 && onStrip ? '' : (first + '-' + (first + lanes - 1)));
          }
          k++;
        }
        return '';
      };
      // Can this lane chip be re-paired? Admin, the live round, a pass still to
      // run and not the one on the strip.
      $scope.dragPickable = function (r, p) {
        if (!$scope.isAdmin || !r || !p || p.done || $scope.drag.practice) { return false; }
        var idx = (r.passes || []).indexOf(p);
        if (r.n !== $scope.drag.round) { return false; }
        var ph = $scope.drag.phase;
        if (ph === 'idle' || ph === 'complete') { return false; }
        return !($scope.dragActive() && idx + 1 === $scope.drag.passIndex);
      };
      // Out of running order: stage this pass of the live round next.
      $scope.dragStageable = function (r, p) {
        return $scope.isAdmin && !!r && !!p && !p.done && !$scope.drag.practice
          && r.n === $scope.drag.round && $scope.drag.phase === 'ready';
      };
      $scope.dragStagePass = function (idx) {
        $scope.dragPick.seed = null;
        bngApi.engineLua('raceManager.dragStage(' + ((Number(idx) || 0) + 1) + ')');
      };
      // Void a run pass and offer it again: between passes, any of the live
      // round's; during the result hold, the pass just run (the last pass of a
      // round draws the next one when the hold ends).
      $scope.dragRerunable = function (r, p, idx) {
        if (!$scope.isAdmin || !r || !p || !p.done || $scope.drag.practice) { return false; }
        if (r.n !== $scope.drag.round) { return false; }
        if ($scope.drag.phase === 'ready') { return true; }
        return $scope.drag.phase === 'result' && idx + 1 === $scope.drag.passIndex;
      };
      $scope.dragRerun = function (idx) {
        bngApi.engineLua('raceManager.dragRerun(' + ((Number(idx) || 0) + 1) + ')');
      };
      // Pick a driver, then the one they trade places with: same pass swaps
      // lanes, another pass swaps opponents. Picking the same chip again drops it.
      $scope.dragPickLane = function (r, p, ln) {
        if (!$scope.dragPickable(r, p) || !ln) { return; }
        var first = $scope.dragPick.seed;
        if (first === null || first === undefined) {
          $scope.dragPick.seed = ln.seed;
          return;
        }
        $scope.dragPick.seed = null;
        if (first === ln.seed) { return; }
        bngApi.engineLua('raceManager.dragSwap(' + (Number(first) || 0) + ', '
          + (Number(ln.seed) || 0) + ')');
      };
      // A warm-up pass: stages and holds in one press, times the run, scores
      // nothing. Works with one car, which is what makes the strip testable
      // before a field turns up.
      $scope.dragPractice = function () {
        bngApi.engineLua('raceManager.dragPractice()');
      };
      // Your last ET straight into the dial-in box (no transcription errors).
      $scope.dragDialFromLast = function () {
        if ($scope.dragLast.et == null) { return; }
        $scope.dragUi.dial = Number($scope.dragLast.et).toFixed(3);
        $scope.dragSetDial();
      };
      $scope.dragRunPass = function () {
        var c = $scope.dragReadyCount();
        if ($scope.dragReadyShown() && c.ready > 0 && c.ready < c.total) {
          $scope.readyUi.confirm = 'drag';
          return;
        }
        bngApi.engineLua('raceManager.dragRun()');
      };
      $scope.dragAbort = function () {
        bngApi.engineLua('raceManager.dragAbort()');
      };
      $scope.dragWithdraw = function (seed) {
        bngApi.engineLua('raceManager.dragWithdraw(' + (Number(seed) || 0) + ')');
      };
      // A driver declaring their own dial-in. One event; the server refuses the
      // admin form (a seed number) from anybody who is not one.
      $scope.dragSetDial = function () {
        var d = parseFloat($scope.dragUi.dial);
        if (!isFinite(d) || d <= 0) { return; }
        bngApi.engineLua('raceManager.dragSetDial(' + d + ')');
      };
      // ...and an admin setting one FOR somebody without the app. Two boxes, not
      // one per row: a row model is wiped by every broadcast.
      $scope.dragSetDialFor = function () {
        var seed = parseInt($scope.dragUi.dialSeed, 10);
        var d = parseFloat($scope.dragUi.dialFor);
        if (isNaN(seed) || seed < 1 || !isFinite(d) || d <= 0) { return; }
        bngApi.engineLua('raceManager.dragSetDial(' + d + ', ' + seed + ')');
      };
