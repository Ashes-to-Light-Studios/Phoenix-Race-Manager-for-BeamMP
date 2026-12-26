      // ------------------------------------------------------------------
      // Dragging a gate to reorder the route
      // ------------------------------------------------------------------
      // MOUSE EVENTS, NOT HTML5 DRAG-AND-DROP: BeamNG's CEF never delivers the
      // drag events (nothing errors, nothing moves). Move and up listen on the
      // DOCUMENT so a drag leaving the list still ends; down is delegated because
      // ng-repeat rebuilds the rows. Lua's reorderCheckpoint does the rest.
      var dragFrom = null;

      function rowIndexOf(node) {
        while (node && node !== $element[0]) {
          if (node.hasAttribute && node.hasAttribute('data-wp-index')) {
            var n = parseInt(node.getAttribute('data-wp-index'), 10);
            return isNaN(n) ? null : n;
          }
          node = node.parentNode;
        }
        return null;
      }

      // The row under the pointer right now. elementFromPoint rather than
      // ev.target: the pointer is over whatever is being dragged past, and
      // during a drag the target is wherever the mouse went down.
      function rowIndexAt(x, y) {
        return rowIndexOf(document.elementFromPoint(x, y));
      }

      function onDragMove(ev) {
        if (dragFrom === null) { return; }
        // Stops the gesture selecting the row text as the pointer sweeps down
        // the list, which otherwise highlights half the editor blue.
        ev.preventDefault();
        var over = rowIndexAt(ev.clientX, ev.clientY);
        $scope.$evalAsync(function () { $scope.dragOverIndex = over; });
      }

      function onDragUp(ev) {
        if (dragFrom === null) { return; }
        var to = rowIndexAt(ev.clientX, ev.clientY);
        var from = dragFrom;
        dragFrom = null;
        document.removeEventListener('mousemove', onDragMove, true);
        document.removeEventListener('mouseup', onDragUp, true);
        $scope.$evalAsync(function () {
          $scope.dragOverIndex = null;
          // reorderCheckpoint is 1-based and moves the item AT `from` to
          // position `to`, which is exactly "dropped on that row".
          if (from !== null && to !== null && from !== to) {
            $scope.reorderCheckpoint(from + 1, to + 1);
          }
        });
      }

      function onDragDown(ev) {
        // The GRIP starts a drag, not the whole row: the row already has a click
        // that opens its size controls, and a row-wide drag would make opening
        // one a coin toss between the two.
        var onGrip = ev.target && ev.target.classList
          && ev.target.classList.contains('rm-editor-grip');
        if (!onGrip || ev.button !== 0) { return; }
        var idx = rowIndexOf(ev.target);
        if (idx === null) { return; }
        dragFrom = idx;
        ev.preventDefault();
        ev.stopPropagation();
        // Capture phase, so the drag owns the pointer even over controls inside
        // the rows it is passing across.
        document.addEventListener('mousemove', onDragMove, true);
        document.addEventListener('mouseup', onDragUp, true);
        $scope.$evalAsync(function () { $scope.dragOverIndex = idx; });
      }

      $scope.dragOverIndex = null;
      $element[0].addEventListener('mousedown', onDragDown);

      // ------------------------------------------------------------------
      // Branch gates (editor)
      // ------------------------------------------------------------------
      // One picker menu open at a time, so one key; a DOM dropdown (CEF).
      $scope.laneMenuOpen = function (key) { return $scope.laneUi.menu === key; };
      $scope.laneToggleMenu = function (key) {
        $scope.laneUi.menu = ($scope.laneUi.menu === key) ? null : key;
      };
      $scope.pickBranchSlot = function (s) {
        $scope.laneUi.menu = null;
        $scope.setBranchSlot(s);
      };
      $scope.pickGateSlot = function (index, s) {
        $scope.laneUi.menu = null;
        $scope.setBranchGateSlot(index, s);
      };
      $scope.pickFirstCheckpoint = function (s) {
        $scope.laneUi.menu = null;
        bngApi.engineLua('raceManager.setFirstCheckpoint(' + (parseInt(s, 10) || 1) + ')');
      };
      $scope.pickPitFirstCheckpoint = function (s) {
        $scope.laneUi.menu = null;
        bngApi.engineLua('raceManager.setPitFirstCheckpoint(' + (parseInt(s, 10) || 1) + ')');
      };
      // ------------------------------------------------------------------
      // Sectors (editor)
      // ------------------------------------------------------------------
      // A sector end as Lua reads it: the line is 0, and so is a number that
      // has become the last gate (the line moved onto it).
      function sectorKey(v) {
        v = parseInt(v, 10) || 0;
        return (v <= 0 || v >= $scope.routeWaypoints.length) ? 0 : v;
      }
      // In running order: a sector starts at the line or a checkpoint, and ends
      // at a checkpoint or the line.
      $scope.sectorStarts = function () {
        var out = [0];
        for (var i = 1; i < $scope.routeWaypoints.length; i++) { out.push(i); }
        return out;
      };
      $scope.sectorEnds = function () {
        var out = [];
        for (var i = 1; i < $scope.routeWaypoints.length; i++) { out.push(i); }
        out.push(0);
        return out;
      };
      // The line is a start/finish on a circuit, and on a stage the start at
      // one end and the finish at the other.
      $scope.sectorFromName = function (v) {
        if (sectorKey(v) === 0) { return $scope.pointToPoint ? 'Start' : 'Start/finish'; }
        return 'CP ' + sectorKey(v);
      };
      $scope.sectorToName = function (v) {
        if (sectorKey(v) === 0) { return $scope.pointToPoint ? 'Finish' : 'Start/finish'; }
        return 'CP ' + sectorKey(v);
      };
      $scope.sectorEmpty = function (sec) {
        return !!sec && sectorKey(sec.from) === sectorKey(sec.to);
      };
      $scope.sectorKeyOf = function (v) { return sectorKey(v); };
      $scope.addSector = function () {
        bngApi.engineLua('raceManager.addSector()');
      };
      $scope.removeSector = function (index) {
        bngApi.engineLua('raceManager.removeSector(' + (parseInt(index, 10) || 0) + ')');
      };
      // One end at a time; Lua leaves the other where it is.
      $scope.pickSectorEnd = function (index, which, v) {
        $scope.laneUi.menu = null;
        var n = parseInt(v, 10) || 0;
        bngApi.engineLua('raceManager.setSector(' + (parseInt(index, 10) || 0) + ', '
          + (which === 'from' ? n + ', nil' : 'nil, ' + n) + ')');
      };
      // What a row of the gate list says about sectors: the ones ending and
      // starting at that gate. `gate` is its number; the last one is the line.
      $scope.sectorBadge = function (gate) {
        if (!$scope.sectors.length) { return ''; }
        var key = sectorKey(gate === $scope.routeWaypoints.length ? 0 : gate);
        var ends = [], starts = [];
        for (var i = 0; i < $scope.sectors.length; i++) {
          var sec = $scope.sectors[i];
          if ($scope.sectorEmpty(sec)) { continue; }
          if (sectorKey(sec.to) === key) { ends.push('S' + (i + 1)); }
          if (sectorKey(sec.from) === key) { starts.push('S' + (i + 1)); }
        }
        var parts = [];
        if (ends.length) { parts.push(ends.join(', ') + ' ends'); }
        if (starts.length) { parts.push(starts.join(', ') + ' starts'); }
        return parts.join(' · ');
      };
      // The last gate is the line, and the picker offers it by that name.
      $scope.checkpointName = function (s) {
        return s === $scope.routeWaypoints.length ? 'Start/finish' : 'CP ' + s;
      };
      $scope.setBranchSlot = function (slot) {
        bngApi.engineLua('raceManager.setBranchSlot(' + (parseInt(slot, 10) || 1) + ')');
      };
      $scope.setBranchGateSlot = function (index, slot) {
        bngApi.engineLua('raceManager.setBranchGateSlot(' + index + ', '
          + (parseInt(slot, 10) || 1) + ')');
      };
      $scope.removeBranchGate = function (index) {
        bngApi.engineLua('raceManager.removeBranchGate(' + (parseInt(index, 10) || 0) + ')');
      };
      // Every checkpoint on the main route, so the pickers can offer them by number.
      $scope.routeSlots = function () {
        var out = [];
        for (var i = 1; i <= $scope.routeWaypoints.length; i++) { out.push(i); }
        return out;
      };
      // How many other ways there are through a checkpoint - drawn beside the main
      // gate in the route list, so an admin can see which corners are taken two ways.
      $scope.slotBranchCount = function (slot) {
        var n = 0;
        for (var i = 0; i < $scope.branches.length; i++) {
          if ($scope.branches[i].slot === slot) { n++; }
        }
        return n;
      };

      // ------------------------------------------------------------------
      // Taking things back, and building a grid without driving it
      // ------------------------------------------------------------------
      $scope.removeCheckpoint = function (i) {
        bngApi.engineLua('raceManager.removeCheckpoint(' + i + ')');
      };
      $scope.insertCheckpoint = function (i) {
        bngApi.engineLua('raceManager.insertCheckpoint(' + i + ')');
      };
      // The symbol for the NEXT marker placed (no index) or one already down.
      $scope.setMarkerKind = function (kind, index) {
        if (!kind) { return; }
        bngApi.engineLua('raceManager.setMarkerKind(' + luaStr(kind)
          + (index === undefined || index === null ? '' : ', ' + index) + ')');
      };
      $scope.markerLabelOf = function (kind) {
        return $scope.markerLabels[kind] || kind || '';
      };
      // What the next prop is (no index), or swap a placed one.
      $scope.setPropKind = function (kind, index) {
        if (!kind) { return; }
        $scope.laneUi.menu = null;
        bngApi.engineLua('raceManager.setPropKind(' + luaStr(kind)
          + (index === undefined || index === null ? '' : ', ' + index) + ')');
      };
      $scope.propLabelOf = function (kind) {
        return $scope.propLabels[kind] || kind || '';
      };
      $scope.setPropSolid = function (index, on) {
        bngApi.engineLua('raceManager.setPropSolid(' + index + ', ' + (on ? 'true' : 'false') + ')');
      };
      $scope.flipProp = function (index) {
        bngApi.engineLua('raceManager.flipProp(' + index + ')');
      };
      // The glyph the BUTTON shows. Deliberately not the same drawing as the
      // one on the board: this is a 12px label in a row of seven, and the
      // in-world symbol is line geometry sized to read at two hundred meters.
      $scope.markerGlyph = function (kind) {
        return ({ right: '→', left: '←', up: '↑', down: '↓',
                  uturn: '↰', splitRight: '⤴', splitLeft: '⤳', pit: 'P' })[kind] || '?';
      };

      $scope.reorderCheckpoint = function (from, to) {
        var list = $scope.editorWaypoints();
        if (to < 1 || to > list.length) { return; }
        bngApi.engineLua('raceManager.reorderCheckpoint(' + from + ', ' + to + ')');
      };
      // NOT generateGrid: that key is the Generate Grid button further down, and
      // the later definition wins.
      $scope.generateStartPositions = function () {
        var g = $scope.gridGen;
        bngApi.engineLua('raceManager.generateStartPositions('
          + (parseInt(g.count, 10) || 0) + ', '
          + (parseFloat(g.spacing) || 8) + ', ' + (parseFloat(g.stagger) || 6) + ', '
          + (parseInt(g.from, 10) || 0) + ', ' + (parseInt(g.width, 10) || 2) + ')');
      };
      $scope.pickGridAnchor = function (slot) {
        $scope.laneUi.menu = null;
        $scope.gridGen.from = slot;
      };
      $scope.gridAnchorLabel = function () {
        return $scope.gridGen.from ? ('Slot P' + $scope.gridGen.from) : 'My car';
      };
      // Dragged live, so it goes straight to the client Lua on every change: the
      // grid moves under the slider rather than after it.
      $scope.respaceGrid = function () {
        var g = $scope.gridGen;
        bngApi.engineLua('raceManager.respaceGrid(' + (parseFloat(g.spacing) || 8)
          + ', ' + (parseFloat(g.stagger) || 6) + ', ' + (parseInt(g.width, 10) || 2) + ')');
      };
      // How many rows the generated block comes out as, so the width slider says
      // what it is actually doing to the grid.
      $scope.gridRows = function () {
        var w = parseInt($scope.gridGen.width, 10) || 1;
        return Math.ceil((parseInt($scope.gridGen.count, 10) || 0) / w);
      };
      $scope.flipStartPositions = function () {
        var r = $scope.laneRange;
        bngApi.engineLua('raceManager.flipStartPositions(' + (parseInt(r.from, 10) || 1) + ', '
          + (parseInt(r.to, 10) || $scope.startPositions.length) + ')');
      };

      // Adjust a placed gate: stand the car on it, or move it to the car.
      $scope.previewCheckpoint = function (i) {
        bngApi.engineLua('raceManager.previewCheckpoint(' + i + ')');
      };
      $scope.moveCheckpoint = function (i) {
        bngApi.engineLua('raceManager.moveCheckpoint(' + i + ')');
      };

      // Start positions are placements, not gates: the width/height override
      // editor does not apply to them.
      $scope.editingGrid = function () { return $scope.editorTarget === 'start'; };

      // --- the arena's half of Place mode ---------------------------------
      // Which arena list the mouse edits; the SAME editorTarget (one Place mode).
      $scope.derbyPlaceTarget = function (target) {
        $scope.setEditorTarget(target);
      };
      $scope.derbyPlacing = function () {
        return $scope.editorTarget === 'derbyMarker'
            || $scope.editorTarget === 'derbyStart'
            || $scope.editorTarget === 'derbyCenter';
      };
      // Turning Place on from the arena panel has to pick a list as well, or
      // the mode comes up still pointed at the race track's checkpoints and the
      // first click moves a gate on another tab.
      $scope.toggleDerbyNudge = function () {
        if (!$scope.nudgeOn && !$scope.derbyPlacing()) {
          $scope.setEditorTarget($scope.derby.boundaryMode === 'rect'
            ? 'derbyCenter' : 'derbyMarker');
        }
        $scope.toggleNudge();
      };
