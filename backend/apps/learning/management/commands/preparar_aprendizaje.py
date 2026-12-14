"""Banco inicial del piloto. La publicación es una decisión del equipo docente."""
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction

from apps.learning.models import Ejercicio, Microleccion, OpcionEjercicio, Tema
from apps.learning.tutor_catalog import TOPICS


# Código, ejemplo, pregunta, opciones, índice de la respuesta, explicación.
BANCO = [
    ('lm-01', 'Si compartes dos de seis porciones iguales de una pizza, compartes un tercio. '
     'Puedes agrupar las seis porciones en tres pares y entregar uno.',
     '¿Qué fracción irreducible representa 18 de 24 partes iguales?',
     ('2/3', '3/4', '6/8'), 1,
     'El mayor divisor común de 18 y 24 es 6. Al dividir ambos por 6 queda 3/4. Aún puedes reducir 6/8.'),
    ('lm-02', 'En 2x + 3 = 11, resta 3 a los dos lados. Queda 2x = 8. Divide entre 2 y obtienes x = 4.',
     'Tres entradas iguales más S/ 4 de comisión cuestan S/ 25. ¿Cuánto vale cada entrada?',
     ('S/ 9', 'S/ 8', 'S/ 7'), 2,
     'Las entradas cuestan 25 − 4 = 21 soles en total. Dividir 21 entre 3 da 7.'),
    ('lm-03', 'Una rebaja del 20 % sobre S/ 50 equivale a S/ 10. El precio final es S/ 40.',
     'Una mochila cuesta S/ 80 y tiene un descuento del 15 %. ¿Cuánto pagas?',
     ('S/ 68', 'S/ 12', 'S/ 65'), 0,
     'El descuento es 80 × 15 / 100 = 12 soles. Pagas 80 − 12 = 68 soles.'),
    ('lm-04', 'La diagonal de un rectángulo forma un triángulo rectángulo. '
     'Si sus lados miden 3 y 4 m, la diagonal mide √(9 + 16) = 5 m.',
     'Un patio rectangular mide 5 m por 12 m. ¿Cuánto mide su diagonal?',
     ('17 m', '13 m', '7 m'), 1,
     'La suma de los cuadrados es 25 + 144 = 169. La raíz de 169 es 13.'),
    ('cl-01', 'Lee «Nora llegó con el paraguas mojado y dejó huellas de agua». '
     'Es razonable inferir que pudo llover. El texto no confirma cuánto duró la lluvia.',
     '«Iván bostezaba y le costaba mantener los ojos abiertos». ¿Qué inferencia tiene más apoyo?',
     ('Iván perdió su libro', 'Iván estaba de viaje', 'Iván tenía sueño'), 2,
     'Los bostezos y los ojos que se cierran son dos pistas de sueño. Las otras opciones añaden datos sin apoyo.'),
    ('cl-02', 'En «El colegio debería ampliar el recreo porque necesitamos descansar», '
     'la propuesta es la tesis. La necesidad de descansar es una razón que la sostiene.',
     '«Debemos plantar árboles en el patio porque dan sombra». ¿Qué idea se defiende?',
     ('Debemos plantar árboles en el patio', 'Los árboles dan sombra', 'Hay un patio'), 0,
     'La propuesta de plantar árboles es la tesis. La sombra es el argumento para defenderla.'),
    ('cl-03', 'En «Se rompió la tubería, por eso cerraron el paso», la segunda acción es consecuencia de la primera.',
     'Elige el conector que expresa contraste en «Quería correr. ___, decidió descansar».',
     ('Por eso', 'Sin embargo', 'Además'), 1,
     'La decisión se opone al deseo inicial. «Sin embargo» señala esa oposición.'),
    ('cl-04', 'En «El museo abre a las nueve y es fascinante», el horario es verificable. '
     'El calificativo «fascinante» expresa una valoración.',
     '¿Qué enunciado puedes verificar consultando un calendario escolar?',
     ('La mejor época es diciembre', 'El verano es muy divertido', 'Las clases empiezan el 10 de marzo'), 2,
     'El calendario permite comprobar una fecha. Los gustos de cada persona pueden variar.'),
    ('ci-01', 'Una fila de fichas de dominó ilustra cómo un evento puede originar otro. '
     'En la fisión intervienen núcleos y neutrones en lugar de fichas.',
     '¿Qué explica que se llame reacción en cadena?',
     ('Una fisión puede originar otras', 'Los núcleos permanecen intactos', 'Se unen dos núcleos ligeros'), 0,
     'Algunos neutrones liberados en una fisión pueden causar otras fisiones. La unión de núcleos es otro proceso.'),
    ('ci-02', 'Si empujas un carrito de 2 kg con una fuerza neta de 6 N, '
     'su aceleración es 6 / 2 = 3 m/s².',
     'Una caja de 4 kg recibe una fuerza neta de 8 N. ¿Cuál es su aceleración?',
     ('32 m/s²', '2 m/s²', '4 m/s²'), 1,
     'Despeja la aceleración dividiendo la fuerza neta entre la masa. 8 / 4 = 2 m/s².'),
    ('ci-03', 'Durante el día una hoja iluminada puede realizar ambos procesos. '
     'De noche, sin luz, la planta sigue usando azúcares para obtener energía.',
     '¿Qué proceso permite a una planta obtener energía de los azúcares durante la noche?',
     ('Fotosíntesis', 'Evaporación', 'Respiración celular'), 2,
     'La respiración celular aprovecha la energía química de los azúcares y puede continuar sin luz.'),
    ('ci-04', 'En la sal común se atraen iones de sodio y de cloro. '
     'En el agua, los átomos de hidrógeno y oxígeno comparten electrones.',
     'Dos átomos comparten un par de electrones. ¿Qué enlace forman?',
     ('Covalente', 'Iónico', 'Metálico'), 0,
     'Compartir un par de electrones entre estos átomos caracteriza un enlace covalente.'),
]


class Command(BaseCommand):
    help = 'Previsualiza el banco. Con --aplicar crea borradores solo para temas sin microlecciones.'

    def add_arguments(self, parser):
        parser.add_argument('--aplicar', action='store_true')
        parser.add_argument('--publicar', action='store_true',
                            help='Con --aplicar, publica el contenido nuevo tras la revisión del docente.')

    @transaction.atomic
    def handle(self, *args, **options):
        publicar = options['publicar']
        if publicar and not options['aplicar']:
            raise CommandError('Para publicar contenido nuevo se requiere --aplicar --publicar.')
        temas = Tema.objects.filter(activo=True, codigo_tema__in=TOPICS)
        if options['aplicar']:
            temas = temas.select_for_update()
        por_codigo = {t.codigo_tema: t for t in temas.order_by('pk')}
        if not por_codigo:
            raise CommandError('No hay temas activos del catálogo inicial.')
        creadas = 0
        for codigo, ejemplo, pregunta, opciones, correcta, explicacion in BANCO:
            tema = por_codigo.get(codigo)
            if not tema or Microleccion.objects.filter(id_tema=tema).exists():
                self.stdout.write(f'{codigo} · Omitido')
                continue
            self.stdout.write(f'{codigo} · {tema.nombre}')
            if not options['aplicar']:
                self.stdout.write(f'{TOPICS[codigo][1]}\n{ejemplo}\n{pregunta}')
                self.stdout.write(' / '.join(opciones))
                self.stdout.write(f'Respuesta · {opciones[correcta]}\n{explicacion}\n')
                continue
            clase = Microleccion.objects.create(
                id_tema=tema, titulo=tema.nombre, orden_secuencia=1, publicada=publicar,
                contenido_explicacion=TOPICS[codigo][1] + '\n\n' + ejemplo,
            )
            ejercicio = Ejercicio.objects.create(
                id_microleccion=clase, enunciado=pregunta, tipo_ejercicio='OPCION_MULTIPLE',
                explicacion_retroalimentacion=explicacion, puntos_base=10, activo=publicar,
            )
            OpcionEjercicio.objects.bulk_create([
                OpcionEjercicio(id_ejercicio=ejercicio, codigo_opcion=letra,
                                texto_opcion=texto, es_correcta=i == correcta)
                for i, (letra, texto) in enumerate(zip('ABCDE', opciones))
            ])
            creadas += 1
        if options['aplicar']:
            estado = 'publicadas' if publicar else 'en borrador'
            self.stdout.write(f'Clases nuevas {estado} · {creadas}')
        else:
            self.stdout.write('Vista previa. No se ha escrito contenido.')
