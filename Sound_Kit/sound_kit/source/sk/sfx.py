"""Звуковые эффекты. Каждая функция возвращает моно-массив float (-1..1).
Имена совпадают с ключами манифеста; привязка к текстурам задана в manifest.py."""
import numpy as np
from .dsp import *

R = RNG


def nz(dur, lo, hi, tau, order=2):
    n = int(SR * dur)
    x = bp(noise(n), lo, hi, order) * exp_decay(n, tau)
    k = max(2, int(n * .3))  # мягкий хвост, чтобы шум не обрывался щелчком
    x[-k:] *= np.cos(np.linspace(0, np.pi / 2, k)) ** 2
    return x


def thump(f0, f1, dur, tau):
    n = int(SR * dur)
    return sweep(f0, f1, dur) * exp_decay(n, tau)


def vary(fn, k):
    """k-й вариант (разные seed-подобные сдвиги питча/времени)."""
    return fn(k)

# ───────────────────────────── ИНТЕРФЕЙС ─────────────────────────────
def ui_hover(k=0):
    return fade(sine(1800 + 120 * k, 0.04) * exp_decay(int(SR * .04), .012) * 0.35)

def ui_click(k=0):
    a = sine(900, .07) * exp_decay(int(SR * .07), .02)
    b = nz(.05, 2000, 7000, .008) * 0.5
    return fade(mix(a * .6, b))

def ui_click_small(k=0):
    return fade(mix(sine(1300, .045) * exp_decay(int(SR * .045), .012) * .5, nz(.03, 3000, 9000, .005) * .3))

def ui_tab(k=0):
    # деревянный «тук» + короткий шорох свитка
    w = mix(thump(520, 260, .09, .03) * .7, nz(.07, 800, 3000, .02) * .35)
    return fade(w)

def ui_open_panel(k=0):
    n = int(SR * .35)
    s = bp(noise(n), 600, 4500) * np.hanning(n) * .35
    return fade(mix(s, np.pad(thump(300, 180, .12, .04) * .5, (int(SR * .22), 0))[:n]))

def ui_close_panel(k=0):
    return ui_open_panel()[::-1] * .8

def ui_toggle_on(k=0):
    return fade(mix(sine(700, .06) * exp_decay(int(SR * .06), .02), np.pad(sine(1050, .08) * exp_decay(int(SR * .08), .03), (int(SR * .04), 0))) * .5)

def ui_toggle_off(k=0):
    return fade(mix(sine(1050, .06) * exp_decay(int(SR * .06), .02), np.pad(sine(700, .08) * exp_decay(int(SR * .08), .03), (int(SR * .04), 0))) * .5)

def ui_slider_tick(k=0):
    return fade(sine(2400, .02) * exp_decay(int(SR * .02), .006) * .3)

def ui_denied(k=0):
    n = int(SR * .22)
    s = square(150, .22) * 0.4 * exp_decay(n, .09)
    s = lp(s + sine(110, .22) * .5, 900)
    return fade(s * np.concatenate([np.ones(n // 2), np.ones(n - n // 2) * .7]))

def ui_confirm(k=0):
    s = mix(fm_bell(880, .5, 2.0, 1.5, .25), np.pad(fm_bell(1320, .5, 2.0, 1.5, .25), (int(SR * .07), 0)))
    return fade(s * .6)

def ui_coin(k=0):
    f = 2200 + 250 * (k % 3)
    s = mix(fm_bell(f, .45, 3.1, 2.5, .2) * .6, np.pad(fm_bell(f * 1.25, .35, 3.1, 2.5, .15), (int(SR * .05), 0)) * .5)
    return fade(s)

def ui_food(k=0):
    return fade(mix(thump(200, 110, .1, .03) * .6, np.pad(thump(240, 130, .1, .03) * .5, (int(SR * .06), 0)), nz(.12, 1500, 5000, .04) * .3))

def ui_save(k=0):
    return fade(mix(nz(.25, 1500, 6000, .08) * .4, np.pad(thump(180, 90, .15, .05) * .7, (int(SR * .2), 0))))

def ui_load(k=0):
    return ui_save()[::-1] * .8

def ui_pause(k=0):
    return fade(sweep(700, 260, .22) * exp_decay(int(SR * .22), .09) * .5)

def ui_resume(k=0):
    return fade(sweep(260, 700, .22) * exp_decay(int(SR * .22), .09) * .5)

def ui_countdown_tick(k=0):
    return fade(mix(thump(900, 700, .08, .025) * .6, nz(.03, 3000, 8000, .006) * .3))

def ui_countdown_final(k=0):
    return fade(fm_bell(660, .5, 2.0, 2.0, .3) * .6)

def ui_scroll_unroll(k=0):
    n = int(SR * .5)
    x = bp(noise(n), 400, 5000) * (0.4 + 0.6 * np.abs(sine(18, .5))) * np.hanning(n)
    return fade(x * .45)

def ui_seal_stamp(k=0):
    return fade(mix(thump(150, 60, .22, .06) * .9, nz(.1, 300, 2000, .03) * .5, np.pad(nz(.12, 1500, 5000, .03) * .25, (int(SR * .03), 0))))

# ───────────────────────────── БОЙ (юниты) ─────────────────────────────
def sword_swing(k=0):
    n = int(SR * .2)
    x = bp(noise(n), 1200 + 300 * k, 6000, 1) * np.sin(np.linspace(0, np.pi, n)) ** 1.5
    return fade(x * .6)

def sword_hit_flesh(k=0):
    return fade(mix(thump(180 + 20 * k, 70, .16, .05) * .9, nz(.12, 400, 3000, .035) * .6, nz(.05, 3000, 8000, .01) * .3))

def sword_hit_shield(k=0):
    f = 520 + 60 * k
    return fade(mix(fm_bell(f, .5, 2.76, 3.5, .12) * .5, nz(.06, 2000, 9000, .008) * .5, thump(140, 60, .1, .03) * .4))

def spear_thrust(k=0):
    n = int(SR * .15)
    return fade(bp(noise(n), 800, 3500, 1) * np.sin(np.linspace(0, np.pi, n)) * .45)

def spear_hit(k=0):
    return fade(mix(thump(220, 90, .13, .04) * .8, nz(.1, 600, 4000, .03) * .55))

def arrow_draw(k=0):
    n = int(SR * .35)
    creak = bp(noise(n), 300, 1400) * (0.3 + 0.7 * np.linspace(0, 1, n)) * (0.6 + 0.4 * np.abs(sine(30, .35)))
    return fade(creak * .35)

def arrow_shot(k=0):
    s = thump(240 + 20 * k, 90, .09, .025) * .7
    n = int(SR * .25)
    w = bp(noise(n), 2500, 9000, 1) * exp_decay(n, .06) * np.linspace(1, .3, n)
    return fade(mix(s, w * .5))

def arrow_hit_flesh(k=0):
    return fade(mix(thump(160, 80, .1, .03) * .8, nz(.08, 800, 3500, .02) * .5))

def arrow_hit_wall(k=0):
    return fade(mix(thump(300, 140, .07, .02) * .7, nz(.05, 1500, 7000, .01) * .6, sine(1900 + 100 * k, .12) * exp_decay(int(SR * .12), .04) * .15))

def arrow_hit_shield(k=0):
    return fade(mix(thump(260, 120, .09, .03) * .6, nz(.07, 1000, 5000, .02) * .6, fm_bell(700, .2, 1.4, 1.2, .06) * .25))

def crossbow_shot(k=0):
    return fade(mix(thump(150, 60, .14, .04) * 1.0, nz(.05, 1500, 6000, .012) * .6, nz(.3, 2000, 7000, .08) * .3))

def crossbow_reload(k=0):
    # ворот: серия щелчков зубчатки
    L = np.zeros(int(SR * .9))
    for i in range(9):
        place(L, nz(.04, 1200, 5000, .008) * (.35 + .03 * i) + thump(260 + 15 * i, 180, .04, .01) * .3, i * .085)
    return fade(L)

def bolt_hit(k=0):
    return fade(mix(thump(140, 55, .14, .04) * 1.0, nz(.1, 600, 3500, .03) * .6))

def militia_hit(k=0):
    return fade(mix(thump(110 + 10 * k, 50, .18, .06) * 1.0, nz(.08, 200, 1500, .03) * .4))

def _grunt(f0, dur, vowel, k):
    n = int(SR * dur)
    f = f0 * (1 + 0.15 * np.sin(np.linspace(0, 3, n))) * np.linspace(1.15, .8, n)
    src = saw(f, dur) * 0.5 + noise(n) * 0.12
    out = np.zeros(n)
    for fc, bw, g in vowel:
        out += bp(src, fc - bw, fc + bw, 2) * g
    return out * env_adsr(n, .01, .05, .6, dur * .4)

def hurt_male(k=0):
    vows = [[(600, 150, 1), (1000, 200, .6)], [(450, 120, 1), (900, 180, .6)], [(700, 160, 1), (1150, 220, .5)]]
    return fade(_grunt(110 + 14 * k, .28, vows[k % 3], k) * .75)

def death_male(k=0):
    vows = [[(500, 140, 1), (900, 180, .6)], [(420, 120, 1), (800, 170, .6)]]
    g = _grunt(120 - 8 * k, .6, vows[k % 2], k)
    body = np.pad(mix(thump(90, 40, .2, .07) * .7, nz(.25, 200, 1200, .08) * .35), (int(SR * .45), 0))
    return fade(mix(g * .6, body))

def shield_block(k=0):
    return sword_hit_shield(k)

def footstep_grass(k=0):
    return fade(mix(nz(.09, 500, 3000, .025) * .5, thump(120, 70, .06, .02) * .3))

def footstep_stone(k=0):
    return fade(mix(nz(.06, 1500, 6000, .012) * .5, thump(200, 110, .05, .015) * .35))

def footstep_wood(k=0):
    return fade(mix(thump(280 + 25 * k, 150, .08, .025) * .7, nz(.05, 800, 3500, .015) * .35))

def horse_step(k=0):
    return fade(mix(thump(160 + 12 * k, 80, .09, .025) * .7, nz(.06, 700, 3500, .015) * .45))

def horse_gallop_loop(k=0):
    d = 1.2
    L = np.zeros(int(SR * d))
    for i, off in enumerate([0, .12, .24, .42, .72, .84, .96, 1.14]):
        if off < d:
            place(L, horse_step(i % 3) * (1 if i % 4 != 3 else .75), off)
    return L

def horse_neigh(k=0):
    d = .9
    n = int(SR * d)
    tt = np.linspace(0, 1, n)
    f = (700 + 700 * np.sin(np.pi * tt) ** .7 - 260 * tt) * (1 + .02 * k)
    src = saw(f, d) + noise(n) * .25
    out = bp(src, 500, 2800, 2) * 0.7 + bp(src, 2500, 5000, 1) * .15
    return fade(out * env_adsr(n, .05, .1, .7, .3) * .55)

def cavalry_impact(k=0):
    return fade(mix(thump(110, 40, .3, .1) * 1.0, nz(.2, 300, 2500, .06) * .6, horse_neigh() [: int(SR * .25)] * .2))

def cart_creak_loop(k=0):
    d = 1.6
    n = int(SR * d)
    wob = 380 + 90 * np.sin(2 * np.pi * 1.7 * t(d)) + 40 * np.sin(2 * np.pi * 5.3 * t(d))
    x = bp(saw(wob, d) * .5 + noise(n) * .2, 300, 1800, 2) * (0.5 + 0.5 * np.abs(sine(1.7, d)))
    rumble = lp(noise(n), 260) * .5
    return loopable(mix(x * .35, rumble * .5), .2)

def cart_unload(k=0):
    return fade(mix(thump(140, 60, .25, .08), nz(.35, 200, 1800, .12) * .5, np.pad(thump(110, 50, .2, .07) * .6, (int(SR * .15), 0))))

# ───────────────────────────── ОСАДА ─────────────────────────────
def ram_hit(k=0):
    return fade(mix(thump(95 - 5 * k, 32, .6, .18) * 1.0, nz(.4, 80, 900, .12) * .7, nz(.15, 1500, 5000, .02) * .25))

def ram_creak_loop(k=0):
    d = 1.4
    n = int(SR * d)
    f = 150 + 60 * np.sin(2 * np.pi * 1.1 * t(d))
    return loopable(bp(saw(f, d) * .6 + noise(n) * .15, 120, 900, 2) * .45, .2)

def catapult_release(k=0):
    return fade(mix(thump(75, 38, .5, .14) * 1.0, nz(.12, 400, 2500, .03) * .8, nz(.5, 500, 3000, .15) * .35, np.pad(nz(.18, 200, 1400, .06) * .5, (int(SR * .08), 0))))

def trebuchet_release(k=0):
    d = 1.0
    n = int(SR * d)
    whoosh = bp(noise(n), 200, 1600, 1) * np.sin(np.linspace(0, np.pi, n)) ** 2 * .5
    return fade(mix(thump(60, 30, .7, .22) * 1.1, whoosh, nz(.1, 600, 3000, .02) * .6))

def projectile_whoosh(k=0):
    n = int(SR * .6)
    return fade(bp(noise(n), 300 + 150 * k, 2200, 1) * np.sin(np.linspace(0, np.pi, n)) * .35)

def boulder_impact_wall(k=0):
    return fade(mix(thump(80, 28, .8, .25) * 1.2, nz(.7, 70, 1200, .22) * .8, nz(.5, 1500, 6000, .08) * .25))

def stone_impact(k=0):
    return fade(mix(thump(110, 40, .4, .12) * 1.0, nz(.3, 200, 2500, .08) * .6))

def fireball_whoosh(k=0):
    n = int(SR * .8)
    return fade(mix(bp(noise(n), 150, 1800, 2) * np.sin(np.linspace(0, np.pi, n)) ** 1.2 * .6, lp(noise(n), 300) * .3))

def explosion(k=0):
    return fade(mix(thump(70, 25, 1.4, .35) * 1.3, lp(noise(int(SR * 1.8)), 900 - 100 * k, 2)[: int(SR * 1.8)] * exp_decay(int(SR * 1.8), .45) * .9, nz(.2, 1500, 8000, .04) * .4), .002, .08)

def fire_loop(k=0):
    d = 3.0
    n = int(SR * d)
    base = lp(noise(n), 700) * .35
    crack = np.zeros(n)
    for _ in range(26):
        place(crack, nz(.015, 1500, 7000, .004) * R.uniform(.2, .7), R.uniform(0, d - .05))
    return loopable(mix(base, crack * .6), .3)

def flame_burst(k=0):
    n = int(SR * .5)
    return fade(bp(noise(n), 200, 2500, 2) * np.sin(np.linspace(0, np.pi, n)) ** .6 * .6)

def ladder_thud(k=0):
    return fade(mix(thump(180, 80, .15, .05) * .9, nz(.1, 500, 3000, .03) * .5, np.pad(thump(150, 70, .1, .04) * .5, (int(SR * .1), 0))))

def siege_tower_creak_loop(k=0):
    d = 2.0
    n = int(SR * d)
    f = 90 + 30 * np.sin(2 * np.pi * .7 * t(d)) + 20 * np.sin(2 * np.pi * 2.1 * t(d))
    x = bp(saw(f, d) * .6 + noise(n) * .12, 70, 700, 2)
    rumble = lp(noise(n), 180) * .6
    return loopable(mix(x * .5, rumble * .5), .3)

def siege_tower_arrive(k=0):
    return fade(mix(thump(70, 30, .6, .2) * 1.0, nz(.5, 100, 1500, .15) * .6, np.pad(thump(150, 60, .3, .1) * .6, (int(SR * .25), 0))))

def wall_crumble(k=0):
    L = np.zeros(int(SR * 1.6))
    place(L, thump(70, 28, .8, .25) * 1.0, 0)
    place(L, nz(1.2, 100, 3000, .5) * .6, 0)
    for _ in range(14):
        place(L, mix(thump(R.uniform(120, 260), 60, .07, .02) * R.uniform(.2, .5), nz(.06, 800, 4000, .015) * .3), R.uniform(.15, 1.3))
    return fade(L, .002, .1)

def gate_destroyed(k=0):
    L = np.zeros(int(SR * 1.5))
    place(L, mix(thump(100, 35, .5, .15) * 1.0, nz(.4, 150, 2500, .12) * .7), 0)
    place(L, bp(noise(int(SR * .7)), 300, 2000) * exp_decay(int(SR * .7), .2) * .5, .1)
    for _ in range(8):
        place(L, thump(R.uniform(150, 300), 80, .06, .02) * .4, R.uniform(.2, 1.1))
    return fade(L, .002, .1)

def tower_collapse(k=0):
    L = np.zeros(int(SR * 2.6))
    place(L, mix(thump(55, 22, 1.4, .45) * 1.2, lp(noise(int(SR * 2.4)), 700)[: int(SR * 2.4)] * exp_decay(int(SR * 2.4), .8) * .8), 0)
    for _ in range(25):
        place(L, mix(thump(R.uniform(90, 240), 50, .09, .03) * R.uniform(.2, .5), nz(.08, 600, 3500, .02) * .3), R.uniform(.1, 2.2))
    return fade(L, .002, .15)

def dust_puff(k=0):
    return fade(nz(.4, 200, 1800, .12) * .25)

def drum_war(k=0):
    return fade(mix(thump(110, 52, .5, .16) * 1.0, nz(.06, 300, 2500, .01) * .35))

def drum_war_low(k=0):
    return fade(mix(thump(80, 38, .7, .22) * 1.1, nz(.08, 150, 1200, .02) * .25))

# ───────────────────────────── РОГА, КОЛОКОЛА ─────────────────────────────
def _horn(f, dur, bright, wob=0.0):
    n = int(SR * dur)
    ff = f * (1 + wob * np.sin(2 * np.pi * 5.5 * t(dur)))
    ff = ff * np.concatenate([np.linspace(.94, 1, int(.12 * SR)), np.ones(n - int(.12 * SR))])
    s = saw(ff, dur) * .6 + square(ff * .5, dur, .3) * .25
    s = lp(s, 700 + bright * 2500, 2) + noise(n) * .02
    return s * env_adsr(n, .08, .12, .85, .25)

def horn_rus(k=0):
    return fade(fast_reverb(_horn(196, 1.9, .6, .008), .3, 1.3) * .6)  # рог: низкий, долгий

def horn_rus_double(k=0):
    a = _horn(196, 1.2, .6, .008)
    b = _horn(262, 1.5, .6, .008)
    out = np.zeros(int(SR * 3.0))
    place(out, a, 0); place(out, b, 1.3)
    return fade(fast_reverb(out, .3, 1.3)[: int(SR * 3.2)] * .6)

def horn_pecheneg(k=0):
    # более высокий, резкий, с «рваным» вибрато — степной кабан/рог
    a = _horn(330, .7, 1.0, .02)
    out = np.zeros(int(SR * 2.1))
    for i, off in enumerate([0, .8, 1.4]):
        place(out, a * (1 - .1 * i), off)
    return fade(fast_reverb(out, .35, 1.4)[: int(SR * 2.3)] * .55)

def horn_victory(k=0):
    notes = [(262, .5), (330, .5), (392, 1.4)]
    out = np.zeros(int(SR * 3.0)); at = 0
    for f, d in notes:
        place(out, _horn(f, d, .8, .004), at); at += d * .9
    return fade(fast_reverb(out, .35, 1.6)[: int(SR * 3.3)] * .6)

def _bell(f, dur, tau):
    return fm_bell(f, dur, 2.76, 3.0, tau) * .6 + fm_bell(f * 2.0, dur, 1.5, 1.0, tau * .5) * .2

def bell_alarm(k=0):
    L = np.zeros(int(SR * 4))
    for i in range(6):
        place(L, _bell(660 - 20 * (i % 2), 1.4, .45) * .7, i * .5)
    return fade(fast_reverb(L, .25, 1.2)[: int(SR * 4.2)], .002, .3)

def bell_church_big(k=0):
    L = np.zeros(int(SR * 7))
    for i in range(4):
        place(L, _bell(196, 5, 1.6) * .8 + _bell(392.5, 5, 1.0) * .3, i * 1.6)
    return fade(fast_reverb(L, .3, 1.8)[: int(SR * 7.3)], .002, .5)

def bell_small(k=0):
    return fade(fast_reverb(_bell(1046 - 40 * k, 1.6, .4), .2, .8)[: int(SR * 1.8)], .001, .2)

def bell_toll(k=0):
    """Колокол по умирающему князю (Берестово): долгий, медленный."""
    L = np.zeros(int(SR * 12))
    for i in range(3):
        place(L, _bell(147, 7, 2.2) * .9, i * 3.5)
    return fade(fast_reverb(L, .4, 2.2)[: int(SR * 12.5)], .002, 1.0)

def gong_year(k=0):
    return fade(fast_reverb(fm_bell(98, 4, 1.6, 3.5, 1.4) * .8 + fm_bell(196, 4, 2.3, 2.0, .9) * .3, .3, 1.5)[: int(SR * 4.2)], .002, .5)

# ───────────────────────────── ПРОПСЫ, ЖИТЕЛИ ─────────────────────────────
def campfire_loop(k=0):
    return fire_loop(k) * .6

def torch_loop(k=0):
    d = 2.0
    n = int(SR * d)
    s = bp(noise(n), 200, 2500) * (.3 + .7 * np.abs(lp(noise(n), 12, 1)) * 5)
    return loopable(s * .25, .2)

def banner_flap_loop(k=0):
    d = 2.0
    n = int(SR * d)
    s = bp(noise(n), 300, 3000) * (.2 + .8 * np.abs(np.sin(2 * np.pi * 3.0 * t(d) + lp(noise(n), 5, 1) * 20)))
    return loopable(s * .25, .2)

def well_bucket(k=0):
    L = np.zeros(int(SR * 1.5))
    place(L, nz(.5, 300, 1800, .2) * .4, 0)  # верёвка
    place(L, mix(nz(.25, 600, 4000, .08) * .6, thump(300, 120, .15, .05) * .4), .6)  # плеск
    place(L, nz(.4, 300, 1800, .15) * .3, .95)
    return fade(L)

def fountain_loop(k=0):
    d = 3.0
    n = int(SR * d)
    s = hp(noise(n), 1500) * .18 + bp(noise(n), 3000, 9000) * .12
    drops = np.zeros(n)
    for _ in range(40):
        place(drops, sine(R.uniform(1200, 3200), .03) * exp_decay(int(SR * .03), .008) * R.uniform(.1, .3), R.uniform(0, d - .05))
    return loopable(s + drops, .3)

def anvil_hit(k=0):
    return fade(mix(fm_bell(1800 + 120 * k, .8, 3.1, 2.0, .25) * .6, nz(.03, 2000, 9000, .006) * .7, thump(300, 150, .05, .015) * .4))

def hammer_wood(k=0):
    return fade(mix(thump(320 + 30 * k, 150, .1, .03) * .9, nz(.05, 800, 4000, .012) * .5))

def hoe_dig(k=0):
    return fade(mix(nz(.18, 300, 2500, .06) * .55, thump(150, 80, .1, .03) * .5))

def coin_jingle(k=0):
    L = np.zeros(int(SR * .7))
    for i in range(6):
        place(L, fm_bell(R.uniform(2800, 4200), .25, 3.3, 2.2, .1) * R.uniform(.25, .5), i * .06 + R.uniform(0, .03))
    return fade(L)

def priest_bless(k=0):
    s = fm_bell(784, 1.2, 2.0, 1.2, .5) * .35 + fm_bell(1175, 1.2, 2.0, 1.0, .45) * .25 + fm_bell(1568, 1.2, 2.0, .8, .4) * .15
    return fade(fast_reverb(s, .35, 1.0)[: int(SR * 1.5)], .003, .2)

def door_open(k=0):
    n = int(SR * .6)
    creak = bp(saw(np.linspace(220, 340, n), .6) * .5, 200, 1400) * np.sin(np.linspace(0, np.pi, n)) * .35
    return fade(mix(creak, np.pad(thump(160, 70, .1, .03) * .5, (int(SR * .5), 0))[:n]))

def crowd_murmur_loop(k=0):
    d = 4.0
    n = int(SR * d)
    s = np.zeros(n)
    for f in (420, 520, 640, 780, 950):
        s += bp(noise(n), f * .8, f * 1.2, 2) * (.4 + .6 * np.abs(lp(noise(n), 3, 1)) * 6)
    return loopable(lp(s, 3000) * .15, .4)

def crowd_cheer(k=0):
    n = int(SR * 2.2)
    s = np.zeros(n)
    for f in (500, 700, 900, 1200):
        s += bp(noise(n), f * .85, f * 1.15, 2) * (.5 + .5 * np.abs(lp(noise(n), 8, 1)) * 4)
    return fade(lp(s, 3500) * env_adsr(n, .25, .3, .8, .8) * .2, .01, .3)

def crowd_flee(k=0):
    n = int(SR * 2.5)
    s = bp(noise(n), 600, 3200, 2) * (.4 + .6 * np.abs(np.sin(2 * np.pi * 6 * t(2.5)))) * env_adsr(n, .2, .2, .8, .8)
    return fade(s * .22, .01, .3)

def cup_clink(k=0):
    return fade(mix(fm_bell(2400 + 150 * k, .5, 2.7, 3.0, .12) * .5, nz(.02, 3000, 9000, .005) * .4))

def spoon_clink(k=0):
    return fade(mix(fm_bell(3100, .5, 3.4, 2.5, .1) * .5, nz(.015, 3000, 9000, .004) * .35))

def oar_splash(k=0):
    L = np.zeros(int(SR * 1.2))
    place(L, mix(nz(.3, 400, 3500, .1) * .5, thump(200, 100, .08, .03) * .3), 0)
    place(L, nz(.4, 300, 2500, .14) * .4, .5)
    return fade(L)

def water_splash(k=0):
    return fade(mix(nz(.6, 300, 6000, .18) * .6, thump(180, 70, .2, .06) * .5))

def baptism_water(k=0):
    L = np.zeros(int(SR * 2.5))
    place(L, water_splash(), 0)
    place(L, water_splash() * .7, .8)
    place(L, nz(2.0, 1000, 8000, .8) * .15, .2)
    return fade(L, .003, .3)

def idol_fall(k=0):
    return fade(mix(thump(70, 28, .8, .25) * 1.1, nz(.5, 100, 1500, .15) * .6, np.pad(water_splash() * .9, (int(SR * .5), 0))), .002, .1)

def thunder(k=0):
    n = int(SR * 4.5)
    rumble = lp(noise(n), 160 + 40 * k, 2) * exp_decay(n, 1.3)
    crack = np.pad(nz(.3, 800, 9000, .05) * .9, (0, n - int(SR * .3)))
    rolls = np.zeros(n)
    for i in range(5):
        place(rolls, lp(noise(int(SR * 1.2)), 200) * exp_decay(int(SR * 1.2), .5) * R.uniform(.3, .7), .4 + i * .5)
    return fade(soft_clip(normalize(mix(rumble * 1.2, crack * .5, rolls)), 3.0) * .85, .002, .5)

def wheat_rustle(k=0):
    n = int(SR * 1.2)
    return fade(bp(noise(n), 2500, 9000, 1) * (.3 + .7 * np.abs(lp(noise(n), 14, 1)) * 6) * np.hanning(n) * .3)

def swords_clash_duel(k=0):
    L = np.zeros(int(SR * 3.0))
    for i, off in enumerate([0, .5, .9, 1.4, 1.7, 2.2]):
        place(L, sword_hit_shield(i % 3) * R.uniform(.7, 1), off)
    return fade(L)

def kissel_bubble(k=0):
    d = 3.0
    n = int(SR * d)
    s = lp(noise(n), 400) * .12
    for _ in range(30):
        f = R.uniform(150, 450)
        place(s, sweep(f, f * 2, .06) * exp_decay(int(SR * .06), .02) * R.uniform(.2, .5), R.uniform(0, d - .1))
    return loopable(s, .3)

def bridge_rumble(k=0):
    L = np.zeros(int(SR * 2.4))
    for i in range(10):
        place(L, mix(thump(R.uniform(120, 200), 60, .1, .03) * .5, nz(.08, 500, 3000, .02) * .3), i * .2 + R.uniform(0, .04))
    return fade(L)

def wind_gust(k=0):
    n = int(SR * 3.0)
    return fade(bp(noise(n), 200, 1800, 2) * np.sin(np.linspace(0, np.pi, n)) ** 2 * .35, .01, .2)

# ───────────────────────────── ФОНОВЫЕ ПЕТЛИ ─────────────────────────────
def _birds(d, n_chirps, lo=2200, hi=5200):
    n = int(SR * d)
    s = np.zeros(n)
    for _ in range(n_chirps):
        f0 = R.uniform(lo, hi); f1 = f0 * R.uniform(.8, 1.3)
        c = sweep(f0, f1, .09) * np.sin(np.linspace(0, np.pi, int(SR * .09)))
        for j in range(R.integers(1, 4)):
            place(s, c * R.uniform(.1, .25), R.uniform(0, d - 1) + j * .12)
    return s

def amb_day(k=0):
    d = 16.0
    n = int(SR * d)
    wind = lp(noise(n), 400) * (.5 + .5 * lp(noise(n), 0.3, 1) * 8) * .06
    return loopable(mix(wind, _birds(d, 14) * .55), 1.0)

def amb_night(k=0):
    d = 12.0
    n = int(SR * d)
    s = np.zeros(n)
    for f in (4200, 4400, 4700):
        pulse = (np.sin(2 * np.pi * 14 * t(d) + R.uniform(0, 6)) > .6) * 1.0
        s += sine(f, d) * lp(pulse, 60, 1) * .02
    wind = lp(noise(n), 300) * .04
    return loopable(s + wind, 1.0)

def amb_steppe_wind(k=0):
    d = 16.0
    n = int(SR * d)
    swell = .4 + .6 * np.abs(lp(noise(n), .25, 1)) * 14
    s = bp(noise(n), 150, 1200, 2) * swell * .35
    s += bp(noise(n), 1200, 3800, 1) * swell * .08
    return loopable(s, 1.0)

def amb_forest(k=0):
    d = 16.0
    n = int(SR * d)
    leaves = bp(noise(n), 2500, 8000, 1) * (.3 + .7 * np.abs(lp(noise(n), .5, 1)) * 10) * .05
    wood = lp(noise(n), 250) * .04
    return loopable(mix(leaves, wood, _birds(d, 8, 1800, 4200) * .4), 1.0)

def amb_river(k=0):
    d = 12.0
    n = int(SR * d)
    s = bp(noise(n), 400, 5000, 2) * (.6 + .4 * np.abs(lp(noise(n), 1.5, 1)) * 8) * .1
    return loopable(s, .8)

def amb_market(k=0):
    d = 12.0
    return loopable(mix(crowd_murmur_loop()[: int(SR * d)] * .9 if len(crowd_murmur_loop()) >= SR * d else np.tile(crowd_murmur_loop(), 4)[: int(SR * d)] * .9, _birds(d, 5) * .25), .6)
