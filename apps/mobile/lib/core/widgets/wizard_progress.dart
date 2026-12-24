import 'package:flutter/material.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';

class WizardProgress extends StatelessWidget implements PreferredSizeWidget {
  final int currentStep;
  final int totalSteps;

  const WizardProgress({
    super.key,
    required this.currentStep,
    this.totalSteps = 5,
  });

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeColor = theme.colorScheme.primary;
    final trackColor = theme.colorScheme.outline;

    return Semantics(
      label: 'Step $currentStep of $totalSteps',
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.medium,
          vertical: AppSpacing.small,
        ),
        child: Row(
          children: List.generate(totalSteps, (index) {
            final step = index + 1;
            final isActive = step == currentStep;
            final isCompleted = step < currentStep;
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  right: index == totalSteps - 1 ? 0 : AppSpacing.xSmall,
                ),
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: isActive || isCompleted ? activeColor : trackColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}
