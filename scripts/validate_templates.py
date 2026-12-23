#!/usr/bin/env python3
"""Valida las plantillas de juego de templates/ sin necesitar la consola.

Comprueba:
- port.json parseable y con esquema PortMaster v2 coherente.
- items del manifiesto existen en la carpeta de la plantilla.
- arch solo aarch64; runtime permitido (null o frt_3.6); rtr booleano.
- lanzadores .sh, .gptk y .lua sin CRLF; .sh empiezan por #!/bin/bash.
- lanzadores referencian GAMEDIR y pm_finish.

Uso: python scripts/validate_templates.py [ruta_raiz]
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

TEXT_SUFFIXES = {".sh", ".gptk", ".lua", ".gd", ".godot", ".tscn", ".toml", ".rs", ".json", ".md"}
ALLOWED_RUNTIMES = {None, "frt_3.6"}
REQUIRED_ATTR = {
    "title",
    "porter",
    "desc",
    "inst",
    "genres",
    "image",
    "rtr",
    "exp",
    "runtime",
    "reqs",
    "arch",
}


def check_template(template_dir: Path) -> list[str]:
    errors: list[str] = []
    port_file = template_dir / "port.json"
    if not port_file.is_file():
        return [f"{template_dir}: falta port.json"]

    try:
        manifest = json.loads(port_file.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        return [f"{port_file}: JSON inválido: {exc}"]

    if manifest.get("version") != 2:
        errors.append(f"{port_file}: version debe ser 2")
    name = manifest.get("name")
    if not isinstance(name, str) or not name.endswith(".zip"):
        errors.append(f"{port_file}: name debe terminar en .zip")

    items = manifest.get("items")
    if not isinstance(items, list) or not items:
        errors.append(f"{port_file}: items debe ser lista no vacía")
        items = []
    for item in items:
        if not isinstance(item, str) or "/" in item or "\\" in item or ".." in item:
            errors.append(f"{port_file}: item inválido {item!r}")
            continue
        if not (template_dir / item).exists():
            errors.append(f"{port_file}: item no existe: {item}")

    attr = manifest.get("attr")
    if not isinstance(attr, dict):
        errors.append(f"{port_file}: falta attr")
        return errors
    missing = sorted(REQUIRED_ATTR - set(attr))
    if missing:
        errors.append(f"{port_file}: faltan campos attr: {', '.join(missing)}")
    if attr.get("arch") != ["aarch64"]:
        errors.append(f"{port_file}: arch debe ser ['aarch64']")
    if attr.get("runtime") not in ALLOWED_RUNTIMES:
        errors.append(f"{port_file}: runtime no permitido: {attr.get('runtime')!r}")
    if not isinstance(attr.get("rtr"), bool) or not isinstance(attr.get("exp"), bool):
        errors.append(f"{port_file}: rtr/exp deben ser booleanos")
    if not isinstance(attr.get("porter"), list) or not attr.get("porter"):
        errors.append(f"{port_file}: porter debe ser lista no vacía")

    launchers = [template_dir / item for item in items if isinstance(item, str) and item.endswith(".sh")]
    if not launchers:
        errors.append(f"{template_dir}: no hay lanzador .sh en items")
    for launcher in launchers:
        text = launcher.read_text(encoding="utf-8", errors="replace")
        if not text.startswith("#!/bin/bash\n"):
            errors.append(f"{launcher}: debe empezar por '#!/bin/bash'")
        for needle in ("GAMEDIR=", "pm_finish", "control.txt"):
            if needle not in text:
                errors.append(f"{launcher}: falta {needle}")

    for path in sorted(template_dir.rglob("*")):
        if not path.is_file() or "target" in path.parts:
            continue
        if path.suffix.lower() not in TEXT_SUFFIXES and path.name not in {"Cargo.lock", ".gitignore"}:
            continue
        raw = path.read_bytes()
        if b"\r\n" in raw:
            errors.append(f"{path}: contiene CRLF (usar LF)")
        if raw and not raw.endswith(b"\n"):
            errors.append(f"{path}: no termina en salto de línea")
        try:
            raw.decode("utf-8")
        except UnicodeDecodeError:
            errors.append(f"{path}: no es UTF-8 válido")
    return errors


def main(argv: list[str]) -> int:
    root = Path(argv[1]) if len(argv) > 1 else Path(__file__).resolve().parents[1]
    templates_root = root / "templates"
    if not templates_root.is_dir():
        print(f"error: no existe {templates_root}", file=sys.stderr)
        return 2
    dirs = sorted(p for p in templates_root.iterdir() if p.is_dir())
    games_root = root / "games"
    if games_root.is_dir():
        dirs.extend(sorted(p for p in games_root.iterdir() if p.is_dir()))
    if not dirs:
        print("error: no hay plantillas en templates/ ni juegos en games/", file=sys.stderr)
        return 2
    errors: list[str] = []
    for template_dir in dirs:
        errors.extend(check_template(template_dir))
    if errors:
        for error in errors:
            print(f"FAIL: {error}", file=sys.stderr)
        return 1
    print(f"OK: {len(dirs)} manifiestos válidos ({', '.join(d.name for d in dirs)})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
