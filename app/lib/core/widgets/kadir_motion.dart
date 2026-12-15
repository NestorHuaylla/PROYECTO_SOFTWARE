import 'package:flutter/material.dart';

/// Llamar desde didChangeDependencies para responder también a los cambios
/// de accesibilidad con la pantalla abierta.
void syncAmbientMotion(
  BuildContext context,
  AnimationController controller, {
  bool reverse = false,
}) {
  if (MediaQuery.disableAnimationsOf(context)) {
    controller.stop();
  } else if (!controller.isAnimating) {
    controller.repeat(reverse: reverse);
  }
}

/// Entrada única. El contenido ocupa su espacio final desde el primer cuadro.
class KadirReveal extends StatelessWidget {
  const KadirReveal({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 360),
    this.offset = const Offset(0, 18),
    this.animate = true,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;
  final Offset offset;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final enabled = animate && !MediaQuery.disableAnimationsOf(context);
    final total = delay + duration;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: enabled ? 0.0 : 1.0, end: 1.0),
      duration: total,
      curve: Interval(
        delay.inMicroseconds / total.inMicroseconds,
        1,
        curve: Curves.easeOutCubic,
      ),
      child: child,
      builder: (context, value, child) {
        final t = enabled ? value : 1.0;
        return IgnorePointer(
          ignoring: t == 0,
          child: Opacity(
            opacity: t,
            child: Transform.translate(offset: offset * (1 - t), child: child),
          ),
        );
      },
    );
  }
}

/// La barra sigue el progreso actual incluso si llegan datos durante la entrada.
class KadirProgressBar extends StatelessWidget {
  const KadirProgressBar({
    super.key,
    required this.value,
    required this.height,
    required this.track,
    required this.colors,
  });

  final double value;
  final double height;
  final Color track;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    final target = value.clamp(0.0, 1.0);
    final reduced = MediaQuery.disableAnimationsOf(context);
    const radius = BorderRadius.all(Radius.circular(999));
    return Container(
      height: height,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(color: track, borderRadius: radius),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: reduced ? target : 0.0, end: target),
        duration: reduced ? Duration.zero : const Duration(milliseconds: 760),
        curve: Curves.easeInOutCubic,
        builder: (context, progress, _) {
          final fill = reduced ? target : progress;
          final shine = ((target - fill) * 5).clamp(0.0, 1.0);
          return FractionallySizedBox(
            widthFactor: fill,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: LinearGradient(colors: colors),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  gradient: LinearGradient(
                    stops: const [0.76, 0.96, 1],
                    colors: [
                      Colors.white.withValues(alpha: 0),
                      Colors.white.withValues(alpha: .52 * shine),
                      Colors.white.withValues(alpha: 0),
                    ],
                  ),
                ),
                child: const SizedBox.expand(),
              ),
            ),
          );
        },
      ),
    );
  }
}
