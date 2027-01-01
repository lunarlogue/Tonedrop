import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/audio_item.dart';
import '../services/storage_service.dart';
import '../services/yt_dlp_service.dart';
import '../theme/ios_theme.dart';
import '../widgets/album_art_hero.dart';
import '../widgets/app_logo.dart';
import 'track_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.ytDlpService,
    required this.storageService,
    required this.onDownloaded,
  });

  final YtDlpService ytDlpService;
  final StorageService storageService;
  final ValueChanged<DownloadedTrack> onDownloaded;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _urlController = TextEditingController();
  StreamSubscription<DownloadProgressEvent>? _progressSub;

  VideoAudioInfo? _lastTrack;
  bool _isBusy = false;
  double _progress = 0.0;
  String _stageText = '';
  String _savePath = '';

  @override
  void initState() {
    super.initState();
    _savePath = widget.storageService.getSavedPath();
    _progressSub = widget.ytDlpService.progressStream.listen((event) {
      if (!mounted) return;
      setState(() {
        _progress = event.fraction;
        _stageText = event.stage;
      });
    });
  }

  @override
  void dispose() {
    _progressSub?.cancel();
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData('text/plain');
    if (data?.text != null && mounted) {
      setState(() => _urlController.text = data!.text!.trim());
    }
  }

  /// One-tap workflow: paste link -> tap Download Audio -> done.
  /// Automatically fetches metadata and downloads the best available audio source
  /// using ytdlp_flutter's default "bestaudio/best" selector.
  Future<void> _downloadBestAudio() async {
    FocusScope.of(context).unfocus();
    final url = _urlController.text.trim();

    setState(() {
      _isBusy = true;
      _progress = 0.04;
      _stageText = 'Preparing best audio stream...';
    });

    try {
      final info = await widget.ytDlpService.fetchAudioInfo(url);
      if (!mounted) return;
      setState(() => _lastTrack = info);

      final targetDir = await widget.storageService.resolveWritableDirectory(
        allowScopedFallback: true,
      );

      final result = await widget.ytDlpService.downloadBestAudio(
        url: info.url,
        outputDir: targetDir,
        preferredTitle: info.title,
      );

      final formatSummary = result.usedCombinedFallback
          ? 'MP3 · Extracted from stream'
          : 'MP3 · Auto best audio';

      final track = DownloadedTrack(
        id: '${DateTime.now().millisecondsSinceEpoch}',
        videoId: info.videoId,
        title: info.title,
        artist: info.artist,
        thumbnailUrl: info.thumbnailUrl,
        durationSeconds: info.durationSeconds,
        formatLabel: formatSummary,
        container: result.container,
        sizeMb: result.sizeMb,
        savedPath: result.filePath,
        downloadedAtIso: DateTime.now().toIso8601String(),
      );

      widget.onDownloaded(track);
      HapticFeedback.mediumImpact();
      if (mounted) {
        setState(() {
          _savePath = targetDir;
          _progress = 1.0;
          _stageText = 'MP3 saved to $targetDir';
        });
        _showDownloadCompleteDialog(track);
      }
    } on AppFailure catch (failure) {
      _showFailureDialog(
        failure,
        onRetry: _downloadBestAudio,
        showOpenSettings:
            failure.kind == AppFailureKind.storagePermissionDenied,
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _showDownloadCompleteDialog(DownloadedTrack track) {
    if (!mounted) return;
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Download Complete'),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            '${track.title}\n\n'
            'Saved as MP3 (${track.sizeMb.toStringAsFixed(1)} MB) to:\n'
            '${track.savedPath}',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).push(
                CupertinoPageRoute<void>(
                  builder: (_) => TrackDetailScreen(
                    heroTag: 'art-${track.videoId}',
                    title: track.title,
                    artist: track.artist,
                    imageUrl: track.thumbnailUrl,
                    formatLabel: track.formatLabel,
                    savedPath: track.savedPath,
                    durationLabel:
                        '${track.durationSeconds ~/ 60}:${(track.durationSeconds % 60).toString().padLeft(2, '0')}',
                  ),
                ),
              );
            },
            child: const Text('View Track'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showFailureDialog(
    AppFailure failure, {
    required VoidCallback onRetry,
    bool showOpenSettings = false,
  }) {
    if (!mounted) return;
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(failure.title),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            failure.recoveryHint == null
                ? failure.message
                : '${failure.message}\n\n${failure.recoveryHint}',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Dismiss'),
          ),
          if (showOpenSettings)
            CupertinoDialogAction(
              onPressed: () {
                Navigator.of(ctx).pop();
                openAppSettings();
              },
              child: const Text('Open Settings'),
            ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () {
              Navigator.of(ctx).pop();
              onRetry();
            },
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = CupertinoTheme.of(context).primaryColor;
    final secondaryText = CupertinoColors.secondaryLabel.resolveFrom(context);

    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(
        middle: Text('ToneDrop'),
        automaticallyImplyLeading: false,
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 96),
          children: [
            // Matching squircle in-app logo header
            Row(
              children: [
                const ToneDropLogo(size: 52),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Save Music',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Paste a YouTube link to save as MP3 automatically.',
                        style: TextStyle(fontSize: 13, color: secondaryText),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),

            // One-tap URL input & automatic download card (no format picker)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: IosTheme.cardDecoration(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CupertinoTextField(
                    controller: _urlController,
                    placeholder: 'https://youtu.be/...',
                    keyboardType: TextInputType.url,
                    clearButtonMode: OverlayVisibilityMode.editing,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    prefix: Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: Icon(
                        CupertinoIcons.link,
                        size: 18,
                        color: secondaryText,
                      ),
                    ),
                    decoration: BoxDecoration(
                      color: CupertinoColors.tertiarySystemFill
                          .resolveFrom(context),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        color: CupertinoColors.tertiarySystemFill
                            .resolveFrom(context),
                        borderRadius: BorderRadius.circular(10),
                        onPressed: _pasteFromClipboard,
                        child: Text(
                          'Paste',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: CupertinoColors.label.resolveFrom(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: CupertinoButton.filled(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          borderRadius: BorderRadius.circular(10),
                          onPressed: _isBusy ? null : _downloadBestAudio,
                          child: _isBusy
                              ? const CupertinoActivityIndicator(
                                  color: CupertinoColors.white,
                                )
                              : const Text(
                                  'Download MP3',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                  if (_isBusy) ...[
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        height: 6,
                        color: CupertinoColors.tertiarySystemFill
                            .resolveFrom(context),
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: _progress.clamp(0.05, 1.0),
                          child: Container(color: primary),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            _stageText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: secondaryText,
                            ),
                          ),
                        ),
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size.square(28),
                          onPressed: widget.ytDlpService.cancelActiveDownload,
                          child: const Text(
                            'Cancel',
                            style: TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ] else if (_stageText.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      _stageText,
                      style: TextStyle(
                        fontSize: 12,
                        color: secondaryText,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            if (_lastTrack != null) ...[
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: IosTheme.cardDecoration(context),
                child: GestureDetector(
                  onTap: () {
                    Navigator.of(context).push(
                      CupertinoPageRoute<void>(
                        builder: (_) => TrackDetailScreen(
                          heroTag: 'art-${_lastTrack!.videoId}',
                          title: _lastTrack!.title,
                          artist: _lastTrack!.artist,
                          imageUrl: _lastTrack!.thumbnailUrl,
                          formatLabel: 'MP3 · Auto best audio',
                          savedPath: _savePath,
                          durationLabel: _lastTrack!.formattedDuration,
                        ),
                      ),
                    );
                  },
                  child: Row(
                    children: [
                      AlbumArtHero(
                        tag: 'art-${_lastTrack!.videoId}',
                        imageUrl: _lastTrack!.thumbnailUrl,
                        size: 58,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _lastTrack!.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${_lastTrack!.artist} · ${_lastTrack!.formattedDuration}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: secondaryText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const CupertinoListTileChevron(),
                    ],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 18),
            // Active save folder summary
            CupertinoListSection.insetGrouped(
              margin: EdgeInsets.zero,
              header: const Text('SAVE LOCATION'),
              children: [
                CupertinoListTile(
                  leading: Icon(
                    CupertinoIcons.folder,
                    color: primary,
                  ),
                  title: Text(
                    _savePath,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                  subtitle: const Text(
                    'Change via system picker or direct path in Settings.',
                  ),
                ),
              ],
            ),

            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                'Disclaimer: Downloading copyrighted content without authorization '
                'may violate YouTube Terms of Service and local copyright law. '
                'Use only for audio you own or have permission to save.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: secondaryText),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
