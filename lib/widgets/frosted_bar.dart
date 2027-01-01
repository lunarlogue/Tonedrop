import 'dart:ui';
import 'package:flutter/cupertino.dart';

/// Applies Apple-style translucent frosted blur behind navigation and tab bars.
class FrostedSurface extends StatelessWidget {
  const FrostedSurface({
    super.key,
    required this.child,
    this.sigma = 24,
    this.border,
  });

  final Widget child;
  final double sigma;
  final Border? border;

  @override
  Widget build(BuildContext context) {
    final isDark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final tint = isDark ? const Color(0xBD1C1C1E) : const Color(0xC7F9F9F9);

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tint,
            border: border,
          ),
          child: child,
        ),
      ),
    );
  }
}
