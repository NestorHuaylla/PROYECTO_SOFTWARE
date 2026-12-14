from uuid import NAMESPACE_URL, uuid5

from django.conf import settings
from django.db import IntegrityError, transaction
from django.db.models import Count, Prefetch, Q
from django.core.cache import caches
from django.utils.cache import patch_cache_control
from rest_framework import generics
from rest_framework.exceptions import NotFound, ValidationError
from rest_framework.parsers import JSONParser
from rest_framework.permissions import AllowAny
from rest_framework.renderers import JSONRenderer
from rest_framework.response import Response
from rest_framework.throttling import UserRateThrottle
from rest_framework.views import APIView

from apps.users.authentication import EsEstudiante
from apps.users.models import PerfilEstudiante
from . import tutor_service
from .tutor_catalog import TOPICS
from .game_search import CatalogUnavailable, clean_query, search_games
from .tutor_groq import TutorError
from .models import (
    Tema,
    Microleccion,
    Ejercicio,
    OpcionEjercicio,
    InscripcionTema,
    IntentoEjercicio,
    ProgresoAnalogia,
)
from .serializers import (
    TemaSerializer,
    RespuestaSerializer,
    PreferenciaSerializer,
    MarcadorSerializer,
    InscripcionRequestSerializer,
    MicroleccionListSerializer,
    MicroleccionDetailSerializer,
    InscripcionTemaSerializer,
    IntentoEjercicioSerializer,
    TutorPlanRequestSerializer,
    TutorQueryRequestSerializer,
)


def _perfil(usuario, *, bloquear=False):
    perfiles = PerfilEstudiante.objects
    if bloquear:
        perfiles = perfiles.select_for_update()
    try:
        return perfiles.get(id_usuario=usuario)
    except PerfilEstudiante.DoesNotExist:
        raise NotFound('Perfil de estudiante no encontrado.')


def _catalogo():
    return Tema.objects.filter(activo=True).annotate(
        publicadas=Count('microleccion', filter=Q(microleccion__publicada=True)),
    ).order_by('nivel_dificultad', 'id_tema')


def _ejercicios():
    return Ejercicio.objects.filter(
        activo=True, id_microleccion__publicada=True, id_microleccion__id_tema__activo=True,
    )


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
    permission_classes = [EsEstudiante]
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
    permission_classes = [EsEstudiante]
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
        return _catalogo()


class MicroleccionesPorTemaView(generics.ListAPIView):
    """Lista las microlecciones publicadas de un tema específico."""
    serializer_class = MicroleccionListSerializer
    permission_classes = [AllowAny]

    def get_queryset(self):
        id_tema = self.kwargs['id_tema']
        return Microleccion.objects.filter(
            id_tema=id_tema, id_tema__activo=True, publicada=True
        ).order_by('orden_secuencia', 'id_microleccion').prefetch_related(
            Prefetch('ejercicio_set', queryset=Ejercicio.objects.filter(activo=True).order_by('pk'),
                     to_attr='activos'),
        )


class MicroleccionDetailView(generics.RetrieveAPIView):
    """Devuelve el contenido completo de una microlección y sus ejercicios."""
    queryset = Microleccion.objects.filter(publicada=True, id_tema__activo=True)
    serializer_class = MicroleccionDetailSerializer
    permission_classes = [AllowAny]
    lookup_field = 'id_microleccion'


def _avance(inscripcion, ejercicios, aciertos):
    completados = ejercicios & aciertos
    total = len(ejercicios)
    inscripcion.ejercicios_totales_tema = total
    inscripcion.ejercicios_completados = len(completados)
    inscripcion.porcentaje_avance = round(100 * len(completados) / total, 2) if total else 0
    inscripcion.completado = bool(total) and len(completados) == total
    return {**InscripcionTemaSerializer(inscripcion).data, 'resueltos': sorted(completados)}


def _inscripciones(perfil):
    # Recalcular también al leer, por si el docente publicó o retiró ejercicios.
    por_tema = {}
    for tema, ejercicio in _ejercicios().values_list('id_microleccion__id_tema', 'pk'):
        por_tema.setdefault(tema, set()).add(ejercicio)
    aciertos = set(IntentoEjercicio.objects.filter(
        id_perfil=perfil, es_correcta=True,
    ).values_list('id_ejercicio', flat=True).distinct())
    inscripciones = InscripcionTema.objects.filter(
        id_perfil=perfil, id_tema__activo=True,
    ).select_related('id_tema').order_by('-ultima_interaccion', '-pk')
    return [_avance(i, por_tema.get(i.id_tema_id, set()), aciertos) for i in inscripciones]


def _registrar(perfil, tema):
    inscripcion, nueva = InscripcionTema.objects.get_or_create(id_perfil=perfil, id_tema=tema)
    ejercicios = set(_ejercicios().filter(id_microleccion__id_tema=tema).values_list('pk', flat=True))
    aciertos = set(IntentoEjercicio.objects.filter(
        id_perfil=perfil, es_correcta=True, id_ejercicio__in=ejercicios,
    ).values_list('id_ejercicio', flat=True).distinct())
    data = _avance(inscripcion, ejercicios, aciertos)
    inscripcion.save()
    data['ultima_interaccion'] = inscripcion.ultima_interaccion
    return data, nueva


class MisInscripcionesView(APIView):
    permission_classes = [EsEstudiante]

    def get(self, request):
        return Response(_inscripciones(_perfil(request.user)))

    @transaction.atomic
    def post(self, request):
        serializer = InscripcionRequestSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        perfil = _perfil(request.user, bloquear=True)
        tema = Tema.objects.filter(pk=serializer.validated_data['id_tema'], activo=True).first()
        if not tema:
            raise NotFound('Tema no encontrado.')
        data, nueva = _registrar(perfil, tema)
        return Response(data, status=201 if nueva else 200)


def _evaluar(ejercicio, respuesta):
    opciones = list(OpcionEjercicio.objects.filter(id_ejercicio=ejercicio))
    if opciones:
        codigos = {o.codigo_opcion.strip().casefold(): o.es_correcta for o in opciones
                   if o.codigo_opcion and (o.texto_opcion or '').strip()}
        if len(codigos) < 2 or len(codigos) != len(opciones) or sum(v is True for v in codigos.values()) != 1:
            raise ValidationError('El ejercicio aún no tiene opciones válidas.')
        if respuesta.casefold() not in codigos:
            raise ValidationError('Elige una de las opciones del ejercicio.')
        return bool(codigos[respuesta.casefold()])
    solucion = (ejercicio.solucion_correcta or '').strip()
    if not solucion:
        raise ValidationError('El ejercicio aún no tiene una solución registrada.')
    return respuesta.casefold() == solucion.casefold()


class ResponderEjercicioView(APIView):
    permission_classes = [EsEstudiante]

    @transaction.atomic
    def post(self, request):
        entrada = RespuestaSerializer(data=request.data)
        entrada.is_valid(raise_exception=True)
        datos = entrada.validated_data
        perfil = _perfil(request.user, bloquear=True)
        ejercicio = _ejercicios().select_related('id_microleccion__id_tema').filter(
            pk=datos['id_ejercicio'],
        ).first()
        if not ejercicio:
            raise NotFound('Ejercicio no disponible.')
        respuesta = datos['respuesta_enviada']
        clave = datos['client_request_uuid']
        intento = IntentoEjercicio.objects.filter(client_request_uuid=clave).first()
        nuevo = intento is None
        if nuevo:
            correcta = _evaluar(ejercicio, respuesta)
            try:
                with transaction.atomic():
                    # PostgreSQL acredita una sola vez y calcula la racha en Lima.
                    intento = IntentoEjercicio.objects.create(
                        id_perfil=perfil, id_ejercicio=ejercicio, client_request_uuid=clave,
                        respuesta_enviada=respuesta, es_correcta=correcta, puntos_otorgados=0,
                        tiempo_resolucion_seg=datos.get('tiempo_resolucion_seg'),
                    )
            except IntegrityError:
                if not IntentoEjercicio.objects.filter(client_request_uuid=clave).exists():
                    raise
                return Response({'detail': 'Identificador de intento en uso.'}, status=409)
            intento.refresh_from_db(fields=['puntos_otorgados'])
        elif (intento.id_perfil_id != perfil.pk or intento.id_ejercicio_id != ejercicio.pk
              or intento.respuesta_enviada != respuesta):
            return Response({'detail': 'Identificador de intento en uso.'}, status=409)

        tema = ejercicio.id_microleccion.id_tema
        avance, _ = _registrar(perfil, tema)
        return Response({
            **IntentoEjercicioSerializer(intento).data,
            'retroalimentacion': ejercicio.explicacion_retroalimentacion,
            'inscripcion': avance,
        }, status=201 if nuevo else 200)


class PreferenciaView(APIView):
    permission_classes = [EsEstudiante]

    def put(self, request):
        serializer = PreferenciaSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        datos = serializer.validated_data
        perfil = _perfil(request.user)
        referencia = datos['referencia']
        perfil.videojuego_nombre = referencia if datos['es_videojuego'] else None
        perfil.videojuego_rawg_id = datos.get('videojuego_rawg_id')
        perfil.videojuego_anio = datos.get('videojuego_anio')
        perfil.intereses_analogias = referencia if len(referencia) <= 255 else None
        perfil.save(update_fields=['videojuego_nombre', 'videojuego_rawg_id', 'videojuego_anio',
                                   'intereses_analogias', 'fecha_actualizacion'])
        return Response(status=204)


def _plan_local(perfil, codigo):
    return uuid5(NAMESPACE_URL, f'kadir:local:{perfil.pk}:{codigo}')


class ProgresoView(APIView):
    permission_classes = [EsEstudiante]

    def get(self, request):
        perfil = _perfil(request.user)
        marcadores = ProgresoAnalogia.objects.filter(
            perfil=perfil, tema__activo=True,
        ).order_by('-fecha_actualizacion')
        response = Response({
            'temas': TemaSerializer(_catalogo(), many=True).data,
            'inscripciones': _inscripciones(perfil),
            'analogias': [{
                'tema_id': m.tema_id, 'plan_id': m.plan_id,
                'local': m.plan_id == _plan_local(perfil, m.tema_id),
                'enfoque': m.enfoque, 'referencia': m.referencia,
                'videojuego_rawg_id': m.videojuego_rawg_id, 'resumen': m.resumen,
                'clase_actual': m.clase_actual, 'total_clases': m.total_clases,
                'pregunta_actual': m.pregunta_actual, 'completado': m.completado,
                'fecha_actualizacion': m.fecha_actualizacion,
            } for m in marcadores],
        })
        patch_cache_control(response, private=True, no_store=True)
        return response


class MarcadorView(APIView):
    """El marcador sirve para reanudar el estudio. Nunca concede puntos."""
    permission_classes = [EsEstudiante]

    def get(self, request, plan_id):
        record = tutor_service.cached_plan(request.user.pk, plan_id)
        if not record or not ProgresoAnalogia.objects.filter(
            perfil=_perfil(request.user), plan_id=plan_id, tema__activo=True,
            tema_id=record['material']['tema_id'],
        ).exists():
            raise NotFound('El plan temporal caducó. Conservas el resumen.')
        response = Response(record['plan'])
        patch_cache_control(response, private=True, no_store=True)
        return response

    @transaction.atomic
    def put(self, request):
        serializer = MarcadorSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data
        perfil = _perfil(request.user, bloquear=True)
        codigo = data['tema_id']
        if not Tema.objects.filter(codigo_tema=codigo, activo=True).exists():
            raise NotFound('Tema no disponible.')
        clase = data['clase_actual']
        pregunta = data['pregunta_actual']
        plan_id = data.get('plan_id')
        juego = data.get('videojuego_rawg_id')
        if plan_id:
            record = tutor_service.cached_plan(request.user.pk, plan_id)
            if not record or record['material']['tema_id'] != codigo:
                raise NotFound('El plan temporal caducó.')
            plan = record['plan']
            if (plan['referencia'] != data['referencia'] or plan.get('videojuego_id') != juego
                    or record['material']['enfoque'] != data['enfoque']):
                raise ValidationError('El plan no corresponde a esta referencia.')
            preguntas = [len(c['preguntas']) for c in plan['clases']]
            resumen = plan['resumen']
        else:
            # La guía incluida en Flutter contiene dos clases de una pregunta.
            plan_id = _plan_local(perfil, codigo)
            preguntas = [1, 1]
            resumen = TOPICS[codigo][1]
        if (clase > len(preguntas) or (pregunta and pregunta > preguntas[clase - 1])
                or (data['completado'] and (clase != len(preguntas) or pregunta))):
            raise ValidationError('Posición de la clase inválida.')
        ProgresoAnalogia.objects.update_or_create(
            perfil=perfil, tema_id=codigo, defaults={
                'plan_id': plan_id, 'referencia': data['referencia'],
                'videojuego_rawg_id': juego, 'enfoque': data['enfoque'],
                'resumen': resumen, 'clase_actual': clase, 'total_clases': len(preguntas),
                'pregunta_actual': pregunta, 'completado': data['completado'],
            },
        )
        return Response(status=204)
