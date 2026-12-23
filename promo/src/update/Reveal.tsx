import React from 'react';
import {staticFile} from 'remotion';
import {clamp01, EASE, prog, useF} from '../lib';

export const native = (name: string) => staticFile('redesign/' + name + '.webp');

// A narrow mint reflection follows the edge between the two versions.
export function Reveal({at, before, children}: React.PropsWithChildren<{at:number;before:React.ReactNode}>) {
  const f = useF();
  const p = prog(f,at,at+27,EASE.camera);
  const edge = 112*p-6;
  return <>
    {p < 1 && before}
    <div style={{position:'absolute',inset:0,overflow:'hidden',background:'#030303',
      clipPath:`polygon(0 0,${edge+6}% 0,${edge-6}% 100%,0 100%)`}}>{children}</div>
    {p > 0 && p < 1 && <div style={{position:'absolute',inset:0,filter:'drop-shadow(0 0 6px #14f0d4) drop-shadow(0 0 16px #14f0d4)',opacity:clamp01(6*Math.min(p,1-p))}}>
      <div style={{position:'absolute',inset:0,background:'#94ffe9',
        clipPath:`polygon(${edge+5.85}% 0,${edge+6.15}% 0,${edge-5.85}% 100%,${edge-6.15}% 100%)`}}/>
    </div>}
  </>;
}
