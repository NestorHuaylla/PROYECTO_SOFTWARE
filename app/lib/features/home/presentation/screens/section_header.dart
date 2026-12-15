import 'package:flutter/material.dart';

import 'home_screen.dart';

/// La navegación se acorta antes de quitar espacio a la racha y al perfil.
class KadirSectionHeader extends StatelessWidget {
  const KadirSectionHeader({
    super.key,
    required this.palette,
    required this.userAlias,
    required this.streakDays,
    required this.onBack,
    this.onOpenProgress,
    this.onOpenProfile,
    this.backToHome = true,
  });

  final KadirPalette palette;
  final String userAlias;
  final int streakDays;
  final VoidCallback? onBack;
  final VoidCallback? onOpenProgress;
  final VoidCallback? onOpenProfile;
  final bool backToHome;

  @override
  Widget build(BuildContext context) {
    final initials = userAlias
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s.characters.first)
        .join()
        .toUpperCase();
    final style = TextStyle(
      color: palette.textMain,
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
    );
    final scale = MediaQuery.textScalerOf(context).scale(12.5) / 12.5;
    final backLabel = backToHome ? 'Volver al Inicio' : 'Volver';

    Widget pill(Widget child, VoidCallback? onTap, {bool avatar = false}) {
      final radius = BorderRadius.circular(avatar ? 40 : 16);
      return Material(
        color: palette.surface.withValues(alpha: .84),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: avatar && onTap == null
                ? palette.primary
                : palette.glassBorder,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            padding: EdgeInsets.symmetric(
              horizontal: avatar ? 6 : 12,
              vertical: 6,
            ),
            child: child,
          ),
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxWidth < 50 + 92 * scale;
              final iconOnly = box.maxWidth < 50 + 42 * scale;
              return Align(
                alignment: Alignment.centerLeft,
                child: Tooltip(
                  message: backLabel,
                  child: pill(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.arrow_back_rounded,
                          size: 18,
                          color: palette.textMain,
                        ),
                        if (!iconOnly) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              compact && backToHome ? 'Inicio' : backLabel,
                              style: style,
                            ),
                          ),
                        ],
                      ],
                    ),
                    onBack ?? () => Navigator.maybePop(context),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.48,
          ),
          child: pill(
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.local_fire_department_rounded,
                    size: 17,
                    color: palette.accent,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '$streakDays ${streakDays == 1 ? "día" : "días"}',
                    style: style,
                  ),
                ],
              ),
            ),
            onOpenProgress,
          ),
        ),
        const SizedBox(width: 8),
        Semantics(
          label: 'Perfil',
          child: pill(
            SizedBox.square(
              dimension: 32,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(initials.isEmpty ? 'EK' : initials, style: style),
              ),
            ),
            onOpenProfile,
            avatar: true,
          ),
        ),
      ],
    );
  }
}
