"""Cuts the sounds of the fight outside (the dead, the pistol, impacts, the shotgun) out of raw Freesound previews.

    python tools/build_fight_audio.py [--raw <dir with the raw .ogg files>]

Reads  <repo>/../klubovna-progress/freesound/<id>_*.ogg   (read-only; manifest.json there lists author and licence)
Writes <repo>/godot/assets/sounds/fight/*.ogg   (OGG Vorbis q5, 44.1 kHz, mono)

The cutting, the gain and the checks are those of `build_police_audio.py` (`build()`): every cut is scaled to a
-1.5 dBFS peak, encoded, decoded again and checked (stream, length, peak, quiet first and last 2 ms).

Nobody listened to the sources. Every cut point comes from a measurement of 2026-12-13: the 10 ms RMS of each raw
file, a segment being a run louder than 30 dB under the file's loudest window, runs closer than 0.12 s joined
(`klubovna-progress/assets_venku_candidates.md` lists the sources). A voice is cut from 0.03 s before its segment to
0.10 s after it; a hit or a click from 0.02 s before. The seven hits of 423301 were placed from its 20 ms RMS (a
swish rises for about 0.2 s before each hit; the cut starts 0.08 s before the peak so the hit comes at once).

Not cut: 732390 (one voice without pauses, quietest tenth of its windows at -31.6 dBFS: kept raw for the far crowd
of step V2) and 213925 (a ricochet with the shot itself in it).

Two sources are clipped and overshoot after the Vorbis encode, so they are cut to a lower peak (`peak=-4.0`). Six
files come from sources that begin at the sound's onset; their first 2 ms are not checked (`raw_onset`): fading them
in longer would eat the hit itself.

Prints one FIGHT line per file and FIGHT_AUDIO_OK <n> files, or FIGHT_AUDIO_FAIL and exit code 1.
"""

import argparse
import os
import sys

import build_police_audio as cutter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "godot", "assets", "sounds", "fight")

# kind: (fade in, fade out, seconds taken before the segment, seconds kept after it)
KINDS: dict[str, tuple] = {
    "voice": (0.012, 0.06, 0.03, 0.10),
    "hit": (0.004, 0.03, 0.02, 0.04),
    "tail": (0.004, 0.25, 0.02, 0.30),
}


def cut(name: str, src: int, seg_start: float, seg_end: float, kind: str, **more) -> dict:
    """One file from one measured segment [seg_start, seg_end) of source `src`. `more`: fi, peak, raw_onset."""
    fade_in, fade_out, before, after = KINDS[kind]
    fade_in = more.pop("fi", fade_in)
    start = max(0.0, seg_start - before)
    length = seg_end + after - start
    spec: dict = {"name": name, "parts": [cutter.part(src, start, length)], "ch": 1, "fi": fade_in, "fo": fade_out,
                  "min": max(0.05, length - 0.35), "max": length + 0.05}
    spec.update(more)
    return spec


def series(prefix: str, src: int, segments: list[tuple], kind: str, digits: int = 1, **more) -> list[dict]:
    return [cut("%s_%0*d" % (prefix, digits, index + 1), src, a, b, kind, **more) for index, (a, b) in enumerate(segments)]


SPECS: list[dict] = (
    # ---- the dead: idle voices
    series("z_groan", 847400, [(5.16, 6.34), (6.48, 7.13), (7.57, 8.11), (9.42, 9.86), (11.12, 11.56), (14.49, 15.75),
                               (20.09, 20.84), (21.49, 22.95)], "voice", 2)
    + [cut("z_groan_09", 594010, 0.00, 0.76, "voice")]
    + series("z_growl", 769200, [(2.28, 3.73), (5.00, 6.40), (8.80, 10.14), (11.87, 13.19), (14.52, 15.52), (21.40, 22.85),
                                 (24.07, 25.01), (26.22, 27.44)], "voice", 2)
    + [cut("z_gargle_1", 445991, 0.00, 1.08, "voice"), cut("z_gargle_2", 445992, 0.02, 1.59, "voice"),
       cut("z_growl_long", 804460, 0.00, 4.67, "voice"), cut("z_moan_long", 643766, 0.09, 4.31, "voice")]
    + series("z_snarl", 341523, [(5.10, 7.48), (13.00, 14.87), (17.48, 21.49), (31.47, 33.80)], "voice")
    # ---- the dead: hit, attack, death, the runner's screech, the bite
    + [cut("z_hit_1", 555424, 0.08, 1.52, "voice"), cut("z_hit_2", 555422, 0.02, 0.25, "voice"),
       cut("z_hit_3", 555421, 0.02, 0.41, "voice"), cut("z_hit_4", 555426, 0.05, 0.54, "voice"),
       cut("z_hit_5", 555425, 0.00, 0.54, "voice"), cut("z_hit_6", 555419, 0.06, 0.60, "voice"),
       cut("z_hit_7", 452343, 0.06, 1.41, "voice"),
       cut("z_attack_1", 560594, 0.03, 1.40, "voice"), cut("z_attack_2", 560590, 0.00, 0.95, "voice", fi=0.02),
       cut("z_attack_3", 452320, 0.26, 0.93, "voice"), cut("z_attack_4", 452325, 0.06, 1.72, "voice"),
       cut("z_attack_5", 452324, 0.04, 1.50, "voice"),
       cut("z_death_1", 452329, 0.07, 2.17, "voice"), cut("z_death_2", 452337, 0.09, 1.35, "voice"),
       cut("z_screech_1", 542010, 0.17, 0.85, "voice"), cut("z_screech_2", 669715, 0.10, 3.36, "voice")]
    + series("bite", 655706, [(0.27, 1.56), (2.09, 2.93), (4.65, 5.50), (7.45, 8.26)], "voice")
    # ---- the pistol
    + [cut("shot_crack", 828786, 0.00, 0.65, "tail"), cut("shot_body", 344143, 0.02, 0.51, "tail", peak=-4.0)]
    + series("shot_var", 731942, [(0.80, 1.23), (3.71, 4.25), (5.58, 6.01), (8.18, 8.79), (9.38, 9.83)], "tail")
    + [cut("shot_tail_out", 541164, 0.03, 2.11, "tail"), cut("shot_far", 385812, 0.02, 0.50, "tail"),
       cut("mag_in_1", 455921, 0.09, 0.35, "hit"), cut("mag_out_1", 455923, 0.02, 0.27, "hit"),
       cut("mag_in_2", 455923, 0.91, 1.18, "hit"), cut("clip_out", 812532, 0.07, 0.27, "hit"),
       cut("slide_rack", 812532, 0.83, 1.50, "hit"), cut("slide_release", 711555, 0.00, 0.33, "hit"),
       cut("casing_wood", 773859, 0.00, 1.17, "hit"), cut("casing_soft_1", 778028, 0.00, 0.10, "hit", raw_onset=True),
       cut("casing_soft_2", 778024, 0.00, 0.10, "hit", raw_onset=True), cut("casing_roll", 778014, 0.00, 0.59, "hit", raw_onset=True)]
    # ---- impacts
    + series("hit_flesh", 423301, [(0.12, 0.23), (1.14, 1.30), (1.52, 1.64), (2.22, 2.43)], "hit", fi=0.010)
    + [cut("hit_flesh_5", 641040, 0.01, 0.78, "hit"),
       cut("hit_head_1", 511194, 0.05, 0.44, "hit"), cut("hit_head_2", 660769, 0.00, 0.18, "hit"),
       cut("hit_ground", 789388, 0.02, 0.72, "hit"), cut("hit_glass", 406261, 0.00, 0.54, "tail", raw_onset=True),
       cut("ricochet_1", 148840, 0.43, 1.14, "hit"), cut("ricochet_2", 148840, 1.36, 1.77, "hit"),
       cut("ricochet_3", 30932, 0.98, 1.17, "tail"), cut("ricochet_4", 30932, 1.62, 1.84, "tail")]
    # ---- the shotgun (step V5)
    + [cut("shotgun_shot_1", 564480, 0.01, 0.45, "tail"), cut("shotgun_shot_2", 882375, 0.00, 1.18, "tail", peak=-4.0, raw_onset=True),
       cut("shotgun_pump_1", 449612, 0.00, 0.44, "hit", raw_onset=True), cut("shotgun_pump_2", 449614, 0.00, 0.48, "hit")]
    + series("shell_in", 728613, [(0.08, 0.34), (1.10, 1.38), (1.53, 1.84)], "hit")
    + [cut("shell_drop", 773860, 0.00, 0.95, "hit")]
)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--raw", default=cutter.DEFAULT_RAW)
    options = parser.parse_args()
    cutter.OUT_DIR = OUT_DIR
    cutter.LABEL = "FIGHT"
    os.makedirs(OUT_DIR, exist_ok=True)
    names = [spec["name"] for spec in SPECS]
    failures: list[str] = ["%s: the name is used twice" % name for name in sorted(set(names)) if names.count(name) > 1]
    for spec in SPECS:
        try:
            cutter.build(spec, options.raw, failures)
        except Exception as error:      # a missing source file or a failed ffmpeg run
            failures.append("%s: %s" % (spec["name"], error))
    if failures:
        print("FIGHT_AUDIO_FAIL %d problem(s):\n  %s" % (len(failures), "\n  ".join(failures)))
        return 1
    print("FIGHT_AUDIO_OK %d files" % len(SPECS))
    return 0


if __name__ == "__main__":
    sys.exit(main())
