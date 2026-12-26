# Pumps N' Hoses addon for Slurry Pipe System

**FS25 mod · version 1.0.0.2 · by Oscar Mods**

A bridge mod that makes the *Pumps N' Hoses* pack and *Slurry Pipe System* work together. With it,
the pack's pumps, tankers, tanks, separator and applicators take the pipe mod's couplers and pipes,
its fermenters are fed and emptied through stand pipes, and slurry that travels between the two
keeps its thickness and crust.

The only things the addon brings of its own are the two stand pipes. It changes nothing in either
mod: everything it does happens in memory while a savegame is running, and is undone when the
savegame is closed.

## Requirements

| Needed | Notes |
|---|---|
| Farming Simulator 25 | |
| Pumps N' Hoses pack | the official DLC; must be active in the savegame |
| Slurry Pipe System (`FS25_SlurryPipeSystem`) | 1.0.2.1 or newer; 1.0.2.2 or newer recommended |

If the pack is not active, or the pipe mod is missing something the addon needs, the addon stays idle
and writes one line to the log saying why.

## Changes in 1.0.0.2

- **New: hose fitting** (shop: slurry tools). A hand-carried fitting that plugs onto any pipe coupling
  and takes an umbilical hose with the hose wrench. Two fittings joined by a hose count as one pipe
  run, so a pump can push through an umbilical hose into a store or a tanker. A fitting on a coupling
  also works as the far end of a pump's own umbilical hose. Slurry is only pushed through the hose,
  never drawn; the hose swells while it is in use, and thickness and crust arrive with the slurry.
- **Thick slurry slows a helper's applicator**: the working speed drops with the flow, as on the pipe
  mod's own tankers, and only while spreading. A helper no longer stops "empty" on thick slurry.
- **A helper's job ends when every outlet is blocked** (the message still reads "empty").
- **Fixed: an umbilical hose never clogged on thick slurry.**
- **Fixed: the built-in compressor of the PW 121 and G 400 would not start** with the addon active.
- **Fixed: a valve saved open on a coupling that only carries a fitting stayed shut after a reload.**

## Changes in 1.0.0.1

- **New: stand pipes for fermenters** (slurry in, digestate out). They replace the single coupler the
  fermenters had in 1.0.0.0. A fermenter placed with 1.0.0.0 keeps working; its coupler is gone and a
  stand pipe takes its place.
- **Fixed: the pipe mod's own PTO Slurry Pump moved nothing** while the addon was active.
- **Fixed: PU 100 / PU 300 asked for an umbilical hose** with a pipe on both couplers. With both
  couplers piped the pump now starts on the coupler to coupler route.
- **Fixed: slurry could be drawn out of an inlet-only coupler.** The pump now refuses and says why.
- A stream shows at a store's inlet while a pack pump fills it (needs Slurry Pipe System 1.0.2.2).
- With Slurry Pipe System 1.0.2.1 a PU pump piped to a store with its valve open can raise a script
  error in the log; 1.0.2.2 fixes it.

## Install

Put `FS25_SlurryPipeSystemPumpHosesAddon.zip` in your mods folder and activate it together with the
two mods above. It can be added to an existing savegame and taken out again: the addon keeps its
own small files in the savegame folder and writes nothing into the game's own vehicle or placeable
files.

## What it adds

### Machines with couplers

| Machine | Couplers | Extras |
|---|---|---|
| Schouten JC 450 | 3 | water tank fills through coupler 1 |
| Schouten PW 121 | 2, plus 2 with the platform option | water section fills through coupler 1 when fitted |
| Schouten G400-15 / G400-25 | 4 on the swing arms, or 4 on the platform option | water through coupler 1 / 5; arms cannot fold while a pipe is on them |
| Schouten PU 100 / PU 300 | 2 | work as through pumps |
| Stallkamp mobile separator | inlet + outlet | see *Separator* |

A slurry tank on these machines never takes water. Only the machine's own water tank does, and only
through the coupler named above.

### Pumps work through pipes, with a route you choose

The pack's pumps no longer draw from whatever happens to stand next to them. A pump moves liquid
only along a route, and you choose the route from the cab:

- **own tank → umbilical hose** (the pack's normal behaviour)
- **coupler → umbilical hose** (feed the hose straight from a store or tanker on a pipe)
- **own tank ↔ coupler** (fill or empty the machine through a pipe)
- **coupler → coupler** (through pump: tanker to store, store to tanker, either way)

Only ends that really have a pipe on them are offered. The chosen route, where it draws from, where
it goes and how much room is left are shown in an extra box under the pack's own pump box. If the
pump cannot start, the reason is shown (valve closed, nothing to pump, no room, too thick).

### Thickness and crust travel with the slurry

Slurry Pipe System tracks how thick slurry is and how much crust has settled. The addon carries that
through the pack's pumps:

- thick slurry pumps slower; at 90 % and above the pump will not start until the store is mixed or watered down
- a tanker or store that receives slurry through a pack pump inherits its thickness and crust
- in the umbilical hose, thick slurry shortens the reach and wears the hose faster; booster pumps buy the reach back

### Stallkamp tanks

| Building | Couplers | Mixer |
|---|---|---|
| Flat steel tank, open, 13 / 19 / 25 m | 2 | yes |
| Flat steel tank, closed, 13 / 19 / 25 m | 1 | no |
| Corrugated steel tank, open, 17 / 25 / 32 m | 2 | yes |
| Corrugated steel tank, closed, 17 / 25 / 32 m | 2 | yes |

- Tanks with a mixer have a switch on the outside: walk up to it and turn the mixer on or off. A
  running mixer breaks up the crust over time, exactly as the pipe mod's own fixed mixers do. On open
  tanks the slurry has to be high enough to reach the mixer.
- Open tanks grow the pipe mod's crust plants when they are left unmixed.
- Tanks feed by gravity where the pipe mod supports it.

### Stand pipes for fermenters (new in 1.0.0.1)

A fermenter has no coupler of its own. Slurry goes in and digestate comes out through two small
buildings from the build menu (production, factories):

| Stand pipe | Pipe colour | What it does |
|---|---|---|
| Stand pipe: slurry in | green | slurry pumped into its coupler goes into the fermenter |
| Stand pipe: digestate out | brown | takes the fermenter's digestate, to be pumped away from its coupler |

- Place the stand on its concrete base within pipe length (about 4 m) of a fermenter wall. A rear
  piece appears on the wall and a pipe joins the two. Move the stand and the rear piece jumps to the
  next fixed point round the tank. Out of reach, the spot is refused.
- The rear piece keeps its height on the tank whatever the ground under the stand does.
- A stand pipe works with the fermenter it is piped to. What that fermenter cannot take yet waits in
  the stand pipe and is passed on as room comes free.
- Works on the pack's Stallkamp fermenters (20, 26, 30 m).

### Other mods built on the pack

- **PlanET PnH Extension** (`FS25_PlanET_BGA_PnH`, by Kastor [D-S-Agrarservice]): the stand pipes
  work on its eight fermenters (20, 23, 25, 26, 2x20, 31, 32 and 33 m); on the 2x20 m they lock onto
  either tank. Its bunkers, generators, flares and tower separator carry no pipe couplers.

### Separator

The mobile separator takes slurry in through one pipe and sends the thinner liquid out through the
other (back to the same store or on to another one). The solids land on its own heap as before.
Separating lowers the thickness and crust of the store it draws from.

The screw press can be set in five steps from loose to tight at the machine's switch. A tight screw
takes more solids out of each litre but puts less slurry through per hour.

### Blocked outlets on applicators

The Schouten SP 12260, SPC 1230, SP 8040 and BS 900 can block while spreading. How often depends on
the crust of what is being pumped: clean slurry almost never blocks, crusty slurry blocks often.

- A blocked outlet leaves a strip unspread; a blocked macerator starves every outlet behind it.
- Outlets are cleared on foot at the outlet. Macerators are cleared from the tractor seat.
- Nothing can be cleared while the applicator is on or the pump is still running.
- The pipe mod's own spreader box shows the outlets, with a red cell for each one that is blocked.

Blockages follow the pipe mod's "blockages" setting, so turning that off turns these off too.

## Keys

All four can be changed in the game's controls menu.

| Action | Default | Where |
|---|---|---|
| Pump route: next | Left Alt + U | in the machine |
| Pump route: previous | Left Alt + K | in the machine |
| Applicator: clear blocked macerator | Left Alt + L | in the tractor |
| Separator: screw press tighter | Left Alt + R | on foot, at the separator's switch |

Turning a tank mixer or the separator on and off, and clearing an outlet, use the game's normal
activate key.

## Not linked, on purpose

These parts of the pack carry no slurry through pipes and are left exactly as the pack made them:
the hose reels and reel carrier, hose bridge and hose pallet, the AC 115 compressor, the HS 5100
tool carrier, the water pump, the three separator buildings, the BHKW units, the silage and manure
bunkers and the decorations.

## Design

### Principles

1. **Neither mod is edited.** The addon ships no file of the pack and no file of the pipe mod. All
   changes are made in memory after both mods have loaded.
2. **Everything is reversible.** Each function the addon replaces is recorded and put back when the
   savegame closes.
3. **No version pin.** At start the addon checks that every function it relies on exists. A part
   whose functions are missing switches itself off and says so in the log; the rest keeps working.
4. **Multiplayer and saving from the start.** Every piece of state the addon adds is sent to the
   other players and written to the savegame in the same step it was built.

### How a machine is linked

`links.xml` is the list of everything the addon links. Each entry names one item of the pack and a
setup folder:

```
links.xml
setups/
  vehicles/<machine>/setup.xml     coupler list in the pipe mod's own setup format
  vehicles/<machine>/nodes.i3d     empty transform nodes only: where the couplers sit
  placeables/<building>/...
scripts/
```

At map load the addon hands these setups to the pipe mod's manager, which then treats the pack's
machines like any machine it supports itself. The node files hold positions and names and nothing
else; the nodes are hung on the machine's own live nodes, so couplers on a folding arm fold with it.

The stand pipes are the exception: they are buildings of the addon itself (`placeables/standPipe`),
with their own model and their coupler written in their own file.

Behaviour that a setup alone cannot give is added by small modules, each switched on per item by an
attribute in `links.xml`.

### Modules

| Script | Job |
|---|---|
| `PnHLink` | shared helpers: finding both mods, reversible function wrapping, log and test notes |
| `PnHLinkSetups` | reads `links.xml`, hands the setups to the pipe mod |
| `PnHLinkWater` | keeps water out of slurry, diesel and DEF tanks |
| `PnHLinkWaterTank` | points the pipes at a machine's water tank while water is coming in on its water coupler |
| `PnHLinkSpill` | an open, unconnected coupler on a linked machine spills |
| `PnHLinkFoldLock` | no folding while a pipe is on a swinging coupler |
| `PnHLinkPumpSource` | pipes are the only source a pack pump accepts |
| `PnHLinkRoute` | route list, route choice, moving the litres, thickness and crust, hose reach and wear |
| `PnHLinkPanel` | the route rows under the pack's pump box |
| `PnHLinkControls` | linked pump machines keep the pack's own keys and on/off switch |
| `PnHLinkSeparator` | separator through pipes, screw setting, info rows |
| `PnHLinkMixer` | tank mixer switch, mixing, sound |
| `PnHLinkStandPipe` | stand pipes: rear piece on the fermenter wall, the pipe, passing liquid to and from the fermenter |
| `PnHLinkBlockage` | outlet and macerator blockages, spreading strips, clearing |
| `PnHLinkBoard` | blocked outlets in the pipe mod's spreader box |
| `PnHLink*Event` | network events for routes, mixers, blockages and the screw setting |

### Multiplayer

Liquid is only ever moved on the server. Players' games run the keys, the on-screen rows and the
warnings. A change made by a player goes to the server and from there to everyone else; a player who
joins later is brought up to date for every machine.

### Savegame

The addon writes four small files of its own into the savegame folder and nothing anywhere else:

| File | Holds |
|---|---|
| `pnhLinkRoutes.xml` | the chosen route of each pump |
| `pnhLinkMixers.xml` | which tank mixers are running |
| `pnhLinkBlockages.xml` | which outlets and macerators are blocked |
| `pnhLinkSeparators.xml` | the screw setting of each separator |

Because nothing is added to the game's own files, a savegame opens normally with the addon removed.

### Log and test notes

In normal use the addon writes one line when it starts and otherwise only reports something that is
missing or wrong. For troubleshooting, the console command `pnhLinkNotes` switches detailed notes on
for the running session; every line is tagged `[PnH-Link]`.

## Known limits

- While water is flowing into a machine's water tank, its slurry couplers are refused: the pipe mod
  works with one tank per machine at a time.
- Water cannot be pumped back out of a machine's water tank through a pipe.
- The valves on the pack's machines and tanks do not animate when opened or closed.
- With a mixer running there is a sound but no moving part.
- Stand pipes work on the pack-style fermenters only, not on the base game biogas plants (the pipe
  mod has its own couplers for those).
- A stand pipe valve left open with no pipe on it spills onto the ground.
- A tanker keeps emptying into a slurry-in stand pipe after the fermenter is full; the rest waits in
  the stand pipe.
- Nothing of a stand pipe's rear piece or pipe is saved: it is worked out again from where the
  stand and the fermenters are.
- The BS 900 has spreading strips but, like the other applicators, still shows every slurry effect
  when a strip is blocked.

## Credits

- Slurry Pipe System and this addon: Oscar Mods
- Pumps N' Hoses pack: its respective authors and GIANTS Software. This addon is not affiliated with
  or endorsed by them and includes none of their files.
