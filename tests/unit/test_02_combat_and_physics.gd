extends RefCounted
## Unit tests for 1:1 CombatResolver, difficulty HP scaling, special HP costs, and Blitz/Combo physics (Milestone 5).


func test_hitstop_formula_matches_rom() -> bool:
	return (
		CombatResolver.compute_hitstop_frames(4) == 5
		and CombatResolver.compute_hitstop_frames(12) == 7
		and CombatResolver.compute_hitstop_frames(32) == 8
	)


func test_z_depth_collision_and_back_attack() -> bool:
	# Within 10px Z tolerance -> hit
	var hit_ok := CombatResolver.check_hit_overlap(100.0, 0.0, 170.0, 1, 44.0, 56.0, 136.0, 0.0, 178.0, 14.0, 80.0, false)
	# Beyond 10px Z tolerance -> miss
	var z_miss := CombatResolver.check_hit_overlap(100.0, 0.0, 170.0, 1, 44.0, 56.0, 136.0, 0.0, 185.0, 14.0, 80.0, false)
	# Negative reach_x hits enemy behind attacker (Back Attack B+C)
	var back_hit := CombatResolver.check_hit_overlap(100.0, 0.0, 170.0, 1, -60.0, 60.0, 56.0, 0.0, 170.0, 14.0, 80.0, false)
	return hit_ok and not z_miss and back_hit


func test_friendly_fire_and_airborne_juggle_knockdown() -> bool:
	var res := CombatResolver.resolve_strike(16, false, true, true, 100.0, 120.0)
	return int(res["damage"]) == 4 and bool(res["knockdown"]) == true


func test_difficulty_enemy_hp_scaling() -> bool:
	var norm := CombatResolver.compute_scaled_enemy_hp(6, 1.0)
	var mania := CombatResolver.compute_scaled_enemy_hp(6, 2.0)
	return int(norm["total_hp"]) == 56 and int(mania["total_hp"]) > int(norm["total_hp"])


func test_defensive_special_costs_zero_on_whiff_and_8_on_hit() -> bool:
	var p := PlayerFighter.new()
	p.init_character(1, "axel")
	p.invuln_frames = 0
	var start_hp := p.hp
	# Trigger Defensive Special (neutral A) with no enemies -> whiff
	p.step_player(InputBuffer.BIT_A, 136.0, 212.0, 14.0, 306.0, [])
	for _i in range(45):
		p.step_player(0, 136.0, 212.0, 14.0, 306.0, [])
	var hp_after_whiff := p.hp
	# Now trigger Defensive Special and mark hit connected -> drains 8 HP
	p.step_player(InputBuffer.BIT_A, 136.0, 212.0, 14.0, 306.0, [])
	p.register_hit_landed(p)
	for _i in range(45):
		p.step_player(0, 136.0, 212.0, 14.0, 306.0, [])
	var hp_after_hit := p.hp
	p.free()
	return hp_after_whiff == start_hp and hp_after_hit == start_hp - 8
