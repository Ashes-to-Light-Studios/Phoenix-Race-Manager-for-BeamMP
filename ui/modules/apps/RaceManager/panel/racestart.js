      // Module 6: the heat program.
      $scope.applyHeats = function () {
        bngApi.engineLua('raceManager.setHeats('
          + (parseInt($scope.settingsUi.heats, 10) || 0) + ', '
          + (parseInt($scope.settingsUi.transfer, 10) || 0) + ', '
          + (parseInt($scope.settingsUi.heatLaps, 10) || 0) + ')');
      };
      $scope.drawHeats = function () {
        bngApi.engineLua('raceManager.drawHeats()');
      };
      // What the NEXT draw is seeded on. Changing it does not redraw: the draw
      // is its own button, and a seed change with no draw behind it has changed
      // nothing about tonight.
      $scope.setHeatDraw = function (mode) {
        bngApi.engineLua("raceManager.setHeatDraw('" + mode + "')");
      };
      $scope.setHeatCurrent = function (heat) {
        bngApi.engineLua('raceManager.setHeatCurrent(' + (parseInt(heat, 10) || 0) + ')');
      };
      // The heats to offer in the picker, as a real array: ng-repeat cannot
      // count, and building it here keeps the template free of arithmetic.
      $scope.heatList = function () {
        var out = [];
        for (var i = 1; i <= $scope.heatCount; i++) { out.push(i); }
        return out;
      };
      // What the next session IS, said in words. "Heat 2 of 3" and "Feature"
      // are the two things an admin needs to be sure of before pressing
      // Generate Grid, and the difference is who ends up on the track.
      $scope.heatLabel = function () {
        if (!$scope.heatCount) { return 'No heat program'; }
        var laps = $scope.heatLaps > 0
          ? (' \u00b7 ' + $scope.heatLaps + ' laps') : '';
        if (!$scope.heatCurrent) {
          return 'Feature - the whole field \u00b7 ' + $scope.totalLaps + ' laps';
        }
        return 'Heat ' + $scope.heatCurrent + ' of ' + $scope.heatCount + laps;
      };
      // A driver's own line: which heat they are in and whether they got out of
      // it. Nothing at all when no program is running.
      $scope.myHeatLabel = function (row) {
        if (!$scope.heatCount || !row || !row.heat) { return ''; }
        var s = 'H' + row.heat;
        if (row.heatPos) { s += ' P' + row.heatPos; }
        if (row.transferred === true) { s += ' \u2713'; }
        return s;
      };

      // Module 5: arm/disarm the pace lap for the next race.
      $scope.togglePaceLap = function () {
        bngApi.engineLua('raceManager.setPaceLap(' + (!$scope.paceLap) + ')');
      };

      // Module 2: arm/disarm the joker lap requirement.
      $scope.toggleJoker = function () {
        bngApi.engineLua('raceManager.setJokerEnabled(' + (!$scope.jokerEnabled) + ')');
      };
      // What a second joker run costs. A blank box is mid-edit: nothing is sent.
      $scope.setJokerExtra = function (mode) {
        var s = parseFloat($scope.settingsUi.jokerExtraSecs);
        if (isNaN(s)) { s = $scope.jokerExtra.seconds; }
        if (mode !== 'time' && mode !== 'dsq') { mode = $scope.jokerExtra.mode; }
        bngApi.engineLua('raceManager.setJokerExtra(' + luaStr(mode) + ', ' + s + ')');
      };
      $scope.applyJokerExtra = function () {
        if (isNaN(parseFloat($scope.settingsUi.jokerExtraSecs))) { return; }
        $scope.setJokerExtra();
      };
      $scope.toggleJokerLap1 = function () {
        bngApi.engineLua('raceManager.setJokerLap1(' + (!$scope.jokerLap1) + ')');
      };

      // The free start, and what a jump start costs.
      $scope.toggleFreeStart = function () {
        bngApi.engineLua('raceManager.setFreeStart(' + (!$scope.freeStart) + ')');
      };
      $scope.setJumpStart = function (mode) {
        var s = parseFloat($scope.settingsUi.jumpSecs);
        if (isNaN(s)) { s = $scope.jumpStart.seconds; }
        if (mode !== 'time' && mode !== 'joker') { mode = $scope.jumpStart.mode; }
        bngApi.engineLua('raceManager.setJumpStart(' + luaStr(mode) + ', ' + s + ')');
      };
      $scope.applyJumpStart = function () {
        if (isNaN(parseFloat($scope.settingsUi.jumpSecs))) { return; }
        $scope.setJumpStart();
      };

      // The reset penalty. One call carries what changed; nil leaves the rest.
      function sendResetPenalty(fields) {
        var f = fields || {}, ui = $scope.settingsUi;
        function arg(v) { return v === undefined || v === null ? 'nil' : v; }
        var secs = parseFloat(ui.resetPenSecs), laps = parseInt(ui.resetPenLaps, 10),
            before = parseInt(ui.resetTailBefore, 10);
        bngApi.engineLua('raceManager.setResetPenalty('
          + arg(f.enabled) + ', '
          + (isNaN(secs) ? 'nil' : secs) + ', '
          + (f.serve ? luaStr(f.serve) : 'nil') + ', '
          + (isNaN(laps) ? 'nil' : laps) + ', '
          + arg(f.tail) + ', '
          + (isNaN(before) ? 'nil' : before) + ')');
      }
      $scope.toggleResetPenalty = function () {
        sendResetPenalty({ enabled: !$scope.resetRule.enabled });
      };
      $scope.setResetServe = function (v) {
        if (v !== 'required' && v !== 'optional' && v !== 'off') { return; }
        sendResetPenalty({ serve: v });
      };
      $scope.toggleResetTail = function () {
        sendResetPenalty({ tail: !$scope.resetRule.tail });
      };
      $scope.applyResetPenalty = function () {
        var ui = $scope.settingsUi;
        if (isNaN(parseFloat(ui.resetPenSecs)) || isNaN(parseInt(ui.resetPenLaps, 10))
            || isNaN(parseInt(ui.resetTailBefore, 10))) { return; }
        sendResetPenalty();
      };
      // Required with nowhere to stop runs as Optional, as the cut rule does.
      $scope.resetPitNoStalls = function () {
        var r = $scope.resetRule;
        return r.enabled && r.serve === 'required' && r.seconds > 0 && r.mode !== 'required';
      };
      $scope.resetPenaltyLabel = function () {
        var r = $scope.resetRule;
        if (!r.enabled) { return 'A reset costs nothing but the time it takes'; }
        var p = [];
        if (!(r.seconds > 0)) { p.push('No time'); }
        else {
          var t = '+' + r.seconds + 's';
          if (r.mode === 'required') { t += ', served in the pits within ' + plural(r.laps, 'lap') + ' or DSQ'; }
          else if (r.mode === 'optional') { t += ', can be served in the pits'; }
          else { t += ' on the race time'; }
          p.push(t);
        }
        if (r.tail) {
          p.push('under caution the tail of their lap'
            + (r.before > 0 ? ' (resets ' + r.before + 's before the call too)' : ''));
        }
        return p.join('; ');
      };
