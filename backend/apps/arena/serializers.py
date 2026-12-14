from uuid import uuid4

from rest_framework import serializers

from apps.users.models import ZonaLogica
from .models import RespuestaRetoArena


class ZonaSerializer(serializers.ModelSerializer):
    class Meta:
        model = ZonaLogica
        fields = ['id_zona', 'nombre_zona', 'codigo_zona']


class ZonaElegidaSerializer(serializers.Serializer):
    id_zona = serializers.IntegerField(min_value=1, max_value=2147483647)


class BuscarSerializer(serializers.Serializer):
    id_tema = serializers.IntegerField(min_value=1, max_value=2147483647)
    contra_bot = serializers.BooleanField(default=False)
    id_sesion = serializers.IntegerField(min_value=1, max_value=2147483647, required=False)

    def validate(self, attrs):
        if attrs['contra_bot'] and 'id_sesion' not in attrs:
            raise serializers.ValidationError('Selecciona la búsqueda que quieres continuar.')
        return attrs


class ResponderSerializer(serializers.Serializer):
    id_sesion_pregunta = serializers.IntegerField(min_value=1, max_value=2147483647)
    respuesta_enviada = serializers.CharField(max_length=255)
    client_request_uuid = serializers.UUIDField(default=uuid4)


class RespuestaRetoArenaSerializer(serializers.ModelSerializer):
    class Meta:
        model = RespuestaRetoArena
        fields = [
            'id_respuesta_reto', 'id_sesion_pregunta', 'client_request_uuid',
            'respuesta_enviada', 'es_correcta', 'dentro_de_tiempo',
            'tiempo_respuesta_ms', 'puntos_ganados', 'fecha_servidor',
        ]
