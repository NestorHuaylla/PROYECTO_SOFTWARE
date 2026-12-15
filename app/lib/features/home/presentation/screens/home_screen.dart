import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/kadir_motion.dart';
export '../../../../core/theme/app_colors.dart' show KadirPaletteMode;

/// ============================================================================
/// 1. MODELOS DE TEMA Y MASCOTA (Sincronizados con Aurora / Órbita / Prisma)
/// ============================================================================

enum KadirMascotId { lumi, kitsune, yaka }

class KadirPalette {
  final String name;
  final bool isDark;
  final Color bgMain;
  final Color surface;
  final Color primary;
  final Color secondary;
  final Color accent;
  final Color textMain;
  final Color textMuted;
  final Color glassBorder;
  final List<Color> cardGlassGradient;
  final List<Color> primaryBtnGradient;
  final List<Color> secondaryBtnGradient;

  const KadirPalette({
    required this.name,
    required this.isDark,
    required this.bgMain,
    required this.surface,
    required this.primary,
    required this.secondary,
    required this.accent,
    required this.textMain,
    required this.textMuted,
    required this.glassBorder,
    required this.cardGlassGradient,
    required this.primaryBtnGradient,
    required this.secondaryBtnGradient,
  });

  Color get onPrimary => isDark ? bgMain : Colors.white;

  static KadirPalette fromMode(KadirPaletteMode mode) {
    switch (mode) {
      case KadirPaletteMode.orbita:
        return const KadirPalette(
          name: 'Órbita',
          isDark: true,
          bgMain: Color(0xFF070B14),
          surface: Color(0xFF101726),
          primary: Color(0xFF49E0D3),
          secondary: Color(0xFFA88FFF),
          accent: Color(0xFFF6C453),
          textMain: Color(0xFFF5F9FF),
          textMuted: Color(0xFF8CA2C0),
          glassBorder: Color(0x4D49E0D3),
          cardGlassGradient: [Color(0xD9101A2E), Color(0xCC0D1426)],
          primaryBtnGradient: [Color(0x4049E0D3), Color(0x40A88FFF)],
          secondaryBtnGradient: [Color(0xCC101A2E), Color(0xBF141F36)],
        );
      case KadirPaletteMode.prisma:
        return const KadirPalette(
          name: 'Prisma',
          isDark: false,
          bgMain: Color(0xFFFFF7F3),
          surface: Color(0xFFFFFFFF),
          primary: Color(0xFF9B325F),
          secondary: Color(0xFF6653CD),
          accent: Color(0xFFF6C453),
          textMain: Color(0xFF2B243E),
          textMuted: Color(0xFF716585),
          glassBorder: Color(0x479B325F),
          cardGlassGradient: [Color(0xE8FFFFFF), Color(0xDCFFF1EB)],
          primaryBtnGradient: [Color(0xB8FFE0D6), Color(0xB8E9DFFF)],
          secondaryBtnGradient: [Color(0xDEFFFFFF), Color(0xD4FFF3EE)],
        );
      case KadirPaletteMode.aurora:
        return const KadirPalette(
          name: 'Aurora',
          isDark: false,
          bgMain: Color(0xFFF3FAFD),
          surface: Color(0xFFFFFFFF),
          primary: Color(0xFF047D8A),
          secondary: Color(0xFF6F56D9),
          accent: Color(0xFFF3B76B),
          textMain: Color(0xFF172638),
          textMuted: Color(0xFF5C6E82),
          glassBorder: Color(0x47047D8A),
          cardGlassGradient: [Color(0xE8FFFFFF), Color(0xDCEAF7FB)],
          primaryBtnGradient: [Color(0xB5CCFBF1), Color(0xB5E9D5FF)],
          secondaryBtnGradient: [Color(0xE0FFFFFF), Color(0xD6F0F9FF)],
        );
    }
  }
}

Color _withOpacitySafe(Color color, double opacity) {
  final alpha = (opacity.clamp(0.0, 1.0) * 255).round();
  return color.withAlpha(alpha);
}

/// ============================================================================
/// 2. PANTALLA PRINCIPAL: HOME SCREEN (Sin desbordes ni errores de márgenes)
/// ============================================================================

class KadirHomeScreen extends StatefulWidget {
  final String userAlias;
  final int userLevel;
  final int currentXp;
  final int maxXp;
  final int streakDays;
  final Set<int>? activeWeekdays;
  final int? today;
  final String rankTitle;
  final String lastTopicCategory;
  final String lastTopicTitle;
  final KadirPaletteMode paletteMode;
  final KadirMascotId mascotId;

  final VoidCallback? onContinueLastTopic;
  final VoidCallback? onOpenModes;
  final VoidCallback? onOpenArena;
  final VoidCallback? onOpenProgress;
  final VoidCallback? onOpenProfile;

  const KadirHomeScreen({
    super.key,
    this.userAlias = 'Estudiante Kadir',
    this.userLevel = 4,
    this.currentXp = 380,
    this.maxXp = 500,
    this.streakDays = 3,
    this.activeWeekdays,
    this.today,
    this.rankTitle = 'Guardián del Portal Óptico',
    this.lastTopicCategory = 'Último tema · Estrategia · Nivel 2',
    this.lastTopicTitle = 'Modelado de Sistemas',
    this.paletteMode = KadirPaletteMode.aurora,
    this.mascotId = KadirMascotId.lumi,
    this.onContinueLastTopic,
    this.onOpenModes,
    this.onOpenArena,
    this.onOpenProgress,
    this.onOpenProfile,
  });

  @override
  State<KadirHomeScreen> createState() => _KadirHomeScreenState();
}

class _KadirHomeScreenState extends State<KadirHomeScreen>
    with TickerProviderStateMixin {
  late final AnimationController _ambientCtrl;
  late final AnimationController _portalCtrl;
  String? _activeTransitionTarget; // 'practice' | 'modes'

  @override
  void initState() {
    super.initState();
    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );

    _portalCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 860),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncAmbientMotion(context, _ambientCtrl);
    if (MediaQuery.disableAnimationsOf(context) && _portalCtrl.isAnimating) {
      _portalCtrl.stop(canceled: false);
      if (_activeTransitionTarget == null) _portalCtrl.reset();
    }
  }

  @override
  void dispose() {
    _ambientCtrl.dispose();
    _portalCtrl.dispose();
    super.dispose();
  }

  Future<void> _triggerPortalNavigation(String target) async {
    if (_activeTransitionTarget != null) return;
    final animate = !MediaQuery.disableAnimationsOf(context);
    if (animate) {
      setState(() => _activeTransitionTarget = target);
      try {
        await _portalCtrl.forward(from: 0).orCancel;
      } on TickerCanceled {
        return;
      }
      if (!mounted) return;
    }

    if (target == 'practice') {
      widget.onContinueLastTopic?.call();
    } else if (target == 'arena') {
      widget.onOpenArena?.call();
    } else {
      widget.onOpenModes?.call();
    }

    // Reinicia limpio al volver a Home
    if (animate && mounted) {
      await Future.delayed(const Duration(milliseconds: 180));
      if (!mounted) return;
      setState(() => _activeTransitionTarget = null);
      if (MediaQuery.disableAnimationsOf(context)) {
        _portalCtrl.reset();
      } else {
        // Al deshacer la navegación enseguida, la mascota reaparece suavemente.
        _portalCtrl.animateBack(0, duration: const Duration(milliseconds: 185));
      }
    }
  }

  String get _firstName {
    final trimmed = widget.userAlias.trim();
    if (trimmed.isEmpty) return 'Estudiante';
    return trimmed.split(RegExp(r'\s+')).first;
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

  @override
  Widget build(BuildContext context) {
    final palette = KadirPalette.fromMode(widget.paletteMode);
    final xpPercent = widget.maxXp > 0
        ? (widget.currentXp / widget.maxXp).clamp(0.0, 1.0)
        : 1.0;
    final activeDays = widget.streakDays.clamp(0, 7);

    return Scaffold(
      backgroundColor: palette.bgMain,
      body: Stack(
        children: [
          // Capa 0: Fondo atmosférico sincronizado con la paleta activa
          Positioned.fill(child: _KadirAmbientBackdrop(palette: palette)),

          // Capa 1: Contenido protegido por SafeArea y LayoutBuilder (cero overflow)
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 780;
                final isCompactHeight = constraints.maxHeight < 740;
                final hPadding = isWide ? 32.0 : 18.0;
                final vPadding = isCompactHeight ? 10.0 : 16.0;

                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1040),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: hPadding,
                        vertical: vPadding,
                      ),
                      child: Column(
                        children: [
                          // 1. CABECERA LIMPIA (Logo + Hola, Nombre + Racha + Perfil)
                          _buildHeader(palette),

                          SizedBox(height: isCompactHeight ? 10 : 16),

                          // 2. CUERPO ADAPTATIVO (Sin desbordes en ningún tamaño)
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, bodyConstraints) {
                                final stageHeight = isWide
                                    ? bodyConstraints.maxHeight.clamp(
                                        280.0,
                                        440.0,
                                      )
                                    : (bodyConstraints.maxHeight -
                                              (isCompactHeight ? 412 : 470))
                                          .clamp(162.0, 290.0);

                                final stageWidget = _buildPortalMascotStage(
                                  palette: palette,
                                  height: stageHeight,
                                );

                                final panelWidget = _buildRightPanel(
                                  palette: palette,
                                  xpPercent: xpPercent,
                                  activeDays: activeDays,
                                  compact: isCompactHeight,
                                );

                                return SingleChildScrollView(
                                  physics: const BouncingScrollPhysics(),
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      minHeight: bodyConstraints.maxHeight,
                                    ),
                                    child: isWide
                                        ? Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.center,
                                            children: [
                                              Expanded(
                                                flex: 6,
                                                child: stageWidget,
                                              ),
                                              const SizedBox(width: 28),
                                              Expanded(
                                                flex: 6,
                                                child: panelWidget,
                                              ),
                                            ],
                                          )
                                        : Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceEvenly,
                                            children: [
                                              stageWidget,
                                              SizedBox(
                                                height: isCompactHeight
                                                    ? 12
                                                    : 18,
                                              ),
                                              panelWidget,
                                              const SizedBox(height: 6),
                                            ],
                                          ),
                                  ),
                                );
                              },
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

  /// CABECERA SUPERIOR (Versión final limpia)
  Widget _buildHeader(KadirPalette palette) {
    final pillBg = palette.isDark
        ? _withOpacitySafe(palette.surface, 0.78)
        : _withOpacitySafe(Colors.white, 0.82);

    final greeting = Text(
      'Hola, $_firstName',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.3,
        color: palette.textMain,
      ),
    );
    final separate =
        (MediaQuery.sizeOf(context).width < 365 && _firstName.length > 8) ||
        MediaQuery.textScalerOf(context).scale(18) > 21;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _KadirIsometricLogo(palette: palette, size: 40),
            const SizedBox(width: 12),
            if (separate) const Spacer() else Expanded(child: greeting),
            const SizedBox(width: 10),

            // Racha diaria
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.48,
              ),
              child: _GlassTapPill(
                onTap: _activeTransitionTarget == null
                    ? widget.onOpenProgress
                    : null,
                backgroundColor: pillBg,
                borderColor: palette.glassBorder,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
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
              ),
            ),
            const SizedBox(width: 8),

            // Botón Perfil (Iniciales)
            _GlassTapPill(
              onTap: _activeTransitionTarget == null
                  ? widget.onOpenProfile
                  : null,
              backgroundColor: pillBg,
              borderColor: palette.glassBorder,
              borderRadius: 999,
              padding: EdgeInsets.zero,
              child: SizedBox(
                width: 40,
                height: 40,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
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
            ),
          ],
        ),
        if (separate) ...[const SizedBox(height: 8), greeting],
      ],
    );
  }

  /// ESCENARIO DEL PORTAL VERTICAL MONUMENTAL + MASCOTA CON CAMINATA ALEGRE
  Widget _buildPortalMascotStage({
    required KadirPalette palette,
    required double height,
  }) {
    return GestureDetector(
      onTap: () => _triggerPortalNavigation('modes'),
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _PortalAndMascotPainter(
              palette: palette,
              mascotId: widget.mascotId,
              ambient: _ambientCtrl,
              walk: _portalCtrl,
              isTransitioning: _activeTransitionTarget != null,
            ),
          ),
        ),
      ),
    );
  }

  /// COLUMNA DE PROGRESO + BOTONES DE ACCIÓN
  Widget _buildRightPanel({
    required KadirPalette palette,
    required double xpPercent,
    required int activeDays,
    required bool compact,
  }) {
    final isBusy = _activeTransitionTarget != null;
    final weekDays = const ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
    final pillBg = palette.isDark
        ? _withOpacitySafe(palette.surface, 0.80)
        : _withOpacitySafe(Colors.white, 0.84);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // A. TARJETA DE NIVEL, XP Y RITMO SEMANAL
        _GlassSurfaceCard(
          palette: palette,
          gradientColors: palette.cardGlassGradient,
          borderRadius: 24,
          padding: EdgeInsets.all(compact ? 14 : 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  // Emblema de Nivel
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: palette.glassBorder),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          _withOpacitySafe(palette.primary, 0.18),
                          _withOpacitySafe(palette.secondary, 0.22),
                        ],
                      ),
                    ),
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      size: 20,
                      color: palette.primary,
                    ),
                  ),
                  const SizedBox(width: 12),

                  // Nivel + XP + Título
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 5,
                          children: [
                            Text(
                              'Nivel ${widget.userLevel.toString().padLeft(2, '0')} · ${(xpPercent * 100).round()}%',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.4,
                                color: palette.primary,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: pillBg,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: palette.glassBorder),
                              ),
                              child: Text(
                                widget.maxXp == 0
                                    ? '${widget.currentXp} XP'
                                    : '${widget.currentXp} / ${widget.maxXp} XP',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: palette.textMain,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.rankTitle,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: palette.textMain,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              SizedBox(height: compact ? 10 : 14),

              // Barra de XP
              KadirProgressBar(
                value: xpPercent,
                height: 9,
                colors: [palette.primary, palette.secondary],
                track: palette.isDark
                    ? _withOpacitySafe(Colors.white, 0.08)
                    : _withOpacitySafe(palette.primary, 0.13),
              ),
              SizedBox(height: compact ? 10 : 14),

              // Divisor + Ritmo Semanal (blindado contra overflow horizontal)
              Container(
                padding: EdgeInsets.only(top: compact ? 10 : 12),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: palette.isDark
                          ? _withOpacitySafe(Colors.white, 0.10)
                          : _withOpacitySafe(palette.primary, 0.16),
                    ),
                  ),
                ),
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    final label = Text(
                      'Ritmo semanal',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: palette.textMuted,
                      ),
                    );
                    final calendar = Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      spacing: 3,
                      children: List.generate(weekDays.length, (i) {
                        final isDone =
                            widget.activeWeekdays?.contains(i + 1) ??
                            (i < activeDays);
                        final isToday = i + 1 == (widget.today ?? activeDays);
                        return Flexible(
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              gradient: isDone
                                  ? LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        palette.primary,
                                        palette.secondary,
                                      ],
                                    )
                                  : null,
                              color: isDone
                                  ? null
                                  : (palette.isDark
                                        ? _withOpacitySafe(Colors.white, 0.07)
                                        : _withOpacitySafe(
                                            palette.primary,
                                            0.10,
                                          )),
                              border: isToday
                                  ? Border.all(
                                      color: palette.primary,
                                      width: 1.8,
                                    )
                                  : null,
                            ),
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  weekDays[i],
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: isDone
                                        ? palette.onPrimary
                                        : palette.textMuted,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    );
                    if (bounds.maxWidth <
                        212 + MediaQuery.textScalerOf(context).scale(12) * 8) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [label, const SizedBox(height: 8), calendar],
                      );
                    }
                    return Row(
                      children: [
                        label,
                        const SizedBox(width: 12),
                        Expanded(child: calendar),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),

        SizedBox(height: compact ? 10 : 12),

        // B. BOTÓN PRIMARIO: CONTINUAR CON EL ÚLTIMO TEMA
        AnimatedOpacity(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 140),
          opacity: isBusy && _activeTransitionTarget != 'practice' ? 0.65 : 1,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: isBusy ? null : () => _triggerPortalNavigation('practice'),
              child: _GlassSurfaceCard(
                palette: palette,
                gradientColors: palette.primaryBtnGradient,
                borderRadius: 22,
                highlightBorder: _activeTransitionTarget == 'practice',
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 14 : 18,
                  vertical: compact ? 12 : 14,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: palette.primary,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  widget.lastTopicCategory
                                      .toUpperCase()
                                      .replaceAll('UNIDAD ', 'UNIDAD\u00a0'),
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
                                    color: palette.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Continuar con',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: palette.isDark
                                      ? palette.textMain
                                      : palette.secondary,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: palette.isDark
                                      ? _withOpacitySafe(palette.primary, 0.18)
                                      : _withOpacitySafe(Colors.white, 0.88),
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(
                                    color: _withOpacitySafe(
                                      palette.primary,
                                      palette.isDark ? 0.48 : 0.32,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  widget.lastTopicTitle,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: palette.isDark
                                        ? Colors.white
                                        : palette.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: pillBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: palette.glassBorder),
                      ),
                      child: Icon(
                        Icons.arrow_forward_rounded,
                        size: 18,
                        color: palette.isDark
                            ? palette.primary
                            : palette.secondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        SizedBox(height: compact ? 8 : 10),

        // C. BOTÓN SECUNDARIO: MODOS DE APRENDIZAJE
        AnimatedOpacity(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 140),
          opacity: isBusy && _activeTransitionTarget != 'modes' ? 0.65 : 1,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: isBusy ? null : () => _triggerPortalNavigation('modes'),
              child: _GlassSurfaceCard(
                palette: palette,
                gradientColors: palette.secondaryBtnGradient,
                borderRadius: 20,
                highlightBorder: _activeTransitionTarget == 'modes',
                padding: EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: compact ? 13 : 15,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.grid_view_rounded,
                      size: 18,
                      color: palette.primary,
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'Modos de aprendizaje',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: palette.isDark
                              ? palette.textMain
                              : palette.secondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (widget.onOpenArena != null) ...[
          SizedBox(height: compact ? 8 : 10),
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: isBusy ? null : () => _triggerPortalNavigation('arena'),
              child: _GlassSurfaceCard(
                palette: palette,
                gradientColors: palette.secondaryBtnGradient,
                borderRadius: 20,
                highlightBorder: _activeTransitionTarget == 'arena',
                padding: EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: compact ? 13 : 15,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.emoji_events_outlined,
                      color: palette.accent,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Arena',
                      style: TextStyle(
                        color: palette.textMain,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// ============================================================================
/// 3. COMPONENTES VISUALES DE CRISTAL Y FONDO ATMOSFÉRICO
/// ============================================================================

class _KadirAmbientBackdrop extends StatelessWidget {
  final KadirPalette palette;

  const _KadirAmbientBackdrop({required this.palette});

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
                  _withOpacitySafe(
                    palette.primary,
                    palette.isDark ? 0.24 : 0.18,
                  ),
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
                  _withOpacitySafe(
                    palette.secondary,
                    palette.isDark ? 0.22 : 0.16,
                  ),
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

class _GlassSurfaceCard extends StatelessWidget {
  final KadirPalette palette;
  final List<Color> gradientColors;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final bool highlightBorder;
  final Widget child;

  const _GlassSurfaceCard({
    required this.palette,
    required this.gradientColors,
    required this.borderRadius,
    required this.padding,
    required this.child,
    this.highlightBorder = false,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(borderRadius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradientColors,
            ),
            border: Border.all(
              color: highlightBorder ? palette.primary : palette.glassBorder,
              width: highlightBorder ? 1.8 : 1.3,
            ),
            boxShadow: [
              BoxShadow(
                color: _withOpacitySafe(
                  palette.isDark ? Colors.black : palette.primary,
                  palette.isDark ? 0.36 : 0.10,
                ),
                blurRadius: 24,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Stack(
            children: [
              // Arista especular superior
              Positioned(
                top: 0,
                left: 24,
                right: 24,
                child: Container(
                  height: 1.6,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        _withOpacitySafe(palette.primary, 0.7),
                        _withOpacitySafe(Colors.white, 0.9),
                        _withOpacitySafe(palette.secondary, 0.7),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
              Padding(padding: padding, child: child),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassTapPill extends StatelessWidget {
  final VoidCallback? onTap;
  final Color backgroundColor;
  final Color borderColor;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final Widget child;

  const _GlassTapPill({
    required this.onTap,
    required this.backgroundColor,
    required this.borderColor,
    required this.padding,
    required this.child,
    this.borderRadius = 16,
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
            color: backgroundColor,
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(color: borderColor, width: 1.2),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _KadirIsometricLogo extends StatelessWidget {
  final KadirPalette palette;
  final double size;

  const _KadirIsometricLogo({required this.palette, required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        color: palette.isDark
            ? _withOpacitySafe(palette.surface, 0.9)
            : Colors.white,
        border: Border.all(color: palette.glassBorder, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: _withOpacitySafe(palette.primary, 0.16),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Center(
        child: ShaderMask(
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [palette.primary, palette.secondary],
          ).createShader(bounds),
          child: Text(
            'K',
            style: TextStyle(
              fontSize: size * 0.54,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              height: 1.0,
            ),
          ),
        ),
      ),
    );
  }
}

/// ============================================================================
/// 4. PORTAL VERTICAL MONUMENTAL + MASCOTA LOW-POLY CON CAMINATA ALEGRE
/// ============================================================================

class _PortalAndMascotPainter extends CustomPainter {
  final KadirPalette palette;
  final KadirMascotId mascotId;
  final Animation<double> ambient;
  final Animation<double> walk;
  final bool isTransitioning;

  _PortalAndMascotPainter({
    required this.palette,
    required this.mascotId,
    required this.ambient,
    required this.walk,
    required this.isTransitioning,
  }) : super(repaint: Listenable.merge([ambient, walk]));

  double get ambientT => ambient.value;
  double get walkT => walk.value;
  double get angle => ambientT * math.pi * 2;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.52;
    final unit = math.min(size.width * 0.44, size.height * 0.46);

    final portalCenter = Offset(cx - unit * 0.48, cy - unit * 0.02);
    final portalW = unit * 0.86;
    final portalH = unit * 1.62;

    _drawOrbit(canvas, Offset(cx, cy), unit * 1.03);

    // 2. Portal Vertical Monumental (Arco monolítico + vórtice luminoso)
    _drawMonumentalPortal(canvas, portalCenter, portalW, portalH);

    // 3. Cálculo de pose de caminata alegre hacia el portal (cero estiramiento)
    final startX = cx + unit * 0.52;
    final targetX = portalCenter.dx + portalW * 0.06;
    final baseY = portalCenter.dy + portalH * 0.16;

    double mascotX = startX;
    final hovering = math.sin(angle) * unit * .045;
    double mascotY = baseY + hovering;
    double mascotScale = 1.0;
    double mascotOpacity = isTransitioning ? 1 : 1 - walkT;
    double stridePhase = 0.0;

    if (isTransitioning) {
      if (walkT < 0.20) {
        // Fase 1: Salto breve de entusiasmo
        final p = walkT / 0.20;
        mascotY =
            baseY + hovering * (1 - p) - math.sin(p * math.pi) * unit * .11;
      } else if (walkT < 0.78) {
        // Fase 2: Caminata alegre con zancadas rítmicas hacia el portal
        final p = (walkT - 0.20) / 0.58;
        final eased = Curves.easeInOutCubic.transform(p);
        mascotX = lerpDouble(startX, targetX, eased)!;
        stridePhase = p * math.pi * 4;
        mascotY = baseY - math.sin(stridePhase).abs() * unit * .065;
        mascotScale = lerpDouble(1.0, 0.90, eased)!;
      } else {
        // Fase 3: Cruce limpio a través de la cortina de luz del portal
        final p = const Interval(
          .78,
          1,
          curve: Curves.easeInOut,
        ).transform(walkT);
        mascotX = lerpDouble(targetX, portalCenter.dx, p)!;
        mascotY = lerpDouble(baseY, portalCenter.dy, p)!;
        mascotScale = lerpDouble(.90, .36, p)!;
        mascotOpacity = 1 - p;
      }
    }

    // 4. Dibuja la mascota activa
    if (mascotOpacity > 0.01) {
      canvas.save();
      canvas.translate(mascotX, mascotY);
      canvas.scale(mascotScale);
      KadirMascotPainter(palette, mascotId).drawMascot(
        canvas,
        unit * 0.42,
        opacity: mascotOpacity,
        excited: isTransitioning,
        stridePhase: stridePhase,
      );
      canvas.restore();
    }

    // 5. Destello luminoso al cruzar el umbral
    if (isTransitioning && walkT >= 0.66) {
      final flashP = const Interval(.66, 1).transform(walkT);
      final flashIntensity = math.pow(math.sin(flashP * math.pi), 2).toDouble();
      final flashPaint = Paint()
        ..shader =
            RadialGradient(
              colors: [
                _withOpacitySafe(Colors.white, 0.62 * flashIntensity),
                _withOpacitySafe(palette.primary, 0.32 * flashIntensity),
                Colors.transparent,
              ],
            ).createShader(
              Rect.fromCircle(center: portalCenter, radius: portalH * 0.58),
            );
      canvas.drawCircle(portalCenter, portalH * 0.58, flashPaint);
      final spread = Curves.easeOut.transform(flashP);
      for (var i = 0; i < 8; i++) {
        final direction = math.pi * (i + .5) / 4;
        final offset = Offset.fromDirection(
          direction,
          unit * (.21 + spread * .72),
        );
        _drawSpark(
          canvas,
          portalCenter + offset,
          unit * .056 * flashIntensity,
          i.isEven ? palette.accent : palette.primary,
        );
      }
    }
  }

  void _drawSpark(Canvas canvas, Offset center, double radius, Color color) {
    if (radius < .1) return;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(radius);
    final star = Path()
      ..moveTo(0, -1)
      ..quadraticBezierTo(.08, -.12, .78, 0)
      ..quadraticBezierTo(.08, .12, 0, 1)
      ..quadraticBezierTo(-.08, .12, -.78, 0)
      ..quadraticBezierTo(-.08, -.12, 0, -1);
    canvas.drawPath(star, Paint()..color = color);
    canvas.restore();
  }

  void _drawOrbit(Canvas canvas, Offset center, double radius) {
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = _withOpacitySafe(palette.primary, .21);
    canvas.drawCircle(center, radius, ring);

    // Dos pequeñas estelas opuestas giran al mismo ritmo que la flotación.
    final bounds = Rect.fromCircle(center: Offset.zero, radius: radius);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle - math.pi * .8);
    for (final color in [palette.primary, palette.secondary]) {
      ring
        ..strokeWidth = 1.8
        ..shader = SweepGradient(
          endAngle: 1.2,
          colors: [_withOpacitySafe(color, 0), color],
        ).createShader(bounds);
      canvas.drawArc(bounds, 0, 1.2, false, ring);
      final head = Offset.fromDirection(1.2, radius);
      canvas.drawCircle(
        head,
        radius * .052,
        Paint()..color = _withOpacitySafe(color, .18),
      );
      canvas.drawCircle(head, radius * .025, Paint()..color = color);
      canvas.rotate(math.pi);
    }
    canvas.restore();

    for (final (i, point) in const [
      Offset(.32, -.59),
      Offset(.47, -.48),
      Offset(-1.08, -.24),
      Offset(.15, .8),
      Offset(1.06, .2),
    ].indexed) {
      final pulse = .72 + .28 * math.cos(angle * 2 + i * 2.4);
      _drawSpark(
        canvas,
        center + point * radius,
        radius * (i.isEven ? .065 : .037) * pulse,
        i.isEven ? palette.accent : palette.secondary,
      );
    }
  }

  void _drawMonumentalPortal(Canvas canvas, Offset center, double w, double h) {
    final energyBoost = isTransitioning
        ? 1.0 + math.sin(walkT * math.pi) * 0.5
        : 1.0;

    // Halo externo
    final haloPaint = Paint()
      ..shader =
          RadialGradient(
            colors: [
              _withOpacitySafe(palette.primary, 0.30 * energyBoost),
              _withOpacitySafe(palette.secondary, 0.14 * energyBoost),
              Colors.transparent,
            ],
          ).createShader(
            Rect.fromCenter(center: center, width: w * 1.9, height: h * 1.35),
          );
    canvas.drawOval(
      Rect.fromCenter(center: center, width: w * 1.75, height: h * 1.22),
      haloPaint,
    );

    // Sombra / Pedestal base
    final baseRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(center.dx, center.dy + h * 0.49),
        width: w * 1.15,
        height: h * 0.085,
      ),
      const Radius.circular(12),
    );
    canvas.drawRRect(
      baseRect,
      Paint()
        ..color = palette.isDark
            ? const Color(0xFF1A2540)
            : const Color(0xFF23324D),
    );

    // Marco monolítico vertical del portal
    final outerArch = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: w, height: h),
      Radius.circular(w * 0.48),
    );
    canvas.drawRRect(
      outerArch,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: palette.isDark
              ? [const Color(0xFF1C2947), const Color(0xFF0E1629)]
              : [const Color(0xFF283A5C), const Color(0xFF19243B)],
        ).createShader(outerArch.outerRect),
    );

    // Borde energético interior
    final innerRect = Rect.fromCenter(
      center: center,
      width: w * 0.74,
      height: h * 0.84,
    );
    final innerArch = RRect.fromRectAndRadius(
      innerRect,
      Radius.circular(w * 0.37),
    );

    // Cortina de vórtice luminoso
    canvas.save();
    canvas.clipRRect(innerArch);

    canvas.drawRect(
      innerRect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white,
            _withOpacitySafe(palette.primary, 0.85),
            _withOpacitySafe(palette.secondary, 0.78),
            palette.isDark ? const Color(0xFF091020) : const Color(0xFF172638),
          ],
          stops: const [0.0, 0.34, 0.72, 1.0],
        ).createShader(innerRect),
    );

    // Anillos concéntricos pulsantes dentro del portal
    for (int i = 0; i < 4; i++) {
      final phase = (ambientT + i * 0.25) % 1.0;
      final ringW = innerRect.width * (0.22 + phase * 0.88);
      final ringH = innerRect.height * (0.22 + phase * 0.88);
      final alpha = math.sin(phase * math.pi) * .43;
      canvas.drawOval(
        Rect.fromCenter(center: center, width: ringW, height: ringH),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = _withOpacitySafe(Colors.white, alpha),
      );
    }

    canvas.restore();

    // Borde brillante del arco interno
    canvas.drawRRect(
      innerArch,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = _withOpacitySafe(palette.primary, 0.85),
    );

    // Gema superior del monolito
    final gemTop = Offset(center.dx, center.dy - h * 0.56);
    final gemSize = w * 0.12;
    final glow = Rect.fromCircle(
      center: gemTop,
      radius: gemSize * (1.8 + .24 * math.cos(angle * 2)),
    );
    canvas.drawOval(
      glow,
      Paint()
        ..shader = RadialGradient(
          colors: [
            _withOpacitySafe(palette.primary, .38),
            _withOpacitySafe(palette.primary, 0),
          ],
        ).createShader(glow),
    );
    final gemPath = Path()
      ..moveTo(gemTop.dx, gemTop.dy - gemSize)
      ..lineTo(gemTop.dx + gemSize * 0.75, gemTop.dy)
      ..lineTo(gemTop.dx, gemTop.dy + gemSize)
      ..lineTo(gemTop.dx - gemSize * 0.75, gemTop.dy)
      ..close();
    canvas.drawPath(
      gemPath,
      Paint()
        ..shader = LinearGradient(
          colors: [palette.accent, palette.primary, palette.secondary],
        ).createShader(Rect.fromCircle(center: gemTop, radius: gemSize)),
    );
  }

  @override
  bool shouldRepaint(covariant _PortalAndMascotPainter oldDelegate) {
    return oldDelegate.ambient != ambient ||
        oldDelegate.walk != walk ||
        oldDelegate.isTransitioning != isTransitioning ||
        oldDelegate.palette.name != palette.name ||
        oldDelegate.mascotId != mascotId;
  }
}

/// Comparte el personaje de inicio con la conversación de Analogías.
class KadirMascotPainter extends CustomPainter {
  final KadirPalette palette;
  final KadirMascotId mascotId;

  const KadirMascotPainter(this.palette, this.mascotId);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height * 0.44);
    drawMascot(
      canvas,
      size.shortestSide * 0.42,
      opacity: 1,
      excited: true,
      stridePhase: 0,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant KadirMascotPainter oldDelegate) {
    return oldDelegate.palette.name != palette.name ||
        oldDelegate.mascotId != mascotId;
  }

  void drawMascot(
    Canvas canvas,
    double r, {
    required double opacity,
    required bool excited,
    required double stridePhase,
  }) {
    // Sombra bajo la mascota
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(0, r * 1.15),
        width: r * 1.35,
        height: r * 0.30,
      ),
      Paint()..color = _withOpacitySafe(palette.primary, 0.18 * opacity),
    );

    // Patitas animadas al caminar
    final leftStride = math.sin(stridePhase) * (r * 0.14);
    final rightStride = -leftStride;
    final footPaint = Paint()
      ..color = _withOpacitySafe(palette.secondary, 0.9 * opacity);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(-r * 0.28 + leftStride, r * 0.92),
          width: r * 0.24,
          height: r * 0.22,
        ),
        Radius.circular(r * 0.1),
      ),
      footPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(r * 0.28 + rightStride, r * 0.92),
          width: r * 0.24,
          height: r * 0.22,
        ),
        Radius.circular(r * 0.1),
      ),
      footPaint,
    );

    // Cuerpo Low-Poly según mascota elegida
    Color bodyTop;
    Color bodyBottom;
    switch (mascotId) {
      case KadirMascotId.kitsune:
        bodyTop = const Color(0xFFFFB26B);
        bodyBottom = const Color(0xFFE96F3A);
        break;
      case KadirMascotId.yaka:
        bodyTop = const Color(0xFF475569);
        bodyBottom = const Color(0xFF1E293B);
        break;
      case KadirMascotId.lumi:
        bodyTop = Colors.white;
        bodyBottom = _withOpacitySafe(palette.secondary, 0.55);
        break;
    }

    final bodyPath = Path()
      ..moveTo(0, -r * 0.96)
      ..lineTo(r * 0.72, -r * 0.52)
      ..lineTo(r * 0.82, r * 0.48)
      ..lineTo(r * 0.34, r * 0.92)
      ..lineTo(-r * 0.34, r * 0.92)
      ..lineTo(-r * 0.82, r * 0.48)
      ..lineTo(-r * 0.72, -r * 0.52)
      ..close();

    canvas.drawPath(
      bodyPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            _withOpacitySafe(bodyTop, opacity),
            _withOpacitySafe(bodyBottom, opacity),
          ],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: r)),
    );

    canvas.drawPath(
      bodyPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = _withOpacitySafe(palette.primary, 0.45 * opacity),
    );

    // Visor / Rostro
    final visorRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(0, -r * 0.08),
        width: r * 1.05,
        height: r * 0.56,
      ),
      Radius.circular(r * 0.20),
    );
    canvas.drawRRect(
      visorRect,
      Paint()..color = _withOpacitySafe(const Color(0xFF101829), opacity),
    );

    // Ojos (alegres ^ ^ cuando camina hacia el portal, redondos brillantes en reposo)
    final eyePaint = Paint()
      ..color = _withOpacitySafe(palette.accent, opacity)
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..style = excited ? PaintingStyle.stroke : PaintingStyle.fill;

    if (excited) {
      for (final dx in [-r * 0.24, r * 0.24]) {
        final arc = Path()
          ..moveTo(dx - r * 0.11, -r * 0.05)
          ..quadraticBezierTo(dx, -r * 0.22, dx + r * 0.11, -r * 0.05);
        canvas.drawPath(arc, eyePaint);
      }
    } else {
      canvas.drawCircle(Offset(-r * 0.24, -r * 0.08), r * 0.10, eyePaint);
      canvas.drawCircle(Offset(r * 0.24, -r * 0.08), r * 0.10, eyePaint);
    }

    // Aro orbital sutil alrededor de la mascota
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(0, r * 0.22),
        width: r * 2.15,
        height: r * 0.52,
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..color = _withOpacitySafe(palette.primary, 0.72 * opacity),
    );
  }
}
