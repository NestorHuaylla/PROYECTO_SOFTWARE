import 'package:app/core/widgets/kadir_motion.dart';
import 'package:app/features/analogies/data/local_tutor.dart';
import 'package:app/features/analogies/presentation/analogy_chat_screen.dart';
import 'package:app/features/analogies/presentation/tutor_session.dart';
import 'package:app/features/auth/presentation/screen/login_screen.dart';
import 'package:app/features/auth/presentation/screen/register_screen.dart';
import 'package:app/features/home/domain/practice.dart';
import 'package:app/features/home/presentation/screens/home_screen.dart';
import 'package:app/features/home/presentation/screens/modes_screen.dart';
import 'package:app/features/home/presentation/screens/skills_screen.dart';
import 'package:app/features/onboarding/presentation/screens/onboarding_screen.dart';
import 'package:app/features/settings/presentation/screens/theme_customization_screen.dart';
import 'package:app/features/welcome/presentation/screens/welcome_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget app(Widget screen, {bool reduced = false}) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
    child: child!,
  ),
  home: screen,
);

double revealOpacity(WidgetTester t, int index) {
  final opacity = find.descendant(
    of: find.byType(KadirReveal).at(index),
    matching: find.byType(Opacity),
  );
  return t.widget<Opacity>(opacity.first).opacity;
}

void main() {
  testWidgets(
    'La barra se actualiza desde su posición actual y respeta sus límites',
    (t) async {
      Widget bar(double value, {bool reduced = false}) => app(
        Center(
          child: KadirProgressBar(
            value: value,
            height: 8,
            track: Colors.grey,
            colors: const [Colors.teal, Colors.purple],
          ),
        ),
        reduced: reduced,
      );
      double fraction() => t
          .widget<FractionallySizedBox>(find.byType(FractionallySizedBox))
          .widthFactor!;
      await t.pumpWidget(bar(.7));
      expect(fraction(), 0);
      await t.pump(const Duration(milliseconds: 320));
      final partial = fraction();
      expect(partial, inExclusiveRange(0, .7));
      await t.pumpWidget(bar(.9));
      expect(fraction(), closeTo(partial, .001));
      await t.pumpAndSettle();
      expect(fraction(), .9);
      await t.pumpWidget(bar(1.4));
      await t.pumpAndSettle();
      expect(fraction(), 1);
      await t.pumpWidget(bar(-1, reduced: true));
      expect(fraction(), 0);
      await t.pumpWidget(bar(.65, reduced: true));
      expect(fraction(), .65);
    },
  );

  testWidgets(
    'Las áreas aparecen en orden y no se reinician al cambiar de paleta',
    (t) async {
      await t.pumpWidget(app(const KadirModesScreen()));
      await t.pump(const Duration(milliseconds: 210));
      expect(revealOpacity(t, 0), greaterThan(revealOpacity(t, 1)));
      expect(revealOpacity(t, 1), greaterThan(0));
      expect(revealOpacity(t, 2), 0);
      await t.pumpAndSettle();
      await t.pumpWidget(
        app(const KadirModesScreen(paletteMode: KadirPaletteMode.prisma)),
      );
      for (var i = 0; i < 3; i++) {
        expect(revealOpacity(t, i), 1);
      }
    },
  );

  testWidgets(
    'El portal acepta un solo destino y permite salir a mitad del cruce',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final actions = <String>[];
      final home = KadirHomeScreen(
        onOpenModes: () => actions.add('modos'),
        onContinueLastTopic: () => actions.add('práctica'),
        onOpenProfile: () => actions.add('perfil'),
      );
      await t.pumpWidget(app(home));
      await t.tap(find.text('Modos de aprendizaje'));
      await t.tap(find.text('Continuar con'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 430));
      expect(actions, isEmpty);
      await t.pump(const Duration(milliseconds: 440));
      expect(actions, ['modos']);
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Continuar con'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 340));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 1));
      expect(actions, ['modos']);
    },
  );

  testWidgets(
    'Reducir movimiento detiene los fondos y muestra los controles de inmediato',
    (t) async {
      for (final screen in const <Widget>[
        WelcomeScreen(),
        OnboardingScreen(),
        ThemeCustomizationScreen(),
        RegisterScreen(),
        KadirLoginScreen(),
        KadirHomeScreen(),
        KadirModesScreen(),
        KadirSkillsScreen(),
      ]) {
        await t.pumpWidget(app(screen, reduced: true));
        if (find.byType(KadirReveal).evaluate().isNotEmpty) {
          expect(revealOpacity(t, 0), 1);
        }
        await t.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 2),
        );
        expect(
          t.binding.transientCallbackCount,
          0,
          reason: screen.runtimeType.toString(),
        );
      }
      await t.pumpWidget(app(const KadirHomeScreen()));
      await t.pump(const Duration(seconds: 1));
      expect(t.binding.transientCallbackCount, greaterThan(0));
      await t.pumpWidget(app(const KadirHomeScreen(), reduced: true));
      await t.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 2),
      );
      expect(t.binding.transientCallbackCount, 0);
    },
  );

  testWidgets(
    'El chat solo anima los mensajes nuevos, incluso si se reinicia la conversación',
    (t) async {
      final session = TutorSession(
        getKadirSyllabus(KadirAreaId.logicoMatematico).first,
        const LocalTutor(),
      );
      await session.send('Hola');
      final screen = AnalogyChatScreen(
        session: session,
        palette: KadirPalette.fromMode(KadirPaletteMode.orbita),
        mascotId: KadirMascotId.lumi,
        name: 'Lumi',
        initialUniverse: '',
        onComplete: () {},
      );
      await t.pumpWidget(app(screen));
      expect(revealOpacity(t, 1), 1);
      await session.send('Hola, Lumi');
      await t.pump();
      await t.pump(const Duration(milliseconds: 40));
      expect(revealOpacity(t, 1), 1);
      expect(revealOpacity(t, 2), inExclusiveRange(0, 1));
      expect(revealOpacity(t, 3), 0);
      await t.pumpAndSettle();
      expect(revealOpacity(t, 3), 1);
      session.restart();
      await t.pump();
      await session.send('Buenas');
      await t.pump();
      expect(revealOpacity(t, 0), 0);
      await t.pumpAndSettle();
      expect(revealOpacity(t, 1), 1);
      await t.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );
}
