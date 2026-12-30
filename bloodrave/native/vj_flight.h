#ifndef BLOODRAVE_FLIGHT_H
#define BLOODRAVE_FLIGHT_H
// Local renderer state. No change to VjFrame, the audio clock or the recorder.
// All positions use metres in a right-handed tracking camera (+Z toward lens).
#include "vj_abi.h"
#include <simd/simd.h>
#include <math.h>
#include <assert.h>

typedef simd_float3 F3;
typedef simd_float4 F4;
typedef struct { F4 center,x,y,z,bounds; } FlightPart;
typedef struct {
    F4 clock;      // time, distance, dive, charge + roll
    F4 lens;       // perspective, horizontal and vertical bias, part count
    F4 chest;      // xy, orbit, speed
    F4 tip[4];     // glove and sole endpoints + projected trail directions
    FlightPart part[48];
} FlightRig;
_Static_assert(sizeof(FlightRig)==3952,"Keep below Metal's inline argument limit");
typedef struct {
    float stamp, t, fall, velocity, dive, target, tuck, lag, arm, weight, turn, lean, lensHit, pitchDive;
} FlightState;

static inline float fsat(float v) { return fminf(1,fmaxf(0,v)); }
static inline float fease(float v) { float k=fsat(v);return k*k*(3-2*k); }
static inline float chasef(float v,float to,float dt,float k) {return v+(to-v)*(1-expf(-k*dt));}
static inline F3 fv(float x,float y,float z){return (F3){x,y,z};}
static inline F3 unit3(F3 a){return a*simd_rsqrt(fmaxf(.000001f,simd_dot(a,a)));}
static inline F3 fbody(F3 p,float pitch,float bank,float orbit) {
    float c=cosf(pitch),s=sinf(pitch);
    p=fv(p.x,c*p.y-s*p.z,s*p.y+c*p.z);
    c=cosf(bank);s=sinf(bank);
    p=fv(c*p.x-s*p.y,s*p.x+c*p.y,p.z);
    c=cosf(orbit);s=sinf(orbit);
    return fv(c*p.x+s*p.z,p.y,c*p.z-s*p.x);
}
// Y follows the bone. X and Z follow its local right and forward axes.
static inline int fpart(FlightRig *r,int kind,F3 center,F3 up,F3 front,float x,float y,float z) {
    int id=(int)r->lens.w++;
    assert(id<48);
    F3 b=unit3(up),a=unit3(simd_cross(b,front)),c=simd_cross(a,b);
    FlightPart *q=&r->part[id];
    q->center=(F4){center.x,center.y,center.z,(float)kind};
    q->x=(F4){a.x/x,a.y/x,a.z/x,x};
    q->y=(F4){b.x/y,b.y/y,b.z/y,y};
    q->z=(F4){c.x/z,c.y/z,c.z/z,z};
    return id;
}
static inline void fbone(FlightRig *r,int kind,F3 a,F3 b,F3 front,float x,float z,float overhang) {
    fpart(r,kind,(a+b)*.5f,a-b,front,x,.5f*simd_length(a-b)+overhang,z);
}
static inline FlightRig flight_pose_at_rate(FlightState *s,const VjFrame *f,float auto_rate) {
    FlightRig r={0};
    float dt=fminf(.08f,fmaxf(.001f,f->dt_sec));
    // Clock zero is a stationary pose for the isolated lighting fixtures.
    bool still=f->clock_sec<=0;
    if(still || f->clock_sec<=s->stamp || f->clock_sec-s->stamp>.5f) *s=(FlightState){0};
    float draw=(float)(f->fx_flags>>24)/255.f;
    float roll=f->audio_source==2?0.f:fsat(f->buildup*1.4f);
    float hit=fsat(.625f*f->drop_flash);
    float g=fsat(f->gravity),rt=fsat(f->bloom_gain-1.f);
    float tempo=.94f*f->mood_weights[0]+.81f*f->mood_weights[1]+.68f*f->mood_weights[2]+1.29f*f->mood_weights[3]+1.10f*f->mood_weights[4];
    float speed=(.12f+.88f*(1-g)*(1-g))*(1.f+rt*.87f);
    float rate=(.84f+f->bass*.41f+f->kick*.31f+f->bands[0]*.19f)*tempo*(1.10f + .88f*(fmaxf(.4f,f->intensity)-1.f));
    // Only modulate descent. The dive, echo and limb response use real time.
    rate*=fminf(1.28f,fmaxf(.60f,auto_rate));
    float pull=fsat(.60f*roll+draw+.14f*f->squeeze);
    // Only a real charge exceeds tap strength. A second strike cannot rewind
    // a dive in progress. Retain a short extension through the smaller echo.
    if(f->drop_age<=.00001f && f->drop_flash>1.f)
        s->target=fmaxf(s->target,fease((f->drop_flash-1.f)/.52f));
    if(still) {
        s->t=.03f; s->fall=.23f; s->dive=fease((f->drop_flash-1.f)/.52f);
        s->tuck=s->lag=pull;
    } else {
        s->t+=dt*(.88f+.12f*tempo)*(.43f+.57f*speed);
        s->tuck=chasef(s->tuck,pull,dt,12.f);
        s->lag=chasef(s->lag,s->tuck,dt,8.f);
        s->dive=chasef(s->dive,s->target,dt,s->target>s->dive?19.f:9.f);
        s->target*=expf(-dt*3.9f);
        s->velocity=chasef(s->velocity,speed*(rate*(1-.54f*s->tuck)+3.1f*hit+14.f*s->dive),dt,18.f);
        s->fall+=dt*s->velocity;
        if(s->fall>=64.f)s->fall-=64.f;
        s->arm=chasef(s->arm,s->dive,dt,11.f);
        s->weight=chasef(s->weight,s->dive,dt,7.f);
    }
    s->stamp=f->clock_sec;
    s->turn=chasef(s->turn,f->cam_x,dt,6.f);
    float t=s->t,fold=s->tuck,lag=s->lag,dive=fsat(s->dive*1.52f);
    float arm=still?dive:fsat(s->arm*1.77f),leg=still?dive:fsat(s->weight*1.86f);
    float drift=t*.449f;
    // Light and descent thrust respond on this frame. Carry the lateral
    // impulse and the lens through a retap instead of replacing the pose.
    // The upper body catches up with the dive before the limbs extend.
    float lean=hit*fminf(f->drop_direction,0.f);
    s->lean=still?lean:chasef(s->lean,lean,dt,12.f);
    s->lensHit=still?hit:chasef(s->lensHit,hit,dt,28.f);
    s->pitchDive=still?dive:chasef(s->pitchDive,dive,dt,19.f);
    float bank=.76f-drift-.52f*sinf(drift*1.6f)-.34f*f->cam_x+.14f*s->turn+.26f*s->lean;
    float pitch=(.12f+.70f*sinf(drift*1.54f)-.27f*fold)*(1-.86f*s->pitchDive)+.42f*s->pitchDive;
    float orbit=f->hand_roll+.60f*sinf(drift*.88f)+.18f*sinf(t*1.22f);
    F3 x=fbody(fv(1,0,0),pitch,bank,orbit),y=fbody(fv(0,1,0),pitch,bank,orbit),z=simd_cross(x,y);
    // One chain runs from pelvis to helmet. A second slightly delayed
    // spinal frame keeps the hips and feet behind the shoulders.
    F3 hy=fbody(fv(0,1,0),pitch+.13f*sinf(t*1.72f)+.21f*lag,bank+.12f*sinf(t*1.47f),orbit);
    F3 hz=unit3(simd_cross(x,hy)),hx=simd_cross(hy,hz);
    F3 hip=-hy*.115f,waist=hip+.177f*hy,chest=waist+y*.191f,neck=chest+y*.184f;
    F3 headY=unit3(y+z*(.16f*fold-.16f*dive)+x*.08f*sinf(t*1.4f));
    F3 face=unit3(z+x*(.165f*sinf(t*.79f)));
    F3 head=neck+.149f*headY;
    // Tank, pressure bladder, waist coupler and layered upper armour.
    fpart(&r,11,chest-y*.097f-z*.139f,y,z,.194,.278,.088);
    fpart(&r,1,hip+hy*.038f,hy,hz,.189,.151,.133);
    fpart(&r,2,waist,hy,hz,.168,.157,.129);
    fpart(&r,3,hip+hy*.115f,hy,hz,.199,.050,.147);
    fpart(&r,1,chest,y,z,.232,.211,.149);
    fpart(&r,12,chest+z*.125f-y*.016f,y,z,.135,.108,.042);
    fpart(&r,4,neck-y*.027f,y,z,.181,.058,.164);
    fpart(&r,5,head,headY,face,.171,.182,.176);
    fpart(&r,6,head+face*.071f,headY,face,.159,.146,.158);
    F3 tips[4],hints[4];
    for(int h=0;h<2;h++) {
        float a=h?1.f:-1.f;
        fpart(&r,7,head+x*.163f*a,headY,face,.026,.076,.071);
        F3 shoulder=chest+x*(a*.213f)+y*.087f;
        // Shoulder elevation and elbow flexion are independent. Both
        // elbows bend toward the front. Pressure draws the hands toward the chest.
        float elevation=-.34f+a*.29f*cosf(t*1.19f)+.28f*sinf(t*1.52f+a*.51f);
        elevation+=(.52f*expf(-.72f*t))*a;
        elevation+=( -1.30f-elevation)*arm;
        elevation+=(-1.12f-elevation)*fold*.88f;
        float forward=.18f+.22f*sinf(t*1.61f+a)+.22f*fold;
        F3 reach=unit3((x*(a*cosf(elevation))+y*sinf(elevation))*cosf(forward)+z*sinf(forward));
        F3 elbow=shoulder+reach*.301f;
        float bend=.27f+.25f*(1+cosf(t*1.82f+a*1.7f))+.97f*lag-.19f*arm;
        F3 hinge=unit3(z-reach*simd_dot(reach,z)+.13f*y);
        F3 fore=unit3(reach*cosf(bend)+hinge*sinf(bend));
        F3 wrist=elbow+.26f*fore;
        F3 palm=wrist+.072f*fore;
        F3 across=unit3(simd_cross(fore,simd_cross(reach,hinge)));
        F3 finger=unit3(fore+.12f*across);
        F3 fwd=unit3(simd_cross(reach,hinge));
        fpart(&r,8,shoulder,y,z,.108,.112,.110);
        fbone(&r,9,shoulder,elbow,fwd,.082,.082,.044);
        fpart(&r,4,elbow,fore,fwd,.081,.078,.081);
        fbone(&r,10,elbow,wrist,fwd,.075,.076,.041);
        fpart(&r,3,wrist-.012f*fore,fore,fwd,.078,.049,.078);
        fpart(&r,13,palm,fore,across,.060,.084,.046);
        F3 side=unit3(simd_cross(fore,across));
        for(int j=0;j<4;j++) {
            F3 root=palm+side*((j-1.5f)*.025f)+fore*.042f;
            F3 tip=root+finger*(.096f-.009f*fabsf(j-1.3f))-across*(.018f+.034f*fold)+side*((j-1.5f)*.006f);
            fbone(&r,14,root,tip,across,.015,.019,.009);
        }
        fbone(&r,14,palm-side*.041f,palm-side*.077f+fore*.063f-across*.031f,across,.022,.023,.01);
        tips[h]=palm+.086f*finger;hints[h]=fore;
        // The knees hinge in the sagittal plane. Lift one thigh forward,
        // then extend the leg in the wake, with the ankle trailing last.
        F3 socket=hip+hx*(a*.099f);
        float lift=.26f+(.36f+.34f*cosf(t*1.31f))*(.5f-.5f*a)+.16f*sinf(1.51f*t+a);
        lift=lift*(1-.93f*leg)+.65f*fold;
        float spread=.15f+.094f*cosf(t*1.17f+a)+.12f*lag;
        F3 down=unit3(-hy+hx*(a*spread*(1-.84f*leg)));
        F3 thigh=down*cosf(lift)+hz*sinf(lift);
        float kneeAngle=(.39f+.36f*(1.f-a)*(.5f+.5f*cosf(t*1.31f))+.14f*sinf(t*1.57f+a))*(1-.86f*leg)+.72f*lag;
        F3 shin=down*cosf(lift-kneeAngle)+hz*sinf(lift-kneeAngle);
        F3 knee=socket+.410f*thigh,ankle=knee+.391f*shin;
        F3 toe=unit3(hz*cosf(lift-kneeAngle)-down*sinf(lift-kneeAngle)+.13f*a*hx);
        fbone(&r,9,socket,knee,hz*cosf(lift)-down*sinf(lift),.119,.121,.065);
        fpart(&r,8,knee+toe*.016f,shin,toe,.110,.104,.115);
        fbone(&r,10,knee,ankle,toe,.092,.094,.054);
        fpart(&r,4,ankle-.04f*shin,shin,toe,.098,.063,.106);
        fpart(&r,15,ankle+shin*.037f+toe*.054f,-shin,toe,.096,.101,.161);
        fpart(&r,16,ankle+shin*.123f+toe*.058f,-shin,toe,.10,.034,.164);
        tips[h+2]=ankle+shin*.12f+toe*.122f;hints[h+2]=shin;
    }
    for(int i=0;i<2;i++) {
        float a=i?1.f:-1.f;
        fpart(&r,17,hip+hy*.07f+hz*.119f+hx*.116f*a,hy,hz,.055,.064,.037);
    }
    fpart(&r,17,waist+hz*.131f,hy,hz,.048,.037,.02);
    // Perspective tracking. Reserve space for the closest glove or boot,
    // retaining a bounded portrait size through the original zoom range.
    float dist=4.52f-.84f*(f->zoom-1)+.22f*fold+.19f*dive-.19f*s->lensHit;
    float view=1.63f+.052f*f->kick+.064f*f->bands[0]+.12f*s->lensHit-.09f*f->squeeze;
    float bx=.045f*sinf(t*.65f)+.15f*f->cam_x+.04f*s->turn-.086f*s->lean;
    float by=.014f*cosf(t*1.324f)-.072f*f->cam_y;
    // Perspective bounds from the eight corners of each local box. Track only
    // the excess when an extremity nears the top or bottom of the frame.
    float low=0, high=0;
    for(int j=0;j<(int)r.lens.w;j++) {
        const FlightPart *q=&r.part[j];
        simd_float2 c=q->center.yz;
        simd_float2 a=q->x.yz*(q->x.w*q->x.w),b=q->y.yz*(q->y.w*q->y.w),k=q->z.yz*(q->z.w*q->z.w);
        for(int n=0;n<8;n++) {
            simd_float2 edge=c+(n&1?a:-a)+(n&2?b:-b)+(n&4?k:-k);
            float slope=edge.x/(dist-edge.y);
            low=fminf(low,slope);high=fmaxf(high,slope);
        }
    }
    view=fminf(view,.92f/(high-low));
    by=fmaxf(-.461f-view*low,fminf(by,.461f-view*high));
    r.clock=(F4){t,s->fall,dive,pull};
    r.lens.x=view;
    r.lens.y=bx;r.lens.z=by;
    r.chest=(F4){view*chest.x/(dist-chest.z)+bx,view*chest.y/(dist-chest.z)+by,orbit,s->velocity};
    for(int i=0;i<4;i++){
        F3 p=tips[i],b=unit3(hints[i]);
        r.tip[i]=(F4){view*p.x/(dist-p.z)+bx,view*p.y/(dist-p.z)+by,b.x,b.y};
    }
    for(int i=0;i<(int)r.lens.w;i++) {
        FlightPart *q=&r.part[i];
        q->center.z-=dist;
        F3 c=q->center.xyz;
        float radius=sqrtf(q->x.w*q->x.w+q->y.w*q->y.w+q->z.w*q->z.w);
        float edge=view*radius/(-c.z-radius)*(1+simd_length(c.xy)/(-c.z));
        q->bounds=(F4){bx-view*c.x/c.z,by-view*c.y/c.z,edge,edge};
    }
    return r;
}
static inline FlightRig flight_pose(FlightState *s,const VjFrame *f) {
    return flight_pose_at_rate(s,f,1.f);
}
#endif
