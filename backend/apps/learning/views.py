from django.conf import settings
from django.core.cache import caches
from django.utils.cache import patch_cache_control
from rest_framework import generics, status
from rest_framework.parsers import JSONParser
from rest_framework.permissions import IsAuthenticated, AllowAny
from rest_framework.renderers import JSONRenderer
from rest_framework.response import Response
from rest_framework.throttling import UserRateThrottle
from rest_framework.views import APIView

from apps.users.models import PerfilEstudiante
from . import tutor_service
from .game_search import CatalogUnavailable, clean_query, search_games
from .tutor_groq import TutorError
from .models import (
    Tema,
    Microleccion,
    Ejercicio,
    OpcionEjercicio,
    InscripcionTema,
    IntentoEjercicio,
)
from .serializers import (
    TemaSerializer,
    MicroleccionListSerializer,
    MicroleccionDetailSerializer,
    InscripcionTemaSerializer,
    IntentoEjercicioSerializer,
    TutorPlanRequestSerializer,
    TutorQueryRequestSerializer,
)


def _obtener_perfil(usuario):
    return PerfilEstudiante.objects.filter(id_usuario=usuario).first()


class TutorRateThrottle(UserRateThrottle):
    scope = 'tutor'
    rate = '12/min'

    @property
    def cache(self):
        return caches[settings.TUTOR_CACHE_ALIAS]


class GameSearchThrottle(TutorRateThrottle):
    scope = 'rawg'
    rate = '30/min'


class GameSearchView(APIView):
    permission_classes = [IsAuthenticated]
    throttle_classes = [GameSearchThrottle]
    renderer_classes = [JSONRenderer]

    def get(self, request):
        query = clean_query(request.query_params.get('q', ''))
        if not query:
            return Response({'detail': 'Escribe un título de 2 a 80 caracteres.'}, status=400)
        try:
            games = search_games(query)
        except CatalogUnavailable:
            return Response({'detail': 'Catálogo no disponible.'}, status=503)
        return Response({'resultados': games})


class TutorView(APIView):
    """POST /api/learning/tutor/ con las acciones plan y consulta de Flutter."""
    permission_classes = [IsAuthenticated]
    throttle_classes = [TutorRateThrottle]
    parser_classes = [JSONParser]
    renderer_classes = [JSONRenderer]

    def post(self, request):
        action = request.data.get('accion') if isinstance(request.data, dict) else None
        if action == 'plan':
            serializer = TutorPlanRequestSerializer(data=request.data)
            handle = tutor_service.create_plan
        elif action == 'consulta':
            serializer = TutorQueryRequestSerializer(data=request.data)
            handle = tutor_service.answer_query
        else:
            return Response({'detail': 'Usa la acción plan o consulta.'}, status=400)
        serializer.is_valid(raise_exception=True)
        try:
            response = Response(handle(request.user.pk, serializer.validated_data))
        except TutorError as exc:
            return Response({'detail': str(exc)}, status=exc.status)
        patch_cache_control(response, private=True, no_store=True)
        return response


class TemaListView(generics.ListAPIView):
    """Lista todos los temas activos (Skills)."""
    serializer_class = TemaSerializer
    permission_classes = [AllowAny]

    def get_queryset(self):
        return Tema.objects.filter(activo=True).order_by('nivel_dificultad', 'id_tema')


class MicroleccionesPorTemaView(generics.ListAPIView):
    """Lista las microlecciones publicadas de un tema específico."""
    serializer_class = MicroleccionListSerializer
    permission_classes = [AllowAny]

    def get_queryset(self):
        id_tema = self.kwargs['id_tema']
        return Microleccion.objects.filter(
            id_tema=id_tema, publicada=True
        ).order_by('orden_secuencia', 'id_microleccion')


class MicroleccionDetailView(generics.RetrieveAPIView):
    """Devuelve el contenido completo de una microlección y sus ejercicios."""
    queryset = Microleccion.objects.filter(publicada=True)
    serializer_class = MicroleccionDetailSerializer
    permission_classes = [AllowAny]
    lookup_field = 'id_microleccion'


class MisInscripcionesView(APIView):
    """Consulta los temas en los que está inscrito el estudiante o lo inscribe."""
    permission_classes = [IsAuthenticated]

    def get(self, request):
        perfil = _obtener_perfil(request.user)
        if not perfil:
            return Response({'detail': 'Perfil de estudiante no encontrado.'}, status=404)
        inscripciones = InscripcionTema.objects.filter(id_perfil=perfil).select_related('id_tema')
        return Response(InscripcionTemaSerializer(inscripciones, many=True).data)

    def post(self, request):
        perfil = _obtener_perfil(request.user)
        if not perfil:
            return Response({'detail': 'Perfil de estudiante no encontrado.'}, status=404)

        id_tema = request.data.get('id_tema')
        tema = Tema.objects.filter(id_tema=id_tema, activo=True).first()
        if not tema:
            return Response({'detail': 'Tema no encontrado.'}, status=404)

        total_ejercicios = Ejercicio.objects.filter(
            id_microleccion__id_tema=tema, activo=True
        ).count()

        inscripcion, created = InscripcionTema.objects.get_or_create(
            id_perfil=perfil,
            id_tema=tema,
            defaults={
                'ejercicios_completados': 0,
                'ejercicios_totales_tema': total_ejercicios,
                'porcentaje_avance': 0,
                'completado': False,
            },
        )
        serializer = InscripcionTemaSerializer(inscripcion)
        return Response(
            serializer.data,
            status=status.HTTP_201_CREATED if created else status.HTTP_200_OK,
        )


class ResponderEjercicioView(APIView):
    """Evalúa la respuesta del estudiante, guarda el intento y actualiza su avance."""
    permission_classes = [IsAuthenticated]

    def post(self, request):
        perfil = _obtener_perfil(request.user)
        if not perfil:
            return Response({'detail': 'Perfil de estudiante no encontrado.'}, status=404)

        id_ejercicio = request.data.get('id_ejercicio')
        respuesta = str(request.data.get('respuesta_enviada', '')).strip()
        tiempo_seg = request.data.get('tiempo_resolucion_seg')
        client_uuid = request.data.get('client_request_uuid')

        ejercicio = Ejercicio.objects.filter(id_ejercicio=id_ejercicio, activo=True).first()
        if not ejercicio:
            return Response({'detail': 'Ejercicio no encontrado.'}, status=404)

        # Evitar duplicados si la app reintenta por mala conexión
        if client_uuid:
            intento_previo = IntentoEjercicio.objects.filter(client_request_uuid=client_uuid).first()
            if intento_previo:
                return Response(IntentoEjercicioSerializer(intento_previo).data)

        # Validar respuesta contra opcion_ejercicio o solucion_correcta
        opcion_correcta = OpcionEjercicio.objects.filter(
            id_ejercicio=ejercicio, es_correcta=True
        ).first()

        if opcion_correcta:
            es_correcta = respuesta.upper() == (opcion_correcta.codigo_opcion or '').upper()
        else:
            es_correcta = respuesta.lower() == (ejercicio.solucion_correcta or '').strip().lower()

        puntos = (ejercicio.puntos_base or 10) if es_correcta else 0

        intento = IntentoEjercicio.objects.create(
            id_perfil=perfil,
            id_ejercicio=ejercicio,
            client_request_uuid=client_uuid,
            respuesta_enviada=respuesta,
            es_correcta=es_correcta,
            puntos_otorgados=puntos,
            tiempo_resolucion_seg=tiempo_seg,
        )

        # Actualizar avance en inscripcion_tema si acertó
        if es_correcta and ejercicio.id_microleccion and ejercicio.id_microleccion.id_tema:
            tema = ejercicio.id_microleccion.id_tema
            inscripcion = InscripcionTema.objects.filter(id_perfil=perfil, id_tema=tema).first()
            if inscripcion:
                completados = (
                    IntentoEjercicio.objects.filter(
                        id_perfil=perfil,
                        id_ejercicio__id_microleccion__id_tema=tema,
                        es_correcta=True,
                    )
                    .values('id_ejercicio')
                    .distinct()
                    .count()
                )
                totales = inscripcion.ejercicios_totales_tema or 1
                porcentaje = min(round((completados / totales) * 100, 2), 100)
                inscripcion.ejercicios_completados = completados
                inscripcion.porcentaje_avance = porcentaje
                inscripcion.completado = porcentaje >= 100
                inscripcion.save()

        return Response(
            {
                **IntentoEjercicioSerializer(intento).data,
                'retroalimentacion': ejercicio.explicacion_retroalimentacion,
            },
            status=status.HTTP_201_CREATED,
        )
