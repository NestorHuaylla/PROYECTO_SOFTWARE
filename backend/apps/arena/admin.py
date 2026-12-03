from django.contrib import admin
from .models import (
    ConfigOponenteSimulado,
    SesionRetoArena,
    SesionRetoPregunta,
    RespuestaRetoArena,
)

admin.site.register(ConfigOponenteSimulado)
admin.site.register(SesionRetoArena)
admin.site.register(SesionRetoPregunta)
admin.site.register(RespuestaRetoArena)
