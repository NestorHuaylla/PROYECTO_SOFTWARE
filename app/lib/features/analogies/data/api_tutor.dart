import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/tutor.dart';

/// Adaptador para Django. La clave del proveedor de IA nunca va en la app.
class ApiTutor implements AnalogyTutor {
  final Uri endpoint;
  final String? Function() accessToken;
  final http.Client? client;

  const ApiTutor({
    required this.endpoint,
    required this.accessToken,
    this.client,
  });

  Future<Map<String, dynamic>> _post(
    String action,
    Map<String, dynamic> data,
  ) async {
    final localDevelopment =
        endpoint.scheme == 'http' &&
        const {
          'localhost',
          '127.0.0.1',
          '10.0.2.2',
          '::1',
        }.contains(endpoint.host);
    if (endpoint.host.isEmpty ||
        (endpoint.scheme != 'https' && !localDevelopment)) {
      throw const TutorApiError(
        'Revisa la dirección del tutor en la configuración de la app.',
      );
    }
    final token = accessToken();
    if (token == null || token.isEmpty) {
      throw const TutorApiError('Inicia sesión para consultar al tutor.');
    }
    final post = client?.post ?? http.post;
    final response = await post(
      endpoint,
      headers: {
        'Content-Type': 'application/json; charset=utf-8',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'accion': action, ...data}),
    ).timeout(const Duration(seconds: 30));
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const TutorApiError('Tu sesión expiró. Vuelve a iniciar sesión.');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw const TutorApiError(
        'El tutor no está disponible. Inténtalo otra vez.',
      );
    }
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (body is! Map<String, dynamic>) throw const FormatException();
    return body;
  }

  @override
  Future<StudyPlan> createPlan(StudyRequest request) async {
    final body = await _post('plan', request.toJson());
    return StudyPlan.fromJson(body);
  }

  @override
  Future<String> answer(TutorQuery query) async {
    final body = await _post('consulta', query.toJson());
    final text = body['respuesta'];
    if (text is! String || text.trim().isEmpty) throw const FormatException();
    return text.trim();
  }
}

class TutorApiError implements Exception {
  final String message;
  const TutorApiError(this.message);
}
