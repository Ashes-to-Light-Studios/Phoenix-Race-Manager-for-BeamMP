      // ------------------------------------------------------------------
      // UI -> LUA commands (admin authentication)
      // ------------------------------------------------------------------
      // Splice strings into engineLua only through this, typed or sent by the
      // server: a saved name is somebody else's text, and a quote in it runs as
      // Lua on this PC. CR or LF ends a Lua string, so both become spaces.
      function luaStr(s) {
        return "'" + String(s).replace(/\\/g, '\\\\').replace(/'/g, "\\'").replace(/[\r\n]/g, ' ') + "'";
      }

      $scope.login = function () {
        $scope.authError = false;
        var p = $scope.authUi.password || '';
        bngApi.engineLua('extensions.load("raceManager"); raceManager.login(' + luaStr(p) + ')');
      };

      // Dismiss the login prompt and just watch (spectator). Available whether or
      // not an admin is present, so nobody is ever stuck on the login screen.
      $scope.spectate = function () {
        $scope.showLogin = false;
        $scope.loginPinned = false;
        $scope.authError = false;
        $scope.authUi.password = '';
      };

      // Bring the login prompt back at any time (header "Login" button). Pinned
      // so a subsequent state broadcast won't auto-hide it again.
      $scope.openLogin = function () {
        $scope.showLogin = true;
        $scope.loginPinned = true;
        $scope.authError = false;
      };

      // Admin logs out -> back to spectator + login prompt, and drop server auth.
      $scope.logout = function () {
        $scope.isAdmin = false;
        $scope.adminRole = null;
        $scope.showLogin = true;
        $scope.loginPinned = true;
        // The admin tab is left where it was: every panel is behind ng-if
        // isAdmin anyway, and a logout shouldn't discard the remembered tab.
        pushEditorOpen();   // no admin, no editor: drop the start-slot markers
        bngApi.engineLua('raceManager.logout()');
      };

      $scope.changePassword = function () {
        var p = ($scope.authUi.newPassword || '').trim();
        if (!p) { return; }
        bngApi.engineLua('raceManager.changePassword(' + luaStr(p) + ", 'admin')");
        $scope.authUi.newPassword = '';
      };

      // The race director's password: empty is a REAL setting (it turns the tier
      // off), unlike the admin password, which would lock the owner out. Off
      // asks first: it logs out every moderator, and can delete the listed names.
      $scope.changeModPassword = function () {
        var p = ($scope.authUi.newModPassword || '').trim();
        if (!p) { $scope.authUi.modOffConfirm = true; return; }
        bngApi.engineLua('raceManager.changePassword(' + luaStr(p) + ", 'moderator')");
        $scope.authUi.newModPassword = '';
      };
      $scope.modOff = function (dropListed) {
        $scope.authUi.modOffConfirm = false;
        bngApi.engineLua("raceManager.changePassword('', 'moderator', " + (dropListed === true) + ')');
        $scope.authUi.newModPassword = '';
      };
      // config.json's admins and moderators. The server owns the rules and
      // answers on the alias result line; the lists come back on RM_Update.
      $scope.accountAdd = function (list) {
        var name = ($scope.authUi.accountName || '').trim();
        if (!name) { return; }
        bngApi.engineLua('raceManager.setAccount(' + luaStr(name) + ', ' + luaStr(list) + ')');
        $scope.authUi.accountName = '';
      };
      $scope.accountRemove = function (list, name) {
        bngApi.engineLua('raceManager.setAccount(' + luaStr(name) + ', ' + luaStr(list) + ', true)');
      };

      // ------------------------------------------------------------------
      // UI -> LUA commands (session controls)
      // ------------------------------------------------------------------
      $scope.startQualifying = function () {
        bngApi.engineLua('extensions.load("raceManager"); raceManager.startQualifying()');
      };
      $scope.generateGrid = function () {
        bngApi.engineLua('raceManager.generateGrid()');
      };
      // Starting with drivers still not ready asks first: they sit the session
      // out, and they are usually a friend who is about to be.
      $scope.startCountdown = function () {
        if (readyNeedsConfirm()) { $scope.readyUi.confirm = 'countdown'; return; }
        bngApi.engineLua('raceManager.startCountdown()');
      };
      // Start the race behind the pace car. The ALTERNATIVE to the countdown,
      // not a step before it -- see paceStart() for which of the two the panel
      // puts on screen.
      $scope.startRace = function () {
        if (readyNeedsConfirm()) { $scope.readyUi.confirm = 'race'; return; }
        bngApi.engineLua('raceManager.startRace()');
      };

      // ------------------------------------------------------------------
      // Ready check
      // ------------------------------------------------------------------
      // Forming the grid calls drivers ('called'); Ready puts each on their slot
      // ('gridded').
      $scope.readyUi = { confirm: null };
      $scope.readyCount = function () {
        var ready = 0, total = 0;
        for (var i = 0; i < $scope.drivers.length; i++) {
          var st = $scope.drivers[i].status;
          if (st === 'gridded') { ready++; total++; } else if (st === 'called') { total++; }
        }
        return { ready: ready, total: total };
      };
      $scope.readyShown = function () {
        return $scope.phase === 'grid' && $scope.readyCheck && $scope.readyCount().total > 0;
      };
      // Nobody ready: the server refuses the start, so the button says so.
      $scope.readyNobody = function () {
        return $scope.readyShown() && $scope.readyCount().ready === 0;
      };
      function readyNeedsConfirm() {
        if (!$scope.readyShown()) { return false; }
        var c = $scope.readyCount();
        return c.ready > 0 && c.ready < c.total;
      }
      // Who is still not ready, for the "start without them?" question in
      // whichever mode is asking it.
      $scope.notReadyNames = function (mode) {
        var names = [], i;
        if (mode === 'derby') {
          var ps = $scope.derby.players || [];
          for (i = 0; i < ps.length; i++) {
            if (ps[i].ready === false) { names.push($scope.driverName(ps[i])); }
          }
        } else if (mode === 'drag') {
          var lanes = dragLanes();
          for (i = 0; i < lanes.length; i++) {
            if (lanes[i].ready === false) { names.push(lanes[i].name); }
          }
        } else {
          for (i = 0; i < $scope.drivers.length; i++) {
            if ($scope.drivers[i].status === 'called') { names.push($scope.driverName($scope.drivers[i])); }
          }
        }
        return names.join(', ');
      };
      $scope.readyConfirmStart = function () {
        var which = $scope.readyUi.confirm;
        $scope.readyUi.confirm = null;
        if (which === 'derby') { bngApi.engineLua('raceManager.derbyStart()'); return; }
        if (which === 'drag') { bngApi.engineLua('raceManager.dragRun()'); return; }
        bngApi.engineLua(which === 'race' ? 'raceManager.startRace()' : 'raceManager.startCountdown()');
      };

      // The same call for a derby form-up and a drag pass. A derby row is
      // called while `ready === false`; a drag lane likewise, and a lane with
      // no driver in it carries no ready flag at all.
      $scope.derbyReadyCount = function () {
        var ps = $scope.derby.players || [], ready = 0, total = 0;
        for (var i = 0; i < ps.length; i++) {
          total++;
          if (ps[i].ready !== false) { ready++; }
        }
        return { ready: ready, total: total };
      };
      $scope.derbyReadyShown = function () {
        return $scope.readyCheck && $scope.derby.phase === 'forming'
          && $scope.derbyReadyCount().total > 0;
      };
      $scope.derbyReadyNobody = function () {
        return $scope.derbyReadyShown() && $scope.derbyReadyCount().ready === 0;
      };
      function dragLanes() {
        var c = $scope.drag && $scope.drag.current;
        return c ? toArray(c.lanes) : [];
      }
      $scope.dragReadyCount = function () {
        var lanes = dragLanes(), ready = 0, total = 0;
        for (var i = 0; i < lanes.length; i++) {
          if (lanes[i].id == null || lanes[i].ready == null) { continue; }
          total++;
          if (lanes[i].ready !== false) { ready++; }
        }
        return { ready: ready, total: total };
      };
      $scope.dragReadyShown = function () {
        return $scope.readyCheck && $scope.drag.phase === 'staging'
          && $scope.dragReadyCount().total > 0;
      };
      $scope.dragReadyNobody = function () {
        return $scope.dragReadyShown() && $scope.dragReadyCount().ready === 0;
      };
      $scope.derbyReadyDriver = function (p) {
        if (p) { bngApi.engineLua('raceManager.derbyReadyDriver(' + p.id + ')'); }
      };
      $scope.derbyReadyAll = function () { bngApi.engineLua('raceManager.derbyReadyAll()'); };
      $scope.dragReadyDriver = function (ln) {
        if (ln && ln.id != null) { bngApi.engineLua('raceManager.dragReadyDriver(' + ln.id + ')'); }
      };
      $scope.dragReadyAll = function () { bngApi.engineLua('raceManager.dragReadyAll()'); };

      // What is waiting on this driver: race grid, derby form-up or drag pass, one
      // banner. Used as !!readyPrompt() (a fresh object never settles a watch).
      $scope.readyPrompt = function () {
        // Called with the ready check off is an admin's Add: still a Ready to press.
        var called = $scope.phase === 'grid' && $scope.myStatus === 'called';
        if (!$scope.readyCheck && !called) { return null; }
        if ($scope.phase === 'grid'
            && ($scope.myStatus === 'called' || $scope.myStatus === 'gridded')) {
          return { mode: 'race', ready: $scope.myStatus === 'gridded',
                   label: $scope.sessionKind === 'quali' ? 'Qualifying grid forming' : 'Grid forming',
                   where: $scope.myGridPos ? 'slot P' + $scope.myGridPos : 'your slot' };
        }
        if ($scope.derby.phase === 'forming') {
          var ps = $scope.derby.players || [];
          for (var i = 0; i < ps.length; i++) {
            if (ps[i].you && ps[i].ready != null) {
              return { mode: 'derby', ready: ps[i].ready !== false, label: 'Derby forming up',
                       where: ps[i].slot ? 'slot ' + ps[i].slot : 'your place' };
            }
          }
        }
        if ($scope.drag.phase === 'staging') {
          var lanes = dragLanes();
          for (var j = 0; j < lanes.length; j++) {
            if (lanes[j].you && lanes[j].ready != null) {
              return { mode: 'drag', ready: lanes[j].ready !== false, label: 'Your drag pass is up',
                       where: 'lane ' + lanes[j].lane };
            }
          }
        }
        return null;
      };
      $scope.readyPress = function (on) {
        var p = $scope.readyPrompt();
        if (!p) { return; }
        on = on !== false;
        if (p.mode === 'derby') { bngApi.engineLua('raceManager.derbyReady(' + on + ')'); return; }
        if (p.mode === 'drag') { bngApi.engineLua('raceManager.dragReady(' + on + ')'); return; }
        $scope.setReady(on);
      };
      $scope.readyCancelStart = function () { $scope.readyUi.confirm = null; };
      $scope.setReady = function (on) {
        bngApi.engineLua('raceManager.setReady(' + (on !== false) + ')');
      };
      $scope.readyDriver = function (row) {
        if (row) { bngApi.engineLua('raceManager.readyDriver(' + row.id + ')'); }
      };
      // JOIN: the grid formed without this driver (no car then) and they are in
      // one now. Nothing else puts them in: not spawning, not waiting.
      $scope.joinPress = function () {
        bngApi.engineLua('raceManager.joinField()');
      };
      // Admin: put a left-off driver with a car on the back of the grid.
      $scope.placeDriver = function (row) {
        if (row) { bngApi.engineLua('raceManager.placeDriver(' + row.id + ')'); }
      };
      // Admin: in the field with or without a car, until they leave (Add), or not.
      $scope.addDriver = function (row, on) {
        if (row) { bngApi.engineLua('raceManager.addDriver(' + row.id + ',' + (on !== false) + ')'); }
      };
      $scope.readyAll = function () {
        bngApi.engineLua('raceManager.readyAll()');
      };
      $scope.setReadyCheck = function (on) {
        bngApi.engineLua('raceManager.setReadyCheck(' + (!!on) + ')');
      };
      // Does this grid start behind the pace car? Never in qualifying.
      $scope.paceStart = function () {
        return $scope.paceLap && !$scope.pointToPoint
          && $scope.sessionKind !== 'quali';
      };
      // Advisory; shown once a session runs, and held on the grid (which IS a red
      // flag).
      $scope.flagShowing = function () {
        return $scope.phase === 'racing' || $scope.phase === 'qualifying'
          || $scope.phase === 'grid';
      };
      $scope.flagTitle = function () {
        if ($scope.driverFlag === 'checkered') {
          return 'Checkered flag: your race is over. Your car is a ghost, so you can '
            + 'drive anywhere and nobody still racing can touch you.';
        }
        if ($scope.driverFlag === 'red') { return 'Red flag: stop where you are and wait'; }
        if ($scope.driverFlag === 'yellow') {
          // Three kinds of yellow, and only one of them is raced back to.
          if ($scope.cautionPending) { return 'Yellow flag: caution, race back to the line'; }
          if ($scope.caution) { return 'Yellow flag: caution, positions frozen. Hold your place.'; }
          return 'Yellow flag: hazard on track, take care';
        }
        if ($scope.driverFlag === 'black') {
          return 'Black flag: stop in a pit stall to serve it, or you are disqualified';
        }
        if ($scope.driverFlag === 'white') { return 'White flag: last lap'; }
        if ($scope.driverFlag === 'blue') {
          return 'Blue flag: a car a lap up is close behind you. Hold your line '
            + 'and let them past.';
        }
        return 'Green flag: racing';
      };

      // How many drivers are still out there, for the driver who has finished and
      // is waiting on them. Counted off the same driver table the leaderboard
      // renders, so it cannot disagree with the rows above it.
      $scope.stillRacing = function () {
        var n = 0;
        for (var i = 0; i < $scope.drivers.length; i++) {
          var st = $scope.drivers[i].status;
          if (st === 'racing' || st === 'qualifying') { n++; }
        }
        return n;
      };

      // Retiring cannot be undone, so it asks. Through an object: both buttons sit
      // in ng-if child scopes.
      $scope.retireUi = { confirm: false };
      $scope.retire = function () {
        bngApi.engineLua('raceManager.retire()');
      };
      // Only a driver still circulating can retire; the server ignores anyone
      // else. Retired, finished, taken off track or still on the grid: no button.
      $scope.canRetire = function () {
        if (!$scope.sessionUnderWay() || $scope.spectating || $scope.carTaken) { return false; }
        // An older bridge sends no status of our own: the session decides.
        if (!$scope.myStatus) { return true; }
        return $scope.myStatus === 'racing' || $scope.myStatus === 'qualifying';
      };

      $scope.setSpectating = function (on) {
        bngApi.engineLua('raceManager.setSpectating(' + (on ? 'true' : 'false') + ')');
      };

      $scope.setFlag = function (f) {
        var want = (f === 'yellow' || f === 'red') ? f : 'green';
        bngApi.engineLua('raceManager.setFlag("' + want + '")');
      };

      $scope.endRace = function () {
        bngApi.engineLua('raceManager.endRace()');
      };
      $scope.resetLeaderboard = function () {
        bngApi.engineLua('raceManager.resetLeaderboard()');
      };
      // Restart from grid, two presses: it stops a live race. Through an object
      // for the ng-if child scopes.
      $scope.regridUi = { confirm: false };
      $scope.restartFromGrid = function () {
        $scope.regridUi.confirm = false;
        bngApi.engineLua('raceManager.restartFromGrid()');
      };
      $scope.canRestartFromGrid = function () {
        return $scope.sessionKind !== 'quali'
          && ($scope.phase === 'racing' || $scope.phase === 'countdown');
      };
      // Clear Results Cache, two presses: no undo, and a results file is a
      // league's only record of a night.
      $scope.resultsUi = { confirmClear: false, confirmLocal: false };
      $scope.askClearResults    = function () { $scope.resultsUi.confirmClear = true; };
      $scope.cancelClearResults = function () { $scope.resultsUi.confirmClear = false; };
      $scope.clearResults = function () {
        $scope.resultsUi.confirmClear = false;
        bngApi.engineLua('raceManager.clearResults()');
      };
      // The same for this PC only, open to a moderator (the server's copy is the
      // record). Its own confirm flag, or one press would arm both rows.
      $scope.askClearLocal    = function () { $scope.resultsUi.confirmLocal = true; };
      $scope.cancelClearLocal = function () { $scope.resultsUi.confirmLocal = false; };
      $scope.clearLocalResults = function () {
        $scope.resultsUi.confirmLocal = false;
        bngApi.engineLua('raceManager.clearLocalResults()');
      };
      // Save results: where a closing session's results go, { server, admins },
      // both off as shipped, and { laps }: does a race's list every lap (on). It
      // rides this admin's own RaceManagerUpdate; an
      // older server never sends it, and there the row stays hidden. Changing
      // it is the admin tier's, as Clear Results Cache is.
      $scope.resultsSave = null;
      $scope.toggleResultsSave = function (which) {
        if (!$scope.resultsSave || !$scope.isFullAdmin()) { return; }
        bngApi.engineLua('raceManager.setResultsSave(' + luaStr(which) + ', '
          + (!$scope.resultsSave[which]) + ')');
      };
      // Online features: does the server go online by itself (update checks,
      // Update and restart, Discord posts). { on }. Off as shipped. Turning it
      // ON asks first: on some game hosts going online cut the server off
      // BeamMP's own login. Turning it off needs no question. The admin tier's,
      // as installing an update is; an older server never sends it, and there
      // the row stays hidden.
      $scope.onlineFeatures = null;
      $scope.onlineUi = { confirm: false };
      $scope.onlineAsk = function () {
        if ($scope.isFullAdmin()) { $scope.onlineUi.confirm = true; }
      };
      $scope.onlineAskCancel = function () { $scope.onlineUi.confirm = false; };
      $scope.setOnlineFeatures = function (on) {
        $scope.onlineUi.confirm = false;
        if (!$scope.onlineFeatures || !$scope.isFullAdmin()) { return; }
        bngApi.engineLua('raceManager.setOnlineFeatures(' + (on === true) + ')');
      };
      $scope.onlineFeaturesText = function () {
        var o = $scope.onlineFeatures;
        if (!o) { return ''; }
        return o.on
          ? 'On: update checks, Update and restart and Discord posts can reach the internet.'
          : 'Off: the server never goes online by itself.';
      };
      $scope.resultsSaveText = function () {
        var s = $scope.resultsSave;
        if (!s) { return ''; }
        if (s.server && s.admins) {
          return 'Each results file is kept on the server and sent to every admin logged in.';
        }
        if (s.server) { return 'Each results file is kept on the server.'; }
        if (s.admins) { return 'Each results file is sent to every admin logged in, saved on their own PC.'; }
        return 'Off: results are not kept anywhere' + ($scope.prmDiscord ? ' unless Discord posts them.' : '.');
      };
