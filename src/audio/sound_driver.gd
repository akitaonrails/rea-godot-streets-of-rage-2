class_name SoundDriver
extends Node
## Mucom-MD inspired audio router for Godot 4.7:
##   - BGM (.ogg) with sample-accurate loop_offset on "BGM" bus
##   - SFX (.wav) pooled zero-latency playback on "SFX" bus
##   - Voices (.wav) priority-interrupting playback on "Voice" bus

var _bgm_player: AudioStreamPlayer
var _sfx_pool: Array[AudioStreamPlayer] = []
var _voice_player: AudioStreamPlayer
var _sfx_idx: int = 0
var _current_bgm_slug: String = ""
var _manifest: Dictionary = {}
var _bgm_by_slug: Dictionary = {}
var _sfx_by_slug: Dictionary = {}
var _voice_by_id: Dictionary = {}
var _stream_cache: Dictionary = {}


func _ready() -> void:
	_ensure_initialized()


func _ensure_initialized() -> void:
	if not _manifest.is_empty():
		return
	_manifest = AssetRegistry.get_audio_manifest()
	for b in _manifest.get("bgm", []):
		_bgm_by_slug[b["slug"]] = b
	for s in _manifest.get("sfx", []):
		_sfx_by_slug[s["slug"]] = s
	for v in _manifest.get("voices", []):
		_voice_by_id[v["id"]] = v

	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.bus = &"BGM"
	add_child(_bgm_player)

	for _i in range(6):
		var sp := AudioStreamPlayer.new()
		sp.bus = &"SFX"
		add_child(sp)
		_sfx_pool.append(sp)

	_voice_player = AudioStreamPlayer.new()
	_voice_player.bus = &"Voice"
	add_child(_voice_player)


func _load_stream(res_path: String) -> AudioStream:
	if _stream_cache.has(res_path):
		return _stream_cache[res_path]
	if ResourceLoader.exists(res_path):
		var st := load(res_path) as AudioStream
		if st != null:
			_stream_cache[res_path] = st
			return st
	return null


func set_bgm_paused(paused: bool) -> void:
	if _bgm_player != null:
		_bgm_player.stream_paused = paused


func play_bgm(slug: String, force_restart: bool = false) -> void:
	_ensure_initialized()
	if slug == _current_bgm_slug and not force_restart and _bgm_player.playing:
		return
	var entry: Dictionary = _bgm_by_slug.get(slug, {})
	if entry.is_empty():
		return
	var st := _load_stream("res://" + String(entry["file"]))
	if st == null:
		return
	if st is AudioStreamOggVorbis:
		var ogg := st as AudioStreamOggVorbis
		ogg.loop = bool(entry.get("loop", true))
		ogg.loop_offset = float(entry.get("loop_offset", 0.0))
	_bgm_player.stream = st
	if _bgm_player.is_inside_tree():
		_bgm_player.play()
	_current_bgm_slug = slug


func play_stage_bgm(stage_num: int) -> void:
	_ensure_initialized()
	var s_map: Dictionary = _manifest.get("stage_bgm_map", {})
	var slug: String = String(s_map.get(str(stage_num), "go_straight"))
	play_bgm(slug)


func stop_bgm() -> void:
	if _bgm_player:
		_bgm_player.stop()
	_current_bgm_slug = ""


func play_sfx(slug: String) -> void:
	_ensure_initialized()
	var entry: Dictionary = _sfx_by_slug.get(slug, {})
	if entry.is_empty() or _sfx_pool.is_empty():
		return
	var st := _load_stream("res://" + String(entry["file"]))
	if st == null:
		return
	var p := _sfx_pool[_sfx_idx]
	_sfx_idx = (_sfx_idx + 1) % _sfx_pool.size()
	p.stream = st
	if p.is_inside_tree():
		p.play()


func play_voice(voice_id: String) -> void:
	_ensure_initialized()
	var entry: Dictionary = _voice_by_id.get(voice_id, {})
	if entry.is_empty() or _voice_player == null:
		return
	var st := _load_stream("res://" + String(entry["file"]))
	if st == null:
		return
	_voice_player.stream = st
	if _voice_player.is_inside_tree():
		_voice_player.play()
