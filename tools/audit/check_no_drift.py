#!/usr/bin/env python3
"""Static anti-drift linter for 1:1 game ports (Godot GDScript & Rust).

Catches common LLM behavioral-drift anti-patterns before commit:
  1. Wall-clock timers inside deterministic simulation code
  2. Host RNG (`randf`, `randi`, `thread_rng`) instead of binary PRNG
  3. Engine physics (`move_and_slide`) or float `delta` integration in fixed-tick sim
  4. Hardware-impossible sprite rotation (optional `--no-sprite-rotation` for MD/NES/SNES)
  5. Unanchored per-stage / per-boss special-case hacks lacking `@rom 0x...` provenance
  6. Tautological tests in `tests/differential/` that never load an `.oracle.` fixture

Usage:
  python3 check_no_drift.py --sim-dir src --diff-test-dir tests/differential [--no-sprite-rotation]
"""

from __future__ import annotations

import argparse
import pathlib
import re
import sys

SIM_EXTENSIONS = {".gd", ".rs"}

BANNED_SIM_PATTERNS: list[tuple[str, re.Pattern[str], str]] = [
    (
        "WALL_CLOCK",
        re.compile(r"\b(Time\.get_ticks_msec|Time\.get_ticks_usec|OS\.get_unix_time|Instant::now|SystemTime::now)\b"),
        "Wall-clock time breaks deterministic 60Hz/25Hz lockstep parity; use integer frame counters.",
    ),
    (
        "HOST_RNG",
        re.compile(r"\b(randf|randi|randfn|randf_range|randi_range|RandomNumberGenerator|thread_rng)\s*\("),
        "Host RNG diverges from original binary PRNG; call the verified binary RNG routine.",
    ),
    (
        "ENGINE_PHYSICS",
        re.compile(r"\b(move_and_slide|move_and_collide)\s*\("),
        "Engine physics solvers drift from fixed-point binary collision; step exact fixed-point coordinates.",
    ),
]

SPRITE_ROTATION_PATTERN = re.compile(r"\.\s*(rotation|rotation_degrees)\s*=")
STAGE_HACK_PATTERN = re.compile(r"\bif\s+.*\b(stage_num|stage_id|area_idx)\s*==\s*\d+")
ROM_TAG_PATTERN = re.compile(r"@rom\s+0x[0-9A-Fa-f]+")
ORACLE_REF_PATTERN = re.compile(r"(\.oracle\.|oracle_trace|load_oracle)")


def check_sim_file(path: pathlib.Path, no_sprite_rotation: bool) -> list[str]:
    errors: list[str] = []
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    for idx, line in enumerate(lines, start=1):
        stripped = line.strip()
        if stripped.startswith("#") or stripped.startswith("//"):
            continue
        if "no-drift: allow" in line:
            continue
        for code, pat, msg in BANNED_SIM_PATTERNS:
            if pat.search(line):
                errors.append(f"{path}:{idx}: [{code}] {msg}")
        if no_sprite_rotation and SPRITE_ROTATION_PATTERN.search(line):
            errors.append(
                f"{path}:{idx}: [VDP_ROTATION] Sprite rotation used on non-rotating VDP/PPU target; "
                "use discrete ROM sprite frames + ROM (dx, dy) anchor tables."
            )
        if STAGE_HACK_PATTERN.search(line):
            window = "\n".join(lines[max(0, idx - 3) : min(len(lines), idx + 2)])
            if not ROM_TAG_PATTERN.search(window):
                errors.append(
                    f"{path}:{idx}: [UNANCHORED_STAGE_BRANCH] Per-stage branch without nearby '@rom 0x...' "
                    "binary instruction citation (possible screenshot whack-a-mole hack)."
                )
    return errors


def check_diff_tests(diff_dir: pathlib.Path) -> list[str]:
    errors: list[str] = []
    if not diff_dir.exists():
        return errors
    for path in sorted(diff_dir.rglob("*")):
        if not path.is_file() or path.suffix not in {".gd", ".py", ".rs"}:
            continue
        if path.name.startswith("run_") or path.name == "__init__.py":
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        if not ORACLE_REF_PATTERN.search(text):
            errors.append(
                f"{path}:1: [TAUTOLOGICAL_PARITY_TEST] File in {diff_dir} does not reference any '.oracle.' "
                "ground-truth artifact; self-referential assertions belong in tests/unit/, never tests/differential/."
            )
    return errors


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--sim-dir", type=pathlib.Path, default=pathlib.Path("src"))
    ap.add_argument("--diff-test-dir", type=pathlib.Path, default=pathlib.Path("tests/differential"))
    ap.add_argument("--no-sprite-rotation", action="store_true")
    args = ap.parse_args()

    all_errors: list[str] = []
    if args.sim_dir.exists():
        for p in sorted(args.sim_dir.rglob("*")):
            if p.is_file() and p.suffix in SIM_EXTENSIONS:
                # Skip pure UI/menu/input-config shells when scanning simulation rules
                if any(part in {"ui", "menus", "audio"} for part in p.parts):
                    continue
                all_errors.extend(check_sim_file(p, args.no_sprite_rotation))

    all_errors.extend(check_diff_tests(args.diff_test_dir))

    if all_errors:
        print(f"check_no_drift FAILED ({len(all_errors)} violation(s)):", file=sys.stderr)
        for err in all_errors:
            print(f"  {err}", file=sys.stderr)
        return 1

    print("check_no_drift OK: 0 anti-drift violations.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
