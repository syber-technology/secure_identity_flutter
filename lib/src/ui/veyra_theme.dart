import 'package:flutter/material.dart';
import '../models.dart';

/// WCAG relative-luminance contrast ratio between two opaque colors.
double veyraContrast(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final hi = l1 > l2 ? l1 : l2;
  final lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

const _inkDark = Color(0xff141210);
const _inkLight = Color(0xfffafafa);

/// Returns [preferred] when it reaches [minimum] contrast against
/// [background]; otherwise the near-black or near-white ink with more contrast.
Color veyraReadableOn(Color background, Color preferred,
    {double minimum = 4.5}) {
  if (veyraContrast(background, preferred) >= minimum) return preferred;
  return veyraContrast(background, _inkDark) >=
          veyraContrast(background, _inkLight)
      ? _inkDark
      : _inkLight;
}

/// Shifts the lightness of [color] (keeping its hue) until it reaches
/// [minimum] contrast against [background].
Color veyraEnsureContrast(Color color, Color background, {double minimum = 3}) {
  if (veyraContrast(color, background) >= minimum) return color;
  final darken = background.computeLuminance() > .4;
  var hsl = HSLColor.fromColor(color);
  for (var i = 0; i < 20; i++) {
    final next = (hsl.lightness + (darken ? -.04 : .04)).clamp(0.0, 1.0);
    hsl = hsl.withLightness(next);
    final candidate = hsl.toColor();
    if (veyraContrast(candidate, background) >= minimum) return candidate;
  }
  return veyraReadableOn(background, color, minimum: minimum);
}

/// Resolved Option C visual tokens for every VEYRA Flutter SDK screen.
///
/// All brand accents (buttons, progress bar, oval ring, tenant pill) derive
/// dynamically from the connected client's [primary] and [secondary].
class VeyraTheme {
  final Color primary;
  final Color secondary;
  final Color background;
  final Color foreground;
  final Color muted;
  final Color surface;
  final Color onPrimary;

  /// Primary tuned for legible text/icons placed directly on [background].
  final Color primaryInk;
  final Color success;
  final Color warning;
  final Color danger;
  final Color info;
  final double radius;
  final SecureIdentityLocale locale;
  final String? logoAsset;
  final String? companyName;
  final String? fontFamily;

  const VeyraTheme._({
    required this.primary,
    required this.secondary,
    required this.background,
    required this.foreground,
    required this.muted,
    required this.surface,
    required this.onPrimary,
    required this.primaryInk,
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
    required this.radius,
    required this.locale,
    required this.logoAsset,
    required this.companyName,
    required this.fontFamily,
  });

  factory VeyraTheme.fromAppearance(
    SecureIdentityAppearance appearance, {
    SecureIdentityLocale locale = SecureIdentityLocale.en,
  }) {
    final primary = Color(appearance.primaryColor.value).withAlpha(255);
    final secondary = appearance.secondaryColor != null
        ? Color(appearance.secondaryColor!.value).withAlpha(255)
        : veyraDerivedSecondary(primary);
    final background = Color(appearance.backgroundColor.value).withAlpha(255);
    final foreground =
        veyraReadableOn(background, Color(appearance.textColor.value));
    final dark = background.computeLuminance() < .4;
    return VeyraTheme._(
      primary: primary,
      secondary: secondary,
      background: background,
      foreground: foreground,
      muted: dark
          ? Color.alphaBlend(foreground.withValues(alpha: .70), background)
          : const Color(0xff6b7280),
      surface: dark
          ? Color.alphaBlend(foreground.withValues(alpha: .075), background)
          : const Color(0xfff7f7f8),
      onPrimary: veyraReadableOn(primary, Color(appearance.textColor.value)),
      primaryInk: veyraEnsureContrast(primary, background),
      success: veyraEnsureContrast(const Color(0xff16a34a), background),
      warning: veyraEnsureContrast(const Color(0xffd97706), background),
      danger: veyraEnsureContrast(
          dark ? const Color(0xfff26d6d) : const Color(0xffdc2626), background),
      info: veyraEnsureContrast(
          dark ? const Color(0xff66a6f5) : const Color(0xff2563eb), background),
      radius: appearance.borderRadius.clamp(0.0, 40.0),
      locale: locale,
      logoAsset: appearance.logoAsset,
      companyName: appearance.companyName,
      fontFamily: appearance.fontFamily,
    );
  }

  /// Tokens for chrome over the live camera: dark scrim + white text in
  /// every theme, with the client's primary/secondary/radius preserved.
  factory VeyraTheme.camera(
    SecureIdentityAppearance appearance, {
    SecureIdentityLocale locale = SecureIdentityLocale.en,
  }) =>
      VeyraTheme.fromAppearance(
        SecureIdentityAppearance(
          primaryColor: appearance.primaryColor,
          secondaryColor: appearance.secondaryColor,
          backgroundColor: const ColorValue(0xff14161a),
          textColor: const ColorValue(0xffffffff),
          borderRadius: appearance.borderRadius,
          logoAsset: appearance.logoAsset,
          companyName: appearance.companyName,
          fontFamily: appearance.fontFamily,
          themeMode: SecureIdentityThemeMode.dark,
        ),
        locale: locale,
      );

  bool get rtl => locale == SecureIdentityLocale.ar;
  bool get isDark => background.computeLuminance() < .4;
  TextDirection get direction => rtl ? TextDirection.rtl : TextDirection.ltr;
  String t(String en, String ar) => rtl ? ar : en;

  String get displayCompany =>
      (companyName?.trim().isNotEmpty ?? false) ? companyName!.trim() : 'VEYRA';

  String get badgeShortText {
    final first = displayCompany.split(RegExp(r'\s+')).first;
    return first.length <= 6
        ? first.toUpperCase()
        : first.substring(0, 4).toUpperCase();
  }

  /// Tinted fill for emblems and badges sitting on [background].
  Color tint(Color accent, [double alpha = .16]) =>
      Color.alphaBlend(accent.withValues(alpha: alpha), background);

  /// Hairline divider/outline tone.
  Color get hairline =>
      isDark ? foreground.withValues(alpha: .14) : const Color(0xffe5e7eb);

  /// Subtle header gradient retained for backward compatibility.
  LinearGradient get headerGradient => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [background, background],
      );

  TextStyle get title => TextStyle(
        color: foreground,
        fontFamily: fontFamily,
        fontSize: 24,
        height: 1.22,
        fontWeight: FontWeight.w700,
        letterSpacing: rtl ? 0 : -.35,
      );
  TextStyle get heading => TextStyle(
        color: foreground,
        fontFamily: fontFamily,
        fontSize: 22,
        height: 1.25,
        fontWeight: FontWeight.w700,
        letterSpacing: rtl ? 0 : -.25,
      );
  TextStyle get body => TextStyle(
        color: muted,
        fontFamily: fontFamily,
        fontSize: 13.5,
        height: 1.48,
      );
  TextStyle get label => TextStyle(
        color: foreground,
        fontFamily: fontFamily,
        fontSize: 14,
        height: 1.35,
        fontWeight: FontWeight.w600,
      );
  TextStyle get button => TextStyle(
        fontFamily: fontFamily,
        fontSize: 15,
        fontWeight: FontWeight.w700,
        height: 1.2,
      );
}

/// Secondary fallback: a deeper shade of the primary hue.
Color veyraDerivedSecondary(Color primary) {
  final hsl = HSLColor.fromColor(primary);
  return hsl
      .withLightness((hsl.lightness * .55).clamp(0.08, 0.5))
      .withSaturation((hsl.saturation * .9).clamp(0.0, 1.0))
      .toColor();
}
