import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../auth/data/auth_service.dart';
import '../../auth/data/trusted_endpoint.dart';
import 'arena_socket_stub.dart'
    if (dart.library.io) 'arena_socket.dart'
    as transport;

typedef Data = Map<String, dynamic>;

class ArenaError implements Exception {
  final String message;
  final int? status;
  const ArenaError(this.message, [this.status]);
}

class ArenaApi {
  final String base;
  final String? Function() token;
  final http.Client? client;
  const ArenaApi({
    required this.token,
    this.client,
    this.base = AuthService.baseUrl,
  });

  Uri _url(String path) {
    final url = Uri.tryParse('$base/arena/$path/');
    if (url == null || !trustedEndpoint(url)) {
      throw const ArenaError(
        'Arena necesita una conexión segura con KADIR. Puedes volver al inicio y seguir aprendiendo.',
      );
    }
    return url;
  }

  Future<dynamic> _request(String path, {Data? data, bool put = false}) async {
    final url = _url(path);
    final key = token();
    if (key == null) {
      throw const ArenaError('Inicia sesión para entrar a Arena.', 401);
    }
    final connection = client ?? http.Client();
    try {
      final req =
          http.Request(
              data == null
                  ? 'GET'
                  : put
                  ? 'PUT'
                  : 'POST',
              url,
            )
            ..followRedirects = false
            ..headers.addAll({
              'Authorization': 'Bearer $key',
              'Content-Type': 'application/json; charset=utf-8',
              'Accept': 'application/json',
            });
      if (data != null) req.bodyBytes = utf8.encode(jsonEncode(data));
      final res = await connection
          .send(req)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 8));
      if (key != token() || res.statusCode == 401 || res.statusCode == 403) {
        throw const ArenaError(
          'Tu sesión no permite acceder al reto. Vuelve a iniciar sesión.',
          401,
        );
      }
      if (res.statusCode >= 500) {
        throw const ArenaError(
          'Arena no está disponible ahora. Inténtalo de nuevo.',
        );
      }
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      if (res.statusCode == 409 && body is Data && body['sesion'] is Data) {
        return body;
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final detail = body is Data
            ? body['detail']
            : body is List
            ? body.firstOrNull
            : null;
        throw ArenaError(
          detail is String ? detail : 'Actualiza Arena para continuar.',
          res.statusCode,
        );
      }
      return body;
    } on ArenaError {
      rethrow;
    } catch (_) {
      throw const ArenaError('No hay conexión con Arena. Vuelve a intentarlo.');
    } finally {
      if (client == null) connection.close();
    }
  }

  Future<Data> start() async => await _request('inicio') as Data;
  Future<Data> saveZone(int zone) async =>
      await _request('zonas', put: true, data: {'id_zona': zone}) as Data;
  Future<Data> search(int topic, {int? againstBotIn}) async => await _request(
    'emparejar',
    data: {
      'id_tema': topic,
      if (againstBotIn != null) ...{
        'contra_bot': true,
        'id_sesion': againstBotIn,
      },
    },
  ) as Data;
  Future<Data> match(int id) async => await _request('sesiones/$id') as Data;
  Future<Data> cancel(int id) async =>
      await _request('sesiones/$id/cancelar', data: {}) as Data;
  Future<List<Data>> history() async =>
      (await _request('historial') as List).cast<Data>();
  Future<Data> answer(int question, String choice, String key) async {
    final response = await _request(
      'responder',
      data: {
        'id_sesion_pregunta': question,
        'respuesta_enviada': choice,
        'client_request_uuid': key,
      },
    );
    return response['sesion'] as Data;
  }

  Stream<void> updates(int room) {
    final root = _url('inicio');
    final key = token();
    if (key == null || client != null) return const Stream.empty();
    return transport.updates(
      root.replace(
        scheme: root.scheme == 'https' ? 'wss' : 'ws',
        path: '/ws/arena/$room/',
        queryParameters: const {},
      ),
      key,
    );
  }
}
