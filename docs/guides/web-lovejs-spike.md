# Spike web S1 — Vania Slice con love.js 11.5

- **Fecha**: 2026-12-23.
- **Objetivo**: comprobar si un juego S1 LÖVE (Vania Slice) puede ejecutarse en navegador con love.js 11.5 sin reescribir código, qué renderer/entrada expone y qué límites aparecen.
- **Resultado**: ✅ **funciona** para el vertical slice: 60 fps, 2 salas, autoplay completo hasta la meta en 10.44 s, guardado en FS virtual (`/home/web_user/love/vaniaslice`). Evidencia: `docs/guides/web-lovejs-vania.png`.

## Material

- **love.js 11.5 de 2dengine** (`https://github.com/2dengine/love.js`, rama `main`, descargado 2026-12-23): `player.js`, `style.css`, `lua/normalize1.lua`, `lua/normalize2.lua`, `11.5/love.js` (451,705 B), `11.5/love.wasm` (4,720,510 B), `11.5/license.txt`. Corre `.love` directo, **sin node.js ni build Emscripten propio**. Licencias: love.js MIT, LÖVE zlib.
- **Juego**: `games/castlevania-slice/vaniaslice/gamedata` empaquetado como `vaniaslice.love` (13,670 B; `conf.lua`, `main.lua`, `src/*.lua` en la raíz del zip). No necesitó cambios de código: solo flags `--probe`, `--probe-secs N`, `--autoplay` añadidos al juego para automatizar en web (no hay variables de entorno).

## Montaje

1. Servir la carpeta de love.js + `vaniaslice.love` + página `vaniaslice.html` por HTTP con cabeceras:
   ```
   Cross-Origin-Opener-Policy: same-origin
   Cross-Origin-Embedder-Policy: require-corp
   Content-Security-Policy: script-src 'self' 'unsafe-eval' 'wasm-unsafe-eval';
   ```
2. La página carga `capture.js` (intercepta `console.*`/errores y los vuelca a `<pre id="game-logs">`) y después:
   ```html
   <script src="player.js?g=vaniaslice.love&v=11.5&n=1&arg=%5B%22--probe%22%2C%22--probe-secs%22%2C%2212%22%2C%22--autoplay%22%5D"></script>
   ```
   (`arg` es JSON URL-encoded; `n=1` desactiva la caché IndexedDB para desarrollo.)
3. Automatización: Chrome 160 headless (`--headless=new --remote-debugging-port=9333 --enable-webgl --ignore-gpu-blocklist --enable-unsafe-swiftshader --use-angle=swiftshader --autoplay-policy=no-user-gesture-required`) controlado por CDP con Node 26 (WebSocket nativo). Se navega, se esperan 22 s reales (el `--virtual-time-budget` de Chrome no sirve con IndexedDB/fetch asíncronos), se lee `game-logs` por `Runtime.evaluate` y se captura screenshot.

## Resultado observado (Chrome 160 headless, WebGL por SwiftShader software)

```
renderer=OpenGL ES 2.0 (WebGL 1.0 (OpenGL ES 2.0 Chromium)) | WebKit | WebKit WebGL
window=624x329 vsync=1
canvas=320x240 scale=1 offset=152,44
joystick_count=0
input_mode=keyboard
room=entrance entities=4
autoplay=true
save_dir=/home/web_user/love/vaniaslice
fps=60
lua_mem_kb=626
state=goal kills=0 deaths=0
hp=11 room=chapel entities=4
screenshot_ok=true err=nil
```

- El navegador sí tenía WebGL 2.0 (`WebGL 2.0 (OpenGL ES 3.0 Chromium)`), pero **love.js 11.5 expone OpenGL ES 2.0 sobre WebGL 1.0**. Nuestro juego (dibujo 2D, sin shaders propios) es compatible; juegos con shaders GLES3 tendrían que adaptarse o quedarse en GLES2.
- Resolución: ventana headless 624×329 → `scale=1` centrado; el canvas es 320×240. En ventana de escritorio ≥640×480 saldría ×2.
- 60 fps con render software (SwiftShader) en el slice; sin LuaJIT (love.js no lo usa), así que la lógica Lua es más lenta que en nativo. No medido con carga densa.
- Sin mando en headless (`joystick_count=0`, keyboard); la API de gamepad del navegador no se probó.
- Audio: sin errores de inicialización, pero love.js requiere **gesto del usuario** para desbloquear audio/fullscreen; no verificable en autoplay headless.
- Solo warnings de `ReadPixels`/GPU stall al capturar screenshot.

## Límites / pendientes antes de prometer web en un juego S1

1. **Audio real tras clic/tap** (política de autoplay) y fullscreen tras gesto.
2. **Gamepad API** en Chrome/Edge/Firefox y mandos reales (Xbox/PS); teclado ya funciona.
3. **Táctil/móvil**: Safari iOS, Chrome Android; rendimiento y memoria (love.js sin LuaJIT + WebGL1).
4. **Carga densa**: probar escena tipo acción/roguelike (muchos sprites/proyectiles/partículas) en GPU real; el spike fue un slice 2D ligero a 60 fps fijos con render software.
5. Empaquetado/headers de producción (COOP/COEP/CSP) y caché IndexedDB (`n=1` solo desarrollo).

## Conclusión

- **S1 + love.js 11.5 es una vía web real y baratísima** para juegos 2D ligeros/medios: mismo `.love`, sin reescribir. Para el **roguelike de acción Dead Cells-like** (web no obligatoria para ese título) la web queda como *stretch* a validar con su escena densa, no como compromiso; para títulos web-first del catálogo, S1 entra como candidato si el slice pasa en móvil/GPU real, y Godot 4 (F4) sigue como alternativa no bloqueante.
- S2/Godot 3.6 ya exporta HTML5 por sí mismo (opción natural para juegos web de UI/turnos). S3 necesitaría Emscripten/WebGL2.
