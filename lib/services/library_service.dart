import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/audio_item.dart';

/// Persists downloaded track entries as JSON in the app documents directory
/// and notifies listeners immediately whenever the library changes.
///
/// All disk reads/writes are serialized through [_writeChain] so concurrent
/// calls cannot race or lose entries.
class LibraryService extends ChangeNotifier {
  LibraryService({this.fileName = 'tonedrop_library.json'});

  final String fileName;

  List<DownloadedTrack> _items = const [];
  Future<void> _writeChain = Future.value();

  /// Read-only snapshot of the currently loaded tracks.
  List<DownloadedTrack> get items => List.unmodifiable(_items);

  Future<File> _getFile() async {
    final dir = await getApplicationDocumentsDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File(p.join(dir.path, fileName));
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final next = _writeChain.then((_) => action());
    _writeChain = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<List<DownloadedTrack>> _loadAll() async {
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

  /// Loads tracks from disk (serialized after any pending write), updates
  /// [items], and notifies listeners.
  Future<void> load() {
    return _serialize(() async {
      _items = await _loadAll();
      notifyListeners();
    });
  }

  /// Prepends [item] (deduping by id/savedPath), persists atomically, updates
  /// [items], and notifies listeners immediately.
  Future<void> add(DownloadedTrack item) {
    return _serialize(() async {
      final existing = await _loadAll();
      final deduped = existing
          .where((t) => t.id != item.id && t.savedPath != item.savedPath)
          .toList();
      final updated = <DownloadedTrack>[item, ...deduped];
      await _saveAll(updated);
      _items = updated;
      notifyListeners();
    });
  }

  /// Removes the track with [id], persists atomically, updates [items], and
  /// notifies listeners.
  Future<void> removeById(String id) {
    return _serialize(() async {
      final existing = await _loadAll();
      final updated = existing.where((t) => t.id != id).toList();
      await _saveAll(updated);
      _items = updated;
      notifyListeners();
    });
  }

  /// Deletes the persisted library file, clears [items], and notifies listeners.
  Future<void> clearAll() {
    return _serialize(() async {
      try {
        final file = await _getFile();
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {
        // Best-effort clear.
      }
      _items = const [];
      notifyListeners();
    });
  }

  Future<void> _saveAll(List<DownloadedTrack> list) async {
    final file = await _getFile();
    final encoded = jsonEncode(list.map((t) => t.toJson()).toList());
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(encoded, flush: true);
    try {
      await tmp.rename(file.path);
    } on FileSystemException {
      if (await file.exists()) {
        await file.delete();
      }
      await tmp.rename(file.path);
    }
  }
}
