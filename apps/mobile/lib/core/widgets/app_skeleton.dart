import 'package:material_ui/material_ui.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';

class AppSkeleton extends StatelessWidget {
  final double? width;
  final double height;
  final bool isCard;

  const AppSkeleton({
    super.key,
    this.width,
    required this.height,
    this.isCard = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      hidden: true,
      child: ExcludeSemantics(
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: theme.colorScheme.outline.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(
              isCard ? AppRadii.card : AppRadii.control,
            ),
          ),
        ),
      ),
    );
  }
}
