<h1 align="center">Blood Rave</h1>

<p align="center"><strong>A live VJ instrument for macOS, built with Blood and Metal</strong></p>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#moods">Gallery</a> ·
  <a href="#xbox-controller">Xbox</a> ·
  <a href="#favorites">Favorites</a> ·
  <a href="#keyboard-and-mouse">Keyboard</a> ·
  <a href="#recording">Recording</a> ·
  <a href="#troubleshooting">Troubleshooting</a>
</p>

![Eclipse in Warehouse, a glowing red octagonal rim surrounded by particles in deep black space](docs/screenshots/eclipse.jpg)

<p align="center"><strong>23 worlds &nbsp; · &nbsp; 5 moods &nbsp; · &nbsp; 9 energy levels &nbsp; · &nbsp; 8 palettes</strong></p>

Play music on your Mac and watch **Auto-VJ** move through sound-reactive 3D worlds. Take over with an Xbox controller or keyboard to steer the camera, layer effects and time a blackout to the drop. Press <kbd>0</kbd> to hand the set back to Auto-VJ.

**Playing from the couch?** See the [D-pad map](#xbox-controller) for quick changes during a set. In [v2.7](docs/v2.7.0-brief.md), hold View + Menu to recall a [favorite](#favorites). Adaptive quality adjusts scene detail during demanding transitions.

## Quick start

You’ll need **macOS 15+ on Apple Silicon**, Xcode Command Line Tools with Clang 16+ and [Blood v0.0.22](https://blood-lang.org).

From the repository root, build and launch the app.

```sh
cd bloodrave
blood check && blood test && blood lint && blood build -o ./bloodrave
./bloodrave
```

1. **Play a track.** Allow your terminal to capture system audio if macOS prompts you. Press <kbd>H</kbd> to see the active [audio source](#audio).
2. **Choose a display.** Move the window to your screen or TV and press <kbd>F</kbd> for fullscreen. Blood Rave uses HDR via EDR where available and falls back to SDR.
3. **Try the controls.** Press <kbd>9</kbd> for Laser, then <kbd>Shift</kbd> + <kbd>4</kbd> for Club. Tap <kbd>Space</kbd> for a drop, or hold for up to four beats and release on the kick for a stronger hit.

**Try Freefall.** Press <kbd>H</kbd> and select **Freefall** in the second row of worlds, then press <kbd>H</kbd> again. Hold <kbd>Space</kbd> for four beats and release to dive. Press <kbd>S</kbd> for arcs at the gloves and boots. On Xbox, use **A** for the dive and **X** for the arcs.

The app starts windowed in Jungle at 1.00× energy with Auto-VJ on and the panel hidden. The display stays awake during playback. The fullscreen cursor hides after two seconds of inactivity.

An optional invitation appears once. Start playing to dismiss it, or wait eight seconds. Press **G** or hold **Menu**, release it and select **Learn the gestures** with **A** to learn or replay at any time.

<details>
<summary>Building after a Metal shader edit</summary>

From inside `bloodrave/`, regenerate the embedded shader before rebuilding.

```sh
(cd native && xxd -i vj_shaders.metal > vj_shaders_inc.h)
blood build -o ./bloodrave
```

</details>

## Moods

A **world** sets the geometry. A **mood** changes how it moves and catches the light. Mix any world with any mood, or try one of these pairings.

<table>
  <tr>
    <td width="50%">
      <a href="docs/screenshots/jelly.jpg"><img src="docs/screenshots/jelly.jpg" alt="A translucent green jellyfish trails glowing filaments through a field of jade and amber orbs"></a><br>
      <strong>Jungle · Jelly</strong><br>
      <kbd>5</kbd> then <kbd>Shift</kbd> + <kbd>1</kbd>
    </td>
    <td width="50%">
      <a href="docs/screenshots/nebula.jpg"><img src="docs/screenshots/nebula.jpg" alt="Soft copper and violet ribbons swirl into the dark center of Nebula"></a><br>
      <strong>Lounge · Nebula</strong><br>
      <kbd>7</kbd> then <kbd>Shift</kbd> + <kbd>3</kbd>
    </td>
  </tr>
  <tr>
    <td>
      <a href="docs/screenshots/laser.jpg"><img src="docs/screenshots/laser.jpg" alt="Cyan beams fan up through magenta arches and sparks in Laser"></a><br>
      <strong>Club · Laser</strong><br>
      <kbd>9</kbd> then <kbd>Shift</kbd> + <kbd>4</kbd>
    </td>
    <td>
      <a href="docs/screenshots/circuit.jpg"><img src="docs/screenshots/circuit.jpg" alt="Red light traces a corridor of black geometric panels in Circuit"></a><br>
      <strong>Warehouse · Circuit</strong><br>
      <kbd>-</kbd> then <kbd>Shift</kbd> + <kbd>5</kbd>
    </td>
  </tr>
</table>

*Earlier build screenshots captured offscreen from the Metal renderer with simulated audio. The opening image shows Eclipse in Warehouse.*

Beach takes the second slot in v2.5. If you used the v2.4 shortcuts for Lounge, Club or Warehouse, move up one number.

On the D-pad, **up** advances through these moods in order. **Down** goes back. Both directions wrap.

| Mood | Keyboard | Look | Camera | Beat response |
|---|---|---|---|---|
| **Jungle** (default) | `Shift+1` | Lush emerald foliage and lime-green pulses | 0.65× | 0.75× |
| **Beach** | `Shift+2` | Coral sunset, warm gold reflections and a gentle swell | 0.55× | 0.60× |
| **Lounge** | `Shift+3` | Plum and copper, soft haze, long trails | 0.35× | 0.45× |
| **Club** | `Shift+4` | Cyan and magenta, rising laser fans, wide drops | 1.15× | 1.20× |
| **Warehouse** | `Shift+5` | Black steel, blood-red slits, tight kick-driven geometry | 0.85× | 1.10× |

A mood change blends over four beats (2 s without a tempo). Choosing another mood mid-blend continues from the current look. It keeps your world, palette, FX, recording and Auto/manual state.

### Hand the set back to Auto

**Select a world to take over.** Tap View or press `0` to ease back into Auto over one beat. Keep holding A through a change and release when you want the hit. The camera picks up from the current shot. Your mood, energy, spread, palette and effects carry across.

With a reliable pulse, Auto considers one change every 16 accepted beats. A world normally gets at least 32 beats, or 48 on a soft passage. Auto learns the spacing of repeated kicks so a regular rest in a syncopated groove can pass without a drop. It keeps a breakdown or rising snare roll in the current world. Listen for the kick returning under the melody and watch the same world answer it. If the roll fades away, the camera relaxes. Without a reliable clock, Auto needs at least 12 seconds of sound and an established pulse before it can make a change on another real kick. A passage without kicks holds its shot. A brief mute of up to two beats can still lead into a return.

Use **View + ↑ / ↓** or **P** to choose a palette while Auto plays. A change protects it for at least 16 accepted beats. The next eligible phrase can introduce a new palette. A drop leaves the colors alone.

Auto-VJ chooses from the current mood’s favorites three times out of four on average. The remaining choices explore the set, including Freefall. Auto avoids switching straight back to the world it just left.

| Mood | Favored worlds |
|---|---|
| Jungle | Coral, Mycelia, Jelly, Flux, Neon Orbital Cave, Disco Ball, Stepwell, Ferrotide |
| Beach | Coral, Flux, Eclipse, Jelly, Neon Orbital Cave, Neon Grid, Suspension, Groove |
| Lounge | Nebula, Vortex, Jelly, Eclipse, Disco Ball, Neon Orbital Cave, Pendulum, Stepwell |
| Club | Laser, Tunnel, Fractal, Vortex, Neon Grid, Disco Ball, Suspension, Groove |
| Warehouse | Circuit, Lattice, Eclipse, Tunnel, Neon Corridor, Neon Tunnel, Ferrotide, Pendulum, Suspension |

## Energy

**LB and RB set the pace for the whole set.** Use LT and RT for a temporary change under your fingers.

The nine stops are **0.40 · 0.55 · 0.70 · 0.85 · 1.00 · 1.20 · 1.45 · 1.80 · 2.20×**.

- `LB` steps down and `RB` steps up, one stop per tap. Holding does not repeat.
- Press `LB` and `RB` together to return to 1.00×.
- Mouse scroll adjusts energy continuously. The next bumper tap moves to the next stop in that direction.
- A step eases over half a beat (250 ms without a tempo).
- Energy changes camera travel, beat accents and particle activity. It keeps your mood, world and tempo.
- It stays put across moods, worlds, Auto-VJ and pad reconnects.
- The panel (`H`) shows the current mood and multiplier.

**Hard to see a change?** Select Suspension, release both triggers and watch the passing towers. From 1.00×, tap LB four times, then RB eight times. Compare the two extremes and press both bumpers to reset. Watch the multiplier in H to check each tap. The renderer applies energy to the whole travel speed after limiting the musical input, so loud passages keep distinct steps.

## Playing a drop

Tap **A**, **Space** or the stage. With a steady pulse, releasing on a beat pushes the camera forward. Try halfway between beats for a sideways sweep. When the tempo is unclear, the drop follows your release freely. Every hit starts immediately.

Try the same four-beat hold in different worlds. In **Lattice** (`3`) the bend travels down the grid. In **Coral** (`6`) the pores open from bottom to top. In **Flux** (`=`) two crests cross and roll back. Change worlds mid-hold to see both shapes move on one release. The [motion guide](DESIGN.md#what-moves-on-a) covers all 23 worlds.

Try eight quick taps, then give the next hit some room. One tap per beat stays strong. Rapid taps gradually get smaller, and four beats of space bring the full impact back. You can spend that time holding a charge. With no tempo, a full charge takes two seconds.

| Gesture | Try it |
|---|---|
| Reveal | Hold A, squeeze LT past halfway, then ease LT open as you release A. Full LT keeps the stage black. |
| Overdrive | Hold RT through the release to stretch the particles into trails. |
| Color Burst | Overlap A and Y, then release A to send color outward. On the keyboard hold Space and tap A. |

Stack all three for one impact. Y is temporary. To select a new palette, use View + up/down or press P during the hold. That choice survives cancellation and supplies the burst color.

### Practice and Performance Assist

Press **G**, choose **Learn** in the H panel, or hold **Menu**, release it and tap **A**. The lessons run over the live scene. Use D-pad left/right or the arrow keys to repeat or skip, and Menu, G or Esc to leave. You can also click the navigation labels. With no music, press D-pad up or M when the synth is offered. For keyboard practice, press Return to watch the LT and RT demos.

Read the large instruction to see what to do next. The line above it names what you just did or suggests one thing to try again. For example, if you release A and RT together, you’ll see “Keep RT held through release.” A small label shows the controls you’re holding.

If the window loses focus or the controller disconnects, you keep your place. The current hold or demo is cancelled. Skipping or repeating a lesson also clears held voices until a fresh press. Start again with a fresh press, or continue on the keyboard. LT keeps dimming the stage through lesson changes and focus loss while the pad stays connected. After reconnecting, release held controls before using them again.

At the end, press A or Return to continue with Guided, or right to play freely. Outside practice, **J**, **Performance Assist** in settings or the H panel cycles through four modes. Each launch starts with **Off**.

| Mode | What to watch |
|---|---|
| Off | Just the stage |
| Pulse | Follow the beat dots toward the fixed line. |
| Guided | Follow one suggestion at a time. Kicks favor A, snares favor B, high percussion favors X and sustained mids favor Y. |
| Conductor | Follow short phrases with trigger pressure, holds, steering or zoom. Leave space between phrases. |

In Guided and Conductor, **Your input** marks where you played. Left of the line means early, right means late. For a tap, release A on the line or press B, X or Y on the line. Start a hold on the line and release at the diamond. A charges for four beats. Other holds last two.

The dot shows trigger pressure and the notch marks the target. Aim for 75% RT or 60% LT. Release A first, then RT. With X or Y, release RT together with the button. Ease LT open as you let go. Follow stick arrows and return to center at the diamond. Keyboard prompts skip analog gestures.

You can turn on Guided with **J** and play the first cue on **A**, or start with the controller and play on **Space**. The target stays in place. If you take over a Conductor hold on the keyboard, follow the diamond and leave out RT.

Suggestions follow the current pulse. Ignore them freely or switch modes during a hold. They fade when timing becomes uncertain. Lessons, prompts and the operator panel stay out of recordings.

## Xbox controller

Connect over Bluetooth or USB-C before or after launch. In live play, the D-pad changes the scene. Hold **View** (overlapping rectangles) first for color or **Menu** (three lines) first for effects. Tap a direction while holding the modifier. Release the modifier last.

| Hold | ← | → | ↑ | ↓ |
|---|---|---|---|---|
| Neither | Previous world | Next world | Next mood | Previous mood |
| View | Previous color spread | Next color spread | Next palette | Previous palette |
| Menu | Mirror | Kaleidoscope | Tile | Warp |

**Press ← or → alone to take manual control.** Tap View alone to resume Auto-VJ. Tap Menu alone to clear effects while keeping the world, mood, palette, spread and energy.

**Try View + LB / RB** for previous / next spread without reaching for the D-pad. Hold View first. This shortcut leaves energy alone. A bumper used for spread stays out of the energy reset until you release it. A label in the upper left shows the new setting for about a second. Hide it with the button diamond in Settings.

Hold View or Menu for 450 ms to see controls or settings. With A, B, X or Y held, a long hold stays available for shortcuts and releasing it leaves the set alone. Use a short tap for Auto or Clear FX.

**Color spread** sets how many hues share the scene. Cycle through one, two, three and Rainbow. **Palette** chooses the color family. Each Menu direction cycles its own effect back to off. Effects can stack. See [performance keys](#performance-keys) for the modes.

**Try a transition.** Pick a world with →. Hold X to leave trails, tap → again and release X in the new world. Hold View and tap → to cycle the spread, then release View. Hold Menu and tap ↑ for tiles. Tap Menu alone to clear them before the next drop.

The face buttons respond on contact, sustain while held and ease away on release.

| Button | Action | Keyboard |
|---|---|---|
| A | Pull two folds of light together, then drop on release. Hold for up to four beats. | Space or stage click |
| B | Send a warm pulse along the surfaces. | D |
| X | Tap to shed pearly trails. Hold to keep them flowing. Jelly, Tunnel and Laser also light up locally. | S |
| Y | Sweep a reflective color across the scene. Release to return to the selected palette. | A |

| Control | Action |
|---|---|
| Left stick | Steer. Both sticks have a 15% radial dead zone with finer movement near center. |
| Right stick left/right | Roll up to 180°/s |
| Right stick up/down | Zoom between 0.65× and 1.80× |
| LT | Contract, slow and dim the scene all the way to black |
| RT | Expand, speed up, increase bloom and push particles |
| LB / RB | Energy down / up. Both reset to 1.00×. |
| L3 on release / R3 | Recenter / toggle neon edges |
| Tap View / tap Menu | Resume Auto over one beat / clear stacked FX |
| Hold View / hold Menu | Show controls / open settings |
| Hold View + Menu together for 450 ms | Open [Favorites](#favorites), even while holding a face button |
| Share / Guide, where available | Invert once / instant drop |

Try holding both triggers partway, then opening LT first to expand or RT first to contract. Full LT always blacks out the stage. A quick LT release gives a rebound. After L3, return each deflected stick to center before steering or zooming again.

Press the center button first for a shortcut. Even if the card opens after **450 ms**, keep holding that button and press the D-pad. The shortcut closes the card and cancels the tap. To use settings instead, release Menu first, choose with up/down and select with A. Tap Menu to close.

**Settings** also opens with **O**. Use arrows and Return, then Esc to leave. It offers practice, Assist, a fading button diamond, short vibration on compatible controllers and **Invert once** for pads without Share. Both feedback options start on and can be switched off independently for this session. The diamond follows your input device and stays out of recordings.

Try **X** (keyboard **S**) in Jelly. Watch the bell light from within and the glow travel down the tendrils. In Tunnel, reflections skim the ribs and leave the recesses dark. In Laser, short shafts of light catch the drifting particles. Tap again to add trails while the first ones drift away.

Use A if Guide is reserved by macOS. Record with R or the operator panel.

### Favorites

Keep four looks ready to recall. Hold **View + Menu** together for 450 ms, then release both before pressing a direction. You can keep A, B, X or Y held. Letting go of the shortcut early leaves Auto and your effects alone.

You can also hold **Menu** to open Settings, release it, press **↑** once and tap **A** on Favorites. On the keyboard use **O**, **↑**, **Return**, or click **Favorites** in the **H** panel.

| In Favorites | What to do |
|---|---|
| Choose a slot | Press **↑ / ↓** or click a row. |
| Save | On an empty slot, press **→** to preview, then press **→** again to save. |
| Recall | Press **→** on a saved look. The panel closes and Auto pauses. Tap **View** or press **0** to hand the shot back over one beat. |
| Replace | Press **←** on a saved look. Compare the two cards and press **→** to replace. An unreadable look also needs confirmation before overwrite. |
| Remove | Press **←** on a saved look, use **↑ / ↓** to switch to Remove, then press **→** to confirm. |
| Cancel | **←** backs out of a preview. Tap **Menu**, **O** or **Esc** to close. |

During blackout or with LT fully pressed, Favorites ignores navigation and confirmation.

**Return** also confirms. Each step takes a fresh press. Preview freezes the intended world, mood, palette, spread, energy and geometry (mirror, kaleidoscope, tile, warp and edges), even mid-transition. Auto can keep playing while you decide. A saved look never changes your held gestures, triggers, camera, blackout, strobe, audio or recording. To try a live reveal, charge **A**, open Favorites with both center buttons, recall a look and release **A** once in the new shot.

## Keyboard and mouse

The first twelve worlds have direct keys. For the full set use **H** and click a world, or step through the list with the arrow keys, brackets or D-pad left/right. Previous from Tunnel wraps to Freefall. Next from Freefall returns to Tunnel.

| Key | World | Key | World | Key | World |
|---|---|---|---|---|---|
| `1` | Tunnel | `5` | Jelly | `9` | Laser |
| `2` | Fractal | `6` | Coral | `-` | Circuit |
| `3` | Lattice | `7` | Nebula | `=` | Flux |
| `4` | Vortex | `8` | Mycelia | <kbd>&#92;</kbd> | Eclipse |

| Number | Additional worlds in panel order |
|---|---|
| 13–17 | Neon Corridor, Neon Grid, Neon Orbital Cave, Neon Tunnel, Disco Ball |
| 18–22 | Suspension, Ferrotide, Pendulum, Stepwell, Groove |
| 23 | Freefall |

**P** chooses the palette. **C** cycles through one, two or three related colors and Rainbow. Try Rainbow on the bridge in Suspension to see different lights at the same time. Changing mood preserves your choices.

### Performance keys

| Input | Action |
|---|---|
| `F` | Toggle fullscreen |
| `H` | Show / hide the operator panel |
| `G` / `J` | Open or leave practice / cycle Performance Assist |
| `O` | Open or close settings |
| `D` / `S` / `A` | Surface pulse / pearly trails / temporary color |
| `R` | Start / stop recording |
| `Shift+1` – `Shift+5` | Jungle / Beach / Lounge / Club / Warehouse |
| `1`–`9`, `-`, `=`, `\` | Jump to worlds 1–12 (manual) |
| `←` `→` or `[` `]` | Previous / next world (manual) |
| `0` | Resume Auto-VJ |
| `P` | Next palette (`Blood`, `Cyber`, `Ultra`, `Solar`, `Abyss`, `Biolume`, `Mycelia`, `Sakura`) |
| `C` | Color spread: 1-tone / 2-tone / 3-tone / rainbow |
| `X` | Mirror: off / horizontal / quad |
| `K` | Kaleidoscope: off / 4× / 6× / 8× |
| `T` | Tile grid: off / 2×2 / 3×3 |
| `W` or `E` | Warp: off / liquid / prism / spiral |
| `N` | Toggle neon edges |
| `V` | Strobe: off / strobe / invert (off until you choose it) |
| `Z` | Clear stacked FX |
| `M` | Audio mode: Auto / Live Only / Synth |
| `B` | Latch blackout on / off |
| `Space` or stage click | Tap for a drop or hold to charge and release on the beat |
| Mouse move / scroll | Steer / energy (0.40×–2.20×) |
| `Esc` or `Q` | Quit. Esc first closes an open lesson, control card or settings. |

The panel also has buttons for most of these.

## Steering priority

- An active left stick overrides the mouse.
- The mouse steers only while it is actually moving. A parked cursor or a scroll does not steer.
- Manual steering eases back to center within about 300 ms, while Auto-VJ's own camera motion continues.
- After using the stick, `L3` or unplugging the pad, move the mouse again to steer with it.
- After a reconnect, release any held button and return sticks and triggers to rest before they respond.

## Audio

Blood Rave tracks the live beat and maps eight frequency bands to movement, surface detail and light. Snare and clap rolls build tension automatically. Press `H` to see the tempo. A dash means the tracker is still listening for a steady beat.

At launch the app uses the first source that starts: **system audio tap**, then **default microphone input**, then the **128 BPM synth**. The panel shows which one is active.

`M` cycles the mode:

- **Auto**: live audio, switching to the synth after about 6.5 s of silence.
- **Live Only**: live audio only, so silence goes dark.
- **Synth**: always the built-in synth.

## Recording

1. Press `F` first if you want a fullscreen clip. The clip takes the window's pixel size at the moment recording starts.
2. Press `R` or the panel's Record button.
3. Press it again to stop, then wait for the result on the panel.

| Panel shows | Meaning |
|---|---|
| `REC mm:ss` | Recording. |
| `SAVING…` | Stopped; the file is still being finished. |
| `SAVED <filename>` | The file finished successfully within the time limit. |
| `SAVE FAILED` | Finishing failed or timed out. Do not rely on the file; check the terminal for `Recording finalize error`. |

`SAVED` and `SAVE FAILED` show for about 4.5 s. If the panel was hidden when saving finished, the result appears when you next press `H`. A successful start of the next recording clears the previous result.

You cannot start a new clip during `SAVING…`: pressing `R` does nothing on screen, so wait for the result and press it again. Quitting stops any recording and waits (up to about 12 s) for the file to finish. The terminal's `Clip saved` line also reports written and dropped frames.

Run the app from the `bloodrave/` directory. Clips are saved relative to the current directory as `recordings/bloodrave_YYYYMMDD_HHMMSS.mp4`. They are SDR, even on an HDR display, and never include the panel. Do not resize the window or switch fullscreen while recording.

## Performance settings

The Metal renderer combines raymarched and analytic scenes with 16,384 sound-reactive particles and a separate pool of up to 1,024 short trails for X. See the [visual design notes](DESIGN.md) for the lighting and movement of each mood.

| Variable | Effect |
|---|---|
| `BLOODRAVE_RM_MAX_W=<320..3840>` | Maximum internal render width (default 1536). Lower it if frames drop. |
| `BLOODRAVE_QUALITY=fixed` | Hold the internal resolution at the configured cap for comparison. By default the renderer adjusts detail under load and restores it gradually. Output and recording dimensions stay fixed. |
| `BLOODRAVE_QUALITY_LOG=1` | Print changes in detail to the terminal, outside the stage and recording. |
| `BLOODRAVE_PERF_LOG=1` | Print rolling frame-time summaries to the terminal. Diagnostic only. |

For the five-minute 4K60 benchmark commands, see [`bloodrave/native/VALIDATION.md`](bloodrave/native/VALIDATION.md).

## Troubleshooting

| Symptom | Try |
|---|---|
| Picture ignores your music | Press `H` and read the source. Under macOS **System Settings → Privacy & Security**, check the terminal app's audio recording and microphone permissions, then relaunch. Press `M` for Auto. |
| Screen is black | Release `LT`, press `B` to unlatch blackout, and check you are not in Live Only during silence. |
| Panel shows `SYNTH LOCKED` | Press `M` to return to Auto. |
| Pad does nothing | Look for `Gamepad connected` in the terminal. Re-pair or replug, then release everything once. |
| Share or Guide does nothing | Choose Invert once in settings or press A for a drop. |
| D-pad shortcuts close settings | Release Menu before using the D-pad to navigate the card. |
| Panel shows `SDR` on an HDR TV | Enable HDR for the display in macOS and on the TV. The terminal prints the detected headroom. |
| Low frame rate | Lower `BLOODRAVE_RM_MAX_W`, clear FX, and compare with recording stopped. |
| `R` seems ignored after stopping | The last clip is still saving. Wait for `SAVED` or `SAVE FAILED`, then press `R` again. |
| No clip appears or `SAVE FAILED` | Launch from `bloodrave/` and check free disk space and the terminal for recording errors. |

## Verification status

Build, tests and offscreen GPU renders were checked on an Apple M4. Ferrotide blending into Jelly can exceed the 60 Hz frame budget with stacked effects. Fine road detail in Suspension can still shimmer in motion. The physical Xbox pad, 98-inch HDR TV, a recorded clip's audio sync and M5 4K60 pacing are **not yet verified**. See the [validation log](bloodrave/native/VALIDATION.md).

## Releases

[Changelog](CHANGELOG.md) · [Roadmap](ROADMAP.md)

For binding changes, see the [v2.3 controller migration](CHANGELOG.md#controller-changes-for-v22-players) and [v2.5 mood shortcuts](CHANGELOG.md#mood-shortcuts-for-v24-players).

Blood Rave uses [Semantic Versioning](https://semver.org/) from 1.0.0 onward. The version in [package.blood](bloodrave/package.blood) is the application version. The Blood toolchain has its own version.

| Change | Bump | Example from 1.0.0 |
| --- | --- | --- |
| Incompatible changes to established controls, configuration or public interfaces | Major | 2.0.0 |
| Backward-compatible features | Minor | 1.1.0 |
| Backward-compatible fixes | Patch | 1.0.1 |

For each release, choose the highest applicable bump and reset lower components to zero. Update the package version and [changelog](CHANGELOG.md) in the release PR. Run the build and tests, then tag the merged commit on `main` as `vMAJOR.MINOR.PATCH`. Never reuse a published tag.

## License

[MIT](LICENSE)
