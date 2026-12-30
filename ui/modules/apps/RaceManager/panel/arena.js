      // A mode applies at once: it changes which boxes are on screen. The server
      // forces lives to 1 in LMS; this is what DM would go back to.
      $scope.derbySetMode = function (mode) {
        if (mode !== 'lms' && mode !== 'dm') { return; }
        $scope.derbyUi.mode = mode;
        $scope.derbyApplyConfig();
      };
      $scope.derbyAddMarker = function () {
        bngApi.engineLua('raceManager.derbyAddMarker()');
      };
      $scope.derbyClearBoundary = function () {
        bngApi.engineLua('raceManager.derbyClearBoundary()');
      };

      // --- The rectangle editor ---------------------------------------------
      $scope.derbySetBoundaryMode = function (mode) {
        if ($scope.derbyActive()) { return; }
        bngApi.engineLua('raceManager.derbySetBoundaryMode("'
          + (mode === 'rect' ? 'rect' : 'polygon') + '")');
      };
      $scope.derbySetShapeCenter = function () {
        if ($scope.derbyActive()) { return; }
        bngApi.engineLua('raceManager.derbySetShapeCenter()');
      };
      // Every slider lands here. Lua takes nil for "leave this alone", so only
      // the fields that have a usable number are sent - and with Square linked,
      // width drives length as well.
      $scope.derbyApplyShape = function () {
        if ($scope.derbyActive()) { return; }
        var w = parseFloat($scope.rectUi.width);
        var l = $scope.rectUi.square ? w : parseFloat($scope.rectUi.length);
        var r = parseFloat($scope.rectUi.rot);
        var h = parseFloat($scope.rectUi.wall);
        if ($scope.rectUi.square && isFinite(w)) { $scope.rectUi.length = w; }
        bngApi.engineLua('raceManager.derbySetShape('
          + (isFinite(w) ? w : 'nil') + ', '
          + (isFinite(l) ? l : 'nil') + ', '
          + (isFinite(r) ? r : 'nil') + ', '
          + (isFinite(h) ? h : 'nil') + ')');
      };
      // Wall height and depth are their own call (they apply to a polygon arena
      // too; rectangle fields riding along would switch the mode).
      $scope.derbyApplyWallHeight = function () {
        if ($scope.derbyActive()) { return; }
        var h = parseFloat($scope.rectUi.wall);
        var d = parseFloat($scope.rectUi.wallDepth);
        if (!isFinite(h)) { return; }
        if (!isFinite(d)) { d = 1.5; }
        bngApi.engineLua('raceManager.derbySetShape(nil, nil, nil, '
          + h + ', ' + d + ')');
      };
      // Derby starting grid: drive to each slot and place it; slot 1 first.
      $scope.derbyAddStart = function () {
        bngApi.engineLua('raceManager.derbyAddStartPosition()');
      };
      $scope.derbyClearStarts = function () {
        bngApi.engineLua('raceManager.derbyClearStartPositions()');
      };

      // --- Editing one placed marker / start slot ----------------------------
      // Click a row to open its controls (Go / Move Here / X), again to close.
      // Each button is a request: the list redraws on the broadcast. No selection
      // once a derby is under way.
      function syncDerbySelection() {
        if ($scope.derbyActive()) {
          $scope.derbySelMarker = null;
          $scope.derbySelStart = null;
          return;
        }
        if ($scope.derbySelMarker > $scope.derby.boundary.length) {
          $scope.derbySelMarker = null;
        }
        if ($scope.derbySelStart > $scope.derby.startPositions.length) {
          $scope.derbySelStart = null;
        }
      }

      $scope.selectDerbyMarker = function (index) {
        if ($scope.derbyActive()) { return; }
        $scope.derbySelMarker = ($scope.derbySelMarker === index) ? null : index;
      };
      $scope.selectDerbyStart = function (index) {
        if ($scope.derbyActive()) { return; }
        $scope.derbySelStart = ($scope.derbySelStart === index) ? null : index;
      };

      $scope.derbyMoveMarker = function (index) {
        bngApi.engineLua('raceManager.derbyMoveMarker(' + index + ')');
      };
      $scope.derbyRemoveMarker = function (index) {
        bngApi.engineLua('raceManager.derbyRemoveMarker(' + index + ')');
      };
      $scope.derbyPreviewMarker = function (index) {
        bngApi.engineLua('raceManager.derbyPreviewMarker(' + index + ')');
      };
      $scope.derbyMoveStart = function (index) {
        bngApi.engineLua('raceManager.derbyMoveStartPosition(' + index + ')');
      };
      $scope.derbyRemoveStart = function (index) {
        bngApi.engineLua('raceManager.derbyRemoveStartPosition(' + index + ')');
      };
      $scope.derbyPreviewStart = function (index) {
        bngApi.engineLua('raceManager.derbyPreviewStartPosition(' + index + ')');
      };
      $scope.derbyToggleVisualize = function () {
        bngApi.engineLua('raceManager.derbyToggleVisualize()');
      };
      // A derby is under way from form-up: the field is held, the arena locked.
      $scope.derbyActive = function () {
        return $scope.derby.phase === 'forming'
          || $scope.derby.phase === 'countdown'
          || $scope.derby.phase === 'running';
      };
      $scope.derbyPhaseLabel = function () {
        switch ($scope.derby.phase) {
          case 'running':   return 'LIVE: ' + $scope.formatDerbyTime($scope.derby.time);
          case 'forming':   return 'Formed up: held';
          case 'countdown': return 'Countdown';
          case 'finished':  return 'Finished';
          default:          return 'Setup';
        }
      };
      $scope.derbyFormUp = function () {
        // Push the inputs first: once formed, the rules are locked.
        $scope.derbyApplyConfig();
        bngApi.engineLua('raceManager.derbyFormUp()');
      };


      $scope.derbyStart = function () {
        // No config push here - the rules were sent at Form Up and are locked
        // from that point, so this is purely "release the field".
        var c = $scope.derbyReadyCount();
        if ($scope.derbyReadyShown() && c.ready > 0 && c.ready < c.total) {
          $scope.readyUi.confirm = 'derby';
          return;
        }
        bngApi.engineLua('raceManager.derbyStart()');
      };
      $scope.derbyEnd = function () {
        bngApi.engineLua('raceManager.derbyEnd()');
      };

      // --- Derby arena layouts (mirrors the track layout workflow) --------
      $scope.$on('RaceManagerDerbyLayouts', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          $scope.derbyLayouts = toArray(data.layouts);
          $scope.derbyLayouts.forEach(function (l) { l.boundary = toArray(l.boundary); });
          $scope.derbyLayoutMap = data.map || '';
          var stillThere = $scope.derbyLayouts.some(function (l) {
            return l.name === $scope.derbyUi.selected;
          });
          if (!stillThere) { $scope.derbyUi.selected = ''; }
          if (!$scope.derbyLayouts.length) { $scope.derbyDropdownOpen = false; }
          rebuildLayoutMenu();
        });
      });

      // --- Saved arenas: the track layouts' three-way split, on the arena ---
      // The server replaces a same-named arena without asking, so Save As New
      // and Overwrite, as the track layouts have.

      // Case-insensitive, like the server: "Pit" would otherwise look new here
      // and still replace "pit" there.
      function existingDerbyLayout(name) {
        var lower = (name || '').trim().toLowerCase();
        for (var i = 0; i < $scope.derbyLayouts.length; i++) {
          if (($scope.derbyLayouts[i].name || '').toLowerCase() === lower) {
            return $scope.derbyLayouts[i];
          }
        }
        return null;
      }
      function askDerby(text, ok, action) {
        $scope.derbyUi.confirm = { text: text, ok: ok, action: action };
      }
      $scope.confirmDerbyAction = function () {
        var c = $scope.derbyUi.confirm;
        $scope.derbyUi.confirm = null;
        if (c && c.action) { c.action(); }
      };
      $scope.cancelDerbyAction = function () {
        $scope.derbyUi.confirm = null;
      };
      // One send for both buttons, so an overwrite can never save less than a
      // new arena does. The timer fields go first so the arena is stored with
      // what is on screen rather than the last value the server saw.
      function sendDerbySave(name) {
        $scope.derbyApplyConfig();
        bngApi.engineLua('raceManager.derbySaveLayout(' + luaStr(name) + ')');
      }
      // What the arena on screen is, in the words a confirmation needs.
      function derbyArenaSummary() {
        var parts = [];
        if ($scope.derby.boundaryMode === 'rect') { parts.push('a rectangle'); }
        else { parts.push($scope.derby.boundaryCount + ' markers'); }
        parts.push($scope.derby.startCount + ' start position'
          + ($scope.derby.startCount === 1 ? '' : 's'));
        return parts.join(', ');
      }

      // A name that is already taken is an overwrite wearing the wrong button,
      // so it asks rather than replacing quietly.
      $scope.derbySaveLayout = function () {
        var name = ($scope.derbyUi.name || '').trim();
        if (!name) { return; }
        var clash = existingDerbyLayout(name);
        if (clash) {
          askDerby('"' + clash.name + '" already exists on this map. Saving replaces it '
            + 'with the arena on screen now (' + derbyArenaSummary() + ').',
            'Replace it', function () { sendDerbySave(name); });
          return;
        }
        sendDerbySave(name);
      };

      // Overwrite the SELECTED arena -- no name to type, which is the point of
      // it: the common edit is load, adjust, put it back. The selected name is
      // sent verbatim so the saved entry keeps its exact spelling and casing.
      $scope.derbyOverwriteLayout = function () {
        var name = $scope.derbyUi.selected;
        if (!name || $scope.derby.boundaryCount < 3) { return; }
        askDerby('Replace "' + name + '" with the arena on screen now ('
          + derbyArenaSummary() + ')? The saved version is gone for good.',
          'Overwrite', function () { sendDerbySave(name); });
      };

      $scope.derbyLoadLayout = function () {
        if (!$scope.derbyUi.selected) { return; }
        bngApi.engineLua('raceManager.derbyLoadLayout(' + luaStr($scope.derbyUi.selected) + ')');
      };
      // Behind a confirmation now, like the track layout Delete it sits beside
      // in spirit: an arena is a boundary built corner by corner and a grid
      // placed slot by slot, and nothing puts a deleted one back.
      $scope.derbyDeleteLayout = function () {
        var name = $scope.derbyUi.selected;
        if (!name) { return; }
        askDerby('Delete "' + name + '" from the server? This cannot be undone.',
          'Delete', function () {
            bngApi.engineLua('raceManager.derbyDeleteLayout(' + luaStr(name) + ')');
            if ($scope.derbyUi.selected === name) { $scope.derbyUi.selected = ''; }
          });
      };
      // Same custom-dropdown reasoning as the track layout picker: a native
      // <select> popup does not render in BeamNG's embedded browser.
      $scope.toggleDerbyDropdown = function () {
        if (!$scope.derbyLayouts.length) { $scope.derbyDropdownOpen = false; return; }
        $scope.derbyDropdownOpen = !$scope.derbyDropdownOpen;
        // Same scroll-container clipping guard as the track layout picker.
        if ($scope.derbyDropdownOpen) { revealDropdown('.rm-derby-layouts .rm-layout-menu'); }
      };
      $scope.selectDerbyLayout = function (l) {
        $scope.derbyUi.selected = l.name;
        $scope.derbyDropdownOpen = false;
      };
      $scope.selectedDerbyLabel = function () {
        if (!$scope.derbyLayouts.length) { return 'No arenas saved for this map'; }
        if (!$scope.derbyUi.selected) { return 'Select an arena…'; }
        for (var i = 0; i < $scope.derbyLayouts.length; i++) {
          if ($scope.derbyLayouts[i].name === $scope.derbyUi.selected) {
            return $scope.derbyLayouts[i].name
              + ' (' + $scope.derbyLayouts[i].boundary.length + ' markers)';
          }
        }
        return $scope.derbyUi.selected;
      };

      var editorMsgTimer = null;
      // The server refused an overwrite that would have emptied part of a
      // layout. Names exactly what would go, and makes the admin say yes first.
      $scope.$on('RaceManagerSaveHeld', function (event, data) {
        if (!data || !data.name) { return; }
        $scope.$evalAsync(function () {
          $scope.layoutUi.confirm = {
            text: 'Saving over "' + data.name + '" would remove ' + (data.summary || 'part of it')
              + ' from the saved layout, because this client is not holding them. '
              + 'Load the layout again if that is not what you meant.',
            ok: 'Save anyway',
            action: function () { sendSave(data.name, true); }
          };
        });
      });

      $scope.$on('RaceManagerEditorMsg', function (event, data) {
        $scope.$evalAsync(function () {
          $scope.editorMsg = data && data.msg;
          if (editorMsgTimer) { clearTimeout(editorMsgTimer); }
          editorMsgTimer = setTimeout(function () {
            $scope.$evalAsync(function () { $scope.editorMsg = null; });
          }, 4000);
        });
      });
