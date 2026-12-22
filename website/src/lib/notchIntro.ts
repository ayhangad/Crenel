import { createLight, lightDuration } from './crenelLight';

const clamp = (p: number) => Math.max(0, Math.min(1, p));

export function playIntro(notch: HTMLElement, reduced: MediaQueryList) {
  const intro = notch.querySelector<HTMLElement>('.intro')!;
  let frame = 0;
  let observer: IntersectionObserver | undefined;
  function finish() {
    if (!notch.hasAttribute('data-intro')) return;
    cancelAnimationFrame(frame);
    observer?.disconnect();
    reduced.removeEventListener('change', finish);
    notch.removeAttribute('data-intro');
    intro.remove();
    for (const name of ['--opening-width', '--opening-height', '--crown', '--foot']) {
      notch.style.removeProperty(name);
    }
  }
  if (reduced.matches || !CSS.supports('width', '1cqw') || !('IntersectionObserver' in window)) {
    finish();
    return finish;
  }
  reduced.addEventListener('change', finish);

  function start() {
    const paint = createLight(intro);
    if (!paint) return finish();
    const shape = [186, 32, 6, 10], velocity = [0, 0, 0, 0];
    const frequency = [18, 15, 19, 14];
    const startTime = performance.now();
    let previous = startTime;
    const draw = (now: number) => {
      const elapsed = now - startTime;
      if (elapsed >= 2640) return finish();
      const pulse = elapsed >= 360 && elapsed < 620;
      const goal = elapsed >= 940 ? [496, 274, 14, 24] : [pulse ? 200 : 186, pulse ? 36 : 32, 6, 10];
      // Integrate the prototype's four springs in steps of at most 6 ms.
      for (let dt = Math.min(.05, (now - previous) / 1000); dt > 0; dt -= .006) {
        const step = Math.min(dt, .006);
        frequency.forEach((f, i) => {
          velocity[i] += ((goal[i] - shape[i]) * f * f - velocity[i] * f * 1.54) * step;
          shape[i] += velocity[i] * step;
        });
      }
      previous = now;
      notch.style.setProperty('--opening-width', shape[0] / 4.96 + '%');
      notch.style.setProperty('--opening-height', shape[1] / 4.96 + '%');
      notch.style.setProperty('--crown', shape[2] / 4.96 + 'cqw');
      notch.style.setProperty('--foot', shape[3] / 4.96 + 'cqw');
      if (elapsed >= 940) {
        const t = clamp((elapsed - 940) / lightDuration);
        paint(t);
        intro.style.opacity = String(clamp(t * 5) * clamp((2640 - elapsed) / 190));
      }
      frame = requestAnimationFrame(draw);
    };
    frame = requestAnimationFrame(draw);
  }

  observer = new IntersectionObserver(([entry]) => {
    if (!entry.isIntersecting || !notch.hasAttribute('data-intro')) return;
    observer?.disconnect();
    start();
  }, { rootMargin: '0px 0px -120px' });
  observer.observe(notch);
  return finish;
}
