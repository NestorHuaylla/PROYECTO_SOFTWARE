import 'package:flutter/material.dart';

import '../../data/learning_api.dart';
import 'home_screen.dart';

/// Una actividad por vez. La respuesta solo se confirma después de guardarla.
class PublishedStudy extends StatefulWidget {
  final LearningApi api;
  final int topicId;
  final KadirPalette palette;
  final VoidCallback onBack;
  final ValueChanged<Json> onProgress;

  const PublishedStudy({
    super.key,
    required this.api,
    required this.topicId,
    required this.palette,
    required this.onBack,
    required this.onProgress,
  });

  @override
  State<PublishedStudy> createState() => _PublishedStudyState();
}

class _PublishedStudyState extends State<PublishedStudy> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _feedbackKey = GlobalKey();
  List<Json> _lessons = [];
  Json? _lesson;
  Json? _feedback;
  Set<int> _solved = {};
  int _index = 0;
  int _exercise = 0;
  bool _busy = true;
  String? _error;
  String? _pending;
  String? _uuid;
  KadirPalette get p => widget.palette;
  List<Json> get _items => (_lesson?['ejercicios'] as List? ?? []).cast<Json>();

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _progress(Json enrollment) {
    _solved = (enrollment['resueltos'] as List).cast<int>().toSet();
    widget.onProgress(enrollment);
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final enrollment = await widget.api.enroll(widget.topicId);
      if (!mounted) return;
      _progress(enrollment);
      final lessons = await widget.api.lessons(widget.topicId);
      if (!mounted) return;
      _lessons = lessons;
      if (lessons.isEmpty) {
        setState(() => _busy = false);
        return;
      }
      final next = lessons.indexWhere(
        (row) => (row['ejercicios_ids'] as List? ?? []).any(
          (id) => !_solved.contains(id),
        ),
      );
      await _load(_solved.isEmpty || next < 0 ? 0 : next);
    } catch (e) {
      _failed(e);
    }
  }

  void _failed(Object e) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = e is LearningError
          ? e.message
          : 'No pudimos cargar la actividad.';
    });
  }

  void _reset() {
    _text.clear();
    _feedback = _error = _pending = _uuid = null;
  }

  Future<void> _load(int index) async {
    setState(() {
      _index = index;
      _lesson = null;
      _busy = true;
      _reset();
    });
    try {
      final lesson = await widget.api.lesson(
        _lessons[index]['id_microleccion'] as int,
      );
      if (!mounted) return;
      if (lesson['id_tema'] != widget.topicId) throw const FormatException();
      final items = (lesson['ejercicios'] as List).cast<Json>();
      final next = items.indexWhere(
        (e) => !_solved.contains(e['id_ejercicio']),
      );
      setState(() {
        _lesson = lesson;
        _exercise = next < 0 ? 0 : next;
        _busy = false;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (e) {
      _failed(e);
    }
  }

  Future<void> _submit(String value) async {
    if (_busy || value.trim().isEmpty || _feedback != null) return;
    setState(() {
      _busy = true;
      _error = null;
      _pending ??= value.trim();
      _uuid ??= attemptId();
    });
    try {
      final id = _items[_exercise]['id_ejercicio'] as int;
      final result = await widget.api.answer(id, _pending!, _uuid!);
      if (!mounted) return;
      if (result['id_ejercicio'] != id ||
          result['client_request_uuid'] != _uuid) {
        throw const FormatException();
      }
      _progress(result['inscripcion'] as Json);
      setState(() {
        _feedback = result;
        _busy = false;
      });
    } catch (e) {
      if (e is LearningError && [400, 404, 409].contains(e.status)) {
        _uuid = _pending = null;
      }
      _failed(e);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _feedbackKey.currentContext;
      if (mounted && target != null) {
        Scrollable.ensureVisible(target, alignment: 0.6);
      }
    });
  }

  Widget _button(String text, VoidCallback onTap) => FilledButton(
    onPressed: _busy ? null : onTap,
    style: FilledButton.styleFrom(
      backgroundColor: p.primary,
      foregroundColor: p.isDark ? p.bgMain : Colors.white,
      minimumSize: const Size(0, 48),
    ),
    child: Text(text, textAlign: TextAlign.center),
  );

  Widget _card(List<Widget> children) => Container(
    padding: const EdgeInsets.all(18),
    margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(
      color: p.surface,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: p.glassBorder),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  Widget _question(Json item) {
    final options = (item['opciones'] as List).cast<Json>();
    final correct = _feedback?['es_correcta'] == true;
    final points = _feedback?['puntos_otorgados'] as int? ?? 0;
    final solved = _solved.contains(item['id_ejercicio']);
    final feedback = _feedback?['retroalimentacion'] as String?;
    return _card([
      Text(
        'Ejercicio ${_exercise + 1} de ${_items.length}${solved ? ' · Resuelto' : ''}',
        style: TextStyle(color: p.primary, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      Text(
        item['enunciado'] as String,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 12),
      for (final option in options)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              alignment: Alignment.centerLeft,
              foregroundColor: p.textMain,
              disabledForegroundColor: p.textMain,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              backgroundColor: _pending == option['codigo_opcion']
                  ? p.primary.withAlpha(32)
                  : null,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              side: BorderSide(
                color: _pending == option['codigo_opcion']
                    ? p.primary
                    : p.glassBorder,
              ),
            ),
            onPressed: _busy || _pending != null
                ? null
                : () => _submit(option['codigo_opcion'] as String),
            child: Text(
              "${option['codigo_opcion']}.  ${option['texto_opcion']}",
            ),
          ),
        ),
      if (options.isEmpty) ...[
        TextField(
          controller: _text,
          enabled: !_busy && _pending == null,
          maxLength: 255,
          style: TextStyle(color: p.textMain),
          onSubmitted: _submit,
          decoration: InputDecoration(
            hintText: 'Tu respuesta',
            hintStyle: TextStyle(color: p.textMuted),
          ),
        ),
        if (_pending == null)
          ValueListenableBuilder(
            valueListenable: _text,
            builder: (_, value, child) => value.text.trim().isEmpty
                ? const SizedBox.shrink()
                : _button('Enviar respuesta', () => _submit(value.text)),
          ),
      ],
      if (_busy) const LinearProgressIndicator(),
      Column(
        key: _feedbackKey,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            Text(_error!),
            if (_pending != null)
              _button('Reintentar envío', () => _submit(_pending!)),
          ],
          if (_feedback != null) ...[
            Text(
              correct
                  ? (points > 0 ? '¡Correcto! +$points XP' : '¡Correcto!')
                  : 'Revisa tu respuesta',
              style: TextStyle(fontWeight: FontWeight.w800, color: p.primary),
            ),
            if (feedback != null && feedback.trim().isNotEmpty) Text(feedback),
            const SizedBox(height: 10),
            if (!correct) _button('Intentar otra vez', () => setState(_reset)),
          ],
          if (correct || (solved && _pending == null)) ...[
            if (_exercise + 1 < _items.length)
              _button('Siguiente ejercicio', () {
                setState(() {
                  _exercise++;
                  _reset();
                });
                if (_scroll.hasClients) _scroll.jumpTo(0);
              })
            else if (_index + 1 < _lessons.length)
              _button('Siguiente clase', () => _load(_index + 1))
            else
              _button('Volver al temario', widget.onBack),
          ],
        ],
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final lesson = _lesson;
    return DefaultTextStyle(
      style: TextStyle(fontSize: 15, height: 1.45, color: p.textMain),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                onPressed: _busy && _pending != null ? null : widget.onBack,
                icon: const Icon(Icons.arrow_back_rounded),
                label: const Text('Temario'),
                style: TextButton.styleFrom(foregroundColor: p.textMain),
              ),
              if (_lessons.isNotEmpty)
                PopupMenuButton<int>(
                  enabled: !_busy,
                  onSelected: _load,
                  tooltip: 'Elegir clase',
                  itemBuilder: (_) => [
                    for (final (i, l) in _lessons.indexed)
                      PopupMenuItem(
                        value: i,
                        child: Text("${i + 1}. ${l['titulo']}"),
                      ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Clase ${_index + 1} de ${_lessons.length} ▾',
                      style: TextStyle(color: p.primary, fontSize: 13),
                    ),
                  ),
                ),
            ],
          ),
          Expanded(
            child: ListView(
              controller: _scroll,
              children: [
                if (lesson == null)
                  if (_busy)
                    const LinearProgressIndicator()
                  else if (_error != null)
                    _card([
                      Text(_error!),
                      _button(
                        'Reintentar',
                        _lessons.isEmpty ? _start : () => _load(_index),
                      ),
                    ])
                  else
                    _card([
                      const Text(
                        'Todavía no hay clases publicadas en este tema.',
                      ),
                    ])
                else ...[
                  _card([
                    Text(
                      lesson['titulo'] as String,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    for (final key in [
                      'contenido_explicacion',
                      'analogia_base',
                    ])
                      if ((lesson[key] as String? ?? '').trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(lesson[key] as String),
                        ),
                  ]),
                  if (_items.isNotEmpty)
                    _question(_items[_exercise])
                  else if (_index + 1 < _lessons.length)
                    _button('Siguiente clase', () => _load(_index + 1))
                  else
                    _button('Volver al temario', widget.onBack),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
