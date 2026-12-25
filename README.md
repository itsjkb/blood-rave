# blood-rave

**Hyperflux** — a native 4K sound-reactive macOS Metal 3D VJ engine built in the [Blood](https://blood-lang.org) programming language (`v0.0.22`).

## Highlights (`hyperflux/` — ~265 KB standalone binary)

- **8 3D Raymarched Worlds** (cross-morphing smoothly in Perpetual Auto-VJ mode or manually via `1`–`8` / `LB`–`RB`):
  - **Geometric (`1`–`4`):** `Tunnel`, `Fractal`, `Lattice`, `Vortex`
  - **Organic (`5`–`8`):** `Jelly` (bioluminescent medusa reef), `Coral` (breathing cellular metaball cavern), `Nebula` (flowing silk aurora tendrils), `Mycelium` (botanical neural canopy)
- **16,384 GPU Compute Particles** split across sub-bass/kick embers, vocal/snare flashes, and hi-hat pinpoint star-sparks.
- **Frequency-Split Synesthesia:** Vocals, melodies & highs render as razor-thin bloom-free laser wireframes; kicks & sub-bass drive wide volumetric body glow, bass-gated bloom, and a 32-slice traveling 3D energy pulse wave; true silence drops smoothly to pitch black.
- **Direct macOS System Audio Tap:** Captures live macOS system audio (Spotify, Apple Music, browser, DJ apps — even on headphones, zero third-party drivers) via macOS 14.2+ CoreAudio Global Process Tap + Apple `Accelerate` 1024-pt `vDSP` FFT (with automatic Mic and 128 BPM Club Synth fallbacks).
- **Hardware `.mp4` + System Audio Clip Recording (`R`):** Zero-copy `CVMetalTextureCache` GPU blit + VideoToolbox H.264 + 256 kbps AAC muxed directly from live system audio into `hyperflux/recordings/`.
- **Native Game Controller Support:** Works with Xbox, PlayStation DualSense/DS4, Switch Pro, and 8BitDo controllers over Bluetooth or USB-C via `GameController.framework` (hot-plug supported).

## Controls

### Keyboard & Mouse
| Input | Action |
|---|---|
| `F` | Toggle native Full Screen |
| `0` / `1`–`8` | Perpetual Auto-VJ / Jump to Scene `1`–`8` |
| `P` | Cycle 8 Palettes (`Blood`, `Cyber`, `Ultra`, `Solar`, `Abyss`, `Biolume`, `Mycelia`, `Sakura`) |
| `C` | Cycle Color Spread (`1-Tone` / `2-Tone` / `3-Tone` / `Rainbow`) |
| `K` | Cycle Kaleidoscope Mirror (`Off` / `4×` / `6×` / `8×`) |
| `E` | Cycle Post-FX (`Off` / `Liquid` / `Prism` / `Laser`) |
| `M` | Cycle Audio Mode (`Auto` / `Live Only` / `Synth`) |
| `Space` / Click | Fire Drop Blast shockwave |
| `R` | Start / Stop `.mp4` + System Audio recording |
| `B` | Smooth Blackout toggle |
| `H` | Show / Hide frosted-glass HUD |
| Mouse Move / Scroll | Steer 3D camera / Dial intensity (`0.4×`–`2.2×`) |
| `Esc` / `Q` | Quit |

### Game Controller (Xbox / PlayStation / Switch Pro / 8BitDo)
| Input | Action |
|---|---|
| **Left Stick** | Smooth 3D camera steering |
| **Right Stick** | Up/Down = Intensity · Left/Right = Extra camera roll spin |
| **LB / RB** (`L1` / `R1`) | Previous / Next 3D Scene |
| **A / Cross** or **RT / R2** | Drop Blast shockwave |
| **LT / L2** (hold) | Smooth analog Blackout dimmer |
| **B / Circle** | Cycle 8 Palettes |
| **X / Square** | Cycle Color Spread (`1-Tone` / `2-Tone` / `3-Tone` / `Rainbow`) |
| **Y / Triangle** | Resume Perpetual Auto-VJ |
| **D-Pad L/R · U/D** | Cycle Kaleido Mirror · Cycle Post-FX |
| **Menu / Options** | Toggle HUD |

*(Recording `.mp4` clips is keyboard `R` / HUD button only so you never trigger clips accidentally on a controller.)*

## Build & Run

Requirements: macOS 15+ on Apple Silicon (`arm64`), Xcode Command Line Tools (`clang` 16+), and [Blood](https://github.com/anomalyco/blood) `v0.0.22`.

```sh
cd hyperflux
# If you edit native/vj_shaders.metal, re-embed it first:
# (cd native && xxd -i vj_shaders.metal > vj_shaders_inc.h)
blood lint && blood test && blood build -o ./hyperflux
./hyperflux
```

## License

[MIT](LICENSE)
