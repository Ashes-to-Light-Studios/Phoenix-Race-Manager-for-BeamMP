# The tire model

How Phoenix Race Manager works out a tire's heat, wear and grip, and how to tune
them. What the settings do for a driver is in the reference:
[Tire wear](REFERENCE.md#tire-wear), [Tire warm-up](REFERENCE.md#tire-warm-up) and
[Brake cooling](REFERENCE.md#brake-cooling).

Every constant of the model is in one table, `T.K`, at the top of
`lua/vehicle/extensions/raceManager/tireThermals.lua`. That file is the math
alone; `tireWear.lua` beside it reads the car, keeps each tire's state and writes
the grip and the brake cooling. It runs only in the driver's own car, and nothing
about a tire is sent to the server or to other drivers.

## The short version

For admins who want to know what the settings do to the numbers. Every formula is
in the sections below.

**Wear comes from sliding.** The game measures the work a sliding tire does, and
each tire adds it up. At 100% **Rate**, 13.3 million joules of it wear out a sport
tire on pavement. Rolling straight adds next to nothing. The rest is multiplying:

| What | Wears the tire |
|---|---|
| **Rate** 200%, 50% | Twice as fast, half as fast |
| A race slick, a standard road tire | 20% faster, 10% slower than a sport tire |
| Dirt; sand, gravel or grass; mud, snow or ice | 0.6, 0.5 and 0.3 of pavement |
| **Heat changes wear** on, 10, 20 or 40 °C over the window | 1.1, 1.5 or 3 times as fast |

**Setting the Rate.** Drive three laps at race pace and read the tread left on the
worst tire. 70% left is 30% gone, 10% a lap, so a set lasts 10 laps. Then:

```
new Rate = Rate now × laps a set lasts now ÷ laps you want
```

At 100% and 10 laps a set, 20 laps want 50%.

**Grip is two figures multiplied**, one for the tread and one for the heat. With
**Worn grip** at 85%:

| Tread left | 100% | 75% | 50% | 25% | 0% |
|---|---|---|---|---|---|
| Grip | 100% | 96% | 92.5% | 89% | 85% |

And a sport tire, best from 73 to 93 °C, on a 15 °C day with **Cold grip** at 90% and
**Hot grip** at 85%:

| Tire | 15 °C | 44 °C | 73 to 93 °C | 103 °C | 113 °C | 133 °C and over |
|---|---|---|---|---|---|---|
| Grip | 90% | 95% | 100% | 96% | 92% | 85% |

The last three need **Overheating** on: without it a hot tire keeps 100%. So a
half-worn tire at 113 °C has 0.925 × 0.92, 85% of its grip.

**What it comes to.** Three hard laps of Hirochi Raceway's short circuit in a
Bruckell Bastion on sport tires, everything at its shipped figure:

| | Front tread worn | Rear tread worn | Lowest front grip left by heat, once warm |
|---|---|---|---|
| Wear and warm-up | 31% | 16% | 99% |
| With Overheating, Heat changes wear and Brake heat too | 58% | 14% | 85% |

The fronts slid 28% more in the second run, and the heat wore them about 45% more
for the same sliding.

**Not in it:** tire pressure, and a choice of compound. The car's own tires decide
how soft they are and where they work best.

## Four temperatures

Each tire has four, in °C: **inner**, **center** and **outer** across the
tread, and the **core**, the carcass under them. Inner is the side facing the
car's centerline, on both sides of the car. A fresh tire starts with all four at
the air's temperature.

## What it reads

Once a frame, for each tire:

| Input | Unit | From |
|---|---|---|
| Slip | W | The game's `slipEnergy` |
| Load | N | `downForce` |
| Speed | m/s | `angularVelocity` × `radius`, at the tread |
| Brake | °C | `brakeCoreTemperature`: the disc's bulk, the slow part that reaches the rim. None on a car without brake heat |
| Air | °C | The map's temperature. 20 if the game has none |
| Road | °C | Air + `TRACK_OVER` |
| Ground | a number | `contactMaterialID1` and `contactMaterialID2`, the material under the tire |
| Tread | 0 to 1 | `treadCoef`, from the tire itself: 0 a slick, 1 all blocks. 1 on a mod tire that does not say |
| Softness | 0 to 1 | `softnessCoef`, from the tire itself: 1 the softest. 0.6 on a tire that does not say |
| Camber | degrees | **Derived.** The hub's axis, from its inner end to its outer, against the car's up. Negative with the top leaning in. Body roll is not in it |
| Transfer | -1 to 1 | **Derived.** (load on this side − load on the other) ÷ the axle's whole load |

Tires within 25 cm of each other along the car count as one axle, so duals share
one.

## Which zone works

Each zone starts with a third of the work. Camber leans it to the inner zone and
load transfer to the outer zone of the loaded tire:

```
inner  = 1/3 − CAMBER × camber − TRANSFER × transfer
center = 1/3
outer  = 1/3 + CAMBER × camber + TRANSFER × transfer
```

Each is at least `MIN_WEIGHT`, then all three are scaled to add up to 1. The code
has a place for tire pressure, which moves work between the center and the
shoulders, but nothing sets it yet.

## Heat in and out

The road takes part of the slip heat first, and the faster the rubber slides the
more it takes, because each bit of tread meets more fresh, cold road:

```
kept = slip ÷ (1 + ROAD_SLIDE × √(slip ÷ load)) × rate × ground
```

Slip ÷ load is the friction times the sliding speed. At a friction of 1 a tire
keeps a third of the heat sliding at 2 m/s and a seventh at 20 m/s. Load counts
as at least `SLIP_LOAD`. Rate is race control's warm-up **Rate**: it scales slip
heat only.

Ground is the tire's share of the sliding on the surface it is on. Loose ground
gives way, so part of the work goes into moving it. [Wear](#wear) is scaled by it too:

| Surface | Share |
|---|---|
| Asphalt, concrete, rock and anything else hard | 1 |
| Sandy road | 0.8 |
| Dirt, dusty dirt | 0.6 |
| Sand, gravel, grass | 0.5 |
| Mud, snow, ice | 0.3 |

The rest is all in W. `T` is a zone's temperature, `Tc` the core's, `share` the
zone's share from above.

| Flow | Into a zone | Into the core |
|---|---|---|
| Slip | kept × `SLIP_SURFACE` × share | kept × (1 − `SLIP_SURFACE`) |
| Flex | | `ROLL` × load × speed |
| Brake (`tireBrakeHeat`) | inner only: `BRAKE_INNER` of it | the rest of `BRAKE` × (Tbrake − Tc), never below 0 |
| Air | −h × (T − Tair) | −`AIR_CORE` × h × (Tc − Tair) |
| Road | −`TRACK` × share × contact × (T − Troad) | |
| Neighbors | `LATERAL` × (their T − T) | |
| Conduction | −`CORE` × (T − Tc) | the sum from the three zones |

- h = `AIR_STILL` + `AIR_SPEED` × speed^`AIR_POWER`
- contact = load ÷ `TRACK_FULL`, at most 1, so a wheel in the air touches nothing

Then T += heat ÷ capacity × time, with `ZONE_HEAT` for a zone and `CORE_HEAT` for
the core, in steps of at most `STEP`, so the result is the same at any frame
rate. Nothing moves while paused. Temperatures stay between `UNDER` below the air
and `MAX`.

## Grip

```
effective = EFFECTIVE × (each zone's T × its share, added up) + (1 − EFFECTIVE) × Tc
low, high = WINDOW_LOW and WINDOW_HIGH, each − WINDOW_TREAD × tread
heat      = (effective − Tair) ÷ (low − Tair), from 0 to 1
over      = (effective − high) ÷ OVERHEAT, from 0 to 1

by heat   = Cold grip + (1 − Cold grip) × heat − (1 − Hot grip) × over
by wear   = 1 − (1 − Worn grip) × wear
grip      = by wear × by heat
```

So a tire has its **Cold grip** at the air's temperature and all of it from the
bottom of its working window to the top. With **Overheating** (`tireOverheat`) on it
loses grip again above the window, down to its **Hot grip** 40 °C over. With it
off, `over` is 0.

The grip scales the friction of the tire's tread nodes, the way the game scales it
for a flat, whenever it has moved by 0.005. It is one figure a tire: the tread nodes
are two rings with none in the center, so a zone has none of its own. A reset puts the
game's friction back, and the grip is written again.

The window is 20 °C wide, and cooler the more tread a tire has:

| Tire | Tread | Window |
|---|---|---|
| Race slick | 0 | 85 to 105 °C |
| Sport | 0.5 | 73 to 93 °C |
| Standard road | 0.7 | 68 to 88 °C |
| Off-road | 0.85 | 64 to 84 °C |
| Mud, crawler, paddle | 1 | 60 to 80 °C |

## Wear

Each zone wears by its own share of the sliding:

```
amount = slip × ground × soft × rate ÷ WORN_J × time
zone  += 3 × share × hot × amount
tire   = the mean of the three zones, at most 1 (worn out)
soft   = 1 + SOFT × (the tire's softnessCoef − SOFT_EVEN)
```

Rate is race control's wear **Rate**. The 3 makes the tire's wear come to the
amount however it is spread: camber moves wear about and adds none. The readout, pit
stops, grip and flats go by the tire. A zone may pass 1, with the inner shoulder
through to the cords while the rest still holds.

`hot` is 1 unless **Heat changes wear** (`tireHeatWear`) is on. Then it goes by the
zone's own temperature:

| Zone | hot |
|---|---|
| In the tire's window | 1 |
| Over it | 1 + `HOT_WEAR` × (°C over)², at most `HOT_WEAR_MAX`: 1.1 at 10 over, 1.5 at 20, 3 at 40 |
| Under it | Up to 1 + `COLD_WEAR`, stone cold |

`softnessCoef` is the game's figure for the tire: 1 a race slick, 0.8 sport, 0.7
standard road and off-road, 0.3 to 0.5 bias ply and heavy truck, 0.6 on a tire that does
not say. A sport tire wears as it did before there was a figure, a race slick 20%
faster, a standard road tire 10% slower.

## Brake cooling

BeamNG works out each disc's temperature itself, in its `wheels.lua`. What the moving
air takes goes by a figure each brake has, `brakeVentingCoef`:

```
face to air = (40 + 5 × speed × brakeVentingCoef) × area × (Tface − Tair)
bulk to air = (40 + 3.6 × speed × brakeVentingCoef) × area × (Tbulk − Tair)
```

Those are for a vented disc: the game has its own factors for solid discs and drums.
With **Brake cooling** (`brakeCooling`) on, each front and rear `brakeVentingCoef` is
the car's own times the driver's slider, 0.5 to 1.5. The 40, which cools a standing
car, and radiation stay stock. Everything else about the brakes is the game's: fade,
glazing, glow and melting.

The Bastion's three laps run through the game's equations, its braking taken from the
logged speed, come within 21 °C of the logged front disc and 9 °C of the rear. The last
two laps at other settings:

| Cooling | Front disc, mean °C | Rear disc | Front tire, with Brake heat on |
|---|---|---|---|
| 50% | 316 | 219 | 2.0 °C warmer |
| 75% | 273 | 192 | 0.9 °C warmer |
| 100% | 238 | 171 | 101.4 °C |
| 125% | 211 | 153 | 0.7 °C cooler |
| 150% | 189 | 139 | 1.2 °C cooler |

Measured in the game since, with the brakes off, the same car's discs lost heat at
about half the stock rate at 50% and one and a half times it at 150%.

How much that matters is up to the pads. The braking the game's pads give, by the
temperature of the disc's face:

| Pads | 100 °C | 200 °C | 300 °C | 400 °C | 550 °C |
|---|---|---|---|---|---|
| Basic | 100% | 100% | 96% | 82% | 36% |
| Premium | 100% | 100% | 99% | 94% | 68% |
| Sport | 99% | 100% | 100% | 99% | 91% |
| Semi-race | 93% | 98% | 100% | 100% | 100% |
| Full race | 86% | 95% | 98% | 100% | 100% |

The face runs 60 to 120 °C over the mean above at the end of a stop. So on a short
track a car on race pads gives nothing away at 50% but tire heat, while road pads fade.

## The constants

| Constant | Value | Why |
|---|---|---|
| `ROAD_SLIDE`, `SLIP_LOAD` | 1.4, 500 N | The car below put over twice the slip into its fronts as its rears. Without this the fronts cook while the rears never warm |
| `SLIP_SURFACE` | 0.8 | Sliding heats the rubber on the road; the rest is the carcass twisting |
| `ROLL` | 0.02 | The rolling resistance of a sticky tire worked hard |
| `BRAKE` | 3 W/K | Hard laps with 170 to 260 °C brakes put 3 to 6 °C on the core |
| `BRAKE_INNER` | 0.1 | The inner shoulder sits by the disc |
| `AIR_STILL`, `AIR_SPEED`, `AIR_POWER` | 2, 1.7, 0.8 | A parked tire takes minutes to cool; the 0.8 is the usual one for air over a surface |
| `AIR_CORE` | 0.45 | Only the sidewalls show the core to the air |
| `TRACK`, `TRACK_FULL`, `TRACK_OVER` | 10 W/K, 1000 N, 10 °C | What the road takes without sliding. It is warmer than the air |
| `LATERAL` | 12 W/K | Rubber conducts badly, so camber shows across the tread |
| `CORE` | 45 W/K | A spike in the tread is gone in a few seconds |
| `ZONE_HEAT` | 150 J/K | About the top millimeter of rubber. Two seconds locked spikes the tread by 26 °C, one by 16 |
| `CORE_HEAT` | 3300 J/K | One to two laps to the window |
| `CAMBER` | 0.05 a degree | Three more degrees give 8 to 18 °C from inner to outer |
| `TRANSFER` | 0.2 | Corners work the outer shoulder without undoing the camber |
| `MIN_WEIGHT` | 0.05 | No zone is ever quite off the road |
| `WINDOW_LOW`, `WINDOW_HIGH` | 85, 105 °C | A slick's usual window |
| `WINDOW_TREAD` | 25 °C | Puts each car below in or near its own window on the end that works |
| `GROUND` | the table above | Set by judgment. At 1 the buggy wore its rears 40% faster a km on dirt than on pavement, at 0.6 a little slower |
| `EFFECTIVE` | 0.75 | Grip is mostly the tread's |
| `OVERHEAT` | 40 °C | Tires fade, they do not fall off a cliff |
| `WORN_J` | 13.3 MJ | The sliding that wears a tire out at 100%, as it has been since wear came in |
| `SOFT`, `SOFT_EVEN` | 1, 0.8 | Half the rate for the hardest tires, a fifth more for the softest |
| `HOT_WEAR`, `HOT_WEAR_MAX` | 0.00125 a °C², 3 | Set on the Bastion's front left, below. The limit is for lockups |
| `COLD_WEAR` | 0.15 | Cold rubber tears a little |
| `STEP`, `STEPS` | 0.02 s, 50 | A zone settles in seconds, so a step this short is exact enough. At most 50 a frame, so a stall cannot pile up work |
| `UNDER`, `MAX` | 5, 250 °C | Limits no real drive reaches, for nonsense from the game |

### Where they come from

A log of three laps of Hirochi Raceway's short circuit (68 s a lap, air 15 °C) in a
Bruckell Bastion Sport GT 6.5 (A), driven hard: the fronts slid in almost every
corner. Replayed through the model, the mean effective temperature of each lap is:

| Tire | Lap 1 | Lap 2 | Lap 3 | After five more | First in its window |
|---|---|---|---|---|---|
| Front left | 59 | 93 | 99 | 105 | 17 s |
| Front right | 50 | 91 | 107 | 118 | 36 s |
| Rear left | 44 | 68 | 74 | 76 | 108 s |
| Rear right | 43 | 69 | 78 | 80 | 92 s |

The last column counts from pulling away, to the 73 °C its sport tires start at.
With half the sliding the fronts settle at 85 to 94 and the rears at 65 to 67. One
lap of it is in `tests/tire_thermals_test.lua`, which holds the constants to these
figures. It is one car and one driver, so more cars check it below.

Five more runs check them. Mean effective temperature on the third lap, air 15 °C,
all on Hirochi's short circuit but the last, on Johnson Valley's desert short
course. Tread and ground are added by replaying the logs, which were driven
before the model had them:

| Car | Window | Front left | Front right | Rear left | Rear right |
|---|---|---|---|---|---|
| Bruckell Bastion Sport GT, sport tires | 73 to 93 | 104 | 99 | 75 | 77 |
| Civetta Scintilla Race, slicks, with spins | 85 to 105 | 57 | 58 | 99 | 98 |
| Gavril Grand Marshal, stock | 68 to 88 | 75 | 77 | 63 | 62 |
| Trackfab buggy, a mod, off-road tires | 64 to 84 | 42 | 44 | 71 | 74 |
| The same buggy on dirt | 64 to 84 | 32 | 34 | 55 | 62 |

Wear over the same runs at 100%, tire by tire, with the wear of the inner, center
and outer tread in brackets:

| Run | Tire | Heat wear off | Heat wear on |
|---|---|---|---|
| Bastion, 3 laps | Front left | 37% (43, 37, 31) | 51% (68, 50, 36) |
| Scintilla, 3 laps with spins | Rear left | 71% (92, 71, 50) | 74% (98, 73, 51) |
| Grand Marshal, 3 laps | Front left | 21% (21, 21, 21) | 22% (22, 22, 22) |
| Buggy, 3 laps | Rear right | 30% (30, 30, 30) | 31% (30, 31, 31) |

So heat wear costs a driver who overheats a tire, and hardly touches one who does not.

Overheating does the same to grip. The mean grip left by heat on the third lap, at 90%
Cold grip and 85% Hot grip, in % front then rear:

| Run | Air 15 °C | Air 30 °C |
|---|---|---|
| Bastion | 95, 97 / 100, 100 | 91, 92 / 99, 99 |
| Scintilla | 96, 96 / 99, 99 | 98, 98 / 95, 96 |
| Grand Marshal | 100, 100 / 99, 99 | 98, 98 / 100, 100 |
| Buggy | 96, 96 / 100, 100 | 98, 99 / 98, 98 |

- The end of the car that slides does the heating. The other end stays under the
  window, most of all a light one: the buggy's fronts carry 1,600 N each.
- Raising `ROAD_SLIDE` or `ROLL` warms the idle end by a few degrees at most, and
  costs the lockup its spike.
- A stop from 165 km/h with the wheels locked added 22 to 47 °C to the tread in
  the first second and 37 to 79 °C in two. A lockup from 20 m/s adds 16 and 26.
- The Scintilla's rears, at 2.5° of negative camber, ran 8 °C hotter inside than
  outside. With 3.5° the model gives 12.
- Parked for 86 s, the Bastion's tires lost 21 to 40 °C.
- Two seconds of wheelspin add about 15 to 19 °C on hard ground and 5 to 6 on sand.

## Tuning it

**Details** beside the driver's tire buttons in the main panel turns the
[Tire Wear app](REFERENCE.md#tires-prm) into a table of every flow above, live, in W. **Log
to file** writes a row a tire ten times a second to
`settings/raceManager/tirelogs/` in the BeamNG user folder, as CSV. The W in it
are means over the row: `slip_W` is the game's, `kept_W` the tire's part. `ground`,
`ground_share` and `tread` are what the tire is on and what it is. `wear_rate` is how
fast the last slide wore it against a sport tire in its window on hard ground.
`grip_wear` and `grip_heat` are what each leaves of `grip`, and `cooling_pct` is that
wheel's brake cooling. A flat or lost tire has no rows. A log runs until you click
again or leave the server.

Drive three or four laps at race pace, then look at:

1. **Where it settles.** `effective_C` in the tire's window, or a little over, on
   the tires doing the work.
   Too hot: raise `AIR_SPEED`.
2. **Front against rear.** If one end cooks while the other stays cold, compare
   their `slip_W` and `kept_W`. Raising `ROAD_SLIDE` brings them together, and
   makes every slide heat less.
3. **Time to the window.** In lap one or two. Too slow: lower `CORE_HEAT`.
4. **Spikes.** Two seconds of locked wheel should add 20 to 40 °C to the zones.
   Too much: raise `ZONE_HEAT`.
5. **Wear.** `wear_rate` near 1 on a tire kept in its window, over 1.5 on one that is
   cooked. Race control's **Rate** sets the length of a stint, so leave `WORN_J` alone.
6. **Across the tread.** Compare `inner_C` and `outer_C` with `camber_deg`. Too
   flat: raise `CAMBER`, or lower `CORE`.
