      // ------------------------------------------------------------------
      // Lap records
      // ------------------------------------------------------------------
      // One board per saved layout, scored at each session end, and a practice
      // board beside it (kind 'practice'), taken lap by lap. Clearing is the
      // admin tier's.
      $scope.records = { kind: 'session', layouts: [], laps: [], layout: '', loaded: null, total: 0,
                         mapLabel: '', file: '', error: null };
      $scope.recordsUi = { open: false, menu: false, confirmClear: false, confirmRow: null, waiting: false };
      $scope.$on('RaceManagerRecords', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          var r = $scope.records;
          // The other tab's board (a push, or an answer from before the switch).
          if ((data.kind === 'practice' ? 'practice' : 'session') !== r.kind) { return; }
          $scope.recordsUi.waiting = false;
          var list = toArray(data.layouts);
          // The loaded track is always on the menu, with or without times.
          var loaded = data.loaded || null;
          if (loaded && !list.some(function (l) { return l.name.toLowerCase() === loaded.toLowerCase(); })) {
            list.unshift({ name: loaded, count: 0 });
          }
          r.layouts = list;
          r.loaded = loaded;
          r.mapLabel = data.mapLabel || data.map || '';
          r.file = data.file || '';
          r.error = data.error || null;
          // A change pushed to everyone moves nobody off the board they are reading.
          var mine = r.layout;
          if (data.changed && mine && data.layout
              && mine.toLowerCase() !== String(data.layout).toLowerCase()) { return; }
          var laps = toArray(data.laps);
          var first = laps.length ? laps[0].time : 0;
          laps.forEach(function (l, i) { l.gap = i ? l.time - first : null; });
          r.layout = data.layout || '';
          r.laps = laps;
          r.total = data.total || 0;
          $scope.recordsUi.confirmClear = false;
          $scope.recordsUi.confirmRow = null;
        });
      });
      $scope.recordsRequest = function (layout) {
        bngApi.engineLua('raceManager.recordsRequest(' + (layout ? luaStr(layout) : 'nil') + ', '
          + luaStr($scope.records.kind) + ')');
      };
      // Sessions or Practice: the same layout's other board.
      $scope.recordsKind = function (kind) {
        var r = $scope.records;
        if (r.kind === kind) { return; }
        r.kind = kind;
        r.laps = [];
        r.total = 0;
        r.error = null;
        $scope.recordsUi.menu = false;
        $scope.recordsUi.confirmClear = false;
        $scope.recordsUi.confirmRow = null;
        $scope.recordsUi.waiting = true;
        $scope.recordsRequest(r.layout);
      };
      $scope.recordsSetIn = function (l) {
        return l.session === 'quali' ? 'Set in qualifying'
          : (l.session === 'practice' ? 'Set in practice' : 'Set in a race');
      };
      $scope.recordsToggleMenu = function () {
        $scope.recordsUi.menu = !$scope.recordsUi.menu;
        if ($scope.recordsUi.menu) { revealDropdown('.rm-records .rm-layout-menu'); }
      };
      $scope.recordsPick = function (l) {
        $scope.recordsUi.menu = false;
        $scope.records.layout = l.name;
        $scope.recordsRequest(l.name);
      };
      $scope.recordsAskClear = function () { $scope.recordsUi.confirmClear = true; };
      $scope.recordsCancelClear = function () { $scope.recordsUi.confirmClear = false; };
      $scope.recordsClear = function () {
        $scope.recordsUi.confirmClear = false;
        if (!$scope.records.layout) { return; }
        bngApi.engineLua('raceManager.recordsClear(' + luaStr($scope.records.layout) + ', '
          + luaStr($scope.records.kind) + ')');
      };
      $scope.recordsAskRemove = function (l) { $scope.recordsUi.confirmRow = l.driver; };
      $scope.recordsCancelRemove = function () { $scope.recordsUi.confirmRow = null; };
      $scope.recordsRemove = function (l) {
        $scope.recordsUi.confirmRow = null;
        bngApi.engineLua('raceManager.recordsRemove(' + luaStr($scope.records.layout) + ', '
          + luaStr(l.driver) + ', ' + luaStr($scope.records.kind) + ')');
      };

      // ------------------------------------------------------------------
      // Laps
      // ------------------------------------------------------------------
      // Every lap of the last few sessions, kept by the server (its laps.lua).
      // Asked for every 2 s while the panel is open; the answer is only the laps
      // this side lacks. Up to three drivers are picked, and each keeps their
      // color until they are dropped.
      var LAP_COLORS = ['#338ced', '#e76624', '#00a888'];
      // The server's bits (MARKS there).
      var LAP_MARKS = [[1, 'first lap'], [2, 'checkpoint skipped'], [4, 'time not accepted'],
                       [8, 'caution'], [16, 'pit lane'], [32, 'reset'], [64, 'lap given']];
      var LAP_SLOW = 8, LAP_PIT = 16;
      var lapsHeld = { id: 0, rev: 0, log: [], cars: [] };   // one session, as sent
      var lapsTimer = null;
      var lapsPointer = null;                                // the mouse over the chart
      $scope.laps = { sessions: [], session: null, cars: [], picked: [], rows: [] };
      $scope.lapsUi = { menu: false, waiting: false, follow: true, picks: [], chosen: null };

      function lapsAsk() {
        bngApi.engineLua('raceManager.lapsRequest(' + lapsHeld.id + ', ' + lapsHeld.log.length + ', '
          + lapsHeld.rev + ')');
      }
      // Another session, from its first lap. 0 is the newest.
      function lapsHold(id) {
        lapsHeld = { id: id, rev: 0, log: [], cars: [] };
        lapsAsk();
      }
      function lapsStop() {
        if (lapsTimer) { $interval.cancel(lapsTimer); lapsTimer = null; }
      }
      // Afresh each time: a plugin that restarted counts its sessions from 1 again.
      function lapsOpen() {
        $scope.laps = { sessions: [], session: null, cars: [], picked: [], rows: [] };
        $scope.lapsUi.menu = false;
        $scope.lapsUi.waiting = true;
        $scope.lapsUi.follow = true;
        lapsPointer = null;
        lapsStop();
        lapsHold(0);
        lapsTimer = $interval(function () {
          if ($scope.menu.open !== 'laps') { lapsStop(); return; }
          $scope.lapsUi.waiting = false;
          if ($scope.menuShowing()) { lapsAsk(); }
        }, 2000);
      }
      $scope.$on('$destroy', lapsStop);

      $scope.$on('RaceManagerLaps', function (event, data) {
        if (!data || $scope.menu.open !== 'laps') { return; }
        $scope.$evalAsync(function () {
          var list = toArray(data.sessions);
          if (data.id !== lapsHeld.id) {
            // Asked before a switch, unless the session shown here is gone.
            if (data.from || list.some(function (s) { return s.id === lapsHeld.id; })) { return; }
            lapsHeld = { id: data.id, rev: 0, log: [], cars: [] };
          }
          // Two asks can cross: the second answer starts where the first did.
          if (data.from !== lapsHeld.log.length) { return; }
          var rows = toArray(data.rows);
          for (var i = 0; i + 5 < rows.length; i += 6) {
            lapsHeld.log.push({ k: rows[i], n: rows[i + 1], t: rows[i + 2], m: rows[i + 3],
                                marks: rows[i + 4], place: rows[i + 5] });
          }
          lapsHeld.rev = data.rev;
          lapsHeld.cars = toArray(data.cars);
          $scope.laps.sessions = list;
          $scope.lapsUi.waiting = false;
          lapsBuild();
          if ($scope.lapsUi.follow && list.length && list[0].id !== lapsHeld.id) {
            lapsHold(0);
          } else if (lapsHeld.log.length < data.total) {
            lapsAsk();
          }
        });
      });

      function lapsNotes(l) {
        return LAP_MARKS.filter(function (m) { return l.marks & m[0]; })
          .map(function (m) { return m[1]; }).join(', ');
      }
      // One that set no time has the server's, to a tenth.
      function lapsTime(l) {
        if (l.t > 0) { return $scope.formatLap(l.t / 1000); }
        return l.m > 0 ? $scope.formatLap(l.m / 1000).slice(0, -2) : '-';
      }

      // The view, from what is held.
      function lapsBuild() {
        var ui = $scope.lapsUi, byK = {}, last = 0;
        var session = $scope.laps.sessions.filter(function (s) { return s.id === lapsHeld.id; })[0] || null;
        var quali = !!session && session.kind === 'quali';
        var cars = lapsHeld.cars.map(function (c) {
          last = Math.max(last, c.laps || 0);
          return (byK[c.k] = { k: c.k, name: String(c.name), you: !!c.you, grid: c.grid || 0, laps: c.laps || 0,
            best: c.best || 0, clean: c.clean || 0, avg: c.avg || 0, spread: c.spread || 0, pits: c.pits || 0,
            place: c.place || 0, out: c.out || '', slot: -1, at: [] });
        });
        lapsHeld.log.forEach(function (l) {
          // Past the car's count, a lap was taken back. Listed twice, it was
          // driven again and the later one stands.
          if (byK[l.k] && l.n <= byK[l.k].laps) { byK[l.k].at[l.n] = l; }
        });
        var rank = quali ? 'best' : 'place';
        cars.sort(function (a, b) { return (a[rank] || Infinity) - (b[rank] || Infinity) || a.k - b.k; });
        cars.forEach(function (c, i) {
          c.pos = quali ? (c.best ? i + 1 : '-') : (c.out || c.place || '-');
        });

        // Picks go by name, so they hold from one session to the next. With none
        // of them here: your own car, or the leader.
        var here = {};
        cars.forEach(function (c) { here[c.name] = c; });
        if (cars.length && ui.chosen !== lapsHeld.id && !ui.picks.some(function (p) { return here[p.name]; })) {
          ui.picks = [{ slot: 0, name: (cars.filter(function (c) { return c.you; })[0] || cars[0]).name }];
        }
        ui.picks.forEach(function (p) { if (here[p.name]) { here[p.name].slot = p.slot; } });
        cars.forEach(function (c) { c.color = c.slot < 0 ? null : LAP_COLORS[c.slot]; });
        var picked = cars.filter(function (c) { return c.slot >= 0; })
          .sort(function (a, b) { return a.slot - b.slot; });

        // A caution lap: under a flag for at least half the cars that drove it.
        var slow = [], rows = [], n;
        for (n = 1; n <= last; n++) {
          var on = 0, drove = 0;
          cars.forEach(function (c) {
            if (c.at[n]) { drove += 1; if (c.at[n].marks & LAP_SLOW) { on += 1; } }
          });
          slow[n] = on > 0 && on * 2 >= drove;
        }
        // `key` holds all a row says, so its cells can bind once.
        var longest = picked.reduce(function (m, c) { return Math.max(m, c.laps); }, 0);
        for (n = 1; n <= longest; n++) {
          var cells = picked.map(function (c) {
            var l = c.at[n];
            if (!l) { return { place: '', time: '', note: '', best: false }; }
            return { place: l.place ? 'P' + l.place : '', time: lapsTime(l), note: lapsNotes(l),
                     best: l.t > 0 && l.t === c.best };
          });
          rows.push({ n: n, cells: cells, key: n + JSON.stringify(cells) });
        }
        $scope.laps = { sessions: $scope.laps.sessions, session: session, quali: quali, cars: cars, last: last,
          picked: picked, rows: rows, slow: slow, chart: !quali && last > 0,
          slowKey: slow.indexOf(true) >= 0,
          pitKey: picked.some(function (c) { return c.at.some(function (l) { return l.marks & LAP_PIT; }); }) };
        lapsDrawSoon();
      }

      $scope.lapsLabel = function (s) {
        if (!s) { return ''; }
        return s.name + ', ' + $scope.updateWhen(s.at).slice(11) + (s.track ? ', ' + s.track : '')
          + (s.live ? ' (running)' : (s.stopped ? ' (stopped and run again)' : ''));
      };
      $scope.lapsMs = function (t) { return t ? $scope.formatLap(t / 1000) : '-'; };
      $scope.lapsToggleMenu = function () {
        $scope.lapsUi.menu = !$scope.lapsUi.menu;
        if ($scope.lapsUi.menu) { revealDropdown('.rm-laps .rm-layout-menu'); }
      };
      // The newest is followed: the next session to start takes its place.
      $scope.lapsPickSession = function (s) {
        $scope.lapsUi.menu = false;
        $scope.lapsUi.follow = s.id === $scope.laps.sessions[0].id;
        if (s.id !== lapsHeld.id) { lapsHold(s.id); }
      };
      $scope.lapsPick = function (name) {
        var ui = $scope.lapsUi, slot = 0;
        var rest = ui.picks.filter(function (p) { return p.name !== name; });
        if (rest.length === ui.picks.length) {
          // All three taken: the one picked longest ago gives way.
          if (rest.length >= LAP_COLORS.length) { rest.shift(); }
          while (rest.some(function (p) { return p.slot === slot; })) { slot += 1; }
          rest.push({ slot: slot, name: name });
        }
        ui.picks = rest;
        ui.chosen = lapsHeld.id;
        lapsBuild();
      };

      // THE LAP CHART: each car's place over the line, from the grid on. Drawn by
      // hand, as the drag bracket is: bound, a race would be thousands of points.
      // Drawn to the box's width, so again when that changes: the panel resized,
      // or its scroll bar came up as the chart went in.
      var lapsBox = null, lapsWidth = 0;
      var lapsSizer = typeof ResizeObserver === 'function' && new ResizeObserver(function () {
        if (lapsBox && lapsBox.clientWidth !== lapsWidth) { lapsDrawSoon(); }
      });
      $scope.$on('$destroy', function () { if (lapsSizer) { lapsSizer.disconnect(); } });
      function lapsDrawSoon() { setTimeout(lapsDraw, 0); }
      function lapsDraw() {
        var box = $element[0].querySelector('.rm-laps-chart');
        if (box !== lapsBox && lapsSizer) {
          lapsSizer.disconnect();
          if (box) { lapsSizer.observe(box); }
        }
        lapsBox = box;
        if (!box) { return; }
        while (box.firstChild) { box.removeChild(box.firstChild); }
        var v = $scope.laps, W = lapsWidth = box.clientWidth;
        if (!v.chart || !W) { return; }
        var last = v.last, places = Math.max(v.cars.length, 2), n;
        v.cars.forEach(function (c) {
          places = c.at.reduce(function (m, l) { return Math.max(m, l.place); }, Math.max(places, c.grid));
        });
        var left = 20, right = 96, top = 9, foot = 19;
        var gap = Math.max(10, Math.min(26, 200 / (places - 1)));
        var deep = gap * (places - 1), H = top + deep + foot;
        function px(lap) { return Math.round((left + (W - left - right) * lap / last) * 10) / 10; }
        function py(place) { return Math.round((top + gap * (place - 1)) * 10) / 10; }
        function placeOn(c, lap) { return lap ? (c.at[lap] ? c.at[lap].place : 0) : c.grid; }
        function add(name, attrs, text) {
          var e = document.createElementNS(SVG_NS, name);
          Object.keys(attrs).forEach(function (k) { e.setAttribute(k, String(attrs[k])); });
          if (text !== undefined) { e.textContent = text; }
          svg.appendChild(e);
          return e;
        }
        var svg = document.createElementNS(SVG_NS, 'svg');
        svg.setAttribute('width', String(W));
        svg.setAttribute('height', String(H));

        var from = 0;
        for (n = 1; n <= last + 1; n++) {
          if (v.slow[n] && !from) { from = n; }
          if (!v.slow[n] && from) {
            add('rect', { x: px(from - 1), y: top - 5, width: px(n - 1) - px(from - 1), height: deep + 10,
                          'class': 'rm-laps-slow' });
            from = 0;
          }
        }
        for (n = 1; n <= places; n++) {
          add('line', { x1: px(0), x2: px(last), y1: py(n), y2: py(n), 'class': 'rm-laps-grid' });
          add('text', { x: left - 8, y: py(n) + 3, 'text-anchor': 'end' }, n);
        }
        var every = [1, 2, 5, 10, 20, 25, 50, 100, 200].filter(function (s) {
          return px(s) - px(0) >= 24;
        })[0] || last;
        add('text', { x: px(0), y: H - 4, 'text-anchor': 'middle' }, 'Grid');
        for (n = every; n <= last; n += every) {
          add('text', { x: px(n), y: H - 4, 'text-anchor': 'middle' }, n);
        }

        // The picked over the rest.
        var lines = {};
        v.cars.filter(function (c) { return c.slot < 0; }).concat(v.picked).forEach(function (c) {
          var d = '', pen = 'M';
          for (var lap = 0; lap <= c.laps; lap++) {
            var p = placeOn(c, lap);
            if (p) { d += pen + px(lap) + ' ' + py(p); }
            pen = p ? 'L' : 'M';
          }
          lines[c.k] = add('path', { d: d, 'class': 'rm-laps-line' + (c.color ? ' rm-laps-line-on' : '') });
          if (c.color) { lines[c.k].style.stroke = c.color; }
        });
        v.picked.forEach(function (c) {
          c.at.forEach(function (l, lap) {
            if (l.marks & LAP_PIT) {
              add('circle', { cx: px(lap), cy: py(l.place), r: 5, 'class': 'rm-laps-pit' }).style.fill = c.color;
            }
          });
        });
        // Names where the lines end up, the picked first: two cars can share a
        // place until the second is over the line.
        var named = [];
        v.picked.concat(v.cars.filter(function (c) { return c.slot < 0; })).forEach(function (c) {
          var p = placeOn(c, c.laps), short = c.name.length > 14 ? c.name.slice(0, 13) + '…' : c.name;
          if (!p || (c.out && !c.color)) { return; }
          if (c.out) {
            add('text', { x: px(c.laps), y: py(p) - 7, 'text-anchor': 'middle', 'class': 'rm-laps-name-on' }, short);
            return;
          }
          if (named.indexOf(p) >= 0) { return; }
          named.push(p);
          if (c.color) {
            add('rect', { x: W - right + 9, y: py(p) - 3.5, width: 7, height: 7, rx: 1.5 }).style.fill = c.color;
          }
          add('text', { x: W - right + 20, y: py(p) + 3, 'class': c.color ? 'rm-laps-name-on' : 'rm-laps-name' }, short);
        });

        var cross = add('line', { y1: top - 5, y2: top + deep + 5, 'class': 'rm-laps-cross' });
        var tip = document.createElement('div');
        tip.className = 'rm-laps-tip';
        box.appendChild(svg);
        box.appendChild(tip);
        var near = null;
        function show() {
          var r = svg.getBoundingClientRect(), rows = [], reach = 14, lap = 0;
          if (near && lines[near.k]) { lines[near.k].classList.remove('rm-laps-line-near'); }
          near = null;
          if (lapsPointer && r.width) {
            var x = (lapsPointer.x - r.left) * W / r.width, y = (lapsPointer.y - r.top) * H / r.height;
            lap = Math.max(0, Math.min(last, Math.round((x - px(0)) / (px(last) - px(0)) * last)));
            v.cars.forEach(function (c) {
              var p = placeOn(c, lap), off = Math.abs(py(p) - y);
              if (p && off < reach) { near = c; reach = off; }
            });
            rows = v.picked.concat(near && near.slot < 0 ? [near] : [])
              .filter(function (c) { return placeOn(c, lap); });
          }
          cross.style.display = tip.style.display = rows.length ? '' : 'none';
          box.style.cursor = near ? 'pointer' : '';
          if (!rows.length) { return; }
          if (near) { lines[near.k].classList.add('rm-laps-line-near'); }
          cross.setAttribute('x1', String(px(lap)));
          cross.setAttribute('x2', String(px(lap)));
          while (tip.firstChild) { tip.removeChild(tip.firstChild); }
          function put(parent, cls, text) {
            var e = document.createElement('div');
            e.className = cls;
            if (text) { e.textContent = text; }
            parent.appendChild(e);
            return e;
          }
          put(tip, 'rm-laps-tip-head', lap ? 'Lap ' + lap : 'Grid');
          rows.forEach(function (c) {
            var row = put(tip, 'rm-laps-tip-row'), l = c.at[lap];
            put(row, 'rm-laps-swatch').style.background = c.color || '';
            put(row, 'rm-laps-tip-name', c.name);
            put(row, 'rm-laps-tip-place', 'P' + placeOn(c, lap));
            if (lap) { put(row, '', lapsTime(l)); put(row, 'rm-laps-note', lapsNotes(l)); }
          });
          // On the side with the room.
          var after = px(lap) < W / 2;
          tip.style.left = after ? (px(lap) + 10) + 'px' : 'auto';
          tip.style.right = after ? 'auto' : (W - px(lap) + 10) + 'px';
        }
        box.onmousemove = function (ev) { lapsPointer = { x: ev.clientX, y: ev.clientY }; show(); };
        box.onmouseleave = function () { lapsPointer = null; show(); };
        box.onclick = function () {
          var name = near && near.name;
          if (name) { $scope.$evalAsync(function () { $scope.lapsPick(name); }); }
        };
        show();
      }
