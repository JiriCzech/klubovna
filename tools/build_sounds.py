"""Sounds of the card game and the phone, synthesised by code (plain Python: no outside sound file, no numpy).

    python tools/build_sounds.py --out godot/assets/sounds [--sheet <file.png>]

Writes 16-bit mono WAV files at 44.1 kHz: card_slide_1..3, card_tap_1..3, card_flip, shuffle, bell,
lid_open, lid_close, for the phone phone_tap, phone_ding, phone_shutter, snake_eat, snake_crash, and
for the clubhouse door door_knock, door_open, door_close.
Every random choice uses a fixed seed, so a run writes the same bytes every time.
Each sound is checked before it is written: peak at most -1 dBFS, no DC offset, a quiet first sample
and a quiet end (no click). Prints one SOUND line per file and SOUNDS_OK <files>, or exits with 1.
With --sheet it also draws the waveform of every sound into a PNG.
"""

import argparse
import math
import os
import random
import struct
import sys
import wave

RATE = 44100


# --------------------------------------------------------------------------------------------
# Building blocks
# --------------------------------------------------------------------------------------------

def silence(seconds: float) -> list[float]:
    return [0.0] * int(round(seconds * RATE))


def noise(count: int, rng: random.Random) -> list[float]:
    return [rng.uniform(-1.0, 1.0) for _ in range(count)]


def biquad(samples: list[float], kind: str, freq: float, q: float = 0.707) -> list[float]:
    """RBJ cookbook filter: 'low', 'high' or 'band' (constant peak gain)."""
    w0 = 2.0 * math.pi * freq / RATE
    alpha = math.sin(w0) / (2.0 * q)
    cos_w0 = math.cos(w0)
    if kind == "low":
        b = [(1.0 - cos_w0) / 2.0, 1.0 - cos_w0, (1.0 - cos_w0) / 2.0]
    elif kind == "high":
        b = [(1.0 + cos_w0) / 2.0, -(1.0 + cos_w0), (1.0 + cos_w0) / 2.0]
    elif kind == "band":
        b = [alpha, 0.0, -alpha]
    else:
        raise ValueError(kind)
    a0 = 1.0 + alpha
    a1 = -2.0 * cos_w0
    a2 = 1.0 - alpha
    b0, b1, b2 = b[0] / a0, b[1] / a0, b[2] / a0
    a1, a2 = a1 / a0, a2 / a0
    out = [0.0] * len(samples)
    x1 = x2 = y1 = y2 = 0.0
    for index, x in enumerate(samples):
        y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        out[index] = y
        x2, x1 = x1, x
        y2, y1 = y1, y
    return out


def decay(count: int, tau: float, start: int = 0) -> list[float]:
    """1 until `start`, then e^(-t/tau)."""
    return [1.0 if i < start else math.exp(-(i - start) / (tau * RATE)) for i in range(count)]


def mul(a: list[float], b: list[float]) -> list[float]:
    return [x * y for x, y in zip(a, b)]


def add_at(target: list[float], sound: list[float], at_seconds: float, gain: float = 1.0) -> None:
    offset = int(round(at_seconds * RATE))
    for index, value in enumerate(sound):
        if 0 <= offset + index < len(target):
            target[offset + index] += value * gain


def tone(count: int, freq_from: float, freq_to: float | None = None, phase: float = 0.0) -> list[float]:
    """A sine whose frequency glides exponentially from `freq_from` to `freq_to` over `count` samples."""
    freq_to = freq_from if freq_to is None else freq_to
    out = [0.0] * count
    for index in range(count):
        share = index / max(count - 1, 1)
        freq = freq_from * (freq_to / freq_from) ** share
        phase += 2.0 * math.pi * freq / RATE
        out[index] = math.sin(phase)
    return out


def rise(count: int, seconds: float) -> list[float]:
    """Raised-cosine fade in over `seconds`, then 1."""
    ramp = max(int(seconds * RATE), 1)
    return [0.5 - 0.5 * math.cos(math.pi * min(i / ramp, 1.0)) for i in range(count)]


def finish(samples: list[float], peak_db: float, fade_out: float = 0.004) -> list[float]:
    """Removes DC (high pass at 25 Hz), fades the last `fade_out` seconds and scales to `peak_db`."""
    samples = biquad(samples, "high", 25.0, 0.6)
    mean = sum(samples) / len(samples)
    samples = [s - mean for s in samples]
    tail = max(int(fade_out * RATE), 1)
    for index in range(tail):
        samples[-1 - index] *= 0.5 - 0.5 * math.cos(math.pi * index / tail)
    samples[0] = 0.0
    peak = max(abs(s) for s in samples)
    gain = 10.0 ** (peak_db / 20.0) / peak if peak > 0.0 else 0.0
    return [s * gain for s in samples]


# --------------------------------------------------------------------------------------------
# The sounds
# --------------------------------------------------------------------------------------------

def card_slide(seed: int) -> list[float]:
    """A card leaves the pile or the hand: soft paper noise that swells and dies away."""
    rng = random.Random(seed)
    count = int((0.14 + rng.uniform(0.0, 0.04)) * RATE)
    raw = noise(count, rng)
    paper = biquad(raw, "band", rng.uniform(2600.0, 3600.0), 0.8)
    body = biquad(raw, "band", rng.uniform(900.0, 1300.0), 1.2)
    flutter = biquad(noise(count, rng), "low", 70.0, 0.7)
    shape = [math.sin(math.pi * min(i / (0.35 * count), 1.0) * 0.5) * math.exp(-max(i - 0.35 * count, 0) / (0.05 * RATE))
             for i in range(count)]
    out = [(p + 0.5 * b) * s * (1.0 + 2.5 * f) for p, b, s, f in zip(paper, body, shape, flutter)]
    return finish(out, -14.0)


def card_tap(seed: int) -> list[float]:
    """A card lands: a tiny click, a flap of air and a low knock of the table."""
    rng = random.Random(seed)
    count = int(0.08 * RATE)
    click = mul(biquad(noise(count, rng), "high", 3500.0), decay(count, 0.0025))
    flap = mul(biquad(noise(count, rng), "band", rng.uniform(1300.0, 1800.0), 1.0), decay(count, 0.010))
    knock = mul(tone(count, rng.uniform(190.0, 240.0), 150.0), decay(count, 0.014))
    out = [0.7 * c + 0.8 * f + 0.6 * k for c, f, k in zip(click, flap, knock)]
    return finish(mul(out, rise(count, 0.0008)), -12.0)


def card_flip() -> list[float]:
    """A card is turned over: a snap of the bent card, then its face touches down."""
    rng = random.Random(31)
    count = int(0.13 * RATE)
    out = [0.0] * count
    snap = mul(biquad(noise(count, rng), "band", 4200.0, 1.1), decay(count, 0.007))
    add_at(out, snap, 0.0, 1.0)
    touch = [0.6 * c + 0.5 * k for c, k in zip(mul(biquad(noise(count, rng), "band", 1500.0, 0.9), decay(count, 0.009)),
                                                mul(tone(count, 230.0, 160.0), decay(count, 0.012)))]
    add_at(out, touch, 0.045, 0.8)
    return finish(mul(out, rise(count, 0.0008)), -13.0)


def shuffle() -> list[float]:
    """A riffle: two halves of the deck fall into each other, faster in the middle, then a soft purr."""
    rng = random.Random(41)
    count = int(0.9 * RATE)
    out = [0.0] * count
    click_len = int(0.012 * RATE)
    at = 0.03
    clicks = 0
    while at < 0.68:
        share = at / 0.68
        interval = 0.024 - 0.013 * math.sin(math.pi * share)
        click = mul(biquad(noise(click_len, rng), "band", rng.uniform(3000.0, 5000.0), 1.4), decay(click_len, 0.0022))
        add_at(out, click, at + rng.uniform(-0.002, 0.002), rng.uniform(0.5, 1.0))
        at += interval
        clicks += 1
    bed = biquad(noise(count, rng), "band", 2200.0, 0.6)
    density = [math.sin(math.pi * min(i / (0.7 * RATE), 1.0)) ** 2 for i in range(count)]
    add_at(out, mul(bed, density), 0.0, 0.25)
    purr_len = int(0.16 * RATE)
    purr = biquad(noise(purr_len, rng), "low", 1800.0)
    purr = [p * (0.6 + 0.4 * math.sin(2.0 * math.pi * 55.0 * i / RATE)) * math.sin(math.pi * i / purr_len) for i, p in enumerate(purr)]
    add_at(out, purr, 0.70, 0.5)
    assert clicks > 30, clicks
    return finish(mul(out, rise(count, 0.002)), -10.0, 0.02)


def bell() -> list[float]:
    """A desk bell: the strike, then inharmonic partials that ring out; the main one beats slowly."""
    rng = random.Random(51)
    count = int(3.0 * RATE)
    f0 = 2240.0
    out = [0.0] * count
    partials = [(1.0, 1.0, 0.8), (1.0013, 0.35, 0.7), (2.71, 0.45, 0.3), (5.15, 0.22, 0.15), (8.4, 0.09, 0.07)]
    for ratio, amp, tau in partials:
        add_at(out, mul(tone(count, f0 * ratio, phase=rng.uniform(0.0, 6.28)), decay(count, tau)), 0.0, amp)
    strike = mul(biquad(noise(count, rng), "high", 3000.0), decay(count, 0.0015))
    add_at(out, strike, 0.0, 1.2)
    return finish(mul(out, rise(count, 0.0005)), -6.0, 0.06)


def lid_open() -> list[float]:
    """The lid is pulled off: cardboard friction that grows, then a soft pop of air."""
    rng = random.Random(61)
    count = int(0.45 * RATE)
    out = [0.0] * count
    rub_len = int(0.33 * RATE)
    raw = noise(rub_len, rng)
    rub = [0.7 * a + 0.5 * b for a, b in zip(biquad(raw, "low", 900.0), biquad(raw, "band", 320.0, 1.0))]
    stick = biquad(noise(rub_len, rng), "low", 30.0)
    swell = [(i / rub_len) ** 1.5 for i in range(rub_len)]
    add_at(out, [r * s * (1.0 + 3.0 * k) for r, s, k in zip(rub, swell, stick)], 0.0, 1.0)
    pop_len = int(0.1 * RATE)
    pop = mul(tone(pop_len, 220.0, 85.0), decay(pop_len, 0.022))
    puff = mul(biquad(noise(pop_len, rng), "low", 600.0), decay(pop_len, 0.012))
    add_at(out, [0.9 * p + 0.6 * q for p, q in zip(pop, puff)], 0.32, 1.4)
    return finish(mul(out, rise(count, 0.01)), -10.0, 0.01)


def lid_close() -> list[float]:
    """The lid goes on: a short slide, then a cardboard thump."""
    rng = random.Random(71)
    count = int(0.32 * RATE)
    out = [0.0] * count
    slide_len = int(0.12 * RATE)
    slide = biquad(noise(slide_len, rng), "low", 1200.0)
    add_at(out, [s * math.sin(math.pi * i / slide_len) for i, s in enumerate(slide)], 0.0, 0.4)
    thump_len = int(0.18 * RATE)
    thump = mul(tone(thump_len, 120.0, 80.0), decay(thump_len, 0.03))
    rumble = mul(biquad(noise(thump_len, rng), "low", 400.0), decay(thump_len, 0.02))
    tok = mul(biquad(noise(thump_len, rng), "band", 700.0, 1.5), decay(thump_len, 0.015))
    add_at(out, [0.9 * a + 0.6 * b + 0.5 * c for a, b, c in zip(thump, rumble, tok)], 0.13, 1.5)
    return finish(mul(out, rise(count, 0.005)), -8.0, 0.01)


def phone_tap() -> list[float]:
    """A finger on the glass: a tiny soft tick."""
    rng = random.Random(81)
    count = int(0.035 * RATE)
    tick = mul(biquad(noise(count, rng), "band", 2400.0, 1.4), decay(count, 0.004))
    body = mul(tone(count, 900.0, 600.0), decay(count, 0.006))
    return finish([0.8 * a + 0.4 * b for a, b in zip(tick, body)], -18.0, 0.005)


def chime_note(count: int, freq: float, phase: float) -> list[float]:
    """A soft electric-piano-like note: the fundamental, a quiet octave and a slow decay."""
    base = tone(count, freq, phase=phase)
    octave = tone(count, freq * 2.0, phase=phase * 2.0)
    ring = decay(count, 0.18)
    return [(0.8 * a + 0.2 * b) * r for a, b, r in zip(base, octave, ring)]


def phone_ding() -> list[float]:
    """A new message: two short notes going up a fifth."""
    count = int(0.6 * RATE)
    out = [0.0] * count
    note = int(0.45 * RATE)
    add_at(out, mul(chime_note(note, 1318.5, 0.3), rise(note, 0.003)), 0.0, 0.8)
    add_at(out, mul(chime_note(note, 1975.5, 1.1), rise(note, 0.003)), 0.11, 1.0)
    return finish(out, -11.0, 0.05)


def phone_shutter() -> list[float]:
    """The camera: a quick mechanical double click."""
    rng = random.Random(91)
    count = int(0.2 * RATE)
    out = [0.0] * count
    click_len = int(0.05 * RATE)
    for at, gain, freq in [(0.0, 1.0, 3200.0), (0.075, 0.8, 2600.0)]:
        snap = mul(biquad(noise(click_len, rng), "band", freq, 1.2), decay(click_len, 0.006))
        clack = mul(tone(click_len, 520.0, 380.0), decay(click_len, 0.01))
        add_at(out, [0.9 * a + 0.35 * b for a, b in zip(snap, clack)], at, gain)
    return finish(mul(out, rise(count, 0.0005)), -9.0, 0.01)


def snake_eat() -> list[float]:
    """The snake eats: a short rising blip."""
    count = int(0.09 * RATE)
    blip = tone(count, 520.0, 1040.0)
    edge = tone(count, 1560.0, 3120.0)
    shape = mul(rise(count, 0.004), decay(count, 0.05))
    return finish([(0.8 * a + 0.2 * b) * s for a, b, s in zip(blip, edge, shape)], -15.0, 0.01)


def snake_crash() -> list[float]:
    """The snake hits a wall: a falling buzz."""
    rng = random.Random(101)
    count = int(0.38 * RATE)
    buzz = tone(count, 330.0, 70.0)
    grit = biquad(noise(count, rng), "low", 1500.0)
    square = [math.copysign(min(abs(b) * 3.0, 1.0), b) for b in buzz]
    shape = mul(rise(count, 0.003), decay(count, 0.12))
    return finish([(0.7 * q + 0.25 * g) * s for q, g, s in zip(square, grit, shape)], -13.0, 0.02)


def wood_knock(rng: random.Random, low: float) -> list[float]:
    """One knuckle on a wooden door: a short dull thump with the board's low ring."""
    count = int(0.16 * RATE)
    hit = mul(biquad(noise(count, rng), "band", rng.uniform(420.0, 560.0), 1.4), decay(count, 0.012))
    board = mul(tone(count, low * rng.uniform(0.97, 1.03), low * 0.92), decay(count, 0.045))
    tick = mul(biquad(noise(count, rng), "high", 2500.0), decay(count, 0.002))
    return mul([0.9 * h + 0.8 * b + 0.15 * t for h, b, t in zip(hit, board, tick)], rise(count, 0.0006))


def door_knock() -> list[float]:
    """Somebody knocks on the clubhouse door: three knocks, the last a little later."""
    rng = random.Random(111)
    out = silence(0.82)
    for at, gain in ((0.0, 0.9), (0.19, 1.0), (0.45, 0.85)):
        add_at(out, wood_knock(rng, 128.0), at + rng.uniform(-0.01, 0.01), gain)
    return finish(out, -6.0, 0.02)


def door_open() -> list[float]:
    """The door opens: the latch clicks, then the hinges creak a little."""
    rng = random.Random(121)
    count = int(0.95 * RATE)
    out = [0.0] * count
    latch_len = int(0.06 * RATE)
    latch = mul(biquad(noise(latch_len, rng), "band", 2200.0, 2.0), decay(latch_len, 0.006))
    add_at(out, [l + 0.6 * k for l, k in zip(latch, mul(tone(latch_len, 900.0, 700.0), decay(latch_len, 0.008)))], 0.0, 0.8)
    creak_len = int(0.7 * RATE)
    base = tone(creak_len, 310.0, 420.0)
    rasp = [math.copysign(min(abs(b) * 2.2, 1.0), b) for b in base]
    stick = biquad(noise(creak_len, rng), "low", 18.0)
    creak = biquad([r * (1.0 + 6.0 * s) for r, s in zip(rasp, stick)], "band", 900.0, 1.1)
    shape = [math.sin(math.pi * i / creak_len) ** 1.5 for i in range(creak_len)]
    add_at(out, mul(creak, shape), 0.12, 0.35)
    return finish(mul(out, rise(count, 0.0008)), -12.0, 0.02)


def door_close() -> list[float]:
    """The door closes: a soft wooden thud and the latch."""
    rng = random.Random(131)
    count = int(0.42 * RATE)
    thud = mul(tone(count, 105.0, 70.0), decay(count, 0.07))
    rumble = mul(biquad(noise(count, rng), "low", 350.0), decay(count, 0.04))
    board = mul(biquad(noise(count, rng), "band", 520.0, 1.5), decay(count, 0.02))
    out = [0.9 * a + 0.7 * b + 0.4 * c for a, b, c in zip(thud, rumble, board)]
    latch_len = int(0.05 * RATE)
    add_at(out, mul(biquad(noise(latch_len, rng), "band", 2400.0, 2.0), decay(latch_len, 0.005)), 0.035, 0.5)
    return finish(mul(out, rise(count, 0.0008)), -7.0, 0.02)


SOUNDS = {
    "card_slide_1": lambda: card_slide(11),
    "card_slide_2": lambda: card_slide(12),
    "card_slide_3": lambda: card_slide(13),
    "card_tap_1": lambda: card_tap(21),
    "card_tap_2": lambda: card_tap(22),
    "card_tap_3": lambda: card_tap(23),
    "card_flip": card_flip,
    "shuffle": shuffle,
    "bell": bell,
    "lid_open": lid_open,
    "lid_close": lid_close,
    "phone_tap": phone_tap,
    "phone_ding": phone_ding,
    "phone_shutter": phone_shutter,
    "snake_eat": snake_eat,
    "snake_crash": snake_crash,
    "door_knock": door_knock,
    "door_open": door_open,
    "door_close": door_close,
}


# --------------------------------------------------------------------------------------------
# Checks, files, sheet
# --------------------------------------------------------------------------------------------

def db(value: float) -> float:
    return 20.0 * math.log10(value) if value > 0.0 else -200.0


def problems_of(samples: list[float]) -> list[str]:
    out = []
    peak = max(abs(s) for s in samples)
    if db(peak) > -1.0:
        out.append("peak %.1f dBFS is above -1" % db(peak))
    mean = sum(samples) / len(samples)
    if abs(mean) > 0.001:
        out.append("DC offset %.4f" % mean)
    if abs(samples[0]) > 0.0005:
        out.append("first sample %.4f is not quiet" % samples[0])
    end = samples[-int(0.002 * RATE):]
    end_rms = math.sqrt(sum(s * s for s in end) / len(end))
    if db(end_rms) > -50.0:
        out.append("the last 2 ms are at %.1f dBFS, not quiet" % db(end_rms))
    return out


def write_wav(path: str, samples: list[float]) -> None:
    frames = b"".join(struct.pack("<h", max(-32767, min(32767, int(round(s * 32767.0))))) for s in samples)
    with wave.open(path, "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(frames)


def draw_sheet(path: str, built: dict[str, list[float]]) -> None:
    from PIL import Image, ImageDraw
    width, row = 1200, 110
    image = Image.new("RGB", (width, row * len(built)), (243, 241, 234))
    draw = ImageDraw.Draw(image)
    longest = max(len(s) for s in built.values())
    for index, (name, samples) in enumerate(built.items()):
        top = index * row
        middle = top + row // 2 + 6
        draw.line([(0, top), (width, top)], fill=(200, 196, 186))
        draw.text((6, top + 4), "%s  %.2f s" % (name, len(samples) / RATE), fill=(30, 60, 71))
        per_px = longest / width
        for x in range(width):
            chunk = samples[int(x * per_px):int((x + 1) * per_px)]
            if not chunk:
                break
            low, high = min(chunk), max(chunk)
            draw.line([(x, middle - high * 44), (x, middle - low * 44)], fill=(38, 85, 100))
    image.save(path)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", required=True, help="folder for the WAV files (normally godot/assets/sounds)")
    parser.add_argument("--sheet", help="also draw the waveforms into this PNG")
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)
    built: dict[str, list[float]] = {}
    failed = False
    for name, make in SOUNDS.items():
        samples = make()
        built[name] = samples
        problems = problems_of(samples)
        peak = max(abs(s) for s in samples)
        rms = math.sqrt(sum(s * s for s in samples) / len(samples))
        print("SOUND %s %.3f s peak %.1f dBFS rms %.1f dBFS%s" % (name, len(samples) / RATE, db(peak), db(rms),
                                                                ("  FAULT " + "; ".join(problems)) if problems else ""))
        if problems:
            failed = True
            continue
        write_wav(os.path.join(args.out, name + ".wav"), samples)
    if args.sheet:
        draw_sheet(args.sheet, built)
        print("SHEET", args.sheet)
    if failed:
        print("SOUNDS_FAIL")
        return 1
    print("SOUNDS_OK %d files" % len(built))
    return 0


if __name__ == "__main__":
    sys.exit(main())
