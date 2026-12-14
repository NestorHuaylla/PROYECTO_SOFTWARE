import '../../home/domain/practice.dart';
import '../domain/tutor.dart';
import 'local_examples.dart';

/// Contenido revisable, sin llamadas de red ni espera simulada.
class LocalTutor implements AnalogyTutor {
  final RouteGenerator? generateRoute;
  const LocalTutor({this.generateRoute});

  static const references = ['Fútbol', 'Videojuegos', 'Cocina'];

  static String? referenceFor(String text) {
    final value = text.toLowerCase();
    if (RegExp(r'f[uú]tbol|\bgol(es)?\b|\bliga\b|penal|partido de f[uú]tbol')
        .hasMatch(value)) {
      return 'Fútbol';
    }
    if (RegExp(r'cocin|receta|reposter|hornear|pizza|pasteler')
        .hasMatch(value)) {
      return 'Cocina';
    }
    if (RegExp(r'minecraft|juego|gaming|brawl|left 4 dead|gamer|bloque')
        .hasMatch(value)) {
      return 'Videojuegos';
    }
    return null;
  }

  @override
  Future<StudyPlan> createPlan(StudyRequest request) async {
    final t = request.topic;
    final generate = generateRoute;
    if (generate != null) {
      final route = await generate(
        area: t.area,
        topic: t.title,
        universe: request.familiar,
        focus: request.focus,
      );
      if (route.questionOptions.length < 2 ||
          route.correctIndex < 0 ||
          route.correctIndex >= route.questionOptions.length) {
        throw const FormatException('Ejercicio incompleto');
      }
      return StudyPlan(
        id: t.id,
        reference: request.game?.label ?? route.universe,
        summary: route.formalDefinition,
        rule: route.formulaOrRule,
        lessons: [
          TutorLesson(
            t.title,
            [
              for (final e in route.equivalences)
                '${e.universeConcept} → ${e.realConcept}. ${e.shortDesc}',
              ...route.storyCards,
            ].join('\n\n'),
            route.formalDefinition,
            [
              TutorQuestion(
                route.questionPrompt,
                route.questionOptions,
                route.correctIndex,
                route.formulaOrRule,
                route.questionFeedback,
              ),
            ],
          ),
        ],
      );
    }

    final example = examples[t.id]!;
    final reference = request.game == null
        ? referenceFor(request.familiar)
        : 'Videojuegos';
    if (reference == null) {
      throw const FormatException('Referencia desconocida');
    }
    final analogy = switch (reference) {
      'Fútbol' => example.sport,
      'Cocina' => example.kitchen,
      _ => example.game,
    };
    final second = switch (request.focus) {
      KadirStudyFocus.desdeCero =>
        '${t.coreConcept}\n\n${t.keySteps[t.id == 'lm-01' ? 1 : 0]}',
      KadirStudyFocus.repasoRapido => '${t.shortGoal}\n\n${t.formulaOrRule}',
      KadirStudyFocus.modoExamen =>
        '${t.examplePrompt}\n\n${t.exampleResolution}',
    };
    return StudyPlan(
      id: t.id,
      reference: request.game?.label ?? reference,
      summary: t.coreConcept,
      rule: t.formulaOrRule,
      lessons: [
        TutorLesson(
          example.title,
          '$analogy\n\n${example.connection}',
          reference == 'Fútbol' ? example.game : example.sport,
          [example.check],
        ),
        TutorLesson(
          example.application,
          '$second\n\n${example.limit}',
          request.focus == KadirStudyFocus.modoExamen
              ? t.coreConcept
              : '${t.examplePrompt}\n${t.exampleResolution}',
          [
            TutorQuestion(
              t.checkQuestion,
              t.checkOptions,
              t.correctOptionIndex,
              switch (t.id) {
                'lm-01' => 'Busca el mayor número que divide a 24 y a 36 sin dejar resto.',
                'lm-02' => 'Resta 5 en ambos lados y después divide entre el número que acompaña a x.',
                'lm-03' => 'Calcula el 10 % y súmale la mitad de esa cantidad.',
                'ci-03' => 'Piensa en el gas que necesitamos para respirar.',
                _ => t.keySteps.first,
              },
              t.checkExplanation,
            ),
          ],
        ),
      ],
    );
  }

  @override
  Future<String> answer(TutorQuery query) async {
    final t = query.request.topic;
    final lesson = query.plan.lessons[query.lesson];
    final q = query.question;
    final message = query.text.toLowerCase();
    if (query.kind == HelpKind.pista || message.contains('pista')) {
      return q == null ? t.keySteps.first : lesson.questions[q].hint;
    }
    if (query.kind == HelpKind.ejemplo ||
        message.contains('ejemplo') ||
        message.contains('analogía') ||
        message.contains('analogia')) {
      return lesson.example;
    }
    if (message.contains('paso') ||
        message.contains('cómo') ||
        message.contains('como ') ||
        message.contains('no entiendo')) {
      return [for (final (i, step) in t.keySteps.indexed) '${i + 1}. $step']
          .join('\n');
    }
    if (message.contains('regla') ||
        message.contains('fórmula') ||
        message.contains('formula')) {
      return t.formulaOrRule;
    }
    if (message.contains('significa') ||
        message.contains('qué es') ||
        message.contains('definici')) {
      return t.coreConcept;
    }
    return 'La guía local puede mostrarte el procedimiento, una pista o un ejemplo. '
        'Prueba con «paso a paso» o «dame una pista».';
  }
}
