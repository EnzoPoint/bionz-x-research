import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/look_models.dart';
import '../models/sync_models.dart';
import '../ui/lab_widgets.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';

/// Looks: every preset as a print, tilted on the table. Tapping a print makes
/// it the auto-apply look (the same call as the pills on Home).
class LooksTab extends StatelessWidget {
  const LooksTab({
    super.key,
    required this.catalog,
    required this.files,
    required this.gradedNames,
    required this.thumbFor,
    required this.onSelectAutoApply,
    required this.onOpenPhoto,
    required this.onPhotoActions,
  });

  final LookCatalog catalog;
  final List<SyncedFile> files;
  final Set<String> gradedNames;
  final ThumbLookup thumbFor;
  final ValueChanged<String?> onSelectAutoApply;
  final ValueChanged<SyncedFile> onOpenPhoto;
  final ValueChanged<SyncedFile> onPhotoActions;

  static const _tilts = [-0.055, 0.04, -0.03, 0.05, -0.045];

  String _stockName(String id) {
    for (final s in catalog.stocks) {
      if (s.id == id) return s.name;
    }
    return id;
  }

  String _paperName(String id) {
    for (final p in catalog.papers) {
      if (p.id == id) return p.name;
    }
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final activeId = catalog.autoApplyPresetId;
    final active = catalog.findPreset(activeId);
    final covers = files.map((f) => thumbFor(f.dcfName)).nonNulls.toList();
    final edited = files
        .where((f) => gradedNames.contains(f.dcfName))
        .toList(growable: false);

    return ListView(
      padding: const EdgeInsets.only(top: Space.md, bottom: Space.xl),
      children: [
        Gutter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Eyebrow(
                '${catalog.stocks.length} film stocks · ${catalog.papers.length} print papers',
              ),
              const SizedBox(height: Space.xs),
              const Text('Looks', style: LabType.display),
              const SizedBox(height: Space.xs),
              const Text(
                'Tap a print to auto-apply its look to every photo that arrives.',
                style: LabType.body,
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.sm),
        SizedBox(
          height: 276,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(
              Space.gutter + Space.xxs,
              Space.md,
              Space.gutter,
              Space.md,
            ),
            itemCount: 1 + catalog.presets.length,
            separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
            itemBuilder: (ctx, idx) {
              final tilt = _tilts[idx % _tilts.length];
              if (idx == 0) {
                return _Print(
                  tilt: tilt,
                  title: 'OFF (Raw only)',
                  subtitle: 'No look on arrival',
                  cover: null,
                  coverLabel: 'RAW',
                  selected: activeId == null,
                  onTap: () => onSelectAutoApply(null),
                );
              }
              final p = catalog.presets[idx - 1];
              final stock = _stockName(p.stockId);
              final detail = p.name == stock
                  ? 'on ${_paperName(p.paperId)}'
                  : stock;
              return _Print(
                tilt: tilt,
                title: p.name,
                subtitle: p.builtIn ? detail : 'Custom · $detail',
                cover: covers.isEmpty
                    ? null
                    : covers[(idx - 1) % covers.length],
                coverLabel: filmSpeed(stock),
                selected: activeId == p.id,
                onTap: () => onSelectAutoApply(p.id),
              );
            },
          ),
        ),
        Gutter(
          child: Text(
            active == null
                ? 'Auto-apply is off: photos arrive as they left the camera.'
                : 'Auto-apply: ${_stockName(active.stockId)} on ${_paperName(active.paperId)} · DIR ${active.dirCouplers} · Halation ${active.halation} · Grain ${active.grain}',
            style: LabType.caption.copyWith(fontFeatures: LabType.tabular),
          ),
        ),
        const SizedBox(height: Space.xl),
        Gutter(child: const SectionHeader('Recent edits')),
        const SizedBox(height: 2),
        Gutter(
          child: const Text(
            'Photos you exported with a look',
            style: LabType.caption,
          ),
        ),
        const SizedBox(height: Space.md),
        Gutter(
          child: edited.isEmpty
              ? const Text(
                  'Nothing exported yet. Open a photo, pick a look, then Export.',
                  style: LabType.body,
                )
              : _EditsGrid(
                  files: edited,
                  thumbFor: thumbFor,
                  onTap: onOpenPhoto,
                  onLongPress: onPhotoActions,
                ),
        ),
      ],
    );
  }
}

class _Print extends StatelessWidget {
  const _Print({
    required this.tilt,
    required this.title,
    required this.subtitle,
    required this.cover,
    required this.coverLabel,
    required this.selected,
    required this.onTap,
  });

  final double tilt;
  final String title;
  final String subtitle;
  final Uint8List? cover;
  final String coverLabel;
  final bool selected;
  final VoidCallback onTap;

  static const double width = 152;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: tilt,
      child: Semantics(
        button: true,
        selected: selected,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: width,
            padding: const EdgeInsets.fromLTRB(7, 7, 7, 10),
            decoration: BoxDecoration(
              color: LabColors.surface,
              border: Border.all(
                color: selected ? LabColors.accent : LabColors.line,
                width: selected ? 1.5 : 1,
              ),
              borderRadius: const BorderRadius.all(Radius.circular(3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: 4 / 5,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (cover != null)
                        PhotoThumb(
                          bytes: cover,
                          borderRadius: const BorderRadius.all(
                            Radius.circular(1.5),
                          ),
                        )
                      else
                        _BoxCover(label: coverLabel),
                      if (selected)
                        Positioned(
                          left: Space.xs - 2,
                          top: Space.xs - 2,
                          child: const LabBadge(
                            'AUTO-APPLY',
                            background: LabColors.accent,
                            color: LabColors.onAccent,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: Space.xs),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LabType.label.copyWith(fontSize: 13),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LabType.caption.copyWith(fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Cover used before any thumbnail exists: the film speed set like the
/// number on a film box.
class _BoxCover extends StatelessWidget {
  const _BoxCover({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: LabColors.sunken,
      padding: const EdgeInsets.all(Space.sm),
      alignment: Alignment.bottomLeft,
      child: Text(
        label,
        maxLines: 1,
        style: LabType.display.copyWith(
          fontSize: 40,
          color: LabColors.muted,
          fontFeatures: LabType.tabular,
        ),
      ),
    );
  }
}

class _EditsGrid extends StatelessWidget {
  const _EditsGrid({
    required this.files,
    required this.thumbFor,
    required this.onTap,
    required this.onLongPress,
  });

  final List<SyncedFile> files;
  final ThumbLookup thumbFor;
  final ValueChanged<SyncedFile> onTap;
  final ValueChanged<SyncedFile> onLongPress;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < files.length; i += 2) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: Space.md));
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _tile(files[i])),
            const SizedBox(width: Space.sm),
            Expanded(
              child: i + 1 < files.length
                  ? _tile(files[i + 1])
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _tile(SyncedFile f) => PhotoTile(
    file: f,
    bytes: thumbFor(f.dcfName),
    graded: true,
    aspectRatio: 4 / 5,
    onTap: () => onTap(f),
    onLongPress: () => onLongPress(f),
  );
}
