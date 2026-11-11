import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:DengueLens/l10n/app_localizations.dart';
import 'package:DengueLens/services/symptom_assessor.dart';
import 'package:DengueLens/Screens/symptom_result_screen.dart';

Widget _buildTestApp(
  RiskAssessment assessment, {
  Locale locale = const Locale('en'),
}) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    locale: locale,
    supportedLocales: const [Locale('en'), Locale('tl')],
    home: SymptomResultScreen(assessment: assessment),
  );
}

void main() {
  testWidgets(
    'renders no-symptoms state with informational card and without risk badge',
    (tester) async {
      final assessment = SymptomAssessor.assess(<Symptom>{});
      await tester.pumpWidget(_buildTestApp(assessment));
      await tester.pumpAndSettle();

      // No risk badge shown when there are no symptoms
      expect(find.text('LOW RISK'), findsNothing);
      expect(find.text('MODERATE RISK'), findsNothing);
      expect(find.text('HIGH RISK'), findsNothing);
      // No-symptoms summary message is shown
      expect(find.textContaining('You reported no symptoms'), findsWidgets);
      // Score ring hidden when no symptoms
      expect(find.text('/ 10'), findsNothing);
    },
  );

  testWidgets(
    'renders low risk state with badge and score ring when a single symptom is reported',
    (tester) async {
      // severeHeadache has weight 2, total=2, which is < 5 → Low
      final assessment = SymptomAssessor.assess({Symptom.severeHeadache});
      await tester.pumpWidget(_buildTestApp(assessment));
      await tester.pumpAndSettle();

      expect(find.text('LOW RISK'), findsOneWidget);
      expect(find.text('/ 10'), findsOneWidget);
    },
  );

  testWidgets('renders moderate state with score ring', (tester) async {
    // highFever(3) + retroOrbitalPain(2) = 5 → Moderate
    final assessment = SymptomAssessor.assess({
      Symptom.highFever,
      Symptom.retroOrbitalPain,
    });
    await tester.pumpWidget(_buildTestApp(assessment));
    await tester.pumpAndSettle();

    expect(find.text('MODERATE RISK'), findsOneWidget);
    expect(find.text('/ 10'), findsOneWidget);
  });

  testWidgets('renders high risk state with score ring', (tester) async {
    // highFever(3) + skinRashBleeding(3) + vomitingNausea(3) +
    // retroOrbitalPain(2) = 11 → High (has fever)
    final assessment = SymptomAssessor.assess({
      Symptom.highFever,
      Symptom.skinRashBleeding,
      Symptom.vomitingNausea,
      Symptom.retroOrbitalPain,
    });
    await tester.pumpWidget(_buildTestApp(assessment));
    await tester.pumpAndSettle();

    expect(find.text('HIGH RISK'), findsOneWidget);
    expect(find.text('/ 10'), findsOneWidget);
  });

  testWidgets('renders care tips using the selected locale', (tester) async {
    final assessment = SymptomAssessor.assess({
      Symptom.highFever,
      Symptom.skinRashBleeding,
      Symptom.vomitingNausea,
      Symptom.retroOrbitalPain,
    });
    final loc = await AppLocalizations.delegate.load(const Locale('tl'));

    await tester.pumpWidget(
      _buildTestApp(assessment, locale: const Locale('tl')),
    );
    await tester.pumpAndSettle();

    expect(find.text(loc.careTipMedicalTitle), findsOneWidget);
    expect(find.text(loc.careTipAvoidNsaidsTitle), findsOneWidget);
  });
}
