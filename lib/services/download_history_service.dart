import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/audio_item.dart';

class DownloadHistoryService {
  DownloadHistoryService(this._prefs);

  static const _historyKey = 'tonedrop_download_history_v1';
  final SharedPreferences _prefs;

  List<DownloadedTrack> loadAll() {
    final raw = _prefs.getString(_historyKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(DownloadedTrack.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<DownloadedTrack>> add(DownloadedTrack track) async {
    final updated = [track, ...loadAll()];
    await _save(updated);
    return updated;
  }

  Future<List<DownloadedTrack>> removeById(String id) async {
    final updated = loadAll().where((t) => t.id != id).toList();
    await _save(updated);
    return updated;
  }

  Future<void> clearAll() async {
    await _prefs.remove(_historyKey);
  }

  Future<void> _save(List<DownloadedTrack> list) async {
    final encoded = jsonEncode(list.map((t) => t.toJson()).toList());
    await _prefs.setString(_historyKey, encoded);
  }
}
