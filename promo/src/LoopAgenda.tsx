import React from 'react';
import {beat, Ink, pos} from './LoopElements';
import {lerp} from './lib';

// The two lists use different time columns. Keep the time centred on
// the outgoing tile, then roll the label in as its case contracts.
function Time({f, gym}: {f:number; gym:boolean}) {
  const p = beat(f,15,38);
  const y = gym ? 430 : 388;
  const tile = gym ? 372 : 266;
  const flip = beat(f,1,18);
  return <>
    <Ink source="old" box={[70,tile,53,47]} x={70+25*p} y={y-23}
      style={{clipPath:`inset(${15*flip}px 0 round 8px)`}} roll={-33*flip} level={1-flip}/>
    <Ink box={[100,y-11,45,22]} x={lerp(78,100,p)} roll={20*(1-p)} level={p}/>
  </>;
}

function LaterRow({f,gym=false}: {f:number; gym?:boolean}) {
  const y = gym?430:388;
  const move = beat(f,1,49);
  const indent = beat(f,6,42);
  const align = beat(f,7,48);
  const bar = beat(f,40,56);
  const pin = beat(f,38,58);
  const labelX = lerp(127,172,indent);
  const locX = lerp(127,gym?503:445,align);
  // Text runs on its original baseline until it clears the title.
  const locY = y+lerp(7,-11,beat(f,25,48));
  const dy = lerp(gym?-37:-98,0,move);
  return <div style={{...pos,inset:0,transform:`translateY(${dy}px)`}}>
    <Time f={f} gym={gym}/>
    <Ink source="old" box={[534, gym?377:274,60,30]} y={y-15} level={1-beat(f,0,20)}
      roll={-14*beat(f,0,20)}/>
    <Ink box={[172,y-11,gym?37:118,22]} x={labelX} y={y-11-8*(1-align)}
      scale={lerp(.94,1,indent)} level={gym?lerp(.48,1,move):1}/>
    <Ink box={[gym?503:445,y-11,gym?58:116,22]} x={locX} y={locY}
      scale={lerp(.86,1,align)} level={.6+.4*align}/>
    <Ink box={[gym?482:425,y-10,18,20]} level={pin}
      style={{transformOrigin:'center bottom'}} scale={.6+.4*pin}/>
    <div style={{...pos,left:160,top:y-8,width:3,height:16,borderRadius:2,
      background:'#84aaff',transform:`scaleY(${bar})`,boxShadow:`0 0 ${8*bar*(1-pin)}px #7ca8ff88`}}/>
  </div>;
}

function Invitation({f}: {f:number}) {
  const lift=beat(f,0,14), front=lift*(1-beat(f,40,65));
  const move=beat(f,8,44);
  const fold=beat(f,5,30);
  const answer=beat(f,31,60);
  const change=beat(f,20,42);
  const x=lerp(116,110,fold), y=lerp(274,280,fold);
  return <div style={{...pos,inset:0,transform:`translateY(${52*(1-move)}px)`}}>
    {/* A temporary native hover surface occludes the other row only at
        the crossover. No two titles are ever composited on top of each other. */}
    <div style={{...pos,top:258,left:68,width:524,height:64,borderRadius:14,opacity:front,
      background:'linear-gradient(110deg,#202124,#141416)',boxShadow:'0 5px 14px #0009,inset 0 0 0 1px #ffffff12'}}/>
    <Ink source="old" box={[70,316,56,52]} color level={1-fold}
      style={{transformOrigin:'center',transform:`translate(${70+8*fold}px,264px) scale(${1-.65*fold})`}}/>
    <Ink source="old" box={[126,343,105,21]} y={291} roll={-20*change} level={1-change} color/>
    <Ink source="old" box={[545,324,50,30]} y={272} roll={-22*change} level={1-change} color/>
    <Ink box={[126,266,84,25]} x={128-2*move} y={267.5-1.5*move} color/>
    <Ink box={[126,291,185,24]} roll={21*(1-change)} level={change} color/>
    <Ink box={[99,266,24,25]} level={fold} scale={.65+.35*fold} color/>
    <div style={{...pos,left:x-3,top:y-3,width:6,height:6,borderRadius:4,background:'#ffba57',
      boxShadow:'0 0 9px #ffab3d',opacity:lift*(1-beat(f,23,44))}}/>
    <Ink box={[341,276,55,28]} level={answer} roll={10*(1-answer)} color/>
    <div style={{...pos,top:273,left:558-lerp(32,155,answer),height:34,
      width:lerp(32,155,answer),borderRadius:18,overflow:'hidden',opacity:beat(f,30,44),background:'#0e0e0f',
      boxShadow:'inset 0 0 0 1px #ffffff1a'}}>
      <Ink box={[421,278,130,24]} x={18} y={5} level={beat(f,48,60)} roll={12*(1-beat(f,48,60))} style={{filter:'contrast(1.12)'}} color/>
    </div>
  </div>;
}

export function Today({f}: {f:number}) {
  if(f<=0) return <Ink source="old" box={[50,245,560,175]}/>;
  if(f>=73) return <Ink box={[82,249,496,201]}/>;
  const cross = beat(f,10,37);
  const line = beat(f,37,65);
  return <>
    <Ink source="old" box={[50,245,560,20]} roll={-19*cross} level={1-cross}/>
    <LaterRow f={f-4} gym/>
    <LaterRow f={f}/>
    <Ink box={[96,332,106,28]} level={beat(f,36,54)} roll={14*(1-beat(f,36,54))}/>
    <div style={{...pos,left:102,top:408,width:456*line,height:.5,background:'#ffffff25'}}/>
    <Invitation f={f}/>
    <Ink box={[82,249,496,201]} level={beat(f,63,73)}/>
  </>;
}

function FutureRow({f, second}: {f:number; second:boolean}) {
  const p=beat(f,0,40), date=beat(f,7,26);
  const start=second?571:510, end=second?622:579;
  const y=lerp(start,end,p);
  const oldTop=second?512:450;
  const align=beat(f,33,49);
  const final=beat(f,27,46);
  return <>
    <Ink source="old" box={[70,oldTop,54,51]} y={y-17-6*p} x={70+27*p}
      style={{clipPath:`inset(${date*16}px 0 round 9px)`}} roll={-24*date} level={1-date}/>
    <Ink box={[100,end-12,82,24]} y={y-12} x={lerp(87,100,date)}
      level={beat(f,19,35)} roll={20*(1-beat(f,19,35))}/>
    <Ink box={[217,end-13,116,26]} x={lerp(127,217,p)} y={y-13}/>
    <Ink source="old" box={[126,second?540:477,104,18]} y={y+10} roll={-16*beat(f,2,18)} level={1-beat(f,2,18)}/>
    {!second && <Ink source="old" box={[554,464,42,25]} y={y-4} level={1-date} roll={-17*date}/>}
    <div style={{...pos,left:207,top:y-8,width:3,height:16*align,background:'#84aaff',borderRadius:2}}/>
    <Ink box={[497,end-12,67,24]} y={y-12} level={final} roll={17*(1-final)}/>
  </>;
}

export function Upcoming({f,shift}: {f:number; shift:number}) {
  if(f<=0) return <Ink source="old" box={[50,420,560,163]} y={420+42*shift}/>;
  if(f>=60) return <Ink box={[82,451,496,202]}/>;
  const place=beat(f,0,35), mic=beat(f,12,32), record=beat(f,15,42);
  const label=beat(f,20,42);
  return <>
    <Ink source="old" box={[50,420,560,30]} y={462+48*place} level={1-beat(f,1,21)}/>
    <Ink box={[96,523,126,33]} y={523-14*(1-place)} level={label} roll={14*(1-label)}/>
    <FutureRow f={f} second={false}/>
    <FutureRow f={f-5} second/>
    <div style={{...pos,left:102,top:600,height:.5,width:456*beat(f,27,55),background:'#ffffff24'}}/>
    <Ink box={[99,471,19,27]} scale={.6+.4*mic} level={mic}/>
    <Ink box={[120,471,52,27]} reveal={mic} x={112+8*mic}/>
    <div style={{...pos,left:476,top:469,width:33+49*record,height:33,opacity:beat(f,14,27),
      borderRadius:20,boxShadow:'inset 0 0 0 1px #ffffff1c',background:'#0c0c0c',overflow:'hidden'}}>
      <Ink box={[485,477,14,17]} x={9} y={8} style={{filter:'contrast(1.11)'}} color/>
      <Ink box={[501,475,47,21]} x={25} y={6} level={beat(f,31,43)} style={{filter:'contrast(1.11)'}} color/>
    </div>
    <Ink box={[82,451,496,202]} level={beat(f,51,60)}/>
  </>;
}
