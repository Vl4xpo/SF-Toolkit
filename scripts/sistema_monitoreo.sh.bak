#!/usr/bin/env bash
#
# ==============================================================================
#  sistema_monitoreo.sh - Monitoreo del servidor y deteccion de eventos criticos
#  Autor: Alex Yarleque  |  SF-Toolkit
# ------------------------------------------------------------------------------
#  Que hace:
#   1. Recursos : CPU, memoria, swap, carga y todas las particiones (con barras)
#   2. Servicios: verifica que los servicios criticos esten activos
#   3. Seguridad: lee los logs del sistema SOLO desde la ultima ejecucion y
#                 detecta eventos criticos:
#                   - fuerza bruta SSH (muchos intentos fallidos desde una IP)
#                   - intentos con usuarios inexistentes
#                   - contrasenas de sudo incorrectas / usuarios sin permiso sudo
#                   - errores graves del sistema (OOM, segfault, panic, I/O)
#                   - altas, bajas y bloqueos de cuentas
#   4. Toolkit  : revisa los logs de los demas scripts del equipo
#                 (gestion_usuarios.log, backups) y cuenta ERROR / CRITICAL
#   5. Salida   : panel en pantalla, reporte .txt, historico .csv y log con
#                 la funcion comun log_mensaje (config/funcion-log.sh)
#
#  Uso (sin flags complejas):
#    ./scripts/sistema_monitoreo.sh                 # panel + reporte
#    sudo ./scripts/sistema_monitoreo.sh            # recomendado: lee /var/log/auth.log
#    ./scripts/sistema_monitoreo.sh --vigilar 5     # panel en vivo cada 5 s (Ctrl+C sale)
#    ./scripts/sistema_monitoreo.sh --cron          # silencioso, para crontab
#    ./scripts/sistema_monitoreo.sh --ayuda
#
#  Ajustes opcionales (en config/configuracion.env o al ejecutar):
#    MONITOR_UMBRAL=80  MONITOR_CRITICO=90  MONITOR_FALLOS_IP=5
#    MONITOR_SERVICIOS="ssh cron"  MONITOR_LOG_AUTH=/var/log/auth.log
#    Ejemplo: MONITOR_UMBRAL=70 ./scripts/sistema_monitoreo.sh
#
#  Codigos de salida: 0 = OK | 1 = ALERTA o CRITICO | 2 = error de uso
# ==============================================================================

set -Eeuo pipefail

# ---------------------------------------------------------------- Variables
# Variables para obtener el usuario y si usa privilegios (igual que el toolkit)
usuario_efectivo="$(id -un)"
USUARIO_SESION="${SUDO_USER:-${USER:-$usuario_efectivo}}"
# Variables para obtener ubicaciones
NOMBRE_SCRIPT="$(basename "${BASH_SOURCE[0]}")"
UBICACION_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UBICACION_TRABAJO="$(dirname "$UBICACION_SCRIPT")"

declare logs_interno="$UBICACION_TRABAJO/logs"
declare ruta_funciones="$UBICACION_TRABAJO"
declare logs_archivo="$logs_interno/sistema_monitoreo.log"
declare dir_reportes="$logs_interno/reportes"
declare historico="$logs_interno/monitoreo_historico.csv"
declare estado_offset="$logs_interno/.monitoreo_auth.offset"   # ignorado por .gitignore (*.offset)
declare estado_ultima="$logs_interno/.monitoreo_ultima.offset"

# Funciones comunes del toolkit
source "$ruta_funciones/config/funcion-log.sh"
source "$ruta_funciones/config/validador_logsinterno.sh"

# Ajustes opcionales desde config/configuracion.env (solo lineas MONITOR_*)
# Se leen sin ejecutar el archivo, para no correr codigo ajeno.
if [[ -r "$ruta_funciones/config/configuracion.env" ]]; then
    while IFS='=' read -r clave valor; do
        valor="${valor%\"}"; valor="${valor#\"}"
        if [[ -z "${!clave:-}" ]]; then printf -v "$clave" '%s' "$valor"; fi
    done < <(grep -E '^MONITOR_[A-Z_]+=' "$ruta_funciones/config/configuracion.env" || true)
fi

UMBRAL="${MONITOR_UMBRAL:-80}"           # % para ALERTA
CRITICO="${MONITOR_CRITICO:-90}"         # % para CRITICO
FALLOS_IP="${MONITOR_FALLOS_IP:-5}"      # intentos fallidos por IP = fuerza bruta
SERVICIOS="${MONITOR_SERVICIOS:-ssh cron}"
LOG_AUTH="${MONITOR_LOG_AUTH:-/var/log/auth.log}"
LOG_SISTEMA="${MONITOR_LOG_SISTEMA:-/var/log/syslog}"

MODO="normal"; INTERVALO=0

# ---------------------------------------------------------------- Colores
if [[ -t 1 ]]; then
    R=$'\e[1;31m'; V=$'\e[1;32m'; A=$'\e[1;33m'; C=$'\e[1;36m'; B=$'\e[1m'; G=$'\e[2m'; N=$'\e[0m'
else
    R=""; V=""; A=""; C=""; B=""; G=""; N=""
fi

# ---------------------------------------------------------------- Funciones

# Registra en el log comun SIN ensuciar el panel (log_mensaje usa tee)
registrar() {
    local nivel="$1"; shift
    log_mensaje "$nivel" "$logs_archivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuario_efectivo" "$*" >/dev/null
}

# Si algo falla de forma inesperada queda registrado con la linea exacta
trap 'registrar "ERROR" "Fallo inesperado en la linea $LINENO: $BASH_COMMAND"' ERR

mostrar_ayuda() {
    sed -n '/^#  Uso/,/^#  Codigos/p' "$0" | sed -E 's/^# ?//'
}

# Devuelve el color indicado solo si el numero es mayor que 0
resaltar() { if (( $1 > 0 )); then printf '%s' "$2"; fi; }

es_numero() { [[ "${1:-}" =~ ^[0-9]+$ ]]; }

validar_parametros() {
    local v
    for v in UMBRAL CRITICO FALLOS_IP; do
        if ! es_numero "${!v}" || (( ${!v} < 1 || ${!v} > 100 )); then
            registrar "CRITICAL" "Valor invalido MONITOR_$v='${!v}' (debe ser un numero de 1 a 100)"
            printf '%s[X]%s Valor invalido para MONITOR_%s: "%s". Debe ser un numero de 1 a 100.\n' "$R" "$N" "$v" "${!v}" >&2
            exit 2
        fi
    done
    if (( UMBRAL >= CRITICO )); then
        registrar "WARNING" "UMBRAL ($UMBRAL) >= CRITICO ($CRITICO); se ajusta CRITICO"
        CRITICO=$(( UMBRAL + 5 > 100 ? 100 : UMBRAL + 5 ))
    fi
    local cmd
    for cmd in awk df free ps; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            registrar "CRITICAL" "Falta el comando requerido: $cmd"
            printf '%s[X]%s Falta el comando: %s\n' "$R" "$N" "$cmd" >&2
            exit 2
        fi
    done
}

# Clasifica un porcentaje en OK / ALERTA / CRITICO
clasificar() {
    if   (( $1 >= CRITICO )); then echo "CRITICO"
    elif (( $1 >= UMBRAL ));  then echo "ALERTA"
    else                           echo "OK"
    fi
}

# Sube el estado general (OK < ALERTA < CRITICO)
subir_estado() {
    if [[ "$1" == "CRITICO" ]]; then ESTADO="CRITICO"
    elif [[ "$1" == "ALERTA" && "$ESTADO" == "OK" ]]; then ESTADO="ALERTA"
    fi
}

# Etiqueta de color para un estado
etiqueta() {
    case "$1" in
        OK)       printf '%s● OK     %s' "$V" "$N" ;;
        ALERTA)   printf '%s▲ ALERTA %s' "$A" "$N" ;;
        CRITICO)  printf '%s■ CRITICO%s' "$R" "$N" ;;
        ACTIVO)   printf '%s● ACTIVO %s' "$V" "$N" ;;
        INACTIVO) printf '%s■ CAIDO  %s' "$R" "$N" ;;
        *)        printf '%s' "$1" ;;
    esac
}

# Barra de 25 bloques coloreada segun el estado: ███████░░░░
barra() {
    local pct=$1 total=25 llenos color i out=""
    if (( pct > 100 )); then pct=100; fi
    llenos=$(( pct * total / 100 ))
    case "$(clasificar "$pct")" in OK) color=$V ;; ALERTA) color=$A ;; *) color=$R ;; esac
    for ((i = 0; i < total; i++)); do
        if (( i < llenos )); then out+="█"; else out+="░"; fi
    done
    printf '%s%s%s' "$color" "$out" "$N"
}

titulo()  { printf '\n%s┌─ %s %s%s\n' "$C" "$1" "$(printf '─%.0s' $(seq 1 $((70 - ${#1}))))" "$N"; }
fila()    { printf '%s│%s %s\n' "$C" "$N" "$*"; }
cierre()  { printf '%s└%s%s\n' "$C" "$(printf '─%.0s' $(seq 1 74))" "$N"; }

# % de CPU: dos lecturas de /proc/stat separadas 1 segundo
medir_cpu() {
    local -a a b
    local total=0 i inactivo
    read -ra a < <(head -1 /proc/stat); sleep 1
    read -ra b < <(head -1 /proc/stat)
    for i in 1 2 3 4 5 6 7 8; do total=$(( total + b[i] - a[i] )); done
    inactivo=$(( b[4] + b[5] - a[4] - a[5] ))
    if (( total > 0 )); then echo $(( 100 * (total - inactivo) / total )); else echo 0; fi
}

servicio_activo() {
    local s=$1
    if command -v systemctl >/dev/null 2>&1 && [[ -d /run/systemd/system ]]; then
        systemctl is-active --quiet "$s" 2>/dev/null || systemctl is-active --quiet "${s}d" 2>/dev/null
    else
        pgrep -x "$s" >/dev/null 2>&1 || pgrep -x "${s}d" >/dev/null 2>&1
    fi
}

# Devuelve SOLO las lineas nuevas del log de autenticacion desde la ultima vez.
# Guarda cuantas lineas ya se leyeron y detecta si el log fue rotado.
detectar_fuente() {
    if [[ -r "$LOG_AUTH" ]]; then FUENTE="$LOG_AUTH"
    elif command -v journalctl >/dev/null 2>&1; then FUENTE="journalctl (sshd, sudo, useradd)"
    else FUENTE="no disponible"
    fi
}

leer_auth_nuevo() {
    if [[ -r "$LOG_AUTH" ]]; then
        local total anterior
        total=$(wc -l < "$LOG_AUTH")
        anterior=$(cat "$estado_offset" 2>/dev/null || echo 0)
        es_numero "$anterior" || anterior=0
        if (( total < anterior )); then anterior=0; fi           # log rotado
        tail -n +"$(( anterior + 1 ))" "$LOG_AUTH"
        if [[ "$MODO" != "vigilar" ]]; then echo "$total" > "$estado_offset"; fi
    elif command -v journalctl >/dev/null 2>&1; then
        local desde                                              # Kali / sistemas sin auth.log
        desde=$(cat "$estado_ultima" 2>/dev/null || echo $(( $(date +%s) - 3600 )))
        journalctl --no-pager -q -o short --since "@$desde" \
            _COMM=sshd _COMM=sudo _COMM=useradd _COMM=userdel _COMM=usermod 2>/dev/null || true
    fi
}

leer_errores_sistema() {
    if [[ -r "$LOG_SISTEMA" ]]; then
        tail -n 2000 "$LOG_SISTEMA"
    elif command -v journalctl >/dev/null 2>&1; then
        journalctl --no-pager -q -p err --since "-1h" 2>/dev/null || true
    fi
}

# ---------------------------------------------------------------- Recoleccion
recolectar() {
    ESTADO="OK"
    HOST=$(hostname); FECHA=$(date '+%d/%m/%Y %H:%M:%S')
    SO=$(grep -m1 '^PRETTY_NAME' /etc/os-release 2>/dev/null | cut -d'"' -f2 || uname -s)
    ENCENDIDO=$(uptime -p 2>/dev/null | sed -E 's/^up //; s/weeks?/sem/; s/days?/d/; s/hours?/h/; s/minutes?/min/' || echo "-")
    IP=$(hostname -I 2>/dev/null | awk '{print $1}')

    # --- Recursos
    CPU=$(medir_cpu); NUCLEOS=$(nproc); CARGA=$(cut -d' ' -f1-3 /proc/loadavg)
    read -r MEM_TOTAL MEM_USADA SWAP_TOTAL SWAP_USADA < <(free -m | awk '/^Mem:/{t=$2; u=$3} /^Swap:/{st=$2; su=$3} END{print t, u, st, su}')
    MEM=$(( MEM_USADA * 100 / MEM_TOTAL ))
    if (( SWAP_TOTAL > 0 )); then SWAP=$(( SWAP_USADA * 100 / SWAP_TOTAL )); else SWAP=0; fi
    EST_CPU=$(clasificar "$CPU"); EST_MEM=$(clasificar "$MEM"); EST_SWAP=$(clasificar "$SWAP")
    subir_estado "$EST_CPU"; subir_estado "$EST_MEM"; subir_estado "$EST_SWAP"

    # --- Discos (todas las particiones reales)
    DISCOS=(); DISCO_MAX=0
    while read -r montaje pct usado tamano; do
        DISCOS+=("$montaje|$pct|$usado|$tamano")
        if (( pct > DISCO_MAX )); then DISCO_MAX=$pct; fi
        subir_estado "$(clasificar "$pct")"
    done < <(df -P -h -x tmpfs -x devtmpfs -x squashfs -x overlay 2>/dev/null | awk 'NR>1 {gsub("%","",$5); print $6, $5, $3, $2}')

    # --- Servicios
    SERV_ESTADO=(); CAIDOS=0
    local s
    for s in $SERVICIOS; do
        if servicio_activo "$s"; then SERV_ESTADO+=("$s|ACTIVO")
        else SERV_ESTADO+=("$s|INACTIVO"); CAIDOS=$((CAIDOS + 1)); subir_estado "CRITICO"; fi
    done

    # --- Seguridad: eventos nuevos en logs
    detectar_fuente
    local auth sis
    auth=$(leer_auth_nuevo)
    sis=$(leer_errores_sistema)
    if [[ "$MODO" != "vigilar" ]]; then date +%s > "$estado_ultima"; fi

    LOGIN_OK=$(grep -c "Accepted " <<< "$auth" || true)
    LOGIN_FALLO=$(grep -cE "Failed password|authentication failure" <<< "$auth" || true)
    USR_INEXISTENTE=$(grep -c "Invalid user" <<< "$auth" || true)
    SUDO_FALLO=$(grep -cE "incorrect password attempt|NOT in sudoers" <<< "$auth" || true)
    CUENTAS_NUEVAS=$(grep -c "new user: name=" <<< "$auth" || true)
    CUENTAS_BORRADAS=$(grep -cE "delete user '|userdel.*delete user" <<< "$auth" || true)
    CUENTAS_BLOQ=$(grep -cE "lock user|usermod.*lock" <<< "$auth" || true)
    # Intentos fallidos agrupados por IP  ->  "IP cantidad"
    IPS=$(grep -E "Failed password|Invalid user" <<< "$auth" \
          | grep -oE "from ([0-9]{1,3}\.){3}[0-9]{1,3}" | awk '{print $2}' \
          | sort | uniq -c | sort -rn | awk '{print $2, $1}' || true)
    IPS_ATAQUE=$(awk -v u="$FALLOS_IP" '$2 >= u' <<< "$IPS" || true)
    ERR_GRAVES=$(grep -ciE "out of memory|oom-killer|segfault|kernel panic|I/O error" <<< "$sis" || true)

    EVENTOS=0
    if [[ -n "$IPS_ATAQUE" ]]; then
        EVENTOS=$(( EVENTOS + $(wc -l <<< "$IPS_ATAQUE") )); subir_estado "CRITICO"
    fi
    if (( SUDO_FALLO > 0 ));  then EVENTOS=$((EVENTOS + SUDO_FALLO)); subir_estado "ALERTA"; fi
    if (( ERR_GRAVES > 0 ));  then EVENTOS=$((EVENTOS + ERR_GRAVES)); subir_estado "CRITICO"; fi
    if (( USR_INEXISTENTE > 0 )); then subir_estado "ALERTA"; fi

    # --- Logs de los demas scripts del toolkit (formato de log_mensaje)
    TOOLKIT=()
    local f err crit
    for f in "$logs_interno"/*.log; do
        [[ -f "$f" && "$f" != "$logs_archivo" ]] || continue
        err=$(grep -c " - ERROR - " "$f" || true); crit=$(grep -c " - CRITICAL - " "$f" || true)
        TOOLKIT+=("$(basename "$f")|$err|$crit|$(tail -1 "$f" | cut -d' ' -f1)")
        if (( crit > 0 )); then subir_estado "ALERTA"; fi
    done
}

# ---------------------------------------------------------------- Panel
dibujar_panel() {
    local d m p u t s e srv
    printf '%s' "$C"
    printf '╔══════════════════════════════════════════════════════════════════════════╗\n'
    printf '║%s            SF-TOOLKIT  ·  MONITOREO DEL SISTEMA  ·  %-21s%s%s║\n' "$B" "$(date '+%H:%M:%S')" "$N" "$C"
    printf '╚══════════════════════════════════════════════════════════════════════════╝%s\n' "$N"
    printf '  %sServidor:%s %-18s %sIP:%s %-16s %sUsuario:%s %s\n' "$B" "$N" "$HOST" "$B" "$N" "${IP:--}" "$B" "$N" "$USUARIO_SESION"
    printf '  %sSistema:%s  %-36s %sEncendido:%s %s\n' "$B" "$N" "${SO:0:36}" "$B" "$N" "$ENCENDIDO"
    printf '  %sFecha:%s    %-36s %sUmbrales:%s alerta %s%% · critico %s%%\n' "$B" "$N" "$FECHA" "$B" "$N" "$UMBRAL" "$CRITICO"

    titulo "RECURSOS"
    fila "$(printf '%-14s %s %4s%%  %s  %s' "CPU"     "$(barra "$CPU")"  "$CPU"  "$(etiqueta "$EST_CPU")"  "${G}$NUCLEOS nucleos · carga $CARGA${N}")"
    fila "$(printf '%-14s %s %4s%%  %s  %s' "Memoria" "$(barra "$MEM")"  "$MEM"  "$(etiqueta "$EST_MEM")"  "${G}$MEM_USADA / $MEM_TOTAL MB${N}")"
    fila "$(printf '%-14s %s %4s%%  %s  %s' "Swap"    "$(barra "$SWAP")" "$SWAP" "$(etiqueta "$EST_SWAP")" "${G}$SWAP_USADA / $SWAP_TOTAL MB${N}")"
    cierre

    titulo "DISCOS"
    for d in "${DISCOS[@]}"; do
        IFS='|' read -r m p u t <<< "$d"
        fila "$(printf '%-14.14s %s %4s%%  %s  %s' "$m" "$(barra "$p")" "$p" "$(etiqueta "$(clasificar "$p")")" "${G}$u / $t${N}")"
    done
    cierre

    titulo "SERVICIOS"
    for srv in "${SERV_ESTADO[@]}"; do
        IFS='|' read -r s e <<< "$srv"
        fila "$(printf '%-14s %s' "$s" "$(etiqueta "$e")")"
    done
    cierre

    titulo "SEGURIDAD · EVENTOS NUEVOS EN LOGS"
    fila "${G}Fuente: ${FUENTE}${N}"
    fila "$(printf '%-34s %s%5s%s' "Inicios de sesion correctos"     "$V" "$LOGIN_OK" "$N")"
    fila "$(printf '%-34s %s%5s%s' "Inicios de sesion fallidos"      "$(resaltar "$LOGIN_FALLO" "$A")" "$LOGIN_FALLO" "$N")"
    fila "$(printf '%-34s %s%5s%s' "Intentos con usuario inexistente" "$(resaltar "$USR_INEXISTENTE" "$A")" "$USR_INEXISTENTE" "$N")"
    fila "$(printf '%-34s %s%5s%s' "Contrasena de sudo incorrecta"   "$(resaltar "$SUDO_FALLO" "$A")" "$SUDO_FALLO" "$N")"
    fila "$(printf '%-34s %s%5s%s' "Errores graves del sistema"      "$(resaltar "$ERR_GRAVES" "$R")" "$ERR_GRAVES" "$N")"
    fila "$(printf '%-34s %5s / %s / %s' "Cuentas creadas / borradas / bloq." "$CUENTAS_NUEVAS" "$CUENTAS_BORRADAS" "$CUENTAS_BLOQ")"
    if [[ -n "$IPS_ATAQUE" ]]; then
        fila ""
        fila "${R}■ POSIBLE ATAQUE DE FUERZA BRUTA (>= $FALLOS_IP intentos por IP):${N}"
        while read -r ip n; do fila "$(printf '   %s%-18s %3s intentos fallidos%s' "$R" "$ip" "$n" "$N")"; done <<< "$IPS_ATAQUE"
    elif [[ -n "$IPS" ]]; then
        fila "${G}IPs con intentos fallidos (bajo el umbral): $(tr '\n' ' ' <<< "$IPS")${N}"
    fi
    cierre

    if (( ${#TOOLKIT[@]} > 0 )); then
        titulo "LOGS DEL TOOLKIT"
        for d in "${TOOLKIT[@]}"; do
            IFS='|' read -r m p u t <<< "$d"
            fila "$(printf '%-26s ERROR: %s%3s%s   CRITICAL: %s%3s%s   %sultimo: %s%s' "$m" \
                "$(resaltar "$p" "$A")" "$p" "$N" "$(resaltar "$u" "$R")" "$u" "$N" "$G" "$t" "$N")"
        done
        cierre
    fi

    titulo "TOP 3 PROCESOS (CPU)"
    while read -r pid com cpu mem; do
        fila "$(printf 'PID %-8s %-22.22s CPU %5s%%   MEM %5s%%' "$pid" "$com" "$cpu" "$mem")"
    done < <(ps -eo pid,comm,%cpu,%mem --sort=-%cpu --no-headers | head -3)
    cierre

    local color=$V
    if [[ "$ESTADO" == "ALERTA" ]]; then color=$A; fi
    if [[ "$ESTADO" == "CRITICO" ]]; then color=$R; fi
    printf '\n  %sESTADO GENERAL:%s %s%s %s   %sservicios caidos: %s · eventos criticos: %s%s\n' \
        "$B" "$N" "$color" "$(etiqueta "$ESTADO")" "$N" "$G" "$CAIDOS" "$EVENTOS" "$N"
}

# Guarda el reporte .txt (sin colores), el historico .csv y los eventos en el log
guardar_resultados() {
    mkdir -p "$dir_reportes"
    REPORTE="$dir_reportes/monitoreo_${ESTADO}_$(date +%Y%m%d_%H%M%S).txt"
    sed -E 's/\x1b\[[0-9;]*m//g' <<< "$PANEL" > "$REPORTE"
    if [[ ! -f "$historico" ]]; then
        echo "fecha,host,cpu,memoria,swap,disco_max,servicios_caidos,eventos_criticos,estado" > "$historico"
    fi
    echo "$(date '+%F %T'),$HOST,$CPU,$MEM,$SWAP,$DISCO_MAX,$CAIDOS,$EVENTOS,$ESTADO" >> "$historico"
    # Conserva solo los ultimos 30 reportes
    find "$dir_reportes" -name 'monitoreo_*.txt' -printf '%T@ %p\n' | sort -rn | tail -n +31 | cut -d' ' -f2- | xargs -r rm -f

    registrar "INFO" "Monitoreo: estado=$ESTADO cpu=$CPU% mem=$MEM% disco_max=$DISCO_MAX% servicios_caidos=$CAIDOS eventos=$EVENTOS"
    if [[ -n "$IPS_ATAQUE" ]]; then
        while read -r ip n; do registrar "CRITICAL" "Posible fuerza bruta SSH desde $ip ($n intentos fallidos)"; done <<< "$IPS_ATAQUE"
    fi
    if (( SUDO_FALLO > 0 )); then registrar "WARNING" "Contrasenas de sudo incorrectas: $SUDO_FALLO"; fi
    if (( ERR_GRAVES > 0 )); then registrar "CRITICAL" "Errores graves del sistema detectados: $ERR_GRAVES"; fi
    if (( CAIDOS > 0 ));     then registrar "CRITICAL" "Servicios caidos: $CAIDOS"; fi
    if [[ "$FUENTE" == "no disponible" ]]; then registrar "WARNING" "No se pudo leer $LOG_AUTH ni journalctl (ejecutar con sudo)"; fi
    registrar "INFO" "Reporte guardado en $REPORTE"
}

# ---------------------------------------------------------------- Principal
case "${1:-}" in
    "")          MODO="normal" ;;
    --cron)      MODO="cron" ;;
    --vigilar)   MODO="vigilar"; INTERVALO="${2:-5}"
                 if ! es_numero "$INTERVALO" || (( INTERVALO < 2 || INTERVALO > 3600 )); then
                     printf '%s[X]%s Intervalo invalido: "%s". Usa un numero de 2 a 3600 segundos.\n' "$R" "$N" "$INTERVALO" >&2; exit 2
                 fi ;;
    --ayuda|-h)  mostrar_ayuda; exit 0 ;;
    *)           printf '%s[X]%s Opcion desconocida: "%s". Usa --ayuda.\n' "$R" "$N" "$1" >&2; exit 2 ;;
esac

mkdir -p "$logs_interno"
validar_logint "$logs_interno" "$logs_archivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuario_efectivo" >/dev/null
validar_parametros
registrar "INFO" "Inicio del monitoreo (modo $MODO, umbral $UMBRAL%, critico $CRITICO%)"

if [[ "$MODO" == "vigilar" ]]; then
    trap 'printf "\n%sMonitoreo en vivo detenido.%s\n" "$C" "$N"; registrar "INFO" "Fin del modo vigilar"; exit 0' INT
    ESTADO_ANTERIOR=""
    while true; do
        recolectar
        # En modo en vivo solo se registra en el log cuando el estado cambia
        if [[ "$ESTADO" != "$ESTADO_ANTERIOR" ]]; then
            registrar "WARNING" "Cambio de estado en vivo: ${ESTADO_ANTERIOR:-inicio} -> $ESTADO (cpu=$CPU% mem=$MEM% disco_max=$DISCO_MAX%)"
            ESTADO_ANTERIOR="$ESTADO"
        fi
        PANEL=$(dibujar_panel)
        clear
        printf '%s\n' "$PANEL"
        printf '\n  %sActualizando cada %ss · Ctrl+C para salir%s\n' "$G" "$INTERVALO" "$N"
        sleep "$INTERVALO"
    done
fi

recolectar
PANEL=$(dibujar_panel)
guardar_resultados

if [[ "$MODO" == "normal" ]]; then
    printf '%s\n' "$PANEL"
    printf '\n  %sReporte:%s %s\n  %sLog:%s     %s\n' "$B" "$N" "$REPORTE" "$B" "$N" "$logs_archivo"
    if [[ "$FUENTE" == "no disponible" ]]; then printf '  %s[!] Sin acceso a los logs de seguridad: ejecuta con sudo.%s\n' "$A" "$N"; fi
else
    printf '%s %s %s\n' "$(date '+%F %T')" "$ESTADO" "$REPORTE"
fi

if [[ "$ESTADO" == "OK" ]]; then exit 0; else exit 1; fi
