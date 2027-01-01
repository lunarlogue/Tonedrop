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

## 4. Automatic Best Audio Selection (`ytdlp_flutter`)
- ToneDrop calls `Ytdlp.downloadAudio(url: ..., outputDir: ..., taskId: ...)` **without** specifying a format ID or bitrate, relying on yt-dlp's default `bestaudio/best` selector to pick the highest-quality audio-only stream automatically.
- If a video has no standalone audio-only stream available, `YtDlpService` automatically retries with FFmpeg audio extraction (`audioFormat: 'm4a'`) from the best combined stream.
- `android:extractNativeLibs="true"` and `useLegacyPackaging = true` are enabled so `youtubedl-android` executes Python and FFmpeg cleanly on Android 10–14.

## 5. Storage Permission Behavior (Android 7–14)
- **Android 11+ (API 30–34):** ToneDrop requests `MANAGE_EXTERNAL_STORAGE` ("All files access") so you can save audio directly to custom folders such as `/storage/emulated/0/Music/ToneDrop`.
- **Graceful Scoped Storage Fallback:** If you decline All Files Access, ToneDrop automatically falls back to its app-specific directory (`/storage/emulated/0/Android/data/com.tonedrop.app/files/Music`), which requires no special permission.
- **Android 10 (API 29):** Uses `requestLegacyExternalStorage="true"` with standard storage permission.

## 6. Copyright & Terms Disclaimer
Downloading copyrighted audio without authorization may violate YouTube's Terms of Service and local copyright law. Only download content you own, created, or have explicit permission to save for offline use.
