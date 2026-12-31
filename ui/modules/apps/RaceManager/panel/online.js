      // ------------------------------------------------------------------
      // Updates from GitHub (server/RaceManager/update.lua)
      // ------------------------------------------------------------------
      // The state rides this admin's own RaceManagerUpdate (prmUpdate). The
      // banner asks once per app load and version; Not now hides it, and the
      // Admin tab keeps the button. Installing is the admin tier's.
      $scope.prmUpdate = null;
      $scope.updateUi = { confirm: false, notes: false, dismissed: null };
      $scope.updateAvailable = function () {
        var u = $scope.prmUpdate;
        return !!(u && u.available && u.latest);
      };
      // Never over a running session: the banner waits for the field to be idle.
      $scope.updateAskShowing = function () {
        var u = $scope.prmUpdate;
        return $scope.isFullAdmin() && $scope.updateAvailable() && u.phase === 'idle'
          && !u.busy && $scope.updateUi.dismissed !== u.latest && !$scope.broadcastMode() && !$scope.minimalMode();
      };
      $scope.updateDismiss = function () {
        $scope.updateUi.dismissed = $scope.prmUpdate ? $scope.prmUpdate.latest : null;
        $scope.updateUi.confirm = false;
      };
      $scope.updateAsk = function () { $scope.updateUi.confirm = true; };
      $scope.updateAskCancel = function () { $scope.updateUi.confirm = false; };
      $scope.updateStart = function () {
        var u = $scope.prmUpdate;
        $scope.updateUi.confirm = false;
        if (!u || !u.latest) { return; }
        bngApi.engineLua('raceManager.updateStart(' + luaStr(u.latest) + ')');
      };
      $scope.updateCancel = function () {
        bngApi.engineLua('raceManager.updateCancel()');
      };
      $scope.updateCheck = function () {
        bngApi.engineLua('raceManager.updateCheck()');
      };
      $scope.updateToggleNotes = function () { $scope.updateUi.notes = !$scope.updateUi.notes; };

      // ------------------------------------------------------------------
      // Install from this PC (upload.lua here, update.lua on the server)
      // ------------------------------------------------------------------
      // This PC's side (the folder, the sending) comes on RaceManagerUpload;
      // the server's (received, checked, ready) on prmUpdate.
      $scope.uploadUi = {
        local: { phase: 'idle', files: [], dir: 'settings/raceManager/update' },
        confirm: false, listed: false
      };
      $scope.$on('RaceManagerUpload', function (event, data) {
        $scope.$evalAsync(function () {
          if (!data || typeof data !== 'object') { return; }
          data.files = toArray(data.files);
          $scope.uploadUi.local = data;
        });
      });
      $scope.uploadRefresh = function () { bngApi.engineLua('raceManager.uploadList()'); };
      $scope.uploadOpenFolder = function () { bngApi.engineLua('raceManager.uploadOpenFolder()'); };
      $scope.uploadSend = function (name) {
        bngApi.engineLua('raceManager.uploadStart(' + luaStr(name) + ')');
      };
      $scope.uploadStop = function () { bngApi.engineLua('raceManager.uploadCancel()'); };
      $scope.uploadBusy = function () {
        var p = $scope.uploadUi.local.phase;
        return p === 'sending' || p === 'waiting';
      };
      // The server still receiving or checking an upload.
      $scope.uploadOnServer = function () {
        var u = $scope.prmUpdate;
        return !!(u && u.upload && (u.phase === 'receiving'
          || (u.phase === 'verifying' && u.upload.state === 'verifying')));
      };
      $scope.uploadReady = function () {
        var u = $scope.prmUpdate;
        return !!(u && u.phase === 'ready' && u.source === 'upload');
      };
      $scope.uploadAskInstall = function () { $scope.uploadUi.confirm = true; };
      $scope.uploadAskCancel = function () { $scope.uploadUi.confirm = false; };
      $scope.uploadInstall = function () {
        var u = $scope.prmUpdate;
        $scope.uploadUi.confirm = false;
        if (!$scope.uploadReady()) { return; }
        bngApi.engineLua('raceManager.uploadInstall(' + luaStr(u.target) + ', '
          + (u.targetNewer ? 'false' : 'true') + ')');
      };
      $scope.uploadDiscard = function () {
        $scope.uploadUi.confirm = false;
        $scope.updateCancel();
      };
      $scope.uploadSize = function (n) {
        if (typeof n !== 'number') { return ''; }
        return n >= 1048576 ? (n / 1048576).toFixed(2) + ' MB' : Math.max(1, Math.round(n / 1024)) + ' KB';
      };
      $scope.uploadProgressText = function () {
        var l = $scope.uploadUi.local, u = $scope.prmUpdate;
        if (u && u.phase === 'verifying') { return 'The server is checking it…'; }
        if (l.phase === 'waiting') { return 'Sent. Waiting for the server to check it…'; }
        if (l.phase === 'sending' && l.total) {
          return 'Sending ' + (l.name || '') + ': ' + (l.sent || 0) + ' of ' + l.total + ' pieces…';
        }
        if (u && u.upload && u.phase === 'receiving') {
          return 'The server has ' + (u.upload.got || 0) + ' of ' + (u.upload.total || 0) + ' pieces…';
        }
        return '';
      };
      // Seconds since 1970 (the server's os.time) as this PC's local time.
      $scope.updateWhen = function (sec) {
        if (!sec) { return ''; }
        var d = new Date(sec * 1000);
        var pad = function (n) { return (n < 10 ? '0' : '') + n; };
        return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate())
          + ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes());
      };
      $scope.updateStatusText = function () {
        var u = $scope.prmUpdate;
        if (!u) { return ''; }
        if (u.hosted) { return 'Hosted version: you update it by replacing its files.'; }
        if (u.online === false) { return 'In-game updates are off: this server does not go online by itself.'; }
        if (!u.enabled) { return 'Update checks are off (updateCheck in config.json).'; }
        if (u.checking) { return 'Asking GitHub for the newest release…'; }
        if ($scope.updateAvailable()) {
          return 'v' + u.latest + ' is out' + (u.title ? ': ' + u.title : '') + '.';
        }
        if (u.latest) {
          return 'Up to date' + (u.checkedAt ? ', checked ' + $scope.updateWhen(u.checkedAt) : '') + '.';
        }
        // A failed look says why on its own line.
        return u.checkError ? '' : 'Not checked yet.';
      };

      // ------------------------------------------------------------------
      // Discord (server/RaceManager/discord.lua, an optional add-on)
      // ------------------------------------------------------------------
      // prmDiscord rides this admin's own RaceManagerUpdate. The webhook URL
      // goes up once and never comes back: the server sends whether one is
      // set and the last digits of its id. Changing anything is the admin tier's.
      $scope.prmDiscord = null;
      $scope.discordUi = { editing: false, url: '', confirmRemove: false };
      var DISCORD_HOOK = /^https:\/\/(discord\.com|discordapp\.com|ptb\.discord\.com|canary\.discord\.com)\/api\/(v\d+\/)?webhooks\/\d+\/[\w-]{20,100}(\?thread_id=\d+)?$/;
      function discordSend(change) {
        bngApi.engineLua('raceManager.discordSet(' + luaStr(JSON.stringify(change)) + ')');
      }
      $scope.discordUrlOk = function () {
        return DISCORD_HOOK.test(($scope.discordUi.url || '').trim());
      };
      $scope.discordEdit = function () {
        $scope.discordUi.editing = true;
        $scope.discordUi.url = '';
        $scope.discordUi.confirmRemove = false;
      };
      $scope.discordEditCancel = function () {
        $scope.discordUi.editing = false;
        $scope.discordUi.url = '';
      };
      $scope.discordSaveUrl = function () {
        var url = ($scope.discordUi.url || '').trim();
        if (!DISCORD_HOOK.test(url)) { return; }
        discordSend({ webhook: url });
        $scope.discordEditCancel();
      };
      $scope.discordAskRemove = function () { $scope.discordUi.confirmRemove = true; };
      $scope.discordCancelRemove = function () { $scope.discordUi.confirmRemove = false; };
      $scope.discordRemove = function () {
        $scope.discordUi.confirmRemove = false;
        discordSend({ clear: true });
      };
      $scope.discordOn = function (kind) {
        var d = $scope.prmDiscord;
        if (!d) { return false; }
        return kind === 'attach' ? !!d.attach : !!(d.post && d.post[kind]);
      };
      $scope.discordToggle = function (kind) {
        if (!$scope.prmDiscord) { return; }
        if (kind === 'attach') { discordSend({ attach: !$scope.discordOn('attach') }); return; }
        var post = {};
        post[kind] = !$scope.discordOn(kind);
        discordSend({ post: post });
      };
      $scope.discordTest = function () { bngApi.engineLua('raceManager.discordTest()'); };
      $scope.discordRetry = function () { bngApi.engineLua('raceManager.discordRetry()'); };
      $scope.discordStatusText = function () {
        var d = $scope.prmDiscord;
        if (!d) { return ''; }
        if (!d.configured) { return 'Off: no webhook set, so nothing is posted.'; }
        var s = 'Posting to webhook ' + (d.hint || '') + (d.thread ? ' (into a thread)' : '');
        if (d.sending) { return s + '. Sending now…'; }
        if (d.queued) { return s + '. ' + d.queued + ' waiting to send.'; }
        return s + '.';
      };

      // ------------------------------------------------------------------
      // The League Manager link (server/RaceManager/prlm.lua, optional)
      // ------------------------------------------------------------------
      // prmLeague rides this admin's own RaceManagerUpdate, and only from a
      // server linked to a league. Nothing here is set from the panel: the
      // link is the file the league made in the League Manager.
      $scope.prmLeague = null;
