import 'package:material_ui/material_ui.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';

enum SyncIndicatorState {
  savedLocally,
  pendingSync,
  syncing,
  synced,
  failed,
  conflict,
}

class SyncIndicator extends StatelessWidget {
  final SyncIndicatorState state;
  final String label;
  final String? timestamp;

  const SyncIndicator({
    super.key,
    required this.state,
    required this.label,
    this.timestamp,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final doneColor = isDark ? AppColors.darkDone : AppColors.done;
    final pendingColor = isDark ? AppColors.darkPending : AppColors.pending;
    final lateColor = isDark ? AppColors.darkLate : AppColors.late;

    final (icon, markerColor) = switch (state) {
      SyncIndicatorState.savedLocally => (
        Icons.phone_android_outlined,
        pendingColor,
      ),
      SyncIndicatorState.pendingSync => (
        Icons.cloud_upload_outlined,
        pendingColor,
      ),
      SyncIndicatorState.syncing => (
        Icons.sync,
        theme.colorScheme.onSurfaceVariant,
      ),
      SyncIndicatorState.synced => (Icons.cloud_done_outlined, doneColor),
      SyncIndicatorState.failed => (Icons.cloud_off_outlined, lateColor),
      SyncIndicatorState.conflict => (Icons.warning_amber_rounded, lateColor),
    };
    final semanticLabel = timestamp == null || timestamp!.isEmpty
        ? label
        : '$label, $timestamp';

    return Semantics(
      container: true,
      label: semanticLabel,
      child: ExcludeSemantics(
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.small,
          runSpacing: AppSpacing.xSmall,
          children: [
            Icon(icon, size: AppSizes.iconSmall, color: markerColor),
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
            if (timestamp != null && timestamp!.isNotEmpty)
              Text(timestamp!, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}
