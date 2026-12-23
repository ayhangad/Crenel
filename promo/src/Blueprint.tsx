import React from 'react';
import { AbsoluteFill, Img, staticFile, useCurrentFrame } from 'remotion';
import { FrameContext, lerp } from './lib';
import { Band } from './notch/Panels';
import { SPRITE } from './design/sprite';

const pos: React.CSSProperties = {position:'absolute'};
const white = '#cdfaff';
const grid = 'linear-gradient(#acdeff17 1px,transparent 1px),linear-gradient(90deg,#acdeff17 1px,transparent 1px)';
const ease = (x:number) => {
  const p = Math.max(0,Math.min(1,x));
  return p*p*p*(p*(p*6-15)+10);
};
const ramp = (f:number,start:number,span:number) => ease((f-start)/span);
const bounce = (t:number) => t<0||t>37 ? 0 : Math.sin(t*.25)*Math.exp(-t/8)*ease((37-t)/12);

// In point coordinates, split at natural gutters between pieces of the UI.
const oldRows = [0,67,190,245,365,447,583];
const newRows = [0,70,256,323,458,517,653];
function Row({index,modern}: {index:number;modern:boolean}) {
  if (!index && !modern) return <div style={{padding:'0 14px',width:560}}><Band tab={0}/></div>;
  const name = modern ? index ? 'now' : 'header' : 'old';
  const y = modern ? index ? newRows[index]-70 : 0 : oldRows[index]-67;
  return <Img src={staticFile('loop/'+name+'.webp')} style={{...pos,top:-y,left:0,width:modern?496:560,maxWidth:'none'}}/>;
}

function Drawing({width,height,amount}: {width:number;height:number;amount:number}) {
  const a=600-width/2, b=600+width/2;
  const y=height+63;
  const l=a-64;
  const h=height/2;
  const key=(x:number,y:number) => <g key={x+':'+y} transform={`translate(${x} ${y})`}>
    <circle r="5" fill="#1053bc" strokeWidth="1.6"/><path d="M-11 0H11 M0 -11V11"/></g>;
  return <svg width={1200} height={1200} style={{...pos,inset:0}} fill="none" stroke={white} strokeWidth={1.25}>
    <g opacity=".55">
      {Array.from({length:59},(_,i)=><path key={i} d={`M20 ${20*(i+1)} h${i%5===4?17:6} M1180 ${20*(i+1)} h-${i%5===4?17:6}`}/>)}
      <path d={`M${a} 0V1190M${b} 0V1190M0 ${height}H1200`} strokeDasharray="7 7"/>
      <path d={`M600 0V${height+18}`} strokeDasharray="18 6 3 6"/>
    </g>
    <g opacity={.92-amount*.64}>
      <path d={`M${a} ${y-20}v40m0-20H540M660 ${y}H${b}m0-20v40M${a} ${y}l14 -6v12zM${b} ${y}l-14 -6v12z`}/>
      <path d={`M${l} 8V${h-56} M${l} ${h+56}V${height}m-20 0h40 M${l} ${height}l-5 -13h10z`}/>
      <g fill={white} stroke="none" fontFamily="monospace" fontSize="23" textAnchor="middle" letterSpacing="2">
        <text x="600" y={y+8}>{Math.round(width/1.58)}</text>
        <text transform={`translate(${l+7} ${h}) rotate(-90)`}>{Math.round(height/1.58)}</text>
      </g>
      {key(a,height)}{key(b,height)}
      <path d={`M${b-38} ${height-38}l80 80h50`}/>
      <circle cx={b-38} cy={height-38} r={38} strokeDasharray="5 4"/>
      <text x={b+48} y={height-4} stroke="none" fill={white} fontSize="19" fontFamily="monospace">R24</text>
    </g>
    <g opacity={amount}>
      <path d={`M${a} 0v${height-38}q0 38 38 38h${width-76}q38 0 38 -38V0`} strokeDasharray="12 8"/>
      {[.29,.49,.72].map(t=><g key={t} opacity=".7">
        <path d={`M0 ${height*t}h1200`} strokeDasharray="3 12"/>
        {key(a,height*t)}{key(b,height*t)}
      </g>)}
    </g>
  </svg>;
}

function Plate({f,index,dir}: {f:number;index:number;dir:number}) {
  const delay = index*3;
  const out = ramp(f,17+delay,45);
  const land = ramp(f,94+delay,40);
  const amount = out-land;
  const lift = bounce(f-122-delay);
  const turn = ramp(f,51+index*6,28);
  const modern = dir===1 ? turn>=.5 : turn<.5;
  const rows = modern?newRows:oldRows;
  const w = modern?496:560, h=rows[index+1]-rows[index];
  const y = rows[index] + h/2 - rows[6]/2;
  const angle = (turn>=.5?turn-1:turn)*180;
  const band = index-2.5;
  const ink = ramp(f,20+delay,24)-ramp(f,109+delay,22);
  const corners = index===5?'0 0 24px 24px':'0';
  const surface: React.CSSProperties = {...pos, inset:0,overflow:'hidden',borderRadius:corners};
  const z = (80-band*39)*amount;
  const pitch = -angle*dir;
  const offset = amount*band*32-11*lift;
  const slide = dir*(index%2?22:-22)*amount;
  return <div style={{...pos,top:-h/2,left:-w/2,width:w,height:h+.3,transformStyle:'preserve-3d',
    transform:`translate3d(${slide}px,${y+offset}px,${z}px) rotateX(${pitch}deg)`}}>
    <div style={{...surface, background:'#092e86',opacity:ink,transform:'translateZ(-4px)',border:'1px solid #60ccff'}}/>
    <div style={{...surface,background:'#000',boxShadow:`0 ${amount*13}px ${amount*28}px rgba(1,21,80,${amount*.42})`}}>
      <div style={{...surface,isolation:'isolate'}}><Row modern={modern} index={index}/></div>
      <div style={{...surface,opacity:ink,backgroundColor:'#0c48ab',backgroundImage:grid,backgroundSize:'16px 16px',mixBlendMode:'screen'}}/>
      <div style={{...surface,opacity:ink,border:'1.1px solid #a4f1ff',boxShadow:'inset 0 0 22px #389aff55'}}/>
    </div>
    {amount>0 && <svg style={{...pos,top:0,left:0,overflow:'visible',opacity:amount}} width={w} height={h} stroke={white} fill="none" strokeWidth=".85">
      <path d={`M-25 0H${w+25}M-25 ${h}H${w+25}`} strokeDasharray="2 3" opacity=".8"/>
      {[0,w].map(x=><g key={x}>
        <path d={`M${x} -16v${h+32}`}/><circle cx={x} cy={0} r="3" fill="#0c48ab"/>
        <circle cx={x} cy={h} r="3" fill="#0c48ab"/>
      </g>)}
      <path d={`M${w+5} ${h/2}h24`}/>
      <circle cx={w+43} cy={h/2} r="11"/>
      <text x={w+43} y={h/2+4} fontSize="11" fontFamily="monospace" textAnchor="middle" fill={white} stroke="none">0{index+1}</text>
    </svg>}
  </div>;
}

export const Blueprint = () => {
  const time = useCurrentFrame();
  const dir = time<175 ? 1 : -1;
  const f = time<175?time:time-175;
  const spread = ramp(f,15,53)-ramp(f,90,57);
  const p = ramp(f,54,50);
  const t = dir===1?p:1-p;
  const w = lerp(560,496,t), h=lerp(583,653,t);
  const z = 1.58-.51*spread;
  const roll = dir*spread*(-12+6*p);
  const tilt = spread*(29+7*Math.sin(Math.PI*p));
  const yaw = dir*spread*(-21+32*p);
  return <FrameContext.Provider value={190}>
    <AbsoluteFill className="promo" style={{background:'radial-gradient(ellipse 85% 100% at 40% 48%,#176ce0,#0646b4 62%,#00297b)',overflow:'hidden'}}>
      <div dangerouslySetInnerHTML={{__html:SPRITE}}/>
      <svg style={{...pos,inset:0}} width="1200" height="1200">
        <defs>
          <pattern id="draft" width="100" height="100" patternUnits="userSpaceOnUse">
            <path d="M20 0v100M40 0v100M60 0v100M80 0v100M0 20h100M0 40h100M0 60h100M0 80h100" stroke="#abdaff" strokeOpacity=".105"/>
            <path d="M.5 100V.5H100" fill="none" stroke="#b4e6ff" strokeOpacity=".24"/>
            <path d="M0 6V0H6M94 0h6v6M100 94v6h-6M6 100H0v-6" fill="none" stroke="#b4e6ff" strokeOpacity=".55" strokeWidth="1.6"/>
          </pattern>
        </defs>
        <rect width="1200" height="1200" fill="url(#draft)"/>
      </svg>
      <Drawing width={1.58*w} height={1.58*h} amount={spread}/>
      <div style={{...pos,left:600,top:lerp(h*1.58/2,644,spread),perspective:2400}}>
        <div style={{...pos,transformStyle:'preserve-3d',transform:`scale3d(${z},${z},${z}) rotateZ(${roll}deg) rotateY(${yaw}deg) rotateX(${tilt}deg)`}}>
          {spread>0 && <svg width={w+130} height={h+340} style={{...pos,left:-w/2-65,top:-h/2-170,
            overflow:'visible',opacity:spread,transform:'translateZ(-5px)'}}>
            {[65,65+w].map(x=><g key={x} stroke="#adf5ff" strokeWidth="1" fill="none">
              <path d={`M${x} 0v${h+340}`} strokeDasharray="3 5" strokeDashoffset={-f*.5}/>
              {[0,1,2,3,4,5,6].map(i=>{
                const y = 70+lerp(oldRows[i],newRows[i],t)+i*32;
                return <g key={i}>
                  <path d={`M${x-44} ${y}h88`} strokeDasharray="5 4"/>
                  <circle cx={x} cy={y} r="3.5" fill="#0857ca"/>
                </g>;
              })}
            </g>)}
          </svg>}
          <div style={{...pos,top:-h/2,left:-w/2,width:w,height:h,opacity:1-ramp(spread,.01,.55),background:'black',borderRadius:'0 0 24px 24px',boxShadow:'0 16px 30px #011e6380',transform:'translateZ(-1px)'}}>
            {[-1,1].map(side=><div key={side} style={{...pos,top:0,left:side<0?-14:w-.4,width:14.5,height:14,
              background:`radial-gradient(circle at ${side<0?0:100}% 100%,transparent 13.4px,black 14px)`}}/>)}
          </div>
          {Array.from({length:6},(_,i)=><Plate key={i} index={i} f={f} dir={dir}/>)}
        </div>
      </div>
    </AbsoluteFill>
  </FrameContext.Provider>;
};
