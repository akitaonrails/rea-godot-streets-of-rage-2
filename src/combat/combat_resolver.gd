class_name CombatResolver
extends RefCounted
## Exact 1:1 Streets of Rage 2 2.5D combat collision, hitstop, knockdown,
## friendly-fire, and difficulty HP scaling engine (ROM 0x004DCE..0x0054C8).

const Z_TOL_PVE: float = 10.0
const Z_TOL_PVP: float = 8.0


## Exact ROM 0x004DE8 hitstop formula: min(8, (damage // 4) + 4) frames.
static func compute_hitstop_frames(damage: int) -> int:
	return mini(8, int(damage / 4) + 4)


## Exact ROM 0x004DCE friendly-fire scaling: 25% (damage >> 2) in 2P Co-op.
static func apply_friendly_fire_scaling(damage: int, is_pvp_coop: bool) -> int:
	if is_pvp_coop:
		return maxi(1, damage >> 2)
	return damage


## Exact ROM 0x00E0B6 multi-bar enemy HP formula across Very Easy..Mania.
static func compute_scaled_enemy_hp(base_segments: int, hp_multiplier: float) -> Dictionary:
	var scaled_segs := maxi(1, int(round(float(base_segments) * hp_multiplier)))
	var bars := int(scaled_segs / 12)
	var rem := scaled_segs % 12
	if bars > 0 and rem == 0:
		rem = 12
		bars -= 1
	bars = mini(4, bars)
	var total_hp := (rem + 1) * 8 + bars * 104
	return {"extra_bars": bars, "top_bar_segments": rem, "total_hp": total_hp}


## Checks whether an attacker's active hitbox overlaps a defender's hurtbox in 2.5D (X, Y, Z).
## reach_x > 0 extends forward in facing_dir (+1 right, -1 left); reach_x < 0 extends behind (Back Attack).
static func check_hit_overlap(
	att_x: float,
	att_y: float,
	att_z: float,
	att_facing: int,
	reach_x: float,
	offset_y: float,
	def_x: float,
	def_y: float,
	def_z: float,
	def_half_w: float,
	def_height_y: float,
	is_pvp: bool = false
) -> bool:
	var z_tol := Z_TOL_PVP if is_pvp else Z_TOL_PVE
	if absf(att_z - def_z) > z_tol:
		return false

	# Horizontal interval of attack box
	var x1 := att_x
	var x2 := att_x + reach_x * float(att_facing)
	var att_min_x := minf(x1, x2)
	var att_max_x := maxf(x1, x2)
	if att_max_x < def_x - def_half_w or att_min_x > def_x + def_half_w:
		return false

	# Vertical (altitude) overlap: attack point at att_y + offset_y (with ±24px strike band)
	var hit_y_lo := att_y + maxf(0.0, offset_y - 28.0)
	var hit_y_hi := att_y + offset_y + 24.0
	var def_y_lo := def_y
	var def_y_hi := def_y + def_height_y
	return hit_y_hi >= def_y_lo and hit_y_lo <= def_y_hi


## Evaluates a combat strike and returns the complete hit resolution payload.
static func resolve_strike(
	damage: int,
	knockdown: bool,
	defender_airborne: bool,
	is_coop_friendly_fire: bool,
	att_x: float,
	def_x: float
) -> Dictionary:
	var final_dmg := apply_friendly_fire_scaling(damage, is_coop_friendly_fire)
	# ROM 0x004E82: Any hit against an airborne target forces knockdown
	var final_kd := knockdown or defender_airborne
	var hitstop := compute_hitstop_frames(final_dmg)
	var push_dir := 1 if def_x >= att_x else -1
	return {
		"damage": final_dmg,
		"knockdown": final_kd,
		"hitstop_frames": hitstop,
		"hitstun_frames": 18 if not final_kd else 0,
		"push_dir": push_dir,
		"launch_vy": 5.234375 if final_kd else 0.0,
		"launch_vx": (2.0 * float(push_dir)) if final_kd else 0.0,
	}
