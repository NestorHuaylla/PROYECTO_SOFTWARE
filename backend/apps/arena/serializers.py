from rest_framework import serializers
from apps.learning.serializers import EjercicioSerializer
from .models import (
    ConfigOponenteSimulado,
    SesionRetoArena,
    SesionRetoPregunta,
    RespuestaRetoArena,
)


class ConfigOponenteSimuladoSerializer(serializers.ModelSerializer):
    class Meta:
        model = ConfigOponenteSimulado
        fields = [
            'id_bot',
            'alias_visible',
            'nivel_dificultad',
            'probabilidad_acierto',
            'tiempo_respuesta_min_seg',
            'tiempo_respuesta_max_seg',
        ]


class SesionRetoPreguntaSerializer(serializers.ModelSerializer):
    ejercicio = EjercicioSerializer(source='id_ejercicio', read_only=True)

    class Meta:
        model = SesionRetoPregunta
        fields = [
            'id_sesion_pregunta',
            'numero_orden',
            'tiempo_maximo_seg',
            'ejercicio',
        ]


class SesionRetoArenaSerializer(serializers.ModelSerializer):
    tema_nombre = serializers.CharField(source='id_tema.nombre', read_only=True)
    estudiante_1_alias = serializers.CharField(
        source='id_estudiante_1.id_usuario.alias', read_only=True
    )
    estudiante_2_alias = serializers.SerializerMethodField()
    preguntas = SesionRetoPreguntaSerializer(
        source='sesionretopregunta_set', many=True, read_only=True
    )

    class Meta:
        model = SesionRetoArena
        fields = [
            'id_sesion',
            'codigo_sala',
            'id_tema',
            'tema_nombre',
            'nivel_reto',
            'id_estudiante_1',
            'estudiante_1_alias',
            'id_estudiante_2',
            'estudiante_2_alias',
            'es_oponente_simulado',
            'puntaje_est_1',
            'puntaje_est_2',
            'id_ganador',
            'estado_sesion',
            'tiempo_espera_max_seg',
            'fecha_creacion',
            'fecha_inicio',
            'fecha_cierre',
            'preguntas',
        ]

    def get_estudiante_2_alias(self, obj):
        if obj.es_oponente_simulado and obj.id_bot:
            return obj.id_bot.alias_visible
        if obj.id_estudiante_2 and obj.id_estudiante_2.id_usuario:
            return obj.id_estudiante_2.id_usuario.alias
        return None


class RespuestaRetoArenaSerializer(serializers.ModelSerializer):
    class Meta:
        model = RespuestaRetoArena
        fields = [
            'id_respuesta_reto',
            'id_sesion_pregunta',
            'id_perfil',
            'es_respuesta_bot',
            'client_request_uuid',
            'respuesta_enviada',
            'es_correcta',
            'dentro_de_tiempo',
            'tiempo_respuesta_ms',
            'puntos_ganados',
            'fecha_servidor',
        ]
