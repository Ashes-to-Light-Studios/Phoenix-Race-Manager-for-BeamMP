      // AFTER THE RACE (server/RaceManager/review.lua). `review` is what every
      // driver is sent; `rev` is race control's own view (RM_Review), and null
      // until an admin has been sent one.
      $scope.myPid = null;
      $scope.review = null;
      $scope.rev = null;
      $scope.revUi = { pid: null, report: null, seconds: null, reason: '', menu: false, final: false,
                       open: loadPref('reportsOpen', true) !== false };
      $scope.reportUi = { open: false, pid: null, note: '', lap: null, menu: false };
      // Broadcasts stop with the race, so the time left counts down here.
      var reviewEndsAt = 0, reviewTicker = null;
      function reviewTick(on) {
        if (on && !reviewTicker) { reviewTicker = $interval(function () {}, 1000); }
        if (!on && reviewTicker) { $interval.cancel(reviewTicker); reviewTicker = null; }
      }
      $scope.$on('$destroy', function () { reviewTick(false); });
      function takeReview(r, pid) {
        $scope.myPid = typeof pid === 'number' ? pid : null;
        $scope.review = r && typeof r === 'object'
          ? { state: r.state || null, minutes: Number(r.minutes) || 0, reports: r.reports === true,
              take: r.take === true, field: toArray(r.field) } : null;
        reviewEndsAt = $scope.review && typeof r.left === 'number' ? Date.now() + r.left * 1000 : 0;
        reviewTick(reviewEndsAt > 0);
        if (!$scope.reportCan()) { $scope.reportUi.open = false; }
      }
      $scope.reviewBadge = function () {
        var r = $scope.review, left = Math.max(Math.ceil((reviewEndsAt - Date.now()) / 1000), 0);
        if (!r || !r.state || $scope.phase !== 'finished') { return ''; }
        if (r.state === 'provisional') {
          return 'PROVISIONAL \u00B7 FINAL IN ' + Math.floor(left / 60) + ':' + ('0' + left % 60).slice(-2);
        }
        return r.state === 'corrected' ? 'RESULTS CORRECTED' : 'RESULTS FINAL';
      };
      $scope.reviewTitle = function () {
        return $scope.review && $scope.review.state === 'provisional'
          ? 'Race control may still change these results until the time runs out, or until the next grid.'
          : 'These results count. Race control can still correct a mistake until the next grid.';
      };

      // A DRIVER'S REPORT on another, to race control alone.
      $scope.reportCan = function () {
        var r = $scope.review;
        if (!r || !r.take || $scope.myPid === null) { return false; }
        if ($scope.phase === 'finished') { return r.field.some(function (d) { return d.id === $scope.myPid; }); }
        return tookPart($scope.myStatus);
      };
      function tookPart(status) {
        return status === 'racing' || status === 'finished' || status === 'dnf' || status === 'dsq';
      }
      // After the race the server's list: a driver who has left is still on it.
      $scope.reportDrivers = function () {
        var after = $scope.phase === 'finished' && $scope.review;
        return (after ? $scope.review.field : $scope.everyDriver || []).filter(function (d) {
          return d.id !== $scope.myPid && (after || tookPart(d.status));
        });
      };
      $scope.reportRow = function () {
        return $scope.reportDrivers().filter(function (d) { return d.id === $scope.reportUi.pid; })[0] || null;
      };
      $scope.reportToggle = function () {
        var open = !$scope.reportUi.open;
        $scope.reportUi = { open: open, pid: null, note: '', lap: null, menu: false };
      };
      $scope.reportPick = function (d) {
        $scope.reportUi.pid = d.id;
        $scope.reportUi.menu = false;
      };
      $scope.reportSend = function () {
        var d = $scope.reportRow(), u = $scope.reportUi;
        if (!d) { return; }
        var lap = $scope.phase === 'finished' ? cpSkipNum(u.lap, true) : null;
        bngApi.engineLua('raceManager.report(' + Number(d.id) + ', ' + luaStr(u.note || '') + ', '
          + (lap === null ? 'nil' : lap) + ')');
        u.open = false;
      };

      // RACE CONTROL, once the race is over: the same rulings on the finished
      // race, by the review's own list, and each can be undone.
      $scope.$on('RaceManagerReview', function (event, data) {
        $scope.$evalAsync(function () {
          if (!data || typeof data !== 'object') { return; }
          if (!$scope.rev || $scope.rev.minutes !== data.minutes) { $scope.settingsUi.reviewMinutes = data.minutes; }
          $scope.rev = { minutes: Number(data.minutes) || 0, reports: data.reports === true, state: data.state || null,
            most: typeof data.most === 'number' ? data.most : null, drivers: toArray(data.drivers),
            rulings: toArray(data.rulings), list: toArray(data.list) };
          if ($scope.rev.state !== 'provisional') { $scope.revUi.final = false; }
          var e = revReport();
          if (!e || e.state !== 'open') { $scope.revUi.report = null; }
        });
      });
      $scope.revShown = function () {
        return $scope.isAdmin && $scope.isMode('race') && !!$scope.rev && $scope.rev.drivers.length > 0;
      };
      $scope.revRow = function () {
        return ($scope.rev ? $scope.rev.drivers : []).filter(function (d) { return d.pid === $scope.revUi.pid; })[0] || null;
      };
      $scope.revLabel = function (d) {
        var out = d.status === 'finished' ? 'P' + d.place + ' ' + d.name : d.name;
        if (d.status === 'dsq') { return out + ' (disqualified)'; }
        if (d.status !== 'finished') { return out + ' (did not finish)'; }
        return out + (d.pen > 0 ? ' \u00B7 +' + d.pen.toFixed(1) + 's' : '');
      };
      // The last driver's reason must not go into the results against this one.
      function revOn(pid) {
        if (pid !== $scope.revUi.pid) { $scope.revUi.reason = ''; }
        $scope.revUi.pid = pid;
        $scope.revUi.menu = false;
      }
      $scope.revPick = function (d) {
        revOn(d.pid);
        $scope.revUi.report = null;
      };
      $scope.revCan = function (action) {
        var d = $scope.revRow(), most = $scope.rev && $scope.rev.most;
        if (!d) { return false; }
        if (action === 'dq') { return d.status !== 'dsq'; }
        if (action === 'reinstate') { return d.status === 'dsq'; }
        if (d.status !== 'finished') { return false; }
        if (action === 'untime') { return d.pen > 0; }
        if (action === 'lapup') { return most !== null && d.laps < most; }
        if (action === 'lapdown') { return most !== null && d.laps > 0; }
        return true;
      };
      $scope.revTime = function (sign) {
        var d = $scope.revRow(), s = cpSkipNum($scope.revUi.seconds, false);
        if (!d || !$scope.revCan(sign < 0 ? 'untime' : 'time')) { return; }
        s = Math.min(Math.max(Math.abs(s === null ? 5 : s), 0.1), 600);
        bngApi.engineLua('raceManager.stewardTime(' + Number(d.pid) + ', ' + (sign < 0 ? -s : s) + ', '
          + luaStr($scope.revUi.reason || '') + forReport() + ')');
      };
      $scope.revLap = function (n) {
        var d = $scope.revRow();
        if (!d || !$scope.revCan(n < 0 ? 'lapdown' : 'lapup')) { return; }
        bngApi.engineLua('raceManager.stewardLap(' + Number(d.pid) + ', ' + (n < 0 ? -1 : 1) + ', '
          + luaStr($scope.revUi.reason || '') + forReport() + ')');
      };
      $scope.revRule = function (action) {
        var d = $scope.revRow();
        if (!d || !$scope.revCan(action)) { return; }
        bngApi.engineLua('raceManager.steward(' + Number(d.pid) + ', ' + luaStr(action) + ', nil, '
          + luaStr($scope.revUi.reason || '') + forReport() + ')');
      };
      // final, more, undo (a ruling's number), dismiss (a report's).
      $scope.revOp = function (op, n) {
        $scope.revUi.final = false;
        bngApi.engineLua('raceManager.reviewOp(' + luaStr(op) + ', ' + (n === undefined ? 'nil' : Number(n)) + ')');
      };

      // The reports, newest first. Rule on picks the driver in whichever strip is
      // up, and the ruling made there settles the report.
      $scope.reportsShown = function () {
        return $scope.isAdmin && $scope.isMode('race') && !!$scope.rev
          && ($scope.rev.list.length > 0 || ($scope.rev.reports && $scope.stewardShown() && $scope.sessionKind === 'race'));
      };
      $scope.reportsSum = function () {
        var all = $scope.rev.list.length, open = $scope.rev.list.filter(function (e) { return e.state === 'open'; }).length;
        return !all ? 'None yet' : all + (all === 1 ? ' report, ' : ' reports, ') + open + ' open';
      };
      $scope.reportsFold = function () {
        $scope.revUi.open = !$scope.revUi.open;
        savePref('reportsOpen', $scope.revUi.open);
      };
      $scope.reportOutcome = function (e) {
        return e.state === 'open' ? 'Open' : e.outcome.charAt(0).toUpperCase() + e.outcome.slice(1);
      };
      function revReport() {
        return ($scope.rev ? $scope.rev.list : []).filter(function (e) { return e.n === $scope.revUi.report; })[0] || null;
      }
      function forReport() {
        return ', ' + (revReport() ? Number($scope.revUi.report) : 'nil');
      }
      $scope.reportPicked = function () {
        var e = revReport();
        return e ? 'Report ' + e.n + ': ' + e.by + ' on ' + e.name : '';
      };
      $scope.reportRuleOn = function (e) {
        $scope.revUi.report = e.n;
        if ($scope.revShown()) { revOn(e.pid); return; }
        $scope.stewardUi.pid = e.pid;
        $scope.stewardUi.menu = $scope.stewardUi.confirm = false;
      };
      // `at`, not `pid`: the id their car goes by now.
      $scope.reportWatch = function (e) { $scope.watchDriver({ id: e.at }); };

      // The two settings.
      $scope.applyReviewMinutes = function () {
        var v = $scope.settingsUi.reviewMinutes;
        if (typeof v === 'number' && isFinite(v)) { bngApi.engineLua('raceManager.setReviewRule("reviewMinutes", ' + v + ')'); }
      };
      $scope.toggleDriverReports = function () {
        if ($scope.rev) { bngApi.engineLua('raceManager.setReviewRule("driverReports", ' + (!$scope.rev.reports) + ')'); }
      };
