"""Cliente HTTPS de Groq. Solo salen las instrucciones y los datos de la clase."""

import json
from http.client import HTTPException, HTTPSConnection
from time import monotonic

from django.conf import settings
from rest_framework import serializers

from .tutor_math import replace_ambiguous_fractions


class TutorError(Exception):
    def __init__(self, message, status=502):
        super().__init__(message)
        self.status = status


def _schema(field):
    """El mismo serializer define el formato solicitado y valida lo recibido."""
    if isinstance(field, serializers.Serializer):
        properties = {key: _schema(value) for key, value in field.fields.items()}
        return {
            'type': 'object', 'properties': properties,
            'required': list(properties), 'additionalProperties': False,
        }
    if isinstance(field, (serializers.ListSerializer, serializers.ListField)):
        return {'type': 'array', 'items': _schema(field.child)}
    if isinstance(field, serializers.IntegerField):
        return {'type': 'integer'}
    if isinstance(field, serializers.CharField):
        return {'type': 'string'}
    raise TypeError('Tipo no soportado en la respuesta del tutor.')


def _post(payload, timeout):
    # Host fijo y sin redirecciones. La clave nunca se incluye en la URL.
    connection = HTTPSConnection('api.groq.com', timeout=timeout)
    try:
        connection.request(
            'POST', '/openai/v1/chat/completions',
            body=json.dumps(payload, ensure_ascii=False).encode('utf-8'),
            headers={
                'Authorization': 'Bearer ' + settings.TUTOR_API_KEY,
                'Content-Type': 'application/json',
                'User-Agent': 'KadirTutor/1.0',
            },
        )
        response = connection.getresponse()
        if response.status == 429:
            raise TutorError('El tutor está ocupado. Inténtalo en unos minutos.', 429)
        if response.status in (401, 403):
            raise TutorError('El proveedor del tutor no está disponible.', 503)
        if response.status != 200:
            raise TutorError('El tutor no pudo procesar la solicitud.')
        return response.read(128 * 1024)
    except TimeoutError:
        raise TutorError('El tutor tardó demasiado en responder.', 504) from None
    except (OSError, HTTPException, ValueError):
        raise TutorError('No se pudo conectar con el tutor.', 503) from None
    finally:
        connection.close()


def generate(instructions, data, serializer_class, max_tokens):
    if (settings.TUTOR_PROVIDER != 'groq' or not settings.TUTOR_API_KEY
            or not settings.TUTOR_MODEL):
        raise TutorError('El tutor aún no está configurado.', 503)

    payload = {
        'model': settings.TUTOR_MODEL,
        'messages': [
            {'role': 'system', 'content': instructions},
            {'role': 'user', 'content': json.dumps(data, ensure_ascii=False)},
        ],
        'max_completion_tokens': max_tokens,
        'temperature': 0.25,
        'response_format': {
            'type': 'json_schema',
            'json_schema': {
                'name': 'tutor_kadir', 'strict': True,
                'schema': _schema(serializer_class()),
            },
        },
    }
    if settings.TUTOR_MODEL.startswith('openai/gpt-oss-'):
        payload['reasoning_effort'] = 'low'

    # Flutter espera hasta 30 s. Solo reintentamos una salida mal formada.
    deadline = monotonic() + 22
    for attempt in range(2):
        remaining = deadline - monotonic()
        if remaining < 2:
            break
        raw = _post(payload, remaining)
        try:
            choice = json.loads(raw)['choices'][0]
            if choice.get('finish_reason') != 'stop' or choice['message'].get('refusal'):
                break
            result = json.loads(choice['message']['content'])
        except (ValueError, KeyError, IndexError, TypeError, AttributeError):
            continue
        serializer = serializer_class(data=result)
        if serializer.is_valid():
            return serializer.validated_data
        if (attempt == 1 and data.get('tema_id') == 'lm-01' and 'clase' not in data
                and replace_ambiguous_fractions(result, serializer.errors)):
            repaired = serializer_class(data=result)
            if repaired.is_valid():
                return repaired.validated_data
        payload['messages'][0]['content'] += (
            '\nRevisa los límites y cada índice. Si hay duda sobre opciones numéricas, '
            'usa preguntas conceptuales con alternativas expresadas en palabras distintas.'
        )
    raise TutorError('La respuesta del tutor no pasó la validación. Inténtalo otra vez.')
