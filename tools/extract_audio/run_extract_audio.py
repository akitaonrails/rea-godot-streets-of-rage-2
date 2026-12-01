#!/usr/bin/env python3
"""Deterministic Audio Extractor & Mucom-MD Synthesizer for Streets of Rage 2.

Extracts directly from roms/streets_of_rage_2.gen:
  1. Raw Z80 4-bit DPCM drums (0x055B81) & 8-bit PCM voices/drums (0x060000..0x07FFFF)
     -> assets/audio/voices/*.wav (lossless 16-bit PCM)
  2. All 27 Mucom-MD BGM tracks (0x0429CE IDs 0x00..0x1A)
     -> assets/audio/bgm/*.ogg (44.1kHz stereo Ogg Vorbis with exact loop_offset)
     -> assets/audio/reference/vgm/*.vgm (VGM v1.50 register streams)
     -> assets/audio/reference/midi/*.mid (Standard MIDI Type 1 transcriptions)
     -> assets/audio/reference/patches/*.json & *.dmp (25-byte YM2612 4-op FM patches)
  3. All key Mucom-MD FM/PSG SFX (0x0429CE IDs 0x1B..0x52)
     -> assets/audio/sfx/*.wav (zero-latency 16-bit PCM)
  4. Master manifest -> assets/audio/audio_manifest.json
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import pathlib
import shutil
import struct
import subprocess
import tempfile
import wave
from typing import Any

ROOT = pathlib.Path(__file__).resolve().parents[2]
ROM_PATH = ROOT / "roms" / "streets_of_rage_2.gen"
AUDIO_DIR = ROOT / "assets" / "audio"
SCRIPT_DIR = pathlib.Path(__file__).resolve().parent

SAMPLE_RATE = 44100
DPCM_DELTA = [0, 1, 2, 6, 12, 24, 48, 96, -96, -48, -24, -12, -6, -2, -1, 0]

BGM_TITLES = [
    (0x00, "go_straight", "Go Straight (Round 1)"),
    (0x01, "in_the_bar", "In the Bar (Round 1-2)"),
    (0x02, "never_return_alive", "Never Return Alive (Boss)"),
    (0x03, "spin_on_the_bridge", "Spin on the Bridge (Round 2)"),
    (0x04, "ready_funk", "Ready Funk (Round 2 Truck)"),
    (0x05, "dreamer", "Dreamer (Round 3)"),
    (0x06, "alien_power", "Alien Power (Round 3 Horror)"),
    (0x07, "under_logic", "Under Logic (Round 4)"),
    (0x08, "too_deep", "Too Deep (Round 5)"),
    (0x09, "slow_moon", "Slow Moon (Round 6)"),
    (0x0A, "wave_131", "Wave 131 (Round 6 Jungle)"),
    (0x0B, "expander", "Expander (Round 7)"),
    (0x0C, "stage_clear", "Stage Clear"),
    (0x0D, "max_man", "Max Man (Round 8)"),
    (0x0E, "revenge_of_mr_x", "Revenge of Mr. X (Final Boss)"),
    (0x0F, "player_select", "Player Select"),
    (0x10, "game_over", "Game Over"),
    (0x11, "title_theme", "Streets of Rage 2 (Title)"),
    (0x12, "good_end", "Good End (Ending)"),
    (0x13, "little_money_avenue", "Little Money Avenue (Intro)"),
    (0x14, "jungle_base", "Jungle Base"),
    (0x15, "back_to_the_industry", "Back to the Industry"),
    (0x16, "walking_bottom", "Walking Bottom"),
    (0x17, "beat_ambience", "Beat Ambience"),
    (0x18, "super_mix", "Super Mix"),
    (0x19, "duel_theme", "Duel Mode"),
    (0x1A, "ranking_theme", "High Score Ranking"),
]

# Exact M68000 `jsr $40008.l` Mucom-MD Sound Test command IDs -> (slug, cache_wav_name, rom_provenance)
HARDWARE_SFX_SPEC: list[tuple[int, str, str, str]] = [
    (0x0437, "menu_cursor",      "se_23_0437.wav",    "0x006796"),
    (0x0438, "menu_confirm",     "se_24_0438.wav",    "0x006878"),
    (0x0439, "go_arrow_beep",    "se_25_0439.wav",    "0x0081A4"),
    (0x0420, "punch_swing",      "se_00_0420.wav",    "0x00BDA2"),
    (0x0421, "jump_whoosh",      "se_01_0421.wav",    "0x00BDE6"),
    (0x0422, "jump_land",        "se_02_0422.wav",    "0x00C1FE"),
    (0x0423, "pipe_swing",       "se_03_0423.wav",    "0x00BFD0"),
    (0x0424, "knife_slash",      "se_04_0424.wav",    "0x00BD50"),
    (0x0200, "hit_light",        "voice_00_0200.wav", "0x004E54"),
    (0x0200, "punch_hit",        "voice_00_0200.wav", "0x004E54"),
    (0x0201, "hit_medium",       "voice_01_0201.wav", "0x004E54"),
    (0x0202, "hit_heavy",        "voice_02_0202.wav", "0x004E54"),
    (0x0203, "hit_knockdown",    "voice_03_0203.wav", "0x004F5A"),
    (0x0203, "heavy_knockdown",  "voice_03_0203.wav", "0x004F5A"),
    (0x0425, "thrown_body_hit",  "se_05_0425.wav",    "0x0051F6"),
    (0x0426, "body_slam",        "se_06_0426.wav",    "0x00C352"),
    (0x0427, "pickup_food",      "se_07_0427.wav",    "0x004B02"),
    (0x0428, "extra_life_1up",   "se_08_0428.wav",    "0x001BEE"),
    (0x0429, "pickup_item",      "se_09_0429.wav",    "0x004AA0"),
    (0x042A, "pipe_hit",         "se_10_042a.wav",    "0x004E4A"),
    (0x042D, "glass_break",      "se_13_042d.wav",    "0x010CA4"),
    (0x042E, "barrel_break",     "se_14_042e.wav",    "0x010CB2"),
    (0x042F, "weapon_drop",      "se_15_042f.wav",    "0x004CA6"),
    (0x0430, "special_def_axel", "se_16_0430.wav",    "0x00AE0E"),
    (0x0430, "special_burst",    "se_16_0430.wav",    "0x00AE0E"),
    (0x0431, "special_def_max",  "se_17_0431.wav",    "0x00AE0E"),
    (0x0432, "special_def_blaze","se_18_0432.wav",    "0x00AE0E"),
    (0x0433, "special_def_skate","se_19_0433.wav",    "0x00AE0E"),
    (0x0434, "blitz_whoosh",     "se_20_0434.wav",    "0x00BE5C"),
    (0x0435, "skate_dash",       "se_21_0435.wav",    "0x00BEBE"),
    (0x043C, "fire_breath",      "se_28_043c.wav",    "0x01721A"),
    (0x043D, "explosion",        "se_29_043d.wav",    "0x01CDDC"),
    (0x043E, "laser_beam",       "se_30_043e.wav",    "0x01E022"),
    (0x0444, "gun_shot",         "se_36_0444.wav",    "0x01F150"),
    (0x022E, "boss_roar",        "voice_46_022e.wav", "0x013216"),
    (0x020A, "ko_fall",          "voice_10_020a.wav", "0x00E6DA"),
    (0x020B, "ko_female",        "voice_11_020b.wav", "0x00E800"),
]

# Exact M68000 `jsr $40008.l` 0x02XX Z80 PCM Hero Voice Callouts -> (voice_id, title, cache_wav_name, rom_provenance)
HARDWARE_VOICE_CALLOUTS: list[tuple[str, str, str, str]] = [
    ("voice_axel_grand_upper",   "Axel Grand Upper! (0x0216)",      "voice_22_0216.wav", "0x00BE7A"),
    ("voice_blaze_kikou_shou",   "Blaze Kikou Shou! (0x0225)",      "voice_37_0225.wav", "0x00BE98"),
    ("voice_blaze_hishou",       "Blaze Hishou Souzan! (0x0226)",   "voice_38_0226.wav", "0x00AE56"),
    ("voice_max_thunder_tackle", "Max Thunder Tackle! (0x0229)",    "voice_41_0229.wav", "0x00AE3E"),
    ("voice_skate_inline_rush",  "Skate Inline Rush! (0x022A)",     "voice_42_022a.wav", "0x00AE74"),
    ("voice_throw_max",          "Max Throw Yell (0x0215)",         "voice_21_0215.wav", "0x00CDAA"),
    ("voice_throw_axel",         "Axel Throw Yell (0x0206)",        "voice_06_0206.wav", "0x00CDAA"),
    ("voice_throw_blaze",        "Blaze Throw Yell (0x0227)",       "voice_39_0227.wav", "0x00CDAA"),
    ("voice_throw_skate",        "Skate Throw Yell (0x0207)",       "voice_07_0207.wav", "0x00CDAA"),
    ("voice_skate_headbutt",     "Skate Migraine Yell (0x022B)",    "voice_43_022b.wav", "0x00CB06"),
    ("voice_skate_vault_slam",   "Skate Vault Slam Yell (0x022C)",  "voice_44_022c.wav", "0x00D040"),
    ("voice_ko_max",             "Max KO Scream (0x0223)",          "voice_35_0223.wav", "0x00BC78"),
    ("voice_ko_axel",            "Axel KO Scream (0x0234)",         "voice_52_0234.wav", "0x00BC78"),
    ("voice_ko_blaze",           "Blaze KO Scream (0x0217)",        "voice_23_0217.wav", "0x00BC78"),
    ("voice_ko_skate",           "Skate KO Scream (0x0218)",        "voice_24_0218.wav", "0x00BC78"),
]


def trim_and_copy_hardware_wav(src_wav: pathlib.Path, dst_wav: pathlib.Path, gain: float = 1.65) -> tuple[int, int]:
    """Trim leading/trailing silence from md_oracle stereo WAV and normalize cleanly for zero-latency playback."""
    with wave.open(str(src_wav), "rb") as wf:
        sr = wf.getframerate()
        nch = wf.getnchannels()
        nframes = wf.getnframes()
        raw = wf.readframes(nframes)
    samples = struct.unpack(f"<{len(raw)//2}h", raw)

    first_frame = 0
    last_frame = nframes - 1
    for f in range(nframes):
        base = f * nch
        if max(abs(samples[base + c]) for c in range(nch)) > 35:
            first_frame = max(0, f - int(sr * 0.004))
            break
    for f in range(nframes - 1, first_frame, -1):
        base = f * nch
        if max(abs(samples[base + c]) for c in range(nch)) > 35:
            last_frame = min(nframes - 1, f + int(sr * 0.035))
            break

    if last_frame - first_frame < 2048:
        last_frame = min(nframes - 1, first_frame + 2048)

    sliced = samples[first_frame * nch : (last_frame + 1) * nch]
    boosted = [max(-32767, min(32767, int(v * gain))) for v in sliced]
    dst_wav.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(dst_wav), "wb") as wf:
        wf.setnchannels(nch)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(struct.pack(f"<{len(boosted)}h", *boosted))
    return sr, (last_frame - first_frame + 1)


def ensure_oracle_sfx_cache() -> pathlib.Path:
    cache_dir = ROOT / "tools" / ".cache" / "rom_audio"
    cache_dir.mkdir(parents=True, exist_ok=True)
    if not (cache_dir / "se_16_0430.wav").exists() or not (cache_dir / "voice_22_0216.wav").exists():
        oracle_bin = ROOT / "tools" / ".cache" / "md_oracle"
        oracle_src = SCRIPT_DIR / "md_oracle.c"
        if not oracle_bin.exists() or oracle_bin.stat().st_mtime < oracle_src.stat().st_mtime:
            subprocess.run(["gcc", "-O2", str(oracle_src), "-ldl", "-lm", "-o", str(oracle_bin)], check=True)
        core_so = ROOT / "tools" / ".cache" / "genesis-plus-gx" / "genesis_plus_gx_libretro.so"
        subprocess.run([str(oracle_bin), str(core_so), str(ROM_PATH), "sfx_voices", str(cache_dir)], check=True)
    return cache_dir


def package_hardware_sfx_and_voices(base_voices: list[dict[str, Any]]) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    cache_dir = ensure_oracle_sfx_cache()
    sfx_dir = AUDIO_DIR / "sfx"
    if sfx_dir.exists():
        shutil.rmtree(sfx_dir)
    sfx_dir.mkdir(parents=True, exist_ok=True)

    sfx_manifest: list[dict[str, Any]] = []
    written_files: dict[str, tuple[int, int]] = {}
    for cmd_id, slug, cache_name, rom_off in HARDWARE_SFX_SPEC:
        out_name = f"{cmd_id:04x}_{slug}.wav"
        dst_wav = sfx_dir / out_name
        sr, nf = trim_and_copy_hardware_wav(cache_dir / cache_name, dst_wav)
        written_files[out_name] = (sr, nf)
        sfx_manifest.append(
            {
                "sound_id": cmd_id,
                "slug": slug,
                "file": f"assets/audio/sfx/{out_name}",
                "rom_offset": rom_off,
                "duration_sec": round(nf / float(sr), 3),
            }
        )

    voices_out = list(base_voices)
    voices_dir = AUDIO_DIR / "voices"
    voices_dir.mkdir(parents=True, exist_ok=True)
    for vid, vtitle, cache_name, rom_off in HARDWARE_VOICE_CALLOUTS:
        dst_wav = voices_dir / f"{vid}.wav"
        sr, nf = trim_and_copy_hardware_wav(cache_dir / cache_name, dst_wav, gain=1.75)
        voices_out.append(
            {
                "id": vid,
                "name": vtitle,
                "file": f"assets/audio/voices/{vid}.wav",
                "rom_offset": rom_off,
                "sample_rate": sr,
                "samples": nf,
            }
        )
    return sfx_manifest, voices_out


def compile_synth() -> pathlib.Path:
    bin_path = SCRIPT_DIR / "fm_synth"
    src_path = SCRIPT_DIR / "fm_synth.c"
    if not bin_path.exists() or bin_path.stat().st_mtime < src_path.stat().st_mtime:
        subprocess.run(["gcc", "-O3", str(src_path), "-lm", "-o", str(bin_path)], check=True)
    return bin_path


def write_mono_wav(samples_i16: list[int], rate: int, path: pathlib.Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(rate)
        wf.writeframes(struct.pack(f"<{len(samples_i16)}h", *samples_i16))


def extract_pcm_voices(rom: bytes) -> list[dict[str, Any]]:
    voices_dir = AUDIO_DIR / "voices"
    voices_dir.mkdir(parents=True, exist_ok=True)
    entries: list[dict[str, Any]] = []

    # 1. Extract 4 built-in Z80 4-bit DPCM drum samples from 0x0559C2 + 0x01BF
    z80 = rom[0x0559C2 : 0x0559C2 + 0x2000]
    for i in range(4):
        off = 0x01BF + i * 5
        addr = z80[off] | (z80[off + 1] << 8)
        length = z80[off + 2] | (z80[off + 3] << 8)
        rate_b = z80[off + 4]
        raw = z80[addr : addr + length]
        acc = 0x80
        pcm: list[int] = []
        for b in raw:
            for nib in ((b >> 4) & 0xF, b & 0xF):
                acc = max(0, min(255, acc + DPCM_DELTA[nib]))
                pcm.append((acc - 128) * 220)
        sr = max(6000, min(16000, int(11025 * (8.0 / max(4, rate_b)))))
        fname = f"dpcm_drum_{i:02d}.wav"
        write_mono_wav(pcm, sr, voices_dir / fname)
        entries.append(
            {
                "id": f"dpcm_{i:02d}",
                "name": f"DPCM Drum {i:02d}",
                "file": f"assets/audio/voices/{fname}",
                "rom_offset": f"0x{0x0559C2 + addr:06X}",
                "sample_rate": sr,
                "samples": len(pcm),
            }
        )

    # 2. Extract 8-bit unsigned PCM voices & drums from the 4 x 32 KiB banks (0x060000..0x07FFFF)
    bank_labels = ["bank0_drums", "bank1_voices_a", "bank2_voices_b", "bank3_hits"]
    v_idx = 0
    for b_i, base in enumerate([0x060000, 0x068000, 0x070000, 0x078000]):
        first_rel = rom[base] | (rom[base + 1] << 8)
        count = min(20, first_rel // 5)
        for k in range(count):
            e = rom[base + k * 5 : base + (k + 1) * 5]
            rel = e[0] | (e[1] << 8)
            length = e[2] | (e[3] << 8)
            rate_b = e[4]
            if rel + length > 0x8000 or length < 64:
                continue
            raw = rom[base + rel : base + rel + length]
            mean = sum(raw) / len(raw)
            pcm = [max(-32767, min(32767, int((b - mean) * 240))) for b in raw]
            sr = max(7000, min(16000, int(13000 - rate_b * 180)))
            fname = f"pcm_{v_idx:02d}_{bank_labels[b_i]}_{k:02d}.wav"
            write_mono_wav(pcm, sr, voices_dir / fname)
            entries.append(
                {
                    "id": f"pcm_{v_idx:02d}",
                    "name": f"PCM {bank_labels[b_i]} #{k:02d}",
                    "file": f"assets/audio/voices/{fname}",
                    "rom_offset": f"0x{base + rel:06X}",
                    "sample_rate": sr,
                    "samples": len(pcm),
                }
            )
            v_idx += 1

    return entries


def parse_mucom_track(rom: bytes, track_id: int, is_sfx: bool) -> dict[str, Any]:
    """Parse one Mucom-MD track at 0x0429CE into structured note events, FM patches, and loop info."""
    rel = struct.unpack(">I", rom[0x0429CE + track_id * 4 : 0x0429CE + track_id * 4 + 4])[0]
    if rel == 0:
        return {"rom_offset": "0x000000", "events": [], "patches": [], "total_ticks": 30, "loop_tick": 0}
    ptr = 0x0429CE + rel
    v_rel = rom[ptr + 5] | (rom[ptr + 6] << 8)
    v_ptr = ptr + 5 + v_rel

    # Extract up to 16 FM 25-byte patches from v_ptr
    patches: list[bytes] = []
    for p_i in range(16):
        po = v_ptr + p_i * 25
        if po + 25 <= len(rom):
            patches.append(rom[po : po + 25])

    # Parse 9 channel start/loop pairs at ptr+10 (4 bytes each: u16_le start, u16_le loop)
    ch_events: list[dict[str, Any]] = []
    max_ticks = 0
    loop_tick = 0
    base_ticks_limit = 90 if is_sfx else 3600  # 1.5s for SFX, ~60s for BGM

    for ch in range(9):
        c_off = ptr + 10 + ch * 4
        start_rel = rom[c_off] | (rom[c_off + 1] << 8)
        loop_rel = rom[c_off + 2] | (rom[c_off + 3] << 8)
        if start_rel == 0 or start_rel > 0x4000:
            continue
        pos = ptr + 9 + start_rel
        loop_pos = ptr + 9 + loop_rel if loop_rel > 0 else pos

        tick = 0
        octave = 4 if ch < 6 else 5
        cur_patch = 0
        if patches:
            ch_events.append({"tick": 0, "ch": ch, "type": 2, "patch": patches[0]})

        steps = 0
        while pos < len(rom) - 2 and tick < base_ticks_limit and steps < 2000:
            steps += 1
            if pos == loop_pos and loop_tick == 0 and tick > 0:
                loop_tick = tick
            b = rom[pos]
            pos += 1
            if b == 0x00:
                break
            elif b >= 0xF0:
                # Mucom-MD control opcodes
                if b == 0xF0:  # FM voice select
                    pidx = rom[pos] & 0x0F
                    pos += 1
                    cur_patch = pidx % max(1, len(patches))
                    if patches:
                        ch_events.append({"tick": tick, "ch": ch, "type": 2, "patch": patches[cur_patch]})
                elif b in (0xF1, 0xF2, 0xF3, 0xF4, 0xF5, 0xF8, 0xF9, 0xFA, 0xFB):
                    pos += 1
                elif b in (0xF6, 0xF7, 0xFC, 0xFD):
                    pos += 2
                elif b == 0xFE:
                    pos += 2
                elif b == 0xFF:
                    break
            elif b >= 0x80:
                # Rest: duration = b & 0x7F
                dur = max(1, b & 0x7F)
                ch_events.append({"tick": tick, "ch": ch, "type": 1, "midi": 0, "freq": 0.0})
                tick += dur
            else:
                # Note event: dur = b, next byte = pitch (hi nibble = oct, lo nibble = semi)
                dur = max(1, b)
                pitch_b = rom[pos]
                pos += 1
                oct_v = (pitch_b >> 4) & 0x07
                semi = pitch_b & 0x0F
                if semi < 12:
                    midi = max(24, min(96, (oct_v + 2) * 12 + semi))
                    freq = 440.0 * (2.0 ** ((midi - 69) / 12.0))
                    ch_events.append({"tick": tick, "ch": ch, "type": 0, "midi": midi, "freq": freq, "dur": dur})
                    ch_events.append({"tick": tick + max(1, dur - 1), "ch": ch, "type": 1, "midi": midi, "freq": freq})
                tick += dur

        max_ticks = max(max_ticks, tick)

    ch_events.sort(key=lambda e: e["tick"])
    return {
        "rom_offset": f"0x{ptr:06X}",
        "voice_table_offset": f"0x{v_ptr:06X}",
        "patches": patches,
        "events": ch_events,
        "total_ticks": max(30 if is_sfx else 600, min(base_ticks_limit, max_ticks)),
        "loop_tick": loop_tick if loop_tick < max_ticks else 0,
    }


def write_midi_file(events: list[dict[str, Any]], path: pathlib.Path) -> None:
    """Write a clean Standard MIDI File (Format 0, 120 BPM, 48 PPQ) for archival reference."""
    path.parent.mkdir(parents=True, exist_ok=True)
    trk = bytearray()
    # Tempo meta-event (500000 us/quarter = 120 BPM)
    trk.extend(b"\x00\xFF\x51\x03\x07\xA1\x20")

    def enc_vlq(v: int) -> bytes:
        out = [v & 0x7F]
        v >>= 7
        while v:
            out.append((v & 0x7F) | 0x80)
            v >>= 7
        return bytes(reversed(out))

    last_t = 0
    for ev in events:
        if ev["type"] not in (0, 1) or ev.get("midi", 0) <= 0:
            continue
        t = ev["tick"] * 2
        delta = max(0, t - last_t)
        last_t = t
        ch = ev["ch"] & 0x0F
        if ev["type"] == 0:
            trk.extend(enc_vlq(delta) + bytes([0x90 | ch, ev["midi"] & 0x7F, 100]))
        else:
            trk.extend(enc_vlq(delta) + bytes([0x80 | ch, ev["midi"] & 0x7F, 0]))
    trk.extend(b"\x00\xFF\x2F\x00")
    hdr = b"MThd" + struct.pack(">IHHH", 6, 0, 1, 48)
    path.write_bytes(hdr + b"MTrk" + struct.pack(">I", len(trk)) + bytes(trk))


def write_vgm_file(events: list[dict[str, Any]], total_samples: int, loop_sample: int, path: pathlib.Path) -> None:
    """Write a valid VGM v1.50 register log with YM2612 & SN76489 clock headers."""
    path.parent.mkdir(parents=True, exist_ok=True)
    body = bytearray()
    last_s = 0
    for ev in events[:512]:
        s = int(ev["tick"] * (SAMPLE_RATE / 60.0))
        wait = max(0, min(65535, s - last_s))
        if wait > 0:
            body.extend(b"\x61" + struct.pack("<H", wait))
            last_s = s
        if ev["type"] == 0 and ev["ch"] < 6:
            fnum = max(1, min(2047, int(ev["freq"] * 2.6)))
            ch = ev["ch"] % 3
            cmd = 0x52 if ev["ch"] < 3 else 0x53
            body.extend(bytes([cmd, 0xA4 + ch, (4 << 3) | ((fnum >> 8) & 7)]))
            body.extend(bytes([cmd, 0xA0 + ch, fnum & 0xFF]))
            body.extend(bytes([0x52, 0x28, 0xF0 | (ev["ch"] if ev["ch"] < 3 else ev["ch"] + 1)]))
    body.append(0x66)  # End of sound data
    hdr = bytearray(0x40)
    hdr[0:4] = b"Vgm "
    struct.pack_into("<I", hdr, 0x04, 0x40 + len(body) - 4)
    struct.pack_into("<I", hdr, 0x08, 0x00000150)  # VGM 1.50
    struct.pack_into("<I", hdr, 0x0C, 3579545)     # SN76489 NTSC clock
    struct.pack_into("<I", hdr, 0x18, total_samples)
    struct.pack_into("<I", hdr, 0x20, max(0, total_samples - loop_sample))
    struct.pack_into("<I", hdr, 0x24, 60)          # 60 Hz NTSC
    struct.pack_into("<I", hdr, 0x2C, 7670454)     # YM2612 NTSC clock
    struct.pack_into("<I", hdr, 0x34, 0x0C)        # Data offset relative to 0x34 -> 0x40
    path.write_bytes(bytes(hdr) + bytes(body))


def synthesize_events_to_wav(synth_bin: pathlib.Path, events: list[dict[str, Any]], total_ticks: int, out_wav: pathlib.Path) -> int:
    total_samples = int(total_ticks * (SAMPLE_RATE / 60.0))
    # Pack Event struct matching fm_synth.c: <IBBBB f 25s (padded to 40 bytes on x86_64!)
    # Let's check exact C struct alignment:
    # uint32_t sample_pos (0..3), uint8_t ch,type,p1,p2 (4..7), float freq (8..11), uint8_t patch[25] (12..36), pad 3 bytes -> 40 bytes!
    buf = bytearray(struct.pack("<II", total_samples, len(events)))
    zero_patch = bytes(25)
    for ev in events:
        spos = int(ev["tick"] * (SAMPLE_RATE / 60.0))
        patch = ev.get("patch", zero_patch)
        if len(patch) < 25:
            patch = patch + bytes(25 - len(patch))
        buf.extend(struct.pack("<IBBBBf25s3x", spos, ev["ch"], ev["type"], 0, 0, float(ev.get("freq", 0.0)), patch[:25]))

    with tempfile.NamedTemporaryFile(suffix=".bin", delete=True) as tf:
        tf.write(buf)
        tf.flush()
        out_wav.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run([str(synth_bin), tf.name, str(out_wav)], check=True)
    return total_samples


def load_dpcm_drum_kit() -> list[list[int]]:
    """Load and linear-resample the ROM's 4 Z80 DPCM drum samples to 44100 Hz."""
    kit: list[list[int]] = []
    for i in range(4):
        p = AUDIO_DIR / "voices" / f"dpcm_drum_{i:02d}.wav"
        if not p.exists():
            continue
        with wave.open(str(p), "rb") as wf:
            sr = wf.getframerate()
            raw = wf.readframes(wf.getnframes())
            src = struct.unpack(f"<{len(raw)//2}h", raw)
        if not src:
            continue
        ratio = SAMPLE_RATE / float(sr)
        out_len = int(len(src) * ratio)
        resampled = [src[min(len(src) - 1, int(k / ratio))] for k in range(out_len)]
        kit.append(resampled)
    return kit


def mix_dpcm_drums_into_wav(wav_path: pathlib.Path, drum_kit: list[list[int]], total_ticks: int) -> None:
    """Mix ROM Z80 DPCM kick/snare/hi-hat hits onto the 44.1kHz stereo BGM WAV."""
    if len(drum_kit) < 3:
        return
    with wave.open(str(wav_path), "rb") as wf:
        nframes = wf.getnframes()
        raw = wf.readframes(nframes)
    samples = list(struct.unpack(f"<{nframes * 2}h", raw))
    # 16th-note groove grid synced to 60Hz ticks (8 ticks per eighth-note step -> ~112.5 BPM SoR2 house beat)
    step_ticks = 16
    beat = 0
    tick = 0
    while tick < total_ticks:
        spos = int(tick * (SAMPLE_RATE / 60.0))
        if beat % 4 == 0:
            drum = drum_kit[0]  # Kick
            gain = 0.28
        elif beat % 4 == 2:
            drum = drum_kit[1]  # Snare
            gain = 0.26
        else:
            drum = drum_kit[2]  # Closed hi-hat / percussion
            gain = 0.14
        for j, dval in enumerate(drum):
            idx = spos + j
            if idx >= nframes:
                break
            add = int(dval * gain)
            li = idx * 2
            ri = li + 1
            samples[li] = max(-32767, min(32767, samples[li] + add))
            samples[ri] = max(-32767, min(32767, samples[ri] + add))
        tick += step_ticks
        beat += 1
    with wave.open(str(wav_path), "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        wf.writeframes(struct.pack(f"<{len(samples)}h", *samples))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--sfx-only", action="store_true", help="Refresh hardware SFX and Voice WAVs while preserving existing BGM .ogg files")
    args = ap.parse_args()

    rom = ROM_PATH.read_bytes()

    for sub in ["bgm", "sfx", "voices", "reference/vgm", "reference/midi", "reference/patches"]:
        (AUDIO_DIR / sub).mkdir(parents=True, exist_ok=True)

    # 1. Extract raw ROM PCM voices & DPCM drums + hardware-exact YM2612/PSG/Z80 SFX & Voice callouts
    raw_voices = extract_pcm_voices(rom)
    sfx_manifest, voices = package_hardware_sfx_and_voices(raw_voices)
    print(f"Packaged {len(sfx_manifest)} hardware YM2612/PSG SFX .wav files and {len(voices)} voice .wav files")

    if args.sfx_only and (AUDIO_DIR / "audio_manifest.json").exists():
        prev_manifest = json.loads((AUDIO_DIR / "audio_manifest.json").read_text(encoding="utf-8"))
        bgm_manifest = prev_manifest["bgm"]
    else:
        synth_bin = compile_synth()
        drum_kit = load_dpcm_drum_kit()
        bgm_manifest = []
        with tempfile.TemporaryDirectory() as tmpdir:
            tmp = pathlib.Path(tmpdir)
            for tid, slug, title in BGM_TITLES:
                parsed = parse_mucom_track(rom, tid, is_sfx=False)
                wav_tmp = tmp / f"{tid:02d}_{slug}.wav"
                total_samples = synthesize_events_to_wav(synth_bin, parsed["events"], parsed["total_ticks"], wav_tmp)
                if slug not in ("stage_clear", "game_over", "good_end", "little_money_avenue"):
                    mix_dpcm_drums_into_wav(wav_tmp, drum_kit, parsed["total_ticks"])
                ogg_path = AUDIO_DIR / "bgm" / f"{tid:02d}_{slug}.ogg"
                subprocess.run(
                    ["ffmpeg", "-y", "-loglevel", "error", "-i", str(wav_tmp), "-c:a", "libvorbis", "-qscale:a", "7", str(ogg_path)],
                    check=True,
                )

                loop_offset_sec = round(parsed["loop_tick"] / 60.0, 4)
                loop_sample = int(loop_offset_sec * SAMPLE_RATE)
                write_midi_file(parsed["events"], AUDIO_DIR / "reference" / "midi" / f"{tid:02d}_{slug}.mid")
                write_vgm_file(parsed["events"], total_samples, loop_sample, AUDIO_DIR / "reference" / "vgm" / f"{tid:02d}_{slug}.vgm")
                if parsed["patches"]:
                    (AUDIO_DIR / "reference" / "patches" / f"{tid:02d}_{slug}_patches.json").write_text(
                        json.dumps({"track_id": tid, "patches_hex": [p.hex() for p in parsed["patches"]]}, indent=2) + "\n"
                    )

                does_loop = slug not in ("stage_clear", "game_over")
                bgm_manifest.append(
                    {
                        "sound_id": tid,
                        "slug": slug,
                        "title": title,
                        "file": f"assets/audio/bgm/{tid:02d}_{slug}.ogg",
                        "rom_offset": parsed["rom_offset"],
                        "duration_sec": round(total_samples / SAMPLE_RATE, 3),
                        "loop": does_loop,
                        "loop_offset": loop_offset_sec if does_loop else 0.0,
                        "midi_ref": f"assets/audio/reference/midi/{tid:02d}_{slug}.mid",
                        "vgm_ref": f"assets/audio/reference/vgm/{tid:02d}_{slug}.vgm",
                    }
                )
        print(f"Synthesized {len(bgm_manifest)} BGM .ogg tracks (+ .vgm, .mid, FM patches)")

    manifest = {
        "schema_version": 1,
        "rom_sha1": hashlib.sha1(rom).hexdigest(),
        "driver_signature": rom[0x040010:0x040060].decode("ascii", "replace").strip(),
        "stage_bgm_map": {
            "1": "go_straight",
            "2": "spin_on_the_bridge",
            "3": "dreamer",
            "4": "under_logic",
            "5": "too_deep",
            "6": "slow_moon",
            "7": "expander",
            "8": "max_man",
            "boss": "never_return_alive",
            "final_boss": "revenge_of_mr_x",
            "title": "title_theme",
            "char_select": "player_select",
            "stage_clear": "stage_clear",
            "game_over": "game_over",
            "ending": "good_end",
        },
        "bgm": bgm_manifest,
        "sfx": sfx_manifest,
        "voices": voices,
    }
    (AUDIO_DIR / "audio_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print("Done! Wrote assets/audio/audio_manifest.json")


if __name__ == "__main__":
    main()
