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
    float drop_direction; // +1 forward, -1 lateral, 0 free
    float drop_reveal;    // deepest LT above half during a hold
    float drop_overdrive; // RT at release
    float drop_age;       // seconds from impact
    float drop_scale;     // 0.60..1.00, already applied to drop_flash
    uint burst_palette; // 1..8 selects the wave color, zero disables
    float squeeze, surface, coat, surface_age, scatter_age, coat_age;
    float gravity, rebound, pump, clock_sec;
};
static_assert(sizeof(VjFrame) == 416, "VjFrame must match vj_abi.h");

static inline float energy_trigger(constant VjFrame &u) {
    return saturate(u.bloom_gain - 1.);
}
static inline bool has_pressure(constant VjFrame &u) {
    return u.gravity > 0. || u.bloom_gain > 1. || u.pump > 0. || u.rebound != 0.;
}

static inline float4 moods(constant VjFrame &u) {
    return float4(u.mood_weights[0], u.mood_weights[1], u.mood_weights[2], u.mood_weights[3]);
}

// Blood integrates camera travel. The shader receives unscaled transients.
static inline float beat_gain(float4 w, float intensity) {
    return dot(w, float4(0.75, 0.45, 1.20, 1.10)) * sqrt(clamp(intensity, 0.4, 2.2));
}

// The eight sustained envelopes come from Blood. Soft saturation keeps a
// quiet voice legible and leaves space above it for the three attack cues.
static inline float voice(float level) {
    return level / (0.36 + level);
}

// Blood owns the gesture and echo clocks. Here a tap is 5/8 of full pressure.
static inline float charge(constant VjFrame &u) {
    return float(u.fx_flags >> 24u) * (1.0 / 255.0);
}

static inline float pressure(constant VjFrame &u) {
    return saturate(u.drop_flash * 0.625);
}

// The impulse and its smaller echo share pressure. Direction is a short
// front-loaded gesture, leaving the following beat open for another hit.
static inline float2 thrust(constant VjFrame &u) {
    float attack = 1.0 - smoothstep(0.035, 0.32, u.drop_age);
    return max(float2(u.drop_direction, -u.drop_direction), 0.0) * (attack * pressure(u));
}

// The synth has its own riser. A real release takes precedence over a roll.
static inline float roll_tension(constant VjFrame &u) {
    // Ringing snares typically pass through 0.15, 0.35 and 0.60.
    // Reach most of the silhouette change before the detector saturates.
    float t = saturate(1.07 * (u.buildup - 0.045));
    return (u.audio_source == 2u ? 0.0 : t * (2.0 - t))
         * (1.0 - saturate(u.drop_flash * 1.8)) * (1.0 - 0.22 * charge(u));
}

static inline float impact(constant VjFrame &u, float4 w) {
    float p = pressure(u);
    // Lounge coasts through the decay, Industrial snaps back to the grid.
    return p + 0.62 * w.y * (sqrt(p) - p) + 0.68 * w.w * (p * p - p);
}

static inline float focal_length(constant VjFrame &u, float4 w) {
    float recoil = beat_gain(w, u.intensity) * 0.085 * u.kick;
    float focus = 1.0 - 0.14 * u.squeeze - 0.19 * charge(u) + 0.12 * impact(u, w);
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
    signal = max(signal, max(charge(u), max(u.surface, max(u.particle_accent, u.coat))));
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
// X has its own short-lived points after the 16,384 ordinary seeds. Sample
// the previous scene only at birth. Later presses can fill vacant slots,
// but cannot rewind, recolor or redirect a spark already in flight.
// Position and velocity use screen heights, positive y down, like the lens.
// pos_life = (x, y, age, lifetime), vel_seed = (vx, vy, packed RGB, curvature).
static inline float2 unit_or(float2 v, float2 fallback) {
    return dot(v, v) > 1.e-8 ? v * rsqrt(dot(v, v)) : fallback;
}

static inline float3 source_light(texture2d<float> scene, float2 p, float2 scale) {
    constexpr sampler linearSampler(address::clamp_to_edge, filter::linear);
    return clamp(finite_light(scene.sample(linearSampler, .5 + p * scale, level(0)).rgb), 0., 8.);
}

static inline float radiance(float3 c) {
    return dot(c, float3(.30,.48,.22));
}

// Pose the subject with the same clock as the lens. Blood has already
// applied reserve, the next-beat echo and the cutoff to drop_flash.
// The lead arrives immediately and coasts. The tail carries the echo.
static inline float4 stroke(constant VjFrame &u) {
    float age = u.drop_age;
    float travel = .84 + .23*saturate((u.intensity-.4)/1.8);
    float f = pressure(u)*travel;
    float lead = f*(.76 + .62*smoothstep(0.,.105,age))*(1.-smoothstep(.16,.45,age));
    float trail = f*smoothstep(.045,.265,age);
    return float4(charge(u)*travel, lead, lead*max(-u.drop_direction,0.), trail);
}

// Inverse joint transform. The hood moves as one volume, while each
// strand lags progressively farther behind the thrust. Use the forward
// transform at particle birth so the points of contact travel with it.
template<bool forward, bool hood = false>
static inline float3 swim(float3 p, float4 a) {
    // Give the widening bell room above the fold at the point
    // of maximum lens compression. Contract vertically on the jet.
    float rise = .16*a.x + .41*a.y - .18*a.w;
    float scaleY = 1. + .63*a.y - .15*a.x;
    float y = forward ? p.y : (p.y-rise)*scaleY;
    float tip = hood ? 0. : saturate(y*.42);
    float bell = 1.-tip;
    float breadth = 1.+(.25+.48*tip)*a.x - .12*bell*a.y - .31*tip*a.w;
    float2 delta = float2(.94*a.z, -.32*a.y+.24*a.z)*bell
                 + tip*float2(.73*a.w-.25*a.y, .85*a.y-.68*a.w);
    float2 width = float2(breadth, breadth+.36*bell*a.y);
    p.xz = forward ? p.xz/width+delta : (p.xz-delta)*width;
    p.y = forward ? y/scaleY+rise : y;
    return p;
}

// Start on the bell or one of the nine tendrils. Undo jelly_space's turn and tilt,
// then find the actual lit strand in the retained scene. The search also
// accounts for the moving lens, surface pulse and camera steering.
static inline float2 tendril(float2 seed, constant VjFrame &u) {
    float t = u.time_sec;
    float draw = roll_tension(u);
    bool bell = seed.x < .42;
    float h = .08 + 2.39*saturate((seed.x-.42)/.58);
    float a = (floor(9. * seed.y) + .5) * (6.2831853 / 9.);
    float flex = voice(u.bands[2]), flow = voice(u.bands[3]);
    float pulse = 1. + .075*sin(t*2.6) + u.kick*.17 + voice(u.bands[1])*.13 + pressure(u)*.12;
    float spread = .84*pulse - h*.14 + (.10+.085*flex)*sin(h*3.1-t*2.5+2.4*flow);
    float bundle = .14 + .50*exp2(-5.*h) + .04*sin(h*6.+t*5.);
    float2 drift = h*float2(sin(h*2.15-t*1.8+flow*1.5),cos(t+h*2.4+flow))*(.065+.19*flex);
    float2 tip = mix(spread, bundle, draw)*float2(cos(a),sin(a)) - drift*(1.-.96*draw);
    float3 p = float3(tip.x, h, tip.y);
    if (bell) {
        float radius = 1.18*pulse*(1.-.28*draw);
        float angle = (.045+.91*seed.y)*3.14159265;
        p = radius * float3(cos(angle),-sin(angle)/(1.28+.15*u.kick-.54*draw),0.);
    }
    if (u.drop_flash > 0. || charge(u) > 0.) p = swim<true>(p, stroke(u));
    p.yz = rot2(-.24-.12*cos(.48*t))*p.yz;
    p.xy = rot2((.15-.22*sin(.72*t))*(1.-draw))*p.xy;
    p += float3(.42*sin(.68*t)-u.cam_x, -.44+.17*cos(.72*t)-u.cam_y,
                5.48+.74*sin(u.cam_z*.32)-.29*voice(u.bands[0]));
    return rot2(-u.cam_roll)*p.xy * (focal_length(u, moods(u))/max(1., p.z));
}

// Along the sampled contour first, then away from it. Pick a world once at
// birth during morphs. Old sparks finish their arc while new ones take over.
static inline float3 shed_motion(uint world, float2 p, float2 edge, float fan,
                                 float side, float roll, float junction, bool bell) {
    float2 up = rot2(-roll)*float2(0,-1);
    float2 right = float2(-up.y, up.x);
    float2 radial = unit_or(p, right);
    float2 orbit = float2(-radial.y,radial.x);
    float2 tangent = edge * copysign(1., dot(edge,orbit));
    float2 axis = abs(dot(edge,up)) > .707 ? up : right;
    float2 v;
    float turn = fan;
    switch (world) {
        case 0u: // A short corkscrew down the tunnel wall towards the lens.
            v = radial*(.42+.52*length(p)) + tangent*.22 + orbit*(.20+.17*fan);
            turn = -.55;
            break;
        case 1u: // Flakes shear off the faces of the crystal.
            v = .52*edge*side + .16*up + .13*fan*right;
            break;
        case 2u: // Follow the nearer of the two lattice axes.
            v = .62*axis*side + .07*edge*fan;
            break;
        case 3u:
            v = .68*orbit + .21*tangent - .18*radial;
            turn = 2.5;
            break;
        case 4u: // Drift sideways from the trailing tentacles, then float.
            v = right*(.30*side+.06*fan) - up*(.43+.08*fan) + .06*tangent;
            if (bell) v = right*(.40*side+.045*fan) + up*(.22+.09*fan) + .055*tangent;
            turn = side*(bell ? -3.0 : 3.2);
            break;
        case 5u:
            v = .28*up + .16*edge*side + .11*right*fan;
            turn = 2.*fan;
            break;
        case 6u:
            v = .44*edge*side + .23*right;
            turn = 2.1*fan;
            break;
        case 7u:
            v = .36*edge*side + .11*fan*up;
            turn = 3.2*fan;
            break;
        case 8u: // Follow the beam. Sister sparks diverge at bright crossings.
            v = rot2(fan*(.055+.32*junction)) * edge * side * .98;
            turn = -2.7*fan*junction;
            break;
        case 9u:
            v = axis * side * .86;
            turn = 0.;
            break;
        case 10u:
            v = .38*tangent + .23*orbit + .21*radial*fan;
            turn = -1.6;
            break;
        default: // Eclipse corona
            v = -.52*orbit - .21*tangent + .10*radial;
            turn = -1.5;
            break;
    }
    return float3(v, turn);
}

static inline Particle shed(Particle pt, uint id, constant VjFrame &u, texture2d<float> scene) {
    if (u.particle_accent <= 0. || u.blackout >= .999) return Particle{};
    float dt = clamp(u.dt_sec,.001,.05);
    if (pt.pos_life.z + dt < pt.pos_life.w) {
        pt.pos_life.z += dt;
        pt.vel_seed.xy = rot2(-pt.vel_seed.w*dt) * pt.vel_seed.xy;
        pt.pos_life.xy += pt.vel_seed.xy * dt;
        return pt;
    }
    // Attack, then a slow continuous trickle. The final .65 * .43 seconds
    // of a release always cover the lifetime of the youngest remaining spark.
    if (u.particle_accent < .65) return Particle{};
    bool hit = u.scatter_age == 0.;
    float clock = fract(u.time_sec*.37) * 653.;
    uint cluster = u.scene_a == 8u ? id/2u : id;
    float3 group = hash31(float(cluster)*2.41 + clock);
    if (group.x >= (hit ? .068 : dt*.27)) return Particle{};
    float3 seed = hash31(float(id)*.93 + clock + 97.);
    float3 site = hash31(float(cluster)*3.84 + clock + 11.);
    uint world = site.z < u.scene_morph ? u.scene_b : u.scene_a;
    float2 scale = float2(u.height/max(u.width,1.),1.);
    float2 p = (group.yz-.5) * .88 / scale;
    if (world == 4u) {
        p = tendril(group.yz,u);
    } else if (world == 0u || world == 11u) {
        float a = group.y * 6.2831853;
        float2 axis = float2(cos(a),sin(a));
        float edge = .43 / max(abs(axis.x*scale.x),abs(axis.y));
        p = axis * mix(.19,edge,group.z);
    } else if (length(p) < .16) {
        p += unit_or(p,float2(1,0)) * .15;
    }
    float2 border = .47 / scale;
    p = clamp(p,-border,border);
    // Find a local luminous contour, not the brightest point in the frame.
    float2 start = p;
    float3 pigment = source_light(scene,p,scale);
    float best = radiance(pigment);
    for (int j=0; j<8; ++j) {
        float2 offset = (hash31(site.x*91.+float(j)*3.9).xy-.5) * (world == 4u ? .13 : .18);
        float3 c = source_light(scene,start+offset,scale);
        float level = radiance(c);
        if (level > best) { best = level; pigment = c; p = start+offset; }
    }
    // The gradient normal gives the beam or ridge tangent in screen space.
    float2 dx = float2(.006,0), dy = dx.yx;
    float2 grad = float2(radiance(source_light(scene,p+dx,scale)-source_light(scene,p-dx,scale)),
                         radiance(source_light(scene,p+dy,scale)-source_light(scene,p-dy,scale)));
    float2 edge = unit_or(float2(-grad.y,grad.x),float2(cos(site.y*6.28),sin(site.y*6.28)));
    float fan = (float(id%2u)-.5)*1.52 + .28*(seed.y-.5);
    float side = site.y > .5 ? 1. : -1.;
    // A bright cross-beam has light on both sides of the local axis.
    float junction = 0.;
    if (world == 8u) {
        float2 normal = float2(-edge.y,edge.x)*.018;
        float across = min(radiance(source_light(scene,p+normal,scale)),
                           radiance(source_light(scene,p-normal,scale)));
        junction = smoothstep(.055,.65,best)*smoothstep(.02,.30,across);
    }
    // At peak tension the nine tentacles bunch together. Send the motes
    // off the nearer flank so their tips can clear the luminous column.
    if (world == 4u) {
        float across = dot(p,rot2(-u.cam_roll)*float2(1.,0.));
        float center = (.42*sin(.68*u.time_sec)-u.cam_x)*focal_length(u,moods(u))/5.48;
        if (abs(across-center) > .015) side = copysign(1.,across-center);
    }
    float3 path = shed_motion(world,p,edge,fan,side,u.cam_roll,junction,group.y < .42);
    float motion = (.65+.64*seed.x) * (.92 + .11*sqrt(u.intensity) + .10*u.mid);
    float2 velocity = path.xy * motion;
    // The first frame already has a short wake whose tail touches the source.
    float2 offset = unit_or(velocity,edge)*(.042+.032*seed.y);
    float life = .176+.097*seed.y;
    float peak = max(pigment.r,max(pigment.g,pigment.b));
    float3 color = pigment / max(peak,.001);
    color = mix(rim_light(moods(u)),color,smoothstep(.001,.025,peak));
    // Brightness never controls the number, lifetime or power of the
    // offspring. Retain the hue only. RGB8 fits exactly in a float.
    float rgb = dot(round(saturate(color)*255.),float3(1.,256.,65536.));
    if (world == 4u) rgb = -rgb; // keep the softer Jelly profile through a morph
    return Particle{float4(p+offset,0.,life),float4(velocity,rgb,path.z)};
}

kernel void update_particles(
    device Particle *particles [[buffer(0)]],
    constant VjFrame &u [[buffer(1)]],
    texture2d<float> scene [[texture(0)]],
    uint gid [[thread_position_in_grid]]
) {
    if (gid >= 16384u) {
        particles[gid] = shed(particles[gid], gid - 16384u, u, scene);
        return;
    }

    Particle pt = particles[gid];
    float3 p = pt.pos_life.xyz;
    float life = pt.pos_life.w;
    float3 v = pt.vel_seed.xyz;
    float seed = pt.vel_seed.w;

    float dt = clamp(u.dt_sec, 0.001, 0.05);
    // This motion clock is local to the original 3D particles. The
    // separate X pool keeps its fixed lifetime and release semantics.
    dt *= clamp(1.-.64*u.gravity + (1.-u.gravity)*(.62*energy_trigger(u) + .38*u.pump) + .52*u.rebound, .34, 2.2);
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
    ) * (0.65 + voice(u.bands[3]) * 1.75 + voice(u.bands[6]) * 0.75);

    // Kick, Snare & Hi-Hat percussion shockwave impulses
    float gather = charge(u);
    float punch = impact(u, w);
    float shock = (u.kick * 2.2 + u.snare * 1.8 + punch * 7.2) * beat_gain(w, inten);
    float3 radial = float3(p.xy / r, -0.45) * shock;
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
    float2 push = thrust(u);
    radial.xy *= 1.0 - 0.62 * push.x - 0.49 * push.y;
    radial.x += push.y * (14.0 + 6.0 * seed);
    radial.z -= (push.x + 0.6 * u.drop_reveal * punch) * (9.0 + 7.0 * seed);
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

template<bool Strike>
static inline float sdf_tunnel(float3 p, constant VjFrame &u, float4 aPose) {
    float draw = roll_tension(u);
    float aperture = 1.0 - 0.57 * draw;
    // The mouth gives way first. Carry the spring down the bore at
    // roughly one rib per 36 ms, leaving the far collar to answer.
    if (Strike) {
        float z = p.z - u.cam_z;
        float front = saturate((6.0 + 60.*u.drop_age - z)*.30);
        float far = saturate(1.-abs(z-11.)*.24);
        float reach = front*(.79*aPose.y - .20*aPose.z);
        aperture *= 1. - .27*aPose.x*saturate(1.3-.11*z) + reach + far*.94*aPose.w;
        p.x -= front*aPose.z*1.35;
    }
    float body = voice(u.bands[1]);
    float flex = voice(u.bands[2]);
    float flow = voice(u.bands[3]);
    float twist = p.z * 0.14 + (p.z - u.cam_z) * (flow * 0.090 + draw * 0.19) + u.time_sec * 0.25;
    p.xy = rot2(twist) * p.xy;
    p.xy *= float2(1.0 - flex * 0.11, 1.0 + flex * 0.14);
    p.xy = kfold(p.xy, u.symmetry);

    float3 q = p;
    q.z = fmod(q.z + 1000.0, 2.2) - 1.1;

    float wall = (2.65 + 0.35 * sin(p.z * 0.8 + u.time_sec * 2.0) + body * 0.55) * aperture - length(p.xy);
    float open = body * 0.34 + u.kick * 0.20;
    float3 b = abs(q - float3((1.55 + open) * aperture, 0.0, 0.0))
             - float3(0.18 + body * 0.10, 0.14, 0.72) * float3(aperture, aperture, 1.0);
    float strut = length(max(b, 0.0)) + min(max(b.x, max(b.y, b.z)), 0.0);
    float ring = abs(length(float2(length(p.xy) - (1.85 + open) * aperture, q.z)) - 0.10);

    return min(min(abs(wall) + 0.04, strut), ring);
}

// Shared between both distance fields throughout a morph. Calculate
// sustained controls once, outside the march, and keep attacks independent.
struct Motion {
    float body, flex, flow, edge, draw;
    float4 pose;
};

template<bool Strike>
static inline float sdf_fractal(float3 p, constant VjFrame &u, Motion m) {
    float3 q = p;
    q.z = fmod(q.z + 1000.0, 6.0) - 3.0;
    q.xy = rot2(u.time_sec * 0.35 + m.flow * 0.65 + q.z * m.draw * 0.31) * q.xy;
    q.yz = rot2(u.time_sec * 0.27 - m.flex * 0.52) * q.yz;

    float scale = 1.0;
    float fold_offset = 1.05 + m.body * 0.32 + u.kick * 0.20 - 0.23 * m.draw;
    // Offset the outer fold at its seam. The child folds counter-rotate
    // on the tail, leaving the large facets still during the answer.
    float hinge = Strike ? .86*m.pose.y - .45*m.pose.x : 0.;
    if (Strike) {
        q.x -= m.pose.z*.74;
        q.z -= hinge*(.52 + .28*abs(q.x));
    }
    for (int i = 0; i < 4; i++) {
        q = abs(q) - float3(fold_offset * 0.55);
        q.xy = rot2(0.65 + m.flex * 0.21) * q.xy;
        float angle = 0.45 + m.flow * 0.12;
        if (Strike) angle += i == 0 ? hinge : (i == 1 ? .46*hinge : -.76*m.pose.w);
        q.xz = rot2(angle) * q.xz;
        float r2 = dot(q, q);
        float k = clamp(1.35 / max(r2, 0.18), 0.75, 2.2);
        q *= k;
        scale *= k;
    }
    float crystal = (length(q) - 0.65) / scale;

    float3 g = p * 1.15 + float3(p.xy * (0.26 * m.draw), u.time_sec * 0.5);
    if (Strike) g.z -= hinge * abs(g.x) * .51;
    float gyroid = abs(dot(sin(g), cos(g.yzx))) / 1.15 - (0.024 + m.edge * 0.025);

    return max(min(crystal, gyroid), 1.4 - 0.48 * m.draw - length(p.xy));
}

template<bool Strike>
static inline float sdf_lattice(float3 p, constant VjFrame &u, Motion m) {
    float3 q = p;
    float sway = (0.66 + 0.72 * m.flex) * (1.0 - 0.76 * m.draw);
    if (Strike) {
        // A travelling bend, anchored on the near row. Far joints spring
        // back as the tail reaches them. Shear before repeating the cell.
        float z = p.z - u.cam_z;
        float bend = saturate(1.95 + 14.*u.drop_age - .48*z)*m.pose.y
                   - saturate(.32*z - .53)*m.pose.w;
        sway *= 1. - .88*m.pose.x;
        q.y -= bend*(.91 - .33*abs(q.x));
        q.x -= .82*m.pose.z + .34*bend*q.y;
        q.z += bend*.62*clamp(q.y,-1.6,1.6);
    }
    q.x += sin(q.z * 0.45 + u.time_sec * 1.2 + m.flow * 1.5) * sway;
    q.y += cos(q.z * 0.38 - u.time_sec * 0.9 + m.flow) * sway;
    q.xy *= 1.0 + 0.39 * m.draw;

    float3 cell = fmod(q + 1000.0, 2.8) - 1.4;
    float bx = length(cell.yz) - (0.09 + m.body * 0.085);
    float by = length(cell.xz) - (0.09 + m.flex * 0.075);
    float bz = length(cell.xy) - (0.09 + m.edge * 0.065);
    float beams = min(bx, min(by, bz));
    float orb = length(cell) - (0.24 + m.body * 0.22 + m.draw * 0.17 + u.kick * 0.24 + pressure(u) * 0.25);

    float corridor = 0.85 - length(p.xy);
    return max(min(beams, orb), corridor);
}

template<bool Strike>
static inline float sdf_vortex(float3 p, constant VjFrame &u, Motion m) {
    float3 q = p;
    if (Strike) q.x -= .51*m.pose.z;
    float r = length(q.xy);
    float angle = polar_angle(q.xy);

    float swirl = angle + (2.2 + 1.8 * m.draw) / (r + 0.45) - u.time_sec * 1.2 - m.flow * 1.1 + q.z * 0.35;
    float twist = 0.;
    if (Strike) {
        // Twist the inner ribbon before the ridges. The outer tips catch
        // up against the direction of travel without touching camera roll.
        float tip = saturate((r-1.24)*.92);
        twist = (.94*m.pose.x - 1.62*m.pose.y*(1.-.58*tip))/(r+.45)
              + .73*tip*m.pose.w;
        swirl += twist;
        r *= (1. + .16*m.pose.x - .22*m.pose.y);
    }
    float arms = sin(swirl * floor(max(u.symmetry, 3.0))) * (0.23 + m.flex * 0.30);

    float3 tq = q;
    tq.z = fmod(tq.z + 1000.0, 3.0) - 1.5;
    float torus = length(float2(r - (1.7 + arms + m.body * 0.40 + u.kick * 0.3 - m.draw * 0.40), tq.z)) - (0.13 + m.body * 0.11);

    float2 hp = rot2(q.z * 0.65 - u.time_sec * 1.4 + m.draw * 0.44 * (q.z - u.cam_z) + twist) * q.xy;
    if (Strike) hp *= 1. + .21*m.pose.x - .28*m.pose.y;
    hp = kfold(hp, max(u.symmetry, 4.0));
    float ribbon = length(hp - float2(1.25 - 0.27 * m.draw + 0.35 * sin(q.z + u.time_sec + m.flow), 0.0)) - (0.06 + m.edge * 0.05);

    return min(torus, ribbon);
}

static inline float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / max(k, 0.001), 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

// Scene 4 (Key 5): Bioluminescent Jellyfish & Undulating Tentacle Reef (Organic)
static inline float3 jelly_space(float3 p, constant VjFrame &u, float draw) {
    // Let the reef pass the camera while the bell drifts in and out of view.
    // A side view keeps the tentacles visible even at the peak of a contraction.
    float t = u.time_sec;
    float3 cell = p - float3(0.42 * sin(0.68 * t), -0.44 + 0.17 * cos(0.72 * t),
                             u.cam_z + 5.48 + 0.74 * sin(u.cam_z * 0.32));
    cell.xy = rot2((0.22 * sin(0.72 * t) - 0.15) * (1.0 - draw)) * cell.xy;
    cell.yz = rot2(0.24 + 0.12 * cos(0.48 * t)) * cell.yz;
    return cell;
}

template<bool Strike>
static inline float sdf_jelly(float3 p, constant VjFrame &u, float4 aPose) {
    float3 q = p;
    float draw = roll_tension(u);
    float3 cell = jelly_space(p, u, draw);
    if (Strike) cell = swim<false>(cell, aPose);
    float t = u.time_sec;
    float pulse = 1.0 + 0.075 * sin(t * 2.6) + u.kick * 0.17 + voice(u.bands[1]) * 0.13 + pressure(u) * 0.12;
    float a = polar_angle(cell.xz);
    float rib = cos(a * 12.0 + cell.y * 1.6 + t * 0.65);
    float r = length(cell.xz);
    float skirt = 0.09 * rib + 0.06 * sin(a * 6.0 - t * 2.2);
    float shell = length(float2(r, cell.y * (1.28 + 0.15 * u.kick - 0.54 * draw))) - 1.18 * pulse * (1.0 - 0.28 * draw);
    float bell = max(abs(shell - 0.055 * rib * smoothstep(0.1, 1.0, r)) - 0.026, cell.y - skirt);
    float hem = length(float2(shell - 0.055 * rib, cell.y - skirt)) - 0.036;
    bell = min(bell, hem);

    float h = max(cell.y, 0.0);
    float flex = voice(u.bands[2]);
    float flow = voice(u.bands[3]);
    float2 drift = h * float2(sin(h * 2.15 - t * 1.8 + flow * 1.5), cos(t + h * 2.4 + flow)) * (0.065 + 0.19 * flex);
    float2 tp = kfold(cell.xz + drift * (1.0 - 0.96 * draw), 9.0);
    float spread = 0.84 * pulse - h * 0.14 + (0.10 + 0.085 * flex) * sin(h * 3.1 - t * 2.5 + 2.4 * flow);
    float bundle = 0.14 + 0.50 * exp2(-5.0 * h) + 0.04 * sin(h * 6.0 + t * 5.0);
    tp.x -= mix(spread, bundle, draw);
    tp.y += (0.09 - 0.07 * draw) * cos(h * 4.5 + t * 2.4 - flow * 2.0);
    float tentacle = length(tp) - (0.034 + voice(u.bands[5]) * 0.016 + 0.018 * draw) * saturate(1.2 - (0.35 - 0.16 * draw) * h);
    tentacle = max(tentacle, max(-0.28 - cell.y, h - 2.75 - 0.26 * sin(4.0 * a + t)));

    // Smooth-blended organic drifting plankton orbs
    float3 orb_p = fmod(q + float3(0.0, sin(u.time_sec * 0.6) * 0.8, 0.0) + 1000.0, 2.6) - 1.3;
    float plankton = length(orb_p) - (0.14 + u.bass * 0.10);

    float d = smin(bell, tentacle, 0.25);
    return min(d, max(plankton, 1.15 - length(p.xy)));
}

// Scene 5 (Key 6): Breathing Organic Coral & Cellular Metaball Cavern (Organic)
template<bool Strike>
static inline float sdf_coral(float3 p, constant VjFrame &u, Motion m) {
    float3 q = p;
    // Multi-octave organic domain warp (feels like living tissue / reef)
    float t = u.time_sec * 0.65 + m.flow * 0.72;
    q += (0.34 + m.flex * 0.28) * sin(q.yzx * 0.85 + float3(t, -t * 0.8, t * 1.1));
    q += 0.20 * cos(q.zxy * 1.9 - float3(t * 1.3, t, -t * 0.9)) * (0.7 + m.flex * 0.8);

    float opening = 0.;
    if (Strike) {
        // Thin the wall from its foot to its crown. The lip has a slower
        // closing motion so the light stays visible through the top pores.
        float crown = saturate(.5+.22*q.y);
        opening = m.pose.y*saturate(1.1+8.*u.drop_age-1.65*crown)
                + m.pose.w*crown*.69 - (.82-.58*crown)*m.pose.x;
        q.x -= .67*m.pose.z;
        q.xy *= 1.-.19*opening;
        q.z += .57*opening;
    }

    // Living gyroid coral reef walls
    float g1 = dot(sin(q * 1.05), cos(q.yzx * 1.05));
    float g2 = dot(sin(q * 2.25 + t * 0.5 + m.draw * 2.0), cos(q.zxy * 2.25)) * 0.35;
    float coral = abs(g1 + g2) * 0.48 - (0.105 + m.body * 0.13 + m.draw * 0.054 + u.kick * 0.10);

    if (Strike) coral += min(.135*opening, .079 + .092*m.body + .065*u.kick);
    // Smooth-blended floating metaball pods pulsing along the corridor
    float3 pod = p;
    pod.z = fmod(pod.z + 1000.0, 4.0) - 2.0;
    float3 a = float3(sin(t * 1.4) * 1.3, cos(t * 1.1) * 1.1, 0.0);
    float3 b = float3(-cos(t * 1.2) * 1.3, sin(t * 1.5) * 1.1, 0.4);
    if (Strike) {
        pod.y -= .60*opening;
        pod.x -= .48*m.pose.z;
    }
    float pod_a = length(pod - a) - (0.38 + m.draw * 0.24 + u.kick * 0.22);
    float pod_b = length(pod - b) - (0.34 + m.body * 0.24 + m.draw * 0.22);
    float pods = smin(pod_a, pod_b, 0.55);

    float corridor = 1.07 - m.draw * 0.39 - length(p.xy);
    return max(smin(coral, pods, 0.35), corridor);
}

// Scene 6 (Key 7): Flowing Cosmic Nebula & Silk Aurora Tendrils (Organic)
template<bool Strike>
static inline float sdf_nebula(float3 p, constant VjFrame &u, Motion m) {
    float3 q = p;
    float t = u.time_sec * 0.55 + 0.82 * m.flow;
    q.xy = rot2((q.z - u.cam_z) * 0.21 * m.draw + q.z * 0.12 + sin(t * 0.6) * 0.45) * q.xy;

    if (Strike) {
        // Tight pleats loosen into one broad billow. Each sheet samples a
        // different part of the fold, with a final lift in the back layer.
        float fold = 1. + .66*m.pose.x - .30*m.pose.y;
        q.xy *= fold;
        q.x -= .78*m.pose.z;
        q.z += .95*m.pose.y;
    }

    // Undulating silky aurora sheets warped smoothly through 3D space
    float w1 = sin(q.x * (1.1 + 0.9 * m.draw) + q.z * 0.55 + t * 1.4) * (0.65 + m.body * 0.45)
             + cos(q.z * 0.9 - t * 1.1) * (0.35 + m.flex * 0.35);
    if (Strike) w1 += m.pose.y*(1.15 - .43*abs(q.x));
    float sheet1 = abs(q.y - w1 + 1.15 - 0.34 * m.draw) - (0.04 + m.edge * 0.03);

    float w2 = cos(q.y * (1.05 + 0.9 * m.draw) - q.z * 0.50 + t * 1.2) * (0.65 + m.flex * 0.45)
             + sin(q.z * 0.8 + t * 0.9) * (0.35 + m.body * 0.35);
    if (Strike) w2 += (.66*m.pose.y + .49*m.pose.w)*(.89-.37*q.y);
    float sheet2 = abs(q.x - w2 - 1.15) - (0.04 + m.edge * 0.03);

    // Secondary mirrored silk ribbon with soft organic pinch
    float w3 = sin((q.x + q.y) * 0.85 + q.z * 0.45 - t * 1.6) * (0.85 + u.kick * 0.35);
    if (Strike) w3 -= .96*m.pose.w;
    float sheet3 = abs(q.y + w3 - 1.25 + 0.34 * m.draw) - 0.045;

    float d = smin(sheet1, sheet2, 0.45);
    d = smin(d, sheet3, 0.45);
    return max(d, 0.72 - length(p.xy));
}

// Scene 7 (Key 8): Living Mycelium / Botanical Neural Canopy (Organic)
template<bool Strike>
static inline float sdf_mycelium(float3 p, constant VjFrame &u, Motion m) {
    float3 q = p;
    float t = u.time_sec * 0.45 + m.flow * 1.1;
    float sway = (0.33 + 0.38 * m.flex) * (1.0 - 0.78 * m.draw);
    q.x += sin(q.y * 0.7 + q.z * 0.35 + t) * sway;
    q.y += cos(q.x * 0.7 - q.z * 0.30 + t * 0.9) * sway;

    q.xy *= 1.0 + 0.38 * m.draw;
    float3 cell = fmod(q + 1000.0, 3.2) - 1.6;
    float3 bow = float3(1.);
    if (Strike) {
        // Resolve the three forks independently in local coordinates.
        // Tension reaches the tips last. Only the tips answer the echo.
        float3 tip = saturate(abs(cell)*.625);
        float3 straighten = saturate(1.25+8.*u.drop_age-1.54*tip);
        bow += (.47+.67*tip)*m.pose.x - .95*straighten*m.pose.y
             + 1.22*tip*tip*m.pose.w;
        cell.x -= (.38+.42*tip.y)*m.pose.z;
        cell.z += .28*m.pose.y;
    }
    // Curved organic vine/axon filaments connecting nodes smoothly
    float v1 = length(cell.xy - bow.z*float2((0.35 - 0.22 * m.draw) * sin(cell.z * 1.8 + t), 0.35 * cos(cell.z * 1.8 - t))) - (0.055 + m.edge * 0.035);
    float v2 = length(cell.yz - bow.x*float2(0.35 * cos(cell.x * 1.8 - t), (0.35 - 0.22 * m.draw) * sin(cell.x * 1.8 + t))) - (0.055 + m.flex * 0.035);
    float v3 = length(cell.xz - bow.y*float2((0.35 - 0.22 * m.draw) * sin(cell.y * 1.8 + t), 0.35 * cos(cell.y * 1.8 + t))) - (0.055 + m.body * 0.040);
    float vines = smin(v1, smin(v2, v3, 0.22), 0.22);

    // Glowing synaptic spore bulbs where tendrils intersect
    float spore = length(cell) - (0.22 + 0.21 * m.body + 0.22 * m.draw + u.kick * 0.22 + pressure(u) * 0.18);

    float corridor = 0.88 - length(p.xy);
    return max(smin(vines, spore, 0.28), corridor);
}

// Scene 8 (Key 9): Volumetric Nightclub Laser Stage (RenderWave-inspired)
template<bool Strike>
static inline float sdf_laser_stage(float3 p, constant VjFrame &u, float4 aPose) {
    float3 q = p;
    q.z = fmod(q.z + 1000.0, 4.4) - 2.2;
    float draw = roll_tension(u);

    // Pivot about the two truss mounts. The nearest fixtures swing
    // first, with the rear row free to answer behind the open doors.
    float close = saturate(1.55 - .145*(p.z - u.cam_z));
    float hinge = aPose.y*close + aPose.w*(1. - close);
    float width = (1.04*aPose.x + 2.11*hinge) * (.62 + .38*close);
    if (Strike) q.x -= .96*aPose.z*close;

    // Sweeping overhead fan of razor-thin club laser beams anchored to ceiling rig emitters
    float sweep = sin(u.time_sec * 1.15 + voice(u.bands[3]) * 0.95) * (0.57 - 0.51 * draw);
    float3 lp = q - float3(0.0, 2.35, 0.0);
    if (Strike) {
        lp.x -= copysign(width, q.x);
        lp.x *= 1. + .82*aPose.x;
        lp.xy = rot2(sweep*(1.-.95*aPose.x)) * lp.xy;
    } else {
        lp.xy = rot2(sweep) * lp.xy;
    }
    // Polar fan of 7 crisp laser sheets radiating downward
    float ang = polar_angle(float2(-lp.y, lp.x));
    float fan_n = 7.0 + floor(clamp(u.symmetry * 0.5, 0.0, 4.0));
    float sector = (2.80 + 0.68 * voice(u.bands[1]) + 0.17 * u.kick) * (1.0 - 0.34 * draw) / fan_n;
    float fa = abs(fract(ang / sector + 0.5) - 0.5) * sector;
    float beam_r = length(lp.xy);
    float laser_fan = length(float2(fa * beam_r, lp.z)) - (0.018 + voice(u.bands[5]) * 0.022 + u.snare * 0.015);
    // Pull the overhead sheets to the sides. The full fan opens again
    // on release, including the space reserved for the drop in the middle.
    laser_fan = max(laser_fan, abs(ang) - 3.2);
    laser_fan += 0.40 * draw * draw * (1.0 - smoothstep(0.08, 1.05, abs(q.x)));

    // Side cross-rig strobe beams sweeping in opposite phase
    float3 side_p = float3(abs(q.x) - 2.6, q.y, q.z);
    side_p.xy = rot2(-sweep * 0.85 + 0.55) * side_p.xy;
    if (Strike) side_p.y -= (.94*hinge - .43*aPose.x)*side_p.x;
    float side_beam = length(float2(side_p.y, side_p.z)) - (0.022 + u.kick * 0.035);

    // Horizontal liquid-sky laser scan plane rising/falling with vocals & bass
    float plane_y = sin(u.time_sec * 1.6 + q.z * 0.9) * (0.65 + u.bass * 0.55) - 0.55;
    float scan_plane = abs(q.y - plane_y) - (0.014 + voice(u.bands[2]) * 0.016);
    // Modulate plane into crisp laser slats
    float slats = abs(sin(q.x * 3.8 + u.time_sec * 2.5)) * 0.12;
    float liquid_sky = max(scan_plane, slats - 0.04);

    // Part the low scan plane too, leaving the distant bays visible.
    if (Strike) {
        float gap = width - abs(q.x);
        laser_fan += .78*max(0.,gap);
        liquid_sky += .58*max(0.,gap);
    }

    // Overhead truss ring framing the stage
    float truss = abs(length(float2(length(p.xy) - (2.85 + u.kick * 0.2), q.z)) - 0.06);

    return min(min(laser_fan, side_beam), min(liquid_sky, truss));
}

// Scene 9 (Key 10 / -): Cyberpunk PCB Circuit Canyon
template<bool Strike>
static inline float sdf_circuit(float3 p, constant VjFrame &u, Motion m) {
    float3 q = p;
    // A shallow banking turn follows the circuit without a second
    // trigonometric evaluation for every step along the ray.
    float ripple = sin((q.z - u.cam_z) * 0.72 + u.time_sec + 1.7 * m.flow);
    float bank = ripple * 0.28 * m.flex + 0.46 * m.flow;
    q.xy = (q.xy + float2(q.y, -q.x) * bank) * (rsqrt(1.0 + bank * bank) * (1.0 + 0.21 * m.draw));
    float3 a = abs(q);
    float wall_dist = 2.15 + m.body * 0.32 - max(a.x, a.y);

    // Quantized orthogonal PCB grid coordinates on the canyon walls
    float2 grid_uv = (a.x > a.y) ? float2(q.y, q.z) : float2(q.x, q.z);
    float2 cell_id = floor(grid_uv * 1.25);
    float2 cell_f = fract(grid_uv * 1.25) - 0.5;
    // Step the switch along successive rows. A quarter turn routes
    // diagonal traces onto the cross bus, then briefly sends a return
    // down the opposite leg. The center rails share the same contacts.
    float relay = 0.;
    if (Strike) {
        float row = (cell_id.y + .5)*.8 - u.cam_z;
        float lead = m.pose.y*saturate(1.55+19.*u.drop_age-.53*row);
        relay = lead - .78*m.pose.w*saturate(.42*row-.88);
        wall_dist += .47*relay - .32*m.pose.x;
        cell_f *= 1.+.93*m.pose.x;
        cell_f.x -= .27*m.pose.z;
    }

    // Pseudo-random per-cell circuit orientation (90 deg & 45 deg traces)
    float h = fract(sin(dot(cell_id, float2(127.1, 311.7))) * 43758.5453);
    float2 tf = (h > 0.5) ? float2(cell_f.x, cell_f.y) : float2(cell_f.y, -cell_f.x);
    float trace_line = min(abs(tf.x), abs(tf.y));
    float diag_trace = abs(tf.x + tf.y) * 0.7071;
    float trace = (h > 0.72) ? diag_trace : trace_line;
    if (Strike) {
        float elbow = max(min(abs(tf.x),abs(tf.y)), max(-tf.x,-tf.y));
        trace = mix(trace, elbow, saturate(abs(relay)*1.33));
    }

    // Solder pad vias at trace junctions pulsing on snare/hat hits
    float via = length(cell_f) - (0.10 + u.snare * 0.06 + m.edge * 0.05);
    float pcb_relief = min(trace - 0.045, via);

    // Combine canyon walls with raised luminous circuit traces
    float canyon = max(abs(wall_dist) - 0.05, pcb_relief * 0.45);

    // Pulsing floating data bus rails rushing down the center
    float rail = 1.25 + u.kick * 0.16 - m.draw * 0.36;
    float3 rail_p = float3(abs(q.xy) - rail, fmod(q.z + 1000.0, 1.6) - 0.8);
    if (Strike) {
        rail_p.xy += float2(.31*m.pose.x-.61*relay,.31*m.pose.x-.52*m.pose.z);
        rail_p.xz = mix(rail_p.xz, float2(rail_p.z,-rail_p.x), saturate(abs(relay)));
    }
    float3 rb = abs(rail_p) - float3(0.055 + m.body * 0.06, 0.055, 0.55 + 0.16 * m.draw);
    float rails = length(max(rb, 0.0)) + min(max(rb.x, max(rb.y, rb.z)), 0.0);

    return min(canyon, rails);
}

// Scene 10 (Key 11 / =): MilkDrop-Style Swirling Fluid Fluxfield + 3D FFT Waveform Ribbon
template<bool Strike>
static inline float sdf_fluxfield(float3 p, constant VjFrame &u, Motion m) {
    float3 q = p;
    float t = u.time_sec * 0.75;

    // Classic MilkDrop-style swirling curl-warped space
    float r = length(q.xy);
    q.xy = rot2(r * (0.45 + 0.58 * m.draw) - t * 0.65 + m.flow * 0.91 + q.z * 0.18) * q.xy;
    float3 w = q;
    w.xy += 0.55 * float2(sin(w.y * 1.4 + w.z * 0.6 + t), cos(w.x * 1.4 - w.z * 0.6 - t * 0.9));
    w.xy += 0.28 * float2(cos(w.x * 2.6 - t * 1.4), sin(w.y * 2.6 + t * 1.2)) * (0.6 + m.flex * 0.90);

    if (Strike) w.y *= 1. + .49*m.pose.x;
    // Swirling fluid plasma rings
    float fluid = abs(sin(length(w.xy) * 2.2 - t * 2.4 + w.z * 0.5)) * 0.24 - (0.03 + m.body * 0.04);

    // Live 3D FFT Oscilloscope Waveform Ribbon snaking down the center of the fluxfield!
    float band_pos = clamp((p.x + 2.2) / 4.4, 0.0, 0.999) * 7.0;
    uint bi0 = uint(floor(band_pos));
    uint bi1 = min(bi0 + 1u, 7u);
    float b_val = mix(u.bands[bi0], u.bands[bi1], fract(band_pos));
    float wave_y = sin(p.x * (2.8 + 2.0 * m.draw) + p.z * 1.4 + m.flow - t * 4.5) * (0.35 + b_val * 0.80 + m.body * 0.25);
    // Send the two crests across each other. The sign of the local
    // phase reverses for the twin so their spacing opens and closes.
    float counter = 0.;
    if (Strike) {
        float phase = 1.41*p.x + .55*(p.z-u.cam_z);
        float crest = sin(phase - 12.*u.drop_age + 1.4);
        counter = sin(phase + 12.*u.drop_age - 1.4);
        wave_y *= 1. - .87*m.pose.x;
        float span = .95*m.pose.y + .38*m.pose.z;
        wave_y += span*crest - .78*m.pose.w*counter;
        counter = span*(counter+.85*crest) - m.pose.w*(.62*crest+.66*counter);
        fluid -= .038*m.pose.y*crest;
    }
    float3 wp = float3(p.x, p.y - wave_y, fmod(p.z + 1000.0, 3.0) - 1.5);
    float ribbon = length(float2(wp.y, wp.z)) - (0.045 + u.kick * 0.06 + b_val * 0.05);

    // Mirrored twin harmonic wave
    float wave_y2 = -wave_y * 0.85 + (0.25 - 0.21 * m.draw) * cos(p.x * 3.5 - t * 3.2);
    if (Strike) wave_y2 += counter;
    float3 wp2 = float3(p.x, p.y - wave_y2, fmod(p.z + 1001.5, 3.0) - 1.5);
    float ribbon2 = length(float2(wp2.y, wp2.z)) - (0.035 + m.edge * 0.04);

    float d_rib = smin(ribbon, ribbon2, 0.18);
    return min(d_rib, max(fluid, 0.95 - m.draw * 0.32 - r));
}

// Scene 11 (Key 12 / \): Deep Space Gravitational Eclipse & Planetary Rings
static inline float eclipse_radius(constant VjFrame &u, Motion m) {
    return 1.15 + u.kick * 0.22 + m.body * 0.18;
}

template<bool Strike>
static inline float sdf_eclipse(float3 p, constant VjFrame &u, Motion m) {
    float3 q = p;
    // Approach and recede without flying through the occulting sphere.
    q.z -= u.cam_z + 5.3 + 0.85 * sin(u.cam_z * 0.28);

    // Blazing solar/black-hole corona ring surrounding a pitch-black occulted sphere
    float core_r = eclipse_radius(u, m);
    float corona_shell = abs(length(q) - core_r) - (0.035 + u.kick * 0.05);

    // Tilted concentric planetary accretion rings orbiting the eclipse
    float3 rq = q;
    rq.yz = rot2(0.95 + sin(u.time_sec * 0.35 + m.flow * 1.7) * 0.25 + m.flex * 0.42 + m.draw * 0.27) * rq.yz;
    rq.xz = rot2(u.time_sec * 0.45) * rq.xz;
    // Move the ring planes, leaving the occulting sphere fixed.
    // Two front arcs separate about different axes. The third crosses
    // behind the sphere a fraction later and alone carries the return.
    float3 outer = rq;
    if (Strike) {
        rq.yz = rot2(.86*m.pose.y - .66*m.pose.x) * rq.yz;
        outer.xy = rot2(.65*m.pose.z + .72*m.pose.y) * outer.xy;
        outer.yz = rot2(-.87*m.pose.y - .66*m.pose.x) * outer.yz;
    }
    float r_ring = length(rq.xz);
    float ring1 = length(float2(r_ring - (2.05 + m.body * 0.25 - m.draw * 0.36), rq.y)) - (0.032 + m.flex * 0.03);
    float ring2 = length(float2(length(outer.xz) - (2.65 + u.kick * 0.28 - m.draw * 0.70), outer.y)) - (0.025 + m.edge * 0.03);

    // Second perpendicular orbital halo
    float3 rq2 = q;
    rq2.xy = rot2(-0.65 - u.time_sec * 0.25 + m.flow - m.draw * 0.74) * rq2.xy;
    rq2.yz = rot2(1.15) * rq2.yz;
    if (Strike) {
        rq2.xy = rot2(.40*m.pose.y + 1.12*m.pose.w)*rq2.xy;
        rq2.z -= .51*m.pose.w;
    }
    float ring3 = length(float2(length(rq2.xz) - (1.68 + u.snare * 0.22), rq2.y)) - 0.024;

    // Align the rear orbit in distance space. Direct interpolation of
    // two opposed rotation matrices could collapse the arc mid-charge.
    if (Strike) {
        float aligned = length(float2(r_ring - (1.68 + u.snare*.22),rq.y)) - .024;
        ring3 = mix(ring3, aligned, saturate(m.pose.x*1.24));
    }

    // Gravitational starburst light rays radiating out from behind the eclipse
    float2 sp = kfold(q.xy, 10.0);
    sp = rot2((0.15 + 0.23 * m.draw) * sin(u.time_sec * 0.8 + q.z * 0.4 + m.flow * 1.35)) * sp;
    float ray = max(length(float2(sp.y, q.z)) - (0.020 + u.high * 0.025), core_r - length(q.xy));

    return min(min(corona_shell, min(ring1, min(ring2, ring3))), ray);
}

template<bool Strike>
static inline float eval_scene(float3 p, uint idx, constant VjFrame &u, Motion m) {
    if (idx == 0u) return sdf_tunnel<Strike>(p, u, m.pose);
    if (idx == 1u) return sdf_fractal<Strike>(p, u, m);
    if (idx == 2u) return sdf_lattice<Strike>(p, u, m);
    if (idx == 3u) return sdf_vortex<Strike>(p, u, m);
    if (idx == 4u) return sdf_jelly<Strike>(p, u, m.pose);
    if (idx == 5u) return sdf_coral<Strike>(p, u, m);
    if (idx == 6u) return sdf_nebula<Strike>(p, u, m);
    if (idx == 7u) return sdf_mycelium<Strike>(p, u, m);
    if (idx == 8u) return sdf_laser_stage<Strike>(p, u, m.pose);
    if (idx == 9u) return sdf_circuit<Strike>(p, u, m);
    if (idx == 10u) return sdf_fluxfield<Strike>(p, u, m);
    return sdf_eclipse<Strike>(p, u, m);
}

template<bool Strike>
static inline float map_world(float3 p, constant VjFrame &u, Motion m) {
    float d0 = eval_scene<Strike>(p, u.scene_a, u, m);
    if (u.scene_morph <= 0.001 || u.scene_a == u.scene_b) return d0;
    float d1 = eval_scene<Strike>(p, u.scene_b, u, m);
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
    float flex = voice(u.bands[2]);
    float flow = voice(u.bands[3]);
    lens += bend * min(r, 0.55) * (0.055 + 0.10 * flex)
          * (w.x * 1.15 + w.y * 0.62 + w.z * 0.28 + w.w * 0.14);
    lens += float2(-uv.y, uv.x) * flow * (0.10 - 0.15 * r);
    lens.y += w.y * 0.035 * sin(4.0 * uv.x + u.time_sec * 0.48 + flow);
    float punch = impact(u, w);
    lens.x *= 1.0 - w.z * (0.17 * punch + 0.07 * hit) * (0.65 - uv.y);
    lens += w.x * punch * bend * min(0.078, r * 0.13);
    lens.y *= 1.0 - w.w * punch * 0.16;
    return lens;
}

// A roll lights a different path along each surface. Read older hits
// farther along the path and shorten the delay as the snare density rises.
// Tunnel and Jelly use local coordinates below. Laser has its own emitters.
static inline float3 roll_light(uint scene, float3 p, float depth, float a, float draw,
                                float3 base, float3 sheen, constant VjFrame &u) {
    float along, stripe;
    switch (scene) {
        case 1u: // Climb the alternating planes of a crystal.
            along = 0.5 - p.y * 0.21;
            stripe = abs(p.x) + abs(p.y) + 0.22 * p.z;
            break;
        case 2u: // Advance one rung at a time into the lattice.
            along = depth * 0.13;
            stripe = (p.z + 1000.0) / 2.8;
            break;
        case 3u: // Wind inward along paired arms.
            along = 1.0 - length(p.xy) * 0.42;
            stripe = a * (6.0 / 6.2831853) + depth * 0.34 - u.time_sec;
            break;
        case 5u: // Light the pores on each side of the reef.
            along = abs(p.x) * 0.43;
            stripe = 0.5 * sin(p.y * 4.0 + p.x) + sin(p.z * 2.0 - p.x * 2.5);
            break;
        case 6u: // Wash down the folds of the silk.
            along = 0.5 + p.y * 0.25;
            stripe = 0.81 * p.x + 0.25 * sin(p.y * 3.0 + p.z);
            break;
        case 7u: // Relay along the vines between spore nodes.
            along = depth * 0.08 + abs(p.y) * 0.17;
            stripe = (p.z + 1000.0) / 3.2 + 0.12 * sin(p.x * 2.0);
            break;
        case 9u: // Send pulses back along each pair of rails.
            along = 1.0 - depth * 0.12;
            stripe = (p.z + 1000.0) / 1.6;
            break;
        case 10u: // Split at the midpoint of the twin waveforms.
            along = abs(p.x) * 0.49;
            stripe = (p.z + 1000.0) / 1.5;
            break;
        case 11u: // Pairs of opposed highlights orbit the dark core.
            along = 0.5 + 0.5 * sin(2.0 * a - u.time_sec);
            stripe = a * (14.0 / 6.2831853) + 0.14 * depth - u.time_sec;
            break;
        default: return float3(0.0);
    }
    float age = saturate(along) * (22.0 - 15.0 * draw);
    float packet = saturate(1.6 * sample_pulse_ring(age, u));
    float ridge = exp2(-12.0 * abs(fract(stripe) - 0.5));
    return mix(base, sheen, 0.18 + 0.82 * packet) * (0.16 + 1.12 * packet) * (0.12 + 1.6 * ridge);
}

// The material is evaluated once, at the visible surface. Its fine details
// follow the world in depth while the broader light follows the pulse history.
template<bool Strike>
static inline float3 light_surface(float3 p, float2 lens, float4 w, float depth,
                                  float glow, float wire, float hit, float low, float high,
                                  constant VjFrame &u) {
    float wave = sample_pulse_ring(depth * 1.25, u);
    float a = polar_angle(p.xy);
    float phase = u.time_sec * 0.32;
    float material = voice(u.bands[4]) * (0.72 + 0.28 * sin(1.4 * depth + 3.0 * a - phase));
    float edge = voice(u.bands[5]);
    float shimmer = voice(u.bands[7]);
    float3 pigment = palette(depth * 0.065 + sin(a) * 0.22 + phase * 0.23 + wave * 0.11 + 0.12 * material, u);
    float3 base = body_light(w);
    float3 rim = rim_light(w);
    float3 diffuse = base * (0.58 + 0.45 * pigment) + pigment * (0.070 - w.w * 0.045);
    diffuse = mix(diffuse, pigment * 0.68 + base * 0.58, material * (0.46 - 0.24 * w.w));
    float3 sheen = mix(rim, pigment, 0.20 - w.w * 0.15);
    float3 color = float3(0.0);
    float lift = 0.14 + low * 0.86;
    float spec = 0.16 + high * 0.84;
    float lit = 0.56 + 0.72 * wave;
    float gather = charge(u);
    float punch = impact(u, w);
    float2 world = mix(float2(u.scene_a == 0u, u.scene_a == 4u),
                       float2(u.scene_b == 0u, u.scene_b == 4u), u.scene_morph);
    float tension = roll_tension(u);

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
        float fan = angle * (7.1 + 4.0 * gather - 2.45 * punch - 1.35 * voice(u.bands[1]))
                  + 0.31 * sin(phase * 1.9 + voice(u.bands[3]));
        float beam = abs(fract(fan) - 0.5);
        float cone = smoothstep(0.0, 0.42, height)
                   * (1.0 - smoothstep(1.04, 1.48, abs(angle) + gather * 0.76));
        float rise = 0.5 + 0.5 * sin(9.0 * height - u.time_sec * 3.6 + 0.18 * depth);
        float rays = cone * (exp2(-beam * 76.0) + 0.08 * exp2(-beam * 14.0))
                   * (0.06 + 0.22 * lift + high * 0.34 + 1.46 * punch + 0.48 * gather) * (0.20 + rise)
                   * (0.40 + 0.60 * smoothstep(1.5, 5.0, depth));
        float3 laser = mix(base, rim, 0.5 + 0.5 * sin(3.14159265 * fan));
        float tips = exp2(-beam * 30.0 - abs(height - 0.74 - 0.30 * sin(floor(fan) * 2.3)) * 32.0);
        color += w.z * (diffuse * glow * lift * lit * (0.08 + 0.37 * rise)
                      + sheen * wire * spec * (0.016 + 0.68 * (1.0 - rise)) + laser * rays * (1.0 + hit + edge * 0.52)
                      + mix(laser, float3(1.0), 0.45) * tips * u.high * 4.0);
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
    // Bright seams ride the existing surface, never a full-screen flash.
    // Sparse moving facets catch the hat while the snare picks out a broader rim.
    float flute = sin(11.0 * a + 2.7 * depth - u.time_sec * 2.8);
    float glint = smoothstep(0.70, 1.0, flute);
    float filaments = smoothstep(0.36, 0.98, sin(33.0 * a + depth * 4.2 + phase * 11.0));
    float rimMask = wire * (0.12 + 0.55 * glint) + glow * 0.085;
    float3 enamel = mix(sheen, base, 0.19 * (1.0 - w.w));
    color += enamel * rimMask * (0.64 * edge + 0.95 * u.snare);
    color += mix(enamel, float3(1.0), 0.30) * wire * filaments
           * (shimmer * (0.11 + 0.37 * glint) + u.high * glint * 1.12);

    // The light follows the recorded pulse history. Shorter delays
    // move each front faster as the roll grows. Keep the gaps between lit
    // surfaces dark and leave the release, bloom and strobe paths alone.
    if (tension * world.x > 0.0) {
        float draw = tension * world.x;
        // Spokes of light race from the vanishing point to the perimeter.
        float r = length(lens);
        float travel = 1.0 / (r + 0.13);
        float lane = polar_angle(lens) * (28.0 / 6.2831853) + 0.56 * travel + phase;
        float offset = fract(floor(lane) * (17.0 / 28.0));
        float rail = abs(fract(lane) - 0.5);
        float packet = fract(travel * 0.62 + 0.67 * u.cam_z + offset + 0.52 * u.time_sec);
        float head = 1.45 * smoothstep(0.0, 0.085, packet) * exp2(-packet * 7.0);
        float line = exp2(-rail * 36.0) + 0.17 * exp2(-rail * 8.0);
        float chase = saturate(sample_pulse_ring(saturate(1.28 * r) * (21.0 - 13.0 * draw), u));
        float trace = smoothstep(0.08, 0.33, r) * (0.14 + 0.85 * head + 0.46 * chase)
                    * (1.0 - smoothstep(0.18, 0.50, rail));
        color *= 1.0 - 0.36 * draw;
        color += mix(base, sheen, 0.25 + 0.73 * offset) * draw * trace
               * (line * 2.2 + (0.10 + 0.92 * head) * (glow + wire));
    }
    if (tension * world.y > 0.0) {
        float draw = tension * world.y;
        float3 cell = jelly_space(p, u, tension);
        if (Strike) cell = swim<false>(cell, stroke(u));
        float cord = 1.0 - smoothstep(1.10, 1.52, length(cell.xz));
        float tail = smoothstep(-0.18, 0.52, cell.y);
        float age = saturate(0.76 - 0.25 * cell.y) * (24.0 - 15.0 * draw);
        float chase = saturate(sample_pulse_ring(age, u) * 1.9);
        // Positive time moves the luminous knots from the trailing ends
        // up to the rim of the bell in the jelly's local coordinates.
        float knot = smoothstep(0.32, 0.98, sin(cell.y * 6.4 + u.time_sec * 6.0 + u.cam_z * 2.4));
        float light = knot * (0.16 + 0.76 * tail) + chase * 0.94;
        float hem = exp2(-9.0 * abs(cell.y));
        color *= 1.0 - 0.49 * draw * (1.0 - cord);
        color += mix(base, sheen, 0.30 + 0.68 * saturate(light)) * draw * cord
               * (glow + 0.82 * wire) * (0.10 + tail * (0.48 + light * 1.9) + hem * (0.6 + chase));
    }
    if (tension > 0.0) {
        float3 path = roll_light(u.scene_a, p, depth, a, tension, base, sheen, u);
        if (u.scene_morph > 0.0 && u.scene_a != u.scene_b) {
            float3 next = roll_light(u.scene_b, p, depth, a, tension, base, sheen, u);
            path = mix(path, next, u.scene_morph);
        }
        color += path * tension * (0.56 * glow + 0.96 * wire);
    }
    return color;
}

// A ray intersects one curtain of light at the edge of the Laser stage.
// Each emitter is anchored to a side truss at x = ±2.6. The beams travel
// downstage to the next truss, leaving a clear opening between both sides.
static inline float3 laser_chase(float3 ro, float3 ray, float4 w, constant VjFrame &u) {
    float drive = roll_tension(u);
    if (drive <= 0.0) return float3(0.0);
    float side = ray.x < 0.0 ? -1.0 : 1.0;
    float t = (2.6 - side * ro.x) / max(0.001, abs(ray.x));
    float depth = t * ray.z;
    if (depth <= 0.0 || depth >= 20.0) return float3(0.0);

    // Use the same 4.4-unit period and phase as sdf_laser_stage. A pulse
    // reaches the back first. Each faster subdivision shortens its flight.
    float bay = (ro.z + depth - 1.0) / 4.4;
    float fromRig = 1.0 - fract(bay);
    float reach = saturate((18.0 - depth) * (1.0 / 15.0));
    float delay = reach * (18.0 - 12.0 * drive);
    float pulse = saturate(sample_pulse_ring(delay, u));
    float falloff = smoothstep(1.0, 3.6, depth) * (1.0 - smoothstep(12.0, 20.0, depth));
    float fade = smoothstep(0.0, 0.075, fromRig) * (1.0 - smoothstep(0.70, 1.0, fromRig));

    // Add pairs of lines to a broad sweep, then close the spacing. Nearby
    // emitters move out of phase so the front never turns into a single flash.
    float yRig = ro.y + t * ray.y;
    float phase = u.time_sec * 1.55 + side * 0.30;
    float emitter = 0.42 * sin(phase + 1.4 * floor(bay));
    float tilt = 0.98 * sin(1.8 * u.time_sec + 0.95 * floor(bay) + u.cam_z * 0.28);
    float pitch = 0.010 + fromRig * (1.18 - 0.83 * drive);
    float y = yRig - emitter - fromRig * tilt;
    float lane = floor(y / pitch + 0.5);
    float dist = abs(y - lane * pitch);
    float count = 0.65 + drive * (0.9 + 4.4 * drive);
    float layers = 1.0 - smoothstep(count - 0.85, count + 0.2, abs(lane));
    float line = (exp2(-dist * 52.0) + 0.14 * exp2(-dist * 11.0))
               * (1.0 - smoothstep(0.32, 0.50, dist / pitch));
    float nearEmitter = 0.42 * sin(phase + 1.4 * (floor(bay + 0.5) - 1.0));
    float head = exp2(-abs(yRig - nearEmitter) * 12.0 - abs(fract(bay + 0.5) - 0.5) * 26.0);
    float3 tint = mix(body_light(w), rim_light(w), 0.5 + 0.46 * cos(3.14159 * lane));
    float beam = line * layers * fade * (0.53 + 2.55 * pulse);
    return (tint * beam + head * (0.45 + pulse * 2.7)) * drive * falloff;
}

// Two short bundles share a truss pivot. Resolve their individual
// filaments once on the ray, outside the distance loop. The leaves
// of the near pair swing out in opposite directions. The second
// pair comes through the gap before tracing the smaller return.
static inline float3 shutter(float2 xy, float pivot, float spread, float angle, float spacing) {
    float2 q = float2(pivot-abs(xy.x),xy.y);
    float along = q.x;
    float lane = (q.y - angle*along) / (.06 + spacing*max(0.,along));
    float line = round(clamp(lane,-2.,2.));
    float d = abs(lane-line);
    float rays = exp2(-14.*d)+.14*exp2(-4.6*d);
    float cone = smoothstep(-.07,.13,along)*(1.-smoothstep(.64,1.,along/spread));
    return float3(rays*cone,exp2(-18.*length(q)),.5+.2*line);
}

__attribute__((noinline)) static float3 shutters(float3 ro, float3 ray, float4 w, float4 a, constant VjFrame &u) {
    float2 slope = ray.xy/max(.10,ray.z);
    float2 near = ro.xy+slope*4.15;
    float2 far = ro.xy+slope*8.65;
    near.x -= a.z;
    float3 front = shutter(near, 2.6, 2.04-.71*a.y, .17 - 1.41*a.y, .12+.39*a.y);
    float3 rear = shutter(far, 2.6, 2.55, -.31 + 1.52*a.w, .24+.24*a.w);
    float3 base = body_light(w), edge = rim_light(w);
    return mix(base,edge,front.z)*(front.x*1.64+front.y*2.5)*(a.x+a.y)
         + mix(edge,base,rear.z)*(rear.x*1.06+rear.y)*(a.y+.91*a.w);
}

// A surface coordinate for a travelling pressure crest (B) and a cut
// through the material (Y). Calculate once at the resolved hit, outside
// the SDF loop. Each coordinate follows the dominant form of its world.
static inline float2 contour(uint world, float2 lens, float depth) {
    float r = length(lens);
    float z = min(depth, 12.0);
    float x = lens.x, y = lens.y;
    if (world == 0u) return float2(1.9*r - .056*z, x + .23*r); // Tunnel ribs
    if (world == 1u) return float2(2.2*max(abs(x),abs(y)), x-y*.55); // Fractal
    if (world == 2u) return float2(1.45*(abs(x)+abs(y)), x+y); // Lattice
    if (world == 3u) return float2(2.5*r + polar_angle(lens)*.31831, x+.2*sin(8*r)); // Vortex
    if (world == 4u) return float2(1.45*y+.31*sin(7*x+z*.57), x+.18*cos(y*8+z)); // Jelly
    if (world == 5u) return float2(1.5*y+.55*abs(x)+.09*z, x+.2*sin(y*6)); // Coral
    if (world == 6u) return float2(.83*r+.13*z, y-.55*x); // Nebula
    if (world == 7u) return float2(1.9*r+.23*cos(6*polar_angle(lens)), x+.06*z); // Mycelium
    if (world == 8u) return float2(1.75*y-.58*abs(x), abs(x)*1.3-.43-y*.3); // Laser fan
    if (world == 9u) return float2(2.2*abs(x)+floor(y*10)*.12, x+floor(y*9)*.071); // Circuit
    if (world == 10u) return float2(y*1.8+x*.85+.15*sin(z), x-y*.74); // Flux
    return float2(2.6*r, y+.32*cos(x*5)); // Eclipse limb
}

// Blend through the selected palette morph. Following the integer source
// index alone would cause the coating to jump when the morph completes.
static inline float3 film_dye(float pigment, constant VjFrame &u) {
    float3 a = spectral_rainbow(pigment + .125*float(u.palette_a));
    if (u.palette_morph <= 0.0) return a;
    return mix(a, spectral_rainbow(pigment + .125*float(u.palette_b)), u.palette_morph);
}

// Keep the original B shading order bit-for-bit. With multiple scene
// specialisations Metal otherwise outlines this function and rounds its
// pulse differently on a handful of pixels, even when A is idle.
template<bool Pressure>
__attribute__((always_inline)) static inline float3 play_surface(float3 c, float2 lens, float depth, float glow, float wire,
                                  constant VjFrame &u) {
    float2 path = contour(u.scene_a, lens, depth);
    if (u.scene_morph > .001 && u.scene_b != u.scene_a)
        path = mix(path, contour(u.scene_b, lens, depth), u.scene_morph);
    float peak = max(c.x, max(c.y, c.z));
    float relief = saturate(2.5*wire + 1.15*glow + 1.8*peak);
    if (u.coat > 0.0) {
        // Y sweeps a narrow specular reflection across dichroic pigment.
        // Replace pigment even at peak white. Leave the base palette alone.
        float travel = 1.0 - exp2(-4.2*u.coat_age);
        float film = path.y + .044*depth - 1.42*travel;
        if (Pressure) film += u.gravity * (.122*depth + .27*path.y);
        float sheen = sin(8.2*film + 1.14*depth - 3.5*u.coat_age);
        float glint = powr(saturate(.5+.5*sheen), 8.0);
        float3 dye = film_dye(.54 + .22*film + .12*sheen + .135*u.coat_age, u);
        float3 chrome = dye * (peak*(.80+.24*sheen) + relief*.24)
                      + (dye+.36) * (.78*glint*relief + .24*wire);
        if (Pressure) {
            float rt = energy_trigger(u);
            // A deeper glass layer under LT, a hotter narrow glint under RT.
            chrome *= 1. - .46*u.gravity * (1. - glint);
            chrome += (dye*.57 + dye.brg*.26 + .17) * relief *
                      (.24*u.gravity*(1.-sheen) + rt*(.19+.86*glint));
        }
        float wipe = 1.0 - smoothstep(-.4,.32,film+.14);
        c = mix(c, chrome, saturate(u.coat*(.73+.63*wipe)));
    }
    if (u.surface > 0.0) {
        // B blooms at the crest and cuts a dark trough behind it. This reads
        // through an already bright snare build without buying more exposure.
        float reach = Pressure ? 1. + .52*u.gravity - .30*energy_trigger(u) : 1.;
        float wave = fract(path.x * reach - 1.66*u.surface_age + .17);
        float crest = 1.0-smoothstep(.022,.143,abs(wave-.24));
        float shoulder = 1.0-smoothstep(.04,.33,abs(wave-.34));
        float cut = 1.0-smoothstep(.09,.36,abs(wave-.72));
        float3 ember = mix(float3(1.0,.18,.028), float3(1.0,.91,.56), crest*crest);
        c *= 1.0 - u.surface*(.77*cut + .41*crest);
        c += u.surface * ember * ((.36*shoulder + 1.3*crest)*relief + crest*(.08+.4*wire));
    }
    return c;
}

// X lighting study. The scene clock moves the light continuously. Only its
// strength responds to a new strike, so retriggers never rewind the motion.
static inline float3 x_worlds(constant VjFrame &u) {
    return mix(float3(u.scene_a==0u,u.scene_a==4u,u.scene_a==8u),
               float3(u.scene_b==0u,u.scene_b==4u,u.scene_b==8u),u.scene_morph);
}

// Project the two banks of short, diverging cones once. Use the same field
// for shaft scattering and reflections from particles crossing the light.
template<bool Strike>
static inline float3 x_cones(float2 view, constant VjFrame &u) {
    float side = copysign(1.,view.x);
    float time = u.time_sec;
    float phase = .98*time + side*1.1 + .43*voice(u.bands[3]);
    float2 fixture = float2(.57+.082*sin(phase),-.365+.058*sin(phase*1.3));
    float2 q = float2(abs(view.x),view.y) - fixture;
    float2 aim = float2(-.61+.21*cos(phase),.64);
    if (Strike) {
        float4 a = stroke(u);
        aim.x += .47*a.y - .11*a.x + .24*side*a.z;
    }
    aim *= rsqrt(dot(aim,aim));
    float along = dot(q,aim);
    float across = dot(q,float2(aim.y,-aim.x));
    float reach = .70+.095*sin(phase*1.7);
    float haze = smoothstep(-.018,.05,along) * (1.-smoothstep(.53*reach,reach,along));
    haze *= smoothstep(0.,.115,abs(view.x));
    float pitch = .055 + .235*max(0.,along);
    float fan = across/pitch;
    float lane = clamp(round(fan),-1.,1.);
    float offset = abs(fan-lane);
    float shaft = exp2(-11.*offset*offset);
    float dust = .66+.34*sin(along*26. + lane*4. + 2.7*time + sin(54.*across - time));
    float filament = .5+.5*cos(52.*fan+sin(2.*along-time));
    float light = haze * shaft * (.35+.29*dust+.21*filament + .54*exp2(-offset*17.));
    float mouth = exp2(-60.*abs(along)-32.*abs(across));
    float umbra = haze * (1.-shaft)*(1.-smoothstep(1.,1.65,abs(fan)));
    return float3(light+mouth,umbra,.5+.43*sin(lane*1.9+phase));
}

// A local light source replaces part of the reflected color. Limit both
// its footprint and contribution so it cannot grow through retained history.
// Keep the lighting path out of the base computation. Inlining it lets
// Metal reassociate the unlit ray arithmetic, changing idle pixels.
template<bool Strike>
__attribute__((noinline)) static float3 x_lighting(float3 c, float3 ro, float3 ray, float2 view, float depth,
                                 float glow, float wire, float hold, constant VjFrame &u) {
    float3 weight = x_worlds(u);
    if (max(weight.x,max(weight.y,weight.z)) <= 0.) return c;
    float3 p = ro + ray*depth;
    float time = u.time_sec;
    float strike = 1.-smoothstep(0.,.145,u.scatter_age);
    float level = saturate(u.particle_accent);
    float onset = 1. + .64*strike;
    float amount = level*(1.-hold*.64 + hold*.48*strike);
    float relief = saturate(1.65*glow+2.7*wire);
    float3 opal = float3(.045,1.,.81);
    float3 iris = float3(.45,.095,1.);
    float3 lit = float3(0.);
    float shade = 0.;

    if (weight.x > 0.) {
        // Two submerged lamps skim opposite walls. The near side of each
        // rib catches a moving caustic while the cavity behind it stays dark.
        float a = polar_angle(p.xy);
        float z = p.z - u.cam_z;
        float wall = smoothstep(.085,.23,length(view)) * smoothstep(.25,.95,depth);
        float sector = 2.*a + 1.63*time + .32*z + .42*sin(3.*a - .74*time);
        float graze = smoothstep(-.49,.85,cos(sector));
        float rib = sin(2.856*p.z + .51*sin(4.*a) + .36*time);
        float edge = .5+.5*sin(6.*a+.74*z+1.7*time);
        float ripple = sin(8.*a + 1.12*z - 2.2*time + .7*edge)
                     + .73*cos(5.*a - .69*z + 1.67*time);
        float silver = abs(ripple + .15*cos(19.*a - 1.36*z + 1.9*time));
        float caustic = exp2(-12.*silver) + .38*exp2(-2.6*abs(ripple));
        float ridge = saturate(.54+.40*rib+.60*wire);
        float pool = wall*graze*relief;
        float3 water = mix(iris,opal,.5+.48*sin(.5*sector+.44*rib));
        float3 reflection = mix(water,float3(.55,.94,1.),.57*caustic);
        lit += weight.x * pool * onset *
               (water*(.14+.77*ridge)*(.23+.77*edge) + reflection*caustic*(.40+1.55*ridge));
        shade += weight.x * wall*relief * (.82*graze+.42*(1.-ridge));
    }

    if (weight.y > 0.) {
        // Intersect an ellipsoid in the same moving space as the jelly SDF.
        // Chord thickness gives the transparent hood an interior backlight,
        // even through the empty part of the shell between the visible ribs.
        float draw = roll_tension(u);
        float3 cell = jelly_space(p,u,draw);
        float3 origin = jelly_space(ro,u,draw);
        float3 axis = jelly_space(ro+ray,u,draw)-origin;
        if (Strike) {
            float4 pose = stroke(u);
            cell = swim<false>(cell, pose);
            float3 end = swim<false,true>(origin+axis, pose);
            origin = swim<false,true>(origin, pose);
            axis = end-origin;
        }
        float pulse = 1.+.075*sin(time*2.6)+u.kick*.17+voice(u.bands[1])*.13+pressure(u)*.12;
        float radius = 1.18*pulse*(1.-.28*draw);
        float squash = 1.28+.15*u.kick-.54*draw;
        origin.y *= squash;
        axis.y *= squash;
        float nearest = -dot(origin,axis)/max(.001,dot(axis,axis));
        float3 q = (origin + nearest*axis)/radius;
        float r = length(q);
        float dome = (1.-smoothstep(.91,1.09,r)) * (1.-smoothstep(-.18,.29,q.y));
        dome *= smoothstep(0.,.82,depth-nearest+radius+1.);
        float thickness = sqrt(saturate(1.-r*r));
        float rim = exp2(-19.*abs(r-.96));
        float meridian = 12.*polar_angle(float2(q.x,thickness+.04)) + q.y*1.66 + .67*time;
        float vein = .5+.5*cos(meridian);
        float sill = exp2(-11.*abs(q.y+.04));
        float scallop = exp2(-4.2*abs(sin(meridian+.24*sin(3.*meridian+time))));
        float veil = .5+.5*cos(8.1*q.y - 3.4*time + .52*sin(meridian));
        float heart = exp2(-3.4*dot(q.xy-float2(0.,-.25),q.xy-float2(0.,-.25)));
        float tide = .5+.5*cos(5.7*cell.y - 7.1*time + 2.*cell.x);
        float tissue = smoothstep(0.,.40,depth)*relief*(1.-smoothstep(.95,1.56,length(cell.xz)));
        float fringe = tissue*smoothstep(-.28,.12,cell.y)*(1.-smoothstep(2.68,3.18,cell.y));
        float down = tide*tide;
        float3 cap = mix(iris,opal,.10+.62*vein+.23*veil);
        float3 fire = mix(float3(.19,.085,1.),float3(.10,1.,.83),tide);
        float inner = thickness*(.21*heart+.05+.19*vein*vein+.28*scallop+.13*veil*vein) + .76*rim;
        lit += weight.y * onset * (dome * (cap*inner + iris*heart*.11 + opal*(relief*.13+.26*sill) + .22*scallop*heart*float3(.36,.62,1.))
             + fringe * fire * (.26 + down*1.64 + .31*wire));
        shade += weight.y * (.52*dome + .78*fringe);
    }

    if (weight.z > 0.) {
        float3 bank = x_cones<Strike>(view,u);
        float3 tint = mix(float3(.025,1.,.58),float3(.32,.24,1.),bank.z);
        float volume = (.52+.44*relief+.22*wire) * (.69+.31*smoothstep(1.,6.,depth));
        lit += weight.z*tint*bank.x*volume*onset;
        shade += weight.z*(.83*bank.x+.34*bank.y);
    }
    return c*(1.-saturate(shade*amount)) + lit*amount;
}

// Relight existing pigment. The moving caustic cuts across depth inside
// the smaller silhouette. Never feed an additive white veil into history.
static inline float3 pressure_light(float3 c, float2 uv, float depth, float glow, float wire,
                                    constant VjFrame &u) {
    float g = u.gravity, r = energy_trigger(u);
    float grip = saturate(g + .62*max(0.,-u.rebound));
    float trapped = smoothstep(.04,.64,g) * r;
    float stream = saturate((1.-g)*(1.-g)*(r*.37 + u.pump*.65) + max(0.,u.rebound));
    float radius = dot(uv,uv);
    float center = exp2(-10.*radius);
    float fall = .5 + .5 * sin(36.*radius + 1.14*depth + 5.*u.time_sec);
    float seam = fall*fall*fall*fall;
    float edge = saturate(1.4*wire + .62*glow);
    float3 pigment = c / max(.0001,max(c.r,max(c.g,c.b)));
    float3 tint = 1. - (.27*grip + .33*trapped + .2*stream)*(1.-pigment);
    float gain = 1. + grip*(1.02*center - .66 + .31*seam);
    gain += trapped*center*(.48 + 1.18*seam + .37*edge);
    gain += stream*(.48*seam*edge - .16);
    return c * tint * gain;
}

// Specialize the set of candidate fields before entering the march.
// Host dispatch guarantees id % 4 == Group, even on a reversed blend.
template<int Group>
static inline float strike_field(float3 p, uint id, constant VjFrame &u, Motion m) {
    if (Group == 0) {
        if (id == 0u) return sdf_tunnel<true>(p, u, m.pose);
        if (id == 4u) return sdf_jelly<true>(p, u, m.pose);
        return sdf_laser_stage<true>(p, u, m.pose);
    }
    else if (Group == 1) {
        if (id == 1u) return sdf_fractal<true>(p, u, m);
        if (id == 5u) return sdf_coral<true>(p, u, m);
        return sdf_circuit<true>(p, u, m);
    }
    else if (Group == 2) {
        if (id == 2u) return sdf_lattice<true>(p, u, m);
        if (id == 6u) return sdf_nebula<true>(p, u, m);
        return sdf_fluxfield<true>(p, u, m);
    }
    else {
        if (id == 3u) return sdf_vortex<true>(p, u, m);
        if (id == 7u) return sdf_mycelium<true>(p, u, m);
        return sdf_eclipse<true>(p, u, m);
    }
}

// One scene pass. Compile the neutral path without any of
// the pressure-only calculations, even while B, X or Y is held.
template<bool Pressure, int Group = -1, int Peer = -1>
static inline float4 scene_color(FullscreenOut in, constant VjFrame &u,
                                 texture2d<float, access::sample> prev_hdr) {
    constexpr bool Strike = Group >= 0;
    constexpr bool Solo = Peer < 0;
    // Morph pipelines handle both trigger states in one binary.
    bool pressed = Pressure && (Solo || has_pressure(u));
    constexpr sampler lin(address::clamp_to_edge, filter::linear);

    float4 w = moods(u);
    float gain = beat_gain(w, u.intensity);
    float gather = charge(u);
    float punch = impact(u, w);
    float hit = min(1.55, (u.kick + 1.10 * punch) * gain);
    float bass = max(u.bass, dot(float2(u.bands[0], u.bands[1]), float2(0.65, 0.35)));
    float treble = 0.28 * u.mid + 0.38 * voice(u.bands[5]) + 0.20 * voice(u.bands[7]) + 0.15 * u.snare;
    float gate = audio_gate(u);
    if (gate <= 0.0 || u.blackout >= 0.999) return float4(0.0, 0.0, 0.0, 1.0);

    float2 uv = (in.uv - 0.5) * float2(u.width / max(u.height, 1.0), 1.0);
    uint k = (u.fx_flags >> 8u) & 0xFu;
    if (k > 0u) uv = kfold(rot2(u.time_sec * 0.14) * uv, 2.0 + 2.0 * float(k));
    uv = rot2(u.cam_roll) * uv;
    float2 lens = shape_lens(uv, w, hit, u);
    // A closes the aperture on contact. The existing impact clock then
    // releases the view through the compressed geometry.
    // The two sides of a held A converge into a narrow waist. Use the
    // camera's rolled frame and the world's own moving lens. The field
    // refracts the actual geometry and later catches light at each fold.
    float2 fold = float2(0.0);
    float pinchLight = 0.0;
    if (u.squeeze > 0.0) {
        // The aperture collapses along each world's main axis.
        constexpr float2 pinch[] = {
            {.16,.16}, {.17,.11}, {.20,.06}, {.13,.13},
            {.05,.24}, {.09,.20}, {.14,.16}, {.16,.13},
            {.27,.04}, {.08,.22}, {.23,.08}, {.18,.18}
        };
        float2 axis = mix(pinch[min(u.scene_a,11u)],pinch[min(u.scene_b,11u)],u.scene_morph);
        lens *= 1.0 + u.squeeze * axis;
        float2 q = mix(uv,lens,.27);
        float side = abs(q.x);
        float width = .096 - .061*gather + .062*(u.squeeze-.4);
        float throat = sqrt(width*width + (.19 + axis.x)*side*side);
        float breath = sin(side*15.0 + u.time_sec*5.6 + 3.0*gather);
        float y = q.y + q.x*(axis.x-axis.y)*.6 + .022*breath*side;
        fold = float2(abs(y)-throat,side);
        pinchLight = .72 + .28*u.squeeze;
        lens.y += y * (.38+.60*gather) * exp2(-abs(y)*2.6);
        lens.y += copysign(.095, y) * smoothstep(.0,.06,abs(y)) * exp2(-14.*abs(fold.x));
        lens.x *= 1.0 - .15*exp2(-abs(fold.x)*9.);
    }
    if (u.surface > 0.0) {
        float ripple = sin(length(lens) * 22.0 * (Pressure ? 1. + .52*u.gravity - .30*energy_trigger(u) : 1.) - u.surface_age * 13.0);
        lens *= 1.0 + 0.056 * u.surface * ripple;
    }
    float3 ro = float3(u.cam_x, u.cam_y, u.cam_z);
    ro.z += punch * (0.38 + 0.16 * w.w - 0.17 * w.y) - 0.16 * gather + 0.29 * voice(u.bands[0]);
    float2 push = thrust(u);
    // Offbeat parallax comes from a sidestep and a counter-turn. A reveal
    // starts deeper even if the player opens LT just after releasing A.
    ro.x -= 0.88 * push.y;
    lens.x += 0.13 * push.y;
    ro.z += 0.58 * push.x - 0.20 * push.y + 0.77 * u.drop_reveal * punch;
    lens *= 1.0 - 0.13 * push.x;
    float3 rd = normalize(float3(lens, focal_length(u, w)));
    // Transform the ray once into the expanding world. Compensate step size
    // when compressed so narrow geometry still gets sampled.
    float scale = 1.0 - 0.13 * gather + punch * (0.12 + 0.05 * w.x + 0.05 * w.z) + 0.078 * voice(u.bands[1]);
    // Pressure changes geometry even at the stick zoom limits.
    if (pressed) {
        float g = u.gravity;
        float open = energy_trigger(u)*(1.-g)*(1.-g);
        float release = max(0.,u.rebound);
        scale *= clamp(1. - .19*g + .13*open + .11*u.rebound + .10*u.pump*(1.-g)
                       + .06*release*punch, .70, 1.37);
    }
    float3 ray = float3(rd.xy / scale, rd.z);

    // Accumulate density near tangencies. Evaluate the palette and pulse once
    // per pixel rather than twice per step, keeping room for simultaneous morphs.
    Motion motion = {voice(u.bands[1]), voice(u.bands[2]), voice(u.bands[3]),
                     voice(u.bands[5]), roll_tension(u), Strike ? stroke(u) : float4(0.)};
    // Select endpoints once by group, never by the changing blend weight.
    bool firstMoves = int(u.scene_a & 3u) == Group;
    uint moving = firstMoves ? u.scene_a : u.scene_b;
    uint other = firstMoves ? u.scene_b : u.scene_a;
    float t = 0.34;
    float glow = 0.0;
    float wire = 0.0;
    float depth = 0.0;
    float weight = 0.0;
    float transmission = 1.0;
    for (int i = 0; i < 48; i++) {
        float3 point = ro + ray * t;
        float dist;
        if (Strike) {
            dist = strike_field<Group>(point, moving, u, motion);
            if (!Solo) {
                // The other endpoint can itself be a moving subject.
                float paired = strike_field<Peer>(point, other, u, motion);
                float d0 = firstMoves ? dist : paired;
                float d1 = firstMoves ? paired : dist;
                dist = u.scene_morph <= .001 ? d0 : mix(d0, d1, u.scene_morph);
            }
        } else {
            dist = map_world<false>(point, u, motion);
        }
        float d = abs(dist) * min(scale, 1.0);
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
    float3 current = light_surface<Strike>(ro + ray * depth, lens, w, depth, glow, wire, hit, low, high, u);
    float laser = mix(float(u.scene_a == 8u), float(u.scene_b == 8u), u.scene_morph);
    if (laser > 0.0) current += laser * laser_chase(ro, ray, w, u);
    if (Strike && laser > 0.)
        current += laser*shutters(ro,ray,w,motion.pose,u);

    // Keep the occulted disk dark while letting the foreground orbit pass.
    float eclipse = mix(float(u.scene_a == 11u), float(u.scene_b == 11u), u.scene_morph);
    float umbra = 0.;
    if (eclipse > 0.0) {
        float3 center = float3(-ro.xy, 5.3 + 0.85 * sin(u.cam_z * 0.28) - (ro.z - u.cam_z));
        float3 axis = normalize(ray);
        float radius = eclipse_radius(u, motion);
        float limb = length(cross(center, axis)) - radius;
        float foreground = 1.0 - smoothstep(0.0, 0.3, depth * length(ray) - dot(center, axis) + radius + 0.20);
        float disk = 1.0 - smoothstep(-0.11, 0.03, limb);
        current *= 1.0 - eclipse * (1.0 - foreground) * disk;
        current += eclipse * rim_light(w) * exp2(-abs(limb) * 26.0) * (0.22 + low + high);
        if (Strike) {
            float2 along = axis.xy*dot(center,axis) - center.xy;
            float split = motion.pose.y + .38*motion.pose.w;
            float edge = dot(along, float2(.93 - .45*split, .34 + .81*split));
            float crescent = smoothstep(.35,1.15,abs(edge));
            current += eclipse * split * crescent * exp2(-abs(limb)*8.)
                     * mix(body_light(w),rim_light(w),saturate(.5+edge));
            umbra = eclipse * (1.-smoothstep(-.46,-.025,limb))
                  * saturate(2.35*pressure(u)) * (1.-.26*foreground);
        }
    }

    // Concentrate existing light along the view axis while held. On release
    // the bass fills forms and the treble catches their sharp edges.
    float focus = exp2(-dot(uv, uv) * 10.0);
    current *= 1.0 + gather * (1.25 * focus - 0.54) + punch * (0.38 + 0.32 * bass);
    current += rim_light(w) * (wire * high * punch * 0.21 + gather * focus * (0.055 + 0.48 * glow));

    // Pull the wings of a charged scene into shadow. The release catches
    // the existing surfaces through depth, leaving the empty regions dark.
    float load = smoothstep(0.42, 1.0, gather);
    current *= 1.0 - load * (0.25 - 0.145 * focus);
    float front = exp2(-0.22 * abs(depth - (7.5 - 14.0 * u.drop_age)));
    float side = exp2(-9.0 * abs(lens.x + 0.48 - 4.6 * u.drop_age));
    float light = (push.x + punch * u.drop_reveal) * front + push.y * side * 1.7;
    current += mix(body_light(w), rim_light(w), 0.68) * (wire + 0.56 * glow)
             * (0.36 * punch * punch + light * 0.85);
    if (u.burst_palette != 0u && u.drop_age < 0.82) {
        // Replace the pigment along a rippling front without changing the
        // palette morph or applying a second palette step.
        float distance = length(lens) + 0.022 * depth + 0.035 * sin(7.0 * lens.y + depth);
        float band = 1.0 - smoothstep(0.02, 0.31, abs(distance - 1.60 * u.drop_age));
        float3 pigment = palette_single(depth * 0.065 - u.drop_age, u.burst_palette - 1u);
        float level = max(current.x, max(current.y, current.z));
        current = mix(current, pigment * (level + 0.26 * glow), band * 0.90 * u.drop_scale);
    }

    if (u.squeeze > 0.0) {
        // A moving caustic curls through each lip. Depth relief breaks the
        // reflected filaments wherever the surface recedes from the opening.
        float flow = 19.0*fold.y + 8.0*u.time_sec + gather*9.0;
        float drift = sin(flow+.48*depth);
        float d = fold.x + .012*drift + .008*sin(depth*1.51 + flow*.37);
        float falloff = 1.0 - smoothstep(.57,1.12,fold.y);
        float sheet = exp2(-17.0*abs(d));
        float filament = exp2(-135.0*abs(d));
        float flare = exp2(-92.0*abs(d+.045+.025*drift));
        float3 surf = mix(body_light(w),rim_light(w),.42+.32*drift);
        float3 light = surf * (.63*sheet + .47*flare) + (.65+.62*surf)*filament;
        float level = .57 + .38*glow + .47*wire + .32*gather;
        current *= 1.0 - .63 * pinchLight * smoothstep(.01,.15,d);
        current += falloff * pinchLight * level * light;
    }
    if (u.surface + u.coat > 0.0)
        current = play_surface<Pressure>(current, lens, depth, glow, wire, u);
    current *= 1.0 - u.squeeze * (0.35 - 0.45 * focus);
    if (pressed) current = pressure_light(current,uv,depth,glow,wire,u);
    // Frame-rate independent history with separate persistence for each mood.
    bool spiral = (u.fx_flags & 0xFu) == 3u;
    float dt = clamp(u.dt_sec, 0.001, 0.05);
    float spin = (spiral ? 0.76 : 0.10) + 0.18 * u.mid + 0.22 * u.snare;
    float pull = (spiral ? 1.12 : 0.32) + hit * 0.85 - 2.5 * gather + 1.85 * punch;
    float drive = roll_tension(u);
    float tunnel = mix(float(u.scene_a == 0u), float(u.scene_b == 0u), u.scene_morph);
    pull += tunnel * drive * drive * 6.8;
    if (pressed) {
        float g = u.gravity;
        // Counter the outward snare flow during compression. Faster RT
        // pumps briefly pull reflections toward the viewer.
        pull = pull*(1.-.86*g) - 4.6*g + (1.-g)*(.36*energy_trigger(u)+2.1*u.pump) + 6.8*u.rebound;
        spin *= 1.-.61*g + .08*energy_trigger(u);
    }
    float2 fb_uv = rot2(dt * spin) * ((in.uv - 0.5) * (1.0 - dt * pull)) + 0.5;
    current = finite_light(current);
    float3 prev = finite_light(prev_hdr.sample(lin, fb_uv).rgb);
    float hold = dot(w, float4(0.53, 0.89, 0.38, 0.13)) + (u.feedback - 0.55) * 0.16;
    hold += tunnel * drive * 0.20;
    if (spiral) hold = mix(hold, 0.89, 0.58);
    hold *= 1.0 - punch * (0.74 - 0.33 * w.y);
    if (pressed) {
        // Stretch individual streaks in particle_vs. Shorten the history
        // of the moving subject to avoid layering multiple silhouettes.
        float speed = saturate(energy_trigger(u)+.34*u.pump);
        hold *= (1. - .80*speed) * (1. - .32*u.gravity - .18*abs(u.rebound));
    }
    hold = pow(clamp(hold, 0.08, 0.93), 60.0 * dt);
    hold *= 1.0 - .70 * max(max(u.surface, u.coat), u.squeeze);
    float3 blended = mix(current, prev, hold) + current * (0.075 * hold);
    if (u.particle_accent > 0.) {
        float3 lit = x_lighting<Strike>(blended,ro,ray,uv,depth,glow,wire,hold,u);
        if (pressed) {
            float pool = exp2(-dot(uv, uv) * 11.);
            float focus = u.gravity*(1.-pool)*.78;
            lit = mix(lit,blended,focus) + max(lit-blended,0.) * (1.14*pool*u.gravity+.24*energy_trigger(u));
        }
        blended = lit;
    }
    if (Strike) blended *= 1. - .98*umbra;
    return float4(blended * gate, 1.0);
}

// The entry point order mirrors vj_scene_names in vj_abi.h.
#define VJ_SCENE(name, ...) \
    fragment float4 name(FullscreenOut in [[stage_in]], constant VjFrame &u [[buffer(0)]], \
                         texture2d<float, access::sample> prev_hdr [[texture(0)]]) { \
        return scene_color<__VA_ARGS__>(in, u, prev_hdr); \
    }
VJ_SCENE(raymarch_fs, false)
VJ_SCENE(pressure_fs, true)
VJ_SCENE(solo0_fs, false, 0)
VJ_SCENE(solo0_pressure_fs, true, 0)
VJ_SCENE(solo1_fs, false, 1)
VJ_SCENE(solo1_pressure_fs, true, 1)
VJ_SCENE(solo2_fs, false, 2)
VJ_SCENE(solo2_pressure_fs, true, 2)
VJ_SCENE(solo3_fs, false, 3)
VJ_SCENE(solo3_pressure_fs, true, 3)
VJ_SCENE(pair00_fs, true, 0, 0)
VJ_SCENE(pair01_fs, true, 0, 1)
VJ_SCENE(pair11_fs, true, 1, 1)
VJ_SCENE(pair02_fs, true, 0, 2)
VJ_SCENE(pair12_fs, true, 1, 2)
VJ_SCENE(pair22_fs, true, 2, 2)
VJ_SCENE(pair03_fs, true, 0, 3)
VJ_SCENE(pair13_fs, true, 1, 3)
VJ_SCENE(pair23_fs, true, 2, 3)
VJ_SCENE(pair33_fs, true, 3, 3)
#undef VJ_SCENE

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
    float3 wake;
};

// Project a short, curved wake from the original contact to the moving tip.
// Its length already includes a contact stroke on the first rendered frame.
static inline ParticleOut shed_vertex(Particle pt, constant VjFrame &u) {
    ParticleOut out = {};
    if (pt.pos_life.w <= 0. || u.blackout >= .999) {
        out.position.w = -1.;
        out.point_size = 1.;
        return out;
    }
    float age = pt.pos_life.z;
    float life = pt.pos_life.w;
    float variety = saturate((life-.176)/.097);
    float t = saturate(age/life);
    float fade = 1. - smoothstep(.24,1.,t);
    float2 p = pt.pos_life.xy;
    float2 v = pt.vel_seed.xy;
    float turn = pt.vel_seed.w * age;
    bool soft = pt.vel_seed.z < 0.;
    uint rgb = uint(abs(pt.vel_seed.z));
    float3 dye = float3(rgb & 255u, (rgb >> 8u) & 255u, rgb >> 16u) / 255.;
    // Integrate the curved flight backwards to recover the surface contact.
    // Positive rotation here unwinds the movement in shed().
    float2 root = rot2(turn)*unit_or(v,float2(1.,0.))*(.042+.032*variety);
    float2 chord = root + rot2(.5*turn)*v*age*(1.-turn*turn/24.);
    if (has_pressure(u)) {
        float g = u.gravity;
        chord *= 1. - .43*g + (1.-.64*g)*(.88*energy_trigger(u)+.42*u.pump);
    }
    float span = length(chord);
    float2 center = p - .5*chord;
    float extent = span + .029;
    out.position = float4(center*float2(2.*u.height/max(1.,u.width),-2.),0.,1.);
    out.axis = unit_or(chord,float2(1.,0.));
    out.point_size = max(3.,extent*u.height);
    out.streak = span/extent;
    // Keep saturation in the pearl even on a near-white source.
    float4 w = moods(u);
    float saturation = max(dye.r,max(dye.g,dye.b)) - min(dye.r,min(dye.g,dye.b));
    float3 hue = mix(body_light(w),rim_light(w),variety);
    out.color = mix(dye,hue,.08+.40*(1.-saturation));
    // Feather, bend and iridescence phase are fixed to this particular wake.
    out.wake = float3((soft ? .0077 : .0085)*(.68+.60*variety)/extent,
                      -.34*turn + .027*pt.vel_seed.w, variety);
    float centerFade = smoothstep(.035,.18,length(p));
    float persistence = saturate(w.y + .55*float((u.fx_flags & 15u) == 3u));
    float trail = mix(1.,clamp(60.*u.dt_sec,.48,1.36),persistence);
    float deposit = mix(1.,.48*trail,persistence);
    if (age == 0. && u.scatter_age == 0.) deposit = 1.;
    // Base the veil on the audio envelope, never on its own retained light.
    float light = soft ? .24+.61*smoothstep(.03,.46,u.energy) : 1.;
    out.alpha = light * fade * (.46+.54*centerFade) * deposit * (.16+.12*variety);
    if (has_pressure(u)) {
        float core = exp2(-9.*dot(p,p));
        out.alpha *= 1. + u.gravity * (1.32*core-.49) + .29*energy_trigger(u);
    }
    float bank = x_worlds(u).z;
    if (bank > 0.) {
        float3 beam = x_cones<true>(rot2(u.cam_roll)*center,u);
        float catchLight = bank*beam.x*u.particle_accent;
        out.color += float3(.08,.68,.62)*catchLight;
        out.alpha *= 1.+1.2*catchLight;
    }
    return out;
}

vertex ParticleOut particle_vs(
    const device Particle *particles [[buffer(0)]],
    constant VjFrame &u [[buffer(1)]],
    uint vid [[vertex_id]]
) {
    Particle pt = particles[vid];
    if (vid >= 16384u) return shed_vertex(pt,u);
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

    // Cull points outside the largest possible footprint (54 px). Keeping
    // the inverse aspect explicit also preserves the base projection when
    // Metal folds the perspective divisions under fast math.
    float2 margin = float2(1./aspect,1.) * (54./max(1.,u.height));
    if (any(abs(ndc) > 1.+margin)) {
        ParticleOut empty = {};
        empty.position.w = -1.;
        empty.point_size = 1.;
        return empty;
    }
    float band = u.bands[vid & 7u];
    float scale_factor = u.height / 1080.0;
    float size = (3.0 + 10.0 * fract(seed * 5.7) + band * 6.0 + u.kick * 4.0)
               * (3.2 / (z + 0.6)) * scale_factor * sqrt(u.zoom);

    ParticleOut out;
    out.wake = float3(0.);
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
    float p_pump = 0.18 + pow(clamp(perc_drive * 0.95 + punch + 0.26 * gather, 0.0, 1.4), 1.35);
    // Reveal more seeds progressively without respawning or changing the particle budget.
    float cluster = smoothstep(0.40, 1.0, sin(47.0 * seed + u.time_sec * 4.8 + 0.61 * z));
    float sparks = voice(u.bands[6]) * cluster * float(role >= 5u);
    float activity = 0.17 + 0.24 * u.intensity + 0.29 * punch + 0.14 * gather + 0.38 * sparks;
    float visible = 1.0 - smoothstep(activity - 0.10, activity + 0.10, seed);
    // High/vocal particles stay pinpoint crisp; bass/kick particles swell big & dramatic
    float size_boost = (role <= 1u)
        ? (0.75 + u.kick * 0.95 + u.bass * 0.55)
        : ((role <= 4u) ? (0.42 + u.snare * 0.50) : (0.32 + u.high * 0.52 + sparks * 0.75));
    // Depth motion projects radially, with longer streaks on nearby particles.
    float dist = length(xy);
    out.axis = dist > 0.0001 ? xy / dist : float2(1.0, 0.0);
    out.streak = punch * (0.48 + 0.52 * fract(seed * 7.3)) * saturate(0.5 + dist / z);
    float trail = out.streak * (u.drop_scale > 0.0 ? u.drop_scale : 1.0) * (5.0 + 24.0 / (1.0 + z)) * max(0.65, scale_factor);
    out.point_size = clamp(size * size_boost * (0.48 + 0.55 * p_gate) + trail, 1.0, 40.0);
    float2 push = thrust(u);
    float boost = u.drop_overdrive * punch;
    float sweep = smoothstep(0.0, 0.42, push.y);
    out.axis = float2(mix(out.axis.x, copysign(1.0, out.axis.x), sweep), out.axis.y * (1.0 - sweep));
    out.axis = normalize(out.axis);
    float extension = push.x * 0.46 + push.y * 0.65 + boost * (0.80 + 0.80 * seed);
    out.streak = min(1.0, out.streak + extension);
    out.point_size = min(54.0, out.point_size + extension * (4.0 + 27.0 / (1.0 + z)) * max(0.48, scale_factor));
    float3 base_col = palette(float(role) / 8.0 + seed * 0.65 + u.time_sec * 0.14 + band * 0.22, u);
    float spark = (role >= 5u) ? clamp(u.high * 0.50, 0.0, 0.55) : ((role >= 2u) ? clamp(u.snare * 0.40, 0.0, 0.45) : 0.0);
    float3 light = role <= 1u ? body_light(w) : rim_light(w);
    float3 tinted = mix(light, base_col, 0.40 - 0.22 * w.w);
    out.color = mix(tinted, float3(1.0, 0.98, 0.95), spark) * (p_pump + sparks)
              * (0.68 + punch * 0.74);
    if (has_pressure(u)) {
        float run = energy_trigger(u);
        float tension = u.gravity*run;
        float stretch = saturate((1.-u.gravity)*(.54*run + .68*u.pump) + max(0.,u.rebound));
        float scale = stretch*(.51+.49*seed);
        out.streak = saturate(out.streak + scale);
        out.point_size = min(54., out.point_size + scale*(6.+38./(z+1.))*max(.4,scale_factor));
        out.color = mix(out.color, float3(1.,.52,.17) * length(out.color), tension*.73);
    }
    float fade = smoothstep(0.0, 0.2, life) * (1.0 - smoothstep(0.7, 1.0, life))
               * (1.0 - smoothstep(11.0, 17.5, z)) * smoothstep(0.25, 0.8, z);
    out.alpha = visible * fade * max(p_gate, sparks) * (0.10 + 0.32 * perc_drive + 0.14 * band + 0.18 * punch + 0.32 * sparks);
    // Preserve the spark trails at the edges while clearing the bore,
    // hood or rear stage in the first fraction of the stroke.
    if (u.drop_flash > 0.) {
        float3 world = x_worlds(u);
        float gate = saturate(pressure(u)*1.7)*(1.-smoothstep(.07,.30,u.drop_age));
        float3 lane = float3(length(ndc), abs(ndc.x)*.72, abs(ndc.x));
        float3 veil = 1. - smoothstep(.15,1.2,lane);
        out.alpha *= 1.-gate*dot(world, .44+.48*veil);
        float rest = saturate(1.-world.x-world.y-world.z);
        out.alpha *= 1.-gate*rest*(.37+.55*veil.x);
        float eclipse = mix(float(u.scene_a == 11u),float(u.scene_b == 11u),u.scene_morph);
        out.alpha *= 1.-eclipse*saturate(pressure(u)*2.35)*(1.-smoothstep(.28,.82,lane.x));
    }
    if (u.coat > 0.0) {
        float3 pigment = film_dye(.54+.17*ndc.x+.14*u.coat_age, u);
        out.color = mix(out.color, pigment * length(out.color), u.coat*.82);
    }
    if (out.alpha <= 0.0 || u.blackout >= 0.999) out.position.w = -1.0;
    return out;
}

fragment float4 wake_fs(
    ParticleOut in [[stage_in]],
    float2 pcoord [[point_coord]]
) {
    float2 d = pcoord * 2.0 - 1.0;
    float across = dot(d, float2(-in.axis.y, in.axis.x));
    float along = dot(d, in.axis);
    // A little reflected color travels across the gauze. A soft taper
    // at both ends avoids the bright dots and hard tips of a spark.
    float alongWake = along/in.streak;
    if (abs(alongWake) >= 1.) discard_fragment();
    float arc = (1.-alongWake*alongWake);
    float wave = arc*(in.wake.y+.050*sin(3.*alongWake+6.28*in.wake.z));
    float y = (across-wave)/(in.wake.x*(1.-.40*alongWake));
    float soft = exp2(-1.35*y*y);
    float sheen = exp2(-5.*(y+.34*alongWake)*(y+.34*alongWake));
    float veil = sqrt(arc)*(.62*soft+.25*sheen+.13*exp2(-.25*y*y));
    float phase = sin(2.5*alongWake + .68*y + 5.*in.wake.z);
    float3 dye = in.color;
    float3 pearl = saturate(dye + .44*phase*(dye.gbr-dye.brg) + .07*sheen);
    return float4(pearl, in.alpha*veil);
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
    drive = max(drive, (rt - 1.0) * 0.31);
    if (drive > 0.01) {
        float radius = (1.5 + 2.5 * drive + 4.0 * w.y + punch * (3.0 + 4.5 * w.y)) * max(0.5, u.height / 1080.0);
        float3 bloom = float3(0.0);
        for (int i = 0; i < 8; i++) {
            float ang = float(i) * 0.78539816;
            float2 off = float2(cos(ang), sin(ang)) * texel * radius * ((i & 1) ? 1.0 : 0.5);
            float3 s = hdr.sample(lin, uv + off).rgb;
            bloom += s * smoothstep(0.06, 0.72, max(s.r, max(s.g, s.b)));
        }
        // Midtones keep their edge detail through repeated RT pumps.
        rt = 1. - (rt-1.)*.28;
        col += bloom * (drive * rt * (0.035 + 0.022 * w.y - 0.015 * w.w + 0.03 * punch));
    }

    float2 screen = in.uv - 0.5;
    col *= 1.0 - dot(screen, screen) * 0.94;

    // Only the explicit strobe mode introduces a periodic gate.
    float invert = saturate(u.invert_pulse);
    if (fx_strobe == 1u) {
        float pulse = smoothstep(0.55, 0.98, max(u.kick, max(u.snare * 0.95, u.drop_flash)));
        col += palette(u.clock_sec * 0.5, u) * pulse * step(0.5, fract(u.clock_sec * 16.0)) * 0.42;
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
