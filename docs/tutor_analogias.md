# Analogías en KADIR

## Probar la pantalla

Entra a un área y elige un tema. Toca **Aprender con analogías** en el temario o al final del estudio directo. Por ejemplo, elige **Fracciones y proporciones**, escribe «Me cuesta simplificar» y selecciona **Fútbol**.

1. El tutor presenta el plan. La primera clase usa una situación conocida y la segunda lleva la idea a un ejercicio del tema.
2. Pulsa **Practicar** y responde con una opción, su letra o su texto. Si fallas, recibes una pista y puedes volver a intentarlo.
3. Al resolver todas las preguntas, puedes **Guardar acordeón** para ver el resumen y la regla en Progreso. Cuando el tema tiene clases publicadas, **Resolver ejercicios del tema** abre la práctica evaluada.
4. Con la flecha puedes salir y luego retomar el mismo tema. El menú permite cambiar de tema o reiniciar solo esa conversación.

La guía local cubre los 12 temas del temario. Tiene ejemplos de fútbol, cocina y videojuegos, y reconoce algunas consultas como «paso a paso» o «dame la fórmula». Con el tutor remoto, Django recibe el texto libre sobre la dificultad. En modo local, solo influye en el enfoque si menciona repaso o examen.

## Qué conserva la cuenta

Con la API de aprendizaje configurada, **Estudiar microlecciones** abre las clases publicadas en orden. El servidor corrige las respuestas y devuelve la explicación del ejercicio. Si se interrumpe el envío, **Reintentar envío** reutiliza el mismo identificador. Una respuesta distinta requiere otro intento.

- El porcentaje de un tema se calcula con los ejercicios activos resueltos correctamente en clases publicadas. La app muestra el promedio de los temas del área. Al volver se abre la primera actividad pendiente.
- PostgreSQL acredita los puntos del primer acierto por ejercicio. Un nuevo acierto en otra fecha puede mantener la racha. La fecha del servidor corresponde a Lima.
- El cuestionario del tutor sirve para practicar. Las recompensas de la cuenta proceden de los ejercicios que corrige Django. **Practicar sin guardar** permite consultar la guía del dispositivo sin modificar los resultados.
- Cada tema conserva un marcador con el resumen, la referencia y la posición de la clase. La guía local puede reconstruirse. El plan completo de IA se recupera mientras siga en la caché de Django. Al caducar queda el resumen y el estudiante decide si quiere crear otro. Los mensajes, los acordeones y las reflexiones viven solo durante la sesión.

## Preparar el contenido inicial

El esquema de PostgreSQL debe incluir los cambios de `backend/sql/001_progreso_y_analogias.sql`. Si ya se aplicaron, evita ejecutarlos de nuevo. El comando siguiente muestra qué temas activos aún carecen de clases. Ejecútalo desde `backend/` con el entorno virtual activo.

```sh
python manage.py preparar_aprendizaje
```

El banco está en `apps/learning/management/commands/preparar_aprendizaje.py`. Para crear borradores utiliza `python manage.py preparar_aprendizaje --aplicar`. El comando omite los temas que ya tienen alguna microlección. Cada tema nuevo recibe una explicación, un ejemplo y un ejercicio de tres opciones con retroalimentación. Las clases y los ejercicios quedan inactivos hasta su revisión.

Si el docente ya revisó la vista previa y el tema sigue vacío, puedes crear y publicar el contenido nuevo en una sola operación con `python manage.py preparar_aprendizaje --aplicar --publicar`. Esto omite incluso los temas con borradores y conserva el estado de revisión de cada tema.

Para publicar borradores existentes, usa el administrador de Django. Activa el ejercicio, publica la microlección y marca la revisión del tema cuando corresponda. El administrador necesita sus propias tablas de Django y un usuario con permisos. Vuelve a iniciar sesión en la app para recargar el catálogo.

## Cómo seguir el código

Desde `app/lib/features/` puedes revisar estas piezas en orden.

| Archivo | Qué hace |
| --- | --- |
| `home/data/learning_api.dart` | Consulta el catálogo y sincroniza inscripciones, respuestas, marcadores y preferencias. |
| `home/presentation/screens/published_study.dart` | Muestra las clases publicadas, ejercicios y retroalimentación. |
| `home/presentation/screens/practice_screen.dart` | Abre el chat del tema y recibe el avance. |
| `analogies/presentation/analogy_chat_screen.dart` | Dibuja el chat, las opciones, las clases y el resumen. |
| `analogies/presentation/tutor_session.dart` | Controla el paso actual, aciertos, reintentos y mensajes. |
| `analogies/domain/tutor.dart` | Define el plan, las preguntas y las dos operaciones del tutor. |
| `analogies/data/local_tutor.dart` y `local_examples.dart` | Preparan los ejemplos sin red a partir del temario de `home/domain/practice.dart`. |
| `analogies/data/api_tutor.dart` | Envía las solicitudes a Django y valida las respuestas. |
| `games/domain/game.dart` | Define un juego, los alias y el orden de las sugerencias. |
| `games/presentation/game_picker.dart` | Comparte el buscador y la confirmación entre el perfil y el chat. |
| `games/data/game_search.dart` | Consulta el catálogo a través de Django. |
| `home/presentation/screens/kadir_shell_screen.dart` | Elige el tutor y conserva una sesión por tema. |

En `backend/apps/learning/` puedes editar la pedagogía del tutor sin cambiar la interfaz.

| Archivo | Responsabilidad |
| --- | --- |
| `prompts/tutor.md` | Tono, límites y criterios de precisión. |
| `prompts/plan_clases.md` | Progresión desde la analogía hasta el concepto académico. |
| `prompts/cuestionario.md` | Preguntas, opciones, pistas y explicaciones. |
| `prompts/consultas.md` | Respuesta a una duda en la clase actual. |
| `views.py` y `serializers.py` | Autenticación, límites y validación de entrada y salida. |
| `tutor_service.py` | Recupera el plan del estudiante y dirige cada operación. |
| `tutor_catalog.py` | Relaciona los 12 códigos de Flutter con el contenido y las reglas. |
| `tutor_groq.py` | Llama a Groq por HTTPS usando la biblioteca estándar de Python y solicita JSON estructurado. |
| `game_search.py` | Consulta RAWG y devuelve solo identificador, nombre, año y plataformas. |
| `tutor_math.py` | Verifica cálculos en formatos reconocidos. |

## Configurar Django

El endpoint es `POST /api/learning/tutor/`. Usa el mismo JWT que el resto de KADIR. En `backend/.env` configura las variables siguientes. Conserva las credenciales existentes y evita compartir este archivo.

```dotenv
TUTOR_PROVIDER=groq
TUTOR_API_KEY=<clave privada de Groq>
TUTOR_MODEL=openai/gpt-oss-20b
```

El modelo es opcional. Si lo cambias, elige uno que acepte [salidas estructuradas estrictas de Groq](https://console.groq.com/docs/structured-outputs). Reinicia Django al cambiar variables de entorno. Los archivos de instrucciones se leen al generar una respuesta nueva.

Desde `backend/` puedes probar el código sin gastar cuota ni escribir en la base de datos. Los tests sustituyen la conexión con el proveedor.

```sh
.venv/bin/python manage.py check
DB_NAME='' .venv/bin/python -B manage.py test apps.learning
```

Para iniciar el servidor local de desarrollo con la configuración habitual de KADIR usa `.venv/bin/python manage.py runserver`. La app debe iniciar sesión contra un entorno que comparta el usuario y la firma del JWT con el tutor. La variable de compilación `KADIR_API_URL` configura la raíz de la API para autenticación, aprendizaje, tutor y videojuegos.

## Probar desde Flutter

La versión de piloto usa la configuración HTTPS del [manual de instalación](../README.md), incluido el certificado de la EC2. Para usar otro servidor con un certificado público, indica la raíz HTTPS terminada en `/api` sin barra final. Sustituye el dominio del ejemplo.

```sh
flutter run --dart-define=KADIR_API_URL=https://tu-dominio.example/api
```

Para usar Django en el emulador Android, ejecuta desde `app/` con el servidor de desarrollo en el puerto 8000.

```sh
flutter run --dart-define=KADIR_API_URL=http://10.0.2.2:8000/api
```

Puedes sobrescribir el tutor con `KADIR_TUTOR_URL` y el buscador con `KADIR_GAMES_URL`. Para sincronizar los ejercicios usando la guía local añade `--dart-define=KADIR_TUTOR_URL=`.

Configura la URL completa de un endpoint propio y de confianza. El adaptador acepta HTTPS y permite HTTP de desarrollo en localhost, 127.0.0.1, ::1 o 10.0.2.2. Usa POST con JSON en UTF-8 y la cabecera `Authorization: Bearer <access_token>` de la sesión de KADIR. La clave del proveedor de IA queda en Django.

## Elegir un videojuego para las analogías

En el perfil, toca **Buscar videojuego** para elegir tu favorito. En el chat, el mismo botón permite elegir otro juego para esa conversación cuando el tutor pregunta qué actividad conoces. Escribe `GTA 5`, `L4D2` o `pokemon go`. Revisa el nombre, el año y las plataformas disponibles. Toca la edición y pulsa **Usar este juego**. También puedes volver a buscar, cancelar o usar el título escrito a mano.

La normalización solo ordena las sugerencias. El título elegido conserva su escritura y el año cuando está disponible. Dos registros de RAWG con identificadores distintos permanecen separados. El tutor recibe `referencia` y, si procede, `videojuego_id` tanto al crear el plan como en las consultas. La guía local presenta ejemplos generales de videojuegos. Al guardar desde el perfil, la API conserva el título confirmado, el año y el identificador de RAWG si existen.

### Activar el catálogo en línea

1. Obtén una clave en [RAWG API](https://rawg.io/apidocs). Añade `RAWG_API_KEY=tu_clave` en `backend/.env` y reinicia Django. La clave de Groq se configura por separado. Mantén ambas en el servidor.
2. Desde `app/`, ejecuta `flutter pub get` y vuelve a iniciar la aplicación con el comando anterior. Si `KADIR_TUTOR_URL` termina en `/tutor/`, la app deduce la ruta `/videojuegos/` del mismo servidor. Para usar el catálogo con la guía local puedes indicar solo `--dart-define=KADIR_GAMES_URL=http://10.0.2.2:8000/api/learning/videojuegos/` en el emulador.
3. Inicia sesión y busca un título en el selector. Los datos del catálogo llevan un enlace a [RAWG](https://rawg.io/). Sin URL, sin clave o ante un fallo de conexión, quedan disponibles las sugerencias locales y la entrada manual.

La ruta `GET /api/learning/videojuegos/?q=Minecraft` exige el JWT de KADIR. Tras 400 ms sin escribir, la app consulta a Django. Django valida el título de 2 a 80 caracteres y envía únicamente la búsqueda y los parámetros de catálogo a RAWG. Guarda los resultados públicos durante 10 minutos y admite 30 consultas por minuto por usuario. Nunca envía el JWT ni el chat a RAWG.

Si solo aparecen sugerencias locales, comprueba que Flutter se inició con una de las dos URL anteriores y que Django se conecta a PostgreSQL en el servidor y puerto definidos por `DB_HOST` y `DB_PORT`. Antes de consultar RAWG, Django busca al usuario del JWT en la tabla `usuario`. La clave de RAWG por sí sola no establece esa conexión. Si usas un servidor local para el tutor, este debe poder validar las sesiones que emite el servidor de inicio de sesión.

## Memoria y control de uso

El código `tema_id` es el identificador de Flutter, por ejemplo `lm-01`. Django busca coincidencias en `Tema.codigo_tema` y aprovecha hasta dos microlecciones publicadas si el tema está activo y revisado por un docente. Si no hay coincidencia, utiliza el material del catálogo incluido. Se envían a Groq el contenido académico y los textos necesarios para la actividad. Evita incluir datos personales en el chat. El servicio no envía el perfil, el JWT ni el identificador del alumno.

Cada estudiante puede hacer hasta 12 solicitudes por minuto. El plan se guarda por usuario con un UUID creado por Django y caduca tras dos horas de inactividad. Repetir el mismo plan durante el primer minuto devuelve el existente. Al reiniciar el servidor de desarrollo se pierde su caché. Si el plan caducó se puede reiniciar la conversación desde el menú del chat.

La memoria predeterminada pertenece a un proceso. En despliegues con varios procesos instala el cliente Python `redis` en el servidor y configura `TUTOR_CACHE_URL` con la URL de un Redis privado compartido para mantener planes y límites de uso entre procesos.

## Contrato de la API

### Solicitar un plan

```json
{
  "accion": "plan",
  "tema_id": "lm-01",
  "tema": "Fracciones y proporciones",
  "area": "logicoMatematico",
  "dificultad": "Me cuesta simplificar",
  "referencia": "Fútbol",
  "enfoque": "desdeCero"
}
```

Los enfoques posibles son `desdeCero`, `repasoRapido` y `modoExamen`. Devuelve entre 1 y 6 clases, cada una con 1 a 3 preguntas. Cada pregunta incluye de 2 a 5 opciones distintas. El índice `correcta` empieza en cero. Este ejemplo mínimo contiene una clase.

```json
{
  "plan_id": "66868b78-fb15-4986-9702-b1d5dc31c859",
  "referencia": "Fútbol",
  "resumen": "Simplificar conserva la misma proporción.",
  "regla": "Divide numerador y denominador entre un mismo divisor común.",
  "clases": [
    {
      "titulo": "Simplificar una fracción",
      "explicacion": "Tu equipo acertó 6 de 8 penales. Al contar de dos en dos obtienes 3 pares de aciertos de 4 pares de tiros. Por eso 6/8 equivale a 3/4.",
      "ejemplo": "Si completas 4 de 10 pases, al agrupar de dos en dos obtienes 2 de 5.",
      "preguntas": [
        {
          "enunciado": "¿Cuál es la forma irreductible de 8/12?",
          "opciones": ["2/3", "3/4", "1/3"],
          "correcta": 0,
          "pista": "Busca el mayor divisor común de 8 y 12.",
          "explicacion": "Al dividir ambas cantidades entre 4 obtienes 2/3."
        }
      ]
    }
  ]
}
```

Flutter corrige la práctica con el plan recibido. Los botones **Dame una pista** y **Otro ejemplo** reutilizan el contenido del plan. No generan una petición adicional. Si en el futuro los puntos se guardan en Django, el servidor deberá validar los aciertos antes de acreditarlos.

Cuando una pregunta de simplificación o equivalencia permite comprobar la solución exacta, Django puede sustituir una alternativa que repita el valor correcto. Si tras un reintento de la IA sigue habiendo opciones repetidas en el tema de fracciones, se usa una pregunta de respaldo de `tutor_math.py` para esa clase. El servidor vuelve a validar el plan completo antes de entregarlo.

### Consultar una duda

La consulta reutiliza los campos del plan y añade el identificador, la clase y hasta cuatro mensajes anteriores. Los números de clase y pregunta empiezan en uno. Solo se incluye `pregunta` durante la práctica. Django recupera el plan con `plan_id` y el usuario autenticado. Utiliza la referencia y la dificultad del plan original.

```json
{
  "accion": "consulta",
  "tema_id": "lm-01",
  "tema": "Fracciones y proporciones",
  "area": "logicoMatematico",
  "dificultad": "Me cuesta simplificar",
  "referencia": "Fútbol",
  "enfoque": "desdeCero",
  "plan_id": "66868b78-fb15-4986-9702-b1d5dc31c859",
  "clase": 1,
  "pregunta": 1,
  "tipo": "duda",
  "mensaje": "¿Cómo sé si puedo seguir dividiendo?",
  "contexto": [
    {"rol": "estudiante", "texto": "Dame una pista"},
    {"rol": "tutor", "texto": "Busca el mayor divisor común de 8 y 12."}
  ]
}
```

El servidor responde con un objeto JSON.

```json
{"respuesta": "Si ambos números se pueden dividir exactamente entre un mismo entero mayor que uno, puedes seguir simplificando."}
```

### Errores

| Estado | Qué significa |
| --- | --- |
| 400 | Revisa los campos, la clase y la pregunta. |
| 401 o 403 | Comprueba el inicio de sesión de KADIR. |
| 404 | El plan expiró o pertenece a otra cuenta. |
| 429 | Espera antes de reintentar. Puede haber una solicitud en curso o un límite de uso. |
| 502 | La generación no es válida o el proveedor rechazó la solicitud. |
| 503 o 504 | El tutor está sin configurar, no disponible o agotó el tiempo. |

El servidor verifica estructura, límites, índices, opciones repetidas y algunos cálculos escolares. Puede pedir una segunda generación si la primera no pasa la validación. Estas comprobaciones no garantizan que todas las explicaciones sean correctas. Revisa los ejemplos antes de usarlos como material evaluado.

Desde `app/`, ejecuta `flutter test test/analogy_tutor_test.dart` para comprobar la interfaz con respuestas simuladas.
