from django.contrib import admin
from .models import (
    Tema,
    Microleccion,
    Ejercicio,
    OpcionEjercicio,
    InscripcionTema,
    IntentoEjercicio,
)


class OpcionEjercicioInline(admin.TabularInline):
    model = OpcionEjercicio
    extra = 4


@admin.register(Tema)
class TemaAdmin(admin.ModelAdmin):
    list_display = ('id_tema', 'codigo_tema', 'nombre', 'area_curricular', 'nivel_dificultad', 'activo')
    search_fields = ('nombre', 'codigo_tema', 'area_curricular')
    list_filter = ('activo', 'revisado_docente', 'nivel_dificultad')


@admin.register(Microleccion)
class MicroleccionAdmin(admin.ModelAdmin):
    list_display = ('id_microleccion', 'titulo', 'id_tema', 'orden_secuencia', 'publicada')
    list_filter = ('publicada', 'id_tema')
    search_fields = ('titulo',)


@admin.register(Ejercicio)
class EjercicioAdmin(admin.ModelAdmin):
    list_display = ('id_ejercicio', 'id_microleccion', 'tipo_ejercicio', 'puntos_base', 'activo')
    list_filter = ('activo', 'tipo_ejercicio')
    inlines = [OpcionEjercicioInline]


admin.site.register(InscripcionTema)
admin.site.register(IntentoEjercicio)

