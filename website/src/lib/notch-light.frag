// Welcome light guides from docs/design/crenel-next.html
precision highp float;
uniform vec2 res;
uniform float phase;
const vec3 ink=vec3(.078,.94,.83);
float box(vec2 p,vec2 b,float r){
  vec2 d=abs(p)-b+r;
  return min(max(d.x,d.y),0.)+length(max(d,0.))-r;
}
void main(){
  vec2 uv=vec2(gl_FragCoord.x,res.y-gl_FragCoord.y)/res;
  vec2 q=(uv-.5)*vec2(496.,172.);
  float p=phase;
  float a=abs(q.x);
  float e=phase*phase*(3.-2.*phase);
  // Six fluted light guides cut into the same rounded step as the camera.
  float z=abs(q.x)+sin(q.y*.046-7.*p)*4.*(1.-e);
  float g=0.;
  for(int i=0;i<3;i++){
    float k=float(i);
    float dx=z-(k+.5)*(18.+.0017*pow(abs(q.y-8.),2.));
    float lens=exp(-.013*dx*dx);
    g+=lens*(.5+.5*cos(dx*2.1+q.y*.04))*.3+lens*.22;
  }
  float x=z-3.*g;
  float y=q.y-8.-12.*(1.-e);
  float d=box(vec2(x,y+98.),vec2(55.,120.),25.);
  d-=12.*exp(-x*x*.00086);
  float ref=d-5.*g+sin(d*.12-9.*p)*4.*(1.-e);
  float tooth=abs(fract(ref/5.4-.35*p)-.5)*5.4;
  float seam=exp(-tooth*tooth*4.);
  float bright=exp(-abs(ref-185.*p+32.)*.07);
  float edge=exp(-abs(d)*.016);
  float falloff=(1.-smoothstep(120.,247.,a))*(1.-smoothstep(49.,86.,abs(q.y)));
  float silk=.5+.5*cos(.051*ref+.014*a);
  float f=falloff*(edge*(.064+seam*(.18+silk*.32)+.13*silk)+bright*(.36+seam*.8)+g*max(0.,-q.y*.016+.18));
  float hollow=smoothstep(34.,80.,length(q*vec2(.86,1.25)));
  f=f*(.065+.83*hollow)+.025*exp(-dot(q,q)*.00038);
  // Premultiplied light keeps unlit pixels transparent during the section fade.
  vec3 rgb=clamp(ink*f+vec3(.35)*f*f,0.,1.);
  gl_FragColor=vec4(rgb,max(rgb.r,max(rgb.g,rgb.b)));
}
