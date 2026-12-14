from uuid import uuid4

from rest_framework import serializers
from .tutor_catalog import AREAS, TOPICS
from .tutor_math import validate_numbers
from .models import (
    Tema,
    Microleccion,
    Ejercicio,
    OpcionEjercicio,
    InscripcionTema,
    IntentoEjercicio,
)


class OpcionEjercicioSerializer(serializers.ModelSerializer):
    class Meta:
        model = OpcionEjercicio
        fields = ['id_opcion', 'codigo_opcion', 'texto_opcion']


class EjercicioSerializer(serializers.ModelSerializer):
    opciones = OpcionEjercicioSerializer(
        source='opcionejercicio_set', many=True, read_only=True
    )

    class Meta:
        model = Ejercicio
        fields = [
            'id_ejercicio',
            'id_microleccion',
            'tipo_ejercicio',
            'enunciado',
            'recurso_grafico_url',
            'tiempo_limite_seg',
            'puntos_base',
            'opciones',
        ]


class MicroleccionListSerializer(serializers.ModelSerializer):
    ejercicios_ids = serializers.PrimaryKeyRelatedField(source='activos', many=True, read_only=True)

    class Meta:
        model = Microleccion
        fields = [
            'id_microleccion',
            'id_tema',
            'titulo',
            'orden_secuencia',
            'tiempo_lectura_estimado_seg',
            'publicada', 'ejercicios_ids',
        ]


class MicroleccionDetailSerializer(serializers.ModelSerializer):
    ejercicios = serializers.SerializerMethodField()

    class Meta:
        model = Microleccion
        fields = [
            'id_microleccion',
            'id_tema',
            'titulo',
            'contenido_explicacion',
            'analogia_base',
            'recurso_visual_url',
            'orden_secuencia',
            'tiempo_lectura_estimado_seg',
            'ejercicios',
        ]

    def get_ejercicios(self, obj):
        qs = (Ejercicio.objects.filter(id_microleccion=obj, activo=True)
              .order_by('id_ejercicio').prefetch_related('opcionejercicio_set'))
        return EjercicioSerializer(qs, many=True).data


class TemaSerializer(serializers.ModelSerializer):
    total_microlecciones = serializers.SerializerMethodField()

    class Meta:
        model = Tema
        fields = [
            'id_tema',
            'codigo_tema',
            'nombre',
            'area_curricular',
            'nivel_dificultad',
            'descripcion',
            'total_microlecciones',
        ]

    def get_total_microlecciones(self, obj):
        if hasattr(obj, 'publicadas'):
            return obj.publicadas
        return Microleccion.objects.filter(id_tema=obj, publicada=True).count()


class InscripcionTemaSerializer(serializers.ModelSerializer):
    tema_nombre = serializers.CharField(source='id_tema.nombre', read_only=True)

    class Meta:
        model = InscripcionTema
        fields = [
            'id_inscripcion',
            'id_tema',
            'tema_nombre',
            'ejercicios_completados',
            'ejercicios_totales_tema',
            'porcentaje_avance',
            'completado',
            'fecha_eleccion',
            'ultima_interaccion',
        ]


class IntentoEjercicioSerializer(serializers.ModelSerializer):
    class Meta:
        model = IntentoEjercicio
        fields = [
            'id_intento',
            'id_ejercicio',
            'client_request_uuid',
            'respuesta_enviada',
            'es_correcta',
            'puntos_otorgados',
            'tiempo_resolucion_seg',
            'fecha_intento',
        ]
        read_only_fields = ['id_intento', 'es_correcta', 'puntos_otorgados', 'fecha_intento']


class TutorText(serializers.CharField):
    def to_internal_value(self, data):
        if not isinstance(data, str):
            self.fail('invalid')
        return super().to_internal_value(data)


class TutorMessageSerializer(serializers.Serializer):
    rol = serializers.ChoiceField(choices=['estudiante', 'tutor'])
    texto = TutorText(max_length=4000)


class TutorPlanRequestSerializer(serializers.Serializer):
    tema_id = serializers.ChoiceField(choices=list(TOPICS))
    tema = TutorText(max_length=120)
    area = serializers.ChoiceField(choices=list(AREAS.values()))
    dificultad = TutorText(max_length=600)
    referencia = TutorText(max_length=600)
    videojuego_id = serializers.IntegerField(required=False, min_value=1, max_value=2147483647)
    enfoque = serializers.ChoiceField(choices=['desdeCero', 'repasoRapido', 'modoExamen'])

    def validate(self, attrs):
        code = attrs['tema_id']
        name, _ = TOPICS[code]
        if attrs['area'] != AREAS[code[:2]] or attrs['tema'].casefold() != name.casefold():
            raise serializers.ValidationError('El código, el área y el tema no coinciden.')
        attrs['tema'] = name
        return attrs


class TutorQueryRequestSerializer(TutorPlanRequestSerializer):
    plan_id = serializers.UUIDField()
    clase = serializers.IntegerField(min_value=1, max_value=6)
    pregunta = serializers.IntegerField(required=False, min_value=1, max_value=3)
    tipo = serializers.ChoiceField(choices=['duda', 'pista', 'ejemplo'], default='duda')
    mensaje = TutorText(max_length=600)
    contexto = TutorMessageSerializer(many=True, max_length=4, default=list)


class TutorQuestionSerializer(serializers.Serializer):
    enunciado = TutorText(max_length=500)
    opciones = serializers.ListField(child=TutorText(max_length=250), min_length=2, max_length=5)
    correcta = serializers.IntegerField(min_value=0, max_value=4)
    pista = TutorText(max_length=400)
    explicacion = TutorText(max_length=600)

    def validate(self, attrs):
        choices = attrs['opciones']
        distinct = {' '.join(text.casefold().split()) for text in choices}
        if attrs['correcta'] >= len(choices):
            raise serializers.ValidationError('Índice incorrecto.')
        if len(distinct) != len(choices):
            raise serializers.ValidationError('Opciones repetidas.', code='ambiguous_choices')
        validate_numbers(attrs)
        return attrs


class TutorLessonSerializer(serializers.Serializer):
    titulo = TutorText(max_length=120)
    explicacion = TutorText(max_length=1600)
    ejemplo = TutorText(max_length=700)
    preguntas = TutorQuestionSerializer(many=True, min_length=1, max_length=3)


class TutorPlanSerializer(serializers.Serializer):
    resumen = TutorText(max_length=700)
    clases = TutorLessonSerializer(many=True, min_length=1, max_length=6)

    def validate_clases(self, lessons):
        prompts = [q['enunciado'].casefold() for lesson in lessons for q in lesson['preguntas']]
        if len(prompts) != len(set(prompts)):
            raise serializers.ValidationError('El plan contiene preguntas repetidas.')
        return lessons


class TutorAnswerSerializer(serializers.Serializer):
    respuesta = TutorText(max_length=1300)


class InscripcionRequestSerializer(serializers.Serializer):
    id_tema = serializers.IntegerField(min_value=1, max_value=2147483647)


class RespuestaSerializer(serializers.Serializer):
    id_ejercicio = serializers.IntegerField(min_value=1, max_value=2147483647)
    respuesta_enviada = serializers.CharField(max_length=255)
    # Los clientes anteriores podían omitirlo. Flutter reutiliza la misma clave al reintentar.
    client_request_uuid = serializers.UUIDField(default=uuid4)
    tiempo_resolucion_seg = serializers.IntegerField(min_value=0, max_value=2147483647, required=False)


class PreferenciaSerializer(serializers.Serializer):
    referencia = TutorText(max_length=500)
    es_videojuego = serializers.BooleanField()
    videojuego_rawg_id = serializers.IntegerField(min_value=1, max_value=2147483647, required=False)
    videojuego_anio = serializers.IntegerField(min_value=1, max_value=9999, required=False)

    def validate(self, attrs):
        if not attrs['es_videojuego'] and (len(attrs['referencia']) > 255 or
                'videojuego_rawg_id' in attrs or 'videojuego_anio' in attrs):
            raise serializers.ValidationError('La referencia no corresponde a un juego.')
        return attrs


class MarcadorSerializer(serializers.Serializer):
    tema_id = serializers.ChoiceField(choices=list(TOPICS))
    plan_id = serializers.UUIDField(required=False)
    referencia = TutorText(max_length=600)
    videojuego_rawg_id = serializers.IntegerField(min_value=1, max_value=2147483647, required=False)
    enfoque = serializers.ChoiceField(choices=['desdeCero', 'repasoRapido', 'modoExamen'])
    clase_actual = serializers.IntegerField(min_value=1, max_value=6)
    pregunta_actual = serializers.IntegerField(min_value=1, max_value=3, allow_null=True)
    completado = serializers.BooleanField()
