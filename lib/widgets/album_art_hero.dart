import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';

class AlbumArtHero extends StatelessWidget {
  const AlbumArtHero({
    super.key,
    required this.tag,
    required this.imageUrl,
    required this.size,
    this.radius = 12,
  });

  final String tag;
  final String imageUrl;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: tag,
      flightShuttleBuilder: (ctx, anim, dir, fromCtx, toCtx) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: toCtx.widget,
        );
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          width: size,
          height: size,
          child: imageUrl.isEmpty
              ? _fallback(context)
              : CachedNetworkImage(
                  imageUrl: imageUrl,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => _fallback(context),
                  errorWidget: (_, __, ___) => _fallback(context),
                ),
        ),
      ),
    );
  }

  Widget _fallback(BuildContext context) {
    return ColoredBox(
      color: CupertinoColors.tertiarySystemFill.resolveFrom(context),
      child: Center(
        child: Icon(
          CupertinoIcons.music_note,
          size: size * 0.36,
          color: CupertinoColors.secondaryLabel.resolveFrom(context),
        ),
      ),
    );
  }
}
