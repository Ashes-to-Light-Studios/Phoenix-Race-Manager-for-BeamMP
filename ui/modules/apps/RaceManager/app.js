angular.module('beamng.apps')

/**
 * Phoenix Race Manager: the panel (docs/ARCHITECTURE.md, "Parts of the panel").
 * Everything it shows comes from the server through raceManager.lua's guihooks.
 * Those arrive outside Angular's digest: use $scope.$evalAsync.
 */
.directive('raceManager', [function () {
  return {
    templateUrl: '/ui/modules/apps/RaceManager/app.html',
    replace: true,
    restrict: 'EA',
    scope: true,
    controller: ['$scope', '$element', '$interval', function ($scope, $element, $interval) {

      // @include panel/state.js

      // @include panel/lapclock.js

      // @include panel/menu.js

      // @include panel/cup.js
      // @include panel/loop.js
      // @include panel/bots.js

      // @include panel/derbydrag.js

      // @include panel/names.js

      // @include panel/board.js

      // @include panel/feed.js

      // @include panel/teams.js

      // @include panel/gaps.js

      // @include panel/update.js

      // @include panel/gates.js

      // @include panel/notices.js

      // @include panel/derby.js

      // @include panel/drag.js

      // @include panel/arena.js

      // @include panel/session.js

      // @include panel/maps.js

      // @include panel/online.js
      // @include panel/contacts.js

      // @include panel/laps.js

      // @include panel/penalties.js

      // @include panel/caution.js

      // @include panel/racestart.js

      // @include panel/garage.js

      // @include panel/grid.js
      // @include panel/hits.js

      // @include panel/review.js
      // @include panel/raceview.js
      // @include panel/pits.js
      // @include panel/length.js

      // @include panel/editor.js

      // @include panel/layouts.js

      // @include panel/preview.js

      // @include panel/hud.js

      // ------------------------------------------------------------------
      // Lifecycle: load the backend and pull current state immediately so the
      // window is never blank, even before the first server broadcast.
      // ------------------------------------------------------------------
      // requestState also pulls the map-filtered layout list from the server.
      bngApi.engineLua('extensions.load("raceManager"); raceManager.requestState()');
      // Demo Derby module: pull its state separately (isolated channel).
      bngApi.engineLua('raceManager.derbyRequestState()');
      // And the ladder, for everybody: it is pushed only on change, and a driver
      // has no tab to pull it from.
      bngApi.engineLua('raceManager.dragRequestState()');
      // The broadcast feed's status, for the menu's ON tag.
      bngApi.engineLua('raceManager.feedStatus()');
      // A map lap being recorded, for Record Map after a UI reload.
      bngApi.engineLua('raceManager.trackMapRecStatus()');
      // Re-assert the editor flags on mount (Lua was told "closed" on teardown).
      pushEditorOpen();
    }]
  };
}]);
