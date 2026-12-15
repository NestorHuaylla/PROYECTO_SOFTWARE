import 'package:flutter/foundation.dart';

import '../../games/domain/game.dart';
import '../../home/domain/practice.dart';
import '../data/api_tutor.dart';
import '../data/local_tutor.dart';
import '../domain/tutor.dart';

enum TutorStage { difficulty, familiar, plan, lesson, quiz, reviewed, finished }

/// Una conversación por tema, compartida solo mientras el alumno esté en la app.
class TutorSession extends ChangeNotifier {
  final KadirSyllabusTopic topic;
  final AnalogyTutor tutor;
  final messages = <({bool student, String text})>[];

  TutorSession(this.topic, this.tutor);

  TutorStage stage = TutorStage.difficulty;
  KadirStudyFocus focus = KadirStudyFocus.desdeCero;
  String _difficulty = '';
  StudyRequest? _request;
  int? get rawgId => _request?.game?.rawgId;
  StudyPlan? plan;
  int lessonIndex = 0;
  int questionIndex = 0;
  int solved = 0;
  bool saved = false;
  bool busy = false;
  String? error;
  Future<void> Function()? _retry;

  bool get local =>
      tutor is LocalTutor && (tutor as LocalTutor).generateRoute == null;
  bool get finished => stage == TutorStage.finished;
  TutorLesson get lesson => plan!.lessons[lessonIndex];
  TutorQuestion get question => lesson.questions[questionIndex];

  Map<String, dynamic> get bookmark => {
    'tema_id': topic.id,
    if (!local) 'plan_id': plan!.id,
    'referencia': plan!.reference,
    if (rawgId != null) 'videojuego_rawg_id': rawgId,
    'enfoque': focus.name,
    'clase_actual': lessonIndex + (stage == TutorStage.reviewed ? 2 : 1),
    'pregunta_actual': stage == TutorStage.quiz ? questionIndex + 1 : null,
    'completado': finished,
  };

  void restore(
    StudyRequest request,
    StudyPlan savedPlan,
    Map<String, dynamic> mark,
  ) {
    final index = (mark['clase_actual'] as int) - 1;
    final number = mark['pregunta_actual'] as int?;
    if (index < 0 ||
        index >= savedPlan.lessons.length ||
        (number != null &&
            (number < 1 ||
                number > savedPlan.lessons[index].questions.length))) {
      throw const FormatException();
    }
    focus = request.focus;
    _request = request;
    plan = savedPlan;
    lessonIndex = index;
    questionIndex = (number ?? 1) - 1;
    stage = mark['completado'] == true
        ? TutorStage.finished
        : number == null
        ? TutorStage.lesson
        : TutorStage.quiz;
    solved =
        savedPlan.lessons
            .take(index)
            .fold<int>(0, (n, l) => n + l.questions.length) +
        (finished ? lesson.questions.length : questionIndex);
    _say('Retomamos el plan con ${savedPlan.reference}.');
    for (final (i, l) in savedPlan.lessons.take(index + 1).indexed) {
      _say('Clase ${i + 1} · ${l.title}\n\n${l.explanation}');
    }
  }

  void _say(String text, {bool student = false}) {
    messages.add((student: student, text: text));
  }

  // Solo saludos completos. «Hola, no entiendo las fracciones» es una duda.
  static final _greeting = RegExp(
    r'^(?:hola+|buenas(?: tardes| noches)?|buenos d[ií]as|buen d[ií]a|hey|qu[eé] tal)'
    r'(?: (?:mano|lumi|kitsune|yaka|tutor))?(?: c[oó]mo est[aá]s| qu[eé] tal)?$',
  );

  String get _greetingReply => switch (stage) {
    TutorStage.difficulty =>
      '¡Hola! Cuéntame qué se te complica o elige cómo quieres empezar.',
    TutorStage.familiar =>
      '¡Hola! ¿Usamos un ejemplo de fútbol, cocina o algún videojuego?',
    TutorStage.plan =>
      '¡Hola! Tu plan está listo. ¿Empezamos la primera clase?',
    TutorStage.lesson => '¡Hola! ¿Qué duda tienes sobre «${lesson.title}»?',
    TutorStage.quiz => '¡Hola! Si necesitas ayuda, toca «Dame una pista».',
    TutorStage.reviewed => '¡Hola! ¿Pasamos a la siguiente clase?',
    TutorStage.finished => '¡Hola! ¿Qué parte del tema quieres repasar?',
  };

  void restart() {
    if (busy) return;
    stage = TutorStage.difficulty;
    messages.clear();
    _request = null;
    plan = null;
    _retry = null;
    error = null;
    _difficulty = '';
    focus = KadirStudyFocus.desdeCero;
    saved = false;
    lessonIndex = questionIndex = solved = 0;
    notifyListeners();
  }

  Future<void> send(
    String input, {
    HelpKind kind = HelpKind.duda,
    GameChoice? game,
  }) async {
    final text = game?.label ?? input.trim();
    if (busy || text.isEmpty) return;
    final lower = text.toLowerCase();
    if (stage == TutorStage.quiz) {
      final choice = question.options.indexWhere(
        (o) => o.toLowerCase() == lower,
      );
      final letter = lower.length == 1 ? lower.codeUnitAt(0) - 97 : -1;
      if (choice >= 0 || (letter >= 0 && letter < question.options.length)) {
        choose(choice >= 0 ? choice : letter);
        return;
      }
    }
    final words = lower
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
        .trim();
    if (game == null && kind == HelpKind.duda && _greeting.hasMatch(words)) {
      _say(text, student: true);
      _say(_greetingReply);
      notifyListeners();
      return;
    }
    if (stage == TutorStage.difficulty) {
      _difficulty = text;
      focus = lower.contains('examen')
          ? KadirStudyFocus.modoExamen
          : lower.contains('repas')
          ? KadirStudyFocus.repasoRapido
          : KadirStudyFocus.desdeCero;
      _say(text, student: true);
      _say('¿Qué actividad conoces bien? La usaré para explicarte el tema.');
      stage = TutorStage.familiar;
      notifyListeners();
      return;
    }
    if (stage == TutorStage.familiar) {
      _say(text, student: true);
      if (local && game == null && LocalTutor.referenceFor(text) == null) {
        _say(
          'Aún no tengo ejemplos de eso en la guía local. ¿Cuál de estas actividades te resulta más familiar?',
        );
        notifyListeners();
        return;
      }
      final request = StudyRequest(
        topic: topic,
        difficulty: _difficulty,
        familiar: text,
        game: game,
        focus: focus,
      );
      _request = request;
      await _run(() async {
        final result = await tutor.createPlan(request);
        plan = result;
        stage = TutorStage.plan;
        final intro = local && game != null
            ? 'Elegiste ${game.label}. La guía local usa ejemplos generales de videojuegos.'
            : 'Partamos de un ejemplo de ${local ? result.reference.toLowerCase() : result.reference}.';
        _say('$intro Al final de cada clase practicaremos juntos.');
      });
      return;
    }
    if (stage != TutorStage.quiz &&
        !finished &&
        const {
          'sí',
          'si',
          'empezar',
          'siguiente',
          'practicar',
          'continuar',
          'vamos',
        }.contains(lower)) {
      advance();
      return;
    }
    // El plan trae una pista y un ejemplo. Consultarlos no consume otra petición.
    if (kind == HelpKind.ejemplo ||
        (kind == HelpKind.pista && stage == TutorStage.quiz)) {
      error = null;
      _retry = null;
      _say(text, student: true);
      _say(kind == HelpKind.ejemplo ? lesson.example : question.hint);
      notifyListeners();
      return;
    }
    final query = TutorQuery(
      request: _request!,
      plan: plan!,
      lesson: lessonIndex,
      question: stage == TutorStage.quiz ? questionIndex : null,
      kind: kind,
      text: text,
      recent: messages
          .skip(messages.length > 4 ? messages.length - 4 : 0)
          .toList(),
    );
    _say(text, student: true);
    await _run(() async => _say(await tutor.answer(query)));
  }

  Future<void> _run(Future<void> Function() action) async {
    busy = true;
    error = null;
    _retry = null;
    notifyListeners();
    try {
      await action();
    } catch (e) {
      error = switch (e) {
        TutorApiError() => e.message,
        FormatException() =>
          'La respuesta llegó incompleta. Vuelve a intentarlo.',
        _ => 'No pude conectar con el tutor. Puedes volver a intentarlo.',
      };
      _retry = action;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> retry() async {
    if (!busy && _retry != null) await _run(_retry!);
  }

  void advance() {
    if (busy) return;
    switch (stage) {
      case TutorStage.plan:
      case TutorStage.reviewed:
        if (stage == TutorStage.reviewed) lessonIndex++;
        questionIndex = 0;
        stage = TutorStage.lesson;
        _say(
          'Clase ${lessonIndex + 1} · ${lesson.title}\n\n${lesson.explanation}',
        );
      case TutorStage.lesson:
        stage = TutorStage.quiz;
      default:
        return;
    }
    _retry = null;
    error = null;
    notifyListeners();
  }

  void choose(int index) {
    if (busy || stage != TutorStage.quiz) return;
    final q = question;
    if (index < 0 || index >= q.options.length) return;
    _retry = null;
    error = null;
    if (index != q.correctIndex) {
      _say(q.options[index], student: true);
      _say('Intentémoslo de nuevo. ${q.hint}');
    } else {
      _say(q.prompt);
      _say(q.options[index], student: true);
      solved++;
      _say('¡Correcto! ${q.feedback}');
      if (questionIndex + 1 < lesson.questions.length) {
        questionIndex++;
      } else {
        stage = lessonIndex + 1 < plan!.lessons.length
            ? TutorStage.reviewed
            : TutorStage.finished;
      }
    }
    notifyListeners();
  }

  void save(ValueChanged<KadirAnalogyRoute> onSave) {
    if (!finished || saved) return;
    onSave(plan!.asAccordion(topic.title, rawgId: rawgId));
    saved = true;
    notifyListeners();
  }
}
