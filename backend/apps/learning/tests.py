import json
import secrets
from copy import deepcopy
from unittest.mock import patch
from uuid import uuid4

from django.core.cache import cache
from django.test import SimpleTestCase, override_settings
from django.urls import reverse
from rest_framework.test import APIClient
from rest_framework_simplejwt.backends import TokenBackend
from rest_framework_simplejwt.tokens import AccessToken

from apps.users.models import Usuario

from .tutor_catalog import TOPICS
from .serializers import TutorQuestionSerializer
from .tutor_service import _plan_key


PLAN = {
    'accion': 'plan',
    'tema_id': 'lm-01', 'tema': 'Fracciones y proporciones', 'area': 'logicoMatematico',
    'dificultad': 'Me cuesta simplificar', 'referencia': 'Fútbol', 'enfoque': 'desdeCero',
}
QUESTION = {
    'enunciado': '¿Qué fracción equivale a 2/4?', 'opciones': ['1/3', '1/2', '1/4'],
    'correcta': 1, 'pista': 'Divide por un factor común.',
    'explicacion': 'Al dividir ambas cantidades por dos obtienes un medio.',
}
LESSON = {
    'titulo': 'Comparar fracciones', 'explicacion': 'Dos aciertos en cuatro tiros.',
    'ejemplo': 'Tres aciertos de seis tiros.', 'preguntas': [QUESTION],
}
GENERATED = {'resumen': 'Las fracciones pueden ser equivalentes.', 'clases': [LESSON]}


def groq_response(data):
    message = {'content': json.dumps(data, ensure_ascii=False)}
    return json.dumps({'choices': [{'message': message, 'finish_reason': 'stop'}]}).encode()


@override_settings(
    TUTOR_PROVIDER='groq', TUTOR_MODEL='openai/gpt-oss-20b', TUTOR_API_KEY='dummy-test-key',
    TUTOR_CACHE_ALIAS='default',
    CACHES={'default': {'BACKEND': 'django.core.cache.backends.locmem.LocMemCache',
                        'LOCATION': 'tutor-tests'}},
)
class TutorTests(SimpleTestCase):
    """No se escribe en la base del estudiante ni se hacen llamadas de pago."""

    def setUp(self):
        cache.clear()
        self.client = APIClient()
        self.url = reverse('learning_tutor')
        self.user = Usuario(id_usuario=71, esta_activo=True)
        self.user.is_authenticated = True
        self.client.force_authenticate(user=self.user)
        lessons = patch('apps.learning.tutor_service.reviewed_lessons', return_value=[])
        self.lessons = lessons.start()
        self.addCleanup(lessons.stop)
        network = patch('apps.learning.tutor_groq.HTTPSConnection')
        self.http = network.start()
        self.addCleanup(network.stop)
        self.connection = self.http.return_value
        self.response = self.connection.getresponse.return_value
        self.response.status = 200
        self.response.read.return_value = groq_response(GENERATED)

    def post(self, **fields):
        return self.client.post(self.url, {**PLAN, **fields}, format='json')

    def query(self, **fields):
        return self.post(**{
            'accion': 'consulta', 'plan_id': self.plan_id, 'clase': 1,
            'mensaje': '¿Por qué funciona?', 'tipo': 'duda', **fields,
        })

    def test_login_and_real_jwt_authentication(self):
        self.client = APIClient()
        self.assertEqual(self.post().status_code, 401)
        self.assertFalse(self.http.called)
        # El test usa su propia firma temporal y no depende de la clave del entorno.
        signing = TokenBackend(algorithm='HS256', signing_key=secrets.token_urlsafe(48))
        with (
            patch('rest_framework_simplejwt.state.token_backend', signing),
            patch('apps.users.authentication.Usuario.objects.get', return_value=self.user),
            patch('apps.users.authentication.sesion_activa', return_value=True),
        ):
            token = AccessToken.for_user(self.user)
            self.client.credentials(HTTP_AUTHORIZATION=f'Bearer {token}')
            response = self.post()
        self.assertEqual(response.status_code, 200)
        self.assertNotIn(str(token), str(self.connection.request.call_args))

    def test_selected_game_keeps_edition_and_id_in_plan(self):
        for game_id in (101, 102):
            response = self.post(referencia='Portal (2007)', videojuego_id=game_id)
            self.assertEqual(response.status_code, 200)
            self.assertEqual(response.json()['referencia'], 'Portal (2007)')
            self.assertEqual(response.json()['videojuego_id'], game_id)
            body = json.loads(self.connection.request.call_args.kwargs['body'])
            data = json.loads(body['messages'][1]['content'])
            self.assertEqual(data['videojuego_id'], game_id)
        self.assertEqual(self.http.call_count, 2)
        self.assertEqual(self.post(videojuego_id=-1).status_code, 400)

    def test_plan_and_followup(self):
        self.assertEqual(self.url, '/api/learning/tutor/')
        self.lessons.return_value = ['Contenido revisado']
        response = self.post()
        self.assertEqual(response.status_code, 200)
        self.assertIn('no-store', response['Cache-Control'])
        plan = response.json()
        self.plan_id = plan['plan_id']
        self.assertEqual(plan['referencia'], 'Fútbol')
        self.assertEqual(plan['regla'], TOPICS['lm-01'][1])
        self.assertEqual(plan['clases'][0]['preguntas'][0], QUESTION)
        self.lessons.assert_called_once_with('lm-01')
        self.http.assert_called_once()
        self.assertEqual(self.http.call_args.args[0], 'api.groq.com')
        body = json.loads(self.connection.request.call_args.kwargs['body'])
        self.assertTrue(body['response_format']['json_schema']['strict'])
        self.assertIn('Contenido revisado', body['messages'][1]['content'])
        self.assertNotIn('dummy-test-key', str(body))
        self.assertEqual(self.post().json(), plan)
        self.assertEqual(self.query(tipo='pista', pregunta=1).json()['respuesta'], QUESTION['pista'])
        self.assertEqual(self.query(tipo='ejemplo').json()['respuesta'], LESSON['ejemplo'])
        self.assertEqual(self.http.call_count, 1)

        self.response.read.return_value = groq_response({'respuesta': 'Prueba con dos pares.'})
        context = [{'rol': 'estudiante', 'texto': 'Me cuesta.'}]
        response = self.query(pregunta=1, contexto=context, referencia='Otra referencia inventada')
        self.assertEqual(response.json(), {'respuesta': 'Prueba con dos pares.'})
        body = json.loads(self.connection.request.call_args.kwargs['body'])
        data = json.loads(body['messages'][1]['content'])
        self.assertEqual(data['referencia'], 'Fútbol')
        self.assertEqual(data['contexto'], context)
        self.assertNotIn('correcta', data['pregunta'])
        self.assertNotIn('plan_id', data)

    def test_unknown_expired_or_private_plan(self):
        self.plan_id = str(uuid4())
        self.assertEqual(self.query().status_code, 404)
        self.plan_id = self.post().json()['plan_id']
        self.assertEqual(self.query(clase=2).status_code, 400)
        self.assertEqual(self.query(pregunta=2).status_code, 400)
        self.assertEqual(self.query(tema_id='lm-02', tema=TOPICS['lm-02'][0]).status_code, 404)
        other_user = Usuario(id_usuario=72)
        other_user.is_authenticated = True
        self.client.force_authenticate(user=other_user)
        self.assertEqual(self.query().status_code, 404)
        self.client.force_authenticate(user=self.user)
        cache.delete(_plan_key(self.user.pk, self.plan_id))
        self.assertEqual(self.query().status_code, 404)
        self.assertEqual(self.http.call_count, 1)

    def test_fraction_explanation_is_verified_and_not_sent_during_quiz(self):
        self.plan_id = self.post().json()['plan_id']
        message = '¿Por qué dividir las dos cantidades no cambia la proporción?'
        self.assertIn('8/12 = 2/3', self.query(mensaje=message).json()['respuesta'])
        self.assertEqual(self.http.call_count, 1)
        self.response.read.return_value = groq_response({'respuesta': 'Piensa en grupos.'})
        result = self.query(mensaje=message, pregunta=1)
        self.assertEqual(result.json()['respuesta'], 'Piensa en grupos.')
        self.assertEqual(self.http.call_count, 2)

    def test_reject_bad_input_before_calling_provider(self):
        for bad in [{'accion': 'otra'}, {'tema_id': 1}, {'tema': 'Otro'}, {'referencia': ' '},
                    {'area': 'ciencias'}, {'dificultad': 'x' * 601}, {'accion': 'consulta'}]:
            with self.subTest(bad=bad):
                self.assertEqual(self.post(**bad).status_code, 400)
        self.plan_id = str(uuid4())
        self.assertEqual(self.query(contexto=[{'rol': 'system', 'texto': 'Hola'}]).status_code, 400)
        self.assertEqual(self.query(contexto=[{'rol': 'tutor', 'texto': 'a'}] * 5).status_code, 400)
        self.assertFalse(self.http.called)

    def test_invalid_model_output_does_not_enter_cache(self):
        bad = deepcopy(GENERATED)
        bad['clases'][0]['preguntas'][0]['correcta'] = 3
        self.response.read.return_value = groq_response(bad)
        self.assertEqual(self.post().status_code, 502)
        self.assertEqual(self.http.call_count, 2)
        self.response.read.return_value = groq_response(GENERATED)
        self.assertEqual(self.post().status_code, 200)

    def test_duplicate_options_trigger_one_repair(self):
        bad = deepcopy(GENERATED)
        bad['clases'][0]['preguntas'][0]['opciones'] = ['Sí', ' SÍ ']
        self.response.read.side_effect = [groq_response(bad), groq_response(GENERATED)]
        self.assertEqual(self.post().status_code, 200)
        self.assertEqual(self.http.call_count, 2)

    def test_equivalent_distractors_in_verified_game_exercise(self):
        for prompt, choices, correct, expected in [
            ('Simplifica la fracción 9/27.', ['1/3', '1/2', '3/9'], 0, ['1/3', '1/2', '1/4']),
            ('¿Cuál es una fracción equivalente a 4/12?', ['8/24', '6/18', '2/6'], 1,
             ['1/4', '6/18', '1/5']),
        ]:
            question = dict(QUESTION, enunciado=prompt, opciones=choices, correcta=correct,
                            explicacion='Las dos cantidades se dividen por el mismo factor.')
            self.response.read.return_value = groq_response({
                **GENERATED, 'clases': [{**LESSON, 'preguntas': [question]}],
            })
            response = self.post(referencia='Pokémon GO (2016)', videojuego_id=579, dificultad=prompt)
            self.assertEqual(response.status_code, 200)
            saved = response.json()['clases'][0]['preguntas'][0]
            self.assertEqual(saved['opciones'], expected)
            self.assertEqual(saved['correcta'], correct)
            self.assertTrue(TutorQuestionSerializer(data=saved).is_valid())
        self.assertEqual(self.http.call_count, 2)

    def test_only_ambiguous_fraction_questions_replaced_after_retry(self):
        plan = deepcopy(GENERATED)
        first = plan['clases'][0]['preguntas'][0]
        first.update(enunciado='¿Qué fracción representa dos de ocho?', opciones=['2/8', '8/2', '2/8'])
        second = dict(QUESTION, enunciado='¿Qué parte se usó?', opciones=['3/6', '9/6', '1/2'])
        plan['clases'].append(dict(LESSON, titulo='Aplicación', preguntas=[second]))
        self.response.read.return_value = groq_response(plan)
        response = self.post(referencia='Pokémon GO (2016)', videojuego_id=579)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(self.http.call_count, 2)
        lessons = response.json()['clases']
        self.assertEqual(lessons[1]['titulo'], 'Aplicación')
        for lesson, answer in zip(lessons, ['El total de retos', '2/3']):
            question = lesson['preguntas'][0]
            self.assertEqual(question['opciones'][question['correcta']], answer)
            self.assertTrue(TutorQuestionSerializer(data=question).is_valid())
        plan['clases'][0]['titulo'] = ''
        self.response.read.return_value = groq_response(plan)
        self.assertEqual(self.post().status_code, 502)
        self.assertEqual(self.post(tema_id='lm-02', tema=TOPICS['lm-02'][0]).status_code, 502)
        self.response.read.return_value = groq_response({'resumen': 'Prueba', 'clases': []})
        self.assertEqual(self.post().status_code, 502)

    def test_ambiguous_or_wrong_numeric_answers_are_rejected(self):
        for prompt, choices, answer in [
            ('¿Qué fracción representa 4 goles sobre 8 oportunidades?', ['1/2', '2/4', '4/8'], 2),
            ('Simplifica 9/12.', ['1/2', '3/4'], 0),
            ('¿Qué fracción es equivalente a 4/12?', ['1/2', '1/3', '2/6'], 0),
            ('Simplifica 9/27.', ['3/9', '1/2', '1/3'], 0),
            ('¿Cuál es la mitad?', ['1/2', '1/-2'], 0),
            ('¿Cuánto es el 15 % de 200?', ['20', '25', '30'], 1),
            ('Resuelve 3x + 5 = 20', ['x = 4', 'x = 5'], 0),
            ('¿Cuál es la mitad?', ['1/2', '1/0'], 0),
        ]:
            with self.subTest(prompt=prompt):
                data = dict(QUESTION, enunciado=prompt, opciones=choices, correcta=answer)
                self.assertFalse(TutorQuestionSerializer(data=data).is_valid())
        data = dict(QUESTION, enunciado='Simplifica 9/12.', opciones=['1/4', '3/4'])
        self.assertTrue(TutorQuestionSerializer(data=data).is_valid())

    def test_provider_failure_does_not_leak_details_or_end_login(self):
        for provider_status, expected in [(401, 503), (403, 503), (429, 429), (500, 502)]:
            with self.subTest(status=provider_status):
                self.response.status = provider_status
                result = self.post()
                self.assertEqual(result.status_code, expected)
                self.assertNotIn('dummy-test-key', str(result.content))
        self.connection.request.side_effect = TimeoutError()
        self.assertEqual(self.post().status_code, 504)
        self.connection.request.side_effect = OSError('dummy-test-key')
        self.assertNotIn('dummy-test-key', str(self.post().content))

    @override_settings(TUTOR_API_KEY='')
    def test_missing_key_does_not_contact_provider(self):
        self.assertEqual(self.post().status_code, 503)
        self.assertFalse(self.http.called)

    def test_throttle_by_student(self):
        for _ in range(12):
            self.assertEqual(self.post().status_code, 200)
        self.assertEqual(self.post().status_code, 429)
        self.assertEqual(self.http.call_count, 1)
