"""Avisos de cambios. Solo la API transaccional admite jugadas y calcula el marcador."""
import asyncio
import logging
import time

from asgiref.sync import async_to_sync
from channels.db import database_sync_to_async
from channels.generic.websocket import AsyncJsonWebsocketConsumer
from channels.layers import get_channel_layer
from django.db import transaction
from rest_framework.exceptions import APIException

from apps.users.authentication import UsuarioJWTAuthentication
from .service import mis_salas, perfil_de

log = logging.getLogger(__name__)


def _grupo(sala_id):
    return f'arena.{sala_id}'


def desconectar_sesion(sid):
    try:
        async_to_sync(get_channel_layer().group_send)(f'sesion.{sid}', {'type': 'sesion.cierre'})
    except Exception:
        log.exception('No se pudo avisar del cierre de sesión')


def avisar(sala_id):
    def enviar():
        try:
            async_to_sync(get_channel_layer().group_send)(_grupo(sala_id), {'type': 'arena.cambio'})
        except Exception:
            # Un fallo de transporte no debe invalidar una jugada confirmada.
            log.exception('No se pudo notificar el cambio de la partida %s', sala_id)

    transaction.on_commit(enviar)


@database_sync_to_async
def autorizar(cabecera, sala_id):
    auth = UsuarioJWTAuthentication()
    try:
        raw = auth.get_raw_token(cabecera)
        if not raw:
            return None
        token = auth.get_validated_token(raw)
        perfil = perfil_de(auth.get_user(token))
        if mis_salas(perfil).filter(pk=sala_id).exists():
            return token['exp'], token['sid']
    except APIException:
        pass
    return None


class ArenaConsumer(AsyncJsonWebsocketConsumer):
    grupo = None
    sesion = None
    vencimiento = None

    async def connect(self):
        sala_id = self.scope['url_route']['kwargs']['id_sesion']
        headers = dict(self.scope['headers'])
        datos = await autorizar(headers.get(b'authorization', b''), sala_id)
        if not datos or datos[0] <= time.time():
            await self.close(code=4403)
            return
        exp, sid = datos
        self.sesion = f'sesion.{sid}'
        await self.channel_layer.group_add(self.sesion, self.channel_name)
        self.grupo = _grupo(sala_id)
        await self.channel_layer.group_add(self.grupo, self.channel_name)
        await self.accept()
        self.vencimiento = asyncio.get_running_loop().call_later(
            max(0, exp - time.time()), lambda: asyncio.create_task(self.close(code=4401)),
        )
        await self.send_json({'evento': 'actualizar'})

    async def arena_cambio(self, event):
        await self.send_json({'evento': 'actualizar'})

    async def sesion_cierre(self, event):
        await self.close(code=4401)

    async def receive(self, text_data=None, bytes_data=None):
        # La conexión es de solo lectura. El JWT nunca se incluye en la URL.
        await self.close(code=4400)

    async def disconnect(self, code):
        if self.vencimiento:
            self.vencimiento.cancel()
        if self.grupo:
            await self.channel_layer.group_discard(self.grupo, self.channel_name)
        if self.sesion:
            await self.channel_layer.group_discard(self.sesion, self.channel_name)
