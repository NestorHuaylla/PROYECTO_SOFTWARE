import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../home/data/learning_api.dart' show attemptId;
import '../data/arena_api.dart';

/// La cuenta regresiva es visual. Solo Django admite respuestas y otorga puntos.
class ArenaController extends ChangeNotifier {
  final ArenaApi api;
  ArenaController(this.api);
  List<Data> zones = [], topics = [], history = [];
  int? zone, topic;
  int level = 1;
  Data? room;
  bool busy = false, ready = false, live = false, showingHistory = false;
  String? error;
  String? pendingChoice;
  String? _attempt;
  bool _disposed = false, _reading = false, _paused = false, _queued = false;
  int _version = 0;
  StreamSubscription<void>? _events;
  Timer? _ticker;
  final _elapsed = Stopwatch();
  int _duration = 0, seconds = 0;
  Timer? _nextRead;
  DateTime _retrySocket = DateTime.now();

  String? get phase => room?['estado_sesion'] as String?;
  bool get waiting => phase == 'EN_ESPERA';
  bool get playing => phase == 'EN_CURSO';
  bool get active => waiting || playing;
  bool get botOffered => waiting && room?['puede_aceptar_bot'] == true;
  int? get id => room?['id_sesion'] as int?;
  Data? get question => (room?['preguntas'] as List?)?.firstOrNull as Data?;
  bool get answered => room?['respondida'] == true;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (busy || _disposed) return;
    busy = true;
    error = null;
    _version++;
    _changed();
    try {
      await action();
    } on ArenaError catch (e) {
      error = e.message;
      if (e.status != null) {
        pendingChoice = null;
        _attempt = null;
      }
      if (e.status == 409 && active) _queued = true;
    } catch (_) {
      error = 'No se pudo leer el estado de Arena.';
    } finally {
      busy = false;
      _changed();
      if (_queued && !_disposed) unawaited(refresh());
    }
  }

  Future<void> load() => _perform(() async {
    final start = await api.start();
    if (_disposed) return;
    zones = (start['zonas'] as List).cast<Data>();
    topics = (start['temas'] as List).cast<Data>();
    zone = zones.any((z) => z['id_zona'] == start['id_zona'])
        ? start['id_zona'] as int?
        : null;
    if (!topics.any((t) => t['id_tema'] == topic)) topic = null;
    level = start['nivel'] as int;
    showingHistory = false;
    ready = true;
    _apply(start['sesion'] as Data?);
  });

  Future<void> changeZone(int selected) => _perform(() async {
    final saved = await api.saveZone(selected);
    zone = saved['id_zona'] as int;
  });

  void chooseTopic(int selected) {
    if (!busy && !active) {
      topic = selected;
      error = null;
      _changed();
    }
  }

  Future<void> search() =>
      _perform(() async => _apply(await api.search(topic!)));
  Future<void> acceptBot() => _perform(
    () async =>
        _apply(await api.search(room!['id_tema'] as int, againstBotIn: id)),
  );
  Future<void> cancel() =>
      _perform(() async => _apply(await api.cancel(id!), cancelledByMe: true));
  Future<void> openHistory() => _perform(() async {
    history = await api.history();
    showingHistory = true;
  });
  Future<void> openResult(int roomId) =>
      _perform(() async => _apply(await api.match(roomId)));

  void backToHistory() {
    if (!showingHistory || active || busy) return;
    _apply(null);
    _changed();
  }

  Future<void> answer(String choice) async {
    if (!playing || answered || busy || question == null || seconds <= 0) {
      return;
    }
    if (pendingChoice != null && pendingChoice != choice) return;
    pendingChoice = choice;
    _attempt ??= attemptId();
    final q = question!['id_sesion_pregunta'] as int;
    await _perform(() async => _apply(await api.answer(q, choice, _attempt!)));
  }

  void _apply(Data? next, {bool cancelledByMe = false}) {
    if (_disposed) return;
    final oldId = id;
    final oldQuestion = question?['id_sesion_pregunta'];
    room = next;
    if (next?['estado_sesion'] == 'CANCELADA') {
      if (!cancelledByMe) {
        error = 'El reto ya no está disponible. Actualiza Arena para volver a buscar.';
        topic = null;
      }
      room = null;
    }
    if (!active ||
        answered ||
        oldId != id ||
        oldQuestion != question?['id_sesion_pregunta']) {
      pendingChoice = null;
      _attempt = null;
    }
    if (!active || oldId != id) _stop();
    if (!active || _paused) return;
    final deadline = DateTime.parse(
      next![botOffered ? 'expira' : 'limite'] as String,
    );
    _duration = deadline
        .difference(DateTime.parse(next['hora_servidor'] as String))
        .inMilliseconds;
    _elapsed
      ..reset()
      ..start();
    seconds = _remaining;
    _ticker ??= Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => _tick(),
    );
    if (oldId != id) _retrySocket = DateTime.now();
    _listen();
    _schedule();
  }

  int get _remaining => ((_duration - _elapsed.elapsedMilliseconds) / 1000)
      .ceil()
      .clamp(0, 86400);
  void _tick() {
    if (_disposed || !active || _paused) return;
    final remaining = _remaining;
    final due = remaining == 0 && seconds > 0;
    if (seconds != remaining) {
      seconds = remaining;
      _changed();
    }
    if (due) unawaited(refresh());
  }

  void _schedule() {
    _nextRead?.cancel();
    if (_disposed || _paused || !active) return;
    _nextRead = Timer(
      Duration(
        milliseconds: error != null
            ? 2400
            : live
            ? 3000
            : 900,
      ),
      refresh,
    );
  }

  void _listen() {
    if (_events != null || DateTime.now().isBefore(_retrySocket)) return;
    final current = id!;
    _events = api
        .updates(current)
        .listen(
          (_) {
            if (_disposed || _paused || id != current) return;
            live = true;
            unawaited(refresh());
          },
          onDone: () {
            if (_disposed || id != current) return;
            live = false;
            _events = null;
            _retrySocket = DateTime.now().add(const Duration(seconds: 15));
            _schedule();
            _changed();
          },
        );
  }

  Future<void> refresh() async {
    if (_disposed || _paused || !active) return;
    if (_reading || busy) {
      _queued = true;
      return;
    }
    _reading = true;
    _queued = false;
    final version = _version;
    try {
      final updated = await api.match(id!);
      if (_disposed || version != _version) return;
      error = null;
      _apply(updated);
    } catch (e) {
      if (_disposed || version != _version) return;
      error = e is ArenaError ? e.message : 'Recuperando el estado del reto…';
      if (e is ArenaError && (e.status == 401 || e.status == 404)) _apply(null);
    } finally {
      _reading = false;
      _schedule();
      _changed();
      if (_queued && !_disposed && !busy) unawaited(refresh());
    }
  }

  void _stop() {
    _nextRead?.cancel();
    _ticker?.cancel();
    _ticker = null;
    _elapsed.stop();
    _events?.cancel();
    _events = null;
    live = false;
    _queued = false;
  }

  void pause() {
    _paused = true;
    _version++;
    _stop();
  }

  void resume() {
    _paused = false;
    if (active) {
      _ticker ??= Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => _tick(),
      );
      unawaited(refresh());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    super.dispose();
  }
}
