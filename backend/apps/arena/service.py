"""Reglas de Arena. Una transacción y un bloqueo de sala por cambio de estado."""
from datetime import timedelta
import random
from uuid import uuid4

from django.conf import settings
from django.db import IntegrityError, transaction
from django.db.models import Count, F, Prefetch, Q
from django.db.models.functions import Upper
from django.utils import timezone
from rest_framework.exceptions import APIException, NotFound, PermissionDenied, ValidationError

from apps.learning.models import Ejercicio, OpcionEjercicio, Tema
from apps.learning.serializers import EjercicioSerializer
from apps.users.models import PerfilEstudiante, Usuario, ZonaLogica
from .models import (ConfigOponenteSimulado, RespuestaRetoArena, SesionRetoArena,
                     SesionRetoPregunta)


class Conflicto(APIException):
    status_code = 409


ACTIVAS = ('EN_ESPERA', 'EN_CURSO')
MAX_PREGUNTAS = 5
MARGEN_BOT = 60


def perfil_de(usuario, *, bloquear=False):
    if usuario.rol != 'ESTUDIANTE' or usuario.esta_activo is False:
        raise PermissionDenied('Esta actividad es para estudiantes.')
    if bloquear:
        # Serializa cambios del mismo alumno incluso si cambia de zona entre solicitudes.
        Usuario.objects.select_for_update().only('pk').get(pk=usuario.pk)
    perfil = PerfilEstudiante.objects.filter(id_usuario=usuario).first()
    if not perfil:
        raise NotFound('No se encontró el perfil del estudiante.')
    return perfil


def mis_salas(perfil):
    return SesionRetoArena.objects.filter(Q(id_estudiante_1=perfil) | Q(id_estudiante_2=perfil))


def bloquear_sala(perfil, sala_id):
    sala = mis_salas(perfil).select_for_update().filter(pk=sala_id).first()
    if not sala:
        raise NotFound('No se encontró el reto.')
    return sala


def banco():
    # Solo preguntas con alternativas. El mismo filtro se usa al listar y al sortear.
    return Ejercicio.objects.filter(
        activo=True, enunciado__regex=r'\S', id_microleccion__publicada=True,
        id_microleccion__id_tema__activo=True,
        id_microleccion__id_tema__revisado_docente=True,
    ).annotate(
        cantidad=Count('opcionejercicio'),
        correctas=Count('opcionejercicio', filter=Q(opcionejercicio__es_correcta=True)),
        codigos=Count(
            Upper('opcionejercicio__codigo_opcion'), distinct=True,
            filter=Q(opcionejercicio__codigo_opcion__regex=r'\S',
                     opcionejercicio__texto_opcion__regex=r'\S'),
        ),
    ).filter(cantidad__gte=2, correctas=1, codigos=F('cantidad'))


def temas_disponibles():
    ids = banco().values('id_microleccion__id_tema')
    return list(Tema.objects.filter(pk__in=ids).order_by('area_curricular', 'nombre').values(
        'id_tema', 'nombre', 'area_curricular',
    ))


def _preguntas(sala):
    return list(SesionRetoPregunta.objects.filter(id_sesion=sala)
                .select_related('id_ejercicio__id_microleccion__id_tema')
                .prefetch_related(
                    Prefetch('id_ejercicio__opcionejercicio_set',
                             queryset=OpcionEjercicio.objects.order_by('codigo_opcion')),
                    Prefetch('respuestaretoarena_set', to_attr='respuestas'),
                ).order_by('numero_orden'))


def _valida(p):
    ejercicio = p.id_ejercicio
    clase = ejercicio and ejercicio.id_microleccion
    tema = clase and clase.id_tema
    if not (tema and tema.activo and tema.revisado_docente and clase.publicada
            and ejercicio.activo and ejercicio.enunciado.strip()):
        return False
    opciones = list(ejercicio.opcionejercicio_set.all())
    codigos = {(o.codigo_opcion or '').strip().upper() for o in opciones}
    return (len(opciones) >= 2 and len(codigos) == len(opciones) and '' not in codigos
            and all((o.texto_opcion or '').strip() for o in opciones)
            and sum(bool(o.es_correcta) for o in opciones) == 1)


def _espera_hasta(sala):
    return sala.fecha_creacion + timedelta(seconds=sala.tiempo_espera_max_seg or 30)


def _editada(sala, pregunta):
    # El panel guarda el ejercicio también al editar sus alternativas.
    ejercicio = pregunta.id_ejercicio
    return bool(sala.fecha_inicio and ejercicio and ejercicio.fecha_actualizacion
                and ejercicio.fecha_actualizacion > sala.fecha_inicio)


def _cerrar(sala, ahora, estado):
    sala.estado_sesion = estado
    sala.fecha_cierre = ahora
    if estado == 'FINALIZADA':
        if sala.puntaje_est_1 > sala.puntaje_est_2:
            sala.id_ganador_id = sala.id_estudiante_1_id
        elif sala.puntaje_est_2 > sala.puntaje_est_1:
            sala.id_ganador_id = sala.id_estudiante_2_id
    # El trigger kadir_resultado_arena de PostgreSQL acredita los puntos una sola vez.
    sala.save(update_fields=['estado_sesion', 'fecha_cierre', 'id_ganador'])


def _registrar(sala, pregunta, opcion, ms, perfil=None, clave=None):
    bot = perfil is None
    valor = pregunta.id_ejercicio.puntos_base
    puntos = max(0, valor if valor is not None else 10) if opcion.es_correcta else 0
    respuesta = RespuestaRetoArena.objects.create(
        id_sesion_pregunta=pregunta, id_perfil=perfil, es_respuesta_bot=bot,
        client_request_uuid=clave, respuesta_enviada=opcion.codigo_opcion,
        es_correcta=bool(opcion.es_correcta), dentro_de_tiempo=True,
        tiempo_respuesta_ms=ms, puntos_ganados=puntos,
    )
    pregunta.respuestas.append(respuesta)
    campo = 'puntaje_est_2' if bot or perfil.pk == sala.id_estudiante_2_id else 'puntaje_est_1'
    setattr(sala, campo, (getattr(sala, campo) or 0) + puntos)
    sala.save(update_fields=[campo])
    return respuesta


def _simular(sala, pregunta, transcurrido):
    if any(r.es_respuesta_bot for r in pregunta.respuestas):
        return
    # La decisión y el tiempo son estables en reintentos y reconexiones.
    azar = random.Random(f'{sala.codigo_sala}-{pregunta.pk}')
    bot = sala.id_bot
    nivel = min(max(sala.nivel_reto or 1, 1), 3)
    prob = (float(bot.probabilidad_acierto) if bot and bot.probabilidad_acierto is not None
            else (0.5, 0.65, 0.8)[nivel - 1])
    minimo = max(1, (bot.tiempo_respuesta_min_seg if bot else None) or 2)
    maximo = max(minimo, (bot.tiempo_respuesta_max_seg if bot else None) or 12 - nivel)
    ms = azar.randint(minimo * 1000, maximo * 1000)
    if ms > transcurrido or ms >= pregunta.tiempo_maximo_seg * 1000:
        return
    acertar = azar.random() < prob
    opciones = pregunta.id_ejercicio.opcionejercicio_set.all()
    opcion = azar.choice([o for o in opciones if bool(o.es_correcta) == acertar])
    _registrar(sala, pregunta, opcion, ms)


def avanzar(sala, preguntas, ahora):
    """Reconstruye el reloj común incluso si ambos teléfonos se desconectaron."""
    if sala.estado_sesion not in ACTIVAS:
        return None, None
    if not preguntas or any(
        not p.tiempo_maximo_seg or not _valida(p) or _editada(sala, p)
        or p.id_ejercicio.id_microleccion.id_tema_id != sala.id_tema_id
        for p in preguntas
    ):
        _cerrar(sala, ahora, 'CANCELADA')
        return None, None
    if sala.estado_sesion == 'EN_ESPERA':
        autor = sala.id_estudiante_1
        if (not autor or not sala.id_zona_id or not sala.id_zona.activa
                or not sala.fecha_creacion or autor.id_zona_id != sala.id_zona_id
                or (autor.nivel_actual_id or 1) != sala.nivel_reto
                or ahora >= _espera_hasta(sala) + timedelta(seconds=MARGEN_BOT)):
            _cerrar(sala, ahora, 'CANCELADA')
        return None, None
    inicio = sala.fecha_inicio
    if not inicio or not (sala.id_estudiante_2_id or sala.es_oponente_simulado):
        _cerrar(sala, ahora, 'CANCELADA')
        return None, None
    for pregunta in preguntas:
        ms = int((ahora - inicio).total_seconds() * 1000)
        limite = (pregunta.tiempo_maximo_seg or 30) * 1000
        if sala.es_oponente_simulado:
            _simular(sala, pregunta, ms)
        if len(pregunta.respuestas) == 2:
            duracion = max(r.tiempo_respuesta_ms for r in pregunta.respuestas)
        elif ms >= limite:
            duracion = limite
        else:
            return pregunta, inicio
        inicio += timedelta(milliseconds=duracion)
    _cerrar(sala, inicio, 'FINALIZADA')
    return None, None


def activa(perfil):
    salas = mis_salas(perfil).filter(estado_sesion__in=ACTIVAS).select_for_update().order_by('-pk')
    for sala in salas:
        avanzar(sala, _preguntas(sala), timezone.now())
        if sala.estado_sesion in ACTIVAS:
            return sala
    return None


@transaction.atomic
def elegir_zona(usuario, id_zona):
    perfil = perfil_de(usuario, bloquear=True)
    zona = ZonaLogica.objects.filter(pk=id_zona, activa=True).first()
    if not zona:
        raise NotFound('Esta zona no está disponible.')
    if perfil.id_zona_id != zona.pk:
        if activa(perfil):
            raise Conflicto('Termina el reto o cancela la búsqueda antes de cambiar de zona.')
        perfil.id_zona = zona
        perfil.save(update_fields=['id_zona', 'fecha_actualizacion'])
    return zona


def _iniciar(sala, ahora):
    sala.fecha_inicio = ahora
    sala.estado_sesion = 'EN_CURSO'
    sala.save(update_fields=['id_estudiante_2', 'id_bot', 'es_oponente_simulado',
                             'fecha_inicio', 'estado_sesion'])


@transaction.atomic
def emparejar(usuario, id_tema, contra_bot=False, id_sesion=None):
    perfil = perfil_de(usuario, bloquear=True)
    # El bloqueo de la zona impide dos creaciones simultáneas con la misma cola vacía.
    zona = ZonaLogica.objects.select_for_update().filter(pk=perfil.id_zona_id, activa=True).first()
    if not zona:
        raise ValidationError('Elige una zona activa antes de buscar rival.')
    sala = activa(perfil)
    # Al cerrar una partida vencida el trigger puede haber elevado el nivel.
    perfil.refresh_from_db(fields=['nivel_actual'])
    nivel = perfil.nivel_actual_id or 1
    ahora = timezone.now()
    if contra_bot:
        if not sala or sala.pk != id_sesion or sala.id_tema_id != id_tema:
            raise Conflicto('La búsqueda ya terminó.')
        if sala.estado_sesion == 'EN_ESPERA':
            if ahora < _espera_hasta(sala):
                raise Conflicto('Todavía estamos buscando un estudiante.')
            sala.es_oponente_simulado = True
            sala.id_bot = ConfigOponenteSimulado.objects.filter(
                activo=True, nivel_dificultad=sala.nivel_reto,
            ).order_by('?').first()
            _iniciar(sala, ahora)
    elif not sala:
        candidatas = SesionRetoArena.objects.select_for_update(of=("self",)).filter(
            estado_sesion='EN_ESPERA', id_estudiante_2__isnull=True, es_oponente_simulado=False,
            id_tema_id=id_tema, id_zona=zona, nivel_reto=nivel,
            id_estudiante_1__id_usuario__esta_activo=True,
        ).exclude(id_estudiante_1=perfil).order_by('fecha_creacion')
        for candidata in candidatas:
            ahora = timezone.now()
            if not candidata.fecha_creacion:
                _cerrar(candidata, ahora, 'CANCELADA')
                continue
            if ahora >= _espera_hasta(candidata):
                if ahora >= _espera_hasta(candidata) + timedelta(seconds=MARGEN_BOT):
                    _cerrar(candidata, ahora, 'CANCELADA')
                continue
            avanzar(candidata, _preguntas(candidata), ahora)
            if candidata.estado_sesion != 'EN_ESPERA':
                continue
            sala = candidata
            sala.id_estudiante_2 = perfil
            _iniciar(sala, ahora)
            break
    nueva = sala is None
    if nueva:
        ejercicios = list(banco().filter(id_microleccion__id_tema_id=id_tema)
                          .order_by('?')[:MAX_PREGUNTAS])
        if not ejercicios:
            raise ValidationError('Este tema aún no tiene preguntas publicadas y revisadas.')
        sala = SesionRetoArena.objects.create(
            codigo_sala=uuid4(), id_zona=zona, id_tema_id=id_tema, nivel_reto=nivel,
            id_estudiante_1=perfil, estado_sesion='EN_ESPERA',
            tiempo_espera_max_seg=settings.ARENA_ESPERA_SEG,
        )
        SesionRetoPregunta.objects.bulk_create([
            SesionRetoPregunta(id_sesion=sala, id_ejercicio=ej, numero_orden=n,
                               tiempo_maximo_seg=max(1, ej.tiempo_limite_seg or 30))
            for n, ej in enumerate(ejercicios, 1)
        ])
    return estado(sala, perfil), nueva


@transaction.atomic
def cancelar(usuario, id_sesion):
    perfil = perfil_de(usuario)
    sala = bloquear_sala(perfil, id_sesion)
    if sala.estado_sesion == 'EN_ESPERA':
        _cerrar(sala, timezone.now(), 'CANCELADA')
    elif sala.estado_sesion != 'CANCELADA':
        raise Conflicto('El rival ya se unió. Recupera el reto en curso.')
    return estado(sala, perfil)


def _propia(pregunta, perfil):
    return next((r for r in pregunta.respuestas if r.id_perfil_id == perfil.pk), None)


def _revision(sala, pregunta, perfil):
    ejercicio = pregunta.id_ejercicio
    respuesta = _propia(pregunta, perfil)
    if not _valida(pregunta) or _editada(sala, pregunta) or not sala.id_tema_id:
        # Los intentos guardan el código elegido y la evaluación, pero no una
        # copia del enunciado original. No sustituirlo por una edición posterior.
        return {
            'numero_orden': pregunta.numero_orden,
            'enunciado': f'Pregunta {pregunta.numero_orden} · Versión original no disponible',
            'elegida': respuesta.respuesta_enviada if respuesta else None,
            'correcta': 'No disponible', 'es_correcta': bool(respuesta and respuesta.es_correcta),
            'explicacion': 'El contenido cambió o fue retirado. Se conserva tu resultado.',
            'puntos': respuesta.puntos_ganados if respuesta else 0,
        }
    opciones = list(ejercicio.opcionejercicio_set.all())
    correcta = next((o.texto_opcion for o in opciones if o.es_correcta), None)
    elegida = next((o.texto_opcion for o in opciones
                    if respuesta and o.codigo_opcion == respuesta.respuesta_enviada), None)
    return {
        'numero_orden': pregunta.numero_orden, 'enunciado': ejercicio.enunciado,
        'elegida': elegida, 'correcta': correcta,
        'es_correcta': bool(respuesta and respuesta.es_correcta),
        'explicacion': ejercicio.explicacion_retroalimentacion,
        'puntos': respuesta.puntos_ganados if respuesta else 0,
    }


def resumen(sala, perfil):
    primero = perfil.pk == sala.id_estudiante_1_id
    bot = sala.es_oponente_simulado
    alias_1 = sala.id_estudiante_1.id_usuario.alias
    if bot:
        alias_2 = (sala.id_bot and sala.id_bot.alias_visible) or 'Rival simulado'
    else:
        alias_2 = sala.id_estudiante_2.id_usuario.alias if sala.id_estudiante_2_id else None
    puntos = sala.puntaje_est_1 if primero else sala.puntaje_est_2
    rival = sala.puntaje_est_2 if primero else sala.puntaje_est_1
    return {
        'id_sesion': sala.pk, 'codigo_sala': sala.codigo_sala, 'estado_sesion': sala.estado_sesion,
        'id_tema': sala.id_tema_id, 'tema_nombre': sala.id_tema.nombre if sala.id_tema_id else 'Tema retirado',
        'nivel_reto': sala.nivel_reto, 'es_oponente_simulado': bot,
        'estudiante_1_alias': alias_1, 'estudiante_2_alias': alias_2,
        'puntaje_est_1': sala.puntaje_est_1, 'puntaje_est_2': sala.puntaje_est_2,
        'mi_alias': alias_1 if primero else alias_2, 'rival': alias_2 if primero else alias_1,
        'mis_puntos': puntos, 'puntos_rival': rival,
        'fecha_creacion': sala.fecha_creacion, 'fecha_inicio': sala.fecha_inicio,
        'fecha_cierre': sala.fecha_cierre, 'tiempo_espera_max_seg': sala.tiempo_espera_max_seg,
    }


def estado(sala, perfil, preguntas=None):
    preguntas = _preguntas(sala) if preguntas is None else preguntas
    ahora = timezone.now()
    actual, inicio = avanzar(sala, preguntas, ahora)
    data = {**resumen(sala, perfil), 'hora_servidor': ahora, 'preguntas': [],
            'total_preguntas': len(preguntas), 'puede_aceptar_bot': False}
    if sala.estado_sesion == 'EN_ESPERA':
        hasta = _espera_hasta(sala)
        data.update(limite=hasta, puede_aceptar_bot=ahora >= hasta,
                    expira=hasta + timedelta(seconds=MARGEN_BOT))
    elif actual:
        propia = _propia(actual, perfil)
        data.update(
            limite=inicio + timedelta(seconds=actual.tiempo_maximo_seg),
            respondida=propia is not None, mi_respuesta=propia.respuesta_enviada if propia else None,
            preguntas=[{
                'id_sesion_pregunta': actual.pk, 'numero_orden': actual.numero_orden,
                'tiempo_maximo_seg': actual.tiempo_maximo_seg,
                'ejercicio': EjercicioSerializer(actual.id_ejercicio).data,
            }],
        )
    elif sala.estado_sesion == 'FINALIZADA':
        data['revision'] = [_revision(sala, p, perfil) for p in preguntas]
    return data


@transaction.atomic
def detalle(usuario, id_sesion):
    perfil = perfil_de(usuario)
    return estado(bloquear_sala(perfil, id_sesion), perfil)


@transaction.atomic
def responder(usuario, id_sesion_pregunta, respuesta_enviada, client_request_uuid):
    perfil = perfil_de(usuario)
    sala_id = SesionRetoPregunta.objects.filter(pk=id_sesion_pregunta).values_list(
        'id_sesion', flat=True).first()
    sala = bloquear_sala(perfil, sala_id)
    preguntas = _preguntas(sala)
    previa = RespuestaRetoArena.objects.filter(client_request_uuid=client_request_uuid).first()
    if previa:
        if (previa.id_perfil_id != perfil.pk or previa.id_sesion_pregunta_id != id_sesion_pregunta
                or previa.respuesta_enviada.casefold() != respuesta_enviada.casefold()):
            raise Conflicto('El identificador ya corresponde a otro intento.')
        return previa, estado(sala, perfil, preguntas), False
    ahora = timezone.now()
    actual, inicio = avanzar(sala, preguntas, ahora)
    if not actual or actual.pk != id_sesion_pregunta or _propia(actual, perfil):
        # Devolver el estado confirmado sin revertir un cierre por tiempo.
        return None, estado(sala, perfil, preguntas), False
    opcion = next((o for o in actual.id_ejercicio.opcionejercicio_set.all()
                   if o.codigo_opcion.casefold() == respuesta_enviada.casefold()), None)
    if not opcion:
        raise ValidationError('Selecciona una alternativa de la pregunta actual.')
    ms = max(0, int((ahora - inicio).total_seconds() * 1000))
    try:
        with transaction.atomic():
            respuesta = _registrar(sala, actual, opcion, ms, perfil, client_request_uuid)
    except IntegrityError:
        if not RespuestaRetoArena.objects.filter(client_request_uuid=client_request_uuid).exists():
            raise
        raise Conflicto('El identificador ya corresponde a otro intento.')
    return respuesta, estado(sala, perfil, preguntas), True
