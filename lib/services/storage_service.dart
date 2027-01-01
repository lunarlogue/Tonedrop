import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/audio_item.dart';

class StorageStatus {
  const StorageStatus({
    required this.sdkInt,
    required this.hasAllFilesAccess,
    required this.activePath,
    required this.usingScopedFallback,
  });

  final int sdkInt;
  final bool hasAllFilesAccess;
  final String activePath;
  final bool usingScopedFallback;
}

class StorageService {
  StorageService(this._prefs);

  static const _customPathKey = 'tonedrop_custom_save_path';
  static const defaultPublicPath = '/storage/emulated/0/Music/ToneDrop';

  final SharedPreferences _prefs;
  final DeviceInfoPlugin _deviceInfo = DeviceInfoPlugin();

  Future<int> getAndroidSdkInt() async {
    if (!Platform.isAndroid) return 34;
    final info = await _deviceInfo.androidInfo;
    return info.version.sdkInt;
  }

  Future<String> getScopedFallbackPath() async {
    final extDir = await getExternalStorageDirectory();
    if (extDir != null) {
      final musicDir = Directory(p.join(extDir.path, 'Music'));
      if (!await musicDir.exists()) {
        await musicDir.create(recursive: true);
      }
      return musicDir.path;
    }
    final appDocs = await getApplicationDocumentsDirectory();
    return appDocs.path;
  }

  String getSavedPath() {
    return _prefs.getString(_customPathKey) ?? defaultPublicPath;
  }

  Future<void> saveCustomPath(String rawPath) async {
    final normalized = normalizePath(rawPath);
    if (normalized == null) {
      throw const AppFailure(
        kind: AppFailureKind.storagePermissionDenied,
        title: 'Invalid Folder Path',
        message: 'Enter an absolute Android path starting with "/".',
        recoveryHint: 'Example: /storage/emulated/0/Music/ToneDrop',
      );
    }
    await _prefs.setString(_customPathKey, normalized);
  }

  /// Validates and normalizes direct path entries, blocking traversal segments.
  String? normalizePath(String raw) {
    final cleaned = raw.trim().replaceAll(r'\', '/');
    if (cleaned.isEmpty || !cleaned.startsWith('/')) return null;
    if (cleaned.contains('..') || cleaned.contains('\u0000')) return null;
    return cleaned.length > 1 && cleaned.endsWith('/')
        ? cleaned.substring(0, cleaned.length - 1)
        : cleaned;
  }

  Future<bool> hasWritePermissionForPath(String targetPath) async {
    // App-specific scoped folder is always writable on Android 10+ without permissions
    if (targetPath.contains('/Android/data/')) return true;

    final sdk = await getAndroidSdkInt();
    if (sdk >= 30) {
      return await Permission.manageExternalStorage.isGranted;
    }
    if (sdk == 29) {
      return await Permission.storage.isGranted;
    }
    return await Permission.storage.isGranted;
  }

  /// Requests MANAGE_EXTERNAL_STORAGE on Android 11+ or legacy storage on API 24–29.
  Future<bool> requestAppropriatePermission() async {
    final sdk = await getAndroidSdkInt();
    if (sdk >= 30) {
      final status = await Permission.manageExternalStorage.request();
      return status.isGranted;
    } else {
      final status = await Permission.storage.request();
      return status.isGranted;
    }
  }

  Future<StorageStatus> inspectStorage() async {
    final sdk = await getAndroidSdkInt();
    final saved = getSavedPath();
    final granted = await hasWritePermissionForPath(saved);

    if (granted) {
      return StorageStatus(
        sdkInt: sdk,
        hasAllFilesAccess: sdk >= 30 ? await Permission.manageExternalStorage.isGranted : true,
        activePath: saved,
        usingScopedFallback: saved.contains('/Android/data/'),
      );
    }

    final fallback = await getScopedFallbackPath();
    return StorageStatus(
      sdkInt: sdk,
      hasAllFilesAccess: false,
      activePath: fallback,
      usingScopedFallback: true,
    );
  }

  /// Opens the native Android system folder picker (SAF / DocumentTree).
  Future<String?> pickFolderWithSystemPicker() async {
    final selected = await FilePicker.getDirectoryPath(
      dialogTitle: 'Choose ToneDrop Save Folder',
    );
    if (selected == null || selected.trim().isEmpty) return null;
    await saveCustomPath(selected);
    return normalizePath(selected);
  }

  /// Ensures target directory exists; falls back gracefully on Android 10+ if denied.
  Future<String> resolveWritableDirectory({bool allowScopedFallback = true}) async {
    final target = getSavedPath();
    final allowed = await hasWritePermissionForPath(target);

    if (!allowed) {
      final grantedNow = await requestAppropriatePermission();
      if (!grantedNow) {
        if (allowScopedFallback) {
          return await getScopedFallbackPath();
        }
        throw const AppFailure(
          kind: AppFailureKind.storagePermissionDenied,
          title: 'Storage Permission Required',
          message:
              'Allow "All files access" to save audio to your custom folder, '
              'or switch to the app private Music folder.',
          recoveryHint: 'Tap Open Settings or Use App Folder.',
        );
      }
    }

    final dir = Directory(target);
    try {
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir.path;
    } on FileSystemException {
      if (allowScopedFallback) {
        return await getScopedFallbackPath();
      }
      throw AppFailure(
        kind: AppFailureKind.storagePermissionDenied,
        title: 'Cannot Write to Folder',
        message: 'Android blocked write access to $target.',
        recoveryHint: 'Pick another folder or allow All files access.',
      );
    }
  }

  String sanitizeFileName(String title, String ext) {
    final clean = title
        .trim()
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[\.\s]+$'), '');
    final safe = clean.isEmpty ? 'tonedrop_audio' : clean;
    final capped = safe.length > 120 ? safe.substring(0, 120).trimRight() : safe;
    return '$capped.${ext.replaceAll('.', '').toLowerCase()}';
  }
}
