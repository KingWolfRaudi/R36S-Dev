"""Tests de scripts/soak_summary.py (stdlib unittest)."""

from __future__ import annotations

import csv
import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import soak_summary  # noqa: E402

HEADER = list(soak_summary.COLUMNS)


def run_main(args: list[str]) -> int:
    """Ejecuta main silenciando stdout/stderr para no ensuciar unittest."""
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        return soak_summary.main(args)


def write_csv(rows: list[dict[str, str]]) -> Path:
    handle = tempfile.NamedTemporaryFile("w", suffix=".csv", delete=False, newline="", encoding="utf-8")
    with handle:
        writer = csv.DictWriter(handle, fieldnames=HEADER)
        writer.writeheader()
        writer.writerows(rows)
    return Path(handle.name)


def row(elapsed: int, cpu_pct: str = "100", rss_kb: str = "102400", soc: str = "60.0", current: str = "0.800") -> dict[str, str]:
    return {
        "timestamp": f"2026-12-21T00:00:{elapsed:02d}",
        "elapsed_s": str(elapsed),
        "pid": "1234",
        "cpu_pct": cpu_pct,
        "rss_kb": rss_kb,
        "mem_available_kb": "512000",
        "soc_c": soc,
        "gpu_c": soc,
        "current_a": current,
        "voltage_v": "3.800",
    }


class SoakSummaryTests(unittest.TestCase):
    def setUp(self) -> None:
        self.paths: list[Path] = []

    def tearDown(self) -> None:
        for path in self.paths:
            path.unlink(missing_ok=True)

    def _write(self, rows: list[dict[str, str]]) -> Path:
        path = write_csv(rows)
        self.paths.append(path)
        return path

    def test_presupuesto_ok(self) -> None:
        path = self._write([row(0), row(5), row(10)])
        self.assertEqual(run_main([str(path)]), 0)

    def test_integra_energia_por_trapecio(self) -> None:
        rows = [
            {"elapsed_s": "0", "current_a": "1.0", "voltage_v": "4.0"},
            {"elapsed_s": "1800", "current_a": "1.0", "voltage_v": "4.0"},
            {"elapsed_s": "3600", "current_a": "1.0", "voltage_v": "3.6"},
        ]
        ah, wh = soak_summary.integrate_energy(rows)
        self.assertAlmostEqual(ah, 1.0, places=6)
        self.assertAlmostEqual(wh, 3.9, places=6)

    def test_integra_energia_ignora_huecos_y_celdas_invalidas(self) -> None:
        rows = [
            {"elapsed_s": "0", "current_a": "1.0", "voltage_v": "4.0"},
            {"elapsed_s": "10", "current_a": "", "voltage_v": "4.0"},
            {"elapsed_s": "20", "current_a": "1.0", "voltage_v": "4.0"},
            {"elapsed_s": "20", "current_a": "1.0", "voltage_v": "4.0"},
            {"elapsed_s": "9000", "current_a": "1.0", "voltage_v": "4.0"},
        ]
        ah, wh = soak_summary.integrate_energy(rows)
        self.assertEqual((ah, wh), (0.0, 0.0))

    def test_techo_termico_f3(self) -> None:
        # Techo operativo F3 (revisado 2026-12-23): max 82 C (alarma >82 C).
        path = self._write([row(0, soc="60.0"), row(5, soc="82.5")])
        self.assertEqual(run_main([str(path)]), 1)
        path = self._write([row(0, soc="60.0"), row(5, soc="81.9")])
        self.assertEqual(run_main([str(path)]), 0)

    def test_umbrales_personalizables(self) -> None:
        path = self._write([row(0, soc="71.0")])
        self.assertEqual(run_main([str(path), "--max-temp", "70", "--alarm-temp", "75"]), 1)
        self.assertEqual(run_main([str(path), "--max-temp", "82", "--alarm-temp", "82"]), 0)

    def test_rss_cpu_y_corriente(self) -> None:
        rows = [row(i, cpu_pct="300", rss_kb=str(300 * 1024), current="1.500") for i in range(0, 20, 5)]
        path = self._write(rows)
        self.assertEqual(run_main([str(path)]), 1)
        summary = soak_summary.summarize(rows)
        assert summary["cpu_cores"] is not None
        self.assertAlmostEqual(summary["cpu_cores"].average, 3.0)
        assert summary["rss_mb"] is not None
        self.assertAlmostEqual(summary["rss_mb"].maximum, 300.0)

    def test_ignora_celdas_vacias_y_primer_cpu(self) -> None:
        rows = [row(0, cpu_pct=""), row(5, cpu_pct="50"), row(10, cpu_pct="")]
        path = self._write(rows)
        self.assertEqual(run_main([str(path)]), 0)
        summary = soak_summary.summarize(rows)
        assert summary["cpu_cores"] is not None
        self.assertEqual(summary["cpu_cores"].count, 1)

    def test_muestras_muertas_fallan(self) -> None:
        dead = row(5)
        dead["pid"] = "dead"
        for key in ("cpu_pct", "rss_kb", "mem_available_kb", "soc_c", "gpu_c", "current_a", "voltage_v"):
            dead[key] = ""
        path = self._write([row(0), dead])
        self.assertEqual(run_main([str(path)]), 1)

    def test_corte_por_baja_tension(self) -> None:
        guard = row(5, current="0.800")
        guard["pid"] = "lowbat"
        for key in ("cpu_pct", "rss_kb", "mem_available_kb", "soc_c", "gpu_c", "current_a"):
            guard[key] = ""
        guard["voltage_v"] = "3.290"
        path = self._write([row(0), guard])
        self.assertEqual(run_main([str(path)]), 1)
        rows, dead, lowbat = soak_summary.load_rows(path)
        self.assertEqual((len(rows), dead, lowbat), (1, 0, 1))

    def test_csv_invalido_o_vacio(self) -> None:
        path = self._write([])
        self.assertEqual(run_main([str(path)]), 2)
        bad = tempfile.NamedTemporaryFile("w", suffix=".csv", delete=False, encoding="utf-8")
        with bad:
            bad.write("foo,bar\n1,2\n")
        bad_path = Path(bad.name)
        self.paths.append(bad_path)
        self.assertEqual(run_main([str(bad_path)]), 2)
        self.assertEqual(run_main([str(path) + ".noexiste"]), 2)

    def test_valores_no_finitos_se_ignoran(self) -> None:
        rows = [row(0, soc="nan", cpu_pct="inf"), row(5, soc="65.0")]
        summary = soak_summary.summarize(rows)
        assert summary["soc_c"] is not None
        self.assertEqual(summary["soc_c"].count, 1)
        self.assertAlmostEqual(summary["soc_c"].maximum, 65.0)


if __name__ == "__main__":
    unittest.main()
