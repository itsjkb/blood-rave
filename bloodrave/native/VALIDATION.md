# Blood Rave Validation Log

> **Evidence boundary:** All automated checks and GPU matrix runs in this log were executed on an **Apple M4** (macOS 26.6.2, build `25G83`) with a **Built-in Liquid Retina Display (2880×1864)**. Physical **M5 Mac mini**, **98-inch TCL 4K60 HDR TV**, and **physical Xbox Wireless Controller** checks are **pending / blocked** on hardware and are listed separately below.

---

## 1. Build, ABI, Shader Embedding & Unit Tests (Verified on Host)

| Check | Command | Result |
| --- | --- | --- |
| Blood typecheck | `cd bloodrave && blood check` | `ok: check` |
| Blood unit tests | From `bloodrave`, run `BLOOD_NO_VERDICT_CACHE=1 blood test --engine native` and `BLOOD_NO_VERDICT_CACHE=1 blood test` | 38 executed, 38 passed and 0 skipped on each run. |
| Blood lint | `cd bloodrave && blood lint` | 1 advisory: `large_copy_struct` on `bloodrave.VjInput` (`@derive(Copy)`, 108 B vs 64 B limit); 0 errors |
| Blood build | `cd bloodrave && blood build` | `ok: built bloodrave.main -> bloodrave`. The arm64 executable passed `codesign --verify --strict` and contained exactly one copy of the complete current Metal source. |
| Native ObjC/C compile | `clang -std=c23 -fobjc-arc -O2 -Wall -Wextra -Inative -fsyntax-only native/vj_gamepad.m native/vj_metal.m native/vj_audio.m native/vj_recorder.m` | Exit 0, 0 warnings, 0 errors |
| Embedded Metal source | `wc -c vj_shaders.metal && shasum -a 256 vj_shaders.metal` in `bloodrave/native` | The source embedded in `vj_shaders_inc.h` is **62,334 bytes** with SHA-256 `8144e5598689a62bdbcb36c8ff73b176c30c793e426d6da5ba8640cf031f8715`. |
| Generated header | `xxd -i vj_shaders.metal \| cmp - vj_shaders_inc.h` in `bloodrave/native` | Exact byte equality of the generated header text. The header SHA-256 is `b30eb8a88ff48b75b322092a4e1f8197b7d46a9cb5fc0a595fe1218157b7e117`. |

### Verified C/Blood/Metal ABI Layout

Compiled against `bloodrave/native/vj_abi.h` (with `_Static_assert` guards):

- `sizeof(VjAudioFrame) = 48`
- `sizeof(VjInput) = 108`:
  - `flags @ 60`, `lx @ 64`, `ly @ 68`, `rx @ 72`, `ry @ 76`, `lt @ 80`, `rt @ 84`
  - `held @ 88`, `pressed @ 92`, `released @ 96`, `connected @ 100`, `mood_request @ 104`
- `sizeof(VjFrame) = 352`:
  - `cam_roll @ 84`, `blackout @ 108`, `intensity @ 168`, `fx_flags @ 316`
  - `zoom @ 320`, `bloom_gain @ 324`, `particle_accent @ 328`, `invert_pulse @ 332`, `mood_weights[4] @ 336`

### Implemented Control & Display Safeguards (Code Verified)

- **Raw gamepad boundary (`vj_gamepad.m`):** Clamps sticks to `[-1, 1]` and triggers to `[0, 1]` with **no native dead zone** (Blood owns the single 15% radial dead zone and 0.02 trigger floor, preventing double-thresholding), exposes bits `0..15` (`VJ_BTN_A..VJ_BTN_GUIDE`), and contains zero legacy mapped scene/drop/palette/scroll/roll/blackout writes.
  - On disconnect: axes/triggers/held/pressed/connected zeroed; previously held bits emitted in `released`.
  - On direct controller swap (S2): emits one `connected=0` frame releasing previous holds before adopting the new controller with `justConnected`.
  - On reconnect: `justConnected` adopts current `held` without firing stale `pressed` edges (prevents solo X/L3 release misfires).
  - **OS-reserved buttons:** `Share` (`GCInputButtonShare`, macOS 12+) and `Guide` (`buttonHome`, macOS 11+) may be intercepted by macOS System Settings; reachable fallbacks remain `L3+B` (invert) and `A` (drop).
- **Keyboard auto-repeat (B6, `vj_metal.m`):** `keyDown:` ignores `event.isARepeat` so held `R`, `B`, `V`, `H`, `Shift+1..4`, etc. never double-fire or restart mood ramps.
- **TV hosting (S4, `vj_metal.m`):** Holds `NSActivityIdleDisplaySleepDisabled | NSActivityUserInitiated` for the lifetime of the active performance window (`vj_open_window` → `vj_close_window`) and hides an idle cursor after 2 s in fullscreen (unhides on motion, exit fullscreen, or close).
- **Pointer steering (`vj_metal.m`):** `flags & 1` fires only on actual `mouseMoved:`/`mouseDragged:` position change (never parked cursor, `mouseEntered:`, scroll, click, or resize).
- **Keyboard moods (`vj_metal.m`):** `Shift+1..4` emits `mood_request` `1..4` without altering `scene_key`.
- **Operator dock (`vj_metal.m`):** Hidden before first frame (`hudBar.hidden = YES`); `H` toggles visibility. Persistent fixed-width `moodEnergyLabel` (`JUNGLE · 1.00×` or `PRIMARY + SECONDARY · %.2f×` during blends) never gets overwritten by `REC`/`SAVED` status.
- **Display & capture pipeline (`vj_metal.m`, `vj_recorder.m`):**
  - `CAMetalLayer`: linear `MTLPixelFormatRGBA16Float`, `kCGColorSpaceExtendedLinearSRGB`, `wantsExtendedDynamicRangeContent` negotiated on launch, `NSWindowDidChangeScreenNotification`, and `NSApplicationDidChangeScreenParametersNotification`; live headroom clamped to `[1.0, 4.0]` passed to `composite_fs` `buffer(1)`.
  - `recordPipe`: `record_fs` renders clean HUD-free SDR `MTLPixelFormatBGRA8Unorm` into `recordTex` independent of the `H` dock.
  - `vj_recorder.m` (S5 / T14 / N3 / N4): each recording owns an immutable `VjRecSession` captured strongly by every queued audio, GPU-completion, and finalize block so `vj_rec_stop()` never clears objects out from under in-flight work. Captures CoreAudio callback host time before `dispatch_async`, maintains monotonic sample-rate PTS (re-anchoring only on `>40 ms` drift), tracks atomic `videoFramesWritten`, `videoFramesDropped`, `audioBuffersWritten`, `allocFailures`, `discardedAfterStop`, `writerFailed`, and `finalizing` via `vj_rec_get_stats()` / `vj_rec_get_extra_stats()`, reports truthful synchronized UI outcomes (`NONE` / `SAVING` / `SAVED` / `FAILED` + monotonic `outcomeSeq` via `vj_rec_get_outcome()`), rejects overlapping `vj_rec_start()` while finalizing (`-6`), and joins cleanly on quit via `vj_rec_wait_finalize()`.

---

## 2. M4 offscreen GPU checks

### Musical Intelligence · Analyzer boundary at 60 Hz

Run `cd bloodrave && BLOOD_NO_VERDICT_CACHE=1 blood test --engine native -k music`. The [fixtures](../music_test.blood) use the analyzer from the approved Laser build, SHA-256 `a23be702f8d787e9d158e179c84a3c3218ff142b9d7b31401b713d8abd04f60d`. A temporary Blood harness logged the analyzer outputs for the same clean pulses, starting after 37 quiet frames. The first pulse is frame zero. Each lock arrived on the fourth pulse. Score the next 32 beats beginning 16 beat periods after frame zero. For each frame, wrap the phase difference to ±½ beat, take its absolute value and convert to milliseconds. Use the nearest rank for p95.

| Pulse rate | First locked frame | Scored frames | Maximum absolute tempo error | p95 phase error |
| --- | ---: | ---: | ---: | ---: |
| 100 BPM | 108 | 1,152 | 0.0 BPM | <0.001 ms |
| 120 BPM | 90 | 960 | 0.0 BPM | <0.001 ms |
| 128 BPM | 85 | 900 | 0.6 BPM | 15.13 ms |
| 140 BPM | 78 | 823 | 0.6 BPM | 14.97 ms |

A separate 2,000-frame trace starts at 120 BPM. A missing beat at frame 360 took confidence from 1 to 0.734 by frame 389, with no synthetic hit. The estimate stayed at 120 through nine audible low offbeats at half-beat offsets. They triggered local accents without shifting the clock. After switching to 140 at frame 720, confidence fell to 0.46 and the estimate cleared at frame 772. At frame 798 the estimate returned at 138.5 BPM with confidence 0.70. At 849 confidence was 1 and prediction was 0.915. During silence from 1140 through 1559, the estimate cleared at 1208, confidence reached zero by 1230 and prediction fell to 0.005 by 1260. There were no hits during the gap. After the next real hit at 1569 the clock relocked at 1646. Maximum phase advance was 0.0531 beat per frame. These are analysis timestamps, excluding capture and display latency.

The earlier detector trial used local FFT fixtures. Seven of eleven sustained snare rolls averaged below 0.25 tension in the last two of eight bars at 128 BPM. Accompaniment can mask the first claps or extend the decay. With melody and hats, 7 of 72 cases took over 0.5 s to remain below 0.10 tension after the roll ended. The longest was 2.72 s. Live listening is still needed.

### Current shader · Retained feedback during world changes

**Reproduce the regression test** on a Mac with Metal from the repository root. The test compiles the embedded source using the default Metal compiler options. No audio device, window or controller is needed.

```sh
cd bloodrave/native
xxd -i vj_shaders.metal | cmp - vj_shaders_inc.h
shasum -a 256 vj_shaders.metal
clang -Wall -Wextra -fobjc-arc -O2 -framework Foundation -framework Metal \
  tests/vj_feedback_probe.m -o /tmp/vj-feedback
/tmp/vj-feedback
```

The [probe](tests/vj_feedback_probe.m) advances time, camera travel and roll at a simulated 60 Hz. It carries two alternating 192×108 RGBA16Float history textures through a manual 1 → 2 → 1 sequence. The motion and drop sweeps omit particles so a spark cannot mask an empty world. The two music sweeps include the host’s 16,384 seeded particles and their compute and draw stages. Every frame checks scene and display RGB for finite values and the expected light or black level, plus the peak of the BGRA8 recording texture. Display headroom is simulated at 3×.

- **Previous shader** (`a4c5cc9d`) failed at zero-based frame 148, the first centered frame. Pixel (94, 47) had a NaN red channel.
- **Current shader** (`8144e559`) passed all 800 frames. At frame 620 the probe fills the history with NaN, +∞ and −∞. That same frame returned finite, visible output. It also tests quiet bands, isolated highs, RMS-only input, zero signal in Live Only, full blackout during a drop and inversion, and recovery.

**Drop recovery.** In 3,072 frames across all 48 world and mood pairs, the smallest mean absolute changes from rest on the 0–255 RGB scale were 2.138 at press, 11.441 at tap, 7.896 during hold and 23.709 on full release. The largest residual difference after recovery was 0.098.

**Isolated voices.** Each pair uses 11 frames at 1× energy, resetting history and seed positions before each draw. A fixed camera, Solar Melt palette, common input level and pulse history isolate one change at a time. Across the 528 frames, the minimum mean absolute changes from the matching reference for bands 0–7 at 0.76 were 1.0509, 1.0387, 0.4863, 0.4771, 0.0262, 1.4681, 0.6579 and 0.8983 RGB codes. The material tint can be subtle. At 0.64 tension every pair changed more than at 0.16, by a factor of at least 1.756. These differences measure pixel response. Couch visibility still needs a listening test.

**Retained music.** The final 10,368 frames cover all 12 worlds × 4 moods × 9 energy stops. Each 24-frame sequence samples a layered mix, a kick-free rise with moving mids and hats, quiet RMS at 0.00081, silence, quiet recovery, kick return, charge, impact, blackout with impact and inversion, and a combined world and mood morph under tension. The history carries across cases. All scene and display channels stayed finite. Every silence and blackout produced exact black in scene, display and recording RGB, followed by visible recovery. This is a sweep of selected signal states. The Blood fixtures test their timing.

**Why selecting a world could fade to black.** A manual world choice ends the Auto orbit and can settle both camera coordinates at exactly zero. For rays missing the scene, `light_surface` then evaluated `atan2(0,0)`. Invalid values spread through bilinear sampling of earlier frames. The shader now supplies a defined direction at the origin and clears nonfinite channels on both sides of the feedback mix.

### Additional Musical Intelligence replays

Temporary harnesses exercised the embedded source on M4. They used 16,384 active particles and kept separate histories for each shader.

- **Matched listening builds.** Compare 840 paired 640×360 frames per world using the same recorded frame inputs as the approved `c6f04384` build, including the roll, quiet passage, return and charged drop. The mean absolute retained RGB differences were 5.99×10⁻⁸ for Tunnel, 7.26×10⁻⁸ for Jelly and 8.25×10⁻⁹ for Laser. The largest SDR channel differences were 2, 2 and 3 codes respectively. The retained frames have small numerical differences.
- **Across worlds.** At 320×180, all 132 directed world transitions in each of four moods ran for 24 sampled frames with active rolls and a 0.65–1.80× zoom sweep. Jungle used 0.40× energy, Lounge and Industrial 1×, and Club 2.20×. Each of the 528 transitions included two blackouts, the second also carrying full charge, impact and inversion. All 11,616 lit frames had finite history and visible BGRA8 output. All 1,056 blackout frames had zero RGB in both textures.
- **Breakdown and return.** Each world used 840 analyzer inputs at 60 Hz through compiled Blood. The resulting frames were rendered at 480×270 per world. Over the three kick-free two-second intervals, mean tension rose from 0.109 to 0.351 to 0.640. The drums paused at 8 s over a quiet tone, returned at 9.5 s and a manual hold from 9.85 s to 12 s released at 1.6 impact. All twelve renders remained finite. The local silent 4×3 preview decoded as 840 H.264 frames at 1920×810. This preview used an external encoder for inspection. It does not test app recording or audio sync.

### Matched M4 timing during a roll

**Cost increased by 0.529 ms at the median and 1.043 ms at p95 versus v2.1.0.** Jelly was the slowest world and had the largest absolute increases. Nebula had the largest relative median increase, about 39%. Circuit added 0.695 ms at the median. The table shows median / nearest-rank p95 in milliseconds, with one pooled result across all samples.

| World | v2.1.0 | Approved Laser build | Full set |
| --- | ---: | ---: | ---: |
| Tunnel | 3.201 / 3.762 | 3.642 / 4.335 | 3.734 / 4.347 |
| Fractal | 3.910 / 4.472 | 4.219 / 4.846 | 4.522 / 5.401 |
| Lattice | 2.195 / 2.394 | 2.469 / 2.768 | 2.383 / 2.775 |
| Vortex | 3.124 / 3.827 | 3.699 / 4.293 | 3.693 / 4.256 |
| Jelly | 5.201 / 6.396 | 6.203 / 7.804 | 6.280 / 7.466 |
| Coral | 3.464 / 4.274 | 4.090 / 5.004 | 4.040 / 4.651 |
| Nebula | 1.692 / 2.148 | 1.987 / 2.444 | 2.348 / 2.855 |
| Mycelia | 4.597 / 5.379 | 5.112 / 6.096 | 4.917 / 5.805 |
| Laser | 2.977 / 3.453 | 3.648 / 4.336 | 3.727 / 4.410 |
| Circuit | 2.477 / 2.713 | 2.730 / 2.991 | 3.172 / 3.495 |
| Flux | 3.388 / 4.091 | 3.928 / 4.762 | 3.654 / 4.012 |
| Eclipse | 2.847 / 3.166 | 3.184 / 3.790 | 3.171 / 3.962 |
| **Pooled** | **3.184 / 5.197** | **3.732 / 6.160** | **3.713 / 6.240** |

The temporary timing harness interleaved shader sources `4f630942` from tag `v2.1.0`, `b69f678f` from the approved listening build and `8144e559` from the full set, rotating draw order every frame. It replayed the same compiled Club input stream at 1× energy for each world, changing only the two scene IDs and setting morph to zero. Each shader had independent history and particle state. Frames 292–309 warmed up the pipeline. Frames 310–459 supplied 150 measurements per world, or 1,800 per shader. Both render and output targets were 1280×720 RGBA16Float with simulated 3× display headroom. Metal command buffer GPU end minus start includes particle update, raymarch, particle draw and composite. The measurements exclude recording, audio analysis, drawable presentation, morphs and actual 4K hardware.

### Historical compiled Blood frame replays · Before Musical Intelligence

Separate temporary harnesses exported 352-byte `VjFrame` values from compiled Blood with simulated input and audio. The M4 replayed these at a 1/60 s timestep, with 192×108 internal and output textures, 16,384 particles, persistent feedback, linear SDR, simulated 3× EDR and BGRA8 capture. A black frame had zero peak RGB in the SDR or capture texture. These are offscreen readbacks. They do not measure presentation speed, TV brightness, physical controls or encoded playback.

**Isolation on the earlier shader** (one-based replay frame numbers)

- With strong simulated live audio in manual Tunnel, 513 HDR channels were invalid at frame 30. By frame 120 all 62,208 were invalid and both outputs were black despite signal 0.50866 and blackout 0.
- With Club Synth, pressing `2` or right arrow at frame 121 produced 507 invalid channels at frame 150 and 16,077 at frame 180. The last 424 of 660 frames were black in each replay. Changing only the mood with `Shift+2` kept all 660 frames finite and visible.
- Changing only the angle calculation in `light_surface` cleared both world-switch failures on the same streams. A separate 240-frame run switching from normal to 0.020 on every band after frame 120 still ended with 88 black frames. This isolated a second issue in the old audio gate.

**Earlier feedback fix (`5a0d4f58`).** The same 660-frame inputs for `2`, right arrow and `Shift+2` all stayed finite and visible. Extending each run to 3,720 frames gave the results below. The gate now uses the strongest smoothed signal across all eight bands, envelopes, transients, energy and the input meter, easing from 0.001 to 0.012. Blood includes admitted RMS in the meter. The following sequences each had zero invalid values and zero black frames.

| Input sequence | Frames | Frames with a world morph | Lowest per-frame BGRA8 peak |
| --- | ---: | ---: | ---: |
| All 48 world/mood pairs, normal pulsing input | 18,000 | 10,058 | 148 |
| All 48 world/mood pairs, normal input for the first 120 frames, then 0.020 on every band | 18,000 | 10,058 | 66 |
| Club Synth, world keys 1 → 2 → … → 12 → 1 | 3,720 | 2,568 | 88 |
| Club Synth, same route by right arrow | 3,720 | 2,568 | 88 |
| Club Synth, world keys and simultaneous mood changes | 3,720 | 2,568 | 81 |
| Club Synth, mood keys only with Auto running | 3,720 | 856 | 107 |
| Normal input for 120 frames, then band 7 at 0.020 with RMS 0.0009 | 1,080 | 428 | 113 |
| RMS 0.00081 with zero peak and bands | 1,080 | 428 | 88 |
| Bands 5–7 at 0.060 with zero RMS and peak | 1,080 | 0 | 138 |

- Both 18,000-frame sweeps advance one world every 375 frames and one mood every 4,500. In each run the 48 combinations each spent at least 161 frames with zero world morph and the primary mood weight above 0.999. Five minutes of simulated input at 192×108 do not qualify the fullscreen 4K benchmark.
- In three further 240-frame runs the test replaced the entire incoming HDR history with NaN, +∞ and −∞ at frame 81. The shader recovered on that same frame. All 720 frames stayed finite and visible across synth, normal → 0.020 bands, and RMS-only input.
- Live Only with zero peak and bands went fully black as RMS fell from 0.00081 to 0.00079. Restoring 0.00081 recovered without restarting. The meter settled at 0.01296. With digital silence the final 1,019 of 1,080 Live Only frames were black after the initial decay. Auto retained the 6.5 s fallback to synth.
- In separate simulated keyboard `B` and controller `LT` runs at 0.020 bands, the recording peak was zero at frame 421 during blackout and 171 by frame 555 after release.
- **Synthetic noise and recovery.** Before the analyzer follow-up, Live Only at 0.002 on all bands, RMS 0.00031 and peak 0.0004 still produced a BGRA8 peak of 26 at frame 1,001. With `audio.blood` revision `bbf1a98e0f4c2171` and `main.blood` revision `8eecf9382ad2dc9d`, the last 1,019 of 1,080 frames went black, matching digital silence. In a separate 0.020 → noise → 0.020 run, the peak went from 153 at frame 240 to zero at frame 740 and back to 177 at frame 1,001. This synthetic input does not establish a microphone or system audio noise floor. All 16 other original replay streams matched byte-for-byte after recompiling Blood with the follow-up.
- A separate 256×144 RGBA16Float offscreen check reproduced the native particle update, raymarch, particle draw, display composite, initial clear and history swap order. Every frame of a centered 1 → 2 → 1 sequence was read back. All 360 frames were finite and visible, with zero GPU errors. This test excluded the live window and drawable presentation. The native source SHA-256 prefixes were `fce7271eeeb158c4` for `vj_metal.m` and `bfca37397e18b43c` for `vj_audio.m`.

### Historical independent offscreen reproduction

An independent test ran the Blood main loop, Auto and synth with an offscreen Metal renderer, particles and retained feedback. It excluded the live window and physical audio devices.

- **Previous shader.** After 10 seconds in Auto, selecting world 2 at 1536×864 produced 8,102 NaN pixels 28 frames later, at morph 0.05. Five seconds after selection, 97% of history pixels were invalid and 98% of output pixels were black. By ten seconds the output was completely black. Returning to world 1 did not recover it. The issue also reproduced at 960×540. A mood-only control ran for 60 seconds after the first change with no invalid pixels.
- **Current shader.** At 960×540, the run through all 12 worlds and back to 1 lasted 7,800 frames. It found no nonfinite pixels and output was visible at every sample. Two more runs at 961×541, where a pixel lands exactly at the center, found no nonfinite pixels in 3,300 and 1,200 frames. These initial independent shader checks preceded the final synthetic noise retest.

### Historical matrix · Earlier 44,598-byte shader

The following matrix predates the retained-feedback fix. Its results apply to that specific shader revision.

Executed by `uiux` (T4) using the exact Metal source payload embedded in `vj_shaders_inc.h` (original source `44598` bytes, SHA-256 `a4c5cc9df902de345dc569776193cf153383f531c5a8485366c14f8d6052f726`) loaded via `newLibraryWithSource` (all 7 functions, 352-byte C `VjFrame`, 16,384 seeded particles).

- **Historical evidence.** The temporary test harness, logs and stills were local to the test machine. Use the checked-in feedback probe above for the current shader.
- **Fixed test inputs (768×432):** Blood palette/triad, `bass=0.68`, `mid=0.54`, `high=0.52`, `kick=0.72`, `snare=0.25`, `t=4.25`, `cam_z=5.4`, `dt=1/60`, history reset per independent sample.
- **432-case matrix (12 worlds × 4 moods × 9 energy stops, `768×432` internal and `768×432` output):**
  - `432/432` finite, nonzero, bounded.
  - `RGBA16Float` peak linear SDR: `0.88867`.
  - Simulated headroom `3.0` EDR peak: `1.96191` (`176/432` cases exceeded `1.0`).
  - `BGRA8` `record_fs` peak: `242`.
  - All `384` adjacent energy pairs changed pixels (mean abs SDR RGB delta `0.00044375–0.03199496`). *Note:* pixel delta confirms frame differences under fixed inputs, not perceived brightness/energy monotonicity (moving geometry need not be monotonic).
- **Palettes & spreads (`768×432` internal and output):** All 8 palettes × 4 spreads × 4 moods on Tunnel differed on adjacent palette steps.
- **Blackout & silence (`768×432` internal and output):** `48` blackout renders (with FX, inversion, drops, RT) and `4` idle silence frames were all exactly black (`0`).
- **Mood transitions & reversals (`768×432` internal and output):** All `12` directed mood transitions sampled on Tunnel, Jelly, or Eclipse (`17` smoothstep samples each, retaining feedback): max adjacent linear RGB mean abs diff `0.01950`. `48` samples reversing and retargeting mid-blend during Jelly → Eclipse were finite.
- **HUD isolation (shader capture parity, not encoded video playback):** Toggling `hud_visible` / `recording` flags produced byte-identical `record_fs` pixels. Actual encoded MP4/H.264/AAC playback remains pending in Section 3.
- **Control & ramp checks (`780/780` full suite frames at `768×432` internal and output):** Zoom endpoints, bloom, particle accent, and invert each changed the first frame. Inversion suite assertion was corrected to compare inverted highlights in reverse order; original bounds checks unchanged. `15` gray levels (`0..32`) strictly increased on SDR (up to `0.976074`) and simulated `3×` EDR (up to `2.742188`); `BGRA8` ranged `0–252` (first tiny nonzero step `0.001` quantized to `0`).
- **Separate inversion reference test (`288/288` frames at `768×432` internal and output; `invert.m`, `invert.log`):** For every world/mood at `1×`, compared post-tone-map linear RGB `col` against `mix(col, 1 - saturate(col), invert) * (1 - blackout)` at `invert = 0.25, 0.50, 1.0`, full inversion with full blackout, and release back to `0`.
  - Linear `RGBA16Float` tolerance `0.0015`: max error `0.000732` across SDR and simulated `3×` EDR.
  - sRGB-encoded SDR `BGRA8` tolerance `1` code: max error `0.613487` code.
  - Full blackout: exactly black (`0`).
  - Release to baseline: `48/48` display and recording comparisons byte-identical (given **identical source frames**).
- **4K output spot check (separate from the 768×432 sweeps — `1536×864` internal → `3840×2160` output, 6 frames each):** `36/36` frames finite; peak SDR linear `0.88525`, simulated headroom `3.0` EDR `1.93457`, `BGRA8` peak `242`. Fractal Jungle retained dark gaps; Coral Club smoothed broad step bands after final ray sample adjustment.

---

## 3. Pending / Blocked Physical Hardware Verification

These checks require physical target hardware not present in this automated session:

| Area | Requirement | Status | Reproducible Procedure |
| --- | --- | --- | --- |
| Physical Xbox pad | All sticks/triggers/buttons, 15% radial dead zone, L3/R3, Menu/View, OS-reserved Share/Guide check, unplug/reconnect **with X or L3 already held and sticks/triggers deflected** | **Pending hardware** | Launch `./bloodrave`, press `H`, test every binding in `BLOOD_CHEATSHEET.md`, verify solo X/L3 release does not fire on reconnect and analog axes start neutral; check parked cursor vs stick takeover vs L3 recenter in windowed and fullscreen. |
| 98-inch TCL 4K60 HDR TV | Fullscreen display switching, black ramp, highlight roll-off, real EDR headroom `> 1.0`, SDR fallback on non-EDR screen | **Pending hardware** | Move window between built-in/SDR monitor and TCL 4K60 HDR TV; toggle `[F]`, inspect stderr `Display '...' EDR capable=... live=...` log and HUD `SDR`/`EDR` tag; sweep LT dimmer and RT bloom highlights visually. |
| 60 s H.264/AAC recording | Clean HUD-free clip, `H` toggled during capture, A/V sync within `100 ms` | **Pending hardware / manual** | Play music with live System Audio Tap, press `R`, toggle `H` and moods over 60 s, press `R` to stop. Check stderr `Clip saved -> ... (video=... dropped=... audio_bufs=...)` and measure A/V offset (e.g. clap/kick transient alignment) against `recordings/bloodrave_*.mp4`. |
| M5 4K60 pacing (5 min) | Target mean `≥59 fps` and `p95 ≤20 ms` at `3840×2160` including morphs and stacked FX; report internal vs output resolution and recording cost separately | **Pending hardware** (harness verified synthetically) | Run the two separate commands below on M5 Mac mini attached to the 98-inch TCL 4K60 HDR TV in fullscreen (`F`) while morphing and stacking FX. Both use actual `MTLDrawable.presentedTime` via `addPresentedHandler:` over the full 300 s window. |

### Runnable Five-Minute `presentedTime` Pacing Commands

Run both commands from the `bloodrave/` directory on the M5 Mac mini attached to the 98-inch TCL 4K60 HDR TV. Move the window to the TCL TV and press `F` to enter fullscreen `3840×2160` — **both capture and sampling wait until the 4K fullscreen gate opens**:

```bash
cd /path/to/blood-game/bloodrave

# Run 1 — Capture OFF (waits for fullscreen 3840x2160, then measures a full 300 s window)
BLOODRAVE_PACING_SEC=300 BLOODRAVE_PACING_REQUIRE_4K_FS=1 BLOODRAVE_PACING_LABEL=rec-off BLOODRAVE_PACING_AUTOQUIT=1 ./bloodrave

# Run 2 — Capture ON (waits for fullscreen 3840x2160, starts clean SDR recording at 3840x2160, then measures a full 300 s window)
BLOODRAVE_PACING_SEC=300 BLOODRAVE_PACING_REQUIRE_4K_FS=1 BLOODRAVE_PACING_LABEL=rec-on BLOODRAVE_PACING_START_REC=1 BLOODRAVE_PACING_AUTOQUIT=1 ./bloodrave
```

Waiting, error & qualification behavior (`bloodrave/native/vj_metal.m`):
- **Opt-in & synchronized:** Disabled by default (`BLOODRAVE_PACING_SEC` unset/0). When enabled, allocates a full-window buffer (`ceil(target_s * 150) + 1024`, capped at `540,000` doubles) guarded by `os_unfair_lock`, and intentionally retains it until process exit so late `addPresentedHandler:` callbacks after `vj_close_window()` cannot use-after-free.
- **Fullscreen gate logs:**
  - `PACING_CONFIG` — printed at startup with target seconds, capacity, `require_4k_fs`, `start_rec`, and `autoquit`.
  - `PACING_WAIT` — printed once while waiting for fullscreen `3840×2160`; neither recording nor `presentedTime` sampling begins before the gate opens.
  - `PACING_START` — printed once when the gate opens (recording starts here if `BLOODRAVE_PACING_START_REC=1`).
  - `PACING_ERROR` — printed if requested recording fails to start (`rec_start_failed=1`, disqualifies `target_met`).
- **Full-window statistics & deferred verdict (N2 / N4):**
  - Emits one `PACING_REPORT` line to `stderr` at window end using `qsort` over the entire window (never rolling percentiles) with `pacing_ok` / `pacing_fail_reasons` and `verdict=immediate` (capture off) or `verdict=deferred_until_finalized` (capture on).
  - Emits **exactly one** `PACING_VERDICT` line per run — immediately for `rec=off`, or **only after capture stops, in-flight frames settle, and writer finalizes** (`rec_finalizing=0`) for `rec=on` — reporting `target_met`, `rec_writer_failed`, `rec_submitted`, `rec_written`, `rec_dropped`, `rec_alloc_failures`, `rec_discarded_after_stop`, `rec_audio_bufs`, `rec_finalizing`, and `fail_reasons`.
  - Pacing metrics are always reported separately even when capture fails.
  - `pacing_ok=1` requires **all** of: gate opened, `samples > 0`, **full** `actual_s >= target_s` (300.0 s), `mean_fps >= 59.0`, `p95_ms <= 20.0`, `mixed_size=0`, `left_fullscreen=0` (T9-a), `rec != mixed` (matching `rec_requested`), `rec_start_failed=0`, and `overflow=0`.
  - **Conservative capture-on benchmark criterion (T9-b / N4 / T19 / lead #57):** When `BLOODRAVE_PACING_START_REC=1`, an unqualified `target_met=1` additionally requires `rec_writer_failed=0`, `rec_written > 0`, `rec_submitted == rec_written`, `rec_dropped=0`, `rec_alloc_failures=0`, `rec_discarded_after_stop=0`, and `rec_finalizing=0`.
  - **Exact first frame (T9-c):** Gate check and capture startup execute before the recording pass; `addPresentedHandler:` snapshots whether `recordPipe` actually ran on that frame (`didRecordThisFrame`).
- **Synthetic & stress tests (passed on host, NOT physical 5-minute pacing):**
  - 5/5 app-order `3840×2160` capture-on benchmark probes (`/tmp/audit-t18/bench/b.m` with synthetic `presentedTime`): `target_met=1`, `rec_submitted=122`, `rec_written=122`, `rec_dropped=0`, `rec_alloc_failures=0`, `rec_discarded_after_stop=0`, `rec_finalizing=0`, `fail_reasons=none`.
  - Late GPU `MTLSharedEvent` drain test (mirrors `/tmp/audit-t18/late/l.m`, signaled 150 ms after `vj_rec_stop()`): `submitted=31`, `written=31`, `dropped=0`, `discarded=0`, `fail=0`, `finalizing=0`.
  - 4 N2/N4 deferred verdict tests (`late-drop`, `late-fail`, `n4-alloc-disc`, `clean-deferred`) confirming `PACING_VERDICT` waits for finalization, emits once, and fails on late drops, finalize errors, alloc failures, or frames discarded after stop.
  - 7 earlier qualification cases (`clean-off`, `clean-on`, `left-fs`, `rec-dropped`, `rec-fail`, `rec-zero`, `rec-fin`) plus `mixed-size`, `mixed-rec`, `overflow`, `incomplete`, and `gate-closed`.
  - Real Metal `vj_recorder.m` stress & drain tests: 15 rapid `start -> submit 3 frames -> stop -> overlapping start (-6) -> wait_finalize` cycles passed, plus delayed GPU completion tests across `vj_rec_stop()` (120 ms delay after nonblocking `0.00 ms` stop drained all 3 accepted frames `w=3 d=0 disc=0 outcome=SAVED`; 100 ms delayed `MTLCommandBufferStatusError` counted `w=0 d=1 disc=0`) and deterministic paused-audio-after-admission test (`While paused: w=1 a=0 fin=1 SAVING; After drain: w=1 a=1 fail=0 fin=0 SAVED`).
  - Independent `audit` T20 verification on the recording test revision (`vj_recorder.m a5862ce509ee377d`, `vj_metal.m a29251cb1e763733`, `vj_abi.h 063545494dc673c3`):
    - **5/5 clean `3840×2160` capture-on runs (synthetic timing):** `target_met=1`, `submitted=122`, `written=122`, `dropped=0`, `discarded=0`.
    - **Last frame held on GPU 200 ms:** verdict waited until release and save, `122/122`, `target_met=1`.
    - **Negative cases:** simulated late GPU error gave `target_met=0`, `submitted=122`, `written=121`, `dropped=1` (`rec_submitted_mismatch`, `rec_dropped_frames`); simulated failed finalize gave `target_met=0` (`rec_writer_failed`).
    - **60 s synthetic H.264/AAC sync clip (1920×1080, 512-sample audio buffers):** `3600` submitted / `3600` written / `3600` decoded, `59/59` flashes matched to clicks (60th click falls at 60 s after last video frame), audio `9.1 ms` avg after video (range `7.8–11.1 ms`, drift `-0.37 ms/min`). Does not cover live system audio, mic latency, real device clock drift, 4K capture load, or on-screen delay. *(Superseded: earlier separate run on older pre-T17 recorder copy measured `7.6 ms` avg, `6.7–10.0 ms`.)*
  - **Tempo fallback behavior (lead #92):** Ongoing live sound retains the last detected / default tempo (`128 BPM` initially) through gaps between live beats; **Live Only** silence uses the time fallback (`2 s` mood blend, `250 ms` energy ramp).

### Diagnostic Flags

- Run `cd bloodrave && BLOODRAVE_DIAG=1 ./bloodrave 2> /tmp/bloodrave-diag.log` to log audio and render state about once a second. During a dropout, compare `diag_audio` callback count, age, `stale`, `rms`, `restarts` and `nan` with `diag_render` values for `blackout`, `energy`, `in_lvl`, source, EDR headroom, internal and output dimensions, `nil_drawables` and `gpu_err`. A shader can produce invalid pixels without a command-buffer error. Use the feedback probe above to check pixel values.
- `BLOODRAVE_PACING_SEC=<1..3600>` — enables full-window `MTLDrawable.presentedTime` measurement (`300` for 5 minutes).
- `BLOODRAVE_PACING_REQUIRE_4K_FS=1` — holds capture and sampling until fullscreen `3840×2160` is active.
- `BLOODRAVE_PACING_LABEL=<name>` — sets `label=` in `PACING_*` log lines.
- `BLOODRAVE_PACING_START_REC=1` — starts clean SDR H.264/AAC recording when the pacing gate opens.
- `BLOODRAVE_PACING_AUTOQUIT=1` — exits cleanly once the `presentedTime` window completes.
- `BLOODRAVE_PERF_LOG=1` — prints 5-second rolling diagnostic loop summaries (diagnostic only; not a substitute for full-window `presentedTime` measurement).
- `BLOODRAVE_RM_MAX_W=<320..3840>` — overrides internal 3D raymarch max width (default `1536`).
