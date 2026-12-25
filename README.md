# blood-rave

Experiments and a native 4K sound-reactive macOS Metal VJ engine built in the [Blood](https://blood-lang.org) programming language (`v0.0.22`).

## Projects

### 1. `hyperflux/` — 4K Metal 3D Sound-Reactive Nightclub VJ Engine (~257 KB binary)
A zero-allocation Blood audio/autopilot engine driving a 4-pass Apple Silicon Metal 4K renderer with direct macOS System Audio capture and hardware `.mp4` clip recording.

- **8 3D Raymarched Worlds** (cross-morphing smoothly in Perpetual Auto-VJ mode or manually via `1`–`8`):
  - Geometric (`1`–`4`): `Tunnel`, `Fractal`, `Lattice`, `Vortex`
  - Organic (`5`–`8`): `Jelly` (bioluminescent medusa reef), `Coral` (breathing cellular metaball cavern), `Nebula` (flowing silk aurora tendrils), `Mycelium` (botanical neural canopy)
- **16,384 GPU Compute Particles** split across sub-bass/kick embers, vocal/snare flashes, and hi-hat pinpoint star-sparks.
- **Frequency-Split Synesthesia:** Vocals, melodies & highs render as razor-thin bloom-free laser wireframes; kicks & sub-bass drive wide volumetric body glow, bass-gated bloom, and a 32-slice traveling 3D energy pulse wave; true silence drops smoothly to pitch black.
- **Direct macOS System Audio Tap:** Uses macOS 14.2+ CoreAudio Global Process Tap (`CATapDescription` + `AudioHardwareCreateProcessTap`) + Apple `Accelerate` 1024-pt `vDSP` FFT (with automatic Mic and 128 BPM Club Synth fallbacks).
- **Hardware `.mp4` + System Audio Clip Recording (`R`):** Zero-copy `CVMetalTextureCache` GPU blit + VideoToolbox H.264 + 256 kbps AAC muxed directly from the live system audio stream into `hyperflux/recordings/`.
- **Live Controls:**
  - `F` Fullscreen · `0` Auto-VJ · `1`–`8` Scenes · `P` 8 Palettes · `C` Color Spread (`1-Tone` / `2-Tone` / `3-Tone` / `Rainbow`)
  - `K` Kaleido Mirror (`Off` / `4×` / `6×` / `8×`) · `E` Post-FX (`Off` / `Liquid` / `Prism` / `Laser`)
  - `M` Audio Mode (`Auto` / `Live` / `Synth`) · `Space`/Click Drop Blast · `R` Record MP4 · `B` Blackout · `H` Hide HUD · Mouse Steer · Scroll Intensity · `Esc`/`Q` Quit

```sh
cd hyperflux
# (If you edit native/vj_shaders.metal, re-embed it first:)
# (cd native && xxd -i vj_shaders.metal > vj_shaders_inc.h)
blood test && blood check && blood lint && blood build -o ./hyperflux
./hyperflux
```

### 2. `ui-showcase/` — Prism (Pure-Blood Native `ui` + `ui.canvas` Demo)
A 100% pure-Blood native Metal UI showcase using Blood's `ui` + `ui.app` packages: 3 interactive scenes (`Prism`, `Lissajous`, `Aurora`), Gouraud-shaded triangle meshes, GPU `Drift` animations, spring-smoothed pointer tracking & bursts, and `@budget(max_heap_allocs: 0)` canvas painting.

```sh
cd ui-showcase
blood test && blood build -o ./prism
./prism
```

### 3. `hello-world/`
Minimal starter package created with `blood new`.

## Requirements
- macOS 15+ on Apple Silicon (`arm64`) with Xcode Command Line Tools (`clang` 16+)
- [Blood toolchain](https://github.com/anomalyco/blood) `v0.0.22` (`~/.blood/bin/blood`)

## License
[MIT](LICENSE)
