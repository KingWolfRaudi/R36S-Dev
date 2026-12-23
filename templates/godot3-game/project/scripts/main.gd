extends Control

# Plantilla R36S · Stack S2 (Godot 3.6 GLES2 + FRT) — confirmada en F1.
# 640x480, 60 fps, guardado atómico en user://, input por teclado mapeado con
# gptokeyb (FRT no usa el joystick nativo). Sin assets externos.
# Calibración F3: R36S_STRESS=1 usa MultiMeshInstance2D (60 entidades + 150
# partículas por defecto; barrido: 80+200 y 100+250 ~59 fps, 120+300 49 fps,
# 200+500 39 fps). R36S_STRESS_MODE=draw usa dibujo inmediato en _draw() con los
# mismos 60+150 por defecto (no sostenible térmicamente: 85 °C en <5 min).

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
var stress_mode := "multimesh"
var stress_entities := []
var stress_particles := []
var stress_entity_count := 60
var stress_particle_count := 150
var stress_entities_mi: MultiMeshInstance2D
var stress_particles_mi: MultiMeshInstance2D
var ui_sprites := []
var ui_labels := []
var ui_audio: AudioStreamPlayer
var ui_tick := 0.0
var ui_step := 0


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
		var mode_env := OS.get_environment("R36S_STRESS_MODE")
		if mode_env == "draw":
			stress_mode = "draw"
			stress_entity_count = 60
			stress_particle_count = 150
			_init_stress()
		elif mode_env == "ui":
			stress_mode = "ui"
			_init_stress_ui()
		else:
			stress_mode = "multimesh"
			_init_stress_multimesh()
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


func _init_stress_ui() -> void:
	# Escena de calibración del alcance S2 (UI/contenido/turnos/lógica ligera)
	# con assets importados de verdad: tile.png (Sprite) y click.wav (audio).
	var texture = load("res://assets/tile.png")
	var stream = load("res://assets/click.wav")
	for i in range(24):
		var sprite := Sprite.new()
		sprite.texture = texture
		sprite.scale = Vector2(2.0, 2.0)
		sprite.position = Vector2(80.0 + float(i % 6) * 96.0, 130.0 + float(i / 6) * 76.0)
		add_child(sprite)
		ui_sprites.append(sprite)
	for i in range(6):
		var label := Label.new()
		label.text = "UI %d" % (i + 1)
		label.position = Vector2(20.0 + float(i % 3) * 200.0, 420.0 + float(i / 3) * 24.0)
		add_child(label)
		ui_labels.append(label)
	ui_audio = AudioStreamPlayer.new()
	ui_audio.stream = stream
	add_child(ui_audio)


func _update_stress_ui(delta: float) -> void:
	# Lógica de "turno": actualiza cada 0.2 s, no cada frame.
	ui_tick += delta
	if ui_tick < 0.2:
		return
	ui_tick = 0.0
	ui_step += 1
	for i in range(ui_sprites.size()):
		var sprite = ui_sprites[i]
		sprite.rotation = 0.0 if (ui_step + i) % 2 == 0 else PI / 8.0
		var dy := 2.0 if (ui_step + i) % 4 < 2 else -2.0
		sprite.position = sprite.position + Vector2(0.0, dy)
	if ui_step % 3 == 0 and ui_audio.stream != null:
		ui_audio.play()
	ui_labels[ui_step % ui_labels.size()].text = "Turno %d" % ui_step


func _init_stress_multimesh() -> void:
	var entities_env := OS.get_environment("R36S_STRESS_ENTITIES")
	if entities_env.is_valid_integer():
		stress_entity_count = clamp(int(entities_env), 0, 1000)
	var particles_env := OS.get_environment("R36S_STRESS_PARTICLES")
	if particles_env.is_valid_integer():
		stress_particle_count = clamp(int(particles_env), 0, 2000)

	var image := Image.new()
	image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color(1, 1, 1, 1))
	var texture := ImageTexture.new()
	texture.create_from_image(image, 0)

	var entity_quad := QuadMesh.new()
	entity_quad.size = Vector2(1.0, 1.0)
	var entity_mm := MultiMesh.new()
	entity_mm.transform_format = MultiMesh.TRANSFORM_2D
	entity_mm.use_colors = true
	entity_mm.color_format = MultiMesh.COLOR_FLOAT
	entity_mm.mesh = entity_quad
	entity_mm.instance_count = stress_entity_count
	entity_mm.visible_instance_count = stress_entity_count

	for i in range(stress_entity_count):
		var radius := rand_range(4.0, 10.0)
		var color := Color(rand_range(0.25, 0.95), rand_range(0.25, 0.95), rand_range(0.25, 0.95), 1.0)
		var entity := {
			"x": rand_range(0.0, WIDTH),
			"y": rand_range(48.0, HEIGHT),
			"vx": rand_range(-75.0, 75.0),
			"vy": rand_range(-75.0, 75.0),
			"scale": radius * 2.0 / 8.0,
		}
		stress_entities.append(entity)
		entity_mm.set_instance_color(i, color)
		entity_mm.set_instance_transform_2d(i, Transform2D(Vector2(float(entity["scale"]), 0.0), Vector2(0.0, float(entity["scale"])), Vector2(float(entity["x"]), float(entity["y"]))))
	stress_entities_mi = MultiMeshInstance2D.new()
	stress_entities_mi.multimesh = entity_mm
	stress_entities_mi.texture = texture
	add_child(stress_entities_mi)

	var particle_quad := QuadMesh.new()
	particle_quad.size = Vector2(3.0, 3.0)
	var particle_mm := MultiMesh.new()
	particle_mm.transform_format = MultiMesh.TRANSFORM_2D
	particle_mm.use_colors = true
	particle_mm.color_format = MultiMesh.COLOR_FLOAT
	particle_mm.mesh = particle_quad
	particle_mm.instance_count = stress_particle_count
	particle_mm.visible_instance_count = stress_particle_count

	for i in range(stress_particle_count):
		var particle := {
			"x": rand_range(0.0, WIDTH),
			"y": rand_range(0.0, HEIGHT),
			"vy": rand_range(20.0, 80.0),
		}
		stress_particles.append(particle)
		particle_mm.set_instance_color(i, Color(0.55, 0.75, 0.95, 0.9))
		particle_mm.set_instance_transform_2d(i, Transform2D(Vector2(1.0, 0.0), Vector2(0.0, 1.0), Vector2(float(particle["x"]), float(particle["y"]))))
	stress_particles_mi = MultiMeshInstance2D.new()
	stress_particles_mi.multimesh = particle_mm
	stress_particles_mi.texture = texture
	add_child(stress_particles_mi)


func _update_stress_multimesh(delta: float) -> void:
	var entity_mm := stress_entities_mi.multimesh
	for i in range(stress_entities.size()):
		var e = stress_entities[i]
		e["x"] = float(e["x"]) + float(e["vx"]) * delta
		e["y"] = float(e["y"]) + float(e["vy"]) * delta
		if float(e["x"]) < 0.0 or float(e["x"]) > WIDTH:
			e["vx"] = -float(e["vx"])
		if float(e["y"]) < 48.0 or float(e["y"]) > HEIGHT:
			e["vy"] = -float(e["vy"])
		e["x"] = clamp(float(e["x"]), 0.0, WIDTH)
		e["y"] = clamp(float(e["y"]), 48.0, HEIGHT)
		var s := float(e["scale"])
		entity_mm.set_instance_transform_2d(i, Transform2D(Vector2(s, 0.0), Vector2(0.0, s), Vector2(float(e["x"]), float(e["y"]))))

	var particle_mm := stress_particles_mi.multimesh
	for i in range(stress_particles.size()):
		var p = stress_particles[i]
		p["y"] = float(p["y"]) + float(p["vy"]) * delta
		if float(p["y"]) > HEIGHT:
			p["y"] = 0.0
		particle_mm.set_instance_transform_2d(i, Transform2D(Vector2(1.0, 0.0), Vector2(0.0, 1.0), Vector2(float(p["x"]), float(p["y"]))))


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
		if stress_mode == "multimesh":
			_update_stress_multimesh(delta)
		elif stress_mode == "ui":
			_update_stress_ui(delta)
		else:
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
		"stress=" + (stress_mode if stress else "off"),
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
	if stress and stress_mode == "draw":
		_draw_stress()
	elif not stress:
		draw_circle(target, TARGET_RADIUS, Color(0.95, 0.75, 0.25, 1.0))
		draw_rect(
			Rect2(player.x - PLAYER_RADIUS, player.y - PLAYER_RADIUS, PLAYER_RADIUS * 2.0, PLAYER_RADIUS * 2.0),
			Color(0.35, 0.85, 0.95, 1.0)
		)
	var font := get_font("font", "Label")
	draw_string(font, Vector2(12.0, 24.0), "R36S · S2 GODOT 3.6 GLES2 · 640x480", Color(1, 1, 1, 1))
	draw_string(font, Vector2(12.0, 44.0), "Puntos: %d   Mejor: %d" % [score, best], Color(1, 1, 1, 1))
	if stress:
		if stress_mode == "ui":
			draw_string(font, Vector2(12.0, 64.0), "STRESS[ui]: %d sprites + %d labels (assets importados)" % [ui_sprites.size(), ui_labels.size()], Color(1, 1, 1, 1))
		else:
			draw_string(font, Vector2(12.0, 64.0), "STRESS[%s]: %d entidades + %d particulas" % [stress_mode, stress_entities.size(), stress_particles.size()], Color(1, 1, 1, 1))
	draw_string(font, Vector2(12.0, HEIGHT - 26.0), "Mueve: cruceta/stick/teclado · Salir: Select (Esc en PC)", Color(0.75, 0.8, 0.9, 1))
	draw_string(font, Vector2(12.0, HEIGHT - 44.0), "FPS: %d" % Engine.get_frames_per_second(), Color(0.75, 0.8, 0.9, 1))


func _exit_tree() -> void:
	_persist()
