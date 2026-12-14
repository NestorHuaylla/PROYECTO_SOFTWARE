import '../../games/domain/game.dart';
import '../../home/domain/practice.dart';

typedef RouteGenerator = Future<KadirAnalogyRoute> Function({
  required KadirAreaId area,
  required String topic,
  required String universe,
  required KadirStudyFocus focus,
});

/// La app pide el plan una vez. Las dudas no vuelven a enviar el chat completo.
abstract interface class AnalogyTutor {
  Future<StudyPlan> createPlan(StudyRequest request);
  Future<String> answer(TutorQuery query);
}

class StudyRequest {
  final KadirSyllabusTopic topic;
  final String difficulty;
  final String familiar;
  final GameChoice? game;
  final KadirStudyFocus focus;

  const StudyRequest({
    required this.topic,
    required this.difficulty,
    required this.familiar,
    this.game,
    required this.focus,
  });

  Map<String, dynamic> toJson() => {
    'tema_id': topic.id,
    'tema': topic.title,
    'area': topic.area.name,
    'dificultad': difficulty,
    'referencia': game?.label ?? familiar,
    if (game?.rawgId != null) 'videojuego_id': game!.rawgId,
    'enfoque': focus.name,
  };
}

enum HelpKind { duda, pista, ejemplo }

class TutorQuery {
  final StudyRequest request;
  final StudyPlan plan;
  final int lesson;
  final int? question;
  final HelpKind kind;
  final String text;
  final List<({bool student, String text})> recent;

  const TutorQuery({
    required this.request,
    required this.plan,
    required this.lesson,
    this.question,
    required this.kind,
    required this.text,
    required this.recent,
  });

  Map<String, dynamic> toJson() => {
    ...request.toJson(),
    'plan_id': plan.id,
    'clase': lesson + 1,
    if (question != null) 'pregunta': question! + 1,
    'tipo': kind.name,
    'mensaje': text,
    'contexto': [
      for (final m in recent)
        {'rol': m.student ? 'estudiante' : 'tutor', 'texto': m.text},
    ],
  };
}

class StudyPlan {
  final String id;
  final String reference;
  final List<TutorLesson> lessons;
  final String summary;
  final String rule;

  const StudyPlan({
    required this.id,
    required this.reference,
    required this.lessons,
    required this.summary,
    required this.rule,
  });

  factory StudyPlan.fromJson(Map<String, dynamic> json) {
    final lessons = _list(json['clases'], 1, 6).map((lesson) {
      if (lesson is! Map<String, dynamic>) throw const FormatException();
      final questions = _list(lesson['preguntas'], 1, 3).map((q) {
        if (q is! Map<String, dynamic>) throw const FormatException();
        final choices = _list(q['opciones'], 2, 5).map(_text).toList();
        final correct = q['correcta'];
        if (correct is! int ||
            correct < 0 ||
            correct >= choices.length ||
            choices.map((s) => s.toLowerCase()).toSet().length !=
                choices.length) {
          throw const FormatException('Opciones de respuesta inválidas');
        }
        return TutorQuestion(
          _text(q['enunciado']),
          choices,
          correct,
          _text(q['pista']),
          _text(q['explicacion']),
        );
      }).toList();
      return TutorLesson(
        _text(lesson['titulo']),
        _text(lesson['explicacion']),
        _text(lesson['ejemplo']),
        questions,
      );
    }).toList();
    return StudyPlan(
      id: _text(json['plan_id']),
      reference: _text(json['referencia']),
      summary: _text(json['resumen']),
      rule: _text(json['regla']),
      lessons: lessons,
    );
  }

  // Progreso sigue recibiendo el mismo formato de acordeón.
  KadirAnalogyRoute asAccordion(String topic, {int? rawgId}) {
    final last = lessons.last.questions.last;
    return KadirAnalogyRoute(
      topic: topic,
      universe: reference,
      rawgId: rawgId,
      equivalences: const [],
      storyCards: lessons.map((l) => l.explanation).toList(),
      questionPrompt: last.prompt,
      questionOptions: last.options,
      correctIndex: last.correctIndex,
      questionFeedback: last.feedback,
      formalDefinition: summary,
      formulaOrRule: rule,
    );
  }
}

class TutorLesson {
  final String title;
  final String explanation;
  final String example;
  final List<TutorQuestion> questions;
  const TutorLesson(this.title, this.explanation, this.example, this.questions);
}

class TutorQuestion {
  final String prompt;
  final List<String> options;
  final int correctIndex;
  final String hint;
  final String feedback;
  const TutorQuestion(
    this.prompt,
    this.options,
    this.correctIndex,
    this.hint,
    this.feedback,
  );
}

List<dynamic> _list(dynamic value, int min, int max) {
  if (value is! List || value.length < min || value.length > max) {
    throw const FormatException('Lista incompleta o demasiado larga');
  }
  return value;
}

String _text(dynamic value) {
  if (value is! String || value.trim().isEmpty) {
    throw const FormatException('Falta un texto de la clase');
  }
  return value.trim();
}
