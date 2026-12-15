import 'package:app/core/theme/app_colors.dart' show AppColors;
import 'package:app/core/widgets/screen_transitions.dart';
import 'package:app/features/home/presentation/screens/home_screen.dart';
import 'package:app/features/home/presentation/screens/kadir_shell_screen.dart';
import 'package:app/features/home/presentation/screens/modes_screen.dart';
import 'package:app/features/home/presentation/screens/practice_screen.dart';
import 'package:app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const finish = Duration(milliseconds: 390);
  const midway = Duration(milliseconds: 120);

  testWidgets(
    'Las secciones entran desde la derecha y vuelven desde la izquierda',
    (t) async {
      await t.pumpWidget(const MaterialApp(home: KadirShellScreen()));
      final home = find.byType(KadirHomeScreen);
      final modes = find.byType(KadirModesScreen);
      t.widget<KadirHomeScreen>(home).onOpenModes!();
      await t.pump();
      await t.pump(midway);
      expect(t.getTopLeft(modes).dx, inExclusiveRange(0, 44));
      expect(t.getTopLeft(home).dx, lessThan(0));
      expect(find.text('Continuar con').hitTestable(), findsNothing);
      await t.pump(finish);
      expect(t.getTopLeft(modes).dx, 0);
      expect(home, findsNothing);

      await t.binding.handlePopRoute();
      await t.pump();
      await t.pump(midway);
      expect(t.getTopLeft(home).dx, inExclusiveRange(-44, 0));
      expect(t.getTopLeft(modes).dx, greaterThan(0));
      await t.pump(finish);
      expect(modes, findsNothing);
      expect(t.getTopLeft(home).dx, 0);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'El ajuste de accesibilidad omite el paseo del portal y el movimiento de la vista',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const KadirShellScreen(),
        ),
      );
      await t.ensureVisible(find.text('Continuar con'));
      await t.pump();
      await t.tap(find.text('Continuar con'));
      await t.pump();
      expect(find.byType(KadirHomeScreen), findsNothing);
      expect(t.getTopLeft(find.byType(KadirPracticeScreen)).dx, 0);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Una pulsación rápida de volver deja solo la pantalla de inicio',
    (t) async {
      await t.pumpWidget(const MaterialApp(home: KadirShellScreen()));
      final home = find.byType(KadirHomeScreen);
      final original = t.state(home);
      t.widget<KadirHomeScreen>(home).onOpenModes!();
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      final position = t.getTopLeft(home);
      await t.binding.handlePopRoute();
      await t.pump();
      expect(home, findsOneWidget);
      expect(t.state(home), same(original));
      expect(t.getTopLeft(home), position);
      await t.pump(const Duration(milliseconds: 40));
      expect(t.getTopLeft(home).dx, greaterThan(position.dx));
      await t.pump(finish);
      expect(home, findsOneWidget);
      expect(find.byType(KadirModesScreen), findsNothing);
      expect(t.getTopLeft(home).dx, 0);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'El fondo de la transición sigue las tres paletas de bienvenida',
    (t) async {
      FlutterSecureStorage.setMockInitialValues({});
      await t.pumpWidget(const KadirApp());
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 500));
      }
      for (final mode in KadirPaletteMode.values) {
        final colors = AppColors.fromMode(mode);
        await t.tap(find.text(colors.name));
        await t.pump();
        await t.pump(finish);
        final theme = t.widget<MaterialApp>(find.byType(MaterialApp)).theme!;
        final transition =
            theme.pageTransitionsTheme.builders[TargetPlatform.android]!
                as KadirPageTransitions;
        expect(transition.fallbackColor, colors.bgMain);
      }
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Las rutas de Android abren y regresan sin perder el estado', (
    t,
  ) async {
    await t.pumpWidget(const KadirApp());
    await t.pump(const Duration(milliseconds: 350));
    final theme = t.widget<MaterialApp>(find.byType(MaterialApp)).theme!;
    expect(
      theme.pageTransitionsTheme.builders[TargetPlatform.android],
      isA<KadirPageTransitions>(),
    );
    final navigator = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(
        theme: theme.copyWith(platform: TargetPlatform.android),
        navigatorKey: navigator,
        home: const Scaffold(body: Text('Anterior')),
      ),
    );
    final route = MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('Siguiente')),
    );
    navigator.currentState!.push(route);
    await t.pump();
    await t.pump(midway);
    expect(route.animation!.value, inExclusiveRange(0, 1));
    await t.pump(finish);
    expect(find.text('Siguiente'), findsOneWidget);
    navigator.currentState!.pop();
    await t.pump();
    await t.pump(midway);
    expect(route.animation!.value, inExclusiveRange(0, 1));
    await t.pump(finish);
    expect(find.text('Anterior'), findsOneWidget);
    expect(find.text('Siguiente'), findsNothing);
  });
}
