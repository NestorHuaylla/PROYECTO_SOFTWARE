import os

from channels.routing import ProtocolTypeRouter, URLRouter
from django.core.asgi import get_asgi_application
from django.urls import path

os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'config.settings')
django_app = get_asgi_application()

from apps.arena.consumers import ArenaConsumer

application = ProtocolTypeRouter({
    'http': django_app,
    'websocket': URLRouter([
        path('ws/arena/<int:id_sesion>/', ArenaConsumer.as_asgi()),
    ]),
})
