import React from 'react';
import {AbsoluteFill, Img, staticFile, useCurrentFrame} from 'remotion';
import {EASE, FrameContext, fade, lerp, prog, shapeSpring, useF} from '../lib';
import {art, Light, Notch} from './Panel';
import {native, Reveal} from './Reveal';
import {T} from './timing';

const abs: React.CSSProperties = {position:'absolute'};
const captions: [number, number, number, number, string][] = [
  [0, 93, 892, 94, 'Crenel. Redesigned.'],
  [111, 173, 765, 74, 'A quieter countdown.'],
  [193, 282, 924, 64, 'Upcoming is back in the notch.'],
  [300, 398, 920, 66, 'Edit tasks right in the notch.'],
  [418, 520, 917, 67, 'Live transcripts, on your Mac.'],
  [539, 642, 919, 63, 'Decisions and task details are back.'],
  [665, 765, 929, 70, 'A new look on desktop, too.'],
  [789, 881, 930, 64, 'One question. Search every meeting.'],
];

function Headline({line}: {line: typeof captions[number]}) {
  const f = useF();
  const [from, to, top, fontSize, text] = line;
  if (f < from || f > to+9) return null;
  const out = prog(f,to,to+9);
  return <div style={{...abs, top, width:'100%', display:'flex', justifyContent:'center', gap:'.23em', fontSize,
    letterSpacing:'-.054em', fontWeight:600, lineHeight:1.06, opacity:1-out, transform:`translate(${from===0?274*(1-prog(f,12,36,EASE.camera)):0}px,${-16*out}px)`,
    textShadow:'0 4px 25px #0004'}}>
    {text.split(' ').map((word, i) => {
      const enter = from === 0 ? (i ? 23 : -12) : from+2*i;
      const reveal = prog(f,enter,enter+15);
      return <span key={i} style={{color:from===0 && i===1?'#78f1dc':'inherit',opacity:reveal,transform:`translateY(${(1-reveal)*30}px)`,filter:`blur(${6*(1-reveal)}px)`}}>{word}</span>;
    })}
  </div>;
}

function Desktop() {
  const f = useF();
  if (f < T.desktop || f > T.end+8) return null;
  const entry = shapeSpring(f - T.desktop);
  const exit = prog(f,883,907,EASE.camera);
  const resize = prog(f,685,712,EASE.camera);
  const ask = prog(f,T.ask,T.ask+14);
  const zoom = prog(f,777,812,EASE.camera);
  const scale = 1.01 + .1*entry + .58*zoom - .2*exit;
  const height = lerp(650,746,resize);
  return <div style={{...abs,top:471,left:960,width:1060,height,overflow:'hidden',borderRadius:18,
    opacity:prog(f,654,668)*(1-exit),transform:`translate(-50%,-50%) translate(${-8*zoom}px,${(1-entry)*162 + exit*175+217*zoom}px) scale(${scale})`,
    maskImage:'linear-gradient(to bottom,black 0%,black '+(100-zoom*40)+'%,transparent '+(131-zoom*63)+'%)',
    boxShadow:'0 22px 60px #0008,0 0 0 1px #1115'}}>
    <Reveal at={685} before={<Img src={staticFile('desktop-today.png')} style={{width:1060}}/>}>
      <Img src={native('d-today')} style={{width:1060}}/>
      {f >= T.ask && <div style={{...abs,inset:0,opacity:ask}}>
        <Img src={native('d-ask')} style={{width:1060}}/>
        <div style={{...abs,left:259,top:207,width:774,height:162,background:'#1d1e20',opacity:1-prog(f,798,814)}}/>
        <div style={{...abs,left:264,top:247,width:755,height:117,background:'#1d1e20',opacity:1-prog(f,813,826)}}/>
      </div>}
    </Reveal>
  </div>;
}

function EndCard() {
  const f = useF();
  if (f < 885) return null;
  const rise = (start: number) => {
    const t = prog(f,start,start+18);
    return {opacity:t,transform:`translateY(${(1-t)*26}px)`};
  };
  return <AbsoluteFill style={{alignItems:'center',background:'radial-gradient(ellipse 53% 65% at 50% 30%,#0b2524,#090a0b 85%)',opacity:prog(f,885,904,EASE.camera)}}>
    <div style={{...abs,top:85,opacity:prog(f,894,904),transform:`scale(${lerp(.94,1.05,prog(f,895,1019))})`}}>
      <Light frame={f-894} width={1180}/>
    </div>
    <div style={{...abs,top:473,fontSize:145,lineHeight:1,fontWeight:600,letterSpacing:'-.065em',...rise(906)}}>Crenel 1.9.1</div>
    <div style={{...abs,top:656,fontSize:54,fontWeight:500,color:'#ced3d4',letterSpacing:'-.045em',...rise(917)}}>Redesigned for Mac.</div>
    <div style={{...abs,top:829,fontSize:38,letterSpacing:'-.03em',color:'#79efda',fontWeight:500,...rise(929)}}>crenel.ayhan.fyi</div>
  </AbsoluteFill>;
}

export const Film: React.FC<{still?:boolean}> = ({still}) => {
  const frame = useCurrentFrame();
  const f = still ? 78 : frame;
  const zoom = 1.07 + .045 * Math.sin(.012 * f + .5);
  return <FrameContext.Provider value={f}>
    <AbsoluteFill className="promo" style={{background:'#090a0b',color:'#f5f5f5',overflow:'hidden'}}>
      {f < 906 && <>
        <Img src={art('forest.webp')} style={{...abs,bottom:0,width:1920, transformOrigin:'50% 65%',transform:`scale(${zoom}) translateX(${Math.sin(f*.006)*11}px)`}}/>
        <AbsoluteFill style={{background:'linear-gradient(180deg,#07334844, #051d2422 34%, #04151656 55%, #050a0ee6 97%),radial-gradient(ellipse 72% 120% at 50% 30%, transparent 26%,#02111961)'}}/>
        <Notch/>
        <Desktop/>
        {captions.map(line => <Headline key={line[0]} line={line}/>)}
      </>}
      <EndCard/>
    </AbsoluteFill>
  </FrameContext.Provider>;
};
