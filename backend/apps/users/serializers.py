from datetime import timedelta
from zoneinfo import ZoneInfo

from django.utils import timezone
from apps.gamification.models import ActividadDiariaRacha, ReglaNivel
from rest_framework import serializers

from .models import PerfilEstudiante, Usuario


class RegisterSerializer(serializers.Serializer):
    """Valida los datos enviados por RegisterScreen de Flutter (Opción B híbrida)."""

    identificador = serializers.CharField(
        max_length=50,
        required=False,
        allow_blank=True,
        default='',
    )
    es_identificador_manual = serializers.BooleanField(
        required=False,
        default=False,
    )
    alias = serializers.CharField(max_length=50)
    password = serializers.CharField(
        min_length=6,
        max_length=128,
        write_only=True,
        trim_whitespace=False,
    )

    def validate_identificador(self, value):
        limpio = (value or '').strip()
        if not limpio or limpio == '@':
            return ''

        if not limpio.startswith('@'):
            limpio = f'@{limpio}'

        cuerpo = limpio[1:]
        if len(cuerpo) < 3:
            raise serializers.ValidationError(
                'El identificador debe tener al menos 3 caracteres.'
            )
        if len(limpio) > 50:
            raise serializers.ValidationError(
                'El identificador no puede superar los 50 caracteres.'
            )
        if not all(ch.isalnum() or ch in '._' for ch in cuerpo):
            raise serializers.ValidationError(
                'Usa solo letras, números, punto (.) o guion bajo (_).'
            )
        return limpio

    def validate(self, attrs):
        identificador = attrs.get('identificador') or ''
        if not identificador and attrs.get('es_identificador_manual'):
            raise serializers.ValidationError({'identificador': 'Escribe un identificador válido.'})
        if identificador and Usuario.objects.filter(identificador__iexact=identificador).exists():
            raise serializers.ValidationError(
                {'identificador': 'Este identificador ya está registrado.'}
            )
        return attrs

    def validate_password(self, value):
        if not value.strip():
            raise serializers.ValidationError('La contraseña no puede contener solo espacios.')
        return value

    def validate_alias(self, value):
        limpio = value.strip()
        if len(limpio) < 2:
            raise serializers.ValidationError('El alias debe tener al menos 2 caracteres.')
        if Usuario.objects.filter(alias__iexact=limpio).exists():
            raise serializers.ValidationError('Este alias ya está en uso.')
        return limpio


class LoginSerializer(serializers.Serializer):
    """
    Acepta `identificador` o `username` (con o sin `@`, o el alias) más `password`,
    para ser 100% compatible con RegisterScreen y con LoginScreen.
    """

    identificador = serializers.CharField(max_length=60, required=False)
    username = serializers.CharField(max_length=60, required=False, write_only=True)
    password = serializers.CharField(write_only=True, trim_whitespace=False)

    def validate(self, attrs):
        user_input = (attrs.get('identificador') or attrs.get('username') or '').strip()
        if not user_input:
            raise serializers.ValidationError(
                {'identificador': 'Debes enviar tu identificador o usuario.'}
            )
        attrs['identificador'] = user_input
        return attrs


class RefreshSerializer(serializers.Serializer):
    refresh = serializers.CharField()
    renovacion_id = serializers.RegexField(r'^[0-9a-f]{32}$', required=False)


class UsuarioPerfilSerializer(serializers.ModelSerializer):
    """Respuesta pública del usuario + su perfil (nunca expone password_hash)."""

    perfil = serializers.SerializerMethodField()

    class Meta:
        model = Usuario
        fields = [
            'id_usuario',
            'identificador',
            'alias',
            'rol',
            'esta_activo',
            'ultimo_login',
            'fecha_creacion',
            'perfil',
        ]

    def get_perfil(self, usuario):
        perfil = (
            PerfilEstudiante.objects.select_related('id_zona', 'nivel_actual')
            .filter(id_usuario=usuario)
            .first()
        )
        if perfil is None:
            return None

        nivel = perfil.nivel_actual
        zona = perfil.id_zona
        hoy = timezone.localdate(timezone=ZoneInfo('America/Lima'))
        ultima = perfil.ultima_fecha_racha_lima
        lunes = hoy - timedelta(days=hoy.weekday())
        actividad = ActividadDiariaRacha.objects.filter(
            id_perfil=perfil, fecha_lima__range=(lunes, hoy),
        ).values_list('fecha_lima', flat=True)
        racha = perfil.racha_actual_dias if ultima and ultima >= hoy - timedelta(days=1) else 0
        siguiente = ReglaNivel.objects.filter(
            puntos_minimos_requeridos__gt=perfil.puntos_totales or 0,
        ).order_by('puntos_minimos_requeridos').values_list('puntos_minimos_requeridos', flat=True).first()
        return {
            'id_perfil': perfil.id_perfil,
            'puntos_totales': perfil.puntos_totales or 0,
            'racha_actual_dias': racha or 0,
            'siguiente_nivel_xp': siguiente,
            'dias_activos': sorted(d.isoweekday() for d in actividad),
            'dia_actual': hoy.isoweekday(),
            'videojuego_nombre': perfil.videojuego_nombre,
            'videojuego_rawg_id': perfil.videojuego_rawg_id,
            'videojuego_anio': perfil.videojuego_anio,
            'racha_maxima_dias': perfil.racha_maxima_dias or 0,
            'ultima_fecha_racha_lima': perfil.ultima_fecha_racha_lima,
            'grado_escolar': perfil.grado_escolar,
            'intereses_analogias': perfil.intereses_analogias,
            'nivel': (
                {'numero': nivel.nivel, 'nombre_rango': nivel.nombre_rango}
                if nivel
                else None
            ),
            'zona': (
                {
                    'id_zona': zona.id_zona,
                    'codigo_zona': zona.codigo_zona,
                    'nombre_zona': zona.nombre_zona,
                }
                if zona
                else None
            ),
        }
class GoogleAuthSerializer(serializers.Serializer):
    id_token = serializers.CharField()
