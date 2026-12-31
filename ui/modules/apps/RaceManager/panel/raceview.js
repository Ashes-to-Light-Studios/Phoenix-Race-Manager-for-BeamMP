      // ------------------------------------------------------------------
      // The race view: an admin who is racing gets the driver's HUD, and one row
      // with the few buttons race control needs from the car (raceview.html)
      // ------------------------------------------------------------------
      // full: the whole panel asked for, until the session ends. seen: the incidents
      // this admin has had on screen. Neither is remembered.
      $scope.wheelUi = { full: false, end: false, seen: 0 };
      // At the wheel, from the countdown on: the grid and form-up need the start
      // buttons. Home, out or watching is not, and the panel is back by itself.
      $scope.atTheWheel = function () {
        if ($scope.spectatorView()) { return false; }
        if ($scope.sessionUnderWay()) {
          return ['gridded', 'racing', 'qualifying'].indexOf($scope.myStatus) !== -1;
        }
        return ($scope.derby.phase === 'countdown' || $scope.derby.phase === 'running')
          && $scope.derby.players.some(function (p) { return p.id === $scope.myPid && p.status === 'alive'; });
      };
      // An open panel with Keep open on stays, as that switch says. menu.open, never
      // menuShowing(): that one asks minimalMode(), which asks this.
      $scope.raceView = function () {
        return $scope.isAdmin && !$scope.wheelUi.full && !($scope.menu.open && !$scope.autoSlim)
          && $scope.atTheWheel();
      };
      $scope.raceViewOff = function () {
        return $scope.isAdmin && $scope.atTheWheel() && !$scope.raceView();
      };
      $scope.raceViewSet = function (on) {
        $scope.wheelUi.full = !on;
        $scope.wheelUi.end = false;
        $scope.wheelUi.seen = $scope.incidents.incidents;
        if (on && $scope.menu.open) { $scope.menuClose(); }
      };
      // End asks first: the row is small, and the car is moving.
      $scope.raceViewEnd = function () {
        $scope.wheelUi.end = false;
        if ($scope.sessionUnderWay()) { $scope.endRace(); } else { $scope.derbyEnd(); }
      };

      // What came in while the lists were off screen: "2 incidents, 1 report".
      // A count that fell is a new race's.
      function raceNewsSeen() {
        var n = $scope.incidents.incidents;
        if (!$scope.raceView()) { $scope.wheelUi.seen = n; } else if (n < $scope.wheelUi.seen) { $scope.wheelUi.seen = 0; }
      }
      $scope.raceNews = function () {
        var fresh = $scope.incidents.on ? Math.max(0, $scope.incidents.incidents - $scope.wheelUi.seen) : 0;
        var open = $scope.rev ? $scope.rev.list.filter(function (e) { return e.state === 'open'; }).length : 0;
        return [[fresh, 'incident'], [open, 'report']].filter(function (n) { return n[0] > 0; })
          .map(function (n) { return n[0] + ' ' + n[1] + (n[0] === 1 ? '' : 's'); }).join(', ');
      };

      // The lobby page, from the menu bar or the driver bar (lobby.lua).
      $scope.openLobby = function () { bngApi.engineLua('raceManager.lobbyToggle()'); };

