class_name AssetRegistry
extends RefCounted
## Central loader & cache for ROM-extracted JSON tables, sprite manifests,
## Texture2D frames, CRAM 16x1 palette LUTs, stage metadata, and audio manifests.

static var _json_cache: Dictionary = {}
static var _tex_cache: Dictionary = {}
static var _char_by_slug: Dictionary = {}
static var _enemy_by_eid: Dictionary = {}
static var _enemy_by_slug: Dictionary = {}


static func load_json(res_path: String) -> Dictionary:
	if _json_cache.has(res_path):
		return _json_cache[res_path]
	var f := FileAccess.open(res_path, FileAccess.READ)
	if f == null:
		push_error("AssetRegistry: failed to open JSON %s" % res_path)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("AssetRegistry: invalid JSON root in %s" % res_path)
		return {}
	_json_cache[res_path] = parsed
	return parsed


static func load_texture(res_path: String) -> Texture2D:
	if _tex_cache.has(res_path):
		return _tex_cache[res_path]
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		tex = load(res_path) as Texture2D
	if tex == null:
		var abs_path := ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img := Image.load_from_file(abs_path)
			if img != null:
				tex = ImageTexture.create_from_image(img)
	if tex != null:
		_tex_cache[res_path] = tex
	return tex


static func get_characters_data() -> Dictionary:
	return load_json("res://assets/data/characters.json")


static func get_character(slug: String) -> Dictionary:
	if _char_by_slug.is_empty():
		var data := get_characters_data()
		for c in data.get("characters", []):
			_char_by_slug[c["slug"]] = c
	return _char_by_slug.get(slug, {})


static func get_enemies_data() -> Dictionary:
	return load_json("res://assets/data/enemies.json")


static func get_enemy_by_eid(rom_eid_hex: String) -> Dictionary:
	if _enemy_by_eid.is_empty():
		var data := get_enemies_data()
		for e in data.get("enemies", []):
			_enemy_by_eid[e["rom_eid"].to_upper()] = e
			_enemy_by_slug[e["slug"]] = e
	return _enemy_by_eid.get(rom_eid_hex.to_upper(), {})


static func get_enemy_by_slug(slug: String) -> Dictionary:
	if _enemy_by_slug.is_empty():
		get_enemy_by_eid("0x08")
	return _enemy_by_slug.get(slug, {})


static func get_combat_tables() -> Dictionary:
	return load_json("res://assets/data/combat_tables.json")


static func get_weapons_items() -> Dictionary:
	return load_json("res://assets/data/weapons_items.json")


static func get_stages_manifest() -> Dictionary:
	return load_json("res://assets/stages/stages_manifest.json")


static func get_stage_area_meta(stage_num: int, area_idx: int) -> Dictionary:
	var path := "res://assets/stages/stage_%d/area_%d/stage_meta.json" % [stage_num, area_idx]
	return load_json(path)


static func get_audio_manifest() -> Dictionary:
	return load_json("res://assets/audio/audio_manifest.json")


static func get_sprite_manifest(category: String, slug: String) -> Dictionary:
	var path := "res://assets/sprites/%s/%s/manifest.json" % [category, slug]
	return load_json(path)


static func get_weapons_manifest() -> Dictionary:
	return load_json("res://assets/sprites/weapons/weapons_manifest.json")


static func get_weapon_anchors() -> Dictionary:
	return load_json("res://assets/sprites/weapons/weapon_anchors.json")


static func get_enemy_ai_tables() -> Dictionary:
	return load_json("res://assets/data/enemy_ai_tables.json")


static func get_enemy_ai_class(rom_eid_hex: String) -> Dictionary:
	var hex_part := rom_eid_hex.strip_edges().trim_prefix("0x").trim_prefix("0X").to_upper()
	var norm_key := "0x" + hex_part
	return get_enemy_ai_tables().get("classes", {}).get(norm_key, {})


static func get_enemy_ai_module(module_id: String) -> Dictionary:
	return get_enemy_ai_tables().get("modules", {}).get(module_id, {})
