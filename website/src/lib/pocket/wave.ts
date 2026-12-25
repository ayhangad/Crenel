// The Pocket app's own instruments: the seven-segment clock and the amber wave whose peaks
// travel out from the middle. Sizes are the app's points.
const SEGMENTS = [
  [4, 0, 22, 0, 24, 2, 20, 6, 6, 6, 2, 2], [25, 3, 26, 4, 26, 22, 23, 25, 20, 22, 20, 8], [23, 27, 26, 30, 26, 48, 25, 49, 20, 44, 20, 30],
  [2, 50, 6, 46, 20, 46, 24, 50, 22, 52, 4, 52], [0, 30, 3, 27, 6, 30, 6, 44, 1, 49, 0, 48], [0, 4, 1, 3, 6, 8, 6, 22, 3, 25, 0, 22], [4, 26, 7, 23, 19, 23, 22, 26, 19, 29, 7, 29],
];
const CODES = ['012345', '12', '01643', '01623', '5612', '05623', '056432', '012', '0123456', '015623'];
const lit = (digit: string, i: number) => CODES[+digit].includes(String(i));

/** The clock as SVG; `setClock` switches its segments. */
export function clockSVG(value: string): string {
  let x = 0, parts = '';
  for (const c of value) {
    if (c === ':') { parts += `<circle cx="${x + 4}" cy="18" r="3"/><circle cx="${x + 4}" cy="35" r="3"/>`; x += 14; continue; }
    parts += `<g data-digit transform="translate(${x})">${SEGMENTS.map((p, i) => `<polygon points="${p.join(' ')}"${lit(c, i) ? '' : ' class="off"'}/>`).join('')}</g>`;
    x += 33;
  }
  return `<svg viewBox="-6 -2 ${x + 8} 56" fill="#ffb352" aria-hidden="true"><g transform="matrix(1 0 -.0875 1 4 0)">${parts}</g></svg>`;
}
export function setClock(root: Element, value: string) {
  const digits = value.replace(':', '');
  root.querySelectorAll('[data-digit]').forEach((g, n) => [...g.children].forEach((p, i) => p.classList.toggle('off', !lit(digits[n], i))));
}

const clamp = (x: number, a = 0, b = 1) => (x < a ? a : x > b ? b : x);
/** How loud the sample recording is at `t` seconds: two people, a line every five seconds. */
export function level(t: number): number {
  if (t <= 0) return 0;
  const s = t % 5, talking = clamp(s / .25) * clamp((4.8 - s) / .4);
  return Math.pow(Math.abs(Math.sin(10.4 * t) * Math.cos(23.4 * t)), .85) * (.14 + .86 * talking);
}
const lobe = (u: number, a: number, r: number) => Math.exp(-((u - a) ** 2) / r);
/** The still wave of the ready screen. */
const resting = (u: number, j: number) => Math.min(1, (.05 + .38 * lobe(u, -.32, .003) + .8 * lobe(u, -.15, .0025) + .4 * lobe(u, -.05, .001) + .99 * lobe(u, .05, .0025) + .62 * lobe(u, .22, .004) + .24 * lobe(u, .36, .0018)) * (.54 + .2 * Math.sin(j * 5.4) + .16 * Math.cos(3.76 * j) + .1 * Math.sin(.8 * j)) * 1.1);

export function bar(ctx: CanvasRenderingContext2D, x: number, y: number, half: number, width: number) {
  ctx.beginPath();
  ctx.roundRect(x - width / 2, y - half, width, half * 2, width / 2);
  ctx.fill();
}

/** The wave on the phone, 390 × 112 points. `t` is undefined on the ready screen. */
export function drawPhoneWave(canvas: HTMLCanvasElement, t: number | undefined, paused: boolean) {
  const ctx = canvas.getContext('2d')!;
  const dpr = Math.min(devicePixelRatio || 1, 2), scale = canvas.clientWidth * dpr / 390;
  const width = Math.round(390 * scale), height = Math.round(112 * scale);
  if (!width) return;
  if (canvas.width !== width || canvas.height !== height) { canvas.width = width; canvas.height = height; }
  ctx.setTransform(scale, 0, 0, scale, 0, 0);
  ctx.clearRect(0, 0, 390, 112);
  for (let i = -39; i <= 39; i += 1) {
    const x = 195 + i * 5, u = i * 5 / 390, d = Math.abs(2 * u);
    const amp = paused ? 0 : t === undefined ? resting(u, i) : level(t - d * .52) * (1 - d * d);
    const half = Math.max(.9, amp * 46), alpha = Math.max(0, .95 - (2 * u) ** 4 * .85);
    if (amp > .08) {
      ctx.globalAlpha = alpha * .16;
      ctx.fillStyle = '#ff8a16';
      bar(ctx, x, 50, half + 3, 7);
    }
    ctx.globalAlpha = alpha;
    ctx.fillStyle = half > 27 ? '#ffcb7b' : '#ffad45';
    bar(ctx, x, 50, half, 2.5);
    const tick = i % 5 === 0 ? 7 : 3;
    ctx.globalAlpha = (tick === 7 ? .48 : .2) * alpha;
    ctx.fillStyle = '#fff';
    ctx.fillRect(x - .5, 110 - tick, 1, tick);
  }
  ctx.globalAlpha = 1;
}

/** The same wave across a whole page, spreading from the phone at `cx`. */
export function drawWideWave(ctx: CanvasRenderingContext2D, width: number, cx: number, y: number, t: number, loud: number) {
  const reach = Math.max(cx, width - cx);
  for (let x = cx % 5; x < width; x += 5) {
    const d = Math.abs(x - cx) / reach, amp = level(t - d * 1.15) * Math.pow(1 - d * d, .7), half = Math.max(1, amp * loud);
    ctx.fillStyle = half > loud * .55 ? '#ffcb7b' : '#ffb04e';
    if (amp > .1) { ctx.globalAlpha = .12; bar(ctx, x, y, half + 5, 9); }
    ctx.globalAlpha = amp > .02 ? .95 - d ** 4 * .7 : .22 * (1 - d);
    bar(ctx, x, y, half, 2.3);
  }
  ctx.globalAlpha = 1;
}
