import 'package:material_ui/material_ui.dart';
import 'package:stitchcraft/core/theme/design_tokens.dart';

class AppTheme {
  static const Color actionIndigo = AppColors.action;
  static const Color darkActionIndigo = AppColors.darkAction;
  static const Color paper = AppColors.paper;
  static const Color ticket = AppColors.ticket;
  static const Color hairline = AppColors.hairline;
  static const Color ink = AppColors.ink;
  static const Color late = AppColors.late;
  static const Color done = AppColors.done;
  static const Color pendingStatus = AppColors.pending;
  static const Color darkBackground = AppColors.darkBackground;
  static const Color darkTicket = AppColors.darkTicket;
  static const Color darkHairline = AppColors.darkHairline;
  static const Color darkText = AppColors.darkText;
  static const Color darkMutedText = AppColors.darkMutedText;
  static const Color mutedText = AppColors.mutedText;

  static const Color brandPurple = actionIndigo;
  static const Color darkCard = darkTicket;
  static const Color darkBg = darkBackground;
  static const Color trustGreen = done;
  static const Color safetyOrange = pendingStatus;
  static const Color warmAmber = pendingStatus;
  static const Color alertRed = late;
  static const Color softWhite = ticket;
  static const Color darkEarth = darkText;
  static const Color cream = darkTicket;
  static const Color deepBronze = ink;
  static const Color bronzeTint = darkMutedText;
  static const Color navyBlue = ink;
  static const Color marigold = pendingStatus;
  static const Color emerald = done;
  static const Color brickRed = late;
  static const Color lightGrey = hairline;
  static const Color darkGrey = mutedText;
  static const Color primaryAction = actionIndigo;
  static const Color success = done;
  static const Color warning = pendingStatus;
  static const Color danger = late;
  static const Color pending = pendingStatus;
  static const Color disabledColor = hairline;

  static const double minTouchTarget = AppSizes.minTouchTarget;
  static const double primaryButtonHeight = AppSizes.primaryButtonHeight;
  static const double standardPadding = AppSpacing.medium;
  static const double cardBorderRadius = AppRadii.card;
  static const double controlBorderRadius = AppRadii.control;

  static TextStyle get buttonText => AppTypography.style(
    size: AppTypography.labelLargeSize,
    weight: FontWeight.w600,
  );

  static final TextTheme lightTextTheme = _textTheme(
    AppColors.ink,
    AppColors.mutedText,
  );
  static final TextTheme darkTextTheme = _textTheme(
    AppColors.darkText,
    AppColors.darkMutedText,
  );

  static TextTheme _textTheme(Color text, Color muted) {
    return TextTheme(
          displayLarge: AppTypography.style(
            size: AppTypography.displayLargeSize,
            weight: FontWeight.w600,
          ),
          displayMedium: AppTypography.style(
            size: AppTypography.displayMediumSize,
            weight: FontWeight.w600,
          ),
          headlineLarge: AppTypography.style(
            size: AppTypography.headlineLargeSize,
            weight: FontWeight.w600,
          ),
          headlineMedium: AppTypography.style(
            size: AppTypography.headlineMediumSize,
            weight: FontWeight.w600,
          ),
          titleLarge: AppTypography.style(
            size: AppTypography.titleLargeSize,
            weight: FontWeight.w600,
          ),
          titleMedium: AppTypography.style(
            size: AppTypography.titleMediumSize,
            weight: FontWeight.w500,
          ),
          titleSmall: AppTypography.style(
            size: AppTypography.titleSmallSize,
            weight: FontWeight.w500,
          ),
          bodyLarge: AppTypography.style(
            size: AppTypography.bodyLargeSize,
            weight: FontWeight.w400,
            height: 1.5,
          ),
          bodyMedium: AppTypography.style(
            size: AppTypography.bodyMediumSize,
            weight: FontWeight.w400,
            height: 1.45,
          ),
          bodySmall: AppTypography.style(
            size: AppTypography.bodySmallSize,
            weight: FontWeight.w400,
            height: 1.4,
          ),
          labelLarge: AppTypography.style(
            size: AppTypography.labelLargeSize,
            weight: FontWeight.w500,
          ),
          labelMedium: AppTypography.style(
            size: AppTypography.labelMediumSize,
            weight: FontWeight.w500,
          ),
          labelSmall: AppTypography.style(
            size: AppTypography.labelSmallSize,
            weight: FontWeight.w500,
          ),
        )
        .apply(bodyColor: text, displayColor: text)
        .copyWith(
          bodySmall: AppTypography.style(
            size: AppTypography.bodySmallSize,
            weight: FontWeight.w400,
            height: 1.4,
          ).copyWith(color: muted),
          labelSmall: AppTypography.style(
            size: AppTypography.labelSmallSize,
            weight: FontWeight.w500,
          ).copyWith(color: muted),
        );
  }

  static ThemeData get masterjiTheme => darkTheme;

  static ThemeData get darkTheme => _buildTheme(
    brightness: Brightness.dark,
    background: AppColors.darkBackground,
    surface: AppColors.darkTicket,
    text: AppColors.darkText,
    muted: AppColors.darkMutedText,
    border: AppColors.darkHairline,
    textTheme: darkTextTheme,
  );

  static ThemeData get lightTheme => _buildTheme(
    brightness: Brightness.light,
    background: AppColors.paper,
    surface: AppColors.ticket,
    text: AppColors.ink,
    muted: AppColors.mutedText,
    border: AppColors.hairline,
    textTheme: lightTextTheme,
  );

  static ThemeData _buildTheme({
    required Brightness brightness,
    required Color background,
    required Color surface,
    required Color text,
    required Color muted,
    required Color border,
    required TextTheme textTheme,
  }) {
    final isLight = brightness == Brightness.light;
    final primary = isLight ? AppColors.action : AppColors.darkAction;
    final onPrimary = isLight ? Colors.white : AppColors.darkOnAction;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: onPrimary,
      secondary: text,
      onSecondary: isLight ? Colors.white : AppColors.ink,
      error: isLight ? AppColors.late : AppColors.darkLate,
      onError: isLight ? Colors.white : AppColors.darkBackground,
      surface: surface,
      onSurface: text,
      onSurfaceVariant: muted,
      outline: border,
      outlineVariant: border,
      shadow: Colors.transparent,
      scrim: Colors.black54,
      inverseSurface: text,
      onInverseSurface: isLight ? Colors.white : AppColors.ink,
      inversePrimary: AppColors.action,
      surfaceTint: Colors.transparent,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      primaryColor: primary,
      textTheme: textTheme,
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: BorderSide(color: border, width: 1),
        ),
        margin: const EdgeInsets.symmetric(
          vertical: AppSpacing.small,
          horizontal: AppSpacing.medium,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        foregroundColor: text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge?.copyWith(color: text),
        iconTheme: IconThemeData(color: text, size: 24),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.medium,
          vertical: AppSpacing.small,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          borderSide: BorderSide(color: primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          borderSide: const BorderSide(color: AppColors.late),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
          borderSide: const BorderSide(color: AppColors.late, width: 2),
        ),
        labelStyle: TextStyle(color: muted),
        hintStyle: TextStyle(color: muted),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          disabledBackgroundColor: border,
          disabledForegroundColor: muted,
          elevation: 0,
          minimumSize: const Size(minTouchTarget, minTouchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.medium,
            vertical: AppSpacing.small,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          textStyle: AppTypography.style(
            size: AppTypography.labelLargeSize,
            weight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          minimumSize: const Size(minTouchTarget, minTouchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.medium,
            vertical: AppSpacing.small,
          ),
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          textStyle: AppTypography.style(
            size: AppTypography.labelLargeSize,
            weight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          minimumSize: const Size(minTouchTarget, minTouchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.small,
            vertical: AppSpacing.small,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
          textStyle: AppTypography.style(
            size: AppTypography.labelLargeSize,
            weight: FontWeight.w500,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: text,
          minimumSize: const Size(minTouchTarget, minTouchTarget),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.card),
          side: BorderSide(color: border),
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: muted),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: onPrimary,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.control),
        ),
      ),
    );
  }
}
