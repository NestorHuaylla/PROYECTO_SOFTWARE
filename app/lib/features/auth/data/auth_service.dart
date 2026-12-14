import 'dart:async';
import 'dart:convert';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'trusted_endpoint.dart';

class AuthException implements Exception {
  final String message;
  const AuthException(this.message);

  @override
  String toString() => message;
}

class AuthService {
  /// URL pública de tu backend Django en AWS EC2
  static const String baseUrl = String.fromEnvironment(
    'KADIR_API_URL',
    defaultValue: 'https://3.18.3.0/api',
  );
  static const String tutorUrl = String.fromEnvironment(
    'KADIR_TUTOR_URL',
    defaultValue: bool.hasEnvironment('KADIR_API_URL')
        ? '$baseUrl/learning/tutor/'
        : '',
  );

  /// PEGA AQUÍ TU ID DE CLIENTE DE APLICACIÓN WEB (.apps.googleusercontent.com)
  static const String googleWebClientId =
      '738468547661-a17rnanp485kvqevtrfgnv12rusddi4o.apps.googleusercontent.com';

  static bool _googleInitialized = false;
  static String? accessToken;
  static String? refreshToken;
  static Map<String, dynamic>? currentUser;

  static Uri _endpoint(String path) {
    final uri = Uri.tryParse('$baseUrl/$path/');
    if (uri == null || !trustedEndpoint(uri)) {
      throw const AuthException('Se necesita una conexión segura con KADIR.');
    }
    return uri;
  }

  /// POST /api/auth/register/ -> Crea Usuario + PerfilEstudiante en PostgreSQL
  /// Devuelve el `@identificador` definitivo asignado en base de datos.
  Future<String> register(
    String identifier,
    String alias,
    String password, {
    bool isManualIdentifier = false,
  }) async {
    try {
      final response = await http
          .post(
            _endpoint('auth/register'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'identificador': identifier,
              'es_identificador_manual': isManualIdentifier,
              'alias': alias,
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 12));

      final data = _decodificarRespuesta(response);
      if (response.statusCode == 201) {
        _guardarSesion(data);
        final serverId = (currentUser?['identificador'] as String?)?.trim();
        return (serverId != null && serverId.isNotEmpty)
            ? serverId
            : identifier;
      }

      throw AuthException(
        _extraerError(
          data,
          'No se pudo registrar la cuenta (${response.statusCode}).',
        ),
      );
    } on TimeoutException {
      throw const AuthException('Tiempo agotado al conectar con el servidor AWS.');
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException('Sin conexión con el servidor de KADIR.');
    }
  }

  /// POST /api/auth/login/ -> Compatible con onBackendAuth de LoginScreen
  Future<bool> login(String identifier, String password) async {
    final response = await http
        .post(
          _endpoint('auth/login'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'identificador': identifier,
            'password': password,
          }),
        )
        .timeout(const Duration(seconds: 12));

    if (response.statusCode == 200) {
      final data = _decodificarRespuesta(response);
      _guardarSesion(data);
      return true;
    }

    if (response.statusCode == 400 ||
        response.statusCode == 401 ||
        response.statusCode == 403) {
      return false;
    }

    throw AuthException('Error del servidor (${response.statusCode}).');
  }

  /// Google Sign-In v7 -> Obtiene idToken y lo valida en POST /api/auth/google/
  Future<bool> signInWithGoogle() async {
    if (googleWebClientId.startsWith('PEGA_AQUI')) {
      throw const AuthException(
        'Falta pegar tu googleWebClientId en auth_service.dart.',
      );
    }

    try {
      if (!_googleInitialized) {
        await GoogleSignIn.instance.initialize(
          serverClientId: googleWebClientId,
        );
        _googleInitialized = true;
      }

      final GoogleSignInAccount account =
          await GoogleSignIn.instance.authenticate();
      final String? idToken = account.authentication.idToken;

      if (idToken == null || idToken.isEmpty) {
        throw const AuthException(
          'Google no devolvió idToken. Verifica tu Web Client ID y SHA-1.',
        );
      }

      final response = await http
          .post(
            _endpoint('auth/google'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'id_token': idToken}),
          )
          .timeout(const Duration(seconds: 15));

      final data = _decodificarRespuesta(response);
      if (response.statusCode == 200 || response.statusCode == 201) {
        _guardarSesion(data);
        return true;
      }

      throw AuthException(
        _extraerError(data, 'No se pudo validar tu cuenta de Google.'),
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const AuthException('Inicio con Google cancelado.');
      }
      throw AuthException(
        'Error de Google (${e.code.name}). Revisa SHA-1 y Client ID.',
      );
    } on TimeoutException {
      throw const AuthException('Tiempo agotado al conectar con AWS.');
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException('No se pudo conectar con Google o AWS.');
    }
  }

  /// GET /api/users/me/ -> Obtiene el perfil actualizado usando el token JWT
  Future<Map<String, dynamic>?> fetchMe() async {
    final token = accessToken;
    if (token == null) return null;

    final response = await http
        .get(
          _endpoint('users/me'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode == 200 && token == accessToken) {
      currentUser = _decodificarRespuesta(response);
      return currentUser;
    }
    return null;
  }

  static Future<bool> logout({http.Client? client}) async {
    final refresh = refreshToken;
    final access = accessToken;
    accessToken = null;
    refreshToken = null;
    currentUser = null;
    if (_googleInitialized) {
      unawaited(GoogleSignIn.instance.signOut().catchError((_) {}));
    }
    if (refresh == null && access == null) return true;
    final connection = client ?? http.Client();
    try {
      final request = http.Request('POST', _endpoint('auth/logout'))
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode({'refresh': ?refresh});
      if (refresh == null) request.headers['Authorization'] = 'Bearer $access';
      final response = await connection
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 6));
      return response.statusCode == 204;
    } catch (_) {
      return false;
    } finally {
      if (client == null) connection.close();
    }
  }

  void _guardarSesion(Map<String, dynamic> data) {
    final tokens = data['tokens'];
    if (tokens is Map<String, dynamic>) {
      accessToken = tokens['access'] as String?;
      refreshToken = tokens['refresh'] as String?;
    }
    final usuario = data['usuario'];
    if (usuario is Map<String, dynamic>) {
      currentUser = usuario;
    }
  }

  Map<String, dynamic> _decodificarRespuesta(http.Response response) {
    if (response.bodyBytes.isEmpty) return <String, dynamic>{};
    final texto = utf8.decode(response.bodyBytes, allowMalformed: true);
    final decoded = jsonDecode(texto);
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  String _extraerError(Map<String, dynamic> data, String porDefecto) {
    if (data['error'] is String) return data['error'] as String;
    if (data['detail'] is String) return data['detail'] as String;
    for (final valor in data.values) {
      if (valor is List && valor.isNotEmpty) return valor.first.toString();
      if (valor is String && valor.isNotEmpty) return valor;
    }
    return porDefecto;
  }
}
