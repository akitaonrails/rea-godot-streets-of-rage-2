class_name GameSession
extends RefCounted
## Master game-session state matching ROM Work RAM globals ($FFFC02, $FFFC42, $FFFC44, $FFFC6A, $FFFD30).

enum Mode {
	SEGA_LOGO = 0x00,
	INTRO = 0x04,
	TITLE = 0x08,
	MAIN_MENU = 0x0C,
	OPTIONS = 0x10,
	CONTROLS = 0x12,
	IN_GAME = 0x14,
	CHAR_SELECT = 0x18,
	ENDING = 0x1C,
	DUEL = 0x20,
	STAGE_CLEAR = 0x24,
	RANKING = 0x28,
	GAME_OVER = 0x2C,
}

const DEFAULT_HIGH_SCORES: Array[Dictionary] = [
	{"name": "Y.K", "score": 500000, "round": 8, "char": "AXEL"},
	{"name": "A.K", "score": 400000, "round": 7, "char": "BLAZE"},
	{"name": "Y.T", "score": 350000, "round": 6, "char": "MAX"},
	{"name": "M.I", "score": 300000, "round": 5, "char": "SKATE"},
	{"name": "K.M", "score": 250000, "round": 4, "char": "AXEL"},
	{"name": "A.I", "score": 200000, "round": 3, "char": "BLAZE"},
	{"name": "K.U", "score": 150000, "round": 3, "char": "MAX"},
	{"name": "A.K", "score": 100000, "round": 2, "char": "SKATE"},
	{"name": "T.W", "score": 50000, "round": 1, "char": "AXEL"},
	{"name": "K.T", "score": 25000, "round": 1, "char": "BLAZE"},
]

var mode: Mode = Mode.TITLE
var num_players: int = 1
var is_duel_mode: bool = false
var difficulty_id: int = 2 # 0=VE, 1=Easy, 2=Normal, 3=Hard, 4=Hardest, 5=Mania
var starting_lives: int = 3

var p1_char: String = "axel"
var p2_char: String = "blaze"
var p1_lives: int = 3
var p2_lives: int = 3
var p1_score: int = 0
var p2_score: int = 0
var p1_next_life_idx: int = 0
var p2_next_life_idx: int = 0

var current_stage: int = 1 # 1..8
var current_area: int = 0
var stage_timer_seconds: int = 99
var high_scores: Array[Dictionary] = []


func _init() -> void:
	for entry in DEFAULT_HIGH_SCORES:
		high_scores.append(entry.duplicate())


func start_new_campaign(players: int, p1_slug: String, p2_slug: String = "blaze", duel: bool = false) -> void:
	num_players = clampi(players, 1, 2)
	is_duel_mode = duel
	p1_char = p1_slug
	p2_char = p2_slug
	p1_lives = starting_lives
	p2_lives = starting_lives if num_players == 2 else 0
	p1_score = 0
	p2_score = 0
	p1_next_life_idx = 0
	p2_next_life_idx = 0
	current_stage = 1
	current_area = 0
	stage_timer_seconds = 99
	mode = Mode.DUEL if duel else Mode.IN_GAME


func get_difficulty_dict() -> Dictionary:
	var tables := AssetRegistry.get_combat_tables()
	var diffs: Array = tables.get("difficulties", [])
	if difficulty_id >= 0 and difficulty_id < diffs.size():
		return diffs[difficulty_id]
	return {"id": 2, "name": "NORMAL", "hp_multiplier": 1.0, "ai_bonus": 2, "clear_bonus": 10000}


func add_score(player_idx: int, points: int) -> bool:
	var thresholds: Array = AssetRegistry.get_weapons_items().get("scoring", {}).get("extra_life_thresholds", [20000, 50000, 150000])
	var earned_life := false
	if player_idx == 1:
		p1_score += points
		while p1_next_life_idx < thresholds.size() and p1_score >= int(thresholds[p1_next_life_idx]):
			p1_lives += 1
			p1_next_life_idx += 1
			earned_life = true
	else:
		p2_score += points
		while p2_next_life_idx < thresholds.size() and p2_score >= int(thresholds[p2_next_life_idx]):
			p2_lives += 1
			p2_next_life_idx += 1
			earned_life = true
	return earned_life


func compute_stage_clear_bonus() -> Dictionary:
	var scoring: Dictionary = AssetRegistry.get_weapons_items().get("scoring", {})
	var base_bonus: int = int(scoring.get("stage_clear_base_per_round", 5000)) * current_stage
	var time_bonus: int = int(scoring.get("time_bonus_per_second", 100)) * maxi(0, stage_timer_seconds)
	var diff_bonus: int = int(get_difficulty_dict().get("clear_bonus", 10000))
	return {
		"clear_bonus": base_bonus,
		"time_bonus": time_bonus,
		"difficulty_bonus": diff_bonus,
		"total": base_bonus + time_bonus + diff_bonus,
	}


func record_high_score(initials: String, score: int, char_name: String) -> void:
	high_scores.append({
		"name": initials.substr(0, 3).to_upper(),
		"score": score,
		"round": current_stage,
		"char": char_name.to_upper(),
	})
	high_scores.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["score"]) > int(b["score"]))
	if high_scores.size() > 10:
		high_scores.resize(10)
