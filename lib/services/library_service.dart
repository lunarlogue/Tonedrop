import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/audio_item.dart';

/// Persists downloaded track entries as JSON in the app documents directory
/// so the Library tab survives app restarts.
class LibraryService {
  LibraryService({this.fileName = 'tonedrop_library.json'});

  final String fileName;

  Future<File> _getFile() async {
    final dir = await getApplicationDocumentsDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, fileName));
  }

  Future<List<DownloadedTrack>> loadAll() async {
    try {
      final file = await _getFile();
      if (!await file.exists()) return const [];
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List<dynamic>) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(DownloadedTrack.fromJson)
          .where((item) => item.id.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<DownloadedTrack>> add(DownloadedTrack item) async {
    final existing = await loadAll();
    final deduped = existing
        .where((t) => t.id != item.id && t.savedPath != item.savedPath)
        .toList();
    final updated = <DownloadedTrack>[item, ...deduped];
    await _saveAll(updated);
    return updated;
  }

  Future<List<DownloadedTrack>> removeById(String id) async {
    final existing = await loadAll();
    final updated = existing.where((t) => t.id != id).toList();
    await _saveAll(updated);
    return updated;
  }

  Future<void> clearAll() async {
    try {
      final file = await _getFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort clear.
    }
  }

  Future<void> _saveAll(List<DownloadedTrack> list) async {
    final file = await _getFile();
    final encoded = jsonEncode(list.map((t) => t.toJson()).toList());
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(encoded, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await tmp.rename(file.path);
  }
}
