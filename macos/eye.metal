#include <metal_stdlib>
using namespace metal;
struct S{float t,w,h,track,dx,dy,aux0,aux1;};
constant float PI=3.14159265,OM=.2617993878;
constant float2 size=float2(1672,941);
constant float2 ctr=float2(844.,438.);
constexpr sampler sam(filter::linear,mip_filter::linear,address::clamp_to_edge);
float hsh(float2 p){ float3 q=fract(p.xyx*float3(.1031,.103,.0973)); q+=dot(q,q.yzx+33.33); return fract((q.x+q.y)*q.z);}
float sm(float a,float b,float x){return smoothstep(0.f,1.f,(x-a)/(b-a));}
float sq(float a){return a*a;}
float g(float x){return exp(-x*x);}
float noise(float2 p){
 float2 i=floor(p),v=fract(p);v=v*v*(3.-2.*v);
 return mix(mix(hsh(i),hsh(i+float2(1,0)),v.x),mix(hsh(i+float2(0,1)),hsh(i+1.),v.x),v.y);
}
float pulse(float t,float start,float down,float hold,float rise){
 float a=t-start;
 return sm(0.,down,a)*sm(down+hold+rise,down+hold,a);
}
float blink(float t){ return 0.; }
// Each triplet describes the limbus at rest and the contact curve of the closed skin.
constant float3 shape[21]={
{392,392,392},{371,431,440},{332,497,482},{283,565,519},{240,622,553},
{201,664,590},{169,703,623},{143,731,652},{127,750,675},{119,762,691},
{119,766,698},{122,760,695},{131,754,686},{146,742,674},{169,720,656},
{199,688,638},{235,653,616},{287,622,595},{349,599,576},{429,582,563},{542,542,542}};
float3 arch(float x){
 float u=clamp((x-240.)/60.,0.,19.9999);
 int k=int(u);float f=fract(u);
 float3 p=shape[max(k-1,0)],a=shape[k],b=shape[k+1],q=shape[min(k+2,20)];
 return a+.5*f*(b-p+f*(2.*p-5.*a+4.*b-q+f*(3.*(a-b)+q-p)));
}
float4 margins(float x,float t){
 float3 ab=arch(x);
 float f=clamp((x-240.)/1200.,.0,1.);
 float u=sin(f*PI);
 float w=blink(t+.014*(.51-f));
 float b=.015+.006*sin(OM*t*4.)+.008*cos(OM*t*7.)+.042*pulse(t,7.28,.6,.31,1.39)+.058*pulse(t,15.73,.45,.201,1.17);
 float h=ab.y-ab.x;
 float lo=clamp(ab.z-.166*h,ab.x,ab.y);
 float upper=mix(ab.x+h*b,lo+1.49*u,w);
 float lower=mix(ab.y-.216*b*h,lo-1.49*u,w);
 return float4(upper,lower,ab.x,ab.y);
}
struct EV{float4 p [[position]];float2 uv;float3 wp;float4 bend;float part [[flat]];};
float basez(float2 q){
 float d=dot(q-ctr,q-ctr);
 return sqrt(max(9800.,709.*709.-d))-709.;
}
vertex EV surface(uint id[[vertex_id]],uint j[[instance_id]],constant S&s[[buffer(0)]],texture2d<float>shut[[texture(1)]]){
 float t=s.t;
 float2 a=float2(id%281,id/281)/float2(280,112);
 float x=10.+a.x*1652.;
 float2 p=float2(x,-12.+a.y*967.);
 float z=basez(p);
 float4 b=0.;float2 uv=p/size;
 if(j!=0){
    x=240.+1200.*a.x;
    float3 ab=arch(x);float4 e=margins(x,t);
    bool up=j==1;
    float dir=up?-1.:1.;
    float edge=up?e.x:e.y;
    float anchor=up?e.z-6.:e.w+6.;
    float gap=dir*(anchor-edge);
    float v=a.y;
    float scale=up?.842:1.338;
    float y=mix(edge,anchor,v);
    float dist=abs(y-edge);
    float y0=ab.z+dir*dist/scale;
    float start=up?ab.x:ab.y+36.;
    float maxdist=abs(ab.z-start);
    float f=dist/max(1.,gap);
    float len=mix(min(maxdist,gap*1.15),maxdist,sm(.19,.96,blink(t)));
    y0=ab.z+dir*len*f*(.835+.165*f);
    float2 mapping=float2(x+sin(.016*x+1.37)*3.08*sq(1.-v)*sin(blink(t)*PI),y0);
    uv=mapping/size;
    float wrinkle=shut.sample(sam,uv,level(1.2)).r;
    float tension=sin(f*PI);
    float lift=5.2+10.16*g((dist-8.)*.092)+6.*tension;
    p=float2(x,y);
    z=basez(p)+lift+wrinkle*6.+(up?.5:0.);
    b=float4(dist,v,gap,edge);
 }
 // Perspective projection is calibrated to the open eye.
 float4 am=margins(p.x,t);
 float pull=blink(t-.018);
 float dist=min(abs(p.y-am.z),abs(p.y-am.w));
 float compliance=g(dist*.0109)*sm(240.,431.,p.x)*sm(1440.,1281.,p.x);
 float upper=(p.y<.5*(am.z+am.w))?1.:-1.;
 float sway=sin(OM*t*4.+.67);
 float2 delta=float2(-.07*(p.x-836.)/387.,upper*(upper>0.?.98:.469))*compliance*(pull*12.1+1.82*sway);
 p+=delta;
 z+=compliance*(2.*sway+17.*pull);
 float3 wp=float3((p-ctr)*(1.-z/3350.),z);
 float2 ndc=(wp.xy/(1.-z/3350.)+ctr-float2(840.,470.5))*float2(2.*max(s.h/941.,s.w/1648.)/s.w,-2.*max(s.h/941.,s.w/1648.)/s.h);
 EV o;o.p=float4(ndc,.405-z*.00083,1.);o.uv=uv;o.wp=wp;o.part=float(j);o.bend=b;
 return o;
}
float3 rich(texture2d<float> src,float2 uv,float contrast){
 float3 c=src.sample(sam,uv,level(0.)).rgb;
 float3 s=src.sample(sam,uv,level(1.4)).rgb;
 return c+contrast*(c-s)*sm(.014,.235,c.g+c.r);
}
// Only restore the crescent obscured by reflected sky. Work in iris coordinates
// so the repaired fibers turn with the globe, even at the eyelid boundary.
float3 irisSurface(texture2d<float> src,texture2d<float> clearEye,float2 uv,float contrast) {
 float3 original=rich(src,uv,contrast);
 float2 p=uv*size;
 if (p.x<=446. || p.x>=893. || p.y<110. || p.y>408.) return original;
 float arc=171.+.00120*sq(p.x-826.);
 float coverage=sm(446.,496.,p.x)*sm(893.,852.,p.x)*sm(74.,42.,abs(p.y-arc));
 coverage*=sm(1.,13.,p.y-arch(p.x).x);
 if (coverage<=0.) return original;
 float3 amber=rich(clearEye,uv,contrast)*float3(1.035,1.056,1.05);
 return mix(original,amber,coverage);
}
float3 turn(float3 a,float v,float h){
 a.xz=float2(a.x*cos(h)-a.z*sin(h),a.x*sin(h)+a.z*cos(h));
 a.yz=float2(a.y*cos(v)-a.z*sin(v),a.y*sin(v)+a.z*cos(v));
 return a;
}
fragment float4 tissue(EV i[[stage_in]],constant S&s[[buffer(0)]],texture2d<float>eye[[texture(0)]],texture2d<float>shut[[texture(1)]],texture2d<float>sky[[texture(2)]],texture2d<float>clearEye[[texture(3)]]){
 float t=s.t,o=OM*t;
 float2 p=i.wp.xy/(1.-i.wp.z/3350.)+ctr;
 float2 r=p-ctr;
 float u=blink(t);
 float4 e=margins(p.x,t);
 float3 cool=float3(.681,.846,1.);
 float env=.977+.043*cos(o*4.)+.026*cos(o*7.-.45);
 if(i.part!=0.){
    float2 uv=i.uv;
    float d=i.bend.x,v=i.bend.y;
    float3 closed=rich(shut,uv,.255);
    float3 orig=irisSurface(eye,clearEye,p/size,.19);
    float taper=sm(240.,343.,p.x)*sm(1440.,1329.,p.x);
    float3 norm=normalize(cross(dfdx(i.wp),dfdy(i.wp)));
    float co=saturate(dot(norm,normalize(float3(-.34,-.612,.707))));
    float3 c=closed*mix(.779,1.098,co);
    c*=mix(.47,1.,sm(.0,36.,(1.-v)*i.bend.z));
    c*=.269+.731*sm(0.,12.,d);
    c+=cool*.164*g((d-3.7)*.618)*(.17+.83*noise(float2(p.x*.074,1.6)))*(.41+.59*u);
    c+=cool*.064*pow(co,9.)*sm(1.,28.,d);
    float strength=sm(0.,26.,i.bend.z-6.)*(1.-sm(.88,1.,v));
    float closedWeight=mix(taper,1.,sm(.2,1.,u));
    return float4(mix(orig,c,strength*closedWeight)*env,1.);
 }
 p=i.uv*size;
 r=p-ctr;
 e=margins(p.x,t);
 float3 orig=irisSurface(eye,clearEye,p/size,.209);
 float2 uv=i.uv;
 float border=min(p.y-e.z,e.w-p.y);
 float edge=min(p.y-e.x,e.y-p.y);
 float mask=sm(-2.,34.,border);
 float shift=pulse(t,1.19,.265,1.37,.39)*.016
    -.034*pulse(t,2.92,.125,2.51,.67)+.058*pulse(t,6.855,.17,1.64,.379)
    -.014*pulse(t,9.11,.33,1.1,.38)-.062*pulse(t,11.02,.245,3.244,.22)
    +.019*pulse(t,15.705,.19,2.986,.17)-.018*pulse(t,20.644,.24,1.035,.37);
 float shiftY=.0051*sin(5.*o)-.018*pulse(t,6.855,.17,1.77,.318)+.018*pulse(t,11.012,.226,3.54,.24);
 shift+=.0048*sin(o*3.)+.0022*sin(o*7.)+.001*sin(o*19.);
 float3 N=normalize(float3(r,709.+basez(p)));
 // Rotate the curved iris and blend to the socket at its margins.
 float2 agency=float2(s.dx,s.dy);
 float2 natural=float2(shift,shiftY);
 float2 breath=float2(.00167*sin(7.*o)+.00109*sin(17.*o),.00108*sin(9.*o));
 float2 rot=mix(natural,agency+breath*sm(.0,.038,length(agency)),s.track);
 float3 Q=turn(N,rot.y,rot.x);
 float2 q=Q.xy*709.;
 float radius=length(q/float2(424.,372.));
 float2 base=mix(r,q,sm(1.122,.514,radius));
 float2 center=709.*float2(sin(rot.x)*cos(rot.y),sin(rot.y));
 float2 offset=r-center;
 float2 lim=float2(523.,486.);
 float2 dist=abs(offset)/max(float2(96.),lim-sign(offset)*center);
 float2 edgeWeight=1.-smoothstep(float2(.06),float2(1.),dist);
 float2 follow=mix(r,q,edgeWeight);
 // Compress the far side of the iris while keeping the slit vertical.
 follow.x=mix(r.x,follow.x,sm(1.134,1.032,abs(r.y)/327.));
 follow.y=mix(r.y,follow.y,sm(1.08,.662,abs(r.x)/462.));
 // The slit can disappear behind an eyelid. Continue the dark iris rim up to the socket.
 float2 limbus=arch(ctr.x+follow.x).xy-ctr.y;
 float yLim=max(48.,(follow.y>0.?limbus.y:-limbus.x)-16.);
 float endRim=max(0.,abs(follow.y)-(yLim-37.));
 float shadowBand=sm(17.,91.,endRim)*sm(539.,362.,abs(follow.x));
 follow.y-=sign(follow.y)*(endRim-37.*tanh(endRim/37.))*sm(538.,365.,abs(follow.x));
 q=mix(base,follow,s.track);
 float pupil=.134*sin(o*4.+.392)+.088*sin(o*7.-1.084)+.24*pulse(t,6.95,.41,1.59,1.337)-.185*pulse(t,11.02,.23,3.65,1.03)+.161*pulse(t,19.02,.278,1.72,1.22);
 q.x+=pupil*q.x*g(q.x/168.)*sm(318.,224.,abs(q.y));
 float2 org=(q+ctr)/size;
 float3 a=irisSurface(eye,clearEye,org,.208);
 a*=1.-.718*shadowBand*s.track;
 mask*=mix(1.,sm(0.,12.,border),s.track);
 float3 c=mix(orig,a,mask);
 // Iridescent fibers inside the iris pick up diffuse moving light.
 float iris=sm(.26,.63,c.r-c.b)*sm(1.,.817,radius);
 float theta=atan2(q.y,q.x);
 float glint=g(sin(theta-.247*cos(3.*o)+.286)*3.97);
 float fibers=noise(float2(412.*sin(theta)+87.*cos(theta),3.77*radius));
 c+=iris*float3(.088,.054,.015)*glint*(fibers-.13)*sm(.194,.8,c.r);
 float open=sm(.0,1.,u);
 float shade=1.-(.193+.682*open)*(.82*g(max(0.,p.y-e.x)*.0131)+.539*g(max(0.,e.y-p.y)*.031));
 shade*=.85+.15*sm(0.,99.,e.y-e.x);
 c*=mix(1.,shade,mask);
 float meniscus=g((edge-3.67)*.552)*sm(.0,.14,u)*(.243+.775*noise(float2(p.x*.041,3.2)));
 c+=cool*meniscus*(.081+.16*g((p.x-767.)/293.));
 c+=float3(.089,.04,.009)*iris*g((p.y-e.x-52.)*.016)*sm(0.,.34,u);

 float2 rr=(N.xy*.51+float2(.54,.372))+float2(.095*sin(o),.044*cos(o*2.));
 float3 storm=sky.sample(sam,rr,level(2.54)).rgb;
 float add=.068+.038*sin(o*3.);
 float upperLeft=sm(88.,-12.,r.x)*sm(-18.,-111.,r.y);
 c+=storm*add*(1.-upperLeft)*mask*sm(0.,22.,edge);
 // Highlights on the wet lower margin and individual droplets.
 float low=(p.y-e.w);
 c+= (.123+.073*sin(4.*o))*cool*g((low-8.)*.21)*g((r.x-188.*sin(2.*o))*.013);
 float3 wet=c*env;
 float l=length(p-float2(224.,598.));
 float droplet=g((l-14.)*.634)*g((p.y-590.+5.*sin(2.*o))*.34);
 float side=sm(.225,.502,orig.b)*sm(37.,.0,border);
 float skim=g((p.x-616.-327.*sin(2.*o))*.008)*g((p.y-69.-97.*cos(2.*o))*.0051);
 wet+=cool*(.126*skim*side+.144*droplet);
 wet+=cool*.127*g((l-14.)*.71)*g((p.y-589.+5.*sin(2.*o))*.34);
 return float4(wet,1.);
}
struct V{float4 p[[position]];float2 uv;};
vertex V screen(uint id[[vertex_id]]){
 V o;o.uv=float2(id==1?2:0,id==2?2:0);o.p=float4((o.uv-.5)*float2(2,-2),.5,1.);return o;
}
fragment float4 finish(V i[[stage_in]],constant S&s[[buffer(0)]],texture2d<float>src[[texture(3)]]){
 float2 p=i.uv;
 float3 c=src.sample(sam,p,level(0.)).rgb;
 float3 fine=src.sample(sam,p,level(1.27)).rgb;
 float3 glow=src.sample(sam,p,level(5.137)).rgb;
 c+=.121*(c-fine)+.057*max(glow-.257,0.);
 c*=1.-.127*dot((p-.502)*1.6,(p-.502)*1.6);
 c*=1.-.212*sm(.889,1.,p.y)-.285*sm(.082,0.,p.y);
 c+=.0081*(hsh(i.p.xy)-.5);
 c=mix(c,1.-.115*exp(-max(0.,c-.885)*8.696),step(.885,c));
 return float4(c,1.);
}
