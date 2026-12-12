import 'package:flutter_test/flutter_test.dart';
import 'package:DengueLens/services/symptom_assessor.dart';

void main() {
  group('SymptomAssessor', () {
    test('no symptoms → Low risk, score 0', () {
      final result = SymptomAssessor.assess(<Symptom>{});
      expect(result.level, RiskLevel.low);
      expect(result.total, 0);
      expect(result.noSymptoms, isTrue);
    });

    test('fever alone → Low risk (weight 3, under threshold 5)', () {
      final result = SymptomAssessor.assess({Symptom.highFever});
      expect(result.level, RiskLevel.low);
      expect(result.symptomScore, 3);
    });

    test('fever + retroOrbitalPain → Moderate (3+2 = 5)', () {
      final result = SymptomAssessor.assess({
        Symptom.highFever,
        Symptom.retroOrbitalPain,
      });
      expect(result.level, RiskLevel.moderate);
      expect(result.total, 5);
    });

    test('high score without fever caps at Moderate', () {
      // retroOrbitalPain(2) + severeJointMusclePain(2) + severeHeadache(2)
      // + skinRashBleeding(3) + abdominalPain(3) = 12 ≥ 10 but no fever → moderate
      final result = SymptomAssessor.assess({
        Symptom.retroOrbitalPain,
        Symptom.severeJointMusclePain,
        Symptom.severeHeadache,
        Symptom.skinRashBleeding,
        Symptom.abdominalPain,
      });
      expect(result.level, RiskLevel.moderate);
    });

    test('high score with fever → High', () {
      // highFever(3) + skinRashBleeding(3) + vomitingNausea(3) + retroOrbitalPain(2) = 11
      final result = SymptomAssessor.assess({
        Symptom.highFever,
        Symptom.skinRashBleeding,
        Symptom.vomitingNausea,
        Symptom.retroOrbitalPain,
      });
      expect(result.level, RiskLevel.high);
      expect(result.total, greaterThanOrEqualTo(10));
    });

    test('aegypti vector bonus adds +2', () {
      final without = SymptomAssessor.assess({Symptom.highFever});
      final with_ = SymptomAssessor.assess({
        Symptom.highFever,
      }, vector: VectorSpecies.aegypti);
      expect(with_.total, without.total + 2);
      expect(with_.vectorBonus, 2);
    });

    test('albopictus vector bonus adds +2', () {
      final without = SymptomAssessor.assess({Symptom.highFever});
      final with_ = SymptomAssessor.assess({
        Symptom.highFever,
      }, vector: VectorSpecies.albopictus);
      expect(with_.total, without.total + 2);
      expect(with_.vectorBonus, 2);
    });

    test('self-reported dengueVector bite bonus adds +2', () {
      final without = SymptomAssessor.assess({Symptom.highFever});
      final with_ = SymptomAssessor.assess({
        Symptom.highFever,
      }, vector: VectorSpecies.dengueVector);
      expect(with_.total, without.total + 2);
      expect(with_.vectorBonus, 2);
    });

    test('vector bonus is NOT applied when no symptoms selected', () {
      for (final vector in VectorSpecies.values) {
        final result = SymptomAssessor.assess(<Symptom>{}, vector: vector);
        expect(result.vectorBonus, 0);
        expect(result.total, 0);
      }
    });

    test('Case C (fever + headache + eye pain) works for both aegypti and albopictus', () {
      final symptoms = {
        Symptom.highFever,
        Symptom.severeHeadache,
        Symptom.retroOrbitalPain,
      };
      for (final vector in [
        VectorSpecies.aegypti,
        VectorSpecies.albopictus,
        VectorSpecies.dengueVector,
      ]) {
        final result = SymptomAssessor.assess(symptoms, vector: vector);
        expect(result.symptomScore, 7);
        expect(result.vectorBonus, 2);
        expect(result.total, 9);
        expect(result.level, RiskLevel.moderate);
      }
    });

    test('Case F (all 8 symptoms) reaches max 23 (10.0/10) for both aegypti and albopictus', () {
      final allSymptoms = Symptom.values.toSet();
      for (final vector in [
        VectorSpecies.aegypti,
        VectorSpecies.albopictus,
        VectorSpecies.dengueVector,
      ]) {
        final result = SymptomAssessor.assess(allSymptoms, vector: vector);
        expect(result.symptomScore, 21);
        expect(result.vectorBonus, 2);
        expect(result.total, 23);
        expect(result.normalized, 10.0);
        expect(result.level, RiskLevel.high);
      }
    });

    test('topContributors is sorted by weight descending', () {
      final result = SymptomAssessor.assess({
        Symptom.highFever, // weight 3
        Symptom.retroOrbitalPain, // weight 2
        Symptom.skinRashBleeding, // weight 3
      });
      expect(result.topContributors.length, lessThanOrEqualTo(2));
      // Both highFever and skinRashBleeding have weight 3 → they should be first
      expect(result.topContributors.first.weight, 3);
    });

    test('scoring bands: 0-4 low, 5-9 moderate, 10+ high (with fever)', () {
      // Score 3 → low (highFever=3)
      final low = SymptomAssessor.assess({Symptom.highFever});
      expect(low.level, RiskLevel.low);
      expect(low.symptomScore, 3);

      // Score 5 → moderate (highFever=3 + retroOrbitalPain=2)
      final mod = SymptomAssessor.assess({
        Symptom.highFever,
        Symptom.retroOrbitalPain,
      });
      expect(mod.level, RiskLevel.moderate);
      expect(mod.total, 5);

      // Score 11 with fever → high (highFever=3 + skinRashBleeding=3 +
      //   vomitingNausea=3 + retroOrbitalPain=2)
      final high = SymptomAssessor.assess({
        Symptom.highFever,
        Symptom.skinRashBleeding,
        Symptom.vomitingNausea,
        Symptom.retroOrbitalPain,
      });
      expect(high.level, RiskLevel.high);
      expect(high.total, 11);
    });
  });

  group('VectorSpecies.fromLabel', () {
    test('parses Aedes aegypti label', () {
      expect(VectorSpecies.fromLabel('Aedes aegypti'), VectorSpecies.aegypti);
    });

    test('parses Aedes albopictus label', () {
      expect(
        VectorSpecies.fromLabel('Aedes albopictus'),
        VectorSpecies.albopictus,
      );
    });

    test('returns null for unknown label', () {
      expect(VectorSpecies.fromLabel('Culex'), isNull);
    });

    test('returns null for null label', () {
      expect(VectorSpecies.fromLabel(null), isNull);
    });
  });

  group('Table-driven specification cases', () {
    final cases = <(String, Set<Symptom>, VectorSpecies?, RiskLevel)>[
      ('no symptoms + aegypti', {}, VectorSpecies.aegypti, RiskLevel.low),
      (
        'two low-weight symptoms under threshold',
        {Symptom.severeHeadache, Symptom.retroOrbitalPain},
        null,
        RiskLevel.low,
      ),
      (
        'fever + retroOrbitalPain → moderate',
        {Symptom.highFever, Symptom.retroOrbitalPain},
        null,
        RiskLevel.moderate,
      ),
      (
        'fever + 3 merged symptoms → high',
        {
          Symptom.highFever,
          Symptom.skinRashBleeding,
          Symptom.vomitingNausea,
          Symptom.retroOrbitalPain,
        },
        null,
        RiskLevel.high,
      ),
      (
        'no fever, high score → capped at moderate',
        {
          Symptom.skinRashBleeding,
          Symptom.severeHeadache,
          Symptom.retroOrbitalPain,
          Symptom.severeJointMusclePain,
          Symptom.abdominalPain,
        },
        null,
        RiskLevel.moderate,
      ),
      (
        'skinRashBleeding + albopictus (3 + 2 = 5 -> moderate)',
        {Symptom.skinRashBleeding},
        VectorSpecies.albopictus,
        RiskLevel.moderate,
      ),
      ('boundary 3 -> low', {Symptom.highFever}, null, RiskLevel.low),
      (
        'boundary 5 -> moderate',
        {Symptom.highFever, Symptom.retroOrbitalPain},
        null,
        RiskLevel.moderate,
      ),
    ];

    for (final c in cases) {
      test(c.$1, () {
        expect(SymptomAssessor.assess(c.$2, vector: c.$3).level, c.$4);
      });
    }
  });
}
