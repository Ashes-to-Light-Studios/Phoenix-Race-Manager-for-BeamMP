      // ------------------------------------------------------------------
      // Broadcast feed: race data for a stream's overlay, served on this PC
      // ------------------------------------------------------------------
      // Lua owns the setting (feed.lua): the listener has to come up with the
      // game, app on screen or not. This panel shows what Lua says and asks it
      // to change. Open to everyone: it is this PC's own port, serving what this
      // player already sees, and nothing on the server changes.
      $scope.feed = { available: true, on: false, running: false, starting: false,
                      port: 8128, lan: false, error: null, clients: 0, streams: 0,
                      lanIp: null, urls: {} };
      $scope.feedUi = { port: '8128', portEditing: false, lanConfirm: false,
                        showKey: false, newKeyConfirm: false, copied: false, copiedWhat: null,
                        controlConfirm: false, showControl: false, newControlKeyConfirm: false };
      // Built when the status arrives, not per digest: ng-repeat over a fresh
      // array of fresh objects never settles.
      $scope.feedLinks = [];
      function feedLinksFor(f) {
        var u = f.urls || {};
        var list = [
          { label: 'Overlay: order', url: u.tower },
          { label: 'Overlay: grid', url: u.grid },
          { label: 'Overlay: banner', url: u.banner },
          { label: 'Overlay: banner ticker', url: u.bannerTicker },
          { label: 'Overlay: drag bracket', url: u.bracket },
          { label: 'Overlay: drag pass', url: u.pass },
          { label: 'Data (JSON)', url: u.json },
          { label: 'Live stream', url: u.stream }
        ];
        if (f.lan && u.lan) {
          list.push({ label: 'Other PCs: overlay', url: u.lanOverlay });
          list.push({ label: 'Other PCs: JSON', url: u.lanJson });
        }
        return list.filter(function (l) { return !!l.url; });
      }
      $scope.$on('RaceManagerFeed', function (event, data) {
        $scope.$evalAsync(function () {
          if (!data || typeof data !== 'object') { return; }
          if (!data.urls) { data.urls = {}; }
          $scope.feed = data;
          $scope.feedLinks = feedLinksFor(data);
          if (!$scope.feedUi.portEditing) { $scope.feedUi.port = String(data.port || ''); }
          if (data.lan) { $scope.feedUi.lanConfirm = false; }
        });
      });
      $scope.feedToggle = function () {
        bngApi.engineLua('raceManager.feedSet(' + (!$scope.feed.on) + ', nil, nil)');
      };
      // Applied on Enter or leaving the box. Lua checks it and says why not.
      $scope.feedApplyPort = function () {
        $scope.feedUi.portEditing = false;
        var p = parseInt($scope.feedUi.port, 10);
        if (p === $scope.feed.port) { return; }
        bngApi.engineLua('raceManager.feedSet(nil, ' + (isNaN(p) ? -1 : p) + ', nil)');
      };
      $scope.feedLanAsk = function () { $scope.feedUi.lanConfirm = true; };
      $scope.feedLanCancel = function () { $scope.feedUi.lanConfirm = false; };
      $scope.feedLanSet = function (on) {
        $scope.feedUi.lanConfirm = false;
        bngApi.engineLua('raceManager.feedSet(nil, nil, ' + (on === true) + ')');
      };
      $scope.feedStatusText = function () {
        var f = $scope.feed;
        if (f.available === false) { return 'Not available in this version of the game.'; }
        if (f.running) {
          var n = f.clients || 0;
          return 'On: port ' + f.port + (f.lan ? ', this PC and the local network. ' : ', this PC only. ')
            + (n ? (n + (n === 1 ? ' reader' : ' readers') + ' connected.') : 'Nothing reading it yet.');
        }
        if (f.starting) { return 'Starting: waiting for port ' + f.port + '...'; }
        return 'Off. Race data for your stream\'s overlay, served by this game on this PC.';
      };
      // A click on a link selects it, ready to copy.
      $scope.feedSelect = function ($event) {
        try { $event.target.select(); } catch (e) { /* not an input */ }
      };
      // The overlay's look: the style editor's link goes to the clipboard, since
      // the game will not open a page on this PC (feed.lua feedOpenStyle). The
      // link carries the style key, so it is shown only on request, with a
      // warning to keep it off stream. And the folder its files live in.
      var feedCopyTimer = null;
      $scope.feedOpenStyle = function () {
        $scope.feedUi.copied = false;
        bngApi.engineLua('raceManager.feedOpenStyle()');
      };
      // Not copied: the link is shown, to copy by hand.
      $scope.$on('RaceManagerFeedCopy', function (event, data) {
        $scope.$evalAsync(function () {
          var ok = !!(data && data.copied);
          var what = data && (data.what === 'control' || data.what === 'prlm') ? data.what : 'style';
          $scope.feedUi.copied = ok;
          $scope.feedUi.copiedWhat = what;
          if (!ok && what === 'control') { $scope.feedUi.showControl = true; }
          else if (!ok && what === 'prlm') { $scope.feedUi.showPrlm = true; }
          else if (!ok) { $scope.feedUi.showKey = true; }
          if (feedCopyTimer) { clearTimeout(feedCopyTimer); feedCopyTimer = null; }
          if (ok) {
            feedCopyTimer = setTimeout(function () {
              feedCopyTimer = null;
              $scope.$evalAsync(function () { $scope.feedUi.copied = false; });
            }, 8000);
          }
        });
      });
      $scope.feedOpenFolder = function () { bngApi.engineLua('raceManager.feedOpenFolder()'); };
      $scope.feedToggleKey = function () { $scope.feedUi.showKey = !$scope.feedUi.showKey; };
      $scope.feedNewKeyAsk = function () { $scope.feedUi.newKeyConfirm = true; };
      $scope.feedNewKeyCancel = function () { $scope.feedUi.newKeyConfirm = false; };
      $scope.feedNewKey = function () {
        $scope.feedUi.newKeyConfirm = false;
        bngApi.engineLua('raceManager.feedNewKey()');
      };
      // RACE CONTROL (admins): the race-night buttons on a page of their own,
      // with its own key. Copied, not opened, for the same reason as the style
      // editor; the network link is for a phone or a second PC.
      $scope.feedControlAsk = function () { $scope.feedUi.controlConfirm = true; };
      $scope.feedControlCancel = function () { $scope.feedUi.controlConfirm = false; };
      $scope.feedSetControl = function (on) {
        $scope.feedUi.controlConfirm = false;
        if (on !== true) { $scope.feedUi.showControl = false; }
        bngApi.engineLua('raceManager.feedSetControl(' + (on === true) + ')');
      };
      $scope.feedCopyControl = function (lan) {
        $scope.feedUi.copied = false;
        bngApi.engineLua('raceManager.feedCopyControl(' + (lan === true) + ')');
      };
      $scope.feedToggleControlLink = function () { $scope.feedUi.showControl = !$scope.feedUi.showControl; };
      // The League Manager page (feedprlm.lua): only while the server is linked
      // to a league and cannot send its results itself.
      $scope.feedCopyPrlm = function () {
        $scope.feedUi.copied = false;
        bngApi.engineLua('raceManager.feedCopyPrlm()');
      };
      $scope.feedNewControlKeyAsk = function () { $scope.feedUi.newControlKeyConfirm = true; };
      $scope.feedNewControlKeyCancel = function () { $scope.feedUi.newControlKeyConfirm = false; };
      $scope.feedNewControlKey = function () {
        $scope.feedUi.newControlKeyConfirm = false;
        bngApi.engineLua('raceManager.feedNewControlKey()');
      };
