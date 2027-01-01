import 'package:flutter/cupertino.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/audio_item.dart';
import '../services/storage_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.storageService,
    required this.brightnessOverride,
    required this.onBrightnessChanged,
    required this.onClearHistory,
  });

  final StorageService storageService;
  final Brightness? brightnessOverride;
  final ValueChanged<Brightness?> onBrightnessChanged;
  final VoidCallback onClearHistory;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  StorageStatus? _status;
  final _pathController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _pathController.text = widget.storageService.getSavedPath();
    _refreshStatus();
  }

  @override
  void dispose() {
    _pathController.dispose();
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    final status = await widget.storageService.inspectStorage();
    if (mounted) {
      setState(() {
        _status = status;
        _pathController.text = widget.storageService.getSavedPath();
      });
    }
  }

  Future<void> _pickFolder() async {
    final picked = await widget.storageService.pickFolderWithSystemPicker();
    if (picked != null) await _refreshStatus();
  }

  Future<void> _saveDirectPath() async {
    try {
      await widget.storageService.saveCustomPath(_pathController.text);
      await _refreshStatus();
    } on AppFailure catch (e) {
      if (!mounted) return;
      showCupertinoDialog<void>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: Text(e.title),
          content: Text(e.message),
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _requestPermission() async {
    final granted = await widget.storageService.requestAppropriatePermission();
    if (!granted && mounted) {
      showCupertinoDialog<void>(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: const Text('All Files Access Denied'),
          content: const Text(
            'Android 11+ requires All Files Access to save into custom paths '
            'like /Music/ToneDrop. Without it, downloads use the app private folder.',
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Use App Folder'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () {
                Navigator.of(ctx).pop();
                openAppSettings();
              },
              child: const Text('Open Settings'),
            ),
          ],
        ),
      );
    }
    await _refreshStatus();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final status = _status;

    return CupertinoPageScaffold(
      child: CustomScrollView(
        slivers: [
          const CupertinoSliverNavigationBar(
            largeTitle: Text('Settings'),
          ),
          SliverToBoxAdapter(
            child: Column(
              children: [
                CupertinoListSection.insetGrouped(
                  header: const Text('STORAGE & SAVE LOCATION'),
                  footer: Text(
                    status?.usingScopedFallback == true
                        ? 'Currently using Android scoped app folder.'
                        : 'All Files Access enabled for custom paths.',
                  ),
                  children: [
                    CupertinoListTile(
                      title: const Text('Choose Folder (System Picker)'),
                      trailing: const CupertinoListTileChevron(),
                      onTap: _pickFolder,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: CupertinoTextField(
                              controller: _pathController,
                              placeholder: '/storage/emulated/0/Music/ToneDrop',
                              style: const TextStyle(fontSize: 13),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 9,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            onPressed: _saveDirectPath,
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    ),
                    CupertinoListTile(
                      title: const Text('All Files Access'),
                      additionalInfo: Text(
                        status?.hasAllFilesAccess == true
                            ? 'Granted'
                            : 'Not granted',
                      ),
                      trailing: const CupertinoListTileChevron(),
                      onTap: _requestPermission,
                    ),
                  ],
                ),
                CupertinoListSection.insetGrouped(
                  header: const Text('APPEARANCE'),
                  children: [
                    CupertinoListTile(
                      title: const Text('Dark Mode'),
                      trailing: CupertinoSwitch(
                        value: isDark,
                        onChanged: (value) {
                          widget.onBrightnessChanged(
                            value ? Brightness.dark : Brightness.light,
                          );
                        },
                      ),
                    ),
                  ],
                ),
                CupertinoListSection.insetGrouped(
                  header: const Text('LEGAL & DATA'),
                  children: [
                    CupertinoListTile(
                      title: const Text('Copyright Disclaimer'),
                      trailing: const CupertinoListTileChevron(),
                      onTap: () {
                        showCupertinoDialog<void>(
                          context: context,
                          builder: (ctx) => CupertinoAlertDialog(
                            title: const Text('Copyright & YouTube ToS'),
                            content: const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                'Downloading copyrighted audio without permission may '
                                'violate YouTube Terms of Service and local copyright law. '
                                'ToneDrop is a personal project intended solely for content '
                                'you own or have permission to save.',
                              ),
                            ),
                            actions: [
                              CupertinoDialogAction(
                                isDefaultAction: true,
                                onPressed: () => Navigator.of(ctx).pop(),
                                child: const Text('Close'),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    CupertinoListTile(
                      title: const Text(
                        'Clear Download History',
                        style: TextStyle(color: CupertinoColors.destructiveRed),
                      ),
                      onTap: widget.onClearHistory,
                    ),
                  ],
                ),
                const SizedBox(height: 90),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
