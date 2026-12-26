      // ------------------------------------------------------------------
      // UI -> LUA commands (starting grid editor)
      // ------------------------------------------------------------------
      // Place Start Position Here is editorAdd; the editor target picks the list.
      $scope.moveStartPosition = function (index) {
        bngApi.engineLua('raceManager.moveStartPosition(' + index + ')');
      };
      $scope.removeStartPosition = function (index) {
        bngApi.engineLua('raceManager.removeStartPosition(' + index + ')');
      };
      $scope.previewStartPosition = function (index) {
        bngApi.engineLua('raceManager.previewStartPosition(' + index + ')');
      };
      // Picks live in the client Lua (shift+click in Place mode sets them too);
      // the panel only asks and shows what the route broadcast says.
      $scope.slotPicked = function (index) {
        return $scope.gridPicked.indexOf(index) !== -1;
      };
      $scope.toggleSlotPick = function (index) {
        bngApi.engineLua('raceManager.pickStartPosition(' + index + ')');
      };
      $scope.pickAllSlots = function (on) {
        bngApi.engineLua('raceManager.pickAllStartPositions(' + (on ? 'true' : 'false') + ')');
      };
      $scope.movePickedHere = function () {
        bngApi.engineLua('raceManager.movePickedStartPositions()');
      };

      // ------------------------------------------------------------------
      // UI -> LUA commands (checkpoint editor)
      // ------------------------------------------------------------------
      $scope.editorAdd = function () {
        bngApi.engineLua('raceManager.editorAdd()');
      };
      $scope.editorUndo = function () {
        bngApi.engineLua('raceManager.editorUndo()');
      };
      $scope.editorClear = function () {
        bngApi.engineLua('raceManager.editorClear()');
      };
      // Nudge mode borrows the mouse from the camera, so the panel has to show
      // clearly when it is on. The client echoes the real state back through the
      // route broadcast; this is only the request.
      $scope.toggleNudge = function () {
        bngApi.engineLua('raceManager.setNudgeMode(' + (!$scope.nudgeOn) + ')');
      };

      // Delete lives on a button rather than a key: guessing a keybind for a
      // destructive action on an engine that cannot be tested from here is how
      // the node grabber block shipped listening for names nothing answered to.
      $scope.nudgeTurn = function (dir) {
        if (!$scope.nudgeSel) { return; }
        bngApi.engineLua('raceManager.nudgeTurn(' + (dir < 0 ? -1 : 1) + ')');
      };

      $scope.nudgeLift = function (dir) {
        bngApi.engineLua('raceManager.nudgeLift(' + (dir >= 0 ? 1 : -1) + ')');
      };
      // A HELD arrow: Lua steps once, then moves it faster the longer it is held.
      // The repeat is a keep-alive, so a release this panel never sees (focus
      // lost) still ends it in Lua. The document mouseup catches a release off
      // the button.
      var liftTicker = null;
      function nudgeLiftStop() {
        if (!liftTicker) { return; }
        clearInterval(liftTicker);
        liftTicker = null;
        document.removeEventListener('mouseup', nudgeLiftStop, true);
        bngApi.engineLua('raceManager.nudgeLiftHold(0)');
      }
      $scope.nudgeLiftDown = function (dir, ev) {
        if (ev && ev.button !== 0) { return; }
        nudgeLiftStop();
        var call = 'raceManager.nudgeLiftHold(' + (dir >= 0 ? 1 : -1) + ')';
        bngApi.engineLua(call);
        liftTicker = setInterval(function () { bngApi.engineLua(call); }, 200);
        document.addEventListener('mouseup', nudgeLiftStop, true);
      };
      $scope.nudgeLiftUp = nudgeLiftStop;
      $scope.$on('$destroy', nudgeLiftStop);
      $scope.nudgeDelete = function () {
        if (!$scope.nudgeSel) { return; }
        bngApi.engineLua('raceManager.nudgeDelete()');
      };

      $scope.editorToggleVisualize = function () {
        bngApi.engineLua('raceManager.editorToggleVisualize()');
      };

      // Switch the editor's target list, applied locally too so the panel does
      // not wait for the echo.
      $scope.setEditorTarget = function (target) {
        $scope.selectedCp = null;
        $scope.editorTarget = editorTargetOf(target);
        bngApi.engineLua('raceManager.setEditorTarget("' + $scope.editorTarget + '")');
      };

      // Per-checkpoint override editing: pick a placed gate (1-based) and load
      // its current overrides (blank = inheriting the global default) into the
      // edit fields. Clicking the selected gate again collapses the editor.
      $scope.selectCheckpoint = function (index) {
        if ($scope.selectedCp === index) { $scope.selectedCp = null; return; }
        $scope.selectedCp = index;
        var wp = $scope.editorWaypoints()[index - 1] || {};
        $scope.cpEdit = {
          width:  (typeof wp.width === 'number') ? wp.width : '',
          height: (typeof wp.height === 'number') ? wp.height : '',
          depth:  (typeof wp.depth === 'number') ? wp.depth : '',
          length: (typeof wp.length === 'number') ? wp.length : ''
        };
      };

      // A pit stall's box. Its own call, not the gate override: a stall is
      // car-sized and has a length where a gate has height and depth.
      // 0 stands in for blank, which is the default size.
      $scope.applyPitSize = function () {
        if (!$scope.selectedCp) { return; }
        var w = parseFloat($scope.cpEdit.width)  || 0;
        var l = parseFloat($scope.cpEdit.length) || 0;
        bngApi.engineLua('raceManager.setPitStallSize('
          + $scope.selectedCp + ', ' + w + ', ' + l + ')');
      };
      $scope.resetPitSize = function () {
        if (!$scope.selectedCp) { return; }
        $scope.cpEdit.width = 3.5;
        $scope.cpEdit.length = 6;
        bngApi.engineLua('raceManager.setPitStallSize(' + $scope.selectedCp + ', 0, 0)');
      };

      // Push the edit fields to the client. A blank field clears that override
      // (the gate falls back to the global default). 0 stands in for "blank".
      $scope.applyCheckpointOverride = function () {
        if (!$scope.selectedCp) { return; }
        var w = parseFloat($scope.cpEdit.width)  || 0;
        var h = parseFloat($scope.cpEdit.height) || 0;
        var dRaw = parseFloat($scope.cpEdit.depth);
        var d = isFinite(dRaw) ? dRaw : '';
        bngApi.engineLua('raceManager.setCheckpointOverride('
          + $scope.selectedCp + ', ' + w + ', ' + h + ', '
          + (d === '' ? 'nil' : d) + ')');
      };

      // Reset the selected gate back to the global defaults (clear all overrides).
      $scope.resetCheckpointOverride = function () {
        if (!$scope.selectedCp) { return; }
        $scope.cpEdit = { width: '', height: '', depth: '' };
        bngApi.engineLua('raceManager.setCheckpointOverride('
          + $scope.selectedCp + ', 0, 0, nil)');
      };

      // A gate's size, as shown on its row. Every gate placed or loaded carries
      // its own now; the fallback is only reached by one from a layout saved
      // before that was true, and the client fills those in as it loads.
      $scope.cpDim = function (wp, field) {
        if (wp && typeof wp[field] === 'number') { return wp[field]; }
        if (field === 'length') { return 6; }
        if (field === 'width') { return $scope.settingsUi.width; }
        if (field === 'depth') { return $scope.settingsUi.depth; }
        return $scope.settingsUi.height;
      };
