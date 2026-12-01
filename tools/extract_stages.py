#!/usr/bin/env python3
"""Deterministic Mega Drive Stage, Tilemap, Parallax & Enemy Wave Extractor for Streets of Rage 2.

Decodes all 8 Rounds (stage_1..stage_8) and their distinct playable sub-areas directly
from roms/streets_of_rage_2.gen using verified M68000 Stage Loader (0x00910C) and
Scene Script (0x1EF49C) tables:
  - 0x0094B2: Plane A compressed tiles (-> VRAM 0x0000)
  - 0x0095E0: Plane B compressed tiles (-> VRAM 0x2300)
  - 0x00970E: 32x32-tile (256x256px) chunk bank (-> RAM $FF0000)
  - 0x003DE4: Foreground (1.0x) chunk ID sequences
  - 0x003DF6: Parallax background chunk ID sequences
  - 0x009384: Per-section flags (enable_m0, enable_m1, scroll_mode, swap_planes)
  - 0x00983C: Stage base CRAM palettes (Lines 2 & 3)
  - 0x0098DC: Stage BGM ID table
  - 0x1EF49C: Scene scripts (VRAM patches, CRAM patches, enemy & prop spawn streams)
"""

from __future__ import annotations

import hashlib
import json
import math
import pathlib
import struct
from typing import Any

from PIL import Image

from extract_sprites import (
    ROM_PATH,
    ROOT,
    cram_line_to_rgba_list,
    cram_to_rgba,
    decode_tile_4bpp,
    decompress_sor2,
    s16,
    u16,
    u32,
    vdp_cmd_to_vram_addr,
)

ASSETS_DIR = ROOT / "assets"
STAGES_DIR = ASSETS_DIR / "stages"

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

# Exact ROM 18-byte FCCA drop_id (low 7 bits; bit 7 = 2P-only container) -> PickupItem slug
ROM_DROP_ID_MAP = {
    0x00: "knife",
    0x01: "pipe",
    0x02: "pipe",
    0x03: "katana",
    0x04: "kunai",
    0x05: "money_bag",
    0x06: "gold_bar",
    0x07: "1up",
    0x08: "apple",
    0x09: "chicken",
}

# Walkable Z-depth bounds (screen Y pixels in 320x224) per stage
DEFAULT_Z_BOUNDS = {
    1: (136, 212),
    2: (154, 214),
    3: (144, 212),
    4: (156, 212),
    5: (154, 212),
    6: (154, 212),
    7: (156, 212),
    8: (156, 212),
}


def build_chunk_ptr_end_map(rom: bytes, stage_sec_counts: list[int]) -> dict[int, int]:
    """Compute exact byte-range end for every chunk sequence in 0x003DE4 & 0x003DF6.
    All FG/BG chunk sequences across all 8 stages are packed contiguously from 0x003F40..0x004093.
    """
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


def decode_chunk_sequence(
    rom: bytes,
    tbl_addr: int,
    stg: int,
    sec: int,
    max_chunks: int,
    ptr_end_map: dict[int, int],
) -> list[int]:
    fc42 = stg * 2
    fc44 = sec * 2
    stg_ptr = tbl_addr + fc42 + s16(rom, tbl_addr + fc42)
    rel = s16(rom, stg_ptr + fc44)
    if rel == 0:
        return []
    seq_ptr = stg_ptr + rel
    seq_end = ptr_end_map.get(seq_ptr, seq_ptr + 24)
    raw = list(rom[seq_ptr:seq_end])
    # Strip trailing 0x00 68000 word-alignment pad byte on odd-length FG sequences
    if len(raw) >= 4 and raw[-1] == 0x00 and raw[-2] != 0x00 and raw[0] != 0x00:
        raw = raw[:-1]
    seq: list[int] = []
    for cid in raw:
        if cid >= max_chunks or cid == 0x14 or cid == 0xFF:
            break
        seq.append(cid)
    return seq


def render_chunk_strip(
    chunk_buf: bytes,
    chunk_ids: list[int],
    vram: bytearray,
    cram_lines: list[list[tuple[int, int, int, int]]],
    priority_filter: int | None = None,
    height_tiles: int = 28,
) -> Image.Image:
    """Render a horizontal strip of 256x256 (32x32-tile) VDP chunks."""
    if not chunk_ids:
        return Image.new("RGBA", (320, height_tiles * 8), (0, 0, 0, 0))
    width_px = len(chunk_ids) * 256
    height_px = height_tiles * 8
    img = Image.new("RGBA", (width_px, height_px), (0, 0, 0, 0))
    pix = img.load()

    tile_cache: dict[int, list[list[int]]] = {}

    for c_idx, cid in enumerate(chunk_ids):
        c_off = cid * 0x800
        if c_off + 0x800 > len(chunk_buf):
            continue
        base_x = c_idx * 256
        for ty in range(height_tiles):
            row_off = c_off + ty * 64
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
                    t_rows = decode_tile_4bpp(vram, t_idx * 32)
                    tile_cache[t_idx] = t_rows

                pal = cram_lines[pal_line]
                dx0 = base_x + tx * 8
                dy0 = ty * 8
                for py in range(8):
                    sy = 7 - py if vflip else py
                    row = t_rows[sy]
                    for px in range(8):
                        sx = 7 - px if hflip else px
                        ci = row[sx]
                        if ci != 0:
                            pix[dx0 + px, dy0 + py] = pal[ci]
    return img


def render_stage1_downtown_2d(
    rom: bytes,
    chunk_buf: bytes,
    vram: bytearray,
    cram_lines: list[list[tuple[int, int, int, int]]],
    priority_filter: int | None = None,
) -> Image.Image:
    """Render Stage 1 Area 0 full 2D multi-row map (3072x480):
      Row 0 (y=0..256,   x=0..1536):    chunks [4, 5, 6, 8, 9, 12] (sec=0 VRAM)
      Row 1a (y=256..480, x=512..2304): chunks [7, 10, 11, 13, 14, 14, 15] (sec=0 VRAM)
      Row 1b (y=256..480, x=2304..3072): chunks [16, 17, 18] (with sec=3 parked-car VRAM 0x102FD0 -> 0x2300!)
    """
    r0 = render_chunk_strip(chunk_buf, [4, 5, 6, 8, 9, 12], vram, cram_lines, priority_filter, height_tiles=32)
    r1a = render_chunk_strip(chunk_buf, [7, 10, 11, 13, 14, 14, 15], vram, cram_lines, priority_filter, height_tiles=28)
    # Apply Stage 1 sec=3 VRAM update (0x102FD0 -> 0x2300) AND sec=3 CRAM Lines 2&3 for the parked car!
    vram_sec3 = bytearray(vram)
    dec_car, _ = decompress_sor2(rom, 0x102FD0)
    vram_sec3[0x2300 : min(65536, 0x2300 + len(dec_car))] = dec_car[: min(65536, 0x2300 + len(dec_car)) - 0x2300]
    pal_stg = 0x00983C + s16(rom, 0x00983C)
    pal_sec3 = pal_stg + 3 * 2 + s16(rom, pal_stg + 3 * 2)
    l23_s3 = struct.unpack(">32H", rom[pal_sec3 : pal_sec3 + 64])
    cram_sec3 = [cram_lines[0], cram_lines[1], cram_line_to_rgba_list(l23_s3[:16]), cram_line_to_rgba_list(l23_s3[16:32])]
    r1b = render_chunk_strip(chunk_buf, [16, 17, 18], vram_sec3, cram_sec3, priority_filter, height_tiles=28)
    full = Image.new("RGBA", (3072, 480), (0, 0, 0, 0))
    full.alpha_composite(r0, dest=(0, 0))
    full.alpha_composite(r1a, dest=(512, 256))
    full.alpha_composite(r1b, dest=(2304, 256))
    return full


def main() -> None:
    rom = ROM_PATH.read_bytes()
    base_cram_32 = list(struct.unpack(">32H", rom[0x00A5E0:0x00A620]))

    stage_sec_counts = []
    for stg in range(8):
        fc42 = stg * 2
        base = 0x0094B2 + fc42 + s16(rom, 0x0094B2 + fc42)
        nxt = 0x0094B2 + fc42 + 2 + s16(rom, 0x0094B2 + fc42 + 2)
        stage_sec_counts.append((nxt - base) // 4)
    ptr_end_map = build_chunk_ptr_end_map(rom, stage_sec_counts)

    stages_manifest: dict[str, Any] = {
        "schema_version": 1,
        "rom_sha1": hashlib.sha1(rom).hexdigest(),
        "stages": [],
    }

    for stg in range(8):
        stage_num = stg + 1
        fc42 = stg * 2
        vram = bytearray(65536)
        cram = base_cram_32[:] + [0] * 32
        chunk_buf = b""
        fcd2 = fcd6 = fcca = 0

        stage_out_dir = STAGES_DIR / f"stage_{stage_num}"
        stage_out_dir.mkdir(parents=True, exist_ok=True)

        areas_out: list[dict[str, Any]] = []
        seen_visual_keys: set[tuple[Any, ...]] = set()
        area_counter = 0

        for sec in range(stage_sec_counts[stg]):
            fc44 = sec * 2
            # 1. Load Plane A tiles (0x0094B2 -> VRAM 0x0000)
            pa_tbl = 0x0094B2 + fc42 + s16(rom, 0x0094B2 + fc42)
            pa_ptr = u32(rom, pa_tbl + sec * 4)
            if pa_ptr:
                dec_pa, _ = decompress_sor2(rom, pa_ptr)
                vram[0x0000 : min(0x6000, len(dec_pa))] = dec_pa[: min(0x6000, len(dec_pa))]

            # 2. Load Plane B tiles (0x0095E0 -> VRAM 0x2300)
            pb_tbl = 0x0095E0 + fc42 + s16(rom, 0x0095E0 + fc42)
            pb_ptr = u32(rom, pb_tbl + sec * 4)
            if pb_ptr:
                dec_pb, _ = decompress_sor2(rom, pb_ptr)
                end_b = min(65536, 0x2300 + len(dec_pb))
                vram[0x2300:end_b] = dec_pb[: end_b - 0x2300]

            # 3. Load 32x32 chunk bank (0x00970E -> RAM $FF0000)
            ch_tbl = 0x00970E + fc42 + s16(rom, 0x00970E + fc42)
            ch_ptr = u32(rom, ch_tbl + sec * 4)
            if ch_ptr:
                chunk_buf, _ = decompress_sor2(rom, ch_ptr)

            # 4. Load Stage CRAM Lines 2 & 3 (0x00983C)
            pal_stg = 0x00983C + fc42 + s16(rom, 0x00983C + fc42)
            pal_sec = pal_stg + fc44 + s16(rom, pal_stg + fc44)
            cram[32:64] = list(struct.unpack(">32H", rom[pal_sec : pal_sec + 64]))

            # 5. Execute Scene Script (0x1EF49C) for VRAM/CRAM patches & enemy/prop streams
            scn_stg = 0x1EF49C + fc42 + s16(rom, 0x1EF49C + fc42)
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
                    vram_dst = vdp_cmd_to_vram_addr(vdp_cmd)
                    dec_b, _ = decompress_sor2(rom, src_ptr)
                    end = min(65536, vram_dst + len(dec_b))
                    vram[vram_dst:end] = dec_b[: end - vram_dst]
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

            # Parse section flags (0x009384)
            flg_stg = 0x009384 + fc42 + s16(rom, 0x009384 + fc42)
            en_m0, en_m1, scroll_b, swap_b = rom[flg_stg + sec * 4 : flg_stg + sec * 4 + 4]

            max_chunks = max(1, len(chunk_buf) // 0x800)
            fg_chunks = decode_chunk_sequence(rom, 0x003DE4, stg, sec, max_chunks, ptr_end_map) if en_m0 else []
            bg_chunks = decode_chunk_sequence(rom, 0x003DF6, stg, sec, max_chunks, ptr_end_map) if en_m1 else []
            # Stage 6 Jungle (0x00401A, 24B = 12x2 grid): Row 1 (indices 12..23) is the playable jungle floor
            if stage_num == 6 and len(fg_chunks) == 24:
                fg_chunks = fg_chunks[12:24]

            # Parse Enemy Wave Spawns for this section (@rom 0x1EF49C FCD2/FCD6 24-byte records)
            enemies: list[dict[str, Any]] = []
            for stream_idx, stream_ptr in enumerate((fcd2, fcd6)):
                if not stream_ptr:
                    continue
                p = stream_ptr
                while rom[p] != 0xFF and p < len(rom) - 0x18:
                    rec = rom[p : p + 0x18]
                    if rec[1] == fc44:
                        eid = rec[0]
                        trigger_word = u16(rom, p + 6)
                        spawn_x_signed = s16(rom, p + 8)
                        spawn_z_raw = u16(rom, p + 10)
                        pal_line = (rec[3] & 0x30) >> 4
                        tier = rec[3] & 0x0F
                        spawn_tier = (rec[2] >> 4) & 0x0F  # High nibble: 0=always, 1-2=Normal/2P, 3+=Hard/Hardest/Mania
                        is_placed = (stream_idx == 0 and trigger_word == 0 and spawn_x_signed > 0)
                        name_ptr = u32(rom, p + 0x12)
                        name_str = rom[name_ptr : name_ptr + 8].split(b"\x00")[0].decode("ascii", "replace").strip()
                        enemies.append(
                            {
                                "stream": stream_idx,
                                "section": sec,
                                "rom_eid": f"0x{eid:02X}",
                                "name": name_str,
                                "is_placed": is_placed,
                                "trigger_x": trigger_word if stream_idx == 0 else 0,
                                "timer_sec": (trigger_word >> 8) if stream_idx == 1 else 0,
                                "spawn_from_left": (not is_placed) and (spawn_x_signed < 0),
                                "spawn_x": spawn_x_signed,
                                "spawn_z": spawn_z_raw if 100 <= spawn_z_raw <= 504 else 176,
                                "pal_line": pal_line,
                                "tier": tier,
                                "spawn_tier": spawn_tier,
                                "hp_segments_raw": rec[2],
                            }
                        )
                    p += 0x18

            # Parse Breakable Props / Containers for this section (@rom FCCA 18-byte records: X@+10, Z@+12, drop@+16)
            # drop_id == 0xFF denotes non-container event triggers (doors, parked car trigger) -> skip!
            props: list[dict[str, Any]] = []
            if fcca:
                p = fcca
                while p < len(rom) - 0x12 and rom[p] != 0xFF and rom[p + 1] <= stage_sec_counts[stg] * 2:
                    rec = rom[p : p + 0x12]
                    if rec[1] == fc44:
                        oid = rec[0]
                        px_val = u16(rom, p + 10)
                        pz_val = u16(rom, p + 12)
                        drop_id = rec[0x10]
                        if oid != 0x90 and drop_id != 0xFF and px_val >= 64:
                            props.append(
                                {
                                    "rom_oid": f"0x{oid:02X}",
                                    "x": px_val,
                                    "z": pz_val if 120 <= pz_val <= 480 else 168,
                                    "drop_id": drop_id,
                                    "drop_slug": ROM_DROP_ID_MAP.get(drop_id & 0x7F, "apple"),
                                    "two_player_only": bool(drop_id & 0x80),
                                }
                            )
                    p += 0x12

            # Deduplicate repeated or chunk-less camera-lock subsections,
            # merging their enemy waves & props into the current playable area!
            vis_key = (tuple(fg_chunks), tuple(bg_chunks), pa_ptr, pb_ptr, ch_ptr)
            if ((not fg_chunks and not bg_chunks) or vis_key in seen_visual_keys) and areas_out:
                areas_out[-1]["sections_merged"].append(sec)
                areas_out[-1]["enemies"].extend(enemies)
                areas_out[-1]["props"].extend(props)
                continue
            if not fg_chunks and not bg_chunks:
                continue

            seen_visual_keys.add(vis_key)
            area_dir = stage_out_dir / f"area_{area_counter}"
            area_dir.mkdir(parents=True, exist_ok=True)

            cram_lines = [cram_line_to_rgba_list(cram[i * 16 : (i + 1) * 16]) for i in range(4)]
            backdrop_rgba = cram_to_rgba(cram[32], index_zero=False)

            overlay_rel = ""
            camera_path: list[dict[str, Any]] = []
            area_height_px = 224

            if stage_num == 1 and area_counter == 0:
                # Stage 1 Area 0: Full 3072x480 2D multi-row Downtown Street + Diagonal Alley + Parked Car!
                area_height_px = 480
                plane_a_low = render_stage1_downtown_2d(rom, chunk_buf, vram, cram_lines, priority_filter=0)
                plane_a_high = render_stage1_downtown_2d(rom, chunk_buf, vram, cram_lines, priority_filter=1)
                plane_b = render_chunk_strip(chunk_buf, bg_chunks if bg_chunks else [0, 1], vram, cram_lines, priority_filter=0)
                plane_b_high = render_chunk_strip(chunk_buf, bg_chunks if bg_chunks else [0, 1], vram, cram_lines, priority_filter=1)
                camera_path = [
                    {"x": 0, "y": 0},
                    {"x": 768, "y": 0},
                    {"x": 1280, "y": 256},
                    {"x": 3072, "y": 256},
                ]
            elif stage_num == 1 and area_counter == 1:
                # Stage 1 Area 1 (Inside the Bar): first 6 chunks [5..10] = 1536px Bar; next 6 chunks [2,3,0,1,0,1] = Pillars & Cones of Light overlay!
                bar_fg = [5, 6, 7, 8, 9, 10]
                bar_lights = [2, 3, 0, 1, 0, 1]
                fg_chunks = bar_fg
                plane_a_low = render_chunk_strip(chunk_buf, bar_fg, vram, cram_lines, priority_filter=0)
                plane_a_high = render_chunk_strip(chunk_buf, bar_fg, vram, cram_lines, priority_filter=1)
                plane_b = Image.new("RGBA", (320, 224), (0, 0, 0, 0))
                plane_b_high = Image.new("RGBA", (320, 224), (0, 0, 0, 0))
                plane_overlay = render_chunk_strip(chunk_buf, bar_lights, vram, cram_lines, priority_filter=None)
                plane_overlay.save(area_dir / "plane_overlay.png")
                overlay_rel = str((area_dir / "plane_overlay.png").relative_to(ROOT))
            elif stage_num == 1 and area_counter == 2:
                # Stage 1 Area 2 (Rainy Back Alley): full 1536px alley wall [2,3,2,3,2,3] + animated rain streaks overlay [0,1]!
                alley_fg = [2, 3, 2, 3, 2, 3]
                rain_ov = [0, 1, 0, 1, 0, 1]
                fg_chunks = alley_fg
                plane_a_low = render_chunk_strip(chunk_buf, alley_fg, vram, cram_lines, priority_filter=0)
                plane_a_high = render_chunk_strip(chunk_buf, alley_fg, vram, cram_lines, priority_filter=1)
                plane_b = Image.new("RGBA", (320, 224), (0, 0, 0, 0))
                plane_b_high = Image.new("RGBA", (320, 224), (0, 0, 0, 0))
                plane_overlay = render_chunk_strip(chunk_buf, rain_ov, vram, cram_lines, priority_filter=None)
                plane_overlay.save(area_dir / "plane_overlay.png")
                overlay_rel = str((area_dir / "plane_overlay.png").relative_to(ROOT))
            elif stage_num == 6 and area_counter == 2 and areas_out:
                # Stage 6 Area 2 (Boss Jungle Arena): reuse Area 1's jungle floor instead of a blank 320px red box!
                prev_dir = stage_out_dir / "area_1"
                plane_a_low = Image.open(prev_dir / "plane_a_low.png").crop((0, 0, 640, 224))
                plane_a_high = Image.open(prev_dir / "plane_a_high.png").crop((0, 0, 640, 224))
                plane_b = Image.open(prev_dir / "plane_b.png")
                plane_b_high = Image.new("RGBA", (320, 224), (0, 0, 0, 0))
            else:
                plane_a_low = render_chunk_strip(chunk_buf, fg_chunks, vram, cram_lines, priority_filter=0)
                plane_a_high = render_chunk_strip(chunk_buf, fg_chunks, vram, cram_lines, priority_filter=1)
                # Crop trailing empty pixels on single-screen elevators (Stage 4 Area 2, Stage 7 Area 1) & Stage 6 Jungle right edge
                if (stage_num == 4 and area_counter == 2) or (stage_num == 7 and area_counter == 1):
                    plane_a_low = plane_a_low.crop((0, 0, 320, 224))
                    plane_a_high = plane_a_high.crop((0, 0, 320, 224))
                elif stage_num == 6 and area_counter == 1 and plane_a_low.width > 2944:
                    plane_a_low = plane_a_low.crop((0, 0, 2944, 224))
                    plane_a_high = plane_a_high.crop((0, 0, 2944, 224))
                b_src = bg_chunks if bg_chunks else fg_chunks[:2]
                plane_b = render_chunk_strip(chunk_buf, b_src, vram, cram_lines, priority_filter=0)
                plane_b_high = render_chunk_strip(chunk_buf, b_src, vram, cram_lines, priority_filter=1)

            # Composite preview for visual inspection (true VDP order: Backdrop -> B_low -> A_low -> B_high -> A_high)
            comp_w = max(plane_a_low.width, 320)
            comp = Image.new("RGBA", (comp_w, area_height_px), backdrop_rgba)
            for bx in range(0, comp_w, max(1, plane_b.width)):
                comp.alpha_composite(plane_b, dest=(bx, 0))
            comp.alpha_composite(plane_a_low, dest=(0, 0))
            if plane_b_high.getbbox() is not None:
                for bx in range(0, comp_w, max(1, plane_b_high.width)):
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

            z_min, z_max = DEFAULT_Z_BOUNDS[stage_num]
            files_dict = {
                "plane_b": str((area_dir / "plane_b.png").relative_to(ROOT)),
                "plane_a_low": str((area_dir / "plane_a_low.png").relative_to(ROOT)),
                "plane_a_high": str((area_dir / "plane_a_high.png").relative_to(ROOT)),
                "preview": str((area_dir / "preview_composite.png").relative_to(ROOT)),
            }
            if plane_b_high_rel:
                files_dict["plane_b_high"] = plane_b_high_rel
            if overlay_rel:
                files_dict["plane_overlay"] = overlay_rel
            area_meta = {
                "stage": stage_num,
                "area_index": area_counter,
                "sections_merged": [sec],
                "width_px": comp_w,
                "height_px": area_height_px,
                "plane_b_width_px": plane_b.width,
                "parallax_ratio_x": 0.5 if bg_chunks else 0.25,
                "swap_planes": bool(swap_b),
                "scroll_mode": scroll_b & 0x7F,
                "backdrop_rgba": list(backdrop_rgba),
                "walkable_z": {"min": z_min, "max": z_max},
                "camera_path": camera_path,
                "fg_chunk_ids": fg_chunks,
                "bg_chunk_ids": bg_chunks,
                "files": files_dict,
                "enemies": enemies,
                "props": props,
            }
            (area_dir / "stage_meta.json").write_text(json.dumps(area_meta, indent=2) + "\n", encoding="utf-8")
            areas_out.append(area_meta)
            area_counter += 1

        # Re-save merged stage_meta.json files and compute authentic monotonic effective_trigger_x
        for am in areas_out:
            # Stage 1 Area 1 (Inside the Bar): exclude the cutscene-only Barbon (0x0E) who belongs to Area 2 Boss fight
            if stage_num == 1 and am["area_index"] == 1:
                am["enemies"] = [e for e in am["enemies"] if e.get("rom_eid") != "0x0E"]
            sec_list = sorted(set(e.get("section", 0) for e in am["enemies"]))
            sec_rank = {s: idx for idx, s in enumerate(sec_list)}
            max_w = max(320, am["width_px"] - 320)
            for e in am["enemies"]:
                sr = sec_rank.get(e.get("section", 0), 0)
                base_x = int((sr / max(1, len(sec_list))) * max_w)
                if e.get("is_placed"):
                    # Exact ROM world-placed enemy: activates as camera approaches its exact world X!
                    e["effective_trigger_x"] = max(0, min(max_w, int(e.get("spawn_x", 0)) - 320))
                elif e.get("stream") == 1:
                    # Timer reinforcement stream (FCD6): anchored to its ROM section's X-span
                    t_sec = int(e.get("timer_sec", 0))
                    delay_x = max(0, (0x99 - t_sec) * 6) if t_sec > 0 else 96
                    e["effective_trigger_x"] = min(max_w, base_x + delay_x)
                else:
                    tx = int(e.get("trigger_x", 0))
                    e["effective_trigger_x"] = min(max_w, tx if tx > 0 else base_x)
                # Stage 1 Area 2 (Rainy Alley): place Barbon Boss encounter at the end of the alley, not x=0
                if stage_num == 1 and am["area_index"] == 2 and e.get("rom_eid") == "0x0E":
                    e["effective_trigger_x"] = max_w - 64
            am["enemies"].sort(key=lambda e: (e["effective_trigger_x"], e.get("section", 0), 0 if e.get("rom_eid") == "0x08" else 1))
            locks = sorted({e["effective_trigger_x"] for e in am["enemies"] if e["effective_trigger_x"] > 0})
            am["camera_locks_x"] = locks[:8]
            adir = stage_out_dir / f"area_{am['area_index']}"
            (adir / "stage_meta.json").write_text(json.dumps(am, indent=2) + "\n", encoding="utf-8")

        stage_entry = {
            "stage": stage_num,
            "name": STAGE_NAMES[stg],
            "raw_section_count": stage_sec_counts[stg],
            "area_count": len(areas_out),
            "areas": [
                {
                    "area_index": a["area_index"],
                    "width_px": a["width_px"],
                    "enemy_count": len(a["enemies"]),
                    "prop_count": len(a["props"]),
                    "meta_file": f"assets/stages/stage_{stage_num}/area_{a['area_index']}/stage_meta.json",
                }
                for a in areas_out
            ],
        }
        stages_manifest["stages"].append(stage_entry)
        tot_e = sum(len(a["enemies"]) for a in areas_out)
        print(f"Stage {stage_num} ({STAGE_NAMES[stg]:36s}): {len(areas_out)} areas, {tot_e:3d} enemy spawns")

    (STAGES_DIR / "stages_manifest.json").write_text(json.dumps(stages_manifest, indent=2) + "\n", encoding="utf-8")
    print("Done! Extracted all 8 Stages and their sub-areas.")


if __name__ == "__main__":
    main()
