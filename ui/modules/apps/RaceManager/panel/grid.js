      // A gate takes its size when it is placed, from the gate before it, and is
      // edited on its own row: resizing one gate never moves another.

      $scope.setGridMode = function (mode) {
        bngApi.engineLua('raceManager.setGridMode("' + mode + '")');
      };
      $scope.gridModeLabel = function () {
        if ($scope.gridMode === 'random')  { return 'Random draw'; }
        if ($scope.gridMode === 'custom')  { return 'Custom order'; }
        if ($scope.gridMode === 'reverse') { return 'Reversed quali order'; }
        return 'Qualifying order';
      };
      // The qualifying order is the grid only under 'quali'.
      $scope.qualiOrderIsGrid = function () { return $scope.gridMode === 'quali'; };
      // Custom grid: pin one driver to one slot.
      $scope.pinGridSlot = function (row) {
        var n = parseInt($scope.gridUi.slot[row.id], 10);
        if (!n || n < 1) { return; }
        bngApi.engineLua('raceManager.setDriverGridSlot(' + row.id + ', ' + n + ')');
      };
      // The custom-order boxes only make sense before the lights go out.
      $scope.canEditGrid = function () {
        return $scope.isAdmin && $scope.gridMode === 'custom'
          && $scope.phase !== 'countdown' && $scope.phase !== 'racing';
      };
      $scope.toggleNametags = function () {
        bngApi.engineLua('raceManager.setNametags(' + (!$scope.nametags) + ')');
      };
      $scope.toggleGhostQuali = function () {
        bngApi.engineLua('raceManager.setGhostQuali(' + (!$scope.ghostQuali) + ')');
      };
      $scope.toggleGhostQualiInvisible = function () {
        bngApi.engineLua('raceManager.setGhostQuali(' + $scope.ghostQuali + ', '
          + (!$scope.ghostQualiInvisible) + ')');
      };
      $scope.setCrashDamage = function (mode) {
        bngApi.engineLua('raceManager.setCrashDamage("' + mode + '")');
      };
      $scope.toggleDrafting = function () {
        bngApi.engineLua('raceManager.setDrafting(' + (!$scope.drafting) + ')');
      };
