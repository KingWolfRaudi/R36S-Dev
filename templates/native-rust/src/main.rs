//! Plantilla nativa R36S (stack S3): Rust + SDL2 + OpenGL ES 3.2.
//!
//! - Ventana 640x480 con contexto OpenGL ES 3.2 (EGL/Wayland bajo Sway en la R36S).
//! - Render mínimo con `glow` (triángulo rotatorio; sin shaders pesados).
//! - Input: teclado (dev) + SDL GameController (mando R36S vía
//!   `SDL_GAMECONTROLLERCONFIG` que exporta el launcher de PortMaster).
//! - Salida: Fn+Start (Guide+Start) o Escape.
//! - Guardado atómico en `$XDG_DATA_HOME/r36s-native-template/save.txt`.
//!
//! La lógica pura (input y save) vive en la librería y se testea sin SDL2.

#[cfg(not(feature = "window"))]
fn main() {
    eprintln!(
        "r36s-native-template: compilado sin la feature `window` (solo librería). \
         Compila con `--features window` para el binario."
    );
}

#[cfg(feature = "window")]
fn main() {
    if let Err(err) = app::run() {
        eprintln!("r36s-native-template: error fatal: {err}");
        std::process::exit(1);
    }
}

#[cfg(feature = "window")]
mod app {
    use std::time::Instant;

    use glam::{Mat4, Vec3, Vec4};
    use glow::HasContext;
    use r36s_native_template::input::{clamp_vector, ndc_delta, normalize_axis, DEADZONE};
    use r36s_native_template::save::{default_save_path, Save};
    use sdl2::audio::{AudioQueue, AudioSpecDesired};
    use sdl2::controller::{Axis, Button, GameController};
    use sdl2::event::Event;
    use sdl2::keyboard::{Keycode, Scancode};
    use sdl2::video::{GLProfile, SwapInterval};

    const WIDTH: u32 = 640;
    const HEIGHT: u32 = 480;
    const MAX_DT: f32 = 0.1;
    const MOVE_SPEED: f32 = 1.1;
    const SAVE_EVERY_SECS: f32 = 2.0;

    /// Vértices intercalados: x, y, r, g, b (triángulo centrado en el origen).
    const VERTICES: [f32; 15] = [
        -0.55, -0.45, 0.95, 0.55, 0.20, //
        0.55, -0.45, 0.25, 0.75, 0.95, //
        0.00, 0.60, 0.95, 0.85, 0.30,
    ];

    const VS_GLES: &str = r#"#version 300 es
layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec3 a_color;
uniform float u_time;
uniform vec2 u_offset;
out vec3 v_color;
void main() {
    float s = sin(u_time);
    float c = cos(u_time);
    vec2 p = vec2(a_pos.x * c - a_pos.y * s, a_pos.x * s + a_pos.y * c);
    gl_Position = vec4(p + u_offset, 0.0, 1.0);
    v_color = a_color;
}
"#;

    const FS_GLES: &str = r#"#version 300 es
precision mediump float;
in vec3 v_color;
out vec4 o_color;
void main() {
    o_color = vec4(v_color, 1.0);
}
"#;

    const VS_GL: &str = r#"#version 330 core
layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec3 a_color;
uniform float u_time;
uniform vec2 u_offset;
out vec3 v_color;
void main() {
    float s = sin(u_time);
    float c = cos(u_time);
    vec2 p = vec2(a_pos.x * c - a_pos.y * s, a_pos.x * s + a_pos.y * c);
    gl_Position = vec4(p + u_offset, 0.0, 1.0);
    v_color = a_color;
}
"#;

    const FS_GL: &str = r#"#version 330 core
in vec3 v_color;
out vec4 o_color;
void main() {
    o_color = vec4(v_color, 1.0);
}
"#;

    const VS_STRESS_GLES: &str = r#"#version 300 es
layout(location = 0) in vec3 a_pos;
layout(location = 1) in vec3 a_color;
uniform mat4 u_mvp;
out vec3 v_color;
void main() {
    gl_Position = u_mvp * vec4(a_pos, 1.0);
    v_color = a_color;
}
"#;

    const FS_STRESS_GLES: &str = r#"#version 300 es
precision mediump float;
in vec3 v_color;
out vec4 o_color;
void main() {
    o_color = vec4(v_color, 1.0);
}
"#;

    const VS_STRESS_GL: &str = r#"#version 330 core
layout(location = 0) in vec3 a_pos;
layout(location = 1) in vec3 a_color;
uniform mat4 u_mvp;
out vec3 v_color;
void main() {
    gl_Position = u_mvp * vec4(a_pos, 1.0);
    v_color = a_color;
}
"#;

    const FS_STRESS_GL: &str = r#"#version 330 core
in vec3 v_color;
out vec4 o_color;
void main() {
    o_color = vec4(v_color, 1.0);
}
"#;

    /// Escena de calibración F3: campo de 12x12x12 cubos (20 736 triángulos,
    /// 1 draw call) que rota en 3D. Se activa con `R36S_STRESS=1` o `3d`.
    struct StressScene {
        program: glow::Program,
        vao: glow::VertexArray,
        vbo: glow::Buffer,
        u_mvp: Option<glow::UniformLocation>,
        vertex_count: i32,
        draws: i32,
        vertices_per_draw: i32,
    }

    fn build_cube_field(grid: i32) -> (Vec<f32>, usize, usize) {
        const CORNERS: [[f32; 3]; 8] = [
            [-1.0, -1.0, -1.0],
            [1.0, -1.0, -1.0],
            [1.0, 1.0, -1.0],
            [-1.0, 1.0, -1.0],
            [-1.0, -1.0, 1.0],
            [1.0, -1.0, 1.0],
            [1.0, 1.0, 1.0],
            [-1.0, 1.0, 1.0],
        ];
        const FACES: [[usize; 4]; 6] = [
            [4, 5, 6, 7],
            [1, 0, 3, 2],
            [0, 4, 7, 3],
            [5, 1, 2, 6],
            [3, 7, 6, 2],
            [0, 1, 5, 4],
        ];
        const HALF: f32 = 0.11;
        let grid = grid.max(1);
        let mid = (grid as f32 - 1.0) * 0.5;
        let span = (grid - 1).max(1) as f32;
        let mut data: Vec<f32> = Vec::with_capacity((grid * grid * grid) as usize * 36 * 6);
        let mut cubes = 0usize;
        for gx in 0..grid {
            for gy in 0..grid {
                for gz in 0..grid {
                    let center = [
                        (gx as f32 - mid) * 0.42,
                        (gy as f32 - mid) * 0.42,
                        (gz as f32 - mid) * 0.42,
                    ];
                    let r = 0.35 + 0.60 * (gx as f32 / span);
                    let g = 0.35 + 0.60 * (gy as f32 / span);
                    let b = 0.35 + 0.60 * (gz as f32 / span);
                    for face in &FACES {
                        for corner_index in [face[0], face[1], face[2], face[0], face[2], face[3]] {
                            let corner = CORNERS[corner_index];
                            data.extend_from_slice(&[
                                center[0] + corner[0] * HALF,
                                center[1] + corner[1] * HALF,
                                center[2] + corner[2] * HALF,
                                r,
                                g,
                                b,
                            ]);
                        }
                    }
                    cubes += 1;
                }
            }
        }
        (data, cubes, cubes * 12)
    }

    fn perspective_gl(fov_y: f32, aspect: f32, near: f32, far: f32) -> Mat4 {
        let f = 1.0 / (fov_y * 0.5).tan();
        let nf = 1.0 / (near - far);
        Mat4::from_cols(
            Vec4::new(f / aspect, 0.0, 0.0, 0.0),
            Vec4::new(0.0, f, 0.0, 0.0),
            Vec4::new(0.0, 0.0, (far + near) * nf, -1.0),
            Vec4::new(0.0, 0.0, 2.0 * far * near * nf, 0.0),
        )
    }

    pub fn run() -> Result<(), String> {
        let sdl = sdl2::init()?;
        let video = sdl.video()?;

        // Contexto GLES 3.2 explícito: en la R36S no hay OpenGL de escritorio.
        {
            let gl_attr = video.gl_attr();
            gl_attr.set_context_profile(GLProfile::GLES);
            gl_attr.set_context_version(3, 2);
            gl_attr.set_double_buffer(true);
            gl_attr.set_multisample_buffers(0);
            gl_attr.set_multisample_samples(0);
            gl_attr.set_depth_size(24);
        }

        let window = video
            .window("R36S Native Template (S3)", WIDTH, HEIGHT)
            .position_centered()
            .opengl()
            .build()
            .map_err(|err| format!("no se pudo crear la ventana 640x480: {err}"))?;

        let gl_context = window
            .gl_create_context()
            .map_err(|err| format!("no se pudo crear contexto GLES 3.2: {err}"))?;
        window
            .gl_make_current(&gl_context)
            .map_err(|err| format!("gl_make_current: {err}"))?;
        video
            .gl_set_swap_interval(SwapInterval::VSync)
            .map_err(|err| format!("no se pudo activar vsync: {err}"))?;

        let gl = unsafe {
            glow::Context::from_loader_function(|name| {
                video.gl_get_proc_address(name) as *const std::ffi::c_void
            })
        };

        let (version, renderer, vendor) = unsafe {
            (
                gl.get_parameter_string(glow::VERSION),
                gl.get_parameter_string(glow::RENDERER),
                gl.get_parameter_string(glow::VENDOR),
            )
        };
        println!("GL_VERSION={version}");
        println!("GL_RENDERER={renderer}");
        println!("GL_VENDOR={vendor}");
        let is_gles = version.contains("OpenGL ES");

        let (vs_src, fs_src) = if is_gles {
            (VS_GLES, FS_GLES)
        } else {
            (VS_GL, FS_GL)
        };
        let program = unsafe { link_program(&gl, vs_src, fs_src)? };
        let u_time = unsafe { gl.get_uniform_location(program, "u_time") };
        let u_offset = unsafe { gl.get_uniform_location(program, "u_offset") };

        let (vao, vbo) = unsafe {
            let vao = gl.create_vertex_array()?;
            let vbo = gl.create_buffer()?;
            gl.bind_vertex_array(Some(vao));
            gl.bind_buffer(glow::ARRAY_BUFFER, Some(vbo));
            let bytes = std::slice::from_raw_parts(
                VERTICES.as_ptr().cast::<u8>(),
                std::mem::size_of_val(&VERTICES),
            );
            gl.buffer_data_u8_slice(glow::ARRAY_BUFFER, bytes, glow::STATIC_DRAW);
            let stride = (5 * std::mem::size_of::<f32>()) as i32;
            let color_offset = (2 * std::mem::size_of::<f32>()) as i32;
            gl.enable_vertex_attrib_array(0);
            gl.vertex_attrib_pointer_f32(0, 2, glow::FLOAT, false, stride, 0);
            gl.enable_vertex_attrib_array(1);
            gl.vertex_attrib_pointer_f32(1, 3, glow::FLOAT, false, stride, color_offset);
            gl.bind_buffer(glow::ARRAY_BUFFER, None);
            gl.bind_vertex_array(None);
            (vao, vbo)
        };

        // Escena de calibración F3 (opcional): campo de cubos 3D con 20 736 triángulos.
        let stress_enabled = matches!(
            std::env::var("R36S_STRESS").as_deref(),
            Ok("1") | Ok("3d")
        );
        let mut stress: Option<StressScene> = None;
        if stress_enabled {
            let (stress_vs, stress_fs) = if is_gles {
                (VS_STRESS_GLES, FS_STRESS_GLES)
            } else {
                (VS_STRESS_GL, FS_STRESS_GL)
            };
            let grid: i32 = std::env::var("R36S_STRESS_GRID")
                .ok()
                .and_then(|value| value.parse::<i32>().ok())
                .unwrap_or(12)
                .clamp(2, 20);
            let requested_draws: u32 = std::env::var("R36S_STRESS_DRAWS")
                .ok()
                .and_then(|value| value.parse::<u32>().ok())
                .unwrap_or(1)
                .clamp(1, 256);
            let stress_program = unsafe { link_program(&gl, stress_vs, stress_fs)? };
            let u_mvp = unsafe { gl.get_uniform_location(stress_program, "u_mvp") };
            let (data, cubes, triangles) = build_cube_field(grid);
            let vertex_count = (data.len() / 6) as i32;
            // Cada cubo ocupa 36 vértices; repartimos en `requested_draws` draw calls.
            let cubes_per_draw = ((cubes as u32).div_ceil(requested_draws)).max(1);
            let vertices_per_draw = (cubes_per_draw * 36) as i32;
            let draws = (vertex_count + vertices_per_draw - 1) / vertices_per_draw;
            let (stress_vao, stress_vbo) = unsafe {
                let vao = gl.create_vertex_array()?;
                let vbo = gl.create_buffer()?;
                gl.bind_vertex_array(Some(vao));
                gl.bind_buffer(glow::ARRAY_BUFFER, Some(vbo));
                let bytes = std::slice::from_raw_parts(
                    data.as_ptr().cast::<u8>(),
                    std::mem::size_of_val(data.as_slice()),
                );
                gl.buffer_data_u8_slice(glow::ARRAY_BUFFER, bytes, glow::STATIC_DRAW);
                let stride = (6 * std::mem::size_of::<f32>()) as i32;
                let color_offset = (3 * std::mem::size_of::<f32>()) as i32;
                gl.enable_vertex_attrib_array(0);
                gl.vertex_attrib_pointer_f32(0, 3, glow::FLOAT, false, stride, 0);
                gl.enable_vertex_attrib_array(1);
                gl.vertex_attrib_pointer_f32(1, 3, glow::FLOAT, false, stride, color_offset);
                gl.bind_buffer(glow::ARRAY_BUFFER, None);
                gl.bind_vertex_array(None);
                gl.enable(glow::DEPTH_TEST);
                (vao, vbo)
            };
            println!(
                "STRESS=3d grid={grid} cubes={cubes} triangles={triangles} \
                 vertices={vertex_count} draws={draws} vertices_per_draw={vertices_per_draw}"
            );
            stress = Some(StressScene {
                program: stress_program,
                vao: stress_vao,
                vbo: stress_vbo,
                u_mvp,
                vertex_count,
                draws,
                vertices_per_draw,
            });
        }

        // Mando: GameController de SDL2. PortMaster exporta SDL_GAMECONTROLLERCONFIG.
        let controller_subsystem = sdl.game_controller()?;
        let mut controller: Option<GameController> = None;
        let joystick_count = controller_subsystem.num_joysticks().unwrap_or(0);
        for index in 0..joystick_count {
            if !controller_subsystem.is_game_controller(index) {
                continue;
            }
            match controller_subsystem.open(index) {
                Ok(opened) => {
                    println!("MANDO={} | mapping={}", opened.name(), opened.mapping());
                    controller = Some(opened);
                    break;
                }
                Err(err) => eprintln!("aviso: no se pudo abrir mando {index}: {err}"),
            }
        }
        if controller.is_none() {
            eprintln!(
                "aviso: sin GameController SDL; solo teclado. \
                 Revisar SDL_GAMECONTROLLERCONFIG en F1."
            );
        }

        // Audio SDL2 → PipeWire/ALSA: cola mono 48 kHz i16, beep al arrancar y con A.
        let audio_subsystem = sdl.audio()?;
        let desired = AudioSpecDesired {
            freq: Some(48_000),
            channels: Some(1),
            samples: Some(1024),
        };
        let audio_queue: AudioQueue<i16> = audio_subsystem
            .open_queue(None, &desired)
            .map_err(|err| format!("no se pudo abrir la cola de audio SDL2: {err}"))?;
        let beep = make_beep(48_000);
        audio_queue.resume();
        let queued = audio_queue.queue_audio(&beep).is_ok();
        println!(
            "AUDIO=driver:{} freq=48000 channels=1 samples={} queued={queued}",
            audio_subsystem.current_audio_driver(),
            beep.len()
        );

        let save_path = default_save_path();
        let mut save = Save::load(&save_path);
        let launches = save.get_f64("launches").unwrap_or(0.0) + 1.0;
        save.set_number("launches", launches);
        println!("SAVE={} launches={launches}", save_path.display());

        let mut event_pump = sdl.event_pump()?;
        let start = Instant::now();
        let mut last = Instant::now();
        let mut save_timer = 0.0f32;
        let mut offset = (0.0f32, 0.0f32);
        let mut quit = false;
        let probe_secs: Option<f32> = std::env::var("R36S_PROBE_SECS")
            .ok()
            .and_then(|value| value.parse::<f32>().ok())
            .filter(|value| (2.0..=300.0).contains(value));
        // Cap de frame explícito: 60 fps por defecto (panel 59.936 Hz); R36S_STRESS_FPS
        // permite fijar 30 fps para el perfil 3D real/PS1-style. No depender solo de vsync.
        let target_fps: f32 = std::env::var("R36S_STRESS_FPS")
            .ok()
            .and_then(|value| value.parse::<f32>().ok())
            .filter(|value| (5.0..=120.0).contains(value))
            .unwrap_or(60.0);
        let target_frame: Option<f32> = Some(1.0 / target_fps);
        let mut a_prev = false;
        let mut frames: u64 = 0;
        let mut fps_window = 0.0f32;
        let mut fps_frames: u32 = 0;

        while !quit {
            let frame_start = Instant::now();
            for event in event_pump.poll_iter() {
                match event {
                    Event::Quit { .. } => quit = true,
                    Event::KeyDown {
                        keycode: Some(Keycode::Escape),
                        ..
                    } => quit = true,
                    _ => {}
                }
            }

            let now = Instant::now();
            let dt = (now - last).as_secs_f32().min(MAX_DT);
            last = now;
            let elapsed = start.elapsed().as_secs_f32();

            let keys = event_pump.keyboard_state();
            let mut dx = 0.0f32;
            let mut dy = 0.0f32;
            if keys.is_scancode_pressed(Scancode::Left) || keys.is_scancode_pressed(Scancode::A) {
                dx -= 1.0;
            }
            if keys.is_scancode_pressed(Scancode::Right) || keys.is_scancode_pressed(Scancode::D) {
                dx += 1.0;
            }
            if keys.is_scancode_pressed(Scancode::Up) || keys.is_scancode_pressed(Scancode::W) {
                dy -= 1.0;
            }
            if keys.is_scancode_pressed(Scancode::Down) || keys.is_scancode_pressed(Scancode::S) {
                dy += 1.0;
            }

            if let Some(pad) = controller.as_ref() {
                dx += normalize_axis(f32::from(pad.axis(Axis::LeftX)) / 32767.0, DEADZONE);
                dy += normalize_axis(f32::from(pad.axis(Axis::LeftY)) / 32767.0, DEADZONE);
                if pad.button(Button::DPadLeft) {
                    dx -= 1.0;
                }
                if pad.button(Button::DPadRight) {
                    dx += 1.0;
                }
                if pad.button(Button::DPadUp) {
                    dy -= 1.0;
                }
                if pad.button(Button::DPadDown) {
                    dy += 1.0;
                }
                // Beep de prueba con A (flanco de subida).
                let a_down = pad.button(Button::A);
                if a_down && !a_prev {
                    let _ = audio_queue.queue_audio(&beep);
                }
                a_prev = a_down;
                // Combo de salida R36S: Fn (BTN_MODE → Guide) + Start.
                if pad.button(Button::Guide) && pad.button(Button::Start) {
                    quit = true;
                }
            }

            let (mx, my) = clamp_vector(dx, dy);
            // Input en ejes de pantalla (y abajo) → NDC de OpenGL (y arriba).
            let (step_x, step_y) = ndc_delta(mx, my, MOVE_SPEED, dt);
            offset.0 = (offset.0 + step_x).clamp(-0.75, 0.75);
            offset.1 = (offset.1 + step_y).clamp(-0.75, 0.75);

            if let Some(scene) = stress.as_ref() {
                let aspect = WIDTH as f32 / HEIGHT as f32;
                let projection = perspective_gl(60f32.to_radians(), aspect, 0.1, 50.0);
                let view = Mat4::from_translation(Vec3::new(0.0, 0.0, -4.8));
                let model = Mat4::from_rotation_x(0.35) * Mat4::from_rotation_y(elapsed * 0.4);
                let mvp = projection * view * model;
                unsafe {
                    gl.clear_color(0.06, 0.07, 0.10, 1.0);
                    gl.clear(glow::COLOR_BUFFER_BIT | glow::DEPTH_BUFFER_BIT);
                    gl.enable(glow::DEPTH_TEST);
                    gl.use_program(Some(scene.program));
                    gl.uniform_matrix_4_f32_slice(
                        scene.u_mvp.as_ref(),
                        false,
                        &mvp.to_cols_array(),
                    );
                    gl.bind_vertex_array(Some(scene.vao));
                    for draw in 0..scene.draws {
                        let first = draw * scene.vertices_per_draw;
                        let count = scene.vertices_per_draw.min(scene.vertex_count - first);
                        if count > 0 {
                            gl.draw_arrays(glow::TRIANGLES, first, count);
                        }
                    }
                    gl.bind_vertex_array(None);
                    gl.use_program(None);
                }
            } else {
                unsafe {
                    gl.clear_color(0.06, 0.07, 0.10, 1.0);
                    gl.clear(glow::COLOR_BUFFER_BIT);
                    gl.use_program(Some(program));
                    gl.uniform_1_f32(u_time.as_ref(), elapsed);
                    gl.uniform_2_f32(u_offset.as_ref(), offset.0, offset.1);
                    gl.bind_vertex_array(Some(vao));
                    gl.draw_arrays(glow::TRIANGLES, 0, 3);
                    gl.bind_vertex_array(None);
                    gl.use_program(None);
                }
            }
            window.gl_swap_window();

            if let Some(target) = target_frame {
                let spent = frame_start.elapsed().as_secs_f32();
                if spent < target {
                    std::thread::sleep(std::time::Duration::from_secs_f32(target - spent));
                }
            }

            frames += 1;
            fps_frames += 1;
            fps_window += dt;
            if fps_window >= 5.0 {
                println!("FPS={:.1} frames={frames}", fps_frames as f32 / fps_window);
                fps_window = 0.0;
                fps_frames = 0;
            }
            if let Some(limit) = probe_secs {
                if elapsed >= limit {
                    println!(
                        "PROBE_OK secs={elapsed:.1} avg_fps={:.1} frames={frames}",
                        frames as f32 / elapsed.max(0.001)
                    );
                    quit = true;
                }
            }

            save_timer += dt;
            if save_timer >= SAVE_EVERY_SECS {
                save_timer = 0.0;
                if save.is_dirty() {
                    if let Err(err) = save.flush() {
                        eprintln!("aviso: no se pudo guardar: {err}");
                    }
                }
            }
        }

        if let Err(err) = save.flush() {
            eprintln!("aviso: no se pudo guardar al salir: {err}");
        }
        unsafe {
            if let Some(scene) = stress {
                gl.delete_buffer(scene.vbo);
                gl.delete_vertex_array(scene.vao);
                gl.delete_program(scene.program);
            }
            gl.delete_buffer(vbo);
            gl.delete_vertex_array(vao);
            gl.delete_program(program);
        }
        Ok(())
    }

    fn make_beep(rate: u32) -> Vec<i16> {
        let frames = (rate / 12).max(1) as usize; // ~83 ms
        let mut samples = Vec::with_capacity(frames);
        for i in 0..frames {
            let t = i as f32 / rate as f32;
            let env = 1.0 - (i as f32 / frames as f32);
            let value = (2.0 * std::f32::consts::PI * 880.0 * t).sin() * 0.35 * env;
            samples.push((value.clamp(-1.0, 1.0) * 32767.0) as i16);
        }
        samples
    }

    unsafe fn compile_shader(
        gl: &glow::Context,
        shader_type: u32,
        source: &str,
    ) -> Result<glow::Shader, String> {
        let shader = gl.create_shader(shader_type)?;
        gl.shader_source(shader, source);
        gl.compile_shader(shader);
        if !gl.get_shader_compile_status(shader) {
            let log = gl.get_shader_info_log(shader);
            gl.delete_shader(shader);
            return Err(format!("shader no compila: {log}"));
        }
        Ok(shader)
    }

    unsafe fn link_program(
        gl: &glow::Context,
        vs_source: &str,
        fs_source: &str,
    ) -> Result<glow::Program, String> {
        let vs = compile_shader(gl, glow::VERTEX_SHADER, vs_source)?;
        let fs = match compile_shader(gl, glow::FRAGMENT_SHADER, fs_source) {
            Ok(fs) => fs,
            Err(err) => {
                gl.delete_shader(vs);
                return Err(err);
            }
        };
        let program = gl.create_program()?;
        gl.attach_shader(program, vs);
        gl.attach_shader(program, fs);
        gl.link_program(program);
        let linked = gl.get_program_link_status(program);
        let log = if linked {
            String::new()
        } else {
            gl.get_program_info_log(program)
        };
        gl.detach_shader(program, vs);
        gl.detach_shader(program, fs);
        gl.delete_shader(vs);
        gl.delete_shader(fs);
        if !linked {
            gl.delete_program(program);
            return Err(format!("programa GL no enlaza: {log}"));
        }
        Ok(program)
    }
}
