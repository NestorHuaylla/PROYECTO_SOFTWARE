# KADIR

Aplicación Flutter para segundo de secundaria con microlecciones, práctica, analogías y retos por zonas. El servidor usa Django, PostgreSQL y un proceso ASGI para la API y los avisos de Arena.

- [Guía de Arena](docs/arena.md)
- [Fichas para revisión docente](docs/revision_docente.md)
- [Aprendizaje y tutor](docs/tutor_analogias.md)
- [Validación, incidencias y protocolo del piloto](docs/validacion.md)

## Instalación nueva

Usa PostgreSQL 15 o posterior, Python 3.12 y el SDK de Flutter compatible con el archivo `app/pubspec.lock`. Se necesitan Git, el SDK Android y un JDK compatible con Gradle. Las dependencias de Python están fijadas en `backend/requirements.txt`.

1. Prepara una base vacía con esquema `public` y una cuenta con permisos para crear el esquema de KADIR y ejecutar las migraciones. Para desarrollo local puedes utilizar tu rol propietario.
2. Desde la raíz instala Django y copia el ejemplo de configuración solo si falta el archivo local.

```bash
cd backend
python3.12 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
test -e .env || cp .env.example .env
chmod 600 .env
.venv/bin/python -c 'import secrets; print(secrets.token_urlsafe(64))'
```

3. En `.env` asigna a `SECRET_KEY` el valor generado y completa las variables de conexión. Usa claves distintas para cada entorno. Para desarrollo local con Django Admin, `DEBUG=True` y `KADIR_HTTPS=False`. La autenticación de Google, el tutor y el buscador de videojuegos usan variables opcionales.
4. En una base **vacía**, usa la conexión de PostgreSQL definida en `.env` para cargar [el esquema completo](backend/sql/instalacion_nueva.sql). Incluye las tablas del proyecto, funciones, restricciones, tres niveles, una zona y doce temas. El archivo histórico `001_progreso_y_analogias.sql` ya está integrado. **No ejecutes ninguno de esos dos archivos sobre la EC2 actual**.

```bash
.venv/bin/python -B manage.py dbshell -- -v ON_ERROR_STOP=1 -f sql/instalacion_nueva.sql
.venv/bin/python -B manage.py migrate --noinput
.venv/bin/python -B manage.py check
.venv/bin/python -B manage.py createsuperuser
.venv/bin/python -B manage.py preparar_aprendizaje --aplicar
.venv/bin/python -m uvicorn config.asgi:application --host 127.0.0.1 --port 8000 --workers 1 --lifespan off
```

Para desarrollo puedes usar `manage.py runserver` y la sincronización HTTP. En ASGI los archivos estáticos de administración se sirven desde un proxy después de `manage.py collectstatic`. Las tablas educativas usan `managed=False`. Las migraciones estándar de Django crean las tablas de administración, autenticación y sesiones.

5. En otra terminal, con emulador Android y el servidor local en ejecución, inicia Flutter.

```bash
cd app
flutter pub get
flutter run --dart-define=KADIR_API_URL=http://10.0.2.2:8000/api
```

Para un teléfono por USB en desarrollo usa `adb reverse tcp:8000 tcp:8000` y la URL `http://127.0.0.1:8000/api`. La APK de validación usa HTTPS.

## Contenido y roles

En el panel `/admin/`, el administrador autorizado prepara los temas y las microlecciones. Las cuentas estudiantiles de la app no tienen acceso al panel. Genera el primer administrador de tu instalación en una consola privada con `manage.py createsuperuser`. Utiliza la cuenta administrativa del sitio únicamente para esa tarea y asigna al responsable de contenidos los permisos de consulta, alta y modificación de temas, microlecciones, ejercicios y alternativas.

El comando `preparar_aprendizaje --aplicar` crea borradores y omite los temas que ya tienen material. Con la aprobación docente registrada por tema, comprueba cada solución y explicación y activa su ejercicio. Marca el tema como revisado y publica su microlección al final. Arena requiere alternativas completas y exactamente una respuesta correcta. Para retirar una clase, desmarca su publicación.

Para crear el primer administrador en la EC2 ya instalada, entra en tu sesión SSH y ejecuta los siguientes comandos. Django solicitará la contraseña de forma interactiva. No la guardes en el repositorio ni la compartas por chat.

```bash
cd ~/PROYECTO_SOFTWARE/backend
venv/bin/python -B manage.py createsuperuser
```

## EC2 y comunicaciones

La instalación de diciembre utiliza `~/PROYECTO_SOFTWARE/backend`, `venv`, `kadir.service` y Nginx. La cuenta de servicio en PostgreSQL se llama `kadir_web` y carece de privilegios de superusuario. Para el mantenimiento del esquema utiliza el propietario. La aplicación se conecta por HTTPS y WSS al puerto 443. Nginx sustituye las cabeceras del proxy y conecta con Uvicorn por `127.0.0.1:8000`. El modo de depuración debe permanecer desactivado. Mantén `ALLOWED_HOSTS` restringido y `KADIR_HTTPS=True` detrás de este proxy.

Las configuraciones de referencia están en [Nginx](backend/deploy/kadir-nginx.conf) y [systemd](backend/deploy/kadir-asgi.conf). Adapta las rutas, el nombre del servidor y los certificados si cambia el entorno. Para desplegar cambios verifica las dependencias antes de reiniciar. Mantén un respaldo y revisa `git status` antes de integrar código nuevo en la EC2.

```bash
cd ~/PROYECTO_SOFTWARE/backend
venv/bin/python -B manage.py check
venv/bin/python -B manage.py migrate --check
sudo nginx -t
sudo systemctl restart kadir
systemctl is-active kadir nginx postgresql
```

### Sesiones en Android

Desde la APK 1.0.4, el registro y el ingreso con contraseña o Google guardan la credencial de renovación en el almacenamiento cifrado de Android. La contraseña, el perfil y el JWT de acceso no se escriben en ese registro. Tras actualizar desde una versión anterior hay que entrar una vez.

Al abrir la app, KADIR comprueba la sesión durante la pantalla de carga. Si falta conexión, permite reintentar o cerrar sesión. Si una petición recibe un 401, la app renueva el acceso y repite esa petición una vez. El servidor conserva el plazo de 12 horas para el acceso.

La renovación automática del plazo de 30 días requiere desplegar también el código actualizado de `apps.users`. No requiere migraciones nuevas. Con `renovacion_id`, cada renovación válida entrega otro refresh y extiende el vencimiento de la misma sesión. Si se pierde la respuesta, repetir la misma operación recupera ese refresh sin extender el plazo de nuevo. La app también admite la respuesta del servidor anterior, cuyo vencimiento sigue fijo en 30 días desde el ingreso.

El cierre de sesión invalida el acceso y la renovación del dispositivo mediante `django_session`. Programa la limpieza de sesiones vencidas con `venv/bin/python -B manage.py clearsessions`. Si se corta la red al cerrar, la app limpia las credenciales locales y avisa si el servidor no confirmó la revocación.

## APK para el piloto

El certificado privado de piloto corresponde a la IP de la EC2 y vence el **12 de junio de 2027**. La clave privada permanece en el servidor. Para conocer el certificado desde una terminal SSH confiable utiliza el siguiente comando y conserva únicamente su salida pública en la variable local `KADIR_TLS_CERT`.

```bash
sudo openssl x509 -in /etc/pki/kadir/piloto.crt -outform DER | base64 -w0
```

Desde la raíz del proyecto, con la variable disponible en tu terminal local, compila la APK.

```bash
cd app
flutter build apk --release --target-platform android-arm64 --build-number=2 --build-name=1.0.1 \
  --dart-define=KADIR_API_URL=https://3.18.3.0/api \
  --dart-define=KADIR_TLS_CERT="${KADIR_TLS_CERT:?Falta el certificado público del piloto}"
```

La salida se encuentra en `app/build/app/outputs/flutter-apk/app-release.apk`. Esta versión usa la firma de desarrollo del proyecto. Para una cadena TLS pública basta con indicar su URL HTTPS mediante `KADIR_API_URL`. Un cambio de IP o de certificado privado exige recompilar la APK con la configuración nueva. Un navegador sin la confianza instalada puede advertir sobre el certificado privado. No introduzcas credenciales si la identidad del servidor no está verificada.

Si AAPT2 agota el tiempo en el portátil del piloto, se comprobó la compilación con estos ajustes de sesión en Bash. Úsalos en la terminal de compilación antes del comando anterior, con Android Build Tools 36.0.0 en la ruta indicada. Se restablecerán al cerrar esa terminal.

```bash
export GRADLE_OPTS='-Dorg.gradle.daemon=false -Dorg.gradle.workers.max=1 -Dorg.gradle.parallel=false "-Dorg.gradle.jvmargs=-Xmx896m -XX:MaxMetaspaceSize=384m -XX:ReservedCodeCacheSize=96m -XX:+UseSerialGC -XX:ActiveProcessorCount=2"'
```

Para seleccionar también AAPT2 del SDK y evitar un proceso de Kotlin separado, antepón `env 'ORG_GRADLE_PROJECT_android.aapt2FromMavenOverride=/opt/android-sdk/build-tools/36.0.0/aapt2' 'ORG_GRADLE_PROJECT_kotlin.compiler.execution.strategy=in-process'` al comando `flutter build apk`.
