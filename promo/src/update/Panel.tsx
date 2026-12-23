import React from 'react';
import { Img, staticFile } from 'remotion';
import { clamp01, fade, lerp, noise, prog, useF } from '../lib';
import {FrameContext, EASE} from '../lib';
import {MeetingEars} from '../notch/Closed';
import {TodayPanel} from '../notch/Panels';
import {SPRITE} from '../design/sprite';
import {Seg} from '../design/hud';
import {native, Reveal} from './Reveal';
import { camera, pointer, shape, T } from './timing';

export const art = (name: string) => staticFile('update/' + name);
const abs: React.CSSProperties = { position: 'absolute' };
const black = '#030303';

export const Light: React.FC<{frame: number; width: number}> = ({frame, width}) => (
  <Img src={art('light-' + Math.min(40, Math.max(0, frame)) + '.png')} style={{width}} />
);

const Cursor = () => {
  const f = useF();
  const at = pointer(f);
  if (!at) return null;
  const press = Math.max(...[292, 330, 368, 528].map(t => clamp01(1 - Math.abs(f-t)/4)));
  return <svg width="22" height="32" viewBox="0 0 22 32" style={{...abs, top: at.y - 3, left: at.x - 4, opacity: at.opacity,
    transformOrigin:'4px 3px', transform:`scale(${1 - .2 * press})`,filter:'drop-shadow(0 2px 2px #0008)'}}>
    <path d="M4 3 L4 25 L9.2 20.2 L12.6 28.2 L16 26.7 L12.7 18.9 L19.6 18.9 Z" fill="#000" stroke="#fff" strokeWidth="1.6" strokeLinejoin="round"/>
  </svg>;
};

// The black masks uncover the real typeset lines, word by word.
const Transcript = () => {
  const f = useF();
  const elapsed = f - T.record;
  return <>
    <Img src={art('time-'+ (744 + Math.min(4, Math.floor(elapsed/30)))+'.png')} style={{...abs,left:18,top:87,width:116}} />
    <div style={{...abs,left:397,top:51,width:16,height:16,background:black}}>
      <div style={{margin:4,width:8,height:8,borderRadius:8,background:'#ff584f',boxShadow:`0 0 ${4+4*Math.sin(f*.21)}px #ff534b`}} />
    </div>
    {[0,1].map(row => {
      const energy = .22 + .6 * noise(f * .18, 27 + row) + .13 * Math.sin(f*.4 + row);
      return <div key={row} style={{...abs,left:316,top:94+22*row,width:162,height:12,background:black,display:'flex',alignItems:'center',gap:2,paddingLeft:2}}>
        {Array.from({length: 26}, (_,i) => <div key={i} style={{width:4,height:8, background:i<18?'#ffb45c':'#ff684e', opacity:i/26<energy?1:.16}} />)}
      </div>;
    })}
    {[[222, 425, 35, 73, 119, 143, 171, 195, 269], [283, 472, 37, 69, 99, 135]].map(([top,start,...ends]) =>
      <React.Fragment key={top}>
        <div style={{...abs,left:15,top,width:180,height:19,background:black,opacity:1-prog(f,start-10,start)}} />
        <div style={{...abs,left:15,top:top+20,width:290,height:28,background:black,
          clipPath:`inset(0 0 0 ${ends.reduce((x,v,i)=>lerp(x,v,prog(f,start+i*6,start+i*6+3)),0)}px)`}} />
      </React.Fragment>)}
  </>;
};

function Layer({from, to, children}:React.PropsWithChildren<{from:number;to:number}>) {
  const f = useF();
  if (f < from || f > to+6) return null;
  return <div style={{...abs, inset:0, opacity:fade(f,from,to-1,7,7,0),
    transform:`translateY(${-10*(1-prog(f,from,from+12))}px)`}}>{children}</div>;
}

// The gallery uses "Day 1", "Day 2" as fixtures. Keep the native day labels
// and substitute sample titles for the three appointments in the film.
function Agenda() {
  const f = useF();
  const scroll = prog(f,210,240,EASE.camera);
  return <>
    <Img src={native('today-week')} style={{width:496,clipPath:'inset(0 0 609px 0)'}}/>
    <div style={{...abs,top:79,width:496,height:433,overflow:'hidden'}}>
      <div style={{transform:`translateY(${-79-176*scroll}px)`,background:'#000'}}>
        <Img src={native('today-week')} style={{width:496}}/>
        {['Weekly sync','Team offsite','Launch review'].map((title,i)=>
          <div key={title} style={{...abs,left:136,top:564+i*43,width:204,height:30,
            lineHeight:'30px',paddingLeft:4,background:'#000',fontSize:13,fontWeight:500}}>{title}</div>)}
      </div>
      <div style={{...abs,top:0,left:0,right:0,height:15,background:'linear-gradient(black, transparent)'}}/>
    </div>
  </>;
}

function EditTask() {
  const f = useF();
  const change = prog(f,368,377);
  return <>
    <Img src={native('task')} style={{width:496}}/>
    <div style={{...abs,top:140,left:141,width:164,height:34,background:'black',fontSize:13,fontWeight:500}}>
      <div style={{...abs,top:4,left:6+60*change,width:60+21*change,height:25,borderRadius:14,background:'#202123'}}/>
      <span style={{...abs,left:17,top:7}}>Today</span>
      <span style={{...abs,left:76,top:7}}>Tomorrow</span>
    </div>
  </>;
}

function Note() {
  const f = useF();
  return <>
    <Img src={native('note')} style={{width:496,clipPath:'inset(0 0 281px 0)'}}/>
    <div style={{...abs,top:99,left:20,fontSize:14}}>We’ll test the prototype with six people on Friday.</div>
    <div style={{...abs,top:134,width:496,height:212,overflow:'hidden'}}>
      <Img src={native('note-brief')} style={{...abs,top:-53,width:496}}/>
      <div style={{...abs,inset:0,background:'black',opacity:1-prog(f,544,557)}}/>
      <div style={{...abs,top:84,bottom:0,width:496,background:'black',opacity:1-prog(f,567,581)}}/>
      <div style={{...abs,top:140,left:16,width:164,height:23,borderRadius:7,background:'#ffb45c',opacity:.17*fade(f,580,632,9,12,0)}}/>
    </div>
    <Img src={native('note')} style={{...abs,bottom:0,width:496,clipPath:'inset(310px 0 0 0)'}}/>
  </>;
}

export function Notch() {
  const f = useF();
  const {w,h} = shape(f);
  const radius = lerp(9,24,clamp01((h-32)/166));
  return <div style={{...abs,top:0,left:960,transformOrigin:'0 0',transform:`scale(${camera(f)})`}}>
    {[-1,1].map(side => <div key={side} style={{...abs,left:side<0?-w/2-12:w/2-.25,width:12.5,top:0,height:12,
      background:`radial-gradient(circle at ${side<0?0:100}% 100%, transparent 11px, ${black} 12px)`}} />)}
    <div style={{...abs, top:-1,left:-w/2, width:w,height:h+1,overflow:'hidden',background:'#000',
      boxShadow:'0 14px 30px #0005, 0 3px 8px #0003',borderRadius:`0 0 ${radius}px ${radius}px`}}>
      <Layer from={-14} to={T.closed}>
        <Reveal at={T.redesign} before={<FrameContext.Provider value={190}>
          <div dangerouslySetInnerHTML={{__html:SPRITE}}/>
          <div style={{...abs,top:0,left:'50%',transform:'translateX(-50%)'}}><TodayPanel minutes={12}/></div>
        </FrameContext.Provider>}>
          <Agenda/>
        </Reveal>
      </Layer>
      <Layer from={T.closed} to={T.week}>
        <div style={{...abs,width:440,left:'50%',top:0,height:32,overflow:'hidden',transform:'translateX(-50%)'}}>
          <div style={{...abs,inset:0,opacity:1-prog(f,129,139)}}>
            <div dangerouslySetInnerHTML={{__html:SPRITE}}/>
            <MeetingEars minutes={12}/>
          </div>
          <div style={{...abs,inset:0,opacity:prog(f,129,139)}}>
          <Img src={native('c-meeting-later')} style={{...abs,width:520,maxWidth:'none',left:-40}}/>
          <div style={{...abs,top:1,right:7,width:106,height:30,display:'flex',alignItems:'center',justifyContent:'flex-end',
            paddingRight:8,gap:5,color:'#96989f',background:black,fontSize:12}}><Seg text="12" h={13}/>min</div>
          </div>
        </div>
      </Layer>
      <Layer from={T.week} to={T.tasks}><Agenda/></Layer>
      <Layer from={T.tasks} to={T.edit}><Img src={native('tasks')} style={{width:496}}/></Layer>
      <Layer from={T.edit} to={T.record}><EditTask/></Layer>
      <Layer from={T.record} to={T.note}><Img src={art('record.webp')} style={{width:496}}/><Transcript/></Layer>
      <Layer from={T.note} to={T.desktop}><Note/></Layer>
    </div>
    <Cursor/>
  </div>;
}
