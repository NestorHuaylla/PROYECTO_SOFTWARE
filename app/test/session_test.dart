import 'dart:async';
import 'dart:convert';

import 'package:app/features/auth/data/auth_service.dart';
import 'package:app/features/auth/presentation/screen/register_screen.dart';
import 'package:app/features/home/data/learning_api.dart';
import 'package:app/features/home/presentation/screens/kadir_shell_screen.dart';
import 'package:app/features/home/presentation/screens/profile_screen.dart';
import 'package:app/features/welcome/presentation/screens/welcome_screen.dart';
import 'package:app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late Map<String, String> disk;
  void reboot() {
    AuthService.currentUser = null;
    AuthService.accessToken = null;
    AuthService.refreshToken = null;
  }

  setUp(() {
    reboot();
    disk = {};
    FlutterSecureStorage.setMockInitialValues(disk);
  });

  const user = {'alias': 'Luna', 'identificador': '@luna'};
  http.Response session(int code) => http.Response(
    jsonEncode({
      'usuario': user,
      'tokens': {'access': 'acceso', 'refresh': 'renovacion'},
    }),
    code,
  );
  Future<void> login() async {
    final ok = await http.runWithClient(
      () => AuthService().login('luna', 'solo-para-login'),
      () => MockClient((_) async => session(200)),
    );
    expect(ok, isTrue);
  }

  test('Primera apertura, login, reinicio y logout sin conexión', () async {
    expect(await AuthService.restore(), SessionStatus.signedOut);
    await login();
    final stored = jsonDecode(disk.values.single) as Map;
    expect(stored.keys, unorderedEquals(['refresh', 'renovacion_id']));
    expect(stored['refresh'], 'renovacion');
    reboot();
    final restored = await AuthService.restore(
      client: MockClient((req) async {
        expect(req.url.path, '/api/auth/refresh/');
        expect(req.followRedirects, isFalse);
        expect(jsonDecode(req.body), stored);
        return http.Response('{"access":"nuevo","refresh":"rotado"}', 200);
      }),
    );
    expect(restored, SessionStatus.signedIn);
    expect(AuthService.accessToken, 'nuevo');
    expect(jsonDecode(disk.values.single)['refresh'], 'rotado');
    expect(
      await AuthService.logout(
        client: MockClient((req) async {
          expect(jsonDecode(req.body), {'refresh': 'rotado'});
          throw http.ClientException('sin red');
        }),
      ),
      isFalse,
    );
    expect(disk, isEmpty);
    reboot();
    expect(await AuthService.restore(), SessionStatus.signedOut);
  });

  test(
    'El registro guarda la sesión y admite el servidor sin rotación',
    () async {
      final id = await http.runWithClient(
        () => AuthService().register('@luna', 'Luna', 'password'),
        () => MockClient((_) async => session(201)),
      );
      expect(id, '@luna');
      final saved = disk.values.single;
      reboot();
      final result = await AuthService.restore(
        client: MockClient(
          (_) async => http.Response('{"access":"nuevo"}', 200),
        ),
      );
      expect(result, SessionStatus.signedIn);
      expect(disk.values.single, saved);
      expect(AuthService.refreshToken, 'renovacion');
    },
  );

  test(
    'Un fallo temporal permite reintentar y una revocación sí limpia la sesión',
    () async {
      await login();
      reboot();
      final saved = disk.values.single;
      for (final code in [503, 429, 200]) {
        expect(
          await AuthService.restore(
            client: MockClient((_) async => http.Response('{}', code)),
          ),
          SessionStatus.retry,
        );
        expect(disk.values.single, saved);
        expect(AuthService.accessToken, isNull);
      }
      expect(
        await AuthService.restore(
          client: MockClient((_) async => http.Response('{}', 401)),
        ),
        SessionStatus.signedOut,
      );
      expect(disk, isEmpty);
      expect(AuthService.refreshToken, isNull);
    },
  );

  test(
    'Perfil y temario comparten una renovación y repiten solo el 401',
    () async {
      await login();
      final before = AuthService.generation;
      var renewals = 0;
      final writes = <String>[];
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/auth/refresh/')) {
          renewals++;
          await Future<void>.delayed(Duration.zero);
          return http.Response('{"access":"nuevo","refresh":"rotado"}', 200);
        }
        if (req.method == 'POST') writes.add(req.body);
        if (req.headers['Authorization'] == 'Bearer acceso') {
          return http.Response('', 401);
        }
        expect(req.headers['Authorization'], 'Bearer nuevo');
        return http.Response(jsonEncode(user), 200);
      });
      final api = LearningApi(
        accessToken: () => AuthService.accessToken,
        client: client,
      );
      await Future.wait([AuthService().fetchMe(client: client), api.enroll(7)]);
      expect(AuthService.generation, before);
      expect(renewals, 1);
      expect(writes, ['{"id_tema":7}', '{"id_tema":7}']);
      expect(AuthService.currentUser, user);
      expect(AuthService.accessToken, 'nuevo');
    },
  );

  test(
    'Un 403 del recurso no cierra la sesión ni repite la petición',
    () async {
      await login();
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        return http.Response('', 403);
      });
      expect(await AuthService().fetchMe(client: client), isNull);
      expect(calls, 1);
      expect(AuthService.refreshToken, 'renovacion');
      expect(disk, isNotEmpty);
    },
  );

  test(
    'Una renovación tardía no recupera la cuenta después de salir',
    () async {
      await login();
      final started = Completer<void>();
      final pending = Completer<http.Response>();
      final request = AuthService().fetchMe(
        client: MockClient((req) async {
          if (req.url.path.endsWith('/auth/refresh/')) {
            started.complete();
            return pending.future;
          }
          return http.Response('', 401);
        }),
      );
      await started.future;
      await AuthService.logout(
        client: MockClient((_) async => http.Response('', 204)),
      );
      pending.complete(
        http.Response('{"access":"viejo","refresh":"invalido"}', 200),
      );
      expect(await request, isNull);
      expect(AuthService.accessToken, isNull);
      expect(disk, isEmpty);
    },
  );

  testWidgets(
    'Al volver a abrir, reintentar tras un corte lleva directamente al inicio',
    (t) async {
      await login();
      reboot();
      var online = false;
      await http.runWithClient(
        () async {
          await t.pumpWidget(const KadirApp());
          for (var i = 0; i < 10; i++) {
            await t.pump(const Duration(milliseconds: 500));
          }
          expect(find.text('Reintentar'), findsOneWidget);
          expect(find.byType(WelcomeScreen), findsNothing);
          online = true;
          await t.tap(find.text('Reintentar'));
          await t.pump();
          await t.pump(const Duration(milliseconds: 500));
          await t.pump(const Duration(milliseconds: 500));
          expect(find.byType(KadirShellScreen), findsOneWidget);
          expect(find.byType(WelcomeScreen), findsNothing);
          expect(AuthService.currentUser, user);
          await t.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          if (!online) throw http.ClientException('corte');
          return switch (request.url.path) {
            '/api/auth/refresh/' => http.Response('{"access":"nuevo"}', 200),
            '/api/users/me/' => http.Response(jsonEncode(user), 200),
            _ => http.Response(
              '{"temas":[],"inscripciones":[],"analogias":[]}',
              200,
            ),
          };
        }),
      );
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test(
    'Un registro local ilegible no da acceso ni impide un login nuevo',
    () async {
      await login();
      reboot();
      disk[disk.keys.single] = '{';
      expect(await AuthService.restore(), SessionStatus.signedOut);
      expect(disk, isEmpty);
      await login();
      expect(AuthService.currentUser, user);
    },
  );

  testWidgets(
    'Crear cuenta entra sin otro login y cerrar desde perfil evita el reingreso',
    (t) async {
      var logins = 0;
      var logouts = 0;
      await http.runWithClient(
        () async {
          await t.pumpWidget(const MaterialApp(home: RegisterScreen()));
          await t.pump(const Duration(seconds: 1));
          await t.enterText(find.byType(TextField).first, 'Luna');
          await t.enterText(find.byType(TextField).last, 'ejemplo-local');
          final submit = find.text('CREAR CUENTA');
          await t.ensureVisible(submit);
          await t.pump();
          await t.tap(submit);
          await t.pump();
          await t.pump(const Duration(seconds: 1));
          await t.pump(const Duration(milliseconds: 500));
          expect(find.byType(KadirShellScreen), findsOneWidget);
          expect(logins, 0);
          expect(disk, isNotEmpty);
          await t.tap(find.text('L').first);
          await t.pump();
          await t.pump(const Duration(milliseconds: 500));
          final exit = find.text('Cerrar sesión');
          await t.ensureVisible(exit);
          await t.pump();
          await t.tap(exit);
          await t.pump();
          await t.pump(const Duration(milliseconds: 500));
          expect(logouts, 1);
          expect(disk, isEmpty);
          expect(find.byType(WelcomeScreen), findsOneWidget);
          await t.pumpWidget(const SizedBox.shrink());
          reboot();
          await t.pumpWidget(const KadirApp());
          for (var i = 0; i < 10; i++) {
            await t.pump(const Duration(milliseconds: 500));
          }
          expect(find.byType(WelcomeScreen), findsOneWidget);
          expect(find.byType(KadirShellScreen), findsNothing);
          await t.pumpWidget(const SizedBox.shrink());
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/login/')) logins++;
          if (request.url.path.endsWith('/logout/')) logouts++;
          return switch (request.url.path) {
            '/api/auth/register/' => session(201),
            '/api/auth/logout/' => http.Response('', 204),
            '/api/users/me/' => http.Response(jsonEncode(user), 200),
            _ => http.Response(
              '{"temas":[],"inscripciones":[],"analogias":[]}',
              200,
            ),
          };
        }),
      );
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );

  test(
    'Cerrar solicita la revocación y limpia el perfil sin esperar la red',
    () async {
      AuthService.currentUser = {'alias': 'Luna'};
      AuthService.accessToken = 'acceso';
      AuthService.refreshToken = 'renovacion';
      final pending = AuthService.logout(
        client: MockClient((request) async {
          expect(request.url.scheme, 'https');
          expect(request.url.path, '/api/auth/logout/');
          expect(request.followRedirects, isFalse);
          expect(jsonDecode(request.body), {'refresh': 'renovacion'});
          return http.Response('', 204);
        }),
      );
      expect(AuthService.currentUser, isNull);
      expect(AuthService.refreshToken, isNull);
      expect(AuthService.accessToken, isNull);
      expect(await pending, isTrue);
    },
  );

  test('Una desconexión no conserva las credenciales locales', () async {
    AuthService.accessToken = 'acceso';
    final confirmed = await AuthService.logout(
      client: MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer acceso');
        throw http.ClientException('corte');
      }),
    );
    expect(confirmed, isFalse);
    expect(AuthService.accessToken, isNull);
  });

  testWidgets(
    'Perfil presenta los puntos y la zona junto al nivel y la racha',
    (t) async {
      t.view.physicalSize = const Size(340, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        const MaterialApp(
          home: KadirProfileScreen(
            userAlias: 'Luna',
            totalPoints: 470,
            zoneName: 'Norte',
            userLevel: 2,
            streakDays: 5,
          ),
        ),
      );
      expect(find.text('470 XP'), findsOneWidget);
      expect(find.text('Zona · Norte'), findsOneWidget);
      expect(find.text('5 días'), findsOneWidget);
      expect(find.textContaining('Nivel 02'), findsOneWidget);
    },
  );
}
