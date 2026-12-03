from django.urls import path
from .views import (
    CrearOUnirseArenaView,
    ResponderPreguntaArenaView,
    DetalleSesionArenaView,
    HistorialArenaView,
)

urlpatterns = [
    path('emparejar/', CrearOUnirseArenaView.as_view(), name='arena_emparejar'),
    path('responder/', ResponderPreguntaArenaView.as_view(), name='arena_responder'),
    path('sesiones/<int:id_sesion>/', DetalleSesionArenaView.as_view(), name='arena_detalle'),
    path('historial/', HistorialArenaView.as_view(), name='arena_historial'),
]
