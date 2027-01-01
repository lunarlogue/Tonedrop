import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import '../widgets/album_art_hero.dart';

class TrackDetailScreen extends StatelessWidget {
  const TrackDetailScreen({
    super.key,
    required this.heroTag,
    required this.title,
    required this.artist,
    required this.imageUrl,
    required this.formatLabel,
    required this.savedPath,
    required this.durationLabel,
    this.onDelete,
  });

  final String heroTag;
  final String title;
  final String artist;
  final String imageUrl;
  final String formatLabel;
  final String savedPath;
  final String durationLabel;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);

    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: const Text('Track Info'),
        trailing: onDelete == null
            ? null
            : CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: () => _confirmRemove(context),
                child: const Icon(
                  CupertinoIcons.trash,
                  color: CupertinoColors.destructiveRed,
                  size: 20,
                ),
              ),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Center(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x28000000),
                      blurRadius: 28,
                      offset: Offset(0, 14),
                    ),
                  ],
                ),
                child: AlbumArtHero(
                  tag: heroTag,
                  imageUrl: imageUrl,
                  size: 240,
                  radius: 20,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              artist,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: secondary),
            ),
            const SizedBox(height: 24),
            CupertinoListSection.insetGrouped(
              margin: EdgeInsets.zero,
              children: [
                CupertinoListTile(
                  title: const Text('Format'),
                  additionalInfo: Text(formatLabel),
                ),
                CupertinoListTile(
                  title: const Text('Duration'),
                  additionalInfo: Text(durationLabel),
                ),
                CupertinoListTile(
                  title: const Text('Saved Location'),
                  subtitle: Text(savedPath),
                  trailing: CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size.square(32),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: savedPath));
                    },
                    child: const Icon(CupertinoIcons.doc_on_doc, size: 18),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _confirmRemove(BuildContext context) {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('Remove from Library?'),
        message: const Text(
          'This removes the entry from ToneDrop history. Your audio file remains on disk.',
        ),
        actions: [
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.of(ctx).pop();
              onDelete?.call();
            },
            child: const Text('Remove Entry'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
      ),
    );
  }
}
