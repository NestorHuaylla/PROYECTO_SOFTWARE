"""Comprobaciones exactas para ejercicios numéricos de formato reconocido."""

from fractions import Fraction
import re

from rest_framework.exceptions import ValidationError


_NUMBER = r'-?\d{1,12}(?:[.,]\d{1,8}|/-?\d{1,12})?'


def asks_about_fraction_equivalence(message):
    """Distingue la duda conceptual de una petición para resolver un ejercicio."""
    text = message.casefold()
    return (
        not any(char.isdigit() for char in text)
        and ('por qué' in text or 'por que' in text)
        and 'divid' in text
        and any(term in text for term in ('ambos', 'dos cantidades', 'numerador', 'arriba y abajo'))
        and any(term in text for term in ('proporción', 'equival', 'mismo valor', 'no cambia'))
    )


EQUIVALENCE_EXPLANATION = (
    'Dividir el numerador y el denominador por el mismo número distinto de cero '
    'conserva la proporción porque cambias la unidad con la que cuentas. '
    'Imagina 8 fichas rojas entre 12. Si cuentas grupos de 4 fichas del mismo color, '
    'tienes 2 grupos rojos de 3 en total. Por eso 8/12 = 2/3. '
    'Restar 4 sería otra operación y daría 4/8, que vale 1/2.'
)


def _number(value):
    try:
        return Fraction(value.replace(',', '.'))
    except ZeroDivisionError:
        raise ValidationError('La fracción contiene un denominador cero.') from None
    except ValueError:
        raise ValidationError('Formato numérico incorrecto.') from None


def _expected(prompt):
    """No interpreta texto libre como código. Solo resuelve patrones completos."""
    percent = re.fullmatch(
        rf'(?:cuánto es|calcula|halla) (?:el )?({_NUMBER})\s*% de ({_NUMBER})', prompt,
    )
    if percent:
        return _number(percent[1]) * _number(percent[2]) / 100

    equation = re.fullmatch(
        r'(?:resuelve|despeja x en|qué valor de x satisface) (?:la ecuación )?'
        r'(-?\d{1,12})x\s*([+-])\s*(\d{1,12})\s*=\s*(-?\d{1,12})', prompt,
    )
    if equation and int(equation[1]) != 0:
        return Fraction(int(equation[4]) - int(equation[2] + equation[3]), int(equation[1]))
    return None


def _check_fraction_choices(question, prompt, values):
    """Solo repara distractores si el enunciado permite demostrar la solución."""
    match = re.fullmatch(
        r'(simplifica (?:la fracción )?|(?:cuál|qué) (?:es una )?fracción (?:es )?equivalente a )'
        r'(\d{1,8}/\d{1,8})', prompt,
    )
    if not match:
        return
    target = _number(match[2])
    correct = question['correcta']
    if values[correct] != target:
        raise ValidationError('La opción marcada no equivale a la fracción del enunciado.')
    if not 0 < target < 1 or len(set(values)) == len(values):
        return

    # Conserva la solución, su posición y las alternativas que ya son distintas.
    # Un denominador mayor con el mismo numerador positivo da un valor menor.
    choices = question['opciones'].copy()
    denominator = target.denominator
    for i, value in enumerate(values):
        if i == correct or value != target:
            continue
        if choices[i] in question['pista'] or choices[i] in question['explicacion']:
            continue
        while True:
            denominator += 1
            candidate = Fraction(target.numerator, denominator)
            if candidate not in values:
                break
        choices[i] = str(candidate)
        values[i] = candidate
    question['opciones'] = choices


def validate_numbers(question):
    matches = [
        re.fullmatch(rf'(?:x\s*=\s*)?({_NUMBER})', text.lower().replace('−', '-'))
        for text in question['opciones']
    ]
    if not all(matches):
        return
    values = [_number(m[1]) for m in matches]
    prompt = question['enunciado'].strip('¿? .').lower().replace('−', '-')
    _check_fraction_choices(question, prompt, values)
    if len(set(values)) != len(values):
        raise ValidationError('Hay alternativas numéricamente equivalentes.', code='ambiguous_choices')

    correct = question['correcta']
    if re.search(r'\b(simplifica|irreductible|simplificada)\b', prompt):
        fractions = re.findall(r'\b\d{1,12}/\d{1,12}\b', prompt)
        if len(fractions) == 1 and '/' in matches[correct][1]:
            expected = _number(fractions[0])
            if matches[correct][1] != str(expected):
                raise ValidationError('La respuesta no es la fracción simplificada.')
    else:
        expected = _expected(prompt)
        if expected is not None and expected != values[correct]:
            raise ValidationError('El cálculo no coincide con la opción correcta.')


def replace_ambiguous_fractions(plan, errors):
    """Tras el reintento, sustituye solamente preguntas con opciones repetidas."""
    lessons = errors.get('clases')
    if not isinstance(lessons, dict):
        return False
    changed = False
    for index, lesson in lessons.items():
        if index not in (0, 1) or not isinstance(lesson, dict):
            continue
        questions = lesson.get('preguntas')
        if not isinstance(questions, dict):
            continue
        for number, problem in questions.items():
            if not isinstance(number, int) or not isinstance(problem, dict):
                continue
            issues = problem.get('non_field_errors', [])
            if not any(issue.code == 'ambiguous_choices' for issue in issues):
                continue
            plan['clases'][index]['preguntas'][number] = {
                'enunciado': 'Completaste 3 de 7 retos. ¿Qué representa el 7 en 3/7?',
                'opciones': ['Los retos que faltan', 'El total de retos', 'Los retos completados'],
                'correcta': 1,
                'pista': 'Fíjate en el número que está debajo de la barra.',
                'explicacion': 'El denominador 7 cuenta todos los retos. El numerador 3 cuenta los completados.',
            } if index == 0 else {
                'enunciado': 'Simplifica la fracción 10/15.',
                'opciones': ['1/3', '3/5', '2/3'],
                'correcta': 2,
                'pista': 'Busca un divisor común de 10 y 15.',
                'explicacion': 'Al dividir 10 y 15 entre 5 obtienes 2/3. La proporción se conserva.',
            }
            changed = True
    return changed
