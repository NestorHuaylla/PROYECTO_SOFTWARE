import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../../core/widgets/screen_transitions.dart';
import 'section_header.dart';
import 'home_screen.dart';
import '../../data/learning_api.dart';
import 'published_study.dart';
import '../../../analogies/data/local_tutor.dart';
import '../../../games/domain/game.dart';

import '../../domain/practice.dart';
import '../../../analogies/domain/tutor.dart';
import '../../../analogies/presentation/analogy_chat_screen.dart';
import '../../../analogies/presentation/tutor_session.dart';

export '../../domain/practice.dart';

Color _pAlpha(Color color, double opacity) {
  return color.withAlpha((opacity.clamp(0.0, 1.0) * 255).round());
}

enum _PracticeStep { hub, directStudy }

class KadirPracticeScreen extends StatefulWidget {
  final Course? course;
  final LearningApi? api;
  final String? syncError;
  final VoidCallback? onRetry;
  final ValueChanged<Json>? onProgress;
  final ValueChanged<TutorSession>? onSession;
  final KadirAreaId area;
  final KadirPaletteMode paletteMode;
  final KadirMascotId mascotId;
  final String userAlias;
  final int streakDays;
  final String initialUniverse;
  final GameChoice? initialGame;
  final String? initialTopicId;
  final Set<String> initialCompletedTopicIds;

  final RouteGenerator? onGenerateAnalogyRoute;
  final AnalogyTutor? analogyTutor;
  final Map<String, TutorSession>? tutorSessions;

  final ValueChanged<KadirSyllabusTopic>? onTopicSelected;
  final ValueChanged<String>? onTopicCompleted;
  final ValueChanged<KadirAnalogyRoute>? onSaveAccordion;
  final VoidCallback? onBackToModes;
  final VoidCallback? onBackToHome;
  final VoidCallback? onOpenProgress;
  final VoidCallback? onOpenProfile;

  const KadirPracticeScreen({
    super.key,
    required this.area,
    this.course,
    this.api,
    this.syncError,
    this.onRetry,
    this.onProgress,
    this.onSession,
    this.paletteMode = KadirPaletteMode.aurora,
    this.mascotId = KadirMascotId.lumi,
    this.userAlias = 'Estudiante Kadir',
    this.streakDays = 3,
    this.initialUniverse = 'Minecraft',
    this.initialGame,
    this.initialTopicId,
    this.initialCompletedTopicIds = const {},
    this.onGenerateAnalogyRoute,
    this.analogyTutor,
    this.tutorSessions,
    this.onTopicSelected,
    this.onTopicCompleted,
    this.onSaveAccordion,
    this.onBackToModes,
    this.onBackToHome,
    this.onOpenProgress,
    this.onOpenProfile,
  });

  @override
  State<KadirPracticeScreen> createState() => KadirPracticeScreenState();
}

class KadirPracticeScreenState extends State<KadirPracticeScreen> {
  late final _sessions = widget.tutorSessions ?? <String, TutorSession>{};
  late List<KadirSyllabusTopic> _topics;
  late String _selectedTopicId;
  late Set<String> _completedIds;
  int? _level;
  _PracticeStep _step = _PracticeStep.hub;
  bool _opening = false;
  List<KadirSyllabusTopic> get _catalog => widget.course == null
      ? getKadirSyllabus(widget.area)
      : widget.course!.byArea[widget.area] ?? [];

  Iterable<KadirSyllabusTopic> get _visibleTopics => _level == null
      ? _topics
      : _topics.where((topic) => topic.difficultyLevel == _level);

  String get _initialId {
    final preferred =
        widget.initialTopicId ?? widget.course?.lastByArea[widget.area];
    return _topics.where((t) => t.id == preferred).firstOrNull?.id ??
        _topics
            .where((t) => widget.course?.hasLessons(t.id) == true)
            .firstOrNull
            ?.id ??
        _topics.firstOrNull?.id ??
        '';
  }

  bool backToSyllabus() {
    if (_step == _PracticeStep.hub) return false;
    setState(() => _step = _PracticeStep.hub);
    return true;
  }

  void _filterLevel(int? level) {
    if (_level == level) return;
    setState(() {
      _level = level;
      if (!_visibleTopics.any((topic) => topic.id == _selectedTopicId)) {
        _selectedTopicId = _visibleTopics.first.id;
      }
    });
  }

  @override
  void didUpdateWidget(KadirPracticeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.course != oldWidget.course || widget.area != oldWidget.area) {
      _topics = _catalog;
      if (widget.area != oldWidget.area ||
          oldWidget.course == null ||
          !_topics.any((t) => t.id == _selectedTopicId)) {
        _selectedTopicId = _initialId;
        _step = _PracticeStep.hub;
      }
      if (widget.area != oldWidget.area ||
          !_visibleTopics.any((topic) => topic.id == _selectedTopicId)) {
        _level = null;
      }
    }
    if (widget.course != null) {
      _completedIds = {...widget.initialCompletedTopicIds};
    }
  }

  final Map<String, int> _directAnswers = {};

  @override
  void initState() {
    super.initState();
    _topics = _catalog;
    _selectedTopicId = _initialId;
    _completedIds = Set<String>.from(widget.initialCompletedTopicIds);
  }

  KadirSyllabusTopic get _selectedTopic => _topics.firstWhere(
    (t) => t.id == _selectedTopicId,
    orElse: () => _topics.first,
  );

  String get _areaName {
    switch (widget.area) {
      case KadirAreaId.logicoMatematico:
        return 'Lógico Matemático';
      case KadirAreaId.comprensionLectora:
        return 'Comprensión Lectora';
      case KadirAreaId.ciencias:
        return 'Ciencias';
    }
  }

  String get _mascotName {
    switch (widget.mascotId) {
      case KadirMascotId.kitsune:
        return 'Kitsune';
      case KadirMascotId.yaka:
        return 'Yaka';
      case KadirMascotId.lumi:
        return 'Lumi';
    }
  }

  int get _completedInArea =>
      _topics.where((t) => _completedIds.contains(t.id)).length;

  void _selectTopic(KadirSyllabusTopic topic, {bool study = false}) {
    if (_opening || _step != _PracticeStep.hub) return;
    setState(() {
      _selectedTopicId = topic.id;
      if (study) _step = _PracticeStep.directStudy;
    });
    widget.onTopicSelected?.call(topic);
  }

  void _markTopicDone(String id) {
    if (widget.api == null && !_completedIds.contains(id)) {
      setState(() => _completedIds.add(id));
      widget.onTopicCompleted?.call(id);
    }
  }

  Future<TutorSession?> _prepareSession(KadirSyllabusTopic topic) async {
    final existing = _sessions[topic.id];
    if (existing != null) return existing;
    final mark = widget.course?.bookmarks[topic.id];
    final fallback = LocalTutor(generateRoute: widget.onGenerateAnalogyRoute);
    final defaultTutor = widget.analogyTutor ?? fallback;
    TutorSession session = TutorSession(topic, defaultTutor);
    if (mark != null && widget.api != null) {
      final local = mark['local'] == true;
      final tutor = local ? fallback : defaultTutor;
      final reference = mark['referencia'] as String;
      final id = mark['videojuego_rawg_id'] as int?;
      final request = StudyRequest(
        topic: topic,
        focus: KadirStudyFocus.values.byName(mark['enfoque'] as String),
        difficulty: 'Retomar la clase',
        familiar: reference,
        game:
            id != null || (local && !LocalTutor.references.contains(reference))
            ? GameChoice(reference, rawgId: id)
            : null,
      );
      try {
        if (!local && widget.analogyTutor == null) {
          throw const LearningError(
            'El tutor remoto no está configurado.',
            404,
          );
        }
        final plan = local
            ? await tutor.createPlan(request)
            : await widget.api!.plan(mark['plan_id'] as String);
        session = TutorSession(topic, tutor)..restore(request, plan, mark);
      } on LearningError catch (e) {
        if (!mounted) return null;
        if (e.status != 404) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.message)));
          return null;
        }
        final restart = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Resumen de tu plan'),
            content: SingleChildScrollView(
              child: Text(
                "Clase ${mark['clase_actual']} de ${mark['total_clases']} · $reference\n\n${mark['resumen']}\n\nEl plan temporal ya no está disponible. Puedes crear otro cuando quieras.",
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Volver'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Nuevo plan'),
              ),
            ],
          ),
        );
        if (restart != true) return null;
      }
    }
    if (!mounted) return null;
    _sessions[topic.id] = session;
    widget.onSession?.call(session);
    return session;
  }

  Future<void> _openTutor() async {
    if (_opening) return;
    final topic = widget.course?.guides[_selectedTopicId] ?? _selectedTopic;
    widget.onTopicSelected?.call(_selectedTopic);
    setState(() => _opening = true);
    TutorSession? session;
    try {
      session = await _prepareSession(topic);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No pudimos retomar la clase. Vuelve a intentarlo.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
    if (!mounted || session == null || _selectedTopicId != topic.id) return;
    final activeSession = session;
    final toSyllabus = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AnalogyChatScreen(
          session: activeSession,
          hasPractice: widget.course?.hasLessons(topic.id) ?? false,
          palette: KadirPalette.fromMode(widget.paletteMode),
          mascotId: widget.mascotId,
          name: _mascotName,
          initialUniverse: widget.initialUniverse,
          initialGame: widget.initialGame,
          onComplete: () {
            if (widget.api == null) _markTopicDone(topic.id);
          },
          onSave: widget.onSaveAccordion,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      if (toSyllabus == true) _step = _PracticeStep.hub;
      if (toSyllabus == false) _step = _PracticeStep.directStudy;
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = KadirPalette.fromMode(widget.paletteMode);

    return Scaffold(
      backgroundColor: palette.bgMain,
      body: Stack(
        children: [
          Positioned.fill(child: _PracticeBackdrop(palette: palette)),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 860;
                final hPadding = isWide ? 32.0 : 16.0;

                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1040),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: hPadding,
                        vertical: 16,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 1. CABECERA SUPERIOR UNIFICADA
                          KadirSectionHeader(
                            palette: palette,
                            userAlias: widget.userAlias,
                            streakDays: widget.streakDays,
                            onBack: widget.onBackToHome,
                            onOpenProgress: widget.onOpenProgress,
                            onOpenProfile: widget.onOpenProfile,
                          ),
                          const SizedBox(height: 14),

                          // 2. CONTENIDO SEGÚN PASO ACTIVO
                          Expanded(
                            child: KadirScreenSwitcher(
                              backwards: _step == _PracticeStep.hub,
                              child: Align(
                                key: ValueKey(_step),
                                alignment: Alignment.topCenter,
                                child: _buildBodyForStep(palette, isWide),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBodyForStep(KadirPalette palette, bool isWide) {
    if (widget.api != null &&
        widget.course == null &&
        widget.syncError == null) {
      return Center(child: CircularProgressIndicator(color: palette.primary));
    }
    if (_topics.isEmpty) {
      return Center(
        child: Text(
          'Aún no hay temas publicados en esta área.',
          style: TextStyle(color: palette.textMain),
        ),
      );
    }
    switch (_step) {
      case _PracticeStep.hub:
        return _buildHubView(palette, isWide);
      case _PracticeStep.directStudy:
        final row = widget.course?.byCode[_selectedTopicId];
        if (row != null &&
            row['total_microlecciones'] > 0 &&
            widget.api != null) {
          return PublishedStudy(
            key: ValueKey(row['id_tema']),
            api: widget.api!,
            topicId: row['id_tema'] as int,
            palette: palette,
            onBack: () => setState(() => _step = _PracticeStep.hub),
            onProgress: (enrollment) {
              if (!mounted) return;
              widget.onProgress?.call(enrollment);
            },
          );
        }
        return _buildDirectStudyView(palette, isWide);
    }
  }

  /// ==========================================================================
  /// VISTA 1: TEMARIO DE APRENDIZAJE
  /// ==========================================================================
  Widget _buildHubView(KadirPalette palette, bool isWide) {
    final pillBg = palette.isDark
        ? _pAlpha(palette.surface, 0.78)
        : _pAlpha(Colors.white, 0.84);

    return SingleChildScrollView(
      key: PageStorageKey('practice-hub-${widget.area.name}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            runSpacing: 10,
            spacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _areaName,
                    style: TextStyle(
                      fontSize: isWide ? 26 : 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: palette.textMain,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$_completedInArea/${_topics.length} temas completados',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: palette.textMuted,
                    ),
                  ),
                ],
              ),
              _PracticePillButton(
                onTap:
                    widget.onBackToModes ?? () => Navigator.maybePop(context),
                bgColor: pillBg,
                borderColor: palette.glassBorder,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.arrow_back_rounded,
                      size: 15,
                      color: palette.textMain,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Áreas',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: palette.textMain,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),
          _buildSyllabusCard(palette),
        ],
      ),
    );
  }

  Widget _buildSyllabusCard(KadirPalette palette) {
    final compact =
        MediaQuery.sizeOf(context).width < 365 ||
        MediaQuery.textScalerOf(context).scale(14) > 17;
    final levels =
        _topics.map((t) => t.difficultyLevel).whereType<int>().toSet().toList()
          ..sort();
    final topicList = Column(
      mainAxisSize: MainAxisSize.min,
      children: _visibleTopics.map((topic) {
        final selected = topic.id == _selectedTopicId;
        final done = _completedIds.contains(topic.id);
        final progress = widget.course?.enrollment(topic.id);
        final total = progress?['ejercicios_totales_tema'] as int? ?? 0;
        final details = [
          if (total > 0)
            "${progress?['ejercicios_completados'] ?? 0} de $total ejercicios",
          if (topic.shortGoal.isNotEmpty) topic.shortGoal,
        ].join(' · ');
        final published =
            widget.api != null && widget.course?.hasLessons(topic.id) == true;
        final hasGuide =
            widget.course == null ||
            widget.course!.guides.containsKey(topic.id);
        final hasChat =
            (_sessions[topic.id]?.messages.isNotEmpty ?? false) ||
            widget.course?.bookmarks[topic.id] != null;
        final level = topic.difficultyLevel;
        final label = widget.course == null
            ? topic.durationLabel
            : level == null
            ? 'Sin nivel'
            : 'Nivel $level';
        return Padding(
          key: ValueKey(topic.id),
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: !published && !hasGuide
                  ? null
                  : () => _selectTopic(topic, study: published),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 10 : 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: selected
                      ? _pAlpha(palette.primary, palette.isDark ? 0.16 : 0.08)
                      : (palette.isDark
                            ? _pAlpha(palette.surface, 0.55)
                            : _pAlpha(Colors.white, 0.65)),
                  border: Border.all(
                    color: selected ? palette.primary : palette.glassBorder,
                    width: selected ? 1.6 : 1.1,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: done
                            ? const Color(0xFF0D9488)
                            : (selected
                                  ? palette.primary
                                  : _pAlpha(palette.primary, 0.14)),
                      ),
                      child: Center(
                        child: done
                            ? const Icon(
                                Icons.check_rounded,
                                size: 17,
                                color: Colors.white,
                              )
                            : FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  topic.unitNumber,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: selected
                                        ? (palette.isDark
                                              ? palette.bgMain
                                              : Colors.white)
                                        : palette.primary,
                                  ),
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            topic.title,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: palette.textMain,
                            ),
                          ),
                          const SizedBox(height: 2),
                          if (details.isNotEmpty)
                            Text(
                              details,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: palette.textMuted,
                              ),
                            ),
                          if (widget.course != null || compact)
                            Text(
                              widget.course == null
                                  ? label
                                  : '$label · ${topic.formulaOrRule}',
                              style: TextStyle(
                                fontSize: 11,
                                color: palette.primary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (published && hasGuide)
                      IconButton(
                        tooltip: 'Analogías de ${topic.title}',
                        onPressed: _opening
                            ? null
                            : () {
                                setState(() => _selectedTopicId = topic.id);
                                _openTutor();
                              },
                        icon: Icon(
                          hasChat
                              ? Icons.chat_bubble_outline_rounded
                              : Icons.auto_awesome_rounded,
                          size: 19,
                          color: palette.primary,
                        ),
                      )
                    else if (hasChat)
                      Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 16,
                        color: palette.primary,
                        semanticLabel: 'Plan de analogías disponible',
                      )
                    else if (published)
                      Icon(Icons.chevron_right_rounded, color: palette.primary)
                    else if (!compact && widget.course == null)
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: selected ? palette.primary : palette.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );

    final hasChat =
        (_sessions[_selectedTopicId]?.messages.isNotEmpty ?? false) ||
        widget.course?.bookmarks[_selectedTopicId] != null;
    final guide = widget.course?.guides[_selectedTopicId];
    final hasGuide = widget.course == null || guide != null;
    final published =
        widget.api != null &&
        widget.course?.hasLessons(_selectedTopicId) == true;
    final footerBar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _selectedTopic.title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: palette.textMain,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _selectedTopic.formulaOrRule,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: palette.textMuted),
        ),
        const SizedBox(height: 10),
        if (widget.syncError != null && widget.onRetry == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              widget.syncError!,
              textAlign: TextAlign.center,
              style: TextStyle(color: palette.textMuted, fontSize: 12),
            ),
          )
        else if (widget.syncError != null)
          TextButton(
            onPressed: widget.onRetry,
            child: Text(
              '${widget.syncError} Reintentar',
              style: TextStyle(color: palette.primary),
            ),
          ),
        if (hasGuide)
          FilledButton.icon(
            onPressed: _opening ? null : _openTutor,
            icon: const Icon(Icons.auto_awesome_rounded, size: 18),
            label: Text(
              hasChat ? 'Retomar analogías' : 'Aprender con analogías',
            ),
            style: FilledButton.styleFrom(
              backgroundColor: palette.primary,
              foregroundColor: palette.isDark ? palette.bgMain : Colors.white,
              minimumSize: const Size(0, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        if (published || hasGuide)
          TextButton.icon(
            onPressed: _opening
                ? null
                : () => _selectTopic(_selectedTopic, study: true),
            icon: const Icon(Icons.menu_book_rounded, size: 17),
            label: Text(
              published
                  ? 'Estudiar microlecciones'
                  : widget.api == null
                  ? 'Estudiar contenido directo'
                  : 'Practicar sin guardar',
            ),
            style: TextButton.styleFrom(foregroundColor: palette.textMain),
          ),
      ],
    );

    return _PracticeGlassCard(
      palette: palette,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.layers_rounded, size: 17, color: palette.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Temario de aprendizaje',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: palette.textMain,
                  ),
                ),
              ),
              Icon(
                Icons.touch_app_outlined,
                size: 17,
                color: palette.textMuted,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (levels.length > 1) ...[
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final level in <int?>[null, ...levels])
                  ChoiceChip(
                    label: Text(level == null ? 'Todos' : 'Nivel $level'),
                    selected: _level == level,
                    onSelected: _opening ? null : (_) => _filterLevel(level),
                    showCheckmark: false,
                    selectedColor: palette.primary,
                    backgroundColor: palette.surface,
                    side: BorderSide(
                      color: _level == level
                          ? palette.primary
                          : palette.glassBorder,
                    ),
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                      color: _level == level
                          ? palette.onPrimary
                          : palette.textMain,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          topicList,
          const SizedBox(height: 6),
          footerBar,
        ],
      ),
    );
  }

  Widget _buildDirectStudyView(KadirPalette palette, bool isWide) {
    final topic = widget.course?.guides[_selectedTopicId] ?? _selectedTopic;
    final selectedAnswer = _directAnswers[topic.id];
    final isCorrect = selectedAnswer == topic.correctOptionIndex;

    return SingleChildScrollView(
      key: const ValueKey('direct-study'),
      physics: const BouncingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Barra superior de estudio directo
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _PracticePillButton(
                onTap: () => setState(() => _step = _PracticeStep.hub),
                bgColor: palette.isDark
                    ? _pAlpha(palette.surface, 0.8)
                    : _pAlpha(Colors.white, 0.86),
                borderColor: palette.glassBorder,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.arrow_back_rounded,
                      size: 15,
                      color: palette.textMain,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Temario',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: palette.textMain,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                topic.title,
                style: TextStyle(
                  fontSize: isWide ? 22 : 18,
                  fontWeight: FontWeight.w800,
                  color: palette.textMain,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Concepto + Fórmula + Pasos
          _PracticeGlassCard(
            palette: palette,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Concepto clave',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: palette.primary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  topic.coreConcept,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: palette.textMain,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: _pAlpha(
                      palette.primary,
                      palette.isDark ? 0.16 : 0.08,
                    ),
                    border: Border.all(color: _pAlpha(palette.primary, 0.35)),
                  ),
                  child: Text(
                    topic.formulaOrRule,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: palette.textMain,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                ...topic.keySteps.asMap().entries.map(
                  (e) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${e.key + 1}. ',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: palette.primary,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            e.value,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: palette.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Ejemplo resuelto + Comprobación rápida
          _PracticeGlassCard(
            palette: palette,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ejemplo resuelto',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: palette.secondary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  topic.examplePrompt,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: palette.textMain,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  topic.exampleResolution,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: palette.textMuted,
                  ),
                ),
                const Divider(height: 24),
                Text(
                  'Comprobación rápida',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: palette.primary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  topic.checkQuestion,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: palette.textMain,
                  ),
                ),
                const SizedBox(height: 10),
                ...topic.checkOptions.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final chosen = selectedAnswer == idx;
                  final right = idx == topic.correctOptionIndex;
                  Color borderCol = palette.glassBorder;
                  if (selectedAnswer != null && right) {
                    borderCol = const Color(0xFF0D9488);
                  } else if (chosen && !right) {
                    borderCol = const Color(0xFFE11D48);
                  }

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        setState(() => _directAnswers[topic.id] = idx);
                        if (right) _markTopicDone(topic.id);
                      },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: borderCol,
                            width: chosen || (selectedAnswer != null && right)
                                ? 1.8
                                : 1.1,
                          ),
                          color: palette.isDark
                              ? _pAlpha(palette.surface, 0.65)
                              : _pAlpha(Colors.white, 0.78),
                        ),
                        child: Text(
                          entry.value,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: palette.textMain,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
                if (selectedAnswer != null) ...[
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: _pAlpha(
                        isCorrect
                            ? const Color(0xFF0D9488)
                            : const Color(0xFFD97706),
                        0.14,
                      ),
                    ),
                    child: Text(
                      isCorrect
                          ? '¡Correcto! ${topic.checkExplanation}'
                          : 'Pista: ${topic.checkExplanation}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: palette.textMain,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _openTutor,
                      icon: const Icon(Icons.bolt_rounded, size: 16),
                      label: const Text('Aprender con analogías'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: palette.primary,
                        foregroundColor: palette.isDark
                            ? palette.bgMain
                            : Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () {
                        setState(() => _step = _PracticeStep.hub);
                      },
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: palette.glassBorder),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        'Volver al temario',
                        style: TextStyle(color: palette.textMain),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// ============================================================================
/// 3. TARJETA CRISTALINA, PILL Y FONDO COMPARTIDOS
/// ============================================================================

class _PracticeGlassCard extends StatelessWidget {
  final KadirPalette palette;
  final EdgeInsetsGeometry padding;
  final Widget child;

  const _PracticeGlassCard({
    required this.palette,
    required this.padding,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: palette.cardGlassGradient,
            ),
            border: Border.all(color: palette.glassBorder, width: 1.3),
            boxShadow: [
              BoxShadow(
                color: _pAlpha(
                  palette.isDark ? Colors.black : palette.primary,
                  palette.isDark ? 0.34 : 0.09,
                ),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

class _PracticePillButton extends StatelessWidget {
  final VoidCallback? onTap;
  final Color bgColor;
  final Color borderColor;
  final Widget child;

  const _PracticePillButton({
    required this.onTap,
    required this.bgColor,
    required this.borderColor,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor, width: 1.2),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _PracticeBackdrop extends StatelessWidget {
  final KadirPalette palette;

  const _PracticeBackdrop({required this.palette});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: -90,
          left: -70,
          child: Container(
            width: 300,
            height: 300,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  _pAlpha(palette.primary, palette.isDark ? 0.22 : 0.16),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
        Positioned(
          bottom: -100,
          right: -60,
          child: Container(
            width: 320,
            height: 320,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  _pAlpha(palette.secondary, palette.isDark ? 0.20 : 0.15),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
