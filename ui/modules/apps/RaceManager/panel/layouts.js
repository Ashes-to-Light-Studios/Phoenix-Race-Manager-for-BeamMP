      // ------------------------------------------------------------------
      // UI -> LUA commands (track layouts)
      // ------------------------------------------------------------------
      // The one place a save leaves for the client. `confirmed`: the admin
      // accepted a warning (a name clash, or the server's held save).
      function sendSave(name, confirmed) {
        console.log('[PhoenixRM] Save Layout "' + name + '": handing '
          + $scope.routeWaypoints.length + ' checkpoint(s) to client Lua'
          + (confirmed ? ' (confirmed)' : ''));
        bngApi.engineLua('raceManager.saveLayout(' + luaStr(name)
          + ', ' + (confirmed ? 'true' : 'false') + ')');
      }

      // Case-insensitive, like the server: otherwise "Oval" looks new and
      // silently replaces "oval".
      function existingLayout(name) {
        var lower = (name || '').trim().toLowerCase();
        for (var i = 0; i < $scope.layouts.length; i++) {
          if (($scope.layouts[i].name || '').toLowerCase() === lower) { return $scope.layouts[i]; }
        }
        return null;
      }

      // Put a confirmation in front of the admin. `action` runs if they accept.
      function askLayout(text, ok, action) {
        $scope.layoutUi.confirm = { text: text, ok: ok, action: action };
      }
      $scope.confirmLayoutAction = function () {
        var c = $scope.layoutUi.confirm;
        $scope.layoutUi.confirm = null;
        if (c && c.action) { c.action(); }
      };
      $scope.cancelLayoutAction = function () {
        $scope.layoutUi.confirm = null;
      };

      // A name that is already taken is an overwrite wearing the wrong button,
      // so it asks rather than replacing quietly.
      $scope.saveLayout = function () {
        var name = ($scope.layoutUi.name || '').trim();
        if (!name) {
          console.warn('[PhoenixRM] Save Layout: no name entered, nothing sent');
          return;
        }
        if (!$scope.routeWaypoints.length) {
          console.warn('[PhoenixRM] Save Layout: no checkpoints placed, nothing sent');
          return;
        }
        var clash = existingLayout(name);
        if (clash) {
          askLayout('"' + clash.name + '" already exists on this map. Saving replaces it '
            + 'with what is placed right now (' + $scope.routeWaypoints.length + ' gates).',
            'Replace it', function () { sendSave(name, false); });
          return;
        }
        sendSave(name, false);
      };

      // Overwrite the SELECTED layout - no typed name needed, which is the point
      // of it: the common edit is load, tweak, put it back.
      $scope.overwriteLayout = function () {
        var name = $scope.layoutUi.selected;
        if (!name || !$scope.routeWaypoints.length) { return; }
        askLayout('Replace "' + name + '" with what is placed right now ('
          + $scope.routeWaypoints.length + ' gates)? The saved version is gone for good.',
          'Overwrite', function () { sendSave(name, false); });
      };

      $scope.deleteLayout = function () {
        var name = $scope.layoutUi.selected;
        if (!name) { return; }
        askLayout('Delete "' + name + '" from the server? This cannot be undone.',
          'Delete', function () {
            bngApi.engineLua('raceManager.deleteLayout(' + luaStr(name) + ')');
            if ($scope.layoutUi.selected === name) { $scope.layoutUi.selected = ''; }
          });
      };

      $scope.loadLayout = function () {
        if (!$scope.layoutUi.selected) { return; }
        console.log('[PhoenixRM] Load Layout "' + $scope.layoutUi.selected + '" requested');
        bngApi.engineLua('raceManager.loadLayout(' + luaStr($scope.layoutUi.selected) + ')');
      };

      // Nothing loaded: no race track, no derby arena, one press, confirmed first
      // (it clears what everybody sees). askLayout is reached by hoisting.
      $scope.clearEverything = function () {
        askLayout(
          'Clear the race track AND the derby arena for everyone? '
            + 'Saved layouts and arenas are not deleted.',
          'Clear everything',
          function () { bngApi.engineLua('raceManager.clearEverything()'); });
      };

      // Open in the editor: a private copy, so two admins can work at once; the
      // server's track stays put.
      $scope.editLayout = function () {
        if (!$scope.layoutUi.selected) { return; }
        console.log('[PhoenixRM] Edit Layout "' + $scope.layoutUi.selected + '" requested (private)');
        bngApi.engineLua('raceManager.loadLayout('
          + luaStr($scope.layoutUi.selected) + ', true)');
      };

      // --- Free practice --------------------------------------------------
      //
      // Two halves that never appear together: admins approve, drivers drive.

      // Admin: open or close a layout for practice, read off the server's list.
      $scope.practiceApproved = function (name) {
        for (var i = 0; i < $scope.layouts.length; i++) {
          if ($scope.layouts[i].name === name) { return $scope.layouts[i].practice === true; }
        }
        return false;
      };
      $scope.togglePracticeApproval = function () {
        var name = $scope.layoutUi.selected;
        if (!name) { return; }
        bngApi.engineLua('raceManager.setLayoutPractice('
          + luaStr(name) + ', ' + (!$scope.practiceApproved(name)) + ')');
      };

      // Driver: the practice picker, its own selection, or browsing would move an
      // admin's Load/Overwrite target.
      $scope.practice       = false;
      $scope.practiceLayout = null;
      $scope.practiceDone   = 0;
      $scope.practiceLeft   = null;
      $scope.practiceComplete = false;
      $scope.practiceDrag   = false;
      $scope.practiceAuto   = false;
      $scope.practiceOutLap = false;
      $scope.practiceRun    = 0;
      $scope.autoPractice   = null;
      $scope.serverTrackOffer = null;
      $scope.practiceUi = { selected: '', laps: 0 };
      // The laps run in THIS practice session, newest first, and the best of
      // them. Cleared whenever practice starts or stops: a time set on one track
      // means nothing on the next.
      $scope.practiceLaps = [];
      $scope.practiceBest = null;
      $scope.practiceIsBest = function (l) {
        return l && $scope.practiceBest !== null && l.time === $scope.practiceBest;
      };
      // The server's loaded track first, approved or not (the server sends it to
      // every driver for this), then the tracks open for practice.
      $scope.practiceLayouts = function () {
        var out = [];
        for (var i = 0; i < $scope.layouts.length; i++) {
          var l = $scope.layouts[i];
          if ($scope.isServerTrack(l)) { out.unshift(l); }
          else if (l.practice === true) { out.push(l); }
        }
        return out;
      };
      $scope.isServerTrack = function (l) {
        var name = typeof l === 'string' ? l : (l && l.name);
        return !!name && !!$scope.loadedLayout
          && name.toLowerCase() === $scope.loadedLayout.toLowerCase();
      };
      // Load it (true) or Keep mine (false); Lua holds the offer.
      $scope.serverTrackChoice = function (load) {
        bngApi.engineLua('raceManager.serverTrackChoice(' + (load ? 'true' : 'false') + ')');
      };
      // Offered only when the server is idle. The server refuses otherwise, and
      // a button that is going to be refused should not look available.
      $scope.canPractice = function () {
        return $scope.phase === 'waiting' && !$scope.derbyActive();
      };
      // The panel with the menu shut. Auto practice runs for everyone between
      // sessions, so it shows once there is a lap to show, not before.
      $scope.practiceInline = function () {
        if ($scope.practiceComplete) { return true; }
        return $scope.practice && (!$scope.practiceAuto || $scope.practiceLaps.length > 0);
      };
      // Admin: auto practice for the whole server.
      $scope.toggleAutoPractice = function () {
        bngApi.engineLua('raceManager.setAutoPractice(' + ($scope.autoPractice ? 'false' : 'true') + ')');
      };
      $scope.practiceDropdownOpen = false;
      $scope.togglePracticeDropdown = function () {
        $scope.practiceDropdownOpen = !$scope.practiceDropdownOpen;
        if ($scope.practiceDropdownOpen) { revealDropdown('.rm-practice .rm-layout-menu'); }
      };
      // With auto practice on, picking a track loads it for this driver and the
      // line times it; Start Practice stays for a grid start, ghost and pits.
      // Not over a run the driver started, nor the track already being timed.
      $scope.selectPracticeLayout = function (l) {
        $scope.practiceUi.selected = l && l.name || '';
        $scope.practiceDropdownOpen = false;
        if (!$scope.practiceUi.selected || $scope.autoPractice !== true || !$scope.canPractice()) { return; }
        if ($scope.practice && !$scope.practiceAuto) { return; }
        if ($scope.practiceAuto && $scope.practiceLayout === $scope.practiceUi.selected) { return; }
        bngApi.engineLua('raceManager.practiceLayout('
          + luaStr($scope.practiceUi.selected) + ', true)');
      };
      // Filed as a drag strip: practised as solo passes, not laps.
      $scope.isDragLayout = function (l) {
        return !!l && l.pointToPoint === true && l.drag === true;
      };
      $scope.practicePickedDrag = function () {
        var list = $scope.practiceLayouts();
        for (var i = 0; i < list.length; i++) {
          if (list[i].name === $scope.practiceUi.selected) { return $scope.isDragLayout(list[i]); }
        }
        return false;
      };
      $scope.practiceNextPass = function () {
        bngApi.engineLua('raceManager.practiceNextPass()');
      };
      $scope.startPractice = function () {
        if (!$scope.practiceUi.selected) { return; }
        bngApi.engineLua('raceManager.practiceLayout('
          + luaStr($scope.practiceUi.selected) + ')');
      };
      $scope.applyPracticeLaps = function () {
        var n = parseInt($scope.practiceUi.laps, 10);
        if (isNaN(n) || n < 0) { n = 0; }
        bngApi.engineLua('raceManager.setPracticeLaps(' + n + ')');
      };
      $scope.endPractice = function () {
        bngApi.engineLua('raceManager.endPractice()');
      };
      // Clears the list and the best; the lap under way carries on as lap 1.
      $scope.resetPracticeLaps = function () {
        bngApi.engineLua('raceManager.resetPracticeLaps()');
      };
      // GHOSTED OR SOLID while practising, the driver's choice and remembered.
      // Ghosted by default: a practice car is somebody else's obstacle. Sent on
      // load as the sound switch is, so the Lua side holds it before any start.
      $scope.practiceGhost = loadPref('practiceGhost', true) !== false;
      function pushPracticeGhost() {
        bngApi.engineLua('if raceManager and raceManager.setPracticeGhost then '
          + 'raceManager.setPracticeGhost(' + ($scope.practiceGhost ? 'true' : 'false') + ') end');
      }
      $scope.togglePracticeGhost = function () {
        $scope.practiceGhost = !$scope.practiceGhost;
        savePref('practiceGhost', $scope.practiceGhost);
        pushPracticeGhost();
      };
      pushPracticeGhost();

      // Keep an opened menu visible: it flips above its trigger when there is no
      // room below but room above (the app has a hard bottom edge), and scrolls
      // into the tab body otherwise. Measured against the app's own box.
      function revealDropdown(selector) {
        setTimeout(function () {
          var menu = $element[0].querySelector(selector);
          if (!menu) { return; }
          menu.classList.remove('rm-layout-menu-up');
          if (!menu.getBoundingClientRect) { return; }
          var host = $element[0].getBoundingClientRect();
          var box  = menu.getBoundingClientRect();
          var spaceBelow = host.bottom - box.top;
          var spaceAbove = box.bottom - box.height - host.top;
          if (box.bottom > host.bottom && spaceAbove > spaceBelow) {
            menu.classList.add('rm-layout-menu-up');
            return;                       // flipped: it is on screen already
          }
          if (menu.scrollIntoView) { menu.scrollIntoView({ block: 'nearest' }); }
        }, 0);
      }

      // PICK-ONE SETTINGS: a dropdown showing only the pick, in place of a row
      // of buttons. The app's own menu: a native select's popup never draws
      // over the game. One open at a time; a press anywhere else shuts it.
      // ng-repeat these lists, never a function's: new objects every digest
      // never settle.
      var CHOICES = {
        pitOrderQuali: [
          { v: 'grid', t: 'Grid order', tip: 'Stall 1 is P1, stall 2 is P2, and so on.' },
          { v: 'assigned', t: 'Assigned stalls', tip: 'Each car in its own stall (the Teams panel). A car with none, or whose team stall a teammate has, takes the first free one.' }],
        pitOrderRace: [
          { v: 'grid', t: 'Grid order', tip: 'Stall 1 is pole, stall 2 is P2, and so on.' },
          { v: 'assigned', t: 'Assigned stalls', tip: 'Each car in its own stall (the Teams panel). A car with none, or whose team stall a teammate has, takes the first free one. Cars leave the pits in stall order, not grid order.' }],
        qualiLimit: [
          { v: 'laps', t: 'Laps', tip: 'A fixed number of timed laps each. The session closes when nobody has laps left.' },
          { v: 'timed', t: 'Timed', tip: 'Runs to a clock. At the flag everyone still out runs a final lap.' }],
        heatDraw: [
          { v: 'quali', t: 'Quali', tip: 'Qualifying times, fastest first.' },
          { v: 'random', t: 'Random', tip: 'A shuffle, for a night with no qualifying behind it.' },
          { v: 'points', t: 'Points', tip: 'Championship standings, leader first. Refused if nobody has scored yet.' }],
        gridMode: [
          { v: 'quali', t: 'Quali order', tip: 'Fastest qualifier on pole. Drivers with no time line up at the back.' },
          { v: 'reverse', t: 'Reverse quali', tip: 'Slowest qualifier on pole, fastest at the back. Drivers with no time still start last.' },
          { v: 'random', t: 'Random', tip: 'A random draw, for a race with no qualifying behind it.' },
          { v: 'custom', t: 'Custom', tip: 'Type a slot number in the Start column. Everyone else falls in behind by quali time.' },
          { v: 'points', t: 'Points', tip: 'Championship order: the points leader takes pole. Drivers with no cup entry line up at the back.' },
          { v: 'pointsrev', t: 'Reverse points', tip: 'Championship order reversed: the points leader starts last of the drivers who have scored. Drivers with no cup entry still line up at the back.' },
          { v: 'heats', t: 'From the heats', tip: 'The feature grid from the heat results: winners on the front row, then the seconds, interleaved by heat.' }],
        raceLimit: [
          { v: 'laps', t: 'Laps', tip: 'A fixed number of laps. The race ends as the last car completes them.' },
          { v: 'timed', t: 'Timed', tip: 'Runs to a clock. The final lap starts when the leader next crosses the line.' },
          { v: 'endurance', t: 'Endurance', tip: 'Both limits: the distance, or the clock plus one lap, whichever comes first.' }],
        resetMode: [
          { v: 'inplace', t: 'In place', tip: 'Repaired where the car stands.' },
          { v: 'checkpoint', t: 'Last checkpoint', tip: 'Respawned at the last checkpoint crossed.' }],
        cautionHold: [
          { v: 'field', t: 'Whole field', tip: 'Every car is held to the caution speed once its place locks.' },
          { v: 'pack', t: 'Safety car', tip: 'The leader is held first; each car is held once it has caught the car ahead, so the field closes up.' },
          { v: 'leader', t: 'Leader only', tip: 'Only the leader is held, under a caution and on the pace lap. Every other car is free to close up, no overtaking.' }],
        cpSkipType: [
          { v: 'time', t: 'Time', tip: 'Seconds added to the driver\'s race time. Shown on the board, and counted in the final classification.' },
          { v: 'lift', t: 'Lift', tip: 'The driver lifts off the throttle for a few seconds at racing speed, then races on. Not served in time, or still owed at the flag, it becomes the seconds instead.' },
          { v: 'liftAndTime', t: 'Lift + time', tip: 'Both: the seconds at once, and a lift to serve as well (or more seconds).' }],
        cpSkipLiftUnserved: [
          { v: 'time', t: 'Time', tip: 'The seconds go on the race time.' },
          { v: 'black', t: 'Black flag', tip: 'A black flag: stop in a pit stall, or be disqualified. Needs pit stalls.' }],
        resetServe: [
          { v: 'required', t: 'Required', tip: 'The seconds must be served in a pit stop within the laps set, or the driver is disqualified at the flag. Without pit stalls, Optional.' },
          { v: 'optional', t: 'Optional', tip: 'A pit stop holds the car for the seconds and clears them. Not served, they go on the race time.' },
          { v: 'off', t: 'Race time', tip: 'The seconds go on the race time at the flag. No stop serves them.' }],
        cpSkipPitServe: [
          { v: 'off', t: 'Off', tip: 'Penalty seconds go on the race time at the flag.' },
          { v: 'optional', t: 'Optional', tip: 'A pit stop holds the car for the seconds owed and clears them. Not served, they go on the race time.' },
          { v: 'required', t: 'Required', tip: 'The seconds must be served in a pit stop within the laps set, or the driver is disqualified at the flag.' }],
        jumpStart: [
          { v: 'time', t: 'Time', tip: 'The seconds below on the race time.' },
          { v: 'joker', t: 'Double joker', tip: 'The joker owed twice. Time instead with no joker lap, or too few laps for two.' }],
        pitStopMissed: [
          { v: 'dsq', t: 'Disqualify', tip: 'A driver who finishes short of the required stops is disqualified at the flag.' },
          { v: 'time', t: 'Time', tip: 'A driver who finishes short gets the seconds below added to their race time for each stop missed.' }],
        tireChange: [
          { v: 'set', t: 'Whole set', tip: 'All four only, the set time.' },
          { v: 'pair', t: 'Pairs', tip: 'All four, or the fronts, rears, lefts or rights.' },
          { v: 'single', t: 'Single tires', tip: 'Any of those, or one tire.' }],
        crashDamage: [
          { v: 'auto', t: 'Automatic', tip: 'Matching wrecks in a derby, smooth racing everywhere else.' },
          { v: 'smooth', t: 'Smooth racing', tip: 'The same parts break on every PC. How they bend may differ a little.' },
          { v: 'matching', t: 'Matching wrecks', tip: 'Bodies bend the same on every PC too, for bangers and derbies. Uses a little more data after a hit.' }],
        cautionMode: [
          { v: 'line', t: 'Race back to the line', tip: 'The field races back to the line, and each car\'s place locks as it completes the leader\'s lap.' },
          { v: 'call', t: 'Freeze at the call', tip: 'Positions freeze where the field is the moment Caution is pressed. No racing back.' }],
        jokerExtra: [
          { v: 'time', t: 'Time', tip: 'Each run after the first adds the seconds below to the race time.' },
          { v: 'dsq', t: 'Disqualify', tip: 'A driver who takes it twice is disqualified at the flag.' }],
        garageMode: [
          { v: 'model', t: 'Model', tip: 'Only the vehicle model is locked. Parts, tuning and paint are the driver\'s.' },
          { v: 'parts', t: 'Parts', tip: 'Parts are locked. Tuning and paint are the driver\'s.' },
          { v: 'strict', t: 'Strict', tip: 'Parts and tuning both locked. Paint is still free.' }],
        dragFormat: [
          { v: 'single', t: 'Single', tip: 'One loss and you are out.' },
          { v: 'double', t: 'Double', tip: 'Losing once drops you to the losers bracket; losing there is the end of it.' },
          { v: 'points', t: 'Points', tip: 'Nobody is knocked out by one pass: score by finishing position and cut the bottom between rounds.' }],
        dragTree: [
          { v: 'sportsman', t: 'Sportsman', tip: 'The ambers step down half a second apart.' },
          { v: 'pro', t: 'Pro', tip: 'All three ambers together, the green four tenths later.' }],
        dragSeed: [
          { v: 'random', t: 'Random', tip: 'A shuffle.' },
          { v: 'order', t: 'Join order', tip: 'In the order drivers joined.' },
          { v: 'quali', t: 'Qualifying', tip: 'The best lap set on this strip: run a qualifying session first.' }],
        dragStage: [
          { v: 'rollup', t: 'Roll up', tip: 'Placed short of the line and free. Creep forward until both stage bulbs are lit.' },
          { v: 'hold', t: 'Hold', tip: 'Placed on the line and frozen. Staged the moment the car lands.' }]
      };
      $scope.choices = CHOICES;
      $scope.choiceWord = function (key, v) {
        var list = CHOICES[key] || [];
        for (var i = 0; i < list.length; i++) { if (list[i].v === v) { return list[i].t; } }
        return '';
      };
      $scope.choiceMenu = null;
      $scope.choiceOpen = function (key) { return $scope.choiceMenu === key; };
      $scope.toggleChoice = function (key) {
        $scope.choiceMenu = ($scope.choiceMenu === key) ? null : key;
        if ($scope.choiceMenu) { revealDropdown('.rm-choice.rm-layout-dropdown-open .rm-layout-menu'); }
      };
      $scope.closeChoice = function () { $scope.choiceMenu = null; };
      function onChoiceOutside(ev) {
        if (!$scope.choiceMenu) { return; }
        var t = ev.target;
        if (t && t.closest && t.closest('.rm-choice.rm-layout-dropdown-open')) { return; }
        $scope.$evalAsync(function () { $scope.choiceMenu = null; });
      }
      document.addEventListener('mousedown', onChoiceOutside, true);
      $scope.$on('$destroy', function () { document.removeEventListener('mousedown', onChoiceOutside, true); });

      // The layout dropdown (not a <select>, see layoutDropdownOpen).
      $scope.toggleLayoutDropdown = function () {
        if (!$scope.layouts.length) { $scope.layoutDropdownOpen = false; return; }
        $scope.layoutDropdownOpen = !$scope.layoutDropdownOpen;
        if ($scope.layoutDropdownOpen) {
          $scope.libraryUi.open = false;
          revealDropdown('.rm-layouts .rm-layout-menu');
        }
      };

      $scope.selectLayoutOption = function (l) {
        $scope.layoutUi.selected = l.name;
        $scope.layoutDropdownOpen = false;
        schedulePreview();
      };

      // Label shown on the closed dropdown button.
      $scope.selectedLayoutLabel = function () {
        if (!$scope.layouts.length) { return 'No layouts saved for this map'; }
        var sel = selectedLayout();
        if (!sel) { return 'Select a layout…'; }
        return sel.name + ' (' + toArray(sel.checkpoints).length + ' gates)';
      };

      // --- Shared files and stock tracks -----------------------------------
      function selectedLibrary() {
        var list = $scope.libraryUi.tracks;
        for (var i = 0; i < list.length; i++) {
          if (list[i].id === $scope.libraryUi.selected) { return list[i]; }
        }
        return null;
      }
      $scope.toggleLibraryDropdown = function () {
        $scope.libraryUi.open = !$scope.libraryUi.open;
        if (!$scope.libraryUi.open) { return; }
        $scope.layoutDropdownOpen = false;
        $scope.libraryUi.loaded = false;
        bngApi.engineLua('raceManager.libraryList()');
        revealDropdown('.rm-library-menu');
      };
      $scope.pickLibrary = function (t) {
        $scope.libraryUi.selected = t.id;
        $scope.libraryUi.open = false;
      };
      $scope.libraryLabel = function () {
        var t = selectedLibrary();
        return t ? t.name : 'Shared file or stock track…';
      };
      $scope.libraryDetail = function (t) {
        return t.kind + ', ' + (t.circuit ? 'circuit' : 'sprint') + ', ' + t.gates + ' gates';
      };
      // Names the save after it, so keeping it is one press of Save As New.
      $scope.openLibrary = function () {
        var t = selectedLibrary();
        if (!t) { return; }
        $scope.layoutUi.name = t.name;
        bngApi.engineLua('raceManager.libraryOpen(' + luaStr(t.id) + ')');
      };
      $scope.$on('RaceManagerLibrary', function (event, data) {
        $scope.$evalAsync(function () {
          $scope.libraryUi.tracks = toArray(data && data.tracks);
          $scope.libraryUi.elsewhere = (data && data.elsewhere) || 0;
          $scope.libraryUi.loaded = true;
          if (!selectedLibrary()) { $scope.libraryUi.selected = ''; }
          if ($scope.libraryUi.open) { revealDropdown('.rm-library-menu'); }
        });
      });
      $scope.libraryIsFile = function () {
        var t = selectedLibrary();
        return !!t && t.id.indexOf('file/') === 0;
      };
      $scope.importLibrary = function () {
        if (!$scope.libraryIsFile()) { return; }
        bngApi.engineLua('raceManager.libraryImport(' + luaStr($scope.libraryUi.selected) + ')');
      };
      $scope.importAllLibrary = function () {
        askLayout('Add every shared layout for this map to the server? Nothing there is replaced: '
          + 'an identical layout is skipped, and a different one with a name already taken is '
          + 'saved as "Name (2)".', 'Import all', function () {
            bngApi.engineLua("raceManager.libraryImport('all')");
          });
      };

      // Export: ticked saved layouts, the selected one ticked to start with.
      $scope.exportUi = { open: false, ticked: {} };
      $scope.openExport = function () {
        $scope.exportUi.ticked = {};
        if ($scope.layoutUi.selected) { $scope.exportUi.ticked[$scope.layoutUi.selected] = true; }
        $scope.exportUi.open = !$scope.exportUi.open;
      };
      $scope.exportAll = function (on) {
        $scope.layouts.forEach(function (l) { $scope.exportUi.ticked[l.name] = on; });
      };
      function exportNames() {
        return $scope.layouts.filter(function (l) { return $scope.exportUi.ticked[l.name]; })
          .map(function (l) { return l.name; });
      }
      $scope.exportCount = function () { return exportNames().length; };
      $scope.sendExport = function () {
        var names = exportNames();
        if (!names.length) { return; }
        bngApi.engineLua('raceManager.layoutExport(' + luaStr(JSON.stringify(names)) + ')');
        $scope.exportUi.open = false;
      };
      $scope.openLayoutFolder = function () {
        bngApi.engineLua('raceManager.layoutFolder()');
      };
