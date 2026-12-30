      // ------------------------------------------------------------------
      // UI -> LUA commands (race settings)
      // ------------------------------------------------------------------
      // Session settings apply themselves (debounced 500 ms, or on blur): a
      // forgotten Set button raced the wrong distance. An empty box is NEVER
      // sent: it is a field mid-edit.
      //
      // Reset allowance: -1 unlimited, 0 none. Blank is still typing.
      $scope.applyMaxResets = function () {
        var n = parseInt($scope.settingsUi.resets, 10);
        if (isNaN(n)) { return; }
        if (n < 0) { n = -1; }
        bngApi.engineLua('raceManager.setMaxResets(' + n + ')');
      };

      // CHECKPOINT SKIPS: every rule goes in one call. From a box (debounced),
      // a blank one is mid-edit and nothing is sent; from a button, a blank box
      // keeps the server's value.
      function cpSkipNum(box, isInt) {
        var n = isInt ? parseInt(box, 10) : parseFloat(box);
        return isNaN(n) ? null : n;
      }
      function sendCpSkip(enabled, type, fromButton, pitServe, liftUnserved) {
        var w = cpSkipNum($scope.settingsUi.cpSkipWarnings, true);
        var s = cpSkipNum($scope.settingsUi.cpSkipPenaltySec, false);
        var l = cpSkipNum($scope.settingsUi.cpSkipLiftSec, false);
        var win = cpSkipNum($scope.settingsUi.cpSkipLiftWindow, true);
        var pl = cpSkipNum($scope.settingsUi.cpSkipPitLaps, true);
        if (!fromButton && (w === null || s === null || l === null || win === null || pl === null)) { return; }
        if (w === null) { w = $scope.cpSkipWarnings; }
        if (s === null) { s = $scope.cpSkipPenaltySec; }
        if (l === null) { l = $scope.cpSkipLiftSec; }
        if (win === null) { win = $scope.cpSkipLiftWindow; }
        if (pl === null) { pl = $scope.cpSkipPitLaps; }
        bngApi.engineLua('raceManager.setCheckpointSkip(' + (enabled ? 'true' : 'false') + ', '
          + w + ', ' + luaStr(type) + ', ' + s + ', ' + l + ', ' + win + ', '
          + luaStr(pitServe || $scope.cpSkipPitServe) + ', ' + pl + ', '
          + luaStr(liftUnserved || $scope.cpSkipLiftUnserved) + ')');
      }
      $scope.toggleCpSkip = function () {
        sendCpSkip(!$scope.cpSkipEnabled, $scope.cpSkipType, true);
      };
      $scope.setCpSkipType = function (type) {
        if (type !== 'time' && type !== 'lift' && type !== 'liftAndTime') { return; }
        sendCpSkip($scope.cpSkipEnabled, type, true);
      };
      $scope.setCpSkipPitServe = function (mode) {
        if (mode !== 'off' && mode !== 'optional' && mode !== 'required') { return; }
        sendCpSkip($scope.cpSkipEnabled, $scope.cpSkipType, true, mode);
      };
      $scope.applyCpSkip = function () {
        sendCpSkip($scope.cpSkipEnabled, $scope.cpSkipType, false);
      };
      $scope.setCpSkipLiftUnserved = function (mode) {
        if (mode !== 'time' && mode !== 'black') { return; }
        sendCpSkip($scope.cpSkipEnabled, $scope.cpSkipType, true, null, mode);
      };
      // A black flag with nowhere to serve it runs as time, and the panel says so.
      $scope.cpSkipLiftNoStalls = function () {
        return $scope.cutRules() && $scope.cpSkipHasLift()
          && $scope.cpSkipLiftUnserved === 'black' && !$scope.cpSkipPitStalls;
      };

      // TRACK LIMITS: its own switch and warnings, the skips' penalty. So the
      // penalty's boxes are open with either rule on.
      $scope.cutRules = function () {
        return $scope.cpSkipEnabled || $scope.trackLimit.enabled;
      };
      $scope.toggleTrackLimits = function () {
        bngApi.engineLua('raceManager.setTrackLimits(' + !$scope.trackLimit.enabled + ')');
      };
      $scope.applyTrackLimits = function () {
        var w = cpSkipNum($scope.settingsUi.limitWarnings, true);
        var k = cpSkipNum($scope.settingsUi.limitKeep, true);
        if (w === null || k === null) { return; }
        bngApi.engineLua('raceManager.setTrackLimits(nil, ' + w + ', ' + k + ')');
      };
      $scope.trackLimitLabel = function () {
        var t = $scope.trackLimit;
        if (!t.enabled) { return 'Off: running wide costs nothing'; }
        return cutHead(t.warnings) + cutCost('') + cpSkipPitTail();
      };

      // BLACK FLAGS: the rule, applied as typed. A blank box is mid-edit.
      $scope.applyBlackFlag = function () {
        var s = cpSkipNum($scope.settingsUi.bfSeconds, true);
        var l = cpSkipNum($scope.settingsUi.bfLaps, true);
        if (s === null || l === null) { return; }
        bngApi.engineLua('raceManager.setBlackFlag(' + s + ', ' + l + ')');
      };
      $scope.bfLabel = function () {
        var n = $scope.bf.laps;
        return 'Stop in a pit stall: the usual stop + ' + $scope.bf.seconds + 's, within '
          + n + ' lap' + (n === 1 ? '' : 's') + ', or disqualified';
      };

      // RACE CONTROL on one driver, from the strip under the session controls.
      // The server checks it all again and answers a refusal in chat.
      $scope.stewardShown = function () {
        return $scope.isAdmin && $scope.isMode('race')
          && (($scope.sessionKind === 'race' && $scope.phase === 'racing')
            || ($scope.sessionKind === 'quali' && $scope.phase === 'qualifying'));
      };
      // Who can be ruled on: a car racing (any of the three) or home (DQ), and
      // in qualifying none. Then who can be put in: connected, out of the
      // session (a DNF, a mid-session arrival, a driver left off) and not
      // sitting it out. From every row: a driver left off is on no board.
      $scope.stewardDrivers = function () {
        var out = [], race = $scope.sessionKind === 'race', rows = $scope.everyDriver || [];
        for (var i = 0; i < rows.length; i++) {
          var d = rows[i];
          if (race && (d.status === 'racing' || d.status === 'finished')) { out.push(d); }
          else if (putInCandidate(d)) { out.push(d); }
        }
        return out;
      };
      function putInCandidate(d) {
        return !d.away && !d.spectating && (d.status === 'dnf' || d.status === 'waiting');
      }
      // The lap they left on, as the board numbers it.
      $scope.leftOnLap = function (d) {
        if ($scope.sessionKind !== 'quali') { return $scope.raceLapNumber(d); }
        return Math.max(1, (d.currentLap || 0) - ($scope.qualiOutLap ? 1 : 0));
      };
      $scope.stewardPick = function (row) {
        $scope.stewardUi.pid = row.id;
        $scope.stewardUi.menu = false;
        $scope.stewardUi.confirm = false;
        $scope.revUi.report = null;
      };
      $scope.stewardRow = function () {
        var id = $scope.stewardUi.pid, rows = $scope.everyDriver || [];
        for (var i = 0; i < rows.length; i++) {
          if (rows[i].id === id) { return rows[i]; }
        }
        return null;
      };
      $scope.stewardCan = function (action) {
        var r = $scope.stewardRow();
        if (!r) { return false; }
        if (action === 'putin') { return putInCandidate(r) && !$scope.pointToPoint; }
        if ($scope.sessionKind !== 'race') { return false; }
        if (action === 'black') { return r.status === 'racing' && $scope.bf.stalls > 0; }
        if (action === 'clear') { return r.blackFlag !== undefined && r.blackFlag !== null; }
        // A lap: a car racing on a circuit, past the pace lap and not on its
        // way to the line, with the caution official if one is out. Taken
        // only under green, and never below lap 1.
        if (action === 'lapup' || action === 'lapdown') {
          if (r.status !== 'racing' || r.joinOut || $scope.pointToPoint
              || $scope.pacing || $scope.cautionPending) { return false; }
          if (action === 'lapdown') { return !$scope.caution && $scope.raceLapNumber(r) > 1; }
          return true;
        }
        if (action === 'untime') {
          return (r.status === 'racing' || r.status === 'finished') && $scope.stewardPenalty(r) > 0;
        }
        // A place under the caution: a car on track whose place has locked,
        // and not in the pits. Up or down only within its own lap.
        if (action === 'place' || action === 'placeup' || action === 'placedown') {
          if (!$scope.caution || r.status !== 'racing' || r.cautionDown === undefined
              || r.cautionDown === null || r.pitRejoin || !r.position) { return false; }
          if (action === 'place') { return true; }
          var near = stewardNeighbour(r, action === 'placeup' ? -1 : 1);
          return !!near && (near.cautionDown || 0) === (r.cautionDown || 0) && !near.pitRejoin;
        }
        return r.status === 'racing' || r.status === 'finished';
      };
      // Every second of time penalty on a car: its penalty seconds and a missed
      // pit stop's.
      $scope.stewardPenalty = function (r) {
        return r ? (Number(r.penaltySeconds) || 0) + (Number(r.pitStopPenalty) || 0) : 0;
      };
      $scope.stewardLapTitle = function (n) {
        if (n < 0) {
          return $scope.caution ? 'A lap is taken under green: take it after the restart'
            : 'Take a lap off this driver: they are placed by their new race distance at once';
        }
        return $scope.caution
          ? 'Give this driver a lap back. Under caution it counts once they are at the tail of their new lap, as the free pass does'
          : 'Give this driver a lap back (one the free pass or laps back missed). It counts at once: they are placed by their new race distance';
      };
      $scope.stewardLap = function (n) {
        var r = $scope.stewardRow();
        if (!r || !$scope.stewardCan(n < 0 ? 'lapdown' : 'lapup')) { return; }
        bngApi.engineLua('raceManager.stewardLap(' + Number(r.id) + ', ' + (n < 0 ? -1 : 1) + ', '
          + luaStr($scope.stewardUi.reason || '') + forReport() + ')');
      };
      // The car one place above (-1) or below (+1) on the board.
      function stewardNeighbour(r, step) {
        var want = (r.position || 0) + step, rows = $scope.everyDriver || [];
        for (var i = 0; i < rows.length; i++) {
          if (rows[i].position === want && rows[i].status === 'racing') { return rows[i]; }
        }
        return null;
      }
      // -1 up one, +1 down one, 0 to the P typed.
      $scope.stewardPlace = function (step) {
        var r = $scope.stewardRow();
        var what = step < 0 ? 'placeup' : (step > 0 ? 'placedown' : 'place');
        if (!r || !$scope.stewardCan(what)) { return; }
        var pos = step === 0 ? cpSkipNum($scope.stewardUi.place, true) : r.position + step;
        if (pos === null || pos < 1) { return; }
        bngApi.engineLua('raceManager.stewardPlace(' + Number(r.id) + ', ' + Number(pos) + ', '
          + luaStr($scope.stewardUi.reason || '') + ')');
        if (step === 0) { $scope.stewardUi.place = null; }
      };
      $scope.stewardTime = function (sign) {
        var r = $scope.stewardRow();
        if (!r || !$scope.stewardCan(sign < 0 ? 'untime' : 'time')) { return; }
        var s = cpSkipNum($scope.stewardUi.penalty, false);
        if (s === null) { s = 5; }
        s = Math.min(Math.max(Math.abs(s), 0.1), 600);
        bngApi.engineLua('raceManager.stewardTime(' + Number(r.id) + ', ' + (sign < 0 ? -s : s) + ', '
          + luaStr($scope.stewardUi.reason || '') + forReport() + ')');
      };
      $scope.stewardBlackTitle = function () {
        if (!$scope.bf.stalls) { return 'Needs pit stalls: the loaded layout has none to serve one in'; }
        return 'Stop in a pit stall for the seconds here (empty: ' + $scope.bf.seconds + 's) within '
          + $scope.bf.laps + ' lap' + ($scope.bf.laps === 1 ? '' : 's') + ', or disqualified';
      };
      $scope.steward = function (action) {
        var r = $scope.stewardRow();
        if (!r || !$scope.stewardCan(action)) { return; }
        var s = cpSkipNum($scope.stewardUi.seconds, true);
        bngApi.engineLua('raceManager.steward(' + Number(r.id) + ', ' + luaStr(action) + ', '
          + (s === null ? 'nil' : s) + ', ' + luaStr($scope.stewardUi.reason || '') + forReport() + ')');
        $scope.stewardUi.confirm = false;
      };
      // Required with nowhere to stop runs as Optional, and the panel says so.
      $scope.cpSkipPitNoStalls = function () {
        return $scope.cutRules() && $scope.cpSkipPitServe !== 'off' && !$scope.cpSkipPitStalls;
      };
      // How the rule line ends while penalty seconds can be served.
      function cpSkipPitTail() {
        if ($scope.cpSkipPitMode === 'required') {
          var n = $scope.cpSkipPitLaps;
          return '; serve the seconds in the pits within ' + n + ' lap' + (n === 1 ? '' : 's') + ' or DSQ';
        }
        return $scope.cpSkipPitMode === 'optional' ? '; the seconds can be served in the pits' : '';
      }
      $scope.cpSkipHasLift = function () {
        return $scope.cpSkipType === 'lift' || $scope.cpSkipType === 'liftAndTime';
      };
      // The seconds box means the penalty in Time mode, and what an unserved
      // lift becomes in Lift mode (both, in Lift + time).
      $scope.cpSkipSecLabel = function () {
        return $scope.cpSkipType === 'lift' ? 'If not served (s)'
          : $scope.trackLimit.enabled ? 'Penalty (s)' : 'Penalty per skip (s)';
      };
      function cutHead(w) {
        return w === 0 ? 'No warnings: ' : (w + ' warning' + (w === 1 ? '' : 's') + ', then ');
      }
      // The penalty; `each` ends the plain time one.
      function cutCost(each) {
        var pen = '+' + Number($scope.cpSkipPenaltySec).toFixed(1) + 's';
        if ($scope.cpSkipType === 'time') { return pen + each; }
        var lift = 'lift ' + Number($scope.cpSkipLiftSec).toFixed(1) + 's';
        var black = $scope.cpSkipLiftUnserved === 'black' && $scope.cpSkipPitStalls > 0;
        var both = $scope.cpSkipType === 'liftAndTime';
        return (both ? pen + ' and ' : '') + lift + ' (serve within ' + $scope.cpSkipLiftWindow + 's or '
          + (black ? 'a black flag)' : pen + (both ? ' more)' : ')'));
      }
      // The rule, in one line, as the results file says it.
      $scope.cpSkipLabel = function () {
        if (!$scope.cpSkipEnabled) { return 'Off: a cut leaves the car armed on the gate it missed'; }
        return cutHead($scope.cpSkipWarnings) + cutCost(' per skipped checkpoint') + cpSkipPitTail();
      };
      // The board's black flag badge: the stop, the lap (blackBy counts crossings)
      // and why.
      $scope.blackTitle = function (row) {
        return 'Black flag: stop in a pit stall for ' + (row.blackFlag || 0) + 's by lap '
          + (row.blackBy ? racingLap(row.blackBy) : '?') + ', or disqualified'
          + (row.blackWhy ? ' (' + row.blackWhy + ')' : '');
      };
      // The board's badges. nil on the wire is 0. ONE penalty badge: checkpoint
      // skips and missed mandatory pit stops add up, as in the classification.
      $scope.penaltyLabel = function (row) {
        return '+' + (Number(row.penaltySeconds || 0) + Number(row.pitStopPenalty || 0)).toFixed(1) + 's';
      };
      $scope.penaltyTitle = function (row) {
        var pen = Number(row.penaltySeconds || 0), pit = Number(row.pitStopPenalty || 0);
        var parts = [];
        if (pen > 0) { parts.push('+' + pen.toFixed(1) + 's for checkpoint skips, track limits and black flags'); }
        if (pit > 0) { parts.push('+' + pit.toFixed(1) + 's for mandatory pit stops not made'); }
        return 'Time penalties: ' + parts.join(', ') + '. Added to the race time in the final '
          + 'classification, not to the order on the road.';
      };
      // Warnings used: W for checkpoint skips, TL for track limits.
      function cutWarnings(skips, limits) {
        var out = [];
        if ($scope.cpSkipEnabled && $scope.cpSkipWarnings > 0 && skips > 0) {
          out.push('W ' + skips + '/' + $scope.cpSkipWarnings);
        }
        if ($scope.trackLimit.enabled && limits > 0) { out.push('TL ' + limits + '/' + $scope.trackLimit.warnings); }
        return out;
      }
      $scope.cpWarnShown = function (row) {
        return cutWarnings(row.checkpointWarningsUsed, row.limitWarn).length > 0;
      };
      $scope.cpWarnLabel = function (row) {
        return cutWarnings(row.checkpointWarningsUsed, row.limitWarn).join(' ');
      };
      // Laps completed that set no time, for a track cut.
      $scope.cutLapsLabel = function (n) {
        return n > 0 ? n + (n === 1 ? ' lap cut' : ' laps cut') : '';
      };
      // This driver's own black flag, for the driver bar.
      $scope.myBlackLabel = function () {
        var b = $scope.myBlack;
        if (!b) { return ''; }
        return 'STOP ' + (b.sec || 0) + 's \u00b7 PIT BY LAP ' + (b.by || '?');
      };
      // This driver's own readout: warnings, penalty, and a lift being served.
      $scope.myCpLabel = function () {
        var m = $scope.myCpSkip;
        if (!m) { return ''; }
        var parts = cutWarnings(m.warn, m.limitWarn);
        if (m.missed) {
          parts.push('PIT NOT SERVED: DSQ');
        } else if (m.pen > 0) {
          // Where the seconds can still go: a stop, by a lap, or the race time.
          var pen = '+' + Number(m.pen).toFixed(1) + 's';
          // A reset's seconds are on a window of their own: the sooner one shows.
          var by = (m.pitMode === 'required' && typeof m.serveBy === 'number') ? m.serveBy : null;
          if (typeof m.resetBy === 'number' && (by === null || m.resetBy < by)) { by = m.resetBy; }
          if (by !== null) { pen += ' PIT BY LAP ' + by; }
          else if (m.pitMode === 'optional'
                   || (m.resetOwed > 0 && $scope.resetRule.mode === 'optional')) { pen += ' (PIT TO CLEAR)'; }
          parts.push(pen);
        }
        if (m.lift > 0) {
          var s = 'LIFT' + (m.lift > 1 ? ' x' + m.lift : '');
          if (typeof m.liftLeft === 'number') { s += ' ' + m.liftLeft.toFixed(1) + 's'; }
          if (typeof m.window === 'number') { s += ' (' + Math.ceil(m.window) + 's to serve)'; }
          parts.push(s);
        }
        return parts.join(' \u00b7 ');
      };

      // Module 1: what a legal reset does - repair in place or respawn at the
      // last checkpoint crossed.
      $scope.setResetMode = function (mode) {
        bngApi.engineLua('raceManager.setResetMode("'
          + (mode === 'checkpoint' ? 'checkpoint' : 'inplace') + '")');
      };
      $scope.setResetRefuel = function (on) {
        bngApi.engineLua('raceManager.setResetRefuel(' + (on === true) + ')');
      };

      // The badge on an unscored lap, three different facts:
      //   quali    thrown away: not timed, not one of the promised laps
      //   pace     the formation lap: on top of the distance
      //   standing a race's first lap off the grid: counts, only its time dropped
      // The badge is qualifying-only now; the race arms are KEPT (a league may
      // want them back: drop the `sessionKind` test on rm-out-badge).
      $scope.outLapLabel = function () {
        if ($scope.sessionKind === 'quali') { return 'OUT LAP'; }
        if ($scope.paceLap) { return 'PACE LAP: NOT SCORED'; }
        return 'LAP 1: NOT TIMED';
      };
      $scope.outLapNote = function () {
        if ($scope.sessionKind === 'quali') {
          return 'Out lap: not timed, not scored, not counted.';
        }
        if ($scope.paceLap) {
          return 'The formation lap: not timed, and not one of the race laps. '
            + 'Your lap 1 starts as you cross the line.';
        }
        return 'Counts toward the distance, but sets no lap time.';
      };
