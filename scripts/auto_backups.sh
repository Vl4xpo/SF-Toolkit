#!/usr/bin/env bash
#
# ==============================================================================
#  respaldo_diario.sh - Respaldos diarios comprimidos, panel, reporte y cron
#  Toolkit: SF-Toolkit
# ------------------------------------------------------------------------------
#  Que hace:
#   1. Validacion : verifica directorios origen, permisos, comandos y espacio
#                   libre en disco destino (con barra visual)
#   2. Respaldo   : genera archivo .tar.gz con marca de tiempo y registra en
#                   el log comun (registrar_log desde lib_comun.sh)
#   3. Reportes   : genera reporte .txt sin codigos ANSI e historico .csv
#   4. Programacion: permite ejecutar en modo automatico (-a/--auto), menu
#                   interactivo o programar respaldo diario en crontab
#
#  Uso:
#    ./scripts/respaldo_diario.sh [-a|--auto] [-r archivo_reporte] [dir1 dir2 ...]
#      -a, --auto     Ejecucion directa/automatica sin menu ni pausas
#      -r, --reporte  Ruta personalizada para el reporte en texto plano
#      -h, --help     Muestra esta ayuda
#
#  Codigos de salida: 0 = OK | 1 = error de respaldo/uso | 2 = sin rutas validas | 3 = sin espacio
# ==============================================================================

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/lib_comun.sh"

LOG_FILE="${DIR_LOGS}/respaldo_diario.log"
HISTORICO_FILE="${DIR_LOGS}/respaldo_historico.csv"
MODO_AUTO=0
DIRECTORIOS=()
DESTINO_REPORTE=""

# ---------------------------------------------------------------- Colores
if [[ -t 1 ]]; then
  R=$'\e[1;31m'; V=$'\e[1;32m'; A=$'\e[1;33m'; C=$'\e[1;36m'; B=$'\e[1m'; G=$'\e[2m'; N=$'\e[0m'
else
  R=""; V=""; A=""; C=""; B=""; G=""; N=""
fi

# ---------------------------------------------------------------- Funciones visuales
etiqueta_estado() {
  case "$1" in
    OK)     printf '%s● OK    %s' "$V" "$N" ;;
    ALERTA) printf '%s▲ ALERTA%s' "$A" "$N" ;;
    ERROR)  printf '%s■ ERROR %s' "$R" "$N" ;;
    *)      printf '%s' "$1" ;;
  esac
}

barra_uso() {
  local pct="${1:-0}" total=25 llenos color i out=""
  if ! [[ "$pct" =~ ^[0-9]+$ ]]; then pct=0; fi
  if (( pct > 100 )); then pct=100; fi
  if (( pct < 0 )); then pct=0; fi
  llenos=$(( pct * total / 100 ))
  if (( pct >= 90 )); then color="$R"
  elif (( pct >= 80 )); then color="$A"
  else color="$V"
  fi
  for ((i = 0; i < total; i++)); do
    if (( i < llenos )); then out+="█"; else out+="░"; fi
  done
  printf '%s%s%s' "$color" "$out" "$N"
}

titulo() { printf '\n%s┌─ %s %s%s\n' "$C" "$1" "$(printf '─%.0s' $(seq 1 $((70 - ${#1}))))" "$N"; }
fila()   { printf '%s│%s %s\n' "$C" "$N" "$*"; }
cierre() { printf '%s└%s%s\n' "$C" "$(printf '─%.0s' $(seq 1 74))" "$N"; }

dibujar_panel_respaldo() {
  local host fecha_legible usuario_act estado_gral color_gral
  local rutas_str="$1" archivo_respaldo="$2" tamano_respaldo="$3"
  local errores="$4" libre_kb="$5" total_kb="$6" pct_usado="$7"

  host="$(hostname)"
  fecha_legible="$(date '+%d/%m/%Y %H:%M:%S')"
  usuario_act="$(whoami)"

  if (( errores > 0 )); then
    estado_gral="ERROR"
    color_gral="$R"
  elif (( pct_usado >= 80 )); then
    estado_gral="ALERTA"
    color_gral="$A"
  else
    estado_gral="OK"
    color_gral="$V"
  fi

  printf '%s' "$C"
  printf '╔══════════════════════════════════════════════════════════════════════════╗\n'
  printf '║%s          SF-TOOLKIT  ·  RESPALDO DIARIO DEL SISTEMA  ·  %-17s%s%s║\n' "$B" "$(date '+%H:%M:%S')" "$N" "$C"
  printf '╚══════════════════════════════════════════════════════════════════════════╝%s\n' "$N"
  printf '  %sServidor:%s %-18s %sUsuario:%s %-16s %sModo:%s %s\n' \
    "$B" "$N" "$host" "$B" "$N" "$usuario_act" "$B" "$N" "$( [[ "$MODO_AUTO" -eq 1 ]] && echo "AUTO" || echo "INTERACTIVO" )"
  printf '  %sFecha:%s    %-36s %sErrores:%s %s\n' "$B" "$N" "$fecha_legible" "$B" "$N" "$errores"

  titulo "RESPALDO Y RUTAS"
  fila "$(printf '%-14s %s' "Origenes:" "$rutas_str")"
  fila "$(printf '%-14s %s' "Archivo:"  "$archivo_respaldo")"
  fila "$(printf '%-14s %s' "Tamano:"   "${tamano_respaldo:-N/A}")"
  cierre

  titulo "ESPACIO EN DESTINO"
  fila "$(printf '%-14s %s %3s%%  %s' "Uso disco" "$(barra_uso "$pct_usado")" "$pct_usado" "${G}$((libre_kb / 1024)) MB libres / $((total_kb / 1024)) MB total${N}")"
  cierre

  printf '\n  %sESTADO GENERAL:%s %s%s%s\n' "$B" "$N" "$color_gral" "$(etiqueta_estado "$estado_gral")" "$N"
}

guardar_historico_csv() {
  local archivo_respaldo="$1" tamano_respaldo="$2" errores="$3" rutas_str="$4" estado_gral="$5"
  mkdir -p "$(dirname "$HISTORICO_FILE")"
  if [[ ! -f "$HISTORICO_FILE" ]]; then
    echo "fecha,host,usuario,rutas,archivo_respaldo,tamano,errores,estado" > "$HISTORICO_FILE"
  fi
  echo "$(date '+%F %T'),$(hostname),$(whoami),\"$rutas_str\",$archivo_respaldo,${tamano_respaldo:-N/A},$errores,$estado_gral" >> "$HISTORICO_FILE"
}

# ---------------------------------------------------------------- Funciones principales
mostrar_ayuda() {
  echo "Uso: $0 [-a|--auto] [-r archivo_reporte] [dir1 dir2 ...]"
  echo "  -a, --auto     Ejecución directa/automática sin menú ni pausas"
  echo "  -r, --reporte  Ruta personalizada para el reporte en texto plano"
  echo "  -h, --help     Muestra esta ayuda"
}

ejecutar_respaldo() {
  local -a dirs_a_respaldar=("$@")
  local reporte_custom="${DESTINO_REPORTE:-}"

  if [[ ${#dirs_a_respaldar[@]} -eq 0 ]]; then
    dirs_a_respaldar=("/etc")
  fi

  validar_comando "tar" || return 1
  validar_comando "df" || return 1

  local fecha_tag
  fecha_tag="$(fecha_actual)"
  local archivo_respaldo="${DIR_RESPALDOS}/respaldo_${fecha_tag}.tar.gz"
  local reporte_file="${reporte_custom:-${DIR_REPORTES}/reporte_respaldo_${fecha_tag}.txt}"
  mkdir -p "$(dirname "$reporte_file")" "$DIR_RESPALDOS"

  local -a rutas_validas=()
  local errores=0

  for dir in "${dirs_a_respaldar[@]}"; do
    if [[ -d "$dir" && -r "$dir" ]]; then
      rutas_validas+=("$dir")
    else
      registrar_log "$LOG_FILE" "ERROR" "Directorio inválido o sin permisos de lectura: $dir"
      ((errores++)) || true
    fi
  done

  if [[ ${#rutas_validas[@]} -eq 0 ]]; then
    registrar_log "$LOG_FILE" "CRIT" "No hay directorios válidos para respaldar."
    return 2
  fi

  local total_kb libre_kb pct_usado
  read -r total_kb libre_kb pct_usado < <(
    df -Pk "$DIR_RESPALDOS" | awk 'NR==2 {gsub("%","",$5); print $2, $4, $5}'
  )
  if [[ -z "${libre_kb:-}" || "${libre_kb:-0}" -lt 102400 ]]; then
    registrar_log "$LOG_FILE" "ERROR" "Espacio insuficiente en $DIR_RESPALDOS (${libre_kb:-0} KB libres)"
    return 3
  fi

  registrar_log "$LOG_FILE" "INFO" "Iniciando respaldo de: ${rutas_validas[*]}"

  if tar -czf "$archivo_respaldo" "${rutas_validas[@]}" 2>>"$LOG_FILE"; then
    registrar_log "$LOG_FILE" "OK" "Respaldo creado en: $archivo_respaldo"
  else
    registrar_log "$LOG_FILE" "ERROR" "Falló la creación del archivo comprimido: $archivo_respaldo"
    ((errores++)) || true
  fi

  local tamano_respaldo
  tamano_respaldo=$(du -sh "$archivo_respaldo" 2>/dev/null | awk '{print $1}')

  local panel
  panel="$(dibujar_panel_respaldo "${rutas_validas[*]}" "$archivo_respaldo" "${tamano_respaldo:-N/A}" "$errores" "$libre_kb" "$total_kb" "${pct_usado:-0}")"

  # Reporte en texto plano sin codigos ANSI + bloque de resumen compatible
  {
    sed -E 's/\x1b\[[0-9;]*m//g' <<< "$panel"
    echo ""
    echo "=== REPORTE DE COPIA DE SEGURIDAD DIARIA ==="
    echo "Fecha/Hora : $(date +"%Y-%m-%d %H:%M:%S")"
    echo "Host       : $(hostname)"
    echo "Usuario    : $(whoami)"
    echo "Rutas      : ${rutas_validas[*]}"
    echo "Archivo    : $archivo_respaldo"
    echo "Tamaño     : ${tamano_respaldo:-N/A}"
    echo "Errores    : $errores"
  } > "$reporte_file"

  local estado_gral="OK"
  (( errores > 0 )) && estado_gral="ERROR"
  guardar_historico_csv "$archivo_respaldo" "${tamano_respaldo:-N/A}" "$errores" "${rutas_validas[*]}" "$estado_gral"

  registrar_log "$LOG_FILE" "OK" "Reporte generado en: $reporte_file"

  if command -v mail >/dev/null 2>&1 && [[ -n "${REPORTE_EMAIL:-}" ]]; then
    mail -s "Reporte Respaldo $(hostname) - $fecha_tag" "$REPORTE_EMAIL" < "$reporte_file"
    registrar_log "$LOG_FILE" "OK" "Reporte enviado por correo a $REPORTE_EMAIL"
  else
    registrar_log "$LOG_FILE" "INFO" "Envío por correo no configurado; reporte guardado en $reporte_file"
  fi

  if [[ "$MODO_AUTO" -eq 0 ]]; then
    printf '%s\n' "$panel"
    printf '\n  %sReporte:%s %s\n  %sLog:%s     %s\n' "$B" "$N" "$reporte_file" "$B" "$N" "$LOG_FILE"
  fi

  [[ "$errores" -eq 0 ]] && return 0 || return 1
}

programar_respaldo_diario() {
  if ! command -v crontab >/dev/null 2>&1; then
    registrar_log "$LOG_FILE" "ERROR" "crontab no está instalado en este sistema."
    return 1
  fi

  read -r -p "Hora (0-23, por defecto 02): " hora
  read -r -p "Minuto (0-59, por defecto 00): " minuto
  read -r -p "Directorios a respaldar separados por espacio (por defecto /etc): " dirs_input

  hora="${hora:-02}"
  minuto="${minuto:-00}"
  dirs_input="${dirs_input:-/etc}"

  if [[ ! "$hora" =~ ^([01]?[0-9]|2[0-3])$ || ! "$minuto" =~ ^([0-5]?[0-9])$ ]]; then
    registrar_log "$LOG_FILE" "ERROR" "Hora o minuto inválidos: $hora:$minuto"
    return 1
  fi

  local script_abs
  script_abs="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
  local nueva_linea="$minuto $hora * * * $script_abs --auto $dirs_input"

  local actual_cron
  actual_cron="$(crontab -l 2>/dev/null || true)"
  if printf "%s\n%s\n" "$actual_cron" "$nueva_linea" | sed '/^$/d' | crontab -; then
    registrar_log "$LOG_FILE" "OK" "Tarea programada en cron: $nueva_linea"
  else
    registrar_log "$LOG_FILE" "ERROR" "No se pudo actualizar crontab"
    return 1
  fi
}

menu_interactivo() {
  while true; do
    printf '\n%s=== GESTOR DE RESPALDOS DIARIOS ===%s\n' "$C$B" "$N"
    echo "1. Ejecutar respaldo ahora"
    echo "2. Ver último reporte generado"
    echo "3. Programar respaldo diario en cron"
    echo "4. Salir"
    read -r -p "Seleccione una opción: " op

    case "$op" in
      1)
        read -r -p "Ingrese directorios a respaldar (vacío para /etc): " entrada_dirs
        if [[ -z "$entrada_dirs" ]]; then
          ejecutar_respaldo "/etc" || true
        else
          # shellcheck disable=SC2206
          arr_dirs=($entrada_dirs)
          ejecutar_respaldo "${arr_dirs[@]}" || true
        fi
        ;;
      2)
        ultimo_rep=$(ls -1t "${DIR_REPORTES}"/reporte_respaldo_*.txt 2>/dev/null | head -n 1 || true)
        if [[ -n "$ultimo_rep" ]]; then
          cat "$ultimo_rep"
        else
          echo "No hay reportes de respaldo generados aún."
        fi
        ;;
      3)
        programar_respaldo_diario || true
        ;;
      4)
        echo "Saliendo..."
        exit 0
        ;;
      *)
        echo "Opción inválida."
        ;;
    esac
  done
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -a|--auto)
      MODO_AUTO=1
      shift
      ;;
    -r|--reporte)
      if [[ $# -lt 2 || -z "${2:-}" ]]; then
        registrar_log "$LOG_FILE" "ERROR" "Falta valor para la opción $1"
        exit 1
      fi
      DESTINO_REPORTE="$2"
      shift 2
      ;;
    -h|--help)
      mostrar_ayuda
      exit 0
      ;;
    -*)
      registrar_log "$LOG_FILE" "ERROR" "Opción no reconocida: $1"
      mostrar_ayuda
      exit 1
      ;;
    *)
      DIRECTORIOS+=("$1")
      shift
      ;;
  esac
done

if [[ "$MODO_AUTO" -eq 1 || ${#DIRECTORIOS[@]} -gt 0 ]]; then
  ejecutar_respaldo "${DIRECTORIOS[@]}"
  exit $?
else
  menu_interactivo
fi

