"""Checks the sounds that synth.py made, by measuring them.   python tools/audio/analyse.py

For every file: format, peak, loudness, offset, clicks at both ends or at the loop's seam, and silence at the start
(a late sound feels like lag). It also checks that the weapons can be told apart: brightness and length of their sounds
have to differ. Ends with an error code if something is wrong.
"""
import array
import glob
import math
import os
import re
import sys
import wave

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
AUDIO = os.path.join(ROOT, "assets", "audio")
LOOPS = {"ChargeLoop", "SlideLoop", "WindLoop", "MusicBattle", "MusicMenu"}
WEAPONS = ("Greatsword", "DualDaggers", "Spear", "BattleAxe")
problems = []


def complain(name, text):
    problems.append("%s: %s" % (name, text))


def brightness(x, rate):
    """Zero crossings weighted by level: a rough centre of the spectrum in Hz, cheap enough without numpy."""
    size = 512
    total = weight = 0.0
    for at in range(0, len(x) - size, size):
        block = x[at:at + size]
        energy = sum(v * v for v in block)
        crossings = sum(1 for a, b in zip(block, block[1:]) if (a < 0) != (b < 0))
        total += energy * crossings * rate / (2.0 * size)
        weight += energy
    return total / weight if weight else 0.0


measured = {}
print("%-22s %6s %6s %6s %7s %6s %7s %6s %7s" % ("", "sec", "peak", "rms", "offset", "start", "bright", "loud", "crest"))
for path in sorted(glob.glob(os.path.join(AUDIO, "*.wav"))):
    name = os.path.splitext(os.path.basename(path))[0]
    with wave.open(path, "rb") as w:
        rate, channels, width = w.getframerate(), w.getnchannels(), w.getsampwidth()
        raw = array.array("h", w.readframes(w.getnframes()))
    if (rate, channels, width) != (44100, 1, 2):
        complain(name, "not mono 44100 Hz 16 bit")
    x = [v / 32768.0 for v in raw]
    n = len(x)
    peak = max(abs(v) for v in x)
    rms = math.sqrt(sum(v * v for v in x) / n)
    offset = sum(x) / n
    start = next(i for i, v in enumerate(x) if abs(v) > peak * 0.05) / rate
    bright = brightness(x[:rate * 4], rate)
    measured[name] = (n / rate, bright, rms)
    # the loudest 50 ms and where they are: what volumes and timing in SoundConfig go by
    size = min(n, rate // 20)
    loud, crest = max((math.sqrt(sum(v * v for v in x[at:at + size]) / size), at + size // 2) for at in range(0, min(n, rate * 8) - size + 1, max(1, size // 4)))
    print("%-22s %6.2f %6.2f %6.3f %7.4f %5.0fms %6.0f %6.3f %5.0fms" % (name, n / rate, peak, rms, offset, start * 1000, bright, loud, crest * 1000.0 / rate))

    if peak > 0.95:
        complain(name, "peak %.2f, too close to clipping" % peak)
    if peak < 0.5:
        complain(name, "peak %.2f, too quiet" % peak)
    flat = longest = 0
    for a, b in zip(raw, raw[1:]):
        flat = flat + 1 if a == b and abs(a) > 0.98 * peak * 32768 else 0
        longest = max(longest, flat)
    if longest > 4:
        complain(name, "flat top of %d samples: clipped" % longest)
    if abs(offset) > (0.004 if n > rate // 10 else 0.008):  # a tick of a few waves never adds up to exactly zero
        complain(name, "offset %.4f" % offset)
    steps = [abs(b - a) for a, b in zip(x, x[1:])]
    if name in LOOPS:
        # the step from the last sample to the first must look like the steps around it
        near = max(steps[-400:] + steps[:400])
        seam = abs(x[0] - x[-1])
        if seam > near * 1.5 + 0.002:
            complain(name, "the loop's seam jumps by %.3f where %.3f is usual" % (seam, near))
        half = rate // 20
        before = math.sqrt(sum(v * v for v in x[-half:]) / half)
        after = math.sqrt(sum(v * v for v in x[:half]) / half)
        if name.startswith("Music") is False and max(before, after) > 2.2 * max(min(before, after), 1e-6):
            complain(name, "level changes at the seam: %.3f to %.3f" % (before, after))
        if n / rate > 60:
            complain(name, "longer than a minute")
    else:
        if abs(x[0]) > 0.01 or abs(x[-1]) > 0.01:
            complain(name, "does not begin and end at zero: %.3f %.3f" % (x[0], x[-1]))
        if start > (0.45 if name in ("VentWarn", "BattleAxe_Special", "PlatformShake", "Spawn") else 0.12):
            complain(name, "starts %.0f ms late" % (start * 1000))
        if n / rate > 2.6:
            complain(name, "%.1f s is too long for an effect" % (n / rate))

for kind in ("Light", "Heavy", "Hit", "HitHeavy"):
    values = sorted((measured[w + "_" + kind][1], w) for w in WEAPONS if w + "_" + kind in measured)
    for (low, a), (high, b) in zip(values, values[1:]):
        same_length = abs(measured[a + "_" + kind][0] - measured[b + "_" + kind][0]) < 0.05
        if high < low * 1.15 and same_length:
            complain(kind, "%s and %s sound alike (%.0f and %.0f Hz)" % (a, b, low, high))

# every file is in SoundConfig, and SoundConfig names no file that does not exist
config = os.path.join(ROOT, "src", "shared", "SoundConfig.luau")
if os.path.exists(config):
    with open(config, encoding="utf8") as f:
        named = set(re.findall(r'^add\("(\w+)"', f.read(), re.M))
    if not named:
        complain("SoundConfig", "no sound found in it; does it still say add(\"Name\", ...)?")
    for name in sorted(set(measured) - named):
        complain(name, "is not used in SoundConfig")
    for name in sorted(named - set(measured)):
        complain(name, "is named in SoundConfig but there is no such file")

size = sum(os.path.getsize(p) for p in glob.glob(os.path.join(AUDIO, "*.wav"))) / 1e6
print("%d sounds, %.1f MB" % (len(measured), size))
for p in problems:
    print("FAIL " + p)
sys.exit(1 if problems or not measured else 0)
