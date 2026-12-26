      // ------------------------------------------------------------------
      // Contacts between cars (contacts.lua, contactlab.lua): full admins only
      // ------------------------------------------------------------------
      // prmContacts is the server's: the log, and the lab's board and verdicts.
      // lab.local is this game's: which cars are ours and what they are doing.
      $scope.prmContacts = null;
      $scope.lab = { local: null, speed: 40, delay: 0, jitter: 0, drop: 0 };
      function contactsIn(d) {
        if (!d || typeof d !== 'object') { return null; }
        if (d.lab) {
          ['recent', 'score', 'scenarios'].forEach(function (k) { d.lab[k] = toArray(d.lab[k]); });
          d.lab.recent.forEach(function (c) { c.pts = toArray(c.pts); });
        }
        return d;
      }
      $scope.$on('RaceManagerContactLab', function (event, data) {
        $scope.$evalAsync(function () {
          if (!data || typeof data !== 'object') { return; }
          data.cars = toArray(data.cars);
          // The first after a load fills the boxes; later ones never type over them.
          if (!$scope.lab.local) {
            $scope.lab.speed = data.speed;
            ['delay', 'jitter', 'drop'].forEach(function (k) { $scope.lab[k] = (data.lag || {})[k] || 0; });
          }
          $scope.lab.local = data;
        });
      });
      $scope.contactLogSet = function (on) { bngApi.engineLua('raceManager.contactLogSet(' + (on ? 'true' : 'false') + ')'); };
      $scope.labDo = function (what) { bngApi.engineLua('raceManager.contactLab(' + luaStr(what) + ')'); };
      $scope.labRun = function (id) { bngApi.engineLua('raceManager.contactLab("run", ' + luaStr(id) + ')'); };
      $scope.labSpeed = function () {
        bngApi.engineLua('raceManager.contactLab("speed", ' + (Number($scope.lab.speed) || 40) + ')');
      };
      $scope.labLag = function () {
        var l = $scope.lab;
        bngApi.engineLua('raceManager.contactLabLag(' + [l.delay, l.jitter, l.drop].map(function (v) {
          return Number(v) || 0;
        }).join(', ') + ')');
      };
      $scope.labStep = function () {
        var run = $scope.lab.local && $scope.lab.local.run;
        return !run ? '' : ({ place: 'Placing the cars.', arm: 'Getting ready.', go: 'Running.',
          wait: 'Waiting for the last reports.', judge: 'Judging.' })[run.step] || '';
      };
      $scope.labRan = function () {
        var lab = $scope.prmContacts && $scope.prmContacts.lab;
        return lab ? lab.scenarios.filter(function (s) { return s.text; }) : [];
      };
      $scope.labCar = function (sid) {
        var mine = ($scope.lab.local && $scope.lab.local.cars || []).filter(function (c) { return c.sid === sid; })[0];
        return mine ? 'Car ' + mine.n : 'Car ' + sid;
      };
      // The attacker first, in every column that names both cars.
      $scope.labWho = function (c) {
        if (!c.by) { return $scope.labCar(c.a) + ' and ' + $scope.labCar(c.b) + ', mutual'; }
        return $scope.labCar(c.by) + ' hit ' + $scope.labCar(c.by === c.a ? c.b : c.a);
      };
      $scope.labZones = function (c) {
        return (c.by === c.b ? c.zb + ' into ' + c.za : c.za + ' into ' + c.zb)
          + (c.door ? ' (driver\'s door)' : '');
      };
      $scope.labShare = function (c) {
        var a = Math.round((c.share || 0) * 100);
        return 'Brought by ' + $scope.labCar(c.a) + ': ' + a + '%, by ' + $scope.labCar(c.b) + ': ' + (100 - a) + '%';
      };
      $scope.labDamage = function (c) {
        function n(v) { return v === undefined || v === null ? '?' : Math.round(v); }
        return c.by === c.b ? n(c.db) + ' / ' + n(c.da) : n(c.da) + ' / ' + n(c.db);
      };
      $scope.labPoints = function (c) {
        if (!c.ok) { return 'none: unconfirmed'; }
        return toArray(c.pts).map(function (p) {
          return $scope.labCar(p.car) + ' +' + p.n + (p.why === 'door' ? ' (door foul)' : '');
        }).join(', ') + (c.again ? ' (again too soon)' : '');
      };
      // The same contact as race control's list would have it.
      $scope.labVerdict = function (c) {
        if (!c.ok) { return 'not judged'; }
        var said = { spin: 'spun', off: 'left the track', stop: 'stopped', reset: 'reset' };
        return (c.inc ? 'Incident. ' : 'Contact. ') + (c.by ? $scope.labCar(c.by) + ': ' : '') + (c.cause || '')
          + toArray(c.after).map(function (f) { return '. ' + $scope.labCar(f.car) + ' ' + said[f.what]; }).join('');
      };
      $scope.prlmTest = function () { bngApi.engineLua('raceManager.prlmTest()'); };
      $scope.prlmRetry = function () { bngApi.engineLua('raceManager.prlmRetry()'); };
      // Tonight's race (Load tonight's race): results the server sends arrive
      // in the League Manager with that race chosen. The admin tier's.
      $scope.prlmTonight = function () { bngApi.engineLua('raceManager.prlmTonight()'); };
      $scope.prlmTonightClear = function () { bngApi.engineLua('raceManager.prlmTonightClear()'); };
      $scope.prlmTonightText = function () {
        var t = $scope.prmLeague && $scope.prmLeague.tonight;
        if (!t) { return ''; }
        var bits = [t.name];
        if (t.track) { bits.push('at ' + t.track); }
        if (t.date) { bits.push('(' + t.date + ')'); }
        var s = bits.join(' ');
        if (t.season) { s += ', ' + t.season; }
        s += ', ' + (t.entered || 0) + ' entered';
        if (t.heats) { s += '. A heat night: staff match each session in the League Manager'; }
        return s;
      };
      $scope.prlmStatusText = function () {
        var d = $scope.prmLeague;
        if (!d) { return ''; }
        var s = 'Linked to ' + (d.league || 'a league') + (d.label ? ' (' + d.label + ')' : '') + '.';
        if (!d.online) {
          return s + ' This server does not go online by itself, so results go to admins\' PCs:'
            + ' the League Manager page on the feed sends them.';
        }
        if (d.testing) { return s + ' Testing…'; }
        if (d.sending) { return s + ' Sending now…'; }
        if (d.queued) { return s + ' ' + d.queued + ' waiting to send.'; }
        return s + ' Results go to its review inbox as each session closes.';
      };
