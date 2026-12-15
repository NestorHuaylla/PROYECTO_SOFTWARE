import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Solo la credencial de renovación y el identificador para reintentar la
/// misma operación si se pierde la respuesta. El perfil queda en memoria.
class DeviceSession {
  final String refresh;
  final String requestId;

  const DeviceSession._(this.refresh, this.requestId);

  factory DeviceSession(String refresh) {
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return DeviceSession._(refresh, id);
  }

  Map<String, String> toJson() => {
    'refresh': refresh,
    'renovacion_id': requestId,
  };
}

class SessionStore {
  static const _storage = FlutterSecureStorage();
  final String _key;
  SessionStore(String server) : _key = 'kadir.session.v1.$server';

  // Si se cierra sesión durante una escritura, el borrado siempre va después.
  Future<void>? _pending;

  Future<void> save(DeviceSession? session) {
    final write = (_pending ?? Future<void>.value()).then(
      (_) => session == null
          ? _storage.delete(key: _key)
          : _storage.write(key: _key, value: jsonEncode(session)),
    );
    final done = write.catchError((_) {});
    _pending = done;
    done.then((_) {
      if (_pending == done) _pending = null;
    });
    return write;
  }

  Future<DeviceSession?> read() async {
    await _pending;
    final value = await _storage.read(key: _key);
    if (value == null) return null;
    try {
      if (jsonDecode(value)
          case {'refresh': String token, 'renovacion_id': String id}
          when token.isNotEmpty && RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) {
        return DeviceSession._(token, id);
      }
    } on FormatException {
      // Un registro incompleto no es una sesión utilizable.
    }
    await save(null);
    return null;
  }
}
