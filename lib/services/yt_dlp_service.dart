import 'dart:async';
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
  String? _activeTaskId;

  Stream<DownloadProgressEvent> get progressStream => _progressController.stream;

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    await Ytdlp.init();
    _initialized = true;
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

  /// Automatically downloads the highest-quality audio stream using yt-dlp's
  /// default selector ("bestaudio/best") with no manual format ID or bitrate.
  /// If audio-only extraction fails, retries once extracting audio from the
  /// best combined audio+video stream via bundled FFmpeg.
  Future<DownloadResult> downloadBestAudio({
    required String url,
    required String outputDir,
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
      // Primary: omit format ID, bitrate, and audioFormat so yt-dlp automatically
      // selects the best available audio source (equivalent to "bestaudio/best").
      final savedPath = await Ytdlp.downloadAudio(
        url: url.trim(),
        outputDir: outputDir,
        taskId: taskId,
        onProgress: (progress) => report(progress, 'Downloading best audio...'),
      );
      return await _buildResult(savedPath, usedCombinedFallback: false);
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
      // Fallback: if no standalone audio-only stream was available, extract audio
      // from the best combined audio+video stream using FFmpeg on Android.
      try {
        final fallbackTaskId = '${taskId}_fallback';
        _activeTaskId = fallbackTaskId;
        _progressController.add(
          const DownloadProgressEvent(
            fraction: 0.05,
            bytesDownloaded: null,
            etaSeconds: null,
            stage: 'Extracting audio from best stream...',
          ),
        );
        final fallbackPath = await Ytdlp.downloadAudio(
          url: url.trim(),
          outputDir: outputDir,
          taskId: fallbackTaskId,
          audioFormat: 'm4a',
          onProgress: (progress) =>
              report(progress, 'Extracting best audio stream...'),
        );
        return await _buildResult(fallbackPath, usedCombinedFallback: true);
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

  Future<DownloadResult> _buildResult(
    String savedPath, {
    required bool usedCombinedFallback,
  }) async {
    final ext = savedPath.contains('.')
        ? savedPath.split('.').last.toLowerCase()
        : 'm4a';
    double sizeMb = 0.0;
    try {
      final file = File(savedPath);
      if (await file.exists()) {
        sizeMb = (await file.length()) / (1024 * 1024);
      }
    } catch (_) {
      sizeMb = 0.0;
    }
    return DownloadResult(
      filePath: savedPath,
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
