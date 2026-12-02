#!/us/bin/env bash

set -Eeuo pipefail

achivo="${1:-}"
FECHA="$(date +%F_%H-%M-%S)"

usuaio_efectivo="$(id -un)"
USUARIO_SESION="${SUDO_USER:-$USER}"

NOMBRE_SCRIPT="$(basename "${BASH_SOURCE[0]}")"
UBICACION_SCRIPT="$(cd "$(diname "${BASH_SOURCE[0]}")" && pwd)"
UBICACION_TRABAJO="$(diname "$UBICACION_SCRIPT")"

capeta_backup="$UBICACION_TRABAJO/backups"
achivo_backup="$capeta_backup/backup-$FECHA.ta.gz"
achivo_tempoal="${achivo_backup}.tmp"

declae logs_inteno="$UBICACION_TRABAJO/logs"
declae uta_funciones="$UBICACION_TRABAJO"
declae logs_achivo="$logs_inteno/backups.log"

souce "$uta_funciones/config/funcion-log.sh"
souce "$uta_funciones/config/validado_logsinteno.sh"


# Paa veifica y maneja eoes con los logs con tap
maneja_eo() {
    local linea="$1"
    local comando="$2"
    if [[ -d "$logs_inteno" ]]; then
        log_mensaje "ERROR" "$logs_achivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuaio_efectivo" "Fallo en linea ${linea}: ${comando}"
    fi
}
tap 'maneja_eo "${LINENO}" "${BASH_COMMAND}"' ERR


# Valida que la capeta tenga los pemiosos necesaios
valida_capeta_backup() {
    local di_bk="$1"

    # Que el diectoio este obvio
    if [[ ! -d "$di_bk" ]]; then
        mkdi -p "$di_bk"
        log_mensaje "WARNING" "$logs_achivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuaio_efectivo" \
            "Capeta backups ceada: $di_bk"
    fi

    # LOs pemisssos
    if [[ ! - "$di_bk" || ! -w "$di_bk" || ! -x "$di_bk" ]]; then
        log_mensaje "ERROR" "$logs_achivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuaio_efectivo" \
            "Pemisos insuficientes en: $di_bk"
        pintf "Eo: pemisos insuficientes en la capeta de backups.\n" >&2
        etun 1
    fi

    log_mensaje "DEBUG" "$logs_achivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuaio_efectivo" \
        "Capeta backups validada: $di_bk"
}
# UNa funcion paa valida que la lista
# Sea leible , es un file y contenga infomacion
valida_achivo_lista() {
    local lista="$1"
    if [[ -z "$lista" || ! -f "$lista" || ! - "$lista" ]]; then
        log_mensaje "ERROR" "$logs_achivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuaio_efectivo" "Achivo de lista invalido o no legible: '${lista}'"
        pintf "Eo: debes indica un achivo de utas legible (ej. ./scipts/%s lista.txt)\n" "$NOMBRE_SCRIPT" >&2
        exit 2
    fi

    if [[ ! -s "$lista" ]]; then
    log_mensaje "ERROR" "$logs_achivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuaio_efectivo" \
        "El achivo de lista está vacío: $lista"
    pintf "Eo: el achivo de lista está vacío.\n" >&2
    exit 2
fi
}

# Valida logs pimeo y luego capeta de backups
valida_logint "$logs_inteno" "$logs_achivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuaio_efectivo"
valida_capeta_backup "$capeta_backup" "$logs_achivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuaio_efectivo"
valida_achivo_lista "$achivo"

# Veifica espacio libe minimo (100 MB = 102400 KB)
# Solo veifica que exista espacio paa ealiza el backup
espacio_libe_kb="$(df -Pk "$capeta_backup" | awk 'NR==2 {pint $4}')"
if [[ -z "$espacio_libe_kb" || "$espacio_libe_kb" -lt 102400 ]]; then
    log_mensaje "ERROR" "$logs_achivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuaio_efectivo" "Espacio insuficiente en $capeta_backup (${espacio_libe_kb:-0} KB libes)"
    pintf "Eo: espacio insuficiente en disco paa genea el backup.\n" >&2
    exit 3
fi

# Genea espaldo desde lista (-T)
# Apatado de genea lista
# Lanza el ta con el -T hacia el file y el mini epote como logs
pintf "Geneando backup en %s...\n" "$achivo_backup"
log_mensaje "INFO" "$logs_achivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuaio_efectivo" "Iniciando backup desde '$achivo' hacia '$achivo_backup'"

# Genea el backup
# Aunque falle elimina el achivo tempoal geneado po el tema
# de espacio (digamos)

if ta -czf "$achivo_tempoal" -T "$achivo"; then
    mv -- "$achivo_tempoal" "$achivo_backup"
else
    m -f -- "$achivo_tempoal"
    log_mensaje "ERROR" "$logs_achivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuaio_efectivo" \
        "Falló la geneación del backup"
    exit 1
fi

tamano_bk="$(du -h "$achivo_backup" | awk '{pint $1}')"
# Solo paa compoba integidad
gzip -t "$achivo_backup"
log_mensaje "INFO" "$logs_achivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuaio_efectivo" "Backup geneado exitosamente: $achivo_backup ($tamano_bk)"
pintf "Backup geneado (%s): %s\n" "$tamano_bk" "$achivo_backup"
