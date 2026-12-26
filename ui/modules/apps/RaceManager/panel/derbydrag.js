      // ----------------------------------------------------------------
      // DEMO DERBY (isolated module) - separate state, events and commands;
      // nothing here touches the circuit racing scope above.
      // ----------------------------------------------------------------
      $scope.derby = {
        phase: 'idle',        // idle | running | finished (server authoritative)
        time: 0,
        // The lives RULE in force this derby, mirrored from the server. 1 is the
        // behavior that has always existed: counted out once and you are out.
        lives: 1,
        // The arena itself, mirrored from the server so the setup panel can
        // list and edit it entry by entry. The counts are kept alongside
        // because the header and the disabled rules read them everywhere.
        boundary: [],         // [{ x, y, z }] in perimeter order
        startPositions: [],   // [{ x, y, z, hx, hy }], slot 1 first
        boundaryCount: 0,
        startCount: 0,        // derby starting grid slots placed
        // Which editor authored the polygon ('polygon' drive-and-place, 'rect'
        // from a center); gameplay reads `boundary` either way.
        boundaryMode: 'polygon',
        shape: null,          // { cx, cy, cz, halfW, halfL, rot } while 'rect'
        wallHeight: 6,        // how tall the arena walls are drawn (visual only)
        wallDepth: 1.5,       // how far they drop below the boundary (visual only)
        // Who takes part: everyone connected in a car who is not spectating,
        // plus anyone an admin added.
        entrants: 0,          // how many would be in a derby started right now
        maxResets: -1,        // resets per driver per derby (-1 = unlimited)
        visualize: true,      // boundary/grid visuals shown (client-local)
        winner: null,
        hitsOn: false,        // hits are scored: the board has their columns
        byPoints: false,      // and the most points win this one
        lethal: null,         // { name, t, p }: Most Lethal, once it is over
        mode: 'lms',          // lms | dm, the rule in force (derbyUi.mode is the input)
        players: []           // { id, name, status, reason, elimTime, resets }
      };
      // Dot rule again: these inputs live inside the ng-if derby panel.
      // `confirm` is the pending Replace / Overwrite / Delete question, the same
      // shape the track layouts use: null when nothing is being asked.
      $scope.derbyUi = { oob: 5, demo: 10, lives: 1, resets: -1, mode: 'lms',
                         name: '', selected: '', confirm: null };

      // ----------------------------------------------------------------
      // DRAG RACING (isolated module): the ladder, the strip and the tree.
      $scope.drag = {
        // idle | ready | staging | tree | running | result | complete
        phase: 'idle',
        format: 'single', lanes: 2, advance: 1, cut: 0, roundLimit: 3,
        tree: 'sportsman', seed: 'random',
        dialIn: false, breakout: true, timeout: 60,
        // How a car gets onto the line, and who drops the tree once it is
        // there. 'rollup' is the strip's own answer to both.
        stageMode: 'rollup', autoStart: true, stageWait: 45,
        // Putting a car on the strip repairs and refuels it, unless these are
        // off: then damage and fuel carry from pass to pass.
        repair: true, refuel: true,
        // What the LOADED TRACK offers (lanes are its start positions, the
        // finish its last gate), so the panel can say why a build is refused.
        stripLanes: 0, stripGates: 0,
        round: 0, roundLabel: '', roundSide: 'w', roundCount: 0,
        passIndex: 0, passCount: 0,
        champion: null,
        // What is on the strip right now is a warm-up rather than a round of
        // the tournament. The controls look identical, so the panel says which.
        practice: false,
        finishOrder: [],
        entrants: [],     // the whole field, in seed order, with its records
        board: [],        // the ladder: rounds, each with its passes
        current: null     // the pass in front of you, lane by lane
      };
      // Dot rule: these inputs live inside the ng-if drag panel, so a bare
      // scalar would be shadowed on the child scope and the Apply button would
      // post the default. See the header of tests/ui_bindings_test.lua.
      $scope.dragUi = { format: 'single', lanes: 2, advance: 1, cut: 0,
                        rounds: 3, tree: 'sportsman', seed: 'random',
                        dialIn: false, breakout: true, timeout: 60, dial: '',
                        dialSeed: '', dialFor: '',
                        stageMode: 'rollup', autoStart: true, stageWait: 45,
                        repair: true, refuel: true };
      // Re-pairing on the ladder board: the seed picked first, then the one it
      // trades places with. An object for the dot rule.
      $scope.dragPick = { seed: null };
      // The tree, as this client's own lights, pushed by the Lua module (see
      // drag.lua). The stage bulbs are where the car stands, apart from the
      // ambers; under 'hold' both are lit on placement.
      $scope.dragLight = { stage: 'off', lane: null, delay: 0, dial: null,
                           prestaged: false, staged: false, rollup: false };
      // ...and this driver's own last pass, held on screen after the lights
      // have gone out. The board agrees a beat later; this is the number that
      // is already there when they look up.
      $scope.dragLast = { rt: null, et: null, speed: null, foul: false };
      // Last server config values: a broadcast overwrites an input only while it
      // still shows the previous one, so an edit in progress survives.
      var dragCfgSeen = { format: null, lanes: null, advance: null, cut: null,
                          rounds: null, tree: null, seed: null, timeout: null,
                          stageWait: null };

      // The rectangle sliders, as FULL spans in meters (Lua halves them).
      // `square` links width and length.
      $scope.rectUi = { width: 120, length: 120, rot: 0, wall: 6, wallDepth: 1.5, square: false };
      // Saved arenas for the hosted map (same workflow as track layouts).
      $scope.derbyLayouts = [];
      $scope.derbyLayoutMap = '';
      $scope.derbyDropdownOpen = false;
      // Last config values mirrored from the server. Broadcasts only overwrite
      // an input while it still shows the previous server value; an edit in
      // progress (field differs) survives marker drops and other rebroadcasts.
      var derbyCfgSeen = { oob: null, demo: null, lives: null, resets: null };
      // The same rule for the sliders, declared up here for the broadcast
      // handler. Every key syncRectField uses MUST be seeded null: undefined
      // matches neither branch, and the slider never follows again.
var rectSeen = { width: null, length: null, rot: null, wall: null, wallDepth: null };
      function syncRectField(key, value) {
        if (typeof value !== 'number') { return; }
        var rounded = Math.round(value * 10) / 10;
        if (rectSeen[key] === null || Number($scope.rectUi[key]) === rectSeen[key]) {
          $scope.rectUi[key] = rounded;
        }
        rectSeen[key] = rounded;
      }
      // Pull the sliders into line with the arena the server sent, except a value
      // mid-drag.
      function syncRectUi() {
        if ($scope.derby.wallHeight != null) {
          syncRectField('wall', $scope.derby.wallHeight);
        }
        if ($scope.derby.wallDepth != null) {
          syncRectField('wallDepth', $scope.derby.wallDepth);
        }
        var s = $scope.derby.shape;
        if (!s) { return; }
        syncRectField('width', s.halfW * 2);
        syncRectField('length', s.halfL * 2);
        syncRectField('rot', s.rot * 180 / Math.PI);
      }
      $scope.derbyWarning = null;  // { type: 'oob'|'stopped', remaining } or null
      // The open entry, 1-based, or null: one per list, since both show at once.
      // Only controller functions write them, so no child scope shadows one.
      $scope.derbySelMarker = null;
      $scope.derbySelStart = null;

      var PHASE_LABELS = {
        waiting:    'Waiting',
        qualifying: 'Qualifying',
        grid:       'Grid Locked',
        countdown:  'Countdown',
        racing:     'Racing',
        finished:   'Race Over'
      };
      // Grid and countdown are shared, so a qualifying one says so.
      var QUALI_PHASE_LABELS = {
        grid:      'Quali Grid',
        countdown: 'Quali Countdown'
      };
      var STATUS_LABELS = {
        waiting:    'Waiting',
        qualifying: 'On Track',
        gridded:    'On Grid',
        called:     'Not Ready',
        racing:     'Racing',
        finished:   'Finished',
        dsq:        'Disqualified',
        dnf:        'DNF'
      };
