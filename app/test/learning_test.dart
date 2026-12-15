import 'dart:convert';

import 'package:app/features/analogies/data/local_tutor.dart';
import 'package:app/features/analogies/domain/tutor.dart';
import 'package:app/features/analogies/presentation/tutor_session.dart';
import 'package:app/features/home/data/learning_api.dart';
import 'package:app/features/home/presentation/screens/home_screen.dart';
import 'package:app/features/home/presentation/screens/kadir_shell_screen.dart';
import 'package:app/features/home/presentation/screens/practice_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response jsonResponse(Object data) => http.Response.bytes(
  utf8.encode(jsonEncode(data)),
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  final topic = getKadirSyllabus(KadirAreaId.logicoMatematico).first;

  testWidgets(
    'RF06 filtra por área y nivel, abre la clase pendiente y conserva el avance',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final requests = <String>[];
      final enrollment = <String, dynamic>{
        'id_tema': 12,
        'resueltos': [101],
        'ejercicios_totales_tema': 2,
        'ejercicios_completados': 1,
        'completado': false,
        'porcentaje_avance': '50.00',
        'ultima_interaccion': '2026-12-01T10:00:00Z',
      };
      final api = LearningApi(
        baseUrl: 'https://example.org/api',
        accessToken: () => 'token',
        client: MockClient((req) async {
          final path = req.url.path.substring('/api/learning/'.length);
          requests.add(path);
          switch (path) {
            case 'progreso/':
              return jsonResponse({
                'temas': _catalog,
                'inscripciones': [
                  enrollment,
                  {'id_tema': 21, 'ultima_interaccion': '2026-12-02T10:00:00Z'},
                ],
                'analogias': [],
              });
            case 'inscripciones/':
              expect(jsonDecode(req.body)['id_tema'], 12);
              return jsonResponse(enrollment);
            case 'temas/12/microlecciones/':
              return jsonResponse([
                {
                  'id_microleccion': 41,
                  'titulo': 'Términos',
                  'ejercicios_ids': [101],
                },
                {
                  'id_microleccion': 42,
                  'titulo': 'Despejar la incógnita',
                  'ejercicios_ids': [102],
                },
              ]);
            case 'microlecciones/42/':
              return jsonResponse({
                'id_tema': 12,
                'titulo': 'Despejar la incógnita',
                'ejercicios': [
                  {
                    'id_ejercicio': 102,
                    'enunciado': 'Si x + 1 = 4, ¿cuánto vale x?',
                    'opciones': [
                      {'codigo_opcion': 'A', 'texto_opcion': 'Tres'},
                      {'codigo_opcion': 'B', 'texto_opcion': 'Dos'},
                    ],
                  },
                ],
              });
            case 'ejercicios/responder/':
              final body = jsonDecode(req.body) as Json;
              expect(body['id_ejercicio'], 102);
              enrollment.addAll({
                'resueltos': [101, 102],
                'ejercicios_completados': 2,
                'completado': true,
                'porcentaje_avance': '100.00',
                'ultima_interaccion': '2026-12-03T10:00:00Z',
              });
              return jsonResponse({
                ...body,
                'es_correcta': true,
                'inscripcion': enrollment,
              });
            default:
              fail('Solicitud inesperada a $path');
          }
        }),
      );
      Future<void> openApp() async {
        await t.pumpWidget(
          MaterialApp(home: KadirShellScreen(learningApi: api)),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
      }

      Future<void> tap(String text) async {
        final target = find.text(text).first;
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
      }

      KadirHomeScreen home() =>
          t.widget<KadirHomeScreen>(find.byType(KadirHomeScreen));
      await openApp();
      expect(home().lastTopicTitle, 'Fuerzas');
      home().onOpenModes!();
      await t.pumpAndSettle();
      await tap('Lógico Matemático');
      expect(find.text('Ecuaciones'), findsNWidgets(2));
      expect(find.text('Fuerzas'), findsNothing);
      expect(find.text('Proporciones'), findsOneWidget);
      expect(find.textContaining('1 de 2 ejercicios'), findsOneWidget);
      await tap('Nivel 2');
      expect(find.text('Proporciones'), findsNothing);
      expect(find.text('Triángulos'), findsNothing);
      expect(requests, ['progreso/']);
      await tap('Ecuaciones');
      expect(find.text('Despejar la incógnita'), findsOneWidget);
      expect(requests.last, 'microlecciones/42/');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Temario de aprendizaje'), findsOneWidget);
      expect(
        t
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Nivel 2'))
            .selected,
        isTrue,
      );
      await tap('Todos');
      await tap('Proporciones');
      expect(find.text('Practicar sin guardar'), findsOneWidget);
      expect(requests.where((p) => p == 'inscripciones/'), hasLength(1));
      await tap('Ecuaciones');
      await tap('A.  Tres');
      await tap('Temario');
      expect(find.textContaining('2 de 2 ejercicios'), findsOneWidget);
      expect(find.text('1/3 temas completados'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await openApp();
      expect(home().lastTopicTitle, 'Ecuaciones');
      home().onContinueLastTopic!();
      await t.pumpAndSettle();
      expect(find.textContaining('2 de 2 ejercicios'), findsOneWidget);
      expect(requests.where((p) => p == 'ejercicios/responder/'), hasLength(1));
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'RF06 adapta los niveles al catálogo con letra grande y sin clases disponibles',
    (t) async {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = LearningApi(
        accessToken: () => 'token',
        client: MockClient((_) async => fail('No hay clases publicadas')),
      );
      Widget screen(List<Json> topics) => MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.5)),
          child: child!,
        ),
        home: KadirPracticeScreen(
          area: topic.area,
          api: api,
          course: Course({
            'temas': topics,
            'inscripciones': [],
            'analogias': [],
          }),
        ),
      );
      await t.pumpWidget(screen(_catalog));
      await t.ensureVisible(find.text('Nivel 3'));
      await t.pumpAndSettle();
      await t.tap(find.text('Nivel 3'));
      await t.pumpAndSettle();
      expect(find.text('Ecuaciones'), findsNothing);
      expect(find.textContaining('Aún sin clases publicadas'), findsWidgets);
      expect(find.text('Estudiar microlecciones'), findsNothing);
      await t.pumpWidget(screen([_catalog[1]]));
      await t.pumpAndSettle();
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Estudiar microlecciones'), findsOneWidget);
      await t.pumpWidget(screen([]));
      await t.pumpAndSettle();
      expect(find.textContaining('Aún no hay temas'), findsOneWidget);
    },
  );

  test('Retoma la pregunta de la segunda clase sin copiar el chat', () async {
    const tutor = LocalTutor();
    final session = TutorSession(topic, tutor);
    await session.send('Desde cero');
    await session.send('Cocina');
    session.advance();
    session.advance();
    session.choose(session.question.correctIndex);
    final next = session.bookmark;
    expect(next['clase_actual'], 2);
    expect(next['pregunta_actual'], isNull);
    session.advance();
    session.advance();
    final mark = session.bookmark;
    expect(mark.containsKey('mensajes'), isFalse);
    final restored = TutorSession(topic, tutor);
    final request = StudyRequest(
      topic: topic,
      difficulty: 'Retomar',
      familiar: 'Cocina',
      focus: session.focus,
    );
    restored.restore(request, await tutor.createPlan(request), mark);
    expect(restored.solved, 1);
    expect(restored.stage, TutorStage.quiz);
    expect(restored.question.prompt, session.question.prompt);
    restored.choose(restored.question.correctIndex);
    expect(restored.bookmark['completado'], true);
    expect(restored.bookmark['pregunta_actual'], isNull);
  });

  test('No envía credenciales fuera de un destino seguro', () async {
    final api = LearningApi(
      baseUrl: 'http://example.org/api',
      accessToken: () => 'token',
      client: MockClient(
        (request) async => fail('No se debe contactar el servidor'),
      ),
    );
    await expectLater(api.course(), throwsA(isA<LearningError>()));
  });

  testWidgets('Un corte de red conserva el intento y el avance confirmado', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 810);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final attempts = <String>[];
    final initial = {
      'id_tema': 4,
      'resueltos': [],
      'ejercicios_totales_tema': 1,
      'ejercicios_completados': 0,
      'completado': false,
      'porcentaje_avance': '0.00',
    };
    final client = MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer token');
      switch (request.url.path) {
        case '/api/learning/progreso/':
          return jsonResponse({
            'temas': [
              {
                'codigo_tema': topic.id,
                'id_tema': 4,
                'nombre': topic.title,
                'area_curricular': topic.area.name,
                'total_microlecciones': 1,
                'nivel_dificultad': 1,
              },
            ],
            'inscripciones': [initial],
            'analogias': [],
          });
        case '/api/learning/inscripciones/':
          return jsonResponse(initial);
        case '/api/learning/temas/4/microlecciones/':
          return jsonResponse([
            {
              'id_microleccion': 7,
              'titulo': 'Partes',
              'ejercicios_ids': [9],
            },
          ]);
        case '/api/learning/microlecciones/7/':
          return jsonResponse({
            'id_tema': 4,
            'titulo': 'Partes',
            'contenido_explicacion': 'Dos partes iguales.',
            'ejercicios': [
              {
                'id_ejercicio': 9,
                'enunciado': 'Elige la mitad',
                'opciones': [
                  {'codigo_opcion': 'A', 'texto_opcion': '1/2'},
                  {'codigo_opcion': 'B', 'texto_opcion': '1/3'},
                ],
              },
            ],
          });
        case '/api/learning/ejercicios/responder/':
          final data = jsonDecode(request.body) as Json;
          expect(data['respuesta_enviada'], 'A');
          attempts.add(data['client_request_uuid'] as String);
          if (attempts.length == 1) throw http.ClientException('Corte');
          return jsonResponse({
            ...data,
            'es_correcta': true,
            'puntos_otorgados': 10,
            'retroalimentacion': 'Una de dos partes iguales.',
            'inscripcion': {
              ...initial,
              'resueltos': [9],
              'completado': true,
              'porcentaje_avance': '100.00',
              'ejercicios_completados': 1,
            },
          });
        default:
          fail('Ruta inesperada');
      }
    });
    final api = LearningApi(
      baseUrl: 'https://example.org/api',
      accessToken: () => 'token',
      client: client,
    );
    final course = await api.course();
    expect(course.lastCode, topic.id);
    final progress = <Json>[];
    await tester.pumpWidget(
      MaterialApp(
        home: KadirPracticeScreen(
          area: topic.area,
          paletteMode: KadirPaletteMode.orbita,
          course: course,
          api: api,
          onProgress: progress.add,
        ),
      ),
    );
    await tester.tap(find.text('Estudiar microlecciones'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('1/2'));
    await tester.pumpAndSettle();
    expect(progress.last['completado'], false);
    await tester.tap(find.text('Reintentar envío'));
    await tester.pumpAndSettle();
    expect(attempts.length, 2);
    expect(attempts[0], attempts[1]);
    expect(progress.last['completado'], true);
    expect(find.text('¡Correcto! +10 XP'), findsOneWidget);
    expect(find.text('Una de dos partes iguales.'), findsOneWidget);
  });
}

const _catalog = <Json>[
  {
    'id_tema': 11,
    'codigo_tema': 'lm-01',
    'nombre': 'Proporciones',
    'area_curricular': 'logicoMatematico',
    'nivel_dificultad': 1,
    'total_microlecciones': 0,
  },
  {
    'id_tema': 12,
    'codigo_tema': 'lm-02',
    'nombre': 'Ecuaciones',
    'area_curricular': 'logicoMatematico',
    'nivel_dificultad': 2,
    'total_microlecciones': 2,
  },
  {
    'id_tema': 13,
    'codigo_tema': 'geometria',
    'nombre': 'Triángulos',
    'area_curricular': 'logicoMatematico',
    'nivel_dificultad': 3,
    'total_microlecciones': 0,
  },
  {
    'id_tema': 21,
    'codigo_tema': 'fuerza',
    'nombre': 'Fuerzas',
    'area_curricular': 'ciencias',
    'nivel_dificultad': 2,
    'total_microlecciones': 1,
  },
];
