import 'dart:convert';

import 'package:app/features/analogies/data/local_tutor.dart';
import 'package:app/features/analogies/domain/tutor.dart';
import 'package:app/features/analogies/presentation/tutor_session.dart';
import 'package:app/features/home/data/learning_api.dart';
import 'package:app/features/home/presentation/screens/home_screen.dart';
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
