import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../../analogies/domain/tutor.dart';
import '../../auth/data/auth_service.dart';
import '../../auth/data/trusted_endpoint.dart';
import '../../games/domain/game.dart';
import '../domain/practice.dart';

typedef Json = Map<String, dynamic>;

class LearningError implements Exception {
  final String message;
  final int? status;
  const LearningError(this.message, [this.status]);
  @override
  String toString() => message;
}

String attemptId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = bytes[6] & 15 | 64;
  bytes[8] = bytes[8] & 63 | 128;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return [
    hex.substring(0, 8),
    hex.substring(8, 12),
    hex.substring(12, 16),
    hex.substring(16, 20),
    hex.substring(20),
  ].join('-');
}

class LearningApi {
  final String baseUrl;
  final String? Function() accessToken;
  final http.Client? client;
  const LearningApi({
    required this.accessToken,
    this.baseUrl = AuthService.baseUrl,
    this.client,
  });

  bool get configured {
    final endpoint = Uri.tryParse(baseUrl);
    return endpoint != null && trustedEndpoint(endpoint);
  }

  Future<dynamic> _request(String path, {Json? data, bool put = false}) async {
    final uri = Uri.parse('$baseUrl/learning/$path/');
    if (!trustedEndpoint(uri)) {
      throw const LearningError(
        'Para sincronizar el aprendizaje, configura la API con HTTPS.',
      );
    }
    final token = accessToken();
    if (token == null) throw const LearningError('Vuelve a iniciar sesión.');
    final headers = {
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json; charset=utf-8',
    };
    final connection = client ?? http.Client();
    try {
      final request =
          http.Request(
              data == null
                  ? 'GET'
                  : put
                  ? 'PUT'
                  : 'POST',
              uri,
            )
            ..followRedirects = false
            ..headers.addAll(headers);
      if (data != null) request.bodyBytes = utf8.encode(jsonEncode(data));
      final response = await connection
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 12));
      if (token != accessToken() ||
          response.statusCode == 401 ||
          response.statusCode == 403) {
        throw const LearningError(
          'Tu sesión cambió. Vuelve a iniciar sesión.',
          401,
        );
      }
      if (response.statusCode == 204) return null;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw LearningError(switch (response.statusCode) {
          400 => 'Revisa la respuesta o actualiza la actividad.',
          404 => 'Este contenido ya no está disponible.',
          409 => 'El intento ya se utilizó. Actualiza la actividad.',
          _ => 'No se pudo sincronizar. Vuelve a intentarlo.',
        }, response.statusCode);
      }
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on LearningError {
      rethrow;
    } catch (_) {
      throw const LearningError(
        'Sin conexión con el servidor. Vuelve a intentarlo.',
      );
    } finally {
      if (client == null) connection.close();
    }
  }

  Future<Course> course() async => Course(await _request('progreso') as Json);
  Future<Json> enroll(int id) async =>
      await _request('inscripciones', data: {'id_tema': id}) as Json;
  Future<List<Json>> lessons(int id) async =>
      (await _request('temas/$id/microlecciones') as List).cast<Json>();
  Future<Json> lesson(int id) async =>
      await _request('microlecciones/$id') as Json;
  Future<Json> answer(int id, String answer, String uuid) async =>
      await _request(
        'ejercicios/responder',
        data: {
          'id_ejercicio': id,
          'respuesta_enviada': answer,
          'client_request_uuid': uuid,
        },
      ) as Json;

  Future<void> preference(String label, GameChoice? game) async {
    await _request(
      'preferencia',
      put: true,
      data: {
        'referencia': game?.name ?? label,
        'es_videojuego': game != null,
        if (game?.rawgId != null) 'videojuego_rawg_id': game!.rawgId,
        if (game?.year != null) 'videojuego_anio': game!.year,
      },
    );
  }

  Future<void> bookmark(Json data) async {
    await _request('analogias', put: true, data: data);
  }

  Future<StudyPlan> plan(String id) async =>
      StudyPlan.fromJson(await _request('analogias/$id') as Json);
}

/// El catálogo publicado decide qué temas aparecen. Solo los códigos conocidos
/// tienen una guía incluida en la instalación.
class Course {
  final byCode = <String, Json>{};
  final byArea = <KadirAreaId, List<KadirSyllabusTopic>>{};
  final progress = <int, Json>{};
  final bookmarks = <String, Json>{};
  final guides = <String, KadirSyllabusTopic>{};
  String? lastCode;

  Course(Json data) {
    for (final row in (data['inscripciones'] as List).cast<Json>()) {
      progress[row['id_tema'] as int] = row;
    }
    for (final row in (data['analogias'] as List).cast<Json>()) {
      bookmarks[row['tema_id'] as String] = row;
    }
    for (final row in (data['temas'] as List).cast<Json>()) {
      final area = KadirAreaId.values
          .where((e) => e.name == row['area_curricular'])
          .firstOrNull;
      if (area == null) continue;
      final id = row['id_tema'] as int;
      final code = row['codigo_tema'] as String? ?? 'tema-$id';
      final local = getKadirSyllabus(area)
          .where((t) => t.id == code)
          .firstOrNull;
      if (local != null) guides[code] = local;
      byCode[code] = row;
      final list = byArea.putIfAbsent(area, () => []);
      final count = row['total_microlecciones'] as int;
      final description = (row['descripcion'] as String?)?.trim();
      list.add(
        KadirSyllabusTopic(
          id: code,
          area: area,
          unitNumber: (list.length + 1).toString().padLeft(2, '0'),
          title: row['nombre'] as String,
          shortGoal: description != null && description.isNotEmpty
              ? description
              : local?.shortGoal ?? '$count microlecciones',
          durationLabel: 'Nivel ${row['nivel_dificultad'] ?? 1}',
          formulaOrRule: count == 0
              ? 'Aún sin clases publicadas'
              : count == 1
              ? '1 microlección'
              : '$count microlecciones',
          coreConcept: '',
          keySteps: const [],
          examplePrompt: '',
          exampleResolution: '',
          checkQuestion: '',
          checkOptions: const [],
          correctOptionIndex: 0,
          checkExplanation: '',
        ),
      );
    }
    final recent = progress.values.firstOrNull;
    final bookmark = bookmarks.values.firstOrNull;
    final date = DateTime.tryParse('${recent?['ultima_interaccion']}');
    final saved = DateTime.tryParse('${bookmark?['fecha_actualizacion']}');
    lastCode = saved != null && (date == null || saved.isAfter(date))
        ? bookmark!['tema_id'] as String
        : byCode.entries
              .where((e) => e.value['id_tema'] == recent?['id_tema'])
              .firstOrNull
              ?.key;
  }

  Json? enrollment(String code) => progress[byCode[code]?['id_tema']];
  int percent(String code) =>
      double.tryParse('${enrollment(code)?['porcentaje_avance']}')?.round() ??
      0;
}
