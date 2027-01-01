import 'package:flutter/cupertino.dart';

class IosTheme {
  IosTheme._();

  // iOS System Rose-Coral accent matching the app icon (no Material purple seed)
  static const Color accent = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFD91B47),
    darkColor: Color(0xFFFF375F),
  );

  static const Color groupedBackground = CupertinoColors.systemGroupedBackground;
  static const Color cardBackground =
      CupertinoColors.secondarySystemGroupedBackground;
  static const Color label = CupertinoColors.label;
  static const Color secondaryLabel = CupertinoColors.secondaryLabel;
  static const Color separator = CupertinoColors.separator;

  static const List<String> fontFallback = <String>[
    'SF Pro Text',
    'SF Pro Display',
    '-apple-system',
    'sans-serif',
  ];

  static CupertinoThemeData build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final resolvedAccent =
        isDark ? const Color(0xFFFF375F) : const Color(0xFFD91B47);

    return CupertinoThemeData(
      brightness: brightness,
      primaryColor: resolvedAccent,
      primaryContrastingColor: CupertinoColors.white,
      scaffoldBackgroundColor:
          isDark ? const Color(0xFF000000) : const Color(0xFFF2F2F7),
      barBackgroundColor: isDark
          ? const Color(0xCC1C1C1E)
          : const Color(0xCCF9F9F9),
      textTheme: CupertinoTextThemeData(
        primaryColor: resolvedAccent,
        textStyle: TextStyle(
          fontFamily: '.SF Pro Text',
          fontFamilyFallback: fontFallback,
          fontSize: 16,
          letterSpacing: -0.2,
          color: isDark ? CupertinoColors.white : CupertinoColors.black,
        ),
        navTitleTextStyle: TextStyle(
          fontFamily: '.SF Pro Text',
          fontFamilyFallback: fontFallback,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
          color: isDark ? CupertinoColors.white : CupertinoColors.black,
        ),
        navLargeTitleTextStyle: TextStyle(
          fontFamily: '.SF Pro Display',
          fontFamilyFallback: fontFallback,
          fontSize: 32,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.8,
          color: isDark ? CupertinoColors.white : CupertinoColors.black,
        ),
      ),
    );
  }

  static BoxDecoration cardDecoration(BuildContext context, {double radius = 16}) {
    final isDark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    return BoxDecoration(
      color: CupertinoColors.secondarySystemGroupedBackground.resolveFrom(context),
      borderRadius: BorderRadius.circular(radius),
      boxShadow: isDark
          ? const []
          : const [
              BoxShadow(
                color: Color(0x0A000000),
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
              BoxShadow(
                color: Color(0x06000000),
                blurRadius: 3,
                offset: Offset(0, 1),
              ),
            ],
    );
  }
}
