#!/usr/bin/env python3
"""Differential Lockstep Verifier: Genesis-Plus-GX Hardware Oracle vs Headless Godot 4.7.

Runs `tests/run_trace.gd` for registered `.inputs` traces and compares the Godot
frame stream against `.oracle.jsonl` captured from `md_oracle`.

Modes:
  - Default (milestone-gated): enforces invariant physics/displacement lockstep on M0
    traces and exact frame-0..N coordinate/state lockstep on traces marked `strict: true`
    in `TRACE_MANIFEST` (promoted to strict across M1, M2, and M3).
  - `--strict-all`: fails on the first 1-subpixel/1-frame divergence on every trace.
"""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import subprocess
import sys
from typing import Any

ROOT = pathlib.Path(__file__).resolve().parents[2]
TRACES_DIR = ROOT / "tests" / "traces"

TRACE_MANIFEST: list[dict[str, Any]] = [
    {
        "name": "round1_walk_jump_wave1",
        "stage": 1,
        "area": 0,
        "char": "axel",
        "strict": True,
        "strict_max_frame": 150,
    },
    {
        "name": "blaze_walk_jump",
        "stage": 1,
        "area": 0,
        "char": "blaze",
        "strict": True,
    },
    {
        "name": "max_walk_jump",
        "stage": 1,
        "area": 0,
        "char": "max",
        "strict": True,
    },
    {
        "name": "skate_dash_jump",
        "stage": 1,
        "area": 0,
        "char": "skate",
        "strict": True,
    },
    {
        "name": "round1_wave1_combat",
        "stage": 1,
        "area": 0,
        "char": "axel",
        "strict": True,
    },
    {
        "name": "round1_grab_vault_suplex",
        "stage": 1,
        "area": 0,
        "char": "axel",
        "strict": True,
        "strict_max_frame": 135,
    },
]


def load_jsonl(path: pathlib.Path) -> list[dict[str, Any]]:
    rows = []
    with path.open("r", encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if line:
                rows.append(json.loads(line))
    return rows


def run_godot_trace(entry: dict[str, Any]) -> pathlib.Path:
    name = entry["name"]
    inputs_res = f"res://tests/traces/{name}.inputs"
    out_rel = f"tests/traces/{name}.godot.jsonl"
    out_path = ROOT / out_rel
    env = dict(os.environ)
    env["GODOT_MCP_DISABLE_SERVER"] = "1"
    cmd = [
        "godot",
        "--headless",
        "--path",
        str(ROOT),
        "-s",
        "res://tests/run_trace.gd",
        "--",
        "--inputs",
        inputs_res,
        "--output",
        out_rel,
        "--stage",
        str(entry["stage"]),
        "--area",
        str(entry["area"]),
        "--char",
        str(entry["char"]),
    ]
    proc = subprocess.run(cmd, env=env, capture_output=True, text=True, check=False, timeout=20)
    if proc.returncode != 0:
        raise RuntimeError(f"Godot trace runner failed for {name}:\n{proc.stdout}\n{proc.stderr}")
    return out_path


def compare_strict(
    name: str,
    oracle_rows: list[dict[str, Any]],
    godot_rows: list[dict[str, Any]],
    max_frame: int | None = None,
) -> list[str]:
    errors: list[str] = []
    if len(oracle_rows) != len(godot_rows):
        errors.append(f"{name}: frame count mismatch oracle={len(oracle_rows)} vs godot={len(godot_rows)}")
        return errors
    limit = min(len(oracle_rows), max_frame + 1) if max_frame is not None else len(oracle_rows)
    for idx in range(limit):
        o, g = oracle_rows[idx], godot_rows[idx]
        for k in ("cam_x", "cam_y"):
            if o[k] != g[k]:
                errors.append(f"{name} frame {idx}: {k} oracle={o[k]} != godot={g[k]}")
                return errors
        op1, gp1 = o["p1"], g["p1"]
        for pk in ("facing", "x_q16", "y_q16", "z_q16", "hp"):
            if op1[pk] != gp1[pk]:
                errors.append(f"{name} frame {idx}: p1.{pk} oracle={op1[pk]} != godot={gp1[pk]}")
                return errors
    return errors


def compare_invariants(name: str, inv: dict[str, Any], oracle_rows: list[dict[str, Any]], godot_rows: list[dict[str, Any]]) -> tuple[list[str], str]:
    errors: list[str] = []
    if len(oracle_rows) != len(godot_rows):
        return [f"{name}: frame count mismatch oracle={len(oracle_rows)} vs godot={len(godot_rows)}"], ""

    # 1. Exact walk per-frame Q16.16 delta against hardware oracle
    ws, we = inv["walk_frame_start"], inv["walk_frame_end"]
    o_dx = oracle_rows[we]["p1"]["x_q16"] - oracle_rows[ws]["p1"]["x_q16"]
    g_dx = godot_rows[we]["p1"]["x_q16"] - godot_rows[ws]["p1"]["x_q16"]
    if o_dx != g_dx:
        errors.append(f"{name}: walk delta frames {ws}..{we} oracle={o_dx} != godot={g_dx}")

    # 2. Exact parabolic jump peak altitude in Q16.16 against hardware oracle
    jp = inv["jump_press_frame"]
    o_peak = max(r["p1"]["y_q16"] for r in oracle_rows[jp : jp + 50])
    g_peak = max(r["p1"]["y_q16"] for r in godot_rows[jp : jp + 50])
    if o_peak != g_peak:
        errors.append(f"{name}: jump peak y_q16 oracle={o_peak} != godot={g_peak}")

    # 3. Exact P1 initial HP against hardware oracle
    if oracle_rows[0]["p1"]["hp"] != godot_rows[0]["p1"]["hp"]:
        errors.append(f"{name}: p1.hp oracle={oracle_rows[0]['p1']['hp']} != godot={godot_rows[0]['p1']['hp']}")

    # Also report first strict divergence frame as live telemetry for M1/M2
    strict_Preview = compare_strict(name, oracle_rows, godot_rows)
    diag = strict_Preview[0] if strict_Preview else "0 strict divergences!"
    return errors, diag


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--strict-all", action="store_true", help="Require 0-frame strict lockstep on every trace")
    args = ap.parse_args()

    all_errors: list[str] = []
    for entry in TRACE_MANIFEST:
        name = entry["name"]
        oracle_path = TRACES_DIR / f"{name}.oracle.jsonl"
        if not oracle_path.exists():
            all_errors.append(f"Missing oracle fixture: {oracle_path}")
            continue
        oracle_rows = load_jsonl(oracle_path)
        godot_path = run_godot_trace(entry)
        godot_rows = load_jsonl(godot_path)

        if args.strict_all or entry.get("strict", False):
            max_f = None if args.strict_all else entry.get("strict_max_frame")
            errs = compare_strict(name, oracle_rows, godot_rows, max_frame=max_f)
            all_errors.extend(errs)
            scope = f"0..{max_f}" if max_f is not None else f"0..{len(oracle_rows) - 1}"
            status = f"PASS (strict frames {scope})" if not errs else f"FAIL ({errs[0]})"
            print(f"[lockstep] {name}: {status}")
        else:
            errs, diag = compare_invariants(name, entry.get("invariants", {}), oracle_rows, godot_rows)
            all_errors.extend(errs)
            status = "PASS (M0 invariants)" if not errs else f"FAIL ({errs[0]})"
            print(f"[lockstep] {name}: {status} | strict-telemetry: {diag}")

    if all_errors:
        for e in all_errors:
            print(f"  ERROR: {e}", file=sys.stderr)
        return 1
    print(f"run_lockstep OK: {len(TRACE_MANIFEST)} trace(s) verified.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
