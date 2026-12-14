import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// El JWT viaja en la cabecera, nunca en la URL o en los mensajes.
Stream<void> updates(Uri uri, String token) {
  late final StreamController<void> events;
  WebSocket? socket;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  var cancelled = false;
  Future<void> connect() async {
    try {
      final ws = await WebSocket.connect(
        uri.toString(),
        headers: {HttpHeaders.authorizationHeader: 'Bearer $token'},
        customClient: client,
      );
      socket = ws;
      if (cancelled) {
        await ws.close();
        return;
      }
      ws.pingInterval = const Duration(seconds: 12);
      await for (final event in ws) {
        if (cancelled) break;
        if (event is String && jsonDecode(event)['evento'] == 'actualizar') {
          events.add(null);
        }
      }
    } catch (_) {
      // La pantalla conserva la sincronización mediante la API HTTP.
    } finally {
      client.close(force: true);
      await socket?.close();
      if (!events.isClosed) await events.close();
    }
  }

  events = StreamController<void>(
    onListen: connect,
    onCancel: () {
      cancelled = true;
      client.close(force: true);
      socket?.close();
    },
  );
  return events.stream;
}
