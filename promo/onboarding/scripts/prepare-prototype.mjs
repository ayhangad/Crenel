#!/usr/bin/env node
// Prototipi (artifacts/ux-audit/prototip-son.html) filmde kare kare sürülebilir hale getirir:
// saat, zamanlayıcı, rAF ve CSS animasyonları sanal bir saate bağlanır. İçerik, metin ve görseller aynı kalır.
//   node scripts/prepare-prototype.mjs   ->  public/prototype.html
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const src = path.resolve(root, '../../artifacts/ux-audit/prototip-son.html');
let h = fs.readFileSync(src, 'utf8');
const R = 1.5; // tuval çözünürlüğü çarpanı (yakın planda keskin kalsın)
const sub = (a, b, n = 1) => {
  const c = h.split(a).length - 1;
  if (c !== n) throw new Error(`beklenen ${n}, bulunan ${c}: ${a.slice(0, 90)}`);
  h = h.split(a).join(b);
};

/* ---- çözünürlük ---- */
sub('width="992" height="344"', `width="${992 * R}" height="${344 * R}"`);
sub('width="992" height="424"', `width="${992 * R}" height="${424 * R}"`);
sub('c.width=992;c.height=344', `c.width=${992 * R};c.height=${344 * R}`);
sub("g.uniform2f(u('res'),992,344)", `g.uniform2f(u('res'),${992 * R},${344 * R})`);
sub('ctx.shadowBlur=18+22*(1-s)', `ctx.shadowBlur=(18+22*(1-s))*${R}`);
sub('c.fillRect(0,0,992,344);c.setTransform(2,0,0,2,496,172)', `c.fillRect(0,0,${992 * R},${344 * R});c.setTransform(${2 * R},0,0,${2 * R},${496 * R},${172 * R})`);
sub('vec2 px=vec2(gl_FragCoord.x,424.-gl_FragCoord.y)', `vec2 px=vec2(gl_FragCoord.x,${(424 * R).toFixed(1)}-gl_FragCoord.y)/${R.toFixed(1)}`);
sub('c.width=992;c.height=424', `c.width=${992 * R};c.height=${424 * R}`);
sub('w.width=992;w.height=424', `w.width=${992 * R};w.height=${424 * R}`);
sub('g.texStorage2D(g.TEXTURE_2D,8,g.RGBA8,992,424)', `g.texStorage2D(g.TEXTURE_2D,8,g.RGBA8,${992 * R},${424 * R})`);
sub('X.fillRect(0,0,992,424);X.setTransform(2,0,0,2,0,0)', `X.fillRect(0,0,${992 * R},${424 * R});X.setTransform(${2 * R},0,0,${2 * R},0,0)`);
const lod = Math.log2(R);
sub('vec2(496.,212.),.55)', `vec2(496.,212.),${(0.55 + lod * 0.6).toFixed(3)})`);
sub('vec2(496.,212.),2.8)', `vec2(496.,212.),${(2.8 + lod).toFixed(3)})`);
sub('vec2(496.,212.),4.2)', `vec2(496.,212.),${(4.2 + lod).toFixed(3)})`);

/* ---- ara kareler çizilmeden geçilebilsin ---- */
sub("X=gx.x;X.setTransform(1,0,0,1,0,0)", "if(window.__skip){window.__dirty=1;return}X=gx.x;X.setTransform(1,0,0,1,0,0)");
sub('paint(A,t);const G=fx.g;G.setTransform(1,0,0,1,0,0);G.globalAlpha=1;if(gx)G.drawImage(gx.c,0,0);G.setTransform(2,0,0,2,0,0);sc.over?.(G,t)', 'paint(A,t);if(!window.__skip)blit(A,t)');
sub('const fx={cur:null', `function blit(A,t){const G=fx.g;G.setTransform(1,0,0,1,0,0);G.globalAlpha=1;if(gx)G.drawImage(gx.c,0,0);G.setTransform(${2 * R},0,0,${2 * R},0,0);S[A.name].over?.(G,t)}\nconst fx={cur:null`);
sub('(n-s)/1320));', '(n-s)/1320));if(window.__skip&&t<1){requestAnimationFrame(f);return}');

/* ---- gerçek imleç yok: hover ve basma sınıfla verilir ---- */
h = h.replace(/<style>[\s\S]*?<\/style>/, (s) => s.replaceAll(':hover', '.hov').replaceAll(':active', '.act'));

// Continue zaten duruyorsa yeniden çizilip kırpılmasın
sub("$('.foot').outerHTML=foot(back(),next())", "if(!$('#page .foot .btn'))$('.foot').outerHTML=foot(back(),next())", 2);

/* ---- sayfalar arası yumuşak geçiş: eski düğmeler söner, yeniler yerine oturur ---- */
sub('page.innerHTML=p.h;band()', "ghost(n=='ready');page.innerHTML=p.h;enter();band()");
sub("$('#page').innerHTML='';band();deck()", "ghost(true);$('#page').innerHTML='';band();deck()");
sub("$('#L').innerHTML=markSvg(22,lit())+", "if(open&&$('#L svg')&&$('#L span')){markB.forEach(([,,a],i)=>{const r=$$('#L rect')[i];r.setAttribute('fill',i<lit()?'#14f0d4':'#fff');r.setAttribute('opacity',i<lit()?a:.16)});return}$('#L').innerHTML=markSvg(22,lit())+");
sub("show('intro')\n</script>", `setTimeout(()=>show('intro'),window.__openAt)
function ghost(all){const l=document.createElement('div'),A='position:absolute;margin:0;';l.className='ghost-layer';const box=[...page.children].map(e=>[e,e.offsetLeft,e.offsetTop,e.offsetWidth]);for(const [e,x,y,w] of box){const at=\`left:\${x}px;top:\${y}px;width:\${w}px\`;if(e.classList.contains('stage')&&!all){$$('.lg',e).forEach(g=>{const w=document.createElement('div');w.style.cssText=A+at;w.append(g);l.append(w)});continue}e.style.cssText+=';'+A+at;l.append(e)}$('#clip').append(l);setTimeout(()=>l.remove(),320)}
function enter(){page.classList.add('in');clearTimeout(enter.t);enter.t=setTimeout(()=>page.classList.remove('in'),900)}
</script>`);
sub('</style></head>', `
#deck,#bar{display:none!important}
body,#desk{background:#d6d7da!important}
#notch.open{box-shadow:0 18px 48px #0000002e,0 4px 14px #0000001f}
#page{left:50%;margin-left:-248px}#page.in .word span{animation-delay:.18s;animation-fill-mode:backwards;animation-duration:.5s}
.ghost-layer{position:absolute;top:32px;left:50%;margin-left:-248px;width:496px;height:600px;pointer-events:none;z-index:1;animation:gone .2s cubic-bezier(.4,0,.2,1) forwards}@keyframes gone{to{opacity:0}}
.ghost-layer *{animation:none!important}
#page.in .tile,#page.in .side{animation:rise .62s var(--spring) backwards}
#page.in .tile:nth-child(1),#page.in .side:nth-child(1){animation-delay:.12s}#page.in .tile:nth-child(2),#page.in .side:nth-child(2){animation-delay:.18s}#page.in .tile:nth-child(3){animation-delay:.24s}#page.in .tile:nth-child(4){animation-delay:.30s}
#page.in .foot>div:first-child>*{animation:word .5s .2s var(--spring) backwards}.foot>div:last-child>*,.foot.mid>*{animation:word .5s .2s var(--spring) backwards}
@keyframes rise{from{opacity:0;transform:translateY(10px)}}
.sys{animation-duration:.46s}.sys.out{opacity:0;scale:.965;transition:opacity .22s ease,scale .22s ease}
#notch.strip #R svg{animation:late .6s .22s backwards}@keyframes late{from{opacity:0}}
${fs.readFileSync(path.join(root, 'scripts/system-windows.css'), 'utf8')}</style></head>`);

/* ---- sistem pencerelerindeki simgeler macOS'un çizdiği yüksek çözünürlüklü halleri ---- */
const png = (n) => `data:image/png;base64,${fs.readFileSync(path.join(root, 'assets', n)).toString('base64')}`;
sub('<img src="${ASSET.app}" alt=""><p>', `<img src="${png('crenel-icon.png')}" alt=""><p>`);
sub('<button data-g>${logo[g]}', `<button data-g><img src="${png('google-account.png')}" alt="">`);
sub('<div>${logo[g]}${n}</div>', `<div><img src="${png('google-account.png')}" alt="">\${n}</div>`);

/* ---- sanal saat ---- */
const engine = `<script>
(()=>{
const STEP=1000/60;let T=0,N=0,id=1,raf=[],timers=new Map(),score=[],at=0;
window.__openAt=600;
performance.now=()=>T;
const RD=Date,BASE=new RD(2026,11,24,15,18,0).getTime(); /* ilk etkinlik 15:30, sayaç 12 dk: saat 15:18 */
window.Date=class extends RD{constructor(...a){a.length?super(...a):super(BASE+T)}static now(){return BASE+T}};
window.requestAnimationFrame=f=>{raf.push([id,f]);return id++};
window.cancelAnimationFrame=i=>{raf=raf.filter(r=>r[0]!==i)};
window.setTimeout=(f,ms=0,...a)=>{timers.set(id,{t:T+Math.max(0,ms),f:()=>f(...a),n:id});return id++};
window.clearTimeout=i=>{timers.delete(i)};
const rm=Element.prototype.remove;
Element.prototype.remove=function(){if(this.classList.contains('sys')&&!this.__x){this.__x=1;this.classList.add('out');setTimeout(()=>rm.call(this),240)}else rm.call(this)};
const born=new Map(),done=new WeakSet(),q=s=>{const e=[...document.querySelectorAll(s)].filter(e=>!e.closest('.ghost-layer,.sys.out'));if(!e[0])throw Error('hedef yok: '+s+' @'+(T/1000).toFixed(2));return e[0]};
const act={hover(s){document.querySelectorAll('.hov').forEach(e=>e.classList.remove('hov'));if(s)q(s).classList.add('hov')},
 down(s){q(s).classList.add('act')},click(s){const e=q(s);e.classList.remove('act');e.click()},
 hold(){hold(true)},release(){hold(false)}};
function anims(){for(const a of document.getAnimations()){if(done.has(a))continue;if(!born.has(a)){a.pause();born.set(a,T)}const t=T-born.get(a),end=a.effect.getComputedTiming().endTime;if(t>=end){a.finish();born.delete(a);done.add(a)}else a.currentTime=t}}
function step(skip){window.__skip=skip;N++;T=N*STEP;
 while(at<score.length&&score[at].f<=N){const e=score[at++];act[e.do](e.on)}
 for(;;){let b;for(const t of timers.values())if(t.t<=T+1e-6&&(!b||t.t<b.t||(t.t===b.t&&t.n<b.n)))b=t;if(!b)break;timers.delete(b.n);b.f()}
 const r=raf;raf=[];for(const [,f] of r)f(T);
 anims()}
window.__film={load(s){score=[...s].sort((a,b)=>a.f-b.f)},get frame(){return N},
 async seek(n){if(n<N)throw Error('geri');while(N<n)step(N<n-1);
  if(window.__dirty&&!window.__skip){window.__dirty=0}
  if(window.__repaint)window.__repaint();
  await Promise.all([...document.images].map(i=>i.decode().catch(()=>{})))},
 rect(s){const r=q(s).getBoundingClientRect();return[r.left,r.top,r.width,r.height]}};
})();
</script>`;
sub('<title>Crenel kurulum</title>', '<title>Crenel kurulum</title>' + engine);
// son adımda tuval mutlaka güncel kalsın (sahne dinlenmeye ara karede geçmiş olabilir)
sub('function ghost(all)', "window.__repaint=()=>{const A=fx.cur;if(!A||!fx.cv?.isConnected||A.t==null)return;window.__skip=false;paint(A,A.t);blit(A,A.t)}\nfunction ghost(all)");
fs.mkdirSync(path.join(root, 'public'), { recursive: true });
fs.writeFileSync(path.join(root, 'public/prototype.html'), h);
console.log('public/prototype.html', (h.length / 1024).toFixed(0) + ' KB');
