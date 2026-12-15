import 'package:app/features/auth/presentation/screen/login_screen.dart';
import 'package:app/features/auth/presentation/screen/register_screen.dart';
import 'package:app/features/home/presentation/screens/home_screen.dart';
import 'package:app/features/home/presentation/screens/modes_screen.dart';
import 'package:app/features/home/presentation/screens/practice_screen.dart';
import 'package:app/features/home/presentation/screens/profile_screen.dart';
import 'package:app/features/home/presentation/screens/progress_screen.dart';
import 'package:app/features/home/presentation/screens/skills_screen.dart';
import 'package:app/features/onboarding/presentation/screens/onboarding_screen.dart';
import 'package:app/features/settings/presentation/screens/theme_customization_screen.dart';
import 'package:app/features/welcome/presentation/screens/welcome_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void viewport(WidgetTester t, Size size) {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  t.view.padding = const FakeViewPadding(top: 24, bottom: 16);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPadding);
  addTearDown(t.view.resetViewInsets);
}

Widget app(Widget screen, {double scale = 1}) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: screen,
);

Future<void> reveal(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pump();
  await t.pump(const Duration(milliseconds: 450));
  expect(target.hitTestable(), findsOneWidget);
}

void main() {
  testWidgets('El mapa separa sus cuatro controles con letra grande', (
    t,
  ) async {
    viewport(t, const Size(320, 568));
    await t.pumpWidget(app(const KadirSkillsScreen(), scale: 1.5));
    final rects = <Rect>[];
    for (final skill in KadirSkillNode.defaults) {
      final label = find.text(skill.title.split(' ').first);
      final button = find
          .ancestor(of: label, matching: find.byType(InkWell))
          .first;
      final rect = t.getRect(button);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(320));
      expect(rects.any(rect.overlaps), isFalse);
      rects.add(rect);
    }
    await t.tap(find.text('Inferencia'));
    await t.pumpAndSettle();
    expect(find.text('Inferencia Causal'), findsOneWidget);
  });

  for (final screen in [
    const RegisterScreen(),
    const KadirLoginScreen(),
    const KadirProgressScreen(),
  ]) {
    testWidgets(
      '${screen.runtimeType} permite escribir con teclado en horizontal',
      (t) async {
        viewport(t, const Size(640, 360));
        await t.pumpWidget(app(screen, scale: 1.2));
        await t.pump(const Duration(milliseconds: 1200));
        final field = find.byType(TextField).last;
        await reveal(t, field);
        await t.enterText(field, 'Ejemplo');
        t.view.viewInsets = const FakeViewPadding(bottom: 210);
        await t.pump();
        await t.pump(const Duration(milliseconds: 450));
        await reveal(t, field);
        expect(t.getCenter(field).dy, lessThan(150));
        expect(t.widget<TextField>(field).controller!.text, 'Ejemplo');
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('Las tres áreas se pueden abrir en móvil y en tableta', (
    t,
  ) async {
    viewport(t, const Size(320, 568));
    final selected = <KadirAreaId>[];
    for (final size in [const Size(320, 568), const Size(1024, 768)]) {
      t.view.physicalSize = size;
      await t.pumpWidget(
        app(KadirModesScreen(onSelectArea: selected.add), scale: 1.5),
      );
      for (final area in KadirAreaInfo.all) {
        final title = find.text(area.name);
        expect(t.widget<Text>(title).maxLines, isNull);
        await reveal(t, title);
        await t.tap(title);
        await t.pumpAndSettle();
        expect(selected.last, area.id);
      }
    }
    expect(selected, hasLength(6));
  });

  testWidgets(
    'Inicio, perfil y temario conservan sus acciones con texto grande',
    (t) async {
      viewport(t, const Size(320, 568));
      await t.pumpWidget(
        app(
          KadirHomeScreen(
            userAlias: 'Alejandra Fernández',
            streakDays: 128,
            onOpenArena: () {},
          ),
          scale: 1.5,
        ),
      );
      await reveal(t, find.text('Arena'));
      await t.pumpWidget(
        app(
          const KadirProfileScreen(
            initialUniverse: 'Grand Theft Auto: San Andreas (2004)',
            userAlias: 'Alejandra Fernández',
            streakDays: 128,
          ),
          scale: 1.5,
        ),
      );
      await reveal(t, find.text('Kitsune'));
      await t.tap(find.text('Kitsune'));
      await t.pumpAndSettle();
      expect(find.text('Mascota activa · Kitsune'), findsOneWidget);
      await t.pumpWidget(
        app(
          const KadirPracticeScreen(area: KadirAreaId.comprensionLectora),
          scale: 1.5,
        ),
      );
      await reveal(t, find.text('Aprender con analogías'));
    },
  );

  testWidgets('Bienvenida y preferencias mantienen accesibles los botones', (
    t,
  ) async {
    viewport(t, const Size(320, 568));
    await t.pumpWidget(app(const WelcomeScreen(), scale: 1.4));
    await reveal(t, find.text('EMPEZAR AHORA'));
    await t.pumpWidget(app(const OnboardingScreen(), scale: 1.4));
    for (var i = 0; i < 2; i++) {
      final next = find.textContaining('SIGUIENTE');
      await reveal(t, next);
      await t.tap(next);
      await t.pump();
      await t.pump(const Duration(milliseconds: 550));
    }
    await reveal(t, find.textContaining('COMENZAR'));
    await t.pumpWidget(app(const ThemeCustomizationScreen(), scale: 1.4));
    await reveal(t, find.text('Prisma'));
    await t.tap(find.text('Prisma'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    await reveal(t, find.text('CONTINUAR CON PRISMA'));
  });
}
