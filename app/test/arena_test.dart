import 'dart:convert';

import 'package:app/features/arena/data/arena_api.dart';
import 'package:app/features/arena/presentation/arena_controller.dart';
import 'package:app/features/arena/presentation/arena_screen.dart';
import 'package:app/features/home/presentation/screens/home_screen.dart';
import 'package:app/features/home/presentation/screens/kadir_shell_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response response(Object json, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(json)),
  status,
  headers: {'content-type': 'application/json'},
);

const lobby = {
  'zonas': [
    {'id_zona': 1, 'nombre_zona': 'Norte'},
  ],
  'nivel': 2,
  'temas': [
    {
      'id_tema': 7,
      'nombre': 'Fracciones',
      'area_curricular': 'logicoMatematico',
    },
  ],
};
const waiting = {
  'id_sesion': 11,
  'estado_sesion': 'EN_ESPERA',
  'id_tema': 7,
  'tema_nombre': 'Fracciones',
  'hora_servidor': '2026-12-01T00:00:00Z',
  'limite': '2026-12-01T00:00:30Z',
  'expira': '2026-12-01T00:01:30Z',
  'preguntas': [],
};
final game = {
  ...waiting,
  'estado_sesion': 'EN_CURSO',
  'mis_puntos': 0,
  'puntos_rival': 0,
  'rival': 'Ada',
  'total_preguntas': 1,
  'respondida': false,
  'preguntas': [
    {
      'id_sesion_pregunta': 55,
      'tiempo_maximo_seg': 30,
      'numero_orden': 1,
      'ejercicio': {
        'enunciado': '¿Cuánto es la mitad de 8?',
        'opciones': [
          {'codigo_opcion': 'A', 'texto_opcion': 'Cuatro'},
          {'codigo_opcion': 'B', 'texto_opcion': 'Seis'},
        ],
      },
    },
  ],
};
final result = {
  ...game,
  'estado_sesion': 'FINALIZADA',
  'mis_puntos': 12,
  'preguntas': [],
  'revision': [
    {
      'es_correcta': true,
      'puntos': 12,
      'elegida': 'Cuatro',
      'enunciado': '¿Cuánto es la mitad de 8?',
      'explicacion': 'Dos veces cuatro es ocho.',
    },
  ],
};

ArenaApi mockApi(Future<http.Response> Function(http.Request) send) => ArenaApi(
  base: 'https://example.org/api',
  token: () => 'sesion',
  client: MockClient(send),
);

Future<void> press(WidgetTester t, String label) async {
  final finder = find.text(label);
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'Arena abre desde inicio y permite regresar sin perder el temario',
    (t) async {
      await t.pumpWidget(const MaterialApp(home: KadirShellScreen()));
      final home = t.widget<KadirHomeScreen>(find.byType(KadirHomeScreen));
      await t.ensureVisible(find.text('Arena'));
      await t.pump();
      await t.tap(find.text('Arena'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 1300));
      await t.pumpAndSettle();
      expect(find.byType(ArenaScreen), findsOneWidget);
      await t.tap(find.byTooltip('Volver'));
      // El fondo del inicio se anima continuamente.
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(
        t.widget<KadirHomeScreen>(find.byType(KadirHomeScreen)).lastTopicTitle,
        home.lastTopicTitle,
      );
    },
  );

  for (final theme in KadirPaletteMode.values) {
    testWidgets('Selección, búsqueda y resultado en ${theme.name}', (t) async {
      t.view.physicalSize = const Size(354, 730);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      bool selected = false;
      bool finished = false;
      final api = mockApi((req) async {
        expect(req.headers['Authorization'], 'Bearer sesion');
        switch (req.url.path) {
          case '/api/arena/inicio/':
            return response({...lobby, 'id_zona': selected ? 1 : null});
          case '/api/arena/zonas/':
            expect(req.method, 'PUT');
            selected = true;
            return response({'id_zona': 1});
          case '/api/arena/emparejar/':
            expect(jsonDecode(req.body), {'id_tema': 7});
            return response(waiting, 201);
          case '/api/arena/sesiones/11/':
            return response(finished ? result : game);
          case '/api/arena/responder/':
            final data = jsonDecode(req.body);
            expect(data['respuesta_enviada'], 'A');
            expect(data['id_sesion_pregunta'], 55);
            expect(data.containsKey('tiempo_respuesta_ms'), false);
            finished = true;
            return response({'sesion': result}, 201);
          case '/api/arena/historial/':
            return response([result]);
          default:
            fail(req.url.path);
        }
      });
      await t.pumpWidget(
        MaterialApp(
          home: ArenaScreen(api: api, paletteMode: theme),
        ),
      );
      await t.pumpAndSettle();
      await press(t, 'Elige tu zona');
      await press(t, 'Norte');
      await press(t, 'Elige un tema');
      await press(t, 'Fracciones');
      await press(t, 'Buscar rival');
      expect(find.text('Buscando rival…'), findsOneWidget);
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.text('¿Cuánto es la mitad de 8?'), findsOneWidget);
      await press(t, 'A   Cuatro');
      expect(find.text('¡Ganaste!'), findsOneWidget);
      expect(find.text('Dos veces cuatro es ocho.'), findsOneWidget);
      await press(t, 'Volver a Arena');
      await press(t, 'Mis resultados');
      expect(find.textContaining('12 a 0'), findsOneWidget);
      await press(t, 'Fracciones');
      expect(find.text('Dos veces cuatro es ocho.'), findsOneWidget);
      await press(t, 'Volver a mis resultados');
      expect(find.textContaining('12 a 0'), findsOneWidget);
    });
  }
  testWidgets('Sin preguntas aprobadas mantiene visible la selección de zona', (
    t,
  ) async {
    final api = mockApi((_) async => response({...lobby, 'temas': []}));
    await t.pumpWidget(
      MaterialApp(
        home: ArenaScreen(api: api, paletteMode: KadirPaletteMode.aurora),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('revisadas y publicadas'), findsOneWidget);
    expect(find.text('Elige tu zona'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Buscar rival'),
          )
          .onPressed,
      isNull,
    );
  });

  test(
    'Un reenvío conserva la clave del intento y tolera un cierre tardío',
    () async {
      final keys = <String>[];
      final api = mockApi((req) async {
        if (req.url.path.endsWith('inicio/')) {
          return response({...lobby, 'sesion': game});
        }
        final data = jsonDecode(req.body);
        keys.add(data['client_request_uuid']);
        if (keys.length == 1) throw http.ClientException('corte');
        return response({'sesion': result}, 409);
      });
      final controller = ArenaController(api);
      addTearDown(controller.dispose);
      await controller.load();
      await controller.answer('A');
      expect(controller.error, isNotNull);
      await controller.answer('B');
      await controller.answer('A');
      expect(keys.length, 2);
      expect(keys[0], keys[1]);
      expect(controller.phase, 'FINALIZADA');
      expect(controller.pendingChoice, isNull);
    },
  );

  testWidgets(
    'El rival simulado requiere aceptación explícita y se identifica',
    (t) async {
      var accepted = false;
      final api = mockApi((req) async {
        if (req.url.path.endsWith('inicio/')) {
          return response({
            ...lobby,
            'sesion': {
              ...waiting,
              'puede_aceptar_bot': true,
              'hora_servidor': '2026-12-01T00:00:30Z',
            },
          });
        }
        expect(jsonDecode(req.body), {
          'id_tema': 7,
          'id_sesion': 11,
          'contra_bot': true,
        });
        accepted = true;
        return response({
          ...game,
          'es_oponente_simulado': true,
          'rival': 'Lumi',
        });
      });
      await t.pumpWidget(
        MaterialApp(
          home: ArenaScreen(api: api, paletteMode: KadirPaletteMode.orbita),
        ),
      );
      await t.pumpAndSettle();
      expect(accepted, isFalse);
      await press(t, 'Jugar contra el simulado');
      expect(accepted, isTrue);
      expect(find.text('Rival simulado'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  test('Una partida abierta se recupera al volver del segundo plano', () async {
    final api = mockApi((req) async {
      if (req.url.path.endsWith('inicio/')) {
        return response({...lobby, 'sesion': game});
      }
      return response(result);
    });
    final controller = ArenaController(api);
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.playing, isTrue);
    controller.pause();
    controller.resume();
    await Future<void>.delayed(Duration.zero);
    expect(controller.phase, 'FINALIZADA');
    expect(controller.room?['mis_puntos'], 12);
  });

  test('Una cancelación del servidor avisa y detiene el reloj', () async {
    final api = mockApi((req) async {
      if (req.url.path.endsWith('inicio/')) {
        return response({...lobby, 'sesion': game});
      }
      return response({...game, 'estado_sesion': 'CANCELADA'});
    });
    final controller = ArenaController(api);
    addTearDown(controller.dispose);
    await controller.load();
    await controller.refresh();
    expect(controller.active, isFalse);
    expect(controller.room, isNull);
    expect(controller.error, contains('ya no está disponible'));
  });

  test('No envía credenciales a un servidor HTTP público', () async {
    final api = ArenaApi(
      base: 'http://example.org/api',
      token: () => 'clave',
      client: MockClient((_) async => fail('No se debe enviar la solicitud')),
    );
    await expectLater(api.start(), throwsA(isA<ArenaError>()));
  });
}
