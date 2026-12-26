      // The game's own vehicle selector, from either Garage view.
      $scope.openVehicleSelector = function () {
        bngApi.engineLua('raceManager.openVehicleSelector()');
      };
      // Module 4: capture the vehicle the admin is driving right now.
      $scope.whitelistCurrentVehicle = function () {
        bngApi.engineLua('raceManager.whitelistCurrentVehicle()');
      };
      // Your own copies, written on this PC: needs nothing from the server.
      $scope.openLocalResults = function () {
        bngApi.engineLua('raceManager.openLocalResults()');
      };
      $scope.openResults = function () {
        if (!$scope.resultsPath) { return; }
        bngApi.engineLua('raceManager.openResultsFolder(' + luaStr($scope.resultsPath) + ')');
      };

      $scope.clearGarage = function () {
        bngApi.engineLua('raceManager.clearGarage()');
      };

      // Open to everyone: the new car re-declares like any other. BY INDEX: the
      // parts are not on the broadcast, so the server sends that one car.
      $scope.takeGarageCar = function (g, replace) {
        if (!g || !g.index) { return; }
        bngApi.engineLua('raceManager.takeGarageCar(' + g.index + ', '
          + (replace ? 'true' : 'false') + ')');
      };

      // --- Saved garage sets ---------------------------------------------
      // The server owns every rule; these send and let the reply speak.
      $scope.saveGarageSet = function () {
        var name = ($scope.garageSetUi.name || '').trim();
        if (!name) { return; }
        bngApi.engineLua('raceManager.saveGarageSet(' + luaStr(name) + ')');
        $scope.garageSetUi.name = '';
      };
      // ADD merges a set into the list (a multi-class field from per-class sets).
      $scope.addGarageSet = function () {
        var name = $scope.garageSetUi.selected;
        if (!name) { return; }
        bngApi.engineLua('raceManager.loadGarageSet(' + luaStr(name) + ', true)');
      };
      $scope.loadGarageSet = function () {
        var name = $scope.garageSetUi.selected;
        if (!name) { return; }
        bngApi.engineLua('raceManager.loadGarageSet(' + luaStr(name) + ')');
      };
      $scope.deleteGarageSet = function () {
        var name = $scope.garageSetUi.selected;
        if (!name) { return; }
        bngApi.engineLua('raceManager.deleteGarageSet(' + luaStr(name) + ')');
        $scope.garageSetUi.selected = '';
      };

      // --- Saved rulesets ------------------------------------------------
      // The server owns the names, the cap and every refusal (rules.lua).
      function takeRulesets(r) {
        $scope.rulesets = {
          sets: toArray(r.sets),
          active: r.active || null,
          atDefaults: r.atDefaults === true
        };
        // A set deleted elsewhere must not stay selected.
        if ($scope.rulesetUi.selected
            && $scope.rulesets.sets.indexOf($scope.rulesetUi.selected) === -1) {
          $scope.rulesetUi.selected = '';
        }
      }
      // No name picks the server defaults.
      $scope.pickRuleset = function (name) {
        $scope.rulesetUi.selected = name || '';
        $scope.rulesetUi.defaults = !name;
      };
      $scope.rulesetPicked = function () {
        return $scope.rulesetUi.defaults || !!$scope.rulesetUi.selected;
      };
      // Saving under a name already kept replaces it: the button says so.
      $scope.rulesetNameTaken = function () {
        var name = ($scope.rulesetUi.name || '').trim().toLowerCase();
        return !!name && $scope.rulesets.sets.some(function (s) {
          return String(s).toLowerCase() === name;
        });
      };
      $scope.saveRuleset = function () {
        var name = ($scope.rulesetUi.name || '').trim();
        if (!name) { return; }
        bngApi.engineLua("raceManager.rulesetAction('save', " + luaStr(name) + ')');
        $scope.rulesetUi.name = '';
      };
      $scope.loadRuleset = function () {
        if ($scope.rulesetUi.defaults) {
          bngApi.engineLua("raceManager.rulesetAction('defaults', '')");
        } else if ($scope.rulesetUi.selected) {
          bngApi.engineLua("raceManager.rulesetAction('load', "
            + luaStr($scope.rulesetUi.selected) + ')');
        }
      };
      $scope.deleteRuleset = function () {
        var name = $scope.rulesetUi.selected;
        if (!name) { return; }
        bngApi.engineLua("raceManager.rulesetAction('delete', " + luaStr(name) + ')');
        $scope.rulesetUi.selected = '';
      };
      // Tag an entry with the class its car runs in. Blank clears it.
      $scope.applyGarageClass = function (index) {
        var v = $scope.garageClassUi.input[index];
        bngApi.engineLua('raceManager.setGarageClass(' + (index + 1) + ", '"
          + String(v === undefined || v === null ? '' : v).replace(/'/g, '') + "')");
      };
      // More than one class among the DRIVERS? Set when the field arrives (as
      // splitField): as a template function it was a scan per row per digest.
      $scope.hasClasses = false;
      function refreshHasClasses(drivers) {
        for (var i = 0; i < drivers.length; i++) {
          if (drivers[i].class) { $scope.hasClasses = true; return; }
        }
        $scope.hasClasses = false;
      }
      // A driver's class and their place in it, as one cell. The same shape
      // myHeatLabel uses, for the same reason: two numbers that are one fact.
      $scope.classLabel = function (row) {
        if (!row || !row.class) { return ''; }
        return row.class + (row.classPos ? (' P' + row.classPos) : '');
      };

      // DISPLAY NAMES. What the entry matches is untouched; `was` lets the
      // server refuse if the list moved under the editor.
      $scope.garageRenameOpen = function (index) {
        var g = $scope.garage[index];
        if (!g) { return; }
        $scope.garageNameUi = { index: index, name: g.label || '', was: g.label || '',
                                def: g['default'] || g.label || '', custom: !!g['default'] };
      };
      $scope.garageRenameCancel = function () { $scope.garageNameUi.index = null; };
      $scope.garageRenameSave = function (useDefault) {
        var r = $scope.garageNameUi;
        if (r.index === null) { return; }
        bngApi.engineLua('raceManager.setGarageName(' + (r.index + 1) + ', '
          + luaStr(useDefault ? '' : (r.name || '')) + ', ' + luaStr(r.was) + ')');
        r.index = null;
      };
      $scope.removeGarageEntry = function (index) {
        bngApi.engineLua('raceManager.removeGarageEntry(' + (index + 1) + ')');
      };
      $scope.toggleGarageEnforce = function () {
        bngApi.engineLua('raceManager.setGarageEnforce(' + (!$scope.garageEnforce) + ')');
      };
      $scope.setGarageMode = function (mode) {
        bngApi.engineLua('raceManager.setGarageMode("' + mode + '")');
      };

      // Drivers ruled out of the list: carOk false only (null is no answer yet).
      $scope.garageOffenders = function () {
        var out = [];
        for (var i = 0; i < $scope.drivers.length; i++) {
          var d = $scope.drivers[i];
          if (d.carOk === false && !d.spectating) { out.push(d); }
        }
        return out;
      };
