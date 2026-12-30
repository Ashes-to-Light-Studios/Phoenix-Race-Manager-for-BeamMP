      // ------------------------------------------------------------------
      // DEMO DERBY bridge + commands (isolated from the racing handlers)
      // ------------------------------------------------------------------
      $scope.$on('RaceManagerCup', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          $scope.cup.enabled = !!data.cupEnabled;
          // Paused is not the same as absent: see cupExists on the server.
          $scope.cup.exists = !!data.cupExists;
          $scope.cup.name = data.cupName || '';
          $scope.cup.round = data.round || 0;
          $scope.cup.preset = data.preset || 'custom';
          $scope.cup.derbyPreset = data.derbyPreset || 'custom';
          $scope.cup.dragPreset = data.dragPreset || 'custom';
          $scope.cup.racePoints = toArray(data.racePoints);
          $scope.cup.derbyPoints = toArray(data.derbyPoints);
          $scope.cup.dragPoints = toArray(data.dragPoints);
          $scope.cup.qualiPoints = toArray(data.qualiPoints);
          $scope.cup.presets = toArray(data.presets);
          $scope.cup.bonuses = toArray(data.bonuses);
          $scope.cup.standings = toArray(data.standings);
          $scope.cup.roster = toArray(data.roster);
          $scope.cup.connected = toArray(data.connected);
          // entryId -> bound pid, so a standings row can hand the camera a car.
          var pidOf = {};
          for (var ci = 0; ci < $scope.cup.connected.length; ci++) {
            var conn = $scope.cup.connected[ci];
            if (conn && conn.entryId !== undefined && conn.entryId !== null
                && conn.pid !== undefined && conn.pid !== null) {
              pidOf[conn.entryId] = conn.pid;
            }
          }
          $scope.cupPidOf = pidOf;
          $scope.cup.pendingQuali = data.pendingQuali || 0;
          $scope.cup.fastestLapRequiresFinish = data.fastestLapRequiresFinish !== false;
          $scope.cup.dnfScoring = data.dnfScoring || 'none';
          // Re-seed the edit fields, skipping anything mid-edit. A broadcast
          // arriving between two keystrokes must not wipe a table being typed -
          // the same rule the derby config inputs follow.
          cupSeedEditors();
        });
      });

      $scope.$on('RaceManagerDerby', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          var derbyWas = $scope.derby.phase;
          $scope.derby.phase = data.derbyPhase || 'idle';
          if (derbyWas !== $scope.derby.phase) { menuSessionEdge(); }
          $scope.derby.entrants = data.entrants || 0;
          $scope.derby.time = data.derbyTime || 0;
          $scope.derby.winner = data.winner || null;
          $scope.derby.hitsOn = data.hitsOn === true;
          $scope.derby.byPoints = data.byPoints === true;
          $scope.derby.lethal = data.lethal || null;
          // Absent once the arena is edited: it is no saved arena then.
          $scope.loadedArena = data.arena || '';
          $scope.derby.boundary = toArray(data.boundary);
          $scope.derby.startPositions = toArray(data.startPositions);
          $scope.derby.boundaryCount = $scope.derby.boundary.length;
          $scope.derby.startCount = $scope.derby.startPositions.length;
          $scope.derby.players = toArray(data.players);
          if ($scope.derby.phase !== 'forming' && $scope.readyUi.confirm === 'derby') {
            $scope.readyUi.confirm = null;
          }
          $scope.derby.boundaryMode = data.boundaryMode === 'rect' ? 'rect' : 'polygon';
          $scope.derby.shape = (data.shape && typeof data.shape === 'object')
            ? data.shape : null;
          if (typeof data.wallHeight === 'number') {
            $scope.derby.wallHeight = data.wallHeight;
          }
          if (typeof data.wallDepth === 'number') {
            $scope.derby.wallDepth = data.wallDepth;
          }
          syncRectUi();
          // Keep the edit controls on an entry that exists; a live derby closes
          // them.
          syncDerbySelection();
          if (typeof data.maxResets === 'number') { $scope.derby.maxResets = data.maxResets; }
          // The RULE in force, which is what decides whether the Lives column is
          // worth a place on the board. Distinct from derbyUi.lives, which is
          // what the admin is typing and may not have applied yet.
          if (typeof data.lives === 'number') { $scope.derby.lives = data.lives; }
          if (typeof data.oobLimit === 'number' && $scope.derby.phase !== 'running') {
            if (derbyCfgSeen.oob === null || Number($scope.derbyUi.oob) === derbyCfgSeen.oob) {
              $scope.derbyUi.oob = data.oobLimit;
            }
            derbyCfgSeen.oob = data.oobLimit;
          }
          if (typeof data.lives === 'number' && $scope.derby.phase !== 'running') {
            if (derbyCfgSeen.lives === null || Number($scope.derbyUi.lives) === derbyCfgSeen.lives) {
              $scope.derbyUi.lives = data.lives;
            }
            derbyCfgSeen.lives = data.lives;
          }
          if (typeof data.demoLimit === 'number' && $scope.derby.phase !== 'running') {
            if (derbyCfgSeen.demo === null || Number($scope.derbyUi.demo) === derbyCfgSeen.demo) {
              $scope.derbyUi.demo = data.demoLimit;
            }
            derbyCfgSeen.demo = data.demoLimit;
          }
          if (data.derbyMode === 'lms' || data.derbyMode === 'dm') { $scope.derby.mode = data.derbyMode; }
          if ((data.derbyMode === 'lms' || data.derbyMode === 'dm')
              && $scope.derby.phase !== 'running') {
            $scope.derbyUi.mode = data.derbyMode;
          }
          if (typeof data.maxResets === 'number' && $scope.derby.phase !== 'running') {
            if (derbyCfgSeen.resets === null || Number($scope.derbyUi.resets) === derbyCfgSeen.resets) {
              $scope.derbyUi.resets = data.maxResets;
            }
            derbyCfgSeen.resets = data.maxResets;
          }
          if ($scope.derby.phase !== 'running') { $scope.derbyWarning = null; }
          bcDerby();
        });
      });

      // Client-local Hide/Show toggle for the boundary + derby grid visuals.
      $scope.$on('RaceManagerDerbyVisual', function (event, data) {
        $scope.$evalAsync(function () {
          $scope.derby.visualize = !(data && data.visualize === false);
        });
      });

      // The derby's warning band, pushed every frame by the client Lua while a
      // countdown is active; { oob: null, stopped: null } clears it.
      $scope.$on('RaceManagerDerbyWarning', function (event, data) {
        $scope.$evalAsync(function () {
          if (data && typeof data.oob === 'number' && data.oob > 0) {
            $scope.derbyWarning = { type: 'oob', remaining: data.oob };
          } else if (data && typeof data.stopped === 'number' && data.stopped > 0) {
            $scope.derbyWarning = { type: 'stopped', remaining: data.stopped };
          } else {
            $scope.derbyWarning = null;
          }
        });
      });

      $scope.derbyStatusLabel = function (p) {
        if (p.status === 'winner') { return 'WINNER'; }
        // Forming up under the ready check: who is on their slot.
        if ($scope.readyCheck && $scope.derby.phase === 'forming') {
          return p.ready === false ? 'Not Ready' : 'Ready';
        }
        if (p.status === 'alive') {
          return $scope.derby.byPoints && $scope.derby.phase === 'finished' ? 'Survived' : 'In Arena';
        }
        if (p.takenBy) { return 'Taken out by ' + p.takenBy; }
        return p.reason || 'Eliminated';
      };

      $scope.formatDerbyTime = function (t) {
        if (t === null || t === undefined) { return '-'; }
        var m = Math.floor(t / 60);
        var s = Math.floor(t % 60);
        return m + ':' + pad2(s);
      };

      // Only worth a column when the derby is actually running lives. At 1 the
      // column would read "1" for everyone alive and tell nobody anything.
      $scope.derbyLivesOn = function () {
        return Number($scope.derby.lives) > 1;
      };

      // Applied as changed (debounced in the markup); the server refuses all of
      // it while a derby is active.
      $scope.derbyApplyConfig = function () {
        var oob = parseFloat($scope.derbyUi.oob);
        var demo = parseFloat($scope.derbyUi.demo);
        if (!isFinite(oob) || oob <= 0 || !isFinite(demo) || demo <= 0) { return; }
        // Resets are blocked for a derby; 0 is still sent so an older server
        // allows none rather than its unlimited default.
        var resets = 0;
        // Lives floor at 1: nought lives would knock the whole field out on the
        // first stopped timer, which is not a derby.
        var lives = parseInt($scope.derbyUi.lives, 10);
        if (isNaN(lives) || lives < 1) { lives = 1; }
        bngApi.engineLua('raceManager.derbySetConfig(' + oob + ', ' + demo + ', '
          + resets + ', ' + lives + ', ' + luaStr($scope.derbyUi.mode || 'lms') + ')');
      };
