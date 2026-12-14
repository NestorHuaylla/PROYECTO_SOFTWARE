from django.urls import path
from .views import (
    InicioArenaView, ZonasView, CancelarView,
    CrearOUnirseArenaView,
    ResponderPreguntaArenaView,
    DetalleSesionArenaView,
    HistorialArenaView,
)

urlpatterns = [
    path('inicio/', InicioArenaView.as_view(), name='arena_inicio'),
    path('zonas/', ZonasView.as_view(), name='arena_zonas'),
    path('sesiones/<int:id_sesion>/cancelar/', CancelarView.as_view(), name='arena_cancelar'),
    path('emparejar/', CrearOUnirseArenaView.as_view(), name='arena_emparejar'),
    path('responder/', ResponderPreguntaArenaView.as_view(), name='arena_responder'),
    path('sesiones/<int:id_sesion>/', DetalleSesionArenaView.as_view(), name='arena_detalle'),
    path('historial/', HistorialArenaView.as_view(), name='arena_historial'),
]
