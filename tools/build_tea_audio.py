"""Sounds of making tea, synthesised with numpy (no outside sound file).

    python tools/build_tea_audio.py [--out godot/assets/sounds/tea]

Writes 16-bit mono WAV files at 44.1 kHz. Loops: tap_loop (water from the tap), fill_loop (water falling into the kettle;
the game raises its pitch as the kettle fills), simmer_loop (water warming up), whistle_loop (the kettle boils),
pour_loop (hot water into a mug). One-shots: tap_turn, kettle_put, kettle_take, mug_put, bag_in, bag_out, box_open,
box_put, sip, spill. A fixed seed: every run writes the same bytes. Each file is checked: peak at most -1 dBFS, no DC,
quiet edges; a loop's end meets its start. Prints one TEA_SOUND line per file and TEA_AUDIO_OK, or exits with 1.
"""

import argparse
import os
import sys
import wave

import numpy as np

RATE = 44100
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RNG = np.random.default_rng(20261222)


def t_of(sec):
    return np.arange(int(sec * RATE)) / RATE


def band(count, low, high, slope=1.0):
    """Noise between two frequencies, periodic over its length (so it loops), softly cut at both ends."""
    spectrum = np.fft.rfft(RNG.standard_normal(count))
    freq = np.fft.rfftfreq(count, 1.0 / RATE)
    gain = 1.0 / (1.0 + (low / np.maximum(freq, 1.0)) ** 4) / (1.0 + (freq / high) ** 4)
    gain *= np.maximum(freq, 20.0) ** (-0.5 * slope)
    out = np.fft.irfft(spectrum * gain, count)
    return out / np.max(np.abs(out))


def bubbles(sec, per_sec, low, high, length, wrap=True):
    """Short falling-water blips: damped sines whose pitch rises a little (a bubble closing)."""
    count = int(sec * RATE)
    out = np.zeros(count)
    for _ in range(int(sec * per_sec)):
        size = int(RNG.uniform(0.5, 1.5) * length * RATE)
        t = np.arange(size) / RATE
        f = np.exp(RNG.uniform(np.log(low), np.log(high)))
        blip = np.sin(2 * np.pi * f * (t + 4.0 * t * t)) * np.exp(-t / (length * 0.28)) * np.minimum(t / 0.0015, 1.0) * RNG.uniform(0.2, 1.0)
        at = RNG.integers(0, count)
        index = (at + np.arange(size)) % count if wrap else np.arange(at, min(at + size, count))
        out[index] += blip[:len(index)]
    return out / np.max(np.abs(out))


def ring(sec, partials, hit=0.0008):
    t = t_of(sec)
    out = sum(level * np.sin(2 * np.pi * f * t + p) * np.exp(-t * decay) for f, level, decay, p in partials)
    return out * np.minimum(t / hit, 1.0)


def knock(sec, low, high, decay):
    t = t_of(sec)
    return band(len(t), low, high) * np.exp(-t * decay) * np.minimum(t / 0.0006, 1.0)


def edges(x, start=0.003, end=0.03):
    a, b = int(start * RATE), int(end * RATE)
    x = x.copy()
    x[:a] *= np.linspace(0, 1, a) ** 2
    x[-b:] *= np.linspace(1, 0, b) ** 2
    return x


def level(x, peak_db):
    x = x - np.mean(x)
    return x / np.max(np.abs(x)) * 10 ** (peak_db / 20)


def slow(count, depth, turns):
    """A slow swell that fits a whole number of times into the loop."""
    t = np.arange(count) / count
    return 1.0 + depth * sum(np.sin(2 * np.pi * (k * t + RNG.random())) / len(turns) for k in turns)


def whistle(sec=4.0):
    n = int(sec * RATE)
    t = np.arange(n) / RATE
    wobble = 0.0035 * np.sin(2 * np.pi * t * 5.5) + 0.002 * np.sin(2 * np.pi * t * 1.25)
    out = np.zeros(n)
    for f, a in ((2140.0, 1.0), (2150.5, 0.55), (4280.0, 0.16), (2680.0, 0.20)):
        out += a * np.sin(2 * np.pi * f * t + f * wobble / 5.5)
    return out * slow(n, 0.22, [3, 7, 22]) + 0.5 * band(n, 1700, 5200)


def sip():
    """Air and tea drawn in over the lips, then a swallow."""
    n = int(0.62 * RATE)
    t = np.arange(n) / RATE
    shape = np.minimum(t / 0.10, 1.0) * np.clip((0.62 - t) / 0.12, 0.0, 1.0)
    flutter = 0.55 + 0.45 * np.sin(2 * np.pi * (24 * t + 14 * t * t))
    draw = (band(n, 900, 4200, 0.4) * flutter + 0.5 * bubbles(0.62, 60, 500, 1500, 0.02, False)) * shape
    gulp_t = t_of(0.22)
    gulp = np.sin(2 * np.pi * (190 * gulp_t - 260 * gulp_t ** 2)) * np.exp(-((gulp_t - 0.06) / 0.035) ** 2)
    out = np.zeros(int(1.05 * RATE))
    out[:n] += draw
    out[int(0.74 * RATE):int(0.74 * RATE) + len(gulp)] += 0.5 * gulp
    return out


def add(total, *parts):
    out = np.zeros(int(total * RATE))
    for at, x in parts:
        i = int(at * RATE)
        x = x[:len(out) - i]
        out[i:i + len(x)] += x
    return out


def build():
    n = int(3.0 * RATE)
    loops = {
        "tap_loop": level(0.8 * band(n, 500, 7000, 0.6) * slow(n, 0.10, [2, 5, 11]) + 0.35 * bubbles(3.0, 90, 700, 2600, 0.012), -9),
        "fill_loop": level(0.55 * band(n, 260, 2600, 0.8) * slow(n, 0.12, [3, 4, 9]) + 0.8 * bubbles(3.0, 70, 320, 1100, 0.03), -7),
        "simmer_loop": level(0.7 * band(n, 90, 700, 1.0) * slow(n, 0.25, [2, 7, 13]) + 0.6 * bubbles(3.0, 45, 180, 650, 0.035), -12),
        "whistle_loop": level(whistle(), -8),
        "pour_loop": level(0.35 * band(n, 700, 4200, 0.7) * slow(n, 0.15, [3, 8]) + bubbles(3.0, 60, 480, 1600, 0.026), -9),
    }
    iron = [(620, 1.0, 16, 0.2), (1430, 0.6, 22, 1.0), (2510, 0.35, 34, 0.4), (3870, 0.18, 50, 2.0)]
    china = [(2350, 1.0, 38, 0.3), (4120, 0.5, 60, 1.2), (6480, 0.25, 90, 0.1)]
    shots = {
        "tap_turn": level(add(0.30, (0.0, 0.8 * knock(0.05, 900, 5000, 90)), (0.05, 0.35 * band(int(0.16 * RATE), 1200, 3600) * np.hanning(int(0.16 * RATE)))), -10),
        "kettle_put": level(add(0.55, (0.0, ring(0.5, iron)), (0.0, 0.9 * knock(0.12, 80, 500, 40)), (0.045, 0.3 * ring(0.3, iron))), -7),
        "kettle_take": level(add(0.35, (0.0, 0.5 * ring(0.3, [(f * 1.12, a, d * 1.6, p) for f, a, d, p in iron])), (0.0, 0.4 * knock(0.06, 300, 2400, 70))), -13),
        "mug_put": level(add(0.30, (0.0, ring(0.26, china)), (0.0, 0.8 * knock(0.07, 160, 900, 60))), -9),
        "bag_in": level(add(0.30, (0.0, knock(0.08, 200, 1500, 55)), (0.03, 0.8 * bubbles(0.2, 40, 350, 900, 0.03, False))), -14),
        "bag_out": level(add(0.55, (0.0, 0.5 * band(int(0.12 * RATE), 500, 2600) * np.hanning(int(0.12 * RATE))), (0.08, bubbles(0.42, 22, 700, 1700, 0.03, False))), -13),
        "box_open": level(add(0.32, (0.0, band(int(0.2 * RATE), 1400, 7000, 0.3) * np.hanning(int(0.2 * RATE)) * 0.6), (0.16, knock(0.09, 300, 2200, 60))), -12),
        "box_put": level(add(0.22, (0.0, knock(0.12, 140, 1300, 45))), -11),
        "sip": level(sip(), -8),
        "spill": level(add(0.7, (0.0, band(int(0.5 * RATE), 300, 3600, 0.7) * np.exp(-t_of(0.5) * 8)), (0.05, 0.7 * bubbles(0.55, 60, 350, 1300, 0.03, False))), -9),
        # Added after the others, so the files above keep their bytes (one random stream for the whole build).
        # The kettle dropped or thrown: the iron rings long, with a second knock as it bounces.
        "kettle_clang": level(add(1.0, (0.0, ring(0.95, [(f, a, d * 0.5, p) for f, a, d, p in iron])), (0.0, 0.9 * knock(0.10, 200, 3200, 45)),
                                  (0.11, 0.45 * ring(0.6, [(f * 1.07, a, d * 0.7, p) for f, a, d, p in iron])), (0.11, 0.3 * knock(0.06, 300, 2400, 60))), -4),
        # A mug breaks: the china rings once, then its pieces ring apart, each at its own pitch, over a short crunch.
        "mug_break": level(add(0.8, (0.0, 0.9 * knock(0.09, 500, 9000, 38)), (0.0, ring(0.3, china)),
                               (0.025, 0.7 * ring(0.24, [(f * 1.31, a, d * 1.3, p) for f, a, d, p in china])),
                               (0.06, 0.55 * ring(0.22, [(f * 0.83, a, d * 1.2, p) for f, a, d, p in china])),
                               (0.11, 0.45 * ring(0.28, [(f * 1.62, a, d * 1.1, p) for f, a, d, p in china])),
                               (0.19, 0.3 * ring(0.3, [(f * 1.17, a, d, p) for f, a, d, p in china])),
                               (0.05, 0.4 * knock(0.4, 1800, 9000, 12))), -5),
    }
    return loops, {name: edges(x) for name, x in shots.items()}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default=os.path.join(ROOT, "godot", "assets", "sounds", "tea"))
    out = parser.parse_args().out
    os.makedirs(out, exist_ok=True)
    loops, shots = build()
    bad = []
    for name, x in {**loops, **shots}.items():
        peak = 20 * np.log10(np.max(np.abs(x)))
        rms = 20 * np.log10(np.sqrt(np.mean(x ** 2)))
        if peak > -1.0 or abs(np.mean(x)) > 0.002:
            bad.append("%s: peak %.1f dB, mean %.4f" % (name, peak, np.mean(x)))
        if name in loops:
            seam = abs(x[0] - x[-1])
            if seam > 1.5 * np.max(np.abs(np.diff(x))):
                bad.append("%s: the loop has a step of %.3f" % (name, seam))
        elif max(abs(x[0]), abs(x[-1])) > 0.001:
            bad.append("%s: loud edge" % name)
        with wave.open(os.path.join(out, name + ".wav"), "wb") as f:
            f.setnchannels(1)
            f.setsampwidth(2)
            f.setframerate(RATE)
            f.writeframes((x * 32767).astype("<i2").tobytes())
        print("TEA_SOUND %-13s %.2f s  peak %5.1f dB  rms %5.1f dB" % (name, len(x) / RATE, peak, rms))
    if bad:
        print("TEA_AUDIO_FAIL " + "; ".join(bad))
        sys.exit(1)
    print("TEA_AUDIO_OK %d files" % (len(loops) + len(shots)))


main()
