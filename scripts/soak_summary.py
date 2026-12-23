#!/usr/bin/env python3
"""Resume un CSV de r36s-soak.sh y evalúa presupuestos de la R36S.

Uso:
    python scripts/soak_summary.py soak.csv
    python scripts/soak_summary.py soak.csv --max-temp 82 --alarm-temp 82 \
        --max-rss-mb 256 --max-current 1.2 --max-cpu-cores 2.5

Presupuesto térmico revisado en F3 y confirmado el 2026-12-23: techo operativo
SoC máximo 82 °C (margen de 3 °C sobre el segundo trip pasivo del kernel en
85 °C y 33 °C sobre el crítico en 115 °C). El objetivo inicial de 70/75 °C
resultó inalcanzable en carga real sostenida para una consola pasiva sin
ventilador; el techo intermedio de 80 °C se subió a 82 °C tras los soaks en
descarga de S2 UI (máx 81.5 °C) y S3 PS1-style (máx 80.8 °C).

Códigos de salida: 0 = todo dentro de presupuesto, 1 = violaciones, 2 = CSV sin
muestras válidas o ilegible.
"""

from __future__ import annotations

import argparse
import csv
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable

COLUMNS = (
    "timestamp",
    "elapsed_s",
    "pid",
    "cpu_pct",
    "rss_kb",
    "mem_available_kb",
    "soc_c",
    "gpu_c",
    "current_a",
    "voltage_v",
)


@dataclass(frozen=True)
class Budgets:
    max_temp_c: float = 82.0
    alarm_temp_c: float = 82.0
    max_rss_mb: float = 256.0
    max_current_a: float = 1.2
    max_cpu_cores: float = 2.5


@dataclass(frozen=True)
class Stats:
    count: int
    minimum: float
    average: float
    maximum: float
    p95: float


def _to_float(value: object) -> float | None:
    if value is None:
        return None
    text = str(value).strip()
    if not text:
        return None
    try:
        number = float(text)
    except ValueError:
        return None
    if number != number or number in (float("inf"), float("-inf")):
        return None
    return number


def _stats(values: list[float]) -> Stats | None:
    if not values:
        return None
    ordered = sorted(values)
    # Percentil 95 por rango más cercano (sin dependencias externas).
    index = min(len(ordered) - 1, max(0, int(round(0.95 * (len(ordered) - 1)))))
    return Stats(
        count=len(ordered),
        minimum=ordered[0],
        average=sum(ordered) / len(ordered),
        maximum=ordered[-1],
        p95=ordered[index],
    )


def load_rows(path: Path) -> tuple[list[dict[str, str]], int, int]:
    """Devuelve (filas, filas_muertas, filas_lowbat). Lanza OSError/ValueError si es inválido."""
    with path.open("r", encoding="utf-8", newline="") as handle:
        reader = csv.DictReader(handle)
        if reader.fieldnames is None:
            raise ValueError("CSV vacío o sin cabecera")
        missing = [c for c in COLUMNS if c not in reader.fieldnames]
        if missing:
            raise ValueError("faltan columnas: " + ", ".join(missing))
        rows: list[dict[str, str]] = []
        dead = 0
        lowbat = 0
        for row in reader:
            pid = (row.get("pid") or "").strip()
            if pid == "dead":
                dead += 1
                continue
            if pid == "lowbat":
                lowbat += 1
                continue
            rows.append(row)
    return rows, dead, lowbat


def summarize(rows: Iterable[dict[str, str]]) -> dict[str, Stats | None]:
    cpu_cores: list[float] = []
    rss_mb: list[float] = []
    soc: list[float] = []
    gpu: list[float] = []
    current: list[float] = []
    mem_mb: list[float] = []
    elapsed: list[float] = []
    for row in rows:
        value = _to_float(row.get("cpu_pct"))
        if value is not None:
            cpu_cores.append(value / 100.0)
        value = _to_float(row.get("rss_kb"))
        if value is not None:
            rss_mb.append(value / 1024.0)
        value = _to_float(row.get("mem_available_kb"))
        if value is not None:
            mem_mb.append(value / 1024.0)
        value = _to_float(row.get("elapsed_s"))
        if value is not None:
            elapsed.append(value)
        for column, target in (("soc_c", soc), ("gpu_c", gpu), ("current_a", current)):
            value = _to_float(row.get(column))
            if value is not None:
                target.append(value)
    return {
        "cpu_cores": _stats(cpu_cores),
        "rss_mb": _stats(rss_mb),
        "mem_available_mb": _stats(mem_mb),
        "soc_c": _stats(soc),
        "gpu_c": _stats(gpu),
        "current_a": _stats(current),
        "elapsed_s": _stats(elapsed),
    }


def integrate_energy(rows: Iterable[dict[str, str]]) -> tuple[float, float]:
    """Integra carga (Ah) y energía (Wh) por trapecio sobre las muestras.

    - Solo tramos consecutivos con elapsed_s y current_a válidos.
    - Ignora huecos de más de 3600 s entre muestras (no extrapola).
    - La corriente del CSV de soak es absoluta (descarga); para capacidad de
      batería usar un CSV tomado en descarga.
    """
    charge_ah = 0.0
    energy_wh = 0.0
    prev: tuple[float, float, float | None] | None = None
    for row in rows:
        t = _to_float(row.get("elapsed_s"))
        current = _to_float(row.get("current_a"))
        voltage = _to_float(row.get("voltage_v"))
        if t is None or current is None:
            prev = None
            continue
        if prev is not None:
            t0, i0, v0 = prev
            dt = t - t0
            if 0.0 < dt <= 3600.0:
                charge_ah += (i0 + current) * 0.5 * dt / 3600.0
                if v0 is not None and voltage is not None:
                    energy_wh += ((i0 * v0) + (current * voltage)) * 0.5 * dt / 3600.0
        prev = (t, current, voltage)
    return charge_ah, energy_wh


def check_budgets(summary: dict[str, Stats | None], budgets: Budgets) -> list[str]:
    violations: list[str] = []
    soc = summary.get("soc_c")
    if soc is not None and soc.maximum > budgets.max_temp_c:
        if soc.maximum > budgets.alarm_temp_c:
            violations.append(f"SoC max {soc.maximum:.1f} C supera ALARMA ({budgets.alarm_temp_c:.0f} C)")
        else:
            violations.append(f"SoC max {soc.maximum:.1f} C supera objetivo ({budgets.max_temp_c:.0f} C)")
    rss = summary.get("rss_mb")
    if rss is not None and rss.maximum > budgets.max_rss_mb:
        violations.append(f"RSS max {rss.maximum:.1f} MB > {budgets.max_rss_mb:.0f} MB")
    current = summary.get("current_a")
    if current is not None and current.average > budgets.max_current_a:
        violations.append(f"corriente media {current.average:.3f} A > {budgets.max_current_a:.2f} A")
    cpu = summary.get("cpu_cores")
    if cpu is not None and cpu.average > budgets.max_cpu_cores:
        violations.append(f"CPU media {cpu.average:.2f} nucleos > {budgets.max_cpu_cores:.2f}")
    return violations


def _fmt(stats: Stats | None, unit: str) -> str:
    if stats is None:
        return "n/a"
    return f"min {stats.minimum:.2f} / avg {stats.average:.2f} / p95 {stats.p95:.2f} / max {stats.maximum:.2f} {unit}"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Resumen y presupuesto de un soak R36S")
    parser.add_argument("csv", type=Path, help="CSV generado por scripts/r36s-soak.sh")
    parser.add_argument("--max-temp", type=float, default=82.0, help="techo SoC max en C (def. 82)")
    parser.add_argument("--alarm-temp", type=float, default=82.0, help="alarma SoC max en C (def. 82)")
    parser.add_argument("--max-rss-mb", type=float, default=256.0, help="RSS máximo en MB (def. 256)")
    parser.add_argument("--max-current", type=float, default=1.2, help="corriente media máxima en A (def. 1.2)")
    parser.add_argument("--max-cpu-cores", type=float, default=2.5, help="CPU media máxima en núcleos (def. 2.5)")
    args = parser.parse_args(argv)

    if args.max_temp > args.alarm_temp:
        parser.error("--max-temp no puede ser mayor que --alarm-temp")

    try:
        rows, dead, lowbat = load_rows(args.csv)
    except (OSError, ValueError, csv.Error) as exc:
        print(f"error: no se pudo leer {args.csv}: {exc}", file=sys.stderr)
        return 2

    summary = summarize(rows)
    if not rows or summary["elapsed_s"] is None:
        print("error: CSV sin muestras válidas", file=sys.stderr)
        return 2

    print(f"fichero: {args.csv}")
    print(
        f"muestras: {len(rows)} validas, {dead} muertas, {lowbat} lowbat, "
        f"duracion {summary['elapsed_s'].maximum:.0f} s"
    )
    print(f"CPU:    {_fmt(summary['cpu_cores'], 'nucleos')}")
    print(f"RSS:    {_fmt(summary['rss_mb'], 'MB')}")
    print(f"MemLib: {_fmt(summary['mem_available_mb'], 'MB')}")
    print(f"SoC:    {_fmt(summary['soc_c'], 'C')}")
    print(f"GPU:    {_fmt(summary['gpu_c'], 'C')}")
    print(f"Bateria:{_fmt(summary['current_a'], 'A')}")
    charge_ah, energy_wh = integrate_energy(rows)
    print(f"Energia: {charge_ah:.3f} Ah / {energy_wh:.2f} Wh")

    budgets = Budgets(
        max_temp_c=args.max_temp,
        alarm_temp_c=args.alarm_temp,
        max_rss_mb=args.max_rss_mb,
        max_current_a=args.max_current,
        max_cpu_cores=args.max_cpu_cores,
    )
    violations = check_budgets(summary, budgets)
    if dead:
        violations.append(f"{dead} muestras con proceso muerto")
    if lowbat:
        violations.append(f"{lowbat} corte(s) por baja tension de bateria (guardia <3.3 V)")
    if violations:
        print("VIOLACIONES:")
        for item in violations:
            print(f"  - {item}")
        return 1
    print("OK: dentro de presupuesto")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
