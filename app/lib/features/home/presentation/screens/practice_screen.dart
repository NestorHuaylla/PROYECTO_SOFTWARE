import 'dart:ui';

import 'package:flutter/material.dart';

import 'home_screen.dart';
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
  State<KadirPracticeScreen> createState() => _KadirPracticeScreenState();
}

class _KadirPracticeScreenState extends State<KadirPracticeScreen> {
  late final _sessions = widget.tutorSessions ?? <String, TutorSession>{};
  late List<KadirSyllabusTopic> _topics;
  late String _selectedTopicId;
  late Set<String> _completedIds;
  _PracticeStep _step = _PracticeStep.hub;
  final Map<String, int> _directAnswers = {};

  @override
  void initState() {
    super.initState();
    _topics = getKadirSyllabus(widget.area);
    _selectedTopicId = _topics
        .firstWhere(
          (topic) => topic.id == widget.initialTopicId,
          orElse: () => _topics.first,
        )
        .id;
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

  String get _initials {
    final parts = widget.userAlias
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'EK';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  int get _completedInArea =>
      _topics.where((t) => _completedIds.contains(t.id)).length;

  void _selectTopic(KadirSyllabusTopic topic) {
    setState(() {
      _selectedTopicId = topic.id;
    });
    widget.onTopicSelected?.call(topic);
  }

  void _markTopicDone(String id) {
    if (!_completedIds.contains(id)) {
      setState(() => _completedIds.add(id));
      widget.onTopicCompleted?.call(id);
    }
  }

  Future<void> _openTutor() async {
    final topic = _selectedTopic;
    final session = _sessions.putIfAbsent(
      topic.id,
      () => TutorSession(
        topic,
        widget.analogyTutor ??
            LocalTutor(generateRoute: widget.onGenerateAnalogyRoute),
      ),
    );
    final toSyllabus = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AnalogyChatScreen(
          session: session,
          palette: KadirPalette.fromMode(widget.paletteMode),
          mascotId: widget.mascotId,
          name: _mascotName,
          initialUniverse: widget.initialUniverse,
          initialGame: widget.initialGame,
          onComplete: () => _markTopicDone(topic.id),
          onSave: widget.onSaveAccordion,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      if (toSyllabus == true) _step = _PracticeStep.hub;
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
                        vertical: 14,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 1. CABECERA SUPERIOR UNIFICADA
                          _buildTopHeader(context, palette),
                          const SizedBox(height: 14),

                          // 2. CONTENIDO SEGÚN PASO ACTIVO
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              child: _buildBodyForStep(palette, isWide),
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
    switch (_step) {
      case _PracticeStep.hub:
        return _buildHubView(palette, isWide);
      case _PracticeStep.directStudy:
        return _buildDirectStudyView(palette, isWide);
    }
  }

  /// CABECERA SUPERIOR (Volver al Inicio + Racha + Perfil)
  Widget _buildTopHeader(BuildContext context, KadirPalette palette) {
    final pillBg = palette.isDark
        ? _pAlpha(palette.surface, 0.78)
        : _pAlpha(Colors.white, 0.84);

    return Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _PracticePillButton(
          onTap: widget.onBackToHome ?? () => Navigator.maybePop(context),
          bgColor: pillBg,
          borderColor: palette.glassBorder,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.arrow_back_rounded, size: 16, color: palette.textMain),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Volver al Inicio',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: palette.textMain,
                  ),
                ),
              ),
            ],
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _PracticePillButton(
              onTap: widget.onOpenProgress,
              bgColor: pillBg,
              borderColor: palette.glassBorder,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.local_fire_department_rounded,
                    size: 16,
                    color: palette.accent,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '${widget.streakDays} ${widget.streakDays == 1 ? 'día' : 'días'}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: palette.textMain,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _PracticePillButton(
              onTap: widget.onOpenProfile,
              bgColor: pillBg,
              borderColor: palette.glassBorder,
              borderRadius: 999,
              padding: EdgeInsets.zero,
              child: SizedBox(
                width: 40,
                height: 40,
                child: Center(
                  child: Text(
                    _initials,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: palette.textMain,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// ==========================================================================
  /// VISTA 1: TEMARIO DE APRENDIZAJE
  /// ==========================================================================
  Widget _buildHubView(KadirPalette palette, bool isWide) {
    final pillBg = palette.isDark
        ? _pAlpha(palette.surface, 0.78)
        : _pAlpha(Colors.white, 0.84);

    return Column(
      key: const ValueKey('practice-hub'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Sub-cabecera limpia del área (Sin "Práctica · Prisma")
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _areaName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: palette.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            _PracticePillButton(
              onTap: widget.onBackToModes ?? () => Navigator.maybePop(context),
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
        Expanded(
          child: LayoutBuilder(
            builder: (_, constraints) {
              if (constraints.maxHeight < 360 ||
                  MediaQuery.textScalerOf(context).scale(14) > 18) {
                return SingleChildScrollView(
                  child: _buildSyllabusCard(palette, shrinkWrap: true),
                );
              }
              return _buildSyllabusCard(palette);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSyllabusCard(KadirPalette palette, {bool shrinkWrap = false}) {
    final topicList = Column(
      mainAxisSize: MainAxisSize.min,
      children: _topics.map((topic) {
        final selected = topic.id == _selectedTopicId;
        final done = _completedIds.contains(topic.id);
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _selectTopic(topic),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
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
                            : Text(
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
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            topic.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: palette.textMain,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            topic.shortGoal,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: palette.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_sessions[topic.id]?.messages.isNotEmpty ?? false)
                      Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 16,
                        color: palette.primary,
                        semanticLabel: 'Conversación guardada en la sesión',
                      )
                    else
                      Text(
                        topic.durationLabel,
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

    final hasChat = _sessions[_selectedTopicId]?.messages.isNotEmpty ?? false;
    final footerBar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _selectedTopic.title,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: palette.textMain,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _selectedTopic.formulaOrRule,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: palette.textMuted),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _openTutor,
          icon: const Icon(Icons.auto_awesome_rounded, size: 18),
          label: Text(hasChat ? 'Retomar analogías' : 'Aprender con analogías'),
          style: FilledButton.styleFrom(
            backgroundColor: palette.primary,
            foregroundColor: palette.isDark ? palette.bgMain : Colors.white,
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        TextButton.icon(
          onPressed: () => setState(() => _step = _PracticeStep.directStudy),
          icon: const Icon(Icons.menu_book_rounded, size: 17),
          label: const Text('Estudiar contenido directo'),
          style: TextButton.styleFrom(foregroundColor: palette.textMain),
        ),
      ],
    );

    return _PracticeGlassCard(
      palette: palette,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: shrinkWrap ? MainAxisSize.min : MainAxisSize.max,
        children: [
          Row(
            children: [
              Icon(Icons.layers_rounded, size: 17, color: palette.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Temario de aprendizaje',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
          if (shrinkWrap)
            topicList
          else
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: topicList,
              ),
            ),
          const SizedBox(height: 6),
          footerBar,
        ],
      ),
    );
  }

  Widget _buildDirectStudyView(KadirPalette palette, bool isWide) {
    final topic = _selectedTopic;
    final selectedAnswer = _directAnswers[topic.id];
    final isCorrect = selectedAnswer == topic.correctOptionIndex;

    return SingleChildScrollView(
      key: const ValueKey('direct-study'),
      physics: const BouncingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Barra superior de estudio directo
          Row(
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
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  topic.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: isWide ? 22 : 18,
                    fontWeight: FontWeight.w800,
                    color: palette.textMain,
                  ),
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
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final Widget child;

  const _PracticePillButton({
    required this.onTap,
    required this.bgColor,
    required this.borderColor,
    required this.child,
    this.borderRadius = 16,
    this.padding = const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(borderRadius),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(borderRadius),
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
