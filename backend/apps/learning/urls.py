from django.urls import path
from .views import (
    GameSearchView,
    TemaListView,
    PreferenciaView,
    ProgresoView,
    MarcadorView,
    MicroleccionesPorTemaView,
    MicroleccionDetailView,
    MisInscripcionesView,
    ResponderEjercicioView,
    TutorView,
)

urlpatterns = [
    path('progreso/', ProgresoView.as_view(), name='learning_progreso'),
    path('preferencia/', PreferenciaView.as_view(), name='learning_preferencia'),
    path('analogias/', MarcadorView.as_view(http_method_names=['put']), name='learning_marcador'),
    path('analogias/<uuid:plan_id>/', MarcadorView.as_view(http_method_names=['get']), name='learning_plan'),
    path('videojuegos/', GameSearchView.as_view(), name='learning_games'),
    path('tutor/', TutorView.as_view(), name='learning_tutor'),
    path('temas/', TemaListView.as_view(), name='learning_temas'),
    path('temas/<int:id_tema>/microlecciones/', MicroleccionesPorTemaView.as_view(), name='learning_microlecciones'),
    path('microlecciones/<int:id_microleccion>/', MicroleccionDetailView.as_view(), name='learning_microleccion_detail'),
    path('inscripciones/', MisInscripcionesView.as_view(), name='learning_inscripciones'),
    path('ejercicios/responder/', ResponderEjercicioView.as_view(), name='learning_responder_ejercicio'),
]
