#!/usr/bin/env python3
"""Deterministic Mega Drive VDP Sprite, Palette & UI Extractor for Streets of Rage 2.

Implements:
  - Exact M68000 LZ/RLE decompressor from ROM 0x0030C0
  - Exact YM7101 9-bit CRAM -> sRGB non-linear DAC conversion
  - Full 64 KiB VDP VRAM + 64-color CRAM simulator across Stages 1-8 (0x1EF49C / 0x00983C)
  - Exact VDP multi-piece Sprite Mapping renderer from ROM 0x020D0E (column-major, DMA & resident)

Outputs:
  - assets/palettes/{characters,enemies,ui}/ + palettes.json
  - assets/sprites/characters/{max,axel,blaze,skate}/ (frames/*.png, sheet.png, manifest.json)
  - assets/sprites/enemies/<slug>/ (frames/*.png, sheet.png, manifest.json)
  - assets/sprites/{weapons,items,fx}/
  - assets/ui/{fonts,hud,menus}/ + ui_manifest.json
"""

from __future__ import annotations

import hashlib
import json
import math
import pathlib
import struct
from typing import Any

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parents[1]
ROM_PATH = ROOT / "roms" / "streets_of_rage_2.gen"
ASSETS_DIR = ROOT / "assets"

# Hardware-measured YM7101 3-bit RGB -> 8-bit sRGB DAC levels
VDP_DAC = (0, 52, 87, 116, 144, 172, 206, 255)


def u16(data: bytes, off: int) -> int:
    return struct.unpack(">H", data[off : off + 2])[0]


def s16(data: bytes, off: int) -> int:
    return struct.unpack(">h", data[off : off + 2])[0]


def s8(b: int) -> int:
    return b - 256 if b >= 128 else b


def u32(data: bytes, off: int) -> int:
    return struct.unpack(">I", data[off : off + 4])[0]


def cram_to_rgba(cram_word: int, index_zero: bool = False) -> tuple[int, int, int, int]:
    if index_zero:
        return (0, 0, 0, 0)
    r = VDP_DAC[(cram_word >> 1) & 7]
    g = VDP_DAC[(cram_word >> 5) & 7]
    b = VDP_DAC[(cram_word >> 9) & 7]
    return (r, g, b, 255)


def cram_line_to_rgba_list(words: list[int] | tuple[int, ...]) -> list[tuple[int, int, int, int]]:
    return [cram_to_rgba(w, i == 0) for i, w in enumerate(words[:16])]


def save_palette_lut(words: list[int] | tuple[int, ...], path: pathlib.Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    img = Image.new("RGBA", (16, 1))
    px = img.load()
    for i, col in enumerate(cram_line_to_rgba_list(words)):
        px[i, 0] = col
    img.save(path)


def vdp_cmd_to_vram_addr(cmd: int) -> int:
    a_low = (cmd >> 16) & 0x3FFF
    a_hi = (cmd & 0x0003) << 14
    return a_hi | a_low


def decompress_sor2(data: bytes, offset: int) -> tuple[bytes, int]:
    """Exact port of Streets of Rage 2 M68000 LZ/RLE decompressor at 0x0030C0."""
    out = bytearray()
    pos = offset
    while True:
        chunk_start = pos
        lo = data[pos]
        hi = data[pos + 1]
        pos += 2
        chunk_end = chunk_start + ((hi << 8) | lo)
        while pos < chunk_end:
            cmd = data[pos]
            pos += 1
            if cmd & 0x80:
                cnt = ((cmd >> 5) & 0x03) + 4
                dist = ((cmd & 0x1F) << 8) | data[pos]
                pos += 1
                src = len(out) - dist
                for _ in range(cnt):
                    out.append(out[src])
                    src += 1
                while pos < chunk_end and (data[pos] & 0xE0) == 0x60:
                    extra = data[pos] & 0x1F
                    pos += 1
                    if extra == 0:
                        extra = 0x10000
                    for _ in range(extra):
                        out.append(out[src])
                        src += 1
            elif cmd & 0x40:
                cnt = cmd & 0x3F
                if cnt & 0x10:
                    cnt = ((cnt & 0x0F) << 8) | data[pos]
                    pos += 1
                cnt += 4
                val = data[pos]
                pos += 1
                out.extend([val] * cnt)
            else:
                cnt = cmd & 0x3F
                if cnt & 0x20:
                    cnt = ((cnt & 0x1F) << 8) | data[pos]
                    pos += 1
                out.extend(data[pos : pos + cnt])
                pos += cnt
        if pos != chunk_end:
            raise ValueError(f"Decompression chunk mismatch at 0x{offset:06X}: pos=0x{pos:X} != end=0x{chunk_end:X}")
        flag = data[pos]
        pos += 1
        if flag == 0:
            break
    return bytes(out), pos


def decode_tile_4bpp(buf: bytes | bytearray, byte_off: int) -> list[list[int]]:
    """Decode one 8x8 Mega Drive 4bpp planar tile (32 bytes) into 8x8 palette indices."""
    rows: list[list[int]] = []
    if byte_off < 0 or byte_off + 32 > len(buf):
        return [[0] * 8 for _ in range(8)]
    for y in range(8):
        row = []
        base = byte_off + y * 4
        for bx in range(4):
            b = buf[base + bx]
            row.append((b >> 4) & 0x0F)
            row.append(b & 0x0F)
        rows.append(row)
    return rows


def render_vdp_sprite_mapping(
    rom: bytes,
    map_ptr: int,
    tile_source: bytes | bytearray,
    tile_base: int,
    palette_rgba: list[tuple[int, int, int, int]],
    facing_right: bool = True,
    cram_lines: list[list[tuple[int, int, int, int]]] | None = None,
    base_pal_line: int = 0,
) -> tuple[Image.Image, int, int] | None:
    """Assemble one multi-piece VDP sprite frame per ROM routine 0x020D0E.

    Returns (rgba_image, pivot_x, pivot_y) where (pivot_x, pivot_y) is the entity
    ground origin inside the cropped image (so feet sit at y == pivot_y).
    """
    if map_ptr < 0x200 or map_ptr + 6 >= len(rom):
        return None
    piece_cnt_m1 = u16(rom, map_ptr)
    if piece_cnt_m1 > 40:
        return None
    piece_cnt = piece_cnt_m1 + 1

    pieces = []
    min_x, min_y = 9999, 9999
    max_x, max_y = -9999, -9999

    for i in range(piece_cnt):
        poff = map_ptr + 6 + i * 6
        if poff + 6 > len(rom):
            return None
        x_right = s8(rom[poff])
        x_left = s8(rom[poff + 1])
        y_off = s8(rom[poff + 2])
        vdp_sz = rom[poff + 3]
        attr = u16(rom, poff + 4)

        w_tiles = ((vdp_sz >> 2) & 3) + 1
        h_tiles = (vdp_sz & 3) + 1
        px_x = x_right if facing_right else x_left
        px_y = y_off
        px_w = w_tiles * 8
        px_h = h_tiles * 8

        hflip = bool(attr & 0x0800) ^ facing_right
        vflip = bool(attr & 0x1000)
        pal_line = (base_pal_line + ((attr >> 13) & 3)) & 3
        tile_idx = (tile_base + (attr & 0x07FF)) & 0x07FF if tile_base >= 0 else (attr & 0x07FF)

        pieces.append((px_x, px_y, w_tiles, h_tiles, tile_idx, hflip, vflip, pal_line))
        min_x = min(min_x, px_x)
        min_y = min(min_y, px_y)
        max_x = max(max_x, px_x + px_w)
        max_y = max(max_y, px_y + px_h)

    width = max_x - min_x
    height = max_y - min_y
    if width <= 0 or height <= 0 or width > 256 or height > 256:
        return None

    img = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    pix = img.load()

    # Draw back-to-front (VDP draws sprite 0 on top of sprite 1, so draw in reverse order!)
    for px_x, px_y, w_tiles, h_tiles, tile_idx, hflip, vflip, pal_line in reversed(pieces):
        pal = cram_lines[pal_line] if cram_lines is not None else palette_rgba
        pw = w_tiles * 8
        ph = h_tiles * 8
        # Build piece buffer first, then apply piece-level H/V flip
        buf_indices = [[0] * pw for _ in range(ph)]
        t_cur = tile_idx
        for tx in range(w_tiles):
            for ty in range(h_tiles):
                t_rows = decode_tile_4bpp(tile_source, t_cur * 32)
                for ry in range(8):
                    for rx in range(8):
                        buf_indices[ty * 8 + ry][tx * 8 + rx] = t_rows[ry][rx]
                t_cur += 1

        for ly in range(ph):
            sy = (ph - 1 - ly) if vflip else ly
            dy = (px_y - min_y) + ly
            for lx in range(pw):
                sx = (pw - 1 - lx) if hflip else lx
                cidx = buf_indices[sy][sx]
                if cidx != 0:
                    pix[(px_x - min_x) + lx, dy] = pal[cidx]

    pivot_x = -min_x
    pivot_y = -min_y
    return img, pivot_x, pivot_y


def build_contact_sheet(images: list[Image.Image], max_cols: int = 8) -> Image.Image:
    if not images:
        return Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    cell_w = max(im.width for im in images) + 4
    cell_h = max(im.height for im in images) + 4
    cols = min(max_cols, len(images))
    rows = math.ceil(len(images) / cols)
    sheet = Image.new("RGBA", (cols * cell_w, rows * cell_h), (0, 0, 0, 0))
    for idx, im in enumerate(images):
        r, c = divmod(idx, cols)
        ox = c * cell_w + (cell_w - im.width) // 2
        oy = r * cell_h + (cell_h - im.height)
        sheet.paste(im, (ox, oy), im)
    return sheet


def simulate_stage_vram_cram(rom: bytes) -> dict[str, Any]:
    """Simulate VDP VRAM (64 KiB) & CRAM (4x16) across Stages 1-8 to capture exact
    tile pools and palettes for every resident enemy, boss, weapon, item, and prop."""
    base_cram_32 = list(struct.unpack(">32H", rom[0x00A5E0:0x00A620]))
    stage_sec_counts = [u16(rom, 0x0081C6 + stg * 2) // 2 for stg in range(8)]

    enemy_contexts: dict[int, dict[str, Any]] = {}
    enemy_palettes: dict[int, list[tuple[str, tuple[int, ...]]]] = {}
    common_vram = bytearray(65536)

    def load_common_vram(vram: bytearray) -> None:
        dec_common, _ = decompress_sor2(rom, 0x1BBE80)
        vram[0xDC00 : 0xDC00 + len(dec_common)] = dec_common
        vram[0xF000 : 0xF000 + 0x0BE0] = rom[0x032000 : 0x032000 + 0x0BE0]
        vram[0xD680 : 0xD680 + 0x0180] = rom[0x0360A8 : 0x0360A8 + 0x0180]
        vram[0xD280 : 0xD280 + 0x0180] = rom[0x036448 : 0x036448 + 0x0180]
        vram[0xFBE0 : 0xFBE0 + 0x0220] = rom[0x036228 : 0x036228 + 0x0220]
        vram[0xB400 : 0xB400 + 0x03E0] = rom[0x0365C8 : 0x0365C8 + 0x03E0]

    load_common_vram(common_vram)

    for stg in range(8):
        fc42 = stg * 2
        cram = base_cram_32[:] + [0] * 32
        vram = bytearray(65536)
        load_common_vram(vram)
        fcd2 = fcd6 = fcca = 0

        for sec in range(stage_sec_counts[stg]):
            fc44 = sec * 2
            pal_stg = 0x00983C + fc42 + s16(rom, 0x00983C + fc42)
            pal_sec = pal_stg + fc44 + s16(rom, pal_stg + fc44)
            cram[32:64] = list(struct.unpack(">32H", rom[pal_sec : pal_sec + 64]))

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

            for stream_ptr in (fcd2, fcd6):
                if not stream_ptr:
                    continue
                p = stream_ptr
                while rom[p] != 0xFF:
                    rec = rom[p : p + 0x18]
                    if rec[1] == fc44:
                        eid = rec[0]
                        pal_line = (rec[3] & 0x30) >> 4
                        flags_1e = rec[4]
                        name_ptr = u32(rom, p + 0x12)
                        vram_base = u16(rom, p + 0x16)
                        name_str = rom[name_ptr : name_ptr + 8].split(b"\x00")[0].decode("ascii", "replace").strip()
                        pal_words = tuple(cram[pal_line * 16 : (pal_line + 1) * 16])

                        enemy_palettes.setdefault(eid, [])
                        if not any(pw == pal_words for _, pw in enemy_palettes[eid]):
                            enemy_palettes[eid].append((name_str or f"tier_{len(enemy_palettes[eid])}", pal_words))

                        if eid not in enemy_contexts:
                            enemy_contexts[eid] = {
                                "eid": eid,
                                "dma": bool(flags_1e & 0x80),
                                "vram_base": vram_base,
                                "pal_line": pal_line,
                                "pal_words": pal_words,
                                "vram_snapshot": bytes(vram),
                                "stage": stg + 1,
                                "sec": sec + 1,
                            }
                    p += 0x18

    return {
        "base_cram_32": base_cram_32,
        "common_vram": bytes(common_vram),
        "enemy_contexts": enemy_contexts,
        "enemy_palettes": enemy_palettes,
    }


def extract_entity_sprites(
    rom: bytes,
    eid: int,
    slug: str,
    out_dir: pathlib.Path,
    pal_words: tuple[int, ...] | list[int],
    is_dma: bool,
    vram_snapshot: bytes | None = None,
    vram_base: int = 0,
    max_anims: int = 52,
) -> dict[str, Any]:
    """Extract all animation frames for one entity from Master Bank 0x020EAC."""
    bank = u32(rom, 0x020EAC + eid * 2)
    stride = 12 if is_dma else 6
    pal_rgba = cram_line_to_rgba_list(pal_words)

    frames_dir = out_dir / "frames"
    frames_dir.mkdir(parents=True, exist_ok=True)

    # Discover valid animation count safely from relative offsets
    anim_entries = []
    sheet_imgs: list[Image.Image] = []
    seen_map_ptrs: dict[tuple[int, int], str] = {}

    for anim_idx in range(max_anims):
        anim_id = anim_idx * 2
        rel_off = bank + anim_id
        if rel_off + 2 > len(rom):
            break
        rel = s16(rom, rel_off)
        aptr = rel_off + rel
        if not (0x200 <= aptr < len(rom) - 14):
            continue
        fcnt = u16(rom, aptr)
        if fcnt == 0 or fcnt > 48:
            continue

        anim_frames = []
        valid_anim = True
        for fidx in range(fcnt):
            foff = aptr + 2 + fidx * stride
            if foff + stride > len(rom):
                valid_anim = False
                break
            dur = u16(rom, foff)
            if dur == 0 or dur > 180:
                valid_anim = False
                break
            map_ptr = u32(rom, foff + 2)
            if not (0x200 <= map_ptr < len(rom) - 12):
                valid_anim = False
                break

            if is_dma:
                r95 = rom[foff + 7]
                r96 = rom[foff + 9]
                r97 = rom[foff + 11]
                tile_rom_addr = ((r97 << 16) | (r96 << 8) | r95) << 1
                if tile_rom_addr >= len(rom) - 32:
                    valid_anim = False
                    break
                key = (map_ptr, tile_rom_addr)
                fname = seen_map_ptrs.get(key)
                if fname is None:
                    res = render_vdp_sprite_mapping(
                        rom, map_ptr, rom[tile_rom_addr : tile_rom_addr + 8192], 0, pal_rgba, facing_right=True
                    )
                    if res is None:
                        valid_anim = False
                        break
                    im, px, py = res
                    fname = f"anim_{anim_id:02x}_f{fidx:02d}.png"
                    im.save(frames_dir / fname)
                    seen_map_ptrs[key] = fname
                    if len(sheet_imgs) < 48:
                        sheet_imgs.append(im)
                    anim_frames.append(
                        {
                            "file": f"frames/{fname}",
                            "duration": dur,
                            "width": im.width,
                            "height": im.height,
                            "pivot_x": px,
                            "pivot_y": py,
                            "map_ptr": f"0x{map_ptr:06X}",
                            "tile_ptr": f"0x{tile_rom_addr:06X}",
                        }
                    )
                else:
                    # Reuse cached PNG dimensions/pivot
                    im = Image.open(frames_dir / fname)
                    res = render_vdp_sprite_mapping(
                        rom, map_ptr, rom[tile_rom_addr : tile_rom_addr + 8192], 0, pal_rgba, facing_right=True
                    )
                    px, py = (res[1], res[2]) if res else (im.width // 2, im.height)
                    anim_frames.append(
                        {
                            "file": f"frames/{fname}",
                            "duration": dur,
                            "width": im.width,
                            "height": im.height,
                            "pivot_x": px,
                            "pivot_y": py,
                            "map_ptr": f"0x{map_ptr:06X}",
                            "tile_ptr": f"0x{tile_rom_addr:06X}",
                        }
                    )
            else:
                if vram_snapshot is None:
                    valid_anim = False
                    break
                key = (map_ptr, vram_base)
                fname = seen_map_ptrs.get(key)
                res = render_vdp_sprite_mapping(
                    rom, map_ptr, vram_snapshot, vram_base, pal_rgba, facing_right=True
                )
                if res is None:
                    valid_anim = False
                    break
                im, px, py = res
                if fname is None:
                    fname = f"anim_{anim_id:02x}_f{fidx:02d}.png"
                    im.save(frames_dir / fname)
                    seen_map_ptrs[key] = fname
                    if len(sheet_imgs) < 48:
                        sheet_imgs.append(im)
                anim_frames.append(
                    {
                        "file": f"frames/{fname}",
                        "duration": dur,
                        "width": im.width,
                        "height": im.height,
                        "pivot_x": px,
                        "pivot_y": py,
                        "map_ptr": f"0x{map_ptr:06X}",
                        "vram_base": f"0x{vram_base:03X}",
                    }
                )

        if valid_anim and anim_frames:
            anim_entries.append({"anim_id": anim_id, "rom_offset": f"0x{aptr:06X}", "frames": anim_frames})

    if sheet_imgs:
        sheet = build_contact_sheet(sheet_imgs)
        sheet.save(out_dir / "sheet.png")

    manifest = {
        "slug": slug,
        "rom_eid": f"0x{eid:02X}",
        "anim_bank": f"0x{bank:06X}",
        "dma_mode": is_dma,
        "unique_frame_pngs": len(seen_map_ptrs),
        "animation_count": len(anim_entries),
        "animations": anim_entries,
    }
    (out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return manifest


def render_tile_atlas(tile_bytes: bytes, pal_rgba: list[tuple[int, int, int, int]], cols: int = 16) -> Image.Image:
    num_tiles = len(tile_bytes) // 32
    if num_tiles == 0:
        return Image.new("RGBA", (8, 8), (0, 0, 0, 0))
    rows = math.ceil(num_tiles / cols)
    img = Image.new("RGBA", (cols * 8, rows * 8), (0, 0, 0, 0))
    pix = img.load()
    for t in range(num_tiles):
        r, c = divmod(t, cols)
        t_rows = decode_tile_4bpp(tile_bytes, t * 32)
        for y in range(8):
            for x in range(8):
                ci = t_rows[y][x]
                if ci != 0:
                    pix[c * 8 + x, r * 8 + y] = pal_rgba[ci]
    return img


def main() -> None:
    rom = ROM_PATH.read_bytes()
    sim = simulate_stage_vram_cram(rom)
    base_cram_32 = sim["base_cram_32"]
    line0_words = base_cram_32[0:16]
    line1_words = base_cram_32[16:32]
    line0_rgba = cram_line_to_rgba_list(line0_words)
    line1_rgba = cram_line_to_rgba_list(line1_words)

    pal_manifest: dict[str, Any] = {
        "schema_version": 1,
        "rom_sha1": hashlib.sha1(rom).hexdigest(),
        "dac_levels": list(VDP_DAC),
        "characters": {},
        "enemies": {},
        "ui": {},
    }

    # 1. Save base UI/Player CRAM lines
    save_palette_lut(line0_words, ASSETS_DIR / "palettes" / "ui" / "cram_line0_common.png")
    save_palette_lut(line1_words, ASSETS_DIR / "palettes" / "ui" / "cram_line1_players.png")
    pal_manifest["ui"]["cram_line0_common"] = [f"0x{w:04X}" for w in line0_words]
    pal_manifest["ui"]["cram_line1_players"] = [f"0x{w:04X}" for w in line1_words]

    # 2. Extract all 4 Playable Characters (Max, Axel, Blaze, Skate)
    # In SoR2 gameplay, all 4 heroes share CRAM Line 0 (0x00A5E0..0x00A600)!
    hero_specs = [
        (0x00, "max", 52),
        (0x02, "axel", 52),
        (0x04, "blaze", 52),
        (0x06, "skate", 50),
    ]
    summary_chars = []
    for eid, slug, max_a in hero_specs:
        save_palette_lut(line0_words, ASSETS_DIR / "palettes" / "characters" / f"{slug}_p1.png")
        pal_manifest["characters"][f"{slug}_p1"] = [f"0x{w:04X}" for w in line0_words]
        out_dir = ASSETS_DIR / "sprites" / "characters" / slug
        m = extract_entity_sprites(rom, eid, slug, out_dir, line0_words, is_dma=True, max_anims=max_a)
        summary_chars.append((slug, m["animation_count"], m["unique_frame_pngs"]))
        print(f"Character {slug:6s}: {m['animation_count']:2d} anims, {m['unique_frame_pngs']:3d} unique PNG frames")

    # 3. Extract all Enemies & Bosses discovered in Stages 1-8
    enemy_slug_map = {
        0x08: "galsia",
        0x0A: "donovan",
        0x0C: "jack",
        0x0E: "barbon",
        0x10: "electra",
        0x12: "signal",
        0x14: "biker",
        0x16: "ninja_unarmed",
        0x18: "big_ben",
        0x1A: "hakuyo",
        0x1E: "raven",
        0x20: "jet",
        0x22: "zamza",
        0x24: "r_bear",
        0x26: "abadede",
        0x2C: "particle",
        0x30: "mr_x",
        0x32: "shiva",
        0x34: "ninja_katana",
        0x36: "ninja_kunai",
        0x3A: "vehelits",
    }
    def read_1808_pal(addr: int) -> tuple[int, ...]:
        w_cnt = rom[addr + 1] + 1
        words = list(struct.unpack(f">{w_cnt}H", rom[addr + 2 : addr + 2 + w_cnt * 2]))
        while len(words) < 16:
            words.append(0)
        return tuple(words[:16])

    # Verbatim 0x001808 CRAM Line 1 boss palette packets inside each boss's M68000 AI module
    boss_1808_palettes: dict[int, list[tuple[str, tuple[int, ...]]]] = {
        0x0C: [("JACK", read_1808_pal(0x014620)), ("SURGER_J", read_1808_pal(0x014642))],
        0x0E: [("BARBON", read_1808_pal(0x015014)), ("WAYNE", read_1808_pal(0x014FF2)), ("BARBON_3", read_1808_pal(0x015036))],
        0x22: [("ZAMZA", read_1808_pal(0x0177F8)), ("SOUZA", read_1808_pal(0x0177D6)), ("NAIL", read_1808_pal(0x01781A))],
        0x24: [("R.BEAR", read_1808_pal(0x011FF8)), ("T.BEAR", read_1808_pal(0x011FD6))],
        0x26: [("ABADEDE", read_1808_pal(0x012BCA)), ("CRUSHER", read_1808_pal(0x012BA8))],
        0x30: [("MR.X", read_1808_pal(0x01E842))],
    }

    for eid, slug in enemy_slug_map.items():
        ctx = sim["enemy_contexts"].get(eid)
        if ctx is None:
            continue
        tiers = sim["enemy_palettes"].get(eid, [])
        if eid in boss_1808_palettes:
            tiers = boss_1808_palettes[eid]
            ctx["pal_words"] = tiers[0][1]
        elif eid == 0x3A:
            # Vehelits (0x3A) uses Stage 6 Section 5 CRAM Line 3 (@rom 0x00983C)
            fc42_s6 = 5 * 2
            pal_stg = 0x00983C + fc42_s6 + s16(rom, 0x00983C + fc42_s6)
            pal_sec = pal_stg + 5 * 2 + s16(rom, pal_stg + 5 * 2)
            v_pal = struct.unpack(">16H", rom[pal_sec + 32 : pal_sec + 64])
            ctx["pal_words"] = v_pal
            tiers = [("VEHELITS", v_pal)]
        pal_manifest["enemies"][slug] = []
        for t_idx, (t_name, t_words) in enumerate(tiers):
            safe_name = "".join(ch.lower() if ch.isalnum() else "_" for ch in t_name).strip("_") or f"tier{t_idx}"
            lut_path = ASSETS_DIR / "palettes" / "enemies" / f"{slug}_{t_idx:02d}_{safe_name}.png"
            save_palette_lut(t_words, lut_path)
            pal_manifest["enemies"][slug].append(
                {"tier_index": t_idx, "name": t_name, "lut": str(lut_path.relative_to(ROOT)), "cram": [f"0x{w:04X}" for w in t_words]}
            )

        out_dir = ASSETS_DIR / "sprites" / "enemies" / slug
        use_dma = (ctx["dma"] and eid != 0x20) or eid == 0x30  # Jet (0x20) is resident; Mr. X (0x30) is 12-byte DMA!
        m = extract_entity_sprites(
            rom,
            eid,
            slug,
            out_dir,
            ctx["pal_words"],
            is_dma=use_dma,
            vram_snapshot=ctx["vram_snapshot"],
            vram_base=ctx["vram_base"],
            max_anims=36,
        )
        print(f"Enemy     {slug:14s}: {m['animation_count']:2d} anims, {m['unique_frame_pngs']:3d} unique PNGs, {len(tiers)} palette tiers")

    # 4. Extract Weapons, Pickups & FX from Common VRAM + Stage Weapon VRAM & Drop Table 0x1F0CEE
    common_vram = bytearray(sim["common_vram"])
    for w_rom_off, w_vram_dst in [(0x14040E, 0x4400), (0x1402B8, 0x45C0)]:
        w_dec, _ = decompress_sor2(rom, w_rom_off)
        common_vram[w_vram_dst : w_vram_dst + len(w_dec)] = w_dec
    for sub in ["weapons", "items", "fx"]:
        (ASSETS_DIR / "sprites" / sub).mkdir(parents=True, exist_ok=True)

    # Common gameplay sprite tile atlas (weapons, items, hit sparks, shadows, GO arrow)
    common_dec, _ = decompress_sor2(rom, 0x1BBE80)
    render_tile_atlas(common_dec, line0_rgba, cols=16).save(ASSETS_DIR / "sprites" / "fx" / "common_objects_atlas.png")

    # 4a. Extract ALL discrete VDP poses (0x00..0x16, including 8-frame 0x14 spin) + 0x00C718 throw table
    # for each ROM weapon (Knife 0x3C, Pipe 0x3E, Katana 0x42, Kunai 0x44, Shuriken 0x46).
    weapon_specs = [
        ("knife",    0x3C, 0x14040E, 0x4400, 0x220, 0),
        ("pipe",     0x3E, 0x1402B8, 0x45C0, 0x22E, 1),
        ("katana",   0x42, 0x1BBB52, 0x45C0, 0x22E, 3),
        ("kunai",    0x44, 0x1BB8E4, 0x4400, 0x220, 4),
        ("shuriken", 0x46, 0x1BBD68, 0x4940, 0x24A, 5),
    ]
    weapons_manifest: dict[str, Any] = {
        "schema_version": 1,
        "rom_sha1": hashlib.sha1(rom).hexdigest(),
        "provenance": {
            "sprite_banks": "0x020EAC",
            "throw_table": "0x00C718",
            "spawn_offset_routine": "0x00C676..0x00C6F4",
        },
        "weapons": {},
    }
    for w_slug, w_oid, w_tile_src, w_vram_dst, w_tile_base, throw_idx in weapon_specs:
        w_vram = bytearray(65536)
        w_dec, _ = decompress_sor2(rom, w_tile_src)
        w_vram[w_vram_dst : w_vram_dst + len(w_dec)] = w_dec
        w_bank = u32(rom, 0x020EAC + w_oid * 2)
        w_dir = ASSETS_DIR / "sprites" / "weapons" / w_slug
        w_dir.mkdir(parents=True, exist_ok=True)
        w_anims: dict[str, list[dict[str, Any]]] = {}
        for anim_id in range(0, 0x18, 2):
            rel = s16(rom, w_bank + anim_id)
            if rel == 0 or abs(rel) > 0x2000:
                continue
            aptr = w_bank + anim_id + rel
            fcnt = u16(rom, aptr)
            if fcnt == 0 or fcnt > 16:
                continue
            frames_out = []
            for fi in range(fcnt):
                dur = u16(rom, aptr + 2 + fi * 6)
                mptr = u32(rom, aptr + 4 + fi * 6)
                # Canonical facing_right=True matches character/enemy sprite extraction (entity_25d.gd)
                res = render_vdp_sprite_mapping(rom, mptr, w_vram, w_tile_base, line0_rgba, facing_right=True)
                if res is None:
                    continue
                im, px, py = res
                fname = f"anim_{anim_id:02x}_f{fi:02d}.png"
                im.save(w_dir / fname)
                frames_out.append(
                    {
                        "file": f"assets/sprites/weapons/{w_slug}/{fname}",
                        "duration": dur,
                        "width": im.width,
                        "height": im.height,
                        "pivot_x": px,
                        "pivot_y": py,
                        "map_ptr": f"0x{mptr:06X}",
                    }
                )
            if frames_out:
                w_anims[str(anim_id)] = frames_out

        # Exact throw parameters from ROM 0x00C718 + 8 * ((oid - 0x3C) // 2)
        t_off = 0x00C718 + throw_idx * 8
        t_anim, t_vx_left_q16, t_ttl = struct.unpack(">HiH", rom[t_off : t_off + 8])
        weapons_manifest["weapons"][w_slug] = {
            "rom_oid": f"0x{w_oid:02X}",
            "tile_rom_offset": f"0x{w_tile_src:06X}",
            "vram_dst": f"0x{w_vram_dst:04X}",
            "anim_bank": f"0x{w_bank:06X}",
            "throw": {
                "anim_id": t_anim,
                "vx_right_px": -t_vx_left_q16 / 65536.0,
                "ttl_frames": t_ttl,
                "spawn_dx_right_px": 60.0,  # -0xFFC40000 from 0x00C6C6..0x00C6E0
                "spawn_y_px": 52.0,         # -0xFFCC0000 from 0x00C6CC
            },
            "animations": w_anims,
        }

    (ASSETS_DIR / "sprites" / "weapons" / "weapons_manifest.json").write_text(
        json.dumps(weapons_manifest, indent=2) + "\n", encoding="utf-8"
    )

    # 4b. Extract verbatim held-weapon hand-attachment table from ROM 0x011024 (engine at 0x011060..0x011120)
    wielder_specs = [
        (0x00, "characters", "max"),
        (0x02, "characters", "axel"),
        (0x04, "characters", "blaze"),
        (0x06, "characters", "skate"),
        (0x08, "enemies",    "galsia"),
        (0x0A, "enemies",    "donovan"),
        (0x0C, "enemies",    "jack"),
        (0x14, "enemies",    "biker"),
        (0x16, "enemies",    "ninja_unarmed"),
        (0x34, "enemies",    "ninja_katana"),
        (0x36, "enemies",    "ninja_kunai"),
    ]
    weapon_anchors: dict[str, Any] = {
        "schema_version": 1,
        "rom_sha1": hashlib.sha1(rom).hexdigest(),
        "provenance": {
            "routine": "0x011060..0x011120",
            "wielder_table": "0x011024",
            "frame_countdown_note": "ROM $18(a5) counts down from frame_count to 1 (0x020E9E/0x020E3A); entries below are ordered in forward 0..frame_count-1 playback order.",
        },
        "wielders": {},
    }
    for w_eid, w_cat, w_slug in wielder_specs:
        spr_manifest_path = ASSETS_DIR / "sprites" / w_cat / w_slug / "manifest.json"
        if not spr_manifest_path.exists():
            continue
        spr_manifest = json.loads(spr_manifest_path.read_text(encoding="utf-8"))
        t_entry = 0x011024 + w_eid
        a1 = t_entry + s16(rom, t_entry)
        wielder_anims: dict[str, list[dict[str, int]]] = {}
        for anim_entry in spr_manifest.get("animations", []):
            anim_id = int(anim_entry["anim_id"])
            fcnt = len(anim_entry.get("frames", []))
            if fcnt <= 0 or a1 + anim_id + 2 > len(rom):
                continue
            rel = s16(rom, a1 + anim_id)
            if rel == 0 or abs(rel) > 0x1000:
                continue
            rec_base = a1 + anim_id + rel
            fwd_frames = []
            for fidx in range(fcnt):
                rem = fcnt - fidx  # $18(a5) countdown value
                r_addr = rec_base + (rem - 1) * 4
                dx_left, dy, pose_raw, _pad = struct.unpack(">bbbb", rom[r_addr : r_addr + 4])
                fwd_frames.append({"dx_left": dx_left, "dy": dy, "pose_raw": pose_raw})
            wielder_anims[str(anim_id)] = fwd_frames
        weapon_anchors["wielders"][w_slug] = {
            "rom_eid": f"0x{w_eid:02X}",
            "table_addr": f"0x{a1:06X}",
            "animations": wielder_anims,
        }

    (ASSETS_DIR / "sprites" / "weapons" / "weapon_anchors.json").write_text(
        json.dumps(weapon_anchors, indent=2) + "\n", encoding="utf-8"
    )

    # 4c. Extract Contained Ground Item/Weapon Sprites from 0x1F0CEE (using exact per-weapon VRAM blobs!)
    drop_names = {
        0x3C: ("weapons", "knife",    0x14040E, 0x4400),
        0x3E: ("weapons", "pipe",     0x1402B8, 0x45C0),
        0x42: ("weapons", "katana",   0x1BBB52, 0x45C0),
        0x44: ("weapons", "kunai",    0x1BB8E4, 0x4400),
        0x8C: ("items",   "money_bag",      0, 0),
        0x8E: ("items",   "gold_bar",       0, 0),
        0x90: ("items",   "extra_life_1up", 0, 0),
        0x92: ("items",   "apple",          0, 0),
        0x94: ("items",   "chicken",        0, 0),
    }
    extracted_objects = {}
    for idx in range(16):
        addr = 0x1F0CEE + idx * 0x12
        flags, oid, d1, anim, st0, h66, h68, h6a, d0 = struct.unpack(">9H", rom[addr : addr + 18])
        if oid not in drop_names:
            continue
        folder, obj_slug, spec_src, spec_vdst = drop_names[oid]
        if obj_slug in extracted_objects:
            continue
        obj_vram = bytearray(common_vram)
        if spec_src != 0:
            s_dec, _ = decompress_sor2(rom, spec_src)
            obj_vram[spec_vdst : spec_vdst + len(s_dec)] = s_dec
        d1_rot = ((d1 >> 3) | ((d1 & 7) << 13)) & 0xFFFF
        attr = (d0 & 0x9FFF) | d1_rot
        tile_base = attr & 0x07FF
        pal = line0_rgba if ((attr >> 13) & 3) == 0 else line1_rgba
        bank = u32(rom, 0x020EAC + oid * 2)
        rel_off = bank + anim
        if rel_off + 2 < len(rom):
            aptr = rel_off + s16(rom, rel_off)
            if 0x200 <= aptr < len(rom) - 8:
                map_ptr = u32(rom, aptr + 4)
                res = render_vdp_sprite_mapping(rom, map_ptr, obj_vram, tile_base, pal, facing_right=False)
                if res is not None:
                    im, px, py = res
                    dest = ASSETS_DIR / "sprites" / folder / f"{obj_slug}.png"
                    im.save(dest)
                    extracted_objects[obj_slug] = {"file": str(dest.relative_to(ROOT)), "width": im.width, "height": im.height, "pivot_x": px, "pivot_y": py}
                    print(f"Object    {obj_slug:14s}: {im.width}x{im.height} -> {dest.relative_to(ROOT)}")

    # 5. Extract UI, Fonts, HUD, Title & Character Select Atlases
    ui_dirs = ["fonts", "hud", "menus"]
    for d in ui_dirs:
        (ASSETS_DIR / "ui" / d).mkdir(parents=True, exist_ok=True)

    # 8x8 Arcade HUD Font (uncompressed at 0x032000, 0x0BE0 bytes = 95 tiles)
    render_tile_atlas(rom[0x032000 : 0x032000 + 0x0BE0], line0_rgba, cols=16).save(
        ASSETS_DIR / "ui" / "fonts" / "hud_font_8x8.png"
    )
    # HUD Hero Mini-Portraits & Lifebar tiles (0x0360A8..0x0369A8)
    render_tile_atlas(rom[0x0360A8 : 0x0369A8], line0_rgba, cols=16).save(
        ASSETS_DIR / "ui" / "hud" / "hud_portraits_and_bars.png"
    )
    # Character Select Portraits (0x034A98 compressed)
    cs_dec, _ = decompress_sor2(rom, 0x034A98)
    render_tile_atlas(cs_dec, line0_rgba, cols=16).save(
        ASSETS_DIR / "ui" / "menus" / "char_select_portraits_atlas.png"
    )
    # USA Title Screen Logo & Skyscrapers Tiles (0x039018 compressed)
    title_dec, _ = decompress_sor2(rom, 0x039018)
    render_tile_atlas(title_dec, line0_rgba, cols=16).save(
        ASSETS_DIR / "ui" / "menus" / "title_screen_tiles_atlas.png"
    )
    # Stage Clear Banner Letters (0x0341E0 compressed)
    clear_dec, _ = decompress_sor2(rom, 0x0341E0)
    render_tile_atlas(clear_dec, line0_rgba, cols=16).save(
        ASSETS_DIR / "ui" / "menus" / "stage_clear_letters_atlas.png"
    )

    ui_manifest = {
        "schema_version": 1,
        "rom_sha1": hashlib.sha1(rom).hexdigest(),
        "assets": {
            "hud_font_8x8": {"file": "assets/ui/fonts/hud_font_8x8.png", "rom_offset": "0x032000", "tiles": 95},
            "hud_portraits_and_bars": {"file": "assets/ui/hud/hud_portraits_and_bars.png", "rom_offset": "0x0360A8", "tiles": 72},
            "char_select_portraits": {"file": "assets/ui/menus/char_select_portraits_atlas.png", "rom_offset": "0x034A98", "tiles": len(cs_dec) // 32},
            "title_screen_tiles": {"file": "assets/ui/menus/title_screen_tiles_atlas.png", "rom_offset": "0x039018", "tiles": len(title_dec) // 32},
            "stage_clear_letters": {"file": "assets/ui/menus/stage_clear_letters_atlas.png", "rom_offset": "0x0341E0", "tiles": len(clear_dec) // 32},
            "common_objects_atlas": {"file": "assets/sprites/fx/common_objects_atlas.png", "rom_offset": "0x1BBE80", "tiles": len(common_dec) // 32},
        },
        "objects": extracted_objects,
    }
    (ASSETS_DIR / "ui" / "ui_manifest.json").write_text(json.dumps(ui_manifest, indent=2) + "\n", encoding="utf-8")
    (ASSETS_DIR / "palettes" / "palettes.json").write_text(json.dumps(pal_manifest, indent=2) + "\n", encoding="utf-8")
    print("Done! Extracted all characters, enemies, palettes, objects, and UI assets.")


if __name__ == "__main__":
    main()
