import 'dart:async';
import 'dart:convert';

import 'package:app/features/analogies/data/api_tutor.dart';
import 'package:app/features/analogies/data/local_tutor.dart';
import 'package:app/features/analogies/domain/tutor.dart';
import 'package:app/features/analogies/presentation/tutor_session.dart';
import 'package:app/features/home/presentation/screens/home_screen.dart';
import 'package:app/features/home/presentation/screens/kadir_shell_screen.dart';
import 'package:app/features/home/presentation/screens/practice_screen.dart';
import 'package:app/features/home/presentation/screens/progress_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final topic = getKadirSyllabus(KadirAreaId.logicoMatematico).first;

Map<String, dynamic> samplePlan({int correct = 0}) => {
  'plan_id': 'prueba',
  'referencia': 'Música',
  'resumen': 'Resumen',
  'regla': 'Regla',
  'clases': [
    {
      'titulo': 'Compases',
      'explicacion': 'Cuatro tiempos',
      'ejemplo': 'Un ritmo',
      'preguntas': [
        for (final n in [1, 2])
          {
            'enunciado': 'Pregunta $n',
            'opciones': ['Sí', 'No'],
            'correcta': correct,
            'pista': 'Cuenta los tiempos',
            'explicacion': 'Explicación $n',
          },
      ],
    },
  ],
};

void screenSize(WidgetTester t, Size size) {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

Future<void> tap(WidgetTester t, String label) async {
  final target = find.text(label).last;
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Saludar abre el chat y permite seguir eligiendo cómo empezar', (
    t,
  ) async {
    screenSize(t, const Size(320, 568));
    await t.pumpWidget(
      MaterialApp(home: KadirPracticeScreen(area: topic.area)),
    );
    await tap(t, 'Aprender con analogías');
    final field = find.byType(TextField);
    await t.enterText(field, 'hola');
    await t.pump();
    await t.tap(find.byTooltip('Enviar'));
    await t.pumpAndSettle();
    expect(find.text('hola'), findsOneWidget);
    expect(find.textContaining('¡Hola!').hitTestable(), findsOneWidget);
    expect(find.text('Fútbol'), findsNothing);
    await tap(t, 'Desde cero');
    await t.enterText(field, '¡HOLA, mano! 👋');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pumpAndSettle();
    expect(find.textContaining('¡Hola!'), findsNWidgets(2));
    await tap(t, 'Fútbol');
    expect(find.text('Tu plan de clases'), findsOneWidget);
  });

  test(
    'Un saludo no consume solicitudes ni altera el plan o la práctica',
    () async {
      final sent = <Map<String, dynamic>>[];
      final chat = TutorSession(
        topic,
        ApiTutor(
          endpoint: Uri.https('example.test', '/tutor/'),
          accessToken: () => 'prueba',
          client: MockClient((request) async {
            sent.add(
              jsonDecode(utf8.decode(request.bodyBytes))
                  as Map<String, dynamic>,
            );
            return http.Response.bytes(
              utf8.encode(jsonEncode(samplePlan())),
              200,
            );
          }),
        ),
      );
      await chat.send('Hola');
      expect(chat.stage, TutorStage.difficulty);
      await chat.send('Hola, quiero repasar fracciones');
      await chat.send('Buenos días');
      expect(chat.stage, TutorStage.familiar);
      expect(sent, isEmpty);
      await chat.send('Música');
      expect(sent.single['dificultad'], 'Hola, quiero repasar fracciones');
      expect(sent.single['referencia'], 'Música');
      expect(chat.focus, KadirStudyFocus.repasoRapido);
      chat.advance();
      await chat.send('Hola, Lumi. ¿Cómo estás?');
      expect(chat.messages.last.text, contains(chat.lesson.title));
      expect(chat.stage, TutorStage.lesson);
      chat.advance();
      chat.choose(0);
      final mark = chat.bookmark;
      await chat.send('¡Holaaa!');
      expect(chat.messages.last.student, isFalse);
      expect(chat.messages.last.text, startsWith('¡Hola!'));
      expect(chat.bookmark, mark);
      expect(chat.solved, 1);
      expect(sent, hasLength(1));
    },
  );

  test(
    'Los doce temas admiten cada referencia y terminan solo al acertar',
    () async {
      final ids = <String>{};
      for (final area in KadirAreaId.values) {
        for (final t in getKadirSyllabus(area)) {
          ids.add(t.id);
          for (final anchor in LocalTutor.references) {
            final chat = TutorSession(t, const LocalTutor());
            await chat.send('Desde cero');
            await chat.send(anchor);
            expect(chat.plan!.reference, anchor);
            expect(chat.plan!.lessons, hasLength(2));
            for (var n = 0; n < 2; n++) {
              chat.advance();
              expect(chat.stage, TutorStage.lesson);
              await chat.send('Otro ejemplo', kind: HelpKind.ejemplo);
              expect(chat.messages.last.text, chat.lesson.example);
              chat.advance();
              final q = chat.question;
              chat.choose((q.correctIndex + 1) % q.options.length);
              expect(chat.stage, TutorStage.quiz);
              expect(chat.solved, n);
              await chat.send('pista');
              expect(chat.messages.last.text, q.hint);
              chat.choose(q.correctIndex);
              expect(chat.solved, n + 1);
            }
            expect(chat.finished, isTrue);
            final saved = <KadirAnalogyRoute>[];
            chat.save(saved.add);
            chat.save(saved.add);
            expect(saved.single.formalDefinition, t.coreConcept);
            expect(saved.single.formulaOrRule, t.formulaOrRule);
            chat.restart();
            expect(chat.messages, isEmpty);
            expect(chat.stage, TutorStage.difficulty);
            expect(chat.solved, 0);
          }
        }
      }
      expect(ids, hasLength(12));
    },
  );

  test(
    'La guía pide una referencia disponible y acepta una respuesta escrita',
    () async {
      final chat = TutorSession(topic, const LocalTutor());
      await chat.send('  ');
      expect(chat.messages, isEmpty);
      await chat.send('Necesito repasar fracciones');
      await chat.send('Piano');
      expect(chat.stage, TutorStage.familiar);
      await chat.send('Juego Minecraft');
      expect(chat.focus, KadirStudyFocus.repasoRapido);
      expect(chat.plan!.reference, 'Videojuegos');
      await chat.send('sí');
      await chat.send('practicar');
      await chat.send('b');
      expect(chat.stage, TutorStage.reviewed);
      expect(chat.finished, isFalse);
    },
  );

  test(
    'La API reintenta sin duplicados y envía solo el contexto reciente',
    () async {
      final sent = <Map<String, dynamic>>[];
      final tokens = <String?>[];
      String token = 'uno';
      final api = ApiTutor(
        endpoint: Uri.https('example.test', '/tutor/'),
        accessToken: () => token,
        client: MockClient((request) async {
          final body = jsonDecode(
            utf8.decode(request.bodyBytes),
          ) as Map<String, dynamic>;
          sent.add(body);
          tokens.add(request.headers['Authorization']);
          if (sent.length == 1) return http.Response('', 503);
          final data = body['accion'] == 'plan'
              ? samplePlan()
              : {'respuesta': 'Pista sobre música'};
          return http.Response.bytes(utf8.encode(jsonEncode(data)), 200);
        }),
      );
      final chat = TutorSession(topic, api);
      await chat.send('Me cuesta simplificar');
      final loading = chat.send('Música');
      await chat.send('No duplicar');
      await loading;
      expect(chat.error, isNotNull);
      expect(chat.busy, isFalse);
      token = 'dos';
      await chat.retry();
      expect(chat.error, isNull);
      expect(chat.messages.where((m) => m.text == 'Música'), hasLength(1));
      expect(sent.first, sent[1]);
      expect(sent.first['tema_id'], topic.id);
      expect(sent.first['dificultad'], 'Me cuesta simplificar');
      expect(sent.first['referencia'], 'Música');
      expect(tokens, ['Bearer uno', 'Bearer dos']);
      chat.advance();
      chat.advance();
      chat.choose(0);
      expect(chat.stage, TutorStage.quiz);
      await chat.send('Dame una pista', kind: HelpKind.pista);
      expect(chat.messages.last.text, 'Cuenta los tiempos');
      await chat.send('Otro ejemplo', kind: HelpKind.ejemplo);
      expect(chat.messages.last.text, 'Un ritmo');
      expect(sent, hasLength(2));
      await chat.send('¿Por qué son cuatro tiempos?');
      expect(sent.last['accion'], 'consulta');
      expect(sent.last['plan_id'], 'prueba');
      expect(sent.last['clase'], 1);
      expect(sent.last['pregunta'], 2);
      expect(sent.last['contexto'], hasLength(4));
      expect(chat.messages.last.text, 'Pista sobre música');
      await chat.send('Sí');
      expect(chat.finished, isTrue);
    },
  );

  test(
    'Un plan inválido o la falta de sesión no abre un cuestionario',
    () async {
      expect(
        () => StudyPlan.fromJson(samplePlan(correct: 3)),
        throwsFormatException,
      );
      expect(
        () => StudyPlan.fromJson({
          'clases': [null],
        }),
        throwsFormatException,
      );
      final api = ApiTutor(
        endpoint: Uri.https('example.test', '/tutor/'),
        accessToken: () => null,
      );
      final chat = TutorSession(topic, api);
      await chat.send('Modo examen');
      await chat.send('Pintura');
      expect(chat.error, contains('Inicia sesión'));
      expect(chat.plan, isNull);
    },
  );

  testWidgets('Práctica y temario retoman el chat y registran un solo avance', (
    t,
  ) async {
    screenSize(t, const Size(360, 740));
    final completed = <String>[];
    final saved = <KadirAnalogyRoute>[];
    final sessions = <String, TutorSession>{};
    await t.pumpWidget(
      MaterialApp(
        home: KadirPracticeScreen(
          area: topic.area,
          paletteMode: KadirPaletteMode.orbita,
          tutorSessions: sessions,
          onTopicCompleted: completed.add,
          onSaveAccordion: saved.add,
        ),
      ),
    );
    await tap(t, 'Estudiar contenido directo');
    await tap(t, 'Volver al temario');
    expect(completed, isEmpty);
    await tap(t, 'Aprender con analogías');
    await t.enterText(find.byType(TextField), 'No entiendo los numeradores');
    await t.pump();
    await t.tap(find.byTooltip('Enviar'));
    await t.pumpAndSettle();
    await tap(t, 'Cocina');
    await tap(t, 'Empezar clase 1');
    await tap(t, 'Practicar');
    await tap(t, 'Dame una pista');
    await tap(t, 'Lo que falta');
    expect(completed, isEmpty);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Retomar analogías'), findsOneWidget);
    await tap(t, 'Estudiar contenido directo');
    await tap(t, 'Aprender con analogías');
    expect(sessions[topic.id]!.stage, TutorStage.quiz);
    await tap(t, 'El total de partes');
    await tap(t, 'Empezar clase 2');
    await tap(t, 'Practicar');
    await tap(t, '2/3');
    expect(completed, [topic.id]);
    await tap(t, 'Guardar acordeón');
    expect(saved.single.universe, 'Cocina');
    await tap(t, 'Volver al temario');
    await tap(t, 'Retomar analogías');
    expect(find.text('Acordeón guardado en Progreso'), findsOneWidget);
    await t.tap(find.byTooltip('Opciones del chat'));
    await t.pumpAndSettle();
    await tap(t, 'Reiniciar conversación');
    await tap(t, 'Reiniciar');
    expect(find.text('Desde cero'), findsOneWidget);
    expect(completed, [topic.id]);
  });

  testWidgets(
    'La clase sigue visible al girar el celular con el teclado abierto',
    (t) async {
      screenSize(t, const Size(320, 568));
      addTearDown(t.view.resetViewInsets);
      await t.pumpWidget(
        MaterialApp(home: KadirPracticeScreen(area: topic.area)),
      );
      await tap(t, 'Aprender con analogías');
      await tap(t, 'Desde cero');
      await tap(t, 'Fútbol');
      await tap(t, 'Empezar clase 1');
      await tap(t, 'Practicar');
      final field = find.byType(TextField);
      await t.enterText(
        field,
        '¿Por qué se agrupan los penales de dos en dos?',
      );
      t.view.physicalSize = const Size(640, 360);
      t.view.viewInsets = const FakeViewPadding(bottom: 220);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(
        t.getBottomRight(find.byTooltip('Enviar')).dy,
        lessThanOrEqualTo(140),
      );
      await t.testTextInput.receiveAction(TextInputAction.send);
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(find.text('El total de partes'), findsOneWidget);
    },
  );

  testWidgets('El plan pendiente se retoma, expira y se puede reintentar', (
    t,
  ) async {
    screenSize(t, const Size(320, 568));
    final latePlan = Completer<http.Response>();
    var sent = 0;
    final api = ApiTutor(
      endpoint: Uri.https('example.test', '/tutor/'),
      accessToken: () => 'prueba',
      client: MockClient((_) async {
        sent++;
        if (sent == 1) return latePlan.future;
        return http.Response.bytes(utf8.encode(jsonEncode(samplePlan())), 200);
      }),
    );
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.8)),
          child: child!,
        ),
        home: KadirPracticeScreen(
          area: topic.area,
          analogyTutor: api,
          initialUniverse: 'Música',
        ),
      ),
    );
    await tap(t, 'Aprender con analogías');
    await tap(t, 'Modo examen');
    await t.ensureVisible(find.text('Música'));
    await t.tap(find.text('Música'));
    await t.pump();
    expect(find.text('Preparando el plan…'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Retomar analogías'));
    await t.tap(find.text('Retomar analogías'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Preparando el plan…'), findsOneWidget);
    await t.pump(const Duration(seconds: 31));
    await t.pumpAndSettle();
    await tap(t, 'Reintentar');
    expect(sent, 2);
    latePlan.complete(http.Response('', 503));
    await t.pumpAndSettle();
    expect(find.text('Tu plan de clases'), findsOneWidget);
    expect(find.text('Reintentar'), findsNothing);
  });

  testWidgets(
    'Progreso permite abrir un acordeón largo en una pantalla pequeña',
    (t) async {
      screenSize(t, const Size(320, 568));
      final summary = List.filled(5, topic.coreConcept).join(' ');
      final item = KadirSavedAccordion(
        id: topic.id,
        area: topic.area,
        topic: topic.title,
        universe: 'La historia de la música latinoamericana del siglo veinte',
        formalDefinition: summary,
        formulaOrRule: topic.formulaOrRule,
      );
      await t.pumpWidget(
        MaterialApp(home: KadirProgressScreen(savedAccordions: [item])),
      );
      expect(find.text('0%'), findsNWidgets(3));
      await tap(t, 'Acordeones (1)');
      await tap(t, topic.title);
      await t.ensureVisible(find.text(item.formulaOrRule).last);
      await t.pumpAndSettle();
      expect(find.text(summary), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'El avance por área coincide con los temas resueltos y no se duplican los puntos',
    (t) async {
      screenSize(t, const Size(412, 915));
      await t.pumpWidget(const MaterialApp(home: KadirShellScreen()));
      final home = t.widget<KadirHomeScreen>(find.byType(KadirHomeScreen));
      home.onContinueLastTopic!();
      await t.pumpAndSettle();
      await tap(t, 'Aprender con analogías');
      await tap(t, 'Desde cero');
      await tap(t, 'Cocina');
      await tap(t, 'Empezar clase 1');
      await tap(t, 'Practicar');
      await tap(t, 'El total de partes');
      await tap(t, 'Empezar clase 2');
      await tap(t, 'Practicar');
      await tap(t, '2/3');
      await tap(t, 'Guardar acordeón');
      await tap(t, 'Volver al temario');
      await tap(t, 'Estudiar contenido directo');
      await tap(t, '2/3');
      await tap(t, 'Volver al temario');
      await tap(t, '1 día');
      final progress = t.widget<KadirProgressScreen>(
        find.byType(KadirProgressScreen),
      );
      expect(progress.currentXp, 50);
      expect(progress.savedAccordions.single.topic, topic.title);
      expect(progress.areaProgress[topic.area], 25);
      expect(progress.areaProgress[KadirAreaId.ciencias], 0);
      expect(progress.areaProgress[KadirAreaId.comprensionLectora], 0);
    },
  );

  testWidgets('Inicio retoma el tema elegido y mantiene separados los chats', (
    t,
  ) async {
    screenSize(t, const Size(412, 915));
    final other = getKadirSyllabus(topic.area)[1];
    await t.pumpWidget(const MaterialApp(home: KadirShellScreen()));
    await t.tap(find.text('Continuar con'));
    await t.pumpAndSettle();
    await tap(t, 'Aprender con analogías');
    await tap(t, 'Desde cero');
    await tap(t, 'Cocina');
    await t.tap(find.byTooltip('Opciones del chat'));
    await t.pumpAndSettle();
    await tap(t, 'Cambiar tema');
    await tap(t, other.title);
    await tap(t, 'Aprender con analogías');
    await tap(t, 'Repaso rápido');
    await tap(t, 'Fútbol');
    await tap(t, 'Empezar clase 1');
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Volver al Inicio'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(
      t.widget<KadirHomeScreen>(find.byType(KadirHomeScreen)).lastTopicTitle,
      other.title,
    );
    await t.tap(find.text('Continuar con'));
    await t.pumpAndSettle();
    await tap(t, 'Retomar analogías');
    expect(find.text('Practicar'), findsOneWidget);
    expect(find.text('Fútbol'), findsOneWidget);
    expect(find.text('Cocina'), findsNothing);
    await t.pageBack();
    await t.pumpAndSettle();
    await tap(t, topic.title);
    await tap(t, 'Retomar analogías');
    expect(find.text('Cocina'), findsOneWidget);
    expect(find.text('Empezar clase 1'), findsOneWidget);
  });

  test(
    'Un fallo al consultar conserva la pregunta y la opción de reintentar',
    () async {
      var requests = 0;
      final chat = TutorSession(
        topic,
        ApiTutor(
          endpoint: Uri.https('example.test', '/tutor/'),
          accessToken: () => 'prueba',
          client: MockClient((_) async {
            requests++;
            return switch (requests) {
              1 => http.Response.bytes(
                utf8.encode(jsonEncode(samplePlan())),
                200,
              ),
              2 => http.Response('{"respuesta":""}', 200),
              3 => http.Response('', 401),
              _ => http.Response(
                '{"respuesta":"Vuelve a contar los tiempos."}',
                200,
              ),
            };
          }),
        ),
      );
      await chat.send('Desde cero');
      await chat.send('Música');
      chat.advance();
      chat.advance();
      chat.choose(0);
      await chat.send('¿Puedes explicarlo con un compás?');
      expect(chat.error, contains('incompleta'));
      await chat.retry();
      expect(chat.error, contains('sesión'));
      await chat.retry();
      expect(chat.error, isNull);
      expect(chat.stage, TutorStage.quiz);
      expect(chat.questionIndex, 1);
      expect(chat.solved, 1);
      expect(
        chat.messages.where((m) => m.text.contains('compás')),
        hasLength(1),
      );
      expect(chat.messages.last.text, 'Vuelve a contar los tiempos.');
    },
  );

  for (final mode in KadirPaletteMode.values) {
    testWidgets('Analogías en ${mode.name} y cambio de tamaño', (t) async {
      screenSize(t, const Size(320, 568));
      await t.pumpWidget(
        MaterialApp(
          home: KadirPracticeScreen(
            area: KadirAreaId.ciencias,
            paletteMode: mode,
          ),
        ),
      );
      await tap(t, 'Aprender con analogías');
      await tap(t, 'Desde cero');
      await tap(t, 'Fútbol');
      await tap(t, 'Empezar clase 1');
      t.view.physicalSize = const Size(1024, 768);
      await t.pumpAndSettle();
      await tap(t, 'Ver plan');
      expect(find.text('Tu plan de clases'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
