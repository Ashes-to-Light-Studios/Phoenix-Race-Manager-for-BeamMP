      // ------------------------------------------------------------------
      // Display aliases (presentation only)
      // ------------------------------------------------------------------
      // The single name resolution point; `row.id` stays the key everywhere, and
      // a missing alias falls back to the guest name.
      $scope.driverName = function (row) {
        if (!row) { return ''; }
        return row.alias || row.name || '';
      };
      // Real name, shown to admins beside the alias so a renamed driver can
      // still be tied back to the session that set the lap times. Not when it
      // is the same name (a logged-in player named for their account).
      $scope.realName = function (row) {
        if (!row || !row.alias) { return ''; }
        var name = String(row.name || '');
        return String(row.alias).toLowerCase() === name.toLowerCase() ? '' : name;
      };
      // Admin-only alias editor inputs, keyed by driver id. Bound through an
      // object for the same ng-if child-scope reason every other input is.
      $scope.aliasUi = { input: {}, newName: '' };

      // ------------------------------------------------------------------
      // Build stamps
      // ------------------------------------------------------------------
      // Three separately deployed pieces, and BeamNG caches UI files: a stale
      // app.js just ignores a call, silently. Bump with main.lua, raceManager.lua
      // and app.json's "version" (wiring_test).
      var APP_BUILD = '0.39.0';
      $scope.appBuild    = APP_BUILD;
      $scope.clientBuild = null;   // from the client bridge (RaceManagerRoute)
      $scope.serverBuild = null;   // from the server broadcast (RaceManagerUpdate)
      $scope.buildsMatch = function () {
        if (!$scope.clientBuild || !$scope.serverBuild) { return true; }  // unknown yet
        return $scope.appBuild === $scope.clientBuild
          && $scope.appBuild === $scope.serverBuild;
      };
      $scope.applyAlias = function (row) {
        if (!row) { return; }
        var v = $scope.aliasUi.input[row.id];
        bngApi.engineLua('raceManager.setAlias(' + row.id + ', '
          + luaStr(v === undefined || v === null ? '' : String(v)) + ')');
      };
      $scope.clearAlias = function (row) {
        if (!row) { return; }
        $scope.aliasUi.input[row.id] = '';
        bngApi.engineLua('raceManager.setAlias(' + row.id + ", '')");
      };

      // The lap a driver is on, not their crossings: an owed out lap read "3/2"
      // on the last lap. While it is owed, the cell says so.
      $scope.lapLabel = function (row) {
        if (!row || !row.currentLap) { return '-'; }
        // QUALIFYING gives its out lap away -- it is not one of the laps you were
        // promised, so it is not counted here either. A RACE's first lap counts
        // like any other; it simply sets no time.
        if ($scope.sessionKind === 'quali') {
          if (row.outLap) { return 'OUT'; }
          var q = row.currentLap - ($scope.qualiOutLap ? 1 : 0);
          if (q < 1) { q = 1; }
          return q + '/' + $scope.totalLaps;
        }
        // A FORMATION LAP IS NOT LAP 1, and it is the same give-away qualifying's
        // out lap is: it is driven, it is not scored, and it is not one of the
        // laps the race promised. While it is being run the cell says so.
        if ($scope.pacedRace() && row.outLap) { return 'PACE'; }
        // No target, no denominator (a timed race); once the leader is past, the
        // final lap number is the target.
        var target = $scope.raceLapTarget();
        var n = $scope.raceLapNumber(row);
        return target ? (n + '/' + target) : String(n);
      };

      // Progress through a point-to-point stage. Without the route yet, the count
      // alone (no invented total).
      $scope.stageProgress = function (row) {
        if (!row) { return '-'; }
        if (row.status === 'finished') { return 'done'; }
        var done = row.cpCleared || 0;
        // The loaded route's own length, which this panel already has: it is
        // what the Track tab counts. Read from here rather than asking the
        // server for slotCount, which is the same number twice on the wire.
        var total = ($scope.routeWaypoints || []).length;
        return total > 0 ? (done + '/' + total) : String(done);
      };

      // Run behind the pace car? The RULE, stable for the session (the server's
      // paceLapArmed).
      $scope.pacedRace = function () {
        return !!$scope.paceLap && $scope.sessionKind !== 'quali'
          && !$scope.pointToPoint;
      };

      // The racing lap, not crossings: behind the pace car the first crossing is
      // the formation lap ("6/5" at the flag).
      function racingLap(n) { return $scope.pacedRace() ? Math.max(1, n - 1) : n; }
      $scope.raceLapNumber = function (row) { return racingLap((row && row.currentLap) || 0); };

      // The lap target, or null: the same rule as effectiveLapTarget and
      // sessionLapTarget. In racing laps (the pace lap comes out of lastLapNum),
      // and a heat's own distance.
      $scope.raceLapTarget = function () {
        var paced = $scope.pacedRace() ? 1 : 0;
        if ($scope.lastLapNum) {
          return Math.max(1, $scope.lastLapNum - paced);
        }
        if ($scope.raceMode === 'timed') { return null; }
        var laps = $scope.sessionRaceLaps();
        return laps > 0 ? laps : null;
      };

      // The distance the session on track is being run to. The server's
      // raceDistance, said here: a heat runs heatLaps when that is set, and
      // everything else runs the race's lap count.
      $scope.sessionRaceLaps = function () {
        var extra = $scope.sessionKind !== 'quali' ? ($scope.extraLaps || 0) : 0;
        if ($scope.heatCount > 0 && $scope.heatCurrent > 0 && $scope.heatLaps > 0) {
          return $scope.heatLaps + extra;
        }
        return $scope.totalLaps + extra;
      };

      $scope.phaseLabel = function () {
        if ($scope.sessionKind === 'quali' && QUALI_PHASE_LABELS[$scope.phase]) {
          return QUALI_PHASE_LABELS[$scope.phase];
        }
        return PHASE_LABELS[$scope.phase] || $scope.phase;
      };
      $scope.statusLabel = function (s) {
        // While a grid is being called, on the slot means Ready.
        if (s === 'gridded' && $scope.readyCheck && $scope.phase === 'grid') { return 'Ready'; }
        return STATUS_LABELS[s] || s;
      };

      // OUT LAP in the time cell only for a driver still in the session: the flag
      // stays set on a DNF.
      $scope.showOutLap = function (row) {
        if (!row || !row.outLap) { return false; }
        // QUALIFYING ONLY. A race gridded away from the line owes an out lap
        // too, so this put "OUT LAP" in the Best Lap column of every row on a
        // race grid, for a lap that a race scores like any other.
        if ($scope.sessionKind !== 'quali') { return false; }
        return row.status === 'qualifying' || row.status === 'gridded';
      };

      // Full text for a driver's status cell: the server's ruling reason wins
      // (e.g. "Disqualified - Missed Joker") so the live table matches the
      // exported results file exactly.
      $scope.outcomeLabel = function (row) {
        if (row.outReason) { return row.outReason; }
        return $scope.statusLabel(row.status);
      };
