import 'package:flutter/material.dart';

/// Material 3 themes for both brightnesses, built from the literal design
/// tokens below rather than [ColorScheme.fromSeed].
///
/// The published design is a warm-paper, deep-green system with fixed hex
/// values - not a generated tonal palette - so every slot below is mapped by
/// hand onto the Material role it reads closest to. Where a design token has
/// no natural Material slot (the caption-grey `muted`, and the amber-brown
/// `flag`/`flag-bg` used for warnings), [AppColors] carries it as a
/// [ThemeExtension] instead of forcing it into a slot that would fight with
/// something else that already lives there.
abstract final class AppTheme {
  /// Numbers that have to line up in a column use this.
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme = dark ? _darkScheme() : _lightScheme();
    final _Tokens tokens = dark ? _DarkTokens.instance : _LightTokens.instance;

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      // The body face, applied once here so every screen picks it up without
      // a single hand-set `fontFamily:` on a widget.
      fontFamily: 'IBM Plex Sans',
      scaffoldBackgroundColor: tokens.paper,
      visualDensity: VisualDensity.standard,
    );

    // Display/headline styles move to the serif display face; everything
    // else stays on the body face already set above. Caption-level text
    // (bodySmall/labelSmall) defaults to the dedicated caption-grey tone
    // rather than a dimmed body colour, matching the three-tier text system
    // (ink / ink-soft / muted) the design uses.
    final textTheme = base.textTheme.copyWith(
      displayLarge: base.textTheme.displayLarge?.copyWith(
        fontFamily: 'Zilla Slab',
        fontWeight: FontWeight.w700,
      ),
      displayMedium: base.textTheme.displayMedium?.copyWith(
        fontFamily: 'Zilla Slab',
        fontWeight: FontWeight.w700,
      ),
      displaySmall: base.textTheme.displaySmall?.copyWith(
        fontFamily: 'Zilla Slab',
        fontWeight: FontWeight.w600,
      ),
      headlineLarge: base.textTheme.headlineLarge?.copyWith(
        fontFamily: 'Zilla Slab',
        fontWeight: FontWeight.w700,
      ),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontFamily: 'Zilla Slab',
        fontWeight: FontWeight.w600,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontFamily: 'Zilla Slab',
        fontWeight: FontWeight.w600,
      ),
      bodySmall: base.textTheme.bodySmall?.copyWith(color: tokens.muted),
      labelSmall: base.textTheme.labelSmall?.copyWith(color: tokens.muted),
    );

    return base.copyWith(
      textTheme: textTheme,
      dividerColor: scheme.outlineVariant,
      extensions: [
        AppColors(muted: tokens.muted, flag: tokens.flag, flagBg: tokens.flagBg),
      ],
      // Noisy workplace, one thumb: big targets everywhere.
      materialTapTargetSize: MaterialTapTargetSize.padded,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: scheme.surfaceTint,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          shape: const StadiumBorder(),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: const StadiumBorder()),
      ),
      listTileTheme: const ListTileThemeData(
        minVerticalPadding: 10,
        horizontalTitleGap: 12,
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: const OutlineInputBorder(),
        filled: true,
        fillColor: scheme.surfaceContainerLow,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        backgroundColor: scheme.surface,
        indicatorColor: scheme.primaryContainer,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: scheme.surface,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        space: 1,
        thickness: 1,
      ),
    );
  }

  static ColorScheme _lightScheme() {
    const t = _LightTokens.instance;
    return ColorScheme(
      brightness: Brightness.light,
      primary: t.accent,
      onPrimary: t.onAccent,
      primaryContainer: t.accentBg,
      onPrimaryContainer: t.accent,
      secondary: t.inkSoft,
      onSecondary: t.onAccent,
      secondaryContainer: t.surface2,
      onSecondaryContainer: t.inkSoft,
      tertiary: t.flag,
      onTertiary: t.onAccent,
      tertiaryContainer: t.flagBg,
      onTertiaryContainer: t.flag,
      error: _statusAbsentRed,
      onError: Colors.white,
      errorContainer: Color.alphaBlend(
        _statusAbsentRed.withValues(alpha: 0.14),
        t.surface,
      ),
      onErrorContainer: _statusAbsentRed,
      surface: t.surface,
      onSurface: t.ink,
      surfaceContainerLowest: t.surface,
      surfaceContainerLow: t.surface2,
      surfaceContainer: Color.lerp(t.surface2, t.rule, 0.4)!,
      surfaceContainerHigh: Color.lerp(t.surface2, t.rule, 0.7)!,
      surfaceContainerHighest: t.rule,
      onSurfaceVariant: t.inkSoft,
      outline: t.rule,
      outlineVariant: t.ruleSoft,
      shadow: t.ink,
      scrim: t.ink,
      inverseSurface: t.ink,
      onInverseSurface: t.paper,
      inversePrimary: _DarkTokens.instance.accent,
      surfaceTint: Colors.transparent,
    );
  }

  static ColorScheme _darkScheme() {
    const t = _DarkTokens.instance;
    return ColorScheme(
      brightness: Brightness.dark,
      primary: t.accent,
      onPrimary: t.onAccent,
      primaryContainer: t.accentBg,
      onPrimaryContainer: t.accent,
      secondary: t.inkSoft,
      onSecondary: t.onAccent,
      secondaryContainer: t.surface2,
      onSecondaryContainer: t.inkSoft,
      tertiary: t.flag,
      onTertiary: t.onAccent,
      tertiaryContainer: t.flagBg,
      onTertiaryContainer: t.flag,
      error: _statusAbsentRed,
      onError: Colors.white,
      errorContainer: Color.alphaBlend(
        _statusAbsentRed.withValues(alpha: 0.24),
        t.surface,
      ),
      onErrorContainer: _statusAbsentRed,
      surface: t.surface,
      onSurface: t.ink,
      surfaceContainerLowest: t.paper,
      surfaceContainerLow: t.surface2,
      surfaceContainer: Color.lerp(t.surface2, t.rule, 0.4)!,
      surfaceContainerHigh: Color.lerp(t.surface2, t.rule, 0.7)!,
      surfaceContainerHighest: t.rule,
      onSurfaceVariant: t.inkSoft,
      outline: t.rule,
      outlineVariant: t.ruleSoft,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: t.ink,
      onInverseSurface: t.paper,
      inversePrimary: _LightTokens.instance.accent,
      surfaceTint: Colors.transparent,
    );
  }
}

/// Same red the Absent status chip uses (`status_style.dart`'s `#D2413A`).
/// The design gives no separate token for Material's generic "error" role
/// (dialog destructive actions, form validation, the ledger's "you owe"
/// colour), and reusing the status red keeps every danger signal in the app
/// consistent rather than inventing an unrelated shade. It is deliberately
/// the same value in both themes, exactly like the status palette itself.
const Color _statusAbsentRed = Color(0xFFD2413A);

/// Design tokens with no natural Material [ColorScheme] slot.
///
///  * [muted] is the third text tier (caption / tertiary text) - distinct
///    from [ColorScheme.onSurfaceVariant], which carries the design's
///    `ink-soft` (the second tier) instead.
///  * [flag]/[flagBg] are the amber-brown "needs attention" tone the design
///    uses for warnings, kept apart from [ColorScheme.error] because a
///    warning is explicitly not the same thing as a danger in this app.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.muted,
    required this.flag,
    required this.flagBg,
  });

  final Color muted;
  final Color flag;
  final Color flagBg;

  @override
  AppColors copyWith({Color? muted, Color? flag, Color? flagBg}) => AppColors(
        muted: muted ?? this.muted,
        flag: flag ?? this.flag,
        flagBg: flagBg ?? this.flagBg,
      );

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      muted: Color.lerp(muted, other.muted, t)!,
      flag: Color.lerp(flag, other.flag, t)!,
      flagBg: Color.lerp(flagBg, other.flagBg, t)!,
    );
  }
}

/// Shared shape for the literal token sets below, so `light()`/`dark()` can
/// pick one at runtime without the two concrete classes needing to agree on
/// anything beyond these getters.
abstract class _Tokens {
  Color get paper;
  Color get surface;
  Color get surface2;
  Color get ink;
  Color get inkSoft;
  Color get muted;
  Color get rule;
  Color get ruleSoft;
  Color get accent;
  Color get accentBg;
  Color get flag;
  Color get flagBg;
  Color get onAccent;
}

/// Literal light-mode tokens, straight from the design.
final class _LightTokens implements _Tokens {
  const _LightTokens._();
  static const instance = _LightTokens._();

  @override
  Color get paper => const Color(0xFFF3F5F1);
  @override
  Color get surface => const Color(0xFFFFFFFF);
  @override
  Color get surface2 => const Color(0xFFEAEEE8);
  @override
  Color get ink => const Color(0xFF16211C);
  @override
  Color get inkSoft => const Color(0xFF3A4A42);
  @override
  Color get muted => const Color(0xFF67766E);
  @override
  Color get rule => const Color(0xFFD5DCD5);
  @override
  Color get ruleSoft => const Color(0xFFE3E8E1);
  @override
  Color get accent => const Color(0xFF1E6B49);
  @override
  Color get accentBg => const Color(0xFFE2EDE5);
  @override
  Color get flag => const Color(0xFF96571C);
  @override
  Color get flagBg => const Color(0xFFF4E9DB);
  /// White reads clearly on the deep green `accent`.
  @override
  Color get onAccent => const Color(0xFFFFFFFF);
}

/// Literal dark-mode tokens, straight from the design.
final class _DarkTokens implements _Tokens {
  const _DarkTokens._();
  static const instance = _DarkTokens._();

  @override
  Color get paper => const Color(0xFF0F1512);
  @override
  Color get surface => const Color(0xFF161D19);
  @override
  Color get surface2 => const Color(0xFF1C241F);
  @override
  Color get ink => const Color(0xFFE2E9E3);
  @override
  Color get inkSoft => const Color(0xFFB6C2BA);
  @override
  Color get muted => const Color(0xFF8A998F);
  @override
  Color get rule => const Color(0xFF2A332D);
  @override
  Color get ruleSoft => const Color(0xFF212923);
  @override
  Color get accent => const Color(0xFF58B183);
  @override
  Color get accentBg => const Color(0xFF162C21);
  @override
  Color get flag => const Color(0xFFCE9553);
  @override
  Color get flagBg => const Color(0xFF2E2316);
  /// The dark-mode `accent` is already light, so dark text reads better on
  /// it than white would.
  @override
  Color get onAccent => const Color(0xFF0F1512);
}

/// Convenience: a text style with tabular figures, for money and counters.
TextStyle? tabularise(TextStyle? style) =>
    style?.copyWith(fontFeatures: AppTheme.tabular);
