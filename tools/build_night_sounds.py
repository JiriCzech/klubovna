"""Sounds of the night's boarding, synthesised by code (plain Python, the building blocks of `build_sounds.py`).

    python tools/build_night_sounds.py --out godot/assets/sounds/night

Writes 16-bit mono WAV files at 44.1 kHz: a board put against the window (board_place), hammer blows on a nail
(hammer_blow_1..2), the blow that drives the nail home (nail_home), a loose board pushed from outside
(board_rattle) and a window pane breaking in (glass_break).
Every random choice uses a fixed seed: a run writes the same bytes every time. Each sound passes the checks of
`build_sounds.py` or the run exits with 1. Prints one SOUND line per file and SOUNDS_OK <files>.
"""

import argparse
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_sounds as bs  # noqa: E402
from build_sounds import RATE, add_at, biquad, decay, finish, mul, noise, silence, tone  # noqa: E402
from build_finale_sounds import crack, thump  # noqa: E402


def ring(freqs: list[tuple[float, float]], seconds: float, tau: float) -> list[float]:
    """A few decaying partials: (frequency, gain)."""
    count = int(seconds * RATE)
    out = [0.0] * count
    for freq, gain in freqs:
        part = mul(tone(count, freq), decay(count, tau))
        for i in range(count):
            out[i] += part[i] * gain
    return out


def board_place() -> list[float]:
    rng = random.Random(1201)
    out = silence(0.4)
    add_at(out, thump(0.2, 210.0, 130.0, 0.04), 0.0, 0.9)
    add_at(out, crack(rng, 0.08, 0.012, 300.0, 2600.0), 0.0, 0.7)
    add_at(out, thump(0.15, 260.0, 170.0, 0.03), 0.07, 0.45)       # the other end lands
    add_at(out, crack(rng, 0.05, 0.008, 400.0, 3000.0), 0.07, 0.35)
    return finish(out, -6.0, 0.03)


def hammer_blow(seed: int, pitch: float) -> list[float]:
    """Steel on a nail head over a board: a hard tick, the board's knock and a short ring of the nail."""
    rng = random.Random(seed)
    out = silence(0.45)
    add_at(out, crack(rng, 0.03, 0.003, 2200.0, 11000.0), 0.0, 0.9)
    add_at(out, thump(0.22, 330.0 * pitch, 190.0 * pitch, 0.035), 0.0, 1.0)
    add_at(out, crack(rng, 0.12, 0.02, 250.0, 2400.0), 0.002, 0.7)
    add_at(out, ring([(3100.0 * pitch, 1.0), (4700.0 * pitch, 0.5), (6900.0 * pitch, 0.25)], 0.2, 0.022), 0.0, 0.28)
    return finish(out, -3.0, 0.03)


def nail_home() -> list[float]:
    """The last blow: the head meets the wood, lower and duller, no ring."""
    rng = random.Random(1213)
    out = silence(0.45)
    add_at(out, crack(rng, 0.03, 0.004, 1500.0, 7000.0), 0.0, 0.6)
    add_at(out, thump(0.26, 230.0, 120.0, 0.05), 0.0, 1.0)
    add_at(out, crack(rng, 0.16, 0.03, 150.0, 1600.0), 0.002, 0.8)
    return finish(out, -3.0, 0.03)


def board_rattle() -> list[float]:
    """Hands push a loose board from outside: a few uneven wooden knocks against the frame."""
    rng = random.Random(1217)
    out = silence(0.7)
    at = 0.0
    for gain in (0.9, 0.5, 0.75, 0.35):
        add_at(out, thump(0.14, rng.uniform(170.0, 230.0), rng.uniform(110.0, 140.0), 0.03), at, gain)
        add_at(out, crack(rng, 0.06, 0.012, 250.0, 2200.0), at, gain * 0.6)
        at += rng.uniform(0.07, 0.15)
    return finish(out, -7.0, 0.04)


def glass_break() -> list[float]:
    """A pane smashed in: the hit, a bright burst, then shards ringing down onto the floor."""
    rng = random.Random(1223)
    out = silence(1.5)
    add_at(out, thump(0.2, 180.0, 90.0, 0.04), 0.0, 0.7)
    add_at(out, crack(rng, 0.25, 0.05, 2500.0, 14000.0), 0.0, 1.0)
    add_at(out, crack(rng, 0.5, 0.14, 4000.0, 15000.0), 0.02, 0.5)
    t = 0.03
    while t < 1.15:
        freq = rng.uniform(2600.0, 9000.0)
        gain = rng.uniform(0.10, 0.42) * math.exp(-t / 0.55)
        add_at(out, ring([(freq, 1.0), (freq * rng.uniform(1.4, 1.9), 0.5)], 0.12, rng.uniform(0.008, 0.025)), t, gain)
        t += rng.expovariate(38.0)
    return finish(out, -2.0, 0.08)


SOUNDS = {
    "board_place": board_place,
    "hammer_blow_1": lambda: hammer_blow(1205, 1.0),
    "hammer_blow_2": lambda: hammer_blow(1209, 1.09),
    "nail_home": nail_home,
    "board_rattle": board_rattle,
    "glass_break": glass_break,
}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", required=True, help="folder for the WAV files (normally godot/assets/sounds/night)")
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    failed = False
    for name, make in SOUNDS.items():
        samples = make()
        problems = bs.problems_of(samples, False)
        peak = max(abs(s) for s in samples)
        rms = math.sqrt(sum(s * s for s in samples) / len(samples))
        print("SOUND %s %.3f s peak %.1f dBFS rms %.1f dBFS%s" % (name, len(samples) / RATE, bs.db(peak), bs.db(rms),
                                                                ("  FAULT " + "; ".join(problems)) if problems else ""))
        if problems:
            failed = True
            continue
        bs.write_wav(os.path.join(args.out, name + ".wav"), samples)
    if failed:
        print("SOUNDS_FAIL")
        return 1
    print("SOUNDS_OK %d files" % len(SOUNDS))
    return 0


if __name__ == "__main__":
    sys.exit(main())
