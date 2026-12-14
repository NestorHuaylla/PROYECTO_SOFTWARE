"""Temario disponible en Flutter incluso si su código aún no figura en PostgreSQL."""

from .models import Microleccion


AREAS = {'lm': 'logicoMatematico', 'cl': 'comprensionLectora', 'ci': 'ciencias'}

# Las reglas del acordeón se toman de aquí, nunca del texto enviado por el alumno.
TOPICS = {
    'lm-01': (
        'Fracciones y proporciones',
        'Divide o multiplica numerador y denominador por el mismo número distinto de cero '
        'para obtener una fracción equivalente. El denominador nunca es cero.',
    ),
    'lm-02': (
        'Ecuaciones de primer grado',
        'Aplica la misma operación a ambos lados. Si ax + b = c y a ≠ 0, entonces x = (c − b) / a.',
    ),
    'lm-03': (
        'Porcentajes y variaciones',
        'El p % de N es N × p / 100. Para aumentar o descontar ese porcentaje, '
        'suma o resta el resultado al valor inicial.',
    ),
    'lm-04': (
        'Teorema de Pitágoras',
        'En un triángulo rectángulo de catetos a y b, la hipotenusa mide √(a² + b²).',
    ),
    'cl-01': (
        'Idea principal e inferencia',
        'La idea principal recoge la afirmación central. Una inferencia necesita '
        'pistas del texto y una conclusión que se deduzca de ellas.',
    ),
    'cl-02': (
        'Texto argumentativo y tesis',
        'La tesis es la postura que se defiende. Los argumentos aportan razones '
        'y las evidencias respaldan esas razones.',
    ),
    'cl-03': (
        'Conectores lógicos y cohesión',
        'Elige el conector según la relación entre ideas. «Porque» expresa causa, '
        '«por eso» consecuencia y «sin embargo» contraste.',
    ),
    'cl-04': (
        'Hecho vs. opinión e intención',
        'Un hecho se puede verificar con evidencia. Una opinión expresa una valoración. '
        'La intención se deduce de las palabras del autor y el contexto.',
    ),
    'ci-01': (
        'Fisión Nuclear y Reacción en Cadena',
        'Una fisión divide un núcleo pesado y libera energía. Algunos neutrones liberados '
        'pueden causar otras fisiones. Esto explica la idea de una reacción en cadena.',
    ),
    'ci-02': (
        'Leyes de Newton y fuerza neta',
        'Para masa constante, F neta = m × a. Si la fuerza neta es cero, la velocidad '
        'permanece constante. Acción y reacción actúan sobre cuerpos distintos.',
    ),
    'ci-03': (
        'Fotosíntesis y respiración celular',
        'La fotosíntesis almacena energía luminosa en azúcares. La respiración celular '
        'permite aprovechar energía para producir ATP. Las plantas también respiran.',
    ),
    'ci-04': (
        'Enlaces químicos (iónico y covalente)',
        'El enlace iónico se debe a la atracción entre iones de carga opuesta. '
        'En el covalente se comparten pares de electrones.',
    ),
}


def reviewed_lessons(code):
    """Usa el código de Flutter como codigo_tema, no como la clave numérica id_tema."""
    lessons = Microleccion.objects.filter(
        id_tema__codigo_tema=code, id_tema__activo=True,
        id_tema__revisado_docente=True, publicada=True,
    ).order_by('orden_secuencia', 'id_microleccion').values_list(
        'contenido_explicacion', flat=True,
    )[:2]
    return [text.strip()[:1000] for text in lessons if text and text.strip()]
