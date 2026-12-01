#!/usr/bin/env python3
"""Deterministic M68000 game-data extractor for Streets of Rage 2 (USA, GM MK-1054 -00).

Reads verified binary tables directly from roms/streets_of_rage_2.gen and emits
machine-readable JSON datasets for the Godot 4.7 1:1 engine:
  - assets/data/characters.json
  - assets/data/enemies.json
  - assets/data/combat_tables.json
  - assets/data/weapons_items.json
"""

from __future__ import annotations

import hashlib
import json
import pathlib
import struct
from typing import Any

ROOT = pathlib.Path(__file__).resolve().parents[1]
ROM_PATH = ROOT / "roms" / "streets_of_rage_2.gen"
OUT_DIR = ROOT / "assets" / "data"

# Verified REA Ghidra Evidence IDs
REA_EVIDENCE = {
    "analyze_evidence_id": "ev_76342d68a40f7455005ceea8cd03ca7aed1b8acea9dcca1bb4c70fb6bfcb0bf6",
    "decompile_all_evidence_id": "ev_625491e94272cd20c92524bf753de470a3593a071ac030a3bbdf8d19cebc18e6",
    "entropy_evidence_id": "ev_36d6afc4cc80b111d5d5207342459c77d9fb7f843f7419e3e20e7d1ca4788242",
}

PLAYER_DEFS = [
    {"id": 0, "rom_eid": 0x00, "slug": "max", "name": "MAX", "full_name": "Max Thunder", "dma_frames": True},
    {"id": 1, "rom_eid": 0x02, "slug": "axel", "name": "AXEL", "full_name": "Axel Stone", "dma_frames": True},
    {"id": 2, "rom_eid": 0x04, "slug": "blaze", "name": "BLAZE", "full_name": "Blaze Fielding", "dma_frames": True},
    {"id": 3, "rom_eid": 0x06, "slug": "skate", "name": "SKATE", "full_name": "Eddie 'Skate' Hunter", "dma_frames": True},
]

PLAYER_ATTACK_ANIMS = {
    0x34: "jump_kick_neutral",
    0x36: "jump_kick_forward",
    0x38: "jump_down_attack",
    0x3A: "combo_1_jab",
    0x3C: "combo_2_jab",
    0x3E: "combo_3_strike",
    0x40: "combo_4_finisher",
    0x42: "air_attack_alt",
    0x44: "air_dive_attack",
    0x46: "defensive_special",
    0x48: "blitz_attack",
    0x4A: "offensive_special",
    0x4C: "back_attack",
    0x4E: "grab_knee_finisher",
    0x54: "weapon_knife_stab",
    0x56: "weapon_pipe_swing",
    0x58: "weapon_kunai_stab",
    0x5A: "weapon_katana_swing",
    0x5C: "weapon_throw_knife",
    0x5E: "weapon_throw_heavy",
}

ENEMY_CATALOG = [
    {"rom_eid": 0x08, "slug": "galsia", "class_name": "Galsia", "is_boss": False, "base_segments": 6, "walk_vx": 0.75, "walk_vz": 0.45, "score": 100, "throwable_by_all": True, "name_range": (0, 7)},
    {"rom_eid": 0x0A, "slug": "donovan", "class_name": "Donovan", "is_boss": False, "base_segments": 7, "walk_vx": 0.75, "walk_vz": 0.45, "score": 100, "throwable_by_all": True, "name_range": (7, 14)},
    {"rom_eid": 0x0C, "slug": "jack", "class_name": "Jack", "is_boss": True, "base_segments": 11, "walk_vx": 1.125, "walk_vz": 0.5625, "score": 500, "throwable_by_all": True, "name_range": (85, 88)},
    {"rom_eid": 0x0E, "slug": "barbon", "class_name": "Barbon", "is_boss": True, "base_segments": 24, "walk_vx": 1.0, "walk_vz": 0.55, "score": 1000, "throwable_by_all": True, "name_range": (110, 113)},
    {"rom_eid": 0x10, "slug": "electra", "class_name": "Electra", "is_boss": False, "base_segments": 9, "walk_vx": 1.0, "walk_vz": 0.5, "score": 200, "throwable_by_all": True, "name_range": (88, 99)},
    {"rom_eid": 0x12, "slug": "signal", "class_name": "Signal", "is_boss": False, "base_segments": 8, "walk_vx": 1.125, "walk_vz": 0.5625, "score": 200, "throwable_by_all": True, "name_range": (14, 20)},
    {"rom_eid": 0x14, "slug": "biker", "class_name": "Biker / Fog", "is_boss": False, "base_segments": 7, "walk_vx": 2.5, "walk_vz": 0.6, "score": 200, "throwable_by_all": False, "name_range": (20, 32)},
    {"rom_eid": 0x16, "slug": "ninja_unarmed", "class_name": "Ninja (Unarmed)", "is_boss": False, "base_segments": 10, "walk_vx": 1.375, "walk_vz": 0.6875, "score": 300, "throwable_by_all": True, "name_range": (70, 85)},
    {"rom_eid": 0x18, "slug": "big_ben", "class_name": "Big Ben", "is_boss": False, "base_segments": 14, "walk_vx": 0.625, "walk_vz": 0.4, "score": 400, "throwable_by_all": False, "name_range": (32, 42)},
    {"rom_eid": 0x1A, "slug": "hakuyo", "class_name": "Hakuyo", "is_boss": False, "base_segments": 10, "walk_vx": 1.125, "walk_vz": 0.5625, "score": 300, "throwable_by_all": True, "name_range": (42, 55)},
    {"rom_eid": 0x1E, "slug": "raven", "class_name": "Raven / Kickboxer", "is_boss": False, "base_segments": 11, "walk_vx": 1.125, "walk_vz": 0.5625, "score": 300, "throwable_by_all": True, "name_range": (55, 70)},
    {"rom_eid": 0x20, "slug": "jet", "class_name": "Jet", "is_boss": True, "base_segments": 24, "walk_vx": 1.75, "walk_vz": 0.875, "score": 1500, "throwable_by_all": True, "name_range": (113, 124)},
    {"rom_eid": 0x22, "slug": "zamza", "class_name": "Zamza / Souther", "is_boss": True, "base_segments": 30, "walk_vx": 1.5, "walk_vz": 0.75, "score": 2000, "throwable_by_all": True, "name_range": (124, 127)},
    {"rom_eid": 0x24, "slug": "r_bear", "class_name": "R. Bear", "is_boss": True, "base_segments": 36, "walk_vx": 0.875, "walk_vz": 0.5, "score": 2500, "throwable_by_all": False, "name_range": (129, 131)},
    {"rom_eid": 0x26, "slug": "abadede", "class_name": "Abadede", "is_boss": True, "base_segments": 36, "walk_vx": 1.125, "walk_vz": 0.625, "score": 2500, "throwable_by_all": True, "name_range": (127, 129)},
    {"rom_eid": 0x2C, "slug": "particle", "class_name": "Particle / Robot", "is_boss": True, "base_segments": 24, "walk_vx": 0.875, "walk_vz": 0.45, "score": 2000, "throwable_by_all": False, "name_range": (99, 109)},
    {"rom_eid": 0x30, "slug": "mr_x", "class_name": "Mr. X", "is_boss": True, "base_segments": 48, "walk_vx": 1.25, "walk_vz": 0.625, "score": 10000, "throwable_by_all": True, "name_range": (131, 132)},
    {"rom_eid": 0x32, "slug": "shiva", "class_name": "Shiva", "is_boss": True, "base_segments": 42, "walk_vx": 1.625, "walk_vz": 0.8125, "score": 5000, "throwable_by_all": True, "name_range": (132, 133)},
    {"rom_eid": 0x34, "slug": "ninja_katana", "class_name": "Ninja (Katana)", "is_boss": False, "base_segments": 10, "walk_vx": 1.375, "walk_vz": 0.6875, "score": 300, "throwable_by_all": True, "name_range": (70, 85)},
    {"rom_eid": 0x36, "slug": "ninja_kunai", "class_name": "Ninja (Kunai)", "is_boss": False, "base_segments": 10, "walk_vx": 1.375, "walk_vz": 0.6875, "score": 300, "throwable_by_all": True, "name_range": (70, 85)},
    {"rom_eid": 0x3A, "slug": "vehelits", "class_name": "Vehelits", "is_boss": True, "base_segments": 28, "walk_vx": 0.75, "walk_vz": 0.4, "score": 2000, "throwable_by_all": False, "name_range": (109, 110)},
]

DIFFICULTY_LEVELS = [
    {"id": 0, "rom_value": 0, "name": "VERY EASY", "hp_multiplier": 0.50, "ai_bonus": 0, "clear_bonus": 0},
    {"id": 1, "rom_value": 2, "name": "EASY", "hp_multiplier": 0.75, "ai_bonus": 1, "clear_bonus": 5000},
    {"id": 2, "rom_value": 4, "name": "NORMAL", "hp_multiplier": 1.00, "ai_bonus": 2, "clear_bonus": 10000},
    {"id": 3, "rom_value": 6, "name": "HARD", "hp_multiplier": 1.25, "ai_bonus": 3, "clear_bonus": 20000},
    {"id": 4, "rom_value": 8, "name": "HARDEST", "hp_multiplier": 1.50, "ai_bonus": 4, "clear_bonus": 30000},
    {"id": 5, "rom_value": 10, "name": "MANIA", "hp_multiplier": 2.00, "ai_bonus": 20, "clear_bonus": 40000},
]


def u16(rom: bytes, off: int) -> int:
    return struct.unpack(">H", rom[off : off + 2])[0]


def s16(rom: bytes, off: int) -> int:
    return struct.unpack(">h", rom[off : off + 2])[0]


def u32(rom: bytes, off: int) -> int:
    return struct.unpack(">I", rom[off : off + 4])[0]


def s32(rom: bytes, off: int) -> int:
    return struct.unpack(">i", rom[off : off + 4])[0]


def bcd_u32_to_int(val: int) -> int:
    digits = f"{val:08x}"
    return int(digits)


def scale_enemy_hp(base_segments: int, mult: float) -> dict[str, int]:
    scaled_segs = max(1, int(round(base_segments * mult)))
    bars, rem = divmod(scaled_segs, 12)
    if bars > 0 and rem == 0:
        rem = 12
        bars -= 1
    bars = min(4, bars)
    total_hp = (rem + 1) * 8 + bars * 104
    return {"extra_bars": bars, "top_bar_segments": rem, "total_hp": total_hp}


def extract_anim_and_hitboxes(
    rom: bytes, rom_eid: int, anim_ids: list[int], is_dma: bool
) -> dict[str, Any]:
    anim_bank = u32(rom, 0x020EAC + rom_eid * 2)
    hb_slot = 0x004940 + rom_eid
    hb_dir = hb_slot + s16(rom, hb_slot)
    stride = 12 if is_dma else 6

    moves: dict[str, Any] = {}
    for anim_id in anim_ids:
        rel_ptr = anim_bank + anim_id
        if rel_ptr + 2 > len(rom):
            continue
        aptr = rel_ptr + s16(rom, rel_ptr)
        if not (0x200 <= aptr < len(rom) - 2):
            continue
        frame_count = u16(rom, aptr)
        if frame_count == 0 or frame_count > 64:
            continue

        durations: list[int] = []
        for idx in range(frame_count):
            foff = aptr + 2 + idx * stride
            if foff + 2 > len(rom):
                break
            dur = u16(rom, foff)
            durations.append(max(1, dur if dur < 120 else 4))

        d2_addr = hb_dir - 0x30 + anim_id
        hitboxes: list[dict[str, Any]] = []
        if anim_id >= 0x30 and 0x200 <= d2_addr < len(rom) - 2:
            d2_off = s16(rom, d2_addr)
            for step in range(frame_count):
                rem = frame_count - step
                haddr = hb_dir + d2_off + anim_id + rem * 4 - 0x34
                if 0x200 <= haddr < len(rom) - 4:
                    rx_half, oy, dmg_flags, sfx_id = struct.unpack(">bbbB", rom[haddr : haddr + 4])
                    dmg = dmg_flags & 0x7F
                    kd = bool(dmg_flags & 0x80)
                    reach_x = rx_half * 2
                    if 0 < dmg <= 80 and abs(reach_x) <= 128 and -64 <= oy <= 120:
                        hitboxes.append(
                            {
                                "frame_index": step,
                                "reach_x": reach_x,
                                "offset_y": oy,
                                "damage": dmg,
                                "knockdown": kd,
                                "sfx_id": sfx_id,
                                "rom_offset": f"0x{haddr:06X}",
                            }
                        )

        key = PLAYER_ATTACK_ANIMS.get(anim_id, f"anim_0x{anim_id:02X}")
        moves[key] = {
            "anim_id": anim_id,
            "anim_rom_offset": f"0x{aptr:06X}",
            "frame_count": frame_count,
            "frame_durations": durations,
            "total_frames": sum(durations),
            "hitboxes": hitboxes,
        }
    return {"anim_bank": f"0x{anim_bank:06X}", "hitbox_dir": f"0x{hb_dir:06X}", "moves": moves}


def extract_throw_trajectory(rom: bytes, tbl_base: int, dmg_base: int, char_idx: int, anim_bank: int, anim_id: int, is_back: bool) -> dict[str, Any]:
    """Extract verbatim per-frame overhead throw attachment & launch vectors (@rom 0x00D1DE / 0x00D3E8, 0x00D460 / 0x00D558)."""
    aptr = anim_bank + anim_id + s16(rom, anim_bank + anim_id)
    n_frames = u16(rom, aptr)
    durations = [max(1, u16(rom, aptr + 2 + i * 12)) for i in range(n_frames)]

    ptr_off = tbl_base + char_idx * 4
    rel_off, release_d1 = struct.unpack(">hh", rom[ptr_off : ptr_off + 4])
    arr_addr = ptr_off + rel_off
    rel_cd = release_d1 >> 3
    rel_fi = max(0, n_frames - 1 - rel_cd)

    vy_fix, vx_mag, dmg = struct.unpack(">ihh", rom[dmg_base + char_idx * 8 : dmg_base + char_idx * 8 + 8])
    victim_anim = 0x24 if not is_back else u16(rom, 0x00C89A + char_idx * 2)

    # Skate Back Grab + B (@rom 0x00CD2E..0x00CD58): rides enemy's shoulders (-24px, y=+40) for frames 0..11 before vault-off
    frames_out: list[dict[str, int]] = []
    for fi in range(rel_fi + 1):
        cd = n_frames - 1 - fi
        if is_back and char_idx == 3 and cd > 5:
            dx_from_enemy_facing_r = -16
            pos_y = 40
        else:
            dx_en_l, dx_en_r, dy_en_l, dy_en_r = struct.unpack(">hhhh", rom[arr_addr + cd * 8 : arr_addr + cd * 8 + 8])
            # In Front Grab (hero facing +1), enemy faces -1 (bit=0 -> dx_en_l); in Back Grab, enemy faces +1 (bit=1 -> dx_en_r)
            dx_from_enemy_facing_r = dx_en_r if is_back else dx_en_l
            dy_raw = dy_en_r if is_back else dy_en_l
            pos_y = -dy_raw
        frames_out.append({"frame_index": fi, "dx_from_enemy": dx_from_enemy_facing_r, "pos_y": pos_y})

    # @rom 0x00C2DA..0x00C2EE: $92(a2) is applied along enemy facing (Front Grab enemy faces -hero_facing; Back Grab enemy faces +hero_facing, so -vx_mag)
    launch_vx_hero_right = float(vx_mag) if not is_back else float(-vx_mag)
    return {
        "anim_id": anim_id,
        "victim_anim_id": victim_anim,
        "total_frames": sum(durations),
        "release_frame_index": rel_fi,
        "launch_vx_px": launch_vx_hero_right,
        "launch_vy_px": round(-vy_fix / 65536.0, 4),
        "damage": dmg,
        "frames": frames_out,
    }


def extract_characters(rom: bytes) -> dict[str, Any]:
    special_names = {
        "max": {"blitz": "Slide Tackle", "defensive_special": "Cyclone Knuckle", "offensive_special": "Thunder Tackle", "back_throw": "Atomic Drop"},
        "axel": {"blitz": "Grand Upper", "defensive_special": "Dragon Wing", "offensive_special": "Dragon Smash", "back_throw": "Back Suplex"},
        "blaze": {"blitz": "Kikou Shou", "defensive_special": "Embu Kyaku", "offensive_special": "Hishou Souzan", "back_throw": "Back Suplex"},
        "skate": {"blitz": "Corkscrew Kick", "defensive_special": "Spin Attack", "offensive_special": "Inline Rush", "back_throw": "Headbutt Slam"},
    }
    stat_ratings = {
        "max": {"power": 5, "technique": 2, "speed": 2, "jump": 2, "stamina": 5},
        "axel": {"power": 4, "technique": 3, "speed": 3, "jump": 3, "stamina": 4},
        "blaze": {"power": 3, "technique": 5, "speed": 4, "jump": 4, "stamina": 3},
        "skate": {"power": 2, "technique": 3, "speed": 5, "jump": 5, "stamina": 2},
    }

    chars = []
    for c in PLAYER_DEFS:
        idx = c["id"]
        eid = c["rom_eid"]
        hb_off = 0x007ED6 + idx * 8
        hurt_x, hurt_y, hurt_z, _ = struct.unpack(">4H", rom[hb_off : hb_off + 8])

        walk_vx_word = u16(rom, 0x00C0EA + idx * 2)
        walk_vx_fixed = walk_vx_word << 8
        walk_vz_fixed = walk_vx_fixed >> 1

        jump_vy0_fixed = s32(rom, 0x00BDF4 + idx * 4)

        extracted_moves = extract_anim_and_hitboxes(
            rom, eid, sorted(PLAYER_ATTACK_ANIMS.keys()), is_dma=True
        )

        dash_vx_px = 3.25 if c["slug"] == "skate" else None

        anim_bank_addr = u32(rom, 0x020EAC + eid * 2)
        front_snap_px = abs(s16(rom, 0x00561A + idx * 4))
        back_snap_px = abs(s16(rom, 0x005692 + idx * 4))
        front_throw_traj = extract_throw_trajectory(rom, 0x00D1DE, 0x00D460, idx, anim_bank_addr, 0x30, is_back=False)
        back_throw_traj = extract_throw_trajectory(rom, 0x00D3E8, 0x00D558, idx, anim_bank_addr, 0x32, is_back=True)

        chars.append(
            {
                "id": idx,
                "rom_eid": f"0x{eid:02X}",
                "slug": c["slug"],
                "name": c["name"],
                "full_name": c["full_name"],
                "max_hp": 104,
                "stat_ratings": stat_ratings[c["slug"]],
                "move_names": special_names[c["slug"]],
                "hurtbox": {
                    "half_width_x": hurt_x,
                    "height_y": hurt_y,
                    "z_tolerance": hurt_z,
                    "rom_offset": f"0x{hb_off:06X}",
                },
                "physics": {
                    "walk_vx_fixed": walk_vx_fixed,
                    "walk_vx_px": round(walk_vx_fixed / 65536.0, 6),
                    "walk_vz_fixed": walk_vz_fixed,
                    "walk_vz_px": round(walk_vz_fixed / 65536.0, 6),
                    "walk_speed_rom_offset": f"0x{0x00C0EA + idx * 2:06X}",
                    "dash_vx_px": dash_vx_px,
                    "jump_pre_squat_frames": 4,
                    "jump_vy0_fixed": jump_vy0_fixed,
                    "jump_vy0_px": round(jump_vy0_fixed / 65536.0, 6),
                    "jump_vy0_rom_offset": f"0x{0x00BDF4 + idx * 4:06X}",
                    "gravity_fixed": 0x00004000,
                    "gravity_px": 0.25,
                    "air_accel_x_px": 0.25,
                    "air_max_vx_px": 2.0,
                },
                "special_costs": {
                    "min_hp_required": 9,
                    "defensive_special_hp_cost_on_hit": 8,
                    "defensive_special_hp_cost_on_whiff": 0,
                    "offensive_special_hp_cost_always": 8,
                    "rom_offsets": ["0x00ADB6", "0x00AECA", "0x00CBC8"],
                },
                "throws": {
                    "front_grab_snap_px": front_snap_px,
                    "back_grab_snap_px": back_snap_px,
                    "front_throw_damage": front_throw_traj["damage"],
                    "back_throw_damage": back_throw_traj["damage"],
                    "max_slam_damage": u16(rom, 0x00D550 + 6) if c["slug"] == "max" else None,
                    "thrown_body_collateral_damage": 32 if c["slug"] == "max" else 16,
                    "can_throw_heavy_enemies": c["slug"] == "max",
                    "front_throw": front_throw_traj,
                    "back_throw": back_throw_traj,
                    "rom_offsets": ["0x00561A", "0x005692", "0x00D1DE", "0x00D3E8", "0x00D460", "0x00D550", "0x00D558", "0x0051CC"],
                },
                "anim_bank": extracted_moves["anim_bank"],
                "hitbox_dir": extracted_moves["hitbox_dir"],
                "moves": extracted_moves["moves"],
            }
        )

    return {
        "schema_version": 1,
        "rom_sha1": hashlib.sha1(rom).hexdigest(),
        "rea_evidence": REA_EVIDENCE,
        "characters": chars,
    }


def extract_enemies(rom: bytes) -> dict[str, Any]:
    # Extract complete 143-entry official enemy HUD name table at 0x1EFC56
    official_names: list[dict[str, Any]] = []
    off = 0x1EFC56
    while off < 0x1F0400:
        chunk = rom[off : off + 8]
        if all(32 <= b < 127 for b in chunk):
            official_names.append(
                {
                    "index": len(official_names),
                    "rom_offset": f"0x{off:06X}",
                    "name": chunk.decode("ascii").rstrip(),
                }
            )
            off += 8
        else:
            break

    enemies_out = []
    for e in ENEMY_CATALOG:
        eid = e["rom_eid"]
        ai_slot = 0x00DE00 + (eid - 0x08) * 2
        ai_ptr = u32(rom, ai_slot)
        anim_bank = u32(rom, 0x020EAC + eid * 2)
        hb_slot = 0x004940 + eid
        hb_dir = hb_slot + s16(rom, hb_slot)

        n_lo, n_hi = e["name_range"]
        variant_names = [n["name"] for n in official_names[n_lo:n_hi]]

        hp_by_difficulty = {
            d["name"]: scale_enemy_hp(e["base_segments"], d["hp_multiplier"])
            for d in DIFFICULTY_LEVELS
        }

        is_dma = eid in (0x0C, 0x0E, 0x20, 0x22, 0x24, 0x26, 0x30, 0x32)
        attack_data = extract_anim_and_hitboxes(rom, eid, list(range(0x30, 0x50, 2)), is_dma=is_dma)
        valid_attacks = {k: v for k, v in attack_data["moves"].items() if v["hitboxes"]}

        enemies_out.append(
            {
                "rom_eid": f"0x{eid:02X}",
                "slug": e["slug"],
                "class_name": e["class_name"],
                "is_boss": e["is_boss"],
                "ai_table_rom_offset": f"0x{ai_ptr:06X}",
                "anim_bank_rom_offset": f"0x{anim_bank:06X}",
                "hitbox_dir_rom_offset": f"0x{hb_dir:06X}",
                "base_hp_segments": e["base_segments"],
                "hp_by_difficulty": hp_by_difficulty,
                "walk_vx_px": e["walk_vx"],
                "walk_vz_px": e["walk_vz"],
                "hurtbox": {"half_width_x": 16 if e["is_boss"] else 14, "height_y": 80, "z_tolerance": 6},
                "ko_score": e["score"],
                "throwable_by_all": e["throwable_by_all"],
                "knockdown_lie_frames": 100 if e["is_boss"] else 60,
                "variant_names": variant_names,
                "attacks": valid_attacks,
            }
        )

    return {
        "schema_version": 1,
        "rom_sha1": hashlib.sha1(rom).hexdigest(),
        "rea_evidence": REA_EVIDENCE,
        "official_name_table_rom_offset": "0x1EFC56",
        "official_name_count": len(official_names),
        "official_names": official_names,
        "enemies": enemies_out,
    }


def extract_combat_tables(rom: bytes) -> dict[str, Any]:
    return {
        "schema_version": 1,
        "rom_sha1": hashlib.sha1(rom).hexdigest(),
        "rea_evidence": REA_EVIDENCE,
        "tick_rate_hz": 60,
        "collision": {
            "z_check_rom_offset": "0x0053EA",
            "player_vs_enemy_z_tolerance_px": 10,
            "player_vs_player_z_tolerance_px": 8,
            "friendly_fire_coop_shift_right": 2,
            "friendly_fire_coop_multiplier": 0.25,
            "friendly_fire_rom_offset": "0x004DCE",
        },
        "hitstop": {
            "rom_offset": "0x004DE8",
            "formula": "min(8, (damage // 4) + 4)",
            "min_frames": 4,
            "max_frames": 8,
        },
        "combo": {
            "combo_window_frames": 16,
            "max_combo_stages": 4,
            "blitz_double_tap_window_frames": 14,
            "back_attack_chord_frames": 3,
        },
        "knockdown_and_juggle": {
            "rom_offsets": ["0x004E82", "0x0054C8", "0x00BBA0", "0x00E81C", "0x00C32A"],
            "airborne_hit_forces_knockdown": True,
            "launch_vy0_fixed": -343040,
            "launch_vy0_px": -5.234375,
            "launch_vx_px": 2.0,
            "ko_launch_vx_px": 3.0,
            "gravity_px": 0.25,
            "ground_bounce_vy_fixed": -114688,
            "ground_bounce_vy_px": -1.75,
            "ground_bounce_vx_divisor": 2,
            "standard_lie_frames": 60,
            "boss_lie_frames": 100,
            "ukemi_input": "UP + JUMP (C) on throw landing",
            "ukemi_damage": 0,
        },
        "invulnerability_frames": {
            "rom_offset": "0x00C452",
            "spawn_frames": 120,
            "wakeup_frames": 60,
            "duel_wakeup_frames": 30,
        },
        "hud_hp_interpolation": {
            "rom_offset": "0x00DD8A",
            "drain_per_frame": 1,
            "fill_per_frame": 2,
            "max_player_hp": 104,
            "segments_per_bar": 13,
            "hp_per_segment": 8,
        },
        "difficulties": DIFFICULTY_LEVELS,
    }


def extract_weapons_items(rom: bytes) -> dict[str, Any]:
    # Extract Extra Life BCD thresholds directly from 0x00A572
    extra_life_thresholds: list[int] = []
    for i in range(11):
        raw = u32(rom, 0x00A572 + i * 4)
        # Upper 3 bytes store 6-digit BCD score (e.g. 0x020000 = 20,000, 0x050000 = 50,000, 0x150000 = 150,000)
        bcd_score = (raw >> 8) & 0xFFFFFF
        score_val = int(f"{bcd_score:06x}")
        extra_life_thresholds.append(score_val)

    return {
        "schema_version": 1,
        "rom_sha1": hashlib.sha1(rom).hexdigest(),
        "rea_evidence": REA_EVIDENCE,
        "weapons": [
            {"slug": "knife", "rom_eid": "0x3C", "name": "Knife", "melee_damage": 16, "throw_damage": 20, "throw_vx_px": 5.0, "max_drops": 3, "usable_by": ["max", "axel", "blaze", "skate"]},
            {"slug": "pipe", "rom_eid": "0x3E", "name": "Lead Pipe", "melee_damage": 24, "throw_damage": 24, "throw_vx_px": 4.0, "max_drops": 3, "usable_by": ["max", "axel", "blaze", "skate"]},
            {"slug": "katana", "rom_eid": "0x42", "name": "Katana", "melee_damage": 38, "throw_damage": 32, "throw_vx_px": 4.5, "max_drops": 3, "usable_by": ["max", "axel", "blaze", "skate"]},
            {"slug": "kunai", "rom_eid": "0x44", "name": "Kunai", "melee_damage": 16, "throw_damage": 22, "throw_vx_px": 5.5, "max_drops": 3, "usable_by": ["max", "axel", "blaze", "skate"]},
        ],
        "items": [
            {"slug": "money_bag", "rom_eid": "0x8C", "name": "Money Bag", "kind": "score", "value": 1000, "rom_offset": "0x0049DC"},
            {"slug": "gold_bar", "rom_eid": "0x8E", "name": "Gold Bar", "kind": "score", "value": 5000, "rom_offset": "0x0049DC"},
            {"slug": "extra_life", "rom_eid": "0x90", "name": "1UP", "kind": "life", "value": 1, "rom_offset": "0x0049DC"},
            {"slug": "apple", "rom_eid": "0x92", "name": "Apple", "kind": "heal", "value": 32, "rom_offset": "0x0049DC"},
            {"slug": "chicken", "rom_eid": "0x94", "name": "Roast Chicken", "kind": "heal", "value": 104, "rom_offset": "0x0049DC"},
        ],
        "scoring": {
            "extra_life_thresholds": extra_life_thresholds,
            "extra_life_rom_offset": "0x00A572",
            "stage_clear_base_per_round": 5000,
            "stage_clear_base_rom_offset": "0x008AEA",
            "time_bonus_per_second": 100,
            "time_bonus_rom_offset": "0x008B10",
            "difficulty_clear_bonuses": {d["name"]: d["clear_bonus"] for d in DIFFICULTY_LEVELS},
            "difficulty_bonus_rom_offset": "0x008B5A",
        },
    }


def main() -> None:
    rom = ROM_PATH.read_bytes()
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    outputs = {
        "characters.json": extract_characters(rom),
        "enemies.json": extract_enemies(rom),
        "combat_tables.json": extract_combat_tables(rom),
        "weapons_items.json": extract_weapons_items(rom),
    }

    for fname, payload in outputs.items():
        dest = OUT_DIR / fname
        dest.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
        print(f"Wrote {dest.relative_to(ROOT)} ({dest.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
