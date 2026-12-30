# Changelog

## 2.7.0 · Living room polish

- Save four favorite looks across restarts. Compare a replacement with the saved look before confirming. Damaged or newer saves stay intact until you explicitly replace them.
- Hold View + Menu for 450 ms to open Favorites while playing. Recall a look with A held, release the charge in the new world and tap View to resume Auto.
- Adaptive quality lowers internal scene detail under load and restores it gradually. Display and recording dimensions stay fixed. Use `BLOODRAVE_QUALITY=fixed` for comparison.

## 2.6.0 · Live controls and Intelligent Auto-VJ

- Step energy down with LB, up with RB or reset with both. Nine speeds from 0.40× to 2.20× affect travel and local motion, even during loud passages.
- Hold View and tap a bumper to change color spread. The D-pad shortcuts remain available. Brief optional labels show the result without appearing in recordings.
- Hand the current shot back to Auto with View. Auto listens for breaks and returns, respects held gestures and keeps making gradual choices when the tempo is uncertain.
- Fixed unintended energy resets after a View shortcut and accidental Auto or effect changes when holding a center button with a face button.

## 2.5.0 · Signature worlds

- Play 23 worlds. The first twelve keep their direct keys. Use the H panel to jump anywhere or step left from Tunnel for Freefall.
- Fly through Neon Corridor, Neon Grid, Neon Orbital Cave and Neon Tunnel. Sweep the floor with the reflections from Disco Ball.
- Play the bridge in Suspension, metallic waves in Ferrotide, swinging weights in Pendulum, reflected stairs in Stepwell and the stylus in Groove.
- In Freefall, hold A to tuck, release for a dive and use X to draw arcs at the gloves and boots. The astronaut keeps moving during mood changes.
- Choose a palette with P and a color spread with C. Rainbow places different colors on different surfaces in one shot.
- Fixed inconsistent frames when a Neon Tunnel transition reverses and immediately heads into Freefall.

### Mood shortcuts for v2.4 players

Beach takes the second position. The D-pad still changes mood with up and down. This minor milestone changes three keyboard shortcuts.

| Mood | v2.4 | v2.5 |
|---|---|---|
| Jungle | Shift+1 | Shift+1 |
| Beach | — | Shift+2 |
| Lounge | Shift+2 | Shift+3 |
| Club | Shift+3 | Shift+4 |
| Warehouse | Shift+4 | Shift+5 |

## [2.4.0] — 2026-12-29

### World-specific drops

- Each of the twelve worlds responds differently to a tap or charged release. Tunnel ribs spring apart, Jelly’s bell propels it forward and Laser’s banks pivot open.
- Change worlds during a charge or drop to see both worlds respond to the same gesture. Controls, charge timing and Assist stay the same.
- Fewer sparks cross the center at impact so the motion stays visible. Eclipse keeps its dark core and lights the rim.
- The first launch can take longer while Metal prepares the new shaders. Later launches can reuse the cached shaders.

## [2.3.0] — 2026-12-29

### Expressive Performance

- Play four effects together. A charges and drops, B sends a surface pulse, X draws pearlescent trails and Y temporarily transforms the material. X also lights the Jelly, Tunnel and Laser worlds.
- Shape the scene with LT and RT pressure, release speed and combinations. Steering, rotation and zoom now ease into motion. After L3 recenters, return any held stick to center to resume.
- Open Learn with G or hold Menu and release it. J cycles through Off, Pulse, Guided and Conductor. Assistance starts off and stays out of recordings.
- Toggle the button display and controller vibration independently in settings.

### Controller changes for v2.2 players

This release uses a minor version by exception. Existing Xbox bindings change.

| Action | v2.2 | v2.3 |
|---|---|---|
| Next palette | B | View + up |
| Next color spread | X | View + right |
| Resume Auto | Y | Tap View |
| Cycle effects | D-pad | Menu + D-pad |
| Particle accent | View | X for trails and light |

Use D-pad left/right for worlds and up/down for moods. See the [controller guide](README.md#xbox-controller) for all bindings.

### Known limitations

- Sustained RT can affect frame pacing in Jelly. Physical TV latency and recording sync remain unverified. See [validation notes](bloodrave/native/VALIDATION.md).

## [2.2.0] — 2026-12-28

### Musical Intelligence

- Live audio now tracks tempo and beat position independently of the built-in synth. The panel shows a dash when tempo is uncertain.
- Eight frequency bands shape motion, surfaces, lighting and particles across all twelve worlds. Kick, snare and hi-hat hits add short accents.
- Snare and clap rolls build tension automatically. A manual charge keeps the beat duration it started with through tempo changes.

### Known limitations

- Some sustained or layered rolls lose intensity. Brighter builds can reduce the contrast of the drop.
- GPU time increased in matched M4 offscreen tests. See [validation notes](bloodrave/native/VALIDATION.md) for timings and pending hardware checks.

## [2.1.0] — 2026-12-28

### Added

- Tap Space, click the stage, or tap Xbox A for a drop. Hold for up to four beats and release for a stronger hit.
- Each mood has its own impact across all twelve worlds, followed by a smaller echo on the next beat.

### Changed

- A forward camera push, expanding geometry, bloom and particle streaks replace the expanding ring.
- Manual drops keep the current palette. Automatic drops pause while you charge.

## [2.0.0] — 2026-12-28

### Breaking changes

- The project directory, executable and Blood namespace are now `bloodrave`. Update launch scripts to run `cd bloodrave && ./bloodrave` from the repository root.
- Diagnostic and pacing environment variables now use the `BLOODRAVE_` prefix. New clips use `bloodrave_YYYYMMDD_HHMMSS.mp4`. Existing files keep their names.

## [1.0.0] — 2026-12-28

### Controller changes

- LB and RB now lower and raise energy. Hold X with LB or RB to switch worlds. Press both bumpers together to reset energy.
- Hold X and use the D-pad to switch moods. Menu clears effects. Use H on the keyboard for the operator panel.

### Added

- Four moods across twelve worlds, nine energy levels, and beat-timed transitions with mood-aware Auto-VJ.
- HDR output on supported displays, SDR fallback, and separate recording output with background finalization and save status.
- Frame pacing diagnostics and a Metal regression test for world changes with motion trails.

### Fixed

- Prevented manual world selection from progressively turning the picture black.
- Kept quiet music visible and improved recovery from stalled audio and controller reconnections.
- Smoothed camera recentering and rapid world changes. Kept pending audio and video frames through recording shutdown.

[2.4.0]: https://github.com/itsjkb/blood-rave/compare/v2.3.0...v2.4.0
[2.3.0]: https://github.com/itsjkb/blood-rave/compare/v2.2.0...v2.3.0
[2.2.0]: https://github.com/itsjkb/blood-rave/compare/v2.1.0...v2.2.0
[2.1.0]: https://github.com/itsjkb/blood-rave/compare/v2.0.0...v2.1.0
[2.0.0]: https://github.com/itsjkb/blood-rave/compare/v1.0.0...v2.0.0
[1.0.0]: https://github.com/itsjkb/blood-rave/tree/v1.0.0
