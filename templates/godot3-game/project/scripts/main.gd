extends Control

# Plantilla R36S · Stack S2 (Godot 3.6 GLES2 + FRT) — condicional a F1.
# 640x480, 60 fps, guardado atómico en user://, input por teclado mapeado con
# gptokeyb (FRT no usa el joystick nativo). Sin assets externos.

const WIDTH := 640.0
const HEIGHT := 480.0
const PLAYER_SPEED := 190.0
const PLAYER_RADIUS := 10.0
const TARGET_RADIUS := 16.0
const MAX_DT := 0.1
const SAVE_PATH := "user://save.cfg"
const SAVE_TMP := "user://save.tmp"

var player := Vector2(320.0, 240.0)
var target := Vector2(480.0, 160.0)
var score := 0
var best := 0
var save_dirty := false
var save_timer := 0.0
var beep: AudioStreamPlayer
var probe := false
var probe_elapsed := 0.0
var probe_duration := 6.0
var probe_written := false


func _ready() -> void:
	Engine.target_fps = 60
	randomize()
	_load_save()
	_new_target()
	beep = AudioStreamPlayer.new()
	beep.stream = _make_beep()
	add_child(beep)
	probe = OS.get_environment("R36S_PROBE") == "1"
	if probe:
		var requested := OS.get_environment("R36S_PROBE_SECS")
		if requested.is_valid_float():
			probe_duration = clamp(float(requested), 2.0, 300.0)
	update()


func _make_beep() -> AudioStreamSample:
	var rate := 44100
	var frames := int(rate * 0.07)
	var data := PoolByteArray()
	data.resize(frames * 2)
	for i in range(frames):
		var t := float(i) / float(rate)
		var env := 1.0 - float(i) / float(frames)
		var sample := int(clamp(sin(2.0 * PI * 880.0 * t) * 0.35 * env, -1.0, 1.0) * 32767.0)
		var unsigned := sample & 0xFFFF
		data.set(i * 2, unsigned & 0xFF)
		data.set(i * 2 + 1, (unsigned >> 8) & 0xFF)
	var stream := AudioStreamSample.new()
	stream.format = AudioStreamSample.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.data = data
	return stream


func _load_save() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	var value = cfg.get_value("game", "best", 0)
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_REAL:
		best = max(0, int(value))


func _persist() -> bool:
	if not save_dirty:
		return true
	var cfg := ConfigFile.new()
	cfg.set_value("game", "best", best)
	if cfg.save(SAVE_TMP) != OK:
		return false
	var dir := Directory.new()
	var err := dir.rename(SAVE_TMP, SAVE_PATH)
	if err != OK:
		# Fallback si el destino existe y rename no lo reemplaza.
		dir.remove(SAVE_PATH)
		err = dir.rename(SAVE_TMP, SAVE_PATH)
	if err != OK:
		return false
	save_dirty = false
	return true


func _new_target() -> void:
	target = Vector2(
		float(rand_range(TARGET_RADIUS + 24.0, WIDTH - TARGET_RADIUS - 24.0)),
		float(rand_range(TARGET_RADIUS + 56.0, HEIGHT - TARGET_RADIUS - 24.0))
	)


func _process(delta: float) -> void:
	delta = min(delta, MAX_DT)
	if Input.is_key_pressed(KEY_ESCAPE):
		get_tree().quit()
		return

	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_A):
		dir.x -= 1.0
	if Input.is_key_pressed(KEY_RIGHT) or Input.is_key_pressed(KEY_D):
		dir.x += 1.0
	if Input.is_key_pressed(KEY_UP) or Input.is_key_pressed(KEY_W):
		dir.y -= 1.0
	if Input.is_key_pressed(KEY_DOWN) or Input.is_key_pressed(KEY_S):
		dir.y += 1.0
	if dir.length() > 1.0:
		dir = dir.normalized()

	player.x = clamp(player.x + dir.x * PLAYER_SPEED * delta, PLAYER_RADIUS, WIDTH - PLAYER_RADIUS)
	player.y = clamp(player.y + dir.y * PLAYER_SPEED * delta, PLAYER_RADIUS + 24.0, HEIGHT - PLAYER_RADIUS)

	if player.distance_to(target) <= PLAYER_RADIUS + TARGET_RADIUS:
		score += 1
		if score > best:
			best = score
			save_dirty = true
		beep.play()
		_new_target()

	save_timer += delta
	if save_timer >= 2.0:
		save_timer = 0.0
		_persist()

	if probe:
		probe_elapsed += delta
		if not probe_written and probe_elapsed >= max(2.0, probe_duration - 1.0):
			probe_written = true
			_write_probe()
		if probe_elapsed >= probe_duration:
			get_tree().quit()
			return

	update()


func _write_probe() -> void:
	var lines := [
		"stack=S2 godot=3.6 frt",
		"engine=" + str(Engine.get_version_info().get("string", "")),
		"adapter=" + str(VisualServer.get_video_adapter_name()) + " | " + str(VisualServer.get_video_adapter_vendor()) + " | " + str(VisualServer.get_video_adapter_api_version()),
		"window=" + str(int(OS.get_window_size().x)) + "x" + str(int(OS.get_window_size().y)),
		"user_dir=" + OS.get_user_data_dir(),
		"joypads=" + str(Input.get_connected_joypads().size()),
		"fps=" + str(Engine.get_frames_per_second()),
		"best=" + str(best),
	]
	var content := PoolStringArray(lines).join("\n") + "\n"
	var file := File.new()
	var err := file.open("user://probe.txt", File.WRITE)
	if err == OK:
		file.store_string(content)
		file.close()
	print(content)


func _draw() -> void:
	draw_circle(target, TARGET_RADIUS, Color(0.95, 0.75, 0.25, 1.0))
	draw_rect(
		Rect2(player.x - PLAYER_RADIUS, player.y - PLAYER_RADIUS, PLAYER_RADIUS * 2.0, PLAYER_RADIUS * 2.0),
		Color(0.35, 0.85, 0.95, 1.0)
	)
	var font := get_font("font", "Label")
	draw_string(font, Vector2(12.0, 24.0), "R36S · S2 GODOT 3.6 GLES2 · 640x480", Color(1, 1, 1, 1))
	draw_string(font, Vector2(12.0, 44.0), "Puntos: %d   Mejor: %d" % [score, best], Color(1, 1, 1, 1))
	draw_string(font, Vector2(12.0, HEIGHT - 26.0), "Mueve: cruceta/stick/teclado · Salir: Select (Esc en PC)", Color(0.75, 0.8, 0.9, 1))
	draw_string(font, Vector2(12.0, HEIGHT - 44.0), "FPS: %d" % Engine.get_frames_per_second(), Color(0.75, 0.8, 0.9, 1))


func _exit_tree() -> void:
	_persist()
