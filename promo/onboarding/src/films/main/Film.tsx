// Onboarding filmi: prototipin kendisi (public/prototype.html) kare kare oynatılır; film kamerayı, imleci ve sesi ekler.
import React from 'react';
import { AbsoluteFill, continueRender, delayRender, Freeze, Sequence, staticFile, useCurrentFrame } from 'remotion';
import { cursorAt, follow, live, Music, settle, type CursorKey } from '../../kit';
import targets from './targets.json';
import { FPS, PRESSES, SCORE, T } from './timeline';

const W = 1000; // prototipin masaüstü genişliği (css px)
const H = 940;
const FRAME = 1200; // kare, X gönderisi için
const Z = 2.6; // prototip bu yoğunlukta çizilir, kamera yalnızca küçültür: yazı her karede keskin ve titremesiz

type Proto = Window & { __film?: { load: (s: unknown) => void; seek: (f: number) => Promise<void>; frame: number } };

const Prototype: React.FC = () => {
  const frame = useCurrentFrame();
  const ref = React.useRef<HTMLIFrameElement>(null);
  const queue = React.useRef<Promise<void>>(Promise.resolve());
  const loaded = React.useRef<{ p: Promise<void>; go: () => void } | null>(null);
  if (!loaded.current) {
    let go = () => {};
    const p = new Promise<void>((r) => (go = r));
    loaded.current = { p, go };
  }
  const setup = () => {
    const w = ref.current!.contentWindow as Proto;
    w.document.documentElement.style.setProperty('zoom', String(Z));
    w.__film!.load(SCORE);
  };
  React.useLayoutEffect(() => {
    const h = delayRender(`prototip ${frame}`, { timeoutInMilliseconds: 110000 });
    queue.current = queue.current.then(async () => {
      await loaded.current!.p;
      const el = ref.current!;
      if ((el.contentWindow as Proto).__film!.frame > frame) {
        await new Promise<void>((r) => {
          el.addEventListener('load', () => r(), { once: true });
          el.contentWindow!.location.reload();
        });
        setup();
      }
      await (el.contentWindow as Proto).__film!.seek(frame);
      continueRender(h);
    });
  }, [frame]);
  return (
    <iframe
      ref={ref}
      src={staticFile('prototype.html')}
      onLoad={() => {
        setup();
        loaded.current!.go();
      }}
      style={{ position: 'absolute', left: 0, top: 0, width: W * Z, height: H * Z, border: 0 }}
    />
  );
};

/* ---- kamera: görünen genişlik (css px). Üst kenar hep ekranın üst kenarıdır, çentik oradan sarkar. ---- */
const L = Math.log;
const WIDTH: [number, number][] = [
  [0, 800],
  [4, 604],
  [T.google - 16, 648], // izin penceresi kadraja girsin
  [T.allowCal + 6, 596],
  [T.settings - 16, 704], // Internet Accounts penceresi
  [T.calendars + 34, 592],
  [T.mic - 16, 648],
  [T.allowCall + 10, 592],
  [T.fnAsk - 16, 648],
  [T.allowKey + 10, 580],
  [T.fnHold + 6, 560], // konuşurken yaklaş
  [T.fnUp + 30, 590],
  [T.toReady + 24, 572],
  [T.toReady + 84, 556],
  [T.strip + 10, 500],
  [T.strip + 70, 462],
];
const camera = (f: number) => {
  const half = 34;
  const story = 0.035 * settle(f, T.open + 60, 560) * (1 - settle(f, T.start, 50)); // sahneler geçerken ağır bir yaklaşma
  const w = Math.min(W, Math.exp(follow(f, WIDTH.map(([a, b]) => [a, L(b)] as const), half) - story));
  const room = (W - w) / 540;
  const idle = live(f, { fps: FPS, drift: 4, push: 0, roll: 0 });
  const scale = FRAME / w;
  return { scale, x: FRAME / 2 - (W / 2 + idle.x * room) * scale };
};

/* ---- imleç ---- */
const AIM: Record<string, [number, number]> = {
  start: [20, 7], google: [20, 18], allowCal: [16, 5], settings: [36, 7], account: [-60, 6], calendars: [164, 4],
  toSound: [22, 7], mic: [84, 5], allowMic: [16, 5], call: [84, 5], allowCall: [16, 5], toType: [22, 7],
  fnAsk: [20, 22], allowKey: [16, 5], fnHold: [20, 22], fnUp: [20, 22], toReady: [22, 7],
};
const spot = (id: string) => {
  const t = (targets as Record<string, { x: number; y: number }>)[id];
  return { x: t.x + AIM[id][0], y: t.y + AIM[id][1] };
};
const minJerk = (t: number) => t * t * t * (10 - 15 * t + 6 * t * t);
const ENTER = { f: T.start - 104, x: 770, y: 560 };
const LEAVE = { from: T.toReady + 26, to: T.toReady + 104, x: 760, y: 540 };
// beklerken imleç çentiğin yanında durur, içeriği kapatmaz
const REST: Record<string, { f: number; x: number; y: number }> = {
  allowCal: { f: T.allowCal + 84, x: 712, y: 462 },
  calendars: { f: T.calendars + 104, x: 712, y: 450 },
  allowCall: { f: T.allowCall + 84, x: 712, y: 462 },
};
const KEYS: CursorKey[] = [ENTER];
for (const p of PRESSES) {
  const a = KEYS[KEYS.length - 1];
  const b = spot(p.id);
  const arrive = p.f - 14;
  const len = Math.hypot(b.x - a.x, b.y - a.y);
  if (len < 1) continue;
  const dur = Math.min(arrive - a.f - 24, 40 + len * 0.09);
  KEYS.push({ f: Math.round(arrive - (a === ENTER ? arrive - ENTER.f : dur)), x: a.x, y: a.y }, { f: arrive, ...b, curve: minJerk });
  const r = REST[p.id];
  if (r) KEYS.push({ f: p.f + 16, ...b }, { ...r, curve: minJerk });
}
const last = KEYS[KEYS.length - 1];
KEYS.push({ f: LEAVE.from, x: last.x, y: last.y }, { f: LEAVE.to, x: LEAVE.x, y: LEAVE.y, curve: minJerk });

const Pointer: React.FC = () => {
  const f = useCurrentFrame();
  if (f < ENTER.f || f > LEAVE.to) return null;
  const { x, y } = cursorAt(f, KEYS);
  let press = 0;
  for (const p of PRESSES) {
    if (p.hold === 'up') continue;
    const up = p.id === 'fnHold' ? T.fnUp : p.hold ? p.f + 8 : p.f;
    press = Math.max(press, settle(f, p.f - 8, 2.4) - settle(f, up, 5));
  }
  const show = settle(f, ENTER.f, 9) * (1 - settle(f, LEAVE.to - 46, 10));
  return (
    <svg
      width={20 * Z}
      height={28 * Z}
      viewBox="-2 -2 20 28"
      style={{
        position: 'absolute', left: 0, top: 0, opacity: show, transformOrigin: `${2 * Z}px ${2 * Z}px`,
        transform: `translate(${(x - 2) * Z}px, ${(y - 2) * Z}px) scale(${1 - 0.14 * press})`,
        filter: `drop-shadow(0 ${1.6 * Z}px ${2.2 * Z}px rgba(0,0,0,.42))`, overflow: 'visible',
      }}
    >
      <path d="M0 0V17.4L4 13.6L6.6 19.8L9.6 18.5L7.1 12.5H12.6Z" fill="#0b0b0c" stroke="#fff" strokeWidth={1.3} strokeLinejoin="round" />
    </svg>
  );
};

export const JOINS: { at: number; len: number }[] = [T.start, T.allowCal, T.calendars + 29, T.toSound, T.toType, T.toReady, T.strip].map((at) => ({ at, len: 36 }));

const Scene: React.FC<{ cover?: boolean }> = ({ cover }) => {
  const c = camera(useCurrentFrame());
  return (
    <AbsoluteFill style={{ background: '#d6d7da', overflow: 'hidden' }}>
      <div
        style={{
          position: 'absolute', left: 0, top: 0, width: W * Z, height: H * Z, transformOrigin: '0 0', willChange: 'transform',
          transform: `translate3d(${c.x}px, 0, 0) scale(${c.scale / Z})`,
        }}
      >
        <Prototype />
        {cover ? null : <Pointer />}
      </div>
      <Music src="music/ambience.wav" volume={1} />
    </AbsoluteFill>
  );
};

/** İlk kare kapaktır: X gönderide küçük resim olarak onu gösterir. Takvim adımı, izin penceresinden önce, imleçsiz. */
const COVER = T.google - 24;
export const Film: React.FC<{ silent?: boolean }> = () =>
  useCurrentFrame() === 0 ? (
    <Freeze frame={COVER}>
      <Scene cover />
    </Freeze>
  ) : (
    <Sequence from={1}>
      <Scene />
    </Sequence>
  );

export const duration = T.end + 1;
