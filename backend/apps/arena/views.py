import random
import uuid
from django.db.models import Q
from django.utils import timezone
from rest_framework import status
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.learning.models import Ejercicio, OpcionEjercicio, Tema
from apps.users.models import PerfilEstudiante
from .models import (
    ConfigOponenteSimulado,
    RespuestaRetoArena,
    SesionRetoArena,
    SesionRetoPregunta,
)
from .serializers import RespuestaRetoArenaSerializer, SesionRetoArenaSerializer


def _obtener_perfil(usuario):
    return PerfilEstudiante.objects.filter(id_usuario=usuario).first()


def _asignar_preguntas_sesion(sesion, tema, cantidad=5):
    qs = Ejercicio.objects.filter(activo=True)
    if tema:
        qs_tema = qs.filter(id_microleccion__id_tema=tema)
        if qs_tema.exists():
            qs = qs_tema

    ejercicios = list(qs.order_by('?')[:cantidad])
    for idx, ej in enumerate(ejercicios, start=1):
        SesionRetoPregunta.objects.create(
            id_sesion=sesion,
            id_ejercicio=ej,
            numero_orden=idx,
            tiempo_maximo_seg=ej.tiempo_limite_seg or 30,
        )


class CrearOUnirseArenaView(APIView):
    """Empareja al estudiante en una sala abierta o inicia un reto contra bot."""
    permission_classes = [IsAuthenticated]

    def post(self, request):
        perfil = _obtener_perfil(request.user)
        if not perfil:
            return Response({'detail': 'Perfil de estudiante no encontrado.'}, status=404)

        id_tema = request.data.get('id_tema')
        contra_bot = bool(request.data.get('contra_bot', False))
        tema = Tema.objects.filter(id_tema=id_tema, activo=True).first() if id_tema else None

        if not contra_bot:
            filtro_sala = Q(estado_sesion='EN_ESPERA', es_oponente_simulado=False) & ~Q(
                id_estudiante_1=perfil
            )
            if tema:
                filtro_sala &= Q(id_tema=tema)

            sala_abierta = SesionRetoArena.objects.filter(filtro_sala).order_by('fecha_creacion').first()
            if sala_abierta:
                sala_abierta.id_estudiante_2 = perfil
                sala_abierta.estado_sesion = 'EN_CURSO'
                sala_abierta.fecha_inicio = timezone.now()
                sala_abierta.save()
                return Response(
                    SesionRetoArenaSerializer(sala_abierta).data,
                    status=status.HTTP_200_OK,
                )

        bot = None
        if contra_bot:
            bot = ConfigOponenteSimulado.objects.filter(activo=True).order_by('?').first()

        sesion = SesionRetoArena.objects.create(
            codigo_sala=uuid.uuid4(),
            id_zona=perfil.id_zona,
            id_tema=tema,
            nivel_reto=tema.nivel_dificultad if tema else 1,
            id_estudiante_1=perfil,
            es_oponente_simulado=contra_bot,
            id_bot=bot,
            puntaje_est_1=0,
            puntaje_est_2=0,
            estado_sesion='EN_CURSO' if contra_bot else 'EN_ESPERA',
            tiempo_espera_max_seg=30,
            fecha_inicio=timezone.now() if contra_bot else None,
        )

        _asignar_preguntas_sesion(sesion, tema, cantidad=5)

        return Response(
            SesionRetoArenaSerializer(sesion).data,
            status=status.HTTP_201_CREATED,
        )


class ResponderPreguntaArenaView(APIView):
    """Registra la respuesta del jugador en la arena, simula al bot y cierra si terminó."""
    permission_classes = [IsAuthenticated]

    def post(self, request):
        perfil = _obtener_perfil(request.user)
        if not perfil:
            return Response({'detail': 'Perfil de estudiante no encontrado.'}, status=404)

        id_sesion_pregunta = request.data.get('id_sesion_pregunta')
        respuesta = str(request.data.get('respuesta_enviada', '')).strip()
        tiempo_ms = int(request.data.get('tiempo_respuesta_ms', 5000))
        client_uuid = request.data.get('client_request_uuid')

        pregunta = (
            SesionRetoPregunta.objects.select_related('id_sesion', 'id_ejercicio')
            .filter(id_sesion_pregunta=id_sesion_pregunta)
            .first()
        )
        if not pregunta:
            return Response({'detail': 'Pregunta de sesión no encontrada.'}, status=404)

        sesion = pregunta.id_sesion
        if sesion.estado_sesion == 'FINALIZADA':
            return Response({'detail': 'Esta partida ya ha finalizado.'}, status=400)

        if client_uuid:
            previa = RespuestaRetoArena.objects.filter(client_request_uuid=client_uuid).first()
            if previa:
                return Response(RespuestaRetoArenaSerializer(previa).data)

        ejercicio = pregunta.id_ejercicio
        limite_ms = (pregunta.tiempo_maximo_seg or 30) * 1000
        dentro_tiempo = tiempo_ms <= limite_ms

        opcion_correcta = OpcionEjercicio.objects.filter(
            id_ejercicio=ejercicio, es_correcta=True
        ).first()
        if opcion_correcta:
            es_correcta = respuesta.upper() == (opcion_correcta.codigo_opcion or '').upper()
        else:
            es_correcta = respuesta.lower() == (ejercicio.solucion_correcta or '').strip().lower()

        puntos_base = ejercicio.puntos_base or 10
        puntos_ganados = puntos_base if (es_correcta and dentro_tiempo) else 0

        resp_jugador = RespuestaRetoArena.objects.create(
            id_sesion_pregunta=pregunta,
            id_perfil=perfil,
            es_respuesta_bot=False,
            client_request_uuid=client_uuid,
            respuesta_enviada=respuesta,
            es_correcta=es_correcta,
            dentro_de_tiempo=dentro_tiempo,
            tiempo_respuesta_ms=tiempo_ms,
            puntos_ganados=puntos_ganados,
        )

        if sesion.id_estudiante_1_id == perfil.id_perfil:
            sesion.puntaje_est_1 = (sesion.puntaje_est_1 or 0) + puntos_ganados
        elif sesion.id_estudiante_2_id == perfil.id_perfil:
            sesion.puntaje_est_2 = (sesion.puntaje_est_2 or 0) + puntos_ganados

        if sesion.es_oponente_simulado:
            bot = sesion.id_bot
            prob = float(bot.probabilidad_acierto) if (bot and bot.probabilidad_acierto) else 0.65
            bot_acierta = random.random() <= prob
            min_ms = ((bot.tiempo_respuesta_min_seg if bot else 3) or 3) * 1000
            max_ms = ((bot.tiempo_respuesta_max_seg if bot else 12) or 12) * 1000
            bot_tiempo_ms = random.randint(min_ms, max(min_ms, max_ms))
            bot_puntos = puntos_base if bot_acierta else 0

            RespuestaRetoArena.objects.create(
                id_sesion_pregunta=pregunta,
                es_respuesta_bot=True,
                respuesta_enviada='BOT',
                es_correcta=bot_acierta,
                dentro_de_tiempo=True,
                tiempo_respuesta_ms=bot_tiempo_ms,
                puntos_ganados=bot_puntos,
            )
            sesion.puntaje_est_2 = (sesion.puntaje_est_2 or 0) + bot_puntos

        total_preguntas = SesionRetoPregunta.objects.filter(id_sesion=sesion).count()
        respuestas_j1 = RespuestaRetoArena.objects.filter(
            id_sesion_pregunta__id_sesion=sesion,
            id_perfil=sesion.id_estudiante_1,
            es_respuesta_bot=False,
        ).count()

        cerrar = False
        if sesion.es_oponente_simulado and respuestas_j1 >= total_preguntas:
            cerrar = True
        elif not sesion.es_oponente_simulado and sesion.id_estudiante_2:
            respuestas_j2 = RespuestaRetoArena.objects.filter(
                id_sesion_pregunta__id_sesion=sesion,
                id_perfil=sesion.id_estudiante_2,
                es_respuesta_bot=False,
            ).count()
            if respuestas_j1 >= total_preguntas and respuestas_j2 >= total_preguntas:
                cerrar = True

        if cerrar:
            sesion.estado_sesion = 'FINALIZADA'
            sesion.fecha_cierre = timezone.now()
            p1 = sesion.puntaje_est_1 or 0
            p2 = sesion.puntaje_est_2 or 0
            if p1 > p2:
                sesion.id_ganador = sesion.id_estudiante_1
            elif p2 > p1 and not sesion.es_oponente_simulado:
                sesion.id_ganador = sesion.id_estudiante_2

        sesion.save()

        return Response(
            {
                'respuesta': RespuestaRetoArenaSerializer(resp_jugador).data,
                'sesion': SesionRetoArenaSerializer(sesion).data,
            },
            status=status.HTTP_201_CREATED,
        )


class DetalleSesionArenaView(APIView):
    """Consulta el estado actual y marcador de una sala de Arena."""
    permission_classes = [IsAuthenticated]

    def get(self, request, id_sesion):
        sesion = SesionRetoArena.objects.filter(id_sesion=id_sesion).first()
        if not sesion:
            return Response({'detail': 'Sesión no encontrada.'}, status=404)
        return Response(SesionRetoArenaSerializer(sesion).data)


class HistorialArenaView(APIView):
    """Lista las últimas 20 partidas de Arena del estudiante."""
    permission_classes = [IsAuthenticated]

    def get(self, request):
        perfil = _obtener_perfil(request.user)
        if not perfil:
            return Response({'detail': 'Perfil de estudiante no encontrado.'}, status=404)

        sesiones = (
            SesionRetoArena.objects.filter(Q(id_estudiante_1=perfil) | Q(id_estudiante_2=perfil))
            .order_by('-fecha_creacion')[:20]
        )
        return Response(SesionRetoArenaSerializer(sesiones, many=True).data)
