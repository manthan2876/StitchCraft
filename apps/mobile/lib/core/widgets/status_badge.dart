import 'package:material_ui/material_ui.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';

/// Status badge enforcing the build document rule:
/// "Colour never carries meaning alone: every status also has a word and an icon."
class StatusBadge extends StatelessWidget {
  final String status;
  final bool isLate;

  const StatusBadge({
    super.key,
    required this.status,
    this.isLate = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final normalized = status.toLowerCase();

    final Color color;
    final IconData icon;
    final String label;

    if (isLate && normalized != 'delivered' && normalized != 'cancelled') {
      color = isDark ? AppColors.darkLate : AppColors.late;
      icon = Icons.schedule;
      label = 'Late';
    } else {
      switch (normalized) {
        case 'delivered':
          color = isDark ? AppColors.darkDone : AppColors.done;
          icon = Icons.check_circle_outline;
          label = 'Delivered';
          break;
        case 'ready':
          color = isDark ? AppColors.darkDone : AppColors.done;
          icon = Icons.task_alt;
          label = 'Ready';
          break;
        case 'stitching':
          color = isDark ? AppColors.darkPending : AppColors.pending;
          icon = Icons.content_cut;
          label = 'Stitching';
          break;
        case 'cancelled':
          color = isDark ? AppColors.darkMutedText : AppColors.mutedText;
          icon = Icons.cancel_outlined;
          label = 'Cancelled';
          break;
        default:
          color = isDark ? AppColors.darkPending : AppColors.pending;
          icon = Icons.hourglass_bottom;
          label = 'Pending';
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppTypography.style(
              size: 14,
              weight: FontWeight.w600,
            ).copyWith(color: color),
          ),
        ],
      ),
    );
  }
}
