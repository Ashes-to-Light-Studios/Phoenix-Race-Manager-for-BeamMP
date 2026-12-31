      // ----------------------------------------------------------------
      // Admin panel tabs
      // ----------------------------------------------------------------
      // One panel at a time (.rm-root is overflow:hidden), in ONE tab row; `mode`
      // is derived from the tab. A WHITELIST: an unknown tab falls back to Race,
      // so a new tab is TWO edits, the button and this. Qualifying and Grid are
      // groups in Race now; a remembered 'quali' or 'grid' opens Race.
      var TABS = { race: true, track: true, garage: true,
                   cup: true, loop: true, bots: true, teams: true, derby: true, drag: true, admin: true };
      var DEFAULT_TAB = 'race';

      // The mode a tab puts the panel in. Derby and drag swap the board (`drivers`
      // still holds the last race); everything else is a race.
      var TAB_MODE = { derby: 'derby', drag: 'drag' };

      function tabOf(value) { return TABS[value] ? value : DEFAULT_TAB; }
      function modeForTab(tab) { return TAB_MODE[tab] || 'race'; }

      // Persisted so an admin returns to the panel they were working in. One
      // key now, not one per mode: there is one row to remember a place in.
      $scope.adminTab = tabOf(loadPref('adminTab', DEFAULT_TAB));
      $scope.mode = modeForTab($scope.adminTab);
      $scope.isMode = function (mode) { return $scope.mode === mode; };
      $scope.isAdminTab = function (tab) { return $scope.adminTab === tab; };

      // ------------------------------------------------------------------
      // The menu bar
      // ------------------------------------------------------------------
      // menu.open: null, 'tab' (adminTab), or a shared panel ('practice',
      // 'records', 'laps', 'feed', 'cup', 'garage', 'maps'); menu.group is the open dropdown. Not
      // remembered: the board is what to come back to.
      $scope.menu = { open: null, group: null };
      var TAB_TITLES = { race: 'Race rules',
                         track: 'Track', garage: 'Garage List', cup: 'Cup', loop: 'Event loop', bots: 'AI drivers', teams: 'Teams and numbers',
                         derby: 'Demo Derby', drag: 'Drag racing', admin: 'Admin' };
      var PANEL_TITLES = { practice: 'Practice', records: 'Lap records', laps: 'Laps',
                           feed: 'Broadcast feed',
                           cup: 'Cup standings', garage: 'Garage', maps: 'Map vote' };
      // STILL THERE TO SHOW. A panel can go away while open: a vote starts, the
      // cup is switched off, the admin logs out. Without this the board stays
      // hidden behind an empty panel.
      function menuAvailable(name) {
        switch (name) {
          case 'tab':      return $scope.isAdmin;
          case 'practice': return $scope.canPractice() || !!$scope.practice || !!$scope.practiceComplete;
          case 'records':  return true;
          case 'laps':     return true;
          case 'feed':     return true;
          case 'cup':      return !$scope.isAdmin && !!$scope.cup.enabled;
          case 'garage':   return !$scope.isAdmin && $scope.garageSpawnable.length > 0;
          case 'maps':     return !$scope.isAdmin && !!$scope.maps.voting && !$scope.maps.vote;
        }
        return false;
      }
      $scope.menuShowing = function () {
        var m = $scope.menu.open;
        return !!m && menuAvailable(m) && !$scope.minimalMode() && !$scope.broadcastMode();
      };
      $scope.menuIsTab = function (tab) {
        return $scope.menu.open === 'tab' && $scope.adminTab === tab;
      };
      $scope.menuTitle = function () {
        return $scope.menu.open === 'tab' ? (TAB_TITLES[$scope.adminTab] || '')
          : (PANEL_TITLES[$scope.menu.open] || '');
      };
      $scope.menuToggleGroup = function (g) {
        $scope.menu.group = $scope.menu.group === g ? null : g;
      };
      // An admin tab. Pressing the open one again closes it.
      $scope.menuTab = function (tab) {
        $scope.menu.group = null;
        if ($scope.menuIsTab(tab)) { $scope.menuClose(); return; }
        var was = $scope.adminTab;
        $scope.menu.open = 'tab';
        $scope.selectAdminTab(tab);
        // Reopening the same tab is not a tab change, but its panel is new: the
        // preview canvas, the editor flag and the pulls all need doing again.
        if ($scope.adminTab === was) { afterTabChange(); }
      };
      $scope.menuPanel = function (name) {
        $scope.menu.group = null;
        if ($scope.menu.open === name) { $scope.menuClose(); return; }
        $scope.menu.open = name;
        // Each of these was a collapsed section that asked for its data as it
        // opened. They open with the panel now, and still ask.
        if (name === 'records') {
          $scope.recordsUi.open = true;
          $scope.recordsUi.menu = false;
          $scope.recordsRequest($scope.records.layout);
        } else if (name === 'laps') {
          lapsOpen();
        } else if (name === 'garage') {
          $scope.garagePickUi.open = true;
        } else if (name === 'maps') {
          $scope.mapsUi.driverOpen = true;
          $scope.mapsRefresh();
        } else if (name === 'feed') {
          bngApi.engineLua('raceManager.feedStatus()');
        }
        pushEditorOpen();
      };
      $scope.menuClose = function () {
        $scope.menu.open = null;
        $scope.menu.group = null;
        $scope.recordsUi.open = false;
        lapsStop();
        pushEditorOpen();
      };
      // A session going live puts the board back, unless an admin pinned the
      // panel with Keep open (autoSlim off). A driver's HUD takes over anyway,
      // so theirs always closes.
      function menuSessionEdge() {
        // Full panel was for the session that is over.
        if (!$scope.sessionLive()) { $scope.wheelUi.full = $scope.wheelUi.end = false; }
        if (!$scope.menu.open || !$scope.sessionLive()) { return; }
        if ($scope.isAdmin && !$scope.autoSlim) { return; }
        $scope.menuClose();
      }

      // ------------------------------------------------------------------
      // The Layouts menu
      // ------------------------------------------------------------------
      // Every saved track, strip and arena on this map, by kind. A dropdown, not
      // a panel: the board stays up and no editor opens, so loading never swaps
      // in the authoring visuals. A row loads for everyone.
      $scope.layoutKinds = [
        { key: 'race',  label: 'Race' },
        { key: 'p2p',   label: 'P2P' },
        { key: 'arena', label: 'Arenas' },
        { key: 'drag',  label: 'Drag Strip' }
      ];
      // Rebuilt when a list arrives, never per digest: ng-repeat over fresh rows
      // every digest never settles.
      $scope.layoutMenu = { race: [], p2p: [], arena: [], drag: [] };
      // What the server is on, for the LOADED tag. '' is nothing.
      $scope.loadedLayout = '';
      $scope.loadedArena  = '';
      var KIND_MODE = { race: 'race', p2p: 'race', drag: 'drag', arena: 'derby' };

      function plural(n, word) { return n + ' ' + word + (n === 1 ? '' : 's'); }
      function trackFacts(l, kind) {
        var gates = toArray(l.checkpoints).length;
        var grid  = toArray(l.startPositions).length;
        var out = kind === 'drag' ? [plural(grid, 'lane'), plural(gates, 'gate')]
                                  : [plural(gates, 'gate')];
        if (kind !== 'drag' && grid) { out.push(grid + ' grid'); }
        if (toArray(l.joker).length) { out.push('joker'); }
        if (toArray(l.pits).length) { out.push('pits'); }
        return out.join(', ');
      }
      function arenaFacts(a) {
        var out = [a.boundaryMode === 'rect' ? 'rectangle'
                                             : plural(toArray(a.boundary).length, 'marker')];
        var slots = toArray(a.startPositions).length;
        if (slots) { out.push(plural(slots, 'slot')); }
        return out.join(', ');
      }
      function rebuildLayoutMenu() {
        var m = { race: [], p2p: [], arena: [], drag: [] };
        $scope.layouts.forEach(function (l) {
          var kind = l.pointToPoint !== true ? 'race' : (l.drag === true ? 'drag' : 'p2p');
          m[kind].push({ kind: kind, name: l.name, facts: trackFacts(l, kind),
                         practice: l.practice === true });
        });
        $scope.derbyLayouts.forEach(function (a) {
          m.arena.push({ kind: 'arena', name: a.name, facts: arenaFacts(a) });
        });
        $scope.layoutMenu = m;
      }
      $scope.layoutCount = function () {
        return $scope.layouts.length + $scope.derbyLayouts.length;
      };
      $scope.isLoadedRow = function (r) {
        var on = r.kind === 'arena' ? $scope.loadedArena : $scope.loadedLayout;
        return !!on && on.toLowerCase() === r.name.toLowerCase();
      };
      // Why a row cannot load now, '' when it can. A live session of any kind
      // refuses them all: the panel would change mode under it.
      $scope.layoutsBlock = function (kind) {
        if ($scope.derbyActive()) { return 'Not during a derby'; }
        if ($scope.dragLive() && $scope.drag.phase !== 'complete') {
          return 'Not while a drag ladder runs';
        }
        if (kind === 'arena' ? $scope.sessionRunning() : !$scope.canSetRules()) {
          return 'Not during a session';
        }
        return '';
      };
      $scope.layoutsPick = function (r) {
        if ($scope.layoutsBlock(r.kind)) { return; }
        $scope.menu.group = null;
        if (r.kind === 'arena') {
          $scope.derbyUi.selected = r.name;
          $scope.derbyLoadLayout();
        } else {
          // Selected in the editor too, so Track > Overwrite targets it.
          $scope.layoutUi.selected = r.name;
          $scope.loadLayout();
          schedulePreview();
        }
        modeFollowsLoad(r.kind);
      };
      // The panel goes to the mode of what was loaded. An open admin panel closes
      // first: opening the Derby tab is what turns the derby editor on.
      function modeFollowsLoad(kind) {
        var mode = KIND_MODE[kind];
        if ($scope.mode === mode) { return; }
        if ($scope.menu.open === 'tab') { $scope.menuClose(); }
        $scope.selectAdminTab(mode === 'race' ? DEFAULT_TAB : mode);
      }

      // Running a race, or configuring one. These replace fourteen hand-written
      // phase tests that all missed qualifying. The markup asks what may be done;
      // Lua (edit.canConfigure) enforces it.
      $scope.sessionRunning = function () {
        return $scope.phase === 'grid' || $scope.phase === 'countdown'
            || $scope.phase === 'racing' || $scope.phase === 'qualifying';
      };
      // TWO GATES: canEdit is GEOMETRY (includes 'grid': nothing may move under a
      // parked car); canSetRules is the RULES, fine on a formed grid, as the
      // server's sessionUnderWay() has always agreed.
      $scope.canEdit = function () {
        return $scope.isAdmin && !$scope.sessionRunning();
      };
      $scope.canSetRules = function () {
        return $scope.isAdmin
          && $scope.phase !== 'countdown'
          && $scope.phase !== 'racing'
          && $scope.phase !== 'qualifying';
      };
      // Tell Lua whether an editor panel is on screen, so authoring furniture
      // stays in the editor. One per mode, never both.
      function pushEditorOpen() {
        // Only while its panel is open, and broadcast mode counts as closed (the
        // gates would stream over the race).
        var editing = $scope.isAdmin && !$scope.broadcastMode() && $scope.menu.open === 'tab';
        var race  = editing && $scope.adminTab === 'track';
        var derby = editing && $scope.adminTab === 'derby';
        bngApi.engineLua('raceManager.setEditorOpen(' + (!!race) + ')');
        bngApi.engineLua('raceManager.setDerbyEditorOpen(' + (!!derby) + ')');
      }
      // Panels that need a nudge as they re-enter the DOM: the track preview
      // canvas has to be drawn once it exists, and the derby module pulls its
      // state over its own channel.
      function afterTabChange() {
        pushEditorOpen();
        if ($scope.adminTab === 'track') { schedulePreview(); }
        if ($scope.mode === 'derby') {
          bngApi.engineLua('raceManager.derbyRequestState()');
        }
        // The ladder is pushed only when it changes, so a panel opened long
        // after the last pass would render an empty board until the next one.
        // Same pull, same reason as the derby's above.
        if ($scope.adminTab === 'drag') {
          bngApi.engineLua('raceManager.dragRequestState()');
        }
        // The cup is pushed on change only, so pull it on open. 'admin' too:
        // Display Names picks from the roster, which rides the cup broadcast;
        // 'teams', whose driver list includes the roster's names; and 'loop',
        // which asks before it resets the points.
        if ($scope.adminTab === 'cup' || $scope.adminTab === 'loop' || $scope.adminTab === 'admin' || $scope.adminTab === 'teams') {
          bngApi.engineLua('raceManager.cupRequestState()');
        }
        if ($scope.adminTab === 'admin') {
          bngApi.engineLua('raceManager.mapRequest()');
        }
        if ($scope.adminTab === 'bots') { bngApi.engineLua('raceManager.botsRequest()'); }
      }
      // The one entry point. Kept named selectAdminTab because every caller in
      // the template already says that, and because what it selects IS the tab
      // -- the mode is a consequence.
      $scope.selectAdminTab = function (tab) {
        tab = tabOf(tab);
        if ($scope.adminTab === tab) { return; }
        $scope.adminTab = tab;
        $scope.mode = modeForTab(tab);
        savePref('adminTab', tab);
        afterTabChange();
      };
      // Unused, kept as an alias: a mode is reached by opening its tab.
      $scope.selectMode = function (mode) {
        $scope.selectAdminTab(mode === 'derby' ? 'derby' : DEFAULT_TAB);
      };

      // Checkpoint editor state
      $scope.routeWaypoints = [];
      $scope.nextWp = 1;
      $scope.visualize = true;
      $scope.editorMsg = null;
      // Per-checkpoint override editor: which gate (1-based) is selected, plus
      // its edit fields. Blank fields mean "use the global default".
      $scope.selectedCp = null;
      $scope.cpEdit = { width: '', height: '', depth: '', length: '' };

      // Track layout state (server-side persistent layouts, current map only)
      $scope.layouts = [];              // [{ name, map, width, checkpoints }]
      $scope.layoutMap = '';            // map the server filtered the list by
      // Dot rule (ng-if child scope). `confirm` is the pending destructive action
      // { text, ok, action }, or null.
      $scope.layoutUi = { name: '', selected: '', confirm: null };
      // A DOM dropdown, not a <select>: in BeamNG's CEF a native popup is an OS
      // window that never renders over the game.
      $scope.layoutDropdownOpen = false;
      // From outside the server: shared files and BeamNG's own races on this
      // map, listed by Lua each time the menu opens. Ids only: Lua opens
      // nothing it did not list.
      $scope.libraryUi = { open: false, tracks: [], selected: '', loaded: false, elsewhere: 0 };
