import { EASE, lerp, prog, shapeSpring } from '../lib';

// 30 fps, matched to the original soundtrack.
export const T = {
  redesign: 21, closed: 103, week: 184, tasks: 294, edit: 333,
  record: 409, note: 531, desktop: 654, ask: 778, end: 899,
};

const sizes = [
  [0,560,494], [T.redesign,496,512], [T.closed,440,32],
  [T.week,496,512], [T.tasks,496,349], [T.edit,496,468],
  [T.record,496,348], [T.note,496,418], [T.desktop,186,32],
];
export function shape(f: number) {
  let w = sizes[0][1], h = sizes[0][2];
  for (const [at, width, height] of sizes.slice(1)) {
    if (f < at) break;
    const p = at === T.redesign ? prog(f,at,at+27,EASE.camera) : shapeSpring(f-at);
    w = lerp(w, width, p);
    h = lerp(h, height, p);
  }
  return { w, h };
}

export function camera(f: number) {
  let scale = 1.5;
  for (const [from, to, target] of [
    [0, 61, 1.58], [99, 135, 3.36], [179, 205, 1.59],
    [206, 268, 1.65], [293, 320, 2.14], [329, 350, 1.76],
    [405, 441, 2.12], [441, 520, 2.32], [523, 548, 1.89],
    [554, 637, 2.03], [650, 684, 1],
  ]) scale = lerp(scale, target, prog(f, from, to, EASE.camera));
  return scale;
}

// Cursor positions in app points relative to the camera.
const path = [
  [145, 185, 158, 0], [157, 160, 108, 1], [181, 65, 18, 1],
  [199, 88, 134, 1], [222, 265, 248, 0],
  [261, 244, 172, 0], [271, 209, 123, 1], [289, 156, 52, 1],
  [295, 156, 52, 1], [327, -119, 195, 1], [335, -119, 195, 1],
  [356, 22, 158, 1], [372, 22, 158, 1], [395, 183, 377, 0],
  [489, 275, 221, 0], [502, 234, 200, 1], [525, 188, 170, 1],
  [531, 188, 170, 1], [548, 276, 222, 0],
  [599, -110, 370, 0], [614, -154, 332, 1], [630, -206, 288, 1], [649,-132,380,0],
];
export function pointer(f: number) {
  for (let i = 1; i < path.length; i++) {
    const [a, x, y, o] = path[i - 1], [b, x1, y1, o1] = path[i];
    if (f < a || f >= b) continue;
    const t = prog(f, a, b, EASE.camera);
    return { x: lerp(x, x1, t), y: lerp(y, y1, t) - Math.sin(Math.PI * t) * (x1 - x) * .075, opacity: lerp(o, o1, t) };
  }
}
