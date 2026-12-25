"""Filmin ambiyansı: Earshot'ın pad sesleri, ağır akor geçişleri ve çok kısık bir oda sesi. Vurma, melodi ve efekt yok.
Çalıştır: ~/.local/share/uv/tools/earshot/bin/python sound/make-ambience.py <saniye>"""
import subprocess, sys, pathlib, concurrent.futures as cf
import numpy as np, soundfile as sf
from scipy.signal import butter, sosfiltfilt
SR, LEN = 48000, float(sys.argv[1])
HOLD, X = 13.0, 6.5  # her akor 13 sn, komşusuyla 6,5 sn iç içe
CH = ['C3', 'F3', 'A2', 'G2', 'C3', 'F3']  # ağır, çözülmüş bir dolaşım
out = pathlib.Path('public/music/ambience.wav')
tmp = pathlib.Path('out/pads'); tmp.mkdir(parents=True, exist_ok=True)  # üretilen katmanlar burada saklanır
jobs = {f'{s.replace("/", "_")}_{p}': (s, p) for p in set(CH) for s in ('pad/warm', 'pad/air')}
jobs['room'] = ('room_tone/quiet', None)
def make(k):
    s, p = jobs[k]
    if not (tmp / f'{k}.wav').exists(): subprocess.run(['earshot', 'make', '--sound', s, *(['--pitch', p] if p else []), '--dur', '26', '--motion', '-0.4', '--bright', '-0.5', '-o', str(tmp / f'{k}.wav')], check=True, capture_output=True)
    x, sr = sf.read(tmp / f'{k}.wav', always_2d=True)
    assert sr == SR, sr
    x = np.repeat(x, 2, 1) if x.shape[1] == 1 else x
    return k, x / (np.sqrt((x ** 2).mean()) + 1e-9)
with cf.ThreadPoolExecutor(4) as ex: S = dict(ex.map(make, jobs))
n = int(LEN * SR); mix = np.zeros((n, 2))
def lay(x, start, dur, fin, fout, g):
    a = int(start * SR)
    if a >= n: return
    m = int(dur * SR); x = np.tile(x, (m // len(x) + 1, 1))[:m].copy()
    e = np.ones(m); i, o = int(fin * SR), int(fout * SR)
    e[:i] = np.sin(np.linspace(0, np.pi / 2, i)) ** 2; e[-o:] *= np.cos(np.linspace(0, np.pi / 2, o)) ** 2
    b = min(n, a + m); mix[a:b] += (x * e[:, None] * g)[: b - a]
for i, p in enumerate(CH):
    t = i * HOLD
    if t >= LEN: break
    lay(S[f'pad_warm_{p}'], t, HOLD + X, 6.0 if i == 0 else X, X, 1.0)
    lay(S[f'pad_air_{p}'], t + 1.5, HOLD + X - 1.5, X, X, 0.62)
lay(S['room'], 0, LEN, 2, 4, 0.10)
mix = sosfiltfilt(butter(2, 2600, 'low', fs=SR, output='sos'), mix, axis=0)
mix = sosfiltfilt(butter(2, 130, 'high', fs=SR, output='sos'), mix, axis=0)
t = np.arange(n) / SR
mix *= (1 + 0.10 * np.sin(2 * np.pi * t / 11.0))[:, None]  # nefes
f = int(4.5 * SR); mix[-f:] *= (np.cos(np.linspace(0, np.pi / 2, f)) ** 2)[:, None]
mix *= 10 ** (-27.5 / 20) / np.sqrt((mix ** 2).mean())
sf.write(out, mix, SR, subtype='PCM_24'); print(out, 'tepe', round(20 * np.log10(abs(mix).max()), 1), 'dBFS')
