"""Sounds of the card game, the phone, the door, the arcade, the PC, the room's switches and the gramophone, synthesised by code (plain Python: no outside sound file, no numpy).

    python tools/build_sounds.py --out godot/assets/sounds [--sheet <file.png>]

Writes 16-bit mono WAV files at 44.1 kHz: card_slide_1..3, card_tap_1..3, card_flip, shuffle, bell,
lid_open, lid_close, for the phone phone_tap, phone_ding, phone_shutter, snake_eat, snake_crash, and
for the clubhouse door door_knock, door_open, door_close, for the arcade arcade_start, arcade_shot,
arcade_split, arcade_melt, arcade_log, arcade_lost, arcade_over, arcade_record, arcade_blip, arcade_saved,
for the old PC pc_power, pc_off, pc_fan (a loop), pc_hdd, pc_chime, pc_click, pc_error, pc_bsod, for the room
light_switch, drawer_open, drawer_close, plug_out, plug_in, pull_cord, neon_on, and for the gramophone tt_button,
tt_motor (a loop), tt_needle_drop, tt_needle_lift, tt_scratch, tt_crackle (a loop), tt_runout_click, tt_arm_return,
tt_lid, sleeve_slide, record_place, record_flip.
Every random choice uses a fixed seed, so a run writes the same bytes every time.
Each sound is checked before it is written: peak at most -1 dBFS, no DC offset, a quiet first sample
and a quiet end (no click); a loop (LOOPS) instead needs an end that meets its start. Prints one SOUND line per file and SOUNDS_OK <files>, or exits with 1.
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


def finish_loop(samples: list[float], peak_db: float) -> list[float]:
    """For a looping sound: removes DC and scales to `peak_db`, without fades (the end meets the start)."""
    mean = sum(samples) / len(samples)
    samples = [s - mean for s in samples]
    peak = max(abs(s) for s in samples)
    return [s * 10.0 ** (peak_db / 20.0) / peak for s in samples]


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


# --------------------------------------------------------------------------------------------
# The arcade (chip sounds of the game "Vesmírná hlídka") and the old PC
# --------------------------------------------------------------------------------------------

def hz(midi: int) -> float:
    return 440.0 * 2.0 ** ((midi - 69) / 12.0)


def square(count: int, freq_from: float, freq_to: float | None = None, duty: float = 0.5, vibrato: float = 0.0) -> list[float]:
    """A pulse wave gliding exponentially from `freq_from` to `freq_to`; `vibrato` wobbles it at 12 Hz."""
    freq_to = freq_from if freq_to is None else freq_to
    out = [0.0] * count
    phase = 0.0
    for index in range(count):
        share = index / max(count - 1, 1)
        freq = freq_from * (freq_to / freq_from) ** share * (1.0 + vibrato * math.sin(2.0 * math.pi * 12.0 * index / RATE))
        phase = (phase + freq / RATE) % 1.0
        out[index] = 1.0 if phase < duty else -1.0
    return out


def chip(seconds: float, freq_from: float, freq_to: float | None = None, duty: float = 0.5, tau: float | None = None,
         vibrato: float = 0.0) -> list[float]:
    """One chip note: a softened pulse wave with a quick attack, an optional decay and a 12 ms release."""
    count = int(seconds * RATE)
    shape = rise(count, 0.002)
    if tau:
        shape = mul(shape, decay(count, tau))
    release = min(int(0.012 * RATE), count)
    for index in range(release):
        shape[-1 - index] *= index / release
    return mul(biquad(square(count, freq_from, freq_to, duty, vibrato), "low", 5200.0), shape)


def chip_tune(notes: list[tuple[float, float, int, float]], total: float) -> list[float]:
    """Notes as (start s, length s, MIDI note, duty)."""
    out = silence(total)
    for at, seconds, midi, duty in notes:
        add_at(out, chip(seconds, hz(midi), duty=duty, tau=seconds * 0.9), at)
    return out


def arcade_start() -> list[float]:
    """A game starts: a quick rising arpeggio."""
    notes = [(0.0, 0.08, 72, 0.5), (0.07, 0.08, 76, 0.5), (0.14, 0.08, 79, 0.5), (0.21, 0.30, 84, 0.25)]
    return finish(chip_tune(notes, 0.56), -12.0, 0.02)


def arcade_shot() -> list[float]:
    """The spark shoots: a short falling pew."""
    return finish(chip(0.085, 1500.0, 620.0, 0.25, 0.04), -17.0, 0.006)


def arcade_split() -> list[float]:
    """A snowflake breaks: a crunch and a falling blip."""
    rng = random.Random(201)
    count = int(0.16 * RATE)
    crunch = mul(biquad(noise(count, rng), "band", 2600.0, 0.8), decay(count, 0.03))
    blip = chip(0.16, 900.0, 300.0, 0.5, 0.05)
    return finish(mul([0.8 * c + 0.5 * b for c, b in zip(crunch, blip)], rise(count, 0.001)), -14.0, 0.01)


def arcade_melt() -> list[float]:
    """A small flake or an icicle melts: a high sparkle."""
    count = int(0.12 * RATE)
    sparkle = chip(0.12, 2000.0, 2700.0, 0.125, 0.035)
    ring = mul(tone(count, 3600.0), mul(decay(count, 0.03), rise(count, 0.002)))
    return finish([0.7 * s + 0.3 * r for s, r in zip(sparkle, ring)], -18.0, 0.01)


def arcade_log() -> list[float]:
    """A log is caught: two happy notes."""
    return finish(chip_tune([(0.0, 0.09, 79, 0.5), (0.08, 0.2, 86, 0.5)], 0.3), -12.0, 0.015)


def arcade_lost() -> list[float]:
    """The spark loses a flame: a wobbling fall."""
    return finish(chip(0.7, 640.0, 110.0, 0.5, 0.35, vibrato=0.06), -11.0, 0.02)


def arcade_over() -> list[float]:
    """Game over: four slow notes going down."""
    notes = [(0.0, 0.22, 67, 0.5), (0.25, 0.22, 65, 0.5), (0.5, 0.22, 63, 0.5), (0.75, 0.6, 60, 0.5)]
    return finish(chip_tune(notes, 1.42), -12.0, 0.03)


def arcade_record() -> list[float]:
    """A new best score: a short fanfare."""
    notes = [(0.0, 0.08, 72, 0.5), (0.08, 0.08, 76, 0.5), (0.16, 0.08, 79, 0.5), (0.24, 0.12, 84, 0.5),
             (0.36, 0.08, 79, 0.25), (0.44, 0.42, 84, 0.25)]
    return finish(chip_tune(notes, 0.92), -11.0, 0.03)


def arcade_blip() -> list[float]:
    """A letter of the name changes: a tiny blip."""
    return finish(chip(0.05, 990.0, None, 0.5, 0.03), -18.0, 0.006)


def arcade_saved() -> list[float]:
    """The name is saved: two notes going up a fifth."""
    return finish(chip_tune([(0.0, 0.1, 84, 0.5), (0.1, 0.26, 91, 0.5)], 0.4), -12.0, 0.02)


def switch_click(rng: random.Random) -> list[float]:
    """A chunky power switch."""
    count = int(0.05 * RATE)
    snap = mul(biquad(noise(count, rng), "band", 3200.0, 1.5), decay(count, 0.004))
    body = mul(tone(count, 620.0, 300.0), decay(count, 0.01))
    return mul([0.9 * s + 0.5 * b for s, b in zip(snap, body)], rise(count, 0.0005))


def pc_power() -> list[float]:
    """The PC is switched on: the switch, then the fan and the disk spin up (the fan's loop takes over)."""
    rng = random.Random(211)
    count = int(1.8 * RATE)
    out = [0.0] * count
    add_at(out, switch_click(rng), 0.0, 0.9)
    spin = int(1.7 * RATE)
    motor = tone(spin, 35.0, 120.0)
    whine = tone(spin, 380.0, 1700.0)
    air = biquad(biquad(noise(spin, rng), "low", 1100.0), "high", 120.0)
    grow = [min(i / (0.9 * RATE), 1.0) for i in range(spin)]
    fade = [1.0 if i < spin - int(0.5 * RATE) else (spin - i) / (0.5 * RATE) for i in range(spin)]
    spin_up = [(0.55 * m + 0.05 * w + 0.5 * a) * g * f for m, w, a, g, f in zip(motor, whine, air, grow, fade)]
    add_at(out, mul(spin_up, rise(spin, 0.05)), 0.06, 0.8)
    return finish(out, -11.0, 0.05)


def pc_off() -> list[float]:
    """The PC goes off: the switch, then the fan and the disk wind down."""
    rng = random.Random(221)
    count = int(1.4 * RATE)
    out = [0.0] * count
    add_at(out, switch_click(rng), 0.0, 0.9)
    down = int(1.3 * RATE)
    motor = tone(down, 120.0, 30.0)
    whine = tone(down, 1700.0, 300.0)
    air = biquad(biquad(noise(down, rng), "low", 900.0), "high", 120.0)
    shape = mul(rise(down, 0.02), decay(down, 0.35))
    add_at(out, [(0.5 * m + 0.05 * w + 0.45 * a) * s for m, w, a, s in zip(motor, whine, air, shape)], 0.03, 0.8)
    return finish(out, -12.0, 0.05)


def loop_filter(samples: list[float], kind: str, freq: float, q: float = 0.707) -> list[float]:
    """A filter for a looping sound: it runs over two copies and keeps the second, so the end meets the start."""
    return biquad(samples + samples, kind, freq, q)[len(samples):]


def pc_fan() -> list[float]:
    """The fan and the power supply humming (loops seamlessly: whole cycles in 2 s, filters run around)."""
    rng = random.Random(231)
    seconds = 2.0
    count = int(seconds * RATE)
    air = loop_filter(loop_filter(noise(count, rng), "low", 900.0), "high", 90.0)
    out = [0.0] * count
    for index in range(count):
        t = index / RATE
        hum = 0.5 * math.sin(2.0 * math.pi * 60.0 * t) + 0.25 * math.sin(2.0 * math.pi * 120.0 * t) + 0.1 * math.sin(2.0 * math.pi * 180.0 * t)
        whir = 0.08 * math.sin(2.0 * math.pi * 236.0 * t) * (1.0 + 0.3 * math.sin(2.0 * math.pi * 0.5 * t))
        out[index] = 0.35 * hum + whir + 0.9 * air[index]
    return finish_loop(out, -14.0)


def pc_hdd() -> list[float]:
    """The disk works: quick irregular seek clicks over a soft whir."""
    rng = random.Random(241)
    count = int(0.56 * RATE)
    out = mul(biquad(noise(count, rng), "band", 1800.0, 0.9), [0.06] * count)
    click_len = int(0.02 * RATE)
    at = 0.01
    while at < 0.5:
        tick = mul(biquad(noise(click_len, rng), "band", rng.uniform(3600.0, 4600.0), 2.0), decay(click_len, 0.003))
        knock = mul(tone(click_len, 1700.0, 1300.0), decay(click_len, 0.004))
        add_at(out, mul([t + 0.4 * k for t, k in zip(tick, knock)], rise(click_len, 0.0005)), at, rng.uniform(0.5, 1.0))
        at += rng.uniform(0.03, 0.09)
    return finish(mul(out, rise(count, 0.01)), -17.0, 0.04)


def soft_bell(seconds: float, freq: float, tau: float, attack: float) -> list[float]:
    """A soft bell-pad note: the fundamental, a quiet octave and fifth above, slow attack and decay."""
    count = int(seconds * RATE)
    base = tone(count, freq)
    octave = tone(count, freq * 2.0, phase=0.7)
    twelfth = tone(count, freq * 3.0, phase=1.9)
    shape = mul(rise(count, attack), decay(count, tau))
    return [(0.75 * a + 0.18 * b + 0.07 * c) * s for a, b, c, s in zip(base, octave, twelfth, shape)]


def pc_chime() -> list[float]:
    """The system is up: a rising four-note figure, then a warm chord that swells and fades (our own melody)."""
    out = silence(3.3)
    for at, midi in ((0.0, 67), (0.2, 74), (0.4, 79), (0.6, 83)):
        add_at(out, soft_bell(0.9, hz(midi), 0.35, 0.01), at, 0.55)
    for midi in (55, 67, 71, 74, 78):
        add_at(out, soft_bell(2.4, hz(midi), 0.9, 0.35), 0.85, 0.32)
    return finish(out, -10.0, 0.2)


def pc_click() -> list[float]:
    """The mouse button: a tiny plastic tick."""
    rng = random.Random(251)
    count = int(0.03 * RATE)
    tick = mul(biquad(noise(count, rng), "band", 3000.0, 1.6), decay(count, 0.002))
    body = mul(tone(count, 1200.0, 800.0), decay(count, 0.004))
    return finish(mul([0.8 * t + 0.4 * b for t, b in zip(tick, body)], rise(count, 0.0004)), -18.0, 0.005)


def pc_error() -> list[float]:
    """The page cannot be shown: two notes going down."""
    out = silence(0.6)
    add_at(out, soft_bell(0.4, hz(81), 0.16, 0.004), 0.0, 0.9)
    add_at(out, soft_bell(0.45, hz(76), 0.18, 0.004), 0.12, 1.0)
    return finish(out, -11.0, 0.05)


def pc_bsod() -> list[float]:
    """The crash: the PC speaker beeps once."""
    return finish(chip(0.45, 760.0, None, 0.5, None), -15.0, 0.02)


# The room: switches, drawers, plugs, the neon ----------------------------------------------------

def plastic_click(rng: random.Random, freq: float, tau: float = 0.003) -> list[float]:
    """A small plastic click: a bright snap over a short knock."""
    count = int(0.04 * RATE)
    snap = mul(biquad(noise(count, rng), "band", freq, 1.8), decay(count, tau))
    knock = mul(tone(count, freq * 0.28, freq * 0.18), decay(count, tau * 2.5))
    return mul([0.9 * s + 0.35 * k for s, k in zip(snap, knock)], rise(count, 0.0004))


def light_switch() -> list[float]:
    """A wall rocker switch flips: a click and its spring."""
    rng = random.Random(301)
    out = silence(0.08)
    add_at(out, plastic_click(rng, 2600.0, 0.004), 0.0, 1.0)
    add_at(out, plastic_click(rng, 4200.0, 0.002), 0.012, 0.35)
    return finish(out, -10.0, 0.01)


def wood_slide(rng: random.Random, seconds: float, freq_from: float, freq_to: float) -> list[float]:
    """Wood rubbing on wood: band noise whose pitch glides, with a little judder."""
    count = int(seconds * RATE)
    rub = biquad(noise(count, rng), "band", math.sqrt(freq_from * freq_to), 0.8)
    rub = biquad(rub, "low", max(freq_from, freq_to) * 1.6)
    judder = [0.65 + 0.35 * math.sin(2.0 * math.pi * (17.0 + 6.0 * i / count) * i / RATE) for i in range(count)]
    shape = [math.sin(math.pi * min(i / count, 1.0)) ** 0.6 for i in range(count)]
    return [r * j * s for r, j, s in zip(rub, judder, shape)]


def drawer_open() -> list[float]:
    """A drawer of the chest slides out, the things inside shift."""
    rng = random.Random(311)
    out = silence(0.55)
    add_at(out, wood_slide(rng, 0.42, 380.0, 520.0), 0.02, 1.0)
    add_at(out, wood_knock(rng, 160.0), 0.44, 0.35)
    return finish(out, -12.0, 0.04)


def drawer_close() -> list[float]:
    """A drawer slides in and bumps shut."""
    rng = random.Random(321)
    out = silence(0.5)
    add_at(out, wood_slide(rng, 0.30, 520.0, 360.0), 0.0, 0.9)
    add_at(out, wood_knock(rng, 120.0), 0.30, 1.0)
    return finish(out, -10.0, 0.05)


def plug_out() -> list[float]:
    """A plug pulled out of its socket: a scrape and a pop of the contacts."""
    rng = random.Random(331)
    out = silence(0.22)
    count = int(0.07 * RATE)
    scrape = mul(biquad(noise(count, rng), "band", 2400.0, 1.2), [math.sin(math.pi * i / count) for i in range(count)])
    add_at(out, scrape, 0.0, 0.5)
    add_at(out, plastic_click(rng, 1800.0, 0.005), 0.07, 1.0)
    return finish(out, -12.0, 0.02)


def plug_in() -> list[float]:
    """A plug pushed into its socket: a scrape and a firm click."""
    rng = random.Random(341)
    out = silence(0.2)
    count = int(0.06 * RATE)
    scrape = mul(biquad(noise(count, rng), "band", 2000.0, 1.2), [math.sin(math.pi * i / count) for i in range(count)])
    add_at(out, scrape, 0.0, 0.45)
    add_at(out, plastic_click(rng, 2200.0, 0.006), 0.06, 1.0)
    return finish(out, -11.0, 0.02)


def pull_cord() -> list[float]:
    """The floor lamp's pull switch: the cord's tug and the switch's click inside the lamp."""
    rng = random.Random(351)
    out = silence(0.12)
    add_at(out, plastic_click(rng, 3000.0, 0.003), 0.0, 0.5)
    add_at(out, plastic_click(rng, 2100.0, 0.005), 0.035, 1.0)
    return finish(out, -12.0, 0.02)


def neon_on() -> list[float]:
    """The neon sign comes on: the starter ticks, the tube pings and buzzes, then settles quiet."""
    rng = random.Random(361)
    count = int(0.9 * RATE)
    out = [0.0] * count
    for at in (0.0, 0.07, 0.21, 0.28):
        add_at(out, plastic_click(rng, 3600.0, 0.002), at, 0.6)
    buzz = [0.0] * count
    for index in range(count):
        t = index / RATE
        buzz[index] = 0.5 * math.sin(2.0 * math.pi * 100.0 * t) + 0.3 * math.sin(2.0 * math.pi * 200.0 * t) + 0.15 * math.sin(2.0 * math.pi * 300.0 * t)
    gate = [1.0 if 0.30 * RATE < i else (0.6 if (i // int(0.035 * RATE)) % 2 else 0.0) for i in range(count)]
    shape = mul(decay(count, 0.25, int(0.35 * RATE)), rise(count, 0.01))
    add_at(out, [b * g * s for b, g, s in zip(buzz, gate, shape)], 0.0, 0.25)
    ping = mul(tone(int(0.4 * RATE), 5200.0, 4800.0), decay(int(0.4 * RATE), 0.08))
    add_at(out, ping, 0.30, 0.08)
    return finish(out, -14.0, 0.06)


# The gramophone ----------------------------------------------------------------------------------

def tt_button() -> list[float]:
    """The turntable's start button or speed switch: a short, solid click."""
    rng = random.Random(401)
    out = silence(0.07)
    add_at(out, plastic_click(rng, 2000.0, 0.004), 0.0, 1.0)
    add_at(out, plastic_click(rng, 3200.0, 0.002), 0.018, 0.4)
    return finish(out, -12.0, 0.01)


def tt_motor() -> list[float]:
    """The motor and belt while the platter turns (a quiet loop: whole cycles in 2 s, filters run around)."""
    rng = random.Random(411)
    seconds = 2.0
    count = int(seconds * RATE)
    air = loop_filter(loop_filter(noise(count, rng), "band", 420.0, 0.7), "low", 900.0)
    out = [0.0] * count
    for index in range(count):
        t = index / RATE
        hum = 0.5 * math.sin(2.0 * math.pi * 50.0 * t) + 0.3 * math.sin(2.0 * math.pi * 100.0 * t)
        belt = 0.25 * math.sin(2.0 * math.pi * 0.5 * t) + 1.0
        out[index] = 0.3 * hum + 0.7 * air[index] * belt
    return finish_loop(out, -24.0)


def tt_needle_drop() -> list[float]:
    """The needle touches the record: a soft thump through the speaker and a burst of surface noise."""
    rng = random.Random(421)
    count = int(0.45 * RATE)
    out = [0.0] * count
    thump = mul(tone(int(0.12 * RATE), 90.0, 45.0), decay(int(0.12 * RATE), 0.03))
    add_at(out, mul(thump, rise(len(thump), 0.002)), 0.0, 1.0)
    hiss = mul(biquad(noise(count, rng), "band", 2600.0, 0.6), decay(count, 0.12))
    add_at(out, hiss, 0.0, 0.25)
    for _ in range(9):
        pop = mul(biquad(noise(int(0.004 * RATE), rng), "high", 1500.0), decay(int(0.004 * RATE), 0.0007))
        add_at(out, pop, rng.uniform(0.01, 0.35), rng.uniform(0.3, 0.8))
    return finish(out, -10.0, 0.05)


def tt_needle_lift() -> list[float]:
    """The needle leaves the record (or the arm settles on its rest): a small soft pop."""
    rng = random.Random(431)
    count = int(0.12 * RATE)
    pop = mul(tone(count, 140.0, 70.0), decay(count, 0.012))
    tick = mul(biquad(noise(count, rng), "band", 2200.0, 1.0), decay(count, 0.004))
    return finish(mul([0.8 * p + 0.3 * t for p, t in zip(pop, tick)], rise(count, 0.001)), -16.0, 0.03)


def tt_scratch() -> list[float]:
    """The arm is dragged across a playing record: a rough zip."""
    rng = random.Random(441)
    count = int(0.32 * RATE)
    zip_ = [0.0] * count
    raw = noise(count, rng)
    for index in range(count):
        share = index / count
        zip_[index] = raw[index] * (0.6 + 0.4 * math.sin(2.0 * math.pi * (40.0 + 160.0 * share) * index / RATE))
    zip_ = biquad(biquad(zip_, "band", 1600.0, 0.7), "low", 4000.0)
    shape = [math.sin(math.pi * min(i / count, 1.0)) for i in range(count)]
    return finish(mul(zip_, shape), -12.0, 0.03)


def tt_crackle() -> list[float]:
    """The record's surface noise under the music: hiss with crackles and pops (a loop; nothing crosses the seam)."""
    rng = random.Random(451)
    seconds = 2.0
    count = int(seconds * RATE)
    out = [0.06 * s for s in loop_filter(loop_filter(noise(count, rng), "band", 3000.0, 0.5), "low", 6000.0)]
    pop_len = int(0.006 * RATE)
    for _ in range(70):
        at = rng.uniform(0.0, seconds - 0.01)
        pop = mul(biquad(noise(pop_len, rng), "high", 1200.0), decay(pop_len, rng.uniform(0.0004, 0.0012)))
        add_at(out, mul(pop, rise(pop_len, 0.0002)), at, rng.uniform(0.15, 0.9) ** 2)
    # A bigger click once per turn (1.8 s) would beat against the music; two soft thumps instead.
    for at in (0.6, 1.5):
        thump = mul(tone(int(0.03 * RATE), 120.0, 60.0), decay(int(0.03 * RATE), 0.008))
        add_at(out, mul(thump, rise(len(thump), 0.001)), at, 0.12)
    return finish_loop(out, -15.0)


def tt_runout_click() -> list[float]:
    """The needle in the locked groove at the end of the side: a soft thump-click once a turn."""
    rng = random.Random(461)
    count = int(0.18 * RATE)
    thump = mul(tone(count, 75.0, 45.0), decay(count, 0.035))
    click = mul(biquad(noise(count, rng), "band", 1400.0, 1.2), decay(count, 0.003))
    return finish(mul([0.9 * t + 0.45 * c for t, c in zip(thump, click)], rise(count, 0.001)), -11.0, 0.04)


def tt_arm_return() -> list[float]:
    """The automatic return: a mechanism whirs while the arm swings back, then it settles."""
    rng = random.Random(471)
    count = int(1.8 * RATE)
    out = [0.0] * count
    whir = loop_filter(noise(count, rng), "band", 700.0, 1.5)
    gear = [0.5 + 0.5 * math.sin(2.0 * math.pi * 38.0 * i / RATE) for i in range(count)]
    shape = [math.sin(math.pi * min(i / (1.65 * RATE), 1.0)) ** 0.5 if i < 1.65 * RATE else 0.0 for i in range(count)]
    add_at(out, [w * g * s for w, g, s in zip(whir, gear, shape)], 0.0, 0.35)
    add_at(out, plastic_click(rng, 1500.0, 0.006), 1.66, 0.9)
    return finish(mul(out, rise(count, 0.02)), -16.0, 0.05)


def tt_lid() -> list[float]:
    """The acrylic lid is lifted or lowered: the hinges creak and it taps home."""
    rng = random.Random(481)
    count = int(0.5 * RATE)
    out = [0.0] * count
    creak = mul(tone(int(0.32 * RATE), 520.0, 610.0), [0.5 + 0.5 * math.sin(2.0 * math.pi * 28.0 * i / RATE) for i in range(int(0.32 * RATE))])
    creak = mul(creak, [math.sin(math.pi * i / int(0.32 * RATE)) for i in range(int(0.32 * RATE))])
    add_at(out, biquad(creak, "band", 600.0, 2.0), 0.0, 0.5)
    add_at(out, plastic_click(rng, 1700.0, 0.008), 0.34, 0.9)
    return finish(out, -15.0, 0.04)


def sleeve_slide() -> list[float]:
    """A record slides in or out of its paper sleeve."""
    rng = random.Random(491)
    count = int(0.55 * RATE)
    rub = biquad(biquad(noise(count, rng), "band", 3500.0, 0.5), "high", 900.0)
    shape = [math.sin(math.pi * i / count) ** 1.5 for i in range(count)]
    return finish(mul(rub, shape), -18.0, 0.04)


def record_place() -> list[float]:
    """A record set down on the platter (or picked up): a soft flat tap."""
    rng = random.Random(501)
    count = int(0.15 * RATE)
    tap = mul(tone(count, 210.0, 120.0), decay(count, 0.018))
    air = mul(biquad(noise(count, rng), "band", 900.0, 0.8), decay(count, 0.01))
    return finish(mul([0.7 * t + 0.4 * a for t, a in zip(tap, air)], rise(count, 0.001)), -15.0, 0.03)


def record_flip() -> list[float]:
    """The record turned over in the hands: a quick whoosh."""
    rng = random.Random(511)
    count = int(0.35 * RATE)
    whoosh = biquad(noise(count, rng), "band", 1100.0, 0.6)
    shape = [math.sin(math.pi * i / count) ** 2 for i in range(count)]
    return finish(mul(whoosh, shape), -18.0, 0.04)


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
    "arcade_start": arcade_start,
    "arcade_shot": arcade_shot,
    "arcade_split": arcade_split,
    "arcade_melt": arcade_melt,
    "arcade_log": arcade_log,
    "arcade_lost": arcade_lost,
    "arcade_over": arcade_over,
    "arcade_record": arcade_record,
    "arcade_blip": arcade_blip,
    "arcade_saved": arcade_saved,
    "pc_power": pc_power,
    "pc_off": pc_off,
    "pc_fan": pc_fan,
    "pc_hdd": pc_hdd,
    "pc_chime": pc_chime,
    "pc_click": pc_click,
    "pc_error": pc_error,
    "pc_bsod": pc_bsod,
    "light_switch": light_switch,
    "drawer_open": drawer_open,
    "drawer_close": drawer_close,
    "plug_out": plug_out,
    "plug_in": plug_in,
    "pull_cord": pull_cord,
    "neon_on": neon_on,
    "tt_button": tt_button,
    "tt_motor": tt_motor,
    "tt_needle_drop": tt_needle_drop,
    "tt_needle_lift": tt_needle_lift,
    "tt_scratch": tt_scratch,
    "tt_crackle": tt_crackle,
    "tt_runout_click": tt_runout_click,
    "tt_arm_return": tt_arm_return,
    "tt_lid": tt_lid,
    "sleeve_slide": sleeve_slide,
    "record_place": record_place,
    "record_flip": record_flip,
}
## Sounds the game plays in a loop: no quiet ends, but the end must meet the start.
LOOPS = {"pc_fan", "tt_motor", "tt_crackle"}


# --------------------------------------------------------------------------------------------
# Checks, files, sheet
# --------------------------------------------------------------------------------------------

def db(value: float) -> float:
    return 20.0 * math.log10(value) if value > 0.0 else -200.0


def problems_of(samples: list[float], loop: bool = False) -> list[str]:
    out = []
    peak = max(abs(s) for s in samples)
    if db(peak) > -1.0:
        out.append("peak %.1f dBFS is above -1" % db(peak))
    mean = sum(samples) / len(samples)
    if abs(mean) > 0.001:
        out.append("DC offset %.4f" % mean)
    if loop:
        # The jump from the last sample back to the first must be no bigger than the sound's own steps.
        steps = sorted(abs(b - a) for a, b in zip(samples, samples[1:]))
        typical = steps[int(len(steps) * 0.99)]
        if abs(samples[0] - samples[-1]) > typical:
            out.append("the loop seam jumps %.4f (99%% of steps are under %.4f)" % (abs(samples[0] - samples[-1]), typical))
        return out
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
        problems = problems_of(samples, name in LOOPS)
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
