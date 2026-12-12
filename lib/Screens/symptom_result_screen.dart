import 'package:DengueLens/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import '../services/symptom_assessor.dart';

/// Displays the weighted risk assessment result from [SymptomAssessor].
///
/// Two render states:
///   1. No symptoms -- calm informational card.
///   2. Normal result -- Low / Moderate / High with care tips.
class SymptomResultScreen extends StatelessWidget {
  final RiskAssessment assessment;

  /// Original mosquito label string (used for display only).
  final String? mosquitoType;

  /// True when the user self-reported a dengue vector bite on the Risk
  /// Assessment screen without coming from a mosquito scan.
  final bool isSelfReportedBite;

  const SymptomResultScreen({
    super.key,
    required this.assessment,
    this.mosquitoType,
    this.isSelfReportedBite = false,
  });

  // ── Colours ────────────────────────────────────────────────────────────────
  static const Color _green = Color(0xFF2ECC71);
  static const Color _orange = Color(0xFFF39C12);
  static const Color _deepOrange = Color(0xFFE67E22);

  Color get _levelColor {
    switch (assessment.level) {
      case RiskLevel.low:
        return _green;
      case RiskLevel.moderate:
        return _orange;
      case RiskLevel.high:
        return _deepOrange;
    }
  }

  String _levelLabel(AppLocalizations loc) {
    switch (assessment.level) {
      case RiskLevel.low:
        return loc.riskLevelLow;
      case RiskLevel.moderate:
        return loc.riskLevelModerate;
      case RiskLevel.high:
        return loc.riskLevelHigh;
    }
  }

  String _summaryText(AppLocalizations loc) {
    if (assessment.noSymptoms) return loc.riskSummaryNoSymptoms;
    switch (assessment.level) {
      case RiskLevel.low:
        return loc.riskSummaryLow;
      case RiskLevel.moderate:
        return loc.riskSummaryModerate;
      case RiskLevel.high:
        return loc.riskSummaryHigh;
    }
  }

  List<_CareTip> _careTips(AppLocalizations loc, RiskLevel level) {
    switch (level) {
      case RiskLevel.low:
        return [
          _CareTip(
            title: loc.careTipMonitorTitle,
            subtitle: loc.careTipMonitorSubtitle,
            icon: Icons.visibility_outlined,
          ),
          _CareTip(
            title: loc.careTipProtectionTitle,
            subtitle: loc.careTipProtectionSubtitle,
            icon: Icons.shield_outlined,
          ),
        ];
      case RiskLevel.moderate:
        return [
          _CareTip(
            title: loc.careTipRestTitle,
            subtitle: loc.careTipRestSubtitle,
            icon: Icons.hotel_outlined,
          ),
          _CareTip(
            title: loc.careTipHydrateTitle,
            subtitle: loc.careTipHydrateSubtitle,
            icon: Icons.local_drink_outlined,
          ),
          _CareTip(
            title: loc.careTipMonitorTitle,
            subtitle: loc.careTipMonitorSubtitle,
            icon: Icons.visibility_outlined,
          ),
        ];
      case RiskLevel.high:
        return [
          _CareTip(
            title: loc.careTipMedicalTitle,
            subtitle: loc.careTipMedicalSubtitle,
            icon: Icons.local_hospital_outlined,
          ),
          _CareTip(
            title: loc.careTipBloodTestTitle,
            subtitle: loc.careTipBloodTestSubtitle,
            icon: Icons.science_outlined,
          ),
          _CareTip(
            title: loc.careTipAvoidNsaidsTitle,
            subtitle: loc.careTipAvoidNsaidsSubtitle,
            icon: Icons.dangerous_outlined,
          ),
        ];
    }
  }

  // ── Why this result contributor line ────────────────────────────────────

  String _contributorLine(AppLocalizations loc) {
    if (assessment.noSymptoms) return '';
    if (assessment.topContributors.isEmpty) return '';

    final names = assessment.topContributors
        .map((s) {
          switch (s) {
            case Symptom.highFever:
              return loc.symptomHighFever;
            case Symptom.retroOrbitalPain:
              return loc.symptomEyePain;
            case Symptom.severeJointMusclePain:
              return loc.symptomJointPain;
            case Symptom.severeHeadache:
              return loc.symptomSevereHeadache;
            case Symptom.skinRashBleeding:
              return loc.symptomSkinRash;
            case Symptom.vomitingNausea:
              return loc.symptomNausea;
            case Symptom.fatigueLethargic:
              return loc.symptomFatigue;
            case Symptom.abdominalPain:
              return loc.symptomAbdominalPain;
          }
        })
        .where((s) => s.isNotEmpty)
        .toList();

    if (names.isEmpty) return '';
    return loc.whyResultContributors(names.join(loc.andConnector));
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        automaticallyImplyLeading: false,
        title: Text(
          loc.riskAssessment,
          style: const TextStyle(
            color: Colors.black87,
            fontWeight: FontWeight.w600,
            fontSize: 18,
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            children: [
              // ── Medical disclaimer ──────────────────────────────────────
              Container(
                margin: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.amber.shade200),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      color: Colors.amber.shade800,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        loc.medicalDisclaimerText,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.amber.shade900,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // ── Score ring (normalized 0–10) ───────────────────────────
              if (!assessment.noSymptoms) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: 200,
                  height: 200,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 200,
                        height: 200,
                        child: CircularProgressIndicator(
                          value: assessment.normalized / 10.0,
                          strokeWidth: 5,
                          strokeCap: StrokeCap.round,
                          backgroundColor: _levelColor.withValues(alpha: 0.18),
                          color: _levelColor,
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            loc.score,
                            style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 1.2,
                              color: Colors.grey.shade500,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            assessment.normalized.toStringAsFixed(1),
                            style: TextStyle(
                              fontSize: 52,
                              fontWeight: FontWeight.bold,
                              color: _levelColor,
                              height: 1,
                            ),
                          ),
                          Text(
                            '/ 10',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey.shade500,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ] else
                const SizedBox(height: 24),

              // ── No-symptoms message ─────────────────────────────────────
              if (assessment.noSymptoms)
                Container(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: _green.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _green.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_outline, color: _green, size: 28),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          loc.riskSummaryNoSymptoms,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.5,
                            color: Colors.grey.shade800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // ── Risk badge ──────────────────────────────────────────────
              if (!assessment.noSymptoms) ...[
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: _levelColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _levelColor,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        loc.riskLevelBadge(_levelLabel(loc).toUpperCase()),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: _levelColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // ── Vector bonus note ───────────────────────────────────────
              if (assessment.vectorBonus > 0 && !assessment.noSymptoms) ...[
                const SizedBox(height: 10),
                Text(
                  isSelfReportedBite
                      ? loc.reportedVectorBiteBonusNote(assessment.vectorBonus)
                      : loc.vectorBonusNote(
                          mosquitoType ?? loc.dengueVectorLabel,
                          assessment.vectorBonus,
                        ),
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade500,
                    fontStyle: FontStyle.italic,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],

              // ── Contributor line (why this result) ─────────────────────
              if (!assessment.noSymptoms) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    _contributorLine(loc),
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey.shade600,
                      height: 1.4,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],

              const SizedBox(height: 36),

              // ── Home care tips ──────────────────────────────────────────
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            loc.homeCareProtocol,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.grey.shade900,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: _levelColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            loc.recommended,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                              color: _levelColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _CareTipsGrid(
                      tips: _careTips(loc, assessment.level),
                      accent: _levelColor,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              // ── Assessment summary text ─────────────────────────────────
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      loc.assessmentSummary,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Colors.grey.shade500,
                        letterSpacing: 1,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _summaryText(loc),
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.65,
                        color: Colors.grey.shade700,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 36),

              // ── Back to home ────────────────────────────────────────────
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: () =>
                        Navigator.of(context).popUntil((r) => r.isFirst),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _green,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.arrow_forward, size: 22),
                        const SizedBox(width: 8),
                        Text(
                          loc.continue_btn,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () =>
                    Navigator.of(context).popUntil((r) => r.isFirst),
                child: Text(
                  loc.backToHome,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: Colors.grey.shade600,
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Care tips grid
// ─────────────────────────────────────────────────────────────────────────────

class _CareTip {
  final String title;
  final String subtitle;
  final IconData icon;

  const _CareTip({
    required this.title,
    required this.subtitle,
    required this.icon,
  });
}

class _CareTipsGrid extends StatelessWidget {
  final List<_CareTip> tips;
  final Color accent;

  const _CareTipsGrid({required this.tips, required this.accent});

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: tips.length == 1 ? 1 : 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        mainAxisExtent: tips.length == 1 ? 124 : 132,
      ),
      itemCount: tips.length,
      itemBuilder: (context, index) {
        final tip = tips[index];
        return Material(
          color: Colors.white,
          elevation: 1.5,
          shadowColor: Colors.black26,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: 0.14),
                  ),
                  child: Icon(tip.icon, size: 22, color: accent),
                ),
                const SizedBox(height: 10),
                Text(
                  tip.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey.shade900,
                  ),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: Text(
                    tip.subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: Colors.grey.shade600,
                    ),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
