#version 300 es
// The light of the setup scenes, taken over from the approved prototype (Setup in the Mac app).
// Everything is in points; V is the visible part of the scene, R the pixels per point.
precision highp float;precision highp int;
uniform sampler2D TX;uniform vec4 V;uniform float R,t,tn,to,W_,k,wd0,wd1,sol,goo;uniform int s0,s1;
uniform vec4 G[8],M[8],u0,u1;out vec4 O;   /* pieces: place and half size, light / amber / presence / still solid · mark · welcome gradient · what each scene needs */
const vec3 INK=vec3(.078,.94,.83),AMB=vec3(1.,.64,.26);
#define PI 3.14159265
#define LB log2(R*.5)
float sat(float x){return clamp(x,0.,1.);}float ez(float x){x=sat(x);return x*x*(3.-2.*x);}float gs(float d,float w){return exp(-d*d/(w*w));}
float box(vec2 p,vec2 b,float r){vec2 d=abs(p)-b+r;return min(max(d.x,d.y),0.)+length(max(d,0.))-r;}
float in_(float d){return 1.-smoothstep(-.3,.3,d);}
float smin(float a,float b,float r){float h=sat(.5+.5*(b-a)/r);return mix(b,a,h)-r*h*(1.-h);}
vec3 tone(float f,float a){return mix(INK,AMB,a)*f+vec3(.35)*f*f;}
vec3 lit(float b,float a){return mix(INK,AMB,a)*b+mix(vec3(.72,.42,.45),vec3(.30,.55,.75),a)*max(b-.52,0.)*1.25;}
vec3 skin(vec2 g,float am){float r=sat(length(g));vec3 a=mix(vec3(.741,1.,.961),vec3(1.,.93,.82),am),b=mix(vec3(.078,.941,.831),vec3(1.,.706,.361),am),c=mix(vec3(.031,.467,.431),vec3(.62,.36,.13),am);return r<.49?mix(a,b,r/.49):mix(b,c,(r-.49)/.51);}
float wob(vec2 p,float s){return sin(p.x*.021+s*.7+sin(p.y*.03-s*.4)*1.3)*.5+sin(p.y*.037-s*.5+p.x*.011)*.5;}
float turn(float s,float L){return sat(.5+1.3*sin(s*1.5+(L>.5?.6:3.7)));}
float voice(float s,float L){return s<0.?0.:smoothstep(0.,.28,s)*turn(s,L)*(.35+.65*abs(sin(s*(L>.5?7.3:6.1))*cos(s*(L>.5?2.6:3.4))));}
/* a bundle of fine threads; x runs across it from -1 to 1 */
float threads(float x,float n,float s){float l=.5+.5*cos(x*n*PI*2.+s);return .16+.30*l+.95*pow(l,7.);}
/* what moves between the pieces: strength, amber */
vec2 flow(int s,vec2 q,float T,vec4 u){
 float z=0.,am=0.,x=q.x,y=q.y,dy=y-106.;
 if(s==0){ /* the day runs into its meetings */
  if(x>143.&&x<262.){float e=ez((x-146.)/104.);for(int i=0;i<3;i++){float fi=float(i),y0=106.+(fi-1.)*15.,yy=mix(y0,68.+38.*fi,e)+sin(x*.045-T*1.7+fi*2.)*3.*e*(1.-e)*4.,w=mix(6.,11.,e),n=(y-yy)/w,run=mix(1.,sat(((T-.25-fi*.22)*620.-(x-146.))/40.),u.x),pul=.5+.5*sin(x*.05-T*7.*u.y-fi*2.);
    float v=smoothstep(1.12,.55,abs(n))*threads(n,2.5,0.)*run*mix(.16,.30+.62*pul,u.x)*smoothstep(143.,156.,x)*mix(smoothstep(238.,176.,x),smoothstep(262.,250.,x),u.x);if(v>z){z=v;am=i==0?u.x:0.;}}}
 }else if(s==2){for(int j=0;j<2;j++){float L=float(1-j),lv=j==0?u.x:u.y,d=j==0?x-99.:397.-x;if(d<0.||lv<.01)continue;float v=voice(T-d/300.,L)*lv,A=(17.+78.*v)*sat(.28+d/52.)*sat(1.12-d/310.)*sat(.45+d/60.),n=(dy+sin(d*.062-T*6.)*5.*v)/max(A,2.);
   float w=(1.-n*n)*step(abs(n),1.)*(.22+.86*v)*sat(1.2-d/330.)*threads(n,A/11.+1.2,sin(d*.03-T*3.)*.9)*smoothstep(0.,16.,d);if(w>z){z=w;am=1.-L;}}}
 else if(s==3){ /* loose talk settles into lines */
  if(x<256.){float kk=ez((x-60.)/150.),n1=wob(q*1.7,T*1.6),n2=wob(vec2(y*2.1+90.,x*1.5),T*1.3),A=mix(88.,25.,kk),n=(y-mix(106.,81.,kk)+(n1*26.+n2*12.)*(1.-kk))/A,e=.5+.5*sin(x*.035-T*4.2+n1*1.6);
   z=(1.-n*n)*step(abs(n),1.)*mix(.22+.62*sat(.5+n1*.9),.42+.5*e,kk)*threads(n+n2*.12*(1.-kk),mix(6.5,2.5,kk),0.)*smoothstep(6.,70.,x)*smoothstep(256.,206.,x);am=step(.5,fract(floor((n+n2*.12*(1.-kk))*mix(6.5,2.5,kk)+.5)*.5))*smoothstep(.80,.40,kk);}
 }else if(s==5){float lv=u.x,d=x-112.;
  if(d>0.&&x<282.){float e=sat(d/170.),v=(.3+.7*abs(sin((T-d/330.)*6.3)*cos((T-d/330.)*2.7)))*lv,A=mix(14.+72.*v,13.,ez(e))*mix(.42,1.,ez(d/46.)),n=(dy+sin(d*.05-T*7.)*6.*v*(1.-e))/A;z=(1.-n*n)*step(abs(n),1.)*(.30+.75*v)*lv*threads(n,A/11.+1.2,0.)*smoothstep(284.,262.,x)*smoothstep(0.,12.,d);am=1.;
   float idle=(1.-lv)*.30*gs(dy,22.)*(.5+.5*sin(d*.06-T*4.))*sat((6.5-T)*.5)*threads(dy/22.,2.,0.)*smoothstep(280.,200.,x);if(idle>z){z=idle;am=0.;}}
 }
 return vec2(z,am);
}
/* how far the nearest piece is; the lines are drawn at equal distances from it */
float pc(int i,vec2 q){vec4 r=G[i];float h=min(r.z,r.w);return box(q-r.xy,r.zw,min(M[i].w,h))+(1.-M[i].z)*h*1.15+wob(q*2.4+float(i)*37.,t*1.5)*.034*h*(1.-sol);}
float pool(float a,float b,float r){return r<.01?min(a,b):smin(a,b,r);}
float dist(vec2 q){float d=400.;for(int i=0;i<8;i++){if(M[i].z<.004)continue;d=smin(d,box(q-G[i].xy,G[i].zw,min(M[i].w+1.,min(G[i].z,G[i].w)))+(1.-M[i].z)*90.,34.);}
 float w=mix(wd0,wd1,k);if(w>.004)d=smin(d,length(q-vec2(248.,106.))-90.+(1.-w)*110.,20.);return d;}
/* rings that a finished task or a waking mark sends through the lines */
vec2 rings(int s,vec2 q,float T,vec4 u){float z=0.,a=0.;if(s==4)for(int i=0;i<3;i++){float t0=T-.7-float(i)*1.05;if(t0<=0.)continue;float r=length(q-vec2(172.,66.+40.*float(i))),R=t0*330.,v=gs(r-R,26.)*sat(1.25-r/440.)*sat(1.9-t0);if(v>z){z=v;a=smoothstep(.45,.85,v)*.8;}}
 if(s==5){float r=length(q-vec2(80.,106.));z=gs(max(0.,r-48.),34.)*(.25+.75*(.5+.5*sin(r*.09-T*mix(3.,7.,u.x))))*(.30+.6*u.x);a=u.x;}
 if(s==0){float r=length((q-vec2(104.,106.)));z=gs(max(0.,r-52.),40.)*(.3+.7*(.5+.5*sin(r*.09-T*3.2)))*mix(.18,.42,u.x);}
 if(s==1){float r=length(q-vec2(248.,106.)),w=.5+.5*sin(r*.062-T*3.4);z=gs(max(0.,r-96.),80.)*w*w*.55;}
 return vec2(z,a);}
vec4 lines(vec2 q){
 vec2 c=q-vec2(248.,102.);float a=abs(c.x),g=0.,z=a+sin(c.y*.046-t*1.5)*1.2*W_;
 for(int i=0;i<3;i++){float dx=z-(float(i)+.5)*(18.+.0017*pow(abs(c.y-8.),2.)),l=exp(-.013*dx*dx);g+=l*(.5+.5*cos(dx*2.1+c.y*.04))*.3+l*.22;}
 float x=a-3.*g,h=box(vec2(x,c.y+90.),vec2(55.,120.),25.)-12.*exp(-x*x*.00086),d=h,free=1.;
 if(W_>.001){float n=dist(q);d=mix(h,n+3.,W_);free=mix(1.,smoothstep(1.,11.,n),W_);}
 float ref=d-5.*g*(1.-W_)+W_*7.*sat(dot(textureLod(TX,(q-V.xy)/V.zw,4.2+LB).rgb,vec3(1.6)))+(sin(d*.12-t*2.1)*1.3+wob(q,t*1.1)*5.)*W_,tooth=abs(fract(ref/5.4-.35)-.5)*5.4,seam=exp(-tooth*tooth*4.),silk=.5+.5*cos(.051*ref+.014*a-t*.9*W_);
 float quiet=(s1==3?k:0.)+(s0==3?1.-k:0.);quiet*=smoothstep(190.,236.,q.x)*W_;vec2 r=mix(rings(s0,q,to,u0),rings(s1,q,tn,u1),k)*W_;float drift=.5+.5*wob(q*vec2(.8,1.1)+20.,t*.8);
 float bright=exp(-abs(ref-153.)*.07)*(1.-W_),edge=exp(-abs(d)*mix(.016,.017,W_));
 float fall=mix((1.-smoothstep(120.,247.,a))*(1.-smoothstep(49.,86.,abs(c.y))),smoothstep(0.,64.,q.x-V.x)*smoothstep(0.,64.,V.x+V.z-q.x)*smoothstep(2.,34.,q.y-V.y)*smoothstep(0.,36.,V.y+V.w-q.y),W_);
 float f=edge*mix(1.,.45+.9*drift*drift,W_)*(.064+seam*(.18+silk*.32)+.13*silk)+bright*(.36+seam*.8)+r.x*(.05+seam*.85)+g*max(0.,min(-c.y,100.)*.016+mix(.18,-.22,W_))*mix(1.,.80,W_)*(1.-.75*quiet)*(1.-.55*edge*W_);
 f*=fall*free*mix(.065+.83*smoothstep(34.,80.,length(c*vec2(.86,1.25))),1.,W_);return vec4(f+.025*exp(-dot(c,c)*.00038)*(1.-W_),r.y*sat(r.x*3.),d,0.);
}
vec3 air(vec2 q){vec4 l=lines(q);vec2 f=vec2(0.);if(W_>.01){if(k<.999)f=flow(s0,q,to,u0)*vec2(pow(1.-k,5.),1.);vec2 g=flow(s1,q,tn,u1)*vec2(k*W_,1.);if(g.x>f.x)f=g;}
 return tone(l.x*(1.-sat(f.x*1.3)),l.y)+lit(f.x*.86,f.y);}
/* reeded glass */
vec3 glass(vec2 q,vec4 r,float lv,float am,float d){
 vec2 p=q-r.xy;float n=max(-d,0.),ny=clamp(p.y/r.w,-1.,1.),up=r.w-p.y,bow=sqrt(1.-.42*ny*ny),nr=max(3.,floor(r.z*2./5.8+.5)),a=(p.x*mix(1.,1./bow,min(1.,1.2*r.w/r.z)*min(1.,r.w/r.z))+sin(p.y*.07+t*1.1)*1.6)/(r.z*2.)*nr*PI*2.,dome=.5+.5*cos(a),low=smoothstep(-.5,1.,ny),in1=smoothstep(0.,7.,n);
 vec3 back=air(q+vec2(sin(a)*1.8,-dome*1.2)*in1)*(.25+.45*dome)*in1;
 float wave=.8+.2*sin(p.x*.07-t*1.9+p.y*.05),climb=lv*wave*((.09+.40*dome*dome)*exp(-up*.013*min(1.,34./r.w)*2.)+.62*low*exp(-n*.21)+.16*low*exp(-n*.07));
 vec3 c=lit(.018+.035*dome*in1+climb,am*smoothstep(0.,.25,lv))+back;
 return c+lit(exp(-n*.55)*(.07+lv*(.10+.42*low+.10*smoothstep(-.4,-1.,ny))),am*lv);}
vec3 solid(vec2 q,vec4 r,vec2 gc,float l,float am){vec2 p=q-r.xy;float hy=p.y+r.w;vec3 s=mix(skin((p-gc*vec2(1.,r.w/9.75))/vec2(16.*r.z/9.75,16.*r.w/9.75),am),vec3(1.),.63*(1.-smoothstep(.5,.9,hy)));vec3 ink=mix(INK,AMB,am);return s*l+ink*l*.72*(1.-l);}
/* the countdown: a ring of fine rays, their length runs round it as a wave */
vec3 rays(vec2 q,float p){vec2 e=q-vec2(248.,106.);float r=length(e),f=(atan(e.x,-e.y)*180./PI+120.)/240.;if(f<0.||f>1.||r<48.||r>112.)return vec3(0.);
 float an=f*240.,L=27.+7.*sin(an*.075-t*2.)+4.*sin(an*.19+t*1.3),x=.5+.5*cos(f*76.*PI*2.),on=smoothstep(p+.006,p-.006,f),hd=on*gs(f-p,.05),u=(r-60.)/L,ends=smoothstep(0.,.02,f)*smoothstep(1.,.98,f);
 float ray=pow(x,mix(2.2,7.,sat(u)))*smoothstep(-.12,.12,u)*exp(-pow(max(u-.35,0.)/.38,2.)),fog=smoothstep(-.2,.1,u)*exp(-max(u,0.)*2.4);
 return (lit(ray*(.52+.30*exp(-u*2.)+.45*hd)+fog*.16,1.)*on+AMB*ray*.13*(1.-on))*ends;}
void main(){
 vec2 q=vec2(gl_FragCoord.x,V.w*R-gl_FragCoord.y)/R+V.xy;
 vec3 c=air(q),glow=vec3(0.);
 float D[8];float near=400.;for(int i=0;i<8;i++){D[i]=M[i].z<.004?400.:pc(i,q);near=min(near,D[i]);}
 float bd=400.,ws=0.,lv=0.,am=0.,sh=.22+goo*.42;vec4 br=vec4(0.);
 for(int i=0;i<8;i++){vec4 r=G[i],m=M[i];if(m.z<.004)continue;vec2 p=q-r.xy;float d=D[i],o=max(d,0.),ld=m.x*m.z;vec3 ink=mix(INK,AMB,m.y);
  glow+=ink*ld*mix((.17*exp(-o*.13)+.065*exp(-o*.034))*(.5+.5*sat(p.y/r.w*.5+.5)),.42*ld*exp(-o*o/45.),sol);
  vec2 z=vec2(p.x/r.z,(p.y-r.w-4.)/8.);glow+=ink*ld*.20*exp(-z.x*z.x*1.9-z.y*z.y)*smoothstep(-2.,4.,d)*(1.-sol);
  float w=exp(-min((d-near)/sh,60.));br+=r*w;lv+=m.x*w;am+=m.y*w;ws+=w;bd=pool(bd,d,goo);}
 float cov=0.;if(bd<1.5&&ws>0.){br/=ws;lv/=ws;am/=ws;cov=mix(1.-smoothstep(-.9,.9,bd),in_(bd),sol);if(cov>.002){vec3 g=sol>.996?vec3(0.):glass(q,br,lv,am,bd);if(sol>.003)g=mix(g,solid(q,br,vec2(-3.,-5.),max(lv,.02),am),sol);c=(c+glow)*(1.-cov)+g*cov;}else c+=glow;}else c+=glow;
 if(wd0*(1.-k)>.004)c+=rays(q,u0.x)*wd0*(1.-k);if(wd1*k>.004)c+=rays(q,u1.x)*wd1*k;
 /* the lines of a note */
 float w3=(s1==3?k*W_:0.)+(s0==3?1.-k:0.);if(w3>.01){float T=s1==3?tn:to;for(int i=0;i<3;i++){float fi=float(i),x=q.x-226.,xe=190.*(i==0?1.:i==1?.82:.56),run=min(xe,(T-.35-fi*.12)*520.);if(run<2.||x<-24.||x>run+20.)continue;float y=71.+10.*fi+sin(q.x*.05-T*2.6+fi*.8)*(.7+2.6*exp(-max(x,0.)/70.)),dy=abs(q.y-y),pl=.5+.5*sin(q.x*.045-T*3.+fi),e=smoothstep(-22.,24.,x)*smoothstep(run+4.,run-34.,x);c+=(lit(exp(-dy*dy*1.5)*(.46+.30*pl),0.)+INK*.10*exp(-dy*.34))*e*w3;}}
 /* words are the same light: bent by the reeds, lit by the passing wave, crossed by the lines */
 vec2 sw=vec2(sin(q.x*1.083)*.20+sin(q.y*.30+t*1.3)*.35,sin(q.x*.048-t*1.5)*1.15);
 vec4 tx=textureLod(TX,(q+sw-V.xy)/V.zw,.55),t2=textureLod(TX,(q+sw-V.xy)/V.zw,2.8+LB);
 float wv=.5+.5*sin(q.x*.052-t*1.9+q.y*.035),re=.5+.5*cos(q.x*1.083*1.),br2=.56+.30*wv+.14*re;
 c+=lit(tx.g*br2,0.)+lit(tx.b*br2,1.)+INK*tx.r*(.22+.14*wv)+(INK*t2.g+AMB*t2.b)*(.13+.10*wv);
 float gr=fract(sin(dot(gl_FragCoord.xy,vec2(12.9898,78.233)))*43758.5453)-.5;c=clamp(c+gr*.007*step(.004,c.g),0.,1.);
 /* premultiplied: where there is no light the page shows through */
 O=vec4(c,max(c.r,max(c.g,c.b)));
}
