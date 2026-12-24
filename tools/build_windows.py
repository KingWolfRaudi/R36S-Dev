# -*- coding: utf-8 -*-
"""Empaqueta Counter Souls como ejecutable Windows autocontenido (LOVE 11.5).

Genera:
  dist/counter-souls.love               archivo .love (zip del gamedata)
  dist/counter-souls-win64/Counter Souls.exe   love.exe fusionado con el .love
  dist/counter-souls-win64/*.dll        runtime LOVE necesario
  dist/counter-souls-win64/CONTROLES.md / LORE.md / LEEME.txt
  dist/counter-souls-win64.zip          carpeta comprimida para copiar a otro PC

Uso: python tools/build_windows.py [--love-dir RUTA]
Requisitos: runtime oficial LOVE 11.5 Windows (por defecto D:\\tools\\love-11.5-win64).
"""
import argparse
import pathlib
import shutil
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
GAME_DIR = ROOT / "games" / "counter-souls"
GAMEDATA = GAME_DIR / "countersouls" / "gamedata"
DIST = ROOT / "dist"
OUT_DIR = DIST / "counter-souls-win64"
LOVE_FILE = DIST / "counter-souls.love"
ZIP_FILE = DIST / "counter-souls-win64.zip"
DEFAULT_LOVE_DIR = pathlib.Path(r"D:\tools\love-11.5-win64")
REQUIRED_DLLS = ["love.dll", "lua51.dll", "mpg123.dll", "OpenAL32.dll", "SDL2.dll", "msvcp120.dll", "msvcr120.dll"]


def build_love():
    if not (GAMEDATA / "main.lua").is_file():
        raise SystemExit(f"error: no existe {GAMEDATA / 'main.lua'}")
    DIST.mkdir(parents=True, exist_ok=True)
    if LOVE_FILE.exists():
        LOVE_FILE.unlink()
    files = []
    for path in sorted(GAMEDATA.rglob("*")):
        if path.is_file():
            rel = path.relative_to(GAMEDATA).as_posix()
            if rel.startswith("conf/") or rel in ("save.txt", "probe.txt", "probe.png"):
                continue
            files.append((path, rel))
    with zipfile.ZipFile(LOVE_FILE, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for path, rel in files:
            zf.write(path, rel)
    return files


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--love-dir", default=str(DEFAULT_LOVE_DIR))
    args = ap.parse_args(argv)
    love_dir = pathlib.Path(args.love_dir)
    love_exe = love_dir / "love.exe"
    if not love_exe.is_file():
        raise SystemExit(f"error: no existe {love_exe}; indica --love-dir")
    for dll in REQUIRED_DLLS:
        if not (love_dir / dll).is_file():
            raise SystemExit(f"error: falta {dll} en {love_dir}")

    files = build_love()
    if OUT_DIR.exists():
        shutil.rmtree(OUT_DIR)
    OUT_DIR.mkdir(parents=True)

    # Ejecutable fusionado: love.exe + archivo .love concatenado
    fused = OUT_DIR / "Counter Souls.exe"
    fused.write_bytes(love_exe.read_bytes() + LOVE_FILE.read_bytes())

    for dll in REQUIRED_DLLS:
        shutil.copy2(love_dir / dll, OUT_DIR / dll)
    for extra in ("license.txt", "readme.txt"):
        if (love_dir / extra).is_file():
            shutil.copy2(love_dir / extra, OUT_DIR / ("LOVE-" + extra))
    for doc in ("LEEME.txt", "CONTROLES.md", "LORE.md"):
        src = OUT_DIR.parent.parent / "games" / "counter-souls" / doc
        if src.is_file():
            shutil.copy2(src, OUT_DIR / doc)
    diagram = ROOT / "art" / "ui" / "controls_xbox.png"
    if diagram.is_file():
        shutil.copy2(diagram, OUT_DIR / "CONTROLES-mando.png")

    # Zip de distribucion de la carpeta
    if ZIP_FILE.exists():
        ZIP_FILE.unlink()
    with zipfile.ZipFile(ZIP_FILE, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for path in sorted(OUT_DIR.rglob("*")):
            if path.is_file():
                zf.write(path, path.relative_to(OUT_DIR.parent).as_posix())

    print(f"gamedata empaquetado: {len(files)} archivos -> {LOVE_FILE.relative_to(ROOT)} ({LOVE_FILE.stat().st_size} bytes)")
    print(f"ejecutable: {fused.relative_to(ROOT)} ({fused.stat().st_size} bytes)")
    for p in sorted(OUT_DIR.iterdir()):
        print(f"  {p.name:22s} {p.stat().st_size:>9d}")
    print(f"zip: {ZIP_FILE.relative_to(ROOT)} ({ZIP_FILE.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
