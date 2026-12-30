# Blood Dev & Project Cheatsheet (`v0.0.22`)

Quick reference for future sessions in this repository so you don't have to re-read Blood's SDK/UI sources.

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
    name: "bloodrave"
    version: "2.3.0"
    entry: "bloodrave.main"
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
    fn render(u: MyUniforms, auto_rate: f32) -> i32 = "vj_render_frame"  // const MyUniforms *, float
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

- **`bloodrave/` (Blood Rave VJ instrument)** — Blood audio/autopilot engine + native Metal renderer + CoreAudio system audio tap + GameController:
  - `bloodrave/audio.blood` — Live system audio / mic + 128 BPM synth fallback + 3-band percussion detector (`@budget(max_heap_allocs: 0)`).
  - `bloodrave/autopilot.blood` — Auto-VJ, 23 worlds, 8 palettes, 5 moods, 9 energy stops, performance controls and drop envelopes.
  - `bloodrave/director.blood` tracks musical sections and trusted onsets, selects phrase boundaries and paces the Auto camera. `director_test.blood` exercises handoffs and missing beats.
  - `bloodrave/tactile.blood` routes center buttons, D-pad shortcuts and voice envelopes. The gamepad captures edges in `native/vj_gamepad.m` and uses CoreHaptics when supported.
  - `bloodrave/practice.blood` — Lesson navigation and gesture recognition. `assist.blood` schedules suggestions, `sticks.blood` handles camera motion and `trigger.blood` handles pressure. `native/vj_guidance.h` draws the local cues in AppKit. The 84-byte `VjCue` stays separate from the 420-byte `VjFrame`. The second argument of `vj_render_frame` is the blended camera rate for Freefall on the CPU.
  - `bloodrave/main.blood` — `VjNative` FFI loop + unit tests.
  - `bloodrave/native/vj_abi.h` — Shared `VjInput` / `VjFrame` layout. Keep C, Blood and Metal in step.
  - `bloodrave/native/vj_audio.m` — CoreAudio process tap + `AudioQueue` fallback + `vDSP` FFT.
  - `bloodrave/native/vj_recorder.m` — `AVAssetWriter` H.264/AAC `.mp4` recorder.
  - `bloodrave/native/vj_gamepad.m` — Raw pad state only (axes, triggers, button bits).
  - `bloodrave/native/vj_metal.m` — Metal host, `H`-toggled operator panel, keyboard/mouse input.
  - `bloodrave/native/vj_shaders.metal` — Compute particles, 12 raymarched worlds and 11 analytic worlds, mood treatments, feedback, composite and record passes.
  - `bloodrave/native/vj_flight.h` builds Freefall’s articulated pose for the five scene pipelines that bind the rig.
  - **Rebuild shaders + binary:**
    ```sh
    cd bloodrave/native && xxd -i vj_shaders.metal > vj_shaders_inc.h && cd ..
    blood check && blood test && blood lint && blood build -o ./bloodrave
    ./bloodrave
    ```

---

## 6. Performance Controls (quick card)

Full tables, setup and troubleshooting: [`README.md`](README.md).

| Pad | Action | Keyboard |
|---|---|---|
| Left stick | Steer | Mouse move |
| Right stick X / Y | Spin / zoom | — |
| LT / RT | Contract and dim / expand and accelerate | B latches blackout |
| A | Compress and drop on release | Space or stage click |
| B | Pulse the surface | D |
| X | Shed pearly trails. Hold to sustain or tap again to layer. X also lights Jelly’s bell and tendrils, Tunnel’s ribs and Laser’s drifting particles. | S |
| Y | Sweep color temporarily | A |
| LB / RB | Energy down / up, both reset to 1.00× | Scroll |
| D-pad left / right | Previous / next world, wrapping Tunnel ↔ Freefall | ← / → or [ / ] |
| D-pad up / down | Next / previous mood | Shift+1 through Shift+5 select Jungle, Beach, Lounge, Club and Warehouse |
| View + up / down | Next / previous palette | P advances |
| View + left / right or View + LB / RB | Previous / next spread | C advances |
| Menu + left / right / up / down | Mirror / kaleido / tile / warp | X / K / T / W |
| L3 / R3 | Recenter / neon edges | — / N |
| Tap View / Menu | Resume Auto / clear FX | 0 / Z |
| Hold View / Menu | Controls / settings | H for operator panel / O for settings |
| Share / Guide | Invert once / instant drop | Settings / Space |
| Settings → Learn the gestures | Learn or replay | G |
| Settings → Performance Assist | Off → Pulse → Guided → Conductor → Off | J |
| In practice, D-pad L / R and Menu | Repeat / skip and exit | `←` / `→` and `G` or `Esc` |
| — | Panel / record / fullscreen / audio mode | `H` / `R` / `F` / `M` |

Energy stops: `0.40 0.55 0.70 0.85 1.00 1.20 1.45 1.80 2.20`. Hold View or Menu first. A shortcut still works after its card opens at 450 ms. Holding a face button suppresses the card and the long hold’s tap action. Release a spread bumper before using it for an energy reset. Release Menu before navigating settings with up/down and A. Tap Menu to close. Settings includes Invert once, the optional diamond and vibration. X modifier and both L3 chords are retired.

A, Space and a stage click share the same drop. Try the same hold in Tunnel (`1`), Jelly (`5`) and Laser (`9`) to open the ribs, propel the bell and fan the beams. The [twelve-world guide](DESIGN.md#what-moves-on-a) lists each movement and what follows it.

Release on a steady beat for a forward hit, halfway for a sweep. One hit per beat stays strong. Leave four beats or hold a full charge after rapid taps. Squeeze LT past halfway during the hold and ease it open on release for Reveal. Hold RT through release for Overdrive. Tap Y during a charge for a temporary Color Burst (keyboard A during a Space or pointer hold). Use View + up/down or P to keep a palette change. The three gestures can overlap.

In practice, choose D-pad up or M when the synth is offered. Return plays the trigger demos on keyboard. At the end, A or Return accepts Guided and right plays freely. The H panel also offers Learn and the assist selector.

Practice names your last action above the next instruction. In Guided and Conductor, watch the marker on the beat strip. Early input lands to the left of the line and late input to the right. Tap A on release and B, X or Y on press. Start holds on the line and end at the diamond. Release A before RT. With X or Y, release both together.
