# Analogías en KADIR

## Probar la pantalla

Entra a un área y elige un tema. Toca **Aprender con analogías** en el temario o al final del estudio directo. Por ejemplo, elige **Fracciones y proporciones**, escribe «Me cuesta simplificar» y selecciona **Fútbol**.

1. El tutor presenta el plan. La primera clase usa una situación conocida y la segunda lleva la idea a un ejercicio del tema.
2. Pulsa **Practicar** y responde con una opción, su letra o su texto. Si fallas, recibes una pista y puedes volver a intentarlo.
3. Al resolver todas las preguntas, puedes **Guardar acordeón** para ver el resumen y la regla en Progreso. Volver a resolver el mismo tema en la sesión conserva los puntos ya obtenidos sin duplicarlos.
4. Con la flecha puedes salir y luego retomar el mismo tema. El menú permite cambiar de tema o reiniciar solo esa conversación.

La guía local cubre los 12 temas del temario. Tiene ejemplos de fútbol, cocina y videojuegos, y reconoce algunas consultas como «paso a paso» o «dame la fórmula». El texto libre sobre la dificultad se conserva para el tutor remoto. En modo local, solo influye en el enfoque si menciona repaso o examen.

Las conversaciones, los resultados de la práctica y los acordeones viven en la memoria de la sesión. Se pierden al cerrar sesión o terminar el proceso de la app. Esta implementación no añade tablas ni escribe en Django.

## Cómo seguir el código

Desde `app/lib/features/` puedes revisar estas piezas en orden.

| Archivo | Qué hace |
| --- | --- |
| `home/presentation/screens/practice_screen.dart` | Abre el chat del tema y recibe el avance. |
| `analogies/presentation/analogy_chat_screen.dart` | Dibuja el chat, las opciones, las clases y el resumen. |
| `analogies/presentation/tutor_session.dart` | Controla el paso actual, aciertos, reintentos y mensajes. |
| `analogies/domain/tutor.dart` | Define el plan, las preguntas y las dos operaciones del tutor. |
| `analogies/data/local_tutor.dart` y `local_examples.dart` | Preparan los ejemplos sin red a partir del temario de `home/domain/practice.dart`. |
| `analogies/data/api_tutor.dart` | Envía las solicitudes a Django y valida las respuestas. |
| `home/presentation/screens/kadir_shell_screen.dart` | Elige el tutor y conserva una sesión por tema. |

## Activar la API cuando exista el endpoint

El contrato de abajo es una propuesta para implementar en Django. Sin `KADIR_TUTOR_URL`, Flutter usa la guía local. Cuando el servidor esté disponible, ejecuta desde `app/` y cambia la dirección de ejemplo por la de tu servidor.

```sh
flutter run --dart-define=KADIR_TUTOR_URL=https://tu-dominio.example/api/tutor/
```

Configura la URL completa de un endpoint propio y de confianza. El adaptador acepta HTTPS y permite HTTP de desarrollo en localhost, 127.0.0.1, ::1 o 10.0.2.2. Usa POST con JSON en UTF-8 y la cabecera `Authorization: Bearer <access_token>` de la sesión de KADIR. La clave del proveedor de IA queda en Django.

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
  "plan_id": "plan-123",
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
          "opciones": ["2/3", "4/6", "1/3"],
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

### Consultar una duda

La consulta reutiliza los campos del plan y añade el identificador, la clase y hasta cuatro mensajes anteriores. Los números de clase y pregunta empiezan en uno. Solo se incluye `pregunta` durante la práctica. Django necesitará poder recuperar el plan del estudiante con `plan_id` mientras se atiende la conversación.

```json
{
  "accion": "consulta",
  "tema_id": "lm-01",
  "tema": "Fracciones y proporciones",
  "area": "logicoMatematico",
  "dificultad": "Me cuesta simplificar",
  "referencia": "Fútbol",
  "enfoque": "desdeCero",
  "plan_id": "plan-123",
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

Los fallos de red, respuestas inválidas y esperas de más de 30 segundos permiten reintentar. Un 401 o 403 pide volver a iniciar sesión. Para ejecutar las pruebas de la funcionalidad desde `app/`, usa `flutter test test/analogy_tutor_test.dart`. Las pruebas remotas usan un cliente HTTP simulado.
