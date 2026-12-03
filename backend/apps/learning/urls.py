from django.urls import path
from .views import (
    TemaListView,
    MicroleccionesPorTemaView,
    MicroleccionDetailView,
    MisInscripcionesView,
    ResponderEjercicioView,
)

urlpatterns = [
    path('temas/', TemaListView.as_view(), name='learning_temas'),
    path('temas/<int:id_tema>/microlecciones/', MicroleccionesPorTemaView.as_view(), name='learning_microlecciones'),
    path('microlecciones/<int:id_microleccion>/', MicroleccionDetailView.as_view(), name='learning_microleccion_detail'),
    path('inscripciones/', MisInscripcionesView.as_view(), name='learning_inscripciones'),
    path('ejercicios/responder/', ResponderEjercicioView.as_view(), name='learning_responder_ejercicio'),
]
