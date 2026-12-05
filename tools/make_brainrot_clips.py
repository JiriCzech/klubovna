"""Records the placeholder clips of BrainRot TV and writes the feed.

    python tools/make_brainrot_clips.py [--godot PATH]

Runs the small Godot project tools/brainrot_clips once per clip with Movie Maker (360 x 640, 30 fps,
5 s, Ogg Theora + Vorbis) into godot/assets/brainrot/, then writes godot/assets/brainrot/feed.json.
The real BrainRot content replaces these files later (see the Antigravity prompt in the progress folder).
Prints one CLIP line per file and CLIPS_OK <count>, or exits with 1.
"""

import argparse
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CLIP_PROJECT = ROOT / "tools" / "brainrot_clips"
OUT = ROOT / "godot" / "assets" / "brainrot"
DEFAULT_GODOT = ROOT.parent.parent / "Godot" / "Godot_v4.7.2-stable_win64_console.exe"
FPS = 30
SECONDS = 5

CLIPS = [
    {"id": 1, "file": "br_001_toustovac_diskoteka.ogv", "title": "Když toustovač zjistí, že je pátek",
     "channel": "kuchynske_vibes", "likes": 48200},
    {"id": 2, "file": "br_002_kamna_drepy.ogv", "title": "Kamna dělají dřepy, než se zatopí",
     "channel": "fit_spotrebice", "likes": 1260},
    {"id": 3, "file": "br_003_kaktus_bubny.ogv", "title": "Kaktus v brýlích a tři bubny",
     "channel": "pouzdro_na_beaty", "likes": 731500},
]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--godot", type=Path, default=DEFAULT_GODOT)
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    feed = {"clips": []}
    for clip in CLIPS:
        target = OUT / clip["file"]
        command = [str(args.godot), "--path", str(CLIP_PROJECT), "--write-movie", str(target), "--fixed-fps", str(FPS),
                   "--quit-after", str(FPS * SECONDS), "--", f"--clip={clip['id']}"]
        result = subprocess.run(command, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=180)
        if result.returncode != 0 or not target.exists() or target.stat().st_size < 10000:
            print(f"CLIPS_FAIL {clip['file']} (exit {result.returncode})\n{result.stdout[-1500:]}\n{result.stderr[-1500:]}")
            return 1
        print(f"CLIP {clip['file']} {target.stat().st_size} bytes")
        feed["clips"].append({key: clip[key] for key in ("file", "title", "channel", "likes")})
    (OUT / "feed.json").write_text(json.dumps(feed, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"CLIPS_OK {len(CLIPS)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
