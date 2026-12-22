import fragment from './notch-light.frag?raw';

// Drive v2 opening from docs/design/crenel-next.html. Coordinates are in points
// on a 496 × 172 surface, rendered at 2×.
const cells = [
  [-1, -.75, .72], [-1.5, .25, .8], [-.5, .75, .55],
  [.5, .75, .68], [1, -.75, .60], [1.5, .25, 1],
];
const clamp = (p: number) => Math.max(0, Math.min(1, p));

function drawMark(ctx: CanvasRenderingContext2D, progress: number) {
  ctx.setTransform(2, 0, 0, 2, 496, 172);
  cells.forEach(([x, y, brightness], i) => {
    const t = clamp((progress - .04 * i) * 1.35);
    const offset = Math.exp(-6.7 * t) * (Math.cos(9 * t) + .74 * Math.sin(9 * t));
    ctx.save();
    ctx.translate(x * (20 + 34 * offset), 20 * y - 82 * offset);
    ctx.scale(1, .98 + 2 * offset);
    ctx.globalAlpha = Math.min(1, t * 4) * brightness;
    const light = ctx.createRadialGradient(-3, -5, 0, 0, 0, 16);
    light.addColorStop(0, '#bdfff5');
    light.addColorStop(.49, '#14f0d4');
    light.addColorStop(1, '#08776e');
    ctx.shadowColor = '#14f0d4';
    ctx.shadowBlur = 18 + 22 * offset;
    ctx.fillStyle = light;
    ctx.fillRect(-9.75, -9.75, 19.5, 19.5);
    ctx.shadowBlur = 0;
    ctx.fillStyle = '#ffffffa0';
    ctx.fillRect(-9.75, -9.75, 19.5, .7);
    ctx.fillStyle = '#063c3999';
    ctx.fillRect(-9.75, 8.35, 19.5, 1.4);
    ctx.restore();
  });
}

// Use the prototype's 2D light paths behind the mark when WebGL is unavailable.
function drawPaths(ctx: CanvasRenderingContext2D, p: number) {
  ctx.save();
  ctx.setTransform(2, 0, 0, 2, 496, 0);
  ctx.strokeStyle = '#14f0d4';
  for (let i = 0; i < 33; i++) {
    const r = 25 + i * 1.8, x = 47 + i * 5.4, y = 106 + i * 4.7 + 12 * (1 - p);
    const peak = (1 - p) * Math.exp(-Math.abs(i - 34 * p + 6) * .36);
    ctx.globalAlpha = Math.min(1, .25 * Math.exp(-i * .094) + peak * .75);
    ctx.beginPath();
    ctx.moveTo(-x, 0);
    ctx.arcTo(-x, y, 0, y, r);
    ctx.bezierCurveTo(-12, y, -10, y + 10, 0, y + 10);
    ctx.bezierCurveTo(10, y + 10, 12, y, x - r, y);
    ctx.arcTo(x, y, x, 0, r);
    ctx.lineTo(x, 0);
    ctx.stroke();
  }
  ctx.shadowBlur = 9;
  ctx.shadowColor = ctx.strokeStyle;
  for (const [x, y, brightness] of cells) {
    ctx.globalAlpha = brightness * .55;
    ctx.beginPath();
    ctx.moveTo(x * 56, 0);
    ctx.quadraticCurveTo(x * 20, 15, x * 20, 86 + 20 * y);
    ctx.stroke();
  }
  ctx.shadowBlur = 0;
  ctx.globalCompositeOperation = 'destination-in';
  ctx.globalAlpha = 1;
  const fade = ctx.createLinearGradient(0, 0, 0, 172);
  fade.addColorStop(0, '#0000');
  fade.addColorStop(.21, '#000');
  fade.addColorStop(.72, '#000');
  fade.addColorStop(1, '#0000');
  ctx.fillStyle = fade;
  ctx.fillRect(-248, 0, 496, 172);
  ctx.restore();
}

function lightRenderer(canvas: HTMLCanvasElement) {
  const gl = canvas.getContext('webgl', { alpha: true, premultipliedAlpha: true, antialias: false });
  if (!gl) return;
  const program = gl.createProgram();
  if (!program) return;
  const vertex = 'attribute vec2 xy; void main() { gl_Position = vec4(xy, 0., 1.); }';
  for (const [type, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]] as const) {
    const shader = gl.createShader(type);
    if (!shader) return;
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    gl.attachShader(program, shader);
    gl.deleteShader(shader);
  }
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return;
  gl.useProgram(program);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1,-1, 3,-1, -1,3]), gl.STATIC_DRAW);
  const xy = gl.getAttribLocation(program, 'xy');
  gl.enableVertexAttribArray(xy);
  gl.vertexAttribPointer(xy, 2, gl.FLOAT, false, 0, 0);
  gl.uniform2f(gl.getUniformLocation(program, 'res'), canvas.width, canvas.height);
  const phase = gl.getUniformLocation(program, 'phase');
  return (p: number) => {
    if (gl.isContextLost()) return false;
    gl.uniform1f(phase, p);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    return true;
  };
}

/** The notch and the standalone logo use the same light pass and six lamps. */
export const lightDuration = 1320;

export function createLight(root: HTMLElement, still = false) {
  const ctx = root.querySelector<HTMLCanvasElement>('.emblem')!.getContext('2d');
  if (!ctx) return;
  const light = root.querySelector<HTMLCanvasElement>('.light')!;
  const drawLight = still ? undefined : lightRenderer(light);
  return (progress: number) => {
    const t = clamp(progress);
    const phase = 1 - (1 - t) ** 2.25;
    ctx.resetTransform();
    ctx.clearRect(0, 0, ctx.canvas.width, ctx.canvas.height);
    light.hidden = !drawLight?.(phase);
    if (light.hidden) drawPaths(ctx, phase);
    drawMark(ctx, t);
  };
}
