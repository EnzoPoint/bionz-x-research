import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/look_models.dart';
import '../models/sync_models.dart';
import '../ui/lab_widgets.dart';
import '../ui/local_assets.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';

/// Looks: every preset as an album card, tilted and overlapping as in the
/// mockup. Tapping a card makes it the auto-apply look (the same call as the
/// chips on Home). Below, the photos that have a graded copy.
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

  static const _tilts = [-0.08, 0.06, -0.045, 0.07, -0.06, 0.05];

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
    final thumbs = files.map((f) => thumbFor(f.dcfName)).nonNulls.toList();
    final edited = files
        .where((f) => gradedNames.contains(f.dcfName))
        .toList(growable: false);

    return LayoutBuilder(
      builder: (ctx, c) {
        final wide = c.maxWidth >= Breakpoints.wide;
        final l = ctx.l10n;
        final column = wide ? 980.0 : Breakpoints.column;
        // The album strip runs the full width (no clipped card at the column
        // edge) but starts where the column's text starts.
        final inset = ((c.maxWidth - column) / 2).clamp(0.0, double.infinity);
        return ListView(
          padding: const EdgeInsets.only(top: Space.sm, bottom: Space.xl),
          children: [
            MaxWidth(
              maxWidth: column,
              child: Gutter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.looksTitle, style: LabType.headline),
                    const SizedBox(height: Space.xxs),
                    Text(
                      l.looksSubtitle(
                        catalog.stocks.length,
                        catalog.papers.length,
                      ),
                      style: LabType.caption,
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              height: 262,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.fromLTRB(
                  inset + Space.gutter + Space.xs,
                  Space.lg,
                  Space.gutter + Space.xs,
                  Space.md,
                ),
                children: [
                  for (var i = 0; i <= catalog.presets.length; i++)
                    Align(
                      widthFactor: 0.84,
                      child: _albumAt(l, i, activeId, thumbs),
                    ),
                ],
              ),
            ),
            MaxWidth(
              maxWidth: column,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Gutter(
                    child: Text(
                      active == null
                          ? l.autoApplyOffCaption
                          : l.autoApplyCaption(
                              _stockName(active.stockId),
                              _paperName(active.paperId),
                              active.dirCouplers,
                              active.halation,
                              active.grain,
                            ),
                      style: LabType.caption.copyWith(
                        fontFeatures: LabType.tabular,
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.xl),
                  Text(
                    l.recentEdits,
                    textAlign: TextAlign.center,
                    style: LabType.heading,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l.recentEditsSubtitle,
                    textAlign: TextAlign.center,
                    style: LabType.caption,
                  ),
                  const SizedBox(height: Space.md),
                  Gutter(
                    child: edited.isEmpty
                        ? Text(
                            l.recentEditsEmpty,
                            textAlign: TextAlign.center,
                            style: LabType.body,
                          )
                        : _EditsGrid(
                            files: edited,
                            columns: wide ? 4 : 2,
                            thumbFor: thumbFor,
                            onTap: onOpenPhoto,
                            onLongPress: onPhotoActions,
                          ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _albumAt(
    AppLocalizations l,
    int i,
    String? activeId,
    List<Uint8List> thumbs,
  ) {
    final tilt = _tilts[i % _tilts.length];
    if (i == 0) {
      return _Album(
        tilt: tilt,
        title: l.autoApplyOff,
        tag: null,
        selected: activeId == null,
        cover: const _BoxCover(label: 'RAW'),
        darkCover: false,
        onTap: () => onSelectAutoApply(null),
      );
    }
    final p = catalog.presets[i - 1];
    final stock = _stockName(p.stockId);
    final thumb = thumbs.isEmpty ? null : thumbs[(i - 1) % thumbs.length];
    final fallback = thumb != null
        ? PhotoThumb(bytes: thumb)
        : _BoxCover(label: filmSpeed(stock));
    return _Album(
      tilt: tilt,
      title: p.name,
      tag: p.builtIn ? filmSpeed(stock) : l.tagCustom,
      selected: activeId == p.id,
      cover: LocalAssetImage(lookReferenceAsset(p.stockId), fallback: fallback),
      darkCover: true,
      onTap: () => onSelectAutoApply(p.id),
    );
  }
}

class _Album extends StatelessWidget {
  const _Album({
    required this.tilt,
    required this.title,
    required this.tag,
    required this.selected,
    required this.cover,
    required this.darkCover,
    required this.onTap,
  });

  final double tilt;
  final String title;
  final String? tag;
  final bool selected;
  final Widget cover;

  /// Photo covers get a shade at the top so the white title stays legible.
  /// Text sits at the top so credits printed at the bottom of a reference
  /// photo stay visible.
  final bool darkCover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: tilt,
      child: Semantics(
        button: true,
        selected: selected,
        label: title,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 158,
            height: 198,
            decoration: BoxDecoration(
              color: LabColors.surface,
              borderRadius: Radii.mdAll,
              border: Border.all(
                color: selected ? LabColors.accent : LabColors.surface,
                width: 3,
              ),
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.all(
                Radius.circular(Radii.md - 3),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  cover,
                  if (darkCover)
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment(0, 0.05),
                          colors: [Color(0x99000000), Color(0x00000000)],
                        ),
                      ),
                    ),
                  if (selected || tag != null)
                    Positioned(
                      left: Space.xs,
                      top: Space.xs,
                      child: selected
                          ? LabBadge(
                              context.l10n.tagAutoApply,
                              background: LabColors.accent,
                              color: LabColors.onAccent,
                            )
                          : LabBadge(
                              tag!,
                              background: darkCover
                                  ? const Color(0x99000000)
                                  : LabColors.surface,
                              color: darkCover
                                  ? LabColors.surface
                                  : LabColors.ink,
                            ),
                    ),
                  Positioned(
                    left: Space.sm - 2,
                    right: Space.sm - 2,
                    top: Space.xl + 2,
                    child: Text(
                      title,
                      maxLines: 2,
                      style: LabType.label.copyWith(
                        fontSize: 16,
                        height: 1.1,
                        letterSpacing: -0.3,
                        color: darkCover ? LabColors.surface : LabColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cover used without any photo: the film speed set like the number on a
/// film box.
class _BoxCover extends StatelessWidget {
  const _BoxCover({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: LabColors.sunken,
      padding: const EdgeInsets.fromLTRB(Space.sm, 0, Space.sm, Space.xs),
      alignment: Alignment.bottomLeft,
      child: Text(
        label,
        maxLines: 1,
        style: LabType.product.copyWith(fontSize: 44, color: LabColors.tick),
      ),
    );
  }
}

class _EditsGrid extends StatelessWidget {
  const _EditsGrid({
    required this.files,
    required this.columns,
    required this.thumbFor,
    required this.onTap,
    required this.onLongPress,
  });

  final List<SyncedFile> files;
  final int columns;
  final ThumbLookup thumbFor;
  final ValueChanged<SyncedFile> onTap;
  final ValueChanged<SyncedFile> onLongPress;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < files.length; i += columns) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: Space.md));
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var j = 0; j < columns; j++) ...[
              if (j > 0) const SizedBox(width: Space.sm),
              Expanded(
                child: i + j < files.length
                    ? _tile(files[i + j])
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _tile(SyncedFile f) => PhotoTile(
    heroTag: photoHeroTag(f.dcfName),
    file: f,
    bytes: thumbFor(f.dcfName),
    graded: true,
    aspectRatio: 4 / 5,
    caption: f.dcfName,
    borderRadius: Radii.smAll,
    onTap: () => onTap(f),
    onLongPress: () => onLongPress(f),
  );
}
