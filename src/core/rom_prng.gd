class_name RomPrng
extends RefCounted
## Hardware-exact Streets of Rage 2 (Mega Drive) 16-bit LFSR PRNG ($FFFCDA).
##
## @rom 0x00DD6E..0x00DD74 (Initial seed $7F28 on stage/section reset)
## @rom 0x00F686..0x00F6CE (next_u16 LFSR step and mulu/swap range helpers)

const INITIAL_SEED_FCDA: int = 0x7F28

var seed_u16: int = INITIAL_SEED_FCDA


func _init(initial_seed: int = INITIAL_SEED_FCDA) -> void:
	seed_u16 = initial_seed & 0xFFFF


func reset(initial_seed: int = INITIAL_SEED_FCDA) -> void:
	seed_u16 = initial_seed & 0xFFFF


## @rom 0x00F6B8..0x00F6CE:
##   move.w $fcda.w, d0
##   move.w d0, d1
##   rol.w  #2, d1
##   eor.w  d0, d1
##   lsr.w  #1, d1       ; X = d1 & 1
##   addx.w d0, d0
##   move.w d0, $fcda.w
func next_u16() -> int:
	var d0: int = seed_u16 & 0xFFFF
	var rol2: int = ((d0 << 2) | (d0 >> 14)) & 0xFFFF
	var d1: int = rol2 ^ d0
	var x_bit: int = d1 & 1
	seed_u16 = ((d0 << 1) | x_bit) & 0xFFFF
	return seed_u16


## @rom 0x00F6A0..0x00F6B6: (next_u16() * n) >> 16 for 16-bit unsigned n.
func rand_range(n: int) -> int:
	if n <= 0:
		return 0
	var r: int = next_u16()
	return ((r * (n & 0xFFFF)) >> 16) & 0xFFFF


## @rom 0x00F686..0x00F69E: (next_u16() * (n & 0xFF)) >> 16.
func rand_u8(n_u8: int) -> int:
	var b: int = n_u8 & 0xFF
	if b == 0:
		return 0
	var r: int = next_u16()
	return ((r * b) >> 16) & 0xFFFF
