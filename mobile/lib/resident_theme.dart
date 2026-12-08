import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _themeModePrefKey = 'hulam_theme_mode';

/// App-wide light/dark/system theme preference controlled from Profile.
final ValueNotifier<ThemeMode> hulamThemeMode = ValueNotifier<ThemeMode>(
  ThemeMode.system,
);

/// Loads the persisted [ThemeMode] preference on app startup.
Future<void> loadHulamThemeMode() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_themeModePrefKey);
    hulamThemeMode.value = switch (saved) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  } catch (_) {
    // Ignore when platform channels are unavailable (e.g. headless tests).
  }
}

/// Updates and persists the app-wide [ThemeMode] preference.
Future<void> setHulamThemeMode(ThemeMode mode) async {
  hulamThemeMode.value = mode;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeModePrefKey, mode.name);
  } catch (_) {
    // Ignore when platform channels are unavailable (e.g. headless tests).
  }
}

/// HULAM brand green. The logo always uses it, in light and dark mode.
const forest = Color(0xff193e31);

/// Deep pressed forest shade for brand headers and pressed states.
const forestDeep = Color(0xff112b22);

/// Refined emerald highlight for positive KPIs and active accents.
const hulamEmeraldLight = Color(0xff0f7656);
const hulamEmeraldDark = Color(0xff6ee7b7);

/// Warm terracotta/amber accent for focus, urgency, and conversion callouts.
const hulamAccentLight = Color(0xffb84a16);
const hulamAccentDark = Color(0xfff4a26b);

/// Spacing scale on a 4-point grid. Use these instead of raw numbers.
abstract final class HulamSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

/// Corner radius scale — uniform concentric geometry across every screen.
/// Top-level cards, buttons, and inputs use [lg] (16); nested inner containers
/// use [md] (12); small icon badges use [sm] (8); sheets use [xl] (24).
abstract final class HulamRadius {
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const pill = 999.0;
}

/// Crisp, grounded elevation shadows without wide SaaS glow.
abstract final class HulamShadows {
  static List<BoxShadow> card(ColorScheme colors) =>
      colors.brightness == Brightness.light
      ? [
          BoxShadow(
            color: colors.onSurface.withValues(alpha: 0.05),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ]
      : const [];

  static List<BoxShadow> floating(ColorScheme colors) =>
      colors.brightness == Brightness.light
      ? [
          BoxShadow(
            color: colors.onSurface.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ]
      : [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.32),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ];

  static List<BoxShadow> bottomBar(ColorScheme colors) =>
      colors.brightness == Brightness.light
      ? [
          BoxShadow(
            color: colors.onSurface.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, -2),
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
      HulamTone.neutral: Color(0xff4b5a52),
      HulamTone.success: Color(0xff16653a),
      HulamTone.attention: Color(0xff8a4604),
      HulamTone.danger: Color(0xff9e281b),
      HulamTone.info: Color(0xff1b4f7d),
    },
    background: {
      HulamTone.neutral: Color(0xffeaefea),
      HulamTone.success: Color(0xffdcf4e4),
      HulamTone.attention: Color(0xfffeecd0),
      HulamTone.danger: Color(0xfffce4df),
      HulamTone.info: Color(0xffe0eef9),
    },
  );

  static const dark = HulamStatusColors(
    foreground: {
      HulamTone.neutral: Color(0xffd4d4dc),
      HulamTone.success: Color(0xff8ee0ae),
      HulamTone.attention: Color(0xfff7c97e),
      HulamTone.danger: Color(0xfff5b1a4),
      HulamTone.info: Color(0xffa3caf2),
    },
    background: {
      HulamTone.neutral: Color(0xff25252c),
      HulamTone.success: Color(0xff143324),
      HulamTone.attention: Color(0xff36270e),
      HulamTone.danger: Color(0xff421c17),
      HulamTone.info: Color(0xff16293d),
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
  primaryContainer: Color(0xffd6eadf),
  onPrimaryContainer: Color(0xff0c291e),
  secondary: Color(0xff466153),
  onSecondary: Colors.white,
  secondaryContainer: Color(0xffe4efe8),
  onSecondaryContainer: Color(0xff121c17),
  tertiary: hulamAccentLight,
  onTertiary: Colors.white,
  tertiaryContainer: Color(0xfffef0e6),
  onTertiaryContainer: Color(0xff522108),
  error: Color(0xff9e281b),
  onError: Colors.white,
  errorContainer: Color(0xfffce4df),
  onErrorContainer: Color(0xff4a1209),
  surface: Colors.white,
  onSurface: Color(0xff121c17),
  onSurfaceVariant: Color(0xff4b5a52),
  surfaceContainerLowest: Colors.white,
  surfaceContainerLow: Color(0xfff2f5f2),
  surfaceContainer: Color(0xffedf2ee),
  surfaceContainerHigh: Color(0xffe6ede8),
  surfaceContainerHighest: Color(0xffdfe8e2),
  outline: Color(0xff7c8d83),
  outlineVariant: Color(0xffdbe3de),
  inverseSurface: Color(0xff1e2a24),
  onInverseSurface: Color(0xffedf4ef),
  inversePrimary: Color(0xff86cfa6),
  shadow: Colors.black,
  scrim: Colors.black,
);

const _darkScheme = ColorScheme(
  brightness: Brightness.dark,
  primary: hulamEmeraldDark,
  onPrimary: Color(0xff052e1e),
  primaryContainer: Color(0xff163329),
  onPrimaryContainer: Color(0xffd1fae5),
  secondary: Color(0xffb4b4be),
  onSecondary: Color(0xff18181c),
  secondaryContainer: Color(0xff25252c),
  onSecondaryContainer: Color(0xffe4e4ea),
  tertiary: hulamAccentDark,
  onTertiary: Color(0xff3b1a07),
  tertiaryContainer: Color(0xff362216),
  onTertiaryContainer: Color(0xfffde6d6),
  error: Color(0xfff5b1a4),
  onError: Color(0xff4a1c15),
  errorContainer: Color(0xff421c17),
  onErrorContainer: Color(0xfffbdcd5),
  surface: Color(0xff18181c),
  onSurface: Color(0xfff4f4f6),
  onSurfaceVariant: Color(0xffa1a1aa),
  surfaceContainerLowest: Color(0xff09090b),
  surfaceContainerLow: Color(0xff0e0e11),
  surfaceContainer: Color(0xff1e1e23),
  surfaceContainerHigh: Color(0xff26262c),
  surfaceContainerHighest: Color(0xff2f2f37),
  outline: Color(0xff52525b),
  outlineVariant: Color(0xff2a2a32),
  inverseSurface: Color(0xfff4f4f6),
  onInverseSurface: Color(0xff121215),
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
    borderRadius: BorderRadius.circular(HulamRadius.lg),
  );
  OutlineInputBorder inputBorder(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(HulamRadius.lg),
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
            height: 1.42,
            fontWeight: FontWeight.w400,
          ),
          bodyMedium: (base.textTheme.bodyMedium ?? const TextStyle()).copyWith(
            fontSize: 13,
            height: 1.42,
            fontWeight: FontWeight.w400,
          ),
          bodySmall: (base.textTheme.bodySmall ?? const TextStyle()).copyWith(
            fontSize: 11.5,
            height: 1.38,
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
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.85)),
      ),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: HulamSpace.lg,
        vertical: HulamSpace.xs,
      ),
      minVerticalPadding: HulamSpace.md,
      titleTextStyle: (base.textTheme.titleMedium ?? const TextStyle())
          .copyWith(
            fontSize: 14.5,
            height: 1.32,
            letterSpacing: -0.1,
            fontWeight: FontWeight.w600,
            color: ink,
          ),
      subtitleTextStyle: (base.textTheme.bodySmall ?? const TextStyle())
          .copyWith(
            fontSize: 12.5,
            height: 1.4,
            fontWeight: FontWeight.w400,
            color: colors.onSurfaceVariant,
          ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: colors.primaryContainer,
      indicatorShape: const StadiumBorder(),
      height: 64,
      labelPadding: const EdgeInsets.only(top: 2),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => baseLabel.copyWith(
          color: states.contains(WidgetState.selected)
              ? colors.primary
              : colors.onSurfaceVariant,
          fontSize: 11,
          height: 1.15,
          letterSpacing: -0.1,
          overflow: TextOverflow.ellipsis,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 22,
          color: states.contains(WidgetState.selected)
              ? colors.onPrimaryContainer
              : colors.onSurfaceVariant,
        ),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(HulamRadius.xl),
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(HulamRadius.lg),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: colors.surface,
      selectedColor: colors.primary,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      labelStyle: baseLabel.copyWith(
        color: ink,
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
      ),
      secondaryLabelStyle: baseLabel.copyWith(
        color: colors.onPrimary,
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
      ),
      side: WidgetStateBorderSide.resolveWith(
        (states) => BorderSide(
          color: states.contains(WidgetState.selected)
              ? colors.primary
              : colors.outlineVariant,
        ),
      ),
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
        side: BorderSide(color: colors.outlineVariant, width: 1.2),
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
      errorMaxLines: 2,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: HulamSpace.lg,
        vertical: HulamSpace.md + 2,
      ),
      border: inputBorder(colors.outlineVariant),
      enabledBorder: inputBorder(colors.outlineVariant),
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
