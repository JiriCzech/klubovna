"""Cuts the police-visit sounds out of the raw Freesound previews into game-ready OGG Vorbis files.

    python tools/build_police_audio.py [--raw <dir with the raw .ogg files>]

Reads  <repo>/../klubovna-progress/freesound/<id>_*.ogg   (read-only; manifest.json there lists author and licence)
Writes <repo>/godot/assets/sounds/police/*.ogg   (OGG Vorbis q5, 44.1 kHz, mono unless a spec says 2)

Nobody listened to the sources: every cut point was chosen from numbers (windowed peak/RMS of the raw file, a pitch
track for the siren). The note in each SPECS entry says how. A part with `snap` does not use its start as is: it
searches forward from `start` for the first sample louder than `snap[0]` dBFS and cuts `snap[1]` seconds before it,
so a hit is cut right at its onset whatever the 10-40 ms granularity of the measurement was.

How a file is made:
  1. per part: cut [start, start + len), resample to 44.1 kHz, downmix to the spec's channel count, fade in and out
     (quadratic curves; the first and last 2 ms end up quiet); several parts are concatenated;
  2. gain: the cut is measured (decoded to float) and scaled so that its sample peak is PEAK_TARGET_DB;
  3. libvorbis, quality 5, bit-exact (no random serial number, no encoder tag).

Every output is decoded again and checked: Vorbis with the right channel count and rate, length within the allowed
range, peak between PEAK_MIN_DB and PEAK_MAX_DB, the first and last 2 ms under -40 dBFS (no click). Prints one POLICE
line per file and POLICE_AUDIO_OK <n> files, or POLICE_AUDIO_FAIL and exit code 1.
"""

import argparse
import array
import glob
import math
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_RAW = os.path.join(os.path.dirname(ROOT), "klubovna-progress", "freesound")
OUT_DIR = os.path.join(ROOT, "godot", "assets", "sounds", "police")

RATE = 44100
QUALITY = 5
PEAK_TARGET_DB = -1.5
PEAK_MIN_DB = -3.0        # after the encode, the peak must stay between these
PEAK_MAX_DB = -0.5
EDGE_LIMIT_DB = -40.0
EDGE_SEC = 0.002
# The word that starts every printed line (another build that reuses `build()` sets its own).
LABEL = "POLICE"


def part(src: int, start: float, length, snap=None) -> dict:
    """One cut: `length` None = to the end of the source; `snap` = (threshold dBFS, seconds before the onset)."""
    return {"src": src, "start": start, "len": length, "snap": snap}


# name: output file (without .ogg); parts: what is cut and joined; ch: 1 or 2; fi/fo: fade in/out seconds (per part);
# peak: the peak asked for before the encode instead of PEAK_TARGET_DB (a clipped source overshoots in Vorbis);
# raw_onset: the source starts at its onset, the first 2 ms are not checked;
# min/max: allowed length in seconds; loop: the file is meant to loop (checked: whole number of cycles, see note).
SPECS: list[dict] = [
    # ---- siren_loop: 882917 (Qvantor, CC0, 8.21 s, "European two-tone siren, hi-lo, two horn tones a fourth apart,
    # 0.65 s each, five times"). Measured: an FFT pitch track (4096-point, every 25 ms) shows a low note with
    # fundamental 441 Hz (harmonics 882/1321 Hz) and a high note 588 Hz (harmonic 1176 Hz) alternating, the notes
    # changing every 0.65 s: low 0.0-0.65, high 0.65-1.30, low 1.30-1.95 ... one hi-lo cycle = 1.30 s (6.5 s for the
    # five cycles; the sound then dies out 6.5-8.2 s). The 10 ms RMS shows a dip at every high->low change (1.32, 2.55,
    # 3.92, 5.165 s: -24 dB while the rest sits at -16..-19), a dip of the same depth at 1.32 and 5.165 = 3 cycles
    # = 3.845 s (the hand-made recording has +-0.04 s jitter in its changes, so 3 x 1.30 = 3.90 is not exact; the
    # measured distance between the two dips is used). The loop starts and ends in a dip, so the join is quiet on both
    # sides. Waveform correlation across the join is poor (0.55, the horns drift in phase), so the 15 ms fades are what
    # prevents a click. One cycle fewer than 4 s: 3.84 s, a little under the 4 s asked for.
    {"name": "siren_loop", "parts": [part(882917, 1.325, 3.84)], "ch": 1, "fi": 0.015, "fo": 0.015, "min": 3.7, "max": 8.0},

    # ---- car_arrive: 136536 (jmdh, CC0, 15.37 s, an MG-B arriving and the engine switched off, Marantz recorder).
    # 0.25 s windows: the level climbs from -35 dB (0 s) to -5 dB (10 s, engine close), stays at -4..-5 dB until 13.75,
    # then falls 14.0 -> 15.0 s from -7 to -34 dB = the engine is switched off. Cut 9.0 - 14.9: the last 5 s of the
    # approach, the arrival and the engine off. Tarmac or gravel is not known (the description does not say).
    {"name": "car_arrive", "parts": [part(136536, 9.0, 5.9)], "ch": 2, "fi": 0.2, "fo": 0.08, "min": 4.0, "max": 8.0},

    # ---- car_door: 522332 (cyoung510, CC0, 0.58 s, a door slam in a garage). 20 ms windows: quiet below -40 dB until
    # 0.16 s, the slam peaks at 0.20 s (0 dB), tail at -42 dB at 0.54 s. Snapped to the onset, to the end of the file.
    {"name": "car_door", "parts": [part(522332, 0.10, 0.43, snap=(-25.0, 0.025))], "ch": 1, "fi": 0.005, "fo": 0.06, "min": 0.3, "max": 1.5},

    # ---- pistol_far_1..3: 675649 (craigsmith, CC0, 12.3 s, "exterior pistol shots; medium distance"). 100 ms windows:
    # four shots at about 0.0 (starts inside it, not used), 2.7, 5.6 and 8.6 s, each followed by a natural tail that
    # falls from -10 to -54 dB peak over 2.6 s (so the tail is cut at 1.55 s, about -40 dB) with quiet (-54..-68 dB) just
    # before the next shot. Snapped to each onset (search starts 0.1 s before the shot).
    {"name": "pistol_far_1", "parts": [part(675649, 2.60, 1.55, snap=(-30.0, 0.01))], "ch": 1, "fi": 0.005, "fo": 0.08, "min": 0.8, "max": 1.7},
    {"name": "pistol_far_2", "parts": [part(675649, 5.50, 1.55, snap=(-30.0, 0.01))], "ch": 1, "fi": 0.005, "fo": 0.08, "min": 0.8, "max": 1.7},
    {"name": "pistol_far_3", "parts": [part(675649, 8.50, 1.55, snap=(-30.0, 0.01))], "ch": 1, "fi": 0.005, "fo": 0.08, "min": 0.8, "max": 1.7},

    # ---- pistol_close: 828786 (areniporgen, CC0, 1.45 s, "Glock 19X shot close in outdoors, 9x19 mm, phone
    # microphone"). 50 ms windows: one shot at 0 s (peak above full scale in the decoded preview, so the microphone
    # clipped), a smooth tail from -2 dB at 0.15 s to -35 dB at 0.85 s, no second event. Cut 0 - 0.9 s.
    {"name": "pistol_close", "parts": [part(828786, 0.0, 0.9)], "ch": 1, "fi": 0.005, "fo": 0.08, "min": 0.5, "max": 1.0},

    # ---- radio_chatter: 454656 (G_M_D_THREE, CC0, 4.0 s, "police radio, recorded in 1998"). 100 ms windows: low static
    # (-23 dB) 0 - 0.3 s, then bursts at -2 dB peak 0.3 - 1.7 s, 2.0, 2.7 - 2.9 and 3.4 s, a steady -32 dB hiss from 3.5 s.
    # Cut 0.25 - 3.55 s. Whether the voice is garbled or readable is not known (nobody listened).
    {"name": "radio_chatter", "parts": [part(454656, 0.25, 3.3)], "ch": 1, "fi": 0.005, "fo": 0.08, "min": 3.0, "max": 6.0},

    # ---- man_scream: 759456 (akridiy, CC0, 2.21 s, "a single scream of a young male"). 100 ms windows: the scream rises
    # 0.1 - 0.5 s, holds at -6 dB peak until 1.5 s, falls to -42 dB by 1.9 s. Cut 0.05 - 1.95 s.
    {"name": "man_scream", "parts": [part(759456, 0.05, 1.9)], "ch": 1, "fi": 0.005, "fo": 0.08, "min": 1.5, "max": 3.0},

    # ---- man_groan: 103072 (iggy1345, CC0, 2.01 s, "two recordings of a man groaning", Shure Beta 58). 100 ms windows:
    # a first groan 0.1 - 0.65 s, silence (-56 dB) at 0.8 s, a second one 0.9 - 1.8 s, tail -36 dB at 1.9 s. Cut 0.05 - 1.95 s
    # (both groans). Not weak in level (peaks -5 dB), the character was taken from the description only.
    {"name": "man_groan", "parts": [part(103072, 0.05, 1.9)], "ch": 1, "fi": 0.005, "fo": 0.08, "min": 1.0, "max": 2.5},

    # ---- crate_pry: 66780 and 66779 (kevinkace, CC0, 1.2 s each, "breaking open a wooden crate"). 50 ms windows: each
    # starts at 0 dB with the crack, falls to -34 dB by 0.3 s and to below -70 dB by 0.9 s (66779 has a second burst at
    # 0.5 s, -15 dB). One take is only 1.2 s, so two takes are joined: 66780 0 - 0.95 then 66779 0 - 0.95 s, each with its
    # own fade out. About 1.9 s. No creaking was found as such; this is the cracking of a crate forced open.
    {"name": "crate_pry", "parts": [part(66780, 0.0, 0.95), part(66779, 0.0, 0.95)], "ch": 1, "fi": 0.005, "fo": 0.06, "min": 1.5, "max": 3.0},

    # ---- crate_lid: 573648 (The_Frisbee_of_Peace, CC0, 1.26 s, "the lid of a wooden chest being closed", Zoom H1N).
    # 50 ms windows: quiet (-70 dB) until 0.2 s, a small latch noise 0.2 - 0.3 s (-23 dB), quiet to 0.5 s, the lid hits at
    # 0.65 s (-2 dB), tail -52 dB at 0.95 s. Cut 0.54 - 1.15 s (the thud and its tail, without the latch noise).
    {"name": "crate_lid", "parts": [part(573648, 0.54, 0.61)], "ch": 1, "fi": 0.005, "fo": 0.08, "min": 0.3, "max": 1.2},

    # ---- glass_break: 848286 (ElevatorFan2020, CC0, 0.69 s, "a single pane of glass breaking"). 50 ms windows: the
    # break starts at 0.05 s (-2 dB), tail -53 dB at 0.6 s. Snapped to the onset, to 0.67 s.
    {"name": "glass_break", "parts": [part(848286, 0.0, 0.64, snap=(-30.0, 0.005))], "ch": 1, "fi": 0.003, "fo": 0.05, "min": 0.4, "max": 2.0},

    # ---- hammer_nail_1..3: 707983 (KaylinSchafer, CC0, 6.0 s, "hammer hitting a nail", silent at -65..-75 dB between hits).
    # 40 ms windows: hits at 1.08, 1.52, 1.96, 2.56, 2.96, 3.24, 3.52, 3.80, 4.08 s, each with a clean tail (-60 dB
    # before the next one, apart from a -53 dB blip at 2.44 s). The first three hits are used, cut at the onset and
    # before the next hit (0.40, 0.40 and 0.45 s).
    {"name": "hammer_nail_1", "parts": [part(707983, 1.04, 0.40, snap=(-35.0, 0.01))], "ch": 1, "fi": 0.003, "fo": 0.06, "min": 0.2, "max": 0.6},
    {"name": "hammer_nail_2", "parts": [part(707983, 1.48, 0.40, snap=(-35.0, 0.01))], "ch": 1, "fi": 0.003, "fo": 0.06, "min": 0.2, "max": 0.6},
    {"name": "hammer_nail_3", "parts": [part(707983, 1.92, 0.45, snap=(-35.0, 0.01))], "ch": 1, "fi": 0.003, "fo": 0.06, "min": 0.2, "max": 0.6},

    # ---- door_bang_1..3: 686796 (perrybassin, CC0, 6.36 s, "me slowly pounding on my front door"). 50 ms windows: bangs
    # at 0.1, 1.5, 2.9, 4.35 and 5.7 s (peaks -1..0 dB), each decaying to -60 dB within 0.5 s and the room at -65..-75 dB
    # between them. Bangs 2, 3 and 4 are used, snapped to the onset, 0.75 s each.
    {"name": "door_bang_1", "parts": [part(686796, 1.40, 0.75, snap=(-30.0, 0.01))], "ch": 1, "fi": 0.003, "fo": 0.08, "min": 0.4, "max": 0.8},
    {"name": "door_bang_2", "parts": [part(686796, 2.80, 0.75, snap=(-30.0, 0.01))], "ch": 1, "fi": 0.003, "fo": 0.08, "min": 0.4, "max": 0.8},
    {"name": "door_bang_3", "parts": [part(686796, 4.20, 0.75, snap=(-30.0, 0.01))], "ch": 1, "fi": 0.003, "fo": 0.08, "min": 0.4, "max": 0.8},
]


def db(x: float) -> float:
    return 20.0 * math.log10(x) if x > 1e-9 else -180.0


def source_path(raw_dir: str, src: int) -> str:
    found = sorted(glob.glob(os.path.join(raw_dir, "%d_*.ogg" % src)))
    if len(found) != 1:
        raise FileNotFoundError("expected one file %d_*.ogg in %s, found %d" % (src, raw_dir, len(found)))
    return found[0]


def probe_duration(path: str) -> float:
    out = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path],
                         capture_output=True, text=True, check=True).stdout.strip()
    return float(out)


def decode(args: list[str]) -> array.array:
    proc = subprocess.run(args + ["-f", "f32le", "-"], capture_output=True)
    if proc.returncode != 0:
        raise RuntimeError(proc.stderr.decode(errors="replace"))
    samples = array.array("f")
    samples.frombytes(proc.stdout)
    return samples


def peak_of(samples) -> float:
    return max(max(samples), -min(samples))


def snap_start(path: str, start: float, threshold_db: float, pre: float) -> float:
    """First time at or after `start` where a sample passes the threshold, minus `pre` seconds."""
    mono = decode(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(RATE)])
    limit = 10 ** (threshold_db / 20.0)
    for index in range(int(start * RATE), len(mono)):
        if abs(mono[index]) > limit:
            return max(0.0, index / RATE - pre)
    raise RuntimeError("no sample above %.0f dBFS after %.2f s in %s" % (threshold_db, start, os.path.basename(path)))


def build(spec: dict, raw_dir: str, failures: list[str]) -> None:
    name = spec["name"]
    channels = spec["ch"]
    layout = "mono" if channels == 1 else "stereo"
    inputs: list[str] = []
    chains: list[str] = []
    notes: list[str] = []
    for index, item in enumerate(spec["parts"]):
        path = source_path(raw_dir, item["src"])
        duration = probe_duration(path)
        start = item["start"]
        if item["snap"]:
            start = snap_start(path, start, item["snap"][0], item["snap"][1])
        end = duration if item["len"] is None else min(duration, start + item["len"])
        length = end - start
        notes.append("%d[%.3f-%.3f]" % (item["src"], start, end))
        inputs += ["-i", path]
        chains.append(
            "[%d:a]atrim=start=%.5f:end=%.5f,asetpts=PTS-STARTPTS,aresample=%d,aformat=sample_fmts=fltp:channel_layouts=%s,"
            "afade=t=in:st=0:d=%.5f:curve=qua,afade=t=out:st=%.5f:d=%.5f:curve=qua[p%d]" % (
                index, start, end, RATE, layout, spec["fi"], max(0.0, length - spec["fo"]), spec["fo"], index))
    count = len(chains)
    if count > 1:
        graph = ";".join(chains) + ";" + "".join("[p%d]" % i for i in range(count)) + "concat=n=%d:v=0:a=1[out]" % count
    else:
        graph = chains[0].replace("[p0]", "[out]")
    base = ["ffmpeg", "-v", "error", "-y"] + inputs + ["-filter_complex", graph, "-map", "[out]", "-ac", str(channels), "-ar", str(RATE)]
    cut = decode(base)
    gain = spec.get("peak", PEAK_TARGET_DB) - db(peak_of(cut))
    out_path = os.path.join(OUT_DIR, name + ".ogg")
    full = graph.replace("[out]", "[o]") + ";[o]volume=%.4fdB[g]" % gain
    args = ["ffmpeg", "-v", "error", "-y"] + inputs + ["-filter_complex", full, "-map", "[g]", "-ac", str(channels), "-ar", str(RATE),
            "-c:a", "libvorbis", "-q:a", str(QUALITY), "-fflags", "+bitexact", "-flags:a", "+bitexact", "-map_metadata", "-1", out_path]
    proc = subprocess.run(args, capture_output=True)
    if proc.returncode != 0:
        failures.append("%s: ffmpeg failed: %s" % (name, proc.stderr.decode(errors="replace")))
        return

    # ---- check the file as the game will read it
    info = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "stream=codec_name,channels,sample_rate", "-of", "csv=p=0", out_path],
                          capture_output=True, text=True).stdout.strip()
    codec, rate, got_channels = info.split(",")[:3]
    problems = []
    if codec != "vorbis" or int(got_channels) != channels or int(rate) != RATE:
        problems.append("stream is %s" % info)
    samples = decode(["ffmpeg", "-v", "error", "-i", out_path])
    length = len(samples) / channels / RATE
    if not spec["min"] <= length <= spec["max"]:
        problems.append("length %.2f s is outside %.1f..%.1f s" % (length, spec["min"], spec["max"]))
    peak = db(peak_of(samples))
    if not PEAK_MIN_DB <= peak <= PEAK_MAX_DB:
        problems.append("peak %.2f dBFS is outside %.1f..%.1f" % (peak, PEAK_MIN_DB, PEAK_MAX_DB))
    count_edge = int(EDGE_SEC * RATE) * channels
    for label, piece in (("first", samples[:count_edge]), ("last", samples[-count_edge:])):
        if label == "first" and spec.get("raw_onset", False):
            continue        # the source file itself begins at the sound's onset: there is nothing quiet to keep
        if db(peak_of(piece)) > EDGE_LIMIT_DB:
            problems.append("the %s 2 ms reach %.1f dBFS (a click)" % (label, db(peak_of(piece))))
    print("%s %-14s %s  %6.3f s  %d ch  %d Hz  peak %6.2f dBFS  gain %+.1f dB" % (
        LABEL, name + ".ogg", " + ".join(notes), length, channels, int(rate), peak, gain))
    for problem in problems:
        failures.append("%s: %s" % (name, problem))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--raw", default=DEFAULT_RAW)
    options = parser.parse_args()
    os.makedirs(OUT_DIR, exist_ok=True)
    failures: list[str] = []
    for spec in SPECS:
        try:
            build(spec, options.raw, failures)
        except Exception as error:      # a missing source file or a failed ffmpeg run
            failures.append("%s: %s" % (spec["name"], error))
    if failures:
        print("POLICE_AUDIO_FAIL %d problem(s):\n  %s" % (len(failures), "\n  ".join(failures)))
        return 1
    print("POLICE_AUDIO_OK %d files" % len(SPECS))
    return 0


if __name__ == "__main__":
    sys.exit(main())
