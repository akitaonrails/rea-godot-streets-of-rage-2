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

        for s in manifest["sfx"][:10]:
            p = ROOT / s["file"]
            with wave.open(str(p), "rb") as wf:
                self.assertEqual(wf.getframerate(), 44100)
                self.assertGreater(wf.getnframes(), 1000)


if __name__ == "__main__":
    unittest.main()
