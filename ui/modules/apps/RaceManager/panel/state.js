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
        limitWarnings: 3,       // track limits: warnings, and percent of the speed kept
        limitKeep: 65,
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
      // TRACK LIMITS, mirrored from the server. The penalty is the skips' own.
      $scope.trackLimit = { enabled: false, warnings: 3, keep: 65 };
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
      // How alike wrecks look on every PC. null: this server has no such setting.
      $scope.crashDamage = null;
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
