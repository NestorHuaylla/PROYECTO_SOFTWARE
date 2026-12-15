import 'dart:async';

import 'package:flutter/material.dart';

import '../../home/presentation/screens/home_screen.dart';
import '../data/arena_api.dart';
import 'arena_controller.dart';

class ArenaScreen extends StatefulWidget {
  final ArenaApi api;
  final KadirPaletteMode paletteMode;

  const ArenaScreen({super.key, required this.api, required this.paletteMode});

  @override
  State<ArenaScreen> createState() => _ArenaScreenState();
}

class _ArenaScreenState extends State<ArenaScreen> with WidgetsBindingObserver {
  late final c = ArenaController(widget.api);
  late final p = KadirPalette.fromMode(widget.paletteMode);
  final scroll = ScrollController();
  Object? page;
  bool allowExit = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    c.addListener(_changed);
    unawaited(c.load());
  }

  void _changed() {
    final newPage = (
      c.phase,
      c.question?['id_sesion_pregunta'],
      c.showingHistory,
    );
    if (page != newPage) {
      page = newPage;
      if (scroll.hasClients) scroll.jumpTo(0);
    }
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      c.pause();
    }
    if (state == AppLifecycleState.resumed) c.resume();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    c.removeListener(_changed);
    c.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> _back() async {
    if (c.busy) return;
    if (c.active) {
      final waiting = c.waiting;
      final exit = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: p.surface,
          title: Text(
            waiting ? '¿Cancelar búsqueda?' : '¿Salir del reto?',
            style: TextStyle(color: p.textMain),
          ),
          content: Text(
            waiting
                ? 'Podrás buscar otro rival cuando quieras.'
                : 'El tiempo seguirá corriendo. Puedes volver desde Arena.',
            style: TextStyle(color: p.textMuted),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Quedarme'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(waiting ? 'Cancelar búsqueda' : 'Salir'),
            ),
          ],
        ),
      );
      if (!mounted || exit != true) return;
      if (waiting) {
        if (c.waiting) await c.cancel();
        return;
      }
    } else if (c.showingHistory && c.room != null) {
      c.backToHistory();
      return;
    } else if (c.room != null || c.showingHistory) {
      await c.load();
      return;
    }
    if (!mounted) return;
    setState(() => allowExit = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  TextStyle _style(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w600,
  }) => TextStyle(
    fontSize: size,
    height: 1.35,
    color: color ?? p.textMain,
    fontWeight: weight,
  );

  Widget _card(List<Widget> children, {bool emphasis = false}) => Container(
    padding: const EdgeInsets.all(18),
    margin: const EdgeInsets.only(bottom: 14),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: emphasis ? p.primaryBtnGradient : p.cardGlassGradient,
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(
        color: emphasis ? p.primary.withAlpha(100) : p.glassBorder,
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  Widget _action(
    String text,
    IconData icon,
    VoidCallback? action, {
    bool primary = true,
  }) {
    final enabled = c.busy ? null : action;
    final label = Text(text, textAlign: TextAlign.center);
    const size = Size.fromHeight(50);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    if (primary) {
      return FilledButton.icon(
        onPressed: enabled,
        icon: Icon(icon, size: 19),
        label: label,
        style: FilledButton.styleFrom(
          minimumSize: size,
          shape: shape,
          backgroundColor: p.primary,
          foregroundColor: p.isDark ? p.bgMain : Colors.white,
          disabledBackgroundColor: p.textMuted.withAlpha(25),
          disabledForegroundColor: p.textMuted,
        ),
      );
    }
    return OutlinedButton.icon(
      onPressed: enabled,
      icon: Icon(icon, size: 18),
      label: label,
      style: OutlinedButton.styleFrom(
        minimumSize: size,
        foregroundColor: p.textMain,
        shape: shape,
        side: BorderSide(color: p.glassBorder),
      ),
    );
  }

  Future<void> _pick(bool zones) async {
    final choices = zones ? c.zones : c.topics;
    final idKey = zones ? 'id_zona' : 'id_tema';
    final selected = zones ? c.zone : c.topic;
    final result = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: p.surface,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .65,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  zones ? 'Elige tu zona' : 'Elige un tema',
                  style: _style(19, weight: FontWeight.w800),
                ),
              ),
              for (final choice in choices)
                ListTile(
                  title: Text(
                    choice[zones ? 'nombre_zona' : 'nombre'] as String,
                    style: _style(15),
                  ),
                  subtitle: zones
                      ? null
                      : Text(
                          _area(choice['area_curricular']),
                          style: _style(12, color: p.textMuted),
                        ),
                  trailing: Icon(
                    choice[idKey] == selected
                        ? Icons.check_circle_rounded
                        : Icons.circle_outlined,
                    color: choice[idKey] == selected ? p.primary : p.textMuted,
                  ),
                  onTap: () => Navigator.pop(ctx, choice[idKey] as int),
                ),
            ],
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    if (zones) {
      await c.changeZone(result);
    } else {
      c.chooseTopic(result);
    }
  }

  String _area(Object? area) => switch (area) {
    'logicoMatematico' => 'Lógico Matemático',
    'comprensionLectora' => 'Comprensión Lectora',
    'ciencias' => 'Ciencias',
    _ => 'General',
  };

  Widget _selector(bool zone) {
    final list = zone ? c.zones : c.topics;
    final row = list
        .where((e) => zone ? e['id_zona'] == c.zone : e['id_tema'] == c.topic)
        .firstOrNull;
    final title = row?[zone ? 'nombre_zona' : 'nombre'] as String?;
    return ListTile(
      enabled: !c.busy && list.isNotEmpty,
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        zone ? Icons.hub_outlined : Icons.menu_book_rounded,
        color: p.primary,
      ),
      title: Text(
        zone ? 'Zona de juego' : 'Tema',
        style: _style(12, color: p.textMuted),
      ),
      subtitle: Text(
        title ??
            (list.isEmpty
                ? 'Sin opciones disponibles'
                : zone
                ? 'Elige tu zona'
                : 'Elige un tema'),
        style: _style(16, weight: FontWeight.w800),
      ),
      trailing: list.isEmpty
          ? null
          : Icon(Icons.expand_more_rounded, color: p.textMuted),
      onTap: () => _pick(zone),
    );
  }

  List<Widget> _lobby() => [
    _card([
      Row(
        children: [
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: p.surface.withAlpha(178),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.emoji_events_outlined, color: p.accent, size: 34),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Nivel ${c.level}', style: _style(13, color: p.primary)),
                Text(
                  'Reto 1 contra 1',
                  style: _style(22, weight: FontWeight.w800),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Text(
        'Compite con alguien de tu zona y nivel. Ambos recibirán las mismas preguntas.',
        style: _style(14),
      ),
    ], emphasis: true),
    _card([
      _selector(true),
      Text(
        'Elige un grupo para jugar. No usamos tu ubicación.',
        style: _style(12, color: p.textMuted),
      ),
      Divider(height: 26, color: p.glassBorder),
      _selector(false),
      if (c.topics.isEmpty)
        Text(
          'Los retos se habilitarán cuando haya preguntas revisadas y publicadas.',
          style: _style(13, color: p.textMuted),
        ),
    ]),
    _action(
      'Buscar rival',
      Icons.search_rounded,
      c.zone != null && c.topic != null ? c.search : null,
    ),
    const SizedBox(height: 12),
    _action(
      'Mis resultados',
      Icons.history_rounded,
      c.openHistory,
      primary: false,
    ),
  ];

  Widget _clock(String caption) => Semantics(
    liveRegion: false,
    child: Column(
      children: [
        Text(
          '${c.seconds} s',
          style: _style(32, color: p.primary, weight: FontWeight.w800),
        ),
        Text(
          caption,
          textAlign: TextAlign.center,
          style: _style(13, color: p.textMuted),
        ),
      ],
    ),
  );

  List<Widget> _wait() => [
    _card([
      Icon(
        c.botOffered ? Icons.smart_toy_outlined : Icons.people_outline_rounded,
        color: p.primary,
        size: 52,
      ),
      const SizedBox(height: 14),
      Text(
        c.botOffered ? '¿Jugar contra un rival simulado?' : 'Buscando rival…',
        textAlign: TextAlign.center,
        style: _style(21, weight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      Text(
        c.room!['tema_nombre'] as String,
        textAlign: TextAlign.center,
        style: _style(15),
      ),
      const SizedBox(height: 24),
      _clock(
        c.botOffered
            ? 'para aceptar la invitación'
            : 'para ofrecerte un rival simulado',
      ),
      if (c.botOffered) ...[
        const SizedBox(height: 12),
        Text(
          'No encontramos otro estudiante. El rival simulado jugará según tu nivel.',
          textAlign: TextAlign.center,
          style: _style(14),
        ),
      ],
    ], emphasis: true),
    if (c.botOffered) ...[
      _action(
        'Jugar contra el simulado',
        Icons.smart_toy_outlined,
        c.seconds > 0 ? c.acceptBot : null,
      ),
      const SizedBox(height: 12),
    ],
    _action('Cancelar búsqueda', Icons.close_rounded, c.cancel, primary: false),
  ];

  Widget _score(Data room) {
    Widget side(String alias, int points, Color color) => Expanded(
      child: Column(
        children: [
          Text(
            alias,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: _style(13),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '$points',
              style: _style(30, color: color, weight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
    return Row(
      children: [
        side('Tú', room['mis_puntos'] as int, p.primary),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text('VS', style: _style(13, color: p.textMuted)),
        ),
        side(
          room['rival'] as String? ?? 'Rival',
          room['puntos_rival'] as int,
          p.secondary,
        ),
      ],
    );
  }

  List<Widget> _play() {
    final room = c.room!;
    final q = c.question!;
    final exercise = q['ejercicio'] as Data;
    final code = room['mi_respuesta'] ?? c.pendingChoice;
    return [
      _card([
        if (room['es_oponente_simulado'] == true)
          Text(
            'Rival simulado',
            textAlign: TextAlign.center,
            style: _style(12, color: p.secondary),
          ),
        _score(room),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Text(
              "Pregunta ${q['numero_orden']} de ${room['total_preguntas']}",
              style: _style(14),
            ),
            Text(
              '${c.seconds} s',
              style: _style(17, color: p.primary, weight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: (c.seconds / (q['tiempo_maximo_seg'] as int)).clamp(0.0, 1.0),
          backgroundColor: p.glassBorder,
          color: p.primary,
          borderRadius: BorderRadius.circular(4),
        ),
      ]),
      _card([
        Text(
          exercise['enunciado'] as String,
          style: _style(18, weight: FontWeight.w800),
        ),
        const SizedBox(height: 16),
        for (final option in (exercise['opciones'] as List).cast<Data>()) ...[
          OutlinedButton(
            onPressed:
                c.busy ||
                    c.answered ||
                    c.pendingChoice != null ||
                    c.seconds == 0
                ? null
                : () => c.answer(option['codigo_opcion'] as String),
            style: OutlinedButton.styleFrom(
              alignment: Alignment.centerLeft,
              foregroundColor: p.textMain,
              disabledForegroundColor: p.textMain,
              backgroundColor: code == option['codigo_opcion']
                  ? p.primary.withAlpha(34)
                  : null,
              padding: const EdgeInsets.all(14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              side: BorderSide(
                color: code == option['codigo_opcion']
                    ? p.primary
                    : p.glassBorder,
              ),
            ),
            child: Text(
              "${option['codigo_opcion']}   ${option['texto_opcion']}",
            ),
          ),
          const SizedBox(height: 9),
        ],
        if (c.answered)
          Text(
            'Respuesta guardada. Esperando al rival…',
            style: _style(13, color: p.primary),
          )
        else if (!c.busy && c.pendingChoice != null && c.seconds > 0)
          _action(
            'Reintentar envío',
            Icons.refresh_rounded,
            () => c.answer(c.pendingChoice!),
          ),
      ]),
    ];
  }

  String _outcome(Data r) {
    final diff = (r['mis_puntos'] as int) - (r['puntos_rival'] as int);
    return diff == 0
        ? 'Empate'
        : diff > 0
        ? '¡Ganaste!'
        : 'Ganó tu rival';
  }

  List<Widget> _result(Data room) => [
    _card([
      Text(
        _outcome(room),
        textAlign: TextAlign.center,
        style: _style(24, weight: FontWeight.w800),
      ),
      const SizedBox(height: 5),
      Text(
        room['tema_nombre'] as String,
        textAlign: TextAlign.center,
        style: _style(14, color: p.textMuted),
      ),
      if (room['es_oponente_simulado'] == true)
        Text(
          'Rival simulado',
          textAlign: TextAlign.center,
          style: _style(12, color: p.secondary),
        ),
      const SizedBox(height: 16),
      _score(room),
    ], emphasis: true),
    for (final item in (room['revision'] as List).cast<Data>())
      _card([
        Text(
          item['es_correcta'] == true
              ? 'Correcta · +${item['puntos']} puntos'
              : item['elegida'] == null
              ? 'Sin respuesta'
              : 'Para repasar',
          style: _style(14, color: p.primary),
        ),
        const SizedBox(height: 7),
        Text(
          item['enunciado'] as String,
          style: _style(16, weight: FontWeight.w800),
        ),
        if (item['elegida'] != null)
          Text("Elegiste ${item['elegida']}", style: _style(14)),
        if (item['es_correcta'] != true)
          Text("Respuesta correcta · ${item['correcta']}", style: _style(14)),
        if ((item['explicacion'] as String? ?? '').isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              item['explicacion'] as String,
              style: _style(14, color: p.textMuted),
            ),
          ),
      ]),
    _action(
      c.showingHistory ? 'Volver a mis resultados' : 'Volver a Arena',
      Icons.arrow_back_rounded,
      c.showingHistory ? c.backToHistory : c.load,
    ),
  ];

  List<Widget> _history() => [
    if (c.history.isEmpty)
      _card([Text('Aquí aparecerán tus retos terminados.', style: _style(15))]),
    for (final r in c.history)
      _card([
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            r['tema_nombre'] as String,
            style: _style(16, weight: FontWeight.w800),
          ),
          subtitle: Text(
            "${r['rival']}${r['es_oponente_simulado'] == true ? ' · Simulado' : ''}\n${_outcome(r)} · ${r['mis_puntos']} a ${r['puntos_rival']}",
            style: _style(14, color: p.textMuted),
          ),
          trailing: Icon(Icons.chevron_right_rounded, color: p.primary),
          onTap: c.busy ? null : () => c.openResult(r['id_sesion'] as int),
        ),
      ]),
    _action('Volver a Arena', Icons.arrow_back_rounded, c.load, primary: false),
  ];

  @override
  Widget build(BuildContext context) {
    final content = c.waiting
        ? _wait()
        : c.playing
        ? _play()
        : c.room != null
        ? _result(c.room!)
        : c.showingHistory
        ? _history()
        : c.ready
        ? _lobby()
        : <Widget>[];
    return PopScope<void>(
      canPop:
          allowExit ||
          (!c.busy && !c.active && c.room == null && !c.showingHistory),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_back());
      },
      child: Scaffold(
        backgroundColor: p.bgMain,
        appBar: AppBar(
          backgroundColor: p.bgMain,
          foregroundColor: p.textMain,
          scrolledUnderElevation: 0,
          leading: IconButton(
            onPressed: _back,
            tooltip: 'Volver',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              c.showingHistory && c.room == null ? 'Mis resultados' : 'Arena',
              style: _style(21, weight: FontWeight.w800),
            ),
          ),
          actions: [
            if (!c.active && !c.showingHistory && c.room == null)
              IconButton(
                onPressed: c.busy ? null : c.load,
                tooltip: 'Actualizar',
                icon: const Icon(Icons.refresh_rounded),
              ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                children: [
                  if (c.busy && !c.active)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: LinearProgressIndicator(
                        color: p.primary,
                        backgroundColor: p.glassBorder,
                      ),
                    ),
                  if (c.error != null)
                    _card([
                      Text(c.error!, style: _style(14)),
                      const SizedBox(height: 8),
                      _action(
                        c.active ? 'Recuperar estado' : 'Actualizar Arena',
                        Icons.refresh_rounded,
                        c.active ? c.refresh : c.load,
                        primary: false,
                      ),
                    ]),
                  ...content,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
