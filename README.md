# blood-rave

**Blood Rave** (the `hyperflux` binary) is a sound-reactive macOS VJ instrument written in [Blood](https://blood-lang.org) (`v0.0.22`) with a native Metal renderer. Play it with an Xbox pad, keyboard and mouse, or leave Auto-VJ to run the set. There are no objectives or scores.

## What it does

- **12 raymarched 3D worlds**: Tunnel, Fractal, Lattice, Vortex, Jelly, Coral, Nebula, Mycelia, Laser, Circuit, Flux, Eclipse.
- **4 moods** that reshape every world, and **9 energy levels** from 0.40× to 2.20×.
- **8 palettes**, four color spreads, stacked display FX and 16,384 GPU particles.
- **Live audio**: macOS system audio tap, with microphone and built-in synth fallbacks.
- **Clip recording**: H.264 video with AAC audio, without the operator panel.
- **HDR (EDR) output** where the display offers headroom, SDR otherwise.

## Quick start

Requirements: macOS 15+ on Apple Silicon, Xcode Command Line Tools (`clang` 16+) and Blood `v0.0.22`.

```sh
cd hyperflux
# Only after editing native/vj_shaders.metal:
# (cd native && xxd -i vj_shaders.metal > vj_shaders_inc.h)
blood check && blood test && blood lint && blood build -o ./hyperflux
./hyperflux
```

Run it from the `hyperflux/` directory, because clips are saved to `recordings/` under the current directory.

1. **Allow audio access.** If macOS asks, allow the terminal app you launched from to record system audio (or use the microphone).
2. **Play some music** on the Mac.
3. **Connect the pad** over Bluetooth or USB-C, before or after launch.
4. **Go fullscreen** with `F`. For a TV, move the window to the TV first.
5. **Check the panel** with `H`, then press `H` again to hide it.

It starts windowed, with the panel hidden, in Auto-VJ, Tulum Jungle and 1.00× energy. While it runs, the display will not idle-sleep. In fullscreen the cursor hides after 2 s without mouse movement.

## Moods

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

Sticks have a 15% radial dead zone.

| Input | Action |
|---|---|
| Left stick | Steer the camera |
| Right stick left / right | Spin the camera (up to 180°/s) |
| Right stick up / down | Zoom in to 1.8× / out to 0.65× while held |
| `LT` | Dim to black (analog) |
| `RT` | Add bloom and particle force while held |
| `A` | Fire a drop |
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
| `Space` or click | Fire a drop |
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

Clips are saved as `recordings/hyperflux_YYYYMMDD_HHMMSS.mp4`. They are SDR, even on an HDR display, and never include the panel. Do not resize the window or switch fullscreen while recording.

## Performance settings

| Variable | Effect |
|---|---|
| `HYPERFLUX_RM_MAX_W=<320..3840>` | Maximum internal render width (default 1536). Lower it if frames drop. |
| `HYPERFLUX_PERF_LOG=1` | Print rolling frame-time summaries to the terminal. Diagnostic only. |

For the five-minute 4K60 benchmark commands, see [`hyperflux/native/VALIDATION.md`](hyperflux/native/VALIDATION.md).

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
| Low frame rate | Lower `HYPERFLUX_RM_MAX_W`, clear FX, and compare with recording stopped. |
| `R` seems ignored after stopping | The last clip is still saving. Wait for `SAVED` or `SAVE FAILED`, then press `R` again. |
| No clip appears or `SAVE FAILED` | Launch from `hyperflux/` and check free disk space and the terminal for recording errors. |

## Verification status

Build, tests and offscreen GPU renders were checked on an Apple M4. The physical Xbox pad, 98-inch HDR TV, a recorded clip's audio sync and M5 4K60 pacing are **not yet verified**. See the [validation log](hyperflux/native/VALIDATION.md).

## License

[MIT](LICENSE)

## Releases

Blood Rave uses [Semantic Versioning](https://semver.org/) from 1.0.0 onward. The version in [package.blood](hyperflux/package.blood) is the application version. The Blood toolchain has its own version.

| Change | Bump | Example from 1.0.0 |
| --- | --- | --- |
| Incompatible changes to established controls, configuration or public interfaces | Major | 2.0.0 |
| Backward-compatible features | Minor | 1.1.0 |
| Backward-compatible fixes | Patch | 1.0.1 |

For each release, choose the highest applicable bump and reset lower components to zero. Update the package version and [changelog](CHANGELOG.md) in the release PR. Run the build and tests, then tag the merged commit on `main` as `vMAJOR.MINOR.PATCH`. Never reuse a published tag.
