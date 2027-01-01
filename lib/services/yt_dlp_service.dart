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

class YtDlpService {
  YtDlpService();

  /// Logical selector equivalent used by ytdlp_flutter's default audio call.
  static const String defaultSelector = 'bestaudio/best';

  final StreamController<DownloadProgressEvent> _progressController =
      StreamController<DownloadProgressEvent>.broadcast();

  bool _initialized = false;
  Future<void>? _initFuture;
  String? _activeTaskId;

  Stream<DownloadProgressEvent> get progressStream => _progressController.stream;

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

  /// Automatically downloads the highest-quality audio stream using yt-dlp's
  /// default selector ("bestaudio/best") with no manual format ID or bitrate,
  /// converting to MP3 via bundled FFmpeg.
  /// Pass [preferredTitleFuture] to fetch metadata in parallel without delaying startup.
  Future<DownloadResult> downloadBestAudio({
    required String url,
    required String outputDir,
    String? preferredTitle,
    Future<String?>? preferredTitleFuture,
  }) async {
    await _ensureInitialized();
    final taskId = 'tonedrop_${DateTime.now().millisecondsSinceEpoch}';
    _activeTaskId = taskId;

    void report(dynamic progress, String stage) {
      final fraction = (progress.fraction as num?)?.toDouble() ?? 0.0;
      _progressController.add(
        DownloadProgressEvent(
          fraction: fraction.clamp(0.0, 1.0),
          bytesDownloaded: (progress.totalBytes as num?)?.toInt(),
          etaSeconds: (progress.etaSeconds as num?)?.toInt(),
          stage: stage,
        ),
      );
    }

    try {
      // Automatically selects the best available audio stream ("bestaudio/best")
      // and converts it to a pure MP3 music file via bundled FFmpeg (-x --audio-format mp3)
      // so Android never saves a black-screen video container (.webm/.mp4).
      final savedPath = await Ytdlp.downloadAudio(
        url: url.trim(),
        outputDir: outputDir,
        taskId: taskId,
        audioFormat: 'mp3',
        onProgress: (progress) =>
            report(progress, 'Downloading & converting to MP3...'),
      );
      final resolvedTitle =
          preferredTitle ?? (preferredTitleFuture != null ? await preferredTitleFuture : null);
      return await _buildResult(
        savedPath,
        preferredTitle: resolvedTitle,
        usedCombinedFallback: false,
      );
    } on YtdlpCancelledException {
      throw const AppFailure(
        kind: AppFailureKind.extractionFailed,
        title: 'Download Cancelled',
        message: 'The MP3 download was cancelled.',
      );
    } on SocketException {
      throw const AppFailure(
        kind: AppFailureKind.networkInterrupted,
        title: 'Download Interrupted',
        message: 'Your network dropped while downloading audio. Tap Retry.',
      );
    } on TimeoutException {
      throw const AppFailure(
        kind: AppFailureKind.networkInterrupted,
        title: 'Connection Timed Out',
        message: 'The audio download timed out. Check your network and retry.',
      );
    } catch (_) {
      // Fallback: retry extracting MP3 from the best available stream via FFmpeg.
      try {
        final fallbackTaskId = '${taskId}_fallback';
        _activeTaskId = fallbackTaskId;
        _progressController.add(
          const DownloadProgressEvent(
            fraction: 0.05,
            bytesDownloaded: null,
            etaSeconds: null,
            stage: 'Converting best stream to MP3...',
          ),
        );
        final fallbackPath = await Ytdlp.downloadAudio(
          url: url.trim(),
          outputDir: outputDir,
          taskId: fallbackTaskId,
          audioFormat: 'mp3',
          onProgress: (progress) =>
              report(progress, 'Converting best stream to MP3...'),
        );
        final resolvedTitle =
            preferredTitle ?? (preferredTitleFuture != null ? await preferredTitleFuture : null);
        return await _buildResult(
          fallbackPath,
          preferredTitle: resolvedTitle,
          usedCombinedFallback: true,
        );
      } on SocketException {
        throw const AppFailure(
          kind: AppFailureKind.networkInterrupted,
          title: 'Download Interrupted',
          message: 'Your network dropped during download. Tap Retry.',
        );
      } catch (fallbackError) {
        throw AppFailure(
          kind: AppFailureKind.extractionFailed,
          title: 'Extraction Failed',
          message:
              'yt-dlp could not download an audio stream for this link. ($fallbackError)',
          recoveryHint: 'Try another public YouTube URL or check connectivity.',
        );
      }
    } finally {
      _activeTaskId = null;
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
    final id = _activeTaskId;
    if (id != null) {
      await Ytdlp.cancel(id);
      _activeTaskId = null;
    }
  }

  void dispose() {
    _progressController.close();
  }
}

