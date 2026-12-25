// Filmin tek zaman çizelgesi (60 fps). Sahne, kamera ve imleç karelerini buradan okur.
export const FPS = 60;
export const s = (sec: number) => Math.round(sec * FPS);

/** Karşılama 0,6 sn'de açılır; altı sahne kendi süresiyle kendiliğinden geçer (24,2 sn). */
export const T = {
  open: s(0.6),
  start: s(24.4),
  google: s(27.1),
  allowCal: s(29.0),
  settings: s(33.3),
  account: s(35.1),
  calendars: s(36.7),
  toSound: s(41.0),
  mic: s(42.9),
  allowMic: s(44.4),
  call: s(46.1),
  allowCall: s(47.5),
  toType: s(50.7),
  fnAsk: s(52.6),
  allowKey: s(54.1),
  fnHold: s(55.7),
  fnUp: s(58.3),
  toReady: s(60.3),
  strip: s(62.6),
  end: s(64.8),
} as const;

export type Press = { id: string; f: number; on: string; hold?: 'down' | 'up' };
/** İmlecin bastığı yerler, sırayla. `on` prototipteki öğedir. */
export const PRESSES: Press[] = [
  { id: 'start', f: T.start, on: '#page .btn' },
  { id: 'google', f: T.google, on: '[data-a="brand:google"]' },
  { id: 'allowCal', f: T.allowCal, on: '.sys [data-y]' },
  { id: 'settings', f: T.settings, on: '[data-a="settings"]' },
  { id: 'account', f: T.account, on: '.sys [data-g]' },
  { id: 'calendars', f: T.calendars, on: '.sys [data-c]' },
  { id: 'toSound', f: T.toSound, on: '#page .btn' },
  { id: 'mic', f: T.mic, on: '[data-a="ask:mic"]' },
  { id: 'allowMic', f: T.allowMic, on: '.sys [data-y]' },
  { id: 'call', f: T.call, on: '[data-a="ask:call"]' },
  { id: 'allowCall', f: T.allowCall, on: '.sys [data-y]' },
  { id: 'toType', f: T.toType, on: '#page .btn' },
  { id: 'fnAsk', f: T.fnAsk, on: '#fn', hold: 'down' },
  { id: 'allowKey', f: T.allowKey, on: '.sys [data-y]' },
  { id: 'fnHold', f: T.fnHold, on: '#fn', hold: 'down' },
  { id: 'fnUp', f: T.fnUp, on: '#fn', hold: 'up' },
  { id: 'toReady', f: T.toReady, on: '#page .btn' },
];

/** Prototipe giden olaylar: üstüne gel, bas, bırak. */
export const SCORE = PRESSES.flatMap((p) =>
  p.hold
    ? [{ f: p.f, do: p.hold === 'down' ? 'hold' : 'release' }]
    : [
        { f: p.f - 14, do: 'hover', on: p.on },
        { f: p.f - 6, do: 'down', on: p.on },
        { f: p.f, do: 'click', on: p.on },
      ],
);
