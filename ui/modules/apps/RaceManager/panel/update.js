      // ------------------------------------------------------------------
      // Bridge: LUA -> UI
      // ------------------------------------------------------------------
      // In or out of the field. On this driver's own send and the client's route
      // push; everybody's broadcast has none, and changes nothing.
      function takeSpectating(data) {
        if (typeof data.youSpectating === 'boolean') { $scope.spectating = data.youSpectating; }
      }

      $scope.$on('RaceManagerUpdate', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          var prevPhase = $scope.phase;
          $scope.phase = data.phase || 'waiting';
          if (prevPhase !== $scope.phase) { menuSessionEdge(); }
          // Lua keeps no preferences, so it hears the sound and gate settings
          // once a server is talking to this panel, in case it loaded after the panel.
          if (!soundSent) { soundSent = true; pushSound(); pushGates(); }
          $scope.flag = (data.flag === 'yellow' || data.flag === 'red') ? data.flag : 'green';
          // Read here, on the broadcast that arrives on a clock (the route push
          // only fires at gates).
          if (data.driverFlag) { $scope.driverFlag = data.driverFlag; }
          // Which session the shared lifecycle is running (the view switches on
          // it).
          $scope.sessionKind = data.sessionKind === 'quali' ? 'quali' : 'race';
          if (typeof data.sessionLaps === 'number') { $scope.sessionLaps = data.sessionLaps; }
          $scope.raceTime = data.raceTime || 0;
          // The race clock, which is not raceTime: it starts at the green, not at
          // the release, and stands still under a red flag.
          $scope.raceClock = (typeof data.raceClock === 'number') ? data.raceClock : null;
          $scope.clockStopped = !!data.clockStopped;
          // Who holds the session's fastest lap. One id, compared per row when
          // the table renders - no scan, and no second sorted copy of the field.
          $scope.bestLapPid = (data.bestLapPid === undefined) ? null : data.bestLapPid;
          // The PUBLIC track's type. A practice track keeps its own (the route
          // push carries it).
          if (!$scope.practice) {
            if (typeof data.pointToPoint === 'boolean') { $scope.pointToPoint = data.pointToPoint; }
            if (typeof data.dragStrip === 'boolean') { $scope.dragStrip = data.dragStrip; }
          }
          if (typeof data.layoutName === 'string') { $scope.loadedLayout = data.layoutName; }
          // {} offline, where Lua sends no drivers.
          var rows = toArray(data.drivers);
          $scope.everyDriver = rows;
          $scope.drivers = rows.filter(function (d) { return !d.unlisted; });
          $scope.notInField = rows.filter(function (d) { return !!d.unlisted; });
          // The broadcast board's buckets, cut once per broadcast.
          splitField($scope.drivers);
          // Note gains/losses before the table re-renders, so the arrows in the
          // position column reflect this very update.
          trackPositionChanges($scope.drivers);
          // Whether the class column exists at all, decided once per broadcast
          // rather than once per row per digest.
          refreshHasClasses($scope.drivers);
          // League teams: on targeted sends and the broadcast after a change,
          // absent otherwise (keep what we have). An admin's own sends carry
          // every entry too.
          if (data.teams !== undefined && data.teams !== null) { takeTeams(data.teams); }
          if (data.teamEntries) { takeTeamEntries(data.teamEntries); }
          else if ($scope.adminTab === 'teams' && $scope.isAdmin) { teamsRebuildDrivers(); }
          // Saved rulesets: admins' own sends and the broadcast after a change,
          // absent otherwise (keep what we have).
          if (data.rulesets) { takeRulesets(data.rulesets); }
          // The event loop: absent when none runs. The saved ones: admins' own sends.
          takeLoop(data.loop);
          takeSpectating(data);
          if (data.loops) { takeLoops(data.loops); }
          takeBots(data.bots);
          // Re-seed the distance box when the server's value moves (clamped, or
          // set by another admin).
          if (typeof data.totalLaps === 'number') {
            if ($scope.totalLaps !== data.totalLaps) { $scope.settingsUi.laps = data.totalLaps; }
            $scope.totalLaps = data.totalLaps;
          }
          // ...but never GO, which owns its lifetime on a timer (a race's 3 Hz
          // broadcast wiped it). The counts still clear here.
          if ($scope.phase !== 'countdown' && $scope.countdown !== 0) {
            $scope.countdown = null;
          }
          // League regulations mirrored from the server (Modules 1, 2 & 4).
          if (typeof data.maxResets === 'number') {
            if ($scope.maxResets !== data.maxResets) { $scope.settingsUi.resets = data.maxResets; }
            $scope.maxResets = data.maxResets;
          }
          if (data.resetMode === 'checkpoint' || data.resetMode === 'inplace') {
            $scope.resetMode = data.resetMode;
          }
          // An older server sends none: BeamNG's reset, which refuels.
          $scope.resetRefuel = data.resetRefuel !== false;
          // Checkpoint skips. Each box is re-seeded only when the server's value
          // MOVED, so typing survives the broadcast. No cpSkip: an older server.
          var cs = data.cpSkip || null;
          $scope.cpSkipEnabled = !!(cs && cs.enabled);
          if (cs) {
            if (typeof cs.warnings === 'number') {
              if ($scope.cpSkipWarnings !== cs.warnings) { $scope.settingsUi.cpSkipWarnings = cs.warnings; }
              $scope.cpSkipWarnings = cs.warnings;
            }
            if (cs.type === 'time' || cs.type === 'lift' || cs.type === 'liftAndTime') {
              $scope.cpSkipType = cs.type;
            }
            if (typeof cs.penaltySec === 'number') {
              if ($scope.cpSkipPenaltySec !== cs.penaltySec) { $scope.settingsUi.cpSkipPenaltySec = cs.penaltySec; }
              $scope.cpSkipPenaltySec = cs.penaltySec;
            }
            if (typeof cs.liftSec === 'number') {
              if ($scope.cpSkipLiftSec !== cs.liftSec) { $scope.settingsUi.cpSkipLiftSec = cs.liftSec; }
              $scope.cpSkipLiftSec = cs.liftSec;
            }
            if (typeof cs.liftWindow === 'number') {
              if ($scope.cpSkipLiftWindow !== cs.liftWindow) { $scope.settingsUi.cpSkipLiftWindow = cs.liftWindow; }
              $scope.cpSkipLiftWindow = cs.liftWindow;
            }
            // Serving in the pits: the rule as set (the buttons), the rule in
            // force (the label) and the loaded layout's stalls.
            if (cs.pitServe === 'off' || cs.pitServe === 'optional' || cs.pitServe === 'required') {
              $scope.cpSkipPitServe = cs.pitServe;
            }
            $scope.cpSkipPitMode = (cs.pitMode === 'optional' || cs.pitMode === 'required') ? cs.pitMode : 'off';
            $scope.cpSkipPitStalls = typeof cs.pitStalls === 'number' ? cs.pitStalls : 0;
            if (typeof cs.pitLaps === 'number') {
              if ($scope.cpSkipPitLaps !== cs.pitLaps) { $scope.settingsUi.cpSkipPitLaps = cs.pitLaps; }
              $scope.cpSkipPitLaps = cs.pitLaps;
            }
            if (cs.liftUnserved === 'time' || cs.liftUnserved === 'black') {
              $scope.cpSkipLiftUnserved = cs.liftUnserved;
            }
            $scope.cpSkipLiftBlack = cs.liftBlack === true;
          }
          // Track limits, each box re-seeded only when the server's value moved.
          var tl = data.trackLimits || null;
          $scope.trackLimit.enabled = !!(tl && tl.enabled);
          if (tl && typeof tl.warnings === 'number') {
            if ($scope.trackLimit.warnings !== tl.warnings) { $scope.settingsUi.limitWarnings = tl.warnings; }
            $scope.trackLimit.warnings = tl.warnings;
          }
          if (tl && typeof tl.keep === 'number') {
            if ($scope.trackLimit.keep !== tl.keep) { $scope.settingsUi.limitKeep = tl.keep; }
            $scope.trackLimit.keep = tl.keep;
          }
          $scope.myCpSkip = data.myCpSkip || null;
          // Black flags, each box re-seeded only when the server's value moved.
          var bf = data.bf || null;
          if (bf) {
            if (typeof bf.seconds === 'number') {
              if ($scope.bf.seconds !== bf.seconds) { $scope.settingsUi.bfSeconds = bf.seconds; }
              $scope.bf.seconds = bf.seconds;
            }
            if (typeof bf.laps === 'number') {
              if ($scope.bf.laps !== bf.laps) { $scope.settingsUi.bfLaps = bf.laps; }
              $scope.bf.laps = bf.laps;
            }
            $scope.bf.stalls = typeof bf.stalls === 'number' ? bf.stalls : 0;
          }
          $scope.myBlack = data.myBlack || null;
          $scope.jokerEnabled = !!data.jokerEnabled;
          if (data.jokerExtra === 'time' || data.jokerExtra === 'dsq') {
            var jxs = typeof data.jokerExtraSeconds === 'number' ? data.jokerExtraSeconds : 30;
            // The box follows the server only when its value moved.
            if ($scope.jokerExtra.seconds !== jxs) { $scope.settingsUi.jokerExtraSecs = jxs; }
            $scope.jokerExtra = { mode: data.jokerExtra, seconds: jxs };
          }
          $scope.jokerLap1 = !!data.jokerLap1;
          $scope.freeStart = !!data.freeStart;
          if (data.jumpStartPenalty === 'time' || data.jumpStartPenalty === 'joker') {
            var jss = typeof data.jumpStartSeconds === 'number' ? data.jumpStartSeconds : 5;
            if ($scope.jumpStart.seconds !== jss) { $scope.settingsUi.jumpSecs = jss; }
            $scope.jumpStart = { mode: data.jumpStartPenalty, seconds: jss };
          }
          if (data.resetRule && typeof data.resetRule === 'object') {
            var rr = data.resetRule, ro = $scope.resetRule;
            var rn = {
              enabled: rr.enabled === true,
              seconds: typeof rr.seconds === 'number' ? rr.seconds : ro.seconds,
              serve: (rr.serve === 'required' || rr.serve === 'optional' || rr.serve === 'off') ? rr.serve : ro.serve,
              mode: (rr.mode === 'required' || rr.mode === 'optional') ? rr.mode : 'off',
              laps: typeof rr.laps === 'number' ? rr.laps : ro.laps,
              tail: rr.tail !== false,
              before: typeof rr.before === 'number' ? rr.before : ro.before
            };
            // The boxes follow the server only when its value moved.
            if (ro.seconds !== rn.seconds) { $scope.settingsUi.resetPenSecs = rn.seconds; }
            if (ro.laps !== rn.laps) { $scope.settingsUi.resetPenLaps = rn.laps; }
            if (ro.before !== rn.before) { $scope.settingsUi.resetTailBefore = rn.before; }
            $scope.resetRule = rn;
          }
          $scope.paceLap = !!data.paceLap;
          $scope.pacing = !!data.pacing;
          $scope.greenReady = !!data.greenReady;
          $scope.caution = !!data.caution;
          $scope.cautionLaps = data.cautionLaps || 0;
          $scope.cautionPending = !!data.cautionPending;
          $scope.restartPending = !!data.restartPending;
          $scope.luckyDog = !!data.luckyDog;
          $scope.lapsBack = !!data.lapsBack;
          $scope.blueFlags = data.blueFlags !== false;
          $scope.cautionLucky = data.cautionLucky || null;
          $scope.cautionMode = data.cautionMode === 'call' ? 'call' : 'line';
          // The caution speed, the box in this admin's units, re-seeded only
          // when the number it shows moved, so typing survives.
          $scope.myUnits = (data.myUnits === 'mph' || data.myUnits === 'kmh') ? data.myUnits : null;
          if (typeof data.mySpeedText === 'string') { $scope.mySpeedText = data.mySpeedText; }
          $scope.mySlow = data.mySlow || null;
          $scope.myRacingBack = data.myRacingBack === true;
          $scope.myCatchUp = data.myCatchUp === true;
          $scope.myPaceFree = data.myPaceFree === true;
          var letBy = typeof data.myLetBy === 'string' ? data.myLetBy : null;
          if (letBy !== ($scope.letByBand && $scope.letByBand.names)) {
            $scope.letByBand = letBy ? { kind: 'flag', color: 'yellow', names: letBy,
              msg: 'LET ' + letBy + ' PASS', sub: 'You passed them under caution' } : null;
          }
          if (data.cautionSpeed && typeof data.cautionSpeed.v === 'number') {
            var csp = data.cautionSpeed;
            $scope.cautionSpeed = { v: csp.v, unit: csp.unit === 'kmh' ? 'kmh' : 'mph', warn: csp.warn === true,
              limiter: csp.limiter === true, leader: csp.leader === true,
              only: csp.leader === true && csp.only === true,
              gap: typeof csp.gap === 'number' ? csp.gap : 20 };
            if ($scope.cautionSpeed.gap !== cautionGapShown) {
              cautionGapShown = $scope.cautionSpeed.gap;
              $scope.settingsUi.cautionCatchGap = cautionGapShown;
            }
            var shown = speedIn(csp.v, $scope.cautionSpeed.unit, $scope.cautionSpeedUnit());
            if (shown !== cautionSpeedShown) {
              cautionSpeedShown = shown;
              $scope.settingsUi.cautionSpeed = shown;
            }
          }
          // The pit lane speed the same way; an older server sends none.
          if (data.pitSpeed && typeof data.pitSpeed.v === 'number') {
            var psp = data.pitSpeed;
            $scope.pitSpeed = { v: psp.v, unit: psp.unit === 'kmh' ? 'kmh' : 'mph',
              limiter: psp.limiter === true, radius: typeof psp.radius === 'number' ? psp.radius : 15 };
            var pshown = speedIn(psp.v, $scope.pitSpeed.unit, $scope.pitSpeedUnit());
            if (pshown !== pitSpeedShown) {
              pitSpeedShown = pshown;
              $scope.settingsUi.pitSpeed = pshown;
            }
            if ($scope.pitSpeed.radius !== pitRadiusShown) {
              pitRadiusShown = $scope.pitSpeed.radius;
              $scope.settingsUi.pitLaneRadius = pitRadiusShown;
            }
          } else {
            $scope.pitSpeed.limiter = false;
          }
          if (typeof data.myPitSpeedText === 'string') { $scope.myPitSpeedText = data.myPitSpeedText; }
          $scope.pitLaneMode = (data.pitLaneMode === 'gates' || data.pitLaneMode === 'stalls') ? data.pitLaneMode : null;
          $scope.myLimiter = data.myLimiter || null;
          // THROUGH toArray: nil while there are none, {} if Lua sends it empty.
          $scope.cautionPasses = toArray(data.cautionPasses);
          $scope.ucOwed = $scope.cautionPasses.filter(function (p) { return !p.restored; });
          $scope.ucBackCount = $scope.cautionPasses.length - $scope.ucOwed.length;
          // Re-seeded only when the server's value MOVED, so typing survives.
          if ($scope.heatCount !== (data.heatCount || 0)) {
            $scope.settingsUi.heats = data.heatCount || 0;
          }
          if ($scope.heatTransfer !== (data.heatTransfer || 0)) {
            $scope.settingsUi.transfer = data.heatTransfer || 0;
          }
          $scope.heatCount = data.heatCount || 0;
          $scope.heatTransfer = data.heatTransfer || 0;
          $scope.heatCurrent = data.heatCurrent || 0;
          $scope.heatsDrawn = !!data.heatsDrawn;
          if ($scope.heatLaps !== (data.heatLaps || 0)) {
            $scope.settingsUi.heatLaps = data.heatLaps || 0;
          }
          $scope.heatLaps = data.heatLaps || 0;
          $scope.extraLaps = data.extraLaps || 0;
          if (typeof data.cautionLastLaps === 'number') {
            if ($scope.cautionLastLaps !== data.cautionLastLaps) {
              $scope.settingsUi.cautionLastLaps = data.cautionLastLaps;
            }
            $scope.cautionLastLaps = data.cautionLastLaps;
          }
          if (typeof data.gwcAttempts === 'number') {
            if ($scope.gwcAttempts !== data.gwcAttempts) {
              $scope.settingsUi.gwcAttempts = data.gwcAttempts;
            }
            $scope.gwcAttempts = data.gwcAttempts;
          }
          $scope.gwcTried = data.gwcTried || 0;
          $scope.heatDraw = data.heatDraw || 'quali';
          // Does the loaded track have other lanes at all? Decides whether the
          // leaderboard shows a Line column - on an ordinary circuit it is a
          // column that would say the same thing on every row.
          $scope.hasBranches = !!data.hasBranches;
          // Joker gates the LOADED TRACK has, which is not the same as the ones
          // this client happens to have placed in its editor: the toggle has to
          // reflect what the server would actually enforce.
          $scope.jokerGates = data.jokerGates || 0;
          // Race entry + starting grid.
          $scope.entrants = data.entrants || 0;
          $scope.gridMode = data.gridMode || 'quali';
          $scope.startSlots = data.startSlots || 0;
          // The ready check. myStatus and myGridPos are this client's own row,
          // added by the extension, which is the one that knows its server id.
          $scope.readyCheck = data.readyCheck !== false;
          $scope.myStatus = data.myStatus || null;
          $scope.myGridPos = data.myGridPos || null;
          $scope.myJoinable = data.myJoinable === true;
          $scope.myNoCar = data.myNoCar === true;
          if (data.phase !== 'grid'
              && ($scope.readyUi.confirm === 'countdown' || $scope.readyUi.confirm === 'race')) {
            $scope.readyUi.confirm = null;
          }
          // Qualifying rules. The inputs are re-seeded the same way the laps
          // and resets fields are: only when the server's value actually moved,
          // so an edit in progress is never yanked out from under the admin.
          $scope.ghostQuali = !!data.ghostQuali;
          $scope.ghostQualiInvisible = !!data.ghostQualiInvisible;
          // Only false is off: a server without the switch leaves it on.
          $scope.drafting = data.drafting !== false;
          $scope.crashDamage = data.crashDamage || null;
          $scope.hitsOn = data.hitsOn === true;
          if (data.hitRules && typeof data.hitRules === 'object') { seedHitRules(data.hitRules); }
          takeReview(data.review, data.myPid);
          // The Auto practice switch; null from a server without it.
          $scope.autoPractice = (typeof data.autoPractice === 'boolean') ? data.autoPractice : null;
          $scope.qualiFromPits = !!data.qualiFromPits;
          $scope.raceFromPits = !!data.raceFromPits;
          $scope.qualiPitOrder = data.qualiPitOrder === 'assigned' ? 'assigned' : 'grid';
          $scope.racePitOrder = data.racePitOrder === 'assigned' ? 'assigned' : 'grid';
          if (data.pitStopRule && typeof data.pitStopRule.required === 'number') {
            var psr = data.pitStopRule;
            var wrong = typeof psr.wrongStall === 'number' ? psr.wrongStall : 5;
            var repair = typeof psr.repair === 'number' ? psr.repair : 5;
            var tires = typeof psr.tires === 'number' ? psr.tires : 1.5;
            var tireSet = typeof psr.tireSet === 'number' ? psr.tireSet : 6;
            var fuel = typeof psr.fuel === 'number' ? psr.fuel : 2;
            var fuelTank = typeof psr.fuelTank === 'number' ? psr.fuelTank : 15;
            // An older server sends no limit: every tank full.
            var fuelLimit = typeof psr.fuelLimit === 'number' ? psr.fuelLimit : 0;
            // The boxes follow the server only when its value moved, so typing
            // is not overwritten by the next broadcast.
            if ($scope.pitStopRule.required !== psr.required) { $scope.settingsUi.pitStopsRequired = psr.required; }
            if ($scope.pitStopRule.seconds !== psr.seconds) { $scope.settingsUi.pitStopSecs = psr.seconds; }
            if ($scope.pitStopRule.wrongStall !== wrong) { $scope.settingsUi.pitWrongSecs = wrong; }
            if ($scope.pitStopRule.repair !== repair) { $scope.settingsUi.pitRepairSecs = repair; }
            if ($scope.pitStopRule.tires !== tires) { $scope.settingsUi.pitTireSecs = tires; }
            if ($scope.pitStopRule.tireSet !== tireSet) { $scope.settingsUi.pitTireSetSecs = tireSet; }
            if ($scope.pitStopRule.fuel !== fuel) { $scope.settingsUi.pitFuelSecs = fuel; }
            if ($scope.pitStopRule.fuelTank !== fuelTank) { $scope.settingsUi.pitFuelTankSecs = fuelTank; }
            if ($scope.pitStopRule.fuelLimit !== fuelLimit) { $scope.settingsUi.pitFuelLimit = fuelLimit; }
            $scope.pitStopRule = {
              required: psr.required,
              missed: psr.missed === 'time' ? 'time' : 'dsq',
              seconds: typeof psr.seconds === 'number' ? psr.seconds : 30,
              active: typeof psr.active === 'number' ? psr.active : 0,
              wrongStall: wrong,
              repair: repair,
              tires: tires,
              tireSet: tireSet,
              fuel: fuel,
              fuelTank: fuelTank,
              fuelLimit: fuelLimit,
              // An older server sends none of these: everything allowed.
              allowFuel: psr.allowFuel !== false,
              allowTires: psr.allowTires !== false,
              allowRepair: psr.allowRepair !== false,
              tireChange: (psr.tireChange === 'set' || psr.tireChange === 'pair') ? psr.tireChange : 'single',
              // Race control's strategy: every stop is every allowed service.
              lockPlan: psr.lockPlan === true
            };
          }
          if (data.tireWear && typeof data.tireWear === 'object') {
            var tw = data.tireWear;
            var twRate = typeof tw.rate === 'number' ? tw.rate : 100;
            var twGrip = typeof tw.grip === 'number' ? tw.grip : 85;
            var twWarmRate = typeof tw.warmRate === 'number' ? tw.warmRate : 100;
            var twCold = typeof tw.coldGrip === 'number' ? tw.coldGrip : 90;
            if ($scope.tireWear.rate !== twRate) { $scope.settingsUi.tireWearRate = twRate; }
            if ($scope.tireWear.grip !== twGrip) { $scope.settingsUi.tireWearGrip = twGrip; }
            if ($scope.tireWear.warmRate !== twWarmRate) { $scope.settingsUi.tireWarmupRate = twWarmRate; }
            if ($scope.tireWear.coldGrip !== twCold) { $scope.settingsUi.tireColdGrip = twCold; }
            var twHot = typeof tw.hotGrip === 'number' ? tw.hotGrip : 85;
            if ($scope.tireWear.hotGrip !== twHot) { $scope.settingsUi.tireHotGrip = twHot; }
            $scope.tireWear = { on: tw.on === true, rate: twRate, grip: twGrip, flat: tw.flat === true,
              warmup: tw.warmup === true, warmRate: twWarmRate, coldGrip: twCold,
              resetFresh: tw.resetFresh === true, brakeHeat: tw.brakeHeat === true, heatWear: tw.heatWear === true,
              overheat: tw.overheat === true, hotGrip: twHot, brakeCooling: tw.brakeCooling === true,
              optOut: tw.optOut === true };
          }
          $scope.nametags = !!data.nametags;
          $scope.qualiOutLap = !!data.qualiOutLap;
          // A limit becoming non-zero picks the Laps/Timed toggle, keyed on the
          // value having MOVED, or the toggle would snap back before the echo.
          if (typeof data.qualiLapLimit === 'number') {
            if ($scope.qualiLapLimit !== data.qualiLapLimit) {
              $scope.settingsUi.qualiLaps = data.qualiLapLimit;
              if (data.qualiLapLimit > 0) { $scope.qualiUi.mode = 'laps'; }
            }
            $scope.qualiLapLimit = data.qualiLapLimit;
          }
          if (typeof data.qualiTimeLimit === 'number') {
            if ($scope.qualiTimeLimit !== data.qualiTimeLimit) {
              $scope.settingsUi.qualiMins = Math.round(data.qualiTimeLimit / 60);
              if (data.qualiTimeLimit > 0) { $scope.qualiUi.mode = 'timed'; }
            }
            $scope.qualiTimeLimit = data.qualiTimeLimit;
          }
          $scope.qualiLeft = (typeof data.qualiLeft === 'number') ? data.qualiLeft : null;
          // Qualifying time is up and everyone out is on their last lap: the
          // header says so.
          $scope.finalLap = data.finalLap === true;
          // Timed race. raceLeft is the countdown; raceExpired means the clock
          // is out and the field is waiting on the leader; lastLapNum is the lap
          // everyone still running finishes on once the leader has been past.
          $scope.raceLeft = (typeof data.raceLeft === 'number') ? data.raceLeft : null;
          if (typeof data.raceMode === 'string') { $scope.raceMode = data.raceMode; }
          $scope.raceExpired = data.raceExpired === true;
          $scope.lastLapNum = (typeof data.lastLapNum === 'number') ? data.lastLapNum : null;
          // The finish countdown: a car is home, and the seconds left once the
          // countdown runs. The rule re-seeds its boxes the way the laps box does.
          $scope.flagOut = data.flagOut === true;
          $scope.closeLeft = (typeof data.closeLeft === 'number') ? data.closeLeft : null;
          if (typeof data.finishAfter === 'number' && $scope.finishAfter !== data.finishAfter) {
            $scope.finishAfter = data.finishAfter;
            $scope.settingsUi.finishAfter = data.finishAfter;
          }
          if (typeof data.finishTimer === 'number' && $scope.finishTimer !== data.finishTimer) {
            $scope.finishTimer = data.finishTimer;
            $scope.settingsUi.finishSecs = data.finishTimer;
          }
          if (typeof data.raceTimeLimit === 'number'
              && $scope.raceTimeLimit !== data.raceTimeLimit) {
            $scope.raceTimeLimit = data.raceTimeLimit;
            // Follow the server, the same way the quali boxes do: an admin on a
            // second panel must not go on showing their own stale number.
            if (!$scope.raceUi || $scope.raceUi.mode !== 'timed' || data.raceTimeLimit > 0) {
              $scope.settingsUi.raceMins = Math.round(data.raceTimeLimit / 60);
            }
          }
          // The Garage List comes on RaceManagerGarage now. KEPT for a server
          // that still puts it here (race.garageOnUpdate).
          if (data.garage !== undefined) { applyGarage(data); }
          // Track whether an admin is running the session. When one appears and
          // we're just a spectator who hasn't pinned the login open, auto-hide
          // the prompt so the app is fully visible (a header Login button stays).
          if (typeof data.serverBuild === 'string') { $scope.serverBuild = data.serverBuild; }
          $scope.adminPresent = !!data.adminPresent;
          // Targeted admin sends only, so a non-admin never even sees the row.
          if (typeof data.resultsPath === 'string') { $scope.resultsPath = data.resultsPath; }
          // And where results go (Save results).
          if (data.modAccounts && typeof data.modAccounts === 'object') {
            $scope.modAccounts = toArray(data.modAccounts);
          }
          if (data.adminAccounts && typeof data.adminAccounts === 'object') {
            $scope.adminAccounts = toArray(data.adminAccounts);
          }
          if (data.defaultPassword && typeof data.defaultPassword === 'object') {
            $scope.defaultPassword = data.defaultPassword;
          }
          if (data.resultsSave && typeof data.resultsSave === 'object') {
            $scope.resultsSave = data.resultsSave;
          }
          // And whether the server goes online by itself (Online features).
          if (data.onlineFeatures && typeof data.onlineFeatures === 'object') {
            $scope.onlineFeatures = data.onlineFeatures;
            if (data.onlineFeatures.on) { $scope.onlineUi.confirm = false; }
          }
          // The same: a newer release, and an update under way.
          if (data.prmUpdate && typeof data.prmUpdate === 'object') {
            $scope.prmUpdate = data.prmUpdate;
            if (data.prmUpdate.phase !== 'idle') { $scope.updateUi.confirm = false; }
            if (data.prmUpdate.phase !== 'ready') { $scope.uploadUi.confirm = false; }
            // The folder, looked in once an admin who may install is here.
            if (data.prmUpdate.canUpdate && !$scope.uploadUi.listed) {
              $scope.uploadUi.listed = true;
              $scope.uploadRefresh();
            }
          }
          // The League Manager link: on every admin send while the server is
          // linked to a league, and gone (no row) as soon as it is not.
          if (data.resultsSave) {
            $scope.prmLeague = (data.prmLeague && typeof data.prmLeague === 'object') ? data.prmLeague : null;
            $scope.prmContacts = contactsIn(data.prmContacts);
          }
          // And the Discord add-on, when the server has it.
          if (data.prmDiscord && typeof data.prmDiscord === 'object') {
            $scope.prmDiscord = data.prmDiscord;
            if (!data.prmDiscord.configured) { $scope.discordUi.confirmRemove = false; }
          }
          if ($scope.adminPresent && !$scope.isAdmin && !$scope.loginPinned) {
            $scope.showLogin = false;
          }
          // Last: it reads the flag, clocks and caution set above.
          bcRaceLog();
        });
      });

      // This client's own live telemetry (lap / checkpoints / distance to the
      // next gate), pushed on the same throttle as the server report.
      $scope.$on('RaceManagerProgress', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () { $scope.progress = data; });
      });

      // How long GO! stays up: the overlay owns its lifetime in both modes, and
      // GO outlasts the counts (it is the frame everybody looks at).
      var GO_OVERLAY_MS = 3000;
      var goTimer = null;

      $scope.$on('RaceManagerCountdown', function (event, data) {
        $scope.$evalAsync(function () {
          // data.count: 3, 2, 1, 0 (GO!), -1 (hide overlay)
          var c = (data && typeof data.count === 'number') ? data.count : -1;
          $scope.countdown = c >= 0 ? c : null;
          if (goTimer) { clearTimeout(goTimer); goTimer = null; }
          if (c === 0) {
            goTimer = setTimeout(function () {
              $scope.$evalAsync(function () { $scope.countdown = null; });
            }, GO_OVERLAY_MS);
          }
        });
      });

      // Circuit, sprint stage or drag strip. Owned by the loaded track, set in
      // the editor, and mirrored from both the route push and the state
      // broadcast. A strip is a sprint the Layouts menu files under Drag Strip.
      $scope.pointToPoint = false;
      $scope.dragStrip = false;
      $scope.trackKind = function () {
        if (!$scope.pointToPoint) { return 'race'; }
        return $scope.dragStrip ? 'drag' : 'p2p';
      };
      $scope.setTrackKind = function (kind) {
        $scope.pointToPoint = kind !== 'race';
        $scope.dragStrip = kind === 'drag';
        bngApi.engineLua('raceManager.setPointToPoint(' + $scope.pointToPoint
          + ', ' + $scope.dragStrip + ')');
      };

      // Our car's tire wear, twice a second while tire wear is on.
      $scope.$on('RaceManagerTires', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          $scope.tires = { on: data.on === true, wear: data.wear === true, warm: data.warm === true,
            wheels: toArray(data.wheels), canOff: data.canOff === true, window: data.window || null,
            logging: data.logging === true, logFile: data.logFile || '', cooling: data.cooling || null };
          // Not under the driver's hand: a push sent before their last move
          // would pull the slider back.
          if ($scope.tires.cooling && Date.now() > coolingHeldUntil) {
            $scope.brakeUi.front = $scope.tires.cooling.front;
            $scope.brakeUi.rear = $scope.tires.cooling.rear;
          }
          // Lua reloaded under the panel: it lost this too.
          if ($scope.tires.on && (data.details === true) !== $scope.tireDetails) { pushTireDetails(); }
          // Lua reloaded under the panel: it lost the driver's switch.
          if ($scope.tires.canOff && (data.off === true) !== $scope.tiresOff) { pushTiresOff(); }
          if (typeof data.set === 'string') { $scope.pitPlan.tireSet = data.set; }
        });
      });
      $scope.$on('RaceManagerRoute', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          // Through toArray, not `|| []`: an empty Lua table arrives as {}.
          $scope.routeWaypoints = toArray(data.waypoints);
          $scope.pitRoute = toArray(data.pitRoute);
          // The lane's mouth and its exit. Both optional signs: the stalls are
          // drawn by distance from the car, not by which gate it crossed.
          $scope.pitEntry = toArray(data.pitEntry);
          $scope.pitExit  = toArray(data.pitExit);
          $scope.pitActive = !!data.pitActive;
          $scope.pitLeft = data.pitLeft || 0;
          if (data.pitPlan) {
            $scope.pitPlan = { fuel: data.pitPlan.fuel === true, repair: data.pitPlan.repair === true,
              tires: data.pitPlan.tires === true,
              tireSet: typeof data.pitPlan.tireSet === 'string' ? data.pitPlan.tireSet : 'all',
              fuelTo: typeof data.pitPlan.fuelTo === 'number' ? data.pitPlan.fuelTo : 100 };
          }
          if ($scope.pitActive) { $scope.pitEndsAt = Date.now() + $scope.pitLeft * 1000; }
          pitTickerOn($scope.pitActive);
          $scope.nextWp = data.nextWp || 1;
          $scope.visualize = data.visualize !== false;
          // Free practice, mirrored (the client Lua owns it). Entering, leaving or
          // changing track empties the lap list, except a COMPLETED run, kept
          // until Close or a new start.
          var wasPractice = $scope.practice;
          var wasLayout   = $scope.practiceLayout;
          var wasRun      = $scope.practiceRun;
          $scope.practice       = data.practice === true;
          $scope.practiceLayout = data.practiceLayout || null;
          $scope.practiceComplete = data.practiceComplete === true;
          // Started by the server on its track, and still driving to the line.
          $scope.practiceAuto   = data.practiceAuto === true;
          $scope.practiceOutLap = data.practiceOutLap === true;
          $scope.practiceRun    = data.practiceRun || 0;
          // A drag strip: passes, not laps.
          $scope.practiceDrag   = data.practiceDrag === true;
          // The server loaded a track while we are on our own pick.
          $scope.serverTrackOffer = data.serverTrackOffer || null;
          var freshRun = $scope.practice && (!wasPractice || $scope.practiceLayout !== wasLayout
            || $scope.practiceRun !== wasRun);
          var leftRun  = !$scope.practice && !$scope.practiceComplete;
          if ((freshRun || leftRun) && ($scope.practiceLaps.length || $scope.practiceBest !== null)) {
            $scope.practiceLaps = [];
            $scope.practiceBest = null;
          }
          $scope.practiceDone   = data.practiceDone || 0;
          $scope.practiceLeft   = (typeof data.practiceLeft === 'number')
                                  ? data.practiceLeft : null;
          if (typeof data.pointToPoint === 'boolean') { $scope.pointToPoint = data.pointToPoint; }
          if (typeof data.dragStrip === 'boolean') { $scope.dragStrip = data.dragStrip; }
          if (typeof data.clientBuild === 'string') { $scope.clientBuild = data.clientBuild; }
          // Admin session restored from the bridge: this directive is rebuilt on
          // every pause, which must not read as a logout.
          if (typeof data.isAdmin === 'boolean' && data.isAdmin !== $scope.isAdmin) {
            $scope.isAdmin = data.isAdmin;
            if (data.isAdmin) {
              $scope.showLogin = false;
              $scope.loginPinned = false;
              $scope.authError = false;
            }
            pushEditorOpen();
          }
          // The tier can move without the flag (re-login as moderator), so it is
          // its own test.
          if (typeof data.isAdmin === 'boolean') {
            $scope.adminRole = data.isAdmin ? (data.role || null) : null;
          }
          if (typeof data.width === 'number') { $scope.settingsUi.width = data.width; }
          if (typeof data.height === 'number') { $scope.settingsUi.height = data.height; }
          if (typeof data.depth === 'number') { $scope.settingsUi.depth = data.depth; }
          // Starting grid placed/loaded on this client.
          $scope.startPositions = toArray(data.startPositions);
          $scope.gridPicked = toArray(data.gridPicked);
          $scope.gridSlot = data.gridSlot || null;
          $scope.gridFrozen = !!data.gridFrozen;
          // Race entry state as this client knows it.
          // Joker route + reset allowance state pushed by the client Lua.
          $scope.jokerRoute = toArray(data.jokerRoute);
          $scope.jokerNext = data.jokerNext || 1;
          $scope.jokerTaken = !!data.jokerTaken;
          $scope.jokerLap = data.jokerLap || null;
          $scope.editorTarget = editorTargetOf(data.editorTarget);
          if (data.driverFlag) { $scope.driverFlag = data.driverFlag; }
          takeSpectating(data);
          // A confirmation left hanging after the session ended would offer to
          // retire from nothing.
          if (!$scope.sessionUnderWay()) { $scope.retireUi.confirm = false; }
          // Nudge mode. The CLIENT owns whether it is on: it can end the mode by
          // itself when a session starts or the editor closes, and the button
          // has to follow that rather than what it last asked for.
          $scope.nudgeOn = data.nudgeOn === true;
          $scope.nudgeSel = data.nudgeSel || null;
          // Branch gates.
          $scope.branches = toArray(data.branches);
          $scope.markers = toArray(data.markers);
          if (data.markerKind) { $scope.markerKind = data.markerKind; }
          if (data.markerKinds) { $scope.markerKinds = toArray(data.markerKinds); }
          if (data.markerLabels) { $scope.markerLabels = data.markerLabels; }
          $scope.props = toArray(data.props);
          if (data.propKind) { $scope.propKind = data.propKind; }
          if (data.propKinds) { $scope.propKinds = toArray(data.propKinds); }
          if (data.propLabels) { $scope.propLabels = data.propLabels; }
          if (typeof data.branchSlot === 'number') { $scope.branchSlot = data.branchSlot; }
          $scope.gridOffLine = !!data.gridOffLine;
          $scope.firstCheckpoint = data.firstCheckpoint || 1;
          $scope.pitFirstCheckpoint = data.pitFirstCheckpoint || 1;
          // An empty Lua table arrives as {}: only a real pair is a warning.
          $scope.pitStartSplit = (data.pitStartSplit && data.pitStartSplit[0]) ? toArray(data.pitStartSplit) : null;
          // THROUGH toArray: an empty list arrives from Lua as {}.
          $scope.sectors = toArray(data.sectors);
          if (typeof data.maxSectors === 'number') { $scope.maxSectors = data.maxSectors; }
          // The spacing sliders are only offered while the generator owns a
          // block of slots; hand-placing, moving or dropping one lets go of it.
          $scope.gridGenerated = !!data.gridGenerated;
          if (!$scope.gridGenerated) {
            // Keep the inputs showing what the last generate used, so the next
            // one starts from the same numbers rather than snapping back.
            if (typeof data.gridSpacing === 'number') { $scope.gridGen.spacing = data.gridSpacing; }
            if (typeof data.gridStagger === 'number') { $scope.gridGen.stagger = data.gridStagger; }
            if (typeof data.gridWidth === 'number') { $scope.gridGen.width = data.gridWidth; }
          }
          if (typeof data.resetsUsed === 'number') { $scope.resetsUsed = data.resetsUsed; }
          if (data.resetMode === 'checkpoint' || data.resetMode === 'inplace') {
            $scope.resetMode = data.resetMode;
          }
          if (typeof data.resetRefuel === 'boolean') { $scope.resetRefuel = data.resetRefuel; }
          if (typeof data.carTaken === 'boolean') { $scope.carTaken = data.carTaken; }
          // Keep the override editor in sync (a gate may have been removed, or
          // its stored overrides changed by the last command).
          if ($scope.selectedCp != null && !$scope.editorWaypoints()[$scope.selectedCp - 1]) {
            $scope.selectedCp = null;
          }
        });
      });

      // The list the editor shows for its target. Every target needs a case: a
      // missing one falls through to the main route silently.
      $scope.editorWaypoints = function () {
        if ($scope.editorTarget === 'joker') { return $scope.jokerRoute; }
        if ($scope.editorTarget === 'pit')   { return $scope.pitRoute; }
        if ($scope.editorTarget === 'pitEntry') { return $scope.pitEntry; }
        if ($scope.editorTarget === 'pitExit')  { return $scope.pitExit; }
        if ($scope.editorTarget === 'start') { return $scope.startPositions; }
        if ($scope.editorTarget === 'branch') { return $scope.branches; }
        if ($scope.editorTarget === 'marker') { return $scope.markers; }
        if ($scope.editorTarget === 'prop') { return $scope.props; }
        // The arena's three, for the same reason.
        if ($scope.editorTarget === 'derbyMarker') { return $scope.derby.boundary; }
        if ($scope.editorTarget === 'derbyStart')  { return $scope.derby.startPositions; }
        // One element, or none before a rectangle exists: the center is a
        // single point and Place mode treats it as a list of one.
        if ($scope.editorTarget === 'derbyCenter') {
          return $scope.derby.shape ? [$scope.derby.shape] : [];
        }
        return $scope.routeWaypoints;
      };
