# Synthesises the phase-1 sound set (no third-party samples): guns, explosion, zombie voices, footsteps, impacts, wind.
import numpy as np, wave, os
SR = 44100; OUT = os.path.join(os.path.dirname(__file__), '..', 'assets', 'sfx'); os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(5)
def save(name, x, sr=SR):
    x = np.asarray(x, np.float64); x = x / (np.max(np.abs(x)) + 1e-9) * .95
    with wave.open(os.path.join(OUT, name + '.wav'), 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr); w.writeframes((x * 32767).astype('<i2').tobytes())
def t(d): return np.arange(int(SR * d)) / SR
def lp(x, a):  # one-pole low-pass, a in 0..1 (higher = brighter)
    y = np.zeros_like(x); s = 0.0
    for i, v in enumerate(x): s += a * (v - s); y[i] = s
    return y
def lp_fast(x, k):
    k = max(1, int(k)); c = np.cumsum(np.insert(x, 0, 0)); y = (c[k:] - c[:-k]) / k; return np.concatenate([y, np.zeros(k - 1)])
def env(tt, a, d): return np.minimum(tt / a, 1) * np.exp(-tt / d)
def reverb(x, size=.35, mix=.35):
    out = x.copy()
    for k, g in [(.031, .5), (.047, .42), (.071, .35), (.103, .28), (.149, .2), (.211, .14)]:
        n = int(SR * k * size / .35); y = np.zeros_like(x); y[n:] = x[:-n] * g; out += y * mix
    return out
def gun(name, body_hz, crack, dur, tail):
    tt = t(dur); n = rng.standard_normal(len(tt))
    blast = lp_fast(n, 3) * env(tt, .0005, .018) * crack
    boom = np.sin(2 * np.pi * body_hz * tt * (1 - .5 * tt / dur)) * env(tt, .001, .06)
    rumble = lp_fast(n, 40) * env(tt, .002, tail) * 3
    mech = np.zeros_like(tt); i0 = int(SR * .05); mech[i0:i0 + 400] = rng.standard_normal(400) * np.exp(-np.arange(400) / 60) * .15
    save(name, reverb(blast + boom + rumble + mech, .5, .4))
pass
tt = t(3.0); n = rng.standard_normal(len(tt))
save('explosion', reverb(lp_fast(n, 6) * env(tt, .002, .08) * 1.5 + lp_fast(n, 90) * env(tt, .01, .7) * 6 + np.sin(2 * np.pi * 38 * tt) * env(tt, .005, .5) * 1.2, .9, .5))
tt = t(.25); save('click', np.where(tt < .006, rng.standard_normal(len(tt)), 0) * np.exp(-tt / .003) + np.where((tt > .08) & (tt < .09), rng.standard_normal(len(tt)) * .6, 0))
for k, (f0, d) in enumerate([(92, 1.4), (78, 1.8), (110, 1.1), (70, 2.2), (130, .8), (85, 1.6)]):
    tt = t(d); vib = 1 + .06 * np.sin(2 * np.pi * rng.uniform(3, 7) * tt) + .04 * rng.standard_normal(len(tt)).cumsum() / np.sqrt(len(tt)) * 8
    ph = np.cumsum(2 * np.pi * f0 * vib * (1 - .25 * tt / d) / SR)
    src = np.sign(np.sin(ph)) * .5 + np.sin(2 * ph) * .3 + rng.standard_normal(len(tt)) * .45   # buzzy, breathy throat
    out = np.zeros_like(tt)
    for fhz, bw, g in [(550, 120, 1), (900, 160, .7), (2400, 300, .35)]:     # crude formants via resonators
        r = np.exp(-np.pi * bw / SR); c = 2 * r * np.cos(2 * np.pi * fhz * (1 + .15 * np.sin(2 * np.pi * .7 * tt)) / SR)
        y = np.zeros_like(tt); y1 = y2 = 0.0
        for i in range(len(tt)): yy = src[i] + c[i] * y1 - r * r * y2; y2, y1 = y1, yy; y[i] = yy
        out += y * g
    save(f'groan{k}', reverb(out * env(tt, .08, d * .6), .3, .25))
tt = t(.6); n = rng.standard_normal(len(tt)); save('scream', reverb(np.sin(np.cumsum(2 * np.pi * (700 + 300 * np.sin(2 * np.pi * 9 * tt)) / SR)) * env(tt, .02, .3) + lp_fast(n, 2) * env(tt, .01, .25) * .6, .4, .3))
for k in range(4):
    tt = t(.18); n = rng.standard_normal(len(tt)); save(f'step{k}', lp_fast(n, 6 + k * 2) * env(tt, .002, .03) + lp_fast(n, 60) * env(tt, .001, .02) * 3)
tt = t(.35); n = rng.standard_normal(len(tt)); save('flesh', lp_fast(n, 12) * env(tt, .001, .05) * 2 + np.sin(2 * np.pi * 90 * tt) * env(tt, .001, .04))
tt = t(.3); n = rng.standard_normal(len(tt)); save('ricochet', np.sin(np.cumsum(2 * np.pi * (3200 - 6000 * tt) / SR)) * env(tt, .001, .06) * .5 + lp_fast(n, 2) * env(tt, .0005, .01))
tt = t(.4); n = rng.standard_normal(len(tt)); save('hitmark', np.sin(2 * np.pi * 1800 * tt) * env(tt, .001, .03))
tt = t(.5); n = rng.standard_normal(len(tt)); save('reload', np.where((tt > .02) & (tt < .05), n, 0) * .7 + np.where((tt > .3) & (tt < .33), n, 0))
tt = t(1.2); save('heartbeat', np.sin(2 * np.pi * 50 * tt) * (np.exp(-((tt - .05) / .03) ** 2) + .7 * np.exp(-((tt - .32) / .035) ** 2)))
tt = t(12.0); n = rng.standard_normal(len(tt))
w = lp_fast(n, 200) * (0.6 + .4 * np.sin(2 * np.pi * tt / 12 * 3) ** 2) + lp_fast(n, 25) * .15
xf = int(SR * .5); w[:xf] = w[:xf] * np.linspace(0, 1, xf) + w[-xf:] * np.linspace(1, 0, xf); w = w[:-xf]
save('wind', w)
# rain: dense filtered noise with random droplet ticks, seamless loop
tt = t(10.0); n = rng.standard_normal(len(tt))
r = lp_fast(n, 3) * .5 + lp_fast(n, 14) * .8
drops = np.zeros(len(tt)); idx = rng.integers(0, len(tt) - 300, 4000)
for i in idx: drops[i:i + 300] += rng.standard_normal(300) * np.exp(-np.arange(300) / 40) * rng.uniform(.1, .5)
r += drops
xf = int(SR * .5); r[:xf] = r[:xf] * np.linspace(0, 1, xf) + r[-xf:] * np.linspace(1, 0, xf); r = r[:-xf]
save('rain', r)
# engine: a loop of firing pulses (pitch is shifted in-game by speed)
tt = t(2.0); f = 46.0
ph = 2 * np.pi * f * tt
eng = np.sign(np.sin(ph)) * .3 + np.sin(ph * 2) * .35 + np.sin(ph * .5) * .25 + lp_fast(rng.standard_normal(len(tt)), 12) * .35
eng = lp_fast(eng, 4)
xf = int(SR * .2); eng[:xf] = eng[:xf] * np.linspace(0, 1, xf) + eng[-xf:] * np.linspace(1, 0, xf); eng = eng[:-xf]
save('engine', eng)
tt = t(1.5); sk = lp_fast(rng.standard_normal(len(tt)), 2) * (1 + .3 * np.sin(2 * np.pi * 13 * tt))
sk = np.diff(np.concatenate([[0], sk])) * 4 + sk * .3
xf = int(SR * .1); sk[:xf] = sk[:xf] * np.linspace(0, 1, xf) + sk[-xf:] * np.linspace(1, 0, xf); sk = sk[:-xf]
save('skid', sk)
print('ok', sorted(os.listdir(OUT)))

# harbor air-raid siren (Part Two): a slow wailing rise and fall with a little grit, 8 s, loopable-ish
tt = t(8.0); f = 380 + 260 * (0.5 - 0.5 * np.cos(2 * np.pi * tt / 4.0))
ph = np.cumsum(2 * np.pi * f / SR); s = np.sign(np.sin(ph)) * .25 + np.sin(ph) * .5 + np.sin(2 * ph) * .15
save('siren', reverb(lp(s, .25) * np.minimum(tt / .4, 1) * np.minimum((8 - tt) / .4, 1) * .7, .8, .5))
