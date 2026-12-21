//! Núcleo portable de la plantilla nativa R36S (stack S3).
//!
//! Este crate compila sin SDL2 ni OpenGL: `cargo test --lib --no-default-features`
//! valida la lógica pura (input y guardado) en cualquier máquina. La ventana y el
//! render viven en `main.rs` bajo la feature `window` (activa por defecto).

pub mod input;
pub mod save;
