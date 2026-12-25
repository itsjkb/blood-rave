# Blood Dev & Project Cheatsheet (`v0.0.22`)

Quick reference for future sessions in `/Users/jkb/Projects/blood-game` so you don't have to re-read Blood's SDK/UI sources.

---

## 1. Toolchain & CLI Loop

- **Installed binary:** `~/.blood/bin/blood` (`v0.0.22`, on `PATH` via `~/.zshrc`), Apple Clang 17+ (`arm64-apple-darwin`).
- **Inner loop:** `blood test` (auto-syncs disk edits into `.blood/store`).
- **Finish gate:** `blood check && blood lint && blood build -o ./out`
- **Built-in offline docs:**
  - `blood guide` / `blood guide std` / `blood guide ui` / `blood guide packages` / `blood guide ffi`
  - `blood map --sig 'ui.kit.*'` · `blood show --docs <sym>`
- **Packages:** `blood pkg add <name> [--allow-ffi] [--allow-callback <sym>]` (sources land under `.blood/pkgs/`).

---

## 2. Blood `v0.0.22` Syntax & Pitfalls

| Write | Not |
|---|---|
| `let x: f32 = 0.0`; `x += 1.0` | `let mut` |
| `pub` / `priv` on items & fields | bare items |
| `fn f(x: T) -> U needs { S } fails { E }` | `needs`/`fails` before `-> U` |
| `.Some(x)`, `.None`, `.Ok(x)`, `.Err(e)` | `Option.Some { value: x }` |
| `if x is .Some(v)`, `let .Some(v) = x else { return }` | 2-arm match to bool |
| `xs.filter { x => x.ok }`, `\|a, b\| ...` | Rust closures on trailing blocks |
| `x.to_f32()`, `x.to_u64()`, `std.f32.sin(x)` | `as f32` |
| `//` and `///` comments only | `/* */` (rejected) |
| `@budget(max_heap_allocs: 0)` | hot-loop heap allocs |

- **Lint rule `large_copy_struct`:** Only add `@derive(Copy)` to structs `<= 64` bytes. Larger structs should omit `Copy` and pass by default read-borrow (or `mut`).
- **Default parameter passing:** bare params borrow; `mut` is exclusive mutable; `move` takes ownership.

---

## 3. FFI & Native macOS (Metal / CoreAudio) Pattern

In `package.blood`:
```blood
Package {
    name: "hyperflux"
    version: "0.1.0"
    entry: "hyperflux.main"
    ffi: .Some { value: Ffi {
        symbols: ["vj_*"]
        macos: Link {
            c_sources: ["native/vj_audio.m", "native/vj_metal.m"]
            include_dirs: ["native"]
            c_flags: ["-std=c23", "-fobjc-arc", "-O2"]
            frameworks: ["AppKit", "Metal", "QuartzCore", "CoreVideo", "CoreAudio", "AudioToolbox", "Accelerate"]
        }
    } }
}
```

In Blood:
```blood
@repr(C)
pub struct MyUniforms { ... } // >64B: omit Copy; borrows as `const MyUniforms *`

pub extern service Native {
    fn render(u: MyUniforms) -> i32 = "vj_render_frame"       // const MyUniforms *
    fn poll(mut inp: VjInput) -> i32 = "vj_poll_events"       // VjInput *
}

pub fn main() -> u8 { provide { Native } { ... } }
```

**Gotchas learned:**
- Objective-C (`.m`, `-std=c23 -fobjc-arc`) rejects C++ raw string literals (`R"(...)"`). Keep Metal shaders in `*.metal` and embed via `xxd -i vj_shaders.metal > vj_shaders_inc.h`, then load with `[[NSString alloc] initWithBytes:vj_shaders_metal length:vj_shaders_metal_len encoding:NSUTF8StringEncoding]`.
- macOS 14.2+ direct system audio capture without BlackHole: `CATapDescription` (`initMonoGlobalTapButExcludeProcesses:@[]`) + `AudioHardwareCreateProcessTap` + private aggregate device (`kAudioAggregateDeviceTapListKey`, `kAudioAggregateDeviceTapAutoStartKey`) + `AudioDeviceCreateIOProcID`. Keep `AudioQueueNewInput` (mic) as fallback.

---

## 4. Blood Native `ui` / `ui.canvas` / `ui.kit` Quick Reference

**Manifest deps:**
```blood
deps: [
    Dep { name: "ui", source: .Blood, allow_ffi: true, allow_callbacks: ["blood_ui_live_relayout_cb"] },
    Dep { name: "ui.app", source: .Blood, allow_ffi: true },
]
```

**App entry:**
```blood
pub fn main() -> u8 {
    provide { ui.WindowHost } { ui.app.run("Title", 860.0, 565.0, App {}, draw, on) }
}
```

**Key APIs:**
- **Layout:** `v.col` / `v.row` / `v.stack(key, ui.Box { w, h, gap, align, justify, style }) { mut v => ... }`; `ui.Box` defaults to `w: .Fill, h: .Hug`.
- **Styles & Colors:** `v.style(ui.Style { bg: .Some(...), border, border_w, radius, corners, pad, clip_children, shadow_blur, ... })`; `ui.Color.from_rgb(0xf43f5eu32, 1.0)`, `.with_alpha(a)`, `ui.Color.mix_srgb(a, b, t)`.
- **Canvas (`@budget(max_heap_allocs: 0)`):** `v.canvas("id", ui.Size { w, h }, |mut c, _t| { ... })`
  - Limits per canvas: `CTX_STROKES = 256`, `CTX_TRIS = 128` (for unlimited triangles use `v.tris(...)`).
  - Primitives: `c.tri(a, b, p, ink_a, ink_b, ink_c, 0u32)`, `c.line`, `c.quad_bezier`, `c.cubic_bezier`, `c.pulse`, `c.arc`, `c.ring`.
  - GPU-driven zero-CPU `ui.canvas.Drift`: `.Still`, `.Spin { rad_per_s }`, `.Slide { period_ns }`, `.Fill { period_ns }`, `.Breathe { period_ns, low }`.
  - Stroke caps: `ui.CAP_ROUND`, `ui.CAP_DASH` (`dash_period`, `dash_duty`), `tail_feather_px`.
- **Springs & Input:**
  - `let x = v.spring("name", target, ui.motion.POP)` (tokens: `INSTANT`, `SNAP`, `SETTLE`, `REFLOW`, `GLIDE`, `MORPH`, `POP`, `DRIFT`).
  - `v.on_input(|move ev| -> ui.Reply<Msg> { match ev.kind { .Move => ..., .Down { .. } => ..., .Leave => ..., .Wheel { dy, .. } => ..., _ => .Pass } })` (attaches to just-closed node).
  - Delayed effects in `on`: `cmds.push(ui.Effect.After { delay_ns: 240_000_000u64, msg: Msg.EndBurst })`.
- **Kit widgets (`ui.tokens.Theme.Dark`):**
  - `ui.kit.segments(mut v, key, ["A", "B"], sel, width, theme, |ix| ...)`
  - `ui.kit.slider(mut v, key, label, val, ui.kit.SliderSpec { min, max, width }, theme, |val| ...)`
  - `ui.kit.switch(mut v, key, label, checked, msg, theme)`
  - `ui.kit.button(mut v, key, label, ui.kit.ButtonStyle { kind: .Primary, size: .Sm }, theme, msg)`
  - `ui.kit.badge(mut v, key, label, .Ok, theme)` · `ui.kit.card_toned(mut v, key, .Elevated, theme) { mut v => ... }`

---

## 5. Project Map

- **`hyperflux/` (4K Metal VJ Engine, ~265 KB binary)** — Blood audio/autopilot engine + native 4-pass 4K Metal renderer + macOS CoreAudio System Audio Tap + Bluetooth/USB-C GameController:
  - `hyperflux/audio.blood` — Live System Audio Tap / Mic + 128 BPM Club Synth fallback + 3-band percussion flux detector (`@budget(max_heap_allocs: 0)`).
  - `hyperflux/autopilot.blood` — Perpetual Auto-VJ autopilot (8 cross-morphing 3D SDF worlds, 8 HDR palettes, 32-slice pulse history, mouse/controller steering, scroll intensity).
  - `hyperflux/main.blood` — `VjNative` FFI loop + zero-alloc & live-audio unit tests.
  - `hyperflux/native/vj_audio.m` — CoreAudio Process Tap + `AudioQueue` fallback + `vDSP` 1024-pt FFT.
  - `hyperflux/native/vj_recorder.m` — Zero-copy `CVMetalTextureCache` + `AVAssetWriter` H.264/AAC `.mp4` clip recorder.
  - `hyperflux/native/vj_gamepad.m` — macOS `GameController.framework` Bluetooth/USB-C gamepad support (Xbox/DualSense/Switch Pro/8BitDo; no record binding on controller).
  - `hyperflux/native/vj_metal.m` — 4K Metal host + clickable frosted-glass HUD + mouse/keyboard/gamepad input.
  - `hyperflux/native/vj_shaders.metal` — 16,384 GPU compute particles, 8 raymarched 3D worlds (4 geometric + 4 organic), traveling 3D pulse wave, ping-pong feedback, bass-gated bloom, chromatic aberration, ACES tonemap.
  - **Rebuild shaders + binary:**
    ```sh
    cd hyperflux/native && xxd -i vj_shaders.metal > vj_shaders_inc.h && cd ..
    blood lint && blood test && blood build -o ./hyperflux
    ./hyperflux
    ```
