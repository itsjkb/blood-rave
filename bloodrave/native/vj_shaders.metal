#include <metal_stdlib>
using namespace metal;

struct VjFrame {
    float time_sec;
    float dt_sec;
    float width;
    float height;

    uint scene_a;
    uint scene_b;
    float scene_morph;
    float symmetry;

    uint palette_a;
    uint palette_b;
    float palette_morph;
    float beat_phase;

    float bass;
    float mid;
    float high;
    float energy;

    float kick;
    float snare;
    float drop_flash;
    float buildup;

    float cam_z;
    float cam_roll;
    float cam_x;
    float cam_y;

    float feedback;
    float chromatic;
    float particle_force;
    float blackout;

    float bands[8];

    uint hud_visible;
    uint auto_vj;
    uint audio_source;
    uint bpm_x10;
    float fps;
    float input_level;
    float intensity;
    uint audio_mode;

    float pulse_hist[32];
    uint pulse_head;
    uint recording;
    float rec_sec;
    uint fx_flags;
    float zoom;
    float bloom_gain;
    float particle_accent;
    float invert_pulse;
    float mood_weights[4];
};
static_assert(sizeof(VjFrame) == 352, "VjFrame must match vj_abi.h");

static inline float4 moods(constant VjFrame &u) {
    return float4(u.mood_weights[0], u.mood_weights[1], u.mood_weights[2], u.mood_weights[3]);
}

// Blood integrates camera travel. The shader receives unscaled transients.
static inline float beat_gain(float4 w, float intensity) {
    return dot(w, float4(0.75, 0.45, 1.20, 1.10)) * sqrt(clamp(intensity, 0.4, 2.2));
}

// Blood owns the gesture and echo clocks. Here a tap is 5/8 of full pressure.
static inline float charge(constant VjFrame &u) {
    return float(u.fx_flags >> 24u) * (1.0 / 255.0);
}

static inline float pressure(constant VjFrame &u) {
    return saturate(u.drop_flash * 0.625);
}

static inline float impact(constant VjFrame &u, float4 w) {
    float p = pressure(u);
    // Lounge coasts through the decay, Industrial snaps back to the grid.
    return p + 0.62 * w.y * (sqrt(p) - p) + 0.68 * w.w * (p * p - p);
}

static inline float focal_length(constant VjFrame &u, float4 w) {
    float recoil = beat_gain(w, u.intensity) * 0.085 * u.kick;
    float focus = 1.0 - 0.19 * charge(u) + 0.12 * impact(u, w);
    return (1.15 - min(recoil, 0.46)) * focus * clamp(u.zoom, 0.65, 1.80);
}

// A centered camera and a ray with no hit give an exact zero vector. Supply
// a defined direction before atan2, even with Metal fast math enabled.
static inline float polar_angle(float2 p) {
    return atan2(p.y, all(p == 0.0) ? 1.0 : p.x);
}

// Test the exponent bits directly. Fast math may assume floats are finite.
// Do not let bilinear history sampling carry a bad channel into the next frame.
static inline float3 finite_light(float3 rgb) {
    uint3 exponent = as_type<uint3>(rgb) & 0x7f800000u;
    return select(rgb, float3(0.0), exponent == 0x7f800000u);
}

// Blood folds admitted live RMS into input_level. Include isolated highs
// and quiet sustained notes without generating light from silence.
static inline float audio_gate(constant VjFrame &u) {
    float signal = max(max(u.energy, u.input_level), max(u.kick, u.drop_flash));
    signal = max(signal, charge(u));
    signal = max(signal, max(u.bass, 0.54 * u.mid + 0.74 * u.high + 0.44 * u.snare));
    for (uint i = 0; i < 8; ++i) signal = max(signal, u.bands[i]);
    return smoothstep(0.001, 0.012, signal);
}

struct Particle {
    float4 pos_life;
    float4 vel_seed;
};

// The eight palettes remain independent of the four lighting treatments.
static inline float3 tri_grad(float t, float3 c0, float3 c1, float3 c2) {
    float w = 0.5 + 0.5 * sin(t * 6.2831853);
    return (w < 0.5) ? mix(c0, c1, w * 2.0) : mix(c1, c2, (w - 0.5) * 2.0);
}

static inline float3 palette_single(float t, uint idx) {
    if (idx == 1u) {
        // 1: Cyber Acid — Deep Teal -> Electric Cyan -> Acid Lime
        return tri_grad(t, float3(0.02, 0.38, 0.45), float3(0.05, 0.92, 0.98), float3(0.42, 1.00, 0.18));
    } else if (idx == 2u) {
        // 2: Ultraviolet — Indigo -> Royal Violet -> Hot Magenta
        return tri_grad(t, float3(0.14, 0.04, 0.48), float3(0.55, 0.12, 0.98), float3(1.00, 0.18, 0.68));
    } else if (idx == 3u) {
        // 3: Solar Melt — Burnt Amber -> Molten Gold -> Bright Lemon-White
        return tri_grad(t, float3(0.62, 0.16, 0.02), float3(1.00, 0.58, 0.06), float3(1.00, 0.92, 0.32));
    } else if (idx == 4u) {
        // 4: Deep Abyss — Midnight Navy -> Electric Cobalt -> Bioluminescent Ice
        return tri_grad(t, float3(0.02, 0.08, 0.38), float3(0.06, 0.42, 1.00), float3(0.28, 0.92, 0.96));
    } else if (idx == 5u) {
        // 5: Biolume (Organic) — Deep Sea Emerald -> Glowing Aqua -> Soft Pearl
        return tri_grad(t, float3(0.01, 0.24, 0.28), float3(0.06, 0.85, 0.72), float3(0.68, 1.00, 0.94));
    } else if (idx == 6u) {
        // 6: Mycelia (Organic) — Forest Moss -> Vivid Botanical Green -> Golden Spore
        return tri_grad(t, float3(0.04, 0.26, 0.10), float3(0.18, 0.86, 0.34), float3(0.98, 0.86, 0.22));
    } else if (idx == 7u) {
        // 7: Sakura (Organic) — Velvet Plum -> Neon Rose -> Warm Coral Peach
        return tri_grad(t, float3(0.32, 0.05, 0.24), float3(0.98, 0.24, 0.56), float3(1.00, 0.68, 0.52));
    } else {
        // 0: Blood Neon — Dark Crimson -> Blood Ruby -> Ember Red-Orange
        return tri_grad(t, float3(0.45, 0.02, 0.08), float3(0.98, 0.08, 0.22), float3(1.00, 0.34, 0.08));
    }
}

// Smooth hue rotation in RGB space (preserves saturation & luminance cleanly!)
static inline float3 hue_shift(float3 col, float angle_rad) {
    const float3 k = float3(0.57735, 0.57735, 0.57735);
    float cos_a = cos(angle_rad);
    return clamp(col * cos_a + cross(k, col) * sin(angle_rad) + k * dot(k, col) * (1.0 - cos_a), 0.0, 1.5);
}

// Vibrant saturated HSV-style spectral rainbow (never washes out to gray!)
static inline float3 spectral_rainbow(float t) {
    float3 p = abs(fract(t + float3(0.0, 0.6666667, 0.3333333)) * 6.0 - 3.0);
    float3 rgb = clamp(p - 1.0, 0.0, 1.0);
    // Smooth cubic saturation curve for vivid club neon hues
    return rgb * rgb * (3.0 - 2.0 * rgb);
}

static inline float3 palette(float t, constant VjFrame &u) {
    float3 c0 = palette_single(t, u.palette_a);
    float3 c1 = palette_single(t, u.palette_b);
    float3 themed = mix(c0, c1, clamp(u.palette_morph, 0.0, 1.0));

    uint spread = (u.fx_flags >> 16u) & 0xFu;
    if (spread == 0u) {
        // 1-TONE: tight monochrome focused around the core hue of the active palette
        float3 core = mix(palette_single(0.25, u.palette_a), palette_single(0.25, u.palette_b), clamp(u.palette_morph, 0.0, 1.0));
        float lum = 0.55 + 0.45 * (0.5 + 0.5 * sin(t * 6.2831853));
        return core * lum;
    } else if (spread == 1u) {
        // 2-TONE: classic 2-3 stop palette theme
        return themed;
    } else if (spread == 2u) {
        // 3-TONE TRIAD: sweeps across triadic (+/- 120 deg) harmonious colors!
        float shift = sin(t * 6.2831853) * 2.0943951; // +/- 2*pi/3
        return hue_shift(themed, shift);
    } else {
        // RAINBOW: full-spectrum iridescent prismatic rainbow shifted by palette & time!
        float phase = t * 1.15 + u.time_sec * 0.08;
        float3 rb = mix(spectral_rainbow(phase + float(u.palette_a) * 0.14),
                        spectral_rainbow(phase + float(u.palette_b) * 0.14), u.palette_morph);
        return mix(rb, themed, 0.15);
    }
}

static inline float3 body_light(float4 w) {
    return w.x * float3(0.012, 0.65, 0.32) + w.y * float3(0.38, 0.038, 0.28)
         + w.z * float3(0.014, 0.70, 1.0) + w.w * float3(0.32, 0.41, 0.52);
}

static inline float3 rim_light(float4 w) {
    return w.x * float3(1.0, 0.39, 0.045) + w.y * float3(0.96, 0.37, 0.16)
         + w.z * float3(1.0, 0.015, 0.45) + w.w * float3(1.0, 0.008, 0.004);
}

static inline float2x2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return float2x2(c, -s, s, c);
}

static inline float sample_pulse_ring(float age_slices, constant VjFrame &u) {
    float a = clamp(age_slices, 0.0, 30.99);
    uint i0 = uint(floor(a));
    uint i1 = min(i0 + 1u, 31u);
    float f = fract(a);
    uint idx0 = (u.pulse_head + 32u - i0) & 31u;
    uint idx1 = (u.pulse_head + 32u - i1) & 31u;
    return mix(u.pulse_hist[idx0], u.pulse_hist[idx1], f);
}

static inline float3 hash31(float p) {
    float3 p3 = fract(float3(p) * float3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

// =========================================================================
// PASS 1: 16,384 GPU SOUND-REACTIVE 3D PARTICLES (COMPUTE SHADER)
// =========================================================================
kernel void update_particles(
    device Particle *particles [[buffer(0)]],
    constant VjFrame &u [[buffer(1)]],
    uint gid [[thread_position_in_grid]]
) {
    if (gid >= 16384u) return;

    Particle pt = particles[gid];
    float3 p = pt.pos_life.xyz;
    float life = pt.pos_life.w;
    float3 v = pt.vel_seed.xyz;
    float seed = pt.vel_seed.w;

    float dt = clamp(u.dt_sec, 0.001, 0.05);
    float4 w = moods(u);
    float inten = clamp(u.intensity, 0.4, 2.2);
    float speed = (0.80 + u.energy * 1.25 + u.buildup) * sqrt(inten)
                * dot(w, float4(0.78, 0.48, 1.18, 0.96));

    float r = length(p.xy) + 0.001;
    float swirl = (1.3 + u.bass * 2.4 + u.particle_force * 1.5) / (0.45 + r * 0.45);
    float3 tangent = float3(-p.y / r, p.x / r, 0.0) * swirl;

    float3 q = p * 0.65 + float3(0.0, 0.0, u.time_sec * 0.8);
    float3 curl = float3(
        sin(q.y * 1.7 + q.z) - cos(q.z * 1.3 - u.time_sec),
        cos(q.z * 1.5 + q.x) - sin(q.x * 1.9 + u.time_sec),
        sin(q.x * 1.4 - q.y)
    ) * (0.65 + u.mid * 1.4 + u.high * 1.2);

    // Kick, Snare & Hi-Hat percussion shockwave impulses
    float gather = charge(u);
    float punch = impact(u, w);
    float shock = (u.kick * 2.2 + u.snare * 1.8 + punch * 7.2) * beat_gain(w, inten);
    float3 radial = float3(p.xy / r, -0.45) * (shock + u.particle_accent * 7.0);
    // Snare hits add a crisp tangential snap; hi-hats inject electric micro-jitter
    tangent += float3(-p.y / r, p.x / r, 0.0) * (u.snare * 2.8);
    curl += float3(sin(seed * 97.0 + u.time_sec * 18.0), cos(seed * 73.0 - u.time_sec * 16.0), 0.0) * (u.high * 1.4);

    float target_r = 1.4 + 1.5 * fract(seed * 7.31) + u.bass * 0.7;
    float3 attract = float3(-p.x, -p.y, 0.0) * ((r - target_r) * 0.85);
    // Gather in three dimensions without collapsing the orbit to one pixel.
    float z_flow = -(2.4 + u.energy * 3.8 + u.kick * 3.0) * (1.0 - 0.74 * gather);
    attract.xy -= gather * (p.xy - 0.5 * float2(u.cam_x, u.cam_y)) * (2.4 + 1.5 * w.z);
    tangent *= 1.0 - 0.73 * gather;

    // Club lifts the spray, Industrial pulls sparks toward the nearest rail.
    curl.y -= w.z * (u.buildup + punch * 1.5) * 2.0;
    float2 rail = abs(p.x) > abs(p.y) ? float2(0.0, p.y) : float2(p.x, 0.0);
    attract.xy -= w.w * rail * 2.8;
    v = mix(v, (tangent + curl) * (1.0 - 0.78 * w.w) + attract + float3(0.0, 0.0, z_flow),
            clamp(dt * 4.5, 0.0, 1.0));
    v += radial * dt * 5.0;
    p += v * dt * speed;
    p.z -= dt * punch * (6.0 + 8.0 * seed + 4.0 * w.w - 2.5 * w.y);

    life -= dt * (0.20 + 0.25 * fract(seed * 13.7));

    if (life <= 0.0 || p.z < 0.25 || p.z > 18.0 || length(p.xy) > 9.5) {
        float3 h = hash31(seed * 91.7 + u.time_sec * 3.17 + float(gid) * 0.0013);
        float ang = h.x * 6.2831853;
        float rad = 0.35 + pow(h.y, 0.6) * 3.8;
        p = float3(cos(ang) * rad, sin(ang) * rad, 8.0 + h.z * 9.5);
        v = float3(-sin(ang) * 0.6, cos(ang) * 0.6, -2.5);
        life = 0.65 + 0.35 * h.x;
    }

    particles[gid].pos_life = float4(p, life);
    particles[gid].vel_seed = float4(v, seed);
}

struct FullscreenOut {
    float4 position [[position]];
    float2 uv;
};

vertex FullscreenOut fullscreen_vs(uint vid [[vertex_id]]) {
    float2 pos[3] = {
        float2(-1.0, -1.0),
        float2( 3.0, -1.0),
        float2(-1.0,  3.0)
    };
    FullscreenOut out;
    out.position = float4(pos[vid], 0.0, 1.0);
    out.uv = pos[vid] * 0.5 + 0.5;
    out.uv.y = 1.0 - out.uv.y;
    return out;
}

// =========================================================================
// PASS 2: 4K 3D RAYMARCHING + TEMPORAL FEEDBACK TRAILS
// =========================================================================
static inline float2 kfold(float2 p, float n) {
    float a = polar_angle(p);
    float r = length(p);
    float sector = 6.2831853 / max(n, 2.0);
    a = fmod(a + 6.2831853, sector);
    a = abs(a - sector * 0.5);
    return float2(cos(a), sin(a)) * r;
}

static inline float sdf_tunnel(float3 p, constant VjFrame &u) {
    float twist = p.z * 0.14 + (p.z - u.cam_z) * u.mid * 0.08 + u.time_sec * 0.25;
    p.xy = rot2(twist) * p.xy;
    p.xy = kfold(p.xy, u.symmetry);

    float3 q = p;
    q.z = fmod(q.z + 1000.0, 2.2) - 1.1;

    float wall = 2.65 + 0.35 * sin(p.z * 0.8 + u.time_sec * 2.0) + u.bass * 0.45 - length(p.xy);
    float3 b = abs(q - float3(1.55 + u.kick * 0.22, 0.0, 0.0)) - float3(0.18 + u.bass * 0.12, 0.14, 0.72);
    float strut = length(max(b, 0.0)) + min(max(b.x, max(b.y, b.z)), 0.0);
    float ring = abs(length(float2(length(p.xy) - (1.85 + u.kick * 0.25), q.z)) - 0.10);

    return min(min(abs(wall) + 0.04, strut), ring);
}

static inline float sdf_fractal(float3 p, constant VjFrame &u) {
    float3 q = p;
    q.z = fmod(q.z + 1000.0, 6.0) - 3.0;
    q.xy = rot2(u.time_sec * 0.35 + u.bass * 0.4) * q.xy;
    q.yz = rot2(u.time_sec * 0.27 - u.mid * 0.3) * q.yz;

    float scale = 1.0;
    float fold_offset = 1.05 + u.bass * 0.28 + u.kick * 0.20;
    for (int i = 0; i < 4; i++) {
        q = abs(q) - float3(fold_offset * 0.55);
        q.xy = rot2(0.65 + u.mid * 0.25) * q.xy;
        q.xz = rot2(0.45 + u.high * 0.20) * q.xz;
        float r2 = dot(q, q);
        float k = clamp(1.35 / max(r2, 0.18), 0.75, 2.2);
        q *= k;
        scale *= k;
    }
    float crystal = (length(q) - 0.65) / scale;

    float3 g = p * 1.15 + float3(0.0, 0.0, u.time_sec * 0.5);
    float gyroid = abs(dot(sin(g), cos(g.yzx))) / 1.15 - 0.03;

    return max(min(crystal, gyroid), 1.4 - length(p.xy));
}

static inline float sdf_lattice(float3 p, constant VjFrame &u) {
    float3 q = p;
    q.x += sin(q.z * 0.45 + u.time_sec * 1.2) * (0.7 + u.bass * 0.6);
    q.y += cos(q.z * 0.38 - u.time_sec * 0.9) * (0.7 + u.mid * 0.6);

    float3 cell = fmod(q + 1000.0, 2.8) - 1.4;
    float bx = length(cell.yz) - (0.09 + u.bass * 0.07);
    float by = length(cell.xz) - (0.09 + u.mid * 0.07);
    float bz = length(cell.xy) - (0.09 + u.high * 0.07);
    float beams = min(bx, min(by, bz));
    float orb = length(cell) - (0.28 + u.kick * 0.24 + pressure(u) * 0.25);

    float corridor = 0.85 - length(p.xy);
    return max(min(beams, orb), corridor);
}

static inline float sdf_vortex(float3 p, constant VjFrame &u) {
    float3 q = p;
    float r = length(q.xy);
    float angle = polar_angle(q.xy);

    float swirl = angle + 2.2 / (r + 0.45) - u.time_sec * 1.2 - u.mid * 0.8 + q.z * 0.35;
    float arms = sin(swirl * floor(max(u.symmetry, 3.0))) * (0.25 + u.bass * 0.25);

    float3 tq = q;
    tq.z = fmod(tq.z + 1000.0, 3.0) - 1.5;
    float torus = length(float2(r - (1.7 + arms + u.kick * 0.3), tq.z)) - (0.14 + u.mid * 0.08);

    float2 hp = rot2(q.z * 0.65 - u.time_sec * 1.4) * q.xy;
    hp = kfold(hp, max(u.symmetry, 4.0));
    float ribbon = length(hp - float2(1.25 + 0.35 * sin(q.z + u.time_sec), 0.0)) - (0.06 + u.high * 0.05);

    return min(torus, ribbon);
}

static inline float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / max(k, 0.001), 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

// Scene 4 (Key 5): Bioluminescent Jellyfish & Undulating Tentacle Reef (Organic)
static inline float sdf_jelly(float3 p, constant VjFrame &u) {
    float3 q = p;
    // Let the reef pass the camera while the bell drifts in and out of view.
    // A side view keeps the tentacles visible even at the peak of a contraction.
    float t = u.time_sec;
    float3 cell = p - float3(0.42 * sin(0.68 * t), -0.44 + 0.17 * cos(0.72 * t),
                             u.cam_z + 5.48 + 0.74 * sin(u.cam_z * 0.32));
    cell.xy = rot2(0.22 * sin(0.72 * t) - 0.15) * cell.xy;
    cell.yz = rot2(0.24 + 0.12 * cos(0.48 * t)) * cell.yz;
    float pulse = 1.0 + 0.10 * sin(t * 2.6) + u.kick * 0.12 + u.bass * 0.10 + pressure(u) * 0.12;
    float a = polar_angle(cell.xz);
    float rib = cos(a * 12.0 + cell.y * 1.6 + t * 0.65);
    float r = length(cell.xz);
    float skirt = 0.09 * rib + 0.06 * sin(a * 6.0 - t * 2.2);
    float shell = length(float2(r, cell.y * (1.28 + 0.15 * u.kick))) - 1.18 * pulse;
    float bell = max(abs(shell - 0.055 * rib * smoothstep(0.1, 1.0, r)) - 0.026, cell.y - skirt);
    float hem = length(float2(shell - 0.055 * rib, cell.y - skirt)) - 0.036;
    bell = min(bell, hem);

    float h = max(cell.y, 0.0);
    float2 drift = h * float2(sin(h * 2.15 - t * 1.8 + u.mid), cos(t + h * 2.4)) * (0.08 + 0.085 * u.mid);
    float2 tp = kfold(cell.xz + drift, 9.0);
    tp.x -= 0.84 * pulse - h * 0.14 + 0.13 * sin(h * 3.1 - t * 2.5 + 2.0 * u.mid);
    tp.y += 0.09 * cos(h * 4.5 + t * 2.4);
    float tentacle = length(tp) - (0.034 + u.high * 0.016) * saturate(1.2 - 0.35 * h);
    tentacle = max(tentacle, max(-0.28 - cell.y, h - 2.75 - 0.26 * sin(4.0 * a + t)));

    // Smooth-blended organic drifting plankton orbs
    float3 orb_p = fmod(q + float3(0.0, sin(u.time_sec * 0.6) * 0.8, 0.0) + 1000.0, 2.6) - 1.3;
    float plankton = length(orb_p) - (0.14 + u.bass * 0.10);

    float d = smin(bell, tentacle, 0.25);
    return min(d, max(plankton, 1.15 - length(p.xy)));
}

// Scene 5 (Key 6): Breathing Organic Coral & Cellular Metaball Cavern (Organic)
static inline float sdf_coral(float3 p, constant VjFrame &u) {
    float3 q = p;
    // Multi-octave organic domain warp (feels like living tissue / reef)
    float t = u.time_sec * 0.65;
    q += 0.42 * sin(q.yzx * 0.85 + float3(t, -t * 0.8, t * 1.1));
    q += 0.20 * cos(q.zxy * 1.9 - float3(t * 1.3, t, -t * 0.9)) * (0.8 + u.mid * 0.6);

    // Living gyroid coral reef walls
    float g1 = dot(sin(q * 1.05), cos(q.yzx * 1.05));
    float g2 = dot(sin(q * 2.25 + t * 0.5), cos(q.zxy * 2.25)) * 0.35;
    float coral = abs(g1 + g2) * 0.48 - (0.12 + u.bass * 0.14 + u.kick * 0.10);

    // Smooth-blended floating metaball pods pulsing along the corridor
    float3 m = p;
    m.z = fmod(m.z + 1000.0, 4.0) - 2.0;
    float3 a = float3(sin(t * 1.4) * 1.3, cos(t * 1.1) * 1.1, 0.0);
    float3 b = float3(-cos(t * 1.2) * 1.3, sin(t * 1.5) * 1.1, 0.4);
    float pod_a = length(m - a) - (0.38 + u.kick * 0.22);
    float pod_b = length(m - b) - (0.34 + u.bass * 0.20);
    float pods = smin(pod_a, pod_b, 0.55);

    float corridor = 0.95 - length(p.xy);
    return max(smin(coral, pods, 0.35), corridor);
}

// Scene 6 (Key 7): Flowing Cosmic Nebula & Silk Aurora Tendrils (Organic)
static inline float sdf_nebula(float3 p, constant VjFrame &u) {
    float3 q = p;
    float t = u.time_sec * 0.55;
    q.xy = rot2(q.z * 0.12 + sin(t * 0.6) * 0.45) * q.xy;

    // Undulating silky aurora sheets warped smoothly through 3D space
    float w1 = sin(q.x * 1.1 + q.z * 0.55 + t * 1.4) * (0.65 + u.bass * 0.45)
             + cos(q.z * 0.9 - t * 1.1) * (0.35 + u.mid * 0.35);
    float sheet1 = abs(q.y - w1 + 1.15) - (0.04 + u.high * 0.03);

    float w2 = cos(q.y * 1.05 - q.z * 0.50 + t * 1.2) * (0.65 + u.mid * 0.45)
             + sin(q.z * 0.8 + t * 0.9) * (0.35 + u.bass * 0.35);
    float sheet2 = abs(q.x - w2 - 1.15) - (0.04 + u.high * 0.03);

    // Secondary mirrored silk ribbon with soft organic pinch
    float w3 = sin((q.x + q.y) * 0.85 + q.z * 0.45 - t * 1.6) * (0.85 + u.kick * 0.35);
    float sheet3 = abs(q.y + w3 - 1.25) - 0.045;

    float d = smin(sheet1, sheet2, 0.45);
    d = smin(d, sheet3, 0.45);
    return max(d, 0.72 - length(p.xy));
}

// Scene 7 (Key 8): Living Mycelium / Botanical Neural Canopy (Organic)
static inline float sdf_mycelium(float3 p, constant VjFrame &u) {
    float3 q = p;
    float t = u.time_sec * 0.45;
    // Swaying organic branch warp
    q.x += sin(q.y * 0.7 + q.z * 0.35 + t) * 0.42;
    q.y += cos(q.x * 0.7 - q.z * 0.30 + t * 0.9) * 0.42;

    float3 cell = fmod(q + 1000.0, 3.2) - 1.6;
    // Curved organic vine/axon filaments connecting nodes smoothly
    float v1 = length(cell.xy - float2(0.35 * sin(cell.z * 1.8 + t), 0.35 * cos(cell.z * 1.8 - t))) - (0.055 + u.high * 0.035);
    float v2 = length(cell.yz - float2(0.35 * cos(cell.x * 1.8 - t), 0.35 * sin(cell.x * 1.8 + t))) - (0.055 + u.mid * 0.035);
    float v3 = length(cell.xz - float2(0.35 * sin(cell.y * 1.8 + t), 0.35 * cos(cell.y * 1.8 + t))) - (0.055 + u.bass * 0.040);
    float vines = smin(v1, smin(v2, v3, 0.22), 0.22);

    // Glowing synaptic spore bulbs where tendrils intersect
    float spore = length(cell) - (0.24 + u.kick * 0.22 + pressure(u) * 0.18);

    float corridor = 0.88 - length(p.xy);
    return max(smin(vines, spore, 0.28), corridor);
}

// Scene 8 (Key 9): Volumetric Nightclub Laser Stage (RenderWave-inspired)
static inline float sdf_laser_stage(float3 p, constant VjFrame &u) {
    float3 q = p;
    q.z = fmod(q.z + 1000.0, 4.4) - 2.2;

    // Sweeping overhead fan of razor-thin club laser beams anchored to ceiling rig emitters
    float sweep = sin(u.time_sec * 1.15 + u.mid * 1.4) * 0.65;
    float3 lp = q - float3(0.0, 2.35, 0.0);
    lp.xy = rot2(sweep) * lp.xy;
    // Polar fan of 7 crisp laser sheets radiating downward
    float ang = polar_angle(lp.xy);
    float fan_n = 7.0 + floor(clamp(u.symmetry * 0.5, 0.0, 4.0));
    float sector = 3.1415926 / fan_n;
    float fa = abs(fmod(ang + 6.2831853, sector) - sector * 0.5);
    float beam_r = length(lp.xy);
    float laser_fan = length(float2(fa * beam_r, lp.z)) - (0.018 + u.high * 0.022 + u.snare * 0.025);

    // Side cross-rig strobe beams sweeping in opposite phase
    float3 side_p = float3(abs(q.x) - 2.6, q.y, q.z);
    side_p.xy = rot2(-sweep * 0.85 + 0.55) * side_p.xy;
    float side_beam = length(float2(side_p.y, side_p.z)) - (0.022 + u.kick * 0.035);

    // Horizontal liquid-sky laser scan plane rising/falling with vocals & bass
    float plane_y = sin(u.time_sec * 1.6 + q.z * 0.9) * (0.65 + u.bass * 0.55) - 0.55;
    float scan_plane = abs(q.y - plane_y) - (0.014 + u.mid * 0.016);
    // Modulate plane into crisp laser slats
    float slats = abs(sin(q.x * 3.8 + u.time_sec * 2.5)) * 0.12;
    float liquid_sky = max(scan_plane, slats - 0.04);

    // Overhead truss ring framing the stage
    float truss = abs(length(float2(length(p.xy) - (2.85 + u.kick * 0.2), q.z)) - 0.06);

    return min(min(laser_fan, side_beam), min(liquid_sky, truss));
}

// Scene 9 (Key 10 / -): Cyberpunk PCB Circuit Canyon
static inline float sdf_circuit(float3 p, constant VjFrame &u) {
    float3 q = p;
    // Mirror horizontally & vertically into an infinite 4-wall microchip canyon
    float3 a = abs(q);
    float wall_dist = 2.15 + u.bass * 0.25 - max(a.x, a.y);

    // Quantized orthogonal PCB grid coordinates on the canyon walls
    float2 grid_uv = (a.x > a.y) ? float2(q.y, q.z) : float2(q.x, q.z);
    float2 cell_id = floor(grid_uv * 1.25);
    float2 cell_f = fract(grid_uv * 1.25) - 0.5;

    // Pseudo-random per-cell circuit orientation (90 deg & 45 deg traces)
    float h = fract(sin(dot(cell_id, float2(127.1, 311.7))) * 43758.5453);
    float2 tf = (h > 0.5) ? float2(cell_f.x, cell_f.y) : float2(cell_f.y, -cell_f.x);
    float trace_line = min(abs(tf.x), abs(tf.y));
    float diag_trace = abs(tf.x + tf.y) * 0.7071;
    float trace = (h > 0.72) ? diag_trace : trace_line;

    // Solder pad vias at trace junctions pulsing on snare/hat hits
    float via = length(cell_f) - (0.10 + u.snare * 0.06 + u.high * 0.04);
    float pcb_relief = min(trace - 0.045, via);

    // Combine canyon walls with raised luminous circuit traces
    float canyon = max(abs(wall_dist) - 0.05, pcb_relief * 0.45);

    // Pulsing floating data bus rails rushing down the center
    float3 rail_p = float3(abs(q.x) - (1.25 + u.kick * 0.16), abs(q.y) - 1.25, fmod(q.z + 1000.0, 1.6) - 0.8);
    float3 rb = abs(rail_p) - float3(0.055 + u.bass * 0.04, 0.055, 0.55);
    float rails = length(max(rb, 0.0)) + min(max(rb.x, max(rb.y, rb.z)), 0.0);

    return min(canyon, rails);
}

// Scene 10 (Key 11 / =): MilkDrop-Style Swirling Fluid Fluxfield + 3D FFT Waveform Ribbon
static inline float sdf_fluxfield(float3 p, constant VjFrame &u) {
    float3 q = p;
    float t = u.time_sec * 0.75;

    // Classic MilkDrop-style swirling curl-warped space
    float r = length(q.xy);
    q.xy = rot2(r * 0.45 - t * 0.65 + q.z * 0.18) * q.xy;
    float3 w = q;
    w.xy += 0.55 * float2(sin(w.y * 1.4 + w.z * 0.6 + t), cos(w.x * 1.4 - w.z * 0.6 - t * 0.9));
    w.xy += 0.28 * float2(cos(w.x * 2.6 - t * 1.4), sin(w.y * 2.6 + t * 1.2)) * (0.7 + u.mid * 0.8);

    // Swirling fluid plasma rings
    float fluid = abs(sin(length(w.xy) * 2.2 - t * 2.4 + w.z * 0.5)) * 0.24 - (0.03 + u.bass * 0.04);

    // Live 3D FFT Oscilloscope Waveform Ribbon snaking down the center of the fluxfield!
    float band_pos = clamp((p.x + 2.2) / 4.4, 0.0, 0.999) * 7.0;
    uint bi0 = uint(floor(band_pos));
    uint bi1 = min(bi0 + 1u, 7u);
    float b_val = mix(u.bands[bi0], u.bands[bi1], fract(band_pos));
    float wave_y = sin(p.x * 2.8 + p.z * 1.4 - t * 4.5) * (0.35 + b_val * 0.95);
    float3 wp = float3(p.x, p.y - wave_y, fmod(p.z + 1000.0, 3.0) - 1.5);
    float ribbon = length(float2(wp.y, wp.z)) - (0.045 + u.kick * 0.06 + b_val * 0.05);

    // Mirrored twin harmonic wave
    float wave_y2 = -wave_y * 0.85 + 0.25 * cos(p.x * 3.5 - t * 3.2);
    float3 wp2 = float3(p.x, p.y - wave_y2, fmod(p.z + 1001.5, 3.0) - 1.5);
    float ribbon2 = length(float2(wp2.y, wp2.z)) - (0.035 + u.high * 0.04);

    float d_rib = smin(ribbon, ribbon2, 0.18);
    return min(d_rib, max(fluid, 0.95 - r));
}

// Scene 11 (Key 12 / \): Deep Space Gravitational Eclipse & Planetary Rings
static inline float sdf_eclipse(float3 p, constant VjFrame &u) {
    float3 q = p;
    // Approach and recede without flying through the occulting sphere.
    q.z -= u.cam_z + 5.3 + 0.85 * sin(u.cam_z * 0.28);

    // Blazing solar/black-hole corona ring surrounding a pitch-black occulted sphere
    float core_r = 1.15 + u.kick * 0.22 + u.bass * 0.14;
    float corona_shell = abs(length(q) - core_r) - (0.035 + u.kick * 0.05);

    // Tilted concentric planetary accretion rings orbiting the eclipse
    float3 rq = q;
    rq.yz = rot2(0.95 + sin(u.time_sec * 0.35) * 0.25 + u.mid * 0.25) * rq.yz;
    rq.xz = rot2(u.time_sec * 0.45) * rq.xz;
    float r_ring = length(rq.xz);
    float ring1 = length(float2(r_ring - (2.05 + u.bass * 0.25), rq.y)) - (0.032 + u.mid * 0.03);
    float ring2 = length(float2(r_ring - (2.65 + u.kick * 0.28), rq.y)) - (0.025 + u.high * 0.03);

    // Second perpendicular orbital halo
    float3 rq2 = q;
    rq2.xy = rot2(-0.65 - u.time_sec * 0.25) * rq2.xy;
    rq2.yz = rot2(1.15) * rq2.yz;
    float ring3 = length(float2(length(rq2.xz) - (1.68 + u.snare * 0.22), rq2.y)) - 0.024;

    // Gravitational starburst light rays radiating out from behind the eclipse
    float2 sp = kfold(q.xy, 10.0);
    sp = rot2(0.15 * sin(u.time_sec * 0.8 + q.z * 0.4)) * sp;
    float ray = max(length(float2(sp.y, q.z)) - (0.020 + u.high * 0.025), core_r - length(q.xy));

    return min(min(corona_shell, min(ring1, min(ring2, ring3))), ray);
}

static inline float eval_scene(float3 p, uint idx, constant VjFrame &u) {
    if (idx == 0u) return sdf_tunnel(p, u);
    if (idx == 1u) return sdf_fractal(p, u);
    if (idx == 2u) return sdf_lattice(p, u);
    if (idx == 3u) return sdf_vortex(p, u);
    if (idx == 4u) return sdf_jelly(p, u);
    if (idx == 5u) return sdf_coral(p, u);
    if (idx == 6u) return sdf_nebula(p, u);
    if (idx == 7u) return sdf_mycelium(p, u);
    if (idx == 8u) return sdf_laser_stage(p, u);
    if (idx == 9u) return sdf_circuit(p, u);
    if (idx == 10u) return sdf_fluxfield(p, u);
    return sdf_eclipse(p, u);
}

static inline float map_world(float3 p, constant VjFrame &u) {
    float d0 = eval_scene(p, u.scene_a, u);
    if (u.scene_morph <= 0.001 || u.scene_a == u.scene_b) return d0;
    float d1 = eval_scene(p, u.scene_b, u);
    return mix(d0, d1, u.scene_morph);
}

// Change the lens continuously before tracing. All four treatments share the
// same distance field and history, including during a simultaneous world morph.
static inline float2 shape_lens(float2 uv, float4 w, float hit, constant VjFrame &u) {
    float r = length(uv);
    float2 axis = uv / max(0.0001, r);
    float2 bend = sin(uv.yx * float2(7.0, 5.0) + u.time_sec * float2(0.74, -0.62) + u.mid);
    float bevel = max(max(abs(axis.x), abs(axis.y)), dot(abs(axis), float2(0.77)));
    float2 lens = uv * (1.0 + w.w * (bevel - 1.0 + 0.12 * hit));
    lens += bend * min(r, 0.55) * (0.055 + 0.085 * u.mid)
          * (w.x * 1.15 + w.y * 0.62 + w.z * 0.17);
    lens.y += w.y * 0.035 * sin(4.0 * uv.x + u.time_sec * 0.48 + u.mid);
    float punch = impact(u, w);
    lens.x *= 1.0 - w.z * (0.17 * punch + 0.07 * hit) * (0.65 - uv.y);
    lens += w.x * punch * bend * min(0.078, r * 0.13);
    lens.y *= 1.0 - w.w * punch * 0.16;
    return lens;
}

// The material is evaluated once, at the visible surface. Its fine details
// follow the world in depth while the broader light follows the pulse history.
static inline float3 light_surface(float3 p, float2 lens, float4 w, float depth,
                                  float glow, float wire, float hit, float low, float high,
                                  constant VjFrame &u) {
    float wave = sample_pulse_ring(depth * 1.25, u);
    float a = polar_angle(p.xy);
    float phase = u.time_sec * 0.32;
    float3 pigment = palette(depth * 0.065 + sin(a) * 0.22 + phase * 0.23 + wave * 0.11, u);
    float3 base = body_light(w);
    float3 rim = rim_light(w);
    float3 diffuse = base * (0.58 + 0.45 * pigment) + pigment * (0.070 - w.w * 0.045);
    float3 sheen = mix(rim, pigment, 0.20 - w.w * 0.15);
    float3 color = float3(0.0);
    float lift = 0.14 + low * 0.86;
    float spec = 0.16 + high * 0.84;
    float lit = 0.56 + 0.72 * wave;
    float gather = charge(u);
    float punch = impact(u, w);

    if (w.x > 0.0) {
        // Branch pairs grow off each stem. A travelling amber front catches their tips.
        float along = p.z * 0.42 - phase + 0.15 * sin(3.0 * a + phase) - punch * 0.39;
        float across = a * (12.0 / 6.2831853) + 0.19 * sin(along * 3.0 + a * 4.0 + u.mid);
        float stem = abs(fract(across) - 0.5);
        float branch = abs(fract(along + stem * (1.65 + 0.4 * u.mid)) - 0.5);
        float vein = exp2(-30.0 * stem) + exp2(-38.0 * branch - 3.5 * stem);
        float sap = smoothstep(0.55, 1.0, sin(5.0 * along - u.time_sec * 1.5 + wave));
        float bud = exp2(-13.0 * branch - 9.0 * abs(stem - 0.28));
        color += w.x * (diffuse * glow * lift * lit * (0.46 + vein * 2.6)
                      + sheen * wire * spec * (0.016 + vein * (0.24 + sap * 4.8))
                      + rim * punch * (glow + wire) * (bud * 2.7 + vein * (0.32 + high)));
    }
    if (w.y > 0.0) {
        float silk = 0.5 + 0.5 * sin(p.x * 2.3 + p.z * 0.68 + sin(p.y * 2.0 + phase + u.mid) * 1.7);
        float copper = silk * silk * silk;
        float velvet = punch * (0.16 + 0.74 * silk) * (0.26 + glow + 0.18 * wire);
        color += w.y * (diffuse * glow * (0.22 + lift) * (0.28 + 0.62 * silk)
                      + sheen * spec * (wire * (0.045 + 0.72 * copper) + glow * copper * 0.12)
                      + mix(base, rim, copper * 0.72) * velvet);
    }
    if (w.z > 0.0) {
        // A pair of moving rig lights below the frame. Perspective opens on the drop.
        float height = 0.63 - lens.y + 0.11 * sin(phase * 2.0) + 0.08 * u.buildup;
        float angle = polar_angle(float2(max(0.025, height), abs(lens.x) - 0.36 - 0.12 * sin(phase)));
        float fan = angle * (6.8 + 4.0 * gather - 2.45 * punch) + 0.31 * sin(phase * 1.9 + u.mid);
        float beam = abs(fract(fan) - 0.5);
        float cone = smoothstep(0.0, 0.42, height) * (1.0 - smoothstep(1.04, 1.48, abs(angle) + gather * 0.76));
        float rise = 0.5 + 0.5 * sin(9.0 * height - u.time_sec * 3.6 + 0.18 * depth);
        float rays = cone * (exp2(-beam * 76.0) + 0.08 * exp2(-beam * 14.0))
                   * (0.06 + 0.22 * lift + high * 0.34 + 1.46 * punch + 0.48 * gather) * (0.20 + rise)
                   * (0.40 + 0.60 * smoothstep(1.5, 5.0, depth));
        float3 laser = mix(base, rim, 0.5 + 0.5 * sin(3.14159265 * fan));
        color += w.z * (diffuse * glow * lift * lit * (0.08 + 0.37 * rise)
                      + sheen * wire * spec * (0.016 + 0.68 * (1.0 - rise)) + laser * rays * (1.0 + hit));
    }
    if (w.w > 0.0) {
        float slab = abs(fract(p.z * 0.58 + 0.15 * hit + 0.35 * punch) - 0.5);
        float cut = abs(fract(p.y * 1.48 + 0.18 * hit - sign(p.y) * punch * 0.26) - 0.5);
        float slit = exp2(-68.0 * min(slab, cut)) * (0.15 + hit + 0.3 * high);
        float steel = smoothstep(0.12, 0.35, slab) * (0.036 + 0.28 * slab);
        color += w.w * (diffuse * (glow * lift + wire * spec) * steel
                      + sheen * slit * (wire + 0.42 * glow) * 1.8
                      + rim * punch * (wire + glow) * exp2(-35.0 * min(cut, slab)) * 3.2);
    }
    return color;
}

fragment float4 raymarch_fs(
    FullscreenOut in [[stage_in]],
    constant VjFrame &u [[buffer(0)]],
    texture2d<float, access::sample> prev_hdr [[texture(0)]]
) {
    constexpr sampler lin(address::clamp_to_edge, filter::linear);

    float4 w = moods(u);
    float gain = beat_gain(w, u.intensity);
    float gather = charge(u);
    float punch = impact(u, w);
    float hit = min(1.55, (u.kick + 1.10 * punch) * gain);
    float bass = max(u.bass, dot(float2(u.bands[0], u.bands[1]), float2(0.65, 0.35)));
    float treble = 0.54 * u.mid + 0.74 * u.high + 0.44 * u.snare;
    float gate = audio_gate(u);
    if (gate <= 0.0 || u.blackout >= 0.999) return float4(0.0, 0.0, 0.0, 1.0);

    float2 uv = (in.uv - 0.5) * float2(u.width / max(u.height, 1.0), 1.0);
    uint k = (u.fx_flags >> 8u) & 0xFu;
    if (k > 0u) uv = kfold(rot2(u.time_sec * 0.14) * uv, 2.0 + 2.0 * float(k));
    uv = rot2(u.cam_roll) * uv;
    float2 lens = shape_lens(uv, w, hit, u);
    float3 ro = float3(u.cam_x, u.cam_y, u.cam_z);
    ro.z += punch * (0.38 + 0.16 * w.w - 0.17 * w.y) - 0.16 * gather;
    float3 rd = normalize(float3(lens, focal_length(u, w)));
    // Transform the ray once into the expanding world. Compensate step size
    // when compressed so narrow geometry still gets sampled.
    float scale = 1.0 - 0.13 * gather + punch * (0.12 + 0.05 * w.x + 0.05 * w.z);
    float3 ray = float3(rd.xy / scale, rd.z);

    // Accumulate density near tangencies. Evaluate the palette and pulse once
    // per pixel rather than twice per step, keeping room for simultaneous morphs.
    float t = 0.34;
    float glow = 0.0;
    float wire = 0.0;
    float depth = 0.0;
    float weight = 0.0;
    float transmission = 1.0;
    for (int i = 0; i < 48; i++) {
        float d = abs(map_world(ro + ray * t, u)) * min(scale, 1.0);
        float nearFade = smoothstep(0.34, 1.10, t) * transmission;
        float density = saturate(1.0 - d * (4.8 - w.y * 1.65));
        density *= density * nearFade;
        float fine = 0.014 / (0.014 + d);
        glow += density;
        wire += fine * fine * nearFade;
        float influence = density * fine * fine;
        depth += t * influence;
        weight += influence;
        // Fade the last sample across the surface instead of adding a whole
        // extra step as the eye moves. This suppresses false contour bands.
        transmission *= smoothstep(0.0015, 0.013, d);
        if (transmission < 0.01) break;
        t += min(d * 0.82, 0.92);
        if (t > 24.0) break;
    }
    depth /= max(0.0001, weight);
    float low = min(1.55, 0.65 * bass + hit * 0.58 + punch * 0.70);
    float high = min(1.5, treble + 0.17 * low);
    float fog = exp2(-depth * 0.155);
    glow = fog * glow * glow / (90.0 + glow * glow) * 2.25;
    wire = fog * wire * wire / (8.0 + wire * wire) * 3.1;
    float3 current = light_surface(ro + ray * depth, lens, w, depth, glow, wire, hit, low, high, u);

    // Keep the occulted disk dark while letting the foreground orbit pass.
    float eclipse = mix(float(u.scene_a == 11u), float(u.scene_b == 11u), u.scene_morph);
    if (eclipse > 0.0) {
        float3 center = float3(-ro.xy, 5.3 + 0.85 * sin(u.cam_z * 0.28) - (ro.z - u.cam_z));
        float3 axis = normalize(ray);
        float radius = 1.15 + u.kick * 0.22 + u.bass * 0.14;
        float limb = length(cross(center, axis)) - radius;
        float foreground = 1.0 - smoothstep(0.0, 0.3, depth * length(ray) - dot(center, axis) + radius + 0.20);
        float disk = 1.0 - smoothstep(-0.11, 0.03, limb);
        current *= 1.0 - eclipse * (1.0 - foreground) * disk;
        current += eclipse * rim_light(w) * exp2(-abs(limb) * 26.0) * (0.22 + low + high);
    }

    // Concentrate existing light along the view axis while held. On release
    // the bass fills forms and the treble catches their sharp edges.
    float focus = exp2(-dot(uv, uv) * 10.0);
    current *= 1.0 + gather * (1.25 * focus - 0.54) + punch * (0.38 + 0.32 * bass);
    current += rim_light(w) * (wire * high * punch * 0.21 + gather * focus * (0.055 + 0.48 * glow));

    // Frame-rate independent history with separate persistence for each mood.
    bool spiral = (u.fx_flags & 0xFu) == 3u;
    float dt = clamp(u.dt_sec, 0.001, 0.05);
    float spin = (spiral ? 0.76 : 0.10) + 0.18 * u.mid + 0.22 * u.snare;
    float pull = (spiral ? 1.12 : 0.32) + hit * 0.85 - 2.5 * gather + 1.85 * punch;
    float2 fb_uv = rot2(dt * spin) * ((in.uv - 0.5) * (1.0 - dt * pull)) + 0.5;
    current = finite_light(current);
    float3 prev = finite_light(prev_hdr.sample(lin, fb_uv).rgb);
    float hold = dot(w, float4(0.53, 0.89, 0.38, 0.13)) + (u.feedback - 0.55) * 0.16;
    if (spiral) hold = mix(hold, 0.89, 0.58);
    hold *= 1.0 - punch * (0.74 - 0.33 * w.y);
    hold = pow(clamp(hold, 0.08, 0.93), 60.0 * dt);
    float3 blended = mix(current, prev, hold) + current * (0.075 * hold);
    return float4(blended * gate, 1.0);
}

// =========================================================================
// PASS 3: ADDITIVE 3D PROJECTED 16,384 GPU PARTICLES
// =========================================================================
struct ParticleOut {
    float4 position [[position]];
    float point_size [[point_size]];
    float3 color;
    float alpha;
    float2 axis;
    float streak;
};

vertex ParticleOut particle_vs(
    const device Particle *particles [[buffer(0)]],
    constant VjFrame &u [[buffer(1)]],
    uint vid [[vertex_id]]
) {
    Particle pt = particles[vid];
    float3 p = pt.pos_life.xyz;
    float life = pt.pos_life.w;
    float seed = pt.vel_seed.w;

    float2 xy = rot2(-u.cam_roll) * (p.xy - float2(u.cam_x * 0.5, u.cam_y * 0.5));
    float z = max(p.z, 0.2);

    float aspect = max(u.width, 1.0) / max(u.height, 1.0);
    float4 w = moods(u);
    float fov = focal_length(u, w);
    float gather = charge(u);
    float punch = impact(u, w);

    float2 ndc;
    ndc.x = (xy.x * fov) / (z * aspect);
    ndc.y = -(xy.y * fov) / z;

    float band = u.bands[vid & 7u];
    float scale_factor = u.height / 1080.0;
    float size = (3.0 + 10.0 * fract(seed * 5.7) + band * 6.0 + u.kick * 4.0)
               * (3.2 / (z + 0.6)) * scale_factor * sqrt(u.zoom);

    ParticleOut out;
    out.position = float4(ndc, 0.0, 1.0);
    // Partition particles into 3 musical roles:
    //   - Sub/Kick big glowing bass orbs (bands 0..1)
    //   - Vocal/Snare crisp mid-band points (bands 2..4)
    //   - Hi-Hat/Air pinpoint electric sparks (bands 5..7)
    uint role = vid & 7u;
    float perc_drive = (role <= 1u)
        ? max(u.kick, u.bass * 0.85)
        : ((role <= 4u) ? max(u.snare, u.mid * 0.72) : max(u.high, band * 0.90));
    float all_sig = max(u.bands[0] * 0.65 + u.bands[1] * 0.35, max(u.kick, max(u.mid * 0.75, max(u.high * 0.80, u.drop_flash))));
    float p_gate = max(0.40 * audio_gate(u), smoothstep(0.04, 0.20, max(perc_drive, all_sig * 0.60)));
    float accent = u.particle_accent;
    float p_pump = 0.18 + pow(clamp(perc_drive * 0.95 + punch + 0.26 * gather, 0.0, 1.4), 1.35);
    // Reveal more seeds progressively without respawning or changing the particle budget.
    float activity = 0.17 + 0.24 * u.intensity + 0.42 * accent + 0.29 * punch + 0.14 * gather;
    float visible = 1.0 - smoothstep(activity - 0.10, activity + 0.10, seed);
    // High/vocal particles stay pinpoint crisp; bass/kick particles swell big & dramatic
    float size_boost = (role <= 1u)
        ? (0.75 + u.kick * 0.95 + u.bass * 0.55)
        : ((role <= 4u) ? (0.42 + u.snare * 0.50) : (0.32 + u.high * 0.55));
    // Depth motion projects radially, with longer streaks on nearby particles.
    float dist = length(xy);
    out.axis = dist > 0.0001 ? xy / dist : float2(1.0, 0.0);
    out.streak = punch * (0.48 + 0.52 * fract(seed * 7.3)) * saturate(0.5 + dist / z);
    float trail = out.streak * (5.0 + 24.0 / (1.0 + z)) * max(0.65, scale_factor);
    out.point_size = clamp(size * size_boost * (0.48 + 0.55 * p_gate + 0.64 * accent) + trail, 1.0, 40.0);
    float3 base_col = palette(float(role) / 8.0 + seed * 0.65 + u.time_sec * 0.14 + band * 0.22, u);
    float spark = (role >= 5u) ? clamp(u.high * 0.50, 0.0, 0.55) : ((role >= 2u) ? clamp(u.snare * 0.40, 0.0, 0.45) : 0.0);
    float3 light = role <= 1u ? body_light(w) : rim_light(w);
    float3 tinted = mix(light, base_col, 0.40 - 0.22 * w.w);
    out.color = mix(tinted, float3(1.0, 0.98, 0.95), spark) * (p_pump + accent)
              * (0.68 + punch * 0.74);
    float fade = smoothstep(0.0, 0.2, life) * (1.0 - smoothstep(0.7, 1.0, life))
               * (1.0 - smoothstep(11.0, 17.5, z)) * smoothstep(0.25, 0.8, z);
    out.alpha = visible * fade * p_gate * (0.10 + 0.32 * perc_drive + 0.14 * band + 0.22 * accent + 0.18 * punch);
    if (out.alpha <= 0.0 || u.blackout >= 0.999) out.position.w = -1.0;
    return out;
}

fragment float4 particle_fs(
    ParticleOut in [[stage_in]],
    float2 pcoord [[point_coord]]
) {
    float2 d = pcoord * 2.0 - 1.0;
    float across = dot(d, float2(-in.axis.y, in.axis.x));
    float along = dot(d, in.axis);
    float r2 = dot(d, d) + across * across * in.streak * (7.0 + 24.0 * in.streak);
    if (r2 > 1.0) discard_fragment();
    float core = exp(-r2 * (4.5 - 2.6 * in.streak)) * (1.0 + along * in.streak);
    float halo = exp(-r2 * 1.8) * 0.45;
    return float4(in.color * (core + halo), in.alpha * (core + halo));
}

// =========================================================================
// PASS 4: Full-resolution effects and separate display / capture transforms
// =========================================================================
// A single scale factor for RGB keeps the hue as a peak enters the shoulder.
// Reference black stays at zero. Only highlights use the extra display range.
static inline float3 tone_map(float3 rgb, float headroom) {
    float peak = max(rgb.r, max(rgb.g, rgb.b));
    float over = max(peak - 0.8, 0.0);
    float shoulder = over / (over + 2.0);
    float scale = peak / (0.032 + peak * (0.78 + peak));
    scale += (clamp(headroom, 1.0, 4.0) - 1.0) * shoulder * shoulder / max(0.001, peak);
    return rgb * scale;
}

static inline float3 composite(FullscreenOut in, constant VjFrame &u,
                                texture2d<float, access::sample> hdr, float headroom) {
    if (u.blackout >= 0.999) return float3(0.0);
    constexpr sampler lin(address::clamp_to_edge, filter::linear);

    float2 uv = in.uv;
    uint fx_warp   = (u.fx_flags >> 0u) & 0xFu;
    uint fx_mirror = (u.fx_flags >> 4u) & 0xFu;
    uint fx_tile   = (u.fx_flags >> 12u) & 0xFu;
    uint fx_edge   = (u.fx_flags >> 20u) & 0x3u;
    uint fx_strobe = (u.fx_flags >> 22u) & 0x3u;

    // Stackable FX 1: LED Wall Tile Repeat Grid (seamless mirrored 2x2 or 3x3!)
    if (fx_tile > 0u) {
        float tiles = (fx_tile == 1u) ? 2.0 : 3.0;
        float2 t_uv = uv * tiles;
        float2 cell = floor(t_uv);
        float2 f = fract(t_uv);
        if (fmod(cell.x, 2.0) > 0.5) f.x = 1.0 - f.x;
        if (fmod(cell.y, 2.0) > 0.5) f.y = 1.0 - f.y;
        uv = f;
    }

    // Stackable FX 2: Horizontal / Quad Club Symmetry Mirror
    if (fx_mirror == 1u) {
        uv.x = abs(uv.x - 0.5) * 2.0;
    } else if (fx_mirror == 2u) {
        uv = abs(uv - 0.5) * 2.0;
    }

    // Stackable FX 3: Liquid Underwater Bass Ripple (fx_warp == 1)
    if (fx_warp == 1u) {
        float amp = 0.005 + u.bass * 0.011 + u.kick * 0.009;
        uv.x += sin(uv.y * 18.0 + u.time_sec * 3.2) * amp;
        uv.y += cos(uv.x * 16.0 - u.time_sec * 2.7) * amp;
    }

    float2 from_center = uv - 0.5;
    float dist = length(from_center);

    // Stackable FX 4: Tri-Axis Prism Split Refraction (fx_warp == 2)
    float ca_mul = (fx_warp == 2u) ? 4.2 : 1.0;
    float4 w = moods(u);
    float punch = impact(u, w);
    float ca = (0.0006 + u.chromatic * 0.0024 + punch * 0.0035) * dist * ca_mul;
    float2 dir = (dist > 0.0001) ? (from_center / dist) : float2(0.0);

    float r = hdr.sample(lin, uv + dir * ca).r;
    float g = hdr.sample(lin, uv + (fx_warp == 2u ? float2(-dir.y, dir.x) * ca * 0.55 : float2(0.0))).g;
    float b = hdr.sample(lin, uv - dir * ca).b;
    float3 col = float3(r, g, b);

    // Stackable FX 5: Sobel Neon Edge / Contour Sharpen (fx_edge == 1)
    float2 texel = float2(1.0) / max(float2(u.width, u.height), float2(1.0));
    if (fx_edge != 0u) {
        float2 eoff = texel * 2.0;
        float3 cL = hdr.sample(lin, uv - float2(eoff.x, 0.0)).rgb;
        float3 cR = hdr.sample(lin, uv + float2(eoff.x, 0.0)).rgb;
        float3 cU = hdr.sample(lin, uv - float2(0.0, eoff.y)).rgb;
        float3 cD = hdr.sample(lin, uv + float2(0.0, eoff.y)).rgb;
        float3 gx = cR - cL;
        float3 gy = cD - cU;
        float3 edge = sqrt(gx * gx + gy * gy) * (1.85 + u.high * 0.8 + u.snare * 0.9);
        col = col * 0.35 + edge;
    }

    // Bloom follows the scene's highlights. RT can also lift a quiet line.
    float rt = clamp(u.bloom_gain, 1.0, 2.0);
    float drive = smoothstep(0.12, 0.88, max(u.kick, u.bass * 0.85 + u.drop_flash));
    drive = max(drive, (rt - 1.0) * 0.68);
    if (drive > 0.01) {
        float radius = (1.5 + 2.5 * drive + 4.0 * w.y + punch * (3.0 + 4.5 * w.y)) * max(0.5, u.height / 1080.0);
        float3 bloom = float3(0.0);
        for (int i = 0; i < 8; i++) {
            float ang = float(i) * 0.78539816;
            float2 off = float2(cos(ang), sin(ang)) * texel * radius * ((i & 1) ? 1.0 : 0.5);
            float3 s = hdr.sample(lin, uv + off).rgb;
            bloom += s * smoothstep(0.06, 0.72, max(s.r, max(s.g, s.b)));
        }
        col += bloom * (drive * rt * (0.035 + 0.022 * w.y - 0.015 * w.w + 0.03 * punch));
    }

    float2 screen = in.uv - 0.5;
    col *= 1.0 - dot(screen, screen) * 0.94;

    // Only the explicit strobe mode introduces a periodic gate.
    float invert = saturate(u.invert_pulse);
    if (fx_strobe == 1u) {
        float pulse = smoothstep(0.55, 0.98, max(u.kick, max(u.snare * 0.95, u.drop_flash)));
        col += palette(u.time_sec * 0.5, u) * pulse * step(0.5, fract(u.time_sec * 16.0)) * 0.42;
    } else if (fx_strobe == 2u) {
        float punch = smoothstep(0.50, 0.95, max(u.snare, max(u.drop_flash, u.kick * 0.92)));
        invert = max(invert, punch * 0.85);
    }

    col = tone_map(max(col, 0.0), headroom);
    col = mix(col, 1.0 - saturate(col), invert);
    return col * saturate(1.0 - u.blackout);
}

fragment float4 composite_fs(
    FullscreenOut in [[stage_in]],
    constant VjFrame &u [[buffer(0)]],
    constant float &headroom [[buffer(1)]],
    texture2d<float, access::sample> hdr [[texture(0)]]
) {
    return float4(composite(in, u, hdr, headroom), 1.0);
}

fragment float4 record_fs(
    FullscreenOut in [[stage_in]],
    constant VjFrame &u [[buffer(0)]],
    texture2d<float, access::sample> hdr [[texture(0)]]
) {
    // BGRA8Unorm has no hardware transfer function. Encode SDR explicitly.
    float3 rgb = composite(in, u, hdr, 1.0);
    float3 sdr = select(12.92 * rgb, 1.055 * pow(rgb, float3(1.0 / 2.4)) - 0.055, rgb > 0.0031308);
    return float4(sdr, 1.0);
}
