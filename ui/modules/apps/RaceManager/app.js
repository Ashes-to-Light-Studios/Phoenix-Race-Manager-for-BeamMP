angular.module('beamng.apps')

/**
 * PhoenixRM UI app (circuit edition).
 *
 * Receives session state via the native guihooks bridge ('RaceManagerUpdate',
 * 'RaceManagerCountdown', 'RaceManagerRoute') and renders host session
 * controls (Qualifying -> Generate Grid -> Race -> Countdown), race settings
 * (total laps, checkpoint gate width) and a driver table that switches
 * between a Qualifying view (Best Lap + provisional grid) and a Race view
 * (grid, current lap, best lap, laps led). The data originates on the BeamMP
 * server (server/RaceManager/main.lua) and is relayed by the client bridge
 * extension lua/ge/extensions/raceManager.lua. Reactive updates use
 * $scope.$evalAsync (guihooks events arrive outside Angular's digest cycle).
 */
.directive('raceManager', [function () {
  return {
    templateUrl: '/ui/modules/apps/RaceManager/app.html',
    replace: true,
    restrict: 'EA',
    scope: true,
    controller: ['$scope', '$element', '$interval', function ($scope, $element, $interval) {

      // ------------------------------------------------------------------
      // State
      // ------------------------------------------------------------------
      $scope.phase = 'waiting';   // waiting | grid | countdown | qualifying | racing | finished
      // The flag the field is racing under. NOT a phase: it rides alongside one,
      // because a caution does not change what the session is doing.
      $scope.flag = 'green';      // green | yellow, the SESSION's flag
      // The flag THIS driver is shown: green, yellow or white on their last lap.
      // Resolved by the client, which is the only half that knows their lap.
      $scope.driverFlag = 'green';
      // THE ENTRY DECISION: this player has taken themselves out of the field.
      // Durable, server-owned, and answered only by `youSpectating`. Distinct
      // from carTaken below, which is about the camera.
      $scope.spectating = false;
      // 'race' | 'quali' - which session the phases above belong to. Qualifying
      // runs the same lifecycle a race does, so this is what tells them apart.
      $scope.sessionKind = 'race';
      $scope.sessionLaps = 0;     // lap target of the current session (0 = none)
      $scope.raceTime = 0;
      $scope.totalLaps = 5;
      $scope.countdown = null;    // null = hidden, 3..1 = number, 0 = GO!
      $scope.drivers = [];
      // NO CAR, NO GRID. `drivers` is the board: who is in. Rows the server
      // marks `unlisted` (left off for want of a car and never joined) are on no
      // table, board or overlay; admins see them under Not in the field.
      // `everyDriver` is every row, for the Display Names list.
      $scope.notInField = [];
      $scope.everyDriver = [];
      // This driver: the grid formed without them and they have a car now
      // (the Join banner), and no car spawned (the Race Entry row). Off our
      // own row, through the extension, like myStatus.
      $scope.myJoinable = false;
      $scope.myNoCar = false;

      // Settings inputs, on an OBJECT: they sit inside ng-if child scopes, where
      // a bare primitive ng-model would shadow the controller's value.
      $scope.settingsUi = {
        laps: 5,
        resets: -1,            // -1 unlimited, 0 none, N per driver per session
        width: 20,             // checkpoint rectangle: lateral span
        height: 8,             // meters the gate rises ABOVE where it was placed
        depth: 2,              // meters it drops BELOW; the two are independent
        qualiLaps: 0,          // qualifying lap allowance (0 = unlimited)
        qualiMins: 0,          // qualifying time limit in minutes (0 = none)
        raceMins: 0,           // race time limit in minutes (0 = run to laps)
        heats: 0,              // heats the night is split into (0 = no program)
        transfer: 0,           // drivers transferring out of each heat
        heatLaps: 0,           // laps a heat runs (0 = the race distance)
        finishAfter: 1,        // cars home before the finish countdown starts
        finishSecs: 60,        // the finish countdown, seconds (0 = off)
        // Checkpoint skips: warnings before a penalty, the penalty's seconds,
        // the lift's length and the window to serve it in.
        cpSkipWarnings: 1,
        cpSkipPenaltySec: 5,
        cpSkipLiftSec: 3,
        cpSkipLiftWindow: 30,
        cpSkipPitLaps: 3,       // laps to serve penalty seconds in, when required
        // Black flags: the stop's seconds on top of the usual one, and the laps.
        bfSeconds: 10,
        bfLaps: 3,
        // Mandatory pit stops: how many, and the seconds per missing stop.
        pitStopsRequired: 0,
        pitStopSecs: 30,
        // Assigned stalls: the seconds a stop in another driver's adds.
        pitWrongSecs: 5,
        // Pit services: the repair, a tire, fuel once any goes in, a whole tank.
        pitRepairSecs: 5,
        pitTireSecs: 1.5,
        pitTireSetSecs: 6,
        pitFuelSecs: 2,
        pitFuelTankSecs: 15,
        // The most fuel a stop fills a car to, liters; 0 fills every tank.
        pitFuelLimit: 0,
        // Tire wear: how fast (100 normal) and a worn tire's grip (%).
        tireWearRate: 100,
        tireWearGrip: 85,
        // Tire warm-up: how fast (100 normal) and a cold tire's grip (%).
        tireWarmupRate: 100,
        tireColdGrip: 90,
        // An overheated tire's grip (%).
        tireHotGrip: 85,
        // A second joker run: the seconds it costs under 'time'.
        jokerExtraSecs: 30,
        // A jump start: the seconds it costs under 'time'.
        jumpSecs: 5,
        // The reset penalty: its seconds, the laps to serve them in, and the
        // seconds before a caution call whose resets go to the tail.
        resetPenSecs: 5,
        resetPenLaps: 1,
        resetTailBefore: 10,
        // The caution speed, in this admin's units.
        cautionSpeed: 50,
        // The safety car's catch distance, metres.
        cautionCatchGap: 20,
        // The pit lane speed, the same way, and the stall radius in metres.
        pitSpeed: 40,
        pitLaneRadius: 15,
        // No finish under caution: caution laps in the last N do not count.
        cautionLastLaps: 0,
        // Green-white-checkered: restarts allowed (0 off).
        gwcAttempts: 0
      };

      // ----------------------------------------------------------------
      // League regulations (Modules 1, 2 & 4)
      // ----------------------------------------------------------------
      // Vehicle resets: -1 unlimited, 0 none, N per driver per session.
      // Timed races: the server's limit, the live countdown, and the two
      // post-expiry states. See raceEndState below for what the header says.
      $scope.raceMode = 'laps';   // 'laps' | 'timed' | 'endurance'
      $scope.raceTimeLimit = 0;   // seconds, 0 = the race runs to a lap count
      $scope.raceLeft = null;     // seconds remaining, null when not a timed race
      $scope.raceClock = null;    // race time from the green, held under red
      $scope.clockStopped = false; // a red flag is holding the race clock
      $scope.raceExpired = false; // clock out, waiting on the leader's crossing
      $scope.lastLapNum = null;   // the lap everyone still running finishes on
      $scope.flagOut = false;     // a car has taken the checkered flag
      $scope.closeLeft = null;    // seconds until the finish countdown closes the race
      $scope.finishAfter = 1;     // cars home that start the finish countdown
      $scope.finishTimer = 60;    // its length in seconds, 0 = wait for every car
      $scope.maxResets = -1;      // authoritative value mirrored from the server
      $scope.resetsUsed = 0;      // what THIS client has spent
      // CHECKPOINT SKIPS (track cuts), mirrored from the server: off, or so many
      // warnings and then 'time' | 'lift' | 'liftAndTime'. myCpSkip is this
      // driver's own warnings, penalty and lift, null while clean.
      $scope.cpSkipEnabled = false;
      $scope.cpSkipWarnings = 1;
      $scope.cpSkipType = 'time';
      $scope.cpSkipPenaltySec = 5;
      $scope.cpSkipLiftSec = 3;
      $scope.cpSkipLiftWindow = 30;
      // Serving penalty seconds in a pit stall: as set, in force, and the
      // loaded layout's stalls (Required needs some).
      $scope.cpSkipPitServe = 'off';
      $scope.cpSkipPitMode = 'off';
      $scope.cpSkipPitLaps = 3;
      $scope.cpSkipPitStalls = 0;
      $scope.myCpSkip = null;
      // An unserved lift becomes 'time' or 'black'; liftBlack is whether black
      // is in force (it needs stalls).
      $scope.cpSkipLiftUnserved = 'time';
      $scope.cpSkipLiftBlack = false;
      // BLACK FLAGS: the rule (the stop's seconds, the laps, stalls loaded), this
      // driver's own flag (null while clear), and race control's strip.
      $scope.bf = { seconds: 10, laps: 3, stalls: 0 };
      $scope.myBlack = null;
      $scope.stewardUi = { pid: null, seconds: null, penalty: null, place: null, reason: '', confirm: false, menu: false };
      // What a legal reset does: repair in place, or respawn at the last
      // checkpoint the driver crossed. Mirrored from the server.
      $scope.resetMode = 'inplace';
      // A reset refuels (BeamNG's own), or keeps the fuel the car had.
      $scope.resetRefuel = true;
      // `paceLap` is the rule armed before the grid; `pacing` the formation lap
      // actually running.
      $scope.paceLap = false;
      $scope.pacing = false;
      // The caution. Separate from `flag === 'yellow'` on purpose: an advisory
      // yellow is a local hazard, a caution is a neutralised race with the
      // running order frozen, and the board has to say which it is showing.
      $scope.caution = false;
      $scope.cautionLaps = 0;
      // Called and not yet official: the field is racing back to the line and
      // the board is still live. A different thing to say from POSITIONS FROZEN.
      $scope.cautionPending = false;
      // A restart is called and the green falls on the leader's run to the line.
      $scope.restartPending = false;
      // The free pass: the rule, and the driver who took it this caution.
      $scope.luckyDog = false;
      $scope.lapsBack = false;
      // Blue flags: the admin's switch, on as shipped.
      $scope.blueFlags = true;
      // THE CAUTION SPEED as set, this driver's units ('mph'/'kmh', null
      // unknown), the speed in them, and SLOW DOWN ({ speed, limit }) while over.
      $scope.cautionSpeed = { v: 50, unit: 'mph', warn: true, limiter: false, leader: false, only: false, gap: 20 };
      $scope.myUnits = null;
      $scope.mySpeedText = '50 MPH (80 KM/H)';
      $scope.mySlow = null;
      // THE PIT LANE SPEED as set, the speed in this driver's units, the
      // layout's pit lane ('gates', 'stalls' or null), and the limiter holding
      // our car ({ kind, limit, ok }) or null.
      $scope.pitSpeed = { v: 40, unit: 'mph', limiter: false, radius: 15 };
      $scope.myPitSpeedText = '40 MPH (64 KM/H)';
      $scope.pitLaneMode = null;
      $scope.myLimiter = null;
      $scope.myRacingBack = false;
      // Behind the safety car, locked and not caught up yet.
      $scope.myCatchUp = false;
      // Leader only on the pace lap, and this car is not the leader.
      $scope.myPaceFree = false;
      // The band naming the cars to let by, up until they are: null or a
      // notice-shaped object, replaced only when the names change.
      $scope.letByBand = null;
      $scope.cautionLucky = null;
      // How a caution freezes the order: 'line' (race back to it) or 'call'
      // (where the field is when it is called).
      $scope.cautionMode = 'line';
      // Passes made under caution this race, for race control:
      // [{ passer, passed, lap, restored }].
      $scope.cautionPasses = [];
      // The ones still owed, listed; the given back ones only counted unless
      // opened, or a long caution pushes the board off the panel.
      $scope.ucOwed = [];
      $scope.ucBackCount = 0;
      $scope.ucUi = { showBack: false };
      $scope.heatLaps = 0;
      // No finish under caution (0 off), and laps added to the race under way.
      $scope.cautionLastLaps = 0;
      $scope.extraLaps = 0;
      // Green-white-checkered: restarts allowed (0 off), and taken this race.
      $scope.gwcAttempts = 0;
      $scope.gwcTried = 0;
      $scope.heatDraw = 'quali';
      // Module 6: the heat program.
      $scope.heatCount = 0;
      $scope.heatTransfer = 0;
      $scope.heatCurrent = 0;
      $scope.heatsDrawn = false;
      // Rallycross joker lap.
      $scope.jokerEnabled = false;
      $scope.jokerGates = 0;      // joker gates the LOADED TRACK has (server's count)
      $scope.jokerExtra = { mode: 'time', seconds: 30 };   // what a second run costs
      $scope.jokerLap1 = false;   // the joker open on racing lap 1 too
      // The start: free (no freeze through the countdown) and what a jump costs.
      $scope.freeStart = false;
      $scope.jumpStart = { mode: 'time', seconds: 5 };
      // The reset penalty, as the server has it. `mode` is the serving in force
      // (Required falls back to Optional without stalls).
      $scope.resetRule = { enabled: false, seconds: 5, serve: 'required', mode: 'off',
                           laps: 1, tail: true, before: 10 };
      $scope.jokerRoute = [];     // joker gates placed/loaded on this client
      // The pit lane, as this client has it. Declared rather than left to the
      // first route state: the editor tabs read .length before a track has
      // loaded.
      $scope.pitRoute = [];
      $scope.pitEntry = [];
      $scope.pitExit  = [];
      $scope.jokerNext = 1;
      $scope.jokerTaken = false;
      $scope.jokerLap = null;
      // The checkpoint editor's targets, a WHITELIST: a tab missing here falls
      // back to the main route and silently appends to the lap. Adding a tab is
      // TWO edits (ui_bindings_test checks they agree). The last three are the
      // arena's: place mode is shared by both editors.
      var EDITOR_TARGETS = { main: true, joker: true, pit: true, start: true,
                             pitEntry: true, pitExit: true,
                             branch: true, marker: true, prop: true,
                             derbyMarker: true, derbyStart: true,
                             derbyCenter: true };
      function editorTargetOf(value) {
        return EDITOR_TARGETS[value] ? value : 'main';
      }
      $scope.editorTarget = 'main';
      $scope.nudgeOn = false;
      $scope.nudgeSel = null;
      // Branch gates: another way through an existing checkpoint, so no lane
      // arithmetic is needed anywhere.
      $scope.branches = [];        // [{ slot, x, y, z, ... }]
      // Direction markers: signage for long point-to-point stages. Non-functional
      // by design -- nothing arms them, nothing scores them.
      $scope.markers = [];         // [{ x, y, z, hx, hy, kind, ... }]
      $scope.markerKind = 'right'; // the symbol the next placed marker gets
      $scope.markerKinds = [];     // symbol keys, in the order the panel offers them
      $scope.markerLabels = {};    // key -> human label, both from the extension
      // Props: static scenery saved with the layout; the kinds come from the extension.
      $scope.props = [];           // [{ x, y, z, hx, hy, kind, solid }]
      $scope.propKind = 'cone';    // what the next placed prop is
      $scope.propKinds = [];
      $scope.propLabels = {};
      $scope.branchSlot = 1;       // checkpoint the next placed branch gate belongs to
      $scope.gridOffLine = false;  // grid is away from the line, so an out lap is owed
      $scope.firstCheckpoint = 1;  // the gate an out lap arms first
      $scope.pitFirstCheckpoint = 1;  // ...and one from the pit stalls
      $scope.pitStartSplit = null;    // [i, i+1]: that gate runs between two stalls
      // The layout's sectors: [{ from, to }], each a checkpoint number or 0 for
      // the start/finish line. Empty: every checkpoint is a sector of its own.
      $scope.sectors = [];
      $scope.maxSectors = 20;      // the client's cap, pushed with the route
      $scope.hasBranches = false;  // mirrored from the server: any branch gates on this track?
      // Bound with ng-model from inside ng-if blocks, so every one of these has to
      // hang off an object: a bare primitive is shadowed on the child scope
      // Angular creates, leaving the control editing a copy nobody reads.
      $scope.laneUi = { menu: null };
      $scope.laneRange = { from: 1, to: 1 };   // the slot range Turn Around acts on
      $scope.gridGen = { count: 12, spacing: 8, stagger: 6, width: 2, from: 0 };
      $scope.gridGenerated = false;   // is there a generated grid the sliders may move?
      // Garage list (approved vehicles/setups).
      $scope.garage = [];             // [{ model, label, class, pc }]
      // The subset a driver can spawn: entries carrying a saved config path.
      $scope.garageSpawnable = [];
      // The class boxes, beside the list (`garage` is replaced on every
      // broadcast) and BEHIND A DOT (they sit in an ng-repeat child scope).
      $scope.garageClassUi = { input: [] };
      // The rename editor, kept apart from `garage` for the same reason.
      $scope.garageNameUi = { index: null, name: '', was: '', def: '', custom: false };
      $scope.garageEnforce = false;
      // 'model' locks the model alone, 'parts' the parts too, 'strict' the
      // tuning on top. The server owns it.
      $scope.garageMode = 'parts';
      // Saved garage sets: a series in a file. Names only; the cars come back
      // when one is loaded. `name` is the box to save under, `selected` is the
      // set the Load/Delete buttons act on.
      $scope.garageSets = [];
      $scope.garageSetUi = { name: '', selected: '' };
      // Saved rulesets: every rule in Race, Quali and Grid under a name. Names
      // from the server; `active` is the set the live rules equal. `defaults`
      // picks the server's own defaults instead of a set.
      $scope.rulesets = { sets: [], active: null, atDefaults: false };
      $scope.rulesetUi = { name: '', selected: '', defaults: false };
      // Behind a dot: the panel sits inside an ng-if (ui_bindings_test).
      $scope.garagePickUi = { open: false };
      $scope.resultsPath = '';   // the server's results folder, admins only
      // A mirror of the server's entry count until the first broadcast.
      $scope.entrants = 0;
      // Starting grid.
      $scope.gridMode = 'quali';      // quali | reverse | random | custom
      $scope.startSlots = 0;          // start positions the loaded track has
      $scope.startPositions = [];     // placed on this client
      $scope.gridPicked = [];         // slot numbers picked to move together
      $scope.gridSlot = null;         // the slot this client was given
      $scope.gridFrozen = false;      // held on the grid for the countdown
      // Custom grid entry boxes, keyed by driver id. Bound through an object
      // for the same ng-if child-scope reason every other input here is.
      $scope.gridUi = { slot: {} };
      // Qualifying rules.
      $scope.ghostQuali = false;
      $scope.ghostQualiInvisible = false;
      // BeamNG's drafting, the server's switch: on until it says otherwise.
      $scope.drafting = true;
      // Hit scoring (server hits.lua): the rules in force, null until an admin's
      // push carries them, what is typed, and whether the race board has a score.
      $scope.hitRules = null;
      $scope.hitUi = { v: {} };
      $scope.hitsOn = false;
      $scope.qualiFromPits = false;
      $scope.raceFromPits = false;
      // Which car starts in which stall: 'grid' (stall 1 is pole) or
      // 'assigned' (each car in the stall the Teams panel gives it).
      $scope.qualiPitOrder = 'grid';
      $scope.racePitOrder = 'grid';
      // Mandatory pit stops as the server has them; `active` is the number in
      // force (0 with no stalls, or outside a race). `wrongStall`: seconds a
      // stop in another driver's assigned stall adds. `repair`, `tires`,
      // `fuel`, `fuelTank`: the pit services' seconds; `tireSet` a whole set's.
      // fuelLimit: the most fuel a stop fills a car to, liters (0: full).
      // allowFuel/allowTires/allowRepair: what drivers may pit for.
      // tireChange: 'set', 'pair' or 'single', the finest change allowed.
      $scope.pitStopRule = { required: 0, missed: 'dsq', seconds: 30, active: 0, wrongStall: 5,
        repair: 5, tires: 1.5, tireSet: 6, fuel: 2, fuelTank: 15, fuelLimit: 0,
        allowFuel: true, allowTires: true, allowRepair: true, tireChange: 'single', lockPlan: false };
      // What this driver's next stop does (the client Lua owns it). tireSet:
      // which tires, with tire wear on. fuelTo: how full the fuel leaves the
      // car, in percent.
      $scope.pitPlan = { fuel: true, repair: true, tires: true, tireSet: 'all', fuelTo: 100 };
      // Tires and brake cooling, the server's rules: on every driver's own car.
      // optOut: drivers may switch all of it off for their own car between
      // events. flat: a tire worn to 0% goes flat. resetFresh: a reset in a
      // session fits fresh tires.
      $scope.tireWear = { on: false, rate: 100, grip: 85, flat: false, warmup: false, warmRate: 100, coldGrip: 90,
                          resetFresh: false, brakeHeat: false, heatWear: false, overheat: false, hotGrip: 85,
                          brakeCooling: false, optOut: false };
      // Our car's tires, from the client Lua (RaceManagerTires): wear 0 fresh
      // to 1 worn out, temp in C (inner, center, outer, core, effective),
      // front left first. window: the C they are judged by. canOff: this
      // driver's own switch is live (allowed, and no event running).
      $scope.tires = { on: false, wear: false, warm: false, wheels: [], canOff: false, window: null,
                       logging: false, logFile: '' };
      // Put display names on BeamMP's nametags as well as on the board.
      // Server-owned so every client agrees; each client applies it locally,
      // because a nametag is drawn from that machine's own player list.
      $scope.nametags = false;
      $scope.qualiLapLimit = 0;
      $scope.qualiTimeLimit = 0;
      $scope.qualiLeft = null;        // seconds remaining, null = no limit
      $scope.finalLap  = false;       // quali clock expired: this lap is the last
      // Does the session open with an untimed out lap (a header badge)? Whether
      // THIS driver is on theirs comes from the lap clock feed, which is instant.
      $scope.qualiOutLap = false;
      // FORCED SPECTATOR (car removed, freecam). Never an entry decision: sharing
      // one variable once made Rejoin look broken.
      $scope.carTaken = false;
      $scope.spectatorReason = null;
      // Transient banners: regulation notices and vehicle rejections.
      // { kind, msg, sub, rank, flash, ms } or null. Set only by noticeAdvance;
      // everything else goes through noticePush and waits its turn.
      $scope.notice = null;
      $scope.vehicleError = null;     // { message, detail }

      // Live position telemetry for THIS client (pushed by the client Lua at
      // the same ~3 Hz it reports to the server): distance to the next gate.
      $scope.progress = null;         // { lap, cp, dist }

      // ----------------------------------------------------------------
      // Own lap clock: live readout + post-lap hold
      // ----------------------------------------------------------------
      // How long a completed lap time stays on screen.
      var LAP_HOLD_MS = 3000;
      // The readout ticks between the bridge's 250 ms pushes, interpolated from
      // the last push, so it cannot drift.
      var LAP_TICK_MS = 100;
      // A new lap time REPLACES a held one at once; queueing would fall behind
      // on a short circuit.
      $scope.lapLive = null;   // { elapsed, at, lap }: last push + when it landed
      $scope.lapHold = null;   // { lapTime, lap, delta, until }: completed time on hold
      var lapTicker = null;

      function startLapTicker() {
        if (lapTicker) { return; }
        lapTicker = $interval(function () {
          // Expire the hold. Nothing else to do: the live readout is computed
          // on demand from lapLive, and this tick is what re-renders it.
          if ($scope.lapHold && Date.now() >= $scope.lapHold.until) {
            $scope.lapHold = null;
          }
          if ($scope.sectorHold && Date.now() >= $scope.sectorHold.until) {
            $scope.sectorHold = null;
          }
          // The sector hold keeps the ticker alive too, or a sector time shown
          // between laps would sit on screen until something else happened to
          // start it again.
          if (!$scope.lapLive && !$scope.lapHold && !$scope.sectorHold) {
            stopLapTicker();
          }
        }, LAP_TICK_MS);
      }
      // THE PIT CLOCK RUNS HERE. pitLeft only arrives with the route state,
      // which is pushed as the stop starts and ends and not between, so the bar
      // sat on 5.0s for the whole stop. Each push re-anchors the end time.
      var pitTicker = null;
      $scope.pitEndsAt = 0;
      $scope.pitClock = function () {
        return Math.max(0, ($scope.pitEndsAt - Date.now()) / 1000);
      };
      function pitTickerOn(on) {
        if (on && !pitTicker) { pitTicker = $interval(function () {}, 100); }
        if (!on && pitTicker) { $interval.cancel(pitTicker); pitTicker = null; }
      }

      function stopLapTicker() {
        if (lapTicker) { $interval.cancel(lapTicker); lapTicker = null; }
      }

      // Seconds on this lap right now: the bridge's last reading plus however
      // long ago it arrived.
      $scope.lapElapsed = function () {
        if (!$scope.lapLive) { return null; }
        return $scope.lapLive.elapsed + (Date.now() - $scope.lapLive.at) / 1000;
      };
      $scope.lapHolding = function () { return !!$scope.lapHold; };
      // IS THERE A LIVE TIMING RUN TO DRAW? The run owns a whole line, so an
      // empty one is a blank row across the bar -- which is what the panel
      // looked like between sessions before this asked the question.
      $scope.showTiming = function () {
        return $scope.phase === 'racing' || $scope.phase === 'finished'
          || $scope.phase === 'qualifying' || $scope.showLapTime();
      };
      // Shown with a clock running or a time held. A held sector counts, or a
      // sector could only appear beside a lap time.
      $scope.showLapTime = function () {
        return !!$scope.lapLive || !!$scope.lapHold || !!$scope.sectorHold;
      };
      // On the out lap now? From the lap clock feed, which is instant (the driver
      // row is a broadcast behind).
      $scope.onOutLap = function () {
        return !!($scope.lapLive && $scope.lapLive.outLap);
      };
      // ...and the moment it ENDS, held on screen for a few seconds in place of
      // the lap time a scored lap would leave there.
      $scope.outLapDone = function () {
        return !!($scope.lapHold && $scope.lapHold.outLap);
      };

      // Live lap clock from the bridge (250 ms), interpolated between pushes.
      $scope.$on('RaceManagerLapTime', function (event, data) {
        $scope.$evalAsync(function () {
          if (!data || !data.running) {
            $scope.lapLive = null;
            if (!$scope.lapHold) { stopLapTicker(); }
            return;
          }
          $scope.lapLive = {
            elapsed: data.elapsed || 0,
            at: Date.now(),
            lap: data.lap || null,
            outLap: !!data.outLap
          };
          startLapTicker();
        });
      });

      // A lap completed: hold its time. An out lap arrives with NO time: a number
      // shown for it is one a driver will try to beat.
      $scope.$on('RaceManagerLapDone', function (event, data) {
        if (!data) { return; }
        if (!data.outLap && typeof data.lapTime !== 'number') { return; }
        $scope.$evalAsync(function () {
          $scope.lapHold = {
            lapTime: data.outLap ? null : data.lapTime,
            outLap: !!data.outLap,
            // A checkpoint was skipped on it: shown, and marked as counting for nothing.
            cut: !!data.cut,
            lap: data.lap || null,
            delta: (typeof data.delta === 'number') ? data.delta : null,
            until: Date.now() + LAP_HOLD_MS
          };
          startLapTicker();
          // Practice keeps its laps on screen (there is no board), session-local
          // and never sent. practiceComplete too: the target lap ends the run.
          if (($scope.practice || $scope.practiceComplete) && !data.outLap
              && typeof data.lapTime === 'number') {
            if ($scope.practiceBest === null || data.lapTime < $scope.practiceBest) {
              $scope.practiceBest = data.lapTime;
            }
            $scope.practiceLaps.unshift({
              lap: data.lap || ($scope.practiceLaps.length + 1),
              time: data.lapTime,
              delta: (typeof data.delta === 'number') ? data.delta : null
            });
            // Bounded, because this is a DRIVER's screen and every row is
            // watched. Ten laps is more than anybody reads at a glance and keeps
            // the panel off the low-end budget the rest of the client respects.
            if ($scope.practiceLaps.length > 10) { $scope.practiceLaps.pop(); }
          }
        });
      });

      // Sector times, held briefly, against this driver's BEST for the sector
      // (last lap swings on one corner). Local: no server round trip.
      var SECTOR_HOLD_MS = 4000;
      $scope.sectorHold = null;
      $scope.sectorHolding = function () { return !!$scope.sectorHold; };
      $scope.$on('RaceManagerSector', function (event, data) {
        if (!data || typeof data.time !== 'number') { return; }
        $scope.$evalAsync(function () {
          $scope.sectorHold = {
            sector: data.sector, count: data.count, time: data.time,
            // null on the first visit to a sector: nothing to compare against,
            // and a 0.000 would read as "dead level" rather than "no data".
            delta: (typeof data.delta === 'number') ? data.delta : null,
            best: data.best === true,
            until: Date.now() + SECTOR_HOLD_MS
          };
          startLapTicker();
        });
      });

      // Admin authentication. Every editor/admin control stays hidden until the
      // server confirms a login (RaceManagerAuth). authUi holds the two inputs.
      $scope.isAdmin = false;
      $scope.authUi = { password: '', newPassword: '', newModPassword: '', modOffConfirm: false, accountName: '' };
      // config.json's moderator names, on a full admin's own updates only.
      $scope.modAccounts = [];
      $scope.adminAccounts = [];
      $scope.authError = false;   // true after a rejected login attempt
      $scope.authWait = null;     // too many of them: how long the server refuses more
      // Is the admin password still the shipped one ({ on }): full admins only.
      $scope.defaultPassword = null;
      // WHICH TIER this login is worth: 'admin' or 'moderator'. isAdmin still
      // means "may run the night" and still gates every control it gated
      // before, because that is what both tiers are for.
      $scope.adminRole = null;
      // What a moderator may not do: change a password, clear results, delete a
      // layout. A null role (offline, or an older server) is the WIDER tier.
      $scope.isFullAdmin = function () {
        return $scope.isAdmin && $scope.adminRole !== 'moderator';
      };
      // For the panel's own explanation of why a control is missing.
      $scope.isModerator = function () {
        return $scope.isAdmin && $scope.adminRole === 'moderator';
      };
      // Non-admins always see live timing; the login prompt sits over it, and the
      // header Login button brings it back.
      $scope.adminPresent = false;   // does the server currently have any admin?
      // Closed until asked for (the lock buttons in the driver bar and header).
      $scope.showLogin = false;      // is the login prompt visible?
      $scope.loginPinned = false;    // user explicitly asked to see login
      $scope.pwMsg = null;           // transient confirmation after a password change

      // ----------------------------------------------------------------
      // Admin panel tabs
      // ----------------------------------------------------------------
      // One panel at a time (.rm-root is overflow:hidden), in ONE tab row; `mode`
      // is derived from the tab. A WHITELIST: an unknown tab falls back to Race,
      // so a new tab is TWO edits, the button and this. Qualifying and Grid are
      // groups in Race now; a remembered 'quali' or 'grid' opens Race.
      var TABS = { race: true, track: true, garage: true,
                   cup: true, teams: true, derby: true, drag: true, admin: true };
      var DEFAULT_TAB = 'race';

      // The mode a tab puts the panel in. Derby and drag swap the board (`drivers`
      // still holds the last race); everything else is a race.
      var TAB_MODE = { derby: 'derby', drag: 'drag' };

      function tabOf(value) { return TABS[value] ? value : DEFAULT_TAB; }
      function modeForTab(tab) { return TAB_MODE[tab] || 'race'; }

      // Persisted so an admin returns to the panel they were working in. One
      // key now, not one per mode: there is one row to remember a place in.
      $scope.adminTab = tabOf(loadPref('adminTab', DEFAULT_TAB));
      $scope.mode = modeForTab($scope.adminTab);
      $scope.isMode = function (mode) { return $scope.mode === mode; };
      $scope.isAdminTab = function (tab) { return $scope.adminTab === tab; };

      // ------------------------------------------------------------------
      // The menu bar
      // ------------------------------------------------------------------
      // menu.open: null, 'tab' (adminTab), or a shared panel ('practice',
      // 'records', 'laps', 'feed', 'cup', 'garage', 'maps'); menu.group is the open dropdown. Not
      // remembered: the board is what to come back to.
      $scope.menu = { open: null, group: null };
      var TAB_TITLES = { race: 'Race rules',
                         track: 'Track', garage: 'Garage List', cup: 'Cup', teams: 'Teams and numbers',
                         derby: 'Demo Derby', drag: 'Drag racing', admin: 'Admin' };
      var PANEL_TITLES = { practice: 'Practice', records: 'Lap records', laps: 'Laps',
                           feed: 'Broadcast feed',
                           cup: 'Cup standings', garage: 'Garage', maps: 'Map vote' };
      // STILL THERE TO SHOW. A panel can go away while open: a vote starts, the
      // cup is switched off, the admin logs out. Without this the board stays
      // hidden behind an empty panel.
      function menuAvailable(name) {
        switch (name) {
          case 'tab':      return $scope.isAdmin;
          case 'practice': return $scope.canPractice() || !!$scope.practice || !!$scope.practiceComplete;
          case 'records':  return true;
          case 'laps':     return true;
          case 'feed':     return true;
          case 'cup':      return !$scope.isAdmin && !!$scope.cup.enabled;
          case 'garage':   return !$scope.isAdmin && $scope.garageSpawnable.length > 0;
          case 'maps':     return !$scope.isAdmin && !!$scope.maps.voting && !$scope.maps.vote;
        }
        return false;
      }
      $scope.menuShowing = function () {
        var m = $scope.menu.open;
        return !!m && menuAvailable(m) && !$scope.minimalMode() && !$scope.broadcastMode();
      };
      $scope.menuIsTab = function (tab) {
        return $scope.menu.open === 'tab' && $scope.adminTab === tab;
      };
      $scope.menuTitle = function () {
        return $scope.menu.open === 'tab' ? (TAB_TITLES[$scope.adminTab] || '')
          : (PANEL_TITLES[$scope.menu.open] || '');
      };
      $scope.menuToggleGroup = function (g) {
        $scope.menu.group = $scope.menu.group === g ? null : g;
      };
      // An admin tab. Pressing the open one again closes it.
      $scope.menuTab = function (tab) {
        $scope.menu.group = null;
        if ($scope.menuIsTab(tab)) { $scope.menuClose(); return; }
        var was = $scope.adminTab;
        $scope.menu.open = 'tab';
        $scope.selectAdminTab(tab);
        // Reopening the same tab is not a tab change, but its panel is new: the
        // preview canvas, the editor flag and the pulls all need doing again.
        if ($scope.adminTab === was) { afterTabChange(); }
      };
      $scope.menuPanel = function (name) {
        $scope.menu.group = null;
        if ($scope.menu.open === name) { $scope.menuClose(); return; }
        $scope.menu.open = name;
        // Each of these was a collapsed section that asked for its data as it
        // opened. They open with the panel now, and still ask.
        if (name === 'records') {
          $scope.recordsUi.open = true;
          $scope.recordsUi.menu = false;
          $scope.recordsRequest($scope.records.layout);
        } else if (name === 'laps') {
          lapsOpen();
        } else if (name === 'garage') {
          $scope.garagePickUi.open = true;
        } else if (name === 'maps') {
          $scope.mapsUi.driverOpen = true;
          $scope.mapsRefresh();
        } else if (name === 'feed') {
          bngApi.engineLua('raceManager.feedStatus()');
        }
        pushEditorOpen();
      };
      $scope.menuClose = function () {
        $scope.menu.open = null;
        $scope.menu.group = null;
        $scope.recordsUi.open = false;
        lapsStop();
        pushEditorOpen();
      };
      // A session going live puts the board back, unless an admin pinned the
      // panel with Keep open (autoSlim off). A driver's HUD takes over anyway,
      // so theirs always closes.
      function menuSessionEdge() {
        if (!$scope.menu.open || !$scope.sessionLive()) { return; }
        if ($scope.isAdmin && !$scope.autoSlim) { return; }
        $scope.menuClose();
      }

      // ------------------------------------------------------------------
      // The Layouts menu
      // ------------------------------------------------------------------
      // Every saved track, strip and arena on this map, by kind. A dropdown, not
      // a panel: the board stays up and no editor opens, so loading never swaps
      // in the authoring visuals. A row loads for everyone.
      $scope.layoutKinds = [
        { key: 'race',  label: 'Race' },
        { key: 'p2p',   label: 'P2P' },
        { key: 'arena', label: 'Arenas' },
        { key: 'drag',  label: 'Drag Strip' }
      ];
      // Rebuilt when a list arrives, never per digest: ng-repeat over fresh rows
      // every digest never settles.
      $scope.layoutMenu = { race: [], p2p: [], arena: [], drag: [] };
      // What the server is on, for the LOADED tag. '' is nothing.
      $scope.loadedLayout = '';
      $scope.loadedArena  = '';
      var KIND_MODE = { race: 'race', p2p: 'race', drag: 'drag', arena: 'derby' };

      function plural(n, word) { return n + ' ' + word + (n === 1 ? '' : 's'); }
      function trackFacts(l, kind) {
        var gates = toArray(l.checkpoints).length;
        var grid  = toArray(l.startPositions).length;
        var out = kind === 'drag' ? [plural(grid, 'lane'), plural(gates, 'gate')]
                                  : [plural(gates, 'gate')];
        if (kind !== 'drag' && grid) { out.push(grid + ' grid'); }
        if (toArray(l.joker).length) { out.push('joker'); }
        if (toArray(l.pits).length) { out.push('pits'); }
        return out.join(', ');
      }
      function arenaFacts(a) {
        var out = [a.boundaryMode === 'rect' ? 'rectangle'
                                             : plural(toArray(a.boundary).length, 'marker')];
        var slots = toArray(a.startPositions).length;
        if (slots) { out.push(plural(slots, 'slot')); }
        return out.join(', ');
      }
      function rebuildLayoutMenu() {
        var m = { race: [], p2p: [], arena: [], drag: [] };
        $scope.layouts.forEach(function (l) {
          var kind = l.pointToPoint !== true ? 'race' : (l.drag === true ? 'drag' : 'p2p');
          m[kind].push({ kind: kind, name: l.name, facts: trackFacts(l, kind),
                         practice: l.practice === true });
        });
        $scope.derbyLayouts.forEach(function (a) {
          m.arena.push({ kind: 'arena', name: a.name, facts: arenaFacts(a) });
        });
        $scope.layoutMenu = m;
      }
      $scope.layoutCount = function () {
        return $scope.layouts.length + $scope.derbyLayouts.length;
      };
      $scope.isLoadedRow = function (r) {
        var on = r.kind === 'arena' ? $scope.loadedArena : $scope.loadedLayout;
        return !!on && on.toLowerCase() === r.name.toLowerCase();
      };
      // Why a row cannot load now, '' when it can. A live session of any kind
      // refuses them all: the panel would change mode under it.
      $scope.layoutsBlock = function (kind) {
        if ($scope.derbyActive()) { return 'Not during a derby'; }
        if ($scope.dragLive() && $scope.drag.phase !== 'complete') {
          return 'Not while a drag ladder runs';
        }
        if (kind === 'arena' ? $scope.sessionRunning() : !$scope.canSetRules()) {
          return 'Not during a session';
        }
        return '';
      };
      $scope.layoutsPick = function (r) {
        if ($scope.layoutsBlock(r.kind)) { return; }
        $scope.menu.group = null;
        if (r.kind === 'arena') {
          $scope.derbyUi.selected = r.name;
          $scope.derbyLoadLayout();
        } else {
          // Selected in the editor too, so Track > Overwrite targets it.
          $scope.layoutUi.selected = r.name;
          $scope.loadLayout();
          schedulePreview();
        }
        modeFollowsLoad(r.kind);
      };
      // The panel goes to the mode of what was loaded. An open admin panel closes
      // first: opening the Derby tab is what turns the derby editor on.
      function modeFollowsLoad(kind) {
        var mode = KIND_MODE[kind];
        if ($scope.mode === mode) { return; }
        if ($scope.menu.open === 'tab') { $scope.menuClose(); }
        $scope.selectAdminTab(mode === 'race' ? DEFAULT_TAB : mode);
      }

      // Running a race, or configuring one. These replace fourteen hand-written
      // phase tests that all missed qualifying. The markup asks what may be done;
      // Lua (edit.canConfigure) enforces it.
      $scope.sessionRunning = function () {
        return $scope.phase === 'grid' || $scope.phase === 'countdown'
            || $scope.phase === 'racing' || $scope.phase === 'qualifying';
      };
      // TWO GATES: canEdit is GEOMETRY (includes 'grid': nothing may move under a
      // parked car); canSetRules is the RULES, fine on a formed grid, as the
      // server's sessionUnderWay() has always agreed.
      $scope.canEdit = function () {
        return $scope.isAdmin && !$scope.sessionRunning();
      };
      $scope.canSetRules = function () {
        return $scope.isAdmin
          && $scope.phase !== 'countdown'
          && $scope.phase !== 'racing'
          && $scope.phase !== 'qualifying';
      };
      // Tell Lua whether an editor panel is on screen, so authoring furniture
      // stays in the editor. One per mode, never both.
      function pushEditorOpen() {
        // Only while its panel is open, and broadcast mode counts as closed (the
        // gates would stream over the race).
        var editing = $scope.isAdmin && !$scope.broadcastMode() && $scope.menu.open === 'tab';
        var race  = editing && $scope.adminTab === 'track';
        var derby = editing && $scope.adminTab === 'derby';
        bngApi.engineLua('raceManager.setEditorOpen(' + (!!race) + ')');
        bngApi.engineLua('raceManager.setDerbyEditorOpen(' + (!!derby) + ')');
      }
      // Panels that need a nudge as they re-enter the DOM: the track preview
      // canvas has to be drawn once it exists, and the derby module pulls its
      // state over its own channel.
      function afterTabChange() {
        pushEditorOpen();
        if ($scope.adminTab === 'track') { schedulePreview(); }
        if ($scope.mode === 'derby') {
          bngApi.engineLua('raceManager.derbyRequestState()');
        }
        // The ladder is pushed only when it changes, so a panel opened long
        // after the last pass would render an empty board until the next one.
        // Same pull, same reason as the derby's above.
        if ($scope.adminTab === 'drag') {
          bngApi.engineLua('raceManager.dragRequestState()');
        }
        // The cup is pushed on change only, so pull it on open. 'admin' too:
        // Display Names picks from the roster, which rides the cup broadcast;
        // and 'teams', whose driver list includes the roster's names.
        if ($scope.adminTab === 'cup' || $scope.adminTab === 'admin' || $scope.adminTab === 'teams') {
          bngApi.engineLua('raceManager.cupRequestState()');
        }
        if ($scope.adminTab === 'admin') {
          bngApi.engineLua('raceManager.mapRequest()');
        }
      }
      // The one entry point. Kept named selectAdminTab because every caller in
      // the template already says that, and because what it selects IS the tab
      // -- the mode is a consequence.
      $scope.selectAdminTab = function (tab) {
        tab = tabOf(tab);
        if ($scope.adminTab === tab) { return; }
        $scope.adminTab = tab;
        $scope.mode = modeForTab(tab);
        savePref('adminTab', tab);
        afterTabChange();
      };
      // selectMode survives as a thin alias: a mode is now reached by opening
      // the tab that puts the panel in it. Kept rather than deleted because the
      // derby module and the console helpers both reach for it by name.
      $scope.selectMode = function (mode) {
        $scope.selectAdminTab(mode === 'derby' ? 'derby' : DEFAULT_TAB);
      };

      // Checkpoint editor state
      $scope.routeWaypoints = [];
      $scope.nextWp = 1;
      $scope.visualize = true;
      $scope.editorMsg = null;
      // Per-checkpoint override editor: which gate (1-based) is selected, plus
      // its edit fields. Blank fields mean "use the global default".
      $scope.selectedCp = null;
      $scope.cpEdit = { width: '', height: '', depth: '', length: '' };

      // Track layout state (server-side persistent layouts, current map only)
      $scope.layouts = [];              // [{ name, map, width, checkpoints }]
      $scope.layoutMap = '';            // map the server filtered the list by
      // Dot rule (ng-if child scope). `confirm` is the pending destructive action
      // { text, ok, action }, or null.
      $scope.layoutUi = { name: '', selected: '', confirm: null };
      // A DOM dropdown, not a <select>: in BeamNG's CEF a native popup is an OS
      // window that never renders over the game.
      $scope.layoutDropdownOpen = false;
      // From outside the server: shared files and BeamNG's own races on this
      // map, listed by Lua each time the menu opens. Ids only: Lua opens
      // nothing it did not list.
      $scope.libraryUi = { open: false, tracks: [], selected: '', loaded: false, elsewhere: 0 };

      // ----------------------------------------------------------------
      // CUP / SERIES POINTS, mirrored from RM_CupUpdate. Read-only: the panel
      // renders the standings and sends edits; the server decides everything.
      // ----------------------------------------------------------------
      $scope.cup = {
        enabled: false,
        // A cup can EXIST while not scoring. Pausing clears `enabled` only, and
        // the panel used to be gated on that alone, which made a paused season
        // look exactly like no season at all.
        exists: false,
        name: '',
        round: 0,              // rounds scored so far; the next race is round + 1
        preset: '',            // key of the active preset, or 'custom'
        racePoints: [],        // position -> points; past the end scores nothing
        // Derbies score on a table of their own: a cup may be all races, all
        // derbies or a mixture, and lasting eight minutes in a banger is not
        // the same achievement as winning a ten-lap race.
        derbyPreset: '',
        derbyPoints: [],       // empty = derbies do not score
        // ...and drag gets a third. A ladder is a meeting rather than a race:
        // the winner made four passes and the driver knocked out first made
        // one, and what that is worth is a league's call.
        dragPreset: '',
        dragPoints: [],        // empty = drag racing does not score
        qualiPoints: [],       // empty = qualifying does not score
        // The preset and bonus lists come FROM the server rather than being
        // duplicated here, so adding a bonus or a preset later needs no change
        // in this file at all.
        presets: [],           // [{ key, label }]
        bonuses: [],           // [{ key, label, value }]
        fastestLapRequiresFinish: true,
        // What a DNF is worth: 'none' | 'classified' | 'held'.
        dnfScoring: 'none',
        pendingQuali: 0,       // drivers holding quali points for the next race
        // The saved drivers, and who is connected right now. A guest is paired
        // up by hand (a guest name is random per join); a logged-in player once
        // paired is recognized on join by their BeamMP account (`linked`).
        roster: [],            // [{ id, name, guest, provisional, boundPid, linked }]
        connected: [],         // [{ pid, guest, alias, entryId, isGuest, away }]
        standings: []          // [{ pos, name, rounds, racePts, ..., total }]
      };
      // Dot rule (ng-if). `points` and `quali` are edit buffers, re-seeded only
      // when not mid-edit (cupSeedEditors).
      $scope.cupUi = {
        name: '',
        // Name typed into "Save as". Initialized here so the object owns it
        // before any child scope can shadow it.
        saveName: '',
        preset: '',
        derbyPreset: '',
        dragPreset: '',
        points: [],
        derby: [],
        drag: [],
        quali: [],
        bonus: {},
        confirmReset: false,
        showScoring: false,
        showDrivers: false,
        // Which roster entry each connected driver is about to be assigned to,
        // keyed by pid. Bound through cupUi so the ng-if panel cannot shadow it.
        bindTo: {},
        // Which driver's adjustment panel is open, and what is being typed into
        // it. One at a time: an inline editor per standings row would put a
        // text box on every line of the table.
        adjustFor: null,       // entryId, or null
        adjustDelta: '',
        adjustReason: '',
        // Which standings table is on screen: three narrow ones fit a HUD.
        view: 'combined'       // combined | race | derby
      };
      // How many positions the editor offers. Long enough for any grid this mod
      // can hold and short enough to stay one screen; a position past the end of
      // the table scores nothing, which is what makes a shorter table legal.
      var CUP_EDIT_POSITIONS = 24;
      $scope.cupPositions = [];
      for (var cupPos = 1; cupPos <= CUP_EDIT_POSITIONS; cupPos++) {
        $scope.cupPositions.push(cupPos);
      }

      // True while a table the admin has typed differs from the server's, which
      // is what the Apply button keys off - and what stops a rebroadcast from
      // overwriting an edit in progress.
      function cupTableDiffers(buffer, authoritative) {
        for (var i = 0; i < CUP_EDIT_POSITIONS; i++) {
          var typed = Number(buffer[i] || 0);
          var live  = Number(authoritative[i] || 0);
          if (typed !== live) { return true; }
        }
        return false;
      }
      // "Differs from the server", for the Apply buttons; an unseeded buffer is
      // clean.
      $scope.cupPointsDirty = function () {
        return cupTableDiffers($scope.cupUi.points, $scope.cup.racePoints);
      };
      $scope.cupDerbyDirty = function () {
        return cupTableDiffers($scope.cupUi.derby, $scope.cup.derbyPoints);
      };
      $scope.cupDragDirty = function () {
        return cupTableDiffers($scope.cupUi.drag, $scope.cup.dragPoints);
      };
      $scope.cupQualiDirty = function () {
        return cupTableDiffers($scope.cupUi.quali, $scope.cup.qualiPoints);
      };

      // What the server last said for each table. A buffer differing from the
      // server is either typing (leave it) or a server change such as Load (the
      // boxes MUST follow); remembering the last value tells the two apart.
      var cupSeen = { race: null, derby: null, drag: null, quali: null,
                      bonus: null, preset: null, derbyPreset: null,
                      dragPreset: null };

      function cupSig(list) { return (list || []).join(','); }
      function cupBonusSig(list) {
        var parts = [];
        for (var i = 0; i < (list || []).length; i++) {
          parts.push(list[i].key + ':' + list[i].value);
        }
        return parts.join(',');
      }

      function cupFill(buffer, source) {
        for (var i = 0; i < CUP_EDIT_POSITIONS; i++) {
          buffer[i] = Number(source[i] || 0);
        }
      }

      // Called on every cup broadcast.
      function cupSeedEditors() {
        var sig;

        sig = cupSig($scope.cup.racePoints);
        if (cupSeen.race !== sig) {
          cupFill($scope.cupUi.points, $scope.cup.racePoints); cupSeen.race = sig;
          // The typed line follows the buffer whenever the SERVER reseeds it,
          // or a preset load would fill the boxes and leave the line showing
          // the table before it.
          $scope.cupSyncLine('race');
        }

        sig = cupSig($scope.cup.derbyPoints);
        if (cupSeen.derby !== sig) {
          cupFill($scope.cupUi.derby, $scope.cup.derbyPoints); cupSeen.derby = sig;
          $scope.cupSyncLine('derby');
        }

        sig = cupSig($scope.cup.dragPoints);
        if (cupSeen.drag !== sig) {
          cupFill($scope.cupUi.drag, $scope.cup.dragPoints); cupSeen.drag = sig;
          $scope.cupSyncLine('drag');
        }

        sig = cupSig($scope.cup.qualiPoints);
        if (cupSeen.quali !== sig) {
          cupFill($scope.cupUi.quali, $scope.cup.qualiPoints); cupSeen.quali = sig;
          $scope.cupSyncLine('quali');
        }

        sig = cupBonusSig($scope.cup.bonuses);
        if (cupSeen.bonus !== sig) {
          for (var i = 0; i < $scope.cup.bonuses.length; i++) {
            $scope.cupUi.bonus[$scope.cup.bonuses[i].key] =
              Number($scope.cup.bonuses[i].value || 0);
          }
          cupSeen.bonus = sig;
        }

        // The pending dropdown pick follows the same rule: a race being scored
        // must not throw away a preset somebody has chosen but not loaded yet.
        if (cupSeen.preset !== $scope.cup.preset) {
          $scope.cupUi.preset = $scope.cup.preset;
          cupSeen.preset = $scope.cup.preset;
        }
        if (cupSeen.derbyPreset !== $scope.cup.derbyPreset) {
          $scope.cupUi.derbyPreset = $scope.cup.derbyPreset;
          cupSeen.derbyPreset = $scope.cup.derbyPreset;
        }
        if (cupSeen.dragPreset !== $scope.cup.dragPreset) {
          $scope.cupUi.dragPreset = $scope.cup.dragPreset;
          cupSeen.dragPreset = $scope.cup.dragPreset;
        }
      }

      // Take the server's next answer for one table, discarding the box: loading
      // an already-active preset leaves the server value unchanged.
      function cupExpectReseed(which) { cupSeen[which] = null; }

      // Cup dropdowns: DOM menus, not <select> (see the layout picker). One flag
      // keyed by name, so one menu is open: 'race', 'derby' or 'bind:<pid>'.
      $scope.cupOpenMenu = null;
      $scope.cupMenuOpen = function (key) { return $scope.cupOpenMenu === key; };
      $scope.cupToggleMenu = function (key) {
        $scope.cupOpenMenu = ($scope.cupOpenMenu === key) ? null : key;
        if ($scope.cupOpenMenu) { revealDropdown('.rm-cup .rm-layout-menu'); }
      };
      $scope.cupPickPreset = function (which, preset) {
        if (which === 'derby')     { $scope.cupUi.derbyPreset = preset.key; }
        else if (which === 'drag') { $scope.cupUi.dragPreset = preset.key; }
        else { $scope.cupUi.preset = preset.key; }
        $scope.cupOpenMenu = null;
      };
      // Picking a driver only fills the box; Assign commits it. Assigning
      // merges a placeholder's points into the driver and retires it, which is
      // not something a stray click should be able to do.
      $scope.cupPickEntry = function (conn, entry) {
        $scope.cupUi.bindTo[conn.pid] = entry.id;
        $scope.cupOpenMenu = null;
      };
      // A logged-in player's unnamed entry carries their own BeamMP name and
      // follows their account, so it is not a placeholder to the admin. It stays
      // provisional on the server so assigning them still merges its points.
      $scope.isPlaceholder = function (e) {
        return !!e && e.provisional && !e.linked;
      };
      $scope.cupBindLabel = function (conn) {
        var id = $scope.cupUi.bindTo[conn.pid];
        if (!id) { return 'pick a driver…'; }
        for (var i = 0; i < $scope.cup.roster.length; i++) {
          if ($scope.cup.roster[i].id === id) {
            var e = $scope.cup.roster[i];
            return $scope.isPlaceholder(e) ? (e.name + ' (placeholder)') : e.name;
          }
        }
        return 'pick a driver…';
      };

      function cupLabelFor(key) {
        for (var i = 0; i < $scope.cup.presets.length; i++) {
          if ($scope.cup.presets[i].key === key) { return $scope.cup.presets[i].label; }
        }
        return 'Custom';
      }
      // *Label(): what the server scores with (the summary line).
      // *Pick():  what the dropdown has chosen (its closed box).
      $scope.cupPresetLabel = function () { return cupLabelFor($scope.cup.preset); };
      $scope.cupDerbyPresetLabel = function () { return cupLabelFor($scope.cup.derbyPreset); };
      $scope.cupPresetPick = function () {
        return cupLabelFor($scope.cupUi.preset || $scope.cup.preset);
      };
      $scope.cupDerbyPresetPick = function () {
        return cupLabelFor($scope.cupUi.derbyPreset || $scope.cup.derbyPreset);
      };
      $scope.cupDragPresetPick = function () {
        return cupLabelFor($scope.cupUi.dragPreset || $scope.cup.dragPreset);
      };
      // How deep each table actually pays, which is the one number an admin
      // needs to sanity-check a preset against their field size.
      $scope.cupScoringDepth = function () { return $scope.cup.racePoints.length; };
      $scope.cupDerbyDepth = function () { return $scope.cup.derbyPoints.length; };
      $scope.cupQualiEnabled = function () { return $scope.cup.qualiPoints.length > 0; };
      $scope.cupDerbyEnabled = function () { return $scope.cup.derbyPoints.length > 0; };
      $scope.cupDragEnabled = function () { return $scope.cup.dragPoints.length > 0; };
      $scope.cupNextRound = function () { return ($scope.cup.round || 0) + 1; };

      // Bonus rows for one discipline, so the panel can file them under the
      // table they belong to. The server says which is which; nothing here
      // knows what an individual bonus means.
      $scope.cupBonusesFor = function (kind) {
        var out = [];
        for (var i = 0; i < $scope.cup.bonuses.length; i++) {
          if ($scope.cup.bonuses[i].kind === kind) { out.push($scope.cup.bonuses[i]); }
        }
        return out;
      };

      // Which standings table, and its sort: the numbers and positions are the
      // server's.
      $scope.cupSetView = function (v) { $scope.cupUi.view = v; };
      $scope.cupIsView = function (v) { return $scope.cupUi.view === v; };
      // Has this cup actually seen this kind of event? A cup of nothing but
      // races has no reason to offer a derby table, and vice versa -- and a
      // discipline that has never run gets no column and no tab.
      $scope.cupHasRaces = function () {
        for (var i = 0; i < $scope.cup.standings.length; i++) {
          if ($scope.cup.standings[i].raceRounds > 0) { return true; }
        }
        return false;
      };
      $scope.cupHasDerbies = function () {
        for (var i = 0; i < $scope.cup.standings.length; i++) {
          if ($scope.cup.standings[i].derbyRounds > 0) { return true; }
        }
        return false;
      };
      $scope.cupHasDrags = function () {
        for (var i = 0; i < $scope.cup.standings.length; i++) {
          if ($scope.cup.standings[i].dragRounds > 0) { return true; }
        }
        return false;
      };
      // More than one discipline has run (any two of the three), so the standings
      // need per-discipline columns.
      $scope.cupIsMixed = function () {
        var kinds = 0;
        if ($scope.cupHasRaces()) { kinds++; }
        if ($scope.cupHasDerbies()) { kinds++; }
        if ($scope.cupHasDrags()) { kinds++; }
        return kinds > 1;
      };

      $scope.cupStart = function () {
        bngApi.engineLua('raceManager.cupStart("'
          + String($scope.cupUi.name || '').replace(/"/g, '') + '")');
        $scope.cupUi.confirmReset = false;
        $scope.cupUi.confirmReplace = false;
      };
      $scope.cupSetEnabled = function (on) {
        bngApi.engineLua('raceManager.cupSetEnabled(' + (!!on) + ')');
      };
      $scope.cupToggleEnabled = function () { $scope.cupSetEnabled(!$scope.cup.enabled); };
      // Two presses: one would destroy a season (starting over a paused cup is a
      // delete too). Behind a dot for the ng-if child scope.
      $scope.cupAskReplace = function () { $scope.cupUi.confirmReplace = true; };
      $scope.cupCancelReplace = function () { $scope.cupUi.confirmReplace = false; };
      $scope.cupAskReset = function () { $scope.cupUi.confirmReset = true; };
      $scope.cupCancelReset = function () { $scope.cupUi.confirmReset = false; };
      $scope.cupReset = function () {
        bngApi.engineLua('raceManager.cupReset()');
        $scope.cupUi.confirmReset = false;
      };
      // A saved preset's key is another admin's typing, and the server
      // preselects it here: through luaStr, or a quote in it runs on Load.
      $scope.cupApplyPreset = function () {
        if (!$scope.cupUi.preset) { return; }
        cupExpectReseed('race');
        bngApi.engineLua('raceManager.cupSetPreset(' + luaStr($scope.cupUi.preset) + ', "race")');
      };
      $scope.cupApplyDerbyPreset = function () {
        if (!$scope.cupUi.derbyPreset) { return; }
        cupExpectReseed('derby');
        bngApi.engineLua('raceManager.cupSetPreset(' + luaStr($scope.cupUi.derbyPreset) + ', "derby")');
      };
      $scope.cupApplyDragPreset = function () {
        if (!$scope.cupUi.dragPreset) { return; }
        cupExpectReseed('drag');
        bngApi.engineLua('raceManager.cupSetPreset(' + luaStr($scope.cupUi.dragPreset) + ', "drag")');
      };
      // Save the race table as a named system, in the SAME picker as the built-ins
      // (the server flags its own for Delete). The name is on cupUi: a bare
      // ng-model in the ng-if child scope would leave Save sending nothing.
      $scope.cupSavePreset = function () {
        var name = ($scope.cupUi.saveName || '').trim();
        if (!name) { return; }
        cupExpectReseed('race');
        bngApi.engineLua('raceManager.cupSavePreset(' + luaStr(name) + ')');
        $scope.cupUi.saveName = '';
      };
      // Only the saved ones can go. The picker carries the flag from the server
      // so the button is absent on a built-in rather than refused after a click.
      $scope.cupSelectedIsSaved = function () {
        var list = $scope.cup.presets || [];
        for (var i = 0; i < list.length; i++) {
          if (list[i].key === $scope.cupUi.preset) { return list[i].saved === true; }
        }
        return false;
      };
      $scope.cupDeletePreset = function () {
        if (!$scope.cupSelectedIsSaved()) { return; }
        bngApi.engineLua('raceManager.cupDeletePreset(' + luaStr($scope.cupUi.preset) + ')');
      };

      $scope.cupToggleScoring = function () {
        $scope.cupUi.showScoring = !$scope.cupUi.showScoring;
      };

      // A points table crosses to Lua as a comma-separated string (the bridge
      // parses it). Trailing zeroes are dropped: past the end scores nothing.
      function cupCsv(buffer) {
        var out = [];
        for (var i = 0; i < CUP_EDIT_POSITIONS; i++) {
          out.push(Math.max(0, Math.floor(Number(buffer[i]) || 0)));
        }
        while (out.length > 0 && out[out.length - 1] === 0) { out.pop(); }
        return out.join(',');
      }
      // ------------------------------------------------------------------
      // Typing a table instead of nudging twenty-four spinners
      // ------------------------------------------------------------------
      // Type a table as one line instead of twenty-four spinners. The line and
      // the boxes are the SAME buffer both ways; it is cupCsv's format, shown.
      function cupParseCsv(text, buffer) {
        var parts = String(text || '').split(/[^0-9]+/);
        var n = 0;
        for (var i = 0; i < parts.length && n < CUP_EDIT_POSITIONS; i++) {
          if (parts[i] !== '') { buffer[n++] = Math.min(9999, Math.floor(Number(parts[i]))); }
        }
        // Past the typed line scores nothing, or a longer old tail would pay
        // points nobody entered.
        while (n < CUP_EDIT_POSITIONS) { buffer[n++] = 0; }
      }

      // Split out so the three tables share one implementation rather than
      // three that drift. `which` names the buffer and the label only.
      var CUP_TABLES = { race: 'points', derby: 'derby', drag: 'drag',
                         quali: 'quali' };
      $scope.cupLine = { race: '', derby: '', drag: '', quali: '' };

      // Rebuild the visible line from the buffer. Called whenever a spinner
      // moves and whenever the server reseeds a table.
      $scope.cupSyncLine = function (which) {
        var buf = $scope.cupUi[CUP_TABLES[which]];
        $scope.cupLine[which] = cupCsv(buf);
      };
      $scope.cupLineChanged = function (which) {
        cupParseCsv($scope.cupLine[which], $scope.cupUi[CUP_TABLES[which]]);
      };
      // Every position to zero, in one press. The Apply button next to it is
      // what commits it, so a mis-click costs nothing until it is confirmed.
      $scope.cupClearTable = function (which) {
        var buf = $scope.cupUi[CUP_TABLES[which]];
        for (var i = 0; i < CUP_EDIT_POSITIONS; i++) { buf[i] = 0; }
        $scope.cupSyncLine(which);
      };
      // Qualifying and the derby, filled from the race table. A cup that pays
      // the same for a derby as for a race is a normal thing to want and was
      // twenty-four boxes of retyping.
      $scope.cupCopyFromRace = function (which) {
        if (which === 'race') { return; }
        var src = $scope.cupUi.points, dst = $scope.cupUi[CUP_TABLES[which]];
        for (var i = 0; i < CUP_EDIT_POSITIONS; i++) { dst[i] = Math.floor(Number(src[i]) || 0); }
        $scope.cupSyncLine(which);
      };
      $scope.cupTableEmpty = function (which) {
        var buf = $scope.cupUi[CUP_TABLES[which]];
        for (var i = 0; i < CUP_EDIT_POSITIONS; i++) {
          if (Math.floor(Number(buf[i]) || 0) > 0) { return false; }
        }
        return true;
      };

      $scope.cupApplyPoints = function () {
        bngApi.engineLua('raceManager.cupSetRacePoints("' + cupCsv($scope.cupUi.points) + '")');
      };
      $scope.cupApplyDerby = function () {
        bngApi.engineLua('raceManager.cupSetDerbyPoints("' + cupCsv($scope.cupUi.derby) + '")');
      };
      $scope.cupDisableDerby = function () {
        cupExpectReseed('derby');
        bngApi.engineLua('raceManager.cupSetDerbyPoints("")');
      };
      $scope.cupApplyDrag = function () {
        bngApi.engineLua('raceManager.cupSetDragPoints("' + cupCsv($scope.cupUi.drag) + '")');
      };
      $scope.cupDisableDrag = function () {
        cupExpectReseed('drag');
        bngApi.engineLua('raceManager.cupSetDragPoints("")');
      };
      $scope.cupApplyQuali = function () {
        bngApi.engineLua('raceManager.cupSetQualiPoints("' + cupCsv($scope.cupUi.quali) + '")');
      };
      // One Apply per bonus row; the rows come from the server's registry.
      $scope.cupApplyBonus = function (row) {
        if (!row) { return; }
        var value = Math.max(0, Math.floor(Number($scope.cupUi.bonus[row.key]) || 0));
        bngApi.engineLua('raceManager.cupSetBonus(' + luaStr(row.key) + ', ' + value + ')');
      };
      $scope.cupBonusRowDirty = function (row) {
        if (!row) { return false; }
        return Number($scope.cupUi.bonus[row.key] || 0) !== Number(row.value || 0);
      };
      // --- Driver identity -------------------------------------------------
      // Assigning a connection to a saved driver: an admin decision, since guest
      // names are random per join. A logged-in player's account is remembered.
      $scope.cupToggleDrivers = function () {
        $scope.cupUi.showDrivers = !$scope.cupUi.showDrivers;
      };
      // The saved driver a connection is currently racing as, or null.
      $scope.cupEntryOf = function (conn) {
        for (var i = 0; i < $scope.cup.roster.length; i++) {
          if ($scope.cup.roster[i].id === conn.entryId) { return $scope.cup.roster[i]; }
        }
        return null;
      };
      // Entries free to assign (plus the driver's own, for the dropdown).
      // `boundPid == null`, NOT `!boundPid`: BeamMP ids start at 0.
      $scope.cupFreeEntries = function (conn) {
        var out = [];
        for (var i = 0; i < $scope.cup.roster.length; i++) {
          var e = $scope.cup.roster[i];
          if (e.boundPid == null || e.boundPid === conn.pid) { out.push(e); }
        }
        return out;
      };
      // What to show beside a connection: the driver they are assigned to. A
      // placeholder has no display name of its own, so the entry name is the
      // only honest thing to show.
      $scope.cupConnLabel = function (conn) {
        var e = $scope.cupEntryOf(conn);
        if (!e) { return null; }
        return $scope.isPlaceholder(e) ? (e.name + ' (placeholder)') : e.name;
      };
      $scope.cupApplyBind = function (conn) {
        var id = Number($scope.cupUi.bindTo[conn.pid] || 0);
        bngApi.engineLua('raceManager.cupBindDriver(' + conn.pid + ', ' + id + ')');
      };
      $scope.cupUnbind = function (conn) {
        bngApi.engineLua('raceManager.cupBindDriver(' + conn.pid + ', 0)');
      };
      // --- Display Names: bind to a saved driver -------------------------
      // Offers the roster directly instead of retyping a name exactly. The race
      // rows carry no binding, so the cup broadcast's view of the connection is
      // used.
      function aliasConn(row) {
        if (!row) { return null; }
        for (var i = 0; i < $scope.cup.connected.length; i++) {
          if ($scope.cup.connected[i].pid === row.id) { return $scope.cup.connected[i]; }
        }
        return null;
      }
      $scope.aliasMenuOpen = function (row) {
        return $scope.cupOpenMenu === ('alias:' + (row && row.id));
      };
      $scope.aliasToggleMenu = function (row) {
        var key = 'alias:' + row.id;
        $scope.cupOpenMenu = ($scope.cupOpenMenu === key) ? null : key;
        // Its own selector: cupToggleMenu reveals inside .rm-cup, which never
        // matches this panel.
        if ($scope.cupOpenMenu) { revealDropdown('.rm-alias .rm-layout-menu'); }
      };
      // Saved drivers this connection may be given: free, or already theirs.
      // Evaluated only while the menu is open, which is what keeps it off the
      // digest for every row on the server.
      $scope.aliasRosterFree = function (row) {
        var conn = aliasConn(row);
        return conn ? $scope.cupFreeEntries(conn) : [];
      };
      // The saved driver they are currently racing as, or null.
      $scope.aliasBoundName = function (row) {
        var conn = aliasConn(row);
        return conn ? $scope.cupConnLabel(conn) : null;
      };
      $scope.aliasBindTo = function (row, e) {
        $scope.cupOpenMenu = null;
        if (!row || !e) { return; }
        bngApi.engineLua('raceManager.cupBindDriver(' + row.id + ', ' + e.id + ')');
      };
      $scope.aliasUnbind = function (row) {
        $scope.cupOpenMenu = null;
        if (!row) { return; }
        bngApi.engineLua('raceManager.cupBindDriver(' + row.id + ', 0)');
      };
      // Add a driver who is not here. The server owns the naming rules and
      // answers on RM_AliasResult, so this sends and lets the reply speak.
      $scope.rosterAdd = function () {
        var name = ($scope.aliasUi.newName || '').trim();
        if (!name) { return; }
        bngApi.engineLua('raceManager.rosterAdd(' + luaStr(name) + ')');
        $scope.aliasUi.newName = '';
      };
      // Roster entries nobody on the server is currently assigned to. Shown so
      // an admin can see the list they typed in and prune it, and so a name
      // that is already taken does not look missing.
      $scope.rosterUnclaimed = function () {
        var out = [];
        for (var i = 0; i < $scope.cup.roster.length; i++) {
          if ($scope.cup.roster[i].boundPid == null) { out.push($scope.cup.roster[i]); }
        }
        return out;
      };
      $scope.rosterForget = function (entry) {
        bngApi.engineLua('raceManager.cupForgetDriver(' + entry.id + ')');
      };

      $scope.cupForgetDriver = function (entry) {
        bngApi.engineLua('raceManager.cupForgetDriver(' + entry.id + ')');
      };
      // The list has drivers who have left in it too, until the next grid.
      $scope.cupHere = function () {
        var n = 0;
        $scope.cup.connected.forEach(function (c) { if (!c.away) { n++; } });
        return n;
      };
      // Connections nobody has identified yet -- unassigned, or parked on a
      // placeholder. Both mean the same thing to an admin: their points are
      // being kept somewhere that is not a real driver.
      $scope.cupUnclaimed = function () {
        var n = 0;
        for (var i = 0; i < $scope.cup.connected.length; i++) {
          var e = $scope.cupEntryOf($scope.cup.connected[i]);
          if (!e || $scope.isPlaceholder(e)) { n++; }
        }
        return n;
      };

      // --- Manual adjustments ---------------------------------------------
      // Correcting a cup by hand. The ledger lives on the server; this only
      // opens an editor for one driver at a time and posts what was typed.
      $scope.cupOpenAdjust = function (row) {
        $scope.cupUi.adjustFor = ($scope.cupUi.adjustFor === row.entryId) ? null : row.entryId;
        $scope.cupUi.adjustDelta = '';
        $scope.cupUi.adjustReason = '';
      };
      $scope.cupAdjustOpen = function (row) {
        return $scope.cupUi.adjustFor === row.entryId;
      };
      $scope.cupAdjustValid = function () {
        var d = Number($scope.cupUi.adjustDelta);
        return !!d && isFinite(d);
      };
      $scope.cupApplyAdjust = function (row) {
        if (!$scope.cupAdjustValid()) { return; }
        var delta = Math.round(Number($scope.cupUi.adjustDelta));
        var reason = String($scope.cupUi.adjustReason || '').replace(/["\\]/g, '');
        bngApi.engineLua('raceManager.cupAdjust(' + row.entryId + ', ' + delta
          + ', "' + reason + '")');
        $scope.cupUi.adjustDelta = '';
        $scope.cupUi.adjustReason = '';
      };
      // Convenience for the common case: a flat penalty or credit with the
      // reason still typed in the box.
      $scope.cupQuickAdjust = function (row, delta) {
        var reason = String($scope.cupUi.adjustReason || '').replace(/["\\]/g, '');
        bngApi.engineLua('raceManager.cupAdjust(' + row.entryId + ', ' + delta
          + ', "' + reason + '")');
      };
      $scope.cupRemoveAdjust = function (row, index) {
        // The ledger is 1-based on the server (a Lua array); ng-repeat is 0-based.
        bngApi.engineLua('raceManager.cupRemoveAdjust(' + row.entryId + ', ' + (index + 1) + ')');
      };

      $scope.cupToggleFlRule = function () {
        bngApi.engineLua('raceManager.cupSetFastestLapRule('
          + (!$scope.cup.fastestLapRequiresFinish) + ')');
      };
      $scope.cupSetDnfScoring = function (mode) {
        bngApi.engineLua('raceManager.cupSetDnfScoring("' + mode + '")');
      };
      $scope.cupDnfIs = function (mode) { return $scope.cup.dnfScoring === mode; };
      // Hit points in the cup: a column only once somebody has some.
      $scope.cupHitsOn = function () {
        return $scope.cup.standings.some(function (s) { return s.raceHitPts > 0; });
      };
      // Turning qualifying points off is sending an EMPTY table, not a separate
      // flag: on the server the presence of a table is the switch, so there is
      // only one thing that can be true and nothing to keep in step.
      $scope.cupDisableQuali = function () {
        cupExpectReseed('quali');
        bngApi.engineLua('raceManager.cupSetQualiPoints("")');
      };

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

      // ------------------------------------------------------------------
      // Display aliases (presentation only)
      // ------------------------------------------------------------------
      // The single name resolution point; `row.id` stays the key everywhere, and
      // a missing alias falls back to the guest name.
      $scope.driverName = function (row) {
        if (!row) { return ''; }
        return row.alias || row.name || '';
      };
      // Real name, shown to admins beside the alias so a renamed driver can
      // still be tied back to the session that set the lap times. Not when it
      // is the same name (a logged-in player named for their account).
      $scope.realName = function (row) {
        if (!row || !row.alias) { return ''; }
        var name = String(row.name || '');
        return String(row.alias).toLowerCase() === name.toLowerCase() ? '' : name;
      };
      // Admin-only alias editor inputs, keyed by driver id. Bound through an
      // object for the same ng-if child-scope reason every other input is.
      $scope.aliasUi = { input: {}, newName: '' };

      // ------------------------------------------------------------------
      // Build stamps
      // ------------------------------------------------------------------
      // Three separately deployed pieces, and BeamNG caches UI files: a stale
      // app.js just ignores a call, silently. Bump with main.lua, raceManager.lua
      // and app.json's "version" (wiring_test).
      var APP_BUILD = '0.38.1';
      $scope.appBuild    = APP_BUILD;
      $scope.clientBuild = null;   // from the client bridge (RaceManagerRoute)
      $scope.serverBuild = null;   // from the server broadcast (RaceManagerUpdate)
      $scope.buildsMatch = function () {
        if (!$scope.clientBuild || !$scope.serverBuild) { return true; }  // unknown yet
        return $scope.appBuild === $scope.clientBuild
          && $scope.appBuild === $scope.serverBuild;
      };
      $scope.applyAlias = function (row) {
        if (!row) { return; }
        var v = $scope.aliasUi.input[row.id];
        bngApi.engineLua('raceManager.setAlias(' + row.id + ', '
          + luaStr(v === undefined || v === null ? '' : String(v)) + ')');
      };
      $scope.clearAlias = function (row) {
        if (!row) { return; }
        $scope.aliasUi.input[row.id] = '';
        bngApi.engineLua('raceManager.setAlias(' + row.id + ", '')");
      };

      // The lap a driver is on, not their crossings: an owed out lap read "3/2"
      // on the last lap. While it is owed, the cell says so.
      $scope.lapLabel = function (row) {
        if (!row || !row.currentLap) { return '-'; }
        // QUALIFYING gives its out lap away -- it is not one of the laps you were
        // promised, so it is not counted here either. A RACE's first lap counts
        // like any other; it simply sets no time.
        if ($scope.sessionKind === 'quali') {
          if (row.outLap) { return 'OUT'; }
          var q = row.currentLap - ($scope.qualiOutLap ? 1 : 0);
          if (q < 1) { q = 1; }
          return q + '/' + $scope.totalLaps;
        }
        // A FORMATION LAP IS NOT LAP 1, and it is the same give-away qualifying's
        // out lap is: it is driven, it is not scored, and it is not one of the
        // laps the race promised. While it is being run the cell says so.
        if ($scope.pacedRace() && row.outLap) { return 'PACE'; }
        // No target, no denominator (a timed race); once the leader is past, the
        // final lap number is the target.
        var target = $scope.raceLapTarget();
        var n = $scope.raceLapNumber(row);
        return target ? (n + '/' + target) : String(n);
      };

      // Progress through a point-to-point stage. Without the route yet, the count
      // alone (no invented total).
      $scope.stageProgress = function (row) {
        if (!row) { return '-'; }
        if (row.status === 'finished') { return 'done'; }
        var done = row.cpCleared || 0;
        // The loaded route's own length, which this panel already has: it is
        // what the Track tab counts. Read from here rather than asking the
        // server for slotCount, which is the same number twice on the wire.
        var total = ($scope.routeWaypoints || []).length;
        return total > 0 ? (done + '/' + total) : String(done);
      };

      // Run behind the pace car? The RULE, stable for the session (the server's
      // paceLapArmed).
      $scope.pacedRace = function () {
        return !!$scope.paceLap && $scope.sessionKind !== 'quali'
          && !$scope.pointToPoint;
      };

      // The racing lap, not crossings: behind the pace car the first crossing is
      // the formation lap ("6/5" at the flag).
      function racingLap(n) { return $scope.pacedRace() ? Math.max(1, n - 1) : n; }
      $scope.raceLapNumber = function (row) { return racingLap((row && row.currentLap) || 0); };

      // The lap target, or null: the same rule as effectiveLapTarget and
      // sessionLapTarget. In racing laps (the pace lap comes out of lastLapNum),
      // and a heat's own distance.
      $scope.raceLapTarget = function () {
        var paced = $scope.pacedRace() ? 1 : 0;
        if ($scope.lastLapNum) {
          return Math.max(1, $scope.lastLapNum - paced);
        }
        if ($scope.raceMode === 'timed') { return null; }
        var laps = $scope.sessionRaceLaps();
        return laps > 0 ? laps : null;
      };

      // The distance the session on track is being run to. The server's
      // raceDistance, said here: a heat runs heatLaps when that is set, and
      // everything else runs the race's lap count.
      $scope.sessionRaceLaps = function () {
        var extra = $scope.sessionKind !== 'quali' ? ($scope.extraLaps || 0) : 0;
        if ($scope.heatCount > 0 && $scope.heatCurrent > 0 && $scope.heatLaps > 0) {
          return $scope.heatLaps + extra;
        }
        return $scope.totalLaps + extra;
      };

      $scope.phaseLabel = function () {
        if ($scope.sessionKind === 'quali' && QUALI_PHASE_LABELS[$scope.phase]) {
          return QUALI_PHASE_LABELS[$scope.phase];
        }
        return PHASE_LABELS[$scope.phase] || $scope.phase;
      };
      $scope.statusLabel = function (s) {
        // While a grid is being called, on the slot means Ready.
        if (s === 'gridded' && $scope.readyCheck && $scope.phase === 'grid') { return 'Ready'; }
        return STATUS_LABELS[s] || s;
      };

      // OUT LAP in the time cell only for a driver still in the session: the flag
      // stays set on a DNF.
      $scope.showOutLap = function (row) {
        if (!row || !row.outLap) { return false; }
        // QUALIFYING ONLY. A race gridded away from the line owes an out lap
        // too, so this put "OUT LAP" in the Best Lap column of every row on a
        // race grid, for a lap that a race scores like any other.
        if ($scope.sessionKind !== 'quali') { return false; }
        return row.status === 'qualifying' || row.status === 'gridded';
      };

      // Full text for a driver's status cell: the server's ruling reason wins
      // (e.g. "Disqualified - Missed Joker") so the live table matches the
      // exported results file exactly.
      $scope.outcomeLabel = function (row) {
        if (row.outReason) { return row.outReason; }
        return $scope.statusLabel(row.status);
      };

      // ------------------------------------------------------------------
      // Live positions
      // ------------------------------------------------------------------
      // Rendered in the order sent: the server stamps `position` while walking the
      // sorted array (stress_test pins it), so no re-sort per digest. `track by
      // row.id` moves the rows instead of rebuilding them.

      // Movement indicator: remembers the last position seen for each driver
      // and flags gains/losses for a few seconds.
      var POS_FLASH_MS = 2500;
      var lastPositions = {};   // id -> last position integer
      var posMoves = {};        // id -> { dir: 'up'|'down', at: timestamp }

      function trackPositionChanges(drivers) {
        var now = Date.now();
        drivers.forEach(function (row) {
          var prev = lastPositions[row.id];
          if (typeof row.position === 'number') {
            if (typeof prev === 'number' && prev !== row.position) {
              posMoves[row.id] = { dir: row.position < prev ? 'up' : 'down', at: now };
            }
            lastPositions[row.id] = row.position;
          }
        });
      }

      $scope.posMove = function (row) {
        var m = posMoves[row.id];
        if (!m || (Date.now() - m.at) > POS_FLASH_MS) { return ''; }
        return m.dir;
      };

      // Position cell text. Finishers keep their classified place; drivers who
      // are out show a dash rather than a misleading number.
      $scope.positionLabel = function (row) {
        if (row.status === 'dnf' || row.status === 'dsq') { return '-'; }
        return row.position ? ('P' + row.position) : '-';
      };

      // Meters to this client's next checkpoint, for the header readout.
      $scope.formatDistance = function (d) {
        if (d === null || d === undefined) { return ''; }
        return (d >= 1000) ? ((d / 1000).toFixed(2) + ' km') : (Math.round(d) + ' m');
      };

      // Joker cell for the race table.
      $scope.jokerLabel = function (row) {
        if (!$scope.jokerEnabled) { return '-'; }
        // Owed twice after a jump start: 1/2 until both are in, and ! past them.
        var due = row.jokerDue || 1;
        if (!row.jokerTaken) { return due > 1 ? '0/' + due : '-'; }
        if (row.jokerTaken > due) { return '×' + row.jokerTaken + '!'; }
        if (row.jokerTaken < due) { return row.jokerTaken + '/' + due; }
        return due > 1 ? '×' + due : 'L' + (row.jokerLap || '?');
      };

      // Reset cell: used/allowed, or a dash when resets are unlimited.
      // (These helpers also keep raw comparison operators out of the template.)
      $scope.resetsLimited = function () { return $scope.maxResets >= 0; };
      // "2/3" - clamped so the counter can never exceed the limit or grow a
      // "+N" tail. Blocked attempts still reach the server and the exported
      // results file; the live counter only ever shows used/allowed.
      $scope.resetLabel = function (row) {
        if (!$scope.resetsLimited()) { return '∞'; }
        return Math.min(row.resets || 0, $scope.maxResets) + '/' + $scope.maxResets;
      };
      $scope.resetsLow = function (row) {
        return $scope.resetsLimited() && ($scope.maxResets - (row.resets || 0)) <= 0;
      };
      $scope.myResetsLow = function () {
        return $scope.resetsLimited() && ($scope.maxResets - $scope.resetsUsed) <= 0;
      };
      // Human-readable summary of the current reset ruleset.
      $scope.resetRuleLabel = function () {
        if (!$scope.resetsLimited()) { return 'unlimited'; }
        return $scope.maxResets === 0 ? 'none' : ($scope.maxResets + ' each');
      };

      // ------------------------------------------------------------------
      // Module 3: minimalist driver view
      // ------------------------------------------------------------------
      // A session the driver takes part in; a derby counts from FORM-UP.
      $scope.sessionLive = function () {
        return $scope.phase === 'qualifying' || $scope.phase === 'countdown'
          || $scope.phase === 'racing' || $scope.derbyActive();
      };
      // A session whose rules are locked: the field is standing on the grid or
      // running. Start Quali and Generate Grid are refused by the server from
      // here on, so the buttons say so rather than looking broken.
      $scope.sessionUnderWay = function () {
        return $scope.phase === 'countdown' || $scope.phase === 'racing'
          || $scope.phase === 'qualifying';
      };
      // Generate Grid is NOT gated on that: it supersedes qualifying (the
      // disabled button made it look like Start Quali). A live RACE is still
      // refused.
      $scope.raceUnderWay = function () {
        return $scope.phase === 'countdown' || $scope.phase === 'racing';
      };
      // Minimal mode: no admin and a live session; only the leaderboard is left.
      $scope.minimalMode = function () {
        return !$scope.isAdmin && $scope.sessionLive();
      };
      // A RACE OR QUALIFYING SESSION THE FIELD IS IN, from the grid to the flag.
      // Unlike sessionLive() this counts the grid: a called field is in the
      // session already, and it is where a guest wants the race table most.
      $scope.raceSessionLive = function () {
        return $scope.phase === 'grid' || $scope.phase === 'countdown'
          || $scope.phase === 'racing' || $scope.phase === 'qualifying';
      };
      // The derby board takes a driver's view only while no race session is.
      // A live race OWNS the board: a derby left formed up behind it (its whole
      // field gone, say) once replaced every guest's race table with an empty
      // "No participants recorded." in the middle of a race, while the admin's
      // board, which follows their tab, looked fine.
      $scope.derbyOnBoard = function () {
        return $scope.derbyActive() && !$scope.raceSessionLive();
      };
      // Which board fills the leaderboard area: a DRIVER's follows the session (a
      // formed derby), an ADMIN's the mode they are in. `drivers` still holds the
      // last race during a derby.
      $scope.derbyBoardOnly = function () {
        return $scope.isAdmin ? $scope.isMode('derby') : $scope.derbyOnBoard();
      };

      // Qualifying view for the whole quali session, and in waiting while its
      // provisional times exist.
      $scope.isQualiView = function () {
        if ($scope.phase === 'waiting' || $scope.phase === 'finished') {
          return $scope.drivers.some(function (d) { return d.qualiBest != null; })
            && $scope.phase === 'waiting';
        }
        return $scope.sessionKind === 'quali';
      };

      // ------------------------------------------------------------------
      // Module 5: the broadcast board
      // ------------------------------------------------------------------
      // A board for somebody WATCHING: the whole field, who is out and why, and a
      // camera. For anyone not in the field: pressed Spectate OR car taken (two
      // variables, deliberately).
      $scope.spectatorView = function () {
        return $scope.spectating === true || $scope.carTaken === true;
      };
      // Dot rule: the board's controls live inside its own ng-if, whose child
      // scope would shadow a bare primitive.
      $scope.broadcast = {
        on: loadPref('broadcast', false) === true,
        // race | points. Separate from the cup panel's own `view`, which is an
        // admin editing standings; this one is a stream graphic.
        view: loadPref('broadcastView', 'race') === 'points' ? 'points' : 'race',
        // Whose car the camera is actually on, reported back by the client Lua
        // rather than assumed from the click. A click that could not resolve a
        // car must not leave the board marking a row it never reached.
        watching: null
      };
      // ON is not enough: the board is only ever shown to somebody out of the
      // field. It is also not STICKY across spells -- see the watcher below.
      $scope.broadcastMode = function () {
        return $scope.broadcast.on && $scope.spectatorView();
      };
      $scope.broadcastView = function (v) { return $scope.broadcast.view === v; };
      // The cup is pushed only when it CHANGES, so a board opened an hour into a
      // race night would render an empty standings table until the next race
      // finished. Same pull the admin's cup tab does as it comes on screen.
      function pullCupState() {
        bngApi.engineLua('raceManager.cupRequestState()');
      }
      $scope.toggleBroadcast = function () {
        $scope.broadcast.on = !$scope.broadcast.on;
        savePref('broadcast', $scope.broadcast.on);
        // Lua knows nothing of this mode: re-push, or the editor furniture streams
        // over the race.
        pushEditorOpen();
        if ($scope.broadcast.on) { pullCupState(); }
      };
      $scope.setBroadcastView = function (v) {
        $scope.broadcast.view = (v === 'points') ? 'points' : 'race';
        savePref('broadcastView', $scope.broadcast.view);
        if ($scope.broadcast.view === 'points') { pullCupState(); }
      };

      // Put the camera on a driver. The row's `id` is the BeamMP player id, and
      // it is the only handle that means the same thing on every client - so it
      // is what goes to Lua, which resolves it to a local car.
      $scope.watchDriver = function (row) {
        if (!row || row.id === null || row.id === undefined) { return; }
        var pid = Number(row.id);
        if (!isFinite(pid)) { return; }
        bngApi.engineLua('raceManager.spectateDriver(' + pid + ')');
      };
      // Same, from a standings row: only an entry bound to a connected driver has
      // a car.
      $scope.watchEntry = function (row) {
        if (!row) { return; }
        var pid = $scope.cupPidOf[row.entryId];
        if (pid === undefined || pid === null) { return; }
        $scope.watchDriver({ id: pid });
      };
      $scope.canWatchEntry = function (row) {
        return !!row && $scope.cupPidOf[row.entryId] !== undefined;
      };
      $scope.isWatching = function (row) {
        return !!row && $scope.broadcast.watching !== null
          && String($scope.broadcast.watching) === String(row.id);
      };
      // The board does not outlive the spell that showed it: a finisher is a
      // spectator for a few seconds by accident, and a remembered preference threw
      // admins into the stream graphic at the flag. Cleared when the spell ENDS;
      // kept within one (a pause tears this directive down).
      $scope.$watch(function () { return $scope.spectatorView(); },
        function (out, wasOut) {
          if (!wasOut || out || !$scope.broadcast.on) { return; }
          $scope.broadcast.on = false;
          savePref('broadcast', false);
          // broadcastMode() has just changed without anybody pressing anything,
          // and the editor's world drawing is gated on it in Lua -- which only
          // hears about it when something says so.
          pushEditorOpen();
        });

      $scope.$on('RaceManagerWatch', function (event, data) {
        $scope.$evalAsync(function () {
          $scope.broadcast.watching = (data && data.ok) ? data.pid : null;
        });
      });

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

      // ------------------------------------------------------------------
      // Teams and car numbers (admins): league-wide, kept on the server
      // ------------------------------------------------------------------
      // teams.lua owns them (Data/teams.json) and checks every field. The list
      // rides RM_Update on targeted sends and on the broadcast after a change;
      // an admin's own sends also carry every entry (teamEntries). A driver is
      // matched by display name first, then BeamMP name, so the list here is
      // in display names. Native color pickers and <select> never open in
      // BeamNG's UI: a hex box with a palette, and the custom dropdown.
      $scope.teamsList = [];
      $scope.teamEntries = [];
      // `stall` (the form) and `stalls` (by driver): assigned pit stalls, 1 to 99.
      // `colors` (by driver): a driver's own color, '' for their team's.
      $scope.teamsUi = { editing: null, name: '', short: '', color: '#ff7a1a', logo: '', stall: '',
                         numbers: {}, teamOf: {}, stalls: {}, colors: {}, newName: '', removeAsk: null };
      $scope.TEAM_PALETTE = ['#ff7a1a', '#e53935', '#f43f5e', '#ec4899', '#a855f7', '#6366f1',
                             '#3b82f6', '#0ea5e9', '#14b8a6', '#22c55e', '#84cc16', '#eab308',
                             '#f59e0b', '#a16207', '#f5f5f5', '#6b7280'];
      // Rows for the drivers list, rebuilt when the names change (not per
      // digest: ng-repeat over fresh objects never settles).
      $scope.teamsDrivers = [];
      var teamsSeen = {};          // name key -> the server's 'number|team' last seeded
      var teamsDriversSig = '';
      var teamsTyped = [];         // names typed in this session (not online, not saved yet)
      var TEAM_HEX = /^#[0-9a-fA-F]{6}$/;

      function teamsSend(payload) {
        bngApi.engineLua('raceManager.teamsSet(' + luaStr(JSON.stringify(payload)) + ')');
      }
      function teamsEntryFor(key) {
        for (var i = 0; i < $scope.teamEntries.length; i++) {
          if (String($scope.teamEntries[i].name).toLowerCase() === key) { return $scope.teamEntries[i]; }
        }
        return null;
      }
      // Every driver an admin may want to number: the list's, who is on the
      // server, and the cup's saved drivers.
      function teamsRebuildDrivers() {
        var byKey = {}, order = [];
        function add(name, online) {
          if (typeof name !== 'string' || !name) { return; }
          var key = name.toLowerCase();
          if (!byKey[key]) { byKey[key] = { key: key, name: name, online: false }; order.push(key); }
          if (online) { byKey[key].online = true; }
        }
        $scope.teamEntries.forEach(function (e) { add(e.name, false); });
        ($scope.everyDriver || []).forEach(function (d) { add(d.alias || d.name, true); });
        (($scope.cup && $scope.cup.roster) || []).forEach(function (e) { add(e.name, false); });
        teamsTyped.forEach(function (n) { add(n, false); });
        order.sort();
        var sig = order.map(function (k) { return k + (byKey[k].online ? '+' : ''); }).join('|');
        if (sig !== teamsDriversSig) {
          teamsDriversSig = sig;
          $scope.teamsDrivers = order.map(function (k) { return byKey[k]; });
        }
        // Seed each row's boxes from the server, unless the admin is mid-edit
        // (a box moves only when the server's value does).
        order.forEach(function (k) {
          var e = teamsEntryFor(k);
          var num = e && e.number ? String(e.number) : '';
          var team = e && e.team ? e.team : null;
          var stall = e && e.stall ? String(e.stall) : '';
          var color = e && typeof e.color === 'string' ? e.color : '';
          var now = num + '|' + team + '|' + stall + '|' + color;
          if (teamsSeen[k] !== now) {
            teamsSeen[k] = now;
            $scope.teamsUi.numbers[k] = num;
            $scope.teamsUi.teamOf[k] = team;
            $scope.teamsUi.stalls[k] = stall;
            $scope.teamsUi.colors[k] = color;
          }
        });
      }
      // From RaceManagerUpdate. An empty list may arrive as {} (Lua has one
      // kind of table): anything not a list is an empty one.
      function takeTeams(list) {
        $scope.teamsList = Array.isArray(list) ? list.filter(function (t) {
          return t && typeof t === 'object' && typeof t.id === 'number';
        }) : [];
      }
      function takeTeamEntries(adminList) {
        var entries = adminList && Array.isArray(adminList.entries) ? adminList.entries : [];
        $scope.teamEntries = entries.filter(function (e) { return e && typeof e.name === 'string'; });
        if (adminList && adminList.teams !== undefined) { takeTeams(adminList.teams); }
        teamsRebuildDrivers();
      }
      $scope.teamById = function (id) {
        for (var i = 0; i < $scope.teamsList.length; i++) {
          if ($scope.teamsList[i].id === id) { return $scope.teamsList[i]; }
        }
        return null;
      };
      $scope.teamsColorOk = function (c) { return TEAM_HEX.test(c || ''); };
      // A pit stall box: empty (none) or 1 to 99.
      function stallOk(v) {
        var t = String(v === undefined || v === null ? '' : v).trim();
        return t === '' || (/^[0-9]{1,2}$/.test(t) && parseInt(t, 10) >= 1);
      }
      $scope.teamsStallOk = function (v) { return stallOk(v); };
      $scope.teamsPickColor = function (c) { $scope.teamsUi.color = c; };
      $scope.teamsFormOk = function () {
        var u = $scope.teamsUi;
        var name = (u.name || '').trim(), short = (u.short || '').trim(), logo = (u.logo || '').trim();
        return name.length >= 1 && name.length <= 32 && /^[A-Za-z0-9]{2,4}$/.test(short)
          && TEAM_HEX.test(u.color || '') && (logo === '' || /^https?:\/\/\S+$/.test(logo))
          && stallOk(u.stall);
      };
      $scope.teamsEdit = function (t) {
        var u = $scope.teamsUi;
        u.editing = t.id; u.name = t.name; u.short = t.short; u.color = t.color || '#ff7a1a'; u.logo = t.logo || '';
        u.stall = t.stall ? String(t.stall) : '';
        u.removeAsk = null;
      };
      $scope.teamsCancelEdit = function () {
        var u = $scope.teamsUi;
        u.editing = null; u.name = ''; u.short = ''; u.logo = ''; u.stall = '';
      };
      $scope.teamsSave = function () {
        if (!$scope.teamsFormOk()) { return; }
        var u = $scope.teamsUi;
        var payload = { op: 'team', name: u.name.trim(), short: u.short.trim().toUpperCase(),
                        color: u.color.toLowerCase(), logo: (u.logo || '').trim(),
                        stall: String(u.stall || '').trim() };
        if (u.editing) { payload.id = u.editing; }
        teamsSend(payload);
        $scope.teamsCancelEdit();
      };
      $scope.teamsRemoveAsk = function (t) { $scope.teamsUi.removeAsk = t.id; };
      $scope.teamsRemoveCancel = function () { $scope.teamsUi.removeAsk = null; };
      $scope.teamsRemove = function (t) {
        $scope.teamsUi.removeAsk = null;
        if ($scope.teamsUi.editing === t.id) { $scope.teamsCancelEdit(); }
        teamsSend({ op: 'removeTeam', id: t.id });
      };
      // A driver's row: changed from what the server has?
      $scope.teamsDriverChanged = function (e) {
        var u = $scope.teamsUi;
        return ((u.numbers[e.key] || '') + '|' + (u.teamOf[e.key] || null) + '|'
          + String(u.stalls[e.key] || '').trim() + '|'
          + String(u.colors[e.key] || '').trim().toLowerCase()) !== teamsSeen[e.key];
      };
      // A driver's own color: empty (their team's) or #rrggbb.
      $scope.teamsDriverColorOk = function (e) {
        var c = String($scope.teamsUi.colors[e.key] || '').trim();
        return c === '' || TEAM_HEX.test(c);
      };
      // What the row's swatch shows: their own color, else their team's.
      $scope.teamsDriverSwatch = function (e) {
        var c = String($scope.teamsUi.colors[e.key] || '').trim();
        if (TEAM_HEX.test(c)) { return c; }
        var t = $scope.teamById($scope.teamsUi.teamOf[e.key]);
        return t && t.color ? t.color : 'transparent';
      };
      // The color dropdown on a driver's row: the palette, or back to the team's.
      $scope.teamsColorMenu = null;
      $scope.teamsColorMenuOpen = function (key) { return $scope.teamsColorMenu === key; };
      $scope.teamsToggleColorMenu = function (key) {
        $scope.teamsColorMenu = ($scope.teamsColorMenu === key) ? null : key;
        $scope.teamsOpenMenu = null;
        if ($scope.teamsColorMenu) { revealDropdown('.rm-teams .rm-layout-menu'); }
      };
      $scope.teamsPickDriverColor = function (e, c) {
        $scope.teamsUi.colors[e.key] = c || '';
        $scope.teamsColorMenu = null;
      };
      $scope.teamsNumberOk = function (e) { return /^[0-9]{0,3}$/.test(String($scope.teamsUi.numbers[e.key] || '')); };
      $scope.teamsDriverStallOk = function (e) { return stallOk($scope.teamsUi.stalls[e.key]); };
      $scope.teamsDriverSave = function (e) {
        if (!$scope.teamsNumberOk(e) || !$scope.teamsDriverStallOk(e) || !$scope.teamsDriverColorOk(e)) { return; }
        teamsSend({ op: 'entry', name: e.name, team: $scope.teamsUi.teamOf[e.key] || null,
                    number: String($scope.teamsUi.numbers[e.key] || ''),
                    stall: String($scope.teamsUi.stalls[e.key] || '').trim(),
                    color: String($scope.teamsUi.colors[e.key] || '').trim().toLowerCase() });
      };
      // The stall a driver gets from their team, for the row's placeholder.
      $scope.teamsTeamStall = function (e) {
        var t = $scope.teamById($scope.teamsUi.teamOf[e.key]);
        return t && t.stall ? String(t.stall) : '';
      };
      // A name typed in: for a driver who is not on the server or the roster.
      $scope.teamsAddDriver = function () {
        var name = ($scope.teamsUi.newName || '').trim();
        if (!name || name.length > 32) { return; }
        $scope.teamsUi.newName = '';
        if (teamsTyped.length < 50) { teamsTyped.push(name); }
        teamsRebuildDrivers();
      };
      // The team dropdown on a driver's row (one open at a time).
      $scope.teamsOpenMenu = null;
      $scope.teamsMenuOpen = function (key) { return $scope.teamsOpenMenu === key; };
      $scope.teamsToggleMenu = function (key) {
        $scope.teamsOpenMenu = ($scope.teamsOpenMenu === key) ? null : key;
        $scope.teamsColorMenu = null;
        if ($scope.teamsOpenMenu) { revealDropdown('.rm-teams .rm-layout-menu'); }
      };
      $scope.teamsPickTeam = function (e, t) {
        $scope.teamsUi.teamOf[e.key] = t ? t.id : null;
        $scope.teamsOpenMenu = null;
      };
      $scope.teamsTeamLabel = function (e) {
        var t = $scope.teamById($scope.teamsUi.teamOf[e.key]);
        return t ? t.short + ' · ' + t.name : 'No team';
      };

      // Places gained or lost since the lights. It sits alongside the gap rather
      // than in place of it: one says how the race has moved, the other how far
      // away it is.
      $scope.gridDelta = function (row) {
        if (!row || !row.gridPos || !row.position) { return ''; }
        if (row.status === 'dnf' || row.status === 'dsq') { return ''; }
        var d = row.gridPos - row.position;
        if (d === 0) { return ''; }
        return (d > 0 ? '+' : '') + d;
      };
      $scope.gridDeltaClass = function (row) {
        var d = $scope.gridDelta(row);
        if (!d) { return ''; }
        return d.charAt(0) === '+' ? 'rm-bc-gain' : 'rm-bc-loss';
      };
      // The lap the RACE is on, which is the leader's - the number a commentator
      // says out loud. Blank in qualifying, where there is no single lap count
      // the field shares.
      $scope.broadcastLap = function () {
        if (!$scope.raceOnBoard()) { return ''; }
        if ($scope.sessionKind === 'quali' || !$scope.bcRunning.length) { return ''; }
        var leader = $scope.bcRunning[0];
        if (!leader || !leader.currentLap) { return ''; }
        // Through the same two helpers the leaderboard counts on, so the number a
        // commentator reads out is the number on the board behind them. Saying
        // "lap 6 of 5" on stream is worse than saying it in a table.
        if ($scope.pacedRace() && leader.outLap) { return 'PACE'; }
        var total = $scope.raceLapTarget();
        var n = $scope.raceLapNumber(leader);
        return total ? (n + '/' + total) : String(n);
      };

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

      // ------------------------------------------------------------------
      // Bridge: LUA -> UI
      // ------------------------------------------------------------------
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
          if (typeof data.youSpectating === 'boolean') {
            $scope.spectating = data.youSpectating;
          }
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

      // ------------------------------------------------------------------
      // Dragging a gate to reorder the route
      // ------------------------------------------------------------------
      // MOUSE EVENTS, NOT HTML5 DRAG-AND-DROP: BeamNG's CEF never delivers the
      // drag events (nothing errors, nothing moves). Move and up listen on the
      // DOCUMENT so a drag leaving the list still ends; down is delegated because
      // ng-repeat rebuilds the rows. Lua's reorderCheckpoint does the rest.
      var dragFrom = null;

      function rowIndexOf(node) {
        while (node && node !== $element[0]) {
          if (node.hasAttribute && node.hasAttribute('data-wp-index')) {
            var n = parseInt(node.getAttribute('data-wp-index'), 10);
            return isNaN(n) ? null : n;
          }
          node = node.parentNode;
        }
        return null;
      }

      // The row under the pointer right now. elementFromPoint rather than
      // ev.target: the pointer is over whatever is being dragged past, and
      // during a drag the target is wherever the mouse went down.
      function rowIndexAt(x, y) {
        return rowIndexOf(document.elementFromPoint(x, y));
      }

      function onDragMove(ev) {
        if (dragFrom === null) { return; }
        // Stops the gesture selecting the row text as the pointer sweeps down
        // the list, which otherwise highlights half the editor blue.
        ev.preventDefault();
        var over = rowIndexAt(ev.clientX, ev.clientY);
        $scope.$evalAsync(function () { $scope.dragOverIndex = over; });
      }

      function onDragUp(ev) {
        if (dragFrom === null) { return; }
        var to = rowIndexAt(ev.clientX, ev.clientY);
        var from = dragFrom;
        dragFrom = null;
        document.removeEventListener('mousemove', onDragMove, true);
        document.removeEventListener('mouseup', onDragUp, true);
        $scope.$evalAsync(function () {
          $scope.dragOverIndex = null;
          // reorderCheckpoint is 1-based and moves the item AT `from` to
          // position `to`, which is exactly "dropped on that row".
          if (from !== null && to !== null && from !== to) {
            $scope.reorderCheckpoint(from + 1, to + 1);
          }
        });
      }

      function onDragDown(ev) {
        // The GRIP starts a drag, not the whole row: the row already has a click
        // that opens its size controls, and a row-wide drag would make opening
        // one a coin toss between the two.
        var onGrip = ev.target && ev.target.classList
          && ev.target.classList.contains('rm-editor-grip');
        if (!onGrip || ev.button !== 0) { return; }
        var idx = rowIndexOf(ev.target);
        if (idx === null) { return; }
        dragFrom = idx;
        ev.preventDefault();
        ev.stopPropagation();
        // Capture phase, so the drag owns the pointer even over controls inside
        // the rows it is passing across.
        document.addEventListener('mousemove', onDragMove, true);
        document.addEventListener('mouseup', onDragUp, true);
        $scope.$evalAsync(function () { $scope.dragOverIndex = idx; });
      }

      $scope.dragOverIndex = null;
      $element[0].addEventListener('mousedown', onDragDown);

      // ------------------------------------------------------------------
      // Branch gates (editor)
      // ------------------------------------------------------------------
      // One picker menu open at a time, so one key; a DOM dropdown (CEF).
      $scope.laneMenuOpen = function (key) { return $scope.laneUi.menu === key; };
      $scope.laneToggleMenu = function (key) {
        $scope.laneUi.menu = ($scope.laneUi.menu === key) ? null : key;
      };
      $scope.pickBranchSlot = function (s) {
        $scope.laneUi.menu = null;
        $scope.setBranchSlot(s);
      };
      $scope.pickGateSlot = function (index, s) {
        $scope.laneUi.menu = null;
        $scope.setBranchGateSlot(index, s);
      };
      $scope.pickFirstCheckpoint = function (s) {
        $scope.laneUi.menu = null;
        bngApi.engineLua('raceManager.setFirstCheckpoint(' + (parseInt(s, 10) || 1) + ')');
      };
      $scope.pickPitFirstCheckpoint = function (s) {
        $scope.laneUi.menu = null;
        bngApi.engineLua('raceManager.setPitFirstCheckpoint(' + (parseInt(s, 10) || 1) + ')');
      };
      // ------------------------------------------------------------------
      // Sectors (editor)
      // ------------------------------------------------------------------
      // A sector end as Lua reads it: the line is 0, and so is a number that
      // has become the last gate (the line moved onto it).
      function sectorKey(v) {
        v = parseInt(v, 10) || 0;
        return (v <= 0 || v >= $scope.routeWaypoints.length) ? 0 : v;
      }
      // In running order: a sector starts at the line or a checkpoint, and ends
      // at a checkpoint or the line.
      $scope.sectorStarts = function () {
        var out = [0];
        for (var i = 1; i < $scope.routeWaypoints.length; i++) { out.push(i); }
        return out;
      };
      $scope.sectorEnds = function () {
        var out = [];
        for (var i = 1; i < $scope.routeWaypoints.length; i++) { out.push(i); }
        out.push(0);
        return out;
      };
      // The line is a start/finish on a circuit, and on a stage the start at
      // one end and the finish at the other.
      $scope.sectorFromName = function (v) {
        if (sectorKey(v) === 0) { return $scope.pointToPoint ? 'Start' : 'Start/finish'; }
        return 'CP ' + sectorKey(v);
      };
      $scope.sectorToName = function (v) {
        if (sectorKey(v) === 0) { return $scope.pointToPoint ? 'Finish' : 'Start/finish'; }
        return 'CP ' + sectorKey(v);
      };
      $scope.sectorEmpty = function (sec) {
        return !!sec && sectorKey(sec.from) === sectorKey(sec.to);
      };
      $scope.sectorKeyOf = function (v) { return sectorKey(v); };
      $scope.addSector = function () {
        bngApi.engineLua('raceManager.addSector()');
      };
      $scope.removeSector = function (index) {
        bngApi.engineLua('raceManager.removeSector(' + (parseInt(index, 10) || 0) + ')');
      };
      // One end at a time; Lua leaves the other where it is.
      $scope.pickSectorEnd = function (index, which, v) {
        $scope.laneUi.menu = null;
        var n = parseInt(v, 10) || 0;
        bngApi.engineLua('raceManager.setSector(' + (parseInt(index, 10) || 0) + ', '
          + (which === 'from' ? n + ', nil' : 'nil, ' + n) + ')');
      };
      // What a row of the gate list says about sectors: the ones ending and
      // starting at that gate. `gate` is its number; the last one is the line.
      $scope.sectorBadge = function (gate) {
        if (!$scope.sectors.length) { return ''; }
        var key = sectorKey(gate === $scope.routeWaypoints.length ? 0 : gate);
        var ends = [], starts = [];
        for (var i = 0; i < $scope.sectors.length; i++) {
          var sec = $scope.sectors[i];
          if ($scope.sectorEmpty(sec)) { continue; }
          if (sectorKey(sec.to) === key) { ends.push('S' + (i + 1)); }
          if (sectorKey(sec.from) === key) { starts.push('S' + (i + 1)); }
        }
        var parts = [];
        if (ends.length) { parts.push(ends.join(', ') + ' ends'); }
        if (starts.length) { parts.push(starts.join(', ') + ' starts'); }
        return parts.join(' · ');
      };
      // The last gate is the line, and the picker offers it by that name.
      $scope.checkpointName = function (s) {
        return s === $scope.routeWaypoints.length ? 'Start/finish' : 'CP ' + s;
      };
      $scope.setBranchSlot = function (slot) {
        bngApi.engineLua('raceManager.setBranchSlot(' + (parseInt(slot, 10) || 1) + ')');
      };
      $scope.setBranchGateSlot = function (index, slot) {
        bngApi.engineLua('raceManager.setBranchGateSlot(' + index + ', '
          + (parseInt(slot, 10) || 1) + ')');
      };
      $scope.removeBranchGate = function (index) {
        bngApi.engineLua('raceManager.removeBranchGate(' + (parseInt(index, 10) || 0) + ')');
      };
      // Every checkpoint on the main route, so the pickers can offer them by number.
      $scope.routeSlots = function () {
        var out = [];
        for (var i = 1; i <= $scope.routeWaypoints.length; i++) { out.push(i); }
        return out;
      };
      // How many other ways there are through a checkpoint - drawn beside the main
      // gate in the route list, so an admin can see which corners are taken two ways.
      $scope.slotBranchCount = function (slot) {
        var n = 0;
        for (var i = 0; i < $scope.branches.length; i++) {
          if ($scope.branches[i].slot === slot) { n++; }
        }
        return n;
      };

      // ------------------------------------------------------------------
      // Taking things back, and building a grid without driving it
      // ------------------------------------------------------------------
      $scope.removeCheckpoint = function (i) {
        bngApi.engineLua('raceManager.removeCheckpoint(' + i + ')');
      };
      $scope.insertCheckpoint = function (i) {
        bngApi.engineLua('raceManager.insertCheckpoint(' + i + ')');
      };
      // The symbol for the NEXT marker placed (no index) or one already down.
      $scope.setMarkerKind = function (kind, index) {
        if (!kind) { return; }
        bngApi.engineLua('raceManager.setMarkerKind(' + luaStr(kind)
          + (index === undefined || index === null ? '' : ', ' + index) + ')');
      };
      $scope.markerLabelOf = function (kind) {
        return $scope.markerLabels[kind] || kind || '';
      };
      // What the next prop is (no index), or swap a placed one.
      $scope.setPropKind = function (kind, index) {
        if (!kind) { return; }
        $scope.laneUi.menu = null;
        bngApi.engineLua('raceManager.setPropKind(' + luaStr(kind)
          + (index === undefined || index === null ? '' : ', ' + index) + ')');
      };
      $scope.propLabelOf = function (kind) {
        return $scope.propLabels[kind] || kind || '';
      };
      $scope.setPropSolid = function (index, on) {
        bngApi.engineLua('raceManager.setPropSolid(' + index + ', ' + (on ? 'true' : 'false') + ')');
      };
      $scope.flipProp = function (index) {
        bngApi.engineLua('raceManager.flipProp(' + index + ')');
      };
      // The glyph the BUTTON shows. Deliberately not the same drawing as the
      // one on the board: this is a 12px label in a row of seven, and the
      // in-world symbol is line geometry sized to read at two hundred meters.
      $scope.markerGlyph = function (kind) {
        return ({ right: '→', left: '←', up: '↑', down: '↓',
                  uturn: '↰', splitRight: '⤴', splitLeft: '⤳', pit: 'P' })[kind] || '?';
      };

      $scope.reorderCheckpoint = function (from, to) {
        var list = $scope.editorWaypoints();
        if (to < 1 || to > list.length) { return; }
        bngApi.engineLua('raceManager.reorderCheckpoint(' + from + ', ' + to + ')');
      };
      // NOT generateGrid: that key is the Generate Grid button further down, and
      // the later definition wins.
      $scope.generateStartPositions = function () {
        var g = $scope.gridGen;
        bngApi.engineLua('raceManager.generateStartPositions('
          + (parseInt(g.count, 10) || 0) + ', '
          + (parseFloat(g.spacing) || 8) + ', ' + (parseFloat(g.stagger) || 6) + ', '
          + (parseInt(g.from, 10) || 0) + ', ' + (parseInt(g.width, 10) || 2) + ')');
      };
      $scope.pickGridAnchor = function (slot) {
        $scope.laneUi.menu = null;
        $scope.gridGen.from = slot;
      };
      $scope.gridAnchorLabel = function () {
        return $scope.gridGen.from ? ('Slot P' + $scope.gridGen.from) : 'My car';
      };
      // Dragged live, so it goes straight to the client Lua on every change: the
      // grid moves under the slider rather than after it.
      $scope.respaceGrid = function () {
        var g = $scope.gridGen;
        bngApi.engineLua('raceManager.respaceGrid(' + (parseFloat(g.spacing) || 8)
          + ', ' + (parseFloat(g.stagger) || 6) + ', ' + (parseInt(g.width, 10) || 2) + ')');
      };
      // How many rows the generated block comes out as, so the width slider says
      // what it is actually doing to the grid.
      $scope.gridRows = function () {
        var w = parseInt($scope.gridGen.width, 10) || 1;
        return Math.ceil((parseInt($scope.gridGen.count, 10) || 0) / w);
      };
      $scope.flipStartPositions = function () {
        var r = $scope.laneRange;
        bngApi.engineLua('raceManager.flipStartPositions(' + (parseInt(r.from, 10) || 1) + ', '
          + (parseInt(r.to, 10) || $scope.startPositions.length) + ')');
      };

      // Adjust a placed gate: stand the car on it, or move it to the car.
      $scope.previewCheckpoint = function (i) {
        bngApi.engineLua('raceManager.previewCheckpoint(' + i + ')');
      };
      $scope.moveCheckpoint = function (i) {
        bngApi.engineLua('raceManager.moveCheckpoint(' + i + ')');
      };

      // Start positions are placements, not gates: the width/height override
      // editor does not apply to them.
      $scope.editingGrid = function () { return $scope.editorTarget === 'start'; };

      // --- the arena's half of Place mode ---------------------------------
      // Which arena list the mouse edits; the SAME editorTarget (one Place mode).
      $scope.derbyPlaceTarget = function (target) {
        $scope.setEditorTarget(target);
      };
      $scope.derbyPlacing = function () {
        return $scope.editorTarget === 'derbyMarker'
            || $scope.editorTarget === 'derbyStart'
            || $scope.editorTarget === 'derbyCenter';
      };
      // Turning Place on from the arena panel has to pick a list as well, or
      // the mode comes up still pointed at the race track's checkpoints and the
      // first click moves a gate on another tab.
      $scope.toggleDerbyNudge = function () {
        if (!$scope.nudgeOn && !$scope.derbyPlacing()) {
          $scope.setEditorTarget($scope.derby.boundaryMode === 'rect'
            ? 'derbyCenter' : 'derbyMarker');
        }
        $scope.toggleNudge();
      };

      // ------------------------------------------------------------------
      // Regulation notices, forced spectating and vehicle rejections
      // ------------------------------------------------------------------
      // ONE QUEUE for everything transient. Notices RANK: a higher one preempts
      // and the displaced one waits; equal ranks queue in order. Presentation is
      // per kind in NOTICE_STYLE, so a new notification is one row. Long: this is
      // the primary channel (no chat app), read at speed.
      var NOTICE_DEFAULT = { rank: 0, flash: false, ms: 9000, color: 'gray' };
      var NOTICE_STYLE = {
        // Flags outrank everything and get the flag band in their own color
        // (`flash`: the band with the waving flag, not the panel). REPLACE:
        // only the latest flag is true.
        flag:     { rank: 40, flash: true,  ms: 4500, replace: true },
        // Being removed from the session, or having a car refused, is the other
        // class a driver cannot afford to miss.
        spectate: { rank: 30, flash: false, ms: 9000 },
        vehicle:  { rank: 30, flash: false, ms: 9000 },
        session:  { rank: 20, flash: false, ms: 9000 },
        // Out of resets gets the band, amber (about one car, not the session).
        resetsout: { rank: 25, flash: true, ms: 4500, color: 'amber' },
        // The band: the strip was nearly invisible over the road on a driver's
        // panel.
        fastest:  { rank: 10, flash: true,  ms: 4500, color: 'gold' },
        // Pit steps REPLACE each other (only the latest is true); above the
        // session notices.
        pit:      { rank: 22, flash: false, ms: 4000, replace: true },
        // Everything else (grid, joker, reset, ghost, finish, server) takes
        // NOTICE_DEFAULT. They are the running commentary.
      };
      function noticeStyle(kind) {
        var s = NOTICE_STYLE[kind] || NOTICE_DEFAULT;
        return {
          rank:   s.rank   !== undefined ? s.rank   : NOTICE_DEFAULT.rank,
          flash:  s.flash  !== undefined ? s.flash  : NOTICE_DEFAULT.flash,
          ms:     s.ms     !== undefined ? s.ms     : NOTICE_DEFAULT.ms,
          color: s.color !== undefined ? s.color : NOTICE_DEFAULT.color,
          replace: s.replace === true
        };
      }

      // How long a notice has to have been up before being preempted counts as
      // having been read. Under this it is requeued, over it is dropped.
      var NOTICE_MIN_SEEN = 700;
      var noticeTimer = null;
      var noticeQueue = [];

      function noticeClear() {
        if (noticeTimer) { clearTimeout(noticeTimer); noticeTimer = null; }
      }

      // Show the highest-ranked thing waiting, if anything is.
      function noticeAdvance() {
        noticeClear();
        if (!noticeQueue.length) { $scope.notice = null; return; }
        var best = 0;
        for (var i = 1; i < noticeQueue.length; i++) {
          if (noticeQueue[i].rank > noticeQueue[best].rank) { best = i; }
        }
        var next = noticeQueue.splice(best, 1)[0];
        next.shownAt = Date.now();
        $scope.notice = next;
        noticeTimer = setTimeout(function () {
          $scope.$evalAsync(noticeAdvance);
        }, next.ms);
      }

      // A cap (a spinning car floods resets): the OLDEST LOW-RANKED goes, never a
      // caution.
      var NOTICE_QUEUE_MAX = 8;
      function noticeTrim() {
        while (noticeQueue.length > NOTICE_QUEUE_MAX) {
          var worst = 0;
          for (var i = 1; i < noticeQueue.length; i++) {
            if (noticeQueue[i].rank < noticeQueue[worst].rank) { worst = i; }
          }
          noticeQueue.splice(worst, 1);
        }
      }

      // `color` is the notice's own, which a flag needs: every flag is kind
      // 'flag', and dropping this painted all of them the same gray.
      // `still`: shown as the strip even for a kind that flashes (GET READY,
      // which must not flash before the green does).
      function noticePush(kind, msg, sub, color, still) {
        var st = noticeStyle(kind);
        var item = { kind: kind, msg: msg, sub: sub || null, rank: st.rank,
                     flash: st.flash && !still, ms: st.ms, color: color || st.color };
        // A kind that replaces: drop anything of its kind still waiting, and if
        // one is up, take its place now rather than after it.
        if (st.replace) {
          noticeQueue = noticeQueue.filter(function (q) { return q.kind !== kind; });
          if ($scope.notice && $scope.notice.kind === kind) {
            noticeQueue.push(item);
            noticeAdvance();
            return;
          }
        }
        // Nothing showing: straight up.
        if (!$scope.notice) {
          noticeQueue.push(item);
          noticeAdvance();
          return;
        }
        // Outranks what is up: preempt it. The displaced notice is requeued ONLY
        // if not yet seen for MIN_SEEN, or a fastest lap replays after the flag.
        if (item.rank > $scope.notice.rank) {
          var seen = Date.now() - ($scope.notice.shownAt || 0);
          if (seen < NOTICE_MIN_SEEN) { noticeQueue.push($scope.notice); }
          noticeQueue.push(item);
          noticeTrim();
          noticeAdvance();
          return;
        }
        noticeQueue.push(item);
        noticeTrim();
      }
      // Reachable from the rest of the controller, and the only way in.
      $scope.pushNotice = noticePush;

      // THE FLAG BAND FOLDS SHUT before it goes. ng-if drops an element at once
      // ($animate is off in the game), and the band is in the flow, so the board
      // jumped up its height. A hold keeps the last value for BAND_OUT_MS with
      // `out` set (.rm-flagband-out folds it), then lets go. A new value inside
      // that window takes the band straight back.
      var BAND_OUT_MS = 200;
      function bandHold(apply) {
        var held = null;
        var timer = null;
        return function (v) {
          if (v) {
            if (timer) { clearTimeout(timer); timer = null; }
            held = v;
            apply(v, false);
            return;
          }
          if (!held || timer) { return; }
          apply(held, true);
          timer = setTimeout(function () {
            $scope.$evalAsync(function () {
              timer = null;
              held = null;
              apply(null, false);
            });
          }, BAND_OUT_MS);
        };
      }
      $scope.band = null;
      $scope.bandOut = false;
      $scope.$watch(function () {
        // Under the flash, the one band that stays: a place to give back.
        return $scope.notice && $scope.notice.flash ? $scope.notice : $scope.letByBand;
      }, bandHold(function (v, out) { $scope.band = v; $scope.bandOut = out; }));
      // The derby's warning band, from derbyWarning. A new object every frame
      // while it runs, which the hold takes as one band that is still up.
      $scope.derbyBand = null;
      $scope.derbyBandOut = false;
      $scope.$watch('derbyWarning', bandHold(function (v, out) {
        $scope.derbyBand = v;
        $scope.derbyBandOut = out;
      }));

      $scope.$on('RaceManagerNotice', function (event, data) {
        if (!data || !data.msg) { return; }
        $scope.$evalAsync(function () {
          noticePush(data.kind || 'info', data.msg, data.sub, data.color, data.still === true);
        });
      });

      // Reset ghosting countdown, pushed at ~10 Hz and interpolated. `blocked`:
      // time is up but a car is in the way, so "MOVE CLEAR" (no time limit).
      var ghostTicker = null;
      function stopGhostTicker() {
        if (ghostTicker) { clearInterval(ghostTicker); ghostTicker = null; }
      }
      $scope.$on('RaceManagerGhost', function (event, data) {
        $scope.$evalAsync(function () {
          if (!data || !data.active) {
            $scope.ghost = null;
            stopGhostTicker();
            return;
          }
          $scope.ghost = {
            left: data.left || 0,
            at: Date.now(),
            blocked: !!data.blocked,
            warn: !!data.warn
          };
          if (!ghostTicker) {
            ghostTicker = setInterval(function () {
              $scope.$evalAsync(function () {
                if (!$scope.ghost) { stopGhostTicker(); return; }
                if ($scope.ghost.blocked) { $scope.ghostLeft = 0; return; }
                var elapsed = (Date.now() - $scope.ghost.at) / 1000;
                $scope.ghostLeft = Math.max($scope.ghost.left - elapsed, 0);
              });
            }, 100);
          }
          $scope.ghostLeft = $scope.ghost.blocked ? 0 : $scope.ghost.left;
        });
      });
      $scope.$on('$destroy', stopGhostTicker);

      $scope.$on('RaceManagerSpectator', function (event, data) {
        $scope.$evalAsync(function () {
          $scope.carTaken = !!(data && data.spectating);
          $scope.spectatorReason = $scope.carTaken ? (data.reason || null) : null;
        });
      });

      // "Vehicle/Setup not allowed in this session." - stays until dismissed or
      // superseded, because it explains why the player has no car.
      var vehErrTimer = null;
      $scope.$on('RaceManagerVehicleError', function (event, data) {
        $scope.$evalAsync(function () {
          $scope.vehicleError = {
            message: (data && data.message) || 'Vehicle/Setup not allowed in this session.',
            detail: (data && data.detail) || ''
          };
          if (vehErrTimer) { clearTimeout(vehErrTimer); }
          vehErrTimer = setTimeout(function () {
            $scope.$evalAsync(function () { $scope.vehicleError = null; });
          }, 10000);
        });
      });

      $scope.dismissVehicleError = function () { $scope.vehicleError = null; };

      // Password change confirmed by the server - flash a short note in the
      // admin bar so the change is acknowledged even outside the editor panel.
      var pwMsgTimer = null;
      $scope.$on('RaceManagerPasswordChanged', function (event, data) {
        $scope.$evalAsync(function () {
          // WHICH password, because there are two of them now and "updated"
          // over the wrong one is worse than saying nothing.
          var which = (data && data.role === 'moderator')
            ? (data.cleared ? 'Moderator login turned off' : 'Moderator password updated')
            : 'Admin password updated';
          $scope.pwMsg = '✓ ' + which + (data && data.by ? ' by ' + data.by : '');
          if (pwMsgTimer) { clearTimeout(pwMsgTimer); }
          pwMsgTimer = setTimeout(function () {
            $scope.$evalAsync(function () { $scope.pwMsg = null; });
          }, 4000);
        });
      });

      // Admin auth result from the server (or an offline auto-grant). Success
      // reveals every admin/editor control; failure flags the login box.
      $scope.$on('RaceManagerAuth', function (event, data) {
        $scope.$evalAsync(function () {
          var ok = !!(data && data.success);
          // `restored`: handed back, not typed, so it cannot be a wrong password.
          var restored = !!(data && data.restored);
          // `lapsed`: the server refused a command as unauthenticated. Not a
          // wrong password, but the login comes to the admin.
          var lapsed = !!(data && data.lapsed);
          $scope.isAdmin = ok;
          // Absent means full admin, per isFullAdmin above. Cleared with the
          // flag so a rejected login cannot leave the last tier behind.
          $scope.adminRole = ok ? (data && data.role) || null : null;
          $scope.authError = !ok && !restored && !lapsed;
          var wait = Number(data && data.wait) || 0;
          $scope.authWait = $scope.authError && wait > 0
            ? (wait < 90 ? Math.ceil(wait) + ' seconds' : Math.ceil(wait / 60) + ' minutes') : null;
          if (!ok) { $scope.defaultPassword = null; $scope.rev = null; }
          if (lapsed) { $scope.showLogin = true; }
          if (ok) {
            $scope.authUi.password = '';
            $scope.showLogin = false;
            $scope.loginPinned = false;
          }
          // Admin status gates the editor, so the Lua-side flag moves with it.
          pushEditorOpen();
          // Logging in with the Admin tab already open changes no tab, so the
          // map list would never be asked for.
          if (ok && $scope.adminTab === 'admin') {
            bngApi.engineLua('raceManager.mapRequest()');
          }
        });
      });

      // The Lua encoder writes an EMPTY table as {}: normalize to an array.
      function toArray(v) {
        if (Array.isArray(v)) { return v; }
        if (v && typeof v === 'object') {
          return Object.keys(v).map(function (k) { return v[k]; });
        }
        return [];
      }

      // THE GARAGE LIST, sent on its own when it changes rather than with every
      // state push. `seq` drops a list that arrives after a newer one: a
      // broadcast and a reply to one client are not ordered against each other.
      var garageRev = { boot: null, seq: -1 };
      function applyGarage(data) {
        $scope.garage = toArray(data.garage);
        // Derived here, not per digest (it allocates). Only rows with a stored
        // car (`spawn`); a press names its row by INDEX and the car is fetched
        // then.
        $scope.garageSpawnable = [];
        for (var gsi = 0; gsi < $scope.garage.length; gsi++) {
          if (!$scope.garage[gsi]) { continue; }
          // On EVERY row: the admin's Garage tab Take button needs it too.
          $scope.garage[gsi].index = gsi + 1;     // Lua counts from one
          if ($scope.garage[gsi].spawn) {
            $scope.garageSpawnable.push($scope.garage[gsi]);
          }
        }
        // Seeded from the server, except a box being edited (debounced).
        for (var gi = 0; gi < $scope.garage.length; gi++) {
          var srv = $scope.garage[gi].class || '';
          if ($scope.garageClassUi.input[gi] === undefined) {
            $scope.garageClassUi.input[gi] = srv;
          }
        }
        $scope.garageClassUi.input.length = $scope.garage.length;
        $scope.garageEnforce = !!data.garageEnforce;
        if (data.garageMode === 'model' || data.garageMode === 'parts'
            || data.garageMode === 'strict') {
          $scope.garageMode = data.garageMode;
        }
        $scope.garageSets = toArray(data.garageSets);
        // A set deleted (or renamed) elsewhere must not stay selected, or
        // Load and Delete point at a file that is gone.
        if ($scope.garageSetUi.selected
            && $scope.garageSets.indexOf($scope.garageSetUi.selected) === -1) {
          $scope.garageSetUi.selected = '';
        }
      }
      $scope.$on('RaceManagerGarage', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          if (data.boot === garageRev.boot && data.seq < garageRev.seq) { return; }
          garageRev.boot = data.boot;
          garageRev.seq = data.seq;
          applyGarage(data);
        });
      });

      $scope.$on('RaceManagerLayouts', function (event, data) {
        if (!data) {
          console.warn('[PhoenixRM] RaceManagerLayouts event with no data');
          return;
        }
        $scope.$evalAsync(function () {
          $scope.layouts = toArray(data.layouts);
          $scope.layouts.forEach(function (l) { l.checkpoints = toArray(l.checkpoints); });
          $scope.layoutMap = data.map || '';
          console.log('[PhoenixRM] Layout list received: ' + $scope.layouts.length
            + ' layout(s) for map "' + $scope.layoutMap + '"');
          // Keep the selection if the layout still exists after a refresh.
          if (!Array.isArray($scope.layouts)) { $scope.layouts = []; }
          var stillThere = $scope.layouts.some(function (l) {
            return l.name === $scope.layoutUi.selected;
          });
          if (!stillThere) { $scope.layoutUi.selected = ''; }
          // Nothing to pick from -> make sure the menu isn't left hanging open.
          if (!$scope.layouts.length) { $scope.layoutDropdownOpen = false; }
          rebuildLayoutMenu();
          schedulePreview();
        });
      });

      // ------------------------------------------------------------------
      // DEMO DERBY bridge + commands (isolated from the racing handlers)
      // ------------------------------------------------------------------
      $scope.$on('RaceManagerCup', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          $scope.cup.enabled = !!data.cupEnabled;
          // Paused is not the same as absent: see cupExists on the server.
          $scope.cup.exists = !!data.cupExists;
          $scope.cup.name = data.cupName || '';
          $scope.cup.round = data.round || 0;
          $scope.cup.preset = data.preset || 'custom';
          $scope.cup.derbyPreset = data.derbyPreset || 'custom';
          $scope.cup.dragPreset = data.dragPreset || 'custom';
          $scope.cup.racePoints = toArray(data.racePoints);
          $scope.cup.derbyPoints = toArray(data.derbyPoints);
          $scope.cup.dragPoints = toArray(data.dragPoints);
          $scope.cup.qualiPoints = toArray(data.qualiPoints);
          $scope.cup.presets = toArray(data.presets);
          $scope.cup.bonuses = toArray(data.bonuses);
          $scope.cup.standings = toArray(data.standings);
          $scope.cup.roster = toArray(data.roster);
          $scope.cup.connected = toArray(data.connected);
          // entryId -> bound pid, so a standings row can hand the camera a car.
          var pidOf = {};
          for (var ci = 0; ci < $scope.cup.connected.length; ci++) {
            var conn = $scope.cup.connected[ci];
            if (conn && conn.entryId !== undefined && conn.entryId !== null
                && conn.pid !== undefined && conn.pid !== null) {
              pidOf[conn.entryId] = conn.pid;
            }
          }
          $scope.cupPidOf = pidOf;
          $scope.cup.pendingQuali = data.pendingQuali || 0;
          $scope.cup.fastestLapRequiresFinish = data.fastestLapRequiresFinish !== false;
          $scope.cup.dnfScoring = data.dnfScoring || 'none';
          // Re-seed the edit fields, skipping anything mid-edit. A broadcast
          // arriving between two keystrokes must not wipe a table being typed -
          // the same rule the derby config inputs follow.
          cupSeedEditors();
        });
      });

      $scope.$on('RaceManagerDerby', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          var derbyWas = $scope.derby.phase;
          $scope.derby.phase = data.derbyPhase || 'idle';
          if (derbyWas !== $scope.derby.phase) { menuSessionEdge(); }
          $scope.derby.entrants = data.entrants || 0;
          $scope.derby.time = data.derbyTime || 0;
          $scope.derby.winner = data.winner || null;
          $scope.derby.hitsOn = data.hitsOn === true;
          $scope.derby.byPoints = data.byPoints === true;
          $scope.derby.lethal = data.lethal || null;
          // Absent once the arena is edited: it is no saved arena then.
          $scope.loadedArena = data.arena || '';
          $scope.derby.boundary = toArray(data.boundary);
          $scope.derby.startPositions = toArray(data.startPositions);
          $scope.derby.boundaryCount = $scope.derby.boundary.length;
          $scope.derby.startCount = $scope.derby.startPositions.length;
          $scope.derby.players = toArray(data.players);
          if ($scope.derby.phase !== 'forming' && $scope.readyUi.confirm === 'derby') {
            $scope.readyUi.confirm = null;
          }
          $scope.derby.boundaryMode = data.boundaryMode === 'rect' ? 'rect' : 'polygon';
          $scope.derby.shape = (data.shape && typeof data.shape === 'object')
            ? data.shape : null;
          if (typeof data.wallHeight === 'number') {
            $scope.derby.wallHeight = data.wallHeight;
          }
          if (typeof data.wallDepth === 'number') {
            $scope.derby.wallDepth = data.wallDepth;
          }
          syncRectUi();
          // Keep the edit controls on an entry that exists; a live derby closes
          // them.
          syncDerbySelection();
          if (typeof data.maxResets === 'number') { $scope.derby.maxResets = data.maxResets; }
          // The RULE in force, which is what decides whether the Lives column is
          // worth a place on the board. Distinct from derbyUi.lives, which is
          // what the admin is typing and may not have applied yet.
          if (typeof data.lives === 'number') { $scope.derby.lives = data.lives; }
          if (typeof data.oobLimit === 'number' && $scope.derby.phase !== 'running') {
            if (derbyCfgSeen.oob === null || Number($scope.derbyUi.oob) === derbyCfgSeen.oob) {
              $scope.derbyUi.oob = data.oobLimit;
            }
            derbyCfgSeen.oob = data.oobLimit;
          }
          if (typeof data.lives === 'number' && $scope.derby.phase !== 'running') {
            if (derbyCfgSeen.lives === null || Number($scope.derbyUi.lives) === derbyCfgSeen.lives) {
              $scope.derbyUi.lives = data.lives;
            }
            derbyCfgSeen.lives = data.lives;
          }
          if (typeof data.demoLimit === 'number' && $scope.derby.phase !== 'running') {
            if (derbyCfgSeen.demo === null || Number($scope.derbyUi.demo) === derbyCfgSeen.demo) {
              $scope.derbyUi.demo = data.demoLimit;
            }
            derbyCfgSeen.demo = data.demoLimit;
          }
          if (data.derbyMode === 'lms' || data.derbyMode === 'dm') { $scope.derby.mode = data.derbyMode; }
          if ((data.derbyMode === 'lms' || data.derbyMode === 'dm')
              && $scope.derby.phase !== 'running') {
            $scope.derbyUi.mode = data.derbyMode;
          }
          if (typeof data.maxResets === 'number' && $scope.derby.phase !== 'running') {
            if (derbyCfgSeen.resets === null || Number($scope.derbyUi.resets) === derbyCfgSeen.resets) {
              $scope.derbyUi.resets = data.maxResets;
            }
            derbyCfgSeen.resets = data.maxResets;
          }
          if ($scope.derby.phase !== 'running') { $scope.derbyWarning = null; }
          bcDerby();
        });
      });

      // Client-local Hide/Show toggle for the boundary + derby grid visuals.
      $scope.$on('RaceManagerDerbyVisual', function (event, data) {
        $scope.$evalAsync(function () {
          $scope.derby.visualize = !(data && data.visualize === false);
        });
      });

      // The derby's warning band, pushed every frame by the client Lua while a
      // countdown is active; { oob: null, stopped: null } clears it.
      $scope.$on('RaceManagerDerbyWarning', function (event, data) {
        $scope.$evalAsync(function () {
          if (data && typeof data.oob === 'number' && data.oob > 0) {
            $scope.derbyWarning = { type: 'oob', remaining: data.oob };
          } else if (data && typeof data.stopped === 'number' && data.stopped > 0) {
            $scope.derbyWarning = { type: 'stopped', remaining: data.stopped };
          } else {
            $scope.derbyWarning = null;
          }
        });
      });

      $scope.derbyStatusLabel = function (p) {
        if (p.status === 'winner') { return 'WINNER'; }
        // Forming up under the ready check: who is on their slot.
        if ($scope.readyCheck && $scope.derby.phase === 'forming') {
          return p.ready === false ? 'Not Ready' : 'Ready';
        }
        if (p.status === 'alive') {
          return $scope.derby.byPoints && $scope.derby.phase === 'finished' ? 'Survived' : 'In Arena';
        }
        if (p.takenBy) { return 'Taken out by ' + p.takenBy; }
        return p.reason || 'Eliminated';
      };

      $scope.formatDerbyTime = function (t) {
        if (t === null || t === undefined) { return '-'; }
        var m = Math.floor(t / 60);
        var s = Math.floor(t % 60);
        return m + ':' + pad2(s);
      };

      // Only worth a column when the derby is actually running lives. At 1 the
      // column would read "1" for everyone alive and tell nobody anything.
      $scope.derbyLivesOn = function () {
        return Number($scope.derby.lives) > 1;
      };

      // Applied as changed (debounced in the markup); the server refuses all of
      // it while a derby is active.
      $scope.derbyApplyConfig = function () {
        var oob = parseFloat($scope.derbyUi.oob);
        var demo = parseFloat($scope.derbyUi.demo);
        if (!isFinite(oob) || oob <= 0 || !isFinite(demo) || demo <= 0) { return; }
        // Resets are blocked for a derby; 0 is still sent so an older server
        // allows none rather than its unlimited default.
        var resets = 0;
        // Lives floor at 1: nought lives would knock the whole field out on the
        // first stopped timer, which is not a derby.
        var lives = parseInt($scope.derbyUi.lives, 10);
        if (isNaN(lives) || lives < 1) { lives = 1; }
        bngApi.engineLua('raceManager.derbySetConfig(' + oob + ', ' + demo + ', '
          + resets + ', ' + lives + ', ' + luaStr($scope.derbyUi.mode || 'lms') + ')');
      };

      // ----------------------------------------------------------------
      // DRAG RACING: broadcasts in, commands out
      // ----------------------------------------------------------------
      // Overwrite an input only while it still shows the last server value
      // `seen` (eight inputs, hence the helper).
      function dragSeed(key, uiKey, value) {
        if (value === undefined || value === null) { return; }
        if (dragCfgSeen[key] === null || $scope.dragUi[uiKey] === dragCfgSeen[key]
            || Number($scope.dragUi[uiKey]) === dragCfgSeen[key]) {
          $scope.dragUi[uiKey] = value;
        }
        dragCfgSeen[key] = value;
      }

      $scope.$on('RaceManagerDrag', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          var d = $scope.drag;
          // Absent is not empty: a lane report leaves the ladder, entrants and
          // rules out, so only fields that arrived are written.
          function take(key, target, fallback) {
            if (data[key] === undefined || data[key] === null) { return; }
            d[target || key] = data[key];
            if (fallback !== undefined && d[target || key] === null) {
              d[target || key] = fallback;
            }
          }
          d.phase = data.dragPhase || 'idle';
          if (d.phase !== 'staging' && $scope.readyUi.confirm === 'drag') {
            $scope.readyUi.confirm = null;
          }
          take('format'); take('lanes'); take('advance'); take('cut');
          take('roundLimit'); take('tree'); take('seed'); take('timeout');
          take('stripLanes'); take('stripGates');
          take('round'); take('roundLabel'); take('roundSide');
          take('roundCount'); take('passIndex'); take('passCount');
          if (data.practice !== undefined) { d.practice = data.practice === true; }
          if (data.stageMode !== undefined) { d.stageMode = data.stageMode; }
          if (data.autoStart !== undefined) { d.autoStart = data.autoStart === true; }
          if (data.stageWait !== undefined) { d.stageWait = data.stageWait; }
          if (data.dialIn !== undefined) { d.dialIn = data.dialIn === true; }
          if (data.breakout !== undefined) { d.breakout = data.breakout !== false; }
          if (data.repair !== undefined) { d.repair = data.repair !== false; }
          if (data.refuel !== undefined) { d.refuel = data.refuel !== false; }
          // Ladder, field, finishing order and `champion` only arrive on a full
          // broadcast; absence must not clear the winner mid-pass.
          if (data.entrants !== undefined) {
            d.entrants = toArray(data.entrants);
            d.board = toArray(data.board);
            d.finishOrder = toArray(data.finishOrder);
            d.champion = data.champion || null;
          }
          d.current = (data.current && typeof data.current === 'object')
            ? data.current : null;
          // Rules re-seed only while the strip is empty (the server refuses
          // mid-pass changes anyway).
          if (!$scope.dragActive()) {
            dragSeed('format', 'format', data.format);
            dragSeed('lanes', 'lanes', data.lanes);
            dragSeed('advance', 'advance', data.advance);
            dragSeed('cut', 'cut', data.cut);
            dragSeed('rounds', 'rounds', data.roundLimit);
            dragSeed('tree', 'tree', data.tree);
            dragSeed('seed', 'seed', data.seed);
            dragSeed('timeout', 'timeout', data.timeout);
            $scope.dragUi.dialIn = d.dialIn;
            $scope.dragUi.breakout = d.breakout;
            $scope.dragUi.stageMode = d.stageMode;
            $scope.dragUi.autoStart = d.autoStart;
            $scope.dragUi.repair = d.repair;
            $scope.dragUi.refuel = d.refuel;
            dragSeed('stageWait', 'stageWait', data.stageWait);
          }
          // The dial box follows this driver's own entry, so somebody who set
          // one on a previous evening sees it rather than an empty field.
          var me = $scope.dragMyEntry();
          if (me && me.dial != null && $scope.dragUi.dial === '') {
            $scope.dragUi.dial = me.dial;
          }
          buildBoardDrag();
        });
      });

      // The lights, pushed by the Lua module as they change.
      $scope.$on('RaceManagerDragTree', function (event, data) {
        $scope.$evalAsync(function () {
          $scope.dragLight.stage = (data && data.stage) || 'off';
          $scope.dragLight.lane  = data && data.lane;
          $scope.dragLight.delay = (data && data.delay) || 0;
          $scope.dragLight.dial  = data && data.dial;
          $scope.dragLight.prestaged = !!(data && data.prestaged);
          $scope.dragLight.staged    = !!(data && data.staged);
          $scope.dragLight.rollup    = !!(data && data.rollup);
        });
      });

      // This driver's own numbers, the moment they have them.
      $scope.$on('RaceManagerDragRun', function (event, data) {
        $scope.$evalAsync(function () {
          // `clear` (slip expired) and `aborted` (waved off) both mean no run to
          // show.
          if (!data || data.clear || data.aborted) {
            $scope.dragLast = { rt: null, et: null, speed: null, foul: false };
            return;
          }
          $scope.dragLast = { rt: data.rt, et: data.et, speed: data.speed,
                              foul: data.foul === true };
          // A solo practice pass goes on the practice list, as a lap does. A
          // pass with no time still gets a row: the driver ran it.
          if (data.practice === true) {
            var et = (typeof data.et === 'number') ? data.et : null;
            if (et !== null && ($scope.practiceBest === null || et < $scope.practiceBest)) {
              $scope.practiceBest = et;
            }
            var prev = $scope.practiceLaps[0];
            $scope.practiceLaps.unshift({
              lap: data.pass || ($scope.practiceLaps.length + 1),
              time: et,
              delta: (et !== null && prev && typeof prev.time === 'number')
                ? et - prev.time : null,
              rt: (typeof data.rt === 'number') ? data.rt : null,
              speed: (typeof data.speed === 'number') ? data.speed : null,
              foul: data.foul === true
            });
            if ($scope.practiceLaps.length > 10) { $scope.practiceLaps.pop(); }
          }
        });
      });

      // --- what the panel asks about the ladder ---------------------------
      // Cars on the strip, from placement to the result hold: every mid-pass
      // rule is gated on this.
      $scope.dragActive = function () {
        var p = $scope.drag.phase;
        return p === 'staging' || p === 'tree' || p === 'running' || p === 'result';
      };
      // A ladder exists at all. Distinct from the above: between passes there
      // is a tournament running and nothing on the strip.
      $scope.dragLive = function () {
        return $scope.drag.phase !== 'idle';
      };
      // The drag board: an admin's by tab, a driver's while a ladder runs. Defers
      // to derbyBoardOnly (a live derby has cars in an arena now), and for a
      // driver to a live race session, as the derby board does: a ladder left
      // built between passes must not cover the race table.
      $scope.dragBoardOnly = function () {
        if ($scope.derbyBoardOnly()) { return false; }
        return $scope.isAdmin ? $scope.isMode('drag')
          : ($scope.dragLive() && !$scope.raceSessionLive());
      };
      // MY OWN ROW, marked by the Lua module before the board got here -- the
      // server sends one broadcast to everybody and cannot address it. Used for
      // the driver's own dial-in box and for highlighting them on the board.
      $scope.dragMyEntry = function () {
        var list = $scope.drag.entrants || [];
        for (var i = 0; i < list.length; i++) {
          if (list[i].you) { return list[i]; }
        }
        return null;
      };
      // A driver's own dial is locked only while their car is in the pass on the
      // strip: that is the one time the server refuses it (a head start already
      // handed out). Everybody waiting for a later pass can still change theirs.
      $scope.dragDialLocked = function () {
        if (!$scope.dragActive()) { return false; }
        var lanes = ($scope.drag.current && toArray($scope.drag.current.lanes)) || [];
        for (var i = 0; i < lanes.length; i++) {
          if (lanes[i] && lanes[i].you) { return true; }
        }
        return false;
      };
      var DRAG_PHASE_LABEL = {
        idle: 'No ladder', ready: 'Ready', staging: 'Staging',
        tree: 'Tree', running: 'On the strip', result: 'Result',
        complete: 'Complete'
      };
      $scope.dragPhaseLabel = function () {
        return DRAG_PHASE_LABEL[$scope.drag.phase] || $scope.drag.phase;
      };
      // Three decimals, because the third one decides passes. A missing number
      // is a dash rather than a zero somebody will read as a very good run.
      $scope.dragET = function (t) {
        return (t === null || t === undefined) ? '--' : Number(t).toFixed(3);
      };
      $scope.dragMPH = function (v) {
        return (v === null || v === undefined) ? '--' : Number(v).toFixed(1);
      };
      $scope.dragLaneNote = function (lane) {
        if (!lane) { return ''; }
        if ($scope.drag.phase === 'staging' && lane.ready === false) { return 'Not ready'; }
        if (lane.foul) { return 'RED'; }
        if (lane.brokeOut) { return 'BREAKOUT'; }
        if (lane.dnf) { return 'DNF'; }
        return '';
      };
      $scope.dragEntrantStatus = function (e) {
        if (!e) { return ''; }
        if (e.status === 'champion') { return 'WINNER'; }
        if (e.status === 'withdrawn') { return 'Withdrawn'; }
        if (e.status === 'out') {
          return 'Out' + (e.outRound ? ' (R' + e.outRound + ')' : '');
        }
        if (!e.online) { return 'Offline'; }
        return 'In';
      };
      // The board: a finished ladder in finishing order, a running one with the
      // drivers still in first.
      $scope.dragStandings = function () {
        var list = ($scope.drag.entrants || []).slice();
        var points = $scope.drag.format === 'points';
        list.sort(function (a, b) {
          if (points) {
            if (a.points !== b.points) { return b.points - a.points; }
          } else {
            var ao = a.status === 'out' ? (a.outRound || 0) : Infinity;
            var bo = b.status === 'out' ? (b.outRound || 0) : Infinity;
            if (ao !== bo) { return bo - ao; }
            if (a.wins !== b.wins) { return b.wins - a.wins; }
          }
          var ae = a.bestET == null ? Infinity : a.bestET;
          var be = b.bestET == null ? Infinity : b.bestET;
          if (ae !== be) { return ae - be; }
          return a.seed - b.seed;
        });
        return list;
      };

      // --- the broadcast board's ladder -----------------------------------
      // A ladder takes the spectator's board as a derby does: the pass on the
      // strip, the bracket, the standings. The feed's `show` (feedmodes.lua
      // F.show) switches with it. A decided ladder stays until it is cleared,
      // as on the driver's board; only the feed gives way to a race run after.
      $scope.dragOnBoard = function () {
        return !$scope.derbyOnBoard() && $scope.dragLive() && !$scope.raceSessionLive();
      };
      // The race view's readouts: neither mode on the board.
      $scope.raceOnBoard = function () {
        return !$scope.bcDerbyOnBoard() && !$scope.dragOnBoard();
      };
      // A settled lane's word on the board: the ruling, else who went through.
      $scope.bcLaneResult = function (ln) {
        var note = $scope.dragLaneNote(ln);
        if (note || !ln) { return note; }
        if (ln.pos === 1) { return 'WIN'; }
        return ln.through ? 'THROUGH' : '';
      };
      // Built once per drag broadcast, not per digest: ng-repeat over fresh
      // arrays never settles.
      $scope.bcDrag = { w: [], l: [], champion: null, low: null, still: 0, total: 0 };
      // The rounds still to come in a single-elimination ladder, as the server
      // will draw them (drag.lua roundLabel: survivors that fit one pass run the
      // final), so the bracket reads to the end. Seeds are not known yet.
      function dragProjected(d, last, drawn) {
        if (d.format !== 'single' || d.phase === 'complete' || !last || last.passes.length <= 1) { return []; }
        var lanes = Math.max(2, d.lanes || 2), adv = Math.max(1, d.advance || 1);
        function through(size) { return size <= 1 ? 1 : Math.min(adv, size - 1); }
        var n = 0;
        last.passes.forEach(function (p) { n += p.bye ? 1 : through(p.lanes.length); });
        var out = [], k = drawn;
        while (n > 1 && out.length < 8) {
          k += 1;
          var count = n <= lanes ? 1 : Math.ceil(n / lanes), sizes = [], next = 0;
          for (var i = 0; i < count; i++) { sizes.push(Math.floor(n / count) + (i < n % count ? 1 : 0)); }
          sizes.forEach(function (s) { next += through(s); });
          out.push({ key: 't' + k, side: 'w', label: count === 1 ? 'Final' : (next <= lanes ? 'Semifinal' : 'Round ' + k),
            live: false, tbd: true, passes: sizes.map(function (s, j) {
              var empty = [];
              for (var e = 0; e < s; e++) { empty.push({ key: e + 1, seed: null, name: '' }); }
              return { key: j, live: false, done: false, bye: s === 1, tbd: true, lanes: empty };
            }) });
          if (count === 1) { break; }
          n = next;
        }
        return out;
      }
      function buildBoardDrag() {
        var d = $scope.drag, complete = d.phase === 'complete', points = d.format === 'points';
        if ($scope.dragLive()) { bcDerbyHeld = false; }
        var bySeed = {}, low = null, still = 0, entrants = toArray(d.entrants), champion = null;
        entrants.forEach(function (e) {
          if (e.seed !== null && e.seed !== undefined) { bySeed[e.seed] = e; }
          if (e.status === 'in' || e.status === 'champion') { still += 1; }
          if (e.status === 'champion') { champion = e; }
          if (e.bestET !== null && e.bestET !== undefined && (!low || e.bestET < low.bestET)) { low = e; }
        });
        var sides = { w: [], l: [] }, last = null, drawn = 0;
        toArray(d.board).forEach(function (r) {
          if (!r || !r.n) { return; }
          var side = r.side === 'l' ? 'l' : (r.side === 'f' ? 'f' : 'w');
          var live = !complete && r.n === d.round;
          var col = { key: side + r.n, side: side, label: r.label || ('Round ' + r.n), live: live, tbd: false,
            passes: toArray(r.passes).map(function (p, i) {
              var lanes = toArray(p.lanes);
              return { key: i, live: live && i + 1 === d.passIndex && !p.done, done: !!p.done, bye: !!p.bye,
                tbd: false, lanes: lanes.map(function (ln) {
                  var win = !!p.done && (points ? ln.pos === 1 : !!ln.through);
                  var who = bySeed[ln.seed];
                  return { key: ln.lane, seed: ln.seed, name: ln.name, id: who ? who.id : null, et: ln.et,
                    note: p.done ? $scope.dragLaneNote(ln) : '', win: win, lose: !!p.done && !win };
                }) };
            }) };
          sides[side === 'l' ? 'l' : 'w'].push(col);
          last = col;
          drawn += 1;
        });
        sides.w = sides.w.concat(dragProjected(d, last, drawn));
        $scope.bcDrag = { w: sides.w, l: sides.l, champion: champion || (d.champion ? { name: d.champion } : null),
          low: low, still: still, total: entrants.length };
        bracketLinesSoon();
      }
      // A lane on the strip, as a row the camera can be put on: the live pass
      // carries its player's id, a board lane only its seed.
      $scope.dragWatchLane = function (ln) {
        if (!ln) { return; }
        if (ln.id !== null && ln.id !== undefined) { $scope.watchDriver(ln); return; }
        var e = toArray($scope.drag.entrants).filter(function (x) { return x.seed === ln.seed; })[0];
        if (e) { $scope.watchDriver(e); }
      };
      // The tree on the board: the one this game shows, which a spectator gets
      // too (RM_DragTreeWatch). The ambers stay lit as they step down.
      $scope.bcAmber = function (i) {
        var m = /^amber([123])$/.exec($scope.dragLight.stage || '');
        return !!m && Number(m[1]) >= i;
      };
      // The bracket's lines, measured once the cards are drawn: each driver
      // from the pass they came through to the one they race next. The ladder
      // is seeded again every round, so they cross. DOM only, no digest; the
      // final also draws from the losers bracket.
      var SVG_NS = 'http://www.w3.org/2000/svg';
      var bracketTimer = null;
      function bracketLinesSoon() {
        if (bracketTimer) { return; }
        bracketTimer = setTimeout(function () { bracketTimer = null; drawBracketLines(); }, 0);
      }
      function drawBracketLines() {
        var inner = $element[0].querySelector('.rm-bc-bk-inner');
        var layer = inner && inner.querySelector('.rm-bc-bk-lines');
        if (!layer) { return; }
        while (layer.firstChild) { layer.removeChild(layer.firstChild); }
        if ($scope.drag.format === 'points') { return; }
        var base = inner.getBoundingClientRect();
        var svg = document.createElementNS(SVG_NS, 'svg');
        svg.setAttribute('width', String(Math.ceil(inner.scrollWidth)));
        svg.setAttribute('height', String(Math.ceil(inner.scrollHeight)));
        function r1(v) { return Math.round(v * 10) / 10; }
        function link(from, card, to, cls) {
          var a = card.getBoundingClientRect(), s = from.getBoundingClientRect(), b = to.getBoundingClientRect();
          var x1 = a.right - base.left, y1 = s.top + s.height / 2 - base.top;
          var x2 = b.left - base.left, y2 = b.top + b.height / 2 - base.top;
          var mx = x1 + Math.max(6, (x2 - x1) / 2);
          var path = document.createElementNS(SVG_NS, 'path');
          if (cls) { path.setAttribute('class', cls); }
          path.setAttribute('d', 'M ' + r1(x1) + ' ' + r1(y1) + ' C ' + r1(mx) + ' ' + r1(y1) + ' '
            + r1(mx) + ' ' + r1(y2) + ' ' + r1(x2) + ' ' + r1(y2));
          svg.appendChild(path);
        }
        function closest(node, cls) {
          while (node && node !== inner && !(node.classList && node.classList.contains(cls))) { node = node.parentNode; }
          return node && node !== inner ? node : null;
        }
        // [data-side]: the winner's column is a column too, but not a round.
        var cols = Array.prototype.slice.call(inner.querySelectorAll('.rm-bc-bk-col[data-side]'));
        var lastL = null, prev = { w: null, l: null };
        cols.forEach(function (c) { if (c.getAttribute('data-side') === 'l') { lastL = c; } });
        cols.forEach(function (col) {
          var side = col.getAttribute('data-side'), row = side === 'l' ? 'l' : 'w';
          var from = side === 'f' ? [prev.w, lastL] : [prev[row]];
          if (col.classList.contains('rm-bc-bk-tbd') && prev[row]) {
            var was = prev[row].querySelectorAll('.rm-bc-match'), now = col.querySelectorAll('.rm-bc-match');
            for (var i = 0; i < was.length && now.length; i++) {
              link(was[i], was[i], now[Math.min(now.length - 1, Math.floor(i * now.length / was.length))], 'rm-bc-bk-tbdline');
            }
          }
          // The lane they went through from first: a grand final's
          // loser-bracket driver also has the winners-bracket pass they lost.
          Array.prototype.forEach.call(col.querySelectorAll('.rm-bc-mlane[data-seed]'), function (ln) {
            var seed = ln.getAttribute('data-seed');
            if (!seed) { return; }
            var picks = ['.rm-bc-mlane-win[data-seed="' + seed + '"]', '.rm-bc-mlane[data-seed="' + seed + '"]'];
            for (var q = 0; q < picks.length; q++) {
              for (var k = 0; k < from.length; k++) {
                var src = from[k] && from[k].querySelector(picks[q]);
                if (src) {
                  var card = closest(ln, 'rm-bc-match');
                  link(src, closest(src, 'rm-bc-match'), card, card && card.classList.contains('rm-bc-match-live') ? 'rm-bc-bk-live' : null);
                  return;
                }
              }
            }
          });
          prev[row] = col;
        });
        var champ = inner.querySelector('.rm-bc-champ');
        var won = champ && prev.w ? prev.w.querySelector('.rm-bc-mlane-win') : null;
        if (won) { link(won, closest(won, 'rm-bc-match'), champ, 'rm-bc-bk-live'); }
        if (svg.firstChild) { layer.appendChild(svg); }
      }
      // The board coming up, or its view changing, draws them again.
      $scope.$watch(function () {
        return $scope.broadcastMode() && $scope.broadcastView('race') && $scope.dragOnBoard();
      }, function (on) { if (on) { bracketLinesSoon(); } });
      // Can a ladder be built at all? The strip has to exist first, and saying
      // WHY it cannot is the whole point of asking separately.
      $scope.dragStripReady = function () {
        return $scope.drag.stripGates >= 1 && $scope.drag.stripLanes >= 2;
      };
      // A practice pass needs ONE lane, not Build Ladder's two.
      $scope.dragStripTestable = function () {
        return $scope.drag.stripGates >= 1 && $scope.drag.stripLanes >= 1;
      };

      // --- commands -------------------------------------------------------
      $scope.dragApplyConfig = function () {
        var u = $scope.dragUi;
        var lanes = parseInt(u.lanes, 10);
        var advance = parseInt(u.advance, 10);
        if (isNaN(lanes) || lanes < 2) { lanes = 2; }
        if (isNaN(advance) || advance < 1) { advance = 1; }
        // Advancing everybody out of a pass is a round that narrows nothing.
        // The server clamps this too; doing it here as well means the box shows
        // the number that was actually applied.
        if (advance > lanes - 1) { advance = lanes - 1; u.advance = advance; }
        var cut = parseInt(u.cut, 10);
        var rounds = parseInt(u.rounds, 10);
        var timeout = parseInt(u.timeout, 10);
        if (isNaN(cut) || cut < 0) { cut = 0; }
        if (isNaN(rounds) || rounds < 1) { rounds = 1; }
        if (isNaN(timeout) || timeout < 10) { timeout = 10; }
        bngApi.engineLua('raceManager.dragSetConfig(' + luaStr(u.format || 'single')
          + ', ' + lanes + ', ' + advance + ', ' + cut + ', ' + rounds
          + ', ' + luaStr(u.tree || 'sportsman') + ', ' + luaStr(u.seed || 'random')
          + ', ' + (u.dialIn ? 'true' : 'false') + ', '
          + (u.breakout ? 'true' : 'false') + ', ' + timeout + ')');
      };
      // Applies at once: it changes which boxes are on screen (as derbySetMode).
      $scope.dragSetFormat = function (f) {
        if (f !== 'single' && f !== 'double' && f !== 'points') { return; }
        $scope.dragUi.format = f;
        $scope.dragApplyConfig();
      };
      $scope.dragSetTree = function (t) {
        if (t !== 'pro' && t !== 'sportsman') { return; }
        $scope.dragUi.tree = t;
        $scope.dragApplyConfig();
      };
      $scope.dragSetSeed = function (sd) {
        if (sd !== 'random' && sd !== 'order' && sd !== 'quali') { return; }
        $scope.dragUi.seed = sd;
        $scope.dragApplyConfig();
      };
      // The start procedure, applied on the press for the same reason.
      $scope.dragApplyStaging = function () {
        var wait = parseInt($scope.dragUi.stageWait, 10);
        if (isNaN(wait) || wait < 5) { wait = 5; }
        bngApi.engineLua('raceManager.dragSetStaging('
          + luaStr($scope.dragUi.stageMode || 'rollup') + ', '
          + ($scope.dragUi.autoStart ? 'true' : 'false') + ', ' + wait + ')');
      };
      $scope.dragSetStageMode = function (m) {
        if (m !== 'hold' && m !== 'rollup') { return; }
        $scope.dragUi.stageMode = m;
        $scope.dragApplyStaging();
      };
      $scope.dragToggleAutoStart = function () {
        $scope.dragUi.autoStart = !$scope.dragUi.autoStart;
        $scope.dragApplyStaging();
      };
      // Repair and refuel when a car is put on the strip, applied on the press.
      $scope.dragApplyService = function () {
        bngApi.engineLua('raceManager.dragSetService('
          + ($scope.dragUi.repair ? 'true' : 'false') + ', '
          + ($scope.dragUi.refuel ? 'true' : 'false') + ')');
      };
      $scope.dragToggleRepair = function () {
        $scope.dragUi.repair = !$scope.dragUi.repair;
        $scope.dragApplyService();
      };
      $scope.dragToggleRefuel = function () {
        $scope.dragUi.refuel = !$scope.dragUi.refuel;
        $scope.dragApplyService();
      };
      // How many lanes are in the beams, for the header. Under roll-up this is
      // the one number an admin watches between pressing Stage and the tree.
      $scope.dragStagedCount = function () {
        var lanes = ($scope.drag.current && $scope.drag.current.lanes) || [];
        var n = 0;
        for (var i = 0; i < lanes.length; i++) { if (lanes[i].staged) { n++; } }
        return n;
      };
      $scope.dragToggleDialIn = function () {
        $scope.dragUi.dialIn = !$scope.dragUi.dialIn;
        $scope.dragApplyConfig();
      };
      $scope.dragToggleBreakout = function () {
        $scope.dragUi.breakout = !$scope.dragUi.breakout;
        $scope.dragApplyConfig();
      };
      $scope.dragBuild = function () {
        bngApi.engineLua('raceManager.dragBuild()');
      };
      $scope.dragClearLadder = function () {
        bngApi.engineLua('raceManager.dragClear()');
      };
      $scope.dragStage = function () {
        bngApi.engineLua('raceManager.dragStage()');
      };
      // THE DRAG GRID: the strip's start positions past the lanes, one group of
      // `lanes` spots per pass. How many whole passes fit, the lanes included.
      $scope.dragGridPasses = function () {
        var lanes = Number($scope.drag.lanes) || 2;
        return Math.floor((Number($scope.drag.stripLanes) || 0) / lanes);
      };
      $scope.dragGenerateGrid = function () {
        $scope.dragPick.seed = null;
        bngApi.engineLua('raceManager.dragGrid()');
      };
      // The live round's passes still to run, in running order, as the grid
      // spots they take: the next on the lanes, each after it one group back.
      // '' for a pass past the last spot, done, or in another round.
      $scope.dragGridLabel = function (r, idx) {
        if (!r || r.n !== $scope.drag.round || $scope.drag.practice) { return ''; }
        var lanes = Number($scope.drag.lanes) || 2;
        var passes = r.passes || [];
        var onStrip = $scope.dragActive();
        var k = 0;
        for (var i = 0; i < passes.length; i++) {
          if (passes[i].done) { continue; }
          if (i === idx) {
            var first = k * lanes + 1;
            if (first + lanes - 1 > (Number($scope.drag.stripLanes) || 0)) { return ''; }
            return (first === 1 ? (onStrip ? 'on the strip' : 'lanes ') : 'grid ')
              + (first === 1 && onStrip ? '' : (first + '-' + (first + lanes - 1)));
          }
          k++;
        }
        return '';
      };
      // Can this lane chip be re-paired? Admin, the live round, a pass still to
      // run and not the one on the strip.
      $scope.dragPickable = function (r, p) {
        if (!$scope.isAdmin || !r || !p || p.done || $scope.drag.practice) { return false; }
        var idx = (r.passes || []).indexOf(p);
        if (r.n !== $scope.drag.round) { return false; }
        var ph = $scope.drag.phase;
        if (ph === 'idle' || ph === 'complete') { return false; }
        return !($scope.dragActive() && idx + 1 === $scope.drag.passIndex);
      };
      // Out of running order: stage this pass of the live round next.
      $scope.dragStageable = function (r, p) {
        return $scope.isAdmin && !!r && !!p && !p.done && !$scope.drag.practice
          && r.n === $scope.drag.round && $scope.drag.phase === 'ready';
      };
      $scope.dragStagePass = function (idx) {
        $scope.dragPick.seed = null;
        bngApi.engineLua('raceManager.dragStage(' + ((Number(idx) || 0) + 1) + ')');
      };
      // Void a run pass and offer it again: between passes, any of the live
      // round's; during the result hold, the pass just run (the last pass of a
      // round draws the next one when the hold ends).
      $scope.dragRerunable = function (r, p, idx) {
        if (!$scope.isAdmin || !r || !p || !p.done || $scope.drag.practice) { return false; }
        if (r.n !== $scope.drag.round) { return false; }
        if ($scope.drag.phase === 'ready') { return true; }
        return $scope.drag.phase === 'result' && idx + 1 === $scope.drag.passIndex;
      };
      $scope.dragRerun = function (idx) {
        bngApi.engineLua('raceManager.dragRerun(' + ((Number(idx) || 0) + 1) + ')');
      };
      // Pick a driver, then the one they trade places with: same pass swaps
      // lanes, another pass swaps opponents. Picking the same chip again drops it.
      $scope.dragPickLane = function (r, p, ln) {
        if (!$scope.dragPickable(r, p) || !ln) { return; }
        var first = $scope.dragPick.seed;
        if (first === null || first === undefined) {
          $scope.dragPick.seed = ln.seed;
          return;
        }
        $scope.dragPick.seed = null;
        if (first === ln.seed) { return; }
        bngApi.engineLua('raceManager.dragSwap(' + (Number(first) || 0) + ', '
          + (Number(ln.seed) || 0) + ')');
      };
      // A warm-up pass: stages and holds in one press, times the run, scores
      // nothing. Works with one car, which is what makes the strip testable
      // before a field turns up.
      $scope.dragPractice = function () {
        bngApi.engineLua('raceManager.dragPractice()');
      };
      // Your last ET straight into the dial-in box (no transcription errors).
      $scope.dragDialFromLast = function () {
        if ($scope.dragLast.et == null) { return; }
        $scope.dragUi.dial = Number($scope.dragLast.et).toFixed(3);
        $scope.dragSetDial();
      };
      $scope.dragRunPass = function () {
        var c = $scope.dragReadyCount();
        if ($scope.dragReadyShown() && c.ready > 0 && c.ready < c.total) {
          $scope.readyUi.confirm = 'drag';
          return;
        }
        bngApi.engineLua('raceManager.dragRun()');
      };
      $scope.dragAbort = function () {
        bngApi.engineLua('raceManager.dragAbort()');
      };
      $scope.dragWithdraw = function (seed) {
        bngApi.engineLua('raceManager.dragWithdraw(' + (Number(seed) || 0) + ')');
      };
      // A driver declaring their own dial-in. One event; the server refuses the
      // admin form (a seed number) from anybody who is not one.
      $scope.dragSetDial = function () {
        var d = parseFloat($scope.dragUi.dial);
        if (!isFinite(d) || d <= 0) { return; }
        bngApi.engineLua('raceManager.dragSetDial(' + d + ')');
      };
      // ...and an admin setting one FOR somebody without the app. Two boxes, not
      // one per row: a row model is wiped by every broadcast.
      $scope.dragSetDialFor = function () {
        var seed = parseInt($scope.dragUi.dialSeed, 10);
        var d = parseFloat($scope.dragUi.dialFor);
        if (isNaN(seed) || seed < 1 || !isFinite(d) || d <= 0) { return; }
        bngApi.engineLua('raceManager.dragSetDial(' + d + ', ' + seed + ')');
      };

      // A mode applies at once: it changes which boxes are on screen. The server
      // forces lives to 1 in LMS; this is what DM would go back to.
      $scope.derbySetMode = function (mode) {
        if (mode !== 'lms' && mode !== 'dm') { return; }
        $scope.derbyUi.mode = mode;
        $scope.derbyApplyConfig();
      };
      $scope.derbyAddMarker = function () {
        bngApi.engineLua('raceManager.derbyAddMarker()');
      };
      $scope.derbyClearBoundary = function () {
        bngApi.engineLua('raceManager.derbyClearBoundary()');
      };

      // --- The rectangle editor ---------------------------------------------
      $scope.derbySetBoundaryMode = function (mode) {
        if ($scope.derbyActive()) { return; }
        bngApi.engineLua('raceManager.derbySetBoundaryMode("'
          + (mode === 'rect' ? 'rect' : 'polygon') + '")');
      };
      $scope.derbySetShapeCenter = function () {
        if ($scope.derbyActive()) { return; }
        bngApi.engineLua('raceManager.derbySetShapeCenter()');
      };
      // Every slider lands here. Lua takes nil for "leave this alone", so only
      // the fields that have a usable number are sent - and with Square linked,
      // width drives length as well.
      $scope.derbyApplyShape = function () {
        if ($scope.derbyActive()) { return; }
        var w = parseFloat($scope.rectUi.width);
        var l = $scope.rectUi.square ? w : parseFloat($scope.rectUi.length);
        var r = parseFloat($scope.rectUi.rot);
        var h = parseFloat($scope.rectUi.wall);
        if ($scope.rectUi.square && isFinite(w)) { $scope.rectUi.length = w; }
        bngApi.engineLua('raceManager.derbySetShape('
          + (isFinite(w) ? w : 'nil') + ', '
          + (isFinite(l) ? l : 'nil') + ', '
          + (isFinite(r) ? r : 'nil') + ', '
          + (isFinite(h) ? h : 'nil') + ')');
      };
      // Wall height and depth are their own call (they apply to a polygon arena
      // too; rectangle fields riding along would switch the mode).
      $scope.derbyApplyWallHeight = function () {
        if ($scope.derbyActive()) { return; }
        var h = parseFloat($scope.rectUi.wall);
        var d = parseFloat($scope.rectUi.wallDepth);
        if (!isFinite(h)) { return; }
        if (!isFinite(d)) { d = 1.5; }
        bngApi.engineLua('raceManager.derbySetShape(nil, nil, nil, '
          + h + ', ' + d + ')');
      };
      // Derby starting grid: drive to each slot and place it; slot 1 first.
      $scope.derbyAddStart = function () {
        bngApi.engineLua('raceManager.derbyAddStartPosition()');
      };
      $scope.derbyClearStarts = function () {
        bngApi.engineLua('raceManager.derbyClearStartPositions()');
      };

      // --- Editing one placed marker / start slot ----------------------------
      // Click a row to open its controls (Go / Move Here / X), again to close.
      // Each button is a request: the list redraws on the broadcast. No selection
      // once a derby is under way.
      function syncDerbySelection() {
        if ($scope.derbyActive()) {
          $scope.derbySelMarker = null;
          $scope.derbySelStart = null;
          return;
        }
        if ($scope.derbySelMarker > $scope.derby.boundary.length) {
          $scope.derbySelMarker = null;
        }
        if ($scope.derbySelStart > $scope.derby.startPositions.length) {
          $scope.derbySelStart = null;
        }
      }

      $scope.selectDerbyMarker = function (index) {
        if ($scope.derbyActive()) { return; }
        $scope.derbySelMarker = ($scope.derbySelMarker === index) ? null : index;
      };
      $scope.selectDerbyStart = function (index) {
        if ($scope.derbyActive()) { return; }
        $scope.derbySelStart = ($scope.derbySelStart === index) ? null : index;
      };

      $scope.derbyMoveMarker = function (index) {
        bngApi.engineLua('raceManager.derbyMoveMarker(' + index + ')');
      };
      $scope.derbyRemoveMarker = function (index) {
        bngApi.engineLua('raceManager.derbyRemoveMarker(' + index + ')');
      };
      $scope.derbyPreviewMarker = function (index) {
        bngApi.engineLua('raceManager.derbyPreviewMarker(' + index + ')');
      };
      $scope.derbyMoveStart = function (index) {
        bngApi.engineLua('raceManager.derbyMoveStartPosition(' + index + ')');
      };
      $scope.derbyRemoveStart = function (index) {
        bngApi.engineLua('raceManager.derbyRemoveStartPosition(' + index + ')');
      };
      $scope.derbyPreviewStart = function (index) {
        bngApi.engineLua('raceManager.derbyPreviewStartPosition(' + index + ')');
      };
      $scope.derbyToggleVisualize = function () {
        bngApi.engineLua('raceManager.derbyToggleVisualize()');
      };
      // A derby is under way from form-up: the field is held, the arena locked.
      $scope.derbyActive = function () {
        return $scope.derby.phase === 'forming'
          || $scope.derby.phase === 'countdown'
          || $scope.derby.phase === 'running';
      };
      $scope.derbyPhaseLabel = function () {
        switch ($scope.derby.phase) {
          case 'running':   return 'LIVE: ' + $scope.formatDerbyTime($scope.derby.time);
          case 'forming':   return 'Formed up: held';
          case 'countdown': return 'Countdown';
          case 'finished':  return 'Finished';
          default:          return 'Setup';
        }
      };
      $scope.derbyFormUp = function () {
        // Push the inputs first: once formed, the rules are locked.
        $scope.derbyApplyConfig();
        bngApi.engineLua('raceManager.derbyFormUp()');
      };


      $scope.derbyStart = function () {
        // No config push here - the rules were sent at Form Up and are locked
        // from that point, so this is purely "release the field".
        var c = $scope.derbyReadyCount();
        if ($scope.derbyReadyShown() && c.ready > 0 && c.ready < c.total) {
          $scope.readyUi.confirm = 'derby';
          return;
        }
        bngApi.engineLua('raceManager.derbyStart()');
      };
      $scope.derbyEnd = function () {
        bngApi.engineLua('raceManager.derbyEnd()');
      };

      // --- Derby arena layouts (mirrors the track layout workflow) --------
      $scope.$on('RaceManagerDerbyLayouts', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          $scope.derbyLayouts = toArray(data.layouts);
          $scope.derbyLayouts.forEach(function (l) { l.boundary = toArray(l.boundary); });
          $scope.derbyLayoutMap = data.map || '';
          var stillThere = $scope.derbyLayouts.some(function (l) {
            return l.name === $scope.derbyUi.selected;
          });
          if (!stillThere) { $scope.derbyUi.selected = ''; }
          if (!$scope.derbyLayouts.length) { $scope.derbyDropdownOpen = false; }
          rebuildLayoutMenu();
        });
      });

      // --- Saved arenas: the track layouts' three-way split, on the arena ---
      // The server replaces a same-named arena without asking, so Save As New
      // and Overwrite, as the track layouts have.

      // Case-insensitive, like the server: "Pit" would otherwise look new here
      // and still replace "pit" there.
      function existingDerbyLayout(name) {
        var lower = (name || '').trim().toLowerCase();
        for (var i = 0; i < $scope.derbyLayouts.length; i++) {
          if (($scope.derbyLayouts[i].name || '').toLowerCase() === lower) {
            return $scope.derbyLayouts[i];
          }
        }
        return null;
      }
      function askDerby(text, ok, action) {
        $scope.derbyUi.confirm = { text: text, ok: ok, action: action };
      }
      $scope.confirmDerbyAction = function () {
        var c = $scope.derbyUi.confirm;
        $scope.derbyUi.confirm = null;
        if (c && c.action) { c.action(); }
      };
      $scope.cancelDerbyAction = function () {
        $scope.derbyUi.confirm = null;
      };
      // One send for both buttons, so an overwrite can never save less than a
      // new arena does. The timer fields go first so the arena is stored with
      // what is on screen rather than the last value the server saw.
      function sendDerbySave(name) {
        $scope.derbyApplyConfig();
        bngApi.engineLua('raceManager.derbySaveLayout(' + luaStr(name) + ')');
      }
      // What the arena on screen is, in the words a confirmation needs.
      function derbyArenaSummary() {
        var parts = [];
        if ($scope.derby.boundaryMode === 'rect') { parts.push('a rectangle'); }
        else { parts.push($scope.derby.boundaryCount + ' markers'); }
        parts.push($scope.derby.startCount + ' start position'
          + ($scope.derby.startCount === 1 ? '' : 's'));
        return parts.join(', ');
      }

      // A name that is already taken is an overwrite wearing the wrong button,
      // so it asks rather than replacing quietly.
      $scope.derbySaveLayout = function () {
        var name = ($scope.derbyUi.name || '').trim();
        if (!name) { return; }
        var clash = existingDerbyLayout(name);
        if (clash) {
          askDerby('"' + clash.name + '" already exists on this map. Saving replaces it '
            + 'with the arena on screen now (' + derbyArenaSummary() + ').',
            'Replace it', function () { sendDerbySave(name); });
          return;
        }
        sendDerbySave(name);
      };

      // Overwrite the SELECTED arena -- no name to type, which is the point of
      // it: the common edit is load, adjust, put it back. The selected name is
      // sent verbatim so the saved entry keeps its exact spelling and casing.
      $scope.derbyOverwriteLayout = function () {
        var name = $scope.derbyUi.selected;
        if (!name || $scope.derby.boundaryCount < 3) { return; }
        askDerby('Replace "' + name + '" with the arena on screen now ('
          + derbyArenaSummary() + ')? The saved version is gone for good.',
          'Overwrite', function () { sendDerbySave(name); });
      };

      $scope.derbyLoadLayout = function () {
        if (!$scope.derbyUi.selected) { return; }
        bngApi.engineLua('raceManager.derbyLoadLayout(' + luaStr($scope.derbyUi.selected) + ')');
      };
      // Behind a confirmation now, like the track layout Delete it sits beside
      // in spirit: an arena is a boundary built corner by corner and a grid
      // placed slot by slot, and nothing puts a deleted one back.
      $scope.derbyDeleteLayout = function () {
        var name = $scope.derbyUi.selected;
        if (!name) { return; }
        askDerby('Delete "' + name + '" from the server? This cannot be undone.',
          'Delete', function () {
            bngApi.engineLua('raceManager.derbyDeleteLayout(' + luaStr(name) + ')');
            if ($scope.derbyUi.selected === name) { $scope.derbyUi.selected = ''; }
          });
      };
      // Same custom-dropdown reasoning as the track layout picker: a native
      // <select> popup does not render in BeamNG's embedded browser.
      $scope.toggleDerbyDropdown = function () {
        if (!$scope.derbyLayouts.length) { $scope.derbyDropdownOpen = false; return; }
        $scope.derbyDropdownOpen = !$scope.derbyDropdownOpen;
        // Same scroll-container clipping guard as the track layout picker.
        if ($scope.derbyDropdownOpen) { revealDropdown('.rm-derby-layouts .rm-layout-menu'); }
      };
      $scope.selectDerbyLayout = function (l) {
        $scope.derbyUi.selected = l.name;
        $scope.derbyDropdownOpen = false;
      };
      $scope.selectedDerbyLabel = function () {
        if (!$scope.derbyLayouts.length) { return 'No arenas saved for this map'; }
        if (!$scope.derbyUi.selected) { return 'Select an arena…'; }
        for (var i = 0; i < $scope.derbyLayouts.length; i++) {
          if ($scope.derbyLayouts[i].name === $scope.derbyUi.selected) {
            return $scope.derbyLayouts[i].name
              + ' (' + $scope.derbyLayouts[i].boundary.length + ' markers)';
          }
        }
        return $scope.derbyUi.selected;
      };

      var editorMsgTimer = null;
      // The server refused an overwrite that would have emptied part of a
      // layout. Names exactly what would go, and makes the admin say yes first.
      $scope.$on('RaceManagerSaveHeld', function (event, data) {
        if (!data || !data.name) { return; }
        $scope.$evalAsync(function () {
          $scope.layoutUi.confirm = {
            text: 'Saving over "' + data.name + '" would remove ' + (data.summary || 'part of it')
              + ' from the saved layout, because this client is not holding them. '
              + 'Load the layout again if that is not what you meant.',
            ok: 'Save anyway',
            action: function () { sendSave(data.name, true); }
          };
        });
      });

      $scope.$on('RaceManagerEditorMsg', function (event, data) {
        $scope.$evalAsync(function () {
          $scope.editorMsg = data && data.msg;
          if (editorMsgTimer) { clearTimeout(editorMsgTimer); }
          editorMsgTimer = setTimeout(function () {
            $scope.$evalAsync(function () { $scope.editorMsg = null; });
          }, 4000);
        });
      });

      // ------------------------------------------------------------------
      // UI -> LUA commands (admin authentication)
      // ------------------------------------------------------------------
      // Splice strings into engineLua only through this, typed or sent by the
      // server: a saved name is somebody else's text, and a quote in it runs as
      // Lua on this PC. CR or LF ends a Lua string, so both become spaces.
      function luaStr(s) {
        return "'" + String(s).replace(/\\/g, '\\\\').replace(/'/g, "\\'").replace(/[\r\n]/g, ' ') + "'";
      }

      $scope.login = function () {
        $scope.authError = false;
        var p = $scope.authUi.password || '';
        bngApi.engineLua('extensions.load("raceManager"); raceManager.login(' + luaStr(p) + ')');
      };

      // Dismiss the login prompt and just watch (spectator). Available whether or
      // not an admin is present, so nobody is ever stuck on the login screen.
      $scope.spectate = function () {
        $scope.showLogin = false;
        $scope.loginPinned = false;
        $scope.authError = false;
        $scope.authUi.password = '';
      };

      // Bring the login prompt back at any time (header "Login" button). Pinned
      // so a subsequent state broadcast won't auto-hide it again.
      $scope.openLogin = function () {
        $scope.showLogin = true;
        $scope.loginPinned = true;
        $scope.authError = false;
      };

      // Admin logs out -> back to spectator + login prompt, and drop server auth.
      $scope.logout = function () {
        $scope.isAdmin = false;
        $scope.adminRole = null;
        $scope.showLogin = true;
        $scope.loginPinned = true;
        // The admin tab is left where it was: every panel is behind ng-if
        // isAdmin anyway, and a logout shouldn't discard the remembered tab.
        pushEditorOpen();   // no admin, no editor: drop the start-slot markers
        bngApi.engineLua('raceManager.logout()');
      };

      $scope.changePassword = function () {
        var p = ($scope.authUi.newPassword || '').trim();
        if (!p) { return; }
        bngApi.engineLua('raceManager.changePassword(' + luaStr(p) + ", 'admin')");
        $scope.authUi.newPassword = '';
      };

      // The race director's password: empty is a REAL setting (it turns the tier
      // off), unlike the admin password, which would lock the owner out. Off
      // asks first: it logs out every moderator, and can delete the listed names.
      $scope.changeModPassword = function () {
        var p = ($scope.authUi.newModPassword || '').trim();
        if (!p) { $scope.authUi.modOffConfirm = true; return; }
        bngApi.engineLua('raceManager.changePassword(' + luaStr(p) + ", 'moderator')");
        $scope.authUi.newModPassword = '';
      };
      $scope.modOff = function (dropListed) {
        $scope.authUi.modOffConfirm = false;
        bngApi.engineLua("raceManager.changePassword('', 'moderator', " + (dropListed === true) + ')');
        $scope.authUi.newModPassword = '';
      };
      // config.json's admins and moderators. The server owns the rules and
      // answers on the alias result line; the lists come back on RM_Update.
      $scope.accountAdd = function (list) {
        var name = ($scope.authUi.accountName || '').trim();
        if (!name) { return; }
        bngApi.engineLua('raceManager.setAccount(' + luaStr(name) + ', ' + luaStr(list) + ')');
        $scope.authUi.accountName = '';
      };
      $scope.accountRemove = function (list, name) {
        bngApi.engineLua('raceManager.setAccount(' + luaStr(name) + ', ' + luaStr(list) + ', true)');
      };

      // ------------------------------------------------------------------
      // UI -> LUA commands (session controls)
      // ------------------------------------------------------------------
      $scope.startQualifying = function () {
        bngApi.engineLua('extensions.load("raceManager"); raceManager.startQualifying()');
      };
      $scope.generateGrid = function () {
        bngApi.engineLua('raceManager.generateGrid()');
      };
      // Starting with drivers still not ready asks first: they sit the session
      // out, and they are usually a friend who is about to be.
      $scope.startCountdown = function () {
        if (readyNeedsConfirm()) { $scope.readyUi.confirm = 'countdown'; return; }
        bngApi.engineLua('raceManager.startCountdown()');
      };
      // Start the race behind the pace car. The ALTERNATIVE to the countdown,
      // not a step before it -- see paceStart() for which of the two the panel
      // puts on screen.
      $scope.startRace = function () {
        if (readyNeedsConfirm()) { $scope.readyUi.confirm = 'race'; return; }
        bngApi.engineLua('raceManager.startRace()');
      };

      // ------------------------------------------------------------------
      // Ready check
      // ------------------------------------------------------------------
      // Forming the grid calls drivers ('called'); Ready puts each on their slot
      // ('gridded').
      $scope.readyUi = { confirm: null };
      $scope.readyCount = function () {
        var ready = 0, total = 0;
        for (var i = 0; i < $scope.drivers.length; i++) {
          var st = $scope.drivers[i].status;
          if (st === 'gridded') { ready++; total++; } else if (st === 'called') { total++; }
        }
        return { ready: ready, total: total };
      };
      $scope.readyShown = function () {
        return $scope.phase === 'grid' && $scope.readyCheck && $scope.readyCount().total > 0;
      };
      // Nobody ready: the server refuses the start, so the button says so.
      $scope.readyNobody = function () {
        return $scope.readyShown() && $scope.readyCount().ready === 0;
      };
      function readyNeedsConfirm() {
        if (!$scope.readyShown()) { return false; }
        var c = $scope.readyCount();
        return c.ready > 0 && c.ready < c.total;
      }
      // Who is still not ready, for the "start without them?" question in
      // whichever mode is asking it.
      $scope.notReadyNames = function (mode) {
        var names = [], i;
        if (mode === 'derby') {
          var ps = $scope.derby.players || [];
          for (i = 0; i < ps.length; i++) {
            if (ps[i].ready === false) { names.push($scope.driverName(ps[i])); }
          }
        } else if (mode === 'drag') {
          var lanes = dragLanes();
          for (i = 0; i < lanes.length; i++) {
            if (lanes[i].ready === false) { names.push(lanes[i].name); }
          }
        } else {
          for (i = 0; i < $scope.drivers.length; i++) {
            if ($scope.drivers[i].status === 'called') { names.push($scope.driverName($scope.drivers[i])); }
          }
        }
        return names.join(', ');
      };
      $scope.readyConfirmStart = function () {
        var which = $scope.readyUi.confirm;
        $scope.readyUi.confirm = null;
        if (which === 'derby') { bngApi.engineLua('raceManager.derbyStart()'); return; }
        if (which === 'drag') { bngApi.engineLua('raceManager.dragRun()'); return; }
        bngApi.engineLua(which === 'race' ? 'raceManager.startRace()' : 'raceManager.startCountdown()');
      };

      // The same call for a derby form-up and a drag pass. A derby row is
      // called while `ready === false`; a drag lane likewise, and a lane with
      // no driver in it carries no ready flag at all.
      $scope.derbyReadyCount = function () {
        var ps = $scope.derby.players || [], ready = 0, total = 0;
        for (var i = 0; i < ps.length; i++) {
          total++;
          if (ps[i].ready !== false) { ready++; }
        }
        return { ready: ready, total: total };
      };
      $scope.derbyReadyShown = function () {
        return $scope.readyCheck && $scope.derby.phase === 'forming'
          && $scope.derbyReadyCount().total > 0;
      };
      $scope.derbyReadyNobody = function () {
        return $scope.derbyReadyShown() && $scope.derbyReadyCount().ready === 0;
      };
      function dragLanes() {
        var c = $scope.drag && $scope.drag.current;
        return c ? toArray(c.lanes) : [];
      }
      $scope.dragReadyCount = function () {
        var lanes = dragLanes(), ready = 0, total = 0;
        for (var i = 0; i < lanes.length; i++) {
          if (lanes[i].id == null || lanes[i].ready == null) { continue; }
          total++;
          if (lanes[i].ready !== false) { ready++; }
        }
        return { ready: ready, total: total };
      };
      $scope.dragReadyShown = function () {
        return $scope.readyCheck && $scope.drag.phase === 'staging'
          && $scope.dragReadyCount().total > 0;
      };
      $scope.dragReadyNobody = function () {
        return $scope.dragReadyShown() && $scope.dragReadyCount().ready === 0;
      };
      $scope.derbyReadyDriver = function (p) {
        if (p) { bngApi.engineLua('raceManager.derbyReadyDriver(' + p.id + ')'); }
      };
      $scope.derbyReadyAll = function () { bngApi.engineLua('raceManager.derbyReadyAll()'); };
      $scope.dragReadyDriver = function (ln) {
        if (ln && ln.id != null) { bngApi.engineLua('raceManager.dragReadyDriver(' + ln.id + ')'); }
      };
      $scope.dragReadyAll = function () { bngApi.engineLua('raceManager.dragReadyAll()'); };

      // What is waiting on this driver: race grid, derby form-up or drag pass, one
      // banner. Used as !!readyPrompt() (a fresh object never settles a watch).
      $scope.readyPrompt = function () {
        // Called with the ready check off is an admin's Add: still a Ready to press.
        var called = $scope.phase === 'grid' && $scope.myStatus === 'called';
        if (!$scope.readyCheck && !called) { return null; }
        if ($scope.phase === 'grid'
            && ($scope.myStatus === 'called' || $scope.myStatus === 'gridded')) {
          return { mode: 'race', ready: $scope.myStatus === 'gridded',
                   label: $scope.sessionKind === 'quali' ? 'Qualifying grid forming' : 'Grid forming',
                   where: $scope.myGridPos ? 'slot P' + $scope.myGridPos : 'your slot' };
        }
        if ($scope.derby.phase === 'forming') {
          var ps = $scope.derby.players || [];
          for (var i = 0; i < ps.length; i++) {
            if (ps[i].you && ps[i].ready != null) {
              return { mode: 'derby', ready: ps[i].ready !== false, label: 'Derby forming up',
                       where: ps[i].slot ? 'slot ' + ps[i].slot : 'your place' };
            }
          }
        }
        if ($scope.drag.phase === 'staging') {
          var lanes = dragLanes();
          for (var j = 0; j < lanes.length; j++) {
            if (lanes[j].you && lanes[j].ready != null) {
              return { mode: 'drag', ready: lanes[j].ready !== false, label: 'Your drag pass is up',
                       where: 'lane ' + lanes[j].lane };
            }
          }
        }
        return null;
      };
      $scope.readyPress = function (on) {
        var p = $scope.readyPrompt();
        if (!p) { return; }
        on = on !== false;
        if (p.mode === 'derby') { bngApi.engineLua('raceManager.derbyReady(' + on + ')'); return; }
        if (p.mode === 'drag') { bngApi.engineLua('raceManager.dragReady(' + on + ')'); return; }
        $scope.setReady(on);
      };
      $scope.readyCancelStart = function () { $scope.readyUi.confirm = null; };
      $scope.setReady = function (on) {
        bngApi.engineLua('raceManager.setReady(' + (on !== false) + ')');
      };
      $scope.readyDriver = function (row) {
        if (row) { bngApi.engineLua('raceManager.readyDriver(' + row.id + ')'); }
      };
      // JOIN: the grid formed without this driver (no car then) and they are in
      // one now. Nothing else puts them in: not spawning, not waiting.
      $scope.joinPress = function () {
        bngApi.engineLua('raceManager.joinField()');
      };
      // Admin: put a left-off driver with a car on the back of the grid.
      $scope.placeDriver = function (row) {
        if (row) { bngApi.engineLua('raceManager.placeDriver(' + row.id + ')'); }
      };
      // Admin: in the field with or without a car, until they leave (Add), or not.
      $scope.addDriver = function (row, on) {
        if (row) { bngApi.engineLua('raceManager.addDriver(' + row.id + ',' + (on !== false) + ')'); }
      };
      $scope.readyAll = function () {
        bngApi.engineLua('raceManager.readyAll()');
      };
      $scope.setReadyCheck = function (on) {
        bngApi.engineLua('raceManager.setReadyCheck(' + (!!on) + ')');
      };
      // Does this grid start behind the pace car? Never in qualifying.
      $scope.paceStart = function () {
        return $scope.paceLap && !$scope.pointToPoint
          && $scope.sessionKind !== 'quali';
      };
      // Advisory; shown once a session runs, and held on the grid (which IS a red
      // flag).
      $scope.flagShowing = function () {
        return $scope.phase === 'racing' || $scope.phase === 'qualifying'
          || $scope.phase === 'grid';
      };
      $scope.flagTitle = function () {
        if ($scope.driverFlag === 'checkered') {
          return 'Checkered flag: your race is over. Your car is a ghost, so you can '
            + 'drive anywhere and nobody still racing can touch you.';
        }
        if ($scope.driverFlag === 'red') { return 'Red flag: stop where you are and wait'; }
        if ($scope.driverFlag === 'yellow') {
          // Three kinds of yellow, and only one of them is raced back to.
          if ($scope.cautionPending) { return 'Yellow flag: caution, race back to the line'; }
          if ($scope.caution) { return 'Yellow flag: caution, positions frozen. Hold your place.'; }
          return 'Yellow flag: hazard on track, take care';
        }
        if ($scope.driverFlag === 'black') {
          return 'Black flag: stop in a pit stall to serve it, or you are disqualified';
        }
        if ($scope.driverFlag === 'white') { return 'White flag: last lap'; }
        if ($scope.driverFlag === 'blue') {
          return 'Blue flag: a car a lap up is close behind you. Hold your line '
            + 'and let them past.';
        }
        return 'Green flag: racing';
      };

      // How many drivers are still out there, for the driver who has finished and
      // is waiting on them. Counted off the same driver table the leaderboard
      // renders, so it cannot disagree with the rows above it.
      $scope.stillRacing = function () {
        var n = 0;
        for (var i = 0; i < $scope.drivers.length; i++) {
          var st = $scope.drivers[i].status;
          if (st === 'racing' || st === 'qualifying') { n++; }
        }
        return n;
      };

      // Retiring cannot be undone, so it asks. Through an object: both buttons sit
      // in ng-if child scopes.
      $scope.retireUi = { confirm: false };
      $scope.retire = function () {
        bngApi.engineLua('raceManager.retire()');
      };
      // Only a driver still circulating can retire; the server ignores anyone
      // else. Retired, finished, taken off track or still on the grid: no button.
      $scope.canRetire = function () {
        if (!$scope.sessionUnderWay() || $scope.spectating || $scope.carTaken) { return false; }
        // An older bridge sends no status of our own: the session decides.
        if (!$scope.myStatus) { return true; }
        return $scope.myStatus === 'racing' || $scope.myStatus === 'qualifying';
      };

      $scope.setSpectating = function (on) {
        bngApi.engineLua('raceManager.setSpectating(' + (on ? 'true' : 'false') + ')');
      };

      $scope.setFlag = function (f) {
        var want = (f === 'yellow' || f === 'red') ? f : 'green';
        bngApi.engineLua('raceManager.setFlag("' + want + '")');
      };

      $scope.endRace = function () {
        bngApi.engineLua('raceManager.endRace()');
      };
      $scope.resetLeaderboard = function () {
        bngApi.engineLua('raceManager.resetLeaderboard()');
      };
      // Restart from grid, two presses: it stops a live race. Through an object
      // for the ng-if child scopes.
      $scope.regridUi = { confirm: false };
      $scope.restartFromGrid = function () {
        $scope.regridUi.confirm = false;
        bngApi.engineLua('raceManager.restartFromGrid()');
      };
      $scope.canRestartFromGrid = function () {
        return $scope.sessionKind !== 'quali'
          && ($scope.phase === 'racing' || $scope.phase === 'countdown');
      };
      // Clear Results Cache, two presses: no undo, and a results file is a
      // league's only record of a night.
      $scope.resultsUi = { confirmClear: false, confirmLocal: false };
      $scope.askClearResults    = function () { $scope.resultsUi.confirmClear = true; };
      $scope.cancelClearResults = function () { $scope.resultsUi.confirmClear = false; };
      $scope.clearResults = function () {
        $scope.resultsUi.confirmClear = false;
        bngApi.engineLua('raceManager.clearResults()');
      };
      // The same for this PC only, open to a moderator (the server's copy is the
      // record). Its own confirm flag, or one press would arm both rows.
      $scope.askClearLocal    = function () { $scope.resultsUi.confirmLocal = true; };
      $scope.cancelClearLocal = function () { $scope.resultsUi.confirmLocal = false; };
      $scope.clearLocalResults = function () {
        $scope.resultsUi.confirmLocal = false;
        bngApi.engineLua('raceManager.clearLocalResults()');
      };
      // Save results: where a closing session's results go, { server, admins },
      // both off as shipped, and { laps }: does a race's list every lap (on). It
      // rides this admin's own RaceManagerUpdate; an
      // older server never sends it, and there the row stays hidden. Changing
      // it is the admin tier's, as Clear Results Cache is.
      $scope.resultsSave = null;
      $scope.toggleResultsSave = function (which) {
        if (!$scope.resultsSave || !$scope.isFullAdmin()) { return; }
        bngApi.engineLua('raceManager.setResultsSave(' + luaStr(which) + ', '
          + (!$scope.resultsSave[which]) + ')');
      };
      // Online features: does the server go online by itself (update checks,
      // Update and restart, Discord posts). { on }. Off as shipped. Turning it
      // ON asks first: on some game hosts going online cut the server off
      // BeamMP's own login. Turning it off needs no question. The admin tier's,
      // as installing an update is; an older server never sends it, and there
      // the row stays hidden.
      $scope.onlineFeatures = null;
      $scope.onlineUi = { confirm: false };
      $scope.onlineAsk = function () {
        if ($scope.isFullAdmin()) { $scope.onlineUi.confirm = true; }
      };
      $scope.onlineAskCancel = function () { $scope.onlineUi.confirm = false; };
      $scope.setOnlineFeatures = function (on) {
        $scope.onlineUi.confirm = false;
        if (!$scope.onlineFeatures || !$scope.isFullAdmin()) { return; }
        bngApi.engineLua('raceManager.setOnlineFeatures(' + (on === true) + ')');
      };
      $scope.onlineFeaturesText = function () {
        var o = $scope.onlineFeatures;
        if (!o) { return ''; }
        return o.on
          ? 'On: update checks, Update and restart and Discord posts can reach the internet.'
          : 'Off: the server never goes online by itself.';
      };
      $scope.resultsSaveText = function () {
        var s = $scope.resultsSave;
        if (!s) { return ''; }
        if (s.server && s.admins) {
          return 'Each results file is kept on the server and sent to every admin logged in.';
        }
        if (s.server) { return 'Each results file is kept on the server.'; }
        if (s.admins) { return 'Each results file is sent to every admin logged in, saved on their own PC.'; }
        return 'Off: results are not kept anywhere' + ($scope.prmDiscord ? ' unless Discord posts them.' : '.');
      };

      // ------------------------------------------------------------------
      // Map switching and map votes
      // ------------------------------------------------------------------
      // An admin switches at will; anyone may call a vote (passes at the server's
      // percentage). A switch restarts the server, so it asks first.
      $scope.maps = { list: [], current: '', phase: 'idle', left: 0, voting: true, votePercent: 60 };
      // `where` is the panel whose menu is open: 'admin' or 'driver'.
      $scope.mapsUi = { menu: null, pick: null, confirm: false, percent: 60, myVote: null,
                        percentEditing: false, driverOpen: false, rename: null };
      $scope.$on('RaceManagerMaps', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          // Every push is the whole state except the list, which only comes
          // when asked for. Replaced, not merged, so a finished vote clears.
          var list = data.list ? toArray(data.list) : $scope.maps.list;
          $scope.maps = data;
          $scope.maps.list = list;
          if (data.phase !== 'idle') { $scope.mapsUi.confirm = false; }
          if (!$scope.mapsUi.percentEditing) { $scope.mapsUi.percent = data.votePercent; }
          if (!data.vote || !$scope.mapsUi.myVote || $scope.mapsUi.myVote.id !== data.vote.id) {
            $scope.mapsUi.myVote = null;
          }
        });
      });
      $scope.mapsRefresh = function () {
        bngApi.engineLua('raceManager.mapRequest()');
      };
      $scope.mapsMenuOpen = function (where) { return $scope.mapsUi.menu === where; };
      $scope.mapsToggleMenu = function (where) {
        $scope.mapsUi.menu = $scope.mapsUi.menu === where ? null : where;
        if (!$scope.mapsUi.menu) { return; }
        // Asked for on every open: a driver has no tab change to trigger it.
        $scope.mapsRefresh();
        revealDropdown(where === 'admin' ? '.rm-maps .rm-layout-menu' : '.rm-mapvote .rm-layout-menu');
      };
      $scope.mapsPick = function (m) {
        $scope.mapsUi.menu = null;
        $scope.mapsUi.confirm = false;
        $scope.mapsUi.pick = m && !m.current ? m : null;
      };
      $scope.mapsLabel = function (m) {
        return m ? (m.label || m.name) : '';
      };
      $scope.mapsCurrentLabel = function () {
        var list = $scope.maps.list;
        for (var i = 0; i < list.length; i++) {
          if (list[i].current) { return list[i].label || list[i].name; }
        }
        return $scope.maps.currentLabel || $scope.maps.current || 'unknown';
      };
      // A level name as the server shows it. Only the current map has a label
      // on every client, and the layout and arena lists are always for it.
      $scope.mapShown = function (name) {
        if (name && name === $scope.maps.current && $scope.maps.currentLabel) {
          return $scope.maps.currentLabel;
        }
        return name;
      };
      // DISPLAY NAMES. The picked map, or the current one when nothing is
      // picked (the current map cannot be picked: it is not a switch target).
      $scope.mapsRenameTarget = function () {
        if ($scope.mapsUi.pick) { return $scope.mapsUi.pick; }
        var list = $scope.maps.list;
        for (var i = 0; i < list.length; i++) {
          if (list[i].current) { return list[i]; }
        }
        return null;
      };
      $scope.mapsRenameOpen = function () {
        var m = $scope.mapsRenameTarget();
        if (!m) { return; }
        $scope.mapsUi.menu = null;
        $scope.mapsUi.rename = { name: m.name, label: m.label || m.name,
                                 def: m['default'] || m.name, custom: !!m.custom };
      };
      $scope.mapsRenameCancel = function () { $scope.mapsUi.rename = null; };
      $scope.mapsRenameSave = function (useDefault) {
        var r = $scope.mapsUi.rename;
        if (!r) { return; }
        $scope.mapsUi.rename = null;
        bngApi.engineLua('raceManager.mapRename(' + luaStr(r.name) + ', '
          + luaStr(useDefault ? '' : (r.label || '')) + ')');
      };
      // The hosted version (maps.lua): a map the server has not loaded cannot be
      // switched to. Asking for one anyway gets the server's answer on how.
      $scope.mapsNotLoaded = function (m) {
        return !!($scope.maps.noRestart && m && !m.instant && !m.current);
      };
      $scope.mapsAsk = function () {
        if ($scope.mapsNotLoaded($scope.mapsUi.pick)) { $scope.mapsSwitch(); return; }
        if ($scope.mapsUi.pick) { $scope.mapsUi.confirm = true; }
      };
      $scope.mapsCancelAsk = function () { $scope.mapsUi.confirm = false; };
      $scope.mapsSwitch = function () {
        var m = $scope.mapsUi.pick;
        $scope.mapsUi.confirm = false;
        if (!m) { return; }
        bngApi.engineLua('raceManager.mapSwitch(' + luaStr(m.name) + ')');
      };
      $scope.mapsCancel = function () {
        bngApi.engineLua('raceManager.mapCancel()');
      };
      $scope.mapsVoteStart = function () {
        var m = $scope.mapsUi.pick;
        if (!m) { return; }
        $scope.mapsUi.confirm = false;
        bngApi.engineLua('raceManager.mapVoteStart(' + luaStr(m.name) + ')');
      };
      $scope.mapsVote = function (yes) {
        var v = $scope.maps.vote;
        if (!v) { return; }
        $scope.mapsUi.myVote = { id: v.id, yes: !!yes };
        bngApi.engineLua('raceManager.mapVote(' + (!!yes) + ')');
      };
      $scope.mapsVoted = function (yes) {
        var mine = $scope.mapsUi.myVote;
        return !!mine && mine.yes === !!yes;
      };
      $scope.mapsVoteCancel = function () {
        bngApi.engineLua('raceManager.mapVoteCancel()');
      };
      $scope.mapsVoteLock = function (locked) {
        bngApi.engineLua('raceManager.mapVoteConfig(' + (!locked) + ', nil)');
      };
      $scope.mapsVotePercent = function () {
        $scope.mapsUi.percentEditing = false;
        var n = parseInt($scope.mapsUi.percent, 10);
        if (!(n >= 1 && n <= 100)) { $scope.mapsUi.percent = $scope.maps.votePercent; return; }
        bngApi.engineLua('raceManager.mapVoteConfig(nil, ' + n + ')');
      };
      // The pick is re-read from each new list, so a renamed pick shows its name.
      $scope.$watch('maps.list', function (list) {
        var pick = $scope.mapsUi.pick;
        if (!pick || !list) { return; }
        for (var i = 0; i < list.length; i++) {
          if (list[i].name === pick.name) {
            $scope.mapsUi.pick = list[i].current ? null : list[i];
            return;
          }
        }
      });
      // What config.json's mapRestart will do, before a switch has resolved it.
      $scope.mapsRestartText = function () {
        switch ($scope.maps.restart) {
          case 'watch':    return "Restart: the Management Tool's config check.";
          case 'relaunch': return 'Restart: PhoenixRM starts the server again.';
          case 'exit':
            return $scope.maps.panel ? 'Restart: your hosting panel, when the server stops.'
              : 'Restart: your service manager, when the server stops.';
          case 'manual':   return 'Restart: by hand.';
          default:
            // auto, in a container: the old server's exit stops it (maps.lua).
            if ($scope.maps.panel) {
              return 'Restart: your hosting panel starts the server again when it stops (most do; if it '
                + 'stays down, start it from the panel).';
            }
            if ($scope.maps.container) { return 'Restart: your host, when the server stops.'; }
            return 'Restart: the Management Tool if it started the server, otherwise PhoenixRM.';
        }
      };
      // What Switch Map will do to the field, for the confirm.
      $scope.mapsConfirmText = function () {
        var m = $scope.mapsUi.pick;
        if (m && m.instant) { return 'Everyone is disconnected and rejoins straight onto it: no restart.'; }
        return 'Everyone is disconnected and the server restarts'
          + ($scope.maps.panel ? ' (your hosting panel starts it again).' : '.');
      };
      // How the last self-stop went on a game panel (maps.lua, hostRestart).
      $scope.mapsHostRestartText = function () {
        var h = $scope.maps.hostRestart;
        if (!$scope.maps.panel || !h || typeof h.secs !== 'number') { return ''; }
        if (h.auto) { return 'Last restart: your hosting panel started the server again in ' + h.secs + 's.'; }
        return 'Last restart: the server was down ' + Math.round(h.secs / 60) + ' min, so your hosting '
          + 'panel did not start it again by itself. After a switch that restarts, start it from the panel.';
      };
      // Why every switch restarts on this server.
      $scope.mapsLiveText = function () {
        if ($scope.maps.noRestart) {
          return $scope.maps.liveWhy === 'blocked'
            ? 'Your host does not let plugins change the map: set it in your hosting panel and restart the server.'
            : 'This BeamMP-Server is older than 3.6, so the map cannot be switched from here.';
        }
        if ($scope.maps.liveWhy === 'blocked') {
          return 'Your host does not let plugins change the map, so every switch restarts the server'
            + ($scope.maps.panel ? ', and on a game panel the Map setting in the panel decides.' : '.');
        }
        return 'This BeamMP-Server is older than 3.6, so every switch restarts the server.';
      };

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
          && !u.busy && $scope.updateUi.dismissed !== u.latest && !$scope.broadcastMode();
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

      // ------------------------------------------------------------------
      // Lap records
      // ------------------------------------------------------------------
      // One board per saved layout, scored at each session end, and a practice
      // board beside it (kind 'practice'), taken lap by lap. Clearing is the
      // admin tier's.
      $scope.records = { kind: 'session', layouts: [], laps: [], layout: '', loaded: null, total: 0,
                         mapLabel: '', file: '', error: null };
      $scope.recordsUi = { open: false, menu: false, confirmClear: false, confirmRow: null, waiting: false };
      $scope.$on('RaceManagerRecords', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          var r = $scope.records;
          // The other tab's board (a push, or an answer from before the switch).
          if ((data.kind === 'practice' ? 'practice' : 'session') !== r.kind) { return; }
          $scope.recordsUi.waiting = false;
          var list = toArray(data.layouts);
          // The loaded track is always on the menu, with or without times.
          var loaded = data.loaded || null;
          if (loaded && !list.some(function (l) { return l.name.toLowerCase() === loaded.toLowerCase(); })) {
            list.unshift({ name: loaded, count: 0 });
          }
          r.layouts = list;
          r.loaded = loaded;
          r.mapLabel = data.mapLabel || data.map || '';
          r.file = data.file || '';
          r.error = data.error || null;
          // A change pushed to everyone moves nobody off the board they are reading.
          var mine = r.layout;
          if (data.changed && mine && data.layout
              && mine.toLowerCase() !== String(data.layout).toLowerCase()) { return; }
          var laps = toArray(data.laps);
          var first = laps.length ? laps[0].time : 0;
          laps.forEach(function (l, i) { l.gap = i ? l.time - first : null; });
          r.layout = data.layout || '';
          r.laps = laps;
          r.total = data.total || 0;
          $scope.recordsUi.confirmClear = false;
          $scope.recordsUi.confirmRow = null;
        });
      });
      $scope.recordsRequest = function (layout) {
        bngApi.engineLua('raceManager.recordsRequest(' + (layout ? luaStr(layout) : 'nil') + ', '
          + luaStr($scope.records.kind) + ')');
      };
      // Sessions or Practice: the same layout's other board.
      $scope.recordsKind = function (kind) {
        var r = $scope.records;
        if (r.kind === kind) { return; }
        r.kind = kind;
        r.laps = [];
        r.total = 0;
        r.error = null;
        $scope.recordsUi.menu = false;
        $scope.recordsUi.confirmClear = false;
        $scope.recordsUi.confirmRow = null;
        $scope.recordsUi.waiting = true;
        $scope.recordsRequest(r.layout);
      };
      $scope.recordsSetIn = function (l) {
        return l.session === 'quali' ? 'Set in qualifying'
          : (l.session === 'practice' ? 'Set in practice' : 'Set in a race');
      };
      $scope.recordsToggleMenu = function () {
        $scope.recordsUi.menu = !$scope.recordsUi.menu;
        if ($scope.recordsUi.menu) { revealDropdown('.rm-records .rm-layout-menu'); }
      };
      $scope.recordsPick = function (l) {
        $scope.recordsUi.menu = false;
        $scope.records.layout = l.name;
        $scope.recordsRequest(l.name);
      };
      $scope.recordsAskClear = function () { $scope.recordsUi.confirmClear = true; };
      $scope.recordsCancelClear = function () { $scope.recordsUi.confirmClear = false; };
      $scope.recordsClear = function () {
        $scope.recordsUi.confirmClear = false;
        if (!$scope.records.layout) { return; }
        bngApi.engineLua('raceManager.recordsClear(' + luaStr($scope.records.layout) + ', '
          + luaStr($scope.records.kind) + ')');
      };
      $scope.recordsAskRemove = function (l) { $scope.recordsUi.confirmRow = l.driver; };
      $scope.recordsCancelRemove = function () { $scope.recordsUi.confirmRow = null; };
      $scope.recordsRemove = function (l) {
        $scope.recordsUi.confirmRow = null;
        bngApi.engineLua('raceManager.recordsRemove(' + luaStr($scope.records.layout) + ', '
          + luaStr(l.driver) + ', ' + luaStr($scope.records.kind) + ')');
      };

      // ------------------------------------------------------------------
      // Laps
      // ------------------------------------------------------------------
      // Every lap of the last few sessions, kept by the server (its laps.lua).
      // Asked for every 2 s while the panel is open; the answer is only the laps
      // this side lacks. Up to three drivers are picked, and each keeps their
      // color until they are dropped.
      var LAP_COLORS = ['#338ced', '#e76624', '#00a888'];
      // The server's bits (MARKS there).
      var LAP_MARKS = [[1, 'first lap'], [2, 'checkpoint skipped'], [4, 'time not accepted'],
                       [8, 'caution'], [16, 'pit lane'], [32, 'reset'], [64, 'lap given']];
      var LAP_SLOW = 8, LAP_PIT = 16;
      var lapsHeld = { id: 0, rev: 0, log: [], cars: [] };   // one session, as sent
      var lapsTimer = null;
      var lapsPointer = null;                                // the mouse over the chart
      $scope.laps = { sessions: [], session: null, cars: [], picked: [], rows: [] };
      $scope.lapsUi = { menu: false, waiting: false, follow: true, picks: [], chosen: null };

      function lapsAsk() {
        bngApi.engineLua('raceManager.lapsRequest(' + lapsHeld.id + ', ' + lapsHeld.log.length + ', '
          + lapsHeld.rev + ')');
      }
      // Another session, from its first lap. 0 is the newest.
      function lapsHold(id) {
        lapsHeld = { id: id, rev: 0, log: [], cars: [] };
        lapsAsk();
      }
      function lapsStop() {
        if (lapsTimer) { $interval.cancel(lapsTimer); lapsTimer = null; }
      }
      // Afresh each time: a plugin that restarted counts its sessions from 1 again.
      function lapsOpen() {
        $scope.laps = { sessions: [], session: null, cars: [], picked: [], rows: [] };
        $scope.lapsUi.menu = false;
        $scope.lapsUi.waiting = true;
        $scope.lapsUi.follow = true;
        lapsPointer = null;
        lapsStop();
        lapsHold(0);
        lapsTimer = $interval(function () {
          if ($scope.menu.open !== 'laps') { lapsStop(); return; }
          $scope.lapsUi.waiting = false;
          if ($scope.menuShowing()) { lapsAsk(); }
        }, 2000);
      }
      $scope.$on('$destroy', lapsStop);

      $scope.$on('RaceManagerLaps', function (event, data) {
        if (!data || $scope.menu.open !== 'laps') { return; }
        $scope.$evalAsync(function () {
          var list = toArray(data.sessions);
          if (data.id !== lapsHeld.id) {
            // Asked before a switch, unless the session shown here is gone.
            if (data.from || list.some(function (s) { return s.id === lapsHeld.id; })) { return; }
            lapsHeld = { id: data.id, rev: 0, log: [], cars: [] };
          }
          // Two asks can cross: the second answer starts where the first did.
          if (data.from !== lapsHeld.log.length) { return; }
          var rows = toArray(data.rows);
          for (var i = 0; i + 5 < rows.length; i += 6) {
            lapsHeld.log.push({ k: rows[i], n: rows[i + 1], t: rows[i + 2], m: rows[i + 3],
                                marks: rows[i + 4], place: rows[i + 5] });
          }
          lapsHeld.rev = data.rev;
          lapsHeld.cars = toArray(data.cars);
          $scope.laps.sessions = list;
          $scope.lapsUi.waiting = false;
          lapsBuild();
          if ($scope.lapsUi.follow && list.length && list[0].id !== lapsHeld.id) {
            lapsHold(0);
          } else if (lapsHeld.log.length < data.total) {
            lapsAsk();
          }
        });
      });

      function lapsNotes(l) {
        return LAP_MARKS.filter(function (m) { return l.marks & m[0]; })
          .map(function (m) { return m[1]; }).join(', ');
      }
      // One that set no time has the server's, to a tenth.
      function lapsTime(l) {
        if (l.t > 0) { return $scope.formatLap(l.t / 1000); }
        return l.m > 0 ? $scope.formatLap(l.m / 1000).slice(0, -2) : '-';
      }

      // The view, from what is held.
      function lapsBuild() {
        var ui = $scope.lapsUi, byK = {}, last = 0;
        var session = $scope.laps.sessions.filter(function (s) { return s.id === lapsHeld.id; })[0] || null;
        var quali = !!session && session.kind === 'quali';
        var cars = lapsHeld.cars.map(function (c) {
          last = Math.max(last, c.laps || 0);
          return (byK[c.k] = { k: c.k, name: String(c.name), you: !!c.you, grid: c.grid || 0, laps: c.laps || 0,
            best: c.best || 0, clean: c.clean || 0, avg: c.avg || 0, spread: c.spread || 0, pits: c.pits || 0,
            place: c.place || 0, out: c.out || '', slot: -1, at: [] });
        });
        lapsHeld.log.forEach(function (l) {
          // Past the car's count, a lap was taken back. Listed twice, it was
          // driven again and the later one stands.
          if (byK[l.k] && l.n <= byK[l.k].laps) { byK[l.k].at[l.n] = l; }
        });
        var rank = quali ? 'best' : 'place';
        cars.sort(function (a, b) { return (a[rank] || Infinity) - (b[rank] || Infinity) || a.k - b.k; });
        cars.forEach(function (c, i) {
          c.pos = quali ? (c.best ? i + 1 : '-') : (c.out || c.place || '-');
        });

        // Picks go by name, so they hold from one session to the next. With none
        // of them here: your own car, or the leader.
        var here = {};
        cars.forEach(function (c) { here[c.name] = c; });
        if (cars.length && ui.chosen !== lapsHeld.id && !ui.picks.some(function (p) { return here[p.name]; })) {
          ui.picks = [{ slot: 0, name: (cars.filter(function (c) { return c.you; })[0] || cars[0]).name }];
        }
        ui.picks.forEach(function (p) { if (here[p.name]) { here[p.name].slot = p.slot; } });
        cars.forEach(function (c) { c.color = c.slot < 0 ? null : LAP_COLORS[c.slot]; });
        var picked = cars.filter(function (c) { return c.slot >= 0; })
          .sort(function (a, b) { return a.slot - b.slot; });

        // A caution lap: under a flag for at least half the cars that drove it.
        var slow = [], rows = [], n;
        for (n = 1; n <= last; n++) {
          var on = 0, drove = 0;
          cars.forEach(function (c) {
            if (c.at[n]) { drove += 1; if (c.at[n].marks & LAP_SLOW) { on += 1; } }
          });
          slow[n] = on > 0 && on * 2 >= drove;
        }
        // `key` holds all a row says, so its cells can bind once.
        var longest = picked.reduce(function (m, c) { return Math.max(m, c.laps); }, 0);
        for (n = 1; n <= longest; n++) {
          var cells = picked.map(function (c) {
            var l = c.at[n];
            if (!l) { return { place: '', time: '', note: '', best: false }; }
            return { place: l.place ? 'P' + l.place : '', time: lapsTime(l), note: lapsNotes(l),
                     best: l.t > 0 && l.t === c.best };
          });
          rows.push({ n: n, cells: cells, key: n + JSON.stringify(cells) });
        }
        $scope.laps = { sessions: $scope.laps.sessions, session: session, quali: quali, cars: cars, last: last,
          picked: picked, rows: rows, slow: slow, chart: !quali && last > 0,
          slowKey: slow.indexOf(true) >= 0,
          pitKey: picked.some(function (c) { return c.at.some(function (l) { return l.marks & LAP_PIT; }); }) };
        lapsDrawSoon();
      }

      $scope.lapsLabel = function (s) {
        if (!s) { return ''; }
        return s.name + ', ' + $scope.updateWhen(s.at).slice(11) + (s.track ? ', ' + s.track : '')
          + (s.live ? ' (running)' : (s.stopped ? ' (stopped and run again)' : ''));
      };
      $scope.lapsMs = function (t) { return t ? $scope.formatLap(t / 1000) : '-'; };
      $scope.lapsToggleMenu = function () {
        $scope.lapsUi.menu = !$scope.lapsUi.menu;
        if ($scope.lapsUi.menu) { revealDropdown('.rm-laps .rm-layout-menu'); }
      };
      // The newest is followed: the next session to start takes its place.
      $scope.lapsPickSession = function (s) {
        $scope.lapsUi.menu = false;
        $scope.lapsUi.follow = s.id === $scope.laps.sessions[0].id;
        if (s.id !== lapsHeld.id) { lapsHold(s.id); }
      };
      $scope.lapsPick = function (name) {
        var ui = $scope.lapsUi, slot = 0;
        var rest = ui.picks.filter(function (p) { return p.name !== name; });
        if (rest.length === ui.picks.length) {
          // All three taken: the one picked longest ago gives way.
          if (rest.length >= LAP_COLORS.length) { rest.shift(); }
          while (rest.some(function (p) { return p.slot === slot; })) { slot += 1; }
          rest.push({ slot: slot, name: name });
        }
        ui.picks = rest;
        ui.chosen = lapsHeld.id;
        lapsBuild();
      };

      // THE LAP CHART: each car's place over the line, from the grid on. Drawn by
      // hand, as the drag bracket is: bound, a race would be thousands of points.
      // Drawn to the box's width, so again when that changes: the panel resized,
      // or its scroll bar came up as the chart went in.
      var lapsBox = null, lapsWidth = 0;
      var lapsSizer = typeof ResizeObserver === 'function' && new ResizeObserver(function () {
        if (lapsBox && lapsBox.clientWidth !== lapsWidth) { lapsDrawSoon(); }
      });
      $scope.$on('$destroy', function () { if (lapsSizer) { lapsSizer.disconnect(); } });
      function lapsDrawSoon() { setTimeout(lapsDraw, 0); }
      function lapsDraw() {
        var box = $element[0].querySelector('.rm-laps-chart');
        if (box !== lapsBox && lapsSizer) {
          lapsSizer.disconnect();
          if (box) { lapsSizer.observe(box); }
        }
        lapsBox = box;
        if (!box) { return; }
        while (box.firstChild) { box.removeChild(box.firstChild); }
        var v = $scope.laps, W = lapsWidth = box.clientWidth;
        if (!v.chart || !W) { return; }
        var last = v.last, places = Math.max(v.cars.length, 2), n;
        v.cars.forEach(function (c) {
          places = c.at.reduce(function (m, l) { return Math.max(m, l.place); }, Math.max(places, c.grid));
        });
        var left = 20, right = 96, top = 9, foot = 19;
        var gap = Math.max(10, Math.min(26, 200 / (places - 1)));
        var deep = gap * (places - 1), H = top + deep + foot;
        function px(lap) { return Math.round((left + (W - left - right) * lap / last) * 10) / 10; }
        function py(place) { return Math.round((top + gap * (place - 1)) * 10) / 10; }
        function placeOn(c, lap) { return lap ? (c.at[lap] ? c.at[lap].place : 0) : c.grid; }
        function add(name, attrs, text) {
          var e = document.createElementNS(SVG_NS, name);
          Object.keys(attrs).forEach(function (k) { e.setAttribute(k, String(attrs[k])); });
          if (text !== undefined) { e.textContent = text; }
          svg.appendChild(e);
          return e;
        }
        var svg = document.createElementNS(SVG_NS, 'svg');
        svg.setAttribute('width', String(W));
        svg.setAttribute('height', String(H));

        var from = 0;
        for (n = 1; n <= last + 1; n++) {
          if (v.slow[n] && !from) { from = n; }
          if (!v.slow[n] && from) {
            add('rect', { x: px(from - 1), y: top - 5, width: px(n - 1) - px(from - 1), height: deep + 10,
                          'class': 'rm-laps-slow' });
            from = 0;
          }
        }
        for (n = 1; n <= places; n++) {
          add('line', { x1: px(0), x2: px(last), y1: py(n), y2: py(n), 'class': 'rm-laps-grid' });
          add('text', { x: left - 8, y: py(n) + 3, 'text-anchor': 'end' }, n);
        }
        var every = [1, 2, 5, 10, 20, 25, 50, 100, 200].filter(function (s) {
          return px(s) - px(0) >= 24;
        })[0] || last;
        add('text', { x: px(0), y: H - 4, 'text-anchor': 'middle' }, 'Grid');
        for (n = every; n <= last; n += every) {
          add('text', { x: px(n), y: H - 4, 'text-anchor': 'middle' }, n);
        }

        // The picked over the rest.
        var lines = {};
        v.cars.filter(function (c) { return c.slot < 0; }).concat(v.picked).forEach(function (c) {
          var d = '', pen = 'M';
          for (var lap = 0; lap <= c.laps; lap++) {
            var p = placeOn(c, lap);
            if (p) { d += pen + px(lap) + ' ' + py(p); }
            pen = p ? 'L' : 'M';
          }
          lines[c.k] = add('path', { d: d, 'class': 'rm-laps-line' + (c.color ? ' rm-laps-line-on' : '') });
          if (c.color) { lines[c.k].style.stroke = c.color; }
        });
        v.picked.forEach(function (c) {
          c.at.forEach(function (l, lap) {
            if (l.marks & LAP_PIT) {
              add('circle', { cx: px(lap), cy: py(l.place), r: 5, 'class': 'rm-laps-pit' }).style.fill = c.color;
            }
          });
        });
        // Names where the lines end up, the picked first: two cars can share a
        // place until the second is over the line.
        var named = [];
        v.picked.concat(v.cars.filter(function (c) { return c.slot < 0; })).forEach(function (c) {
          var p = placeOn(c, c.laps), short = c.name.length > 14 ? c.name.slice(0, 13) + '…' : c.name;
          if (!p || (c.out && !c.color)) { return; }
          if (c.out) {
            add('text', { x: px(c.laps), y: py(p) - 7, 'text-anchor': 'middle', 'class': 'rm-laps-name-on' }, short);
            return;
          }
          if (named.indexOf(p) >= 0) { return; }
          named.push(p);
          if (c.color) {
            add('rect', { x: W - right + 9, y: py(p) - 3.5, width: 7, height: 7, rx: 1.5 }).style.fill = c.color;
          }
          add('text', { x: W - right + 20, y: py(p) + 3, 'class': c.color ? 'rm-laps-name-on' : 'rm-laps-name' }, short);
        });

        var cross = add('line', { y1: top - 5, y2: top + deep + 5, 'class': 'rm-laps-cross' });
        var tip = document.createElement('div');
        tip.className = 'rm-laps-tip';
        box.appendChild(svg);
        box.appendChild(tip);
        var near = null;
        function show() {
          var r = svg.getBoundingClientRect(), rows = [], reach = 14, lap = 0;
          if (near && lines[near.k]) { lines[near.k].classList.remove('rm-laps-line-near'); }
          near = null;
          if (lapsPointer && r.width) {
            var x = (lapsPointer.x - r.left) * W / r.width, y = (lapsPointer.y - r.top) * H / r.height;
            lap = Math.max(0, Math.min(last, Math.round((x - px(0)) / (px(last) - px(0)) * last)));
            v.cars.forEach(function (c) {
              var p = placeOn(c, lap), off = Math.abs(py(p) - y);
              if (p && off < reach) { near = c; reach = off; }
            });
            rows = v.picked.concat(near && near.slot < 0 ? [near] : [])
              .filter(function (c) { return placeOn(c, lap); });
          }
          cross.style.display = tip.style.display = rows.length ? '' : 'none';
          box.style.cursor = near ? 'pointer' : '';
          if (!rows.length) { return; }
          if (near) { lines[near.k].classList.add('rm-laps-line-near'); }
          cross.setAttribute('x1', String(px(lap)));
          cross.setAttribute('x2', String(px(lap)));
          while (tip.firstChild) { tip.removeChild(tip.firstChild); }
          function put(parent, cls, text) {
            var e = document.createElement('div');
            e.className = cls;
            if (text) { e.textContent = text; }
            parent.appendChild(e);
            return e;
          }
          put(tip, 'rm-laps-tip-head', lap ? 'Lap ' + lap : 'Grid');
          rows.forEach(function (c) {
            var row = put(tip, 'rm-laps-tip-row'), l = c.at[lap];
            put(row, 'rm-laps-swatch').style.background = c.color || '';
            put(row, 'rm-laps-tip-name', c.name);
            put(row, 'rm-laps-tip-place', 'P' + placeOn(c, lap));
            if (lap) { put(row, '', lapsTime(l)); put(row, 'rm-laps-note', lapsNotes(l)); }
          });
          // On the side with the room.
          var after = px(lap) < W / 2;
          tip.style.left = after ? (px(lap) + 10) + 'px' : 'auto';
          tip.style.right = after ? 'auto' : (W - px(lap) + 10) + 'px';
        }
        box.onmousemove = function (ev) { lapsPointer = { x: ev.clientX, y: ev.clientY }; show(); };
        box.onmouseleave = function () { lapsPointer = null; show(); };
        box.onclick = function () {
          var name = near && near.name;
          if (name) { $scope.$evalAsync(function () { $scope.lapsPick(name); }); }
        };
        show();
      }

      // ------------------------------------------------------------------
      // UI -> LUA commands (race settings)
      // ------------------------------------------------------------------
      // Session settings apply themselves (debounced 500 ms, or on blur): a
      // forgotten Set button raced the wrong distance. An empty box is NEVER
      // sent: it is a field mid-edit.
      //
      // Reset allowance: -1 unlimited, 0 none. Blank is still typing.
      $scope.applyMaxResets = function () {
        var n = parseInt($scope.settingsUi.resets, 10);
        if (isNaN(n)) { return; }
        if (n < 0) { n = -1; }
        bngApi.engineLua('raceManager.setMaxResets(' + n + ')');
      };

      // CHECKPOINT SKIPS: every rule goes in one call. From a box (debounced),
      // a blank one is mid-edit and nothing is sent; from a button, a blank box
      // keeps the server's value.
      function cpSkipNum(box, isInt) {
        var n = isInt ? parseInt(box, 10) : parseFloat(box);
        return isNaN(n) ? null : n;
      }
      function sendCpSkip(enabled, type, fromButton, pitServe, liftUnserved) {
        var w = cpSkipNum($scope.settingsUi.cpSkipWarnings, true);
        var s = cpSkipNum($scope.settingsUi.cpSkipPenaltySec, false);
        var l = cpSkipNum($scope.settingsUi.cpSkipLiftSec, false);
        var win = cpSkipNum($scope.settingsUi.cpSkipLiftWindow, true);
        var pl = cpSkipNum($scope.settingsUi.cpSkipPitLaps, true);
        if (!fromButton && (w === null || s === null || l === null || win === null || pl === null)) { return; }
        if (w === null) { w = $scope.cpSkipWarnings; }
        if (s === null) { s = $scope.cpSkipPenaltySec; }
        if (l === null) { l = $scope.cpSkipLiftSec; }
        if (win === null) { win = $scope.cpSkipLiftWindow; }
        if (pl === null) { pl = $scope.cpSkipPitLaps; }
        bngApi.engineLua('raceManager.setCheckpointSkip(' + (enabled ? 'true' : 'false') + ', '
          + w + ', ' + luaStr(type) + ', ' + s + ', ' + l + ', ' + win + ', '
          + luaStr(pitServe || $scope.cpSkipPitServe) + ', ' + pl + ', '
          + luaStr(liftUnserved || $scope.cpSkipLiftUnserved) + ')');
      }
      $scope.toggleCpSkip = function () {
        sendCpSkip(!$scope.cpSkipEnabled, $scope.cpSkipType, true);
      };
      $scope.setCpSkipType = function (type) {
        if (type !== 'time' && type !== 'lift' && type !== 'liftAndTime') { return; }
        sendCpSkip($scope.cpSkipEnabled, type, true);
      };
      $scope.setCpSkipPitServe = function (mode) {
        if (mode !== 'off' && mode !== 'optional' && mode !== 'required') { return; }
        sendCpSkip($scope.cpSkipEnabled, $scope.cpSkipType, true, mode);
      };
      $scope.applyCpSkip = function () {
        sendCpSkip($scope.cpSkipEnabled, $scope.cpSkipType, false);
      };
      $scope.setCpSkipLiftUnserved = function (mode) {
        if (mode !== 'time' && mode !== 'black') { return; }
        sendCpSkip($scope.cpSkipEnabled, $scope.cpSkipType, true, null, mode);
      };
      // A black flag with nowhere to serve it runs as time, and the panel says so.
      $scope.cpSkipLiftNoStalls = function () {
        return $scope.cpSkipEnabled && $scope.cpSkipHasLift()
          && $scope.cpSkipLiftUnserved === 'black' && !$scope.cpSkipPitStalls;
      };

      // BLACK FLAGS: the rule, applied as typed. A blank box is mid-edit.
      $scope.applyBlackFlag = function () {
        var s = cpSkipNum($scope.settingsUi.bfSeconds, true);
        var l = cpSkipNum($scope.settingsUi.bfLaps, true);
        if (s === null || l === null) { return; }
        bngApi.engineLua('raceManager.setBlackFlag(' + s + ', ' + l + ')');
      };
      $scope.bfLabel = function () {
        var n = $scope.bf.laps;
        return 'Stop in a pit stall: the usual stop + ' + $scope.bf.seconds + 's, within '
          + n + ' lap' + (n === 1 ? '' : 's') + ', or disqualified';
      };

      // RACE CONTROL on one driver, from the strip under the session controls.
      // The server checks it all again and answers a refusal in chat.
      $scope.stewardShown = function () {
        return $scope.isAdmin && $scope.isMode('race')
          && (($scope.sessionKind === 'race' && $scope.phase === 'racing')
            || ($scope.sessionKind === 'quali' && $scope.phase === 'qualifying'));
      };
      // Who can be ruled on: a car racing (any of the three) or home (DQ), and
      // in qualifying none. Then who can be put in: connected, out of the
      // session (a DNF, a mid-session arrival, a driver left off) and not
      // sitting it out. From every row: a driver left off is on no board.
      $scope.stewardDrivers = function () {
        var out = [], race = $scope.sessionKind === 'race', rows = $scope.everyDriver || [];
        for (var i = 0; i < rows.length; i++) {
          var d = rows[i];
          if (race && (d.status === 'racing' || d.status === 'finished')) { out.push(d); }
          else if (putInCandidate(d)) { out.push(d); }
        }
        return out;
      };
      function putInCandidate(d) {
        return !d.away && !d.spectating && (d.status === 'dnf' || d.status === 'waiting');
      }
      // The lap they left on, as the board numbers it.
      $scope.leftOnLap = function (d) {
        if ($scope.sessionKind !== 'quali') { return $scope.raceLapNumber(d); }
        return Math.max(1, (d.currentLap || 0) - ($scope.qualiOutLap ? 1 : 0));
      };
      $scope.stewardPick = function (row) {
        $scope.stewardUi.pid = row.id;
        $scope.stewardUi.menu = false;
        $scope.stewardUi.confirm = false;
        $scope.revUi.report = null;
      };
      $scope.stewardRow = function () {
        var id = $scope.stewardUi.pid, rows = $scope.everyDriver || [];
        for (var i = 0; i < rows.length; i++) {
          if (rows[i].id === id) { return rows[i]; }
        }
        return null;
      };
      $scope.stewardCan = function (action) {
        var r = $scope.stewardRow();
        if (!r) { return false; }
        if (action === 'putin') { return putInCandidate(r) && !$scope.pointToPoint; }
        if ($scope.sessionKind !== 'race') { return false; }
        if (action === 'black') { return r.status === 'racing' && $scope.bf.stalls > 0; }
        if (action === 'clear') { return r.blackFlag !== undefined && r.blackFlag !== null; }
        // A lap: a car racing on a circuit, past the pace lap and not on its
        // way to the line, with the caution official if one is out. Taken
        // only under green, and never below lap 1.
        if (action === 'lapup' || action === 'lapdown') {
          if (r.status !== 'racing' || r.joinOut || $scope.pointToPoint
              || $scope.pacing || $scope.cautionPending) { return false; }
          if (action === 'lapdown') { return !$scope.caution && $scope.raceLapNumber(r) > 1; }
          return true;
        }
        if (action === 'untime') {
          return (r.status === 'racing' || r.status === 'finished') && $scope.stewardPenalty(r) > 0;
        }
        // A place under the caution: a car on track whose place has locked,
        // and not in the pits. Up or down only within its own lap.
        if (action === 'place' || action === 'placeup' || action === 'placedown') {
          if (!$scope.caution || r.status !== 'racing' || r.cautionDown === undefined
              || r.cautionDown === null || r.pitRejoin || !r.position) { return false; }
          if (action === 'place') { return true; }
          var near = stewardNeighbour(r, action === 'placeup' ? -1 : 1);
          return !!near && (near.cautionDown || 0) === (r.cautionDown || 0) && !near.pitRejoin;
        }
        return r.status === 'racing' || r.status === 'finished';
      };
      // Every second of time penalty on a car: its penalty seconds and a missed
      // pit stop's.
      $scope.stewardPenalty = function (r) {
        return r ? (Number(r.penaltySeconds) || 0) + (Number(r.pitStopPenalty) || 0) : 0;
      };
      $scope.stewardLapTitle = function (n) {
        if (n < 0) {
          return $scope.caution ? 'A lap is taken under green: take it after the restart'
            : 'Take a lap off this driver: they are placed by their new race distance at once';
        }
        return $scope.caution
          ? 'Give this driver a lap back. Under caution it counts once they are at the tail of their new lap, as the free pass does'
          : 'Give this driver a lap back (one the free pass or laps back missed). It counts at once: they are placed by their new race distance';
      };
      $scope.stewardLap = function (n) {
        var r = $scope.stewardRow();
        if (!r || !$scope.stewardCan(n < 0 ? 'lapdown' : 'lapup')) { return; }
        bngApi.engineLua('raceManager.stewardLap(' + Number(r.id) + ', ' + (n < 0 ? -1 : 1) + ', '
          + luaStr($scope.stewardUi.reason || '') + forReport() + ')');
      };
      // The car one place above (-1) or below (+1) on the board.
      function stewardNeighbour(r, step) {
        var want = (r.position || 0) + step, rows = $scope.everyDriver || [];
        for (var i = 0; i < rows.length; i++) {
          if (rows[i].position === want && rows[i].status === 'racing') { return rows[i]; }
        }
        return null;
      }
      // -1 up one, +1 down one, 0 to the P typed.
      $scope.stewardPlace = function (step) {
        var r = $scope.stewardRow();
        var what = step < 0 ? 'placeup' : (step > 0 ? 'placedown' : 'place');
        if (!r || !$scope.stewardCan(what)) { return; }
        var pos = step === 0 ? cpSkipNum($scope.stewardUi.place, true) : r.position + step;
        if (pos === null || pos < 1) { return; }
        bngApi.engineLua('raceManager.stewardPlace(' + Number(r.id) + ', ' + Number(pos) + ', '
          + luaStr($scope.stewardUi.reason || '') + ')');
        if (step === 0) { $scope.stewardUi.place = null; }
      };
      $scope.stewardTime = function (sign) {
        var r = $scope.stewardRow();
        if (!r || !$scope.stewardCan(sign < 0 ? 'untime' : 'time')) { return; }
        var s = cpSkipNum($scope.stewardUi.penalty, false);
        if (s === null) { s = 5; }
        s = Math.min(Math.max(Math.abs(s), 0.1), 600);
        bngApi.engineLua('raceManager.stewardTime(' + Number(r.id) + ', ' + (sign < 0 ? -s : s) + ', '
          + luaStr($scope.stewardUi.reason || '') + forReport() + ')');
      };
      $scope.stewardBlackTitle = function () {
        if (!$scope.bf.stalls) { return 'Needs pit stalls: the loaded layout has none to serve one in'; }
        return 'Stop in a pit stall for the seconds here (empty: ' + $scope.bf.seconds + 's) within '
          + $scope.bf.laps + ' lap' + ($scope.bf.laps === 1 ? '' : 's') + ', or disqualified';
      };
      $scope.steward = function (action) {
        var r = $scope.stewardRow();
        if (!r || !$scope.stewardCan(action)) { return; }
        var s = cpSkipNum($scope.stewardUi.seconds, true);
        bngApi.engineLua('raceManager.steward(' + Number(r.id) + ', ' + luaStr(action) + ', '
          + (s === null ? 'nil' : s) + ', ' + luaStr($scope.stewardUi.reason || '') + forReport() + ')');
        $scope.stewardUi.confirm = false;
      };
      // Required with nowhere to stop runs as Optional, and the panel says so.
      $scope.cpSkipPitNoStalls = function () {
        return $scope.cpSkipEnabled && $scope.cpSkipPitServe !== 'off' && !$scope.cpSkipPitStalls;
      };
      // How the rule line ends while penalty seconds can be served.
      function cpSkipPitTail() {
        if ($scope.cpSkipPitMode === 'required') {
          var n = $scope.cpSkipPitLaps;
          return '; serve the seconds in the pits within ' + n + ' lap' + (n === 1 ? '' : 's') + ' or DSQ';
        }
        return $scope.cpSkipPitMode === 'optional' ? '; the seconds can be served in the pits' : '';
      }
      $scope.cpSkipHasLift = function () {
        return $scope.cpSkipType === 'lift' || $scope.cpSkipType === 'liftAndTime';
      };
      // The seconds box means the penalty in Time mode, and what an unserved
      // lift becomes in Lift mode (both, in Lift + time).
      $scope.cpSkipSecLabel = function () {
        return $scope.cpSkipType === 'lift' ? 'If not served (s)' : 'Penalty per skip (s)';
      };
      // The rule, in one line, as the results file says it.
      $scope.cpSkipLabel = function () {
        if (!$scope.cpSkipEnabled) { return 'Off: a cut leaves the car armed on the gate it missed'; }
        var w = $scope.cpSkipWarnings;
        var head = w === 0 ? 'No warnings: ' : (w + ' warning' + (w === 1 ? '' : 's') + ', then ');
        var pen = '+' + Number($scope.cpSkipPenaltySec).toFixed(1) + 's';
        var lift = 'lift ' + Number($scope.cpSkipLiftSec).toFixed(1) + 's';
        var black = $scope.cpSkipLiftUnserved === 'black' && $scope.cpSkipPitStalls > 0;
        var serve = ' (serve within ' + $scope.cpSkipLiftWindow + 's or '
          + (black ? 'a black flag)' : pen + ($scope.cpSkipType === 'liftAndTime' ? ' more)' : ')'));
        var tail = cpSkipPitTail();
        if ($scope.cpSkipType === 'lift') { return head + lift + serve + tail; }
        if ($scope.cpSkipType === 'liftAndTime') { return head + pen + ' and ' + lift + serve + tail; }
        return head + pen + ' per skipped checkpoint' + tail;
      };
      // The board's black flag badge: the stop, the lap (blackBy counts crossings)
      // and why.
      $scope.blackTitle = function (row) {
        return 'Black flag: stop in a pit stall for ' + (row.blackFlag || 0) + 's by lap '
          + (row.blackBy ? racingLap(row.blackBy) : '?') + ', or disqualified'
          + (row.blackWhy ? ' (' + row.blackWhy + ')' : '');
      };
      // The board's badges. nil on the wire is 0. ONE penalty badge: checkpoint
      // skips and missed mandatory pit stops add up, as in the classification.
      $scope.penaltyLabel = function (row) {
        return '+' + (Number(row.penaltySeconds || 0) + Number(row.pitStopPenalty || 0)).toFixed(1) + 's';
      };
      $scope.penaltyTitle = function (row) {
        var pen = Number(row.penaltySeconds || 0), pit = Number(row.pitStopPenalty || 0);
        var parts = [];
        if (pen > 0) { parts.push('+' + pen.toFixed(1) + 's for checkpoint skips and black flags'); }
        if (pit > 0) { parts.push('+' + pit.toFixed(1) + 's for mandatory pit stops not made'); }
        return 'Time penalties: ' + parts.join(', ') + '. Added to the race time in the final '
          + 'classification, not to the order on the road.';
      };
      $scope.cpWarnShown = function (row) {
        return $scope.cpSkipEnabled && $scope.cpSkipWarnings > 0 && (row.checkpointWarningsUsed || 0) > 0;
      };
      $scope.cpWarnLabel = function (row) {
        return 'W ' + (row.checkpointWarningsUsed || 0) + '/' + $scope.cpSkipWarnings;
      };
      // This driver's own black flag, for the driver bar.
      $scope.myBlackLabel = function () {
        var b = $scope.myBlack;
        if (!b) { return ''; }
        return 'STOP ' + (b.sec || 0) + 's \u00b7 PIT BY LAP ' + (b.by || '?');
      };
      // This driver's own readout: warnings, penalty, and a lift being served.
      $scope.myCpLabel = function () {
        var m = $scope.myCpSkip;
        if (!m) { return ''; }
        var parts = [];
        if ($scope.cpSkipWarnings > 0 && m.warn > 0) { parts.push('W ' + m.warn + '/' + $scope.cpSkipWarnings); }
        if (m.missed) {
          parts.push('PIT NOT SERVED: DSQ');
        } else if (m.pen > 0) {
          // Where the seconds can still go: a stop, by a lap, or the race time.
          var pen = '+' + Number(m.pen).toFixed(1) + 's';
          // A reset's seconds are on a window of their own: the sooner one shows.
          var by = (m.pitMode === 'required' && typeof m.serveBy === 'number') ? m.serveBy : null;
          if (typeof m.resetBy === 'number' && (by === null || m.resetBy < by)) { by = m.resetBy; }
          if (by !== null) { pen += ' PIT BY LAP ' + by; }
          else if (m.pitMode === 'optional'
                   || (m.resetOwed > 0 && $scope.resetRule.mode === 'optional')) { pen += ' (PIT TO CLEAR)'; }
          parts.push(pen);
        }
        if (m.lift > 0) {
          var s = 'LIFT' + (m.lift > 1 ? ' x' + m.lift : '');
          if (typeof m.liftLeft === 'number') { s += ' ' + m.liftLeft.toFixed(1) + 's'; }
          if (typeof m.window === 'number') { s += ' (' + Math.ceil(m.window) + 's to serve)'; }
          parts.push(s);
        }
        return parts.join(' \u00b7 ');
      };

      // Module 1: what a legal reset does - repair in place or respawn at the
      // last checkpoint crossed.
      $scope.setResetMode = function (mode) {
        bngApi.engineLua('raceManager.setResetMode("'
          + (mode === 'checkpoint' ? 'checkpoint' : 'inplace') + '")');
      };
      $scope.setResetRefuel = function (on) {
        bngApi.engineLua('raceManager.setResetRefuel(' + (on === true) + ')');
      };

      // The badge on an unscored lap, three different facts:
      //   quali    thrown away: not timed, not one of the promised laps
      //   pace     the formation lap: on top of the distance
      //   standing a race's first lap off the grid: counts, only its time dropped
      // The badge is qualifying-only now; the race arms are KEPT (a league may
      // want them back: drop the `sessionKind` test on rm-out-badge).
      $scope.outLapLabel = function () {
        if ($scope.sessionKind === 'quali') { return 'OUT LAP'; }
        if ($scope.paceLap) { return 'PACE LAP: NOT SCORED'; }
        return 'LAP 1: NOT TIMED';
      };
      $scope.outLapNote = function () {
        if ($scope.sessionKind === 'quali') {
          return 'Out lap: not timed, not scored, not counted.';
        }
        if ($scope.paceLap) {
          return 'The formation lap: not timed, and not one of the race laps. '
            + 'Your lap 1 starts as you cross the line.';
        }
        return 'Counts toward the distance, but sets no lap time.';
      };

      // Race control: neutralise the race, and go racing again.
      $scope.callCaution = function () {
        bngApi.engineLua('raceManager.caution()');
      };
      $scope.callRestart = function () {
        bngApi.engineLua('raceManager.restart()');
      };
      // Wave a called restart off. Only the call goes: the race stays under
      // caution and the board stays frozen.
      $scope.cancelRestart = function () {
        bngApi.engineLua('raceManager.cancelRestart()');
      };
      // The caution rule, for the next caution called (refused while one is out).
      $scope.setCautionMode = function (mode) {
        if (mode !== 'line' && mode !== 'call') { return; }
        bngApi.engineLua('raceManager.setCautionMode(' + luaStr(mode) + ')');
      };
      // What the Caution button and the frozen badge say, by the rule.
      $scope.cautionButtonTitle = function () {
        return $scope.cautionMode === 'call'
          ? 'Full-course yellow. Positions freeze where the field is right now; a pass under it does not count.'
          : 'Full-course yellow. The field races back to the line and positions lock as each driver completes the lap the leader is on.';
      };
      $scope.cautionFrozenTitle = function () {
        return $scope.cautionMode === 'call'
          ? 'Full-course caution: hold position, no overtaking. Places are frozen where the field was when it was called.'
          : 'Full-course caution: hold position, no overtaking. Places are locked in the order the field came back to the line.';
      };
      // THE CAUTION SPEED. The box is in this admin's units; units unknown, the
      // unit it was set in. Whole numbers, converted from the unit it was set in.
      var cautionSpeedShown = null, cautionGapShown = null;
      function speedIn(v, from, to) {
        if (from === to) { return v; }
        return Math.round(from === 'mph' ? v * 1.609344 : v / 1.609344);
      }
      $scope.cautionSpeedUnit = function () {
        return $scope.myUnits || $scope.cautionSpeed.unit;
      };
      // Applied as typed. Blank or out of range is mid-edit.
      $scope.applyCautionSpeed = function () {
        var v = Number($scope.settingsUi.cautionSpeed);
        if ($scope.settingsUi.cautionSpeed === null || $scope.settingsUi.cautionSpeed === undefined
            || !isFinite(v)) { return; }
        v = Math.round(v);
        if (v < 10 || v > 200) { return; }
        cautionSpeedShown = v;
        bngApi.engineLua('raceManager.setCautionSpeed(' + v + ', ' + luaStr($scope.cautionSpeedUnit()) + ')');
      };
      // No finish under caution: caution laps in the last N do not count.
      // Applied as typed; blank or out of range is mid-edit.
      $scope.applyCautionLastLaps = function () {
        var v = Number($scope.settingsUi.cautionLastLaps);
        if ($scope.settingsUi.cautionLastLaps === null || $scope.settingsUi.cautionLastLaps === undefined
            || !isFinite(v)) { return; }
        v = Math.round(v);
        if (v < 0 || v > 50) { return; }
        bngApi.engineLua('raceManager.setCautionLastLaps(' + v + ')');
      };
      // Green-white-checkered: restarts allowed, 0 off. Applied as typed.
      $scope.applyGwcAttempts = function () {
        var v = Number($scope.settingsUi.gwcAttempts);
        if ($scope.settingsUi.gwcAttempts === null || $scope.settingsUi.gwcAttempts === undefined
            || !isFinite(v)) { return; }
        v = Math.round(v);
        if (v < 0 || v > 10) { return; }
        bngApi.engineLua('raceManager.setGwcAttempts(' + v + ')');
      };
      // Race control's +1 / -1 lap: a lap race running, the flag not out.
      $scope.canAdjustLaps = function () {
        return $scope.isAdmin && $scope.phase === 'racing' && $scope.sessionKind !== 'quali'
          && $scope.raceMode !== 'timed' && !$scope.pointToPoint && !$scope.flagOut;
      };
      $scope.adjustLaps = function (n) {
        bngApi.engineLua('raceManager.adjustLaps(' + (n > 0 ? 1 : -1) + ')');
      };
      $scope.toggleCautionSpeedWarn = function () {
        bngApi.engineLua('raceManager.setCautionSpeedWarn(' + (!$scope.cautionSpeed.warn) + ')');
      };
      $scope.toggleCautionSpeedLimiter = function () {
        bngApi.engineLua('raceManager.setCautionSpeedLimiter(' + (!$scope.cautionSpeed.limiter) + ')');
      };
      $scope.toggleCautionSpeedLeader = function () {
        bngApi.engineLua('raceManager.setCautionSpeedLeader(' + (!$scope.cautionSpeed.leader) + ')');
      };
      // Who a caution holds: 'field', 'pack' (the safety car) or 'leader'.
      $scope.cautionHold = function () {
        var c = $scope.cautionSpeed;
        return !c.leader ? 'field' : (c.only ? 'leader' : 'pack');
      };
      $scope.setCautionHold = function (mode) {
        if (mode !== 'field' && mode !== 'pack' && mode !== 'leader') { return; }
        bngApi.engineLua('raceManager.setCautionHold(' + luaStr(mode) + ')');
      };
      $scope.applyCautionCatchGap = function () {
        var v = Number($scope.settingsUi.cautionCatchGap);
        if ($scope.settingsUi.cautionCatchGap === null || $scope.settingsUi.cautionCatchGap === undefined
            || !isFinite(v)) { return; }
        v = Math.round(v);
        if (v < 10 || v > 200) { return; }
        cautionGapShown = v;
        bngApi.engineLua('raceManager.setCautionCatchGap(' + v + ')');
      };
      // THE PIT LANE SPEED, the same way as the caution speed: this admin's
      // units, applied as typed, blank or out of range mid-edit.
      var pitSpeedShown = null, pitRadiusShown = null;
      $scope.pitSpeedUnit = function () {
        return $scope.myUnits || $scope.pitSpeed.unit;
      };
      $scope.applyPitSpeed = function () {
        var v = Number($scope.settingsUi.pitSpeed);
        if ($scope.settingsUi.pitSpeed === null || $scope.settingsUi.pitSpeed === undefined
            || !isFinite(v)) { return; }
        v = Math.round(v);
        if (v < 10 || v > 200) { return; }
        pitSpeedShown = v;
        bngApi.engineLua('raceManager.setPitSpeed(' + v + ', ' + luaStr($scope.pitSpeedUnit()) + ')');
      };
      $scope.applyPitLaneRadius = function () {
        var v = Number($scope.settingsUi.pitLaneRadius);
        if ($scope.settingsUi.pitLaneRadius === null || $scope.settingsUi.pitLaneRadius === undefined
            || !isFinite(v)) { return; }
        v = Math.round(v);
        if (v < 5 || v > 100) { return; }
        pitRadiusShown = v;
        bngApi.engineLua('raceManager.setPitLaneRadius(' + v + ')');
      };
      $scope.togglePitSpeedLimiter = function () {
        bngApi.engineLua('raceManager.setPitSpeedLimiter(' + (!$scope.pitSpeed.limiter) + ')');
      };
      // The free pass rule, for the next caution called.
      $scope.toggleLuckyDog = function () {
        bngApi.engineLua('raceManager.setLuckyDog(' + (!$scope.luckyDog) + ')');
      };
      // Blue flags for the whole field, on or off, any time.
      $scope.toggleBlueFlags = function () {
        bngApi.engineLua('raceManager.setBlueFlags(' + (!$scope.blueFlags) + ')');
      };
      // Laps back: every lapped car, every caution. Covers the free pass.
      $scope.toggleLapsBack = function () {
        bngApi.engineLua('raceManager.setLapsBack(' + (!$scope.lapsBack) + ')');
      };
      // Only while a race runs (nothing to neutralise before the lights, no order
      // in qualifying).
      $scope.cautionAvailable = function () {
        return $scope.phase === 'racing' && $scope.sessionKind !== 'quali'
          && !$scope.pacing;
      };
      // GREEN NOW: the pace lap's manual green, and the early restart under a
      // caution (the server's green on a neutralised race is the restart). Not
      // under a red, whose own button lifts it first.
      $scope.greenNowShown = function () {
        if ($scope.flag === 'red' || $scope.phase !== 'racing') { return false; }
        if ($scope.pacing) { return true; }
        return $scope.cautionAvailable() && !!($scope.caution || $scope.cautionPending);
      };
      $scope.greenNowTitle = function () {
        if ($scope.pacing) {
          return 'End the formation lap now and go racing. Use it when the field will never bring its leader back to the line.';
        }
        if ($scope.cautionPending) {
          return 'Withdraw the caution now: the field is still racing back to the line, so nothing is frozen yet.';
        }
        return 'Go green now, without waiting for the leader to reach the line. The board goes back to the road at once, as at any restart.';
      };

      // Module 6: the heat program.
      $scope.applyHeats = function () {
        bngApi.engineLua('raceManager.setHeats('
          + (parseInt($scope.settingsUi.heats, 10) || 0) + ', '
          + (parseInt($scope.settingsUi.transfer, 10) || 0) + ', '
          + (parseInt($scope.settingsUi.heatLaps, 10) || 0) + ')');
      };
      $scope.drawHeats = function () {
        bngApi.engineLua('raceManager.drawHeats()');
      };
      // What the NEXT draw is seeded on. Changing it does not redraw: the draw
      // is its own button, and a seed change with no draw behind it has changed
      // nothing about tonight.
      $scope.setHeatDraw = function (mode) {
        bngApi.engineLua("raceManager.setHeatDraw('" + mode + "')");
      };
      $scope.setHeatCurrent = function (heat) {
        bngApi.engineLua('raceManager.setHeatCurrent(' + (parseInt(heat, 10) || 0) + ')');
      };
      // The heats to offer in the picker, as a real array: ng-repeat cannot
      // count, and building it here keeps the template free of arithmetic.
      $scope.heatList = function () {
        var out = [];
        for (var i = 1; i <= $scope.heatCount; i++) { out.push(i); }
        return out;
      };
      // What the next session IS, said in words. "Heat 2 of 3" and "Feature"
      // are the two things an admin needs to be sure of before pressing
      // Generate Grid, and the difference is who ends up on the track.
      $scope.heatLabel = function () {
        if (!$scope.heatCount) { return 'No heat program'; }
        var laps = $scope.heatLaps > 0
          ? (' \u00b7 ' + $scope.heatLaps + ' laps') : '';
        if (!$scope.heatCurrent) {
          return 'Feature - the whole field \u00b7 ' + $scope.totalLaps + ' laps';
        }
        return 'Heat ' + $scope.heatCurrent + ' of ' + $scope.heatCount + laps;
      };
      // A driver's own line: which heat they are in and whether they got out of
      // it. Nothing at all when no program is running.
      $scope.myHeatLabel = function (row) {
        if (!$scope.heatCount || !row || !row.heat) { return ''; }
        var s = 'H' + row.heat;
        if (row.heatPos) { s += ' P' + row.heatPos; }
        if (row.transferred === true) { s += ' \u2713'; }
        return s;
      };

      // Module 5: arm/disarm the pace lap for the next race.
      $scope.togglePaceLap = function () {
        bngApi.engineLua('raceManager.setPaceLap(' + (!$scope.paceLap) + ')');
      };

      // Module 2: arm/disarm the joker lap requirement.
      $scope.toggleJoker = function () {
        bngApi.engineLua('raceManager.setJokerEnabled(' + (!$scope.jokerEnabled) + ')');
      };
      // What a second joker run costs. A blank box is mid-edit: nothing is sent.
      $scope.setJokerExtra = function (mode) {
        var s = parseFloat($scope.settingsUi.jokerExtraSecs);
        if (isNaN(s)) { s = $scope.jokerExtra.seconds; }
        if (mode !== 'time' && mode !== 'dsq') { mode = $scope.jokerExtra.mode; }
        bngApi.engineLua('raceManager.setJokerExtra(' + luaStr(mode) + ', ' + s + ')');
      };
      $scope.applyJokerExtra = function () {
        if (isNaN(parseFloat($scope.settingsUi.jokerExtraSecs))) { return; }
        $scope.setJokerExtra();
      };
      $scope.toggleJokerLap1 = function () {
        bngApi.engineLua('raceManager.setJokerLap1(' + (!$scope.jokerLap1) + ')');
      };

      // The free start, and what a jump start costs.
      $scope.toggleFreeStart = function () {
        bngApi.engineLua('raceManager.setFreeStart(' + (!$scope.freeStart) + ')');
      };
      $scope.setJumpStart = function (mode) {
        var s = parseFloat($scope.settingsUi.jumpSecs);
        if (isNaN(s)) { s = $scope.jumpStart.seconds; }
        if (mode !== 'time' && mode !== 'joker') { mode = $scope.jumpStart.mode; }
        bngApi.engineLua('raceManager.setJumpStart(' + luaStr(mode) + ', ' + s + ')');
      };
      $scope.applyJumpStart = function () {
        if (isNaN(parseFloat($scope.settingsUi.jumpSecs))) { return; }
        $scope.setJumpStart();
      };

      // The reset penalty. One call carries what changed; nil leaves the rest.
      function sendResetPenalty(fields) {
        var f = fields || {}, ui = $scope.settingsUi;
        function arg(v) { return v === undefined || v === null ? 'nil' : v; }
        var secs = parseFloat(ui.resetPenSecs), laps = parseInt(ui.resetPenLaps, 10),
            before = parseInt(ui.resetTailBefore, 10);
        bngApi.engineLua('raceManager.setResetPenalty('
          + arg(f.enabled) + ', '
          + (isNaN(secs) ? 'nil' : secs) + ', '
          + (f.serve ? luaStr(f.serve) : 'nil') + ', '
          + (isNaN(laps) ? 'nil' : laps) + ', '
          + arg(f.tail) + ', '
          + (isNaN(before) ? 'nil' : before) + ')');
      }
      $scope.toggleResetPenalty = function () {
        sendResetPenalty({ enabled: !$scope.resetRule.enabled });
      };
      $scope.setResetServe = function (v) {
        if (v !== 'required' && v !== 'optional' && v !== 'off') { return; }
        sendResetPenalty({ serve: v });
      };
      $scope.toggleResetTail = function () {
        sendResetPenalty({ tail: !$scope.resetRule.tail });
      };
      $scope.applyResetPenalty = function () {
        var ui = $scope.settingsUi;
        if (isNaN(parseFloat(ui.resetPenSecs)) || isNaN(parseInt(ui.resetPenLaps, 10))
            || isNaN(parseInt(ui.resetTailBefore, 10))) { return; }
        sendResetPenalty();
      };
      // Required with nowhere to stop runs as Optional, as the cut rule does.
      $scope.resetPitNoStalls = function () {
        var r = $scope.resetRule;
        return r.enabled && r.serve === 'required' && r.seconds > 0 && r.mode !== 'required';
      };
      $scope.resetPenaltyLabel = function () {
        var r = $scope.resetRule;
        if (!r.enabled) { return 'A reset costs nothing but the time it takes'; }
        var p = [];
        if (!(r.seconds > 0)) { p.push('No time'); }
        else {
          var t = '+' + r.seconds + 's';
          if (r.mode === 'required') { t += ', served in the pits within ' + plural(r.laps, 'lap') + ' or DSQ'; }
          else if (r.mode === 'optional') { t += ', can be served in the pits'; }
          else { t += ' on the race time'; }
          p.push(t);
        }
        if (r.tail) {
          p.push('under caution the tail of their lap'
            + (r.before > 0 ? ' (resets ' + r.before + 's before the call too)' : ''));
        }
        return p.join('; ');
      };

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

      // No applyWidth / applyHeight: the global gate size is gone. A gate takes
      // its size when it is placed, inherits it from the gate before, and is
      // edited on its own row -- so resizing one gate can never move another.

      $scope.setGridMode = function (mode) {
        bngApi.engineLua('raceManager.setGridMode("' + mode + '")');
      };
      $scope.gridModeLabel = function () {
        if ($scope.gridMode === 'random')  { return 'Random draw'; }
        if ($scope.gridMode === 'custom')  { return 'Custom order'; }
        if ($scope.gridMode === 'reverse') { return 'Reversed quali order'; }
        return 'Qualifying order';
      };
      // The qualifying order is the grid only under 'quali'.
      $scope.qualiOrderIsGrid = function () { return $scope.gridMode === 'quali'; };
      // Custom grid: pin one driver to one slot.
      $scope.pinGridSlot = function (row) {
        var n = parseInt($scope.gridUi.slot[row.id], 10);
        if (!n || n < 1) { return; }
        bngApi.engineLua('raceManager.setDriverGridSlot(' + row.id + ', ' + n + ')');
      };
      // The custom-order boxes only make sense before the lights go out.
      $scope.canEditGrid = function () {
        return $scope.isAdmin && $scope.gridMode === 'custom'
          && $scope.phase !== 'countdown' && $scope.phase !== 'racing';
      };
      $scope.toggleNametags = function () {
        bngApi.engineLua('raceManager.setNametags(' + (!$scope.nametags) + ')');
      };
      $scope.toggleGhostQuali = function () {
        bngApi.engineLua('raceManager.setGhostQuali(' + (!$scope.ghostQuali) + ')');
      };
      $scope.toggleGhostQualiInvisible = function () {
        bngApi.engineLua('raceManager.setGhostQuali(' + $scope.ghostQuali + ', '
          + (!$scope.ghostQualiInvisible) + ')');
      };
      $scope.toggleDrafting = function () {
        bngApi.engineLua('raceManager.setDrafting(' + (!$scope.drafting) + ')');
      };
      // Hit scoring. One list for both the race's fold and the derby's settings:
      // `derby` marks what only a derby has, `list` what the contacts list uses
      // and `only` what nothing else does.
      $scope.hitFields = [
        { key: 'hitLight', label: 'Light', unit: 'pts', max: 100, step: 0.5, tip: 'Points for a light hit: closing slower than a medium one' },
        { key: 'hitMedium', label: 'Medium', unit: 'pts', max: 100, step: 0.5, tip: 'Points for a medium hit' },
        { key: 'hitHeavy', label: 'Heavy', unit: 'pts', max: 100, step: 0.5, tip: 'Points for a heavy hit' },
        { key: 'hitMutual', label: 'Mutual hit', unit: '% each', max: 100, step: 5, tip: 'When neither car clearly hit the other, each gets this much of the points' },
        { key: 'hitTakedown', label: 'Takedown', unit: 'pts', max: 100, step: 0.5, derby: true, tip: 'Points for putting a car out, or for costing it a life' },
        { key: 'hitTakedownSeconds', label: 'Takedown within', unit: 's', min: 1, max: 30, step: 1, derby: true, tip: 'How long before the car stopped for good, or left the arena, the hit may have been' },
        { key: 'hitOut', label: 'Car already out', unit: 'pts', max: 100, step: 0.5, tip: 'Points for hitting a car that is already out' },
        { key: 'hitRepeatSeconds', label: 'Same car again', unit: 's', max: 60, step: 1, tip: 'Hitting the same car again scores nothing until this long after it last did' },
        { key: 'hitMediumKph', label: 'Medium from', unit: 'km/h', min: 1, max: 300, step: 1, list: true, tip: 'The closing speed that makes a contact medium. The hit scores and the contacts list share it' },
        { key: 'hitHeavyKph', label: 'Heavy from', unit: 'km/h', min: 1, max: 300, step: 1, list: true, tip: 'The closing speed that makes a contact heavy. The hit scores and the contacts list share it' },
        { key: 'incidentSeconds', label: 'Incident within', unit: 's', min: 1, max: 15, step: 1, list: true, only: true, tip: 'A light contact becomes an incident when a car in it spins, leaves the track, stops, resets or loses a place this soon after' }
      ];
      // A box keeps what is being typed: it follows the server only while it
      // still holds what the server last said.
      var hitSeen = {};
      function seedHitRules(rules) {
        $scope.hitRules = rules;
        $scope.hitFields.forEach(function (f) {
          var v = rules[f.key];
          if (hitSeen[f.key] === undefined || $scope.hitUi.v[f.key] === hitSeen[f.key]) { $scope.hitUi.v[f.key] = v; }
          hitSeen[f.key] = v;
        });
      }
      $scope.hitToggle = function (key) {
        if ($scope.hitRules) { bngApi.engineLua('raceManager.setHitRule("' + key + '", ' + (!$scope.hitRules[key]) + ')'); }
      };
      $scope.hitApply = function (key) {
        var v = $scope.hitUi.v[key];
        if (typeof v === 'number' && isFinite(v)) { bngApi.engineLua('raceManager.setHitRule("' + key + '", ' + v + ')'); }
      };
      // One figure off a row's score: n hits, p points, t takedowns.
      $scope.hitNum = function (row, key) {
        return row && row.hit && row.hit[key] ? Math.round(row.hit[key] * 10) / 10 : 0;
      };
      // Race control's contacts list (RM_Incidents, admins only). `rows` is built
      // as the list arrives: ng-repeat over a fresh array never settles.
      $scope.incidents = { on: false, count: 0, incidents: 0, list: [] };
      $scope.incUi = { open: loadPref('incidentsOpen', true) !== false, only: loadPref('incidentsOnly', false) === true, rows: [] };
      function incidentRows() {
        $scope.incUi.rows = $scope.incidents.list.filter(function (r) { return r.inc || !$scope.incUi.only; });
      }
      $scope.$on('RaceManagerIncidents', function (event, data) {
        $scope.$evalAsync(function () {
          if (!data || typeof data !== 'object') { return; }
          var list = toArray(data.list);
          list.forEach(function (r) { r.why = toArray(r.why); });
          $scope.incidents = { on: data.on === true, count: data.count || 0, incidents: data.incidents || 0, list: list };
          incidentRows();
        });
      });
      $scope.incidentsShown = function () {
        return $scope.isAdmin && $scope.isMode('race') && $scope.incidents.on;
      };
      $scope.incidentsSum = function () {
        var c = $scope.incidents;
        if (!c.count) { return 'None yet'; }
        return c.count + (c.count === 1 ? ' contact, ' : ' contacts, ') + c.incidents + (c.incidents === 1 ? ' incident' : ' incidents');
      };
      $scope.incidentsOnly = function () {
        $scope.incUi.only = !$scope.incUi.only;
        savePref('incidentsOnly', $scope.incUi.only);
        incidentRows();
      };
      $scope.incidentsFold = function () {
        $scope.incUi.open = !$scope.incUi.open;
        savePref('incidentsOpen', $scope.incUi.open);
      };
      // Each driver's own lap when they were not on the same one.
      $scope.incidentLap = function (r) {
        if (!r.lapA || !r.lapB || r.lapA === r.lapB) { return r.lapA || r.lapB || ''; }
        return r.lapA + ' / ' + r.lapB;
      };
      // `by` is a player id, and the first player's is 0.
      function hasCause(r) { return r.by !== undefined && r.by !== null; }
      $scope.incidentCause = function (r) {
        if (!r.ok) { return 'Not judged: one game alone saw it'; }
        if (!r.cause) { return ''; }
        if (!hasCause(r)) { return r.cause.charAt(0).toUpperCase() + r.cause.slice(1); }
        return (r.by === r.a ? r.nameA : r.nameB) + ': ' + r.cause;
      };
      // The camera leaves an admin's own car to watch, so not from one that is
      // racing. The likely cause first; pressed again, the other car.
      $scope.incidentCanWatch = function () { return $scope.myStatus !== 'racing' || $scope.spectatorView(); };
      function incidentNext(r) {
        var first = hasCause(r) ? r.by : r.a;
        return $scope.isWatching({ id: first }) ? (first === r.a ? r.b : r.a) : first;
      }
      $scope.incidentWatch = function (r) { $scope.watchDriver({ id: incidentNext(r) }); };
      $scope.incidentWatchTitle = function (r) {
        if (!$scope.incidentCanWatch()) { return 'Not while you are racing: the camera would leave your car'; }
        return 'Put your camera on ' + (incidentNext(r) === r.a ? r.nameA : r.nameB) + '. Press again for the other car';
      };

      // AFTER THE RACE (server/RaceManager/review.lua). `review` is what every
      // driver is sent; `rev` is race control's own view (RM_Review), and null
      // until an admin has been sent one.
      $scope.myPid = null;
      $scope.review = null;
      $scope.rev = null;
      $scope.revUi = { pid: null, report: null, seconds: null, reason: '', menu: false, final: false,
                       open: loadPref('reportsOpen', true) !== false };
      $scope.reportUi = { open: false, pid: null, note: '', lap: null, menu: false };
      // Broadcasts stop with the race, so the time left counts down here.
      var reviewEndsAt = 0, reviewTicker = null;
      function reviewTick(on) {
        if (on && !reviewTicker) { reviewTicker = $interval(function () {}, 1000); }
        if (!on && reviewTicker) { $interval.cancel(reviewTicker); reviewTicker = null; }
      }
      $scope.$on('$destroy', function () { reviewTick(false); });
      function takeReview(r, pid) {
        $scope.myPid = typeof pid === 'number' ? pid : null;
        $scope.review = r && typeof r === 'object'
          ? { state: r.state || null, minutes: Number(r.minutes) || 0, reports: r.reports === true,
              take: r.take === true, field: toArray(r.field) } : null;
        reviewEndsAt = $scope.review && typeof r.left === 'number' ? Date.now() + r.left * 1000 : 0;
        reviewTick(reviewEndsAt > 0);
        if (!$scope.reportCan()) { $scope.reportUi.open = false; }
      }
      $scope.reviewBadge = function () {
        var r = $scope.review, left = Math.max(Math.ceil((reviewEndsAt - Date.now()) / 1000), 0);
        if (!r || !r.state || $scope.phase !== 'finished') { return ''; }
        if (r.state === 'provisional') {
          return 'PROVISIONAL \u00B7 FINAL IN ' + Math.floor(left / 60) + ':' + ('0' + left % 60).slice(-2);
        }
        return r.state === 'corrected' ? 'RESULTS CORRECTED' : 'RESULTS FINAL';
      };
      $scope.reviewTitle = function () {
        return $scope.review && $scope.review.state === 'provisional'
          ? 'Race control may still change these results until the time runs out, or until the next grid.'
          : 'These results count. Race control can still correct a mistake until the next grid.';
      };

      // A DRIVER'S REPORT on another, to race control alone.
      $scope.reportCan = function () {
        var r = $scope.review;
        if (!r || !r.take || $scope.myPid === null) { return false; }
        if ($scope.phase === 'finished') { return r.field.some(function (d) { return d.id === $scope.myPid; }); }
        return tookPart($scope.myStatus);
      };
      function tookPart(status) {
        return status === 'racing' || status === 'finished' || status === 'dnf' || status === 'dsq';
      }
      // After the race the server's list: a driver who has left is still on it.
      $scope.reportDrivers = function () {
        var after = $scope.phase === 'finished' && $scope.review;
        return (after ? $scope.review.field : $scope.everyDriver || []).filter(function (d) {
          return d.id !== $scope.myPid && (after || tookPart(d.status));
        });
      };
      $scope.reportRow = function () {
        return $scope.reportDrivers().filter(function (d) { return d.id === $scope.reportUi.pid; })[0] || null;
      };
      $scope.reportToggle = function () {
        var open = !$scope.reportUi.open;
        $scope.reportUi = { open: open, pid: null, note: '', lap: null, menu: false };
      };
      $scope.reportPick = function (d) {
        $scope.reportUi.pid = d.id;
        $scope.reportUi.menu = false;
      };
      $scope.reportSend = function () {
        var d = $scope.reportRow(), u = $scope.reportUi;
        if (!d) { return; }
        var lap = $scope.phase === 'finished' ? cpSkipNum(u.lap, true) : null;
        bngApi.engineLua('raceManager.report(' + Number(d.id) + ', ' + luaStr(u.note || '') + ', '
          + (lap === null ? 'nil' : lap) + ')');
        u.open = false;
      };

      // RACE CONTROL, once the race is over: the same rulings on the finished
      // race, by the review's own list, and each can be undone.
      $scope.$on('RaceManagerReview', function (event, data) {
        $scope.$evalAsync(function () {
          if (!data || typeof data !== 'object') { return; }
          if (!$scope.rev || $scope.rev.minutes !== data.minutes) { $scope.settingsUi.reviewMinutes = data.minutes; }
          $scope.rev = { minutes: Number(data.minutes) || 0, reports: data.reports === true, state: data.state || null,
            most: typeof data.most === 'number' ? data.most : null, drivers: toArray(data.drivers),
            rulings: toArray(data.rulings), list: toArray(data.list) };
          if ($scope.rev.state !== 'provisional') { $scope.revUi.final = false; }
          var e = revReport();
          if (!e || e.state !== 'open') { $scope.revUi.report = null; }
        });
      });
      $scope.revShown = function () {
        return $scope.isAdmin && $scope.isMode('race') && !!$scope.rev && $scope.rev.drivers.length > 0;
      };
      $scope.revRow = function () {
        return ($scope.rev ? $scope.rev.drivers : []).filter(function (d) { return d.pid === $scope.revUi.pid; })[0] || null;
      };
      $scope.revLabel = function (d) {
        var out = d.status === 'finished' ? 'P' + d.place + ' ' + d.name : d.name;
        if (d.status === 'dsq') { return out + ' (disqualified)'; }
        if (d.status !== 'finished') { return out + ' (did not finish)'; }
        return out + (d.pen > 0 ? ' \u00B7 +' + d.pen.toFixed(1) + 's' : '');
      };
      // The last driver's reason must not go into the results against this one.
      function revOn(pid) {
        if (pid !== $scope.revUi.pid) { $scope.revUi.reason = ''; }
        $scope.revUi.pid = pid;
        $scope.revUi.menu = false;
      }
      $scope.revPick = function (d) {
        revOn(d.pid);
        $scope.revUi.report = null;
      };
      $scope.revCan = function (action) {
        var d = $scope.revRow(), most = $scope.rev && $scope.rev.most;
        if (!d) { return false; }
        if (action === 'dq') { return d.status !== 'dsq'; }
        if (action === 'reinstate') { return d.status === 'dsq'; }
        if (d.status !== 'finished') { return false; }
        if (action === 'untime') { return d.pen > 0; }
        if (action === 'lapup') { return most !== null && d.laps < most; }
        if (action === 'lapdown') { return most !== null && d.laps > 0; }
        return true;
      };
      $scope.revTime = function (sign) {
        var d = $scope.revRow(), s = cpSkipNum($scope.revUi.seconds, false);
        if (!d || !$scope.revCan(sign < 0 ? 'untime' : 'time')) { return; }
        s = Math.min(Math.max(Math.abs(s === null ? 5 : s), 0.1), 600);
        bngApi.engineLua('raceManager.stewardTime(' + Number(d.pid) + ', ' + (sign < 0 ? -s : s) + ', '
          + luaStr($scope.revUi.reason || '') + forReport() + ')');
      };
      $scope.revLap = function (n) {
        var d = $scope.revRow();
        if (!d || !$scope.revCan(n < 0 ? 'lapdown' : 'lapup')) { return; }
        bngApi.engineLua('raceManager.stewardLap(' + Number(d.pid) + ', ' + (n < 0 ? -1 : 1) + ', '
          + luaStr($scope.revUi.reason || '') + forReport() + ')');
      };
      $scope.revRule = function (action) {
        var d = $scope.revRow();
        if (!d || !$scope.revCan(action)) { return; }
        bngApi.engineLua('raceManager.steward(' + Number(d.pid) + ', ' + luaStr(action) + ', nil, '
          + luaStr($scope.revUi.reason || '') + forReport() + ')');
      };
      // final, more, undo (a ruling's number), dismiss (a report's).
      $scope.revOp = function (op, n) {
        $scope.revUi.final = false;
        bngApi.engineLua('raceManager.reviewOp(' + luaStr(op) + ', ' + (n === undefined ? 'nil' : Number(n)) + ')');
      };

      // The reports, newest first. Rule on picks the driver in whichever strip is
      // up, and the ruling made there settles the report.
      $scope.reportsShown = function () {
        return $scope.isAdmin && $scope.isMode('race') && !!$scope.rev
          && ($scope.rev.list.length > 0 || ($scope.rev.reports && $scope.stewardShown() && $scope.sessionKind === 'race'));
      };
      $scope.reportsSum = function () {
        var all = $scope.rev.list.length, open = $scope.rev.list.filter(function (e) { return e.state === 'open'; }).length;
        return !all ? 'None yet' : all + (all === 1 ? ' report, ' : ' reports, ') + open + ' open';
      };
      $scope.reportsFold = function () {
        $scope.revUi.open = !$scope.revUi.open;
        savePref('reportsOpen', $scope.revUi.open);
      };
      $scope.reportOutcome = function (e) {
        return e.state === 'open' ? 'Open' : e.outcome.charAt(0).toUpperCase() + e.outcome.slice(1);
      };
      function revReport() {
        return ($scope.rev ? $scope.rev.list : []).filter(function (e) { return e.n === $scope.revUi.report; })[0] || null;
      }
      function forReport() {
        return ', ' + (revReport() ? Number($scope.revUi.report) : 'nil');
      }
      $scope.reportPicked = function () {
        var e = revReport();
        return e ? 'Report ' + e.n + ': ' + e.by + ' on ' + e.name : '';
      };
      $scope.reportRuleOn = function (e) {
        $scope.revUi.report = e.n;
        if ($scope.revShown()) { revOn(e.pid); return; }
        $scope.stewardUi.pid = e.pid;
        $scope.stewardUi.menu = $scope.stewardUi.confirm = false;
      };
      // `at`, not `pid`: the id their car goes by now.
      $scope.reportWatch = function (e) { $scope.watchDriver({ id: e.at }); };

      // The two settings.
      $scope.applyReviewMinutes = function () {
        var v = $scope.settingsUi.reviewMinutes;
        if (typeof v === 'number' && isFinite(v)) { bngApi.engineLua('raceManager.setReviewRule("reviewMinutes", ' + v + ')'); }
      };
      $scope.toggleDriverReports = function () {
        if ($scope.rev) { bngApi.engineLua('raceManager.setReviewRule("driverReports", ' + (!$scope.rev.reports) + ')'); }
      };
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

      // ------------------------------------------------------------------
      // UI -> LUA commands (starting grid editor)
      // ------------------------------------------------------------------
      // Place Start Position Here is editorAdd; the editor target picks the list.
      $scope.moveStartPosition = function (index) {
        bngApi.engineLua('raceManager.moveStartPosition(' + index + ')');
      };
      $scope.removeStartPosition = function (index) {
        bngApi.engineLua('raceManager.removeStartPosition(' + index + ')');
      };
      $scope.previewStartPosition = function (index) {
        bngApi.engineLua('raceManager.previewStartPosition(' + index + ')');
      };
      // Picks live in the client Lua (shift+click in Place mode sets them too);
      // the panel only asks and shows what the route broadcast says.
      $scope.slotPicked = function (index) {
        return $scope.gridPicked.indexOf(index) !== -1;
      };
      $scope.toggleSlotPick = function (index) {
        bngApi.engineLua('raceManager.pickStartPosition(' + index + ')');
      };
      $scope.pickAllSlots = function (on) {
        bngApi.engineLua('raceManager.pickAllStartPositions(' + (on ? 'true' : 'false') + ')');
      };
      $scope.movePickedHere = function () {
        bngApi.engineLua('raceManager.movePickedStartPositions()');
      };

      // ------------------------------------------------------------------
      // UI -> LUA commands (checkpoint editor)
      // ------------------------------------------------------------------
      $scope.editorAdd = function () {
        bngApi.engineLua('raceManager.editorAdd()');
      };
      $scope.editorUndo = function () {
        bngApi.engineLua('raceManager.editorUndo()');
      };
      $scope.editorClear = function () {
        bngApi.engineLua('raceManager.editorClear()');
      };
      // Nudge mode borrows the mouse from the camera, so the panel has to show
      // clearly when it is on. The client echoes the real state back through the
      // route broadcast; this is only the request.
      $scope.toggleNudge = function () {
        bngApi.engineLua('raceManager.setNudgeMode(' + (!$scope.nudgeOn) + ')');
      };

      // Delete lives on a button rather than a key: guessing a keybind for a
      // destructive action on an engine that cannot be tested from here is how
      // the node grabber block shipped listening for names nothing answered to.
      $scope.nudgeTurn = function (dir) {
        if (!$scope.nudgeSel) { return; }
        bngApi.engineLua('raceManager.nudgeTurn(' + (dir < 0 ? -1 : 1) + ')');
      };

      $scope.nudgeLift = function (dir) {
        bngApi.engineLua('raceManager.nudgeLift(' + (dir >= 0 ? 1 : -1) + ')');
      };
      // A HELD arrow: Lua steps once, then moves it faster the longer it is held.
      // The repeat is a keep-alive, so a release this panel never sees (focus
      // lost) still ends it in Lua. The document mouseup catches a release off
      // the button.
      var liftTicker = null;
      function nudgeLiftStop() {
        if (!liftTicker) { return; }
        clearInterval(liftTicker);
        liftTicker = null;
        document.removeEventListener('mouseup', nudgeLiftStop, true);
        bngApi.engineLua('raceManager.nudgeLiftHold(0)');
      }
      $scope.nudgeLiftDown = function (dir, ev) {
        if (ev && ev.button !== 0) { return; }
        nudgeLiftStop();
        var call = 'raceManager.nudgeLiftHold(' + (dir >= 0 ? 1 : -1) + ')';
        bngApi.engineLua(call);
        liftTicker = setInterval(function () { bngApi.engineLua(call); }, 200);
        document.addEventListener('mouseup', nudgeLiftStop, true);
      };
      $scope.nudgeLiftUp = nudgeLiftStop;
      $scope.$on('$destroy', nudgeLiftStop);
      $scope.nudgeDelete = function () {
        if (!$scope.nudgeSel) { return; }
        bngApi.engineLua('raceManager.nudgeDelete()');
      };

      $scope.editorToggleVisualize = function () {
        bngApi.engineLua('raceManager.editorToggleVisualize()');
      };

      // Switch the editor's target list, applied locally too so the panel does
      // not wait for the echo.
      $scope.setEditorTarget = function (target) {
        $scope.selectedCp = null;
        $scope.editorTarget = editorTargetOf(target);
        bngApi.engineLua('raceManager.setEditorTarget("' + $scope.editorTarget + '")');
      };

      // Per-checkpoint override editing: pick a placed gate (1-based) and load
      // its current overrides (blank = inheriting the global default) into the
      // edit fields. Clicking the selected gate again collapses the editor.
      $scope.selectCheckpoint = function (index) {
        if ($scope.selectedCp === index) { $scope.selectedCp = null; return; }
        $scope.selectedCp = index;
        var wp = $scope.editorWaypoints()[index - 1] || {};
        $scope.cpEdit = {
          width:  (typeof wp.width === 'number') ? wp.width : '',
          height: (typeof wp.height === 'number') ? wp.height : '',
          depth:  (typeof wp.depth === 'number') ? wp.depth : '',
          length: (typeof wp.length === 'number') ? wp.length : ''
        };
      };

      // A pit stall's box. Its own call, not the gate override: a stall is
      // car-sized and has a length where a gate has height and depth.
      // 0 stands in for blank, which is the default size.
      $scope.applyPitSize = function () {
        if (!$scope.selectedCp) { return; }
        var w = parseFloat($scope.cpEdit.width)  || 0;
        var l = parseFloat($scope.cpEdit.length) || 0;
        bngApi.engineLua('raceManager.setPitStallSize('
          + $scope.selectedCp + ', ' + w + ', ' + l + ')');
      };
      $scope.resetPitSize = function () {
        if (!$scope.selectedCp) { return; }
        $scope.cpEdit.width = 3.5;
        $scope.cpEdit.length = 6;
        bngApi.engineLua('raceManager.setPitStallSize(' + $scope.selectedCp + ', 0, 0)');
      };

      // Push the edit fields to the client. A blank field clears that override
      // (the gate falls back to the global default). 0 stands in for "blank".
      $scope.applyCheckpointOverride = function () {
        if (!$scope.selectedCp) { return; }
        var w = parseFloat($scope.cpEdit.width)  || 0;
        var h = parseFloat($scope.cpEdit.height) || 0;
        var dRaw = parseFloat($scope.cpEdit.depth);
        var d = isFinite(dRaw) ? dRaw : '';
        bngApi.engineLua('raceManager.setCheckpointOverride('
          + $scope.selectedCp + ', ' + w + ', ' + h + ', '
          + (d === '' ? 'nil' : d) + ')');
      };

      // Reset the selected gate back to the global defaults (clear all overrides).
      $scope.resetCheckpointOverride = function () {
        if (!$scope.selectedCp) { return; }
        $scope.cpEdit = { width: '', height: '', depth: '' };
        bngApi.engineLua('raceManager.setCheckpointOverride('
          + $scope.selectedCp + ', 0, 0, nil)');
      };

      // A gate's size, as shown on its row. Every gate placed or loaded carries
      // its own now; the fallback is only reached by one from a layout saved
      // before that was true, and the client fills those in as it loads.
      $scope.cpDim = function (wp, field) {
        if (wp && typeof wp[field] === 'number') { return wp[field]; }
        if (field === 'length') { return 6; }
        if (field === 'width') { return $scope.settingsUi.width; }
        if (field === 'depth') { return $scope.settingsUi.depth; }
        return $scope.settingsUi.height;
      };

      // ------------------------------------------------------------------
      // UI -> LUA commands (track layouts)
      // ------------------------------------------------------------------
      // The one place a save leaves for the client. `confirmed`: the admin
      // accepted a warning (a name clash, or the server's held save).
      function sendSave(name, confirmed) {
        console.log('[PhoenixRM] Save Layout "' + name + '": handing '
          + $scope.routeWaypoints.length + ' checkpoint(s) to client Lua'
          + (confirmed ? ' (confirmed)' : ''));
        bngApi.engineLua('raceManager.saveLayout(' + luaStr(name)
          + ', ' + (confirmed ? 'true' : 'false') + ')');
      }

      // Case-insensitive, like the server: otherwise "Oval" looks new and
      // silently replaces "oval".
      function existingLayout(name) {
        var lower = (name || '').trim().toLowerCase();
        for (var i = 0; i < $scope.layouts.length; i++) {
          if (($scope.layouts[i].name || '').toLowerCase() === lower) { return $scope.layouts[i]; }
        }
        return null;
      }

      // Put a confirmation in front of the admin. `action` runs if they accept.
      function askLayout(text, ok, action) {
        $scope.layoutUi.confirm = { text: text, ok: ok, action: action };
      }
      $scope.confirmLayoutAction = function () {
        var c = $scope.layoutUi.confirm;
        $scope.layoutUi.confirm = null;
        if (c && c.action) { c.action(); }
      };
      $scope.cancelLayoutAction = function () {
        $scope.layoutUi.confirm = null;
      };

      // A name that is already taken is an overwrite wearing the wrong button,
      // so it asks rather than replacing quietly.
      $scope.saveLayout = function () {
        var name = ($scope.layoutUi.name || '').trim();
        if (!name) {
          console.warn('[PhoenixRM] Save Layout: no name entered, nothing sent');
          return;
        }
        if (!$scope.routeWaypoints.length) {
          console.warn('[PhoenixRM] Save Layout: no checkpoints placed, nothing sent');
          return;
        }
        var clash = existingLayout(name);
        if (clash) {
          askLayout('"' + clash.name + '" already exists on this map. Saving replaces it '
            + 'with what is placed right now (' + $scope.routeWaypoints.length + ' gates).',
            'Replace it', function () { sendSave(name, false); });
          return;
        }
        sendSave(name, false);
      };

      // Overwrite the SELECTED layout - no typed name needed, which is the point
      // of it: the common edit is load, tweak, put it back.
      $scope.overwriteLayout = function () {
        var name = $scope.layoutUi.selected;
        if (!name || !$scope.routeWaypoints.length) { return; }
        askLayout('Replace "' + name + '" with what is placed right now ('
          + $scope.routeWaypoints.length + ' gates)? The saved version is gone for good.',
          'Overwrite', function () { sendSave(name, false); });
      };

      $scope.deleteLayout = function () {
        var name = $scope.layoutUi.selected;
        if (!name) { return; }
        askLayout('Delete "' + name + '" from the server? This cannot be undone.',
          'Delete', function () {
            bngApi.engineLua('raceManager.deleteLayout(' + luaStr(name) + ')');
            if ($scope.layoutUi.selected === name) { $scope.layoutUi.selected = ''; }
          });
      };

      $scope.loadLayout = function () {
        if (!$scope.layoutUi.selected) { return; }
        console.log('[PhoenixRM] Load Layout "' + $scope.layoutUi.selected + '" requested');
        bngApi.engineLua('raceManager.loadLayout(' + luaStr($scope.layoutUi.selected) + ')');
      };

      // Nothing loaded: no race track, no derby arena, one press, confirmed first
      // (it clears what everybody sees). askLayout is reached by hoisting.
      $scope.clearEverything = function () {
        askLayout(
          'Clear the race track AND the derby arena for everyone? '
            + 'Saved layouts and arenas are not deleted.',
          'Clear everything',
          function () { bngApi.engineLua('raceManager.clearEverything()'); });
      };

      // Open in the editor: a private copy, so two admins can work at once; the
      // server's track stays put.
      $scope.editLayout = function () {
        if (!$scope.layoutUi.selected) { return; }
        console.log('[PhoenixRM] Edit Layout "' + $scope.layoutUi.selected + '" requested (private)');
        bngApi.engineLua('raceManager.loadLayout('
          + luaStr($scope.layoutUi.selected) + ', true)');
      };

      // --- Free practice --------------------------------------------------
      //
      // Two halves that never appear together: admins approve, drivers drive.

      // Admin: open or close a layout for practice, read off the server's list.
      $scope.practiceApproved = function (name) {
        for (var i = 0; i < $scope.layouts.length; i++) {
          if ($scope.layouts[i].name === name) { return $scope.layouts[i].practice === true; }
        }
        return false;
      };
      $scope.togglePracticeApproval = function () {
        var name = $scope.layoutUi.selected;
        if (!name) { return; }
        bngApi.engineLua('raceManager.setLayoutPractice('
          + luaStr(name) + ', ' + (!$scope.practiceApproved(name)) + ')');
      };

      // Driver: the practice picker, its own selection, or browsing would move an
      // admin's Load/Overwrite target.
      $scope.practice       = false;
      $scope.practiceLayout = null;
      $scope.practiceDone   = 0;
      $scope.practiceLeft   = null;
      $scope.practiceComplete = false;
      $scope.practiceDrag   = false;
      $scope.practiceAuto   = false;
      $scope.practiceOutLap = false;
      $scope.practiceRun    = 0;
      $scope.autoPractice   = null;
      $scope.serverTrackOffer = null;
      $scope.practiceUi = { selected: '', laps: 0 };
      // The laps run in THIS practice session, newest first, and the best of
      // them. Cleared whenever practice starts or stops: a time set on one track
      // means nothing on the next.
      $scope.practiceLaps = [];
      $scope.practiceBest = null;
      $scope.practiceIsBest = function (l) {
        return l && $scope.practiceBest !== null && l.time === $scope.practiceBest;
      };
      // The server's loaded track first, approved or not (the server sends it to
      // every driver for this), then the tracks open for practice.
      $scope.practiceLayouts = function () {
        var out = [];
        for (var i = 0; i < $scope.layouts.length; i++) {
          var l = $scope.layouts[i];
          if ($scope.isServerTrack(l)) { out.unshift(l); }
          else if (l.practice === true) { out.push(l); }
        }
        return out;
      };
      $scope.isServerTrack = function (l) {
        var name = typeof l === 'string' ? l : (l && l.name);
        return !!name && !!$scope.loadedLayout
          && name.toLowerCase() === $scope.loadedLayout.toLowerCase();
      };
      // Load it (true) or Keep mine (false); Lua holds the offer.
      $scope.serverTrackChoice = function (load) {
        bngApi.engineLua('raceManager.serverTrackChoice(' + (load ? 'true' : 'false') + ')');
      };
      // Offered only when the server is idle. The server refuses otherwise, and
      // a button that is going to be refused should not look available.
      $scope.canPractice = function () {
        return $scope.phase === 'waiting' && !$scope.derbyActive();
      };
      // The panel with the menu shut. Auto practice runs for everyone between
      // sessions, so it shows once there is a lap to show, not before.
      $scope.practiceInline = function () {
        if ($scope.practiceComplete) { return true; }
        return $scope.practice && (!$scope.practiceAuto || $scope.practiceLaps.length > 0);
      };
      // Admin: auto practice for the whole server.
      $scope.toggleAutoPractice = function () {
        bngApi.engineLua('raceManager.setAutoPractice(' + ($scope.autoPractice ? 'false' : 'true') + ')');
      };
      $scope.practiceDropdownOpen = false;
      $scope.togglePracticeDropdown = function () {
        $scope.practiceDropdownOpen = !$scope.practiceDropdownOpen;
        if ($scope.practiceDropdownOpen) { revealDropdown('.rm-practice .rm-layout-menu'); }
      };
      // With auto practice on, picking a track loads it for this driver and the
      // line times it; Start Practice stays for a grid start, ghost and pits.
      // Not over a run the driver started, nor the track already being timed.
      $scope.selectPracticeLayout = function (l) {
        $scope.practiceUi.selected = l && l.name || '';
        $scope.practiceDropdownOpen = false;
        if (!$scope.practiceUi.selected || $scope.autoPractice !== true || !$scope.canPractice()) { return; }
        if ($scope.practice && !$scope.practiceAuto) { return; }
        if ($scope.practiceAuto && $scope.practiceLayout === $scope.practiceUi.selected) { return; }
        bngApi.engineLua('raceManager.practiceLayout('
          + luaStr($scope.practiceUi.selected) + ', true)');
      };
      // Filed as a drag strip: practised as solo passes, not laps.
      $scope.isDragLayout = function (l) {
        return !!l && l.pointToPoint === true && l.drag === true;
      };
      $scope.practicePickedDrag = function () {
        var list = $scope.practiceLayouts();
        for (var i = 0; i < list.length; i++) {
          if (list[i].name === $scope.practiceUi.selected) { return $scope.isDragLayout(list[i]); }
        }
        return false;
      };
      $scope.practiceNextPass = function () {
        bngApi.engineLua('raceManager.practiceNextPass()');
      };
      $scope.startPractice = function () {
        if (!$scope.practiceUi.selected) { return; }
        bngApi.engineLua('raceManager.practiceLayout('
          + luaStr($scope.practiceUi.selected) + ')');
      };
      $scope.applyPracticeLaps = function () {
        var n = parseInt($scope.practiceUi.laps, 10);
        if (isNaN(n) || n < 0) { n = 0; }
        bngApi.engineLua('raceManager.setPracticeLaps(' + n + ')');
      };
      $scope.endPractice = function () {
        bngApi.engineLua('raceManager.endPractice()');
      };
      // Clears the list and the best; the lap under way carries on as lap 1.
      $scope.resetPracticeLaps = function () {
        bngApi.engineLua('raceManager.resetPracticeLaps()');
      };
      // GHOSTED OR SOLID while practising, the driver's choice and remembered.
      // Ghosted by default: a practice car is somebody else's obstacle. Sent on
      // load as the sound switch is, so the Lua side holds it before any start.
      $scope.practiceGhost = loadPref('practiceGhost', true) !== false;
      function pushPracticeGhost() {
        bngApi.engineLua('if raceManager and raceManager.setPracticeGhost then '
          + 'raceManager.setPracticeGhost(' + ($scope.practiceGhost ? 'true' : 'false') + ') end');
      }
      $scope.togglePracticeGhost = function () {
        $scope.practiceGhost = !$scope.practiceGhost;
        savePref('practiceGhost', $scope.practiceGhost);
        pushPracticeGhost();
      };
      pushPracticeGhost();

      // Keep an opened menu visible: it flips above its trigger when there is no
      // room below but room above (the app has a hard bottom edge), and scrolls
      // into the tab body otherwise. Measured against the app's own box.
      function revealDropdown(selector) {
        setTimeout(function () {
          var menu = $element[0].querySelector(selector);
          if (!menu) { return; }
          menu.classList.remove('rm-layout-menu-up');
          if (!menu.getBoundingClientRect) { return; }
          var host = $element[0].getBoundingClientRect();
          var box  = menu.getBoundingClientRect();
          var spaceBelow = host.bottom - box.top;
          var spaceAbove = box.bottom - box.height - host.top;
          if (box.bottom > host.bottom && spaceAbove > spaceBelow) {
            menu.classList.add('rm-layout-menu-up');
            return;                       // flipped: it is on screen already
          }
          if (menu.scrollIntoView) { menu.scrollIntoView({ block: 'nearest' }); }
        }, 0);
      }

      // PICK-ONE SETTINGS: a dropdown showing only the pick, in place of a row
      // of buttons. The app's own menu: a native select's popup never draws
      // over the game. One open at a time; a press anywhere else shuts it.
      // ng-repeat these lists, never a function's: new objects every digest
      // never settle.
      var CHOICES = {
        pitOrderQuali: [
          { v: 'grid', t: 'Grid order', tip: 'Stall 1 is P1, stall 2 is P2, and so on.' },
          { v: 'assigned', t: 'Assigned stalls', tip: 'Each car in its own stall (the Teams panel). A car with none, or whose team stall a teammate has, takes the first free one.' }],
        pitOrderRace: [
          { v: 'grid', t: 'Grid order', tip: 'Stall 1 is pole, stall 2 is P2, and so on.' },
          { v: 'assigned', t: 'Assigned stalls', tip: 'Each car in its own stall (the Teams panel). A car with none, or whose team stall a teammate has, takes the first free one. Cars leave the pits in stall order, not grid order.' }],
        qualiLimit: [
          { v: 'laps', t: 'Laps', tip: 'A fixed number of timed laps each. The session closes when nobody has laps left.' },
          { v: 'timed', t: 'Timed', tip: 'Runs to a clock. At the flag everyone still out runs a final lap.' }],
        heatDraw: [
          { v: 'quali', t: 'Quali', tip: 'Qualifying times, fastest first.' },
          { v: 'random', t: 'Random', tip: 'A shuffle, for a night with no qualifying behind it.' },
          { v: 'points', t: 'Points', tip: 'Championship standings, leader first. Refused if nobody has scored yet.' }],
        gridMode: [
          { v: 'quali', t: 'Quali order', tip: 'Fastest qualifier on pole. Drivers with no time line up at the back.' },
          { v: 'reverse', t: 'Reverse quali', tip: 'Slowest qualifier on pole, fastest at the back. Drivers with no time still start last.' },
          { v: 'random', t: 'Random', tip: 'A random draw, for a race with no qualifying behind it.' },
          { v: 'custom', t: 'Custom', tip: 'Type a slot number in the Start column. Everyone else falls in behind by quali time.' },
          { v: 'points', t: 'Points', tip: 'Championship order: the points leader takes pole. Drivers with no cup entry line up at the back.' },
          { v: 'pointsrev', t: 'Reverse points', tip: 'Championship order reversed: the points leader starts last of the drivers who have scored. Drivers with no cup entry still line up at the back.' },
          { v: 'heats', t: 'From the heats', tip: 'The feature grid from the heat results: winners on the front row, then the seconds, interleaved by heat.' }],
        raceLimit: [
          { v: 'laps', t: 'Laps', tip: 'A fixed number of laps. The race ends as the last car completes them.' },
          { v: 'timed', t: 'Timed', tip: 'Runs to a clock. The final lap starts when the leader next crosses the line.' },
          { v: 'endurance', t: 'Endurance', tip: 'Both limits: the distance, or the clock plus one lap, whichever comes first.' }],
        resetMode: [
          { v: 'inplace', t: 'In place', tip: 'Repaired where the car stands.' },
          { v: 'checkpoint', t: 'Last checkpoint', tip: 'Respawned at the last checkpoint crossed.' }],
        cautionHold: [
          { v: 'field', t: 'Whole field', tip: 'Every car is held to the caution speed once its place locks.' },
          { v: 'pack', t: 'Safety car', tip: 'The leader is held first; each car is held once it has caught the car ahead, so the field closes up.' },
          { v: 'leader', t: 'Leader only', tip: 'Only the leader is held, under a caution and on the pace lap. Every other car is free to close up, no overtaking.' }],
        cpSkipType: [
          { v: 'time', t: 'Time', tip: 'Seconds added to the driver\'s race time. Shown on the board, and counted in the final classification.' },
          { v: 'lift', t: 'Lift', tip: 'The driver lifts off the throttle for a few seconds at racing speed, then races on. Not served in time, or still owed at the flag, it becomes the seconds instead.' },
          { v: 'liftAndTime', t: 'Lift + time', tip: 'Both: the seconds at once, and a lift to serve as well (or more seconds).' }],
        cpSkipLiftUnserved: [
          { v: 'time', t: 'Time', tip: 'The seconds go on the race time.' },
          { v: 'black', t: 'Black flag', tip: 'A black flag: stop in a pit stall, or be disqualified. Needs pit stalls.' }],
        resetServe: [
          { v: 'required', t: 'Required', tip: 'The seconds must be served in a pit stop within the laps set, or the driver is disqualified at the flag. Without pit stalls, Optional.' },
          { v: 'optional', t: 'Optional', tip: 'A pit stop holds the car for the seconds and clears them. Not served, they go on the race time.' },
          { v: 'off', t: 'Race time', tip: 'The seconds go on the race time at the flag. No stop serves them.' }],
        cpSkipPitServe: [
          { v: 'off', t: 'Off', tip: 'Penalty seconds go on the race time at the flag.' },
          { v: 'optional', t: 'Optional', tip: 'A pit stop holds the car for the seconds owed and clears them. Not served, they go on the race time.' },
          { v: 'required', t: 'Required', tip: 'The seconds must be served in a pit stop within the laps set, or the driver is disqualified at the flag.' }],
        jumpStart: [
          { v: 'time', t: 'Time', tip: 'The seconds below on the race time.' },
          { v: 'joker', t: 'Double joker', tip: 'The joker owed twice. Time instead with no joker lap, or too few laps for two.' }],
        pitStopMissed: [
          { v: 'dsq', t: 'Disqualify', tip: 'A driver who finishes short of the required stops is disqualified at the flag.' },
          { v: 'time', t: 'Time', tip: 'A driver who finishes short gets the seconds below added to their race time for each stop missed.' }],
        tireChange: [
          { v: 'set', t: 'Whole set', tip: 'All four only, the set time.' },
          { v: 'pair', t: 'Pairs', tip: 'All four, or the fronts, rears, lefts or rights.' },
          { v: 'single', t: 'Single tires', tip: 'Any of those, or one tire.' }],
        cautionMode: [
          { v: 'line', t: 'Race back to the line', tip: 'The field races back to the line, and each car\'s place locks as it completes the leader\'s lap.' },
          { v: 'call', t: 'Freeze at the call', tip: 'Positions freeze where the field is the moment Caution is pressed. No racing back.' }],
        jokerExtra: [
          { v: 'time', t: 'Time', tip: 'Each run after the first adds the seconds below to the race time.' },
          { v: 'dsq', t: 'Disqualify', tip: 'A driver who takes it twice is disqualified at the flag.' }],
        garageMode: [
          { v: 'model', t: 'Model', tip: 'Only the vehicle model is locked. Parts, tuning and paint are the driver\'s.' },
          { v: 'parts', t: 'Parts', tip: 'Parts are locked. Tuning and paint are the driver\'s.' },
          { v: 'strict', t: 'Strict', tip: 'Parts and tuning both locked. Paint is still free.' }],
        dragFormat: [
          { v: 'single', t: 'Single', tip: 'One loss and you are out.' },
          { v: 'double', t: 'Double', tip: 'Losing once drops you to the losers bracket; losing there is the end of it.' },
          { v: 'points', t: 'Points', tip: 'Nobody is knocked out by one pass: score by finishing position and cut the bottom between rounds.' }],
        dragTree: [
          { v: 'sportsman', t: 'Sportsman', tip: 'The ambers step down half a second apart.' },
          { v: 'pro', t: 'Pro', tip: 'All three ambers together, the green four tenths later.' }],
        dragSeed: [
          { v: 'random', t: 'Random', tip: 'A shuffle.' },
          { v: 'order', t: 'Join order', tip: 'In the order drivers joined.' },
          { v: 'quali', t: 'Qualifying', tip: 'The best lap set on this strip: run a qualifying session first.' }],
        dragStage: [
          { v: 'rollup', t: 'Roll up', tip: 'Placed short of the line and free. Creep forward until both stage bulbs are lit.' },
          { v: 'hold', t: 'Hold', tip: 'Placed on the line and frozen. Staged the moment the car lands.' }]
      };
      $scope.choices = CHOICES;
      $scope.choiceWord = function (key, v) {
        var list = CHOICES[key] || [];
        for (var i = 0; i < list.length; i++) { if (list[i].v === v) { return list[i].t; } }
        return '';
      };
      $scope.choiceMenu = null;
      $scope.choiceOpen = function (key) { return $scope.choiceMenu === key; };
      $scope.toggleChoice = function (key) {
        $scope.choiceMenu = ($scope.choiceMenu === key) ? null : key;
        if ($scope.choiceMenu) { revealDropdown('.rm-choice.rm-layout-dropdown-open .rm-layout-menu'); }
      };
      $scope.closeChoice = function () { $scope.choiceMenu = null; };
      function onChoiceOutside(ev) {
        if (!$scope.choiceMenu) { return; }
        var t = ev.target;
        if (t && t.closest && t.closest('.rm-choice.rm-layout-dropdown-open')) { return; }
        $scope.$evalAsync(function () { $scope.choiceMenu = null; });
      }
      document.addEventListener('mousedown', onChoiceOutside, true);
      $scope.$on('$destroy', function () { document.removeEventListener('mousedown', onChoiceOutside, true); });

      // The layout dropdown (not a <select>, see layoutDropdownOpen).
      $scope.toggleLayoutDropdown = function () {
        if (!$scope.layouts.length) { $scope.layoutDropdownOpen = false; return; }
        $scope.layoutDropdownOpen = !$scope.layoutDropdownOpen;
        if ($scope.layoutDropdownOpen) {
          $scope.libraryUi.open = false;
          revealDropdown('.rm-layouts .rm-layout-menu');
        }
      };

      $scope.selectLayoutOption = function (l) {
        $scope.layoutUi.selected = l.name;
        $scope.layoutDropdownOpen = false;
        schedulePreview();
      };

      // Label shown on the closed dropdown button.
      $scope.selectedLayoutLabel = function () {
        if (!$scope.layouts.length) { return 'No layouts saved for this map'; }
        var sel = selectedLayout();
        if (!sel) { return 'Select a layout…'; }
        return sel.name + ' (' + toArray(sel.checkpoints).length + ' gates)';
      };

      // --- Shared files and stock tracks -----------------------------------
      function selectedLibrary() {
        var list = $scope.libraryUi.tracks;
        for (var i = 0; i < list.length; i++) {
          if (list[i].id === $scope.libraryUi.selected) { return list[i]; }
        }
        return null;
      }
      $scope.toggleLibraryDropdown = function () {
        $scope.libraryUi.open = !$scope.libraryUi.open;
        if (!$scope.libraryUi.open) { return; }
        $scope.layoutDropdownOpen = false;
        $scope.libraryUi.loaded = false;
        bngApi.engineLua('raceManager.libraryList()');
        revealDropdown('.rm-library-menu');
      };
      $scope.pickLibrary = function (t) {
        $scope.libraryUi.selected = t.id;
        $scope.libraryUi.open = false;
      };
      $scope.libraryLabel = function () {
        var t = selectedLibrary();
        return t ? t.name : 'Shared file or stock track…';
      };
      $scope.libraryDetail = function (t) {
        return t.kind + ', ' + (t.circuit ? 'circuit' : 'sprint') + ', ' + t.gates + ' gates';
      };
      // Names the save after it, so keeping it is one press of Save As New.
      $scope.openLibrary = function () {
        var t = selectedLibrary();
        if (!t) { return; }
        $scope.layoutUi.name = t.name;
        bngApi.engineLua('raceManager.libraryOpen(' + luaStr(t.id) + ')');
      };
      $scope.$on('RaceManagerLibrary', function (event, data) {
        $scope.$evalAsync(function () {
          $scope.libraryUi.tracks = toArray(data && data.tracks);
          $scope.libraryUi.elsewhere = (data && data.elsewhere) || 0;
          $scope.libraryUi.loaded = true;
          if (!selectedLibrary()) { $scope.libraryUi.selected = ''; }
          if ($scope.libraryUi.open) { revealDropdown('.rm-library-menu'); }
        });
      });
      $scope.libraryIsFile = function () {
        var t = selectedLibrary();
        return !!t && t.id.indexOf('file/') === 0;
      };
      $scope.importLibrary = function () {
        if (!$scope.libraryIsFile()) { return; }
        bngApi.engineLua('raceManager.libraryImport(' + luaStr($scope.libraryUi.selected) + ')');
      };
      $scope.importAllLibrary = function () {
        askLayout('Add every shared layout for this map to the server? Nothing there is replaced: '
          + 'an identical layout is skipped, and a different one with a name already taken is '
          + 'saved as "Name (2)".', 'Import all', function () {
            bngApi.engineLua("raceManager.libraryImport('all')");
          });
      };

      // Export: ticked saved layouts, the selected one ticked to start with.
      $scope.exportUi = { open: false, ticked: {} };
      $scope.openExport = function () {
        $scope.exportUi.ticked = {};
        if ($scope.layoutUi.selected) { $scope.exportUi.ticked[$scope.layoutUi.selected] = true; }
        $scope.exportUi.open = !$scope.exportUi.open;
      };
      $scope.exportAll = function (on) {
        $scope.layouts.forEach(function (l) { $scope.exportUi.ticked[l.name] = on; });
      };
      function exportNames() {
        return $scope.layouts.filter(function (l) { return $scope.exportUi.ticked[l.name]; })
          .map(function (l) { return l.name; });
      }
      $scope.exportCount = function () { return exportNames().length; };
      $scope.sendExport = function () {
        var names = exportNames();
        if (!names.length) { return; }
        bngApi.engineLua('raceManager.layoutExport(' + luaStr(JSON.stringify(names)) + ')');
        $scope.exportUi.open = false;
      };
      $scope.openLayoutFolder = function () {
        bngApi.engineLua('raceManager.layoutFolder()');
      };

      // ------------------------------------------------------------------
      // 2D track preview (the selected layout from above)
      // ------------------------------------------------------------------
      function selectedLayout() {
        for (var i = 0; i < $scope.layouts.length; i++) {
          if ($scope.layouts[i].name === $scope.layoutUi.selected) { return $scope.layouts[i]; }
        }
        return null;
      }

      // The canvas lives inside the ng-if editor panel, so drawing is deferred
      // a tick to run after Angular has (re)inserted it into the DOM.
      function schedulePreview() {
        setTimeout(function () {
          try {
            drawPreview();
          } catch (e) {
            console.error('[PhoenixRM] Track preview draw failed:', e);
          }
        }, 0);
      }

      // ------------------------------------------------------------------
      // Record Map (trackmap.lua): where a recording stands, pushed on change.
      // ------------------------------------------------------------------
      $scope.trackMapUi = { state: 'off', gate: null, gates: 0, extra: null, saved: [] };
      $scope.trackMapRecord = function () {
        bngApi.engineLua('raceManager.trackMapRecord()');
      };
      $scope.trackMapLabel = function () {
        var t = $scope.trackMapUi;
        if (t.state === 'off') { return 'the lap and extra routes of the loaded layout'; }
        var now = t.extra ? 'recording ' + t.extra
          : (t.gate ? 'lap: gate ' + t.gate + ' of ' + t.gates : 'drive the lap or an extra route');
        return now + (t.saved.length ? ' · kept: ' + t.saved.join(', ') : '');
      };
      $scope.$on('RaceManagerTrackMapRec', function (event, data) {
        if (!data) { return; }
        $scope.$evalAsync(function () {
          $scope.trackMapUi.state = data.state || 'off';
          $scope.trackMapUi.gate = data.gate || null;
          $scope.trackMapUi.gates = data.gates || 0;
          $scope.trackMapUi.extra = data.extra || null;
          $scope.trackMapUi.saved = toArray(data.saved);
        });
      });

      function drawPreview() {
        var canvas = $element[0].querySelector('.rm-preview-canvas');
        if (!canvas) {
          console.log('[PhoenixRM] Preview: canvas not in the DOM (editor panel closed), skipping');
          return;
        }
        var ctx = canvas.getContext('2d');
        var W = canvas.width, H = canvas.height;
        ctx.clearRect(0, 0, W, H);

        var layout = selectedLayout();
        var raw = layout ? toArray(layout.checkpoints) : [];
        // Coerce and validate every coordinate: a single null/undefined/NaN
        // point would otherwise poison the bounding box and blank the map.
        var cps = [];
        raw.forEach(function (p, i) {
          var x = p && Number(p.x), y = p && Number(p.y);
          if (p == null || !isFinite(x) || !isFinite(y)) {
            console.warn('[PhoenixRM] Preview: checkpoint ' + (i + 1)
              + ' has invalid coordinates, skipping it:', p);
            return;
          }
          cps.push({ x: x, y: y, hx: Number(p.hx) || 0, hy: Number(p.hy) || 0 });
        });
        console.log('[PhoenixRM] Preview: layout "' + (layout ? layout.name : '(none selected)')
          + '", ' + cps.length + '/' + raw.length + ' drawable checkpoint(s)');
        // The recorded map (Record Map), flat [x1, y1, x2, y2, ...]: the road
        // itself, drawn in place of the straight lines between gates.
        function toPoints(f) {
          var out = [];
          f = toArray(f);
          for (var qi = 0; qi + 1 < f.length; qi += 2) {
            var qx = Number(f[qi]), qy = Number(f[qi + 1]);
            if (isFinite(qx) && isFinite(qy)) { out.push({ x: qx, y: qy }); }
          }
          return out;
        }
        var road = layout ? toPoints(layout.outline) : [];
        // Recorded extras (the pit lane, the joker, branches), thin, under it.
        var extraRoads = layout ? toArray(layout.paths).map(function (x) {
          return toPoints(x && x.points);
        }).filter(function (pts) { return pts.length > 1; }) : [];

        if (!cps.length) {
          ctx.fillStyle = 'rgba(154, 160, 166, 0.7)';
          ctx.font = '11px "Noto Sans", sans-serif';
          ctx.textAlign = 'center';
          ctx.fillText($scope.layouts.length ? 'Select a layout to preview' : 'No saved layouts', W / 2, H / 2);
          return;
        }

        // Normalize world X/Y into the canvas: fit the track's bounding box,
        // preserve aspect ratio, center it, and flip Y (world north = up).
        var pad = 16;
        var minX = Infinity, maxX = -Infinity, minY = Infinity, maxY = -Infinity;
        cps.concat(road, [].concat.apply([], extraRoads)).forEach(function (p) {
          if (p.x < minX) { minX = p.x; }
          if (p.x > maxX) { maxX = p.x; }
          if (p.y < minY) { minY = p.y; }
          if (p.y > maxY) { maxY = p.y; }
        });
        var spanX = (maxX - minX) || 1;
        var spanY = (maxY - minY) || 1;
        var scale = Math.min((W - 2 * pad) / spanX, (H - 2 * pad) / spanY);
        if (!isFinite(scale) || scale <= 0) {
          console.error('[PhoenixRM] Preview: degenerate scale (' + scale
            + ') from bounds x[' + minX + ',' + maxX + '] y[' + minY + ',' + maxY + ']');
          return;
        }
        var ox = (W - spanX * scale) / 2;
        var oy = (H - spanY * scale) / 2;
        function px(p) { return ox + (p.x - minX) * scale; }
        function py(p) { return H - (oy + (p.y - minY) * scale); }

        // A recorded line with its corners rounded, as the Mini-Map draws it
        // (trackmap.lua smoothWith): each cut from up to 10 m before to 10 m after.
        function trace(pts, closed) {
          var n = pts.length;
          if (closed && n > 2 && Math.abs(pts[n - 1].x - pts[0].x) + Math.abs(pts[n - 1].y - pts[0].y) <= 0.05) { n--; }
          if (n < 3) {
            ctx.moveTo(px(pts[0]), py(pts[0]));
            for (var a = 1; a < n; a++) { ctx.lineTo(px(pts[a]), py(pts[a])); }
            return;
          }
          function at(i) { return pts[(i + n) % n]; }
          function len(p, q) { return Math.sqrt((q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y)); }
          function toward(p, q, r) {
            var l = len(p, q) || 1;
            return { x: p.x + (q.x - p.x) / l * r, y: p.y + (q.y - p.y) / l * r };
          }
          function corner(i, first) {
            var v = at(i), b = at(i - 1), f = at(i + 1);
            var r = Math.min(10, len(b, v) / 2, len(v, f) / 2);
            var s = toward(v, b, r), e = toward(v, f, r);
            if (first) { ctx.moveTo(px(s), py(s)); } else { ctx.lineTo(px(s), py(s)); }
            ctx.quadraticCurveTo(px(v), py(v), px(e), py(e));
          }
          if (closed) {
            for (var c = 0; c < n; c++) { corner(c, c === 0); }
            ctx.closePath();
          } else {
            ctx.moveTo(px(pts[0]), py(pts[0]));
            for (var k = 1; k < n - 1; k++) { corner(k, false); }
            ctx.lineTo(px(pts[n - 1]), py(pts[n - 1]));
          }
        }

        extraRoads.forEach(function (pts) {
          ctx.beginPath();
          trace(pts, false);
          ctx.strokeStyle = 'rgba(232, 234, 237, 0.4)';
          ctx.lineWidth = 2;
          ctx.lineJoin = 'round';
          ctx.stroke();
        });
        if (road.length > 1) {
          ctx.beginPath();
          trace(road, !layout.pointToPoint);
          ctx.strokeStyle = 'rgba(232, 234, 237, 0.75)';
          ctx.lineWidth = 3;
          ctx.lineJoin = 'round';
          ctx.stroke();
        } else if (cps.length > 1) {
          // No map: connect the gates in driving order and close the lap (the
          // route is a circuit - after the last gate you cross gate 1 again).
          ctx.beginPath();
          ctx.moveTo(px(cps[0]), py(cps[0]));
          for (var i = 1; i < cps.length; i++) { ctx.lineTo(px(cps[i]), py(cps[i])); }
          ctx.closePath();
          ctx.strokeStyle = 'rgba(232, 234, 237, 0.75)';
          ctx.lineWidth = 2;
          ctx.lineJoin = 'round';
          ctx.stroke();
        }

        // Regular checkpoints: orange dots. Last checkpoint = start/finish.
        for (var j = 0; j < cps.length - 1; j++) {
          ctx.beginPath();
          ctx.arc(px(cps[j]), py(cps[j]), 3, 0, Math.PI * 2);
          ctx.fillStyle = '#ff6600';
          ctx.fill();
        }

        // Start/finish gate: green line drawn perpendicular to the stored
        // heading, using the layout's real gate width (min length so it stays
        // visible on huge tracks). World-Y flip also mirrors the perpendicular.
        var sf = cps[cps.length - 1];
        var hx = sf.hx || 0, hy = sf.hy || 1;
        var half = Math.max(((layout.width || 20) / 2) * scale, 6);
        var rx = hy, ry = -hx;  // right-hand perpendicular in world XY
        ctx.beginPath();
        ctx.moveTo(px(sf) - rx * half, py(sf) + ry * half);
        ctx.lineTo(px(sf) + rx * half, py(sf) - ry * half);
        ctx.strokeStyle = '#34a853';
        ctx.lineWidth = 4;
        ctx.lineCap = 'round';
        ctx.stroke();

        // Branch gates: a dashed spur to the checkpoint each one is another way
        // through, not a second ring.
        var alts = toArray(layout.branches);
        ctx.save();
        ctx.setLineDash([5, 4]);
        ctx.strokeStyle = 'rgba(51, 217, 242, 0.85)';
        ctx.lineWidth = 2;
        alts.forEach(function (g) {
          var gx = Number(g.x), gy = Number(g.y), sl = Number(g.slot);
          if (!isFinite(gx) || !isFinite(gy) || !isFinite(sl)) { return; }
          var pt = { x: gx, y: gy };
          var main = cps[sl - 1];
          if (main) {
            ctx.beginPath();
            ctx.moveTo(px(main), py(main));
            ctx.lineTo(px(pt), py(pt));
            ctx.stroke();
          }
          ctx.beginPath();
          ctx.arc(px(pt), py(pt), 3, 0, Math.PI * 2);
          ctx.fillStyle = '#33d9f2';
          ctx.fill();
        });
        ctx.restore();

        // Gate count caption in the corner.
        ctx.fillStyle = 'rgba(154, 160, 166, 0.8)';
        ctx.font = '10px "Noto Sans", sans-serif';
        ctx.textAlign = 'left';
        ctx.fillText(cps.length + ' gates'
          + (alts.length ? ' · ' + alts.length + ' branch' + (alts.length === 1 ? '' : 'es') : '')
          + (road.length > 1 ? ' · map' : '')
          + (extraRoads.length ? ' + ' + extraRoads.length + ' route' + (extraRoads.length === 1 ? '' : 's') : '')
          + ' · ' + (layout.map || ''), 6, H - 6);
      }

      // ------------------------------------------------------------------
      // Module 3: HUD ergonomics (size + background fade)
      // ------------------------------------------------------------------
      // Resize from the corner and fade the background; both persist.
      function loadPref(key, def) {
        try {
          var raw = window.localStorage.getItem('raceManager.lb.' + key);
          return raw === null ? def : JSON.parse(raw);
        } catch (e) { return def; }
      }
      function savePref(key, value) {
        try {
          window.localStorage.setItem('raceManager.lb.' + key, JSON.stringify(value));
        } catch (e) { /* private mode / storage disabled: preferences are optional */ }
      }

      // One opacity for the whole app, on an object (ng-if child scopes).
      $scope.lbUi = { opacity: loadPref('opacity', 0.85) };   // 0 (invisible) .. 1 (solid)

      // THE BAR'S TEXT SIZE, A- and A+: the driver bar and the header's timing
      // run scale together through --rm-bar-scale. Steps, not a slider: a
      // driver reaches for it mid-session. Remembered per player.
      var BAR_SCALES = [0.9, 1, 1.15, 1.3, 1.5, 1.75, 2];
      $scope.lbUi.barScale = BAR_SCALES.indexOf(loadPref('barScale', 1)) >= 0
        ? loadPref('barScale', 1) : 1;
      function applyBarScale() {
        $element[0].style.setProperty('--rm-bar-scale', String($scope.lbUi.barScale));
      }
      function barScaleIndex() {
        var i = BAR_SCALES.indexOf($scope.lbUi.barScale);
        return i < 0 ? 1 : i;
      }
      $scope.barFontCan = function (step) {
        var i = barScaleIndex() + step;
        return i >= 0 && i < BAR_SCALES.length;
      };
      $scope.barFont = function (step) {
        if (!$scope.barFontCan(step)) { return; }
        $scope.lbUi.barScale = BAR_SCALES[barScaleIndex() + step];
        savePref('barScale', $scope.lbUi.barScale);
        applyBarScale();
      };
      applyBarScale();

      // START SOUNDS, played by lights.lua: beeps for the countdown, GET READY
      // and the drag tree, a tone for GO and the green. Remembered here.
      $scope.soundOn = loadPref('sound', true) !== false;
      var soundSent = false;
      function pushSound() {
        bngApi.engineLua('if raceManager and raceManager.lightsSetSound then '
          + 'raceManager.lightsSetSound(' + ($scope.soundOn ? 'true' : 'false') + ') end');
      }
      $scope.toggleSound = function () {
        $scope.soundOn = !$scope.soundOn;
        savePref('sound', $scope.soundOn);
        pushSound();
      };
      pushSound();

      // GATES THIS PLAYER SEES, each on its own: checkpoint pillars, the pit
      // lane, the joker gate. Drawing only, never the race. Remembered here;
      // 'poles' keeps its old key so an earlier choice carries over.
      $scope.gateKinds = [
        { key: 'poles', pref: 'poles',      label: 'Checkpoints', tip: 'Armed and next checkpoint pillars' },
        { key: 'pit',   pref: 'pitGates',   label: 'Pit lane',    tip: 'The Pit In sign. Stalls still show near your car.' },
        { key: 'joker', pref: 'jokerGates', label: 'Joker gate',  tip: 'The joker route gate' }
      ];
      $scope.gatesShown = {};
      $scope.gateKinds.forEach(function (k) {
        $scope.gatesShown[k.key] = loadPref(k.pref, true) !== false;
      });
      function pushGates() {
        var g = $scope.gatesShown;
        bngApi.engineLua('if raceManager and raceManager.setShowJokerGates then '
          + 'raceManager.setShowPoles(' + (g.poles ? 'true' : 'false') + ') '
          + 'raceManager.setShowPitGates(' + (g.pit ? 'true' : 'false') + ') '
          + 'raceManager.setShowJokerGates(' + (g.joker ? 'true' : 'false') + ') end');
      }
      $scope.toggleGate = function (k) {
        $scope.gatesShown[k.key] = !$scope.gatesShown[k.key];
        savePref(k.pref, $scope.gatesShown[k.key]);
        pushGates();
      };
      function gatesHidden() {
        return $scope.gateKinds.filter(function (k) { return !$scope.gatesShown[k.key]; })
          .map(function (k) { return k.label.toLowerCase(); });
      }
      $scope.gatesAllShown = function () { return gatesHidden().length === 0; };
      $scope.gatesTitle = function () {
        var off = gatesHidden();
        return off.length ? 'Hidden for you: ' + off.join(', ') + '. Click to choose.'
                          : 'Gates you see. Click to hide some for you.';
      };
      pushGates();

      // ------------------------------------------------------------------
      // Collapsing the HUD
      // ------------------------------------------------------------------
      // Collapse to the status line, never to nothing: the bar keeps the restore
      // button. Persisted; not on lbUi (a click handler sets it, not ng-model).
      $scope.hudCollapsed = loadPref('collapsed', false) === true;

      // Setup out of the way while a session runs, for admins too (drivers have
      // had it since minimalMode). A remembered preference.
      $scope.autoSlim = loadPref('autoSlim', true) === true;
      $scope.toggleAutoSlim = function () {
        $scope.autoSlim = !$scope.autoSlim;
        savePref('autoSlim', $scope.autoSlim);
      };
      // Is the setup body hidden right now? The tab row goes with it, because a
      // row of tabs over nothing is a row of height buying nothing.
      $scope.setupHidden = function () {
        return $scope.isAdmin && $scope.autoSlim && $scope.sessionLive();
      };
      $scope.toggleCollapsed = function () {
        $scope.hudCollapsed = !$scope.hudCollapsed;
        savePref('collapsed', $scope.hudCollapsed);
      };

      // Each resizable panel has its own keys: the same pixels mean a different
      // size on each. `replace: true` makes $element[0] the .rm-root.
      var PANELS = {
        leaderboard: {
          el: function () { return $element[0].querySelector('.rm-table-wrap'); },
          wKey: 'width',    hKey: 'height',    minW: 200, minH: 80
        },
        hud: {
          el: function () { return $element[0]; },
          wKey: 'hudWidth', hKey: 'hudHeight', minW: 240, minH: 100
        },
        // A broadcast board is sized to a stream, so its own keys too.
        broadcast: {
          el: function () { return $element[0].querySelector('.rm-broadcast-board'); },
          wKey: 'bcWidth',  hKey: 'bcHeight',  minW: 260, minH: 90
        }
      };
      // px, null = follow the app window.
      var panelSize = {
        leaderboard: { w: loadPref('width', null),    h: loadPref('height', null) },
        hud:         { w: loadPref('hudWidth', null), h: loadPref('hudHeight', null) },
        broadcast:   { w: loadPref('bcWidth', null),  h: loadPref('bcHeight', null) }
      };

      // One style object per panel, rebuilt only on change: ngStyle's
      // $watchCollection is cheap on the SAME reference. Never mutate it.
      var styleCache = { leaderboard: null, hud: null, broadcast: null };
      var styleOpacity = null;

      function invalidatePanelStyles() {
        styleCache.leaderboard = null;
        styleCache.hud = null;
        styleCache.broadcast = null;
      }

      function panelStyle(name) {
        var o = Number($scope.lbUi.opacity);
        // The slider is shared by all three, so its move drops all three.
        if (o !== styleOpacity) { styleOpacity = o; invalidatePanelStyles(); }
        var style = styleCache[name];
        if (style) { return style; }
        var size = panelSize[name];
        style = { 'background-color': 'rgba(15, 17, 22, ' + o + ')' };
        if (size.w) { style.width = size.w + 'px'; }
        if (size.h) {
          style.height = size.h + 'px';
          style['max-height'] = size.h + 'px';
        }
        styleCache[name] = style;
        return style;
      }
      // Applied to the leaderboard container in minimal (driver) mode.
      $scope.lbStyle = function () { return panelStyle('leaderboard'); };
      // Applied to the app root everywhere else - admins on any tab, and
      // drivers outside a live session.
      $scope.hudStyle = function () { return panelStyle('hud'); };
      // ...and to the broadcast board, which is the whole app while it is on.
      $scope.bcStyle = function () { return panelStyle('broadcast'); };

      $scope.applyOpacity = function () { savePref('opacity', Number($scope.lbUi.opacity)); };

      // Every element with its own background follows the slider (the panel
      // fill, the header band and its border), through custom properties set on
      // the element: jqLite's .css() drops a --custom-prop.
      $scope.$watch('lbUi.opacity', function (op) {
        var o = Number(op);
        var css = $element[0].style;
        css.setProperty('--rm-panel-bg', 'rgba(15, 17, 22, ' + o + ')');
        // The header's tint and rule. Their alphas are the ones the stylesheet
        // used to hardcode, scaled by the slider so they fade in step.
        css.setProperty('--rm-accent-bg', 'rgba(255, 102, 0, ' + (o * 0.15) + ')');
        css.setProperty('--rm-accent-line', 'rgba(255, 102, 0, ' + (o * 0.5) + ')');
        // THE GRAYS LIFT AS THE FILL FADES. Tuned for a dark panel at the 0.85
        // default; below that they sit on the road and disappear.
        var t = Math.min(Math.max((0.85 - o) / 0.85, 0), 1);
        css.setProperty('--rm-muted', mixRgb([154, 160, 166], [232, 234, 237], t));
        css.setProperty('--rm-soft',  mixRgb([189, 193, 198], [241, 243, 244], t));
        css.setProperty('--rm-faint', mixRgb([95, 99, 104], [189, 193, 198], t));
        $element[0].classList.toggle('rm-see-through', o < 0.6);
      });
      function mixRgb(a, b, t) {
        return 'rgb(' + Math.round(a[0] + (b[0] - a[0]) * t) + ', '
          + Math.round(a[1] + (b[1] - a[1]) * t) + ', '
          + Math.round(a[2] + (b[2] - a[2]) * t) + ')';
      }

      // The board's measured size, for the driver bar and overlays. ONE
      // DIRECTION, board to bar (root-from-board converged on zero). Set directly
      // (jqLite drops --custom-props). A ResizeObserver, not a measuring $watch:
      // that forced 30+ layouts a second during live sessions.
      function measureBoard() {
        var board = $element[0].querySelector('.rm-table-wrap');
        var bar   = $element[0].querySelector('.rm-driverbar');
        var w = board ? board.offsetWidth : 0;
        var h = (board ? board.offsetHeight : 0) + (bar ? bar.offsetHeight : 0);
        // 'auto' rather than 0 while there is nothing to measure: a bar with no
        // width is a bar nobody can find the login button on.
        $element[0].style.setProperty('--rm-lb-width', w > 0 ? (w + 'px') : 'auto');
        $element[0].style.setProperty('--rm-lb-height', h > 0 ? (h + 'px') : 'auto');
      }

      var boardObserver = null;
      if (typeof ResizeObserver === 'function') {
        boardObserver = new ResizeObserver(measureBoard);
        // An identity check (querySelector forces no layout): has ng-if swapped
        // the board out? The observer answers size.
        $scope.$watch(function () {
          return $scope.minimalMode()
            ? $element[0].querySelector('.rm-table-wrap')
            : null;
        }, function (board) {
          boardObserver.disconnect();
          if (!board) { measureBoard(); return; }
          boardObserver.observe(board);
          var bar = $element[0].querySelector('.rm-driverbar');
          if (bar) { boardObserver.observe(bar); }
          measureBoard();
        });
      } else {
        // FALLBACK for a CEF with no ResizeObserver, the expensive way: KEPT, or
        // the driver bar loses its width.
        $scope.$watch(function () {
          if (!$scope.minimalMode()) { return ''; }
          var board = $element[0].querySelector('.rm-table-wrap');
          var bar   = $element[0].querySelector('.rm-driverbar');
          var w = board ? board.offsetWidth : 0;
          var h = (board ? board.offsetHeight : 0) + (bar ? bar.offsetHeight : 0);
          return w + 'x' + h;
        }, measureBoard);
      }



      // The HUD app host clips this app and only its layout editor can enlarge
      // it, so the grip stops at the host's edge.
      function hostBox() {
        var host = $element[0].parentElement;
        if (host && host.getBoundingClientRect) {
          var r = host.getBoundingClientRect();
          if (r.width > 0 && r.height > 0) { return r; }
        }
        // Standalone (no HUD host): the viewport is the only limit.
        return { right: window.innerWidth, bottom: window.innerHeight };
      }

      var resizeFrom = null;
      function onResizeMove(ev) {
        if (!resizeFrom) { return; }
        var panel = resizeFrom.panel;
        var w = Math.max(panel.minW, resizeFrom.w + (ev.clientX - resizeFrom.x));
        var h = Math.max(panel.minH, resizeFrom.h + (ev.clientY - resizeFrom.y));
        w = Math.min(w, resizeFrom.maxW);
        h = Math.min(h, resizeFrom.maxH);
        // Sized now, not in the async: the release clears resizeFrom and saves
        // the size before it runs.
        var size = panelSize[resizeFrom.name];
        size.w = Math.round(w);
        size.h = Math.round(h);
        $scope.$evalAsync(function () { invalidatePanelStyles(); });
      }
      function onResizeEnd() {
        document.removeEventListener('mousemove', onResizeMove);
        document.removeEventListener('mouseup', onResizeEnd);
        if (resizeFrom) {
          var size = panelSize[resizeFrom.name];
          savePref(resizeFrom.panel.wKey, size.w);
          savePref(resizeFrom.panel.hKey, size.h);
        }
        resizeFrom = null;
      }
      // Grip in the bottom-right corner of the panel. Listeners go on the
      // document so the drag keeps tracking even when the pointer leaves the
      // (small) grip element.
      function startResize(name, ev) {
        var panel = PANELS[name];
        var el = panel.el();
        if (!el) { return; }
        ev.preventDefault();
        ev.stopPropagation();
        var rect = el.getBoundingClientRect();
        var host = hostBox();
        resizeFrom = {
          name: name, panel: panel,
          x: ev.clientX, y: ev.clientY, w: rect.width, h: rect.height,
          // Room left between the panel's own top-left and the host's edges.
          maxW: Math.max(panel.minW, host.right - rect.left),
          maxH: Math.max(panel.minH, host.bottom - rect.top)
        };
        document.addEventListener('mousemove', onResizeMove);
        document.addEventListener('mouseup', onResizeEnd);
      }
      $scope.startLeaderboardResize = function (ev) { startResize('leaderboard', ev); };
      $scope.startHudResize         = function (ev) { startResize('hud', ev); };
      $scope.startBroadcastResize   = function (ev) { startResize('broadcast', ev); };

      function resetSize(name) {
        panelSize[name].w = null;
        panelSize[name].h = null;
        invalidatePanelStyles();
        savePref(PANELS[name].wKey, null);
        savePref(PANELS[name].hKey, null);
      }
      $scope.resetLeaderboardSize = function () { resetSize('leaderboard'); };
      $scope.resetHudSize         = function () { resetSize('hud'); };
      $scope.resetBroadcastSize   = function () { resetSize('broadcast'); };

      // The HUD app slot broadcasts this whenever the layout editor resizes
      // our window. A size stored from a bigger window would now hang past the
      // clip edge, leaving the grip stranded out of reach, so pull it back in.
      function clampStored(name, maxW, maxH) {
        var size = panelSize[name], panel = PANELS[name];
        if (size.w && maxW > 0 && size.w > maxW) {
          size.w = Math.max(panel.minW, Math.round(maxW));
          savePref(panel.wKey, size.w);
        }
        if (size.h && maxH > 0 && size.h > maxH) {
          size.h = Math.max(panel.minH, Math.round(maxH));
          savePref(panel.hKey, size.h);
        }
        invalidatePanelStyles();
      }
      $scope.$on('app:resized', function (ev, size) {
        if (!size) { return; }
        clampStored('hud', size.width, size.height);
        clampStored('leaderboard', size.width, size.height);
        clampStored('broadcast', size.width, size.height);
      });

      $scope.$on('$destroy', function () {
        document.removeEventListener('mousemove', onResizeMove);
        document.removeEventListener('mouseup', onResizeEnd);
        // The queue goes with the timer. A teardown that stopped the clock but
        // left eight notices waiting would show all of them the moment the app
        // came back, timestamped to a session that has since ended.
        if (noticeTimer) { clearTimeout(noticeTimer); noticeTimer = null; }
        noticeQueue.length = 0;
        // The drag listeners are on the root element, not on a row, so they
        // outlive every ng-repeat rebuild -- which is the point of delegating
        // them, and also why they have to be taken off by hand here.
        $element[0].removeEventListener('mousedown', onDragDown);
        document.removeEventListener('mousemove', onDragMove, true);
        document.removeEventListener('mouseup', onDragUp, true);
        if (vehErrTimer) { clearTimeout(vehErrTimer); }
        if (goTimer) { clearTimeout(goTimer); }
        // The size observer holds the board and the bar, which the HUD teardown
        // is about to throw away.
        if (boardObserver) { boardObserver.disconnect(); boardObserver = null; }
        stopLapTicker();
        // Going away: no editor is open, so Lua stops drawing its furniture.
        bngApi.engineLua('raceManager.setEditorOpen(false)');
        bngApi.engineLua('raceManager.setDerbyEditorOpen(false)');
      });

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
