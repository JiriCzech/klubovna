"""Cuts the arrival's sounds (block 2, step 2f) out of the raw Freesound files into game-ready OGG Vorbis files.

    python tools/build_arrival_audio.py [--raw <dir with the raw .ogg files>] [--selftest]

Reads  <repo>/../klubovna-progress/freesound/<id>_*.ogg   (read-only, never changed; manifest.json lists author and licence)
Writes <repo>/godot/assets/sounds/arrival/*.ogg   (effects and loops, mono except the wind)
       <repo>/godot/assets/music/menu_tune.ogg, end_tune.ogg   (the two CC BY 4.0 piano pieces, stereo)

Everything is ffmpeg (trim, fade, crossfade, gain, libvorbis) driven by the constants in SPECS below, so a second run
writes the same bytes. Nobody listened to the sources while this was written: every cut point was chosen from numbers
(per-window RMS and peak of the raw file, `ffmpeg volumedetect`, a correlation search for the hum's loop length); the
note in each SPECS entry says how. The levels are measured, not heard.

How a file is made:
  1. cut [start, end) of the source, high-pass it (`hp`), fade in and out (quadratic curves, so the first and last
     2 ms are quiet), downmix to `channels`, resample to 44.1 kHz;
  2. loops: cut length + xfade seconds, then cross-fade the tail over the head (`xfade`, `curve`), so the file's last
     sample is followed by its first as if the recording simply went on;
  3. gain: the cut is measured (decoded to float) and scaled so that its RMS (`norm`: "active" = only the 50 ms
     windows within 24 dB of the loudest, for short sounds with silence around them; "full" = everything) reaches
     `target_db`, but never so that the sample peak passes `peak_cap_db`;
  4. libvorbis, quality 4, bit-exact (no random serial number, no encoder tag).

Every output is decoded again and checked: it exists and is Vorbis with the right channel count, its length is in
the allowed range, the sample peak is at most -1 dBFS, a sound's first and last 2 ms stay under -40 dBFS (no click),
and a loop's join is a continuation (the step across the seam is no bigger than a normal sample-to-sample step, and
the cross-faded start stays within 1 dB of the range the rest of the loop covers). Prints one ARRIVAL line per file and
ARRIVAL_AUDIO_OK <files>, or the failures and exit code 1.

`--selftest` shows that the loop check can fail: it cuts 75 s of the wind without the cross-fade and must reject it.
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
SFX_DIR = os.path.join(ROOT, "godot", "assets", "sounds", "arrival")
MUSIC_DIR = os.path.join(ROOT, "godot", "assets", "music")

RATE = 44100
QUALITY = 4
PEAK_LIMIT_DB = -1.0      # after the encode (the encoder may overshoot the pre-encode cap by a fraction of a dB)
EDGE_LIMIT_DB = -40.0     # first and last 2 ms of a sound
EDGE_SEC = 0.002

STEP_TARGET_DB = -26.5     # the same active RMS for every step of every set, so the sets are equally loud (set C's
                           # peaky steps reach -22 dB at most under the -2 dB peak cap, so the target sits below that)
STEP_LOWPASS_HZ = 5500     # soft steps: the hiss above this is taken away


def step(name: str, src: int, onset: float, end: float, pre: float = 0.03) -> dict:
    """One snow step: from `pre` s before the onset (measured, see below) to `end` s after it."""
    return {"name": name, "src": src, "start": round(onset - pre, 3), "end": round(onset + end, 3), "channels": 1,
            "kind": "sfx", "hp": 40, "lp": STEP_LOWPASS_HZ, "fade_in": 0.012, "fade_out": 0.10, "norm": "active",
            "target_db": STEP_TARGET_DB, "peak_cap_db": -2.0, "min": 0.3, "max": 1.0}


# name: output file (without .ogg); src: Freesound id; start/end: seconds in the source (end None = to the end);
# channels: 1 or 2; kind: sfx | loop | tune; fade_in/fade_out: seconds; hp: high-pass Hz or 0; lp: low-pass Hz (optional);
# norm/target_db/peak_cap_db: see the header; loop: (length, xfade, curve); min/max: allowed length in seconds.
SPECS: list[dict] = [
    # ---- wind: 845502 (TSP-Talk, CC0, 466.6 s). The calmest 79 s of the file: 5 s RMS windows over the whole file
    # sit between -47 and -29 dB; a search over every start in 100..300 s for 75 s with the lowest peak and the
    # lowest spread of 1 s RMS picked 164.0 s (peak -23.0 dB, spread 2.7 dB, mean RMS -44 dB, no window above -23 dB
    # peak, so no click or bang). 75 s of loop + 4 s that are crossfaded (equal power: wind is noise).
    {"name": "wind_loop", "src": 845502, "start": 164.0, "end": None, "channels": 2, "kind": "loop", "hp": 0,
     "loop": (75.0, 4.0, "qsin"), "norm": "full", "target_db": -30.0, "peak_cap_db": -2.0, "min": 60.0, "max": 90.0},

    # ---- steps: 613849 (Nox_Sound, CC0, 11.26 s, mono). Twelve takes, each a burst of 0.4-0.8 s between stretches
    # of digital silence (50 ms RMS windows: onsets at 0.0, 1.0, 1.9, 2.7, 3.6, 4.5, 5.5, 6.4, 7.4, 8.3, 9.3, 10.3 s).
    # Six of them are cut from 50 ms before the onset to where the RMS is below -60 dB (the silent gap after it).
    # The first take (0.0 s) starts inside its sound and is not used.
    # Set A (the first set, renamed from snow_step_1..6): the cuts as they were, now with the soft attack, the low-pass
    # and the common level (STEP_TARGET_DB). `step(name, src, start, length, pre=0)`.
    step("snow_step_a_1", 613849, 0.95, 0.55, pre=0.0),
    step("snow_step_a_2", 613849, 1.85, 0.55, pre=0.0),
    step("snow_step_a_3", 613849, 3.55, 0.55, pre=0.0),
    step("snow_step_a_4", 613849, 4.45, 0.60, pre=0.0),
    step("snow_step_a_5", 613849, 6.35, 0.65, pre=0.0),
    step("snow_step_a_6", 613849, 8.25, 0.70, pre=0.0),

    # ---- steps, set B: 432285 (Nimlos, CC0, 41 s, a walk outside, mono-ish; the noise floor is -53..-57 dB in the
    # first 15 s and rises to -40 dB later, so only the first 15 s are used). 20 ms windows, onset = the window that
    # rises 8 dB or more over the last 100 ms from a floor below -52 dB (peaks -2.7..-6.6 dB, 0.4-0.5 s each): onsets
    # at 5.58, 6.74, 8.18, 9.62, 12.72, 14.18 s. Each step is cut from 30 ms before the onset to where its tail meets
    # the floor, before the next small blip (bumps at +0.50 or +0.55 s after most onsets were found with 50 ms RMS
    # windows: 5.58 +0.55, 6.74 +0.50, 9.62 +0.60, 12.72 +0.50, 14.18 +0.55), so each file holds one step only.
    step("snow_step_b_1", 432285, 5.58, 0.50),
    step("snow_step_b_2", 432285, 6.74, 0.44),
    step("snow_step_b_3", 432285, 8.18, 0.54),
    step("snow_step_b_4", 432285, 9.62, 0.54),
    step("snow_step_b_5", 432285, 12.72, 0.46),
    step("snow_step_b_6", 432285, 14.18, 0.46),

    # ---- steps, set C: 378056 (bajko, CC0, 168 s, a series of single steps with digital silence or below -60 dB
    # between them; peaks -15..-18 dB). Onsets by the same rule: 1.58, 3.42, 5.54, 7.24, 11.28, 14.68 s (the one at
    # 12.96 s is 8 dB louder and 9.26 s is only 20 ms long, so neither is used). Cut from 40 ms before the onset
    # (silence before) to the point where the tail is below -50 dB.
    step("snow_step_c_1", 378056, 1.58, 0.55, pre=0.04),
    step("snow_step_c_2", 378056, 3.42, 0.60, pre=0.04),
    step("snow_step_c_3", 378056, 5.54, 0.45, pre=0.04),
    step("snow_step_c_4", 378056, 7.24, 0.50, pre=0.04),
    step("snow_step_c_5", 378056, 11.28, 0.50, pre=0.04),
    step("snow_step_c_6", 378056, 14.68, 0.50, pre=0.04),

    # ---- gate_latch: 710871 (NapierFreesound, CC0, 13.3 s, 96 kHz stereo, a hissy dish recording at about -40 dB
    # RMS). 20 ms windows: the clean onset is at 0.67 s (-48 -> -5 dB peak in two windows) after a stretch of plain
    # hiss; it rings out to about 0.9 s. Cut 0.62..1.10, high-pass 120 Hz against the rumble of the dish.
    # Low-passed at 2.5 kHz: the gate is far away and off screen (the player's play test, 2026-12-10).
    {"name": "gate_latch", "src": 710871, "start": 0.62, "end": 1.10, "channels": 1, "kind": "sfx", "hp": 120, "lp": 2500,
     "fade_in": 0.012, "fade_out": 0.15, "norm": "active", "target_db": -20.0, "peak_cap_db": -2.0, "min": 0.3, "max": 1.0},

    # ---- gate_creak: 593179 (dannydandanshababaloo, CC0, 6.8 s). 100 ms windows: three swings; the first starts
    # with a bang (-8 dB peak at 0.6 s), the second one is a steady creak from 2.2 s to 3.9 s (peak -31 dB, RMS -41),
    # then quiet below -63 dB at 4.0 s. Cut 2.12..4.02 (1.9 s), the swing without the bang.
    # Shortened to 1.10 s (2.12..3.22; 50 ms RMS there stays -40..-46 dB, a steady creak) with a 0.4 s fade-out, and
    # low-passed at 2 kHz (far away).
    {"name": "gate_creak", "src": 593179, "start": 2.12, "end": 3.22, "channels": 1, "kind": "sfx", "hp": 60, "lp": 2000,
     "fade_in": 0.06, "fade_out": 0.40, "norm": "active", "target_db": -22.0, "peak_cap_db": -2.0, "min": 0.9, "max": 1.2},

    # ---- key_unlock: 776567 (SPAudiobooks, CC0, 31.7 s, many key turns). 50 ms windows: one event stands alone
    # between stretches below -60 dB: a click at 13.35 s, a build-up to 13.95 s, the loud part (peak -4 dB) at
    # 13.95..14.45 s, a release down to -56 dB at 14.9 s and quiet after 15.0 s. That reads as one key turning in the
    # lock (assumed, not heard). The game fires `door_unlock` only 0.65 s before `door_open`, so the loud part must
    # come early: the cut starts at 13.50 (the click is left out; 13.50 is quiet, -60 dB) and runs to 14.95 (1.45 s),
    # which puts the loud part 0.45..0.95 s after the cue.
    {"name": "key_unlock", "src": 776567, "start": 13.50, "end": 14.95, "channels": 1, "kind": "sfx", "hp": 60,
     "fade_in": 0.01, "fade_out": 0.25, "norm": "active", "target_db": -20.0, "peak_cap_db": -2.0, "min": 0.5, "max": 2.0},

    # ---- door_open, door_shut: 814857 (MorenaLuz, CC0, 12.2 s, noise floor -86 dB). 100 ms windows: sound from 3.8 s
    # to 5.6 s (the door opening, peak -18 dB, creak), silence below -74 dB until 7.6 s, then 7.6..9.8 s (the door
    # closing, thud with peak -6.5 dB at 9.0 s), silence from 9.9 s. The game shuts its door in 0.9 s from the cue,
    # so the swing before the thud is shortened: door_shut starts at 7.95 (just before the 8.0 s event), which puts
    # the thud 1.05 s after the start; the game plays it at pitch 1.15, so the thud lands at 0.91 s.
    # door_open is shortened to 1.24 s (3.78..5.02; the creak is steady at -30..-37 dB there and runs on to 5.5 s) with
    # a 0.45 s fade-out so that it dies away instead of being cut.
    {"name": "door_open", "src": 814857, "start": 3.78, "end": 5.02, "channels": 1, "kind": "sfx", "hp": 40,
     "fade_in": 0.02, "fade_out": 0.45, "norm": "active", "target_db": -20.0, "peak_cap_db": -2.0, "min": 1.0, "max": 1.3},
    {"name": "door_shut", "src": 814857, "start": 7.95, "end": 9.90, "channels": 1, "kind": "sfx", "hp": 40,
     "fade_in": 0.02, "fade_out": 0.20, "norm": "active", "target_db": -20.0, "peak_cap_db": -2.0, "min": 1.0, "max": 3.0},

    # ---- switch_click: 348224 (tbrook, CC0, 0.122 s). The whole file: a click at 10 ms (peak -1.6 dB at 10 ms
    # windows), under -60 dB from 0.04 s.
    {"name": "switch_click", "src": 348224, "start": 0.0, "end": None, "channels": 1, "kind": "sfx", "hp": 0,
     "fade_in": 0.004, "fade_out": 0.04, "norm": "active", "target_db": -20.0, "peak_cap_db": -2.0, "min": 0.05, "max": 0.5},

    # ---- neon_start: 881763 (Qvantor, CC0, 3.55 s). 100 ms windows: flicker bursts 0..1.2 s, steady buzz 1.2..3.0 s
    # (RMS -14 dB, constant), then it stops. The file starts inside a burst, so a 15 ms fade-in. Cut 0..2.0 s with a
    # long fade-out, so the hum loop can take over from the steady part. Louder buzz than the hum: -26 against -32.
    {"name": "neon_start", "src": 881763, "start": 0.0, "end": 2.0, "channels": 1, "kind": "sfx", "hp": 40,
     "fade_in": 0.015, "fade_out": 0.6, "norm": "full", "target_db": -26.0, "peak_cap_db": -2.0, "min": 1.5, "max": 3.0},

    # ---- neon_hum_loop: 637729 (kyles, CC0, 64.8 s, mono, tonal hum, 2 s RMS windows between -42.6 and -40.3 dB
    # all the way). Section from 37.0 s (a flat stretch: -41.3..-41.5 dB). A hum is tonal, so a crossfade only works
    # when the tail is in phase with the head: a correlation search of the 1.5 s after the section's end against its
    # first 1.5 s, over lengths 14..18 s, found 16.7419 s (correlation 0.89 at 48 kHz, levels within 0.4 %). With
    # that much correlation the linear ("tri") crossfade keeps the level (-0.15 dB at the middle).
    {"name": "neon_hum_loop", "src": 637729, "start": 37.0, "end": None, "channels": 1, "kind": "loop", "hp": 30,
     "loop": (16.7419, 1.5, "tri"), "norm": "full", "target_db": -32.0, "peak_cap_db": -2.0, "min": 10.0, "max": 20.0},

    # No room tone: 761024 (an empty room with a faint air-conditioning hum) was cut as a loop at first, but the user
    # heard it as a hum that does not belong in a wooden clubhouse (2026-12-10). The room is silent until the stove burns.

    # ---- the tunes (CC BY 4.0, credits in "Autoři"): whole pieces, stereo. 431520 starts at full level (the first
    # 4 s of 0.5 s windows are -16..-14 dB RMS) and ends in a -70 dB tail; 866785 starts at -20 dB and fades out over
    # its last 4 s (-22 -> -48 dB). A 30 ms fade-in for both, a long fade-out so neither ends on a cut.
    {"name": "menu_tune", "src": 431520, "start": 0.0, "end": None, "channels": 2, "kind": "tune", "hp": 0,
     "fade_in": 0.03, "fade_out": 1.5, "norm": "full", "target_db": -20.0, "peak_cap_db": -2.0, "min": 200.0, "max": 230.0},
    {"name": "end_tune", "src": 866785, "start": 0.0, "end": None, "channels": 2, "kind": "tune", "hp": 0,
     "fade_in": 0.03, "fade_out": 1.0, "norm": "full", "target_db": -20.0, "peak_cap_db": -2.0, "min": 135.0, "max": 150.0},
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


def graph(spec: dict, src_duration: float, cut: bool = True) -> str:
    """The ffmpeg filter graph that makes the (not yet scaled) sound; its output label is [out]."""
    start = spec["start"]
    hp = ",highpass=f=%g" % spec["hp"] if spec["hp"] else ""
    if spec.get("lp"):
        hp += ",lowpass=f=%g" % spec["lp"]      # a mild low-pass: softer, or far away (gate)
    if spec["kind"] == "loop":
        length, xfade, curve = spec["loop"]
        if not cut:      # selftest: the same section without the cross-fade
            return "[0:a]atrim=start=%.5f:end=%.5f,asetpts=PTS-STARTPTS%s[out]" % (start, start + length, hp)
        return (
            "[0:a]atrim=start=%.5f:end=%.5f,asetpts=PTS-STARTPTS%s,asplit=3[m1][m2][m3];"
            "[m1]atrim=start=0:end=%.5f,asetpts=PTS-STARTPTS,afade=t=in:st=0:d=%.5f:curve=%s[h];"
            "[m2]atrim=start=%.5f:end=%.5f,asetpts=PTS-STARTPTS,afade=t=out:st=0:d=%.5f:curve=%s[t];"
            "[h][t]amix=inputs=2:duration=longest:normalize=0[x];"
            "[m3]atrim=start=%.5f:end=%.5f,asetpts=PTS-STARTPTS[b];"
            "[x][b]concat=n=2:v=0:a=1[out]"
        ) % (start, start + length + xfade, hp, xfade, xfade, curve, length, length + xfade, xfade, curve, xfade, length)
    end = spec["end"] if spec["end"] is not None else src_duration
    length = end - start
    fades = "afade=t=in:st=0:d=%.5f:curve=qua,afade=t=out:st=%.5f:d=%.5f:curve=qua" % (
        spec["fade_in"], length - spec["fade_out"], spec["fade_out"])
    return "[0:a]atrim=start=%.5f:end=%.5f,asetpts=PTS-STARTPTS%s,%s[out]" % (start, end, hp, fades)


def ffmpeg_args(path: str, filter_graph: str, channels: int) -> list[str]:
    return ["ffmpeg", "-v", "error", "-y", "-i", path, "-filter_complex", filter_graph, "-map", "[g]" if "[g]" in filter_graph else "[out]",
            "-ac", str(channels), "-ar", str(RATE)]


def decode(args: list[str]) -> array.array:
    proc = subprocess.run(args + ["-f", "f32le", "-"], capture_output=True)
    if proc.returncode != 0:
        raise RuntimeError(proc.stderr.decode(errors="replace"))
    samples = array.array("f")
    samples.frombytes(proc.stdout)
    return samples


def peak_of(samples: array.array) -> float:
    return max(max(samples), -min(samples))


def rms_of(samples) -> float:
    return math.sqrt(sum(x * x for x in samples) / max(len(samples), 1))


def active_rms(samples: array.array, channels: int) -> float:
    """RMS of the 50 ms windows within 24 dB (in power) of the loudest one."""
    window = int(0.05 * RATE) * channels
    energies = []
    for index in range(0, len(samples) - window + 1, window):
        energies.append(sum(x * x for x in samples[index:index + window]))
    if not energies:
        return rms_of(samples)
    loud = max(energies)
    kept = [e for e in energies if e >= loud * 10 ** (-24.0 / 10.0)]
    return math.sqrt(sum(kept) / (len(kept) * window))


def seam_problems(samples: array.array, channels: int, xfade: float) -> list[str]:
    """A loop's last frame must flow into its first one, and the cross-faded start must keep its level."""
    problems = []
    frames = len(samples) // channels
    for channel in range(channels):
        mine = samples[channel::channels]
        diffs = [mine[i + 1] - mine[i] for i in range(frames - 1)]
        typical = rms_of(diffs)
        step = abs(mine[0] - mine[-1])
        if step > 4.0 * typical + 1e-5:
            problems.append("channel %d: the step across the seam is %.5f, a normal step is %.5f (rms)" % (channel, step, typical))
    # The cross-faded start must not dip or bump beyond what the rest of the loop does by itself (wind and hum
    # drift by several dB over half a second): its 0.5 s windows stay within 1 dB of the range of the other windows.
    window = int(0.5 * RATE) * channels
    zone = int(xfade * RATE) * channels
    rest = [db(rms_of(samples[i:i + window])) for i in range(zone, len(samples) - window + 1, window // 2)]
    low, high = min(rest) - 1.0, max(rest) + 1.0
    for index in range(0, zone - window + 1, window // 2):
        local = db(rms_of(samples[index:index + window]))
        if not low <= local <= high:
            problems.append("the cross-faded start at %.2f s is %.1f dB, the rest of the loop stays within %.1f..%.1f dB" % (
                index / channels / RATE, local, low, high))
    return problems


def edge_problems(samples: array.array, channels: int) -> list[str]:
    count = int(EDGE_SEC * RATE) * channels
    problems = []
    for label, part in (("first", samples[:count]), ("last", samples[-count:])):
        if db(peak_of(part)) > EDGE_LIMIT_DB:
            problems.append("the %s 2 ms reach %.1f dBFS (a click)" % (label, db(peak_of(part))))
    return problems


def build(spec: dict, raw_dir: str, failures: list[str]) -> None:
    name = spec["name"]
    path = source_path(raw_dir, spec["src"])
    duration = probe_duration(path)
    channels = spec["channels"]
    out_dir = MUSIC_DIR if spec["kind"] == "tune" else SFX_DIR
    out_path = os.path.join(out_dir, name + ".ogg")
    os.makedirs(out_dir, exist_ok=True)
    core = graph(spec, duration)
    cut = decode(ffmpeg_args(path, core, channels))
    level = active_rms(cut, channels) if spec["norm"] == "active" else rms_of(cut)
    gain = spec["target_db"] - db(level)
    limited = ""
    room = spec["peak_cap_db"] - db(peak_of(cut))
    if gain > room:
        gain = room
        limited = " (limited by the peak)"
    full = core + ";[out]volume=%.4fdB[g]" % gain
    args = ffmpeg_args(path, full, channels) + ["-c:a", "libvorbis", "-q:a", str(QUALITY), "-fflags", "+bitexact",
                                                "-flags:a", "+bitexact", "-map_metadata", "-1", out_path]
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
    samples = decode(["ffmpeg", "-v", "error", "-i", out_path])      # the file's own channels and rate
    length = len(samples) / channels / RATE
    if not spec["min"] <= length <= spec["max"]:
        problems.append("length %.2f s is outside %.1f..%.1f s" % (length, spec["min"], spec["max"]))
    peak = db(peak_of(samples))
    if peak > PEAK_LIMIT_DB:
        problems.append("peak %.2f dBFS is over %.1f" % (peak, PEAK_LIMIT_DB))
    if spec["kind"] == "loop":
        problems += seam_problems(samples, channels, spec["loop"][1])
    else:
        problems += edge_problems(samples, channels)
    if spec["kind"] == "loop":
        span = "%.2f-%.2f s" % (spec["start"], spec["start"] + spec["loop"][0] + spec["loop"][1])
    else:
        span = "%.3f-%.3f s" % (spec["start"], spec["end"] if spec["end"] is not None else duration)
    print("ARRIVAL %-18s src %d [%s]  %6.2f s  %d ch  peak %6.2f dBFS  rms %6.2f dBFS  gain %+.1f dB%s" % (
        name + ".ogg", spec["src"], span, length, channels, peak, db(rms_of(samples)), gain, limited))
    for problem in problems:
        failures.append("%s: %s" % (name, problem))


def selftest(raw_dir: str) -> int:
    """The loop check must reject a hard cut of the wind (no cross-fade)."""
    spec = next(s for s in SPECS if s["name"] == "wind_loop")
    path = source_path(raw_dir, spec["src"])
    samples = decode(ffmpeg_args(path, graph(spec, probe_duration(path), cut=False), 2))
    problems = seam_problems(samples, 2, spec["loop"][1])
    print("SELFTEST hard-cut wind loop: %d problem(s): %s" % (len(problems), "; ".join(problems)))
    return 0 if problems else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--raw", default=DEFAULT_RAW)
    parser.add_argument("--selftest", action="store_true")
    options = parser.parse_args()
    if options.selftest:
        return selftest(options.raw)
    failures: list[str] = []
    for spec in SPECS:
        try:
            build(spec, options.raw, failures)
        except Exception as error:      # a missing source file or a failed ffmpeg run
            failures.append("%s: %s" % (spec["name"], error))
    if failures:
        print("ARRIVAL_AUDIO_FAIL %d problem(s):\n  %s" % (len(failures), "\n  ".join(failures)))
        return 1
    print("ARRIVAL_AUDIO_OK %d files" % len(SPECS))
    return 0


if __name__ == "__main__":
    sys.exit(main())
