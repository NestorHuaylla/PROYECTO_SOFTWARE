from rest_framework import serializers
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
    class Meta:
        model = Microleccion
        fields = [
            'id_microleccion',
            'id_tema',
            'titulo',
            'orden_secuencia',
            'tiempo_lectura_estimado_seg',
            'publicada',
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
        qs = Ejercicio.objects.filter(id_microleccion=obj, activo=True)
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
