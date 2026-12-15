import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/widgets/kadir_motion.dart';
import '../../games/domain/game.dart';
import '../../games/presentation/game_picker.dart';
import '../../games/presentation/rawg_credit.dart';
import '../../home/domain/practice.dart';
import '../../home/presentation/screens/home_screen.dart';
import '../data/local_tutor.dart';
import '../domain/tutor.dart';
import 'tutor_session.dart';

class AnalogyChatScreen extends StatefulWidget {
  final TutorSession session;
  final KadirPalette palette;
  final KadirMascotId mascotId;
  final String name;
  final String initialUniverse;
  final GameChoice? initialGame;
  final VoidCallback onComplete;
  final bool hasPractice;
  final ValueChanged<KadirAnalogyRoute>? onSave;

  const AnalogyChatScreen({
    super.key,
    required this.session,
    required this.palette,
    required this.mascotId,
    required this.name,
    required this.initialUniverse,
    this.initialGame,
    required this.onComplete,
    this.hasPractice = false,
    this.onSave,
  });

  @override
  State<AnalogyChatScreen> createState() => _AnalogyChatScreenState();
}

enum _Menu { restart, topic }

class _AnalogyChatScreenState extends State<AnalogyChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _lastReply = GlobalKey();
  final _actionsStart = GlobalKey();
  late int _messageCount;
  late int _historyCount;
  TutorSession get session => widget.session;
  KadirPalette get p => widget.palette;
  late bool _finished;

  @override
  void initState() {
    super.initState();
    _finished = session.finished;
    _messageCount = session.messages.length;
    _historyCount = _messageCount;
    session.addListener(_changed);
    _scrollToEnd(jump: true);
  }

  @override
  void dispose() {
    session.removeListener(_changed);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!_finished && session.finished) widget.onComplete();
    final newMessage = _messageCount != session.messages.length;
    _messageCount = session.messages.length;
    if (_messageCount == 0) _historyCount = 0;
    setState(() => _finished = session.finished);
    _scrollToEnd(fromReply: newMessage && !session.busy);
  }

  // Si la explicación es larga, muestra el inicio de la respuesta.
  void _scrollToEnd({bool jump = false, bool fromReply = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final target =
          (fromReply ? _lastReply.currentContext : null) ??
          _actionsStart.currentContext;
      if (target == null) return;
      Scrollable.ensureVisible(
        target,
        duration: jump || MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _pickGame([String query = '']) async {
    FocusScope.of(context).unfocus();
    final game = await showGamePicker(context, p, initialQuery: query);
    if (!mounted || game == null || session.stage != TutorStage.familiar) {
      return;
    }
    _input.clear();
    await session.send(game.label, game: game);
  }

  void _submit() {
    if (_input.text.trim().isEmpty || session.busy) return;
    final text = _input.text;
    if (session.stage == TutorStage.familiar) {
      final title = cleanTitle(text).replaceFirst(
        RegExp(r'^(?:juego(?: a)?|conozco(?: bien)?) ', caseSensitive: false),
        '',
      );
      if (knownGame(title)) {
        _pickGame(title);
        return;
      }
      if (const {
        'juegos',
        'videojuegos',
        'gaming',
        'videojuego',
      }.contains(title.toLowerCase())) {
        _pickGame();
        return;
      }
    }
    _input.clear();
    FocusScope.of(context).unfocus();
    session.send(text);
  }

  Future<void> _menu(_Menu option) async {
    if (option == _Menu.topic) {
      Navigator.pop(context, true);
      return;
    }
    final restart = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: p.surface,
        title: Text(
          '¿Empezamos de nuevo?',
          style: TextStyle(color: p.textMain),
        ),
        content: Text(
          'Se borrará esta conversación. Conservarás el progreso y los acordeones guardados.',
          style: TextStyle(color: p.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Cancelar', style: TextStyle(color: p.textMain)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Reiniciar', style: TextStyle(color: p.primary)),
          ),
        ],
      ),
    );
    if (mounted && restart == true) {
      _input.clear();
      session.restart();
    }
  }

  @override
  Widget build(BuildContext context) {
    final intro = session.messages.isEmpty;
    final editing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: p.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: p.bgMain,
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.58),
              radius: 1,
              colors: [
                Color.alphaBlend(
                  p.primary.withValues(alpha: intro ? .10 : .045),
                  p.bgMain,
                ),
                p.bgMain,
              ],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    final scale =
                        MediaQuery.textScalerOf(context).scale(14) / 14;
                    final compact = bounds.maxHeight < 240 * scale;
                    // Al girar el teléfono el teclado puede ocupar casi toda la altura.
                    return Column(
                      children: [
                        if (compact && editing)
                          const SizedBox.shrink()
                        else
                          _header(intro),
                        Expanded(child: intro ? _welcome() : _chat()),
                        _composer(compact: compact),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(bool intro) {
    final plan = session.plan;
    final showProgress = plan != null && session.stage != TutorStage.plan;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
          child: Row(
            children: [
              BackButton(
                color: p.textMain,
                onPressed: () => Navigator.pop(context),
              ),
              if (!intro &&
                  MediaQuery.textScalerOf(context).scale(16) <= 20) ...[
                _mascot(36),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      intro ? 'Analogías' : session.topic.title,
                      maxLines: intro ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.textMain,
                        fontSize: intro ? 20 : 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${widget.name} · ${session.local ? 'Guía local' : 'Tutor'}',
                      style: TextStyle(color: p.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<_Menu>(
                color: p.surface,
                iconColor: p.textMain,
                tooltip: 'Opciones del chat',
                onSelected: _menu,
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: _Menu.topic,
                    child: Text(
                      'Cambiar tema',
                      style: TextStyle(color: p.textMain),
                    ),
                  ),
                  if (!intro)
                    PopupMenuItem(
                      value: _Menu.restart,
                      enabled: !session.busy,
                      child: Text(
                        'Reiniciar conversación',
                        style: TextStyle(
                          color: session.busy ? p.textMuted : p.textMain,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (showProgress)
          InkWell(
            onTap: () => showModalBottomSheet<void>(
              context: context,
              backgroundColor: p.surface,
              useSafeArea: true,
              builder: (_) => SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: _plan(plan),
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          session.finished
                              ? 'Plan completado'
                              : 'Clase ${session.lessonIndex + 1} de ${plan.lessons.length}',
                          style: TextStyle(
                            color: p.primary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Text(
                            'Ver plan',
                            style: TextStyle(color: p.textMuted, fontSize: 13),
                          ),
                          Icon(
                            Icons.expand_more_rounded,
                            color: p.textMuted,
                            size: 18,
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value:
                        session.solved /
                        plan.lessons.fold<int>(
                          0,
                          (n, l) => n + l.questions.length,
                        ),
                    borderRadius: BorderRadius.circular(4),
                    color: p.primary,
                    backgroundColor: p.textMuted.withValues(alpha: .18),
                  ),
                ],
              ),
            ),
          ),
        Divider(height: 1, color: p.textMuted.withValues(alpha: .14)),
      ],
    );
  }

  Widget _mascot(double size) => CustomPaint(
    size: Size.square(size),
    painter: KadirMascotPainter(p, widget.mascotId),
  );

  Widget _welcome() {
    return LayoutBuilder(
      builder: (_, size) {
        final compact = size.maxHeight < 520;
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: compact ? 16 : 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: size.maxHeight,
              maxWidth: 440,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(height: compact ? 6 : 14),
                if (compact)
                  _mascot(60)
                else
                  SizedBox(
                    width: 155,
                    height: 114,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: 110,
                          height: 110,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.primary.withValues(alpha: .05),
                            border: Border.all(
                              color: p.primary.withValues(alpha: .16),
                            ),
                          ),
                        ),
                        _mascot(90),
                        Positioned(
                          left: 12,
                          top: 20,
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            color: p.accent,
                            size: 23,
                          ),
                        ),
                        Positioned(
                          right: 16,
                          bottom: 24,
                          child: Icon(
                            Icons.star_rounded,
                            color: p.secondary,
                            size: 17,
                          ),
                        ),
                      ],
                    ),
                  ),
                SizedBox(height: compact ? 8 : 18),
                Text(
                  session.topic.title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: p.textMain,
                    fontSize: compact ? 21 : 25,
                    height: 1.18,
                    letterSpacing: -.6,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: compact ? 8 : 12),
                Text(
                  '¿Qué parte se te complica? Cuéntame o elige cómo quieres empezar.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: p.textMuted,
                    fontSize: compact ? 15 : 16,
                    height: compact ? 1.3 : 1.45,
                  ),
                ),
                SizedBox(height: compact ? 14 : 26),
                ..._focusChoices(compact: compact),
                SizedBox(height: compact ? 6 : 24),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _chat() => SingleChildScrollView(
    controller: _scroll,
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _bubble('¿Qué parte de «${session.topic.title}» te gustaría entender?'),
        for (final (i, message) in session.messages.indexed)
          KadirReveal(
            key: ValueKey(i),
            animate: i >= _historyCount,
            duration: const Duration(milliseconds: 245),
            delay: message.student
                ? Duration.zero
                : const Duration(milliseconds: 65),
            offset: Offset(message.student ? 14 : -14, 0),
            child: _bubble(
              message.text,
              student: message.student,
              key: i == session.messages.length - 1 ? _lastReply : null,
            ),
          ),
        SizedBox(key: _actionsStart),
        if (session.rawgId != null ||
            (session.stage == TutorStage.familiar &&
                widget.initialGame?.rawgId != null))
          RawgCredit(p.primary),
        if (session.busy)
          Row(
            children: [
              SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: p.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  session.plan == null ? 'Preparando el plan…' : 'Pensando…',
                  style: TextStyle(color: p.textMuted),
                ),
              ),
            ],
          )
        else ...[
          if (session.error != null)
            Semantics(
              liveRegion: true,
              child: Column(
                children: [
                  Text(session.error!, style: TextStyle(color: p.textMain)),
                  _secondary(
                    'Reintentar',
                    Icons.refresh_rounded,
                    session.retry,
                  ),
                ],
              ),
            ),
          ..._actions(),
        ],
      ],
    ),
  );

  Widget _bubble(String text, {bool student = false, Key? key}) => Align(
    key: key,
    alignment: student ? Alignment.centerRight : Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: student ? .85 : 1,
      child: Align(
        alignment: student ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 15),
          decoration: BoxDecoration(
            color: student ? p.primary.withValues(alpha: .14) : p.surface,
            borderRadius: BorderRadius.circular(18).copyWith(
              bottomRight: Radius.circular(student ? 4 : 18),
              bottomLeft: Radius.circular(student ? 18 : 4),
            ),
          ),
          child: Text(
            text,
            style: TextStyle(color: p.textMain, height: 1.5, fontSize: 15),
          ),
        ),
      ),
    ),
  );

  List<Widget> _focusChoices({required bool compact}) => [
    for (final focus in KadirStudyFocus.values)
      _choice(
        focus.label,
        () => session.send(focus.label),
        compact: compact,
        icon: switch (focus) {
          KadirStudyFocus.desdeCero => Icons.spa_outlined,
          KadirStudyFocus.repasoRapido => Icons.history_rounded,
          KadirStudyFocus.modoExamen => Icons.school_outlined,
        },
      ),
  ];

  List<Widget> _actions() {
    switch (session.stage) {
      case TutorStage.difficulty:
        return _focusChoices(compact: true);
      case TutorStage.familiar:
        final favorite = widget.initialUniverse.trim();
        final options = {...LocalTutor.references}..remove('Videojuegos');
        final game =
            widget.initialGame ??
            (knownGame(favorite) ? GameChoice(favorite) : null);
        final category = game == null
            ? LocalTutor.referenceFor(favorite)
            : 'Videojuegos';
        if (favorite.isNotEmpty && (!session.local || category != null)) {
          options.remove(category);
          if (favorite != 'Videojuegos') options.add(favorite);
        }
        return [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              _secondary(
                'Buscar videojuego',
                Icons.search_rounded,
                () => _pickGame(),
              ),
              for (final label in options)
                _secondary(
                  label,
                  switch (label == favorite
                      ? category
                      : LocalTutor.referenceFor(label)) {
                    'Fútbol' => Icons.sports_soccer_rounded,
                    'Videojuegos' => Icons.sports_esports_outlined,
                    'Cocina' => Icons.restaurant_rounded,
                    _ => Icons.star_outline,
                  },
                  () => session.send(
                    label,
                    game: label == favorite ? game : null,
                  ),
                ),
            ],
          ),
        ];
      case TutorStage.plan:
        return [
          _plan(session.plan!),
          _primary('Empezar clase 1', session.advance),
        ];
      case TutorStage.lesson:
        return [
          Wrap(
            spacing: 8,
            children: [
              _secondary(
                'Otro ejemplo',
                Icons.swap_horiz_rounded,
                () => session.send('Otro ejemplo', kind: HelpKind.ejemplo),
              ),
              _secondary(
                'Paso a paso',
                Icons.format_list_numbered_rounded,
                () => session.send('Explícamelo paso a paso'),
              ),
            ],
          ),
          _primary('Practicar', session.advance),
        ];
      case TutorStage.quiz:
        final q = session.question;
        return [
          Text(
            session.lesson.questions.length == 1
                ? 'Práctica breve'
                : 'Pregunta ${session.questionIndex + 1} de ${session.lesson.questions.length}',
            style: TextStyle(
              color: p.primary,
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            q.prompt,
            style: TextStyle(
              color: p.textMain,
              fontSize: 17,
              height: 1.35,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          for (final (i, option) in q.options.indexed)
            _choice(
              option,
              () => session.choose(i),
              letter: String.fromCharCode(65 + i),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: _secondary(
              'Dame una pista',
              Icons.lightbulb_outline_rounded,
              () => session.send('Dame una pista', kind: HelpKind.pista),
            ),
          ),
        ];
      case TutorStage.reviewed:
        return [
          _primary('Empezar clase ${session.lessonIndex + 2}', session.advance),
        ];
      case TutorStage.finished:
        return [
          _panel([
            Icon(Icons.task_alt_rounded, color: p.primary, size: 30),
            const SizedBox(height: 10),
            Text(
              '¡Terminaste el plan!',
              style: TextStyle(
                color: p.textMain,
                fontSize: 19,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              session.plan!.summary,
              style: TextStyle(color: p.textMain, height: 1.45),
            ),
            const SizedBox(height: 10),
            Text(
              session.plan!.rule,
              style: TextStyle(color: p.primary, fontWeight: FontWeight.w600),
            ),
          ]),
          if (widget.hasPractice)
            _primary(
              'Resolver ejercicios del tema',
              () => Navigator.pop(context, false),
              icon: Icons.menu_book_rounded,
            ),
          if (session.saved)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'Acordeón guardado en Progreso',
                textAlign: TextAlign.center,
                style: TextStyle(color: p.primary),
              ),
            )
          else if (widget.onSave != null)
            _primary(
              'Guardar acordeón',
              () => session.save(widget.onSave!),
              icon: Icons.bookmark_add_outlined,
            ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              'Volver al temario',
              style: TextStyle(color: p.textMain),
            ),
          ),
        ];
    }
  }

  Widget _panel(List<Widget> children) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: p.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: p.glassBorder),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );

  Widget _plan(StudyPlan plan) => _panel([
    Text(
      'Tu plan de clases',
      style: TextStyle(
        color: p.textMain,
        fontSize: 18,
        fontWeight: FontWeight.bold,
      ),
    ),
    for (final (i, lesson) in plan.lessons.indexed)
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: p.primary.withValues(alpha: .12),
              child:
                  i < session.lessonIndex ||
                      session.finished ||
                      i == session.lessonIndex &&
                          session.stage == TutorStage.reviewed
                  ? Icon(Icons.check_rounded, color: p.primary, size: 18)
                  : Text(
                      '${i + 1}',
                      style: TextStyle(
                        color: p.primary,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                lesson.title,
                style: TextStyle(
                  color: p.textMain,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
  ]);

  Widget _choice(
    String label,
    VoidCallback action, {
    IconData? icon,
    String? letter,
    bool compact = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: p.textMuted.withValues(alpha: .19)),
        borderRadius: BorderRadius.circular(17),
      ),
      child: InkWell(
        onTap: action,
        borderRadius: BorderRadius.circular(17),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 14,
            vertical: compact ? 8 : 12,
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.primary.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: icon != null
                    ? Icon(icon, color: p.primary, size: 20)
                    : Text(
                        letter!,
                        style: TextStyle(
                          color: p.primary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: p.textMain,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (icon != null)
                Icon(Icons.arrow_forward_rounded, color: p.textMuted, size: 18),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _primary(
    String label,
    VoidCallback action, {
    IconData icon = Icons.arrow_forward_rounded,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: FilledButton.icon(
      icon: Icon(icon, size: 19),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: p.primary,
        foregroundColor: p.isDark ? p.bgMain : Colors.white,
        minimumSize: const Size(0, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      onPressed: action,
    ),
  );

  Widget _secondary(String label, IconData icon, VoidCallback action) =>
      OutlinedButton.icon(
        onPressed: action,
        icon: Icon(icon, size: 17),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: p.primary,
          side: BorderSide(color: p.glassBorder),
          padding: const EdgeInsets.symmetric(horizontal: 14),
        ),
      );

  Widget _composer({required bool compact}) => Padding(
    padding: EdgeInsets.symmetric(horizontal: 16, vertical: compact ? 4 : 10),
    child: TextField(
      controller: _input,
      readOnly: session.busy,
      onSubmitted: (_) => _submit(),
      onTap: () => _scrollToEnd(),
      minLines: 1,
      maxLines: compact ? 1 : 3,
      maxLength: 600,
      textInputAction: TextInputAction.send,
      style: TextStyle(color: p.textMain, fontSize: 15),
      keyboardAppearance: p.isDark ? Brightness.dark : Brightness.light,
      cursorColor: p.primary,
      decoration: InputDecoration(
        counterText: '',
        hintMaxLines: 1,
        hintText: switch (session.stage) {
          TutorStage.difficulty => 'Me cuesta entender…',
          TutorStage.familiar => 'Conozco bien…',
          TutorStage.quiz => 'Tu respuesta o duda…',
          _ => 'Pregúntame algo…',
        },
        hintStyle: TextStyle(color: p.textMuted, fontSize: 15),
        filled: true,
        fillColor: p.surface,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(26),
          borderSide: BorderSide(color: p.glassBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(26),
          borderSide: BorderSide(color: p.primary),
        ),
        contentPadding: const EdgeInsets.only(left: 20, top: 16, bottom: 16),
        suffixIcon: Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ValueListenableBuilder(
            valueListenable: _input,
            builder: (_, value, child) => IconButton.filled(
              tooltip: 'Enviar',
              onPressed: session.busy || value.text.trim().isEmpty
                  ? null
                  : _submit,
              style: IconButton.styleFrom(
                backgroundColor: p.primary,
                foregroundColor: p.isDark ? p.bgMain : Colors.white,
                disabledBackgroundColor: p.primary.withValues(alpha: .13),
                disabledForegroundColor: p.primary,
              ),
              icon: const Icon(Icons.arrow_upward_rounded, size: 22),
            ),
          ),
        ),
      ),
    ),
  );
}
