import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/storage_bridge.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/tokens.dart';

/// A save location as Files shows it: "Pictures › BIONZ Look Lab",
/// "SD card › DCIM".
String describeSaveLocation(SaveLocation location, AppLocalizations l) {
  final parts = <String>[
    if (location.volume == SaveVolume.removable)
      location.volumeName ?? l.storageSdCard,
    if (location.volume == SaveVolume.other && location.volumeName != null)
      location.volumeName!,
    ...location.path,
  ];
  if (parts.isEmpty) {
    return location.volume == SaveVolume.phone
        ? l.storagePhoneRoot
        : l.storageChosenFolder;
  }
  return parts.join(' › ');
}

/// Settings › Storage: where photos are saved, and the choice of a folder
/// through Android's folder picker. Read again when the app comes back, as
/// the folder may have gone meanwhile (SD card out, permission revoked).
class StorageSection extends StatefulWidget {
  const StorageSection({super.key, required this.bridge});

  final StorageBridge bridge;

  @override
  State<StorageSection> createState() => _StorageSectionState();
}

class _StorageSectionState extends State<StorageSection>
    with WidgetsBindingObserver {
  SaveLocation _location = SaveLocation.gallery;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final location = await widget.bridge.getSaveLocation();
    if (mounted) setState(() => _location = location);
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _show(SaveLocation location) {
    setState(() => _location = location);
    _say(
      context.l10n.storageSavedIn(describeSaveLocation(location, context.l10n)),
    );
  }

  Future<void> _choose() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final picked = await widget.bridge.chooseSaveFolder();
      if (mounted && picked != null) _show(picked);
    } on FolderRefused {
      if (mounted) _say(context.l10n.storageRefused);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _useGallery() async {
    final location = await widget.bridge.useGallery();
    if (mounted) _show(location);
  }

  Future<void> _open() async {
    final opened = await widget.bridge.openSaveFolder();
    if (!opened && mounted) _say(context.l10n.storageOpenFailed);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final location = _location;
    final gallery = describeSaveLocation(SaveLocation.gallery, l);
    return Container(
      color: LabColors.surface,
      padding: const EdgeInsets.all(Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: LabColors.background,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: const LabIcon(LabGlyph.download, size: 22),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Not "saved in" a folder that cannot take photos now.
                    Text(
                      location.available ? l.storageNow : l.storageChosenFolder,
                      style: LabType.caption,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      describeSaveLocation(location, l),
                      key: const ValueKey('saveLocation'),
                      style: LabType.label.copyWith(fontSize: 16),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.sm),
          if (!location.available) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 5),
                  child: StatusDot(color: LabColors.warning),
                ),
                const SizedBox(width: Space.xs),
                Expanded(
                  child: Text(
                    l.storageUnavailable(gallery),
                    style: LabType.caption.copyWith(
                      color: LabColors.warning,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.xs),
          ],
          Text(
            location.custom
                ? l.storageFolderDetail(gallery)
                : l.storageGalleryDetail,
            style: LabType.caption,
          ),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton(
                onPressed: _picking ? null : _choose,
                child: Text(l.storageChoose),
              ),
              TextLink(l.storageOpenInFiles, onTap: _open),
              if (location.custom)
                TextLink(l.storageUseGallery, onTap: _useGallery),
            ],
          ),
        ],
      ),
    );
  }
}
