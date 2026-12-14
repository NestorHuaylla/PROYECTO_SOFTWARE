from django.db import transaction
from django.utils.cache import patch_cache_control
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.users.models import ZonaLogica
from . import service
from .consumers import avisar
from .serializers import (
    BuscarSerializer, ResponderSerializer, RespuestaRetoArenaSerializer,
    ZonaElegidaSerializer, ZonaSerializer,
)


class ArenaView(APIView):
    permission_classes = [IsAuthenticated]

    def finalize_response(self, request, response, *args, **kwargs):
        response = super().finalize_response(request, response, *args, **kwargs)
        patch_cache_control(response, private=True, no_store=True)
        return response


def zonas():
    return ZonaSerializer(ZonaLogica.objects.filter(activa=True).order_by('nombre_zona'), many=True).data


class InicioArenaView(ArenaView):
    @transaction.atomic
    def get(self, request):
        perfil = service.perfil_de(request.user)
        sala = service.activa(perfil)
        # Al recuperar una sesión vencida, el cierre puede haber cambiado el nivel.
        perfil.refresh_from_db(fields=['nivel_actual', 'id_zona'])
        return Response({
            'zonas': zonas(), 'id_zona': perfil.id_zona_id, 'nivel': perfil.nivel_actual_id or 1,
            'temas': service.temas_disponibles(),
            'sesion': service.estado(sala, perfil) if sala else None,
        })


class ZonasView(ArenaView):
    def get(self, request):
        perfil = service.perfil_de(request.user)
        return Response({'zonas': zonas(), 'id_zona': perfil.id_zona_id})

    def put(self, request):
        data = ZonaElegidaSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        return Response(ZonaSerializer(service.elegir_zona(request.user, **data.validated_data)).data)


class CrearOUnirseArenaView(ArenaView):
    def post(self, request):
        data = BuscarSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        estado, nueva = service.emparejar(request.user, **data.validated_data)
        if not nueva:
            avisar(estado['id_sesion'])
        return Response(estado, status=201 if nueva else 200)


class CancelarView(ArenaView):
    def post(self, request, id_sesion):
        estado = service.cancelar(request.user, id_sesion)
        avisar(id_sesion)
        return Response(estado)


class ResponderPreguntaArenaView(ArenaView):
    def post(self, request):
        data = ResponderSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        respuesta, estado, nueva = service.responder(request.user, **data.validated_data)
        if not respuesta:
            return Response({'detail': 'La pregunta ya no admite respuestas.',
                             'sesion': estado}, status=409)
        if nueva:
            avisar(estado['id_sesion'])
        return Response({
            'respuesta': RespuestaRetoArenaSerializer(respuesta).data, 'sesion': estado,
        }, status=201 if nueva else 200)


class DetalleSesionArenaView(ArenaView):
    def get(self, request, id_sesion):
        return Response(service.detalle(request.user, id_sesion))


class HistorialArenaView(ArenaView):
    @transaction.atomic
    def get(self, request):
        perfil = service.perfil_de(request.user)
        service.activa(perfil)
        sesiones = service.mis_salas(perfil).filter(estado_sesion='FINALIZADA').select_related(
            'id_estudiante_1__id_usuario', 'id_estudiante_2__id_usuario', 'id_bot', 'id_tema',
        ).order_by('-fecha_cierre')[:20]
        return Response([service.resumen(s, perfil) for s in sesiones])
