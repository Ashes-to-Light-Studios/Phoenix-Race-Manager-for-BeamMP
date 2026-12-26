      // ------------------------------------------------------------------
      // Module 3: HUD ergonomics (size + background fade)
      // ------------------------------------------------------------------
      // Resize from the corner and fade the background; both persist.
      function loadPref(key, def) {
        try {
          var raw = window.localStorage.getItem('raceManager.lb.' + key);
          return raw === null ? def : JSON.parse(raw);
        } catch (e) { return def; }
      }
      function savePref(key, value) {
        try {
          window.localStorage.setItem('raceManager.lb.' + key, JSON.stringify(value));
        } catch (e) { /* private mode / storage disabled: preferences are optional */ }
      }

      // One opacity for the whole app, on an object (ng-if child scopes).
      $scope.lbUi = { opacity: loadPref('opacity', 0.85) };   // 0 (invisible) .. 1 (solid)

      // THE BAR'S TEXT SIZE, A- and A+: the driver bar and the header's timing
      // run scale together through --rm-bar-scale. Steps, not a slider: a
      // driver reaches for it mid-session. Remembered per player.
      var BAR_SCALES = [0.9, 1, 1.15, 1.3, 1.5, 1.75, 2];
      $scope.lbUi.barScale = BAR_SCALES.indexOf(loadPref('barScale', 1)) >= 0
        ? loadPref('barScale', 1) : 1;
      function applyBarScale() {
        $element[0].style.setProperty('--rm-bar-scale', String($scope.lbUi.barScale));
      }
      function barScaleIndex() {
        var i = BAR_SCALES.indexOf($scope.lbUi.barScale);
        return i < 0 ? 1 : i;
      }
      $scope.barFontCan = function (step) {
        var i = barScaleIndex() + step;
        return i >= 0 && i < BAR_SCALES.length;
      };
      $scope.barFont = function (step) {
        if (!$scope.barFontCan(step)) { return; }
        $scope.lbUi.barScale = BAR_SCALES[barScaleIndex() + step];
        savePref('barScale', $scope.lbUi.barScale);
        applyBarScale();
      };
      applyBarScale();

      // START SOUNDS, played by lights.lua: beeps for the countdown, GET READY
      // and the drag tree, a tone for GO and the green. Remembered here.
      $scope.soundOn = loadPref('sound', true) !== false;
      var soundSent = false;
      function pushSound() {
        bngApi.engineLua('if raceManager and raceManager.lightsSetSound then '
          + 'raceManager.lightsSetSound(' + ($scope.soundOn ? 'true' : 'false') + ') end');
      }
      $scope.toggleSound = function () {
        $scope.soundOn = !$scope.soundOn;
        savePref('sound', $scope.soundOn);
        pushSound();
      };
      pushSound();

      // GATES THIS PLAYER SEES, each on its own: checkpoint pillars, the pit
      // lane, the joker gate. Drawing only, never the race. Remembered here;
      // 'poles' keeps its old key so an earlier choice carries over.
      $scope.gateKinds = [
        { key: 'poles', pref: 'poles',      label: 'Checkpoints', tip: 'Armed and next checkpoint pillars' },
        { key: 'pit',   pref: 'pitGates',   label: 'Pit lane',    tip: 'The Pit In sign. Stalls still show near your car.' },
        { key: 'joker', pref: 'jokerGates', label: 'Joker gate',  tip: 'The joker route gate' }
      ];
      $scope.gatesShown = {};
      $scope.gateKinds.forEach(function (k) {
        $scope.gatesShown[k.key] = loadPref(k.pref, true) !== false;
      });
      function pushGates() {
        var g = $scope.gatesShown;
        bngApi.engineLua('if raceManager and raceManager.setShowJokerGates then '
          + 'raceManager.setShowPoles(' + (g.poles ? 'true' : 'false') + ') '
          + 'raceManager.setShowPitGates(' + (g.pit ? 'true' : 'false') + ') '
          + 'raceManager.setShowJokerGates(' + (g.joker ? 'true' : 'false') + ') end');
      }
      $scope.toggleGate = function (k) {
        $scope.gatesShown[k.key] = !$scope.gatesShown[k.key];
        savePref(k.pref, $scope.gatesShown[k.key]);
        pushGates();
      };
      function gatesHidden() {
        return $scope.gateKinds.filter(function (k) { return !$scope.gatesShown[k.key]; })
          .map(function (k) { return k.label.toLowerCase(); });
      }
      $scope.gatesAllShown = function () { return gatesHidden().length === 0; };
      $scope.gatesTitle = function () {
        var off = gatesHidden();
        return off.length ? 'Hidden for you: ' + off.join(', ') + '. Click to choose.'
                          : 'Gates you see. Click to hide some for you.';
      };
      pushGates();

      // ------------------------------------------------------------------
      // Collapsing the HUD
      // ------------------------------------------------------------------
      // Collapse to the status line, never to nothing: the bar keeps the restore
      // button. Persisted; not on lbUi (a click handler sets it, not ng-model).
      $scope.hudCollapsed = loadPref('collapsed', false) === true;

      // Setup out of the way while a session runs, for admins too (drivers have
      // had it since minimalMode). A remembered preference.
      $scope.autoSlim = loadPref('autoSlim', true) === true;
      $scope.toggleAutoSlim = function () {
        $scope.autoSlim = !$scope.autoSlim;
        savePref('autoSlim', $scope.autoSlim);
      };
      // Unused, kept: is the setup body, with its tab row, hidden right now?
      $scope.setupHidden = function () {
        return $scope.isAdmin && $scope.autoSlim && $scope.sessionLive();
      };
      $scope.toggleCollapsed = function () {
        $scope.hudCollapsed = !$scope.hudCollapsed;
        savePref('collapsed', $scope.hudCollapsed);
      };

      // Each resizable panel has its own keys: the same pixels mean a different
      // size on each. `replace: true` makes $element[0] the .rm-root.
      var PANELS = {
        leaderboard: {
          el: function () { return $element[0].querySelector('.rm-table-wrap'); },
          wKey: 'width',    hKey: 'height',    minW: 200, minH: 80
        },
        hud: {
          el: function () { return $element[0]; },
          wKey: 'hudWidth', hKey: 'hudHeight', minW: 240, minH: 100
        },
        // A broadcast board is sized to a stream, so its own keys too.
        broadcast: {
          el: function () { return $element[0].querySelector('.rm-broadcast-board'); },
          wKey: 'bcWidth',  hKey: 'bcHeight',  minW: 260, minH: 90
        }
      };
      // px, null = follow the app window.
      var panelSize = {
        leaderboard: { w: loadPref('width', null),    h: loadPref('height', null) },
        hud:         { w: loadPref('hudWidth', null), h: loadPref('hudHeight', null) },
        broadcast:   { w: loadPref('bcWidth', null),  h: loadPref('bcHeight', null) }
      };

      // One style object per panel, rebuilt only on change: ngStyle's
      // $watchCollection is cheap on the SAME reference. Never mutate it.
      var styleCache = { leaderboard: null, hud: null, broadcast: null };
      var styleOpacity = null;

      function invalidatePanelStyles() {
        styleCache.leaderboard = null;
        styleCache.hud = null;
        styleCache.broadcast = null;
      }

      function panelStyle(name) {
        var o = Number($scope.lbUi.opacity);
        // The slider is shared by all three, so its move drops all three.
        if (o !== styleOpacity) { styleOpacity = o; invalidatePanelStyles(); }
        var style = styleCache[name];
        if (style) { return style; }
        var size = panelSize[name];
        style = { 'background-color': 'rgba(15, 17, 22, ' + o + ')' };
        if (size.w) { style.width = size.w + 'px'; }
        if (size.h) {
          style.height = size.h + 'px';
          style['max-height'] = size.h + 'px';
        }
        styleCache[name] = style;
        return style;
      }
      // Applied to the leaderboard container in minimal (driver) mode.
      $scope.lbStyle = function () { return panelStyle('leaderboard'); };
      // Applied to the app root everywhere else - admins on any tab, and
      // drivers outside a live session.
      $scope.hudStyle = function () { return panelStyle('hud'); };
      // ...and to the broadcast board, which is the whole app while it is on.
      $scope.bcStyle = function () { return panelStyle('broadcast'); };

      $scope.applyOpacity = function () { savePref('opacity', Number($scope.lbUi.opacity)); };

      // Every element with its own background follows the slider (the panel
      // fill, the header band and its border), through custom properties set on
      // the element: jqLite's .css() drops a --custom-prop.
      $scope.$watch('lbUi.opacity', function (op) {
        var o = Number(op);
        var css = $element[0].style;
        css.setProperty('--rm-panel-bg', 'rgba(15, 17, 22, ' + o + ')');
        // The header's tint and rule. Their alphas are the ones the stylesheet
        // used to hardcode, scaled by the slider so they fade in step.
        css.setProperty('--rm-accent-bg', 'rgba(255, 102, 0, ' + (o * 0.15) + ')');
        css.setProperty('--rm-accent-line', 'rgba(255, 102, 0, ' + (o * 0.5) + ')');
        // THE GRAYS LIFT AS THE FILL FADES. Tuned for a dark panel at the 0.85
        // default; below that they sit on the road and disappear.
        var t = Math.min(Math.max((0.85 - o) / 0.85, 0), 1);
        css.setProperty('--rm-muted', mixRgb([154, 160, 166], [232, 234, 237], t));
        css.setProperty('--rm-soft',  mixRgb([189, 193, 198], [241, 243, 244], t));
        css.setProperty('--rm-faint', mixRgb([95, 99, 104], [189, 193, 198], t));
        $element[0].classList.toggle('rm-see-through', o < 0.6);
      });
      function mixRgb(a, b, t) {
        return 'rgb(' + Math.round(a[0] + (b[0] - a[0]) * t) + ', '
          + Math.round(a[1] + (b[1] - a[1]) * t) + ', '
          + Math.round(a[2] + (b[2] - a[2]) * t) + ')';
      }

      // The board's measured size, for the driver bar and overlays. ONE
      // DIRECTION, board to bar (root-from-board converged on zero). Set directly
      // (jqLite drops --custom-props). A ResizeObserver, not a measuring $watch:
      // that forced 30+ layouts a second during live sessions.
      function measureBoard() {
        var board = $element[0].querySelector('.rm-table-wrap');
        var bar   = $element[0].querySelector('.rm-driverbar');
        var w = board ? board.offsetWidth : 0;
        var h = (board ? board.offsetHeight : 0) + (bar ? bar.offsetHeight : 0);
        // 'auto' rather than 0 while there is nothing to measure: a bar with no
        // width is a bar nobody can find the login button on.
        $element[0].style.setProperty('--rm-lb-width', w > 0 ? (w + 'px') : 'auto');
        $element[0].style.setProperty('--rm-lb-height', h > 0 ? (h + 'px') : 'auto');
      }

      var boardObserver = null;
      if (typeof ResizeObserver === 'function') {
        boardObserver = new ResizeObserver(measureBoard);
        // An identity check (querySelector forces no layout): has ng-if swapped
        // the board out? The observer answers size.
        $scope.$watch(function () {
          return $scope.minimalMode()
            ? $element[0].querySelector('.rm-table-wrap')
            : null;
        }, function (board) {
          boardObserver.disconnect();
          if (!board) { measureBoard(); return; }
          boardObserver.observe(board);
          var bar = $element[0].querySelector('.rm-driverbar');
          if (bar) { boardObserver.observe(bar); }
          measureBoard();
        });
      } else {
        // FALLBACK for a CEF with no ResizeObserver, the expensive way: KEPT, or
        // the driver bar loses its width.
        $scope.$watch(function () {
          if (!$scope.minimalMode()) { return ''; }
          var board = $element[0].querySelector('.rm-table-wrap');
          var bar   = $element[0].querySelector('.rm-driverbar');
          var w = board ? board.offsetWidth : 0;
          var h = (board ? board.offsetHeight : 0) + (bar ? bar.offsetHeight : 0);
          return w + 'x' + h;
        }, measureBoard);
      }



      // The HUD app host clips this app and only its layout editor can enlarge
      // it, so the grip stops at the host's edge.
      function hostBox() {
        var host = $element[0].parentElement;
        if (host && host.getBoundingClientRect) {
          var r = host.getBoundingClientRect();
          if (r.width > 0 && r.height > 0) { return r; }
        }
        // Standalone (no HUD host): the viewport is the only limit.
        return { right: window.innerWidth, bottom: window.innerHeight };
      }

      var resizeFrom = null;
      function onResizeMove(ev) {
        if (!resizeFrom) { return; }
        var panel = resizeFrom.panel;
        var w = Math.max(panel.minW, resizeFrom.w + (ev.clientX - resizeFrom.x));
        var h = Math.max(panel.minH, resizeFrom.h + (ev.clientY - resizeFrom.y));
        w = Math.min(w, resizeFrom.maxW);
        h = Math.min(h, resizeFrom.maxH);
        // Sized now, not in the async: the release clears resizeFrom and saves
        // the size before it runs.
        var size = panelSize[resizeFrom.name];
        size.w = Math.round(w);
        size.h = Math.round(h);
        $scope.$evalAsync(function () { invalidatePanelStyles(); });
      }
      function onResizeEnd() {
        document.removeEventListener('mousemove', onResizeMove);
        document.removeEventListener('mouseup', onResizeEnd);
        if (resizeFrom) {
          var size = panelSize[resizeFrom.name];
          savePref(resizeFrom.panel.wKey, size.w);
          savePref(resizeFrom.panel.hKey, size.h);
        }
        resizeFrom = null;
      }
      // Grip in the bottom-right corner of the panel. Listeners go on the
      // document so the drag keeps tracking even when the pointer leaves the
      // (small) grip element.
      function startResize(name, ev) {
        var panel = PANELS[name];
        var el = panel.el();
        if (!el) { return; }
        ev.preventDefault();
        ev.stopPropagation();
        var rect = el.getBoundingClientRect();
        var host = hostBox();
        resizeFrom = {
          name: name, panel: panel,
          x: ev.clientX, y: ev.clientY, w: rect.width, h: rect.height,
          // Room left between the panel's own top-left and the host's edges.
          maxW: Math.max(panel.minW, host.right - rect.left),
          maxH: Math.max(panel.minH, host.bottom - rect.top)
        };
        document.addEventListener('mousemove', onResizeMove);
        document.addEventListener('mouseup', onResizeEnd);
      }
      $scope.startLeaderboardResize = function (ev) { startResize('leaderboard', ev); };
      $scope.startHudResize         = function (ev) { startResize('hud', ev); };
      $scope.startBroadcastResize   = function (ev) { startResize('broadcast', ev); };

      function resetSize(name) {
        panelSize[name].w = null;
        panelSize[name].h = null;
        invalidatePanelStyles();
        savePref(PANELS[name].wKey, null);
        savePref(PANELS[name].hKey, null);
      }
      $scope.resetLeaderboardSize = function () { resetSize('leaderboard'); };
      $scope.resetHudSize         = function () { resetSize('hud'); };
      $scope.resetBroadcastSize   = function () { resetSize('broadcast'); };

      // The HUD app slot broadcasts this whenever the layout editor resizes
      // our window. A size stored from a bigger window would now hang past the
      // clip edge, leaving the grip stranded out of reach, so pull it back in.
      function clampStored(name, maxW, maxH) {
        var size = panelSize[name], panel = PANELS[name];
        if (size.w && maxW > 0 && size.w > maxW) {
          size.w = Math.max(panel.minW, Math.round(maxW));
          savePref(panel.wKey, size.w);
        }
        if (size.h && maxH > 0 && size.h > maxH) {
          size.h = Math.max(panel.minH, Math.round(maxH));
          savePref(panel.hKey, size.h);
        }
        invalidatePanelStyles();
      }
      $scope.$on('app:resized', function (ev, size) {
        if (!size) { return; }
        clampStored('hud', size.width, size.height);
        clampStored('leaderboard', size.width, size.height);
        clampStored('broadcast', size.width, size.height);
      });

      $scope.$on('$destroy', function () {
        document.removeEventListener('mousemove', onResizeMove);
        document.removeEventListener('mouseup', onResizeEnd);
        // The queue goes with the timer. A teardown that stopped the clock but
        // left eight notices waiting would show all of them the moment the app
        // came back, timestamped to a session that has since ended.
        if (noticeTimer) { clearTimeout(noticeTimer); noticeTimer = null; }
        noticeQueue.length = 0;
        // The drag listeners are on the root element, not on a row, so they
        // outlive every ng-repeat rebuild -- which is the point of delegating
        // them, and also why they have to be taken off by hand here.
        $element[0].removeEventListener('mousedown', onDragDown);
        document.removeEventListener('mousemove', onDragMove, true);
        document.removeEventListener('mouseup', onDragUp, true);
        if (vehErrTimer) { clearTimeout(vehErrTimer); }
        if (goTimer) { clearTimeout(goTimer); }
        // The size observer holds the board and the bar, which the HUD teardown
        // is about to throw away.
        if (boardObserver) { boardObserver.disconnect(); boardObserver = null; }
        stopLapTicker();
        // Going away: no editor is open, so Lua stops drawing its furniture.
        bngApi.engineLua('raceManager.setEditorOpen(false)');
        bngApi.engineLua('raceManager.setDerbyEditorOpen(false)');
      });
