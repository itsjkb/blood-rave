# Blood Rave · Stage direction

Open on a full-bleed Tulum Jungle set. From across the room a viewer should see the silhouette first, then feel the kick change its size. Up close, a vocal bends the silhouette and a hi-hat lights the smallest filaments. Keep enough dark space between forms for a single spark to read on a 98-inch screen.

## Four ways to play a world

Keep each world's outline recognizable through every mood. Carry the selected palette through the moving surfaces and particles. Use the mood to light the shadows, rims and atmosphere. A palette change should remain visible in all four moods, including Industrial.

| Mood in blend order | Camera | Beat | Shape and light | Motion after the beat |
| --- | --- | --- | --- | --- |
| Tulum Jungle | 0.65× | 0.75× | Deep jade body, amber tips. Veins divide around a curving stem and pulse into the distance. | A short wake of drifting spores follows the branches. |
| Velvet Lounge | 0.35× | 0.45× | Plum shadows and a copper edge. Rounded folds spread light into local haze. | A soft echo lingers as the next fold arrives. |
| Vegas Club | 1.15× | 1.20× | Cyan and magenta pick out opposite sides of a rising fan. Leave black gaps between beams. | Drops open the fan wide. Pinpoints rush past the camera. |
| Berghain Industrial | 0.85× | 1.10× | Dark steel plates, hard corners and narrow red slits. The kick draws planes together. | Cut the wake short so a second kick has its own edge. |

### Visual cues for all 48 pairings

Read each row left to right while holding the same world, music, palette, spread and camera gesture. These are art targets for a shared scene pass. The world supplies the structure and the mood reshapes and lights it.

| World | Jungle | Lounge | Club | Industrial |
| --- | --- | --- | --- | --- |
| Tunnel | Ribs split around a jade opening | Copper rings trail through haze | Fans flare through the bore | Slotted steel ribs close on the kick |
| Fractal | Branches across the crystal folds | Soft plum facets echo | Neon planes scatter through facets | Cut faces and red seams |
| Lattice | Vines at the joints | Warm pools around the nodes | Beams between bright nodes | Gridded bars and slit light |
| Vortex | Forks follow the spiral | Long curved copper wake | Fan cuts across opening arms | Tight segmented rotor |
| Jelly | Amber veins around the bell | Soft dome and trailing tendrils | Fan rises behind a swelling bell | Ribbed dome with red cuts |
| Coral | Jade pores pulse in sequence | Plum haze fills the cavities | Bright shafts across the reef | Compressed cells, dark gaps |
| Nebula | Veins along a rippling curtain | Long overlapping silk folds | Neon fan opens under sheets | Steel pleats with red edges |
| Mycelia | Spore tips light branching stems | Copper echoes behind nodes | Cyan filaments cross magenta rays | Narrow joints snap together |
| Laser | Forked rays sweep the canopy | Diffuse copper sheets | Two depths of rising beams | Short hard beams through slits |
| Circuit | Creeping light on the traces | Copper rails leave a wake | Fan rises between neon rails | Rigid rails and red junctions |
| Flux | Branches weave around the wave | Twin ribbons linger | Peaks split the beam fan | Tight waveform against plates |
| Eclipse | Jade corona with amber forks | Soft plum limb and copper arcs | Rays spread past the orbital rings | Red cuts across a steel halo |

### Energy range

Start at **1.00×**. The nine stops are **0.40 · 0.55 · 0.70 · 0.85 · 1.00 · 1.20 · 1.45 · 1.80 · 2.20×**. Ease each change over half a beat, or 250 ms without tempo. Even between stops, movement should respond to the wheel. Keep music level, tempo, strobe state, world and mood independent of energy.

| Mood | Restrained · 0.40× | Neutral · 1.00× | Peak · 2.20× |
| --- | --- | --- | --- |
| Jungle | Sparse drift and small pulses | A wave runs along the branches | Faster travel, full pulses and showers of spores |
| Lounge | Slow glide, faint edge echo | Curved wakes overlap gently | Broad folds and more active motes, still soft |
| Club | Thin separated beams | Kick opens the fan | Fast travel, wide drops and bright tips with dark gaps |
| Industrial | Short stroke, clean gaps | Tight contraction on each hit | Stronger contractions and fast sparks, still a short decay |

## Reference beats

With effects cleared and the camera centered, repeat a phrase of isolated bass, sustained midrange, a high tick and a drop. Leave a rest to inspect the decay. Use neutral energy first, then both extremes.

| World | Bass | Midrange | Highs | Drop and release |
| --- | --- | --- | --- | --- |
| Tunnel | A ring changes diameter | The ribs twist around the bore | A fine inner edge lights | Perspective opens and the next ring comes through |
| Jelly | The bell breathes | Tentacles curl independently of the bell | A fine fringe sparkles | The bell expands and the tendrils reappear behind it |
| Eclipse | The corona swells around a dark core | An orbit bends or tilts | Hairline rays pick out the limb | The rings open, then separate cleanly from the core |

Hold RT during a repeat. Bloom and particle motion should swell while the high lines remain legible. Release it, pulse particles with View, then fire A. Each gesture needs a distinct silhouette or motion. Full LT or latched blackout must leave the stage black even during an invert or drop. Leave strobe off unless the operator explicitly selects it.

## Stage and operator panel

- Use the whole drawable, preserving aspect through zoom, screen changes and fullscreen. Keep the center clear of interface graphics. Hide all controls before the first frame. No scores, objectives, meters or recording badges on the stage.
- **H** reveals one dark native panel inset from the lower edge. Keep the stage visible above it. Give the current mood and smoothed energy a stable place even while recording or saving. Use two decimal places and fixed-width digits so **0.55×** and **1.45×** are unambiguous.
- Group source and signal, Auto/manual and world, then recording state with elapsed time and **Record** or **Stop**. Keep world and FX controls below. Use text for active states as well as color. Keep **H** and **R** discoverable. Check narrow windows for clipping and keep keyboard focus on the stage.
- The recorder takes a clean SDR composite. Toggling H must have no effect on its pixels. Use available display headroom for small bright peaks. Keep near-black steps distinct and preserve color through the highlight roll-off.

## Visual sign-off

These are checks to perform. Record evidence and hardware separately in the validation log.

1. Sweep the matrix above, then all eight palettes and four spreads. Repeat the three reference worlds with stacked mirror, kaleido, tile, warp and edge effects. Look for flat white fills, vanished detail and seams.
2. From each mood, visit each of the other three. Start blending immediately and finish in four beats or two seconds without tempo. Reverse midway and retarget a third mood. Check geometry, light, trails and motion for jumps while Auto, capture, manual FX and held gestures continue. Use continuous camera phase and interpolate all four weights in the same scene pass.
3. In each mood, step four times in both directions from neutral. Try rapid reversals, holds, bounds, simultaneous reset, wheel between stops, X chords and reconnect. Check the panel reading against the travel speed and visible beat response. Verify idle Live Only fades to black and synth fallback revives the image.
4. On the actual display, compare black and highlight ramps on SDR and EDR, then move fullscreen between displays. Inspect a 60 s recording with panel toggles and mood changes for clean edges, no interface and audio sync within 100 ms.
5. Measure a five-minute 3840×2160 run with morphs and stacked FX. Target mean ≥59 fps and p95 frame interval ≤20 ms. Report scene resolution, output resolution and recording cost separately. Keep physical Xbox and TV observations distinct from simulated input and offscreen renders.
