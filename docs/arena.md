# Arena de KADIR

Para instalar la versión de piloto en la EC2 o generar su APK, consulta la [guía de instalación y TLS](../README.md). Los comandos de arranque local que siguen sirven para desarrollo.

En **Inicio → Arena**, el estudiante elige una zona del catálogo y un tema. La zona queda en su perfil y no requiere GPS. Arena busca a otro estudiante de la misma zona, tema y nivel. En **Mis resultados** se pueden abrir los últimos 20 retos terminados.

## Qué se necesita para jugar

- Una cuenta de estudiante activa, con perfil y una zona activa.
- Un tema activo con `revisado_docente=True`, una microlección publicada y al menos un ejercicio activo con enunciado. Cada ejercicio necesita dos o más alternativas con texto, códigos distintos y una sola respuesta correcta.
- El esquema de PostgreSQL que ya usa KADIR. Arena reutiliza las tablas existentes y el disparador `kadir_resultado_arena` del archivo [001_progreso_y_analogias.sql](../backend/sql/001_progreso_y_analogias.sql). No vuelvas a ejecutar ese archivo si ya se aplicó.

Si faltan preguntas, se puede guardar la zona. La búsqueda se habilita al seleccionar una zona y un tema disponible. Para ver los borradores iniciales pendientes de crear, ejecuta `.venv/bin/python -B manage.py preparar_aprendizaje` desde `backend`. Sin argumentos solo muestra una vista previa. El comando omite los temas que ya tienen microlecciones. Publicar contenido con ese comando no marca un tema como revisado por el docente.

## Conexión y arranque

Antes de iniciar la versión nueva, instala sus dependencias en el entorno virtual del backend. En una instalación que usa `venv` en lugar de `.venv`, sustituye ese directorio en los comandos.

```bash
cd backend
.venv/bin/python -m pip install -r requirements.txt
.venv/bin/python -B manage.py check
.venv/bin/python -m uvicorn config.asgi:application --host 127.0.0.1 --port 8000 --workers 1
```

El último comando inicia el servidor local. Si ya hay otro servidor escuchando en ese puerto, usa un puerto libre o actualiza el servicio existente al desplegar. La configuración del piloto utiliza un solo proceso ASGI porque los avisos de [Django Channels](https://channels.readthedocs.io/en/stable/topics/routing.html) se distribuyen en memoria. Las partidas se guardan en la base de datos. Con varios procesos se necesitaría una capa de canales compartida para distribuir los avisos.

Para conectar el emulador de Android al servidor local del puerto 8000, abre otra terminal en la raíz del proyecto y ejecuta estos comandos.

```bash
cd app
flutter run --dart-define=KADIR_API_URL=http://10.0.2.2:8000/api
```

Para acceder a una API pública, configura `KADIR_API_URL` con HTTPS y la ruta final `/api` sin barra adicional. El proxy debe enviar `/api/` y `/ws/arena/` al servicio ASGI, admitir WebSocket y conservar la cabecera `Authorization`. Arena evita enviar credenciales a una IP pública por HTTP. Para desarrollo también se puede usar un túnel local y configurar el puerto reenviado.

## Reglas de la partida

| Requisito | Comportamiento |
| --- | --- |
| RF05 | La zona se guarda en el perfil. Para cambiarla hay que cancelar la búsqueda o terminar el reto. |
| RF13 | Se recupera la sesión activa si ya existe. El servidor coordina el emparejamiento con bloqueos de usuario, zona y sala en PostgreSQL. |
| RF14 | Ambos jugadores reciben las mismas preguntas, una por vez, hasta cinco. El reloj del servidor avanza cuando ambos responden o al agotarse el plazo. Cada acierto suma los puntos base del ejercicio. |
| RF15 | Tras `ARENA_ESPERA_SEG` segundos (30 por defecto), el estudiante tiene 60 segundos para aceptar al rival simulado. Se identifica en pantalla y usa la configuración activa del nivel o reglas predeterminadas de tiempo y acierto. |
| RF16 | Al terminar se muestran ambos puntajes, el resultado, las respuestas propias y la explicación disponible. PostgreSQL acredita los puntos de cada estudiante al cerrar la partida. |
| RNF06 | Si se corta la conexión, la app recupera el estado desde Django y usa el mismo identificador al reenviar una respuesta. El reloj sigue en marcha. Si ambos salen, el servidor procesa los vencimientos en la siguiente consulta de la partida. |

## Interfaz de Django

Se usa el JWT de la sesión en la cabecera `Authorization: Bearer <token>`. Las rutas HTTP de la tabla parten de `/api/arena/`.

| Método | Ruta | Uso |
| --- | --- | --- |
| GET | `inicio/` | Consultar zona, nivel, catálogo y sesión activa. |
| GET, PUT | `zonas/` | Listar las zonas activas o guardar `id_zona`. |
| POST | `emparejar/` | Buscar con `id_tema`. Para aceptar al simulado, añadir `contra_bot=true` e `id_sesion` de la búsqueda. |
| GET | `sesiones/<id>/` | Consultar el estado confirmado de un reto propio. |
| POST | `sesiones/<id>/cancelar/` | Cancelar una búsqueda en espera. |
| POST | `responder/` | Enviar `id_sesion_pregunta`, `respuesta_enviada` (código de alternativa) y `client_request_uuid`. Un 409 por pregunta cerrada incluye el estado vigente. |
| GET | `historial/` | Consultar los resultados del estudiante. |

El WebSocket `/ws/arena/<id>/` comprueba el JWT y la pertenencia a la partida. Al conectarse y tras confirmar cambios, envía `{"evento":"actualizar"}`. La app consulta entonces la sesión por HTTP. Si el canal no está disponible, mantiene consultas periódicas.

## Verificación local

Desde la raíz del proyecto, las pruebas de Django usan SQLite en memoria. No requieren levantar otro PostgreSQL.

```bash
cd backend
DB_NAME='' .venv/bin/python -B manage.py test apps.arena apps.learning apps.users
cd ../app
dart analyze lib test
flutter test --no-pub
```

Antes del piloto, verifica con dos cuentas del mismo nivel y contenido aprobado que ambas reciban la misma pregunta y que el puntaje de cada perfil se acredite una sola vez. Corta la conexión durante un envío, reconecta y revisa el historial. Repite la búsqueda sin rival para comprobar la oferta del simulado. Las pruebas en memoria no ejercitan los bloqueos ni los disparadores de PostgreSQL.
