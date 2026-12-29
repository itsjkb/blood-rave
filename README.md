<h1 align="center">Blood Rave</h1>

<p align="center"><strong>A live VJ instrument for macOS, built with Blood and Metal</strong></p>

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#moods">Gallery</a> ·
  <a href="#xbox-controller">Xbox</a> ·
  <a href="#keyboard-and-mouse">Keyboard</a> ·
  <a href="#recording">Recording</a> ·
  <a href="#troubleshooting">Troubleshooting</a>
</p>

![Eclipse in Berghain Industrial, a glowing red octagonal rim surrounded by particles in deep black space](docs/screenshots/eclipse.jpg)

<p align="center"><strong>12 worlds &nbsp; · &nbsp; 4 moods &nbsp; · &nbsp; 9 energy levels &nbsp; · &nbsp; 8 palettes</strong></p>

Play music on your Mac and watch **Auto-VJ** move through sound-reactive 3D worlds. Take over with an Xbox controller or keyboard to steer the camera, layer effects and time a blackout to the drop. Press <kbd>0</kbd> to hand the set back to Auto-VJ.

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
3. **Try the controls.** Press <kbd>9</kbd> for Laser, then <kbd>Shift</kbd> + <kbd>3</kbd> for Vegas Club. Tap <kbd>Space</kbd> for a drop, or hold for up to four beats and release on the kick for a stronger hit.

The app starts windowed in Tulum Jungle at 1.00× energy with Auto-VJ on and the panel hidden. The display stays awake during playback. The fullscreen cursor hides after two seconds of inactivity.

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
      <strong>Tulum Jungle · Jelly</strong><br>
      <kbd>5</kbd> then <kbd>Shift</kbd> + <kbd>1</kbd>
    </td>
    <td width="50%">
      <a href="docs/screenshots/nebula.jpg"><img src="docs/screenshots/nebula.jpg" alt="Soft copper and violet ribbons swirl into the dark center of Nebula"></a><br>
      <strong>Velvet Lounge · Nebula</strong><br>
      <kbd>7</kbd> then <kbd>Shift</kbd> + <kbd>2</kbd>
    </td>
  </tr>
  <tr>
    <td>
      <a href="docs/screenshots/laser.jpg"><img src="docs/screenshots/laser.jpg" alt="Cyan beams fan up through magenta arches and sparks in Laser"></a><br>
      <strong>Vegas Club · Laser</strong><br>
      <kbd>9</kbd> then <kbd>Shift</kbd> + <kbd>3</kbd>
    </td>
    <td>
      <a href="docs/screenshots/circuit.jpg"><img src="docs/screenshots/circuit.jpg" alt="Red light traces a corridor of black geometric panels in Circuit"></a><br>
      <strong>Berghain Industrial · Circuit</strong><br>
      <kbd>-</kbd> then <kbd>Shift</kbd> + <kbd>4</kbd>
    </td>
  </tr>
</table>

*Screenshots captured offscreen from the Metal renderer with simulated audio. The opening image shows Eclipse in Berghain Industrial.*

| Mood | Keyboard | Pad (hold `X` first) | Look | Camera | Beat response |
|---|---|---|---|---|---|
| **Tulum Jungle** (default) | `Shift+1` | D-pad up | Jade and amber, branching organic pulses | 0.65× | 0.75× |
| **Velvet Lounge** | `Shift+2` | D-pad left | Plum and copper, soft haze, long trails | 0.35× | 0.45× |
| **Vegas Club** | `Shift+3` | D-pad right | Cyan and magenta, rising laser fans, wide drops | 1.15× | 1.20× |
| **Berghain Industrial** | `Shift+4` | D-pad down | Steel and black, red slits, tight kick-driven geometry | 0.85× | 1.10× |

A mood change blends over four beats (2 s without a tempo). Choosing another mood mid-blend continues from the current look. It keeps your world, palette, FX, recording and Auto/manual state.

Auto-VJ stays in the chosen mood and favors these worlds, while still visiting the others:

| Mood | Favored worlds |
|---|---|
| Jungle | Coral, Mycelia, Jelly, Flux |
| Lounge | Nebula, Vortex, Jelly, Eclipse |
| Club | Laser, Tunnel, Fractal, Vortex |
| Industrial | Circuit, Lattice, Eclipse, Tunnel |

## Energy

Stops: **0.40 · 0.55 · 0.70 · 0.85 · 1.00 · 1.20 · 1.45 · 1.80 · 2.20×**

- `LB` steps down and `RB` steps up, one stop per tap. Holding does not repeat.
- Press `LB` and `RB` together to return to 1.00×.
- Mouse scroll adjusts energy continuously. The next bumper tap moves to the next stop in that direction.
- A step eases over half a beat (250 ms without a tempo).
- Energy changes camera travel, beat accents and particle activity. It keeps your mood, world and tempo.
- It stays put across moods, worlds, Auto-VJ and pad reconnects.
- The panel (`H`) shows the current mood and multiplier.

## Xbox controller

Connect over Bluetooth or USB-C before or after launch. Sticks have a 15% radial dead zone.

| Input | Action |
|---|---|
| Left stick | Steer the camera |
| Right stick left / right | Spin the camera (up to 180°/s) |
| Right stick up / down | Zoom in to 1.8× / out to 0.65× while held |
| `LT` | Dim to black (analog) |
| `RT` | Add bloom and particle force while held |
| `A` | Tap for a drop or hold to charge and release on the beat |
| `B` | Next palette |
| `X` (tap and release) | Next color spread |
| `Y` | Resume Auto-VJ (eases in over one beat) |
| `LB` / `RB` | Energy down / up |
| D-pad left / right / up / down | Cycle mirror / kaleidoscope / tile / warp |
| `L3` (click and release) | Recenter camera, roll and zoom |
| `R3` | Toggle neon edges |
| Menu | Clear stacked FX |
| View | Particle pulse |
| Share | Invert once |
| Guide | Fire a drop |

### Chords

Hold the modifier **first**, then press the second button. A chord suppresses the normal action of both.

| Chord | Action |
|---|---|
| Hold `X` + `LB` / `RB` | Previous / next world (switches to manual) |
| Hold `X` + D-pad | Select mood (table above) |
| Hold `L3` + `X` | Particle pulse (same as View) |
| Hold `L3` + `B` | Invert once (same as Share) |

macOS may reserve Share and Guide. Use `L3`+`B` and `A` instead. Recording has no pad binding.

## Keyboard and mouse

World keys follow this order.

| Key | World | Key | World | Key | World |
|---|---|---|---|---|---|
| `1` | Tunnel | `5` | Jelly | `9` | Laser |
| `2` | Fractal | `6` | Coral | `-` | Circuit |
| `3` | Lattice | `7` | Nebula | `=` | Flux |
| `4` | Vortex | `8` | Mycelia | <kbd>&#92;</kbd> | Eclipse |

### Performance keys

| Input | Action |
|---|---|
| `F` | Toggle fullscreen |
| `H` | Show / hide the operator panel |
| `R` | Start / stop recording |
| `Shift+1` – `Shift+4` | Jungle / Lounge / Club / Industrial |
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
| `Esc` or `Q` | Quit |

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

The Metal renderer draws raymarched worlds with 16,384 GPU particles. See the [visual design notes](DESIGN.md) for the lighting and movement of each mood.

| Variable | Effect |
|---|---|
| `BLOODRAVE_RM_MAX_W=<320..3840>` | Maximum internal render width (default 1536). Lower it if frames drop. |
| `BLOODRAVE_PERF_LOG=1` | Print rolling frame-time summaries to the terminal. Diagnostic only. |

For the five-minute 4K60 benchmark commands, see [`bloodrave/native/VALIDATION.md`](bloodrave/native/VALIDATION.md).

## Troubleshooting

| Symptom | Try |
|---|---|
| Picture ignores your music | Press `H` and read the source. Under macOS **System Settings → Privacy & Security**, check the terminal app's audio recording and microphone permissions, then relaunch. Press `M` for Auto. |
| Screen is black | Release `LT`, press `B` to unlatch blackout, and check you are not in Live Only during silence. |
| Panel shows `SYNTH LOCKED` | Press `M` to return to Auto. |
| Pad does nothing | Look for `Gamepad connected` in the terminal. Re-pair or replug, then release everything once. |
| Share or Guide does nothing | Use `L3`+`B` or `A`. |
| `X`+D-pad changes FX instead of mood | Hold `X` before pressing the D-pad. |
| Panel shows `SDR` on an HDR TV | Enable HDR for the display in macOS and on the TV. The terminal prints the detected headroom. |
| Low frame rate | Lower `BLOODRAVE_RM_MAX_W`, clear FX, and compare with recording stopped. |
| `R` seems ignored after stopping | The last clip is still saving. Wait for `SAVED` or `SAVE FAILED`, then press `R` again. |
| No clip appears or `SAVE FAILED` | Launch from `bloodrave/` and check free disk space and the terminal for recording errors. |

## Verification status

Build, tests and offscreen GPU renders were checked on an Apple M4. The physical Xbox pad, 98-inch HDR TV, a recorded clip's audio sync and M5 4K60 pacing are **not yet verified**. See the [validation log](bloodrave/native/VALIDATION.md).

## Releases

[Changelog](CHANGELOG.md) · [Roadmap](ROADMAP.md)

Blood Rave uses [Semantic Versioning](https://semver.org/) from 1.0.0 onward. The version in [package.blood](bloodrave/package.blood) is the application version. The Blood toolchain has its own version.

| Change | Bump | Example from 1.0.0 |
| --- | --- | --- |
| Incompatible changes to established controls, configuration or public interfaces | Major | 2.0.0 |
| Backward-compatible features | Minor | 1.1.0 |
| Backward-compatible fixes | Patch | 1.0.1 |

For each release, choose the highest applicable bump and reset lower components to zero. Update the package version and [changelog](CHANGELOG.md) in the release PR. Run the build and tests, then tag the merged commit on `main` as `vMAJOR.MINOR.PATCH`. Never reuse a published tag.

## License

[MIT](LICENSE)
