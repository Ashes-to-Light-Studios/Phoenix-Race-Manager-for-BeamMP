#### Added

- **Resets that fit fresh tires.** **Race → Tires and drafting → Reset in a
  session** (`tireResetFresh`) makes a driver's reset during a session or
  practice fit a new, cold set. Off as shipped: wear and heat stay, as before. A
  refused reset and a Repair pit stop never fit tires.
- **Tires wear across the tread.** The inner, center and outer thirds wear apart:
  negative camber wears the inner third first. A tire's tread is still one figure,
  the three together, and wears at the rate it did. The Tires app shows each third.
- **Heat can change wear** (**Heat changes wear**, `tireHeatWear`, off as shipped,
  needs wear and warm-up): an overheated tire wears up to three times as fast, a
  cold one a little faster.
- **Overheated tires can lose grip** (**Overheating**, `tireOverheat`, off as shipped,
  needs warm-up): down to **Hot grip** (`tireHotGrip`, 85% as shipped) 40 °C over the
  tire's window, and back as it cools.
- **Hot brakes can warm the tires** (**Brake heat**, `tireBrakeHeat`, off as
  shipped, needs warm-up): the core, and the inner third a little. Cars without
  brake temperatures are not affected.
- **Drivers can set their brake cooling** (**Brake cooling**, `brakeCooling`, off as
  shipped): a front and a rear slider for their own car beside the pit plan, 50 to
  150% of stock, with the discs' temperature. Locked while a session runs, and kept on
  the driver's PC for each model of car.
- **Details and a log for your own tires.** Two buttons beside the pit plan while
  wear or warm-up is on. **Details** turns the Tires app into a table, once the
  app is big enough to read it: what wear and heat leave of the grip, camber, load,
  brake temperature, the ground, and where each tire's heat comes from and goes.
  **Log to file** writes it all to a spreadsheet file in
  `settings/raceManager/tirelogs/`, ten rows a second for each tire.

#### Changed

- **Tire warm-up has real temperatures.** Each tire has an inner, center and
  outer tread temperature and a core, in °C, in place of one heat figure. The
  tread moves in seconds and the core over a lap, negative camber heats the inner
  third, and corners heat the outer third of the loaded tires. Tires start at the
  map's air temperature and reach their window after one to two laps
  at race pace, so **a server already running warm-up will feel different**.
- **The kind of tire counts.** The working window goes by the tire's own tread: 85
  to 105 °C for a race slick, 68 to 88 for a standard road tire, 64 to 84 for an
  off-road one.
- **Soft rubber wears faster.** Against a sport tire, which wears as before, a race
  slick wears 20% faster, a standard road tire 10% slower and the hardest about half
  as fast.
- **The ground counts.** Dirt, sand, grass, gravel, mud and snow take part of a
  slide, so tires heat and **wear less off the pavement than before**.
- **Warm-up's Rate scales the heat from sliding**, so a high rate now also makes
  tires run hotter, not only warm sooner.
- **The Tires app shows all four temperatures**: three colored bands a tire, the
  core's number on it, and red above the window.

#### Fixed

- **A lost tire shows GONE.** With a wheel broken off or its tire torn away, the
  Tires app and the `TIRES` readout kept showing its last wear.
- **A reset between sessions fits fresh tires again.** With a circuit loaded,
  auto practice counted as a practice, so a reset or a vehicle reload kept the
  wear and heat. It now does so only in a session or a practice you started.
- **A worn-out flat stays fixed after a reset.** With **Flat when worn out** on, a
  reset that fitted fresh tires could leave the tire flat with full tread.
