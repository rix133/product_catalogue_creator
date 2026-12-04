import 'package:material_ui/material_ui.dart';

import '../models/collectible_risk.dart';

class RiskBanner extends StatelessWidget {
  const RiskBanner({
    super.key,
    required this.assessment,
    this.onInspectPhysicalCopy,
  });

  final CollectibleRiskAssessment assessment;
  final VoidCallback? onInspectPhysicalCopy;

  @override
  Widget build(BuildContext context) {
    final palette = _RiskPalette.forLevel(assessment.level);
    final details = [assessment.guidance, ...assessment.reasons];
    final semanticsLabel = [
      assessment.level.displayLabel,
      ...details,
    ].join('. ');

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: palette.background,
        border: Border.all(color: palette.foreground, width: 2),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            liveRegion: assessment.requiresPhysicalInspection,
            label: semanticsLabel,
            child: ExcludeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(palette.icon, size: 32, color: palette.foreground),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          assessment.level.displayLabel,
                          style: TextStyle(
                            color: palette.foreground,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          assessment.guidance,
                          style: TextStyle(
                            color: palette.foreground,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                        if (assessment.reasons.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          for (final reason in assessment.reasons)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '• $reason',
                                style: TextStyle(
                                  color: palette.foreground,
                                  fontSize: 18,
                                  height: 1.35,
                                ),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (onInspectPhysicalCopy != null) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: palette.foreground,
                  foregroundColor: palette.background,
                  minimumSize: const Size(0, 52),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  textStyle: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: onInspectPhysicalCopy,
                icon: const Icon(Icons.menu_book_rounded),
                label: const Text('Inspect physical copy'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RiskPalette {
  const _RiskPalette(this.background, this.foreground, this.icon);

  final Color background;
  final Color foreground;
  final IconData icon;

  factory _RiskPalette.forLevel(CollectibleRiskLevel level) => switch (level) {
    CollectibleRiskLevel.normal => const _RiskPalette(
      Color(0xFFE7F5EA),
      Color(0xFF174D27),
      Icons.check_circle_outline_rounded,
    ),
    CollectibleRiskLevel.check => const _RiskPalette(
      Color(0xFFFFF3CD),
      Color(0xFF533F00),
      Icons.fact_check_outlined,
    ),
    CollectibleRiskLevel.review => const _RiskPalette(
      Color(0xFFFFE8CC),
      Color(0xFF643100),
      Icons.find_in_page_outlined,
    ),
    CollectibleRiskLevel.high => const _RiskPalette(
      Color(0xFFFFE3E3),
      Color(0xFF781B1B),
      Icons.warning_amber_rounded,
    ),
  };
}
