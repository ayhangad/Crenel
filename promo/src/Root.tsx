import { Blueprint } from './Blueprint';
import React from 'react';
import { Composition, Still } from 'remotion';
import { FontGate } from './fonts';
import { DesignLoop, loopFrames, shutterSamples } from './DesignLoop';
import { Film } from './update/Film';
import { Promo } from './Promo';
import { Poster } from './Poster';
import { ILLUSTRATION, Illustration } from './Illustration';
import { DURATION } from './timeline';

const Gated = (C: React.FC) => () => <FontGate><C /></FontGate>;

export const Root: React.FC = () => (
  <>
    <Composition id="Blueprint" component={Gated(Blueprint)} durationInFrames={350} fps={60} width={1200} height={1200} />
    <Composition id="DesignLoop" component={Gated(DesignLoop)} durationInFrames={loopFrames} fps={60} width={1320} height={1500} />
    <Composition id="DesignLoopShutter" component={Gated(() => <DesignLoop samples={shutterSamples} />)}
      durationInFrames={loopFrames*shutterSamples} fps={60*shutterSamples} width={1320} height={1500} />
    <Composition id="CrenelUpdate" component={Gated(Film)} durationInFrames={1020} fps={30} width={1920} height={1080} />
    <Still id="UpdatePoster" component={Gated(() => <Film still />)} width={1920} height={1080} />
    <Composition id="CrenelPromo" component={Gated(Promo)} durationInFrames={DURATION} fps={30} width={1920} height={1080} />
    <Still id="Poster" component={Gated(Poster)} width={1920} height={1080} />
    <Still id="Illustration" component={Gated(Illustration)} {...ILLUSTRATION} />
  </>
);
