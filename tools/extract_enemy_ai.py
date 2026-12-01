#!/usr/bin/env python3
"""
Deterministic Streets of Rage 2 (Mega Drive) M68000 Enemy & Boss AI Extractor.

Extracts verbatim ROM AI tables and verified M68000 class parameters:
  - 0x00F6B8..0x00F6CE: Hardware 16-bit LFSR PRNG ($FFFCDA)
  - 0x00EF90..0x00F038: Shared 8-direction vector & Q12.4 speed table
  - 0x00DDF0..0x00DE4F: Master 21-class state jump table pointers
  - 0x011DB0..0x020BF0: All 18 contiguous M68000 enemy/boss AI modules,
    including every 32-byte $e0..$ff personality/speed/timer/probability row
    and M68000-referenced attack animation hitboxes via 0x0048E6 / 0x004FB2.
"""

from __future__ import annotations

import hashlib
import json
import struct
from pathlib import Path
from typing import Any

from capstone import CS_ARCH_M68K, CS_MODE_M68K_000, Cs

ROOT = Path(__file__).resolve().parents[1]
ROM_PATH = ROOT / "roms" / "streets_of_rage_2.gen"
OUT_PATH = ROOT / "assets" / "data" / "enemy_ai_tables.json"
EXPECTED_ROM_SHA256 = "4a314edbfee92282850fe95c4c764921916efd9d3c2277fdec2581279b1369b1"


def u16(b: bytes, o: int) -> int:
    return struct.unpack_from(">H", b, o)[0]


def s16(b: bytes, o: int) -> int:
    return struct.unpack_from(">h", b, o)[0]


def u32(b: bytes, o: int) -> int:
    return struct.unpack_from(">I", b, o)[0]


# All 18 M68000 AI modules spanning 0x011DB0..0x020BF0 covering all 21 enemy/boss classes
AI_MODULES: list[dict[str, Any]] = [
    {
        "module_id": "r_bear",
        "rom_start": 0x011DB0,
        "rom_end": 0x012947,
        "personality_table_offset": 0x011E6E,
        "personality_rows": 8,
        "classes": [{"rom_eid": 0x24, "slug": "r_bear", "is_boss": True, "default_weapon": ""}],
    },
    {
        "module_id": "abadede",
        "rom_start": 0x012948,
        "rom_end": 0x013A59,
        "personality_table_offset": 0x012A40,
        "personality_rows": 8,
        "classes": [{"rom_eid": 0x26, "slug": "abadede", "is_boss": True, "default_weapon": ""}],
    },
    {
        "module_id": "galsia_donovan",
        "rom_start": 0x013A5A,
        "rom_end": 0x014425,
        "personality_table_offset": 0x013C4A,
        "personality_rows": 11,
        "classes": [
            {"rom_eid": 0x08, "slug": "galsia", "is_boss": False, "default_weapon": ""},
            {"rom_eid": 0x0A, "slug": "donovan", "is_boss": False, "default_weapon": ""},
        ],
    },
    {
        "module_id": "jack",
        "rom_start": 0x014426,
        "rom_end": 0x014DB1,
        "personality_table_offset": 0x0144CA,
        "personality_rows": 8,
        "classes": [{"rom_eid": 0x0C, "slug": "jack", "is_boss": False, "default_weapon": "knife"}],
    },
    {
        "module_id": "barbon",
        "rom_start": 0x014DB2,
        "rom_end": 0x0158F7,
        "personality_table_offset": 0x014E82,
        "personality_rows": 6,
        "classes": [{"rom_eid": 0x0E, "slug": "barbon", "is_boss": True, "default_weapon": ""}],
    },
    {
        "module_id": "electra",
        "rom_start": 0x0158F8,
        "rom_end": 0x01634F,
        "personality_table_offset": 0x0159CC,
        "personality_rows": 7,
        "classes": [{"rom_eid": 0x10, "slug": "electra", "is_boss": False, "default_weapon": ""}],
    },
    {
        "module_id": "signal",
        "rom_start": 0x016350,
        "rom_end": 0x016B69,
        "personality_table_offset": 0x0163F6,
        "personality_rows": 11,
        "classes": [{"rom_eid": 0x12, "slug": "signal", "is_boss": False, "default_weapon": ""}],
    },
    {
        "module_id": "big_ben",
        "rom_start": 0x016B6A,
        "rom_end": 0x01751B,
        "personality_table_offset": 0x016C20,
        "personality_rows": 10,
        "classes": [{"rom_eid": 0x18, "slug": "big_ben", "is_boss": False, "default_weapon": ""}],
    },
    {
        "module_id": "zamza",
        "rom_start": 0x01751C,
        "rom_end": 0x0184D1,
        "personality_table_offset": 0x017610,
        "personality_rows": 7,
        "classes": [{"rom_eid": 0x22, "slug": "zamza", "is_boss": True, "default_weapon": ""}],
    },
    {
        "module_id": "hakuyo",
        "rom_start": 0x0184D2,
        "rom_end": 0x01907D,
        "personality_table_offset": 0x01857C,
        "personality_rows": 11,
        "classes": [{"rom_eid": 0x1A, "slug": "hakuyo", "is_boss": False, "default_weapon": ""}],
    },
    {
        "module_id": "raven",
        "rom_start": 0x01907E,
        "rom_end": 0x0199BF,
        "personality_table_offset": 0x019134,
        "personality_rows": 11,
        "classes": [{"rom_eid": 0x1E, "slug": "raven", "is_boss": False, "default_weapon": ""}],
    },
    {
        "module_id": "jet",
        "rom_start": 0x0199C0,
        "rom_end": 0x01A975,
        "personality_table_offset": 0x019AA0,
        "personality_rows": 10,
        "classes": [{"rom_eid": 0x20, "slug": "jet", "is_boss": True, "default_weapon": ""}],
    },
    {
        "module_id": "ninja",
        "rom_start": 0x01A976,
        "rom_end": 0x01C10F,
        "personality_table_offset": 0x01AA84,
        "personality_rows": 11,
        "classes": [
            {"rom_eid": 0x16, "slug": "ninja_unarmed", "is_boss": False, "default_weapon": ""},
            {"rom_eid": 0x34, "slug": "ninja_katana", "is_boss": False, "default_weapon": "katana"},
            {"rom_eid": 0x36, "slug": "ninja_kunai", "is_boss": False, "default_weapon": "kunai"},
        ],
    },
    {
        "module_id": "biker",
        "rom_start": 0x01C110,
        "rom_end": 0x01D58D,
        "personality_table_offset": 0x01C1A0,
        "personality_rows": 10,
        "classes": [{"rom_eid": 0x14, "slug": "biker", "is_boss": False, "default_weapon": ""}],
    },
    {
        "module_id": "particle",
        "rom_start": 0x01D58E,
        "rom_end": 0x01E673,
        "personality_table_offset": 0x01D63C,
        "personality_rows": 11,
        "classes": [{"rom_eid": 0x2C, "slug": "particle", "is_boss": True, "default_weapon": ""}],
    },
    {
        "module_id": "mr_x",
        "rom_start": 0x01E674,
        "rom_end": 0x01F625,
        "personality_table_offset": 0x01E782,
        "personality_rows": 6,
        "classes": [{"rom_eid": 0x30, "slug": "mr_x", "is_boss": True, "default_weapon": ""}],
    },
    {
        "module_id": "shiva",
        "rom_start": 0x01F626,
        "rom_end": 0x0207F1,
        "personality_table_offset": 0x01F710,
        "personality_rows": 6,
        "extra_table_offset": 0x01F7D0,
        "classes": [{"rom_eid": 0x32, "slug": "shiva", "is_boss": True, "default_weapon": ""}],
    },
    {
        "module_id": "vehelits",
        "rom_start": 0x0207F2,
        "rom_end": 0x020BF0,
        "personality_table_offset": 0,
        "personality_rows": 0,
        "classes": [{"rom_eid": 0x3A, "slug": "vehelits", "is_boss": True, "default_weapon": ""}],
    },
]

DMA_ENEMY_EIDS = {0x0C, 0x0E, 0x20, 0x22, 0x24, 0x26, 0x30, 0x32}


def decode_personality_row(raw32: bytes) -> dict[str, Any]:
    b = list(raw32)
    return {
        "raw_bytes": b,
        "prob_idle": b[0],
        "prob_wander": b[1],
        "prob_direct": b[2],
        "prob_ring": b[3],
        "prob_flank": b[4],
        "idle_base": b[6],
        "idle_rand": b[7],
        "wander_frames_base": b[8],
        "wander_frames_rand": b[9],
        "wander_spd_base_q4": b[10],
        "wander_spd_rand_q4": b[11],
        "direct_frames": b[12],
        "direct_spd_base_q4": b[13],
        "direct_spd_rand_q4": b[14],
        "ring_radius_base": b[15],
        "ring_radius_rand": b[16],
        "ring_frames_base": b[17],
        "ring_frames_rand": b[18],
        "ring_spd_q4": b[19],
        "flank_frames_base": b[20],
        "flank_frames_rand": b[21],
        "flank_spd_base_q4": b[22],
        "flank_spd_rand_q4": b[23],
        "retreat_frames_base": b[24],
        "retreat_frames_rand": b[25],
        "retreat_spd_base_q4": b[26],
        "retreat_spd_rand_q4": b[27],
        "atk_param_fc": b[28],
        "atk_param_fd": b[29],
        "atk_param_fe": b[30],
        "atk_param_ff": b[31],
    }


def scan_referenced_anims(rom: bytes, md: Cs, start: int, end: int) -> list[int]:
    anims: set[int] = set()
    pc = start
    while pc <= end:
        insns = list(md.disasm(rom[pc : min(end + 1, pc + 16)], pc, count=1))
        if insns:
            ins = insns[0]
            if ins.mnemonic == "ori.w" and "$e(a2)" in ins.op_str:
                imm_str = ins.op_str.split(",")[0].strip().lstrip("#$")
                try:
                    val = int(imm_str, 16)
                    if 0 <= val <= 0x60 and (val % 2 == 0):
                        anims.add(val)
                except ValueError:
                    pass
            pc += ins.size
        else:
            pc += 2
    return sorted(anims)


def extract_verified_class_hitboxes(rom: bytes, eid: int, anim_ids: list[int]) -> dict[str, Any]:
    anim_bank = u32(rom, 0x020EAC + eid * 2)
    hb_slot = 0x004940 + eid
    hb_dir = hb_slot + s16(rom, hb_slot)
    frame_stride = 12 if eid in DMA_ENEMY_EIDS else 8
    out: dict[str, Any] = {}

    for anim_id in anim_ids:
        if anim_id < 0x30:
            continue
        rel = s16(rom, anim_bank + anim_id)
        aptr = anim_bank + anim_id + rel
        if not (0x200 <= aptr < len(rom) - 16):
            continue
        fc = u16(rom, aptr)
        if not (1 <= fc <= 24):
            continue
        durations = [max(1, min(60, u16(rom, aptr + 2 + i * frame_stride))) for i in range(fc)]
        d2_addr = hb_dir - 0x30 + anim_id
        if not (0x200 <= d2_addr < len(rom) - 2):
            continue
        d2_off = s16(rom, d2_addr)
        frames_hb: list[dict[str, Any]] = []
        for step in range(fc):
            rem = fc - step
            haddr = hb_dir + d2_off + anim_id + rem * 4 - 0x34
            if 0x200 <= haddr < len(rom) - 4:
                rx_half, oy, dmg_flags, sfx_id = struct.unpack(">bbbB", rom[haddr : haddr + 4])
                dmg = dmg_flags & 0x7F
                kd = bool(dmg_flags & 0x80)
                reach_x = rx_half * 2
                if reach_x != 0 and 0 < dmg <= 64 and abs(reach_x) <= 120 and -48 <= oy <= 112:
                    frames_hb.append(
                        {
                            "frame_index": step,
                            "countdown_rem": rem,
                            "reach_x": reach_x,
                            "offset_y": oy,
                            "damage": dmg,
                            "knockdown": kd,
                            "sfx_id": sfx_id,
                            "rom_offset": f"0x{haddr:06X}",
                        }
                    )
        if frames_hb:
            out[str(anim_id)] = {
                "anim_id": anim_id,
                "frame_count": fc,
                "frame_durations": durations,
                "total_frames": sum(durations),
                "hitboxes": frames_hb,
            }
    return out


def extract_all(rom: bytes) -> dict[str, Any]:
    sha256 = hashlib.sha256(rom).hexdigest()
    if sha256 != EXPECTED_ROM_SHA256:
        raise ValueError(f"ROM SHA-256 mismatch: {sha256}")

    md = Cs(CS_ARCH_M68K, CS_MODE_M68K_000)
    dir8_vectors = [list(struct.unpack(">bb", rom[0x00EF90 + i * 2 : 0x00EF90 + i * 2 + 2])) for i in range(8)]

    modules_json: dict[str, Any] = {}
    classes_json: dict[str, Any] = {}

    for mod in AI_MODULES:
        mid = mod["module_id"]
        p_off = mod["personality_table_offset"]
        p_rows = mod["personality_rows"]
        rows_decoded = []
        if p_off and p_rows > 0:
            for r in range(p_rows):
                roff = p_off + r * 32
                rows_decoded.append(decode_personality_row(rom[roff : roff + 32]))

        anim_ids = scan_referenced_anims(rom, md, mod["rom_start"], mod["rom_end"])
        # Also include shared jump-down/weapon anims used via 0x00E63E / 0x013B78 if present in bank
        if mid == "galsia_donovan":
            for extra_a in (0x38, 0x3A, 0x3C, 0x3E):
                if extra_a not in anim_ids:
                    anim_ids.append(extra_a)
            anim_ids.sort()

        extra_shiva = []
        if "extra_table_offset" in mod:
            eoff = mod["extra_table_offset"]
            for r in range(p_rows):
                extra_shiva.append(list(rom[eoff + r * 8 : eoff + (r + 1) * 8]))

        modules_json[mid] = {
            "module_id": mid,
            "rom_start": f"0x{mod['rom_start']:06X}",
            "rom_end": f"0x{mod['rom_end']:06X}",
            "personality_table_offset": f"0x{p_off:06X}" if p_off else None,
            "max_df_index": max(0, p_rows - 1),
            "personality_rows": rows_decoded,
            "referenced_anims": anim_ids,
        }
        if extra_shiva:
            modules_json[mid]["shiva_extra_rows"] = extra_shiva

        for cls in mod["classes"]:
            eid = cls["rom_eid"]
            eid_hex = f"0x{eid:02X}"
            st_tbl = u32(rom, 0x00DDF0 + eid * 2)
            state_ptrs = {f"s{s:02X}": f"0x{u32(rom, st_tbl + s * 2 - 4):06X}" for s in range(2, 0x1C, 2)}
            hbs = extract_verified_class_hitboxes(rom, eid, anim_ids)
            classes_json[eid_hex] = {
                "rom_eid": eid_hex,
                "slug": cls["slug"],
                "module_id": mid,
                "is_boss": cls["is_boss"],
                "default_weapon": cls["default_weapon"],
                "state_table_rom_offset": f"0x{st_tbl:06X}",
                "state_ptrs": state_ptrs,
                "custom_hitstun_block": state_ptrs["s04"] != "0x00E908",
                "custom_wakeup": state_ptrs["s0A"] != "0x00E964",
                "custom_front_grab": state_ptrs["s0C"] != "0x00EBB0",
                "custom_back_grab": state_ptrs["s0E"] != "0x00EC54",
                "verified_attacks": hbs,
            }

    return {
        "schema_version": 1,
        "rom_sha256": sha256,
        "prng": {
            "rom_range": ["0x00F6B8", "0x00F6CE"],
            "ram_addr": "0xFFFCDA",
            "algorithm": "d1 = rol16(seed, 2) ^ seed; X = d1 & 1; seed = ((seed << 1) | X) & 0xFFFF",
        },
        "dir8_dz_dx_table": {
            "rom_offset": "0x00EF90",
            "vectors": dir8_vectors,
        },
        "modules": modules_json,
        "classes": classes_json,
    }


def main() -> None:
    rom = ROM_PATH.read_bytes()
    data = extract_all(rom)
    OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    OUT_PATH.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {OUT_PATH.relative_to(ROOT)}: {len(data['modules'])} modules, {len(data['classes'])} classes.")


if __name__ == "__main__":
    main()
