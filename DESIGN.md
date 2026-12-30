# Blood Rave · Stage direction

Open on a full-bleed Jungle set. From across the room a viewer should see the silhouette first, then feel the kick change its size. Up close, a vocal bends the silhouette and a hi-hat lights the smallest filaments. Keep enough dark space between forms for a single spark to read on a 98-inch screen.

## Live direction

The [live control map](README.md#xbox-controller) is the reference for v2.7. A player should be able to play a phrase with the panel closed. Reserve A, B, X and Y for continuous performance. Keep a held trail alive across a world change and carry a charge into the next world. The release belongs to the player, even if Auto is preparing a cut.

Use the D-pad for where you are, View for color, and Menu for geometry effects. Leave the bumpers available for sustained energy and the triggers for momentary pressure. A player can set a fast pace, pull the scene into black with LT, then return to that same pace. Keep the world silhouette, deep shadows and space for a brighter hit at every stop.

**Energy in the v2.6 playtest.** Make a single step legible through movement. In Suspension, watch how quickly the nearest tower passes. In Pendulum, follow the weight and its reflection together. In Groove, watch the vinyl slide beneath the jewel without breaking contact. In Ferrotide, move the liquid while the nebula stays steady. In Freefall, use the passing gates to show speed. Limit glare and keep rhythmic accents tied to the music.

Give the operator a brief, optional indication of the chosen value when a shortcut changes it, such as **Tile 2×2** or **Energy 1.20×**. Use the existing overlay layer, keep the center clear and leave recordings clean. A player who hides feedback must still feel the change in the scene.

Auto should take its cue from the current shot. When the music thins out, let a swing or a wave finish. When the kick returns, a local response can carry the moment without a cut. Honor the player's world choice immediately and keep their palette and effects through a manual phrase. The [v2.6 brief](docs/v2.6.0-brief.md) defines the handoff and the listening test.

### When Auto moves

The director reads the existing analyzer once per frame. It tracks recent bass onsets, the musical bed between them, snare tension and clock confidence in fixed storage. It also listens in manual play. Only Auto applies its pacing and makes changes. No controller actions are synthesized.

- **Groove.** Count reliable attacks at least 0.67 beat apart. A phrase is a group of 16 counted attacks. A tempo jump over 10%, a long gap, a return or 300 ms of quiet resets the phrase. A dip in confidence alone leaves the count intact. Do not infer song structure or schedule an action on a future frame.
- **Break.** Learn the longer gaps in a syncopated pattern, retaining 95% of that spacing per attack and admitting fresh intervals up to 2.5 seconds. A longer gap can land once after an established groove. Subsequent kicks more than 2.5 seconds apart still count toward world and palette decisions, but they cannot arm another return on their own. After three grounding kicks, let a sustained melody breathe as the low end retreats. Ease forward travel toward 60% and let predictive movement fall away with missing beats. A snare roll gathers speed progressively. Keep the frame open for the return.
- **Return.** Require a fresh low-end onset after a musical gap, or a full-band hit resolving a strong roll. The gap must exceed both 2.15 beats and 1.78 times recent kick spacing, with at least 300 ms of sustained musical activity during the break. It can land with no tempo lock. Protect a held A and its tail. Speed rises briefly, then settles over the same shot. A roll that fades leaves no queued hit. A short mute keeps the evidence for up to two beats of the last known tempo. Longer silence clears it. Synth uses its own timed drop. A soft kick during a breakdown keeps the established groove in memory. A medium kick strong enough to cross the impact threshold can spend the accent early. Auto cannot know whether a bigger hit will follow.

  **Breakdown limits in the listening test.** With a synthetic bed at 0.15, a single low-band pulse at 0.30 left the next return available. At 0.32 it took the hit early in all five test patterns. Two 0.30 pulses one bar apart during the four-bar break masked the real return on four-on-the-floor at 128 BPM, garage at 132 and two-step at 174. Hip-hop at 90 and half-time at 140 still landed. These readings describe the fixture. Real input levels depend on the mix.

- **Choice.** At each eligible phrase boundary consider a single world, palette or symmetry change, in that order. Let 32 counted beats pass before moving worlds, or 48 when measured energy at the boundary is below 0.25. Protect a palette edit for 16 counted beats. Let a transition, blackout, charge or impact finish. A missed opportunity expires.
- **Uncertain tempo.** After 12 seconds of audible time since the last opportunity, permit one decision on a real low-end onset in a run of at least three kicks. The timer survives small confidence changes so irregular beats can still move a set along. Require 48 counted onsets for a world switch. Separate accepted unlocked attacks by at least 320 ms. Keep listening through a beatless bed without inventing pulses or changing scenes.
- **Handoff.** Selecting a world takes manual control immediately. View or `0` starts a fresh phrase and restarts the scene and palette counters. Blend camera participation over one beat. Apply the speed envelope to increments of distance, roll and local animation time so changing the rate cannot relocate the camera. Pass the same blended rate into Freefall’s descent through a separate native scalar. Keep the real clock for the sky, audio, held gestures, dive recovery and capture.

The optional control readout and lessons stay in AppKit. Neither the 420-byte stage frame nor the recording shader carries director diagnostics. The isolated replay logs the observed section, phrase position, confidence and camera rate outside the app.

## Five ways to play a world

Keep each world's outline recognizable through every mood. Carry the selected palette through the moving surfaces and particles. Use the mood to light the shadows, rims and atmosphere. A palette change should remain visible in all five moods, including Warehouse.

| Mood in blend order | Camera | Beat | Shape and light | Motion after the beat |
| --- | --- | --- | --- | --- |
| Jungle | 0.65× | 0.75× | Deep emerald body, lime tips. Veins divide around a curving stem and pulse into the distance. | A short wake of drifting spores follows the branches. |
| Beach | 0.55× | 0.60× | Sunset coral warms to gold near the horizon. | A shallow rolling swell carries highlights across the surface. |
| Lounge | 0.35× | 0.45× | Plum shadows and a copper edge. Rounded folds spread light into local haze. | A soft echo lingers as the next fold arrives. |
| Club | 1.15× | 1.20× | Cyan and magenta pick out opposite sides of a rising fan. Leave black gaps between beams. | Drops open the fan wide. Pinpoints rush past the camera. |
| Warehouse | 0.85× | 1.10× | Dark steel plates, hard corners and narrow red slits. The kick draws planes together. | Cut the wake short so a second kick has its own edge. |

### Visual cues for the first twelve worlds

Read each row left to right while holding the same world, music, palette, spread and camera gesture. These are art targets for a shared scene pass. The world supplies the structure and the mood reshapes and lights it.

| World | Jungle | Beach | Lounge | Club | Warehouse |
| --- | --- | --- | --- | --- | --- |
| Tunnel | Ribs split around a jade opening | Swell along golden ribs | Copper rings trail through haze | Fans flare through the bore | Slotted steel ribs close on the kick |
| Fractal | Branches across the crystal folds | Peach facets reflect a low sun | Soft plum facets echo | Neon planes scatter through facets | Cut faces and red seams |
| Lattice | Vines at the joints | Gilded nodes drift in waves | Warm pools around the nodes | Beams between bright nodes | Gridded bars and slit light |
| Vortex | Forks follow the spiral | Sunset bands spiral out | Long curved copper wake | Fan cuts across opening arms | Tight segmented rotor |
| Jelly | Lime veins around the bell | Warm translucent bell | Soft dome and trailing tendrils | Fan rises behind a swelling bell | Ribbed dome with red cuts |
| Coral | Jade pores pulse in sequence | Gold crests across the reef | Plum haze fills the cavities | Bright shafts across the reef | Compressed cells, dark gaps |
| Nebula | Veins along a rippling curtain | Rose clouds roll toward the horizon | Long overlapping silk folds | Neon fan opens under sheets | Steel pleats with red edges |
| Mycelia | Spore tips light branching stems | Sunlit tips sway in waves | Copper echoes behind nodes | Cyan filaments cross magenta rays | Narrow joints snap together |
| Laser | Forked rays sweep the canopy | Gold shafts skim a coral horizon | Diffuse copper sheets | Two depths of rising beams | Short hard beams through slits |
| Circuit | Creeping light on the traces | Amber traces roll across panels | Copper rails leave a wake | Fan rises between neon rails | Rigid rails and red junctions |
| Flux | Branches weave around the wave | Sunset ripples follow the waveform | Twin ribbons linger | Peaks split the beam fan | Tight waveform against plates |
| Eclipse | Jade corona with lime forks | Golden rim over coral haze | Soft plum limb and copper arcs | Rays spread past the orbital rings | Red cuts across a steel halo |

### Lighting the eleven new worlds

Keep the palette visible in the moving subjects. P chooses a family of colors and C determines how many share a shot. Separate the paint on a bridge tower from the lamps in its road, and the steel case of a swinging weight from the glass in its center. Rainbow distributes colors across the surfaces at once. Keep shadows dark between them.

The five moods change the speed and character of the light. Compare the same camera and gesture in each. In Freefall, look for spores and green in Jungle, a warm visor in Beach, softer haze in Lounge, faster gate crossings in Club and sharp warning lights in Warehouse. In Ferrotide, compare the wave against the stars. The sky stays in the distance as the surface bends and catches light.

The [world guide](docs/v2.5.0-brief.md) covers the passages, the mirrored floor and the new physical subjects. Test all 115 world and mood pairs with a fixed palette before changing the spread.

### Energy range

Start at **1.00×**. The nine stops are **0.40 · 0.55 · 0.70 · 0.85 · 1.00 · 1.20 · 1.45 · 1.80 · 2.20×**. Ease each change over half a beat, or 250 ms without tempo. Even between stops, movement should respond to the wheel. Keep music level, tempo, strobe state, world and mood independent of energy.

| Mood | Restrained · 0.40× | Neutral · 1.00× | Peak · 2.20× |
| --- | --- | --- | --- |
| Jungle | Sparse drift and small pulses | A wave runs along the branches | Faster travel, full pulses and showers of spores |
| Beach | Gentle swell | Gold ripples cross coral shadows | Bright rolling crests |
| Lounge | Slow glide, faint edge echo | Curved wakes overlap gently | Broad folds and more active motes, still soft |
| Club | Thin separated beams | Kick opens the fan | Fast travel, wide drops and bright tips with dark gaps |
| Warehouse | Short stroke, clean gaps | Tight contraction on each hit | Stronger contractions and fast sparks, still a short decay |

## Musical motion

Read the eight existing FFT bands from low to high. The bin ranges below use the native 1,024-sample analyzer. Blood smooths the continuous levels and detects fresh attacks separately. Metal uses the levels to move different parts of the same world.

| Band | FFT bins | Sustained response | What to watch from the couch |
| --- | --- | --- | --- |
| 0 | 1 | Pressure | Slow changes in apparent depth |
| 1 | 2–3 | Body | The main outline opens with bass |
| 2 | 4–7 | Deformation | Surfaces flex across the view |
| 3 | 8–15 | Flow | Curves and streams turn through the scene |
| 4 | 16–31 | Material | Pigment deepens locally within the chosen palette |
| 5 | 32–63 | Edge light | Secondary outlines emerge along the rims |
| 6 | 64–127 | Sparks | Small groups of particles light up |
| 7 | 128–510 | Shimmer | Thin filaments pick up moving highlights |

The kick gives the silhouette a short push. A snare catches nearby edges and a hat briefly lights individual tips. A held note should settle without firing more hits. These are spectral cues, so two instruments with overlapping frequencies can drive the same response.

### From a snare build to a breakdown

Repeated sharp attacks in the middle bands can build tension even after the kick disappears. Blood tracks their spacing separately from the short snare accent. Both worlds in a morph share the same tension, camera travel and recent hits. In Metal, older hits light the far end of each path. As the roll speeds up, the distance between flashes shrinks and the geometry draws in.

| World | During a roll | When the drums fall away |
| --- | --- | --- |
| Tunnel | Spokes race from the vanishing point to the edges | The ribs breathe and turn again |
| Fractal | Crystal folds contract and alternating facets light from below | The bore widens and the folds turn with the melody |
| Lattice | The grid straightens and light moves down the rungs | The joints shrink and sway returns |
| Vortex | Paired arms wind inward | The helix loosens as its pitch follows the mids |
| Jelly | Luminous knots climb from the trailing ends to the bell | The tentacles drift apart |
| Coral | The pods swell and light travels across the pores | The reef opens back into softer ripples |
| Nebula | Tighter pleats catch a descending wash | The sheets spread into long waves |
| Mycelia | The vines draw together and relay light between nodes | Small spores remain on the swaying stems |
| Laser | Sweeps travel from the distant trusses to the near wings | The sweep thins and the center stays open |
| Circuit | Paired rails converge and carry light toward the viewer | The rails separate and bank with the melody |
| Flux | Twin ribbons fold together as light travels out from their midpoint | The two waveforms separate |
| Eclipse | Orbits tighten and opposing highlights move around the core | Wide arcs reappear around the dark disk |

During a breakdown, keep the remaining melody and hats visible. The tension fades when the attacks stop. A deliberate release takes priority over the roll so the full expansion, particle streaks and bloom have room. A roll alone never fires a drop or enables strobe. The synth keeps its own timed rise at 128 BPM.

When live onsets agree, the camera leans into the next beat. If they drift apart, that motion eases away while the spectral responses continue. The gesture clock uses the tempo at press time for a four-beat charge and falls back to two seconds if the tempo is unknown.

### Repeatable listening checks

Run `cd bloodrave && blood test --engine native -k music`. The fixtures start at the analyzer boundary. Each band takes a turn at the same level, followed by silence. The layered test removes the low end, keeps a moving midrange and high ticks, then brings back the kick. In the visual comparison keep camera, mood, palette and energy matched. Watch once hands off, then repeat with a charged release.

For the clock check, feed pulses at 60 Hz with a delayed first onset and a fractional frame period. Start scoring 16 beats after the first onset. Over the following 32 beats, check every frame against the ideal input timestamp. Wrap phase differences into half a beat in either direction before converting to milliseconds. Require tempo within 2 BPM and at least 95% of samples within 50 ms at 100, 120, 128 and 140 BPM. Also remove beats, add weaker offbeats, change tempo and leave a long break. Prediction may soften the camera motion but must never create a hit or postpone a gesture.

## Reference beats

With effects cleared and the camera centered, repeat a phrase of isolated bass, sustained midrange, a high tick and a drop. Leave a rest to inspect the decay. Use neutral energy first, then both extremes.

| World | Bass | Midrange | Highs | Drop and release |
| --- | --- | --- | --- | --- |
| Tunnel | A ring changes diameter | The ribs twist around the bore | A fine inner edge lights | Perspective opens and the next ring comes through |
| Jelly | The bell breathes | Tentacles curl independently of the bell | A fine fringe sparkles | The bell expands and the tendrils reappear behind it |
| Laser | The fan widens | Streams turn across the stage | Hats catch individual tips | Beams gather before a forward rush |
| Eclipse | The corona swells around a dark core | An orbit bends or tilts | Hairline rays pick out the limb | The rings open, then separate cleanly from the core |

### Four voices at a glance

Aim for a recognizable silhouette on the very first frame, including at 2.20× during a snare roll. A bends the world into two lit folds that draw together around a narrow waist. The folds follow the lens, camera roll and surface depth. The waist tightens through a hold and opens into the drop on release. B leaves a warm traveling crest and a dark trough along the form. X draws short, translucent trails off the lit contours. Look for a slight change of hue along each tapered edge. Y replaces pigment with a moving reflection while preserving the selected palette and any morph in progress.

| World | A compression | B pulse path | X trails and light | Y reflection |
|---|---|---|---|---|
| Tunnel | Ribs pinch inward | Ribs through depth | Moving reflections graze the ribs and leave dark gaps | Across the bore |
| Jelly | Bell folds vertically | Bell and tendrils | Backlight fills the bell and runs down the tendrils | Curved glass |
| Laser | Sides close in | Beam fan | Short shafts catch drifting specks at beam crossings | Two mirrored wings |

The same four gestures follow the contours, axes and particle directions of all 23 worlds. Keep the extra surface lighting outside the distance-field loop. The 16,384 sound-reactive particles keep their usual speed and direction when X is pressed.

Sample the local color and contour from the previous HDR image when a trail begins. In Fractal, peel along a facet. Follow the nearest beam in Lattice and the grooves in Circuit. Curl around Vortex, rise through Coral, slide along Nebula’s folds and branch off Mycelia’s vines. Follow the current through Flux and skim the rim in Eclipse. During a morph, select new trails in proportion to the two worlds. Existing trails keep their original color and path.

X has 1,024 slots in the same buffer. A tap draws a short stroke immediately, a hold adds new ones and a second tap can fill only vacant slots. The oldest trails taper out as newer ones arrive. In Jelly, Tunnel and Laser, the same envelope controls a local light and its shadows. Keep the light moving on scene time through retaps. Blend its strength with the world transition. Leave global exposure and the feedback coefficient alone. On release, let the charge, pulse, scatter and color envelopes recover independently. Overlap Y and A to arm a temporary Color Burst. In manual play, a deliberate palette command changes the chosen palette. Auto defers the next palette choice to an eligible new phrase. An automatic drop preserves the selected palette.

Keep the screen clear between gestures. The optional four-button diamond sits inside the upper right safe area and fades after release. Use the last input device for labels. Settings, practice, controls and the diamond are AppKit views above the stage. Short vibration comes from the active controller's own haptic engine where available. Neither feedback switch changes the image sent to the recorder.

Hold RT during a repeat. Bloom and particle motion should swell while the high lines remain legible. Release it, scatter particles with X, then fire A. Each gesture needs a distinct silhouette or motion. Full LT or latched blackout must leave the stage black even during an invert or drop. Leave strobe off unless the operator explicitly selects it.

## Space and direction

An unhurried tap keeps its original strength. A release near a reliable beat pulls the vanishing point forward and sends particles through depth. Halfway between beats, carry a seam of light sideways. In the gaps, keep the ordinary drop. The accent changes direction on the release frame and follows clock confidence. It never moves the release in time.

Let the edges darken gently as a hold reaches full charge. Keep the bright center, the changing Tunnel ribs and the separated Laser beams readable through the rise. Use the attack to reverse the particle flow. Leave the smaller echo and the recovery tail room to settle. Rapid manual taps have less expansion and shorter trails. A beat of space restores the cost of one tap, including time spent charging.

LT can open a deeper view, RT stretches the streaks, and a deliberate palette change sweeps pigment outward. All three share one attack. Preserve the ordinary groove, strobe preference and final blackout. Compare held, hit and tail intervals separately with [matched inputs](docs/performance-tests.md).

### What moves on A

The two lit folds respond at contact in every world. A tap releases a short stroke. Hold through four beats to increase travel and separate the front of the movement from its tail. Without a reliable pulse the hold takes two seconds. During a world change, both subjects share the same release time. Only their proportions change.

| World | Gather | First movement | Follow-through |
| --- | --- | --- | --- |
| Tunnel | Narrow the near ribs around the bore | Open a sightline through successive ribs | The distant collar flexes again |
| Fractal | Fold the outer facets toward their seam | Hinge them apart to expose smaller copies | The inner facets counter-rotate |
| Lattice | Pull the swaying joints taut | Buckle the near grid and carry the bend down the rows | The last rows bow back |
| Vortex | Tighten the winding near the eye | Unwind the innermost ribbon | The outer ridges curl back without rolling the view |
| Jelly | Cup the bell and gather the tendrils | Propel the widening bell toward the viewer | The tips catch up in a soft whip |
| Coral | Close the pores low on the reef | Open cavities from the base to the crown | The upper lips stay open a little longer |
| Nebula | Compress the layers into pleats | Billow the front sheet across the second | The rear fold lifts and drifts down |
| Mycelia | Bow the branches toward one another | Straighten each fork from the joint out | The free ends flick and relax |
| Laser | Gather the side banks into bundles | Pivot them apart to open the rear stage | The rear bank makes a shorter sweep |
| Circuit | Pull traces and rails toward junctions | Flip the contacts in depth and route light around the corners | The return takes the opposite leg |
| Flux | Flatten the two ribbons | Send opposing crests across each other | A smaller wave returns along the twin |
| Eclipse | Bring the rear arc into line with the nearer orbit | Tilt the front arcs apart and expose two crescents | The rear arc slips behind the dark core |
| Neon Corridor | Draw the doorframes together | Throw open the nearest gate | Successive thresholds open down the hall |
| Neon Grid | Tension the diagonal wires | Separate the two layers | A second layer springs back |
| Neon Orbital Cave | Narrow the stone apertures | Open the first hoop | The ripple catches the other reflections |
| Neon Tunnel | Line up the teeth | Twist the nearest sector open | Rear shutters catch up |
| Disco Ball | Draw spots around the equator | Fan reflections toward the poles | Light sweeps across the floor |
| Suspension | Pull the towers inward | Open the near span | Light runs over the steel and wet road |
| Ferrotide | Pull up the metallic surface | Send a ridge across the liquid | Reflections follow the crest |
| Pendulum | Bring the weights into time | Kick the leading drums apart | The swing travels through the diamond frames and reflects in both lower panes |
| Stepwell | Close the inner flights | Widen the shaft | A line of light runs down the stairs |
| Groove | Lift the stylus | Settle the cartridge into the groove | A ripple crosses the vinyl |
| Freefall | Tuck the limbs | Straighten into a dive | The boots and gloves follow the torso into drift |

Blood supplies charge, direction, pressure and age. The shader computes a leading displacement and a trailing displacement once per ray. The leading part responds immediately and fades by 450 ms. The tail rises from 45 to 265 ms, follows the existing smaller echo and reaches rest by 1.2 s. A new release replaces the old stroke. A beat arriving just after release can merge the echo with the main hit. See the [timing check](bloodrave/native/VALIDATION.md#world-specific-drops).

Keep the bloom and open a sightline through the center spray. In Eclipse, protect the dark core even as the front arcs pass. Check the moving silhouette against the fixed camera and listen for space between hits. Long Lounge trails can linger after the movement ends.

## Stage and operator panel

- Use the whole drawable, preserving aspect through zoom, screen changes and fullscreen. Keep the center clear of interface graphics. Hide all controls before the first frame. No scores, objectives, meters or recording badges on the stage.
- **H** reveals one dark native panel inset from the lower edge. Keep the stage visible above it. Give the current mood and smoothed energy a stable place even while recording or saving. Use two decimal places and fixed-width digits so **0.55×** and **1.45×** are unambiguous.
- Group source and signal, Auto/manual and world, then recording state with elapsed time and **Record** or **Stop**. Keep world and FX controls below. Use text for active states as well as color. Keep **H** and **R** discoverable. Check narrow windows for clipping and keep keyboard focus on the stage.
- The recorder takes a clean SDR composite. Toggling H must have no effect on its pixels. Use available display headroom for small bright peaks. Keep near-black steps distinct and preserve color through the highlight roll-off.
- The one-time invitation yields to normal play. Teach a single action in the lower third with a large key, plain verb and filled hold indicator. Keep the lesson visible when LT dims the stage. Latched blackout hides guidance. Restore the previous source and panel on exit.
- Preserve the current step across a focus change or disconnect. Cancel unfinished gestures and demos so a stale release cannot advance the lesson. Keep a connected LT in direct control of visibility during navigation, focus changes and exit. A reconnected pad starts neutral.
- Reserve one row for the last gesture and keep the next verb visible underneath. Let the completed action or a concrete retry hint linger for about 1.2 seconds. Show held controls independently. Label a demonstration as a demo and a free release as free.
- Assistance starts off. Beat dots, action labels, connected bars and release diamonds move toward one fixed timing line. Conductor aligns a second trigger lane under the hold. Clear dependent cues after an ignored press. Give new actions at least two beats of notice. Leave quiet gaps and keep the guide independent of performance state and capture.
- In Guided and Conductor, compare A taps at release, B/X/Y taps at press and holds at both ends with their scheduled targets. Anchor an outlined marker at the observed time through the rest, left for early and right for late. A late start keeps its original diamond. Give a missing gesture priority over a timing message. Ignored suggestions and improvisation during rests stay unjudged.

### Favorite looks

The four slots hold destinations. During a morph, capture the latest requested world and palette, the selected mood, the exact energy target including wheel adjustments, color spread, mirror, kaleidoscope, tile, warp and edges. Freeze these values on entry to the preview. Show the stored look and proposed replacement side by side with short names, palette swatches and explicit geometry values. This comparison uses AppKit only. The scene and its history stay live behind it.

Hold View and Menu together for 450 ms from the second press. Consume both taps, wait for both releases and require a new direction. Settings and the operator panel offer the same destination. In Favorites the D-pad navigates and confirms so the player can keep holding any of the four face buttons. Use separate press edges for preview, confirmation and recall. Give removal its own labelled confirmation. Keep damaged or unknown records untouched and label them unreadable until the owner explicitly replaces them. Each slot uses a separate versioned preference.

Recall uses the normal manual world handoff and the existing palette, mood and energy transitions. Preserve the camera, live charge, pressure, blackout, strobe, audio, recording, guidance and quality state. View or 0 returns the current shot to Auto over one beat. Opening the shelf, saving, removing and cancelling leave Auto alone.

### Adaptive detail

Keep the whole blend and full display and recording targets. Change only the internal scene dimensions. At a 1536-pixel cap the 12 reductions end at 768 pixels. Preserve the previous feedback texture at its own size and sample it in normalized coordinates until the next history image is ready. Resize or suspension invalidates stale timing samples. A short blend can cut detail quickly, while a steady shot tolerates isolated long commands and useful overlap. Recover in individual steps after sustained headroom. Never change musical time, the camera, controls or world selection to hit a frame budget.

## Visual sign-off

These are checks to perform. Record evidence and hardware separately in the validation log.

1. Sweep the matrix above, then all eight palettes and four spreads. Repeat Tunnel, Jelly, Laser and Eclipse with stacked mirror, kaleido, tile, warp and edge effects. Look for flat white fills, vanished detail and seams.
2. From each mood, visit each of the other four. Start blending immediately and finish in four beats or two seconds without tempo. Reverse midway and retarget a third mood. Check geometry, light, trails and motion for jumps while Auto, capture, manual FX and held gestures continue. Use continuous camera phase and interpolate all five weights in the same scene pass.
3. In each mood, step four times in both directions from neutral. Try rapid reversals, holds, bounds, simultaneous reset, wheel between stops, View and Menu shortcuts and reconnect. Check the panel reading against the travel speed and visible beat response. Verify idle Live Only fades to black and synth fallback revives the image.
4. On the actual display, compare black and highlight ramps on SDR and EDR, then move fullscreen between displays. Inspect a 60 s recording with panel toggles and mood changes for clean edges, no interface and audio sync within 100 ms.
5. Measure a five-minute 3840×2160 run with morphs and stacked FX. Target mean ≥59 fps and p95 frame interval ≤20 ms. Report scene resolution, output resolution and recording cost separately. Keep physical Xbox and TV observations distinct from simulated input and offscreen renders.
