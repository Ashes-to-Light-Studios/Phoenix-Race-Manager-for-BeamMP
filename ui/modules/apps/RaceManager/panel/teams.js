      // ------------------------------------------------------------------
      // Teams and car numbers (admins): league-wide, kept on the server
      // ------------------------------------------------------------------
      // teams.lua owns them (Data/teams.json) and checks every field. The list
      // rides RM_Update on targeted sends and on the broadcast after a change;
      // an admin's own sends also carry every entry (teamEntries). A driver is
      // matched by display name first, then BeamMP name, so the list here is
      // in display names. Native color pickers and <select> never open in
      // BeamNG's UI: a hex box with a palette, and the custom dropdown.
      $scope.teamsList = [];
      $scope.teamEntries = [];
      // `stall` (the form) and `stalls` (by driver): assigned pit stalls, 1 to 99.
      // `colors` (by driver): a driver's own color, '' for their team's.
      $scope.teamsUi = { editing: null, name: '', short: '', color: '#ff7a1a', logo: '', stall: '',
                         numbers: {}, teamOf: {}, stalls: {}, colors: {}, newName: '', removeAsk: null };
      $scope.TEAM_PALETTE = ['#ff7a1a', '#e53935', '#f43f5e', '#ec4899', '#a855f7', '#6366f1',
                             '#3b82f6', '#0ea5e9', '#14b8a6', '#22c55e', '#84cc16', '#eab308',
                             '#f59e0b', '#a16207', '#f5f5f5', '#6b7280'];
      // Rows for the drivers list, rebuilt when the names change (not per
      // digest: ng-repeat over fresh objects never settles).
      $scope.teamsDrivers = [];
      var teamsSeen = {};          // name key -> the server's 'number|team' last seeded
      var teamsDriversSig = '';
      var teamsTyped = [];         // names typed in this session (not online, not saved yet)
      var TEAM_HEX = /^#[0-9a-fA-F]{6}$/;

      function teamsSend(payload) {
        bngApi.engineLua('raceManager.teamsSet(' + luaStr(JSON.stringify(payload)) + ')');
      }
      function teamsEntryFor(key) {
        for (var i = 0; i < $scope.teamEntries.length; i++) {
          if (String($scope.teamEntries[i].name).toLowerCase() === key) { return $scope.teamEntries[i]; }
        }
        return null;
      }
      // Every driver an admin may want to number: the list's, who is on the
      // server, and the cup's saved drivers.
      function teamsRebuildDrivers() {
        var byKey = {}, order = [];
        function add(name, online) {
          if (typeof name !== 'string' || !name) { return; }
          var key = name.toLowerCase();
          if (!byKey[key]) { byKey[key] = { key: key, name: name, online: false }; order.push(key); }
          if (online) { byKey[key].online = true; }
        }
        $scope.teamEntries.forEach(function (e) { add(e.name, false); });
        ($scope.everyDriver || []).forEach(function (d) { add(d.alias || d.name, true); });
        (($scope.cup && $scope.cup.roster) || []).forEach(function (e) { add(e.name, false); });
        teamsTyped.forEach(function (n) { add(n, false); });
        order.sort();
        var sig = order.map(function (k) { return k + (byKey[k].online ? '+' : ''); }).join('|');
        if (sig !== teamsDriversSig) {
          teamsDriversSig = sig;
          $scope.teamsDrivers = order.map(function (k) { return byKey[k]; });
        }
        // Seed each row's boxes from the server, unless the admin is mid-edit
        // (a box moves only when the server's value does).
        order.forEach(function (k) {
          var e = teamsEntryFor(k);
          var num = e && e.number ? String(e.number) : '';
          var team = e && e.team ? e.team : null;
          var stall = e && e.stall ? String(e.stall) : '';
          var color = e && typeof e.color === 'string' ? e.color : '';
          var now = num + '|' + team + '|' + stall + '|' + color;
          if (teamsSeen[k] !== now) {
            teamsSeen[k] = now;
            $scope.teamsUi.numbers[k] = num;
            $scope.teamsUi.teamOf[k] = team;
            $scope.teamsUi.stalls[k] = stall;
            $scope.teamsUi.colors[k] = color;
          }
        });
      }
      // From RaceManagerUpdate. An empty list may arrive as {} (Lua has one
      // kind of table): anything not a list is an empty one.
      function takeTeams(list) {
        $scope.teamsList = Array.isArray(list) ? list.filter(function (t) {
          return t && typeof t === 'object' && typeof t.id === 'number';
        }) : [];
      }
      function takeTeamEntries(adminList) {
        var entries = adminList && Array.isArray(adminList.entries) ? adminList.entries : [];
        $scope.teamEntries = entries.filter(function (e) { return e && typeof e.name === 'string'; });
        if (adminList && adminList.teams !== undefined) { takeTeams(adminList.teams); }
        teamsRebuildDrivers();
      }
      $scope.teamById = function (id) {
        for (var i = 0; i < $scope.teamsList.length; i++) {
          if ($scope.teamsList[i].id === id) { return $scope.teamsList[i]; }
        }
        return null;
      };
      $scope.teamsColorOk = function (c) { return TEAM_HEX.test(c || ''); };
      // A pit stall box: empty (none) or 1 to 99.
      function stallOk(v) {
        var t = String(v === undefined || v === null ? '' : v).trim();
        return t === '' || (/^[0-9]{1,2}$/.test(t) && parseInt(t, 10) >= 1);
      }
      $scope.teamsStallOk = function (v) { return stallOk(v); };
      $scope.teamsPickColor = function (c) { $scope.teamsUi.color = c; };
      $scope.teamsFormOk = function () {
        var u = $scope.teamsUi;
        var name = (u.name || '').trim(), short = (u.short || '').trim(), logo = (u.logo || '').trim();
        return name.length >= 1 && name.length <= 32 && /^[A-Za-z0-9]{2,4}$/.test(short)
          && TEAM_HEX.test(u.color || '') && (logo === '' || /^https?:\/\/\S+$/.test(logo))
          && stallOk(u.stall);
      };
      $scope.teamsEdit = function (t) {
        var u = $scope.teamsUi;
        u.editing = t.id; u.name = t.name; u.short = t.short; u.color = t.color || '#ff7a1a'; u.logo = t.logo || '';
        u.stall = t.stall ? String(t.stall) : '';
        u.removeAsk = null;
      };
      $scope.teamsCancelEdit = function () {
        var u = $scope.teamsUi;
        u.editing = null; u.name = ''; u.short = ''; u.logo = ''; u.stall = '';
      };
      $scope.teamsSave = function () {
        if (!$scope.teamsFormOk()) { return; }
        var u = $scope.teamsUi;
        var payload = { op: 'team', name: u.name.trim(), short: u.short.trim().toUpperCase(),
                        color: u.color.toLowerCase(), logo: (u.logo || '').trim(),
                        stall: String(u.stall || '').trim() };
        if (u.editing) { payload.id = u.editing; }
        teamsSend(payload);
        $scope.teamsCancelEdit();
      };
      $scope.teamsRemoveAsk = function (t) { $scope.teamsUi.removeAsk = t.id; };
      $scope.teamsRemoveCancel = function () { $scope.teamsUi.removeAsk = null; };
      $scope.teamsRemove = function (t) {
        $scope.teamsUi.removeAsk = null;
        if ($scope.teamsUi.editing === t.id) { $scope.teamsCancelEdit(); }
        teamsSend({ op: 'removeTeam', id: t.id });
      };
      // A driver's row: changed from what the server has?
      $scope.teamsDriverChanged = function (e) {
        var u = $scope.teamsUi;
        return ((u.numbers[e.key] || '') + '|' + (u.teamOf[e.key] || null) + '|'
          + String(u.stalls[e.key] || '').trim() + '|'
          + String(u.colors[e.key] || '').trim().toLowerCase()) !== teamsSeen[e.key];
      };
      // A driver's own color: empty (their team's) or #rrggbb.
      $scope.teamsDriverColorOk = function (e) {
        var c = String($scope.teamsUi.colors[e.key] || '').trim();
        return c === '' || TEAM_HEX.test(c);
      };
      // What the row's swatch shows: their own color, else their team's.
      $scope.teamsDriverSwatch = function (e) {
        var c = String($scope.teamsUi.colors[e.key] || '').trim();
        if (TEAM_HEX.test(c)) { return c; }
        var t = $scope.teamById($scope.teamsUi.teamOf[e.key]);
        return t && t.color ? t.color : 'transparent';
      };
      // The color dropdown on a driver's row: the palette, or back to the team's.
      $scope.teamsColorMenu = null;
      $scope.teamsColorMenuOpen = function (key) { return $scope.teamsColorMenu === key; };
      $scope.teamsToggleColorMenu = function (key) {
        $scope.teamsColorMenu = ($scope.teamsColorMenu === key) ? null : key;
        $scope.teamsOpenMenu = null;
        if ($scope.teamsColorMenu) { revealDropdown('.rm-teams .rm-layout-menu'); }
      };
      $scope.teamsPickDriverColor = function (e, c) {
        $scope.teamsUi.colors[e.key] = c || '';
        $scope.teamsColorMenu = null;
      };
      $scope.teamsNumberOk = function (e) { return /^[0-9]{0,3}$/.test(String($scope.teamsUi.numbers[e.key] || '')); };
      $scope.teamsDriverStallOk = function (e) { return stallOk($scope.teamsUi.stalls[e.key]); };
      $scope.teamsDriverSave = function (e) {
        if (!$scope.teamsNumberOk(e) || !$scope.teamsDriverStallOk(e) || !$scope.teamsDriverColorOk(e)) { return; }
        teamsSend({ op: 'entry', name: e.name, team: $scope.teamsUi.teamOf[e.key] || null,
                    number: String($scope.teamsUi.numbers[e.key] || ''),
                    stall: String($scope.teamsUi.stalls[e.key] || '').trim(),
                    color: String($scope.teamsUi.colors[e.key] || '').trim().toLowerCase() });
      };
      // The stall a driver gets from their team, for the row's placeholder.
      $scope.teamsTeamStall = function (e) {
        var t = $scope.teamById($scope.teamsUi.teamOf[e.key]);
        return t && t.stall ? String(t.stall) : '';
      };
      // A name typed in: for a driver who is not on the server or the roster.
      $scope.teamsAddDriver = function () {
        var name = ($scope.teamsUi.newName || '').trim();
        if (!name || name.length > 32) { return; }
        $scope.teamsUi.newName = '';
        if (teamsTyped.length < 50) { teamsTyped.push(name); }
        teamsRebuildDrivers();
      };
      // The team dropdown on a driver's row (one open at a time).
      $scope.teamsOpenMenu = null;
      $scope.teamsMenuOpen = function (key) { return $scope.teamsOpenMenu === key; };
      $scope.teamsToggleMenu = function (key) {
        $scope.teamsOpenMenu = ($scope.teamsOpenMenu === key) ? null : key;
        $scope.teamsColorMenu = null;
        if ($scope.teamsOpenMenu) { revealDropdown('.rm-teams .rm-layout-menu'); }
      };
      $scope.teamsPickTeam = function (e, t) {
        $scope.teamsUi.teamOf[e.key] = t ? t.id : null;
        $scope.teamsOpenMenu = null;
      };
      $scope.teamsTeamLabel = function (e) {
        var t = $scope.teamById($scope.teamsUi.teamOf[e.key]);
        return t ? t.short + ' · ' + t.name : 'No team';
      };

      // Places gained or lost since the lights. It sits alongside the gap rather
      // than in place of it: one says how the race has moved, the other how far
      // away it is.
      $scope.gridDelta = function (row) {
        if (!row || !row.gridPos || !row.position) { return ''; }
        if (row.status === 'dnf' || row.status === 'dsq') { return ''; }
        var d = row.gridPos - row.position;
        if (d === 0) { return ''; }
        return (d > 0 ? '+' : '') + d;
      };
      $scope.gridDeltaClass = function (row) {
        var d = $scope.gridDelta(row);
        if (!d) { return ''; }
        return d.charAt(0) === '+' ? 'rm-bc-gain' : 'rm-bc-loss';
      };
      // The lap the RACE is on, which is the leader's - the number a commentator
      // says out loud. Blank in qualifying, where there is no single lap count
      // the field shares.
      $scope.broadcastLap = function () {
        if (!$scope.raceOnBoard()) { return ''; }
        if ($scope.sessionKind === 'quali' || !$scope.bcRunning.length) { return ''; }
        var leader = $scope.bcRunning[0];
        if (!leader || !leader.currentLap) { return ''; }
        // Through the same two helpers the leaderboard counts on, so the number a
        // commentator reads out is the number on the board behind them. Saying
        // "lap 6 of 5" on stream is worse than saying it in a table.
        if ($scope.pacedRace() && leader.outLap) { return 'PACE'; }
        var total = $scope.raceLapTarget();
        var n = $scope.raceLapNumber(leader);
        return total ? (n + '/' + total) : String(n);
      };
