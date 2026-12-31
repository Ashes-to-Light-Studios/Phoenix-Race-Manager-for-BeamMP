      // Hit scoring. One list for both the race's fold and the derby's settings:
      // `derby` marks what only a derby has, `list` what the contacts list uses
      // and `only` what nothing else does.
      $scope.hitFields = [
        { key: 'hitLight', label: 'Light', unit: 'pts', max: 100, step: 0.5, tip: 'Points for a light hit: closing slower than a medium one' },
        { key: 'hitMedium', label: 'Medium', unit: 'pts', max: 100, step: 0.5, tip: 'Points for a medium hit' },
        { key: 'hitHeavy', label: 'Heavy', unit: 'pts', max: 100, step: 0.5, tip: 'Points for a heavy hit' },
        { key: 'hitMutual', label: 'Mutual hit', unit: '% each', max: 100, step: 5, tip: 'When neither car clearly hit the other, each gets this much of the points' },
        { key: 'hitTakedown', label: 'Takedown', unit: 'pts', max: 100, step: 0.5, derby: true, tip: 'Points for putting a car out, or for costing it a life' },
        { key: 'hitTakedownSeconds', label: 'Takedown within', unit: 's', min: 1, max: 30, step: 1, derby: true, tip: 'How long before the car stopped for good, or left the arena, the hit may have been' },
        { key: 'hitOut', label: 'Car already out', unit: 'pts', max: 100, step: 0.5, tip: 'Points for hitting a car that is already out' },
        { key: 'hitRepeatSeconds', label: 'Same car again', unit: 's', max: 60, step: 1, tip: 'Hitting the same car again scores nothing until this long after it last did' },
        { key: 'hitMediumKph', label: 'Medium from', unit: 'km/h', min: 1, max: 300, step: 1, list: true, tip: 'The closing speed that makes a contact medium. The hit scores and the contacts list share it' },
        { key: 'hitHeavyKph', label: 'Heavy from', unit: 'km/h', min: 1, max: 300, step: 1, list: true, tip: 'The closing speed that makes a contact heavy. The hit scores and the contacts list share it' },
        { key: 'incidentSeconds', label: 'Incident within', unit: 's', min: 1, max: 15, step: 1, list: true, only: true, tip: 'A light contact becomes an incident when a car in it spins, leaves the track, stops, resets or loses a place this soon after' }
      ];
      // A box keeps what is being typed: it follows the server only while it
      // still holds what the server last said.
      var hitSeen = {};
      function seedHitRules(rules) {
        $scope.hitRules = rules;
        $scope.hitFields.forEach(function (f) {
          var v = rules[f.key];
          if (hitSeen[f.key] === undefined || $scope.hitUi.v[f.key] === hitSeen[f.key]) { $scope.hitUi.v[f.key] = v; }
          hitSeen[f.key] = v;
        });
      }
      $scope.hitToggle = function (key) {
        if ($scope.hitRules) { bngApi.engineLua('raceManager.setHitRule("' + key + '", ' + (!$scope.hitRules[key]) + ')'); }
      };
      $scope.hitApply = function (key) {
        var v = $scope.hitUi.v[key];
        if (typeof v === 'number' && isFinite(v)) { bngApi.engineLua('raceManager.setHitRule("' + key + '", ' + v + ')'); }
      };
      // One figure off a row's score: n hits, p points, t takedowns.
      $scope.hitNum = function (row, key) {
        return row && row.hit && row.hit[key] ? Math.round(row.hit[key] * 10) / 10 : 0;
      };
      // Race control's contacts list (RM_Incidents, admins only). `rows` is built
      // as the list arrives: ng-repeat over a fresh array never settles.
      $scope.incidents = { on: false, count: 0, incidents: 0, list: [] };
      $scope.incUi = { open: loadPref('incidentsOpen', true) !== false, only: loadPref('incidentsOnly', false) === true, rows: [] };
      function incidentRows() {
        $scope.incUi.rows = $scope.incidents.list.filter(function (r) { return r.inc || !$scope.incUi.only; });
      }
      $scope.$on('RaceManagerIncidents', function (event, data) {
        $scope.$evalAsync(function () {
          if (!data || typeof data !== 'object') { return; }
          var list = toArray(data.list);
          list.forEach(function (r) { r.why = toArray(r.why); });
          $scope.incidents = { on: data.on === true, count: data.count || 0, incidents: data.incidents || 0, list: list };
          incidentRows();
          raceNewsSeen();
        });
      });
      $scope.incidentsShown = function () {
        return $scope.isAdmin && $scope.isMode('race') && $scope.incidents.on;
      };
      $scope.incidentsSum = function () {
        var c = $scope.incidents;
        if (!c.count) { return 'None yet'; }
        return c.count + (c.count === 1 ? ' contact, ' : ' contacts, ') + c.incidents + (c.incidents === 1 ? ' incident' : ' incidents');
      };
      $scope.incidentsOnly = function () {
        $scope.incUi.only = !$scope.incUi.only;
        savePref('incidentsOnly', $scope.incUi.only);
        incidentRows();
      };
      $scope.incidentsFold = function () {
        $scope.incUi.open = !$scope.incUi.open;
        savePref('incidentsOpen', $scope.incUi.open);
      };
      // Each driver's own lap when they were not on the same one.
      $scope.incidentLap = function (r) {
        if (!r.lapA || !r.lapB || r.lapA === r.lapB) { return r.lapA || r.lapB || ''; }
        return r.lapA + ' / ' + r.lapB;
      };
      // `by` is a player id, and the first player's is 0.
      function hasCause(r) { return r.by !== undefined && r.by !== null; }
      $scope.incidentCause = function (r) {
        if (!r.ok) { return 'Not judged: one game alone saw it'; }
        if (!r.cause) { return ''; }
        if (!hasCause(r)) { return r.cause.charAt(0).toUpperCase() + r.cause.slice(1); }
        return (r.by === r.a ? r.nameA : r.nameB) + ': ' + r.cause;
      };
      // The camera leaves an admin's own car to watch, so not from one that is
      // racing. The likely cause first; pressed again, the other car.
      $scope.incidentCanWatch = function () { return $scope.myStatus !== 'racing' || $scope.spectatorView(); };
      function incidentNext(r) {
        var first = hasCause(r) ? r.by : r.a;
        return $scope.isWatching({ id: first }) ? (first === r.a ? r.b : r.a) : first;
      }
      $scope.incidentWatch = function (r) { $scope.watchDriver({ id: incidentNext(r) }); };
      $scope.incidentWatchTitle = function (r) {
        if (!$scope.incidentCanWatch()) { return 'Not while you are racing: the camera would leave your car'; }
        return 'Put your camera on ' + (incidentNext(r) === r.a ? r.nameA : r.nameB) + '. Press again for the other car';
      };
