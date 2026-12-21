extends Control

# Plantilla R36S · Stack S2 (Godot 3.6 GLES2 + FRT) — confirmada en F1.
# 640x480, 60 fps, guardado atómico en user://, input por teclado mapeado con
# gptokeyb (FRT no usa el joystick nativo). Sin assets externos.
# Calibración F3: el dibujo inmediato draw_circle/draw_rect aguanta 60 fps con
# ~60 círculos + 150 partículas; para más carga usar Sprite/MultiMesh.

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
var stress := false
var stress_entities := []
var stress_particles := []
var stress_entity_count := 100
var stress_particle_count := 250


func _ready() -> void:
	Engine.target_fps = 60
	randomize()
	_load_save()
	_new_target()
	beep = AudioStreamPlayer.new()
	beep.stream = _make_beep()
	add_child(beep)
	stress = OS.get_environment("R36S_STRESS") == "1"
	if stress:
		_init_stress()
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


func _init_stress() -> void:
	var entities_env := OS.get_environment("R36S_STRESS_ENTITIES")
	if entities_env.is_valid_integer():
		stress_entity_count = clamp(int(entities_env), 0, 1000)
	var particles_env := OS.get_environment("R36S_STRESS_PARTICLES")
	if particles_env.is_valid_integer():
		stress_particle_count = clamp(int(particles_env), 0, 2000)
	for i in range(stress_entity_count):
		stress_entities.append({
			"x": rand_range(0.0, WIDTH),
			"y": rand_range(48.0, HEIGHT),
			"vx": rand_range(-75.0, 75.0),
			"vy": rand_range(-75.0, 75.0),
			"r": rand_range(4.0, 10.0),
			"color": Color(rand_range(0.25, 0.95), rand_range(0.25, 0.95), rand_range(0.25, 0.95), 1.0),
		})
	for i in range(stress_particle_count):
		stress_particles.append({
			"x": rand_range(0.0, WIDTH),
			"y": rand_range(0.0, HEIGHT),
			"vy": rand_range(20.0, 80.0),
		})


func _update_stress(delta: float) -> void:
	for e in stress_entities:
		e["x"] = float(e["x"]) + float(e["vx"]) * delta
		e["y"] = float(e["y"]) + float(e["vy"]) * delta
		if float(e["x"]) < 0.0 or float(e["x"]) > WIDTH:
			e["vx"] = -float(e["vx"])
		if float(e["y"]) < 48.0 or float(e["y"]) > HEIGHT:
			e["vy"] = -float(e["vy"])
		e["x"] = clamp(float(e["x"]), 0.0, WIDTH)
		e["y"] = clamp(float(e["y"]), 48.0, HEIGHT)
	for p in stress_particles:
		p["y"] = float(p["y"]) + float(p["vy"]) * delta
		if float(p["y"]) > HEIGHT:
			p["y"] = 0.0


func _draw_stress() -> void:
	draw_rect(Rect2(0.0, 0.0, WIDTH, HEIGHT), Color(0.06, 0.07, 0.1, 1.0))
	for p in stress_particles:
		draw_rect(Rect2(float(p["x"]), float(p["y"]), 2.0, 2.0), Color(0.55, 0.75, 0.95, 0.9))
	for e in stress_entities:
		draw_circle(Vector2(float(e["x"]), float(e["y"])), float(e["r"]), e["color"])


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

	if stress:
		_update_stress(delta)
	else:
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
	if stress:
		_draw_stress()
	else:
		draw_circle(target, TARGET_RADIUS, Color(0.95, 0.75, 0.25, 1.0))
		draw_rect(
			Rect2(player.x - PLAYER_RADIUS, player.y - PLAYER_RADIUS, PLAYER_RADIUS * 2.0, PLAYER_RADIUS * 2.0),
			Color(0.35, 0.85, 0.95, 1.0)
		)
	var font := get_font("font", "Label")
	draw_string(font, Vector2(12.0, 24.0), "R36S · S2 GODOT 3.6 GLES2 · 640x480", Color(1, 1, 1, 1))
	draw_string(font, Vector2(12.0, 44.0), "Puntos: %d   Mejor: %d" % [score, best], Color(1, 1, 1, 1))
	if stress:
		draw_string(font, Vector2(12.0, 64.0), "STRESS: %d entidades + %d particulas" % [stress_entities.size(), stress_particles.size()], Color(1, 1, 1, 1))
	draw_string(font, Vector2(12.0, HEIGHT - 26.0), "Mueve: cruceta/stick/teclado · Salir: Select (Esc en PC)", Color(0.75, 0.8, 0.9, 1))
	draw_string(font, Vector2(12.0, HEIGHT - 44.0), "FPS: %d" % Engine.get_frames_per_second(), Color(0.75, 0.8, 0.9, 1))


func _exit_tree() -> void:
	_persist()
