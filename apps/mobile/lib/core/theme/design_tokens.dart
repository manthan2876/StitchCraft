import 'package:material_ui/material_ui.dart';

abstract final class AppColors {
  static const action = Color(0xFF2B3A67);
  static const darkAction = Color(0xFFA9B6DD);
  static const paper = Color(0xFFF6F2EA);
  static const ticket = Color(0xFFFFFFFF);
  static const hairline = Color(0xFFE2DBCD);
  static const ink = Color(0xFF1F1B16);
  static const late = Color(0xFFB3372B);
  static const done = Color(0xFF2F6B4F);
  static const pending = Color(0xFFA8741A);

  static const darkBackground = Color(0xFF1C1A17);
  static const darkTicket = Color(0xFF27241F);
  static const darkHairline = Color(0xFF4A443A);
  static const darkText = Color(0xFFF6F2EA);
  static const darkMutedText = Color(0xFFC2B9A8);
  static const darkDone = Color(0xFF7FD1A8);
  static const darkPending = Color(0xFFE8B85C);
  static const darkLate = Color(0xFFF28B82);
  static const mutedText = Color(0xFF5C625F);
}

abstract final class AppSpacing {
  static const double xSmall = 4;
  static const double small = 8;
  static const double medium = 16;
  static const double large = 24;
}

abstract final class AppSizes {
  static const double minTouchTarget = 48;
  static const double primaryButtonHeight = 56;
  static const double iconSmall = 16;
  static const double iconMedium = 24;
  static const double iconLarge = 48;
}

abstract final class AppRadii {
  static const double control = 8;
  static const double card = 12;
  static const double pill = 999;
}

abstract final class AppMotion {
  static const Duration buttonPress = Duration(milliseconds: 120);
  static const Duration stateChange = Duration(milliseconds: 180);
  static const Duration pageTransition = Duration(milliseconds: 200);
  static const Curve easeOut = Curves.easeOutCubic;
}

abstract final class AppTypography {
  static const String latinFamily = 'Inter';
  static const List<String> scriptFallbacks = [
    'NotoSansGujarati',
    'NotoSansDevanagari',
  ];
  static const double displayLargeSize = 30;
  static const double displayMediumSize = 26;
  static const double headlineLargeSize = 22;
  static const double headlineMediumSize = 21;
  static const double titleLargeSize = 20;
  static const double titleMediumSize = 18;
  static const double titleSmallSize = 16;
  static const double bodyLargeSize = 16;
  static const double bodyMediumSize = 16;
  static const double bodySmallSize = 14;
  static const double labelLargeSize = 16;
  static const double labelMediumSize = 14;
  static const double labelSmallSize = 12;

  static TextStyle style({
    required double size,
    required FontWeight weight,
    double? height,
  }) {
    return TextStyle(
      fontFamily: latinFamily,
      fontFamilyFallback: scriptFallbacks,
      fontSize: size,
      fontWeight: weight,
      height: height,
    );
  }

  static final TextStyle financialFigures = style(
    size: 16,
    weight: FontWeight.w600,
  ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
}
