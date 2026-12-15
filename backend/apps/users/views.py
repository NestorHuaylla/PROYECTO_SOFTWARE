import hashlib
import json
import random
import unicodedata
import urllib.error
import urllib.parse
import urllib.request

from django.conf import settings
from django.contrib.auth.hashers import check_password, make_password
from django.contrib.sessions.backends.db import SessionStore
from django.contrib.sessions.models import Session
from django.db import IntegrityError, transaction
from django.utils import timezone
from rest_framework import status
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView
from rest_framework_simplejwt.exceptions import TokenError
from rest_framework_simplejwt.settings import api_settings
from rest_framework_simplejwt.tokens import RefreshToken

from apps.gamification.models import ReglaNivel

from .authentication import EsEstudiante
from .models import PerfilEstudiante, Usuario
from .serializers import (
    GoogleAuthSerializer,
    LoginSerializer,
    RefreshSerializer,
    RegisterSerializer,
    UsuarioPerfilSerializer,
)


def generar_tokens(usuario):
    """Genera el par de tokens JWT (access + refresh) para un Usuario de KADIR."""
    refresh = RefreshToken.for_user(usuario)
    # Un identificador por dispositivo compartido por los dos JWT. No guardamos los tokens.
    sesion = SessionStore()
    sesion['estudiante'] = usuario.pk
    sesion.set_expiry(int(api_settings.REFRESH_TOKEN_LIFETIME.total_seconds()))
    sesion.create()
    refresh['sid'] = sesion.session_key
    return {
        'access': str(refresh.access_token),
        'refresh': str(refresh),
    }


def _normalizar_base_id(texto):
    sin_tildes = ''.join(
        c
        for c in unicodedata.normalize('NFKD', (texto or '').lower())
        if not unicodedata.combining(c)
    )
    reemplazado = sin_tildes.replace(' ', '.').replace('-', '.')
    limpio = ''.join(c for c in reemplazado if c.isalnum() or c in '._')
    while '..' in limpio:
        limpio = limpio.replace('..', '.')
    limpio = limpio.strip('._')
    if len(limpio) < 3:
        limpio = f'{limpio}kdr'[:6] if limpio else 'estkdr'
    return limpio[:38]


def _generar_identificador(alias):
    base = _normalizar_base_id(alias)
    for _ in range(25):
        sufijo = random.randint(100, 999)
        propuesta = f'@{base}_{sufijo}'
        if not Usuario.objects.filter(identificador__iexact=propuesta).exists():
            return propuesta

    secuencia = 1000
    while True:
        propuesta = f'@{base}_{secuencia}'
        if not Usuario.objects.filter(identificador__iexact=propuesta).exists():
            return propuesta
        secuencia += 1


class RegisterView(APIView):
    """POST /api/auth/register/ -> crea Usuario + PerfilEstudiante y devuelve tokens."""

    authentication_classes = []
    permission_classes = [AllowAny]

    def post(self, request):
        serializer = RegisterSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        datos = serializer.validated_data

        identificador_final = datos.get('identificador') or _generar_identificador(datos['alias'])

        try:
            with transaction.atomic():
                usuario = Usuario.objects.create(
                    identificador=identificador_final,
                    alias=datos['alias'],
                    password_hash=make_password(datos['password']),
                    rol='ESTUDIANTE',
                    esta_activo=True,
                )
                nivel_inicial = ReglaNivel.objects.order_by('nivel').first()
                if nivel_inicial is None:
                    nivel_inicial = ReglaNivel.objects.create(
                        nivel=1,
                        nombre_rango='Inicial',
                        puntos_minimos_requeridos=0,
                        descripcion_insignia='Nivel inicial de KADIR',
                    )
                PerfilEstudiante.objects.create(
                    id_usuario=usuario,
                    nivel_actual=nivel_inicial,
                    puntos_totales=0,
                    racha_actual_dias=0,
                    racha_maxima_dias=0,
                )
        except IntegrityError:
            return Response(
                {'error': 'El identificador o el alias ya están registrados.'},
                status=status.HTTP_409_CONFLICT,
            )

        return Response(
            {
                'mensaje': 'Cuenta creada correctamente.',
                'usuario': UsuarioPerfilSerializer(usuario).data,
                'tokens': generar_tokens(usuario),
            },
            status=status.HTTP_201_CREATED,
        )


class LoginView(APIView):
    """POST /api/auth/login/ -> valida credenciales y devuelve tokens."""

    authentication_classes = []
    permission_classes = [AllowAny]

    def post(self, request):
        serializer = LoginSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        identificador = serializer.validated_data['identificador'].strip()
        password = serializer.validated_data['password']

        sin_arroba = identificador.lstrip('@')
        # El identificador de la cuenta siempre tiene prioridad sobre un alias ajeno.
        usuario = Usuario.objects.filter(identificador__iexact=f'@{sin_arroba}').first()
        if usuario is None and sin_arroba:
            usuario = Usuario.objects.filter(identificador__iexact=sin_arroba).first()
        if usuario is None:
            usuario = Usuario.objects.filter(alias__iexact=identificador).first()

        credenciales_ok = (
            usuario is not None
            and bool(usuario.password_hash)
            and check_password(password, usuario.password_hash)
        )
        if not credenciales_ok:
            return Response(
                {'error': 'Identificador o contraseña incorrectos.'},
                status=status.HTTP_401_UNAUTHORIZED,
            )

        if usuario.esta_activo is False:
            return Response(
                {'error': 'Esta cuenta está desactivada.'},
                status=status.HTTP_403_FORBIDDEN,
            )

        ahora = timezone.now()
        Usuario.objects.filter(pk=usuario.pk).update(ultimo_login=ahora)
        usuario.ultimo_login = ahora

        return Response(
            {
                'mensaje': 'Inicio de sesión exitoso.',
                'usuario': UsuarioPerfilSerializer(usuario).data,
                'tokens': generar_tokens(usuario),
            },
            status=status.HTTP_200_OK,
        )


class GoogleAuthView(APIView):
    """POST /api/auth/google/ -> valida id_token con Google y crea/inicia sesión en PostgreSQL."""

    authentication_classes = []
    permission_classes = [AllowAny]

    def post(self, request):
        serializer = GoogleAuthSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        id_token = serializer.validated_data['id_token'].strip()

        web_client_id = getattr(settings, 'GOOGLE_WEB_CLIENT_ID', '')
        if not web_client_id or web_client_id.startswith('PEGA_AQUI'):
            return Response(
                {'error': 'Falta configurar GOOGLE_WEB_CLIENT_ID en el .env del servidor.'},
                status=status.HTTP_500_INTERNAL_SERVER_ERROR,
            )

        query = urllib.parse.urlencode({'id_token': id_token})
        url = f'https://oauth2.googleapis.com/tokeninfo?{query}'

        try:
            with urllib.request.urlopen(url, timeout=8) as resp:
                info = json.loads(resp.read().decode('utf-8'))
        except urllib.error.HTTPError:
            return Response(
                {'error': 'Token de Google inválido o expirado.'},
                status=status.HTTP_401_UNAUTHORIZED,
            )
        except Exception:
            return Response(
                {'error': 'No se pudo verificar el token con Google.'},
                status=status.HTTP_502_BAD_GATEWAY,
            )

        if info.get('aud') != web_client_id:
            return Response(
                {'error': 'El Client ID del token no coincide con GOOGLE_WEB_CLIENT_ID.'},
                status=status.HTTP_401_UNAUTHORIZED,
            )

        if info.get('iss') not in ('accounts.google.com', 'https://accounts.google.com'):
            return Response(
                {'error': 'Emisor de token inválido.'},
                status=status.HTTP_401_UNAUTHORIZED,
            )

        google_sub = str(info.get('sub') or '').strip()
        if not google_sub:
            return Response(
                {'error': 'Google no devolvió identificador de cuenta.'},
                status=status.HTTP_400_BAD_REQUEST,
            )

        email = (info.get('email') or '').strip().lower()
        nombre = (info.get('name') or '').strip()
        marca_google = f'!google:{google_sub}'

        usuario = Usuario.objects.filter(password_hash=marca_google).first()

        if usuario is None:
            prefijo_email = email.split('@')[0] if '@' in email else 'estudiante'
            limpio = ''.join(ch for ch in prefijo_email if ch.isalnum() or ch in '._')
            if len(limpio) < 3:
                limpio = f'{limpio}kadir'
            base_id = limpio[:40]
            candidato_id = f'@{base_id}'
            n = 1
            while Usuario.objects.filter(identificador__iexact=candidato_id).exists():
                candidato_id = f'@{base_id}_{n}'
                n += 1

            base_alias = (nombre or prefijo_email or 'Estudiante')[:42].strip()
            if len(base_alias) < 2:
                base_alias = 'Estudiante'
            candidato_alias = base_alias
            m = 2
            while Usuario.objects.filter(alias__iexact=candidato_alias).exists():
                candidato_alias = f'{base_alias} {m}'
                m += 1

            with transaction.atomic():
                usuario = Usuario.objects.create(
                    identificador=candidato_id,
                    alias=candidato_alias,
                    password_hash=marca_google,
                    rol='ESTUDIANTE',
                    esta_activo=True,
                )
                nivel_inicial = ReglaNivel.objects.order_by('nivel').first()
                if nivel_inicial is None:
                    nivel_inicial = ReglaNivel.objects.create(
                        nivel=1,
                        nombre_rango='Inicial',
                        puntos_minimos_requeridos=0,
                        descripcion_insignia='Nivel inicial de KADIR',
                    )
                PerfilEstudiante.objects.create(
                    id_usuario=usuario,
                    nivel_actual=nivel_inicial,
                    puntos_totales=0,
                    racha_actual_dias=0,
                    racha_maxima_dias=0,
                )

        if usuario.esta_activo is False:
            return Response(
                {'error': 'Esta cuenta está desactivada.'},
                status=status.HTTP_403_FORBIDDEN,
            )

        ahora = timezone.now()
        Usuario.objects.filter(pk=usuario.pk).update(ultimo_login=ahora)
        usuario.ultimo_login = ahora

        return Response(
            {
                'mensaje': 'Autenticado con Google correctamente.',
                'usuario': UsuarioPerfilSerializer(usuario).data,
                'tokens': generar_tokens(usuario),
            },
            status=status.HTTP_200_OK,
        )


@transaction.atomic
def _renovar_sesion(refresh, operacion):
    """Rota la credencial del dispositivo conservando el sid que revoca logout."""
    sesion = Session.objects.select_for_update().filter(
        session_key=refresh.get('sid'), expire_date__gt=timezone.now(),
    ).first()
    if sesion is None:
        return None
    datos = sesion.get_decoded()
    if str(datos.get('estudiante')) != str(refresh.get(api_settings.USER_ID_CLAIM)):
        return None

    jti = refresh[api_settings.JTI_CLAIM]
    vigente = datos.get('renovacion')
    if not operacion:
        # Los clientes anteriores reciben solo un nuevo acceso.
        if vigente and vigente['jti'] != jti:
            return None
        return {'access': str(refresh.access_token)}

    solicitud = hashlib.sha256(f'{jti}:{operacion}'.encode()).hexdigest()
    if vigente and vigente['jti'] != jti:
        # Si la respuesta se perdió, la misma solicitud recupera el mismo
        # refresh. Un token sustituido no puede iniciar otra renovación.
        if solicitud != vigente['solicitud']:
            return None
        refresh[api_settings.JTI_CLAIM] = vigente['jti']
        refresh['iat'] = vigente['iat']
        refresh['exp'] = vigente['exp']
    else:
        refresh.set_jti()
        refresh.set_iat()
        refresh.set_exp()
        datos['renovacion'] = {
            'solicitud': solicitud,
            'jti': refresh[api_settings.JTI_CLAIM],
            'iat': refresh['iat'],
            'exp': refresh['exp'],
        }
        sesion.session_data = SessionStore().encode(datos)
        sesion.expire_date = refresh.current_time + api_settings.REFRESH_TOKEN_LIFETIME
        sesion.save(update_fields=['session_data', 'expire_date'])
    return {'access': str(refresh.access_token), 'refresh': str(refresh)}


class RefreshView(APIView):
    """POST /api/auth/refresh/ -> renueva el acceso de una sesión activa."""

    authentication_classes = []
    permission_classes = [AllowAny]

    def post(self, request):
        serializer = RefreshSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)

        try:
            refresh = RefreshToken(serializer.validated_data['refresh'])
        except TokenError:
            return Response(
                {'error': 'La sesión expiró. Vuelve a iniciar sesión.'},
                status=status.HTTP_401_UNAUTHORIZED,
            )

        user_id = refresh.payload.get(api_settings.USER_ID_CLAIM)
        activo = Usuario.objects.filter(id_usuario=user_id, esta_activo=True).exists()
        tokens = activo and _renovar_sesion(
            refresh, serializer.validated_data.get('renovacion_id'),
        )
        if not tokens:
            return Response(
                {'error': 'La sesión terminó. Vuelve a iniciar sesión.'},
                status=status.HTTP_401_UNAUTHORIZED,
            )

        return Response(tokens, headers={'Cache-Control': 'no-store'})


class LogoutView(APIView):
    """Permite cerrar con el token de renovación incluso si el acceso ya expiró."""

    def post(self, request):
        if request.auth is not None:
            token = request.auth
        else:
            serializer = RefreshSerializer(data=request.data)
            serializer.is_valid(raise_exception=True)
            try:
                token = RefreshToken(serializer.validated_data['refresh'])
            except TokenError:
                return Response(status=401)
        sid = token.get('sid')
        if not sid:
            return Response(status=401)
        SessionStore(session_key=sid).delete()
        from apps.arena.consumers import desconectar_sesion
        desconectar_sesion(sid)
        return Response(status=204)


class MeView(APIView):
    """GET /api/users/me/ -> datos del usuario autenticado (Home y Perfil)."""

    permission_classes = [EsEstudiante]

    def get(self, request):
        return Response(UsuarioPerfilSerializer(request.user).data,
                        headers={'Cache-Control': 'private, no-store'})
