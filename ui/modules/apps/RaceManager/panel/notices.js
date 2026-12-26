      // ------------------------------------------------------------------
      // Regulation notices, forced spectating and vehicle rejections
      // ------------------------------------------------------------------
      // ONE QUEUE for everything transient. Notices RANK: a higher one preempts
      // and the displaced one waits; equal ranks queue in order. Presentation is
      // per kind in NOTICE_STYLE, so a new notification is one row. Long: this is
      // the primary channel (no chat app), read at speed.
      var NOTICE_DEFAULT = { rank: 0, flash: false, ms: 9000, color: 'gray' };
      var NOTICE_STYLE = {
        // Flags outrank everything and get the flag band in their own color
        // (`flash`: the band with the waving flag, not the panel). REPLACE:
        // only the latest flag is true.
        flag:     { rank: 40, flash: true,  ms: 4500, replace: true },
        // Being removed from the session, or having a car refused, is the other
        // class a driver cannot afford to miss.
        spectate: { rank: 30, flash: false, ms: 9000 },
        vehicle:  { rank: 30, flash: false, ms: 9000 },
        session:  { rank: 20, flash: false, ms: 9000 },
        // Out of resets gets the band, amber (about one car, not the session).
        resetsout: { rank: 25, flash: true, ms: 4500, color: 'amber' },
        // The band: the strip was nearly invisible over the road on a driver's
        // panel.
        fastest:  { rank: 10, flash: true,  ms: 4500, color: 'gold' },
        // Pit steps REPLACE each other (only the latest is true); above the
        // session notices.
        pit:      { rank: 22, flash: false, ms: 4000, replace: true },
        // Everything else (grid, joker, reset, ghost, finish, server) takes
        // NOTICE_DEFAULT. They are the running commentary.
      };
      function noticeStyle(kind) {
        var s = NOTICE_STYLE[kind] || NOTICE_DEFAULT;
        return {
          rank:   s.rank   !== undefined ? s.rank   : NOTICE_DEFAULT.rank,
          flash:  s.flash  !== undefined ? s.flash  : NOTICE_DEFAULT.flash,
          ms:     s.ms     !== undefined ? s.ms     : NOTICE_DEFAULT.ms,
          color: s.color !== undefined ? s.color : NOTICE_DEFAULT.color,
          replace: s.replace === true
        };
      }

      // How long a notice has to have been up before being preempted counts as
      // having been read. Under this it is requeued, over it is dropped.
      var NOTICE_MIN_SEEN = 700;
      var noticeTimer = null;
      var noticeQueue = [];

      function noticeClear() {
        if (noticeTimer) { clearTimeout(noticeTimer); noticeTimer = null; }
      }

      // Show the highest-ranked thing waiting, if anything is.
      function noticeAdvance() {
        noticeClear();
        if (!noticeQueue.length) { $scope.notice = null; return; }
        var best = 0;
        for (var i = 1; i < noticeQueue.length; i++) {
          if (noticeQueue[i].rank > noticeQueue[best].rank) { best = i; }
        }
        var next = noticeQueue.splice(best, 1)[0];
        next.shownAt = Date.now();
        $scope.notice = next;
        noticeTimer = setTimeout(function () {
          $scope.$evalAsync(noticeAdvance);
        }, next.ms);
      }

      // A cap (a spinning car floods resets): the OLDEST LOW-RANKED goes, never a
      // caution.
      var NOTICE_QUEUE_MAX = 8;
      function noticeTrim() {
        while (noticeQueue.length > NOTICE_QUEUE_MAX) {
          var worst = 0;
          for (var i = 1; i < noticeQueue.length; i++) {
            if (noticeQueue[i].rank < noticeQueue[worst].rank) { worst = i; }
          }
          noticeQueue.splice(worst, 1);
        }
      }

      // `color` is the notice's own, which a flag needs: every flag is kind
      // 'flag', and dropping this painted all of them the same gray.
      // `still`: shown as the strip even for a kind that flashes (GET READY,
      // which must not flash before the green does).
      function noticePush(kind, msg, sub, color, still) {
        var st = noticeStyle(kind);
        var item = { kind: kind, msg: msg, sub: sub || null, rank: st.rank,
                     flash: st.flash && !still, ms: st.ms, color: color || st.color };
        // A kind that replaces: drop anything of its kind still waiting, and if
        // one is up, take its place now rather than after it.
        if (st.replace) {
          noticeQueue = noticeQueue.filter(function (q) { return q.kind !== kind; });
          if ($scope.notice && $scope.notice.kind === kind) {
            noticeQueue.push(item);
            noticeAdvance();
            return;
          }
        }
        // Nothing showing: straight up.
        if (!$scope.notice) {
          noticeQueue.push(item);
          noticeAdvance();
          return;
        }
        // Outranks what is up: preempt it. The displaced notice is requeued ONLY
        // if not yet seen for MIN_SEEN, or a fastest lap replays after the flag.
        if (item.rank > $scope.notice.rank) {
          var seen = Date.now() - ($scope.notice.shownAt || 0);
          if (seen < NOTICE_MIN_SEEN) { noticeQueue.push($scope.notice); }
          noticeQueue.push(item);
          noticeTrim();
          noticeAdvance();
          return;
        }
        noticeQueue.push(item);
        noticeTrim();
      }
      // Reachable from the rest of the controller, and the only way in.
      $scope.pushNotice = noticePush;

      // THE FLAG BAND FOLDS SHUT before it goes. ng-if drops an element at once
      // ($animate is off in the game), and the band is in the flow, so the board
      // jumped up its height. A hold keeps the last value for BAND_OUT_MS with
      // `out` set (.rm-flagband-out folds it), then lets go. A new value inside
      // that window takes the band straight back.
      var BAND_OUT_MS = 200;
      function bandHold(apply) {
        var held = null;
        var timer = null;
        return function (v) {
          if (v) {
            if (timer) { clearTimeout(timer); timer = null; }
            held = v;
            apply(v, false);
            return;
          }
          if (!held || timer) { return; }
          apply(held, true);
          timer = setTimeout(function () {
            $scope.$evalAsync(function () {
              timer = null;
              held = null;
              apply(null, false);
            });
          }, BAND_OUT_MS);
        };
      }
      $scope.band = null;
      $scope.bandOut = false;
      $scope.$watch(function () {
        // Under the flash, the one band that stays: a place to give back.
        return $scope.notice && $scope.notice.flash ? $scope.notice : $scope.letByBand;
      }, bandHold(function (v, out) { $scope.band = v; $scope.bandOut = out; }));
      // The derby's warning band, from derbyWarning. A new object every frame
      // while it runs, which the hold takes as one band that is still up.
      $scope.derbyBand = null;
      $scope.derbyBandOut = false;
      $scope.$watch('derbyWarning', bandHold(function (v, out) {
        $scope.derbyBand = v;
        $scope.derbyBandOut = out;
      }));

      $scope.$on('RaceManagerNotice', function (event, data) {
        if (!data || !data.msg) { return; }
        $scope.$evalAsync(function () {
          noticePush(data.kind || 'info', data.msg, data.sub, data.color, data.still === true);
        });
      });

      // Reset ghosting countdown, pushed at ~10 Hz and interpolated. `blocked`:
      // time is up but a car is in the way, so "MOVE CLEAR" (no time limit).
      var ghostTicker = null;
      function stopGhostTicker() {
        if (ghostTicker) { clearInterval(ghostTicker); ghostTicker = null; }
      }
      $scope.$on('RaceManagerGhost', function (event, data) {
        $scope.$evalAsync(function () {
          if (!data || !data.active) {
            $scope.ghost = null;
            stopGhostTicker();
            return;
          }
          $scope.ghost = {
            left: data.left || 0,
            at: Date.now(),
            blocked: !!data.blocked,
            warn: !!data.warn
          };
          if (!ghostTicker) {
            ghostTicker = setInterval(function () {
              $scope.$evalAsync(function () {
                if (!$scope.ghost) { stopGhostTicker(); return; }
                if ($scope.ghost.blocked) { $scope.ghostLeft = 0; return; }
                var elapsed = (Date.now() - $scope.ghost.at) / 1000;
                $scope.ghostLeft = Math.max($scope.ghost.left - elapsed, 0);
              });
            }, 100);
          }
          $scope.ghostLeft = $scope.ghost.blocked ? 0 : $scope.ghost.left;
        });
      });
      $scope.$on('$destroy', stopGhostTicker);

      $scope.$on('RaceManagerSpectator', function (event, data) {
        $scope.$evalAsync(function () {
          $scope.carTaken = !!(data && data.spectating);
          $scope.spectatorReason = $scope.carTaken ? (data.reason || null) : null;
        });
      });

      // "Vehicle/Setup not allowed in this session." - stays until dismissed or
      // superseded, because it explains why the player has no car.
      var vehErrTimer = null;
      $scope.$on('RaceManagerVehicleError', function (event, data) {
        $scope.$evalAsync(function () {
          $scope.vehicleError = {
            message: (data && data.message) || 'Vehicle/Setup not allowed in this session.',
            detail: (data && data.detail) || ''
          };
          if (vehErrTimer) { clearTimeout(vehErrTimer); }
          vehErrTimer = setTimeout(function () {
            $scope.$evalAsync(function () { $scope.vehicleError = null; });
          }, 10000);
        });
      });

      $scope.dismissVehicleError = function () { $scope.vehicleError = null; };

      // Password change confirmed by the server - flash a short note in the
      // admin bar so the change is acknowledged even outside the editor panel.
      var pwMsgTimer = null;
      $scope.$on('RaceManagerPasswordChanged', function (event, data) {
        $scope.$evalAsync(function () {
          // WHICH password, because there are two of them now and "updated"
          // over the wrong one is worse than saying nothing.
          var which = (data && data.role === 'moderator')
            ? (data.cleared ? 'Moderator login turned off' : 'Moderator password updated')
            : 'Admin password updated';
          $scope.pwMsg = '✓ ' + which + (data && data.by ? ' by ' + data.by : '');
          if (pwMsgTimer) { clearTimeout(pwMsgTimer); }
          pwMsgTimer = setTimeout(function () {
            $scope.$evalAsync(function () { $scope.pwMsg = null; });
          }, 4000);
        });
      });

      // Admin auth result from the server (or an offline auto-grant). Success
      // reveals every admin/editor control; failure flags the login box.
      $scope.$on('RaceManagerAuth', function (event, data) {
        $scope.$evalAsync(function () {
          var ok = !!(data && data.success);
          // `restored`: handed back, not typed, so it cannot be a wrong password.
          var restored = !!(data && data.restored);
          // `lapsed`: the server refused a command as unauthenticated. Not a
          // wrong password, but the login comes to the admin.
          var lapsed = !!(data && data.lapsed);
          $scope.isAdmin = ok;
          // Absent means full admin, per isFullAdmin above. Cleared with the
          // flag so a rejected login cannot leave the last tier behind.
          $scope.adminRole = ok ? (data && data.role) || null : null;
          $scope.authError = !ok && !restored && !lapsed;
          var wait = Number(data && data.wait) || 0;
          $scope.authWait = $scope.authError && wait > 0
            ? (wait < 90 ? Math.ceil(wait) + ' seconds' : Math.ceil(wait / 60) + ' minutes') : null;
          if (!ok) { $scope.defaultPassword = null; $scope.rev = null; }
          if (lapsed) { $scope.showLogin = true; }
          if (ok) {
            $scope.authUi.password = '';
            $scope.showLogin = false;
            $scope.loginPinned = false;
          }
          // Admin status gates the editor, so the Lua-side flag moves with it.
          pushEditorOpen();
          // Logging in with the Admin tab already open changes no tab, so the
          // map list would never be asked for.
          if (ok && $scope.adminTab === 'admin') {
            bngApi.engineLua('raceManager.mapRequest()');
          }
        });
      });

      // The Lua encoder writes an EMPTY table as {}: normalize to an array.
      function toArray(v) {
        if (Array.isArray(v)) { return v; }
        if (v && typeof v === 'object') {
          return Object.keys(v).map(function (k) { return v[k]; });
        }
        return [];
      }

      // THE GARAGE LIST, sent on its own when it changes rather than with every
      // state push. `seq` drops a list that arrives after a newer one: a
      // broadcast and a reply to one client are not ordered against each other.
      var garageRev = { boot: null, seq: -1 };
      function applyGarage(data) {
        $scope.garage = toArray(data.garage);
        // Derived here, not per digest (it allocates). Only rows with a stored
        // car (`spawn`); a press names its row by INDEX and the car is fetched
        // then.
        $scope.garageSpawnable = [];
        for (var gsi = 0; gsi < $scope.garage.length; gsi++) {
          if (!$scope.garage[gsi]) { continue; }
          // On EVERY row: the admin's Garage tab Take button needs it too.
          $scope.garage[gsi].index = gsi + 1;     // Lua counts from one
          if ($scope.garage[gsi].spawn) {
            $scope.garageSpawnable.push($scope.garage[gsi]);
          }
        }
        // Seeded from the server, except a box being edited (debounced).
        for (var gi = 0; gi < $scope.garage.length; gi++) {
          var srv = $scope.garage[gi].class || '';
          if ($scope.garageClassUi.input[gi] === undefined) {
            $scope.garageClassUi.input[gi] = srv;
          }
        }
        $scope.garageClassUi.input.length = $scope.garage.length;
        $scope.garageEnforce = !!data.garageEnforce;
        if (data.garageMode === 'model' || data.garageMode === 'parts'
            || data.garageMode === 'strict') {
          $scope.garageMode = data.garageMode;
        }
        $scope.garageSets = toArray(data.garageSets);
        // A set deleted (or renamed) elsewhere must not stay selected, or
        // Load and Delete point at a file that is gone.
        if ($scope.garageSetUi.selected
            && $scope.garageSets.indexOf($scope.garageSetUi.selected) === -1) {
          $scope.garageSetUi.selected = '';
        }
      }
      $scope.$on('RaceManagerGarage', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          if (data.boot === garageRev.boot && data.seq < garageRev.seq) { return; }
          garageRev.boot = data.boot;
          garageRev.seq = data.seq;
          applyGarage(data);
        });
      });

      $scope.$on('RaceManagerLayouts', function (event, data) {
        if (!data) {
          console.warn('[PhoenixRM] RaceManagerLayouts event with no data');
          return;
        }
        $scope.$evalAsync(function () {
          $scope.layouts = toArray(data.layouts);
          $scope.layouts.forEach(function (l) { l.checkpoints = toArray(l.checkpoints); });
          $scope.layoutMap = data.map || '';
          console.log('[PhoenixRM] Layout list received: ' + $scope.layouts.length
            + ' layout(s) for map "' + $scope.layoutMap + '"');
          // Keep the selection if the layout still exists after a refresh.
          if (!Array.isArray($scope.layouts)) { $scope.layouts = []; }
          var stillThere = $scope.layouts.some(function (l) {
            return l.name === $scope.layoutUi.selected;
          });
          if (!stillThere) { $scope.layoutUi.selected = ''; }
          // Nothing to pick from -> make sure the menu isn't left hanging open.
          if (!$scope.layouts.length) { $scope.layoutDropdownOpen = false; }
          rebuildLayoutMenu();
          schedulePreview();
        });
      });
