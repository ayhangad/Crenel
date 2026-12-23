import React from 'react';
import { AbsoluteFill, Img, staticFile, useCurrentFrame } from 'remotion';
import { clamp01, lerp } from './lib';
import {Tabs, Instrument, Readout, Ink, art, pos, beat, meetingMinutes, nowHour} from './LoopElements';
import {Gauge, Ruler, Seg} from './design/hud';
import {Today, Upcoming} from './LoopAgenda';

// A damped response in frame coordinates, with a smooth stop at rest.
function settle(f: number, start: number, duration: number, damping = .83) {
  const t = clamp01((f - start) / duration);
  const phase = Math.sqrt(1 - damping * damping);
  const x = 8 * t;
  const tail = Math.exp(-damping*x) * (Math.cos(phase*x) + damping/phase*Math.sin(phase*x));
  return 1 - tail * (1 - beat(t,.72,1));
}

const press = (f: number, at: number) => beat(f,at-5,at+1) - beat(f,at+1,at+10);
// At 60 fps, each area has a separate motion window and a reading pause.
// The only action after the last comparison is the click on Join.
const switchAt = 48, tabsAt = 66, cardAt = 140, todayAt = 254, upcomingAt = 344;
const joinAt = 472;
export const loopFrames = joinAt + 98;
export const shutterSamples = 4;

// Work in Mac points at 2x. Close the notch between takes so the audience
// only sees the redesign in one direction, even when the player repeats.
function contour(w: number, h: number, open: number) {
  const l = 330-w/2, r = 330+w/2, top = lerp(6,14,open), bottom = lerp(10,24,open);
  return `M${l-top} 0 Q${l} 0 ${l} ${top} V${h-bottom} q0 ${bottom} ${bottom} ${bottom}
    H${r-bottom} q${bottom} 0 ${bottom} ${-bottom} V${top} Q${r} 0 ${r+top} 0 Z`.replace(/\s+/g,' ');
}

// Shared typography stays readable throughout the comparison. The venue
// keeps its right edge while the extra time range opens to its left.
function Meeting({f}: {f:number}) {
  const p = beat(f,17,59);
  const x = lerp(190,120,p), y = lerp(120,140,p);
  const meta = lerp(145,168,p);
  const text = (left:number,top:number,width:number,height:number,screenX:number,screenY:number,
    scale:number,origin:string,opacity=1) => <div style={{...pos,left:0,top:0,width,height,
      transform:`translate(${screenX}px,${screenY}px) scale(${scale})`,transformOrigin:origin,opacity,overflow:'hidden',
      filter:'contrast(1.154)',mixBlendMode:'screen'}}>
    <Img src={art('now')} style={{...pos,left:-left,top:-top,width:496,maxWidth:'none'}}/>
  </div>;
  const scale = lerp(.87,1,p);
  const tone = lerp(.66,1,p);
  return <>
    {text(34,57,128,26,x-4,y-13,lerp(.945,1,p),'4px 13px')}
    {text(34,88,42,20,x-4,meta-10,scale,'4px 10px',tone)}
    {text(76,88,52,20,158,meta-10,1,'center',beat(f,46,65))}
    {text(128,88,98,20,210,meta-10,scale,'93px 10px',tone)}
  </>;
}

function Join({f,pressTime}: {f:number;pressTime:number}) {
  const appear = settle(f,60,38,.87);
  const click = press(pressTime,0);
  const hover = settle(pressTime,-40,24,.87);
  const release = settle(pressTime,0,16,.78)-beat(pressTime,6,18);
  return <>
    <div style={{...pos,left:196,top:190,width:33,height:33,overflow:'hidden',
      opacity:beat(f,72,91),borderRadius:20}}>
      <Img src={art('now')} style={{...pos,width:496,maxWidth:'none',left:-114,top:-120}}/>
    </div>
    <div style={{...pos,left:120,top:190,width:lerp(33,70,appear),height:33,borderRadius:20,
      opacity:beat(f,59,71),overflow:'hidden',
      boxShadow:`0 1px ${6+9*hover}px rgba(255,255,255,${.09*hover+.12*release})`,
      transform:`scale(${.89+.11*appear+.035*hover-.115*click+.03*release})`}}>
      <div style={{...pos,inset:0,background:'#f3f3f5',filter:`brightness(${1+.06*hover-.21*click})`}}>
        <Ink box={[132,196,17,21]} x={8} y={6} roll={14*(1-appear)}/>
        <Ink box={[149,196,34,21]} x={29} y={6} level={beat(f,67,82)} roll={14*(1-beat(f,67,82))}/>
      </div>
      <div style={{...pos,left:36,top:16,width:1,height:1,borderRadius:'50%',background:'#060d18',
        opacity:.18*(1-beat(pressTime,0,11)),transform:`scale(${76*beat(pressTime,-6,8)})`}}/>
    </div>
  </>;
}

function Card({f}: {f:number}) {
  const x = beat(f,11,45), y = beat(f,16,54);
  const width = lerp(195,456,x), height = lerp(65,164,y);
  const left = lerp(174,102,x), top = lerp(100,82,y);
  const light = beat(f,21,41) * (1-beat(f,53,79));
  const cx = lerp(30,103,beat(f,21,56));
  return <>
    <div style={{...pos,left,top,width,height,background:'#111',opacity:beat(f,10,31),
      boxShadow:'inset 0 0 0 1px #ffffff17',borderRadius:lerp(13,18,x)}}>
      {/* A grazing reflection travels along the card edge toward the clock. */}
      <div style={{...pos,inset:0,borderRadius:'inherit',padding:1,opacity:light,
        background:`radial-gradient(ellipse 130px 92px at ${cx}% 8%,#ffcf8ba6,transparent)`,
        mask:'linear-gradient(#000 0 0) content-box, linear-gradient(#000 0 0)',maskComposite:'exclude'}}/>
    </div>
    <div style={{...pos,left:114,top:97,width:105,height:28,overflow:'hidden',
      opacity:beat(f,47,64),transform:`translateY(${4*(1-y)}px)`}}>
      <Img src={art('now')} style={{...pos,width:496,maxWidth:'none',left:-32,top:-27}}/>
    </div>
    <Instrument f={f}/>
    <Readout f={f}/>
    <Join f={f} pressTime={f+cardAt-joinAt}/>
  </>;
}

// Retire the controls along the same path that the new time follows.
function OriginalMeeting({f}: {f:number}) {
  if (f>=49) return null;
  const sweep = beat(f,14,46);
  const release=beat(f,1,24);
  const dial=beat(f,15,31);
  return <>
    <div style={{...pos,left:70,top:78,width:104,height:104,color:'#f3f1ec',
      transform:`scale(${1-.13*dial})`,opacity:1-dial}}>
      <Gauge id="original-countdown" v={meetingMinutes/60} zones="0-10:a|0-2:r"/>
      <div className="gauge-c">
        <Seg text={String(meetingMinutes)} cells={2} h={24}/>
        <span className="t-micro">min</span>
      </div>
    </div>
    <div style={{...pos,left:487,top:118,width:105*(1-release),height:27,borderRadius:9,overflow:'hidden'}}>
      <Ink source="old" box={[487,118,105,27]} x={0} y={0}/>
    </div>
    <div style={{...pos,left:64,top:195,width:532,opacity:1-sweep,
      maskImage:`linear-gradient(90deg,transparent ${-60+680*sweep}px,black ${600*sweep}px)`}}>
      <Ruler span={[8,20]} now={nowHour} events="14.5-15.25:focus|16-17:dim|17.5-18:invite|19-20:dim"/>
    </div>
  </>;
}

function Calendar({f}: {f:number}) {
  const t = f-cardAt;
  return <>
    <Tabs f={f-tabsAt}/>
    <OriginalMeeting f={t}/>
    <Card f={t}/>
    <Meeting f={t}/>
    <Upcoming f={f-upcomingAt} shift={beat(f-todayAt,12,53)}/>
    <Today f={f-todayAt}/>
  </>;
}

// Both edges of the selection follow the click. Delaying the trailing edge
// lets the pill stretch briefly while text changes ink at the exact boundary.
function Versions({f}: {f:number}) {
  const a = settle(f,switchAt+4,31,.82);
  const b = settle(f,switchAt,34,.78);
  const left = 5+96*a, right = 101+96*b;
  const hover = beat(f,21,36)-beat(f,switchAt,switchAt+18);
  const click = press(f,switchAt);
  const labels = ['1.8.1','1.9.1'].map((v,i) =>
    <span key={v} style={{width:96,textAlign:'center',fontSize:19,fontWeight:600,
      letterSpacing:'-.45px',transform:`scale(${1-(i ? .075 : 0)*click})`}}>{v}</span>);
  const row: React.CSSProperties = {...pos,inset:0,display:'flex',alignItems:'center',padding:'0 5px'};
  return <div style={{...pos,top:674,height:52,left:0,right:0,display:'flex',justifyContent:'center',
    alignItems:'center',gap:24,opacity:beat(f,-36,-9)-beat(f,joinAt+13,joinAt+41)}}>
    <div style={{display:'flex',gap:10,alignItems:'center',fontWeight:600,fontSize:26,letterSpacing:'-1.15px',color:'white'}}>
      <Img src={staticFile('loop/lamps.svg')} style={{width:33}}/>Crenel
    </div>
    <div style={{position:'relative',width:202,height:48,borderRadius:30,background:'rgba(8,15,17,.68)',
      boxShadow:'0 5px 14px #0002,inset 0 0 0 1px #fff3'}}>
      <div style={{...pos,top:5,left:101,width:96,height:38,borderRadius:21,background:'#fff',opacity:.12*hover}}/>
      <div style={{...row,color:'#ced3d5'}}>{labels}</div>
      <div style={{...pos,top:5,left,width:right-left,height:38,borderRadius:21,
        background:'linear-gradient(#fff,#e5eaed)',boxShadow:'0 2px 6px #0004,inset 0 0 0 1px #fff9'}}/>
      <div style={{...row,color:'#141819',clipPath:`inset(5px ${202-right}px 5px ${left}px round 21px)`}}>{labels}</div>
    </div>
  </div>;
}

function Pointer({f}: {f:number}) {
  // Short move to the new version, then a longer wrist arc with a small
  // correction at the button. Translation is subpixel, even at low speed.
  const move = beat(f,4,35);
  const reach = .81*beat(f,joinAt-76,joinAt-34)+.19*beat(f,joinAt-60,joinAt-18);
  const correction = settle(f,joinAt-36,24,.92);
  const down = press(f,switchAt)+press(f,joinAt);
  const x = lerp(361,466,move)-322*reach-58*Math.sin(Math.PI*reach)+11*correction-5*beat(f,31,45);
  const y = lerp(711,705,move)-10*Math.sin(Math.PI*move)-488*reach-8*correction;
  return <svg viewBox="-3 -3 32 40" width="32" height="40" style={{...pos,top:0,left:0,
    transformOrigin:'3px 3px',transform:`translate(${x-3}px,${y-3}px) scale(${1-.14*down})`,
    opacity:beat(f,-21,-3)-beat(f,joinAt+8,joinAt+23),filter:'drop-shadow(0 1.6px 1.9px #0009)'}}>
    <path d="M0 0L1 28L7.9 21.6L13.1 33L18.6 30.5L13.2 19.3L23.2 19Z"
      fill="#101112" stroke="white" strokeWidth="1.9" strokeLinejoin="round"/>
  </svg>;
}

function Notch({f}: {f:number}) {
  const open = beat(f,-41,-4)-beat(f,joinAt+8,joinAt+41);
  const wide = beat(f,-44,-18)-beat(f,joinAt+12,joinAt+43);
  const content = beat(f,-36,-6)-beat(f,joinAt+10,joinAt+37);
  const width = lerp(440,lerp(560,496,beat(f,upcomingAt+6,upcomingAt+45)),wide);
  const height = lerp(32,lerp(583,653,beat(f,todayAt+10,todayAt+60)),open);
  const outline = contour(width,height,open);
  const edge = height-82+86*open**6;
  return <>
    <svg width="660" height="750" style={{...pos,filter:`drop-shadow(0 ${3+12*open}px ${7+16*open}px #00152455)`}}>
      <path d={outline}/>
    </svg>
    <AbsoluteFill style={{clipPath:`path('${outline}')`,background:'#000'}}>
      <AbsoluteFill style={{opacity:content,maskImage:`linear-gradient(black ${edge}px, transparent ${edge+110}px)`}}>
        <Calendar f={f}/>
      </AbsoluteFill>
      <div style={{...pos,left:119,top:3,width:422,height:26,overflow:'hidden',
        opacity:1-beat(f,-43,-31)+beat(f,joinAt+26,joinAt+40)}}>
        <Img src={staticFile('redesign/c-meeting-later.webp')} style={{...pos,width:520,maxWidth:'none',top:-3,left:-49,
          clipPath:'inset(0 200px 0 0)'}}/>
        <div style={{...pos,right:5,top:0,height:26,display:'flex',alignItems:'center',gap:4,color:'#909196'}}>
          <Seg text={String(meetingMinutes)} h={13}/>
          <span style={{fontSize:11,fontWeight:500}}>min</span>
        </div>
      </div>
    </AbsoluteFill>
  </>;
}


export const DesignLoop: React.FC<{samples?:number}> = ({samples=1}) => {
  const index = useCurrentFrame();
  // Subframes are centred within half a frame of exposure (180° shutter).
  const frame = Math.floor(index/samples) + ((index%samples+.5)/samples-.5)*.5;
  const f = frame >= loopFrames-47 ? frame-loopFrames : frame;
  return <AbsoluteFill className="promo" style={{background:'#b7d2de',overflow:'hidden'}}>
      <AbsoluteFill style={{width:660,height:750,transform:'scale(2)',transformOrigin:'0 0'}}>
        <Img src={art('sky')} style={{width:660,height:750,objectFit:'cover'}}/>
        <AbsoluteFill style={{background:'linear-gradient(165deg,#c9f7ff77,#72b5d13d 53%,#10333e42 87%)'}}/>
        <Notch f={f}/>
        <Versions f={f}/>
        <Pointer f={f}/>
      </AbsoluteFill>
    </AbsoluteFill>;
};
