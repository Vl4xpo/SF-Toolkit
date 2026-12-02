#!/usr/bin/env bash

set -Eeuo pipefail

archivo="${1:-}"
FECHA="$(date +%F_%H-%M-%S)"

usuario_efectivo="$(id -un)"
USUARIO_SESION="${SUDO_USER:-$USER}"

NOMBRE_SCRIPT="$(basename "${BASH_SOURCE[0]}")"
UBICACION_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UBICACION_TRABAJO="$(dirname "$UBICACION_SCRIPT")"

carpeta_backup="$UBICACION_TRABAJO/backups"
archivo_backup="$carpeta_backup/backup-$FECHA.tar.gz"
archivo_temporal="${archivo_backup}.tmp"

declare logs_interno="$UBICACION_TRABAJO/logs"
declare ruta_funciones="$UBICACION_TRABAJO"
declare logs_archivo="$logs_interno/backups.log"

source "$ruta_funciones/config/funcion-log.sh"
source "$ruta_funciones/config/validador_logsinterno.sh"


# Para verifica y manejar errores con los logs con trap
manejar_error() {
    local linea="$1"
    local comando="$2"
    if [[ -d "$logs_interno" ]]; then
        log_mensaje "ERROR" "$logs_archivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuario_efectivo" "Fallo en linea ${linea}: ${comando}"
    fi
}
trap 'manejar_error "${LINENO}" "${BASH_COMMAND}"' ERR


# Validar que la capeta tenga los pemiosos necesaios
validar_carpeta_backup() {
    local di_bk="$1"

    # Que el diectoio este obvio
    if [[ ! -d "$di_bk" ]]; then
        mkdir -p "$di_bk"
        log_mensaje "WARNING" "$logs_archivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuario_efectivo" \
            "Carpeta backups ceada: $di_bk"
    fi

    # Los permisos
    if [[ ! -r "$di_bk" || ! -w "$di_bk" || ! -x "$di_bk" ]]; then
        log_mensaje "ERROR" "$logs_archivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuario_efectivo" \
            "Permisos insuficientes en: $di_bk"
        printf "Error: permisos insuficientes en la carpeta de backups.\n" >&2
        return 1
    fi

    log_mensaje "DEBUG" "$logs_archivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuario_efectivo" \
        "Carpeta backups validada: $di_bk"
}
# Una funcion para valida que la lista
# Sea leible , es un file y contenga infomacion
validar_archivo_lista() {
    local lista="$1"
    if [[ -z "$lista" || ! -f "$lista" || ! -r "$lista" ]]; then
        log_mensaje "ERROR" "$logs_archivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuario_efectivo" "Achivo de lista invalido o no legible: '${lista}'"
        printf "Error: debes indica un achivo de utas legible (ej. ./scipts/%s lista.txt)\n" "$NOMBRE_SCRIPT" >&2
        exit 2
    fi

    if [[ ! -s "$lista" ]]; then
    log_mensaje "ERROR" "$logs_archivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuario_efectivo" \
        "El achivo de lista está vacío: $lista"
    printf "Error: el achivo de lista está vacío.\n" >&2
    exit 2
fi
}

# Valida logs primeo y luego capeta de backups
validar_logint "$logs_interno" "$logs_archivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuario_efectivo"
validar_carpeta_backup "$carpeta_backup" "$logs_archivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuario_efectivo"
validar_archivo_lista "$archivo"

# Veifica espacio libre minimo (100 MB = 102400 KB)
# Solo verifica que exista espacio paa realiza el backup
espacio_libre_kb="$(df -Pk "$carpeta_backup" | awk 'NR==2 {print $4}')"
if [[ -z "$espacio_libre_kb" || "$espacio_libre_kb" -lt 102400 ]]; then
    log_mensaje "ERROR" "$logs_archivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuario_efectivo" "Espacio insuficiente en $carpeta_backup (${espacio_libre_kb:-0} KB libes)"
    printf "Error: espacio insuficiente en disco paa genea el backup.\n" >&2
    exit 3
fi

# Genear respaldo desde lista (-T)
# Apartado de genera lista
# Lanzar el tar con el -T hacia el file y el mini epote como logs
printf "Geneando backup en %s...\n" "$archivo_backup"
log_mensaje "INFO" "$logs_archivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuario_efectivo" "Iniciando backup desde '$archivo' hacia '$archivo_backup'"

# Genea el backup
# Aunque falle elimina el archivo temporal generado por el tema
# de espacio (digamos)

if tar -czf "$archivo_temporal" -T "$archivo"; then
    mv -- "$archivo_temporal" "$archivo_backup"
else
    rm -f -- "$archivo_temporal"
    log_mensaje "ERROR" "$logs_archivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuario_efectivo" \
        "Falló la generación del backup"
    exit 1
fi

tamano_bk="$(du -h "$archivo_backup" | awk '{print $1}')"
# Solo paa comprobar integidad
gzip -t "$archivo_backup"
log_mensaje "INFO" "$logs_archivo" "$NOMBRE_SCRIPT" "$USUARIO_SESION" "$usuario_efectivo" "Backup geneado exitosamente: $archivo_backup ($tamano_bk)"
printf "Backup geneado (%s): %s\n" "$tamano_bk" "$archivo_backup"
