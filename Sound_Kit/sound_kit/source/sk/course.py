"""Звуки системы «Курс Красного Солнышка»: Воля, фокусы, шкалы, события, вера."""
import numpy as np
from .dsp import *
from . import sfx
from .music import gusli, bell_tone, horn_note, choir, frame_drum, taiko, drone, mtof


def _stack(parts, tail=0.0):
    L = max(int(at * SR) + len(s) for s, at, g in parts) + int(tail * SR)
    out = np.zeros(L)
    for s, at, g in parts:
        place(out, s * g, at)
    return out


def will_gain(k=0):
    # «солнышко»: три восходящих колокольчика
    return fade(fast_reverb(_stack([(bell_tone(m, 1.4, .5), i * .09, .5) for i, m in enumerate([84, 88, 91])]), .25, .8)[: int(SR * 1.8)], .002, .2)

def will_spend(k=0):
    return fade(_stack([(bell_tone(m, .9, .3), i * .08, .45) for i, m in enumerate([86, 81])]), .002, .15)

def focus_start(k=0):
    return fade(_stack([(sfx.anvil_hit(0), 0, .7), (gusli(50, 1.6, .6), .05, .6), (gusli(57, 1.6, .6), .22, .5)]), .002, .2)

def focus_complete(k=0):
    return fade(fast_reverb(_stack([(horn_note(55, .9, .8), 0, .5), (horn_note(62, 1.2, .8), .35, .5), (bell_tone(86, 2.0, .8), .5, .35), (gusli(67, 2, .6), .5, .5)]), .3, 1.0)[: int(SR * 2.8)], .003, .3)

def focus_complete_big(k=0):
    p = [(horn_note(m, d, .8), at, .5) for m, d, at in [(48, 1.2, 0), (55, 1.2, .5), (62, 2.5, 1.0)]]
    p += [(sfx.bell_church_big()[: int(SR * 4)], .6, .35), (taiko(1.0), 0, .9), (taiko(.9), 1.0, .9)]
    p += [(gusli(m, 2.5, .6), 1.2 + i * .1, .4) for i, m in enumerate([67, 71, 74, 79])]
    return fade(fast_reverb(_stack(p), .3, 1.5)[: int(SR * 6)], .003, .5)

def focus_locked(k=0):
    return sfx.ui_denied()

def focus_exclusive_lock(k=0):
    return fade(_stack([(sfx.ui_seal_stamp(), 0, .9), (taiko(.8)[: int(SR * .6)], .02, .6)]), .002, .15)

def event_open(k=0):
    return fade(fast_reverb(_stack([(sfx.ui_scroll_unroll(), 0, .8), (gusli(45, 2.0, .4), .15, .45), (gusli(52, 2.0, .4), .3, .35), (sfx.ui_seal_stamp(), .55, .35)]), .25, .8)[: int(SR * 2.2)], .003, .2)

def event_choice(k=0):
    return sfx.ui_seal_stamp()

def event_close(k=0):
    return fade(sfx.ui_scroll_unroll()[::-1] * .8)

def axis_up_druzhina(k=0):
    return fade(_stack([(sfx.sword_hit_shield(1), 0, .6), (bell_tone(84, 1.0, .3), .08, .3)]))

def axis_down_druzhina(k=0):
    return fade(_stack([(sfx.sword_hit_shield(0), 0, .5), (sweep(300, 150, .4) * exp_decay(int(SR * .4), .15), .05, .3)]))

def axis_up_zemlya(k=0):
    return fade(_stack([(sfx.wheat_rustle(), 0, .8), (sfx.hammer_wood(1), .25, .5), (bell_tone(79, .9, .3), .3, .25)]))

def axis_down_zemlya(k=0):
    return fade(_stack([(sfx.wheat_rustle() * .6, 0, .6), (sweep(250, 120, .5) * exp_decay(int(SR * .5), .2), .2, .35)]))

def axis_up_cerkov(k=0):
    return fade(fast_reverb(_stack([(sfx.bell_small(0), 0, .5), (bell_tone(88, 1.5, .6), .12, .3)]), .3, .9)[: int(SR * 2)], .002, .25)

def axis_down_cerkov(k=0):
    return fade(fast_reverb(_stack([(sfx.bell_small(1), 0, .5), (sweep(400, 200, .6) * exp_decay(int(SR * .6), .25), .1, .25)]), .3, .9)[: int(SR * 2)], .002, .25)

def threshold_high(k=0):
    return fade(fast_reverb(_stack([(bell_tone(m, 1.8, .7), i * .12, .4) for i, m in enumerate([76, 83, 88])]), .3, 1.0)[: int(SR * 2.5)], .002, .3)

def threshold_crisis(k=0):
    p = [(taiko(1.0), 0, .9), (taiko(.8), .55, .7), (horn_note(38, 2.0, .3), 0, .5), (horn_note(39, 2.0, .3), .1, .35),
         (gusli(44, 2, .8), .3, .5), (gusli(45, 2, .8), .32, .4)]
    return fade(fast_reverb(_stack(p), .3, 1.2)[: int(SR * 3)], .002, .3)

def faith_pagan(k=0):
    return fade(_stack([(sfx.thunder(0)[: int(SR * 3)], 0, .8), (frame_drum(1.0), .5, .8), (frame_drum(.8), .9, .7), (choir([45, 52], 2.5, 'o'), .4, .45)]), .003, .3)

def faith_orthodox(k=0):
    return fade(fast_reverb(_stack([(sfx.bell_church_big()[: int(SR * 4)], 0, .55), (choir([50, 57, 62], 4.0, 'a'), .3, .6)]), .3, 1.6)[: int(SR * 5.2)], .003, .5)

def faith_latin(k=0):
    s = choir([48, 55, 60, 64], 3.5, 'o') * .7
    return fade(fast_reverb(_stack([(s, 0, .6), (bell_tone(84, 3.0, 1.2), .4, .3)]), .35, 1.6)[: int(SR * 4.5)], .003, .4)

def faith_islam(k=0):
    # альт-ветка: нейтральная «восточная» плетёнка на струне (фригийский лад)
    ms = [50, 51, 54, 55, 54, 51, 50]
    return fade(fast_reverb(_stack([(gusli(m + 12, 1.6, .7), i * .2, .55) for i, m in enumerate(ms)] + [(drone(38, 2.0, 300), 0, .4)]), .25, 1.0)[: int(SR * 3.2)], .003, .3)

def faith_judaism(k=0):
    ms = [57, 60, 62, 64, 62, 60, 57]
    return fade(fast_reverb(_stack([(gusli(m + 12, 1.6, .6), i * .22, .5) for i, m in enumerate(ms)]), .25, 1.0)[: int(SR * 3.2)], .003, .3)

def feast_cheer(k=0):
    return fade(_stack([(sfx.cup_clink(0), 0, .6), (sfx.cup_clink(1), .12, .5), (sfx.crowd_cheer(), .1, .8), (gusli(55, 2.0, .7), .3, .35), (gusli(62, 2.0, .7), .5, .3)]), .003, .4)

def tithe_coin(k=0):
    return fade(_stack([(sfx.coin_jingle(), 0, .7), (sfx.bell_small(2), .2, .35)]))

def caravan_arrive(k=0):
    return fade(_stack([(sfx.cart_unload(), 0, .7), (sfx.coin_jingle(), .35, .5), (sfx.horse_neigh()[: int(SR * .5)], .1, .3)]))

def duel_start(k=0):
    return fade(fast_reverb(_stack([(taiko(1.0), 0, .9), (horn_note(43, 1.6, .7), .1, .45), (taiko(.8), .9, .8)]), .3, 1.2)[: int(SR * 2.8)], .003, .3)

def duel_win(k=0):
    return fade(_stack([(sfx.sword_hit_flesh(0), 0, .9), (horn_note(55, .8, .8), .3, .45), (horn_note(62, 1.4, .8), .75, .45), (sfx.crowd_cheer(), .9, .6)]), .003, .4)

def duel_lose(k=0):
    return fade(_stack([(sfx.sword_hit_flesh(1), 0, .9), (sfx.death_male(0), .2, .6), (choir([45, 48], 2.5, 'o'), .5, .4)]), .003, .4)

def kissel_success(k=0):
    return fade(_stack([(sfx.kissel_bubble()[: int(SR * 1.5)], 0, .6), (horn_note(55, 1.0, .7), .9, .35), (horn_note(60, 1.6, .7), 1.4, .35)]), .003, .4)

def kissel_fail(k=0):
    return fade(_stack([(sfx.kissel_bubble()[: int(SR * 1.2)], 0, .5), (sfx.crowd_flee(), .6, .6)]), .003, .4)

def varangian_arrive(k=0):
    return fade(_stack([(sfx.horn_rus()[: int(SR * 1.8)], 0, .5), (sfx.footstep_stone(0), .5, .4), (sfx.footstep_stone(1), .75, .4), (sfx.sword_hit_shield(2), 1.1, .5)]), .003, .3)

def epilogue_druzhina(k=0):
    return fade(fast_reverb(_stack([(horn_note(55, 2.0, .8), 0, .5), (horn_note(62, 2.5, .8), .8, .5), (taiko(1.0), 0, .9), (taiko(.8), .8, .8), (sfx.crowd_cheer(), 1.0, .5)]), .3, 1.5)[: int(SR * 4.5)], .003, .6)

def epilogue_zemlya(k=0):
    return fade(fast_reverb(_stack([(gusli(m + 12, 2.5, .6), i * .25, .5) for i, m in enumerate([55, 59, 62, 67, 71])] + [(sfx.wheat_rustle(), 0, .6)]), .3, 1.4)[: int(SR * 4.5)], .003, .6)

def epilogue_cerkov(k=0):
    return fade(fast_reverb(_stack([(sfx.bell_church_big()[: int(SR * 5)], 0, .5), (choir([50, 57, 62, 65], 5.0, 'a'), .3, .6)]), .3, 1.8)[: int(SR * 6.5)], .003, .8)

def epilogue_usobitsa(k=0):
    return fade(fast_reverb(_stack([(sfx.bell_toll()[: int(SR * 7)], 0, .6), (drone(31, 6, 250), 0, .6), (choir([43, 46], 5.0, 'o'), 1.0, .4), (sfx.explosion(0)[: int(SR * 1.5)], 0, .0)]), .35, 2.0)[: int(SR * 8.5)], .003, 1.0)

def vladimir_death_bell(k=0):
    return sfx.bell_toll()
