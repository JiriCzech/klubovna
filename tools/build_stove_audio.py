"""Cuts the wood stove's sounds out of the raw Freesound files into game-ready OGG Vorbis files.

    python tools/build_stove_audio.py [--raw <dir with the raw .ogg files>]

Reads  <repo>/../klubovna-progress/freesound/<id>_*.ogg   (read-only; manifest.json lists author and licence)
Writes <repo>/godot/assets/sounds/stove/*.ogg   (mono, 44.1 kHz, OGG Vorbis)

It follows build_arrival_audio.py and imports its helpers (ffmpeg graph, decode, levels, seam and edge checks), so the
two scripts cut, fade, cross-fade and check in the same way; this file does not change what that one writes. A second
run writes the same bytes (libvorbis, bit-exact). Nobody listened to the sources while this was written: every cut
point was chosen from numbers (10-20 ms windows of RMS, peak and a zero-crossing pitch estimate, `ev.py`, `env.py`,
`prof.py`, `steady.py`, `loop_search.py` in the session's scratchpad); the note in each SPECS entry says how.
The levels are measured, not heard.

How a file is made (as in the arrival script, plus two things for the loops):
  1. cut [start, end) of the source, high-pass (`hp`) and low-pass (`lp`), fade in and out (quadratic curves), mono, 44.1 kHz;
  2. loops: cut `length + xfade`, then cross-fade the tail over the head with an equal-power curve (qsin; fire is
     noise-like, so a linear fade would dip by 3 dB in the middle). The length comes from a correlation search over
     lengths with the cross-faded tail and head at the same level (noise correlates little, so the tail/head level
     ratio decides);
  3. gain: one-shots are scaled to `target_db` by active RMS (only 50 ms windows within 24 dB of the loudest), loops by
     full RMS, never so that the peak passes `peak_cap_db`;
  4. loops only: a limiter `pop_db` above the target RMS (alimiter, 5 ms attack), so that no single crackle stands out
     more than that and cannot be recognised every time round; the gain is then trimmed twice so that the RMS *after*
     the limiter hits the target;
  5. libvorbis, quality 4, bit-exact.

Every output is decoded again and checked: Vorbis, mono, 44.1 kHz; length in the allowed range; sample peak at most
-1 dBFS; first and last 2 ms under -40 dBFS (one-shots); a loop's seam is a continuation (step across it no bigger than
a normal sample step, cross-faded start within 1 dB of the range of the rest). Every source must be CC0 or CC BY in
manifest.json. Prints one STOVE line per file and `STOVE_AUDIO_OK <n> files`, or the failures and exit code 1.
"""

import argparse
import json
import math
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))      # also works with `python -I`
from build_arrival_audio import (EDGE_LIMIT_DB, PEAK_LIMIT_DB, QUALITY, RATE, active_rms, db, decode, edge_problems,
                                 graph, peak_of, probe_duration, rms_of, seam_problems, source_path)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_RAW = os.path.join(os.path.dirname(ROOT), "klubovna-progress", "freesound")
OUT_DIR = os.path.join(ROOT, "godot", "assets", "sounds", "stove")

ONE_SHOT_DB = -24.0       # active RMS of every one-shot
ONE_SHOT_CAP_DB = -3.0    # sample peak cap before the encode
POP_CAP_DB = -9.0         # the pops are single impulses: their peak, not their RMS, is what the ear hears


def shot(name, src, start, end, *, hp=40, lp=None, fade_in=0.01, fade_out=0.15, target=ONE_SHOT_DB, cap=ONE_SHOT_CAP_DB,
         pop_db=None, lo, hi) -> dict:
    return {"name": name, "src": src, "start": start, "end": end, "kind": "sfx", "hp": hp, "lp": lp,
            "fade_in": fade_in, "fade_out": fade_out, "norm": "active", "target_db": target, "peak_cap_db": cap,
            "pop_db": pop_db, "min": lo, "max": hi}


def loop(name, src, start, length, xfade, *, hp, lp, target, pop_db, lo, hi) -> dict:
    return {"name": name, "src": src, "start": start, "end": None, "kind": "loop", "hp": hp, "lp": lp,
            "loop": (length, xfade, "qsin"), "norm": "full", "target_db": target, "peak_cap_db": -3.0,
            "pop_db": pop_db, "min": lo, "max": hi}


def tick(name, partials, duration) -> dict:
    """A damped-sine tick: sum of (frequency Hz, level, decay 1/s) partials, 8 ms of silence first and a 0.4 ms soft
    attack (the first 2 ms of a sound must stay under -40 dBFS, the Vorbis encoder smears an onset backwards, and a
    tick has no quiet lead-in of its own)."""
    expr = "+".join("%g*gt(t\\,0.008)*(1-exp(-(t-0.008)*2500))*exp(-(t-0.008)*%g)*sin(2*PI*%g*t)" % (level, decay, freq)
                    for freq, level, decay in partials)
    spec = shot(name, None, 0.0, duration, hp=0, fade_in=0.001, fade_out=0.02, lo=0.1, hi=0.4)
    spec["synth"] = "aevalsrc=%s:s=%d:d=%g" % (expr, RATE, duration)
    return spec


# name: output file (without .ogg); src: Freesound id; start/end: seconds in the source; see shot() and loop().
SPECS: list[dict] = [
    # ---- stove door: 635748 (kyles, CC0, 80.7 s, an antique iron stove in a log cabin, door opened and closed over and
    # over; noise floor -70 dB between events, the events ring out for 1 s). 20 ms windows of peak and zero-crossing
    # rate (a rough pitch): every event is a swing of the door (a ramp of 0.2-0.5 s at 1-3 kHz) ending in a clank
    # (an impulse, then a 0.3-0.7 kHz iron ring decaying 40 dB in 0.5 s).
    # stove_door_open: the event at 2.62: the latch click and a sustained 2.2-2.8 kHz squeak (0.2 s, -20 dB), then two
    # softer clanks at 2.94 and 3.26 s, and the ring-out; cut 2.56..3.52 (the floor before it is -48 dB).
    # Since the door is pulled by hand (2026-12-11) this is only the latch leaving the frame: the click and the
    # squeak, cut before the first of the two clanks (2.56..2.90); the swing's own sound is stove_hinge_loop.
    shot("stove_door_open", 635748, 2.56, 2.90, fade_in=0.02, fade_out=0.10, lo=0.25, hi=0.45),
    # stove_hinge_loop: the creak of the hinge while the door moves; the game plays it as loud and as high as the
    # door is fast (`StoveStation._sound_door`). 593179 (dannydandanshababaloo, CC0, 6.8 s, a creaking gate; the
    # arrival's gate_creak): its second swing is a steady creak from 2.2 s to 3.9 s (build_arrival_audio.py).
    # 1.0 s from 2.40 s with a 0.5 s cross-fade (2.40..3.90; the build's seam numbers need at least 0.5 s; starts
    # of 2.20..2.30 s failed the seam check by 0.4..2.4 dB, 2.35 and 2.40 pass); high-passed at 250 Hz, a small
    # iron door, not a gate.
    loop("stove_hinge_loop", 593179, 2.40, 1.0, 0.5, hp=250, lp=7000, target=-24.0, pop_db=None, lo=0.9, hi=1.1),
    # stove_door_shut: the clank at 75.60 s: the cleanest abrupt onset (-51 -> -24 -> +3 dB in 40 ms, no swing before
    # it), then the ring decaying to -45 dB at 76.2 s. Cut 75.56..76.30.
    shot("stove_door_shut", 635748, 75.56, 76.30, fade_in=0.02, fade_out=0.25, lo=0.4, hi=0.9),

    # ---- matchbox_rattle: 516883 (ImAFoley, CC0, 10.3 s, a small matchbox handled and shaken, floor -67 dB). The first
    # event, 0.17..0.85 s (peak -6 dB, the lightest of the shakes: the later ones, 5.3 s and on, are 1-1.5 s long and 4 dB louder).
    shot("matchbox_rattle", 516883, 0.15, 0.85, hp=120, fade_in=0.012, fade_out=0.15, lo=0.4, hi=0.9),

    # ---- match strikes. 673815 (Techienanna, CC0, 12.4 s, floor -67 dB) holds two whole strikes (the match flame is a
    # 2-3.5 kHz noise); 556215 (cookies+policy, CC0, 1.24 s) one short one.
    # strike_1: 673815, strike at 5.70 s (-53 -> -14 -> -3 dB peak in 50 ms), flare steady at -28..-30 dB until it stops at
    # 6.9 s. Cut 5.68..6.90, 0.2 s fade-out over the end of the flare.
    shot("match_strike_1", 673815, 5.68, 6.90, hp=150, fade_in=0.006, fade_out=0.20, lo=0.8, hi=1.6),
    # strike_2: 556215, scratch at 0.18 s (-52 -> -6 dB), flare 2.5-3.3 kHz to 0.82 s, then -37 dB. Cut 0.14..1.00.
    shot("match_strike_2", 556215, 0.14, 1.00, hp=150, fade_in=0.006, fade_out=0.15, lo=0.8, hi=1.6),
    # strike_3: 673815 again, the first strike: scratching 0.70..1.25 s (-30..-17 dB), the ignition at 1.30 s (-10 dB
    # peak), flare at -22 dB to 2.7 s. Cut 0.68..2.20 (1.52 s), 0.4 s fade-out inside the flare.
    shot("match_strike_3", 673815, 0.68, 2.20, hp=150, fade_in=0.006, fade_out=0.40, lo=0.8, hi=1.6),

    # ---- match_scratch: only the scratch of a strike. 532892 (Bricklover, CC0, 2.4 s, "striking a match with no
    # flame at the end", digital silence around): the first scratch is 0.28..0.46 s (peak 0 dB, 1.4-2.3 kHz), nothing
    # after it until 1.08 s. Cut 0.25..0.52. 385168 (juggle4ben, CC0, 3.8 s): one scratch at 0.30..0.60 s (peak -3 dB,
    # 1.8-3.5 kHz, floor -50 dB), the rest of the file is room tone with no flare. Cut 0.27..0.62.
    shot("match_scratch_1", 532892, 0.25, 0.52, hp=150, fade_in=0.004, fade_out=0.06, lo=0.2, hi=0.4),
    shot("match_scratch_2", 385168, 0.27, 0.62, hp=150, fade_in=0.008, fade_out=0.08, lo=0.2, hi=0.4),

    # ---- match_out: 673815, the event at 11.08 s (-52 -> -22 dB in 20 ms, 0.4-0.9 kHz, so dull rather than hissy,
    # down to -50 dB at 11.28 s): by its shape and pitch a short puff of breath on the flame, but not heard. Cut 11.05..11.55.
    shot("match_out", 673815, 11.05, 11.55, hp=100, fade_in=0.008, fade_out=0.20, lo=0.3, hi=0.7),

    # ---- paper_catch: 453472 (kyles, CC0, 45.4 s: "light fire in wood stove with match strike, paper burn, crackle,
    # metal door close", floor -53 dB). The match strike is at 0.28 s; 0.6..3.3 s is silence (-52 dB); then the paper takes
    # fire: 100 ms windows climb from -36 dB (3.4 s) to -20 dB (5.5 s) with a crackle at 0.6-1.1 kHz (pops at 4.0 and 4.6 s,
    # a loud one, peak -0.5 dB, at 5.63 s that is left out). Cut 3.30..5.55 (2.25 s) with a long fade-in so it grows out
    # of the silence like a whoosh. Doubt: the band split shows hiss (>4 kHz, -41 dB) only 3 dB under the 1-4 kHz band
    # (-44 dB), so there is some whoosh, but it is mostly crackle.
    # The crackle pops stick out 20 dB over the whoosh, so a limiter 12 dB over the target keeps the whoosh from being
    # scaled down to nothing (without it the active RMS reached only -36 dB under the -3 dBFS peak cap).
    shot("paper_catch", 453472, 3.30, 5.55, hp=60, lp=9000, fade_in=0.25, fade_out=0.35, target=-27.0, pop_db=12.0,
         lo=1.5, hi=3.0),

    # ---- wood_place: 734628 (Vrymaa, CC0, 15.8 s, "heavy logs thrown onto other logs and a pallet", floor -66 dB, so
    # the quiet before each hit is clean). Three single landings, cut from 20-30 ms before the hit to where the ring has
    # fallen to -50 dB (20 ms windows, zero-crossing pitch 0.5-1.5 kHz = a woody knock):
    #   0.41 s: -48 -> -4 dB in 40 ms, to -55 at 0.70; a stray tick at 0.81 s is left out. Cut 0.385..0.78.
    #   10.02 s: -48 -> -7 dB, a second bounce at 10.34 s (0 dB), to -56 at 10.58 s. Cut 10.00..10.56.
    #   14.94 s: -46 -> 0 dB, to -47 at 15.28 s, a small tick at 15.34 s is left out. Cut 14.915..15.30.
    # The logs are heavy, so a low-pass at 6 kHz takes the clatter away and the level is the common one.
    shot("wood_place_1", 734628, 0.385, 0.78, hp=60, lp=6000, fade_in=0.012, fade_out=0.12, lo=0.3, hi=0.8),
    shot("wood_place_2", 734628, 10.00, 10.56, hp=60, lp=6000, fade_in=0.012, fade_out=0.15, lo=0.3, hi=0.8),
    shot("wood_place_3", 734628, 14.915, 15.30, hp=60, lp=6000, fade_in=0.012, fade_out=0.10, lo=0.3, hi=0.8),

    # ---- fire_pop: single cracks of burning wood. 613591 (wwstudioswastaken, CC0, 13.2 s, a wood stove with the door
    # open, floor -55 dB, discrete pops of 20-40 ms) and 613590 (the same author, 20.4 s). 20 ms windows: each pop is a
    # jump from about -45 dB to -4..0 dB in one window, then a decay to the floor in 60-100 ms; the cut starts 20-25 ms
    # before it and stops before the next pop (the next ones are at 6.33, 8.72, 9.49 and 14.92 s):
    #   613591 6.07 s -> 6.05..6.28 ;  613591 8.40 s -> 8.375..8.64 ;  613591 9.15 s -> 9.13..9.40 ;  613590 19.12 s -> 19.10..19.38.
    # A pop is an impulse, so the peak cap is -9 dBFS (not -3) and the level follows from it.
    shot("fire_pop_1", 613591, 6.05, 6.28, hp=80, fade_in=0.008, fade_out=0.08, cap=POP_CAP_DB, lo=0.15, hi=0.5),
    shot("fire_pop_2", 613591, 8.375, 8.64, hp=80, fade_in=0.008, fade_out=0.08, cap=POP_CAP_DB, lo=0.15, hi=0.5),
    shot("fire_pop_3", 613591, 9.13, 9.40, hp=80, fade_in=0.008, fade_out=0.08, cap=POP_CAP_DB, lo=0.15, hi=0.5),
    shot("fire_pop_4", 613590, 19.10, 19.38, hp=80, fade_in=0.008, fade_out=0.08, cap=POP_CAP_DB, lo=0.15, hi=0.5),

    # ---- iron_tick: synthesised (nothing was searched for or found on Freesound for this): a small metallic tick of
    # warming iron = three inharmonic damped sine partials (frequency, level, decay per second), 4 ms of silence first.
    tick("iron_tick_1", [(2650, 1.0, 45), (4180, 0.35, 80), (6120, 0.18, 120)], 0.30),
    tick("iron_tick_2", [(2240, 1.0, 38), (3470, 0.40, 70), (5380, 0.15, 110)], 0.35),

    # ---- the loops. Fire is noise-like: equal-power cross-fade of 2 s, lengths from the correlation search
    # (loop_search.py, 8 kHz, tail/head level within 0.5 dB), the section from `steady.py` (the lowest spread of the
    # 1 s RMS plus half the pop headroom), then the limiter as described above.
    # fire_burning_loop: 864003 (SoundsLikeYukon, CC0, 144.6 s, a Pacific Energy wood stove in a cabin, door open, rms
    # -30..-34 dB, hiss above 4 kHz is the strongest band). Section from 11.0 s: 1 s RMS spread 3.0 dB, min -6.9 dB under
    # the mean; correlation search over 17..22 s picked 17.97 s (tail/head level 1.045, corr 0.05: noise). Low-passed
    # at 7 kHz against the hiss.
    loop("fire_burning_loop", 864003, 11.0, 17.97, 2.0, hp=40, lp=7000, target=-30.0, pop_db=12.0, lo=15.0, hi=30.0),
    # fire_catching_loop: 718202 (HullMusic, CC0, 51.1 s, a small wood stove with the lid open, rms -45 dB, sparse
    # light crackle, balanced bands). Section from 0.0 s: 1 s RMS spread 1.8 dB, pop headroom 17 dB (the best of the
    # file); the search over 16..22 s picked 21.88 s (tail/head level 1.004, corr 0.09). Gain is about +12 dB.
    loop("fire_catching_loop", 718202, 0.0, 21.88, 2.0, hp=50, lp=8000, target=-33.0, pop_db=12.0, lo=12.0, hi=25.0),
    # embers_loop: 718202 again, the quietest part: from 30.0 s the 1 s RMS is -50 dB with a spread of 1.4 dB and a
    # pop headroom of 12.8 dB (the best section of the file). Search over 15..18.5 s: 15.18 s (tail/head level 0.90).
    # Low-passed at 3.5 kHz: ticks and a faint hiss only.
    loop("embers_loop", 718202, 30.0, 15.18, 2.0, hp=60, lp=3500, target=-42.0, pop_db=14.0, lo=15.0, hi=30.0),
]


def build_manifest(raw_dir: str) -> dict:
    with open(os.path.join(raw_dir, "manifest.json"), encoding="utf-8") as handle:
        return {entry["id"]: entry for entry in json.load(handle)}


def licence_ok(url: str) -> bool:
    return "publicdomain/zero" in url or "/licenses/by/" in url


def input_args(spec: dict, raw_dir: str) -> list[str]:
    if spec.get("synth"):
        return ["-f", "lavfi", "-i", spec["synth"]]
    return ["-i", source_path(raw_dir, spec["src"])]


def run_args(spec: dict, raw_dir: str, filter_graph: str) -> list[str]:
    return (["ffmpeg", "-v", "error", "-y"] + input_args(spec, raw_dir) +
            ["-filter_complex", filter_graph, "-map", "[g]" if "[g]" in filter_graph else "[out]", "-ac", "1", "-ar", str(RATE)])


def final_graph(core: str, gain: float, spec: dict) -> str:
    """Gain, then (when `pop_db` is set) the limiter. alimiter only accepts limits between -24 and 0 dBFS, so the signal
    is raised by `boost` first, limited at -12 dBFS and lowered again: the same as limiting at target + pop_db."""
    if spec.get("pop_db") is None:
        return core + ";[out]volume=%.4fdB[g]" % gain
    boost = -12.0 - (spec["target_db"] + spec["pop_db"])
    return core + ";[out]volume=%.4fdB,alimiter=limit=%.5f:attack=5:release=60:level=0,volume=%.4fdB[g]" % (
        gain + boost, 10 ** (-12.0 / 20.0), -boost)


def measure(samples, spec) -> float:
    return active_rms(samples, 1) if spec["norm"] == "active" else rms_of(samples)


def loop_numbers(samples, xfade: float) -> str:
    """What the seam looks like in numbers: the step across it against a normal step, the cross-faded start against the
    rest in 0.5 s windows, and the loudest 20 ms block against the RMS (how far a single crackle sticks out)."""
    frames = len(samples)
    diffs = [samples[i + 1] - samples[i] for i in range(frames - 1)]
    ratio = abs(samples[0] - samples[-1]) / max(rms_of(diffs), 1e-9)
    window = int(0.5 * RATE)
    zone = int(xfade * RATE)
    rest = [db(rms_of(samples[i:i + window])) for i in range(zone, frames - window + 1, window // 2)]
    head = [db(rms_of(samples[i:i + window])) for i in range(0, zone - window + 1, window // 2)]
    block = int(0.02 * RATE)
    loudest = max(rms_of(samples[i:i + block]) for i in range(0, frames - block + 1, block))
    return "seam step %.2fx normal, start %.1f..%.1f dB vs rest %.1f..%.1f dB, loudest 20 ms %.1f dB over rms" % (
        ratio, min(head), max(head), min(rest), max(rest), db(loudest) - db(rms_of(samples)))


def build(spec: dict, raw_dir: str, manifest: dict, failures: list[str]) -> None:
    name = spec["name"]
    problems = []
    if spec.get("src") is not None:
        entry = manifest.get(spec["src"])
        if entry is None or not licence_ok(entry["license"]):
            failures.append("%s: source %s is not CC0 / CC BY in manifest.json" % (name, spec["src"]))
            return
        duration = probe_duration(source_path(raw_dir, spec["src"]))
        if spec["kind"] == "loop":
            if spec["start"] + spec["loop"][0] + spec["loop"][1] > duration:
                failures.append("%s: the loop runs past the end of the source" % name)
                return
        elif spec["end"] > duration:
            failures.append("%s: the cut runs past the end of the source" % name)
            return
    else:
        duration = spec["end"]
    out_path = os.path.join(OUT_DIR, name + ".ogg")
    os.makedirs(OUT_DIR, exist_ok=True)
    core = graph(spec, duration)
    cut = decode(run_args(spec, raw_dir, core))
    gain = spec["target_db"] - db(measure(cut, spec))
    limited = ""
    room = spec["peak_cap_db"] - db(peak_of(cut))
    if spec.get("pop_db") is not None:
        # the limiter removes peaks and so also RMS: trim the gain (four times) so that the RMS after it is the target
        for _ in range(4):
            shaped = decode(run_args(spec, raw_dir, final_graph(core, gain, spec)))
            gain += spec["target_db"] - db(measure(shaped, spec))
    elif gain > room:
        gain = room
        limited = " (limited by the peak)"
    graph_final = final_graph(core, gain, spec)
    args = run_args(spec, raw_dir, graph_final) + ["-c:a", "libvorbis", "-q:a", str(QUALITY), "-fflags", "+bitexact",
                                                    "-flags:a", "+bitexact", "-map_metadata", "-1", out_path]
    proc = subprocess.run(args, capture_output=True)
    if proc.returncode != 0:
        failures.append("%s: ffmpeg failed: %s" % (name, proc.stderr.decode(errors="replace")))
        return

    # ---- check the file as the game will read it
    info = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "stream=codec_name,channels,sample_rate", "-of", "csv=p=0", out_path],
                          capture_output=True, text=True).stdout.strip()
    codec, rate, channels = info.split(",")[:3]
    if codec != "vorbis" or int(channels) != 1 or int(rate) != RATE:
        problems.append("stream is %s" % info)
    samples = decode(["ffmpeg", "-v", "error", "-i", out_path])
    length = len(samples) / RATE
    if not spec["min"] <= length <= spec["max"]:
        problems.append("length %.2f s is outside %.1f..%.1f s" % (length, spec["min"], spec["max"]))
    peak = db(peak_of(samples))
    if peak > PEAK_LIMIT_DB:
        problems.append("peak %.2f dBFS is over %.1f" % (peak, PEAK_LIMIT_DB))
    if spec["kind"] == "loop":
        problems += seam_problems(samples, 1, spec["loop"][1])
        extra = "  " + loop_numbers(samples, spec["loop"][1])
        level = "rms %6.2f dBFS" % db(rms_of(samples))
    else:
        problems += edge_problems(samples, 1)
        extra = ""
        level = "active rms %6.2f dBFS" % db(active_rms(samples, 1))
    source = "synth" if spec.get("synth") else "src %d" % spec["src"]
    print("STOVE %-20s %-11s %6.2f s  peak %6.2f dBFS  %s  gain %+.1f dB%s%s" % (
        name + ".ogg", source, length, peak, level, gain, limited, extra))
    for problem in problems:
        failures.append("%s: %s" % (name, problem))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--raw", default=DEFAULT_RAW)
    options = parser.parse_args()
    manifest = build_manifest(options.raw)
    failures: list[str] = []
    for spec in SPECS:
        try:
            build(spec, options.raw, manifest, failures)
        except Exception as error:      # a missing source file or a failed ffmpeg run
            failures.append("%s: %s" % (spec["name"], error))
    if failures:
        print("STOVE_AUDIO_FAIL %d problem(s):\n  %s" % (len(failures), "\n  ".join(failures)))
        return 1
    print("STOVE_AUDIO_OK %d files" % len(SPECS))
    return 0


if __name__ == "__main__":
    sys.exit(main())
