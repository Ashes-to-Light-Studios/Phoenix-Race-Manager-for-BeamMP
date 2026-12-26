      // ----------------------------------------------------------------
      // CUP / SERIES POINTS, mirrored from RM_CupUpdate. Read-only: the panel
      // renders the standings and sends edits; the server decides everything.
      // ----------------------------------------------------------------
      $scope.cup = {
        enabled: false,
        // A cup can EXIST while not scoring. Pausing clears `enabled` only, and
        // the panel used to be gated on that alone, which made a paused season
        // look exactly like no season at all.
        exists: false,
        name: '',
        round: 0,              // rounds scored so far; the next race is round + 1
        preset: '',            // key of the active preset, or 'custom'
        racePoints: [],        // position -> points; past the end scores nothing
        // Derbies score on a table of their own: a cup may be all races, all
        // derbies or a mixture, and lasting eight minutes in a banger is not
        // the same achievement as winning a ten-lap race.
        derbyPreset: '',
        derbyPoints: [],       // empty = derbies do not score
        // ...and drag gets a third. A ladder is a meeting rather than a race:
        // the winner made four passes and the driver knocked out first made
        // one, and what that is worth is a league's call.
        dragPreset: '',
        dragPoints: [],        // empty = drag racing does not score
        qualiPoints: [],       // empty = qualifying does not score
        // The preset and bonus lists come FROM the server rather than being
        // duplicated here, so adding a bonus or a preset later needs no change
        // in this file at all.
        presets: [],           // [{ key, label }]
        bonuses: [],           // [{ key, label, value }]
        fastestLapRequiresFinish: true,
        // What a DNF is worth: 'none' | 'classified' | 'held'.
        dnfScoring: 'none',
        pendingQuali: 0,       // drivers holding quali points for the next race
        // The saved drivers, and who is connected right now. A guest is paired
        // up by hand (a guest name is random per join); a logged-in player once
        // paired is recognized on join by their BeamMP account (`linked`).
        roster: [],            // [{ id, name, guest, provisional, boundPid, linked }]
        connected: [],         // [{ pid, guest, alias, entryId, isGuest, away }]
        standings: []          // [{ pos, name, rounds, racePts, ..., total }]
      };
      // Dot rule (ng-if). `points` and `quali` are edit buffers, re-seeded only
      // when not mid-edit (cupSeedEditors).
      $scope.cupUi = {
        name: '',
        // Name typed into "Save as". Initialized here so the object owns it
        // before any child scope can shadow it.
        saveName: '',
        preset: '',
        derbyPreset: '',
        dragPreset: '',
        points: [],
        derby: [],
        drag: [],
        quali: [],
        bonus: {},
        confirmReset: false,
        showScoring: false,
        showDrivers: false,
        // Which roster entry each connected driver is about to be assigned to,
        // keyed by pid. Bound through cupUi so the ng-if panel cannot shadow it.
        bindTo: {},
        // Which driver's adjustment panel is open, and what is being typed into
        // it. One at a time: an inline editor per standings row would put a
        // text box on every line of the table.
        adjustFor: null,       // entryId, or null
        adjustDelta: '',
        adjustReason: '',
        // Which standings table is on screen: three narrow ones fit a HUD.
        view: 'combined'       // combined | race | derby
      };
      // How many positions the editor offers. Long enough for any grid this mod
      // can hold and short enough to stay one screen; a position past the end of
      // the table scores nothing, which is what makes a shorter table legal.
      var CUP_EDIT_POSITIONS = 24;
      $scope.cupPositions = [];
      for (var cupPos = 1; cupPos <= CUP_EDIT_POSITIONS; cupPos++) {
        $scope.cupPositions.push(cupPos);
      }

      // True while a table the admin has typed differs from the server's, which
      // is what the Apply button keys off - and what stops a rebroadcast from
      // overwriting an edit in progress.
      function cupTableDiffers(buffer, authoritative) {
        for (var i = 0; i < CUP_EDIT_POSITIONS; i++) {
          var typed = Number(buffer[i] || 0);
          var live  = Number(authoritative[i] || 0);
          if (typed !== live) { return true; }
        }
        return false;
      }
      // "Differs from the server", for the Apply buttons; an unseeded buffer is
      // clean.
      $scope.cupPointsDirty = function () {
        return cupTableDiffers($scope.cupUi.points, $scope.cup.racePoints);
      };
      $scope.cupDerbyDirty = function () {
        return cupTableDiffers($scope.cupUi.derby, $scope.cup.derbyPoints);
      };
      $scope.cupDragDirty = function () {
        return cupTableDiffers($scope.cupUi.drag, $scope.cup.dragPoints);
      };
      $scope.cupQualiDirty = function () {
        return cupTableDiffers($scope.cupUi.quali, $scope.cup.qualiPoints);
      };

      // What the server last said for each table. A buffer differing from the
      // server is either typing (leave it) or a server change such as Load (the
      // boxes MUST follow); remembering the last value tells the two apart.
      var cupSeen = { race: null, derby: null, drag: null, quali: null,
                      bonus: null, preset: null, derbyPreset: null,
                      dragPreset: null };

      function cupSig(list) { return (list || []).join(','); }
      function cupBonusSig(list) {
        var parts = [];
        for (var i = 0; i < (list || []).length; i++) {
          parts.push(list[i].key + ':' + list[i].value);
        }
        return parts.join(',');
      }

      function cupFill(buffer, source) {
        for (var i = 0; i < CUP_EDIT_POSITIONS; i++) {
          buffer[i] = Number(source[i] || 0);
        }
      }

      // Called on every cup broadcast.
      function cupSeedEditors() {
        var sig;

        sig = cupSig($scope.cup.racePoints);
        if (cupSeen.race !== sig) {
          cupFill($scope.cupUi.points, $scope.cup.racePoints); cupSeen.race = sig;
          // The typed line follows the buffer whenever the SERVER reseeds it,
          // or a preset load would fill the boxes and leave the line showing
          // the table before it.
          $scope.cupSyncLine('race');
        }

        sig = cupSig($scope.cup.derbyPoints);
        if (cupSeen.derby !== sig) {
          cupFill($scope.cupUi.derby, $scope.cup.derbyPoints); cupSeen.derby = sig;
          $scope.cupSyncLine('derby');
        }

        sig = cupSig($scope.cup.dragPoints);
        if (cupSeen.drag !== sig) {
          cupFill($scope.cupUi.drag, $scope.cup.dragPoints); cupSeen.drag = sig;
          $scope.cupSyncLine('drag');
        }

        sig = cupSig($scope.cup.qualiPoints);
        if (cupSeen.quali !== sig) {
          cupFill($scope.cupUi.quali, $scope.cup.qualiPoints); cupSeen.quali = sig;
          $scope.cupSyncLine('quali');
        }

        sig = cupBonusSig($scope.cup.bonuses);
        if (cupSeen.bonus !== sig) {
          for (var i = 0; i < $scope.cup.bonuses.length; i++) {
            $scope.cupUi.bonus[$scope.cup.bonuses[i].key] =
              Number($scope.cup.bonuses[i].value || 0);
          }
          cupSeen.bonus = sig;
        }

        // The pending dropdown pick follows the same rule: a race being scored
        // must not throw away a preset somebody has chosen but not loaded yet.
        if (cupSeen.preset !== $scope.cup.preset) {
          $scope.cupUi.preset = $scope.cup.preset;
          cupSeen.preset = $scope.cup.preset;
        }
        if (cupSeen.derbyPreset !== $scope.cup.derbyPreset) {
          $scope.cupUi.derbyPreset = $scope.cup.derbyPreset;
          cupSeen.derbyPreset = $scope.cup.derbyPreset;
        }
        if (cupSeen.dragPreset !== $scope.cup.dragPreset) {
          $scope.cupUi.dragPreset = $scope.cup.dragPreset;
          cupSeen.dragPreset = $scope.cup.dragPreset;
        }
      }

      // Take the server's next answer for one table, discarding the box: loading
      // an already-active preset leaves the server value unchanged.
      function cupExpectReseed(which) { cupSeen[which] = null; }

      // Cup dropdowns: DOM menus, not <select> (see the layout picker). One flag
      // keyed by name, so one menu is open: 'race', 'derby' or 'bind:<pid>'.
      $scope.cupOpenMenu = null;
      $scope.cupMenuOpen = function (key) { return $scope.cupOpenMenu === key; };
      $scope.cupToggleMenu = function (key) {
        $scope.cupOpenMenu = ($scope.cupOpenMenu === key) ? null : key;
        if ($scope.cupOpenMenu) { revealDropdown('.rm-cup .rm-layout-menu'); }
      };
      $scope.cupPickPreset = function (which, preset) {
        if (which === 'derby')     { $scope.cupUi.derbyPreset = preset.key; }
        else if (which === 'drag') { $scope.cupUi.dragPreset = preset.key; }
        else { $scope.cupUi.preset = preset.key; }
        $scope.cupOpenMenu = null;
      };
      // Picking a driver only fills the box; Assign commits it. Assigning
      // merges a placeholder's points into the driver and retires it, which is
      // not something a stray click should be able to do.
      $scope.cupPickEntry = function (conn, entry) {
        $scope.cupUi.bindTo[conn.pid] = entry.id;
        $scope.cupOpenMenu = null;
      };
      // A logged-in player's unnamed entry carries their own BeamMP name and
      // follows their account, so it is not a placeholder to the admin. It stays
      // provisional on the server so assigning them still merges its points.
      $scope.isPlaceholder = function (e) {
        return !!e && e.provisional && !e.linked;
      };
      $scope.cupBindLabel = function (conn) {
        var id = $scope.cupUi.bindTo[conn.pid];
        if (!id) { return 'pick a driver…'; }
        for (var i = 0; i < $scope.cup.roster.length; i++) {
          if ($scope.cup.roster[i].id === id) {
            var e = $scope.cup.roster[i];
            return $scope.isPlaceholder(e) ? (e.name + ' (placeholder)') : e.name;
          }
        }
        return 'pick a driver…';
      };

      function cupLabelFor(key) {
        for (var i = 0; i < $scope.cup.presets.length; i++) {
          if ($scope.cup.presets[i].key === key) { return $scope.cup.presets[i].label; }
        }
        return 'Custom';
      }
      // *Label(): what the server scores with (the summary line).
      // *Pick():  what the dropdown has chosen (its closed box).
      $scope.cupPresetLabel = function () { return cupLabelFor($scope.cup.preset); };
      $scope.cupDerbyPresetLabel = function () { return cupLabelFor($scope.cup.derbyPreset); };
      $scope.cupPresetPick = function () {
        return cupLabelFor($scope.cupUi.preset || $scope.cup.preset);
      };
      $scope.cupDerbyPresetPick = function () {
        return cupLabelFor($scope.cupUi.derbyPreset || $scope.cup.derbyPreset);
      };
      $scope.cupDragPresetPick = function () {
        return cupLabelFor($scope.cupUi.dragPreset || $scope.cup.dragPreset);
      };
      // How deep each table actually pays, which is the one number an admin
      // needs to sanity-check a preset against their field size.
      $scope.cupScoringDepth = function () { return $scope.cup.racePoints.length; };
      $scope.cupDerbyDepth = function () { return $scope.cup.derbyPoints.length; };
      $scope.cupQualiEnabled = function () { return $scope.cup.qualiPoints.length > 0; };
      $scope.cupDerbyEnabled = function () { return $scope.cup.derbyPoints.length > 0; };
      $scope.cupDragEnabled = function () { return $scope.cup.dragPoints.length > 0; };
      $scope.cupNextRound = function () { return ($scope.cup.round || 0) + 1; };

      // Bonus rows for one discipline, so the panel can file them under the
      // table they belong to. The server says which is which; nothing here
      // knows what an individual bonus means.
      $scope.cupBonusesFor = function (kind) {
        var out = [];
        for (var i = 0; i < $scope.cup.bonuses.length; i++) {
          if ($scope.cup.bonuses[i].kind === kind) { out.push($scope.cup.bonuses[i]); }
        }
        return out;
      };

      // Which standings table, and its sort: the numbers and positions are the
      // server's.
      $scope.cupSetView = function (v) { $scope.cupUi.view = v; };
      $scope.cupIsView = function (v) { return $scope.cupUi.view === v; };
      // Has this cup actually seen this kind of event? A cup of nothing but
      // races has no reason to offer a derby table, and vice versa -- and a
      // discipline that has never run gets no column and no tab.
      $scope.cupHasRaces = function () {
        for (var i = 0; i < $scope.cup.standings.length; i++) {
          if ($scope.cup.standings[i].raceRounds > 0) { return true; }
        }
        return false;
      };
      $scope.cupHasDerbies = function () {
        for (var i = 0; i < $scope.cup.standings.length; i++) {
          if ($scope.cup.standings[i].derbyRounds > 0) { return true; }
        }
        return false;
      };
      $scope.cupHasDrags = function () {
        for (var i = 0; i < $scope.cup.standings.length; i++) {
          if ($scope.cup.standings[i].dragRounds > 0) { return true; }
        }
        return false;
      };
      // More than one discipline has run (any two of the three), so the standings
      // need per-discipline columns.
      $scope.cupIsMixed = function () {
        var kinds = 0;
        if ($scope.cupHasRaces()) { kinds++; }
        if ($scope.cupHasDerbies()) { kinds++; }
        if ($scope.cupHasDrags()) { kinds++; }
        return kinds > 1;
      };

      $scope.cupStart = function () {
        bngApi.engineLua('raceManager.cupStart("'
          + String($scope.cupUi.name || '').replace(/"/g, '') + '")');
        $scope.cupUi.confirmReset = false;
        $scope.cupUi.confirmReplace = false;
      };
      $scope.cupSetEnabled = function (on) {
        bngApi.engineLua('raceManager.cupSetEnabled(' + (!!on) + ')');
      };
      $scope.cupToggleEnabled = function () { $scope.cupSetEnabled(!$scope.cup.enabled); };
      // Two presses: one would destroy a season (starting over a paused cup is a
      // delete too). Behind a dot for the ng-if child scope.
      $scope.cupAskReplace = function () { $scope.cupUi.confirmReplace = true; };
      $scope.cupCancelReplace = function () { $scope.cupUi.confirmReplace = false; };
      $scope.cupAskReset = function () { $scope.cupUi.confirmReset = true; };
      $scope.cupCancelReset = function () { $scope.cupUi.confirmReset = false; };
      $scope.cupReset = function () {
        bngApi.engineLua('raceManager.cupReset()');
        $scope.cupUi.confirmReset = false;
      };
      // A saved preset's key is another admin's typing, and the server
      // preselects it here: through luaStr, or a quote in it runs on Load.
      $scope.cupApplyPreset = function () {
        if (!$scope.cupUi.preset) { return; }
        cupExpectReseed('race');
        bngApi.engineLua('raceManager.cupSetPreset(' + luaStr($scope.cupUi.preset) + ', "race")');
      };
      $scope.cupApplyDerbyPreset = function () {
        if (!$scope.cupUi.derbyPreset) { return; }
        cupExpectReseed('derby');
        bngApi.engineLua('raceManager.cupSetPreset(' + luaStr($scope.cupUi.derbyPreset) + ', "derby")');
      };
      $scope.cupApplyDragPreset = function () {
        if (!$scope.cupUi.dragPreset) { return; }
        cupExpectReseed('drag');
        bngApi.engineLua('raceManager.cupSetPreset(' + luaStr($scope.cupUi.dragPreset) + ', "drag")');
      };
      // Save the race table as a named system, in the SAME picker as the built-ins
      // (the server flags its own for Delete). The name is on cupUi: a bare
      // ng-model in the ng-if child scope would leave Save sending nothing.
      $scope.cupSavePreset = function () {
        var name = ($scope.cupUi.saveName || '').trim();
        if (!name) { return; }
        cupExpectReseed('race');
        bngApi.engineLua('raceManager.cupSavePreset(' + luaStr(name) + ')');
        $scope.cupUi.saveName = '';
      };
      // Only the saved ones can go. The picker carries the flag from the server
      // so the button is absent on a built-in rather than refused after a click.
      $scope.cupSelectedIsSaved = function () {
        var list = $scope.cup.presets || [];
        for (var i = 0; i < list.length; i++) {
          if (list[i].key === $scope.cupUi.preset) { return list[i].saved === true; }
        }
        return false;
      };
      $scope.cupDeletePreset = function () {
        if (!$scope.cupSelectedIsSaved()) { return; }
        bngApi.engineLua('raceManager.cupDeletePreset(' + luaStr($scope.cupUi.preset) + ')');
      };

      $scope.cupToggleScoring = function () {
        $scope.cupUi.showScoring = !$scope.cupUi.showScoring;
      };

      // A points table crosses to Lua as a comma-separated string (the bridge
      // parses it). Trailing zeroes are dropped: past the end scores nothing.
      function cupCsv(buffer) {
        var out = [];
        for (var i = 0; i < CUP_EDIT_POSITIONS; i++) {
          out.push(Math.max(0, Math.floor(Number(buffer[i]) || 0)));
        }
        while (out.length > 0 && out[out.length - 1] === 0) { out.pop(); }
        return out.join(',');
      }
      // ------------------------------------------------------------------
      // Typing a table instead of nudging twenty-four spinners
      // ------------------------------------------------------------------
      // Type a table as one line instead of twenty-four spinners. The line and
      // the boxes are the SAME buffer both ways; it is cupCsv's format, shown.
      function cupParseCsv(text, buffer) {
        var parts = String(text || '').split(/[^0-9]+/);
        var n = 0;
        for (var i = 0; i < parts.length && n < CUP_EDIT_POSITIONS; i++) {
          if (parts[i] !== '') { buffer[n++] = Math.min(9999, Math.floor(Number(parts[i]))); }
        }
        // Past the typed line scores nothing, or a longer old tail would pay
        // points nobody entered.
        while (n < CUP_EDIT_POSITIONS) { buffer[n++] = 0; }
      }

      // Split out so the three tables share one implementation rather than
      // three that drift. `which` names the buffer and the label only.
      var CUP_TABLES = { race: 'points', derby: 'derby', drag: 'drag',
                         quali: 'quali' };
      $scope.cupLine = { race: '', derby: '', drag: '', quali: '' };

      // Rebuild the visible line from the buffer. Called whenever a spinner
      // moves and whenever the server reseeds a table.
      $scope.cupSyncLine = function (which) {
        var buf = $scope.cupUi[CUP_TABLES[which]];
        $scope.cupLine[which] = cupCsv(buf);
      };
      $scope.cupLineChanged = function (which) {
        cupParseCsv($scope.cupLine[which], $scope.cupUi[CUP_TABLES[which]]);
      };
      // Every position to zero, in one press. The Apply button next to it is
      // what commits it, so a mis-click costs nothing until it is confirmed.
      $scope.cupClearTable = function (which) {
        var buf = $scope.cupUi[CUP_TABLES[which]];
        for (var i = 0; i < CUP_EDIT_POSITIONS; i++) { buf[i] = 0; }
        $scope.cupSyncLine(which);
      };
      // Qualifying and the derby, filled from the race table. A cup that pays
      // the same for a derby as for a race is a normal thing to want and was
      // twenty-four boxes of retyping.
      $scope.cupCopyFromRace = function (which) {
        if (which === 'race') { return; }
        var src = $scope.cupUi.points, dst = $scope.cupUi[CUP_TABLES[which]];
        for (var i = 0; i < CUP_EDIT_POSITIONS; i++) { dst[i] = Math.floor(Number(src[i]) || 0); }
        $scope.cupSyncLine(which);
      };
      $scope.cupTableEmpty = function (which) {
        var buf = $scope.cupUi[CUP_TABLES[which]];
        for (var i = 0; i < CUP_EDIT_POSITIONS; i++) {
          if (Math.floor(Number(buf[i]) || 0) > 0) { return false; }
        }
        return true;
      };

      $scope.cupApplyPoints = function () {
        bngApi.engineLua('raceManager.cupSetRacePoints("' + cupCsv($scope.cupUi.points) + '")');
      };
      $scope.cupApplyDerby = function () {
        bngApi.engineLua('raceManager.cupSetDerbyPoints("' + cupCsv($scope.cupUi.derby) + '")');
      };
      $scope.cupDisableDerby = function () {
        cupExpectReseed('derby');
        bngApi.engineLua('raceManager.cupSetDerbyPoints("")');
      };
      $scope.cupApplyDrag = function () {
        bngApi.engineLua('raceManager.cupSetDragPoints("' + cupCsv($scope.cupUi.drag) + '")');
      };
      $scope.cupDisableDrag = function () {
        cupExpectReseed('drag');
        bngApi.engineLua('raceManager.cupSetDragPoints("")');
      };
      $scope.cupApplyQuali = function () {
        bngApi.engineLua('raceManager.cupSetQualiPoints("' + cupCsv($scope.cupUi.quali) + '")');
      };
      // One Apply per bonus row; the rows come from the server's registry.
      $scope.cupApplyBonus = function (row) {
        if (!row) { return; }
        var value = Math.max(0, Math.floor(Number($scope.cupUi.bonus[row.key]) || 0));
        bngApi.engineLua('raceManager.cupSetBonus(' + luaStr(row.key) + ', ' + value + ')');
      };
      $scope.cupBonusRowDirty = function (row) {
        if (!row) { return false; }
        return Number($scope.cupUi.bonus[row.key] || 0) !== Number(row.value || 0);
      };
      // --- Driver identity -------------------------------------------------
      // Assigning a connection to a saved driver: an admin decision, since guest
      // names are random per join. A logged-in player's account is remembered.
      $scope.cupToggleDrivers = function () {
        $scope.cupUi.showDrivers = !$scope.cupUi.showDrivers;
      };
      // The saved driver a connection is currently racing as, or null.
      $scope.cupEntryOf = function (conn) {
        for (var i = 0; i < $scope.cup.roster.length; i++) {
          if ($scope.cup.roster[i].id === conn.entryId) { return $scope.cup.roster[i]; }
        }
        return null;
      };
      // Entries free to assign (plus the driver's own, for the dropdown).
      // `boundPid == null`, NOT `!boundPid`: BeamMP ids start at 0.
      $scope.cupFreeEntries = function (conn) {
        var out = [];
        for (var i = 0; i < $scope.cup.roster.length; i++) {
          var e = $scope.cup.roster[i];
          if (e.boundPid == null || e.boundPid === conn.pid) { out.push(e); }
        }
        return out;
      };
      // What to show beside a connection: the driver they are assigned to. A
      // placeholder has no display name of its own, so the entry name is the
      // only honest thing to show.
      $scope.cupConnLabel = function (conn) {
        var e = $scope.cupEntryOf(conn);
        if (!e) { return null; }
        return $scope.isPlaceholder(e) ? (e.name + ' (placeholder)') : e.name;
      };
      $scope.cupApplyBind = function (conn) {
        var id = Number($scope.cupUi.bindTo[conn.pid] || 0);
        bngApi.engineLua('raceManager.cupBindDriver(' + conn.pid + ', ' + id + ')');
      };
      $scope.cupUnbind = function (conn) {
        bngApi.engineLua('raceManager.cupBindDriver(' + conn.pid + ', 0)');
      };
      // --- Display Names: bind to a saved driver -------------------------
      // Offers the roster directly instead of retyping a name exactly. The race
      // rows carry no binding, so the cup broadcast's view of the connection is
      // used.
      function aliasConn(row) {
        if (!row) { return null; }
        for (var i = 0; i < $scope.cup.connected.length; i++) {
          if ($scope.cup.connected[i].pid === row.id) { return $scope.cup.connected[i]; }
        }
        return null;
      }
      $scope.aliasMenuOpen = function (row) {
        return $scope.cupOpenMenu === ('alias:' + (row && row.id));
      };
      $scope.aliasToggleMenu = function (row) {
        var key = 'alias:' + row.id;
        $scope.cupOpenMenu = ($scope.cupOpenMenu === key) ? null : key;
        // Its own selector: cupToggleMenu reveals inside .rm-cup, which never
        // matches this panel.
        if ($scope.cupOpenMenu) { revealDropdown('.rm-alias .rm-layout-menu'); }
      };
      // Saved drivers this connection may be given: free, or already theirs.
      // Evaluated only while the menu is open, which is what keeps it off the
      // digest for every row on the server.
      $scope.aliasRosterFree = function (row) {
        var conn = aliasConn(row);
        return conn ? $scope.cupFreeEntries(conn) : [];
      };
      // The saved driver they are currently racing as, or null.
      $scope.aliasBoundName = function (row) {
        var conn = aliasConn(row);
        return conn ? $scope.cupConnLabel(conn) : null;
      };
      $scope.aliasBindTo = function (row, e) {
        $scope.cupOpenMenu = null;
        if (!row || !e) { return; }
        bngApi.engineLua('raceManager.cupBindDriver(' + row.id + ', ' + e.id + ')');
      };
      $scope.aliasUnbind = function (row) {
        $scope.cupOpenMenu = null;
        if (!row) { return; }
        bngApi.engineLua('raceManager.cupBindDriver(' + row.id + ', 0)');
      };
      // Add a driver who is not here. The server owns the naming rules and
      // answers on RM_AliasResult, so this sends and lets the reply speak.
      $scope.rosterAdd = function () {
        var name = ($scope.aliasUi.newName || '').trim();
        if (!name) { return; }
        bngApi.engineLua('raceManager.rosterAdd(' + luaStr(name) + ')');
        $scope.aliasUi.newName = '';
      };
      // Roster entries nobody on the server is currently assigned to. Shown so
      // an admin can see the list they typed in and prune it, and so a name
      // that is already taken does not look missing.
      $scope.rosterUnclaimed = function () {
        var out = [];
        for (var i = 0; i < $scope.cup.roster.length; i++) {
          if ($scope.cup.roster[i].boundPid == null) { out.push($scope.cup.roster[i]); }
        }
        return out;
      };
      $scope.rosterForget = function (entry) {
        bngApi.engineLua('raceManager.cupForgetDriver(' + entry.id + ')');
      };

      $scope.cupForgetDriver = function (entry) {
        bngApi.engineLua('raceManager.cupForgetDriver(' + entry.id + ')');
      };
      // The list has drivers who have left in it too, until the next grid.
      $scope.cupHere = function () {
        var n = 0;
        $scope.cup.connected.forEach(function (c) { if (!c.away) { n++; } });
        return n;
      };
      // Connections nobody has identified yet -- unassigned, or parked on a
      // placeholder. Both mean the same thing to an admin: their points are
      // being kept somewhere that is not a real driver.
      $scope.cupUnclaimed = function () {
        var n = 0;
        for (var i = 0; i < $scope.cup.connected.length; i++) {
          var e = $scope.cupEntryOf($scope.cup.connected[i]);
          if (!e || $scope.isPlaceholder(e)) { n++; }
        }
        return n;
      };

      // --- Manual adjustments ---------------------------------------------
      // Correcting a cup by hand. The ledger lives on the server; this only
      // opens an editor for one driver at a time and posts what was typed.
      $scope.cupOpenAdjust = function (row) {
        $scope.cupUi.adjustFor = ($scope.cupUi.adjustFor === row.entryId) ? null : row.entryId;
        $scope.cupUi.adjustDelta = '';
        $scope.cupUi.adjustReason = '';
      };
      $scope.cupAdjustOpen = function (row) {
        return $scope.cupUi.adjustFor === row.entryId;
      };
      $scope.cupAdjustValid = function () {
        var d = Number($scope.cupUi.adjustDelta);
        return !!d && isFinite(d);
      };
      $scope.cupApplyAdjust = function (row) {
        if (!$scope.cupAdjustValid()) { return; }
        var delta = Math.round(Number($scope.cupUi.adjustDelta));
        var reason = String($scope.cupUi.adjustReason || '').replace(/["\\]/g, '');
        bngApi.engineLua('raceManager.cupAdjust(' + row.entryId + ', ' + delta
          + ', "' + reason + '")');
        $scope.cupUi.adjustDelta = '';
        $scope.cupUi.adjustReason = '';
      };
      // Convenience for the common case: a flat penalty or credit with the
      // reason still typed in the box.
      $scope.cupQuickAdjust = function (row, delta) {
        var reason = String($scope.cupUi.adjustReason || '').replace(/["\\]/g, '');
        bngApi.engineLua('raceManager.cupAdjust(' + row.entryId + ', ' + delta
          + ', "' + reason + '")');
      };
      $scope.cupRemoveAdjust = function (row, index) {
        // The ledger is 1-based on the server (a Lua array); ng-repeat is 0-based.
        bngApi.engineLua('raceManager.cupRemoveAdjust(' + row.entryId + ', ' + (index + 1) + ')');
      };

      $scope.cupToggleFlRule = function () {
        bngApi.engineLua('raceManager.cupSetFastestLapRule('
          + (!$scope.cup.fastestLapRequiresFinish) + ')');
      };
      $scope.cupSetDnfScoring = function (mode) {
        bngApi.engineLua('raceManager.cupSetDnfScoring("' + mode + '")');
      };
      $scope.cupDnfIs = function (mode) { return $scope.cup.dnfScoring === mode; };
      // Hit points in the cup: a column only once somebody has some.
      $scope.cupHitsOn = function () {
        return $scope.cup.standings.some(function (s) { return s.raceHitPts > 0; });
      };
      // Turning qualifying points off is sending an EMPTY table, not a separate
      // flag: on the server the presence of a table is the switch, so there is
      // only one thing that can be true and nothing to keep in step.
      $scope.cupDisableQuali = function () {
        cupExpectReseed('quali');
        bngApi.engineLua('raceManager.cupSetQualiPoints("")');
      };
