"""Sounds of the zombie finale, synthesised by code (plain Python, the building blocks of `build_sounds.py`).

    python tools/build_finale_sounds.py --out godot/assets/sounds/finale [--sheet <file.png>]

Writes 16-bit mono WAV files at 44.1 kHz: the pistol (pistol_shot, dry_click, mag_out, mag_in, slide_rack,
casing), hits (hit_flesh, hit_head, hatchet_hit, hatchet_swing, body_fall), the dead (zombie_groan_1..3,
zombie_attack, bite), the living (breath_1..2, gasp_1..2, cry, heartbeat), the night (wind_loop and drone_loop,
loops; door_gust, step_snow_1..3) and the car that will not start (car_starter), the torch (torch_click).
Every random choice uses a fixed seed: a run writes the same bytes every time. Each sound passes the checks of
`build_sounds.py` (peak at most -1 dBFS, no DC, quiet ends; a loop's end meets its start) or the run exits with 1.
Prints one SOUND line per file and SOUNDS_OK <files>.
"""

import argparse
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_sounds as bs  # noqa: E402
from build_sounds import RATE, add_at, biquad, decay, finish, finish_loop, mul, noise, rise, silence, tone  # noqa: E402


# --------------------------------------------------------------------------------------------
# Building blocks
# --------------------------------------------------------------------------------------------

def wander(count: int, rng: random.Random, rate_hz: float) -> list[float]:
    """Slow random wobble in -1..1 (filtered noise), for pitch jitter and amplitude flutter."""
    raw = biquad(noise(count, rng), "low", rate_hz, 0.6)
    peak = max(abs(v) for v in raw) or 1.0
    return [v / peak for v in raw]


def envelope(count: int, attack: float, hold: float, release: float) -> list[float]:
    """Raised-cosine attack, a hold, then a raised-cosine release; zero after."""
    a = max(int(attack * RATE), 1)
    h = int(hold * RATE)
    r = max(int(release * RATE), 1)
    out = [0.0] * count
    for i in range(count):
        if i < a:
            out[i] = 0.5 - 0.5 * math.cos(math.pi * i / a)
        elif i < a + h:
            out[i] = 1.0
        elif i < a + h + r:
            out[i] = 0.5 + 0.5 * math.cos(math.pi * (i - a - h) / r)
    return out


def voice(seconds: float, f0_from: float, f0_to: float, formants: list[tuple[float, float, float]], rng: random.Random,
          jitter: float = 0.04, breath: float = 0.3, flutter: float = 0.35) -> list[float]:
    """A rough voice: a sawtooth glottis at f0 (gliding, jittered) through formant band passes (freq, q, gain), with
    breath noise and a fluttering loudness (a gurgle)."""
    count = int(seconds * RATE)
    shake = wander(count, rng, 9.0)
    pulse = wander(count, rng, 14.0)
    src = [0.0] * count
    phase = 0.0
    for i in range(count):
        share = i / max(count - 1, 1)
        f0 = f0_from * (f0_to / f0_from) ** share * (1.0 + jitter * shake[i])
        phase += f0 / RATE
        if phase >= 1.0:
            phase -= 1.0
        src[i] = (1.0 - 2.0 * phase) ** 3 * 0.6 + (1.0 - 2.0 * phase) * 0.4
    out = [0.0] * count
    for freq, q, gain in formants:
        band = biquad(src, "band", freq, q)
        for i in range(count):
            out[i] += band[i] * gain
    air = biquad(noise(count, rng), "band", 1600.0, 0.7)
    for i in range(count):
        out[i] = (out[i] + air[i] * breath) * (1.0 - flutter * (0.5 + 0.5 * pulse[i]))
    return out


def crack(rng: random.Random, seconds: float, tau: float, low: float, high: float) -> list[float]:
    count = int(seconds * RATE)
    burst = biquad(biquad(noise(count, rng), "high", low, 0.7), "low", high, 0.7)
    return mul(burst, decay(count, tau))


def thump(seconds: float, freq_from: float, freq_to: float, tau: float) -> list[float]:
    count = int(seconds * RATE)
    return mul(tone(count, freq_from, freq_to), decay(count, tau))


def grains(rng: random.Random, seconds: float, density: float, freq: float, tau: float, gain_range: tuple[float, float]) -> list[float]:
    """Many tiny filtered clicks (snow crunch, tearing)."""
    count = int(seconds * RATE)
    out = [0.0] * count
    click_len = int(tau * 6.0 * RATE)
    click = mul(biquad(noise(click_len, rng), "band", freq, 1.2), decay(click_len, tau))
    t = 0.0
    while t < seconds - tau * 6.0:
        add_at(out, click, t, rng.uniform(*gain_range))
        t += rng.expovariate(density)
    return out


def looped(samples: list[float], overlap: float) -> list[float]:
    """Crossfades the end over the start, so the sound loops without a seam."""
    n = int(overlap * RATE)
    body = samples[:-n]
    tail = samples[-n:]
    for i in range(n):
        w = 0.5 - 0.5 * math.cos(math.pi * i / n)
        body[i] = body[i] * w + tail[i] * (1.0 - w)
    return body


# --------------------------------------------------------------------------------------------
# The pistol
# --------------------------------------------------------------------------------------------

def pistol_shot() -> list[float]:
    rng = random.Random(901)
    out = silence(1.6)
    add_at(out, crack(rng, 0.08, 0.006, 300.0, 12000.0), 0.0, 1.0)
    add_at(out, thump(0.3, 120.0, 42.0, 0.05), 0.0, 0.9)
    add_at(out, crack(rng, 0.25, 0.04, 120.0, 2500.0), 0.002, 0.55)
    # The night answers: a slap off the house and the trees, then a long low roll.
    add_at(out, crack(rng, 0.3, 0.05, 200.0, 1800.0), 0.11, 0.22)
    count = int(1.3 * RATE)
    roll = mul(biquad(noise(count, rng), "low", 520.0, 0.6), decay(count, 0.32))
    add_at(out, roll, 0.05, 0.42)
    # Saturated, as a shot is louder than anything else here: the crack keeps its edge, the body comes up.
    out = [math.tanh(s * 3.0) for s in out]
    return finish(out, -1.2, 0.05)


def dry_click() -> list[float]:
    rng = random.Random(902)
    out = silence(0.12)
    add_at(out, crack(rng, 0.02, 0.0012, 2500.0, 9000.0), 0.0, 1.0)
    add_at(out, crack(rng, 0.02, 0.0018, 1800.0, 6000.0), 0.034, 0.55)
    return finish(out, -6.0, 0.01)


def mag_out() -> list[float]:
    rng = random.Random(903)
    out = silence(0.45)
    add_at(out, crack(rng, 0.03, 0.002, 1500.0, 7000.0), 0.0, 1.0)
    count = int(0.12 * RATE)
    add_at(out, mul(biquad(noise(count, rng), "band", 3200.0, 1.5), envelope(count, 0.01, 0.04, 0.06)), 0.02, 0.35)
    add_at(out, thump(0.1, 260.0, 180.0, 0.02), 0.3, 0.25)
    return finish(out, -6.0, 0.02)


def mag_in() -> list[float]:
    rng = random.Random(904)
    out = silence(0.25)
    count = int(0.07 * RATE)
    add_at(out, mul(biquad(noise(count, rng), "band", 2600.0, 1.4), envelope(count, 0.005, 0.03, 0.03)), 0.0, 0.3)
    add_at(out, crack(rng, 0.04, 0.003, 900.0, 7000.0), 0.07, 1.0)
    add_at(out, thump(0.08, 400.0, 260.0, 0.012), 0.07, 0.4)
    return finish(out, -5.0, 0.02)


def slide_rack() -> list[float]:
    rng = random.Random(905)
    out = silence(0.4)
    count = int(0.09 * RATE)
    add_at(out, mul(biquad(noise(count, rng), "band", 3600.0, 1.1), envelope(count, 0.01, 0.05, 0.03)), 0.0, 0.5)
    add_at(out, crack(rng, 0.05, 0.003, 1200.0, 8000.0), 0.09, 1.0)
    add_at(out, crack(rng, 0.05, 0.002, 1600.0, 8000.0), 0.19, 0.8)
    add_at(out, thump(0.08, 520.0, 330.0, 0.01), 0.19, 0.35)
    return finish(out, -4.0, 0.02)


def casing() -> list[float]:
    rng = random.Random(906)
    out = silence(0.3)
    count = int(0.25 * RATE)
    ring = [0.0] * count
    for freq, gain in ((5200.0, 1.0), (7900.0, 0.6), (11300.0, 0.3)):
        part = mul(tone(count, freq), decay(count, 0.018))
        for i in range(count):
            ring[i] += part[i] * gain
    add_at(out, ring, 0.0, 0.6)
    add_at(out, crack(rng, 0.05, 0.01, 300.0, 2000.0), 0.0, 0.5)
    return finish(out, -14.0, 0.03)


# --------------------------------------------------------------------------------------------
# Hits
# --------------------------------------------------------------------------------------------

def hit_flesh() -> list[float]:
    rng = random.Random(911)
    out = silence(0.4)
    add_at(out, crack(rng, 0.12, 0.025, 80.0, 1100.0), 0.0, 1.0)
    add_at(out, thump(0.2, 150.0, 65.0, 0.045), 0.0, 0.8)
    count = int(0.18 * RATE)
    squelch = mul(biquad(noise(count, rng), "band", 650.0, 2.5), envelope(count, 0.01, 0.04, 0.12))
    add_at(out, squelch, 0.02, 0.9)
    return finish(out, -3.0, 0.04)


def hit_head() -> list[float]:
    rng = random.Random(912)
    out = silence(0.55)
    add_at(out, crack(rng, 0.06, 0.006, 1500.0, 9000.0), 0.0, 0.8)
    add_at(out, thump(0.2, 320.0, 160.0, 0.03), 0.0, 0.7)
    add_at(out, crack(rng, 0.15, 0.03, 80.0, 1200.0), 0.004, 0.9)
    count = int(0.3 * RATE)
    squelch = mul(biquad(noise(count, rng), "band", 520.0, 2.0), envelope(count, 0.01, 0.06, 0.2))
    add_at(out, squelch, 0.03, 1.0)
    return finish(out, -2.0, 0.05)


def hatchet_hit() -> list[float]:
    rng = random.Random(913)
    out = silence(0.5)
    add_at(out, thump(0.25, 240.0, 120.0, 0.05), 0.0, 1.0)
    add_at(out, crack(rng, 0.1, 0.02, 200.0, 3000.0), 0.0, 0.8)
    count = int(0.25 * RATE)
    add_at(out, mul(biquad(noise(count, rng), "band", 700.0, 2.0), envelope(count, 0.01, 0.05, 0.18)), 0.03, 0.8)
    return finish(out, -3.0, 0.04)


def hatchet_swing() -> list[float]:
    rng = random.Random(914)
    count = int(0.32 * RATE)
    src = noise(count, rng)
    out = [0.0] * count
    step = 512
    for start in range(0, count, step):
        share = start / count
        chunk = biquad(src[start:start + step + 256], "band", 400.0 + 1300.0 * share, 1.4)
        for i in range(min(step, count - start)):
            out[start + i] = chunk[i]
    out = mul(out, envelope(count, 0.12, 0.04, 0.15))
    return finish(out, -10.0, 0.02)


def body_fall() -> list[float]:
    rng = random.Random(915)
    out = silence(0.8)
    count = int(0.5 * RATE)
    add_at(out, mul(biquad(noise(count, rng), "low", 260.0, 0.7), decay(count, 0.1)), 0.0, 1.0)
    add_at(out, thump(0.3, 75.0, 45.0, 0.08), 0.0, 0.9)
    add_at(out, grains(rng, 0.35, 260.0, 1400.0, 0.002, (0.1, 0.4)), 0.01, 0.6)
    add_at(out, mul(biquad(noise(count, rng), "low", 300.0, 0.7), decay(count, 0.06)), 0.2, 0.4)
    return finish(out, -3.0, 0.05)


# --------------------------------------------------------------------------------------------
# The dead
# --------------------------------------------------------------------------------------------

GROAN_FORMANTS = [(420.0, 4.0, 1.0), (880.0, 5.0, 0.55), (2300.0, 6.0, 0.18)]


def zombie_groan(seed: int, seconds: float, f0_from: float, f0_to: float) -> list[float]:
    rng = random.Random(920 + seed)
    count = int(seconds * RATE)
    body = voice(seconds, f0_from, f0_to, GROAN_FORMANTS, rng, jitter=0.07, breath=0.45, flutter=0.5)
    body = mul(body, envelope(count, 0.25, seconds - 0.7, 0.4))
    out = silence(seconds + 0.1)
    add_at(out, body, 0.02, 1.0)
    return finish(biquad(out, "low", 3200.0, 0.7), -4.0, 0.06)


def zombie_attack() -> list[float]:
    rng = random.Random(924)
    seconds = 0.8
    count = int(seconds * RATE)
    body = voice(seconds, 120.0, 175.0, [(600.0, 3.0, 1.0), (1150.0, 4.0, 0.7), (2600.0, 5.0, 0.3)], rng, jitter=0.1, breath=0.8, flutter=0.4)
    body = mul(body, envelope(count, 0.05, 0.4, 0.3))
    out = silence(0.9)
    add_at(out, body, 0.01, 1.0)
    return finish(out, -2.0, 0.05)


def bite() -> list[float]:
    rng = random.Random(925)
    out = silence(0.7)
    add_at(out, crack(rng, 0.05, 0.008, 900.0, 6000.0), 0.0, 0.7)
    add_at(out, grains(rng, 0.4, 420.0, 1700.0, 0.0018, (0.2, 0.9)), 0.02, 0.9)
    count = int(0.45 * RATE)
    add_at(out, mul(biquad(noise(count, rng), "band", 480.0, 2.2), envelope(count, 0.02, 0.12, 0.3)), 0.04, 1.0)
    add_at(out, thump(0.2, 180.0, 90.0, 0.04), 0.0, 0.5)
    return finish(out, -2.0, 0.05)


# --------------------------------------------------------------------------------------------
# The living
# --------------------------------------------------------------------------------------------

def breath(seed: int) -> list[float]:
    rng = random.Random(930 + seed)
    seconds = 0.55
    count = int(seconds * RATE)
    air = mul(biquad(noise(count, rng), "band", 1100.0 + 300.0 * seed, 0.9), envelope(count, 0.04, 0.12, 0.3))
    grunt = voice(0.3, 125.0 + 12.0 * seed, 105.0, [(520.0, 4.0, 1.0), (1500.0, 5.0, 0.4)], rng, jitter=0.05, breath=0.6, flutter=0.2)
    grunt = mul(grunt, envelope(len(grunt), 0.02, 0.08, 0.18))
    out = silence(seconds + 0.05)
    add_at(out, air, 0.0, 1.0)
    add_at(out, grunt, 0.02, 0.6)
    return finish(out, -6.0, 0.04)


def gasp(seed: int) -> list[float]:
    rng = random.Random(935 + seed)
    seconds = 0.42
    count = int(seconds * RATE)
    src = noise(count, rng)
    out = [0.0] * count
    step = 512
    for start in range(0, count, step):
        share = start / count
        chunk = biquad(src[start:start + step + 256], "band", 1200.0 + 1600.0 * share + 200.0 * seed, 1.3)
        for i in range(min(step, count - start)):
            out[start + i] = chunk[i]
    out = mul(out, envelope(count, 0.03, 0.18, 0.2))
    final = silence(seconds + 0.05)
    add_at(final, out, 0.0, 1.0)
    return finish(final, -5.0, 0.04)


def cry() -> list[float]:
    rng = random.Random(938)
    seconds = 1.2
    count = int(seconds * RATE)
    body = voice(seconds, 260.0, 210.0, [(780.0, 4.0, 1.0), (1250.0, 5.0, 0.7), (2800.0, 6.0, 0.25)], rng, jitter=0.05, breath=0.5, flutter=0.3)
    body = mul(body, envelope(count, 0.06, 0.6, 0.5))
    out = silence(seconds + 0.05)
    add_at(out, body, 0.0, 1.0)
    return finish(biquad(out, "low", 4000.0, 0.7), -5.0, 0.05)


def heartbeat() -> list[float]:
    out = silence(0.8)
    add_at(out, thump(0.2, 62.0, 45.0, 0.045), 0.0, 1.0)
    add_at(out, thump(0.2, 58.0, 42.0, 0.05), 0.17, 0.75)
    return finish(biquad(out, "low", 180.0, 0.7), -4.0, 0.05)


# --------------------------------------------------------------------------------------------
# The night
# --------------------------------------------------------------------------------------------

def wind_loop() -> list[float]:
    rng = random.Random(941)
    seconds = 9.0
    count = int((seconds + 1.0) * RATE)
    src = noise(count, rng)
    swell = wander(count, rng, 0.25)
    low = biquad(src, "low", 420.0, 0.6)
    whistle = biquad(src, "band", 900.0, 3.0)
    out = [low[i] * (0.6 + 0.4 * swell[i]) + whistle[i] * 0.25 * max(0.0, swell[i]) for i in range(count)]
    return finish_loop(looped(out, 1.0), -9.0)


def drone_loop() -> list[float]:
    rng = random.Random(942)
    seconds = 12.0
    count = int((seconds + 2.0) * RATE)
    out = [0.0] * count
    for freq, gain in ((41.2, 1.0), (55.0, 0.7), (61.7, 0.45), (82.4, 0.3)):
        part = tone(count, freq)
        for i in range(count):
            out[i] += part[i] * gain
    swell = wander(count, rng, 0.12)
    air = biquad(noise(count, rng), "low", 200.0, 0.6)
    out = [(out[i] * 0.5 + air[i] * 0.8) * (0.7 + 0.3 * swell[i]) for i in range(count)]
    return finish_loop(looped(out, 2.0), -12.0)


def door_gust() -> list[float]:
    rng = random.Random(943)
    seconds = 2.2
    count = int(seconds * RATE)
    out = mul(biquad(noise(count, rng), "low", 700.0, 0.6), envelope(count, 0.35, 0.4, 1.3))
    whistle = mul(biquad(noise(count, rng), "band", 1400.0, 4.0), envelope(count, 0.5, 0.3, 1.2))
    for i in range(count):
        out[i] += whistle[i] * 0.3
    final = silence(seconds + 0.05)
    add_at(final, out, 0.0, 1.0)
    return finish(final, -6.0, 0.05)


def step_snow(seed: int) -> list[float]:
    rng = random.Random(950 + seed)
    out = silence(0.28)
    add_at(out, grains(rng, 0.2, 500.0, 2200.0 + 300.0 * seed, 0.0012, (0.1, 0.6)), 0.0, 1.0)
    count = int(0.15 * RATE)
    add_at(out, mul(biquad(noise(count, rng), "low", 400.0, 0.7), decay(count, 0.03)), 0.0, 0.5)
    return finish(out, -14.0, 0.03)


def car_starter() -> list[float]:
    rng = random.Random(960)
    seconds = 2.0
    out = silence(seconds)
    count = int(1.5 * RATE)
    whirr = [0.0] * count
    phase = 0.0
    for i in range(count):
        share = i / count
        f = 7.0 - 2.5 * share                      # the cranks slow down: a weak battery
        phase += f / RATE
        whirr[i] = (0.5 + 0.5 * math.sin(2.0 * math.pi * phase)) ** 3
    motor = biquad(noise(count, rng), "band", 180.0, 1.5)
    hum = tone(count, 95.0, 70.0)
    body = [(motor[i] * 1.2 + hum[i] * 0.4) * whirr[i] for i in range(count)]
    body = mul(body, envelope(count, 0.05, 1.25, 0.2))
    add_at(out, body, 0.05, 1.0)
    add_at(out, crack(rng, 0.03, 0.002, 1500.0, 7000.0), 1.75, 0.6)
    return finish(out, -4.0, 0.05)


def torch_click() -> list[float]:
    rng = random.Random(970)
    out = silence(0.08)
    add_at(out, crack(rng, 0.02, 0.0015, 2000.0, 8000.0), 0.0, 1.0)
    return finish(out, -10.0, 0.01)


SOUNDS = {
    "pistol_shot": pistol_shot,
    "dry_click": dry_click,
    "mag_out": mag_out,
    "mag_in": mag_in,
    "slide_rack": slide_rack,
    "casing": casing,
    "hit_flesh": hit_flesh,
    "hit_head": hit_head,
    "hatchet_hit": hatchet_hit,
    "hatchet_swing": hatchet_swing,
    "body_fall": body_fall,
    "zombie_groan_1": lambda: zombie_groan(1, 1.6, 82.0, 68.0),
    "zombie_groan_2": lambda: zombie_groan(2, 1.2, 95.0, 110.0),
    "zombie_groan_3": lambda: zombie_groan(3, 2.0, 72.0, 64.0),
    "zombie_attack": zombie_attack,
    "bite": bite,
    "breath_1": lambda: breath(1),
    "breath_2": lambda: breath(2),
    "gasp_1": lambda: gasp(1),
    "gasp_2": lambda: gasp(2),
    "cry": cry,
    "heartbeat": heartbeat,
    "wind_loop": wind_loop,
    "drone_loop": drone_loop,
    "door_gust": door_gust,
    "step_snow_1": lambda: step_snow(1),
    "step_snow_2": lambda: step_snow(2),
    "step_snow_3": lambda: step_snow(3),
    "car_starter": car_starter,
    "torch_click": torch_click,
}
LOOPS = {"wind_loop", "drone_loop"}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", required=True, help="folder for the WAV files (normally godot/assets/sounds/finale)")
    parser.add_argument("--sheet", help="also draw the waveforms into this PNG")
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    built: dict[str, list[float]] = {}
    failed = False
    for name, make in SOUNDS.items():
        samples = make()
        built[name] = samples
        problems = bs.problems_of(samples, name in LOOPS)
        peak = max(abs(s) for s in samples)
        rms = math.sqrt(sum(s * s for s in samples) / len(samples))
        print("SOUND %s %.3f s peak %.1f dBFS rms %.1f dBFS%s" % (name, len(samples) / RATE, bs.db(peak), bs.db(rms),
                                                                ("  FAULT " + "; ".join(problems)) if problems else ""))
        if problems:
            failed = True
            continue
        bs.write_wav(os.path.join(args.out, name + ".wav"), samples)
    if args.sheet:
        bs.draw_sheet(args.sheet, built)
        print("SHEET", args.sheet)
    if failed:
        print("SOUNDS_FAIL")
        return 1
    print("SOUNDS_OK %d files" % len(built))
    return 0


if __name__ == "__main__":
    sys.exit(main())
