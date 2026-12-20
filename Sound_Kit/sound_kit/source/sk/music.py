"""Музыка и музыкальные стингеры. Всё синтезируется: гусли (Karplus-Strong),
флейта, хор (формантный пад), рамочный барабан, рог, варган. Детерминированно."""
import numpy as np
from .dsp import *


def mtof(m):
    return 440.0 * 2 ** ((np.asarray(m, dtype=float) - 69) / 12)


class Track:
    def __init__(self, seconds, tail=3.0):
        self.L = int(seconds * SR)
        self.tail = int(tail * SR)
        self.buf = np.zeros((self.L + self.tail, 2))

    def add(self, snd, at, gain=1.0, pan=0.0):
        i = int(at * SR)
        if i >= self.L:
            return
        st = pan_stereo(snd, pan) * gain
        end = min(len(self.buf), i + len(st))
        self.buf[i:end] += st[: end - i]

    def render(self, wet=0.22, size=1.6, loop=True, peak=0.85):
        b = self.buf
        if wet > 0:
            ch = [fast_reverb(b[:, c], wet, size)[: len(b)] for c in range(2)]
            b = np.stack(ch, axis=1)
        if loop:
            out = b[: self.L].copy()
            tl = min(self.tail, len(b) - self.L)
            out[:tl] += b[self.L: self.L + tl]
        else:
            out = b
        return out / (np.max(np.abs(out)) + 1e-9) * peak


# ── инструменты ──
def gusli(m, dur=2.2, bright=.5):
    f = float(mtof(m))
    return pluck(f, dur, .9965, bright) * 1.6


def flute(m, dur, vib=5.0):
    f = float(mtof(m))
    n = int(SR * dur)
    ff = f * (1 + .006 * np.sin(2 * np.pi * vib * t(dur)) * np.linspace(0, 1, n))
    s = sine(ff, dur) + .25 * sine(ff * 2, dur) + .08 * sine(ff * 3, dur)
    s += bp(noise(n), f * .9, f * 3, 2) * .05
    return s * env_adsr(n, .08, .1, .8, .12) * .5


def choir(ms, dur, vowel='a', vib=4.8):
    forms = {'a': [(800, 90), (1150, 110), (2900, 200)], 'o': [(450, 70), (800, 80), (2830, 200)],
             'u': [(325, 60), (700, 80), (2700, 200)]}[vowel]
    n = int(SR * dur)
    out = np.zeros(n)
    for m in ms:
        for det in (-.12, 0, .1):
            f = float(mtof(m + det * .15))
            ff = f * (1 + .004 * np.sin(2 * np.pi * (vib + det) * t(dur) + det * 7))
            out += saw(ff, dur)
    src = lp(out, 5000, 1) / (len(ms) * 3)
    res = np.zeros(n)
    for fc, bw in forms:
        res += bp(src, fc - bw, fc + bw, 2)
    return res * env_adsr(n, dur * .3, .2, .9, dur * .35) * 1.2


def pad(ms, dur, bright=900):
    n = int(SR * dur)
    out = np.zeros(n)
    for m in ms:
        f = float(mtof(m))
        out += saw(f * 1.003, dur) + saw(f * .997, dur) + .5 * sine(f, dur)
    return lp(out, bright, 2) / (len(ms) * 2.5) * env_adsr(n, dur * .3, .2, .9, dur * .3)


def drone(m, dur, bright=500):
    f = float(mtof(m))
    n = int(SR * dur)
    s = saw(f, dur) * .5 + sine(f * .5, dur) * .6 + sine(f * 1.5, dur) * .15
    return lp(s, bright, 2) * env_adsr(n, 1.0, .5, 1.0, 1.0) * .6


def frame_drum(vel=1.0, low=True):
    f0 = 140 if low else 210
    n = int(SR * .5)
    s = sweep(f0, f0 * .45, .5) * exp_decay(n, .13) + bp(noise(n), 200, 1800, 1) * exp_decay(n, .03) * .7
    return s * vel * .8


def frame_drum_rim(vel=1.0):
    n = int(SR * .12)
    return (sine(520, .12) * exp_decay(n, .03) * .5 + bp(noise(n), 1500, 6000, 1) * exp_decay(n, .015) * .5) * vel


def taiko(vel=1.0):
    n = int(SR * .9)
    return (sweep(95, 38, .9) * exp_decay(n, .28) + bp(noise(n), 100, 1000, 1) * exp_decay(n, .04) * .6) * vel


def horn_note(m, dur, bright=.6):
    f = float(mtof(m))
    n = int(SR * dur)
    s = lp(saw(f, dur) * .6 + square(f * .5, dur, .3) * .25, 600 + bright * 2400, 2)
    return s * env_adsr(n, .06, .1, .85, .2)


def strings(m, dur, bright=1800):
    f = float(mtof(m))
    n = int(SR * dur)
    vb = 1 + .004 * np.sin(2 * np.pi * 5.2 * t(dur))
    s = saw(f * vb, dur) + saw(f * 1.004 * vb, dur) * .8
    return lp(s, bright, 2) * env_adsr(n, .25, .1, .9, .25) * .45


def varghan(m, dur):
    """Варган/хомус: монотонный гул со «скачущей» формантой."""
    f = float(mtof(m))
    n = int(SR * dur)
    s = saw(f, dur)
    tw = 600 + 500 * (np.sin(2 * np.pi * 5.0 * t(dur)) > 0).astype(float)
    tw = lp(tw, 25, 1)
    out = np.zeros(n)
    k = 80
    for i in range(0, n, k):
        fc = tw[min(i, n - 1)]
        out[i:i + k] = bp(s[max(0, i - 400):i + k], fc * .8, fc * 1.3, 1)[-len(out[i:i + k]):]
    return out * env_adsr(n, .02, .05, .9, .05) * .35


def bell_tone(m, dur, tau=1.4):
    f = float(mtof(m))
    return (fm_bell(f, dur, 2.76, 3.0, tau) * .55 + fm_bell(f * 2, dur, 1.5, 1.0, tau * .5) * .15)


def walk(rng, scale, start, n, step=2):
    idx = start
    out = []
    for _ in range(n):
        idx = int(np.clip(idx + rng.integers(-step, step + 1), 0, len(scale) - 1))
        out.append(scale[idx])
    return out


def make_scale(root, steps, octaves=3):
    s = []
    for o in range(octaves):
        s += [root + 12 * o + x for x in steps]
    return s

DORIAN = [0, 2, 3, 5, 7, 9, 10]
MIXO = [0, 2, 4, 5, 7, 9, 10]
MINOR = [0, 2, 3, 5, 7, 8, 10]
HARMMIN = [0, 2, 3, 5, 7, 8, 11]
PENT_MIN = [0, 3, 5, 7, 10]
PHRYG = [0, 1, 3, 5, 7, 8, 10]

# ──────────────────────────── ТРЕКИ ────────────────────────────
def _grid(bpm, bars, beats=4):
    beat = 60.0 / bpm
    return beat, beat * beats, beat * beats * bars


def gusli_arp(T, rng, chords, bar, pattern, vel=.55, oct_up=0, pan_spread=.5, start_bar=0, bars=None, bright=.5):
    bars = bars or len(chords) * 4
    for b in range(start_bar, bars):
        ch = chords[(b // 1) % len(chords)] if False else chords[b % len(chords)]
        for i, (off, deg) in enumerate(pattern):
            m = ch[deg % len(ch)] + 12 * (deg // len(ch)) + oct_up
            T.add(gusli(m, 2.4, bright), b * bar + off, vel * (1 if i % 4 else 1.15), pan=(rng.uniform(-1, 1)) * pan_spread)


def mus_menu():
    bpm, bars = 66, 14
    beat, bar, total = _grid(bpm, bars)
    rng = np.random.default_rng(9801)
    T = Track(total)
    chords = [[50, 57, 62, 65], [48, 55, 60, 64], [46, 53, 58, 62], [45, 52, 57, 60]]  # Dm C Bb Am
    for b in range(bars):
        c = chords[b % 4]
        T.add(drone(c[0] - 12, bar + 1.0), b * bar, .55, 0)
        T.add(pad(c[1:], bar + 1.0, 700), b * bar, .28, 0)
    pat = [(0, 0), (beat * .5, 1), (beat, 2), (beat * 1.5, 3), (beat * 2, 4), (beat * 2.5, 3), (beat * 3, 2), (beat * 3.5, 1)]
    gusli_arp(T, rng, chords, bar, pat, .5, 12, .6, 0, bars)
    sc = make_scale(62, DORIAN, 2)
    mel = walk(rng, sc, 7, bars * 3)
    for i, m in enumerate(mel):
        b = i // 3
        if b >= 2:
            T.add(flute(m, beat * rng.choice([1.5, 2.0, 3.0])), b * bar + (i % 3) * beat * 1.3, .35, .2)
    for b in range(4, bars):
        T.add(frame_drum(.6), b * bar, .5)
        T.add(frame_drum(.35, False), b * bar + beat * 2, .4)
    return T.render(.28, 1.8)


def mus_build():
    bpm, bars = 84, 16
    beat, bar, total = _grid(bpm, bars)
    rng = np.random.default_rng(9802)
    T = Track(total)
    chords = [[55, 59, 62, 67], [50, 54, 57, 62], [52, 55, 59, 64], [48, 52, 55, 60]]  # G D Em C
    for b in range(bars):
        c = chords[b % 4]
        T.add(drone(c[0] - 12, bar + .8, 420), b * bar, .35, 0)
        T.add(pad(c[1:], bar + .8, 600), b * bar, .18, 0)
    pat = [(0, 0), (beat, 2), (beat * 1.5, 3), (beat * 2, 1), (beat * 3, 2), (beat * 3.5, 4)]
    gusli_arp(T, rng, chords, bar, pat, .42, 12, .7, 0, bars, .6)
    sc = make_scale(67, MIXO, 2)
    mel = walk(rng, sc, 6, bars * 2, 2)
    for i, m in enumerate(mel):
        b = i // 2
        if b % 4 != 3 and b >= 2:
            T.add(flute(m, beat * rng.choice([1.0, 1.5, 2.0])), b * bar + (i % 2) * beat * 2 + beat * .5, .32, -.2)
    for b in range(bars):
        T.add(frame_drum_rim(.4), b * bar + beat * 1, .3)
        T.add(frame_drum_rim(.3), b * bar + beat * 3, .3)
        if b % 2 == 0:
            T.add(frame_drum(.5), b * bar, .35)
    return T.render(.24, 1.5)


def _drum_pattern(T, bar, beat, bars, start, kind):
    for b in range(start, bars):
        o = b * bar
        if kind == 'slow':
            T.add(taiko(1.0), o, .9); T.add(taiko(.7), o + beat * 2, .8)
            T.add(frame_drum(.5), o + beat * 3, .5)
        elif kind == 'fast':
            for k in range(8):
                v = 1.0 if k % 4 == 0 else .55
                T.add(taiko(v) if k % 2 == 0 else frame_drum(v * .6), o + k * beat * .5, .85 if k % 2 == 0 else .5)
        elif kind == 'gallop':
            for off, v in [(0, 1), (.5, .6), (.75, .8), (1.5, 1), (2.0, .6), (2.25, .6), (3.0, 1), (3.5, .6), (3.75, .8)]:
                T.add(frame_drum(v * .7, False), o + off * beat, .55)


def mus_siege_a():
    bpm, bars = 100, 16
    beat, bar, total = _grid(bpm, bars)
    rng = np.random.default_rng(9803)
    T = Track(total)
    prog = [[45, 52, 57], [45, 52, 57], [41, 48, 53], [43, 50, 55]]  # Am Am F G
    for b in range(bars):
        c = prog[b % 4]
        T.add(drone(c[0] - 12, bar + .5, 380), b * bar, .6)
        for k in range(4):
            T.add(strings(c[1 + (k % 2)] , beat * 1.2, 1100), b * bar + k * beat, .3, rng.uniform(-.4, .4))
    _drum_pattern(T, bar, beat, bars, 0, 'slow')
    for b in range(4, bars, 2):
        T.add(horn_note(57 + (0 if b % 4 == 0 else -2), beat * 2.5), b * bar, .38, -.1)
        T.add(horn_note(64 + (0 if b % 4 == 0 else -2), beat * 2.5), b * bar + beat * 2.5, .3, .1)
    return T.render(.2, 1.7)


def mus_siege_b():
    bpm, bars = 126, 16
    beat, bar, total = _grid(bpm, bars)
    rng = np.random.default_rng(9804)
    T = Track(total)
    prog = [[40, 47, 52], [40, 47, 52], [38, 45, 50], [36, 43, 48]]  # Em Em D C
    for b in range(bars):
        c = prog[b % 4]
        T.add(drone(c[0] - 12, bar + .3, 420), b * bar, .7)
        for k in range(8):
            T.add(strings(c[k % 3] + 12, beat * .6, 1500), b * bar + k * beat * .5, .28, rng.uniform(-.5, .5))
    _drum_pattern(T, bar, beat, bars, 0, 'fast')
    sc = make_scale(52, PHRYG, 2)
    for b in range(2, bars):
        for k in range(2):
            T.add(horn_note(sc[(b * 3 + k * 2) % len(sc)], beat * 1.8, .8), b * bar + k * beat * 2, .34, rng.uniform(-.4, .4))
    return T.render(.18, 1.4)


def mus_steppe():
    bpm, bars = 108, 16
    beat, bar, total = _grid(bpm, bars)
    rng = np.random.default_rng(9805)
    T = Track(total)
    root = 50
    for b in range(bars):
        T.add(varghan(root - 12, bar + .1), b * bar, .55)
        T.add(drone(root - 12, bar + .5, 300), b * bar, .35)
    _drum_pattern(T, bar, beat, bars, 0, 'gallop')
    sc = make_scale(root + 12, PENT_MIN, 2)
    mel = walk(rng, sc, 4, bars * 6, 2)
    for i, m in enumerate(mel):
        b, k = divmod(i, 6)
        if b >= 2 and k % 2 == 0 or (k == 3 and b % 2):
            T.add(gusli(m, 1.2, .8), b * bar + k * beat * .66, .5, rng.uniform(-.6, .6))
    for b in range(8, bars):
        T.add(strings(root + 12, bar, 1000), b * bar, .25)
        T.add(strings(root + 19, bar, 1000), b * bar, .2)
    return T.render(.16, 1.3)


def mus_pagan():
    bpm, bars = 58, 12
    beat, bar, total = _grid(bpm, bars)
    rng = np.random.default_rng(9806)
    T = Track(total)
    for b in range(bars):
        T.add(drone(38, bar + 1.0, 300), b * bar, .7)
        T.add(choir([50, 57], bar + 1.5, 'o'), b * bar, .35)
    for b in range(1, bars):
        T.add(frame_drum(1.0), b * bar, .8)
        T.add(frame_drum(.7), b * bar + beat * 1.5, .6)
        T.add(frame_drum(.8), b * bar + beat * 2.75, .6)
        if b % 2 == 0:
            T.add(frame_drum_rim(.6), b * bar + beat * 3.5, .3)
    sc = make_scale(57, DORIAN, 2)
    mel = walk(rng, sc, 5, bars * 2, 1)
    for i, m in enumerate(mel):
        if i % 2 == 0 and i >= 4:
            T.add(choir([m], beat * 3.2, 'u'), (i // 2) * bar + beat * .5, .3, rng.uniform(-.3, .3))
    for b in range(2, bars, 3):
        T.add(bell_tone(81, 3.5, 1.0), b * bar + beat * 3, .18, .4)
    return T.render(.3, 2.0)


def mus_orthodox():
    bpm, bars = 54, 12
    beat, bar, total = _grid(bpm, bars)
    rng = np.random.default_rng(9807)
    T = Track(total)
    prog = [[50, 57, 62, 65], [46, 53, 58, 62], [48, 55, 60, 64], [45, 52, 57, 60]]  # Dm Bb C Am
    for b in range(bars):
        c = prog[b % 4]
        T.add(drone(c[0] - 12, bar + 1.5, 260), b * bar, .55)
        T.add(choir(c[1:], bar + 1.5, 'a'), b * bar, .55, 0)
        T.add(choir([c[0] + 12], bar + 1.5, 'o'), b * bar, .22, -.3)
    sc = make_scale(62, MINOR, 2)
    mel = walk(rng, sc, 4, bars * 2, 1)
    for i, m in enumerate(mel):
        if i >= 4 and i % 2 == 0:
            T.add(choir([m], beat * 3.5, 'a'), (i // 2) * bar + beat * .5, .3, rng.uniform(-.3, .3))
    for b in range(1, bars, 2):
        T.add(bell_tone(86, 4.0, 1.6), b * bar + beat * 2, .22, -.3)
    T.add(bell_tone(50, 6.0, 2.2), 0, .35)
    return T.render(.38, 2.4)


def mus_epilogue():
    bpm, bars = 66, 12
    beat, bar, total = _grid(bpm, bars)
    rng = np.random.default_rng(9808)
    T = Track(total)
    prog = [[43, 50, 55, 59], [40, 47, 52, 55], [48, 55, 60, 64], [50, 57, 62, 66]]  # G Em C D
    for b in range(bars):
        c = prog[b % 4]
        T.add(pad(c, bar + 1.0, 800), b * bar, .35)
        T.add(strings(c[1] + 12, bar, 1400), b * bar, .22, -.2)
        T.add(strings(c[2] + 12, bar, 1400), b * bar, .22, .2)
    pat = [(0, 0), (beat, 2), (beat * 2, 3), (beat * 3, 1)]
    gusli_arp(T, rng, prog, bar, pat, .45, 12, .5, 0, bars, .5)
    sc = make_scale(67, MIXO, 2)
    mel = walk(rng, sc, 7, bars * 2, 2)
    for i, m in enumerate(mel):
        if i >= 2:
            T.add(flute(m, beat * 2.5), (i // 2) * bar + (i % 2) * beat * 2, .3, .15)
    T.add(bell_tone(79, 5.0, 1.8), 0, .25)
    return T.render(.3, 2.0)


# ── короткие музыкальные фразы (стингеры) ──
def _seq(T, notes, inst, at=0.0, step=.35, gain=.5):
    for i, (m, d) in enumerate(notes):
        T.add(inst(m, d), at + i * step, gain)


def sting_victory():
    T = Track(9.0, 3)
    for m, at, d in [(55, 0, 2.8), (59, .5, 2.4), (62, 1.0, 2.8), (67, 1.5, 3.4)]:
        T.add(horn_note(m, d, .8), at, .45, -.1 + .1 * (m % 3 - 1))
    T.add(taiko(1.0), 0, .9); T.add(taiko(.8), 1.0, .8); T.add(taiko(1.0), 1.5, .9)
    for i, m in enumerate([79, 83, 86, 91]):
        T.add(bell_tone(m, 3.0, 1.0), 1.5 + i * .18, .3, .3)
    for i, m in enumerate([67, 71, 74, 79, 83]):
        T.add(gusli(m, 2.5, .6), 2.2 + i * .12, .45, (i - 2) * .3)
    T.add(choir([55, 62, 67], 4.0, 'a'), 1.5, .5)
    return T.render(.3, 1.8, loop=False)


def sting_defeat():
    T = Track(9.0, 3)
    T.add(drone(31, 8, 250), 0, .8)
    for m, at in [(62, .0), (61, 1.4), (57, 2.8)]:
        T.add(horn_note(m - 12, 2.2, .3), at, .45)
    T.add(taiko(1.0), 0, 1.0); T.add(taiko(.7), 1.4, .8); T.add(taiko(.6), 2.8, .8)
    T.add(bell_tone(50, 7, 2.2), 1.0, .4)
    T.add(choir([50, 53, 57], 5.0, 'o'), 2.0, .45)
    return T.render(.35, 2.0, loop=False)


def sting_year_card(era):
    """Короткая карточка года: гусли + колокол; тональность зависит от эпохи."""
    modes = {'pagan': (50, DORIAN), 'faith': (53, MIXO), 'frontier': (45, PENT_MIN), 'late': (43, MINOR)}
    root, sc = modes[era]
    rng = np.random.default_rng({'pagan': 11, 'faith': 12, 'frontier': 13, 'late': 14}[era])
    T = Track(5.5, 2)
    s = make_scale(root + 12, sc, 2)
    for i in range(5):
        T.add(gusli(s[(i * 2) % len(s)] + (12 if i > 2 else 0), 2.0, .55), i * .22, .5, (i - 2) * .25)
    T.add(bell_tone(root + 24 if era != 'late' else root + 12, 4.5, 1.8), 1.0, .35)
    T.add(drone(root - 12, 5, 350), 0, .4)
    if era == 'pagan':
        T.add(frame_drum(1.0), 0, .8); T.add(frame_drum(.7), .45, .6)
    if era == 'faith':
        T.add(choir([root + 7, root + 12], 3.5, 'a'), .6, .4)
    if era == 'frontier':
        T.add(horn_note(root + 7, 1.8, .9), 0, .35)
        T.add(frame_drum(.8, False), .0, .6)
    if era == 'late':
        T.add(bell_tone(root, 5.0, 2.4), 0, .45)
    return T.render(.3, 1.8, loop=False)
