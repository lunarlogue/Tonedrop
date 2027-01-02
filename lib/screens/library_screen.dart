import 'package:flutter/cupertino.dart';

import '../models/audio_item.dart';
import '../widgets/album_art_hero.dart';
import 'track_detail_screen.dart';

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({
    super.key,
    required this.tracks,
    required this.onDelete,
    this.onRefresh,
  });

  final List<DownloadedTrack> tracks;
  final ValueChanged<String> onDelete;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          const CupertinoSliverNavigationBar(
            largeTitle: Text('Library'),
          ),
          if (onRefresh != null)
            CupertinoSliverRefreshControl(
              onRefresh: onRefresh,
            ),
          if (tracks.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.music_note_list,
                        size: 48,
                        color: CupertinoColors.secondaryLabel,
                      ),
                      SizedBox(height: 12),
                      Text(
                        'No Saved Audio Yet',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Downloaded tracks will appear here with their saved path.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: CupertinoColors.secondaryLabel,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 96),
              sliver: SliverToBoxAdapter(
                child: CupertinoListSection.insetGrouped(
                  children: tracks
                      .map(
                        (track) => CupertinoListTile(
                          leadingSize: 48,
                          leading: AlbumArtHero(
                            tag: 'lib-${track.id}',
                            imageUrl: track.thumbnailUrl,
                            size: 48,
                            radius: 10,
                          ),
                          title: Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${track.artist} · ${track.formatLabel}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const CupertinoListTileChevron(),
                          onTap: () {
                            Navigator.of(context).push(
                              CupertinoPageRoute<void>(
                                builder: (_) => TrackDetailScreen(
                                  heroTag: 'lib-${track.id}',
                                  title: track.title,
                                  artist: track.artist,
                                  imageUrl: track.thumbnailUrl,
                                  formatLabel: track.formatLabel,
                                  savedPath: track.savedPath,
                                  durationLabel:
                                      '${track.durationSeconds ~/ 60}:${(track.durationSeconds % 60).toString().padLeft(2, '0')}',
                                  onDelete: () {
                                    onDelete(track.id);
                                    Navigator.of(context).pop();
                                  },
                                ),
                              ),
                            );
                          },
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
