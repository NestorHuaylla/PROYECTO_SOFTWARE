"""Pruebas del flujo REST con esquema aislado en memoria (DB_NAME vacío)."""
from datetime import timedelta
from io import StringIO
from unittest import skipUnless
from unittest.mock import patch
from uuid import uuid4

from django.core.management import call_command
from django.contrib import admin
from django.db import connection
from django.forms import inlineformset_factory
from django.test import TransactionTestCase
from django.utils import timezone
from rest_framework.test import APIClient

from apps.gamification.models import ActividadDiariaRacha, ReglaNivel
from apps.users.models import Usuario, PerfilEstudiante, ZonaLogica
from apps.users.serializers import UsuarioPerfilSerializer
from .admin import OpcionesFormSet
from .models import (Tema, Microleccion, Ejercicio, OpcionEjercicio, IntentoEjercicio,
                     InscripcionTema, ProgresoAnalogia)
from .tutor_catalog import TOPICS


@skipUnless(connection.vendor == 'sqlite', 'Ejecutar con DB_NAME vacío en memoria.')
class ProgresoTests(TransactionTestCase):
    databases = {'default'} if connection.vendor == 'sqlite' else set()
    models = (Usuario, ZonaLogica, ReglaNivel, PerfilEstudiante, ActividadDiariaRacha, Tema, Microleccion,
              Ejercicio, OpcionEjercicio, IntentoEjercicio, InscripcionTema, ProgresoAnalogia)
    root = '/api/learning/'

    def setUp(self):
        super().setUp()
        with connection.schema_editor() as schema:
            for model in self.models:
                schema.create_model(model)
        self.addCleanup(self.drop_schema)
        self.user = Usuario.objects.create(alias='Luz')
        self.user.is_authenticated = True
        self.profile = PerfilEstudiante.objects.create(id_usuario=self.user)
        self.client = APIClient()
        self.client.force_authenticate(user=self.user)
        self.topic = Tema.objects.create(codigo_tema='lm-01', nombre=TOPICS['lm-01'][0])
        self.lesson = Microleccion.objects.create(id_tema=self.topic, titulo='Partes de un todo')
        self.exercise = Ejercicio.objects.create(
            id_microleccion=self.lesson, enunciado='¿La mitad de doce?', solucion_correcta='6',
            explicacion_retroalimentacion='Divide 12 entre 2.',
        )
        self.answer = {'id_ejercicio': self.exercise.pk, 'respuesta_enviada': '6',
                       'client_request_uuid': str(uuid4())}

    def drop_schema(self):
        with connection.schema_editor() as schema:
            for model in reversed(self.models):
                schema.delete_model(model)

    def submit(self, **changes):
        return self.client.post(self.root + 'ejercicios/responder/', {**self.answer, **changes}, format='json')

    def test_reenvio_y_aislamiento(self):
        self.assertEqual(self.submit(respuesta_enviada=' ').status_code, 400)
        self.assertEqual(self.submit(client_request_uuid='incorrecto').status_code, 400)
        initial = self.submit()
        self.assertEqual(initial.status_code, 201)
        self.assertTrue(initial.data['es_correcta'])
        self.assertEqual(initial.data['inscripcion']['resueltos'], [self.exercise.pk])
        replay = self.submit()
        self.assertEqual(replay.status_code, 200)
        self.assertEqual(replay.data['retroalimentacion'], initial.data['retroalimentacion'])
        self.assertEqual(self.submit(respuesta_enviada='3').status_code, 409)
        other = Usuario.objects.create(alias='Ana')
        other.is_authenticated = True
        PerfilEstudiante.objects.create(id_usuario=other)
        self.client.force_authenticate(user=other)
        self.assertEqual(self.submit().status_code, 409)
        self.assertEqual(self.client.get(self.root + 'progreso/').data['inscripciones'], [])
        self.assertEqual(IntentoEjercicio.objects.count(), 1)
        self.client.force_authenticate(user=self.user)
        progress = self.client.get(self.root + 'progreso/').data
        self.assertEqual(progress['temas'][0]['total_microlecciones'], 1)
        self.assertTrue(progress['inscripciones'][0]['completado'])

    def test_publicacion_y_opciones(self):
        path = self.root + f'temas/{self.topic.pk}/microlecciones/'
        for letra in ['A', 'B']:
            OpcionEjercicio.objects.create(id_ejercicio=self.exercise, codigo_opcion=letra,
                                          texto_opcion=letra, es_correcta=letra == 'B')
        self.assertEqual(self.client.get(path).data[0]['ejercicios_ids'], [self.exercise.pk])
        self.assertEqual(self.submit().status_code, 400)
        self.assertFalse(self.submit(respuesta_enviada='a').data['es_correcta'])
        result = self.submit(respuesta_enviada='B', client_request_uuid=str(uuid4()))
        self.assertTrue(result.data['inscripcion']['completado'])
        self.lesson.publicada = False
        self.lesson.save()
        self.assertEqual(self.client.get(path).data, [])
        self.assertEqual(self.submit().status_code, 404)
        self.assertFalse(self.client.get(self.root+'inscripciones/').data[0]['completado'])
        self.topic.activo = False
        self.topic.save()
        self.assertEqual(self.client.get(self.root+'temas/').data, [])

    def test_inscripcion_y_contenido_sin_soluciones_publicas(self):
        path = self.root + 'inscripciones/'
        for estado in [201, 200]:
            result = self.client.post(path, {'id_tema': str(self.topic.pk)})
            self.assertEqual(result.status_code, estado)
            self.assertEqual(result.data['ejercicios_totales_tema'], 1)
        path = self.root + f'microlecciones/{self.lesson.pk}/'
        content = self.client.get(path).data
        self.assertEqual(len(content['ejercicios']), 1)
        self.assertNotIn('solucion_correcta', content['ejercicios'][0])
        self.exercise.activo = False
        self.exercise.save()
        self.assertEqual(self.client.get(path).data['ejercicios'], [])
        self.assertEqual(self.submit().status_code, 404)

    def test_rf06_explorar_niveles_y_retomar_sin_perder_el_avance(self):
        area = 'logicoMatematico'
        self.topic.area_curricular = area
        self.topic.nivel_dificultad = 2
        self.topic.save()
        basico = Tema.objects.create(nombre='Sumas', area_curricular=area, nivel_dificultad=1)
        ciencias = Tema.objects.create(nombre='Fuerzas', area_curricular='ciencias', nivel_dificultad=3)
        Tema.objects.create(nombre='Retirado', area_curricular=area, nivel_dificultad=2, activo=False)
        self.lesson.orden_secuencia = 1
        self.lesson.save()
        segunda = Microleccion.objects.create(id_tema=self.topic, titulo='Práctica', orden_secuencia=2)
        pendiente = Ejercicio.objects.create(id_microleccion=segunda, enunciado='Mitad de ocho',
                                             solucion_correcta='4')
        Microleccion.objects.create(id_tema=self.topic, titulo='Borrador', publicada=False)
        Microleccion.objects.create(id_tema=ciencias, titulo='Dinámica')

        catalogo = self.client.get(self.root+'progreso/').data['temas']
        self.assertEqual([(t['id_tema'], t['area_curricular'], t['nivel_dificultad'],
                           t['total_microlecciones']) for t in catalogo], [
            (basico.pk, area, 1, 0), (self.topic.pk, area, 2, 2), (ciencias.pk, 'ciencias', 3, 1),
        ])
        clases = self.client.get(self.root+f'temas/{self.topic.pk}/microlecciones/').data
        self.assertEqual([c['ejercicios_ids'] for c in clases], [[self.exercise.pk], [pendiente.pk]])
        self.assertEqual(self.submit().status_code, 201)
        path = self.root+'inscripciones/'
        otra = self.client.post(path, {'id_tema': ciencias.pk})
        self.assertEqual(otra.data['resueltos'], [])
        volver = self.client.post(path, {'id_tema': self.topic.pk})
        self.assertEqual(volver.status_code, 200)
        self.assertEqual(volver.data['resueltos'], [self.exercise.pk])
        self.assertEqual(volver.data['ejercicios_totales_tema'], 2)
        self.assertFalse(volver.data['completado'])
        progreso = self.client.get(self.root+'progreso/').data['inscripciones']
        self.assertEqual(progreso[0]['id_tema'], self.topic.pk)
        self.assertEqual(progreso[0]['ejercicios_completados'], 1)
        self.assertEqual(IntentoEjercicio.objects.count(), 1)

    def test_tema_activo_requiere_un_area_y_nivel_que_flutter_pueda_mostrar(self):
        formulario = admin.site._registry[Tema].get_form(None)
        datos = dict(nombre='Prueba', codigo_tema='ejemplo', activo='True', nivel_dificultad=1)
        for area in ['', 'Matemáticas']:
            with self.subTest(area=area):
                self.assertIn('area_curricular', formulario(dict(datos, area_curricular=area)).errors)
        for nivel in ('', 0, -1):
            with self.subTest(nivel=nivel):
                form = formulario(dict(datos, area_curricular='ciencias', nivel_dificultad=nivel))
                self.assertIn('nivel_dificultad', form.errors)
        self.assertTrue(formulario(dict(datos, area_curricular='logicoMatematico')).is_valid())

    def test_admin_puede_cambiar_la_respuesta_correcta_y_permutar_codigos(self):
        # Reproducir en memoria las dos restricciones del esquema PostgreSQL.
        with connection.cursor() as cur:
            cur.execute('CREATE UNIQUE INDEX opcion_correcta_unica ON opcion_ejercicio '
                        '(id_ejercicio) WHERE es_correcta')
            cur.execute('CREATE UNIQUE INDEX opcion_por_codigo ON opcion_ejercicio '
                        '(id_ejercicio, upper(codigo_opcion))')
        forms = inlineformset_factory(Ejercicio, OpcionEjercicio, formset=OpcionesFormSet,
                                      fields=['codigo_opcion', 'texto_opcion', 'es_correcta'])
        datos = {'op-TOTAL_FORMS': 2, 'op-INITIAL_FORMS': 2}
        for i, letra in enumerate(['A', 'B']):
            opcion = OpcionEjercicio.objects.create(id_ejercicio=self.exercise, codigo_opcion=letra,
                                                    texto_opcion=letra, es_correcta=i == 1)
            datos.update({f'op-{i}-id_opcion': opcion.pk, f'op-{i}-codigo_opcion': letra,
                          f'op-{i}-texto_opcion': letra, f'op-{i}-es_correcta': str(i == 0)})
        for primero, segundo in [('A', 'B'), ('B', 'A')]:
            datos.update({'op-0-codigo_opcion': primero, 'op-1-codigo_opcion': segundo})
            formset = forms(datos, prefix='op', instance=self.exercise)
            self.assertTrue(formset.is_valid(), formset.errors)
            formset.save()
            self.assertEqual(OpcionEjercicio.objects.get(es_correcta=True).codigo_opcion, primero)
            self.assertEqual(OpcionEjercicio.objects.filter(es_correcta=False).count(), 1)

    def test_admin_bloquea_alternativas_incompletas(self):
        forms = inlineformset_factory(Ejercicio, OpcionEjercicio, formset=OpcionesFormSet,
                                      fields=['codigo_opcion', 'texto_opcion', 'es_correcta'])
        self.exercise.tipo_ejercicio = 'OPCION_MULTIPLE'
        data = {'op-TOTAL_FORMS': 0, 'op-INITIAL_FORMS': 0}
        self.assertFalse(forms(data, prefix='op', instance=self.exercise).is_valid())
        data.update({'op-TOTAL_FORMS': 2, 'op-0-codigo_opcion': 'A', 'op-0-texto_opcion': 'Uno',
                     'op-0-es_correcta': 'True', 'op-1-codigo_opcion': 'B', 'op-1-texto_opcion': '  '})
        self.assertFalse(forms(data, prefix='op', instance=self.exercise).is_valid())
        data['op-1-texto_opcion'] = 'Dos'
        self.assertTrue(forms(data, prefix='op', instance=self.exercise).is_valid())

    def test_admin_exige_solucion_y_retroalimentacion(self):
        forms = inlineformset_factory(Ejercicio, OpcionEjercicio, formset=OpcionesFormSet,
                                      fields=['codigo_opcion', 'texto_opcion', 'es_correcta'])
        data = {'op-TOTAL_FORMS': 0, 'op-INITIAL_FORMS': 0}
        self.assertTrue(forms(data, prefix='op', instance=self.exercise).is_valid())
        self.exercise.solucion_correcta = ''
        self.assertFalse(forms(data, prefix='op', instance=self.exercise).is_valid())
        self.exercise.solucion_correcta = '6'
        self.exercise.explicacion_retroalimentacion = ''
        self.assertFalse(forms(data, prefix='op', instance=self.exercise).is_valid())

    @patch('apps.learning.tutor_service.cached_plan')
    def test_plan_remoto_caducado_conserva_resumen(self, cached):
        plan_id = uuid4()
        cached.return_value = {
            'plan': {'referencia': 'Fútbol', 'resumen': 'Partes iguales', 'clases': [{'preguntas': [{}]}]},
            'material': {'tema_id': 'lm-01', 'enfoque': 'desdeCero'},
        }
        path = self.root + 'analogias/'
        data = {'plan_id': str(plan_id), 'tema_id': 'lm-01', 'referencia': 'Fútbol',
                'enfoque': 'desdeCero', 'clase_actual': 1, 'pregunta_actual': 1, 'completado': False}
        self.assertEqual(self.client.put(path, data, format='json').status_code, 204)
        cached.assert_called_with(self.user.pk, plan_id)
        self.assertEqual(self.client.get(f'{path}{plan_id}/').status_code, 200)
        cached.return_value = None
        self.assertEqual(self.client.get(f'{path}{plan_id}/').status_code, 404)
        progress = self.client.get(self.root + 'progreso/').data['analogias']
        self.assertEqual(progress[0]['resumen'], 'Partes iguales')

    def test_marcador_y_preferencia_sin_premios(self):
        data = {'tema_id': 'lm-01', 'referencia': 'DOOM (2016)', 'videojuego_rawg_id': 43,
                'enfoque': 'desdeCero', 'clase_actual': 2, 'pregunta_actual': 1, 'completado': False}
        path = self.root + 'analogias/'
        self.assertEqual(self.client.put(path, {**data, 'clase_actual': 4}, format='json').status_code, 400)
        self.assertEqual(self.client.put(path, data, format='json').status_code, 204)
        data.update(completado=True, pregunta_actual=None)
        self.assertEqual(self.client.put(path, data, format='json').status_code, 204)
        self.assertEqual(ProgresoAnalogia.objects.count(), 1)
        snapshot = self.client.get(self.root + 'progreso/').data
        self.assertTrue(snapshot['analogias'][0]['local'])
        self.assertTrue(snapshot['analogias'][0]['completado'])
        self.assertEqual(snapshot['inscripciones'], [])
        pref = {'es_videojuego': True, 'referencia': 'DOOM', 'videojuego_anio': 2016, 'videojuego_rawg_id': 43}
        self.assertEqual(self.client.put(self.root + 'preferencia/', pref, format='json').status_code, 204)
        self.profile.refresh_from_db()
        self.assertEqual(self.profile.videojuego_rawg_id, 43)
        self.assertEqual(self.profile.puntos_totales, 0)
        self.profile.racha_actual_dias = 5
        self.profile.ultima_fecha_racha_lima = timezone.localdate() - timedelta(days=2)
        self.profile.save()
        hoy = timezone.localdate()
        ActividadDiariaRacha.objects.create(id_perfil=self.profile, fecha_lima=hoy)
        profile = UsuarioPerfilSerializer(self.user).data['perfil']
        self.assertEqual(profile['racha_actual_dias'], 0)
        self.assertEqual(profile['dias_activos'], [hoy.isoweekday()])

    def test_borradores_no_sobrescriben_contenido(self):
        for code, (name, _) in TOPICS.items():
            if code != 'lm-01':
                Tema.objects.create(codigo_tema=code, nombre=name)
        for _ in range(2):
            call_command('preparar_aprendizaje', aplicar=True, stdout=StringIO())
        self.assertEqual(Microleccion.objects.count(), len(TOPICS))
        self.assertEqual(Ejercicio.objects.filter(activo=False).count(), len(TOPICS) - 1)
        self.assertEqual(Microleccion.objects.get(publicada=True).pk, self.lesson.pk)

    def test_publicar_solo_temas_nuevos_y_evaluar_el_banco(self):
        tema = Tema.objects.create(codigo_tema='lm-02', nombre=TOPICS['lm-02'][0])
        call_command('preparar_aprendizaje', stdout=StringIO())
        self.assertFalse(Microleccion.objects.filter(id_tema=tema).exists())
        call_command('preparar_aprendizaje', aplicar=True, publicar=True, stdout=StringIO())
        clase = Microleccion.objects.get(id_tema=tema, publicada=True)
        ejercicio = Ejercicio.objects.get(id_microleccion=clase, activo=True)
        self.assertEqual(self.submit(id_ejercicio=ejercicio.pk, respuesta_enviada='C').data['es_correcta'], True)
        self.assertEqual(Microleccion.objects.get(id_tema=self.topic).pk, self.lesson.pk)
