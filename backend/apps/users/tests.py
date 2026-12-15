from datetime import timedelta
from unittest import skipUnless

from django.contrib.auth.hashers import check_password
from django.contrib.sessions.models import Session
from django.db import connection
from django.test import TransactionTestCase
from django.utils import timezone
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import RefreshToken

from apps.gamification.models import ActividadDiariaRacha, ReglaNivel
from .models import PerfilEstudiante, Usuario, ZonaLogica


@skipUnless(connection.vendor == 'sqlite', 'Ejecutar con DB_NAME vacío.')
class SesionTests(TransactionTestCase):
    databases = {'default'} if connection.vendor == 'sqlite' else set()
    modelos = (Usuario, ZonaLogica, ReglaNivel, PerfilEstudiante, ActividadDiariaRacha)

    def setUp(self):
        with connection.schema_editor() as editor:
            for modelo in self.modelos:
                editor.create_model(modelo)
        self.addCleanup(self.limpiar)
        self.client = APIClient()
        self.datos = dict(alias='Luna', identificador='@luna', es_identificador_manual=True,
                          password='ejemplo-temporal')
        alta = self.post('register', self.datos)
        self.assertEqual(alta.status_code, 201)
        self.tokens = alta.data['tokens']

    def limpiar(self):
        with connection.schema_editor() as editor:
            for modelo in reversed(self.modelos):
                editor.delete_model(modelo)

    def post(self, accion, datos):
        return self.client.post(f'/api/auth/{accion}/', datos, format='json')

    def usar(self, access):
        self.client.credentials(HTTP_AUTHORIZATION='Bearer ' + access)

    def test_registro_y_login(self):
        usuario = Usuario.objects.get()
        self.assertTrue(check_password(self.datos['password'], usuario.password_hash))
        self.assertEqual(self.post('register', dict(self.datos, alias='Sol')).status_code, 400)
        self.assertEqual(self.post('register', dict(self.datos, alias='')).status_code, 400)
        self.assertEqual(self.post('login', dict(self.datos, password='otra')).status_code, 401)
        self.assertEqual(self.post('login', self.datos).status_code, 200)

    def test_registro_rechaza_datos_vacios_y_duplicados_sin_marca_manual(self):
        for alias, campos in [
            ('Nube', {'identificador': '@nube', 'password': '      '}),
            ('Cielo', {'identificador': '@'}),
            ('Sol', {'identificador': '@LUNA', 'es_identificador_manual': False}),
        ]:
            with self.subTest(alias=alias):
                datos = {**self.datos, 'alias': alias, **campos}
                self.assertEqual(self.post('register', datos).status_code, 400)
                self.assertEqual(Usuario.objects.count(), 1)

    def test_registro_automatico_y_acceso_con_alias(self):
        datos = dict(alias='Luz azul', password='  ejemplo con espacios  ')
        alta = self.post('register', datos)
        self.assertEqual(alta.status_code, 201)
        self.assertTrue(alta.data['usuario']['identificador'].startswith('@luz.azul_'))
        acceso = self.post('login', dict(username=datos['alias'], password=datos['password']))
        self.assertEqual(acceso.status_code, 200)
        self.assertEqual(acceso.data['usuario']['id_usuario'], alta.data['usuario']['id_usuario'])

    def test_identificador_de_acceso_tiene_prioridad_sobre_alias_ajeno(self):
        Usuario.objects.update(alias='Nube')
        datos = dict(self.datos, alias='Sol', identificador='@nube', password='otra-clave')
        self.assertEqual(self.post('register', datos).status_code, 201)
        for nombre in ['nube', '@NUBE']:
            respuesta = self.post('login', dict(datos, identificador=nombre))
            self.assertEqual(respuesta.status_code, 200)
            self.assertEqual(respuesta.data['usuario']['alias'], 'Sol')

    def test_cierre_revoca_ambos_tokens_y_respeta_otro_dispositivo(self):
        otro = self.post('login', self.datos).data['tokens']
        refresh = {'refresh': self.tokens['refresh']}
        nuevo = self.post('refresh', refresh).data['access']
        self.usar(self.tokens['access'])
        self.assertEqual(self.client.get('/api/users/me/').status_code, 200)
        self.assertEqual(self.post('logout', {}).status_code, 204)
        for token in [self.tokens['access'], nuevo]:
            self.usar(token)
            self.assertEqual(self.client.get('/api/users/me/').status_code, 401)
        self.client.credentials()
        self.assertEqual(self.post('refresh', refresh).status_code, 401)
        self.usar(otro['access'])
        self.assertEqual(self.client.get('/api/users/me/').status_code, 200)

    def test_cierre_con_refresh_es_idempotente(self):
        self.assertEqual(self.post('logout', {'refresh': 'invalido'}).status_code, 401)
        for _ in range(2):
            self.assertEqual(self.post('logout', {'refresh': self.tokens['refresh']}).status_code, 204)
        self.usar(self.tokens['access'])
        self.assertEqual(self.client.get('/api/users/me/').status_code, 401)

    def test_renovacion_persistente_y_reintento_tras_perder_la_respuesta(self):
        sid = RefreshToken(self.tokens['refresh'])['sid']
        Session.objects.filter(pk=sid).update(expire_date=timezone.now() + timedelta(minutes=5))
        intento = {'refresh': self.tokens['refresh'], 'renovacion_id': 'a' * 32}
        respuesta = self.post('refresh', intento)
        self.assertEqual(respuesta.status_code, 200)
        vigente = respuesta.data['refresh']
        self.assertNotEqual(vigente, intento['refresh'])
        self.assertEqual(RefreshToken(vigente)['sid'], sid)
        vencimiento = Session.objects.get(pk=sid).expire_date
        self.assertGreater(vencimiento, timezone.now() + timedelta(days=29))
        self.assertEqual(self.post('refresh', intento).data['refresh'], vigente)
        self.assertEqual(Session.objects.get(pk=sid).expire_date, vencimiento)
        self.assertEqual(self.post('refresh', dict(intento, renovacion_id='b' * 32)).status_code, 401)
        self.assertEqual(self.post('refresh', {'refresh': intento['refresh']}).status_code, 401)
        siguiente = self.post('refresh', {'refresh': vigente, 'renovacion_id': 'b' * 32})
        self.assertEqual(siguiente.status_code, 200)
        self.assertEqual(self.post('refresh', intento).status_code, 401)
        self.assertEqual(self.post('logout', {'refresh': vigente}).status_code, 204)
        self.assertEqual(self.post('refresh', {'refresh': siguiente.data['refresh']}).status_code, 401)
        self.usar(siguiente.data['access'])
        self.assertEqual(self.client.get('/api/users/me/').status_code, 401)

    def test_renovar_no_reactiva_una_cuenta_inactiva_ni_una_sesion_vencida(self):
        intento = {'refresh': self.tokens['refresh'], 'renovacion_id': 'c' * 32}
        Usuario.objects.update(esta_activo=False)
        self.assertEqual(self.post('refresh', intento).status_code, 401)
        Usuario.objects.update(esta_activo=True)
        Session.objects.update(expire_date=timezone.now() - timedelta(seconds=1))
        self.assertEqual(self.post('refresh', intento).status_code, 401)

    def test_perfil_y_permisos(self):
        self.assertEqual(self.client.post('/api/exercises/submit/', {}).status_code, 401)
        zona = ZonaLogica.objects.create(nombre_zona='Norte')
        PerfilEstudiante.objects.update(puntos_totales=42, id_zona=zona)
        self.usar(self.tokens['access'])
        datos = self.client.get('/api/users/me/').data
        self.assertEqual(datos['perfil']['puntos_totales'], 42)
        self.assertEqual(datos['perfil']['zona']['nombre_zona'], 'Norte')
        self.assertNotIn('password_hash', datos)
        self.assertEqual(self.client.get('/admin/learning/tema/').status_code, 302)
        Usuario.objects.update(rol='DOCENTE')
        for ruta in ['users/me/', 'learning/progreso/', 'arena/inicio/']:
            self.assertEqual(self.client.get('/api/' + ruta).status_code, 403)
