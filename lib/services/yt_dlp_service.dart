import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ytdlp_flutter/ytdlp_flutter.dart';

import '../models/audio_item.dart';

class DownloadProgressEvent {
  const DownloadProgressEvent({
    required this.fraction,
    required this.bytesDownloaded,
    required this.etaSeconds,
    required this.stage,
  });

  final double fraction;
  final int? bytesDownloaded;
  final int? etaSeconds;
  final String stage;
}

class DownloadResult {
  const DownloadResult({
    required this.filePath,
    required this.container,
    required this.sizeMb,
    required this.usedCombinedFallback,
  });

  final String filePath;
  final String container;
  final double sizeMb;
  final bool usedCombinedFallback;
}

class _QueuedDownloadTask {
  _QueuedDownloadTask({
    required this.url,
    required this.outputDir,
    this.preferredTitle,
    this.preferredTitleFuture,
    required this.completer,
  });

  final String url;
  final String outputDir;
  final String? preferredTitle;
  final Future<String?>? preferredTitleFuture;
  final Completer<DownloadResult> completer;
}

class YtDlpService {
  YtDlpService();

  /// Logical selector equivalent used by ytdlp_flutter's default audio call.
  static const String defaultSelector = 'bestaudio/best';

  /// Hard timeout for the primary ytdlp_flutter download call.
  static const Duration primaryDownloadTimeout = Duration(seconds: 240);

  // NOTE: ytdlp_flutter 0.1.0 only exposes (url, outputDir, taskId, format,
  // audioFormat, onProgress) in Dart and hardcodes --no-playlist, -f, -x,
  // and --audio-format inside YtdlpFlutterPlugin.kt.
  // TODO(plugin-fork): If you vendor/fork ytdlp_flutter's Android plugin,
  // add these options inside YtdlpFlutterPlugin.kt for faster extraction/encoding:
  //   addOption("--extractor-args", "youtube:player_client=android,web_safari")
  //   addOption("--concurrent-fragments", "4")
  //   addOption("--no-warnings")
  //   addOption("--audio-quality", "128K") // or "5" for faster VBR MP3 encode
  //   addOption("--postprocessor-args", "ffmpeg:-vn -preset veryfast -threads 4")

  final StreamController<DownloadProgressEvent> _progressController =
      StreamController<DownloadProgressEvent>.broadcast();

  final List<_QueuedDownloadTask> _queue = <_QueuedDownloadTask>[];

  bool _initialized = false;
  Future<void>? _initFuture;
  bool _isDownloading = false;
  bool _cancelRequested = false;
  String? _activeTaskId;
  String? _activeOutputDir;
  String? _activeVideoId;
  Timer? _progressTicker;
  double _currentFraction = 0.0;
  int? _lastTotalBytes;
  int? _lastEtaSeconds;
  String _currentStage = '';

  Stream<DownloadProgressEvent> get progressStream => _progressController.stream;

  /// True when a download is currently running or queued.
  bool get isBusy => _isDownloading || _queue.isNotEmpty;

  /// Pre-warms Python, FFmpeg, and yt-dlp updater in the background at app launch.
  Future<void> warmUp() async {
    try {
      await _ensureInitialized();
    } catch (_) {
      // Ignore background warm-up errors (e.g. offline at launch); downloads retry.
    }
  }

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    if (_initFuture != null) {
      await _initFuture;
      return;
    }
    final pending = Ytdlp.init().then((_) {
      _initialized = true;
    });
    _initFuture = pending;
    try {
      await pending;
    } finally {
      _initFuture = null;
    }
  }

  String? extractVideoId(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;

    final uri = Uri.tryParse(
      trimmed.startsWith('http') ? trimmed : 'https://$trimmed',
    );
    if (uri == null) return null;

    final host = uri.host.replaceFirst('www.', '').toLowerCase();
    if (host == 'youtu.be' && uri.pathSegments.isNotEmpty) {
      return uri.pathSegments.first;
    }
    if (host.endsWith('youtube.com')) {
      final v = uri.queryParameters['v'];
      if (v != null && v.isNotEmpty) return v;
      if (uri.pathSegments.length >= 2 &&
          const ['shorts', 'live', 'embed'].contains(uri.pathSegments[0])) {
        return uri.pathSegments[1];
      }
    }
    return null;
  }

  Future<VideoAudioInfo> fetchAudioInfo(String rawUrl) async {
    final videoId = extractVideoId(rawUrl);
    if (videoId == null) {
      throw const AppFailure(
        kind: AppFailureKind.invalidUrl,
        title: 'Unsupported Link',
        message: 'Paste a valid youtube.com, music.youtube.com, or youtu.be link.',
      );
    }

    try {
      await _ensureInitialized();
      final info = await Ytdlp.getVideoInfo(rawUrl.trim());
      return VideoAudioInfo(
        url: rawUrl.trim(),
        videoId: videoId,
        title: (info.title ?? 'Untitled Audio').trim(),
        artist: (info.uploader ?? 'YouTube').trim(),
        thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        durationSeconds: (info.durationSeconds ?? 0).round(),
      );
    } on SocketException {
      throw const AppFailure(
        kind: AppFailureKind.networkInterrupted,
        title: 'No Internet Connection',
        message: 'Check your Wi-Fi or mobile data and try again.',
      );
    } on TimeoutException {
      throw const AppFailure(
        kind: AppFailureKind.networkInterrupted,
        title: 'Connection Timed Out',
        message: 'YouTube took too long to respond. Retry in a moment.',
      );
    } catch (e) {
      throw AppFailure(
        kind: AppFailureKind.extractionFailed,
        title: 'Extraction Failed',
        message: 'Could not read metadata for this YouTube link. ($e)',
        recoveryHint: 'Verify the video is public and not region-locked.',
      );
    }
  }

  /// Fast metadata lookup via YouTube's public oEmbed endpoint (~150 ms).
  /// Runs in parallel with downloadAudio() so yt-dlp only starts once.
  Future<VideoAudioInfo?> fetchQuickInfo(String rawUrl) async {
    final videoId = extractVideoId(rawUrl);
    if (videoId == null) return null;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final endpoint = Uri.https('www.youtube.com', '/oembed', {
        'url': rawUrl.trim(),
        'format': 'json',
      });
      final request = await client.getUrl(endpoint);
      final response = await request.close().timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) return null;

      final body = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;

      final title = (decoded['title'] as String?)?.trim() ?? '';
      final author = (decoded['author_name'] as String?)?.trim() ?? 'YouTube';
      if (title.isEmpty) return null;

      return VideoAudioInfo(
        url: rawUrl.trim(),
        videoId: videoId,
        title: title,
        artist: author.isEmpty ? 'YouTube' : author,
        thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        durationSeconds: 0,
      );
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Enqueues a download request sequentially so concurrent yt-dlp invocations
  /// never collide or crash on Android.
  Future<DownloadResult> downloadBestAudio({
    required String url,
    required String outputDir,
    String? preferredTitle,
    Future<String?>? preferredTitleFuture,
  }) {
    final completer = Completer<DownloadResult>();
    final task = _QueuedDownloadTask(
      url: url,
      outputDir: outputDir,
      preferredTitle: preferredTitle,
      preferredTitleFuture: preferredTitleFuture,
      completer: completer,
    );

    if (_isDownloading) {
      _queue.add(task);
      _emitProgress(
        fraction: _currentFraction,
        stage: 'Queued...',
      );
    } else {
      _isDownloading = true;
      unawaited(_runQueuedTask(task));
    }

    return completer.future;
  }

  Future<void> _runQueuedTask(_QueuedDownloadTask task) async {
    try {
      final result = await _executeDownload(
        url: task.url,
        outputDir: task.outputDir,
        preferredTitle: task.preferredTitle,
        preferredTitleFuture: task.preferredTitleFuture,
      );
      if (!task.completer.isCompleted) {
        task.completer.complete(result);
      }
    } catch (err, stack) {
      if (!task.completer.isCompleted) {
        task.completer.completeError(err, stack);
      }
    } finally {
      _stopProgressTicker();
      if (_queue.isNotEmpty) {
        final next = _queue.removeAt(0);
        unawaited(_runQueuedTask(next));
      } else {
        _isDownloading = false;
      }
    }
  }

  void _emitProgress({
    required double fraction,
    required String stage,
    int? bytesDownloaded,
    int? etaSeconds,
  }) {
    _currentFraction = fraction.clamp(0.0, 1.0);
    _currentStage = stage;
    if (bytesDownloaded != null) _lastTotalBytes = bytesDownloaded;
    if (etaSeconds != null) _lastEtaSeconds = etaSeconds;

    if (!_progressController.isClosed) {
      _progressController.add(
        DownloadProgressEvent(
          fraction: _currentFraction,
          bytesDownloaded: _lastTotalBytes,
          etaSeconds: _lastEtaSeconds,
          stage: _currentStage,
        ),
      );
    }
  }

  String _stageForFraction(double fraction) {
    if (fraction < 0.14) return 'Starting yt-dlp...';
    if (fraction < 0.30) return 'Extracting audio URL...';
    if (fraction < 0.78) return 'Downloading stream...';
    return 'Downloading & converting to MP3...';
  }

  void _startProgressTicker({double startFraction = 0.05}) {
    _stopProgressTicker();
    if (_currentFraction < startFraction) {
      _currentFraction = startFraction;
    }
    _emitProgress(
      fraction: _currentFraction,
      stage: _stageForFraction(_currentFraction),
    );
    _progressTicker = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!_isDownloading) {
        _stopProgressTicker();
        return;
      }
      if (_currentFraction < 0.90) {
        final remaining = 0.90 - _currentFraction;
        final step = (remaining * 0.08).clamp(0.008, 0.03);
        final next = (_currentFraction + step).clamp(0.05, 0.90);
        _emitProgress(
          fraction: next,
          stage: _stageForFraction(next),
        );
      }
    });
  }

  void _stopProgressTicker() {
    _progressTicker?.cancel();
    _progressTicker = null;
  }

  Future<DownloadResult> _executeDownload({
    required String url,
    required String outputDir,
    String? preferredTitle,
    Future<String?>? preferredTitleFuture,
  }) async {
    final trimmedUrl = url.trim();
    final videoId = extractVideoId(trimmedUrl);
    final taskId = 'tonedrop_${DateTime.now().millisecondsSinceEpoch}';

    _cancelRequested = false;
    _activeTaskId = taskId;
    _activeOutputDir = outputDir;
    _activeVideoId = videoId;
    _currentFraction = 0.05;
    _lastTotalBytes = null;
    _lastEtaSeconds = null;

    _startProgressTicker(startFraction: 0.05);

    void onPluginProgress(dynamic progress) {
      final rawFraction = (progress.fraction as num?)?.toDouble();
      final nextFraction = rawFraction != null && rawFraction > _currentFraction
          ? rawFraction.clamp(0.05, 0.94)
          : _currentFraction;
      _emitProgress(
        fraction: nextFraction,
        bytesDownloaded: (progress.totalBytes as num?)?.toInt(),
        etaSeconds: (progress.etaSeconds as num?)?.toInt(),
        stage: _stageForFraction(nextFraction),
      );
    }

    try {
      await _ensureInitialized();
      if (_cancelRequested) {
        throw const AppFailure(
          kind: AppFailureKind.cancelled,
          title: 'Download Cancelled',
          message: 'The MP3 download was cancelled.',
        );
      }

      // Primary download: hard 90s timeout. On timeout cancel & fail immediately
      // without silently retrying the fallback.
      final savedPath = await Ytdlp.downloadAudio(
        url: trimmedUrl,
        outputDir: outputDir,
        taskId: taskId,
        audioFormat: 'mp3',
        onProgress: onPluginProgress,
      ).timeout(primaryDownloadTimeout);

      _stopProgressTicker();
      _emitProgress(fraction: 0.98, stage: 'Finalizing file...');

      final resolvedTitle = preferredTitle ??
          (preferredTitleFuture != null ? await preferredTitleFuture : null);
      final result = await _buildResult(
        savedPath,
        preferredTitle: resolvedTitle,
        usedCombinedFallback: false,
      );
      _emitProgress(fraction: 1.0, stage: 'Download complete');
      return result;
    } on TimeoutException {
      _stopProgressTicker();
      try {
        await Ytdlp.cancel(taskId);
      } catch (_) {}
      await _cleanupPartialFiles(outputDir, videoId);
      throw const AppFailure(
        kind: AppFailureKind.networkInterrupted,
        title: 'Download Timed Out',
        message:
            'The download took longer than 4 minutes and was cancelled. '
            'Check your connection and try again.',
      );
    } on YtdlpCancelledException {
      _stopProgressTicker();
      await _cleanupPartialFiles(outputDir, videoId);
      throw const AppFailure(
        kind: AppFailureKind.cancelled,
        title: 'Download Cancelled',
        message: 'The MP3 download was cancelled.',
      );
    } on AppFailure {
      _stopProgressTicker();
      await _cleanupPartialFiles(outputDir, videoId);
      rethrow;
    } on SocketException {
      _stopProgressTicker();
      await _cleanupPartialFiles(outputDir, videoId);
      throw const AppFailure(
        kind: AppFailureKind.networkInterrupted,
        title: 'Download Interrupted',
        message: 'Your network dropped while downloading audio. Tap Retry.',
      );
    } catch (_) {
      if (_cancelRequested) {
        _stopProgressTicker();
        await _cleanupPartialFiles(outputDir, videoId);
        throw const AppFailure(
          kind: AppFailureKind.cancelled,
          title: 'Download Cancelled',
          message: 'The MP3 download was cancelled.',
        );
      }

      // Fallback only for non-timeout extraction failures.
      try {
        final fallbackTaskId = '${taskId}_fallback';
        _activeTaskId = fallbackTaskId;
        _startProgressTicker(startFraction: 0.15);

        final fallbackPath = await Ytdlp.downloadAudio(
          url: trimmedUrl,
          outputDir: outputDir,
          taskId: fallbackTaskId,
          audioFormat: 'mp3',
          onProgress: onPluginProgress,
        );

        _stopProgressTicker();
        _emitProgress(fraction: 0.98, stage: 'Finalizing file...');

        final resolvedTitle = preferredTitle ??
            (preferredTitleFuture != null ? await preferredTitleFuture : null);
        final result = await _buildResult(
          fallbackPath,
          preferredTitle: resolvedTitle,
          usedCombinedFallback: true,
        );
        _emitProgress(fraction: 1.0, stage: 'Download complete');
        return result;
      } on YtdlpCancelledException {
        _stopProgressTicker();
        await _cleanupPartialFiles(outputDir, videoId);
        throw const AppFailure(
          kind: AppFailureKind.cancelled,
          title: 'Download Cancelled',
          message: 'The MP3 download was cancelled.',
        );
      } on SocketException {
        _stopProgressTicker();
        await _cleanupPartialFiles(outputDir, videoId);
        throw const AppFailure(
          kind: AppFailureKind.networkInterrupted,
          title: 'Download Interrupted',
          message: 'Your network dropped during download. Tap Retry.',
        );
      } catch (fallbackError) {
        _stopProgressTicker();
        await _cleanupPartialFiles(outputDir, videoId);
        throw AppFailure(
          kind: AppFailureKind.extractionFailed,
          title: 'Extraction Failed',
          message:
              'yt-dlp could not download an audio stream for this link. ($fallbackError)',
          recoveryHint: 'Try another public YouTube URL or check connectivity.',
        );
      }
    } finally {
      _stopProgressTicker();
      _activeTaskId = null;
      _activeOutputDir = null;
      _activeVideoId = null;
    }
  }

  /// Best-effort cleanup of partial output files left behind on cancel/failure/timeout.
  Future<void> _cleanupPartialFiles(String outputDir, String? videoId) async {
    if (videoId == null || videoId.trim().isEmpty) return;
    try {
      final dir = Directory(outputDir);
      if (!await dir.exists()) return;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.path.split(RegExp(r'[/\\]')).last;
        if (name.contains(videoId)) {
          try {
            await entity.delete();
          } catch (_) {
            // Ignore individual file delete errors.
          }
        }
      }
    } catch (_) {
      // Best-effort cleanup only.
    }
  }

  /// Renames ytdlp_flutter's "<videoId>.mp3" output to keep the original track title.
  Future<String> _renameToOriginalTitle(
    String savedPath,
    String? preferredTitle,
    String ext,
  ) async {
    final rawTitle = preferredTitle?.trim() ?? '';
    if (rawTitle.isEmpty) return savedPath;

    final cleaned = rawTitle
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[\.\s]+$'), '');
    if (cleaned.isEmpty) return savedPath;

    final baseName =
        cleaned.length > 120 ? cleaned.substring(0, 120).trimRight() : cleaned;

    try {
      final source = File(savedPath);
      if (!await source.exists()) return savedPath;

      final dirPath = source.parent.path;
      var candidatePath = '$dirPath/$baseName.$ext';
      var counter = 2;
      while (candidatePath != savedPath && await File(candidatePath).exists()) {
        candidatePath = '$dirPath/$baseName ($counter).$ext';
        counter++;
      }

      if (candidatePath == savedPath) return savedPath;
      final renamed = await source.rename(candidatePath);
      return renamed.path;
    } catch (_) {
      return savedPath;
    }
  }

  Future<DownloadResult> _buildResult(
    String savedPath, {
    String? preferredTitle,
    required bool usedCombinedFallback,
  }) async {
    final ext = savedPath.contains('.')
        ? savedPath.split('.').last.toLowerCase()
        : 'mp3';
    final finalPath = await _renameToOriginalTitle(
      savedPath,
      preferredTitle,
      ext,
    );
    double sizeMb = 0.0;
    try {
      final file = File(finalPath);
      if (await file.exists()) {
        sizeMb = (await file.length()) / (1024 * 1024);
      }
    } catch (_) {
      sizeMb = 0.0;
    }
    return DownloadResult(
      filePath: finalPath,
      container: ext,
      sizeMb: sizeMb,
      usedCombinedFallback: usedCombinedFallback,
    );
  }

  Future<void> cancelActiveDownload() async {
    _cancelRequested = true;
    _stopProgressTicker();
    final id = _activeTaskId;
    final dir = _activeOutputDir;
    final videoId = _activeVideoId;
    if (id != null) {
      try {
        await Ytdlp.cancel(id);
      } catch (_) {}
      _activeTaskId = null;
    }
    if (dir != null) {
      await _cleanupPartialFiles(dir, videoId);
    }
    _emitProgress(fraction: 0.0, stage: 'Download cancelled.');
  }

  void dispose() {
    _stopProgressTicker();
    for (final task in _queue) {
      if (!task.completer.isCompleted) {
        task.completer.completeError(
          const AppFailure(
            kind: AppFailureKind.cancelled,
            title: 'Download Cancelled',
            message: 'The app closed before the queued download started.',
          ),
        );
      }
    }
    _queue.clear();
    _progressController.close();
  }
}
