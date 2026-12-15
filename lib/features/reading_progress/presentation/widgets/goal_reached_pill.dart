import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// The quiet acknowledgement shown when today's goal is reached.
class GoalReachedPill extends StatelessWidget {
  const GoalReachedPill({super.key});

  static const message = 'أتممتَ وِردَ اليوم، تقبّل الله منك';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface.withValues(alpha: 0.96),
      elevation: 3,
      shape: StadiumBorder(
        side: BorderSide(color: AppColors.gold.withValues(alpha: 0.6)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.auto_awesome, size: 18, color: AppColors.gold),
            const SizedBox(width: 8),
            Text(
              message,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: scheme.primary),
            ),
          ],
        ),
      ),
    );
  }
}
