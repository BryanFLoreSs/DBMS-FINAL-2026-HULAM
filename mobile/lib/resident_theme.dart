import 'package:flutter/material.dart';

/// HULAM brand green. The logo always uses it, in light and dark mode.
const forest = Color(0xff193e31);

/// Spacing scale on a 4-point grid. Use these instead of raw numbers.
abstract final class HulamSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

/// Corner radius scale.
abstract final class HulamRadius {
  static const sm = 10.0;
  static const md = 16.0;
  static const lg = 20.0;
  static const xl = 28.0;
  static const pill = 999.0;
}

/// Soft ambient shadows for elevated surfaces and floating controls.
abstract final class HulamShadows {
  static List<BoxShadow> card(ColorScheme colors) =>
      colors.brightness == Brightness.light
      ? [
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ]
      : const [];

  static List<BoxShadow> floating(ColorScheme colors) =>
      colors.brightness == Brightness.light
      ? [
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.08),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ]
      : const [];
}

const residentCardRadius = HulamRadius.lg;

/// Motion tokens. Enter with deceleration, exit faster with acceleration.
/// Every animation goes through [HulamMotion.of] so the phone's
/// "remove animations" setting turns motion off.
abstract final class HulamMotion {
  static const quick = Duration(milliseconds: 150);
  static const medium = Duration(milliseconds: 200);
  static const slow = Duration(milliseconds: 300);
  static const smooth = Cubic(0.4, 0.0, 0.2, 1.0);
  static const enter = Cubic(0.32, 0.72, 0.0, 1.0);
  static const exit = Cubic(0.895, 0.03, 0.685, 0.22);
  static const emphasized = Curves.easeOutBack;

  /// [duration], or zero when the user asked for reduced motion.
  static Duration of(BuildContext context, Duration duration) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false
      ? Duration.zero
      : duration;
}

/// The meaning a status chip or message carries. Color is never the only
/// signal: every tone is shown with a label and usually an icon.
enum HulamTone { neutral, success, attention, danger, info }

/// Status colors that Material's [ColorScheme] has no slot for.
@immutable
class HulamStatusColors extends ThemeExtension<HulamStatusColors> {
  const HulamStatusColors({required this.foreground, required this.background});

  final Map<HulamTone, Color> foreground;
  final Map<HulamTone, Color> background;

  static const light = HulamStatusColors(
    foreground: {
      HulamTone.neutral: Color(0xff4e5a52),
      HulamTone.success: Color(0xff1e6b3f),
      HulamTone.attention: Color(0xff7a4206),
      HulamTone.danger: Color(0xff9b2c1e),
      HulamTone.info: Color(0xff1f4e7a),
    },
    background: {
      HulamTone.neutral: Color(0xffecefec),
      HulamTone.success: Color(0xffddf1e3),
      HulamTone.attention: Color(0xfffdebcf),
      HulamTone.danger: Color(0xfffbe4df),
      HulamTone.info: Color(0xffe1ecf7),
    },
  );

  static const dark = HulamStatusColors(
    foreground: {
      HulamTone.neutral: Color(0xffc3cec7),
      HulamTone.success: Color(0xff9fddb4),
      HulamTone.attention: Color(0xfff6c784),
      HulamTone.danger: Color(0xfff4b3a7),
      HulamTone.info: Color(0xffa9cbf0),
    },
    background: {
      HulamTone.neutral: Color(0xff26302b),
      HulamTone.success: Color(0xff173a26),
      HulamTone.attention: Color(0xff3d2a0c),
      HulamTone.danger: Color(0xff4a1c15),
      HulamTone.info: Color(0xff152c44),
    },
  );

  static HulamStatusColors of(BuildContext context) =>
      Theme.of(context).extension<HulamStatusColors>() ?? light;

  @override
  HulamStatusColors copyWith({
    Map<HulamTone, Color>? foreground,
    Map<HulamTone, Color>? background,
  }) => HulamStatusColors(
    foreground: foreground ?? this.foreground,
    background: background ?? this.background,
  );

  @override
  HulamStatusColors lerp(HulamStatusColors? other, double t) {
    if (other == null) return this;
    Map<HulamTone, Color> mix(
      Map<HulamTone, Color> a,
      Map<HulamTone, Color> b,
    ) => {
      for (final tone in HulamTone.values)
        tone: Color.lerp(a[tone], b[tone], t)!,
    };
    return HulamStatusColors(
      foreground: mix(foreground, other.foreground),
      background: mix(background, other.background),
    );
  }
}

const _lightScheme = ColorScheme(
  brightness: Brightness.light,
  primary: forest,
  onPrimary: Colors.white,
  primaryContainer: Color(0xffd6e8dc),
  onPrimaryContainer: Color(0xff0e2a1f),
  secondary: Color(0xff4e6356),
  onSecondary: Colors.white,
  secondaryContainer: Color(0xffe4ece6),
  onSecondaryContainer: Color(0xff18231d),
  tertiary: Color(0xff7a4206),
  onTertiary: Colors.white,
  tertiaryContainer: Color(0xfffdebcf),
  onTertiaryContainer: Color(0xff3d2203),
  error: Color(0xff9b2c1e),
  onError: Colors.white,
  errorContainer: Color(0xfffbe4df),
  onErrorContainer: Color(0xff4a1209),
  surface: Colors.white,
  onSurface: Color(0xff18231d),
  onSurfaceVariant: Color(0xff4e5a52),
  surfaceContainerLowest: Colors.white,
  surfaceContainerLow: Color(0xfff5f7f4),
  surfaceContainer: Color(0xffeff2ee),
  surfaceContainerHigh: Color(0xffe9ede9),
  surfaceContainerHighest: Color(0xffe3e8e4),
  outline: Color(0xff7d8d83),
  outlineVariant: Color(0xffd9e0db),
  inverseSurface: Color(0xff2b3530),
  onInverseSurface: Color(0xffeef3ef),
  inversePrimary: Color(0xff8ccba6),
  shadow: Colors.black,
  scrim: Colors.black,
);

const _darkScheme = ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xff8ccba6),
  onPrimary: Color(0xff06291a),
  primaryContainer: Color(0xff1f3b2e),
  onPrimaryContainer: Color(0xffcfebd9),
  secondary: Color(0xffb3c8ba),
  onSecondary: Color(0xff1d3026),
  secondaryContainer: Color(0xff2a3730),
  onSecondaryContainer: Color(0xffdbe7df),
  tertiary: Color(0xfff6c784),
  onTertiary: Color(0xff3d2a0c),
  tertiaryContainer: Color(0xff3d2a0c),
  onTertiaryContainer: Color(0xfffde3bd),
  error: Color(0xfff4b3a7),
  onError: Color(0xff4a1c15),
  errorContainer: Color(0xff4a1c15),
  onErrorContainer: Color(0xfffbdcd5),
  surface: Color(0xff18211d),
  onSurface: Color(0xffe3eae5),
  onSurfaceVariant: Color(0xffa7b5ac),
  surfaceContainerLowest: Color(0xff0b110e),
  surfaceContainerLow: Color(0xff0f1613),
  surfaceContainer: Color(0xff1c2621),
  surfaceContainerHigh: Color(0xff222d28),
  surfaceContainerHighest: Color(0xff2a3530),
  outline: Color(0xff6e8077),
  outlineVariant: Color(0xff2f3b35),
  inverseSurface: Color(0xffe3eae5),
  onInverseSurface: Color(0xff1c2621),
  inversePrimary: forest,
  shadow: Colors.black,
  scrim: Colors.black,
);

ThemeData residentTheme() => _buildTheme(_lightScheme, HulamStatusColors.light);

ThemeData residentDarkTheme() =>
    _buildTheme(_darkScheme, HulamStatusColors.dark);

ThemeData _buildTheme(ColorScheme colors, HulamStatusColors status) {
  final base = ThemeData(colorScheme: colors, useMaterial3: true);
  final ink = colors.onSurface;
  final canvas = colors.surfaceContainerLow;
  final baseLabel = base.textTheme.labelLarge ?? const TextStyle();
  final controlShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(HulamRadius.md),
  );
  OutlineInputBorder inputBorder(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(HulamRadius.md),
        borderSide: BorderSide(color: color, width: width),
      );
  const buttonSize = Size(64, 48);

  return base.copyWith(
    scaffoldBackgroundColor: canvas,
    extensions: [status],
    textTheme: base.textTheme
        .copyWith(
          displaySmall: (base.textTheme.displaySmall ?? const TextStyle())
              .copyWith(
                fontSize: 25,
                height: 1.18,
                letterSpacing: -0.5,
                fontWeight: FontWeight.w700,
              ),
          headlineMedium: (base.textTheme.headlineMedium ?? const TextStyle())
              .copyWith(
                fontSize: 21,
                height: 1.22,
                letterSpacing: -0.4,
                fontWeight: FontWeight.w700,
              ),
          headlineSmall: (base.textTheme.headlineSmall ?? const TextStyle())
              .copyWith(
                fontSize: 19,
                height: 1.26,
                letterSpacing: -0.3,
                fontWeight: FontWeight.w700,
              ),
          titleLarge: (base.textTheme.titleLarge ?? const TextStyle()).copyWith(
            fontSize: 17,
            height: 1.28,
            letterSpacing: -0.2,
            fontWeight: FontWeight.w700,
          ),
          titleMedium: (base.textTheme.titleMedium ?? const TextStyle())
              .copyWith(
                fontSize: 14.5,
                height: 1.34,
                letterSpacing: -0.1,
                fontWeight: FontWeight.w600,
              ),
          titleSmall: (base.textTheme.titleSmall ?? const TextStyle()).copyWith(
            fontSize: 13.5,
            height: 1.32,
            fontWeight: FontWeight.w600,
          ),
          bodyLarge: (base.textTheme.bodyLarge ?? const TextStyle()).copyWith(
            fontSize: 14,
            height: 1.55,
            fontWeight: FontWeight.w400,
          ),
          bodyMedium: (base.textTheme.bodyMedium ?? const TextStyle()).copyWith(
            fontSize: 13,
            height: 1.5,
            fontWeight: FontWeight.w400,
          ),
          bodySmall: (base.textTheme.bodySmall ?? const TextStyle()).copyWith(
            fontSize: 11.5,
            height: 1.45,
            fontWeight: FontWeight.w400,
          ),
          labelLarge: (base.textTheme.labelLarge ?? const TextStyle()).copyWith(
            fontSize: 13,
            height: 1.25,
            fontWeight: FontWeight.w600,
          ),
          labelMedium: (base.textTheme.labelMedium ?? const TextStyle())
              .copyWith(
                fontSize: 11.5,
                height: 1.25,
                letterSpacing: 0.15,
                fontWeight: FontWeight.w600,
              ),
          labelSmall: (base.textTheme.labelSmall ?? const TextStyle()).copyWith(
            fontSize: 10.5,
            height: 1.25,
            letterSpacing: 0.25,
            fontWeight: FontWeight.w600,
          ),
        )
        .apply(bodyColor: ink, displayColor: ink),
    appBarTheme: AppBarTheme(
      backgroundColor: canvas,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: baseLabel.copyWith(
        color: ink,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.surface,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: HulamSpace.xs + 2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(HulamRadius.lg),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(
        horizontal: HulamSpace.lg,
        vertical: HulamSpace.xs,
      ),
      minVerticalPadding: HulamSpace.md,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: colors.primaryContainer,
      indicatorShape: const StadiumBorder(),
      height: 70,
      labelTextStyle: WidgetStatePropertyAll(
        baseLabel.copyWith(
          color: ink,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? colors.onPrimaryContainer
              : colors.onSurfaceVariant,
        ),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: colors.surface,
      selectedColor: colors.primaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      labelStyle: baseLabel.copyWith(
        color: ink,
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
      ),
      secondaryLabelStyle: baseLabel.copyWith(
        color: colors.onPrimaryContainer,
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
      ),
      side: BorderSide(color: colors.outlineVariant),
      shape: const StadiumBorder(),
      showCheckmark: false,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: buttonSize,
        padding: const EdgeInsets.symmetric(
          horizontal: HulamSpace.lg,
          vertical: HulamSpace.md,
        ),
        shape: controlShape,
        textStyle: baseLabel.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: buttonSize,
        padding: const EdgeInsets.symmetric(
          horizontal: HulamSpace.lg,
          vertical: HulamSpace.md,
        ),
        shape: controlShape,
        foregroundColor: colors.primary,
        side: BorderSide(color: colors.outline),
        textStyle: baseLabel.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: colors.primary,
        textStyle: baseLabel.copyWith(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: colors.surface,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: HulamSpace.lg,
        vertical: HulamSpace.md + 2,
      ),
      border: inputBorder(colors.outline),
      enabledBorder: inputBorder(colors.outline),
      focusedBorder: inputBorder(colors.primary, 2),
      errorBorder: inputBorder(colors.error),
      focusedErrorBorder: inputBorder(colors.error, 2),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: colors.inverseSurface,
      contentTextStyle: TextStyle(color: colors.onInverseSurface),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(HulamRadius.md),
      ),
    ),
    dividerTheme: DividerThemeData(color: colors.outlineVariant, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: colors.primary),
  );
}
