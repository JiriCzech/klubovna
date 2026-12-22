"""The stamp by which two computers know that they run the same build (`Net.build_id`, data/build.json).

It is a digest of the scripts, scenes and data, so the Windows and the macOS export of the same project get the same one.
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

FOLDERS = ("scripts", "scenes", "data")
STAMP = "data/build.json"


def stamp_of(project: Path) -> str:
    digest = hashlib.sha256()
    for folder in FOLDERS:
        for path in sorted((project / folder).rglob("*"), key=lambda found: found.relative_to(project).as_posix()):
            name = path.relative_to(project).as_posix()
            if path.is_file() and name != STAMP and path.suffix in (".gd", ".tscn", ".json", ".tres", ".gdshader"):
                digest.update(name.encode("utf-8") + b"\0" + path.read_bytes().replace(b"\r\n", b"\n") + b"\0")
    return digest.hexdigest()[:12]


def write(project: Path) -> str:
    stamp = stamp_of(project)
    (project / STAMP).write_text(json.dumps({"build": stamp}) + "\n", encoding="utf-8", newline="\n")
    return stamp


def remove(project: Path) -> None:
    """The project people work in changes after the export: it must not carry the stamp of a build."""
    (project / STAMP).unlink(missing_ok=True)
