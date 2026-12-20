"""Базовые кирпичики синтеза: всё считается numpy, без внешних сэмплов."""
import numpy as np
from scipy import signal

SR = 44100
RNG = np.random.default_rng(980)  # 980 — год, детерминизм сборки


def t(dur):
    return np.arange(int(SR * dur)) / SR


def env_adsr(n, a=0.005, d=0.05, s=0.6, r=0.1):
    a_n, d_n, r_n = int(a * SR), int(d * SR), int(r * SR)
    s_n = max(0, n - a_n - d_n - r_n)
    e = np.concatenate([
        np.linspace(0, 1, max(a_n, 1)),
        np.linspace(1, s, max(d_n, 1)),
        np.full(s_n, s),
        np.linspace(s, 0, max(r_n, 1)),
    ])
    return np.pad(e, (0, max(0, n - len(e))))[:n]


def exp_decay(n, tau):
    return np.exp(-np.arange(n) / SR / tau)


def noise(n):
    return RNG.standard_normal(n)


def lp(x, f, order=2):
    return signal.sosfilt(signal.butter(order, min(f, SR / 2 - 100), 'low', fs=SR, output='sos'), x)


def hp(x, f, order=2):
    return signal.sosfilt(signal.butter(order, f, 'high', fs=SR, output='sos'), x)


def bp(x, lo, hi, order=2):
    return signal.sosfilt(signal.butter(order, [lo, min(hi, SR / 2 - 100)], 'band', fs=SR, output='sos'), x)


def sine(f, dur, phase=0.0):
    f = np.broadcast_to(f, (int(SR * dur),)) if np.isscalar(f) else f
    return np.sin(2 * np.pi * np.cumsum(f) / SR + phase)


def sweep(f0, f1, dur, curve='exp'):
    n = int(SR * dur)
    if curve == 'exp':
        f = f0 * (f1 / f0) ** (np.arange(n) / n)
    else:
        f = np.linspace(f0, f1, n)
    return sine(f, dur)


def saw(f, dur):
    n = int(SR * dur)
    f = np.full(n, f) if np.isscalar(f) else f
    ph = np.cumsum(f) / SR
    return 2 * (ph % 1.0) - 1


def square(f, dur, duty=0.5):
    n = int(SR * dur)
    f = np.full(n, f) if np.isscalar(f) else f
    ph = np.cumsum(f) / SR
    return np.where((ph % 1.0) < duty, 1.0, -1.0)


def pluck(f, dur, damp=0.996, bright=0.5):
    """Karplus-Strong через lfilter (быстро): гусли, струна, лютня."""
    n = int(SR * dur)
    N = max(4, int(round(SR / f)))
    exc = RNG.uniform(-1, 1, N)
    exc = lp(exc, 2500 + 7000 * bright, 1)
    x = np.zeros(n)
    x[:N] = exc[:min(N, n)]
    a = np.zeros(N + 2)
    a[0] = 1.0
    a[N] = -damp * 0.5
    a[N + 1] = -damp * 0.5
    return signal.lfilter([1.0], a, x)


def fm_bell(f, dur, ratio=3.5, index=4.0, tau=1.5):
    n = int(SR * dur)
    tt = t(dur)
    mod = np.sin(2 * np.pi * f * ratio * tt) * index * exp_decay(n, tau * 0.6)
    return np.sin(2 * np.pi * f * tt + mod) * exp_decay(n, tau)


def reverb(x, wet=0.25, size=0.35, damp=4000):
    """Простая шрёдеровская реверберация на гребнях и all-pass."""
    delays = [int(SR * d) for d in (0.0297, 0.0371, 0.0411, 0.0437)]
    out = np.zeros(len(x) + int(SR * size * 3))
    xin = np.pad(x, (0, len(out) - len(x)))
    acc = np.zeros_like(out)
    for d in delays:
        c = np.zeros_like(out)
        g = 0.78 + size * 0.15
        for i in range(len(out)):
            c[i] = xin[i] + (c[i - d] * g if i >= d else 0)
        acc += c
    acc = lp(acc / len(delays), damp, 1)
    return (xin * (1 - wet) + acc * wet)


def fast_reverb(x, wet=0.25, size=0.8, damp=4000):
    """Быстрая реверберация: свёртка с затухающим шумом."""
    n = int(SR * size)
    ir = noise(n) * exp_decay(n, size / 4)
    ir = lp(ir, damp, 1)
    ir[:int(0.004 * SR)] *= np.linspace(0, 1, int(0.004 * SR))
    ir /= np.sqrt(np.sum(ir ** 2)) + 1e-9
    wetsig = signal.fftconvolve(x, ir)[: len(x) + n]
    dry = np.pad(x, (0, len(wetsig) - len(x)))
    return dry * (1 - wet) + wetsig * wet


def pan_stereo(x, pan=0.0):
    l = np.cos((pan + 1) * np.pi / 4)
    r = np.sin((pan + 1) * np.pi / 4)
    return np.stack([x * l, x * r], axis=1)


def normalize(x, peak=0.89):
    m = np.max(np.abs(x)) + 1e-9
    return x / m * peak


def fade(x, a=0.003, b=0.01):
    n = len(x)
    an, bn = int(a * SR), int(b * SR)
    x = x.copy()
    if an:
        x[:an] *= np.linspace(0, 1, an)
    if bn:
        x[-bn:] *= np.linspace(1, 0, bn)
    return x


def mix(*parts, length=None):
    L = length or max(len(p) for p in parts)
    out = np.zeros(L)
    for p in parts:
        out[: len(p)] += p[:L]
    return out


def place(base, snd, at):
    i = int(at * SR)
    end = min(len(base), i + len(snd))
    if i < len(base):
        base[i:end] += snd[: end - i]
    return base


def loopable(x, xf=0.5):
    """Делает цикл бесшовным: кроссфейд хвоста в начало."""
    n = int(xf * SR)
    head, tail = x[:n].copy(), x[-n:].copy()
    w = np.linspace(0, 1, n)
    body = x[: len(x) - n].copy()
    body[:n] = head * w + tail * (1 - w)
    return body


def soft_clip(x, drive=1.5):
    return np.tanh(x * drive) / np.tanh(drive)
