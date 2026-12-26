      // ----------------------------------------------------------------
      // Own lap clock: live readout + post-lap hold
      // ----------------------------------------------------------------
      // How long a completed lap time stays on screen.
      var LAP_HOLD_MS = 3000;
      // The readout ticks between the bridge's 250 ms pushes, interpolated from
      // the last push, so it cannot drift.
      var LAP_TICK_MS = 100;
      // A new lap time REPLACES a held one at once; queueing would fall behind
      // on a short circuit.
      $scope.lapLive = null;   // { elapsed, at, lap }: last push + when it landed
      $scope.lapHold = null;   // { lapTime, lap, delta, until }: completed time on hold
      var lapTicker = null;

      function startLapTicker() {
        if (lapTicker) { return; }
        lapTicker = $interval(function () {
          // Expire the hold. Nothing else to do: the live readout is computed
          // on demand from lapLive, and this tick is what re-renders it.
          if ($scope.lapHold && Date.now() >= $scope.lapHold.until) {
            $scope.lapHold = null;
          }
          if ($scope.sectorHold && Date.now() >= $scope.sectorHold.until) {
            $scope.sectorHold = null;
          }
          // The sector hold keeps the ticker alive too, or a sector time shown
          // between laps would sit on screen until something else happened to
          // start it again.
          if (!$scope.lapLive && !$scope.lapHold && !$scope.sectorHold) {
            stopLapTicker();
          }
        }, LAP_TICK_MS);
      }
      // THE PIT CLOCK RUNS HERE. pitLeft only arrives with the route state,
      // which is pushed as the stop starts and ends and not between, so the bar
      // sat on 5.0s for the whole stop. Each push re-anchors the end time.
      var pitTicker = null;
      $scope.pitEndsAt = 0;
      $scope.pitClock = function () {
        return Math.max(0, ($scope.pitEndsAt - Date.now()) / 1000);
      };
      function pitTickerOn(on) {
        if (on && !pitTicker) { pitTicker = $interval(function () {}, 100); }
        if (!on && pitTicker) { $interval.cancel(pitTicker); pitTicker = null; }
      }

      function stopLapTicker() {
        if (lapTicker) { $interval.cancel(lapTicker); lapTicker = null; }
      }

      // Seconds on this lap right now: the bridge's last reading plus however
      // long ago it arrived.
      $scope.lapElapsed = function () {
        if (!$scope.lapLive) { return null; }
        return $scope.lapLive.elapsed + (Date.now() - $scope.lapLive.at) / 1000;
      };
      $scope.lapHolding = function () { return !!$scope.lapHold; };
      // IS THERE A LIVE TIMING RUN TO DRAW? The run owns a whole line, so an
      // empty one is a blank row across the bar -- which is what the panel
      // looked like between sessions before this asked the question.
      $scope.showTiming = function () {
        return $scope.phase === 'racing' || $scope.phase === 'finished'
          || $scope.phase === 'qualifying' || $scope.showLapTime();
      };
      // Shown with a clock running or a time held. A held sector counts, or a
      // sector could only appear beside a lap time.
      $scope.showLapTime = function () {
        return !!$scope.lapLive || !!$scope.lapHold || !!$scope.sectorHold;
      };
      // On the out lap now? From the lap clock feed, which is instant (the driver
      // row is a broadcast behind).
      $scope.onOutLap = function () {
        return !!($scope.lapLive && $scope.lapLive.outLap);
      };
      // ...and the moment it ENDS, held on screen for a few seconds in place of
      // the lap time a scored lap would leave there.
      $scope.outLapDone = function () {
        return !!($scope.lapHold && $scope.lapHold.outLap);
      };

      // Live lap clock from the bridge (250 ms), interpolated between pushes.
      $scope.$on('RaceManagerLapTime', function (event, data) {
        $scope.$evalAsync(function () {
          if (!data || !data.running) {
            $scope.lapLive = null;
            if (!$scope.lapHold) { stopLapTicker(); }
            return;
          }
          $scope.lapLive = {
            elapsed: data.elapsed || 0,
            at: Date.now(),
            lap: data.lap || null,
            outLap: !!data.outLap
          };
          startLapTicker();
        });
      });

      // A lap completed: hold its time. An out lap arrives with NO time: a number
      // shown for it is one a driver will try to beat.
      $scope.$on('RaceManagerLapDone', function (event, data) {
        if (!data) { return; }
        if (!data.outLap && typeof data.lapTime !== 'number') { return; }
        $scope.$evalAsync(function () {
          $scope.lapHold = {
            lapTime: data.outLap ? null : data.lapTime,
            outLap: !!data.outLap,
            // A checkpoint was skipped on it: shown, and marked as counting for nothing.
            cut: !!data.cut,
            lap: data.lap || null,
            delta: (typeof data.delta === 'number') ? data.delta : null,
            until: Date.now() + LAP_HOLD_MS
          };
          startLapTicker();
          // Practice keeps its laps on screen (there is no board), session-local
          // and never sent. practiceComplete too: the target lap ends the run.
          if (($scope.practice || $scope.practiceComplete) && !data.outLap
              && typeof data.lapTime === 'number') {
            if ($scope.practiceBest === null || data.lapTime < $scope.practiceBest) {
              $scope.practiceBest = data.lapTime;
            }
            $scope.practiceLaps.unshift({
              lap: data.lap || ($scope.practiceLaps.length + 1),
              time: data.lapTime,
              delta: (typeof data.delta === 'number') ? data.delta : null
            });
            // Bounded, because this is a DRIVER's screen and every row is
            // watched. Ten laps is more than anybody reads at a glance and keeps
            // the panel off the low-end budget the rest of the client respects.
            if ($scope.practiceLaps.length > 10) { $scope.practiceLaps.pop(); }
          }
        });
      });

      // Sector times, held briefly, against this driver's BEST for the sector
      // (last lap swings on one corner). Local: no server round trip.
      var SECTOR_HOLD_MS = 4000;
      $scope.sectorHold = null;
      $scope.sectorHolding = function () { return !!$scope.sectorHold; };
      $scope.$on('RaceManagerSector', function (event, data) {
        if (!data || typeof data.time !== 'number') { return; }
        $scope.$evalAsync(function () {
          $scope.sectorHold = {
            sector: data.sector, count: data.count, time: data.time,
            // null on the first visit to a sector: nothing to compare against,
            // and a 0.000 would read as "dead level" rather than "no data".
            delta: (typeof data.delta === 'number') ? data.delta : null,
            best: data.best === true,
            until: Date.now() + SECTOR_HOLD_MS
          };
          startLapTicker();
        });
      });

      // Admin authentication. Every editor/admin control stays hidden until the
      // server confirms a login (RaceManagerAuth). authUi holds the two inputs.
      $scope.isAdmin = false;
      $scope.authUi = { password: '', newPassword: '', newModPassword: '', modOffConfirm: false, accountName: '' };
      // config.json's moderator names, on a full admin's own updates only.
      $scope.modAccounts = [];
      $scope.adminAccounts = [];
      $scope.authError = false;   // true after a rejected login attempt
      $scope.authWait = null;     // too many of them: how long the server refuses more
      // Is the admin password still the shipped one ({ on }): full admins only.
      $scope.defaultPassword = null;
      // WHICH TIER this login is worth: 'admin' or 'moderator'. isAdmin still
      // means "may run the night" and still gates every control it gated
      // before, because that is what both tiers are for.
      $scope.adminRole = null;
      // What a moderator may not do: change a password, clear results, delete a
      // layout. A null role (offline, or an older server) is the WIDER tier.
      $scope.isFullAdmin = function () {
        return $scope.isAdmin && $scope.adminRole !== 'moderator';
      };
      // For the panel's own explanation of why a control is missing.
      $scope.isModerator = function () {
        return $scope.isAdmin && $scope.adminRole === 'moderator';
      };
      // Non-admins always see live timing; the login prompt sits over it, and the
      // header Login button brings it back.
      $scope.adminPresent = false;   // does the server currently have any admin?
      // Closed until asked for (the lock buttons in the driver bar and header).
      $scope.showLogin = false;      // is the login prompt visible?
      $scope.loginPinned = false;    // user explicitly asked to see login
      $scope.pwMsg = null;           // transient confirmation after a password change
