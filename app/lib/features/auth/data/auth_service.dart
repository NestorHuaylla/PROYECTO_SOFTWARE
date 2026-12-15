import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import 'device_session.dart';
import 'trusted_endpoint.dart';

class AuthException implements Exception {
  final String message;
  const AuthException(this.message);

  @override
  String toString() => message;
}

enum SessionStatus { signedOut, signedIn, retry }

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
  static Map<String, dynamic>? currentUser;
  static final _storage = SessionStore(baseUrl);
  static DeviceSession? _device;
  static String? get refreshToken => _device?.refresh;
  @visibleForTesting
  static set refreshToken(String? value) =>
      _device = value == null ? null : DeviceSession(value);

  // La generación identifica la cuenta abierta, no un JWT de corta duración.
  static int _generation = 0;
  static int get generation => _generation;
  static final expired = ValueNotifier<int>(0);
  static Future<bool>? _renewal;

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
    final attempt = generation;
    try {
      final response = await _send(
        'POST',
        _endpoint('auth/register'),
        data: {
          'identificador': identifier,
          'es_identificador_manual': isManualIdentifier,
          'alias': alias,
          'password': password,
        },
        timeout: const Duration(seconds: 12),
      );

      final data = _decodificarRespuesta(response);
      if (response.statusCode == 201) {
        await _guardarSesion(data, attempt);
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
      throw const AuthException(
        'Tiempo agotado al conectar con el servidor AWS.',
      );
    } on AuthException {
      rethrow;
    } catch (_) {
      throw const AuthException('Sin conexión con el servidor de KADIR.');
    }
  }

  /// POST /api/auth/login/ -> Compatible con onBackendAuth de LoginScreen
  Future<bool> login(String identifier, String password) async {
    final attempt = generation;
    final response = await _send(
      'POST',
      _endpoint('auth/login'),
      data: {'identificador': identifier, 'password': password},
      timeout: const Duration(seconds: 12),
    );

    if (response.statusCode == 200) {
      final data = _decodificarRespuesta(response);
      await _guardarSesion(data, attempt);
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
    final attempt = generation;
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

      final GoogleSignInAccount account = await GoogleSignIn.instance
          .authenticate();
      final String? idToken = account.authentication.idToken;

      if (idToken == null || idToken.isEmpty) {
        throw const AuthException(
          'Google no devolvió idToken. Verifica tu Web Client ID y SHA-1.',
        );
      }

      final response = await _send(
        'POST',
        _endpoint('auth/google'),
        data: {'id_token': idToken},
        timeout: const Duration(seconds: 15),
      );

      final data = _decodificarRespuesta(response);
      if (response.statusCode == 200 || response.statusCode == 201) {
        await _guardarSesion(data, attempt);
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

  /// Al arrancar, el servidor debe reconocer la sesión de este dispositivo.
  /// Un corte o un error temporal nunca borra la credencial guardada.
  static Future<SessionStatus> restore({http.Client? client}) async {
    final version = generation;
    try {
      final saved = await _storage.read();
      if (version != generation || saved == null) {
        return SessionStatus.signedOut;
      }
      _device = saved;
      final ok = await _renew(client);
      return ok ? SessionStatus.signedIn : SessionStatus.signedOut;
    } catch (_) {
      return SessionStatus.retry;
    }
  }

  static Future<bool> _renew(http.Client? client) {
    final device = _device;
    if (device == null) return Future.value(false);
    final version = generation;
    return _renewal ??= _requestRenewal(device, version, client).whenComplete(
      () {
        if (generation == version) _renewal = null;
      },
    );
  }

  static Future<bool> _requestRenewal(
    DeviceSession device,
    int version,
    http.Client? client,
  ) async {
    final response = await _send(
      'POST',
      _endpoint('auth/refresh'),
      client: client,
      data: device.toJson(),
    );
    if (generation != version) return false;
    if (response.statusCode == 401 || response.statusCode == 403) {
      _clearMemory();
      expired.value++;
      await _storage.save(null);
      return false;
    }
    if (response.statusCode != 200) {
      throw const AuthException('No se pudo renovar la sesión.');
    }
    final data = _decodificarRespuesta(response);
    final access = data['access'];
    if (access is! String || access.isEmpty) throw const FormatException();
    // El piloto anterior entrega solo access. Conserva el refresh en ese caso.
    final refresh = data['refresh'];
    if (refresh is String && refresh.isNotEmpty && refresh != device.refresh) {
      final next = DeviceSession(refresh);
      await _storage.save(next);
      if (generation != version) return false;
      _device = next;
    }
    accessToken = access;
    return true;
  }

  static Future<http.Response> _send(
    String method,
    Uri uri, {
    String? bearer,
    Map<String, dynamic>? data,
    http.Client? client,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (!trustedEndpoint(uri)) {
      throw const AuthException('Se necesita una conexión segura con KADIR.');
    }
    final connection = client ?? http.Client();
    try {
      final request = http.Request(method, uri)
        ..followRedirects = false
        ..headers['Accept'] = 'application/json';
      if (bearer != null) request.headers['Authorization'] = 'Bearer $bearer';
      if (data != null) {
        request.headers['Content-Type'] = 'application/json; charset=utf-8';
        request.bodyBytes = utf8.encode(jsonEncode(data));
      }
      return await connection
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } finally {
      if (client == null) connection.close();
    }
  }

  /// Solo repetimos un 401, una vez y en la misma cuenta. Varias peticiones
  /// simultáneas comparten una renovación y conservan el cuerpo original.
  static Future<http.Response> authorized(
    Uri uri, {
    required String? Function() token,
    String method = 'GET',
    Map<String, dynamic>? data,
    http.Client? client,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final initial = token();
    if (initial == null || initial.isEmpty) return http.Response('', 401);
    final version = generation;
    final managed = initial == accessToken && _device != null;
    Future<http.Response> send(String key) => _send(
      method,
      uri,
      bearer: key,
      data: data,
      client: client,
      timeout: timeout,
    );
    var response = await send(initial);
    if (managed && response.statusCode == 401 && version == generation) {
      if (initial == accessToken) await _renew(client);
      final fresh = token();
      if (version == generation && fresh != null && fresh == accessToken) {
        response = await send(fresh);
      }
    }
    if (version != generation ||
        token() == null ||
        (!managed && initial != token())) {
      return http.Response('', 401);
    }
    return response;
  }

  Future<Map<String, dynamic>?> fetchMe({http.Client? client}) async {
    final version = generation;
    final response = await authorized(
      _endpoint('users/me'),
      token: () => accessToken,
      client: client,
    );
    if (response.statusCode == 200 && version == generation) {
      currentUser = _decodificarRespuesta(response);
      return currentUser;
    }
    return null;
  }

  static void _clearMemory() {
    _generation++;
    _renewal = null;
    accessToken = null;
    _device = null;
    currentUser = null;
  }

  static Future<bool> logout({http.Client? client}) async {
    final refresh = refreshToken;
    final access = accessToken;
    _clearMemory();
    if (_googleInitialized) {
      unawaited(GoogleSignIn.instance.signOut().catchError((_) {}));
    }
    // El borrado local no depende de la red.
    final revoke = _revoke(refresh, access, client);
    await _storage.save(null);
    return revoke;
  }

  static Future<bool> _revoke(
    String? refresh,
    String? access,
    http.Client? client,
  ) async {
    if (refresh == null && access == null) return true;
    try {
      final response = await _send(
        'POST',
        _endpoint('auth/logout'),
        data: {'refresh': ?refresh},
        bearer: refresh == null ? access : null,
        client: client,
        timeout: const Duration(seconds: 6),
      );
      return response.statusCode == 204;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _guardarSesion(
    Map<String, dynamic> data,
    int attempt,
  ) async {
    if (generation != attempt) throw const AuthException('La sesión cambió.');
    final tokens = data['tokens'];
    final usuario = data['usuario'];
    final access = tokens is Map ? tokens['access'] : null;
    final refresh = tokens is Map ? tokens['refresh'] : null;
    if (usuario is! Map<String, dynamic> ||
        access is! String ||
        refresh is! String ||
        access.isEmpty ||
        refresh.isEmpty) {
      throw const AuthException('El servidor no devolvió una sesión válida.');
    }
    _clearMemory();
    final version = generation;
    final device = DeviceSession(refresh);
    try {
      await _storage.save(device);
    } catch (_) {
      throw const AuthException(
        'No se pudo guardar la sesión en este dispositivo.',
      );
    }
    if (generation != version) throw const AuthException('La sesión cambió.');
    _device = device;
    accessToken = access;
    currentUser = usuario;
  }

  static Map<String, dynamic> _decodificarRespuesta(http.Response response) {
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
