      // ----------------------------------------------------------------
      // AI drivers (server/RaceManager/bots.lua)
      // ----------------------------------------------------------------
      // `bots` rides on every update, null on a server that cannot have them: no
      // tab. `ai` is what was asked for and who is here, sent to admins alone.
      $scope.bots = null;
      $scope.ai = null;
      // Behind a dot: the tab is an ng-if. `edit` is the copy in the boxes, null
      // until the server's arrives. Never replaced while it is being changed.
      $scope.aiUi = { edit: null, was: '' };

      function takeBots(b) { $scope.bots = b && typeof b === 'object' ? b : null; }

      function aiCopy(a) {
        return { count: a.count, fill: !!a.fill, low: a.low, high: a.high, nerve: a.nerve,
                 cars: a.cars === 'garage' ? 'garage' : 'mine', road: a.road, style: a.style || 'classic', surface: a.surface || 'dry', learning: !!a.learning, share: !!a.share, auto: !!a.auto,
                 names: toArray(a.names).join('\n') };
      }
      $scope.aiChanged = function () {
        return !!$scope.aiUi.edit && JSON.stringify($scope.aiUi.edit) !== $scope.aiUi.was;
      };
      $scope.$on('RaceManagerBots', function (event, data) {
        $scope.$evalAsync(function () {
          if (!data || !data.can) { $scope.ai = null; return; }
          data.drivers = toArray(data.drivers);
          data.hosts = toArray(data.hosts);
          var keep = $scope.aiChanged();
          $scope.ai = data;
          if (keep) { return; }
          $scope.aiUi.edit = aiCopy(data);
          $scope.aiUi.was = JSON.stringify($scope.aiUi.edit);
        });
      });

      function aiNumber(v, lo, hi, other) {
        v = parseInt(v, 10);
        return isNaN(v) ? other : Math.max(lo, Math.min(v, hi));
      }
      // `mine`: the car this admin is in goes along, and is what they drive.
      $scope.aiApply = function (mine) {
        var e = $scope.aiUi.edit, a = $scope.ai;
        if (!e || !a) { return; }
        var names = e.names.split('\n').map(function (n) { return n.trim(); }).filter(Boolean);
        var d = { count: aiNumber(e.count, 0, a.max, a.count), fill: e.fill,
                  low: aiNumber(e.low, 0, 100, a.low), high: aiNumber(e.high, 0, 100, a.high),
                  nerve: aiNumber(e.nerve, 0, 100, a.nerve), road: aiNumber(e.road, 5, 40, a.road),
                  style: e.style, surface: e.surface, learning: e.learning, share: e.share, auto: e.auto, names: names };
        // No car chosen yet: Apply takes this admin's too, or nobody would come.
        if (e.cars === 'mine' && !a.car && d.count > 0) { mine = true; }
        if (mine) { d.cars = 'mine'; }
        else if (e.cars !== a.cars) { d.cars = e.cars; }
        // Nothing is "being changed" any more: the server's answer fills the boxes.
        $scope.aiUi.was = JSON.stringify(e);
        bngApi.engineLua('raceManager.botsApply(jsonDecode(' + luaStr(JSON.stringify(d)) + '), ' + (mine ? 'true' : 'false') + ')');
      };
      $scope.aiNone = function () {
        if (!$scope.aiUi.edit) { return; }
        $scope.aiUi.edit.count = 0;
        $scope.aiApply(false);
      };
      $scope.aiUndo = function () {
        $scope.aiUi.edit = aiCopy($scope.ai);
        $scope.aiUi.was = JSON.stringify($scope.aiUi.edit);
      };
      // They come and go between sessions alone: a driver who leaves a race is a DNF.
      $scope.aiWaiting = function () {
        return $scope.sessionRunning() || $scope.derbyActive();
      };

