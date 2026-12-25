"""Runs the project's checks and writes their logs to an output folder.

    python tools/run_checks.py --out DIR [--mode MODE] [--godot PATH] [--project DIR] [--jobs N]

Steps without a window do not depend on each other and run --jobs at a time (4); the steps with a window
run one by one after them, because they measure time and take pictures.

Every mode first compiles all game scripts with the debugger (tests/script_warnings_test.gd) and
fails on any GDScript warning; the windowed autotests do not show warnings. Then, by MODE:
    warnings  nothing more
    headless  card rules, card art, rule invariant, phone, social, evening, arcade/PC, gramophone and zombie finale
              logic tests, the character generator test (no window)
    game      the game autotest (window)
    phone     phone logic tests and only the phone part of the game autotest (window)
    social    the friends' moods and table talk logic test
    evening   the evening logic test and only the arrival part of the game autotest (window)
    stations  the arcade/PC logic test and only the arcade and PC part of the game autotest (window)
    devices   the gramophone logic test and only the room controls and gramophone part of the game autotest (window)
    creator   the character generator test and the creator autotest (window)
    finale    the zombie finale logic test and the finale autotest (window)
    window    card hold look-check, game autotest, room look-check, wardrobe line-up, creator autotest,
              finale autotest (window)
    room      the friends' talk and the stove logic tests, then the side tests of the plain solo evening
              (ROOM_SIDES: throwing, the card box, a mug, standing up in the blackout, the friends' way, the
              room's reactions, the stove's heat, tea for a friend, the gramophone's volume, a broken mug, boarding
              a window, the friends by their sheets; window, about 2 minutes each), none of them in "all"
    all       headless and window (default)
    fight     what the shooting and the dead depend on, none of it in "all": the finale logic and fight voices
              tests, then the range, the turn of the evening, the crate and the policeman, the night's props (window)
    building  what depends on the room's and the yard's shape, most of it not in "all": the evening and arcade/PC
              logic tests, the arrival, the arcade and PC, the turn, the policeman, the night's props, the room
              look-check and the three outside look-checks (window). The devices part is left out: its lights-off
              check fails when it runs alone, with a cold stove.

Writes one log per step and summary.txt into DIR (pictures of the window steps into subfolders).
The last line of summary.txt is CHECKS_OK (exit code 0) or CHECKS_FAIL (exit code 1). It fails on a
non-zero exit or a timeout of any step, on any _FAIL, FAILED, SCRIPT ERROR or ERROR line in the
logs, and when the warnings test did not report SCRIPT_WARNINGS_OK.
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "godot"
DEFAULT_GODOT = ROOT.parent.parent / "Godot" / "Godot_v4.7.2-stable_win64_console.exe"
WINDOW = ["--resolution", "1280x720"]
# Side tests of the room that start the plain solo evening (tests/<name>_side.gd); the mode "room" runs them.
ROOM_SIDES = ["throw", "box", "mug", "blackout_stand", "friend_way", "reactions", "heat", "serve", "volume", "break", "boards", "friends"]

# name: (timeout in seconds, Godot arguments after --path; "{out}" is the step's picture folder)
STEPS: dict[str, tuple[int, list[str]]] = {
    # -d: only a run with the debugger reports GDScript warnings.
    "warnings": (170, ["--headless", "-d", "--script", "res://tests/script_warnings_test.gd"]),
    "rules": (170, ["--headless", "--script", "res://tests/card_rules_test.gd"]),
    "art": (170, ["--headless", "--script", "res://tests/card_art_test.gd"]),
    "invariants": (300, ["--headless", "--script", "res://tests/card_rules_invariants_test.gd"]),
    "phone_logic": (170, ["--headless", "--script", "res://tests/phone_logic_test.gd"]),
    "phone_net": (170, ["--headless", "--script", "res://tests/phone_net_test.gd"]),
    "social_logic": (170, ["--headless", "--script", "res://tests/social_logic_test.gd"]),
    "friend_sheets": (100, ["--headless", "--script", "res://tests/friend_sheets_test.gd"]),
    "evening_logic": (170, ["--headless", "--script", "res://tests/evening_logic_test.gd"]),
    "characters": (170, ["--headless", "--script", "res://tests/character_generator_test.gd"]),
    "arcade_logic": (170, ["--headless", "--script", "res://tests/arcade_logic_test.gd"]),
    "gramophone_logic": (170, ["--headless", "--script", "res://tests/gramophone_logic_test.gd"]),
    "stove_logic": (100, ["--headless", "--script", "res://tests/stove_logic_test.gd"]),
    "finale_logic": (170, ["--headless", "--script", "res://tests/finale_logic_test.gd"]),
    "intro_logic": (170, ["--headless", "--script", "res://tests/intro_logic_test.gd"]),
    "fight_audio": (170, ["--headless", "--script", "res://tests/fight_audio_test.gd"]),
    "fight_table": (170, ["--headless", "--script", "res://tests/fight_table_test.gd"]),
    "fight_weight": (170, ["--headless", "--script", "res://tests/fight_weight_test.gd"]),
    "fight_waves": (170, ["--headless", "--script", "res://tests/fight_waves_test.gd"]),
    "card_mirror": (400, ["--headless", "--script", "res://tests/card_mirror_test.gd"]),
    "night_mirror": (170, ["--headless", "--fixed-fps", "60", "--script", "res://tests/night_mirror_test.gd"]),
    "fight_mirror": (400, ["--headless", "--script", "res://tests/fight_mirror_test.gd"]),
    "hold": (170, [*WINDOW, "--script", "res://tests/card_hold_look.gd", "--", "--out={out}"]),
    "auto": (850, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--autotest={out}"]),
    "lookdev": (300, ["res://scenes/room/clubhouse_lookdev.tscn", *WINDOW, "--", "--autotest={out}"]),
    "wardrobe": (300, ["res://scenes/harness/wardrobe_lineup.tscn", *WINDOW, "--", "--out={out}"]),
    "phone": (300, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--phone-test={out}"]),
    "arrival": (170, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--arrival-test={out}"]),
    "stations": (240, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--station-test={out}"]),
    "devices": (300, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--devices-test={out}"]),
    "creator": (300, ["res://scenes/creator/character_creator.tscn", *WINDOW, "--", "--autotest={out}"]),
    "finale": (360, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--evening-fight-test={out}"]),
    "range": (300, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--range-test={out}"]),
    "threat": (180, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--threat-test={out}"]),
    "grab": (240, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--grab-test={out}"]),
    "turn": (400, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--turn-test={out}"]),
    "police": (400, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--police-test={out}"]),
    "night_props": (300, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--night-props-test={out}"]),
    "side_tea": (170, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--side-test=res://tests/tea_side.gd", "--side-out={out}"]),
    "side_tea_close": (170, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--side-test=res://tests/tea_close_side.gd", "--side-out={out}"]),
    "side_records": (170, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--side-test=res://tests/records_side.gd", "--side-out={out}"]),
    "side_seat": (170, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--side-test=res://tests/seat_side.gd", "--side-out={out}"]),
    "side_camera_mode": (170, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--side-test=res://tests/camera_mode_side.gd", "--side-out={out}"]),
    "side_car": (170, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--side-test=res://tests/car_side.gd", "--side-out={out}", "--start=turn"]),
    "side_night_mist": (170, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--side-test=res://tests/night_mist_side.gd", "--side-out={out}", "--start=turn"]),
    **{"side_%s" % name: (240, ["res://scenes/game/clubhouse.tscn", *WINDOW, "--", "--side-test=res://tests/%s_side.gd" % name, "--side-out={out}"])
       for name in ROOM_SIDES},
    "outside": (400, [*WINDOW, "--script", "res://tests/outside_evening_look.gd", "--", "--out={out}"]),
    "front_window": (300, [*WINDOW, "--script", "res://tests/front_window_outside_look.gd", "--", "--out={out}"]),
    "title": (300, [*WINDOW, "--script", "res://tests/title_look.gd", "--", "--out={out}"]),
}
MODES: dict[str, list[str]] = {
    "warnings": ["warnings"],
    "headless": ["warnings", "rules", "art", "invariants", "phone_logic", "phone_net", "social_logic", "friend_sheets", "evening_logic", "arcade_logic", "gramophone_logic",
                 "stove_logic", "finale_logic", "intro_logic", "fight_audio", "fight_table", "fight_weight", "fight_waves", "card_mirror", "night_mirror", "fight_mirror", "characters"],
    "game": ["warnings", "auto"],
    "phone": ["warnings", "phone_logic", "phone_net", "phone"],
    "window": ["warnings", "hold", "auto", "lookdev", "wardrobe", "creator", "finale"],
    "creator": ["warnings", "characters", "creator"],
    "social": ["warnings", "social_logic"],
    "evening": ["warnings", "evening_logic", "arrival"],
    "stations": ["warnings", "arcade_logic", "stations"],
    "devices": ["warnings", "gramophone_logic", "devices"],
    "finale": ["warnings", "finale_logic", "finale"],
    "room": ["warnings", "social_logic", "friend_sheets", "stove_logic", *["side_%s" % name for name in ROOM_SIDES]],
    "all": ["warnings", "rules", "art", "invariants", "phone_logic", "phone_net", "social_logic", "friend_sheets", "evening_logic", "arcade_logic", "gramophone_logic",
            "stove_logic", "finale_logic", "intro_logic", "fight_table", "fight_weight", "fight_waves", "card_mirror", "night_mirror", "fight_mirror", "characters", "hold", "auto", "lookdev", "wardrobe", "creator", "finale"],
    "fight": ["warnings", "finale_logic", "fight_audio", "fight_table", "fight_weight", "fight_waves", "night_mirror", "fight_mirror", "range", "threat", "grab", "turn", "police", "night_props", "finale"],
    "sides": ["warnings", "side_tea", "side_tea_close", "side_records", "side_seat", "side_camera_mode", "side_car", "side_night_mist"],
    "building": ["warnings", "evening_logic", "arcade_logic", "arrival", "stations", "turn", "police", "night_props", "lookdev",
                 "outside", "front_window", "title"],
}
WITH_PICTURES = {"hold", "auto", "lookdev", "wardrobe", "phone", "creator", "stations", "devices", "finale", "range", "threat", "grab", "turn",
                 "police", "night_props", "outside", "front_window", "title",
                 "side_tea", "side_tea_close", "side_records", "side_seat", "side_camera_mode", "side_car", "side_night_mist",
                 *["side_%s" % name for name in ROOM_SIDES]}
RESULT_LINE = re.compile(
    r"SCRIPT_WARNINGS_OK|CARD_TESTS_OK|CARD_ART_OK|CARD_HOLD_OK|CARD_INVARIANTS_OK|GAME_OK|LOOKDEV_OK"
    r"|WARDROBE_OK|PHONE_LOGIC_OK|PHONE_NET_OK|PHONE_OK|SOCIAL_LOGIC_OK|EVENING_LOGIC_OK|ARRIVAL_OK|CHARACTER_GEN_OK|CREATOR_AUTOTEST_OK"
    r"|ARCADE_LOGIC_OK|STATION_OK|GRAMOPHONE_LOGIC_OK|STOVE_LOGIC_OK|DEVICES_OK|FINALE_LOGIC_OK|FINALE_OK|INTRO_LOGIC_OK"
    r"|FIGHT_VOICES_OK|FIGHT_TABLE_OK|FIGHT_WEIGHT_OK|FIGHT_WAVES_OK|CARD_MIRROR_OK|NIGHT_MIRROR_OK|FIGHT_MIRROR_OK|RANGE_OK|THREAT_OK|GRAB_OK|EVENING_FIGHT_OK|TURN_OK|POLICE_OK|NIGHT_PROPS_OK|OUTSIDE_EVENING_OK|FRONT_WINDOW_OUTSIDE_LOOK_OK|TITLE_LOOK_OK|SIDE_OK"
    r"|_FAIL|FAILED|SCRIPT ERROR|^ERROR|^  (warning|error) res://")
FAULT_LINE = re.compile(r"_FAIL|FAILED|SCRIPT ERROR|^ERROR")


def run_step(godot: Path, project: Path, name: str, out: Path) -> tuple[str, list[str]]:
    """Runs one step; returns its exit code as text ("timeout" after the time limit) and its result lines."""
    timeout, args = STEPS[name]
    pictures = out / name
    if name in WITH_PICTURES:
        pictures.mkdir(parents=True, exist_ok=True)
    args = [arg.replace("{out}", pictures.as_posix()) for arg in args]
    log = out / f"{name}.log"
    with log.open("wb") as sink:
        try:
            # The "q" answers the -d debugger prompt after a compile error, which would otherwise wait
            # for input forever; the other steps get no input.
            done = subprocess.run([str(godot), "--path", str(project), *args], stdout=sink,
                                  stderr=subprocess.STDOUT, input=b"q\n" if name == "warnings" else b"",
                                  timeout=timeout)
            code = str(done.returncode)
        except subprocess.TimeoutExpired:
            code = "timeout"
    lines = log.read_text(encoding="utf-8", errors="replace").splitlines()
    return code, [line.rstrip() for line in lines if RESULT_LINE.search(line)]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", type=Path, required=True, help="folder for the logs and pictures")
    parser.add_argument("--mode", choices=sorted(MODES), default="all")
    parser.add_argument("--godot", type=Path, default=DEFAULT_GODOT)
    parser.add_argument("--project", type=Path, default=PROJECT, help="another copy of the Godot project")
    parser.add_argument("--jobs", type=int, default=4, help="how many steps without a window run at a time")
    args = parser.parse_args()
    if not args.godot.is_file():
        print(f"CHECKS_FAIL Godot not found: {args.godot}")
        return 1
    out: Path = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)

    summary: list[str] = []
    results: list[str] = []
    failed = False
    names = MODES[args.mode]
    quiet = [name for name in names if "--headless" in STEPS[name][1]]
    pool = ThreadPoolExecutor(max_workers=max(1, args.jobs))
    waiting = {name: pool.submit(run_step, args.godot, args.project.resolve(), name, out) for name in quiet}
    for name in quiet + [name for name in names if name not in quiet]:
        code, lines = waiting[name].result() if name in waiting else run_step(args.godot, args.project.resolve(), name, out)
        summary.append(f"{name} exit {code}")
        print(summary[-1], flush=True)
        results.extend(lines)
        failed = failed or code != "0" or any(FAULT_LINE.search(line) for line in lines)
    failed = failed or not any(line.startswith("SCRIPT_WARNINGS_OK") for line in results)
    verdict = "CHECKS_FAIL" if failed else "CHECKS_OK"
    summary += results + [f"done {args.mode}", verdict]
    (out / "summary.txt").write_text("\n".join(summary) + "\n", encoding="utf-8")
    for line in results:
        print(line)
    print(verdict)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
