#include "../windows/gaze.hpp"
#include <cassert>
#include <cstdio>

int main() {
    for (int hz : {20,30,60,120}) {
        Gaze g;
        auto sample=[&](int x,int y,int tick,bool tracking=true) {
            return g.sample(x,y,1920,1080,tracking,double(tick)/hz,1.f/hz);
        };
        sample(0,0,-1);
        assert(g.x.angle==0 && g.y.angle==0);
        for(int i=0;i<hz;i++) sample(1919,1079,i);
        assert(g.x.angle>.19 && g.y.angle>.12);
        for(int i=hz;i<2*hz;i++) {
            float old=g.x.angle;
            sample(1919,1079,i);
            assert(g.x.angle>=0 && g.x.angle<=old);
            if(i==hz) assert(g.x.angle>.16);
        }
        assert(g.x.angle==0 && g.y.angle==0);
        assert(sample(0,0,2*hz)==60);
        assert(g.x.angle<0 && g.y.angle<0);
        for(int i=2*hz+1;i<3*hz+hz/5;i++) sample(0,0,i);
        float old=g.x.angle;
        sample(1919,1079,3*hz+hz/5);
        assert(g.x.angle>old);
        for(int i=4*hz;i<5*hz;i++) sample(0,0,i,false);
        assert(g.weight==0);
        printf("Gaze tests passed at %d Hz\n",hz);
    }
}
