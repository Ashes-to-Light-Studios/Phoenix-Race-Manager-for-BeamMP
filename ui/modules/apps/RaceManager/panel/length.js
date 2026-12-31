      // Qualifying is LAPS or TIMED, never both: the box not shown sends 0. The
      // mode is a display choice, seeded from the server.
      $scope.qualiUi = { mode: loadPref('qualiLimitMode', 'laps') === 'timed' ? 'timed' : 'laps' };
      $scope.isQualiLimitMode = function (mode) { return $scope.qualiUi.mode === mode; };

      // The numbers as the boxes currently read them, cleaned. Laps are per
      // driver; the time limit is entered in minutes and sent as seconds.
      function qualiLapsInput() {
        var n = parseInt($scope.settingsUi.qualiLaps, 10);
        return (isNaN(n) || n < 0) ? 0 : n;
      }
      function qualiSecondsInput() {
        var n = parseFloat($scope.settingsUi.qualiMins);
        return (isNaN(n) || n < 0) ? 0 : Math.round(n * 60);
      }
      // Send whichever limit the current mode governs, and 0 for the other.
      function pushQualiLimits() {
        var laps = $scope.qualiUi.mode === 'laps' ? qualiLapsInput() : 0;
        var secs = $scope.qualiUi.mode === 'timed' ? qualiSecondsInput() : 0;
        bngApi.engineLua('raceManager.setQualiLimits(' + laps + ', ' + secs + ')');
      }
      // An empty box is skipped (0 means UNLIMITED here). Switching mode is not:
      // zeroing the hidden limit is its point.
      $scope.applyQualiLimits = function () {
        var box = $scope.qualiUi.mode === 'laps'
          ? $scope.settingsUi.qualiLaps : $scope.settingsUi.qualiMins;
        if (box === '' || box === null || box === undefined) { return; }
        pushQualiLimits();
      };
      // Switching mode applies at once, or the old limit stays live.
      $scope.setQualiLimitMode = function (mode) {
        mode = (mode === 'timed') ? 'timed' : 'laps';
        if ($scope.qualiUi.mode === mode) { return; }
        $scope.qualiUi.mode = mode;
        savePref('qualiLimitMode', mode);
        pushQualiLimits();
      };
      // ------------------------------------------------------------------
      // Race length: a lap count OR a clock, never both
      // ------------------------------------------------------------------
      // As qualifying: pick one, the other is sent as 0.
      var RACE_MODES = { laps: true, timed: true, endurance: true };
      $scope.raceUi = { mode: RACE_MODES[loadPref('raceLimitMode', 'laps')] ? loadPref('raceLimitMode', 'laps') : 'laps' };
      $scope.isRaceLimitMode = function (mode) { return $scope.raceUi.mode === mode; };
      // Endurance runs to BOTH limits, so it is the one mode that shows both
      // boxes. The other two show the one they govern.
      $scope.raceShowLaps = function () { return $scope.raceUi.mode !== 'timed'; };
      $scope.raceShowMins = function () { return $scope.raceUi.mode !== 'laps'; };

      function raceLapsInput() {
        var n = parseInt($scope.settingsUi.laps, 10);
        return (isNaN(n) || n < 1) ? 1 : n;
      }
      function raceSecondsInput() {
        var n = parseFloat($scope.settingsUi.raceMins);
        return (isNaN(n) || n < 0) ? 0 : Math.round(n * 60);
      }
      function pushRaceLimits() {
        var laps = raceLapsInput();
        var secs = $scope.raceUi.mode === 'laps' ? 0 : raceSecondsInput();
        bngApi.engineLua('raceManager.setRaceLimits('
          + laps + ', ' + secs + ', "' + $scope.raceUi.mode + '")');
      }
      // An empty box is skipped (still typing; 0 minutes would mean a lap race).
      // In endurance BOTH boxes are live, and either mid-edit waits.
      $scope.applyRaceLimits = function () {
        var empty = function (v) { return v === '' || v === null || v === undefined; };
        if ($scope.raceShowLaps() && empty($scope.settingsUi.laps)) { return; }
        if ($scope.raceShowMins() && empty($scope.settingsUi.raceMins)) { return; }
        pushRaceLimits();
      };
      // Switching mode applies immediately. Waiting would leave the old limit
      // live underneath a panel showing the new mode's box, which is the state
      // this control exists to make impossible.
      $scope.setRaceLimitMode = function (mode) {
        if (!RACE_MODES[mode]) { mode = 'laps'; }
        if ($scope.raceUi.mode === mode) { return; }
        $scope.raceUi.mode = mode;
        savePref('raceLimitMode', mode);
        pushRaceLimits();
      };
      // The server's answer, not the boxes'. Reads raceMode so endurance says
      // what it actually is rather than being mistaken for a timed race by the
      // fact that it has a clock.
      $scope.raceLimitLabel = function () {
        if ($scope.pointToPoint) { return 'point to point: driven once'; }
        var mins = Math.round($scope.raceTimeLimit / 60);
        if ($scope.raceMode === 'timed') { return 'race: ' + mins + ' min + 1 lap'; }
        if ($scope.raceMode === 'endurance') {
          return 'race: ' + $scope.totalLaps + ' laps or ' + mins + ' min, first of the two';
        }
        return 'race: ' + $scope.totalLaps + ' laps';
      };
      // The finish countdown: both boxes go together. An empty box is skipped
      // (still typing).
      $scope.applyFinishRule = function () {
        var a = parseInt($scope.settingsUi.finishAfter, 10);
        var t = parseInt($scope.settingsUi.finishSecs, 10);
        if (isNaN(a) || isNaN(t)) { return; }
        bngApi.engineLua('raceManager.setFinishRule(' + Math.max(a, 1) + ', ' + Math.max(t, 0) + ')');
      };
      // The server's rule, in words.
      $scope.finishRuleLabel = function () {
        if (!($scope.finishTimer > 0)) { return 'waits for every car'; }
        return 'closes ' + $scope.finishTimer + 's after ' + $scope.finishAfter
          + ($scope.finishAfter === 1 ? ' car is' : ' cars are') + ' home';
      };

      // FOLDING GROUPS in the Race and Admin tabs, each folding to a line that
      // sums it up. Which are open is remembered. A folded group still shows
      // what needs attention inside it (foldWarn), which the fold would hide.
      var FOLDS = { quali: true, grid: true, distance: true, penalties: true, start: true, pits: true,
                    tires: true, caution: true, joker: true, hits: true, incidents: true, after: true,
                    access: true, map: true, online: true, results: true,
                    contacts: true, drivers: true };
      var foldsOpen = loadPref('folds', null);
      if (!foldsOpen || typeof foldsOpen !== 'object') { foldsOpen = { grid: true, distance: true, drivers: true }; }
      var GRID_ORDER_WORDS = { quali: 'Quali order', reverse: 'Reverse quali', random: 'Random order',
                               custom: 'Custom order', points: 'Points order', pointsrev: 'Reverse points',
                               heats: 'From the heats' };
      $scope.foldOpen = function (key) { return foldsOpen[key] === true; };
      $scope.toggleFold = function (key) {
        if (!FOLDS[key]) { return; }
        foldsOpen[key] = !foldsOpen[key];
        savePref('folds', foldsOpen);
      };
      // The Admin tab with Access unfolded: where the passwords are set.
      $scope.openAccess = function () {
        if (!$scope.foldOpen('access')) { $scope.toggleFold('access'); }
        if (!$scope.menuIsTab('admin')) { $scope.menuTab('admin'); }
      };
      $scope.foldSummary = function (key) {
        var s = $scope, p = [];
        switch (key) {
          case 'quali':
            p.push(s.qualiLimitLabel());
            p.push(!s.ghostQuali ? 'no ghosts' : (s.ghostQualiInvisible ? 'invisible ghosts' : 'ghosts on'));
            p.push(s.qualiFromPits ? 'from the pit stalls' : 'from the grid');
            break;
          case 'grid':
            p.push(GRID_ORDER_WORDS[s.gridMode] || 'Quali order');
            if (s.heatCount && s.heatsDrawn) {
              p.push(plural(s.heatCount, 'heat') + ', next up ' + (s.heatCurrent ? 'Heat ' + s.heatCurrent : 'the feature'));
            } else if (s.heatCount) { p.push(plural(s.heatCount, 'heat')); }
            p.push('ready check ' + (s.readyCheck ? 'on' : 'off'));
            p.push(plural(s.startSlots, 'start position'));
            break;
          case 'distance':
            p.push(s.raceLimitLabel(), s.finishRuleLabel());
            break;
          case 'penalties':
            p.push('Resets ' + s.resetRuleLabel() + (s.resetMode === 'checkpoint' ? ', last checkpoint' : ', in place')
              + (s.resetRefuel ? '' : ', no refuel'));
            if (s.resetRule.enabled) {
              p.push('reset penalty ' + (s.resetRule.seconds > 0 ? '+' + s.resetRule.seconds + 's' : 'no time')
                + (s.resetRule.tail ? ', tail under caution' : ''));
            }
            p.push(!s.cpSkipEnabled ? 'checkpoint skips off'
              : 'skips: ' + ({ lift: 'lift', liftAndTime: 'lift + time' }[s.cpSkipType] || 'time'));
            if (s.trackLimit.enabled) { p.push('track limits'); }
            p.push('black flag +' + s.bf.seconds + 's within ' + plural(s.bf.laps, 'lap'));
            break;
          case 'start':
            if (s.paceLap && !s.pointToPoint) { p.push('Pace lap'); }
            else if (s.freeStart) {
              p.push('Free start, jump: ' + (s.jumpStart.mode === 'joker' ? 'double joker' : '+' + s.jumpStart.seconds + 's'));
            } else { p.push('Held to the green'); }
            p.push(s.raceFromPits ? 'from the pit stalls' : 'from the grid');
            break;
          case 'pits':
            var r = s.pitStopRule.required;
            p.push(r > 0 ? plural(r, 'stop') + ' required' : 'No required stops');
            if (s.pitStopRule.wrongStall > 0) { p.push('wrong stall +' + s.pitStopRule.wrongStall + 's'); }
            var psr = s.pitStopRule, allowed = [];
            if (psr.allowFuel) { allowed.push('fuel'); }
            if (psr.allowTires) { allowed.push('tires'); }
            if (psr.allowRepair) { allowed.push('repair'); }
            p.push(!allowed.length ? 'nothing to pit for'
              : (psr.lockPlan ? 'every stop: ' : 'pit for ') + allowed.join(', '));
            p.push('repair ' + psr.repair + 's, fuel ' + psr.fuel + 's + ' + psr.fuelTank + 's a tank'
              + (psr.fuelLimit > 0 ? ', up to ' + psr.fuelLimit + ' L' : ''));
            p.push(s.pitSpeed.limiter ? 'pit lane ' + s.myPitSpeedText : 'no pit lane limit');
            break;
          case 'tires':
            var tw = s.tireWear, tr = s.pitStopRule;
            p.push(tw.on ? 'Wear ' + tw.rate + '%, worn grip ' + tw.grip + '%' + (tw.flat ? ', flat at 0%' : '')
              : 'No tire wear');
            p.push(tw.warmup ? 'warm-up ' + tw.warmRate + '%, cold grip ' + tw.coldGrip + '%' : 'no warm-up');
            if (tw.warmup && tw.brakeHeat) { p.push('brake heat'); }
            if (tw.warmup && tw.overheat) { p.push('overheating, hot grip ' + tw.hotGrip + '%'); }
            if (tw.on && tw.warmup && tw.heatWear) { p.push('heat changes wear'); }
            if ((tw.on || tw.warmup) && tw.resetFresh) { p.push('every reset fits fresh tires'); }
            if (tw.brakeCooling) { p.push('drivers set brake cooling'); }
            p.push('pit tires ' + tr.tires + 's each or ' + tr.tireSet + 's a set');
            if (tw.on && tr.allowTires && !tr.lockPlan) {
              p.push({ set: 'whole sets', pair: 'pairs' }[tr.tireChange] || 'single tires');
            }
            if (tw.optOut && (tw.on || tw.warmup || tw.brakeCooling)) { p.push('drivers may switch off between sessions'); }
            p.push(s.drafting ? 'drafting on' : 'no drafting');
            if (s.crashDamage) {
              p.push({ smooth: 'smooth crash damage', matching: 'matching wrecks' }[s.crashDamage] || 'automatic crash damage');
            }
            break;
          case 'caution':
            p.push(s.cautionMode === 'call' ? 'Freeze at the call' : 'Race back to the line');
            p.push(!s.cautionSpeed.warn ? 'no speed warning'
              : (s.cautionSpeed.limiter ? 'held at ' : 'warned over ') + s.mySpeedText);
            if (s.cautionSpeed.warn && s.cautionSpeed.leader) { p.push(s.cautionSpeed.only ? 'leader only' : 'safety car'); }
            if (s.lapsBack) { p.push('laps back'); } else if (s.luckyDog) { p.push('free pass'); }
            if (s.blueFlags) { p.push('blue flags'); }
            if (s.gwcAttempts > 0) { p.push('green-white-checkered, ' + plural(s.gwcAttempts, 'restart')); }
            else if (s.cautionLastLaps > 0) { p.push('no caution finish'); }
            break;
          case 'joker':
            if (!s.jokerEnabled) { p.push(s.jokerGates ? 'Off' : 'Off: no Joker Route on this track'); break; }
            p.push('On, ' + plural(s.jokerGates, 'gate'));
            p.push('extra run: ' + (s.jokerExtra.mode === 'dsq' ? 'disqualified' : '+' + s.jokerExtra.seconds + 's'));
            p.push('lap 1 ' + (s.jokerLap1 ? 'open' : 'closed'));
            break;
          case 'hits':
            var hr = s.hitRules;
            if (!hr || !hr.hitsRace) { p.push('Not scored'); break; }
            p.push('Light ' + hr.hitLight + ', medium ' + hr.hitMedium + ', heavy ' + hr.hitHeavy);
            p.push(hr.hitCup ? 'counts in the cup' : 'not in the cup');
            if (hr.hitDoorFoul) { p.push('driver\'s door is a foul'); }
            break;
          case 'incidents':
            var ir = s.hitRules;
            if (!ir || !ir.incidentList) { p.push('Not listed'); break; }
            p.push('Listed for admins');
            p.push('an incident from ' + ir.hitMediumKph + ' km/h, or within ' + ir.incidentSeconds + 's of a spin or a stop');
            break;
          case 'after':
            var rv = s.rev;
            p.push(rv && rv.minutes > 0 ? 'Results provisional for ' + rv.minutes + ' min' : 'Results final at the flag');
            p.push(rv && rv.reports ? 'drivers can report' : 'no driver reports');
            break;
          case 'access':
            if (!s.isFullAdmin()) { p.push('Passwords, clearing results and deleting layouts need the admin password'); break; }
            p.push(plural(s.adminAccounts.length, 'admin') + ' and ' + plural(s.modAccounts.length, 'moderator')
              + ' signed in by account');
            break;
          case 'map':
            p.push(s.mapsCurrentLabel());
            p.push(s.maps.voting ? 'votes open, pass at ' + s.maps.votePercent + '%' : 'votes locked');
            break;
          case 'online':
            if (s.onlineFeatures) { p.push(s.onlineFeatures.on ? 'Online' : 'Offline'); }
            if (s.prmUpdate) {
              p.push('v' + s.prmUpdate.current
                + (s.updateAvailable() ? ', v' + s.prmUpdate.latest + ' available' : ''));
            } else { p.push('app ' + s.appBuild); }
            break;
          case 'results':
            var rs = s.resultsSave;
            if (rs) {
              p.push(rs.server && rs.admins ? 'Saved on the server and admins\' PCs'
                : rs.server ? 'Saved on the server' : rs.admins ? 'Saved on admins\' PCs' : 'Results not saved');
            }
            var dc = s.prmDiscord;
            if (dc && dc.online !== false && dc.configured) {
              var kinds = [];
              [['race', 'races'], ['quali', 'qualifying'], ['derby', 'derbies'], ['drag', 'drag']]
                .forEach(function (k) { if (s.discordOn(k[0])) { kinds.push(k[1]); } });
              p.push(kinds.length ? 'Discord posts ' + kinds.join(', ') : 'Discord posts nothing');
            } else if (dc) { p.push('Discord off'); }
            break;
          case 'contacts':
            var pc = s.prmContacts;
            if (!pc) { break; }
            p.push(pc.on ? 'Log running' : 'Log off');
            p.push(pc.labBy ? 'Contact Lab open for ' + pc.labBy : 'Contact Lab closed');
            break;
          case 'drivers':
            var named = 0, here = s.everyDriver.filter(function (r) { return !r.away; });
            here.forEach(function (r) { if (r.alias) { named++; } });
            p.push(plural(here.length, 'driver') + ' connected, ' + named + ' named');
            p.push(plural(s.cup.roster.length, 'driver') + ' on the roster');
            p.push('nametags ' + (s.nametags ? 'on' : 'off'));
            break;
        }
        return p.join(' · ');
      };
      // Rules: only those armed that will not run. "No stalls on this layout"
      // alone is not one: it shows on every track without stalls. Admin: what
      // is under way or failed, whose Stop or Retry is inside the fold.
      $scope.foldWarn = function (key) {
        var s = $scope, noStalls = !s.pitRoute.length, u = s.prmUpdate, dc = s.prmDiscord;
        switch (key) {
          case 'quali':
            return s.qualiFromPits && noStalls ? 'no pit stalls' : '';
          case 'grid':
            if (!s.startSlots) { return 'no start positions placed'; }
            if (s.entrants > s.startSlots) { return s.entrants + ' entered, ' + plural(s.startSlots, 'start position'); }
            return s.heatCount > 1 && !s.heatsDrawn ? 'heats not drawn' : '';
          case 'penalties':
            return s.cpSkipPitNoStalls() || s.cpSkipLiftNoStalls() || s.resetPitNoStalls() ? 'needs pit stalls' : '';
          case 'start':
            return s.raceFromPits && noStalls ? 'no pit stalls' : '';
          case 'pits':
            return s.pitStopRule.required > 0 && noStalls ? 'no pit stalls: stops not enforced' : '';
          case 'access':
            return s.isFullAdmin() && s.defaultPassword && s.defaultPassword.on ? 'default admin password' : '';
          case 'map':
            if (s.maps.vote) { return 'vote running'; }
            if (s.maps.phase === 'staged') { return 'restart the server to load it'; }
            if (s.maps.phase && s.maps.phase !== 'idle') { return 'switching map'; }
            return s.maps.error ? 'map switch failed' : '';
          case 'online':
            if (!s.buildsMatch()) { return 'build mismatch'; }
            if (s.uploadReady()) { return 'update ready to install'; }
            if (u && u.phase && u.phase !== 'idle') { return 'updating'; }
            return u && u.error ? 'update failed' : '';
          case 'results':
            return dc && (dc.error || (dc.last && !dc.last.ok)) ? 'Discord post failed' : '';
          case 'contacts':
            return s.prmContacts && s.prmContacts.unsupported ? 'a game cannot see contacts' : '';
        }
        return '';
      };
      // The session clock: a lap race counts UP, a timed race DOWN while racing;
      // a finished race shows elapsed. Elapsed is from the green (a pace lap reads
      // 0:00, a red flag holds it); raceTime is an older server's fallback.
      $scope.sessionClock = function () {
        var t;
        if ($scope.phase === 'racing'
            && $scope.raceLeft !== null && $scope.raceLeft !== undefined) {
          t = $scope.formatRaceTime($scope.raceLeft);
        } else {
          t = $scope.formatRaceTime($scope.raceClock !== null ? $scope.raceClock : $scope.raceTime);
        }
        return $scope.clockStopped ? ('\u23F8\uFE0E ' + t) : t;
      };
      // So the readout can say which way it is running rather than leaving a
      // driver to work it out from whether the digits are going up or down.
      $scope.sessionClockDown = function () {
        return $scope.phase === 'racing'
          && $scope.raceLeft !== null && $scope.raceLeft !== undefined;
      };
      // What the header says as the race ends: waiting on the leader, the final
      // lap running, the winner home, and the finish countdown once it runs.
      $scope.raceEndState = function () {
        if ($scope.phase !== 'racing') { return null; }
        if ($scope.closeLeft !== null) { return 'ENDS ' + $scope.formatRaceTime(Math.ceil($scope.closeLeft)); }
        if ($scope.flagOut || $scope.finalLap) { return 'FLAG OUT'; }
        if ($scope.lastLapNum) { return 'FINAL LAP'; }
        if ($scope.raceExpired) { return '+1 LAP'; }
        return null;
      };
      $scope.raceEndTitle = function () {
        var s = $scope.raceEndState();
        if (s === '+1 LAP') { return 'Time is up: the final lap starts when the leader takes the line'; }
        if (s === 'FINAL LAP') { return 'Finish this lap to take the flag'; }
        if ($scope.closeLeft !== null) {
          return 'The race closes when this reaches zero. Complete the distance before then to finish; '
            + 'anyone still out is classified on the laps they completed.';
        }
        if ($scope.finalLap) { return 'The flag is out: your race ends as you cross the line'; }
        return 'The winner is home: complete the distance to finish';
      };

      // Remaining qualifying time for the header readout.
      $scope.qualiClock = function () {
        if ($scope.qualiLeft === null || $scope.qualiLeft === undefined) { return ''; }
        return $scope.formatRaceTime($scope.qualiLeft);
      };
      // The lap allowance is an allowance of TIMED laps, so the label says so
      // and names the out lap that sits in front of them: an admin setting 3 and
      // then watching drivers cross the line four times is owed the arithmetic.
      $scope.qualiLimitLabel = function () {
        var bits = [];
        if ($scope.qualiLapLimit > 0) { bits.push($scope.qualiLapLimit + ' timed laps'); }
        if ($scope.qualiTimeLimit > 0) { bits.push(Math.round($scope.qualiTimeLimit / 60) + ' min'); }
        var base = bits.length ? bits.join(' / ') : 'open';
        // Keyed on the TRACK (read while setting up); `qualiOutLap` answers for
        // the session on track.
        return $scope.pointToPoint ? base : (base + ' + out lap');
      };
