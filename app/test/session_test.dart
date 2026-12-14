import 'dart:convert';

import 'package:app/features/auth/data/auth_service.dart';
import 'package:app/features/home/presentation/screens/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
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
