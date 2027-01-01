# ToneDrop — Android Setup & Build Guide

Personal GitHub Flutter project (Android-only, `minSdk 24`, `targetSdk 34`) styled with Apple/iOS Cupertino widgets and powered by `ytdlp_flutter` (`youtubedl-android`).

## 1. Prerequisites
- Flutter SDK `>= 3.24.0` (Dart `>= 3.4.0`)
- Android Studio / Android SDK Platform 34 & Build-Tools 34.0.0
- JDK 17

## 2. Generate App Icons
This ZIP already includes pre-rendered PNG icons inside `assets/` and `android/app/src/main/res/mipmap-*/ic_launcher.png`. To regenerate all densities after replacing `assets/app_icon_1024.png`:

```bash
flutter pub get
dart run flutter_launcher_icons
```

## 3. Build APK for Personal Use
```bash
flutter build apk --release --split-per-abi
```
Output APKs appear in `build/app/outputs/flutter-apk/`. Install the `arm64-v8a` build on modern Android devices.

## 4. Automatic Best Audio → MP3 (`ytdlp_flutter`)
- ToneDrop calls `Ytdlp.downloadAudio(url: ..., outputDir: ..., taskId: ..., audioFormat: 'mp3')` using yt-dlp's default `bestaudio/best` selector and bundled FFmpeg (`-x --audio-format mp3`), producing a real `.mp3` music file with no video stream.
- Because `ytdlp_flutter` saves files as `<videoId>.mp3`, `YtDlpService` automatically renames each finished file to its original source title (e.g. `Song Title.mp3`), stripping only illegal Android filename characters and appending ` (2)`, ` (3)` if a duplicate already exists.
- `android:extractNativeLibs="true"` and `useLegacyPackaging = true` are enabled so `youtubedl-android` executes Python and FFmpeg cleanly on Android 10–14.

## 5. Storage Permission Behavior (Android 7–14)
- **Android 11+ (API 30–34):** ToneDrop requests `MANAGE_EXTERNAL_STORAGE` ("All files access") so you can save audio directly to custom folders such as `/storage/emulated/0/Music/ToneDrop`.
- **Graceful Scoped Storage Fallback:** If you decline All Files Access, ToneDrop automatically falls back to its app-specific directory (`/storage/emulated/0/Android/data/com.tonedrop.app/files/Music`), which requires no special permission.
- **Android 10 (API 29):** Uses `requestLegacyExternalStorage="true"` with standard storage permission.

## 6. Copyright & Terms Disclaimer
Downloading copyrighted audio without authorization may violate YouTube's Terms of Service and local copyright law. Only download content you own, created, or have explicit permission to save for offline use.
