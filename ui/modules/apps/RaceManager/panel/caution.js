      // Race control: neutralise the race, and go racing again.
      $scope.callCaution = function () {
        bngApi.engineLua('raceManager.caution()');
      };
      $scope.callRestart = function () {
        bngApi.engineLua('raceManager.restart()');
      };
      // Wave a called restart off. Only the call goes: the race stays under
      // caution and the board stays frozen.
      $scope.cancelRestart = function () {
        bngApi.engineLua('raceManager.cancelRestart()');
      };
      // The caution rule, for the next caution called (refused while one is out).
      $scope.setCautionMode = function (mode) {
        if (mode !== 'line' && mode !== 'call') { return; }
        bngApi.engineLua('raceManager.setCautionMode(' + luaStr(mode) + ')');
      };
      // What the Caution button and the frozen badge say, by the rule.
      $scope.cautionButtonTitle = function () {
        return $scope.cautionMode === 'call'
          ? 'Full-course yellow. Positions freeze where the field is right now; a pass under it does not count.'
          : 'Full-course yellow. The field races back to the line and positions lock as each driver completes the lap the leader is on.';
      };
      $scope.cautionFrozenTitle = function () {
        return $scope.cautionMode === 'call'
          ? 'Full-course caution: hold position, no overtaking. Places are frozen where the field was when it was called.'
          : 'Full-course caution: hold position, no overtaking. Places are locked in the order the field came back to the line.';
      };
      // THE CAUTION SPEED. The box is in this admin's units; units unknown, the
      // unit it was set in. Whole numbers, converted from the unit it was set in.
      var cautionSpeedShown = null, cautionGapShown = null;
      function speedIn(v, from, to) {
        if (from === to) { return v; }
        return Math.round(from === 'mph' ? v * 1.609344 : v / 1.609344);
      }
      $scope.cautionSpeedUnit = function () {
        return $scope.myUnits || $scope.cautionSpeed.unit;
      };
      // Applied as typed. Blank or out of range is mid-edit.
      $scope.applyCautionSpeed = function () {
        var v = Number($scope.settingsUi.cautionSpeed);
        if ($scope.settingsUi.cautionSpeed === null || $scope.settingsUi.cautionSpeed === undefined
            || !isFinite(v)) { return; }
        v = Math.round(v);
        if (v < 10 || v > 200) { return; }
        cautionSpeedShown = v;
        bngApi.engineLua('raceManager.setCautionSpeed(' + v + ', ' + luaStr($scope.cautionSpeedUnit()) + ')');
      };
      // No finish under caution: caution laps in the last N do not count.
      // Applied as typed; blank or out of range is mid-edit.
      $scope.applyCautionLastLaps = function () {
        var v = Number($scope.settingsUi.cautionLastLaps);
        if ($scope.settingsUi.cautionLastLaps === null || $scope.settingsUi.cautionLastLaps === undefined
            || !isFinite(v)) { return; }
        v = Math.round(v);
        if (v < 0 || v > 50) { return; }
        bngApi.engineLua('raceManager.setCautionLastLaps(' + v + ')');
      };
      // Green-white-checkered: restarts allowed, 0 off. Applied as typed.
      $scope.applyGwcAttempts = function () {
        var v = Number($scope.settingsUi.gwcAttempts);
        if ($scope.settingsUi.gwcAttempts === null || $scope.settingsUi.gwcAttempts === undefined
            || !isFinite(v)) { return; }
        v = Math.round(v);
        if (v < 0 || v > 10) { return; }
        bngApi.engineLua('raceManager.setGwcAttempts(' + v + ')');
      };
      // Race control's +1 / -1 lap: a lap race running, the flag not out.
      $scope.canAdjustLaps = function () {
        return $scope.isAdmin && $scope.phase === 'racing' && $scope.sessionKind !== 'quali'
          && $scope.raceMode !== 'timed' && !$scope.pointToPoint && !$scope.flagOut;
      };
      $scope.adjustLaps = function (n) {
        bngApi.engineLua('raceManager.adjustLaps(' + (n > 0 ? 1 : -1) + ')');
      };
      $scope.toggleCautionSpeedWarn = function () {
        bngApi.engineLua('raceManager.setCautionSpeedWarn(' + (!$scope.cautionSpeed.warn) + ')');
      };
      $scope.toggleCautionSpeedLimiter = function () {
        bngApi.engineLua('raceManager.setCautionSpeedLimiter(' + (!$scope.cautionSpeed.limiter) + ')');
      };
      // Unused: setCautionHold replaced it. Kept, the engine call still works.
      $scope.toggleCautionSpeedLeader = function () {
        bngApi.engineLua('raceManager.setCautionSpeedLeader(' + (!$scope.cautionSpeed.leader) + ')');
      };
      // Who a caution holds: 'field', 'pack' (the safety car) or 'leader'.
      $scope.cautionHold = function () {
        var c = $scope.cautionSpeed;
        return !c.leader ? 'field' : (c.only ? 'leader' : 'pack');
      };
      $scope.setCautionHold = function (mode) {
        if (mode !== 'field' && mode !== 'pack' && mode !== 'leader') { return; }
        bngApi.engineLua('raceManager.setCautionHold(' + luaStr(mode) + ')');
      };
      $scope.applyCautionCatchGap = function () {
        var v = Number($scope.settingsUi.cautionCatchGap);
        if ($scope.settingsUi.cautionCatchGap === null || $scope.settingsUi.cautionCatchGap === undefined
            || !isFinite(v)) { return; }
        v = Math.round(v);
        if (v < 10 || v > 200) { return; }
        cautionGapShown = v;
        bngApi.engineLua('raceManager.setCautionCatchGap(' + v + ')');
      };
      // THE PIT LANE SPEED, the same way as the caution speed: this admin's
      // units, applied as typed, blank or out of range mid-edit.
      var pitSpeedShown = null, pitRadiusShown = null;
      $scope.pitSpeedUnit = function () {
        return $scope.myUnits || $scope.pitSpeed.unit;
      };
      $scope.applyPitSpeed = function () {
        var v = Number($scope.settingsUi.pitSpeed);
        if ($scope.settingsUi.pitSpeed === null || $scope.settingsUi.pitSpeed === undefined
            || !isFinite(v)) { return; }
        v = Math.round(v);
        if (v < 10 || v > 200) { return; }
        pitSpeedShown = v;
        bngApi.engineLua('raceManager.setPitSpeed(' + v + ', ' + luaStr($scope.pitSpeedUnit()) + ')');
      };
      $scope.applyPitLaneRadius = function () {
        var v = Number($scope.settingsUi.pitLaneRadius);
        if ($scope.settingsUi.pitLaneRadius === null || $scope.settingsUi.pitLaneRadius === undefined
            || !isFinite(v)) { return; }
        v = Math.round(v);
        if (v < 5 || v > 100) { return; }
        pitRadiusShown = v;
        bngApi.engineLua('raceManager.setPitLaneRadius(' + v + ')');
      };
      $scope.togglePitSpeedLimiter = function () {
        bngApi.engineLua('raceManager.setPitSpeedLimiter(' + (!$scope.pitSpeed.limiter) + ')');
      };
      // The free pass rule, for the next caution called.
      $scope.toggleLuckyDog = function () {
        bngApi.engineLua('raceManager.setLuckyDog(' + (!$scope.luckyDog) + ')');
      };
      // Blue flags for the whole field, on or off, any time.
      $scope.toggleBlueFlags = function () {
        bngApi.engineLua('raceManager.setBlueFlags(' + (!$scope.blueFlags) + ')');
      };
      // Laps back: every lapped car, every caution. Covers the free pass.
      $scope.toggleLapsBack = function () {
        bngApi.engineLua('raceManager.setLapsBack(' + (!$scope.lapsBack) + ')');
      };
      // Only while a race runs (nothing to neutralise before the lights, no order
      // in qualifying).
      $scope.cautionAvailable = function () {
        return $scope.phase === 'racing' && $scope.sessionKind !== 'quali'
          && !$scope.pacing;
      };
      // GREEN NOW: the pace lap's manual green, and the early restart under a
      // caution (the server's green on a neutralised race is the restart). Not
      // under a red, whose own button lifts it first.
      $scope.greenNowShown = function () {
        if ($scope.flag === 'red' || $scope.phase !== 'racing') { return false; }
        if ($scope.pacing) { return true; }
        return $scope.cautionAvailable() && !!($scope.caution || $scope.cautionPending);
      };
      $scope.greenNowTitle = function () {
        if ($scope.pacing) {
          return 'End the formation lap now and go racing. Use it when the field will never bring its leader back to the line.';
        }
        if ($scope.cautionPending) {
          return 'Withdraw the caution now: the field is still racing back to the line, so nothing is frozen yet.';
        }
        return 'Go green now, without waiting for the leader to reach the line. The board goes back to the road at once, as at any restart.';
      };
