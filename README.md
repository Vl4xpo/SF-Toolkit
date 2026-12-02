# Scripts de gestión
Estos scripts permiten el desarrollo de tareas con la finalidad
de resolver problemas o facilitar procesos. 
*Digamos - agrupados como una toolkit basica*

### **Decision de diseño**
- **Filosofia Unix** : *Cada script tiene una responsabilidad buscando facilitar actividades , lectura y mantenimiento sin dependencias pesadas en su mayoria.*
- **Sin flags complejas** : *Busca la ejecución directa , predecible y auditable* a excepcion de `sistema_monitoreo.sh`

## Configuracion rápida
1. Clonar repositorio:
```
git clone https://github.com/Vl4xpo/SF-Toolkit.git
cd SF-Toolkit
```

2. Dar permisos de ejecución a los scripts:
```
chmod +x scripts/*.sh
```

## Uso de scripts:
### 1. auto_backups.sh
El script requiere de un archivo como argumento con la ruta de los archivos o directorios a comprimir
y realizar el backup
```
./auto_backups.sh [archivo-directorios.txt]
```

### 2. sistema_monitoreo.sh
El script sistema_monitoreo.sh supervisa los recursos del servidor (CPU, memoria, disco), verifica los servicios activos y analiza los registros de seguridad. Finalmente, genera un reporte con el estado del sistema.
```
bash scripts/sistema_monitoreo.sh
```
### 3. crear-usuarios.sh
Crear usuarios a partir de un esquema de JSON con *usuario* , *grupo* y *crear home*

```
./crear-usuarios.sh [archivo].json
```
**NOTA: En el directorio `ejemplo-archivo/archivo-crear.json` es un ejm claro de como seria

```
# Esquema JSON que leera y validara
{
  "users": [
    {
      "username": "name",
      "groups": "grupo1,grupo2",
      "create_home": true
    }
  ]
}
```

### 4. bloquear-usuarios.sh
Bloquear usuarios a partir de un archivo JSON con un esquema que solo requiere de `username` (usuarios) ya que usa `usermod --lock`

```
./bloquear-usuarios.sh [archivo].json
```
**NOTA: En el directorio `ejemplo-archivo/archivo-bloquear.json` es un ejm claro de como seria

```
# Esquema JSON que usara
{
  "users": [
    { "username": "name" },
    { "username": "name2" }
  ]
}
```

### 5. eliminar-usuarios.sh
Elimina usuarios y elimina sus tareas para evitar tener procesos zombie usando `usermod --lock` y señales con pkill `-TERM` y `-KILL` para usar `usedel`

```
./eliminar-usuarios.sh [archivo].json
```

```
# Esquema JSON que usara
{
  "users": [
    { "username": "name",
      "delete_home": true
    },
    { "username": "name2",
      "delete_home": false
    }
  ]
}
```

## Estructura del proyecto
```
SF-Toolkit
├── config/
│   ├── settings.env      # variables generales o parametros entre scripts
│   ├── funcion-log.sh    
│   ├── validador_json.sh
│   ├── validador_logsinterno.sh
│   ├── validador_usuario.sh
│   
├── ejemplo-archivo/      # Ejemplo para los scripts
├── scripts/
│   ├── auto_backups.sh         
│   ├── bloquear-usuarios.sh  
│   ├── crear-usuarios.sh
│   ├── eliminar-usuarios.sh
│   ├── sistema_monitoreo.sh
|
└── logs/                 # Salida histórica de cada ejecución
    ├── reportes/      # Reporte generado por sistema_monitoreo

```

## Requisitos
**Solo para los scripts de gestión de usuarios**: `crear-usuario.sh` - `bloquear-usuarios.sh` - `eliminar-usuarios.sh`
- `bash` (4.0+) o `bash` (>5.2.20)
- Dependencias : `jq` - Para lectura y manipulación con `useradd` , `usermod` y `userdel`
