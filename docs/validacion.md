# Verificación de KADIR y guion del piloto

**Corte del 14 de diciembre de 2026, hora de Lima.** La matriz sigue los apartados 11 y 16 del Plan de Proyecto Corregido. Las mediciones técnicas y las tareas pendientes del piloto se registran por separado.

## Alcance de la revisión de integridad

Se revisaron los 17 RF y los 9 RNF de `Plan_de_Proyecto_CORREGIDO-1.pdf`. Al comenzar, las huellas del código del backend en EC2 coincidían con las de la versión base del repositorio. Esa versión pasó 42 pruebas de Django. Los casos nuevos detectaron defectos de registro, acceso, edición y consulta de retos. **Las correcciones se desplegaron el 14 de diciembre de 2026 a las 11:50, hora de Lima.** La actualización incluyó ocho archivos de backend. No se modificaron la APK, el entorno de configuración ni la base de producción.

Tras reiniciar KADIR se verificaron las huellas de los 68 archivos de backend y los servicios Django, Nginx y PostgreSQL. El catálogo respondió por TLS 1.3 con 12 temas y ninguna clase publicada. Las rutas de perfil, progreso y Arena rechazaron solicitudes anónimas con 401. La conexión WebSocket sin sesión recibió 403. El panel redirigió al acceso y sirvió sus recursos estáticos. Se confirmó el rechazo de áreas vacías y contraseñas de solo espacios en una transacción de lectura. El respaldo de los archivos anteriores se conserva en la EC2 en `~/kadir-respaldos/backend-antes-correcciones-20261214T165055Z.tar.gz`.

| Prioridad | Hallazgo reproducido | Comportamiento verificado con la corrección |
| --- | --- | --- |
| Alta · RF01 y RF02 | El registro admitía contraseñas de espacios y podía reemplazar silenciosamente un identificador duplicado. Un alias anterior podía bloquear el inicio de otra cuenta. | Se rechazan entradas vacías y duplicados enviados. El identificador tiene prioridad sobre el alias. Se mantiene la generación automática si se omite el identificador y la opción manual está desactivada. |
| Alta · RF14 y RF16 | Una pregunta podía cambiar entre dos respuestas. El historial podía mostrar la versión nueva o fallar si el tema ya no existía. | Si el panel cambia el ejercicio después del inicio, la siguiente consulta cancela el reto en curso. Las partidas cerradas conservan el puntaje y la evaluación registrados. Una referencia nula se muestra como «Tema retirado». |
| Alta · RF17 | Marcar una alternativa como correcta antes de desmarcar la anterior en la base podía provocar un conflicto de unicidad. | La actualización de las alternativas se guarda en una transacción. Se verificaron el cambio de respuesta, el intercambio de letras y la retirada y reactivación del ejercicio. |
| Media · RF06 y RF17 | El panel permitía activar temas con un área que la app no reconoce. | El administrador ofrece las tres áreas que muestra Flutter y exige una para los temas activos. |

**Límite del historial.** El esquema guarda el código elegido, el acierto y los puntos. Si el contenido cambia o se desactiva, se identifica la versión original como no disponible para evitar atribuir al estudiante el texto nuevo. Una eliminación física en cascada puede borrar el detalle asociado. Para conservar los resultados, desactiva los ejercicios y retira la publicación de las clases desde el panel.

## Matriz de trazabilidad

| Código | Comprobación y evidencia | Resultado o trabajo pendiente |
| --- | --- | --- |
| RF01 | Alta, campos vacíos, duplicados con y sin marca manual, contraseña con hash. `apps.users.tests` | Corrección probada y desplegada. |
| RF02 | Credenciales correctas e incorrectas, alias e identificador de cuentas distintas | Corrección probada y desplegada. |
| RF03 | Dos sesiones, renovación, revocación y salida sin conexión. `apps.users.tests`, `session_test.dart` | Revocación confirmada con red. Sin red solo se confirma la salida local. |
| RF04 | Perfil con alias, nivel, XP, racha y zona. `session_test.dart`, `apps.users.tests` | Datos verificados en API y widget. |
| RF05 | Guardar la zona y bloquear su cambio durante la búsqueda. `apps.arena.tests` | Aprobado sin GPS. |
| RF06 | Área, dificultad, apertura de microlecciones y recuperación del avance. `learning_test.dart` y `apps.learning.test_progress` | Pruebas automatizadas aprobadas con tres niveles y dos áreas. Pendiente repetir con el catálogo del piloto y contenido revisado. |
| RF07 | Microlecciones publicadas y ejercicios activos. `apps.learning.test_progress` | Filtro aprobado. Doce borradores esperan revisión docente. |
| RF08 | Reenvío del mismo intento en PostgreSQL y aislamiento. `test_progress` y ensayo | Se registra una sola recompensa. |
| RF09 | Corrección y explicación vinculada al ejercicio. `test_progress` | API verificada. Revisar pertinencia con el docente. |
| RF10 | Cerrar sesión, volver a entrar y comprobar inscripción y avance. Ensayo en PostgreSQL | Progreso recuperado. |
| RF11 | Dos aciertos, 140 a 150 XP y nivel 2. Cierre de 10 retos | Una recompensa por evento. |
| RF12 | Repetición el mismo día, día consecutivo y día omitido en Lima | Rachas de 3 y 1 día verificadas en PostgreSQL. |
| RF13 | Veinte clientes, diez parejas, exclusión por nivel, tema y zona | Emparejamiento concurrente verificado. |
| RF14 | Servidor controla reloj, orden y marcador. `apps.arena.tests` y ensayo | Cierre de 10 partidas y rechazo de envíos tardíos. Cancelación por edición probada en la copia aislada. |
| RF15 | Espera, aceptación e identificación del simulado. `arena_test.dart`, `apps.arena.tests` | Pruebas aprobadas. Falta observación en piloto. |
| RF16 | Ambos puntajes, revisión e historial. `arena_test.dart`, `apps.arena.tests` | Marcador y resultado de partidas previas verificados después de editar la pregunta. |
| RF17 | Django Admin, formularios con opciones incompletas y cambios en catálogo | Panel probado con PostgreSQL aislado. Falta el primer administrador real y la revisión docente. |
| RNF01 | TLS 1.3, verificación del certificado en Dart, contraseña con hash, HTTPS/WSS | Certificado privado de piloto. Renovar o reemplazar antes de su vencimiento. |
| RNF02 | Acceso a perfil y Arena sin sesión, rol incorrecto, sesiones ajenas y administración | API privada devuelve 401 sin JWT. WebSocket anónimo rechazado con 403. Verificar con el rol de administrador en el piloto. |
| RNF03 | Zona manual, alias sin credenciales del rival, manifiesto Android | Sin permiso de ubicación. |
| RNF04 | 95 % de las consultas en hasta 2 s | Meta alcanzada en red local de EC2. Repetir desde la red del piloto. |
| RNF05 | 95 % de eventos de reto en hasta 1 s | Meta alcanzada en red local de EC2. Repetir desde los dispositivos. |
| RNF06 | Corte de red, retorno, reenvío y caducidad | Pruebas automatizadas aprobadas. Repetir corte físico durante un envío. |
| RNF07 | Participantes completan el recorrido sin ayuda | Pendiente, mínimo cinco participantes y 80 % de éxito. |
| RNF08 | Instalación, flujo y legibilidad en dos Android | Instalación y arranque confirmados en un Samsung. Pendientes el segundo equipo y el recorrido completo en ambos. |
| RNF09 | Instalación y pruebas reproducibles | Esquema nuevo, migraciones y dependencias probadas en entorno aislado. Falta repetir la instalación completa en un equipo limpio. |

### RF06 · Exploración y selección de temas

El nivel del catálogo es la dificultad que el administrador asigna al tema. Los puntos del estudiante determinan su nivel de perfil por separado. En un área con varias dificultades, el temario ofrece «Todos» y un filtro por cada nivel disponible. Si hay una sola dificultad, se indica en cada tarjeta.

**Resultados del 14 de diciembre de 2026.** En [Flutter](../app/test/learning_test.dart) se usaron respuestas simuladas de la API y dos tamaños de pantalla. En el escenario de Matemática se abrió la segunda clase del nivel 2 con un ejercicio resuelto de dos. Al regresar se conservó el filtro. Tras resolver el segundo ejercicio y volver a abrir la aplicación, el temario recuperó ambos aciertos con un solo envío nuevo. Se comprobó también el cambio de catálogo con texto ampliado al 150 % en 320 × 568.

En [Django](../backend/apps/learning/test_progress.py) se usó una base temporal. El catálogo excluyó un tema retirado, las clases de otro tema y una clase en borrador. Al cambiar de área y volver, la inscripción conservó un acierto de dos sin duplicar el intento. El formulario de administración rechazó niveles vacíos, cero y negativos en temas activos.

La primera medición del catálogo del piloto registró 12 temas de nivel 1. La consulta posterior agotó el tiempo de conexión. Los resultados con datos de prueba no acreditan que haya contenido de varios niveles publicado en el piloto.

Para comprobar el recorrido en el piloto, usa una cuenta de ensayo y contenido aprobado. Anota la versión de la APK, el dispositivo, la fecha y la red.

1. Elige un área con temas de al menos dos niveles. Filtra por uno de ellos, comprueba los títulos y vuelve a «Todos». El filtro por sí solo debe dejar el avance intacto.
2. Toca un tema con dos microlecciones publicadas y ejercicios activos. Comprueba que se abre la clase del tema elegido y que los borradores no aparecen. Resuelve correctamente el primer ejercicio y anota el avance.
3. Vuelve con «Temario» o con Atrás de Android. Comprueba el filtro y el avance. Entra en otro tema de otra área y regresa al primero. Debe abrirse la primera actividad pendiente, sin sumar otra vez los puntos.
4. Cierra y vuelve a abrir la aplicación. Confirma el progreso de cada tema en la misma cuenta. Guarda capturas del temario filtrado, de la clase y del avance recuperado. Registra cualquier diferencia con el resultado esperado.

La guía local «Practicar sin guardar» no acredita este recorrido. La validación en el piloto requiere clases publicadas en el servidor.

## Evidencia de la versión 1.0.1

El análisis de Dart quedó sin incidencias. Pasaron 40 pruebas de Flutter y 50 pruebas de Django con las correcciones locales. La verificación de dependencias de Python no detectó conflictos. Las pruebas de Groq y RAWG emplean respuestas simuladas. No verifican las cuotas ni la disponibilidad de los proveedores.

- El Samsung SM-A217M, Android 12, con pantalla de 720 × 1600, aceptó la actualización desde KADIR 1.0.0 sin desinstalarla. Se verificaron el paquete `com.example.app`, el código de versión 2 y el arranque de `MainActivity`. El proceso siguió activo. En la última consulta la aplicación estaba en segundo plano o el teléfono estaba bloqueado. No se confirmó visualmente su legibilidad.
- La APK ARM64 usa la firma de desarrollo del proyecto. La comprobación de firma v2 fue satisfactoria. El manifiesto bloquea el tráfico en claro. Se verificó la presencia de la URL HTTPS y del certificado público esperado, así como la ausencia de la URL HTTP anterior en el código Dart compilado.
- SHA-256 idéntico en el archivo del proyecto y en el paquete instalado en el Samsung, `ccfbb66f002f55240251783f5c8495aa0e25ff56ad491e1b81923195842d9228`.
- Huella SHA-256 del certificado TLS de piloto `576ed6e3074144b795f0d13e2e54b2f66c6c21a80031beeb210ae45eebc38f0b`. El certificado vence el 12 de junio de 2027. El servidor de la prueba usa una IP, sin subdominios y sin precarga HSTS. Las dos advertencias de Django sobre HSTS deben reevaluarse si se adopta un dominio.

## Ensayo de integración

Se usó la EC2 de KADIR con Amazon Linux 2023, arquitectura ARM64, PostgreSQL 15, Python 3.12 y un proceso ASGI. Se levantó un proceso de ensayo solo en la interfaz local con un puerto asignado por el sistema. Se usó el esquema de instalación nueva, migraciones de Django y datos sintéticos separados de los registros públicos. La limpieza retiró el esquema y se confirmó que no quedan esquemas de ensayo.

Se repitió el ensayo con el código de la versión desplegada y con el código corregido en dos esquemas de prueba independientes. La versión corregida espera a que estén conectados los veinte clientes antes del primer envío y verifica el cierre del canal al salir de la cuenta. Se registran los resultados de cada ejecución sin inferir una mejora causal de rendimiento.

| Operación | Muestras por ejecución | P95 versión base | P95 con correcciones | Dentro de la meta con correcciones |
| --- | ---: | ---: | ---: | ---: |
| Catálogo | 60 | 338 ms | 333 ms | 60/60 |
| Perfil | 60 | 364 ms | 318 ms | 60/60 |
| Progreso | 60 | 430 ms | 474 ms | 60/60 |
| Aviso WebSocket de Arena | 20 | 456 ms | 293 ms | 20/20 |

Las tres primeras pruebas realizaron tres tandas de veinte consultas concurrentes. Para Arena, diez parejas respondieron una pregunta común. Se midió desde el envío de la respuesta hasta recibir el aviso en el otro cliente. La medición excluye el tiempo humano y el redibujado de pantalla. La comunicación se realizó por HTTP y WebSocket en loopback. La comprobación independiente de HTTPS y rechazo de WSS anónimo se hizo desde la estación de desarrollo contra la EC2.

## Cómo reproducir

En el entorno de desarrollo se ejecutan las siguientes pruebas desde la raíz.

```bash
cd backend
DB_NAME='' .venv/bin/python -B manage.py test apps.arena apps.learning apps.users
cd ../app
dart analyze lib test
flutter test --no-pub
```

En la EC2, desde el directorio `backend`, el comando `bash deploy/verificar_piloto.sh` requiere PostgreSQL local, el rol `kadir_web`, la base `app_db`, el entorno `venv` y permisos para crear y retirar exclusivamente un esquema de ensayo. Usa nombres aleatorios y valida el aislamiento antes de crear datos. Se recomienda ejecutarlo fuera del horario de clase.

## Incidencias y correcciones

| Incidencia | Corrección | Evidencia |
| --- | --- | --- |
| El perfil omitía XP | Mostrar el total del perfil autenticado | Prueba de widget en 340 × 700 |
| El cierre solo borraba la sesión local | Revocación de los dos JWT por dispositivo | Pruebas con dos sesiones y renovación |
| El administrador permitía alternativas vacías | Validación en el formulario y descarte en Arena | Pruebas del formulario y del banco |
| API heredada independiente de las reglas de progreso | Ruta protegida por el evaluador de Aprendizaje | Rechazo de solicitud anónima |
| Servidor de desarrollo expuesto y conexión HTTP | Nginx, ASGI en loopback, TLS y rol de base de datos sin superusuario | Verificación de servicio, certificado y permisos |
| El empaquetador AAPT2 agotó el tiempo en el portátil | Empaquetador del SDK 36.0.0, un trabajador de Gradle y compilación ARM64 | APK instalada y firma v2 verificada |

## Piloto con estudiantes

Antes del piloto, acordar el contenido y las condiciones con el docente. Preparar dos dispositivos, una zona común y cuentas con alias de prueba. Registrar solo los códigos de participante necesarios. Entregar esta tarea sin mostrar el recorrido.

> Inicia sesión, elige un tema, completa un ejercicio, revisa la explicación y encuentra tu progreso. Entra a Arena, juega un reto y consulta el resultado. Cierra sesión.

Anotar cada ayuda, error o abandono. Marcar éxito solo si se completan todas las tareas sin intervención. Calcular el porcentaje dividiendo los éxitos sin ayuda entre el total de participantes y multiplicando por 100. Con cinco participantes se necesitan al menos cuatro éxitos.

| Código | Modelo, Android, pantalla y red | Actividad y reto completados | Errores o ayuda | Éxito sin ayuda |
| --- | --- | --- | --- | --- |
| P01 | | | | |
| P02 | | | | |
| P03 | | | | |
| P04 | | | | |
| P05 | | | | |

Después de la tarea, probar la desconexión durante una respuesta, verificar el resultado confirmado y comprobar que los puntos no se dupliquen. Registrar por incidencia la fecha, el responsable, la corrección y el resultado de la repetición. Incorporar las mediciones reales y las limitaciones a los informes académicos. El plan inicial menciona MySQL. La implementación y las verificaciones actuales usan PostgreSQL.
