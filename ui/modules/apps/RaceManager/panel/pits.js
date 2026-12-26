      // Mandatory pit stops and the pit services. A blank box is mid-edit:
      // nothing is sent. `o` overrides: { missed, allow: {fuel,tires,repair}, change }.
      function sendPitStopRule(o) {
        o = o || {};
        var ui = $scope.settingsUi, r = $scope.pitStopRule;
        var n = parseInt(ui.pitStopsRequired, 10);
        var s = parseFloat(ui.pitStopSecs);
        var w = parseFloat(ui.pitWrongSecs);
        var rep = parseFloat(ui.pitRepairSecs);
        var tr = parseFloat(ui.pitTireSecs);
        var ts = parseFloat(ui.pitTireSetSecs);
        var f = parseFloat(ui.pitFuelSecs);
        var ft = parseFloat(ui.pitFuelTankSecs);
        var fl = parseInt(ui.pitFuelLimit, 10);
        if (isNaN(n)) { n = r.required; }
        if (isNaN(s)) { s = r.seconds; }
        if (isNaN(w)) { w = r.wrongStall; }
        if (isNaN(rep)) { rep = r.repair; }
        if (isNaN(tr)) { tr = r.tires; }
        if (isNaN(ts)) { ts = r.tireSet; }
        if (isNaN(f)) { f = r.fuel; }
        if (isNaN(ft)) { ft = r.fuelTank; }
        if (isNaN(fl)) { fl = r.fuelLimit; }
        var a = o.allow || { fuel: r.allowFuel, tires: r.allowTires, repair: r.allowRepair, lock: r.lockPlan };
        var allow = '{fuel=' + (a.fuel ? 'true' : 'false') + ',tires=' + (a.tires ? 'true' : 'false')
          + ',repair=' + (a.repair ? 'true' : 'false') + ',lock=' + (a.lock ? 'true' : 'false') + '}';
        bngApi.engineLua('raceManager.setPitStopRule(' + n + ', '
          + luaStr(o.missed || r.missed) + ', ' + s + ', ' + w + ', ' + rep + ', ' + f + ', ' + ft + ', ' + tr
          + ', ' + ts + ', ' + allow + ', ' + luaStr(o.change || r.tireChange) + ', ' + fl + ')');
      }
      // What drivers may pit for: flip Fuel, Tires or Repair.
      // 'lock': race control's strategy, every allowed service at every stop.
      $scope.togglePitAllow = function (name) {
        var r = $scope.pitStopRule;
        var a = { fuel: r.allowFuel, tires: r.allowTires, repair: r.allowRepair, lock: r.lockPlan };
        if (!(name in a)) { return; }
        a[name] = !a[name];
        sendPitStopRule({ allow: a });
      };
      // The finest tire change: 'set', 'pair' or 'single'.
      $scope.setTireChange = function (mode) {
        if (mode !== 'set' && mode !== 'pair' && mode !== 'single') { return; }
        sendPitStopRule({ change: mode });
      };
      $scope.applyPitStopRule = function () {
        var ui = $scope.settingsUi;
        if (isNaN(parseInt(ui.pitStopsRequired, 10))) { return; }
        var boxes = [ui.pitStopSecs, ui.pitWrongSecs, ui.pitRepairSecs, ui.pitTireSecs, ui.pitTireSetSecs,
          ui.pitFuelSecs, ui.pitFuelTankSecs, ui.pitFuelLimit];
        for (var i = 0; i < boxes.length; i++) {
          if (isNaN(parseFloat(boxes[i]))) { return; }
        }
        sendPitStopRule();
      };
      // A fuel stop's seconds for half a tank, as the admin set them.
      $scope.pitFuelHalf = function () {
        var r = $scope.pitStopRule;
        return Math.round((r.fuel + r.fuelTank * 0.5) * 10) / 10;
      };
      // This driver's next stop: flip Fuel, Tires or Repair (the client Lua owns it).
      $scope.togglePitService = function (name) {
        if (name !== 'fuel' && name !== 'repair' && name !== 'tires') { return; }
        bngApi.engineLua('raceManager.setPitService(' + luaStr(name) + ')');
      };
      $scope.pitPlanShown = function () {
        return $scope.pitRoute && $scope.pitRoute.length > 0 && !$scope.spectating;
      };
      // How full the next stop's fuel leaves the car: the next step.
      $scope.cyclePitFuelTo = function () {
        bngApi.engineLua('raceManager.setPitFuelTo()');
      };
      // The tires the next stop changes, with tire wear on: the next set.
      $scope.cyclePitTireSet = function () {
        bngApi.engineLua('raceManager.setPitTireSet()');
      };
      $scope.tireSetText = function () {
        var names = { all: 'All 4', front: 'Fronts', rear: 'Rears', left: 'Lefts', right: 'Rights',
          fl: 'Front left', fr: 'Front right', rl: 'Rear left', rr: 'Rear right' };
        return names[$scope.pitPlan.tireSet] || 'All 4';
      };
      // Tires on the menu: allowed, and something to fit (wear) or mend (a reset).
      $scope.pitTiresPossible = function () {
        var r = $scope.pitStopRule;
        return r.allowTires && ($scope.tireWear.on || r.allowRepair);
      };
      // The set button: only with wear on, a choice finer than the whole set,
      // and the strategy the driver's own.
      $scope.pitTireSetShown = function () {
        var r = $scope.pitStopRule;
        return $scope.tireWear.on && r.tireChange !== 'set' && !r.lockPlan;
      };
      // What stands in for a lost tire's figures: its last ones say nothing.
      $scope.tireLost = function (w) { return w.gone ? 'GONE' : w.flat ? 'FLAT' : ''; };
      // A tire's tread left, in percent.
      $scope.tireLeft = function (w) {
        return Math.max(0, Math.round((1 - (w.wear || 0)) * 100));
      };
      $scope.tireClass = function (w) {
        if ($scope.tireLost(w)) { return 'rm-tire-flat'; }
        if (!$scope.tires.wear) { return $scope.tireHeatClass(w); }
        var left = 1 - (w.wear || 0);
        return left > 0.5 ? 'rm-tire-ok' : left > 0.25 ? 'rm-tire-low' : 'rm-tire-worn';
      };
      // A tire's effective temperature, what its grip goes by.
      $scope.tireTemp = function (w) {
        var t = toArray(w.temp)[4];
        return typeof t === 'number' ? Math.round(t) + '°' : '';
      };
      // Against the working window, as the Tire Wear app colors it.
      function tireBand(w) {
        var t = toArray(w.temp)[4], win = w.window || $scope.tires.window;
        if (typeof t !== 'number' || !win) { return 'cold'; }
        return t > win.hi ? 'over' : t >= win.lo ? 'ok' : t >= (win.lo + win.air) / 2 ? 'warming' : 'cold';
      }
      var TIRE_BAND = { cold: 'cold', warming: 'warming', ok: 'at working heat', over: 'too hot' };
      $scope.tireHeatClass = function (w) { return 'rm-tire-' + tireBand(w); };
      $scope.tireTitle = function (w) {
        var p = [w.name];
        if (w.gone) { return w.name + ', gone'; }
        if ($scope.tires.wear) { p.push($scope.tireLeft(w) + '% tread'); }
        if ($scope.tires.warm) {
          p.push($scope.tireTemp(w) + 'C, ' + TIRE_BAND[tireBand(w)]);
        }
        if (w.flat) { p.push('flat'); }
        return p.join(', ');
      };
      // Tires, the admin's. Every switch and box goes at once, with `flip`
      // turned over; a blank box keeps the server's number.
      function sendTireWear(flip) {
        var ui = $scope.settingsUi, t = $scope.tireWear;
        var args = [];
        ['on', 'flat', 'warmup', 'resetFresh', 'brakeHeat', 'heatWear', 'overheat', 'brakeCooling',
          'optOut'].forEach(function (k) {
          args.push(k + '=' + ((k === flip) !== !!t[k] ? 'true' : 'false'));
        });
        var boxes = { rate: ui.tireWearRate, grip: ui.tireWearGrip, warmRate: ui.tireWarmupRate,
                      coldGrip: ui.tireColdGrip, hotGrip: ui.tireHotGrip };
        Object.keys(boxes).forEach(function (k) {
          var n = parseInt(boxes[k], 10);
          args.push(k + '=' + (isNaN(n) ? t[k] : n));
        });
        bngApi.engineLua('raceManager.setTireWear({' + args.join(',') + '})');
      }
      $scope.toggleTire = function (key) { sendTireWear(key); };
      // THE DRIVER'S OWN SWITCH: tires off for their car between events, where
      // race control allows it. Kept here and sent to Lua, which holds it in
      // force only while no event runs.
      $scope.tiresOff = loadPref('tiresOff', false) === true;
      function pushTiresOff() {
        bngApi.engineLua('if raceManager and raceManager.setTiresOff then '
          + 'raceManager.setTiresOff(' + ($scope.tiresOff ? 'true' : 'false') + ') end');
      }
      $scope.toggleTiresOff = function () {
        $scope.tiresOff = !$scope.tiresOff;
        savePref('tiresOff', $scope.tiresOff);
        pushTiresOff();
      };
      pushTiresOff();
      // THE DRIVER'S OWN VIEW of their tires: the figures behind the grip under
      // the Tire Wear app, kept here, and a log file, never kept: nobody should
      // find they have been writing one for weeks.
      $scope.tireDetails = loadPref('tireDetails', false) === true;
      function pushTireDetails() {
        bngApi.engineLua('if raceManager and raceManager.setTireDetails then '
          + 'raceManager.setTireDetails(' + ($scope.tireDetails ? 'true' : 'false') + ') end');
      }
      $scope.toggleTireDetails = function () {
        $scope.tireDetails = !$scope.tireDetails;
        savePref('tireDetails', $scope.tireDetails);
        pushTireDetails();
      };
      $scope.toggleTireLog = function () {
        bngApi.engineLua('if raceManager and raceManager.setTireLog then '
          + 'raceManager.setTireLog(' + ($scope.tires.logging ? 'false' : 'true') + ') end');
      };
      pushTireDetails();
      // THE DRIVER'S BRAKE COOLING, percent of stock. Lua keeps it for each model
      // of car, and refuses it while a session runs.
      $scope.brakeUi = { front: 100, rear: 100 };
      var coolingHeldUntil = 0, coolingTimer = null;
      $scope.applyBrakeCooling = function () {
        coolingHeldUntil = Date.now() + 1500;
        clearTimeout(coolingTimer);
        coolingTimer = setTimeout(function () {
          coolingTimer = null;
          bngApi.engineLua('if raceManager and raceManager.setBrakeCooling then raceManager.setBrakeCooling('
            + (parseInt($scope.brakeUi.front, 10) || 100) + ',' + (parseInt($scope.brakeUi.rear, 10) || 100) + ') end');
        }, 250);
      };
      $scope.stockBrakeCooling = function () {
        $scope.brakeUi.front = $scope.brakeUi.rear = 100;
        $scope.applyBrakeCooling();
      };
      $scope.brakeCoolingStock = function () {
        return Number($scope.brakeUi.front) === 100 && Number($scope.brakeUi.rear) === 100;
      };
      // What the setting is doing: the discs' heat at that end of the car.
      $scope.discTemp = function (c) { return typeof c === 'number' ? Math.round(c) + '°' : ''; };
      $scope.brakeCoolingTitle = function () {
        var c = $scope.tires.cooling || {};
        if (c.none) { return 'This car has no brake temperatures, so brake cooling changes nothing on it.'; }
        return 'Your brake cooling, in percent of stock, kept for this model of car. Less: hotter brakes, which fade, '
          + 'and warmer tires where race control has Brake heat on. More: colder brakes. The degrees are the discs now. '
          + (c.locked ? 'Locked while a session runs.' : 'Locked once a session starts.');
      };
      // What the switch turns off, as the server has it on.
      $scope.tiresOffName = function () {
        var t = $scope.tireWear;
        var name = t.on && t.warmup ? 'Tire wear and warm-up' : (t.warmup ? 'Tire warm-up' : (t.on ? 'Tire wear' : ''));
        if (!t.brakeCooling) { return name || 'Tire wear'; }
        return name ? name.replace(' and ', ', ') + ' and brake cooling' : 'Brake cooling';
      };
      $scope.applyTireWear = function () {
        var ui = $scope.settingsUi;
        var boxes = [ui.tireWearRate, ui.tireWearGrip, ui.tireWarmupRate, ui.tireColdGrip, ui.tireHotGrip];
        for (var i = 0; i < boxes.length; i++) {
          if (isNaN(parseInt(boxes[i], 10))) { return; }
        }
        sendTireWear();
      };
      $scope.setPitStopMissed = function (mode) {
        if (mode !== 'dsq' && mode !== 'time') { return; }
        sendPitStopRule({ missed: mode });
      };
      // The row badge: stops counted of those required, in a race with the
      // rule in force.
      $scope.pitStopsShown = function () {
        return $scope.sessionKind === 'race' && $scope.pitStopRule.active > 0;
      };
      $scope.pitStopsLabel = function (row) {
        return 'PIT ' + (row.pitCounted || 0) + '/' + $scope.pitStopRule.active;
      };
      $scope.pitStopsDone = function (row) {
        return (row.pitCounted || 0) >= $scope.pitStopRule.active;
      };
      // Start from the pit stalls: 'quali' or 'race', each its own switch.
      $scope.togglePitStart = function (kind) {
        var on = kind === 'quali' ? !$scope.qualiFromPits : !$scope.raceFromPits;
        bngApi.engineLua('raceManager.setPitStart(' + JSON.stringify(kind) + ', ' + on + ')');
      };
      // ...and which car goes in which stall: 'grid' or 'assigned'.
      $scope.pitStartOrder = function (kind) {
        return kind === 'quali' ? $scope.qualiPitOrder : $scope.racePitOrder;
      };
      $scope.setPitStartOrder = function (kind, order) {
        if (order !== 'grid' && order !== 'assigned') { return; }
        bngApi.engineLua('raceManager.setPitStart(' + JSON.stringify(kind) + ', nil, '
          + JSON.stringify(order) + ')');
      };
