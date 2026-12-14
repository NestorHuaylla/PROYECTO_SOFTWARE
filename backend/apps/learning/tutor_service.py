"""Plan de estudio temporal y consultas de seguimiento de un solo estudiante."""

from hashlib import sha256
import json
from pathlib import Path
from uuid import uuid4

from django.conf import settings
from django.core.cache import caches
from rest_framework.exceptions import ValidationError

from .serializers import TutorAnswerSerializer, TutorPlanSerializer
from .tutor_catalog import TOPICS, reviewed_lessons
from .tutor_groq import TutorError, generate
from .tutor_math import EQUIVALENCE_EXPLANATION, asks_about_fraction_equivalence


PROMPTS = Path(__file__).with_name('prompts')


def _instructions(*names):
    # Los nombres los decide el servidor. Los archivos se pueden editar sin reiniciarlo.
    return '\n\n'.join(
        (PROMPTS / f'{name}.md').read_text(encoding='utf-8')
        for name in ('tutor', *names)
    )


def _plan_key(user_id, plan_id):
    return f'tutor:plan:{user_id}:{plan_id}'


def cached_plan(user_id, plan_id):
    cache = caches[settings.TUTOR_CACHE_ALIAS]
    key = _plan_key(user_id, plan_id)
    record = cache.get(key)
    if record:
        cache.touch(key, timeout=settings.TUTOR_PLAN_TTL)
    return record


def create_plan(user_id, request):
    cache = caches[settings.TUTOR_CACHE_ALIAS]
    # Una reconexión no debe generar dos planes facturables para la misma solicitud.
    digest = sha256(json.dumps(request, sort_keys=True).encode()).hexdigest()
    recent_key = f'tutor:recent:{user_id}:{digest}'
    recent_id = cache.get(recent_key)
    if recent_id:
        recent = cache.get(_plan_key(user_id, recent_id))
        if recent:
            return recent['plan']

    lock = recent_key + ':loading'
    if not cache.add(lock, True, timeout=30):
        raise TutorError('Ya se está preparando este plan. Espera unos segundos.', 429)
    try:
        code = request['tema_id']
        _, rule = TOPICS[code]
        material = {
            **request, 'regla': rule, 'microlecciones': reviewed_lessons(code),
        }
        result = generate(
            _instructions('plan_clases', 'cuestionario'), material,
            TutorPlanSerializer, max_tokens=3200,
        )
        plan_id = str(uuid4())
        plan = {
            'plan_id': plan_id,
            'referencia': request['referencia'],
            'regla': rule,
            **result,
        }
        if 'videojuego_id' in request:
            plan['videojuego_id'] = request['videojuego_id']
        cache.set(
            _plan_key(user_id, plan_id), {'material': material, 'plan': plan},
            timeout=settings.TUTOR_PLAN_TTL,
        )
        cache.set(recent_key, plan_id, timeout=60)
        return plan
    finally:
        cache.delete(lock)


def answer_query(user_id, request):
    cache = caches[settings.TUTOR_CACHE_ALIAS]
    key = _plan_key(user_id, request['plan_id'])
    record = cache.get(key)
    if not record or record['material']['tema_id'] != request['tema_id']:
        raise TutorError('El plan no está disponible. Reinicia la conversación.', 404)

    # Flutter numera las clases y las preguntas desde 1. Solo correcta empieza en 0.
    lessons = record['plan']['clases']
    if request['clase'] > len(lessons):
        raise ValidationError({'clase': 'Esta clase no pertenece al plan.'})
    lesson = lessons[request['clase'] - 1]
    question_number = request.get('pregunta')
    if question_number and question_number > len(lesson['preguntas']):
        raise ValidationError({'pregunta': 'Esta pregunta no pertenece a la clase.'})
    cache.touch(key, timeout=settings.TUTOR_PLAN_TTL)

    if request['tipo'] == 'ejemplo':
        return {'respuesta': lesson['ejemplo']}
    if (not question_number and request['tipo'] == 'duda'
            and request['tema_id'] == 'lm-01'
            and asks_about_fraction_equivalence(request['mensaje'])):
        return {'respuesta': EQUIVALENCE_EXPLANATION}

    # Recupera los datos originales. No se envían el perfil, el JWT ni la solución.
    data = {
        **record['material'],
        'clase': request['clase'], 'titulo': lesson['titulo'],
        'explicacion': lesson['explicacion'],
        'tipo': request['tipo'], 'mensaje': request['mensaje'],
        'contexto': request['contexto'],
    }
    if question_number:
        question = lesson['preguntas'][question_number - 1]
        if request['tipo'] == 'pista':
            return {'respuesta': question['pista']}
        data['pregunta'] = {
            'enunciado': question['enunciado'], 'opciones': question['opciones'],
        }
    return generate(_instructions('consultas'), data, TutorAnswerSerializer, max_tokens=1100)
