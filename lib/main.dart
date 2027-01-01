import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screens/root_tab_scaffold.dart';
import 'services/download_history_service.dart';
import 'services/library_service.dart';
import 'services/storage_service.dart';
import 'services/yt_dlp_service.dart';
import 'theme/ios_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Edge-to-edge system chrome so frosted Cupertino bars span behind status/nav areas
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  final prefs = await SharedPreferences.getInstance();
  final storageService = StorageService(prefs);
  final historyService = DownloadHistoryService(prefs);
  final libraryService = LibraryService();
  final ytDlpService = YtDlpService();

  runApp(
    ToneDropApp(
      prefs: prefs,
      storageService: storageService,
      historyService: historyService,
      libraryService: libraryService,
      ytDlpService: ytDlpService,
    ),
  );
}

class ToneDropApp extends StatefulWidget {
  const ToneDropApp({
    super.key,
    required this.prefs,
    required this.storageService,
    required this.historyService,
    required this.libraryService,
    required this.ytDlpService,
  });

  final SharedPreferences prefs;
  final StorageService storageService;
  final DownloadHistoryService historyService;
  final LibraryService libraryService;
  final YtDlpService ytDlpService;

  @override
  State<ToneDropApp> createState() => _ToneDropAppState();
}

class _ToneDropAppState extends State<ToneDropApp> with WidgetsBindingObserver {
  static const _themeKey = 'tonedrop_brightness_override';
  Brightness? _overrideBrightness;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final saved = widget.prefs.getString(_themeKey);
    if (saved == 'light') _overrideBrightness = Brightness.light;
    if (saved == 'dark') _overrideBrightness = Brightness.dark;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.ytDlpService.dispose();
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    if (_overrideBrightness == null) {
      setState(() {});
    }
  }

  Brightness get _effectiveBrightness {
    return _overrideBrightness ??
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
  }

  Future<void> _setBrightnessOverride(Brightness? brightness) async {
    setState(() => _overrideBrightness = brightness);
    if (brightness == null) {
      await widget.prefs.remove(_themeKey);
    } else {
      await widget.prefs.setString(
        _themeKey,
        brightness == Brightness.dark ? 'dark' : 'light',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = _effectiveBrightness;
    final isDark = brightness == Brightness.dark;

    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: const Color(0x00000000),
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        systemNavigationBarColor: const Color(0x00000000),
        systemNavigationBarIconBrightness:
            isDark ? Brightness.light : Brightness.dark,
      ),
    );

    return CupertinoApp(
      title: 'ToneDrop',
      debugShowCheckedModeBanner: false,
      theme: IosTheme.build(brightness),
      home: RootTabScaffold(
        prefs: widget.prefs,
        storageService: widget.storageService,
        historyService: widget.historyService,
        libraryService: widget.libraryService,
        ytDlpService: widget.ytDlpService,
        brightnessOverride: _overrideBrightness,
        onBrightnessChanged: _setBrightnessOverride,
      ),
    );
  }
}
