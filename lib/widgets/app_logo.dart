import 'package:flutter/cupertino.dart';

class ToneDropLogo extends StatelessWidget {
  const ToneDropLogo({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) {
    final radius = size * 0.2237; // iOS continuous corner squircle proportion
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: const [
          BoxShadow(
            color: Color(0x28FF2D55),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.asset(
          'assets/app_logo.png',
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFF5A5F), Color(0xFFD61B47)],
              ),
            ),
            child: Icon(
              CupertinoIcons.music_note_2,
              color: CupertinoColors.white,
              size: size * 0.48,
            ),
          ),
        ),
      ),
    );
  }
}
