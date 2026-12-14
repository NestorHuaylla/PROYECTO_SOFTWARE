"""Ejecutar con DB_NAME vacío. El esquema de prueba solo existe en SQLite en memoria."""
import asyncio
import secrets
from datetime import timedelta
from unittest import skipUnless
from unittest.mock import patch
from uuid import uuid4

from asgiref.sync import sync_to_async
from asgiref.testing import ApplicationCommunicator
from django.db import connection
from django.test import TransactionTestCase, override_settings
from django.utils import timezone
from rest_framework.test import APIClient
from apps.users.views import generar_tokens
from rest_framework_simplejwt.backends import TokenBackend

from apps.gamification.models import ReglaNivel
from apps.learning.models import Ejercicio, Microleccion, OpcionEjercicio, Tema
from apps.users.models import PerfilEstudiante, Usuario, ZonaLogica
from config.asgi import application
from .models import ConfigOponenteSimulado, RespuestaRetoArena, SesionRetoArena, SesionRetoPregunta


@skipUnless(connection.vendor == 'sqlite', 'Usar DB_NAME vacío para las pruebas de Arena.')
@override_settings(ARENA_ESPERA_SEG=30)
class ArenaTests(TransactionTestCase):
    databases = {'default'} if connection.vendor == 'sqlite' else set()
    modelos = (ZonaLogica, Usuario, ReglaNivel, PerfilEstudiante, Tema, Microleccion, Ejercicio,
               OpcionEjercicio, ConfigOponenteSimulado, SesionRetoArena, SesionRetoPregunta, RespuestaRetoArena)
    url = '/api/arena/'

    def setUp(self):
        super().setUp()
        with connection.schema_editor() as editor:
            for model in self.modelos:
                editor.create_model(model)
        self.addCleanup(self.limpiar)
        self.zona = ZonaLogica.objects.create(nombre_zona='Norte')
        self.sur = ZonaLogica.objects.create(nombre_zona='Sur')
        self.nivel = ReglaNivel.objects.create(nivel=1)
        self.a, self.b, self.c = [self.alumno(alias) for alias in ['Luz', 'Ana', 'Juan']]
        self.tema = self.crear_tema('Fracciones')
        self.otro = self.crear_tema('Ecuaciones')
        self.client = APIClient()

    def limpiar(self):
        with connection.schema_editor() as editor:
            for model in reversed(self.modelos):
                editor.delete_model(model)

    def alumno(self, alias):
        u = Usuario.objects.create(alias=alias)
        u.is_authenticated = True
        return PerfilEstudiante.objects.create(id_usuario=u, id_zona=self.zona, nivel_actual=self.nivel)

    def crear_tema(self, nombre):
        tema = Tema.objects.create(nombre=nombre, revisado_docente=True)
        leccion = Microleccion.objects.create(id_tema=tema, titulo=nombre)
        self.crear_ejercicio(leccion)
        return tema

    def crear_ejercicio(self, leccion):
        ej = Ejercicio.objects.create(id_microleccion=leccion, enunciado='Elige uno', puntos_base=12,
                                      tiempo_limite_seg=20, explicacion_retroalimentacion='Uno.')
        for codigo, texto in [('A', '1'), ('B', '2')]:
            OpcionEjercicio.objects.create(id_ejercicio=ej, codigo_opcion=codigo, texto_opcion=texto,
                                           es_correcta=codigo == 'A')
        return ej

    def llamar(self, alumno, ruta, data=None, metodo=None):
        self.client.force_authenticate(user=alumno.id_usuario)
        if data is None:
            return self.client.get(self.url + ruta)
        return getattr(self.client, metodo or 'post')(self.url + ruta, data, format='json')

    def buscar(self, alumno, tema=None, **extra):
        return self.llamar(alumno, 'emparejar/', {'id_tema': (tema or self.tema).pk, **extra})

    def pareja(self):
        primero = self.buscar(self.a)
        segundo = self.buscar(self.b)
        self.assertEqual(primero.status_code, 201)
        self.assertEqual(segundo.status_code, 200)
        self.assertEqual(primero.data['id_sesion'], segundo.data['id_sesion'])
        return segundo.data

    def jugar(self, alumno, sala, valor='A', clave=None):
        return self.llamar(alumno, 'responder/', {
            'id_sesion_pregunta': sala['preguntas'][0]['id_sesion_pregunta'],
            'respuesta_enviada': valor, 'client_request_uuid': str(clave or uuid4()),
            'tiempo_respuesta_ms': -20000, 'puntos_ganados': 9000,
        })

    def test_zona_persistente_sin_gps_ni_cambio_durante_busqueda(self):
        self.assertEqual(self.client.get(self.url+'inicio/').status_code, 401)
        self.a.id_zona = None
        self.a.save()
        self.assertEqual(self.buscar(self.a).status_code, 400)
        self.assertEqual(self.llamar(self.a, 'zonas/', {'id_zona': self.sur.pk}, 'put').status_code, 200)
        self.assertEqual(self.llamar(self.a, 'inicio/').data['id_zona'], self.sur.pk)
        sid = self.buscar(self.a).data['id_sesion']
        self.assertEqual(self.llamar(self.a, 'zonas/', {'id_zona': self.zona.pk}, 'put').status_code, 409)
        self.assertEqual(self.llamar(self.a, f'sesiones/{sid}/cancelar/', {}).data['estado_sesion'], 'CANCELADA')
        self.assertIsNone(self.llamar(self.a, 'inicio/').data['sesion'])

    def test_una_sola_sala_y_mismos_criterios(self):
        sid = self.buscar(self.a).data['id_sesion']
        self.assertEqual(self.buscar(self.a).data['id_sesion'], sid)
        self.b.id_zona = self.sur
        self.b.save()
        self.c.nivel_actual = ReglaNivel.objects.create(nivel=2)
        self.c.save()
        for alumno in [self.b, self.c]:
            self.assertNotEqual(self.buscar(alumno).data['id_sesion'], sid)
        self.assertNotEqual(self.buscar(self.alumno('Sol'), self.otro).data['id_sesion'], sid)
        self.assertEqual(self.buscar(self.alumno('Max')).data['id_sesion'], sid)
        self.assertEqual(SesionRetoArena.objects.count(), 4)

    def test_solo_banco_revisado_y_publicado(self):
        self.tema.revisado_docente = False
        self.tema.save()
        Microleccion.objects.filter(id_tema=self.otro).update(publicada=False)
        self.assertEqual(self.llamar(self.a, 'inicio/').data['temas'], [])
        for tema in (self.tema, self.otro):
            self.assertEqual(self.buscar(self.a, tema).status_code, 400)
        self.assertFalse(SesionRetoArena.objects.exists())

    def test_alternativas_incompletas_se_excluyen_antes_de_buscar(self):
        opcion = OpcionEjercicio.objects.get(id_ejercicio__id_microleccion__id_tema=self.tema,
                                            codigo_opcion='B')
        for texto, codigo in [(None, 'B'), ('   ', 'B'), ('2', 'a'), ('2', None)]:
            with self.subTest(texto=texto, codigo=codigo):
                opcion.texto_opcion, opcion.codigo_opcion = texto, codigo
                opcion.save()
                temas = self.llamar(self.a, 'inicio/').data['temas']
                self.assertEqual([t['id_tema'] for t in temas], [self.otro.pk])
                self.assertEqual(self.buscar(self.a).status_code, 400)
        self.assertFalse(SesionRetoArena.objects.exists())

    def test_opcion_retirada_durante_reto_cancela_la_sala(self):
        sala = self.pareja()
        OpcionEjercicio.objects.filter(id_ejercicio__id_microleccion__id_tema=self.tema).update(
            texto_opcion=None)
        detalle = self.llamar(self.a, f"sesiones/{sala['id_sesion']}/")
        self.assertEqual(detalle.data['estado_sesion'], 'CANCELADA')
        self.assertEqual(detalle.data['preguntas'], [])

    def test_pertenencia_reenvios_y_marcador(self):
        sala = self.pareja()
        path = f"sesiones/{sala['id_sesion']}/"
        self.assertEqual(self.llamar(self.c, path).status_code, 404)
        self.assertEqual(self.jugar(self.c, sala).status_code, 404)
        self.assertNotIn('id_estudiante_1', sala)
        self.assertNotIn('es_correcta', sala['preguntas'][0]['ejercicio']['opciones'][0])
        clave = uuid4()
        res = self.jugar(self.a, sala, clave=clave)
        self.assertEqual(res.status_code, 201)
        self.assertGreaterEqual(res.data['respuesta']['tiempo_respuesta_ms'], 0)
        self.assertEqual(self.jugar(self.b, sala, clave=clave).status_code, 409)
        self.assertEqual(self.jugar(self.a, sala).status_code, 409)
        final = self.jugar(self.b, sala, 'B').data['sesion']
        self.assertEqual(final['estado_sesion'], 'FINALIZADA')
        self.assertEqual((final['mis_puntos'], final['puntos_rival']), (0, 12))
        self.assertEqual(final['revision'][0]['elegida'], '2')
        self.assertEqual(self.jugar(self.a, sala, clave=clave).status_code, 200)
        self.assertEqual(RespuestaRetoArena.objects.count(), 2)
        self.assertEqual(self.llamar(self.a, 'historial/').data[0]['mis_puntos'], 12)
        self.assertEqual(self.llamar(self.c, 'historial/').data, [])

    def test_tiempo_del_servidor_y_reconexion(self):
        self.crear_ejercicio(Microleccion.objects.get(id_tema=self.tema))
        sala = self.pareja()
        sid = sala['id_sesion']
        self.assertEqual(sala['total_preguntas'], 2)
        inicio = sala['fecha_inicio']
        with patch('apps.arena.service.timezone.now', return_value=inicio + timedelta(seconds=23)):
            self.assertEqual(self.jugar(self.a, sala).status_code, 409)
            actual = self.llamar(self.b, 'inicio/').data['sesion']
            self.assertEqual(actual['preguntas'][0]['numero_orden'], 2)
        with patch('apps.arena.service.timezone.now', return_value=inicio + timedelta(seconds=50)):
            final = self.llamar(self.b, f'sesiones/{sid}/').data
        self.assertEqual(final['estado_sesion'], 'FINALIZADA')
        self.assertEqual(final['mis_puntos'], 0)
        self.assertIsNone(final['revision'][0]['elegida'])

    def test_simulado_solo_tras_espera_y_aceptacion(self):
        sid = self.buscar(self.a).data['id_sesion']
        self.assertEqual(self.buscar(self.a, contra_bot=True, id_sesion=sid).status_code, 409)
        SesionRetoArena.objects.filter(pk=sid).update(fecha_creacion=timezone.now()-timedelta(seconds=31))
        self.assertTrue(self.llamar(self.a, f'sesiones/{sid}/').data['puede_aceptar_bot'])
        self.assertNotEqual(self.buscar(self.b).data['id_sesion'], sid)
        sala = self.buscar(self.a, contra_bot=True, id_sesion=sid).data
        self.assertTrue(sala['es_oponente_simulado'])
        self.assertEqual(sala['rival'], 'Rival simulado')
        with patch('apps.arena.service.timezone.now', return_value=sala['fecha_inicio'] + timedelta(seconds=14)):
            self.assertEqual(self.jugar(self.a, sala).data['sesion']['estado_sesion'], 'FINALIZADA')
        self.assertEqual(RespuestaRetoArena.objects.filter(es_respuesta_bot=True).count(), 1)

    def test_cancelar_si_el_docente_retira_el_ejercicio(self):
        sala = self.pareja()
        Ejercicio.objects.filter(id_microleccion__id_tema=self.tema).update(activo=False)
        actual = self.llamar(self.a, f"sesiones/{sala['id_sesion']}/")
        self.assertEqual(actual.data['estado_sesion'], 'CANCELADA')
        self.assertEqual(actual.data['preguntas'], [])
        self.assertFalse(RespuestaRetoArena.objects.exists())

    def test_una_edicion_no_cambia_la_pregunta_para_el_segundo_jugador(self):
        sala = self.pareja()
        self.jugar(self.a, sala)
        ejercicio = Ejercicio.objects.get(id_microleccion__id_tema=self.tema)
        ejercicio.enunciado = 'La nueva pregunta pertenece al siguiente reto'
        ejercicio.save()
        actual = self.llamar(self.b, f"sesiones/{sala['id_sesion']}/").data
        self.assertEqual(actual['estado_sesion'], 'CANCELADA')
        self.assertEqual(actual['preguntas'], [])

    def test_historial_respeta_resultado_al_editar_o_retirar_pregunta(self):
        sala = self.pareja()
        self.jugar(self.a, sala)
        self.jugar(self.b, sala, 'B')
        ruta = f"sesiones/{sala['id_sesion']}/"
        ejercicio = Ejercicio.objects.get(id_microleccion__id_tema=self.tema)
        ejercicio.enunciado = 'Versión posterior'
        for visible in [True, False]:
            ejercicio.activo = visible
            ejercicio.save()
            datos = self.llamar(self.a, ruta).data
            self.assertEqual(datos['mis_puntos'], 12)
            self.assertEqual(len(datos['revision']), 1)
            revision = datos['revision'][0]
            self.assertNotEqual(revision['enunciado'], ejercicio.enunciado)
            self.assertTrue(revision['es_correcta'])
            self.assertEqual((revision['elegida'], revision['puntos']), ('A', 12))

    def test_historial_de_tema_eliminado_mantiene_el_marcador(self):
        sala = self.pareja()
        self.jugar(self.a, sala)
        self.jugar(self.b, sala)
        # PostgreSQL aplica ON DELETE SET NULL al retirar el tema.
        SesionRetoArena.objects.filter(pk=sala['id_sesion']).update(id_tema=None)
        item = self.llamar(self.a, 'historial/').data[0]
        self.assertEqual(item['tema_nombre'], 'Tema retirado')
        self.assertEqual(item['mis_puntos'], 12)

    def test_cambio_de_nivel_en_espera_no_empareja_con_nivel_distinto(self):
        sid = self.buscar(self.a).data['id_sesion']
        self.a.nivel_actual = ReglaNivel.objects.create(nivel=2)
        self.a.save()
        self.assertNotEqual(self.buscar(self.b).data['id_sesion'], sid)
        self.assertIsNone(self.llamar(self.a, 'inicio/').data['sesion'])

    def test_websocket_con_jwt_y_pertenencia(self):
        sid = self.buscar(self.a).data['id_sesion']
        async def abrir(token, autorizado):
            socket = ApplicationCommunicator(application, {
                'type': 'websocket', 'path': f'/ws/arena/{sid}/',
                'headers': [(b'authorization', b'Bearer '+token.encode())],
            })
            await socket.send_input({'type':'websocket.connect'})
            output = await socket.receive_output(timeout=5)
            self.assertEqual(output['type'], 'websocket.accept' if autorizado else 'websocket.close')
            if autorizado:
                self.assertIn('actualizar', (await socket.receive_output())['text'])
                pareja = await sync_to_async(self.buscar)(self.b)
                self.assertEqual(pareja.data['id_sesion'], sid)
                self.assertIn('actualizar', (await socket.receive_output())['text'])
            await socket.send_input({'type':'websocket.disconnect','code':1000})
            await socket.wait()
        signing = TokenBackend(algorithm='HS256', signing_key=secrets.token_urlsafe(48))
        with patch('rest_framework_simplejwt.state.token_backend', signing):
            asyncio.run(abrir('invalido', False))
            asyncio.run(abrir(generar_tokens(self.c.id_usuario)['access'], False))
            asyncio.run(abrir(generar_tokens(self.a.id_usuario)['access'], True))
