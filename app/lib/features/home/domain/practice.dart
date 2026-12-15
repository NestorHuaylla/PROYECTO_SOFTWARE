enum KadirAreaId { logicoMatematico, comprensionLectora, ciencias }

enum KadirStudyFocus { desdeCero, repasoRapido, modoExamen }

extension KadirStudyFocusExt on KadirStudyFocus {
  String get label {
    switch (this) {
      case KadirStudyFocus.desdeCero:
        return 'Desde cero';
      case KadirStudyFocus.repasoRapido:
        return 'Repaso rápido';
      case KadirStudyFocus.modoExamen:
        return 'Modo examen';
    }
  }
}

class KadirSyllabusTopic {
  final String id;
  final KadirAreaId area;
  final String unitNumber;
  final String title;
  final String shortGoal;
  final int? difficultyLevel;
  final String durationLabel;
  final String coreConcept;
  final String formulaOrRule;
  final List<String> keySteps;
  final String examplePrompt;
  final String exampleResolution;
  final String checkQuestion;
  final List<String> checkOptions;
  final int correctOptionIndex;
  final String checkExplanation;

  const KadirSyllabusTopic({
    required this.id,
    required this.area,
    required this.unitNumber,
    required this.title,
    required this.shortGoal,
    this.difficultyLevel,
    this.durationLabel = '',
    required this.coreConcept,
    required this.formulaOrRule,
    required this.keySteps,
    required this.examplePrompt,
    required this.exampleResolution,
    required this.checkQuestion,
    required this.checkOptions,
    required this.correctOptionIndex,
    required this.checkExplanation,
  });
}

class KadirAnalogyEquivalence {
  final String universeConcept;
  final String realConcept;
  final String shortDesc;

  const KadirAnalogyEquivalence({
    required this.universeConcept,
    required this.realConcept,
    required this.shortDesc,
  });
}

class KadirAnalogyRoute {
  final String topic;
  final String universe;
  final int? rawgId;
  final List<KadirAnalogyEquivalence> equivalences;
  final List<String> storyCards;
  final String questionPrompt;
  final List<String> questionOptions;
  final int correctIndex;
  final String questionFeedback;
  final String formalDefinition;
  final String formulaOrRule;

  const KadirAnalogyRoute({
    required this.topic,
    required this.universe,
    this.rawgId,
    required this.equivalences,
    required this.storyCards,
    required this.questionPrompt,
    required this.questionOptions,
    required this.correctIndex,
    required this.questionFeedback,
    required this.formalDefinition,
    required this.formulaOrRule,
  });
}

/// Catálogo oficial de temas por área (4 temas por cada una de las 3 áreas)
List<KadirSyllabusTopic> getKadirSyllabus(KadirAreaId area) {
  switch (area) {
    case KadirAreaId.logicoMatematico:
      return const [
        KadirSyllabusTopic(
          id: 'lm-01',
          area: KadirAreaId.logicoMatematico,
          unitNumber: '01',
          title: 'Fracciones y proporciones',
          shortGoal: 'Equivalencias, simplificación y regla de tres directa.',
          durationLabel: '5 min',
          coreConcept: 'Una fracción a/b indica cuántas partes iguales tomas de un total dividido en b partes. Dos razones forman una proporción cuando mantienen exactamente la misma relación al escalar.',
          formulaOrRule: 'a / b = c / d  ⇔  a · d = b · c   (b ≠ 0, d ≠ 0)',
          keySteps: [
            'Identifica el numerador (partes tomadas) y el denominador (total de partes).',
            'Simplifica dividiendo arriba y abajo por su Máximo Común Divisor.',
            'Para hallar una incógnita, aplica producto cruzado y despeja.',
          ],
          examplePrompt: 'Si 3 cuadernos cuestan S/ 18, ¿cuánto costarán 5 cuadernos iguales?',
          exampleResolution: '3 / 18 = 5 / x → 3x = 90 → x = 90 / 3 = S/ 30.',
          checkQuestion:
              '¿Cuál es la fracción irreductible equivalente a 24/36?',
          checkOptions: ['4/9', '2/3', '3/4', '6/9'],
          correctOptionIndex: 1,
          checkExplanation: 'El MCD de 24 y 36 es 12. Al dividir ambos términos entre 12 obtienes 2/3.',
        ),
        KadirSyllabusTopic(
          id: 'lm-02',
          area: KadirAreaId.logicoMatematico,
          unitNumber: '02',
          title: 'Ecuaciones de primer grado',
          shortGoal: 'Despeje de incógnitas, transposición y comprobación.',
          durationLabel: '6 min',
          coreConcept: 'Una ecuación lineal es una balanza en equilibrio con una incógnita de exponente 1. Todo lo que haces en un lado de la igualdad debes aplicarlo igual en el otro.',
          formulaOrRule: 'ax + b = c  ⇒  x = (c − b) / a   (a ≠ 0)',
          keySteps: [
            'Agrupa los términos con x en un lado y las constantes en el otro.',
            'Reduce términos semejantes en ambos miembros.',
            'Divide por el coeficiente de x y comprueba el resultado.',
          ],
          examplePrompt: 'Resuelve la ecuación: 4x − 7 = 17',
          exampleResolution: '4x = 17 + 7 → 4x = 24 → x = 24 / 4 = 6. (Comprobación: 4·6 − 7 = 17).',
          checkQuestion: '¿Qué valor de x satisface la ecuación 3x + 5 = 20?',
          checkOptions: ['x = 4', 'x = 5', 'x = 6', 'x = 8'],
          correctOptionIndex: 1,
          checkExplanation:
              'Restas 5 en ambos lados (3x = 15) y divides entre 3: x = 5.',
        ),
        KadirSyllabusTopic(
          id: 'lm-03',
          area: KadirAreaId.logicoMatematico,
          unitNumber: '03',
          title: 'Porcentajes y variaciones',
          shortGoal: 'Cálculo de descuentos, aumentos y tantos por ciento.',
          durationLabel: '5 min',
          coreConcept: 'Un porcentaje representa una fracción con denominador 100. Calcular el p% de una cantidad equivale a multiplicarla por p/100.',
          formulaOrRule: 'p% de N = (p / 100) · N',
          keySteps: [
            'Convierte el porcentaje a decimal dividiendo entre 100.',
            'Multiplica el decimal por el valor base.',
            'Suma si es aumento o resta si es descuento respecto al 100% inicial.',
          ],
          examplePrompt:
              'Una mochila de S/ 120 tiene 20% de descuento. ¿Cuánto pagas?',
          exampleResolution: 'Descuento = 0.20 × 120 = S/ 24. Precio final = 120 − 24 = S/ 96.',
          checkQuestion: '¿Cuánto es el 15% de 200?',
          checkOptions: ['20', '25', '30', '35'],
          correctOptionIndex: 2,
          checkExplanation: '(15 / 100) × 200 = 15 × 2 = 30.',
        ),
        KadirSyllabusTopic(
          id: 'lm-04',
          area: KadirAreaId.logicoMatematico,
          unitNumber: '04',
          title: 'Teorema de Pitágoras',
          shortGoal:
              'Relación entre catetos e hipotenusa en triángulos rectángulos.',
          durationLabel: '6 min',
          coreConcept: 'En todo triángulo rectángulo (con ángulo de 90°), el cuadrado de la hipotenusa es igual a la suma de los cuadrados de los dos catetos.',
          formulaOrRule: 'c² = a² + b²   ⇒   c = √(a² + b²)',
          keySteps: [
            'Ubica el ángulo de 90°: el lado opuesto siempre es la hipotenusa (c).',
            'Eleva al cuadrado las medidas conocidas.',
            'Suma si buscas la hipotenusa o resta si buscas un cateto, y extrae la raíz.',
          ],
          examplePrompt: 'Un triángulo rectángulo tiene catetos de 6 cm y 8 cm. Halla la hipotenusa.',
          exampleResolution: 'c² = 6² + 8² = 36 + 64 = 100 → c = √100 = 10 cm.',
          checkQuestion:
              'Si los catetos miden 3 m y 4 m, ¿cuánto mide la hipotenusa?',
          checkOptions: ['5 m', '6 m', '7 m', '12 m'],
          correctOptionIndex: 0,
          checkExplanation: 'c = √(3² + 4²) = √(9 + 16) = √25 = 5 m.',
        ),
      ];
    case KadirAreaId.comprensionLectora:
      return const [
        KadirSyllabusTopic(
          id: 'cl-01',
          area: KadirAreaId.comprensionLectora,
          unitNumber: '01',
          title: 'Idea principal e inferencia',
          shortGoal:
              'Separar el mensaje central de los detalles y leer entre líneas.',
          durationLabel: '5 min',
          coreConcept: 'La idea principal sintetiza qué afirma el texto en esencia. Inferir consiste en deducir una conclusión implícita combinando pistas explícitas con lógica.',
          formulaOrRule: 'Idea principal = Tema + Afirmación central  |  Inferencia = Pista + Lógica',
          keySteps: [
            'Pregúntate: "¿De qué trata el párrafo y qué es lo más importante que afirma?"',
            'Comprueba jerarquía: sin la idea principal el párrafo pierde sentido.',
            'Valida toda inferencia con una frase explícita del texto.',
          ],
          examplePrompt: '"El patio estaba empapado y todos entraron sacudiendo sus paraguas."',
          exampleResolution: 'Inferencia válida: acaba de llover (respaldada por "empapado" y "paraguas").',
          checkQuestion:
              '¿Qué condición debe cumplir siempre una inferencia correcta?',
          checkOptions: [
            'Repetir palabra por palabra la primera oración.',
            'Apoyarse en pistas reales del texto sin inventar datos.',
            'Expresar únicamente si te gustó la lectura.',
            'Incluir muchos adjetivos.',
          ],
          correctOptionIndex: 1,
          checkExplanation: 'Inferir requiere deducir a partir de evidencias presentes en el texto.',
        ),
        KadirSyllabusTopic(
          id: 'cl-02',
          area: KadirAreaId.comprensionLectora,
          unitNumber: '02',
          title: 'Texto argumentativo y tesis',
          shortGoal:
              'Detectar la postura del autor, sus razones y el respaldo.',
          durationLabel: '6 min',
          coreConcept: 'Un texto argumentativo defiende una postura (tesis) usando razones verificables o datos (argumentos) y cierra con una conclusión coherente.',
          formulaOrRule: 'Tesis (Postura) + Argumentos (Por qué) + Conclusión',
          keySteps: [
            'Localiza la tesis: es la opinión debatible defendida por el autor.',
            'Distingue los argumentos: responden a "¿por qué afirma eso?".',
            'Identifica contraargumentos con "aunque" o "sin embargo".',
          ],
          examplePrompt: '"Dormir 8 horas mejora la memoria escolar, pues reduce 30% los errores."',
          exampleResolution: 'Tesis: dormir 8 horas mejora la memoria. Argumento: el dato del 30%.',
          checkQuestion:
              '¿Qué elemento expresa la postura central que defiende el autor?',
          checkOptions: [
            'La anécdota inicial',
            'La tesis',
            'La bibliografía',
            'El subtítulo',
          ],
          correctOptionIndex: 1,
          checkExplanation: 'La tesis es la proposición central que se sostiene con argumentos.',
        ),
        KadirSyllabusTopic(
          id: 'cl-03',
          area: KadirAreaId.comprensionLectora,
          unitNumber: '03',
          title: 'Conectores lógicos y cohesión',
          shortGoal: 'Relaciones de causa, consecuencia, contraste y adición.',
          durationLabel: '5 min',
          coreConcept: 'Los conectores lógicos unen ideas y revelan su relación exacta: causa ("porque"), consecuencia ("por lo tanto"), contraste ("sin embargo") o adición ("además").',
          formulaOrRule: 'Causa (porque) · Consecuencia (por ello) · Contraste (pero / aunque)',
          keySteps: [
            'Lee la idea anterior y posterior al conector para identificar su vínculo.',
            'Sustituye por otro conector de la misma familia para confirmar sentido.',
            'No confundas causa ("debido a que") con consecuencia ("por consiguiente").',
          ],
          examplePrompt: '"Estudió toda la semana; ______, obtuvo la nota más alta del salón."',
          exampleResolution:
              'La segunda idea es el efecto de la primera → "por lo tanto".',
          checkQuestion:
              '¿Qué tipo de relación establece el conector "sin embargo"?',
          checkOptions: [
            'Causa',
            'Contraste u oposición',
            'Secuencia temporal',
            'Ejemplificación',
          ],
          correctOptionIndex: 1,
          checkExplanation: '"Sin embargo" introduce una idea que contrasta o limita lo anterior.',
        ),
        KadirSyllabusTopic(
          id: 'cl-04',
          area: KadirAreaId.comprensionLectora,
          unitNumber: '04',
          title: 'Hecho vs. opinión e intención',
          shortGoal: 'Diferenciar datos comprobables de juicios del autor.',
          durationLabel: '5 min',
          coreConcept: 'Un hecho es un dato objetivo comprobable como verdadero o falso. Una opinión expresa un juicio o valoración personal del autor.',
          formulaOrRule:
              'Hecho = Comprobable  ≠  Opinión = Valoración personal',
          keySteps: [
            'Busca fechas, cifras, mediciones o sucesos verificables (hechos).',
            'Detecta adjetivos valorativos como "mejor", "aburrido" o "injusto" (opiniones).',
            'Identifica si el propósito es informar, persuadir o entretener.',
          ],
          examplePrompt: '"La biblioteca abre a las 8:00 a. m. y es el mejor lugar del colegio."',
          exampleResolution:
              'Hecho: "abre a las 8:00 a. m.". Opinión: "es el mejor lugar".',
          checkQuestion: '¿Cuál de los siguientes enunciados es un HECHO?',
          checkOptions: [
            'El invierno es la estación más aburrida.',
            'El agua hierve a 100 °C al nivel del mar.',
            'Las matemáticas deberían durar media hora.',
            'Ese libro tiene el mejor final.',
          ],
          correctOptionIndex: 1,
          checkExplanation: 'El punto de ebullición del agua a nivel del mar es comprobable objetivamente.',
        ),
      ];
    case KadirAreaId.ciencias:
      return const [
        KadirSyllabusTopic(
          id: 'ci-01',
          area: KadirAreaId.ciencias,
          unitNumber: '01',
          title: 'Fisión Nuclear y Reacción en Cadena',
          shortGoal: 'División de núcleos pesados, neutrones libres y control.',
          durationLabel: '6 min',
          coreConcept: 'La fisión nuclear divide un núcleo atómico pesado e inestable (Uranio-235) al absorber un neutrón, liberando gran energía y nuevos neutrones capaces de fisionar otros núcleos.',
          formulaOrRule:
              '²³⁵U + ¹n → ¹⁴¹Ba + ⁹²Kr + 3 ¹n + Energía (ΔE = Δm · c²)',
          keySteps: [
            'Un neutrón impacta y desestabiliza un núcleo pesado de Uranio-235.',
            'El núcleo se divide en dos núcleos más ligeros liberando calor y neutrones.',
            'Las barras de control absorben neutrones excedentes para regular la reacción.',
          ],
          examplePrompt: '¿Qué función cumplen las barras de control en una central nuclear?',
          exampleResolution: 'Absorben neutrones excedentes (con boro o cadmio) para mantener la reacción estable.',
          checkQuestion: '¿Qué ocurre en una fisión nuclear?',
          checkOptions: [
            'Dos núcleos ligeros se fusionan en uno pesado.',
            'Un núcleo pesado se divide al absorber un neutrón, liberando energía.',
            'Los electrones se convierten en protones.',
            'Un átomo se detiene por completo.',
          ],
          correctOptionIndex: 1,
          checkExplanation: 'Fisión significa división de un núcleo pesado; la unión de núcleos ligeros es fusión.',
        ),
        KadirSyllabusTopic(
          id: 'ci-02',
          area: KadirAreaId.ciencias,
          unitNumber: '02',
          title: 'Leyes de Newton y fuerza neta',
          shortGoal: 'Inercia, segunda ley (F = m·a) y acción-reacción.',
          durationLabel: '6 min',
          coreConcept: 'Un cuerpo mantiene su estado salvo que actúe una fuerza neta (inercia), la aceleración es proporcional a la fuerza neta (F = m·a) y toda acción tiene una reacción igual y opuesta.',
          formulaOrRule: 'F_neta = m · a   (1 N = 1 kg · m/s²)',
          keySteps: [
            '1ra Ley: si F_neta = 0 N, el objeto sigue en reposo o con velocidad constante.',
            '2da Ley: calcula aceleración con a = F / m.',
            '3ra Ley: acción y reacción actúan sobre cuerpos distintos en sentido opuesto.',
          ],
          examplePrompt: 'Empujas una caja de 5 kg con una fuerza neta de 20 N. ¿Cuál es su aceleración?',
          exampleResolution: 'a = F / m = 20 N / 5 kg = 4 m/s².',
          checkQuestion: 'Si aplicas 30 N de fuerza neta a un carrito de 6 kg, ¿qué aceleración adquiere?',
          checkOptions: ['3 m/s²', '5 m/s²', '18 m/s²', '36 m/s²'],
          correctOptionIndex: 1,
          checkExplanation:
              'Por la segunda ley de Newton: a = 30 / 6 = 5 m/s².',
        ),
        KadirSyllabusTopic(
          id: 'ci-03',
          area: KadirAreaId.ciencias,
          unitNumber: '03',
          title: 'Fotosíntesis y respiración celular',
          shortGoal:
              'Conversión de energía solar en glucosa y liberación de ATP.',
          durationLabel: '5 min',
          coreConcept: 'En los cloroplastos la fotosíntesis convierte luz, agua y CO₂ en glucosa y O₂. En las mitocondrias la respiración celular descompone la glucosa con O₂ para liberar energía útil (ATP).',
          formulaOrRule: '6 CO₂ + 6 H₂O + Luz ⇄ C₆H₁₂O₆ + 6 O₂',
          keySteps: [
            'Fotosíntesis: ocurre en cloroplastos y almacena energía en glucosa.',
            'Respiración celular: ocurre en mitocondrias y produce ATP.',
            'Son procesos complementarios: los productos de uno son reactivos del otro.',
          ],
          examplePrompt: '¿En qué organelo celular se libera ATP a partir de glucosa y oxígeno?',
          exampleResolution: 'En la mitocondria, mediante respiración celular.',
          checkQuestion: '¿Qué gas liberan las plantas como producto principal de la fotosíntesis?',
          checkOptions: [
            'Dióxido de carbono (CO₂)',
            'Oxígeno (O₂)',
            'Nitrógeno (N₂)',
            'Metano (CH₄)',
          ],
          correctOptionIndex: 1,
          checkExplanation: 'Las plantas absorben CO₂ y liberan oxígeno (O₂) durante la fotosíntesis.',
        ),
        KadirSyllabusTopic(
          id: 'ci-04',
          area: KadirAreaId.ciencias,
          unitNumber: '04',
          title: 'Enlaces químicos (iónico y covalente)',
          shortGoal: 'Transferencia y compartición de electrones de valencia.',
          durationLabel: '5 min',
          coreConcept: 'Los átomos se enlazan buscando estabilidad (octeto). En el enlace iónico un metal transfiere electrones a un no metal; en el covalente dos no metales comparten pares de electrones.',
          formulaOrRule: 'Iónico = Metal + No metal (transfiere e⁻)  |  Covalente = No metales (comparte e⁻)',
          keySteps: [
            'Observa los electrones de valencia de cada elemento.',
            'Metal + no metal forman iones opuestos que se atraen (iónico).',
            'Dos no metales comparten pares de electrones (covalente).',
          ],
          examplePrompt: '¿Qué tipo de enlace une al sodio (metal) y al cloro (no metal) en la sal?',
          exampleResolution: 'Enlace iónico: el sodio cede 1 electrón al cloro formando Na⁺ y Cl⁻.',
          checkQuestion: '¿Qué sucede con los electrones en un enlace covalente como el agua (H₂O)?',
          checkOptions: [
            'Se destruyen en la reacción.',
            'Se comparten entre átomos no metálicos.',
            'Pasan del metal al aire.',
            'Se convierten en neutrones.',
          ],
          correctOptionIndex: 1,
          checkExplanation: 'Hidrógeno y oxígeno son no metales, por lo que comparten electrones.',
        ),
      ];
  }
}
