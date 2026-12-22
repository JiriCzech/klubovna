"""Starts 2 to 4 copies of the game on this computer and lets them play together (`NetAutotest`).

    python tools/run_net_check.py [--count 2] [--mode new|turn] [--part NAME] [--window] [--exe PATH] --out DIR

Prints every copy's result and NET_CHECK_OK / NET_CHECK_FAIL. `--window` shows the games side by side and saves
screenshots; without it they run headless.
"""
from __future__ import annotations

import argparse
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = ROOT.parent.parent / "Godot" / "Godot_v4.7.2-stable_win64_console.exe"
NOISE = ("SCRIPT ERROR", "ERROR:", "Parse Error", "USER ERROR")
# The copies quit in the middle of a game, so Godot counts what was still in use. Nothing that happened in play.
AT_EXIT = ("resources still in use at exit", "Pages in use exist at exit", "RID allocations of type")


def main() -> int:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    parser = argparse.ArgumentParser()
    parser.add_argument("--count", type=int, default=2)
    parser.add_argument("--mode", default="new")
    parser.add_argument("--part", default="", help="only this part of the evening (NetStoryTest.run); empty = all")
    parser.add_argument("--port", type=int, default=24891, help="two checks at once need two ports")
    parser.add_argument("--window", action="store_true")
    parser.add_argument("--project", default=str(ROOT / "godot"), help="another copy of the project")
    parser.add_argument("--exe", help="an exported game instead of the project")
    parser.add_argument("--out", required=True)
    parser.add_argument("--timeout", type=int, default=300)
    args = parser.parse_args()
    out = Path(args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    running = []
    for slot in range(1, args.count + 1):
        command = [args.exe] if args.exe else [str(GODOT), "--path", args.project]
        if args.window:
            command += ["--windowed", "--resolution", "960x540", "--position", f"{20 + 980 * ((slot - 1) % 2)},{40 + 560 * ((slot - 1) // 2)}"]
        else:
            command += ["--headless"]
        command += ["--", f"--net-test={out}", f"--net-role={'host' if slot == 1 else 'join'}", f"--net-slot={slot}",
                    f"--net-count={args.count}", f"--net-port={args.port}", f"--net-mode={args.mode}",
                    f"--net-part={args.part}"]
        log = open(out / f"player{slot}.log", "w", encoding="utf-8")
        running.append((slot, subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT), log))
        time.sleep(1.0)
    end = time.time() + args.timeout
    fine = True
    # One copy that failed leaves the others waiting for nothing: they get a few seconds, no more.
    while time.time() < end and any(process.poll() is None for _, process, _ in running):
        if any(process.poll() not in (None, 0) for _, process, _ in running):
            end = min(end, time.time() + 6.0)
            break
        if any("Parse Error" in Path(log.name).read_text(encoding="utf-8", errors="replace") for _, _, log in running):
            end = time.time() + 1.0          # a script does not compile: nothing to wait for
            break
        time.sleep(0.3)
    for slot, process, log in running:
        try:
            code = process.wait(max(end - time.time(), 1))
        except subprocess.TimeoutExpired:
            # The console program starts the game as its child: both have to go.
            subprocess.run(["taskkill", "/F", "/T", "/PID", str(process.pid)], capture_output=True)
            code = "timeout"
        log.close()
        text = (out / f"player{slot}.log").read_text(encoding="utf-8", errors="replace")
        result = [line for line in text.splitlines() if line.startswith(("NET_OK", "NET_FAIL"))]
        errors = [line for line in text.splitlines() if any(word in line for word in NOISE)
                  and not any(word in line for word in AT_EXIT)]
        print(f"player {slot}: exit {code} {result[-1] if result else 'no result'}; {len(errors)} errors")
        for line in errors[:8]:
            print("   ", line[:220])
        fine = fine and code == 0 and not errors
    print("NET_CHECK_OK" if fine else "NET_CHECK_FAIL", out)
    return 0 if fine else 1


if __name__ == "__main__":
    sys.exit(main())
