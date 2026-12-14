import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../auth/data/auth_service.dart';
import '../../auth/data/trusted_endpoint.dart';
import '../domain/game.dart';

typedef GameSearch = Future<List<GameChoice>> Function(String query);

GameSearch? configuredGameSearch({
  String tutorUrl = const String.fromEnvironment('KADIR_TUTOR_URL'),
  String gamesUrl = const String.fromEnvironment('KADIR_GAMES_URL'),
  http.Client? client,
}) {
  final tutor = Uri.tryParse(tutorUrl);
  final endpoint = gamesUrl.isNotEmpty
      ? Uri.tryParse(gamesUrl)
      : tutor != null && RegExp(r'/tutor/?$').hasMatch(tutor.path)
      ? tutor.replace(
          path: tutor.path.replaceFirst(RegExp(r'tutor/?$'), 'videojuegos/'),
        )
      : null;
  if (endpoint == null || !trustedEndpoint(endpoint)) return null;

  return (query) async {
    final token = AuthService.accessToken;
    if (token == null || token.isEmpty) throw StateError('Inicia sesión');
    final get = client?.get ?? http.get;
    final response = await get(
      endpoint.replace(queryParameters: {'q': query}),
      headers: {'Authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) throw const FormatException();
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map || data['resultados'] is! List) {
      throw const FormatException();
    }
    final games = <GameChoice>[];
    for (final row in data['resultados'] as List) {
      if (row
          case {
            'id': int id,
            'nombre': String name,
            'plataformas': List platforms,
          }
          when id > 0 && name.trim().isNotEmpty && name.length <= 500) {
        games.add(
          GameChoice(
            name.trim(),
            rawgId: id,
            year: row['anio'] is int ? row['anio'] as int : null,
            platforms: platforms.whereType<String>().take(3).toList(),
          ),
        );
      }
    }
    return games;
  };
}
