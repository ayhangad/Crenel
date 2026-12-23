import React from 'react';
import {Img, staticFile} from 'remotion';
import {SEGS, SEGMAP} from './design/hud';
import {clamp01, lerp} from './lib';

export const pos: React.CSSProperties = {position:'absolute'};
export const art = (name:string) => staticFile(`loop/${name}.webp`);
export const beat = (frame:number, start:number, end:number) => {
  const t = clamp01((frame-start)/(end-start));
  return t*t*t*(10+t*(6*t-15));
};

// Rest positions are measured in Mac points in a single coordinate space.
// The surrounding view never gets scaled, rotated or translated.
type Bounds = [left:number, top:number, width:number, height:number];
const surfaces = {old:[50,67,560], now:[82,70,496], header:[82,0,496]};
export function Ink({source='now', box, x=box[0], y=box[1], level=1, scale=1, reveal=1,
  roll=0, color=false, style}: {
  source?: keyof typeof surfaces; box:Bounds; x?:number; y?:number; level?:number;
  scale?:number; reveal?:number; roll?:number; color?:boolean; style?:React.CSSProperties;
}) {
  if (level<=0 || reveal<=0) return null;
  const [left,top,width,height] = box;
  const [sx,sy,size] = surfaces[source];
  return <div style={{...pos,left:0,top:0,width,height,overflow:'hidden',opacity:level,
    transformOrigin:'left center',transform:`translate(${x}px,${y}px) scale(${scale})`,
    clipPath:reveal<1?`inset(0 ${100*(1-reveal)}% 0 0)`:undefined,
    mixBlendMode:color?'screen':undefined,...style}}>
    <div style={{...pos,inset:0,overflow:'hidden',transform:roll?`translateY(${roll}px)`:undefined}}>
      <Img src={art(source)} style={{...pos,left:sx-left,top:sy-top,width:size,maxWidth:'none'}}/>
    </div>
  </div>;
}

// Reflow the underline, three labels and the toolbar independently. A
// single clipped line turns Recordings into Meetings inside the same slot.
export function Tabs({f}: {f:number}) {
  const tool = beat(f,1,36), track = beat(f,1,39);
  const paint = beat(f,7,25), push = beat(f,14,47);
  const needle = beat(f,25,53);
  const l = lerp(64,105,beat(f,12,44)), r = lerp(98,255,track);
  const title = (label:string,x:number,y:number,amount:number) =>
    <span className="t-label" style={{...pos,left:0,top:0,lineHeight:'17px',whiteSpace:'nowrap',
      color:label==='Today'||label==='Crenel'?'#f6f6f7':'#a8a8a9',
      fontWeight:label==='Crenel'?600:500,transformOrigin:'left center',
      transform:`translate(${x}px,${y}px) scale(${1+.05*push})`,opacity:amount}}>{label}</span>;
  return <div style={{...pos,width:660,height:68,overflow:'hidden'}}>
    <Ink source="header" box={[99,5,26,22]} x={lerp(57,99,tool)} scale={lerp(.78,1,tool)}/>
    <div style={{...pos,left:lerp(83,129,tool),top:7,width:57,height:18,overflow:'hidden'}}>
      {title('Crenel',0,-19*tool,1-tool)}
    </div>
    <Ink source="header" box={[128,3,26,23]} level={tool} roll={14*(1-tool)}/>
    <svg width={16} height={16} style={{...pos,left:543,top:7,opacity:1-beat(f,0,15)}} fill="none" stroke="#898985">
      <rect x="2" y="3" width="12" height="10"/><path d="M2 6H14"/>
    </svg>
    <Ink source="header" box={[483,3,25,23]} x={lerp(568,483,tool)}/>
    <Ink source="header" box={[510,3,61,23]} level={beat(f,25,43)} roll={-14*(1-beat(f,25,43))}/>
    <div style={{...pos,left:lerp(64,102,track),top:32,width:lerp(178,456,track),height:34,
      borderRadius:18,background:'#161719',opacity:track}}/>
    <div style={{...pos,left:l,top:lerp(59,35,paint),width:r-l,height:lerp(2,28,paint),
      borderRadius:20,background:`rgb(${lerp(245,47,paint)} ${lerp(243,47,paint)} ${lerp(240,50,paint)})`,
      boxShadow:`inset 0 1px rgba(255,255,255,${.12*paint})`}}/>
    {title('Today',lerp(64,173,push),lerp(39,41,push),1)}
    <div style={{...pos,left:lerp(114,312,beat(f,7,38)),top:39,width:92,height:21,overflow:'hidden'}}>
      {title('Recordings',0,-21*paint,1)}
      {title('Meetings',0,2+21*(1-paint),1)}
    </div>
    {title('Tasks',lerp(197,475,beat(f,2,38)),lerp(39,41,track),1)}
    {title('5',232,39-8*paint,1-beat(f,0,11))}
    {/* Ink the tab glyphs in the order their labels reach the new grid. */}
    <svg width="660" height="68" style={{...pos,inset:0,overflow:'visible'}}>
      <g transform="translate(157 50)" opacity={beat(f,31,45)}>
        <path d="M-6 3 A6.5 6.5 0 1 1 6 3 L5 4 H-5Z" fill="#ffb45c"/>
        <path d="M0 1 V-3" stroke="#573815" strokeWidth="1.5" strokeLinecap="round"
          transform={`rotate(${lerp(-60,36,needle)})`}/>
      </g>
      <g fill="none" stroke="#b2b3b6" strokeWidth="1.45" strokeLinecap="round">
        {[-1,1].map((k,i)=>{
          const p=beat(f,34+i*4,46+i*4);
          return <g key={i} transform={`translate(${298+3.2*k} 49) scale(${p})`}>
            <circle cy="-3" r="2.7"/><path d="M-3.5 5 Q-3.5 1 0 1 T3.5 5"/>
          </g>;
        })}
        {[0,1,2].map(i=><path key={i} pathLength={1} strokeDasharray="1"
          strokeDashoffset={1-beat(f,36+i*3,49+i*3)}
          d={`M454 ${45+i*4} h1.5 m2.5 0 h${i===2?4:8}`}/>)}
      </g>
    </svg>
    <Img src={art('header')} style={{...pos,top:0,left:82,width:496,opacity:beat(f,47,59)}}/>
  </div>;
}

// Keep the ruler, both open dials and the closed notch on one meeting.
export const meetingMinutes = 33;
export const nowHour = 14.5 - meetingMinutes / 60;

// Compact DriveDial from TodaySurface.swift, in its native 240 × 184 space.
export function Readout({f}: {f:number}) {
  if (f<32) return null;
  const scale = meetingMinutes > 30 ? 60 : 30;
  const width = 166, height = 184 * width / 240;
  const head = lerp(-2,meetingMinutes*60/scale+1,beat(f,42,76));
  const power = beat(f,42,55)*(1-beat(f,55,79));
  return <svg width={width} height={height} viewBox="0 0 240 184"
    style={{...pos,left:558-18-width,top:164-height/2,overflow:'visible',fontWeight:500}}>
    {Array.from({length:61},(_,i)=>{
      const angle = i*4-120, rad = angle*Math.PI/180;
      const major = i%10===0;
      const show = beat(f,32+i*.16,46+i*.16);
      const lit = i*scale <= meetingMinutes*60 ? beat(head,i-2,i+1) : 0;
      const inner = major ? 79 : 85;
      return <g key={i} opacity={show}>
        <g transform={`translate(120 111) rotate(${angle})`} strokeWidth={major?2.6:2}>
          <line y1={-lerp(96,inner,show)} y2="-96" stroke={major?'#a7a49f':'#525150'}/>
          {lit>0 && <g opacity={lit}>
            <line y1={-inner} y2="-96" stroke="#ffb454"/>
            <line y1="-99" y2="-101" strokeWidth="4.3" stroke="#ffad42"/>
          </g>}
        </g>
        {major && <text x={120+67*Math.sin(rad)} y={111-67*Math.cos(rad)}
          textAnchor="middle" dominantBaseline="central" fontSize={10.5}
          fill={lit>.5?'#ffc37a':'#aaa7a2'}>{i*scale/60}</text>}
      </g>;
    })}
    <g opacity={beat(f,38,49)}
      style={{filter:`drop-shadow(0 0 2px #ffaf5277) drop-shadow(0 0 ${7+6*power}px #ffa73655)`}}>
      <g transform={`translate(${120-12.8*50/18} 82) scale(${50/18}) translate(2.2 0) skewX(-7)`}>
        {[...String(meetingMinutes).padStart(2,'0')].map((digit,i)=><g key={i} transform={`translate(${i*13} 0)`}>
          {Object.entries(SEGS).map(([key,points])=>{
            const order = SEGMAP[digit].indexOf(key);
            const start = 44+i*4+order*1.5;
            const on = order<0 ? 0 : beat(f,start,start+7);
            const hot = on*(1-beat(f,start+5,start+13));
            return <polygon key={key} points={points} opacity={.075+.925*on}
              fill={`rgb(255,${179+53*hot},${82+88*hot})`}/>;
          })}
        </g>)}
      </g>
    </g>
    <text x="120" y="152" textAnchor="middle" dominantBaseline="central" fontSize="11"
      fill="#e4ad6c" opacity={beat(f,49,65)}>min</text>
  </svg>;
}

// Sweep the existing dial. Its last tick hands the accent to the time
// ruler. The ruler folds back into the lower edge of the meeting card.
export function Instrument({f}: {f:number}) {
  if (f<=-1 || f>=61) return null;
  const arc = beat(f,-2,25);
  const travel = beat(f,13,62);
  const position = lerp(74+512*(nowHour-8)/12,686,travel);
  const cursor = Math.min(540,position);
  const arcLength = Math.max(0,position-540);
  const level = beat(f,9,19)*(1-beat(f,49,61));
  const ruled = beat(f,14,39);
  const lowerEdge = lerp(165,246,beat(f,16,54));
  const y = lerp(215,lowerEdge-1,beat(f,28,42));
  const bend = Math.min(Math.PI/2,arcLength/17);
  const rise = Math.max(0,arcLength-17*Math.PI/2);
  const tipX = cursor+17*Math.sin(bend);
  const tipY = y-17*(1-Math.cos(bend))-rise;
  return <svg width={660} height={250} style={{...pos,top:0,overflow:'visible'}}>
    <defs>
      <linearGradient id="trail" gradientUnits="userSpaceOnUse" x1={cursor-156} x2={cursor}>
        <stop stopColor="#ffb45c" stopOpacity="0"/><stop offset=".75" stopColor="#ffb45c" stopOpacity=".55"/>
        <stop offset="1" stopColor="#fff1c6"/>
      </linearGradient>
    </defs>
    <g transform="translate(122 130)" opacity={1-beat(f,17,29)}>
      {Array.from({length:60},(_,i)=>{
        const distance=arc*68-4-i;
        const fire=Math.exp(-distance*distance/61)*beat(f,-1,6);
        return <line key={i} x1="0" y1="-51" x2="0" y2={-46+fire*7}
          transform={`rotate(${-135+270*i/59})`} stroke="#ffc272" strokeWidth={1.55}
          opacity={fire}/>;
      })}
    </g>
    <g opacity={level}>
      {Array.from({length:49},(_,i)=>{
        const x=74+10.6*i;
        const height=Math.exp(-Math.pow((x-cursor)/33,2));
        return <path key={i} d={`M${x} ${y} v${(i%4===0?6:3)*(1-ruled)-12*height}`}
          stroke="#ffbb64" opacity={(1-ruled)*(.2+.8*height)}/>;
      })}
      <path d={`M${cursor-156} ${y}H${cursor}`} stroke="url(#trail)" strokeWidth="1.6"
        opacity={1-beat(arcLength,0,75)}/>
      {arcLength>0 && <path d={`M540 ${y} a17 17 0 0 0 17 -17 v-150`} fill="none"
        stroke="#ffd696" strokeWidth="1.5" strokeLinecap="round"
        strokeDasharray="82 300" strokeDashoffset={82-arcLength}/>}
      <circle cx={tipX} cy={tipY} r={2.7} fill="#fff4cf" style={{filter:'drop-shadow(0 0 5px #ffa327)'}}/>
    </g>
  </svg>;
}
