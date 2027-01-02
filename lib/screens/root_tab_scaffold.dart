import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/audio_item.dart';
import '../services/download_history_service.dart';
import '../services/library_service.dart';
import '../services/storage_service.dart';
import '../services/yt_dlp_service.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'settings_screen.dart';

class RootTabScaffold extends StatefulWidget {
  const RootTabScaffold({
    super.key,
    required this.prefs,
    required this.storageService,
    required this.historyService,
    required this.libraryService,
    required this.ytDlpService,
    required this.brightnessOverride,
    required this.onBrightnessChanged,
  });

  final SharedPreferences prefs;
  final StorageService storageService;
  final DownloadHistoryService historyService;
  final LibraryService libraryService;
  final YtDlpService ytDlpService;
  final Brightness? brightnessOverride;
  final ValueChanged<Brightness?> onBrightnessChanged;

  @override
  State<RootTabScaffold> createState() => _RootTabScaffoldState();
}

class _RootTabScaffoldState extends State<RootTabScaffold> {
  static const _disclaimerSeenKey = 'tonedrop_disclaimer_accepted_v1';
  List<DownloadedTrack> _library = const [];

  @override
  void initState() {
    super.initState();
    // Pre-warm yt-dlp regardless of which tab mounts first (deduplicated).
    unawaited(widget.ytDlpService.warmUp());
    _loadPersistedLibrary();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowDisclaimer());
  }

  Future<void> _loadPersistedLibrary() async {
    var items = await widget.libraryService.loadAll();
    if (items.isEmpty) {
      final legacy = widget.historyService.loadAll();
      if (legacy.isNotEmpty) {
        for (final track in legacy.reversed) {
          items = await widget.libraryService.add(track);
        }
      }
    }
    if (mounted) {
      setState(() => _library = items);
    }
  }

  void _maybeShowDisclaimer() {
    final seen = widget.prefs.getBool(_disclaimerSeenKey) ?? false;
    if (seen || !mounted) return;
    showCupertinoDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Copyright & Terms Notice'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'Downloading copyrighted audio without permission may violate '
            'YouTube Terms of Service and local copyright law. Use ToneDrop '
            'only for content you own or have permission to save offline.',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () {
              widget.prefs.setBool(_disclaimerSeenKey, true);
              Navigator.of(ctx).pop();
            },
            child: const Text('I Understand'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleTrackDownloaded(DownloadedTrack track) async {
    final updated = await widget.libraryService.add(track);
    if (mounted) setState(() => _library = updated);
  }

  Future<void> _handleDeleteTrack(String id) async {
    final updated = await widget.libraryService.removeById(id);
    if (mounted) setState(() => _library = updated);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final barTint = isDark ? const Color(0xBC1C1C1E) : const Color(0xC9F9F9F9);

    return CupertinoTabScaffold(
      tabBar: CupertinoTabBar(
        onTap: (index) {
          if (index == 1) _loadPersistedLibrary();
        },
        backgroundColor: barTint,
        border: Border(
          top: BorderSide(
            color: CupertinoColors.separator.resolveFrom(context),
            width: 0.5,
          ),
        ),
        activeColor: CupertinoTheme.of(context).primaryColor,
        inactiveColor: CupertinoColors.secondaryLabel.resolveFrom(context),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.arrow_down_circle),
            activeIcon: Icon(CupertinoIcons.arrow_down_circle_fill),
            label: 'Download',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.music_albums),
            activeIcon: Icon(CupertinoIcons.music_albums_fill),
            label: 'Library',
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.gear),
            activeIcon: Icon(CupertinoIcons.gear_solid),
            label: 'Settings',
          ),
        ],
      ),
      tabBuilder: (context, index) {
        final Widget child;
        switch (index) {
          case 0:
            child = HomeScreen(
              ytDlpService: widget.ytDlpService,
              storageService: widget.storageService,
              libraryService: widget.libraryService,
              onDownloaded: _handleTrackDownloaded,
            );
            break;
          case 1:
            child = LibraryScreen(
              tracks: _library,
              onDelete: _handleDeleteTrack,
              onRefresh: _loadPersistedLibrary,
            );
            break;
          default:
            child = SettingsScreen(
              storageService: widget.storageService,
              brightnessOverride: widget.brightnessOverride,
              onBrightnessChanged: widget.onBrightnessChanged,
              onClearHistory: () async {
                await widget.libraryService.clearAll();
                await widget.historyService.clearAll();
                if (mounted) setState(() => _library = const []);
              },
            );
        }

        // Apply frosted backdrop beneath tab bar while preserving Cupertino tab state
        return CupertinoTabView(
          builder: (_) => Stack(
            children: [
              child,
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: MediaQuery.paddingOf(context).bottom + 50,
                child: IgnorePointer(
                  child: ClipRect(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
