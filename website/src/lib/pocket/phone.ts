// Runs every LivePhone on the page: the record button, the clock, the wave and the words that
// appear as they are spoken. A phone only runs while it is on screen.
import { clock, LENGTH } from '../../pocket/recording';
import { drawPhoneWave, setClock } from './wave';

export type Phone = { el: HTMLElement; state: 'ready' | 'recording' | 'paused'; t: number; press(): void; finish(): void };
const calm = matchMedia('(prefers-reduced-motion: reduce)');
const phones = new Map<HTMLElement, Phone>();

function mount(el: HTMLElement): Phone {
  const digits = el.querySelector('.digits')!, wave = el.querySelector('canvas')!, scroll = el.querySelector<HTMLElement>('.said')!;
  const words = [...el.querySelectorAll<HTMLElement>('[data-at]')], entries = [...el.querySelectorAll<HTMLElement>('.entry')];
  const status = el.querySelector<HTMLElement>('.state span')!, toggle = el.querySelector<HTMLElement>('.toggle b')!;
  const auto = 'auto' in el.dataset;
  let last = 0, frame = 0, seen = false, shown = '', wait = 0;

  function look() {
    el.dataset.state = phone.state;
    status.textContent = status.dataset[phone.state]!;
    toggle.textContent = toggle.dataset[phone.state === 'paused' ? 'resume' : 'pause']!;
    paint();
  }
  function paint() {
    const text = clock(phone.state === 'ready' ? 0 : phone.t);
    if (text !== shown) setClock(digits, shown = text);
    drawPhoneWave(wave, phone.state === 'ready' ? undefined : calm.matches ? 2.2 : phone.t, phone.state === 'paused');
    let grew = false;
    for (const word of words) {
      const on = phone.state !== 'ready' && +word.dataset.at! <= phone.t;
      if (on !== ('on' in word.dataset)) { word.toggleAttribute('data-on', on); grew = true; }
    }
    if (!grew) return;
    for (const entry of entries) entry.hidden = !entry.querySelector('[data-on]');
    scroll.scrollTo({ top: scroll.scrollHeight, behavior: calm.matches ? 'instant' : 'smooth' });
  }
  function step(now: number) {
    frame = 0;
    if (!seen || phone.state !== 'recording' || calm.matches) return;
    phone.t += Math.max(0, Math.min(.1, (now - last) / 1000));
    last = now;
    if (phone.t >= LENGTH) return phone.finish();
    paint();
    frame = requestAnimationFrame(step);
  }
  const run = () => { if (!frame && seen && phone.state === 'recording') { last = performance.now(); frame = requestAnimationFrame(step); } };
  const invite = (delay: number) => {
    clearTimeout(wait);
    if (!auto || phone.state !== 'ready') return;
    // The page presses the button itself when nobody does.
    wait = window.setTimeout(() => {
      if (!seen) return;
      el.classList.add('tapped');
      wait = window.setTimeout(() => { el.classList.remove('tapped'); if (phone.state === 'ready') phone.press(); }, calm.matches ? 0 : 420);
    }, delay);
  };
  const phone: Phone = {
    el, state: 'ready', t: 0,
    press() {
      clearTimeout(wait);
      if (phone.state === 'ready') phone.t = calm.matches ? 14 : 0;
      phone.state = phone.state === 'recording' ? 'paused' : 'recording';
      look();
      run();
    },
    finish() { phone.state = 'ready'; look(); invite(3200); },
  };
  el.querySelector('button.rec')?.addEventListener('click', phone.press);
  el.querySelector('button.toggle')?.addEventListener('click', phone.press);
  el.querySelector('button.end')?.addEventListener('click', phone.finish);
  new IntersectionObserver(([entry]) => {
    seen = entry.isIntersecting;
    if (!seen) return clearTimeout(wait);
    paint();
    run();
    invite(calm.matches ? 0 : 1100);
  }).observe(el);
  new ResizeObserver(paint).observe(wave);
  return phone;
}

export function phoneOf(el: HTMLElement): Phone {
  if (!phones.has(el)) phones.set(el, mount(el));
  return phones.get(el)!;
}
