# Blood Rave Validation Log

> **Evidence boundary:** All automated checks and GPU matrix runs in this log were executed on an **Apple M4** (macOS 26.6.2, build `25G83`) with a **Built-in Liquid Retina Display (2880×1864)**. Physical **M5 Mac mini**, **98-inch TCL 4K60 HDR TV**, and **physical Xbox Wireless Controller** checks are **pending / blocked** on hardware and are listed separately below.

## v2.7.0 · Living room playtests

### Adaptive quality · fceee88a

On the same Apple M4, replay 300 frames of Ferrotide → Jelly at 3840×2160 output with retained history. Hold RT, X, mirror, kaleidoscope and tile at 2.20×. Start the blend at frame 40 and release A at 140. The first fixture excludes a 120-frame Club pre-roll. The second keeps the v2.6 Jungle → Club ramp. For both fixtures the Blood frames and camera rates match the v2.6 streams byte for byte.

Each trial starts with a 1536×864 scene and cleared history. Rotate v2.6, fixed and adaptive. Display uses an RGBA16Float target with 3.0 headroom. Pass adds SDR BGRA8 output. Encoder also submits to the production H.264/AAC recorder with a synthetic 48 kHz marker clock. Each cell reports **median ms / p95 ms / misses / longest miss streak** for the 180 GPU commands at frames 55–234 inclusive. A miss exceeds 1000/60 ms. Command spans can overlap. These counts measure offscreen GPU work, with display presentation still to be measured.

#### Club from the first frame

| Pipeline | Mode | Trial 1 | Trial 2 | Trial 3 | Widths at 299 |
| --- | --- | --- | --- | --- | --- |
| display | v26 | 19.076 / 25.002 / 146 / 109 | 19.13 / 24.313 / 147 / 109 | 19.947 / 24.43 / 154 / 113 | 1536 / 1536 / 1536 |
| display | fixed | 19.791 / 25.126 / 156 / 113 | 19.618 / 24.908 / 156 / 109 | 20.156 / 23.435 / 148 / 111 | 1536 / 1536 / 1536 |
| display | adaptive | 12.854 / 15.552 / 3 / 1 | 13.276 / 15.131 / 2 / 1 | 13.144 / 14.798 / 1 / 1 | 1088 / 1088 / 1152 |
| pass | v26 | 22.15 / 29.257 / 180 / 180 | 22.731 / 32.491 / 180 / 180 | 23.631 / 29.511 / 180 / 180 | 1536 / 1536 / 1536 |
| pass | fixed | 23.014 / 29.725 / 180 / 180 | 23.099 / 28.08 / 180 / 180 | 23.713 / 29.658 / 180 / 180 | 1536 / 1536 / 1536 |
| pass | adaptive | 12.868 / 14.774 / 0 / 0 | 12.48 / 14.755 / 1 / 1 | 12.767 / 14.724 / 2 / 2 | 960 / 960 / 896 |
| encoder | v26 | 20.905 / 32.254 / 180 / 180 | 19.829 / 25.759 / 180 / 180 | 19.765 / 27.309 / 180 / 180 | 1536 / 1536 / 1536 |
| encoder | fixed | 23.657 / 31.065 / 180 / 180 | 25.909 / 31.157 / 180 / 180 | 25.114 / 30.16 / 180 / 180 | 1536 / 1536 / 1536 |
| encoder | adaptive | 13.91 / 17.359 / 15 / 10 | 14.705 / 17.031 / 18 / 5 | 15.037 / 17.173 / 16 / 4 | 768 / 768 / 768 |

#### Original v2.6 mood ramp

| Pipeline | Mode | Trial 1 | Trial 2 | Trial 3 | Widths at 299 |
| --- | --- | --- | --- | --- | --- |
| display | v26 | 16.562 / 20.549 / 87 / 31 | 18.731 / 22.451 / 150 / 42 | 18.381 / 22.968 / 164 / 67 | 1536 / 1536 / 1536 |
| display | fixed | 16.949 / 20.591 / 100 / 31 | 19.927 / 24.473 / 160 / 47 | 18.726 / 22.758 / 156 / 43 | 1536 / 1536 / 1536 |
| display | adaptive | 11.758 / 14.048 / 0 / 0 | 11.806 / 14.817 / 0 / 0 | 11.8 / 14.735 / 1 / 1 | 1216 / 1216 / 1152 |
| pass | v26 | 21.049 / 27.116 / 180 / 180 | 22.061 / 28.597 / 180 / 180 | 23.172 / 27.523 / 180 / 180 | 1536 / 1536 / 1536 |
| pass | fixed | 22.103 / 29.265 / 180 / 180 | 22.19 / 27.022 / 180 / 180 | 23.242 / 27.575 / 180 / 180 | 1536 / 1536 / 1536 |
| pass | adaptive | 12.102 / 14.219 / 0 / 0 | 12.299 / 14.325 / 0 / 0 | 12.282 / 14.504 / 0 / 0 | 960 / 960 / 896 |
| encoder | v26 | 22.351 / 28.267 / 180 / 180 | 21.057 / 23.764 / 180 / 180 | 19.696 / 23.251 / 180 / 180 | 1536 / 1536 / 1536 |
| encoder | fixed | 22.08 / 26.333 / 180 / 180 | 20.056 / 23.825 / 180 / 180 | 24.133 / 28.54 / 180 / 180 | 1536 / 1536 / 1536 |
| encoder | adaptive | 14.496 / 17.708 / 15 / 4 | 14.197 / 16.537 / 8 / 3 | 14.279 / 16.838 / 11 / 6 | 832 / 768 / 768 |

#### Paced recording and visual checks

With up to three commands in flight, three adaptive and three fixed recording runs each wrote all 5,040 submitted frames. Packet gaps above 25 ms numbered 3, 2, 1 for adaptive and 67, 218, 113 for fixed. The adaptive runs regained full detail 9.067, 6.455 and 3.618 seconds after frame 540. All three held 1536×864 for frames 1440–5039. Intermittent overload with only one earlier command pending can still take time to trigger a cut. Full detail and uninterrupted 60 Hz presentation are not guaranteed.

- All 91 dark checks across 13 sizes gave exact zero RGB in all 4K pixels on both targets. The checks cover full LT, manual blackout and simulated Live Only silence. Another 26 lit frames checked recovery. Both targets matched v2.6 in fixed mode at nine sampled frames per fixture.
- The renderer retained the preceding feedback texture across size changes. The Ferrotide sky held its structure in matched frames. Fine stars soften at the floor. Suspension road lines still shimmer and the apparent water direction in Neon Orbital Cave remains ambiguous at high energy even with fixed detail.
- The local adaptive package keeps the 54 timing windows, longer runs, visual readbacks, clips and test harness separately from the combined build.

### Favorites and adaptive quality · 7cea43af

The combined playtest adds a 224-byte CPU-only favorites record. It preserves the stage and capture layouts, renderer quality policy and Metal source from the adaptive playtest. The timing tables above describe the first build. Blood check and lint completed with the two existing large-copy advisories. Fresh default and native suites each passed all 171 tests. The GameController mock, adaptive policy tests and AppKit gallery ran locally at 1080p and 4K for panel layout.

- At 30, 60 and 120 Hz the two-button shortcut admits a held A across recall and releases one impact. Tests exercise the reverse center order, early release, held directions, stale reconnect, blackouts, keyboard and pointer handoff, manual targets, replacement, removal, cancellation and Auto return.
- Fourteen launches of an instrumented main loop with a private preferences domain exercised the real storage and panel bridge. They include a mid-blend save while the live destination changed, recall after restart, removal, a missing energy field and a future version. Each unreadable record survived opening, leaving and cancellation across processes. Confirmed replacement changed only the selected record. The independent review also checked focus loss, disconnect and forced exit.
- Two 300-frame runs with simulated input and audio produced identical 420-byte frames and camera rates, one with Favorites closed and one showing the list, Replace and Remove. Replays used the same forced internal-size sequence through twelve reductions and restorations. The full 4K display and SDR recording targets matched by SHA-256 on every frame before encoding (600 comparisons). Panel and recording tests use separate processes. The offscreen renderer replays the stage output from the panel exercise.
- Both 4K H.264/AAC recordings wrote all 300 frames with zero reported drops. Open had 4 packet gaps above 25 ms (maximum 45 ms, p95 23.33 ms). Closed had 1 (maximum 33.33 ms, p95 21.67 ms). The three synthetic marker offsets were +5.04, +1.71, +3.37 ms open and +4.02, +9.02, +4.02 ms closed. H.264 is lossy. Five of 300 corresponding decoded frames matched by hash at 960×540, with a minimum PSNR of 41.22 dB over the sequence. The 45 ms gap occurred between frames 2 and 3 at startup. Its cause is unknown. The encoder replay ran without the panel. Opening Favorites during live recording still needs measurement. This serial test checks isolation. The paced recording measurements are separate.

### Pending living room checks

Use the physical Xbox controller, live music, M5 Mac mini and 98-inch TCL at 4K60 HDR. Assess the center-button grip with a held voice, full-screen presentation, EDR highlights and black levels, road shimmer, Cave water and perceived changes in detail. With labels off, record uncertain energy pairs by mood and stop in Jelly, Groove, Eclipse, Laser, Flux, Suspension and Pendulum. Compare manual and Auto on sparse drums and interrupted breakdowns, then inspect playback for pacing, sync and clean frames.

## v2.6.0 · Live controls and Auto-VJ

On Apple M4, the offscreen Metal probe passed all 1,035 settings, 506 directed endpoints and three Neon Tunnel reversals into Freefall. The frame-65 comparison with solo Neon Tunnel had zero mean RGB difference. Controller feedback on and off produced identical captures over 8,640 frames per run.

Across 1,840 adjacent energy comparisons at 192×108, every pair differed in motion. In 34 pairs the higher stop had equal or lower mean frame-to-frame pixel change. Confirm perceived direction from the couch with labels hidden, especially in quiet Jelly, Groove and Eclipse.

The stacked Ferrotide → Jelly test at 2.20× used 1536×864 internally and 3840×2160 output. Across three runs, 452 of 540 frames exceeded 16.67 ms. A separate run with the recording pass enabled exceeded it on 180 of 180 frames, without encoding. See the [v2.7 brief](../../docs/v2.7.0-brief.md) for the comparison plan.

---


## Signature worlds

The v2.5.0 candidate combines the 22-world set with Freefall as world 23. The original twelve shortcuts still select the same scenes. In the H panel, Freefall follows Groove. Press left from Tunnel to reach Freefall directly. It is available to Auto through the exploratory selection in all five moods.

### Reproduce on Apple Silicon

From the repository root with Blood and the macOS build tools installed, run these checks with the app closed. The last command runs the optional VM lane separately.

```sh
cd bloodrave
export BLOOD_NO_VERDICT_CACHE=1
blood check
blood test
blood test --engine native
blood lint
blood build -o ./bloodrave
codesign --verify --strict ./bloodrave
(cd native && xxd -i vj_shaders.metal | cmp - vj_shaders_inc.h)
clang -std=c23 -O2 -fobjc-arc native/tests/vj_feedback_probe.m \
  -framework Foundation -framework Metal -o /tmp/vj-feedback
/tmp/vj-feedback
blood test --engine vm
```

| Check on Apple M4 | Result |
|---|---|
| Default runner | 126 passed, zero skipped or refused |
| Explicit native runner | 126 passed, zero skipped or refused |
| Forced VM | 119 passed, zero failed, seven refused at the 67,108,864-byte cap |
| Build | Clean build reproduced the ad hoc signed executable. Lint retained the existing 116-byte VjInput copy advice. |
| Shader | The 243,483-byte Metal source appeared once in the executable. The generated header matched xxd byte for byte. |
| AppKit and input | Simulated buttons, all five mood shortcuts, all 23 world buttons, action targets, labels and bounds passed at 1080p and 4K. |

The same seven long tests reached the VM cap in the 22-world baseline. They cover passage and hand roll, quiet live input and the five-minute set, the five material worlds, world switching, Assist handoff, the live beat clock and the 1,800-frame Auto run. Each ran to completion in the native suite. The 420-byte VjFrame carries five mood weights. Freefall binds its articulated pose separately, only when either endpoint needs it.

### What the GPU checks cover

The embedded [Metal probe](tests/vj_feedback_probe.m) uses 192×108 offscreen textures with retained history, seeded particles, simulated HDR headroom of 3× and a separate SDR recording pass.

- **23 × 5 × 9.** The 1,035 settings passed 24,840 music and 24,840 pressure frames. The probe checked finite output, quiet recovery, Live Only silence, manual blackout and full LT. It also ran 7,360 drop frames and 10,350 matched tactile frames.
- **World changes.** All 506 directed transition endpoints passed. The largest mean absolute RGB difference from the matching solo endpoint was 0.0009 out of 255.
- **Freefall X.** Across 90 matched attack and hold checks, including all nine Club energy levels, no channel dimmed outside the glove and boot neighborhoods. At most 197 of 20,736 pixels lost more than 0.01 in a linear channel inside the neighborhoods.
- **Neon Tunnel reversal.** Start toward Disco Ball, reverse at frame 23 and retarget Freefall at zero coverage at frame 65. The initial combined build changed across repeats at frame 65. Keeping the four neon passage functions out of line fixed it. The regression draws the same frame through the ordinary Neon Tunnel pipeline with identical history and particles, then compares all 90 captured frames across three runs.

### Additional matched replays

These measurements used local scripted inputs and the same embedded shader. They are separate from the checked-in probe.

- All 462 directed changes among the first 22 worlds passed 55,440 retained frames including reversals. The 44 directed sweeps between Freefall and every other world passed 5,280 frames. Ten reversal and retarget sequences matched byte for byte over two 1,200-frame capture runs. The zero-weight Neon Tunnel frame matched the solo image in scene, simulated display and capture on three resets.
- Against the 22-world build, 227 RGB samples in 1,100 SDR frames differed by one code value. All other samples matched. Against standalone Freefall, 50 reset poses matched exactly in linear scene, simulated display and SDR capture. In 540 retained Freefall frames, two of 33,592,320 capture RGB samples differed by one code value. The largest linear scene difference was 0.0004883.
- All 1,150 paired capture images with the operator panel shown and hidden matched exactly. This checks recording pixels before encoding.

### Remaining checks

The earlier M4 performance study used 1536×864 internally with a 3840×2160 output. In a heavily loaded Ferrotide → Jelly blend, all 180 display samples and 120 of 180 recording samples exceeded 16.67 ms. A lower-load repeat still missed 53 display frames. These measurements predate the combined build. The projected edges reduce distant bridge shimmer, though the Suspension road can still shimmer. The [early echo limitation](#motion-and-input-evidence) also carries forward.

Test Xbox feel, live audio, encoded A/V sync, physical HDR, TV latency and five-minute presented frame pacing on the target M5 Mac mini and TCL display. Offscreen checks cannot establish those results.

## World-specific drops

The v2.4.0 build matches the audited candidate `6ff98278` byte for byte. It retains the v2.3.0 control logic and 416-byte stage frame. Run `./bloodrave/bloodrave` from the repository root. The [motion guide](../../DESIGN.md#what-moves-on-a) describes what moves first and what follows.

The local evidence directory is `bloodrave/.blood/previews/twelve-drops/`. Its README includes the time guide for `full.mp4` and `comparison.mp4`. In the comparison the tag is on the left and the candidate on the right. Inputs, camera, palette, mood and particle seeds match. Each world runs for eight seconds, first at 0.40× and again at 2.20×, with a quiet tap, four-beat snare build, full release and an off-center half charge released on the offbeat. These are silent 60 fps recording-shader renders with no interface. The original executable `adffb4f0` and both three-world packages are preserved.

### Motion and input evidence

- **Rebuild.** Blood check and both uncached test runs passed, 119/119 each on the default engine and with `--engine native`. Lint returned the existing large-copy advice for VjInput. A clean package copy rebuilt the playable byte for byte. The signature passed `codesign --verify --strict`. The 112,744-byte Metal source has SHA-256 prefix `30c4369a`. The generated header matched `xxd -i` and the executable contained one exact source copy. Native syntax, controller and private-preference AppKit probes passed. Controller coverage included a 14-button snapshot and 16 simulated buttons. AppKit exercised keyboard routing, practice, panels, cancellation and 1080p/4K bounds.
- **Controls.** A compiled Blood driver replayed 17 input sequences at 30, 60 and 120 Hz with synthetic features. It checked Space, mouse, panel, Guide, A, automatic hits, no clock, rapid taps, cancellation, disconnect, both trigger release orders and stacked controls. Rested tap, half and full strength were 1.00, 1.33 and 1.60 rounded. The rapid fixture reached 0.632. Ordinary on-beat releases had one smaller echo after 15, 30 or 60 frames respectively at 120 BPM. Controls and recording still use the same Blood input and cue paths.
- **Early echo limitation.** At 120 BPM, releasing about 17–50 ms before the beat can merge the echo into the initial stroke. Blood consumes the beat immediately while the primary is still strong. At 60 Hz, releases one or two frames early had no second increase in the envelope. Three frames early produced a small rise at +50 ms, before the main movement had peaked. This carried over from v2.3.0. No delayed input, extra cue or replacement echo was added.
- **Retained history.** The Metal probe exercised 10,368 music frames and 10,368 pressure frames across 12 worlds × 4 moods × 9 stops at 192×108. It checked quiet recovery, silence, active controls, finite HDR history, display headroom 3 and exact black in scene, display and capture. The sustained X test finished at 1.03–1.07× the early HDR mean across the three sample rates. The probe also passed 800 moving frames, 3,072 drop frames and 4,320 matched face-button frames.
- **Local motion.** With particles off, RT held, 0.40× energy and identical camera, light and impact fields, the probe compared the active scene pipeline against the common one. Across all worlds, minimum mean block differences out of 255 were 1.479 on hold, 0.157 at tap onset, 9.806 at full peak and 2.057 on the echo. This isolates the extra scene treatment. All 144 incoming endpoint comparisons stayed within 0.0006 mean RGB units of the corresponding solo pose.
- **Matches.** All 2,880 approved Tunnel, Jelly and Laser frames matched the frozen checkpoint byte for byte at 192×108. A further 1,152 idle, isolated B/X/Y, trigger, stick and snare-build frames matched v2.3.0. In a separate fixed-camera replay, 72 cases covered every world at both energy extremes with tap, half and full releases. We inspected the first eight frames, echo and recovery. On the release frame at least 2.08% of sampled pixels changed local normalized contrast against the tag. The worst mean RGB difference at +72 frames was 0.668/255, falling to 0.049 by +95. Feedback can retain light after movement ends.
- **Transitions.** Twenty pairs in both directions at three release positions yielded 120 transitions. The releases occurred at blend weights 0.105, 0.388 and 0.885. The middle group crossed halfway before the echo. Forcing all impact fields to their resting values from +72 frames produced byte-identical output over the 15,840-frame replay. No new release fired during the crossing.
- **Assist, combinations and blackout.** All four Assist settings supplied identical 416-byte stage payloads over 200 frames in each of 12 stacked morphs. The recording shader was evaluated directly. A further 11,232 rendered frames covered full LT, manual dimming, overlapping inputs, both trigger release orders, no clock, rapid taps, cancellation, disconnect and automatic hits. Strobe remained off. The 1,572 frames at or above the 0.999 blackout threshold had zero RGB in retained history, display and recording shader.
- **Video verification.** Both H.264 files decoded without errors. Each contains 11,520 frames over 192 seconds and no audio track. The full view is 1280×720, the comparison 2560×720. At each of the 72 releases, normalized local contrast changed against the tag in at least 0.75% of sampled pixels. The measure counts samples where the sum of absolute horizontal and vertical contrast differences exceeds 0.12. This checks for changes in image structure. Legibility and perceived impact still require a couch test.

### GPU timing on the M4

Each cell gives **median milliseconds / p95 milliseconds / frames over 16.67 ms**. The arrow compares tagged v2.3.0 with the candidate. The offscreen harness alternates which build renders first on every frame and maintains separate histories. Per case it feeds both arms 16 warmup and 80 measured frames from the same compiled Blood stream, at 1280×720 internal and output resolution, 2.20× energy and 120 BPM. Metal command-buffer times include particle update, scene, particles and the floating-point display composite. They exclude the encoder, recording composite, UI, display and input latency. Release and morph samples start at the hit and include its echo and recovery. The stack combines a palette change, B/X/Y, both sticks, LT opening and RT held through release.

The two resting pipelines remain available. A moving subject selects one of four groups by world ID modulo four. A transition selects the unordered pair of groups, then restores the original world order before blending. Each endpoint has three possible distance fields in the active march. The same 48-step limit, textures, particle counts, resolution and render passes remain. This trades initialization time for less GPU work during play.

| World | Idle | Charging | Release | Stacked |
| --- | --- | --- | --- | --- |
| Tunnel | 4.27 / 4.444 / 0 → 4.29 / 4.397 / 0 | 4.339 / 5.317 / 0 → 3.836 / 4.609 / 0 | 4.337 / 4.586 / 0 → 3.711 / 4.368 / 0 | 6.539 / 7.527 / 0 → 4.29 / 4.63 / 0 |
| Fractal | 5.262 / 5.458 / 0 → 5.272 / 5.643 / 0 | 4.92 / 5.628 / 0 → 4.271 / 4.559 / 0 | 5.188 / 5.636 / 0 → 4.575 / 5.343 / 0 | 7.395 / 8.446 / 0 → 5.181 / 5.925 / 0 |
| Lattice | 3.095 / 3.213 / 0 → 3.098 / 3.223 / 0 | 3.151 / 3.222 / 0 → 2.687 / 2.817 / 0 | 3.075 / 3.207 / 0 → 2.657 / 3.125 / 0 | 4.779 / 5.43 / 0 → 2.98 / 3.276 / 0 |
| Vortex | 4.235 / 4.443 / 0 → 4.237 / 5.197 / 0 | 4.113 / 4.401 / 0 → 3.625 / 3.993 / 0 | 4.232 / 4.449 / 0 → 3.704 / 4.226 / 0 | 6.415 / 7.211 / 0 → 4.216 / 4.768 / 0 |
| Jelly | 6.854 / 6.966 / 0 → 6.866 / 7.939 / 0 | 7.363 / 8.369 / 0 → 6.854 / 7.119 / 0 | 6.724 / 7.285 / 0 → 6.258 / 7.108 / 0 | 8.609 / 9.37 / 0 → 6.544 / 7.572 / 0 |
| Coral | 5.096 / 5.735 / 0 → 5.171 / 5.759 / 0 | 4.17 / 4.862 / 0 → 3.716 / 4.459 / 0 | 5.079 / 5.762 / 0 → 4.902 / 5.781 / 0 | 7.462 / 8.746 / 0 → 5.788 / 6.465 / 0 |
| Nebula | 3.472 / 3.898 / 0 → 3.512 / 3.983 / 0 | 3.143 / 3.632 / 0 → 2.954 / 3.367 / 0 | 3.297 / 3.763 / 0 → 2.983 / 3.441 / 0 | 4.803 / 5.636 / 0 → 3.214 / 3.885 / 0 |
| Mycelia | 5.859 / 6.42 / 0 → 5.809 / 6.846 / 0 | 5.731 / 6.69 / 0 → 5.728 / 6.497 / 0 | 5.669 / 6.476 / 0 → 5.558 / 6.266 / 0 | 8.12 / 8.994 / 0 → 5.785 / 6.397 / 0 |
| Laser | 4.213 / 4.846 / 0 → 4.145 / 4.616 / 0 | 4.402 / 4.962 / 0 → 4.143 / 4.564 / 0 | 4.216 / 4.539 / 0 → 3.998 / 4.604 / 0 | 6.438 / 7.325 / 0 → 4.404 / 5.13 / 0 |
| Circuit | 3.879 / 4.096 / 0 → 3.884 / 4.47 / 0 | 3.758 / 3.842 / 0 → 3.407 / 3.471 / 0 | 3.896 / 4.371 / 0 → 3.589 / 4.216 / 0 | 6.251 / 7.049 / 0 → 4.054 / 4.58 / 0 |
| Flux | 4.7 / 5.185 / 0 → 4.716 / 5.185 / 0 | 4.048 / 4.55 / 0 → 3.731 / 4.265 / 0 | 4.64 / 5.751 / 0 → 4.465 / 5.607 / 0 | 6.825 / 8.994 / 0 → 5.084 / 6.584 / 0 |
| Eclipse | 3.982 / 4.59 / 0 → 3.989 / 4.536 / 0 | 4.236 / 4.831 / 0 → 3.978 / 4.485 / 0 | 3.923 / 4.259 / 0 → 3.644 / 4.06 / 0 | 5.353 / 6.482 / 0 → 3.788 / 4.414 / 0 |

| Additional case | v2.3.0 | Candidate |
| --- | --- | --- |
| Jelly with RT held | 8.392 / 9.409 / 0 | 8.077 / 9.012 / 0 |
| Jelly releasing A with RT held | 8.984 / 10.369 / 0 | 6.379 / 7.881 / 0 |
| Tunnel → Fractal | 9.807 / 11.452 / 0 | 9.201 / 10.612 / 0 |
| Fractal → Lattice | 7.772 / 8.602 / 0 | 7.286 / 8.245 / 0 |
| Lattice → Vortex | 6.562 / 7.48 / 0 | 6.435 / 7.191 / 0 |
| Vortex → Jelly | 10.01 / 11.686 / 0 | 9.943 / 11.597 / 0 |
| Jelly → Coral | 15.041 / 17.154 / 7 | 15.061 / 17.054 / 11 |
| Coral → Nebula | 9.446 / 10.58 / 0 | 9.129 / 11.041 / 0 |
| Nebula → Mycelia | 9.391 / 10.289 / 0 | 9.638 / 10.409 / 0 |
| Mycelia → Laser | 9.214 / 10.274 / 0 | 9.401 / 10.403 / 0 |
| Laser → Circuit | 6.9 / 7.725 / 0 | 6.856 / 7.68 / 0 |
| Circuit → Flux | 9.27 / 10.25 / 0 | 9.625 / 10.905 / 0 |
| Flux → Eclipse | 9.504 / 10.546 / 0 | 9.699 / 10.976 / 0 |
| Eclipse → Tunnel | 7.525 / 8.339 / 0 | 7.184 / 7.918 / 0 |
| Fractal → Tunnel | 10.067 / 11.395 / 0 | 9.376 / 10.646 / 0 |
| Circuit → Laser | 6.95 / 7.831 / 0 | 7.062 / 8.076 / 0 |
| Jelly → Coral with RT | 18.235 / 20.424 / 60 | 15.428 / 17.122 / 10 |
| Coral → Jelly with RT | 18.199 / 21.327 / 77 | 15.814 / 18.561 / 27 |

Across the twelve worlds, median changes in per-world median time were +0.2% idle, −8.6% during charge, −7.5% during release and −30.8% stacked. All solo cases stayed under 16.67 ms on both arms of this sweep. An early Flux experiment added a positive bias to its distance field, removing some surface intersections and extending the march. Charging then took 6.548 ms versus 3.980 ms on the tag. Compressing the coordinates instead preserved the surfaces and brought the measured pair to 3.731 ms versus 4.048 ms on the tag.

### Repeat checks

Two more passes repeated ten selected cases in different orders, with the video encoder and decoder closed. The following table pools **240 measured frames per arm** including the initial 80. Each timing cell is median / p95 in ms / frames over 16.67 ms.

| Case | v2.3.0 | Candidate | Median change |
| --- | --- | --- | --- |
| Flux charge | 4.504 / 5.519 / 0 | 4.137 / 4.921 / 0 | -8.15% |
| Jelly release with RT | 9.591 / 10.923 / 0 | 7.122 / 8.74 / 0 | -25.74% |
| Tunnel → Fractal | 10.55 / 11.752 / 0 | 9.976 / 11.236 / 0 | -5.44% |
| Jelly → Coral | 15.976 / 18.738 / 90 | 16.021 / 18.79 / 94 | 0.28% |
| Nebula → Mycelia | 10.406 / 12.63 / 0 | 10.506 / 12.873 / 0 | 0.97% |
| Mycelia → Laser | 10.036 / 12.051 / 0 | 10.339 / 12.261 / 0 | 3.02% |
| Circuit → Flux | 9.833 / 11.776 / 0 | 10.124 / 12.479 / 0 | 2.96% |
| Flux → Eclipse | 9.881 / 11.976 / 0 | 10.177 / 12.647 / 0 | 2.99% |
| Jelly → Coral with RT | 19.218 / 22.309 / 204 | 16.19 / 18.724 / 84 | -15.76% |
| Coral → Jelly with RT | 19.251 / 23.039 / 237 | 16.806 / 19.732 / 129 | -12.7% |

The main remaining cost is marching Jelly and Coral together. Trigger overlap benefits from the smaller set of fields, but neither version reliably fits one frame during this transition. The smaller increases on some other morphs occur while both endpoints evaluate their new shape changes. In Circuit and Flux, the moving contact and twin crests are evaluated inside each sample. The repeated Circuit → Flux, Flux → Eclipse, Nebula → Mycelia and Mycelia → Laser rows all stayed below 16.67 ms. No sampling or quality settings were reduced.

An additional pair of passes overlapped CPU video decoding at the start. The separate mixed-load results in `results/mixed-combined.csv` include those repeats and the initial 80 samples. With RT held through Jelly → Coral, 196 of 240 tag frames and 129 candidate frames exceeded budget in that set. In the reverse direction the counts were 233 and 146.

**Pipeline setup only.** In disposable app builds with fresh shader entry names, timing from device creation through all pipeline setup rose from 0.842 to 3.620 seconds. The candidate prepares 20 scene variants up front. Cached repeats took 8.6–8.8 ms on the tag and 10.3–10.5 ms on the candidate. The timing run disabled audio startup and exited before showing a window. It did not clear system caches.

**Remaining checks.** Judge how the center spray and the Eclipse shadow read from the couch. Peak attenuation for the nine new center sprays can reach 92% before the additional mask on Eclipse. The bloom path is unchanged. Physical Xbox response, real music, live capture playback and sync, a user-visible cold launch, and five-minute M5/TCL 4K60 HDR pacing remain unverified for this candidate.

---

## v2.3.0 release

The release executable matched the final Assist playtest byte for byte (`adffb4f01d22e4c4ecbc42ccda6d2b7a614ea463f980a127c62859e846bf7f8c`). The guide stayed separate from stage output in 77,760 simulated frames against the joystick build. At 30, 60 and 120 Hz, the independent replay retained 3,220 cues during unrelated taps and accepted gradual X/Y + RT releases within 100 ms of target pressure.

In the trigger preview's matched 720p M4 trial, 25 of 960 held-RT samples exceeded 16.67 ms, all in Jelly. Its p95 was 20.15 ms against 16.21 ms before trigger changes. These are offscreen GPU measurements. Later joystick and Assist changes kept that shader. Physical TV pacing, live trigger timing and recording sync still need verification. Historical measurements below refer to the builds named in each section.

## 1. Build, ABI, Shader Embedding & Unit Tests (Verified on Host)

| Check | Command | Result |
| --- | --- | --- |
| Blood typecheck | `cd bloodrave && blood check` | `ok: check` |
| Blood unit tests | From `bloodrave`, run `BLOOD_NO_VERDICT_CACHE=1 blood test --engine native` and `BLOOD_NO_VERDICT_CACHE=1 blood test` | 119 executed, 119 passed and 0 skipped on each run. See the separate VM results below. |
| Blood lint | `cd bloodrave && blood lint` | 1 advisory: `large_copy_struct` on `bloodrave.VjInput` (`@derive(Copy)`, 116 B vs 64 B limit); 0 errors |
| Blood build | `cd bloodrave && blood build` | `ok: built bloodrave.main -> bloodrave`. The arm64 executable passed `codesign --verify --strict` and contained exactly one copy of the complete current Metal source. |
| Native ObjC/C compile | `clang -std=c23 -fobjc-arc -O2 -Wall -Wextra -Inative -fsyntax-only native/vj_gamepad.m native/vj_metal.m native/vj_audio.m native/vj_recorder.m` | Exit 0, 0 warnings, 0 errors |
| Embedded Metal source | `wc -c vj_shaders.metal && shasum -a 256 vj_shaders.metal` in `bloodrave/native` | The source embedded in `vj_shaders_inc.h` is **97,447 bytes** with SHA-256 `0612510a693a7cc70f75574e3bbd8ea969161552e17a84872ea4710f809d9676`. |
| Generated header | `xxd -i vj_shaders.metal \| cmp - vj_shaders_inc.h` in `bloodrave/native` | Exact byte equality of the generated header text. The header SHA-256 is `3914209bcb5f855d37f3b821eaec6dd13b6e31d1bb4c75fedd615abdbfd748eb`. |

### Verified C/Blood/Metal ABI Layout

Compiled against `bloodrave/native/vj_abi.h` (with `_Static_assert` guards):

- `sizeof(VjAudioFrame) = 48`
- `sizeof(VjInput) = 116`:
  - `flags @ 60`, `lx @ 64`, `ly @ 68`, `rx @ 72`, `ry @ 76`, `lt @ 80`, `rt @ 84`
  - Input flags 20–28 carry Learn, Assist, previous, next, accept, leave, capturing, invited and practice synth. Bits 29–31 request settings and row movement.
  - `held @ 88`, `pressed @ 92`, `released @ 96`, `connected @ 100`, `mood_request @ 104`, `key_faces @ 108`, `modifiers @ 112`
- `sizeof(VjFrame) = 416`:
  - `cam_roll @ 84`, `blackout @ 108`, `intensity @ 168`, `fx_flags @ 316`
  - `zoom @ 320`, `bloom_gain @ 324`, `particle_accent @ 328`, `invert_pulse @ 332`, `mood_weights[4] @ 336`
  - Five appended floats hold `drop_direction @ 352`, `drop_reveal @ 356`, `drop_overdrive @ 360`, `drop_age @ 364` and `drop_scale @ 368`. The `u32 burst_palette @ 372` uses 1–8 for a wave or zero to disable it. C asserts all six offsets and Metal asserts the size.
  - The prototype appends `squeeze @ 376`, `surface @ 380`, `coat @ 384`, `surface_age @ 388`, `scatter_age @ 392` and `coat_age @ 396`. X uses the existing particle accent.
- Pressure adds gravity, rebound, pump and clock time at offsets 400–412.
- The original 76-byte `VjCue` (84 bytes in the v2.6 preview with the control label and value appended) travels from Blood to AppKit via `vj_present_cue`. C checks `progress @ 16`, `confirmed @ 32` and `beats @ 48`. It never enters Metal.

### Implemented Control & Display Safeguards (Code Verified)

- **Raw gamepad boundary (`vj_gamepad.m`):** Clamps sticks to `[-1, 1]` and triggers to `[0, 1]` with **no native dead zone** (Blood owns the single 15% radial dead zone and 0.02 trigger floor, preventing double-thresholding), exposes bits `0..15` (`VJ_BTN_A..VJ_BTN_GUIDE`), and contains zero legacy mapped scene/drop/palette/scroll/roll/blackout writes.
  - On disconnect: axes/triggers/held/pressed/connected zeroed; discard buffered edges and cancel active holds.
  - On direct controller swap (S2): emits one `connected=0` frame releasing previous holds before adopting the new controller with `justConnected`.
  - On reconnect: `justConnected` adopts current `held` without firing stale `pressed` edges (suppresses stale voices and L3 recenter).
  - **OS-reserved buttons:** `Share` (`GCInputButtonShare`, macOS 12+) and `Guide` (`buttonHome`, macOS 11+) may be intercepted by macOS System Settings; reachable fallbacks remain settings → Invert once and `A` (drop).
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

### X lighting · 88395ed9

The December 29 regular build at 03:31:35 CST matches the [approved playtest](../../docs/performance-tests.md) byte for byte. SHA-256 is `88395ed91e88be6cb69daa9867aa1423f44a69fefa72844f306557ef98d0df60`. The signed executable embeds the 92,415-byte Metal source once. The generated header matches `xxd -i`. The local preview and previous build are under `.blood/previews/tactile/x-light/` and `checkpoint-7e773777/` in the bloodrave folder. The regular package passed `blood check` and 95 uncached tests. The isolated preview also passed 95 native tests, 59 focused VM tests, the GameController snapshot and the AppKit probe in isolated preferences.

X lights the Jelly bell and tendrils, Tunnel ribs and short Laser shafts. [The probe](tests/vj_feedback_probe.m) checks for local light and shadows in those worlds and still requires strictly additive trails in the other nine. All 432 settings passed. A further 1,080 frames across 12 directed transitions with retained history, retaps and release produced finite light and exact blackout in the scene, display and recording textures. With X off, 6,480 matched BGRA8 frames across all worlds and A, B and Y sequences matched the prior build at 320×180.

The following Club replay at 2.20× used synthetic 60 Hz audio features and inputs at 640×360. Values are mean absolute RGB changes from an identical X-off frame, out of 255. Tap lasted one input frame. Hold is a separate trial averaged over frames +13 through +57. The three X-off HDR histories matched the earlier shader exactly. The side-by-side clips use different camera poses and audio inputs.

| World | Tap first frame, 7e773777 → 88395ed9 | Hold, 7e773777 → 88395ed9 |
|---|---:|---:|
| Jelly | 0.70 → 12.38 | 1.10 → 8.02 |
| Tunnel | 0.62 → 28.69 | 1.84 → 21.45 |
| Laser | 1.19 → 20.08 | 2.61 → 12.40 |

Alternating M4 offscreen trials at 1280×720 with simulated 3× display headroom used 16 warmup and 80 measured frames per shader, world and condition across the three lighting worlds. GPU means rose from 4.96 to 5.16 ms idle, 5.14 to 5.52 ms holding X and 5.39 to 5.83 ms with all four voices. This shared-machine sample excludes presentation and recording. Physical pad feel, live audio and M5/TCL latency remain untested.

### Earlier X trails · 7e773777

The December 29 build at 03:01:25 CST has SHA-256 `7e77377706318b14006f10f5b05577f083fdfe106d14d98568cd46c4816b4f2d`. The earlier local prototypes are under `bloodrave/.blood/previews/tactile/checkpoint-664754a1/` and `checkpoint-518aff19/`. The latter was the intermediate X study. That shader introduced soft tapered wakes. The frame and input layouts, controls, haptic routing, recording path and camera are unchanged from `664754a1`.

**Host tests** — Both uncached native and default runs passed 95/95. The focused VM run passed 59/59. The full VM passed 91 with the same four 64 MiB refusals listed below. The GameController snapshot and 16-bit queue fixtures passed. The AppKit probe passed keyboard events and 1080p/4K layouts in isolated preferences. Commands are in the following sections.

**Metal state** — On each step, bind the previous HDR image at compute texture 0. The same buffer holds 16,384 original seeds and 1,024 initially empty X slots. Dispatch 17,408 threads, draw the 16,384 base points as before, then draw the tail starting at vertex 16,384 with `particle_vs` and `wake_fs` only during an active X envelope outside full blackout. Both use the same additive HDR encoder. Birth samples a nearby bright contour and its normalized color. Black or invalid history falls back to mood color. Existing points advance independently of retaps and world changes. No X force, dimmer or feedback coefficient acts on the base scene.

The settled hold level of 0.66 exceeds the 0.65 emission cutoff. A 0.43 s linear release leaves at least 279.5 ms for the last birth. The maximum lifetime is 273 ms. Blood sends Metal the same elapsed time it uses for the envelope, capped at 50 ms. The new Blood test exercises 50, 100 and 250 ms hitches on tap and hold release. Normal releases dissolve. Focus loss, disconnect and blackout immediately empty the pool. A black frame also clears the retained image.

**Matched replay** — The [embedded probe](tests/vj_feedback_probe.m) compared 4,320 tactile frames at 192×108 over 432 settings. It warms X over the same frozen emitter for 17 steps before the held comparison, then restores the original base seeds. All 864 X attack and hold comparisons only added light. Between 437 and 1,705 of 20,736 pixels gained more than 0.01 in any linear channel per comparison. Minimum mean RGB changes out of 255 were 0.185 on attack and 0.301 on hold. The locality check replaces the previous full-frame X brightness threshold. The A, B and Y thresholds are unchanged. A separate scripted replay compared 6,480 raw BGRA frames with `664754a1` at 320×180. Across 12 worlds, two energy levels and three source sequences for each of A, B and Y, all 30 sampled frames per sequence including idle matched byte for byte.

The retained probe also passed 800 moving frames, 3,072 drop frames, 528 isolated frames and 10,368 music frames including morphs and full blackout. The X sequence tested cold and cleared history, invalid channels, retaps, a world change, cancellation, blackout, return and a clamped release hitch. It checked that surviving points kept their age progression, path and pigment. A cleared texture simulates resize. This does not measure a physical screen switch.

| Simulated rate | Hold length | Mean live trails | Peak including retaps | Last vs early second, summed HDR |
|---|---:|---:|---:|---:|
| 30 Hz | 3 s | 63.6 | 287 | 1.089× |
| 60 Hz | 30 s | 64.6 | 433 | 1.071× |
| 120 Hz | 3 s | 66.7 | 431 | 1.065× |

**GPU timing** — Each trial alternated old and new command buffers at 1280×720 internal and output resolution with retained history, simulated 3× display headroom and a loud Club build. Per condition and shader, 12 worlds contributed 16 warmups and 80 measured frames each. Stacked means A, B, X and Y held together. Values are GPU mean / p95 in ms, excluding AppKit, capture and presentation.

| Trial and input | Playtested 664754a1 | X revision 7e773777 |
|---|---:|---:|
| First, idle | 4.484 / 6.994 | 4.425 / 7.416 |
| First, X | 4.506 / 7.087 | 4.491 / 7.233 |
| First, stacked | 5.096 / 8.496 | 4.981 / 8.599 |
| Repeat, idle | 4.765 / 8.490 | 4.712 / 8.421 |
| Repeat, X | 5.260 / 7.808 | 5.224 / 7.785 |
| Repeat, stacked | 8.637 / 17.484 | 8.480 / 16.721 |

In the repeat, 60 old and 50 new stacked samples exceeded 16.67 ms. Several Blood Rave processes were visible after this run. The cause of the variation is unconfirmed. These offscreen measurements cannot establish sustained 4K60 performance. Physical Xbox feel and vibration, live music, encoded recorder sync, TV latency and M5/TCL pacing remain untested on this revision.

**[Playback guide](../../docs/performance-tests.md)** — Both local previews use scripted audio features and input. They decoded completely with no overlay or audio track. `x-flow/x-off-on.mp4` contains 660 frames at 1240×540, SHA-256 `5b6e6c5aa5770c591807a81faa1c9fd4addf9980269f378649e78a9743446f51`. `x-flow/x-old-new.mp4` contains 1,980 frames at 1920×540, SHA-256 `08a78094edf1835238a5a3be05641506e3e16d062eb90e793382173845b125b5`. The source frames in each pair matched for the full half second before X.

### Historical tactile controller prototype · 664754a1

Local build `bloodrave/bloodrave` from December 29 at 00:26:46 CST has SHA-256 `664754a10daa154bc1cdc3b2f96308575186cb4d8a36574f184b6cfa741ce62b`. The preserved local v2.3.0 executable, sources and checksum manifest are under `bloodrave/.blood/previews/tactile/baseline/`. The reference executable starts with `7f7c1322`. The analyzer remains `a23be702`.

With the verdict cache disabled, the forced VM passed 90 tests and refused the same four long fixtures as the v2.3.0 baseline at its 64 MiB cap (T22, T26, live beat clock and 1,800-frame Auto). No assertions failed. The focused VM command passed all 58 tests. The native and default runners each passed all 94.

```sh
cd bloodrave
BLOOD_NO_VERDICT_CACHE=1 blood test --engine vm -k tactile -k performance -k practice -k assist
cd native
clang -O2 -Wall -Wextra -std=c23 -fobjc-arc -framework Foundation -framework GameController \
  -framework CoreHaptics tests/vj_gamepad_probe.m -o /tmp/vj-pad
/tmp/vj-pad
clang -O2 -Wall -Wextra -std=c23 -fobjc-arc -framework Foundation -framework Metal \
  tests/vj_feedback_probe.m -o /tmp/vj-feedback
/tmp/vj-feedback
```

The [controller probe](tests/vj_gamepad_probe.m) delivered complete subframe taps through the 14 buttons available on a writable GameController snapshot, including all four D-pad directions. An independent queue fixture exercised all 16 bit positions, release then re-press, multiple taps, modifier order, reset and overflow. It does not test OS delivery of Share or Guide. [Blood fixtures](../tactile_test.blood) exercised the 450 ms hold boundary, late shortcuts, settings navigation, energy, combination timing, reconnect, cancellation and keyboard equivalents. The AppKit probe below passed at both 1080p and 4K with isolated preferences, including controls, settings, changing labels, pass-through hit testing, fade and blackout.

The embedded Metal probe drew 4,320 additional matched frames across 12 worlds × 4 moods × 9 energy levels at 192×108. Each case seeded a loud build, saved history and all 16,384 particles, then restored those inputs before each comparison. Minimum mean absolute RGB differences from the matching hands-off BGRA8 capture, measured in code values out of 255, follow.

| Gesture | A | B | X | Y |
|---|---:|---:|---:|---:|
| First press | 29.059 | 17.798 | 28.071 | 11.301 |
| Held | 24.378 | 9.510 | 17.517 | 10.704 |

The smallest separation between any pair of first presses was 21.293. These are pixel differences. Check recognition on a couch separately. The 10,368 retained music frames also exercised the full stack into blackout and a simultaneous world and mood change. The linear scene and simulated 3× display remained finite and all three render targets were exactly black when required. The existing 800 moving, 3,072 drop and 528 isolated frames passed.

**Review retest.** The first prototype `3ea0708f` is saved under `checkpoint-3ea0708f/`. A new regression failed there when a held input fired again one frame after skipping a lesson. Skip, repeat and exit now cancel all four held voices on the pad and keyboard. The fixture verifies eight quiet frames followed by a new press.

A now refracts the compressed scene into a narrowing waist with two lit folds. Averaging the Metal probe captures over a 12×9 grid before differencing gave minimum changes of 19.252 on press and 16.221 while held across all 432 cases. In a separate replay of the audit fixture with loud simulated audio in Club at 2.20×, the 320×180 capture was averaged over 20×9 blocks. At eight frames after pressing A the RGB change from the same frame without A exceeded the mean eight-frame motion of the hands-off scene in all 12 worlds, up from three in the first prototype. Tunnel measured 32.5 vs 19.1, Jelly 33.1 vs 7.9 and Laser 36.0 vs 19.3. See the local `loud.txt` and two matched contact sheets for the underlying comparisons.

**Preview and isolation.** [Playback guide](../../docs/performance-tests.md). The revised silent `four-voices-v2.mp4` is a 33 s H.264 grid of four 640×360 offscreen recording targets at 60 Hz. All 1,980 output frames decoded cleanly. SHA-256 is `fbdfdb96be6db693bffec9c0e4918ce92c2f4694c351b156b3a25a4a6e1b871f`. The six A sequences changed. All 18 B, X and Y sequences matched the first prototype byte for byte in BGRA before encoding. The earlier `four-voices.mp4` is preserved with SHA-256 `dd7d1dc8e84a279b7257c8025855758f72c210cf3bb72f0ac5f09908488786f6`. Temporary scripted Blood replays with both feedback options on and both off produced the identical 7,920 400-byte stage frames used by the preview, SHA-256 `2a06b4327e368a4139566ef698851ec853861cec9915fe6af40fb5727a85c6b1`. Only the CPU cue reaches the AppKit views and feedback handler. Live recording sync remains a separate hardware check.

**M4 GPU cost.** Alternating command buffers compared v2.3.0 and prototype shaders, each drawing at 1280×720 internally and at output, with compute, 16,384 particles, retained feedback and one simulated 3× display. For each shader and condition, each world had 16 warmup frames and 80 measured frames, 960 measured in total. The first condition uses the same loud inputs with no held voices. The second compares a four-beat A charge segment in both builds, adding B, X and Y on the prototype. These GPU durations exclude AppKit, capture and presentation.

| Condition | v2.3.0 mean / p95 | Prototype mean / p95 |
|---|---:|---:|
| Hands off | 4.335 / 7.006 ms | 4.624 / 7.369 ms |
| A vs A+B+X+Y | 4.325 / 7.235 ms | 4.785 / 7.854 ms |

Physical Xbox feel, controller-local haptics, TV latency, live sound, capture sync and M5/TCL 4K60 pacing remain unmeasured for this build.

### Historical v2.3.0 Expressive Performance · Timing and test runners

The local executable built at 23:34:24 CST on December 28, 2026 has SHA-256 `7f7c13226f674a234aba51ee8ca94a67615aded1d17f655389d19a348b23174f`. The v2.2.0 reference executable begins `6747592c` and its Metal source begins `8144e559`. The analyzer is unchanged at `a23be702`.

All runs below disabled the verdict cache. The default command is separate from forcing the VM.

| Command from bloodrave | v2.2.0 | Candidate |
|---|---:|---:|
| `blood test --engine native` | 38/38 passed | 82/82 passed |
| `blood test` | 38/38 passed | 82/82 passed |
| `blood test --engine vm` | 34 passed, 4 refused | 78 passed, 4 refused |
| `blood test --engine vm -k performance -k assist -k practice` | — | 44/44 passed |

Both full VM runs ended with exit 2 and zero failed assertions. Each of the four individual retries with `BLOOD_NO_VERDICT_CACHE=1 BLOOD_TEST_COHORT=0 blood test --engine vm -k '<test name>'` also returned exit 2 on both the clean v2.2.0 archive and this candidate. Each picked one test and refused it. The eight isolated runs produced matching diagnostics across revisions. The four original fixtures retain their full durations and assertions.

```text
refused bloodrave.T22 quiet live, RMS-only probe, high-only input, 6.5s Auto fallback, Live Only silence, and 5-min sets: VM byte cap spent (67108864)
refused bloodrave.T26 world switches via key 2, arrow, X+RB, and Auto stay finite with valid scene/mood/blackout: VM byte cap spent (67108864)
refused bloodrave.music live beat clock at 100, 120, 128 and 140 BPM: VM byte cap spent (67108864)
refused bloodrave.perpetual auto-VJ runs 1800 frames with zero heap allocations and morphs scenes automatically: VM byte cap spent (67108864)
```

The [performance fixtures](../performance_test.blood) exercise 100, 120, 128 and 140 BPM, phase wrap, lost lock, the two-second fallback, tempo changes, mixed sources and all eight combinations of trigger and color gestures. Press and release appear on the same simulation step that receives their edges. A rested tap exported 1.00 and a full release 1.60. Sixteen once-per-beat taps stayed at 1.00. Quarter-beat taps reached 0.63. Resting or charging four beats restored full impact. The timing test with a simulated 16 ms tracker lag shows that an early 40 ms release can land in the taper while a late 40 ms release gets full emphasis. Neither is deferred.

A temporary compiled Blood replay on M4 measured from a timestamp inside a mutable input callback immediately before `apply_input` to entry into the native frame callback. Across 17,280 frames the median was 0.166 µs and p95 was 0.416 µs. For the 228 impact frames they were 0.167 and 0.459 µs. This microbenchmark uses precomputed metrics and a scripted camera. Polling, live analysis, AppKit, GPU work, presentation, controller and display latency are excluded.

### Practice, cues and capture isolation

The first review of `c72970bb` found that lesson navigation treated LT as stale. In a simulated skip, blackout fell to 0.733 on the first frame with LT still fully down. The first correction (`ec03277e`) changed only `practice.blood` and its tests. Simulated skip, repeat, exit and focus loss now retain both 60% and full LT. At full pressure the frame stays above the shader’s 0.999 threshold for exact black. Releasing a cancelled A hold fires no drop. RT needs a fresh squeeze. Focus loss and disconnect keep the lesson open, stop a demo, clear a pending Reveal and allow a fresh keyboard press to continue. A reconnected pad retains its neutral guard.

CPU and GPU timing, retained history, contrast and the matched performance clip come from the original `c72970bb` review. The current feedback build updates practice and the AppKit renderer. The unchanged 64-byte display record now uses `confirmed` for a response code and `progress` for lesson charge or the signed assist input offset in seconds. The updated message constants live in `vj_abi.h`. The stage ABI, analyzer, Metal shader and host remain unchanged.

Replaying the compiled scripts on `dfa975e3` matched all 17,280 assist stage frames and all 2,160 original practice stage frames byte for byte. The local cue stream changed as intended. The practice and retry previews were rendered anew. Their stage and cue streams were checked against the final sources.

On `dfa975e3`, enabling Guided with J and playing the first cue on A discarded the scheduled target. A controller-to-Space handoff reproduced the same bug. Build `7f7c1322` keeps the current target while updating the button label. The first tap and first four-beat hold now register on the original targets in both directions. Space takes over a Conductor bar without RT. Switching back to the pad leaves that bar playable without a new trigger requirement. Pressing P while physically holding A retains the A label and RT lane. Actual disconnection, lost timing and mode changes still reset the schedule.

The device handoff tests use simulated inputs on an already connected pad. Replaying the three standard scripts after the fix produced byte-identical stage frames and matching local cue bytes for both videos with prompts. All 1,620 Metal comparisons below were repeated. The interruption and handoff regressions are separate from the video scripts.

At 100, 120, 128 and 140 BPM, tap release, hold start and hold release were each compared with the scheduled target at 0 and ±39, 40, 41, 159, 160 and 161 ms. A tap started early and released on the line counted as on beat. A tap pressed on the line and released five frames later counted as late. The 40 ms and 160 ms boundaries are inclusive. A late start at 130–147 ms kept the original release diamond. A missing RT prompted a retry even when the release was on time. Ignored gestures gave no feedback. Tests also covered result lifetime, partial and missing inputs, free releases, interrupted demos, lock loss, cancellation, blackout and mode changes. These offsets are relative to the estimated clock. Device and display latency need a live check.

[Practice fixtures](../practice_test.blood) complete all lessons with simulated pad input and again using the keyboard trigger demos. They check invitation deferral, dismissal, replay, repeat, skip, exit during a hold, source restoration, device changes, missed and conflicting gestures, loss of timing, assist changes during a charge and the Guided handoff. The scheduled marker crossed the target beat within one simulated 60 Hz frame at all four tempos.

Build the [AppKit probe](tests/vj_guidance_probe.m) from the repository root. It uses a private preferences suite, synthetic key events and a local view tree. Set `VJ_CUE_GALLERY` to an existing directory to save the rendered cards.

```sh
cd bloodrave/native
clang -O2 -Wall -Wextra -fobjc-arc -std=c23 tests/vj_guidance_probe.m \
  vj_audio.m vj_gamepad.m vj_recorder.m -framework AppKit -framework Metal \
  -framework QuartzCore -framework CoreVideo -framework CoreAudio \
  -framework AudioToolbox -framework Accelerate -framework AVFoundation \
  -framework CoreMedia -framework GameController -framework CoreHaptics -o /tmp/vj-guidance
/tmp/vj-guidance
```

AppKit key routing, click targets, persistence, feedback text widths, early/late marker placement and lower-third bounds passed at 1920×1080 and 3840×2160. A held Esc exited the lesson, its repeat did not quit and a fresh Esc requested quit. The local [preview guide](../../docs/performance-tests.md) includes timestamps for all three clips. The externally encoded H.264 previews decoded without error. The matched performance clip contains 1,440 frames at 1024×864. The local practice and feedback clips contain 2,160 and 2,280 frames respectively at 1280×720.

The same 24-second sequence across Tunnel, Jelly and Laser produced 4,320 byte-identical 376-byte frames per assist mode (SHA-256 `ce7535daa70a98b38de66cf1c193769b3911e05830783147b6b4c0a40b2e584c` for each stream). Temporary Metal replays rendered nine 20-frame excerpts per world per mode with 16,384 particles, 192×108 retained history, simulated 3× display headroom and a clean BGRA8 recording target. Of 2,160 draws, 1,620 were compared byte for byte with Off. The history, display and recording textures matched in all comparisons. AppKit draws cues separately. An encoded live recording still needs a manual check.

### Matched charged releases and M4 GPU cost

A separate temporary 224×126 replay exercised all 48 pairs at 1× energy. Each shader received 200 simulated 60 Hz frames per pair with the same bright 120 BPM roll, camera, four-beat hold and on-beat release. It reset the seeded particles and retained history before each pair. The table averages each interval across all pairs. Luma uses Rec.709 weights on SDR recording codes. Motion is the mean absolute change per RGB channel between adjacent frames. Both use 0–255 units.

| Interval | v2.2.0 luma | Candidate luma | v2.2.0 motion | Candidate motion |
|---|---:|---:|---:|---:|
| Last 8 frames held | 69.28 | 62.92 | 4.58 | 4.52 |
| First 8 frames from release | 110.67 | 129.16 | 20.57 | 23.16 |
| Following 64 frames, including echo | 58.88 | 61.54 | 7.99 | 8.41 |

Median paired hit-to-build luma rose from 1.58× to 2.09×. Pairs below 1.25× fell from 8 to 1. Tunnel in Velvet Lounge remained at 1.16×. The final shader uses half the prototype’s edge dimming to preserve detail during the build. The maximum share of RGB channels at or above code 250 in a frame rose from 0.448% to 1.085%. Neither run reached code 255. These figures describe SDR codes, without a physical HDR display. The earlier independent v2.2.0 audit counted 14 dim pairs using its own half-second build sample. Keep that baseline separate from this eight-frame comparison.

For the GPU comparison, 1280×720 internal and output textures were rendered offscreen on M4. Each revision ran 18 warmup and 150 measured frames per world, alternating first submission. The paired streams used independent history, identical camera, Club at 1×, a charged release, 16,384 particles and a 3× headroom composite. Metal command buffer start-to-end time over 1,800 samples per revision excludes the CPU, AppKit, recording and presentation.

| Sample | v2.2.0 median / p95 | Candidate median / p95 |
|---|---:|---:|
| All worlds pooled | 3.692 / 6.327 ms | 3.720 / 6.334 ms |
| Jelly, highest median | 6.513 / 6.968 ms | 6.573 / 7.099 ms |
| Tunnel, largest p95 increase | 3.782 / 4.026 ms | 3.794 / 4.380 ms |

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
- **Current shader** (`916943c1`) passed all 800 frames. At frame 620 the probe fills the history with NaN, +∞ and −∞. That same frame returned finite, visible output. It also tests quiet bands, isolated highs, RMS-only input, zero signal in Live Only, full blackout during a drop and inversion, and recovery.

**Drop recovery.** In 3,072 frames across all 48 world and mood pairs, the smallest mean absolute changes from rest on the 0–255 RGB scale were 2.138 at press, 13.752 at tap, 6.990 during hold and 32.243 on full release. The largest residual difference after recovery was 0.106.

**Isolated voices.** Each pair uses 11 frames at 1× energy, resetting history and seed positions before each draw. A fixed camera, Solar Melt palette, common input level and pulse history isolate one change at a time. Across the 528 frames, the minimum mean absolute changes from the matching reference for bands 0–7 at 0.76 were 1.0509, 1.0387, 0.4863, 0.4771, 0.0262, 1.4681, 0.6579 and 0.8983 RGB codes. The material tint can be subtle. At 0.64 tension every pair changed more than at 0.16, by a factor of at least 1.756. These differences measure pixel response. Couch visibility still needs a listening test.

**Retained music.** The final 10,368 frames cover all 12 worlds × 4 moods × 9 energy stops. Each 24-frame sequence samples a layered mix, a kick-free rise with moving mids and hats, quiet RMS at 0.00081, silence, quiet recovery, kick return, charge, a stacked Reveal, Overdrive and Color Burst, blackout with impact and inversion, and a combined world and mood morph through the tail. Forward, lateral and free releases rotate across the energy stops. The history carries across cases. All scene and display channels stayed finite. Every silence and blackout produced exact black in scene, display and recording RGB, followed by visible recovery. This is a sweep of selected signal states. The Blood fixtures test their timing.

**Why selecting a world could fade to black.** A manual world choice ends the Auto orbit and can settle both camera coordinates at exactly zero. For rays missing the scene, `light_surface` then evaluated `atan2(0,0)`. Invalid values spread through bilinear sampling of earlier frames. The shader now supplies a defined direction at the origin and clears nonfinite channels on both sides of the feedback mix.

### Historical v2.2.0 · Additional Musical Intelligence replays

Temporary harnesses exercised the embedded source on M4. They used 16,384 active particles and kept separate histories for each shader.

- **Matched listening builds.** Compare 840 paired 640×360 frames per world using the same recorded frame inputs as the approved `c6f04384` build, including the roll, quiet passage, return and charged drop. The mean absolute retained RGB differences were 5.99×10⁻⁸ for Tunnel, 7.26×10⁻⁸ for Jelly and 8.25×10⁻⁹ for Laser. The largest SDR channel differences were 2, 2 and 3 codes respectively. The retained frames have small numerical differences.
- **Across worlds.** At 320×180, all 132 directed world transitions in each of four moods ran for 24 sampled frames with active rolls and a 0.65–1.80× zoom sweep. Jungle used 0.40× energy, Lounge and Industrial 1×, and Club 2.20×. Each of the 528 transitions included two blackouts, the second also carrying full charge, impact and inversion. All 11,616 lit frames had finite history and visible BGRA8 output. All 1,056 blackout frames had zero RGB in both textures.
- **Breakdown and return.** Each world used 840 analyzer inputs at 60 Hz through compiled Blood. The resulting frames were rendered at 480×270 per world. Over the three kick-free two-second intervals, mean tension rose from 0.109 to 0.351 to 0.640. The drums paused at 8 s over a quiet tone, returned at 9.5 s and a manual hold from 9.85 s to 12 s released at 1.6 impact. All twelve renders remained finite. The local silent 4×3 preview decoded as 840 H.264 frames at 1920×810. This preview used an external encoder for inspection. It does not test app recording or audio sync.

### Historical v2.2.0 · Matched M4 timing during a roll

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

The current candidate still needs hands-on checks. On a physical Xbox pad, test the reach from held A to Y and View + D-pad. Check actual vibration and response latency on the TV. Complete every lesson, disconnect during a hold and reconnect with controls deflected. With live audio, compare early and late releases around ±40 ms, allowing for tracker lag. On the TCL check legibility from the couch at 1080p and 4K. During capture toggle practice, the panel and all assist modes and inspect playback for clean edges, absent cues and sync.

| Area | Requirement | Status | Reproducible Procedure |
| --- | --- | --- | --- |
| Physical Xbox pad | All sticks/triggers/buttons, 15% radial dead zone, L3/R3, Menu/View, OS-reserved Share/Guide check, unplug/reconnect **with X or L3 already held and sticks/triggers deflected** | **Pending hardware** | Launch `./bloodrave`, press `H`, test every binding in `BLOOD_CHEATSHEET.md`, verify X stays quiet and L3 release does not fire on reconnect and analog axes start neutral; check parked cursor vs stick takeover vs L3 recenter in windowed and fullscreen. |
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
