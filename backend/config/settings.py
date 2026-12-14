import os
import secrets
from datetime import timedelta
from pathlib import Path
from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR / '.env')

# Solo se necesita la clave al generar una clase o contestar una duda.
TUTOR_PROVIDER = os.getenv('TUTOR_PROVIDER', 'groq').strip().lower()
TUTOR_API_KEY = os.getenv('TUTOR_API_KEY', '').strip()
RAWG_API_KEY = os.getenv('RAWG_API_KEY', '').strip()
TUTOR_MODEL = os.getenv('TUTOR_MODEL', 'openai/gpt-oss-20b').strip()
TUTOR_PLAN_TTL = 2 * 60 * 60

# La caché predeterminada de Django vive en el proceso. Para varios procesos,
# se puede usar un Redis privado compartido instalando su cliente de Python.
TUTOR_CACHE_URL = os.getenv('TUTOR_CACHE_URL', '').strip()
if TUTOR_CACHE_URL:
    CACHES = {
        'default': {'BACKEND': 'django.core.cache.backends.locmem.LocMemCache'},
        'tutor': {
            'BACKEND': 'django.core.cache.backends.redis.RedisCache',
            'LOCATION': TUTOR_CACHE_URL,
            'KEY_PREFIX': 'kadir',
        },
    }
TUTOR_CACHE_ALIAS = 'tutor' if TUTOR_CACHE_URL else 'default'

DEBUG = os.getenv('DEBUG', 'False').lower() == 'true'
SECRET_KEY = os.getenv('SECRET_KEY', '').strip()
if not os.getenv('DB_NAME') and len(SECRET_KEY) < 32:
    SECRET_KEY = secrets.token_urlsafe(64)
if not SECRET_KEY:
    if not DEBUG and os.getenv('DB_NAME'):
        raise RuntimeError('Define SECRET_KEY en el entorno de Django.')
    SECRET_KEY = secrets.token_urlsafe(64)

# El proxy debe sustituir X-Forwarded-Proto y ser el único cliente de ASGI.
if os.getenv('KADIR_HTTPS', '').lower() == 'true':
    SECURE_PROXY_SSL_HEADER = ('HTTP_X_FORWARDED_PROTO', 'https')
    SECURE_SSL_REDIRECT = True
    SESSION_COOKIE_SECURE = True
    CSRF_COOKIE_SECURE = True
    SECURE_HSTS_SECONDS = 86400

ALLOWED_HOSTS = [
    h.strip()
    for h in os.getenv('ALLOWED_HOSTS', 'localhost,127.0.0.1,10.0.2.2').split(',')
    if h.strip()
]

INSTALLED_APPS = [
    'django.contrib.admin',
    'django.contrib.auth',
    'django.contrib.contenttypes',
    'django.contrib.sessions',
    'django.contrib.messages',
    'django.contrib.staticfiles',

    # Terceros
    'corsheaders',
    'rest_framework',

    # Apps oficiales de KADIR
    'apps.users',
    'apps.learning',
    'apps.gamification',
    'apps.arena',

    # Temporal (hasta mover RF08 a apps.learning)
    'config',
]

MIDDLEWARE = [
    'corsheaders.middleware.CorsMiddleware',  # Siempre primero
    'django.middleware.security.SecurityMiddleware',
    'django.contrib.sessions.middleware.SessionMiddleware',
    'django.middleware.common.CommonMiddleware',
    'django.middleware.csrf.CsrfViewMiddleware',
    'django.contrib.auth.middleware.AuthenticationMiddleware',
    'django.contrib.messages.middleware.MessageMiddleware',
    'django.middleware.clickjacking.XFrameOptionsMiddleware',
]

CORS_ALLOW_ALL_ORIGINS = DEBUG

ROOT_URLCONF = 'config.urls'

TEMPLATES = [
    {
        'BACKEND': 'django.template.backends.django.DjangoTemplates',
        'DIRS': [],
        'APP_DIRS': True,
        'OPTIONS': {
            'context_processors': [
                'django.template.context_processors.request',
                'django.contrib.auth.context_processors.auth',
                'django.contrib.messages.context_processors.messages',
            ],
        },
    },
]

WSGI_APPLICATION = 'config.wsgi.application'
ASGI_APPLICATION = 'config.asgi.application'

DB_NAME = os.getenv('DB_NAME', '')

if DB_NAME:
    DATABASES = {
        'default': {
            'ENGINE': os.getenv('DB_ENGINE', 'django.db.backends.postgresql'),
            'NAME': DB_NAME,
            'USER': os.getenv('DB_USER', ''),
            'PASSWORD': os.getenv('DB_PASSWORD', ''),
            'HOST': os.getenv('DB_HOST', 'localhost'),
            'PORT': os.getenv('DB_PORT', '5432'),
            'OPTIONS': (
                {'sslmode': os.getenv('DB_SSLMODE')}
                if os.getenv('DB_SSLMODE')
                else {}
            ),
        }
    }
else:
    DATABASES = {
        'default': {
            'ENGINE': 'django.db.backends.sqlite3',
            'NAME': BASE_DIR / 'db.sqlite3',
        }
    }

AUTH_PASSWORD_VALIDATORS = [
    {'NAME': 'django.contrib.auth.password_validation.UserAttributeSimilarityValidator'},
    {'NAME': 'django.contrib.auth.password_validation.MinimumLengthValidator'},
    {'NAME': 'django.contrib.auth.password_validation.CommonPasswordValidator'},
    {'NAME': 'django.contrib.auth.password_validation.NumericPasswordValidator'},
]

LANGUAGE_CODE = 'es-pe'
TIME_ZONE = 'America/Lima'
USE_I18N = True
USE_TZ = True

STATIC_URL = '/static/'
STATIC_ROOT = BASE_DIR / 'staticfiles'
DEFAULT_AUTO_FIELD = 'django.db.models.BigAutoField'

REST_FRAMEWORK = {
    'DEFAULT_AUTHENTICATION_CLASSES': (
        'apps.users.authentication.UsuarioJWTAuthentication',
    ),
}

SIMPLE_JWT = {
    'ACCESS_TOKEN_LIFETIME': timedelta(hours=12),
    'REFRESH_TOKEN_LIFETIME': timedelta(days=30),
    'USER_ID_FIELD': 'id_usuario',
    'USER_ID_CLAIM': 'user_id',
}
GOOGLE_WEB_CLIENT_ID = os.getenv(
    'GOOGLE_WEB_CLIENT_ID',
    '738468547661-a17rnanp485kvqevtrfgnv12rusddi4o.apps.googleusercontent.com',
).strip()

# Arena del piloto con un solo proceso ASGI. El estado se conserva en PostgreSQL.
CHANNEL_LAYERS = {'default': {'BACKEND': 'channels.layers.InMemoryChannelLayer'}}
try:
    ARENA_ESPERA_SEG = max(1, int(os.getenv('ARENA_ESPERA_SEG', '30')))
except ValueError:
    ARENA_ESPERA_SEG = 30
