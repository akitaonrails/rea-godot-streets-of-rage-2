#!/usr/bin/env python3
"""Unit tests for extracted ROM audio (BGM .ogg, SFX .wav, PCM voices .wav, VGM & MIDI) (Milestone 4)."""

import json
import math
import pathlib
import struct
import unittest
import wave

ROOT = pathlib.Path(__file__).resolve().parents[2]
AUDIO_DIR = ROOT / "assets" / "audio"


class TestAudioExtraction(unittest.TestCase):
    def test_manifest_and_all_audio_categories_exist(self) -> None:
        manifest = json.loads((AUDIO_DIR / "audio_manifest.json").read_text())
        self.assertIn("Mucom-MD", manifest["driver_signature"])
        self.assertEqual(len(manifest["bgm"]), 27)
        self.assertGreaterEqual(len(manifest["sfx"]), 20)
        self.assertGreaterEqual(len(manifest["voices"]), 30)

        for entry in manifest["bgm"]:
            ogg = ROOT / entry["file"]
            self.assertTrue(ogg.exists(), f"Missing BGM {ogg}")
            self.assertGreater(ogg.stat().st_size, 1000)
            self.assertEqual(ogg.read_bytes()[:4], b"OggS")
            self.assertTrue((ROOT / entry["midi_ref"]).read_bytes()[:4] == b"MThd")
            self.assertTrue((ROOT / entry["vgm_ref"]).read_bytes()[:4] == b"Vgm ")

    def test_voices_and_sfx_wav_are_valid_non_silent(self) -> None:
        manifest = json.loads((AUDIO_DIR / "audio_manifest.json").read_text())
        non_silent_voices = 0
        for v in manifest["voices"][:15]:
            p = ROOT / v["file"]
            with wave.open(str(p), "rb") as wf:
                self.assertEqual(wf.getsampwidth(), 2)
                frames = wf.readframes(wf.getnframes())
                samples = struct.unpack(f"<{len(frames)//2}h", frames)
                rms = math.sqrt(sum(s * s for s in samples) / max(1, len(samples)))
                if rms > 50.0:
                    non_silent_voices += 1
        self.assertGreaterEqual(non_silent_voices, 10)

        for s in manifest["sfx"]:
            p = ROOT / s["file"]
            self.assertTrue(p.exists(), f"Missing SFX {p}")
            with wave.open(str(p), "rb") as wf:
                self.assertEqual(wf.getframerate(), 44100)
                self.assertGreater(wf.getnframes(), 1000)

    def test_exact_rom_special_sfx_and_hero_voice_callouts(self) -> None:
        manifest = json.loads((AUDIO_DIR / "audio_manifest.json").read_text())
        sfx_by_slug = {s["slug"]: s for s in manifest["sfx"]}
        voice_by_id = {v["id"]: v for v in manifest["voices"]}

        expected_sfx_ids = {
            "special_def_axel": 0x0430,
            "special_def_max": 0x0431,
            "special_def_blaze": 0x0432,
            "special_def_skate": 0x0433,
            "weapon_drop": 0x042F,
            "blitz_whoosh": 0x0434,
            "skate_dash": 0x0435,
            "punch_hit": 0x0200,
            "heavy_knockdown": 0x0203,
            "menu_cursor": 0x0437,
            "menu_confirm": 0x0438,
        }
        for slug, sid in expected_sfx_ids.items():
            self.assertIn(slug, sfx_by_slug, f"Missing SFX slug {slug}")
            self.assertEqual(sfx_by_slug[slug]["sound_id"], sid)

        # Ensure defensive specials are distinct hardware recordings (never weapon_drop 0x042F)
        wdrop_bytes = (ROOT / sfx_by_slug["weapon_drop"]["file"]).read_bytes()
        for hero in ("axel", "max", "blaze", "skate"):
            hero_bytes = (ROOT / sfx_by_slug[f"special_def_{hero}"]["file"]).read_bytes()
            self.assertNotEqual(hero_bytes, wdrop_bytes)

        expected_voices = [
            "voice_axel_grand_upper",
            "voice_blaze_kikou_shou",
            "voice_blaze_hishou",
            "voice_max_thunder_tackle",
            "voice_skate_inline_rush",
            "voice_throw_max",
            "voice_throw_axel",
            "voice_throw_blaze",
            "voice_throw_skate",
            "voice_ko_max",
            "voice_ko_axel",
            "voice_ko_blaze",
            "voice_ko_skate",
        ]
        for vid in expected_voices:
            self.assertIn(vid, voice_by_id, f"Missing voice callout {vid}")
            vp = ROOT / voice_by_id[vid]["file"]
            self.assertTrue(vp.exists(), f"Missing voice file {vp}")
            with wave.open(str(vp), "rb") as wf:
                self.assertEqual(wf.getframerate(), 44100)
                self.assertGreater(wf.getnframes(), 8000)


if __name__ == "__main__":
    unittest.main()
