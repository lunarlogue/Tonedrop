enum AppFailureKind {
  invalidUrl,
  extractionFailed,
  networkInterrupted,
  storagePermissionDenied,
  cancelled,
}

class AppFailure implements Exception {
  const AppFailure({
    required this.kind,
    required this.title,
    required this.message,
    this.recoveryHint,
  });

  final AppFailureKind kind;
  final String title;
  final String message;
  final String? recoveryHint;

  @override
  String toString() => '$title: $message';
}

class VideoAudioInfo {
  const VideoAudioInfo({
    required this.url,
    required this.videoId,
    required this.title,
    required this.artist,
    required this.thumbnailUrl,
    required this.durationSeconds,
  });

  final String url;
  final String videoId;
  final String title;
  final String artist;
  final String thumbnailUrl;
  final int durationSeconds;

  String get formattedDuration {
    final hours = durationSeconds ~/ 3600;
    final mins = (durationSeconds % 3600) ~/ 60;
    final secs = durationSeconds % 60;
    final pMins = mins.toString().padLeft(2, '0');
    final pSecs = secs.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$pMins:$pSecs' : '$mins:$pSecs';
  }
}

class DownloadedTrack {
  const DownloadedTrack({
    required this.id,
    required this.videoId,
    required this.title,
    required this.artist,
    required this.thumbnailUrl,
    required this.durationSeconds,
    required this.formatLabel,
    required this.container,
    required this.sizeMb,
    required this.savedPath,
    required this.downloadedAtIso,
  });

  final String id;
  final String videoId;
  final String title;
  final String artist;
  final String thumbnailUrl;
  final int durationSeconds;
  final String formatLabel;
  final String container;
  final double sizeMb;
  final String savedPath;
  final String downloadedAtIso;

  Map<String, dynamic> toJson() => {
        'id': id,
        'videoId': videoId,
        'title': title,
        'artist': artist,
        'thumbnailUrl': thumbnailUrl,
        'durationSeconds': durationSeconds,
        'formatLabel': formatLabel,
        'container': container,
        'sizeMb': sizeMb,
        'savedPath': savedPath,
        'downloadedAtIso': downloadedAtIso,
      };

  factory DownloadedTrack.fromJson(Map<String, dynamic> json) {
    return DownloadedTrack(
      id: json['id'] as String? ?? '',
      videoId: json['videoId'] as String? ?? '',
      title: json['title'] as String? ?? 'Untitled Track',
      artist: json['artist'] as String? ?? 'Unknown Artist',
      thumbnailUrl: json['thumbnailUrl'] as String? ?? '',
      durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
      formatLabel: json['formatLabel'] as String? ?? 'Auto best audio',
      container: json['container'] as String? ?? 'm4a',
      sizeMb: (json['sizeMb'] as num?)?.toDouble() ?? 0.0,
      savedPath: json['savedPath'] as String? ?? '',
      downloadedAtIso: json['downloadedAtIso'] as String? ?? '',
    );
  }
}

/// Alias matching LibraryService naming.
typedef AudioItem = DownloadedTrack;
