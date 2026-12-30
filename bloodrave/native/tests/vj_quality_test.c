// Standalone CPU test: clang -std=c23 -O2 tests/vj_quality_test.c -o /tmp/vj-quality
#include "../vj_quality.h"
#include <assert.h>
#include <stdio.h>

static void feed(VjQuality *q, double ms, int count) {
    for (int i=0; i<count; ++i) vj_quality_sample(q,q->epoch,q->last+1,ms);
}

int main(void) {
    VjQuality q = {0};
    vj_quality_start(&q,1536,true);
    assert(q.limit==12 && vj_quality_width(&q)==1536);
    for (uint32_t i=0; i<=q.limit; ++i) {
        VjQuality t=q;
        t.step=i;
        assert(vj_quality_width(&t)==1536-64*i);
        assert(vj_quality_height(vj_quality_width(&t),3840,2160)==864-36*i);
    }
    for (int i=0; i<90; ++i) {
        feed(&q,14.4,1); feed(&q,14.6,1);
    }
    assert(!q.step);
    feed(&q,5,10);
    feed(&q,88,1); feed(&q,8,8);
    assert(!q.step);
    vj_quality_start(&q,1536,true);  // No prior light history.
    for(int i=0;i<2;i++){feed(&q,17,1); feed(&q,14.4,1);}
    assert(!q.step);
    feed(&q,17,1);
    assert(q.step==1 && !q.misses);
    feed(&q,20,2);
    assert(q.step==2);
    uint64_t old=q.epoch;
    feed(&q,24,1);
    vj_quality_pause(&q);
    vj_quality_sample(&q,old,q.last+12,200);
    feed(&q,NAN,1);
    assert(!q.busy && !q.cool && !q.misses && q.step==2);
    feed(&q,21,1);
    assert(q.step==2 && q.busy==1);
    vj_quality_sample(&q,q.epoch,q.last,22);
    assert(q.step==2);
    feed(&q,21,1);
    assert(q.step==3);
    // Consecutive drawable resizes. The history remains eligible to sample.
    for(int i=0;i<120;i++) {
        uint64_t stale=q.epoch;
        vj_quality_start(&q,1536,true);
        vj_quality_sample(&q,stale,q.last+999,11.);
        feed(&q,20,1);
        assert(q.step==3 && q.last==1 && q.misses==1);
    }
    feed(&q,21,100);
    assert(q.step==12);
    vj_quality_start(&q,1280,true);
    assert(q.step==q.limit && vj_quality_width(&q)>=768);
    vj_quality_start(&q,1536,true);
    feed(&q,21,100);
    feed(&q,9,53);assert(q.step==12);
    feed(&q,9,1);assert(q.step==11);
    for(uint32_t i=11;i-- > 0;) {
        feed(&q,9,23);assert(q.step==i+1);
        feed(&q,9,1);assert(q.step==i);
    }
    vj_quality_start(&q,700,true);feed(&q,40,200);
    assert(vj_quality_width(&q)==700);
    vj_quality_start(&q,1536,false);feed(&q,40,200);
    assert(!q.step && vj_quality_width(&q)==1536);
    puts("PASS 13 sizes, fixed, small, stale, intermittent, sustained, 120 resizes and recovery");
    // Isolated misses while light. Three in eight on samples
    // 1,3,5 must not reduce detail after the light history settles.
    vj_quality_start(&q,1536,true);
    feed(&q,9,16);
    for (int i=0;i<3;i++) { feed(&q,18,1); feed(&q,10,1); }
    assert(!q.step);
    feed(&q,10,16);
    feed(&q,25,2);
    assert(!q.step);
    feed(&q,25,1);
    assert(q.step==1);  // Fast escape from a sudden large overload.
    // Sporadic slow samples interrupt every run of 54 fast frames.
    // Recovery still advances one step at a time through that jitter.
    feed(&q,22,30);
    assert(q.step==q.limit);
    unsigned changes=0;
    for(int i=0;i<450;i++){
        unsigned before=q.step;
        feed(&q,i%19==12?19:10,1);
        assert(q.step<=before && before-q.step<=1);
        changes+=(q.step!=before);
    }
    assert(!q.step && changes==q.limit);
    feed(&q,9,16);
    for(int i=0; i<16;i++) { feed(&q,20,1); feed(&q,10,1); }
    assert(q.step>0);
    vj_quality_pause(&q);
    assert(q.light==0 && q.warm==0 && q.work==0);
    // Start each independent ramp and blend case at full detail.
    // A resize or resume deliberately preserves the existing step.
    q = (VjQuality){0};
    vj_quality_start(&q,1536,true);
    for(int cycle=0;cycle<10;cycle++){
        for(int i=0;i<60;i++) feed(&q,11.+4.*i/59.,1);
        feed(&q,15.,60);
        assert(!q.step);
    }
    feed(&q,17.,2);
    assert(q.step==1);
    q = (VjQuality){0};
    vj_quality_start(&q,1536,true);
    feed(&q,9.,16);
    for (int i=0;i<2;i++) vj_quality_render(&q,q.epoch,q.last+1,15.,true);
    assert(q.step==1);  // A costly double render has a shorter guard.
    feed(&q,20.,60);
    assert(q.step==q.limit);
    for (int i=0;i<400;i++) feed(&q,12.+(i%11)/10.,1);
    assert(!q.step);
    // Isolated clusters within otherwise easy encoder work.
    // They must not bounce a steady scene between adjacent sizes.
    for (int minute=0; minute<2; minute++) {
        for(int i=0; i<3600; ++i) {
            unsigned phase=i%60;
            bool burst=phase==1 || phase==3 || phase==5 || phase==35 || phase==36;
            feed(&q,burst ? 21. : 12.,1);
            assert(!q.step);
        }
    }
    feed(&q,17.,3);
    assert(q.step==1);
    // A single newer buffer is normal. Count queue depth at enqueue,
    // independently of the order and delay of later completions.
    q=(VjQuality){0};
    vj_quality_start(&q,1536,true);
    for(int i=0;i<100;i++)
        vj_quality_complete(&q,q.epoch,q.last+1,i%4?20.:11.,false,1);
    assert(!q.step);
    for(int i=0;i<3;i++)vj_quality_complete(&q,q.epoch,q.last+1,20.,false,2);
    assert(!q.step);
    vj_quality_pause(&q);
    assert(!q.backlog && !q.overlap);
    for(int i=0;i<3;i++)vj_quality_complete(&q,q.epoch,q.last+1,20.,false,2);
    assert(!q.step);
    vj_quality_complete(&q,q.epoch,q.last+1,20.,false,2);
    assert(q.step==1 && !q.backlog && !q.overlap);
    for(int i=0;i<3;i++)vj_quality_complete(&q,q.epoch,q.last+1,20.,false,2);
    vj_quality_start(&q,1536,true);
    assert(q.step==1 && !q.backlog && !q.overlap);
    for(int i=0;i<12;i++)vj_quality_complete(&q,q.epoch,q.last+1,18.,false,1);
    assert(q.step==2);
    for(int i=0;i<2;i++)vj_quality_complete(&q,q.epoch,q.last+1,15.,true,1);
    assert(q.step==3);
    puts("PASS queue pressure, shallow overload, pause and resize");
    puts("PASS two minutes of isolated encoder clusters, followed by real overload");
    puts("PASS steady ramp, immediate overload, blend guard and 12-13 ms recovery");
    puts("PASS isolated spikes, sustained pressure, alternating misses after light, recovery with jitter");
}
