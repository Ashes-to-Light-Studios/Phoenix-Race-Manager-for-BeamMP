      // ------------------------------------------------------------------
      // Time behind
      // ------------------------------------------------------------------
      // A race gap is the server's split subtraction (`gap`, `intv`); qualifying's
      // is between best laps. A lapped car shows laps, not seconds.
      $scope.lapsDown = function (row) {
        if (!row) { return 0; }
        // The server's count, by where the cars are on the road: the leader
        // taking the line puts nobody a lap down until it is past them.
        if (typeof row.down === 'number') {
          return (row.status === 'dnf' || row.status === 'dsq') ? 0 : row.down;
        }
        // An older server: the lap counters, which read +1 LAP for the whole
        // field from the leader's crossing until each car crossed.
        // The classification leader, which is drivers[0] on every board: the
        // server sorts the array leader-first and every table renders it as it
        // arrived.
        var leader = $scope.drivers[0];
        if (!leader || !leader.currentLap || !row.currentLap) { return 0; }
        if (row.status === 'dnf' || row.status === 'dsq') { return 0; }
        // A finisher is not lapped, whatever the leader's counter reads: they
        // completed the distance and their gap is a real time.
        if (row.status === 'finished') { return 0; }
        var d = leader.currentLap - row.currentLap;
        return d > 0 ? d : 0;
      };
      // Seconds, to a tenth. Deliberately coarser than the three decimals on the
      // wire: the stamp carries the reporting client's ping, so a thousandths
      // digit here would be precision this cannot actually deliver.
      function formatBehind(t) {
        if (t === null || t === undefined) { return ''; }
        if (t < 60) { return '+' + t.toFixed(1); }
        var m = Math.floor(t / 60);
        var s = t - m * 60;
        return '+' + m + ':' + (s < 10 ? '0' : '') + s.toFixed(1);
      }
      // Gap to the leader, for whichever board is asking.
      $scope.gapLabel = function (row) {
        if (!row || row.status === 'dnf' || row.status === 'dsq') { return ''; }
        if (row.position === 1) { return ''; }
        var down = $scope.lapsDown(row);
        if (down > 0) { return '+' + down + ' LAP' + (down > 1 ? 'S' : ''); }
        return formatBehind(row.gap);
      };
      // ...and to the car ahead, with the same lap rule: a split a lap apart means
      // nothing.
      $scope.intervalLabel = function (row) {
        if (!row || row.status === 'dnf' || row.status === 'dsq') { return ''; }
        if (row.position === 1) { return ''; }
        if (typeof row.idown === 'number') {
          if (row.idown > 0) { return '+' + row.idown + ' LAP' + (row.idown > 1 ? 'S' : ''); }
          return formatBehind(row.intv);
        }
        // An older server, by the counters (see lapsDown).
        // drivers[position - 1] is this row, so the car ahead is one before it.
        var ahead = $scope.drivers[row.position - 2];
        if (ahead && ahead.currentLap && row.currentLap
            && row.status !== 'finished' && ahead.status !== 'finished') {
          var d = ahead.currentLap - row.currentLap;
          if (d > 0) { return '+' + d + ' LAP' + (d > 1 ? 'S' : ''); }
        }
        return formatBehind(row.intv);
      };
      // QUALIFYING: the difference between best laps, worked out here because
      // the server has no business ranking a lap time twice. A driver with no
      // time yet has no gap - not a gap to nothing.
      $scope.qualiGapLabel = function (row, index) {
        if (!row || !row.qualiBest) { return ''; }
        if (index === 0) { return ''; }
        var leader = $scope.drivers[0];
        if (!leader || !leader.qualiBest) { return ''; }
        return formatBehind(row.qualiBest - leader.qualiBest);
      };

      // The broadcast board's gap column, for both session kinds in one table:
      // gapLabel is blank in qualifying (the server sends no split gap), and
      // qualiGapLabel measures against drivers[0], which may have retired.
      $scope.bcGapLabel = function (row, index) {
        if ($scope.sessionKind !== 'quali') { return $scope.gapLabel(row); }
        if (!row || !row.qualiBest || index === 0) { return ''; }
        var leader = $scope.bcRunning[0];
        if (!leader || !leader.qualiBest) { return ''; }
        return formatBehind(row.qualiBest - leader.qualiBest);
      };

      // The one thing worth saying about a row beyond its numbers. Blank while a
      // driver is simply circulating: a column reading "Racing" on every line is
      // a column of noise, and a stream graphic has no room for one.
      $scope.bcNote = function (row) {
        if (!row) { return ''; }
        if (row.status === 'finished') { return $scope.formatLap(row.finishTime); }
        if ($scope.showOutLap(row)) { return 'OUT LAP'; }
        if (row.status === 'racing' || row.status === 'qualifying') { return ''; }
        return $scope.statusLabel(row.status);
      };

      // The field split for the board, once per broadcast (not per digest):
      //   running    - still in the session, in the server's order
      //   out        - retired and disqualified, with the ruling
      //   spectating - not in the field, counted rather than listed
      $scope.bcRunning  = [];
      $scope.bcOut      = [];
      $scope.bcWatchers = 0;
      $scope.bcFastest  = null;   // { name, time } of the session best, or null
      $scope.cupPidOf   = {};     // entryId -> pid, for click-to-watch in points view
      function splitField(list) {
        var running = [], out = [], watchers = 0, fastest = null;
        for (var i = 0; i < list.length; i++) {
          var row = list[i];
          if (row.id === $scope.bestLapPid) {
            var t = row.raceBest || row.qualiBest;
            if (t) { fastest = { name: $scope.driverName(row), time: t }; }
          }
          if (row.status === 'dnf' || row.status === 'dsq') { out.push(row); }
          else if (row.spectating) { watchers = watchers + 1; }
          else { running.push(row); }
        }
        $scope.bcRunning  = running;
        $scope.bcOut      = out;
        $scope.bcWatchers = watchers;
        $scope.bcFastest  = fastest;
        // Every row by player id, unlisted ones too: a derby player row has no
        // team or number of its own.
        var byId = {};
        ($scope.everyDriver || list).forEach(function (r) { if (r && r.id != null) { byId[r.id] = r; } });
        $scope.bcRowOf = byId;
      }
      $scope.bcRowOf = {};
      // A derby row keeps the id its driver left on: not the row of whoever has
      // it now.
      $scope.bcRowFor = function (p) {
        var r = $scope.bcRowOf[p.id];
        return r && r.name === p.name ? r : null;
      };

      // --- identity: the car number and the team color ---------------------
      // A driver's color: their own, else their team's, as the feed has it.
      $scope.bcColor = function (row) {
        if (!row) { return ''; }
        if (typeof row.color === 'string' && TEAM_HEX.test(row.color)) { return row.color; }
        var t = row.team != null ? $scope.teamById(row.team) : null;
        return t && TEAM_HEX.test(t.color || '') ? t.color : '';
      };
      // Dark or light figures, whichever reads on the chip.
      function bcInk(hex) {
        var c = [1, 3, 5].map(function (i) {
          var x = parseInt(hex.substr(i, 2), 16) / 255;
          return x <= 0.03928 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4);
        });
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2] <= 0.3 ? '#ffffff' : '#111111';
      }
      $scope.bcChip = function (row) {
        var c = $scope.bcColor(row);
        return c ? { 'background-color': c, color: bcInk(c) } : {};
      };
      $scope.bcNumber = function (row) {
        var n = row && row.number != null ? String(row.number) : '';
        return /^[0-9]{1,3}$/.test(n) ? n : '';
      };

      // --- the race row's extras ---------------------------------------------
      // The last lap: gold when it is the session's fastest (as Best marks
      // it), green a personal best.
      $scope.bcLastClass = function (row) {
        if (!row || typeof row.lastLap !== 'number') { return ''; }
        var best = $scope.sessionKind === 'quali' ? row.qualiBest : row.raceBest;
        if (typeof best !== 'number' || row.lastLap > best + 0.0005) { return ''; }
        return row.id === $scope.bestLapPid ? 'rm-best-lap' : 'rm-bc-pb';
      };
      // A real fight: inside a second of the car ahead, on the same lap.
      $scope.bcBattle = function (row) {
        return !!row && row.status === 'racing' && row.position > 1 && $scope.phase === 'racing'
          && !(row.idown > 0) && typeof row.intv === 'number' && row.intv < 1.0;
      };

      // --- race control: what just happened ------------------------------
      // The board's own log, worked out from one broadcast to the next as the
      // feed's events are (feed.lua diff), because the feed only diffs while it
      // serves. Newest first; nothing from the first snapshot, which would
      // replay the session as news.
      var BC_LOG_MAX = 30;
      $scope.bcLog = { race: [], derby: [] };
      var bcLogSeq = 0;
      function bcLogAdd(which, kind, text, clock) {
        bcLogSeq += 1;
        var list = $scope.bcLog[which];
        list.unshift({ seq: bcLogSeq, kind: kind, text: text, clock: clock || '' });
        if (list.length > BC_LOG_MAX) { list.length = BC_LOG_MAX; }
      }
      var bcRacePrev = null;
      function bcRaceLog() {
        var phase = $scope.phase, quali = $scope.sessionKind === 'quali';
        var lead = $scope.bcRunning[0] || null;
        var fastRow = $scope.bestLapPid != null ? $scope.bcRowOf[$scope.bestLapPid] : null;
        var fastTime = fastRow ? (quali ? fastRow.qualiBest : fastRow.raceBest) : null;
        // Drivers by name: one who left and came back can have another id, and
        // theirs go to somebody else.
        var snap = { phase: phase, flag: $scope.flag, lead: lead && lead.id, leadName: lead && lead.name,
                     fastName: fastRow && fastRow.name, fastTime: fastTime, byId: {} };
        $scope.drivers.forEach(function (r) {
          snap.byId[r.id] = { name: r.name, status: r.status, pits: r.pitStops || 0, joker: r.jokerTaken || 0,
                              pen: r.penaltySeconds || 0, black: r.blackFlag != null };
        });
        var p = bcRacePrev;
        bcRacePrev = snap;
        if ($scope.raceSessionLive()) { bcDerbyHeld = false; }
        // A session starting is a clean sheet.
        if (p && p.phase !== phase && (phase === 'grid' || (phase === 'qualifying' && p.phase !== 'grid'))) {
          $scope.bcLog.race = [];
        }
        if (!p) { return; }
        var clock = (typeof $scope.raceClock === 'number' && phase !== 'grid' && phase !== 'countdown')
          ? $scope.formatRaceTime($scope.raceClock) : '';
        var live = phase === 'racing' || phase === 'qualifying';
        function say(kind, text) { bcLogAdd('race', kind, text, clock); }
        if (p.phase !== phase) {
          if (phase === 'racing' && !quali) { say('flag', 'Green flag: the race is on'); }
          else if (phase === 'qualifying') { say('flag', 'Qualifying is open'); }
          else if (phase === 'finished' && (p.phase === 'racing' || p.phase === 'qualifying')) {
            say('flag', quali ? 'Qualifying is over' : 'Checkered flag');
          }
        } else if (live && p.flag !== $scope.flag) {
          if ($scope.flag === 'yellow') { say('caution', 'Caution: yellow flag'); }
          else if ($scope.flag === 'red') { say('red', 'Red flag: the session is stopped'); }
          else { say('flag', 'Green flag: racing resumes'); }
        }
        $scope.drivers.forEach(function (r) {
          var was = p.byId[r.id];
          if (!was || was.name !== r.name) { return; }
          var name = $scope.driverName(r);
          if (r.status !== was.status) {
            if (r.status === 'dnf' || r.status === 'dsq') {
              say('out', name + ': ' + $scope.outcomeLabel(r));
            } else if (r.status === 'finished' && r.position === 1 && !quali) {
              say('win', name + ' wins');
            }
          }
          if ((r.pitStops || 0) > was.pits) { say('pit', name + ' pits (stop ' + r.pitStops + ')'); }
          if ((r.jokerTaken || 0) > was.joker) {
            say('joker', name + ' takes the joker' + (r.jokerLap ? ' on lap ' + r.jokerLap : ''));
          }
          if ((r.penaltySeconds || 0) > was.pen) {
            say('penalty', name + ': +' + ((r.penaltySeconds || 0) - was.pen).toFixed(1) + 's penalty');
          }
          if (r.blackFlag != null && !was.black) {
            say('penalty', 'Black flag: ' + name + (r.blackWhy ? ' (' + r.blackWhy + ')' : ''));
          }
        });
        if (live && p.phase === phase && snap.lead != null && p.lead != null && snap.leadName !== p.leadName) {
          var was = $scope.bcRowOf[p.lead];
          say('lead', $scope.driverName(lead) + (quali ? ' is on provisional pole'
            : ' leads' + (was ? ', from ' + $scope.driverName(was) : '')));
        }
        if (live && fastRow && typeof fastTime === 'number'
            && (snap.fastName !== p.fastName || fastTime !== p.fastTime)) {
          say('fastest', 'Fastest lap: ' + $scope.driverName(fastRow) + ' ' + $scope.formatLap(fastTime));
        }
      }

      // --- the derby on the board ------------------------------------------
      // Still in, and out in the order they went (the server's sort), cut
      // once per broadcast.
      $scope.bcDerbyIn = [];
      $scope.bcDerbyOut = [];
      $scope.bcDerbyPlace = {};   // id -> finishing place
      var bcDerbyPrev = null;
      // A derby SEEN to be decided stays on the board with its winner, until a
      // race session or a ladder goes live (derbyOnBoard drops it at the
      // flag). Seen, not read: a board opened later, or rebuilt by the pause
      // menu, shows the race view as before rather than an old result.
      var bcDerbyHeld = false;
      $scope.bcDerbyOnBoard = function () {
        return $scope.derbyOnBoard() || (bcDerbyHeld && $scope.derby.phase === 'finished'
          && !$scope.raceSessionLive() && !$scope.dragLive());
      };
      function bcDerby() {
        var d = $scope.derby, inList = [], outList = [];
        d.players.forEach(function (p) { (p.status === 'eliminated' ? outList : inList).push(p); });
        $scope.bcDerbyIn = inList;
        $scope.bcDerbyOut = outList;
        var snap = { phase: d.phase, winner: d.winner, byId: {} };
        d.players.forEach(function (p) {
          snap.byId[p.id] = { status: p.status, lives: p.lives, t: $scope.hitNum(p, 't') };
        });
        // On points the server's order is the places; else the cars still in
        // come first, then the ones out, last out first.
        var place = {};
        (d.byPoints ? d.players : inList.concat(outList)).forEach(function (p, i) { place[p.id] = i + 1; });
        $scope.bcDerbyPlace = place;
        var prev = bcDerbyPrev;
        bcDerbyPrev = snap;
        if (prev && prev.phase !== 'finished' && d.phase === 'finished') { bcDerbyHeld = true; }
        if (d.phase !== 'finished') { bcDerbyHeld = false; }
        if (prev && prev.phase !== d.phase && d.phase === 'forming') { $scope.bcLog.derby = []; }
        if (!prev) { return; }
        var clock = d.phase === 'running' || d.phase === 'finished' ? $scope.formatDerbyTime(d.time) : '';
        function say(kind, text) { bcLogAdd('derby', kind, text, clock); }
        if (prev.phase !== d.phase) {
          if (d.phase === 'running') { say('flag', 'The derby is on'); }
          else if (d.phase === 'idle' && (prev.phase === 'forming' || prev.phase === 'countdown')) {
            say('red', 'The derby is called off');
          }
        }
        // Still in, the winner included: the last car out leaves one.
        var left = inList.length;
        d.players.forEach(function (p) {
          var was = prev.byId[p.id];
          if (!was) { return; }
          var name = $scope.driverName(p);
          if (p.status === 'eliminated' && was.status !== 'eliminated') {
            say('out', name + ' is out' + (p.reason ? ': ' + p.reason : '') + ' (' + left + ' left)');
          } else if (p.status === 'alive' && typeof p.lives === 'number' && typeof was.lives === 'number'
              && p.lives < was.lives) {
            say('life', name + ' counted out: ' + p.lives + (p.lives === 1 ? ' life' : ' lives') + ' left');
          }
          var downs = $scope.hitNum(p, 't');
          if (downs > was.t) { say('life', name + ' gets a takedown (' + downs + ')'); }
        });
        if (d.winner && d.winner !== prev.winner) {
          var w = d.players.filter(function (p) { return p.status === 'winner'; })[0];
          say('win', (w ? $scope.driverName(w) : String(d.winner)) + ' wins the derby');
        }
      }
      // Lives as pips: `lit` the ones left, else the ones lost. One glyph for
      // both (an open circle draws at another size); strings, digest-stable.
      $scope.bcLives = function (p, lit) {
        var max = Math.max(1, Number($scope.derby.lives) || 1);
        var n = Math.max(0, Math.min(max, Number(p && p.lives) || 0));
        return new Array((lit ? n : max - n) + 1).join('\u25CF');
      };
      $scope.bcDerbyMode = function () {
        if ($scope.derby.mode !== 'dm') { return $scope.derby.byPoints ? 'MOST POINTS WIN' : 'LAST MAN STANDING'; }
        var n = Number($scope.derby.lives) || 1;
        return 'DEATHMATCH \u00B7 ' + n + (n === 1 ? ' LIFE' : ' LIVES');
      };

      // ------------------------------------------------------------------
      // Formatting helpers
      // ------------------------------------------------------------------
      function pad2(n) { return (n < 10 ? '0' : '') + n; }

      $scope.formatRaceTime = function (t) {
        if (!t || t < 0) { return '00:00'; }
        var m = Math.floor(t / 60);
        var s = Math.floor(t % 60);
        return pad2(m) + ':' + pad2(s);
      };

      // A DELTA IS ONLY WORTH SHOWING WITH ITS SIGN. Always three decimals and
      // always an explicit + or -, so the eye reads the direction before it
      // reads the number.
      $scope.formatDelta = function (d) {
        if (d === null || d === undefined) { return ''; }
        return (d >= 0 ? '+' : '-') + Math.abs(d).toFixed(3);
      };
      // Green is faster (a negative delta), red slower; an exact tie is neither.
      $scope.deltaClass = function (d) {
        if (d === null || d === undefined || d === 0) { return ''; }
        return d < 0 ? 'rm-delta-faster' : 'rm-delta-slower';
      };
      $scope.formatLap = function (t) {
        if (t === null || t === undefined) { return '-'; }
        var m = Math.floor(t / 60);
        var s = t - m * 60;
        return m + ':' + (s < 10 ? '0' : '') + s.toFixed(3);
      };

      // Running lap clock: tenths, not thousandths. At a 100 ms render tick the
      // thousandths digit would be frozen noise, and the coarser precision also
      // sets the live readout apart from a held (official) time at a glance.
      $scope.formatLapLive = function (t) {
        if (t === null || t === undefined) { return '-'; }
        var m = Math.floor(t / 60);
        var s = t - m * 60;
        return m + ':' + (s < 10 ? '0' : '') + s.toFixed(1);
      };
