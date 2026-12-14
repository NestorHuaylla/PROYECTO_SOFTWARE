from django.contrib import admin
from django.urls import include, path
from apps.learning.views import ResponderEjercicioView

urlpatterns = [
    path('admin/', admin.site.urls),
    path('api/', include('apps.users.urls')),
    path('api/learning/', include('apps.learning.urls')),
    path('api/arena/', include('apps.arena.urls')),
    # Mantener la ruta antigua bajo las mismas reglas de autorización y puntuación.
    path('api/exercises/submit/', ResponderEjercicioView.as_view(), name='exercise_submit'),
]

