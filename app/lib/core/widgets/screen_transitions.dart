import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Mantiene el fondo del navegador sincronizado con la paleta visible.
class KadirPaletteChanged extends Notification {
  const KadirPaletteChanged(this.mode);
  final KadirPaletteMode mode;
}

/// Conserva el gesto de retroceso de Android y acorta el regreso con botón.
class KadirPageTransitions extends PredictiveBackPageTransitionsBuilder {
  const KadirPageTransitions({required super.fallbackColor});

  @override
  Duration get transitionDuration => const Duration(milliseconds: 360);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 300);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return super.buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}

/// Para secciones que cambian sin abrir otra ruta. La clave identifica la vista
/// para que las actualizaciones de datos no vuelvan a animar la pantalla.
class KadirScreenSwitcher extends StatefulWidget {
  const KadirScreenSwitcher({
    super.key,
    required this.child,
    required this.backwards,
  });

  final Widget child;
  final bool backwards;

  @override
  State<KadirScreenSwitcher> createState() => _KadirScreenSwitcherState();
}

class _KadirScreenSwitcherState extends State<KadirScreenSwitcher>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 330),
    value: 1,
  )..addStatusListener(_finish);
  Widget? _other;
  bool _returning = false;
  double _direction = 1;

  void _finish(AnimationStatus status) {
    final end = _returning
        ? AnimationStatus.dismissed
        : AnimationStatus.completed;
    if (status == end && _other != null) setState(() => _other = null);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _other != null) {
      _progress.stop();
      _other = null;
    }
  }

  @override
  void didUpdateWidget(KadirScreenSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (Widget.canUpdate(oldWidget.child, widget.child) ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }

    // Si se vuelve durante el cruce, conservar ambas vistas e invertir el
    // mismo recorrido desde el cuadro actual, sin montar una tercera vista.
    final undo = _other != null && Widget.canUpdate(_other!, widget.child);
    _other = oldWidget.child;
    if (undo) {
      _returning = !_returning;
      if (_returning) {
        _progress.reverse();
      } else {
        _progress.forward();
      }
    } else {
      _direction = widget.backwards ? -1 : 1;
      _returning = false;
      _progress.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final distance =
        _direction * math.min(MediaQuery.sizeOf(context).width * .10, 44.0);
    Widget layer(Widget view, {required bool active}) {
      final destination = active != _returning;
      return IgnorePointer(
        key: ValueKey((view.runtimeType, view.key)),
        ignoring: !active,
        child: ExcludeFocus(
          excluding: !active,
          child: ExcludeSemantics(
            excluding: !active,
            child: AnimatedBuilder(
              animation: _progress,
              child: view,
              builder: (context, child) {
                final t = _progress.value;
                const arrive = Interval(.13, .90, curve: Curves.easeInOut);
                const leave = Interval(0, .53, curve: Curves.easeInOut);
                final opacity = destination
                    ? arrive.transform(t)
                    : 1 - leave.transform(t);
                final dx = destination
                    ? distance * (1 - Curves.easeOut.transform(t))
                    : -distance *
                          .5 *
                          Curves.easeOut.transform((t / .53).clamp(0.0, 1.0));
                return Opacity(
                  opacity: _other == null ? 1 : opacity,
                  child: Transform.translate(
                    offset: Offset(_other == null ? 0 : dx, 0),
                    child: child,
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    return Stack(
      alignment: Alignment.topCenter,
      children: [
        if (_other != null && !_returning) layer(_other!, active: false),
        layer(widget.child, active: true),
        if (_other != null && _returning) layer(_other!, active: false),
      ],
    );
  }
}
