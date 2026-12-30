"""Makes every sound of the game from nothing but arithmetic, with the Python standard library only.

    python tools/audio/synth.py             all sounds, into assets/audio
    python tools/audio/synth.py Parry Vent  only these

Everything is original: filtered noise for air and debris, damped partials for metal and wood, swept sines for weight.
The random numbers are seeded by the sound's name, so running it again gives the same files.
Mono, 44100 Hz, 16 bit. tools/audio/analyse.py checks the result.
"""
import math
import multiprocessing
import os
import random
import struct
import sys
import time
import wave

RATE = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "audio")
TAU = math.pi * 2


# building blocks ------------------------------------------------------------------------------------------------

def samples(seconds):
    return int(seconds * RATE)


def silence(seconds):
    return [0.0] * samples(seconds)


def noise(seconds, rng):
    r = rng.random
    return [r() * 2 - 1 for _ in range(samples(seconds))]


def curve(points, n):
    """Straight lines through (position 0..1, value), as n values."""
    out = []
    i = 0
    for k in range(n):
        x = k / max(n - 1, 1)
        while i < len(points) - 2 and x > points[i + 1][0]:
            i += 1
        (x0, y0), (x1, y1) = points[i], points[i + 1]
        t = 0 if x1 == x0 else min(max((x - x0) / (x1 - x0), 0), 1)
        out.append(y0 + (y1 - y0) * t)
    return out


def glide(points, n):
    """Like curve, but even steps in pitch instead of in value: for frequencies."""
    return [math.exp(v) for v in curve([(x, math.log(y)) for x, y in points], n)]


def svf(x, cutoff, q, kind):
    """State variable filter. cutoff: a number or a list as long as x. kind: low, band or high."""
    out = [0.0] * len(x)
    k = 1.0 / q
    s1 = s2 = 0.0
    varies = isinstance(cutoff, list)
    a1 = a2 = a3 = 0.0
    for i, v in enumerate(x):
        if i % 32 == 0:
            fc = cutoff[i] if varies else cutoff
            if varies or i == 0:
                g = math.tan(math.pi * min(max(fc, 10), RATE * 0.45) / RATE)
                a1 = 1 / (1 + g * (g + k))
                a2 = g * a1
                a3 = g * a2
        v3 = v - s2
        v1 = a1 * s1 + a2 * v3
        v2 = s2 + a2 * s1 + a3 * v3
        s1 = 2 * v1 - s1
        s2 = 2 * v2 - s2
        out[i] = v2 if kind == "low" else (v1 * k if kind == "band" else v - k * v1 - v2)
    return out


def swell(n, peak, sharp=2.0):
    """A bell that rises to 1 at `peak` (0..1) and falls again: something passing by."""
    out = []
    for i in range(n):
        x = i / n
        y = x / peak if x < peak else (1 - x) / (1 - peak)
        out.append((math.sin(y * math.pi / 2)) ** sharp)
    return out


def decay(n, attack, half):
    """A quick rise, then half as loud every `half` seconds."""
    a = max(1, samples(attack))
    k = math.log(2) / (half * RATE)
    return [(i / a if i < a else math.exp(-k * (i - a))) for i in range(n)]


def times(x, y):
    return [a * b for a, b in zip(x, y)]


def gain(x, g):
    return [a * g for a in x]


def mix(*layers):
    """Adds (list, level, start in seconds) or plain lists."""
    parts = [(l, 1.0, 0.0) if isinstance(l, list) else (l + (0.0,) if len(l) == 2 else l) for l in layers]
    out = [0.0] * max(len(l) + samples(at) for l, _, at in parts)
    for l, g, at in parts:
        o = samples(at)
        for i, v in enumerate(l):
            out[o + i] += v * g
    return out


def tone(freq, n, harmonics=((1, 1.0),)):
    """Sines on top of each other following a list of frequencies."""
    out = [0.0] * n
    for ratio, amp in harmonics:
        phase = 0.0
        step = TAU * ratio / RATE
        for i in range(n):
            phase += freq[i] * step
            out[i] += math.sin(phase) * amp
    return out


def struck(seconds, partials):
    """Something hit once: (frequency, level, seconds until it is 60 dB quieter) each."""
    n = samples(seconds)
    out = [0.0] * n
    for f, amp, t60 in partials:
        w = TAU * f / RATE
        r = 10 ** (-3.0 / (t60 * RATE))
        c = 2 * r * math.cos(w)
        rr = r * r
        y1, y2 = 0.0, -math.sin(w) * amp / r
        for i in range(n):
            y = c * y1 - rr * y2
            y2 = y1
            y1 = y
            out[i] += y
    return out


def metal(base, level_tilt, t60, rng, count=9):
    """Partials of a bar of steel: not in tune with each other, slightly doubled so that they beat."""
    ratios = [1.0, 2.76, 4.1, 5.4, 6.8, 8.93, 10.9, 13.34, 16.2, 18.6, 21.5]
    out = []
    for i, r in enumerate(ratios[:count]):
        f = base * r
        if f > 15000:
            break
        amp = (i + 1) ** level_tilt
        life = t60 / (1 + i * 0.35)
        out.append((f, amp, life))
        out.append((f * (1 + rng.uniform(0.002, 0.007)), amp * 0.6, life * 0.8))
    return out


def saw(freq, n, detune=0.0, phase=0.0):
    """A sawtooth with its corner rounded (polyBLEP), so that it does not hiss at high notes."""
    out = [0.0] * n
    step = freq * (1 + detune) / RATE
    p = phase
    for i in range(n):
        v = 2 * p - 1
        if p < step:
            t = p / step
            v -= t + t - t * t - 1
        elif p > 1 - step:
            t = (p - 1) / step
            v -= t * t + t + t + 1
        out[i] = v
        p += step
        if p >= 1:
            p -= 1
    return out


def drive(x, amount):
    k = math.tanh(amount)
    return [math.tanh(v * amount) / k for v in x]


def room(x, seconds, level, damp=0.4, wrap=False):
    """A small reverb: four combs and two allpasses. wrap: the tail comes back in at the start, for loops."""
    n = len(x) if wrap else len(x) + samples(seconds)
    src = list(x) + ([] if wrap else [0.0] * samples(seconds))
    rounds = 2 if wrap else 1
    wet = [0.0] * n
    for delay in (1557, 1617, 1491, 1422):
        g = 10 ** (-3.0 * delay / (seconds * RATE))
        line = [0.0] * delay
        at = 0
        held = 0.0
        for turn in range(rounds):
            last = turn == rounds - 1
            for i in range(n):
                y = line[at]
                held = y * (1 - damp) + held * damp
                line[at] = src[i] + held * g
                at += 1
                if at == delay:
                    at = 0
                if last:
                    wet[i] += y * 0.25
    for delay in (225, 556):
        line = [0.0] * delay
        at = 0
        for turn in range(rounds):
            last = turn == rounds - 1
            out = [0.0] * n
            for i in range(n):
                y = line[at]
                v = wet[i] + y * 0.5
                line[at] = v
                out[i] = y - v * 0.5
                at += 1
                if at == delay:
                    at = 0
            if last:
                wet = out
    return [a + b * level for a, b in zip(src, wet)]


def finish(x, peak=0.89, loop=False):
    """No rumble, no offset, no click at either end, and as loud as the peak allows."""
    if loop:
        mean = sum(x) / len(x)
        x = [v - mean for v in x]
    else:
        x = svf(x, 28, 0.7, "high")
        top = max(abs(v) for v in x)
        end = len(x)
        while end > 1 and abs(x[end - 1]) < top * 0.0015:
            end -= 1
        x = x[:end]
        a, b = samples(0.0015), min(samples(0.012), len(x) // 3)
        for i in range(a):
            x[i] *= i / a
        for i in range(b):
            x[-1 - i] *= i / b
    top = max(abs(v) for v in x)
    return [v * peak / top for v in x]


# pieces that several sounds share -----------------------------------------------------------------------------------

def whoosh(seconds, rng, low, high, q, peak=0.45, sharp=2.0, body=0.35):
    """Air around something that passes: noise through a band that slides up and down."""
    n = samples(seconds)
    band = svf(noise(seconds, rng), glide([(0, low), (peak, high), (1, low * 0.8)], n), q, "band")
    under = svf(noise(seconds, rng), glide([(0, low * 0.45), (peak, high * 0.4), (1, low * 0.35)], n), 1.1, "band")
    return times(mix((band, 1.0), (under, body)), swell(n, peak, sharp))


def thump(seconds, start, end, half, click=0.0, rng=None):
    """Weight: a sine that drops in pitch."""
    n = samples(seconds)
    body = times(tone(glide([(0, start), (0.25, end * 1.15), (1, end)], n), n, ((1, 1.0), (2, 0.18))), decay(n, 0.002, half))
    if click and rng:
        hit = times(svf(noise(0.02, rng), 1800, 0.8, "low"), decay(samples(0.02), 0.0005, 0.003))
        return mix((body, 1.0), (hit, click))
    return body


def debris(seconds, rng, count, low, high, size=0.012):
    """Many little cracks: splinters, gravel, bone."""
    out = silence(seconds)
    for _ in range(count):
        at = int((rng.random() ** 2.2) * (len(out) - samples(size) - 1))
        n = samples(size * rng.uniform(0.4, 1.3))
        level = rng.uniform(0.25, 1.0) * (1 - at / len(out)) ** 1.5
        f = math.exp(rng.uniform(math.log(low), math.log(high)))
        w = TAU * f / RATE
        k = 6.0 / n
        for i in range(min(n, len(out) - at)):
            out[at + i] += (math.sin(w * i) * 0.6 + (rng.random() * 2 - 1) * 0.4) * math.exp(-k * i) * level
    return out


def chime(notes, gap, t60, rng, bright=0.4):
    """Small bells one after another."""
    layers = []
    for i, f in enumerate(notes):
        layers.append((struck(t60 * 1.1, [(f, 1, t60), (f * 2.0, bright, t60 * 0.6), (f * 3.01, bright * 0.5, t60 * 0.35), (f * 5.4, bright * 0.25, t60 * 0.15)]), 1.0, i * gap))
    return mix(*layers)


# the sounds ----------------------------------------------------------------------------------------------------------

SOUNDS = {}


def sound(f):
    SOUNDS[f.__name__] = f
    return f


# Greatsword: slow, wide and low; steel that rings
@sound
def Greatsword_Light(r):
    return mix((whoosh(0.42, r, 170, 720, 1.6, 0.42), 1.0), (times(tone(glide([(0, 70), (0.4, 105), (1, 60)], samples(0.42)), samples(0.42)), swell(samples(0.42), 0.4, 2)), 0.22))


@sound
def Greatsword_Heavy(r):
    n = samples(0.62)
    return mix((whoosh(0.62, r, 120, 620, 1.5, 0.5, 2.2, 0.6), 1.0), (times(tone(glide([(0, 55), (0.5, 92), (1, 45)], n), n), swell(n, 0.48, 2)), 0.35), (whoosh(0.4, r, 900, 2100, 2.5, 0.6, 3), 0.18, 0.12))


@sound
def Greatsword_Special(r):
    # the sword is heaved up and comes down; the ground answers with Shockwave
    n = samples(0.78)
    strain = times(tone(glide([(0, 58), (0.7, 98), (1, 50)], n), n, ((1, 1), (2, 0.3), (3, 0.12))), swell(n, 0.7, 1.6))
    return mix((whoosh(0.5, r, 150, 520, 1.4, 0.35, 1.4, 0.5), 0.5), (strain, 0.45), (whoosh(0.34, r, 200, 1100, 1.3, 0.55, 2.2, 0.6), 1.0, 0.44))


@sound
def Greatsword_Hit(r):
    return room(mix((struck(0.5, metal(212, -0.75, 0.45, r)), 0.16), (thump(0.3, 170, 62, 0.05, 0.7, r), 1.0), (times(svf(noise(0.12, r), 2600, 0.7, "low"), decay(samples(0.12), 0.001, 0.018)), 0.5)), 0.25, 0.12)


@sound
def Greatsword_HitHeavy(r):
    return room(drive(mix((struck(0.9, metal(148, -0.6, 0.85, r)), 0.17), (thump(0.55, 160, 44, 0.09, 0.9, r), 1.0), (times(svf(noise(0.2, r), 3200, 0.7, "low"), decay(samples(0.2), 0.001, 0.03)), 0.6), (debris(0.35, r, 22, 400, 2400), 0.2, 0.01)), 1.3), 0.4, 0.16)


# Dual Daggers: thin, bright and gone at once
@sound
def DualDaggers_Light(r):
    return mix((whoosh(0.15, r, 2600, 7200, 2.8, 0.38, 1.8, 0.1), 1.0), (whoosh(0.1, r, 6000, 11000, 2.0, 0.4, 2, 0), 0.35, 0.02))


@sound
def DualDaggers_Heavy(r):
    a, b = whoosh(0.16, r, 2200, 6400, 2.6, 0.4, 1.8, 0.15), whoosh(0.18, r, 2800, 8000, 2.8, 0.35, 1.8, 0.1)
    return mix((a, 0.8), (b, 1.0, 0.085))


@sound
def DualDaggers_Special(r):
    # gone: a snap of air, a zip downwards, a shimmer where you stood
    n = samples(0.07)
    inn = times(svf(noise(0.07, r), glide([(0, 1500), (1, 7000)], n), 2.0, "band"), [(i / n) ** 1.5 for i in range(n)])
    zipp = times(tone(glide([(0, 2600), (1, 240)], samples(0.18)), samples(0.18), ((1, 1), (2, 0.4))), decay(samples(0.18), 0.002, 0.035))
    return room(mix((inn, 0.9), (zipp, 0.5, 0.05), (chime([2637, 3520, 4699], 0.03, 0.35, r, 0.2), 0.16, 0.08), (whoosh(0.22, r, 2400, 7000, 2.4, 0.25), 0.8, 0.05)), 0.35, 0.2)


@sound
def DualDaggers_Hit(r):
    return mix((struck(0.16, metal(1750, -0.4, 0.1, r, 6)), 0.2), (times(svf(noise(0.06, r), 5200, 1.2, "band"), decay(samples(0.06), 0.0008, 0.009)), 1.0), (thump(0.1, 260, 120, 0.018), 0.45))


@sound
def DualDaggers_HitHeavy(r):
    one = mix((struck(0.24, metal(1320, -0.4, 0.17, r, 7)), 0.2), (times(svf(noise(0.08, r), 4300, 1.0, "band"), decay(samples(0.08), 0.0008, 0.013)), 1.0), (thump(0.16, 240, 95, 0.03), 0.7))
    return mix((one, 0.7), (one, 1.0, 0.05))


# Spear: a long breath and a dull stop
@sound
def Spear_Light(r):
    n = samples(0.28)
    reed = times(tone(glide([(0, 480), (0.35, 760), (1, 420)], n), n), swell(n, 0.35, 3))
    return mix((whoosh(0.28, r, 800, 2500, 2.2, 0.35, 1.8, 0.2), 1.0), (reed, 0.05))


@sound
def Spear_Heavy(r):
    n = samples(0.4)
    flutter = [1 - 0.35 * (0.5 + 0.5 * math.sin(TAU * 34 * i / RATE)) * min(1, i / n * 2) for i in range(n)]
    return mix((times(whoosh(0.4, r, 600, 3000, 1.9, 0.3, 1.8, 0.4), flutter), 1.0), (whoosh(0.18, r, 2500, 5200, 2.4, 0.4), 0.3, 0.06))


@sound
def Spear_Special(r):
    # five turns, each one passing the ear
    seconds = 1.15
    n = samples(seconds)
    turns = 5.0
    cut = [650 * (2.6 ** (0.5 + 0.5 * math.sin(TAU * turns * i / n - math.pi / 2))) for i in range(n)]
    loud = [(0.25 + 0.75 * (0.5 + 0.5 * math.sin(TAU * turns * i / n - math.pi / 2)) ** 1.6) * math.sin(math.pi * min(1, i / n * 1.02)) ** 0.6 for i in range(n)]
    air = times(svf(noise(seconds, r), cut, 1.8, "band"), loud)
    low = times(svf(noise(seconds, r), [c * 0.3 for c in cut], 1.4, "band"), loud)
    return mix((air, 1.0), (low, 0.7))


@sound
def Spear_Hit(r):
    wood = struck(0.2, [(310, 1, 0.09), (742, 0.6, 0.06), (1180, 0.35, 0.045), (1910, 0.2, 0.03)])
    return mix((wood, 0.4), (thump(0.2, 210, 84, 0.03, 0.6, r), 1.0), (times(svf(noise(0.05, r), 1700, 0.9, "band"), decay(samples(0.05), 0.001, 0.01)), 0.7))


@sound
def Spear_HitHeavy(r):
    wood = struck(0.3, [(230, 1, 0.16), (561, 0.6, 0.1), (905, 0.4, 0.07), (1490, 0.25, 0.05)])
    return room(mix((wood, 0.45), (thump(0.4, 190, 54, 0.06, 0.8, r), 1.0), (times(svf(noise(0.1, r), 1500, 0.8, "band"), decay(samples(0.1), 0.001, 0.02)), 0.9), (struck(0.3, metal(620, -0.9, 0.22, r, 5)), 0.07)), 0.25, 0.1)


# Battle Axe: blunt air, then something breaks
@sound
def BattleAxe_Light(r):
    return mix((whoosh(0.34, r, 260, 1150, 1.3, 0.5, 2.6, 0.5), 1.0), (whoosh(0.2, r, 1300, 2600, 2, 0.55, 3), 0.2, 0.08))


@sound
def BattleAxe_Heavy(r):
    n = samples(0.52)
    return mix((whoosh(0.52, r, 170, 980, 1.2, 0.62, 2.8, 0.7), 1.0), (times(tone(glide([(0, 60), (0.6, 110), (1, 52)], n), n), swell(n, 0.6, 2.5)), 0.3))


@sound
def BattleAxe_Special(r):
    # heat gathers, then the blade falls
    n = samples(0.8)
    glow = times(tone(glide([(0, 82), (1, 164)], n), n, ((1, 1), (1.5, 0.5), (2.01, 0.5), (3.02, 0.3), (4.03, 0.18))), [(i / n) ** 1.7 * (0.85 + 0.15 * math.sin(TAU * (6 + 14 * i / n) * i / RATE)) for i in range(n)])
    hiss = times(svf(noise(0.8, r), glide([(0, 500), (1, 3800)], n), 1.4, "band"), [(i / n) ** 2.2 for i in range(n)])
    return mix((glow, 0.4), (hiss, 0.7), (whoosh(0.36, r, 190, 1300, 1.2, 0.4, 2.0, 0.8), 1.5, 0.72))


def crunch(r, seconds, count, low, high):
    return mix((debris(seconds, r, count, low, high, 0.014), 0.8), (times(svf(noise(seconds, r), glide([(0, 3400), (1, 300)], samples(seconds)), 0.8, "low"), decay(samples(seconds), 0.001, seconds * 0.12)), 0.8))


@sound
def BattleAxe_Hit(r):
    return drive(mix((crunch(r, 0.2, 26, 350, 2600), 0.8), (thump(0.26, 150, 56, 0.045, 0.8, r), 1.0), (struck(0.16, metal(480, -0.9, 0.12, r, 5)), 0.08)), 1.6)


@sound
def BattleAxe_HitHeavy(r):
    return room(drive(mix((crunch(r, 0.42, 60, 240, 2400), 0.9), (thump(0.6, 150, 38, 0.1, 1.0, r), 1.1), (struck(0.3, metal(330, -0.8, 0.26, r, 6)), 0.09)), 1.9), 0.35, 0.14)


# defence
@sound
def Block(r):
    return room(mix((struck(0.32, metal(540, -0.7, 0.2, r, 8)), 0.17), (times(svf(noise(0.07, r), 1900, 0.9, "band"), decay(samples(0.07), 0.0008, 0.011)), 0.9), (thump(0.16, 230, 110, 0.028), 0.6)), 0.18, 0.1)


@sound
def Parry(r):
    # the brightest sound in a fight: it has to be heard through everything
    ring = struck(1.1, [(1568, 1, 0.9), (1575, 0.6, 0.8), (2349, 0.7, 0.75), (3136, 0.5, 0.6), (4698, 0.35, 0.4), (6300, 0.25, 0.25), (8200, 0.15, 0.15)])
    snap = times(svf(noise(0.04, r), 6500, 0.9, "band"), decay(samples(0.04), 0.0004, 0.006))
    return room(mix((ring, 0.3), (snap, 1.0), (thump(0.14, 420, 180, 0.02), 0.4)), 0.5, 0.18, 0.2)


@sound
def GuardBreak(r):
    glass = []
    for i in range(26):
        f = r.uniform(1500, 7200)
        glass.append((struck(0.25, [(f, 1, r.uniform(0.06, 0.22)), (f * 1.52, 0.5, 0.08)]), r.uniform(0.05, 0.16), 0.012 + r.random() ** 1.7 * 0.35))
    fall = times(tone(glide([(0, 620), (1, 130)], samples(0.4)), samples(0.4), ((1, 1), (1.5, 0.4))), decay(samples(0.4), 0.002, 0.08))
    return room(mix((thump(0.35, 200, 58, 0.06, 1.0, r), 1.0), (fall, 0.35), (times(svf(noise(0.12, r), 3800, 0.7, "band"), decay(samples(0.12), 0.0006, 0.02)), 0.9), *glass), 0.35, 0.16)


# moving
@sound
def Dash(r):
    return mix((whoosh(0.26, r, 420, 2300, 1.1, 0.22, 1.5, 0.6), 1.0), (thump(0.12, 180, 90, 0.02), 0.25))


@sound
def Grapple(r):
    # the hook flies out with a whirr of rope and bites 0.1 s later, when it is seen to land
    n = samples(0.13)
    whirr = [0.55 + 0.45 * math.sin(TAU * 62 * k / RATE) for k in range(n)]
    rope = times(times(svf(noise(0.13, r), glide([(0, 900), (1, 3200)], n), 1.4, "band"), whirr), swell(n, 0.6, 1.6))
    bite = struck(0.3, metal(880, -0.6, 0.12, r, 6))
    return room(mix((rope, 1.0), (bite, 0.3, 0.1), (thump(0.1, 260, 120, 0.018), 0.7, 0.1)), 0.15, 0.08)


@sound
def Jump(r):
    n = samples(0.14)
    return mix((whoosh(0.18, r, 350, 1300, 1.2, 0.3, 1.8, 0.3), 1.0), (times(tone(glide([(0, 150), (1, 260)], n), n), swell(n, 0.25, 2)), 0.2))


@sound
def AirJump(r):
    # a push of air downwards, with a note that rises: higher and rounder than a jump from the ground
    n = samples(0.2)
    lift = times(tone(glide([(0, 240), (1, 560)], n), n, ((1, 1), (2, 0.25))), swell(n, 0.2, 1.8))
    return room(mix((whoosh(0.28, r, 500, 2600, 1.0, 0.18, 1.6, 0.5), 1.0), (lift, 0.35), (thump(0.1, 210, 100, 0.018), 0.45)), 0.18, 0.08)


@sound
def Land(r):
    return mix((thump(0.14, 150, 72, 0.022), 1.0), (times(svf(noise(0.1, r), 1100, 0.7, "low"), decay(samples(0.1), 0.002, 0.018)), 0.7))


@sound
def HardLand(r):
    return drive(mix((thump(0.4, 135, 40, 0.06, 0.5, r), 1.1), (times(svf(noise(0.35, r), glide([(0, 1500), (1, 200)], samples(0.35)), 0.7, "low"), decay(samples(0.35), 0.002, 0.045)), 0.8), (debris(0.4, r, 24, 250, 1500), 0.3, 0.02)), 1.3)


@sound
def Launch(r):
    # thrown: the air tears and falls away behind
    n = samples(0.7)
    air = times(svf(noise(0.7, r), glide([(0, 2600), (0.15, 1500), (1, 260)], n), 1.3, "band"), decay(n, 0.012, 0.13))
    return mix((air, 1.0), (thump(0.3, 220, 60, 0.05), 0.6))


@sound
def RingOut(r):
    # a long fall, and a distant boom at the end of it
    n = samples(0.85)
    fall = times(tone(glide([(0, 880), (1, 110)], n), n, ((1, 1), (2.01, 0.3), (0.5, 0.4))), [math.sin(math.pi * min(1, (i / n) ** 0.7)) ** 0.8 for i in range(n)])
    air = times(svf(noise(0.85, r), glide([(0, 2400), (1, 300)], n), 1.4, "band"), swell(n, 0.35, 1.5))
    return room(mix((fall, 0.22), (air, 0.7), (thump(0.7, 90, 34, 0.13, 0.3, r), 1.0, 0.72)), 0.6, 0.2)


@sound
def Elimination(r):
    # short, satisfying: a drum, a chord that opens
    chord = mix(*[(struck(0.9, [(f, 1, 0.7), (f * 2, 0.4, 0.45), (f * 3, 0.2, 0.25)]), 0.2, 0.03 * i) for i, f in enumerate((293.7, 440, 587.3, 880))])
    return room(mix((thump(0.5, 150, 46, 0.085, 0.7, r), 1.0), (chord, 0.8, 0.02), (times(svf(noise(0.3, r), 5200, 0.8, "high"), decay(samples(0.3), 0.002, 0.04)), 0.22)), 0.5, 0.16)


@sound
def HitConfirm(r):
    # only the attacker hears this one: a dry tick on top of the impact
    return mix((struck(0.07, [(1900, 1, 0.045), (2860, 0.5, 0.03)]), 0.7), (times(svf(noise(0.012, r), 4200, 0.8, "band"), decay(samples(0.012), 0.0004, 0.002)), 0.8))


def looped(x, overlap):
    """Lets the end run into the beginning, so that the join cannot be heard."""
    n = samples(overlap)
    body = x[:len(x) - n]
    tail = x[len(x) - n:]
    for i in range(n):
        t = i / n
        body[i] = body[i] * math.sin(t * math.pi / 2) + tail[i] * math.cos(t * math.pi / 2)
    return body


@sound
def ChargeLoop(r):
    # whole periods of every partial fit into one second, so the loop closes by itself
    n = samples(1.0)
    hum = [0.0] * n
    for f, a in ((110, 1), (165, 0.5), (220, 0.6), (331, 0.35), (440, 0.25), (662, 0.16), (883, 0.1)):
        for i in range(n):
            hum[i] += math.sin(TAU * f * i / RATE) * a
    hum = [v * (0.82 + 0.18 * math.sin(TAU * 9 * i / RATE)) for i, v in enumerate(hum)]
    hiss = looped(svf(noise(1.25, r), 2400, 1.8, "band"), 0.25)
    return mix((hum, 0.5), (hiss, 0.5))


ChargeLoop.loop = True


@sound
def SlideLoop(r):
    # cloth and boots over stone: a rough hiss with grit in it
    seconds = 1.6
    n = samples(seconds + 0.3)
    rough = [0.8 + 0.2 * math.sin(TAU * 10 * i / (seconds * RATE)) * math.sin(TAU * 23 * i / (seconds * RATE)) for i in range(n)]
    hiss = times(svf(noise(seconds + 0.3, r), 1500, 0.9, "band"), rough)
    under = svf(noise(seconds + 0.3, r), 380, 1.0, "band")
    grit = silence(seconds + 0.3)
    for _ in range(70):
        at = r.randrange(n - samples(0.02))
        f, level = TAU * r.uniform(900, 3200) / RATE, r.uniform(0.2, 0.7)
        for i in range(samples(0.012)):
            grit[at + i] += math.sin(f * i) * math.exp(-i / 110) * level
    return looped(mix((hiss, 1.0), (under, 0.7), (grit, 0.5)), 0.3)


SlideLoop.loop = True


@sound
def ChargeReady(r):
    return room(chime([987.8, 1480], 0.045, 0.35, r, 0.5), 0.3, 0.12)


@sound
def Shockwave(r):
    # the ground gives way: one blow, then a ring of dirt running outwards
    n = samples(0.95)
    ring = times(svf(noise(0.95, r), glide([(0, 1900), (0.2, 760), (1, 110)], n), 0.9, "band"), decay(n, 0.006, 0.11))
    return drive(mix((ring, 1.0), (thump(0.95, 130, 34, 0.14, 0.8, r), 1.1), (debris(0.85, r, 80, 180, 1500, 0.02), 0.32, 0.03)), 1.6)


@sound
def Spawn(r):
    n = samples(0.6)
    rise = times(svf(noise(0.6, r), glide([(0, 400), (1, 4200)], n), 1.8, "band"), swell(n, 0.7, 2))
    return room(mix((rise, 0.7), (chime([587.3, 880, 1174.7], 0.09, 0.6, r, 0.3), 0.45, 0.2)), 0.5, 0.2)


@sound
def Heal(r):
    # a warm breath in, and three notes going up
    n = samples(0.5)
    breath = times(svf(noise(0.5, r), glide([(0, 300), (1, 1900)], n), 1.4, "band"), swell(n, 0.45, 2))
    return room(mix((breath, 0.45), (chime([523.25, 659.25, 1046.5], 0.07, 0.55, r, 0.25), 0.7, 0.03)), 0.5, 0.2)


# the match
@sound
def CountdownTick(r):
    return mix((struck(0.22, [(784, 1, 0.16), (1568, 0.4, 0.09), (2352, 0.2, 0.05)]), 0.6), (thump(0.12, 200, 110, 0.02), 0.6))


def horn(freq, seconds, bright=1500):
    """Something between brass and a distant siren."""
    n = samples(seconds)
    body = mix((saw(freq, n), 0.5), (saw(freq, n, 0.006, 0.3), 0.4), (saw(freq / 2, n, -0.003, 0.6), 0.4))
    swellup = [min(1, i / (0.05 * RATE)) * min(1, (n - i) / (0.18 * RATE)) for i in range(n)]
    return times(svf(body, [250 + bright * s for s in swellup], 0.9, "low"), swellup)


@sound
def CountdownGo(r):
    chord = mix((horn(293.7, 0.75), 0.5), (horn(440, 0.75), 0.45), (horn(587.3, 0.75), 0.4))
    return room(mix((chord, 0.8), (thump(0.6, 160, 44, 0.1, 0.9, r), 1.0), (times(svf(noise(0.5, r), 4800, 0.8, "high"), decay(samples(0.5), 0.002, 0.07)), 0.2)), 0.6, 0.18)


@sound
def MatchStart(r):
    drums = mix(*[(thump(0.35, 140, 52, 0.06, 0.8, r), g, at) for at, g in ((0, 0.8), (0.18, 0.6), (0.36, 0.8), (0.54, 1.0))])
    return room(mix((drums, 1.0), (horn(220, 0.5), 0.35), (horn(329.6, 0.9), 0.4, 0.5), (horn(440, 0.9), 0.35, 0.5)), 0.6, 0.2)


@sound
def MatchEnd(r):
    gong = struck(2.2, [(98, 1, 2.0), (146, 0.6, 1.8), (233, 0.55, 1.5), (331, 0.4, 1.2), (467, 0.35, 0.9), (689, 0.25, 0.7), (1021, 0.18, 0.5), (1507, 0.12, 0.35)])
    return room(mix((gong, 0.35), (thump(0.6, 130, 42, 0.11, 0.7, r), 0.9)), 0.8, 0.2)


@sound
def Victory(r):
    notes = ((0, 392, 0.24), (0.2, 523.3, 0.24), (0.4, 659.3, 0.24), (0.6, 784, 1.15), (0.6, 523.3, 1.15), (0.6, 329.6, 1.15))
    brass = [(horn(f, d, 2400), 0.4, at) for at, f, d in notes]
    return room(mix(*brass, (thump(0.6, 150, 48, 0.1, 0.8, r), 0.9, 0.6), (chime([1568, 2093, 2637], 0.07, 0.7, r, 0.3), 0.25, 0.65)), 0.9, 0.22)


@sound
def Defeat(r):
    notes = ((0, 392, 0.4), (0.32, 349.2, 0.4), (0.64, 311.1, 1.1), (0.64, 196, 1.1))
    return room(mix(*[(horn(f, d, 900), 0.45, at) for at, f, d in notes]), 0.9, 0.22)


@sound
def EventWarning(r):
    n = samples(0.42)
    call = times(tone(glide([(0, 440), (0.5, 622), (1, 587)], n), n, ((1, 1), (2, 0.5), (3, 0.3), (4, 0.15))), [min(1, i / 500) * min(1, (n - i) / 2500) for i in range(n)])
    return room(mix((call, 0.6), (call, 0.6, 0.5), (thump(0.5, 110, 42, 0.1), 0.8), (thump(0.5, 110, 42, 0.1), 0.8, 0.5)), 0.6, 0.18)


# the arena
@sound
def VentWarn(r):
    n = samples(1.2)
    rumble = times(svf(noise(1.2, r), glide([(0, 120), (1, 520)], n), 1.3, "band"), [(i / n) ** 1.3 * (0.7 + 0.3 * math.sin(TAU * 13 * i / RATE)) for i in range(n)])
    return mix((rumble, 1.0), (times(svf(noise(1.2, r), 3000, 1.2, "band"), [(i / n) ** 3 for i in range(n)]), 0.25))


@sound
def Vent(r):
    n = samples(0.95)
    jet = times(svf(noise(0.95, r), glide([(0, 900), (0.12, 2600), (1, 700)], n), 0.7, "band"), [min(1, i / 300) * (1 - i / n) ** 1.4 for i in range(n)])
    return drive(mix((jet, 1.0), (thump(0.5, 140, 50, 0.1, 0.4, r), 0.8)), 1.2)


@sound
def Pad(r):
    n = samples(0.4)
    spring = times(tone(glide([(0, 180), (0.5, 520), (1, 760)], n), n, ((1, 1), (2, 0.35), (3, 0.15))), decay(n, 0.004, 0.09))
    return room(mix((spring, 0.6), (whoosh(0.45, r, 500, 2600, 1.3, 0.3, 1.6), 0.6), (thump(0.16, 210, 80, 0.03), 0.6)), 0.3, 0.12)


@sound
def PlankCrack(r):
    return mix((debris(0.22, r, 16, 500, 2600, 0.012), 1.0), (struck(0.12, [(380, 1, 0.07), (890, 0.5, 0.05)]), 0.4))


@sound
def PlankBreak(r):
    wood = struck(0.3, [(210, 1, 0.14), (478, 0.7, 0.1), (830, 0.5, 0.07), (1340, 0.3, 0.05)])
    return room(drive(mix((debris(0.55, r, 60, 300, 2800, 0.016), 0.9), (wood, 0.5), (thump(0.3, 150, 60, 0.05), 0.7)), 1.4), 0.3, 0.12)


@sound
def PlatformShake(r):
    seconds = 1.2
    n = samples(seconds)
    grind = times(svf(noise(seconds, r), 240, 1.4, "band"), [0.6 + 0.4 * math.sin(TAU * 17 * i / RATE + 2 * math.sin(TAU * 3 * i / RATE)) for i in range(n)])
    return times(mix((grind, 1.0), (debris(seconds, r, 40, 250, 1400, 0.02), 0.3)), swell(n, 0.5, 0.8))


@sound
def PlatformFall(r):
    n = samples(1.3)
    roar = times(svf(noise(1.3, r), glide([(0, 700), (1, 110)], n), 0.9, "low"), decay(n, 0.03, 0.25))
    return drive(mix((roar, 1.0), (thump(1.0, 95, 32, 0.2, 0.6, r), 0.9), (debris(1.1, r, 90, 180, 1300, 0.025), 0.35)), 1.4)


@sound
def WindLoop(r):
    seconds = 4.0
    n = samples(seconds + 0.5)
    slow = [430 * (1.7 ** math.sin(TAU * i / (seconds * RATE))) for i in range(n)]
    low = svf(noise(seconds + 0.5, r), slow, 1.6, "band")
    high = svf(noise(seconds + 0.5, r), [c * 3.1 for c in slow], 3.0, "band")
    return looped(mix((low, 1.0), (high, 0.35)), 0.5)


WindLoop.loop = True


# the interface: quiet, short, one family
@sound
def UIHover(r):
    return struck(0.05, [(1320, 1, 0.035), (2640, 0.25, 0.02)])


@sound
def UIClick(r):
    return mix((struck(0.08, [(880, 1, 0.055), (1760, 0.4, 0.035)]), 0.7), (times(svf(noise(0.01, r), 3000, 0.8, "band"), decay(samples(0.01), 0.0004, 0.002)), 0.4))


@sound
def UIConfirm(r):
    return chime([659.3, 987.8], 0.07, 0.24, r, 0.3)


@sound
def UIBack(r):
    return chime([659.3, 493.9], 0.06, 0.18, r, 0.2)


@sound
def UIError(r):
    return mix((struck(0.16, [(196, 1, 0.13), (207, 0.9, 0.13), (392, 0.4, 0.08)]), 1.0), (struck(0.2, [(165, 1, 0.16), (174, 0.9, 0.16), (330, 0.4, 0.1)]), 1.0, 0.11))


@sound
def Notice(r):
    return room(chime([880, 1318.5], 0.09, 0.35, r, 0.25), 0.3, 0.1)


@sound
def Reward(r):
    return room(mix((chime([783.99, 987.77, 1174.66, 1567.98], 0.075, 0.5, r, 0.35), 1.0), (chime([3136, 3951, 4699], 0.05, 0.25, r, 0.1), 0.18, 0.3)), 0.5, 0.18)


# music -----------------------------------------------------------------------------------------------------------------

def pitch(note):
    return 440 * 2 ** ((note - 69) / 12)


class Tape:
    """A loop: whatever is still sounding at its end goes on at its beginning."""

    def __init__(self, beats, tempo):
        self.beat = 60.0 / tempo * RATE
        self.n = int(round(beats * self.beat))
        self.data = [0.0] * self.n

    def add(self, x, beat, level):
        at = int(round(beat * self.beat))
        n, data = self.n, self.data
        for i, v in enumerate(x):
            data[(at + i) % n] += v * level


def cached(f):
    store = {}

    def get(*key):
        if key not in store:
            store[key] = f(*key)
        return store[key]
    return get


@cached
def pluck(note, seconds, bright):
    """Harp: a saw whose top disappears quickly."""
    n = samples(seconds)
    f = pitch(note)
    x = mix((saw(f, n), 0.6), (saw(f, n, 0.004, 0.4), 0.4))
    cut = [180 + bright * math.exp(-i / RATE * 9) + f * 1.5 for i in range(n)]
    return times(svf(x, cut, 0.8, "low"), [min(1, i / 60) * math.exp(-i / RATE * 3.2) * min(1, (n - i) / 800) for i in range(n)])


@cached
def bass(note, seconds, bright):
    n = samples(seconds)
    f = pitch(note)
    x = mix((saw(f, n), 0.7), (tone([f] * n, n), 0.7))
    cut = [120 + bright * math.exp(-i / RATE * 14) for i in range(n)]
    return times(svf(x, cut, 1.1, "low"), [min(1, i / 90) * math.exp(-i / RATE * 2.0) * min(1, (n - i) / 900) for i in range(n)])


@cached
def pad(note, seconds, bright, soft):
    n = samples(seconds)
    f = pitch(note)
    x = mix((saw(f, n, -0.004), 0.4), (saw(f, n, 0.0045, 0.37), 0.4), (saw(f, n, 0.0, 0.71), 0.3))
    a, b = samples(soft), samples(soft * 1.2)
    env = [min(1, i / a) * min(1, (n - i) / b) for i in range(n)]
    cut = [260 + bright * (0.7 + 0.3 * math.sin(TAU * i / n)) for i in range(n)]
    return times(svf(x, cut, 0.7, "low"), env)


@cached
def bell(note, seconds):
    f = pitch(note)
    return struck(seconds, [(f, 1, seconds), (f * 2, 0.35, seconds * 0.6), (f * 3.0, 0.16, seconds * 0.35), (f * 4.2, 0.07, seconds * 0.2)])


@cached
def lead(note, seconds):
    n = samples(seconds)
    f = pitch(note)
    line = [f * (1 + 0.004 * math.sin(TAU * 5.4 * i / RATE) * min(1, i / (0.25 * RATE))) for i in range(n)]
    x = tone(line, n, ((1, 1), (2, 0.55), (3, 0.42), (4, 0.2), (5, 0.16), (6, 0.08)))
    return times(x, [min(1, i / 700) * (0.75 + 0.25 * math.exp(-i / RATE * 6)) * min(1, (n - i) / 2600) for i in range(n)])


def drum(name, r):
    if name == "taiko":
        return drive(mix((thump(0.55, 120, 54, 0.09, 0.5, r), 1.0), (times(svf(noise(0.08, r), 700, 0.8, "low"), decay(samples(0.08), 0.001, 0.012)), 0.7)), 1.3)
    if name == "tom":
        return mix((thump(0.35, 190, 92, 0.06, 0.5, r), 1.0), (times(svf(noise(0.05, r), 1200, 0.8, "low"), decay(samples(0.05), 0.001, 0.01)), 0.5))
    if name == "snare":
        return mix((times(svf(noise(0.2, r), 2400, 0.6, "band"), decay(samples(0.2), 0.001, 0.032)), 1.0), (thump(0.12, 260, 180, 0.02), 0.5))
    if name == "hat":
        return times(svf(noise(0.06, r), 8200, 0.8, "high"), decay(samples(0.06), 0.001, 0.009))
    return times(svf(noise(0.09, r), 5200, 1.0, "band"), swell(samples(0.09), 0.3, 1.6))  # shaker


@sound
def MusicBattle(r):
    # 140 beats a minute, 16 bars in D minor: drums push, a string figure runs, the tune comes in the second half of each eight
    tape = Tape(64, 140)
    taiko, tom, snare, hat = (drum(k, r) for k in ("taiko", "tom", "snare", "hat"))
    chords = ((38, (62, 65, 69)), (38, (62, 65, 69)), (34, (58, 62, 65)), (36, (60, 64, 67)), (38, (62, 65, 69)), (41, (60, 65, 69)), (31, (58, 62, 67)), (33, (57, 61, 64)))
    for c, (root, triad) in enumerate(chords):
        start = c * 8
        for note in triad:
            tape.add(pad(note, 3.5, 700, 0.25), start, 0.085)
            tape.add(pad(note - 12, 3.5, 520, 0.25), start, 0.07)
        for i in range(16):  # bass in eighths: root, root, octave, fifth
            step = (0, 0, 12, 0, 7, 0, 12, 10 if c != 7 else 7)[i % 8]
            tape.add(bass(root + step, 0.24, 950), start + i * 0.5, 0.34 if i % 4 == 0 else 0.26)
        figure = (triad[0], triad[1], triad[2], triad[1], triad[0] + 12, triad[2], triad[1], triad[2])
        for i in range(32):  # sixteenths, accented off the beat
            accent = 1.0 if i % 8 in (0, 3, 6) else 0.6
            tape.add(pluck(figure[i % 8] + 12, 0.22, 2600), start + i * 0.25, 0.13 * accent)
    for bar in range(16):
        b = bar * 4
        fill = bar % 8 == 7
        for at, g in ((0, 1.0), (0.75, 0.55), (1.5, 0.8), (2.5, 0.75), (3.25, 0.5)):
            tape.add(taiko, b + at, 0.62 * g)
        tape.add(snare, b + 1, 0.3)
        tape.add(snare, b + 3, 0.34)
        for i in range(8):
            tape.add(hat, b + i * 0.5, 0.16 if i % 2 else 0.1)
        if bar % 4 == 3:
            for i, at in enumerate((2, 2.25, 2.5, 2.75, 3, 3.25, 3.5, 3.75) if fill else (3, 3.25, 3.5, 3.75)):
                tape.add(tom, b + at, 0.3 + 0.04 * i)
    tune = ((16, 74, 1.5), (17.5, 77, 0.5), (18, 81, 2), (20, 79, 1), (21, 77, 1), (22, 76, 2), (24, 77, 1.5), (25.5, 76, 0.5), (26, 74, 2), (28, 72, 1), (29, 76, 1), (30, 79, 2),
            (48, 82, 1.5), (49.5, 81, 0.5), (50, 79, 2), (52, 77, 1), (53, 79, 1), (54, 74, 2), (56, 73, 1.5), (57.5, 76, 0.5), (58, 81, 2.5), (61, 79, 0.5), (61.5, 77, 0.5), (62, 76, 2))
    for at, note, beats in tune:
        x = lead(note, beats * 60 / 140 * 0.96)
        tape.add(x, at, 0.1)
        tape.add(x, at + 0.75, 0.028)
        tape.add(lead(note - 12, beats * 60 / 140 * 0.96), at, 0.05)
    return drive(room(tape.data, 0.9, 0.13, 0.5, True), 1.2)


MusicBattle.loop = True


@sound
def MusicMenu(r):
    # 88 beats a minute, 12 bars around F: air, a harp, now and then a bell
    tape = Tape(48, 88)
    shaker, tom = drum("shaker", r), drum("tom", r)
    chords = ((41, (57, 60, 64, 69)), (45, (55, 60, 64, 67)), (38, (57, 60, 65, 69)), (34, (57, 62, 65, 69)), (43, (58, 62, 65, 70)), (36, (55, 60, 65, 67)))
    for c, (root, notes) in enumerate(chords):
        start = c * 8
        for note in notes:
            tape.add(pad(note, 6.4, 620, 1.1), start - 0.5, 0.1)
        tape.add(bass(root, 2.6, 260), start, 0.36)
        tape.add(bass(root, 1.2, 240), start + 4.5, 0.26)
        tape.add(bass(root + 7, 1.0, 240), start + 6, 0.22)
        order = (0, 1, 2, 3, 2, 1, 3, 2, 0, 1, 2, 3, 2, 3, 1, 2)
        for i in range(16):
            tape.add(pluck(notes[order[i]] + 12, 1.1, 1500), start + i * 0.5, 0.16 if i % 4 == 0 else 0.11)
    for i in range(96):
        tape.add(shaker, i * 0.5, 0.05 if i % 2 else 0.022)
    for bar in range(0, 12, 2):
        tape.add(tom, bar * 4, 0.16)
        tape.add(tom, bar * 4 + 2.5, 0.09)
    for at, note in ((2, 84), (3, 81), (6, 79), (11, 83), (12, 84), (18, 81), (19, 84), (22, 86), (27, 84), (28, 81), (34, 82), (35, 86), (38, 84), (43, 79), (44, 77), (46, 79)):
        tape.add(bell(note, 1.6), at, 0.075)
        tape.add(bell(note, 1.6), at + 1.5, 0.022)
    return room(tape.data, 1.6, 0.28, 0.45, True)


MusicMenu.loop = True


# writing ----------------------------------------------------------------------------------------------------------------

def make(name):
    f = SOUNDS[name]
    loop = getattr(f, "loop", False)
    started = time.time()
    x = finish(f(random.Random(name)), 0.8 if name.startswith("Music") else 0.89, loop)
    data = struct.pack("<%dh" % len(x), *[int(round(max(-1, min(1, v)) * 32767)) for v in x])
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data)
    return name, len(x) / RATE, time.time() - started


if __name__ == "__main__":
    names = sys.argv[1:] or sorted(SOUNDS, key=lambda n: not n.startswith("Music"))
    unknown = [n for n in names if n not in SOUNDS]
    if unknown:
        sys.exit("no such sound: " + ", ".join(unknown))
    os.makedirs(OUT, exist_ok=True)
    with multiprocessing.Pool(min(6, len(names))) as pool:
        for name, seconds, took in pool.imap_unordered(make, names):
            print("%-22s %5.2f s   (made in %.1f s)" % (name, seconds, took))
