"""Generates the game's little sound effects (no samples needed). Run: python3 tools/make_sfx.py"""
import numpy as np, wave, os
SR = 44100
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "sfx")
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(7)

def t(d): return np.arange(int(SR * d)) / SR
def env(n, a=0.005, r=None):
    e = np.ones(n); na = max(1, int(SR * a)); e[:na] = np.linspace(0, 1, na)
    if r: nr = min(n, int(SR * r)); e[-nr:] *= np.linspace(1, 0, nr)
    return e
def save(name, x, vol=0.8):
    x = x / (np.max(np.abs(x)) + 1e-9) * vol
    with wave.open(os.path.join(OUT, name), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((x * 32767).astype(np.int16).tobytes())
def tone(f, d, shape="sine"):
    ph = 2 * np.pi * np.cumsum(np.full(int(SR * d), f) if np.isscalar(f) else f) / SR
    return np.sin(ph) if shape == "sine" else np.sign(np.sin(ph)) * 0.5 + np.sin(ph) * 0.5
def lowpass(x, k):
    return np.convolve(x, np.ones(k) / k, mode="same")

# footstep: short pitched thud + a little gravel noise
d = 0.09; tt = t(d); f = np.linspace(190, 80, len(tt))
step = tone(f, d) * np.exp(-tt * 45) + lowpass(rng.normal(0, 1, len(tt)), 6) * np.exp(-tt * 70) * 0.35
save("step.wav", step, 0.6)

# countdown beep and GO
save("beep.wav", tone(660, 0.22, "square") * env(int(SR*0.22), r=0.12), 0.45)
go = sum(tone(fr, 0.7, "square") for fr in (523.25, 659.25, 783.99)) * env(int(SR*0.7), r=0.4)
save("go.wav", go, 0.5)

# join pop
d = 0.15; tt = t(d)
save("join.wav", tone(np.linspace(400, 900, len(tt)), d) * np.exp(-tt * 18), 0.5)

# hug: warm rising bell arpeggio
notes = [523.25, 659.25, 783.99, 1046.5]
x = np.zeros(int(SR * 1.3))
for i, fr in enumerate(notes):
    s = int(SR * 0.09 * i); tt = t(1.3 - 0.09 * i)
    x[s:s + len(tt)] += (np.sin(2*np.pi*fr*tt) + 0.4*np.sin(2*np.pi*fr*2*tt)) * np.exp(-tt * 3.5)
save("hug.wav", x, 0.55)

# crowd cheer: band-limited noise swells with random "woo"s
d = 2.4; tt = t(d)
n = rng.normal(0, 1, len(tt))
crowd = lowpass(n, 3) - lowpass(n, 40)
crowd *= np.minimum(1, tt / 0.25) * np.minimum(1, (d - tt) / 1.2)
for _ in range(14):
    s = rng.uniform(0, 1.6); dur = rng.uniform(0.3, 0.7); fr0 = rng.uniform(350, 700)
    i0 = int(s * SR); seg = t(dur)
    woo = np.sin(2*np.pi*np.cumsum(fr0 * (1 + 0.5*np.sin(np.pi*seg/dur)))/SR) * np.sin(np.pi*seg/dur)
    crowd[i0:i0+len(seg)] += woo * 0.25
save("cheer.wav", crowd, 0.5)

# fanfare for race complete
seq = [(523.25, .15), (523.25, .15), (523.25, .15), (659.25, .45), (587.33, .15), (659.25, .15), (783.99, .8)]
out = []
for fr, du in seq:
    tt = t(du); out.append((tone(fr, du, "square")*0.6 + np.sin(2*np.pi*fr*2*tt)*0.2) * env(len(tt), r=min(du*0.5, .2)))
save("fanfare.wav", np.concatenate(out), 0.5)
# jump: quick rising "boing" whoosh
d = 0.32; tt = t(d)
jump = tone(np.linspace(260, 900, len(tt)), d) * np.exp(-tt * 6) + lowpass(rng.normal(0, 1, len(tt)), 4) * np.linspace(0.3, 0, len(tt))
save("jump.wav", jump, 0.55)

# trip: low bonk + wooden clatter
d = 0.5; tt = t(d)
bonk = tone(np.linspace(150, 60, len(tt)), d) * np.exp(-tt * 14)
clatter = np.zeros(len(tt))
for k in range(5):
    i0 = int(SR * (0.06 + 0.07 * k)); seg = t(0.05)
    clatter[i0:i0 + len(seg)] += tone(rng.uniform(700, 1100), 0.05, "square") * np.exp(-seg * 60) * (0.6 - 0.1 * k)
save("trip.wav", bonk + clatter * 0.5, 0.6)

# splash: paddle dipping into water (filtered noise burst + a low "plop")
d = 0.28; tt = t(d)
n = rng.normal(0, 1, len(tt))
splash = (lowpass(n, 2) - lowpass(n, 18)) * np.exp(-tt * 14) + tone(np.linspace(220, 90, len(tt)), d) * np.exp(-tt * 30) * 0.5
save("splash.wav", splash, 0.5)

print("ok", sorted(os.listdir(OUT)))
