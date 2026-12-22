#pragma once
#include <cmath>
#include <algorithm>

// Coordinates use a top-left origin on Windows.
struct Gaze {
    struct Axis {
        float angle=0, velocity=0;
        void step(float goal,float omega,float dt) {
            const float d=angle-goal, q=velocity+omega*d, attenuation=std::exp(-omega*dt);
            angle=goal+(d+q*dt)*attenuation;
            velocity=(velocity-q*omega*dt)*attenuation;
        }
    } x,y;
    bool fresh=true;
    int px=0,py=0;
    double moved=-100,fastUntil=0;
    float weight=1;

    int sample(int mx,int my,int w,int h,bool follow,double now,float dt) {
        if(fresh) {
            px=mx; py=my; fresh=false; weight=follow?1.f:0.f;
        }
        if(!follow) moved=-100;
        else if(mx!=px || my!=py) moved=now;
        px=mx; py=my;
        bool idle=now-moved>=1;
        float s=std::max(w/1648.f,h/941.f);
        float cx=w*.5f+4*s,cy=h*.5f-32.5f*s;
        float nx=std::clamp((mx-cx)/(mx>cx?w-cx:cx),-1.f,1.f);
        float ny=std::clamp((my-cy)/(my>cy?h-cy:cy),-1.f,1.f);
        float ax=idle?0.f:.244f*std::tanh(1.28f*nx)/std::tanh(1.28f)/std::sqrt(1+.48f*ny*ny);
        float ay=idle?0.f:.157f*std::tanh(1.35f*ny)/std::tanh(1.35f)/std::sqrt(1+.36f*nx*nx);
        float goal=follow?1.f:0.f;
        if(std::abs(x.angle-ax)+std::abs(y.angle-ay)>.00023f || std::abs(weight-goal)>.001f)
            fastUntil=now+.35;
        x.step(ax,idle?12.f:36.f,dt);
        y.step(ay,idle?12.f:36.f,dt);
        if(idle && x.angle*x.angle+y.angle*y.angle<2.5e-9f) { x={}; y={}; }
        weight+=(goal-weight)*(1-std::exp(-17*dt));
        if(std::abs(weight-goal)<.0002f) weight=goal;
        return now<fastUntil?60:20;
    }
};
