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
    float passage;
    float hand_roll;
    uint fx_flags;
    float zoom;
    float bloom_gain;
    float particle_accent;
    float invert_pulse;
    float mood_weights[5];
    float drop_direction; // +1 forward, -1 lateral, 0 free
    float drop_reveal;    // deepest LT above half during a hold
    float drop_overdrive; // RT at release
    float drop_age;       // seconds from impact
    float drop_scale;     // 0.60..1.00, already applied to drop_flash
    uint burst_palette; // 1..8 selects the wave color, zero disables
    float squeeze, surface, coat, surface_age, scatter_age, coat_age;
    float gravity, rebound, pump, clock_sec;
};
static_assert(sizeof(VjFrame) == 420, "VjFrame must match vj_abi.h");

static inline float energy_trigger(constant VjFrame &u) {
    return saturate(u.bloom_gain - 1.);
}
static inline bool has_pressure(constant VjFrame &u) {
    return u.gravity > 0. || u.bloom_gain > 1. || u.pump > 0. || u.rebound != 0.;
}

static inline float4 moods(constant VjFrame &u) {
    // Beach shares the organic and soft geometry equally. Its tide and
    // sunset lighting use the independent Beach weight before feedback.
    float swell = 0.5 * u.mood_weights[1];
    return float4(u.mood_weights[0] + swell, u.mood_weights[2] + swell,
                  u.mood_weights[3], u.mood_weights[4]);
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
    // Lounge coasts through the decay, Warehouse snaps back to the grid.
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

// Six sockets per fixture. C assigns one, two or three independent gels
// or the complete spectral wheel. P moves the gels, never the shadow grade.
// Linear RGB. Leave a little light in the other channels for specular detail.
constant float3 kGels[8] = {
    float3(.958,.526,.112), float3(.476,.220,.653),
    float3(.737,.914,.561), float3(.091,.032,.164),
    float3(.625,.503,.771), float3(.417,.547,.258),
    float3(.311,.139,.031), float3(.901,.042,.725)
};
static inline float3 lamp(float hue) {
    float3 c=spectral_rainbow(hue);
    return .006+.994*c*c;
}
static inline float gel_slot(float n, uint spread, float3 hues) {
    if (spread == 0u) return hues.x;
    if (spread == 1u) return fract(n*.5)<.25 ? hues.x : hues.y;
    float q=fract(n/3.+.08);
    return q<.333 ? hues.x : q<.667 ? hues.y : hues.z;
}
static inline float3 paint(float slot, constant VjFrame &u) {
    uint spread=(u.fx_flags>>16u)&15u;
    float3 a=kGels[u.palette_a&7u], b=kGels[u.palette_b&7u];
    float morph=saturate(u.palette_morph);
    if (spread>=3u)
        return mix(lamp(a.x+slot/6.+.032),lamp(b.x+slot/6.+.032),morph);
    float i=floor(slot), blend=smoothstep(.21,.79,fract(slot));
    float3 first=mix(lamp(gel_slot(i,spread,a)),lamp(gel_slot(i+1.,spread,a)),blend);
    if (u.palette_a==u.palette_b || morph<=0.) return first;
    float3 last=mix(lamp(gel_slot(i,spread,b)),lamp(gel_slot(i+1.,spread,b)),blend);
    return mix(first,last,morph);
}
static inline float3 palette(float t, constant VjFrame &u) {
    return paint(6.*fract(t),u);
}

static inline float3 body_light(float4 w) {
    return w.x * float3(0.012, 0.65, 0.32) + w.y * float3(0.38, 0.038, 0.28)
         + w.z * float3(0.014, 0.70, 1.0) + w.w * float3(0.32, 0.41, 0.52);
}

static inline float3 rim_light(float4 w) {
    return w.x * float3(0.42, 1.0, 0.085) + w.y * float3(0.96, 0.37, 0.16)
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
        case 12u: v=.62*radial+.16*axis*side; turn=.10*fan; break;
        case 13u: v=.69*edge*side+.13*radial; turn=fan*.08; break;
        case 14u: v=.34*up+.10*fan*right+.06*edge; turn=.96*fan; break;
        case 15u: v=.59*orbit*side+.18*radial; turn=side*1.61; break;
        case 16u: v=.53*radial+.051*edge*side; turn=.08*fan; break;
        case 17u: v=.57*edge*side+.30*radial; turn=.32*fan; break; // along a stay
        case 18u: v=.56*up+.17*edge*side; turn=2.2*fan; break; // flying spray
        case 19u: v=.58*orbit*side-.11*up; turn=side*2.1; break; // the blade arc
        case 20u: v=.51*axis*side+.18*radial; turn=0.; break; // a stair lip
        case 21u: v=.59*right+.15*edge*side+.13*up; turn=.74*fan; break;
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
    } else if (world == 12u) {
        float2 direction=sign(group.yz-.5);
        p=rot2(-u.hand_roll)*(direction*mix(.078,.41,site.x)*u.zoom);
    } else if (world == 16u) {
        float phi=6.2831853*group.y;
        p=rot2(-u.hand_roll)*((.29*sqrt(group.z)*float2(cos(phi),sin(phi))-float2(0.,.062))*u.zoom);
    } else if (world >= 17u && world <= 21u) {
        // Seed near the stays, low tide, suspended lenses, stair lips or
        // broad vinyl surface. Luminous contour search anchors the spark.
        float2 q=group.yz-.5;
        if (world==17u) q=float2(.97*q.x,.59*q.y-.083);
        if (world==18u) q=float2(1.18*q.x,.30*q.y+.11);
        if (world==19u) q=float2(.69*q.x,.30*q.y+.04);
        if (world==20u) q=float2(1.12*q.x,.55*q.y-.05);
        if (world==21u) q=float2(1.23*q.x,.33*q.y+.12);
        p=rot2(-u.hand_roll)*(q*u.zoom);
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
    float3 path = shed_motion(world,p,edge,fan,side,world>=12u?u.hand_roll:u.cam_roll,junction,group.y < .42);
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

    // Club lifts the spray, Warehouse pulls sparks toward the nearest rail.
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
    // Plankton can hide the whole animal. Its distance is also a
    // per-sample upper bound on the minimum distance we can return.
    float3 orb_p = fmod(q + float3(0.0, sin(u.time_sec * 0.6) * 0.8, 0.0) + 1000.0, 2.6) - 1.3;
    float plankton = length(orb_p) - (0.14 + u.bass * 0.10);
    float reef = max(plankton, 1.15 - length(p.xy));
    float r = length(cell.xz);
    float h = max(cell.y, 0.0);
    float flex = voice(u.bands[2]);
    float shell = length(float2(r, cell.y * (1.28 + 0.15 * u.kick - 0.54 * draw))) - 1.18 * pulse * (1.0 - 0.28 * draw);
    // Shell ripple <= .055, hem radius .036, skirt height <= .15.
    // A folded tendril has unchanged radius before the drift, radial
    // shift and vertical wobble. Bound all three plus its .068 radius.
    float bellMin = max(abs(shell)-.091, cell.y-.186);
    float push = max(.68, abs(.84*pulse-.14*h)+.185);
    float sway = h*1.415*(.065+.19*flex)*(1.-.96*draw);
    float tentacleMin = max(r - (push+.158+sway), max(-.28-cell.y,h-3.01));
    // smin(a,b,.25) lowers the smaller input by at most .0625.
    if (min(bellMin,tentacleMin) > reef+.063) return reef;
    float a = polar_angle(cell.xz);
    float rib = cos(a * 12.0 + cell.y * 1.6 + t * 0.65);
    float skirt = 0.09 * rib + 0.06 * sin(a * 6.0 - t * 2.2);
    float bell = max(abs(shell - 0.055 * rib * smoothstep(0.1, 1.0, r)) - 0.026, cell.y - skirt);
    float hem = length(float2(shell - 0.055 * rib, cell.y - skirt)) - 0.036;
    bell = min(bell, hem);

    if (tentacleMin > min(reef,bell)+.251) return min(reef,bell);
    float flow = voice(u.bands[3]);
    float2 drift = h * float2(sin(h * 2.15 - t * 1.8 + flow * 1.5), cos(t + h * 2.4 + flow)) * (0.065 + 0.19 * flex);
    float2 tp = kfold(cell.xz + drift * (1.0 - 0.96 * draw), 9.0);
    float spread = 0.84 * pulse - h * 0.14 + (0.10 + 0.085 * flex) * sin(h * 3.1 - t * 2.5 + 2.4 * flow);
    float bundle = 0.14 + 0.50 * exp2(-5.0 * h) + 0.04 * sin(h * 6.0 + t * 5.0);
    tp.x -= mix(spread, bundle, draw);
    tp.y += (0.09 - 0.07 * draw) * cos(h * 4.5 + t * 2.4 - flow * 2.0);
    float tentacle = length(tp) - (0.034 + voice(u.bands[5]) * 0.016 + 0.018 * draw) * saturate(1.2 - (0.35 - 0.16 * draw) * h);
    tentacle = max(tentacle, max(-0.28 - cell.y, h - 2.75 - 0.26 * sin(4.0 * a + t)));

    float d = smin(bell, tentacle, 0.25);
    return min(d, reef);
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
    float socket = depth*.085 + a*.318309886 + .18*sin(3.*a+depth*.5) + .065*wave + .088*material;
    float3 base = palette(socket,u);
    float3 rim = palette(socket+.167,u);
    float3 pigment = palette(socket+.335,u);
    float3 diffuse = mix(base,pigment,.067+.16*material)*(1.07+.16*material);
    float3 sheen = rim*1.06+.028;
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
        float3 laser = paint(floor(fan),u);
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
    float3 tint = paint(lane,u);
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
    float3 base = palette(1.42*slope.x,u), edge = palette(1.42*slope.x+.175,u);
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
template<bool Pressure, bool Neon>
__attribute__((always_inline)) static inline float3 play_surface(float3 c, float2 lens, float depth, float glow, float wire,
                                  float2 roomPath, float exposed, constant VjFrame &u) {
    float2 path = Neon ? roomPath : contour(u.scene_a, lens, depth);
    if (!Neon && u.scene_morph > .001 && u.scene_b != u.scene_a)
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
        float coatWeight=saturate(u.coat*(.73+.63*wipe))*exposed;
        if (Neon) {
            // Reflect a moving narrow gel in the polished parts only.
            // Across a transition interpolate the finish, not the pose.
            float custom=mix(float(u.scene_a>=17u && u.scene_a<=21u),float(u.scene_b>=17u && u.scene_b<=21u),u.scene_morph);
            float spec=smoothstep(.16,.91,wire+.42*glow+.44*peak);
            float filmMask=saturate((.08+.44*glint+.45*spec)*smoothstep(.019,.34,peak));
            float lobe=.52+.36*spec+.26*glint;
            float3 glaze=dye*(peak*lobe+.28*wire+.09*glint)+.26*c;
            chrome=mix(chrome,glaze,custom);
            coatWeight*=mix(1.,filmMask,custom);
        }
        c=mix(c,chrome,coatWeight);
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

// In the procedural rooms, the same point on a wall drives its emission,
// reflections, B contour and Y film. Coordinates are in viewport heights.
struct Room {
    float3 light;
    float depth, glow, wire;
    float2 path;
    float hardware; // Hardware and recessed joints protected from broad dye washes.
    float skyWeight; // Visible fraction of the sky behind the liquid.
};
static inline Room join_room(Room a, Room b, float k) {
    return {mix(a.light,b.light,k),mix(a.depth,b.depth,k),mix(a.glow,b.glow,k),
            mix(a.wire,b.wire,k),mix(a.path,b.path,k),mix(a.hardware,b.hardware,k),mix(a.skyWeight,b.skyWeight,k)};
}
static inline float glint(float d, float k) { return exp2(-abs(d)*k); }
static inline float dice(float2 a) {
    float3 q = fract(a.xyx*float3(.1031,.1030,.0973));
    q += dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
// Periodic depth noise. Interpolate through the last cell into the first.
static inline float sediment(float2 a) {
    float2 p=floor(a),t=fract(a);
    t*=t*(3.-2.*t);
    float2 q=float2(p.x,64.*fract(p.y/64.));
    float2 v=float2(p.x,64.*fract((p.y+1.)/64.));
    return mix(mix(dice(q),dice(q+float2(1,0)),t.x),
               mix(dice(v),dice(v+float2(1,0)),t.x),t.y);
}
static inline float3 tube(float d, float size, float3 tint) {
    float x=abs(d)/max(.00012,size);
    return tint*(1.92*(1.-smoothstep(.59,1.58,x))+.29*exp2(-x*.93))
          +(.11+.85*tint)*exp2(-x*x*2.3);
}
static inline float cap(float2 p) { return max(abs(p.x),abs(p.y)); }

// Gates are fixed to integral world coordinates. For a gate N ahead of
// eye distance S the projected half-width is focal / (N - S). Approaching
// a gate thus accelerates it offscreen while the next one grows behind it.
// All landmark families repeat over 64 gates, including the ragged rock.
static inline float flight(constant VjFrame &u) {
    return u.passage >= 1. ? u.passage-1. : 64.*fract((.20*u.cam_z+.53*u.time_sec)/64.);
}
static inline float marker(float n) {return fract(.5*n)*2.;}
static inline float ahead(float i, float travel) {return i+fract(-travel);}
// Shadow references for indirect bounce from the room.
static inline float3 body_dye(float4 w) {
    return w.x*float3(.006,.82,.39)+w.y*float3(.33,.038,.23)
         + w.z*float3(.012,.60,1.)+w.w*float3(.19,.24,.31);
}
static inline float3 rim_dye(float4 w) {
    return w.x*float3(1.,.40,.031)+w.y*float3(1.,.39,.16)
         + w.z*float3(1.,.012,.48)+w.w*float3(1.,.003,.009);
}
// Keep the five room functions separate. Inlining them into the rig
// pipeline produced unstable Neon Tunnel pixels on a zero-weight retarget.
__attribute__((noinline)) static Room corridor(float2 p, Motion m, float4 w, constant VjFrame &u) {
    float4 a=m.pose;
    float t=u.time_sec, travel=flight(u);
    float2 q=p*float2(1.+a.x*.40-.14*a.y,1.-.055*a.y);
    q+=w.x*.048*q.yx*sin(q.yx*7.+t*.66+m.flow);
    float r=max(.012,cap(q));
    float lens=1.12+.15*m.draw;
    float z=lens/r, station=z+travel;
    float across=abs(q.x)>abs(q.y)?q.y/r:q.x/r;
    float side=abs(across);
    float phase=station*6.2831853;
    float wobble=sin(phase*3.+9.*across+3.*m.flex)+.49*sin(across*24.+phase*6.+t)+.24*sin(phase*15.+27.*across);
    float reflection=glint(fract(3.*z+travel+.046*wobble+.13*m.flow)-.5,19.);
    float seam=glint(fract(.5+station)-.5,105.);
    float corner=glint(side-1.,70.);
    float3 wallColor=paint(abs(q.x)>abs(q.y)?step(.0,q.x):2.+step(.0,q.y),u), trim=paint(2.,u);
    float vein=abs(across)-.61-.16*sin(phase*.5+.68*t);
    float branches=glint(abs(vein)-.077*(1.+sin(phase+t)),91.)+glint(vein,106.);
    float streak=glint(fract(station*.5+t*.55)-.5,7.);
    float gloss=powr(saturate(.5+.5*sin(phase+2.*across+1.8*m.flow)),5.);
    float3 c=wallColor*((.009+.14*gloss+.36*reflection)*(.80+.15*wobble)+corner*.30+.022*seam);
    float dash=smoothstep(.27,.35,fract(station*6.))*(1.-smoothstep(.69,.77,fract(station*6.)));
    float hot=glint(side-.80,80.)+.47*glint(side-.847,140.);
    float cable=glint(side-.93+.004*wobble,92.);
    c*=1.-.87*seam;
    c*=1.-.69*w.w;
    c+=wallColor*(.57*cable+.31*glint(side-.58-.022*wobble,38.)*reflection);
    c+=trim*(hot*dash*(.13+1.22*smoothstep(-.25,.25,cos(phase*.5)))+w.x*branches*(.26+1.36*streak));
    c+=w.y*trim*(.054+.32*reflection)*smoothstep(0.,.24,q.y);
    c+=w.w*trim*glint(side-.64,91.)*glint(fract(station*3.)-.5,11.)*(1.+2.*u.kick);
    float wire=0., gain=0.;
    for(int i=0;i<13;++i) {
        float n=ahead(float(i),travel), id=ceil(travel)+float(i);
        float wave=glint(n-1.8-14.*u.drop_age,1.38);
        float open=a.y*glint(n-2.,.61)+1.72*wave*(a.y+a.w)+a.w*smoothstep(5.,8.,n);
        float h=lens*(1.+.16*open)/max(.10,n);
        float rising=glint(fract(id*.25-t*.53+q.y*.49)-.5,6.);
        float turn=dot(w,float4(.17,.064,.11,0.))*sin(id*.78539816);
        h*=1.+.036*w.x*sin(id*1.5707963+t*.76)+.087*w.z*rising-.069*w.w*u.kick;
        float2 frame=abs(rot2(turn)*q)-h*float2(1.+.46*open,.99+.09*open);
        float cornerRadius=h*dot(w,float4(.18,.51,.035,0.));
        float2 roundBox=frame+cornerRadius;
        float d=length(max(roundBox,0.))+min(max(roundBox.x,roundBox.y),0.)-cornerRadius;
        d+=w.x*.045*h*sin(9.*(q.x+q.y)+id*1.5707963+t*.55);
        float flash=u.kick*glint(n-1.-15.*u.beat_phase,.78);
        float hat=u.high+voice(u.bands[6]);
        float edge=glint(length(frame),82.);
        float bright=(1.-smoothstep(9.,13.,n))*(1.+.84*open+1.3*flash);
        float core=.00081+.014*h+.00086*m.edge;
        float3 dye=paint(8.*fract(id*.125),u);
        float tabs=glint(min(abs(frame.x),abs(frame.y))-.145*h,38./max(h,.15));
        float3 rim=tube(d,core*(1.-.68*w.w+.42*w.y),dye);
        float joint=smoothstep(.05,.15,abs(q.x)+abs(q.y));
        rim*=1.-w.w*(.55+.34*step(.89,fract(3.*across)));
        rim+=trim*w.w*joint*glint(d-.041*h,105./max(h,.11))*(1.3+2.*u.kick);
        rim+=w.y*dye*glint(d+.047*h,13./max(h,.16))*.38;
        rim+=w.z*tube(d+.105*h,core*.67,mix(trim,wallColor,marker(id)))*(.67+rising);
        rim+=trim*(.3+2.1*marker(id))*tabs*glint(d-.030*h,75./max(h,.15));
        c+=(rim+(.62+hat*2.)*edge*trim)*bright;
        gain+=glint(d,21.)*bright;
        wire+=glint(d,134.)*bright;
    }
    c*=smoothstep(.074,.126,r);
    float skirt=glint(side-.918,44.);

    c+=trim*skirt*u.surface*(.28+1.5*glint(fract(station*.25-1.66*u.surface_age)-.5,15.));
    return {c,min(z,14.),gain,wire,float2(-.21*z+.37*side,across+.14*reflection)};
}

__attribute__((noinline)) static Room weave(float2 p, Motion m, float4 w, constant VjFrame &u) {
    float4 a=m.pose;
    float2 q=float2(p.x+p.y,p.x-p.y);
    float slack=(1.-m.draw)*(1.-w.w);
    float2 arc=sin(q.yx*4.4+u.time_sec*.68+1.8*m.flex);
    q+=slack*(.093*w.x+.164*w.y)*arc*length(q);
    float3 strand=paint(0.,u),spark=paint(1.,u);
    q+=slack*float2(.034+.12*m.flex,-.04-.088*m.flow)*q.yx;
    float r=cap(q);
    float travel=flight(u), lens=1.24+.125*m.body+.105*m.draw;
    float separation=.32*a.y+.24*a.w;
    float3 c=0.;
    float wires=0., glow=0.;
    for (int i=0;i<14;i++) {
        float id=ceil(travel)+float(i), n=ahead(float(i),travel);
        float layer=marker(id), dir=2.*layer-1.;
        float h=lens/max(.09,n);
        float2 v=rot2(slack*.137*sin(id*.78539816))*q;
        v+=dir*float2(.10+.035*m.flex+separation,.037+.06*m.flow-.32*separation)*h;
        float pulse=glint(h-.52+u.drop_age*1.30,13.)*a.y;
        float2 delta=abs(v)-h*(1.+.14*pulse-.13*a.x);
        float d=max(delta.x,delta.y);
        float pin=glint(length(delta),39./max(.16,h));
        float3 dye=paint(8.*fract(id*.125),u);
        float core=.00062+.00340*h+.00055*m.edge;
        float fade=1.-smoothstep(9.,14.,n);
        float strength=.74+.20*layer+.7*pulse+.35*m.draw;
        float strandY=min(delta.x,delta.y)/max(.04,h);
        float chase=glint(fract(.25*id+strandY*.3-u.time_sec*.64)-.5,7.);
        float fork=.173*h*sin(3.14159265*strandY);
        float glowArc=glint(d-.073*h,20./max(.10,h));
        float bars=step(.36,fract(strandY*7.+.25*floor(u.time_sec*6.)));
        float3 trail=tube(d,core*(1.+1.4*w.y-.42*w.w),dye);
        trail*=1.-w.w*(.31+.60*bars);
        trail+=w.y*spark*.33*glowArc;
        trail+=w.x*(strand+.52*spark*chase)*glint(abs(d)-abs(fork),.87/core);
        trail+=w.z*tube(d+.11*h,core*.7,mix(spark,strand,layer))*(.33+m.draw+.76*chase);
        trail+=w.w*bars*spark*glint(d-.027*h,1.9/core)*(1.+u.kick*1.8);
        c+=fade*(strength*trail+pin*(.74+2.8*voice(u.bands[6])+3.*pulse)*(.55+spark));
        c+=dye*fade*(.18+separation*1.8)*glint(d-.049*h,380.);
        glow+=fade*glint(d,80.);
        wires+=fade*glint(d,340.);
    }
    float spoke=polar_angle(p)*71.3;
    float id=dice(float2(floor(spoke),8.));
    float streak=smoothstep(.26,.60,id)*glint(fract(spoke)-.5,19.)*glint(fract(.5*(lens/max(r,.04)+travel)+id*17.)-.5,13.);
    c+=(.10+strand)*streak*(1.-.74*w.y-.57*w.x)*smoothstep(.24,.88,r)*(1.+3.*id+u.high);
    float2 ratios=abs(q)/max(.05,r);
    c+=(.67*strand)*(glint(ratios.x,117.)+glint(ratios.y,117.))*glint(fract(lens/max(r,.04)+travel)-.5,6.);
    c*=smoothstep(.064,.165,r);
    return {c,min(13.,1./(.04+r)),glow,wires,float2(2.6*q.x,q.y)};
}

// Reflections are traced in the water plane for each hoop individually.
// Ripples compress with distance. The teeth of rock occlude both branches.
__attribute__((noinline)) static Room grotto(float2 p, Motion m, float4 w, constant VjFrame &u) {
    float4 a=m.pose;
    float t=u.time_sec, travel=flight(u);
    float3 stoneColor=paint(1.,u), gleam=paint(2.,u);
    p.y-=.016;
    float r=max(.023,length(p));
    float h=max(.022,p.y+.01), z=.24/h;
    float2 water=float2(p.x*(4.-1.8*w.y)/h,(z+travel)*16.);
    float wave=sediment(water)+.46*sediment(water*3.-float2(t,0.))-.73;
    float wake=glint(p.y-.094-u.drop_age*.79,20.)*a.y;
    float swell=sin(25.132741*(z+travel)+t*1.4+7.*wave+4.*m.flow);
    float waveY=dot(w,float4(.91,.57,.39,.14))*(.16+.25*m.body+.34*u.bass+1.08*wake+.35*u.surface)*(wave+.29*swell);
    float wall=1.03/r+travel;
    float2 rock=float2(7.*p.y/r+2.2*p.x/r,2.*wall);
    float grain=sediment(rock), chip=abs(2.*sediment(rock*2.+grain)-1.);
    float rough=abs(2.*sediment(rock*7.-chip)-1.);
    float ribs=abs(chip-.3*grain+.14*rough);
    float jagged=.45*grain+.35*chip+.2*rough;
    float rim=glint(ribs-.21,19.);
    float vault=smoothstep(.17,.49,r+.17*(grain-.5));
    float rockLight=(.021+.15*rim+.15*powr(rough,4.))*(.28+.72*grain);
    float3 c=stoneColor*rockLight*vault*(.91+.54*w.x-.65*w.w);
    float3 reflected=0.;
    float sky=0., wire=0., glow=0.;
    float3 spill=0.;
    for (int i=0;i<10;i++) {
        float j=float(i)+fract(-travel);
        float n=float(i)+ceil(travel);
        float back=glint(j-1.8-13.*u.drop_age,1.37)*(a.y+a.w);
        float radius=1.02/max(.08,j);
        float cx=.26*radius*sin(.78539816*n);
        float waterline=radius*.30;
        float2 pos=float2(p.x-cx,p.y);
        float2 mirror=float2(pos.x+h*.20*wave,2.*waterline-p.y+h*.41*waveY);
        float sweep=.5+.5*sin(t*.63+.78539816*n);
        float aperture=radius*(1.+.071*w.y*sweep-.04*w.w*u.kick)*(.94-.27*m.draw-.29*a.x+.038*m.flex+.22*a.y+.52*back);
        float d=length(pos)-aperture;
        float dm=length(mirror)-(aperture+radius*(.29*a.w-.13*a.y));
        float fade=smoothstep(.01,.49,j)*(1.-smoothstep(6.,10.,j));
        float3 dye=paint(8.*fract(n*.125),u);
        float phi=polar_angle(pos);
        float crescent=.5+.5*sin(phi+.72*t+n*.78539816);
        float teeth=smoothstep(.15,.23,fract(phi*3.8197186+.5));
        float organic=smoothstep(.018,.11,abs(sin(phi*3.+n*1.5707963)));
        float light=1.-w.w*(1.-teeth)-w.x*(1.-organic)-w.y*.74*(1.-crescent);
        float paired=glint(fract(.25*n-u.time_sec*.53)-.5,5.);
        float visible=1.-smoothstep(waterline-.001,waterline+.001,p.y);
        float slit=.135+.065*sin(t*.42+n*.78539816);
        float arch=smoothstep(.009,.017,abs(pos.x-slit*pos.y-.48*radius));
        float tubeWidth=.00074+.020*radius+.00063*m.edge;
        tubeWidth*=1.+2.2*w.y*crescent-.41*w.w;
        float3 rim=tube(d,tubeWidth,dye)*light;
        rim+=w.z*tube(d+.115*radius,.58*tubeWidth,mix(gleam,stoneColor,marker(n)))*(.45+paired);
        rim+=w.w*gleam*teeth*glint(d+.048*radius,1.47/tubeWidth)*(1.+1.5*u.kick);
        c+=rim*visible*fade*(.024+.976*arch)*(.76+.38*back);
        float lengthFade=1.-w.w*smoothstep(.022,.086,p.y-waterline);
        float3 image=tube(dm,tubeWidth*(1.52-.77*w.z),dye);
        image+=w.z*glint(dm+.105*radius,1./tubeWidth)*gleam;
        // A negative trough would subtract light from retained HDR (frame 4408).
        reflected+=image*(1.-visible)*fade*light*lengthFade*max(0.,.44+.45*wave+.19*swell+.22*a.w);
        spill+=dye*glint(d,6.)*fade;
        glow+=glint(d,26.)*fade*visible;
        wire+=glint(d,96.)*fade*visible;
        sky+=glint(dm,23.)*(1.-visible)*fade;
    }
    float shore=smoothstep(.035,.082,p.y)*(1.-smoothstep(.27,.56,abs(p.x)-p.y*.7+.14*jagged));
    float spur=smoothstep(.50,.524,-p.x+.16*jagged+.19*p.y+.039*sin(18.*p.y))
             *(.55+.45*cos(wall*3.14159265));
    float outer=smoothstep(.42,.55,abs(p.x)+.12*jagged-.27*p.y);
    float mask=max(spur,outer*.68);
    c+=spill*rockLight*1.65*vault;
    c+=shore*(reflected+sky*.36*stoneColor*(1.-.85*w.w)*(.49+.32*swell+.46*wake)+wake*.25*gleam);
    c=mix(c,rockLight*(.30*stoneColor+spill*1.32)*(1.-.72*mask),mask);
    float2 air=p*60.+float2(t*.23,t*1.1);
    float speck=glint(length(fract(air)-.5),12.)*step(.90,dice(floor(air)));
    c+=speck*(spill+gleam*1.21)*(voice(u.bands[6])+.32*u.high)*1.9*(1.-mask);
    float moss=glint(ribs-.36,15.)*powr(jagged,2.);
    c+=w.x*(moss*stoneColor*.46*vault+gleam*shore*glint(wave-.31,22.)*sky*.47);
    c*=smoothstep(.061,.116,r);
    return {c,min(15.,.96/r),glow+sky*.26,wire,float2(3.1*p.y+.34*abs(p.x)+.05*wave, .52*jagged+waveY)};
}

// Shutter rings rotate around a fixed optical axis. Radial overlap lets the
// teeth of successive drums interleave without a seam between moving rows.
__attribute__((noinline)) static Room escapement(float2 p, Motion m, float4 w, constant VjFrame &u) {
    float4 a=m.pose;
    float r=max(.009,length(p)), angle=polar_angle(p);
    float travelDepth=flight(u);
    float z=1.02/r+travelDepth;
    float lock=saturate(m.draw+.98*a.x);
    float3 c=0.;
    float glow=0., wire=0.;
    float3 oxide=paint(1.,u), edgeLight=paint(2.,u);
    for(int i=-1;i<=1;i++) {
        float n=floor(z+.5)+float(i);
        float odd=fract(n*.5)*2., signDrum=1.-2.*odd;
        float travel=u.time_sec*(.69+odd*.46)+m.flow*.52+odd*.7*m.flex;
        // Pull by at most one tooth. Locking after minutes of travel
        // must never unwind that accumulated angle.
        float phase=travel+lock*(smoothstep(.35,.65,fract(travel))-fract(travel));
        float sweep=sin(n*.78539816+angle*4.-u.time_sec*3.);
        float branch=sin(5.*angle+1.5707963*n+u.time_sec);
        float drive=phase+.21*u.kick*(1.-lock);
        drive+=w.x*.19*branch+w.y*.15*sin(phase*2.)+w.z*.31*sweep;
        drive+=w.w*(smoothstep(.44,.56,fract(phase))-fract(phase));
        float twist=angle*2.54647909+signDrum*drive;
        // Rotate a single bank on a tap. The travelling diagonal cuts a
        // helical opening across the nested chevrons on a harder throw.
        float bank=glint(sin(angle-.16*u.time_sec-.19634954*n),3.8)*a.y;
        float screw=(a.y+.85*a.w)*(.5+.5*cos(3.*angle+1.47262156*n+9.*u.drop_age));
        twist+=.77*bank+.62*screw+.43*a.w*glint(r-.16,15.);
        float tip=abs(fract(twist)-.5)*2.;
        float scallop=.5-.5*cos(3.14159265*tip);
        float shape=tip+w.y*(scallop-tip)+w.x*.29*branch+w.z*.55*sweep;
        float d=n-z-.21+.31*shape-.32*screw-.25*bank;
        float tooth=(1.-smoothstep(.83,.96,tip*(1.-.39*w.y)))*(1.-smoothstep(.44,.54,abs(d)));
        tooth*=1.-w.w*smoothstep(.24,.28,abs(d-.05));
        float bevel=glint(tip-.81,24.);
        float lip=glint(d-.31,46.);
        float inset=glint(d-.21,30.);
        float rib=glint(d+.28,23.)*(1.-smoothstep(.35,.52,tip));
        float flash=glint(tip-.72,18.)*glint(d-.25,16.)*(.8+voice(u.bands[6])*3.+u.high);
        float reflected=glint(tip-.32-.24*sin(d*7.+twist),11.);
        float shine=.018+.32*reflected+.25*bevel+.47*inset+1.36*rib+2.6*lip;
        float3 dye=paint(8.*fract(n*.125),u);
        float fin=glint(d+.356,61.)*smoothstep(.39,.55,tip);
        float trail=glint(abs(tip-.5)-.25*(1.+sin(6.*d+branch)),27.);
        float haze=glint(d-.31,8.);
        c+=edgeLight*tooth*(fin+w.x*trail*(.26+.61*glint(d-.07,7.))+.54*w.y*haze);
        c+=w.z*(.13+edgeLight)*odd*glint(tip-.75,44.)*glint(d-.12,21.);
        c+=tooth*(dye*shine*(1.-.68*w.w)+(.2+edgeLight)*(.42*lip+flash))*(1.+.62*bank+.4*screw);
        c+=oxide*haze*.13;
        c+=w.w*edgeLight*glint(d-.092,74.)*step(.15,tip)*(1.+1.65*u.kick);
        wire+=tooth*(bevel+lip);
        glow+=tooth*shine*.35;
    }
    float pupil=.062+.025*a.y-.012*a.x;
    float active=smoothstep(pupil,pupil+.032,r);
    c*=active;
    c+=oxide*glint(r-pupil-.014,182.)*.26;
    return {c,min(14.,1./r),glow*active,wire*active,float2(angle*.63662+.07*z, .39*sin(z*1.57079633)+.1*cos(angle*16.))};
}

static inline float3 pinspot(float3 reflected, float3 source, float3 tint, float size) {
    float facing=1.-saturate(dot(reflected,normalize(source)));
    return tint*(.26*exp2(-facing*8.)+2.4*exp2(-facing*size)+3.8*exp2(-facing*size*8.));
}
__attribute__((noinline)) static Room ballroom(float2 p, Motion m, float4 w, constant VjFrame &u) {
    float4 a=m.pose;
    float t=u.time_sec;
    float radius=.309;
    float2 ball=(p+float2(0.,.062))/radius;
    float r=length(ball);
    float3 blue=paint(1.,u), pink=paint(0.,u);
    float3 gold=paint(2.,u);
    float copper=glint(sin(p.x*3.3+p.y*4.-t*.65),3.2);
    float cluster=glint(sin(9.*p.x+t*.83)+.6*cos(11.*p.y+t*.72),2.9);
    float relay=glint(fract(1.5*t-2.3*p.x)-.5,6.);
    float cut=glint(p.y+.16*sin(3.*t)-.18*p.x,54.);
    float chase=w.x*cluster+w.y*copper+w.z*relay+w.w*cut;
    float3 c=0.;
    float wire=0.,glow=0.;
    float focus=saturate(m.draw+.94*a.x);
    float belt=.44-.40*focus+.72*a.y+.54*a.w;
    float2 path=float2(2.*p.y+.3*abs(p.x),p.x);
    if (r<1.) {
        // Exact sphere projection. Quantize the normal in longitude and
        // latitude, adjusting the number of tiles to the local circumference.
        float z=sqrt(max(0.,1.-r*r));
        float lat=asin(clamp(ball.y,-1.,1.));
        float spin=.224*t;
        float pitch=3.14159265/29.;
        float row=lat/pitch+.5;
        float v=floor(row)*pitch;
        float count=max(4.,2.*round(29.*cos(v)));
        float col=(atan2(ball.x,z)+spin)*(.15915494*count);
        float lon=(floor(col)+.5)*(6.28318531/count)-spin;
        float3 n=float3(sin(lon)*cos(v),sin(v),cos(lon)*cos(v));
        float3 refl=2.*n.z*n-float3(0,0,1);
        float2 tile=fract(float2(col,row))-.5;
        float grout=1.-smoothstep(.407,.498,cap(tile));
        float facet=dice(float2(floor(col)-count*floor(floor(col)/count),floor(row)));
        float bounce=sin(t*.97+4.*m.flow);
        float north=.12+belt, sweep=sin(t*.52+1.4*m.flex);
        float3 shine=pinspot(refl,float3(-.88,-north,.46),blue,79.)
                    +pinspot(refl,float3(.83,north,.57),pink,55.)
                    +pinspot(refl,float3(.24*sweep,-north,.92),mix(blue,gold,.67),104.)
                    +pinspot(refl,float3(.73,-belt,-.72),gold,62.)
                    +pinspot(refl,float3(-.49,.85*belt,-.61),blue,67.);
        float band=glint(abs(v)-belt*.76,15.);
        float shimmer=.6+.4*sin(facet*321.+t*4.);
        float reflected=.68+.33*facet+.16*shimmer;
        float3 color=palette(.52*refl.x+.28*refl.y+.04*bounce,u);
        float lit=(.018+.085*shimmer*shimmer+.72*band)*reflected;
        float group=glint(sin(5.*lon+t*.71)+.69*cos(6.*v-t*.52),4.);
        shine*=.62+.48*chase;
        shine+=w.x*gold*group*(.13+.81*facet);
        shine+=w.y*gold*copper*(.28+.48*facet);
        shine+=w.z*(.1+blue)*relay*(.31+band);
        float stripe=glint(refl.x-.55*cos(t*3.),24.);
        shine=shine*(1.-.82*w.w)+w.w*(pink*1.9*cut+float3(.91,.97,1.)*stripe*(.38+u.kick));
        lit+=.34*glint(refl.y-.19*bounce,21.);
        c=(shine*reflected+lit*color*(1.-.68*w.w))*grout*(1.-.85*focus*smoothstep(.05,.78,abs(v)));
        float spark=powr(saturate(shimmer),18.)*step(.77,facet)*(voice(u.bands[6])+u.high+.31);
        c+=spark*(glint(tile.x,18.)+glint(tile.y,18.))*(.83+color);
        c+=color*(.045+.24*band)*glint(tile.y-.39,36.);
        wire=grout*(lit+.29*shimmer);
        glow=.3*max(c.x,max(c.y,c.z));
        path=float2(.61*lat+.26,.31*refl.x+.24*refl.y);
    } else {
        float2 q=float2(abs(p.x),p.y);
        float3 color=paint(1.+step(.0,p.x),u);
        float fan=polar_angle(float2(q.x,.13-q.y));
        float rays=dot(w,float4(3.9,2.5,7.5,4.));
        float tilt=fan*(rays-1.52*a.y)+.24*sin(t*.95+5.*fan)+.54*focus;
        tilt+=.19*w.x*sin(q.y*9.+t)+.38*w.z*sin(t*2.+q.y*2.);
        float beam=glint(fract(tilt)-.5,dot(w,float4(8.,4.,7.,35.)))*glint(fan-.56,1.9);
        float fall=glint(r-1.,1.54);
        float3 cone=mix(color,gold,.42*w.y+.31*w.x);
        cone=mix(cone,mix(float3(.80,.87,1.),pink,step(0.,p.x)),w.w);
        // Neutral air between the two rigs. Bank tint belongs only to
        // projected beams. Blend across the lower centre and mirror rim.
        float bankMask=smoothstep(.0,.058,q.x);
        float3 air=float3(.50,.51,.56);
        c=(air*.035+mix(air,cone,bankMask)*beam*(.40+.43*w.z+.8*w.w+1.7*a.y))*fall*smoothstep(.07,.23,fan);
        color=mix(air,color,bankMask);
        c+=w.x*fall*gold*cluster*.16;
        c+=color*glint(r-1.,44.)*(.29+.76*a.y);
        float y=p.y-.172;
        if(y>.002) {
            float depth=.38/y;
            float2 uv=float2(p.x*depth*3.,depth*(1.+.067*m.body)-u.cam_z*.13);
            float2 cell=fract(uv)-.5;
            float tile=dice(floor(uv));
            float edge=glint(cap(cell)-.5,26.);
            float glowBar=glint(y-.47*(u.drop_age-.055),21.)*(a.y+2.2*a.w);
            float mask=glint(sin(uv.x*.91+uv.y*.32-t*.87),6.);
            float fleck=glint(length(cell),6.);
            float3 light=palette(uv.x*.05+uv.y*.03+.07*t,u);
            float shine=mask*fleck*(1.14+2.4*tile+3.2*glowBar);
            shine+=chase*fleck*(.62+tile);
            c+=w.y*gold*copper*glint(cell.x,11.)*.11;
            c+=w.w*float3(.72,.77,.85)*glint(cell.y,56.)*step(.82,tile)*(.25+u.kick);
            c+=(.13*light*edge+.04*color*tile*tile+shine*light+.18*glowBar*edge)*smoothstep(.012,.084,y);
            wire=edge*.33;
        }
        float amp=smoothstep(.18,.66,q.x)*(.027+.078*m.flex+.084*m.flow)*(1.-.71*w.w+.22*w.z);
        for(int j=0;j<4;j++) {
            float s=float(j)/3.;
            float wave=.163+amp*(sin(14.*q.x+t*2.+s)*.68+.3*sin(31.*q.x-t*1.4+s*2.)+.32*sin(8.*q.x+t+s));
            float d=q.y-wave-.025*s;
            c+=mix(color,paint(4.,u),s)*(.79*glint(d,560.)+.10*glint(d,68.))*smoothstep(.22,.42,q.x);
        }
        glow=.25*max(c.x,max(c.y,c.z));
    }
    return {c, r<1.?2.4+1.1*r:7.,glow,wire,path};
}


// =========================================================================
// Indirect light only. The copper horizon, green lacquer, violet velvet,
// indigo mirror and blackened iron never replace the emitter colors.
static inline float3 alloy(constant VjFrame &u) {
    return float3(.044,.28,.138)*u.mood_weights[0] + float3(.53,.29,.11)*u.mood_weights[1]
          +float3(.268,.061,.167)*u.mood_weights[2]+float3(.040,.073,.43)*u.mood_weights[3]
          +float3(.142,.156,.185)*u.mood_weights[4];
}
static inline float3 indirect(constant VjFrame &u) {
    return float3(.038,.14,.078)*u.mood_weights[0]+float3(.04,.27,.39)*u.mood_weights[1]
          +float3(.27,.074,.058)*u.mood_weights[2]+float3(.152,.015,.31)*u.mood_weights[3]
          +float3(.30,.020,.007)*u.mood_weights[4];
}
static inline float orig_fresnel(float3 n, float3 v, float f0, float power) {
    return f0 + (1.0-f0)*powr(saturate(1.-dot(n,v)),power);
}
// -------------------------------------------------------------------------
// Suspension. Local material response is separate from the lamp colors.
// -------------------------------------------------------------------------
// Cut structural sections against a ray in local coordinates. Store the
// nearest plane as well as the distance, for independent face finishes.
struct Panel {
    float nearZ;
    float3 local, halfSize, normal;
    float id;
    int material;
};
static inline void panel_hit(thread Panel &h, float3 origin, float3 ray, float3 inv,
                             float3 center, float3 b, int type, float index) {
    float3 a=(center-origin)*inv, r=abs(inv)*b;
    float3 d=a-r, f=a+r;
    float t=max(d.x,max(d.y,d.z));
    if(t>.001 && t<h.nearZ && t<=min(f.x,min(f.y,f.z))) {
        h.nearZ=t;h.local=origin+ray*t-center;h.halfSize=b;
        h.normal=select(float3(0.),-sign(ray),d==t);
        h.material=type;h.id=index;
    }
}
static inline float3 panel_inverse(float3 rd) {
    return select(float3(-1.),float3(1.),rd>=0.)/max(float3(.000001),abs(rd));
}
// Fractional coverage for a centered ribbon with a finite footprint.
static inline float cut_strip(float d,float r,float px) {
    return (1.-smoothstep(max(0.,r-.56*px),r+.56*px,abs(d)))*min(1.,1.35*r/px);
}
static inline float ringpin(float2 a,float r,float px) {
    float l=length(a);
    return (cut_strip(l,r,px)*(.055+.68*saturate(.5-.6*a.y/r))
          +cut_strip(l-r,.13*r,px)*(.11+.47*saturate(.45+.8*a.y/r)))
          *(1.-.93*cut_strip(l,.46*r,px));
}
__attribute__((noinline)) static Room suspension(float2 p, Motion m, float4 w, constant VjFrame &u) {
    float4 a=m.pose;
    float time=u.time_sec, travel=flight(u)*.5;
    float xray=u.particle_accent, hat=voice(u.bands[6])+.5*voice(u.bands[7]);
    float load=voice(u.bands[0])+.42*m.body;
    float brace=saturate(m.draw+.86*a.x+.3*u.squeeze);
    float throwOut=saturate(a.y+.78*a.w);
    float air=energy_trigger(u);
    float2 q=p-float2(.042*sin(.22*time+.39269908*travel)+.113*a.z,.046+.024*throwOut-.041*brace);
    float side=step(0.,q.x);
    float3 rd=float3(max(.00001,abs(q.x)),-q.y,1.);
    float span=.89-.151*brace+.21*throwOut+.048*load+.042*w.w-.048*w.z;
    float rise=.61+.045*w.x+.11*w.z-.052*w.y+.063*m.flow+.10*throwOut;
    float base=.38+.043*load;
    float bay=2.32;
    float height=max(u.height,1.);
    float viewPixel=max(length(dfdx(p)),length(dfdy(p)));
    float3 ink=alloy(u), warm=indirect(u);
    float3 flank=paint(side,u),pin=paint(2.,u);
    float3 c=(.003*ink+.007*warm)*exp2(-abs(q.y)*16.);
    float deckZ=base/max(q.y,.0001), deckX=rd.x*deckZ;
    bool road=deckX<span-.112 && deckZ<14.;
    float worldZ=deckZ+bay*travel;
    float2 deck=float2(deckX/(span-.112),worldZ/bay);
    float grain=0.,puddle=0., seam=0., wet=0.,wire=0.,glow=0.;
    if(road) {
        float2 plate=deck*float2(3.,4.);
        plate.y+=marker(floor(plate.x))*.5;
        float2 panel=.5-abs(fract(plate)-.5);
        float ff=deckZ*deckZ/(base*height);
        float dist=min(panel.x,panel.y);
        seam=cut_strip(dist,.011,.001+ff*1.77)*(1.-smoothstep(.015,.16,ff));
        grain=sediment(deck*float2(58.,48.));
        puddle=sediment(deck*float2(8.,8.));
        wet=smoothstep(.12,.78,.8*puddle+.2*grain+.18);
        // Trace the real banks again from a virtual eye below the road.
        // Ripple amplitudes are bounded so plate seams stay readable.
        float kink=.006*(grain-.5)+.0013*sin(worldZ*77.+deck.x*26.);
        rd.x=max(.000001,rd.x+kink);rd.y=-rd.y+.5*kink;
    }
    float3 ro=float3(0.,road ? -2.*base : 0.,0.);
    float3 inv=panel_inverse(rd);
    Panel h={15.};
    // Pylon and cap share a saddle. A setback transverse beam crosses
    // behind the towers. Only every second member spans the entire road.
    float id=floor(travel);
    for(int k=0;k<7;k++) {
        float n=id+float(k);
        float z=(n-travel)*bay;
        if(z+.38<=0. || z-.38>h.nearZ)continue;
        float3 post=float3(span,(rise-.69)*.5,z);
        panel_hit(h,ro,rd,inv,post,float3(.145,(rise+.69)*.5,.231),1,n);
        panel_hit(h,ro,rd,inv,float3(span,rise-.054,z),float3(.241,.105,.30),2,n);
        panel_hit(h,ro,rd,inv,float3(span,rise+.102,z),float3(.108,.087,.132),3,n);
        float lip=.44*marker(n);
        panel_hit(h,ro,rd,inv,float3(.5*span+lip*.5,rise-.117,z+.114),
            float3(.5*span+.13-.5*lip,.070,.099),4,n);
        panel_hit(h,ro,rd,inv,float3(span,-base+.031,z),float3(.205,.081,.271),2,n);
    }
    float z=(span-.102)/rd.x;
    float y=ro.y+z*rd.y;
    float v=travel+z/bay;
    float u0=fract(v)-.5;
    float cable=rise+.143-(.41+.21*brace-.07*throwOut+.043*load)*(1.-4.*u0*u0);
    float size=z/height;
    float footprint=size*(1.+abs(u0)*1.9*z/span);
    float fade=1.-smoothstep(4.,13.7,z);
    if(z<h.nearZ && fade>0. && y>-.51 && y<rise+.20) {
        float d=y-cable;
        float phase=fract(9.*v)-.5;
        float line=cut_strip(d,.021,footprint);
        float trim=cut_strip(d+.035,.006,footprint);
        float rail=cut_strip(y+base-.062,.058,size);
        float bracket=cut_strip(phase,.026,.001+3.9*size*z/span)*step(d,0.)*step(-base,y);
        float watch=glint(z-.32-10.*u.drop_age,.85)*throwOut;
        float stripe=cut_strip(y+base-.085,.011,size);
        float slot=1.-smoothstep(.31,.37,abs(phase));
        float3 ropeColor=paint(side+2.*marker(floor(v)),u);
        float3 rays=flank*(.090+.49*slot+.89*watch+.95*xray);
        float clampSeat=cut_strip(d+.018,.036,footprint)*cut_strip(phase,.10,.001+3.*size*z/span);
        clampSeat*=.21+.72*cut_strip(abs(phase)-.069,.022,.001+3.*size*z/span);
        float3 linework=ropeColor*(line*(.22+.23*hat+.44*watch)+trim*1.86);
        linework+=rays*(stripe*slot+bracket*.102)+(.13+pin)*clampSeat*.56;
        linework+=.68*glint(d+.012,262.)*line+.009*rail;
        linework+=flank*xray*(.18*rail+.17*bracket+.64*glint(d,21.));
        c+=linework*fade;
        wire=(stripe+line+bracket)*fade;
    }
    float path=min(h.nearZ,z);
    float protection=.05+.95*saturate(wire*1.2);
    if(h.material) {
        float3 f=h.local, b=h.halfSize, n=abs(h.normal);
        bool tall=h.material==1;
        float2 coord=n.z>.5 ? f.xy : n.x>.5 ? f.zy : f.xz;
        float2 halfB=n.z>.5 ? b.xy : n.x>.5 ? b.zy : b.xz;
        if(!tall) {coord=coord.yx;halfB=halfB.yx;}
        float px=h.nearZ/height;
        float2 edge=halfB-abs(coord);
        float outside=min(edge.x,edge.y);
        // Only far, directly visible faces need the extra foreshortening.
        // A pixel crosses more steel on the receding side or underside.
        // Convert that width to face coordinates. Preserve front rivets,
        // the wet roadway and its reflected light at their original scale.
        float2 period=float2(1.);
        if(n.x>.5)period=float2(1.,abs(rd.y)+rd.x)/max(rd.x,.044);
        if(n.y>.5)period=float2(rd.x+abs(rd.y),1.)/max(abs(rd.y),.044);
        if(!tall)period=period.yx;
        float reach=max(abs(q.x)/span,max(-q.y/(rise+.07),q.y/.43));
        float farFace=road ? 0. : (1.-smoothstep(.31,.43,reach))*smoothstep(1.6,2.65,h.nearZ);
        float2 measure=max(float2(px),h.nearZ*viewPixel*period);
        float2 footprint=mix(float2(px),min(measure,float2(.11)),farFace);
        // Soften highlights and dark grooves narrower than two pixels.
        float across=footprint.x*(1.+.65*farFace*smoothstep(.0018,.005,footprint.x));
        float rim=edge.x<edge.y ? across : footprint.y;
        float inside=coord.x+halfB.x;
        float slot=inside-.041;
        float lane=coord.y;
        float u1=abs(fract(lane/.288)-.5)*.288;
        float joint=cut_strip(u1,.005,footprint.y);
        float gasket=cut_strip(edge.x-.019,.003,across);
        float led=cut_strip(slot,.011,across)*smoothstep(.017,.031,u1)*smoothstep(.012,.036,edge.y);
        float router=cut_strip(edge.x-.032,.0028,across);
        float boss=ringpin(float2(edge.x-.053,u1-.034),.012,px);
        float trim=cut_strip(outside,.006,rim);
        float flange=cut_strip(edge.x-.077,.006,across);
        float slot2=cut_strip(coord.x-.031,.023,across)*step(.086,halfB.x);
        float shin=sin(1.57079633*h.id+time*(.68+.38*air)+.48*side);
        float pull=glint(lane-.38*shin,10.);
        float streak=glint(coord.x-.056+.049*shin,31.);
        float punch=glint(h.nearZ-1.-12.*u.drop_age,.68)*throwOut;
        float spec=(.12+.88*streak)*(.17+.83*pull);
        float3 gel=paint(side+2.*marker(h.id)+(tall?0.:2.),u);
        float3 edgeGel=paint(4.+side,u);
        float brushed=mix(.67,1.,sediment(float2(coord.x*238.,lane*11.)));
        float ambient=.005+.065*spec+.008*brushed;
        float3 steel=(ambient+ink*(.010+.14*spec))*(.63+.67*n.z);
        steel+=gel*((.17+.21*pull)*glint(slot,51.)+.024*flange+.41*streak*pull);
        steel+=brushed*((.034+.55*pull)*trim*(.14+.86*step(0.,coord.x))+.07*spec*flange+.03*router);
        steel*=1.-.77*max(slot2,max(joint,gasket));
        steel*=1.-.64*throwOut*(1.-.86*streak);
        steel+=led*gel*(.91+.71*hat+1.23*punch+.77*xray);
        steel+=edgeGel*(.13+.36*hat+1.9*punch)*router*(1.-slot2);
        steel+=boss*(.26+.44*pin);
        if(h.material==3)steel+=pin*(.41+.9*hat)*cut_strip(coord.x,.021,px);
        steel+=(edgeGel+.14)*(.15+.71*spec)*glint(lane+.42*shin,8.)*(.32*xray+.53*punch);
        steel+=flank*xray*(.005+.062*streak+.12*pull);
        // The cable enters a grooved saddle on a dark machined seat.
        if(h.material==3) {
            float knurl=cut_strip(fract(15.*lane)-.5,.08,px*15.);
            steel+=pin*.18*knurl+(.17+gel)*glint(coord.x-.033,81.);
        }
        float coatFlash=u.coat*(1.-smoothstep(.0,.19,u.coat_age));
        steel+=film_dye(h.id*.21+u.coat_age,u)*coatFlash*(.11*pull+.08*streak)*(1.-led);
        float fog=1.-smoothstep(3.4,13.5,h.nearZ);
        // A ray just inside a silhouette still sees about half the
        // projected face. Avoid cutting a black joint at every contact.
        float lip=mix(smoothstep(.0,.85*px,outside),saturate(.44+outside/max(.001,rim)),farFace);
        c=mix(c,steel*fog,lip);
        protection=.32+.68*saturate(1.22*led+.91*router+.8*boss+.37*trim);
        wire+=fog*(.49*led+.12*trim+.13*router);glow=fog*(.27*led+.23*streak);
    }
    if(road) {
        float gap=.025+.32*throwOut;
        float facing=smoothstep(gap-.002,gap+.009,deck.x);
        float stripe=cut_strip(deck.x-gap-.018,.006,.001+deckZ/height);
        float rib=cut_strip(deck.x-.92,.003,.001+deckZ/height);
        float3 plates=(.002+ink*.007)*(.5+.7*grain);
        float reflectance=(.22+.55*wet)*(.65+.35*grain);
        float3 reflected=c*reflectance;
        float skip=smoothstep(.08,.28,abs(fract(deck.y*4.)-.5));
        float key=cut_strip(fract(3.*deck.x)-.11,.039,.002+deckZ/height*3.);
        float stop=cut_strip(abs(fract(deck.y*4.)-.5)-.444,.009,.002+deckZ*deckZ*6./height);
        plates+=(.22+.23*pin)*key*stop*wet;
        plates+=pin*stripe*(.08+.42*skip+.48*throwOut)+flank*rib*.36;
        float runner=glint(deck.x-.78,14.)*glint(fract(deck.y-.56*time)-.5,12.);
        plates+=flank*(.18+.69*xray)*runner;
        c=(plates+reflected)*(1.-.94*seam)*facing*(1.-smoothstep(5.,14.,deckZ));
        glow*=.4*facing;wire*=.6*facing;path=deckZ;protection=.03;
    }
    return {max(c,0.),clamp(path,1.,14.),glow,wire,float2(.24*path+q.y,q.x+.4*q.y),protection};
}

// Ferrotide. Height-field marching and a reflected bank of softboxes.
// -------------------------------------------------------------------------
// Ferrotide sky. Direction-space star catalog with a one-pixel filter.
// The same spot is evaluated continuously as the camera drifts. A Gaussian
// cap prevents points appearing or disappearing between adjacent samples.
static inline float3 lightspeed_star(float2 ray,float frequency,float px,float seed) {
    float2 cell=ray*frequency+float2(seed,.41*seed);
    float2 id=floor(cell);
    float3 pin=hash31(id.x+id.y*153.+seed*231.);
    float mag=pin.z*pin.z;
    mag*=mag;
    float2 delta=(fract(cell)-.23-.54*pin.xy)/frequency;
    float size=.00039+.00117*mag;
    float variance=size*size+.55*px*px;
    float r2=dot(delta,delta)/variance;
    float core=exp2(-1.28*r2)+.058*mag*exp2(-.26*r2);
    float flux=(.048+1.39*mag)*(.23+.77*size*size/variance);
    float3 tint=mix(float3(.56,.70,1.),float3(1.,.86,.65),pin.y);
    return tint*core*flux*smoothstep(.17,.37,pin.z);
}
// An open curl sheared by small turbulent eddies. Sample once in the sky,
// after the ray has missed every liquid crest. The mirror gets only the
// soft colour of the cloud, never the stars or high-frequency dust.
__attribute__((noinline)) static float3 tidal_cloud(float2 q,float px,constant VjFrame &u) {
    float2 local=q-float2(-.212,.172);
    local.y*=1.41;
    float radius=length(local);
    float2 eddy=rot2(-3.02*exp2(-radius*7.3))*local;
    float2 st=float2(eddy.x,eddy.y-.16*eddy.x-.057*sin(eddy.x*10.));
    float2 p=st*float2(5.4,13.)+float2(9.8,3.6);
    float2 warp=float2(sediment(p),sediment(p.yx+2.35))-.5;
    p+=warp*1.37;
    float2x2 fb=float2x2(1.53,1.34,-1.34,1.53);
    float a=sediment(p);
    p=fb*p+9.1;
    float b=sediment(p);
    p=fb*p-1.6;
    float c=sediment(p);
    p=fb*p+13.4;
    float d=sediment(p);
    float e=mix(.5,sediment(fb*p),1.-smoothstep(.0021,.005,px));
    float grain=.40*a+.28*b+.18*c+.095*d+.045*e;
    float lane=st.y+.118*warp.x+.055*(b-.5)+.021*(c-.5)+.011*(d-.5);
    float angle=st.x;
    float shell=exp2(-121.*lane*lane);
    float dust=lane-.022-.068*(grain-.5);
    float crest=glint(dust,63.)*(.39+.61*c);
    float inner=glint(lane+.041+.026*warp.y,27.);
    float dark=smoothstep(.001,.024,abs(lane+.005));
    float reach=exp2(-6.*angle*angle)*(1.-smoothstep(.1,.67,abs(local.x)));
    float outer=1.-smoothstep(.069,.265,abs(st.y));
    float opacity=smoothstep(.226,.688,grain+.25*shell-.11);
    float smoke=opacity*opacity*(.36+.64*e)*(.44+.56*d);
    // Thin emission shells over a colder dust layer. The light split
    // changes with the room, independently of the liquid's surface gels.
    float j=u.mood_weights[0],bch=u.mood_weights[1],v=u.mood_weights[2];
    float club=u.mood_weights[3],w=u.mood_weights[4];
    float3 veil=j*float3(.014,.24,.074)+bch*float3(.02,.22,.38)+v*float3(.39,.05,.31)
               +club*float3(.086,.07,.46)+w*float3(.16,.043,.019)+.06*paint(1.,u);
    float3 filaments=j*float3(1.24,.52,.054)+bch*float3(1.43,.49,.26)+v*float3(1.34,.25,.53)
                    +club*float3(1.21,.054,.44)+w*float3(1.34,.041,.007)+.17*paint(0.,u);
    float3 ice=j*float3(.019,.91,.41)+bch*float3(.04,.86,1.18)+v*float3(.68,.13,.66)
              +club*float3(.045,.45,1.5)+w*float3(.35,.35,.48)+.087*paint(2.,u);
    float3 nebula=veil*(.49*shell+.39*inner)*(.13+.87*dark);
    nebula+=ice*(.64*inner+.36*glint(lane+.057,64.))*dark*(.32+.68*a);
    nebula+=filaments*crest*(.53+.89*b);
    nebula+=float3(.49,.41,.53)*glint(dust-.007,169.)*smoothstep(.37,.66,grain);
    // Layered curtains of ionized dust surround a darker filament.
    // Sample the fine grain in sky coordinates so the plasma has internal
    // structure even where the spiral stretches the coarse noise.
    float2 spot=local*float2(72.,114.)+7.1*warp+.63*float2(c,d);
    float flake=sediment(spot);
    float grainAA=1.-smoothstep(.002,.004,px);
    float frost=mix(.5,sediment(spot*2.04),grainAA);
    float soot=smoothstep(.28,.67,.59*flake+.41*frost);
    float web=glint(dust+.004+.026*(flake-.5)+.012*(frost-.5),142.);
    float3 mist=.61*indirect(u)+.20*alloy(u);
    nebula+=mist*inner*(.28+.72*soot)+(.58+mist)*web*(.21+.77*soot);
    nebula+=.31*(ice+.24)*glint(lane+.032+.02*flake,129.)*soot;
    return nebula*reach*outer*smoke*(.79+1.27*soot)*(.97+.26*bch-.16*v-.25*w);
}
// Separate optics for light at infinity. Recover the stick's travel
// before the controller spring, while preserving the physical end stops.
static inline float sky_zoom(constant VjFrame &u) {
    float zoom=clamp(u.zoom,.65,1.8);
    float g=u.gravity;
    float h=(1.-g)*(1.-g)*(.30*(u.bloom_gain-1.)+.12*u.pump)-g*(.50-.15*g)+.29*u.rebound;
    if (abs(zoom-1.-h)<.0001) return 1.;
    if (zoom<=.65 || zoom>=1.8 || abs(h)<.0001) return zoom;
    float z=clamp(zoom/(1.+h),.65,1.8);
    for(int i=0;i<5;i++) {
        float k=z>=1.?1.25:1./.35;
        float stick=(z-1.)*k;
        float f=1.+(1.-stick*stick)*h;
        z=clamp(z-(z*f-zoom)/max(.13,f-2.*h*z*k*stick),.65,1.8);
    }
    return z;
}
__attribute__((noinline)) static float3 fixed_sky(float2 level,constant VjFrame &u) {
    float t=u.clock_sec,z=sky_zoom(u);
    float2 steer=float2(u.cam_x,u.cam_y);
    if (u.auto_vj!=0u) {
        float response=.75*u.mood_weights[0]+.60*u.mood_weights[1]+.45*u.mood_weights[2]
                      +1.20*u.mood_weights[3]+1.10*u.mood_weights[4];
        steer-=response*float2(.22*u.mid*sin(.53*t),.18*u.bass*cos(.41*t));
    }
    float2 p=level/z+steer*float2(.119,.096);
    float2 dir=float2(p.x,-p.y-.12+.019*sin(.32*t))/1.08;
    float2 ray=dir+float2(.036*sin(.078*t),.013*sin(.052*t));
    float px=.96/(max(1.,u.height)*z);
    float3 stars=lightspeed_star(ray,18.,px,3.1)+.41*lightspeed_star(ray,31.,px,9.6);
    return .00007+(.002+.045*indirect(u))*glint(dir.y,39.)
        +(tidal_cloud(ray,px,u)+stars)*smoothstep(-.021,.026,dir.y);
}
struct Tide {
    float origin, clock, weight, bend, sharp, energy, crest, age, side, spire, ripple, drift;
};
// The field blends into an analytic plane after six units. This also
// bounds the work on grazing rays. The two combs repeat exactly at 64.
static inline float height_at(float x,float d,Tide f) {
    float z=f.origin+d;
    float side=x-f.side*.16*sin(z*.19634954);
    float flank=smoothstep(.23,1.56,abs(side));
    float a=sin(3.56*side+.39269908*z+f.bend+.24*f.clock);
    float b=sin(2.84706834*z+1.35*side-.31*f.clock);
    float q=a*b;q*=q;
    float crown=q*mix(1.,q,f.sharp);
    float field=.74+.25*sin(side*1.8-z*.58904862)+.35*sin(side*2.2+z*.39269908+.3*f.clock);
    crown*=clamp(field,.39,1.35);
    float swell=.5+.5*sin(side*2.18+z*.9817477+f.bend);
    float h=(.052+f.weight*swell*swell+(.25+.68*flank)*crown)*f.energy;
    h+=f.ripple*glint(fract(.25*z-f.drift)-.5,8.);
    h+=glint(d-2.4-11.*f.age,1.43)*f.crest*(.33+.19*cos(side*4.));
    float spike=exp2(-3.3*side*side-3.15*(d-2.46)*(d-2.46))*f.spire;
    h=-smin(-h,-spike,.12);
    return h*smoothstep(.35,1.21,d)*(1.-smoothstep(3.1,6.,d));
}
__attribute__((noinline)) static Room ferrotide(float2 p, Motion m, float4 w, constant VjFrame &u) {
    float4 a=m.pose;
    float t=u.time_sec,travel=flight(u),rt=energy_trigger(u);
    float tension=saturate(m.draw+.8*a.x+.35*u.squeeze);
    float shock=saturate(a.y+.72*a.w),hat=voice(u.bands[6]);
    Tide f={travel,t,.16+.17*voice(u.bands[0])+.13*m.body,.42*m.flex+.23*sin(.37*t),
        saturate(.34+.53*tension+.19*rt+.17*w.w-.23*w.y),
        .96-.28*u.gravity+.18*rt+.13*u.rebound+.12*u.pump,shock,u.drop_age,a.z,
        1.13*a.x,.24*u.surface,1.66*u.surface_age};
    float camera=.78+.047*sin(t*.35);
    float2 dir=float2(p.x,-p.y-.12+.019*sin(.32*t))/1.08;
    float3 rd=normalize(float3(dir,1.));
    float3 left=paint(0.,u),right=paint(1.,u),key=paint(2.,u);
    float3 skyColor=indirect(u);
    float3 sky=(.002+.045*skyColor)*glint(rd.y,39.)+.00007;
    // The sky is at infinity. No translational passage or frame seed.
    float2 ray=dir+float2(.036*sin(.078*t),.013*sin(.052*t));
    float3 c=sky;
    float glow=.0,wire=.0;
    float depthEst=14., skyWeight=1.;
    float d=.41,prev=d,prior=camera;
    bool hit=false;
    if(dir.y<.69) {
        // Advance by the signed gap, with finer steps on steep flank rays.
        // Crossings use two bracket refinements before sampling the normal.
        float slope=.184/(1.+abs(dir.x)*.75+.25*rt);
        // Crossing rays leave the search immediately. Refine together
        // after the last active lane has found a bracket or left the field.
        float gap=0.;
        for(int i=0;i<164 && d<=6.;++i) {
            gap=camera+dir.y*d-height_at(dir.x*d,d,f);
            if(gap<.00065) {
                hit=true;
                break;
            }
            prior=gap;prev=d;
            d+=clamp(gap*slope,.013,.164);
            if(d>3.1 && dir.y>.0 && camera+dir.y*d>2.6*(1.-smoothstep(3.1,6.,d)))break;
        }
        if(hit) {
            float end=d;
            for(int j=0;j<2;++j) {
                d=mix(prev,end,clamp(prior/max(.000001,prior-gap),.0,1.));
                float err=camera+dir.y*d-height_at(dir.x*d,d,f);
                if(err>0.) {prev=d;prior=err;} else {end=d;gap=err;}
            }
        }
        if(!hit && dir.y<-.0001) {d=camera/-dir.y;hit=d<26.;}
        if(hit) {
            depthEst=d;
            float x=dir.x*d,e=.008+.002*d;
            float h=height_at(x,d,f);
            float3 N=normalize(float3(height_at(x-e,d,f)-height_at(x+e,d,f),
                         2.*e,height_at(x,d-e,f)-height_at(x,d+e,f)));
            float3 R=reflect(rd,N);
            float F=orig_fresnel(N,-rd,.19,3.);
            float pitch=R.y+(.19+.24*w.x-.27*w.z)*R.x+.13*sin(.52*t+R.z*3.+m.flow);
            // Crossfade the two softboxes over a finite angle. The old sign
            // change cut a diagonal line through the X specular lobe.
            float3 soft=mix(paint(3.,u),paint(4.,u),smoothstep(-.31,.31,R.z));
            // Sub-pixel silhouette rays lack a stable specular footprint.
            // Fade grazing reflections before the liquid yields to sky.
            float grazing=max(0.,-dot(rd,N));
            float foot=min(.60,8.7*sqrt(d/max(u.height,1.)));
            float rim=smoothstep(.21*foot,foot+.065,grazing);
            skyWeight=(1.-smoothstep(.0,.54*foot,grazing))*smoothstep(.0,.026,dir.y);
            float slope=smoothstep(.09,.59,length(N.xz));
            float strip=(1.-smoothstep(.014,.042,abs(pitch+.16)))*(.12+.88*slope);
            float band=glint(pitch-.39,36.-9.*w.y);
            float3 paintwork=mix(left,right,smoothstep(-.04,.04,R.x));
            float3 pool=soft*(.006+.011*N.y+.52*strip)+paintwork*(.34*glint(abs(R.x)-.65,28.)+1.5*band);
            pool+=key*(glint(pitch-.52,49.)*.95+.72*glint(pitch+.104,61.));
            pool+=float3(.78,.88,1.)*(.43*glint(pitch+.31,28.)+1.5*glint(R.z-.25,33.)*saturate(R.y));
            float line=glint(h-.41-.18*sin(.87*t),91.)*slope;
            float catchlight=glint(pitch-.29*sin(t*2.+x),15.)+glint(h-.29-.24*cos(2.1*t),32.)*slope;
            pool=pool*(.28+.57*F+.25*h)+line*(.34+.63*hat)*key;
            pool+=u.particle_accent*catchlight*catchlight*(.07+soft)*(.31+.49*h);
            if(((u.fx_flags>>16u)&15u)>=3u) {
                // A split rim of narrow complementary banks on the
                // shoulder of the water, preserving the open night sky.
                float arc=R.x+.19*R.z+.12*sin(t*.73+.9*x);
                float3 blue=paint(4.,u),cyan=paint(3.,u);
                float3 rail=blue*glint(arc-.11,36.)+cyan*glint(arc+.16,38.);
                pool+=rail*(.23+.31*F)*(.59+.41*slope);
            }
            float oil=sin(79.*x+9.*cos(3.*x)+31.*d-3.*t);
            // A convex cap sees the dark ceiling except for a grazing
            // reflection. Keep the wave fronts and channel lights legible.
            float cap=smoothstep(.22,.61,h)*smoothstep(.16,.69,grazing);
            float ribbon=max(max(band,strip),max(line,catchlight));
            float obscure=1.-smoothstep(.14,.44,ribbon);
            pool*=1.-cap*obscure*(.66+.19*shock);
            pool+=alloy(u)*(.21+.33*w.y)*(.035*(1.-cap)+.77*glint(pitch+.72,17.));
            pool+=paint(5.,u)*(.39+.15*oil)*glint(R.x+.47,28.)*smoothstep(.61,.93,N.y);
            // A blurred reflection of the long axis of the dust cloud.
            // No stellar point samples inside the reflection.
            float cloud=glint(R.x+.21+.26*R.z,4.)*glint(R.y-.18-.10*R.x,8.);
            pool*=.28+.72*slope;
            pool+=indirect(u)*(.024+.026*F)+(.116*alloy(u)+.125*indirect(u))*cloud*(1.-slope);
            pool*=.009+.991*rim;
            float haze=smoothstep(3.8,7.4,d);
            pool*=.80+.20*sin(pitch*(w.w*48.+12.)+w.x*R.z*12.+w.z*R.x*18.+w.y*3.);
            // Smooth the distant flattening into an uninterrupted horizon reflection.
            float fog=glint(ray.x+.212,4.)*glint(rd.y+.061,19.);
            float3 mirror=sky+(.034*skyColor+.014*float3(.16,.31,.64))*fog*(1.-smoothstep(9.,26.,d));
            c=mix(pool,mirror,haze);
            wire=(line*.26+.38*strip)*rim*(1.-haze);
            glow=(.23*F+.24*band+.18*h)*rim*(1.-haze);
        }
    }
    if (!hit) c=0.;
    return {max(c,0.),clamp(depthEst,1.,15.),glow,wire,
            float2(2.2*(p.y+.05)+.14*abs(p.x),p.x*1.25+.18*sin(depthEst)),hit?0.:.89,skyWeight};
}
// -------------------------------------------------------------------------
// Pendulum. Brushed metal drums with glass inserts.
// -------------------------------------------------------------------------
// Oriented lathe work, in units of one weight radius. View rays cross
// a finite drum and its bored front cavity, never a projected decal.
struct Machined {
    float3 rgb;
    float cover, glass, varnish, boundary;
};
static inline float3 soft_banks(float3 r,float3 gel,float grain) {
    float key=r.x+.29*r.y+.51;
    float box=smoothstep(.0,.062,.205-abs(key));
    float bounce=smoothstep(.0,.058,.175-abs(r.y+.73-.26*r.z));
    float neon=glint(r.x-.61+.13*r.z,12.);
    float bar=glint(r.x+.11*r.y-.18,61.);
    float razor=glint(abs(key)-.18,51.);
    float sky=.11+.089*r.y+.049*r.x;
    return (float3(.85,.93,1.)*(sky+.51*box+.39*razor+bar*.75)
         +float3(.98,.73,.42)*bounce*.43+gel*(.39*neon+.14*glint(r.y-.26,19.)))*grain;
}
__attribute__((noinline)) static Machined drum_sample(float3 from,float3 ray,float3 hAxis,float3 vAxis,float3 axis,
        float footprint,float3 gel,float3 gold,float3 inset,float xLight,float yStrike,float beat) {
    Machined out={float3(0.),0.,0.,0.,0.};
    float3 o=float3(dot(from,hAxis),dot(from,vAxis),dot(from,axis));
    float3 d=float3(dot(ray,hAxis),dot(ray,vAxis),dot(ray,axis));
    // Solve the cylinder in the meridian plane. The front, side and
    // annular bevel share the same intersection and solid silhouette.
    float k=max(dot(d.xy,d.xy),.000001);
    float b=dot(o.xy,d.xy);
    float2 line=o.xy-d.xy*(b/k);
    float gap=1.-dot(line,line);
    float width=clamp(footprint,.001,.044);
    if(gap<0.) {
        out.boundary=float(gap>-3.*width);
        return out;
    }
    float along=-b/k, span=sqrt(gap/k);
    float cz=1./copysign(max(.00001,abs(d.z)),d.z);
    float z0=-o.z*cz;
    float begin=max(along-span,z0-.36*abs(cz));
    float end=min(along+span,z0+.36*abs(cz));
    if(end<=max(.0,begin)) {
        out.boundary=float((begin-end)*abs(d.z)<width*2.);
        return out;
    }
    // Boundary spans are tested in the part's local coordinates. Recheck
    // nearby rejected shoulders too, so silhouettes cover both sides.
    out.boundary=float(gap<3.*width || (end-begin)*abs(d.z)<width*2.);
    float3 hit=o+d*begin;
    float rim=length(hit.xy);
    // Trim the outer shoulder to a 45 degree bevel. Two tangent-plane
    // intersections keep round profiles smooth at grazing angles.
    if(rim+abs(hit.z)>1.286) {
        for(int l=0;l<2;l++) {
            float3 m=float3(hit.xy/max(rim,.001),sign(hit.z));
            float t=(rim+abs(hit.z)-1.286)/max(.0001,-dot(m,d));
            begin+=max(.0,t);
            hit=o+begin*d;
            rim=length(hit.xy);
        }
        if(begin>=end || rim+abs(hit.z)>1.288) {
            out.boundary=1.;
            return out;
        }
        if (abs(dot(hit.xy,d.xy)/max(rim,.00001)+sign(hit.z)*d.z)<.30 ||
            end-begin<width*3.) out.boundary=1.;
    }
    float aa=clamp(footprint,.0018,.066);
    out.cover=1.;
    if (abs(rim-.515)*abs(d.z)<1.21*width || abs(rim-.926)<1.32*width ||
        abs(abs(hit.z)-.286)<1.21*width) out.boundary=1.;
    float tangentAA=aa/max(.12,abs(dot(normalize(-ray),axis)));
    float fine=1.-smoothstep(.004,.014,tangentAA);
    float3 radial=float3(hit.xy/max(.0001,rim),0.);
    float az=polar_angle(hit.xy);
    float faceZ=abs(hit.z);
    float3 cap=sign(hit.z)*axis;
    float3 normal=hAxis*radial.x+vAxis*radial.y;
    float3 silver=float3(.64,.72,.83);
    float3 amber=float3(.74,.407,.157);
    float3 alloy=amber+.23*gold;
    float3 pigment=silver;
    float3 color=.0;
    float3 V=normalize(-ray);
    float ao=1., brush=1., rough=.0;
    float3 specColor=gel;
    float3 inlay=.0;
    float side=smoothstep(.918,.993,rim);
    float bevel=1.-smoothstep(.003,.02,abs(rim+faceZ-1.286));
    if(faceZ<.3598 && rim>.999) {
        // A thick, blackened paper-joint seal between two lathed collars.
        float f=faceZ;
        float belt=1.-smoothstep(.096,.111+aa,f);
        float seam=glint(f-.137,75.)+glint(f-.221,96.);
        float ribs=fract(az*15.27887454);
        float flutes=smoothstep(.21,.29+aa,ribs)*(1.-smoothstep(.57,.65+aa,ribs));
        float back=smoothstep(.19,.242,f);
        flutes=mix(.41,flutes,1.-smoothstep(.012,.034,aa/(.12+abs(dot(normal,V)))));
        float turned=sin(236.*hit.z+3.*sin(az*2.));
        float ribsAA=aa/max(.15,abs(dot(normal,V)));
        float grooveDetail=1.-smoothstep(.004,.012,ribsAA);
        brush=.78+(.095*turned+.19*sediment(float2(az*4.,f*129.)))*grooveDetail;
        pigment=mix(mix(alloy,silver,back),silver*.23,belt);
        ao=(1.-.88*seam)*(1.-.72*belt*flutes);
        normal=normalize(normal+cap*(glint(f-.156,58.)*.50-.46*glint(f-.237,62.)));
        inlay+=gel*.41*belt*flutes*glint(f-.034,24.);
    } else if(bevel>.0 || rim>.928) {
        normal=normalize(mix(cap,normal,smoothstep(.919,1.012,rim)*.71+.21));
        pigment=mix(silver,alloy,.32);
        brush=1.01+.037*sin(az*24.)*fine;
    } else {
        // Counterbore and rear glass seat. Trace through the front aperture
        // until this ray strikes either the barrel wall or the back plate.
        if(rim<.515) {
            float exitWall=along+sqrt(max(.0,(.515*.515-dot(line,line))/k));
            float rear=begin+.185*abs(cz);
            if (abs(exitWall-rear)*abs(d.z)<2.1*width) out.boundary=1.;
            if(exitWall<rear) {
                float3 wall=o+d*exitWall;
                float depth=.36-abs(wall.z);
                normal=normalize(-wall.x*hAxis-wall.y*vAxis);
                ao=.13+.48*glint(depth-.047,70.)+.30*glint(depth-.132,74.);
                pigment=mix(silver,alloy,.69);
                inlay+=gel*.08*glint(depth-.15,60.);
            } else {
                float2 glass=(o+d*rear).xy/.515;
                float r=length(glass);
                float lens=sqrt(saturate(1.-r*r));
                float3 ng=normalize(cap*(.87+.13*lens)+.43*(hAxis*glass.x+vAxis*glass.y));
                float3 refl=reflect(-V,ng);
                float edge=smoothstep(.59,.91,r);
                float iris=glint(r-.47,24.);
                float shutter=glint(fract(polar_angle(glass)*1.91-.38*r)-.5,12.);
                float pupil=length(glass+.091*float2(dot(V,hAxis),dot(V,vAxis)));
                float port=exp2(-pupil*pupil*63.)*(.41+.59*lens);
                float irisShadow=1.-smoothstep(.83,.995,r);
                float3 crystal=(.003+inset*.078)*(1.+1.46*lens);
                crystal+=gel*(port*(.24+.34*beat+.37*xLight)+.21*iris+.102*shutter*r);
                crystal+=inset*(.19*glint(pupil-.237,74.)+.51*glint(length(glass+float2(.17,.13)),31.));
                crystal+=soft_banks(refl,gel,.34)*(.32+.34*edge+.44*xLight);
                crystal+=float3(.68,.9,1.)*(1.36*glint(refl.x+.32*refl.y+.21,59.)*smoothstep(-.2,.44,refl.y)+.54*glint(refl.y+.55,36.));
                out.rgb=(crystal+.35*yStrike*inset*iris)*irisShadow;
                out.glass=.43+.32*port;
                out.varnish=.58;
                return out;
            }
        } else {
            float sector=fract(az*1.27323954+.5)-.5;
            float screw=length(float2(sector*.66,rim-.804));
            float counter=smoothstep(.068,.080+aa,screw);
            float recess=1.-smoothstep(.043,.058+aa,screw);
            float chamfer=glint(screw-.070,119.);
            float lips=glint(rim-.542,54.)+glint(rim-.681,53.)+glint(rim-.90,60.);
            float shoulder=glint(rim-.619,19.);
            float shadow=glint(rim-.653,80.)+glint(rim-.871,110.);
            float groove=glint(rim-.695,112.)+.42*glint(rim-.576,182.);
            float etched=glint(fract(az*15.27887)-.5,9.)*glint(rim-.735,68.);
            float lock=1.-smoothstep(.007,.013+aa,abs(sector*.42+rim*.28-.225));
            float bore=glint(screw-.042,119.);
            float base=mix(.5,sediment(float2(az*7.,rim*78.)),1.-smoothstep(.006,.018,tangentAA));
            brush=.74+.12*base+fine*(.27*base+.069*sin(142.*rim+1.09*sin(8.*az)));
            // Recessed fasteners and a milled split between the titanium
            // faceplate and copper sealing collar, with opposing slopes.
            float3 rs=normalize(normal*(rim-.804)+(-hAxis*radial.y+vAxis*radial.x)*sector*.66+cap*.001);
            float slope=.43*glint(rim-.883,63.)-.46*glint(rim-.55,51.)-.36*glint(rim-.679,64.);
            normal=normalize(cap+normal*(slope+.17*rim-.06+.018*(base-.5))+rs*(.53*bore-.65*chamfer));
            ao=(1.-.94*shadow)*(1.-.87*groove)*(.083+.917*counter+.62*recess*(1.-.94*lock));
            pigment=mix(silver,alloy,(1.-smoothstep(.63,.672,rim)));
            pigment=mix(pigment,.54*silver,recess);
            float notches=smoothstep(.199,.219,abs(sector))*(1.-smoothstep(.021,.034+aa,abs(rim-.798)));
            inlay+=gel*notches*(.35+.26*beat+.38*xLight);
            inlay+=gold*glint(rim-.642,78.)*.33;
            inlay+=inset*notches*(.27+.51*xLight+.38*beat);
            inlay+=.17*(.42+gold)*etched*fine;
            rough=shoulder*.3+.4*lips;
        }
    }
    float3 direction=reflect(-V,normal);
    float grazing=1.-abs(dot(V,normal));
    float view=dot(normal,normalize(float3(-.46,-.83,-.35)));
    float3 bank=soft_banks(direction,specColor,brush);
    float anisotropy=powr(abs(dot(radial.xy,float2(dot(hAxis,normalize(V+float3(.48,-.85,-.27))),dot(vAxis,normalize(V+float3(.48,-.85,-.27)))))),5.);
    color=(bank+(.065+.14*saturate(view)+.18*rough+.15*anisotropy)*brush)*pigment;
    color+=gel*glint(direction.x-.39,16.)*(.095+.57*xLight);
    color+=inset*yStrike*(.6*glint(direction.x+.61,12.)+.37*rough+.23*bevel);
    color*=.81+.22*grazing;
    out.rgb=color*ao+inlay;
    out.varnish=.65-.20*rough;
    return out;
}
// A wall bay, viewed through an open service hatch. Coordinates for each
// layer are evaluated at its own standoff from the facing plate.
// Resolve only the silhouette, shoulder and bore. Four rotated samples
// across the pixel footprint include the background in proportion to
// coverage. The floor and the direct view use the same solid.
__attribute__((noinline)) static Machined counterweight(float3 o,float3 d,float3 h,float3 v,float3 axis,
        float aa,float3 gel,float3 gold,float3 inset,float x,float y,float beat,float pixel) {
    Machined part=drum_sample(o,d,h,v,axis,aa,gel,gold,inset,x,y,beat);
    if(part.boundary<.5)return part;
    float3 sum=part.rgb;
    float2 finish=float2(part.glass,part.varnish);
    float area=part.cover;
    float2 grid=float2(.16,.43)*pixel;
    for (int i=0;i<4;i++) {
        Machined p=drum_sample(o,d+float3(grid,0.),h,v,axis,aa,gel,gold,inset,x,y,beat);
        sum+=p.rgb;
        finish+=float2(p.glass,p.varnish);
        area+=p.cover;
        grid=float2(grid.y,-grid.x);
    }
    float k=1./max(area,1.);
    return {sum*k,.20*area,finish.x*k,finish.y*k,0.};
}
// A diamond prism seen from the inside. Each quadrant has a continuous
// mirror plane. A second pair of depth planes contains independent rows
// of optical fins. Clip each blade to its actual axial endpoints. The cut
// face and the long polish move at different speeds as the eye passes.
struct CutLight {
    float3 light;
    float polished, depth, wire, emitter;
};
__attribute__((noinline)) static CutLight prism(float2 p, float travel, float flow, float swing,
                             float accent,float hat,float kick,float strike,constant VjFrame &u) {
    float2 q=abs(p);
    float norm=max(.001,q.x+q.y);
    float v=q.x/norm;
    float corner=min(v,1.-v);
    float sx=p.x>=0.?1.:0.,sy=p.y>=0.?1.:0.;
    float sector=sx+2.*sy;
    float px=1./(max(u.height,1.)*clamp(u.zoom,.65,1.8));
    float dz=1.34*px/(norm*norm);
    float dt=px/norm;
    float z=.89/norm;
    float s=travel+z;
    float section=floor(s);
    float lampID=8.*fract(section*.125);
    float3 pink=paint(0.,u),blue=paint(1.,u),gold=paint(2.,u);
    float3 pearl=paint(3.,u), mint=paint(4.,u), lilac=paint(5.,u);
    if (((u.fx_flags>>16u)&15u)>=2u) {
        pink+=.47*pink.gbr;
        gold*=float3(1.15,1.015,.61);
    }
    float3 ice=float3(.006,.097,1.)*(.81+.52*u.mood_weights[3])
              +.054*blue+.053*indirect(u)+.13*alloy(u);
    float3 glass=ice*float3(.33,.44,.48);
    float3 bevel=float3(.33,.51,1.);
    float3 stone=float3(.003,.004,.014);
    float distant=1.-smoothstep(4.6,8.7,z);
    // Polished, bevel-cut faces. Physical seams at each split interrupt
    // the reflected image instead of a repeating texture filling the lane.
    float t=v+.0018*sin(swing+sector)*sin(v*6.283185);
    float panel=fract(s+sector*.25);
    float ridge=min(panel,1.-panel);
    float column=abs(t-.5);
    float cut=abs(column-.146);
    float channel=abs(column-.057);
    float plate=smoothstep(.001,.004+dt,cut)*smoothstep(.002,.011+dz,ridge);
    float trim=glint(cut-.008,401.)*glint(panel-.4,1.);
    float thin=glint(channel,316.)*(1.-smoothstep(.002,.008,dt));
    float flick=.5+.5*cos(13.*v+.9817477*s+.47*flow+sector*1.57);
    float shine=glint(column-.238-.052*cos(s*.78539816+sector+swing),23.);
    float repeat=glint(ridge-.092,27.)+glint(ridge-.118,67.)*.39;
    float inner=smoothstep(.012,.08,corner);
    float ribLine=glint(ridge-.022,106.);
    // Straight interrupted cobalt streaks in smoked glass. One terminus
    // has a short ninety-degree return, also aligned with the mirror.
    float mask=1.-smoothstep(.159,.17+dz,abs(panel-.38));
    float runner=glint(column-.119,396.)*mask;
    float end=glint(panel-.215,171.)*(1.-smoothstep(.013,.015+dt,abs(column-.133)));
    float close=1.-smoothstep(.015,.044,dz);
    float circuit=(runner+end)*close;
    float specular=glint(panel-.716,59.)*glint(column-.099,8.);
    float3 c=glass*(.001+.147*shine*shine+.031*repeat+.0013*flick*flick);
    c+=ice*(1.26*circuit+.62*specular+.032*ribLine);
    c+=bevel*.076*circuit*(.62+hat*.21);
    c+=blue*glint(panel-.036,152.)*.173*glint(column-.173,23.);
    c*=plate*(.39+.61*inner);
    float polished=plate*smoothstep(.076,.257,corner)*(.61+.32*shine);
    // Unbroken floating luminous ribs describe the profile. An adjacent
    // black rail keeps the core distinct even under a hard overdrive.
    float railZ=.764/norm;
    float at=railZ+travel;
    float index=floor(at+.5),f=at-index;
    float gate=marker(index),key=1.-smoothstep(.38,.611,abs(index-travel-1.98));
    float3 tint=mix(pink,gold,key);
    if(((u.fx_flags>>16u)&15u)>=3u)tint=mix(tint,mix(mint,lilac,gate),.52*step(.5,fract(index*.125)));
    float thickness=.018+.039*key;
    float aa=clamp(.6*dz,.0004,.19);
    float light=(1.-smoothstep(thickness-aa,thickness+aa,abs(f)))*min(1.,1.49*thickness/aa);
    float behind=glint(f+.009,82.)*(.17+.087*kick);
    float rib=1.-smoothstep(.059,.076+aa,abs(f+.014));
    float pin=glint(f+.054,181.)*(1.-smoothstep(.02,.087,dz));
    float3 core=tint*(2.68+.41*hat+.43*kick+.36*strike+2.12*key)+.009;
    float spec=glint(f+.117+.24*column,63.)*(.042+.61*shine);
    float resonant=glint(f-.187-.08*column,46.);
    float flash=glint(abs(f-.096)-.021,159.)*glint(column-.14,7.);
    float3 reflected=tint*spec+ice*(.002+resonant*(.16+.91*shine)+1.31*flash);
    c=mix(c+reflected,stone*.14,rib);
    float spark=glint(v-.5-.27*sin(2.42*swing+index),156.);
    c+=tint*behind+core*light+bevel*pin*.08+spark*light*(.19+.84*kick);
    float emitter=smoothstep(.01,.73,light);
    polished*=1.-.94*rib;
    float wire=light;
    // Boxes along four corner rails. Intersect actual slabs in local
    // transverse, radial and axial coordinates. Cuts across the beam
    // therefore expose the small return face, even on oblique rays.
    c*=.019+.981*smoothstep(.028,.226,corner);
    bool vertical=q.y>q.x;
    float A=max(.002,max(q.x,q.y)), B=max(.0001,min(q.x,q.y));
    float slip=B/A, side=vertical?sy:sx;
    float top=vertical && p.y<0.?1.:0.;
    float lower=vertical && p.y>0.?1.:0.;
    if (slip<.39) {
        float seam=sector+float(vertical)*4.;
        float pole=1.-smoothstep(.026,.05,slip);
        c*=1.-.87*pole;
        for (int l=0;l<2;l++) {
            float rear=1.-float(l);
            float r=.447+.174*rear;
            float pitch=.031-.007*rear;
            float along=r*slip/pitch;
            float nearR=r/A;
            float height=.14-.018*rear;
            float first=floor(along);
            if (first>4.+4.*rear)continue;
            for (int m=1;m>=0;m--) {
                float lane=first+float(m);
                float3 seed=hash31(23.*lane+7.*seam+56.*rear+.78);
                float topR=r+.034*seed.x;
                float bottom=topR+height*(.50+.5*seed.z);
                float left=(lane+.07+.127*seed.z)*pitch;
                float right=(lane+.67+.24*seed.x)*pitch;
                float entry=max(topR/A,left/B);
                float leave=min(bottom/A,right/B);
                if (leave<=entry) continue;
                float rate=3.+1.*rear;
                float station=(travel+entry)*rate+seed.z;
                float j=floor(station);
                float along=fract(station);
                float cap=step(.136+.25*seed.y,along);
                float end=entry+cap*(1.-along)/rate;
                if (end>=leave)continue;
                float cyc=64.*rate;
                float id=floor(fract((j+cap)/cyc)*cyc+.12);
                float3 h=hash31(id+lane*55.+13.*seam+91.*rear);
                float aa=max(.0004,px*end);
                float active=smoothstep(.09,.46,h.x)*(1.-smoothstep(.12,.32,aa/pitch));
                active*=1.-smoothstep(.117+.024*rear,.165+.04*rear,left);
                active*=1.-smoothstep(3.0,5.2,end);
                active*=smoothstep(.0,1.28*aa,(leave-end)*min(A,max(.045,B)));
                float X=(A*end-topR)/(bottom-topR);
                float Y=(B*end-left)/(right-left);
                float Z=along*(1.-cap)/(.136+.25*seed.y);
                float xFace=step(left/B,topR/A);
                float3 hue=seed.x<.53?pink:(seed.x<.87?gold:blue);
                if (((u.fx_flags>>16u)&15u)>=3u && h.z<.51)
                    hue=seed.x<.53?mint:(seed.x<.87?pearl:lilac);
                float fire=smoothstep(.46,.88,h.z);
                float wide=mix(X,Y,xFace);
                float edge=glint(wide-.054,32.)+.46*glint(1.-wide,21.);
                float ray=glint(Z-.24-.23*h.x-.18*wide,16.);
                float dark=.012+.22*ray+.41*fire*glint(wide-.39,7.);
                float3 body=.001+(hue*dark+ice*.008)*(.16+.84*xFace);
                body+=hue*(edge*.28+.51*glint(Z-.94,29.))*(.25+fire);
                float trim=glint(X-.11,24.)+.74*glint(Y-.73,32.);
                float3 endFace=hue*(.065+fire*(.81+.42*accent+.37*hat))*(.52+.46*step(.41,Y+.31*X));
                endFace+=hue*trim+.53*fire*glint(X-.53*Y-.37,71.);
                endFace*=.19+.79*smoothstep(.0,.15,min(X,Y))+.19*trim;
                float3 crystal=mix(body,endFace,cap);
                float recede=1.-smoothstep(1.72,3.49,end);
                crystal*=.057+.94*recede;
                c=mix(c,max(.0,crystal),active);
                polished*=1.-active;
                emitter*=1.-active;
                wire=mix(wire,saturate(fire*.45+edge*.14),active);
            }
        }
        c*=1.-lower*.88;
        float spine=top*(1.-smoothstep(.023,.035+dt,v));
        c=mix(c,.002+ice*.37*glint(v-.019,647.),spine);
        polished*=1.-spine;
    }
    // The vanishing point stays unlit, even during a strike.
    float vignette=smoothstep(.082,.183,norm);
    float attenuation=vignette*(.05+.95*distant)*(1.-.69*smoothstep(1.43,4.09,z))*(1.-.39*strike);
    float near=.81+.19*glint(z-1.24,2.5);
    return {max(.0,c*attenuation*near),polished*attenuation,z,wire*attenuation,emitter};
}
__attribute__((noinline)) static Room pendulum(float2 p, Motion m, float4 w, constant VjFrame &u) {
    float4 a = m.pose;
    float t = u.time_sec;
    float travel = flight(u);
    float hat = voice(u.bands[6]) + 0.65 * voice(u.bands[7]);
    float mids = voice(u.bands[2]) * 0.5 + voice(u.bands[3]) * 0.3 + voice(u.bands[4]) * 0.2;
    float midPigment = voice(u.bands[4]);
    float sync = saturate(m.draw + 0.35 * saturate(u.squeeze));
    float cock = saturate(a.x);
    float cascade = saturate(a.y + 0.72 * a.w);
    float g = saturate(u.gravity);
    float rt = energy_trigger(u);
    float reb = u.rebound;
    float pmp = saturate(u.pump);
    float bSurf = saturate(u.surface);
    float xAcc = saturate(u.particle_accent);
    float yCoat = saturate(u.coat);

    // Use a continuous phase with bounded sway through mood changes.
    float baseSwing=1.24*t+.52*m.flow+(.28*w.z-.26*w.y)*sin(.62*t);

    float3 amber=paint(2.,u);
    CutLight facets=prism(p,travel,m.flow,baseSwing,xAcc,hat,u.kick,cascade,u);
    float3 c=facets.light;
    float glow=.045*facets.wire,wire=.44*facets.wire;
    // A fixture keeps its gel when the player wipes the metal with
    // Y or passes a palette wave. Lens and shell remain fully playable.
    float protection=.13+.87*facets.emitter;
    float2 plane=float2(p.x>=0.?1.:-1.,1.);
    float2 returnRay=-plane.x*p.yx;
    float face=facets.polished*smoothstep(.0,.045,p.y);
    // Sweep down the hall. Project the solid face, turned outer drum,
    // sapphire insert and pivot in one coordinate frame per weight.
    for(int i=6;i>=0;--i) {
        float n=ahead(float(i),travel), id=ceil(travel)+float(i);
        float fade=smoothstep(.23,.42,n)*(1.-smoothstep(3.9,7.,n));
        if(fade<.001)continue;
        float scale=1./max(.22,n),alt=marker(id)*2.-1.;
        float phaseAsync = baseSwing + id * 0.58904862; // 6*2pi/64
        float phaseSync = baseSwing * 1.15 + ((marker(id) > 0.5) ? 0.0 : 3.14159265);
        float angle = mix(sin(phaseAsync), sin(phaseSync), 0.75 * sync) * (0.56 + 0.20 * w.x + 0.14 * mids);

        float wave = glint(n - 1.4 - 11.5 * u.drop_age, 1.25) * cascade;
        angle = mix(angle, alt * (0.94 + 0.10 * w.z), 0.85 * cock * (1.0 - 0.65 * wave));
        angle *= 1.0 - 0.18 * g;
        angle += alt * (0.36 * a.y * wave - 0.22 * a.w * wave + 0.20 * reb) + 0.24 * a.z;

        float3 dye=paint(8.*fract(id*.125),u);
        float3 jewel=paint(8.*fract(id*.125)+2.,u);
        float lift=1.-smoothstep(.28,1.14,n);
        float2 jointPos=float2(0.,-.49-.85*lift);
        float2 pivot=jointPos*scale;
        float2 lever=float2(sin(angle),cos(angle));
        float2 across=float2(lever.y,-lever.x);
        float arm=.616+.018*g;
        float2 center=jointPos+lever*arm;
        float2 bob=center*scale;
        float2 op=p*n-jointPos;
        float pixel=n/(max(1.,u.height)*clamp(u.zoom,.65,1.8));
        float distAlong=dot(op,lever);
        float radialX=dot(op,across);
        float jointD=length(op);
        float hinge=1.-smoothstep(.055,.055+pixel,jointD);
        float rail=(1.-smoothstep(.024,.024+pixel,abs(op.x)))*step(op.y,0.)
                     *smoothstep(-.87,-.86,p.y*n);
        rail*=1.-.85*glint(op.y+.18,91.);
        float pin=glint(jointD-.052,168.);
        float3 capHue=float3(.41,.48,.62);
        float3 hub=capHue*(.14+.47*glint(op.x+.018,77.)+.46*pin)*(.25+.75*smoothstep(.021,.028,jointD));
        hub+=amber*(.38*glint(jointD-.031,257.)+.41*glint(jointD,93.));
        float run=glint(fract(distAlong-1.66*u.surface_age+.125*id)-.5,11.)*bSurf;
        // Two forged clevises slide over the brushed piston.
        float upper=1.-smoothstep(.091,.097,distAlong);
        float socket=smoothstep(.315,.321,distAlong);
        float collar=glint(distAlong-.087,450.)+glint(distAlong-.329,450.);
        float ridge=smoothstep(.354,.359,distAlong);
        float bore=smoothstep(.383,.392,distAlong);
        float width=.013+.009*(upper+socket)+.006*ridge+.007*bore+.002*collar;
        float rod=(1.-smoothstep(width,width+pixel,abs(radialX)))*step(0.,distAlong)*step(distAlong,arm);
        float xrod=radialX/width;
        float3 spine=capHue*(.086+.71*glint(xrod+.53,5.4)+.38*glint(xrod-.27,12.));
        spine*=.28+.72*smoothstep(.005,.014,abs(distAlong-.11));
        spine*=.45+.53*(1.-ridge)+.23*glint(xrod+.67,21.);
        spine+=float3(.84,.91,1.)*glint(xrod+.29,31.)*(.27+.41*socket);
        spine+=amber*collar*.57+dye*glint(xrod-.61,11.)*(.14+.88*run);
        float cut=glint(distAlong-.342,339.)+glint(distAlong-.371,335.);
        spine*=1.-.93*cut;
        float post=glint(abs(xrod)-.64,22.)*ridge;
        spine+=post*(.21+.15*amber);
        float lock=length(float2(radialX,distAlong-.366));
        spine*=1.-.89*(1.-smoothstep(.009,.012,lock));
        spine+=glint(lock-.009,489.)*.17*capHue;
        spine*=.18+.82*(1.-smoothstep(.371,.401,distAlong));
        hub*=1.-.81*glint(jointD-.036,161.);
        hub+=.14*capHue*(glint(jointD-.043,440.)+glint(jointD-.018,450.));
        c=mix(c,capHue*(.036+.31*glint(op.x-.01,104.)),rail*fade);
        float2 fork=abs(op+float2(0.,.238));
        float ferrule=max(fork.x-.051,fork.y-.036);
        float3 block=capHue*(.056+.23*glint(op.x+.027,168.)+.18*glint(fork.y-.022,146.));
        block+=dye*glint(fork.x-.031,185.)*.38;
        c=mix(c,block,(1.-smoothstep(.0,pixel,ferrule))*fade);
        c=mix(c,spine,rod*fade);
        c=mix(c,hub,hinge*fade);
        protection=mix(protection,.95,max(hinge,rod)*fade);
        // A faint moving pool kisses the lower polished pane.
        float pool=exp2(-13.*dot(p*n-center,p*n-center))*face*fade;
        c+=pool*dye*(.068+.39*xAcc);
        float radius=.225+.019*w.y-.009*w.w;
        float2 atDist=(p*n-center)/radius;
        // A sphere bounds the tilted cylinder. Skip the detailed material
        // where the ray cannot intersect it, including at the far end.
        bool visible=dot(atDist,atDist)<2.5+1.5*dot(p,p);
        // Mirror eye and direction across sx*x + y = .89. Both bottom
        // facets use the exact same lathe intersections as the direct ray.
        float2 reflected=(plane*.89+returnRay*n-center)/radius;
        bool mirror=face>.01 && facets.depth<n+.03 && dot(reflected,reflected)<2.5+1.5*dot(p,p);
        if (!visible && !mirror)continue;
        float yaw=.19+.69*sin(baseSwing+.58904862*id+.53)+.42*angle+.22*wave;
        float3 U=float3(lever,.0);
        float3 H=float3(across*cos(yaw),sin(yaw));
        float3 Z=float3(across*sin(yaw),-cos(yaw));
        float3 origin=-float3(center,n)/radius;
        float strike=yCoat*(1.-smoothstep(.0,.145,u.coat_age));
        if(mirror) {
            Machined image=counterweight(origin+float3(plane*.89/radius,0.),float3(returnRay,1.),H,U,Z,1.31*pixel/radius,dye,amber,jewel,xAcc,strike,hat+.71*wave,1.31*pixel/n);
            float3 silvered=image.rgb*float3(.62,.68,.91);
            c=mix(c,silvered+c*.32,face*fade*image.cover*.76);
        }
        if(!visible)continue;
        Machined piece=counterweight(origin,float3(p,1.),H,U,Z,pixel/radius,dye,amber,jewel,xAcc,strike,hat+.71*wave,pixel/n);
        // The pendulum interrupts the room light. Only its own
        // metal and crystal reflections travel across the face.
        float dark=glint(length(atDist)-1.,2.6)*(.38+.26*cascade);
        c*=1.-dark*fade;
        float coverage=piece.cover*fade;
        c=mix(c,piece.rgb,coverage);
        protection=mix(protection,piece.varnish,coverage);
        wire=mix(wire,.21*piece.glass,coverage);
        glow=mix(glow,.24*piece.glass,coverage);
    }
    return {max(c,0.),min(14.,2.2+5.8*abs(p.y)),glow,wire,
            float2(1.9*abs(p.x)+.25*p.y,p.y*1.4-.2*p.x),protection};
}
// -------------------------------------------------------------------------
// Stepwell. Cell traversal and filtered top and riser shading.
// -------------------------------------------------------------------------
// Traverse the terrace grid by face. Each cell contains one level slab.
// A crossing can reveal a riser or the top of the next stair. The center
// channel is lower and continuous, so the water moves under the flights.
// A stone flight is bounded by four planes. A ray inside the central
// opening may hit a tread or leave the opening through a vertical riser.
// A second, reflected ray starts at the pool and sees the same risers.
__attribute__((noinline)) static Room stepwell(float2 p, Motion m, float4 w, constant VjFrame &u) {
    float4 a=m.pose;
    float t=u.time_sec, travel=flight(u), g=u.gravity;
    float sub=voice(u.bands[0])+.39*m.body;
    float hat=voice(u.bands[6])+.47*voice(u.bands[7]);
    float clampIn=saturate(m.draw+.84*a.x+.35*u.squeeze);
    float open=saturate(a.y+.78*a.w), xray=u.particle_accent;
    float yaw=.56+.26*w.z-.13*w.y+.17*m.flex+.19*a.z+.19634954*travel+.13*sin(.45*t);
    float pitch=.86+.092*w.x-.088*w.y+.049*g-.063*open+.034*sin(.39269908*travel);
    float3 forward=float3(sin(yaw)*cos(pitch),-sin(pitch),cos(yaw)*cos(pitch));
    float3 right=float3(cos(yaw),0.,-sin(yaw));
    float3 rd=normalize(.99*forward + p.x*right - p.y*cross(forward,right));
    float radius=5.65+.32*clampIn-.44*open+.17*sin(.19634954*travel);
    float3 ro=-forward*radius+float3(0.,-.32+.14*w.z,0.);
    float3 sky=.006*indirect(u);
    float3 c=sky,stoneInk=alloy(u);
    float well=1.13-.24*clampIn+.22*open+.043*sub;
    float drop=.23+.019*m.body-.016*open;
    float shaft=.48;
    float water=-1.38-shaft;
    float hit=18.,wire=0.,glow=0.,protect=.13;
    float2 pool=0.;
    bool mirror=false;
    float glass=0.;
    // Return landings on alternating sides break up the flights. Their
    // entire profiles, including the undersides, share the same motion.
    for(int path=0;path<2;path++) {
        if(rd.y>=-.0001 && path==0)break;
        float dy=1./(max(.00001,abs(rd.y)));
        float2 inv=1./max(float2(.00001),abs(rd.xz));
        float2 sg=select(float2(-1.),float2(1.),rd.xz>=0.);
        int picked=-1;
        float edge=0.,index=0.,h=0.,phase=0.,face=0.,dist=22.;
        float2 radiusXZ=0., center=0.;
        for(int i=0;i<13;i++) {
            float j=float(mirror?i:12-i);
            float pulse=glint(j-1.-u.drop_age*22.,.87)*open;
            float tier=step(3.,j)+step(7.,j)+step(11.,j);
            float side=marker(tier)-.5;
            float2 r=well+.188*j+float2(.47*tier,.43*(step(2.,j)+step(6.,j)+step(10.,j)));
            float2 shift=float2(.31,-.18)*side+float2(.043,.021)*j;
            float top=water+shaft+(j+1.)*drop;
            float nearZ=mirror ? (j>0.?shaft+j*drop:0.)*dy : (ro.y-top)*dy;
            float farZ=nearZ+(drop+(j==0.?shaft:0.))*dy;
            float2 q=ro.xz+nearZ*rd.xz-shift;
            float2 exit=(r-sg*q)*inv;
            float ex=min(exit.x,exit.y);
            float outer=max(abs(q.x)-r.x,abs(q.y)-r.y);
            bool tread=outer>=0.;
            if (tread || nearZ+ex<farZ) {
                dist=tread?nearZ:nearZ+ex;
                index=j;phase=pulse;h=top;
                picked=i;face=tread?0.:(exit.x<exit.y?1.:2.);
                center=shift;radiusXZ=r;edge=outer;
                break;
            }
        }
        if(picked<0 && !mirror) {
            float reach=(ro.y-water)*dy;
            pool=ro.xz+rd.xz*reach;
            float drift=sediment(pool*float2(4.,8.)+float2(.05*t,.19*t));
            float wave=sin(32.*pool.y+1.21*t+1.8*sin(9.*pool.x+t)+5.1*drift+1.31*sin(14.*pool.y-.56*t));
            float wave2=sin(21.*pool.x+19.*pool.y+.71*t+.79*wave+3.5*drift);
            ro=float3(pool.x,water,pool.y);
            rd.y=-rd.y;
            rd.xz+=float2(.009*wave2,.017*wave);
            hit=reach;
            glass=saturate(.27+.58*powr(saturate(length(pool)/well),3.));
            // Lights beneath the lip reflected between black ripples.
            float glimmer=smoothstep(-.34,.88,wave)*(.61+.38*wave2);
            float z=pool.x+.15*wave2+.16*pool.y+.08*sin(t);
            float light1=glint(z-.22,11.)*glimmer;
            float light2=glint(z+.41,13.)*(.53+.43*wave2);
            c=(paint(1.,u)*light1+paint(4.,u)*light2)*(.071+.18*glass);
            c+=alloy(u)*(.009+.043*glimmer);
            mirror=true;
            continue;
        }
        if(picked<0 || dist>17.)break;
        float3 pos=ro+dist*rd;
        float2 q=pos.xz-center;
        float2 outGap=abs(q)-radiusXZ;
        bool xside=face==1. || (face==0. && outGap.x>outGap.y);
        float signWall=xside?sign(q.x):sign(q.y);
        float lane=(xside?q.y:-q.x)*signWall;
        float quadrant=(xside?0.:2.)+step(0.,signWall);
        float stepNo=index+quadrant;
        float px=(dist+(mirror?hit:0.))/max(u.height,1.);
        float tileSize=.63+.16*marker(index);
        float at=lane/tileSize+.5*marker(index);
        float joint=(.5-abs(fract(at)-.5))*tileSize;
        float seed=dice(float2(floor(at),stepNo*7.));
        float d=face==0.?edge:h-pos.y;
        float chip=sediment(float2(lane*56.,stepNo*7.))+mix(.5,sediment(float2(lane*147.,stepNo*17.)),1.-smoothstep(.003,.009,px));
        float cut=(.009+.021*smoothstep(.9,1.67,chip))*(.72+.46*seed);
        float lip=cut_strip(d-cut,.0065,px);
        float bevel=1.-smoothstep(.004,cut+.6*px,d);
        float grout=cut_strip(joint,.005,px);
        float vein=sediment(float2(lane*8.+seed,8.*d+index*4.));
        float sand=mix(.5,sediment(float2(95.*lane,94.*d)),1.-smoothstep(.004,.014,px));
        float grain=.65+.48*vein+.21*(sand-.5);
        float key=marker(floor(index*.5)+quadrant);
        float3 gel=paint(quadrant+2.*key,u);
        float3 lampLight=paint(2.+quadrant,u);
        float wave=.39*sin(.91*t+.63*index+quadrant)+.24*cos(.74*t+quadrant);
        float shine=glint(lane-.27-2.7*wave,3.);
        float shaft=glint(lane+1.42-.37*wave,8.);
        float fog=smoothstep(.63,7.,index);
        float overhang=.12+.88*smoothstep(.043,.135,d);
        float occlusion=face==0.?.27+.73*(1.-smoothstep(.055,.24,d)):overhang*.55;
        float slab=step(.48,seed)*.33+.67;
        float bounce=glint(lane-1.31*sin(t*.52+.73*quadrant),.88);
        float dash=cut_strip(abs(joint)-.087,.006,px)*cut_strip(d-.116,.051,px);
        float black=.028+.24*shine+.025*vein;
        float topLight=face==0.?1.:.35;
        float rake=glint(lane-.56*sin(t*.61+index*.077),1.19);
        float pits=sediment(float2(lane*27.,d*29.));
        float texture=1.-.48*smoothstep(.69,.9,pits);
        float3 stone=(.019+.027*grain+.035*shine+.039*bounce+.18*rake)*(.46+.61*seed);
        stone*=texture;
        stone+=stoneInk*black*.38+gel*(.021+.026*shine);
        stone*=grain*occlusion*slab*(.41+.59*fog)*topLight;
        stone+=.13*lampLight*dash*(.23+.77*bounce);
        stone+=gel*(.02+.16*shine)*glint(d-.014,14.);
        stone+=glint(d-.172,35.)*shine*(.15+.31*gel);
        stone+=(.13+gel*.42)*(.19+.84*shine+.44*shaft)*bevel*grain;
        stone+=(.21+.38*lampLight)*(.026+.85*shine+.16*key)*lip;
        stone*=1.-.94*grout;
        float onFace=face==0.?0.:1.;
        float recess=onFace*cut_strip(d-.082,.061,px);
        float metal=cut_strip(d-.143,.006,px)*onFace;
        float active=step(.29,fract(index/3.+.073))*smoothstep(.02,.058,joint);
        float bar=cut_strip(d-(face==0.?.043:.075),face==0.?.009:.020,px);
        if(index==0. && face!=0.)bar+=cut_strip(d-.31,.036,px);
        if(index==0.)active=smoothstep(.025,.084,joint);
        float start=step(.58,seed)+step(.88,key)*.58;
        float sequencer=glint(index-.5-23.*u.drop_age,1.14)*open+glint(12.-index-16.*u.drop_age,1.51)*a.w;
        float power=(.48+.31*hat+.08*u.kick+.11*m.body)*start+1.42*sequencer;
        power*=face==0.?.08+.21*key:.32+.68*key;
        if(index==0.)power+=.85*onFace;
        float runner=.54+.46*cos(index*.94+quadrant+t*2.07);
        float light=bar*active*power*(.71+.36*runner);
        float keyLight=glint(joint-.126,13.)*smoothstep(.08,.2,joint);
        stone+=.11*lampLight*keyLight*glint(d-.065,26.)*active;
        stone*=1.-.89*recess;
        stone+=gel*light*(.61+.92*onFace);
        stone+=lampLight*(.1+.35*hat+sequencer)*metal*(.19+.7*shine);
        stone+=gel*(.13+.41*shine)*light*glint(joint-.123,8.);
        float socket=ringpin(float2(joint-.043,d-.106),.014,px);
        stone+=(.19+.24*lampLight)*socket*(.46+.54*grain);
        float sweep=glint(lane+.36*index-2.2*sin(1.8*t+.3*index),3.);
        stone+=(lampLight+.09)*xray*(.10*bevel+.28*sweep+.18*light+.014*runner)*(.25+.75*occlusion);
        stone+=phase*gel*(.42*lip+.21*shaft*grain)*occlusion;
        float coatFlash=u.coat*(1.-smoothstep(.0,.19,u.coat_age));
        stone+=film_dye(lane*.24+.23+u.coat_age,u)*coatFlash*(.102*rake*occlusion+.12*bevel);
        if(mirror) {
            c+=stone*glass*(.74+.16*vein)+sky;
            // Broken colored shafts on the rippled water.
            float caustic=sin(57.*pool.y+t+sin(pool.x*13.61));
            float flash=glint(lane+.51*wave+.024*caustic,9.)+glint(lane-.71-.027*caustic,19.);
            c+=lampLight*flash*(.023+.18*glass)*(.66+.32*caustic);
            c+=gel*glint(length(pool)-.81*well+.017*sin(31.*pool.y+t),57.)*(.029+.16*sequencer);
            wire=light*glass;glow=glow+.13*glass;
        } else {
            c=stone;protect=.14+.86*saturate(1.71*light);
            hit=dist;
            wire=.14*lip+.56*light+.13*metal;
            glow=.14*light+.13*socket;
        }
        break;
    }
    return {max(c,0.),clamp(hit,1.,15.),glow,wire,float2(1.2*p.y+.08*hit,p.x*1.5),protect};
}

// Groove. Vinyl cross section and pivoting cartridge.
// -------------------------------------------------------------------------
// A single pivot in space. Both the direct and reflected rays use the
// same cartridge, turned collar and the contact stone at the origin.
__attribute__((noinline)) static float4 cartridge(float3 eye,float3 ray,float rotation,
        float yaw,float tip, float press,float accent, float px,float4 w,constant VjFrame &u) {
    float t=u.time_sec;
    eye.y-=tip;
    eye.xy=rot2(rotation)*eye.xy;ray.xy=rot2(rotation)*ray.xy;
    eye.xz=rot2(yaw)*eye.xz;ray.xz=rot2(yaw)*ray.xz;
    float3 inv=panel_inverse(ray);
    Panel h={20.};
    panel_hit(h,eye,ray,inv,float3(.059,.264,.119),float3(.277,.075,.142),1,0.);
    panel_hit(h,eye,ray,inv,float3(.047,.345,.137),float3(.307,.022,.154),2,0.);
    panel_hit(h,eye,ray,inv,float3(.070,.179,.127),float3(.231,.028,.113),3,0.);
    panel_hit(h,eye,ray,inv,float3(.106,.138,.116),float3(.102,.020,.069),4,0.);
    panel_hit(h,eye,ray,inv,float3(.093,.115,.091),float3(.052,.021,.038),6,0.);
    panel_hit(h,eye,ray,inv,float3(.357,.27,.137),float3(.043,.068,.087),5,0.);
    float3 hot=paint(0.,u),cool=paint(1.,u),brass=paint(2.,u);
    float flash=sin(t*1.7+1.14*u.coat_age+.56*press);
    float spill=.17+.93*accent+1.28*press;
    float3 c=0.;
    float cover=0.;
    float micro=1.-smoothstep(.003,.012,px);
    if(h.material) {
        float3 q=h.local;
        float3 side=abs(h.normal);
        float2 P=side.x>.5?q.zy:side.y>.5?q.xz:q.xy;
        float2 b=side.x>.5?h.halfSize.zy:side.y>.5?h.halfSize.xz:h.halfSize.xy;
        float2 edge=b-abs(P);
        float d=min(edge.x,edge.y);
        float lip=cut_strip(d,.004,px);
        float ledge=cut_strip(d-.009,.0015,px);
        float bore=glint(P.x-.18*flash+.26*P.y,17.);
        float stepLight=glint(P.x+.09+.086*flash-.4*P.y,50.);
        float sweep=glint(P.y-.03*flash,30.);
        float brushed=.79+.21*sediment(float2(8.*P.x,279.*P.y));
        float satin=(sediment(float2(14.*P.x,363.*P.y))-.5)*(1.-smoothstep(.0015,.004,px));
        brushed+=.27*satin;
        float3 cold=paint(3.,u);
        float3 iron=(.008+.037*alloy(u))*(1.+.78*satin);
        float3 luster=.029+.29*glint(P.y+.02,22.)+.42*glint(P.y-.031,83.);
        c=iron*(.53+.74*side.z)+(.068+.84*bore)*lip+(.11+cold*.14)*ledge;
        c+=((brass+.14)*(.036+.25*stepLight)+(cool+.058)*(.12*bore+.05*sweep))*brushed;
        if(h.material==1 && side.z>.5) {
            // Counterbored cap screws, a dark escutcheon and a graduated
            // optical pickup window set into the brushed face.
            float2 v=float2(abs(P.x)-.219,P.y);
            float r=length(v);
            float head=1.-smoothstep(.027,.027+px,r);
            float groove=cut_strip(v.x+.64*v.y,.0031,px);
            float finePitch=cut_strip(fract(length(v)*173.)-.5,.28,px*173.);
            float turned=.84+.16*finePitch*micro;
            float fluted=glint(abs(v.x+.64*v.y)-.0045,531.);
            float flank=step(.0,v.y)*cut_strip(r-.031,.0015,px);
            float shroud=1.-smoothstep(.036,.036+px,r);
            float spec=glint(v.y-.51*v.x-.015*flash,64.);
            float3 screw=(.024+.26*spec+.39*glint(r-.024,303.)+.055*cool+.35*fluted)*(1.-.98*groove)*turned;
            c=mix(c,.002+brass*glint(r-.035,490.)*.73+.21*flank,shroud);
            c=mix(c,screw,head);
            float badge=max(abs(P.x)-.157,abs(P.y)-.039);
            float mark=fract((P.x+.159)*39.);
            float diode=cut_strip(mark-.5,.30,px*39.)*cut_strip(P.y,.017,px);
            float3 chip=paint(4.+step(0.,P.x),u);
            float dial=cut_strip(mark-.5,.04,px*39.)*cut_strip(P.y+.024,.003,px);
            float3 gauge=.002+.018*alloy(u)+.24*glint(badge+.003,418.)*brass+.33*dial;
            gauge+=.22*glint(badge+.009,298.)*cool*glint(P.x-.07*flash,23.);
            gauge+=diode*chip*(.08+.55*glint(P.x-.105*flash,11.)+.44*accent+.48*press);
            gauge+=cool*cut_strip(P.y-.030,.0018,px)*.79;
            c=mix(c,gauge,1.-smoothstep(.0,px,badge));
        } else if(h.material==2) {
            float edgeCut=cut_strip(P.y,.004,px);
            c+=cool*(.064+.41*lip+1.2*ledge+.48*bore)+.28*luster;
            c+=brass*edgeCut*smoothstep(.06,.17,abs(P.x))*.71;
            c*=1.-.95*cut_strip(abs(P.x)-.217,.004,px);
        } else if(h.material==3 || h.material==5) {
            float flutes=cut_strip(fract(P.x*68.)-.5,.21,px*68.);
            c=(.062*brass+luster*(.069+.53*bore))*(1.-.92*flutes*micro)+(.19+.39*bore)*lip;
        } else if(h.material==1 && side.x>.5) {
            float winding=1.-smoothstep(-px,px,length(P)-.054);
            float rib=cut_strip(fract(89.*P.x)-.5,.26,px*89.);
            float3 coil=brass*(.73+rib)*glint(P.y+.015,62.)+.006;
            coil+=cool*cut_strip(length(P)-.049,.0022,px)*.38;
            c=mix(c,coil,winding);
        } else if(h.material==6) {
            c=.018+glint(P.y-.014,173.)*(.19+brass)+cool*.21*lip;
        } else if(h.material==4) {
            c=(brass+.079)*luster;
        }
        if(h.material==1)c*=1.-.57*press*(1.-.86*glint(P.y,51.));
        c+=(hot+.052)*bore*sweep*spill*.22;
        if(h.material==1)c*=1.+.29*satin;
        cover=smoothstep(0.,px,d);
    }
    // Finite perpendicular cuts through cylinders. The rod goes from
    // the sapphire into the damper. The steel tube seats in its ferrule.
    for(int i=0;i<2;i++) {
        float3 start=i==0 ? float3(0.,.042,0.) : float3(.382,.269,.137);
        float3 dir=i==0?normalize(float3(.109,.091,.111)):normalize(float3(cos(yaw*.91),.131,-sin(yaw*.91)));
        float r=i==0?.012:.048;
        float3 r0=eye-start;
        float3 on=r0-dot(r0,dir)*dir;
        float3 sec=ray-dot(ray,dir)*dir;
        float a=max(.00001,dot(sec,sec)), b=dot(sec,on);
        // Intersect a cone for the jewel support. Radius grows
        // continuously to a metal collet at the base of the damper.
        float gradient=i==0?.094:0.;
        float slope=gradient*dot(ray,dir);
        float baseR=r+gradient*dot(r0,dir);
        a=max(.00001,a-slope*slope); b-=slope*baseR;
        float disc=b*b-a*(dot(on,on)-baseR*baseR);
        float z=(-b-sqrt(max(.0,disc)))/a;
        float3 p=r0+ray*z;
        float axis=dot(p,dir);
        if(disc>0. && z>0. && z<h.nearZ && axis>=0. && axis<(i==0?.192:4.)) {
            r+=axis*gradient;
            float3 n=(p-axis*dir)/r;
            float ridge=glint(n.y-.28*flash,8.);
            float edge=glint(n.y+.76,18.);
            float seam=1.-.87*cut_strip(fract(axis*48.)-.5,.19,px*48.)*(1.-smoothstep(.10,.108,axis));
            float3 metal=i==0?brass:cool;
            if(i==0) seam=.78+.52*glint(axis-.121,206.)-.61*glint(axis-.044,250.);
            else seam*=1.-.68*cut_strip(axis-.133,.010,px);
            float3 rod=(.011+metal*(.033+.52*edge)+(.44*metal+.29)*ridge+(.11+.27*spill)*glint(n.y-.51,26.))*seam;
            float alpha=smoothstep(.0,r*px,disc/a);
            c=mix(c,rod,alpha);cover=max(alpha,cover);h.nearZ=z;
        }
    }
    // Faceted contact stone. Resolve its silhouette at the current
    // footprint and keep the contact point hot even on a quiet track.
    float z=-eye.z*inv.z;
    if(z>0. && z<h.nearZ+.015) {
        float2 p=eye.xy+z*ray.xy;
        float d=max(abs(p.x)-min(.54*p.y,.074-p.y),-p.y);
        float gem=1.-smoothstep(-px,px,d-.001);
        float facet=step(.0,p.x+.15*p.y)+.61*step(abs(p.x),.22*p.y);
        float3 glass=hot*(.19+.77*facet)+brass*glint(d+.003,243.);
        glass+=(.5+.8*cool)*glint(p.x+.23*p.y,303.)*(.56+spill);
        c=mix(c,glass,gem);cover=max(cover,gem);
    }
    return float4(c,cover);
}
__attribute__((noinline)) static Room groove(float2 p, Motion m, float4 w, constant VjFrame &u) {
    float4 a=m.pose;
    float t=u.time_sec, travel=flight(u);
    float load=voice(u.bands[0])+.44*m.body;
    float hat=voice(u.bands[6])+.44*voice(u.bands[7]);
    float stretch=saturate(m.draw+.84*a.x+.25*u.squeeze);
    float snap=saturate(a.y+.74*a.w);
    float rt=energy_trigger(u), xray=u.particle_accent;
    float lift=.085*stretch+.032*snap*abs(sin(u.drop_age*35.))+.013*abs(u.rebound);
    float yaw=.47+.21*sin(.42*t+.19634954*travel)+.13*m.flex+.26*a.z;
    float swing=.14+.059*load+.097*snap-.123*stretch;
    float3 ro=float3(.053*sin(.44*t)-.18*a.z,.313-.027*w.y+.052*w.z,-1.215-.11*stretch+.087*snap);
    float3 rd=float3(p.x,-p.y-.126,1.);
    float px=1./max(u.height,1.);
    float3 hot=paint(0.,u),cool=paint(1.,u),gold=paint(2.,u);
    float3 c=.003*alloy(u);
    float hit=ro.y/max(.00001,-rd.y);
    float2 pos=ro.xz+rd.xz*hit;
    float glow=0., wire=0.;
    float4 casework=cartridge(ro,rd,swing,yaw,lift,snap,xray,px*(-ro.z),w,u);
    if(hit<8. && casework.a<.999) {
        // Each land carries a dark flat and two oppositely cut walls.
        // The groove beneath the cantilever is pinned to its contact.
        float2 center=float2(-.89,1.63);
        float r=length(pos-center);
        float dist=r-length(center);
        float run=atan2(pos.y-center.y,pos.x-center.x+.000001);
        float roll=run+.58904862*travel;
        float wind=sin(12.*roll+4.*dist)+.34*sin(54.*roll);
        float a0=saturate(abs(dist)*8.);
        // Narrow at the label and wider towards the outer edge.
        // Fewer broad cuts give the raking reflection somewhere to fall.
        float q=(dist+.9*(1.-exp2(-1.2*max(0.,dist))))*(3.36-.39*stretch+.28*snap)+a0*.031*wind;
        float lane=floor(q+.5);
        float cut=fract(q+.5)-.5;
        float footprint=hit*px*(1.+hit/ro.y)*(3.4+2.46*exp2(-1.2*max(0.,dist)));
        float resolve=1.-smoothstep(.21,.83,footprint);
        float flank=cut_strip(cut-.121,.128,footprint);
        float lip=cut_strip(cut-.253,.012,footprint)+.22*cut_strip(cut+.186,.009,footprint);
        float land=smoothstep(.216,.269,abs(cut-.018));
        float lobe=glint(run+1.048+.28*sin(.71*t+.19634954*travel)+.084*m.flow,7.);
        float needle=glint(pos.x+.016-.07*sin(.391*t),7.);
        float sheen=glint(run+1.67+.15*cos(.9*t),12.);
        float rider=glint(fract(3.*roll+.4*sin(dist))-.5,8.);
        float echo=snap*glint(abs(dist)-u.drop_age*2.4,17.);
        float3 lit=paint(lane+12.,u);
        float3 cutColor=lit;
        float fine=.79+.19*sin(55.*roll+91.*dist)*resolve;
        float radial=.020+.93*lobe+.73*sheen+.54*rider+.20*xray+.87*echo;
        float lacquer=glint(run+1.36+.31*sin(.46*t),28.);
        float highlight=glint(run+1.61+.25*sin(.46*t),47.);
        float cutWall=glint(abs(cut)-.082,18.)*resolve;
        float trail=glint(fract(1.91*dist+.16*sin(.4*t))-.5,17.);
        float left=.045+.94*smoothstep(.0,.225,cut);
        float slope=glint(cut-.181,14.);
        float3 wall=cutColor*radial*(.27*flank*left+.91*lip+.11*slope)*fine;
        wall+=(.32+.36*lit)*glint(cut-.217,91.)*(.09+.67*lacquer+.28*rider);
        wall+=.17*cool*glint(cut+.043,21.)*(.12+.42*highlight);
        float spindle=glint(run+1.24+.21*cos(.8*t),4.);
        float3 black=.001+.003*alloy(u)+(.018*cool+.011)*land*lobe;
        // The broad wall is cut once per lane. Much finer radial
        // tool marks disappear before the Nyquist limit.
        float turns=13.;
        float micro=1.-smoothstep(.18,.5,turns*footprint);
        float spiral=.5+.5*sin(6.2831853*turns*q+.7*wind);
        float3 vinyl=(.004+.009*alloy(u))+(.009+.013*cool)*spindle;
        vinyl+=.057*lacquer+.28*highlight+.021*trail*spindle;
        vinyl+=(.022+.20*lacquer+.081*spindle)*micro*spiral*spiral*spiral;
        vinyl*=.91+.08*cos(6.2831853*q*turns)*micro;
        black+=vinyl*land;
        black+=.016*hot*sheen+.17*lit*echo*land;
        black+=cutColor*(.18*highlight+.051*trail*lacquer)*cutWall;
        black+=glint(cut-.061,39.)*resolve*(.036+.34*lacquer)*cool;
        black+=(hot+.068)*xray*(.096*needle+.045*lobe);
        c=black+wall*resolve+lit*.009*(1.-resolve)*lobe;
        // The leading edge of the Y wipe catches the two slopes before
        // the moving gel reaches the contact. Leave the flats unlit.
        float flash=u.coat*(1.-smoothstep(.0,.19,u.coat_age));
        float sweep=glint(run+1.13-.38*sin(12.*u.coat_age),3.7);
        c+=film_dye(.41+.08*lane+u.coat_age,u)*flash*resolve*
           (.28+.72*sweep)*(.44*flank+.31*cutWall+.34*lip);
        float shadow=glint(pos.x+.20*pos.y,10.)*glint(pos.y-.08,4.);
        c*=1.-.78*shadow;
        if(abs(pos.x)<.77 && pos.y>-.28 && pos.y<1.65) {
            // Mirror the complete shell instead of projecting a light
            // blob. The two wall angles fracture the reflected lettering.
            float3 eye=ro;eye.y=-eye.y;
            float3 reflected=rd;
            reflected.y=-rd.y;
            reflected.x+=.009*flank*resolve*sign(cut);
            float4 mirror=cartridge(eye,reflected,swing,yaw,lift,snap,xray,px*2.4,w,u);
            c+=mirror.rgb*mirror.a*(.042+.34*land)*(.56+.44*needle)*(1.-smoothstep(.0,1.64,pos.y));
        }
        float tip=length(pos*float2(1.,.65));
        float contact=glint(tip,21.-11.*stretch);
        float foot=glint(length(pos*float2(1.,1.6))-.072,67.);
        c*=1.-.93*contact;
        c+=(.08+gold)*foot*(.041+.22*stretch);
        float spark=glint(tip,82.)*(1.-.81*stretch);
        c+=spark*(.47+.34*hat+.34*snap+.42*xray)*(.16+gold);
        c+=glint(abs(dist)-.043,103.)*glint(tip,3.)*(.13+snap)*hot;
        c*=1.-smoothstep(2.25,7.2,hit);
        wire=resolve*(.18*flank+.31*lip);glow=resolve*(.34*lip+.12*flank)+.7*spark;
    }
    float2 focus=p-float2(-ro.x,(ro.y-lift)-.126*(-ro.z))/(-ro.z);
    c=mix(c,casework.rgb,casework.a);
    c+=(.12+hot)*glint(length(focus),417.)*(.89+.65*hat+.77*snap);
    return {max(c,0.),mix(clamp(hit,1.,14.),1.25,casework.a),glow,wire,
            float2(2.4*p.y+.14*abs(p.x),p.x*1.6+.25*min(12.,hit)),casework.a*.88};
}

__attribute__((noinline)) static Room room_at(uint world, float2 p, Motion m, float4 mood, constant VjFrame &u) {
    Room room;
    switch(world) {
        case 12u: room=corridor(p,m,mood,u);break;
        case 13u: room=weave(p,m,mood,u);break;
        case 14u: room=grotto(p,m,mood,u);break;
        case 15u: room=escapement(p,m,mood,u);break;
        case 17u: room=suspension(p,m,mood,u);break;
        case 18u: room=ferrotide(p,m,mood,u);break;
        case 19u: room=pendulum(p,m,mood,u);break;
        case 20u: room=stepwell(p,m,mood,u);break;
        case 21u: room=groove(p,m,mood,u);break;
        default: room=ballroom(p,m,mood,u);break;
    }
    float3 c=room.light;
    float material=voice(u.bands[4]), air=voice(u.bands[7]);
    // Direct material lighting has already selected C/P chips. Do not
    // tint the completed RGB surface with a second monochrome palette.
    float activeLight=smoothstep(.04,.53,max(c.r,max(c.g,c.b)));
    float dyn=.26*material+.18*m.edge+.16*air+.18*voice(u.bands[6])+.17*m.draw+.15*u.snare;
    c*=.94+(dyn-.08)*mix(.35,1.,activeLight);
    c+=room.wire*(.014+.026*air)*(.24+body_dye(mood)*.33);
    room.light=c*(.91+.13*sqrt(u.intensity)+.20*m.pose.y);

    return room;
}

// FREEFALL • A single pass, in the same coordinate system as the shaft.
// The frame-local articulated primitives are projected once on the host.
struct FlightPart { float4 center,x,y,z,bounds; };
struct FlightRig { float4 clock,lens,chest,tip[4]; FlightPart part[48]; };
struct FlightHit { float t; int id; float3 uvw; };
static inline float squareShaft(float2 xy,float roundness) {
    float2 p=abs(xy);
    float k=max(.0001,roundness*max(p.x,p.y));
    float b=saturate(.5+.5*(p.x-p.y)/k);
    return mix(p.y,p.x,b)+k*b*(1.-b);
}
static inline float brightLine(float x,float width) {
    float a=abs(x)/width;
    return 2.8*exp2(-a*a*1.6)+.54*exp2(-a*.4)+.074*exp2(-a*.09);
}
static inline float3 gateColor(float lane,float3 a,float3 b) {
    return mix(a,b,fract(.5*lane)*2.);
}
static inline float3 flightWall(float2 p,float3 aqua,float3 ember,float4 w,Motion m,
                                constant VjFrame &u,constant FlightRig &rig) {
    float t=rig.clock.x,travel=rig.clock.y;
    float2 xy=p-float2(.089*sin(.47*t)-.071*u.cam_x,.06*cos(.73*t)+.042*u.cam_y);
    xy=rot2(.15*sin(t*.36)+.075*cos(t*.93)+.14*u.cam_x+.09*sin(rig.chest.z))*xy;
    // Rounded bore. Flight advances in world units, never by resetting a zoom.
    float r=max(.012,squareShaft(xy,.51+.20*w.y-.25*w.w));
    float depth=(1.27+.045*voice(u.bands[0])+.030*u.kick+.047*m.body+.12*pressure(u))/r;
    float z=travel+depth;
    float shell=floor(z+.5),dz=z-shell;
    float a=atan2(xy.y,abs(xy.x)+abs(xy.y)<.00001?.0001:xy.x)*.63661977;
    float side=floor(a+.5),s=a-side;
    float seam=.5-abs(s);
    float vis=1.-smoothstep(9.,25.,depth);
    float near=1.-smoothstep(3.,11.,depth);
    float3 led=paint(8.*fract(.125*shell),u);
    float3 other=paint(8.*fract(.125*shell)+1.,u);
    float contact=abs(dz);
    float panel=dice(float2(floor(12.*s)+side*17.,floor(fract(z/64.)*192.)));

    float brushed=sediment(float2(s*54.+side,z*2.));
    float greeble=sediment(float2(s*117.,z*28.));
    // Recessed modular plates, dark panel joints, strip vents and raised
    // armoured conduit. Depth lines and local light share a world address.
    float2 uv=float2(12.*s,z*3.);
    float2 tile=abs(fract(uv)-.5);
    float edge=max(tile.x,tile.y);
    float plate=smoothstep(.47,.50,edge),lip=glint(edge-.446,66.);
    float vent=smoothstep(.58,.62,panel)*step(abs(tile.x),.31)*step(abs(tile.y),.34);
    float rib=smoothstep(.18,.34,abs(fract(uv.y*10.)-.5));
    float inlay=step(.72,panel)*step(.09,tile.x);
    float copper=glint(abs(s)-.162,196.);
    float service=step(.05,abs(s))*(1.-smoothstep(.261,.282,abs(s)));
    float cable=glint(abs(abs(s)-.187)-.009*sin(6.283185*z),191.);
    float panel2=dice(float2(floor(6.*s)+19.*side,floor(fract(z/64.)*128.)));
    float grille=step(.35,panel2)*step(.55,fract(z*40.))*step(.22,tile.x);
    float metalPanel=.012+.041*brushed+.084*panel2;
    metalPanel*=(1.-.88*plate)*(1.-.7*vent*rib);
    metalPanel=(.20+panel)*metalPanel*(1.-.82*grille);
    metalPanel+=lip*(.08+.39*panel)*(.21+.79*inlay)+.013*greeble;
    metalPanel+=.085*copper+.11*cable;
    metalPanel*=1.-.63*service*step(.58,panel2);
    float trunk=min(abs(seam-.094),abs(seam-.077));
    float tubeEdge=abs(abs(s)-.202-.011*sin(6.28318*z));
    float wire=min(tubeEdge,trunk);
    float pipes=smoothstep(.003,.01,wire);
    metalPanel=mix(.012+.69*glint(wire-.003,480.),metalPanel,pipes);
    metalPanel*=.2+.8*smoothstep(.0,.068,seam);
    float sheen=.45+.27*cos(61.*s+side)+.25*sin(153.*s+2.*brushed);
    float3 reflected=mix(led,(aqua+ember)*.43,smoothstep(.13,.5,contact));
    float caustic=glint(dz-.054*sin(7.*s+1.7*m.flow+side)-.033*(greeble-.5),13.);
    float3 wall=(.043+.18*reflected)*metalPanel*(.19+.67*sheen);
    wall+=other*step(.78,panel)*(.34*glint(tile.y-.3,45.)+.12*lip)*step(.21,tile.x);
    wall+=led*glint(seam-.044,260.)*(.07+.25*sheen);
    wall+=led*glint(contact-.11-.02*panel,23.)*metalPanel*1.46;
    wall+=reflected*metalPanel*(.75+1.4*sheen)*caustic;
    wall+=other*(.023+.13*lip)*glint(seam-.131,126.);
    wall*=mix(.58,1.,near);
    // Dark inset cradle, bright tube, paired secondary pilot lights.
    float radius=.012+.004*m.edge+.008*w.y+.004*u.high;
    float cut=smoothstep(.29,.33,abs(s));
    float bolts=glint(abs(s)-.283,140.)+glint(abs(s)-.378,170.);
    wall*=1.-.84*glint(dz,15.);
    wall+=led*(.22*glint(contact-.048,76.)+.20*bolts*glint(dz,11.));
    float power=(.8+.4*voice(u.bands[0])+.29*u.kick+.14*m.draw+.5*pressure(u))*(1.-.4*w.w*cut);
    float3 light=led*brightLine(dz,radius)*power;
    light+=led*glint(dz,103.)*3.4;
    light+=other*brightLine(contact-.067,.005)*(.09+.27*w.z)*cut;
    float bar=glint(wire,185.);
    float stripe=step(.56,fract(z*16.+s*45.))*glint(seam-.126,89.);
    light+=w.w*(ember*(.36*stripe+1.3*glint(seam-.155,490.)*step(.33,abs(dz)))+.092*bar);
    // Fibrous vines catch the passing bands in Tulum. Lounge adds a softer
    // second bounce. Club pilots alternate between the tracks.
    float h=6.2831853*z;
    float vine=abs(s)-.34-.029*sin(.5*h+side)-.035*sin(.25*h+side*4.);
    float fork=abs(vine)-.028*(1.+sin(h*2.+s*7.));
    light+=w.x*(aqua*(glint(vine,196.)+.22*glint(fork,308.))*(.44+.8*glint(dz-.2,9.))
                 +ember*glint(fork,173.)*glint(sin(2.*h+2.*s),4.));
    light+=w.z*other*(.14*glint(fmod(abs(s)*10.,1.)-.5,9.)+.72*glint(seam-.25,145.))*glint(dz+.18,19.);
    light+=w.y*reflected*(.23+.4*sheen)*glint(dz,4.);
    float bFront=glint(length(p-rig.chest.xy)-.12-1.06*fract(u.surface_age*.82),22.);
    light+=u.surface*bFront*(.7*led+other)*(.16+.67*glint(dz,6.)+.31*metalPanel);
    float mist=exp2(-2.5*length(xy))*(.005+.031*w.y);
    float3 c=(wall+light)*vis+mist*(aqua+ember*.38);
    float2 seed=float2((a+2.)*19.,1.5*z);
    float2 grain=floor(seed);
    float rnd=dice(float2(grain.x,round(fract(grain.y/96.)*96.)));
    float2 uvDust=fract(seed)-.5+.25*sin(float2(t+31.*rnd,t*.5+14.*rnd));
    float mote=glint(length(uvDust*float2(1.,.45+.65*w.x)),26.);
    c+=vis*step(.63,rnd)*mote*(1.+2.4*voice(u.bands[6]))*(.13+w.x*ember+w.w*ember*1.7+w.y*.53);
    return c*(.39+.43*near+.018*w.z-.14*w.w);
}

// Intersect an elliptic pressure garment, a rigid plate or a rounded limb.
// The cylinder body and both caps share one tangent frame at each joint.
static inline float flightRoot(float A,float B,float C) {
    float det=B*B-A*C;
    return det>0.?(-B-sqrt(det))/max(.000001,A):50.;
}
__attribute__((noinline)) static FlightHit flightHit(float2 p,float3 rd,constant FlightRig &rig) {
    FlightHit best={40.,-1,float3(0.)};
    for(int j=0;j<int(rig.lens.w);++j) {
        constant FlightPart &obj=rig.part[j];
        if (any(abs(p-obj.bounds.xy)>obj.bounds.zw)) continue;
        int kind=int(obj.center.w);
        float3 origin=-obj.center.xyz;
        float3 o=float3(dot(origin,obj.x.xyz),dot(origin,obj.y.xyz),dot(origin,obj.z.xyz));
        float3 d=float3(dot(rd,obj.x.xyz),dot(rd,obj.y.xyz),dot(rd,obj.z.xyz));
        float t=50.;
        if(kind==11||kind==12||kind==16||kind==17) {
            float3 v=1./select(copysign(float3(.000001),d),d,abs(d)>.000001);
            float3 a=-o*v-abs(v),b=-o*v+abs(v);
            float at=max(a.x,max(a.y,a.z));
            if(at<=min(b.x,min(b.y,b.z)))t=at;
        } else if(kind==9||kind==10||kind==14||kind==4||kind==3) {
            float cut=kind==9||kind==10?.60:kind==14?.71:.50;
            float root=flightRoot(dot(d.xz,d.xz),dot(o.xz,d.xz),dot(o.xz,o.xz)-1.);
            if(abs(o.y+root*d.y)<cut)t=root;
            else {
                float3 v=d;v.y/=1.-cut;
                float3 a=o;a.y=(a.y-cut)/(1.-cut);
                float r1=flightRoot(dot(v,v),dot(v,a),dot(a,a)-1.);
                a.y+=2.*cut/(1.-cut);
                float r2=flightRoot(dot(v,v),dot(v,a),dot(a,a)-1.);
                t=min(r1,r2);
            }
        } else t=flightRoot(dot(d,d),dot(o,d),dot(o,o)-1.);
        if(t>0. && t<best.t)best={t,j,o+t*d};
    }
    return best;
}
static inline float3 rigNormal(float3 u,int kind,constant FlightPart &q) {
    float3 n=u;
    if(kind==11||kind==12||kind==16||kind==17)n=sign(u)*max(abs(u)-.81,0.);
    if(kind==9||kind==10||kind==14||kind==4||kind==3) {
        float cut=kind==9||kind==10?.60:kind==14?.71:.50;
        n.y=(u.y-clamp(u.y,-cut,cut))/((1.-cut)*(1.-cut));
    }
    return normalize(n.x*q.x.xyz+n.y*q.y.xyz+n.z*q.z.xyz+float3(0.,0.,1.e-7));
}
// Lights seen in the visor repeat at the same distance as the shaft.
// The dark centre stays curved, with complete shifted reflections of the gates.
static inline float3 suitLight(float3 v,float3 dir,float3 aqua,float3 ember,
                               FlightHit hit,constant FlightRig &rig,constant VjFrame &u) {
    constant FlightPart &obj=rig.part[hit.id];
    int kind=int(obj.center.w);
    float3 n=rigNormal(v,kind,obj);
    float3 base=float3(.116,.152,.215);
    float2 uv=v.xy;
    float t=rig.clock.x,fall=rig.clock.y;
    float rim=powr(saturate(1.+dot(dir,n)),2.4);
    float ripple=sin(v.y*45.+2.7*sin(v.y*8.+3.4*v.x+v.z)+2.*v.x);
    if(kind==9 || kind==10 || kind==1 || kind==2) {
        float creases=ripple*.17+.12*cos(61.*v.y-8.*v.x+sin(v.z*7.));
        n=normalize(n+normalize(obj.y.xyz)*creases);
    }
    float3 reflection=reflect(dir,n);
    float3 axis=reflection;
    float angle=6.2831853*(.5*fall+.024*v.y);
    float3 key=mix(aqua,ember,.5+.48*sin(angle));
    float3 fill=ember+aqua-key;
    float3 sideLight=mix(aqua,ember,smoothstep(-.47,.45,n.x+.26*sin(angle)));
    float gleam=glint(axis.y+.23*sin(angle+1.4*axis.x)+.22*u.mid,8.);
    float direct=.68+.32*cos(angle);
    float matte=.13,lit=0.,suitPaint=0.,seal=0.;
    float ring=abs(v.y);
    float2 cloth=float2(v.x+v.z*.26,v.y);
    float curve=sin(43.*cloth.y+1.2*sin(5.*cloth.x+11.*v.y)+.42*cos(5.*v.z+8.*v.x));
    float folds=.73+.21*curve+.06*sin(v.x*33.+v.z*37.);
    if(kind==6) {
        float2 eye=axis.xy/(.81+max(0.,axis.z));
        float2 h=rot2(.06*sin(t)+.16*sin(rig.chest.z))*eye;
        h.x-=.043*sin(t*.66);h.y+=.054*sin(.8*t);
        float r=squareShaft(h,.72);
        float3 glass=float3(.0003,.001,.003)+aqua*.004*gleam;
        for(int j=0;j<3;j++) {
            float k=floor(.5*fall)+float(j);
            float z=2.*k-fall;
            float wide=.57/(2.2+z);
            float3 dye=paint(8.*fract(.125*k),u);
            float d=abs(r-wide);
            float a=smoothstep(-2.,-.78,z)*(1.-smoothstep(2.,4.,z));
            glass+=dye*(.46*brightLine(d,.012)+.09*glint(d,12.))*a;
        }
        float3 smudge=(.03+.052*voice(u.bands[4]))*fill*glint(reflection.y-.49,9.);
        float contour=length(v.xy*float2(.93,1.02));
        glass+=smudge*.24+key*(.18*rim+.08*glint(contour-.87,30.));
        float pane=glint(abs(v.x+.37-.18*v.y*v.y)-.065,63.)*smoothstep(-.34,.05,v.y);
        glass+=(.17+aqua*.53)*pane;
        float eyebrow=glint(v.y-.65+.34*v.x*v.x,61.);
        glass+=eyebrow*(.42+.8*ember)*smoothstep(.19,.43,abs(v.x));
        glass+=aqua*glint(contour-.78,35.)*.15;
        glass+=.49*sideLight*glint(abs(reflection.x)-.83,26.)*glint(reflection.y-.08,1.5);
        glass+=.35*glint(reflection.y-.81,31.)*glint(reflection.x+.25,6.);
        glass*=1.-.72*smoothstep(.84,.95,contour);
        return max(float3(.002),glass+(.12+1.3*key)*glint(contour-.923,95.));
    }
    if(kind==1) {
        base*=.69*folds;
        seal=smoothstep(.0,.075,abs(v.x)-.70+.23*abs(v.y));
        lit=.42*glint(abs(v.x)-.654,56.);
        matte=.35;
    } else if(kind==2) {
        float ridges=sin(v.y*23.-2.*v.x*v.x);
        base*=.23+.24*smoothstep(-.9,.4,ridges);
        seal=glint(v.x,39.);
        suitPaint=glint(abs(v.x)-.52,41.);
    } else if(kind==3||kind==4) {
        float teeth=step(.03,sin((v.x-v.z)*21.));
        base*=.12+.19*teeth+.47*glint(ring-.51,44.);
        lit=kind==3?glint(v.y+.22,31.)*.75:glint(v.y-.36,35.)*.32;
        suitPaint=step(ring,.13);
        matte=.78;
    } else if(kind==5) {
        seal=glint(v.z-.12,30.)+glint(abs(v.x)-.54,73.)*.75;
        lit=.26*glint(abs(v.x)-.49,86.)+.7*glint(v.z-.33,66.);
        base*=.68+.37*v.y;
        matte=.61;
    } else if(kind==7) {
        float r=length(v.yz);
        base*=.19+.31*step(.38,r);
        lit=1.1*glint(r-.56,29.)+.29*glint(r,.74);
        suitPaint=glint(r-.88,14.);
    } else if(kind==8) {
        base*=.56+.53*smoothstep(-.24,.36,v.z);
        seal=glint(v.y+.45,42.)+glint(abs(v.x)-.63,31.);
        lit=glint(v.y-.18,27.)*smoothstep(.07,.26,abs(v.x));
        suitPaint=glint(v.y-.02,12.);
        matte=.53;
    } else if(kind==9||kind==10||kind==14) {
        float ribs=sin(v.y*33.+.8*v.z);
        float plate=1.-smoothstep(.45,.54,abs(v.y+.08));
        base*=mix(folds*.57,.57+.32*glint(v.x,2.),plate);
        base*=.51+.49*smoothstep(-1.,-.18,ribs);
        float strap=abs(ring-.54);
        seal=step(strap,.079)+.68*glint(v.x-.64,45.);
        suitPaint=glint(v.y-.31,13.)*step(.06,v.z);
        lit=.39*glint(strap-.079,52.)+.19*glint(v.x+.47,51.);
        if(kind==14){base*=.27;lit*=.15;}
    } else if(kind==11||kind==12) {
        float outer=cap(uv);
        float hose=abs(abs(v.x)-.75);
        base*=.27+.46*step(.77,outer);
        base+=glint(outer-.91,36.)*.14;
        lit=.50*glint(hose,25.)+.43*glint(outer-.93,43.);
        float display=max(abs(v.x+.19),abs(v.y-.24)*1.65);
        seal=step(display,.43);
        lit+=.51*glint(display-.36,40.);
        lit+=.9*step(display,.28)*step(.01,sin(v.y*43.));
        float socket=length(uv-float2(.39,-.37));
        suitPaint=glint(socket-.20,15.);
        lit+=1.65*glint(socket-.115,39.);
        lit+=1.9*glint(v.y+.44,45.)*step(-.6,v.x)*step(v.x,.03)*step(.5,fract(v.x*7.));
        matte=.62;
    } else if(kind==17) {
        seal=step(.39,abs(v.x))+.7*step(.58,abs(v.y));
        lit=.42*glint(v.y-.32,47.)+.63*glint(v.x,14.)*glint(v.y+.31,9.);
        base*=.52;
    } else if(kind==13||kind==15) {
        base*=.61*folds;
        seal=step(abs(v.y+.13),.11);
        lit=glint(v.y+.33,25.)*.56;
        suitPaint=.7*glint(abs(v.x)-.58,28.);
    } else {
        base*=.06+.15*step(0.,sin(21.*v.z+abs(v.x)*1.6));
        lit=glint(v.z-.67,34.)*.41;
    }
    float3 keydir=normalize(float3(-.64,.74,.62+.38*sin(angle)));
    float nl=saturate(dot(n,keydir));
    float fresnel=powr(saturate(1.+dot(n,dir)),1.55);
    float3 fabric=mix(base,.035+ember*.55,saturate(suitPaint))*(1.-.9*saturate(seal));
    float3 c=fabric*(.034+.58*nl+.17*(.25+fill)*max(0.,dot(n,-keydir)));
    c+=fabric*(.17*aqua*saturate(n.x)+.11*ember*saturate(-n.x));
    float ao=kind==1||kind==9||kind==10?1.-.82*smoothstep(.58,.91,ring):1.;
    float narrow=glint(abs(reflection.x)-.68-.16*sin(angle),29.);
    float bead=glint(axis.y+.4*sin(angle+.28*axis.x),19.);
    c+=key*(.016*gleam+.24*bead)*(.21+matte);
    c+=narrow*(.066+.34*matte)*fill;
    c*=ao;
    c+=sideLight*fresnel*fresnel*(1.7+2.8*direct);
    c+=.03*fill*fresnel;
    c+=powr(saturate(dot(reflection,keydir)),27.)*(.22+key)*(.55+matte);
    c+=lit*(.11+1.26*key)*(.47+1.35*u.high+.64*voice(u.bands[7]));
    if(kind==1||kind==9||kind==10||kind==15) {
        float strap=glint(abs(v.x)-.49,64.);
        float patch=step(.61,abs(v.x))*step(abs(v.y),.29);
        float zip=step(.91,abs(v.x))*step(.5,fract(v.y*16.));
        float badge=glint(abs(v.y-.06)-.18,54.)+.41*glint(v.y-.04,46.);
        c*=1.-.73*patch;
        c+=.32*ember*patch*badge+.043*zip+.06*strap;
        float line=step(.12,v.z)*glint(abs(v.x+.045*sin(6.*v.y))-.321,79.);
        c+=key*line*(.12+.26*glint(v.y-.07,8.));
    }
    if(kind==8) {
        float width=abs(v.x)*.78+abs(v.y-.06);
        c=mix(c,.018+.035*fill,smoothstep(.64,.8,width)*.74);
        c+=aqua*.59*glint(width-.665,37.)*step(.02,v.z);
    }
    return max(c,float3(.0001));
}

// Project the four extremities from the very same anchors used by the limbs.
// A segmented electric filament and its fork ride a softer short wake.
static inline float3 chargeArc(float2 p,float4 tip,float ix,float3 tint,float t,
                               float x,float release,float roll) {
    float2 d=p-tip.xy;
    // Return to the unmodified roll path beyond the contact arc.
    // Fade X before calculating length, which also drives branch phase.
    x*=1.-smoothstep(.084,.117,length(d));
    float len=.043+.117*x+.16*release+.065*roll;
    if (dot(d,d)>(len+.079)*(len+.079))return float3(0.);
    float2 axis=normalize(tip.zw+float2(.09,.48+.39*release));
    float2 uv=float2(dot(d,axis),dot(d,float2(-axis.y,axis.x)));
    float lane=saturate(uv.x/len);
    float index=floor(14.*t)+17.*ix;
    float xx=lane*9.;
    float j=mix(dice(float2(floor(xx),index)),dice(float2(floor(xx)+1.,index)),fract(xx));
    float wave=sin(lane*7.+t*7.+ix*16.);
    float path=uv.y-.014*wave*lane;
    float dart=path-.039*(j-.5)*(.25+.75*lane);
    float branch=abs(dart+.11*(lane-.38)*sin(ix+3.6))+.032*max(0.,.38-lane);
    float falloff=smoothstep(-.01,.006,uv.x)*(1.-lane);
    float arc=brightLine(dart,.0018)+.52*brightLine(branch,.0011)*step(.24,lane);
    float dust=glint(path,77.)*(.34+.35*sin(51.*lane+9.*ix+7.*t));
    float wick=glint(length(d),63.);
    float energy=x+.46*roll;
    return tint*(energy*(arc*falloff+2.*wick)+(.22*x+.86*release)*(1.5*glint(path,92.)+dust)*falloff
                 +.75*release*wick);
}
__attribute__((noinline)) static Room freefall(float2 p,Motion m,float4 w,constant VjFrame &u,
                                                constant FlightRig &rig) {
    p.y=-p.y;
    float3 aqua=paint(1.,u),ember=paint(0.,u);
    float2 coord=p-rig.lens.yz;
    float3 rd=float3(coord/rig.lens.x,-1.);
    FlightHit hit=flightHit(p,rd,rig);
    float3 c;
    float2 point=p-rig.chest.xy;
    float dist=length(point);
    float high=voice(u.bands[5]);
    if(hit.id>=0) {
        c=suitLight(hit.uvw,normalize(rd),aqua,ember,hit,rig,u);
        float pulse=glint(dist-.51*fract(1.23*u.surface_age),37.);
        c+=u.surface*pulse*(.4+aqua*1.52+ember*.21);
        float sweep=sin(p.y*12.+rig.clock.x*2.+.92*m.flow+u.mid*.77);
        c+=.002*(aqua+ember)*sweep*sweep*(1.+m.flex+high);
        c+=u.coat*(.32+.27*cos(17.*p.x+11.*p.y-9.*u.coat_age+float3(0.,2.1,4.2)))*(.7+sweep*sweep);
        c*=.75+.18*m.body+.26*high+.44*pressure(u)+.09*m.draw;
    } else {
        c=flightWall(p,aqua,ember,w,m,u,rig);
        c*=1.-.47*exp2(-12.*dot(coord,coord));
        float trail=glint(abs(coord.x+.047*sin(16.*coord.y+rig.clock.x*4.))-.113,22.);
        c+=rig.clock.z*trail*smoothstep(-.03,.23,coord.y)*aqua*.78;
    }
    float sparks=voice(u.bands[6]);
    float3 rays=0.;
    float wake=rig.clock.z+.54*pressure(u);
    if(u.particle_accent+wake+m.draw>0.) {
        for(int j=0;j<4;j++)rays+=chargeArc(p,rig.tip[j],float(j),j%2?aqua:ember,rig.clock.x,
                                        u.particle_accent,wake,m.draw);
    }
    c+=rays*(1.+.83*sparks);
    c*=.92+.14*sqrt(u.intensity)+.11*voice(u.bands[4])+.075*voice(u.bands[7])+.16*energy_trigger(u);
    c+=.0021*glint(dist,4.)*(aqua+ember)*(m.body+high);
    return {max(c,0.),hit.id>=0?hit.t:9.,min(3.,length(c)*.31),.12*high,float2(dist,.18*point.y)};
}

// One scene pass. Compile the neutral path without any of
// the pressure-only calculations, even while B, X or Y is held.
template<bool Pressure, int Group = -1, int Peer = -1, bool Neon = false, bool Fall = false>
static inline float4 scene_color(FullscreenOut in, constant VjFrame &u,
                                 texture2d<float, access::sample> prev_hdr,
                                 constant FlightRig *rig = nullptr) {
    constexpr bool Strike = Neon || Group >= 0;
    constexpr bool OnlyNeon = Neon && Group < 0;
    constexpr bool Solo = Peer < 0;
    // Morph pipelines handle both trigger states in one binary.
    bool pressed = Pressure && ((Solo && !Neon) || has_pressure(u));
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
    float2 level = rot2(u.hand_roll)*uv;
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
    bool firstMoves = Neon ? u.scene_a < 12u : int(u.scene_a & 3u) == Group;
    uint moving = firstMoves ? u.scene_a : u.scene_b;
    uint other = firstMoves ? u.scene_b : u.scene_a;
    float t = 0.34;
    float glow = 0.0;
    float wire = 0.0;
    float depth = 0.0;
    float weight = 0.0;
    float transmission = 1.0;
    for (int i = 0; !OnlyNeon && i < 48; i++) {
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
    float3 current = OnlyNeon ? float3(0.) : light_surface<Strike>(ro + ray * depth, lens, w, depth, glow, wire, hit, low, high, u);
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
        current += eclipse * palette(polar_angle(axis.xy)*.15915494, u) * exp2(-abs(limb) * 26.0) * (0.22 + low + high);
        if (Strike) {
            float2 along = axis.xy*dot(center,axis) - center.xy;
            float split = motion.pose.y + .38*motion.pose.w;
            float edge = dot(along, float2(.93 - .45*split, .34 + .81*split));
            float crescent = smoothstep(.35,1.15,abs(edge));
            current += eclipse * split * crescent * exp2(-abs(limb)*8.)
                     * palette(polar_angle(axis.xy)*.15915494+.333,u);
            umbra = eclipse * (1.-smoothstep(-.46,-.025,limb))
                  * saturate(2.35*pressure(u)) * (1.-.26*foreground);
        }
    }

    // Concentrate existing light along the view axis while held. On release
    // the bass fills forms and the treble catches their sharp edges.
    float focus = exp2(-dot(uv, uv) * 10.0);
    current *= 1.0 + gather * (1.25 * focus - 0.54) + punch * (0.38 + 0.32 * bass);
    current += palette(.21*depth+.167,u) * (wire * high * punch * 0.21 + gather * focus * (0.055 + 0.48 * glow));

    // Pull the wings of a charged scene into shadow. The release catches
    // the existing surfaces through depth, leaving the empty regions dark.
    float load = smoothstep(0.42, 1.0, gather);
    current *= 1.0 - load * (0.25 - 0.145 * focus);
    float front = exp2(-0.22 * abs(depth - (7.5 - 14.0 * u.drop_age)));
    float side = exp2(-9.0 * abs(lens.x + 0.48 - 4.6 * u.drop_age));
    float light = (push.x + punch * u.drop_reveal) * front + push.y * side * 1.7;
    current += palette(.13*depth+.19,u) * (wire + 0.56 * glow)
             * (0.36 * punch * punch + light * 0.85);
    float coverage=0., exposed=1., skyWeight=0.;
    float2 path=0.;
    if (Neon) {
        // Blend completed surfaces in linear light. A mixed transition
        // marches its one classic endpoint once, even during a release.
        coverage=OnlyNeon ? 1. : (firstMoves ? u.scene_morph : 1.-u.scene_morph);
        float aperture=1.+.04*voice(u.bands[0])+.031*motion.body+.041*u.kick
                       -.068*u.squeeze-.054*gather+.084*punch+.056*push.x+.07*punch*u.drop_reveal;
        aperture*=1.-.23*u.gravity+.13*energy_trigger(u)*(1.-u.gravity)+.12*u.rebound+.08*u.pump;
        float2 q=level/(max(.52,aperture)*clamp(u.zoom,.65,1.80))
                +float2(.119*u.cam_x+.145*push.y,.096*u.cam_y);
        uint firstRoom=OnlyNeon ? u.scene_a : other;
        Room room;
        if (Fall && firstRoom==22u) room=freefall(uv,motion,w,u,*rig);
        else room=room_at(firstRoom,q,motion,w,u);
        if (OnlyNeon && u.scene_a!=u.scene_b && u.scene_morph>0.) {
            Room next;
            if (Fall && u.scene_b==22u) next=freefall(uv,motion,w,u,*rig);
            else next=room_at(u.scene_b,q,motion,w,u);
            room=join_room(room,next,u.scene_morph);
        }
        if (!OnlyNeon) {
            Room classic={current,depth,glow,wire,contour(moving,lens,depth)};
            room=join_room(classic,room,coverage);
        }
        current=room.light;
        depth=room.depth;
        wire=room.wire;
        glow=room.glow;
        path=room.path;
        exposed=1.-room.hardware;
        skyWeight=room.skyWeight;
        lens=mix(lens,q,coverage);
        pinchLight*=1.-coverage;
    }
    if (u.burst_palette != 0u && u.drop_age < 0.82) {
        // Replace the pigment along a rippling front without changing the
        // palette morph or applying a second palette step.
        float distance = length(lens) + 0.022 * depth + 0.035 * sin(7.0 * lens.y + depth);
        float band = 1.0 - smoothstep(0.02, 0.31, abs(distance - 1.60 * u.drop_age));
        float3 pigment = palette_single(depth * 0.065 - u.drop_age, u.burst_palette - 1u);
        float level = max(current.x, max(current.y, current.z));
        current = mix(current, pigment * (level + 0.26 * glow), band * 0.90 * u.drop_scale * exposed);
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
        float3 surf = palette(depth*.114+.25*drift,u);
        float3 light = surf * (.63*sheet + .47*flare) + (.65+.62*surf)*filament;
        float level = .57 + .38*glow + .47*wire + .32*gather;
        current *= 1.0 - .63 * pinchLight * smoothstep(.01,.15,d);
        current += falloff * pinchLight * level * light;
    }
    if (u.surface + u.coat > 0.0)
        current = play_surface<Pressure, Neon>(current, lens, depth, glow, wire, path, exposed, u);
    current *= 1.0 - u.squeeze * (0.35 - 0.45 * focus);
    if (pressed) current = pressure_light(current,uv,depth,glow,wire,u);
    // Place the atmosphere in shadow. A hot lamp keeps its own gel in every room.
    float levelMood = max(current.r, max(current.g, current.b));
    float shade = 1.-smoothstep(.025,.31,levelMood);
    float3 moodShadow = u.mood_weights[0]*float3(.012,.155,.084)
               + u.mood_weights[2]*float3(.151,.030,.109)
               + u.mood_weights[3]*float3(.026,.060,.190)
               + u.mood_weights[4]*float3(.200,.018,.009);
    if (u.mood_weights[1] > 0.) {
        float swell = lens.y + .044*sin(5.2*lens.x+.65*u.time_sec+.27*depth);
        float horizon = exp2(-6.*abs(swell));
        moodShadow += u.mood_weights[1]*mix(float3(.006,.151,.21),float3(.39,.128,.018),horizon);
    }
    current = current*(1. + .08*w.z - shade*(.12 + .22*w.w)) + levelMood*shade*moodShadow;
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
    if (Neon) hold*=1.-(.62-.22*w.y+.09*w.w)*coverage;
    hold *= 1.-.25*smoothstep(.22,1.54,levelMood);
    hold = pow(clamp(hold, 0.08, 0.93), 60.0 * dt);
    hold *= 1.0 - .70 * max(max(u.surface, u.coat), u.squeeze);
    // Fast pursuit in the machine room. Keep separate silhouettes out of
    // the history, including pixels just vacated by a swinging weight.
    if (Neon) {
        float machine=mix(float(u.scene_a>=17u && u.scene_a<=21u && u.scene_a!=18u),float(u.scene_b>=17u && u.scene_b<=21u && u.scene_b!=18u),u.scene_morph);
        hold*=1.-.92*machine;
    }
    float3 blended = mix(current, prev, hold) + current * (0.075 * hold);
    if (u.particle_accent > 0.) {
        float3 lit = x_lighting<Strike>(blended,ro,ray,uv,depth,glow,wire,hold,u);
        if (pressed) {
            float pool = exp2(-dot(uv, uv) * 11.);
            float focus = u.gravity*(1.-pool)*.78;
            lit = mix(lit,blended,focus) + max(lit-blended,0.) * (1.14*pool*u.gravity+.24*energy_trigger(u));
        }
        // Add the rail pass after history and grading. Adding a lamp can
        // never attenuate an existing channel or change persistence.
        if (Neon) {
            float corridorLight = mix(float(u.scene_a==12u),float(u.scene_b==12u),u.scene_morph);
            if (corridorLight>0.) {
                float track = path.x + .62*u.time_sec;
                float streak = exp2(-5.*abs(fract(track)-.5));
                float rail = exp2(-9.*abs(abs(path.y)-.80));
                float mask = saturate(.52*wire+.65*rail)*smoothstep(.54,.89,streak);
                lit += corridorLight * u.particle_accent * (.09+paint(3.,u)) * streak * mask;
            }
        }
        blended = lit;
    }
    if (Strike) blended *= 1. - .98*umbra;
    // The material gain, echoes, compression, charge and persistence all
    // belong to the foreground. Carry sky coverage into the display pass
    // in alpha, leaving the particle pass free to add foreground sparks.
    if (Neon && skyWeight>0.) {
        float3 firmament=fixed_sky(level,u);
        float tide=mix(float(u.scene_a==18u),float(u.scene_b==18u),u.scene_morph);
        // The transition partner is already weighted in join_room.
        float fade=smoothstep(0.,.33,gate);
        return float4(blended*gate*(1.-skyWeight*tide)+firmament*(fade*skyWeight),1.-skyWeight);
    }
    return float4(blended * gate, 1.-skyWeight);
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
VJ_SCENE(neon_fs, true, -1, -1, true)
VJ_SCENE(neon0_fs, true, 0, -1, true)
VJ_SCENE(neon1_fs, true, 1, -1, true)
VJ_SCENE(neon2_fs, true, 2, -1, true)
VJ_SCENE(neon3_fs, true, 3, -1, true)
#undef VJ_SCENE
#define FLIGHT_SCENE(name, group) \
    fragment float4 name(FullscreenOut in [[stage_in]], constant VjFrame &u [[buffer(0)]], \
                         texture2d<float, access::sample> prev_hdr [[texture(0)]], \
                         constant FlightRig &rig [[buffer(2)]]) { \
        return scene_color<true,group,-1,true,true>(in, u, prev_hdr, &rig); \
    }
FLIGHT_SCENE(fall_fs, -1)
FLIGHT_SCENE(fall0_fs, 0)
FLIGHT_SCENE(fall1_fs, 1)
FLIGHT_SCENE(fall2_fs, 2)
FLIGHT_SCENE(fall3_fs, 3)
#undef FLIGHT_SCENE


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
    float3 light = paint(float(role),u);
    float3 tinted = mix(light, base_col, .76);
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
    out.alpha *= 1.-.83*mix(float(u.scene_a>=12u),float(u.scene_b>=12u),u.scene_morph);
    // Route only the new worlds' spray away from the contact, the
    // negative space inside the suspended road and the reflecting pool.
    float clear=mix(float(u.scene_a==17u || u.scene_a==20u || u.scene_a==21u),
                    float(u.scene_b==17u || u.scene_b==20u || u.scene_b==21u),u.scene_morph);
    float core=1.-smoothstep(.20,1.24,length(ndc*float2(1.26,1.)));
    out.alpha*=1.-clear*(.24+.62*core);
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
        float custom=mix(float(u.scene_a>=17u && u.scene_a<=21u),float(u.scene_b>=17u && u.scene_b<=21u),u.scene_morph);
        float source=mix(.17*ndc.x,.11*float(role)+.07*seed,custom);
        float3 pigment = film_dye(.54+source+.14*u.coat_age, u);
        out.color = mix(out.color, pigment * length(out.color), u.coat*(.82-.38*custom));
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
    float surface = u.scene_a==18u || u.scene_b==18u ? saturate(hdr.sample(lin,uv).a) : 1.;
    float ca = surface * (0.00012 + u.chromatic * 0.0014 + punch * 0.0013) * dist * ca_mul;
    float2 dir = (dist > 0.0001) ? (from_center / dist) : float2(0.0);

    float r = hdr.sample(lin, uv + dir * ca).r;
    float g = hdr.sample(lin, uv + (fx_warp == 2u ? float2(-dir.y, dir.x) * ca * 0.55 : float2(0.0))).g;
    float b = hdr.sample(lin, uv - dir * ca).b;
    float3 col = float3(r, g, b);
    if ((u.scene_a==18u || u.scene_b==18u) && surface>0. && uv.y<.56) {
        float2 cell=1./float2(u.width,u.height);
        float4 lhs=hdr.sample(lin,uv-float2(cell.x,0.));
        float4 rhs=hdr.sample(lin,uv+float2(cell.x,0.));
        float4 top=hdr.sample(lin,uv-float2(0.,cell.y));
        float4 bottom=hdr.sample(lin,uv+float2(0.,cell.y));
        float open=1.-saturate(min(min(lhs.a,rhs.a),min(top.a,bottom.a)));
        float3 support=(lhs.rgb+rhs.rgb+top.rgb+bottom.rgb)*.25;
        float3 rim=min(col,.010+1.42*support);
        col=mix(col,.56*rim+.44*support,open);
    }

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
        float3 edge = sqrt(gx * gx + gy * gy) * (1.85 + surface * (u.high * 0.8 + u.snare * 0.9));
        col = col * 0.35 + edge;
    }

    // Bloom follows the scene's highlights. RT can also lift a quiet line.
    float rt = clamp(u.bloom_gain, 1.0, 2.0);
    float drive = smoothstep(0.12, 0.88, max(u.kick, u.bass * 0.85 + u.drop_flash));
    drive = surface * max(drive, (rt - 1.0) * 0.31);
    if (drive > 0.01) {
        float radius = (1.5 + 2.5 * drive + 4.0 * w.y + punch * (3.0 + 4.5 * w.y)) * max(0.5, u.height / 1080.0);
        float3 bloom = float3(0.0);
        for (int i = 0; i < 8; i++) {
            float ang = float(i) * 0.78539816;
            float2 off = float2(cos(ang), sin(ang)) * texel * radius * ((i & 1) ? 1.0 : 0.5);
            float3 s = hdr.sample(lin, uv + off).rgb;
            bloom += s * smoothstep(.64, 2.2, max(s.r, max(s.g, s.b)));
        }
        // Midtones keep their edge detail through repeated RT pumps.
        rt = 1. - (rt-1.)*.28;
        col += bloom * (drive * rt * (.013 + .009*w.y - .005*w.w + .008*punch));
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
