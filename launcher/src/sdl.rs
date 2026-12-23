//! Minimal SDL2 binding loaded at runtime with libloading.
//!
//! We only need a window + a streaming ARGB texture: the whole UI is drawn into
//! an in-memory framebuffer and uploaded in one SDL_UpdateTexture call.

use std::ffi::c_void;

use anyhow::{anyhow, Result};
use libloading::Library;

pub const W: usize = 640;
pub const H: usize = 480;

const SDL_INIT_VIDEO: u32 = 0x0000_0020;
const SDL_WINDOW_SHOWN: u32 = 0x0000_0004;
const SDL_WINDOWPOS_CENTERED: i32 = 0x2FFF_0000;
const SDL_RENDERER_ACCELERATED: u32 = 0x0000_0002;
const SDL_RENDERER_PRESENTVSYNC: u32 = 0x0000_0004;
const SDL_RENDERER_SOFTWARE: u32 = 0x0000_0001;
const SDL_PIXELFORMAT_ARGB8888: u32 = 0x1636_2004;
const SDL_TEXTUREACCESS_STREAMING: i32 = 1;

#[repr(C)]
struct SdlRect {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
}

type FnInit = unsafe extern "C" fn(u32) -> i32;
type FnQuit = unsafe extern "C" fn();
type FnCreateWindow = unsafe extern "C" fn(*const std::os::raw::c_char, i32, i32, i32, i32, u32) -> *mut c_void;
type FnDestroyWindow = unsafe extern "C" fn(*mut c_void);
type FnCreateRenderer = unsafe extern "C" fn(*mut c_void, i32, u32) -> *mut c_void;
type FnDestroyRenderer = unsafe extern "C" fn(*mut c_void);
type FnSetDrawColor = unsafe extern "C" fn(*mut c_void, u8, u8, u8, u8) -> i32;
type FnRenderClear = unsafe extern "C" fn(*mut c_void) -> i32;
type FnCreateTexture = unsafe extern "C" fn(*mut c_void, u32, i32, i32, i32) -> *mut c_void;
type FnUpdateTexture = unsafe extern "C" fn(*mut c_void, *const SdlRect, *const c_void, i32) -> i32;
type FnRenderCopy =
    unsafe extern "C" fn(*mut c_void, *mut c_void, *const SdlRect, *const SdlRect) -> i32;
type FnRenderPresent = unsafe extern "C" fn(*mut c_void);
type FnDestroyTexture = unsafe extern "C" fn(*mut c_void);
type FnPumpEvents = unsafe extern "C" fn();
type FnShowCursor = unsafe extern "C" fn(i32) -> i32;
type FnHideWindow = unsafe extern "C" fn(*mut c_void);
type FnShowWindow = unsafe extern "C" fn(*mut c_void);
type FnRaiseWindow = unsafe extern "C" fn(*mut c_void);
type FnGetError = unsafe extern "C" fn() -> *const std::os::raw::c_char;

pub struct Sdl {
    _lib: Library,
    quit: FnQuit,
    destroy_window: FnDestroyWindow,
    destroy_renderer: FnDestroyRenderer,
    destroy_texture: FnDestroyTexture,
    update_texture: FnUpdateTexture,
    render_copy: FnRenderCopy,
    render_present: FnRenderPresent,
    pump_events: FnPumpEvents,
    show_cursor: FnShowCursor,
    hide_window: FnHideWindow,
    show_window: FnShowWindow,
    raise_window: FnRaiseWindow,
    get_error: FnGetError,
    window: *mut c_void,
    renderer: *mut c_void,
    texture: *mut c_void,
    pub fb: Vec<u32>,
}

impl Sdl {
    pub fn new(title: &str) -> Result<Self> {
        unsafe {
            let lib = Library::new("libSDL2-2.0.so.0")
                .or_else(|_| Library::new("libSDL2-2.0.so"))
                .map_err(|e| anyhow!("cannot load libSDL2: {e}"))?;

            macro_rules! sym {
                ($name:literal, $ty:ty) => {{
                    let s: libloading::Symbol<$ty> = lib
                        .get(concat!($name, "\0").as_bytes())
                        .map_err(|e| anyhow!("missing SDL symbol {}: {e}", $name))?;
                    *s
                }};
            }

            let init: FnInit = sym!("SDL_Init", FnInit);
            let quit: FnQuit = sym!("SDL_Quit", FnQuit);
            let create_window = sym!("SDL_CreateWindow", FnCreateWindow);
            let destroy_window = sym!("SDL_DestroyWindow", FnDestroyWindow);
            let create_renderer = sym!("SDL_CreateRenderer", FnCreateRenderer);
            let destroy_renderer = sym!("SDL_DestroyRenderer", FnDestroyRenderer);
            let set_draw_color = sym!("SDL_SetRenderDrawColor", FnSetDrawColor);
            let render_clear = sym!("SDL_RenderClear", FnRenderClear);
            let create_texture = sym!("SDL_CreateTexture", FnCreateTexture);
            let update_texture = sym!("SDL_UpdateTexture", FnUpdateTexture);
            let render_copy = sym!("SDL_RenderCopy", FnRenderCopy);
            let render_present = sym!("SDL_RenderPresent", FnRenderPresent);
            let destroy_texture = sym!("SDL_DestroyTexture", FnDestroyTexture);
            let pump_events = sym!("SDL_PumpEvents", FnPumpEvents);
            let show_cursor = sym!("SDL_ShowCursor", FnShowCursor);
            let hide_window = sym!("SDL_HideWindow", FnHideWindow);
            let show_window = sym!("SDL_ShowWindow", FnShowWindow);
            let raise_window = sym!("SDL_RaiseWindow", FnRaiseWindow);
            let get_error = sym!("SDL_GetError", FnGetError);

            let err = |what: &str| {
                let e = std::ffi::CStr::from_ptr((get_error)())
                    .to_string_lossy()
                    .into_owned();
                anyhow!("{what}: {e}")
            };

            if init(SDL_INIT_VIDEO) != 0 {
                return Err(err("SDL_Init(SDL_INIT_VIDEO) failed"));
            }

            let mut ctitle = title.as_bytes().to_vec();
            ctitle.push(0);
            let window = create_window(
                ctitle.as_ptr() as *const std::os::raw::c_char,
                SDL_WINDOWPOS_CENTERED,
                SDL_WINDOWPOS_CENTERED,
                W as i32,
                H as i32,
                SDL_WINDOW_SHOWN,
            );
            if window.is_null() {
                quit();
                return Err(err("SDL_CreateWindow failed"));
            }

            let mut renderer =
                create_renderer(window, -1, SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC);
            if renderer.is_null() {
                renderer = create_renderer(window, -1, SDL_RENDERER_SOFTWARE);
            }
            if renderer.is_null() {
                destroy_window(window);
                quit();
                return Err(err("SDL_CreateRenderer failed"));
            }

            let texture = create_texture(
                renderer,
                SDL_PIXELFORMAT_ARGB8888,
                SDL_TEXTUREACCESS_STREAMING,
                W as i32,
                H as i32,
            );
            if texture.is_null() {
                destroy_renderer(renderer);
                destroy_window(window);
                quit();
                return Err(err("SDL_CreateTexture failed"));
            }

            set_draw_color(renderer, 0, 0, 0, 255);
            render_clear(renderer);
            render_present(renderer);
            show_cursor(0);

            Ok(Self {
                _lib: lib,
                quit,
                destroy_window,
                destroy_renderer,
                destroy_texture,
                update_texture,
                render_copy,
                render_present,
                pump_events,
                show_cursor,
                hide_window,
                show_window,
                raise_window,
                get_error,
                window,
                renderer,
                texture,
                fb: vec![0xFF0D1117; W * H],
            })
        }
    }

    pub unsafe fn error_string(&self) -> String {
        let p = (self.get_error)();
        if p.is_null() {
            return String::new();
        }
        std::ffi::CStr::from_ptr(p).to_string_lossy().into_owned()
    }

    /// Hide or show the launcher window. Hiding it while a game runs lets the
    /// game own the screen and compositor focus; showing it again asks KWin to
    /// raise/focus the launcher on return.
    pub fn set_visible(&mut self, visible: bool) {
        unsafe {
            if visible {
                (self.show_window)(self.window);
                (self.raise_window)(self.window);
            } else {
                (self.hide_window)(self.window);
            }
        }
    }

    pub fn present(&mut self) -> Result<()> {
        unsafe {
            (self.pump_events)();
            let rc = (self.update_texture)(
                self.texture,
                std::ptr::null(),
                self.fb.as_ptr() as *const c_void,
                (W * 4) as i32,
            );
            if rc != 0 {
                return Err(anyhow!("SDL_UpdateTexture failed: {}", self.error_string()));
            }
            (self.render_copy)(
                self.renderer,
                self.texture,
                std::ptr::null(),
                std::ptr::null(),
            );
            (self.render_present)(self.renderer);
        }
        Ok(())
    }
}

impl Drop for Sdl {
    fn drop(&mut self) {
        unsafe {
            (self.show_cursor)(1);
            (self.destroy_texture)(self.texture);
            (self.destroy_renderer)(self.renderer);
            (self.destroy_window)(self.window);
            (self.quit)();
        }
    }
}
