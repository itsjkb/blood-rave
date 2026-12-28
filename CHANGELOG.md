# Changelog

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

[2.1.0]: https://github.com/itsjkb/blood-rave/compare/v2.0.0...v2.1.0
[2.0.0]: https://github.com/itsjkb/blood-rave/compare/v1.0.0...v2.0.0
[1.0.0]: https://github.com/itsjkb/blood-rave/tree/v1.0.0
