// The setup scenes of the Mac app, drawn for the web. One canvas, one shader: the lines of
// the welcome animation wrap whatever stands on the stage, and what stands there is reeded
// glass lit from its foot. A new scene grows out of the pieces of the one before it.
import fragment from './light.frag?raw';

/** x, y, half width, half height, light, amber, presence, corner radius. */
type Piece = number[];
type Vec4 = [number, number, number, number];
export type View = { x: number; y: number; w: number; h: number };
export type Copy = Record<string, string | string[]>;
type Options = { copy?: Copy; auto?: boolean; holding?: boolean; lv?: number; said?: [string, number][] };
type Pose = { g: Piece[]; u: Vec4 };
type Scene = {
  id: number;
  /** The moment shown when motion is reduced. */
  still?: number;
  fan?: boolean;
  /** The six lamps standing alone, with the resting lines of the welcome animation. */
  home?: boolean;
  pose(t: number, o: Options): Pose;
  words?(t: number, o: Options): void;
  step?(t: number, o: Options, dt: number): void;
};
type Take = {
  name: string; o: Options; t: number; base: number;
  from?: Piece[]; pose?: Piece[]; old?: { name: string; o: Options; t: number };
  fromHome: number; home: number;
};

const SEATS = 8;
const clamp = (x: number, a = 0, b = 1) => (x < a ? a : x > b ? b : x);
const ease = (x: number) => { x = clamp(x); return x * x * (3 - 2 * x); };
const mix = (a: number, b: number, k: number) => a + (b - a) * k;
const spring = (x: number) => 1 - Math.exp(-6.7 * x) * (Math.cos(9 * x) + .74 * Math.sin(9 * x));
// Two people taking turns; the shader has the same two functions.
const turn = (t: number, first: boolean) => clamp(.5 + 1.3 * Math.sin(t * 1.5 + (first ? .6 : 3.7)));
const voice = (t: number, first: boolean) => t < 0 ? 0
  : turn(t, first) * (.35 + .65 * Math.abs(Math.sin(t * (first ? 7.3 : 6.1)) * Math.cos(t * (first ? 2.6 : 3.4))));

const LAMPS = [[-1, -.75, .72], [-1.5, .25, .8], [-.5, .75, .55], [.5, .75, .68], [1, -.75, .60], [1.5, .25, 1]];
const HOME: Piece[] = [1, 0, 2, 3, 4, 5].map((i) => [248 + 20 * LAMPS[i][0], 102 + 20 * LAMPS[i][1], 9.75, 9.75, LAMPS[i][2], 0, 1, 0]);
const SEGMENTS = ['4,0 22,0 24,2 20,6 6,6 2,2', '25,3 26,4 26,22 23,25 20,22 20,8', '23,27 26,30 26,48 25,49 20,44 20,30', '2,50 6,46 20,46 24,50 22,52 4,52', '0,30 3,27 6,30 6,44 1,49 0,48', '0,4 1,3 6,8 6,22 3,25 0,22', '4,26 7,23 19,23 22,26 19,29 7,29']
  .map((points) => points.split(' ').map((p) => p.split(',').map(Number)));
const DIGITS = ['012345', '12', '01643', '01623', '5612', '05623', '056432', '012', '0123456', '015623'];

// The words are drawn into three channels: teal light, quiet light, amber light.
const TEAL = '#0f0', QUIET = '#f00', GOLD = '#00f';
const FONT = '"Geist Variable", -apple-system, BlinkMacSystemFont, sans-serif';

const seats = (pieces: Piece[]): Piece[] => Array.from({ length: SEATS }, (_, i) => {
  const near = pieces[i % pieces.length];
  const e = pieces[i] ? [...pieces[i]] : [...near.slice(0, 6), 0, near[7]];
  e[7] ??= Math.min(e[2], e[3]);
  return e;
});

function createScenes(X: CanvasRenderingContext2D, presence: () => number) {
  function say(s: string, x: number, y: number, size: number, o: { k?: number; c?: string; center?: boolean } = {}) {
    const k = (o.k ?? 1) * presence();
    if (k <= 0) return;
    X.font = `400 ${size}px ${FONT}`;
    X.textAlign = o.center ? 'center' : 'left';
    X.fillStyle = o.c ?? TEAL;
    X.globalAlpha = k;
    X.fillText(s, x, y);
    X.globalAlpha = 1;
  }
  /** The app's own segment figures. */
  function figures(value: string, cx: number, y: number, h: number, colour: string) {
    if (presence() <= 0) return;
    const z = h / 52;
    X.save();
    X.translate(cx - (26 + 34 * (value.length - 1)) * z / 2 + 2.2 * z, y);
    X.scale(z, z);
    X.transform(1, 0, -Math.tan(7 * Math.PI / 180), 1, 0, 0);
    X.fillStyle = colour;
    [...value].forEach((digit, place) => SEGMENTS.forEach((points, i) => {
      X.globalAlpha = presence() * (DIGITS[+digit].includes(String(i)) ? 1 : .07);
      X.beginPath();
      points.forEach(([a, b], n) => X[n ? 'lineTo' : 'moveTo'](a + place * 34, b));
      X.fill();
    }));
    X.restore();
    X.globalAlpha = 1;
  }
  function check(x: number, y: number, size: number, k: number, colour: string) {
    if (k <= 0 || presence() <= 0) return;
    const a = Math.hypot(.36, .36), b = Math.hypot(.66, .78), run = k * (a + b);
    const u = Math.min(1, run / a), v = Math.max(0, (run - a) / b);
    X.strokeStyle = colour;
    X.lineWidth = size * .16;
    X.lineCap = X.lineJoin = 'round';
    X.globalAlpha = presence();
    X.beginPath();
    X.moveTo(x - .5 * size, y + .04 * size);
    X.lineTo(x + mix(-.5, -.14, u) * size, y + mix(.04, .4, u) * size);
    if (v) X.lineTo(x + mix(-.14, .52, v) * size, y + mix(.4, -.38, v) * size);
    X.stroke();
    X.globalAlpha = 1;
  }
  const text = (o: Options, key: string) => String(o.copy?.[key] ?? '');
  const list = (o: Options, key: string) => (o.copy?.[key] ?? []) as string[];
  const done = (i: number) => .7 + i * 1.05;

  /** One piece pours into three capsules. */
  const pour = (t: number, wide: number, x: number): Piece[] => [0, 1, 2].map((i) => {
    const k = ease((t - .30 - i * .2) / .7);
    return [mix(128, x, k), mix(106 + (i - 1) * 12, 68 + i * 38, k), mix(12, wide, k), mix(10, 13.5, k), (i ? .30 : .9) * k, i ? 0 : 1, ease((t - .25 - i * .2) / .2)];
  });
  const speakers = (t: number): Piece[] => [true, false].map((first) => {
    const v = voice(t, first);
    return [first ? 71 : 425, 106, 30 + 1.5 * v, 30 + 1.5 * v, .55 + .45 * v, first ? 0 : 1, 1];
  });

  const scenes: Record<string, Scene> = {
    mark: { id: 7, home: true, pose: () => ({ g: HOME, u: [0, 0, 0, 0] }) },
    day: {
      id: 0, still: 2.5,
      pose: (t) => ({ g: [[104, 106, 42, 46, .8, 0, 1, 30], ...pour(t, 90, 344)], u: [1, 1, 0, 0] }),
      words(t, o) {
        say(text(o, 'weekday'), 104, 82, 12, { center: true, k: .7 });
        figures(text(o, 'date'), 104, 91, 29, TEAL);
        say(text(o, 'month'), 104, 138, 12, { center: true, k: .7 });
        list(o, 'events').forEach((event, i) => {
          const [hour, name] = event.split('|'), k = ease((t - .75 - i * .2) / .35), c = i ? TEAL : GOLD;
          say(hour, 272, 72.4 + i * 38, 12.5, { k: k * .72, c });
          say(name, 316, 72.4 + i * 38, 12.5, { k, c });
        });
      },
    },
    dial: {
      id: 1, still: 2.2, fan: true,
      pose: (t) => ({ g: [[248, 106, 38, 38, .62, 1, 1]], u: [t < 1 ? ease((t - .12) / .75) : mix(1, .4, ease((t - 1) / .95)), 0, 0, 0] }),
      words(_, o) {
        figures(text(o, 'minutes'), 248, 86, 31, GOLD);
        say(text(o, 'min'), 248, 131, 10.5, { center: true, c: GOLD, k: .75 });
      },
    },
    call: {
      id: 2, still: 2.5,
      pose: (t) => ({ g: speakers(t), u: [1, 1, 0, 0] }),
      words(_, o) {
        say(text(o, 'you'), 71, 110.4, 12.5, { center: true });
        say(text(o, 'others'), 425, 110.4, 12.5, { center: true, c: GOLD });
      },
    },
    notes: {
      id: 3, still: 3.4,
      pose: () => ({ g: [[281, 44, 55, 12.5, .7, 0, 1]], u: [0, 0, 0, 0] }),
      words(t, o) {
        say(text(o, 'title'), 281, 48.4, 12.5, { center: true });
        list(o, 'notes').forEach((note, i) => {
          const y = 117 + i * 24, k = ease((t - 1.1 - i * .38) / .45);
          check(232, y, 8, k, GOLD);
          say(note, 246 - (1 - k) * 6, y + 4.4, 12.5, { k: k * .9 });
        });
      },
    },
    tasks: {
      id: 4, still: 4.4,
      pose: (t) => ({
        g: [0, 1, 2].map((i) => {
          const k = ease((t - done(i)) / .3), r = 10.5 + k * (1 - k) * 6;
          return [172, 66 + 40 * i, r, r, .10 + .9 * k, 0, 1];
        }),
        u: [0, 0, 0, 0],
      }),
      words(t, o) {
        list(o, 'tasks').forEach((task, i) => {
          const y = 66 + 40 * i;
          check(172, y, 9, clamp((t - done(i) - .1) / .24), TEAL);
          say(task, 196, y + 4.5, 13, { k: 1 - ease((t - done(i)) / .3) * .55 });
        });
      },
    },
    type: {
      id: 5, still: 2.6,
      pose: (_, o) => { const lv = o.lv ?? 0; return { g: [[80, 106, 34 - lv * 2, 34 - lv * 2, .6 + .4 * lv, lv, 1, 24]], u: [lv, 0, 0, 0] }; },
      step(t, o, dt) {
        const sentence = text(o, 'dictation').split(' ');
        if (o.auto !== false) {
          // The key presses itself until the visitor holds it.
          const at = t % 7.4, start = t - at;
          o.holding = at > .8 && at < 3.1;
          o.said = at < .8 ? [] : sentence.map((word, i): [string, number] => [word, start + 1.04 + i * .27]).filter(([, when]) => when <= t);
        } else if (o.holding) {
          o.said ??= [];
          const last = o.said.at(-1)?.[1] ?? t - .1;
          if (o.said.length < sentence.length && t - last >= .27) o.said.push([sentence[o.said.length], t]);
        }
        o.lv = (o.lv ?? 0) + ((o.holding ? 1 : 0) - (o.lv ?? 0)) * Math.min(1, dt * 9);
      },
      words(t, o) {
        say('fn', 80, 112, 18, { center: true, c: (o.lv ?? 0) > .5 ? GOLD : TEAL });
        let x = 290, y = 101;
        for (const [word, when] of o.said ?? []) {
          X.font = `400 14.5px ${FONT}`;
          const width = X.measureText(word).width;
          if (x + width > 432) { x = 290; y += 22; }
          say(word, x, y, 14.5, { k: clamp((t - when) / .18) });
          x += width + 4;
        }
        if ((o.holding || !o.said?.length) && Math.sin(t * 5.5) > -.2) {
          X.fillStyle = GOLD;
          X.globalAlpha = presence();
          X.beginPath();
          X.roundRect(x + 1, y - 12.5, 1.6, 16, .8);
          X.fill();
          X.globalAlpha = 1;
        }
      },
    },
  };
  return scenes;
}

function createPainter(canvas: HTMLCanvasElement) {
  const g = canvas.getContext('webgl2', { alpha: true, premultipliedAlpha: true, antialias: false });
  if (!g) return;
  const program = g.createProgram()!;
  const vertex = '#version 300 es\nvoid main(){vec2 q=vec2(gl_VertexID&1,gl_VertexID>>1)*4.-1.;gl_Position=vec4(q,0.,1.);}';
  for (const [type, source] of [[g.VERTEX_SHADER, vertex], [g.FRAGMENT_SHADER, fragment]] as const) {
    const shader = g.createShader(type)!;
    g.shaderSource(shader, source);
    g.compileShader(shader);
    g.attachShader(program, shader);
  }
  g.linkProgram(program);
  if (!g.getProgramParameter(program, g.LINK_STATUS)) {
    console.error(g.getProgramInfoLog(program));
    return;
  }
  g.useProgram(program);
  g.bindVertexArray(g.createVertexArray());
  g.pixelStorei(g.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true);
  const places: Record<string, WebGLUniformLocation | null> = {};
  const u = (name: string) => places[name] ??= g.getUniformLocation(program, name);
  const words = document.createElement('canvas');
  const ink = words.getContext('2d')!;
  let texture: WebGLTexture | null = null;
  let scale = 0, view: View = { x: 0, y: 0, w: 496, h: 212 };

  return {
    g, u, words, ink,
    get scale() { return scale; },
    get view() { return view; },
    resize(next: number, frame: View) {
      const width = Math.round(frame.w * next), height = Math.round(frame.h * next);
      scale = next;
      view = frame;
      g.uniform1f(u('R'), scale);
      g.uniform4f(u('V'), view.x, view.y, view.w, view.h);
      if (texture && canvas.width === width && canvas.height === height) return;
      canvas.width = words.width = width;
      canvas.height = words.height = height;
      g.viewport(0, 0, canvas.width, canvas.height);
      g.deleteTexture(texture);
      texture = g.createTexture();
      g.bindTexture(g.TEXTURE_2D, texture);
      g.texStorage2D(g.TEXTURE_2D, 8, g.RGBA8, canvas.width, canvas.height);
      g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MIN_FILTER, g.LINEAR_MIPMAP_LINEAR);
      g.texParameteri(g.TEXTURE_2D, g.TEXTURE_MAG_FILTER, g.LINEAR);
      g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_S, g.CLAMP_TO_EDGE);
      g.texParameteri(g.TEXTURE_2D, g.TEXTURE_WRAP_T, g.CLAMP_TO_EDGE);
    },
  };
}

export type Stage = ReturnType<typeof createStage>;

/**
 * `frame` says which part of the scene the canvas shows, when it is more than the scene itself.
 * Returns undefined when WebGL 2 is missing; the page then works without the picture.
 */
export function createStage(canvas: HTMLCanvasElement, frame: () => View = () => ({ x: 0, y: 0, w: 496, h: 212 })) {
  const painter = createPainter(canvas);
  if (!painter) return;
  const { g, u, words, ink: X } = painter;
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  let present = 1;
  const scenes = createScenes(X, () => present);
  let cur: Take | undefined;
  let request = 0, last = 0, visible = false, slow = 0, limit = 3;

  function measure() {
    const view = frame();
    painter!.resize(clamp(canvas.clientWidth * Math.min(devicePixelRatio || 1, 2) / view.w, 1, limit), view);
  }

  /** One moment of a scene, `t` seconds old, growing out of what stood there before. */
  function paint(A: Take, t: number) {
    const calm = reduced.matches;
    const scene = scenes[A.name], pose = scene.pose(t, A.o), to = seats(pose.g);
    const B = calm ? undefined : A.old, before = B && scenes[B.name], told = B ? B.t + t : 0;
    const homeward = !!(scene.home || before?.home), k = B ? ease(t / .6) : 1;
    A.home = calm ? +!!scene.home : mix(A.fromHome, +!!scene.home, scene.home ? ease((t - .1) / .85) : ease((t - .05) / .95));
    const solid = calm ? +!!scene.home : mix(A.fromHome, +!!scene.home, scene.home ? ease((t - .45) / .45) : ease((t - .25) / .45));
    const from = calm ? undefined : A.from;
    const out = !from ? to : to.map((e, i) => {
      const f = from[i], x = clamp((t - .02 * i) / .95), fade = ease(x * 1.7);
      const move = homeward ? ease(x * 1.25) : spring(x);
      const now = e.map((v, j) => mix(f[j], v, j < 4 ? move : fade));
      if (!homeward && e[6] < .01 && f[6] > .01) now[6] = f[6] * (1 - ease(t / .3));
      return now;
    });
    A.pose = out;

    const R = painter!.scale, view = painter!.view;
    X.setTransform(1, 0, 0, 1, 0, 0);
    X.globalAlpha = 1;
    X.globalCompositeOperation = 'source-over';
    X.fillStyle = '#000';
    X.fillRect(0, 0, words.width, words.height);
    X.setTransform(R, 0, 0, R, -view.x * R, -view.y * R);
    X.globalCompositeOperation = 'lighter';
    if (B && before) {
      present = 1 - clamp(t / .18);
      if (present > 0) before.words?.(told, B.o);
    }
    present = !B ? 1 : ease((t - (before?.home ? .55 : .28)) / .35);
    if (present > 0) scene.words?.(t, A.o);
    g.texSubImage2D(g.TEXTURE_2D, 0, 0, 0, g.RGBA, g.UNSIGNED_BYTE, words);
    g.generateMipmap(g.TEXTURE_2D);

    const past = B && before ? before.pose(told, B.o) : pose;
    const values: Record<string, number> = {
      t: calm ? 2 : A.base + t, tn: t, to: told, k, W_: 1 - A.home, sol: solid,
      wd0: +!!before?.fan, wd1: +!!scene.fan,
      goo: calm ? 7 * (1 - solid) : (7 + 22 * (1 - ease((t - .25) / 1.25))) * (1 - solid),
    };
    for (const name in values) g.uniform1f(u(name), values[name]);
    g.uniform1i(u('s0'), before?.id ?? scene.id);
    g.uniform1i(u('s1'), scene.id);
    g.uniform4fv(u('u0'), past.u);
    g.uniform4fv(u('u1'), pose.u);
    g.uniform4fv(u('G'), out.flatMap((e) => e.slice(0, 4)));
    g.uniform4fv(u('M'), out.flatMap((e) => e.slice(4, 8)));
    g.clear(g.COLOR_BUFFER_BIT);
    g.drawArrays(g.TRIANGLES, 0, 3);
  }

  function draw(now: number) {
    request = 0;
    if (!cur || !visible || g.isContextLost()) return;
    const gap = now - last, dt = Math.min(.05, gap / 1000);
    last = now;
    const scene = scenes[cur.name], calm = reduced.matches;
    cur.t = calm ? scene.still ?? 2.5 : cur.t + dt;
    scene.step?.(cur.t, cur.o, calm ? 9 : dt);
    paint(cur, cur.t);
    if (calm) return;
    // Weak graphics chips get fewer pixels instead of a slow picture.
    slow = clamp(slow + (gap > 24 ? 1 : -.5), 0, 40);
    if (slow >= 40 && limit > 1.25) {
      limit = Math.max(1.25, painter!.scale * .75);
      slow = 0;
      measure();
    }
    request = requestAnimationFrame(draw);
  }
  function wake() {
    if (request || !cur || !visible) return;
    last = performance.now();
    request = requestAnimationFrame(draw);
  }

  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    if (visible) wake();
  }).observe(canvas);
  new ResizeObserver(() => { measure(); wake(); }).observe(canvas);
  reduced.addEventListener('change', wake);
  measure();

  return {
    set(name: string, o: Options = {}) {
      const P = cur;
      cur = {
        name, o, t: 0,
        base: P ? P.base + P.t : 0,
        // A stage that has not been on screen yet has not been painted either.
        from: P && (P.pose ?? seats(scenes[P.name].pose(0, P.o).g)),
        old: P && { name: P.name, o: P.o, t: P.t },
        fromHome: P ? P.home : +!!scenes[name].home, home: +!!scenes[name].home,
      };
      wake();
    },
    get options() { return cur?.o; },
    get name() { return cur?.name; },
    wake,
  };
}

/** The canvas can only write with a font that has been loaded. */
export const wordsReady = () => document.fonts.load('400 12px "Geist Variable"', 'Aağışöü').catch(() => []);
