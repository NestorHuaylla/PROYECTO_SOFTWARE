"""Ensayo de integración en PostgreSQL y latencia HTTP/WebSocket por loopback."""
import asyncio
from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from http.client import HTTPConnection
import json
from math import ceil
import os
from pathlib import Path
import re
import secrets
import socket
import sys
import threading
from time import monotonic, sleep
from uuid import uuid4

import django
from django.conf import settings
from django.db import connection
from django.utils import timezone
import uvicorn
from websockets.asyncio.client import connect

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
schema = os.environ.get('KADIR_PRUEBA', '')
if not re.fullmatch(r'kadir_prueba_[0-9a-f]{32}', schema) or not __debug__:
    raise SystemExit('Usa verificar_piloto.sh sin optimización de Python.')
os.environ.update(DJANGO_SETTINGS_MODULE='config.settings', KADIR_HTTPS='False',
                  ALLOWED_HOSTS='127.0.0.1', SECRET_KEY=secrets.token_urlsafe(60),
                  ARENA_ESPERA_SEG='30', DEBUG='False')
settings.DATABASES['default']['OPTIONS']['options'] = f'-c search_path={schema}'
django.setup()

from django.contrib.auth.models import User
from django.core.management import call_command
from django.test import Client
from django.urls import reverse
from apps.arena import service as arena
from apps.arena.models import SesionRetoArena
from apps.learning.models import Tema, Microleccion, Ejercicio, OpcionEjercicio, IntentoEjercicio
from apps.users.models import Usuario, PerfilEstudiante
from apps.users.views import generar_tokens
from apps.gamification.models import HistorialPuntos


def verificar_administracion(tema, clase, ej):
    # Solo en el esquema nuevo y sin credenciales utilizables fuera de la prueba.
    cliente = Client(HTTP_HOST='127.0.0.1')
    ruta = reverse('admin:learning_ejercicio_change', args=[ej.pk])
    assert cliente.get(ruta).status_code == 302
    cliente.force_login(User.objects.create_superuser(username='editor_prueba', password=None))
    assert cliente.get(ruta).status_code == 200
    opciones = list(ej.opcionejercicio_set.order_by('pk'))
    prefijo = 'opcionejercicio_set'
    datos = dict(id_microleccion=clase.pk, enunciado=ej.enunciado, tipo_ejercicio='OPCION_MULTIPLE',
                 explicacion_retroalimentacion='Uno', tiempo_limite_seg=60, puntos_base=10,
                 activo='True', _save='Guardar')
    datos.update({f'{prefijo}-TOTAL_FORMS': 2, f'{prefijo}-INITIAL_FORMS': 2})
    for i, op in enumerate(opciones):
        datos.update({f'{prefijo}-{i}-id_opcion': op.pk, f'{prefijo}-{i}-codigo_opcion': op.codigo_opcion,
                      f'{prefijo}-{i}-texto_opcion': op.texto_opcion,
                      f'{prefijo}-{i}-es_correcta': str(i == 0)})
    # Una ficha incompleta se queda en pantalla, sin cambiar la respuesta previa.
    incompletos = {**datos, f'{prefijo}-1-texto_opcion': ' '}
    assert cliente.post(ruta, incompletos).status_code == 200
    assert ej.opcionejercicio_set.get(es_correcta=True).codigo_opcion == 'B'
    assert cliente.post(ruta, datos).status_code == 302
    assert ej.opcionejercicio_set.get(es_correcta=True).codigo_opcion == 'A'
    lista = f'/api/learning/temas/{tema.pk}/microlecciones/'
    assert cliente.get(lista).json()[0]['ejercicios_ids'] == [ej.pk]
    assert cliente.post(ruta, {**datos, 'activo': 'False'}).status_code == 302
    assert cliente.get(lista).json()[0]['ejercicios_ids'] == []
    assert cliente.post(ruta, datos).status_code == 302
    assert cliente.get(lista).json()[0]['ejercicios_ids'] == [ej.pk]
    print('Panel de administración, bloqueo de ficha incompleta, edición y catálogo OK')


def preparar():
    with connection.cursor() as cur:
        cur.execute("SELECT current_schema(), current_schemas(false)")
        assert cur.fetchone() == (schema, [schema])
        assert not connection.introspection.table_names()
        sql = (ROOT / 'sql/instalacion_nueva.sql').read_text()
        cur.execute(re.sub(r'\bpublic\b', schema, sql))
    call_command('migrate', interactive=False, verbosity=0)
    tema = Tema.objects.get(codigo_tema='lm-01')
    tema.revisado_docente = True
    tema.save()
    clase = Microleccion.objects.create(id_tema=tema, titulo='Prueba aislada', contenido_explicacion='Uno.')
    ej = Ejercicio.objects.create(id_microleccion=clase, enunciado='Selecciona uno',
                                  explicacion_retroalimentacion='Uno', tiempo_limite_seg=60)
    for letra, texto in [('A', 'Uno'), ('B', 'Dos')]:
        OpcionEjercicio.objects.create(id_ejercicio=ej, codigo_opcion=letra, texto_opcion=texto,
                                       es_correcta=letra == 'B')
    verificar_administracion(tema, clase, ej)
    tokens = []
    for i in range(20):
        u = Usuario.objects.create(identificador=f'@prueba{i}', alias=f'Prueba{i}')
        PerfilEstudiante.objects.create(id_usuario=u, id_zona_id=1, nivel_actual_id=1)
        tokens.append(generar_tokens(u)['access'])
    return tokens, tema.pk, ej.pk


def medir(nombre, tiempos, limite):
    orden = sorted(tiempos)
    p95 = orden[ceil(len(orden) * .95) - 1]
    exitos = sum(t <= limite for t in tiempos)
    print(f'{nombre} n={len(orden)} p95={p95:.0f}ms dentro={exitos}/{len(orden)}', flush=True)
    return p95 <= limite


async def ensayo(port, tokens, tema, ejercicio):
    asyncio.get_running_loop().set_default_executor(ThreadPoolExecutor(max_workers=20))

    def enviar(i, ruta, datos, metodo):
        inicio = monotonic()
        http = HTTPConnection('127.0.0.1', port, timeout=15)
        try:
            headers = {'Content-Type': 'application/json'}
            if i is not None:
                headers['Authorization'] = 'Bearer ' + tokens[i]
            body = json.dumps(datos) if datos is not None else None
            http.request(metodo or ('POST' if body else 'GET'), '/api/' + ruta + '/', body, headers)
            res = http.getresponse()
            raw = res.read()
            assert res.status in (200, 201, 204), (ruta, res.status)
            return (monotonic() - inicio) * 1000, json.loads(raw or b'{}')
        finally:
            http.close()

    async def pedir(i, ruta, datos=None, metodo=None):
        return await asyncio.to_thread(enviar, i, ruta, datos, metodo)

    cuenta = dict(alias='Piloto', identificador='@piloto', password=secrets.token_urlsafe(18))
    _, alta = await pedir(None, 'auth/register', cuenta)
    tokens.append(alta['tokens']['access'])
    await pedir(20, 'auth/logout', {})
    _, login = await pedir(None, 'auth/login', cuenta)
    tokens[20] = login['tokens']['access']
    await pedir(20, 'arena/zonas', dict(id_zona=1), 'PUT')
    intento = dict(id_ejercicio=ejercicio, respuesta_enviada='A', client_request_uuid=str(uuid4()))
    for _ in range(2):
        _, resultado = await pedir(20, 'learning/ejercicios/responder', intento)
        assert resultado['es_correcta']
    await pedir(20, 'auth/logout', {})
    _, login = await pedir(None, 'auth/login', cuenta)
    tokens[20] = login['tokens']['access']
    _, progreso = await pedir(20, 'learning/progreso')
    assert progreso['inscripciones'][0]['completado']
    _, datos = await pedir(20, 'users/me')
    assert datos['perfil']['puntos_totales'] == 10 and datos['perfil']['racha_actual_dias'] == 1
    print('Registro, inicio, zona, reenvío y progreso al reingresar OK')

    controles = []
    for ruta in ['learning/temas', 'users/me', 'learning/progreso']:
        muestras = []
        for _ in range(3):
            salidas = await asyncio.gather(*(pedir(i, ruta) for i in range(20)))
            muestras.extend(ms for ms, _ in salidas)
        controles.append(medir(ruta, muestras, 2000))

    async def jugar(i, pregunta):
        return await pedir(i, 'arena/responder', dict(id_sesion_pregunta=pregunta,
                           respuesta_enviada='A', client_request_uuid=str(uuid4())))

    salas = await asyncio.gather(*(pedir(i, 'arena/emparejar', {'id_tema': tema}) for i in range(20)))
    parejas = {}
    for i, (_, sala) in enumerate(salas):
        parejas.setdefault(sala['id_sesion'], []).append(i)
    assert len(parejas) == 10 and all(len(par) == 2 for par in parejas.values())

    async def abrir(i, sid):
        ws = await connect(f'ws://127.0.0.1:{port}/ws/arena/{sid}/',
                           additional_headers={'Authorization': 'Bearer ' + tokens[i]}, proxy=None)
        await asyncio.wait_for(ws.recv(), timeout=10)
        return ws

    listos = asyncio.Barrier(len(parejas))

    async def reto(sid, jugadores):
        a, b = jugadores
        wa, wb = await asyncio.gather(abrir(a, sid), abrir(b, sid))
        try:
            _, sala = await pedir(a, f'arena/sesiones/{sid}')
            pregunta = sala['preguntas'][0]['id_sesion_pregunta']
            await asyncio.wait_for(listos.wait(), timeout=15)
            muestras = []
            for jugador, receptor, emisor in [(a, wb, wa), (b, wa, wb)]:
                inicio = monotonic()
                tarea = asyncio.create_task(jugar(jugador, pregunta))
                aviso = json.loads(await asyncio.wait_for(receptor.recv(), timeout=10))
                muestras.append((monotonic() - inicio) * 1000)
                assert aviso['evento'] == 'actualizar'
                await asyncio.wait_for(emisor.recv(), timeout=10)
                await tarea
            _, final = await pedir(a, f'arena/sesiones/{sid}')
            assert final['estado_sesion'] == 'FINALIZADA'
            assert final['mis_puntos'] == final['puntos_rival'] == 10
            assert final['revision'][0]['es_correcta'] and final['revision'][0]['elegida'] == 'Uno'
            await pedir(a, 'auth/logout', {})
            await asyncio.wait_for(wa.wait_closed(), timeout=10)
            assert wa.close_code == 4401
            _, historial = await pedir(b, 'arena/historial')
            assert historial[0]['id_sesion'] == sid
            return muestras
        finally:
            await asyncio.gather(wa.close(), wb.close())

    resultados = await asyncio.gather(*(reto(sid, par) for sid, par in parejas.items()))
    controles.append(medir('Arena WebSocket', sum(resultados, []), 1000))
    assert all(controles), 'Revisar los tiempos del piloto.'


def comprobar_reglas(ejercicio):
    assert HistorialPuntos.objects.filter(tipo_evento='RETO_ARENA').count() == 20
    assert PerfilEstudiante.objects.filter(puntos_totales=10).count() == 21
    ayer = timezone.localdate() - timedelta(days=1)
    for n, esperado in [(1, 3), (2, 1)]:
        perfil = PerfilEstudiante.objects.get(id_usuario__alias=f'Prueba{n}')
        perfil.puntos_totales = 140
        perfil.racha_actual_dias = 2
        perfil.ultima_fecha_racha_lima = ayer - timedelta(days=n - 1)
        perfil.save()
        for _ in range(2):
            IntentoEjercicio.objects.create(id_perfil=perfil, id_ejercicio_id=ejercicio, es_correcta=True,
                                            respuesta_enviada='A', client_request_uuid=uuid4())
        perfil.refresh_from_db()
        assert perfil.puntos_totales == 150 and perfil.nivel_actual_id == 2
        assert perfil.racha_actual_dias == esperado
    print('10 partidas, 20 premios únicos, ascenso y rachas consecutiva e interrumpida OK')


def comprobar_edicion(tema, ejercicio):
    alumno = Usuario.objects.get(alias='Prueba3')
    rival = Usuario.objects.get(alias='Prueba4')
    previa = arena.mis_salas(arena.perfil_de(alumno)).get(estado_sesion='FINALIZADA')
    assert arena.detalle(alumno, previa.pk)['revision'][0]['elegida'] == 'Uno'
    espera, creada = arena.emparejar(alumno, tema)
    curso, nueva = arena.emparejar(rival, tema)
    assert creada and not nueva and espera['id_sesion'] == curso['id_sesion']
    pregunta = curso['preguntas'][0]['id_sesion_pregunta']
    arena.responder(alumno, pregunta, 'A', uuid4())
    Ejercicio.objects.filter(pk=ejercicio).update(enunciado='Versión posterior')
    assert arena.detalle(rival, curso['id_sesion'])['estado_sesion'] == 'CANCELADA'
    assert HistorialPuntos.objects.filter(tipo_evento='RETO_ARENA').count() == 20
    anterior = arena.detalle(alumno, previa.pk)
    assert anterior['mis_puntos'] == 10 and anterior['revision'][0]['elegida'] == 'A'
    assert 'Versión posterior' not in anterior['revision'][0]['enunciado']
    assert SesionRetoArena.objects.filter(estado_sesion='FINALIZADA').count() == 10
    print('Edición durante la partida, cancelación sin premios y revisión histórica OK')


def main():
    tokens, tema, ejercicio = preparar()
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        server = uvicorn.Server(uvicorn.Config('config.asgi:application', lifespan='off',
                                                access_log=False, log_level='warning'))
        hilo = threading.Thread(target=server.run, kwargs={'sockets': [sock]}, daemon=True)
        hilo.start()
        try:
            for _ in range(200):
                if server.started:
                    break
                sleep(.05)
            assert server.started
            asyncio.run(ensayo(sock.getsockname()[1], tokens, tema, ejercicio))
            comprobar_reglas(ejercicio)
            comprobar_edicion(tema, ejercicio)
        finally:
            server.should_exit = True
            hilo.join(15)
            connection.close()


if __name__ == '__main__':
    main()
