import 'dart:async';
import 'dart:convert';

import 'package:app/features/analogies/data/api_tutor.dart';
import 'package:app/features/analogies/data/local_tutor.dart';
import 'package:app/features/analogies/domain/tutor.dart';
import 'package:app/features/analogies/presentation/tutor_session.dart';
import 'package:app/features/auth/data/auth_service.dart';
import 'package:app/features/games/data/game_search.dart';
import 'package:app/features/games/domain/game.dart';
import 'package:app/features/games/presentation/game_picker.dart';
import 'package:app/features/home/presentation/screens/home_screen.dart';
import 'package:app/features/home/presentation/screens/practice_screen.dart';
import 'package:app/features/home/presentation/screens/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'analogy_tutor_test.dart' show samplePlan, screenSize, tap, topic;

Future<void> openPicker(
  WidgetTester t,
  GameSearch search,
  ValueChanged<GameChoice?> onPick,
) async {
  screenSize(t, const Size(360, 700));
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => onPick(
              await showGamePicker(
                context,
                KadirPalette.fromMode(KadirPaletteMode.aurora),
                search: search,
              ),
            ),
            child: const Text('Abrir'),
          ),
        ),
      ),
    ),
  );
  await tap(t, 'Abrir');
}

void main() {
  test(
    'El tutor rechaza otro ID y conserva el confirmado al guardar',
    () async {
      const game = GameChoice('DOOM', year: 2016, rawgId: 43);
      var responseId = 42;
      final api = ApiTutor(
        endpoint: Uri.parse('https://example.org/api/learning/tutor/'),
        accessToken: () => 'login-test',
        client: MockClient((request) async {
          final data = jsonDecode(utf8.decode(request.bodyBytes));
          expect(data['videojuego_id'], 43);
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                ...samplePlan(),
                'referencia': game.label,
                'videojuego_id': responseId,
              }),
            ),
            200,
          );
        }),
      );
      final session = TutorSession(topic, api);
      await session.send('Fracciones');
      await session.send(game.label, game: game);
      expect(session.error, contains('otro juego'));
      expect(session.plan, isNull);
      responseId = 43;
      await session.retry();
      expect(session.plan!.reference, game.label);
      session.advance();
      session.advance();
      session.choose(0);
      session.choose(0);
      final saved = <KadirAnalogyRoute>[];
      session.save(saved.add);
      expect(saved.single.rawgId, game.rawgId);
      expect(saved.single.universe, game.label);
    },
  );

  testWidgets('El selector sigue visible al girar con teclado abierto', (
    t,
  ) async {
    await openPicker(
      t,
      (query) async => const [GameChoice('DOOM', rawgId: 42)],
      (_) {},
    );
    addTearDown(t.view.resetViewInsets);
    await t.enterText(find.byType(TextField), 'doom');
    t.view.physicalSize = const Size(640, 360);
    t.view.viewInsets = const FakeViewPadding(bottom: 220);
    await t.pump(const Duration(milliseconds: 410));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('DOOM'), findsOneWidget);
    expect(t.getTopLeft(find.text('DOOM')).dy, lessThan(140));
  });

  test('Tildes, siglas y números romanos conservan la entrega', () {
    expect(gameQuery('  POKe\u0301MON  go '), 'Pokémon GO');
    expect(gameQuery('g.t.a. 5'), 'Grand Theft Auto V');
    expect(gameQuery('GTA V'), 'Grand Theft Auto V');
    expect(gameQuery('grand theft auto 4'), 'Grand Theft Auto IV');
    expect(gameQuery('GTA'), 'Grand Theft Auto');
    expect(gameQuery('l4d2'), 'Left 4 Dead 2');
    expect(gameQuery('left4dead'), 'Left 4 Dead');
    expect(gameSuggestions('Minecrfat', []).first.name, 'Minecraft');
    expect(gameSuggestions('left 4 dead 3', []), isEmpty);
    expect(gameQuery('  Mi  juego - edición 3 '), 'Mi juego - edición 3');
    expect(normalizeGameTitle('ドラゴン 2'), 'ドラゴン2');
  });

  test('Se eliminan duplicados por ID, sin fusionar juegos ni eligiendo por popularidad', () {
    const first = GameChoice('DOOM', year: 1993, rawgId: 42);
    const second = GameChoice('DOOM', year: 2016, rawgId: 43);
    const sequel = GameChoice('DOOM II', rawgId: 44);
    expect(gameSuggestions('Doom', [sequel, first, first, second]), [
      first,
      second,
      sequel,
    ]);
    expect(gameSuggestions('Doom 2016', [first, second]).first, second);
    expect(gameSuggestions('Doom 2', [first, sequel]).first, sequel);
    expect(
      gameSuggestions('GTA V', [
        const GameChoice('Grand Theft Auto V', rawgId: 7),
      ]),
      hasLength(1),
    );
  });

  test(
    'El buscador usa JWT con Django y el tutor conserva el ID y el año',
    () async {
      final oldToken = AuthService.accessToken;
      addTearDown(() => AuthService.accessToken = oldToken);
      AuthService.accessToken = 'login-test';
      expect(
        configuredGameSearch(tutorUrl: 'http://example.org/tutor/'),
        isNull,
      );
      final search = configuredGameSearch(
        tutorUrl: 'http://10.0.2.2:8000/api/learning/tutor/',
        client: MockClient((request) async {
          expect(request.url.path, '/api/learning/videojuegos/');
          expect(request.url.queryParameters, {'q': 'Pokémon GO'});
          expect(request.headers['Authorization'], 'Bearer login-test');
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'resultados': [
                  {
                    'id': 7,
                    'nombre': 'Pokémon GO',
                    'anio': 2016,
                    'plataformas': ['Android'],
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );
      final game = (await search!('Pokémon GO')).single;
      expect(game.platforms, ['Android']);
      final request = StudyRequest(
        topic: topic,
        focus: KadirStudyFocus.desdeCero,
        difficulty: 'Ejemplo',
        familiar: game.label,
        game: game,
      );
      expect(request.toJson()['videojuego_id'], 7);
      expect(request.toJson()['referencia'], 'Pokémon GO (2016)');
    },
  );

  testWidgets(
    'Una respuesta tardía no cambia la búsqueda ni confirma una edición',
    (t) async {
      final pending = Completer<List<GameChoice>>();
      final calls = <String>[];
      GameChoice? picked;
      await openPicker(t, (query) async {
        calls.add(query);
        if (query == 'Mine') return await pending.future;
        return const [
          GameChoice('DOOM', year: 1993, rawgId: 42, platforms: ['PC']),
          GameChoice(
            'DOOM',
            year: 2016,
            rawgId: 43,
            platforms: ['PlayStation 4'],
          ),
        ];
      }, (game) => picked = game);
      final field = find.byType(TextField);
      await t.enterText(field, 'Mi');
      await t.pump(const Duration(milliseconds: 100));
      await t.enterText(field, 'Mine');
      await t.pump(const Duration(milliseconds: 410));
      await t.enterText(field, 'Doom');
      await t.pump(const Duration(milliseconds: 410));
      await t.pumpAndSettle();
      pending.complete([const GameChoice('Minecraft', rawgId: 1)]);
      await t.pumpAndSettle();
      expect(calls, ['Mine', 'Doom']);
      expect(find.text('Minecraft'), findsNothing);
      expect(find.text('PC'), findsOneWidget);
      expect(find.text('Datos de RAWG ↗'), findsOneWidget);
      await tap(t, 'DOOM (1993)');
      expect(picked, isNull);
      await tap(t, 'Volver a buscar');
      await tap(t, 'DOOM (2016)');
      expect(picked, isNull);
      await tap(t, 'Usar este juego');
      expect(picked!.rawgId, 43);
      expect(picked!.label, 'DOOM (2016)');
    },
  );

  testWidgets(
    'Un fallo de red permite elegir el título manual sin renombrarlo',
    (t) async {
      GameChoice? picked;
      await openPicker(
        t,
        (query) async => throw TimeoutException('offline'),
        (game) => picked = game,
      );
      await t.enterText(find.byType(TextField), '  Mi Juego: Élite  III  ');
      await t.pump(const Duration(milliseconds: 410));
      await t.pumpAndSettle();
      expect(find.textContaining('No se pudo consultar'), findsOneWidget);
      await tap(t, 'Usar el texto que escribí');
      await tap(t, 'Usar este juego');
      expect(picked!.label, 'Mi Juego: Élite III');
      expect(picked!.rawgId, isNull);
    },
  );

  testWidgets(
    'En el chat cancelar conserva el texto y confirmar conserva la entrega',
    (t) async {
      screenSize(t, const Size(360, 740));
      final sessions = <String, TutorSession>{};
      await t.pumpWidget(
        MaterialApp(
          home: KadirPracticeScreen(area: topic.area, tutorSessions: sessions),
        ),
      );
      await tap(t, 'Aprender con analogías');
      await t.enterText(find.byType(TextField), 'Fracciones');
      await t.pump();
      await t.tap(find.byTooltip('Enviar'));
      await t.pumpAndSettle();
      expect(sessions.values.single.stage, TutorStage.familiar);
      await t.enterText(find.byType(TextField), 'l4d2');
      await t.pump();
      await t.tap(find.byTooltip('Enviar'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Cerrar'));
      await t.pumpAndSettle();
      expect(sessions.values.single.plan, isNull);
      expect(find.text('l4d2'), findsOneWidget);
      await t.tap(find.byTooltip('Enviar'));
      await t.pumpAndSettle();
      await tap(t, 'Left 4 Dead 2');
      await tap(t, 'Usar este juego');
      expect(sessions.values.single.plan!.reference, 'Left 4 Dead 2');
    },
  );

  testWidgets(
    'El perfil admite títulos largos y la guía local respeta su nombre',
    (t) async {
      screenSize(t, const Size(340, 700));
      GameChoice? chosen;
      await t.pumpWidget(
        MaterialApp(
          home: KadirProfileScreen(onChangeGame: (game) => chosen = game),
        ),
      );
      await tap(t, 'Buscar videojuego');
      const name =
          'Cocina y fútbol en el espacio: edición especial de aniversario';
      await t.enterText(find.byType(TextField), name);
      await t.pumpAndSettle();
      await tap(t, 'Usar el texto que escribí');
      await tap(t, 'Usar este juego');
      expect(chosen!.name, name);
      expect(find.text(name), findsOneWidget);
      final chat = TutorSession(topic, const LocalTutor());
      await chat.send('repaso');
      await chat.send(name, game: chosen);
      expect(chat.plan!.reference, name);
      expect(chat.messages.last.text, contains('generales de videojuegos'));
      expect(t.takeException(), isNull);
    },
  );
}
