/// Dengue symptom risk assessor -- pure Dart, no Flutter dependencies.
///
/// All weights and thresholds are concentrated here so a clinical reviewer
/// can tune them without touching any UI code.
///
/// Scoring model (three layers, applied in order):
///   Layer 1 - Weighted symptom score: each symptom contributes its weight.
///   Layer 2 - Fever gate: without high fever the result is capped at Moderate.
///   Layer 3 - Mosquito exposure modifier: adds +2 vector bonus for Aedes aegypti,
///             Aedes albopictus, or a reported dengue vector bite when >=1 symptom present.
///
/// Raw score bands (symptom score + vector bonus, max raw = 23):
///   0-4  -> Low
///   5-9  -> Moderate
///   10+  -> High  (requires fever; otherwise capped at Moderate)
library;

enum RiskLevel { low, moderate, high }

enum VectorSpecies {
  aegypti(2),
  albopictus(2),

  /// Self-reported bite by a dengue vector (Aedes aegypti or Aedes albopictus)
  /// when visiting Risk Assessment directly without a prior scan.
  dengueVector(2);

  final int bonus;
  const VectorSpecies(this.bonus);

  static VectorSpecies? fromLabel(String? label) {
    final l = label?.toLowerCase() ?? '';
    if (l.contains('aegypti')) return VectorSpecies.aegypti;
    if (l.contains('albopictus')) return VectorSpecies.albopictus;
    return null;
  }
}

enum Symptom {
  // Core dengue symptoms
  highFever(3),
  severeHeadache(2),
  retroOrbitalPain(2),
  severeJointMusclePain(2),
  // Merged symptoms (absorb former WHO warning signs → higher weight)
  skinRashBleeding(3), // skin rash + mucosal bleeding
  vomitingNausea(3), // nausea + persistent vomiting
  fatigueLethargic(3), // fatigue + lethargy/restlessness
  abdominalPain(3); // severe abdominal pain

  final int weight;
  const Symptom(this.weight);
}

class RiskAssessment {
  final RiskLevel level;
  final int symptomScore;
  final int vectorBonus;
  final bool noSymptoms;
  final List<Symptom> topContributors;

  /// Maximum possible raw score (all 8 symptoms + dengue vector bonus).
  static const int maxRaw = 23; // 3+2+2+2+3+3+3+3 + 2

  const RiskAssessment({
    required this.level,
    required this.symptomScore,
    required this.vectorBonus,
    required this.noSymptoms,
    required this.topContributors,
  });

  int get total => symptomScore + vectorBonus;

  /// Normalized score on a 0–10 scale for display.
  double get normalized => (total / maxRaw * 10).clamp(0.0, 10.0);
}

class SymptomAssessor {
  static const int moderateThreshold = 5;
  static const int highThreshold = 10;

  static RiskAssessment assess(Set<Symptom> selected, {VectorSpecies? vector}) {
    final symptomScore = selected.fold<int>(0, (sum, s) => sum + s.weight);
    final hasFever = selected.contains(Symptom.highFever);
    final vectorBonus = (selected.isNotEmpty && vector != null)
        ? vector.bonus
        : 0;
    final total = symptomScore + vectorBonus;

    RiskLevel level;
    if (total >= highThreshold) {
      level = hasFever ? RiskLevel.high : RiskLevel.moderate;
    } else if (total >= moderateThreshold) {
      level = RiskLevel.moderate;
    } else {
      level = RiskLevel.low;
    }

    final contributors = selected.toList()
      ..sort((a, b) => b.weight.compareTo(a.weight));

    return RiskAssessment(
      level: level,
      symptomScore: symptomScore,
      vectorBonus: vectorBonus,
      noSymptoms: selected.isEmpty,
      topContributors: contributors.take(2).toList(),
    );
  }
}
