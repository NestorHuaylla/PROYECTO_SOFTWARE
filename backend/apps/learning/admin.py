from django.contrib import admin
from django.core.exceptions import ValidationError
from django.db import transaction
from django.forms import BaseInlineFormSet, ChoiceField, ModelForm
from .tutor_catalog import AREAS

from .models import (
    Tema,
    Microleccion,
    Ejercicio,
    OpcionEjercicio,
    InscripcionTema,
    IntentoEjercicio,
)


class OpcionesFormSet(BaseInlineFormSet):
    @transaction.atomic
    def save(self, commit=True):
        if commit and self.instance.pk and self.is_valid():
            # Django guarda las filas en orden. Liberar primero solo los valores
            # que van a cambiar evita colisiones con los dos índices únicos.
            modificadas = [f.instance.pk for f in self.initial_forms
                           if f.has_changed() or f.cleaned_data.get('DELETE')]
            if modificadas:
                self.get_queryset().filter(pk__in=modificadas).update(
                    codigo_opcion=None, es_correcta=False,
                )
        return super().save(commit=commit)

    def clean(self):
        super().clean()
        if any(self.errors):
            return
        opciones = [f.cleaned_data for f in self.forms
                    if f.cleaned_data and not f.cleaned_data.get('DELETE')]
        claves = [(o.get('codigo_opcion') or '').strip().upper() for o in opciones]
        correctas = sum(o.get('es_correcta') is True for o in opciones)
        if len(set(claves)) != len(claves) or correctas > 1:
            raise ValidationError('Revisa las letras repetidas o las respuestas correctas múltiples.')
        ejercicio = self.instance
        if not ejercicio.activo:
            return
        if not ejercicio.id_microleccion_id or not (ejercicio.explicacion_retroalimentacion or '').strip():
            raise ValidationError('Asocia una clase y explica la respuesta antes de activar el ejercicio.')
        if opciones:
            if len(opciones) < 2 or not all(claves) or correctas != 1:
                raise ValidationError('Indica al menos dos opciones con letra y una única respuesta correcta.')
            if any(not (o.get('texto_opcion') or '').strip() for o in opciones):
                raise ValidationError('Escribe el texto de todas las alternativas antes de activar el ejercicio.')
        elif ejercicio.tipo_ejercicio == 'OPCION_MULTIPLE':
            raise ValidationError('Agrega las alternativas antes de activar una pregunta de opción múltiple.')
        elif not (ejercicio.solucion_correcta or '').strip():
            raise ValidationError('Indica la solución para la respuesta escrita.')


class OpcionEjercicioInline(admin.TabularInline):
    model = OpcionEjercicio
    formset = OpcionesFormSet
    extra = 4


class TemaForm(ModelForm):
    area_curricular = ChoiceField(
        label='Área curricular', required=False,
        choices=[('', 'Seleccionar área'), (AREAS['lm'], 'Lógico Matemático'),
                 (AREAS['cl'], 'Comprensión Lectora'), (AREAS['ci'], 'Ciencias')],
    )

    class Meta:
        model = Tema
        fields = '__all__'

    def clean(self):
        datos = super().clean()
        if datos.get('activo') and not datos.get('area_curricular') and 'area_curricular' not in self.errors:
            self.add_error('area_curricular', 'Elige el área para que la app pueda mostrar el tema.')
        if datos.get('activo') and 'nivel_dificultad' not in self.errors and (datos.get('nivel_dificultad') or 0) < 1:
            self.add_error('nivel_dificultad', 'Indica un nivel de dificultad a partir de 1.')
        return datos


@admin.register(Tema)
class TemaAdmin(admin.ModelAdmin):
    form = TemaForm
    list_display = ('id_tema', 'codigo_tema', 'nombre', 'area_curricular', 'nivel_dificultad',
                    'revisado_docente', 'activo')
    search_fields = ('nombre', 'codigo_tema', 'area_curricular')
    list_filter = ('activo', 'revisado_docente', 'nivel_dificultad')


class MicroleccionForm(ModelForm):
    class Meta:
        model = Microleccion
        fields = '__all__'

    def clean(self):
        data = super().clean()
        if data.get('publicada') and (not data.get('id_tema') or not data.get('contenido_explicacion')):
            raise ValidationError('Elige un tema y escribe la explicación antes de publicar.')
        return data


@admin.register(Microleccion)
class MicroleccionAdmin(admin.ModelAdmin):
    form = MicroleccionForm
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

