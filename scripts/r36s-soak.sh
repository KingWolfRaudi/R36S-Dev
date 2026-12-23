#!/bin/sh
# r36s-soak.sh — telemetría de soak para R36S (ROCKNIX, busybox ash).
#
# Muestrea cada N segundos: CPU del proceso (en % de un núcleo), RSS,
# MemAvailable, temperaturas soc-thermal/gpu-thermal, corriente y voltaje de
# batería. Salida CSV para analizar con scripts/soak_summary.py.
#
# Uso:
#   sh r36s-soak.sh -p <proceso|pid> [-d segundos] [-i intervalo] [-o salida.csv]
#
# -p acepta el nombre exacto de /proc/<pid>/comm (máx. 15 chars) o un PID.
# Por defecto: duración 3600 s, intervalo 5 s, salida /storage/soak-<proc>-<fecha>.csv
#
# Salvaguarda de tensión (F3): en descarga, si voltage_avg cae por debajo de
# R36S_MIN_VOLTAGE_UV (por defecto 3300000 µV = 3.30 V), escribe una fila con
# pid=lowbat y termina con código 4. Evita apagones por celda agotada cuando el
# gauge de capacidad sobreestima la carga restante.
set -eu

PROC=""
DURATION=3600
INTERVAL=5
OUT=""

usage() {
  cat <<'EOF'
Uso: r36s-soak.sh -p <proceso|pid> [-d segundos] [-i intervalo] [-o salida.csv]
  -p  nombre en /proc/<pid>/comm (p.ej. love.aarch64, frt_3.6) o PID numérico
  -d  duración total en segundos (entero >= 1; por defecto 3600)
  -i  intervalo entre muestras en segundos (entero >= 1; por defecto 5)
  -o  fichero CSV de salida (no debe existir; por defecto /storage/soak-<proc>-<fecha>.csv)
  -h  esta ayuda
EOF
}

is_uint() {
  case "$1" in
    ''|*[!0-9]*) return 1 ;;
    *) return 0 ;;
  esac
}

while getopts "p:d:i:o:h" opt; do
  case "$opt" in
    p) PROC="$OPTARG" ;;
    d) DURATION="$OPTARG" ;;
    i) INTERVAL="$OPTARG" ;;
    o) OUT="$OPTARG" ;;
    h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

[ -n "$PROC" ] || { echo "error: falta -p <proceso|pid>" >&2; usage >&2; exit 2; }
is_uint "$DURATION" && [ "$DURATION" -ge 1 ] || { echo "error: -d debe ser entero >= 1" >&2; exit 2; }
is_uint "$INTERVAL" && [ "$INTERVAL" -ge 1 ] || { echo "error: -i debe ser entero >= 1" >&2; exit 2; }
case "$PROC" in
  *[!A-Za-z0-9_.-]*) echo "error: nombre de proceso inválido (allowlist [A-Za-z0-9_.-])" >&2; exit 2 ;;
esac

CLK_TCK=$(getconf CLK_TCK 2>/dev/null || echo 100)
is_uint "$CLK_TCK" && [ "$CLK_TCK" -ge 1 ] || CLK_TCK=100

MIN_VOLTAGE_UV="${R36S_MIN_VOLTAGE_UV:-3300000}"
is_uint "$MIN_VOLTAGE_UV" && [ "$MIN_VOLTAGE_UV" -ge 1000000 ] || MIN_VOLTAGE_UV=3300000

find_pid() {
  for d in /proc/[0-9]*; do
    [ -r "$d/comm" ] || continue
    comm=$(cat "$d/comm" 2>/dev/null) || continue
    if [ "$comm" = "$PROC" ]; then
      printf '%s\n' "${d#/proc/}"
      return 0
    fi
  done
  return 1
}

resolve_pid() {
  case "$PROC" in
    *[!0-9]*)
      find_pid
      ;;
    *)
      if [ -d "/proc/$PROC" ]; then printf '%s\n' "$PROC"; else return 1; fi
      ;;
  esac
}

read_zone() {
  for z in /sys/class/thermal/thermal_zone*; do
    [ -r "$z/type" ] && [ -r "$z/temp" ] || continue
    zone_type=$(cat "$z/type" 2>/dev/null || true)
    if [ "$zone_type" = "$1" ]; then
      raw=$(cat "$z/temp" 2>/dev/null || true)
      is_uint "$raw" || return 0
      awk -v v="$raw" 'BEGIN { printf "%.1f", v / 1000.0 }'
      return 0
    fi
  done
}

read_current_a() {
  for field in current_now current_avg; do
    for p in /sys/class/power_supply/*; do
      [ -r "$p/$field" ] || continue
      raw=$(cat "$p/$field" 2>/dev/null || true)
      digits="$raw"
      case "$digits" in -*) digits=${digits#-} ;; esac
      is_uint "$digits" || continue
      awk -v v="$raw" 'BEGIN { a = v / 1000000.0; if (a < 0) a = -a; printf "%.3f", a }'
      return 0
    done
  done
}

read_voltage_v() {
  for field in voltage_now voltage_avg; do
    for p in /sys/class/power_supply/*; do
      [ -r "$p/$field" ] || continue
      raw=$(cat "$p/$field" 2>/dev/null || true)
      digits="$raw"
      case "$digits" in -*) digits=${digits#-} ;; esac
      is_uint "$digits" || continue
      awk -v v="$raw" 'BEGIN { printf "%.3f", v / 1000000.0 }'
      return 0
    done
  done
}

read_battery_voltage_uv() {
  for field in voltage_now voltage_avg; do
    for p in /sys/class/power_supply/*; do
      [ -r "$p/$field" ] || continue
      raw=$(cat "$p/$field" 2>/dev/null || true)
      is_uint "$raw" || continue
      printf '%s\n' "$raw"
      return 0
    done
  done
}

read_battery_status() {
  p=/sys/class/power_supply/battery
  [ -r "$p/status" ] && cat "$p/status" 2>/dev/null || true
}

read_proc_cpu_ticks() {
  [ -r "/proc/$1/stat" ] || return 1
  sed 's/.*) //' "/proc/$1/stat" | awk '{ print $12 + $13 }'
}

read_proc_rss_kb() {
  [ -r "/proc/$1/status" ] || return 1
  awk '/^VmRSS:/ { print $2 }' "/proc/$1/status"
}

if [ -z "$OUT" ]; then
  OUT="/storage/soak-${PROC}-$(date +%Y%m%d-%H%M%S).csv"
fi
if [ -e "$OUT" ]; then
  echo "error: $OUT ya existe; elige otra ruta con -o" >&2
  exit 2
fi

printf 'timestamp,elapsed_s,pid,cpu_pct,rss_kb,mem_available_kb,soc_c,gpu_c,current_a,voltage_v\n' > "$OUT"

START=$(date +%s)
END=$((START + DURATION))
PREV_PID=""
PREV_TICKS=""
PREV_TIME="$START"

while :; do
  NOW=$(date +%s)
  [ "$NOW" -lt "$END" ] || break

  PID=$(resolve_pid 2>/dev/null || true)
  if [ -z "$PID" ]; then
    printf '%s,%d,,dead,,,,,,\n' "$(date +%Y-%m-%dT%H:%M:%S)" "$((NOW - START))" >> "$OUT"
    echo "error: proceso '$PROC' no encontrado; telemetría parcial en $OUT" >&2
    exit 3
  fi

  TICKS=$(read_proc_cpu_ticks "$PID" 2>/dev/null || true)
  CPU=""
  if [ -n "$TICKS" ] && [ "$PID" = "$PREV_PID" ] && [ -n "$PREV_TICKS" ]; then
    DT=$((NOW - PREV_TIME))
    [ "$DT" -gt 0 ] || DT=1
    DTICKS=$((TICKS - PREV_TICKS))
    CPU=$(awk -v d="$DTICKS" -v clk="$CLK_TCK" -v dt="$DT" 'BEGIN { printf "%.1f", (d / clk) / dt * 100.0 }')
  fi
  RSS=$(read_proc_rss_kb "$PID" 2>/dev/null || true)
  MEM=$(awk '/^MemAvailable:/ { print $2 }' /proc/meminfo 2>/dev/null || true)
  SOC=$(read_zone soc-thermal 2>/dev/null || true)
  GPU=$(read_zone gpu-thermal 2>/dev/null || true)
  CUR=$(read_current_a 2>/dev/null || true)
  VOLT=$(read_voltage_v 2>/dev/null || true)
  VOLT_UV=$(read_battery_voltage_uv 2>/dev/null || true)
  STATUS=$(read_battery_status 2>/dev/null || true)

  if [ -n "$VOLT_UV" ] && [ "$VOLT_UV" -lt "$MIN_VOLTAGE_UV" ] && [ "$STATUS" = "Discharging" ]; then
    printf '%s,%d,lowbat,,,,,,,%s\n' "$(date +%Y-%m-%dT%H:%M:%S)" "$((NOW - START))" "$VOLT" >> "$OUT"
    echo "ALERTA: tension de bateria ${VOLT} V < $(awk -v v="$MIN_VOLTAGE_UV" 'BEGIN { printf "%.2f", v / 1000000.0 }') V en descarga; soak detenido en $OUT" >&2
    exit 4
  fi

  printf '%s,%d,%s,%s,%s,%s,%s,%s,%s,%s\n' \
    "$(date +%Y-%m-%dT%H:%M:%S)" "$((NOW - START))" "$PID" \
    "$CPU" "$RSS" "$MEM" "$SOC" "$GPU" "$CUR" "$VOLT" >> "$OUT"

  PREV_PID="$PID"
  PREV_TICKS="$TICKS"
  PREV_TIME="$NOW"

  # Cadencia relativa al inicio de la muestra (lecturas sysfs/awk cuestan ~1 s en A35).
  SPENT=$(( $(date +%s) - NOW ))
  REMAINING=$((END - NOW))
  [ "$REMAINING" -gt 0 ] || break
  SLEEP_FOR=$((INTERVAL - SPENT))
  [ "$SLEEP_FOR" -ge 1 ] || SLEEP_FOR=1
  [ "$SLEEP_FOR" -le "$REMAINING" ] || SLEEP_FOR="$REMAINING"
  sleep "$SLEEP_FOR"
done

echo "OK: $OUT"
