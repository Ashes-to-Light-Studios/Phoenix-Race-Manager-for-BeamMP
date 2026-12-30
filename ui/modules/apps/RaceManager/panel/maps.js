      // ------------------------------------------------------------------
      // Map switching and map votes
      // ------------------------------------------------------------------
      // An admin switches at will; anyone may call a vote (passes at the server's
      // percentage). A switch restarts the server, so it asks first.
      $scope.maps = { list: [], current: '', phase: 'idle', left: 0, voting: true, votePercent: 60 };
      // `where` is the panel whose menu is open: 'admin' or 'driver'.
      $scope.mapsUi = { menu: null, pick: null, confirm: false, percent: 60, myVote: null,
                        percentEditing: false, driverOpen: false, rename: null };
      $scope.$on('RaceManagerMaps', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          // Every push is the whole state except the list, which only comes
          // when asked for. Replaced, not merged, so a finished vote clears.
          var list = data.list ? toArray(data.list) : $scope.maps.list;
          $scope.maps = data;
          $scope.maps.list = list;
          if (data.phase !== 'idle') { $scope.mapsUi.confirm = false; }
          if (!$scope.mapsUi.percentEditing) { $scope.mapsUi.percent = data.votePercent; }
          if (!data.vote || !$scope.mapsUi.myVote || $scope.mapsUi.myVote.id !== data.vote.id) {
            $scope.mapsUi.myVote = null;
          }
        });
      });
      $scope.mapsRefresh = function () {
        bngApi.engineLua('raceManager.mapRequest()');
      };
      $scope.mapsMenuOpen = function (where) { return $scope.mapsUi.menu === where; };
      $scope.mapsToggleMenu = function (where) {
        $scope.mapsUi.menu = $scope.mapsUi.menu === where ? null : where;
        if (!$scope.mapsUi.menu) { return; }
        // Asked for on every open: a driver has no tab change to trigger it.
        $scope.mapsRefresh();
        revealDropdown(where === 'admin' ? '.rm-maps .rm-layout-menu' : '.rm-mapvote .rm-layout-menu');
      };
      $scope.mapsPick = function (m) {
        $scope.mapsUi.menu = null;
        $scope.mapsUi.confirm = false;
        $scope.mapsUi.pick = m && !m.current ? m : null;
      };
      $scope.mapsLabel = function (m) {
        return m ? (m.label || m.name) : '';
      };
      $scope.mapsCurrentLabel = function () {
        var list = $scope.maps.list;
        for (var i = 0; i < list.length; i++) {
          if (list[i].current) { return list[i].label || list[i].name; }
        }
        return $scope.maps.currentLabel || $scope.maps.current || 'unknown';
      };
      // A level name as the server shows it. Only the current map has a label
      // on every client, and the layout and arena lists are always for it.
      $scope.mapShown = function (name) {
        if (name && name === $scope.maps.current && $scope.maps.currentLabel) {
          return $scope.maps.currentLabel;
        }
        return name;
      };
      // DISPLAY NAMES. The picked map, or the current one when nothing is
      // picked (the current map cannot be picked: it is not a switch target).
      $scope.mapsRenameTarget = function () {
        if ($scope.mapsUi.pick) { return $scope.mapsUi.pick; }
        var list = $scope.maps.list;
        for (var i = 0; i < list.length; i++) {
          if (list[i].current) { return list[i]; }
        }
        return null;
      };
      $scope.mapsRenameOpen = function () {
        var m = $scope.mapsRenameTarget();
        if (!m) { return; }
        $scope.mapsUi.menu = null;
        $scope.mapsUi.rename = { name: m.name, label: m.label || m.name,
                                 def: m['default'] || m.name, custom: !!m.custom };
      };
      $scope.mapsRenameCancel = function () { $scope.mapsUi.rename = null; };
      $scope.mapsRenameSave = function (useDefault) {
        var r = $scope.mapsUi.rename;
        if (!r) { return; }
        $scope.mapsUi.rename = null;
        bngApi.engineLua('raceManager.mapRename(' + luaStr(r.name) + ', '
          + luaStr(useDefault ? '' : (r.label || '')) + ')');
      };
      // The hosted version (maps.lua): a map the server has not loaded cannot be
      // switched to. Asking for one anyway gets the server's answer on how.
      $scope.mapsNotLoaded = function (m) {
        return !!($scope.maps.noRestart && m && !m.instant && !m.current);
      };
      $scope.mapsAsk = function () {
        if ($scope.mapsNotLoaded($scope.mapsUi.pick)) { $scope.mapsSwitch(); return; }
        if ($scope.mapsUi.pick) { $scope.mapsUi.confirm = true; }
      };
      $scope.mapsCancelAsk = function () { $scope.mapsUi.confirm = false; };
      $scope.mapsSwitch = function () {
        var m = $scope.mapsUi.pick;
        $scope.mapsUi.confirm = false;
        if (!m) { return; }
        bngApi.engineLua('raceManager.mapSwitch(' + luaStr(m.name) + ')');
      };
      $scope.mapsCancel = function () {
        bngApi.engineLua('raceManager.mapCancel()');
      };
      $scope.mapsVoteStart = function () {
        var m = $scope.mapsUi.pick;
        if (!m) { return; }
        $scope.mapsUi.confirm = false;
        bngApi.engineLua('raceManager.mapVoteStart(' + luaStr(m.name) + ')');
      };
      $scope.mapsVote = function (yes) {
        var v = $scope.maps.vote;
        if (!v) { return; }
        $scope.mapsUi.myVote = { id: v.id, yes: !!yes };
        bngApi.engineLua('raceManager.mapVote(' + (!!yes) + ')');
      };
      $scope.mapsVoted = function (yes) {
        var mine = $scope.mapsUi.myVote;
        return !!mine && mine.yes === !!yes;
      };
      $scope.mapsVoteCancel = function () {
        bngApi.engineLua('raceManager.mapVoteCancel()');
      };
      $scope.mapsVoteLock = function (locked) {
        bngApi.engineLua('raceManager.mapVoteConfig(' + (!locked) + ', nil)');
      };
      $scope.mapsVotePercent = function () {
        $scope.mapsUi.percentEditing = false;
        var n = parseInt($scope.mapsUi.percent, 10);
        if (!(n >= 1 && n <= 100)) { $scope.mapsUi.percent = $scope.maps.votePercent; return; }
        bngApi.engineLua('raceManager.mapVoteConfig(nil, ' + n + ')');
      };
      // The pick is re-read from each new list, so a renamed pick shows its name.
      $scope.$watch('maps.list', function (list) {
        var pick = $scope.mapsUi.pick;
        if (!pick || !list) { return; }
        for (var i = 0; i < list.length; i++) {
          if (list[i].name === pick.name) {
            $scope.mapsUi.pick = list[i].current ? null : list[i];
            return;
          }
        }
      });
      // What config.json's mapRestart will do, before a switch has resolved it.
      $scope.mapsRestartText = function () {
        switch ($scope.maps.restart) {
          case 'watch':    return "Restart: the Management Tool's config check.";
          case 'relaunch': return 'Restart: PhoenixRM starts the server again.';
          case 'exit':
            return $scope.maps.panel ? 'Restart: your hosting panel, when the server stops.'
              : 'Restart: your service manager, when the server stops.';
          case 'manual':   return 'Restart: by hand.';
          default:
            // auto, in a container: the old server's exit stops it (maps.lua).
            if ($scope.maps.panel) {
              return 'Restart: your hosting panel starts the server again when it stops (most do; if it '
                + 'stays down, start it from the panel).';
            }
            if ($scope.maps.container) { return 'Restart: your host, when the server stops.'; }
            return 'Restart: the Management Tool if it started the server, otherwise PhoenixRM.';
        }
      };
      // What Switch Map will do to the field, for the confirm.
      $scope.mapsConfirmText = function () {
        var m = $scope.mapsUi.pick;
        if (m && m.instant) { return 'Everyone is disconnected and rejoins straight onto it: no restart.'; }
        return 'Everyone is disconnected and the server restarts'
          + ($scope.maps.panel ? ' (your hosting panel starts it again).' : '.');
      };
      // How the last self-stop went on a game panel (maps.lua, hostRestart).
      $scope.mapsHostRestartText = function () {
        var h = $scope.maps.hostRestart;
        if (!$scope.maps.panel || !h || typeof h.secs !== 'number') { return ''; }
        if (h.auto) { return 'Last restart: your hosting panel started the server again in ' + h.secs + 's.'; }
        return 'Last restart: the server was down ' + Math.round(h.secs / 60) + ' min, so your hosting '
          + 'panel did not start it again by itself. After a switch that restarts, start it from the panel.';
      };
      // Why every switch restarts on this server.
      $scope.mapsLiveText = function () {
        if ($scope.maps.noRestart) {
          return $scope.maps.liveWhy === 'blocked'
            ? 'Your host does not let plugins change the map: set it in your hosting panel and restart the server.'
            : 'This BeamMP-Server is older than 3.6, so the map cannot be switched from here.';
        }
        if ($scope.maps.liveWhy === 'blocked') {
          return 'Your host does not let plugins change the map, so every switch restarts the server'
            + ($scope.maps.panel ? ', and on a game panel the Map setting in the panel decides.' : '.');
        }
        return 'This BeamMP-Server is older than 3.6, so every switch restarts the server.';
      };
