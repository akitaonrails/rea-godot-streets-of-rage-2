#!/usr/bin/env python3
"""Unit tests for Streets of Rage 2 ROM identity and RE pipeline invariants."""

import hashlib
import pathlib
import struct
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
ROM_PATH = ROOT / "roms" / "streets_of_rage_2.gen"


class TestRomIntegrity(unittest.TestCase):
    def test_rom_exists_and_size_is_2mb(self) -> None:
        self.assertTrue(ROM_PATH.exists(), f"Missing ROM at {ROM_PATH}")
        self.assertEqual(ROM_PATH.stat().st_size, 2 * 1024 * 1024)

    def test_rom_sha1_is_verified_usa_good_dump(self) -> None:
        digest = hashlib.sha1(ROM_PATH.read_bytes()).hexdigest()
        self.assertEqual(digest, "8b656eec9692d88bbbb84787142aa732b44ce0be")

    def test_megadrive_header_and_vectors(self) -> None:
        data = ROM_PATH.read_bytes()[:0x200]
        self.assertEqual(data[0x100:0x10C], b"SEGA GENESIS")
        self.assertIn(b"BARE KNUCKLE 2", data[0x120:0x150])
        self.assertIn(b"STREETS OF RAGE 2", data[0x150:0x180])
        entry_pc = struct.unpack(">I", data[0x04:0x08])[0]
        hblank_pc = struct.unpack(">I", data[0x70:0x74])[0]
        vblank_pc = struct.unpack(">I", data[0x78:0x7C])[0]
        self.assertEqual(entry_pc, 0x00000208)
        self.assertEqual(hblank_pc, 0x00000498)
        self.assertEqual(vblank_pc, 0x0000049A)


if __name__ == "__main__":
    unittest.main()
