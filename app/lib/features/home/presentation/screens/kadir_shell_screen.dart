import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/widgets/screen_transitions.dart';
import '../../../analogies/data/api_tutor.dart';
import '../../../analogies/presentation/tutor_session.dart';
import '../../../auth/data/auth_service.dart';
import '../../../arena/data/arena_api.dart';
import '../../../arena/presentation/arena_screen.dart';
import '../../../games/domain/game.dart';
import '../../../settings/presentation/screens/theme_customization_screen.dart';
import '../../../welcome/presentation/screens/welcome_screen.dart';
import '../../data/learning_api.dart';
import 'home_screen.dart';
import 'modes_screen.dart';
import 'practice_screen.dart';
import 'profile_screen.dart';
import 'progress_screen.dart';
import 'skills_screen.dart';

enum _KadirSubView { home, modes, practice, progress, skills, profile }

class KadirShellScreen extends StatefulWidget {
  final KadirPaletteMode initialPalette;
  final LearningApi? learningApi;

  const KadirShellScreen({
    super.key,
    this.initialPalette = KadirPaletteMode.orbita,
    this.learningApi,
  });

  @override
  State<KadirShellScreen> createState() => _KadirShellScreenState();
}

class _KadirShellScreenState extends State<KadirShellScreen> {
  final List<_KadirSubView> _navStack = <_KadirSubView>[_KadirSubView.home];
  final _practiceKey = GlobalKey<KadirPracticeScreenState>();

  bool _backwards = false;
  late KadirPaletteMode _paletteMode;
  KadirMascotId _mascotId = KadirMascotId.lumi;
  String _favoriteUniverse = 'Minecraft';
  GameChoice? _favoriteGame;
  bool _changedUniverse = false;
  final _generation = AuthService.generation;
  String? _token() =>
      _generation == AuthService.generation ? AuthService.accessToken : null;
  late final LearningApi? _api =
      widget.learningApi ??
      (_token() == null ? null : LearningApi(accessToken: _token));
  Course? _course;
  String? _syncError;
  int? _nextLevel;
  Set<int>? _activeWeekdays;
  int? _today;
  int _profileRequest = 0;
  bool _choosingTopic = false;
  Future<void> _writes = Future.value();

  void _queueWrite(Future<void> Function() write, String failure) {
    _writes = _writes.then((_) async {
      if (_token() == null) return;
      try {
        await write();
      } catch (_) {
        if (!mounted || _token() == null) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(failure),
            action: SnackBarAction(
              label: 'Reintentar',
              onPressed: () => _queueWrite(write, failure),
            ),
          ),
        );
      }
    });
  }

  void _watchSession(TutorSession session) {
    if (_api == null || !_api.configured) return;
    Map<String, dynamic>? last;
    session.addListener(() {
      if (!mounted || session.plan == null) {
        last = null;
        return;
      }
      final mark = session.bookmark;
      if (last != null &&
          mark.length == last!.length &&
          mark.entries.every((entry) => last![entry.key] == entry.value)) {
        return;
      }
      last = mark;
      _queueWrite(() async {
        if (last == mark) await _api.bookmark(mark);
      }, 'No se guardó el punto de lectura. El plan sigue en esta sesión.');
    });
  }

  List<KadirSyllabusTopic> _topics(KadirAreaId area) =>
      _course == null ? getKadirSyllabus(area) : _course!.byArea[area] ?? [];

  Future<void> _loadCourse() async {
    final api = _api;
    if (api == null) return;
    if (!api.configured) {
      _syncError = 'Guía local · El avance de práctica no se sincroniza.';
      return;
    }
    try {
      final course = await api.course();
      if (!mounted) return;
      final topics = course.byArea.values.expand((t) => t);
      final last = topics.where((t) => t.id == course.lastCode).firstOrNull;
      setState(() {
        _course = course;
        _syncError = null;
        for (final entry in course.lastByArea.entries) {
          _lastTopicByArea.putIfAbsent(entry.key, () => entry.value);
        }
        _completedTopicIds
          ..clear()
          ..addAll(
            topics
                .where((t) => course.enrollment(t.id)?['completado'] == true)
                .map((t) => t.id),
          );
        if (!_choosingTopic && topics.isNotEmpty) {
          final first = topics
              .where((t) => course.hasLessons(t.id))
              .firstOrNull;
          _rememberTopic(last ?? first ?? topics.first);
        } else if (_currentView == _KadirSubView.practice) {
          final selected = _preferredTopic(_selectedArea);
          if (selected != null) _rememberTopic(selected);
        }
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => _syncError = e is LearningError
              ? e.message
              : 'No se pudo sincronizar el temario.',
        );
      }
    }
  }

  void _progressChanged(Json enrollment) {
    final course = _course;
    if (course == null || !mounted) return;
    final id = enrollment['id_tema'] as int;
    final code = course.byCode.entries
        .where((e) => e.value['id_tema'] == id)
        .firstOrNull
        ?.key;
    if (code == null) return;
    setState(() {
      course.progress[id] = enrollment;
      if (enrollment['completado'] == true) {
        _completedTopicIds.add(code);
      } else {
        _completedTopicIds.remove(code);
      }
    });
    _refreshProfileFromBackend();
  }

  void _changeUniverse(String label, {GameChoice? game}) {
    setState(() {
      _changedUniverse = true;
      _favoriteUniverse = label;
      _favoriteGame = game;
    });
    if (_api != null && _api.configured) {
      _queueWrite(() async {
        if (_favoriteUniverse == label && _favoriteGame == game) {
          await _api.preference(label, game);
        }
      }, 'La preferencia solo se guardó en esta sesión.');
    }
  }

  // Datos reales hidratados desde PostgreSQL (vía AuthService)
  String? _zoneName;
  String _userAlias = 'Estudiante Kadir';
  String _userIdentifier = '@estudiante';
  int _userLevel = 1;
  String _rankTitle = 'Guardián del Portal Óptico';
  int _currentXp = 0;
  late int _streakDays = _api == null ? 1 : 0;

  // Estado académico compartido entre las 6 pantallas
  KadirAreaId _selectedArea = KadirAreaId.logicoMatematico;
  final _lastTopicByArea = <KadirAreaId, String>{};
  String _lastTopicCategory = 'Último tema · Lógico Matemático · Unidad 01';
  String _lastTopicTitle = 'Fracciones y proporciones';

  Map<KadirAreaId, int> get _areaProgress => {
    for (final area in KadirAreaId.values) area: _percentComplete(area),
  };

  int _percentComplete(KadirAreaId area) {
    final topics = _topics(area);
    if (topics.isEmpty) return 0;
    if (_course != null) {
      return (topics.fold<int>(0, (n, t) => n + _course!.percent(t.id)) /
              topics.length)
          .round();
    }
    final done = topics.where((t) => _completedTopicIds.contains(t.id)).length;
    return (done * 100 / topics.length).round();
  }

  // Se descarta al salir de la cuenta. Sin URL, la guía funciona sin red.
  static const _tutorUrl = AuthService.tutorUrl;
  late final _analogyTutor = _tutorUrl.isEmpty
      ? null
      : ApiTutor(
          endpoint: Uri.tryParse(_tutorUrl) ?? Uri(),
          accessToken: _token,
        );
  final _tutorSessions = <String, TutorSession>{};
  final Set<String> _completedTopicIds = <String>{};
  final List<KadirSavedAccordion> _savedAccordions = <KadirSavedAccordion>[];
  final List<String> _reflections = <String>[];
  final List<KadirSkillNode> _skills = List<KadirSkillNode>.from(
    KadirSkillNode.defaults,
  );

  _KadirSubView get _currentView => _navStack.last;
  int get _maxXp =>
      _api == null ? (_userLevel * 200).clamp(200, 999999) : _nextLevel ?? 0;

  @override
  void initState() {
    super.initState();
    _paletteMode = widget.initialPalette;
    AuthService.expired.addListener(_onSessionExpired);
    _hydrateUser(AuthService.currentUser);
    _loadCourse();
    _refreshProfileFromBackend();
  }

  @override
  void dispose() {
    AuthService.expired.removeListener(_onSessionExpired);
    super.dispose();
  }

  void _onSessionExpired() {
    if (!mounted || _generation == AuthService.generation) return;
    _showWelcome();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Tu sesión terminó. Vuelve a iniciar sesión.'),
      ),
    );
  }

  Future<void> _refreshProfileFromBackend() async {
    if (_token() == null) return;
    try {
      final request = ++_profileRequest;
      final fresh = await AuthService().fetchMe();
      if (!mounted || fresh == null || request != _profileRequest) return;
      setState(() => _hydrateUser(fresh));
    } catch (_) {
      // Mantiene los datos cacheados del login si hay microcorte de red
    }
  }

  void _hydrateUser(Map<String, dynamic>? user) {
    if (user == null) return;

    final alias = (user['alias'] as String?)?.trim();
    if (alias != null && alias.isNotEmpty) {
      _userAlias = alias;
    }

    final identificador = (user['identificador'] as String?)?.trim();
    if (identificador != null && identificador.isNotEmpty) {
      _userIdentifier = identificador.startsWith('@')
          ? identificador
          : '@$identificador';
    }

    final perfil = user['perfil'];
    if (perfil is Map<String, dynamic>) {
      _zoneName = perfil['zona']?['nombre_zona'] as String?;
      final puntos = perfil['puntos_totales'];
      if (puntos is int) _currentXp = puntos;

      final racha = perfil['racha_actual_dias'];
      if (racha is int && racha >= 0) _streakDays = racha;
      _nextLevel = perfil.containsKey('siguiente_nivel_xp')
          ? perfil['siguiente_nivel_xp'] as int?
          : _userLevel * 200;
      _activeWeekdays = (perfil['dias_activos'] as List?)
          ?.whereType<int>()
          .toSet();
      _today = perfil['dia_actual'] as int?;
      final game = perfil['videojuego_nombre'] as String?;
      if (!_changedUniverse && game != null && game.isNotEmpty) {
        _favoriteGame = GameChoice(
          game,
          rawgId: perfil['videojuego_rawg_id'] as int?,
          year: perfil['videojuego_anio'] as int?,
        );
        _favoriteUniverse = _favoriteGame!.label;
      }

      final intereses = (perfil['intereses_analogias'] as String?)?.trim();
      if (!_changedUniverse &&
          _favoriteGame == null &&
          intereses != null &&
          intereses.isNotEmpty) {
        _favoriteUniverse = intereses;
      }

      final nivel = perfil['nivel'];
      if (nivel is Map<String, dynamic>) {
        final numero = nivel['numero'];
        if (numero is int && numero > 0) _userLevel = numero;

        final rango = (nivel['nombre_rango'] as String?)?.trim();
        if (rango != null && rango.isNotEmpty) _rankTitle = rango;
      }
    }
  }

  void _navigateTo(_KadirSubView target, {bool backwards = false}) {
    if (_currentView == target) return;
    HapticFeedback.selectionClick();
    setState(() {
      _backwards = backwards;
      _navStack.remove(target);
      _navStack.add(target);
    });
  }

  void _goBack() {
    if (_currentView == _KadirSubView.practice &&
        _practiceKey.currentState?.backToSyllabus() == true) {
      return;
    }
    if (_navStack.length <= 1) return;
    setState(() {
      _backwards = true;
      _navStack.removeLast();
    });
  }

  void _goHome() {
    setState(() {
      _backwards = true;
      _navStack
        ..clear()
        ..add(_KadirSubView.home);
    });
  }

  String _areaLabel(KadirAreaId area) {
    switch (area) {
      case KadirAreaId.logicoMatematico:
        return 'Lógico Matemático';
      case KadirAreaId.comprensionLectora:
        return 'Comprensión Lectora';
      case KadirAreaId.ciencias:
        return 'Ciencias';
    }
  }

  KadirSyllabusTopic? _preferredTopic(KadirAreaId area) {
    final syllabus = _topics(area);
    final pending = syllabus.where((t) => !_completedTopicIds.contains(t.id));
    return pending.where((t) => t.id == _lastTopicByArea[area]).firstOrNull ??
        pending.where((t) => _course?.hasLessons(t.id) == true).firstOrNull ??
        pending.firstOrNull ??
        syllabus.firstOrNull;
  }

  void _handleSelectArea(KadirAreaId area) {
    _choosingTopic = true;
    // No fijar la primera guía local mientras llega el progreso de la cuenta.
    final loading = _api != null && _course == null && _syncError == null;
    final nextTopic = loading ? null : _preferredTopic(area);
    setState(() {
      _selectedArea = area;
      if (nextTopic != null) _rememberTopic(nextTopic);
    });
    _navigateTo(_KadirSubView.practice);
  }

  void _handleTopicSelected(KadirSyllabusTopic topic) {
    _choosingTopic = true;
    setState(() => _rememberTopic(topic));
  }

  void _rememberTopic(KadirSyllabusTopic topic) {
    _selectedArea = topic.area;
    _lastTopicByArea[topic.area] = topic.id;
    _lastTopicCategory =
        'Último tema · ${_areaLabel(topic.area)} · Unidad ${topic.unitNumber}';
    _lastTopicTitle = topic.title;
  }

  void _handleTopicCompleted(String topicId) {
    if (_api != null || _completedTopicIds.contains(topicId)) return;

    setState(() {
      _completedTopicIds.add(topicId);
      _currentXp += 50;
      if (_currentXp >= _maxXp) {
        _userLevel += 1;
      }

      final syllabus = getKadirSyllabus(_selectedArea);
      final completedTopic = syllabus.where((t) => t.id == topicId).firstOrNull;
      if (completedTopic != null) {
        _lastTopicByArea[_selectedArea] = topicId;
        _lastTopicCategory =
            'Completado · ${_areaLabel(_selectedArea)} · Unidad ${completedTopic.unitNumber}';
        _lastTopicTitle = completedTopic.title;
      }
    });
  }

  void _handleSaveAccordion(KadirAnalogyRoute route) {
    final universeId = route.rawgId == null
        ? route.universe
        : 'rawg:${route.rawgId}';
    final id = '${_selectedArea.name}_${route.topic}_$universeId';
    final item = KadirSavedAccordion(
      id: id,
      area: _selectedArea,
      topic: route.topic,
      universe: route.universe,
      rawgId: route.rawgId,
      formalDefinition: route.formalDefinition,
      formulaOrRule: route.formulaOrRule,
    );

    setState(() {
      _savedAccordions.removeWhere((a) => a.id == id);
      _savedAccordions.insert(0, item);
    });
  }

  void _handleSaveReflection(String note) {
    final clean = note.trim();
    if (clean.isEmpty) return;
    setState(() => _reflections.insert(0, clean));
  }

  void _handleSkillExplored(KadirSkillNode updated) {
    setState(() {
      final idx = _skills.indexWhere((s) => s.id == updated.id);
      if (idx != -1) {
        _skills[idx] = updated;
      }
      if (_api != null) return;
      _currentXp += 25;
      if (_currentXp >= _maxXp) {
        _userLevel += 1;
      }
    });
  }

  void _handleOpenPracticeFromSkill(KadirSkillNode skill) {
    setState(() {
      _lastTopicCategory = 'Habilidad · ${skill.category}';
      _lastTopicTitle = skill.title;
    });
    _navigateTo(_KadirSubView.practice);
  }

  void _handleOpenThemeSelector() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (routeContext) => ThemeCustomizationScreen(
          initialMode: _paletteMode,
          onThemeChanged: (mode) => setState(() => _paletteMode = mode),
          onConfirm: () => Navigator.of(routeContext).pop(),
          onBack: () => Navigator.of(routeContext).pop(),
        ),
      ),
    );
  }

  Future<void> _openArena() async {
    final api = ArenaApi(token: _token);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ArenaScreen(api: api, paletteMode: _paletteMode),
      ),
    );
    if (mounted) await _refreshProfileFromBackend();
  }

  void _showWelcome() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => WelcomeScreen(initialPalette: _paletteMode),
      ),
      (route) => false,
    );
  }

  Future<void> _handleLogout() async {
    final messenger = ScaffoldMessenger.of(context);
    final cierre = AuthService.logout();
    _showWelcome();
    try {
      if (await cierre ||
          !messenger.mounted ||
          AuthService.accessToken != null) {
        return;
      }
    } catch (_) {
      if (messenger.mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'No se pudo borrar la sesión guardada en este dispositivo.',
            ),
          ),
        );
      }
      return;
    }
    if (messenger.mounted) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Saliste de este dispositivo. El servidor no pudo confirmar el cierre.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = _paletteMode == KadirPaletteMode.orbita;
    final iconBrightness = isDark ? Brightness.light : Brightness.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: iconBrightness,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: iconBrightness,
      ),
      child: PopScope(
        canPop: _navStack.length <= 1,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _navStack.length > 1) {
            _goBack();
          }
        },
        child: ColoredBox(
          color: KadirPalette.fromMode(_paletteMode).bgMain,
          child: KadirScreenSwitcher(
            backwards: _backwards,
            child: _buildActiveScreen(),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveScreen() {
    switch (_currentView) {
      case _KadirSubView.home:
        return KadirHomeScreen(
          key: const ValueKey('kadir_sub_home'),
          paletteMode: _paletteMode,
          mascotId: _mascotId,
          userAlias: _userAlias,
          userLevel: _userLevel,
          currentXp: _currentXp,
          maxXp: _maxXp,
          streakDays: _streakDays,
          rankTitle: _rankTitle,
          activeWeekdays: _activeWeekdays,
          today: _today,
          lastTopicCategory: _lastTopicCategory,
          lastTopicTitle: _lastTopicTitle,
          onContinueLastTopic: () => _navigateTo(_KadirSubView.practice),
          onOpenModes: () => _navigateTo(_KadirSubView.modes),
          onOpenArena: _openArena,
          onOpenProgress: () => _navigateTo(_KadirSubView.progress),
          onOpenProfile: () => _navigateTo(_KadirSubView.profile),
        );

      case _KadirSubView.modes:
        return KadirModesScreen(
          key: const ValueKey('kadir_sub_modes'),
          paletteMode: _paletteMode,
          userAlias: _userAlias,
          streakDays: _streakDays,
          selectedArea: _selectedArea,
          areaProgress: _areaProgress,
          onSelectArea: _handleSelectArea,
          onBackToHome: _goHome,
          onOpenProgress: () => _navigateTo(_KadirSubView.progress),
          onOpenProfile: () => _navigateTo(_KadirSubView.profile),
        );

      case _KadirSubView.practice:
        return KadirPracticeScreen(
          key: _practiceKey,
          area: _selectedArea,
          paletteMode: _paletteMode,
          mascotId: _mascotId,
          userAlias: _userAlias,
          streakDays: _streakDays,
          initialUniverse: _favoriteUniverse,
          initialGame: _favoriteGame,
          initialTopicId: _lastTopicByArea[_selectedArea],
          course: _course,
          api: _api,
          syncError: _syncError,
          onRetry: _api?.configured == true ? _loadCourse : null,
          onProgress: _progressChanged,
          onSession: _watchSession,
          initialCompletedTopicIds: _completedTopicIds,
          analogyTutor: _analogyTutor,
          tutorSessions: _tutorSessions,
          onTopicSelected: _handleTopicSelected,
          onTopicCompleted: _handleTopicCompleted,
          onSaveAccordion: _handleSaveAccordion,
          onBackToModes: () =>
              _navigateTo(_KadirSubView.modes, backwards: true),
          onBackToHome: _goHome,
          onOpenProgress: () => _navigateTo(_KadirSubView.progress),
          onOpenProfile: () => _navigateTo(_KadirSubView.profile),
        );

      case _KadirSubView.progress:
        return KadirProgressScreen(
          key: const ValueKey('kadir_sub_progress'),
          paletteMode: _paletteMode,
          userAlias: _userAlias,
          userLevel: _userLevel,
          currentXp: _currentXp,
          maxXp: _maxXp,
          streakDays: _streakDays,
          areaProgress: _areaProgress,
          initialReflections: _reflections,
          savedAccordions: _savedAccordions,
          onSaveReflection: _handleSaveReflection,
          onOpenSkills: () => _navigateTo(_KadirSubView.skills),
          onBackToHome: _goHome,
          onOpenProfile: () => _navigateTo(_KadirSubView.profile),
        );

      case _KadirSubView.skills:
        return KadirSkillsScreen(
          key: const ValueKey('kadir_sub_skills'),
          paletteMode: _paletteMode,
          userAlias: _userAlias,
          streakDays: _streakDays,
          initialSkills: _skills,
          onSkillExplored: _handleSkillExplored,
          onOpenPractice: _handleOpenPracticeFromSkill,
          onBackToHome: _goBack,
          onOpenProgress: () => _navigateTo(_KadirSubView.progress),
          onOpenProfile: () => _navigateTo(_KadirSubView.profile),
        );

      case _KadirSubView.profile:
        return KadirProfileScreen(
          key: const ValueKey('kadir_sub_profile'),
          paletteMode: _paletteMode,
          initialMascotId: _mascotId,
          initialUniverse: _favoriteUniverse,
          initialGame: _favoriteGame,
          userAlias: _userAlias,
          userIdentifier: _userIdentifier,
          zoneName: _zoneName,
          totalPoints: _currentXp,
          userLevel: _userLevel,
          streakDays: _streakDays,
          onChangeMascot: (id) => setState(() => _mascotId = id),
          onChangeUniverse: _changeUniverse,
          onChangeGame: (game) => _changeUniverse(game.label, game: game),
          onChangePalette: (mode) {
            setState(() => _paletteMode = mode);
            KadirPaletteChanged(mode).dispatch(context);
          },
          onOpenThemeSelector: _handleOpenThemeSelector,
          onLogout: _handleLogout,
          onBackToHome: _goHome,
          onOpenProgress: () => _navigateTo(_KadirSubView.progress),
        );
    }
  }
}
