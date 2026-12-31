      // ------------------------------------------------------------------
      // Live positions
      // ------------------------------------------------------------------
      // Rendered in the order sent: the server stamps `position` while walking the
      // sorted array (stress_test pins it), so no re-sort per digest. `track by
      // row.id` moves the rows instead of rebuilding them.

      // Movement indicator: remembers the last position seen for each driver
      // and flags gains/losses for a few seconds.
      var POS_FLASH_MS = 2500;
      var lastPositions = {};   // id -> last position integer
      var posMoves = {};        // id -> { dir: 'up'|'down', at: timestamp }

      function trackPositionChanges(drivers) {
        var now = Date.now();
        drivers.forEach(function (row) {
          var prev = lastPositions[row.id];
          if (typeof row.position === 'number') {
            if (typeof prev === 'number' && prev !== row.position) {
              posMoves[row.id] = { dir: row.position < prev ? 'up' : 'down', at: now };
            }
            lastPositions[row.id] = row.position;
          }
        });
      }

      $scope.posMove = function (row) {
        var m = posMoves[row.id];
        if (!m || (Date.now() - m.at) > POS_FLASH_MS) { return ''; }
        return m.dir;
      };

      // Position cell text. Finishers keep their classified place; drivers who
      // are out show a dash rather than a misleading number.
      $scope.positionLabel = function (row) {
        if (row.status === 'dnf' || row.status === 'dsq') { return '-'; }
        return row.position ? ('P' + row.position) : '-';
      };

      // Meters to this client's next checkpoint, for the header readout.
      $scope.formatDistance = function (d) {
        if (d === null || d === undefined) { return ''; }
        return (d >= 1000) ? ((d / 1000).toFixed(2) + ' km') : (Math.round(d) + ' m');
      };

      // Joker cell for the race table.
      $scope.jokerLabel = function (row) {
        if (!$scope.jokerEnabled) { return '-'; }
        // Owed twice after a jump start: 1/2 until both are in, and ! past them.
        var due = row.jokerDue || 1;
        if (!row.jokerTaken) { return due > 1 ? '0/' + due : '-'; }
        if (row.jokerTaken > due) { return '×' + row.jokerTaken + '!'; }
        if (row.jokerTaken < due) { return row.jokerTaken + '/' + due; }
        return due > 1 ? '×' + due : 'L' + (row.jokerLap || '?');
      };

      // Reset cell: used/allowed, or a dash when resets are unlimited.
      // (These helpers also keep raw comparison operators out of the template.)
      $scope.resetsLimited = function () { return $scope.maxResets >= 0; };
      // "2/3" - clamped so the counter can never exceed the limit or grow a
      // "+N" tail. Blocked attempts still reach the server and the exported
      // results file; the live counter only ever shows used/allowed.
      $scope.resetLabel = function (row) {
        if (!$scope.resetsLimited()) { return '∞'; }
        return Math.min(row.resets || 0, $scope.maxResets) + '/' + $scope.maxResets;
      };
      $scope.resetsLow = function (row) {
        return $scope.resetsLimited() && ($scope.maxResets - (row.resets || 0)) <= 0;
      };
      $scope.myResetsLow = function () {
        return $scope.resetsLimited() && ($scope.maxResets - $scope.resetsUsed) <= 0;
      };
      // Human-readable summary of the current reset ruleset.
      $scope.resetRuleLabel = function () {
        if (!$scope.resetsLimited()) { return 'unlimited'; }
        return $scope.maxResets === 0 ? 'none' : ($scope.maxResets + ' each');
      };

      // ------------------------------------------------------------------
      // Module 3: minimalist driver view
      // ------------------------------------------------------------------
      // A session the driver takes part in; a derby counts from FORM-UP.
      $scope.sessionLive = function () {
        return $scope.phase === 'qualifying' || $scope.phase === 'countdown'
          || $scope.phase === 'racing' || $scope.derbyActive();
      };
      // A session whose rules are locked: the field is standing on the grid or
      // running. Start Quali and Generate Grid are refused by the server from
      // here on, so the buttons say so rather than looking broken.
      $scope.sessionUnderWay = function () {
        return $scope.phase === 'countdown' || $scope.phase === 'racing'
          || $scope.phase === 'qualifying';
      };
      // Race and Spectate: not during a race, nor for a driver still in a derby.
      // The server refuses both.
      $scope.entryOpen = function () {
        return !$scope.sessionUnderWay() && !($scope.derbyActive()
          && $scope.derby.players.some(function (p) { return p.id === $scope.myPid && p.status === 'alive'; }));
      };
      // Generate Grid is NOT gated on that: it supersedes qualifying (the
      // disabled button made it look like Start Quali). A live RACE is still
      // refused.
      $scope.raceUnderWay = function () {
        return $scope.phase === 'countdown' || $scope.phase === 'racing';
      };
      // Minimal mode: only the leaderboard is left. A driver's for the whole of a
      // live session, an admin's while they race in it (raceview.js).
      $scope.minimalMode = function () {
        return $scope.isAdmin ? $scope.raceView() : $scope.sessionLive();
      };
      // A RACE OR QUALIFYING SESSION THE FIELD IS IN, from the grid to the flag.
      // Unlike sessionLive() this counts the grid: a called field is in the
      // session already, and it is where a guest wants the race table most.
      $scope.raceSessionLive = function () {
        return $scope.phase === 'grid' || $scope.phase === 'countdown'
          || $scope.phase === 'racing' || $scope.phase === 'qualifying';
      };
      // The derby board takes a driver's view only while no race session is.
      // A live race OWNS the board: a derby left formed up behind it (its whole
      // field gone, say) once replaced every guest's race table with an empty
      // "No participants recorded." in the middle of a race, while the admin's
      // board, which follows their tab, looked fine.
      $scope.derbyOnBoard = function () {
        return $scope.derbyActive() && !$scope.raceSessionLive();
      };
      // Which board fills the leaderboard area: a DRIVER's follows the session (a
      // formed derby), an ADMIN's the mode they are in, except in the race view.
      // `drivers` still holds the last race during a derby.
      $scope.boardByMode = function () { return $scope.isAdmin && !$scope.raceView(); };
      $scope.derbyBoardOnly = function () {
        return $scope.boardByMode() ? $scope.isMode('derby') : $scope.derbyOnBoard();
      };

      // Qualifying view for the whole quali session, and in waiting while its
      // provisional times exist.
      $scope.isQualiView = function () {
        if ($scope.phase === 'waiting' || $scope.phase === 'finished') {
          return $scope.drivers.some(function (d) { return d.qualiBest != null; })
            && $scope.phase === 'waiting';
        }
        return $scope.sessionKind === 'quali';
      };

      // ------------------------------------------------------------------
      // Module 5: the broadcast board
      // ------------------------------------------------------------------
      // A board for somebody WATCHING: the whole field, who is out and why, and a
      // camera. For anyone not in the field: pressed Spectate OR car taken (two
      // variables, deliberately).
      $scope.spectatorView = function () {
        return $scope.spectating === true || $scope.carTaken === true;
      };
      // Dot rule: the board's controls live inside its own ng-if, whose child
      // scope would shadow a bare primitive.
      $scope.broadcast = {
        on: loadPref('broadcast', false) === true,
        // race | points. Separate from the cup panel's own `view`, which is an
        // admin editing standings; this one is a stream graphic.
        view: loadPref('broadcastView', 'race') === 'points' ? 'points' : 'race',
        // Whose car the camera is actually on, reported back by the client Lua
        // rather than assumed from the click. A click that could not resolve a
        // car must not leave the board marking a row it never reached.
        watching: null
      };
      // ON is not enough: the board is only ever shown to somebody out of the
      // field. It is also not STICKY across spells -- see the watcher below.
      $scope.broadcastMode = function () {
        return $scope.broadcast.on && $scope.spectatorView();
      };
      $scope.broadcastView = function (v) { return $scope.broadcast.view === v; };
      // The cup is pushed only when it CHANGES, so a board opened an hour into a
      // race night would render an empty standings table until the next race
      // finished. Same pull the admin's cup tab does as it comes on screen.
      function pullCupState() {
        bngApi.engineLua('raceManager.cupRequestState()');
      }
      $scope.toggleBroadcast = function () {
        $scope.broadcast.on = !$scope.broadcast.on;
        savePref('broadcast', $scope.broadcast.on);
        // Lua knows nothing of this mode: re-push, or the editor furniture streams
        // over the race.
        pushEditorOpen();
        if ($scope.broadcast.on) { pullCupState(); }
      };
      $scope.setBroadcastView = function (v) {
        $scope.broadcast.view = (v === 'points') ? 'points' : 'race';
        savePref('broadcastView', $scope.broadcast.view);
        if ($scope.broadcast.view === 'points') { pullCupState(); }
      };

      // Put the camera on a driver. The row's `id` is the BeamMP player id, and
      // it is the only handle that means the same thing on every client - so it
      // is what goes to Lua, which resolves it to a local car.
      $scope.watchDriver = function (row) {
        if (!row || row.id === null || row.id === undefined) { return; }
        var pid = Number(row.id);
        if (!isFinite(pid)) { return; }
        bngApi.engineLua('raceManager.spectateDriver(' + pid + ')');
      };
      // Same, from a standings row: only an entry bound to a connected driver has
      // a car.
      $scope.watchEntry = function (row) {
        if (!row) { return; }
        var pid = $scope.cupPidOf[row.entryId];
        if (pid === undefined || pid === null) { return; }
        $scope.watchDriver({ id: pid });
      };
      $scope.canWatchEntry = function (row) {
        return !!row && $scope.cupPidOf[row.entryId] !== undefined;
      };
      $scope.isWatching = function (row) {
        return !!row && $scope.broadcast.watching !== null
          && String($scope.broadcast.watching) === String(row.id);
      };
      // The board does not outlive the spell that showed it: a finisher is a
      // spectator for a few seconds by accident, and a remembered preference threw
      // admins into the stream graphic at the flag. Cleared when the spell ENDS;
      // kept within one (a pause tears this directive down).
      $scope.$watch(function () { return $scope.spectatorView(); },
        function (out, wasOut) {
          if (!wasOut || out || !$scope.broadcast.on) { return; }
          $scope.broadcast.on = false;
          savePref('broadcast', false);
          // broadcastMode() has just changed without anybody pressing anything,
          // and the editor's world drawing is gated on it in Lua -- which only
          // hears about it when something says so.
          pushEditorOpen();
        });

      $scope.$on('RaceManagerWatch', function (event, data) {
        $scope.$evalAsync(function () {
          $scope.broadcast.watching = (data && data.ok) ? data.pid : null;
        });
      });
