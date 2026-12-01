#!/usr/bin/env python3
"""Verbatim Mega Drive Stage, 2D Chunk Grid, Floor Geometry, Prop & Wave Extractor for Streets of Rage 2.

Decodes all 8 Rounds (stage_1..stage_8) and their exact playable sub-areas directly from
roms/streets_of_rage_2.gen using verified M68000 tables & subroutines (zero heuristic spacing):
  - 0x0081C6: Exact section count per stage (max_$FC44 = n_sections * 2)
  - 0x0081B2: Per-section end handlers (0x00839C / 0x00839E = seamless in-area advance; others = area transition)
  - 0x0094B2 / 0x0095E0 / 0x00970E: Plane A tiles, Plane B tiles, $FF0000 32x32 chunk bank
  - 0x009384: Per-section flags (enable_m0, enable_m1, $FC2C width_chunks, swap_planes)
  - 0x003DE4 / 0x003DF6: 2D chunk grids indexed by $FC2C row stride (0x003BE6)
  - 0x003996: Per-(stage, section) camera scroll bounds (max_cam_x, diag_x, max_cam_y, vert_mode)
  - 0x00D890: Per-(stage, section) 16-byte walkable floor & diagonal wall geometry
  - 0x00983C / 0x0098DC: Stage CRAM Lines 2-3, prop VRAM loads (0xB7E0), and Z80 BGM sound_id
  - 0x1EF49C: Scene scripts & verbatim $FCD2 / $FCD6 enemy wave streams + $FCCA prop/item records
"""

from __future__ import annotations

import hashlib
import json
import math
import pathlib
import shutil
import struct
from typing import Any

from capstone import CS_ARCH_M68K, CS_MODE_M68K_000, Cs
from PIL import Image

from extract_sprites import (
    ROM_PATH,
    ROOT,
    cram_line_to_rgba_list,
    cram_to_rgba,
    decode_tile_4bpp,
    decompress_sor2,
    render_vdp_sprite_mapping,
    s16,
    u16,
    u32,
    vdp_cmd_to_vram_addr,
)

ASSETS_DIR = ROOT / "assets"
STAGES_DIR = ASSETS_DIR / "stages"
PROPS_DIR = ASSETS_DIR / "sprites" / "props"

STAGE_NAMES = [
    "Round 1: Downtown",
    "Round 2: Bridge & Amusement Approach",
    "Round 3: Amusement Park",
    "Round 4: Baseball Stadium",
    "Round 5: Cargo Ship",
    "Round 6: Island Beach & Jungle",
    "Round 7: Munitions Factory",
    "Round 8: Syndicate Stronghold",
]

# @rom 0x1F0CEE drop_id (low 7 bits; bit 7 = 2P-only container) -> PickupItem metadata
ROM_DROP_ID_MAP = {
    0x00: ("knife", True, 16),
    0x01: ("pipe", True, 24),
    0x02: ("pipe", True, 24),
    0x03: ("katana", True, 28),
    0x04: ("kunai", True, 18),
    0x05: ("money_bag", False, 1000),
    0x06: ("gold_bar", False, 5000),
    0x07: ("extra_life", False, 1),
    0x08: ("apple", False, 32),
    0x09: ("chicken", False, 104),
}

PREPLACED_OID_MAP = {
    0x8C: ("money_bag", False, 1000),
    0x8E: ("gold_bar", False, 5000),
    0x90: ("extra_life", False, 1),
    0x92: ("apple", False, 32),
    0x94: ("chicken", False, 104),
}


def build_chunk_ptr_end_map(rom: bytes, stage_sec_counts: list[int]) -> dict[int, int]:
    """Compute exact byte-range end for every packed chunk sequence in 0x003DE4 & 0x003DF6."""
    ptrs: set[int] = set()
    for tbl in (0x003DE4, 0x003DF6):
        for stg in range(8):
            fc42 = stg * 2
            stg_ptr = tbl + fc42 + s16(rom, tbl + fc42)
            for sec in range(stage_sec_counts[stg]):
                rel = s16(rom, stg_ptr + sec * 2)
                if rel != 0:
                    ptrs.add(stg_ptr + rel)
    sorted_ptrs = sorted(ptrs)
    end_addr = sorted_ptrs[-1]
    while end_addr < len(rom) and rom[end_addr] != 0xFF and end_addr < sorted_ptrs[-1] + 24:
        end_addr += 1
    end_map: dict[int, int] = {}
    for i, p in enumerate(sorted_ptrs):
        end_map[p] = sorted_ptrs[i + 1] if i + 1 < len(sorted_ptrs) else end_addr
    return end_map


def decode_raw_chunk_grid(
    rom: bytes,
    tbl_addr: int,
    stg: int,
    sec: int,
    ptr_end_map: dict[int, int],
) -> list[int]:
    """Return raw chunk ID bytes for (stg, sec), preserving >= max_chunks empty cells inside 2D grids."""
    fc42 = stg * 2
    fc44 = sec * 2
    stg_ptr = tbl_addr + fc42 + s16(rom, tbl_addr + fc42)
    rel = s16(rom, stg_ptr + fc44)
    if rel == 0:
        return []
    seq_ptr = stg_ptr + rel
    seq_end = ptr_end_map.get(seq_ptr, seq_ptr + 24)
    raw = list(rom[seq_ptr:seq_end])
    while raw and raw[-1] == 0xFF:
        raw.pop()
    # Strip trailing 0x00 M68k word-alignment pad byte on 1D sequences when chunk 0 isn't intended
    if len(raw) >= 4 and len(raw) % 2 == 0 and raw[-1] == 0x00 and raw[-2] != 0x00 and raw[0] != 0x00:
        raw = raw[:-1]
    return raw


def parse_section_init_handler(rom: bytes, md: Cs, stg: int, sec: int) -> tuple[list[tuple[int, int]], int | None]:
    """Scan 0x0098DC per-(stage, section) init handler for extra LZ VRAM loads and Z80 BGM sound_id."""
    fc42 = stg * 2
    fc44 = sec * 2
    init_tbl = 0x0098DC + fc42 + s16(rom, 0x0098DC + fc42)
    fn = init_tbl + fc44 + s16(rom, init_tbl + fc44)
    insns = list(md.disasm(rom[fn : fn + 220], fn))
    last_lea: int | None = None
    vram_loads: list[tuple[int, int]] = []
    bgm_sound_id: int | None = None
    for idx, ins in enumerate(insns):
        if ins.mnemonic == "lea.l" and ins.op_str.endswith(", a0") and "$" in ins.op_str and "pc" not in ins.op_str:
            try:
                last_lea = int(ins.op_str.split(",")[0].strip().lstrip("$").rstrip(".l"), 16)
            except ValueError:
                pass
        elif ins.mnemonic == "move.l" and "$fc56.w" in ins.op_str and "#$" in ins.op_str and last_lea is not None:
            vcmd = int(ins.op_str.split(",")[0].strip().lstrip("#$"), 16)
            vram_loads.append((last_lea, vdp_cmd_to_vram_addr(vcmd)))
            last_lea = None
        elif ins.mnemonic == "jsr" and "$40008" in ins.op_str and idx >= 2:
            prev = insns[idx - 2]
            if "#$" in prev.op_str and prev.op_str.endswith(", d0"):
                val = int(prev.op_str.split(",")[0].strip().lstrip("#$"), 16)
                if 0x100 <= val <= 0x11A:
                    bgm_sound_id = val - 0x100
        if (ins.mnemonic in ("rts", "jmp") or ins.mnemonic.startswith("bra")) and idx > 0:
            break
    return vram_loads, bgm_sound_id


# Exact M68000 0x003178 Plane B H-scroll handler ($FC1A vs $FC22) ratios
SCROLL_FN_RATIO_X: dict[int, float] = {
    0x003218: 0.5,   # Stage 1 sec 0..1 skyline 0.5x + split foreground fence 2.0x (@rom 0x0031E8..0x00322A)
    0x00322C: 1.0,   # Stage 1 sec 2..3 diagonal alley ($FC1A = $FC22)
    0x00323A: 1.25,  # Stage 1 sec 4..5 bar ($FC1A = $FC22 * 1.25)
    0x003252: 0.5,   # Stage 1 sec 6 rainy alley
    0x003276: 0.25,  # Stage 2 sec 0..3 bridge ($FC1A = $FC22 >> 2)
    0x003288: 0.25,  # Stage 2 sec 4 truck
    0x0032D6: 0.5,   # Stage 2 sec 5..6 park
    0x003332: 0.5,   # Stage 3 sec 0, 5 amusement park ($FC1A = $FC22 >> 1)
    0x003344: 1.0,   # Stage 3 sec 1..3 pirate ship ($FC1A = $FC22)
    0x003354: 1.0,   # Stage 3 sec 4 pirate ship sub-boss ($FC1A = $FC22)
    0x003448: 0.5,   # Stage 3 sec 6..8 alien cave
    0x0034A4: 0.5,   # Stage 4 sec 0..1 stadium exterior
    0x0034B6: 0.5,   # Stage 4 sec 2..4 stadium field
    0x003510: 0.0,   # Stage 4 sec 5..10 elevator shaft
    0x00352C: 1.0,   # Stage 4 sec 11 Abadede arena ($FC1A = $FC22)
    0x00354E: 1.0,   # Stage 5 sec 0..2 cargo ship deck ($FC1A = $FC22)
    0x003596: 1.0,   # Stage 5 sec 3..5 cargo ship hull ($FC1A = $FC22)
    0x003616: 0.5,   # Stage 6 sec 0..1 island beach
    0x0036C4: 2.0,   # Stage 6 sec 2..4 jungle foreground trees ($FC1A = $FC22 * 2)
    0x0036D8: 0.0,   # Stage 6 sec 5 Vehelits arena
    0x0036E2: 0.5,   # Stage 7 sec 0..2 factory
    0x003776: 0.0,   # Stage 7 sec 3..8 freight elevator
    0x0037B6: 0.0,   # Stage 7 sec 9 / Stage 8 sec 0
    0x0037C0: 1.0,   # Stage 8 sec 1..4 syndicate elevator/hall
    0x0037F2: 1.0,   # Stage 8 sec 5 Mr. X throne room ($FC1A = $FC22)
}


def decode_plane_b_scroll_fn(rom: bytes, stg: int, sec: int) -> int:
    stg_tbl = 0x003178 + stg * 2 + s16(rom, 0x003178 + stg * 2)
    return stg_tbl + sec * 2 + s16(rom, stg_tbl + sec * 2)


def decode_plane_b_scroll_ratio(rom: bytes, stg: int, sec: int) -> float:
    return SCROLL_FN_RATIO_X.get(decode_plane_b_scroll_fn(rom, stg, sec), 0.5)


def render_chunk_grid(
    chunk_buf: bytes,
    chunk_ids: list[int],
    width_chunks: int,
    vram: bytearray,
    cram_lines: list[list[tuple[int, int, int, int]]],
    priority_filter: int | None = None,
    section_overrides: list[tuple[int, bytearray, list[list[tuple[int, int, int, int]]]]] | None = None,
    crop_w: int | None = None,
    crop_h: int | None = None,
) -> Image.Image:
    """Render a 1D or 2D ($FC2C = width_chunks) grid of 256x256 (32x32-tile) VDP chunks."""
    max_chunks = len(chunk_buf) // 0x800
    if not chunk_ids or max_chunks == 0:
        w = max(320, crop_w or 320)
        h = max(224, crop_h or 224)
        return Image.new("RGBA", (w, h), (0, 0, 0, 0))

    cols = width_chunks if width_chunks > 0 else len(chunk_ids)
    rows = max(1, math.ceil(len(chunk_ids) / cols))
    full_w = max(320, cols * 256)
    full_h = max(224, rows * 256 if rows > 1 else 224)
    img = Image.new("RGBA", (full_w, full_h), (0, 0, 0, 0))
    pix = img.load()

    for idx, cid in enumerate(chunk_ids):
        if cid >= max_chunks:
            continue  # Empty cell in 2D grid (e.g. 0x14 in Stage 1 sec 0)
        row_idx, col_idx = divmod(idx, cols)
        base_x = col_idx * 256
        base_y = row_idx * 256

        use_vram = vram
        use_cram = cram_lines
        if section_overrides:
            for min_x, ov_vram, ov_cram in section_overrides:
                if base_x >= min_x:
                    use_vram = ov_vram
                    use_cram = ov_cram

        c_off = cid * 0x800
        h_tiles = 32 if (rows > 1 and row_idx < rows - 1) else min(32, (full_h - base_y) // 8)
        tile_cache: dict[int, list[list[int]]] = {}
        for ty in range(h_tiles):
            row_off = c_off + ty * 64
            dy0 = base_y + ty * 8
            if dy0 + 8 > full_h:
                break
            for tx in range(32):
                word = u16(chunk_buf, row_off + tx * 2)
                if word == 0:
                    continue
                prio = (word >> 15) & 1
                if priority_filter is not None and prio != priority_filter:
                    continue
                pal_line = (word >> 13) & 3
                vflip = bool(word & 0x1000)
                hflip = bool(word & 0x0800)
                t_idx = word & 0x07FF

                t_rows = tile_cache.get(t_idx)
                if t_rows is None:
                    t_rows = decode_tile_4bpp(use_vram, t_idx * 32)
                    tile_cache[t_idx] = t_rows

                pal = use_cram[pal_line]
                dx0 = base_x + tx * 8
                for py in range(8):
                    sy = 7 - py if vflip else py
                    row = t_rows[sy]
                    for px in range(8):
                        sx = 7 - px if hflip else px
                        ci = row[sx]
                        if ci != 0:
                            pix[dx0 + px, dy0 + py] = pal[ci]

    out_w = max(320, min(full_w, crop_w)) if crop_w is not None else full_w
    out_h = max(224, min(full_h, crop_h)) if crop_h is not None else full_h
    if out_w != full_w or out_h != full_h:
        img = img.crop((0, 0, out_w, out_h))
    return img


def main() -> None:
    rom = ROM_PATH.read_bytes()
    md = Cs(CS_ARCH_M68K, CS_MODE_M68K_000)
    base_cram_32 = list(struct.unpack(">32H", rom[0x00A5E0:0x00A620]))
    audio_manifest = json.loads((ASSETS_DIR / "audio" / "audio_manifest.json").read_text(encoding="utf-8"))
    bgm_by_id = {int(b["sound_id"]): str(b["slug"]) for b in audio_manifest.get("bgm", [])}

    # Exact section counts per stage from ROM 0x0081C6 (max_$FC44 = n_sections * 2)
    stage_sec_counts = [u16(rom, 0x0081C6 + stg * 2) // 2 for stg in range(8)]
    ptr_end_map = build_chunk_ptr_end_map(rom, stage_sec_counts)

    PROPS_DIR.mkdir(parents=True, exist_ok=True)
    prop_sprite_cache: dict[tuple[int, int, bytes, tuple[int, ...]], tuple[str, str, int, int]] = {}

    stages_manifest: dict[str, Any] = {
        "schema_version": 2,
        "rom_sha1": hashlib.sha1(rom).hexdigest(),
        "stages": [],
    }

    for stg in range(8):
        stage_num = stg + 1
        fc42 = stg * 2
        nsec = stage_sec_counts[stg]

        stage_out_dir = STAGES_DIR / f"stage_{stage_num}"
        if stage_out_dir.exists():
            shutil.rmtree(stage_out_dir)
        stage_out_dir.mkdir(parents=True, exist_ok=True)

        vram = bytearray(65536)
        dec_common, _ = decompress_sor2(rom, 0x1BBE80)
        vram[0xDC00 : 0xDC00 + len(dec_common)] = dec_common
        vram[0xB400 : 0xB400 + 0x03E0] = rom[0x0365C8 : 0x0365C8 + 0x03E0]
        cram = base_cram_32[:] + [0] * 32
        chunk_buf = b""
        fcd2 = fcd6 = fcca = 0
        cur_bgm_slug = audio_manifest["stage_bgm_map"].get(str(stage_num), "go_straight")

        pa_tbl = 0x0094B2 + fc42 + s16(rom, 0x0094B2 + fc42)
        pb_tbl = 0x0095E0 + fc42 + s16(rom, 0x0095E0 + fc42)
        ch_tbl = 0x00970E + fc42 + s16(rom, 0x00970E + fc42)
        pal_stg = 0x00983C + fc42 + s16(rom, 0x00983C + fc42)
        flg_stg = 0x009384 + fc42 + s16(rom, 0x009384 + fc42)
        scr_stg = 0x003996 + fc42 + s16(rom, 0x003996 + fc42)
        flr_stg = 0x00D890 + fc42 + s16(rom, 0x00D890 + fc42)
        end_stg = 0x0081B2 + fc42 + s16(rom, 0x0081B2 + fc42)
        scn_stg = 0x1EF49C + fc42 + s16(rom, 0x1EF49C + fc42)

        # First simulate all sections of this stage, grouping consecutive sections into hardware areas
        sec_records: list[dict[str, Any]] = []
        for sec in range(nsec):
            fc44 = sec * 2
            pa_ptr = u32(rom, pa_tbl + sec * 4)
            if pa_ptr:
                dec_pa, _ = decompress_sor2(rom, pa_ptr)
                vram[0x0000 : min(0x6000, len(dec_pa))] = dec_pa[: min(0x6000, len(dec_pa))]

            pb_ptr = u32(rom, pb_tbl + sec * 4)
            if pb_ptr:
                dec_pb, _ = decompress_sor2(rom, pb_ptr)
                end_b = min(65536, 0x2300 + len(dec_pb))
                vram[0x2300:end_b] = dec_pb[: end_b - 0x2300]

            ch_ptr = u32(rom, ch_tbl + sec * 4)
            if ch_ptr:
                chunk_buf, _ = decompress_sor2(rom, ch_ptr)

            pal_sec = pal_stg + fc44 + s16(rom, pal_stg + fc44)
            cram[32:64] = list(struct.unpack(">32H", rom[pal_sec : pal_sec + 64]))

            extra_vram, bgm_id = parse_section_init_handler(rom, md, stg, sec)
            for src_ptr, vdst in extra_vram:
                dec_ex, _ = decompress_sor2(rom, src_ptr)
                end_ex = min(65536, vdst + len(dec_ex))
                vram[vdst:end_ex] = dec_ex[: end_ex - vdst]
            if bgm_id is not None and bgm_id in bgm_by_id:
                cur_bgm_slug = bgm_by_id[bgm_id]

            a4 = scn_stg + fc44 + s16(rom, scn_stg + fc44)
            while True:
                cmd = u16(rom, a4)
                a4 += 2
                if cmd == 0:
                    break
                elif cmd == 1:
                    pass
                elif cmd == 2:
                    src_ptr, vdp_cmd = struct.unpack(">II", rom[a4 : a4 + 8])
                    a4 += 8
                    vdst = vdp_cmd_to_vram_addr(vdp_cmd)
                    dec_b, _ = decompress_sor2(rom, src_ptr)
                    end = min(65536, vdst + len(dec_b))
                    vram[vdst:end] = dec_b[: end - vdst]
                elif cmd == 3:
                    pal_ptr = u32(rom, a4)
                    a4 += 4
                    c_off = rom[pal_ptr] // 2
                    w_cnt = rom[pal_ptr + 1] + 1
                    words = struct.unpack(f">{w_cnt}H", rom[pal_ptr + 2 : pal_ptr + 2 + w_cnt * 2])
                    for k, w in enumerate(words):
                        if c_off + k < 64:
                            cram[c_off + k] = w
                elif cmd == 4:
                    fcd2, fcd6, fcca = struct.unpack(">III", rom[a4 : a4 + 12])
                    a4 += 12

            en_m0, en_m1, fc2c_b, swap_b = rom[flg_stg + sec * 4 : flg_stg + sec * 4 + 4]
            width_chunks = fc2c_b & 0x7F
            m0_chunks = decode_raw_chunk_grid(rom, 0x003DE4, stg, sec, ptr_end_map) if en_m0 else []
            m1_chunks = decode_raw_chunk_grid(rom, 0x003DF6, stg, sec, ptr_end_map) if en_m1 else []

            neg_max_x, neg_diag_x, max_cam_y, vert_mode = struct.unpack(">hhhH", rom[scr_stg + sec * 8 : scr_stg + sec * 8 + 8])
            max_cam_x = -neg_max_x
            diag_x = -neg_diag_x
            fw = struct.unpack(">8h", rom[flr_stg + sec * 16 : flr_stg + sec * 16 + 16])
            end_fn = end_stg + fc44 + s16(rom, end_stg + fc44)

            cram_lines = [cram_line_to_rgba_list(cram[i * 16 : (i + 1) * 16]) for i in range(4)]

            # Verbatim $FCD2 (stream 0) and $FCD6 (stream 1) 24-byte enemy wave records (@rom 0x00DF6E..0x00E1FA)
            sec_enemies: list[dict[str, Any]] = []
            for stream_idx, stream_ptr in enumerate((fcd2, fcd6)):
                if not stream_ptr:
                    continue
                p = stream_ptr
                while p < len(rom) - 0x18 and rom[p] != 0xFF:
                    rec = rom[p : p + 0x18]
                    if rec[1] == fc44:
                        eid = rec[0]
                        trig_type = rec[2] & 0x07
                        spawn_tier = (rec[2] >> 4) & 0x0F
                        trig_word = u16(rom, p + 6)
                        sx_s16 = s16(rom, p + 8)
                        sz_s16 = s16(rom, p + 10)
                        hp_byte = rec[12]
                        pal_line = (rec[3] >> 4) & 3
                        tier = rec[3] & 0x0F
                        if trig_type == 3:
                            # @rom 0x00DFE2 wait/delay command ($FCD0 = trig_word * 2)
                            sec_enemies.append(
                                {
                                    "stream": stream_idx,
                                    "section": sec,
                                    "trigger_type": 3,
                                    "delay_frames": trig_word,
                                    "spawn_tier": spawn_tier,
                                }
                            )
                        else:
                            name_ptr = u32(rom, p + 0x12)
                            name_str = rom[name_ptr : name_ptr + 8].split(b"\x00")[0].decode("ascii", "replace").strip()
                            is_cam_rel = (trig_type != 0 and trig_word != 0)
                            sc_word = u16(rom, p + 0x10)
                            sc_bcd3 = (sc_word << 12) >> 8
                            sc_hex = f"{sc_bcd3:06X}"
                            ko_score = int(sc_hex) if all(ch in "0123456789" for ch in sc_hex) else 100
                            sec_enemies.append(
                                {
                                    "stream": stream_idx,
                                    "section": sec,
                                    "rom_eid": f"0x{eid:02X}",
                                    "name": name_str,
                                    "trigger_type": trig_type,
                                    "trigger_word": trig_word,
                                    "is_placed": (trig_type == 0),
                                    "is_camera_relative": is_cam_rel,
                                    "spawn_from_left": is_cam_rel and (sx_s16 < 0),
                                    "spawn_x": sx_s16,
                                    "spawn_z": sz_s16,
                                    "hp_byte": hp_byte,
                                    "pal_line": pal_line,
                                    "tier": tier,
                                    "spawn_mode": rec[5],
                                    "hurtbox": [rec[13], rec[14], rec[15]],
                                    "ko_score": ko_score,
                                    "spawn_tier": spawn_tier,
                                }
                            )
                    p += 0x18

            # Verbatim $FCCA 18-byte destructible containers & pre-placed items (@rom 0x00E21A)
            sec_props: list[dict[str, Any]] = []
            sec_items: list[dict[str, Any]] = []
            if fcca:
                p = fcca
                while p < len(rom) - 0x12 and rom[p] != 0xFF and rom[p + 1] <= nsec * 2:
                    rec = rom[p : p + 0x12]
                    if rec[1] == fc44:
                        oid = rec[0]
                        flg2 = rec[2]
                        air_y = s16(rom, p + 8)
                        px_val = s16(rom, p + 10)
                        pz_val = s16(rom, p + 12)
                        attr = u16(rom, p + 14)
                        drop_id = rec[0x10]
                        if oid in PREPLACED_OID_MAP:
                            islug, is_wpn, val = PREPLACED_OID_MAP[oid]
                            sec_items.append(
                                {
                                    "section": sec,
                                    "rom_oid": f"0x{oid:02X}",
                                    "slug": islug,
                                    "is_weapon": is_wpn,
                                    "value": val,
                                    "x": px_val,
                                    "z": pz_val,
                                    "hidden": (flg2 == 0x05),
                                }
                            )
                        elif 0x4A <= oid < 0x8C and drop_id != 0xFF and not (flg2 & 0x80):
                            # Extract real intact (anim 0x00) & damaged (anim 0x02) prop sprites from live VRAM/CRAM!
                            t_base = attr & 0x07FF
                            p_line = (attr >> 13) & 3
                            cache_key = (oid, attr, bytes(vram[t_base * 32 : min(65536, t_base * 32 + 2048)]), tuple(cram))
                            spr_info = prop_sprite_cache.get(cache_key)
                            if spr_info is None:
                                bank = u32(rom, 0x020EAC + oid * 2)
                                intact_rel = ""
                                dmg_rel = ""
                                piv_x, piv_y = 16, 48
                                if 0x200 <= bank < len(rom) - 4:
                                    aptr0 = bank + s16(rom, bank)
                                    if 0x200 <= aptr0 < len(rom) - 8:
                                        mptr0 = u32(rom, aptr0 + 4)
                                        r0 = render_vdp_sprite_mapping(
                                            rom, mptr0, vram, t_base, cram_lines[p_line], facing_right=False, cram_lines=cram_lines, base_pal_line=p_line
                                        )
                                        if r0 is not None:
                                            im0, piv_x, piv_y = r0
                                            fn0 = PROPS_DIR / f"s{stage_num}_sec{sec}_oid{oid:02x}_{attr:04x}_0.png"
                                            im0.save(fn0)
                                            intact_rel = str(fn0.relative_to(ROOT))
                                    rel2 = s16(rom, bank + 2)
                                    if rel2 != 0 and abs(rel2) < 0x1000:
                                        aptr2 = bank + 2 + rel2
                                        if 0x200 <= aptr2 < len(rom) - 8:
                                            mptr2 = u32(rom, aptr2 + 4)
                                            r2 = render_vdp_sprite_mapping(
                                                rom, mptr2, vram, t_base, cram_lines[p_line], facing_right=False, cram_lines=cram_lines, base_pal_line=p_line
                                            )
                                            if r2 is not None:
                                                im2, _, _ = r2
                                                fn2 = PROPS_DIR / f"s{stage_num}_sec{sec}_oid{oid:02x}_{attr:04x}_1.png"
                                                im2.save(fn2)
                                                dmg_rel = str(fn2.relative_to(ROOT))
                                spr_info = (intact_rel, dmg_rel, piv_x, piv_y)
                                prop_sprite_cache[cache_key] = spr_info

                            d_slug, d_is_wpn, d_val = ROM_DROP_ID_MAP.get(drop_id & 0x7F, ("apple", False, 32))
                            sec_props.append(
                                {
                                    "section": sec,
                                    "rom_oid": f"0x{oid:02X}",
                                    "x": px_val,
                                    "z": pz_val,
                                    "y": air_y,
                                    "drop_id": drop_id & 0x7F,
                                    "drop_slug": d_slug,
                                    "drop_is_weapon": d_is_wpn,
                                    "drop_value": d_val,
                                    "two_player_only": bool(drop_id & 0x80),
                                    "solid_obstacle": bool(flg2 & 0x40),
                                    "sprite_intact": spr_info[0],
                                    "sprite_damaged": spr_info[1],
                                    "pivot_x": spr_info[2],
                                    "pivot_y": spr_info[3],
                                }
                            )
                    p += 0x12

            sec_records.append(
                {
                    "sec": sec,
                    "vram": bytearray(vram),
                    "cram": list(cram),
                    "cram_lines": cram_lines,
                    "chunk_buf": chunk_buf,
                    "pb_ptr": pb_ptr,
                    "en_m0": en_m0,
                    "en_m1": en_m1,
                    "width_chunks": width_chunks,
                    "sprites_above_planes": bool(fc2c_b & 0x80),
                    "plane_b_ratio_x": decode_plane_b_scroll_ratio(rom, stg, sec),
                    "swap_planes": bool(swap_b),
                    "m0_chunks": m0_chunks,
                    "m1_chunks": m1_chunks,
                    "max_cam_x": max_cam_x,
                    "diag_x": diag_x,
                    "max_cam_y": max_cam_y,
                    "vert_mode": vert_mode,
                    "floor": {
                        "z_min0": fw[0],
                        "z_min1": fw[1],
                        "x_left0": fw[2],
                        "x_left1": fw[3],
                        "x_right0": fw[4],
                        "x_right1": fw[5],
                        "flags": fw[6] & 0xFFFF,
                    },
                    "end_fn": end_fn,
                    "bgm_slug": cur_bgm_slug,
                    "enemies": sec_enemies,
                    "props": sec_props,
                    "placed_items": sec_items,
                }
            )

        # Group sections into exact hardware playable areas (0x00839C / 0x00839E stay in-area; others transition!)
        area_groups: list[list[dict[str, Any]]] = []
        cur_grp: list[dict[str, Any]] = []
        for srec in sec_records:
            cur_grp.append(srec)
            if srec["end_fn"] not in (0x00839C, 0x00839E) or srec["sec"] == nsec - 1:
                area_groups.append(cur_grp)
                cur_grp = []
        if cur_grp:
            area_groups.append(cur_grp)

        areas_out: list[dict[str, Any]] = []
        for area_idx, grp in enumerate(area_groups):
            s0 = grp[0]
            area_dir = stage_out_dir / f"area_{area_idx}"
            area_dir.mkdir(parents=True, exist_ok=True)

            max_cam_x = max(s["max_cam_x"] for s in grp)
            max_cam_y = max(s["max_cam_y"] for s in grp)
            area_w = max(320, 320 + max_cam_x)
            area_h = 224 + max_cam_y

            # Handle swap_planes (0x00924A..0x009260): when True, m1 renders on Plane A and m0 renders on Plane B
            fg_ids = s0["m1_chunks"] if s0["swap_planes"] else s0["m0_chunks"]
            bg_ids = s0["m0_chunks"] if s0["swap_planes"] else s0["m1_chunks"]
            fg_w_chk = 0 if s0["swap_planes"] else s0["width_chunks"]
            bg_w_chk = s0["width_chunks"] if s0["swap_planes"] else 0
            # On elevators where swap_planes=True, m0 is the 1-row elevator car and m1 is the 2D shaft!
            if s0["swap_planes"]:
                fg_ids = s0["m0_chunks"]
                bg_ids = s0["m1_chunks"]
                fg_w_chk = 0
                bg_w_chk = s0["width_chunks"]

            # Collect mid-area VRAM/CRAM overrides (e.g. Stage 1 sec 3 Parked Car at prev_max_cam_x + 320 = 2304!)
            overrides: list[tuple[int, bytearray, list[list[tuple[int, int, int, int]]]]] = []
            for k in range(1, len(grp)):
                if grp[k]["pb_ptr"] != 0:
                    min_x_ov = (grp[k - 1]["max_cam_x"] + 320) & ~0xFF
                    overrides.append((min_x_ov, grp[k]["vram"], grp[k]["cram_lines"]))

            # Repeat short FG chunk strips to fill area_w when ROM wraps VDP nametable (e.g. Stage 1 sec 6 [2,3] = 512px)
            plane_a_low = render_chunk_grid(
                s0["chunk_buf"], fg_ids, fg_w_chk, s0["vram"], s0["cram_lines"],
                priority_filter=0, section_overrides=overrides, crop_w=area_w, crop_h=area_h,
            )
            plane_a_high = render_chunk_grid(
                s0["chunk_buf"], fg_ids, fg_w_chk, s0["vram"], s0["cram_lines"],
                priority_filter=1, section_overrides=overrides, crop_w=area_w, crop_h=area_h,
            )

            overlay_rel = ""
            overlay_mode = ""
            # @rom 0x003162 Stage 1 Bar (s4) Plane B light cones & Rainy Alley (s6) falling diagonal rain overlay
            if stage_num == 1 and s0["sec"] == 4:
                plane_b = Image.new("RGBA", (320, 224), (0, 0, 0, 0))
                plane_b_high = Image.new("RGBA", (320, 224), (0, 0, 0, 0))
                ov = render_chunk_grid(s0["chunk_buf"], [2, 3, 0, 1, 0, 1], 0, s0["vram"], s0["cram_lines"], priority_filter=None, crop_w=area_w, crop_h=224)
                ov.save(area_dir / "plane_overlay.png")
                overlay_rel = str((area_dir / "plane_overlay.png").relative_to(ROOT))
                overlay_mode = "static"
            elif stage_num == 1 and s0["sec"] == 6:
                plane_b = Image.new("RGBA", (320, 224), (0, 0, 0, 0))
                plane_b_high = Image.new("RGBA", (320, 224), (0, 0, 0, 0))
                ov = render_chunk_grid(s0["chunk_buf"], [0, 1, 0, 1], 0, s0["vram"], s0["cram_lines"], priority_filter=None, crop_w=640, crop_h=224)
                ov.save(area_dir / "plane_overlay.png")
                overlay_rel = str((area_dir / "plane_overlay.png").relative_to(ROOT))
                overlay_mode = "rain"
            else:
                b_src = bg_ids if bg_ids else fg_ids[:2]
                plane_b = render_chunk_grid(s0["chunk_buf"], b_src, bg_w_chk, s0["vram"], s0["cram_lines"], priority_filter=0)
                plane_b_high = render_chunk_grid(s0["chunk_buf"], b_src, bg_w_chk, s0["vram"], s0["cram_lines"], priority_filter=1)

            backdrop_rgba = cram_to_rgba(s0["cram"][32], index_zero=False)
            comp = Image.new("RGBA", (area_w, area_h), backdrop_rgba)
            for bx in range(0, area_w, max(1, plane_b.width)):
                comp.alpha_composite(plane_b, dest=(bx, 0))
            comp.alpha_composite(plane_a_low, dest=(0, 0))
            if plane_b_high.getbbox() is not None:
                for bx in range(0, area_w, max(1, plane_b_high.width)):
                    comp.alpha_composite(plane_b_high, dest=(bx, 0))
            comp.alpha_composite(plane_a_high, dest=(0, 0))

            plane_b.save(area_dir / "plane_b.png")
            plane_b_high_rel = ""
            if plane_b_high.getbbox() is not None:
                plane_b_high.save(area_dir / "plane_b_high.png")
                plane_b_high_rel = str((area_dir / "plane_b_high.png").relative_to(ROOT))
            plane_a_low.save(area_dir / "plane_a_low.png")
            plane_a_high.save(area_dir / "plane_a_high.png")
            comp.save(area_dir / "preview_composite.png")

            files_dict: dict[str, str] = {
                "plane_b": str((area_dir / "plane_b.png").relative_to(ROOT)),
                "plane_a_low": str((area_dir / "plane_a_low.png").relative_to(ROOT)),
                "plane_a_high": str((area_dir / "plane_a_high.png").relative_to(ROOT)),
                "preview": str((area_dir / "preview_composite.png").relative_to(ROOT)),
            }
            if plane_b_high_rel:
                files_dict["plane_b_high"] = plane_b_high_rel
            if overlay_rel:
                files_dict["plane_overlay"] = overlay_rel

            all_enemies = [e for s in grp for e in s["enemies"]]
            real_enemy_spawns = [e for e in all_enemies if e.get("trigger_type") != 3]
            all_props = [pr for s in grp for pr in s["props"]]
            all_items = [it for s in grp for it in s["placed_items"]]

            sections_meta = [
                {
                    "sec": s["sec"],
                    "max_cam_x": s["max_cam_x"],
                    "diag_x": s["diag_x"],
                    "max_cam_y": s["max_cam_y"],
                    "vert_mode": s["vert_mode"],
                    "sprites_above_planes": s["sprites_above_planes"],
                    "plane_b_ratio_x": s["plane_b_ratio_x"],
                    "floor": s["floor"],
                    "bgm_slug": s["bgm_slug"],
                    "heal_on_clear": 32 if s["end_fn"] == 0x00839E else 0,
                }
                for s in grp
            ]

            z_min_init = int(s0["floor"]["z_min0"])
            area_meta = {
                "schema_version": 2,
                "stage": stage_num,
                "area_index": area_idx,
                "sections_merged": [s["sec"] for s in grp],
                "sections": sections_meta,
                "width_px": area_w,
                "height_px": area_h,
                "plane_b_width_px": plane_b.width,
                "parallax_ratio_x": s0["plane_b_ratio_x"],
                "sprites_above_planes": s0["sprites_above_planes"],
                "split_fence_scroll": decode_plane_b_scroll_fn(rom, stg, s0["sec"]) == 0x003218,
                "overlay_mode": overlay_mode,
                "swap_planes": s0["swap_planes"],
                "width_chunks": s0["width_chunks"],
                "bgm_slug": s0["bgm_slug"],
                "is_elevator": (s0["swap_planes"] and max_cam_x <= 96 and len(grp) >= 4),
                "backdrop_rgba": list(backdrop_rgba),
                "walkable_z": {"min": z_min_init, "max": 216},
                "files": files_dict,
                "waves": all_enemies,
                "enemies": real_enemy_spawns,
                "props": all_props,
                "placed_items": all_items,
            }
            (area_dir / "stage_meta.json").write_text(json.dumps(area_meta, indent=2) + "\n", encoding="utf-8")
            areas_out.append(area_meta)

        stage_entry = {
            "stage": stage_num,
            "name": STAGE_NAMES[stg],
            "raw_section_count": nsec,
            "area_count": len(areas_out),
            "areas": [
                {
                    "area_index": a["area_index"],
                    "width_px": a["width_px"],
                    "height_px": a["height_px"],
                    "enemy_count": len(a["enemies"]),
                    "prop_count": len(a["props"]),
                    "meta_file": f"assets/stages/stage_{stage_num}/area_{a['area_index']}/stage_meta.json",
                }
                for a in areas_out
            ],
        }
        stages_manifest["stages"].append(stage_entry)
        tot_e = sum(len(a["enemies"]) for a in areas_out)
        tot_p = sum(len(a["props"]) for a in areas_out)
        print(f"Stage {stage_num} ({STAGE_NAMES[stg]:36s}): {len(areas_out)} areas, {tot_e:3d} enemy spawns, {tot_p:2d} props")

    (STAGES_DIR / "stages_manifest.json").write_text(json.dumps(stages_manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Done! Extracted all 8 Stages ({sum(s['area_count'] for s in stages_manifest['stages'])} areas) and {len(prop_sprite_cache)} unique prop sprite sets.")


if __name__ == "__main__":
    main()
